import Metal
import SceneKit
import simd

private typealias TurfVector = SIMD3<Float>

private struct TurfRandom {
    var state: UInt64
    init(_ a: Int, _ b: Int, _ c: Int) {
        state = UInt64(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791) &+ 0x9E3779B97F4A7C15
        _ = next()
    }
    mutating func next() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var v = state
        v = (v ^ (v >> 30)) &* 0xBF58476D1CE4E5B9
        v = (v ^ (v >> 27)) &* 0x94D049BB133111EB
        return Float((v ^ (v >> 31)) >> 40) / 16777216
    }
    mutating func range(_ low: Float, _ high: Float) -> Float { low + (high - low) * next() }
}

@inline(__always)
private func turfClamp(_ x: Float) -> Float { max(0, min(1, x)) }

@inline(__always)
private func turfStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = turfClamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}

@inline(__always)
private func turfHash(_ a: Int, _ b: Int) -> Float {
    var v = UInt32(truncatingIfNeeded: a &* 198491317 &+ b &* 6542989)
    v = (v ^ (v >> 16)) &* 0x7feb352d
    v = (v ^ (v >> 15)) &* 0x846ca68b
    return Float((v ^ (v >> 16)) >> 8) / 16777216
}

@inline(__always)
private func turfNoise(_ x: Float, _ z: Float) -> Float {
    let i = Int(floor(x)), j = Int(floor(z))
    let u = x - Float(i), v = z - Float(j)
    let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
    let a = turfHash(i, j) * (1 - s) + turfHash(i + 1, j) * s
    let b = turfHash(i, j + 1) * (1 - s) + turfHash(i + 1, j + 1) * s
    return a + (b - a) * t
}

private struct TurfWallSeg {
    var a: SIMD2<Float>
    var b: SIMD2<Float>
    var halfThick: Float
    var height: Float
    var topY: Float
    var minX: Float
    var maxX: Float
    var minZ: Float
    var maxZ: Float
}

private struct TurfPathSeg {
    var a: SIMD2<Float>
    var b: SIMD2<Float>
    var dir: SIMD2<Float>
    var halfWidth: Float
    var invLenSq: Float
    var minX: Float
    var maxX: Float
    var minZ: Float
    var maxZ: Float
}

private struct TurfBuildingBox {
    var center: SIMD2<Float>
    var cosH: Float
    var sinH: Float
    var halfW: Float
    var halfD: Float
}

private enum TurfSiteData {
    static let wallsAreBent: Bool = Site.course.legs.count > Site.walls.count
    static let walls: [TurfWallSeg] = Site.course.legs.map { leg in
        let a = SIMD2(Float(leg.from.x), Float(leg.from.z))
        let b = SIMD2(Float(leg.to.x), Float(leg.to.z))
        let mid = (a + b) * 0.5
        let base = min(groundHeight(a.x, a.y), min(groundHeight(b.x, b.y), groundHeight(mid.x, mid.y)))
        let h = Float(leg.height)
        let top = leg.walk.map { Float($0) - 0.55 } ?? (base + h - 0.55)
        return TurfWallSeg(
            a: a,
            b: b,
            halfThick: Float(leg.thickness) * 0.5,
            height: h,
            topY: top,
            minX: Float(leg.low.x),
            maxX: Float(leg.high.x),
            minZ: Float(leg.low.z),
            maxZ: Float(leg.high.z)
        )
    }
    static let outerMinX: Float = Site.course.legs.filter { Site.outerWalls.contains($0.wall) }.reduce(Float.infinity) { min($0, Float($1.low.x)) }
    static let outerMaxX: Float = Site.course.legs.filter { Site.outerWalls.contains($0.wall) }.reduce(-Float.infinity) { max($0, Float($1.high.x)) }
    static let outerMinZ: Float = Site.course.legs.filter { Site.outerWalls.contains($0.wall) }.reduce(Float.infinity) { min($0, Float($1.low.z)) }
    static let outerMaxZ: Float = Site.course.legs.filter { Site.outerWalls.contains($0.wall) }.reduce(-Float.infinity) { max($0, Float($1.high.z)) }

    static let buildings: [TurfBuildingBox] = Site.buildings.map {
        let h = Float($0.heading)
        return TurfBuildingBox(
            center: SIMD2(Float($0.at.x), Float($0.at.z)),
            cosH: cos(h),
            sinH: sin(h),
            halfW: Float($0.width) * 0.5,
            halfD: Float($0.depth) * 0.5
        )
    }

    static let paths: [TurfPathSeg] = Site.paths.compactMap { path in
        guard path.from >= 0, path.from < Site.zones.count, path.to >= 0, path.to < Site.zones.count else { return nil }
        let za = Site.zones[path.from], zb = Site.zones[path.to]
        let a = SIMD2(Float(za.at.x), Float(za.at.z))
        let b = SIMD2(Float(zb.at.x), Float(zb.at.z))
        let d = b - a
        let lenSq = simd_length_squared(d)
        guard lenSq > 1e-4 else { return nil }
        let hw = max(1.2, min(Float(path.width) * 0.32, 4.2))
        let pad = hw * 1.8
        return TurfPathSeg(
            a: a, b: b, dir: d / lenSq.squareRoot(), halfWidth: hw, invLenSq: 1 / lenSq,
            minX: min(a.x, b.x) - pad, maxX: max(a.x, b.x) + pad,
            minZ: min(a.y, b.y) - pad, maxZ: max(a.y, b.y) + pad
        )
    }
}

@inline(__always)
private func turfInBuilding(_ p: SIMD2<Float>, pad: Float) -> Bool {
    for b in TurfSiteData.buildings {
        let d = p - b.center
        let lx = d.x * b.cosH + d.y * b.sinH
        let lz = -d.x * b.sinH + d.y * b.cosH
        if abs(lx) < b.halfW + pad && abs(lz) < b.halfD + pad { return true }
    }
    return false
}

@inline(__always)
private func turfInsideFort(_ p: SIMD2<Float>) -> Bool {
    if !TurfSiteData.wallsAreBent && !(p.y < -1.5 && p.y > -98 && abs(p.x) < 46) { return false }
    if p.x < TurfSiteData.outerMinX || p.x > TurfSiteData.outerMaxX || p.y < TurfSiteData.outerMinZ || p.y > TurfSiteData.outerMaxZ { return false }
    return Site.inside(Site.Spot(Double(p.x), Double(p.y)))
}

@inline(__always)
private func turfNearWall(_ p: SIMD2<Float>, pad: Float) -> Bool {
    for w in TurfSiteData.walls {
        let lim = w.halfThick + pad
        if p.x < w.minX - lim || p.x > w.maxX + lim || p.y < w.minZ - lim || p.y > w.maxZ + lim { continue }
        let ab = w.b - w.a
        let lenSq = simd_length_squared(ab)
        let t = turfClamp(simd_dot(p - w.a, ab) / max(lenSq, 1e-5))
        let q = w.a + ab * t
        if simd_distance_squared(p, q) < lim * lim { return true }
    }
    return false
}

@inline(__always)
private func turfTrailDistance(_ x: Float, _ z: Float) -> (best: Float, along: SIMD2<Float>) {
    var best = Float.infinity
    var along = SIMD2<Float>(0, 1)
    if z > 2 && z < 75 && abs(x) < 47 {
        for side: Float in [-1, 1] {
            let a1 = z * 0.13 + side
            let a2 = z * 0.37
            let wave = side * 15.5 + 3.4 * sin(a1) + 1.1 * sin(a2)
            let slope = 0.442 * cos(a1) + 0.407 * cos(a2)
            let invLen = 1 / sqrt(1 + slope * slope)
            let d = abs(x - wave) * invLen
            if d < best { best = d; along = SIMD2(slope * invLen, invLen) }
        }
        for level: Float in [13, 36, 58] {
            let a1 = x * 0.11 + level
            let a2 = x * 0.41
            let wave = level + 2.8 * sin(a1) + 0.8 * sin(a2)
            let slope = 0.308 * cos(a1) + 0.328 * cos(a2)
            let invLen = 1 / sqrt(1 + slope * slope)
            let d = abs(z - wave) * invLen
            if d < best { best = d; along = SIMD2(invLen, slope * invLen) }
        }
    }
    let p = SIMD2(x, z)
    for seg in TurfSiteData.paths {
        if x < seg.minX || x > seg.maxX || z < seg.minZ || z > seg.maxZ { continue }
        let ap = p - seg.a
        let t = turfClamp(simd_dot(ap, seg.b - seg.a) * seg.invLenSq)
        let q = seg.a + (seg.b - seg.a) * t
        let d = simd_distance(p, q) / seg.halfWidth * 0.65
        if d < best { best = d; along = seg.dir }
    }
    return (best, along)
}

@inline(__always)
private func turfTrail(_ x: Float, _ z: Float) -> (press: Float, along: SIMD2<Float>) {
    let td = turfTrailDistance(x, z)
    if td.best > 1.05 { return (0, td.along) }
    let ragged = td.best + (turfNoise(x * 1.9, z * 1.9) - 0.5) * 0.48
    return (1 - turfStep(0.22, 0.78, ragged), td.along)
}

private struct TurfPackedVertex {
    var px: Float16, py: Float16, pz: Float16, pw: Float16
    var nx: Int8, ny: Int8, nz: Int8, nw: Int8
    var r: UInt8, g: UInt8, b: UInt8, w: UInt8
    var rank: Float16, side: Float16
    var rootX: Float16, rootZ: Float16
}

@inline(__always)
private func packNorm(_ v: Float) -> Int8 {
    Int8(max(-127, min(127, Int((v * 127).rounded()))))
}

@inline(__always)
private func packColor(_ v: Float) -> UInt8 {
    UInt8(max(0, min(255, Int((sqrt(turfClamp(v)) * 255).rounded()))))
}

@inline(__always)
private func packWidth(_ v: Float) -> UInt8 {
    UInt8(max(0, min(255, Int((sqrt(turfClamp(v / 0.24)) * 255).rounded()))))
}

private struct TurfBlade {
    var rank: Float
    var root: SIMD3<Float>
    var base: TurfVector
    var facing: SIMD2<Float>
    var length: Float
    var rise: Float
    var curl: Float
    var width: Float
    var color: TurfVector
    var tipColor: TurfVector
    var mudSplash: Float
    var kind: UInt8
}

private struct TurfTuft {
    var rank: Float
    var root: SIMD3<Float>
    var facing: SIMD2<Float>
    var height: Float
    var lean: Float
    var width: Float
    var baseColor: TurfVector
    var tipColor: TurfVector
}

private struct TurfStoneItem {
    var rank: Float
    var root: SIMD3<Float>
    var radius: Float
    var stretch: TurfVector
    var turn: Float
    var tint: TurfVector
    var seedA: Int
    var seedB: Int
    var seedC: Int
}

private struct TurfScar {
    var center: SIMD2<Float>
    var radius: Float
}

private struct TurfKey: Hashable {
    var x: Int
    var z: Int
}

private let turfSubSize: Float = 3
private let turfChunkSubs = 3
private let turfChunkSize: Float = turfSubSize * Float(turfChunkSubs)
private let turfHalfChunk: Float = turfChunkSize * 0.5
private let turfMinChunkX = Int(floor(Site.west / Double(turfChunkSize)))
private let turfMaxChunkX = Int(floor(Site.east / Double(turfChunkSize)))
private let turfMinChunkZ = Int(floor(Site.north / Double(turfChunkSize)))
private let turfMaxChunkZ = Int(floor(Site.south / Double(turfChunkSize)))
private let turfMaxBlades = 9300
private let turfMaxTufts = 1200
private let turfMaxOverview = 11000
private let turfMaxStones = 240
private let turfStoneAround = 6
private let turfStoneVerts = turfStoneAround * 2 + 1
private let turfStoneTris = turfStoneAround * 3
private let turfRankSteps: [Float] = [1.0, 0.88, 0.76, 0.64, 0.52, 0.40, 0.30, 0.21, 0.13, 0.06]
private let turfDetailTris = [5, 3, 1]
private let turfStoneRanks: [Float] = [1.0, 0.67, 0.34]
private let turfSoilTone = Scan.soil.tone
private let turfSwardTone = Scan.turf.tone
private let turfStrawTone = Scan.thatch.tone
private let turfMudTone = Scan.mud.tone

private final class TurfSharedIndices: @unchecked Sendable {
    let fine: Data
    let coarse: Data
    let thin: Data
    let tufts: Data
    let overview: Data
    let stones: Data

