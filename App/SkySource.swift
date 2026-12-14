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

struct Form {
    float2 center;
    float radius;
    float ribbon;
    float eclipse;
    float core;
    float flare;
    float moon;
    float mistAmt;
    float crestAng;
    float crestPow;
    float haloSpec;
    float3 mistCol;
    float3 mainCol;
    float3 warmCol;
    float3 accentCol;
};

static Form formOf(int i) {
    Form s;
    if (i == 0) {
        // 1. Orange soluppgangsglod
        s.center = float2(0.0, 0.02); s.radius = 0.090;
        s.ribbon = 0.0; s.eclipse = 0.0; s.core = 1.0; s.flare = 0.0; s.moon = 0.0;
        s.mistAmt = 1.0; s.crestAng = 1.57; s.crestPow = 0.0; s.haloSpec = 0.0;
        s.mistCol = float3(0.90, 0.22, 0.03);
        s.mainCol = float3(1.0, 0.44, 0.09);
        s.warmCol = float3(1.0, 0.91, 0.76);
        s.accentCol = float3(1.0, 0.56, 0.18);
    } else if (i == 1) {
        // 2. Svepande orange och isbla horisontbage
        s.center = float2(0.43, -0.43); s.radius = 0.65;
        s.ribbon = 0.0; s.eclipse = 0.72; s.core = 0.0; s.flare = 0.0; s.moon = 0.0;
        s.mistAmt = 0.14; s.crestAng = 2.34; s.crestPow = 1.0; s.haloSpec = 0.0;
        s.mistCol = float3(0.20, 0.06, 0.02);
        s.mainCol = float3(0.98, 0.32, 0.06);
        s.warmCol = float3(1.0, 0.64, 0.28);
        s.accentCol = float3(0.68, 0.89, 1.0);
    } else if (i == 2) {
        // 3. Formorkelseklot med linsstrale
        s.center = float2(0.0, 0.015); s.radius = 0.092;
        s.ribbon = 0.0; s.eclipse = 1.0; s.core = 0.0; s.flare = 1.0; s.moon = 0.0;
        s.mistAmt = 0.88; s.crestAng = 1.35; s.crestPow = 0.0; s.haloSpec = 0.35;
        s.mistCol = float3(0.16, 0.38, 0.92);
        s.mainCol = float3(0.28, 0.56, 1.0);
        s.warmCol = float3(1.0, 0.42, 0.08);
        s.accentCol = float3(0.84, 0.92, 1.0);
    } else if (i == 3) {
        // 4. Kromatisk ljuscirkel / halo
        s.center = float2(0.0, 0.01); s.radius = 0.188;
        s.ribbon = 0.0; s.eclipse = 0.10; s.core = 0.88; s.flare = 0.0; s.moon = 0.0;
        s.mistAmt = 0.18; s.crestAng = 0.8; s.crestPow = 0.0; s.haloSpec = 1.0;
        s.mistCol = float3(0.07, 0.12, 0.28);
        s.mainCol = float3(0.26, 0.50, 0.98);
        s.warmCol = float3(1.0, 0.46, 0.20);
        s.accentCol = float3(0.42, 0.88, 0.72);
    } else if (i == 4) {
        // 5. Diagonal prismavirvel
        s.center = float2(0.0, 0.0); s.radius = 0.14;
        s.ribbon = 1.0; s.eclipse = 0.0; s.core = 0.80; s.flare = 0.0; s.moon = 0.0;
        s.mistAmt = 0.10; s.crestAng = 0.0; s.crestPow = 0.0; s.haloSpec = 0.65;
        s.mistCol = float3(0.04, 0.07, 0.16);
        s.mainCol = float3(0.22, 0.48, 0.98);
        s.warmCol = float3(1.0, 0.38, 0.08);
        s.accentCol = float3(0.24, 0.78, 0.56);
    } else {
        // 6. Bla manhorisont med reflektion
        s.center = float2(0.10, -0.78); s.radius = 0.76;
        s.ribbon = 0.0; s.eclipse = 0.20; s.core = 0.0; s.flare = 0.0; s.moon = 1.0;
        s.mistAmt = 0.94; s.crestAng = 1.52; s.crestPow = 0.35; s.haloSpec = 0.0;
        s.mistCol = float3(0.14, 0.42, 0.98);
        s.mainCol = float3(0.32, 0.68, 1.0);
        s.warmCol = float3(0.84, 0.93, 1.0);
        s.accentCol = float3(0.68, 0.88, 1.0);
    }
    return s;
}

