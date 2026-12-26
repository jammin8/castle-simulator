import SceneKit
import simd

private let stormShared = """
#pragma arguments
float4x4 stormNow;
float3 stormGrid;
float4x4 stormLee;
float4x4 stormLampsA;
float4x4 stormLampsB;
float4x4 stormGates;
float3 stormLand;

#pragma declaration
\(Air.metal)
static int stormGate(float2 p, float4x4 gates) {
  float3 gap = abs(p.x - float3(gates[0].x, gates[1].x, gates[2].x));
  return gap.x < gap.y ? (gap.x < gap.z ? 0 : 2) : (gap.y < gap.z ? 1 : 2);
}
static float2 stormOut(int k, float4x4 gates) {
  return float2(sin(gates[3][k]), cos(gates[3][k]));
}
static float stormFront(float2 p, float4x4 gates) {
  int k = stormGate(p, gates);
  return dot(p - gates[k].xz, stormOut(k, gates));
}
static float3 stormGlow(float3 p, float3 view, float4x4 a, float4x4 b, float flash, float shine, float4x4 gates) {
  float outer = smoothstep(0.4, 1.8, stormFront(p.xz, gates));
  float warm = 0.0;
  for (int i = 0; i < 8; ++i) {
    float4 lamp = i < 4 ? a[i] : b[i - 4];
    float3 gap = lamp.xyz - p;
    float far = dot(gap, gap);
    float ahead = saturate(dot(view, gap / sqrt(far + 0.01)));
    float lobe = ahead * ahead * ahead;
    float front = lamp.w < 0.0 ? outer : 1.0;
    warm += front * abs(lamp.w) / (1.5 + far) * (0.28 + 2.4 * lobe * lobe);
  }
  float moon = saturate(dot(view, float3(\(LightScale.moonDirection.x), \(LightScale.moonDirection.y), \(LightScale.moonDirection.z))));
  return float3(1.0, 0.43, 0.13) * warm + float3(0.50, 0.60, 0.78) * ((0.015 + 0.55 * moon * moon * moon) * shine + 0.9 * flash);
}
static float stormGust(float2 p, float4 air, float2 travel) {
  float2 r = airRipple(p - travel, air.w);
  float sheet = airRipple((p - travel) * 2.7 + 40.0, air.w * 1.3).x;
  return saturate(0.48 + (0.25 + 0.35 * air.z) * r.x + 0.28 * sheet);
}
static float stormShelter(float3 p, float ground, float3 grid, float4x4 lee) {
  float2 q = clamp((p.xz - grid.xy) / grid.z, 0.0, 2.999);
  int2 c = int2(q);
  float2 f = q - float2(c);
  float open = mix(mix(lee[c.x][c.y], lee[c.x + 1][c.y], f.x), mix(lee[c.x][c.y + 1], lee[c.x + 1][c.y + 1], f.x), f.y);
  return mix(open, 1.0, smoothstep(3.0, 9.0, p.y - ground));
}
"""

private let stormLocals = """
#pragma body
float4 stormAir = stormNow[0];
float3 stormTravel = float3(stormNow[1].xy, 0.0);
float stormPhase = stormNow[1].z, stormFlash = stormNow[1].w;
float stormDensity = stormNow[2].x, stormHigh = stormNow[2].y, stormGround = stormNow[2].z, stormShine = stormNow[2].w;
"""