    init() {
        var f = [UInt16]()
        f.reserveCapacity(turfMaxBlades * 15)
        var c = [UInt16]()
        c.reserveCapacity(turfMaxBlades * 9)
        var t = [UInt16]()
        t.reserveCapacity(turfMaxBlades * 3)
        for b in 0..<turfMaxBlades {
            let s = UInt16(b * 7)
            f.append(contentsOf: [s, s + 1, s + 3, s, s + 3, s + 2, s + 2, s + 3, s + 5, s + 2, s + 5, s + 4, s + 4, s + 5, s + 6])
            c.append(contentsOf: [s, s + 1, s + 3, s, s + 3, s + 2, s + 2, s + 3, s + 6])
            t.append(contentsOf: [s, s + 1, s + 6])
        }
        fine = f.withUnsafeBytes { Data($0) }
        coarse = c.withUnsafeBytes { Data($0) }
        thin = t.withUnsafeBytes { Data($0) }

        var tf = [UInt16]()
        tf.reserveCapacity(turfMaxTufts * 3)
        for i in 0..<turfMaxTufts {
            let s = UInt16(i * 3)
            tf.append(contentsOf: [s, s + 1, s + 2])
        }
        tufts = tf.withUnsafeBytes { Data($0) }

        var ov = [UInt32]()
        ov.reserveCapacity(turfMaxOverview * 3)
        for i in 0..<turfMaxOverview {
            let s = UInt32(i * 3)
            ov.append(contentsOf: [s, s + 1, s + 2])
        }
        overview = ov.withUnsafeBytes { Data($0) }

        var st = [UInt16]()
        st.reserveCapacity(turfMaxStones * turfStoneTris * 3)
        let cap = UInt16(turfStoneAround * 2)
        for i in 0..<turfMaxStones {
            let s = UInt16(i * turfStoneVerts)
            for k in 0..<turfStoneAround {
                let a = UInt16(k)
                let b = UInt16((k + 1) % turfStoneAround)
                let a1 = a + UInt16(turfStoneAround)
                let b1 = b + UInt16(turfStoneAround)
                st.append(contentsOf: [s + a, s + a1, s + b1, s + a, s + b1, s + b])
            }
            for k in 0..<turfStoneAround {
                let a1 = UInt16(turfStoneAround + k)
                let b1 = UInt16(turfStoneAround + (k + 1) % turfStoneAround)
                st.append(contentsOf: [s + a1, s + cap, s + b1])
            }
        }
        stones = st.withUnsafeBytes { Data($0) }
    }

    func grassData(_ detail: Int) -> Data {
        detail == 0 ? fine : detail == 1 ? coarse : thin
    }
}

private final class TurfBufferPool: @unchecked Sendable {
    private let device: MTLDevice?
    private let lock = NSLock()
    private var buckets: [Int: [MTLBuffer]] = [:]

    init(_ device: MTLDevice?) {
        self.device = device
    }

    private func bucketSize(_ bytes: Int) -> Int {
        var cap = 16384
        while cap < bytes { cap <<= 1 }
        return cap
    }

    func acquire(_ bytes: Int) -> MTLBuffer? {
        guard let device, bytes > 0 else { return nil }
        let cap = bucketSize(bytes)
        lock.lock()
        if var list = buckets[cap], let buf = list.popLast() {
            buckets[cap] = list
            lock.unlock()
            return buf
        }
        lock.unlock()
        return device.makeBuffer(length: cap, options: .storageModeShared)
    }

    func release(_ buffer: MTLBuffer) {
        let cap = buffer.length
        lock.lock()
        var list = buckets[cap] ?? []
        if list.count < 28 {
            list.append(buffer)
            buckets[cap] = list
        }
        lock.unlock()
    }
}

private final class TurfBuild: @unchecked Sendable {
    let key: TurfKey
    let version: Int
    let hasBlades: Bool
    let baseY: Float
    let minY: Float
    let maxY: Float
    let grassBuffer: MTLBuffer?
    let grassSources: [SCNGeometrySource]
    let grassCounts: [Int]
    let tuftBuffer: MTLBuffer?
    let tuftSources: [SCNGeometrySource]
    let tuftCount: Int
    let stoneBuffer: MTLBuffer?
    let stoneSources: [SCNGeometrySource]
    let stoneCounts: [Int]
    var grassCache: [SCNGeometry?]
    var tuftGeometry: SCNGeometry?
    var stoneCache: [SCNGeometry?]

    init(
        _ key: TurfKey,
        _ version: Int,
        _ hasBlades: Bool,
        _ baseY: Float,
        _ minY: Float,
        _ maxY: Float,
        _ grassBuffer: MTLBuffer?,
        _ grassSources: [SCNGeometrySource],
        _ grassCounts: [Int],
        _ tuftBuffer: MTLBuffer?,
        _ tuftSources: [SCNGeometrySource],
        _ tuftCount: Int,
        _ stoneBuffer: MTLBuffer?,
        _ stoneSources: [SCNGeometrySource],
        _ stoneCounts: [Int]
    ) {
        self.key = key
        self.version = version
        self.hasBlades = hasBlades
        self.baseY = baseY
        self.minY = minY
        self.maxY = maxY
        self.grassBuffer = grassBuffer
        self.grassSources = grassSources
        self.grassCounts = grassCounts
        self.tuftBuffer = tuftBuffer
        self.tuftSources = tuftSources
        self.tuftCount = tuftCount
        self.stoneBuffer = stoneBuffer
        self.stoneSources = stoneSources
        self.stoneCounts = stoneCounts
        self.grassCache = [SCNGeometry?](repeating: nil, count: turfDetailTris.count * turfRankSteps.count)
        self.stoneCache = [SCNGeometry?](repeating: nil, count: turfStoneRanks.count)
    }
}

private final class TurfOverviewBuild: @unchecked Sendable {
    let version: Int
    let buffer: MTLBuffer?
    let sources: [SCNGeometrySource]
    let count: Int
    init(_ version: Int, _ buffer: MTLBuffer?, _ sources: [SCNGeometrySource], _ count: Int) {
        self.version = version
        self.buffer = buffer
        self.sources = sources
        self.count = count
    }
}

private final class TurfInbox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [TurfBuild] = []
    private var overview: TurfOverviewBuild?
    func push(_ item: TurfBuild) { lock.withLock { items.append(item) } }
    func pop() -> TurfBuild? { lock.withLock { items.isEmpty ? nil : items.removeFirst() } }
    func setOverview(_ item: TurfOverviewBuild) { lock.withLock { overview = item } }
    func takeOverview() -> TurfOverviewBuild? {
        lock.withLock {
            let v = overview
            overview = nil
            return v
        }
    }
}

private final class TurfChunk {
    let node = SCNNode()
    let grass = SCNNode()
    let tufts = SCNNode()
    let stones = SCNNode()
    var build: TurfBuild?
    var version = 0
    var requestedVersion = -1
    var requestedBlades = false
    var grassLevel = -1
    var grassDetail = -1
    var stoneLevel = -1
    var tuftsAttached = false
    var baseY: Float = 0
    var minY: Float = -0.2
    var maxY: Float = 0.8
    var used = 0
    var visibleStamp = 0
}

private struct TurfPlane {
    var n: SIMD3<Float>
    var d: Float
}

private struct TurfFrustum {
    var p0: TurfPlane
    var p1: TurfPlane
    var p2: TurfPlane
    var p3: TurfPlane
    var p4: TurfPlane
    var eye: SIMD3<Float>
    var focalPx: Float
    var valid: Bool

    @inline(__always)
    func intersects(_ center: SIMD3<Float>, _ half: SIMD3<Float>) -> Bool {
        if !valid { return true }
        if simd_dot(p0.n, center) + p0.d < -(abs(p0.n.x) * half.x + abs(p0.n.y) * half.y + abs(p0.n.z) * half.z) { return false }
        if simd_dot(p1.n, center) + p1.d < -(abs(p1.n.x) * half.x + abs(p1.n.y) * half.y + abs(p1.n.z) * half.z) { return false }
        if simd_dot(p2.n, center) + p2.d < -(abs(p2.n.x) * half.x + abs(p2.n.y) * half.y + abs(p2.n.z) * half.z) { return false }
        if simd_dot(p3.n, center) + p3.d < -(abs(p3.n.x) * half.x + abs(p3.n.y) * half.y + abs(p3.n.z) * half.z) { return false }
        if simd_dot(p4.n, center) + p4.d < -(abs(p4.n.x) * half.x + abs(p4.n.y) * half.y + abs(p4.n.z) * half.z) { return false }
        return true
    }
}

private let turfBladeGeometry = """
#pragma arguments
float4 turfFocus;
float4 turfLens;
float4 airState;
float4 airTravel;
float turfDensity;
float turfFade;
#pragma varyings
float2 turfBladeUV;
float3 turfAcrossV;
float3 turfWorldPos;
#pragma declaration
\(Air.metal)
#pragma body
float2 turfUV = _geometry.texcoords[0];
float2 turfRoot = _geometry.texcoords[1];
float turfRootY = _geometry.position.w;
float turfRank = turfUV.x;
float turfT = abs(turfUV.y) - 1.0;
float turfSide = sign(turfUV.y);
float3 turfWorld3 = (scn_node.modelTransform * float4(turfRoot.x, turfRootY, turfRoot.y, 1.0)).xyz;
float2 turfWorld = turfWorld3.xz;
float3 turfEye = scn_frame.inverseViewTransform[3].xyz;
float turfEyeDist = length(turfWorld3 - turfEye);
float turfPxPerM = turfLens.x / max(1.0, turfEyeDist);
float turfPixelFade = smoothstep(102.0, 142.0, turfPxPerM);
float turfLodThin = mix(0.72, 1.0, smoothstep(114.0, 196.0, turfPxPerM));
float turfKeep = turfDensity * turfLodThin * turfPixelFade;
float turfGrow = saturate((turfKeep - turfRank) / 0.09) * turfFade;
float3 turfOff = _geometry.position.xyz * turfGrow;
float3 turfP = float3(turfRoot.x + turfOff.x, turfRootY + turfOff.y, turfRoot.y + turfOff.z);
float3 turfN = _geometry.normal;
float turfH = max(0.0, turfOff.y);
float2 turfWVec = airWind(airState, airTravel.xy, turfWorld, max(0.05, turfH));
float turfWSpeed = length(turfWVec);
float2 turfWDir = turfWVec / max(turfWSpeed, 1e-4);
float turfFlutter = sin(airState.w * (3.4 + turfRank * 2.5) + turfRank * 47.0 + dot(turfWorld, float2(1.7, 1.3)));
float2 turfBendXZ = turfWVec * (turfH * turfH * 0.34) + turfWDir * (turfH * turfFlutter * 0.014 * min(turfWSpeed, 4.5));
float turfBendLen = length(turfBendXZ);
float turfBendCap = min(turfBendLen, turfH * 0.84);
float2 turfDisp = turfBendXZ * (turfBendCap / max(turfBendLen, 1e-5));
turfP.xz += turfDisp;
turfP.y -= min(turfH * 0.46, turfBendCap * turfBendCap / max(turfH * 1.45, 0.05));
float3 turfAcross = normalize(float3(turfN.z, 0.0, -turfN.x) + float3(1e-5, 0.0, 0.0));
float turfW = _geometry.color.a * _geometry.color.a * 0.24;
float turfComp = mix(1.42, 1.08, smoothstep(114.0, 196.0, turfPxPerM)) * turfFocus.w * rsqrt(turfLodThin);
turfP += turfAcross * turfSide * turfW * turfGrow * turfComp;
_geometry.position = float4(turfP, 1.0);
_geometry.color.rgb *= _geometry.color.rgb;
_geometry.color.a = 1.0;
float3 turfBentN = normalize(turfN + float3(turfDisp.x * 1.5, 0.85, turfDisp.y * 1.5));
_geometry.normal = turfBentN;
out.turfBladeUV = float2(turfSide, turfT);
out.turfAcrossV = normalize((scn_node.modelViewTransform * float4(turfAcross, 0.0)).xyz);
out.turfWorldPos = turfWorld3;
"""

private let turfTuftGeometry = """
#pragma arguments
float4 turfFocus;
float4 turfLens;
float4 airState;
float4 airTravel;
float turfDensity;
float turfFade;
#pragma varyings
float2 turfBladeUV;
float3 turfAcrossV;
float3 turfWorldPos;
#pragma declaration
\(Air.metal)
#pragma body
float2 turfUV = _geometry.texcoords[0];
float2 turfRoot = _geometry.texcoords[1];
float turfRootY = _geometry.position.w;
float turfRank = turfUV.x;
float turfT = abs(turfUV.y) - 1.0;
float turfSide = sign(turfUV.y);
float3 turfWorld3 = (scn_node.modelTransform * float4(turfRoot.x, turfRootY, turfRoot.y, 1.0)).xyz;
float2 turfWorld = turfWorld3.xz;
float3 turfEye = scn_frame.inverseViewTransform[3].xyz;
float turfEyeDist = length(turfWorld3 - turfEye);
float turfPxPerM = turfLens.x / max(1.0, turfEyeDist);
float turfIn = smoothstep(142.0, 98.0, turfPxPerM);
float turfOut = smoothstep(20.0, 38.0, turfPxPerM);
float turfKeep = turfDensity * turfIn * turfOut;
float turfGrow = saturate((turfKeep - turfRank * 0.85) / 0.14) * turfFade;
float3 turfOff = _geometry.position.xyz * turfGrow;
float3 turfP = float3(turfRoot.x + turfOff.x, turfRootY + turfOff.y, turfRoot.y + turfOff.z);
float3 turfN = _geometry.normal;
float turfH = max(0.0, turfOff.y);
float2 turfWVec = airWind(airState, airTravel.xy, turfWorld, max(0.06, turfH));
float2 turfBendXZ = turfWVec * (turfH * turfH * 0.28);
float turfBendLen = length(turfBendXZ);
float turfBendCap = min(turfBendLen, turfH * 0.76);
float2 turfDisp = turfBendXZ * (turfBendCap / max(turfBendLen, 1e-5));
turfP.xz += turfDisp;
turfP.y -= min(turfH * 0.34, turfBendCap * turfBendCap / max(turfH * 1.5, 0.06));
float3 turfAcross = normalize(float3(turfN.z, 0.0, -turfN.x) + float3(1e-5, 0.0, 0.0));
float turfW = _geometry.color.a * _geometry.color.a * 0.24;
float turfWide = mix(1.05, 2.0, smoothstep(70.0, 20.0, turfPxPerM));
turfP += turfAcross * turfSide * turfW * turfGrow * turfWide;
_geometry.position = float4(turfP, 1.0);
_geometry.color.rgb *= _geometry.color.rgb;
_geometry.color.a = 1.0;
_geometry.normal = normalize(turfN + float3(turfDisp.x * 1.6, 0.88, turfDisp.y * 1.6));
out.turfBladeUV = float2(turfSide * 0.55, turfT);
out.turfAcrossV = normalize((scn_node.modelViewTransform * float4(turfAcross, 0.0)).xyz);
out.turfWorldPos = turfWorld3;
"""

