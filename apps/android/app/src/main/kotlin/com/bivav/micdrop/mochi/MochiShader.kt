package com.bivav.micdrop.mochi

/**
 * Draws Mochi on the graphics chip: the Mac's and the iPhone's own drawing (Mochi.swift), in the language Android's chips know.
 * Change both. Colours are in sRGB and already multiplied by their opacity. y goes up, and 1 is half of Mochi's width.
 */
internal const val MOCHI_SHADER = """#version 300 es
precision highp float;
uniform vec2 uMiddle, uEyes;
uniform float uUnit, uTime, uLean, uAwake, uPhase, uGone, uOpacity, uSamples, uSquash;
uniform float uLevels[LEVELS];
out vec4 color;
const float tilt = 0.6; // of the handle

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
// GLSL's own smoothstep says nothing about edges that go down
float ease(float a, float b, float x) { float t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
float heard(float ago) { float x = clamp(ago / MEMORY, 0.0, 1.0) * float(LEVELS - 1); int i = min(int(x), LEVELS - 2); return mix(uLevels[i], uLevels[i + 1], x - float(i)); }
float soft(float ago) { float s = 0.0, a = 0.0; for (int i = -4; i <= 4; i++) { float w = exp(-float(i * i) * 0.14); s += w * heard(ago + float(i) * 0.05); a += w; } return s / a; }
vec2 turned(vec2 p, float a) { float c = cos(a), s = sin(a); return vec2(c * p.x - s * p.y, s * p.x + c * p.y); }
vec4 over(vec4 a, vec4 b) { return a + b * (1.0 - a.a); }

// The collar goes round the handle, so its edges are bent
vec4 collar(vec2 w, float u) {
    float x = clamp(w.x / 0.59, -1.0, 1.0); w.y += 0.11 * sqrt(1.0 - x * x) - 0.05;
    vec2 q = abs(vec2(w.x, w.y + 0.98)) - vec2(0.54, 0.07); float d = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - 0.05, inside = ease(u * 0.8, -u * 0.8, d), up = (w.y + 0.98) / 0.12;
    vec3 c = vec3(1.0, 0.52, 0.58) * (0.98 - 0.22 * x * x) + 0.45 * exp(-sq((x + 0.45) * 4.0)); c *= 1.0 - 0.30 * ease(0.1, -1.0, up); c += 0.18 * exp(-sq((up + 0.35) * 4.0)) * (1.0 - x * x);
    return vec4(sat(c) * inside, inside);
}

// The handle: pearl white, with five lights that climb with the voice. `head`: how far it is from the body, which shades it
vec4 handle(vec2 w, float u, float head) {
    if (abs(w.x) > 0.75 || w.y > -0.3 || w.y < -3.2) return vec4(0.0);
    float up = w.y + 3.05, wide = mix(0.46, 0.36, sat((-0.8 - w.y) / 2.25)); if (up < 0.34) wide *= up <= 0.0 ? 0.0 : pow(max(0.0, 1.0 - pow(1.0 - up / 0.34, 2.5)), 0.4);
    float inside = wide <= 0.0 ? 0.0 : ease(-u * 0.8, u * 0.8, wide - abs(w.x)), x = clamp(w.x / max(wide, 0.001), -1.0, 1.0);
    vec3 c = vec3(0.985, 0.965, 0.97) * (1.0 - vec3(0.13, 0.25, 0.21) * pow(abs(x), 3.0)) - vec3(0.02, 0.07, 0.05) * (x * 0.5 + 0.5); c += 0.10 * exp(-sq((x + 0.55) * 5.0)); c *= 1.0 - vec3(0.06, 0.24, 0.21) * ease(0.55, 0.0, head);
    float cap = ease(-2.72 - u, -2.72 + u, w.y + 0.07 * sqrt(1.0 - x * x)); c = mix(vec3(1.0, 0.50, 0.56) * (1.0 - 0.22 * pow(abs(x), 3.0)) + 0.30 * exp(-sq((x + 0.50) * 5.0)), c, cap);
    for (int i = 0; i < 5; i++) {
        float n = float(i) / 4.0, on = ease(n * 0.78 + 0.03, n * 0.78 + 0.15, heard(0.02 * float(i))) * uAwake, l = length((w - vec2(0.0, 0.285 * float(i) - 2.46)) / vec2(0.96, 1.0));
        vec3 lamp = n < 0.5 ? mix(vec3(1.0, 0.70, 0.22), vec3(1.0, 0.45, 0.28), n * 2.0) : mix(vec3(1.0, 0.45, 0.28), vec3(0.98, 0.22, 0.48), n * 2.0 - 1.0);
        c = mix(c, lamp, 0.42 * on * exp(-max(l - 0.08, 0.0) * 9.0)); c = mix(c, mix(vec3(0.86, 0.79, 0.82), lamp, on), ease(u * 0.8, -u * 0.8, l - 0.113)); c = mix(c, vec3(1.0), 0.45 * on * ease(0.085, 0.0, l));
    }
    return over(collar(w, u), vec4(sat(c) * inside, inside));
}

vec4 draw(vec2 p) {
    p.y = (p.y + 0.95) / uSquash - 0.95; p.x *= sqrt(uSquash);
    float t = uTime, u = 1.0 / uUnit, hum = heard(0.0) * uAwake; bool done = uGone > 0.0;
    // The body: a soft ball that breathes, and grows taller with the voice
    vec2 w = turned(p, uLean - tilt), q = turned(p, uLean - tilt * 0.85); // the handle, and the head, which goes with it
    float tall = 0.90 + 0.10 * hum + 0.018 * sin(t * 2.6), wide = 1.06 - 0.055 * hum - 0.012 * sin(t * 2.6);
    vec2 b = vec2(q.x / wide, (q.y + 0.04) / tall); b.x /= 1.0 + 0.09 * ease(0.75, -0.75, b.y);
    float r = pow(pow(abs(b.x), 2.35) + pow(abs(b.y), 2.35), 1.0 / 2.35), d = (r - 1.0) * tall;
    // Behind it: its shadow, and the voice as a warm light that goes outwards
    vec2 low = turned(p - vec2(0.05, -0.20), uLean - tilt); float below = sat(-low.y / 2.7), far = length(low + vec2(0.0, 2.7 * below)) - mix(0.92, 0.34, below);
    vec4 o = vec4(0.20, 0.02, 0.05, 1.0) * 0.24 * exp(-pow(max(far + 0.06, 0.0) * 3.6, 1.3));
    float I = uAwake * soft(max(d, 0.0) * 0.35) * 0.42 * exp(-max(d, 0.0) * 1.7);
    o = over(handle(w, u, d), over(vec4(vec3(1.0, 0.52, 0.42) * I, I * 0.7), o));
    float inside = ease(u * 0.8, -u * 0.8, d); if (inside <= 0.0) return o;
    float light = sat(0.5 + 0.5 * dot(vec2(-0.42, 0.90), b));
    vec3 c = mix(vec3(0.97, 0.34, 0.47), vec3(1.0, 0.66, 0.50), ease(0.05, 0.75, light)); c = mix(c, vec3(1.0, 0.83, 0.66), ease(0.70, 1.05, light) * 0.8);
    c += 0.20 * pow(sat(r), 9.0) * vec3(1.0, 0.75, 0.7);
    vec2 shine = turned(b - vec2(-0.42, 0.58), -0.55) / vec2(0.27, 0.12); c = mix(c, vec3(1.0), 0.55 * ease(1.0, 0.1, length(shine)));

    vec2 face = q - vec2(0.13 * uEyes.x + 0.03 * sin(t * 0.9), 0.02 + 0.03 * hum + 0.08 * uEyes.y);
    vec3 dark = vec3(0.24, 0.06, 0.13);
    // Asleep until it listens; then it blinks now and then; done, it closes its eyes happily
    float closed = max(1.0 - uAwake, ease(0.075, 0.0, abs(fract(t * 0.30) - 0.5) * 3.3)), asleep = ease(0.75, 0.35, uAwake);
    for (int side = -1; side <= 1; side += 2) {
        vec2 cheek = (face - vec2(float(side) * 0.60, -0.10)) / vec2(0.17, 0.12); c = mix(c, vec3(0.99, 0.30, 0.42), 0.50 * exp(-dot(cheek, cheek) * 1.1));
        vec2 e = face - vec2(float(side) * 0.36, 0.20);
        if (done) { float arc = abs(length(e - vec2(0.0, -0.07)) - 0.13) - 0.035; c = mix(c, dark, e.y > -0.05 ? ease(u * 0.7, -u * 0.7, arc) : 0.0); continue; }
        float open = mix(0.165 + 0.02 * hum, 0.028, closed), width = mix(0.105, 0.125, closed);
        c = mix(c, dark, ease(u * 0.9, -u * 0.9, (length(e / vec2(width, open)) - 1.0) * min(width, open)) * (1.0 - asleep));
        float lid = abs(length(e - vec2(0.0, 0.07)) - 0.13) - 0.030; c = mix(c, dark, (e.y < 0.05 ? ease(u * 0.7, -u * 0.7, lid) : 0.0) * asleep);
        c = mix(c, vec3(1.0), ease(u * 0.8, -u * 0.8, length(e - vec2(-0.035, 0.065)) - 0.036) * (1.0 - closed));
    }
    // Its mouth: a smile that turns into the waveform, and the waveform rides on the smile
    float speak = done ? 0.0 : ease(0.05, 0.24, soft(0.05)) * uAwake, y = face.y + 0.27, happy = 0.62 * face.x * face.x - 0.085;
    float smile = 0.95 * face.x * face.x - 0.035, slant = sqrt(1.0 + 3.6 * face.x * face.x);
    c = mix(c, dark, ease(0.036 + u, 0.036 - u, abs(y - smile) / slant) * ease(0.20 + u, 0.20 - u, abs(face.x)) * (1.0 - speak));
    y -= happy * speak;
    float s = face.x / 1.16 + 0.5;
    if (s > 0.0 && s < 1.0 && speak > 0.0) {
        float away = abs(s - 0.5) * 2.0, high = 0.235 * pow(1.0 - away * away, 1.5) * (0.10 + 0.90 * pow(heard(away * 0.18), 0.75)), turn = (s - 0.5) * 6.2831853;
        const vec4 ribbons[3] = vec4[3]( vec4(1.7, 0.72, 0.4, 0.95), vec4(2.2, -0.9, 2.3, 0.80), vec4(1.9, 1.1, 4.1, 0.88)); const float twist[3] = float[3](1.5, 1.2, 0.9); // waves, speed, start, size
        for (int i = 0; i < 3; i++) {
            float a = turn * ribbons[i].x + uPhase * ribbons[i].y + ribbons[i].z, y1 = high * ribbons[i].w * sin(a), y2 = high * ribbons[i].w * 0.45 * sin(a + twist[i]);
            c = mix(c, vec3(0.62, 0.04, 0.28), 0.36 * speak * ease(-u, u, y - min(y1, y2)) * ease(-u, u, max(y1, y2) - y) * ease(0.0, 2.0 * u, abs(y1 - y2)));
        }
        float a = turn * 2.0 + uPhase, y0 = high * 0.72 * sin(a), slope = high * 0.72 * cos(a) * 2.0 * 6.2831853 / 1.16;
        c = mix(c, vec3(1.0, 0.97, 0.93), speak * ease(0.030 + u, 0.030 - u, abs(y - y0) / sqrt(1.0 + slope * slope)) * ease(1.0, 0.86, away));
    }
    return over(vec4(sat(c) * inside, inside), o);
}

void main() {
    int n = max(int(uSamples), 1); vec4 sum = vec4(0.0);
    vec2 middle = gl_FragCoord.xy - uMiddle;
    if (length(middle) > 6.0 * uUnit) { color = vec4(0.0); return; } // nothing of it, nor of its light, is there
    for (int i = 0; i < n * n; i++) { vec2 at = middle + (vec2(float(i % n), float(i / n)) + 0.5) / float(n) - 0.5; sum += clamp(draw(at / uUnit), 0.0, 1.0); }
    sum /= float(n * n);
    vec2 g = fract(gl_FragCoord.xy * vec2(0.1234, 0.5621)); g += dot(g, g + 45.32); // a little grain, or the light shows rings
    color = max(sum + (fract(g.x * g.y) - 0.5) / 255.0 * step(0.004, sum.a), 0.0) * uOpacity;
}"""
