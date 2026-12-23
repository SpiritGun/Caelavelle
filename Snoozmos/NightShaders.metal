#include <metal_stdlib>
using namespace metal;

// The entrance is a line-for-line port of the prototype's WebGL pipeline. Everything works
// on sRGB-encoded values, as WebGL and CSS do, so no texture may use an _srgb format.

struct NightUniforms {
    float2 resolution; // light pass size in pixels
    float2 light;      // origin at the bottom left, as in WebGL
    float2 viewport;   // screen size in points
    float2 camera;     // parallax in points
    float time;        // fraction of a second, for the grain
    float clock;       // seconds
    float fade;        // visibility of the title and its light
    float hold;        // opacity of the black veil while SLEEP is held
    float breath;
    float depth;       // 0 at the title, 1 in the star field
    float passage;     // seconds since the tap
    float scale;       // pixels per point
    float zoom;        // slight magnification while waking
    float blur;        // softness in points while waking
    float dark;        // true black above everything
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
                              constant NightUniforms &u [[buffer(0)]],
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

    return float4(color, 1.0);
}

// Pass 2 draws these layers to the screen, back to front, with premultiplied alpha.

static float eased(float x) { return smoothstep(0.0, 1.0, x); }

static float3 strand(float2 p, constant NightUniforms &u, float base, float freq, float amp,
                     float speed, float phase, float width, float3 color) {
    float swell = 0.65 + 0.55 * u.breath;
    float a = p.x * freq + u.clock * speed + phase;
    float b = p.x * freq * 0.55 - u.clock * speed * 0.7;
    float y = u.viewport.y * base - u.camera.y * 0.45 + sin(a) * amp * swell + cos(b) * amp * 0.45;
    float slope = cos(a) * freq * amp * swell - sin(b) * freq * 0.55 * amp * 0.45;
    float d = abs(p.y - y) / sqrt(1.0 + slope * slope);
    float line = saturate((width * 0.5 - d) * u.scale + 0.5);
    float glow = 0.0488 * width * exp(-d * d / 40.5);
    return color * (line + glow);
}

/// Night behind the title: warm fog and three slow strands of light.
fragment float4 entranceSpace(Fragment in [[stage_in]],
                              constant NightUniforms &u [[buffer(0)]]) {
    float2 p = float2(in.uv.x, 1.0 - in.uv.y) * u.viewport;
    float3 color = float3(5.0, 5.0, 7.0) / 255.0;

    float radius = min(u.viewport.x, u.viewport.y) * (0.14 + 0.055 * u.breath);
    float horizon = u.viewport.y * (0.58 - 0.07 * u.depth) - u.camera.y;
    float2 heart = float2(u.viewport.x * 0.5 - u.camera.x, horizon - radius * 0.22);
    float inner = radius * 0.15;
    float outer = max(u.viewport.x, u.viewport.y) * 0.55;
    float g = saturate((length(p - heart) - inner) / (outer - inner));
    float4 amber = float4(float3(245.0, 166.0, 35.0) / 255.0, 0.045 + 0.025 * u.breath);
    float4 clay = float4(float3(224.0, 122.0, 95.0) / 255.0, 0.022 + 0.012 * u.breath);
    float4 fog = g < 0.35 ? mix(amber, clay, g / 0.35)
                          : mix(clay, float4(color, 0.0), (g - 0.35) / 0.65);
    color = mix(color, fog.rgb, fog.a);

    color += strand(p, u, 0.44, 0.0038, 28.0, 0.55, 0.0, 1.4, float3(245.0, 166.0, 35.0) / 255.0 * 0.14);
    color += strand(p, u, 0.52, 0.0029, 36.0, 0.42, 2.1, 1.8, float3(224.0, 122.0, 95.0) / 255.0 * 0.11);
    color += strand(p, u, 0.59, 0.0044, 22.0, 0.68, 4.2, 1.1, float3(232.0, 213.0, 196.0) / 255.0 * 0.09);

    // One level of dither keeps these very dark gradients from banding.
    color += (hash(p) - 0.5) / 255.0;
    return float4(color, 1.0);
}

