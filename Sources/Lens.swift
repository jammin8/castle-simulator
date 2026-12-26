import AppKit
import Metal
import QuartzCore
import SceneKit
import simd

private let lensShader = """
#include <metal_stdlib>
using namespace metal;

struct Corner { float4 position [[attribute(0)]]; };
struct Ray { float4 position [[position]]; float2 uv; };
struct Knobs {
    float4 lensTone;
    float4 lensGlow;
    float4 lensShade;
    float4 lensFocus;
    float4 lensFinish;
    float4 lensView;
    float4 lensMeter;
    float4 lensAir;
    float4 lensMove;
    float4x4 lensPast;
};
static Knobs load(texture2d<float> t) {
    Knobs k;
    k.lensTone = t.read(uint2(0, 0));
    k.lensGlow = t.read(uint2(1, 0));
    k.lensShade = t.read(uint2(2, 0));
    k.lensFocus = t.read(uint2(3, 0));
    k.lensFinish = t.read(uint2(4, 0));
    k.lensView = t.read(uint2(5, 0));
    k.lensMeter = t.read(uint2(6, 0));
    k.lensAir = t.read(uint2(7, 0));
    k.lensMove = t.read(uint2(8, 0));
    k.lensPast = float4x4(t.read(uint2(9, 0)), t.read(uint2(10, 0)), t.read(uint2(11, 0)), t.read(uint2(12, 0)));
    return k;
}
constexpr sampler smooth(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler crisp(coord::normalized, address::clamp_to_edge, filter::nearest);

static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

static float reach(float d, float4 view) { return view.x * view.y / (view.x + d * (view.y - view.x)); }

static float speckle(float2 p) { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }

static float coarse(float2 p) {
    uint2 q = uint2(int2(floor(p)) + 32768);
    uint n = q.x * 1597334677u ^ q.y * 3812015801u;
    n = (n ^ (n >> 15)) * 2246822519u;
    return float((n ^ (n >> 13)) & 0xffffu) / 65535.0;
}

vertex Ray lensVertex(Corner v [[stage_in]]) {
    Ray r;
    r.position = float4(v.position.xy, 0.0, 1.0);
    r.uv = float2(v.position.x * 0.5 + 0.5, 0.5 - v.position.y * 0.5);
    return r;
}

struct Beam {
    float4 position [[position]];
    float2 uv;
    float4 k0 [[flat]];
    float4 k1 [[flat]];
    float4 k2 [[flat]];
    float4 k3 [[flat]];
    float4 k4 [[flat]];
    float4 k5 [[flat]];
    float4 k6 [[flat]];
    float4 k7 [[flat]];
    float4 k8 [[flat]];
    float4 k9 [[flat]];
    float4 k10 [[flat]];
    float4 k11 [[flat]];
    float4 k12 [[flat]];
};
vertex Beam lensCarry(Corner v [[stage_in]], texture2d<float> lensKnobs [[texture(9)]]) {
    Beam r;
    r.position = float4(v.position.xy, 0.0, 1.0);
    r.uv = float2(v.position.x * 0.5 + 0.5, 0.5 - v.position.y * 0.5);
    r.k0 = lensKnobs.read(uint2(0, 0));
    r.k1 = lensKnobs.read(uint2(1, 0));
    r.k2 = lensKnobs.read(uint2(2, 0));
    r.k3 = lensKnobs.read(uint2(3, 0));
    r.k4 = lensKnobs.read(uint2(4, 0));
    r.k5 = lensKnobs.read(uint2(5, 0));
    r.k6 = lensKnobs.read(uint2(6, 0));
    r.k7 = lensKnobs.read(uint2(7, 0));
    r.k8 = lensKnobs.read(uint2(8, 0));
    r.k9 = lensKnobs.read(uint2(9, 0));
    r.k10 = lensKnobs.read(uint2(10, 0));
    r.k11 = lensKnobs.read(uint2(11, 0));
    r.k12 = lensKnobs.read(uint2(12, 0));
    return r;
}
static Knobs load(Beam r) {
    Knobs k;
    k.lensTone = r.k0;
    k.lensGlow = r.k1;
    k.lensShade = r.k2;
    k.lensFocus = r.k3;
    k.lensFinish = r.k4;
    k.lensView = r.k5;
    k.lensMeter = r.k6;
    k.lensAir = r.k7;
    k.lensMove = r.k8;
    k.lensPast = float4x4(r.k9, r.k10, r.k11, r.k12);
    return k;
}

fragment float4 lensBright(Beam r [[stage_in]], texture2d<float> lensScene [[texture(0)]], texture2d<float> lensMemory [[texture(1)]], depth2d<float> lensDepth [[texture(2)]]) {
    Knobs k = load(r);
    float dimmest = mix(0.0001, 0.016, smoothstep(40.0, 110.0, reach(lensDepth.sample(crisp, r.uv), k.lensView)));
    float2 step = 1.0 / float2(lensScene.get_width(), lensScene.get_height());
    float gain = max(lensMemory.sample(crisp, float2(0.5)).r, 0.05) * k.lensTone.x;
    float3 sum = 0.0;
    float weight = 0.0, level = 0.0;
    for (int i = 0; i < 4; ++i) {
        float2 o = float2(i & 1 ? 1.0 : -1.0, i & 2 ? 1.0 : -1.0);
        float3 c = min(max(lensScene.sample(smooth, r.uv + o * step).rgb, 0.0), 64.0);
        float l = luma(c);
        level += log2(clamp(l, dimmest, 16.0));
        float w = 1.0 / (1.0 + l * gain);
        float peak = max(l, max(c.r, max(c.g, c.b)) * 0.6) * gain;
        sum += c * smoothstep(k.lensGlow.y, k.lensGlow.y * 2.6, peak) * w;
        weight += w;
    }
    return float4(sum / weight, level * 0.25);
}

fragment float4 lensDown(Ray r [[stage_in]], texture2d<float> lensSource [[texture(0)]]) {
    float2 step = 1.0 / float2(lensSource.get_width(), lensSource.get_height());
    float4 c = lensSource.sample(smooth, r.uv) * 4.0;
    c += lensSource.sample(smooth, r.uv + step * float2(1, 1));
    c += lensSource.sample(smooth, r.uv + step * float2(-1, 1));
    c += lensSource.sample(smooth, r.uv + step * float2(1, -1));
    c += lensSource.sample(smooth, r.uv + step * float2(-1, -1));
    return c * 0.125;
}

fragment float4 lensUp(Ray r [[stage_in]], texture2d<float> lensSource [[texture(0)]], texture2d<float> lensFine [[texture(1)]]) {
    float2 step = 1.0 / float2(lensSource.get_width(), lensSource.get_height());
    float3 c = 0.0;
    for (int i = 0; i < 4; ++i) {
        float2 o = float2(i & 1 ? 1.0 : -1.0, i & 2 ? 1.0 : -1.0);
        c += lensSource.sample(smooth, r.uv + o * step * 0.5).rgb * 2.0;
        c += lensSource.sample(smooth, r.uv + (i & 1 ? float2(o.y, 0.0) : float2(0.0, o.y)) * step).rgb;
    }
    return float4(lensFine.sample(smooth, r.uv).rgb * 0.55 + c / 12.0 * 0.75, 1.0);
}

fragment float4 lensAdapt(Beam r [[stage_in]], texture2d<float> lensSource [[texture(0)]], texture2d<float> lensMemory [[texture(1)]]) {
    Knobs k = load(r);
    float sum = 0.0, weight = 0.0;
    for (int y = 0; y < 10; ++y)
        for (int x = 0; x < 14; ++x) {
            float2 p = (float2(x, y) + 0.5) / float2(14.0, 10.0);
            float2 q = p - float2(0.5, 0.55);
            float w = exp(-dot(q, q) * 3.0);
            sum += lensSource.sample(smooth, p).a * w;
            weight += w;
        }
    float level = exp2(sum / weight);
    float wanted = level < 0.016 ? pow(0.016 / level, 0.75) : level > 0.1 ? sqrt(0.1 / level) : 1.0;
    float goal = log2(clamp(wanted, k.lensMeter.z, k.lensMeter.w));
    float held = lensMemory.sample(crisp, float2(0.5)).r;
    if (!(held > 0.01) || k.lensMeter.y > 2.5) return float4(exp2(goal));
    if (k.lensMeter.y > 1.5) return float4(exp2(goal - clamp(goal, -1.0, 1.0)));
    if (k.lensMeter.y < 0.5) return float4(held);
    float now = log2(held), move = (goal - now) * (1.0 - exp(-k.lensMeter.x / (goal < now ? 0.4 : 1.0)));
    return float4(exp2(now + min(move, k.lensMeter.x)));
}

fragment float4 lensKeep(Ray r [[stage_in]], texture2d<float> lensSource [[texture(0)]]) {
    return lensSource.sample(crisp, float2(0.5));
}

static float3 spot(float2 uv, float z, float4 view) { return float3((uv * 2.0 - 1.0) * view.zw * z, z); }

fragment float4 lensOcclude(Beam r [[stage_in]], depth2d<float> lensDepth [[texture(0)]]) {
    Knobs k = load(r);
    float2 size = float2(lensDepth.get_width(), lensDepth.get_height());
    float2 t = 1.0 / size;
    float2 here = (floor(r.position.xy) * 2.0 + 0.5) * t;
    float z = reach(lensDepth.sample(crisp, here), k.lensView);
    if (k.lensShade.x <= 0.0 || z > k.lensShade.w) return float4(1.0, z, 0.0, 1.0);
    float radius = k.lensShade.y;
    float span = min(radius / (z * k.lensView.w) * 0.5 * size.y, 72.0);
    if (span < 1.5) return float4(1.0, z, 0.0, 1.0);
    float3 p = spot(here, z, k.lensView);
    float zl = reach(lensDepth.sample(crisp, here - float2(t.x, 0)), k.lensView);
    float zr = reach(lensDepth.sample(crisp, here + float2(t.x, 0)), k.lensView);
    float zu = reach(lensDepth.sample(crisp, here - float2(0, t.y)), k.lensView);
    float zd = reach(lensDepth.sample(crisp, here + float2(0, t.y)), k.lensView);
    float3 dx = abs(zl - z) < abs(zr - z) ? p - spot(here - float2(t.x, 0), zl, k.lensView) : spot(here + float2(t.x, 0), zr, k.lensView) - p;
    float3 dy = abs(zu - z) < abs(zd - z) ? p - spot(here - float2(0, t.y), zu, k.lensView) : spot(here + float2(0, t.y), zd, k.lensView) - p;
    float3 n = normalize(cross(dx, dy));
    if (n.z > 0.0) n = -n;
    float turn = speckle(floor(r.position.xy)) * 6.2831853;
    float sum = 0.0;
    for (int i = 0; i < 8; ++i) {
        float a = (float(i) + 0.5) / 8.0;
        float angle = turn + float(i) * 2.3999632;
        float2 uv = here + float2(cos(angle), sin(angle)) * max(a * span, 1.5) * t;
        uv = (floor(uv * size) + 0.5) * t;
        float3 v = spot(uv, reach(lensDepth.sample(crisp, uv), k.lensView), k.lensView) - p;
        float d = dot(v, v);
        float fall = max(0.0, 1.0 - d / (radius * radius));
        sum += fall * fall * max(0.0, dot(v, n) - 0.012 - z * 0.0012) / sqrt(d + 0.0004);
    }
    float fade = smoothstep(1.5, 5.0, span) * (1.0 - smoothstep(k.lensShade.w * 0.55, k.lensShade.w, z));
    return float4(saturate(1.0 - sum * 0.25 * k.lensShade.x * fade), z, 0.0, 1.0);
}

fragment float4 lensSoften(Beam r [[stage_in]], texture2d<float> lensSource [[texture(0)]]) {
    Knobs k = load(r);
    float2 t = 1.0 / float2(lensSource.get_width(), lensSource.get_height());
    float2 c = lensSource.sample(crisp, r.uv).rg;
    if (k.lensShade.x <= 0.0) return float4(1.0);
    float sum = c.x, weight = 1.0;
    for (int i = 0; i < 8; ++i) {
        int j = i < 4 ? i : i + 1;
        float2 o = float2(j % 3 - 1, j / 3 - 1) * 1.5;
        float2 s = lensSource.sample(smooth, r.uv + o * t).rg;
        float w = max(0.0, 1.0 - abs(s.y - c.y) / (0.08 + c.y * 0.012));
        sum += s.x * w;
        weight += w;
    }
    return float4(sum / weight);
}

static float circle(float z, float4 focus, float high) {
    return min(focus.y * high * max(0.0, abs(z - focus.x) - focus.w) / z, focus.z);
}

fragment float4 lensDrift(Beam r [[stage_in]], texture2d<float> lensKnobs [[texture(9)]], depth2d<float> lensDepth [[texture(0)]]) {
    Knobs k = load(r);
    int count = int(k.lensMove.x);
    if (count == 0) return 0.0;
    float2 size = float2(lensDepth.get_width(), lensDepth.get_height());
    float z = reach(lensDepth.sample(crisp, (floor(r.position.xy) * 4.0 + 1.5) / size), k.lensView);
    float3 p = spot(r.uv, z, k.lensView) * float3(1.0, -1.0, -1.0);
    float best = 1.0;
    float3 pace = 0.0;
    for (int i = 0; i < count; ++i) {
        uint n = 13 + uint(i) * 4;
        float4 at = lensKnobs.read(uint2(n, 0));
        float3 span = lensKnobs.read(uint2(n + 3, 0)).xyz, to = p - at.xyz;
        float3 off = to - span * saturate(dot(to, span) / max(1e-4, dot(span, span)));
        float near = length(off) / at.w;
        if (near < best) {
            best = near;
            pace = lensKnobs.read(uint2(n + 1, 0)).xyz + cross(lensKnobs.read(uint2(n + 2, 0)).xyz, to);
        }
    }
    if (best >= 1.0) return float4(0.0, 0.0, z, 0.0);
    float3 was = p - pace * k.lensMove.y;
    float2 before = float2(was.x, -was.y) / (max(-was.z, 0.1) * k.lensView.zw) * 0.5 + 0.5;
    float2 move = (r.uv - before) * size;
    move *= min(1.0, k.lensMove.z / max(length(move), 1e-3));
    return float4(move, z, 1.0);
}

fragment float4 lensTile(Beam r [[stage_in]], texture2d<float> lensSource [[texture(0)]]) {
    Knobs k = load(r);
    if (k.lensMove.x < 0.5) return 0.0;
    float2 t = 1.0 / float2(lensSource.get_width(), lensSource.get_height());
    float2 top = 0.0;
    float most = 0.0;
    for (int y = -5; y <= 5; ++y)
        for (int x = -5; x <= 5; ++x) {
            float2 v = lensSource.sample(crisp, r.uv + float2(x, y) * 1.6 * t).xy;
            float l = dot(v, v);
            if (l > most) { most = l; top = v; }
        }
    return float4(top, 0.0, 0.0);
}

fragment float4 lensPrime(Beam r [[stage_in]], texture2d<float> lensScene [[texture(0)]], depth2d<float> lensDepth [[texture(1)]]) {
    float4 focus = r.k3;
    if (focus.y <= 0.0) return 0.0;
    float2 size = float2(lensScene.get_width(), lensScene.get_height());
    float z = reach(lensDepth.sample(crisp, (floor(r.position.xy) * 2.0 + 0.5) / size), r.k5);
    float c = circle(z, focus, size.y);
    return float4(clamp(lensScene.sample(smooth, r.uv).rgb, 0.0, 24.0), z < focus.x ? -c : c);
}

fragment float4 lensSpread(Beam r [[stage_in]], texture2d<float> lensSource [[texture(0)]]) {
    float4 focus = r.k3;
    if (focus.y <= 0.0) return 0.0;
    float2 t = 0.5 / float2(lensSource.get_width(), lensSource.get_height());
    float most = 0.0, span = 8.0 + focus.z;
    for (int y = 0; y < 9; ++y)
        for (int x = 0; x < 9; ++x)
            most = max(most, abs(lensSource.sample(crisp, r.uv + (float2(x, y) / 4.0 - 1.0) * span * t).a));
    return float4(most, 0.0, 0.0, 0.0);
}

fragment float4 lensBlur(Beam r [[stage_in]], texture2d<float> lensSource [[texture(0)]], texture2d<float> lensWide [[texture(1)]]) {
    float4 focus = r.k3;
    if (focus.y <= 0.0) return 0.0;
    float span = min(focus.z, lensWide.sample(crisp, r.uv).r + 0.5);
    if (span < 1.3) return 0.0;
    float2 size = float2(lensSource.get_width(), lensSource.get_height()), t = 0.5 / size;
    float2 lean = (r.uv - 0.5) * float2(size.x / size.y, 1.0) * 0.62;
    float4 mine = lensSource.sample(crisp, r.uv);
    float own = abs(mine.a), weight = 1.0, front = 0.0;
    float3 sum = mine.rgb;
    int count = int(clamp(span * 1.6, 8.0, 16.0));
    float angle = speckle(r.position.xy) * 6.2831853;
    float2 way = float2(cos(angle), sin(angle));
    const float2x2 spin = float2x2(float2(-0.7373688, 0.6754903), float2(-0.6754903, -0.7373688));
    for (int i = 0; i < count; ++i) {
        float part = sqrt((float(i) + 0.5) / float(count)), a = part * span;
        float4 c = lensSource.sample(crisp, r.uv + way * a * t);
        float w = smoothstep(1.12, 0.92, length(way * part + lean)) * saturate((c.a < 0.0 ? -c.a : min(c.a, own + 0.5)) - a + 1.0);
        sum += c.rgb * w;
        weight += w;
        if (c.a < 0.0) front += w;
        way = spin * way;
    }
    return float4(sum / weight, max(smoothstep(0.8, 2.6, own), saturate(front / (float(count) * 0.41))));
}

static float3 curve(float3 v, float white, float soft) {
    float3 toe = v * v * 1.01 / (v + soft);
    float knee = 0.5, room = 1.0 - knee, w = (white - knee) / room;
    float3 x = max(0.0, toe - knee) / room;
    return min(toe, knee) + room * min(1.0, x * (1.0 + x / (w * w)) / (1.0 + x));
}

static float3 film(float3 c, float peak, float onset, float white, float fire, float soft) {
    float m = max(max(c.r, max(c.g, c.b)), 1e-5);
    float3 even = c / m * curve(float3(m), white, soft).x;
    float3 kept = mix(even, curve(c, white, soft), 0.46);
    kept = mix(kept, curve(c, min(white, 6.0), soft), fire * smoothstep(2.5, 7.0, m));
    float bright = max(0.0, peak - 1.0) * fire;
    if (bright > 0.001) {
        float add = bright * (1.0 - exp(-max(0.0, m - onset) * 0.3 / bright));
        kept *= 1.0 + add;
    }
    return max(kept, 0.0);
}

fragment float4 lensFinal(Beam r [[stage_in]], texture2d<float> lensScene [[texture(0)]], depth2d<float> lensDepth [[texture(1)]],
                          texture2d<float> lensGlowMap [[texture(2)]], texture2d<float> lensShadeMap [[texture(3)]],
                          texture2d<float> lensBlurMap [[texture(4)]], texture2d<float> lensMemory [[texture(5)]]
#ifdef LENS_MOVERS
                          , texture2d<float> lensDriftMap [[texture(6)]], texture2d<float> lensTileMap [[texture(7)]]
#endif
                          ) {
    Knobs k = load(r);
    float2 size = float2(lensScene.get_width(), lensScene.get_height());
    float noise = speckle(r.position.xy + k.lensFinish.w * float2(47.0, 17.0));
    float2 uv = r.uv;
    float wet = 0.0;
    if (k.lensAir.y > 0.0) {
        float heat = smoothstep(0.35, 2.2, luma(lensGlowMap.sample(smooth, uv + float2(0.0, 0.03)).rgb));
        if (heat > 0.01) {
            float2 h = uv * float2(size.x / size.y, 1.0) * 46.0 + float2(0.0, k.lensAir.z * 5.5);
            uv += float2(sin(h.y * 1.7 + sin(h.x * 1.3 + h.y * 0.6) * 1.6), 0.5 * sin(h.y * 2.3 + h.x)) * heat * k.lensAir.y / size;
        }
    }
    if (k.lensAir.x > 0.0) {
        float2 g = uv * float2(size.x / size.y, 1.0) * 5.0, cell = floor(g);
        float seed = coarse(cell + 11.0), turn = k.lensAir.z / (5.0 + 6.0 * seed) + seed * 7.0, life = fract(turn);
        float2 at = float2(coarse(cell + floor(turn) * 17.0 + 3.0), coarse(cell + floor(turn) * 23.0 + 5.0)) * 0.6 + 0.2;
        float wide = 0.07 + 0.09 * coarse(cell + floor(turn) * 31.0);
        if (coarse(cell + floor(turn) * 41.0) < k.lensAir.x * 0.4) {
            float2 d = fract(g) - at;
            float n = length(d) / wide;
            wet = (1.0 - smoothstep(0.55, 1.0, n)) * smoothstep(0.0, 0.03, life) * (1.0 - smoothstep(0.5, 1.0, life));
            uv -= d * float2(size.y / size.x, 1.0) * 0.2 * wet * n * 0.9;
        }
    }
    float4 raw = all(uv == r.uv) ? lensScene.sample(crisp, uv) : lensScene.sample(smooth, uv);
    float3 c = max(raw.rgb, 0.0);
    float fire = smoothstep(1.35, 1.9, raw.a);
    if (luma(c) > 1.2 && reach(lensDepth.sample(crisp, uv), k.lensView) > k.lensView.y * 0.95) fire = max(fire, smoothstep(1.2, 3.0, luma(c)));
    if (k.lensFinish.z > 0.0) {
        float z = reach(lensDepth.sample(crisp, uv), k.lensView);
        float4 past = k.lensPast * float4(spot(uv, z, k.lensView) * float3(1.0, -1.0, -1.0), 1.0);
        float2 before = float2(past.x, -past.y) / (max(-past.z, 0.1) * k.lensView.zw) * 0.5 + 0.5;
        float2 move = (uv - before) * k.lensFinish.z;
        float far = length(move * size);
        if (far > 1.0) {
            move *= min(1.0, 40.0 / far);
            for (int i = 0; i < 7; ++i) c += max(lensScene.sample(smooth, uv + move * ((float(i) + noise) / 7.0 - 0.5)).rgb, 0.0);
            c /= 8.0;
        }
    }
#ifdef LENS_MOVERS
    float2 tile = lensTileMap.sample(crisp, uv).xy;
    float sweep = length(tile);
    if (sweep > 1.0) {
        float4 mine = lensDriftMap.sample(crisp, uv);
        float hold = length(mine.xy), weight = 1.0 / max(1.0, hold);
        float3 sum = c * weight;
        for (int i = 0; i < 12; ++i) {
            float at = (float(i) + noise) / 12.0 - 0.5;
            float2 q = uv + tile * at / size;
            float4 other = lensDriftMap.sample(crisp, q);
            float gone = abs(at) * sweep, pace = length(other.xy);
            float front = saturate(1.0 + (mine.z - other.z) / (0.06 + mine.z * 0.01)), back = saturate(1.0 - (mine.z - other.z) / (0.06 + mine.z * 0.01));
            float w = front * saturate(1.0 + (pace * 0.5 - gone)) / max(1.0, pace) + back * saturate(1.0 + (hold * 0.5 - gone)) / max(1.0, hold);
            sum += max(lensScene.sample(smooth, q).rgb, 0.0) * w;
            weight += w;
        }
        c = sum / weight;
    }
#endif
    if (k.lensFocus.y > 0.0) {
        float4 soft = lensBlurMap.sample(smooth, uv);
        c = mix(c, soft.rgb, soft.a);
    }
    if (wet > 0.0) c = mix(c, lensGlowMap.sample(smooth, uv).rgb * 0.4 + c * 0.75, wet * 0.6);
    if (k.lensShade.x > 0.0) {
        float shade = lensShadeMap.sample(smooth, r.uv).r;
        c *= mix(shade, 1.0, smoothstep(0.5, 1.6, luma(c)));
    }
    float3 glow = lensGlowMap.sample(smooth, r.uv).rgb;
    c += glow * (k.lensGlow.x + k.lensGlow.w);
    float gain = lensMemory.sample(crisp, float2(0.5)).r;
    c *= (gain > 0.01 ? gain : 1.0) * k.lensTone.x;
    float2 q = (r.uv - 0.5) * float2(size.x / size.y, 1.0);
    float fall = 1.0 + dot(q, q) * k.lensFinish.y;
    c /= fall * fall;
    float open = smoothstep(0.0, 0.585, log2(max(gain, 1.0)));
    float mid = max(luma(c), 1e-5);
    c *= pow(clamp(mid / 0.16, mix(0.7, 1.3, open), 3.0), 0.16 * (1.0 - fire));
    c *= 1.0 + 1.2 * open * exp(-mid / 0.0045);
    c = film(c, k.lensTone.y, k.lensTone.z, k.lensGlow.z, fire, mix(0.0005, 0.0002, open));
    float l = luma(c);
    float vivid = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    c = max(mix(float3(l), c, 0.95 - 0.1 * smoothstep(0.35, 1.0, vivid) * (1.0 - fire)), 0.0);
    float2 cell = r.position.xy + k.lensFinish.w * float2(17.0, 29.0);
    float grit = (coarse(cell) * 0.6 + coarse(cell * 0.5) * 0.4) - 0.5;
    c *= 1.0 + grit * k.lensFinish.x / (0.2 + sqrt(l)) * saturate(1.3 - l);
    c = max(c + (noise - 0.5) / 255.0 * max(float3(0.0774), 2.2 * pow(max(c, 0.0), float3(0.545))) * smoothstep(0.0, 0.0002, c), 0.0);
    if (k.lensTone.w > 0.5) {
        c = float3(dot(c, float3(0.8224621, 0.1775380, 0.0)), dot(c, float3(0.0331941, 0.9668058, 0.0)), dot(c, float3(0.0170827, 0.0723974, 0.9105199)));
    }
    return float4(c, 1.0);
}
"""

