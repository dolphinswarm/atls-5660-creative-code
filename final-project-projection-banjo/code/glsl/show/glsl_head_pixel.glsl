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

// clock time (minutes after midnight) through the song; eased between keys
const int NK = 14;
const float KB[NK] = float[NK](0.0, 8.0, 8.6, 20.0, 32.0, 40.0, 48.0, 56.0, 60.0, 72.0, 72.01, 88.0, 88.01, 96.0);
const float KM[NK] = float[NK](0.0, 0.0, 9.0, 13.0, 22.0, 26.0, 180.0, 192.0, 360.0, 366.0, 360.0, 360.0, 9.0, 9.0);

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
    r = mix(r, 1.08, smoothstep(72.0, 72.4, b) * (1.0 - step(88.0, b)));  // first "ahh": the circle breaks
    return r;
}

// test-pattern rings + 12 hour ticks
vec3 dialLayer(vec2 q, float R, float t, vec3 ink) {
    float r = length(q);
    vec3 c = vec3(0.0);
    float breathe = 0.75 + 0.25 * sin(t * 0.8);
    for (int i = 1; i <= 3; i++) {
        float rr = R * float(i) / 3.0;
        float w = (i == 3) ? 0.010 : 0.005;
        c += ink * ((i == 3) ? 0.9 : 0.3) * (1.0 - smoothstep(w, w + 0.006, abs(r - rr))) * breathe;
    }
    float a = atan(q.x, q.y);                                     // clockwise from 12
    float k = floor(a / (TAU / 12.0) + 0.5);
    float ad = abs(a - k * TAU / 12.0) * r;
    float tick = (1.0 - smoothstep(0.006, 0.012, ad)) * step(R * 0.86, r) * step(r, R * 0.97);
    return c + ink * 0.8 * tick;
}

vec3 handsLayer(vec2 q, float R, float mins, float jitter, float t, vec3 ink) {
    float am = mins / 60.0 * TAU + jitter * (vnoise(vec2(t * 3.0, 1.0)) - 0.5) * 0.7;
    float ah = mins / 720.0 * TAU + jitter * (vnoise(vec2(t * 2.3, 7.0)) - 0.5) * 0.7;
    vec2 dm = vec2(sin(am), cos(am)), dh = vec2(sin(ah), cos(ah));
    float m = lineSeg(q, -dm * R * 0.08, dm * R * 0.84, 0.010);
    float h = lineSeg(q, -dh * R * 0.08, dh * R * 0.54, 0.018);
    float hub = 1.0 - smoothstep(0.025, 0.032, length(q));
    float flick = 1.0 - jitter * 0.6 * step(0.72, vnoise(vec2(t * 9.0, 3.0)));
    return ink * 1.1 * max(max(m, h), hub) * flick;
}

// the purple LED string across the top of the head; plugged in one bulb at a time at bar 8
vec3 ledLayer(vec2 q, float b, float t) {
    vec3 c = vec3(0.0);
    for (int k = 0; k < 9; k++) {
        float on = smoothstep(0.0, 0.25, b - (8.0 + float(k) * 0.18));
        float ang = radians(-60.0 + 15.0 * float(k));
        vec2 pos = 0.70 * vec2(sin(ang), cos(ang));                    // inside the hour ticks
        float d = length(q - pos);
        float tw = 0.8 + 0.2 * sin(t * 1.7 + float(k) * 2.1);
        c += vec3(0.6, 0.2, 1.0) * on * tw * ((1.0 - smoothstep(0.015, 0.024, d)) + 0.35 * exp(-d * 30.0));
    }
    float a = atan(q.x, q.y), r = length(q);                       // the cord, hanging down the rim
    float cord = (1.0 - smoothstep(0.003, 0.007, abs(r - 0.9))) * step(radians(60.0), a) * step(a, radians(95.0));
    return c + vec3(0.25, 0.2, 0.3) * cord * smoothstep(8.0, 8.5, b);
}

float arrowShape(vec2 p) {          // arrow pointing +y, ~1 unit tall (signed-ish distance)
    float head = max(abs(p.x) * 1.6 + p.y - 0.5, 0.15 - p.y);
    float shaft = max(abs(p.x) - 0.07, max(p.y - 0.2, -p.y - 0.5));
    return min(head, shaft);
}

