import AppKit
import Metal
import QuartzCore
import SceneKit
import simd

enum LightScale {
    static let metersPerUnit = 1.0
    static let luxPerSceneUnit = 0.25
    static let diffuseWhite = 1.0
    static let middleGrey = 0.18
    static let exposureEV = 0.0
    static let whitePoint = 16.0
    static let whiteBalance = 3400.0
    static let sensorOverlap = 0.15

    static let moonIlluminance = 1.1
    static let moonDiffusion = 0.05
    static let skyGain = 0.20
    static let ambientShare = 0.20
    static let lightningIlluminance = 8.0
    static let moonDirection = simd_normalize(SIMD3<Float>(-0.80, 0.50, 0.33))
    static let moonDisc = moonDirection
    static let moonKey = moonDirection
    static let shadedTorches = 4
    static let shadedShare = 0.65
    static let listedLights = 7
    static let restingIntensity = 0.01
    static let moonRadius = 0.0045
    static let sunGain = 11.0
    static let speedOfSound = 343.0
    static let airForwardBias = 0.6

    static let flameCompression = 0.0625
    static let candleCandela = 1.0
    static let lanternCandela = 10.0
    static let torchCandela = 80.0
    static let brazierCandela = 250.0
    static let bonfireCandela = 1500.0
    static let blastCandela = 8000.0

    static let moonDiscRadiance = 5.0
    static let flameCoreRadiance = 12.0
    static let flameEdgeRadiance = 4.0
    static let emberRadiance = 2.0
    static let windowRadiance = 1.6
    static let boltRadiance = 48.0

    static let moonKelvin = 4150.0
    static let lightningKelvin = 4600.0
    static let flameKelvin = 1900.0
    static let emberKelvin = 1670.0

    static func distantIntensity(_ illuminance: Double) -> CGFloat { CGFloat(illuminance * 1000) }
    static func atOneMetre(_ candela: Double) -> Double { candela * flameCompression / luxPerSceneUnit }
    static func pointIntensity(_ candela: Double) -> CGFloat { CGFloat(atOneMetre(candela) * .pi) }
    static func reach(_ candela: Double) -> CGFloat { CGFloat(min(45, (atOneMetre(candela) / 0.02).squareRoot())) }

    static func sunDirection(_ night: Double) -> SIMD3<Float> {
        let climb = (-11 + 9.6 * min(1, max(0, night))) * .pi / 180
        let bearing = 75 * Double.pi / 180
        return SIMD3<Float>(SIMD3(sin(bearing) * cos(climb), sin(climb), -cos(bearing) * cos(climb)))
    }

    static func thunderDelay(_ metres: Double) -> Double { metres / speedOfSound }

    static func flicker(_ time: Double, seed: Double, width: Double = 0.12) -> Double {
        func hash(_ n: Double) -> Double {
            let v = sin(n * 127.1 + seed * 311.7) * 43758.5453
            return v - floor(v)
        }
        func noise(_ x: Double) -> Double {
            let i = floor(x), f = x - i
            return hash(i) + (hash(i + 1) - hash(i)) * f * f * (3 - 2 * f) - 0.5
        }
        let puff = 1.5 / max(width, 0.01).squareRoot()
        let body = noise(time * puff) * 0.26 + noise(time * puff * 2.3 + 40) * 0.17 + noise(time * puff * 5.1 + 90) * 0.10
        let gust = max(0, noise(time * 0.45 + 200) - 0.18) * 1.1
        return min(1.3, max(0.5, 1.03 + body - gust))
    }

    static func shadedFlame(_ candela: Double, kelvin: Double = flameKelvin) -> SCNLight {
        let light = flame(candela, kelvin: kelvin)
        light.type = .spot
        light.spotInnerAngle = 100
        light.spotOuterAngle = 150
        light.castsShadow = true
        light.shadowMode = .forward
        light.shadowMapSize = CGSize(width: 512, height: 512)
        light.shadowSampleCount = 8
        light.shadowRadius = 4
        light.shadowBias = 2
        light.shadowColor = NSColor.black
        light.zNear = 0.6
        light.zFar = 28
        return light
    }

    static func linear(_ kelvin: Double) -> SIMD3<Double> {
        func body(_ t: Double) -> SIMD3<Double> {
            let a = 1000 / min(15000, max(1667, t))
            let x = t < 4000
                ? -0.2661239 * a * a * a - 0.2343589 * a * a + 0.8776956 * a + 0.179910
                : -3.0258469 * a * a * a + 2.1070379 * a * a + 0.2226347 * a + 0.240390
            let y = t < 2222
                ? -1.1063814 * x * x * x - 1.34811020 * x * x + 2.18555832 * x - 0.20219683
                : t < 4000
                ? -0.9549476 * x * x * x - 1.37418593 * x * x + 2.09137015 * x - 0.16748867
                : 3.0817580 * x * x * x - 5.87338670 * x * x + 3.75112997 * x - 0.37001483
            let p = SIMD3(x / y, 1, (1 - x - y) / y)
            return SIMD3(
                max(0.004, 3.2406 * p.x - 1.5372 * p.y - 0.4986 * p.z),
                max(0.004, -0.9689 * p.x + 1.8758 * p.y + 0.0415 * p.z),
                max(0.004, 0.0557 * p.x - 0.2040 * p.y + 1.0570 * p.z))
        }
        var c = body(kelvin) / body(whiteBalance)
        c += (simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) - c) * sensorOverlap
        return c / c.max()
    }

    static func color(_ kelvin: Double, radiance: Double = 1) -> NSColor {
        let c = linear(kelvin) * radiance
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        return NSColor(cgColor: CGColor(colorSpace: space, components: [c.x, c.y, c.z, 1])!)!
    }

    static func flame(_ candela: Double, kelvin: Double = flameKelvin) -> SCNLight {
        let light = SCNLight()
        light.type = .omni
        light.color = color(kelvin)
        light.intensity = pointIntensity(candela)
        light.attenuationStartDistance = 0
        light.attenuationEndDistance = reach(candela)
        light.attenuationFalloffExponent = 2
        light.castsShadow = false
        return light
    }
}