private let turfOverviewGeometry = """
#pragma arguments
float4 turfLens;
float4 airState;
float4 airTravel;
float turfDensity;
float turfFade;
#pragma varyings
float2 turfBladeUV;
float3 turfAcrossV;
float3 turfWorldPos;
#pragma declaration
\(Air.metal)
#pragma body
float2 turfUV = _geometry.texcoords[0];
float2 turfRoot = _geometry.texcoords[1];
float turfRootY = _geometry.position.w;
float turfRank = turfUV.x;
float turfT = abs(turfUV.y) - 1.0;
float turfSide = sign(turfUV.y);
float3 turfWorld3 = float3(turfRoot.x, turfRootY, turfRoot.y);
float2 turfWorld = turfRoot;
float3 turfEye = scn_frame.inverseViewTransform[3].xyz;
float turfEyeDist = length(turfWorld3 - turfEye);
float turfPxPerM = turfLens.x / max(1.0, turfEyeDist);
float turfIn = smoothstep(38.0, 20.0, turfPxPerM);
float turfOut = smoothstep(4.0, 9.0, turfPxPerM);
float turfGrow = saturate((turfDensity - turfRank * 0.85) / 0.15) * turfIn * turfOut * turfFade;
float3 turfOff = _geometry.position.xyz * turfGrow;
float3 turfP = float3(turfRoot.x + turfOff.x, turfRootY + turfOff.y, turfRoot.y + turfOff.z);
float3 turfN = _geometry.normal;
float turfH = max(0.0, turfOff.y);
float2 turfWVec = airWind(airState, airTravel.xy, turfWorld, max(0.15, turfH));
float2 turfDisp = turfWVec * (turfH * 0.12);
turfP.xz += turfDisp;
float3 turfAcross = normalize(float3(turfN.z, 0.0, -turfN.x) + float3(1e-5, 0.0, 0.0));
float turfW = _geometry.color.a * _geometry.color.a * 0.24;
float turfScale = max(1.0, 2.6 / max(0.05, turfPxPerM * turfW));
turfP += turfAcross * turfSide * turfW * min(turfScale, 4.8) * turfGrow;
_geometry.position = float4(turfP, 1.0);
_geometry.color.rgb *= _geometry.color.rgb;
_geometry.color.a = 1.0;
_geometry.normal = normalize(turfN + float3(turfDisp.x * 2.5, 0.85, turfDisp.y * 2.5));
out.turfBladeUV = float2(turfSide * 0.30, turfT);
out.turfAcrossV = normalize((scn_node.modelViewTransform * float4(turfAcross, 0.0)).xyz);
out.turfWorldPos = turfWorld3;
"""

private let turfSurface = """
#pragma varyings
float2 turfBladeUV;
float3 turfAcrossV;
float3 turfWorldPos;
#pragma declaration
\(Scans.shader)
#pragma body
half turfAcrossU = clamp(half(in.turfBladeUV.x), -1.0h, 1.0h);
half turfAlong = saturate(half(in.turfBladeUV.y));
half turfAbsU = abs(turfAcrossU);
half turfMidrib = exp(-turfAbsU * 6.5h);
half turfThick = 0.22h + 0.52h * turfMidrib;
half3 turfUp = half3(scn_frame.viewTransform[1].xyz);
half3 turfN = half3(_surface.normal);
half turfFlip = dot(turfN, turfUp);
if (turfFlip < 0.0h) { turfN = normalize(turfN - 2.0h * turfFlip * turfUp); }
half3 turfAcross = normalize(half3(in.turfAcrossV) + half3(1e-4h, 0.0h, 0.0h));
half turfRibFold = (turfAcrossU >= 0.0h ? 1.0h : -1.0h) * (0.34h - 0.14h * turfMidrib) * (1.0h - 0.45h * turfAlong);
turfN = normalize(turfN + turfAcross * turfRibFold);
_surface.normal = float3(turfN);
half3 turfV = normalize(-half3(_surface.position));
half turfNdotV = saturate(abs(dot(turfN, turfV)));
half turfFresnel = (1.0h - turfNdotV) * (1.0h - turfNdotV) * (1.0h - turfNdotV);
half turfClean = smoothstep(0.16h, 0.66h, turfAlong);
float3 turfWorldN = normalize((scn_frame.inverseViewTransform * float4(float3(turfN), 0.0)).xyz);
float3 turfToEyeW = normalize(scn_frame.inverseViewTransform[3].xyz - in.turfWorldPos);
float3 turfMoonW = normalize(float3(\(LightScale.moonKey.x), \(LightScale.moonKey.y), \(LightScale.moonKey.z)));
float3 turfDrifted = scanDrift(_surface.diffuse.rgb, in.turfWorldPos, 0.34);
float turfMoonReach = 0.71 * float(smoothstep(0.20h, 0.90h, turfAlong));
float3 turfTrans = scanThrough(turfDrifted, turfWorldN, turfMoonW, turfToEyeW, float(turfThick)) * turfMoonReach * 0.72;
half3 turfMoonV = normalize(half3((scn_frame.viewTransform * float4(\(LightScale.moonKey.x), \(LightScale.moonKey.y), \(LightScale.moonKey.z), 0.0)).xyz));
half turfHdotN = saturate(dot(normalize(turfV + turfMoonV), turfN));
half turfG2 = turfHdotN * turfHdotN;
half turfG4 = turfG2 * turfG2;
half turfG8 = turfG4 * turfG4;
half turfGlint = turfG8 * turfG8 * turfG4;
half turfWet = (0.16h + 0.55h * turfFresnel + 0.46h * turfGlint + 0.14h * turfMidrib * turfFresnel) * turfClean;
half3 turfShaded = half3(turfDrifted) * (0.96h + 0.14h * turfMidrib - 0.06h * smoothstep(0.70h, 1.0h, turfAbsU)) + half3(turfTrans);
_surface.diffuse = float4(float3(turfShaded), 1.0);
_surface.metalness = 0.0;
_surface.roughness = float(mix(0.80h, 0.40h, turfClean * (0.75h + 0.25h * turfMidrib)));
"""

private let rubbleGeometry = """
#pragma arguments
float4 turfLens;
float turfFade;
#pragma body
float2 rubbleRoot = _geometry.texcoords[1];
float rubbleRootY = _geometry.position.w;
float3 rubbleWorld3 = (scn_node.modelTransform * float4(rubbleRoot.x, rubbleRootY, rubbleRoot.y, 1.0)).xyz;
float3 rubbleEye = scn_frame.inverseViewTransform[3].xyz;
float rubblePxPerM = turfLens.x / max(1.0, length(rubbleWorld3 - rubbleEye));
float rubbleKeep = smoothstep(88.0, 138.0, rubblePxPerM);
float rubbleGrow = saturate((rubbleKeep - _geometry.texcoords[0].x) / 0.12) * turfFade;
_geometry.position = float4(float3(rubbleRoot.x, rubbleRootY, rubbleRoot.y) + _geometry.position.xyz * rubbleGrow, 1.0);
_geometry.color.rgb *= _geometry.color.rgb;
_geometry.color.a = 1.0;
"""

private let rubbleSurface = """
#pragma body
float3 rubbleWorldPoint = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
float3 rubbleCell = floor(rubbleWorldPoint * 210.0);
half rubbleGrain = half(fract(sin(dot(rubbleCell, float3(12.99, 78.23, 37.72))) * 43758.5));
half rubbleNear = 1.0h - smoothstep(8.0h, 22.0h, half(length(_surface.position)));
_surface.diffuse = float4(_surface.diffuse.rgb * float(mix(1.0h, 0.74h + 0.5h * rubbleGrain, rubbleNear)), 1.0);
_surface.metalness = 0.0;
_surface.roughness = float(0.26h + 0.18h * rubbleGrain * rubbleNear);
"""

private func turfSources(_ buffer: MTLBuffer, _ count: Int) -> [SCNGeometrySource] {
    let stride = MemoryLayout<TurfPackedVertex>.stride
    return [
        SCNGeometrySource(buffer: buffer, vertexFormat: .half4, semantic: .vertex, vertexCount: count, dataOffset: 0, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .char4Normalized, semantic: .normal, vertexCount: count, dataOffset: 8, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .uchar4Normalized, semantic: .color, vertexCount: count, dataOffset: 12, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .half2, semantic: .texcoord, vertexCount: count, dataOffset: 16, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .half2, semantic: .texcoord, vertexCount: count, dataOffset: 20, dataStride: stride)
    ]
}

@inline(__always)
private func turfScarred(_ p: SIMD2<Float>, _ scars: [TurfScar]) -> (gone: Bool, burn: Float, away: SIMD2<Float>) {
    if scars.isEmpty { return (false, 0, .zero) }
    var burn: Float = 0
    var away = SIMD2<Float>(0, 0)
    for scar in scars {
        let offset = p - scar.center
        let distSq = simd_length_squared(offset)
        let limit = scar.radius * 1.85
        if distSq >= limit * limit { continue }
        let distance = distSq.squareRoot()
        let ragged = distance / scar.radius + (turfNoise(p.x * 2.7, p.y * 2.7) - 0.5) * 0.3
        if ragged < 1 { return (true, 1, away) }
        let heat = 1 - turfStep(1, 1.6, ragged)
        if heat > burn { burn = heat; away = offset / max(distance, 0.01) }
    }
    return (false, burn, away)
}

@inline(__always)
private func turfPalette(_ x: Float, _ z: Float, _ g: GroundSurvey, _ dryBias: Float, _ rng: inout TurfRandom) -> (olive: TurfVector, straw: TurfVector, sedge: TurfVector, dry: Float) {
    let macro = turfNoise(x * 0.065 + 9, z * 0.065 - 4)
    let altDry = turfStep(12, 34, g.height) * 0.26
    let wetCool = max(g.water * 0.85, g.drain * 0.55)
    let dry = turfClamp(macro * 0.72 + rng.next() * 0.34 + altDry + dryBias - wetCool * 0.52 - 0.08)
    let fresh = turfSwardTone * TurfVector(0.84, 0.92, 0.86)
    let midOlive = turfSwardTone * TurfVector(1.08, 1.02, 0.95)
    let olive = fresh * (1 - macro * 0.55) + midOlive * (macro * 0.55)
    let deadStraw = turfStrawTone * TurfVector(1.12, 1.04, 0.82)
    let dun = turfMudTone * TurfVector(1.08, 1.02, 0.92)
    let wStraw = 0.48 + 0.52 * rng.next()
    let straw = deadStraw * wStraw + dun * (1 - wStraw)
    let sedge = turfSwardTone * TurfVector(0.68, 0.86, 0.82)
    return (olive, straw, sedge, dry)
}

private func turfChunkElevation(_ key: TurfKey) -> (baseY: Float, minY: Float, maxY: Float) {
    let x0 = Float(key.x) * turfChunkSize
    let z0 = Float(key.z) * turfChunkSize
    var sum: Float = 0
    var lo = Float.greatestFiniteMagnitude
    var hi = -Float.greatestFiniteMagnitude
    for j in 0...2 {
        let z = z0 + Float(j) * turfHalfChunk
        for i in 0...2 {
            let x = x0 + Float(i) * turfHalfChunk
            let y = groundHeight(x, z)
            sum += y
            if y < lo { lo = y }
            if y > hi { hi = y }
        }
    }
    return (sum / 9, lo, hi)
}

