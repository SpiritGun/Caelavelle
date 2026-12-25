#include <metal_stdlib>
using namespace metal;

// The light behind the title is a line-for-line port of the prototype's WebGL pipeline. Everything works
// on sRGB-encoded values, as WebGL and CSS do, so no texture may use an _srgb format.

struct NightUniforms {
    float2 resolution; // light pass size in pixels
    float2 light;      // origin at the bottom left, as in WebGL
    float2 viewport;   // screen size in points
    float time;        // fraction of a second, for the grain
    float clock;       // seconds
    float fade;        // visibility of the light behind the title
    float breath;
    float depth;       // 0 near the moon, 1 in the star field
    float passage;     // seconds since the tap
    float scale;       // pixels per point
    float zoom;        // slight magnification of the title
    float blur;        // softness of the light in points
    float unused;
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

/// Night behind the title, with a little warm fog.
fragment float4 entranceSpace(Fragment in [[stage_in]],
                              constant NightUniforms &u [[buffer(0)]]) {
    float2 p = float2(in.uv.x, 1.0 - in.uv.y) * u.viewport;
    float3 color = float3(5.0, 5.0, 7.0) / 255.0;

    float radius = min(u.viewport.x, u.viewport.y) * (0.14 + 0.055 * u.breath);
    float horizon = u.viewport.y * (0.58 - 0.07 * u.depth);
    float2 heart = float2(u.viewport.x * 0.5, horizon - radius * 0.22);
    float inner = radius * 0.15;
    float outer = max(u.viewport.x, u.viewport.y) * 0.55;
    float g = saturate((length(p - heart) - inner) / (outer - inner));
    float4 amber = float4(float3(245.0, 166.0, 35.0) / 255.0, 0.045 + 0.025 * u.breath);
    float4 clay = float4(float3(224.0, 122.0, 95.0) / 255.0, 0.022 + 0.012 * u.breath);
    float4 fog = g < 0.35 ? mix(amber, clay, g / 0.35)
                          : mix(clay, float4(color, 0.0), (g - 0.35) / 0.65);
    color = mix(color, fog.rgb, fog.a);

    // One level of dither keeps these very dark gradients from banding.
    color += (hash(p) - 0.5) / 255.0;
    return float4(color, 1.0);
}

/// The light canvas with CSS brightness(1.85), slowly growing and coming into focus.
fragment float4 entranceComposite(Fragment in [[stage_in]],
                                  constant NightUniforms &u [[buffer(0)]],
                                  texture2d<float> light [[texture(0)]]) {
    float2 fromTop = float2(in.uv.x, 1.0 - in.uv.y);
    float2 source = (fromTop - 0.5) / u.zoom + 0.5;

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

/// A thin, soft ring that widens like pressure in the air.
fragment float4 waveFragment(Particle in [[stage_in]]) {
    float d = length(in.local);
    float strength = d < 0.63 ? mix(0.0, 0.035, saturate((d - 0.45) / 0.18))
                   : d < 0.78 ? mix(0.035, 0.19, (d - 0.63) / 0.15)
                   : d < 0.88 ? mix(0.19, 0.32, (d - 0.78) / 0.1)
                   : d < 0.96 ? mix(0.32, 0.06, (d - 0.88) / 0.08)
                   : mix(0.06, 0.0, saturate((d - 0.96) / 0.04));
    float3 color = mix(float3(1.0, 0.757, 0.475), float3(1.0, 0.922, 0.761), saturate((d - 0.63) / 0.25));
    return float4(color, 1.0) * (in.alpha * strength);
}

/// A four-pointed star with half axes shape.xy inside a quad with half sides shape.zw.
fragment float4 starFragment(Particle in [[stage_in]],
                             constant NightUniforms &u [[buffer(0)]]) {
    float2 p = abs(in.local * in.shape.zw) / in.shape.xy;
    float edge = pow(max(p.x, 1e-4), 0.81) + pow(max(p.y, 1e-4), 0.81);
    float coverage = saturate((1.0 - edge) * in.shape.x * u.scale + 0.5);
    return float4(in.color.rgb, 1.0) * (in.alpha * coverage);
}

/// Full strength in the middle, falling away slowly over a long distance.
fragment float4 bloomFragment(Particle in [[stage_in]]) {
    float d = length(in.local);
    float strength = d < 0.18 ? mix(1.0, 0.68, d / 0.18)
                   : d < 0.46 ? mix(0.68, 0.31, (d - 0.18) / 0.28)
                   : d < 0.76 ? mix(0.31, 0.078, (d - 0.46) / 0.3)
                   : mix(0.078, 0.0, saturate((d - 0.76) / 0.24));
    return float4(in.color.rgb, 1.0) * (in.alpha * strength);
}

/// A soft circle that begins at shape.x, is brightest at shape.y and ends at the edge.
fragment float4 ringFragment(Particle in [[stage_in]]) {
    float d = length(in.local);
    float strength = d < in.shape.y ? saturate((d - in.shape.x) / (in.shape.y - in.shape.x))
                                    : saturate((1.0 - d) / (1.0 - in.shape.y));
    return float4(in.color.rgb, 1.0) * (in.alpha * strength);
}

/// One strip of an aurora: nothing at the top, brightest near its foot. Half width shape.x in a quad of shape.y.
fragment float4 curtainFragment(Particle in [[stage_in]],
                                constant NightUniforms &u [[buffer(0)]]) {
    float y = in.local.y * 0.5 + 0.5;
    float strength = y < 0.55 ? 0.28 * y / 0.55
                   : y < 0.76 ? mix(0.28, 0.55, (y - 0.55) / 0.21)
                   : 0.55 * saturate((1.0 - y) / 0.24);
    float coverage = min(saturate((in.shape.x - abs(in.local.x * in.shape.y)) * u.scale + 0.5),
                         in.shape.x * 2.0 * u.scale);
    return float4(in.color.rgb, 1.0) * (in.alpha * strength * coverage);
}

/// The depth of space behind the moon.
fragment float4 moonDepthFragment(Particle in [[stage_in]],
                                  constant NightUniforms &u [[buffer(0)]]) {
    float d = length(in.local * u.viewport) / length(u.viewport);
    float3 a = float3(25.0, 40.0, 61.0), b = float3(16.0, 28.0, 43.0);
    float3 c = float3(8.0, 14.0, 25.0), e = float3(3.0, 5.0, 10.0);
    float3 color = d < 0.22 ? mix(a, b, d / 0.22)
                 : d < 0.52 ? mix(b, c, (d - 0.22) / 0.3) : mix(c, e, saturate((d - 0.52) / 0.48));
    // One level of dither keeps this dark gradient from banding.
    return float4((color + hash(in.position.xy) - 0.5) / 255.0, 1.0) * in.alpha;
}

/// Matte violet between two scenes.
fragment float4 violetFragment(Particle in [[stage_in]]) {
    float d = length((in.local * 0.5 + float2(0.0, 0.02)) / (float2(0.5, 0.52) * M_SQRT2_F));
    float3 a = float3(117.0, 105.0, 130.0), b = float3(81.0, 73.0, 99.0), c = float3(49.0, 44.0, 66.0);
    float3 e = float3(25.0, 25.0, 40.0), f = float3(16.0, 16.0, 29.0);
    float3 color = d < 0.32 ? mix(a, b, d / 0.32)
                 : d < 0.60 ? mix(b, c, (d - 0.32) / 0.28)
                 : d < 0.85 ? mix(c, e, (d - 0.60) / 0.25) : mix(e, f, saturate((d - 0.85) / 0.15));
    return float4((color + hash(in.position.xy) - 0.5) / 255.0, 1.0) * in.alpha;
}

constexpr sampler cloudSampler(filter::linear, address::repeat);

/// The layered noise of `Mist.clouds`, in its own range of -1.3 to 1.3.
static float cloudAt(texture2d<float> clouds, float2 p) {
    return clouds.sample(cloudSampler, (p + 0.5) / 256.0).r * 2.6 - 1.3;
}

/// Violet-white mist. shape.x is how far it has risen, shape.y how far it has cleared, shape.z its drift.
fragment float4 mistFragment(Particle in [[stage_in]],
                             constant NightUniforms &u [[buffer(0)]],
                             texture2d<float> clouds [[texture(0)]]) {
    float2 uv = in.local * 0.5;
    float2 p = (uv + 0.5) * 240.0 * u.viewport / max(u.viewport.x, u.viewport.y) - 0.5;
    float n = cloudAt(clouds, p + float2(25.0, 39.0));
    float drift = in.shape.z;
    float cloud = cloudAt(clouds, float2(p.x * 0.69 + drift + 13.0 * n + 83.0, p.y * 1.21 + drift * 0.37 + 17.0 * n + 85.0));
    float light = eased(1.0 - length(uv) * 1.55);
    float field = cloud * 0.64 + n * 0.36;
    float brightness = saturate(0.15 + 0.60 * light + 0.43 * field);
    float3 color = float3(34.0, 28.0, 57.0) + float3(159.0, 155.0, 158.0) * brightness;
    float up = in.shape.x, down = in.shape.y;
    float rising = eased(up + up * (1.0 - up) * (field * 0.36 + (light - 0.5) * 0.65));
    float clearing = eased(down + down * (1.0 - down) * ((light - 0.5) * 1.55 - field * 1.35));
    float alpha = in.alpha * rising * (1.0 - clearing);
    return float4((color + hash(in.position.xy) - 0.5) / 255.0, 1.0) * alpha;
}

/// The glow of the breathing circle, brightest along its line.
fragment float4 circleGlowFragment(Particle in [[stage_in]]) {
    const float4 colors[9] = {
        float4(156.0, 128.0, 208.0, 53.0), float4(158.0, 120.0, 206.0, 19.0), float4(212.0, 152.0, 149.0, 29.0),
        float4(255.0, 205.0, 136.0, 74.0), float4(255.0, 235.0, 186.0, 135.0), float4(255.0, 207.0, 144.0, 66.0),
        float4(190.0, 133.0, 132.0, 36.0), float4(119.0, 89.0, 156.0, 19.0), float4(102.0, 67.0, 152.0, 0.0)
    };
    const float stops[9] = { 0.0, 0.28, 0.39, 0.434, 0.444, 0.454, 0.5, 0.66, 1.0 };
    float d = min(length(in.local), 1.0);
    int i = 0;
    while (i < 7 && d > stops[i + 1]) { i++; }
    float4 color = mix(colors[i], colors[i + 1], (d - stops[i]) / (stops[i + 1] - stops[i])) / 255.0;
    return float4(color.rgb, 1.0) * (color.a * in.alpha);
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

static float4 premultiplied(float4 color) { return float4(color.rgb * color.a, color.a); }

/// A picture cut away along a soft vertical wave at shape.x, shape.y wide on both sides.
/// Everything behind the wave shows when shape.z is 1, everything ahead of it when -1.
fragment float4 sweptPictureFragment(Particle in [[stage_in]],
                                     constant NightUniforms &u [[buffer(0)]],
                                     texture2d<float> picture [[texture(0)]]) {
    float x = saturate((in.position.x / u.scale - in.shape.x + in.shape.y) / (2.0 * in.shape.y));
    float ahead;
    if (x < 0.2) {
        ahead = mix(0.0, 0.05, x / 0.2);
    } else if (x < 0.52) {
        ahead = mix(0.05, 0.5, (x - 0.2) / 0.32);
    } else if (x < 0.82) {
        ahead = mix(0.5, 0.95, (x - 0.52) / 0.3);
    } else {
        ahead = mix(0.95, 1.0, (x - 0.82) / 0.18);
    }
    float shown = in.shape.z > 0.0 ? 1.0 - ahead : ahead;
    return picture.sample(pictureSampler, in.local * 0.5 + 0.5) * (in.alpha * shown);
}

/// A picture out of focus. shape.x is the blur radius as a share of the picture's width.
fragment float4 softPictureFragment(Particle in [[stage_in]],
                                    texture2d<float> picture [[texture(0)]]) {
    float2 size = float2(picture.get_width(), picture.get_height());
    float radius = in.shape.x * size.x;
    float4 sum = float4(0.0);
    float weight = 0.0;
    for (int i = 0; i < 16; i++) {
        float r = 2.0 * sqrt((float(i) + 0.5) / 16.0);
        float angle = float(i) * 2.39996;
        float2 offset = float2(cos(angle), sin(angle)) * r * radius / size;
        float w = exp(-r * r * 0.5);
        sum += picture.sample(pictureSampler, in.local * 0.5 + 0.5 + offset, level(log2(max(1.0, radius * 0.7)))) * w;
        weight += w;
    }
    return sum * (in.alpha / weight);
}

/// Lettering out of focus. shape.x is the blur radius as a share of the picture's width.
fragment float4 softLetteringFragment(Particle in [[stage_in]],
                                      texture2d<float> picture [[texture(0)]]) {
    float2 size = float2(picture.get_width(), picture.get_height());
    float radius = in.shape.x * size.x;
    float sum = 0.0;
    float weight = 0.0;
    for (int i = 0; i < 16; i++) {
        float r = 2.0 * sqrt((float(i) + 0.5) / 16.0);
        float angle = float(i) * 2.39996;
        float2 offset = float2(cos(angle), sin(angle)) * r * radius / size;
        float w = exp(-r * r * 0.5);
        sum += picture.sample(pictureSampler, in.local * 0.5 + 0.5 + offset, level(log2(max(1.0, radius * 0.7)))).r * w;
        weight += w;
    }
    return float4(in.color.rgb, 1.0) * (in.alpha * sum / weight);
}

/// Eight points of light inside the crescent, each with its own rhythm. shape.x is the time.
fragment float4 glintsFragment(Particle in [[stage_in]],
                               texture2d<float> crescent [[texture(0)]]) {
    const float2 places[8] = {
        float2(380.0, 264.0), float2(321.0, 407.0), float2(558.0, 733.0), float2(536.0, 778.0),
        float2(384.0, 622.0), float2(275.0, 512.0), float2(439.0, 794.0), float2(304.0, 355.0)
    };
    float2 uv = in.local * 0.5 + 0.5;
    float sum = 0.0;
    for (int i = 0; i < 8; i++) {
        float j = float(i);
        float d = length(uv * 1024.0 - places[i]) / (18.0 + 7.0 * sin(in.shape.x + j));
        float strength = d < 0.2 ? mix(1.0, 0.459, d / 0.2) : 0.459 * saturate((1.0 - d) / 0.8);
        sum += strength * (0.18 + 0.16 * sin(in.shape.x * 0.8 + j * 3.0));
    }
    float inside = crescent.sample(pictureSampler, uv).a;
    return float4(1.0, 0.965, 0.855, 1.0) * (sum * inside * in.alpha);
}

/// Zero-sized when invisible, so that hidden lights cost nothing to fill.
static Particle makeSquare(uint id, float2 center, float reach, float alpha, float4 color, float4 shape,
                           constant NightUniforms &u) {
    Sprite square;
    float side = alpha > 0.0 ? reach : 0.0;
    square.center = center;
    square.axisX = float2(side, 0.0);
    square.axisY = float2(0.0, side);
    square.alpha = alpha;
    square.unused = 0.0;
    square.color = color;
    square.shape = shape;
    return makeParticle(id, square, u);
}

// Swarms. The lights of each are prepared once; these functions place them at one moment.

/// Matches `Grain` in Grains.swift, which says what each value means.
struct Grain {
    float4 a;
    float4 b;
    float4 c;
    float4 d;
};

/// Matches `Motion` in Grains.swift.
struct Motion {
    float2 middle;
    float2 stretch;
    float front;
    float feather;
    float tail;
    float direction;
    float turn;
    float size;
    float alpha;
    float progress;
    float time;
    float morph;
    float from;
    float to;
    float isStill;
    float unused;
};

/// A countdown number whose points light up one after another and pass at slightly different depths.
vertex Particle numberVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                             constant NightUniforms &u [[buffer(0)]],
                             const device Grain *grains [[buffer(1)]],
                             constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    float scale = m.isStill > 0.5 ? m.size : m.size / max(0.32, 1.0 + g.a.z * m.progress * 3.0);
    float radius = clamp(g.a.w * scale, 0.23, 9.0);
    float alpha = m.alpha * (0.45 + 0.55 * g.b.y) * eased((m.progress - m.morph * g.b.x) / 0.29);
    float4 color = g.b.x > 0.82 ? float4(1.0, 0.941, 0.808, 1.0)
                 : g.b.x > 0.47 ? float4(1.0, 0.816, 0.545, 1.0) : float4(0.890, 0.690, 0.471, 1.0);
    if (g.b.z > 0.5) {
        alpha *= 0.2 * eased((radius - 1.0) / 0.6);
        radius *= 2.1;
        color = float4(0.969, 0.725, 0.384, 1.0);
    }
    return makeParticle(id, makeDot(m.middle + g.a.xy * scale, radius, alpha, color), u);
}

/// Stars streaming past the moon. Two strokes each: a faint trail and its brighter end.
///
/// m.size is the side of the artwork, m.time how far the stars have flown, m.progress the violet over them.
vertex Particle streakVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                             constant NightUniforms &u [[buffer(0)]],
                             const device Grain *grains [[buffer(1)]],
                             constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance / 2];
    bool isEnd = instance % 2 == 1;
    float edge = length(m.stretch);
    float base = m.size * 0.095;
    float span = log(edge * 1.25 / base);
    float r = base * exp(fmod(g.a.z * span + m.time * g.a.w, span));
    float k = min(1.0, r / edge);
    float outside = saturate((r - m.size * 0.14) / (m.size * 0.31));
    float alpha = (0.04 + 0.96 * outside) * min(1.0, (r - base) / (0.12 * m.size))
        * (0.17 + 0.60 * k) * g.b.y * (1.0 - m.progress);
    float trail = m.isStill > 0.5 ? 0.7
        : max(0.65, r * g.b.x * (0.16 + 1.25 * k) * (1.0 - 0.84 * m.progress));
    bool isHidden = alpha < 0.006 || any(abs(g.a.xy * (r - trail)) > m.stretch + 2.0);
    float halfLength = (isEnd ? 0.48 : 1.0) * trail * 0.5;
    float halfWidth = (0.45 + 0.57 * k) * g.b.z * 0.5;

