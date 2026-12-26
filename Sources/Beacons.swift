import SceneKit
import AppKit

private let beaconVertex = """
#pragma arguments
float beaconTime;
float4 beaconAir;
float3 beaconTravel;

#pragma declaration
\(Air.metal)

#pragma varyings
float4 beaconUV;
float beaconLean;

#pragma body
float2 corner = _geometry.texcoords[0];
float seed = _geometry.texcoords[1].x;
float fuel = _geometry.texcoords[1].y;
float size = fuel < 0.02 ? 0.0 : clamp(pow(fuel, 0.45), 0.5, 1.25);
float3 base = _geometry.position.xyz;
float3 right = normalize(scn_frame.inverseViewTransform[0].xyz);
float3 up = normalize(scn_frame.inverseViewTransform[1].xyz);
float3 rise = normalize(mix(float3(0.0, 1.0, 0.0), up, 0.35));
_geometry.position.xyz = base + right * corner.x * size + rise * ((corner.y * 0.5 + 0.5) * 1.95 - 0.2) * size;
float2 blow = airWind(beaconAir, beaconTravel.xy, base.xz, 5.0);
float3 face = _geometry.normal;
float behind = dot(normalize(blow + 0.0001), face.xz);
blow *= mix(1.0, 0.3, smoothstep(-0.1, 0.7, behind));
out.beaconLean = clamp(dot(float3(blow.x, 0.0, blow.y), right) * 0.085, -0.75, 0.75);
out.beaconUV = float4(corner, seed, fuel);
"""

