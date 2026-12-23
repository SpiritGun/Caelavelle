#include <metal_stdlib>
using namespace metal;

// A line-for-line port of the prototype's entrance pipeline. Everything works on
// sRGB-encoded values, as WebGL and CSS do, so no texture may use an _srgb format.

struct EntranceUniforms {
    float2 resolution; // light pass size in pixels
    float2 light;      // origin at the bottom left, as in WebGL
    float2 viewport;   // screen size in points
    float time;
    float fade;
    float hold;        // opacity of the black veil while SLEEP is held
};

struct Fragment {
    float4 position [[position]];
    float2 uv; // origin at the bottom left
};

vertex Fragment entranceVertex(uint id [[vertex_id]]) {
    float2 corner = float2(id & 1, id >> 1);
    Fragment out;
    out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    out.uv = corner;
    return out;
}

constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);

static float occlusion(texture2d<float> mask, float2 uv) {
    return mask.sample(linearClamp, float2(uv.x, 1.0 - uv.y)).r;
}

static float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453123);
}

/// Pass 1: the 64-sample volumetric light, drawn offscreen at 1.5x.
fragment float4 entranceLight(Fragment in [[stage_in]],
                              constant EntranceUniforms &u [[buffer(0)]],
                              texture2d<float> mask [[texture(0)]]) {
    float2 uv = in.uv;
    float2 aspect = float2(u.resolution.x / u.resolution.y, 1.0);
    float2 delta = (uv - u.light) * (0.94 / 64.0);
    float2 sampleUV = uv;
    float illumination = 1.0;
    float rays = 0.0;

    for (int i = 0; i < 64; i++) {
        sampleUV -= delta;
        float2 clamped = saturate(sampleUV);
        float sourceGlow = exp(-length((clamped - u.light) * aspect) * 2.9);
        rays += (1.0 - occlusion(mask, clamped) * 0.92) * sourceGlow * illumination * 0.029;
        illumination *= 0.972;
    }

    float centerDistance = length((uv - float2(0.5, 0.52)) * aspect);
    float ambientFog = exp(-centerDistance * 1.95) * 0.28;

    float3 background = float3(0.02, 0.02, 0.032);
    float3 rayColor = mix(float3(0.14, 0.22, 0.44), float3(0.82, 0.58, 0.30), 0.38);
    float3 color = background + rayColor * (rays * 1.45 + ambientFog);

    color = mix(color, background * 0.45, occlusion(mask, uv) * 0.78);
    color += (hash(uv * u.resolution + fract(u.time)) - 0.5) * 0.045;
    color *= 0.45 + 0.55 * (1.0 - smoothstep(0.25, 1.25, centerDistance));

    return float4(color * u.fade, u.fade);
}

/// Pass 2: the page around the canvas. CSS brightness(1.85), the hold veil, the
/// .crt-scanlines overlay and the .crt-vignette overlay, in that order.
fragment float4 entranceComposite(Fragment in [[stage_in]],
                                  constant EntranceUniforms &u [[buffer(0)]],
                                  texture2d<float> light [[texture(0)]]) {
    float2 fromTop = float2(in.uv.x, 1.0 - in.uv.y);
    float3 color = saturate(light.sample(linearClamp, fromTop).rgb * 1.85);
    color *= 1.0 - u.hold;

    float row = fmod(fromTop.y * u.viewport.y, 4.0);
    color *= 1.0 - 0.45 * 0.22 * saturate(row - 2.0);

    float edge = length((in.uv - 0.5) * M_SQRT2_F);
    float shade = edge < 0.85
        ? 0.72 * saturate((edge - 0.45) / 0.40)
        : mix(0.72, 0.96, saturate((edge - 0.85) / 0.15));
    color = mix(color, float3(5.0, 5.0, 7.0) / 255.0, shade);

    return float4(color, 1.0);
}