    Sprite streak;
    float2 reach = isHidden ? float2(0.0) : float2(halfLength + halfWidth + 1.0, halfWidth + 1.0);
    streak.center = m.middle + g.a.xy * (r - halfLength);
    streak.axisX = g.a.xy * reach.x;
    streak.axisY = float2(-g.a.y, g.a.x) * reach.y;
    streak.alpha = alpha * (isEnd ? 0.65 : 0.44);
    streak.unused = 0.0;
    streak.color = g.b.w > 0.5 ? float4(0.929, 0.898, 0.847, 1.0) : float4(0.773, 0.816, 0.878, 1.0);
    streak.shape = float4(halfLength, halfWidth, reach);
    return makeParticle(id, streak, u);
}

/// A line with round ends: half its length and half its width, inside a quad with half sides shape.zw.
fragment float4 streakFragment(Particle in [[stage_in]],
                               constant NightUniforms &u [[buffer(0)]]) {
    float2 p = abs(in.local * in.shape.zw);
    float d = length(float2(max(p.x - in.shape.x, 0.0), p.y));
    float widest = min(1.0, in.shape.y * 2.0 * u.scale);
    float coverage = min(saturate((in.shape.y - d) * u.scale + 0.5), widest);
    return float4(in.color.rgb, 1.0) * (in.alpha * coverage);
}