// "pages of arrows to nowhere": arrows drifting and turning, kept off the rim
vec3 arrowsLayer(vec2 q, float R, float t, vec3 ink) {
    float rot = t * 0.05;
    vec2 p = mat2(cos(rot), -sin(rot), sin(rot), cos(rot)) * q;
    vec2 g = p * 4.0 + vec2(t * 0.07, t * 0.04);
    vec2 id = floor(g), f = fract(g) - 0.5;
    float h = hash(id);
    float ang = h * TAU + t * (h - 0.5) * 0.8;
    vec2 lp = mat2(cos(ang), -sin(ang), sin(ang), cos(ang)) * f / 0.32;
    float m = (1.0 - smoothstep(0.0, 0.08, arrowShape(lp))) * step(0.35, h);
    m *= smoothstep(R * 0.98, R * 0.85, length(q));
    return ink * 0.6 * m;
}

// six spokes (12, 2, 4, 6, 8, 10 o'clock) branching like a word map; the center word is empty
vec3 mapLayer(vec2 q, float R, float b, float t, vec3 ink) {
    float grow = smoothstep(20.0, 22.0, b);
    float br = smoothstep(21.5, 24.0, b);
    float m = 0.0;
    for (int k = 0; k < 6; k++) {
        float a = float(k) * TAU / 6.0;
        vec2 dir = vec2(sin(a), cos(a)), nrm = vec2(dir.y, -dir.x);
        float L = max(R * 0.88 * grow, 0.071);
        m = max(m, lineSeg(q, dir * 0.07, dir * L, 0.004));
        vec2 tip = dir * L;
        m = max(m, lineSeg(q, tip, tip - dir * 0.05 + nrm * 0.03, 0.004) * grow);
        m = max(m, lineSeg(q, tip, tip - dir * 0.05 - nrm * 0.03, 0.004) * grow);
        for (int j = 0; j < 3; j++) {
            float on = smoothstep(float(j) * 0.25, float(j) * 0.25 + 0.3, br);
            if (on <= 0.0) continue;
            vec2 base = dir * R * 0.88 * (0.35 + 0.22 * float(j));
            float side = (hash(vec2(float(k), float(j))) > 0.5) ? 1.0 : -1.0;
            float bl = R * 0.22 * (1.0 - 0.3 * float(j)) * on;
            m = max(m, lineSeg(q, base, base + normalize(dir + nrm * side * 0.9) * bl, 0.003));
            m = max(m, lineSeg(q, base, base + normalize(dir - nrm * side * 0.9) * bl * 0.6, 0.003));
        }
    }
    vec3 c = ink * 0.75 * m;
    float blink = (1.0 - smoothstep(0.035, 0.05, length(q))) * step(0.5, fract(t)) * grow;
    return mix(c, vec3(1.0, 1.0, 0.0), blink);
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
    float lift = (0.16 * pow(sin(PI * ph), 3.0) + 0.012 * sin(t * 9.0) * sin(PI * ph)) * (1.0 - zoom);
    float s = mix(0.30, 3.2, zoom * zoom);
    vec2 crater = vec2(0.18, -0.12);
    vec2 ctr = mix(vec2(0.0, -0.55 + lift), -crater * s, zoom);
    return sceneVideo((q - ctr) / s * uB.w);      // * zoom par: undo Videozoom so the moon keeps its size
}

