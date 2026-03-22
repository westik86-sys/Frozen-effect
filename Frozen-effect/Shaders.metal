#include <metal_stdlib>
using namespace metal;

struct VertexIn {
    float2 position;
    float2 uv;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

struct HeatUniforms {
    float brushRadius;
    float brushStrength;
    float diffusion;
    float decay;
    uint stampCount;
    float aspectRatio;
    float2 padding;
};

struct BrushStamp {
    float2 position;
    float strength;
    float padding;
};

struct FragmentUniforms {
    float3 frostTint;
    float frostAlpha;
    float rimIntensity;
    float baseFrozenOpacity;
    float noiseScale;
    float crystalScale;
    float crystalStrength;
    float edgeIntensity;
    float edgeSoftness;
    float shimmerStrength;
    float revealStart;
    float revealEnd;
    float edgeRoughness;
    float residualFrostAmount;
    float thawVariationAmount;
    float padding;
};

static float3 sampleFrozenSource(
    texture2d<float> sourceTexture,
    sampler textureSampler,
    float2 uv,
    float frozenFactor
) {
    float2 texelSize = 1.0 / float2(sourceTexture.get_width(), sourceTexture.get_height());
    float blurRadius = mix(0.0, 2.1, frozenFactor);
    float2 offsetX = float2(texelSize.x * blurRadius, 0.0);
    float2 offsetY = float2(0.0, texelSize.y * blurRadius);
    float2 offsetD = texelSize * blurRadius * 0.7;

    float3 center = sourceTexture.sample(textureSampler, uv).rgb;
    float3 sampleX1 = sourceTexture.sample(textureSampler, uv + offsetX).rgb;
    float3 sampleX2 = sourceTexture.sample(textureSampler, uv - offsetX).rgb;
    float3 sampleY1 = sourceTexture.sample(textureSampler, uv + offsetY).rgb;
    float3 sampleY2 = sourceTexture.sample(textureSampler, uv - offsetY).rgb;
    float3 sampleD1 = sourceTexture.sample(textureSampler, uv + float2(offsetD.x, offsetD.y)).rgb;
    float3 sampleD2 = sourceTexture.sample(textureSampler, uv - float2(offsetD.x, offsetD.y)).rgb;

    float3 blurred = center * 0.28
        + sampleX1 * 0.14
        + sampleX2 * 0.14
        + sampleY1 * 0.14
        + sampleY2 * 0.14
        + sampleD1 * 0.08
        + sampleD2 * 0.08;

    float luminance = dot(blurred, float3(0.299, 0.587, 0.114));
    float3 cooled = mix(float3(luminance), blurred, 0.72);
    cooled *= float3(0.9, 0.95, 1.0);
    return cooled;
}

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);

    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));

    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm(float2 p) {
    float value = 0.0;
    float amplitude = 0.5;

    for (uint octave = 0; octave < 4; ++octave) {
        value += valueNoise(p) * amplitude;
        p = p * 2.03 + float2(11.0, 7.0);
        amplitude *= 0.5;
    }

    return value;
}

static float ridgeNoise(float2 p) {
    float value = 0.0;
    float amplitude = 0.55;

    for (uint octave = 0; octave < 3; ++octave) {
        float layer = valueNoise(p);
        value += (1.0 - fabs(layer * 2.0 - 1.0)) * amplitude;
        p = p * 2.4 + float2(-3.0, 9.0);
        amplitude *= 0.55;
    }

    return value;
}

