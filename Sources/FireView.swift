import AppKit
import Metal
import SceneKit
import simd

struct FireCell: Codable, Equatable {
  var group: Int
  var place: SIMD3<Float>
  var size: SIMD3<Float>
  var heat: Float
  var flame: Float
  var char: Float
  var closed: Float = 0
  var steam: Float = 0
}

struct FireSmoke {
  var origin: SIMD3<Float>
  var step: SIMD3<Float>
  var count: SIMD3<Int>
  var density: [Float]
  var version: Int
}

struct FireEmber: Codable, Equatable {
  var place: SIMD3<Float>
  var speed: SIMD3<Float>
  var heat: Float
}

struct FireBreath: Codable, Equatable {
  var group: Int
  var place: SIMD3<Float>
  var way: SIMD3<Float>
  var heat: Float
  var age: Float
  var duration: Float
  var speed: Float = 24
  var radius: Float = 0.7
}

struct FirePlace: Codable, Equatable {
  var group: Int
  var at: SIMD3<Float>
  var heading: Float
  var size: SIMD3<Float>
}

struct FireInput {
  var places = [FirePlace]()
  var cells = [FireCell]()
  var breaths = [FireBreath]()
  var embers = [FireEmber]()
  var smoke: FireSmoke?
  var rain: Float = 0
  var moonlight: Float = 1
  var flash: Float = 0
}

enum FireHouse {
  static let knobs: [Float] = [18, 1.5, 0.3, 1.3, 0.5, 0.42, 0.3]

  static func chance(_ n: Int) -> Float {
    let v = sin(Float(n % 8191) * 12.9898) * 43758.547
    return v - v.rounded(.down)
  }

  private static func surge(_ seed: Int, _ t: Float) -> Float {
    let i = t.rounded(.down), f = t - i, a = chance(seed * 31 + Int(i) * 7 + 3), b = chance(seed * 31 + Int(i) * 7 + 10)
    return a + (b - a) * f * f * (3 - 2 * f)
  }

  static func cells(_ place: FirePlace, thatched: Bool, stone: Bool, fuel: Float, dice: Float, fire: Float, standing: Float, time: Float, _ out: inout [FireCell]) {
    let size = place.size, c = cos(place.heading), s = sin(place.heading)
    let char = min(1, max(0, (1 - standing) * 1.15)), slump = simd_smoothstep(0.45, 0.9, char)
    let bays = max(3, Int((size.x / 1.5).rounded())), eave = size.y * 0.43, wide = size.x / Float(bays), rich = 0.55 + 0.45 * fuel
    func add(_ p: SIMD3<Float>, _ box: SIMD3<Float>, _ key: Int, _ strength: Float, _ flame: Float, _ cover: Float, _ steam: Float) {
      let luck = chance(key + place.group * 611), along = dice < 0.5 ? p.x / size.x + 0.5 : 0.5 - p.x / size.x
      let heat = simd_smoothstep(0, 0.35, fire * 1.45 - along - 0.12 * luck) * (0.35 + 0.65 * fire) * (0.7 + 0.3 * luck) * strength
      guard heat > 0.01 || cover > 0.05 else { return }
      out.append(FireCell(
        group: place.group, place: place.at + SIMD3(p.x * c + p.z * s, p.y, p.z * c - p.x * s),
        size: SIMD3(abs(c) * box.x + abs(s) * box.z, box.y, abs(s) * box.x + abs(c) * box.z), heat: heat, flame: flame, char: min(1, char * (0.6 + 0.8 * heat)),
        closed: cover * max(0, 1 - char * 2.2) * (1 - 0.7 * heat), steam: steam * heat * max(0, 1 - char * 3)))
    }
    for i in 0..<bays {
      let x = (Float(i) + 0.5) * wide - size.x / 2, key = i * 32 + place.group * 977
      let near = surge(key, time * 0.42), broad = surge(place.group * 53 + i / 3, time * 0.19 + Float(i / 3) * 0.37)
      let height = knobs[1] + knobs[0] * pow(near * 0.55 + broad * 0.45, 2.2)
      for k in 0..<2 {
        let live = surge(key + 5 + k, time * 0.3)
        add(SIMD3(x, 0.7, (Float(k) - 0.5) * size.z * 0.4), SIMD3(wide * 0.8, 0.8, size.z * 0.25), i * 16 + k, rich * (0.4 + 0.6 * live), 1.5 + 2.5 * live, 0, 0)
      }
      for side: Float in [-1, 1] {
        let edge = i * 16 + (side > 0 ? 4 : 8), lick = surge(key + (side > 0 ? 11 : 17), time * 0.55)
        let breach: Float = lick > 0.62 ? 1 : knobs[2]
        add(SIMD3(x, eave * 0.55 * (1 - 0.5 * slump), side * (size.z / 2 - knobs[4])), SIMD3(wide * 0.6, eave * 0.7 * (1 - 0.6 * slump), 0.2), edge, stone ? 0.12 : 0.7 * breach, stone ? 0.6 : knobs[3] * (0.5 + lick), stone ? 0.9 : 0.8, 0)
        for row in 0..<3 {
          let up = (Float(row) + 0.5) / 3, y = (eave + (size.y - eave) * up) * (1 - slump) + 0.5 * slump
          let gone: Float = chance(edge + row * 5 + 71) < knobs[5] ? 0.12 : 1
          let part = height * (0.3 + 0.7 * up) * (0.7 + 0.6 * surge(key + row * 3 + (side > 0 ? 21 : 27), time * 0.8))
          add(SIMD3(x, y - 0.4, side * size.z * knobs[6] * (1 - up)), SIMD3(wide * 0.8, (size.y - eave) / 3, size.z / 7), edge + 1 + row, rich * (thatched ? 1 : 0.8) * gone, min(12, part), thatched ? 1 : 0.85, thatched ? 0.7 : 0.2)
        }
      }
    }
  }
}

final class FireColumn {
  private struct Puff {
    var at: SIMD3<Float>
    var wide: Float
    var rise: Float
    var mass: Float
    var life: Float
    var age: Float = 0
  }

  static let step = SIMD3<Float>(4.5, 4, 4.5)
  static let count = SIMD3(70, 30, 62)
  static let most = 260

  private var puffs = [Puff]()
  private var debts = [Int: Float]()
  private var wait: Float = 0
  private var rolls = 0
  private(set) var smoke: FireSmoke?
  var origin = SIMD3<Float>()
  var idle: Bool { puffs.isEmpty }

  func clear() {
    puffs.removeAll()
    debts.removeAll()
    smoke = nil
    wait = 0
    rolls = 0
  }

  func ahead(_ sources: [(place: FirePlace, power: Float)], _ time: Float) {
    var left = time
    while left > 0 {
      step(sources, 0.25)
      left -= 0.25
    }
    fill()
  }

  func advance(_ sources: [(place: FirePlace, power: Float)], _ dt: Float) {
    guard dt > 0 else { return }
    step(sources, dt)
    wait -= dt
    guard wait <= 0 else { return }
    wait = 0.2
    fill()
  }

  private func roll(_ low: Float, _ high: Float) -> Float {
    rolls += 1
    return low + (high - low) * FireHouse.chance(rolls * 7 + 5)
  }

  private func step(_ sources: [(place: FirePlace, power: Float)], _ dt: Float) {
    for s in sources {
      var debt = (debts[s.place.group] ?? 1) + dt * 2.2
      while debt > 1 {
        debt -= 1
        guard puffs.count < Self.most else { continue }
        let half = s.place.size.x * 0.42, along = roll(-half, half), aside = roll(-2, 2), c = cos(s.place.heading), n = sin(s.place.heading)
        let lump = roll(0, 1), up = s.place.size.y * roll(0.75, 1.1) + 3 * min(1, s.power)
        let from = s.place.at + SIMD3(along * c + aside * n, up, aside * c - along * n)
        puffs.append(Puff(at: from, wide: 2.2 + 2.6 * lump * lump, rise: roll(4.6, 7.4), mass: 420 * min(1.2, s.power * 1.2 + 0.05) * (0.35 + 1.5 * lump * lump), life: roll(45, 80)))
      }
      debts[s.place.group] = debt
    }
    for i in puffs.indices {
      let p = puffs[i].at, w = Air.shared.wind(x: p.x, y: p.y, z: p.z)
      puffs[i].at += SIMD3(w.x, puffs[i].rise, w.y) * dt
      puffs[i].rise *= exp(-dt * 0.09)
      puffs[i].wide += dt * (0.34 + 0.05 * simd_length(w))
      puffs[i].age += dt
    }
    puffs.removeAll { $0.age > $0.life }
  }

  private func fill() {
    guard !puffs.isEmpty else {
      smoke = nil
      return
    }
    let n = Self.count
    var all = [Float](repeating: 0, count: n.x * n.y * n.z)
    all.withUnsafeMutableBufferPointer { out in
      for p in puffs {
        let tall = p.wide * 0.8, old = min(1, (p.life - p.age) / 25) * min(1, 0.25 + p.age)
        let peak = p.mass * old / (15.7 * p.wide * p.wide * tall)
        let q = (p.at - origin) / Self.step - 0.5, r = simd_max(SIMD3(p.wide, tall, p.wide) / Self.step, SIMD3(repeating: 0.6))
        let low = simd_max(SIMD3<Int>(q - r * 2.4, rounding: .up), SIMD3(0, 0, 0)), high = simd_min(SIMD3<Int>(q + r * 2.4, rounding: .down), n &- 1)
        guard low.x <= high.x, low.y <= high.y, low.z <= high.z else { continue }
        for z in low.z...high.z {
          let ez = (Float(z) - q.z) / r.z, fz = peak * exp(-0.5 * ez * ez)
          for y in low.y...high.y {
            let ey = (Float(y) - q.y) / r.y, fy = fz * exp(-0.5 * ey * ey)
            for x in low.x...high.x {
              let ex = (Float(x) - q.x) / r.x
              out[(z * n.y + y) * n.x + x] += fy * exp(-0.5 * ex * ex)
            }
          }
        }
      }
    }
    smoke = FireSmoke(origin: origin, step: Self.step, count: n, density: all, version: (smoke?.version ?? 0) + 1)
  }
}

enum FireOptics {
  static let extinction: Float = 1.5
  static let metal = """
  constant float smokeExtinction = \(extinction);
  static inline float3 smokeAlbedo(float steam) { return mix(float3(0.34, 0.325, 0.31), float3(0.80, 0.80, 0.79), steam); }
  static inline float smokePhase(float mu) {
      float a = 0.6975 / pow(max(1.3025 - 1.1 * mu, 0.001), 1.5);
      float b = 0.9375 / pow(max(1.0625 + 0.5 * mu, 0.001), 1.5);
      return 0.5 * a + 0.5 * b;
  }
  static inline float smokePass(float depth) { return 0.68 * exp(-depth) + 0.32 * exp(-depth * 0.28); }
  static inline float3 smokeLight(float3 albedo, float3 moon, float seen, float mu, float3 sky, float above, float3 fire) {
      return albedo * (moon * (seen * smokePhase(mu) * 0.25) + sky * above + fire * 0.25);
  }
  """

  static let core = SIMD3<Float>(9, 4.2, 1.7)

  static func black(_ kelvin: Float) -> SIMD3<Float> {
    var c = SIMD3<Float>(LightScale.linear(Double(max(1667, kelvin)))) / SIMD3<Float>(LightScale.linear(LightScale.flameKelvin))
    if kelvin < 1667 {
      let t = max(0, (kelvin - 850) / 817)
      c *= SIMD3(1, 0.42 + 0.58 * t, 0.14 + 0.86 * t * t)
    }
    let level: Float = exp(-23980 * 0.42 * (1 / kelvin - 1 / Float(LightScale.flameKelvin)))
    return c * core * level
  }

  static let timber = """
  static float timberHash(float3 p) { return fract(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }
  static float2 timberCrack(float3 p) {
      float3 i = floor(p), f = fract(p);
      float a = 9.0, b = 9.0;
      for (int k = 0; k < 27; ++k) {
          float3 o = float3(k % 3, (k / 3) % 3, k / 9) - 1.0, c = i + o;
          float3 r = o + float3(timberHash(c), timberHash(c + 17.3), timberHash(c + 41.9)) - f;
          float d = dot(r, r);
          if (d < a) { b = a; a = d; } else if (d < b) { b = d; }
      }
      return float2(sqrt(b) - sqrt(a), timberHash(i));
  }
  static void timberChar(float3 p, float char0, float heat, float time, thread float3 &albedo, thread float &rough, thread float3 &glow) {
      float2 crack = timberCrack(p * float3(9.0, 7.0, 9.0));
      float wide = timberHash(floor(p * 2.3)) * 0.15;
      float burnt = smoothstep(0.08, 0.5, char0 + wide * step(0.01, char0));
      float ash = smoothstep(0.75, 1.0, char0) * smoothstep(0.25, 0.6, crack.x);
      albedo = mix(albedo, mix(float3(0.018, 0.016, 0.015), float3(0.17, 0.165, 0.16), ash * 0.55), burnt);
      rough = mix(rough, 0.86, burnt);
      float breathe = 0.75 + 0.25 * sin(time * 1.7 + crack.y * 40.0 + p.y * 3.0);
      float seam = 1.0 - smoothstep(0.02, 0.16 + 0.35 * heat, crack.x);
      float live = heat * burnt * breathe * (seam + 0.22 * heat);
      glow += float3(1.0, 0.17 + 0.16 * live, 0.02 + 0.03 * live) * live * live * 3.2;
  }
  """
}