private func turfCollectChunk(
    _ key: TurfKey,
    _ scars: [TurfScar],
    _ wantBlades: Bool,
    _ baseY: Float
) -> ([TurfBlade], [TurfTuft], Float, Float) {
    let chunkCenter = SIMD2(Float(key.x) * turfChunkSize + turfHalfChunk, Float(key.z) * turfChunkSize + turfHalfChunk)
    var blades: [TurfBlade] = []
    if wantBlades { blades.reserveCapacity(5200) }
    var tufts: [TurfTuft] = []
    tufts.reserveCapacity(420)
    var minY = Float.greatestFiniteMagnitude
    var maxY = -Float.greatestFiniteMagnitude
    let baseTx = key.x * turfChunkSubs
    let baseTz = key.z * turfChunkSubs

    for dz in 0..<turfChunkSubs {
        let tz = baseTz + dz
        for dx in 0..<turfChunkSubs {
            let tx = baseTx + dx
            let corner = SIMD2(Float(tx), Float(tz)) * turfSubSize
            let subMid = corner + SIMD2(1.5, 1.5)
            if subMid.x < Float(Site.west) || subMid.x > Float(Site.east) || subMid.y < Float(Site.north) || subMid.y > Float(Site.south) { continue }
            let midG = surveyGround(subMid.x, subMid.y)
            if midG.slope > 1.45 { continue }

            for clump in 0..<72 {
                var rng = TurfRandom(tx, tz, clump)
                let center = corner + SIMD2(rng.next(), rng.next()) * turfSubSize
                let g = surveyGround(center.x, center.y)
                let patch = turfNoise(center.x * 0.34, center.y * 0.31)
                let edgeNoise = turfNoise(center.x * 1.15 + 17, center.y * 1.15 - 23)
                let chance = rng.next()

                if g.slope > 0.78 || g.snow > 0.08 || g.scree > 0.65 || g.height > 44 { continue }
                if Bedrock.weight(center.x, center.y) > 0.42 { continue }
                if turfNearWall(center, pad: 0.75) || turfInBuilding(center, pad: 0.45) { continue }
                if turfInsideFort(center) && rng.next() < 0.88 { continue }

                let altKeep = 1 - turfStep(18, 42, g.height) * 0.78
                let slopeKeep = 1 - turfStep(0.38, 0.76, g.slope)
                let screeKeep = 1 - turfStep(0.28, 0.64, g.scree)
                let snowKeep = 1 - turfStep(0.02, 0.08, g.snow)

                let poolInterior = g.water > 0.48 + (edgeNoise - 0.5) * 0.16
                if poolInterior { continue }

                var nearPool = g.water > 0.02
                if !nearPool && (g.field || g.drain > 0.25) && clump % 2 == 0 {
                    nearPool = surveyGround(center.x + 1.0, center.y).water > 0.30
                        || surveyGround(center.x - 1.0, center.y).water > 0.30
                        || surveyGround(center.x, center.y + 1.0).water > 0.30
                        || surveyGround(center.x, center.y - 1.0).water > 0.30
                }

                let mudCut = g.mud + (edgeNoise - 0.5) * 0.34
                let mudKeep = 1 - turfStep(0.22, 0.66, mudCut)
                let laneCut = g.lane + (edgeNoise - 0.5) * 0.36
                let laneKeep = 1 - turfStep(0.42, 0.92, laneCut) * 0.78

                let sedgeBand = nearPool || (g.drain > 0.34 && g.slope < 0.55)
                let isSedge = sedgeBand && rng.next() < (nearPool ? 0.82 : 0.48)
                let tussockMask = turfStep(0.14, 0.72, patch + (edgeNoise - 0.5) * 0.32)
                let survival = altKeep * slopeKeep * screeKeep * snowKeep * max(isSedge ? 0.92 : 0.0, mudKeep * laneKeep) * (0.48 + 0.52 * tussockMask)
                if chance > survival { continue }

                let scarCenter = turfScarred(center, scars)
                if scarCenter.gone { continue }

                let pal = turfPalette(center.x, center.y, g, 0, &rng)
                let rainMat = turfStep(0.68, 0.92, turfNoise(center.x * 0.22 + 31, center.y * 0.22 - 17))
                let nearTrail = turfTrailDistance(center.x, center.y).best < 1.35
                let clumpTrail = nearTrail ? turfTrail(center.x, center.y) : (press: Float(0), along: SIMD2<Float>(0, 1))
                let roadPress = turfStep(0.26, 0.78, max(g.lane * 0.80, g.mud * 0.88))
                let clumpPress = max(clumpTrail.press * 0.82, max(roadPress * 0.68, max(rainMat * 0.58, scarCenter.burn * 0.85)))

                let vigor = rng.range(0.75, 1.35) * (0.64 + 0.60 * tussockMask) * (0.58 + 0.42 * altKeep)
                let spread = isSedge ? rng.range(0.08, 0.22) : rng.range(0.07, 0.23)
                let splash = turfClamp(0.16 + g.mud * 0.85 + g.water * 0.55 + g.lane * 0.35 + clumpPress * 0.28)
                let relY = g.height - baseY - 0.015
                if g.height < minY { minY = g.height }
                if g.height + 0.65 > maxY { maxY = g.height + 0.65 }

                if clump % 4 == 0 || (isSedge && clump % 3 == 0) {
                    let tuftBaseCol = isSedge ? pal.sedge * 0.88 : (pal.olive * (1 - pal.dry * 0.55) + pal.straw * (pal.dry * 0.55))
                    let splashedBase = tuftBaseCol * (1 - splash * 0.52) + turfSoilTone * (splash * 0.52)
                    let tuftTipCol = isSedge ? TurfVector(0.095, 0.088, 0.048) : (pal.olive * (1 - pal.dry) + pal.straw * pal.dry) * 1.24
                    let tuftH = (isSedge ? rng.range(0.24, 0.48) : rng.range(0.13, 0.28)) * vigor * (1 - 0.30 * clumpPress)
                    let tuftW = isSedge ? rng.range(0.022, 0.036) : rng.range(0.024, 0.042)
                    let rel = SIMD3<Float>(center.x - chunkCenter.x, relY, center.y - chunkCenter.y)
                    let a0 = rng.next() * 2 * .pi
                    let tuftRank = rng.next()
                    for k in 0..<2 {
                        let ang = a0 + Float(k) * 1.65 + rng.range(-0.28, 0.28)
                        tufts.append(TurfTuft(
                            rank: tuftRank,
                            root: rel + SIMD3<Float>(cos(ang) * 0.04, 0, sin(ang) * 0.04),
                            facing: SIMD2(cos(ang), sin(ang)),
                            height: tuftH * (k == 0 ? 1.0 : 0.80),
                            lean: 0.10 + 0.14 * clumpPress + rng.range(0.02, 0.08),
                            width: tuftW,
                            baseColor: splashedBase * (1 - 0.72 * scarCenter.burn),
                            tipColor: tuftTipCol * (1 - 0.72 * scarCenter.burn)
                        ))
                    }
                }

                if !wantBlades { continue }

                let slopeX = -g.normal.x / max(0.35, g.normal.y)
                let slopeZ = -g.normal.z / max(0.35, g.normal.y)
                let bladeCount = isSedge ? (9 + Int(rng.next() * 7)) : (7 + Int(rng.next() * 8))
                for _ in 0..<bladeCount {
                    let angle = rng.next() * 2 * .pi
                    let radius = spread * rng.next().squareRoot()
                    let out = SIMD2(cos(angle), sin(angle))
                    let root = center + out * radius
                    let trail = nearTrail ? turfTrail(root.x, root.y) : (press: Float(0), along: SIMD2<Float>(0, 1))
                    let rank = rng.next()
                    let tone = rng.range(0.66, 1.28)
                    let species = rng.next()
                    let wander = rng.next() * 2 * .pi
                    let drop = rng.next()
                    let scar = turfScarred(root, scars)
                    if scar.gone || drop < trail.press * 0.42 { continue }

                    var kind: UInt8 = 0
                    var height: Float
                    var rise: Float
                    var curl: Float
                    var width: Float
                    var col: TurfVector
                    var tipCol: TurfVector

                    if isSedge {
                        kind = species < 0.35 ? 3 : 0
                        height = rng.range(0.28, 0.62) * (0.72 + 0.45 * vigor)
                        rise = rng.range(1.12, 1.48)
                        curl = species < 0.35 ? rng.range(0.22, 0.55) : rng.range(0.45, 0.98)
                        width = species < 0.35 ? rng.range(0.0045, 0.0078) : rng.range(0.0095, 0.0165)
                        col = pal.sedge * tone
                        tipCol = (species < 0.35 ? TurfVector(0.092, 0.064, 0.032) : pal.sedge * 1.12 + TurfVector(0.022, 0.018, 0.008)) * tone
                    } else if species < 0.14 && clumpPress < 0.55 {
                        kind = 2
                        height = rng.range(0.24, 0.44) * vigor
                        rise = rng.range(1.08, 1.46)
                        curl = rng.range(0.42, 1.05)
                        width = rng.range(0.0048, 0.0082)
                        col = (pal.olive * 0.45 + pal.straw * 0.55) * tone
                        tipCol = TurfVector(0.175, 0.140, 0.078) * rng.range(0.82, 1.15)
                    } else if species < 0.26 {
                        kind = 4
                        height = rng.range(0.08, 0.20) * vigor
                        rise = rng.range(0.55, 1.12)
                        curl = rng.range(1.55, 2.35)
                        width = rng.range(0.0055, 0.0102)
                        col = (pal.straw * 0.72 + turfSoilTone * 0.28) * tone
                        tipCol = (pal.straw * 0.90 + TurfVector(0.025, 0.015, 0.006)) * tone
                    } else if species < 0.50 + pal.dry * 0.22 {
                        kind = 0
                        height = (0.15 + 0.28 * pow(rng.next(), 1.3)) * vigor
                        rise = rng.range(0.75, 1.32)
                        curl = rng.range(0.65, 1.65)
                        width = rng.range(0.0052, 0.0105)
                        col = pal.straw * tone
                        tipCol = (pal.straw * 1.18 + TurfVector(0.015, 0.010, 0.004)) * tone
                    } else {
                        kind = 0
                        height = (0.09 + 0.21 * pow(rng.next(), 1.35)) * vigor
                        rise = rng.range(0.88, 1.42)
                        curl = rng.range(0.45, 1.38)
                        width = rng.range(0.0055, 0.0112)
                        col = pal.olive * tone
                        tipCol = (pal.olive * 0.78 + pal.straw * 0.22) * tone
                    }

                    var facing = simd_normalize(out * (0.48 + radius / max(spread, 0.01)) + SIMD2(cos(wander), sin(wander)) * 0.55 + SIMD2(0.22, 0.12))
                    let press = max(trail.press, max(clumpPress, scar.burn * 0.85))
                    if press > 0.05 {
                        let blow = Air.shared.state.blow
                        let bLen = simd_length(blow)
                        let wDir = bLen > 0.1 ? blow / bLen : SIMD2<Float>(0.86, 0.51)
                        let matDir = simd_normalize(SIMD2(wDir.x + slopeX * 0.45, wDir.y + slopeZ * 0.45))
                        let target = scar.burn > max(trail.press, rainMat * 0.62) ? scar.away : (trail.press > rainMat * 0.5 ? trail.along * (drop > 0.65 ? -1 : 1) : matDir)
                        let blend = facing * (1 - press * 0.84) + target * press
                        facing = blend / max(simd_length(blend), 0.001)
                    }

                    let burnFade = 1 - 0.76 * scar.burn
                    col = col * burnFade + turfSoilTone * (trail.press * 0.30)
                    tipCol = tipCol * burnFade
                    let rootY = relY + slopeX * (root.x - center.x) + slopeZ * (root.y - center.y)
                    let rel = SIMD3<Float>(root.x - chunkCenter.x, rootY, root.y - chunkCenter.y)
                    blades.append(TurfBlade(
                        rank: rank,
                        root: rel,
                        base: .zero,
                        facing: facing,
                        length: height * (1 - 0.34 * press),
                        rise: rise * (1 - press * 0.85) + (0.14 + drop * 0.24) * press,
                        curl: curl * (1 - press * 0.78),
                        width: width * (0.82 + 0.28 * vigor),
                        color: col,
                        tipColor: tipCol,
                        mudSplash: splash,
                        kind: kind
                    ))
                }
            }

            if wantBlades {
                for plant in 0..<3 {
                    var rng = TurfRandom(tx, tz, 5000 + plant)
                    let place = corner + SIMD2(rng.next(), rng.next()) * turfSubSize
                    let g = surveyGround(place.x, place.y)
                    if rng.next() < 0.48 || g.slope > 0.78 || g.snow > 0.2 || g.water > 0.44 || g.mud > 0.32 || g.lane > 0.45 { continue }
                    if turfNearWall(place, pad: 0.9) || turfInBuilding(place, pad: 0.6) || turfInsideFort(place) || turfTrail(place.x, place.y).press > 0.25 { continue }
                    let scar = turfScarred(place, scars)
                    if scar.gone || scar.burn > 0.35 { continue }
                    let kind = rng.next(), rank = rng.next() * 0.58, spin = rng.next() * 2 * Float.pi
                    let rel = SIMD3<Float>(place.x - chunkCenter.x, g.height - baseY - 0.015, place.y - chunkCenter.y)
                    let splash = turfClamp(0.28 + g.mud * 0.85 + g.water * 0.5)
                    func add(_ base: TurfVector, _ angle: Float, _ length: Float, _ rise: Float, _ curl: Float, _ width: Float, _ color: TurfVector, _ tip: TurfVector, _ k: UInt8) {
                        blades.append(TurfBlade(rank: rank, root: rel, base: base, facing: SIMD2(cos(angle), sin(angle)), length: length, rise: rise, curl: curl, width: width, color: color, tipColor: tip, mudSplash: splash, kind: k))
                    }
                    if kind < 0.52 {
                        let count = 5 + Int(rng.next() * 4)
                        for i in 0..<count {
                            let tint = TurfVector(0.042, 0.058, 0.024) * rng.range(0.75, 1.25)
                            add(.zero, spin + Float(i) * 2.35, rng.range(0.09, 0.18), rng.range(0.32, 0.85), rng.range(0.7, 1.25), rng.range(0.014, 0.026), tint, tint * 1.15, 1)
                        }
                    } else {
                        for i in 0..<4 {
                            let angle = spin + Float(i) * 1.55 + rng.range(-0.25, 0.25)
                            let reach = rng.range(0.22, 0.36)
                            let tint = TurfVector(0.048, 0.056, 0.022) * rng.range(0.75, 1.2)
                            let tip = TurfVector(0.088, 0.068, 0.036) * rng.range(0.8, 1.2)
                            let rise: Float = 1.05, curl: Float = 1.2
                            add(.zero, angle, reach, rise, curl, 0.004, tint * 0.8, tip, 0)
                            var point = TurfVector.zero
                            let ca = cos(angle), sa = sin(angle)
                            for step in 1...6 {
                                let t = Float(step) / 7
                                let pitch = rise - curl * (t - 0.07)
                                let cp = cos(pitch)
                                point += TurfVector(ca * cp, sin(pitch), sa * cp) * (reach / 7)
                                let size = reach * 0.30 * (1 - t * 0.76)
                                for side: Float in [-1, 1] { add(point, angle + side * 1.12, size, 0.20, 0.55, size * 0.16, tint, tip, 1) }
                            }
                        }
                    }
                }
            }
        }
    }

    if wantBlades { blades.sort { $0.rank < $1.rank } }
    tufts.sort { $0.rank < $1.rank }
    if minY > maxY { minY = baseY - 0.2; maxY = baseY + 0.6 }
    return (blades, tufts, minY, maxY)
}

