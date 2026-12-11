#include <metal_stdlib>
using namespace metal;

// Must match the Swift GPUInstanceData layout
struct NodeInstance {
    float2 position;
    float radius;
    uint colorHex;
};

struct Uniforms {
    float2 viewportSize;
    float2 cameraOffset;
    float cameraZoom;
};

struct VertexOut {
    float4 position [[position]];
    float2 localPos;
    float4 color;
};

float4 unpackHexColor(uint hex) {
    float r = float((hex >> 16) & 0xFF) / 255.0;
    float g = float((hex >> 8)  & 0xFF) / 255.0;
    float b = float(hex & 0xFF) / 255.0;
    return float4(r, g, b, 1.0);
}

vertex VertexOut qelthrix_vertex(
    uint vertexID [[vertex_id]],
    uint instanceID [[instance_id]],
    constant NodeInstance *instances [[buffer(0)]],
    constant Uniforms &uniforms [[buffer(1)]]
) {
    // 2-triangle quad covering [-1, 1]
    constexpr float2 quadVertices[6] = {
        float2(-1.0, -1.0), float2( 1.0, -1.0), float2(-1.0,  1.0),
        float2(-1.0,  1.0), float2( 1.0, -1.0), float2( 1.0,  1.0)
    };

    NodeInstance node = instances[instanceID];
    float2 local = quadVertices[vertexID];

    // Transform world coordinates to Normalized Device Coordinates (NDC)
    float2 worldPos = (node.position + local * node.radius + uniforms.cameraOffset) * uniforms.cameraZoom;
    float2 ndc = worldPos / (uniforms.viewportSize * 0.5);

    VertexOut out;
    out.position = float4(ndc.x, -ndc.y, 0.0, 1.0);
    out.localPos = local;
    out.color = unpackHexColor(node.colorHex);
    return out;
}

fragment float4 qelthrix_fragment(VertexOut in [[stage_in]]) {
    float dist = length(in.localPos);
    
    // Discard outside the circle and apply smooth anti-aliasing at the edge
    if (dist > 1.0) {
        discard_fragment();
    }
    float alpha = 1.0 - smoothstep(0.88, 1.0, dist);
    return float4(in.color.rgb, in.color.a * alpha);
}
