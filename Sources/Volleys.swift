import Cocoa
import Metal
import SceneKit
import simd

private let arrowCapacity = 600
private let arrowWidth: Float = 0.026
private let arrowLength: Float = 0.86
private let arrowFade: Float = 0.6
private let sparkCapacity = 200
private let sparkSlotBase = 640
private let slotTexWidth = 256
private let slotTexHeight = 14
private let clockTexX = 255
private let clockTexY = 13

private struct VolleyDice {
    var state: UInt64 = 0x5645535045525F56
    mutating func unit() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

private struct ArrowVertex {
    var pos: SIMD3<Float>
    var normal: SIMD3<Float>
    var color: SIMD4<Float>
    var uv0: SIMD2<Float>
    var uv1: SIMD2<Float>
}

private struct FxVertex {
    var corner: SIMD3<Float>
    var uv0: SIMD2<Float>
}

private let arrowGeometryShader = """
#pragma arguments
texture2d<float> volleyParams;

#pragma varyings
float4 arrowTone;
float2 arrowMeta;

#pragma body
uint slot = uint(_geometry.texcoords[0].x + 0.5);
float part = _geometry.texcoords[0].y;
uint row = slot >> 6u;
uint col = (slot & 63u) << 2u;
float now = volleyParams.read(uint2(255u, 13u)).x;
float4 pA = volleyParams.read(uint2(col, row));
float4 pB = volleyParams.read(uint2(col + 1u, row));
float4 pC = volleyParams.read(uint2(col + 2u, row));
float age = now - pA.w;
float dur = pB.w;
bool live = dur > 0.0 && age >= 0.0 && age < dur;
float3 lp = _geometry.position.xyz;
float3 ln = _geometry.normal;
float4 colAttr = _geometry.color;
if (live) {
    float k = max(pC.y, 0.001);
    float e = exp(-k * age);
    float E = (1.0 - e) / k;
    float g = pC.x;
    float3 pos = pA.xyz + pB.xyz * E + float3(0.0, -(g / k) * (age - E), 0.0);
    float3 eye = scn_frame.inverseViewTransform[3].xyz;
    float range = length(pos - eye);
    float pixel = 2.0 / abs(scn_frame.projectionTransform[1][1]) * scn_frame.inverseResolution.y * max(range, 0.2);
    if (\(arrowWidth) < pixel) {
        live = false;
    } else {
        float3 vel = pB.xyz * e + float3(0.0, -(g / k) * (1.0 - e), 0.0);
        float speed = max(length(vel), 0.001);
        float3 fwd = vel / speed;
        float3 refUp = abs(fwd.y) < 0.96 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        float3 right0 = normalize(cross(refUp, fwd));
        float3 up0 = cross(fwd, right0);
        float spin = abs(pC.w) * 6.2831853 + pC.z * age;
        float cs = cos(spin);
        float sn = sin(spin);
        float3 right = right0 * cs + up0 * sn;
        float3 up = -right0 * sn + up0 * cs;
        _geometry.position.xyz = pos + right * lp.x + fwd * lp.y + up * lp.z;
        _geometry.normal = normalize(right * ln.x + fwd * ln.y + up * ln.z);
    }
}
if (!live) {
    _geometry.position.xyz = float3(0.0, -100.0, 0.0);
    _geometry.normal = float3(0.0, 1.0, 0.0);
}
float3 rgb = colAttr.rgb;
float metal = colAttr.a;
if (part > 2.5) {
    rgb = pC.w > 0.0 ? float3(0.56, 0.18, 0.11) : float3(0.22, 0.44, 0.46);
    metal = 0.0;
}
out.arrowTone = float4(rgb, metal);
out.arrowMeta = float2(part, _geometry.texcoords[1].y);
"""

private let arrowSurfaceShader = """
#pragma varyings
float4 arrowTone;
float2 arrowMeta;

#pragma body
float3 base = in.arrowTone.rgb;
float metal = in.arrowTone.a;
float part = in.arrowMeta.x;
if (part > 1.5) {
    float barb = 0.86 + 0.14 * sin(in.arrowMeta.y * 54.0);
    base *= barb;
}
float3 viewDir = normalize(-_surface.position);
float rim = pow(1.0 - abs(dot(normalize(_surface.normal), viewDir)), 2.2);
_surface.diffuse = float4(base, 1.0);
_surface.metalness = metal;
_surface.roughness = mix(0.72, 0.42, metal);
_surface.emission = float4(base * (0.10 + 0.16 * rim), 0.0);
"""

private let fxGeometryShader = """
#pragma arguments
texture2d<float> volleyParams;
float volleyShutter;

#pragma varyings
float4 fxShape;
float4 fxInfo;

#pragma body
float3 corner = _geometry.position.xyz;
uint slot = uint(_geometry.texcoords[0].x + 0.5);
uint row = slot >> 6u;
uint col = (slot & 63u) << 2u;
float now = volleyParams.read(uint2(255u, 13u)).x;
float4 pA = volleyParams.read(uint2(col, row));
float4 pB = volleyParams.read(uint2(col + 1u, row));
float4 pC = volleyParams.read(uint2(col + 2u, row));
float age = now - pA.w;
float dur = pB.w;
float kind = corner.z;
bool live = dur > 0.0 && age >= 0.0 && age < dur;
float3 facing = float3(0.0, 1.0, 0.0);
out.fxShape = float4(0.0);
out.fxInfo = float4(0.0);
if (live) {
    float k = max(pC.y, 0.001);
    float e = exp(-k * age);
    float E = (1.0 - e) / k;
    float g = pC.x;
    float3 pos = pA.xyz + pB.xyz * E + float3(0.0, -(g / k) * (age - E), 0.0);
    float3 vel = pB.xyz * e + float3(0.0, -(g / k) * (1.0 - e), 0.0);
    float speed = max(length(vel), 0.001);
    float3 fwd = vel / speed;
    float3 toEye = scn_frame.inverseViewTransform[3].xyz - pos;
    float range = length(toEye);
    float3 sight = toEye / max(range, 0.001);
    float3 across = cross(fwd, sight);
    float slant = length(across);
    across = slant > 0.001 ? across / slant : scn_frame.inverseViewTransform[0].xyz;
    float pixel = 2.0 / abs(scn_frame.projectionTransform[1][1]) * scn_frame.inverseResolution.y * max(range, 0.2);
    float progress = saturate(age / dur);
    float sweep = min(speed * volleyShutter, speed * age);
    float solid = kind < 0.5 ? \(arrowLength) : 0.012;
    float wide = (kind < 0.5 ? \(arrowWidth) : 0.010 * pC.z) / pixel;
    float full = solid + sweep;
    float drawn = max(full, pixel / max(slant, 0.02));
    float halfWide = max(1.0, 0.5 * wide + 0.5);
    float gain = (kind < 0.5 ? pow(min(1.0, wide), \(arrowFade)) : min(1.0, wide)) * full / drawn;
    if (kind < 0.5) { gain *= mix(1.0, 0.3, smoothstep(1.0, 1.6, wide)) * step(0.0, age); }
    float3 middle = pos + fwd * ((kind < 0.5 ? 0.03 : 0.0) - 0.5 * sweep);
    float place = (corner.y - 0.5) * drawn;
    _geometry.position.xyz = middle + fwd * place + across * (corner.x * halfWide * pixel);
    float3 moon = float3(\(LightScale.moonDirection.x), \(LightScale.moonDirection.y), \(LightScale.moonDirection.z));
    float3 square = (sight - fwd * dot(sight, fwd)) + 0.6 * (moon - fwd * dot(moon, fwd));
    facing = normalize(square + float3(0.0, 0.0001, 0.0));
    out.fxShape = float4(corner.x * halfWide, halfWide, 0.5 * drawn - place, 0.5 * drawn + place);
    out.fxInfo = float4(kind, gain, progress, max(min(solid, sweep), 0.5 * pixel / max(slant, 0.02)));
}
if (!live) {
    _geometry.position.xyz = float3(0.0, -100.0, 0.0);
}
_geometry.normal = facing;
"""

private let fxSurfaceShader = """
#pragma varyings
float4 fxShape;
float4 fxInfo;
#pragma body
float3 fxTone = float3(0.44, 0.38, 0.30);
float3 hot = mix(float3(1.45, 1.15, 0.62), float3(1.15, 0.48, 0.12), in.fxInfo.z);
_surface.diffuse = float4(in.fxInfo.x < 0.5 ? fxTone : float3(0.0), 1.0);
_surface.emission = float4(in.fxInfo.x < 0.5 ? fxTone * 1.15 : hot * 2.4, 0.0);
_surface.roughness = 0.75;
_surface.metalness = 0.0;
"""

private let fxFragmentShader = """
#pragma transparent
#pragma body
float cover = saturate(in.fxShape.y - abs(in.fxShape.x)) * in.fxInfo.y;
cover *= saturate(in.fxShape.z / in.fxInfo.w) * saturate(in.fxShape.w / in.fxInfo.w);
if (in.fxInfo.x > 0.5) { cover *= pow(1.0 - in.fxInfo.z, 1.15); }
_output.color = float4(_output.color.rgb * cover, in.fxInfo.x < 0.5 ? cover : cover * 0.28);
"""

final class Volleys {
    static let shutter: Float = 1.0 / 100
    let root = SCNNode()
    private let arrowNode = SCNNode()
    private let fxNode = SCNNode()
    private let paramTexture: MTLTexture?
    private let arrowBuffer: MTLBuffer?
    private let fxBuffer: MTLBuffer?
    private var paramValues = [SIMD4<Float>](repeating: .zero, count: slotTexWidth * slotTexHeight)
    private var dirtyLow = [Int](repeating: 64, count: slotTexHeight)
    private var dirtyHigh = [Int](repeating: -1, count: slotTexHeight)
    private var hasDirtySlots = false
    private var arrowHead = 0
    private var sparkHead = 0
    private var fired = [Double](repeating: -1, count: 64)
    private var lastAim = [SIMD3<Float>](repeating: .zero, count: 64)
    private var hasAim = [Bool](repeating: false, count: 64)
    private var lastStrike = 0.0
    private var lastClock = -1.0
    private var activeArrowsUntil = -1.0
    private var activeSparksUntil = -1.0
    private var fedExternally = false
    private var dice = VolleyDice()