private let rainVertex = stormShared + """

#pragma varyings
float4 stormTone;
float2 stormUV;

\(stormLocals)
float3 seed = _geometry.position.xyz;
float2 corner = _geometry.texcoords[0];
float layer = _geometry.texcoords[1].x;
float rank = _geometry.texcoords[1].y;
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 ahead = -normalize(scn_frame.inverseViewTransform[2].xyz);
float variety = fract(seed.x * 71.3 + seed.z * 39.7);
float3 drop;
float3 velocity;
float natural;
float fade;
if (layer < 1.5) {
  bool near = layer < 0.5;
  float size = near ? 16.0 : 50.0;
  float laps = near ? 33.0 : 11.0;
  laps -= floor(variety * 0.28 * laps);
  float3 middle = eye + ahead * size * 0.42;
  float3 moved = float3(stormTravel.x, -laps * stormPhase * size, stormTravel.y);
  float3 cell = fract(seed + (moved - middle) / size) - 0.5;
  drop = middle + cell * size;
  float lee = stormShelter(drop, stormGround, stormGrid, stormLee);
  float2 blow = airWind(stormAir, stormTravel.xy, drop.xz, max(1.0, drop.y - stormGround)) * lee;
  velocity = float3(blow.x, -laps * size / 60.0, blow.y);
  float3 edge = abs(cell) * 2.0;
  float gust = stormGust(drop.xz, stormAir, stormTravel.xy) * mix(0.45, 1.0, lee);
  fade = (1.0 - smoothstep(0.7, 1.0, max(edge.x, max(edge.y, edge.z)))) * smoothstep(0.8, 2.6, distance(eye, drop))
    * saturate((stormDensity * (0.22 + 0.9 * gust) * (1.0 - 0.9 * stormHigh) - rank) * 9.0);
  natural = 0.0030 + 0.0022 * variety;
} else {
  int bay = min(2, int(seed.x * 3.0));
  float4 gate = stormGates[bay];
  float2 way = stormOut(bay, stormGates);
  float along = fract(seed.x * 3.0) * 2.0 - 1.0;
  bool lintel = seed.z < 0.55;
  float3 lip = lintel ? float3(gate.x + along * gate.w, 5.96, 2.02) : float3(gate.x + sign(along) * (gate.w + 5.8 + 5.6 * abs(along)), 6.44, 2.12);
  lip.x = round(lip.x * 5.0) / 5.0 + 0.06 * sin(lip.x * 91.0);
  float tall = lip.y;
  float2 foot = gate.xz + float2(way.y, -way.x) * (lip.x - gate.x) + way * lip.z;
  lip = float3(foot.x, gate.y + tall, foot.y);
  float beat = fract(seed.y + stormPhase * (44.0 + floor(variety * 30.0)));
  float fall = beat * 60.0 / (44.0 + floor(variety * 30.0));
  float drops = 4.905 * fall * fall;
  drop = lip - float3(-0.05 * fall, drops, 0.0);
  velocity = float3(0.1, -max(0.8, 9.81 * fall), 0.0);
  fade = drops < tall ? 1.5 * (1.0 - smoothstep(16.0, 30.0, distance(eye, drop))) : 0.0;
  natural = 0.006;
}
float3 toEye = eye - drop;
float range = length(toEye);
float depth = dot(drop - eye, ahead);
float pixel = 2.0 / scn_frame.projectionTransform[1][1] * scn_frame.inverseResolution.y * max(0.1, depth);
float width = max(natural, pixel * 1.15);
float3 tone = stormGlow(drop, -toEye / max(range, 0.001), stormLampsA, stormLampsB, stormFlash, stormShine, stormGates);
fade *= mix(0.6, 1.0, fract(variety * 29.1)) * max(0.2, saturate(natural / width)) * exp(-range * 0.018);
tone *= fade;
float span = length(velocity) * \(Storm.shutter);
tone *= layer < 1.5 ? smoothstep(3.0, 9.0, span / pixel) : 1.0;
float bright = max(tone.x, tone.z);
if (bright < 0.007 || depth < 0.0) {
  _geometry.position.xyz = eye - ahead;
  out.stormTone = float4(0.0);
  out.stormUV = float2(0.0);
} else {
  float3 heading = normalize(velocity);
  float3 across = cross(heading, toEye / max(range, 0.001));
  across /= max(length(across), 0.05);
  _geometry.position.xyz = drop + across * corner.x * width - heading * (corner.y - 0.5) * span;
  out.stormTone = float4(tone, min(0.12, 0.12 * fade));
  out.stormUV = corner;
}
"""

private let rainFragment = """
#pragma transparent
#pragma body
half2 q = half2(in.stormUV);
half rim = 1.0h - q.x * q.x;
half ends = saturate(4.0h * q.y * (1.0h - q.y) * 1.6h);
half cover = rim * ends;
half4 tone = half4(in.stormTone) * cover;
_output.color = float4(tone);
"""