private let fireKernels = """
#include <metal_stdlib>
using namespace metal;
//AIR
//OPTICS
struct Hearth {
    float4x4 place;
    float4x4 shift;
    float4 grid;
    float4 time;
    float4 air;
    float4 travel;
    float4 nozzle;
    float4 jet;
    float4 moon;
    float4 lamps[8];
};
constexpr sampler inside(filter::linear, address::clamp_to_edge);
constexpr sampler open(filter::linear, address::clamp_to_zero);
constexpr sampler wrap(filter::linear, address::repeat);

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
    float3 f = fract(p), u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float v[8];
    for (int k = 0; k < 8; ++k) {
        int3 o = int3(k & 1, (k >> 1) & 1, k >> 2);
        v[k] = dot(normalize(hash3(i + o, period) - 0.4999), f - float3(o));
    }
    return mix(mix(mix(v[0], v[1], u.x), mix(v[2], v[3], u.x), u.y), mix(mix(v[4], v[5], u.x), mix(v[6], v[7], u.x), u.y), u.z);
}
static float cells3(float3 p, int period) {
    int3 i = int3(floor(p));
    float3 f = fract(p);
    float best = 1.0;
    for (int z = -1; z <= 1; ++z) for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        int3 o = int3(x, y, z);
        float3 r = float3(o) + hash3(i + o, period) - f;
        best = min(best, dot(r, r));
    }
    return 1.0 - sqrt(best);
}
kernel void fireBake(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 p = (float3(id) + 0.5) / float(out.get_width());
    float4 v = 0.0;
    float a = 0.6;
    for (int k = 0; k < 4; ++k) {
        int n = 4 << k;
        v.r += slope3(p * float(n), n) * a;
        v.g += slope3(p * float(n) + 7.31, n) * a;
        v.b += slope3(p * float(n) + 3.77, n) * a;
        a *= 0.55;
    }
    float w = cells3(p * 5.0, 5) * 0.6 + cells3(p * 10.0, 10) * 0.27 + cells3(p * 20.0, 20) * 0.13;
    out.write(float4(saturate(v.rgb * 0.95 + 0.5), saturate(w)), id);
}

kernel void fireCurl(texture3d<float> flow [[texture(0)]], texture3d<float, access::write> out [[texture(1)]],
                     constant Hearth &h [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    int3 q = int3(id), m = int3(h.grid.xyz) - 1;
    float3 l = flow.read(uint3(max(q - int3(1, 0, 0), 0))).xyz, r = flow.read(uint3(min(q + int3(1, 0, 0), m))).xyz;
    float3 d = flow.read(uint3(max(q - int3(0, 1, 0), 0))).xyz, u = flow.read(uint3(min(q + int3(0, 1, 0), m))).xyz;
    float3 b = flow.read(uint3(max(q - int3(0, 0, 1), 0))).xyz, f = flow.read(uint3(min(q + int3(0, 0, 1), m))).xyz;
    float3 w = float3((u.z - d.z) - (f.y - b.y), (f.x - b.x) - (r.z - l.z), (r.y - l.y) - (u.x - d.x)) * 0.5 / h.grid.w;
    out.write(float4(w, length(w)), id);
}

kernel void fireStir(texture3d<float> flow [[texture(0)]], texture3d<float> spin [[texture(1)]],
                     texture3d<float> gas [[texture(2)]], texture3d<float> fuel [[texture(3)]],
                     texture3d<float, access::write> out [[texture(4)]], texture3d<float> noise [[texture(5)]],
                     constant Hearth &h [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 size = h.grid.xyz * h.grid.w, at = (float3(id) + 0.5) * h.grid.w;
    float dt = h.time.x;
    float3 was = (h.shift * float4(at, 1.0)).xyz;
    float3 v0 = flow.sample(inside, was / size, level(0)).xyz;
    float3 v = flow.sample(inside, (was - v0 * dt) / size, level(0)).xyz;
    float4 s = gas.sample(open, was / size, level(0));
    float4 f = fuel.sample(inside, at / size, level(0));
    int3 q = int3(id), m = int3(h.grid.xyz) - 1;
    float3 g = float3(
        spin.read(uint3(min(q + int3(1, 0, 0), m))).w - spin.read(uint3(max(q - int3(1, 0, 0), 0))).w,
        spin.read(uint3(min(q + int3(0, 1, 0), m))).w - spin.read(uint3(max(q - int3(0, 1, 0), 0))).w,
        spin.read(uint3(min(q + int3(0, 0, 1), m))).w - spin.read(uint3(max(q - int3(0, 0, 1), 0))).w);
    float steep = length(g);
    if (steep > 0.02) v += cross(g / steep, spin.read(id).xyz) * (h.grid.w * dt * h.time.w * (0.35 + 0.65 * saturate(s.x * 2.0)));
    v.y += dt * (23.0 * s.x - 0.25 * (s.z + s.w));
    float hot = saturate(s.x * 3.0);
    float3 n = noise.sample(wrap, at * 0.11 + float3(0.0, -h.time.y * 0.35, h.time.y * 0.07), level(0)).rgb - 0.5;
    v += n * (dt * 26.0 * hot);
    float3 world = (h.place * float4(at, 1.0)).xyz;
    float2 wind = airWind(h.air, h.travel.xy, world.xz, max(at.y - h.travel.w, 0.1));
    float3 blow = float3(wind.x * h.place[0].x + wind.y * h.place[0].z, 0.0, wind.x * h.place[2].x + wind.y * h.place[2].z);
    float3 room = min(at, size - at) / size;
    float rim = 1.0 - smoothstep(0.0, 0.10, min(room.x, room.z));
    float pull = 1.0 - exp(-dt * (0.45 + 5.0 * rim));
    v.xz = mix(v.xz, blow.xz, pull);
    v.y *= exp(-dt * (0.25 * (1.0 - hot) + rim));
    float3 off = at - h.nozzle.xyz;
    if (h.nozzle.w > 0.0) {
        float along = dot(off, normalize(h.jet.xyz + 1e-5));
        float side = length(off - normalize(h.jet.xyz + 1e-5) * along);
        float power = exp(-side * side / (h.nozzle.w * h.nozzle.w)) * smoothstep(-0.8, 0.0, along) * (1.0 - smoothstep(1.2, 2.6, along));
        v = mix(v, h.jet.xyz * (1.0 + n.x * 0.5), saturate(power * 1.4));
    }
    v *= 1.0 - saturate(f.b);
    float pace = length(v);
    if (pace > 30.0) v *= 30.0 / pace;
    out.write(float4(v, 0.0), id);
}

kernel void fireSpread(texture3d<float> flow [[texture(0)]], texture3d<float> gas [[texture(1)]],
                       texture3d<float, access::write> out [[texture(2)]], constant Hearth &h [[buffer(0)]],
                       uint3 id [[thread_position_in_grid]]) {
    int3 q = int3(id), m = int3(h.grid.xyz) - 1;
    float3 v = flow.read(id).xyz;
    float r = q.x < m.x ? flow.read(uint3(q + int3(1, 0, 0))).x : v.x, l = q.x > 0 ? flow.read(uint3(q - int3(1, 0, 0))).x : v.x;
    float u = q.y < m.y ? flow.read(uint3(q + int3(0, 1, 0))).y : v.y, d = q.y > 0 ? flow.read(uint3(q - int3(0, 1, 0))).y : -v.y;
    float f = q.z < m.z ? flow.read(uint3(q + int3(0, 0, 1))).z : v.z, b = q.z > 0 ? flow.read(uint3(q - int3(0, 0, 1))).z : v.z;
    float swell = 1.1 * smoothstep(0.5, 1.0, gas.read(id).y);
    out.write(float4((r - l + u - d + f - b) * 0.5 / h.grid.w - swell), id);
}

kernel void firePress(texture3d<float, access::read_write> p [[texture(0)]], texture3d<float> spread [[texture(1)]],
                      constant Hearth &h [[buffer(0)]], constant uint &odd [[buffer(1)]], uint3 id [[thread_position_in_grid]]) {
    uint3 c = uint3(id.x * 2 + ((id.y + id.z + odd) & 1), id.yz);
    int3 q = int3(c), m = int3(h.grid.xyz) - 1;
    if (q.x > m.x) return;
    float own = p.read(c).r;
    float sum = q.x < m.x ? p.read(uint3(q + int3(1, 0, 0))).r : 0.0;
    sum += q.x > 0 ? p.read(uint3(q - int3(1, 0, 0))).r : 0.0;
    sum += q.y < m.y ? p.read(uint3(q + int3(0, 1, 0))).r : 0.0;
    sum += q.y > 0 ? p.read(uint3(q - int3(0, 1, 0))).r : own;
    sum += q.z < m.z ? p.read(uint3(q + int3(0, 0, 1))).r : 0.0;
    sum += q.z > 0 ? p.read(uint3(q - int3(0, 0, 1))).r : 0.0;
    float next = (sum - h.grid.w * h.grid.w * spread.read(c).r) / 6.0;
    p.write(float4(own + (next - own) * 1.65), c);
}

kernel void fireSettle(texture3d<float> flow [[texture(0)]], texture3d<float> p [[texture(1)]],
                       texture3d<float, access::write> out [[texture(2)]], constant Hearth &h [[buffer(0)]],
                       uint3 id [[thread_position_in_grid]]) {
    int3 q = int3(id), m = int3(h.grid.xyz) - 1;
    float own = p.read(id).r;
    float3 g = float3(
        (q.x < m.x ? p.read(uint3(q + int3(1, 0, 0))).r : 0.0) - (q.x > 0 ? p.read(uint3(q - int3(1, 0, 0))).r : 0.0),
        (q.y < m.y ? p.read(uint3(q + int3(0, 1, 0))).r : 0.0) - (q.y > 0 ? p.read(uint3(q - int3(0, 1, 0))).r : own),
        (q.z < m.z ? p.read(uint3(q + int3(0, 0, 1))).r : 0.0) - (q.z > 0 ? p.read(uint3(q - int3(0, 0, 1))).r : 0.0));
    float3 v = flow.read(id).xyz - g * 0.5 / h.grid.w;
    if (q.y == 0) v.y = max(v.y, 0.0);
    out.write(float4(v, 0.0), id);
}

kernel void fireCarry(texture3d<float> flow [[texture(0)]], texture3d<float> gas [[texture(1)]],
                      texture3d<float, access::write> out [[texture(2)]], constant Hearth &h [[buffer(0)]],
                      uint3 id [[thread_position_in_grid]]) {
    float3 size = h.grid.xyz * h.grid.w, at = (float3(id) + 0.5) * h.grid.w;
    float3 back = (h.shift * float4(at - flow.read(id).xyz * h.time.x, 1.0)).xyz;
    out.write(gas.sample(open, back / size, level(0)), id);
}

kernel void fireBurn(texture3d<float> flow [[texture(0)]], texture3d<float> gas [[texture(1)]],
                     texture3d<float> guess [[texture(2)]], texture3d<float> fuel [[texture(3)]],
                     texture3d<float, access::write> out [[texture(4)]], texture3d<float> noise [[texture(5)]],
                     constant Hearth &h [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 size = h.grid.xyz * h.grid.w, at = (float3(id) + 0.5) * h.grid.w;
    float dt = h.time.x;
    float3 v = flow.read(id).xyz;
    float3 back = (h.shift * float4(at - v * dt, 1.0)).xyz / size;
    float4 s = guess.read(id);
    float4 again = guess.sample(open, (at + v * dt) / size, level(0));
    float4 first = gas.sample(open, (h.shift * float4(at, 1.0)).xyz / size, level(0));
    float3 cell = back * h.grid.xyz - 0.5;
    int3 c = int3(floor(cell)), m = int3(h.grid.xyz) - 1;
    float4 low = 9.0, high = 0.0;
    for (int k = 0; k < 8; ++k) {
        int3 q = c + int3(k & 1, (k >> 1) & 1, k >> 2);
        float4 e = all(q >= 0) && all(q <= m) ? gas.read(uint3(q)) : float4(0.0);
        low = min(low, e);
        high = max(high, e);
    }
    s = clamp(s + 0.5 * (first - again), low, high);
    float4 f = fuel.sample(inside, at / size, level(0));
    float3 n = noise.sample(wrap, at * 0.085 + float3(h.time.y * 0.03, -h.time.y * 0.21, 0.0), level(0)).rgb;
    float2 fine = noise.sample(wrap, at * 0.27 + float3(0.0, -h.time.y * 0.6, h.time.y * 0.09), level(0)).rg;
    float lick = smoothstep(0.34, 0.62, n.r * 0.65 + fine.r * 0.35 + 0.10 * f.r);
    if (f.r > 0.01) s.y = max(s.y, f.g * lick * smoothstep(0.02, 0.35, f.r));
    if (h.nozzle.w > 0.0 && h.jet.w > 0.0) {
        float3 off = at - h.nozzle.xyz, way = normalize(h.jet.xyz + 1e-5);
        float along = dot(off, way), side = length(off - way * along);
        float power = exp(-side * side / (h.nozzle.w * h.nozzle.w)) * smoothstep(-0.4, 0.2, along) * (1.0 - smoothstep(1.0, 2.2, along));
        s.y = max(s.y, h.jet.w * 1.5 * power * (0.75 + 0.5 * fine.g));
    }
    float burn = smoothstep(0.01, 0.16, s.y);
    s.x += (min(1.05, 0.72 + 0.4 * s.y) - s.x) * burn * (1.0 - exp(-dt * 11.0));
    s.x *= exp(-dt * (0.55 + 1.5 * s.x) * (1.0 - burn));
    s.y = max(0.0, s.y - dt * h.time.z * (0.65 + 0.7 * fine.g) - dt * 0.25 * s.y);
    s.z += dt * (1.9 * burn * (1.0 - smoothstep(0.25, 0.9, s.y)) + 0.35 * f.r * lick);
    s.w += dt * f.a * (0.6 + 0.8 * n.g);
    s.zw *= exp(-dt * 0.11);
    s.zw *= 1.0 - 0.9 * saturate(f.b);
    out.write(max(s, 0.0), id);
}

kernel void fireGlow(texture3d<float> gas [[texture(0)]], texture3d<float, access::write> out [[texture(1)]],
                     texture3d<float> flow [[texture(2)]], constant Hearth &h [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 size = h.grid.xyz * h.grid.w;
    float3 at = (float3(id) + 0.5) * h.grid.w * 2.0;
    float moon = 0.0, above = 0.0, hop = h.grid.w * 1.5, far = 0.0;
    for (int k = 0; k < 6; ++k) {
        far += hop;
        float4 a = gas.sample(open, (at + h.moon.xyz * far) / size, level(0));
        float4 b = gas.sample(open, (at + float3(0.0, far, 0.0)) / size, level(0));
        moon += (a.z + a.w) * hop;
        above += (b.z + b.w) * hop;
        hop *= 1.45;
    }
    float fire = 0.0;
    int count = int(h.moon.w);
    for (int i = 0; i < count; ++i) {
        float3 to = h.lamps[i].xyz - at;
        float lift = clamp(sqrt(max(h.lamps[i].w, 0.0)) * 0.6, 0.0, 11.0);
        float d = length(float3(to.x, sign(to.y) * max(abs(to.y) - lift, 0.0), to.z)), depth = 0.0;
        for (int k = 0; k < 4; ++k) {
            float4 a = gas.sample(open, (at + to * (float(k) + 0.5) * 0.22) / size, level(0));
            depth += (a.z + a.w * 0.6) * (1.0 - 0.8 * saturate(a.y * 4.0));
        }
        fire += h.lamps[i].w / (d * d + 6.0) * smokePass(depth * d * 0.22 * smokeExtinction * 0.8);
    }
    out.write(float4(smokePass(moon * smokeExtinction), smokePass(above * smokeExtinction * 0.7), fire, flow.sample(inside, at / size, level(0)).y), id);
}

struct Cover { float4 origin; float4 size; float4 moon; float4 lamps[8]; };

kernel void fireField(texture3d<float> smoke [[texture(0)]], texture3d<float, access::write> out [[texture(1)]],
                      constant Cover &c [[buffer(0)]], uint3 id [[thread_position_in_grid]]) {
    float3 cells = float3(out.get_width(), out.get_height(), out.get_depth());
    float3 step = c.size.xyz / cells, at = (float3(id) + 0.5) * step;
    float moon = 0.0, above = 0.0, hop = step.y * 0.9, far = 0.0;
    for (int k = 0; k < 6; ++k) {
        far += hop;
        moon += smoke.sample(open, (at + c.moon.xyz * far) / c.size.xyz, level(0)).r * hop;
        above += smoke.sample(open, (at + float3(0.0, far, 0.0)) / c.size.xyz, level(0)).r * hop;
        hop *= 1.4;
    }
    float fire = 0.0;
    for (int i = 0; i < int(c.moon.w); ++i) {
        float3 to = c.lamps[i].xyz - c.origin.xyz - at;
        float lift = clamp(sqrt(max(c.lamps[i].w, 0.0)) * 0.6, 0.0, 11.0);
        float d = length(float3(to.x, sign(to.y) * max(abs(to.y) - lift, 0.0), to.z)), depth = 0.0;
        for (int k = 0; k < 4; ++k) depth += smoke.sample(open, (at + to * (float(k) + 0.5) * 0.25) / c.size.xyz, level(0)).r;
        fire += c.lamps[i].w / (d * d + 30.0) * smokePass(depth * d * 0.25 * smokeExtinction * 0.35);
    }
    out.write(float4(smokePass(moon * smokeExtinction), smokePass(above * smokeExtinction * 0.7), fire, smoke.sample(open, (float3(id) + 0.5) / cells, level(0)).r), id);
}

kernel void fireClear(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) { out.write(float4(0.0), id); }
"""