static Form mixForm(Form a, Form b, float t) {
    Form s;
    s.center = mix(a.center, b.center, t);
    s.radius = mix(a.radius, b.radius, t);
    s.ribbon = mix(a.ribbon, b.ribbon, t);
    s.eclipse = mix(a.eclipse, b.eclipse, t);
    s.core = mix(a.core, b.core, t);
    s.flare = mix(a.flare, b.flare, t);
    s.moon = mix(a.moon, b.moon, t);
    s.mistAmt = mix(a.mistAmt, b.mistAmt, t);
    s.crestAng = mix(a.crestAng, b.crestAng, t);
    s.crestPow = mix(a.crestPow, b.crestPow, t);
    s.haloSpec = mix(a.haloSpec, b.haloSpec, t);
    s.mistCol = mix(a.mistCol, b.mistCol, t);
    s.mainCol = mix(a.mainCol, b.mainCol, t);
    s.warmCol = mix(a.warmCol, b.warmCol, t);
    s.accentCol = mix(a.accentCol, b.accentCol, t);
    return s;
}

// Renderar EN enda levande kosmisk entitet vars geometri och fargfalt forvandlas mellan de 6 formerna.
static float3 renderEntity(float2 p, float t, Form s, float surge) {
    float2 liveCenter = s.center + float2(sin(t * 0.95), cos(t * 0.8)) * (0.014 + surge * 0.012);
    float2 rel = p - liveCenter;
    float distC = length(rel);
    float ang = atan2(rel.y, rel.x);

    float plasma = layers3(rot2(p * 4.8, surge * 0.45) + float2(t * 0.48, -t * 0.42)) - 0.5;
    float warpAmt = 0.014 + surge * 0.028;

    float orbSdf = distC - s.radius;
    float swirlCurve = sin(p.y * 5.2 + t * 1.6) * 0.105 - p.y * 0.34 + plasma * 0.05;
    float ribbonSdf = p.x - swirlCurve;

    float signedD = mix(orbSdf, ribbonSdf, s.ribbon);
    float shell = abs(signedD + plasma * warpAmt);

    float mistLine = mix(0.22, -0.02, s.moon);
    float mistGrad = ramp(mistLine, -0.34, p.y + plasma * 0.14);
    float rightBias = mix(1.0, 0.35 + 0.75 * ramp(-0.22, 0.18, p.x - p.y * 0.35), s.moon);
    float3 bg = float3(0.022, 0.026, 0.038);
    bg = mix(bg, s.mistCol, pow(max(mistGrad, 0.0), 1.15) * s.mistAmt * rightBias);
    bg += float3(0.22, 0.17, 0.13) * ramp(-0.22, -0.50, p.y) * s.flare * 0.45;

    float aRot = ang + t * 0.95;
    float wMain = 0.5 + 0.5 * cos(aRot - 2.0);
    float wAccent = pow(max(0.5 + 0.5 * cos(aRot - 0.15), 0.0), 2.1);
    float wWarm = pow(max(0.5 + 0.5 * cos(aRot + 1.05), 0.0), 1.5);
    float3 specCol = s.mainCol * (0.45 + 0.75 * wMain) + s.accentCol * wAccent * 0.8 + s.warmCol * wWarm * 1.15;

    float sep = 0.009 + surge * 0.018 + s.ribbon * 0.036;
    float rimR = exp(-abs(signedD - sep + plasma * warpAmt) * mix(16.0, 26.0, s.ribbon));
    float rimG = exp(-shell * mix(18.0, 14.0, s.ribbon));
    float rimB = exp(-abs(signedD + sep + plasma * warpAmt) * mix(13.0, 8.0, s.ribbon));

    float angDiff = abs(ang - (s.crestAng + sin(t * 1.1) * 0.12));
    float crest = exp(-angDiff * angDiff * 14.0) * s.crestPow;
    float lowerFlare = ramp(2.10, 2.80, ang) * s.crestPow;

    float3 rimLight = s.mainCol * rimB * (0.85 + 0.55 * lowerFlare);
    rimLight += mix(s.mainCol, float3(0.90, 0.96, 1.0), 0.55 + 0.35 * s.ribbon) * rimG * (0.85 + 0.35 * s.ribbon);
    rimLight += s.warmCol * rimR * (0.95 + 0.35 * s.ribbon);
    rimLight += s.accentCol * exp(-abs(signedD - sep * 1.55) * 16.0) * (s.ribbon * ramp(0.18, -0.25, p.y) * 0.95 + s.haloSpec * 0.35);
    rimLight += s.accentCol * exp(-shell * 20.0) * crest * 1.45 + float3(1.0, 0.98, 0.95) * exp(-shell * 40.0) * crest * 0.95;

    float inside = (1.0 - ramp(-0.005, 0.012, orbSdf)) * (1.0 - s.ribbon);
    float innerEdge = ramp(s.radius * 0.52, s.radius, distC);
    float2 spun = rot2(rel, sin(t * 0.8) * 0.35);
    float topLight = ramp(-0.02, max(s.radius * 0.95, 0.05), spun.y + spun.x * 0.42);
    float botLight = ramp(0.01, max(s.radius * 0.98, 0.05), -spun.y);

    float3 darkBody = float3(0.030, 0.034, 0.044);
    darkBody = mix(darkBody, s.mainCol, topLight * (0.45 + 0.55 * innerEdge) * (0.35 + 0.65 * s.flare));
    darkBody += s.warmCol * pow(max(botLight * innerEdge, 0.0), 1.4) * (0.4 + 0.95 * s.flare);
    darkBody += float3(1.0, 0.95, 0.88) * exp(-length(rel - float2(-s.radius * 0.72, -0.018)) * 22.0) * s.flare * 0.85;

    float haloShade = ramp(-0.18, 0.12, rel.x * 0.7 + rel.y * 0.7 + 0.06);
    float3 litBody = mix(s.warmCol, specCol, s.haloSpec) * (0.55 + 0.55 * haloShade);
    litBody += float3(1.0, 0.94, 0.88) * exp(-distC * mix(11.0, 14.0, s.haloSpec)) * s.core;

    float3 bodyCol = mix(litBody, darkBody, s.eclipse);

    float3 c = bg;
    float bodyMask = inside * (1.0 - s.moon * 0.65);
    c = mix(c, bodyCol, bodyMask * (1.0 - s.crestPow * 0.35));
    c += rimLight * (1.0 - inside * s.eclipse * 0.45);
    c += s.mainCol * exp(-max(orbSdf, 0.0) * 12.0) * (1.0 - s.ribbon) * (0.32 + 0.35 * s.moon);

    if (s.flare > 0.01) {
        float streak = exp(-abs(rel.y + 0.018) * 30.0) * exp(-abs(rel.x) * 4.2) * (0.9 + 0.25 * sin(t * 2.4));
        float burst = exp(-length(rel - float2(-s.radius * 0.85, -0.022)) * 12.0);
        c += (float3(0.66, 0.84, 1.0) * streak * 0.95 + float3(1.0, 0.94, 0.86) * burst * 0.85) * s.flare;
    }

    if (s.moon > 0.01) {
        float2 moonPos = float2(sin(t * 0.75) * 0.018, 0.055);
        float2 mq = p - moonPos;
        float mr = length(mq);
        float mRad = 0.044 * (0.4 + 0.6 * s.moon);
        float mMask = (1.0 - ramp(mRad - 0.003, mRad + 0.004, mr)) * s.moon;
        float bite = ramp(-0.018, 0.028, mq.x * 0.75 - mq.y * 0.65 + 0.012);
        float3 moonCol = mix(float3(0.14, 0.34, 0.76), float3(1.0, 0.96, 0.92), bite);
        c = mix(c, moonCol, mMask);
        c += float3(0.45, 0.74, 1.0) * exp(-mr * 14.0) * 0.55 * s.moon;

        float dy = p.y - (-0.02 - p.x * 0.28 - p.x * p.x * 1.2);
        float reflX = abs((p.x - moonPos.x) + dy * 0.24);
        float refl = exp(-reflX * 22.0) * exp(-max(-dy, 0.0) * 5.2) * ramp(0.01, -0.03, dy);
        c += float3(0.88, 0.94, 1.0) * refl * (0.85 + 0.25 * plasma) * s.moon;
    }

    float dist = length(p);
    c += mix(s.warmCol, s.accentCol, 0.5) * exp(-dist * 4.8) * surge * surge * 0.26;
    return c;
}