static float computeThawFactor(
    float2 uv,
    float heat,
    constant FragmentUniforms &uniforms
) {
    float baseWidth = max(uniforms.revealEnd - uniforms.revealStart, 0.001);
    float edgeFieldA = fbm(uv * (uniforms.noiseScale * 1.1) + float2(1.7, -2.3));
    float edgeFieldB = ridgeNoise(uv * (uniforms.crystalScale * 0.32) + float2(-3.1, 4.6));
    float edgeVariation = (edgeFieldA - 0.5) * 2.0 + (edgeFieldB - 0.5) * 1.2;

    float variationA = fbm(uv * (uniforms.noiseScale * 0.75) + float2(5.4, -1.2));
    float variationB = ridgeNoise(uv * (uniforms.crystalScale * 0.22) + float2(-2.8, 3.9));
    float thawVariation = ((variationA - 0.5) * 0.65 + (variationB - 0.5) * 0.35);
    float transitionEmphasis = 1.0 - smoothstep(0.0, baseWidth * 2.2, min(
        abs(heat - uniforms.revealStart),
        abs(heat - uniforms.revealEnd)
    ));
    float modulatedHeat = heat + thawVariation * uniforms.thawVariationAmount * transitionEmphasis;

    float localCenter = mix(uniforms.revealStart, uniforms.revealEnd, 0.5);
    localCenter += edgeVariation * uniforms.edgeRoughness * 0.08;

    float localWidth = baseWidth * (1.0 + edgeVariation * uniforms.edgeRoughness * 0.55);
    localWidth = clamp(localWidth, baseWidth * 0.55, baseWidth * 1.75);

    float localStart = localCenter - localWidth * 0.5;
    float localEnd = localCenter + localWidth * 0.5;

    return smoothstep(localStart, localEnd, modulatedHeat);
}

static float computeResidualFrost(
    float2 uv,
    float heat,
    float thawFactor,
    constant FragmentUniforms &uniforms
) {
    float boundaryBand = 1.0 - smoothstep(0.0, 0.14, fabs(thawFactor - 0.5));
    float narrowInnerBand = 1.0 - smoothstep(0.0, 0.09, fabs(thawFactor - 0.5));

    float islandField = ridgeNoise(uv * (uniforms.crystalScale * 0.58) + float2(6.1, -2.4));
    float streakField = fbm(uv * (uniforms.noiseScale * 2.1) + float2(-3.7, 8.2));
    float residualPattern = islandField * 0.7 + streakField * 0.3;
    residualPattern = smoothstep(0.72, 0.92, residualPattern);

    float heatSuppression = 1.0 - smoothstep(uniforms.revealEnd, min(uniforms.revealEnd + 0.18, 1.0), heat);
    float residual = boundaryBand * narrowInnerBand * residualPattern * heatSuppression;

    return residual * uniforms.residualFrostAmount;
}

static float computeBoundaryRim(
    float2 uv,
    float thawFactor,
    float frozenFactor,
    constant FragmentUniforms &uniforms
) {
    float boundaryBand = 1.0 - smoothstep(0.0, 0.16, fabs(thawFactor - 0.5));
    float thawSideBias = smoothstep(0.32, 0.68, thawFactor) * (1.0 - smoothstep(0.7, 0.96, thawFactor));
    float crystalDetail = ridgeNoise(uv * (uniforms.crystalScale * 0.36) + float2(2.4, -4.1));
    float softNoise = fbm(uv * (uniforms.noiseScale * 1.35) + float2(-1.8, 3.7));
    float detailMask = smoothstep(0.42, 0.78, crystalDetail * 0.7 + softNoise * 0.3);

    float rim = boundaryBand * thawSideBias * detailMask;
    rim *= uniforms.rimIntensity;
    rim *= mix(0.55, 1.0, frozenFactor * 0.45 + thawFactor * 0.55);
    return rim;
}

static float computeBoundaryBreakup(
    float2 uv,
    float thawFactor,
    constant FragmentUniforms &uniforms
) {
    float boundaryBand = 1.0 - smoothstep(0.0, 0.18, fabs(thawFactor - 0.5));
    float narrowBand = 1.0 - smoothstep(0.0, 0.10, fabs(thawFactor - 0.5));

    float shardField = ridgeNoise(uv * (uniforms.crystalScale * 0.92) + float2(9.2, -3.4));
    float veinField = ridgeNoise(uv * (uniforms.crystalScale * 1.35) + float2(-2.7, 11.1));
    float grainField = valueNoise(uv * (uniforms.crystalScale * 1.9) + float2(6.8, -8.6));

    float breakup = shardField * 0.5 + veinField * 0.35 + grainField * 0.15;
    breakup = smoothstep(0.56, 0.84, breakup);

    return breakup * boundaryBand * mix(0.55, 1.0, narrowBand);
}

