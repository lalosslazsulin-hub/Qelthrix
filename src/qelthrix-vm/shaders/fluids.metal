#include <metal_stdlib>
using namespace metal;

struct FluidUniforms {
    float time;
    float2 resolution;
    float fluidAlpha;        // 0.0 when <= 10 files, ramps to 1.0
    float creationIntensity; // 0.0 -> 1.0+ based on newly created files
    float3 primaryColor;     // e.g., dominant file extension color
    float3 secondaryColor;   // e.g., accent color for newly created files
    int attractorCount;      // Up to 16 active/newly created node positions
};

struct FluidAttractor {
    float2 position; // Normalized screen space [0, 1]
    float weight;    // Higher for newly created files
};

struct FluidVertexOut {
    float4 position [[position]];
    float2 uv;
};

// Full-screen triangle without a vertex buffer
vertex FluidVertexOut fluidVertex(uint vertexID [[vertex_id]]) {
    FluidVertexOut out;
    float2 grid = float2((vertexID << 1) & 2, vertexID & 2);
    out.position = float4(grid * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
    out.uv = grid;
    return out;
}

// Fast 2D hash & value noise for organic fluid advection
float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// 4-octave Fractional Brownian Motion
float fbm(float2 p) {
    float value = 0.0;
    float amp = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        value += amp * noise(p);
        p = rot * p * 2.02;
        amp *= 0.5;
    }
    return value;
}

// Smooth minimum to blend fluid blobs together like liquid mercury
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

fragment float4 fluidFragment(
    FluidVertexOut in [[stage_in]],
    constant FluidUniforms &u [[buffer(0)]],
    constant FluidAttractor *attractors [[buffer(1)]]
) {
    // Early exit when <= 10 files are present
    if (u.fluidAlpha <= 0.001) {
        return float4(0.0);
    }

    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 uv = in.uv;
    float2 p = (uv - 0.5) * float2(aspect, 1.0);

    // Speed and swirl scale up with newly created files
    float flowSpeed = u.time * (0.18 + u.creationIntensity * 0.45);
    float warpStrength = 0.35 + u.creationIntensity * 0.85;

    // Domain warping (creates the fluid folding effect)
    float2 q = float2(
        fbm(p * 2.2 + float2(0.0, flowSpeed)),
        fbm(p * 2.2 + float2(5.2, -flowSpeed * 0.8))
    );

    float2 r = float2(
        fbm(p * 2.5 + warpStrength * q + float2(1.7, 9.2) + 0.15 * flowSpeed),
        fbm(p * 2.5 + warpStrength * q + float2(8.3, 2.8) - 0.12 * flowSpeed)
    );

    float fluidPattern = fbm(p * 2.0 + warpStrength * r);

    // Metaball field around active/created file nodes
    float field = 10.0;
    float blendRadius = 0.25 + u.creationIntensity * 0.25;

    for (int i = 0; i < u.attractorCount; i++) {
        float2 aPos = (attractors[i].position - 0.5) * float2(aspect, 1.0);
        // Distort attractor distance with the fluid warp so tendrils wrap around nodes
        float d = length(p - aPos + (r - 0.5) * 0.18) - (0.04 * attractors[i].weight);
        field = smin(field, d, blendRadius);
    }

    // Combine metaball proximity with ambient domain-warped fluid
    float nodeMask = smoothstep(0.35 + u.creationIntensity * 0.25, -0.05, field);
    float density = clamp(fluidPattern * (0.45 + 0.55 * nodeMask) * (0.6 + u.creationIntensity * 0.8), 0.0, 1.0);

    // Color gradient shifts toward secondaryColor as more files are created
    float3 fluidColor = mix(u.primaryColor, u.secondaryColor, clamp(fluidPattern * u.creationIntensity * 1.4, 0.0, 1.0));

    // Subtle specular highlight ridges on high-creation bursts
    float ridge = smoothstep(0.65, 0.95, density) * u.creationIntensity * 0.35;
    fluidColor += ridge;

    float finalAlpha = density * u.fluidAlpha * (0.25 + u.creationIntensity * 0.45);
    return float4(fluidColor * finalAlpha, finalAlpha); // Premultiplied alpha
}