private let fireShader = """
#include <metal_stdlib>
using namespace metal;
//OPTICS
struct FireCorner { float4 position [[attribute(0)]]; };
struct FireRay { float4 position [[position]]; float2 uv; };
struct FireKnobs {
    float4 fireRect;
    float4 firePace;
    float4 fireView;
    float4 fireHaze;
    float4 fireSweep;
    float4x4 firePose;
    float4x4 firePast;
    float4x4 fireBoxA;
    float4x4 fireBoxB;
    float4x4 fireState;
    float4x4 fireTint;
    float4x4 fireCover;
};
constexpr sampler fireTap(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler fireOpen(coord::normalized, address::clamp_to_zero, filter::linear);
constexpr sampler fireWrap(coord::normalized, address::repeat, filter::linear);

static float fireReach(float d, float4 view) { return view.x * view.y / (view.x + d * (view.y - view.x)); }
static float fireGrain(float2 p) { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }

static FireRay fireSpan(float2 v, float4 rect, float2 room) {
    FireRay r;
    float2 p = mix(rect.xy - room, rect.zw + room, v * 0.5 + 0.5);
    r.position = float4(p, 0.0, 1.0);
    r.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
    return r;
}

vertex FireRay fireWhole(FireCorner v [[stage_in]]) { return fireSpan(v.position.xy, float4(-1.0, -1.0, 1.0, 1.0), float2(0.0)); }
vertex FireRay fireWide(FireCorner v [[stage_in]], constant FireKnobs &k [[buffer(1)]]) { return fireSpan(v.position.xy, k.fireRect, k.fireSweep.xy * 48.0); }

fragment float4 fireDeep(FireRay r [[stage_in]], constant FireKnobs &k [[buffer(0)]], depth2d<float> fireDepth [[texture(0)]]) {
    uint2 at = min(uint2(floor(r.position.xy) * 4.0 + k.firePace.xy * 2.0), uint2(fireDepth.get_width() - 1, fireDepth.get_height() - 1));
    return float4(min(fireReach(fireDepth.read(at), k.fireView), 4000.0));
}

static float2 span(float3 e, float3 d, float3 low, float3 high) {
    float3 a = (low - e) / d, b = (high - e) / d;
    float3 n = min(a, b), f = max(a, b);
    return float2(max(max(n.x, n.y), max(n.z, 0.0)), min(f.x, min(f.y, f.z)));
}

static float rimmed(float3 u) {
    float3 e = min(u, 1.0 - u);
    return smoothstep(0.0, 0.11, min(e.x, e.z)) * smoothstep(0.0, 0.14, 1.0 - u.y);
}

static float3 noiseWarp(texture3d<float> noise, float3 p, float3 slide) {
    return noise.sample(fireWrap, (p - slide) * 0.019, level(0)).rgb - 0.5;
}

static float3 fireTone(float heat) {
    float3 tone = mix(float3(0.35, 0.035, 0.002), float3(2.2, 0.50, 0.035), smoothstep(0.10, 0.42, heat));
    tone = mix(tone, float3(5.2, 1.95, 0.17), smoothstep(0.38, 0.62, heat));
    tone = mix(tone, float3(12.0, 8.6, 2.4), smoothstep(0.60, 0.84, heat));
    return mix(tone, float3(20.0, 15.5, 6.0), smoothstep(0.90, 1.12, heat));
}

struct Puff { float3 light; float3 glow; float smoke; float flame; float steam; };

static Puff hearthAt(float3 u, float3 size, float4 live, float fine, float2 blow, texture3d<float> gas, texture3d<float> lit, texture3d<float> noise, texture2d<float> hue, float time) {
    Puff o;
    float4 l = lit.sample(fireTap, u, level(0));
    float3 v = float3(blow.x, l.a, blow.y);
    float3 at = u * size;
    float3 n = noise.sample(fireWrap, at * float3(0.21, 0.10, 0.21) - float3(0.0, time * 0.8, 0.0), level(0)).rgb - 0.5;
    float3 m = noise.sample(fireWrap, at * float3(0.62, 0.20, 0.62) - float3(0.03 * time, time * 1.9, 0.0), level(0)).rgb - 0.5;
    float rush = saturate(length(v) * 0.14);
    float3 bend = (n * 1.5 + m * 0.75 * fine) * rush;
    float4 s = gas.sample(fireOpen, (at - v * live.y + bend) / size, level(0));
    float ragged = s.y + (m.g * 0.55 * fine + n.b * 0.45) * smoothstep(0.02, 0.2, s.y) * (1.2 - 0.7 * saturate(s.y));
    float body = smoothstep(0.05, 0.26, ragged);
    float warm = saturate(s.x * (0.62 + 0.42 * saturate(ragged * 1.5)) + m.r * 0.22);
    o.glow = fireTone(warm * 0.69 + (n.g + m.b * 0.6) * 0.34 - 0.04);
    o.flame = body * live.z;
    float cut = noise.sample(fireWrap, at * 0.10 - float3(0.0, time * 0.22, 0.0), level(0)).a;
    float dense = s.z + s.w;
    float worn = max(0.0, dense - (1.0 - cut) * 0.55 * (1.0 - smoothstep(0.2, 2.2, dense)) + m.b * 0.35 * dense * fine);
    o.smoke = worn * (1.0 - body * 0.75);
    o.steam = s.w / max(dense, 0.001);
    o.light = l.rgb;
    return o;
}

fragment float4 fireMarch(FireRay r [[stage_in]], constant FireKnobs &k [[buffer(0)]],
                          texture2d<float> fireGround [[texture(0)]],
                          texture3d<float> fireGasA [[texture(1)]], texture3d<float> fireLitA [[texture(2)]],
                          texture3d<float> fireGasB [[texture(3)]], texture3d<float> fireLitB [[texture(4)]],
                          texture3d<float> fireAir [[texture(5)]],
                          texture3d<float> fireNoise [[texture(6)]], texture2d<float> fireHue [[texture(7)]]) {
    float2 full = floor(r.position.xy) * 4.0 + k.firePace.xy * 2.0 + 1.0;
    float2 uv = full * k.fireSweep.xy;
    float2 n = float2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    float3 ray = k.firePose[2].xyz + k.firePose[0].xyz * n.x + k.firePose[1].xyz * n.y;
    float long1 = length(ray);
    float3 d = ray / long1, eye = k.firePose[3].xyz;
    d = select(d, float3(1e-5), abs(d) < 1e-5);
    float stop = fireGround.read(uint2(r.position.xy)).r * long1;
    float time = k.fireState[0].w;
    float4 liveA = k.fireState[1], liveB = k.fireState[2];
    float3 ea = (k.fireBoxA * float4(eye, 1.0)).xyz, da = (k.fireBoxA * float4(d, 0.0)).xyz;
    float3 eb = (k.fireBoxB * float4(eye, 1.0)).xyz, db = (k.fireBoxB * float4(d, 0.0)).xyz;
    float2 a = liveA.x > 0.0 ? span(ea, da, 0.0, 1.0) : float2(1e6, -1.0);
    float2 b = liveB.x > 0.0 ? span(eb, db, 0.0, 1.0) : float2(1e6, -1.0);
    float3 low = k.fireCover[0].xyz, wide = k.fireCover[1].xyz;
    float3 near = float3(k.fireCover[1].w, k.fireCover[2].y, k.fireCover[2].w);
    float2 f = k.fireCover[0].w > 0.0 ? span(eye, d, near, k.fireCover[3].xyz) : float2(1e6, -1.0);
    a.y = min(a.y, stop); b.y = min(b.y, stop); f.y = min(f.y, stop);
    if (a.x >= a.y) a = float2(1e6, -1.0);
    if (b.x >= b.y) b = float2(1e6, -1.0);
    if (f.x >= f.y) f = float2(1e6, -1.0);
    float t = min(a.x, min(b.x, f.x)), end = max(a.y, max(b.y, f.y));
    if (t >= end) return float4(0, 0, 0, 1);
    float grain = fract(fireGrain(floor(r.position.xy)) + k.firePace.z * 0.61803399);
    float pixel = k.fireSweep.z;
    float3 sum = 0.0;
    float pass = 1.0;
    float mu = dot(d, k.fireTint[0].xyz);
    float3 moon = k.fireTint[1].rgb, sky = k.fireTint[2].rgb, warm = k.fireTint[3].rgb;
    float flash = k.fireTint[1].w;
    float3 bolt = float3(0.62, 0.74, 1.0) * flash;
    float3 sizeA = float3(k.fireState[3].x) * float3(80.0, 96.0, 64.0);
    float3 sizeB = float3(k.fireState[3].y) * float3(80.0, 96.0, 64.0);
    int left = int(k.firePace.w);
    float held = 0.0;
    for (int i = 0; i < left && t < end && pass > 0.012; ++i) {
        bool ia = t >= a.x && t < a.y, ib = t >= b.x && t < b.y;
        float scale = ia ? k.fireState[3].x : k.fireState[3].y;
        float stride;
        if (ia || ib) stride = max(scale * 1.15, max(t * pixel * 6.0, ((ia ? a.y - a.x : b.y - b.x)) / float(left) * 1.35));
        else {
            stride = max(1.6 + t * 0.022, (f.y - f.x) / float(left) * 1.2);
            if (t < a.x && a.x < 1e5) stride = min(stride, max(a.x - t, 0.05));
            if (t < b.x && b.x < 1e5) stride = min(stride, max(b.x - t, 0.05));
            if (!(t >= f.x && t < f.y)) {
                float next = min(t < a.x ? a.x : 1e6, min(t < b.x ? b.x : 1e6, t < f.x ? f.x : 1e6));
                if (next > 1e5) break;
                t = next + 0.001;
                continue;
            }
        }
        if (held > 0.0) { stride *= 1.0 + held; }
        stride = min(stride, end - t);
        float s = t + stride * grain;
        t += stride;
        float3 p = eye + d * s;
        float smoke = 0.0, flame = 0.0, own = 0.0, steam = 0.3;
        float3 light = 0.0, glow = 0.0;
        float fine = saturate(1.4 - s * pixel * 5.0);
        if (ia) {
            float3 u = ea + da * s;
            float w = rimmed(u) * liveA.x;
            Puff q = hearthAt(u, sizeA, liveA, fine, k.fireState[3].zw, fireGasA, fireLitA, fireNoise, fireHue, time);
            smoke = q.smoke * w; flame = q.flame * w; glow = q.glow; light = q.light; steam = q.steam; own = w;
        }
        if (ib) {
            float3 u = eb + db * s;
            float w = rimmed(u) * liveB.x * (1.0 - own);
            Puff q = hearthAt(u, sizeB, liveB, fine, k.fireState[3].zw, fireGasB, fireLitB, fireNoise, fireHue, time);
            float share = w / max(w + own, 0.001);
            smoke += q.smoke * w; flame += q.flame * w;
            glow = mix(glow, q.glow, q.flame * w / max(flame, 0.001)); light = mix(light, q.light, share); steam = mix(steam, q.steam, share); own += w;
        }
        if (own < 0.999 && s >= f.x && s < f.y) {
            float3 u = (p - low) / wide;
            float3 slide = float3(k.fireCover[2].x, time * 0.35, k.fireCover[2].z);
            float3 na = noiseWarp(fireNoise, p, slide);
            float3 nb = fireNoise.sample(fireWrap, (p - slide * 1.15) * 0.052, level(0)).rgb - 0.5;
            float4 lf = fireAir.sample(fireTap, u + (na * float3(17.0, 10.0, 17.0) + nb * float3(8.0, 6.0, 8.0)) / wide, level(0));
            float3 brim = min(p - near, k.fireCover[3].xyz - p);
            float field = lf.a * smoothstep(0.0, 9.0, min(brim.x, brim.z)) * smoothstep(0.0, 8.0, k.fireCover[3].y - p.y);
            if (field > 0.0005) {
                float4 cut = fireNoise.sample(fireWrap, (p - slide) * float3(0.034, 0.045, 0.034), level(0));
                float bite = fireNoise.sample(fireWrap, (p - slide * 1.1) * 0.062 + 0.3, level(0)).a;
                float lump = cut.a * 0.30 + bite * 0.16 + cut.r * 0.38 + cut.b * 0.26;
                float shape = smoothstep(0.0, 0.34, lump - 0.71 + 0.34 * saturate(sqrt(field) * 2.2));
                float part = field * 1.5 * shape * (1.0 - own);
                float swell = mix(0.40, 1.75, smoothstep(0.42, 0.80, lump + (na.y + nb.y) * 0.25));
                float share = part / max(smoke + part, 0.0001);
                light = mix(light, lf.rgb * float3(swell, swell, mix(1.0, swell, 0.6)), share);
                steam = mix(steam, 0.35, share);
                smoke += part;
            }
        }
        float dull = smoke * smokeExtinction, burn = flame * k.fireHaze.w * 0.7;
        float total = dull + burn;
        held = total < 0.004 ? min(held + 0.35, 1.2) : 0.0;
        if (total < 0.0008) continue;
        float3 lit = smokeLight(smokeAlbedo(steam), moon * 0.26, light.x, mu, sky * 0.22 + bolt, light.y, warm * (light.z * 3.0 / (1.0 + light.z * 0.62)));
        float gone = exp(-total * stride);
        float far = pow(saturate((s - k.fireView.z) / (k.fireView.w - k.fireView.z)), 1.1);
        float3 out = (mix(glow, k.fireHaze.rgb, far * 0.10) * burn + mix(lit, k.fireHaze.rgb, far * 0.22) * dull) / total;
        sum += out * pass * (1.0 - gone);
        pass *= gone;
    }
    if (pass <= 0.012) pass = 0.0;
    return float4(sum, pass);
}

fragment float4 fireSettled(FireRay r [[stage_in]], constant FireKnobs &k [[buffer(0)]],
                            texture2d<float> fireNow [[texture(0)]], texture2d<float> fireOld [[texture(1)]],
                            texture2d<float> fireGround [[texture(2)]], depth2d<float> fireDepth [[texture(3)]]) {
    float2 id = floor(r.position.xy);
    uint2 edge = uint2(fireDepth.get_width() - 1, fireDepth.get_height() - 1);
    float own = fireReach(fireDepth.read(min(uint2(id * 2.0), edge)), k.fireView);
    int2 limit = int2(fireNow.get_width(), fireNow.get_height()) - 1;
    float2 place = (id - k.firePace.xy) * 0.5;
    int2 base = int2(floor(place + 0.5));
    float4 sum = 0.0, mean = 0.0, square = 0.0;
    float broad = 0.0, filled = 0.0;
    float weight = 0.0;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        int2 q = clamp(base + int2(x, y), int2(0), limit);
        float4 v = fireNow.read(uint2(q));
        float z = fireGround.read(uint2(q)).r;
        float2 o = float2(q) - place;
        float w = exp(-dot(o, o) * 1.7) * (0.0005 + 1.0 / (1.0 + 60.0 * abs(z - own) / own));
        sum += v * w;
        weight += w;
        float g = exp(-dot(o, o) * 0.55) * (0.02 + 1.0 / (1.0 + 60.0 * abs(z - own) / own));
        mean += v * g;
        square += v * v * g;
        broad += g;
        filled = max(filled, max(max(v.r, 1.0 - v.a), max(v.g, v.b)));
    }
    if (filled < 1e-4) return float4(0.0, 0.0, 0.0, 1.0);
    sum /= weight;
    mean /= broad;
    float4 loose = sqrt(max(square / broad - mean * mean, 0.0)) * 1.7 + 0.01 * saturate(filled * 40.0) + 1e-5;
    float2 n = float2(r.uv.x * 2.0 - 1.0, 1.0 - r.uv.y * 2.0);
    float3 ray = k.firePose[2].xyz + k.firePose[0].xyz * n.x + k.firePose[1].xyz * n.y;
    float3 at = k.firePose[3].xyz + ray * min(own, k.firePose[0].w) - k.firePast[3].xyz;
    float w = dot(at, k.firePast[2].xyz);
    float2 past = float2(dot(at, k.firePast[0].xyz) / dot(k.firePast[0].xyz, k.firePast[0].xyz), dot(at, k.firePast[1].xyz) / dot(k.firePast[1].xyz, k.firePast[1].xyz)) / max(w, 0.001);
    float2 uv = float2(past.x * 0.5 + 0.5, 0.5 - past.y * 0.5);
    if (w <= 0.0 || any(uv < 0.0) || any(uv > 1.0) || k.firePast[0].w < 0.5) return sum;
    float4 old = fireOld.sample(fireTap, uv);
    float stray = max(1.0, max(max(abs(old.r - mean.r) / loose.r, abs(old.g - mean.g) / loose.g), max(abs(old.b - mean.b) / loose.b, abs(old.a - mean.a) / loose.a)));
    old = mean + (old - mean) / (stray * stray);
    bool fresh = all(abs(float2(uint2(id) & 1) - k.firePace.xy) < 0.5);
    float bright = saturate(max(sum.r, old.r) * 0.35);
    return mix(old, sum, (fresh ? 0.24 : 0.07) + 0.40 * bright);
}

fragment float4 fireCopy(FireRay r [[stage_in]], texture2d<float> fireSource [[texture(0)]]) { return fireSource.read(uint2(r.position.xy)); }

fragment float4 fireMix(FireRay r [[stage_in]], constant FireKnobs &k [[buffer(0)]], texture2d<float> fireBack [[texture(0)]],
                        texture2d<float> fireDone [[texture(1)]], depth2d<float> fireDepth [[texture(2)]],
                        texture3d<float> fireGasA [[texture(3)]], texture3d<float> fireNoise [[texture(4)]]) {
    uint2 at = uint2(r.position.xy);
    float2 spot = float2(r.uv.x * 2.0 - 1.0, 1.0 - r.uv.y * 2.0);
    if (any(spot < k.fireRect.xy) || any(spot >= k.fireRect.zw)) { return fireBack.read(at); }
    uint2 edge = uint2(fireDepth.get_width() - 1, fireDepth.get_height() - 1);
    float own = fireReach(fireDepth.read(at), k.fireView);
    float2 place = r.position.xy * 0.5 - 0.5;
    int2 base = int2(floor(place + 0.5));
    int2 limit = int2(fireDone.get_width(), fireDone.get_height()) - 1;
    float4 sum = 0.0;
    float weight = 0.0;
    for (int y = -1; y <= 1; ++y) for (int x = -1; x <= 1; ++x) {
        int2 q = clamp(base + int2(x, y), int2(0), limit);
        float z = fireReach(fireDepth.read(min(uint2(q) * 2, edge)), k.fireView);
        float2 e = abs(float2(base + int2(x, y)) - place);
        e = select(0.5 * (1.5 - e) * (1.5 - e), 0.75 - e * e, e < 0.5);
        float w = max(e.x, 0.0) * max(e.y, 0.0) * (0.001 + 1.0 / (1.0 + 90.0 * abs(z - own) / own)) + 1e-6;
        sum += fireDone.read(uint2(q)) * w;
        weight += w;
    }
    sum /= weight;
    float2 slip = 0.0;
    float reach = k.firePose[0].w;
    if (k.fireState[1].x > 0.0 && own > reach) {
        float2 n = float2(r.uv.x * 2.0 - 1.0, 1.0 - r.uv.y * 2.0);
        float3 p = k.firePose[3].xyz + (k.firePose[2].xyz + k.firePose[0].xyz * n.x + k.firePose[1].xyz * n.y) * reach;
        float3 u = (k.fireBoxA * float4(p, 1.0)).xyz;
        if (all(u > 0.0) && all(u < 1.0)) {
            float heat = fireGasA.sample(fireOpen, u, level(0)).x * rimmed(u);
            if (heat > 0.01) {
                float3 w = fireNoise.sample(fireWrap, p * 0.45 - float3(0.0, k.fireState[0].w * 1.9, 0.0), level(0)).rgb - 0.5;
                slip = w.xy * min(heat, 0.6) * 0.035 / (reach * k.fireSweep.z * float(fireBack.get_height()));
            }
        }
    }
    if (all(slip == 0.0) && max(max(sum.r, 1.0 - sum.a), max(sum.g, sum.b)) < 2e-5) return fireBack.read(at);
    float3 back = any(slip != 0.0) ? fireBack.sample(fireTap, r.uv + slip).rgb : fireBack.read(at).rgb;
    float bright = smoothstep(1.2, 3.0, max(sum.r, sum.g));
    return float4(back * sum.a + sum.rgb, max(fireBack.read(at).a * sum.a, 1.0 + bright));
}
"""