static float computePowderEdge(
    float2 uv,
    float thawFactor,
    constant FragmentUniforms &uniforms
) {
    float narrowBand = 1.0 - smoothstep(0.0, 0.07, fabs(thawFactor - 0.5));
    float outerBand = 1.0 - smoothstep(0.04, 0.14, fabs(thawFactor - 0.5));
    float edgeBand = max(narrowBand - outerBand, 0.0);

    float powderGrain = valueNoise(uv * (uniforms.crystalScale * 2.4) + float2(12.3, -6.8));
    float powderShards = ridgeNoise(uv * (uniforms.crystalScale * 1.65) + float2(-4.6, 13.2));
    float powderMask = powderShards * 0.65 + powderGrain * 0.35;
    powderMask = smoothstep(0.62, 0.9, powderMask);

    return edgeBand * powderMask;
}

static float2 computeFrozenRefraction(
    float2 uv,
    float frozenFactor,
    constant FragmentUniforms &uniforms
) {
    float largeCrystal = ridgeNoise(uv * (uniforms.crystalScale * 0.44) + float2(4.2, -6.7));
    float shardField = ridgeNoise(uv * (uniforms.crystalScale * 0.92) + float2(-7.4, 8.9));
    float grainField = valueNoise(uv * (uniforms.crystalScale * 1.35) + float2(9.7, -3.6));

    float2 direction = float2(
        (largeCrystal - 0.5) * 2.0 + (grainField - 0.5) * 0.55,
        (shardField - 0.5) * 2.0 - (grainField - 0.5) * 0.45
    );
    float directionLength = max(length(direction), 0.0001);
    direction /= directionLength;

    float crystalBand = smoothstep(0.45, 0.82, shardField * 0.7 + largeCrystal * 0.3);
    float amplitude = (0.00022 + uniforms.crystalStrength * 0.00055) * frozenFactor;
    amplitude *= mix(0.55, 1.0, crystalBand);

    return direction * amplitude;
}

vertex VertexOut overlayVertex(
    const device VertexIn *vertices [[buffer(0)]],
    uint vertexID [[vertex_id]]
) {
    VertexOut out;
    out.position = float4(vertices[vertexID].position, 0.0, 1.0);
    out.uv = vertices[vertexID].uv;
    return out;
}

