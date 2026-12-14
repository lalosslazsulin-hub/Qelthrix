#include <metal_stdlib>
#include <simd/simd.h>
using namespace metal;

constant float QEL_PI = 3.14159265359f;
constant float QEL_TAU = 6.28318530718f;
constant float QEL_HALF_PI = 1.57079632679f;
constant float QEL_EPSILON = 1e-5f;
constant uint QEL_MAX_LIGHTS = 8u;
constant uint QEL_MAX_DASH_SEGMENTS = 16u;
constant uint QEL_RAY_STEPS = 48u;

enum QelthrixBlendMode : uint {
    QEL_BLEND_OVER = 0u,
    QEL_BLEND_ADDITIVE = 1u,
    QEL_BLEND_SCREEN = 2u,
    QEL_BLEND_DIFFERENCE = 3u,
    QEL_BLEND_XRAY = 4u,
    QEL_BLEND_INVERT_LUMINANCE = 5u
};

enum QelthrixWireStyle : uint {
    QEL_STYLE_SOLID = 0u,
    QEL_STYLE_DASHED = 1u,
    QEL_STYLE_PULSING = 2u,
    QEL_STYLE_CHROMATIC = 3u,
    QEL_STYLE_BLUEPRINT = 4u,
    QEL_STYLE_ENERGY_FLOW = 5u
};

struct QelthrixFrameUniforms {
    float4x4 viewMatrix;
    float4x4 projectionMatrix;
    float4x4 viewProjectionMatrix;
    float4x4 inverseViewProjectionMatrix;
    float4 cameraPositionAndNear;
    float4 cameraForwardAndFar;
    float4 viewportAndInvViewport;
    float4 timeAndDelta;
    float4 baseWireColor;
    float4 secondaryWireColor;
    float4 accentPulseColor;
    float4 fogColorAndDensity;
    float thicknessPixels;
    float featherPixels;
    float depthBias;
    float opacity;
    float pulseSpeed;
    float pulseFrequency;
    float dashScale;
    float dashDutyCycle;
    float chromaticOffset;
    float fresnelPower;
    float xrayOcclusionAlpha;
    float glowIntensity;
    float scanlineStrength;
    float jitterAmplitude;
    float energyFlowSpeed;
    float adaptiveContrastBoost;
    uint blendMode;
    uint wireStyle;
    uint activeNodeCount;
    uint activeEdgeCount;
    uint activeLightCount;
    uint enableDepthAwareFade;
    uint enableSilhouetteBoost;
    uint enableSubpixelAA;
};

struct QelthrixNode {
    float4 positionAndRadius;
    float4 velocityAndPhase;
    float4 colorAndWeight;
    uint4 flagsAndHierarchy;
};

struct QelthrixEdge {
    uint sourceNodeIndex;
    uint targetNodeIndex;
    float restLength;
    float tension;
    float signalPhase;
    float thicknessMultiplier;
    uint category;
    uint flags;
};

struct QelthrixPointLight {
    float4 positionAndRadius;
    float4 colorAndIntensity;
};