private struct FireFrame {
  var place = matrix_identity_float4x4
  var shift = matrix_identity_float4x4
  var grid = SIMD4<Float>()
  var time = SIMD4<Float>()
  var air = SIMD4<Float>()
  var travel = SIMD4<Float>()
  var nozzle = SIMD4<Float>()
  var jet = SIMD4<Float>()
  var moon = SIMD4<Float>()
  var lamps = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
}

private struct FireCover {
  var origin = SIMD4<Float>()
  var size = SIMD4<Float>()
  var moon = SIMD4<Float>()
  var lamps = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
}

private struct FireLamp {
  var group: Int
  var slot: Int
  var place: SIMD3<Float>
  var power: Float
  var beat: Float = 1
  var wide: Float = 1.5
}

private final class FireVolume {
  let texture: MTLTexture
  let contents: SCNMaterialProperty
  init?(_ device: MTLDevice, _ size: SIMD3<Int>, _ format: MTLPixelFormat, shared: Bool = false) {
    let d = MTLTextureDescriptor()
    d.textureType = .type3D
    d.pixelFormat = format
    d.width = size.x
    d.height = size.y
    d.depth = size.z
    d.usage = [.shaderRead, .shaderWrite]
    d.storageMode = shared ? .shared : .private
    guard let made = device.makeTexture(descriptor: d) else { return nil }
    texture = made
    contents = SCNMaterialProperty(contents: made)
  }
}

