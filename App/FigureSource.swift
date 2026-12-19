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
    float k = q.w * 1.6;
    e = float2(e.x + k * e.y, e.y - k * e.x);
    e = spun(e, 0.30 * f.E.z);
    float o = max(f.E.y, 0.08);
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
        if (prop == 2) {
            float t = fract(stage.light.z * 0.78);
            float height = 4.0 * t * (1.0 - t);
            float2 delta = in.q - float2(0.84 + 0.07 * sin(stage.light.z), 0.15);
            delta /= float2(0.24, 0.075) * (1.0 + 0.65 * height);
            a = max(a, propA * f.B.w * (0.66 - height * 0.51) * exp(-dot(delta, delta)));
        } else if (prop == 3) {
            float2 delta = (in.q - float2(0.0, -0.02)) / float2(0.54, 0.11);
            a = max(a, propA * f.B.w * 0.45 * exp(-dot(delta, delta)));
        } else if (prop == 4) {
            float2 delta = (in.q - float2(0.84, 0.06)) / float2(0.30, 0.09);
            a = max(a, propA * f.B.w * 0.48 * exp(-dot(delta, delta)));
        } else if (prop == 5) {
            float2 delta = (in.q - float2(-0.80, 0.08)) / float2(0.22, 0.075);
            a = max(a, propA * f.B.w * 0.48 * exp(-dot(delta, delta)));
        }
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
    float al = 0.0;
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

    if (propA > 0.005) {
        // 1: En liten öppen molnbok med blå pärmar, solbelysta sidor och ett blad som vänder.
        if (prop == 1) {
            float2 b = spun(q - float2(0, -0.65 + 0.022 * sin(time * 1.6)), 0.045 * sin(time));
            float w = abs(b.x);
            b.y -= w * (0.32 - 0.20 * w);
            float cover = max(w - 0.63, abs(b.y + 0.022) - 0.255);
            float edge = 0.025 * sin(w * 31.0);
            float paper = max(w - 0.575, abs(b.y - 0.03) - 0.215 - edge);
            float3 tint = mix(float3(1.0, 0.95, 0.81), float3(0.61, 0.68, 0.86), night);
            float3 pages = tint * (0.81 + 0.19 * smoothstep(0.0, 0.25, w));
            float flip = smoothstep(0.80, 1.0, fract(time * 0.18 + f.S.y));
            pages *= 1.0 - 0.18 * exp(-abs(b.x - 0.58 * cos(flip * 3.14159)) * 27.0);
            float3 book = mix(float3(0.14, 0.27, 0.46), pages, 1.0 - smoothstep(-fine, fine, paper));
            float a = f.B.w * propA * (1.0 - smoothstep(-fine, fine, min(cover, paper)));
            c = mix(c, book, a);
            shown += a * (1.0 - shown);
        }
        // 2: Studsande randig strandboll.
        else if (prop == 2) {
            float phase = fract(time * 0.78);
            float bounce = 4.0 * phase * (1.0 - phase);
            float2 ball = q - float2(0.84 + 0.07 * sin(time), -0.60 + bounce * 1.08);
            float squash = 0.10 * (1.0 - smoothstep(0.0, 0.08, bounce));
            ball *= float2(1.0 - squash, 1.0 + squash);
            float radius = length(ball);
            float a = f.B.w * propA * (1.0 - smoothstep(0.225 - fine, 0.225 + fine, radius));
            float stripe = abs(spun(ball, time * 1.7).x);
            float3 color = mix(float3(0.99, 0.44, 0.24), float3(1.0, 0.96, 0.89), smoothstep(0.07, 0.09, stripe));
            color *= (1.0 - 0.32 * night) * (1.05 - 1.7 * length(ball - float2(-0.075, 0.09)));
            c = mix(c, color, a);
            shown += a * (1.0 - shown);
        }
        // 3: Bärbar dator med mjukt skärmsken på molnet och levande kodrader.
        else if (prop == 3) {
            float2 glowAt = (q - float2(0.0, -0.18)) / float2(0.74, 0.56);
            c += float3(0.45, 0.76, 1.0) * propA * shown * mix(0.07, 0.32, night) * exp(-dot(glowAt, glowAt));

            float2 lp = q - float2(0.0, -0.64 + 0.014 * sin(time * 1.9));
            float baseD = rbox(lp - float2(0.0, -0.21), float2(0.56, 0.045), 0.022);
            float lidD = rbox(lp - float2(0.0, 0.06), float2(0.48, 0.26), 0.048);
            float screenD = rbox(lp - float2(0.0, 0.06), float2(0.42, 0.205), 0.024);

            float3 shellCol = mix(float3(0.79, 0.82, 0.87), float3(0.36, 0.40, 0.52), night);
            float3 baseCol = shellCol * 0.84;
            float3 screenBg = mix(float3(0.11, 0.16, 0.26), float3(0.08, 0.14, 0.28), night);
            float pulse = 0.85 + 0.15 * sin(time * 3.0 + f.S.y * 5.0);
            float3 screenCol = screenBg + float3(0.14, 0.34, 0.56) * pulse * (0.55 + 0.45 * smoothstep(-0.2, 0.25, lp.y));
            // Tre smaa kodrader som ror sig over skarmen.
            for (int row = 0; row < 3; row++) {
                float ry = 0.15 - float(row) * 0.085;
                float len = 0.18 + 0.13 * fract(sin(float(row) * 7.3 + floor(time * 1.6 + f.S.y)) * 12.1);
                float lineD = rbox(lp - float2(-0.34 + len, ry), float2(len, 0.017), 0.008);
                float lineA = 1.0 - smoothstep(-fine, fine, lineD);
                float3 codeTint = row == 0 ? float3(0.55, 0.90, 1.0) : (row == 1 ? float3(0.98, 0.80, 0.52) : float3(0.68, 0.95, 0.72));
                screenCol = mix(screenCol, codeTint, lineA * 0.88);
            }
            float lidMask = 1.0 - smoothstep(-fine, fine, lidD);
            float scrMask = 1.0 - smoothstep(-fine, fine, screenD);
            float baseMask = 1.0 - smoothstep(-fine, fine, baseD);
            float3 laptopCol = mix(shellCol, screenCol, scrMask);
            float3 finalLap = mix(baseCol, laptopCol, lidMask);
            float a = f.B.w * propA * clamp(max(lidMask, baseMask), 0.0, 1.0);
            c = mix(c, finalLap, a);
            shown += a * (1.0 - shown);
        }
        // 4: Teleskop på stativ riktat upp mot stjärnhimlen.
        else if (prop == 4) {
            float2 tp = q - float2(0.84, -0.32);
            float leg1 = seg(tp, float2(0.0, -0.04), float2(-0.23, -0.58)) - 0.023;
            float leg2 = seg(tp, float2(0.0, -0.04), float2(0.02, -0.60)) - 0.023;
            float leg3 = seg(tp, float2(0.0, -0.04), float2(0.24, -0.56)) - 0.023;
            float tripodD = min(min(leg1, leg2), leg3);
            float tiltAng = 0.58 + 0.04 * sin(time * 0.7 + f.S.y);
            float2 tr = spun(tp, -tiltAng);
            float tubeD = rbox(tr - float2(0.05, 0.0), float2(0.40, 0.082), 0.032);
            float ringD = rbox(tr - float2(0.43, 0.0), float2(0.075, 0.102), 0.028);
            float eyeD = rbox(tr - float2(-0.37, 0.0), float2(0.085, 0.048), 0.020);
            float shadeLit = 0.82 + 0.18 * smoothstep(-0.08, 0.08, tr.y);
            float3 tripodCol = mix(float3(0.32, 0.35, 0.42), float3(0.20, 0.24, 0.34), night);
            float3 tubeCol = mix(float3(0.96, 0.95, 0.92), float3(0.76, 0.80, 0.92), night) * shadeLit;
            float3 brassCol = mix(float3(0.88, 0.68, 0.32), float3(0.74, 0.56, 0.28), night) * shadeLit;
            float3 eyeCol = float3(0.18, 0.20, 0.26);

            float tM = 1.0 - smoothstep(-fine, fine, tripodD);
            float tbM = 1.0 - smoothstep(-fine, fine, tubeD);
            float rM = 1.0 - smoothstep(-fine, fine, ringD);
            float eM = 1.0 - smoothstep(-fine, fine, eyeD);

            float3 scopeCol = tripodCol;
            scopeCol = mix(scopeCol, eyeCol, eM);
            scopeCol = mix(scopeCol, tubeCol, tbM);
            scopeCol = mix(scopeCol, brassCol, rM);
            float a = f.B.w * propA * clamp(max(max(tM, tbM), max(rM, eM)), 0.0, 1.0);
            c = mix(c, scopeCol, a);
            shown += a * (1.0 - shown);
            // Litet stjarnglimmer vid linsen.
            float2 glint = tr - float2(0.50, 0.03);
            c += float3(0.95, 0.96, 1.0) * f.B.w * propA * (0.4 + 0.6 * sin(time * 2.4 + f.S.y)) * exp(-dot(glint, glint) * 160.0) * 0.65;
        }
        // 5: Varm kaffekopp med stigande ångslingor.
        else if (prop == 5) {
            float2 cp = q - float2(-0.80, -0.64);
            float handleD = max(abs(length(cp - float2(-0.17, 0.02)) - 0.115) - 0.032, cp.x + 0.13);
            float cupD = rbox(cp, float2(0.185, 0.21), 0.055);
            float rimD = oval(cp - float2(0.0, 0.19), float2(0.155, 0.042));
            float3 ceramic = mix(float3(0.96, 0.91, 0.84), float3(0.64, 0.64, 0.74), night);
            float3 stripe = mix(float3(0.84, 0.45, 0.30), float3(0.58, 0.34, 0.28), night);
            float band = 1.0 - smoothstep(-fine, fine, abs(cp.y + 0.01) - 0.052);
            float3 cupCol = mix(ceramic, stripe, band) * (0.86 + 0.14 * smoothstep(-0.18, 0.14, -cp.x));
            float3 coffeeCol = float3(0.24, 0.14, 0.09);

            float hM = 1.0 - smoothstep(-fine, fine, handleD);
            float cM = 1.0 - smoothstep(-fine, fine, cupD);
            float rM = 1.0 - smoothstep(-fine, fine, rimD);
            float3 mugCol = mix(ceramic * 0.9, cupCol, cM);
            mugCol = mix(mugCol, coffeeCol, rM * cM);
            float a = f.B.w * propA * clamp(max(hM, cM), 0.0, 1.0);
            c = mix(c, mugCol, a);
            shown += a * (1.0 - shown);

            // Stigande vit anga ovanfor koppen.
            float steam = 0.0;
            for (int s = 0; s < 2; s++) {
                float sx = (float(s) - 0.5) * 0.12;
                float sy = cp.y - 0.25;
                if (sy > 0.0 && sy < 0.65) {
                    float wave = sx + 0.055 * sin(sy * 11.0 - time * 2.5 + float(s) * 2.4 + f.S.y);
                    float wFade = smoothstep(0.0, 0.14, sy) * (1.0 - smoothstep(0.32, 0.65, sy));
                    float dx = (cp.x - wave) / 0.036;
                    steam = max(steam, exp(-(dx * dx)) * wFade);
                }
            }
            float stA = f.B.w * propA * steam * 0.45;
            c = mix(c, float3(0.98, 0.98, 1.0), stA);
            shown += stA * (1.0 - shown);
        }
        // 6: Mjuka hörlurar över huvudet som följer musikgunget.
        else if (prop == 6) {
            float2 hp = spun(q + float2(0.0, f.D.y), f.A.z) - float2(0.0, f.D.y);
            hp.x -= f.E.z * 0.12;
            float rx = f.C.x + 0.10;
            float cy = f.D.x + 0.06;
            float bandD = max(arc(hp - float2(0.0, cy + 0.06), rx, 1.36, 0.050), cy - hp.y);
            float2 cupP = float2(abs(hp.x) - (rx - 0.01), hp.y - cy);
            float cupOuter = rbox(cupP, float2(0.115, 0.205), 0.09);
            float cupPad = rbox(cupP - float2(-0.04, 0.0), float2(0.065, 0.175), 0.055);
            float3 bandCol = mix(float3(0.22, 0.24, 0.30), float3(0.16, 0.18, 0.26), night);
            float3 accentCol = mix(float3(0.94, 0.48, 0.34), float3(0.76, 0.42, 0.34), night);
            float3 padCol = float3(0.12, 0.13, 0.18);

            float bM = 1.0 - smoothstep(-fine, fine, bandD);
            float oM = 1.0 - smoothstep(-fine, fine, cupOuter);
            float pM = 1.0 - smoothstep(-fine, fine, cupPad);
            float3 hpCol = mix(bandCol, accentCol, oM);
            hpCol = mix(hpCol, padCol, pM * 0.85);
            float a = f.B.w * propA * clamp(max(bM, max(oM, pM)), 0.0, 1.0);
            c = mix(c, hpCol, a);
            shown += a * (1.0 - shown);
        }
        // 7: Solglasögon som sitter direkt över ögonen i solskenet.
        else if (prop == 7) {
            float S = f.D.z;
            float2 sg = (face.xy - float2(f.P.x, f.P.y)) / S;
            float k = f.P.w * 1.6;
            sg = float2(sg.x + k * sg.y, sg.y - k * sg.x);
            sg = spun(sg, 0.30 * f.E.z);
            float spacing = f.P.z / S;
            float frameW = min(0.205, spacing * 0.84);
            float2 lensP = float2(abs(sg.x) - spacing, sg.y);
            float frameD = rbox(lensP, float2(frameW, 0.175), 0.080) * S;
            float lensD = rbox(lensP, float2(frameW - 0.036, 0.138), 0.060) * S;
            float bridgeD = rbox(sg - float2(0.0, 0.055), float2(max(0.04, spacing - frameW * 0.6), 0.028), 0.012) * S;

            float fM = 1.0 - smoothstep(-fine, fine, min(frameD, bridgeD));
            float lM = 1.0 - smoothstep(-fine, fine, lensD);
            float sh = (lensP.x + lensP.y - 0.05) / 0.065;
            float shine = exp(-(sh * sh));
            float3 frameCol = float3(0.09, 0.09, 0.12);
            float3 glassCol = mix(float3(0.08, 0.12, 0.18), float3(0.75, 0.88, 1.0), shine * 0.52);
            float3 sgCol = mix(frameCol, glassCol, lM);
            float a = f.B.w * propA * frontFace * fM;
            c = mix(c, sgCol, a);
            shown += a * (1.0 - shown);
        }
        // 8: Skimrande såpbubblor som svävar uppåt.
        else if (prop == 8) {
            for (int k = 0; k < 4; k++) {
                float fk = float(k);
                float age = fract(time * (0.20 + fk * 0.035) + f.S.y * 0.7 + fk * 0.27);
                float bx = 0.56 + fk * 0.17 + 0.12 * sin(age * 6.0 + fk * 2.1 + time);
                float by = -0.35 + age * 1.65;
                float rad = 0.11 + 0.045 * sin(fk * 2.7 + 1.0);
                float2 bp = q - float2(bx, by);
                float dist = length(bp);
                if (dist < rad + 0.06) {
                    float fade = smoothstep(0.0, 0.14, age) * (1.0 - smoothstep(0.80, 1.0, age));
                    float inside = 1.0 - smoothstep(rad - fine, rad + fine, dist);
                    float rim = smoothstep(rad * 0.52, rad * 0.98, dist) * inside;
                    float ang = atan2(bp.y, bp.x) + time * 1.4 + fk;
                    float3 irid = 0.65 + 0.35 * cos(ang + float3(0.0, 2.1, 4.2));
                    float2 specP = bp - float2(-rad * 0.34, rad * 0.36);
                    float spec = exp(-dot(specP, specP) / max(rad * rad * 0.07, 0.0005));
                    float3 bubCol = mix(irid, float3(1.0), clamp(spec, 0.0, 1.0));
                    float bA = f.B.w * propA * fade * clamp(rim * 0.72 + inside * 0.12 + spec * 0.85, 0.0, 0.92);
                    c = mix(c, bubCol, bA);
                    shown += bA * (1.0 - shown);
                }
            }
        }
    }
    return float4(c, shown);
}
"""