/// The light canvas with CSS brightness(1.85). It rises and grows as the viewer passes through,
/// and comes back into focus on waking.
fragment float4 entranceComposite(Fragment in [[stage_in]],
                                  constant NightUniforms &u [[buffer(0)]],
                                  texture2d<float> light [[texture(0)]]) {
    float2 fromTop = float2(in.uv.x, 1.0 - in.uv.y);
    float2 source = (fromTop - 0.5 + float2(0.0, 0.14 * u.depth)) / ((1.0 + 1.45 * u.depth) * u.zoom) + 0.5;

    float3 sum = float3(0.0);
    if (u.blur < 0.05) {
        sum = saturate(light.sample(linearClamp, source).rgb * 1.85);
    } else {
        // A Gaussian gathered along a golden-angle spiral, out to twice its radius.
        float weight = 0.0;
        for (int i = 0; i < 48; i++) {
            float r = 2.0 * sqrt((float(i) + 0.5) / 48.0);
            float angle = float(i) * 2.39996;
            float2 offset = float2(cos(angle), sin(angle)) * r * u.blur / u.viewport;
            float w = exp(-r * r * 0.5);
            sum += saturate(light.sample(linearClamp, source + offset).rgb * 1.85) * w;
            weight += w;
        }
        sum /= weight;
    }
    return float4(sum * u.fade, u.fade);
}

// Sprites. Matches `Sprite` in Stardust.swift: 64 bytes, points with y pointing down.

struct Sprite {
    float2 center;
    float2 axisX;
    float2 axisY;
    float alpha;
    float unused;
    float4 color;
    float4 shape;
};

struct Particle {
    float4 position [[position]];
    float2 local; // -1 to 1 across the quad, y down
    float alpha [[flat]];
    float4 color [[flat]];
    float4 shape [[flat]];
};

static Particle makeParticle(uint id, Sprite sprite, constant NightUniforms &u) {
    Particle out;
    out.local = float2(id & 1, id >> 1) * 2.0 - 1.0;
    float2 p = (sprite.center + sprite.axisX * out.local.x + sprite.axisY * out.local.y) / u.viewport;
    out.position = float4(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0);
    out.alpha = sprite.alpha;
    out.color = sprite.color;
    out.shape = sprite.shape;
    return out;
}

static Sprite makeDot(float2 center, float radius, float alpha, float4 color) {
    Sprite dot;
    dot.center = center;
    dot.axisX = float2(radius + 1.0, 0.0);
    dot.axisY = float2(0.0, radius + 1.0);
    dot.alpha = alpha;
    dot.unused = 0.0;
    dot.color = color;
    dot.shape = float4(radius, radius + 1.0, 0.0, 0.0);
    return dot;
}

vertex Particle spriteVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                             constant NightUniforms &u [[buffer(0)]],
                             const device Sprite *sprites [[buffer(1)]]) {
    return makeParticle(id, sprites[instance], u);
}

fragment float4 fillFragment(Particle in [[stage_in]]) {
    return float4(in.color.rgb, 1.0) * in.alpha;
}

/// A square of half side shape.x inside a quad of half side shape.y.
fragment float4 speckFragment(Particle in [[stage_in]],
                              constant NightUniforms &u [[buffer(0)]]) {
    float2 edge = saturate((in.shape.x - abs(in.local * in.shape.y)) * u.scale + 0.5);
    float widest = min(1.0, in.shape.x * 2.0 * u.scale);
    float coverage = min(edge.x, widest) * min(edge.y, widest);
    return float4(in.color.rgb, 1.0) * (in.alpha * coverage);
}

/// A disc of radius shape.x inside a quad of half side shape.y.
fragment float4 dotFragment(Particle in [[stage_in]],
                            constant NightUniforms &u [[buffer(0)]]) {
    float coverage = saturate((in.shape.x - length(in.local) * in.shape.y) * u.scale + 0.5);
    return float4(in.color.rgb, 1.0) * (in.alpha * coverage);
}

/// Full strength at the center, through two (distance, strength) stops, to nothing at the edge.
fragment float4 glowFragment(Particle in [[stage_in]]) {
    float d = length(in.local);
    float4 s = in.shape;
    float strength;
    if (d < s.x) {
        strength = mix(1.0, s.y, d / s.x);
    } else if (d < s.z) {
        strength = mix(s.y, s.w, (d - s.x) / (s.z - s.x));
    } else {
        strength = mix(s.w, 0.0, saturate((d - s.z) / (1.0 - s.z)));
    }
    return float4(in.color.rgb, 1.0) * (in.alpha * strength);
}