private let beaconFragment = """
#pragma arguments
float beaconTime;

#pragma declaration
static float beaconHash(float2 p) {
  p = fract(p * float2(0.1031, 0.1130));
  p += dot(p, p.yx + 33.33);
  return fract((p.x + p.y) * p.x * 7.13);
}
static float beaconNoise(float2 p) {
  float2 cell = floor(p);
  float2 f = p - cell;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(beaconHash(cell), beaconHash(cell + float2(1.0, 0.0)), f.x),
    mix(beaconHash(cell + float2(0.0, 1.0)), beaconHash(cell + 1.0), f.x), f.y);
}
static float beaconFire(float2 p, float seed, float time, float wind) {
  float sway = wind * p.y * p.y * 1.1;
  float2 q = float2(p.x - sway, p.y);
  if (abs(q.x) > 0.83) return -1.0;
  float roll = beaconNoise(float2(q.x * 2.1 + seed, q.y * 2.2 - time * 2.3)) - 0.5;
  float curl = beaconNoise(float2(q.x * 5.7 + seed * 1.7, q.y * 4.6 - time * 4.1)) - 0.5;
  q.x += (roll * 0.42 + curl * 0.15) * smoothstep(0.02, 0.55, q.y);
  float fire = 0.0;
  for (int i = 0; i < 5; ++i) {
    float n = float(i), own = seed * 1.37 + n * 5.13;
    float beat = time * (0.9 + 0.23 * n) + own;
    float turn = floor(beat), age = beat - turn;
    if (abs(q.x - (n - 2.0) * 0.165) > 0.52) continue;
    float2 dice = float2(beaconHash(float2(turn + 3.0, own * 3.1 + 11.0)), beaconHash(float2(turn + 41.0, own * 5.3 + 7.0)));
    float root = (n - 2.0) * 0.165 + (dice.x - 0.5) * 0.12;
    float tall = (0.40 + 0.56 * dice.y) * (1.0 - 0.16 * abs(n - 2.0)) * smoothstep(0.0, 0.35, age) * (1.0 - 0.45 * smoothstep(0.6, 1.0, age));
    float h = q.y / max(tall, 0.03);
    float x = q.x - root * (1.0 - 0.45 * h) - 0.07 * sin(h * 3.6 - time * 5.2 + own) * h;
    float neck = 1.0 - 0.55 * smoothstep(0.62, 0.74, h) * (1.0 - smoothstep(0.80, 0.90, h)) * step(0.62, dice.x);
    float wide = 0.140 * pow(saturate(1.0 - h * 0.93), 0.62) * neck * (0.62 + 0.38 * smoothstep(0.0, 0.22, h));
    float one = (1.0 - abs(x) / max(wide, 0.004)) * (1.0 - smoothstep(0.92, 1.06, h));
    fire = max(fire, saturate(one) * smoothstep(0.02, 0.22, age) * (1.0 - smoothstep(0.88, 1.0, age)) * 1.15);
  }
  if (fire <= 0.0 && p.y > 0.23) return -1.0;
  float bed = 0.10 + 0.13 * beaconNoise(float2(p.x * 9.0 + seed, time * 2.7));
  float coals = (1.0 - smoothstep(bed * 0.45, bed, p.y)) * (1.0 - smoothstep(0.26, 0.42, abs(p.x) + 0.09 * curl));
  fire = max(fire, coals * 0.8);
  if (fire <= 0.0) return -1.0;
  float strand = beaconNoise(float2(q.x * 17.0 + roll * 3.0 + seed, q.y * 2.6 - time * 4.6));
  float rough = beaconNoise(float2(q.x * 9.0 + seed * 2.0, q.y * 6.5 - time * 6.3));
  float eaten = strand * 0.62 + rough * 0.38;
  return fire * (1.12 - 0.35 * smoothstep(0.15, 0.95, p.y)) - eaten * eaten * (0.55 + 0.65 * smoothstep(0.05, 0.7, p.y));
}
static float beaconSparks(float2 p, float seed, float time, float wind) {
  float light = 0.0;
  for (int i = 0; i < 3; ++i) {
    float n = float(i), beat = time * (0.42 + 0.11 * n) + seed * 0.7 + n * 0.37;
    float turn = floor(beat), age = beat - turn;
    float a = beaconHash(float2(turn + 17.0, seed + n * 13.0)), b = beaconHash(float2(turn + 5.0, seed * 2.0 + n * 29.0));
    if (a > 0.45) continue;
    if (abs(p.y - 0.12 - age * (0.65 + 0.35 * b)) > 0.01) continue;
    float y = 0.12 + age * (0.65 + 0.35 * b);
    float x = (b - 0.5) * 0.5 + wind * y * y * 1.3 + 0.05 * sin(age * 11.0 + b * 40.0);
    float2 d = (p - float2(x, y)) * float2(1.0, 1.95);
    light += (1.0 - smoothstep(0.006, 0.014, length(d))) * (1.0 - smoothstep(0.55, 0.95, age));
  }
  return light;
}

#pragma transparent
#pragma body
float2 q = in.beaconUV.xy;
float seed = in.beaconUV.z;
float time = beaconTime * (0.80 + 0.40 * fract(seed * 0.1371));
float low = saturate(1.0 - in.beaconUV.w / 0.75);
{
  float2 p = float2(q.x, q.y * 0.5 + 0.5 - 0.075);
  float edge = (1.0 - smoothstep(0.82, 1.0, abs(q.x))) * smoothstep(-0.02, 0.02, p.y) * (1.0 - smoothstep(0.84, 0.92, p.y));
  if (edge <= 0.0) discard_fragment();
  float heat = edge <= 0.0 ? -1.0 : beaconFire(p, seed, time, in.beaconLean) * (1.0 - 0.35 * low);
  float cover = smoothstep(0.0, 0.24, heat) * edge;
  heat -= 0.30 * smoothstep(0.12, 0.85, p.y) + 0.10 * smoothstep(0.10, 0.0, p.y);
  float3 tone = mix(float3(0.75, 0.085, 0.005), float3(2.2, 0.55, 0.045), smoothstep(-0.15, 0.20, heat));
  tone = mix(tone, float3(4.6, 2.0, 0.25), smoothstep(0.16, 0.42, heat));
  tone = mix(tone, float3(12.0, 9.6, 2.9), smoothstep(0.36, 0.66, heat));
  tone = mix(tone, float3(30.0, 25.0, 11.0), smoothstep(0.62, 0.86, heat));
  float spark = beaconSparks(p, seed, time, in.beaconLean) * edge * (1.0 - cover);
  _output.color = float4(tone * cover + float3(5.0, 1.9, 0.35) * spark, max(cover * 0.7, spark * 0.5));
}
"""

enum Firelight {
    static var lamps = [SIMD4<Float>]()
    static var fires = [SIMD4<Float>]()
    static var blazes = [SIMD4<Float>]()

