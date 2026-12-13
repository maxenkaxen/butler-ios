/// Skuggorna kompileras när appen startar, så att bygget inte behöver Apples separata Metal-verktyg.
let skySource = """
#include <metal_stdlib>
using namespace metal;

struct Values { float4 view, look, mood, zenith, middle, horizon, lit, shade, town; };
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
    return c + v.mood.y * (float3(1.0, 0.50, 0.22) * 0.34 * exp(-e * 9.0) + float3(1.0, 0.66, 0.36) * 0.20 * exp(-e * 26.0)) * exp(-x * x * 2.2);
}

// u raknas nerifran, som i verkligheten.
static float3 ray(constant Values &v, float2 u) {
    float2 p = float2((u.x - 0.5) * v.view.x / v.view.y, u.y - 0.5) * 1.1;
    float c = cos(v.view.w), s = sin(v.view.w);
    float3 d = normalize(float3(p.x, p.y * c + s, c - p.y * s));
    float cy = cos(v.look.x), sy = sin(v.look.x);
    return float3(d.x * cy + d.z * sy, d.y, d.z * cy - d.x * sy);
}

static float2 rot2(float2 p, float a) { float c = cos(a), s = sin(a); return float2(p.x * c - p.y * s, p.x * s + p.y * c); }

// Enkelt, stilla morker i Kod innan nagot jobb har satt igang.
static float3 codeIdle(float2 p, float2 u, float time) {
    float3 top = float3(0.025, 0.030, 0.046);
    float3 low = float3(0.052, 0.068, 0.112);
    float3 c = mix(low, top, ramp(0.0, 0.88, u.y));
    float mist = layers3(p * 3.2 + float2(time * 0.04, -time * 0.03));
    float breathe = 0.72 + 0.28 * sin(time * 0.7);
    c += float3(0.11, 0.18, 0.36) * exp(-length(p - float2(0.0, -0.22)) * 3.8) * (0.35 + 0.35 * mist) * breathe * 0.28;
    c += float3(0.24, 0.11, 0.06) * exp(-length(p - float2(0.0, -0.34)) * 5.2) * breathe * 0.16;
    return c;
}

// 1. Orange soluppgangsglod: mork himmel och het brinnande sol bakom dimma.
static float3 sceneSolar(float2 p, float t) {
    float2 drift = float2(sin(t * 0.7) * 0.025, cos(t * 0.55) * 0.02);
    float2 q = p + drift;
    float haze = layers3(q * 4.5 + float2(t * 0.35, -t * 0.28));
    float rise = ramp(0.26, -0.32, q.y + (haze - 0.5) * 0.18);
    float3 bg = mix(float3(0.03, 0.025, 0.028), float3(0.86, 0.20, 0.03), pow(max(rise, 0.0), 1.25));
    bg += float3(1.0, 0.44, 0.10) * ramp(0.15, -0.22, q.y) * (0.42 + 0.45 * haze) * exp(-abs(q.x) * 1.4);
    float2 sunPos = float2(sin(t * 0.9) * 0.02, 0.02 + sin(t * 0.8) * 0.025);
    float d = length(q - sunPos);
    float core = 1.0 - ramp(0.055, 0.115, d + (haze - 0.5) * 0.022);
    float rim = exp(-abs(d - 0.088) * 24.0) * ramp(-0.04, 0.06, q.y - sunPos.y + 0.04);
    float3 sun = float3(1.0, 0.91, 0.78) * core * 0.95 + float3(1.0, 0.42, 0.08) * rim * 0.85;
    sun += float3(1.0, 0.52, 0.16) * exp(-d * 6.5) * 0.55;
    return bg + sun * ramp(-0.08, 0.05, q.y - sunPos.y + 0.09);
}

// 2. Svepande orange och isbla horisontbage genom djup rymd.
static float3 sceneArc(float2 p, float t) {
    float sweep = sin(t * 0.85) * 0.05;
    float2 center = float2(0.42 + sweep, -0.42 - sweep * 0.6);
    float radius = 0.64;
    float2 rel = p - center;
    float d = length(rel) - radius;
    float n = layers3(p * 6.0 + float2(-t * 0.55, t * 0.42)) - 0.5;
    float arc = abs(d + n * 0.014);
    float angle = atan2(rel.y, rel.x);
    float crest = exp(-pow(max(abs(angle - (2.32 + sin(t * 1.1) * 0.14)), 0.0), 2.0) * 14.0);
    float lower = ramp(2.15, 2.78, angle);
    float3 glow = float3(0.98, 0.32, 0.06) * exp(-arc * (11.0 - lower * 4.5)) * (0.85 + 0.65 * lower);
    glow += float3(1.0, 0.62, 0.26) * exp(-arc * 24.0) * 0.75;
    glow += float3(0.68, 0.88, 1.0) * exp(-arc * 20.0) * crest * 1.35;
    glow += float3(1.0, 0.98, 0.95) * exp(-arc * 42.0) * crest * 0.95;
    float3 dark = mix(float3(0.02, 0.018, 0.022), float3(0.07, 0.025, 0.014), exp(-max(-d, 0.0) * 6.0) * lower);
    return dark + glow;
}

// 3. Formorkelseklot med orange nederkant, bla ovankant och linsstrale.
static float3 sceneEclipse(float2 p, float t) {
    float2 center = float2(0.0, 0.015 + sin(t * 0.9) * 0.015);
    float2 q = p - center;
    float r = length(q);
    float rad = 0.092;
    float n = layers3(p * 5.0 + float2(t * 0.35, -t * 0.25));
    float3 mist = mix(float3(0.022, 0.026, 0.036), float3(0.18, 0.40, 0.92), ramp(0.18, -0.28, p.y + (n - 0.5) * 0.12));
    mist = mix(mist, float3(0.24, 0.19, 0.15), ramp(-0.22, -0.50, p.y) * 0.55);
    float flare = exp(-abs(q.y + 0.018) * 30.0) * exp(-abs(q.x) * 4.2) * (0.9 + 0.25 * sin(t * 2.2));
    float leftBurst = exp(-length(q - float2(-rad * 0.85, -0.022)) * 12.0);
    float3 outside = mist + float3(0.65, 0.82, 1.0) * flare * 0.9 + float3(1.0, 0.94, 0.86) * leftBurst * 0.85;
    outside += float3(1.0, 0.42, 0.10) * exp(-abs(r - rad) * 28.0) * ramp(0.02, -0.08, q.y) * 1.15;
    outside += float3(0.35, 0.65, 1.0) * exp(-abs(r - rad) * 22.0) * ramp(-0.02, 0.08, q.y) * 0.85;

    float2 spun = rot2(q, sin(t * 0.8) * 0.35);
    float topBlue = ramp(-0.02, rad * 0.95, spun.y + spun.x * 0.45);
    float botFire = ramp(0.01, rad * 0.98, -spun.y);
    float edge = ramp(rad * 0.58, rad, r);
    float3 orb = float3(0.035, 0.038, 0.048);
    orb = mix(orb, float3(0.26, 0.54, 1.0), topBlue * (0.55 + 0.45 * edge));
    orb += float3(1.0, 0.96, 0.90) * pow(max(topBlue * edge, 0.0), 2.0) * 0.65;
    orb += float3(1.0, 0.42, 0.08) * pow(max(botFire * edge, 0.0), 1.4) * 1.25;
    orb += float3(1.0, 0.93, 0.84) * exp(-length(q - float2(-rad * 0.72, -0.018)) * 22.0) * 0.85;

    float inside = 1.0 - ramp(rad - 0.004, rad + 0.005, r);
    return mix(outside, orb, inside);
}

// 4. Kromatisk ljuscirkel med safirbla, smaragd och varm persikoglod.
static float3 sceneHalo(float2 p, float t) {
    float2 q = p - float2(0.0, 0.01);
    float r = length(q);
    float a = atan2(q.y, q.x) + t * 0.95;
    float swirl = layers3(rot2(q * 6.5, t * 0.45)) - 0.5;
    float rad = 0.185 + swirl * 0.016;
    float body = 1.0 - ramp(rad * 0.55, rad * 1.18, r);
    float rim = exp(-abs(r - rad * 0.94) * 26.0);
    float3 colBlue = float3(0.26, 0.50, 0.98);
    float3 colMint = float3(0.44, 0.88, 0.72);
    float3 colPeach = float3(1.0, 0.46, 0.20);
    float wBlue = 0.5 + 0.5 * cos(a - 2.1);
    float wMint = pow(max(0.5 + 0.5 * cos(a - 0.15), 0.0), 2.2);
    float wPeach = pow(max(0.5 + 0.5 * cos(a + 1.05), 0.0), 1.6);
    float3 spectrum = colBlue * (0.45 + 0.75 * wBlue) + colMint * wMint * 0.75 + colPeach * wPeach * 1.15;
    float shade = ramp(-0.18, 0.10, q.x * 0.7 + q.y * 0.7 + 0.06);
    float pinch = exp(-r * 13.0) * (0.85 + 0.25 * sin(t * 2.4));
    float3 c = float3(0.025, 0.032, 0.056) + spectrum * body * (0.38 + 0.62 * shade);
    c += (spectrum * 0.7 + float3(0.55, 0.75, 1.0) * 0.55) * rim * (0.45 + 0.75 * shade);
    c += float3(1.0, 0.95, 0.92) * pinch * 0.95;
    return c;
}

// 5. Snabb diagonal prismavirvel med blatt, vitt, orange och smaragd.
static float3 sceneSwirl(float2 p, float t) {
    float warp = (layers3(p * 4.5 + float2(t * 0.45, -t * 0.55)) - 0.5) * 0.045;
    float curve = sin(p.y * 5.2 + t * 1.55) * 0.105 - p.y * 0.34 + warp;
    float d = p.x - curve;
    float band = exp(-abs(d) * 14.0);
    float wide = exp(-abs(d) * 5.2);
    float leftWing = exp(-abs(d + 0.065) * 7.5);
    float rightEdge = exp(-abs(d - 0.046) * 26.0);
    float mintBand = exp(-abs(d - 0.072) * 16.0) * ramp(0.18, -0.25, p.y);
    float3 c = float3(0.028, 0.034, 0.055);
    c += float3(0.22, 0.46, 0.96) * (leftWing * 0.95 + wide * 0.42);
    c += float3(0.86, 0.95, 1.0) * band * 1.05;
    c += float3(1.0, 0.38, 0.08) * rightEdge * 1.25;
    c += float3(0.24, 0.76, 0.54) * mintBand * 0.85;
    return c;
}

// 6. Bla manhorisont med lysande mane och skimrande ljusreflektion.
static float3 sceneMoon(float2 p, float t) {
    float curve = -0.02 - p.x * 0.30 - p.x * p.x * 1.35 + sin(t * 0.8) * 0.015;
    float dy = p.y - curve;
    float n = layers3(p * 5.5 + float2(t * 0.32, -t * 0.45));
    float3 space = float3(0.020, 0.032, 0.062);
    float below = ramp(0.02, -0.22, dy);
    float rightSpread = ramp(-0.22, 0.16, p.x - p.y * 0.35);
    float3 surface = mix(float3(0.025, 0.045, 0.10), float3(0.16, 0.44, 0.98), below * (0.35 + 0.75 * rightSpread));
    float horizon = exp(-abs(dy) * 26.0);
    float atmo = exp(-max(dy, 0.0) * 14.0);
    float3 c = mix(space, surface, ramp(0.015, -0.02, dy));
    c += float3(0.32, 0.66, 1.0) * atmo * (0.45 + 0.35 * n);
    c += float3(0.78, 0.90, 1.0) * horizon * (0.85 + 0.35 * rightSpread);

    float2 moonPos = float2(sin(t * 0.7) * 0.018, 0.055);
    float2 mq = p - moonPos;
    float mr = length(mq);
    float mRad = 0.044;
    float moonMask = 1.0 - ramp(mRad - 0.003, mRad + 0.004, mr);
    float bite = ramp(-0.018, 0.028, mq.x * 0.75 - mq.y * 0.65 + 0.012);
    float3 moonCol = mix(float3(0.14, 0.34, 0.76), float3(1.0, 0.96, 0.92), bite);
    c = mix(c, moonCol, moonMask);
    c += float3(0.45, 0.74, 1.0) * exp(-mr * 14.0) * 0.55;

    float reflX = abs((p.x - moonPos.x) + dy * 0.24);
    float refl = exp(-reflX * 22.0) * exp(-max(-dy, 0.0) * 5.2) * ramp(0.01, -0.03, dy);
    c += float3(0.88, 0.94, 1.0) * refl * (0.85 + 0.25 * n);
    return c;
}

static float3 pickScene(int idx, float2 p, float t) {
    switch (idx) {
        case 0: return sceneSolar(p, t);
        case 1: return sceneArc(p, t);
        case 2: return sceneEclipse(p, t);
        case 3: return sceneHalo(p, t);
        case 4: return sceneSwirl(p, t);
        case 5: return sceneMoon(p, t);
        default: return sceneSolar(p, t);
    }
}

// Cinematisk supernova i Kod-laget: lugn mork vila, sedan snabba morfade ljusscener nar jobbet kors.
static float4 supernova(constant Values &v, float2 u, float time) {
    float aspect = v.view.x / max(v.view.y, 1.0);
    float2 p = float2((u.x - 0.5) * aspect - v.look.x * 0.16, u.y - 0.5);
    float e = saturate(v.mood.w);
    float3 calm = codeIdle(p, u, time);
    if (e < 0.002) return float4(calm, 0.55);

    float phase = time * 0.52;
    float whole = floor(phase);
    float f = fract(phase);
    int i0 = int(fmod(whole, 6.0));
    if (i0 < 0) i0 += 6;
    int i1 = (i0 + 1) % 6;

    float blend = ramp(0.40, 0.98, f);
    float pulse = sin(blend * 3.14159265);
    float2 drift = float2(sin(time * 1.15), cos(time * 0.92)) * 0.014;
    float2 p0 = rot2(p, blend * 0.34) * (1.0 - blend * 0.18) + drift;
    float2 p1 = rot2(p, -(1.0 - blend) * 0.34) * (1.0 + (1.0 - blend) * 0.18) - drift;
    float3 c = mix(pickScene(i0, p0, time), pickScene(i1, p1, time), blend);

    // Energipuls och chockvag mitt i varje snabba scenbyte.
    float dist = length(p);
    float ring = exp(-abs(dist - blend * 0.44) * 18.0) * pulse;
    float flash = exp(-dist * 5.2) * pulse * pulse;
    c += float3(1.0, 0.62, 0.30) * ring * 0.32 + float3(0.84, 0.92, 1.0) * flash * 0.38;

    // Explosiv tandning nar kodjobbet drar igang fran vila.
    float ignite = e * (1.0 - e) * 4.0;
    float wave = exp(-abs(dist - e * 0.52) * 15.0) * ignite;
    c += float3(1.0, 0.56, 0.24) * wave * 0.62 + float3(0.88, 0.94, 1.0) * exp(-dist * 6.0) * ignite * 0.42;

    float reveal = ramp(0.0, 1.0, e * 1.35 - dist * 0.55);
    c = mix(calm, c, reveal);
    c = c / (1.0 + c * 0.28);
    return float4(c, mix(0.55, 0.90, reveal));
}

// Luften, molnen och havet. Alfa ar hur mycket moln som skymmer stjarnorna.
fragment float4 air(Corner in [[stage_in]], constant Values &v [[buffer(0)]]) {
    float2 size = floor(v.view.xy * 0.42);
    float2 u = float2(in.position.x / size.x, 1.0 - in.position.y / size.y);
    float time = v.view.z;
    float3 d = ray(v, u);
    if (v.mood.z > 0.999) return supernova(v, u, time);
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
    if (v.mood.z > 0.001) return mix(float4(c, cover), supernova(v, u, time), v.mood.z);
    return float4(c, cover);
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
        // Mjuk lasbarhetsdampning pa de allra ljusaste supernovakarnorna och skarpt 35mm-filmkorn i 24fps.
        c *= 1.0 - 0.22 * v.mood.z * saturate(v.mood.w) * ramp(0.45, 0.95, bright);
        float frame = floor(time * 24.0);
        float g1 = hash(in.position.xy + float2(frame * 17.13, frame * 31.71)) - 0.5;
        float g2 = hash(floor(in.position.xy * 0.5) + float2(frame * 9.37, frame * 53.19)) - 0.5;
        float grain = g1 * 0.68 + g2 * 0.32;
        float weight = 0.55 + 0.55 * (1.0 - abs(saturate(bright) * 2.0 - 1.0));
        float strength = mix(0.075, 0.155, saturate(v.mood.w));
        c = saturate(c + grain * strength * weight * v.mood.z);
    } else {
        c += (hash(in.position.xy + fract(time)) - 0.5) / 200.0;
    }
    return float4(c, 1.0);
}
"""