final class Lens {
  struct Effects: OptionSet {
    let rawValue: Int
    static let exposure = Effects(rawValue: 1)
    static let bloom = Effects(rawValue: 2)
    static let shade = Effects(rawValue: 4)
    static let focus = Effects(rawValue: 8)
    static let motion = Effects(rawValue: 16)
    static let finish = Effects(rawValue: 32)
    static let all: Effects = [.exposure, .bloom, .shade, .focus, .motion, .finish]
  }

  private struct Jolt {
    let place: SIMD3<Float>
    let power: Float
    let time: Double
  }

  struct Mover {
    var at: SIMD3<Float>
    var velocity: SIMD3<Float>
    var radius: Float
    var spin = SIMD3<Float>.zero
    var reach = SIMD3<Float>.zero
  }

  struct Optics {
    var fieldOfView = 48.0
    var focal = 40.4
    var stop = 8.0
    var focus = 100.0
    var height = 1964.0
    var spread = 0.0
    var pixel: Double { 2 * tan(fieldOfView * .pi / 360) / height }
    func size(_ metres: Double, at depth: Double) -> Double { metres / max(0.01, depth * pixel) }
    func blur(at depth: Double) -> Double { 2 * spread * height * abs(depth - focus) / max(0.01, depth) }
    func finest(at depth: Double) -> Double { max(1, blur(at: depth) * 0.5) * depth * pixel }
  }