    init(_ parent: SCNNode) {
        parent.addChildNode(root)
        guard let device = MTLCreateSystemDefaultDevice() else {
            paramTexture = nil
            arrowBuffer = nil
            fxBuffer = nil
            return
        }

        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba32Float,
            width: slotTexWidth,
            height: slotTexHeight,
            mipmapped: false
        )
        texDesc.usage = .shaderRead
        texDesc.storageMode = .shared
        let tex = device.makeTexture(descriptor: texDesc)
        paramTexture = tex

        let (aBuf, aGeo) = Self.makeArrowGeometry(device: device, paramTexture: tex)
        arrowBuffer = aBuf
        arrowNode.geometry = aGeo
        arrowNode.castsShadow = false
        arrowNode.isHidden = false
        let bounds = (SCNVector3(-160, -30, -190), SCNVector3(160, 90, 170))
        arrowNode.boundingBox = bounds
        root.addChildNode(arrowNode)

        let (fBuf, fGeo) = Self.makeFxGeometry(device: device, paramTexture: tex)
        fxBuffer = fBuf
        fxNode.geometry = fGeo
        fxNode.castsShadow = false
        fxNode.renderingOrder = 22
        fxNode.isHidden = false
        fxNode.boundingBox = bounds
        root.addChildNode(fxNode)