private let splashVertex = stormShared + """

#pragma varyings
float2 stormUV;
float4 stormTone;
float3 stormAge;

\(stormLocals)
float3 seed = _geometry.position.xyz;
float2 corner = _geometry.texcoords[0];
float kind = _geometry.texcoords[1].x;
float rank = _geometry.texcoords[1].y;
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 ahead = -normalize(scn_frame.inverseViewTransform[2].xyz);
float below = stormFront(eye.xz, stormGates) < 0.0 ? stormLand.y : stormLand.x;
float reach = min(60.0, max(0.0, eye.y - below) / max(0.12, -ahead.y));
float beat = seed.y + stormPhase * (120.0 + floor(seed.x * 50.0));
float age = fract(beat);
float turn = fmod(floor(beat), 97.0);
float2 mixer = float2(seed.x * 113.7 + turn * 0.754878, seed.z * 97.3 + turn * 0.569840);
float2 place = fract(sin(float2(dot(mixer, float2(12.9898, 78.233)), dot(mixer, float2(39.346, 11.135)))) * 4375.85);
float3 spot;
float border = 1.0;
if (fract(seed.z * 57.0) < 0.45) {
  int bay = min(2, int(fract(seed.x * 17.0) * 3.0));
  float4 gate = stormGates[bay];
  float2 way = stormOut(bay, stormGates);
  float2 foot = gate.xz + float2(way.y, -way.x) * (place.x - 0.5) * 21.0 + way * (2.3 + place.y * place.y * 13.0);
  spot = float3(foot.x, gate.y + 0.09, foot.y);
} else {
  float size = 34.0;
  float2 middle = eye.xz + normalize(ahead.xz + 0.0001) * min(reach, 24.0);
  float2 cell = fract(place - middle / size) - 0.5;
  spot = float3(middle.x + cell.x * size, 0.09, middle.y + cell.y * size);
  spot.y += stormFront(spot.xz, stormGates) < 0.0 ? stormLand.y : stormLand.x;
  border = 1.0 - smoothstep(0.7, 1.0, max(abs(cell.x), abs(cell.y)) * 2.0);
}
float3 toSpot = spot - eye;
float range = length(toSpot);
float field = step(abs(spot.x), 47.0) * step(-45.0, spot.z) * step(spot.z, 76.0);
float pool = smoothstep(0.38, 0.72, 0.5 + 0.28 * sin(spot.x * 0.83 + 1.9 * sin(spot.z * 0.41)) + 0.26 * sin(spot.z * 1.13 + spot.x * 0.37));
float pixel = 2.0 / scn_frame.projectionTransform[1][1] * scn_frame.inverseResolution.y * range;
float radius = 0.05 + 0.07 * seed.x;
float fade = field * border * smoothstep(2.0, 5.0, radius / pixel) * (1.0 - age)
  * mix(pool, 0.3 + 0.7 * pool, kind) * saturate((stormDensity * (0.3 + 0.9 * stormGust(spot.xz, stormAir, stormTravel.xy) * stormShelter(spot, stormGround, stormGrid, stormLee)) - rank) * 9.0);
float3 tone = stormGlow(spot + float3(0.0, 0.2, 0.0), toSpot / max(range, 0.01), stormLampsA, stormLampsB, stormFlash, stormShine, stormGates);
tone = tone / (1.0 + max(tone.x, tone.z)) * fade * mix(0.5, 0.8, kind);
if (max(tone.x, tone.z) < 0.008) {
  _geometry.position.xyz = eye - ahead;
  out.stormUV = float2(0.0);
  out.stormTone = float4(0.0);
  out.stormAge = float3(0.0);
} else {
  if (kind < 0.5) {
    corner *= min(1.0, mix(0.12, 0.8, sqrt(age)) + 0.15);
    _geometry.position.xyz = spot + float3(corner.x, 0.0, corner.y) * radius;
  } else {
    float crest = min(2.0, 7.4 * age * (1.0 - age) + 0.2);
    corner = float2(corner.x * min(1.0, 0.85 * age + 0.2), (corner.y + 1.0) * 0.5 * crest - 1.0);
    float3 right = normalize(scn_frame.inverseViewTransform[0].xyz);
    _geometry.position.xyz = spot + right * corner.x * radius * 0.75 + float3(0.0, (corner.y + 1.0) * radius * 0.65, 0.0);
  }
  out.stormUV = corner;
  out.stormTone = float4(tone, 0.25 * fade);
  out.stormAge = float3(age, kind, fract(place.x * 7.0 + place.y * 3.0));
}
"""