// Cinematisk supernova i Kod-laget: lugn mork vila, sedan en enda levande entitet som snabbt skiftar form.
static float4 supernova(constant Values &v, float2 u, float time) {
    float aspect = v.view.x / max(v.view.y, 1.0);
    float2 p = float2((u.x - 0.5) * aspect - v.look.x * 0.16, u.y - 0.5);
    float e = saturate(v.mood.w);
    float3 calm = codeIdle(p, u, time);
    if (e < 0.002) return float4(calm, 0.55);

    float phase = time * 0.56;
    float whole = floor(phase);
    float f = fract(phase);
    int i0 = int(fmod(whole, 6.0));
    if (i0 < 0) i0 += 6;
    int i1 = (i0 + 1) % 6;

    float blend = ramp(0.28, 0.96, f);
    float surge = sin(blend * 3.14159265);
    Form active = mixForm(formOf(i0), formOf(i1), blend);
    float2 wp = rot2(p, surge * 0.14) * (1.0 - surge * 0.07);
    float3 c = renderEntity(wp, time, active, surge);

    // Explosiv tandning nar kodjobbet drar igang fran vila.
    float dist = length(p);
    float ignite = e * (1.0 - e) * 4.0;
    float wave = exp(-abs(dist - e * 0.52) * 15.0) * ignite;
    c += float3(1.0, 0.56, 0.24) * wave * 0.62 + float3(0.88, 0.94, 1.0) * exp(-dist * 6.0) * ignite * 0.42;

    float reveal = ramp(0.0, 1.0, e * 1.35 - dist * 0.55);
    c = mix(calm, c, reveal);
    c = c / (1.0 + c * 0.28);
    return float4(c, mix(0.55, 0.90, reveal));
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

fragment float4 air(Corner in [[stage_in]], constant Values &v [[buffer(0)]]) {
    float2 size = max(float2(8.0), floor(v.view.xy * 0.42));
    float2 u = float2(in.position.x / size.x, 1.0 - in.position.y / size.y);
    float shore = saturate(v.zenith.w);
    if (shore < 0.001) return weather(v, u, v.view.z);
    float4 beach = strand(u, v.view.x / v.view.y, v.view.z, v.mood.x, v.mood.y, 0.60 - 0.04 * v.middle.w);
    if (shore > 0.999) return beach;
    return mix(weather(v, u, v.view.z), beach, shore);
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
            float turnBy = float(i) * 2.39996, far = sqrt((float(i) + 0.5) / 20.0) * 0.026 * talk;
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