private let skyShader = """
#include <metal_stdlib>
using namespace metal;

struct SkyUniforms { float4 sun; float4 haze; float4 light; float4 key; float4 dawn; float4 mode; };
struct SkyMeter { float4 horizon; float4 zenith; };

static float3 hash33(int3 c, int period) {
    c = ((c % period) + period) % period;
    uint3 q = uint3(c) * uint3(1597334673u, 3812015801u, 2798796415u);
    uint n = q.x ^ q.y ^ q.z;
    uint3 r = n * uint3(1597334673u, 3812015801u, 2798796415u);
    r ^= r >> 15;
    r *= 2246822519u;
    r ^= r >> 13;
    return float3(r >> 8) / 16777215.0;
}

static float gradient3(float3 p, int period) {
    int3 i = int3(floor(p));
    float3 f = fract(p);
    float3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float v[8];
    for (int k = 0; k < 8; ++k) {
        int3 o = int3(k & 1, (k >> 1) & 1, k >> 2);
        v[k] = dot(normalize(hash33(i + o, period) - 0.4999), f - float3(o));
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
                float3 r = float3(o) + hash33(i + o, period) - f;
                best = min(best, dot(r, r));
            }
    return 1.0 - sqrt(best);
}

kernel void bakeNoise(texture3d<float, access::write> target [[texture(0)]],
                      uint3 id [[thread_position_in_grid]]) {
    float3 p = (float3(id) + 0.5) / float(target.get_width());
    float g = 0.0, amp = 0.55;
    for (int k = 0; k < 4; ++k) {
        int period = 4 << k;
        g += gradient3(p * float(period), period) * amp;
        amp *= 0.5;
    }
    float w = cells(p * 5.0, 5) * 0.62 + cells(p * 10.0, 10) * 0.26 + cells(p * 20.0, 20) * 0.12;
    float fine = cells(p * 8.0, 8) * 0.55 + cells(p * 16.0, 16) * 0.3 + cells(p * 32.0, 32) * 0.15;
    target.write(float4(saturate(g * 0.9 + 0.5), saturate(w), saturate(fine), 1.0), id);
}

constexpr sampler wrap(filter::linear, address::repeat);
constant float planet = 900.0;
constant float cloudBase = 1.45;
constant float cloudTop = 3.9;

static float shell(float dy, float h) {
    float b = planet * dy;
    return sqrt(max(b * b + 2.0 * planet * h + h * h, 0.0)) - b;
}

static float density(float3 p, texture3d<float> noise, bool fine) {
    float h = (length(p + float3(0.0, planet, 0.0)) - planet - cloudBase) / (cloudTop - cloudBase);
    if (h <= 0.0 || h >= 1.0) return 0.0;
    float3 q = float3(p.x, p.y, p.z);
    float weather = noise.sample(wrap, float3(q.x * 0.031 + 0.17, 0.37, q.z * 0.031 + 0.61), level(0)).r;
    float cover = smoothstep(0.30, 0.60, weather);
    float4 n = noise.sample(wrap, q * float3(0.115, 0.13, 0.115) + 0.23, level(0));
    float profile = smoothstep(0.0, 0.09, h) * (1.0 - smoothstep(0.18 + 0.55 * cover, 0.35 + 0.65 * cover, h));
    float shape = (n.g * 0.68 + n.r * 0.44) * profile;
    float d = shape - (0.72 - 0.38 * cover);
    if (d <= 0.0) return 0.0;
    if (fine) {
        float e = noise.sample(wrap, q * 0.62 + 0.4, level(0)).b;
        float e2 = noise.sample(wrap, q * 1.7 + 0.1, level(0)).b;
        d -= (1.0 - e) * 0.13 + (1.0 - e2) * 0.055;
    }
    return saturate(d * 5.0);
}

constant float earth = 6371.0;
constant float airTop = 6431.0;
constant float3 rayleigh = float3(0.0058, 0.0135, 0.0331);
constant float3 ozone = float3(0.00065, 0.00188, 0.000085);
constant float aerosol = 0.008;

static float3 airAt(float h) {
    return float3(exp(-max(h, 0.0) / 8.0), exp(-max(h, 0.0) / 1.2), max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}

static float leaveAir(float3 p, float3 d) {
    float b = dot(p, d);
    return -b + sqrt(max(b * b - dot(p, p) + airTop * airTop, 0.0));
}

static float3 fadeAir(float3 od) {
    return exp(-(rayleigh * od.x + aerosol * 1.1 * od.y + ozone * od.z));
}

static float3 lightAt(float3 p, float3 l) {
    float b = dot(p, l);
    if (b < 0.0 && b * b - dot(p, p) + earth * earth > 0.0) return 0.0;
    float hop = leaveAir(p, l) / 12.0;
    float3 od = 0.0;
    for (int i = 0; i < 12; ++i) od += airAt(length(p + l * (float(i) + 0.5) * hop) - earth) * hop;
    return fadeAir(od);
}

static float3 scatterFrom(float3 d, float3 l, float mie) {
    float3 p = float3(0.0, earth + 0.8, 0.0);
    d = normalize(float3(d.x, max(d.y, 0.012), d.z));
    float reach = leaveAir(p, d), mu = dot(d, l), before = 0.0;
    float pr = 3.0 / (16.0 * M_PI_F) * (1.0 + mu * mu);
    float g = 0.76;
    float pm = (1.0 - g * g) / (4.0 * M_PI_F * pow(max(1.0 + g * g - 2.0 * g * mu, 0.0001), 1.5));
    float3 od = 0.0, sum = 0.0;
    float3 around = (lightAt(float3(0.0, earth + 9.0, 0.0), l) * 0.34 + lightAt(float3(0.0, earth + 22.0, 0.0), l) * 0.12) * float3(0.55, 0.95, 1.75);
    for (int i = 0; i < 24; ++i) {
        float t = reach * pow(float(i + 1) / 24.0, 2.2);
        float hop = t - before;
        float3 q = p + d * (before + hop * 0.5);
        before = t;
        float3 air = airAt(length(q) - earth);
        od += air * hop * 0.5;
        float3 seen = fadeAir(od) * hop;
        sum += lightAt(q, l) * (rayleigh * air.x * pr + mie * air.y * pm) * seen;
        sum += around * (rayleigh * air.x + mie * air.y) * seen / (4.0 * M_PI_F);
        od += air * hop * 0.5;
    }
    return sum * M_PI_F;
}

static float3 airGlow(float3 d, constant SkyUniforms &u) {
    float3 c = scatterFrom(d, normalize(u.sun.xyz), aerosol) * u.light.rgb * u.key.w * u.haze.y;
    if (u.dawn.w > 0.0) c += scatterFrom(d, normalize(u.dawn.xyz), aerosol) * float3(0.62, 0.95, 1.12) * u.dawn.w;
    c += float3(0.0026, 0.0029, 0.0032);
    return mix(float3(dot(c, float3(0.2126, 0.7152, 0.0722))), c, 0.45);
}

static float lobe(float mu, float g) {
    return (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * mu, 0.001), 1.5);
}

constexpr sampler smoothly(filter::linear);

static float3 openAir(float3 d, texturecube<float> air) {
    return air.sample(smoothly, normalize(float3(d.x, max(d.y, 0.0), -d.z)), level(0)).rgb;
}

static float3 sky(float3 d, float3 sun, constant SkyMeter &meter, float4 moon, texture3d<float> noise,
                  texturecube<float> air, bool detailed, bool cloudy, float jitter) {
    float mu = dot(d, sun);
    float3 haze = meter.horizon.xyz;
    float3 clear = openAir(d, air);
    float3 c = clear;
    float clearing = smoothstep(0.9965, 0.99965, mu);
    if (d.y > 0.004) {
        float2 p = d.xz / (d.y + 0.14);
        float2 w = float2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6);
        float wisp = noise.sample(wrap, float3(w.x * 0.05, 0.2, w.y * 0.19), level(0)).r * 0.6
                   + noise.sample(wrap, float3(w.x * 0.14 + 0.3, 0.7, w.y * 0.6), level(0)).r * 0.4;
        float cirrus = smoothstep(0.50, 0.72, wisp) * smoothstep(0.06, 0.32, d.y) * 0.42;
        c = mix(c, (meter.zenith.xyz * 1.6 + moon.rgb * 0.42 * (pow(saturate(mu * 0.5 + 0.5), 6.0) + 0.9 * pow(saturate(mu), 260.0))), cirrus * (cloudy ? 1.0 : 0.35));
        if (cloudy) {

        float start = shell(d.y, cloudBase);
        float finish = min(shell(d.y, cloudTop), start + 16.0);
        int steps = detailed ? 112 : 24;
        float stride = (finish - start) / float(steps);
        float phase = lobe(mu, 0.62) * 0.42 + lobe(mu, -0.18) * 0.58;
        float3 light = mix(moon.rgb, float3(dot(moon.rgb, float3(0.2126, 0.7152, 0.0722))), 0.25) * 1.05;
        float transmit = 1.0, weight = 0.0, reach = 0.0;
        float3 sum = 0.0;
        for (int i = 0; i < steps; ++i) {
            float t = start + (float(i) + jitter) * stride;
            float3 q = d * t;
            float amount = density(q, noise, true) * (1.0 - 0.86 * clearing);
            if (amount < 0.002) continue;
            float depth = 0.0, hop = 0.10;
            float3 l = q;
            for (int k = 0; k < 5; ++k) {
                l += sun * hop;
                depth += density(l, noise, k < 2) * hop;
                hop *= 1.75;
            }
            float h = saturate((length(q + float3(0.0, planet, 0.0)) - planet - cloudBase) / (cloudTop - cloudBase));
            float direct = exp(-depth * 7.0) + 0.28 * exp(-depth * 1.9);
            direct *= mix(1.0, 1.0 - exp(-amount * 7.0), 0.55);
            float3 ambient = (haze * 0.42 + meter.zenith.xyz * mix(0.5, 2.4, h));
            float3 glow = light * direct * phase + ambient;
            float pass = exp(-amount * stride * 8.5);
            float gain = transmit * (1.0 - pass);
            sum += glow * gain;
            reach += t * gain;
            weight += gain;
            transmit *= pass;
            if (transmit < 0.01) break;
        }
        if (weight > 0.001) {
            float far = 1.0 - exp(-max(reach / weight - 5.0, 0.0) * 0.028);
            float3 cloud = mix(sum / weight, clear, far);
            c = mix(c, cloud, weight * smoothstep(0.004, 0.05, d.y));
        }
        }
    }
    float mist = 1.0 - smoothstep(-0.02, 0.10, d.y);
    float3 veil = haze * (detailed ? 1.6 : 1.0) * (1.0 + 0.7 * pow(saturate(mu), 5.0) * smoothstep(-0.12, 0.03, d.y));
    c = mix(c, veil, mist * (detailed ? 0.40 : 0.80));
    if (detailed) c *= 1.5 - 0.45 * smoothstep(0.0, 0.26, -d.y);
    return clamp(c, 0.0, 64.0);
}

static float3 facing(uint3 id, float size) {
    float2 p = (float2(id.xy) + 0.5) / size * 2.0 - 1.0;
    float3 d;
    switch (id.z) {
        case 0: d = float3(1.0, -p.y, -p.x); break;
        case 1: d = float3(-1.0, -p.y, p.x); break;
        case 2: d = float3(p.x, 1.0, p.y); break;
        case 3: d = float3(p.x, -1.0, -p.y); break;
        case 4: d = float3(p.x, -p.y, 1.0); break;
        default: d = float3(-p.x, -p.y, -1.0); break;
    }
    d.z = -d.z;
    return normalize(d);
}

kernel void bakeAir(texture2d_array<float, access::write> target [[texture(0)]],
                    constant SkyUniforms &u [[buffer(0)]],
                    uint3 id [[thread_position_in_grid]]) {
    target.write(float4(airGlow(facing(id, float(target.get_width())), u), 1.0), id.xy, id.z);
}

kernel void meterSky(texturecube<float> air [[texture(0)]],
                     constant SkyUniforms &u [[buffer(0)]],
                     device SkyMeter &meter [[buffer(1)]],
                     uint id [[thread_position_in_grid]]) {
    float3 low = 0.0, high = 0.0;
    for (int i = 0; i < 64; ++i) {
        float a = (float(i) + 0.5) / 64.0 * 2.0 * M_PI_F;
        for (int k = 0; k < 3; ++k) low += openAir(normalize(float3(cos(a), 0.03 + 0.035 * float(k), sin(a))), air);
        for (int k = 0; k < 3; ++k) high += openAir(normalize(float3(cos(a), 0.9 + 1.2 * float(k), sin(a))), air);
    }
    meter.horizon = float4(low / 192.0 * u.haze.x, 1.0);
    meter.zenith = float4(high / 192.0, 1.0);
}

kernel void bakeSky(texture2d_array<float, access::write> target [[texture(0)]],
                    texture3d<float> noise [[texture(1)]],
                    texturecube<float> air [[texture(2)]],
                    constant SkyUniforms &u [[buffer(0)]],
                    constant SkyMeter &meter [[buffer(1)]],
                    constant uint &face [[buffer(2)]],
                    uint3 id [[thread_position_in_grid]]) {
    id.z += face;
    float size = float(target.get_width());
    float3 d = facing(id, size);
    bool detailed = size > 512.0;
    float grain = fract(52.9829189 * fract(dot(float2(id.xy), float2(0.06711056, 0.00583715))));
    float3 c = sky(d, normalize(u.sun.xyz), meter, float4(u.light.rgb * u.key.w, u.light.w), noise, air, detailed, !detailed || u.mode.x > 0.5, grain);
    if (!detailed) {
        float2 side = d.xz / max(length(d.xz), 0.001);
        float2 from = u.key.xz / max(length(u.key.xz), 0.001);
        float facing = saturate(dot(-side, from) * 0.8 + 0.2);
        float3 slope = u.light.rgb * u.key.w * 0.12 * (0.10 + 0.90 * facing) + meter.horizon.xyz * 0.35;
        c = mix(slope, c, smoothstep(0.16, 0.34, d.y));
    }
    if (!detailed && d.y < 0.0) c = mix(c, u.light.rgb * float3(0.17, 0.16, 0.10) * u.haze.w, smoothstep(0.0, 0.3, -d.y));
    c *= 1.0 + (grain - 0.5) * 0.012;
    target.write(float4(c, 1.0), id.xy, id.z);
}
"""

