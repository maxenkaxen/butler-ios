/// Bottarna som moln på sanden. Samma skugga som den godkända skissen, omskriven från GLSL.
/// Kompileras när appen startar, precis som himlen.
let figureSource = """
#include <metal_stdlib>
using namespace metal;

// light: natt, kvall, tid, punkter per pixel. size: bredd och hojd i punkter.
struct Stage { float4 size, light; };
// C kropp (radie xyz, mjukhet). D (kroppens y, fotens y, ogonstorlek, sort: 1 fyr, 2 hund). P ogon (x, y, halva avstandet, lutning).
// B (x, y vid foten, halv storlek, synlighet). E (glad, oppna, blick x, blick y). A (hopp, ihoptryckt, lutning, blinkar med ett oga).
// S (skuggans styrka, eget nummer, foremal 1..8, foremalsstyrka 0..1). L sju kulor (x, y, z, radie).
struct Figure { float4 C, D, P, B, E, A, S, L[7]; };
struct Spot { float4 position [[position]]; float2 q; uint which [[flat]]; };

static float2 spun(float2 p, float a) { float c = cos(a), n = sin(a); return float2(c * p.x + n * p.y, c * p.y - n * p.x); }
static float hash3(float3 p) { p = fract(p * 0.3183 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
static float noise3(float3 x) {
    float3 i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash3(i), hash3(i + float3(1, 0, 0)), f.x), mix(hash3(i + float3(0, 1, 0)), hash3(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(hash3(i + float3(0, 0, 1)), hash3(i + float3(1, 0, 1)), f.x), mix(hash3(i + float3(0, 1, 1)), hash3(i + float3(1, 1, 1)), f.x), f.y), f.z);
}
static float joined(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float rbox(float2 p, float2 b, float r) { float2 q = abs(p) - b + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
static float seg(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
    return length(pa - ba * h);
}
static float body(float3 p, constant Figure &f) {
    float3 r = f.C.xyz, q = p - float3(0, f.D.x, 0);
    float a = length(q / r), b = length(q / (r * r));
    float d = a * (a - 1.0) / max(b, 0.001);
    for (int j = 0; j < 7; j++) if (f.L[j].w > 0.0) d = joined(d, length(p - f.L[j].xyz) - f.L[j].w, f.C.w);
    return d;
}
// Fran bildens rymd till figurens egen: ihoptryckt mot sanden, lutad och vriden dit den tittar.
static float3 turned(float3 p, constant Figure &f) {
    float squash = f.A.y;
    p.y = (p.y + f.D.y) / (1.0 - squash) - f.D.y;
    p.xz *= 1.0 + squash * 0.5;
    p.xy = spun(p.xy + float2(0, f.D.y), f.A.z) - float2(0, f.D.y);
    p.xz = spun(p.xz, -f.E.z);
    p.yz = spun(p.yz, -f.E.w);
    return p;
}
static float arc(float2 p, float ra, float an, float rb) {
    p.x = abs(p.x);
    float2 sc = float2(sin(an), cos(an));
    return (sc.y * p.x > sc.x * p.y ? length(p - sc * ra) : abs(length(p) - ra)) - rb;
}
static float oval(float2 p, float2 r) { float a = length(p / r), b = length(p / (r * r)); return a * (a - 1.0) / max(b, 0.001); }
static float eyes(float2 p, constant Figure &f) {
    float4 q = f.P;
    float S = f.D.z, side = p.x < q.x ? -1.0 : 1.0;
    float2 e = (p - float2(q.x + side * q.z, q.y + side * q.w)) / S;
    // Höj blicken lite över pärmen eller skärmen. Små ansikten sitter lägre på kroppen.
    int prop = int(round(f.S.z));
    float reading = (prop == 1 || prop == 3) ? f.S.w : 0.0;
    e.y -= clamp(0.11 - q.y * 0.87, 0.096, 0.29) * reading;
    float k = q.w * 1.6;
    e = float2(e.x + k * e.y, e.y - k * e.x);
    e = spun(e, 0.30 * f.E.z);
    float o = max(f.E.y, 0.08) * (1.0 - 0.18 * reading);
    float2 hb = float2(0.098 + 0.035 * (1.0 - min(o, 1.0)), max(0.265 * o, 0.032));
    float rd = min(hb.x, hb.y);
    float2 bq = abs(e) - hb + rd;
    float open = length(max(bq, 0.0)) + min(max(bq.x, bq.y), 0.0) - rd;
    float h = side < 0.0 ? mix(f.E.x, 1.0, f.A.w) : f.E.x;
    bool shut = h < 0.0;
    float2 g = shut ? float2(e.x, -e.y) : e;
    float curve = arc(g - float2(0, -0.125 + (shut ? 0.03 : 0.0)), 0.19, 1.1, shut ? 0.05 : 0.077);
    return mix(open, curve, smoothstep(0.25, 0.75, abs(h))) * S;
}

\(beachObjectsSource)

static Spot placed(float2 q, constant Stage &stage, constant Figure &f, uint which) {
    float2 at = float2(f.B.x + q.x * f.B.z, f.B.y - q.y * f.B.z);
    Spot out;
    out.position = float4(at.x / stage.size.x * 2.0 - 1.0, 1.0 - at.y / stage.size.y * 2.0, 0.0, 1.0);
    out.q = q;
    out.which = which;
    return out;
}
// q raknas fran foten, i halva figurhojder, med y uppat.
vertex Spot shadowCorner(uint i [[vertex_id]], uint n [[instance_id]], constant Stage &stage [[buffer(0)]], constant Figure *all [[buffer(1)]]) {
    float2 c = float2(i & 1, i >> 1);
    return placed(float2(mix(-2.3, 1.9, c.x), mix(-1.5, 1.1, c.y)), stage, all[n], n);
}
vertex Spot cloudCorner(uint i [[vertex_id]], uint n [[instance_id]], constant Stage &stage [[buffer(0)]], constant Figure *all [[buffer(1)]]) {
    float2 c = float2(i & 1, i >> 1);
    float lift = all[n].D.y + all[n].A.x;
    float reach = max(all[n].D.w == 1.0 ? 2.1 : 1.5, 1.85);
    return placed(float2(mix(-1.68, 1.68, c.x), lift + mix(-1.5, reach, c.y)), stage, all[n], n);
}

// En kontaktskugga under molnet och en lang, mjuk skugga bort fran solen.
fragment float4 shadow(Spot in [[stage_in]], constant Stage &stage [[buffer(0)]], constant Figure *all [[buffer(1)]]) {
    constant Figure &f = all[in.which];
    float night = stage.light.x, lift = f.A.x;
    float2 q = float2(in.q.x, 0.17 - in.q.y);
    float wide = f.C.x * 0.82;
    float2 near = q / float2(wide, 0.17);
    float contact = exp(-dot(near, near) * 1.5) * (1.0 - 0.6 * min(1.0, lift * 2.0));
    float2 k = q - float2(-0.42, 0.34);
    k.x += k.y * 0.75;
    k /= float2(wide * 0.82, 0.46);
    float cast = exp(-dot(k, k) * 1.4) * smoothstep(-0.5, -0.2, q.y);
    float2 rim = smoothstep(float2(0.0), float2(0.25), float2(min(in.q.x + 2.3, 1.9 - in.q.x), min(in.q.y + 1.5, 1.1 - in.q.y)));
    float a = f.B.w * f.S.x * clamp(0.78 * contact + 0.46 * cast * (1.0 - night * 0.45), 0.0, 1.0) * rim.x * rim.y;
    float3 tone = mix(float3(0.10, 0.02, 0.0), float3(0.0, 0.01, 0.06), night);
    float thick = mix(0.66, 0.78, night);
    int prop = int(round(f.S.z));
    float propA = f.S.w;
    if (propA > 0.005) {
        float castProp = objectShadow(prop, in.q, stage.light.z + f.S.y * 11.0);
        a = max(a, propA * f.B.w * f.S.x * castProp * rim.x * rim.y);
    }
    return float4(tone * a * (1.0 - thick) * 2.0, a * thick);
}

fragment float4 cloud(Spot in [[stage_in]], constant Stage &stage [[buffer(0)]], constant Figure *all [[buffer(1)]]) {
    constant Figure &f = all[in.which];
    float night = stage.light.x, dusk = stage.light.y, time = stage.light.z, fine = max(stage.light.w / f.B.z, 0.010);
    float2 q = in.q - float2(0, f.D.y + f.A.x);
    float3 sky = mix(mix(float3(0.80, 0.89, 1.0), float3(0.40, 0.48, 0.76), night), float3(0.86, 0.72, 0.82), dusk * 0.6);
    float3 sand = mix(float3(1.0, 0.83, 0.64), float3(0.30, 0.30, 0.43), night);
    float3 sun = mix(mix(float3(1.0, 0.86, 0.62), float3(1.0, 0.58, 0.34), dusk), float3(0.66, 0.82, 1.0), night);
    float3 key = normalize(float3(-0.42, 0.8, 0.62)), behind = normalize(float3(0.5, 0.38, -0.6));
    bool lamp = f.D.w == 1.0, dog = f.D.w == 2.0;
    int prop = int(round(f.S.z));
    float propA = f.S.w;
    float al = 0.0, frontZ = -1.5;
    float3 acc = float3(0.0);
    float ground = -f.D.y + 0.10;
    if (abs(q.x) < 1.5 && abs(q.y) < 1.5) for (int j = 0; j < 19; j++) {
        float3 p = turned(float3(q, 1.04 - float(j) * 0.108), f);
        float d = body(p, f);
        if (d > 0.26) continue;
        // Undersidan ar platt, som ett moln som lagt sig.
        float floorAt = ground - p.y;
        d = max(d, floorAt) + max(0.10 - abs(d - floorAt), 0.0) * 0.35;
        float3 w = p * 2.5 + float3(time * 0.05 + f.S.y * 9.0, time * 0.02, 0.0);
        float n = (noise3(w) - 0.5) * 0.07 + (noise3(w * 2.3) - 0.5) * 0.10 + (noise3(w * 5.1) - 0.5) * 0.075 + (noise3(w * 10.7) - 0.5) * 0.04;
        // Smoothstep med omvanda granser ar odefinierad i Metal, darfor 1 minus.
        float dense = 1.0 - smoothstep(-0.075, 0.030, d + n);
        if (dense <= 0.0) continue;
        if (dense > 0.29 && frontZ < -1.2) frontZ = 1.04 - float(j) * 0.108;
        float lit = smoothstep(-0.11, 0.17, body(p + key * 0.2, f) + n * 0.7) * 0.8 + 0.2 * smoothstep(-0.02, 0.10, body(p + float3(0, 0.02, 0.12), f) + n * 0.5);
        float through = smoothstep(-0.2, 0.3, body(p + behind * 0.34, f) + n), up = smoothstep(-0.95, 0.55, p.y);
        float3 dark = mix(mix(sky * 0.66, mix(float3(0.66, 0.63, 0.71), float3(0.42, 0.43, 0.58), night), 0.7), sand * 0.86, 0.42 * (1.0 - up));
        float3 bright = mix(mix(float3(1.10, 1.085, 1.06), float3(0.86, 0.88, 0.98), night), float3(1.08, 0.95, 0.88), dusk * 0.55);
        float3 c = mix(dark, bright, (0.16 + 0.84 * lit) * mix(0.62, 1.0, up)) + sun * through * mix(0.26, 0.16, night);
        if (lamp) {
            float g = smoothstep(0.42, 0.62, p.y);
            c = mix(c, mix(float3(1.0, 0.66, 0.30), float3(1.0, 0.93, 0.74), dense), g * night * 0.95);
            c += float3(1.0, 0.58, 0.25) * night * 0.30 * exp(-max(0.0, 0.56 - p.y) * 3.8) * (1.0 - g);
        }
        float a = dense * 0.60;
        acc += (1.0 - al) * a * c;
        al += (1.0 - al) * a;
        if (al > 0.985) break;
    }
    // Ogonen ligger pa en kula strax utanfor molnet, sa att de foljer med nar det vrider sig.
    float3 face = turned(float3(q, sqrt(max(0.04, 1.0 - dot(q, q) / 1.12))), f);
    float eye = eyes(face.xy, f);
    float mask = 1.0 - smoothstep(-fine, fine, eye);
    if (prop == 7) mask *= 1.0 - propA;
    if (dog) mask = max(mask, 1.0 - smoothstep(-0.018, 0.018, oval(face.xy - float2(0, -0.30), float2(0.105, 0.07))));
    float3 ink = mix(float3(0.085, 0.085, 0.115), float3(0.045, 0.048, 0.07), 1.0 - smoothstep(-0.06, 0.0, eye));
    float frontFace = smoothstep(-0.02, 0.18, face.z);
    mask *= frontFace;
    acc = mix(acc, ink * al, mask * 0.97);
    float shown = min(1.0, al * 1.03) * f.B.w;
    float3 c = saturate(acc / max(al, 0.001)) * shown;

    if (lamp && night > 0.05) {
        // Skenet runt lampan lagger sig ovanpa utan att tacka.
        float2 g = q - float2(0.02, 0.80);
        float edge = smoothstep(0.0, 0.3, 1.68 - abs(q.x)) * smoothstep(0.0, 0.3, 2.1 - q.y);
        c += float3(1.0, 0.62, 0.28) * night * 0.26 * exp(-dot(g, g) * 3.2) * f.B.w * edge;
    }

    if (propA > 0.005 && prop > 0) {
        float clockTime = time + f.S.y * 11.0;
        float3 eyeAt = worldAt(float3(f.P.x + f.P.z, f.P.y + f.P.w, 0.93), f);
        // Bollen och stativet står kvar på marken medan molnet hoppar.
        float floorY = ground - f.A.x;
        Toy t = {q, fine, night, dusk, sun, sky, sand};
        Surface hit = objectAt(t, f, prop, clockTime, floorY, eyeAt);
        // Mörkare där föremål möter molnet. Skärmen spiller ett mjukt ljus uppåt.
        float3 light = float3(0.0);
        float shadowing = 0.0;
        if (prop == 1 || prop == 3) {
            float2 v = (q - float2(-0.04, floorY + 0.39)) / float2(0.61, 0.39);
            shadowing = 0.35 * exp(-dot(v, v));
            if (prop == 3) light = float3(0.20, 0.54, 1.0) * (0.11 + 0.24 * night)
                * pointLight((q - float2(-0.19, floorY + 0.70)) * float2(0.78, 1.12), 2.4) * (1.0 - mask);
        } else if (prop == 5) {
            float2 cup = cupPosition(clockTime, floorY, eyeAt.y).xy;
            shadowing = 0.28 * pointLight(q - cup + float2(-0.04, 0.08), 2.87);
        } else if (prop == 6) {
            shadowing = 0.32 * pointLight(float2(abs(face.x) - headSize(f).x, face.y - f.P.y), 2.85);
        } else if (prop == 7) {
            float2 v = face.xy - f.P.xy + float2(-0.03, 0.10);
            shadowing = 0.39 * pointLight(float2(abs(v.x) - f.P.z, v.y), 3.28);
        } else if (prop == 4) shadowing = 0.32 * pointLight(q - eyeAt.xy, 4.0);
        c = c * (1.0 - propA * shadowing) + light * propA * shown;
        float visible = mix(1.0, smoothstep(frontZ - 0.18, frontZ + 0.012, hit.z), al);
        float opacity = visible * hit.opacity * propA * f.B.w;
        c = c * (1.0 - opacity) + saturate(hit.color) * opacity;
        shown += opacity * (1.0 - shown);
    }
    return float4(c, shown);
}
"""