        clearParams()
    }

    func reset() {
        for i in fired.indices {
            fired[i] = -1
            hasAim[i] = false
        }
        arrowHead = 0
        sparkHead = 0
        lastStrike = 0
        lastClock = -1
        activeArrowsUntil = -1
        activeSparksUntil = -1
        fedExternally = false
        dice = VolleyDice()
        clearParams()
    }

    func launch(from origin: SIMD3<Float>, to target: SIMD3<Float>, count: Int, time: Double) {
        guard count > 0 else { return }
        fedExternally = true
        emitVolley(from: origin, to: target, count: count, time: time, attacker: origin.z >= target.z)
        flush(time: max(lastClock, time))
    }

    func launch(from origin: SCNVector3, to target: SCNVector3, count: Int, time: Double) {
        launch(from: SIMD3<Float>(origin), to: SIMD3<Float>(target), count: count, time: time)
    }

    func update(_ b: Battle, _ t: Double) {
        if t < lastStrike { lastStrike = t }
        let strike = t - lastStrike > 0.42
        if strike { lastStrike = t }

        for u in b.units where u.hp > 0 {
            let uid = u.id
            let validId = uid >= 0 && uid < fired.count
            if let target = u.target, target >= 0, target < b.units.count {
                let v = b.units[target]
                let targetPos = SIMD3<Float>(Float(v.x), 0.25, Float(v.z))
                if validId {
                    lastAim[uid] = targetPos
                    hasAim[uid] = true
                }
                if !fedExternally && u.kind == 1 && u.lastShot >= 0 && validId
                    && u.lastShot > fired[uid] && t - u.lastShot < 0.25
                {
                    fired[uid] = u.lastShot
                    let from = SIMD3<Float>(Float(u.x), 0.92, Float(u.z))
                    emitVolley(from: from, to: targetPos, count: max(3, Int(22 * u.hp)), time: t, attacker: u.attacker)
                } else if strike && abs(u.x - v.x) < 7.3 && abs(u.z - v.z) < 6.3 {
                    let mid = SIMD3<Float>(Float((u.x + v.x) * 0.5), 0.65, Float((u.z + v.z) * 0.5))
                    emitSparks(at: mid, count: 3, time: t)
                }
            } else if !fedExternally && u.kind == 1 && u.lastShot >= 0 && validId
                && u.lastShot > fired[uid] && t - u.lastShot < 0.25 && hasAim[uid]
            {
                fired[uid] = u.lastShot
                let from = SIMD3<Float>(Float(u.x), 0.92, Float(u.z))
                emitVolley(from: from, to: lastAim[uid], count: max(3, Int(22 * u.hp)), time: t, attacker: u.attacker)
            }
        }

        if t <= activeArrowsUntil + 0.05 || t <= activeSparksUntil + 0.05 || hasDirtySlots {
            flush(time: t)
        }
    }