private struct SkyUniforms {
    var sun: SIMD4<Float>
    var haze: SIMD4<Float>
    var light: SIMD4<Float>
    var key: SIMD4<Float>
    var dawn: SIMD4<Float>
    var mode: SIMD4<Float>
}

private struct SkyMeter {
    var horizon = SIMD4<Float>(0.022, 0.026, 0.032, 1)
    var zenith = SIMD4<Float>(0.03, 0.04, 0.06, 1)
}

final class SkyDome {
    let background: MTLTexture
    let environment: MTLTexture
    private let queue: MTLCommandQueue
    private let air: MTLTexture
    private let noise: MTLTexture
    private let airPipeline: MTLComputePipelineState
    private let meterPipeline: MTLComputePipelineState
    private let skyPipeline: MTLComputePipelineState
    private let meter: MTLBuffer
    private let clouds: Bool
    private var uniforms: SkyUniforms
    private var face = 6
    private var pending: MTLCommandBuffer?

    var horizon: SIMD3<Double> { read(0) }
    var zenith: SIMD3<Double> { read(1) }
    var settled: Bool { face == 6 && (pending?.status ?? .completed) == .completed }

    private func read(_ k: Int) -> SIMD3<Double> {
        let v = meter.contents().bindMemory(to: SIMD4<Float>.self, capacity: 2)[k]
        return SIMD3(Double(v.x), Double(v.y), Double(v.z))
    }