vec3 sceneSong(vec2 q, float t) {
    // Song page Clock Size / Offset (uF.y, uF.zw): scale and shift the whole song picture on the head
    float sc = uF.y > 0.0 ? uF.y : 1.0;
    q = (q - uF.zw) / sc;
    float b = clamp(uF.x, 0.0, 95.999);
    float audio = clamp(uB.y, 0.0, 1.0);
    float r = length(q);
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
    float gapW = 0.55 * open * (1.0 - smoothstep(62.5, 63.5, b));
    float inGap = (1.0 - smoothstep(gapW - 0.01, gapW, abs(q.x))) * step(0.001, gapW);
    float page = smoothstep(61.0, 64.0, b) * (1.0 - step(72.0, b));
    vec3 sun = vec3(1.0, 0.82, 0.55);
    c += sun * (0.9 * inGap + 0.45 * page * (0.8 + 0.2 * (1.0 - r)));

    // the night picture slides apart with the curtains, then the warm dial comes back centered
    vec2 qs = q;
    if (b >= 60.0 && b < 63.5) qs.x -= sign(q.x) * gapW;
    float baseW = mix(0.25, 1.0, smoothstep(0.0, 4.0, b)) * (1.0 - win(b, 62.0, 63.0, 63.5, 64.5)) * (1.0 - inGap);
    float dialW = 1.0 - smoothstep(72.0, 72.4, b) * (1.0 - step(88.0, b));

    c += dialLayer(qs, R, tb, ink) * baseW * dialW;
    c += ledLayer(qs, b, t) * (1.0 - dawn) * baseW;

    // V1b: arrows to nowhere
    float aW = win(b, 12.0, 12.5, 21.0, 23.0);
    if (aW > 0.0) c += arrowsLayer(q, R, t, ink) * aW * inDial;

    // V2a: the word map
    float mW = win(b, 20.0, 20.1, 33.0, 35.0);
    if (mW > 0.0) c += mapLayer(q, R, b, t, ink) * mW * inDial;

    // V2b: margins full of maybes, scribbled until they blur (inside the dial; no outer band)
    float sW = win(b, 24.0, 24.1, 33.0, 36.0);
    if (sW > 0.0) {
        float m = scribbleMask(q, smoothstep(24.0, 27.5, b), smoothstep(26.0, 31.5, b));
        c += ink * 0.35 * m * sW * inDial;
    }

    // chorus 1: fire held inside the dial, audio capped
    float fW = win(b, 32.0, 32.3, 39.6, 40.6);
    if (fW > 0.0) {
        gAudio = 0.35;
        c += sceneWrapped(1, q / max(R, 0.3), t) * 0.55 * fW * inDial;
        gAudio = 1.0;
    }

    // V3: the moon (and a dim nebula), answering the voice backwards in V3b
    float moW = win(b, 40.0, 41.0, 57.0, 59.0);
    if (moW > 0.0) {
        float inv = mix(1.0, 1.0 - 0.85 * audio, win(b, 52.0, 52.5, 56.0, 57.0));
        c += sceneWrapped(2, q * 1.3, t) * 0.12 * moW * inv * inDial;
        c += moonLayer(q, b, t) * moW * inv * inDial;
    }

    // V4b: the same scribbles, lit warm and sharp; the marks block the light
    float s4 = win(b, 63.5, 64.5, 71.5, 72.2);
    if (s4 > 0.0) {
        float m = scribbleMask(q, 1.0, 0.0);
        c = mix(c, c * 0.25, m * s4);
    }
    c *= 1.0 + 0.5 * win(b, 66.5, 66.55, 66.7, 67.2);                // the hold

    // final chorus: the circle is gone, the fire fills the head and follows the voice
    float fin = step(72.0, b) * (1.0 - step(88.0, b));
    if (fin > 0.0) {
        float big = smoothstep(80.0, 81.0, b);                         // the shouted ahhs
        vec2 fq = vec2(q.x * 0.55, q.y * 0.8 - 0.15) * mix(1.0, 0.85, big);   // wide + tall: past the old rim
        c += sceneWrapped(1, fq, t) * (0.8 + 0.5 * audio + 0.3 * big);
        c += vec3(0.4, 0.09, 0.02) * (0.35 + 0.5 * audio) * (1.0 - 0.4 * r);   // embers everywhere
        c += vec3(1.0, 0.9, 0.75) * 0.8 * (1.0 - smoothstep(72.0, 72.8, b));   // the first "ahh"
    }

    // the hands, on top of everything (6:00 in the final chorus: as far apart as they get)
    c += handsLayer(qs, min(R, 0.95), mins, jitter, t, ink) * baseW * mix(1.0, 0.55, fin);

    c *= 1.0 - 0.9 * win(b, 36.0, 36.1, 36.9, 37.3);                 // "Not out loud"
    c *= 1.0 - 0.6 * smoothstep(94.0, 96.0, b);                       // last hum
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
