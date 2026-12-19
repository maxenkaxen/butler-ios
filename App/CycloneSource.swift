/// Orkan använder samma himmel som resten av Butlern. Två molnskikt har olika
/// höjd och omloppstid. Ur höjdskillnaderna får de en ljus och en skuggad sida.
let cycloneSource = """
static float2 circulation(float2 p, float angle) {
    float x = cos(angle), y = sin(angle);
    return float2(x * p.x - y * p.y, y * p.x + x * p.y);
}

static float gusts(float2 p) {
    float2 q = turn(p) + 3.1;
    return smoke(p) * 0.56 + smoke(q) * 0.28 + smoke(turn(q) + 3.1) * 0.14;
}
static float bank(float2 p, float t, float upper) {
    float r = length(p);
    float twist = log(1.0 + r * 9.0) * (2.31 + 0.28 * upper);
    float2 q = circulation(p, twist - t);
    float eddy = gusts(q * 6.1 + 17.0 * upper);
    q = circulation(q, (eddy - 0.53) * 0.16 / (0.72 + r * 2.3));
    float2 dir = q / max(r, 0.001);
    float triple = dir.x * (dir.x * dir.x - 3.0 * dir.y * dir.y);
    float wisps = gusts(q * (10.4 + 3.6 * upper) + eddy * 0.56 + upper * 4.2);
    // Större molntorn ligger ovanpå de långa vindbanden.
    float2 clump = circulation(p, twist * 0.18 - t) * (8.5 + 2.3 * upper);
    float billows = dust(clump + upper * 4.7 + eddy * 0.46);
    float ring = 1.0 - ramp(0.076, 0.181, r);
    float depth = mix(0.13, 0.37, ring) + 0.175 * triple * (1.0 - ring);
    return depth + 0.41 * wisps + 0.47 * billows + 0.25 * (eddy - 0.48);
}

static float4 cyclone(constant Values &v, float2 u, float4 original) {
    float force = v.wind.x;
    if (force < 0.002) return original;
    float spin = v.wind.y;
    float pulse = v.wind.z;
    float night = v.mood.x;
    float dusk = v.mood.y;
    float2 center = float2(0.50 + 0.03 * sin(spin * 0.57), v.wind.w);
    float width = min(v.view.x, v.view.y * 0.81);
    float2 p = (u - center) * v.view.xy / max(width, 1.0);
    p.x += 0.105 * p.y;
    p.y /= 0.706;
    float r = length(p);
    float gather = ramp(1.46, 0.47, r);
    float3 base = mix(original.rgb, original.rgb * float3(0.45, 0.57, 0.74), force);
    if (gather < 0.001) return float4(base, original.a);
    p /= 0.80 + 0.23 * force + 0.12 * pulse;
    r = length(p);
    float2 dir = p / max(0.001, r);
    float turbulent = gusts(circulation(p, -spin) * 22.0) - 0.54;
    float edge = r + turbulent * 0.042;
    float aperture = mix(0.018, 0.078, force) + 0.019 * pulse;
    float eye = 1.0 - ramp(aperture * 0.69, aperture + 0.027, edge);
    float wall = exp(-abs(edge - aperture - 0.033) * 14.6);
    float2 sun = normalize(float2(-0.74, 0.64));
    float face = dot(dir, sun);
    float h = bank(p, spin, 0.0);
    float slope = h - bank(p + sun * 0.014, spin, 0.0);
    float upper = bank(p + float2(-0.012, 0.019), spin * 1.32 + 1.7, 1.0);
    float ridge = ramp(0.44, 0.71, h);
    float front = ramp(0.65, 0.98, upper);
    float light = saturate(0.18 + (h - 0.34) * 0.83 + slope * 1.56 + face * 0.21);
    float3 under = mix(float3(0.054, 0.098, 0.176), float3(0.042, 0.066, 0.138), night);
    float3 shadow = mix(float3(0.20, 0.32, 0.46), float3(0.096, 0.121, 0.237), night);
    float3 bright = mix(float3(0.79, 0.90, 0.98), float3(0.53, 0.65, 0.91), night);
    float3 rim = mix(float3(1.0, 0.90, 0.73), float3(1.0, 0.63, 0.42), dusk);
    rim = mix(rim, float3(0.71, 0.85, 1.0), night);
    float3 deep = mix(under, shadow, ramp(0.16, 0.61, h) * 0.87);
    float3 peaks = mix(shadow, bright, light * (0.57 + 0.29 * force));
    float3 col = mix(deep, peaks, ridge);
    col = mix(col, mix(shadow, bright, 0.26 + 0.5 * upper), front * 0.46);
    col *= 1.0 - 0.20 * ramp(0.22, 0.85, r);
    float scattered = wall * saturate(0.68 + 0.40 * face + slope * 1.3);
    col = mix(col, rim * (1.03 + 0.27 * pulse), scattered);
    float3 hole = mix(under * 0.96, shadow, saturate(r * 7.0 + face * 0.15));
    hole += rim * 0.32 * exp(-abs(edge - aperture) * 56.0);
    col = mix(col, hole, eye);
    col += rim * 0.18 * wall * smoothstep(0.10, 0.92, face);
    col = mix(col, col * float3(1.09, 0.82, 0.81), dusk * 0.65);
    col += rim * dusk * 0.12 * ridge * max(face, 0.0);
    // Ett enda mjukt ljus från molnens insida när fingret släpper.
    float2 glint = p - float2(-0.19, 0.10);
    col += rim * 0.33 * pulse * exp(-dot(glint, glint) * 13.0) * (0.24 + ridge);
    float cover = saturate(force * 1.28) * gather;
    return mix(float4(base, original.a), float4(col, 1.0), cover);
}
"""