constexpr sampler pictureSampler(filter::linear, mip_filter::linear, address::clamp_to_zero);

fragment float4 pictureFragment(Particle in [[stage_in]],
                                texture2d<float> picture [[texture(0)]]) {
    return picture.sample(pictureSampler, in.local * 0.5 + 0.5) * in.alpha;
}

/// Lettering stored as coverage and tinted here.
fragment float4 letteringFragment(Particle in [[stage_in]],
                                  texture2d<float> picture [[texture(0)]]) {
    float coverage = picture.sample(pictureSampler, in.local * 0.5 + 0.5).r;
    return float4(in.color.rgb, 1.0) * (in.alpha * coverage);
}

static float distanceToSegment(float2 p, float4 segment) {
    float2 along = segment.zw - segment.xy;
    float t = saturate(dot(p - segment.xy, along) / max(dot(along, along), 1e-6));
    return length(p - segment.xy - along * t);
}

// Countdown digits. Each is prepared once as distances to its stroke, so it stays sharp
// from a point of light to larger than the screen.

constant float numeralReach = 75.0;

struct SegmentRange {
    uint first;
    uint count;
};

fragment float4 numeralDistance(Fragment in [[stage_in]],
                                constant SegmentRange &range [[buffer(0)]],
                                const device float4 *segments [[buffer(1)]]) {
    float2 p = (float2(in.uv.x, 1.0 - in.uv.y) * 2.0 - 1.0) * numeralReach;
    float nearest = 1000.0;
    for (uint i = range.first; i < range.first + range.count; i++) {
        nearest = min(nearest, distanceToSegment(p, segments[i]));
    }
    return float4(nearest, 0.0, 0.0, 1.0);
}

/// shape.x is the digit and shape.y the size of one unit in points.
fragment float4 numeralFragment(Particle in [[stage_in]],
                                constant NightUniforms &u [[buffer(0)]],
                                texture2d_array<float> digits [[texture(0)]]) {
    float distance = digits.sample(linearClamp, in.local * 0.5 + 0.5, uint(in.shape.x)).r;
    float fromEdge = (distance - 2.5) * in.shape.y; // points outside the stroke
    float stroke = saturate(0.5 - fromEdge * u.scale);

    // The prototype's soft shadow: 40% orange, blurred by 2.5 points.
    float thickness = min(1.0, 5.0 * in.shape.y / 6.3);
    float glow = 0.4 * thickness / (1.0 + exp(fromEdge * 0.68));
    glow *= 1.0 - smoothstep(0.8, 1.0, max(abs(in.local.x), abs(in.local.y)));

    float3 color = mix(float3(1.0, 0.612, 0.259) * glow, in.color.rgb, stroke);
    return float4(color, mix(glow, 1.0, stroke)) * in.alpha;
}

/// The dark hint of a head with one closed eyelid, baked into the bed.
fragment float4 eyelidFragment(Particle in [[stage_in]]) {
    float2 p = in.local * 36.0;
    float t = saturate((length(p - float2(1.0, 0.0)) - 3.0) / 31.0);
    float veil = t < 0.52 ? mix(0.980, 0.808, t / 0.52) : mix(0.808, 0.0, (t - 0.52) / 0.48);
    float4 color = float4(float3(11.0, 10.0, 23.0) / 255.0, 1.0) * veil;

    float nearest = 1000.0;
    float2 previous = float2(-9.0, -3.0);
    for (int i = 1; i <= 12; i++) {
        float s = float(i) / 12.0;
        float2 next = float2(-9.0, -3.0) * ((1.0 - s) * (1.0 - s))
            + float2(1.0, 6.0) * (2.0 * s * (1.0 - s)) + float2(12.0, -3.0) * (s * s);
        nearest = min(nearest, distanceToSegment(p, float4(previous, next)));
        previous = next;
    }
    float lid = saturate((1.075 - nearest) * 2.0 + 0.5) * 0.79;
    return color * (1.0 - lid) + float4(1.0, 0.925, 0.792, 1.0) * lid;
}