    private func emitVolley(from origin: SIMD3<Float>, to target: SIMD3<Float>, count: Int, time: Double, attacker: Bool) {
        let spread: Float = count > 1 ? 1.0 : 0.08
        let invCount = 1.0 / Float(max(1, count))
        for k in 0..<count {
            let a = origin + SIMD3<Float>(
                dice.span(-2.2, 2.2) * spread,
                dice.span(-0.08, 0.24) * spread,
                dice.span(-1.8, 1.8) * spread
            )
            let b = target + SIMD3<Float>(
                dice.span(-2.5, 2.5) * spread,
                dice.span(-0.04, 0.22) * spread,
                dice.span(-2.0, 2.0) * spread
            )
            let d = b - a
            let horiz = hypotf(d.x, d.z)
            let crossesWall = a.z * b.z < 0 && abs(a.z) > 2.5 && abs(b.z) > 2.5
            let drag = dice.span(0.16, 0.28)
            let dur: Float
            let g: Float
            if crossesWall {
                let apex = dice.span(13.5, 16.8)
                dur = sqrtf(apex / 6.5) * dice.span(0.95, 1.05)
                g = 8.0 * apex / (dur * dur)
            } else {
                dur = max(0.32, sqrtf(max(1.4, horiz * 0.25) / 6.5) * dice.span(0.94, 1.06))
                g = 9.81 * dice.span(0.95, 1.15)
            }
            let eT = expf(-drag * dur)
            let ET = (1.0 - eT) / drag
            let gravDrop = (g / drag) * (dur - ET)
            let v0 = (d + SIMD3<Float>(0, gravDrop, 0)) / ET

            let delay: Double
            if count > 1 {
                delay = Double((dice.unit() + dice.unit()) * 0.14 + Float(k) * invCount * 0.14)
            } else {
                delay = 0
            }
            let start = Float(time + delay)
            let spin = (dice.unit() < 0.5 ? -1.0 as Float : 1.0) * dice.span(16.0, 28.0)
            let phase = (attacker ? 1.0 as Float : -1.0) * dice.span(0.1, 0.99)

            let slot = arrowHead
            arrowHead = (arrowHead + 1) % arrowCapacity
            writeSlot(
                slot,
                SIMD4<Float>(a.x, a.y, a.z, start),
                SIMD4<Float>(v0.x, v0.y, v0.z, dur),
                SIMD4<Float>(g, drag, spin, phase)
            )
            let end = time + delay + Double(dur)
            if end > activeArrowsUntil { activeArrowsUntil = end }
        }
    }