    static func nearest(_ focus: SIMD3<Float>, into best: inout [SIMD4<Float>]) {
        var scores = SIMD8<Float>.zero
        var next: Float = 0
        for i in 0..<8 { best[i] = .zero }
        func offer(_ lamp: SIMD4<Float>) {
            let score = lamp.w / (12 + simd_length_squared(SIMD3(lamp.x, lamp.y, lamp.z) - focus))
            guard score > 0 else { return }
            var low = 0
            for i in 1..<8 where scores[i] < scores[low] { low = i }
            if score > scores[low] {
                next = max(next, scores[low])
                scores[low] = score
                best[low] = lamp
            } else {
                next = max(next, score)
            }
        }
        for lamp in lamps { offer(lamp) }
        for fire in fires { offer(fire) }
        for blaze in blazes { offer(blaze) }
        for i in 0..<8 where scores[i] > 0 { best[i].w *= 1 - next / scores[i] }
    }

    static func warmth(_ p: SIMD3<Float>) -> Float {
        var total: Float = 0
        for lamp in lamps { total += lamp.w / (3 + simd_length_squared(SIMD3(lamp.x, lamp.y, lamp.z) - p)) }
        for fire in fires where fire.w > 0 { total += fire.w / (3 + simd_length_squared(SIMD3(fire.x, fire.y, fire.z) - p)) }
        for blaze in blazes where blaze.w > 0 { total += blaze.w / (3 + simd_length_squared(SIMD3(blaze.x, blaze.y, blaze.z) - p)) }
        return total
    }

    static func smoke(_ albedo: SIMD3<Float>, _ p: SIMD3<Float>) -> (cool: SIMD3<Float>, warm: SIMD3<Float>) {
        (albedo * SIMD3(0.62, 0.76, 1), albedo * SIMD3(1, 0.41, 0.13) * min(9, warmth(p)))
    }

    static func under(_ rise: Float) -> Float { max(0.12, 0.6 - 0.75 * rise) }
}

final class Beacons {
    private let fire = SCNMaterial()
    private let flames = SCNNode()
    private var hearts = [SCNNode]()
    private var sources = [SCNGeometrySource]()
    private var element: SCNGeometryElement?
    private var night: UInt64?
    private let root = SCNNode()

