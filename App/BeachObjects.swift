/// Små modeller i molnens koordinatsystem. Samma djup, solriktning och dygnsljus som på stranden.
/// Beräkna skärningen direkt för varje yta. Ingen extra vandring genom volymen per föremål.
let beachObjectsSource = """
struct Toy {
    float2 q;
    float aa, night, dusk;
    float3 sun, sky, sand;
};
struct Surface { float z, opacity; float3 color; };

static float coverage(float d, float aa) {
    return 1.0 - smoothstep(-aa, aa, d);
}
static float pointLight(float2 p, float scale) {
    p *= scale;
    return exp(-dot(p, p));
}
static float3 worldAt(float3 p, constant Figure &f) {
    p.yz = spun(p.yz, f.E.w);
    p.xz = spun(p.xz, f.E.z);
    p.xy = spun(p.xy + float2(0, f.D.y), -f.A.z) - float2(0, f.D.y);
    p.xz /= 1.0 + f.A.y * 0.5;
    p.y = (p.y + f.D.y) * (1.0 - f.A.y) - f.D.y;
    return p;
}
static float3 painted(Toy t, float3 normal, float3 pigment, float polish) {
    float3 key = normalize(float3(-0.49, 0.81, 0.62));
    float3 lamp = normalize(key + float3(0, 0, 1));
    float l = saturate(dot(normal, key));
    float3 bounce = mix(t.sand, t.sky, normal.y * 0.5 + 0.5);
    float3 diffuse = bounce * 0.52 + t.sun * (0.73 - t.night * 0.28) * l;
    float gloss = pow(saturate(dot(lamp, normal)), 26.0 + 26.0 * polish);
    float rim = pow(saturate(1.0 - normal.z), 3.0);
    return pigment * (diffuse + 0.08) + polish * (t.sun * gloss * 0.78 + rim * bounce * 0.30);
}
static void offer(thread Surface &hit, float z, float opacity, float3 color) {
    if (opacity < 0.002 || z < hit.z) return;
    float a = opacity + hit.opacity * (1.0 - opacity);
    hit.color = mix(hit.color, color, opacity / max(0.001, a));
    hit.opacity = a;
    hit.z = z;
}

// En kula eller kudde. Riktningen på normalen styr både ljus och kantblänk.
static void bead(thread Surface &hit, Toy t, float3 center, float3 radius, float3 pigment, float polish) {
    float2 v = (t.q - center.xy) / radius.xy;
    float d = length(v);
    float a = coverage((d - 1.0) * min(radius.x, radius.y), t.aa);
    if (a <= 0.0) return;
    float h = sqrt(saturate(1.0 - d * d));
    float3 n = normalize(float3(v, h) / radius);
    offer(hit, center.z + h * radius.z, a, painted(t, n, pigment, polish));
}
// Cylindrar mellan två punkter. Anpassa djupet där strålen möter den välvda sidan.
static void rod(thread Surface &hit, Toy t, float3 a, float3 b, float radius, float3 color, float polish) {
    float3 v = b - a;
    float2 r = t.q - a.xy;
    float span = max(0.00001, dot(v.xy, v.xy));
    float u = saturate(dot(r, v.xy) / span);
    float2 off = r - u * v.xy;
    float dist = length(off);
    if (dist > radius + t.aa) return;
    float h = sqrt(max(0.0, radius * radius - dot(off, off)));
    float3 axis = normalize(v);
    float3 n = float3(off, 0.0);
    float reach = h;
    if (u > 0.0 && u < 1.0) {
        float3 front = float3(0, 0, 1) - axis * axis.z;
        float3 towards = front / max(0.01, length(front));
        n += towards * h;
        reach = h / max(0.25, towards.z);
    } else n.z = h;
    n = normalize(n);
    offer(hit, a.z + u * v.z + reach, coverage(dist - radius, t.aa), painted(t, n, color, polish));
}
// Ett lutat plan. De två första komponenterna är koordinater på planet, den sista är djupet.
static float3 onPlane(float2 q, float3 at, float3 right, float3 up) {
    float2 p = q - at.xy;
    float det = right.x * up.y - up.x * right.y;
    float2 uv = float2(p.x * up.y - p.y * up.x, p.y * right.x - p.x * right.y) / (det < 0.0 ? min(det, -0.001) : max(det, 0.001));
    return float3(uv, at.z + uv.x * right.z + uv.y * up.z);
}
static float3 towardCamera(float3 right, float3 up) {
    float3 n = normalize(cross(right, up));
    return n.z < 0.0 ? -n : n;
}
// Avrundad, fasad skiva. Ovansidan och sidorna skärs var för sig.
static void panel(thread Surface &hit, Toy t, float3 at, float3 right, float3 up, float2 size, float corner, float3 pigment, float gloss) {
    float3 p = onPlane(t.q, at, right, up);
    float3 n = towardCamera(right, up);
    float d = rbox(p.xy, size, corner);
    float2 edge = max(abs(p.xy) - size + max(0.012, corner), 0.0) * sign(p.xy);
    float3 side = right * edge.x + up * edge.y;
    float coverageScale = mix(1.0, n.z, saturate(abs(side.z) / (length(side) + 0.001)));
    float a = coverage(d * max(0.14, coverageScale), t.aa);
    if (a <= 0.0) return;
    float bevel = smoothstep(-0.027, 0.0, d);
    float3 normal = normalize(n + side * (0.65 * bevel / max(length(side), 0.005)));
    offer(hit, p.z, a, painted(t, normal, pigment, gloss));
}
static void slab(thread Surface &hit, Toy t, float3 at, float3 right, float3 up, float3 size, float corner, float3 pigment, float gloss) {
    float3 n = towardCamera(right, up);
    float3 x = right * (right.z < 0.0 ? -1.0 : 1.0);
    float3 y = up * (up.z < 0.0 ? -1.0 : 1.0);
    if (abs(x.z) > 0.055) panel(hit, t, at + x * size.x, n, up, size.zy, min(corner, size.z), pigment * 0.79, gloss);
    if (abs(y.z) > 0.055) panel(hit, t, at + y * size.y, right, n, size.xz, min(corner, size.z), pigment * 0.89, gloss);
    panel(hit, t, at + n * size.z, right, up, size.xy, corner, pigment, gloss);
}

static float bounceAt(float time) {
    float u = fract(time * 0.70);
    return 4.0 * u * (1.0 - u);
}
static float sipAt(float time) {
    float x = fract(time / 7.0);
    return smoothstep(0.42, 0.59, x) * (1.0 - smoothstep(0.71, 0.90, x));
}
static float ballX(float time) {
    return 1.055 + 0.086 * sin(time * 2.1991);
}
static void beachBall(thread Surface &hit, Toy t, float time, float ground) {
    float bounce = bounceAt(time);
    float press = 1.0 - smoothstep(0.0, 0.24, bounce);
    float r = 0.332;
    float2 radii = r * float2(1.0 + press * 0.10, 1.0 - press * 0.18);
    float2 center = float2(ballX(time), ground + radii.y + bounce * 1.18);
    float2 p = (t.q - center) / radii;
    float len = length(p);
    if (len > 1.15) return;
    float3 n = float3(p, sqrt(saturate(1.0 - dot(p, p))));
    float3 local = n;
    local.xy = spun(local.xy, 0.68 + time * 0.94);
    local.yz = spun(local.yz, 0.82 + 0.37 * sin(time * 1.1));
    float stripe = (atan2(local.z, local.x) + 3.141593) * 0.95493 + time * 0.65;
    float panelID = floor(stripe);
    panelID -= floor(panelID / 6.0) * 6.0;
    float3 pigment = float3(1.0, 0.98, 0.89);
    if (panelID == 0.0) pigment = float3(0.96, 0.20, 0.16);
    if (panelID == 2.0) pigment = float3(0.045, 0.62, 0.79);
    if (panelID == 4.0) pigment = float3(1.0, 0.69, 0.065);
    float seam = abs(fract(stripe + 0.5) - 0.5);
    pigment *= 0.88 + 0.12 * smoothstep(0.0, 0.05, seam);
    pigment = mix(pigment, float3(0.99, 0.94, 0.87), smoothstep(0.962, 0.98, abs(local.y)));
    float3 col = painted(t, normalize(n), pigment, 0.57);
    col *= 1.0 - 0.22 * (1.0 - bounce) * saturate(-n.y * 1.3);
    offer(hit, 0.65 + n.z * r, coverage((len - 1.0) * r, t.aa), col);
}
static void spyglass(thread Surface &hit, Toy t, float time, float3 eye, float ground) {
    float3 midnight = float3(0.10, 0.155, 0.205);
    float3 brass = float3(0.98, 0.68, 0.28);
    float3 foot = float3(0.99, ground, 0.64);
    float angle = 0.41 + 0.065 * sin(time * 0.62);
    float3 axis = normalize(float3(cos(angle), sin(angle), 0.38));
    float3 lens = eye + axis * ((1.38 - eye.x) / axis.x);
    float3 mount = eye + axis * ((foot.x - eye.x) / axis.x) - float3(0, 0.18, 0);
    if (t.q.y < mount.y + 0.13) {
        for (int i = -1; i <= 1; i++) {
            float3 base = foot + (i == 0 ? float3(0.045, -0.07, 0.235) : float3(float(i) * 0.34, 0.0, -0.15));
            rod(hit, t, base, mount, 0.038, midnight, 0.32);
            rod(hit, t, mix(base, mount, 0.52), mount, 0.046, brass, 0.4);
            bead(hit, t, base, float3(0.054, 0.042, 0.054), midnight, 0.16);
        }
    }
    if (t.q.y < eye.y - 0.23) return;
    bead(hit, t, mount, float3(0.116, 0.14, 0.12), midnight, 0.5);
    rod(hit, t, eye, lens, 0.071, midnight, 0.35);
    rod(hit, t, eye, eye + 0.052 * axis, 0.112, midnight * 0.75, 0.4);
    float3 tube = mix(eye, lens, 0.28);
    rod(hit, t, tube, lens - 0.069 * axis, 0.142, brass, 0.60);
    rod(hit, t, tube + 0.10 * axis, lens - 0.16 * axis, 0.15, float3(0.94, 0.86, 0.64), 0.4);
    rod(hit, t, lens - 0.068 * axis, lens, 0.199, midnight, 0.45);
    float3 up = normalize(float3(-axis.y, axis.x, 0.0));
    float3 side = cross(up, axis);
    float3 p = onPlane(t.q, lens + 0.139 * axis, side, up);
    float d = length(p.xy);
    float3 glass = mix(float3(0.024, 0.10, 0.21), float3(0.18, 0.63, 0.86), saturate(0.52 - p.y * 4.7));
    glass += t.sky * pointLight(p.xy + float2(0.04, -0.08), 22.0);
    offer(hit, p.z + 0.1, coverage(d - 0.205, t.aa), mix(glass, brass, smoothstep(0.132, 0.160, d)));
}

static void notebook(thread Surface &hit, Toy t, float time, float ground, float eyeY) {
    if (t.q.y > ground + 1.0 || t.q.y < ground - 0.19 || abs(t.q.x) > 1.04) return;
    float3 silver = float3(0.78, 0.82, 0.90);
    float3 graphite = float3(0.14, 0.18, 0.25);
    float yaw = 0.42;
    float3 right = float3(cos(yaw), 0.0, sin(yaw));
    float3 forward = float3(-sin(yaw), 0.0, cos(yaw));
    float3 vertical = float3(0, 1, 0);
    float3 hinge = float3(-0.15, ground + 0.049, 0.93);
    float3 back = normalize(0.24 * vertical - forward);
    // Lutande bord, tangentbord och gångjärn, vända in mot boten.
    float3 base = hinge + back * 0.31;
    slab(hit, t, base, right, back, float3(0.645, 0.39, 0.051), 0.044, silver, 0.45);
    float3 keys = base + vertical * 0.057;
    panel(hit, t, keys, right, back, float2(0.57, 0.24), 0.04, graphite, 0.24);
    rod(hit, t, hinge - right * 0.47, hinge + right * 0.47, 0.044, graphite, 0.37);
    // Lockets baksida fångar reflektionen av himlen.
    float height = clamp(eyeY - ground - 0.16, 0.45, 0.64);
    float pitch = 0.23 + 0.025 * sin(time * 1.8) + 0.008 * sin(time * 9.4);
    float3 up = vertical * cos(pitch) + forward * sin(pitch);
    float3 lid = hinge + up * (0.5 * height);
    float3 n = towardCamera(right, up);
    float3 p = onPlane(t.q, lid + n * 0.038, right, up);
    float sheen = 0.14 * p.y + 0.16 * smoothstep(-0.45, 0.25, p.x + 0.42 * p.y);
    float3 tint = mix(silver, t.sky, 0.29) * (1.01 + sheen);
    slab(hit, t, lid, right, up, float3(0.64, 0.5 * height, 0.038), 0.065, tint, 0.66);
    // Ett litet präglat moln mitt på locket.
    float d = min(length(p.xy - float2(0.0, 0.026)) - 0.075,
                  min(length(p.xy - float2(-0.066, -0.003)), length(p.xy - float2(0.066, -0.003))) - 0.056);
    d = min(d, rbox(p.xy - float2(0.0, -0.024), float2(0.079, 0.038), 0.012));
    offer(hit, p.z + 0.009, coverage(d, t.aa), mix(graphite, t.sky, 0.16));
    bead(hit, t, hinge + right * 0.56 + forward * 0.10, float3(0.022), float3(0.53, 1.0, 0.80), 0.25);
}
static void storybook(thread Surface &hit, Toy t, float time, float ground, float eyeY) {
    if (abs(t.q.x) > 0.90 || t.q.y > eyeY + 0.03 || t.q.y < ground - 0.06) return;
    float3 cover = float3(0.115, 0.325, 0.47);
    float3 paper = float3(1.0, 0.951, 0.807);
    float3 gold = float3(1.0, 0.70, 0.32);
    float phase = fract(time * 0.153);
    float turn = smoothstep(0.735, 0.975, phase);
    float angle = 0.04 * sin(time * 1.5) + 0.06 * sin(turn * 3.141593);
    float3 vertical = float3(-sin(angle), cos(angle), 0);
    float3 horizontal = float3(cos(angle), sin(angle), 0);
    float3 spine = float3(0, ground + 0.272 + 0.025 * sin(time * 1.8), 0.966);
    float tall = clamp(eyeY - spine.y - 0.22, 0.145, 0.238);
    float3 up = normalize(vertical - float3(0, 0, 0.28));
    for (int i = 0; i < 2; i++) {
        float signX = i == 0 ? -1.0 : 1.0;
        float3 across = normalize(signX * horizontal - float3(0, 0, 0.43) + vertical * 0.125);
        float3 n = towardCamera(across, up);
        float3 center = spine + across * 0.362;
        // Tjocka, gulnade blad ovanför de blå pärmarna.
        float3 block = center - n * 0.105 + up * 0.089;
        slab(hit, t, block, across, up, float3(0.333, tall + 0.015, 0.078), 0.023, paper, 0.08);
        float3 page = block + 0.044 * up - 0.050 * n;
        slab(hit, t, page, across, up, float3(0.313, tall, 0.025), 0.015, paper * 1.15, 0.1);
        slab(hit, t, center, across, up, float3(0.36, tall, 0.032), 0.031, cover, 0.19);
        float3 p = onPlane(t.q, center + n * 0.036, across, up);
        float border = abs(rbox(p.xy, float2(0.296, tall - 0.056), 0.034)) - 0.011;
        offer(hit, p.z, coverage(border, t.aa) * 0.65, gold);
        if (i == 1) {
            float star = abs(p.x) * 0.72 + abs(p.y) * 0.95 - 0.064;
            offer(hit, p.z + 0.01, coverage(star, t.aa), gold);
        }
    }
    rod(hit, t, spine - up * tall, spine + up * tall, 0.049, cover * 0.82, 0.54);
    for (int i = -1; i <= 1; i += 2) {
        float3 band = spine + up * (float(i) * tall * 0.68) + float3(0, 0, 0.046);
        rod(hit, t, band - horizontal * 0.035, band + horizontal * 0.035, 0.018, gold, 0.32);
    }
    float3 ribbon = spine - horizontal * 0.165 + up * (tall + 0.055) - float3(0, 0, 0.054);
    rod(hit, t, ribbon, ribbon - 0.205 * up + float3(-0.015, 0, 0.09), 0.034, float3(0.95, 0.26, 0.16), 0.25);
    if (turn > 0.0 && turn < 1.0) {
        float a = turn * 3.141593;
        float3 across = cos(a) * horizontal + sin(a) * normalize(vertical * 0.5 - float3(0, 0, 1));
        float3 pivot = spine - float3(0, 0, 0.14) + up * 0.111;
        panel(hit, t, pivot + across * 0.321, across, up, float2(0.32, tall), 0.026, paper, 0.1);
    }
}

static float3 cupPosition(float time, float ground, float eyeY) {
    float sip = sipAt(time);
    float h = max(ground + 0.465, eyeY - 0.444);
    return float3(mix(-0.88, -0.044, sip), mix(ground + 0.233, h, sip), 0.87);
}
static void cocoa(thread Surface &hit, Toy t, float time, float ground, float eyeY) {
    float3 cup = cupPosition(time, ground, eyeY);
    float sip = sipAt(time);
    float roll = -0.30 * sip;
    float2 p = spun(t.q - cup.xy, roll);
    if (p.y > 0.205 && p.y < 0.87 && abs(p.x) < 0.25 && sip < 0.98) {
        float steam = 0.0;
        for (int i = 0; i < 2; i++) {
            float age = fract(time * 0.46 + float(i) * 0.50);
            float h = p.y - (0.25 + 0.46 * age);
            float x = p.x + 0.059 * sin(p.y * 13.0 - time * 2.4) + (float(i) - 0.5) * 0.13;
            float2 q = float2(x / (0.032 + age * 0.047), h / 0.174);
            steam += exp(-dot(q, q)) * (1.0 - age) * smoothstep(0.0, 0.12, age);
        }
        offer(hit, cup.z, saturate(steam) * (1.0 - sip) * 0.80, float3(1.0, 0.96, 0.91));
    }
    if (abs(p.y) > 0.37 || abs(p.x) > 0.55) return;
    float3 glaze = float3(0.98, 0.54, 0.26);
    float3 porcelain = float3(1.0, 0.95, 0.82);
    // Örat med rund profil. Hålet visar molnet eller sanden bakom.
    float2 ear = p - float2(-0.257, 0.022);
    float ring = length(ear) - 0.136;
    float relief = sqrt(max(0.0, 0.045 * 0.045 - ring * ring));
    float3 n = normalize(float3(ear * ring / max(0.01, length(ear)), relief + 0.0001));
    offer(hit, cup.z + relief, coverage(abs(ring) - 0.046, t.aa), painted(t, n, glaze, 0.62));
    float height = 0.19;
    float width = 0.238 + p.y * 0.11;
    float slope = 0.32 - 0.14 * sip;
    float x = clamp(p.x / width, -1.0, 1.0);
    float z = sqrt(max(0.0, 1.0 - x * x));
    float base = -height - z * 0.05;
    float rim = height - z * slope * width;
    float d = max(abs(p.x) - width, max(base - p.y, p.y - rim));
    float3 paint = mix(glaze, porcelain, smoothstep(-0.012, 0.01, p.y - rim + 0.058));
    float2 spec = float2(x + 0.51, p.y * 1.9);
    float3 normal = normalize(float3(spun(float2(x, -0.065), -roll), z));
    float3 side = painted(t, normal, paint, 0.44) + t.sun * 0.23 * pointLight(spec * float2(3.0, 0.62), 3.7);
    offer(hit, cup.z + z * width, coverage(d, t.aa), side);
    float2 top = (p - float2(0, height)) / float2(1.0, slope);
    float edge = length(top);
    float3 coffee = mix(float3(0.22, 0.077, 0.035), float3(0.72, 0.37, 0.13), smoothstep(0.14, 0.25, edge));
    coffee += pointLight(top - float2(-0.07, 0.014), 11.0) * t.sun * 0.44;
    float3 cap = mix(coffee, porcelain, smoothstep(0.208, 0.231, edge));
    offer(hit, cup.z + 0.286, coverage(edge - 0.258, t.aa / slope), cap * (1.06 - t.night * 0.32));
}
static void soap(thread Surface &hit, Toy t, float time, float eyeY) {
    if (t.q.x < 0.25 || t.q.y < eyeY - 0.76) return;
    float3 wand = float3(0.68 + 0.047 * sin(time * 1.7), eyeY - 0.24 + 0.04 * sin(time * 2.2), 0.82);
    float3 blue = float3(0.13, 0.73, 0.79);
    rod(hit, t, wand + float3(-0.043, -0.115, 0), wand + float3(-0.18, -0.436, 0), 0.046, blue, 0.24);
    float2 p = (t.q - wand.xy) * float2(1.12, 1);
    float ring = length(p) - 0.139;
    float3 n = normalize(float3(p * ring * 7.0, sqrt(max(0.00001, 0.031 * 0.031 - ring * ring))));
    offer(hit, wand.z, coverage(abs(ring) - 0.032, t.aa), painted(t, n, blue, 0.54));
    for (int i = 0; i < 4; i++) {
        float k = float(i);
        float age = fract(time * 0.18 + k * 0.25);
        float2 at = wand.xy + float2(age * 0.75 + 0.18 * sin(age * 12.0 + k) * sin(age * 3.141593), 1.58 * age);
        float r = (0.164 + 0.054 * cos(4.21 * k)) * (0.59 + 0.41 * smoothstep(0.0, 0.18, age));
        float2 local = (t.q - at) / r;
        float len = length(local);
        if (len > 1.4) continue;
        float fade = smoothstep(0.0, 0.072, age) * (1.0 - smoothstep(0.79, 0.95, age));
        float fresnel = 1.0 - sqrt(saturate(1.0 - dot(local, local)));
        float3 tint = 0.72 + 0.28 * cos(float3(0.1, 2.2, 4.2) + 2.7 * local.y + 3.5 * fresnel + time);
        float sun = 1.1 * pointLight(local - float2(-0.38, 0.46), 3.74) + 0.65 * pointLight(local - float2(0.44, -0.50), 5.2);
        float film = 0.15 + 0.67 * smoothstep(0.63, 0.96, len) + sun;
        offer(hit, 0.94 + k * 0.037, fade * coverage((len - 1.0) * r, t.aa) * saturate(film), tint + sun * 0.62);
    }
}

static float2 headSize(constant Figure &f) {
    float2 size = float2(f.C.x, f.D.x + f.C.y);
    for (int i = 0; i < 7; i++) {
        float4 puff = f.L[i];
        size = max(size, float2(abs(puff.x), puff.y) + puff.w);
    }
    return size;
}
static void headphones(thread Surface &hit, Toy t, constant Figure &f) {
    float2 shape = headSize(f);
    float ear = f.P.y - 0.045;
    float width = shape.x + 0.022;
    float height = shape.y + 0.073 - ear;
    float3 ink = float3(0.115, 0.144, 0.23);
    float3 foam = float3(0.255, 0.282, 0.36);
    float3 enamel = float3(0.94, 0.39, 0.24);
    if (t.q.y > ear - 0.18) {
        float3 prev = worldAt(float3(-width, ear, 0.05), f);
        // Bygeln går bakom huvudets övre del. Samma vridning som molnet och kåporna.
        for (int i = 1; i <= 14; i++) {
            float a = float(i) * (3.141593 / 14.0);
            float3 next = worldAt(float3(-cos(a) * width, ear + sin(a) * height, 0.05 - 0.21 * sin(a)), f);
            if (t.q.x >= min(prev.x, next.x) - 0.13 && t.q.x <= max(prev.x, next.x) + 0.13) {
                rod(hit, t, prev, next, 0.067, ink, 0.53);
                if (i == 1 || i == 14) rod(hit, t, prev, next, 0.071, float3(0.89, 0.65, 0.40), 0.78);
            }
            prev = next;
        }
    }
    for (int i = -1; i <= 1; i += 2) {
        float s = float(i);
        float3 pad = worldAt(float3(s * (width - 0.10), ear, 0.24), f);
        if (abs(t.q.x - pad.x) > 0.54 || abs(t.q.y - pad.y) > 0.47) continue;
        float3 outer = worldAt(float3(s * (width + 0.045), ear, 0.23), f);
        float3 top = worldAt(float3(s * width, ear + 0.24, 0.092), f);
        float3 bottom = worldAt(float3(s * width, ear - 0.14, 0.092), f);
        rod(hit, t, bottom, top, 0.12, ink, 0.42);
        bead(hit, t, pad, float3(0.151, 0.343, 0.36), foam, 0.19);
        bead(hit, t, outer, float3(0.182, 0.303, 0.37), ink, 0.5);
        bead(hit, t, outer + float3(s * 0.047, 0, 0.058), float3(0.155, 0.263, 0.347), enamel, 0.54);
        float3 rail = outer + float3(s * 0.062, 0, 0.407);
        rod(hit, t, rail - float3(0, 0.065, 0), rail + float3(0, 0.065, 0), 0.025, float3(1.0, 0.82, 0.55), 0.45);
    }
}
static void shades(thread Surface &hit, Toy t, constant Figure &f, float time) {
    float2 anchor = f.P.xy;
    float s = f.D.z;
    float offset = max(f.P.z, 0.259 * s) + 0.034;
    float2 lens = float2(min(0.263 * s, offset - 0.032), 0.222 * s);
    float glassZ = 0.83;
    float3 ink = float3(0.070, 0.072, 0.103);
    float3 brass = float3(0.98, 0.72, 0.46);
    float3 bridge = worldAt(float3(anchor + float2(0, lens.y * 0.30), glassZ + 0.012), f);
    float2 size = headSize(f);
    for (int i = -1; i <= 1; i += 2) {
        float side = float(i);
        float3 center = worldAt(float3(anchor + float2(side * offset, side * f.P.w), glassZ), f);
        float3 right = normalize(worldAt(float3(anchor + float2(side * offset + 0.10, side * f.P.w + 0.10 * f.P.w * 1.5), glassZ - side * 0.017), f) - center);
        float3 up = normalize(worldAt(float3(anchor + float2(side * offset, side * f.P.w + 0.10), glassZ), f) - center);
        float3 pin = center + right * side * (lens.x - 0.015) + up * 0.079;
        float3 ear = worldAt(float3(side * (size.x - 0.12), f.P.y + 0.064, 0.085), f);
        rod(hit, t, pin, ear, 0.042, ink, 0.40);
        rod(hit, t, bridge, center - side * right * lens.x * 0.74 + up * 0.023, 0.045, ink, 0.38);
        float3 st = onPlane(t.q, center, right, up);
        float2 uv = st.xy;
        uv.x *= 1.0 - 0.30 * uv.y;
        float d = rbox(uv, lens, lens.y * 0.60 - 0.095 * uv.y);
        if (d > t.aa) continue;
        float2 p = uv / lens;
        float tilt = (p.x + side) * 0.057 + 0.032 * sin(time * 0.92);
        float y = p.y + tilt;
        float line = smoothstep(-0.15, 0.075, y);
        float3 sea = mix(float3(0.055, 0.131, 0.25), float3(0.12, 0.42, 0.56), saturate((y + 0.63) * 1.95));
        float3 sky = mix(float3(0.98, 0.55, 0.34), float3(0.17, 0.22, 0.42), smoothstep(0.0, 0.61, y));
        float3 glass = mix(sea, sky, line);
        glass = mix(glass, glass * float3(0.42, 0.55, 0.87), t.night);
        glass += pointLight(float2(p.x + 0.36, y - 0.11), 4.7) * t.sun * 0.59;
        float highlight = exp(-abs(p.x - 0.45 * p.y + 0.43) * 8.0) * smoothstep(-0.56, 0.78, p.y);
        glass += t.sky * highlight * 0.54;
        float3 rim = painted(t, normalize(float3(p * 0.72, 0.56)), ink, 0.36);
        float3 color = mix(glass, rim, smoothstep(-0.067, -0.035, d));
        color += 0.12 * t.sky * smoothstep(0.74, 0.97, p.y);
        offer(hit, st.z + 0.049, coverage(d, t.aa), color);
        bead(hit, t, pin + float3(0, 0, 0.061), float3(0.026), brass, 0.35);
    }
}

static float ellipseShadow(float2 p, float2 size) {
    float2 k = p / size;
    return exp(-dot(k, k));
}
static float objectShadow(int prop, float2 q, float time) {
    if (prop == 2) {
        float h = bounceAt(time);
        float2 delta = q - float2(ballX(time) - 0.13 * h, 0.065 - 0.062 * h);
        return (0.68 - 0.55 * h) * ellipseShadow(delta, float2(0.315, 0.087) * (1.0 + 0.61 * h));
    }
    if (prop == 1 || prop == 3) {
        float2 d = q - float2(-0.02, 0.028);
        d.y += d.x * 0.041;
        return (prop == 1 ? 0.38 : 0.68) * ellipseShadow(d, float2(0.65, 0.11));
    }
    if (prop == 4) {
        float a = 0.26 * ellipseShadow(q - float2(0.97, 0.07), float2(0.48, 0.10));
        for (int i = -1; i <= 1; i++) {
            float2 foot = i == 0 ? float2(1.035, 0.03) : float2(0.99 + float(i) * 0.34, 0.10);
            a += 0.32 * ellipseShadow(q - foot, float2(0.115, 0.048));
        }
        return a;
    }
    if (prop == 5) {
        float sip = sipAt(time);
        float2 delta = q - float2(mix(-0.88, -0.044, sip), 0.089);
        return (0.66 - 0.49 * sip) * ellipseShadow(delta, float2(0.29, 0.09) * (1.0 + 0.24 * sip));
    }
    return 0.0;
}

static Surface objectAt(Toy t, constant Figure &f, int prop, float time, float ground, float3 eye) {
    Surface hit = { -3.0, 0.0, float3(0) };
    switch (prop) {
        case 1: storybook(hit, t, time, ground, eye.y); break;
        case 2: beachBall(hit, t, time, ground); break;
        case 3: notebook(hit, t, time, ground, eye.y); break;
        case 4: spyglass(hit, t, time, eye, ground); break;
        case 5: cocoa(hit, t, time, ground, eye.y); break;
        case 6: headphones(hit, t, f); break;
        case 7: shades(hit, t, f, time); break;
        case 8: soap(hit, t, time, eye.y); break;
    }
    return hit;
}
"""