    init?(clouds: Bool) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = try? device.makeLibrary(source: skyShader, options: nil),
              let queue = device.makeCommandQueue() else { return nil }
        func pipeline(_ name: String) -> MTLComputePipelineState? {
            library.makeFunction(name: name).flatMap { try? device.makeComputePipelineState(function: $0) }
        }
        func cube(_ size: Int, _ format: MTLPixelFormat, _ mips: Bool) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: format, size: size, mipmapped: mips)
            descriptor.usage = [.shaderRead, .shaderWrite, .pixelFormatView]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        let volume = MTLTextureDescriptor()
        volume.textureType = .type3D
        volume.pixelFormat = .rgba8Unorm
        volume.width = 128
        volume.height = 128
        volume.depth = 128
        volume.usage = [.shaderRead, .shaderWrite]
        volume.storageMode = .private
        guard let noisePipeline = pipeline("bakeNoise"), let airPipeline = pipeline("bakeAir"),
              let meterPipeline = pipeline("meterSky"), let skyPipeline = pipeline("bakeSky"),
              let noise = device.makeTexture(descriptor: volume), let air = cube(128, .rgba16Float, false),
              let background = cube(1536, .rg11b10Float, false), let environment = cube(128, .rgba16Float, true),
              let meter = device.makeBuffer(length: MemoryLayout<SkyMeter>.stride, options: .storageModeShared),
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        encoder.setComputePipelineState(noisePipeline)
        encoder.setTexture(noise, index: 0)
        encoder.dispatchThreads(MTLSize(width: 128, height: 128, depth: 128), threadsPerThreadgroup: MTLSize(width: 4, height: 4, depth: 4))
        encoder.endEncoding()
        commands.commit()
        meter.contents().storeBytes(of: SkyMeter(), as: SkyMeter.self)
        (self.queue, self.air, self.noise, self.meter, self.clouds) = (queue, air, noise, meter, clouds)
        (self.airPipeline, self.meterPipeline, self.skyPipeline) = (airPipeline, meterPipeline, skyPipeline)
        (self.background, self.environment) = (background, environment)
        uniforms = SkyUniforms(
            sun: SIMD4(LightScale.moonDisc, 0), haze: SIMD4(0.62, Float(LightScale.skyGain * 1.35), 0, Float(LightScale.moonIlluminance) * LightScale.moonKey.y),
            light: SIMD4(SIMD3<Float>(LightScale.linear(LightScale.moonKelvin)), Float(LightScale.moonDiscRadiance)),
            key: SIMD4(LightScale.moonKey, Float(LightScale.moonIlluminance)), dawn: SIMD4(0, -1, 0, 0), mode: SIMD4(clouds ? 1 : 0, 0, 0, 0))
        aim(0)
        guard let first = queue.makeCommandBuffer(), paintAir(first), paint(first, background, 0..<6) else { return nil }
        first.commit()
        first.waitUntilCompleted()
        guard first.status == .completed else { return nil }
    }

    private func aim(_ night: Double) {
        let sun = LightScale.sunDirection(night)
        uniforms.dawn = SIMD4(sun, sun.y > -0.18 ? Float(LightScale.sunGain) : 0)
    }

    func begin(night: Double) {
        guard settled else { return }
        aim(night)
        face = -1
    }

    func advance() {
        guard face < 6, (pending?.status ?? .completed) == .completed, let commands = queue.makeCommandBuffer() else { return }
        if face < 0 { _ = paintAir(commands) } else { _ = paint(commands, background, face..<(face + 1)) }
        face = clouds ? 6 : face + 1
        commands.commit()
        pending = commands
    }

    private func paintAir(_ commands: MTLCommandBuffer) -> Bool {
        guard let target = air.makeTextureView(pixelFormat: air.pixelFormat, textureType: .type2DArray, levels: 0..<1, slices: 0..<6),
              let first = commands.makeComputeCommandEncoder() else { return false }
        first.setComputePipelineState(airPipeline)
        first.setTexture(target, index: 0)
        first.setBytes(&uniforms, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        first.dispatchThreads(MTLSize(width: 128, height: 128, depth: 6), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        first.endEncoding()
        guard let second = commands.makeComputeCommandEncoder() else { return false }
        second.setComputePipelineState(meterPipeline)
        second.setTexture(air, index: 0)
        second.setBytes(&uniforms, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        second.setBuffer(meter, offset: 0, index: 1)
        second.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        second.endEncoding()
        guard paint(commands, environment, 0..<6), let blit = commands.makeBlitCommandEncoder() else { return false }
        blit.generateMipmaps(for: environment)
        blit.endEncoding()
        return true
    }

    private func paint(_ commands: MTLCommandBuffer, _ texture: MTLTexture, _ faces: Range<Int>) -> Bool {
        guard let target = texture.makeTextureView(pixelFormat: texture.pixelFormat, textureType: .type2DArray, levels: 0..<1, slices: 0..<6),
              let encoder = commands.makeComputeCommandEncoder() else { return false }
        var start = UInt32(faces.lowerBound)
        encoder.setComputePipelineState(skyPipeline)
        encoder.setTexture(target, index: 0)
        encoder.setTexture(noise, index: 1)
        encoder.setTexture(air, index: 2)
        encoder.setBytes(&uniforms, length: MemoryLayout<SkyUniforms>.stride, index: 0)
        encoder.setBuffer(meter, offset: 0, index: 1)
        encoder.setBytes(&start, length: 4, index: 2)
        encoder.dispatchThreads(MTLSize(width: texture.width, height: texture.width, depth: faces.count), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        return true
    }
}

private struct VeilVertex {
    var position: SIMD3<Float>
    var uv: SIMD2<Float>
    var shape: SIMD4<Float>
}

private func veilNode(_ name: String, _ vertices: [VeilVertex], geometry: String, fragment: String, blend: SCNBlendMode) -> SCNNode {
    let data = vertices.withUnsafeBytes { Data($0) }
    func source(_ kind: SCNGeometrySource.Semantic, _ width: Int, _ offset: Int) -> SCNGeometrySource {
        SCNGeometrySource(data: data, semantic: kind, vectorCount: vertices.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: offset, dataStride: MemoryLayout<VeilVertex>.stride)
    }
    let indices = stride(from: UInt32(0), to: UInt32(vertices.count), by: 4).flatMap { [$0, $0 + 1, $0 + 2, $0 + 2, $0 + 1, $0 + 3] }
    let mesh = SCNGeometry(
        sources: [source(.vertex, 3, 0), source(.texcoord, 2, 16), source(.color, 4, 32)],
        elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    let material = SCNMaterial()
    material.lightingModel = .constant
    let pixel = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    pixel.setFillColor(CGColor(gray: 1, alpha: 1))
    pixel.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
    material.diffuse.contents = pixel.makeImage()
    material.blendMode = blend
    material.isDoubleSided = true
    material.writesToDepthBuffer = false
    material.shaderModifiers = [.geometry: geometry, .fragment: fragment]
    mesh.materials = [material]
    let node = SCNNode(geometry: mesh)
    node.name = name
    node.castsShadow = false
    node.renderingOrder = 50
    node.boundingBox = (SCNVector3(-320, -40, -320), SCNVector3(320, 260, 320))
    return node
}

private func makeStars() -> SCNNode {
    var state: UInt64 = 0x9E3779B97F4A7C15
    func roll() -> Float {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Float(state >> 40) / Float(1 << 24)
    }
    let pole = simd_normalize(SIMD3<Float>(0.62, 0.38, 0.69))
    var vertices: [VeilVertex] = []
    while vertices.count < 2400 * 4 {
        let y = roll() * 0.97 + 0.03, turn = roll() * 2 * .pi, flat = (1 - y * y).squareRoot()
        let d = SIMD3<Float>(cos(turn) * flat, y, sin(turn) * flat)
        let band = exp(-pow(simd_dot(d, pole) / 0.22, 2))
        guard roll() < 0.35 + 0.65 * band else { continue }
        let flux = min(1.0, 0.012 * pow(max(roll(), 0.0008), -0.72))
        let warmth = roll()
        for corner in [SIMD2<Float>(-1, -1), SIMD2(-1, 1), SIMD2(1, -1), SIMD2(1, 1)] {
            vertices.append(VeilVertex(position: d, uv: corner, shape: SIMD4(flux, warmth, 0, 1)))
        }
    }
    let node = veilNode("night-stars", vertices, geometry: """
    #pragma varyings
    float3 veil;
    float2 card;
    #pragma body
    float3 starWay = normalize(_geometry.position.xyz);
    float3 starEye = scn_frame.inverseViewTransform[3].xyz;
    float3 starRight = scn_frame.inverseViewTransform[0].xyz;
    float3 starUp = scn_frame.inverseViewTransform[1].xyz;
    float starSize = 640.0 * 2.0 * 1.9 / max(scn_frame.projectionTransform[1][1] * scn_frame.viewportSize.y, 1.0);
    out.card = _geometry.texcoords[0];
    float starSeed = dot(starWay, float3(127.1, 311.7, 74.7));
    float starAir = 1.0 / max(starWay.y, 0.08);
    float twinkle = 1.0 + 0.16 * min(starAir, 4.0) * 0.5 * (sin(scn_frame.time * 9.1 + starSeed) * sin(scn_frame.time * 5.3 + starSeed * 1.7));
    out.veil = mix(float3(1.0, 0.80, 0.62), float3(0.78, 0.88, 1.0), _geometry.color.y) * _geometry.color.x * twinkle * exp(-0.22 * starAir);
    _geometry.position.xyz = starEye + starWay * 640.0 + (starRight * out.card.x + starUp * out.card.y) * starSize;
    """, fragment: """
    #pragma arguments
    float starGain;
    #pragma body
    float starFall = exp(-dot(in.card, in.card) * 4.0) * (1.0 - smoothstep(0.7, 1.0, length(in.card)));
    _output.color = float4(in.veil * starFall * starGain, 0.0);
    """, blend: .add)
    node.geometry?.firstMaterial?.setValue(NSNumber(value: Float(0.6)), forKey: "starGain")
    node.renderingOrder = 2
    return node
}

private func makeMoon() -> SCNNode {
    let d = LightScale.moonDisc
    let side = simd_normalize(simd_cross(d, SIMD3<Float>(0, 1, 0))), lift = simd_cross(side, d)
    let glow = SIMD3<Float>(LightScale.linear(LightScale.moonKelvin)) * SIMD3(1, 0.92, 0.80) * Float(LightScale.moonDiscRadiance)
    let vertices = [SIMD2<Float>(-1, -1), SIMD2(-1, 1), SIMD2(1, -1), SIMD2(1, 1)].map { corner in
        VeilVertex(position: d + (side * corner.x + lift * corner.y) * Float(LightScale.moonRadius) * 1.15, uv: corner * 1.15, shape: SIMD4(glow, 1))
    }
    let node = veilNode("moon-disc", vertices, geometry: """
    #pragma varyings
    float3 veil;
    float2 card;
    #pragma body
    out.card = _geometry.texcoords[0];
    out.veil = _geometry.color.xyz;
    _geometry.position.xyz = _geometry.position.xyz * 645.0 + scn_frame.inverseViewTransform[3].xyz;
    """, fragment: """
    #pragma declaration
    float lunarHash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
    float lunarNoise(float2 p) {
      float2 i = floor(p), f = fract(p);
      f = f * f * (3.0 - 2.0 * f);
      return mix(mix(lunarHash(i), lunarHash(i + float2(1.0, 0.0)), f.x), mix(lunarHash(i + float2(0.0, 1.0)), lunarHash(i + float2(1.0, 1.0)), f.x), f.y);
    }
    #pragma body
    float2 lunar = in.card;
    float lunarR = dot(lunar, lunar);
    float lunarEdge = max(fwidth(lunarR), 0.001);
    float lunarDisc = 1.0 - smoothstep(1.0 - lunarEdge, 1.0 + lunarEdge, lunarR);
    float3 lunarN = float3(lunar, sqrt(max(1.0 - lunarR, 0.0)));
    float lunarLit = smoothstep(-0.02, 0.22, dot(lunarN, normalize(float3(0.62, 0.20, 0.76))));
    float2 lunarQ = lunar * 2.1 / (0.55 + 0.45 * lunarN.z);
    float maria = lunarNoise(lunarQ + 3.7) * 0.62 + lunarNoise(lunarQ * 2.3 + 9.1) * 0.27 + lunarNoise(lunarQ * 6.1) * 0.11;
    float rays = lunarNoise(lunarQ * 14.0) * 0.12;
    float lunarTone = mix(1.0, 0.52, smoothstep(0.46, 0.60, maria)) * (0.92 + rays);
    _output.color = float4(in.veil * lunarTone * lunarLit * lunarDisc, 0.0);
    """, blend: .add)
    node.renderingOrder = 3
    return node
}

private func groundCard(_ name: String, _ halfWidth: Float, _ halfLength: Float, _ height: Float, blend: SCNBlendMode, order: Int, _ fragment: String) -> SCNNode {
    var vertices: [VeilVertex] = []
    for v in [Float(1), -1] {
        for u in [Float(-1), 1] {
            vertices.append(VeilVertex(position: SIMD3(u * halfWidth, height, v * halfLength), uv: SIMD2(u, v), shape: SIMD4(1, 1, 1, 1)))
        }
    }
    let node = veilNode(name, vertices, geometry: """
    #pragma varyings
    float3 card;
    #pragma body
    float4 tone = _geometry.color;
    out.card = float3(_geometry.texcoords[0], tone.x);
    """, fragment: fragment, blend: blend)
    node.boundingBox = (SCNVector3(-CGFloat(halfWidth), 0, -CGFloat(halfLength)), SCNVector3(CGFloat(halfWidth), 1, CGFloat(halfLength)))
    node.renderingOrder = order
    return node
}

func contactShade(width: Double, length: Double, strength: Double = 0.6) -> SCNNode {
    let node = groundCard("contact-shade", Float(width) * 0.72, Float(length) * 0.72, 0.07, blend: .multiply, order: 6, """
    float2 q = abs(in.card.xy);
    float2 inside = 1.0 - smoothstep(float2(0.42), float2(1.0), q);
    float shade = inside.x * inside.y * \(strength);
    _output.color = float4(float3(1.0 - shade), 1.0);
    """)
    node.isHidden = SkyCycle.aureoleBaked
    return node
}

func rankTorch(lit: Bool) -> SCNNode {
    let root = SCNNode()
    root.name = "rank-torch"
    guard lit else { return root }
    let tint = LightScale.linear(LightScale.flameKelvin)
    var vertices: [VeilVertex] = []
    let stands: [SIMD3<Float>] = [SIMD3(-2.3, 2.45, 0.9)]
    let pole = SCNMaterial()
    pole.lightingModel = .physicallyBased
    pole.diffuse.contents = NSColor(white: 0.16, alpha: 1)
    pole.roughness.contents = 0.8
    for (i, stand) in stands.enumerated() {
        for v in [Float(0), 1] {
            for u in [Float(-1), 1] {
                vertices.append(VeilVertex(position: stand, uv: SIMD2(u, v), shape: SIMD4(0.24, 0.62, Float(i) * 0.37 + 0.1, 1)))
            }
        }
        let shaft = SCNBox(width: 0.07, height: 1.5, length: 0.07, chamferRadius: 0)
        shaft.materials = [pole]
        let node = SCNNode(geometry: shaft)
        node.simdPosition = stand - SIMD3(0, 0.72, 0)
        root.addChildNode(node)
    }
    let flame = veilNode("rank-flames", vertices, geometry: """
    #pragma varyings
    float3 card;
    #pragma body
    float3 eye = (scn_node.inverseModelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz;
    float3 ray = eye - _geometry.position.xyz;
    float reachable = max(length(ray.xz), 0.001);
    float3 right = float3(ray.z / reachable, 0.0, -ray.x / reachable);
    float3 rise = normalize(float3(0.0, 1.0, 0.0) - 0.45 * ray / max(length(ray), 0.001));
    float2 corner = _geometry.texcoords[0];
    float4 shape = _geometry.color;
    _geometry.position.xyz += right * corner.x * shape.x + rise * corner.y * shape.y;
    out.card = float3(corner, shape.z * 40.0);
    """, fragment: """
    #pragma declaration
    float puffHash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
    float puffNoise(float x) {
      float i = floor(x), f = x - i;
      return mix(puffHash(i), puffHash(i + 1.0), f * f * (3.0 - 2.0 * f));
    }
    float puffBeat(float t, float seed) {
      return 0.70 + 0.30 * puffNoise(t * 4.3 + seed) + 0.20 * puffNoise(t * 9.9 + seed + 31.0) + 0.10 * puffNoise(t * 22.0 + seed + 67.0);
    }
    #pragma body
    float h = saturate(in.card.y);
    float t = scn_frame.time;
    float beat = puffBeat(t, in.card.z) * 0.85;
    float sway = h * h * (puffNoise(t * 3.1 + in.card.z) + 0.6 * puffNoise(t * 7.3 + in.card.z + 11.0) - 0.8)
               + 0.34 * h * (puffNoise(h * 3.2 - t * 4.3 + in.card.z + 50.0) - 0.5);
    float girth = 0.80 * sqrt(max(h * (1.0 - h), 0.0)) * (1.35 - h) + 0.02;
    float body = saturate(1.0 - abs(in.card.x - sway) / girth);
    float heart = smoothstep(0.30, 0.62, body) * (1.0 - 0.75 * h * h);
    float3 edge = float3(\(tint.x), \(tint.y * 0.62), \(tint.z * 0.5)) * 0.9;
    float3 core = float3(12.0, 9.6, 5.2);
    _output.color = float4(mix(edge, core, heart) * smoothstep(0.0, 0.5, body) * beat, 0.0);
    """, blend: .add)
    flame.boundingBox = (SCNVector3(-4, 0, -4), SCNVector3(4, 5, 4))
    flame.renderingOrder = 90
    root.addChildNode(flame)
    let node = SCNNode()
    node.name = "rank-light"
    node.simdPosition = stands[0] + SIMD3(0, 0.35, 0)
    node.simdEulerAngles = SIMD3(-1.35, -2.2, 0)
    root.addChildNode(node)
    return root
}

enum Flames {
    fileprivate struct Entry {
        weak var node: SCNNode?
        let candela: Double
        let width: Double
        let clear: Double
        let shaded: Bool
        var kelvin = LightScale.flameKelvin
        var pace = 1.0
    }

    static var night: UInt64 = 1
    fileprivate static var entries: [Entry] = []

    static func burn(_ node: SCNNode, candela: Double, width: Double = 0.12, clear: Double = 0.35, shaded: Bool = false,
                     kelvin: Double = LightScale.flameKelvin, pace: Double = 1) {
        entries.removeAll { $0.node == nil || $0.node === node }
        entries.append(Entry(node: node, candela: max(0.5, candela), width: width, clear: clear, shaded: shaded, kelvin: kelvin, pace: pace))
    }

    static func fuel(_ count: Int, row: UInt64 = 0) -> [Double] {
        guard count > 0 else { return [] }
        var state = (night ^ (row &+ 1) &* 0x9E3779B97F4A7C15) | 1
        func roll() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 53)
        }
        for _ in 0..<8 { _ = roll() }
        var fuel = (0..<count).map { _ in 0.8 + 0.9 * roll() }
        var order = Array(0..<count)
        for i in stride(from: count - 1, to: 0, by: -1) { order.swapAt(i, Int(roll() * Double(i + 1))) }
        let out = count >= 8 && roll() < 0.45
        let dim = count >= 8 ? (roll() < 0.5 ? 2 : 3) : count / 4
        var weak: [Int] = []
        for i in order where weak.count < dim + (out ? 1 : 0) && !weak.contains(where: { abs($0 - i) < 2 }) {
            fuel[i] = out && weak.isEmpty ? 0 : 0.24 + 0.14 * roll()
            weak.append(i)
        }
        let whole = fuel.reduce(0, +)
        return fuel.map { $0 * Double(count) / whole }
    }
}

private final class FlameLights {
    private final class Torch {
        let anchor: SCNNode
        let lamp: SCNLight
        let holder = SCNNode()
        private(set) var candela: Double
        private(set) var width: Double
        private(set) var clear: Double
        private(set) var shaded: Bool
        private(set) var pace: Double
        private var kelvin: Double
        let seed: Double
        var share = 0.0

        init(_ entry: Flames.Entry, _ anchor: SCNNode, seed: Double) {
            self.anchor = anchor
            self.seed = seed
            (candela, width, clear, shaded, pace, kelvin) = (entry.candela, entry.width, entry.clear, entry.shaded, entry.pace, entry.kelvin)
            lamp = LightScale.flame(entry.candela, kelvin: entry.kelvin)
            holder.name = "flame-lamp"
            holder.light = lamp
            anchor.addChildNode(holder)
        }

        func adopt(_ entry: Flames.Entry) {
            guard entry.candela != candela || entry.kelvin != kelvin || entry.pace != pace else { return }
            (candela, width, clear, shaded, pace, kelvin) = (entry.candela, entry.width, entry.clear, entry.shaded, entry.pace, entry.kelvin)
            lamp.color = LightScale.color(kelvin)
            lamp.attenuationEndDistance = LightScale.reach(candela)
        }

        var strength: Double {
            var node: SCNNode? = anchor
            var part = 1.0
            while let here = node {
                if here.isHidden { return 0 }
                part *= Double(here.opacity)
                node = here.parent
            }
            return part
        }

        func sway(_ time: Double) {
            func lean(_ shift: Double) -> Float { Float((LightScale.flicker(time * 0.8 * pace, seed: seed + shift, width: width) - 1) * width * 0.7) }
            holder.simdPosition = SIMD3(lean(40), lean(80) * 0.6, lean(120))
        }
    }

    private final class Caster {
        let node: SCNNode
        let light = LightScale.shadedFlame(LightScale.torchCandela)
        var torch: Torch?

        init(_ place: Int) {
            node = LightSeat.node(LightSeat.casters + place)
            light.intensity = LightScale.restingIntensity
            node.name = "flame-caster"
            node.light = light
        }

        func take(_ next: Torch) {
            torch = next
            let far = LightScale.reach(next.candela)
            light.attenuationEndDistance = far
            light.zNear = CGFloat(next.clear)
            light.zFar = min(28, far)
        }
    }

    private let scene: SCNScene
    private let casters = (0..<LightScale.shadedTorches).map { Caster($0) }
    private var torches: [Torch] = []
    private var born = 0.0
    private weak var eye: SCNNode?
    private var last: Double?
    private var looked = -Double.infinity

    init(_ scene: SCNScene, rig: SCNNode) {
        self.scene = scene
        casters.forEach { rig.addChildNode($0.node) }
    }

    private func inside(_ node: SCNNode) -> Bool {
        var here = node
        while let next = here.parent { here = next }
        return here === scene.rootNode
    }

    private func look() {
        let nodes = scene.rootNode.childNodes
        eye = nodes.first { $0.camera != nil }
        var found: [(SCNNode, Flames.Entry)] = nodes.compactMap { node in
            guard let anchor = node.childNode(withName: "rank-torch", recursively: false)?.childNode(withName: "rank-light", recursively: false) else { return nil }
            return (anchor, Flames.Entry(node: anchor, candela: LightScale.torchCandela * 2, width: 0.12, clear: 0.35, shaded: true))
        }
        for entry in Flames.entries {
            if let node = entry.node, inside(node) { found.append((node, entry)) }
        }
        let known = Dictionary(torches.map { (ObjectIdentifier($0.anchor), $0) }, uniquingKeysWith: { first, _ in first })
        torches = found.map { anchor, entry in
            if let torch = known[ObjectIdentifier(anchor)] {
                torch.adopt(entry)
                return torch
            }
            born += 1
            return Torch(entry, anchor, seed: born * 5.7 + 3)
        }
        let kept = Set(torches.map { ObjectIdentifier($0.anchor) })
        for (key, torch) in known where !kept.contains(key) { torch.holder.removeFromParentNode() }
        for caster in casters {
            if let torch = caster.torch, !torches.contains(where: { $0 === torch }) { caster.torch = nil }
        }
    }

    func update(_ time: Double) {
        let step = last.map { time - $0 } ?? 0
        last = time
        if step <= 0 || time - looked > 0.5 {
            looked = time
            look()
        }
        let fade = step <= 0 ? 1 : min(1, step / 0.4)
        let from = eye?.simdWorldPosition ?? .zero
        let strengths = Dictionary(uniqueKeysWithValues: torches.map { (ObjectIdentifier($0), $0.strength) })
        func power(_ torch: Torch) -> Double { strengths[ObjectIdentifier(torch)] ?? 0 }
        func rank(_ torch: Torch) -> Double {
            let held = casters.contains { $0.torch === torch }
            let away = Double(simd_distance_squared(torch.anchor.simdWorldPosition, from))
            return torch.candela * power(torch) / max(away, 1) * (held ? 1.4 : 1)
        }
        let near = torches.filter { $0.shaded && power($0) > 0.05 }.map { ($0, rank($0)) }.sorted { $0.1 > $1.1 }.prefix(casters.count).map(\.0)
        for caster in casters {
            if let torch = caster.torch, !near.contains(where: { $0 === torch }) {
                torch.share = power(torch) > 0.05 ? max(0, torch.share - fade) : 0
                if torch.share == 0 { caster.torch = nil }
            }
            if caster.torch == nil, let next = near.first(where: { torch in !casters.contains { $0.torch === torch } }) { caster.take(next) }
            if let torch = caster.torch, near.contains(where: { $0 === torch }) { torch.share = min(1, torch.share + fade) }
        }
        func bright(_ torch: Torch, _ share: Double) -> CGFloat {
            let full = Double(LightScale.pointIntensity(torch.candela)) * power(torch)
            return CGFloat(max(LightScale.restingIntensity, full * LightScale.flicker(time * torch.pace, seed: torch.seed, width: torch.width) * share))
        }
        for torch in torches {
            torch.sway(time)
            torch.lamp.intensity = bright(torch, 1 - torch.share * LightScale.shadedShare)
        }
        for caster in casters {
            guard let torch = caster.torch else {
                caster.light.intensity = LightScale.restingIntensity
                continue
            }
            caster.node.simdWorldTransform = torch.holder.simdWorldTransform
            caster.light.intensity = bright(torch, torch.share * LightScale.shadedShare)
        }
    }
}

func lightValley(_ scene: SCNScene, clouds: Bool = false) {
    let moonKey = LightScale.moonKey
    let dome = SkyDome(clouds: clouds)
    SkyCycle.dome = dome
    SkyCycle.horizon = dome?.horizon ?? SIMD3(0.022, 0.026, 0.032)
    SkyCycle.zenith = dome?.zenith ?? SIMD3(0.03, 0.04, 0.06)
    let fog = SkyCycle.paint(SkyCycle.horizon)
    scene.background.contents = dome?.background ?? fog
    scene.lightingEnvironment.contents = dome?.environment ?? fog
    scene.lightingEnvironment.intensity = CGFloat(LightScale.ambientShare)
    scene.fogColor = fog
    HazeLaw.veil(scene)

    scene.rootNode.childNode(withName: "valley-lighting", recursively: false)?.removeFromParentNode()
    let rig = SCNNode()
    rig.name = "valley-lighting"

    let moon = SCNLight()
    moon.type = .directional
    moon.color = LightScale.color(LightScale.moonKelvin)
    moon.intensity = LightScale.distantIntensity(LightScale.moonIlluminance)
    moon.castsShadow = true
    moon.shadowMode = .forward
    moon.shadowMapSize = CGSize(width: 2048, height: 2048)
    moon.shadowCascadeCount = 3
    moon.shadowCascadeSplittingFactor = 0.55
    moon.automaticallyAdjustsShadowProjection = true
    moon.maximumShadowDistance = 240
    moon.shadowSampleCount = 16
    moon.shadowRadius = 6
    moon.shadowBias = 1
    moon.shadowColor = NSColor.black
    let node = LightSeat.node(LightSeat.moon)
    node.name = "moon-key"
    node.light = moon
    node.simdPosition = SIMD3<Float>(0, 0, -30) + moonKey * 260
    node.simdLook(at: SIMD3<Float>(0, 0, -30))
    rig.addChildNode(node)

    rig.addChildNode(makeStars())
    rig.addChildNode(makeMoon())
    scene.rootNode.addChildNode(rig)
}

enum HazeLaw {
    static var visibility = 4000.0
    static var drawn = false
    static let scaleHeight = 120.0
    static var extinction: Double { 3.912 / max(visibility, 50) }
    static var tone: SIMD3<Double> { SkyCycle.airTone }

    static func depth(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> Double {
        let low = exp(-from.y / scaleHeight), fall = (to.y - from.y) / scaleHeight
        let share = abs(fall) < 1e-4 ? 1 : (1 - exp(-fall)) / fall
        return extinction * low * share * simd_distance(from, to)
    }

    static func clearness(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> Double { exp(-depth(from, to)) }

    static let metal = """
    static inline float hazeDepth(float3 from, float3 to, float extinction, float scaleHeight) {
      float fall = (to.y - from.y) / scaleHeight;
      float share = abs(fall) < 1e-3 ? 1.0 - 0.5 * fall : (1.0 - exp(-fall)) / fall;
      return extinction * exp(-from.y / scaleHeight) * share * distance(from, to);
    }
    static inline float hazeClearness(float3 from, float3 to, float extinction, float scaleHeight) {
      return exp(-hazeDepth(from, to, extinction, scaleHeight));
    }
    """

    static func veil(_ scene: SCNScene) {
        scene.fogStartDistance = drawn ? 1e6 : 0
        scene.fogEndDistance = drawn ? 2e6 : CGFloat(1.7 / (extinction * exp(-30 / scaleHeight)))
        scene.fogDensityExponent = drawn ? 1 : 0.85
    }
}

final class SkyCycle {
    static var flash = 0.0
    static var aureoleBaked = false
    fileprivate(set) static var horizon = SIMD3(0.022, 0.026, 0.032)
    fileprivate(set) static var zenith = SIMD3(0.03, 0.04, 0.06)
    private(set) static var direct = 1.0
    private(set) static var airTone = SIMD3(0.022, 0.026, 0.032)
    private(set) static var night = 0.0
    fileprivate static var dome: SkyDome?

    static var moonLight: SIMD3<Double> { LightScale.linear(LightScale.moonKelvin) * LightScale.moonIlluminance }
    static var boltLight: SIMD3<Double> { LightScale.linear(LightScale.lightningKelvin) * LightScale.lightningIlluminance }

    private let scene: SCNScene
    private var moons: [(SCNLight, CGFloat)] = []
    private var stars: SCNMaterial?
    private var fires: FlameLights?
    private var counted = -Double.infinity
    private var most = LightScale.listedLights
    private var base = SIMD3(0.022, 0.026, 0.032)
    private var painted = 0.0
    private var span = 240.0
    private var baked = false
    private var seen = 0.0
    private var veiled = false
    private var shown = SIMD4<Double>(repeating: -1)

    init(_ scene: SCNScene) {
        self.scene = scene
        base = SkyCycle.horizon
        let root = scene.rootNode
        if let light = root.childNode(withName: "moon-key", recursively: true)?.light { moons.append((light, light.intensity)) }
        if let rig = root.childNode(withName: "valley-lighting", recursively: false) { fires = FlameLights(scene, rig: rig) }
        stars = root.childNode(withName: "night-stars", recursively: true)?.geometry?.firstMaterial
    }

    static func paint(_ tone: SIMD3<Double>) -> NSColor {
        let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let color = CGColor(colorSpace: space, components: [CGFloat(tone.x), CGFloat(tone.y), CGFloat(tone.z), 1])
        return color.flatMap { NSColor(cgColor: $0) } ?? .black
    }

    static func thickness(_ time: Double) -> Double {
        func noise(_ x: Double, _ seed: Double) -> Double {
            func hash(_ n: Double) -> Double {
                let v = sin(n * 127.1 + seed) * 43758.5453
                return v - floor(v)
            }
            let i = floor(x), f = x - i
            return hash(i) + (hash(i + 1) - hash(i)) * f * f * (3 - 2 * f)
        }
        return noise(time / 34, 5) * 0.7 + noise(time / 13, 71) * 0.3
    }

    private func countLights() {
        var names: [String] = []
        func visit(_ node: SCNNode) {
            if node.isHidden { return }
            if let light = node.light, light.type == .directional || (light.castsShadow && light.type != .ambient && light.type != .probe) {
                names.append(node.name ?? light.name ?? light.type.rawValue)
            }
            node.childNodes.forEach(visit)
        }
        visit(scene.rootNode)
        guard names.count > most else { return }
        most = names.count
        FileHandle.standardError.write(Data("LIGHTS: \(names.count) directional or shadow-casting, limit \(LightScale.listedLights): \(names.sorted().joined(separator: ", "))\n".utf8))
    }

    func fit(distance: Double) {
        let want = min(340, max(90, distance * 2.0 + 60))
        guard want > span * 1.02 || want < span * 0.8 else { return }
        span = want
        for (light, _) in moons { light.maximumShadowDistance = CGFloat(want) }
    }

    func update(time: Double, night: Double, cover: Double = 0.5, moonlight: Double? = nil, rain: Double = 0) {
        if baked != SkyCycle.aureoleBaked {
            baked = SkyCycle.aureoleBaked
            shown = SIMD4(repeating: -1)
            scene.rootNode.enumerateHierarchy { node, _ in
                if node.name == "contact-shade" { node.isHidden = SkyCycle.aureoleBaked }
            }
        }
        HazeLaw.visibility = 4000 - 3000 * pow(min(1, max(0, rain)), 0.7)
        if abs(HazeLaw.visibility - seen) > 8 || HazeLaw.drawn != veiled {
            seen = HazeLaw.visibility
            veiled = HazeLaw.drawn
            HazeLaw.veil(scene)
        }
        let direct = moonlight.map { 0.30 + 0.70 * min(1, max(0, $0)) } ?? exp(-0.75 * SkyCycle.thickness(time))
        let flash = min(1, max(0, SkyCycle.flash))
        let night = min(1, max(0, night))
        SkyCycle.direct = direct
        SkyCycle.night = night
        fires?.update(time)
        if abs(time - counted) > 20 {
            counted = time
            countLights()
        }
        if let dome = SkyCycle.dome {
            if dome.settled {
                SkyCycle.horizon = dome.horizon
                SkyCycle.zenith = dome.zenith
                if abs(night - painted) > 0.008 {
                    painted = night
                    dome.begin(night: night)
                }
            }
            dome.advance()
        }
        let luma = SIMD3(0.2126, 0.7152, 0.0722)
        let sky = simd_dot(SkyCycle.horizon, luma) / max(simd_dot(base, luma), 0.001)
        let next = SIMD4(direct, sky, flash, cover)
        guard simd_reduce_max(abs(next - shown)) > 0.003 else { return }
        shown = next
        let shade = 1.12 - 0.24 * min(1, max(0, cover))
        let strike = 1 + 2.2 * flash
        let share = SkyCycle.aureoleBaked ? 1 - LightScale.moonDiffusion : 1
        for (light, power) in moons {
            light.intensity = power * CGFloat(direct * share)
        }
        scene.background.intensity = CGFloat(1 + 1.4 * flash)
        let fill = 1 - (1 - LightScale.ambientShare) / max(1, sky)
        scene.lightingEnvironment.intensity = CGFloat(shade * fill * (1 + 2.5 * flash))
        stars?.setValue(NSNumber(value: Float(0.6 / max(1, sky * sky))), forKey: "starGain")
        SkyCycle.airTone = SkyCycle.horizon * shade * strike
        scene.fogColor = SkyCycle.paint(SkyCycle.airTone)
    }
}