    private func emitSparks(at center: SIMD3<Float>, count: Int, time: Double) {
        for _ in 0..<count {
            let a = center + SIMD3<Float>(dice.span(-1.0, 1.0), dice.span(-0.1, 0.35), dice.span(-1.0, 1.0))
            let v0 = SIMD3<Float>(dice.span(-3.2, 3.2), dice.span(1.8, 4.6), dice.span(-3.2, 3.2))
            let dur = dice.span(0.18, 0.32)
            let start = Float(time + Double(dice.span(0, 0.04)))
            let size = dice.span(0.75, 1.35)
            let slot = sparkSlotBase + sparkHead
            sparkHead = (sparkHead + 1) % sparkCapacity
            writeSlot(
                slot,
                SIMD4<Float>(a.x, a.y, a.z, start),
                SIMD4<Float>(v0.x, v0.y, v0.z, dur),
                SIMD4<Float>(9.81, 1.8, size, dice.span(0.1, 0.99))
            )
            let end = Double(start) + Double(dur)
            if end > activeSparksUntil { activeSparksUntil = end }
        }
    }

    private func writeSlot(_ slot: Int, _ a: SIMD4<Float>, _ b: SIMD4<Float>, _ c: SIMD4<Float>) {
        let base = slot * 4
        paramValues[base] = a
        paramValues[base + 1] = b
        paramValues[base + 2] = c
        let row = slot >> 6
        let col = slot & 63
        if col < dirtyLow[row] { dirtyLow[row] = col }
        if col > dirtyHigh[row] { dirtyHigh[row] = col }
        hasDirtySlots = true
    }

    private func clearParams() {
        paramValues.withUnsafeMutableBufferPointer { $0.update(repeating: .zero) }
        for r in 0..<slotTexHeight {
            dirtyLow[r] = 64
            dirtyHigh[r] = -1
        }
        hasDirtySlots = false
        guard let tex = paramTexture else { return }
        paramValues.withUnsafeBytes { raw in
            tex.replace(
                region: MTLRegionMake2D(0, 0, slotTexWidth, slotTexHeight),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: slotTexWidth * 16
            )
        }
    }

    private func flush(time: Double) {
        guard let tex = paramTexture else { return }
        lastClock = time
        let clockIndex = clockTexY * slotTexWidth + clockTexX
        paramValues[clockIndex] = SIMD4<Float>(Float(time), 0, 0, 0)
        paramValues.withUnsafeBytes { raw in
            let base = raw.baseAddress!
            tex.replace(
                region: MTLRegionMake2D(clockTexX, clockTexY, 1, 1),
                mipmapLevel: 0,
                withBytes: base + clockIndex * 16,
                bytesPerRow: slotTexWidth * 16
            )
            if hasDirtySlots {
                for r in 0..<slotTexHeight {
                    let hi = dirtyHigh[r]
                    if hi >= 0 {
                        let lo = dirtyLow[r]
                        let region = MTLRegionMake2D(lo * 4, r, (hi - lo + 1) * 4, 1)
                        tex.replace(
                            region: region,
                            mipmapLevel: 0,
                            withBytes: base + (r * slotTexWidth + lo * 4) * 16,
                            bytesPerRow: slotTexWidth * 16
                        )
                        dirtyLow[r] = 64
                        dirtyHigh[r] = -1
                    }
                }
                hasDirtySlots = false
            }
        }
    }