  static let most = 24
  static let streaks = false
  static var weavers: [(source: String, weave: ([String: Any]) -> [String: Any])] = []

  struct Guide {
    var lens = 48.0
    var tempo = 1.0
    var cuts = 0
    var sharp = SIMD3<Double>.zero
    var portrait = false
  }

  var guide: Guide?
  var effects = Effects.all
  var paper = exp2(LightScale.exposureEV) / LightScale.diffuseWhite
  private(set) var headroom = 1.0
  private(set) var optics = Optics()
  var report: ((Optics) -> Void)?
  var movers = [Mover]()
  var rain = 0.0
  var frozen = false
  var settled = false
  private var steady = 0.0
  var still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  private(set) var ready = false

  private let eye: SCNNode
  private weak var view: SCNView?
  private static let order = ["lensTone", "lensGlow", "lensShade", "lensFocus", "lensFinish", "lensView", "lensMeter", "lensAir", "lensMove"]
  private var technique: SCNTechnique?
  private(set) var panel: MTLTexture?
  private let chained: Bool
  private var glow: (() -> Double)?
  private var picture = CGSize(width: 3024, height: 1964)
  private var values = [SIMD4<Float>](repeating: .zero, count: 13 + most * 4)
  private var jolts = [Jolt]()
  private var base = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
  private var shaken: simd_quatf?
  private var past: simd_float4x4?
  private var focal = 0.0
  private var settle = 3
  private var woven = 0
  private var beat = 0
  private var span = 0.0
  private var soft = 0.0
  private var shots = 0
  private var clock = 0.0
  private var watcher: NSObjectProtocol?
  private var peak = 1.0
  private var asked = false