private extension ArraySlice where Element == TurfBlade {
    func partitioningCount(_ rank: Float) -> Int {
        var low = startIndex, high = endIndex
        while low < high {
            let middle = (low + high) / 2
            if self[middle].rank <= rank { low = middle + 1 } else { high = middle }
        }
        return low - startIndex
    }
}

private extension ArraySlice where Element == TurfStoneItem {
    func partitioningCount(_ rank: Float) -> Int {
        var low = startIndex, high = endIndex
        while low < high {
            let middle = (low + high) / 2
            if self[middle].rank <= rank { low = middle + 1 } else { high = middle }
        }
        return low - startIndex
    }
}

private func turfBuildGrass(_ blades: [TurfBlade], _ pool: TurfBufferPool) -> (MTLBuffer?, [SCNGeometrySource], [Int]) {
    let shown = min(blades.count, turfMaxBlades)
    if shown == 0 { return (nil, [], []) }
    let vCount = shown * 7
    guard let buffer = pool.acquire(vCount * MemoryLayout<TurfPackedVertex>.stride) else { return (nil, [], []) }
    let ptr = buffer.contents().bindMemory(to: TurfPackedVertex.self, capacity: vCount)
    var outIdx = 0
    for i in 0..<shown {
        let blade = blades[i]
        var point = blade.base
        let rx = Float16(blade.root.x)
        let ry = Float16(blade.root.y)
        let rz = Float16(blade.root.z)
        let rankH = Float16(blade.rank)
        let segLen = blade.length / 3
        let fx = blade.facing.x
        let fz = blade.facing.y
        for ring in 0...3 {
            let t = Float(ring) / 3
            let pitch = blade.rise - blade.curl * t
            if ring > 0 {
                let middle = blade.rise - blade.curl * (t - 1.0 / 6.0)
                let cm = cos(middle)
                point += TurfVector(fx * cm, sin(middle), fz * cm) * segLen
                point.y = max(point.y, 0.005 + 0.003 * blade.rank)
            }
            let flat = max(0.06, abs(sin(pitch)))
            let normal = simd_normalize(TurfVector(-fx * flat, max(0.05, cos(pitch)), -fz * flat))
            let taper: Float
            if blade.kind == 1 {
                taper = ring == 0 ? 0.26 : ring == 1 ? 1.0 : ring == 2 ? 0.74 : 0.0
            } else if blade.kind == 2 {
                taper = ring == 0 ? 0.52 : ring == 1 ? 0.44 : ring == 2 ? 1.45 : 0.0
            } else if blade.kind == 3 {
                taper = ring == 0 ? 0.90 : ring == 1 ? 0.78 : ring == 2 ? 0.56 : 0.0
            } else if blade.kind == 4 {
                taper = ring == 0 ? 0.88 : ring == 1 ? 0.80 : ring == 2 ? 0.66 : 0.34
            } else {
                taper = ring == 0 ? 0.85 : ring == 1 ? 1.0 : ring == 2 ? 0.66 : 0.0
            }
            let mixTip = turfStep(0.35, 1.0, t)
            var color = blade.color * (1 - mixTip) + blade.tipColor * mixTip
            let mudAmt = blade.mudSplash * (ring == 0 ? 0.72 : ring == 1 ? 0.32 : 0.0)
            color = color * (1 - mudAmt) + turfSoilTone * mudAmt
            let light = blade.base.y > 0 ? (0.86 + 0.34 * t) : (0.58 + 0.82 * t)
            color *= light
            let px = Float16(point.x), py = Float16(point.y), pz = Float16(point.z)
            let nx = packNorm(normal.x), ny = packNorm(normal.y), nz = packNorm(normal.z)
            let cr = packColor(color.x), cg = packColor(color.y), cb = packColor(color.z)
            let cw = packWidth(blade.width * taper)
            let t1 = 1 + t
            if ring == 3 {
                ptr[outIdx] = TurfPackedVertex(px: px, py: py, pz: pz, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: cr, g: cg, b: cb, w: cw, rank: rankH, side: Float16(t1), rootX: rx, rootZ: rz)
                outIdx += 1
            } else {
                ptr[outIdx] = TurfPackedVertex(px: px, py: py, pz: pz, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: cr, g: cg, b: cb, w: cw, rank: rankH, side: Float16(-t1), rootX: rx, rootZ: rz)
                ptr[outIdx + 1] = TurfPackedVertex(px: px, py: py, pz: pz, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: cr, g: cg, b: cb, w: cw, rank: rankH, side: Float16(t1), rootX: rx, rootZ: rz)
                outIdx += 2
            }
        }
    }
    let slice = blades.prefix(shown)
    let counts = turfRankSteps.map { max(1, slice.partitioningCount($0)) }
    return (buffer, turfSources(buffer, vCount), counts)
}

private func turfBuildTufts(_ tufts: [TurfTuft], _ pool: TurfBufferPool) -> (MTLBuffer?, [SCNGeometrySource], Int) {
    let shown = min(tufts.count, turfMaxTufts)
    if shown == 0 { return (nil, [], 0) }
    let vCount = shown * 3
    guard let buffer = pool.acquire(vCount * MemoryLayout<TurfPackedVertex>.stride) else { return (nil, [], 0) }
    let ptr = buffer.contents().bindMemory(to: TurfPackedVertex.self, capacity: vCount)
    var outIdx = 0
    for i in 0..<shown {
        let tuft = tufts[i]
        let rx = Float16(tuft.root.x), ry = Float16(tuft.root.y), rz = Float16(tuft.root.z)
        let rankH = Float16(tuft.rank)
        let fx = tuft.facing.x, fz = tuft.facing.y
        let n = simd_normalize(TurfVector(-fx * 0.45, 0.88, -fz * 0.45))
        let nx = packNorm(n.x), ny = packNorm(n.y), nz = packNorm(n.z)
        let bCol = tuft.baseColor * 0.74
        let tCol = tuft.tipColor * 1.24
        let br = packColor(bCol.x), bg = packColor(bCol.y), bb = packColor(bCol.z)
        let tr = packColor(tCol.x), tg = packColor(tCol.y), tb = packColor(tCol.z)
        let bw = packWidth(tuft.width)
        let tx = Float16(fx * tuft.lean), ty = Float16(tuft.height), tz = Float16(fz * tuft.lean)
        ptr[outIdx] = TurfPackedVertex(px: 0, py: 0, pz: 0, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: br, g: bg, b: bb, w: bw, rank: rankH, side: Float16(-1.0), rootX: rx, rootZ: rz)
        ptr[outIdx + 1] = TurfPackedVertex(px: 0, py: 0, pz: 0, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: br, g: bg, b: bb, w: bw, rank: rankH, side: Float16(1.0), rootX: rx, rootZ: rz)
        ptr[outIdx + 2] = TurfPackedVertex(px: tx, py: ty, pz: tz, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: tr, g: tg, b: tb, w: 0, rank: rankH, side: Float16(2.0), rootX: rx, rootZ: rz)
        outIdx += 3
    }
    return (buffer, turfSources(buffer, vCount), shown)
}

private func turfBuildOverview(_ version: Int, _ scars: [TurfScar], _ pool: TurfBufferPool) -> TurfOverviewBuild {
    var tufts: [TurfTuft] = []
    tufts.reserveCapacity(10500)
    let step: Float = 2.1
    let minX = Float(Site.west) + 6, maxX = Float(Site.east) - 6
    let minZ = Float(Site.north) + 6, maxZ = Float(Site.south) - 4
    let cols = Int((maxX - minX) / step)
    let rows = Int((maxZ - minZ) / step)
    for j in 0..<rows {
        for i in 0..<cols {
            var rng = TurfRandom(i + 400, j + 400, 777)
            let x = minX + (Float(i) + rng.next()) * step
            let z = minZ + (Float(j) + rng.next()) * step
            let g = surveyGround(x, z)
            if g.slope > 0.62 || g.snow > 0.04 || g.scree > 0.58 || g.height > 42 || (g.height > 20 && g.snow > 0.01) || g.water > 0.44 || g.mud > 0.56 { continue }
            if Bedrock.weight(x, z) > 0.40 { continue }
            if turfNearWall(SIMD2(x, z), pad: 1.4) || turfInBuilding(SIMD2(x, z), pad: 0.8) || turfInsideFort(SIMD2(x, z)) || turfScarred(SIMD2(x, z), scars).gone { continue }
            let altKeep = 1 - turfStep(18, 40, g.height) * 0.82
            let patch = turfNoise(x * 0.18, z * 0.18)
            let chance = altKeep * (1 - g.mud * 0.72) * (1 - g.lane * 0.50) * (0.50 + 0.50 * patch)
            if rng.next() > chance { continue }
            let pal = turfPalette(x, z, g, 0.08, &rng)
            let isSedge = (g.water > 0.04 && g.water <= 0.44) || g.drain > 0.36
            let baseCol = (isSedge ? pal.sedge : pal.olive * (1 - pal.dry * 0.55) + pal.straw * (pal.dry * 0.55)) * 0.82
            let tipCol = (isSedge ? TurfVector(0.088, 0.084, 0.044) : pal.olive * (1 - pal.dry) + pal.straw * pal.dry) * 1.32
            let ang = rng.next() * 2 * .pi
            tufts.append(TurfTuft(
                rank: rng.next(),
                root: SIMD3<Float>(x, g.height - 0.02, z),
                facing: SIMD2(cos(ang), sin(ang)),
                height: (isSedge ? rng.range(0.32, 0.52) : rng.range(0.22, 0.40)) * (0.68 + 0.52 * altKeep),
                lean: rng.range(0.14, 0.30),
                width: rng.range(0.11, 0.19),
                baseColor: baseCol,
                tipColor: tipCol
            ))
            if tufts.count >= turfMaxOverview { break }
        }
        if tufts.count >= turfMaxOverview { break }
    }
    if tufts.isEmpty { return TurfOverviewBuild(version, nil, [], 0) }
    tufts.sort { $0.rank < $1.rank }
    let shown = min(tufts.count, turfMaxOverview)
    let vCount = shown * 3
    guard let buffer = pool.acquire(vCount * MemoryLayout<TurfPackedVertex>.stride) else { return TurfOverviewBuild(version, nil, [], 0) }
    let ptr = buffer.contents().bindMemory(to: TurfPackedVertex.self, capacity: vCount)
    var outIdx = 0
    for i in 0..<shown {
        let tuft = tufts[i]
        let rx = Float16(tuft.root.x), ry = Float16(tuft.root.y), rz = Float16(tuft.root.z)
        let rankH = Float16(tuft.rank)
        let fx = tuft.facing.x, fz = tuft.facing.y
        let n = simd_normalize(TurfVector(-fx * 0.4, 0.9, -fz * 0.4))
        let nx = packNorm(n.x), ny = packNorm(n.y), nz = packNorm(n.z)
        let br = packColor(tuft.baseColor.x), bg = packColor(tuft.baseColor.y), bb = packColor(tuft.baseColor.z)
        let tr = packColor(tuft.tipColor.x), tg = packColor(tuft.tipColor.y), tb = packColor(tuft.tipColor.z)
        let bw = packWidth(tuft.width)
        let tx = Float16(fx * tuft.lean), ty = Float16(tuft.height), tz = Float16(fz * tuft.lean)
        ptr[outIdx] = TurfPackedVertex(px: 0, py: 0, pz: 0, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: br, g: bg, b: bb, w: bw, rank: rankH, side: Float16(-1.0), rootX: rx, rootZ: rz)
        ptr[outIdx + 1] = TurfPackedVertex(px: 0, py: 0, pz: 0, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: br, g: bg, b: bb, w: bw, rank: rankH, side: Float16(1.0), rootX: rx, rootZ: rz)
        ptr[outIdx + 2] = TurfPackedVertex(px: tx, py: ty, pz: tz, pw: ry, nx: nx, ny: ny, nz: nz, nw: 0, r: tr, g: tg, b: tb, w: 0, rank: rankH, side: Float16(2.0), rootX: rx, rootZ: rz)
        outIdx += 3
    }
    return TurfOverviewBuild(version, buffer, turfSources(buffer, vCount), shown)
}