struct QelthrixMeshVertex {
    float3 position [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 uv [[attribute(2)]];
    float4 color [[attribute(3)]];
};

struct QelthrixBarycentricVertex {
    float3 position;
    float3 normal;
    float3 barycentric;
    float3 edgeMask;
    float2 uv;
    float4 color;
    uint nodeId;
    uint pad0;
};

struct QelthrixNodeWireOut {
    float4 position [[position]];
    float3 worldPos;
    float3 worldNormal;
    float3 barycentric;
    float3 edgeMask;
    float2 uv;
    float2 screenUV;
    float4 color;
    float energy;
    float depthLinear;
    uint nodeId [[flat]];
    uint flags [[flat]];
};

struct QelthrixEdgeWireOut {
    float4 position [[position]];
    float3 worldPos;
    float2 quadCoord;
    float2 screenUV;
    float4 color;
    float edgeLength;
    float tension;
    float signalPhase;
    float thicknessMultiplier;
    float depthLinear;
    uint category [[flat]];
    uint flags [[flat]];
};

struct QelthrixFullscreenOut {
    float4 position [[position]];
    float2 uv;
};

struct QelthrixVolumeOut {
    float4 position [[position]];
    float2 uv;
    float3 rayOrigin;
    float3 rayDir;
};

struct QelthrixFragmentResult {
    float4 color [[color(0)]];
    float4 emissive [[color(1)]];
};

static inline float qelSaturate(float x) {
    return clamp(x, 0.0f, 1.0f);
}

static inline float3 qelSaturate3(float3 v) {
    return clamp(v, float3(0.0f), float3(1.0f));
}

static inline float qelLuminance(float3 rgb) {
    return dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
}

static inline float qelHash11(float p) {
    p = fract(p * 0.1031f);
    p *= p + 33.33f;
    p *= p + p;
    return fract(p);
}

static inline float qelHash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float qelHash31(float3 p3) {
    p3 = fract(p3 * 0.1031f);
    p3 += dot(p3, p3.zyx + 31.32f);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float qelValueNoise3D(float3 p) {
    float3 i = floor(p);
    float3 f = fract(p);
    f = f * f * (3.0f - 2.0f * f);

    float n000 = qelHash31(i + float3(0.0f, 0.0f, 0.0f));
    float n100 = qelHash31(i + float3(1.0f, 0.0f, 0.0f));
    float n010 = qelHash31(i + float3(0.0f, 1.0f, 0.0f));
    float n110 = qelHash31(i + float3(1.0f, 1.0f, 0.0f));
    float n001 = qelHash31(i + float3(0.0f, 0.0f, 1.0f));
    float n101 = qelHash31(i + float3(1.0f, 0.0f, 1.0f));
    float n011 = qelHash31(i + float3(0.0f, 1.0f, 1.0f));
    float n111 = qelHash31(i + float3(1.0f, 1.0f, 1.0f));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

static inline float qelFbm3D(float3 p) {
    float sum = 0.0f;
    float amp = 0.5f;
    float freq = 1.0f;
    for (uint i = 0u; i < 4u; ++i) {
        sum += amp * qelValueNoise3D(p * freq);
        freq *= 2.04f;
        amp *= 0.5f;
    }
    return sum;
}

static inline float qelLinearizeDepth(float depthSample, float nearPlane, float farPlane) {
    float z = depthSample;
    float denom = max(farPlane - z * (farPlane - nearPlane), QEL_EPSILON);
    return (nearPlane * farPlane) / denom;
}

static inline float3 qelReconstructWorldPos(float2 uv,
                                            float depthSample,
                                            constant QelthrixFrameUniforms& u) {
    float2 ndcXY = float2(uv.x * 2.0f - 1.0f, (1.0f - uv.y) * 2.0f - 1.0f);
    float4 clip = float4(ndcXY, depthSample, 1.0f);
    float4 world = u.inverseViewProjectionMatrix * clip;
    return world.xyz / max(world.w, QEL_EPSILON);
}

static inline float3 qelCosinePalette(float t, float3 a, float3 b, float3 c, float3 d) {
    return a + b * cos(QEL_TAU * (c * t + d));
}

static inline float qelBarycentricEdgeFactor(float3 bary,
                                             float3 edgeMask,
                                             float thicknessPx,
                                             float featherPx,
                                             bool subpixelAA) {
    float3 maskedBary = mix(float3(10.0f), bary, edgeMask);
    float3 fw = max(fwidth(maskedBary), float3(QEL_EPSILON));
    float3 scaledDist = maskedBary / fw;
    float minPixelDist = min(scaledDist.x, min(scaledDist.y, scaledDist.z));

    float halfWidth = max(thicknessPx * 0.5f, subpixelAA ? 0.35f : 0.5f);
    float feather = max(featherPx, 0.65f);
    float coverage = 1.0f - smoothstep(halfWidth - feather * 0.5f,
                                       halfWidth + feather * 0.5f,
                                       minPixelDist);
    if (subpixelAA && thicknessPx < 1.0f) {
        coverage *= clamp(thicknessPx, 0.15f, 1.0f);
    }
    return qelSaturate(coverage);
}

static inline float qelDashMask(float coordinate,
                                float scale,
                                float dutyCycle,
                                float speed,
                                float time) {
    float phase = fract((coordinate * scale) - time * speed);
    float edgeSoftness = 0.06f;
    float lead = smoothstep(0.0f, edgeSoftness, phase);
    float trail = 1.0f - smoothstep(dutyCycle - edgeSoftness, dutyCycle, phase);
    return qelSaturate(lead * trail);
}

static inline float3 qelResolveWireColor(float3 baseColor,
                                         float3 worldPos,
                                         float2 screenUV,
                                         float phaseOffset,
                                         float energy,
                                         constant QelthrixFrameUniforms& u) {
    float t = u.timeAndDelta.x;
    float3 result = baseColor;

    if (u.wireStyle == QEL_STYLE_PULSING) {
        float wave = 0.5f + 0.5f * sin(length(worldPos) * u.pulseFrequency - t * u.pulseSpeed + phaseOffset);
        result = mix(u.baseWireColor.rgb, u.accentPulseColor.rgb, wave * wave);
    } else if (u.wireStyle == QEL_STYLE_CHROMATIC) {
        float paletteT = fract(screenUV.x * 0.45f + screenUV.y * 0.35f + t * 0.12f + phaseOffset * 0.15f);
        float3 spectrum = qelCosinePalette(
            paletteT,
            float3(0.55f, 0.55f, 0.58f),
            float3(0.45f, 0.45f, 0.42f),
            float3(1.0f, 1.0f, 1.0f),
            float3(0.00f, 0.33f, 0.67f)
        );
        result = mix(baseColor, spectrum, 0.72f);
    } else if (u.wireStyle == QEL_STYLE_BLUEPRINT) {
        float grid = step(0.92f, fract(worldPos.x * 2.0f)) + step(0.92f, fract(worldPos.y * 2.0f));
        float3 bpTint = mix(float3(0.28f, 0.74f, 1.0f), float3(0.88f, 0.96f, 1.0f), qelSaturate(grid));
        result = mix(baseColor, bpTint, 0.8f);
    } else if (u.wireStyle == QEL_STYLE_ENERGY_FLOW) {
        float stream = fract(phaseOffset * 0.5f + dot(worldPos, float3(0.35f, 0.55f, 0.25f)) - t * u.energyFlowSpeed);
        float packet = pow(max(1.0f - abs(stream - 0.5f) * 2.0f, 0.0f), 4.0f);
        result = mix(u.secondaryWireColor.rgb, u.accentPulseColor.rgb * 1.65f, packet);
    }

    float boost = 1.0f + energy * 0.85f;
    return result * boost;
}

static inline float3 qelAdaptiveContrast(float3 wireRGB,
                                         float3 backdropRGB,
                                         float boostAmount) {
    float bgLuma = qelLuminance(backdropRGB);
    float wireLuma = qelLuminance(wireRGB);
    float contrastGap = abs(wireLuma - bgLuma);
    float3 inverted = float3(1.0f) - qelSaturate3(backdropRGB);
for (uint step = 0u; step < QEL_RAY_STEPS; ++step) {
float3 p = in.rayOrigin + in.rayDir * travel;
float d = qelEvaluateCageField(p, nodes, u.activeNodeCount, t);
glow += exp(-max(d, 0.0f) * 26.0f) * 0.032f;
if (d < 0.004f) {
hit = true;
hitPos = p;
break;
}
travel += max(d * 0.85f, 0.035f);
if (travel > 48.0f) {
break;
}
}
float n = qelFbm3D(hitPos * 1.6f + float3(0.0f, t * 0.25f, 0.0f));
float energy = qelSaturate(glow + (hit ? 0.68f : 0.0f));
if (energy <= 0.005f) {
discard_fragment();
}
float3 cageColor = mix(u.secondaryWireColor.rgb, u.accentPulseColor.rgb, n);
return float4(cageColor * energy * (1.0f + u.glowIntensity * 0.5f), energy * u.opacity);
}
vertex QelthrixFullscreenOut qelthrixFullscreenVertex(uint vertexID [[vertex_id]]) {
float2 pos = float2((vertexID << 1) & 2u, vertexID & 2u);
QelthrixFullscreenOut out;
out.position = float4(pos * 2.0f - 1.0f, 0.0f, 1.0f);
out.uv = float2(pos.x, 1.0f - pos.y);
return out;
}
fragment float4 qelthrixUniversalOverlayFragment(QelthrixFullscreenOut in [[stage_in]],
constant QelthrixFrameUniforms& u [[buffer(0)]],
texture2d<float, access::sample> sourceVisTex [[texture(0)]],
texture2d<float, access::sample> wirePassTex [[texture(1)]],
texture2d<float, access::sample> emissiveTex [[texture(2)]],
depth2d<float, access::sample> sceneDepthTex [[texture(3)]],
sampler linearSampler [[sampler(0)]]) {
float2 invRes = u.viewportAndInvViewport.zw;
float2 uv = in.uv;
float t = u.timeAndDelta.x;
float3 sourceRGB = sourceVisTex.sample(linearSampler, uv).rgb;
float4 wireSample = wirePassTex.sample(linearSampler, uv);
float chromaShift = u.chromaticOffset * invRes.x;
float wireR = wirePassTex.sample(linearSampler, uv + float2(chromaShift, 0.0f)).r;
float wireB = wirePassTex.sample(linearSampler, uv - float2(chromaShift, 0.0f)).b;
float3 dispersedWire = float3(wireR, wireSample.g, wireB);
float dC = sceneDepthTex.sample(linearSampler, uv);
float dL = sceneDepthTex.sample(linearSampler, uv - float2(invRes.x, 0.0f));
float dR = sceneDepthTex.sample(linearSampler, uv + float2(invRes.x, 0.0f));
float dU = sceneDepthTex.sample(linearSampler, uv - float2(0.0f, invRes.y));
float dD = sceneDepthTex.sample(linearSampler, uv + float2(0.0f, invRes.y));
float depthCrease = abs(dL + dR + dU + dD - 4.0f * dC);
float contourMask = smoothstep(0.0004f, 0.0045f, depthCrease);
float3 lumaKernel = float3(0.299f, 0.587f, 0.114f);
float lNW = dot(sourceVisTex.sample(linearSampler, uv + float2(-invRes.x, -invRes.y)).rgb, lumaKernel);
float lNE = dot(sourceVisTex.sample(linearSampler, uv + float2( invRes.x, -invRes.y)).rgb, lumaKernel);
float lSW = dot(sourceVisTex.sample(linearSampler, uv + float2(-invRes.x,  invRes.y)).rgb, lumaKernel);
float lSE = dot(sourceVisTex.sample(linearSampler, uv + float2( invRes.x,  invRes.y)).rgb, lumaKernel);
float sobelEdge = length(float2((lNE + lSE) - (lNW + lSW), (lSW + lSE) - (lNW + lNE)));
float autoTrace = smoothstep(0.14f, 0.42f, sobelEdge) * 0.35f;
float3 bloom = float3(0.0f);
static constant float2 kTapOffsets[8] = {
float2(-1.0f,  0.0f), float2( 1.0f,  0.0f),
float2( 0.0f, -1.0f), float2( 0.0f,  1.0f),
float2(-0.7f, -0.7f), float2( 0.7f, -0.7f),
float2(-0.7f,  0.7f), float2( 0.7f,  0.7f)
};
for (uint i = 0u; i < 8u; ++i) {
bloom += emissiveTex.sample(linearSampler, uv + kTapOffsets[i] * invRes * 2.5f).rgb;
}
bloom *= 0.125f;
float scanline = 1.0f - u.scanlineStrength * (0.5f + 0.5f * sin(uv.y * u.viewportAndInvViewport.y * QEL_PI + t * 4.0f));
float3 contourWire = qelResolveWireColor(u.baseWireColor.rgb,
float3(uv * 8.0f, dC * 12.0f),
uv,
qelHash21(floor(uv * 64.0f)),
contourMask,
u);
float combinedAlpha = qelSaturate(max(wireSample.a, max(contourMask * 0.55f, autoTrace)) * u.opacity);
float3 combinedWire = mix(contourWire, dispersedWire, qelSaturate(wireSample.a * 1.35f));
combinedWire = qelAdaptiveContrast(combinedWire, sourceRGB, u.adaptiveContrastBoost);
float3 result = qelCompositeOverBackdrop(sourceRGB, combinedWire, combinedAlpha, u.blendMode);
result += bloom * u.glowIntensity * scanline;
return float4(max(result, float3(0.0f)), 1.0f);
}
