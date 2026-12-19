/// Skuggorna kompileras när appen startar, så att bygget inte behöver Apples separata Metal-verktyg.
let skySource = """
#include <metal_stdlib>
using namespace metal;

struct Values { float4 view, look, mood, zenith, middle, horizon, lit, shade, town, life, wind; };
struct Corner { float4 position [[position]]; };

vertex Corner whole(uint i [[vertex_id]]) {
    float2 p = float2((i << 1) & 2, i & 2);
    Corner out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

static float ramp(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3.0 - 2.0 * t); }
static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
}
static float2 turn(float2 p) { return float2(1.62 * p.x - 1.18 * p.y, 1.18 * p.x + 1.62 * p.y); }
static float layers5(float2 p) { float s = 0.0, a = 0.52; for (int i = 0; i < 5; i++) { s += a * noise(p); p = turn(p) + 7.3; a *= 0.5; } return s; }
static float layers3(float2 p) { float s = 0.0, a = 0.56; for (int i = 0; i < 3; i++) { s += a * noise(p); p = turn(p) + 3.1; a *= 0.5; } return s; }
static float clouds(float2 p, float time) {
    float2 w = float2(layers3(p * 0.9 + time * 0.010), layers3(p * 0.9 + 5.2 - time * 0.008));
    return layers5(p + w * 0.85);
}

// Himlens farg pa hojden e. Gloden ligger brett langs horisonten, utan nagon sol.
static float3 glowing(constant Values &v, float e, float x) {
    float3 c = mix(v.horizon.rgb, v.middle.rgb, ramp(0.0, 0.30, e));
    c = mix(c, v.zenith.rgb, ramp(0.16, 0.86, e));
    float think = saturate(v.mood.w) * (1.0 - saturate(v.mood.z));
    float pulse = 0.62 + 0.38 * sin(v.view.z * 2.1);
    float3 aura = (float3(1.0, 0.56, 0.28) * 0.24 * exp(-e * 5.8) + float3(0.95, 0.72, 0.44) * 0.14 * exp(-e * 18.0)) * exp(-x * x * 1.45) * think * pulse;
    return c + aura + v.mood.y * (float3(1.0, 0.50, 0.22) * 0.34 * exp(-e * 9.0) + float3(1.0, 0.66, 0.36) * 0.20 * exp(-e * 26.0)) * exp(-x * x * 2.2);
}

// u raknas nerifran, som i verkligheten.
static float3 ray(constant Values &v, float2 u) {
    float2 p = float2((u.x - 0.5) * v.view.x / v.view.y, u.y - 0.5) * 1.1;
    float c = cos(v.view.w), s = sin(v.view.w);
    float3 d = normalize(float3(p.x, p.y * c + s, c - p.y * s));
    float cy = cos(v.look.x), sy = sin(v.look.x);
    return float3(d.x * cy + d.z * sy, d.y, d.z * cy - d.x * sy);
}

// Galaxen bakom Kod. life ar hur mycket som byggts, ljusvagen nar koden ar klar, vilan efterat och hur mycket Kod som syns.
static float4 orbit(constant Values &v) { // lutning, vridning, storlek, hojd over mitten
    float t = v.view.z;
    return float4(mix(1.16, 0.98, v.life.x) + 0.03 * sin(t * 0.07), -0.46 + 0.04 * sin(t * 0.05),
                  mix(mix(0.80, 1.0, v.life.x), 0.62, v.life.z) * 0.56, mix(0.085, 0.17, v.life.z));
}
static float crest(constant Values &v, float r, float narrow) {
    float far = (r - v.life.y * 1.5) * narrow;
    return exp(-far * far) * step(0.001, v.life.y) * (1.0 - v.life.y);
}
static float grain(float2 p) { float3 q = fract(float3(p.x, p.y, p.x) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float smoke(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(grain(i), grain(i + float2(1, 0)), f.x), mix(grain(i + float2(0, 1)), grain(i + float2(1, 1)), f.x), f.y);
}
static float dust(float2 p) {
    float s = 0.0, a = 0.52;
    for (int i = 0; i < 5; i++) { s += a * smoke(p); p = turn(p) + 7.3; a *= 0.5; }
    return s;
}

static float4 galaxy(constant Values &v, float2 u, float time) {
    float2 p = float2((u.x - 0.5) * v.view.x / max(v.view.y, 1.0) - v.look.x * 0.16, u.y - 0.5);
    float3 c = mix(float3(0.013, 0.016, 0.040), float3(0.001, 0.002, 0.008), ramp(0.0, 0.95, u.y));
    c += float3(0.010, 0.016, 0.040) * dust(p * 3.0 + time * 0.004) * ramp(0.2, 0.8, u.y);
    float g = saturate(v.life.x);
    if (g < 0.001) return float4(c, 1.0);

    float4 o = orbit(v);
    float2 m = (p - float2(0.0, o.w)) / o.z;
    m = float2(m.x * cos(o.y) + m.y * sin(o.y), m.y * cos(o.y) - m.x * sin(o.y));
    float2 d = float2(m.x, m.y / cos(o.x));
    float r = length(d);
    // Mitt i karnan finns ingen vinkel.
    float angle = (r > 0.0001 ? atan2(d.y, d.x) : 0.0) + time * 0.030;
    float reach = ramp(0.02, 1.0, g) * 1.25;
    float winding = angle + log(max(r, 0.03) / 0.08) * 2.55;
    float2 still = float2(cos(angle), sin(angle)) * r;
    float thick = dust(still * 3.4 + float2(3.1, 7.7));
    float fine = dust(still * 9.0 + thick * 2.2);
    float bend = 2.0 * winding + thick * 1.5 - 0.75;
    float arm = pow(saturate(0.5 + 0.5 * cos(bend)), 1.9) * (0.72 + 0.56 * dust(float2(winding * 1.6, r * 7.0) + still * 5.0));
    float disk = exp(-r * 2.5) * (1.0 - ramp(reach * 0.55, reach + 0.05, r));
    float lane = pow(saturate(0.5 + 0.5 * cos(bend - 1.05)), 9.0) * ramp(0.30, 0.62, fine) * ramp(0.05, 0.16, r) * (1.0 - ramp(0.6, 1.05, r));
    float3 gas = mix(float3(0.46, 0.27, 0.40), float3(0.15, 0.27, 0.56), ramp(0.12, 0.62, r + thick * 0.22 - 0.1));
    float amount = ramp(0.05, 0.95, g);
    float3 light = gas * (arm * (0.55 + fine) + 0.10) * disk * 1.25 * amount;
    light *= 1.0 - lane * 0.80;
    float core = length(float2(m.x, m.y * 1.55));
    light += float3(1.0, 0.70, 0.42) * (exp(-core * 9.0) * 1.05 + exp(-core * 26.0) * 1.2) * ramp(0.0, 0.75, g);
    light += float3(0.45, 0.42, 0.62) * exp(-core * 3.2) * 0.13 * amount;
    light += (gas * 1.4 + float3(0.35, 0.30, 0.28)) * crest(v, r, 4.2) * (0.30 + arm) * 0.38;
    // Lugnare ljus i vilan och langst ner, dar orden ligger.
    light *= mix(1.0, 0.26, v.life.z) * mix(1.0, 0.38, ramp(0.10, -0.30, p.y));
    c += light;
    return float4(c / (1.0 + c * 0.32), 1.0);
}

// Varje stjarna har en plats pa himlen och en plats i galaxen. Den flyttar nar det ar dess tur.
struct Star { float4 a, b, c; }; // a: radie, vinkel, hojd, tur. b: plats x y, storlek, ton. c: slump, ljus pa himlen
struct Spark { float4 position [[position]]; float size [[point_size]]; float3 color; float body [[flat]]; };

vertex Spark star(uint i [[vertex_id]], constant Values &v [[buffer(0)]], const device Star *stars [[buffer(1)]]) {
    Star s = stars[i];
    float time = v.view.z;
    float4 o = orbit(v);
    float join = ramp(s.a.w, s.a.w + 0.20, v.life.x), away = 1.0 - join;
    float r = s.a.x * (1.0 + away * away * 0.8) + away * 0.05;
    float angle = s.a.y - time * 0.030 + away * 2.3;
    float3 p = float3(cos(angle) * r, s.a.z * (1.0 + away * 1.5), sin(angle) * r);
    p = float3(p.x, p.y * sin(o.x) + p.z * cos(o.x), p.z * sin(o.x) - p.y * cos(o.x));
    p.xy = float2(p.x * cos(o.y) - p.y * sin(o.y), p.x * sin(o.y) + p.y * cos(o.y));
    float deep = 1.0 / (1.0 + p.z * 0.28);
    float2 there = p.xy * o.z * deep + float2(0.0, o.w);
    float2 home = s.b.xy + float2(sin(time * 0.02 + s.c.x * 40.0), cos(time * 0.017 + s.c.x * 70.0)) * 0.004;
    // De som syns pa himlen glider dit mjukt. Resten tands forst nara sin plats.
    float2 at = mix(home, there, s.c.y > 0.0 ? mix(join, ramp(0.0, 0.55, join), 1.0 - s.c.y) : ramp(0.0, 0.55, join));
    at.x += v.look.x * 0.16;

    float flash = join * away * 4.0;
    float wave = crest(v, s.a.x, 5.0);
    float twinkle = 0.72 + 0.28 * sin(time * (0.5 + s.c.x * 1.9) + s.c.x * 90.0);
    float seen = mix(s.c.y, 1.0, ramp(0.35, 0.95, join));
    float core = exp(-s.a.x * 5.5);
    float3 color = mix(mix(float3(0.62, 0.78, 1.0), float3(1.0, 0.96, 0.92), s.b.w), float3(1.0, 0.80, 0.58), core);
    color = mix(color, float3(1.0, 0.60, 0.66), step(0.95, s.b.w) * (1.0 - core) * 0.6);
    color = mix(float3(0.86, 0.92, 1.0), color, join);
    float power = mix(0.75, 0.46 + 0.34 * core, join) * seen * twinkle * (1.0 + flash * 0.8 + wave * 1.6);
    power *= mix(1.0, 0.40, v.life.z) * mix(1.0, 0.40, ramp(0.10, -0.30, at.y)) * v.life.w;

    Spark out;
    out.body = s.b.z * (1.0 + flash * 0.5 + wave * 0.5);
    out.position = float4(at.x * 2.0 * v.view.y / max(v.view.x, 1.0), at.y * 2.0, 0.0, 1.0);
    out.size = max(1.5, out.body * v.view.x / 393.0 * deep * mix(1.0, 0.8, v.life.z));
    out.color = color * power;
    return out;
}

fragment float4 spark(Spark in [[stage_in]], float2 at [[point_coord]]) {
    float r = length(at - 0.5) * 2.0;
    float f = in.body > 3.0 ? exp(-r * r * 22.0) + 0.16 * exp(-r * r * 4.5) : exp(-r * r * 3.6);
    return float4(in.color * f * (1.0 - ramp(0.75, 1.0, r)), 1.0);
}

// Bottarnas vik: himlen overst, en smal remsa vatten och sedan mycket sand for molnen att ligga pa. level ar horisontens hojd.
static float4 strand(float2 u, float aspect, float t, float night, float dusk, float level) {
    float x = u.x;
    float y = u.y - level;
    float sunX = 0.714;
    float dx = (x - sunX) * aspect;
    float dy = y - (0.062 + 0.025 * night);
    float radius = sqrt(dx * dx + dy * dy);
    float3 skyTop = mix(float3(0.078, 0.295, 0.489), float3(0.042, 0.065, 0.166), night);
    float3 skyBand = mix(float3(0.32, 0.604, 0.738), float3(0.135, 0.205, 0.39), night);
    float3 blush = mix(float3(0.995, 0.812, 0.625), float3(0.52, 0.425, 0.59), night);
    float3 lamp = mix(float3(1.0, 0.807, 0.48), float3(0.69, 0.86, 1.0), night);
    skyBand = mix(skyBand, float3(0.56, 0.436, 0.621), dusk * 0.64);
    blush = mix(blush, float3(1.0, 0.55, 0.34), dusk * 0.85);

    if (y >= 0.0) {
        float3 c = mix(blush, skyBand, ramp(0.0, 0.178, y));
        c = mix(c, skyTop, ramp(0.115, 0.54, y));
        c += lamp * exp(-radius * 10.2) * mix(0.36, 0.20, night);
        c += lamp * exp(-radius * 45.0) * 0.32;
        float disc = mix(0.022, 0.017, night);
        c = mix(c, mix(float3(1.24, 1.21, 1.078), float3(0.95, 0.99, 1.08), night), 1.0 - ramp(disc - 0.0007, disc + 0.0007, radius));
        // Tunna vindstrak och soldis, lagre och tatare nara horisonten.
        float2 loc = float2(2.6 * x + 0.012 * t, 19.0 * y + 0.42 * x);
        float mist = layers5(loc + 0.83 * layers3(loc * 1.55 + t * 0.003));
        float haze = ramp(0.49, 0.84, mist) * ramp(0.012, 0.09, y) * (1.0 - ramp(0.15, 0.38, y));
        c = mix(c, mix(float3(1.0, 0.91, 0.82), float3(0.46, 0.53, 0.76), night), 0.40 * haze);
        // Tva disiga uddar med en smal ljus rand vid vattnet.
        float hill = layers5(float2(9.0 * x, 8.3));
        float ridge = (0.034 + 0.051 * hill) * (1.0 - ramp(-0.02, 0.42, x)) + 0.054 * hill * ramp(0.85, 1.04, x);
        float bluff = (0.024 + 0.041 * layers5(float2(14.0 * x, 5.6))) * (1.0 - ramp(-0.08, 0.26, x));
        if (ridge > 0.0007) c = mix(c, mix(skyTop, blush, 0.48 + 0.13 * hill), 1.0 - ramp(ridge - 0.0006, ridge + 0.0006, y));
        if (bluff > 0.0007) c = mix(c, mix(skyTop, blush, 0.21 + 0.1 * hill), 1.0 - ramp(bluff - 0.0006, bluff + 0.0006, y));
        float stars = ramp(0.11, 0.31, y) * (1.0 - haze);
        return float4(c, 1.0 - stars);
    }

    float z = -y;
    float distanceScale = 1.0 / (0.05 + z);
    float2 sea = float2((x - 0.5) * aspect * distanceScale, 0.8 * distanceScale);
    float ripple = noise(sea * float2(8.4, 17.0) + float2(t * 0.24, t * 0.88));
    float ripple2 = noise(sea * float2(20.0, 46.0) + float2(-t * 0.52, t * 1.7));
    float swell = layers3(sea * float2(1.2, 2.4) + float2(t * 0.05, t * 0.15));
    float w = 0.58 * ripple + 0.42 * ripple2 - 0.5;
    float3 deep = mix(float3(0.063, 0.361, 0.505), float3(0.065, 0.138, 0.27), night);
    float3 shallows = mix(float3(0.196, 0.735, 0.744), float3(0.092, 0.342, 0.455), night);
    float3 surf = mix(float3(0.975, 1.0, 0.976), float3(0.65, 0.815, 0.972), night);
    float3 water = mix(deep, shallows, ramp(0.013, 0.19, z + 0.061 * (swell - 0.5)));
    float inlet = (1.0 - ramp(0.05, 0.38, x + 0.07 * w)) + 0.55 * ramp(0.86, 1.0, x + 0.06 * w);
    water += (w * 0.22 + 0.13 * (swell - 0.5)) * (1.0 - 0.46 * night);
    water = mix(water, blush, exp(-z * 29.0) * (0.68 + 0.45 * w));
    water = mix(water, mix(skyTop, blush, 0.32), inlet * 0.87 * exp(-z * 40.0));
    // Strimman av ljus breddas i forgrunden och bryts upp i korta reflexer.
    float litX = dx + z * (0.11 * w + 0.07 * (swell - 0.5));
    float glint = exp(-abs(litX) / (0.011 + 0.21 * z));
    water += lamp * glint * (0.22 + 1.55 * ramp(-0.04, 0.35, w)) * exp(-z * 6.4);
    water += surf * ramp(0.32, 0.48, w) * 0.36;

    // En sned strandlinje med tre mjuka branningar, tunn skumkant och en vat spegel i sanden.
    float coast = 0.142 + 0.066 * x + 0.012 * sin(x * 5.2 + 0.4) + 0.008 * noise(float2(7.5 * x, 3.8));
    float flow = 0.013 * sin(0.8 * t + 2.1 * x) + 0.005 * sin(1.6 * t - 5.6 * x);
    float wrinkle = layers3(float2(10.0 * x + 0.16 * t, 28.0 * z - t * 0.4));
    float edge = coast + flow + (wrinkle - 0.5) * 0.017 - z;
    float3 sand = mix(float3(0.945, 0.795, 0.62), float3(0.293, 0.29, 0.391), night);
    float3 shore = mix(sand, blush, 0.25 * dusk);
    // Rafflor i sanden, storre ju narmare man star.
    float inland = z - coast, near = 1.0 / (1.02 - z * 0.9);
    float2 dune = float2((x - 0.5) * aspect * near * 14.0, near * 21.0);
    float rib = noise(float2(dune.x * 0.55 + layers3(dune * 0.35) * 2.6, dune.y * 2.3 + layers3(dune * 0.5 + 4.0) * 3.0));
    shore += (rib - 0.5) * 0.075 * ramp(0.05, 0.2, inland) * (1.0 - 0.4 * night) + (layers3(dune * 0.8 + 9.0) - 0.5) * 0.06;
    shore += (noise(float2(x * 326.0, z * 512.0)) - 0.5) * 0.045;
    shore *= 1.0 - 0.1 * ramp(0.1, 0.5, inland);
    shore += lamp * 0.1 * exp(-abs(dx - z * 0.12) * 5.0) * (1.0 - 0.5 * night);
    float wet = ramp(-0.095, -0.003, coast - z + 0.2 * flow + 0.014 * (wrinkle - 0.5));
    float3 reflection = mix(skyBand, blush, 0.5 + 0.34 * glint) + lamp * 0.31 * glint;
    shore = mix(shore, reflection * 0.92, wet * 0.86);
    water = mix(water, mix(shore, shallows, 0.36), 1.0 - ramp(0.0, 0.05, edge));

    float breakers = 0.0;
    for (int i = 1; i <= 3; i++) {
        float k = float(i);
        float dist = coast - z - 0.037 * k + 0.003 * k * k;
        dist += 0.009 * sin(t * 0.9 + x * 3.3 - k * 2.45) + 0.008 * (wrinkle - 0.5) + 0.003 * w;
        float lace = exp(-abs(dist) * (190.0 + k * 66.0));
        breakers += lace * (0.42 + 0.48 * w) * (1.05 - 0.19 * k);
    }
    water = mix(water, surf, saturate(breakers));
    float2 foamAt = float2(79.0 * x + 0.25 * t, 170.0 * edge + t * 0.5);
    float foam = layers3(foamAt + 1.3 * wrinkle);
    float rim = edge + (foam - 0.5) * 0.006;
    float3 c = mix(shore, water, ramp(-0.0016, 0.002, rim));
    c *= 1.0 - 0.16 * exp(-abs(rim + 0.0026) * 420.0);
    float froth = (1.0 - ramp(0.0, 0.008 + 0.009 * wrinkle, rim)) * ramp(-0.002, 0.001, rim);
    froth += ramp(0.5, 0.78, foam) * ramp(0.0, 0.005, edge) * (1.0 - ramp(0.006, 0.035, edge));
    c = mix(c, surf, saturate(froth * (0.54 + 0.83 * foam)));
    return float4(c, 1.0);
}

// Luften, molnen och havet. Alfa ar hur mycket moln som skymmer stjarnorna.
static float4 weather(constant Values &v, float2 u, float time) {
    float3 d = ray(v, u);
    if (v.mood.z > 0.999) return galaxy(v, u, time);
    float e = max(d.y, 0.0);
    float3 c = glowing(v, e, d.x);
    float cover = 1.0;
    if (d.y > 0.0) {
        float2 q = d.xz / (e + 0.16);
        float2 high = float2(q.x * 0.55 + q.y * 0.30, q.y * 1.55 - q.x * 0.50) + float2(time * 0.0060, time * 0.0025);
        float veil = layers5(high * 1.5 + layers3(high * 2.1 + time * 0.004) * 1.3);
        veil = ramp(0.50, 0.92, veil) * 0.62 * ramp(0.02, 0.22, e);
        float2 low = q * 1.22 + float2(time * 0.020, time * 0.005);
        float body = clouds(low, time);
        float heap = ramp(0.555, 0.80, body) * ramp(0.015, 0.20, e);
        float2 sun = normalize(float2(0.12, 1.0) * mix(1.6, 5.0, v.mood.y) - q + 0.001) * 0.16;
        float side = saturate(0.5 + (body - clouds(low + sun, time)) * 2.6) * (1.0 - 0.35 * ramp(0.62, 0.9, body));
        c = mix(c, mix(v.lit.rgb, c, 0.25), veil);
        c = mix(c, mix(v.shade.rgb, v.lit.rgb, side), heap * 0.94);
        c = mix(c, glowing(v, 0.0, d.x), exp(-e * 13.0) * 0.75);
        cover = 1.0 - (1.0 - heap) * (1.0 - veil * 0.6);
    } else {
        // Havet speglar himlen. Vagorna blir flackare och tatare mot horisonten.
        float z = -d.y, far = 1.0 / (z + 0.012);
        float2 p = d.xz * far * 0.55;
        float near = 1.0 / (1.0 + far * 0.045);
        float small = noise(p * float2(3.1, 9.0) + float2(time * 0.22, time * 0.55)) * 0.6 + noise(p * float2(7.3, 21.0) + float2(-time * 0.30, time * 0.9)) * 0.4;
        float swell = noise(p * float2(0.35, 1.3) + float2(time * 0.05, time * 0.10));
        float w = (small - 0.5) * near + (swell - 0.5) * 0.55;
        float3 mirror = glowing(v, saturate(z * 0.85 + w * 0.26 + 0.012), d.x * 1.15);
        float3 deep = mix(v.shade.rgb, v.zenith.rgb, 0.6) * 0.62;
        c = mix(mirror * 0.86, deep, clamp(0.10 + z * 1.5 - w * 0.75, 0.0, 0.80));
        c += v.horizon.rgb * v.mood.y * ramp(0.12, 0.46, w) * 0.26 * exp(-d.x * d.x * 7.0) * (1.0 - ramp(0.0, 0.42, z));
        c = mix(glowing(v, 0.0, d.x) * 0.93, c, ramp(0.0, 0.018, z));
    }
    if (v.mood.z > 0.001) return mix(float4(c, cover), galaxy(v, u, time), v.mood.z);
    return float4(c, cover);
}

static float4 backgroundAir(Corner in, constant Values &v) {
    float2 size = max(float2(8.0), floor(v.view.xy * 0.42));
    float2 u = float2(in.position.x / size.x, 1.0 - in.position.y / size.y);
    float shore = saturate(v.zenith.w);
    if (shore < 0.001) return weather(v, u, v.view.z);
    float aspect = v.view.x / v.view.y;
    float level = 0.60 - 0.04 * v.middle.w;
    float age = v.shade.w;
    float2 sampleAt = u;
    float glimmer = 0.0;
    if (age > 0.0 && u.y < level && u.y > level - 0.20) {
        float2 delta = (u - float2(v.horizon.w, v.lit.w)) * float2(aspect, 2.65);
        float distanceFromTap = length(delta);
        float behind = 0.146 * age - distanceFromTap;
        float wave = ramp(-0.012, 0.005, behind) * (1.0 - ramp(0.0, 0.095, behind));
        wave *= ramp(0.0, 0.022, level - u.y) * (1.0 - ramp(0.12 + u.x * 0.056, 0.15 + u.x * 0.05, level - u.y));
        wave *= (1.0 - ramp(0.6, 2.4, age)) * ramp(0.0, 0.10, age);
        float phase = behind * 225.0;
        sampleAt += (delta / max(distanceFromTap, 0.008)) * float2(0.009, 0.003) * sin(phase) * wave;
        glimmer = (0.28 * pow(max(0.0, cos(phase)), 4.0) - 0.072) * wave;
    }
    float4 beach = strand(sampleAt, aspect, v.view.z, v.mood.x, v.mood.y, level);
    beach.rgb += float3(0.88, 0.97, 1.0) * glimmer;
    if (shore > 0.999) return beach;
    return mix(weather(v, u, v.view.z), beach, shore);
}

\(cycloneSource)

fragment float4 air(Corner in [[stage_in]], constant Values &v [[buffer(0)]]) {
    float4 base = backgroundAir(in, v);
    if (v.wind.x < 0.002) return base;
    float2 size = max(float2(8.0), floor(v.view.xy * 0.42));
    float2 u = float2(in.position.x / size.x, 1.0 - in.position.y / size.y);
    return cyclone(v, u, base);
}

// Stjarnorna, staden och nedtoningen bakom texten.
fragment float4 town(Corner in [[stage_in]], constant Values &v [[buffer(0)]],
                     texture2d<float> sky [[texture(0)]], texture2d<float> photo [[texture(1)]]) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge);
    constexpr sampler tile(filter::linear, mip_filter::linear, s_address::mirrored_repeat, t_address::clamp_to_edge);
    float2 u = float2(in.position.x / v.view.x, 1.0 - in.position.y / v.view.y);
    float time = v.view.z, night = v.mood.x, dim = v.look.y;
    float4 base = sky.sample(soft, float2(u.x, 1.0 - u.y));
    float3 c = base.rgb;
    float talk = v.middle.w;
    if (talk > 0.01) {
        // Stranden blir mjuk bakom orden i en bots chatt.
        float3 blurred = float3(0.0);
        for (int i = 0; i < 20; i++) {
            float turnBy = float(i) * 2.39996, far = sqrt((float(i) + 0.5) / 20.0) * 0.026 * talk * (1.0 - 0.75 * v.wind.x);
            blurred += sky.sample(soft, float2(u.x + cos(turnBy) * far, 1.0 - u.y + sin(turnBy) * far * v.view.x / v.view.y)).rgb;
        }
        c = blurred / 20.0 * (1.0 - talk * mix(0.40, 0.18, night) * (0.8 + 0.2 * ramp(0.1, 0.7, 1.0 - u.y)));
    }
    float3 d = ray(v, u);
    if (d.y > 0.0 && night > 0.3) {
        float2 g = float2(atan2(d.x, d.z), asin(d.y)) * 46.0, cell = floor(g);
        float pick = hash(cell), big = hash(cell + 11.0);
        float2 o = fract(g) - 0.5 - (float2(hash(cell + 3.0), hash(cell + 7.0)) - 0.5) * 0.7;
        float twinkle = 0.62 + 0.38 * sin(time * (0.8 + pick * 2.4) + pick * 90.0);
        float star = step(0.70, pick) * (1.0 - ramp(0.0, 0.10 + 0.10 * big * big, length(o))) * twinkle * (0.35 + big * big);
        c += float3(0.85, 0.92, 1.0) * star * ramp(0.30, 0.95, night) * (1.0 - base.a);
    }
    // Staden sitter fast vid horisonten och foljer med nar kameran sjunker.
    if (v.look.z > 0.001) {
        float line = 0.5 + tan(v.view.w) / 1.1;
        float2 t = float2((u.x - 0.5) * v.view.x / v.view.y / 0.5622 * 0.985 + 0.5 - v.look.x * 1.6, 1.0 - (0.621 + (1.0 - u.y) - line));
        if (t.y < 1.0) {
            float2 at = float2(t.x, 1.0 - max(t.y, 0.004));
            float blur = dim * 0.55 * (1.0 - ramp(0.26, 0.46, t.y));
            float4 k = photo.sample(tile, at, level(blur * 3.6));
            if (blur > 0.05) {
                float r = blur * 0.010;
                k += photo.sample(tile, at + float2(r, r * 0.5), level(blur * 3.6));
                k += photo.sample(tile, at + float2(-r, r * 0.5), level(blur * 3.6));
                k += photo.sample(tile, at + float2(r * 0.5, -r * 0.5), level(blur * 3.6));
                k += photo.sample(tile, at + float2(-r * 0.5, -r * 0.5), level(blur * 3.6));
                k /= 5.0;
            }
            float3 m = k.rgb * v.town.rgb;
            // Tanda fonster dar fotot har ljusa vaggar, aldrig pa vattnet.
            float2 grid = t * float2(135.0, 270.0), cell = floor(grid);
            float2 o = fract(grid) - 0.5 - (float2(hash(cell + 1.0), hash(cell + 2.0)) - 0.5) * 0.5;
            float2 middle = (cell + 0.5) / float2(135.0, 270.0);
            float4 wall = photo.sample(tile, float2(middle.x, 1.0 - middle.y), level(2.0));
            float r = length(o);
            float on = step(0.60, hash(cell)) * ramp(0.10, 0.30, dot(wall.rgb, float3(0.3, 0.59, 0.11))) * ramp(0.9, 1.0, wall.a)
                * ((1.0 - ramp(0.05, 0.17, r)) + 0.22 * (1.0 - ramp(0.0, 0.5, r)))
                * ramp(v.look.w, v.look.w + 0.02, t.y) * (1.0 - 0.45 * ramp(0.30, 0.37, t.y)) * (0.45 + 0.75 * hash(cell + 9.0));
            m += ramp(0.12, 0.75, night) * on * k.a * float3(1.0, 0.62, 0.27) * (1.05 + 0.08 * sin(time * 1.7 + hash(cell + 5.0) * 50.0)) * (1.0 - blur * 0.35);
            // Langst bort ligger diset over taken.
            float far = ramp(0.30, 0.385, t.y) * (1.0 - ramp(0.39, 0.50, t.y) * 0.75);
            m = mix(m, mix(v.horizon.rgb, v.middle.rgb, 0.25) * k.a, far * 0.30);
            c = mix(c, c * (1.0 - k.a) + m, v.look.z);
        }
    }
    float bright = dot(c, float3(0.3, 0.59, 0.11));
    c = mix(c, c * mix(mix(0.80, 0.60, ramp(0.3, 0.8, bright)), 0.92, night), dim * ramp(0.02, 0.55, 1.0 - u.y));
    if (v.mood.z > 0.001) {
        // Ett fint filmkorn, sa att morkret inte far rander.
        float speck = grain(in.position.xy + fmod(floor(time * 24.0), 512.0) * float2(17.1, 31.7)) - 0.5;
        c = saturate(c + speck * (0.012 + 0.02 * bright) * v.mood.z);
    } else {
        c += (hash(in.position.xy + fract(time)) - 0.5) / 200.0;
    }
    return float4(c, 1.0);
}
"""