/// The figure of white dust, breathing and later drifting apart.
///
/// m.middle is the origin of its drawing and m.size one of its units. m.alpha is the breath, m.progress
/// how far it has dissolved, and m.front the height at which its dust gathers.
vertex Particle figureVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                             constant NightUniforms &u [[buffer(0)]],
                             const device Grain *grains [[buffer(1)]],
                             constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    float phase = g.b.x, stray = g.b.y, breath = m.alpha;
    float chest = (g.a.y - 68.0) / 29.0;
    float lung = exp(-chest * chest);
    float2 p = float2(g.a.x * (1.0 + 0.034 * breath * lung) + (0.14 + stray * 0.19) * cos(m.time * 0.65 + phase),
                      g.a.y - 1.2 * breath * lung + (0.13 + stray * 0.23) * sin(m.time * 0.57 + phase));
    float size = max(0.56 / m.size, g.a.w * (1.0 + 0.1 * breath));
    float alpha = saturate(0.48 * g.a.z * (0.56 + 0.31 * breath + 0.22 * sin(phase + m.time * 1.6)));
    if (m.progress > 0.0) {
        float q = eased((m.progress - 0.18 * stray / 13.0 - 0.1 * phase / 6.29) / 0.72);
        float arc = sin(q * M_PI_F) * (3.0 + stray * 0.7 + g.a.w * 13.0) * (m.isStill > 0.5 ? 0.1 : 1.0);
        p.x = p.x * (1.0 - 0.53 * q) + cos(phase) * arc;
        p.y = mix(p.y, m.front, q * 0.53) + sin(phase) * arc;
        alpha *= 1.0 - eased(q);
    }
    float halfSide = size * m.size * 0.5;
    return makeSquare(id, m.middle + p * m.size + halfSide, halfSide + 1.0, alpha, float4(1.0),
                      float4(halfSide, halfSide + 1.0, 0.0, 0.0), u);
}

