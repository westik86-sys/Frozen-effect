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
    float baseOpacity;
    float revealStart;
    float revealEnd;
};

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
    float reveal = smoothstep(uniforms.revealStart, uniforms.revealEnd, heat);
    float overlayAlpha = uniforms.baseOpacity * (1.0 - reveal);
    return float4(uniforms.frostTint, overlayAlpha);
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
