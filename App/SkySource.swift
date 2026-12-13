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

// Tunna veck av ljus med en ljusare underkant. Samma sken speglas i vattnet.
static float3 curtain(float x, float h, float time) {
    float shift = time * 0.045;
    float bend = 0.042 * sin(7.5 * x + 0.8 * sin(shift)) + 0.018 * sin(16.0 * x - 0.6 * cos(shift));
    float edge = 0.385 + 0.18 * x + bend + 0.024 * sin(shift + 2.0 * x);
    float along = x + h * 0.12 + 0.012 * sin(h * 8.0 + shift);
    float veil = noise(float2(along * 32.0 + shift, shift * 0.5));
    float rays = 0.58 + 0.25 * veil + 0.17 * noise(float2(along * 137.0 - shift, h * 2.0));
    float t = h - edge;
    float trail = exp(-abs(t) * (t > 0.0 ? 8.0 : 30.0));
    float seam = exp(-abs(t) * 55.0);
    float echo = exp(-abs(t - 0.105 + 0.075 * sin(x * 4.0 - shift)) * 17.0);
    float strength = rays * (0.68 + 0.32 * sin(5.5 * x + shift + 1.4));
    float3 mint = float3(0.06, 0.43, 0.32) * (trail * 0.83 + seam * 0.24);
    float3 blue = float3(0.07, 0.13, 0.31) * echo;
    float3 violet = float3(0.16, 0.06, 0.23) * exp(-abs(t - 0.18) * 13.0);
    return (mint + blue + violet) * strength * ramp(0.08, 0.2, h);
}

static float4 north(float3 d, float time) {
    float x = 2.0 * d.x;
    float h = abs(d.y);
    float wave = 0.0;
    if (d.y < 0.0) {
        float depth = 1.0 / (0.055 + h);
        wave = noise(float2(x * depth * 2.0, depth * 21.0 + time * 0.36)) - 0.5;
        h += wave * 0.085;
        x += wave * 0.025;
    }
    float3 sky = mix(float3(0.26, 0.40, 0.53), float3(0.045, 0.075, 0.17), ramp(0.0, 0.70, h));
    sky += curtain(x, h, time);
    float peaks = layers3(float2(x * 9.0, 6.7));
    float summit = 0.038 + 0.080 * peaks + 0.042 * sin(x * 9.5 + 2.5);
    float ridge = 0.016 + 0.060 * layers3(float2(x * 6.4, 12.0)) + 0.028 * cos(x * 6.8 + 1.2);
    float stone = 1.0 - ramp(summit - 0.002, summit + 0.002, h);
    float shade = 1.0 - ramp(ridge - 0.002, ridge + 0.002, h);
    float3 peak = mix(float3(0.09, 0.16, 0.29), float3(0.19, 0.30, 0.44), peaks);
    sky = mix(sky, peak, stone);
    sky = mix(sky, float3(0.048, 0.099, 0.175), shade);
    if (d.y < 0.0) {
        sky = mix(sky * (0.73 + wave * 0.32), float3(0.025, 0.067, 0.14), ramp(0.01, 0.34, h) * 0.75);
    }
    return float4(sky, max(max(stone, shade), 0.38));
}

// Luften, molnen och havet. Alfa ar hur mycket moln som skymmer stjarnorna.
fragment float4 air(Corner in [[stage_in]], constant Values &v [[buffer(0)]]) {
    float2 size = floor(v.view.xy * 0.42);
    float2 u = float2(in.position.x / size.x, 1.0 - in.position.y / size.y);
    float time = v.view.z;
    float3 d = ray(v, u);
    if (v.mood.z > 0.999) return north(d, time);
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
    if (v.mood.z > 0.001) return mix(float4(c, cover), north(d, time), v.mood.z);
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
    c += (hash(in.position.xy + fract(time)) - 0.5) / 200.0;
    return float4(c, 1.0);
}
"""