private let splashFragment = """
#pragma transparent
#pragma body
half2 q = half2(in.stormUV);
half age = half(in.stormAge.x);
half shape;
if (in.stormAge.y < 0.5) {
  shape = 1.0h - smoothstep(0.0h, 0.11h, abs(length(q) - mix(0.12h, 0.8h, sqrt(age))));
  shape *= 0.45h + 0.35h * sin(q.x * 7.0h + half(in.stormAge.z) * 40.0h);
} else {
  half rise = 4.0h * age * (1.0h - age);
  shape = 0.0h;
  for (int i = 0; i < 5; ++i) {
    half2 r = half2(fract(in.stormAge.z * float2(17.31 + 9.17 * float(i), 31.7 + 5.33 * float(i)) + float(i) * 0.37));
    half2 bead = half2((r.x * 1.8h - 0.9h) * age, (0.35h + 1.5h * r.y) * rise - 1.0h);
    shape += (0.4h + 0.6h * r.x) * (1.0h - smoothstep(0.02h, 0.07h + 0.05h * r.y, length((q - bead) * half2(1.0h, 0.7h))));
  }
}
_output.color = float4(half4(in.stormTone) * saturate(shape));
"""

private let veilVertex = stormShared + """

#pragma varyings
float4 stormTone;
float4 stormUV;

\(stormLocals)
float3 seed = _geometry.position.xyz;
float2 corner = _geometry.texcoords[0];
float3 eye = scn_frame.inverseViewTransform[3].xyz;
float3 ahead = -normalize(scn_frame.inverseViewTransform[2].xyz);
float3 right = normalize(scn_frame.inverseViewTransform[0].xyz);
float laps = 5.0 + floor(seed.x * 4.0);
float beat = seed.y + stormPhase * laps;
float age = fract(beat);
float turn = fmod(floor(beat), laps) + seed.z * 31.0;
float lift = min(110.0, max(38.0, eye.y - stormGround) / max(0.35, -ahead.y));
float2 middle = eye.xz + normalize(ahead.xz + 0.0001) * max(lift, 45.0);
float2 roam = float2(fract(sin(turn * 12.9898) * 437.585), fract(sin(turn * 78.233) * 437.585)) + stormTravel.xy / 120.0;
roam = fract(roam - middle / 120.0) - 0.5;
float3 spot = float3(middle.x + roam.x * 120.0, stormGround - 1.0, middle.y + roam.y * 120.0);
float range = distance(eye.xz, spot.xz);
float cover = 0.17 * sin(age * 3.14159265) * smoothstep(20.0, 34.0, range) * (1.0 - smoothstep(0.36, 0.5, max(abs(roam.x), abs(roam.y)))) * (1.0 - 0.45 * stormHigh) * stormDensity;
float3 heart = spot + float3(0.0, 4.0, 0.0);
float3 tone = stormGlow(heart, normalize(heart - eye), stormLampsA, stormLampsB, stormFlash, stormShine, stormGates) * 0.7 + float3(0.0030, 0.0036, 0.0044) * stormShine;
float tall = 11.0 + 6.0 * seed.x;
_geometry.position.xyz = spot + right * corner.x * (6.0 + 4.0 * seed.z) + float3(stormAir.x * corner.y * tall * 0.05, (corner.y * 0.5 + 0.5) * tall, stormAir.y * corner.y * tall * 0.05);
out.stormUV = float4(corner, spot.x + corner.x * 8.0, (corner.y * 0.5 + 0.5) * tall);
if (cover * max(tone.x, tone.z) < 0.0025) {
  _geometry.position.xyz = eye - ahead;
}
out.stormTone = float4(tone * cover, cover * 0.8);
"""

private let veilFragment = """
#pragma arguments
float4x4 stormNow;

#pragma declaration
static half stormHash(float2 p) {
  p = fract(p * float2(0.1031, 0.1130));
  p += dot(p, p.yx + 33.33);
  return half(fract((p.x + p.y) * p.x * 7.13));
}
static half stormGrain(float2 p) {
  float2 cell = floor(p);
  half2 f = half2(p - cell);
  f = f * f * (3.0h - 2.0h * f);
  return mix(mix(stormHash(cell), stormHash(cell + float2(1.0, 0.0)), f.x),
    mix(stormHash(cell + float2(0.0, 1.0)), stormHash(cell + 1.0), f.x), f.y);
}

#pragma transparent
#pragma body
float4 q = in.stormUV;
half2 e = 1.0h - half2(q.xy * q.xy);
float fall = stormNow[1].z * 60.0;
half broad = stormGrain(float2(q.z * 0.35 + q.w * 0.10, q.w * 0.16 + fall * 0.9));
half fine = stormGrain(float2(q.z * 2.6 + q.w * 0.75, q.w * 0.42 + fall * 3.4));
half shape = e.x * e.x * e.y * smoothstep(0.15h, 0.95h, broad * 0.75h + fine * 0.45h);
_output.color = float4(half4(in.stormTone) * shape);
"""