    private static func makeArrowGeometry(device: MTLDevice, paramTexture: MTLTexture?) -> (MTLBuffer?, SCNGeometry) {
        var vertices: [ArrowVertex] = []
        var indices: [UInt16] = []
        vertices.reserveCapacity(arrowCapacity * 32)
        indices.reserveCapacity(arrowCapacity * 54)

        let wood = SIMD4<Float>(0.36, 0.25, 0.14, 0.0)
        let woodTip = SIMD4<Float>(0.42, 0.30, 0.17, 0.0)
        let iron = SIMD4<Float>(0.54, 0.58, 0.62, 0.85)
        let henFeather = SIMD4<Float>(0.72, 0.66, 0.54, 0.0)
        let cockFeather = SIMD4<Float>(0.56, 0.18, 0.11, 0.0)
        let bounds = (SCNVector3(-160, -30, -190), SCNVector3(160, 90, 170))

        for slot in 0..<arrowCapacity {
            let sf = Float(slot)
            let shaftBase = UInt16(vertices.count)
            for k in 0..<4 {
                let a = Float(k) * (.pi * 0.5)
                let c = cosf(a), s = sinf(a)
                let n = SIMD3<Float>(c, 0, s)
                vertices.append(ArrowVertex(pos: SIMD3<Float>(c * 0.010, -0.40, s * 0.010), normal: n, color: wood, uv0: SIMD2<Float>(sf, 0), uv1: SIMD2<Float>(Float(k) * 0.25, 0)))
                vertices.append(ArrowVertex(pos: SIMD3<Float>(c * 0.012, 0.32, s * 0.012), normal: n, color: woodTip, uv0: SIMD2<Float>(sf, 0), uv1: SIMD2<Float>(Float(k) * 0.25, 1)))
            }
            for k in 0..<4 {
                let n = (k + 1) % 4
                let a0 = shaftBase + UInt16(k * 2)
                let a1 = shaftBase + UInt16(k * 2 + 1)
                let b0 = shaftBase + UInt16(n * 2)
                let b1 = shaftBase + UInt16(n * 2 + 1)
                indices.append(contentsOf: [a0, a1, b1, a0, b1, b0])
            }

            let tipPos = SIMD3<Float>(0, 0.46, 0)
            for k in 0..<4 {
                let a0 = Float(k) * (.pi * 0.5)
                let a1 = Float((k + 1) % 4) * (.pi * 0.5)
                let p0 = SIMD3<Float>(cosf(a0) * 0.025, 0.30, sinf(a0) * 0.025)
                let p1 = SIMD3<Float>(cosf(a1) * 0.025, 0.30, sinf(a1) * 0.025)
                let fn = simd_normalize(simd_cross(tipPos - p0, p1 - p0))
                let faceBase = UInt16(vertices.count)
                vertices.append(ArrowVertex(pos: p0, normal: fn, color: iron, uv0: SIMD2<Float>(sf, 1), uv1: SIMD2<Float>(0, 0)))
                vertices.append(ArrowVertex(pos: p1, normal: fn, color: iron, uv0: SIMD2<Float>(sf, 1), uv1: SIMD2<Float>(1, 0)))
                vertices.append(ArrowVertex(pos: tipPos, normal: fn, color: iron, uv0: SIMD2<Float>(sf, 1), uv1: SIMD2<Float>(0.5, 1)))
                indices.append(contentsOf: [faceBase, faceBase + 2, faceBase + 1])
            }

            for v in 0..<3 {
                let ang = Float(v) * (2.0 * .pi / 3.0)
                let dir = SIMD3<Float>(cosf(ang), 0, sinf(ang))
                let nrm = SIMD3<Float>(-sinf(ang), 0, cosf(ang))
                let tone = v == 0 ? cockFeather : henFeather
                let vPart: Float = v == 0 ? 3.0 : 2.0
                let vBase = UInt16(vertices.count)
                let p0 = dir * 0.009 + SIMD3<Float>(0, -0.39, 0)
                let p1 = dir * 0.048 + SIMD3<Float>(0, -0.37, 0)
                let p2 = dir * 0.040 + SIMD3<Float>(0, -0.22, 0)
                let p3 = dir * 0.009 + SIMD3<Float>(0, -0.18, 0)
                vertices.append(ArrowVertex(pos: p0, normal: nrm, color: tone, uv0: SIMD2<Float>(sf, vPart), uv1: SIMD2<Float>(0, 0)))
                vertices.append(ArrowVertex(pos: p1, normal: nrm, color: tone, uv0: SIMD2<Float>(sf, vPart), uv1: SIMD2<Float>(1, 0.1)))
                vertices.append(ArrowVertex(pos: p2, normal: nrm, color: tone, uv0: SIMD2<Float>(sf, vPart), uv1: SIMD2<Float>(1, 0.8)))
                vertices.append(ArrowVertex(pos: p3, normal: nrm, color: tone, uv0: SIMD2<Float>(sf, vPart), uv1: SIMD2<Float>(0, 1)))
                indices.append(contentsOf: [vBase, vBase + 1, vBase + 2, vBase, vBase + 2, vBase + 3])
            }
        }

        let stride = MemoryLayout<ArrowVertex>.stride
        let buf = device.makeBuffer(bytes: vertices, length: vertices.count * stride, options: .storageModeShared)
        let sources: [SCNGeometrySource]
        if let buf {
            sources = [
                SCNGeometrySource(buffer: buf, vertexFormat: .float3, semantic: .vertex, vertexCount: vertices.count, dataOffset: MemoryLayout<ArrowVertex>.offset(of: \.pos)!, dataStride: stride),
                SCNGeometrySource(buffer: buf, vertexFormat: .float3, semantic: .normal, vertexCount: vertices.count, dataOffset: MemoryLayout<ArrowVertex>.offset(of: \.normal)!, dataStride: stride),
                SCNGeometrySource(buffer: buf, vertexFormat: .float4, semantic: .color, vertexCount: vertices.count, dataOffset: MemoryLayout<ArrowVertex>.offset(of: \.color)!, dataStride: stride),
                SCNGeometrySource(buffer: buf, vertexFormat: .float2, semantic: .texcoord, vertexCount: vertices.count, dataOffset: MemoryLayout<ArrowVertex>.offset(of: \.uv0)!, dataStride: stride),
                SCNGeometrySource(buffer: buf, vertexFormat: .float2, semantic: .texcoord, vertexCount: vertices.count, dataOffset: MemoryLayout<ArrowVertex>.offset(of: \.uv1)!, dataStride: stride),
            ]
        } else {
            sources = []
        }

        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geo = SCNGeometry(sources: sources, elements: [element])
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.isDoubleSided = true
        mat.diffuse.contents = NSColor.white
        mat.shaderModifiers = [.geometry: arrowGeometryShader, .surface: arrowSurfaceShader]
        if let paramTexture {
            mat.setValue(SCNMaterialProperty(contents: paramTexture), forKey: "volleyParams")
        }
        geo.materials = [mat]
        geo.boundingBox = bounds
        return (buf, geo)
    }