fragment float4 overlayFragment(
    VertexOut in [[stage_in]],
    texture2d<float> maskTexture [[texture(0)]],
    texture2d<float> sourceTexture [[texture(1)]],
    texture2d<float> iceDetailTexture [[texture(2)]],
    texture2d<float> iceHeightTexture [[texture(3)]],
    texture2d<float> iceRoughnessTexture [[texture(4)]],
    texture2d<float> iceNormalTexture [[texture(5)]],
    texture2d<float> iceAOTexture [[texture(6)]],
    texture2d<float> iceColorTexture [[texture(7)]],
    constant FragmentUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler textureSampler(address::clamp_to_edge, filter::linear);
    float heat = maskTexture.sample(textureSampler, in.uv).r;
    float2 uv = in.uv;
    float iceDetailCoarse = iceDetailTexture.sample(textureSampler, uv * 1.2).r;
    float iceDetailFine = iceDetailTexture.sample(textureSampler, uv * 3.0).r;
    float icePattern = clamp(iceDetailCoarse * 0.72 + iceDetailFine * 0.28, 0.0, 1.0);
    float heightCoarse = iceHeightTexture.sample(textureSampler, uv * 1.1).r;
    float heightFine = iceHeightTexture.sample(textureSampler, uv * 2.75).r;
    float heightPattern = clamp(heightCoarse * 0.7 + heightFine * 0.3, 0.0, 1.0);
    float roughnessCoarse = iceRoughnessTexture.sample(textureSampler, uv * 1.15).r;
    float roughnessFine = iceRoughnessTexture.sample(textureSampler, uv * 2.8).r;
    float roughnessPattern = clamp(roughnessCoarse * 0.65 + roughnessFine * 0.35, 0.0, 1.0);
    float3 normalSampleCoarse = iceNormalTexture.sample(textureSampler, uv * 1.05).rgb * 2.0 - 1.0;
    float3 normalSampleFine = iceNormalTexture.sample(textureSampler, uv * 2.6).rgb * 2.0 - 1.0;
    float3 iceNormal = normalize(float3(
        normalSampleCoarse.xy * 0.65 + normalSampleFine.xy * 0.35,
        max(normalSampleCoarse.z * 0.7 + normalSampleFine.z * 0.3, 0.12)
    ));
    float aoCoarse = iceAOTexture.sample(textureSampler, uv * 1.0).r;
    float aoFine = iceAOTexture.sample(textureSampler, uv * 2.2).r;
    float aoPattern = clamp(aoCoarse * 0.68 + aoFine * 0.32, 0.0, 1.0);
    float3 colorCoarse = iceColorTexture.sample(textureSampler, uv * 1.0).rgb;
    float3 colorFine = iceColorTexture.sample(textureSampler, uv * 2.0).rgb;
    float3 iceColorPattern = clamp(colorCoarse * 0.7 + colorFine * 0.3, 0.0, 1.0);
    float macroNoise = fbm(uv * uniforms.noiseScale);
    float edgeWarp = (macroNoise - 0.5) * uniforms.edgeIntensity;
    float thawFactor = computeThawFactor(uv, heat, uniforms);
    float frozenFactor = 1.0 - thawFactor;
    float residualFrostMask = computeResidualFrost(uv, heat, thawFactor, uniforms);
    float boundaryRim = computeBoundaryRim(uv, thawFactor, frozenFactor, uniforms);
    float boundaryBreakup = computeBoundaryBreakup(uv, thawFactor, uniforms);
    float powderEdge = computePowderEdge(uv, thawFactor, uniforms);
    float coldShimmer = valueNoise(uv * (uniforms.crystalScale * 0.42) + float2(7.3, -5.4));
    float shimmerMask = smoothstep(0.84, 0.98, coldShimmer) * frozenFactor * 0.08;

    float reveal = smoothstep(
        uniforms.revealStart + edgeWarp,
        uniforms.revealEnd + edgeWarp + uniforms.edgeSoftness,
        heat
    );

    float crystalField = ridgeNoise(uv * uniforms.crystalScale + macroNoise * 1.4);
    float softVariation = fbm(uv * (uniforms.noiseScale * 1.35) + float2(3.7, -1.8));
    float shimmer = valueNoise(uv * (uniforms.crystalScale * 0.65) + float2(8.0, 2.0));
    float frostVein = ridgeNoise(uv * (uniforms.crystalScale * 0.72) + float2(-6.2, 1.4));
    float frostGrain = valueNoise(uv * (uniforms.crystalScale * 1.55) + float2(4.8, -7.1));
    float frostClusters = ridgeNoise(uv * (uniforms.crystalScale * 1.12) + float2(-8.4, 5.6));
    float frostMass = fbm(uv * (uniforms.noiseScale * 0.58) + float2(-9.3, 2.8));

    float density = 0.15 + macroNoise * 0.06 + crystalField * uniforms.crystalStrength;
    float residualFrost = (1.0 - reveal) + (1.0 - smoothstep(0.35, 0.9, heat)) * 0.14;
    float edgeBand = 1.0 - smoothstep(0.0, uniforms.edgeSoftness + 0.02, fabs(heat - uniforms.revealStart));
    float frozenBody = smoothstep(0.18, 0.78, frozenFactor);
    float thawEdgeEnvelope = smoothstep(0.18, 0.48, frozenFactor) * (1.0 - smoothstep(0.72, 0.94, frozenFactor));
    float crystalEdge = pow(clamp(powderEdge * 0.92 + boundaryBreakup * 0.34, 0.0, 1.0), 1.08) * thawEdgeEnvelope;
    float crystalCoverage = smoothstep(0.34, 0.82, crystalField * 0.82 + frostVein * 0.18);
    float veilCoverage = smoothstep(0.28, 0.78, softVariation * 0.58 + macroNoise * 0.42);
    float grainCoverage = smoothstep(0.52, 0.78, frostClusters * 0.72 + frostGrain * 0.28);
    float porousBreakup = 1.0 - smoothstep(0.48, 0.76, frostGrain * 0.55 + softVariation * 0.45);
    float massCoverage = smoothstep(0.38, 0.72, frostMass * 0.72 + macroNoise * 0.28);
    float detailBoost = smoothstep(0.34, 0.76, icePattern);
    float heightBoost = smoothstep(0.32, 0.78, heightPattern);
    float roughnessBoost = smoothstep(0.28, 0.72, 1.0 - roughnessPattern);
    float aoBoost = smoothstep(0.3, 0.82, 1.0 - aoPattern);
    float3 lightDirection = normalize(float3(-0.38, -0.24, 0.89));
    float normalLighting = clamp(dot(iceNormal, lightDirection), 0.0, 1.0);
    float grazingLight = pow(1.0 - clamp(iceNormal.z, 0.0, 1.0), 2.2);
    float iceSpecular = pow(normalLighting, 18.0) * (0.14 + roughnessBoost * 0.14 + heightBoost * 0.08);
    float iceScatter = normalLighting * (0.07 + detailBoost * 0.06 + heightBoost * 0.05) + grazingLight * 0.08;
    float2 frozenRefraction = computeFrozenRefraction(uv, frozenBody * (0.64 + crystalEdge * 0.24 + detailBoost * 0.18 + heightBoost * 0.28), uniforms);
    float3 frozenSource = sampleFrozenSource(sourceTexture, textureSampler, uv + frozenRefraction, frozenFactor);
    float frostCoverage = mix(0.24, 1.0, crystalCoverage);
    frostCoverage *= mix(0.82, 1.0, veilCoverage);
    frostCoverage *= mix(0.88, 1.0, grainCoverage);
    frostCoverage *= mix(0.82, 1.0, massCoverage);
    frostCoverage *= mix(0.82, 1.22, detailBoost);
    frostCoverage *= mix(0.9, 1.18, heightBoost);
    frostCoverage *= mix(0.9, 1.16, roughnessBoost);
    frostCoverage *= mix(0.9, 1.14, aoBoost);
    frostCoverage *= mix(1.0, 0.54, porousBreakup * frozenBody * (1.0 - edgeBand));
    frostCoverage *= mix(1.0, 1.26, thawEdgeEnvelope * (0.45 + grainCoverage * 0.55));
    frostCoverage = max(frostCoverage, edgeBand * 0.72 + residualFrostMask * 0.55);
    frostCoverage = max(frostCoverage, boundaryBreakup * 0.82);
    frostCoverage = max(frostCoverage, powderEdge * 0.95);
    frostCoverage = max(frostCoverage, crystalEdge * 0.98);
    frostCoverage *= mix(0.93, 1.03, thawEdgeEnvelope);
    frostCoverage = max(frostCoverage, frozenBody * (0.16 + uniforms.baseFrozenOpacity * 0.62));

    float alphaDetail = density + softVariation * 0.02 + grainCoverage * 0.12 + massCoverage * 0.22 + edgeBand * uniforms.edgeIntensity;
    float overlayAlpha = uniforms.frostAlpha * residualFrost * frostCoverage * clamp(alphaDetail, 0.0, 1.18);
    overlayAlpha += frozenBody * uniforms.baseFrozenOpacity * 0.22;
    overlayAlpha += detailBoost * frozenBody * 0.10;
    overlayAlpha += heightBoost * frozenBody * 0.08;
    overlayAlpha += roughnessBoost * thawEdgeEnvelope * 0.06;
    overlayAlpha += aoBoost * frozenBody * 0.04;
    overlayAlpha = clamp(overlayAlpha, 0.0, 1.0);
    overlayAlpha += residualFrostMask * 0.08;
    overlayAlpha += boundaryRim * 0.03;
    overlayAlpha += boundaryBreakup * 0.05;
    overlayAlpha += powderEdge * 0.06;
    overlayAlpha += crystalEdge * 0.045;
    overlayAlpha += thawEdgeEnvelope * grainCoverage * 0.035;
    overlayAlpha = clamp(overlayAlpha, 0.0, 1.0);

    float3 iceTint = uniforms.frostTint * float3(0.95, 0.975, 1.0);
    iceTint += float3(0.009, 0.017, 0.03) * (crystalField * 0.66 + frostVein * 0.18 + frostClusters * 0.10 + massCoverage * 0.06);
    iceTint += float3(0.005, 0.008, 0.016) * (edgeBand * 0.70 + grainCoverage * 0.10 + massCoverage * 0.18);
    iceTint += float3(0.012, 0.016, 0.022) * boundaryBreakup;
    iceTint += float3(0.024, 0.028, 0.034) * powderEdge;
    iceTint += float3(0.018, 0.022, 0.028) * crystalEdge;
    iceTint += float3(0.006, 0.008, 0.012) * thawEdgeEnvelope * grainCoverage;
    iceTint += float3(0.012, 0.014, 0.018) * heightBoost * frozenBody;
    iceTint += float3(0.012, 0.014, 0.018) * roughnessBoost * thawEdgeEnvelope;
    iceTint += float3(0.008, 0.01, 0.014) * aoBoost * frozenBody;
    iceTint += float3(0.06, 0.072, 0.09) * iceScatter * frozenBody;
    iceTint = mix(iceTint, iceTint * (iceColorPattern * float3(0.92, 0.96, 1.04)), 0.16 * frozenBody);
    iceTint += float3(1.0) * shimmer * uniforms.shimmerStrength;
    iceTint += float3(1.0) * iceSpecular * (0.18 + crystalEdge * 0.22 + thawEdgeEnvelope * 0.14);
    iceTint += float3(1.0) * boundaryRim * 0.03;
    iceTint += float3(1.0) * shimmerMask * uniforms.shimmerStrength * 0.02;
    iceTint = clamp(iceTint, 0.0, 1.0);

    float frozenCompositeAlpha = frozenFactor * frostCoverage * (0.18 + uniforms.baseFrozenOpacity * 0.42);
    float totalAlpha = clamp(overlayAlpha + frozenCompositeAlpha, 0.0, 1.0);
    float frostMix = clamp(overlayAlpha / max(totalAlpha, 0.0001), 0.0, 1.0);
    float3 finalColor = mix(frozenSource, iceTint, frostMix);

    return float4(finalColor, totalAlpha);
}