final class Storm {
  static let shutter = 0.01

  private let root = SCNNode()
  private let flashLight = SCNLight()
  private let flashNode = LightSeat.node(LightSeat.flash)
  private var wet = [SCNMaterial]()
  private var origin: Double?
  private var aimed: SIMD3<Double>?
  private var falling = [SCNNode]()
  private var raining = true
  private var lastFlash: Float = -1
  private var sheets = [(element: SCNGeometryElement, quads: Int, thins: Bool)]()
  private weak var eye: SCNNode?
  private var shownHigh: Float = -1
  private var shownLamps = [SIMD4<Float>](repeating: SIMD4(repeating: -1), count: 8)
  private var lamps = [SIMD4<Float>](repeating: .zero, count: 8)
  private var grid = SIMD2<Float>(repeating: .infinity)
  private var lee = simd_float4x4(1)
  private static let gates = facades()
  private static let land = SCNVector3(Site.zones[2].height, Site.zones[12].height, 0)
  private var row = 0
  private var level: Float = 0
  private var grounded = SIMD2<Float>(repeating: .infinity)
  private var density = 1.0
  private var lastElapsed = 0.0
  private var shownDensity: Float = -1
  private var high: Float = 0

  var flash = 0.0
  var strike: SIMD3<Double>?
  var moonlight = 1.0
  var rain = 1.0 {
    didSet { rain = min(1, max(0, rain)) }
  }
  var quality = 1.0 {
    didSet { quality = min(1, max(0, quality)) }
  }

  init(scene: SCNScene, eye: SCNNode) {
    root.name = "storm"
    self.eye = eye
    root.castsShadow = false
    scene.rootNode.addChildNode(root)

    var random = StormRandom()
    var drops = [Seed]()
    for (layer, count) in [2600, 5200, 260].enumerated() {
      for i in 0..<count {
        let rank = (Double(i) + 0.5) / Double(count)
        drops.append(Seed(place: random.point(), kind: layer, rank: layer == 2 ? rank * 0.1 : rank))
      }
    }
    drops.sort { $0.rank < $1.rank }
    add(drops, low: 0, Self.material(rainVertex, rainFragment), order: 900, thins: true)

    var splashes = [Seed]()
    for i in 0..<1300 {
      let place = random.point()
      for kind in 0..<2 { splashes.append(Seed(place: place, kind: kind, rank: (Double(i) + 0.5) / 1300)) }
    }
    add(splashes, low: -1, Self.material(splashVertex, splashFragment), order: 890)

    var veils = [Seed]()
    for i in 0..<7 { veils.append(Seed(place: random.point(), kind: 0, rank: Double(i) / 7)) }
    add(veils, low: -1, Self.material(veilVertex, veilFragment), order: 885)

    flashLight.type = .directional
    flashLight.color = LightScale.color(LightScale.lightningKelvin)
    flashLight.castsShadow = false
    flashNode.light = flashLight
    root.addChildNode(flashNode)
    aimStrike(SIMD3(300, 0, -400))
    apply(phase: 0)
  }

  func update(time: Double) {
    let start = origin ?? time
    origin = start
    let elapsed = max(0, time - start)
    let step = min(0.1, max(0, elapsed - lastElapsed))
    lastElapsed = elapsed
    let goal = (0.25 + 0.75 * quality) * rain
    density += (goal - density) * (1 - exp(-step * 2.5))
    if abs(goal - density) < 0.002 { density = goal }
    if let strike, strike != aimed {
      aimed = strike
      aimStrike(strike)
    }
    apply(phase: Float((elapsed / 60).truncatingRemainder(dividingBy: 1)))
  }

