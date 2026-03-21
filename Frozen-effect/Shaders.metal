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

struct BrushUniforms {
    float2 currentPoint;
    float2 previousPoint;
    float brushRadius;
    float heatStrength;
    float dissipation;
    uint isActive;
    float aspectRatio;
    float2 padding;
};

struct FragmentUniforms {
    float3 frostTint;
    float baseOpacity;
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
    float overlayAlpha = uniforms.baseOpacity * (1.0 - heat);
    return float4(uniforms.frostTint, overlayAlpha);
}

static float distanceToSegment(float2 point, float2 a, float2 b) {
    float2 ab = b - a;
    float lengthSquared = max(dot(ab, ab), 0.000001);
    float t = clamp(dot(point - a, ab) / lengthSquared, 0.0, 1.0);
    float2 projected = a + ab * t;
    return distance(point, projected);
}

kernel void updateHeatMask(
    texture2d<float, access::read> sourceTexture [[texture(0)]],
    texture2d<float, access::write> destinationTexture [[texture(1)]],
    constant BrushUniforms &brush [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= destinationTexture.get_width() || gid.y >= destinationTexture.get_height()) {
        return;
    }

    float2 size = float2(destinationTexture.get_width(), destinationTexture.get_height());
    float2 uv = (float2(gid) + 0.5) / size;

    float previousHeat = sourceTexture.read(gid).r;
    float heat = previousHeat * brush.dissipation;

    if (brush.isActive == 1) {
        float2 scaledUV = uv;
        float2 scaledCurrent = brush.currentPoint;
        float2 scaledPrevious = brush.previousPoint;
        scaledUV.x *= brush.aspectRatio;
        scaledCurrent.x *= brush.aspectRatio;
        scaledPrevious.x *= brush.aspectRatio;

        float segmentDistance = distanceToSegment(scaledUV, scaledPrevious, scaledCurrent);
        float falloff = 1.0 - smoothstep(brush.brushRadius * 0.15, brush.brushRadius, segmentDistance);
        heat = max(heat, falloff * brush.heatStrength + previousHeat);
    }

    destinationTexture.write(float4(clamp(heat, 0.0, 1.0)), gid);
}