private final class FireHearth {
  static let grid = SIMD3(80, 96, 64)
  static let coarse = SIMD3(40, 48, 32)
  var group = -1
  var flow: [FireVolume]
  var gas: [FireVolume]
  let spin: FireVolume, spread: FireVolume, press: FireVolume, lit: FireVolume
  let fuel: [FireVolume]
  var page = 0
  var origin = SIMD3<Float>()
  var turn: Float = 0
  var voxel: Float = 0.3
  var past = matrix_identity_float4x4
  var level: Float = 0
  var wanted = false
  var debt: Float = 0
  var tau: Float = 0
  var blank = true
  var stamp = 0
  var floor: Float = 0
  var seeds = [SIMD4<Float16>](repeating: .zero, count: coarse.x * coarse.y * coarse.z)

  init?(_ device: MTLDevice) {
    func make(_ n: Int, _ size: SIMD3<Int>, _ format: MTLPixelFormat, _ shared: Bool = false) -> [FireVolume] {
      (0..<n).compactMap { _ in FireVolume(device, size, format, shared: shared) }
    }
    flow = make(2, Self.grid, .rgba16Float)
    gas = make(3, Self.grid, .rgba16Float)
    fuel = make(3, Self.coarse, .rgba16Float, true)
    let rest = make(1, Self.grid, .rgba16Float) + make(1, Self.grid, .r16Float) + make(1, Self.grid, .r32Float) + make(1, Self.coarse, .rgba16Float)
    guard flow.count == 2, gas.count == 3, fuel.count == 3, rest.count == 4 else { return nil }
    (spin, spread, press, lit) = (rest[0], rest[1], rest[2], rest[3])
  }

  var size: SIMD3<Float> { SIMD3<Float>(Self.grid) * voxel }
  var place: simd_float4x4 {
    let c = cos(turn), s = sin(turn)
    return simd_float4x4(SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(origin, 1))
  }
  var box: simd_float4x4 { simd_float4x4(diagonal: SIMD4(1 / size, 1)) * place.inverse }
  func local(_ p: SIMD3<Float>) -> SIMD3<Float> {
    let d = p - origin, c = cos(turn), s = sin(turn)
    return SIMD3(d.x * c - d.z * s, d.y, d.x * s + d.z * c)
  }
  func centre(_ p: SIMD3<Float>, _ share: SIMD3<Float>) {
    origin = .zero
    let q = place * SIMD4(size * share, 0)
    origin = p - SIMD3(q.x, q.y, q.z)
  }
}

final class FireView {
  static let limit = 2
  var viewport = CGSize(width: 2842, height: 1727)
  var quality = 1.0
  var haze = SIMD3<Float>(0.098, 0.124, 0.168)
  var hazeStart: Float = 82
  var hazeEnd: Float = 300
  private(set) var lamps = [SIMD4<Float>]()
  private(set) var gpuTime: Double {
    get { lock.withLock { cost } }
    set { lock.withLock { cost = newValue } }
  }

  private let lock = NSLock()
  private var cost = 0.0
  private weak var scene: SCNScene?
  private let eye: SCNNode
  private let group = SCNNode()
  private var device: MTLDevice?
  private var own: MTLCommandQueue?
  private var pipes = [String: MTLComputePipelineState]()
  private var noise: FireVolume?
  private var hue: SCNMaterialProperty?
  private var hearths = [FireHearth]()
  private static let airy = FireColumn.count
  private var shelf = [(gas: FireVolume, lit: FireVolume, from: Int, stamp: Int)]()
  private var smoke: FireVolume?
  private var smokePages = [FireVolume]()
  private var smokePage = 0
  private var air: FireVolume?
  private var shown = [Float]()
  private var goal: FireSmoke?
  private var bounds = (low: SIMD3<Float>(), high: SIMD3<Float>())
  private var covered = false
  private var clock: Float = 0
  private var last: Double?
  private var frame = 0
  private var pastPose = matrix_identity_float4x4
  private var pastRect = SIMD4<Float>()
  private var lights = [(node: SCNNode, group: Int, slot: Int)]()
  private var burning = [Int: FireLamp]()
  private var sparks = [Spark]()
  private var pages = [(geometry: SCNGeometry, buffer: MTLBuffer, used: Int)]()
  private var page = 0
  private var cloud = SCNNode()
  private var sparkDebt: Float = 0
  private var dice: UInt64 = 0x9e37_79b9_7f4a_7c15
  private weak var fitted: SCNTechnique?

  private struct Spark {
    var place: SIMD3<Float>
    var speed: SIMD3<Float>
    var age: Float
    var life: Float
    var size: Float
    var phase: Float
  }

  convenience init(scene: SCNScene, eye: SCNNode) {
    self.init(eye: eye)
    enter(scene)
  }

  func enter(_ scene: SCNScene) {
    self.scene = scene
    scene.rootNode.addChildNode(group)
  }

  init(eye: SCNNode) {
    self.eye = eye
    group.name = "fire-view"
    prepare()
    makeSparks()
    for _ in 0..<(FlameField.own ? 0 : 4) {
      let light = LightScale.flame(LightScale.bonfireCandela)
      light.intensity = 0
      let node = SCNNode()
      node.light = light
      node.isHidden = true
      group.addChildNode(node)
      lights.append((node, -1, -1))
    }
  }

  func reset() {
    for h in hearths {
      h.group = -1
      h.level = 0
      h.blank = true
    }
    sparks.removeAll()
    shown = []
    goal = nil
    covered = false
    last = nil
    lamps = []
    Firelight.blazes = []
    burning = [:]
    FlameField.shared.offer("fire", [])
    for i in lights.indices {
      lights[i].node.isHidden = true
      lights[i].node.light?.intensity = 0
      lights[i].group = -1
    }
    pastPose.columns.0.w = 0
  }

  static var override: (kernels: String, shader: String)?
  var muted = false

  static var shader: String { (override?.shader ?? fireShader).replacingOccurrences(of: "//OPTICS", with: FireOptics.metal) }

  static let lit = "fireOut"

  static func join(_ plan: [String: Any]) -> [String: Any] {
    guard var passes = plan["passes"] as? [String: Any], var order = plan["sequence"] as? [String],
      let first = order.firstIndex(where: { (passes[$0] as? [String: Any])?["draw"] as? String == "DRAW_SCENE" }),
      let outputs = (passes[order[first]] as? [String: Any])?["outputs"] as? [String: String],
      let color = outputs["color"], let depth = outputs["depth"]
    else { return plan }
    var symbols = plan["symbols"] as? [String: Any] ?? [:], targets = plan["targets"] as? [String: Any] ?? [:]
    let vectors = ["fireRect", "firePace", "fireView", "fireHaze", "fireSweep"]
    let matrices = ["firePose", "firePast", "fireBoxA", "fireBoxB", "fireState", "fireTint", "fireCover"]
    let maps = ["fireGasA", "fireLitA", "fireGasB", "fireLitB", "fireAir", "fireNoise", "fireHue"]
    for v in vectors { symbols[v] = ["type": "vec4"] }
    for m in matrices { symbols[m] = ["type": "mat4"] }
    for m in maps { symbols[m] = ["type": "sampler2D"] }
    func target(_ scale: Double, _ format: String, _ kept: Bool = false) -> [String: Any] {
      ["type": "color", "format": format, "scaleFactor": scale, "persistent": kept]
    }
    targets["fireFar"] = target(0.25, "r32f")
    targets["fireLow"] = target(0.25, "rgba16f")
    targets["fireMid"] = target(0.5, "rgba16f")
    targets["fireHold"] = target(0.5, "rgba16f", true)
    targets[lit] = target(1, "rgba16f")
    for name in order[(first + 1)...] {
      guard var step = passes[name] as? [String: Any], var inputs = step["inputs"] as? [String: Any] else { continue }
      for (key, source) in inputs where source as? String == color { inputs[key] = lit }
      step["inputs"] = inputs
      passes[name] = step
    }
    func pass(_ shader: String, _ out: String, _ inputs: [String: String]) -> [String: Any] {
      var all = inputs
      for k in vectors + matrices { all[k] = k }
      return ["draw": "DRAW_QUAD", "metalVertexShader": shader == "fireMix" ? "fireWhole" : "fireWide", "metalFragmentShader": shader, "inputs": all, "outputs": ["color": out]]
    }
    passes["fireDeepPass"] = pass("fireDeep", "fireFar", ["fireDepth": depth])
    passes["fireMarchPass"] = pass("fireMarch", "fireLow", ["fireGround": "fireFar"].merging(maps.map { ($0, $0) }) { a, _ in a })
    passes["fireSettlePass"] = pass("fireSettled", "fireMid", ["fireNow": "fireLow", "fireOld": "fireHold", "fireGround": "fireFar", "fireDepth": depth])
    passes["fireHoldPass"] = pass("fireCopy", "fireHold", ["fireSource": "fireMid"])
    passes["fireMixPass"] = pass(
      "fireMix", lit, ["fireBack": color, "fireDone": "fireHold", "fireDepth": depth, "fireGasA": "fireGasA", "fireNoise": "fireNoise"])
    order.insert(contentsOf: ["fireDeepPass", "fireMarchPass", "fireSettlePass", "fireHoldPass", "fireMixPass"], at: first + 1)
    var joined = plan
    joined["passes"] = passes
    joined["sequence"] = order
    joined["symbols"] = symbols
    joined["targets"] = targets
    return joined
  }

  func update(_ input: FireInput, time: Double, queue: MTLCommandQueue? = nil) {
    let dt = Float(last.map { min(0.1, max(0, time - $0)) } ?? 0)
    last = time
    clock += dt
    guard let queue = queue ?? own, !pipes.isEmpty else { return }
    assign(input, dt)
    let found = kindle(input)
    shine(found, dt)
    let cover = blanket(input, dt)
    let steps = hearths.filter { $0.group >= 0 && $0.debt > 0 }
    if !steps.isEmpty || cover, let commands = queue.makeCommandBuffer() {
      for h in steps { run(h, input, found, commands) }
      if cover { light(found, commands) }
      commands.addCompletedHandler { [weak self] c in self?.gpuTime = c.gpuEndTime - c.gpuStartTime }
      commands.commit()
    }
    spit(input, found, dt)
    send(input, queue)
    frame += 1
  }