  private func apply(phase: Float) {
    let glow = Float(min(1, max(0, flash)))
    if glow != lastFlash {
      lastFlash = glow
      flashLight.intensity = 0.01 + LightScale.distantIntensity(LightScale.lightningIlluminance) * CGFloat(glow)
    }
    let wetAir = density > 0.002
    if wetAir != raining {
      raining = wetAir
      falling.forEach { $0.isHidden = !wetAir }
    }
    guard wetAir else { return }
    let height = Float(eye?.simdWorldPosition.y ?? 0)
    let rise = min(1, max(0, (height - 20) / 45))
    high = (rise * rise * (3 - 2 * rise) * 64).rounded() / 64
    let dense = Float(density)
    if dense != shownDensity || high != shownHigh {
      shownDensity = dense
      shownHigh = high
      for sheet in sheets {
        let thin = sheet.thins ? 1 - 0.9 * Double(high) : 1
        let share = min(1, (density * 1.15 * thin * 32).rounded(.up) / 32)
        let range = NSRange(location: 0, length: Int(Double(sheet.quads) * share) * 2)
        if sheet.element.primitiveRange != range { sheet.element.primitiveRange = range }
      }
    }
    light()
    let air = Air.shared.state
    let now = simd_float4x4(
      air.packed, SIMD4(air.travel.x, air.travel.y, phase, glow), SIMD4(dense, high, level, Float(0.30 + 0.70 * min(1, max(0, moonlight)))), .zero)
    let packed = NSValue(scnMatrix4: SCNMatrix4(now))
    wet.forEach { $0.setValue(packed, forKey: "stormNow") }
  }

  private func light() {
    guard let eye else { return }
    let view = eye.simdWorldTransform
    let from = SIMD3(view.columns.3.x, view.columns.3.y, view.columns.3.z)
    let ahead = -SIMD3(view.columns.2.x, view.columns.2.y, view.columns.2.z)
    let focus = from + ahead * min(40, max(6, from.y / max(0.12, -ahead.y)))
    let place = SIMD2(focus.x, focus.z)
    if simd_distance(place, grounded) > 4 {
      grounded = place
      level = groundHeight(focus.x, focus.z)
    }
    breathe(place)
    Firelight.nearest(focus, into: &lamps)
    var moved = false
    for i in 0..<8 where simd_reduce_max(abs(lamps[i] - shownLamps[i])) > 0.05 { moved = true }
    guard moved else { return }
    for i in 0..<8 { shownLamps[i] = lamps[i] }
    for i in 0..<8 where Self.hangs(lamps[i]) { lamps[i].w = -lamps[i].w }
    let a = NSValue(scnMatrix4: SCNMatrix4(simd_float4x4(lamps[0], lamps[1], lamps[2], lamps[3])))
    let b = NSValue(scnMatrix4: SCNMatrix4(simd_float4x4(lamps[4], lamps[5], lamps[6], lamps[7])))
    for material in wet {
      material.setValue(a, forKey: "stormLampsA")
      material.setValue(b, forKey: "stormLampsB")
    }
  }

  private static func facades() -> simd_float4x4 {
    var out = simd_float4x4(0)
    for (i, gate) in Site.gates.prefix(3).enumerated() {
      let way = Site.course.legs[Site.course.gates[gate.id]].out
      let turn = atan2(way.x, way.z)
      let x = Float(gate.at.x + sin(turn) * 2), z = Float(gate.at.z + cos(turn) * 2)
      out[i] = SIMD4(Float(gate.at.x), Site.gateSills[gate.id].map { Float($0) } ?? groundHeight(x, z), Float(gate.at.z), Float(gate.width / 2 - 0.1))
      out[3][i] = Float(turn)
    }
    return out
  }

  private static func hangs(_ lamp: SIMD4<Float>) -> Bool {
    let k = (0..<3).min { abs(gates[$0].x - lamp.x) < abs(gates[$1].x - lamp.x) } ?? 1
    let turn = gates[3][k]
    let front = (lamp.x - gates[k].x) * sin(turn) + (lamp.z - gates[k].z) * cos(turn)
    return front > 0.5 && front < 9 && abs(lamp.x) < 46
  }

