import AppKit
import Metal
import SceneKit
import simd

private let cloudKernels = """
#include <metal_stdlib>
using namespace metal;
\(Air.metal)

struct Frame {
    float4 right, up, ahead, eye;
    float4 oldRight, oldUp, oldAhead, oldEye;
    float4 drift;
    float4 oldDrift;
    float4 sky;
    float4 mist;
    float4 strike;
    float4 disc;
    float4 key;
    float4 extent;
    float4 air;
    float4 travel;
    float4 way;
    uint4 size;
    uint4 pace;
};

static float3 hash3(int3 c, int period) {
    c = ((c % period) + period) % period;
    uint3 q = uint3(c) * uint3(1597334673u, 3812015801u, 2798796415u);
    uint n = q.x ^ q.y ^ q.z;
    uint3 r = n * uint3(1597334673u, 3812015801u, 2798796415u);
    r ^= r >> 15;
    r *= 2246822519u;
    r ^= r >> 13;
    return float3(r >> 8) / 16777215.0;
}

static float slope3(float3 p, int period) {
    int3 i = int3(floor(p));
    float3 f = fract(p);
    float3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float v[8];
    for (int k = 0; k < 8; ++k) {
        int3 o = int3(k & 1, (k >> 1) & 1, k >> 2);
        v[k] = dot(normalize(hash3(i + o, period) - 0.4999), f - float3(o));
    }
    float a = mix(mix(v[0], v[1], u.x), mix(v[2], v[3], u.x), u.y);
    float b = mix(mix(v[4], v[5], u.x), mix(v[6], v[7], u.x), u.y);
    return mix(a, b, u.z);
}

static float cells(float3 p, int period) {
    int3 i = int3(floor(p));
    float3 f = fract(p);
    float best = 1.0;
    for (int z = -1; z <= 1; ++z)
        for (int y = -1; y <= 1; ++y)
            for (int x = -1; x <= 1; ++x) {
                int3 o = int3(x, y, z);
                float3 r = float3(o) + hash3(i + o, period) - f;
                best = min(best, dot(r, r));
            }
    return 1.0 - sqrt(best);
}

kernel void bakeVolume(texture3d<float, access::write> target [[texture(0)]],
                       uint3 id [[thread_position_in_grid]]) {
    float3 p = (float3(id) + 0.5) / float(target.get_width());
    float g = 0.0, amp = 0.55;
    for (int k = 0; k < 4; ++k) {
        int period = 4 << k;
        g += slope3(p * float(period), period) * amp;
        amp *= 0.5;
    }
    float w = cells(p * 5.0, 5) * 0.62 + cells(p * 10.0, 10) * 0.26 + cells(p * 20.0, 20) * 0.12;
    float fine = cells(p * 8.0, 8) * 0.55 + cells(p * 16.0, 16) * 0.3 + cells(p * 32.0, 32) * 0.15;
    float soft = slope3(p * 6.0 + 0.5, 6) * 0.6 + slope3(p * 12.0 + 0.5, 12) * 0.3 + slope3(p * 24.0, 24) * 0.15;
    target.write(float4(saturate(g * 0.9 + 0.5), saturate(w), saturate(fine), saturate(soft * 0.9 + 0.5)), id);
}

kernel void bakeCurl(texture2d<float, access::write> target [[texture(0)]],
                     uint2 id [[thread_position_in_grid]]) {
    float2 p = (float2(id) + 0.5) / float(target.get_width());
    float2 flow = 0.0;
    float amp = 1.0;
    for (int k = 0; k < 3; ++k) {
        int period = 5 << k;
        float e = 0.02;
        float3 q = float3(p * float(period), 0.5);
        float dx = slope3(q + float3(e, 0, 0), period) - slope3(q - float3(e, 0, 0), period);
        float dy = slope3(q + float3(0, e, 0), period) - slope3(q - float3(0, e, 0), period);
        flow += float2(dy, -dx) / (2.0 * e) * amp;
        amp *= 0.5;
    }
    target.write(float4(flow, 0.0, 0.0), id);
}

struct Rise {
    float4x4 place;
    uint4 layout;
};

vertex float4 riseVertex(uint id [[vertex_id]], device const uchar *bytes [[buffer(0)]],
                         constant Rise &r [[buffer(1)]]) {
    device const float *v = (device const float *)(bytes + r.layout.y + id * r.layout.x);
    float3 p = (r.place * float4(v[0], v[1], v[2], 1.0)).xyz;
    return float4(p.x / 320.0, -p.z / 320.0, (399.0 - p.y) / 499.0, 1.0);
}

kernel void bakeGround(depth2d<float> depth [[texture(0)]],
                       texture2d<float, access::write> target [[texture(1)]],
                       constant float4 &range [[buffer(0)]],
                       uint2 id [[thread_position_in_grid]]) {
    float2 middle = float2(id * 4) + 1.5;
    float total = 0.0, sum = 0.0;
    for (int y = -4; y <= 5; ++y)
        for (int x = -4; x <= 5; ++x) {
            float2 at = middle + (float2(x, y) - 0.5) * 2.0;
            float2 o = at - middle;
            float w = exp(-dot(o, o) / 44.0);
            sum += depth.read(uint2(clamp(at, 0.0, float(depth.get_width() - 1)))) * w;
            total += w;
        }
    target.write(float4(max(0.0, range.x - (range.y + sum / total * (range.z - range.y)))), id);
}

kernel void bakePeaks(depth2d<float> depth [[texture(0)]],
                      texture2d<float, access::write> target [[texture(1)]],
                      constant float4 &range [[buffer(0)]],
                      uint2 id [[thread_position_in_grid]]) {
    target.write(float4(max(0.0, range.x - (range.y + depth.read(id) * (range.z - range.y)))), id);
}

kernel void raisePeaks(texture2d<float> below [[texture(0)]],
                       texture2d<float, access::write> target [[texture(1)]],
                       uint2 id [[thread_position_in_grid]]) {
    uint2 a = id * 2;
    float best = max(max(below.read(a).r, below.read(a + uint2(1, 0)).r),
                     max(below.read(a + uint2(0, 1)).r, below.read(a + uint2(1, 1)).r));
    target.write(float4(best), id);
}

constexpr sampler wrap(filter::linear, address::repeat);
constexpr sampler edge(filter::linear, address::clamp_to_edge);
constant float unit = 1.0 / 80.0;
constant float planet = 900.0;
constant float thick = 2.45;

static float lobe(float mu, float g) {
    return (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * mu, 0.001), 1.5);
}

static float shell(float dy, float below) {
    float a = (1.0 - dy * dy) / (2.0 * planet);
    return 2.0 * below / (dy + sqrt(dy * dy + 4.0 * a * below));
}

static float coverAt(float2 q, constant Frame &u, texture3d<float> noise) {
    float broad = noise.sample(wrap, float3(q.x * 0.031 + 0.17, 0.37, q.y * 0.031 + 0.61), level(0)).r;
    float2 r = float2(q.x * 0.8 - q.y * 0.6, q.x * 0.6 + q.y * 0.8);
    float slow = noise.sample(wrap, float3(r.x * 0.0117 + 0.4, 0.81, r.y * 0.0117), level(0)).r;
    float weather = broad * 0.72 + slow * 0.28;
    float low = mix(0.50, 0.10, u.sky.x);
    return smoothstep(low, low + 0.27, weather);
}

static float cloud(float3 q, float h, bool fine, constant Frame &u,
                   texture3d<float> noise, texture2d<float> curl) {
    if (h <= -0.24 || h >= 1.0) return 0.0;
    q.xz -= u.way.xy * h * u.way.z;
    float extra = 0.0;
    if (h < 0.16 && u.sky.w > 0.03) {
        float band = smoothstep(-0.24, -0.10, h) * (1.0 - smoothstep(0.02, 0.16, h));
        float3 e = q * float3(0.31, 0.62, 0.31) - float3(u.way.x, 0.0, u.way.y) * u.way.w;
        float torn = noise.sample(wrap, e, level(0)).r * 0.60 + noise.sample(wrap, e * 2.63 + 0.2, level(0)).b * 0.40;
        extra = saturate((torn * band - mix(0.66, 0.44, u.sky.w)) * 3.4) * 0.5;
    }
    if (h <= 0.0) return extra;
    float cover = coverAt(q.xz, u, noise);
    if (h > 0.70) {
        float deck = smoothstep(0.70, 0.79, h) * (1.0 - smoothstep(0.83, 0.96, h));
        float sheet = noise.sample(wrap, q * float3(0.047, 0.11, 0.047) + 0.55, level(0)).a;
        extra += saturate((sheet - mix(0.63, 0.50, u.sky.x)) * 2.2) * deck * 0.22;
    }
    float4 n = noise.sample(wrap, q * float3(0.115, 0.13, 0.115) + 0.23, level(0));
    float profile = smoothstep(0.0, 0.09, h) * (1.0 - smoothstep(0.18 + 0.55 * cover, 0.35 + 0.65 * cover, h));
    float shape = (n.g * 0.68 + n.r * 0.44) * profile;
    float d = shape - (0.655 - (0.345 + 0.13 * u.sky.x) * cover);
    if (d <= 0.0) return extra;
    if (fine) {
        float2 swirl = curl.sample(wrap, q.xz * 0.21, level(0)).xy;
        float3 e = q;
        e.xz += swirl * 0.16 * (1.1 - h);
        e.y += swirl.x * 0.05;
        float a = noise.sample(wrap, e * 0.62 + 0.4, level(0)).b;
        float b = noise.sample(wrap, e * 1.7 + 0.1, level(0)).b;
        float under = 1.0 - smoothstep(0.05, 0.35, h);
        float worn = mix((1.0 - a) * 0.23 + (1.0 - b) * 0.12, a * 0.16 + b * 0.085, under * 0.55);
        d -= worn * (1.0 - 0.55 * smoothstep(0.10, 0.34, d));
    }
    return max(extra, saturate(d * 4.4));
}

static float altitude(float3 p, constant Frame &u) {
    float2 across = p.xz - u.eye.xz * unit;
    return (p.y + dot(across, across) / (2.0 * planet) - u.sky.y) / thick;
}

static float3 sink(float3 d, constant Frame &u) {
    float high = 1.0 - saturate(d.y);
    d.y += u.travel.z * high * high;
    return normalize(d);
}

static float4 marchSky(float3 d, float jitter, constant Frame &u,
                       texture3d<float> noise, texture2d<float> curl) {
    float mu = dot(d, u.disc.xyz);
    d = sink(d, u);
    if (d.y < 0.002) return float4(0, 0, 0, 1);
    float3 eye = u.eye.xyz * unit;
    float below = max(u.sky.y - eye.y, 0.62);
    eye.y = u.sky.y - below;
    float start = shell(d.y, below - 0.24 * thick * step(0.03, u.sky.w));
    float finish = min(shell(d.y, below + thick), start + 16.0);
    int steps = int(u.pace.w);
    float3 phase = float3(lobe(mu, 0.76) * 0.34 + lobe(mu, 0.45) * 0.26 + lobe(mu, -0.18) * 0.40,
                          lobe(mu, 0.38) * 0.60 + 0.40, 1.0);
    phase = phase / (1.0 + phase * 0.22);
    float3 bolt = float3(u.strike.x, 0.0, u.strike.z) * unit;
    bolt.y = u.sky.y + thick * 0.30;
    float transmit = 1.0, weight = 0.0, reach = 0.0;
    float3 sum = 0.0;
    float looseness = 44.0 / float(steps);
    float t = start + (0.045 + 0.0125 * start) * looseness * 3.5 * jitter;
    bool close = false;
    int misses = 0;
    for (int i = 0; i < steps * 5 / 4 && t < finish; ++i) {
        float stride = (0.045 + 0.0125 * t) * looseness;
        float3 p = eye + d * t;
        float h = altitude(p, u);
        float3 q = p + u.drift.xyz;
        float amount = cloud(q, h, close, u, noise, curl);
        if (!close) {
            if (amount > 0.0) {
                close = true;
                misses = 0;
                t = max(start + stride * jitter, t - stride * 2.5);
            } else t += stride * 3.5;
            continue;
        }
        t += stride;
        if (amount < 0.002) {
            if (++misses > 5) close = false;
            continue;
        }
        misses = 0;
        float depth = 0.0, hop = 0.11, travelled = 0.0;
        for (int k = 0; k < 4; ++k) {
            travelled += hop;
            float3 l = p + u.disc.xyz * travelled;
            float lh = altitude(l, u);
            depth += cloud(l + u.drift.xyz, lh, k < 1, u, noise, curl) * hop;
            hop *= 1.85;
        }
        h = saturate(h);
        float powder = mix(1.0, 1.0 - exp(-amount * 7.0), 0.50 * (1.0 - saturate(mu)));
        float direct = dot(phase, float3(0.95, 0.30, 0.13) * exp(-depth * float3(8.0, 2.6, 0.75))) * powder;
        float ambient = mix(0.22, 1.0, h) * (0.72 + 0.28 * (1.0 - amount)) * mix(1.0, 0.55 + 1.7 * exp(-amount * 2.6), u.sky.w);
        float3 away = p - bolt;
        float near = dot(away, away);
        float charge = 1.9 / (0.22 + near * 0.62) * exp(-sqrt(near) * 0.30);
        charge *= 0.16 + 0.84 * exp(-amount * 2.6);
        float pass = exp(-amount * stride * 8.5);
        float gain = transmit * (1.0 - pass);
        sum += float3(direct, ambient, charge) * gain;
        reach += t * gain;
        weight += gain;
        transmit *= pass;
        if (transmit < 0.012) break;
    }
    if (weight < 0.001) return float4(0, 0, 0, 1);
    float fade = exp(-max(reach / weight - 6.0, 0.0) * mix(0.034, 0.020, u.sky.w)) * smoothstep(0.002, 0.05, d.y) * exp(-u.sky.z / max(d.y, 0.01));
    return float4(sum * fade, 1.0 - weight * fade);
}

static float groundAt(float2 p, texture2d<float> ground) {
    return ground.sample(edge, p / 640.0 + 0.5, level(0)).r;
}

static float strikeGround(float3 eye, float3 d, float limit, texture2d<float> peaks, thread bool &solid) {
    float scale = float(peaks.get_width()) / 640.0;
    float2 from = (eye.xz + 320.0) * scale;
    float2 way = d.xz * scale;
    way = select(way, float2(1e-5), abs(way) < 1e-5);
    float2 inverse = 1.0 / way;
    float2 ahead = step(0.0, way);
    float side = float(peaks.get_width());
    int top = 6, level = 3;
    float t = 0.6;
    bool open = false;
    for (int i = 0; i < 110 && t < limit; ++i) {
        float2 p = from + way * t;
        if (any(p < 0.0) || any(p >= side)) return limit;
        float size = float(1 << level);
        float2 cell = floor(p / size);
        float2 out = ((cell + ahead) * size - from) * inverse;
        float leave = max(min(out.x, out.y), t) + 0.0008 + t * 2e-6;
        float peak = peaks.read(uint2(cell), uint(level)).r;
        float here = eye.y + d.y * t, there = eye.y + d.y * leave;
        if (min(here, there) > peak) {
            open = true;
            t = leave;
            level = min(level + 1, top);
        } else if (level > 0) --level;
        else if (!open) t = leave;
        else {
            solid = true;
            return here <= peak ? t : clamp((peak - eye.y) / d.y, t, leave);
        }
    }
    return min(t, limit);
}

static float4 marchMist(float3 d, float jitter, constant Frame &u,
                        texture3d<float> noise, texture2d<float> curl, texture2d<float> ground,
                        texture2d<float> peaks) {
    float3 eye = u.eye.xyz;
    float limit = 460.0;
    if (d.y > 0.001) limit = min(limit, max(0.0, 128.0 - eye.y) / d.y);
    float over = smoothstep(0.12, 0.50, -d.y) * smoothstep(12.0, 50.0, eye.y);
    float thin = 1.0 - 0.75 * over;
    bool solid = false;
    float hit = strikeGround(eye, d, limit, peaks, solid);
    float mu = dot(d, u.disc.xyz);
    float phase = lobe(mu, 0.55) * 0.35 + 0.65;
    float transmit = 1.0;
    float3 sum = 0.0;
    float3 bolt = float3(u.strike.x, 70.0, u.strike.z);
    float rise = u.travel.w;
    float veil = 13.0 + rise;
    float enter = 0.0, leave = hit;
    if (eye.y > veil) enter = d.y < -0.001 ? (veil - eye.y) / d.y : 1e6;
    else if (d.y > 0.001) leave = min(leave, (veil - eye.y) / d.y);
    leave = min(leave, 300.0);
    float2 wind = u.drift.xz * 80.0;
    if (u.mist.x > 0.01 && enter < leave) {
        int steps = 7 + int(u.pace.w) / 6;
        float stride = (leave - enter) / float(steps);
        for (int i = 0; i < steps; ++i) {
            float at = enter + (float(i) + jitter) * stride;
            float3 p = eye + d * at;
            float base = min(groundAt(p.xz, ground), 9.0 + rise);
            float2 swirl = curl.sample(wrap, (p.xz + wind * 0.5) * 0.0065, level(0)).xy;
            float3 q = float3(p.x + wind.x, p.y * 1.8, p.z + wind.y);
            float2 gust = airRipple(p.xz - u.travel.xy, u.air.w);
            q.xz -= gust * (1.5 + 6.0 * u.air.z);
            q.xz += swirl * 3.4;
            float body = noise.sample(wrap, q * 0.0072 + 0.3, level(0)).a;
            float wisp = noise.sample(wrap, q * 0.0231 + 0.6, level(0)).a;
            float fill = body * 0.68 + wisp * 0.32;
            float edgeLow = mix(0.56, 0.30, u.mist.x);
            float top = 3.5 + 8.0 * smoothstep(0.3, 0.7, body);
            float height = saturate(1.0 - (p.y - base * 0.6 - rise * 0.4) / top);
            float amount = smoothstep(edgeLow, edgeLow + 0.24, fill) * height * height * smoothstep(1.0, 16.0, at)
                * saturate(1.0 - 0.75 * u.air.z * gust.x);
            float pass = exp(-amount * u.mist.x * 0.088 * thin * stride);
            float gain = transmit * (1.0 - pass);
            float3 away = (p - bolt) * unit;
            float charge = 0.75 / (0.6 + dot(away, away));
            sum += float3(phase * (0.35 + 0.65 * (1.0 - height)), 1.05, charge) * gain;
            transmit *= pass;
        }
    }
    float roof = 104.0, floorLine = 15.0;
    float a = 0.0, b = hit;
    if (d.y < -0.001) {
        a = max(a, (roof - eye.y) / d.y);
        b = min(b, (floorLine - eye.y) / d.y);
    } else if (d.y > 0.001) {
        a = max(a, (floorLine - eye.y) / d.y);
        b = min(b, (roof - eye.y) / d.y);
    } else if (eye.y > roof || eye.y < floorLine) b = -1.0;
    a = max(a, 28.0);
    if (b > a) {
        int steps = 10 + int(u.pace.w) / 4;
        float stride = (b - a) / float(steps);
        for (int i = 0; i < steps; ++i) {
            float at = a + (float(i) + jitter) * stride;
            float3 p = eye + d * at;
            if (max(abs(p.x), abs(p.z)) > 330.0) continue;
            float land = groundAt(p.xz, ground);
            if (land < 14.0) continue;
            float lift = p.y - land;
            float hug = exp(-max(lift, 0.0) * 0.105);
            float2 swirl = curl.sample(wrap, (p.xz + wind) * 0.0085, level(0)).xy;
            float3 q = float3(p.x + wind.x, p.y * 1.25 + u.drift.y * 160.0, p.z + wind.y);
            q.xz += swirl * 3.0;
            float body = noise.sample(wrap, q * 0.0089 + 0.13, level(0)).a;
            float fine = noise.sample(wrap, q * 0.031 + 0.7, level(0)).b;
            float band = smoothstep(u.mist.z - 26.0, u.mist.z + 4.0, p.y) * (1.0 - smoothstep(roof - 26.0, roof, p.y) * 0.8);
            float low = mix(0.62, 0.40, u.sky.x);
            float amount = smoothstep(low, low + 0.22, body * 0.80 + fine * 0.24 - 0.02) * band * hug;
            float pass = exp(-amount * 0.052 * thin * stride);
            float gain = transmit * (1.0 - pass);
            float3 away = (p - bolt) * unit;
            float charge = 0.75 / (0.6 + dot(away, away));
            sum += float3(phase * (0.5 + 0.5 * saturate(lift / 14.0)), 1.0, charge) * gain;
            transmit *= pass;
        }
    }
    float least = 0.74 * over;
    if (transmit < least) {
        sum *= (1.0 - least) / (1.0 - transmit);
        transmit = least;
    }
    float haze = (1.0 - over) * u.sky.w * 0.34 * (1.0 - exp(-max(hit - 70.0, 0.0) * 0.0042)) * (1.0 - smoothstep(0.05, 0.42, d.y));
    sum += float3(0.0, 0.85, 0.12) * transmit * haze;
    transmit *= 1.0 - haze;
    if (solid) {
        float3 p = (eye + d * hit) * unit;
        float3 beam = u.key.xyz;
        float depth = 0.0;
        for (int k = 0; k < 4; ++k) {
            float h = (float(k) + 0.6) * 0.19;
            float3 l = p + beam * ((u.sky.y + h * thick - p.y) / beam.y);
            depth += cloud(l + u.drift.xyz, h, false, u, noise, curl);
        }
        float shade = 1.0 - exp(-depth * 1.5);
        shade *= u.mist.w * (1.0 - smoothstep(220.0, 420.0, hit));
        transmit *= 1.0 - 0.40 * shade;
    }
    return float4(sum, transmit);
}

kernel void shadeGround(texture2d<float, access::write> target [[texture(0)]],
                        texture3d<float> noise [[texture(1)]],
                        texture2d<float> curl [[texture(2)]],
                        constant Frame &u [[buffer(0)]],
                        uint2 id [[thread_position_in_grid]]) {
    float2 at = ((float2(id) + 0.5) / float(target.get_width()) - 0.5) * 640.0;
    float3 p = float3(at.x, 0.0, at.y) * unit;
    float3 beam = u.key.xyz;
    float depth = 0.0;
    for (int k = 0; k < 6; ++k) {
        float h = (float(k) + 0.6) * 0.13;
        float3 l = p + beam * ((u.sky.y + h * thick) / beam.y);
        depth += cloud(l + u.drift.xyz, h, false, u, noise, curl);
    }
    target.write(float4(1.0 - exp(-depth)), id);
}

static float3 rayAt(float2 uv, float4 right, float4 up, float4 ahead) {
    float2 n = float2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    return normalize(ahead.xyz + right.xyz * (n.x * right.w) + up.xyz * (n.y * up.w));
}

kernel void trace(texture2d<float, access::write> skyOut [[texture(0)]],
                  texture2d<float, access::write> mistOut [[texture(1)]],
                  texture3d<float> noise [[texture(2)]],
                  texture2d<float> curl [[texture(3)]],
                  texture2d<float> ground [[texture(4)]],
                  texture2d<float> blue [[texture(5)]],
                  texture2d<float> peaks [[texture(6)]],
                  constant Frame &u [[buffer(0)]],
                  uint2 id [[thread_position_in_grid]]) {
    float2 full = float2(id * 2 + u.pace.yz) + 0.5;
    float3 d = rayAt(full / float2(u.size.xy), u.right, u.up, u.ahead);
    float grain = blue.read(id & 63).r;
    float a = fract(grain + float(u.pace.x) * 0.61803399);
    float b = fract(blue.read((id + uint2(23, 41)) & 63).r + float(u.pace.x) * 0.61803399);
    skyOut.write(marchSky(d, a, u, noise, curl), id);
    if (u.extent.w < -0.5) return;
    mistOut.write(u.extent.w > 0.5 ? marchMist(d, b, u, noise, curl, ground, peaks) : float4(0, 0, 0, 1), id);
}

static float2 project(float3 v, float4 right, float4 up, float4 ahead, thread bool &ok) {
    float w = dot(v, ahead.xyz);
    float2 n = float2(dot(v, right.xyz) / right.w, dot(v, up.xyz) / up.w) / max(w, 1e-4);
    float2 uv = float2(n.x * 0.5 + 0.5, 0.5 - n.y * 0.5);
    ok = w > 0.0 && all(uv > 0.0) && all(uv < 1.0);
    return uv;
}

static float4 settle(texture2d<float> now, texture2d<float> old, uint2 id, float2 oldUV, bool valid,
                     bool fresh, constant Frame &u, float blend) {
    int2 limit = int2(u.size.zw) - 1;
    int2 q = int2(id / 2);
    float4 low = 1e5, high = -1e5, mean = 0.0, square = 0.0;
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x) {
            float4 v = now.read(uint2(clamp(q + int2(x, y), int2(0), limit)));
            low = min(low, v);
            high = max(high, v);
            mean += v;
            square += v * v;
        }
    mean /= 9.0;
    float4 spread = sqrt(max(square / 9.0 - mean * mean, 0.0)) * 1.6 + 0.004;
    float2 place = (float2(id) + 0.5 - float2(u.pace.yz)) * 0.5;
    float2 bound = float2(u.size.zw) - 0.5;
    float2 uv = clamp(place + 0.25, 0.5, bound) / float2(now.get_width(), now.get_height());
    float4 smooth = now.sample(edge, uv, level(0));
    if (!valid) return smooth;
    float4 past = old.sample(edge, oldUV * u.extent.xy, level(0));
    past = clamp(past, max(low - 0.01, mean - spread), min(high + 0.01, mean + spread));
    float4 value = fresh ? now.read(uint2(q)) : smooth;
    return mix(past, value, fresh ? blend : blend * 0.18);
}

kernel void resolve(texture2d<float> skyNow [[texture(0)]],
                    texture2d<float> mistNow [[texture(1)]],
                    texture2d<float> skyOld [[texture(2)]],
                    texture2d<float> mistOld [[texture(3)]],
                    texture2d<float, access::write> skyOut [[texture(4)]],
                    texture2d<float, access::write> mistOut [[texture(5)]],
                    constant Frame &u [[buffer(0)]],
                    uint2 id [[thread_position_in_grid]]) {
    float3 d = rayAt((float2(id) + 0.5) / float2(u.size.xy), u.right, u.up, u.ahead);
    bool fresh = all((id & 1) == u.pace.yz);
    bool kept = u.extent.z > 0.5;
    float below = max(u.sky.y - u.eye.y * unit, 0.12);
    float dive = sink(d, u).y;
    float far = dive > 0.002 ? shell(dive, below + thick * 0.2) * 80.0 : 3000.0;
    float3 slip = (u.drift.xyz - u.oldDrift.xyz) * 80.0;
    bool ok;
    float2 uv = project(u.eye.xyz + d * far + slip - u.oldEye.xyz, u.oldRight, u.oldUp, u.oldAhead, ok);
    skyOut.write(settle(skyNow, skyOld, id, uv, ok && kept, fresh, u, 0.22), id);
    float close = d.y < -0.01 ? min((5.0 - u.eye.y) / d.y, 190.0) : 190.0;
    close = max(close, 4.0);
    uv = project(u.eye.xyz + d * close - u.oldEye.xyz, u.oldRight, u.oldUp, u.oldAhead, ok);
    if (u.extent.w < -0.5) return;
    mistOut.write(settle(mistNow, mistOld, id, uv, ok && kept, fresh, u, 0.22), id);
}
"""