  init(eye: SCNNode, chained: Bool = true) {
    self.eye = eye
    self.chained = chained
    guard let camera = eye.camera, let device = MTLCreateSystemDefaultDevice() else { return }
    let chain = chained ? Lens.ready(device) : nil
    if chained && chain == nil { return }
    let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: values.count, height: 1, mipmapped: false)
    shape.usage = .shaderRead
    shape.storageMode = .shared
    guard let panel = device.makeTexture(descriptor: shape) else { return }
    self.panel = panel
    woven = Lens.weavers.count
    chain?.setValue(SCNMaterialProperty(contents: panel), forKey: "lensKnobs")
    technique = chain
    camera.wantsHDR = false
    camera.wantsDepthOfField = false
    camera.motionBlurIntensity = 0
    camera.screenSpaceAmbientOcclusionIntensity = 0
    if let chain { camera.technique = chain }
    ready = true
    watcher = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
      self?.still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    apply(focus: .zero, distance: 100, dt: 0, guided: false)
  }

  private static var spare: (count: Int, chain: SCNTechnique)?

  static func prepare() {
    guard let device = MTLCreateSystemDefaultDevice(), let made = chain(device) else { return }
    spare = (weavers.count, made)
  }

  private static func ready(_ device: MTLDevice) -> SCNTechnique? {
    defer { spare = nil }
    if let spare, spare.count == weavers.count { return spare.chain }
    return chain(device)
  }

  static func recipe() -> (source: String, plan: [String: Any]) {
    (([lensShader] + weavers.map { $0.source }).joined(separator: "\n"), weavers.reduce(plan()) { $1.weave($0) })
  }

  private static func chain(_ device: MTLDevice) -> SCNTechnique? {
    func build(_ extra: [(source: String, weave: ([String: Any]) -> [String: Any])]) -> SCNTechnique? {
      let source = ([lensShader] + extra.map { $0.source }).joined(separator: "\n")
      do {
        let library = try device.makeLibrary(source: source, options: nil)
        guard let chain = SCNTechnique(dictionary: extra.reduce(plan()) { $1.weave($0) }) else { return nil }
        chain.library = library
        return chain
      } catch {
        print("lens shader", error)
        return nil
      }
    }
    return build(weavers) ?? (weavers.isEmpty ? nil : build([]))
  }

  private func weave() {
    guard chained, woven != Lens.weavers.count, let panel, let device = MTLCreateSystemDefaultDevice() else { return }
    woven = Lens.weavers.count
    guard let chain = Lens.chain(device) else { return }
    chain.setValue(SCNMaterialProperty(contents: panel), forKey: "lensKnobs")
    technique = chain
    eye.camera?.technique = chain
    settle = 3
  }

  deinit { if let watcher { NSWorkspace.shared.notificationCenter.removeObserver(watcher) } }

  func present(headroom: @escaping () -> Double, size: CGSize) {
    view = nil
    glow = headroom
    picture = size
  }

  func present(on view: SCNView) {
    glow = nil
    self.view = view
    view.wantsLayer = true
    guard let layer = view.layer as? CAMetalLayer else { return }
    layer.pixelFormat = .rgba16Float
    layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
    asked = false
    follow(0)
  }

  func reset() {
    jolts.removeAll()
    restore()
    past = nil
    focal = 0
    settle = 3
    span = 0
    soft = 0
    movers.removeAll()
    guide = nil
  }

  func shake(at place: SIMD3<Float>, power: Float, time: Double) {
    guard power.isFinite, power > 0, time.isFinite else { return }
    jolts.append(Jolt(place: place, power: min(1, power), time: time))
    if jolts.count > 12 { jolts.removeFirst() }
  }

  func flash(_ time: Double) { steady = time + 0.5 }

  func place(_ pose: CameraPose) {
    restore()
    eye.simdPosition = SIMD3(Float(pose.eye.x), Float(pose.eye.y), Float(pose.eye.z))
    eye.simdOrientation = simd_quatf(angle: Float(pose.angle), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: Float(-pose.pitch), axis: SIMD3(1, 0, 0))
  }

  func update(_ pose: CameraPose, time: Double, dt: Double) {
    update(focus: SIMD3(Float(pose.x), Float(pose.rise), Float(pose.z)), distance: pose.distance, time: time, dt: dt)
  }

  func update(focus: SIMD3<Float>, distance: Double, time: Double, dt: Double) {
    let step = min(0.1, max(0, dt))
    let desk = EyeDesk.live.flatMap { $0.eye === eye ? $0 : nil }
    restore()
    base = desk?.steady ?? eye.simdOrientation
    let guided = guide != nil
    let worn: Double = eye.camera.map { Double($0.fieldOfView) } ?? 48
    var glass: Double = guide?.lens ?? desk?.pose.angle ?? worn
    if guided, focal > 1 { glass = 2 * atan(tan(glass * .pi / 360) * (1 - Lens.length(glass) / focal)) * 180 / .pi }
    var shiver = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    if desk == nil, let camera = eye.camera, abs(camera.fieldOfView - glass) > 0.001 { camera.fieldOfView = glass }
    jolts.removeAll { time - $0.time > 1.6 || $0.time - time > 1 }
    if !frozen { clock = time }
    let calm = still || frozen ? 0 : guided ? 1 : 1 - Lens.ramp(24, 40, distance)
    var trauma: Float = 0
    for j in jolts where time >= j.time {
      let near = 1 - Float(Lens.ramp(10, 40, Double(simd_distance(j.place, eye.simdPosition))))
      let age = Float(time - j.time)
      trauma += j.power * near * min(1, age / 0.05) * exp(-age * 3.2)
    }
    trauma = min(1, trauma) * Float(calm)
    if trauma > 0.004 {
      let size = trauma * trauma * 0.18 * Float.pi / 180
      let t = Float(time.truncatingRemainder(dividingBy: 1000))
      let yaw = Lens.waver(t, 0) * size * 0.62, pitch = Lens.waver(t, 11) * size * 0.72, roll = Lens.waver(t, 23) * size * 0.3
      let turn = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
      if desk == nil {
        eye.simdOrientation = base * turn
        shaken = eye.simdOrientation
      }
      shiver = turn
    }
    if let desk { desk.colour(tremor: shiver, breath: guided ? glass / desk.pose.angle : 1) }
    let target = guide.map { SIMD3<Float>($0.sharp) } ?? focus
    let here = eye.simdTransform
    apply(focus: target, distance: distance * tan(glass * .pi / 360) / tan(24 * .pi / 180), dt: step, guided: guided)
    past = here
  }

  private func restore() {
    if let written = shaken, simd_equal(written.vector, eye.simdOrientation.vector) { eye.simdOrientation = base }
    shaken = nil
  }

  private func follow(_ dt: Double) {
    if let glow {
      let limit = min(8, max(1, glow()))
      peak = limit
      headroom += (limit - headroom) * (limit < headroom ? min(1, dt * 14) : min(1, dt * 3))
      if abs(headroom - limit) < 0.002 { headroom = limit }
      return
    }
    guard let view, let layer = view.layer as? CAMetalLayer else {
      headroom = peak
      return
    }
    let screen = view.window?.screen
    let able = (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1.05
    if able != asked {
      asked = able
      layer.wantsExtendedDynamicRangeContent = able
    }
    let limit = able ? min(8, max(1, Double(screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1))) : 1
    peak = limit
    headroom += (limit - headroom) * (limit < headroom ? min(1, dt * 14) : min(1, dt * 3))
    if abs(headroom - limit) < 0.002 { headroom = limit }
  }

  func simulate(headroom value: Double) {
    peak = max(1, value)
    headroom = peak
  }

  private func apply(focus: SIMD3<Float>, distance reachNow: Double, dt: Double, guided: Bool) {
    guard let panel, let camera = eye.camera else { return }
    weave()
    follow(dt)
    if !frozen { beat = (beat + 1) % 64 }
    let near = camera.zNear, far = camera.zFar
    let ty = tan(camera.fieldOfView * .pi / 360)
    let size = view?.bounds.size ?? picture
    let tx = ty * Double(size.width / max(1, size.height))
    func send(_ name: String, _ a: Double, _ b: Double, _ c: Double, _ d: Double) {
      if let i = Lens.order.firstIndex(of: name) { values[i] = SIMD4(Float(a), Float(b), Float(c), Float(d)) }
    }
    let wanted = max(1, Double(simd_distance(eye.simdPosition, focus)))
    if span <= 0 { span = reachNow }
    var move = matrix_identity_float4x4
    var shutter = 0.0, cutNow = false
    if let past {
      move = past.inverse * eye.simdTransform
      let jump = Double(simd_length(SIMD3(move.columns.3.x, move.columns.3.y, move.columns.3.z)))
      let turn = Double(acos(min(1, max(-1, move.columns.2.z))))
      cutNow = guided ? guide?.cuts != shots || jump > 8 : jump > 25 || turn > 1
      if guided, !still, !cutNow, effects.contains(.motion), jump > 0.0005 || turn > 0.00005 { shutter = 0.5 }
    }
    shots = guide?.cuts ?? shots
    if focal <= 0 || cutNow {
      focal = wanted
      span = reachNow
    }
    focal *= pow(wanted / focal, min(1, dt * (guided ? 2.6 : 5)))
    span *= pow(reachNow / span, min(1, dt * 4))
    let distance = span
    let near01 = guide?.portrait == true ? 1.0 : 0.0
    soft += (near01 - soft) * (cutNow || dt == 0 ? 1 : min(1, dt * (guided ? 2.5 : 8)))
    let stop = guided ? 1.4 : 4.0, f = Lens.length(camera.fieldOfView)
    let spread = effects.contains(.focus) && soft > 0.01 ? f * f / (stop * max(0.3, focal - f)) / Lens.format / 2 * soft : 0
    let high = Double(size.height) * Double(view?.window?.backingScaleFactor ?? (view == nil ? 1 : 2))
    optics = Optics(fieldOfView: camera.fieldOfView, focal: f * 1000, stop: stop, focus: focal, height: high, spread: spread)
    report?(optics)
    let frame = max(0.1, guide?.tempo ?? 1)
    let world = eye.simdTransform.inverse
    let seen = effects.contains(.motion) && !frozen ? movers.filter { simd_length($0.velocity) > 0.5 || simd_length($0.spin) > 0.5 }
      .map { (simd_distance($0.at, eye.simdPosition), $0) }.filter { $0.0 < 260 }.sorted { $0.0 < $1.0 }.prefix(Lens.most) : []
    for (i, entry) in seen.enumerated() {
      let m = entry.1
      func turned(_ v: SIMD3<Float>, _ w: Float) -> SIMD4<Float> {
        let q = world * SIMD4(v, 0)
        return SIMD4(q.x, q.y, q.z, w)
      }
      let c = world * SIMD4(m.at, 1)
      let n = 13 + i * 4
      values[n] = SIMD4(c.x, c.y, c.z, m.radius)
      values[n + 1] = turned(m.velocity, 0)
      values[n + 2] = turned(m.spin, 0)
      values[n + 3] = turned(m.reach, 0)
    }
    send("lensMove", Double(seen.count), min(1.0 / 48, max(1.0 / 240, dt * 0.5)) * frame, 64, 0)
    let close = guided && !still ? 1 - Lens.ramp(16, 40, distance) : 0
    send("lensAir", close * min(1, rain), still || !guided ? 0 : 1.6 * (1 - Lens.ramp(30, 80, distance)), clock.truncatingRemainder(dividingBy: 600), 0)
    let meter = effects.contains(.exposure)
    send("lensTone", paper, headroom, LightScale.windowRadiance * 1.1, view == nil && glow == nil ? 0 : 1)
    send("lensGlow", effects.contains(.bloom) ? 0.07 : 0, 1.3, LightScale.whitePoint, effects.contains(.bloom) ? 0.01 : 0)
    send("lensShade", effects.contains(.shade) ? 1.25 : 0, 0.55 + 2.0 * Lens.ramp(10, 110, distance), 0, 240)
    send("lensFocus", focal, spread, 15, guided ? 0.35 + focal * 0.02 : focal * 0.1)
    send("lensFinish", effects.contains(.finish) ? 0.05 : 0, effects.contains(.finish) ? 0.11 : 0, shutter, Double(beat))
    send("lensView", near, far, tx, ty)
    send("lensMeter", dt, settle > 0 || settled ? 3 : cutNow ? 2 : frozen || clock < steady ? 0 : 1, meter ? 0.5 : 1, meter ? 12 : 1)
    if settle > 0 && dt > 0 { settle -= 1 }
    (values[9], values[10], values[11], values[12]) = (move.columns.0, move.columns.1, move.columns.2, move.columns.3)
    values.withUnsafeBytes { panel.replace(region: MTLRegionMake2D(0, 0, values.count, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: $0.count) }
  }

  private static let format = 0.036
  private static func length(_ field: Double) -> Double { format / 2 / tan(field * .pi / 360) }

  private static func ramp(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }

  private static func waver(_ t: Float, _ seed: Float) -> Float {
    0.5 * sin(t * 41 + seed) + 0.32 * sin(t * 67.3 + seed * 2.1) + 0.18 * sin(t * 23.7 + seed * 3.7)
  }

  private static func plan() -> [String: Any] {
    let symbols: [String: Any] = ["lensKnobs": ["type": "sampler2D"]]
    func pass(_ shader: String, _ target: String, _ maps: [String: String], _ knobbed: Bool = false) -> [String: Any] {
      var inputs: [String: Any] = maps
      if knobbed { inputs["lensKnobs"] = "lensKnobs" }
      return ["draw": "DRAW_QUAD", "metalVertexShader": knobbed ? "lensCarry" : "lensVertex", "metalFragmentShader": shader, "inputs": inputs, "outputs": ["color": target]]
    }
    func target(_ scale: Double, _ format: String = "rgba16f") -> [String: Any] { ["type": "color", "format": format, "scaleFactor": scale] }
    let cell: [String: Any] = ["type": "color", "format": "r32f", "size": "1x1", "persistent": true]
    return [
      "sequence": ["lensScenePass", "lensOccludePass", "lensSoftenPass", "lensBrightPass", "lensDown1", "lensDown2", "lensDown3", "lensAdaptPass", "lensKeepPass", "lensUp2", "lensUp1", "lensUp0", "lensPrimePass", "lensSpreadPass", "lensBlurPass"] + (streaks ? ["lensDriftPass", "lensTilePass"] : []) + ["lensFinalPass"],
      "symbols": symbols,
      "targets": [
        "sceneT": target(1), "depthT": ["type": "depth", "format": "depth32f"],
        "b0": target(0.25), "b1": target(0.125), "b2": target(0.0625), "b3": target(0.03125),
        "c2": target(0.0625), "c1": target(0.125), "c0": target(0.25), "fresh": cell, "kept": cell,
        "ao": target(0.5, "rg16f"), "aos": target(0.5, "r8"), "dof": target(0.5), "prime": target(0.5), "wide": target(0.0625, "r16f"), "drift": target(0.25), "tile": target(0.03125),
      ],
      "passes": [
        "lensScenePass": [
          "draw": "DRAW_SCENE", "inputs": [String: Any](), "outputs": ["color": "sceneT", "depth": "depthT"],
          "colorStates": ["clear": true, "clearColor": "sceneBackground"], "depthStates": ["clear": true],
        ],
        "lensBrightPass": pass("lensBright", "b0", ["lensScene": "sceneT", "lensMemory": "kept", "lensDepth": "depthT"], true),
        "lensDown1": pass("lensDown", "b1", ["lensSource": "b0"]),
        "lensDown2": pass("lensDown", "b2", ["lensSource": "b1"]),
        "lensDown3": pass("lensDown", "b3", ["lensSource": "b2"]),
        "lensAdaptPass": pass("lensAdapt", "fresh", ["lensSource": "b3", "lensMemory": "kept"], true),
        "lensKeepPass": pass("lensKeep", "kept", ["lensSource": "fresh"]),
        "lensUp2": pass("lensUp", "c2", ["lensSource": "b3", "lensFine": "b2"]),
        "lensUp1": pass("lensUp", "c1", ["lensSource": "c2", "lensFine": "b1"]),
        "lensUp0": pass("lensUp", "c0", ["lensSource": "c1", "lensFine": "b0"]),
        "lensOccludePass": pass("lensOcclude", "ao", ["lensDepth": "depthT"], true),
        "lensSoftenPass": pass("lensSoften", "aos", ["lensSource": "ao"], true),
        "lensPrimePass": pass("lensPrime", "prime", ["lensScene": "sceneT", "lensDepth": "depthT"], true),
        "lensSpreadPass": pass("lensSpread", "wide", ["lensSource": "prime"], true),
        "lensBlurPass": pass("lensBlur", "dof", ["lensSource": "prime", "lensWide": "wide"], true),
        "lensDriftPass": pass("lensDrift", "drift", ["lensDepth": "depthT"], true),
        "lensTilePass": pass("lensTile", "tile", ["lensSource": "drift"], true),
        "lensFinalPass": pass("lensFinal", "COLOR", ["lensScene": "sceneT", "lensDepth": "depthT", "lensGlowMap": "c0", "lensShadeMap": "aos", "lensBlurMap": "dof", "lensMemory": "kept"].merging(streaks ? ["lensDriftMap": "drift", "lensTileMap": "tile"] : [:]) { a, _ in a }, true),
      ],
    ]
  }
}