private func turfBuildStones(_ key: TurfKey, _ scars: [TurfScar], _ baseY: Float, _ pool: TurfBufferPool) -> (MTLBuffer?, [SCNGeometrySource], [Int]) {
    let chunkCenter = SIMD2(Float(key.x) * turfChunkSize + turfHalfChunk, Float(key.z) * turfChunkSize + turfHalfChunk)
    var items: [TurfStoneItem] = []
    items.reserveCapacity(120)
    let baseTx = key.x * turfChunkSubs
    let baseTz = key.z * turfChunkSubs
    let total = 24
    for dz in 0..<turfChunkSubs {
        let tz = baseTz + dz
        for dx in 0..<turfChunkSubs {
            let tx = baseTx + dx
            let corner = SIMD2(Float(tx), Float(tz)) * turfSubSize
            for i in 0..<total {
                var rng = TurfRandom(tx, tz, 9000 + i)
                let place = corner + SIMD2(rng.next(), rng.next()) * turfSubSize
                let g = surveyGround(place.x, place.y)
                if g.slope > 0.95 || g.water > 0.46 || g.snow > 0.12 || g.height > 44 || Bedrock.weight(place.x, place.y) > 0.45 { continue }
                if turfNearWall(place, pad: 0.4) || turfInBuilding(place, pad: 0.3) || turfScarred(place, scars).gone { continue }
                let chance = 0.16 + 0.55 * g.scree + 0.42 * g.mud * (1 - g.mud) * 2.2 + 0.25 * g.lane
                if rng.next() > chance { continue }
                let radius = 0.012 + 0.054 * pow(rng.next(), 3.1)
                let stretch = TurfVector(rng.range(0.75, 1.4), rng.range(0.42, 0.8), rng.range(0.7, 1.15))
                let turn = rng.next() * 2 * Float.pi, warm = rng.next()
                let tint = (TurfVector(0.115, 0.118, 0.125) * (1 - warm) + TurfVector(0.162, 0.132, 0.102) * warm) * rng.range(0.58, 1.15)
                items.append(TurfStoneItem(
                    rank: Float(i) / Float(total),
                    root: SIMD3<Float>(place.x - chunkCenter.x, g.height - baseY, place.y - chunkCenter.y),
                    radius: radius,
                    stretch: stretch,
                    turn: turn,
                    tint: tint,
                    seedA: tx,
                    seedB: tz,
                    seedC: 19000 + i
                ))
            }
        }
    }
    if items.isEmpty { return (nil, [], []) }
    items.sort { $0.rank < $1.rank }
    let shown = min(items.count, turfMaxStones)
    let vCount = shown * turfStoneVerts
    guard let buffer = pool.acquire(vCount * MemoryLayout<TurfPackedVertex>.stride) else { return (nil, [], []) }
    let ptr = buffer.contents().bindMemory(to: TurfPackedVertex.self, capacity: vCount)
    var points = [TurfVector](repeating: .zero, count: turfStoneVerts)
    var normals = [TurfVector](repeating: .zero, count: turfStoneVerts)
    var outIdx = 0
    for idx in 0..<shown {
        let item = items[idx]
        var rng = TurfRandom(item.seedA, item.seedB, item.seedC)
        let ct = cos(item.turn), st = sin(item.turn)
        let scale = item.stretch * item.radius
        var pi = 0
        for ring in 0..<2 {
            let lift: Float = ring == 0 ? -0.10 : 0.62
            let girth: Float = ring == 0 ? 1.0 : 0.74
            for k in 0..<turfStoneAround {
                let a = (Float(k) + rng.range(-0.26, 0.26)) / Float(turfStoneAround) * 2 * .pi
                let lump = girth * rng.range(0.80, 1.15)
                let p = TurfVector(cos(a) * lump, lift + rng.range(-0.08, 0.08), sin(a) * lump) * scale
                points[pi] = TurfVector(p.x * ct - p.z * st, p.y, p.x * st + p.z * ct)
                normals[pi] = .zero
                pi += 1
            }
        }
        points[pi] = TurfVector(rng.range(-0.15, 0.15), rng.range(0.88, 1.0), rng.range(-0.15, 0.15)) * scale
        normals[pi] = .zero
        let cap = turfStoneAround * 2
        for k in 0..<turfStoneAround {
            let a = k, b = (k + 1) % turfStoneAround
            let a1 = a + turfStoneAround, b1 = b + turfStoneAround
            let n0 = simd_cross(points[a1] - points[a], points[b1] - points[a])
            normals[a] += n0; normals[a1] += n0; normals[b1] += n0
            let n1 = simd_cross(points[b1] - points[a], points[b] - points[a])
            normals[a] += n1; normals[b1] += n1; normals[b] += n1
            let n2 = simd_cross(points[cap] - points[a1], points[b1] - points[a1])
            normals[a1] += n2; normals[cap] += n2; normals[b1] += n2
        }
        let rx = Float16(item.root.x), ry = Float16(item.root.y), rz = Float16(item.root.z), rankH = Float16(item.rank)
        let darkTint = item.tint * 0.42
        for k in 0..<turfStoneVerts {
            let p = points[k]
            let nl = simd_length(normals[k])
            let n = nl > 1e-12 ? normals[k] / nl : TurfVector(0, 1, 0)
            let c = k < turfStoneAround ? darkTint : item.tint
            ptr[outIdx] = TurfPackedVertex(
                px: Float16(p.x), py: Float16(p.y), pz: Float16(p.z), pw: ry,
                nx: packNorm(n.x), ny: packNorm(n.y), nz: packNorm(n.z), nw: 0,
                r: packColor(c.x), g: packColor(c.y), b: packColor(c.z), w: 255,
                rank: rankH, side: Float16(1), rootX: rx, rootZ: rz
            )
            outIdx += 1
        }
    }
    let slice = items.prefix(shown)
    let counts = turfStoneRanks.map { slice.partitioningCount($0) }
    return (buffer, turfSources(buffer, vCount), counts)
}

@inline(__always)
private func turfPointOccluded(_ eye: SIMD3<Float>, _ target: SIMD3<Float>) -> Bool {
    let ex = eye.x, ey = eye.y, ez = eye.z
    let dx = target.x - ex, dy = target.y - ey, dz = target.z - ez
    let horizSq = dx * dx + dz * dz
    if horizSq < 64 { return false }
    let rMinX = min(ex, target.x), rMaxX = max(ex, target.x)
    let rMinZ = min(ez, target.z), rMaxZ = max(ez, target.z)
    for w in TurfSiteData.walls {
        if rMaxX < w.minX || rMinX > w.maxX || rMaxZ < w.minZ || rMinZ > w.maxZ { continue }
        let wx = w.b.x - w.a.x, wz = w.b.y - w.a.y
        let denom = dx * wz - dz * wx
        if abs(denom) < 1e-5 { continue }
        let qx = w.a.x - ex, qz = w.a.y - ez
        let t = (qx * wz - qz * wx) / denom
        if t <= 0.03 || t >= 0.96 { continue }
        let u = (qx * dz - qz * dx) / denom
        if u < -0.02 || u > 1.02 { continue }
        if ey + dy * t < w.topY { return true }
    }
    if horizSq > 484 {
        let p1x = ex + dx * 0.38, p1z = ez + dz * 0.38
        if groundHeight(p1x, p1z) > ey + dy * 0.38 + 1.45 { return true }
        let p2x = ex + dx * 0.68, p2z = ez + dz * 0.68
        if groundHeight(p2x, p2z) > ey + dy * 0.68 + 1.45 { return true }
    }
    return false
}

final class Understory {
    private weak var rootNode: SCNNode?
    private weak var cameraNode: SCNNode?
    private let anchor = SCNNode()
    private let overviewNode = SCNNode()
    private let grassMaterial = SCNMaterial()
    private let tuftMaterial = SCNMaterial()
    private let overviewMaterial = SCNMaterial()
    private let stoneMaterial = SCNMaterial()
    private let sharedIndices = TurfSharedIndices()
    private let pool = TurfBufferPool(MTLCreateSystemDefaultDevice())
    private let worker = DispatchQueue(label: "vesper.understory", qos: .userInitiated, attributes: .concurrent)
    private let workerLimit = DispatchSemaphore(value: 3)
    private let inbox = TurfInbox()
    private var chunks: [TurfKey: TurfChunk] = [:]
    private var heightCache: [TurfKey: Float] = [:]
    private var scars: [TurfScar] = []
    private var activeKeys: [TurfKey] = []
    private var wanted: [(Float, TurfKey, Bool)] = []
    private var retired: [(Int, MTLBuffer)] = []
    private var overviewBuild: TurfOverviewBuild?
    private var overviewVersion = 0
    private var overviewRequested = -1
    private var overviewFlying = false
    private var flying = 0
    private var tick = 0
    private var lastPos = SIMD3<Double>(repeating: .infinity)
    private var lastCamPos = SIMD3<Float>(repeating: .infinity)
    private var lastCamFwd = SIMD3<Float>(repeating: .infinity)
    private var lastFocus = SIMD2<Float>.zero
    private var lastRadius: Float = 16
    private var lastBaseDensity: Float = 1
    private var lastFocalPx: Float = 2205.6
    private var lastAirPacked = SIMD4<Float>(repeating: .infinity)
    private var lastAirTravel = SIMD2<Float>(repeating: .infinity)
    private var dirty = true
    private var appliedQuality: Double = 1.0

    var quality: Double = 1.0 {
        didSet {
            let clamped = min(1, max(0, quality))
            if clamped != quality {
                quality = clamped
                return
            }
            if abs(clamped - appliedQuality) > 0.0005 {
                appliedQuality = clamped
                dirty = true
                applyUniforms(lastFocus, lastRadius, lastBaseDensity, lastFocalPx)
            }
        }
    }

    init(root: SCNNode) {
        rootNode = root
        anchor.name = "Understory"
        overviewNode.name = "UnderstoryOverview"
        overviewNode.castsShadow = false
        overviewNode.isHidden = true

        for mat in [grassMaterial, tuftMaterial, overviewMaterial] {
            mat.lightingModel = .physicallyBased
            mat.isDoubleSided = true
            mat.blendMode = .replace
            mat.writesToDepthBuffer = true
            mat.readsFromDepthBuffer = true
            mat.transparency = 1.0
        }
        grassMaterial.shaderModifiers = [.geometry: turfBladeGeometry, .surface: turfSurface]
        tuftMaterial.shaderModifiers = [.geometry: turfTuftGeometry, .surface: turfSurface]
        overviewMaterial.shaderModifiers = [.geometry: turfOverviewGeometry, .surface: turfSurface]

        stoneMaterial.lightingModel = .physicallyBased
        stoneMaterial.blendMode = .replace
        stoneMaterial.writesToDepthBuffer = true
        stoneMaterial.readsFromDepthBuffer = true
        stoneMaterial.transparency = 1.0
        stoneMaterial.shaderModifiers = [.geometry: rubbleGeometry, .surface: rubbleSurface]

        [grassMaterial, tuftMaterial, overviewMaterial, stoneMaterial].forEach { FlameField.shared.adopt($0) }
        applyUniforms(.zero, 16, 1, 2205.6)
        syncAir()
        anchor.addChildNode(overviewNode)
        attachWarmNodes()
        root.addChildNode(anchor)
        activeKeys.reserveCapacity(96)
        wanted.reserveCapacity(96)
        retired.reserveCapacity(32)
    }

    private func attachWarmNodes() {
        let stride = MemoryLayout<TurfPackedVertex>.stride
        guard let buffer = pool.acquire(3 * stride) else { return }
        let ptr = buffer.contents().bindMemory(to: TurfPackedVertex.self, capacity: 3)
        let zero = TurfPackedVertex(px: 0, py: 0, pz: 0, pw: 0, nx: 0, ny: 127, nz: 0, nw: 0, r: 128, g: 128, b: 128, w: 0, rank: 0, side: 1, rootX: 0, rootZ: 0)
        ptr[0] = zero
        ptr[1] = zero
        ptr[2] = zero
        let sources = turfSources(buffer, 3)
        let element = SCNGeometryElement(indices: [UInt16(0), UInt16(1), UInt16(2)], primitiveType: .triangles)
        for (idx, mat) in [grassMaterial, tuftMaterial, overviewMaterial, stoneMaterial].enumerated() {
            let geom = SCNGeometry(sources: sources, elements: [element])
            geom.materials = [mat]
            geom.boundingBox = (SCNVector3Zero, SCNVector3Zero)
            let node = SCNNode(geometry: geom)
            node.name = "UnderstoryWarm\(idx)"
            node.castsShadow = false
            node.isHidden = true
            anchor.addChildNode(node)
        }
    }