/// The letters of the title travelling into one breathing circle.
///
/// m.stretch is the screen, m.size the radius of the circle and m.feather the size of a point.
vertex Particle circleVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                             constant NightUniforms &u [[buffer(0)]],
                             const device Grain *grains [[buffer(1)]],
                             constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    bool still = m.isStill > 0.5;
    float t = m.time, chance = g.b.y, phase = g.b.z;
    float q = eased((t - 14.5) / 7.5);
    float k = still ? 1.0 : eased((t - 14.5 - g.b.w * 1.15) / 6.35);
    float sway = still ? 0.0 : 0.31 * 4.0 * q * (1.0 - q) + 0.017 * k * sin(phase + t * 0.5);
    float angle = g.a.z + k * g.a.w + sway;
    float r = m.size * (1.0 + g.b.x + 0.006 * sin(phase + t * 0.8));
    float2 center = m.middle + g.a.xy * m.stretch * (1.0 - k) + float2(cos(angle), sin(angle)) * r * k;
    float halfSide = m.feather * (0.48 + chance * 0.96) * 0.5;
    float alpha = m.alpha * (0.32 + 0.31 * chance + 0.14 * sin(t * 1.6 + phase)) * (1.0 - 0.44 * k);
    float4 color = chance > 0.84 ? float4(1.0, 0.961, 0.859, 1.0)
                 : chance > 0.24 ? float4(0.937, 0.784, 0.573, 1.0) : float4(0.773, 0.698, 0.937, 1.0);
    return makeSquare(id, center, halfSide + 1.0, alpha, color, float4(halfSide, halfSide + 1.0, 0.0, 0.0), u);
}