  private func strength(_ input: FireInput) -> [Int: (power: Float, low: SIMD3<Float>, high: SIMD3<Float>)] {
    var all = [Int: (power: Float, low: SIMD3<Float>, high: SIMD3<Float>)]()
    for c in input.cells where c.heat > 0.01 {
      let p = c.heat * max(0.3, c.flame) * simd_reduce_max(c.size)
      let low = c.place - c.size / 2, high = c.place + c.size / 2 + SIMD3(0, c.flame, 0)
      if let old = all[c.group] {
        all[c.group] = (old.power + p, simd_min(old.low, low), simd_max(old.high, high))
      } else { all[c.group] = (p, low, high) }
    }
    return all
  }

  private func assign(_ input: FireInput, _ dt: Float) {
    var all = strength(input)
    for b in input.breaths where b.age < b.duration + 2.5 {
      let far = b.place + simd_normalize(b.way) * 22
      all[b.group] = (900, simd_min(b.place, far), simd_max(b.place, far))
    }
    let from = eye.simdWorldPosition
    let held = Set(hearths.map(\.group))
    let ranked = all.map { key, v -> (Int, Float) in
      let d = simd_distance(from, (v.low + v.high) / 2)
      return (key, v.power / (100 + d * d) * (held.contains(key) ? 1.4 : 1))
    }.sorted { $0.1 > $1.1 }.prefix(Self.limit).map(\.0)
    for h in hearths {
      h.wanted = ranked.contains(h.group)
      if h.group >= 0, !h.wanted, all[h.group] == nil { h.level = max(0, h.level - dt / 14) } else if h.group >= 0 {
        h.level = h.wanted ? min(1, h.level + dt / 0.6) : max(0, h.level - dt / 0.8)
      }
      if h.level <= 0, !h.wanted { h.group = -1 }
    }
    for key in ranked where !hearths.contains(where: { $0.group == key }) {
      guard let h = hearths.first(where: { $0.group < 0 }) ?? grow(), let v = all[key] else { continue }
      h.group = key
      h.level = 0
      h.wanted = true
      h.blank = true
      settle(h, input, v.low, v.high)
      h.past = h.place
    }
    for h in hearths where h.group >= 0 {
      if input.breaths.contains(where: { $0.group == h.group }) { settle(h, input, .zero, .zero) }
      let d = max(1, simd_distance(from, h.origin + SIMD3(0, h.size.y / 2, 0)) - h.size.x * 0.4)
      let tall = h.size.y / d / (2 * tan(Float(eye.camera?.fieldOfView ?? 48) * .pi / 360)) * Float(viewport.height)
      let pace: Float = seen(h) ? (tall > 260 ? 1.0 / 30 : tall > 90 ? 1.0 / 20 : 1.0 / 12) : 1.0 / 6
      h.tau += dt
      h.debt = h.tau >= pace - 0.002 || h.blank ? max(h.tau, 1.0 / 60) : 0
      if h.debt > 0 { h.tau = 0 }
    }
  }

  private func grow() -> FireHearth? {
    guard hearths.count < Self.limit, let device, let made = FireHearth(device) else { return nil }
    hearths.append(made)
    return made
  }

  private func settle(_ h: FireHearth, _ input: FireInput, _ low: SIMD3<Float>, _ high: SIMD3<Float>) {
    let blow = Air.shared.state.blow
    if let b = input.breaths.first(where: { $0.group == h.group }) {
      let way = simd_normalize(b.way)
      h.voxel = 0.36
      h.turn = atan2(-way.z, way.x)
      let ground = Air.shared.ground(b.place.x + way.x * 14, b.place.z + way.z * 14)
      h.centre(b.place, SIMD3(0.09, 0.5, 0.5))
      if h.origin.y < ground { h.origin.y = ground }
      h.floor = h.origin.y - ground
      return
    }
    var middle = (low + high) / 2, wide = high - low, base = low.y
    h.turn = 0
    if let p = input.places.first(where: { $0.group == h.group }) {
      middle = p.at
      wide = p.size
      base = p.at.y
      h.turn = p.heading
    }
    let grid = SIMD3<Float>(FireHearth.grid)
    let needX: Float = (wide.x * 1.25 + 4) / grid.x
    let needY: Float = (wide.y + 1.7 * max(wide.y, wide.z)) / grid.y
    let needZ: Float = (wide.z * 1.7 + 5) / grid.z
    h.voxel = min(0.42, max(0.09, max(needX, max(needY, needZ))))
    let speed = simd_length(blow), lean = speed > 0.1 ? blow / speed * min(1, speed / 8) : .zero
    let c = cos(h.turn), s = sin(h.turn)
    let side = SIMD2(lean.x * c - lean.y * s, lean.x * s + lean.y * c)
    let share = SIMD3(0.5 - side.x * 0.2, 0, 0.5 - side.y * 0.2)
    h.centre(SIMD3(middle.x, base, middle.z), share)
    h.floor = 0
  }

  private func seen(_ h: FireHearth) -> Bool { h.level > 0 && rect([corners(h)]) != nil }

  private func corners(_ h: FireHearth) -> [SIMD3<Float>] {
    (0..<8).map {
      let q = h.place * SIMD4(h.size * SIMD3(Float($0 & 1), Float(($0 >> 1) & 1), Float($0 >> 2)), 1)
      return SIMD3(q.x, q.y, q.z)
    }
  }

  private func rect(_ sets: [[SIMD3<Float>]]) -> SIMD4<Float>? {
    let ty = tan(Float(eye.camera?.fieldOfView ?? 48) * .pi / 360), tx = ty * Float(viewport.width / max(1, viewport.height))
    let world = eye.simdWorldTransform.inverse
    var total: SIMD4<Float>?
    for set in sets {
      var low = SIMD2<Float>(2, 2), high = SIMD2<Float>(-2, -2), front = 0
      for p in set {
        let v = world * SIMD4(p, 1)
        if v.z < -0.3 {
          front += 1
          let n = SIMD2(v.x / tx, v.y / ty) / -v.z
          low = simd_min(low, n)
          high = simd_max(high, n)
        }
      }
      if front == 0 { continue }
      if front < set.count {
        low = SIMD2(-1, -1)
        high = SIMD2(1, 1)
      }
      low = simd_max(low - 0.02, SIMD2(-1, -1))
      high = simd_min(high + 0.02, SIMD2(1, 1))
      guard low.x < high.x, low.y < high.y else { continue }
      let r = SIMD4(low.x, low.y, high.x, high.y)
      total = total.map { SIMD4(min($0.x, r.x), min($0.y, r.y), max($0.z, r.z), max($0.w, r.w)) } ?? r
    }
    return total
  }

  private func kindle(_ input: FireInput) -> [FireLamp] {
    var found = [FireLamp]()
    var sums = [Int: [(SIMD4<Float>, Float, Float)]]()
    let frames = Dictionary(input.places.map { ($0.group, $0) }, uniquingKeysWith: { a, _ in a })
    for c in input.cells where c.heat > 0.02 {
      let p = c.heat * max(0.25, c.flame) * simd_reduce_max(c.size) * (1 - 0.75 * c.closed)
      var bin = 0
      if let f = frames[c.group] {
        let d = c.place - f.at, x = d.x * cos(f.heading) - d.z * sin(f.heading)
        bin = min(2, max(0, Int((x / f.size.x + 0.5) * 3)))
      }
      let at = c.place + SIMD3(0, 0.45 * c.flame, 0)
      sums[c.group, default: [(SIMD4<Float>, Float, Float)](repeating: (.zero, 0, 0), count: 3)][bin].0 += SIMD4(at * p, p)
      sums[c.group]![bin].1 += p
    }
    for (key, bins) in sums {
      let whole = bins.reduce(0) { $0 + $1.1 }
      guard whole > 0.01 else { continue }
      let total = 13 * pow(whole, 0.6)
      for (k, b) in bins.enumerated() where b.1 > 0.001 {
        let at = SIMD3(b.0.x, b.0.y, b.0.z) / b.0.w, power = total * b.1 / whole
        let beat = flicker(Float(key * 3 + k), sqrt(whole) * 0.6)
        found.append(FireLamp(group: key, slot: k, place: at, power: power * beat, beat: beat, wide: frames[key].map { max($0.size.x, $0.size.z) * 0.6 } ?? 1.5))
      }
    }
    for b in input.breaths where b.age < b.duration {
      let on = min(1, b.age / 0.25) * min(1, (b.duration - b.age) / 0.3) * b.heat
      for k in 0..<3 {
        let at = b.place + simd_normalize(b.way) * (4 + Float(k) * 6)
        let beat = flicker(Float(b.group * 3 + k), 2)
        found.append(FireLamp(group: b.group, slot: k, place: at, power: 190 * on * beat, beat: beat))
      }
    }
    found.sort { $0.power > $1.power }
    lamps = found.prefix(12).map { SIMD4($0.place, $0.power * 0.3) }
    Firelight.blazes = lamps
    return found
  }

  private func flicker(_ seed: Float, _ wide: Float) -> Float {
    func step(_ x: Float) -> Float {
      func hash(_ n: Float) -> Float {
        let v = sin(n * 127.1 + seed * 311.7) * 43758.547
        return v - floor(v)
      }
      let i = floor(x), f = x - i
      return hash(i) + (hash(i + 1) - hash(i)) * f * f * (3 - 2 * f) - 0.5
    }
    let puff = 1.5 / max(0.2, wide).squareRoot()
    let slow: Float = 0.34 * step(clock * puff)
    let mid: Float = 0.24 * step(clock * puff * 2.7 + 31)
    let fast: Float = 0.16 * step(clock * 7.3 + 77)
    return max(0.35, 1 + slow + mid + fast)
  }

  private func glow(_ found: [FireLamp], _ dt: Float) {
    var dying = Set(burning.keys)
    for lamp in found.prefix(12) {
      let key = (lamp.group & 0xffffff) * 4 + lamp.slot
      dying.remove(key)
      var next = lamp
      next.power /= max(0.01, lamp.beat)
      if let old = burning[key], simd_distance(old.place, lamp.place) < 12 {
        next.place = simd_mix(old.place, lamp.place, SIMD3(repeating: min(1, dt * 4)))
        next.power = old.power + (next.power - old.power) * min(1, dt * 5)
      } else {
        next.power *= min(1, dt * 5)
      }
      burning[key] = next
    }
    for key in dying {
      burning[key]!.power *= max(0, 1 - dt * 5)
      if burning[key]!.power < 0.05 { burning[key] = nil }
    }
    let tone = SIMD3<Float>(LightScale.linear(LightScale.flameKelvin))
    FlameField.shared.offer("fire", burning.map { key, lamp in
      let reach = min(130, max(12, (lamp.power / 0.01).squareRoot())) * 0.8
      return Flame(key: key, place: lamp.place, tone: tone * lamp.power * lamp.beat, reach: reach, width: min(2.5, lamp.wide * 0.4), clear: min(lamp.wide, reach * 0.4), core: 2, shaded: true, stay: 0.5)
    })
  }

  private func shine(_ found: [FireLamp], _ dt: Float) {
    if FlameField.own { return glow(found, dt) }
    let best = found.prefix(lights.count)
    for i in lights.indices where !best.contains(where: { $0.group == lights[i].group && $0.slot == lights[i].slot }) { lights[i].group = -1 }
    for lamp in best {
      guard let i = lights.firstIndex(where: { $0.group == lamp.group && $0.slot == lamp.slot }) ?? lights.firstIndex(where: { $0.group < 0 }) else { continue }
      let new = lights[i].group < 0
      (lights[i].group, lights[i].slot) = (lamp.group, lamp.slot)
      let node = lights[i].node
      node.simdPosition = new ? lamp.place : simd_mix(node.simdPosition, lamp.place, SIMD3(repeating: min(1, dt * 4)))
      node.isHidden = false
      let now = Float(node.light!.intensity), aim = lamp.power * .pi
      node.light!.intensity = CGFloat(now + (aim - now) * min(1, dt * 14))
      node.light!.attenuationEndDistance = CGFloat(min(130, max(12, (lamp.power / 0.01).squareRoot())))
    }
    for l in lights where l.group < 0 {
      l.node.light!.intensity *= CGFloat(max(0, 1 - dt * 5))
      if l.node.light!.intensity < 1 { l.node.isHidden = true }
    }
  }