    private func applyUniforms(_ focus: SIMD2<Float>, _ radius: Float, _ baseDensity: Float, _ focalPx: Float) {
        lastFocus = focus
        lastRadius = radius
        lastBaseDensity = baseDensity
        lastFocalPx = focalPx
        let q = Float(appliedQuality)
        let qFade = turfStep(0.0, 0.12, q)
        let stoneFade = turfStep(0.04, 0.30, q)
        let effDensity = baseDensity * q
        anchor.isHidden = qFade <= 0.0001
        let widthComp = min(1.85, 1.0 / max(0.08, baseDensity).squareRoot())
        let place = NSValue(scnVector4: SCNVector4(CGFloat(focus.x), CGFloat(focus.y), CGFloat(radius), CGFloat(widthComp)))
        let lens = NSValue(scnVector4: SCNVector4(CGFloat(focalPx), CGFloat(q), 0, 0))
        grassMaterial.setValue(place, forKey: "turfFocus")
        grassMaterial.setValue(lens, forKey: "turfLens")
        grassMaterial.setValue(NSNumber(value: qFade), forKey: "turfFade")
        grassMaterial.setValue(NSNumber(value: effDensity), forKey: "turfDensity")
        tuftMaterial.setValue(place, forKey: "turfFocus")
        tuftMaterial.setValue(lens, forKey: "turfLens")
        tuftMaterial.setValue(NSNumber(value: qFade), forKey: "turfFade")
        tuftMaterial.setValue(NSNumber(value: q), forKey: "turfDensity")
        overviewMaterial.setValue(lens, forKey: "turfLens")
        overviewMaterial.setValue(NSNumber(value: qFade), forKey: "turfFade")
        overviewMaterial.setValue(NSNumber(value: q), forKey: "turfDensity")
        stoneMaterial.setValue(lens, forKey: "turfLens")
        stoneMaterial.setValue(NSNumber(value: stoneFade), forKey: "turfFade")
    }

    private func findCamera() -> SCNNode? {
        if let cam = cameraNode, cam.camera != nil, cam.parent != nil { return cam }
        guard var top = rootNode else { return nil }
        while let parent = top.parent { top = parent }
        for child in top.childNodes {
            if child.camera != nil {
                cameraNode = child
                return child
            }
        }
        return nil
    }