constant float3 phraseColors[6] = {
    float3(1.0, 0.902, 0.710), float3(0.886, 0.863, 1.0), float3(1.0, 0.957, 0.875),
    float3(0.710, 0.824, 0.949), float3(0.729, 0.835, 0.722), float3(0.847, 0.851, 0.604)
};

struct PhraseStar {
    float2 center;
    float size;
    float alpha;
    float beat;
    float resolve; // 0 for a distant grain, 1 for a light seen up close
};

static float2 phraseHome(Grain g, float index) {
    return index < 0.5 ? g.a.xy : index < 1.5 ? g.a.zw : g.b.xy;
}

static PhraseStar phraseStar(Grain g, Motion m) {
    bool still = m.isStill > 0.5;
    float z = 1.0 - m.time / 34.5 + g.c.x;
    float scale = still ? m.size * 0.72 : m.size * 0.36 / max(z, 0.016);
    float settle = still ? 1.0 : eased((m.time - 0.28 - g.c.w * 0.72) / 3.0);
    float2 home = mix(phraseHome(g, m.from), phraseHome(g, m.to), m.morph);
    float2 offset = mix(g.c.yz, home, settle) * scale;

    PhraseStar star;
    star.center = m.middle + offset;
    star.size = clamp(g.b.z * scale / 280.0, 0.56, 26.0);
    star.beat = still ? 0.7 : 0.5 + 0.5 * sin(m.time * M_PI_F / 3.6 + g.d.x);
    star.alpha = g.b.w * eased((m.time - g.c.w * 2.5) / 1.3) * (0.62 + 0.38 * star.beat) * (0.85 + 0.15 * g.d.z);
    if (still) { star.alpha *= 1.0 - eased((m.time - 33.0) / 3.0); }
    star.resolve = eased((star.size - 0.65) / 1.4);

    // Behind the viewer or outside the screen.
    bool passed = !still && z <= 0.016;
    bool outside = abs(offset.x) > m.stretch.x + star.size * 4.0 || abs(offset.y) > m.stretch.y + star.size * 4.0;
    if (passed || outside) { star.alpha = 0.0; }
    return star;
}