  private func blanket(_ input: FireInput, _ dt: Float) -> Bool {
    if let s = input.smoke, s.density.count == s.count.x * s.count.y * s.count.z, s.density.count > 0 {
      let same = goal.map { $0.count == s.count && $0.origin == s.origin && $0.step == s.step } ?? false
      goal = s
      if !same || smokePages.isEmpty {
        guard let device else { return false }
        smokePages = (0..<3).compactMap { _ in FireVolume(device, s.count, .r16Float, shared: true) }
        shown = s.density
      }
    } else { goal = nil }
    guard let s = goal, smokePages.count == 3, air != nil else {
      covered = false
      return false
    }
    let rate = 1 - exp(-dt * 6)
    var data = [Float16](repeating: 0, count: shown.count)
    var low = s.count, high = SIMD3(repeating: -1), i = 0
    shown.withUnsafeMutableBufferPointer { now in
      s.density.withUnsafeBufferPointer { aim in
        for z in 0..<s.count.z {
          for y in 0..<s.count.y {
            for x in 0..<s.count.x {
              let v = now[i] + (aim[i] - now[i]) * rate
              now[i] = v
              if v > 0.0008 {
                data[i] = Float16(v)
                low = SIMD3(min(low.x, x), min(low.y, y), min(low.z, z))
                high = SIMD3(max(high.x, x), max(high.y, y), max(high.z, z))
              }
              i += 1
            }
          }
        }
      }
    }
    covered = high.x >= 0
    guard covered else { return false }
    let whole = s.step * SIMD3<Float>(s.count)
    bounds.low = simd_max(s.origin, s.origin + s.step * (SIMD3<Float>(low) - 3))
    bounds.high = simd_min(s.origin + whole, s.origin + s.step * (SIMD3<Float>(high) + 4))
    smokePage = (smokePage + 1) % 3
    smoke = smokePages[smokePage]
    smoke!.texture.replace(
      region: MTLRegionMake3D(0, 0, 0, s.count.x, s.count.y, s.count.z), mipmapLevel: 0, slice: 0, withBytes: data,
      bytesPerRow: s.count.x * 2, bytesPerImage: s.count.x * s.count.y * 2)
    return true
  }

  private func plant(_ h: FireHearth, _ input: FireInput) {
    let grid = FireHearth.coarse, step = h.voxel * 2
    h.seeds.withUnsafeMutableBufferPointer { out in
      out.update(repeating: .zero)
      for c in input.cells where c.group == h.group && (c.heat > 0.01 || c.closed > 0.05 || c.steam > 0.01) {
        let p = h.local(c.place) / step - 0.5
        let half = SIMD3(c.size.x, c.size.y, c.size.z) / 2 / step
        let low = simd_max(SIMD3<Int>(p - half - 0.45, rounding: .up), SIMD3(0, 0, 0)), high = simd_min(SIMD3<Int>(p + half + 0.45, rounding: .down), grid &- 1)
        guard low.x <= high.x, low.y <= high.y, low.z <= high.z else { continue }
        let v = SIMD4<Float16>(Float16(c.heat), Float16(min(2, max(0.12, c.flame / 6))), Float16(c.closed), Float16(c.steam))
        for z in low.z...high.z { for y in low.y...high.y { for x in low.x...high.x {
          let k = (z * grid.y + y) * grid.x + x
          out[k] = simd_max(out[k], v)
        } } }
      }
    }
    h.page = (h.page + 1) % 3
    h.fuel[h.page].texture.replace(
      region: MTLRegionMake3D(0, 0, 0, grid.x, grid.y, grid.z), mipmapLevel: 0, slice: 0, withBytes: h.seeds,
      bytesPerRow: grid.x * 8, bytesPerImage: grid.x * grid.y * 8)
  }