  private func breathe(_ focus: SIMD2<Float>) {
    let air = Air.shared.state
    let spacing: Float = 14
    let corner = ((focus / spacing).rounded(.toNearestOrAwayFromZero) - 1.5) * spacing
    let fresh = corner != grid
    grid = corner
    row = (row + 1) % 16
    for column in 0..<4 where fresh || row == column * 4 {
      for line in 0..<4 {
        let x = corner.x + Float(column) * spacing, z = corner.y + Float(line) * spacing
        let base = Air.shared.ground(x, z)
        let open = simd_length(Air.wind(air, x: x, z: z, above: 1.5))
        lee[column][line] = open > 0.05 ? min(1, simd_length(Air.shared.wind(x: x, y: base + 1.5, z: z)) / open) : 1
      }
    }
    guard fresh || row % 4 == 0 else { return }
    let place = NSValue(scnVector3: SCNVector3(corner.x, corner.y, spacing))
    let shelter = NSValue(scnMatrix4: SCNMatrix4(lee))
    for material in wet {
      material.setValue(place, forKey: "stormGrid")
      material.setValue(shelter, forKey: "stormLee")
    }
  }

  private func aimStrike(_ place: SIMD3<Double>) {
    let away = max(1, hypot(place.x, place.z))
    let aim = SCNVector3(place.x / away, 0.32, place.z / away)
    flashNode.position = SCNVector3(aim.x * 80, 65, aim.z * 80)
    flashNode.look(at: SCNVector3Zero)
  }

  private struct Seed {
    var place: SCNVector3
    var kind: Int
    var rank: Double
  }

  private func add(_ seeds: [Seed], low: CGFloat, _ material: SCNMaterial, order: Int, thins: Bool = false) {
    let shape = [
      CGPoint(x: -1, y: low), CGPoint(x: 1, y: low), CGPoint(x: 1, y: 1), CGPoint(x: -1, y: 1),
    ]
    var places = [SCNVector3](), corners = [CGPoint](), types = [CGPoint](), indices = [UInt32]()
    for (i, seed) in seeds.enumerated() {
      let base = UInt32(i * 4)
      for corner in shape {
        places.append(seed.place)
        corners.append(corner)
        types.append(CGPoint(x: Double(seed.kind), y: seed.rank))
      }
      indices += [base, base + 1, base + 2, base, base + 2, base + 3]
    }
    let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
    let geometry = SCNGeometry(
      sources: [
        SCNGeometrySource(vertices: places), SCNGeometrySource(textureCoordinates: corners),
        SCNGeometrySource(textureCoordinates: types),
      ], elements: [element])
    geometry.materials = [material]
    let node = SCNNode(geometry: geometry)
    node.boundingBox = (SCNVector3(-900, -900, -900), SCNVector3(900, 900, 900))
    node.renderingOrder = order
    node.castsShadow = false
    root.addChildNode(node)
    falling.append(node)
    wet.append(material)
    sheets.append((element, seeds.count, thins))
  }

  private static func material(_ vertex: String, _ fragment: String) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.isDoubleSided = true
    material.writesToDepthBuffer = false
    material.readsFromDepthBuffer = true
    material.blendMode = .alpha
    material.shaderModifiers = [.geometry: vertex, .fragment: fragment]
    material.setValue(NSValue(scnMatrix4: SCNMatrix4()), forKey: "stormNow")
    material.setValue(NSValue(scnVector3: SCNVector3(0, 0, 14)), forKey: "stormGrid")
    material.setValue(NSValue(scnMatrix4: SCNMatrix4(gates)), forKey: "stormGates")
    material.setValue(NSValue(scnVector3: land), forKey: "stormLand")
    material.setValue(NSValue(scnMatrix4: SCNMatrix4()), forKey: "stormLampsA")
    material.setValue(NSValue(scnMatrix4: SCNMatrix4()), forKey: "stormLampsB")
    material.setValue(NSValue(scnMatrix4: SCNMatrix4(simd_float4x4(columns: (SIMD4(repeating: 1), SIMD4(repeating: 1), SIMD4(repeating: 1), SIMD4(repeating: 1))))), forKey: "stormLee")
    return material
  }
}

private struct StormRandom {
  private var state: UInt64 = 0x9e37_79b9_7f4a_7c15
  mutating func next() -> Double {
    state ^= state << 13
    state ^= state >> 7
    state ^= state << 17
    return Double(state >> 11) / 9_007_199_254_740_992
  }
  mutating func point() -> SCNVector3 {
    let x = next(), y = next(), z = next()
    return SCNVector3(x, y, z)
  }
}