vertex Particle phraseGrainVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                  constant NightUniforms &u [[buffer(0)]],
                                  const device Grain *grains [[buffer(1)]],
                                  constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    PhraseStar star = phraseStar(g, m);
    float halfSide = star.size * 0.5;
    return makeSquare(id, star.center, halfSide + 1.0, star.alpha * (1.0 - star.resolve),
                      float4(phraseColors[int(g.d.y)], 1.0), float4(halfSide, halfSide + 1.0, 0.0, 0.0), u);
}

vertex Particle phraseLightVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                  constant NightUniforms &u [[buffer(0)]],
                                  const device Grain *grains [[buffer(1)]],
                                  constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    PhraseStar star = phraseStar(g, m);
    float strength = star.resolve > 0.0 || instance % 9 == 0 ? star.resolve + (1.0 - star.resolve) * 0.24 : 0.0;
    return makeSquare(id, star.center, star.size * (4.6 + 1.2 * star.beat) * 0.5, star.alpha * strength,
                      float4(phraseColors[int(g.d.y)], 1.0), float4(0.0), u);
}

/// A bright core that melts into its own color.
fragment float4 phraseLightFragment(Particle in [[stage_in]]) {
    float d = length(in.local);
    float3 tint = in.color.rgb;
    float4 color;
    if (d < 0.055) {
        color = mix(float4(1.0), float4(1.0, 0.976, 0.929, 1.0), d / 0.055);
    } else if (d < 0.13) {
        color = mix(float4(1.0, 0.976, 0.929, 1.0), float4(tint, 0.851), (d - 0.055) / 0.075);
    } else if (d < 0.24) {
        color = float4(tint, mix(0.851, 0.396, (d - 0.13) / 0.11));
    } else if (d < 0.48) {
        color = float4(tint, mix(0.396, 0.133, (d - 0.24) / 0.24));
    } else if (d < 0.76) {
        color = float4(tint, mix(0.133, 0.031, (d - 0.48) / 0.28));
    } else {
        color = float4(tint, mix(0.031, 0.0, saturate((d - 0.76) / 0.24)));
    }
    return premultiplied(color) * in.alpha;
}