    private func buildFrustum(_ focus: SIMD2<Float>, _ distance: Double) -> TurfFrustum {
        let defaultFocal: Float = 2205.6
        let invalid = TurfFrustum(
            p0: TurfPlane(n: .zero, d: 1), p1: TurfPlane(n: .zero, d: 1),
            p2: TurfPlane(n: .zero, d: 1), p3: TurfPlane(n: .zero, d: 1),
            p4: TurfPlane(n: .zero, d: 1), eye: SIMD3(focus.x, Float(distance) * 0.5, focus.y + Float(distance) * 0.86),
            focalPx: defaultFocal, valid: false
        )
        guard let camNode = findCamera(), let cam = camNode.camera else { return invalid }
        let m = camNode.simdWorldTransform
        let eye = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        let right = simd_normalize(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z))
        let up = simd_normalize(SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z))
        let fwd = simd_normalize(SIMD3(-m.columns.2.x, -m.columns.2.y, -m.columns.2.z))
        let focusY = groundHeight(focus.x, focus.y) + 0.5
        let toFocus = SIMD3(focus.x, focusY, focus.y) - eye
        if simd_length_squared(toFocus) < 0.1 || simd_dot(fwd, toFocus) <= 0 { return invalid }
        let vFovRad = max(0.15, Float(cam.fieldOfView) * .pi / 180)
        let rawTanV = tan(vFovRad * 0.5)
        let focalPx = 1964.0 / (2.0 * rawTanV)
        let tanV = rawTanV * 1.10
        let tanH = tanV * 1.78
        let nearZ = max(0.1, Float(cam.zNear) - 0.5)
        let pNear = TurfPlane(n: fwd, d: -simd_dot(fwd, eye + fwd * nearZ))
        let nLeft = simd_normalize(right + fwd * tanH)
        let pLeft = TurfPlane(n: nLeft, d: -simd_dot(nLeft, eye))
        let nRight = simd_normalize(-right + fwd * tanH)
        let pRight = TurfPlane(n: nRight, d: -simd_dot(nRight, eye))
        let nBottom = simd_normalize(up + fwd * tanV)
        let pBottom = TurfPlane(n: nBottom, d: -simd_dot(nBottom, eye))
        let nTop = simd_normalize(-up + fwd * tanV)
        let pTop = TurfPlane(n: nTop, d: -simd_dot(nTop, eye))
        return TurfFrustum(p0: pNear, p1: pLeft, p2: pRight, p3: pBottom, p4: pTop, eye: eye, focalPx: focalPx, valid: true)
    }

    private func flushRetired() {
        var keep = 0
        for i in 0..<retired.count {
            if tick >= retired[i].0 {
                pool.release(retired[i].1)
            } else {
                if keep != i { retired[keep] = retired[i] }
                keep += 1
            }
        }
        if keep < retired.count { retired.removeSubrange(keep..<retired.count) }
    }

    private func retireBuild(_ build: TurfBuild) {
        let readyTick = tick + 4
        if let gb = build.grassBuffer { retired.append((readyTick, gb)) }
        if let tb = build.tuftBuffer { retired.append((readyTick, tb)) }
        if let sb = build.stoneBuffer { retired.append((readyTick, sb)) }
    }

    private func grassGeometry(_ build: TurfBuild, _ detail: Int, _ rankIdx: Int) -> SCNGeometry? {
        guard !build.grassSources.isEmpty else { return nil }
        let slot = detail * turfRankSteps.count + rankIdx
        if let cached = build.grassCache[slot] { return cached }
        let count = build.grassCounts[rankIdx]
        if count <= 0 { return nil }
        let triCount = count * turfDetailTris[detail]
        let element = SCNGeometryElement(
            data: sharedIndices.grassData(detail).prefix(triCount * 6),
            primitiveType: .triangles,
            primitiveCount: triCount,
            bytesPerIndex: 2
        )
        let mesh = SCNGeometry(sources: build.grassSources, elements: [element])
        mesh.materials = [grassMaterial]
        mesh.boundingBox = (
            min: SCNVector3(-turfHalfChunk - 0.6, build.minY - build.baseY - 0.2, -turfHalfChunk - 0.6),
            max: SCNVector3(turfHalfChunk + 0.6, build.maxY - build.baseY + 0.8, turfHalfChunk + 0.6)
        )
        build.grassCache[slot] = mesh
        return mesh
    }

    private func tuftGeometry(_ build: TurfBuild) -> SCNGeometry? {
        guard !build.tuftSources.isEmpty, build.tuftCount > 0 else { return nil }
        if let cached = build.tuftGeometry { return cached }
        let element = SCNGeometryElement(
            data: sharedIndices.tufts.prefix(build.tuftCount * 6),
            primitiveType: .triangles,
            primitiveCount: build.tuftCount,
            bytesPerIndex: 2
        )
        let mesh = SCNGeometry(sources: build.tuftSources, elements: [element])
        mesh.materials = [tuftMaterial]
        mesh.boundingBox = (
            min: SCNVector3(-turfHalfChunk - 0.6, build.minY - build.baseY - 0.2, -turfHalfChunk - 0.6),
            max: SCNVector3(turfHalfChunk + 0.6, build.maxY - build.baseY + 0.8, turfHalfChunk + 0.6)
        )
        build.tuftGeometry = mesh
        return mesh
    }

    private func stoneGeometry(_ build: TurfBuild, _ stoneIdx: Int) -> SCNGeometry? {
        guard !build.stoneSources.isEmpty, stoneIdx < build.stoneCounts.count else { return nil }
        if let cached = build.stoneCache[stoneIdx] { return cached }
        let count = build.stoneCounts[stoneIdx]
        if count <= 0 { return nil }
        let triCount = count * turfStoneTris
        let element = SCNGeometryElement(
            data: sharedIndices.stones.prefix(triCount * 6),
            primitiveType: .triangles,
            primitiveCount: triCount,
            bytesPerIndex: 2
        )
        let mesh = SCNGeometry(sources: build.stoneSources, elements: [element])
        mesh.materials = [stoneMaterial]
        mesh.boundingBox = (
            min: SCNVector3(-turfHalfChunk - 0.2, build.minY - build.baseY - 0.1, -turfHalfChunk - 0.2),
            max: SCNVector3(turfHalfChunk + 0.2, build.maxY - build.baseY + 0.2, turfHalfChunk + 0.2)
        )
        build.stoneCache[stoneIdx] = mesh
        return mesh
    }

    private func chunkOccluded(_ eye: SIMD3<Float>, _ cx: Float, _ cz: Float, _ topY: Float) -> Bool {
        let half = turfHalfChunk * 0.72
        if !turfPointOccluded(eye, SIMD3(cx, topY, cz)) { return false }
        let toCam = SIMD2(eye.x - cx, eye.z - cz)
        let len = max(0.01, simd_length(toCam))
        let perp = SIMD2(-toCam.y / len, toCam.x / len) * half
        if !turfPointOccluded(eye, SIMD3(cx + perp.x, topY, cz + perp.y)) { return false }
        if !turfPointOccluded(eye, SIMD3(cx - perp.x, topY, cz - perp.y)) { return false }
        return true
    }

    private func requestOverview() {
        overviewRequested = overviewVersion
        overviewFlying = true
        let version = overviewVersion
        let localScars = scars
        let inbox = inbox
        let pool = pool
        let limit = workerLimit
        worker.async {
            limit.wait()
            defer { limit.signal() }
            inbox.setOverview(turfBuildOverview(version, localScars, pool))
        }
    }

    private func syncAir() {
        let st = Air.shared.state
        let packed = st.packed
        let travel = st.travel
        if packed == lastAirPacked && travel == lastAirTravel { return }
        lastAirPacked = packed
        lastAirTravel = travel
        let sVal = NSValue(scnVector4: SCNVector4(CGFloat(packed.x), CGFloat(packed.y), CGFloat(packed.z), CGFloat(packed.w)))
        let tVal = NSValue(scnVector4: SCNVector4(CGFloat(travel.x), CGFloat(travel.y), 0, 0))
        grassMaterial.setValue(sVal, forKey: "airState")
        grassMaterial.setValue(tVal, forKey: "airTravel")
        tuftMaterial.setValue(sVal, forKey: "airState")
        tuftMaterial.setValue(tVal, forKey: "airTravel")
        overviewMaterial.setValue(sVal, forKey: "airState")
        overviewMaterial.setValue(tVal, forKey: "airTravel")
    }

    func update(x: Double, z: Double, distance: Double) {
        syncAir()
        let now = SIMD3(x, z, distance)
        let cam = findCamera()
        let camPos = cam.map { SIMD3($0.simdWorldTransform.columns.3.x, $0.simdWorldTransform.columns.3.y, $0.simdWorldTransform.columns.3.z) } ?? .zero
        let camFwd = cam.map { SIMD3(-$0.simdWorldTransform.columns.2.x, -$0.simdWorldTransform.columns.2.y, -$0.simdWorldTransform.columns.2.z) } ?? .zero
        let camMoved = cam != nil && (simd_distance_squared(camPos, lastCamPos) > 0.0004 || simd_distance_squared(camFwd, lastCamFwd) > 0.00005)
        if !dirty && flying == 0 && !overviewFlying && retired.isEmpty && !camMoved && simd_distance(now, lastPos) < 0.004 { return }
        lastPos = now
        lastCamPos = camPos
        lastCamFwd = camFwd
        dirty = false
        tick += 1
        flushRetired()

        let focus = SIMD2(Float(x), Float(z))
        let frustum = buildFrustum(focus, distance)
        let bladeMaxDist = frustum.focalPx / 104.0
        let tuftMaxDist = min(105.0, frustum.focalPx / 20.0)
        let radius = min(24.0, max(12.0, Float(distance)))
        let baseDensity = min(1.0, 156.0 / (radius * radius))
        applyUniforms(focus, radius, baseDensity, frustum.focalPx)

        if let ov = inbox.takeOverview() {
            overviewFlying = false
            if ov.version == overviewVersion {
                if let old = overviewBuild, let oldBuf = old.buffer {
                    overviewNode.geometry = nil
                    retired.append((tick + 4, oldBuf))
                }
                overviewBuild = ov
                if ov.count > 0 && !ov.sources.isEmpty {
                    let el = SCNGeometryElement(data: sharedIndices.overview.prefix(ov.count * 12), primitiveType: .triangles, primitiveCount: ov.count, bytesPerIndex: 4)
                    let mesh = SCNGeometry(sources: ov.sources, elements: [el])
                    mesh.materials = [overviewMaterial]
                    mesh.boundingBox = (min: SCNVector3(Float(Site.west), -12, Float(Site.north)), max: SCNVector3(Float(Site.east), 65, Float(Site.south)))
                    overviewNode.geometry = mesh
                } else {
                    overviewNode.geometry = nil
                }
            } else if let buf = ov.buffer {
                retired.append((tick + 4, buf))
            }
        }

        var landed = 0
        while landed < 2, let build = inbox.pop() {
            flying -= 1
            landed += 1
            guard let chunk = chunks[build.key], chunk.version == build.version else {
                retireBuild(build)
                continue
            }
            if let old = chunk.build {
                if old.hasBlades && !build.hasBlades {
                    retireBuild(build)
                    continue
                }
                chunk.grass.geometry = nil
                chunk.tufts.geometry = nil
                chunk.stones.geometry = nil
                retireBuild(old)
            }
            chunk.build = build
            chunk.baseY = build.baseY
            chunk.minY = build.minY
            chunk.maxY = build.maxY
            chunk.node.simdPosition = SIMD3(Float(build.key.x) * turfChunkSize + turfHalfChunk, build.baseY, Float(build.key.z) * turfChunkSize + turfHalfChunk)
            chunk.grassLevel = -1
            chunk.grassDetail = -1
            chunk.stoneLevel = -1
            chunk.tuftsAttached = false
        }

        if appliedQuality <= 0.001 {
            if flying > 0 || !retired.isEmpty { dirty = true }
            return
        }

        let focusEyeDist = frustum.valid ? simd_distance(frustum.eye, SIMD3(focus.x, groundHeight(focus.x, focus.y), focus.y)) : Float(distance)
        let focusPxPerM = frustum.focalPx / max(1.0, focusEyeDist)
        let needOverview = focusPxPerM < 44.0 || distance > 48.0
        overviewNode.isHidden = !needOverview
        if needOverview && overviewRequested != overviewVersion {
            requestOverview()
            dirty = true
        }

        let needChunks = focusPxPerM > 18.0 && distance < 98.0
        if !needChunks {
            for idx in 0..<activeKeys.count {
                chunks[activeKeys[idx]]?.node.isHidden = true
            }
            activeKeys.removeAll(keepingCapacity: true)
            if flying > 0 || !retired.isEmpty { dirty = true }
            return
        }

        let effDensity = baseDensity * Float(appliedQuality)
        let searchRadius = min(max(tuftMaxDist * 0.56, bladeMaxDist + 7.0), 56.0)
        let searchCenter = frustum.valid ? SIMD2(focus.x * 0.65 + frustum.eye.x * 0.35, focus.y * 0.65 + frustum.eye.z * 0.35) : focus
        let low = ((searchCenter - searchRadius) / turfChunkSize).rounded(.down)
        let high = ((searchCenter + searchRadius) / turfChunkSize).rounded(.down)
        let minJ = max(turfMinChunkZ, Int(low.y)), maxJ = min(turfMaxChunkZ, Int(high.y))
        let minI = max(turfMinChunkX, Int(low.x)), maxI = min(turfMaxChunkX, Int(high.x))
        wanted.removeAll(keepingCapacity: true)
        let visHalfBase = SIMD3<Float>(turfHalfChunk + 1.2, 2.2, turfHalfChunk + 1.2)
        let preHalfBase = SIMD3<Float>(turfHalfChunk + 6.0, 3.0, turfHalfChunk + 6.0)
        let eyeXZ = SIMD2(frustum.eye.x, frustum.eye.z)

        if minJ <= maxJ && minI <= maxI {
            for j in minJ...maxJ {
                let z0 = Float(j) * turfChunkSize
                let z1 = z0 + turfChunkSize
                let cz = z0 + turfHalfChunk
                for i in minI...maxI {
                    let x0 = Float(i) * turfChunkSize
                    let x1 = x0 + turfChunkSize
                    let cx = x0 + turfHalfChunk
                    let near = SIMD2(x0, z0), far = SIMD2(x1, z1)
                    let eyeClosestXZ = simd_clamp(eyeXZ, near, far)
                    let eyeDistXZ = simd_distance(eyeXZ, eyeClosestXZ)
                    if eyeDistXZ > tuftMaxDist { continue }

                    let key = TurfKey(x: i, z: j)
                    let existing = chunks[key]
                    let approxY: Float
                    if let ex = existing {
                        approxY = ex.baseY
                    } else if let cachedY = heightCache[key] {
                        approxY = cachedY
                    } else {
                        let y = groundHeight(cx, cz)
                        heightCache[key] = y
                        approxY = y
                    }
                    let halfY = existing.map { max(1.6, ($0.maxY - $0.minY) * 0.5 + 1.2) } ?? 2.6
                    let eyeMinDist = hypot(eyeDistXZ, max(0, abs(frustum.eye.y - approxY) - halfY))
                    if eyeMinDist > tuftMaxDist { continue }

                    let boxCenter = SIMD3<Float>(cx, approxY + 0.3, cz)
                    let visHalf = SIMD3<Float>(visHalfBase.x, halfY, visHalfBase.z)
                    let inVis = frustum.intersects(boxCenter, visHalf)
                    let wantBladesNow = eyeMinDist < bladeMaxDist + 4.0
                    let inPrefetch = inVis || (wantBladesNow && frustum.intersects(boxCenter, SIMD3<Float>(preHalfBase.x, halfY + 1.0, preHalfBase.z)))
                    if !inPrefetch { continue }

                    if inVis && frustum.valid && eyeMinDist > 16.0 {
                        let topY = (existing?.maxY ?? (approxY + 1.0)) + 0.85
                        if chunkOccluded(frustum.eye, cx, cz, topY) { continue }
                    }

                    let chunk = existing ?? makeChunk(key, approxY)
                    chunk.used = tick
                    let needsBuild = chunk.requestedVersion != chunk.version || (wantBladesNow && !chunk.requestedBlades)
                    if needsBuild {
                        let prio = (inVis ? eyeMinDist : eyeMinDist + 24.0) * (wantBladesNow ? 0.8 : 1.3)
                        wanted.append((prio, key, wantBladesNow))
                    }
                    if !inVis { continue }

                    if chunk.node.isHidden {
                        activeKeys.append(key)
                    }
                    chunk.visibleStamp = tick
                    chunk.node.isHidden = false
                    guard let build = chunk.build else { continue }

                    let maxPxPerM = frustum.focalPx / max(1.0, eyeMinDist)
                    let farCornerXZ = SIMD2(abs(frustum.eye.x - x0) > abs(frustum.eye.x - x1) ? x0 : x1, abs(frustum.eye.z - z0) > abs(frustum.eye.z - z1) ? z0 : z1)
                    let eyeMaxDist = hypot(simd_distance(eyeXZ, farCornerXZ), abs(frustum.eye.y - approxY))
                    let minPxPerM = frustum.focalPx / max(1.0, eyeMaxDist)

                    let showBlades = build.hasBlades && maxPxPerM >= 104.0
                    if showBlades {
                        let prevD = chunk.grassDetail
                        let detail: Int
                        if prevD == 0 {
                            detail = maxPxPerM < 186.0 ? (maxPxPerM < 136.0 ? 2 : 1) : 0
                        } else if prevD == 1 {
                            detail = maxPxPerM > 210.0 ? 0 : (maxPxPerM < 136.0 ? 2 : 1)
                        } else if prevD == 2 {
                            detail = maxPxPerM > 210.0 ? 0 : (maxPxPerM > 150.0 ? 1 : 2)
                        } else {
                            detail = maxPxPerM > 196.0 ? 0 : (maxPxPerM > 142.0 ? 1 : 2)
                        }
                        chunk.grassDetail = detail
                        let lodThin = 0.72 + 0.28 * turfStep(114, 196, maxPxPerM)
                        let keep = effDensity * lodThin * turfStep(102, 142, maxPxPerM)
                        var rankIdx = 0
                        for r in 0..<turfRankSteps.count {
                            if turfRankSteps[r] >= keep { rankIdx = r } else { break }
                        }
                        let level = detail * turfRankSteps.count + rankIdx
                        if level != chunk.grassLevel {
                            chunk.grassLevel = level
                            chunk.grass.geometry = grassGeometry(build, detail, rankIdx)
                        }
                    } else if chunk.grassLevel != -2 {
                        chunk.grassLevel = -2
                        chunk.grassDetail = -1
                        chunk.grass.geometry = nil
                    }

                    let showTufts = minPxPerM <= 144.0 && maxPxPerM >= 20.0
                    if showTufts {
                        if !chunk.tuftsAttached {
                            chunk.tuftsAttached = true
                            chunk.tufts.geometry = tuftGeometry(build)
                        }
                    } else if chunk.tuftsAttached {
                        chunk.tuftsAttached = false
                        chunk.tufts.geometry = nil
                    }

                    let showStones = build.hasBlades && maxPxPerM >= 96.0 && appliedQuality >= 0.05
                    let stone: Int
                    if !showStones {
                        stone = 3
                    } else {
                        let stoneKeep = turfStep(96, 144, maxPxPerM)
                        stone = stoneKeep < 0.34 ? 2 : stoneKeep < 0.67 ? 1 : 0
                    }
                    if stone != chunk.stoneLevel {
                        chunk.stoneLevel = stone
                        chunk.stones.geometry = stone == 3 ? nil : stoneGeometry(build, stone)
                    }
                }
            }
        }

        var writeIdx = 0
        for idx in 0..<activeKeys.count {
            let key = activeKeys[idx]
            if let chunk = chunks[key], chunk.visibleStamp == tick {
                if writeIdx != idx { activeKeys[writeIdx] = key }
                writeIdx += 1
            } else if let chunk = chunks[key] {
                chunk.node.isHidden = true
            }
        }
        if writeIdx < activeKeys.count { activeKeys.removeSubrange(writeIdx..<activeKeys.count) }

        if flying < 4 && !wanted.isEmpty {
            wanted.sort { $0.0 < $1.0 }
            let budget = min(2, min(4 - flying, wanted.count))
            for idx in 0..<budget { request(wanted[idx].1, wantBlades: wanted[idx].2) }
        }
        if !wanted.isEmpty || flying > 0 || !retired.isEmpty { dirty = true }

        if chunks.count > 72 {
            var evictKey: TurfKey?
            var oldest = Int.max
            for (key, chunk) in chunks {
                if chunk.visibleStamp != tick && chunk.requestedVersion == chunk.version && chunk.build?.version == chunk.version && chunk.used < oldest {
                    oldest = chunk.used
                    evictKey = key
                }
            }
            if let key = evictKey, let chunk = chunks.removeValue(forKey: key) {
                chunk.grass.geometry = nil
                chunk.tufts.geometry = nil
                chunk.stones.geometry = nil
                chunk.node.removeFromParentNode()
                if let old = chunk.build { retireBuild(old) }
                dirty = true
            }
        }
    }

    private func makeChunk(_ key: TurfKey, _ approxY: Float) -> TurfChunk {
        let chunk = TurfChunk()
        chunk.baseY = approxY
        chunk.minY = approxY - 0.5
        chunk.maxY = approxY + 1.0
        chunk.node.simdPosition = SIMD3(Float(key.x) * turfChunkSize + turfHalfChunk, approxY, Float(key.z) * turfChunkSize + turfHalfChunk)
        chunk.node.isHidden = true
        chunk.grass.castsShadow = false
        chunk.tufts.castsShadow = false
        chunk.stones.castsShadow = false
        chunk.node.addChildNode(chunk.grass)
        chunk.node.addChildNode(chunk.tufts)
        chunk.node.addChildNode(chunk.stones)
        anchor.addChildNode(chunk.node)
        chunks[key] = chunk
        return chunk
    }

    private func touches(_ scar: TurfScar, _ key: TurfKey) -> Bool {
        let near = SIMD2(Float(key.x), Float(key.z)) * turfChunkSize
        return simd_distance(scar.center, simd_clamp(scar.center, near, near + turfChunkSize)) < scar.radius * 1.85 + 0.3
    }

    private func request(_ key: TurfKey, wantBlades: Bool) {
        guard let chunk = chunks[key] else { return }
        chunk.requestedVersion = chunk.version
        if wantBlades { chunk.requestedBlades = true }
        let buildBlades = chunk.requestedBlades
        flying += 1
        let version = chunk.version
        let local = scars.filter { touches($0, key) }
        let inbox = inbox
        let pool = pool
        let limit = workerLimit
        worker.async {
            limit.wait()
            defer { limit.signal() }
            let elev = turfChunkElevation(key)
            let (blades, tufts, loY, hiY) = turfCollectChunk(key, local, buildBlades, elev.baseY)
            let (gb, gs, gc) = buildBlades ? turfBuildGrass(blades, pool) : (nil, [], [])
            let (tb, ts, tc) = turfBuildTufts(tufts, pool)
            let (sb, ss, sc) = buildBlades ? turfBuildStones(key, local, elev.baseY, pool) : (nil, [], [])
            inbox.push(TurfBuild(key, version, buildBlades, elev.baseY, min(elev.minY, loY), max(elev.maxY, hiY), gb, gs, gc, tb, ts, tc, sb, ss, sc))
        }
    }

    func scar(x: Double, z: Double, radius: Double) {
        guard radius > 0 else { return }
        let scar = TurfScar(center: SIMD2(Float(x), Float(z)), radius: Float(radius))
        scars.append(scar)
        for (key, chunk) in chunks where touches(scar, key) { chunk.version += 1 }
        overviewVersion += 1
        dirty = true
    }

    func reset() {
        for (key, chunk) in chunks where scars.contains(where: { touches($0, key) }) { chunk.version += 1 }
        if !scars.isEmpty { overviewVersion += 1 }
        scars = []
        dirty = true
    }
}
