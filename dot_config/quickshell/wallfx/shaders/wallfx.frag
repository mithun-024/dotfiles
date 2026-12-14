// wallfx.frag — cursor-originated contagion + outline-then-fill transitions
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

// qt_Matrix + qt_Opacity first, then floats only, then vec4s (std140 safe).
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;          // 0..1, linear in time
    float mode;       // 0 contagion, 1 outline
    float sw;         // screen, px
    float sh;
    float fw;         // fieldTex, texels
    float fh;
    float lw;         // lineTex, texels
    float lh;
    float glow;       // 0..1, strength of the contagion's light
    float lineW;      // outline width, px
    float sdRange;    // fieldTex B spans +-sdRange map px
    float seed;       // per-transition random seed
    float cx;         // normalized cursor X (0..1)
    float cy;         // normalized cursor Y (0..1)
    vec4 cropOld;     // image uv = xy + screen uv * zw (cover, centred)
    vec4 cropNew;
    vec4 ember;       // burning edge colour
    vec4 ink;         // outline colour
};
layout(binding = 1) uniform sampler2D oldTex;
layout(binding = 2) uniform sampler2D newTex;
layout(binding = 3) uniform sampler2D fieldTex;
layout(binding = 4) uniform sampler2D lineTex;

const float PI = 3.14159265;
const float CELL = 4.0;

float escena(float x) { x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 13.17) * 43758.5453); }
float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

vec2 cam(vec2 uv, float z) { return 0.5 + (uv - 0.5) / z; }
vec3 oldAt(vec2 uv) { return texture(oldTex, cropOld.xy + uv * cropOld.zw).rgb; }
vec2 newUv(vec2 uv, float z) { return cropNew.xy + cam(uv, z) * cropNew.zw; }

float cursorDist(vec2 uv) {
    vec2 aspect = vec2(sw / max(sh, 1.0), 1.0);
    vec2 c = clamp(vec2(cx, cy), vec2(0.0), vec2(1.0));
    float maxD = max(
        max(length((vec2(0.0, 0.0) - c) * aspect), length((vec2(1.0, 0.0) - c) * aspect)),
        max(length((vec2(0.0, 1.0) - c) * aspect), length((vec2(1.0, 1.0) - c) * aspect))
    );
    return length((uv - c) * aspect) / max(maxD, 1e-4);
}

float s16(vec2 texel) {
    texel = clamp(texel, vec2(0.0), vec2(lw, lh) - 1.0);
    vec4 f = texture(lineTex, (texel + 0.5) / vec2(lw, lh));
    return (floor(f.g * 255.0 + 0.5) * 256.0 + floor(f.b * 255.0 + 0.5)) / 65535.0;
}
float surface(vec2 tuv) {
    vec2 p = tuv * vec2(lw, lh) - 0.5;
    vec2 i = floor(p), f = p - i;
    return mix(mix(s16(i), s16(i + vec2(1.0, 0.0)), f.x),
               mix(s16(i + vec2(0.0, 1.0)), s16(i + vec2(1.0, 1.0)), f.x), f.y);
}

// ───────────────────────────── contagion ─────────────────────────────

float arrivalAt(vec2 c) {
    c = clamp(c, vec2(0.0), vec2(fw, fh) - 1.0);
    vec4 f = texture(fieldTex, (c + 0.5) / vec2(fw, fh));
    return (floor(f.r * 255.0 + 0.5) * 256.0 + floor(f.g * 255.0 + 0.5)) / 65535.0;
}

float contagioVal(vec2 c) {
    vec2 cuv = (clamp(c, vec2(0.0), vec2(fw, fh) - 1.0) + 0.5) / vec2(fw, fh);
    return mix(cursorDist(cuv), arrivalAt(c), 0.36);
}

vec3 contagion(vec2 uv) {
    const float LIFE = 0.05;
    float energy = sin(PI * t);
    float T = escena(t) * (1.0 + LIFE + 0.01) - 0.01;
    float s = mix(cursorDist(uv), surface(uv), 0.36);
    vec2 cell = floor(uv * vec2(fw, fh));
    float a = contagioVal(cell);
    float flick = hash(cell);
    vec3 hot = mix(ember.rgb, vec3(1.0), 0.18);
    vec3 c;
    if (a > T) {
        c = oldAt(uv);
        float ahead = a - T;
        if (flick > 0.985 && ahead < 0.02)
            c = mix(c, hot, (1.0 - ahead / 0.02) * 0.8 * glow * step(0.0, T));
    } else {
        c = texture(newTex, newUv(uv, 1.0 + 0.025 * (1.0 - escena(t)))).rgb;
        bool edge = max(max(contagioVal(cell + vec2(1.0, 0.0)), contagioVal(cell - vec2(1.0, 0.0))),
                        max(contagioVal(cell + vec2(0.0, 1.0)), contagioVal(cell - vec2(0.0, 1.0)))) > T;
        float life = clamp((T - a) / LIFE, 0.0, 1.0);
        float burn = (1.0 - life) * (1.0 - life) * (edge ? 1.0 : 0.55);
        c = mix(c, hot, burn * (0.55 + 0.45 * flick) * 0.85 * glow);
    }
    return c + ember.rgb * 0.22 * glow * energy * exp(-abs(s - T) / 0.006);
}

// ───────────────────────────── outline ─────────────────────────────

vec3 outline(vec2 uv) {
    float zCh = 1.0 + 0.03 * (1.0 - escena(t));
    float zBg = 1.0 + 0.015 * (1.0 - escena(t));
    vec4 f = texture(fieldTex, newUv(uv, zCh));
    float sdPx = (f.b * 2.0 - 1.0) * sdRange * sw * zCh / (fw * cropNew.z);
    float inside = clamp(0.5 - sdPx / max(fwidth(sdPx), 1e-3), 0.0, 1.0);

    float dCur = cursorDist(uv);
    float back = escena((t - dCur * 0.08) / 0.18);
    vec3 st = oldAt(uv);
    st = mix(st, vec3(luma(st)), 0.25 * back) * (1.0 - 0.2 * back);

    vec2 grid = vec2(sw, sh) / CELL;
    vec2 cuv = (floor(uv * grid) + 0.5) / grid;

    // Character fills in from its outline
    float Ti = escena((t - 0.32) / 0.32) * 1.02 - 0.01;
    vec3 cIn = texture(fieldTex, newUv(cuv, zCh)).g <= Ti ? texture(newTex, newUv(uv, zCh)).rgb : st;
    // Rest of the world spreads out of the character + biased from cursor
    float To = escena((t - 0.45) / 0.50) * 1.02 - 0.01;
    float outOrder = mix(surface(newUv(cuv, zBg)), cursorDist(cuv), 0.28);
    vec3 cOut = outOrder <= To ? texture(newTex, newUv(uv, zBg)).rgb : st;
    vec3 c = mix(cOut, cIn, inside);

    // Outline stroke drawn first, then fades once filled
    float drawP = escena((t - 0.02) / 0.33);
    float lp = texture(lineTex, newUv(uv, zCh)).r;
    float fade = 1.0 - escena((t - 0.45) / 0.25);
    if (lp > 0.0 && lp <= drawP && fade > 0.0) {
        float d = abs(sdPx) - lineW * 0.5;
        float core = clamp(0.5 - d / max(fwidth(sdPx), 1e-3), 0.0, 1.0);
        c = mix(c, ink.rgb, core * 0.75 * fade);
    }
    return c;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec3 c = mode < 0.5 ? contagion(uv) : outline(uv);
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * qt_Opacity;
}