private let domeGeometry = """
#pragma varyings
float3 cloudRay;
#pragma body
out.cloudRay = _geometry.position.xyz;
_geometry.position.xyz = _geometry.position.xyz * CLOUDREACH + scn_frame.inverseViewTransform[3].xyz;
"""

private let domeFragment = """
#pragma arguments
texture2d<float, access::sample> cloudMap;
float4x4 cloudLens;
float4x4 cloudTint;
#pragma transparent
#pragma body
constexpr sampler cloudTap(filter::linear, address::clamp_to_edge);
float3 cloudD = normalize(in.cloudRay);
float cloudW = max(dot(cloudD, cloudLens[2].xyz), 0.001);
float2 cloudN = float2(dot(cloudD, cloudLens[0].xyz) * cloudLens[0].w, dot(cloudD, cloudLens[1].xyz) * cloudLens[1].w) / cloudW;
float2 cloudUV = clamp(float2(cloudN.x * 0.5 + 0.5, 0.5 - cloudN.y * 0.5), 0.0, 1.0);
cloudUV = clamp(cloudUV * cloudLens[3].xy, 0.0, cloudLens[3].zw);
float4 cloudV = cloudMap.sample(cloudTap, cloudUV, level(0));
float3 cloudC = cloudTint[0].rgb * cloudV.r + cloudTint[1].rgb * cloudV.g + cloudTint[2].rgb * cloudV.b;
float cloudE = pow(saturate(dot(cloudD, cloudTint[3].xyz) * 0.5 + 0.5), 5.0) * cloudTint[3].w * saturate(1.0 - cloudD.y * 1.3);
cloudC += cloudTint[1].rgb * float3(3.4, 1.7, 0.85) * cloudE * (cloudV.g + 0.6 * cloudV.r);
float cloudG = fract(52.9829189 * fract(dot(in.fragmentPosition.xy, float2(0.06711056, 0.00583715)))) - 0.5;
_output.color = float4(max(cloudC * (1.0 + cloudG * 0.02) + cloudG * 0.0009 * (1.0 - cloudV.a), 0.0), saturate(1.0 - cloudV.a));
"""

