// glsl_head_pixel.glsl  - content painted onto the banjo head (square texture)
//
// uA = (time s, scene, intensity)
// uB = (hue shift 0..1, audio 0..1, edge feather 0..0.3)
// uC = (head-plane velocity x, y  [head diameters / s], flame lean, pick hit 0..1)
// uD = (visible 0..1, world-up x, world-up y)   <- up is in head-local coords
//
// uE = (scene A, scene B, crossfade A->B 0..1)
//
// Scenes:
//   0 = video (input 0)   1 = fire   2 = nebula swirl   3 = alignment test pattern
//   4 = constellation (the 7 tracking dots as stars)   5 = calibration scan
//   6 = "12:09 am" song (every section, driven by uF.x = song position in bars)
//   7 = clock photo test (inputs 1-3: face, hour hand, minute hand; hands sweep fast)
//
// uF = (song bar 0..96, -, -, -)   <- song_control.Bar()
//
// Output is premultiplied alpha, circle-masked.

uniform vec3 uA;
uniform vec4 uB;      // .w = video zoom (1 = cover-fit, >1 = zoom in)
uniform vec4 uC;      // .w = pick hit (jumps on each attack, decays ~0.2 s)
uniform vec3 uD;
uniform vec3 uE;
uniform vec4 uF;      // .x = song bar, .y = song clock size, .zw = song clock offset (head units)
uniform vec4 uG;      // .x = color cycle hue (turns), .y = color cycle amount (0..1)

out vec4 fragColor;

// ---------------------------------------------------------------- noise
// sin-free hash (stays clean at large coordinates on the GPU)
float hash(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
               mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float fbm(vec2 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.03 + 17.1; a *= 0.5; }
    return s;
}