static uint2 clampedCoordinates(int2 gid, uint width, uint height) {
    return uint2(
        uint(clamp(gid.x, 0, int(width - 1))),
        uint(clamp(gid.y, 0, int(height - 1)))
    );
}

static float readHeat(texture2d<float, access::read> texture, int2 gid) {
    uint width = texture.get_width();
    uint height = texture.get_height();
    return texture.read(clampedCoordinates(gid, width, height)).r;
}

kernel void updateHeatMask(
    texture2d<float, access::read> sourceTexture [[texture(0)]],
    texture2d<float, access::write> destinationTexture [[texture(1)]],
    constant HeatUniforms &uniforms [[buffer(0)]],
    const device BrushStamp *brushStamps [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= destinationTexture.get_width() || gid.y >= destinationTexture.get_height()) {
        return;
    }

    float2 size = float2(destinationTexture.get_width(), destinationTexture.get_height());
    float2 uv = (float2(gid) + 0.5) / size;

    float center = readHeat(sourceTexture, int2(gid));
    float left = readHeat(sourceTexture, int2(gid) + int2(-1, 0));
    float right = readHeat(sourceTexture, int2(gid) + int2(1, 0));
    float up = readHeat(sourceTexture, int2(gid) + int2(0, -1));
    float down = readHeat(sourceTexture, int2(gid) + int2(0, 1));

    float neighborAverage = (left + right + up + down) * 0.25;
    float diffusedHeat = mix(center, neighborAverage, uniforms.diffusion);
    float heat = diffusedHeat * uniforms.decay;

    float2 scaledUV = uv;
    scaledUV.x *= uniforms.aspectRatio;

    float depositedHeat = 0.0;
    for (uint index = 0; index < uniforms.stampCount; ++index) {
        float2 scaledPoint = brushStamps[index].position;
        scaledPoint.x *= uniforms.aspectRatio;

        float distanceToBrush = distance(scaledUV, scaledPoint);
        float influence = 1.0 - smoothstep(uniforms.brushRadius * 0.2, uniforms.brushRadius, distanceToBrush);
        float localStrength = uniforms.brushStrength * brushStamps[index].strength;
        depositedHeat = max(depositedHeat, influence * localStrength);
    }

    heat = clamp(heat + depositedHeat, 0.0, 1.0);
    destinationTexture.write(float4(heat), gid);
}