    private static func makeFxGeometry(device: MTLDevice, paramTexture: MTLTexture?) -> (MTLBuffer?, SCNGeometry) {
        let total = arrowCapacity + sparkCapacity
        var vertices: [FxVertex] = []
        var indices: [UInt16] = []
        vertices.reserveCapacity(total * 4)
        indices.reserveCapacity(total * 6)

        func addQuad(slot: Int, kind: Float) {
            let base = UInt16(vertices.count)
            let sf = Float(slot)
            vertices.append(FxVertex(corner: SIMD3<Float>(-1, 0, kind), uv0: SIMD2<Float>(sf, 0)))
            vertices.append(FxVertex(corner: SIMD3<Float>(1, 0, kind), uv0: SIMD2<Float>(sf, 0)))
            vertices.append(FxVertex(corner: SIMD3<Float>(1, 1, kind), uv0: SIMD2<Float>(sf, 0)))
            vertices.append(FxVertex(corner: SIMD3<Float>(-1, 1, kind), uv0: SIMD2<Float>(sf, 0)))
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }

        for i in 0..<arrowCapacity { addQuad(slot: i, kind: 0) }
        for i in 0..<sparkCapacity { addQuad(slot: sparkSlotBase + i, kind: 1) }

        let stride = MemoryLayout<FxVertex>.stride
        let buf = device.makeBuffer(bytes: vertices, length: vertices.count * stride, options: .storageModeShared)
        let sources: [SCNGeometrySource]
        if let buf {
            sources = [
                SCNGeometrySource(buffer: buf, vertexFormat: .float3, semantic: .vertex, vertexCount: vertices.count, dataOffset: MemoryLayout<FxVertex>.offset(of: \.corner)!, dataStride: stride),
                SCNGeometrySource(buffer: buf, vertexFormat: .float2, semantic: .texcoord, vertexCount: vertices.count, dataOffset: MemoryLayout<FxVertex>.offset(of: \.uv0)!, dataStride: stride),
            ]
        } else {
            sources = []
        }

        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geo = SCNGeometry(sources: sources, elements: [element])
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = NSColor.white
        mat.isDoubleSided = true
        mat.writesToDepthBuffer = false
        mat.readsFromDepthBuffer = true
        mat.blendMode = .alpha
        mat.shaderModifiers = [.geometry: fxGeometryShader, .surface: fxSurfaceShader, .fragment: fxFragmentShader]
        mat.setValue(NSNumber(value: shutter), forKey: "volleyShutter")
        if let paramTexture {
            mat.setValue(SCNMaterialProperty(contents: paramTexture), forKey: "volleyParams")
        }
        geo.materials = [mat]
        geo.boundingBox = (SCNVector3(-160, -30, -190), SCNVector3(160, 90, 170))
        return (buf, geo)
    }
}