vec3 hueShift(vec3 c, float h) {
    const vec3 k = vec3(0.57735);
    float a = h * 6.2831853;
    float ca = cos(a);
    return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

// ---------------------------------------------------------------- scenes
// q: upright coords, -1..1 across the head, +y = world up
vec3 sceneVideo(vec2 q) {
    vec2 res = uTD2DInfos[0].res.zw;
    float aspect = res.x / max(res.y, 1.0);
    vec2 uv = q * 0.5 / max(uB.w, 0.05);
    if (aspect > 1.0) uv.x /= aspect; else uv.y *= aspect;   // cover-fit
    vec2 st = uv + 0.5;
    vec4 c = texture(sTD2DInputs[0], st);
    // outside the image (zoomed out) or transparent pixels -> black (no light)
    float inside = step(0.0, st.x) * step(st.x, 1.0) * step(0.0, st.y) * step(st.y, 1.0);
    return c.rgb * c.a * inside * (1.0 + 0.3 * uC.w);     // brief swell on each pick
}

float gAudio = 1.0;   // the song scene caps the fire's audio response (chorus 1 = held in)

vec3 sceneFire(vec2 q, float t) {
    float audio = uB.y * gAudio;
    float hit = uC.w;
    // velocity seen upright, flame bends away from the direction of motion
    vec2 up = uD.yz;
    vec2 rt = vec2(up.y, -up.x);
    vec2 vel = vec2(dot(uC.xy, rt), dot(uC.xy, up));
    float lean = uC.z;
    float h = 1.0 + 0.6 * audio + 0.25 * hit - 0.25 * clamp(vel.y * lean, -1.0, 1.0);
    float y = (q.y + 0.85) / (1.75 * h);               // 0 at base, 1 at tip
    float yc = clamp(y, 0.0, 1.0);
    float bend = -clamp(vel.x * lean, -1.5, 1.5) * yc * yc * 0.9;
    float x = q.x - bend;

    float n1 = fbm(vec2(x * 2.2, q.y * 1.8 - t * 2.0));
    float n2 = fbm(vec2(x * 4.5 + 3.1, q.y * 3.6 - t * 3.4));
    float width = mix(0.75, 0.04, pow(yc, 0.8)) * (0.9 + 0.3 * audio);
    float d = abs(x + (n1 - 0.5) * 0.7 * yc) / width;
    float f = (1.0 - d) * (1.0 - yc * 0.85);
    f += (n2 - 0.5) * 0.55 * yc;
    f *= smoothstep(-0.05, 0.12, y);
    f = clamp(f * (1.7 + 0.6 * hit), 0.0, 1.0);

    vec3 c = vec3(0.0);
    c = mix(c, vec3(0.55, 0.05, 0.01), smoothstep(0.0, 0.25, f));
    c = mix(c, vec3(1.0, 0.35, 0.02), smoothstep(0.2, 0.55, f));
    c = mix(c, vec3(1.0, 0.8, 0.25), smoothstep(0.5, 0.85, f));
    c = mix(c, vec3(1.0, 0.97, 0.85), smoothstep(0.85, 1.0, f));
    // embers: small round sparks drifting up
    vec2 eg = vec2(q.x * 14.0, q.y * 14.0 - t * 5.0);
    vec2 ec = floor(eg);
    vec2 ef = fract(eg) - 0.5 - 0.3 * (vec2(hash(ec + 7.0), hash(ec + 3.0)) - 0.5);
    float e = step(0.93 - 0.06 * hit, hash(ec)) * (1.0 - smoothstep(0.05, 0.12, length(ef)));   // more sparks on a pick
    e *= smoothstep(0.95, 0.3, length(q)) * smoothstep(-0.3, 0.4, q.y);
    c += vec3(1.0, 0.55, 0.15) * e * (0.6 + audio + 1.2 * hit);
    return c;
}

vec3 sceneNebula(vec2 q, float t) {
    float r = length(q);
    float a = atan(q.y, q.x);
    float audio = uB.y;
    vec2 w = vec2(fbm(q * 2.0 + t * 0.15), fbm(q * 2.0 - t * 0.12 + 5.0));
    float sw = a + 1.5 * r - t * 0.3 + 2.0 * (w.x - 0.5);
    float petals = 0.5 + 0.5 * sin(6.0 * sw + 4.0 * fbm(q * 3.0 + t * 0.2));
    petals = mix(0.5, petals, smoothstep(0.03, 0.35, r));   // no pinwheel spokes at the very center
    float rings = 0.5 + 0.5 * sin(18.0 * r - t * 2.0 - audio * 6.0);
    vec3 c1 = vec3(0.10, 0.25, 0.9), c2 = vec3(0.95, 0.2, 0.6), c3 = vec3(0.2, 0.95, 0.8);
    vec3 c = mix(c1, c2, petals);
    c = mix(c, c3, rings * 0.35);
    c *= 0.35 + 0.9 * fbm(q * 3.0 + w * 2.0 - t * 0.1);
    c += (1.0 - smoothstep(0.0, 0.35, r)) * (0.3 + audio) * vec3(1.0, 0.9, 0.7);
    // each pick sends a ring outward from the center (radius grows as the hit decays)
    float hit = uC.w;
    c += vec3(0.8, 0.85, 1.0) * hit * (1.0 - smoothstep(0.0, 0.06, abs(r - (1.0 - hit) * 0.95)));
    return c;
}

vec3 sceneTest(vec2 q, vec2 p, float t) {
    // p = raw head-local coords (no upright rotation) so you can see the tracker frame
    float r = length(p);
    vec3 c = vec3(0.05);
    // quadrants: +x red, +y green (head-local)
    c += (p.x > 0.0 ? vec3(0.25, 0.0, 0.0) : vec3(0.0)) + (p.y > 0.0 ? vec3(0.0, 0.25, 0.0) : vec3(0.0));
    float lw = 0.015;
    for (int i = 1; i <= 4; i++) {
        float rr = float(i) * 0.25 - (i == 4 ? 0.02 : 0.0);
        c = mix(c, vec3(1.0), 1.0 - smoothstep(lw, lw * 2.0, abs(r - rr)));
    }
    c = mix(c, vec3(1.0), 1.0 - smoothstep(lw, lw * 2.0, min(abs(p.x), abs(p.y))));
    // world-up arrow (cyan) - should always point at the ceiling
    vec2 a = q - vec2(0.0, 0.55);
    float head = max(abs(a.x) * 2.2 + a.y - 0.22, -a.y);                 // arrow head
    float shaft = max(abs(a.x) - 0.035, max(a.y, -a.y - 0.35));           // arrow shaft
    c = mix(c, vec3(0.0, 1.0, 1.0), 1.0 - smoothstep(0.0, 0.01, min(head, shaft)));
    // blink the center so latency is easy to judge
    c = mix(c, vec3(1.0, 1.0, 0.0), (1.0 - smoothstep(0.04, 0.06, r)) * step(0.5, fract(t)));
    return c;
}

float segDist(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

// The 7 tracking dots as a constellation (head-local, pulled inward so they sit on the head).
// Lines draw in one by one over a 14 s cycle; stars flare on each pick.
vec3 sceneConstellation(vec2 p, float t) {
    const vec2 S[7] = vec2[7](vec2(-0.22, 0.76), vec2(-0.52, 0.57), vec2(-0.71, 0.31),   // rim
                              vec2(-0.21, -0.51),                                         // headstock (toward neck)
                              vec2(0.69, -0.39), vec2(0.63, 0.39),                        // arm rest
                              vec2(0.32, 0.66));                                          // tailpiece
    float audio = uB.y, hit = uC.w;
    vec3 c = vec3(0.01, 0.015, 0.05) * (1.0 + 2.0 * audio);
    // faint background stars
    vec2 g = p * 24.0, gi = floor(g), gf = fract(g) - 0.5;
    float bs = step(0.96, hash(gi + 11.0)) * (1.0 - smoothstep(0.0, 0.08, length(gf)));
    c += vec3(0.6, 0.7, 1.0) * bs * (0.25 + 0.25 * sin(t * 2.0 + hash(gi) * 6.2831853));
    // lines
    float cyc = mod(t, 14.0);
    float fadeOut = 1.0 - smoothstep(11.5, 13.5, cyc);
    for (int k = 0; k < 7; k++) {
        vec2 a = S[k], b = S[(k + 1) % 7];
        float prog = clamp(cyc * 0.9 - float(k), 0.0, 1.0);
        float d = segDist(p, a, mix(a, b, prog));
        c += vec3(0.45, 0.6, 1.0) * step(0.001, prog) * fadeOut * (0.5 + 0.5 * audio)
             * (1.0 - smoothstep(0.004, 0.012, d));
    }
    // stars
    for (int k = 0; k < 7; k++) {
        float d = length(p - S[k]);
        float tw = 0.75 + 0.25 * sin(t * 3.0 + float(k) * 1.7);
        float core = 1.0 - smoothstep(0.012, 0.03, d);
        float halo = exp(-d * 18.0) * (0.25 + 0.6 * hit);
        c += vec3(1.0, 0.95, 0.85) * (core * tw + halo);
    }
    return c;
}

// The auto-calibration scan: an 8 x 5 grid of dots lit one at a time, leaving a fading trail.
vec3 sceneScan(vec2 q, float t) {
    float hit = uC.w;
    float cur = mod(floor(t / 0.3), 40.0);
    vec2 gi = clamp(floor((q + vec2(0.7, 0.4)) / 0.2 + 0.5), vec2(0.0), vec2(7.0, 4.0));
    vec2 center = gi * 0.2 - vec2(0.7, 0.4);
    float d = length(q - center);
    float idx = (4.0 - gi.y) * 8.0 + gi.x;               // top-left first, like the real scan
    float age = mod(cur - idx, 40.0);                     // 0 = the dot lit right now
    float isCur = 1.0 - step(0.5, age);
    float dotm = 1.0 - smoothstep(0.022, 0.034, d);
    float bright = mix(max(0.07, 0.6 * exp(-age * 0.35)), 1.0 + hit, isCur);
    vec3 c = vec3(0.85, 0.95, 1.0) * dotm * bright;
    c += vec3(0.3, 0.8, 1.0) * isCur * (1.0 - smoothstep(0.0, 0.006, abs(d - 0.065)));   // ring on the live dot
    return c;
}

// Time-driven noise loses precision as t grows, so run two copies on wrapped
// clocks offset by half a period and crossfade - no visible pop, ever.
const float PERIOD = 240.0;

vec3 sceneWrapped(int i, vec2 q, float t) {
    float ph = mod(t, PERIOD) / PERIOD;
    float tA = mod(t, PERIOD);
    float tB = mod(t + 0.5 * PERIOD, PERIOD) + 37.0;
    float wA = sin(3.14159265 * ph);
    wA *= wA;
    vec3 a = (i == 1) ? sceneFire(q, tA) : sceneNebula(q, tA);
    vec3 b = (i == 1) ? sceneFire(q, tB) : sceneNebula(q, tB);
    return mix(b, a, wA);
}

// ================================================================ "12:09 am"
// One scene for the whole song. b = song position in bars (104 BPM, 4/4, 1 bar = 2.31 s).
// Form: intro 0 | V1 8 | int 16 | V2 20 | int 28 | chorus 32 | int 40 | V3 48 | dawn 56
//       | V4 60 | int 68 | final chorus 72 | ending 88..96
// The dial is a container: everything stays inside radius R until V4's sunlight spills
// past it, and the first "ahh" of the final chorus breaks it.

const float PI = 3.14159265;
const float TAU = 6.2831853;

// 1 inside [a1, b0], eased in over a0..a1 and out over b0..b1 (in bars)
float win(float b, float a0, float a1, float b0, float b1) {
    return smoothstep(a0, a1, b) * (1.0 - smoothstep(b0, b1, b));
}

float lineSeg(vec2 p, vec2 a, vec2 b, float w) {
    return 1.0 - smoothstep(w, w + 0.006, segDist(p, a, b));
}

// ---- hand-drawn look ----------------------------------------------------------------
// Lines "boil" like hand-drawn animation: the wobble is redrawn a few times a second.
float gBoil = 0.0;                       // set once per frame in sceneSong: floor(t * BOIL_FPS)
const float BOIL_FPS = 6.0;
const float SKETCH_BOLD = 1.5;          // small banjo head: everything drawn heavier

// pencil tooth: graphite catches on paper grain, so strokes break up a little
float grain(vec2 p) {
    return 0.62 + 0.38 * hash(floor(p * 260.0) + gBoil * 0.37);
}

// a point nudged by a slow, smooth hand wobble (amt in head units)
vec2 wob(vec2 p, float seed, float amt) {
    vec2 s = vec2(seed * 7.13 + gBoil * 1.7, seed * 3.71 - gBoil * 2.3);
    return p + amt * (vec2(vnoise(p * 3.5 + s), vnoise(p * 3.5 + s + 19.1)) - 0.5);
}

// one sketched stroke a -> b: two slightly different passes, overshooting the ends,
// with pressure fading in and out along the stroke
float sketchSeg(vec2 p, vec2 a, vec2 b, float w, float seed) {
    w *= SKETCH_BOLD;
    float m = 0.0;
    vec2 dir = normalize(b - a + 1e-5), nrm = vec2(-dir.y, dir.x);
    float len = length(b - a);
    for (int k = 0; k < 2; k++) {
        float sk = seed + float(k) * 11.3 + gBoil * 0.61;
        vec2 o = nrm * (hash(vec2(sk, 1.0)) - 0.5) * 0.012;
        vec2 a2 = a + o - dir * len * 0.04 * hash(vec2(sk, 2.0));
        vec2 b2 = b + o + dir * len * 0.06 * hash(vec2(sk, 3.0));
        vec2 pw = wob(p, sk, 0.018);
        vec2 pa = pw - a2, ba = b2 - a2;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
        float d = length(pa - ba * h);
        float press = mix(0.55, 1.0, sin(PI * h)) * (k == 0 ? 1.0 : 0.6);
        m = max(m, (1.0 - smoothstep(w * 0.5, w, d)) * press);
    }
    return m * grain(p);
}

// a sketched circle (or oval: s scales x/y), drawn as two loose loops that don't quite close
float sketchRing(vec2 p, vec2 c, float rad, vec2 s, float w, float seed) {
    w *= SKETCH_BOLD;
    float m = 0.0;
    for (int k = 0; k < 2; k++) {
        float sk = seed + float(k) * 5.7 + gBoil * 0.43;
        vec2 q = (wob(p, sk, 0.012) - c) / s;
        float a = atan(q.y, q.x);
        float rr = rad * (1.0 + 0.05 * (vnoise(vec2(cos(a), sin(a)) * 1.6 + sk) - 0.5) * 2.0);   // no seam where the angle wraps
        float gap = smoothstep(0.0, 0.5, fract((a + PI) / TAU + hash(vec2(sk, 4.0))) );
        m = max(m, (1.0 - smoothstep(w * 0.5, w, abs(length(q) - rr))) * mix(0.35, 1.0, gap) * (k == 0 ? 1.0 : 0.55));
    }
    return m * grain(p);
}

// clock time (minutes after midnight) through the song; eased between keys
const int NK = 14;
const float KB[NK] = float[NK](0.0, 8.0, 8.6, 20.0, 32.0, 40.0, 48.0, 56.0, 60.0, 72.0, 72.01, 88.0, 88.01, 96.0);
// opens at 12:09 (not 12:00)
const float KM[NK] = float[NK](9.0, 9.0, 9.0, 13.0, 22.0, 26.0, 180.0, 192.0, 360.0, 366.0, 360.0, 360.0, 9.0, 9.0);

float clockMinutes(float b) {
    for (int i = 0; i < NK - 1; i++) {
        if (b < KB[i + 1]) {
            float u = clamp((b - KB[i]) / (KB[i + 1] - KB[i]), 0.0, 1.0);
            return mix(KM[i], KM[i + 1], u * u * (3.0 - 2.0 * u));
        }
    }
    return KM[NK - 1];
}

float dialRadius(float b, float audio) {
    float r = 0.95;                                                     // same size as the test pattern's rim ring
    r -= 0.05 * win(b, 14.0, 14.6, 15.4, 16.0);                         // "stays inside": tighten
    r -= 0.07 * audio * win(b, 32.0, 32.5, 39.5, 40.0);                 // chorus 1: bite down on each hum
    return r;
}

// test-pattern rings + 12 hour ticks
// the dial, drawn in pencil: a loose double-stroked rim, two faint inner guide circles, 12 ticks
vec3 dialLayer(vec2 q, float R, float t, vec3 ink) {
    float m = sketchRing(q, vec2(0.0), R, vec2(1.0), 0.020, 1.0);
    float g = sketchRing(q, vec2(0.0), R * 0.62, vec2(1.0), 0.010, 2.0) * 0.30
            + sketchRing(q, vec2(0.0), R * 0.30, vec2(1.0), 0.008, 3.0) * 0.22;
    float tk = 0.0;
    for (int k = 0; k < 12; k++) {
        float a = float(k) * TAU / 12.0;
        vec2 d = vec2(sin(a), cos(a));
        float len = (k % 3 == 0) ? 0.14 : 0.08;
        tk = max(tk, sketchSeg(q, d * R * (0.95 - len), d * R * 0.93, (k % 3 == 0) ? 0.016 : 0.011, 20.0 + float(k)));
    }
    return ink * (0.95 * m + g + 0.8 * tk);
}

vec3 handsLayer(vec2 q, float R, float mins, float jitter, float t, vec3 ink) {
    float am = mins / 60.0 * TAU + jitter * (vnoise(vec2(t * 3.0, 1.0)) - 0.5) * 0.7;
    float ah = mins / 720.0 * TAU + jitter * (vnoise(vec2(t * 2.3, 7.0)) - 0.5) * 0.7;
    vec2 dm = vec2(sin(am), cos(am)), dh = vec2(sin(ah), cos(ah));
    float m = sketchSeg(q, -dm * R * 0.08, dm * R * 0.82, 0.020, 41.0);
    float h = sketchSeg(q, -dh * R * 0.08, dh * R * 0.52, 0.034, 47.0);
    float hub = sketchRing(q, vec2(0.0), 0.028, vec2(1.0), 0.03, 53.0);
    float flick = 1.0 - jitter * 0.6 * step(0.72, vnoise(vec2(t * 9.0, 3.0)));
    return ink * 1.15 * max(max(m, h), hub) * flick;
}

// "Purple sky I plugged in": a starfield that switches on star by star at bar 8.
// Three depths: many faint pinpricks, fewer mid stars, a handful of bright ones with soft glow.
// Each twinkles on its own; the field stays put (drifting read as boxes sliding down-left).
vec3 starLayer(vec2 q, float b, float t) {
    vec3 c = vec3(0.0);
    float plug = clamp((b - 8.0) / 1.6, 0.0, 1.0);                 // fraction of stars switched on
    for (int L = 0; L < 3; L++) {
        float fl = float(L);
        float scale = mix(26.0, 9.0, fl / 2.0);
        float dens = mix(0.62, 0.28, fl / 2.0);
        vec2 g = q * scale + fl * 13.1;                             // fixed sky: no drift
        vec2 id = floor(g), f = fract(g);
        float h = hash(id + fl * 31.7);
        if (h > dens) continue;
        vec2 pos = vec2(hash(id + 5.3 + fl), hash(id + 9.1 + fl)) * 0.8 + 0.1;
        float d = length(f - pos) / scale;
        float on = step(hash(id + 77.0 + fl * 3.0), plug)
                 * (1.0 - step(hash(id + 55.0 + fl), clamp((b - 56.5) / 3.0, 0.0, 1.0)));   // dawn: unplugged one by one
        float tw = 0.55 + 0.45 * sin(t * (1.0 + 3.0 * hash(id + 2.2)) + h * 40.0);
        float size = mix(0.0018, 0.0060, fl / 2.0) * (0.6 + 0.8 * hash(id + 4.4));
        float core = 1.0 - smoothstep(size * 0.4, size, d);
        float glow = exp(-d / (size * (fl == 2.0 ? 6.0 : 2.5))) * (fl == 2.0 ? 0.35 : 0.12);
        glow *= 1.0 - smoothstep(0.03 / scale, 0.09 / scale, d);   // fade out well inside the cell (no square tiles)
        vec3 col = mix(vec3(0.62, 0.38, 1.0), vec3(0.92, 0.88, 1.0), hash(id + 8.8));
        c += col * on * tw * (core + glow) * mix(0.55, 1.4, fl / 2.0);
    }
    return c;
}

float arrowShape(vec2 p) {          // arrow pointing +y, ~1 unit tall (signed-ish distance)
    float head = max(abs(p.x) * 1.6 + p.y - 0.5, 0.15 - p.y);
    float shaft = max(abs(p.x) - 0.07, max(p.y - 0.2, -p.y - 0.5));
    return min(head, shaft);
}

// one sketched arrow from a to b: a shaft plus two quick head strokes
float sketchArrow(vec2 p, vec2 a, vec2 b, float w, float seed) {
    vec2 d = normalize(b - a + 1e-5), n = vec2(-d.y, d.x);
    float hl = length(b - a) * (0.22 + 0.1 * hash(vec2(seed, 9.0)));
    float m = sketchSeg(p, a, b, w, seed);
    m = max(m, sketchSeg(p, b, b - d * hl + n * hl * 0.6, w, seed + 1.0));
    m = max(m, sketchSeg(p, b, b - d * hl - n * hl * 0.6, w, seed + 2.0));
    return m;
}

// "pages of arrows to nowhere": loose pencil arrows scattered at random, each scribbled in
// at its own moment, all slowly drifting. Two scattered layers so there's no visible grid.
vec3 arrowsLayer(vec2 q, float R, float b, float t, vec3 ink, float crossed) {
    float m = 0.0;
    for (int L = 0; L < 2; L++) {
        float fl = float(L);
        vec2 g = q * (1.7 + fl * 0.6) + vec2(t * 0.03, -t * 0.02) * (1.0 + fl) + fl * 3.7;   // bigger arrows
        vec2 id = floor(g), f = fract(g) - 0.5;
        float h = hash(id + fl * 17.0);
        if (h > 0.62) continue;
        float appear = 10.0 + 3.5 * hash(id + 3.3 + fl);                // scribbled in from late V1a
        float drawn = clamp((b - appear) * 2.0, 0.0, 1.0);
        if (drawn <= 0.0) continue;
        vec2 ctr = (vec2(hash(id + 1.1), hash(id + 2.2)) - 0.5) * 0.3;
        float ang = hash(id + 4.4) * TAU + 0.15 * sin(t * 0.3 + h * 20.0);
        float len = 0.45 + 0.25 * hash(id + 5.5);
        vec2 dir = vec2(cos(ang), sin(ang));
        vec2 a = ctr - dir * len * 0.5, e = mix(a, ctr + dir * len * 0.5, drawn);
        float s = 100.0 + dot(id, vec2(7.0, 13.0)) + fl * 50.0;
        float w = 0.05;
        m = max(m, (drawn < 1.0 ? sketchSeg(f, a, e, w, s) : sketchArrow(f, a, e, w, s)));
        if (crossed > 0.0) {                                           // V4b: struck through, but kept
            vec2 xd = vec2(cos(ang + 1.3), sin(ang + 1.3)) * len * 0.26;
            m = max(m, sketchSeg(f, ctr - xd, ctr + xd, w * 0.8, s + 7.0) * crossed);
        }
    }
    m *= smoothstep(R * 0.97, R * 0.85, length(q));
    return ink * 0.9 * m;
}

// the word map: an empty bubble in the middle (the center word never gets written), six
// branches at uneven angles and lengths, each ending in a smaller empty bubble, with a few
// twigs of illegible "handwriting". All pencil, drawn in branch by branch.
vec3 mapLayer(vec2 q, float R, float b, float t, vec3 ink) {
    float grow = smoothstep(20.0, 22.5, b);
    float br = smoothstep(21.5, 25.0, b);
    float m = sketchRing(q, vec2(0.0), 0.11, vec2(1.35, 0.8), 0.014, 200.0) * smoothstep(20.0, 20.6, b);
    for (int k = 0; k < 6; k++) {
        float fk = float(k);
        float on = smoothstep(fk / 6.0, fk / 6.0 + 0.3, grow);
        if (on <= 0.0) continue;
        float a = fk * TAU / 6.0 + (hash(vec2(fk, 1.0)) - 0.5) * 0.9;
        vec2 dir = vec2(sin(a), cos(a)), nrm = vec2(dir.y, -dir.x);
        float L = R * mix(0.45, 0.78, hash(vec2(fk, 2.0)));
        vec2 s0 = dir * vec2(0.16, 0.10);                             // leave the center bubble
        vec2 mid = mix(s0, dir * L, 0.5) + nrm * (hash(vec2(fk, 3.0)) - 0.5) * 0.18;   // a bend
        vec2 tip = dir * L;
        float u = on;
        m = max(m, sketchSeg(q, s0, mix(s0, mid, min(u * 2.0, 1.0)), 0.016, 210.0 + fk));
        if (u > 0.5) m = max(m, sketchSeg(q, mid, mix(mid, tip, (u - 0.5) * 2.0), 0.016, 220.0 + fk));
        if (u >= 1.0) m = max(m, sketchRing(q, tip + dir * 0.07, 0.055, vec2(1.3, 0.75), 0.012, 230.0 + fk));
        // twigs with a scrawl of "words"
        for (int j = 0; j < 2; j++) {
            float fj = float(j);
            float tw = smoothstep(fj * 0.4, fj * 0.4 + 0.4, br) * step(0.3, hash(vec2(fk, 10.0 + fj)));
            if (tw <= 0.0) continue;
            vec2 base = mix(s0, tip, 0.45 + 0.3 * fj);
            float side = hash(vec2(fk, 20.0 + fj)) > 0.5 ? 1.0 : -1.0;
            vec2 tend = base + normalize(dir * 0.6 + nrm * side) * R * 0.18 * tw;
            m = max(m, sketchSeg(q, base, tend, 0.012, 240.0 + fk * 3.0 + fj));
            vec2 wq = q - tend - normalize(dir * 0.6 + nrm * side) * 0.02;
            float scrawl = (1.0 - smoothstep(0.004, 0.009, abs(wq.y + 0.012 * sin(wq.x * 140.0 + fk))))
                         * step(0.0, wq.x * side) * step(abs(wq.x), 0.09 * tw);
            m = max(m, scrawl * 0.7 * grain(q));
        }
    }
    return ink * 1.1 * m;
}

// pencil scribbles. Seeded, so V4 brings back exactly the marks V2 made.
float scribbleMask(vec2 q, float density, float blur) {
    float m = 0.0;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float on = smoothstep(fi / 3.0, fi / 3.0 + 0.33, density);
        if (on <= 0.0) continue;
        float n = fbm(q * (2.2 + fi * 0.9) + vec2(fi * 13.7, fi * 5.3));
        float lines = abs(fract(n * (7.0 + fi * 3.0)) - 0.5);
        float w = 0.03 + blur * 0.12;
        float area = smoothstep(0.45, 0.6, vnoise(q * 3.0 + fi * 9.1));
        m = max(m, (1.0 - smoothstep(w * 0.5, w, lines)) * area * on);
    }
    return m;
}

// last night's moon: tries to rise every 2 bars and never clears; V3b dives into a crater
vec3 moonLayer(vec2 q, float b, float t) {
    float ph = fract(b / 2.0);
    float zoom = smoothstep(52.0, 56.0, b);
    float lift = (0.16 * pow(sin(PI * ph), 3.0) + 0.004 * sin(t * 5.0) * sin(PI * ph)) * (1.0 - zoom);
    float s = mix(0.30, 3.2, zoom * zoom);
    vec2 crater = vec2(0.18, -0.12);
    vec2 ctr = mix(vec2(0.0, -0.55 + lift), -crater * s, zoom);
    return sceneVideo((q - ctr) / s * uB.w);      // * zoom par: undo Videozoom so the moon keeps its size
}

vec3 photoClock(vec2 q, float mins);   // defined below (the photographed clock)

vec3 sceneSong(vec2 q, float t) {
    // Song page Clock Size / Offset (uF.y, uF.zw): scale and shift the whole song picture on the head
    float sc = uF.y > 0.0 ? uF.y : 1.0;
    q = (q - uF.zw) / sc;
    float b = clamp(uF.x, 0.0, 95.999);
    float audio = clamp(uB.y, 0.0, 1.0);
    float r = length(q);
    // Lines only "boil" (get redrawn) where the lyrics are restless; elsewhere the pencil holds still.
    float restless = max(max(win(b, 10.0, 10.5, 15.5, 16.5),          // V1b: arrows to nowhere
                             win(b, 20.0, 20.5, 31.0, 32.0)),         // V2: word map, scribbles
                         win(b, 44.0, 46.0, 56.0, 57.0));              // V3: ~3 a.m.
    float fps = BOIL_FPS * (1.0 + 0.5 * win(b, 44.0, 46.0, 56.0, 57.0));
    gBoil = restless > 0.5 ? floor(t * fps) : 0.0;
    float dawn = smoothstep(56.0, 60.0, b) * (1.0 - step(88.0, b));
    vec3 ink = mix(vec3(0.72, 0.55, 1.0), vec3(1.0, 0.86, 0.62), dawn);
    float R = dialRadius(b, audio);
    float inDial = 1.0 - smoothstep(R - 0.004, R + 0.004, r);
    float mins = clockMinutes(b);
    float freeze = win(b, 66.5, 66.6, 71.6, 72.0);                   // "not a single one I'd rephrase"
    float jitter = win(b, 44.0, 48.0, 56.0, 57.0) * (1.0 - freeze);  // ~3 a.m.
    float tb = t * (1.0 - freeze);

    vec3 c = vec3(0.03, 0.0, 0.06) * (1.0 - dawn) * smoothstep(0.0, 2.0, b);     // the dark room

    // V4: curtains thrown back. Light in the gap first, then the whole page (past the dial)
    float open = smoothstep(60.0, 61.5, b) * (1.0 - step(72.0, b));
    float gapW = 1.1 * smoothstep(60.0, 63.0, b) * open;                // opens all the way and stays open
    float inGap = (1.0 - smoothstep(gapW - 0.01, gapW, abs(q.x))) * step(0.001, gapW) * (1.0 - smoothstep(63.0, 64.0, b));
    float page = smoothstep(61.0, 64.0, b) * (1.0 - step(88.0, b));      // stays until it burns
    vec3 sun = vec3(1.0, 0.82, 0.55);
    c += sun * (0.9 * inGap + 0.32 * page * (0.8 + 0.2 * (1.0 - r)));     // page a bit dimmer so the marks read

    // the night picture slides apart with the curtains, then the warm dial comes back centered
    vec2 qs = q;
    if (b >= 60.0 && b < 63.5) qs.x -= sign(q.x) * gapW;
    float baseW = mix(0.25, 1.0, smoothstep(0.0, 4.0, b)) * (1.0 - win(b, 62.0, 63.0, 63.5, 64.5)) * (1.0 - inGap);
    float dialW = 1.0;

    c += dialLayer(qs, R, tb, ink) * baseW * dialW;
    c += starLayer(qs, b, t) * baseW * inDial;

    // V1b: arrows to nowhere
    float aW = win(b, 10.0, 10.5, 21.0, 23.0);
    if (aW > 0.0) c += arrowsLayer(q, R, b, t, ink, 0.0) * aW * inDial;

    // V2a: the word map
    float mW = win(b, 20.0, 20.1, 30.5, 32.0);                        // gone before the chorus
    if (mW > 0.0) c += mapLayer(q, R, b, t, ink) * mW * inDial;

    // V2b: margins full of maybes, scribbled until they blur (inside the dial; no outer band)
    float sW = win(b, 24.0, 24.1, 31.0, 32.5);
    if (sW > 0.0) {
        float m = scribbleMask(q, smoothstep(24.0, 27.5, b), smoothstep(26.0, 31.5, b));
        c += ink * 0.6 * m * sW * inDial;
    }

    // chorus 1: fire held inside the dial, audio capped
    float fW = win(b, 32.0, 32.3, 39.6, 40.6);
    if (fW > 0.0) {
        gAudio = 0.5;
        c += sceneWrapped(1, q / max(R, 0.3), t) * 0.8 * fW * inDial;
        gAudio = 1.0;
    }

    // V3: the moon (and a dim nebula), answering the voice backwards in V3b
    float moW = win(b, 42.0, 44.0, 57.0, 59.0);                       // rises a couple of bars after the chorus
    if (moW > 0.0) {
        float inv = mix(1.0, 1.0 - 0.85 * audio, win(b, 52.0, 52.5, 56.0, 57.0));
        c += sceneWrapped(2, q * 1.3, t) * 0.12 * moW * inv * inDial;
        c += moonLayer(q, b, t) * moW * inv * inDial;
    }

    // V4b: the same scribbles, lit warm and sharp; the marks block the light
    float s4 = win(b, 63.5, 64.5, 87.0, 88.0);
    if (s4 > 0.0) {
        // the night's work, seen in daylight: V2's word map and V1's arrows, struck through but kept
        float wm = clamp(mapLayer(q, R, 30.0, 0.0, vec3(1.0)).r, 0.0, 1.0);
        float xa = arrowsLayer(q, R, 30.0, 0.0, vec3(1.0), 1.0).r;
        float strike = sketchSeg(q, vec2(-0.75, 0.35), vec2(0.7, -0.2), 0.03, 300.0) * smoothstep(65.0, 65.6, b)
                     + sketchSeg(q, vec2(-0.6, -0.45), vec2(0.75, 0.3), 0.03, 301.0) * smoothstep(65.8, 66.4, b);
        c = mix(c, c * 0.06, clamp(max(max(wm, xa), strike), 0.0, 1.0) * s4);
    }
    c *= 1.0 + 0.5 * win(b, 66.5, 66.55, 66.7, 67.2);                // the hold

    // final chorus: the circle is gone, the fire fills the head and follows the voice
    // final chorus: the page burns. A ragged burning edge climbs from the bottom over ~4 bars,
    // scorching the paper just ahead of it; behind it the drawing is gone and the fire is free.
    float fin = step(72.0, b) * (1.0 - step(88.0, b));
    float burned = 0.0;
    if (fin > 0.0) {
        float front = mix(-1.35, 1.4, smoothstep(72.0, 76.0, b));
        float e = q.y + 0.28 * (fbm(q * 2.3 + 4.0) - 0.5) + 0.04 * sin(q.x * 9.0 + t * 1.3);
        burned = 1.0 - smoothstep(front - 0.015, front + 0.015, e);
        float scorch = smoothstep(front + 0.22, front, e) * (1.0 - burned);
        c *= (1.0 - burned) * (1.0 - 0.8 * scorch);                     // the page chars, then it's gone
        float big = smoothstep(80.0, 81.0, b);                         // the shouted ahhs
        vec2 fq = vec2(q.x * 0.55, q.y * 0.8 - 0.15) * mix(1.0, 0.85, big);
        vec3 fire = sceneWrapped(1, fq, t) * (0.8 + 0.5 * audio + 0.3 * big)
                  + vec3(0.4, 0.09, 0.02) * (0.35 + 0.5 * audio) * (1.0 - 0.4 * r);
        c += fire * burned;
        float edge = (1.0 - smoothstep(0.0, 0.05, abs(e - front))) * (1.0 - smoothstep(76.0, 76.5, b));
        float flick = 0.7 + 0.6 * vnoise(vec2(q.x * 12.0, t * 6.0));
        c += vec3(1.0, 0.5, 0.1) * edge * flick * 1.6;                 // the burning edge
    }

    // the hands, on top of everything (6:00 in the final chorus: as far apart as they get)
    c += handsLayer(qs, min(R, 0.95), mins, jitter, t, ink) * baseW * mix(1.0, 0.55, fin);

    // Bookends: the real clock on the wall (the photo) is the room; the pencil clock is the page.
    // Intro + V1a: the photo at 12:09, lit purple once the "sky" is plugged in at bar 8.
    // V1b: the pencil drawing scribbles in over it and the photo fades (the song moves onto the page).
    // Ending: hard cut back to the photo at 12:09 - the next night, the loop.
    float sketchW = smoothstep(9.5, 11.0, b) * (1.0 - step(88.0, b));
    float photoW = (1.0 - smoothstep(10.5, 12.5, b)) + step(88.0, b);
    c *= sketchW * mix(0.9 + 0.15 * vnoise(q * 38.0), 1.0, burned);   // paper tooth: unburned page only, fixed
    if (photoW > 0.0) {
        float lit = smoothstep(1.0, 3.0, b) * (1.0 - step(88.0, b)) + step(88.0, b);   // purple early in the intro
        vec3 tint = mix(vec3(0.85, 0.82, 0.9), vec3(0.55, 0.22, 1.0), lit);   // saturated: pale lavender read as white   // room light -> purple LEDs
        float bright = mix(0.25, 1.0, smoothstep(0.0, 3.0, b));             // eyes adjusting to the dark
        c += photoClock(q, mins) * tint * bright * photoW;
    }

    c *= 1.0 - 0.55 * win(b, 36.0, 36.1, 36.9, 37.3);                // "Not out loud": a dip, not a blackout
    c *= 1.0 - smoothstep(92.0, 96.0, b);                             // last hum: fade all the way out
    return c;
}

// ================================================================ clock photo
// Inputs: 1 = Assets/clock-face.png (cropped: dial fills the square, center = clock center)
//         2 = clock-hand-hour.png, 3 = clock-hand-minute.png (premultiplied, transparent)
// Hand crops: pivot = center of the hub hole, horizontally centered in the image.
//   hour   261 x 750,  pivot y 663.5 px from top, tip 6 px from top
//   minute 151 x 1014, pivot y 943.5 px from top, tip 6 px from top
const float FACE_R = 0.95;          // dial radius on the head (head radius = 1)

// one photographed hand, rotated clockwise from 12 by angle a, pivot at the center
// returns premultiplied rgba
vec4 photoHand(int idx, vec2 q, float a, float pivotY, float lengthOnHead) {
    vec2 res = uTD2DInfos[idx].res.zw;                 // w, h in pixels
    float tipToPivot = pivotY - 6.0;
    float s = lengthOnHead / tipToPivot;              // head units per pixel
    vec2 d = vec2(sin(a), cos(a)), rt = vec2(d.y, -d.x);
    float along = dot(q, d), across = dot(q, rt);
    vec2 px = vec2((res.x - 1.0) * 0.5 + across / s, pivotY - along / s);   // pixels, y down
    vec2 st = vec2(px.x / res.x, 1.0 - px.y / res.y);
    if (st.x < 0.0 || st.x > 1.0 || st.y < 0.0 || st.y > 1.0) return vec4(0.0);
    return texture(sTD2DInputs[idx], st);
}

// minutes after midnight -> the photo clock (face + shadowed hands)
vec3 photoClock(vec2 q, float mins) {
    vec3 c = vec3(0.0);
    vec2 fst = q / FACE_R * 0.5 + 0.5;
    if (all(greaterThanEqual(fst, vec2(0.0))) && all(lessThanEqual(fst, vec2(1.0))))
        c = texture(sTD2DInputs[1], fst).rgb;
    float am = mins / 60.0 * TAU, ah = mins / 720.0 * TAU;
    vec2 sh = vec2(0.012, -0.018);                    // drop shadow: light from the upper left
    float shadow = max(photoHand(2, q - sh, ah, 663.5, FACE_R * 0.52).a,
                       photoHand(3, q - sh, am, 943.5, FACE_R * 0.80).a);
    c *= 1.0 - 0.45 * shadow;
    vec4 h = photoHand(2, q, ah, 663.5, FACE_R * 0.52);
    c = c * (1.0 - h.a) + h.rgb;
    vec4 m = photoHand(3, q, am, 943.5, FACE_R * 0.80);
    c = c * (1.0 - m.a) + m.rgb;
    return c;
}

// scene 7: test the photo clock. Minute hand: one turn every 10 s; hour hand follows.
vec3 sceneClockPhoto(vec2 q, float t) {
    return photoClock(q, mod(t, 7200.0) * 6.0);
}

vec3 scene(int i, vec2 q, vec2 p, float t) {
    if (i <= 0) return sceneVideo(q);
    if (i <= 2) return sceneWrapped(i, q, t);
    if (i == 3) return sceneTest(q, p, fract(t));
    if (i == 4) return sceneConstellation(p, mod(t, 238.0));    // 238 = 17 x 14 s cycles
    if (i == 6) return sceneSong(q, t);
    if (i == 7) return sceneClockPhoto(q, t);
    return sceneScan(q, mod(t, 240.0));                         // 240 = 20 x 12 s scans
}

void main() {
    float t = uA.x;
    vec2 p = vUV.st * 2.0 - 1.0;                    // head-local, -1..1
    vec2 up = normalize(uD.yz + vec2(1e-5));
    vec2 rt = vec2(up.y, -up.x);
    vec2 q = vec2(dot(p, rt), dot(p, up));          // upright

    // crossfade straight from scene A to scene B (no passing through the scenes in between)
    int s0 = int(clamp(uE.x, 0.0, 7.0) + 0.5);
    int s1 = int(clamp(uE.y, 0.0, 7.0) + 0.5);
    float m = clamp(uE.z, 0.0, 1.0);
    vec3 c = scene(s0, q, p, t);
    if (m > 0.001 && s1 != s0) c = mix(c, scene(s1, q, p, t), m);

    c = hueShift(c, uB.x);
    if (uG.y > 0.001) c = mix(c, hueShift(c, uG.x), uG.y);   // pedal 3: color cycle
    c *= uA.z;
    float r = length(p);
    float feather = max(uB.z, 0.002);
    float alpha = (1.0 - smoothstep(1.0 - feather, 1.0, r)) * clamp(uD.x, 0.0, 1.0);
    fragColor = TDOutputSwizzle(vec4(c * alpha, alpha));
}
