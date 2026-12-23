/// SpriteKit fragment shaders. SpriteKit declares the uniforms and compiles these to Metal.
/// Helper functions cannot see uniforms, so everything they need is passed in.
enum EntranceShaders {
    /// Near-black space: warm fog, three light strands, vignette. Dithered so the
    /// very dark gradients do not band on an 8-bit display.
    static let space = """
    float grain(vec2 p) {
        return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
    }

    vec3 strand(vec2 p, float t, float swell, float base, float freq, float amp,
                float speed, float phase, float width, vec3 color) {
        float a = p.x * freq + t * speed + phase;
        float b = p.x * freq * 0.55 - t * speed * 0.7;
        float y = base + sin(a) * amp * swell + cos(b) * amp * 0.45;
        float slope = cos(a) * freq * amp * swell - sin(b) * freq * 0.55 * amp * 0.45;
        float d = abs(p.y - y) / sqrt(1.0 + slope * slope);
        float line = 1.0 - smoothstep(width * 0.5 - 0.35, width * 0.5 + 0.55, d);
        float glow = 0.05 * exp(-d * d / 110.0);
        return color * (line + glow);
    }

    void main() {
        vec2 size = u_size;
        vec2 p = vec2(v_tex_coord.x, 1.0 - v_tex_coord.y) * size;
        vec3 col = vec3(0.0196, 0.0196, 0.0275);

        float radius = min(size.x, size.y) * (0.14 + 0.055 * u_breath);
        vec2 heart = vec2(size.x * 0.5, size.y * 0.58 - radius * 0.22);
        float r0 = radius * 0.15;
        float g = clamp((length(p - heart) - r0) / (max(size.x, size.y) * 0.55 - r0), 0.0, 1.0);
        vec3 fog = mix(vec3(0.961, 0.651, 0.137), vec3(0.878, 0.478, 0.373), min(1.0, g / 0.35));
        float fogAlpha = g < 0.35
            ? mix(0.045 + 0.025 * u_breath, 0.022 + 0.012 * u_breath, g / 0.35)
            : (0.022 + 0.012 * u_breath) * pow(1.0 - (g - 0.35) / 0.65, 1.5);
        col = mix(col, fog, fogAlpha);

        float swell = 0.65 + 0.55 * u_breath;
        col += strand(p, u_clock, swell, size.y * 0.44, 0.0038, 28.0, 0.55, 0.0, 1.4, vec3(0.961, 0.651, 0.137) * 0.14);
        col += strand(p, u_clock, swell, size.y * 0.52, 0.0029, 36.0, 0.42, 2.1, 1.8, vec3(0.878, 0.478, 0.373) * 0.11);
        col += strand(p, u_clock, swell, size.y * 0.59, 0.0044, 22.0, 0.68, 4.2, 1.1, vec3(0.910, 0.835, 0.769) * 0.09);

        float edge = length((p / size - 0.5) * 1.41421356);
        float shade = edge < 0.85
            ? 0.72 * clamp((edge - 0.45) / 0.40, 0.0, 1.0)
            : mix(0.72, 0.96, clamp((edge - 0.85) / 0.15, 0.0, 1.0));
        col = mix(col, vec3(0.0196, 0.0196, 0.0275), shade);

        col = col * u_fade + (grain(p * 3.0) - 0.5) / 255.0;
        gl_FragColor = vec4(max(col, vec3(0.0)), 1.0);
    }
    """

    /// The title and its light. Each pixel looks back along the beam towards the light
    /// and gathers the letters it crosses, so the rays always sit behind the letterforms.
    static let title = """
    float grain(vec2 p) {
        return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
    }

    void main() {
        vec2 size = u_size;
        vec2 p = (v_tex_coord - 0.5) * size;
        float jitter = grain(v_tex_coord * size * 3.0);

        float beam = 0.0;
        for (int i = 0; i < 32; i++) {
            float t = (float(i) + jitter) / 32.0;
            vec2 q = (p - u_lean * t) / (1.0 + t * u_stretch);
            float falloff = 1.0 - t;
            beam += texture2D(u_texture, q / size + 0.5).a * falloff;
        }
        beam /= 32.0;

        float letter = texture2D(u_texture, v_tex_coord).a;
        vec3 ivory = vec3(0.910, 0.835, 0.769);
        vec3 light = ivory * beam * 1.95 + ivory * letter * 0.46;
        light = 1.0 - exp(-light * 1.25);
        float edge = abs(v_tex_coord.x - 0.5) * 2.0;
        light *= (1.0 - 0.45 * smoothstep(0.72, 1.0, edge)) * u_fade;
        gl_FragColor = vec4(light, 0.0);
    }
    """
}