/// 260 fine points that settle into place as the viewer arrives.
vertex Particle dustVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                           constant NightUniforms &u [[buffer(0)]]) {
    float j = float(instance);
    float t = u.clock * 0.28 + j * 17.32;
    float z = (1.0 - u.depth) * (0.2 + 0.06 * float(instance % 6));
    float2 spread = float2(fract(j * 0.618034), fract(j * 0.41357)) - 0.5;
    float2 center = u.viewport * (0.5 + spread / (1.0 + z) + float2(0.0, 0.24 * z))
        + float2(6.0 * cos(t * 0.46), 8.0 * sin(t * 0.6));
    float alpha = (0.38 + 0.26 * sin(t)) * (1.0 - u.fade);
    float4 color = instance % 3 == 0 ? float4(1.0, 0.957, 0.875, 1.0) : float4(1.0, 0.769, 0.510, 1.0);
    return makeParticle(id, makeDot(center, 0.35 + float(instance % 11) * 0.075, alpha, color), u);
}

constant float2 motePaths[12] = {
    float2(0.012, -0.01), float2(-0.56, 0.13), float2(0.19, -0.61), float2(0.58, -0.1),
    float2(-0.13, 0.58), float2(-0.41, -0.44), float2(0.45, 0.41), float2(0.03, -0.07),
    float2(-0.52, 0.36), float2(0.43, -0.4), float2(0.01, 0.57), float2(-0.06, -0.56)
};

/// Twelve foreground motes that approach from different directions and soften as they pass.
vertex Particle moteVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                           constant NightUniforms &u [[buffer(0)]]) {
    float i = float(instance);
    float life = fract(u.passage / (17.0 + float(instance % 5) * 1.71) + i * 0.618034);
    float q = 0.14 / (1.0 - 0.86 * life);
    float radius = 6.0 + q * q * 58.0;

    Sprite mote;
    mote.center = u.viewport * (float2(0.5, 0.48) + motePaths[instance] * q)
        + float2(sin(i * 4.0 + life * 4.0) * 12.0, cos(i * 3.0 + life * 4.0) * 10.0) - u.camera * q;
    mote.axisX = float2(radius, 0.0);
    mote.axisY = float2(0.0, radius);
    mote.alpha = 0.83 * eased(u.passage / 3.3) * eased(life / 0.24) * (1.0 - eased((life - 0.74) / 0.26));
    mote.unused = 0.0;
    mote.color = instance % 3 == 0 ? float4(0.722, 0.875, 1.0, 0.400) : float4(1.0, 0.749, 0.400, 0.361);
    mote.shape = float4(0.14 + 0.17 * eased((life - 0.69) / 0.31), 0.0, 0.0, 0.0);
    return makeParticle(id, mote, u);
}

fragment float4 moteFragment(Particle in [[stage_in]]) {
    float d = length(in.local);
    float4 heart = float4(1.0, 0.965, 0.843, 1.0);
    float4 core = float4(1.0, 0.898, 0.690, 1.0);
    float4 glow = float4(0.929, 0.667, 0.333, 0.110);
    float haloStop = in.shape.x;

    float4 color;
    if (d < 0.055) {
        color = mix(heart, core, d / 0.055);
    } else if (d < haloStop) {
        color = mix(core, in.color, (d - 0.055) / (haloStop - 0.055));
    } else if (d < 0.45) {
        color = mix(in.color, glow, (d - haloStop) / (0.45 - haloStop));
    } else {
        color = mix(glow, float4(glow.rgb, 0.0), saturate((d - 0.45) / 0.55));
    }
    float alpha = color.a * in.alpha;
    return float4(color.rgb * alpha, alpha);
}

/// The page above every canvas: the hold veil, .crt-scanlines, .crt-vignette and the black of
/// sleep, folded into one premultiplied layer.
fragment float4 entranceFinish(Fragment in [[stage_in]],
                               constant NightUniforms &u [[buffer(0)]]) {
    float row = fmod((1.0 - in.uv.y) * u.viewport.y, 4.0);
    float scanline = 1.0 - 0.45 * 0.22 * saturate(row - 2.0);

    float edge = length((in.uv - 0.5) * M_SQRT2_F);
    float shade = edge < 0.85
        ? 0.72 * saturate((edge - 0.45) / 0.40)
        : mix(0.72, 0.96, saturate((edge - 0.85) / 0.15));

    float light = 1.0 - u.dark;
    float through = (1.0 - u.hold) * scanline * (1.0 - shade) * light;
    return float4(float3(5.0, 5.0, 7.0) / 255.0 * shade * light, 1.0 - through);
}