/// The sleeper's own points, floating into place.
vertex Particle arrivalVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                              constant NightUniforms &u [[buffer(0)]],
                              const device Grain *grains [[buffer(1)]],
                              constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    float q = eased((m.progress - g.b.z) / (1.0 - g.b.z));
    float spread = 1.0 - q;
    float2 center = m.middle + float2(g.a.x * (1.0 + 0.045 * spread) + g.a.z * 1.8 * spread,
                                      g.a.y + (g.a.w - 15.0) * 1.65 * spread);
    float radius = max(0.23, g.b.y * (1.0 + 0.8 * spread));
    return makeParticle(id, makeDot(center, radius, g.b.x * m.alpha * (0.55 + 0.45 * q), g.c), u);
}

/// Stars of the ring that come loose at the edge of the wave.
vertex Particle ringVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                           constant NightUniforms &u [[buffer(0)]],
                           const device Grain *grains [[buffer(1)]],
                           constant Motion &m [[buffer(2)]]) {
    Grain g = grains[instance];
    float c = cos(m.turn), s = sin(m.turn);
    float2 home = float2(g.a.x * c - g.a.y * s, g.a.x * s + g.a.y * c) * m.stretch;
    float x = ((home.x - m.front) * m.direction + m.feather * 0.24) / m.tail;
    float q = eased(x);
    float2 drift = float2((9.0 + 20.0 * g.b.x) * q, -(8.0 + 22.0 * (1.0 - g.b.x)) * q);
    float alpha = x > 0.0 && x < 1.0 ? g.a.z * m.alpha * eased(x / 0.22) * (1.0 - eased((x - 0.30) / 0.70)) : 0.0;
    float radius = max(0.35, g.a.w * m.size * (0.76 + 0.24 * (1.0 - q)));
    return makeSquare(id, m.middle + home - drift * m.direction, radius + 1.0, alpha, g.c,
                      float4(radius, radius + 1.0, 0.0, 0.0), u);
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
        + float2(sin(i * 4.0 + life * 4.0) * 12.0, cos(i * 3.0 + life * 4.0) * 10.0);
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

/// The page above the title and the journey: .crt-scanlines and .crt-vignette in one premultiplied layer.
fragment float4 entranceFinish(Fragment in [[stage_in]],
                               constant NightUniforms &u [[buffer(0)]]) {
    float row = fmod((1.0 - in.uv.y) * u.viewport.y, 4.0);
    float scanline = 1.0 - 0.45 * 0.22 * saturate(row - 2.0);

    float edge = length((in.uv - 0.5) * M_SQRT2_F);
    float shade = edge < 0.85
        ? 0.72 * saturate((edge - 0.45) / 0.40)
        : mix(0.72, 0.96, saturate((edge - 0.85) / 0.15));
    return float4(float3(5.0, 5.0, 7.0) / 255.0 * shade, 1.0 - scanline * (1.0 - shade));
}