  private func run(_ h: FireHearth, _ input: FireInput, _ found: [FireLamp], _ commands: MTLCommandBuffer) {
    plant(h, input)
    guard let noise else { return }
    if h.blank, let fill = commands.makeComputeCommandEncoder() {
      fill.setComputePipelineState(pipes["fireClear"]!)
      for v in h.flow + h.gas + [h.press] {
        fill.setTexture(v.texture, index: 0)
        fill.dispatchThreads(MTLSize(width: 80, height: 96, depth: 64), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))
      }
      fill.endEncoding()
      h.blank = false
      h.past = h.place
    }
    var f = FireFrame()
    f.place = h.place
    f.shift = h.past.inverse * h.place
    f.grid = SIMD4(SIMD3<Float>(FireHearth.grid), h.voxel)
    f.time = SIMD4(min(0.09, h.debt), clock, 1.0, 5.5)
    f.air = Air.shared.state.packed
    f.travel = SIMD4(Air.shared.state.travel.x, Air.shared.state.travel.y, input.rain, h.floor)
    if let b = input.breaths.first(where: { $0.group == h.group }), b.age < b.duration {
      let way = simd_normalize(b.way), c = cos(h.turn), s = sin(h.turn)
      let on = min(1, b.age / 0.2) * min(1, (b.duration - b.age) / 0.3)
      f.nozzle = SIMD4(h.local(b.place), b.radius)
      f.jet = SIMD4(SIMD3(way.x * c - way.z * s, way.y, way.x * s + way.z * c) * b.speed * (0.4 + 0.6 * on), b.heat * on)
    }
    let c = cos(h.turn), s = sin(h.turn), m = LightScale.moonKey
    let near = found.filter { simd_distance($0.place, h.origin + SIMD3(0, h.size.y * 0.3, 0)) < 90 }.prefix(8)
    f.moon = SIMD4(m.x * c - m.z * s, m.y, m.x * s + m.z * c, Float(near.count))
    withUnsafeMutableBytes(of: &f.lamps) { raw in
      let p = raw.bindMemory(to: SIMD4<Float>.self)
      for (i, l) in near.enumerated() { p[i] = SIMD4(h.local(l.place), l.power) }
    }
    h.past = h.place
    guard let e = commands.makeComputeCommandEncoder() else { return }
    let all = MTLSize(width: 80, height: 96, depth: 64), team = MTLSize(width: 8, height: 8, depth: 4)
    e.setBytes(&f, length: MemoryLayout<FireFrame>.stride, index: 0)
    func go(_ name: String, _ maps: [FireVolume], _ size: MTLSize? = nil) {
      e.setComputePipelineState(pipes[name]!)
      e.setTextures(maps.map(\.texture), range: 0..<maps.count)
      e.dispatchThreads(size ?? all, threadsPerThreadgroup: team)
    }
    let fuel = h.fuel[h.page]
    go("fireCurl", [h.flow[0], h.spin])
    go("fireStir", [h.flow[0], h.spin, h.gas[0], fuel, h.flow[1], noise])
    go("fireSpread", [h.flow[1], h.gas[0], h.spread])
    for i in 0..<14 {
      var odd = UInt32(i & 1)
      e.setBytes(&odd, length: 4, index: 1)
      go("firePress", [h.press, h.spread], MTLSize(width: 40, height: 96, depth: 64))
    }
    go("fireSettle", [h.flow[1], h.press, h.flow[0]])
    go("fireCarry", [h.flow[0], h.gas[0], h.gas[1]])
    go("fireBurn", [h.flow[0], h.gas[0], h.gas[1], fuel, h.gas[2], noise])
    go("fireGlow", [h.gas[2], h.lit, h.flow[0]], MTLSize(width: 40, height: 48, depth: 32))
    h.gas.swapAt(0, 2)
    h.stamp += 1
    e.endEncoding()
  }

  private func light(_ found: [FireLamp], _ commands: MTLCommandBuffer) {
    guard let s = goal, let smoke, let air, let e = commands.makeComputeCommandEncoder() else { return }
    var c = FireCover()
    c.origin = SIMD4(s.origin, 0)
    c.size = SIMD4(s.step * SIMD3<Float>(s.count), 0)
    let near = found.prefix(8)
    c.moon = SIMD4(LightScale.moonKey, Float(near.count))
    withUnsafeMutableBytes(of: &c.lamps) { raw in
      let p = raw.bindMemory(to: SIMD4<Float>.self)
      for (i, l) in near.enumerated() { p[i] = SIMD4(l.place, l.power) }
    }
    e.setComputePipelineState(pipes["fireField"]!)
    e.setBytes(&c, length: MemoryLayout<FireCover>.stride, index: 0)
    e.setTextures([smoke.texture, air.texture], range: 0..<2)
    e.dispatchThreads(MTLSize(width: Self.airy.x, height: Self.airy.y, depth: Self.airy.z), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))
    e.endEncoding()
  }

  func rest() {
    guard let technique = eye.camera?.technique, fitted !== technique else { return }
    technique.setValue(NSValue(scnVector4: SCNVector4(-3, -3, -3, -3)), forKey: "fireRect")
    fit(technique)
  }

  private func fit(_ technique: SCNTechnique) {
    guard fitted !== technique, let noise, let hue, let air, shelf.count == 2 else { return }
    let maps = ["fireGasA": shelf[0].gas, "fireLitA": shelf[0].lit, "fireGasB": shelf[1].gas, "fireLitB": shelf[1].lit, "fireAir": air, "fireNoise": noise]
    for (name, v) in maps { technique.setObject(v.contents, forKeyedSubscript: name as NSString) }
    technique.setObject(hue, forKeyedSubscript: "fireHue" as NSString)
    fitted = technique
  }

  private func stage(_ live: [FireHearth], _ queue: MTLCommandQueue) {
    let due = live.prefix(shelf.count).enumerated().filter { shelf[$0.offset].from != $0.element.group || shelf[$0.offset].stamp != $0.element.stamp }
    guard !due.isEmpty, let commands = queue.makeCommandBuffer(), let e = commands.makeBlitCommandEncoder() else { return }
    for (i, h) in due {
      e.copy(from: h.gas[0].texture, to: shelf[i].gas.texture)
      e.copy(from: h.lit.texture, to: shelf[i].lit.texture)
      shelf[i].from = h.group
      shelf[i].stamp = h.stamp
    }
    e.endEncoding()
    commands.commit()
  }

  private func send(_ input: FireInput, _ queue: MTLCommandQueue) {
    guard let technique = eye.camera?.technique, let camera = eye.camera else { return }
    func put(_ name: String, _ v: SIMD4<Float>) { technique.setValue(NSValue(scnVector4: SCNVector4(v)), forKey: name) }
    func put(_ name: String, _ m: simd_float4x4) { technique.setValue(NSValue(scnMatrix4: SCNMatrix4(m)), forKey: name) }
    let live = hearths.filter { $0.group >= 0 && $0.level > 0.001 && !$0.blank && seen($0) }
      .sorted { simd_distance($0.origin, eye.simdWorldPosition) < simd_distance($1.origin, eye.simdWorldPosition) }
    var sets = live.map(corners)
    if covered {
      let span: SIMD3<Float> = bounds.high - bounds.low
      sets.append((0..<8).map { i -> SIMD3<Float> in
        let part = SIMD3<Float>(Float(i & 1), Float((i >> 1) & 1), Float(i >> 2))
        return bounds.low + span * part
      })
    }
    let area = muted ? nil : rect(sets)
    let ty = tan(Float(camera.fieldOfView) * .pi / 360), tx = ty * Float(viewport.width / max(1, viewport.height))
    let pose = eye.simdWorldTransform
    func axis(_ c: SIMD4<Float>) -> SIMD3<Float> { simd_normalize(SIMD3(c.x, c.y, c.z)) }
    let ahead = -axis(pose.columns.2), from = SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z)
    var reach: Float = 200
    if let h = live.first {
      let mid = h.place * SIMD4(h.size * SIMD3(0.5, 0.3, 0.5), 1)
      reach = max(2, simd_dot(SIMD3(mid.x, mid.y, mid.z) - from, ahead))
    } else if covered { reach = max(10, simd_dot((bounds.low + bounds.high) / 2 - from, ahead)) }
    let right: SIMD3<Float> = axis(pose.columns.0) * tx, up: SIMD3<Float> = axis(pose.columns.1) * ty
    let now = simd_float4x4(SIMD4<Float>(right, reach), SIMD4<Float>(up, 0), SIMD4<Float>(ahead, 0), SIMD4<Float>(from, 1))
    let spots: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 1)]
    let q = Float(min(1, max(0, quality)))
    put("fireRect", area ?? SIMD4(-3, -3, -3, -3))
    let turn = Float((frame / 4) % 64), count: Float = 26 + 30 * q
    put("firePace", SIMD4<Float>(spots[frame % 4].x, spots[frame % 4].y, turn, count))
    let close = Float(camera.zNear), away = Float(camera.zFar)
    put("fireView", SIMD4<Float>(close, away, HazeLaw.drawn ? 1e6 : hazeStart, HazeLaw.drawn ? 2e6 : hazeEnd))
    put("fireHaze", SIMD4<Float>(haze, 1.35))
    let wide = Float(viewport.width), high = Float(viewport.height)
    put("fireSweep", SIMD4<Float>(1 / wide, 1 / high, 2 * ty / high, 0))
    put("firePose", now)
    var old = pastPose
    old.columns.0.w = area != nil && pastRect.x > -2 ? pastPose.columns.0.w : 0
    put("firePast", old)
    pastPose = now
    pastPose.columns.0.w = 1
    pastRect = area ?? SIMD4(-3, -3, -3, -3)
    fit(technique)
    guard area != nil else { return }
    stage(live, queue)
    let first = live.first, second = live.count > 1 ? live[1] : nil
    put("fireBoxA", first?.box ?? matrix_identity_float4x4)
    put("fireBoxB", second?.box ?? matrix_identity_float4x4)
    func state(_ h: FireHearth?) -> SIMD4<Float> { h.map { SIMD4($0.level, $0.tau, 1, 0) } ?? .zero }
    let turned = first?.turn ?? 0, blow = Air.shared.state.blow
    let alongX: Float = blow.x * cos(turned) - blow.y * sin(turned), alongZ: Float = blow.x * sin(turned) + blow.y * cos(turned)
    let scales = SIMD4<Float>(first?.voxel ?? 1, second?.voxel ?? 1, alongX * 0.6, alongZ * 0.6)
    put("fireState", simd_float4x4(SIMD4<Float>(0, 0, 0, clock), state(first), state(second), scales))
    let tone = Firelight.smoke(SIMD3(1, 1, 1), SIMD3(0, 1e7, 0))
    let level = Float(simd_dot(SkyCycle.moonLight, SIMD3(0.2126, 0.7152, 0.0722)) * SkyCycle.direct)
    let moon: SIMD3<Float> = tone.cool * level
    let sky: SIMD3<Float> = tone.cool * (0.045 + 0.085 * input.moonlight)
    let strike: Float = input.flash * Float(LightScale.lightningIlluminance) * 0.25
    var tint = simd_float4x4()
    tint.columns.0 = SIMD4<Float>(LightScale.moonKey, 0)
    tint.columns.1 = SIMD4<Float>(moon, strike)
    tint.columns.2 = SIMD4<Float>(sky, 0)
    tint.columns.3 = SIMD4<Float>(1, 0.41, 0.13, 0)
    put("fireTint", tint)
    let travel = Air.shared.state.travel
    var cover = simd_float4x4()
    if covered, let s = goal {
      let whole: SIMD3<Float> = s.step * SIMD3<Float>(s.count)
      cover.columns.0 = SIMD4<Float>(s.origin, 1)
      cover.columns.1 = SIMD4<Float>(whole, bounds.low.x)
      cover.columns.2 = SIMD4<Float>(travel.x, bounds.low.y, travel.y, bounds.low.z)
      cover.columns.3 = SIMD4<Float>(bounds.high, 0)
    }
    put("fireCover", cover)
  }

  private func roll() -> Float {
    dice ^= dice << 13
    dice ^= dice >> 7
    dice ^= dice << 17
    return Float(dice >> 40) / 16_777_216
  }

  private func spit(_ input: FireInput, _ found: [FireLamp], _ dt: Float) {
    let hot = input.cells.filter { $0.heat > 0.15 && $0.closed < 0.6 }
    let power = found.reduce(0) { $0 + $1.power }
    let cap = Int(Double(Self.most) * (0.3 + 0.7 * min(1, max(0, quality)))) - input.embers.count
    if !hot.isEmpty, dt > 0 {
      sparkDebt = min(60, sparkDebt + dt * min(330, power * 0.42) * (1 - 0.6 * input.rain))
      while sparkDebt >= 1 {
        sparkDebt -= 1
        guard sparks.count < cap else { continue }
        let c = hot[min(hot.count - 1, Int(roll() * Float(hot.count)))]
        guard roll() < c.heat else { continue }
        let spot = SIMD3<Float>(roll() - 0.5, roll() * 0.5, roll() - 0.5)
        let at: SIMD3<Float> = c.place + c.size * spot
        let big = roll()
        let leap = SIMD3<Float>((roll() - 0.5) * 3, 2 + 6 * roll(), (roll() - 0.5) * 3)
        let life: Float = 0.7 + 4.6 * roll() * roll() + big * big * 2
        let wide: Float = 0.004 + 0.016 * big * big * big
        sparks.append(Spark(place: at, speed: leap, age: 0, life: life, size: wide, phase: roll() * 100))
      }
    }
    var i = 0
    while i < sparks.count {
      sparks[i].age += dt * (1 + 0.7 * input.rain)
      if sparks[i].age >= sparks[i].life {
        sparks.swapAt(i, sparks.count - 1)
        sparks.removeLast()
        continue
      }
      let p = sparks[i].place, wind = Air.shared.wind(x: p.x, y: p.y, z: p.z)
      var lift: Float = -1.1
      for l in found.prefix(6) {
        let d = p - l.place, side = (d.x * d.x + d.z * d.z) / (12 + max(0, d.y) * 1.5)
        lift += min(8, l.power.squareRoot() * 0.62) * exp(-side) * exp(-max(0, d.y) / 22)
      }
      let t = clock * 1.6 + sparks[i].phase
      let sway: Float = sin(p.y * 0.55 + t) + 0.6 * sin(p.z * 1.1 - t * 1.7)
      let bob: Float = 0.7 * sin(p.x * 0.8 + t * 1.3)
      let weave: Float = cos(p.y * 0.5 - t * 0.9) + 0.6 * sin(p.x * 1.2 + t * 1.9)
      let swirl = SIMD3<Float>(sway, bob, weave) * 1.5
      let aim = SIMD3(wind.x, lift, wind.y) + swirl
      sparks[i].speed += (aim - sparks[i].speed) * (1 - exp(-dt * (2.2 + 0.02 / max(0.004, sparks[i].size))))
      sparks[i].place += sparks[i].speed * dt
      let ground = Air.shared.ground(p.x, p.z) + 0.03
      if sparks[i].place.y < ground {
        sparks[i].place.y = ground
        sparks[i].speed *= SIMD3(0.5, -0.1, 0.5)
        sparks[i].age += dt * 1.5
      }
      i += 1
    }
    draw(input)
  }

  private struct Vertex {
    var place = SIMD3<Float>()
    var tint = SIMD4<Float>()
  }

  private static let most = 1500

  private func draw(_ input: FireInput) {
    guard !pages.isEmpty else { return }
    page = (page + 1) % pages.count
    let out = pages[page].buffer.contents().assumingMemoryBound(to: Vertex.self)
    let pose = eye.simdWorldTransform, from = SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z)
    let ahead = -SIMD3(pose.columns.2.x, pose.columns.2.y, pose.columns.2.z)
    let pixel = 2 * tan(Float(eye.camera?.fieldOfView ?? 48) * .pi / 360) / Float(viewport.height)
    var used = 0
    func add(_ p: SIMD3<Float>, _ v: SIMD3<Float>, _ size: Float, _ warm: Float) {
      let gap = p - from, z = simd_dot(gap, ahead)
      guard z > 0.4, used < Self.most else { return }
      let least = pixel * z * 0.62, half = max(size, least), share = min(1, size / least)
      let streak = v * (1.0 / 96)
      let view = simd_normalize(gap)
      var side = simd_cross(streak, view)
      let wide = simd_length(side)
      side = wide > 1e-5 ? side / wide : simd_normalize(simd_cross(view, SIMD3(0, 1, 0)))
      let along = simd_cross(view, side) * half
      let run = streak + (simd_dot(streak, along) < 0 ? -along : along)
      let spread = half / (half + simd_length(streak) * 0.6)
      let glow = 7 * warm * warm * warm * min(1, share * share * 5 + share * 0.35) * max(0.22, spread)
      let far: Float = HazeLaw.drawn ? 0 : min(1, max(0, (z - hazeStart) / (hazeEnd - hazeStart)))
      let c = SIMD3<Float>(1, 0.16 + 0.42 * warm * warm, 0.01 + 0.15 * warm * warm * warm) * (glow * (1 - far))
      let edge: SIMD3<Float> = side * half, tint = SIMD4<Float>(c, 2)
      for k in 0..<4 {
        let across: SIMD3<Float> = k & 1 == 0 ? -edge : edge
        let forth: SIMD3<Float> = k < 2 ? -run : run
        out[used * 4 + k] = Vertex(place: p + across + forth, tint: tint)
      }
      used += 1
    }
    for e in input.embers { add(e.place, e.speed, 0.018, min(1, max(0, e.heat))) }
    for s in sparks {
      let t = s.age / s.life
      add(s.place, s.speed, s.size, (1 - t * t) * (0.86 + 0.14 * sin(s.phase + clock * 19)))
    }
    if pages[page].used > used { for i in used * 4..<pages[page].used * 4 { out[i] = Vertex() } }
    pages[page].used = used
    cloud.geometry = pages[page].geometry
    cloud.isHidden = used == 0
  }

  private func makeSparks() {
    guard let device else { return }
    var indices = [UInt16]()
    for i in 0..<Self.most { for k in [0, 1, 2, 2, 1, 3] { indices.append(UInt16(i * 4 + k)) } }
    let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.isDoubleSided = true
    material.writesToDepthBuffer = false
    material.blendMode = .add
    material.shaderModifiers = [
      .geometry: "#pragma varyings\nfloat3 emberTint;\n#pragma body\nout.emberTint = _geometry.color.rgb;",
      .fragment: "#pragma transparent\n#pragma body\n_output.color = float4(in.emberTint, 0.0);",
    ]
    let count = Self.most * 4, stride = MemoryLayout<Vertex>.stride
    for _ in 0..<4 {
      guard let buffer = device.makeBuffer(length: count * stride, options: .storageModeShared) else { return }
      memset(buffer.contents(), 0, buffer.length)
      let geometry = SCNGeometry(
        sources: [
          SCNGeometrySource(buffer: buffer, vertexFormat: .float3, semantic: .vertex, vertexCount: count, dataOffset: 0, dataStride: stride),
          SCNGeometrySource(buffer: buffer, vertexFormat: .float4, semantic: .color, vertexCount: count, dataOffset: 16, dataStride: stride),
        ], elements: [element])
      geometry.materials = [material]
      pages.append((geometry, buffer, 0))
    }
    cloud.boundingBox = (SCNVector3(-400, -60, -400), SCNVector3(400, 300, 400))
    cloud.castsShadow = false
    cloud.renderingOrder = 110
    cloud.isHidden = true
    group.addChildNode(cloud)
  }

  private func prepare() {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let commands = queue.makeCommandBuffer() else { return }
    let text = (Self.override?.kernels ?? fireKernels).replacingOccurrences(of: "//AIR", with: Air.metal).replacingOccurrences(of: "//OPTICS", with: FireOptics.metal)
    let library: MTLLibrary
    do { library = try device.makeLibrary(source: text, options: nil) } catch {
      print("fire kernels", error)
      return
    }
    for name in library.functionNames {
      if let f = library.makeFunction(name: name), let p = try? device.makeComputePipelineState(function: f) { pipes[name] = p }
    }
    guard pipes.count == library.functionNames.count, let noise = FireVolume(device, SIMD3(128, 128, 128), .rgba8Unorm),
      let air = FireVolume(device, Self.airy, .rgba16Float), let e = commands.makeComputeCommandEncoder()
    else {
      pipes = [:]
      return
    }
    shelf = (0..<2).compactMap { _ in
      guard let gas = FireVolume(device, FireHearth.grid, .rgba16Float), let lit = FireVolume(device, FireHearth.coarse, .rgba16Float) else { return nil }
      return (gas, lit, -1, -1)
    }
    e.setComputePipelineState(pipes["fireClear"]!)
    for v in shelf.flatMap({ [$0.gas, $0.lit] }) + [air] {
      e.setTexture(v.texture, index: 0)
      e.dispatchThreads(MTLSize(width: v.texture.width, height: v.texture.height, depth: v.texture.depth), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))
    }
    e.setComputePipelineState(pipes["fireBake"]!)
    e.setTexture(noise.texture, index: 0)
    e.dispatchThreads(MTLSize(width: 128, height: 128, depth: 128), threadsPerThreadgroup: MTLSize(width: 4, height: 4, depth: 4))
    e.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 64, height: 1, mipmapped: false)
    d.usage = .shaderRead
    d.storageMode = .shared
    guard let line = device.makeTexture(descriptor: d) else { return }
    let colors = (0..<64).map { i -> SIMD4<Float16> in
      let c = FireOptics.black(900 + 1080 * Float(i) / 63)
      return SIMD4(Float16(c.x), Float16(c.y), Float16(c.z), 1)
    }
    line.replace(region: MTLRegionMake2D(0, 0, 64, 1), mipmapLevel: 0, withBytes: colors, bytesPerRow: 64 * 8)
    hue = SCNMaterialProperty(contents: line)
    self.noise = noise
    self.air = air
    self.device = device
    own = queue
  }
}