final class CloudView {
  var quality = 1.0
  var viewport = CGSize(width: 3024, height: 1964)
  var waits = false
  var line: MTLCommandQueue?
  static var mistElsewhere = true
  private(set) static weak var live: CloudView?
  private(set) var shade: MTLTexture?
  private(set) var gpuTime = 0.0

  private struct Frame {
    var right = SIMD4<Float>(), up = SIMD4<Float>(), ahead = SIMD4<Float>(), eye = SIMD4<Float>()
    var oldRight = SIMD4<Float>(), oldUp = SIMD4<Float>(), oldAhead = SIMD4<Float>(), oldEye = SIMD4<Float>()
    var drift = SIMD4<Float>(), oldDrift = SIMD4<Float>()
    var sky = SIMD4<Float>(), mist = SIMD4<Float>(), strike = SIMD4<Float>()
    var disc = SIMD4<Float>(), key = SIMD4<Float>(), extent = SIMD4<Float>()
    var air = SIMD4<Float>(), travel = SIMD4<Float>(), way = SIMD4<Float>()
    var size = SIMD4<UInt32>(), pace = SIMD4<UInt32>()
  }

  private struct Slot {
    let sky: MTLTexture
    let mist: MTLTexture
    let skyContents: SCNMaterialProperty
    let mistContents: SCNMaterialProperty
    var lens = SCNMatrix4Identity
    var from = SIMD3<Float>(repeating: .infinity)
  }

