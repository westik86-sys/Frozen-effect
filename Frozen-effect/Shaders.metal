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

struct FragmentUniforms {
    float3 frostTint;
    float frostAlpha;
    float noiseScale;
    float crystalScale;
    float crystalStrength;
    float edgeIntensity;
    float edgeSoftness;
    float shimmerStrength;
    float revealStart;
    float revealEnd;
    float3 padding;
};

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
    constant FragmentUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler textureSampler(address::clamp_to_edge, filter::linear);
    float heat = maskTexture.sample(textureSampler, in.uv).r;

    float2 uv = in.uv;
    float macroNoise = fbm(uv * uniforms.noiseScale);
    float edgeWarp = (macroNoise - 0.5) * uniforms.edgeIntensity;
    float reveal = smoothstep(
        uniforms.revealStart + edgeWarp,
        uniforms.revealEnd + edgeWarp + uniforms.edgeSoftness,
        heat
    );

    float crystalField = ridgeNoise(uv * uniforms.crystalScale + macroNoise * 1.4);
    float softVariation = fbm(uv * (uniforms.noiseScale * 1.35) + float2(3.7, -1.8));
    float shimmer = valueNoise(uv * (uniforms.crystalScale * 0.65) + float2(8.0, 2.0));

    float density = 0.38 + macroNoise * 0.22 + crystalField * uniforms.crystalStrength;
    float residualFrost = (1.0 - reveal) + (1.0 - smoothstep(0.35, 0.9, heat)) * 0.14;
    float edgeBand = 1.0 - smoothstep(0.0, uniforms.edgeSoftness + 0.02, fabs(heat - uniforms.revealStart));

    float alphaDetail = density + softVariation * 0.05 + edgeBand * uniforms.edgeIntensity;
    float overlayAlpha = uniforms.frostAlpha * residualFrost * clamp(alphaDetail, 0.0, 1.25);
    overlayAlpha = clamp(overlayAlpha, 0.0, 1.0);

    float3 iceTint = uniforms.frostTint;
    iceTint += float3(0.018, 0.03, 0.05) * crystalField;
    iceTint += float3(0.01, 0.015, 0.025) * edgeBand;
    iceTint += float3(1.0) * shimmer * uniforms.shimmerStrength;
    iceTint = clamp(iceTint, 0.0, 1.0);

    return float4(iceTint, overlayAlpha);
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
    const device float2 *brushPoints [[buffer(1)]],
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
        float2 scaledPoint = brushPoints[index];
        scaledPoint.x *= uniforms.aspectRatio;

        float distanceToBrush = distance(scaledUV, scaledPoint);
        float influence = 1.0 - smoothstep(uniforms.brushRadius * 0.2, uniforms.brushRadius, distanceToBrush);
        depositedHeat = max(depositedHeat, influence * uniforms.brushStrength);
    }

    heat = clamp(heat + depositedHeat, 0.0, 1.0);
    destinationTexture.write(float4(heat), gid);
}