    init(_ scene: SCNScene) {
        scene.rootNode.addChildNode(root)
        let metal = SCNMaterial()
        metal.diffuse.contents = NSColor(white:0.15,alpha:1)
        metal.specular.contents = NSColor(white:0.43,alpha:1)
        let supports = SCNNode()
        var bases = [SCNVector3](), faces = [SCNVector3](), corners = [CGPoint](), indices = [UInt16]()
        func card(_ base: SCNVector3, _ face: SCNVector3) {
            let start = UInt16(bases.count)
            for corner in [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1), CGPoint(x: 1, y: 1), CGPoint(x: -1, y: 1)] {
                bases.append(base)
                faces.append(face)
                corners.append(corner)
            }
            indices += [start, start + 1, start + 2, start, start + 2, start + 3]
        }
        func place(_ x:Double,_ y:Double,_ z:Double) {
            let base = SCNVector3(x,y,z)
            let bowl = SCNCone(topRadius:0.46,bottomRadius:0.22,height:0.45)
            bowl.radialSegmentCount = 10
            bowl.materials = [metal]
            let holder = SCNNode(geometry:bowl)
            holder.position = SCNVector3(x,y-0.22,z)
            supports.addChildNode(holder)
            let arm = SCNBox(width:0.16,height:0.17,length:1.6,chamferRadius:0)
            arm.materials = [metal]
            let support = SCNNode(geometry:arm)
            support.position = SCNVector3(x,y-0.48,z-0.66)
            supports.addChildNode(support)
            kindle(base, SCNVector3(0, 0, 1))
        }
        func kindle(_ base: SCNVector3, _ face: SCNVector3) {
            card(base, face)
            let at = SCNVector3(base.x, base.y + 0.55, base.z)
            Firelight.lamps.append(SIMD4(Float(at.x), Float(at.y), Float(at.z), 6))
            let heart = SCNNode()
            heart.name = "beacon-heart"
            heart.position = at
            heart.look(at: SCNVector3(at.x + face.x * 0.8, at.y - 5, at.z + face.z * 0.8))
            root.addChildNode(heart)
            hearts.append(heart)
        }
        func stand(_ x: Double, _ z: Double, _ out: SIMD2<Double>) {
            let ground = Double(groundHeight(Float(x), Float(z)))
            let top = ground + 1.75
            let bowl = SCNCone(topRadius: 0.46, bottomRadius: 0.22, height: 0.4)
            bowl.radialSegmentCount = 10
            bowl.materials = [metal]
            let holder = SCNNode(geometry: bowl)
            holder.position = SCNVector3(x, top - 0.2, z)
            supports.addChildNode(holder)
            for i in 0..<3 {
                let angle = Double(i) * 2 * .pi / 3 + 0.4
                let leg = SCNCylinder(radius: 0.045, height: 2.25)
                leg.radialSegmentCount = 6
                leg.materials = [metal]
                let node = SCNNode(geometry: leg)
                node.position = SCNVector3(x + cos(angle) * 0.38, ground + 0.72, z + sin(angle) * 0.38)
                node.eulerAngles = SCNVector3(-sin(angle) * 0.26, 0, cos(angle) * 0.26)
                supports.addChildNode(node)
            }
            kindle(SCNVector3(x, top, z), SCNVector3(out.x, 0, out.y))
        }
        Firelight.lamps.removeAll(keepingCapacity: true)
        for gate in [-30.0,0,30] {
            for dx in [-3.89,3.89] {place(gate+dx,5.1,2.96)}
            for dx in [-9.8,9.8] {place(gate+dx,7.52,2.45)}
        }
        for gate in Site.gates where gate.kind != .ramp && !(gate.ring == .outer && gate.side == .south) {
            let wall = Site.walls.filter { $0.ring == gate.ring }.min {
                Site.distance(gate.at, $0.from, $0.to) < Site.distance(gate.at, $1.from, $1.to)
            }!
            let run = simd_normalize(SIMD2(wall.to.x - wall.from.x, wall.to.z - wall.from.z))
            var out = SIMD2(-run.y, run.x)
            if simd_dot(out, SIMD2(gate.at.x, gate.at.z + (gate.ring == .outer ? 48 : 71))) < 0 { out = -out }
            let away = wall.thickness / 2 + 1.6
            for side in [-1.0, 1.0] {
                let reach = side * (gate.width / 2 + 0.9)
                stand(gate.at.x + out.x * away + run.x * reach, gate.at.z + out.y * away + run.y * reach, out)
            }
        }
        root.addChildNode(supports.flattenedClone())
        fire.lightingModel = .constant
        fire.isDoubleSided = true
        fire.writesToDepthBuffer = false
        fire.blendMode = .alpha
        fire.shaderModifiers = [.geometry: beaconVertex, .fragment: beaconFragment]
        sources = [SCNGeometrySource(vertices: bases), SCNGeometrySource(normals: faces), SCNGeometrySource(textureCoordinates: corners)]
        element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        flames.name = "beacon-fire"
        flames.boundingBox = (SCNVector3(-60, -2, -110), SCNVector3(60, 40, 10))
        flames.castsShadow = false
        flames.renderingOrder = 90
        root.addChildNode(flames)
        update(0)
    }
    private func stoke() {
        guard night != Flames.night, let element else { return }
        night = Flames.night
        let front = min(12, hearts.count)
        let row = (0..<front).sorted { hearts[$0].position.x < hearts[$1].position.x }
        var fuel = [Double](repeating: 1, count: hearts.count)
        for (i, share) in zip(row, Flames.fuel(front)) { fuel[i] = max(0.25, share) }
        for (i, share) in zip(front..<hearts.count, Flames.fuel(hearts.count - front, row: 1)) { fuel[i] = max(0.25, share) }
        var kinds = [CGPoint]()
        for (i, heart) in hearts.enumerated() {
            let seed = Double(i) * 9.3 + Double(Flames.night % 97)
            kinds += [CGPoint](repeating: CGPoint(x: seed, y: fuel[i]), count: 4)
            Firelight.lamps[i].w = Float(6 * fuel[i])
            Flames.burn(heart, candela: LightScale.torchCandela / 2 * fuel[i], width: 0.4, clear: 0.8,
                        kelvin: fuel[i] < 0.5 ? 1700 : LightScale.flameKelvin, pace: 0.75 + 0.5 * (seed * 0.1371).truncatingRemainder(dividingBy: 1))
        }
        let geometry = SCNGeometry(sources: sources + [SCNGeometrySource(textureCoordinates: kinds)], elements: [element])
        geometry.materials = [fire]
        flames.geometry = geometry
    }
    func update(_ time: Double) {
        stoke()
        fire.setValue(NSNumber(value: Float(time.truncatingRemainder(dividingBy: 900))), forKey: "beaconTime")
        let air = Air.shared.state
        fire.setValue(NSValue(scnVector4: SCNVector4(air.packed)), forKey: "beaconAir")
        fire.setValue(NSValue(scnVector3: SCNVector3(air.travel.x, air.travel.y, 0)), forKey: "beaconTravel")
    }
}