  private final class Progress: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = -1
    private var cost = 0.0
    func finish(_ frame: Int, _ time: Double) { lock.withLock { finished = max(finished, frame); cost = time } }
    func read() -> (Int, Double) { lock.withLock { (finished, cost) } }
  }

  private static let slots = 4
  private static let bend: Float = 1.06
  private static let boltTint = SIMD3<Float>(LightScale.linear(LightScale.lightningKelvin))
  private weak var scene: SCNScene?
  private let eye: SCNNode
  private let group = SCNNode()
  private let skyMaterial = SCNMaterial()
  private let mistMaterial = SCNMaterial()
  private var bolts = [SCNNode]()
  private var mistNode: SCNNode?
  private var skyNode: SCNNode?
  private var beat = 0
  private var lean = false
  private var mistHidden = false
  private var visible = false
  private var skyShown: simd_float4x4?
  private var mistShown: simd_float4x4?
  private var boltKey: SIMD3<Double>?
  private var boltTurn = 0
  private struct Tools: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let trace, resolve, shadow, ground, peak, raise: MTLComputePipelineState
    let rise: MTLRenderPipelineState
    let nearest: MTLDepthStencilState
    let noise, curl, blue, level, shadeA, shadeB: MTLTexture
  }

  private var tools: Tools?
  private var ground: MTLTexture?
  private(set) var peaks: MTLTexture?
  private var surveying = false
  private var surveys = 0
  private var skyTrace: MTLTexture?
  private var mistTrace: MTLTexture?
  private var swiftSky: MTLTexture?
  private var swiftMist: MTLTexture?
  private var rush = 0
  private var clarity = 1.0
  private var swift = -1
  private var ring = [Slot]()
  private var allocated = SIMD2<Int>()
  private var progress = Progress()
  private var frame = 0
  private var kept = false
  private var shown = -1
  private var old = Frame()
  private var oldSize = SIMD2<Int>()
  private var drift = SIMD3<Double>()
  private var scud = 0.0
  private var last: Double?

  init(scene: SCNScene, eye: SCNNode) {
    self.scene = scene
    self.eye = eye
    group.name = "cloud-view"
    group.castsShadow = false
    scene.rootNode.addChildNode(group)
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let made = Offstage.build { Self.prepare() }
      DispatchQueue.main.async { self?.tools = made }
    }
    for (material, reach, order, tested) in [(skyMaterial, 660, 30, true), (mistMaterial, 6, 70, false)] {
      material.lightingModel = .constant
      material.isDoubleSided = true
      material.writesToDepthBuffer = false
      material.readsFromDepthBuffer = tested
      material.blendMode = .alpha
      material.shaderModifiers = [
        .geometry: domeGeometry.replacingOccurrences(of: "CLOUDREACH", with: "\(reach).0"), .fragment: domeFragment,
      ]
      let dome = SCNSphere(radius: 1)
      dome.segmentCount = 24
      dome.firstMaterial = material
      let node = SCNNode(geometry: dome)
      node.boundingBox = (SCNVector3(-900, -900, -900), SCNVector3(900, 900, 900))
      node.renderingOrder = order
      node.castsShadow = false
      group.addChildNode(node)
      if tested { skyNode = node } else { mistNode = node }
    }
    bolts = (0..<4).map { Self.makeBolt(UInt64($0) &* 7919 &+ 5) }
    for bolt in bolts {
      bolt.isHidden = true
      group.addChildNode(bolt)
    }
    group.isHidden = true
    Self.live = self
  }

  func reset() {
    kept = false
    drift = .zero
    scud = 0
    last = nil
    boltKey = nil
    bolts.forEach { $0.isHidden = true }
  }

  func refreshGround() {
    guard !surveying, surveys < 5, let scene, let tools = tools else { return }
    surveying = true
    surveys += 1
    let root = scene.rootNode, group = group
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let map = Offstage.build { Self.survey(Self.solids(root, group), tools) }
      DispatchQueue.main.async {
        guard let self else { return }
        self.surveying = false
        guard let map else { return }
        self.surveys = 0
        self.ground = map.0
        self.peaks = map.1
      }
    }
  }

  private struct Solid: @unchecked Sendable {
    let shape: SCNGeometry
    let place: simd_float4x4
  }

  private struct Found {
    let shape: SCNGeometry
    let place: simd_float4x4
    let warp: String?
    let skins: [String?]
  }

  private static func solids(_ root: SCNNode, _ group: SCNNode) -> [Solid] {
    var found = [Found]()
    func walk(_ node: SCNNode, _ above: simd_float4x4) {
      guard !node.isHidden, node !== group, node.opacity > 0.99 else { return }
      let place = above * node.simdTransform
      if let shape = node.geometry {
        let skins = shape.materials.filter(\.writesToDepthBuffer).map { $0.shaderModifiers?[.geometry] }
        if !skins.isEmpty {
          found.append(Found(shape: shape, place: place, warp: shape.shaderModifiers?[.geometry], skins: skins))
        }
      }
      node.childNodes.forEach { walk($0, place) }
    }
    SCNTransaction.lock()
    walk(root, matrix_identity_float4x4)
    SCNTransaction.unlock()
    var known = [String: Bool]()
    func moves(_ code: String?) -> Bool {
      guard let code else { return false }
      if let seen = known[code] { return seen }
      let hit = code.range(of: #"_geometry\.position(\.\w+)?\s*[-+*]?=[^=]"#, options: .regularExpression) != nil
      known[code] = hit
      return hit
    }
    var spans = [ObjectIdentifier: Float]()
    return found.compactMap { item in
      guard !moves(item.warp), item.skins.contains(where: { !moves($0) }) else { return nil }
      let key = ObjectIdentifier(item.shape)
      let span = spans[key] ?? {
        let box = item.shape.boundingBox
        return Float(max(box.max.x - box.min.x, box.max.y - box.min.y, box.max.z - box.min.z))
      }()
      spans[key] = span
      let reach = span * simd_length(item.place.columns.0)
      return reach > 3 && reach < 5000 ? Solid(shape: item.shape, place: item.place) : nil
    }
  }

  private struct Mesh {
    let points: MTLBuffer
    let layout: SIMD4<UInt32>
    var parts = [(MTLPrimitiveType, Int, MTLIndexType, MTLBuffer)]()
  }

  private static func mesh(_ shape: SCNGeometry, _ device: MTLDevice) -> Mesh? {
    guard let source = shape.sources(for: .vertex).first, source.usesFloatComponents, source.bytesPerComponent == 4,
      source.componentsPerVector >= 3
    else { return nil }
    func copy(_ data: Data) -> MTLBuffer? {
      data.isEmpty ? nil : data.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
    }
    guard let points = copy(source.data) else { return nil }
    var mesh = Mesh(points: points, layout: SIMD4(UInt32(source.dataStride), UInt32(source.dataOffset), 0, 0))
    for element in shape.elements where element.bytesPerIndex == 2 || element.bytesPerIndex == 4 {
      let strip = element.primitiveType == .triangleStrip
      guard strip || element.primitiveType == .triangles else { continue }
      let bytes = element.data
      let count = min(strip ? element.primitiveCount + 2 : element.primitiveCount * 3, bytes.count / element.bytesPerIndex)
      guard count > 2, let order = copy(bytes) else { continue }
      mesh.parts.append((strip ? .triangleStrip : .triangle, count, element.bytesPerIndex == 2 ? .uint16 : .uint32, order))
    }
    return mesh
  }

  private static func survey(_ pieces: [Solid], _ tools: Tools) -> (MTLTexture, MTLTexture)? {
    let side = 2048, levels = 7, device = tools.device
    let deep = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: side, height: side, mipmapped: false)
    deep.usage = [.renderTarget, .shaderRead]
    deep.storageMode = .private
    let high = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: side / 4, height: side / 4, mipmapped: false)
    high.usage = [.shaderRead, .shaderWrite]
    high.storageMode = .private
    let sharp = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: side, height: side, mipmapped: true)
    sharp.mipmapLevelCount = levels
    sharp.usage = [.shaderRead, .shaderWrite, .pixelFormatView]
    sharp.storageMode = .private
    let pass = MTLRenderPassDescriptor()
    guard let depth = device.makeTexture(descriptor: deep), let target = device.makeTexture(descriptor: high),
      let tall = device.makeTexture(descriptor: sharp),
      let proof = device.makeBuffer(length: 512 * 512 * 2, options: .storageModeShared),
      let commands = tools.queue.makeCommandBuffer()
    else { return nil }
    pass.depthAttachment.texture = depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    pass.depthAttachment.storeAction = .store
    guard let draw = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
    draw.setRenderPipelineState(tools.rise)
    draw.setDepthStencilState(tools.nearest)
    var meshes = [ObjectIdentifier: Mesh?]()
    for piece in pieces {
      let key = ObjectIdentifier(piece.shape)
      if meshes[key] == nil { meshes.updateValue(mesh(piece.shape, device), forKey: key) }
      guard let mesh = meshes[key] ?? nil else { continue }
      var rise = (piece.place, mesh.layout)
      draw.setVertexBuffer(mesh.points, offset: 0, index: 0)
      draw.setVertexBytes(&rise, length: 80, index: 1)
      for (kind, count, width, order) in mesh.parts {
        draw.drawIndexedPrimitives(type: kind, indexCount: count, indexType: width, indexBuffer: order, indexBufferOffset: 0)
      }
    }
    draw.endEncoding()
    guard let encoder = commands.makeComputeCommandEncoder() else { return nil }
    var range = SIMD4<Float>(400, 1, 500, 0)
    encoder.setComputePipelineState(tools.ground)
    encoder.setTexture(depth, index: 0)
    encoder.setTexture(target, index: 1)
    encoder.setBytes(&range, length: 16, index: 0)
    encoder.dispatchThreads(MTLSize(width: side / 4, height: side / 4, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    let views = (0..<levels).compactMap {
      tall.makeTextureView(pixelFormat: .r16Float, textureType: .type2D, levels: $0..<($0 + 1), slices: 0..<1)
    }
    for (i, view) in views.enumerated() {
      encoder.setComputePipelineState(i == 0 ? tools.peak : tools.raise)
      encoder.setTexture(i == 0 ? depth : views[i - 1], index: 0)
      encoder.setTexture(view, index: 1)
      encoder.dispatchThreads(MTLSize(width: side >> i, height: side >> i, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    }
    encoder.endEncoding()
    if let copy = commands.makeBlitCommandEncoder() {
      copy.copy(
        from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
        sourceSize: MTLSize(width: 512, height: 512, depth: 1), to: proof, destinationOffset: 0,
        destinationBytesPerRow: 1024, destinationBytesPerImage: 512 * 1024)
      copy.endEncoding()
    }
    commands.commit()
    commands.waitUntilCompleted()
    return commands.status == .completed && agrees(proof) ? (target, tall) : nil
  }

  private static func agrees(_ proof: MTLBuffer) -> Bool {
    let heights = proof.contents().bindMemory(to: Float16.self, capacity: 512 * 512)
    var good = 0, total = 0
    for z in stride(from: Float(-140), through: 90, by: 23) {
      for x in stride(from: Float(-140), through: 140, by: 20) {
        let seen = Float(heights[Int((z / 640 + 0.5) * 512) * 512 + Int((x / 640 + 0.5) * 512)])
        let land = groundHeight(x, z)
        total += 1
        if seen > land - 7, seen < land + 45 { good += 1 }
      }
    }
    return good * 5 >= total * 4
  }

  func update(_ s: WeatherState, time: Double) {
    guard let tools else { return }
    if ground == nil, !surveying { refreshGround() }
    let dt = last.map { min(0.25, max(0, time - $0)) } ?? 0
    last = time
    let blow = SIMD2<Double>(Air.shared.state.blow)
    drift.x -= blow.x * dt / 80
    drift.z -= blow.y * dt / 80
    drift.y -= dt * 0.0011
    scud = (scud + simd_length(blow) * dt * 0.0016).truncatingRemainder(dividingBy: 1000)
    allocate()
    guard let skyTrace, let mistTrace, !ring.isEmpty else { return }
    let (done, cost) = progress.read()
    gpuTime = cost
    beat += 1
    let open = seesSky()
    if skyNode?.isHidden == open { skyNode?.isHidden = !open }
    let idle = Self.mistElsewhere && !open ? beat % 6 != 0 : beat % 2 == 0 && restful(s)
    if let line, let swiftSky, let swiftMist, frame - 1 - done < Self.slots - 1, let cut = open ? uncovered(max(done, swift)) : nil {
      rush = Self.slots
      if cut {
        kept = false
        clarity = 0.3
      }
      encode(s, tools, swiftSky, swiftMist, on: line)
    } else if rush > 0 {
      rush -= 1
      if let line, let swiftSky, let swiftMist, frame - 1 - done < Self.slots - 1 { encode(s, tools, swiftSky, swiftMist, on: line) }
    } else if !idle, done >= swift, frame - 1 - done < Self.slots - 2 {
      encode(s, tools, skyTrace, mistTrace)
    }
    show(s)
  }

  private static func dip(_ height: Float) -> Float {
    let t = min(1, max(0, (height - 30) / 110))
    return 0.21 * t * t * (3 - 2 * t)
  }

  private func seesSky() -> Bool {
    let m = eye.simdWorldTransform
    let tall = tan(Float(eye.camera?.fieldOfView ?? 48) * .pi / 360) * Self.bend
    let wide = tall * Float(viewport.width / max(1, viewport.height))
    let low = -Self.dip(m.columns.3.y) - 0.01
    for (x, y) in [(-wide, tall), (Float(0), tall), (wide, tall), (-wide, -tall), (wide, -tall)] {
      let v = -m.columns.2 + m.columns.0 * x + m.columns.1 * y
      if v.y / simd_length(SIMD3(v.x, v.y, v.z)) > low { return true }
    }
    return false
  }

  private func uncovered(_ ready: Int) -> Bool? {
    guard ready >= 0 else { return true }
    let slot = ring[ready % Self.slots], lens = simd_float4x4(slot.lens), m = eye.simdWorldTransform
    func axis(_ c: SIMD4<Float>) -> SIMD3<Float> { SIMD3(c.x, c.y, c.z) }
    let right = axis(lens.columns.0), up = axis(lens.columns.1), ahead = axis(lens.columns.2), look = -axis(m.columns.2)
    if simd_distance(axis(m.columns.3), slot.from) > 12 || simd_dot(ahead, simd_normalize(look)) < 0.93 { return true }
    let half = tan(Float(eye.camera?.fieldOfView ?? 48) * .pi / 360), aspect = Float(viewport.width / max(1, viewport.height))
    let level = eye.camera?.projectionDirection == .horizontal
    let wide = level ? half : half * aspect, tall = level ? half / aspect : half
    for (x, y) in [(-wide, tall), (wide, tall), (-wide, -tall), (wide, -tall)] {
      let v = look + axis(m.columns.0) * x + axis(m.columns.1) * y, w = simd_dot(v, ahead)
      if w <= 0 || abs(simd_dot(v, right)) * lens.columns.0.w > w * 1.002 || abs(simd_dot(v, up)) * lens.columns.1.w > w * 1.002 { return false }
    }
    return nil
  }

  private func restful(_ s: WeatherState) -> Bool {
    guard kept, frame > 12, !waits, s.rain < 0.08, s.flash < 0.004 else { return false }
    let pose = eye.simdWorldTransform
    let moved = simd_length(SIMD3(pose.columns.3.x - old.eye.x, pose.columns.3.y - old.eye.y, pose.columns.3.z - old.eye.z))
    let turned = -simd_dot(SIMD3(pose.columns.2.x, pose.columns.2.y, pose.columns.2.z), SIMD3(old.ahead.x, old.ahead.y, old.ahead.z))
    return turned > 0.99995 && moved < (Self.mistElsewhere ? 1 : 0.02)
  }

  private func encode(
    _ s: WeatherState, _ tools: Tools, _ skyTrace: MTLTexture, _ mistTrace: MTLTexture, on line: MTLCommandQueue? = nil
  ) {
    let q = min(1, max(0, quality), clarity)
    clarity = min(1, clarity + 0.35)
    let scale = 0.56 + 0.44 * q
    let size = SIMD2(
      max(16, Int(Double(allocated.x) * scale) / 2 * 2), max(16, Int(Double(allocated.y) * scale) / 2 * 2))
    let slot = frame % Self.slots
    let pose = eye.simdWorldTransform
    let camera = eye.camera
    let half = tan(Float(camera?.fieldOfView ?? 48) * .pi / 360) * Self.bend
    let aspect = Float(viewport.width / max(1, viewport.height))
    let wide = camera?.projectionDirection == .horizontal
    let tall = wide ? half / aspect : half
    func axis(_ c: SIMD4<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(c.x, c.y, c.z)) }
    let right = axis(pose.columns.0), up = axis(pose.columns.1), ahead = -axis(pose.columns.2)
    var f = Frame()
    f.right = SIMD4(right, tall * aspect)
    f.up = SIMD4(up, tall)
    f.ahead = SIMD4(ahead, 0)
    f.eye = pose.columns.3
    f.drift = SIMD4(SIMD3<Float>(drift), 0)
    let air = Air.shared.state
    let blow = simd_length(air.blow)
    let way = blow > 0.05 ? air.blow / blow : SIMD2(1, 0)
    f.air = air.packed
    f.travel = SIMD4(air.travel.x, air.travel.y, Self.dip(f.eye.y), Float(Site.zones[2].height))
    f.way = SIMD4(way.x, way.y, 0.15 + 0.07 * blow, Float(scud))
    f.oldRight = old.right
    f.oldUp = old.up
    f.oldAhead = old.ahead
    f.oldEye = old.eye
    f.oldDrift = old.drift
    let storm = Float(min(1, max(0, (s.cloudCover - 0.45) / 0.5)))
    f.sky = SIMD4(Float(s.cloudCover), Float(s.cloudBase) / 80, Float(HazeLaw.extinction * HazeLaw.scaleHeight * exp(-max(0, Double(pose.columns.3.y)) / HazeLaw.scaleHeight)), storm)
    f.mist = SIMD4(Float(s.fog), Float(s.wetness), Float(s.cloudBase) * 0.27, 0.35 + 0.65 * Float(s.moonlight))
    let strike = s.strike ?? SIMD3(0, 0, -400)
    f.strike = SIMD4(SIMD3<Float>(strike), 0)
    f.disc = SIMD4(LightScale.moonDisc, 0)
    f.key = SIMD4(LightScale.moonKey, 0)
    let whole = SIMD2<Float>(Float(allocated.x), Float(allocated.y))
    f.extent = SIMD4(Float(oldSize.x) / whole.x, Float(oldSize.y) / whole.y, kept ? 1 : 0, Self.mistElsewhere ? -1 : ground != nil && peaks != nil ? 1 : 0)
    f.size = SIMD4(UInt32(size.x), UInt32(size.y), UInt32(size.x / 2), UInt32(size.y / 2))
    let spots: [SIMD2<UInt32>] = [SIMD2(0, 0), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 1)]
    let spot = spots[frame % 4]
    f.pace = SIMD4(UInt32(frame / 4 % 1024), spot.x, spot.y, UInt32(24 + 20 * q))

    guard let commands = (line ?? tools.queue).makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return }
    encoder.setBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
    encoder.setComputePipelineState(tools.trace)
    encoder.setTextures([skyTrace, mistTrace, tools.noise, tools.curl, ground ?? tools.level, tools.blue, peaks ?? tools.level], range: 0..<7)
    let group = MTLSize(width: 8, height: 8, depth: 1)
    encoder.dispatchThreads(MTLSize(width: size.x / 2, height: size.y / 2, depth: 1), threadsPerThreadgroup: group)
    encoder.setComputePipelineState(tools.resolve)
    let before = ring[(slot + Self.slots - 1) % Self.slots]
    encoder.setTextures([skyTrace, mistTrace, before.sky, before.mist, ring[slot].sky, ring[slot].mist], range: 0..<6)
    encoder.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: group)
    if line == nil, Self.mistElsewhere, frame % 6 == 0 || skyNode?.isHidden == true {
      let target = shade === tools.shadeA ? tools.shadeB : tools.shadeA
      encoder.setComputePipelineState(tools.shadow)
      encoder.setTextures([target, tools.noise, tools.curl], range: 0..<3)
      encoder.dispatchThreads(MTLSize(width: 256, height: 256, depth: 1), threadsPerThreadgroup: group)
      commands.addCompletedHandler { [weak self] _ in DispatchQueue.main.async { self?.shade = target } }
    }
    encoder.endEncoding()
    let progress = progress, number = frame
    commands.addCompletedHandler { progress.finish(number, $0.gpuEndTime - $0.gpuStartTime) }
    commands.commit()
    if waits {
      commands.waitUntilCompleted()
      progress.finish(number, commands.gpuEndTime - commands.gpuStartTime)
    }
    let extent = SIMD2<Float>(Float(size.x), Float(size.y)) / whole
    ring[slot].lens = SCNMatrix4(
      simd_float4x4(
        SIMD4(right, 1 / f.right.w), SIMD4(up, 1 / f.up.w), SIMD4(ahead, 0),
        SIMD4(lowHalf: extent, highHalf: extent - 0.5 / whole)))
    ring[slot].from = SIMD3(f.eye.x, f.eye.y, f.eye.z)
    if line != nil { swift = frame }
    old = f
    oldSize = size
    kept = true
    frame += 1
  }

  private func show(_ s: WeatherState) {
    let done = max(progress.read().0, swift)
    guard done >= 0 else { return }
    let slot = ring[done % Self.slots]
    if done != shown {
      shown = done
      skyMaterial.setValue(slot.skyContents, forKey: "cloudMap")
      let lens = NSValue(scnMatrix4: slot.lens)
      skyMaterial.setValue(lens, forKey: "cloudLens")
      if !Self.mistElsewhere {
        mistMaterial.setValue(slot.mistContents, forKey: "cloudMap")
        mistMaterial.setValue(lens, forKey: "cloudLens")
      }
    }
    let moonlight = Float(s.moonlight), storm = Float(min(1, max(0, (s.cloudCover - 0.45) / 0.5)))
    let flash = Float(s.flash)
    let beam = SIMD3<Float>(SkyCycle.moonLight) * 0.74 * (0.22 + 0.78 * moonlight)
    let glow = SIMD3<Float>(SkyCycle.boltLight) * 0.12 * flash
    let dim = 1 - 0.42 * storm
    let sun = LightScale.sunDirection(SkyCycle.night)
    let rise = min(1, max(0, (sun.y + 0.18) / 0.18))
    let east = SIMD4<Float>(sun, rise * rise * (1 - 0.6 * storm))
    let skyTint = simd_float4x4(
      SIMD4(beam, 0), SIMD4(SIMD3<Float>(SkyCycle.zenith + SkyCycle.horizon * 0.3) * dim, 0), SIMD4(glow, 0), east)
    let mistTint = simd_float4x4(
      SIMD4(beam * 0.13, 0), SIMD4(SIMD3<Float>(SkyCycle.horizon) * dim, 0), SIMD4(glow * 0.6, 0), east)
    if differs(skyTint, skyShown) {
      skyShown = skyTint
      skyMaterial.setValue(NSValue(scnMatrix4: SCNMatrix4(skyTint)), forKey: "cloudTint")
    }
    if !Self.mistElsewhere, differs(mistTint, mistShown) {
      mistShown = mistTint
      mistMaterial.setValue(NSValue(scnMatrix4: SCNMatrix4(mistTint)), forKey: "cloudTint")
    }
    if mistHidden != Self.mistElsewhere {
      mistHidden = Self.mistElsewhere
      mistNode?.isHidden = mistHidden
    }
    if !visible {
      visible = true
      group.isHidden = false
    }
    strike(s)
  }

  private func differs(_ a: simd_float4x4, _ b: simd_float4x4?) -> Bool {
    guard let b else { return true }
    let d = a - b
    return max(simd_reduce_max(abs(d.columns.0)), simd_reduce_max(abs(d.columns.1)), simd_reduce_max(abs(d.columns.2)), simd_reduce_max(abs(d.columns.3)) * 0.05) > 0.0001
  }

  private func strike(_ s: WeatherState) {
    guard let place = s.strike, s.flash > 0.004 else {
      if boltKey != nil {
        boltKey = nil
        bolts.forEach { $0.isHidden = true }
      }
      return
    }
    if boltKey != place {
      boltKey = place
      bolts.forEach { $0.isHidden = true }
      boltTurn = Int(abs(place.x * 13 + place.z * 7)) % bolts.count
      let node = bolts[boltTurn]
      let from = SIMD3<Double>(eye.simdWorldPosition)
      var offset = SIMD2(place.x - from.x, place.z - from.z)
      let span = simd_length(offset)
      if span > 590 { offset *= 590 / span }
      node.position = SCNVector3(from.x + offset.x, 0, from.z + offset.y)
      let height = s.cloudBase + 12
      node.scale = SCNVector3(height, height, height)
      node.isHidden = false
    }
    bolts[boltTurn].opacity = CGFloat(min(1, pow(s.flash, 1.6) * 1.3))
  }

  private func allocate() {
    guard let device = tools?.device else { return }
    let wide = max(64, Int(viewport.width / 3) / 2 * 2), high = max(64, Int(viewport.height / 3) / 2 * 2)
    guard allocated != SIMD2(wide, high) || lean != Self.mistElsewhere else { return }
    lean = Self.mistElsewhere
    let (across, tall) = lean ? (2, 2) : (wide, high)
    func make(_ w: Int, _ h: Int) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
      d.usage = [.shaderRead, .shaderWrite]
      d.storageMode = .private
      return device.makeTexture(descriptor: d)
    }
    var fresh = [Slot]()
    for _ in 0..<Self.slots {
      guard let sky = make(wide, high), let mist = make(across, tall) else { return }
      fresh.append(
        Slot(sky: sky, mist: mist, skyContents: SCNMaterialProperty(contents: sky), mistContents: SCNMaterialProperty(contents: mist)))
    }
    skyTrace = make(wide / 2, high / 2)
    mistTrace = make(lean ? 2 : wide / 2, lean ? 2 : high / 2)
    swiftSky = make(wide / 2, high / 2)
    swiftMist = make(lean ? 2 : wide / 2, lean ? 2 : high / 2)
    rush = 0
    swift = -1
    ring = fresh
    allocated = SIMD2(wide, high)
    progress = Progress()
    frame = 0
    shown = -1
    kept = false
  }

  private static func prepare() -> Tools? {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
      let library = try? device.makeLibrary(source: cloudKernels, options: nil),
      let commands = queue.makeCommandBuffer()
    else { return nil }
    func pipeline(_ name: String) -> MTLComputePipelineState? {
      library.makeFunction(name: name).flatMap { try? device.makeComputePipelineState(function: $0) }
    }
    guard let volumePipeline = pipeline("bakeVolume"), let curlPipeline = pipeline("bakeCurl"),
      let encoder = commands.makeComputeCommandEncoder()
    else { return nil }
    let deep = MTLTextureDescriptor()
    deep.textureType = .type3D
    deep.pixelFormat = .rgba8Unorm
    deep.width = 128
    deep.height = 128
    deep.depth = 128
    deep.usage = [.shaderRead, .shaderWrite]
    deep.storageMode = .private
    let flat = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 128, height: 128, mipmapped: false)
    flat.usage = [.shaderRead, .shaderWrite]
    flat.storageMode = .private
    let dots = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: 64, height: 64, mipmapped: false)
    dots.usage = .shaderRead
    dots.storageMode = .shared
    let plain = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: 64, height: 64, mipmapped: true)
    plain.mipmapLevelCount = 7
    plain.usage = .shaderRead
    plain.storageMode = .shared
    let cast = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: 256, height: 256, mipmapped: false)
    cast.usage = [.shaderRead, .shaderWrite]
    cast.storageMode = .private
    let depth = MTLDepthStencilDescriptor()
    depth.depthCompareFunction = .less
    depth.isDepthWriteEnabled = true
    let flatten = MTLRenderPipelineDescriptor()
    flatten.vertexFunction = library.makeFunction(name: "riseVertex")
    flatten.depthAttachmentPixelFormat = .depth32Float
    guard let noise = device.makeTexture(descriptor: deep), let curl = device.makeTexture(descriptor: flat),
      let blue = device.makeTexture(descriptor: dots), let level = device.makeTexture(descriptor: plain),
      let shadeA = device.makeTexture(descriptor: cast), let shadeB = device.makeTexture(descriptor: cast),
      let trace = pipeline("trace"), let resolve = pipeline("resolve"), let shadow = pipeline("shadeGround"), let ground = pipeline("bakeGround"),
      let peak = pipeline("bakePeaks"), let raise = pipeline("raisePeaks"),
      let rise = try? device.makeRenderPipelineState(descriptor: flatten),
      let nearest = device.makeDepthStencilState(descriptor: depth)
    else {
      encoder.endEncoding()
      return nil
    }
    let empty = [UInt16](repeating: 0, count: 64 * 64)
    for i in 0..<7 {
      level.replace(region: MTLRegionMake2D(0, 0, 64 >> i, 64 >> i), mipmapLevel: i, withBytes: empty, bytesPerRow: 128 >> i)
    }
    let cube = MTLSize(width: 4, height: 4, depth: 4)
    encoder.setComputePipelineState(volumePipeline)
    encoder.setTexture(noise, index: 0)
    encoder.dispatchThreads(MTLSize(width: 128, height: 128, depth: 128), threadsPerThreadgroup: cube)
    encoder.setComputePipelineState(curlPipeline)
    encoder.setTexture(curl, index: 0)
    encoder.dispatchThreads(MTLSize(width: 128, height: 128, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    encoder.endEncoding()
    commands.commit()
    var ranks = scatter()
    blue.replace(region: MTLRegionMake2D(0, 0, 64, 64), mipmapLevel: 0, withBytes: &ranks, bytesPerRow: 128)
    return Tools(
      device: device, queue: queue, trace: trace, resolve: resolve, shadow: shadow, ground: ground, peak: peak, raise: raise, rise: rise,
      nearest: nearest, noise: noise, curl: curl, blue: blue, level: level, shadeA: shadeA, shadeB: shadeB)
  }

  private static func scatter() -> [UInt16] {
    let side = 64, reach = 8
    var energy = [Float](repeating: 0, count: side * side)
    var ranks = [UInt16](repeating: 0, count: side * side)
    var taken = [Bool](repeating: false, count: side * side)
    var seed: UInt32 = 2463534242
    for i in energy.indices {
      seed ^= seed << 13
      seed ^= seed >> 17
      seed ^= seed << 5
      energy[i] = Float(seed >> 8) * 1e-10
    }
    let kernel = (-reach...reach).flatMap { y in (-reach...reach).map { x in exp(-Float(x * x + y * y) / 4.4) } }
    energy.withUnsafeMutableBufferPointer { field in
      for rank in 0..<(side * side) {
        var best = Float.infinity, spot = 0
        for i in 0..<(side * side) where !taken[i] && field[i] < best {
          best = field[i]
          spot = i
        }
        taken[spot] = true
        ranks[spot] = UInt16(rank * 16 + 8)
        let cx = spot % side, cy = spot / side
        var k = 0
        for y in -reach...reach {
          let row = ((cy + y) & 63) * side
          for x in -reach...reach {
            field[row + ((cx + x) & 63)] += kernel[k]
            k += 1
          }
        }
      }
    }
    return ranks
  }

  private static func makeBolt(_ seed: UInt64) -> SCNNode {
    var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    func roll() -> Float {
      state ^= state << 13
      state ^= state >> 7
      state ^= state << 17
      return Float(state >> 40) / 16_777_216
    }
    var points = [SCNVector3](), indices = [UInt32]()
    func ribbon(_ path: [SIMD3<Float>], _ width: Float) {
      for i in 0..<(path.count - 1) {
        let a = path[i], b = path[i + 1]
        let fade = 1 - 0.6 * Float(i) / Float(path.count)
        for side in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 0, 1)] {
          let base = UInt32(points.count)
          let w = side * width * fade
          points += [SCNVector3(a - w), SCNVector3(a + w), SCNVector3(b - w), SCNVector3(b + w)]
          indices += [base, base + 1, base + 2, base + 2, base + 1, base + 3]
        }
      }
    }
    func walk(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ depth: Int, _ sway: Float) -> [SIMD3<Float>] {
      var path = [from, to], bend = sway
      for _ in 0..<depth {
        var next = [path[0]]
        for i in 1..<path.count {
          let push = SIMD3<Float>(roll() - 0.5, (roll() - 0.5) * 0.4, roll() - 0.5) * bend
          next += [(path[i - 1] + path[i]) * 0.5 + push, path[i]]
        }
        path = next
        bend *= 0.55
      }
      return path
    }
    let trunk = walk(SIMD3((roll() - 0.5) * 0.3, 1, (roll() - 0.5) * 0.3), .zero, 6, 0.24)
    ribbon(trunk, 0.0013)
    for _ in 0..<6 {
      let start = trunk[4 + Int(roll() * 44)]
      let length = 0.12 + 0.24 * roll()
      let aim = SIMD3<Float>((roll() - 0.5) * 1.5, -0.5 - 0.6 * roll(), (roll() - 0.5) * 1.5) * length
      ribbon(walk(start, start + aim, 4, 0.09), 0.0007)
    }
    let shape = SCNGeometry(
      sources: [SCNGeometrySource(vertices: points)], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    let material = SCNMaterial()
    material.lightingModel = .constant
    let tone = boltTint * Float(LightScale.boltRadiance) * 0.5
    material.shaderModifiers = [.fragment: "_output.color = float4(float3(\(tone.x), \(tone.y), \(tone.z)) * _output.color.a, 0.0);"]
    material.isDoubleSided = true
    material.blendMode = .add
    material.writesToDepthBuffer = false
    shape.materials = [material]
    let node = SCNNode(geometry: shape)
    node.castsShadow = false
    node.renderingOrder = 35
    return node
  }
}
