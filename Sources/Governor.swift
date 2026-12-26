import Cocoa
import Darwin.Mach
import Metal
import QuartzCore
import SceneKit
import os
import simd

protocol QualityScalable: AnyObject {
    var quality: Double { get set }
}

extension Storm: QualityScalable {}
extension Atmosphere: QualityScalable {}
extension Understory: QualityScalable {}
extension CloudView: QualityScalable {}

enum UpdateKind {
    case animation
    case shadow
    case particle
}

struct DetailLevel: Equatable {
    let level: Int
    let nextLevel: Int
    let blend: Float
    let pixelsPerMeter: Float
}

struct DetailState: Equatable {
    var level: Int = 0
    var target: Int = 0
    var blend: Float = 0
    var initialized: Bool = false
}

struct RegionHandle: Hashable {
    let rawValue: Int
}

struct LoaderStats: Equatable {
    let registeredCount: Int
    let installedCount: Int
    let inFlightCount: Int
    let peakConcurrency: Int
    let buildCount: Int
    let repeatBuildCount: Int
    let evictionCount: Int
    let residentBytes: Int
    let footprintBytes: Int
    let lastInstallSliceMs: Double
    let worstInstallSliceMs: Double
}

struct WallBarrier {
    let a: SIMD2<Float>
    let b: SIMD2<Float>
    let ab: SIMD2<Float>
    let lengthSq: Float
    let length: Float
    let topY: Float
    let gateStart: Int
    let gateCount: Int
    let trimStart: Bool
    let trimEnd: Bool
}

struct GateCutout {
    let along: Float
    let halfWidth: Float
}

struct SiteZoneFast {
    let x: Float
    let z: Float
    let radiusScaled: Float
    let height: Float
}

enum SiteOccluder {
    private static let zones: [SiteZoneFast] = Site.zones.map {
        SiteZoneFast(
            x: Float($0.at.x),
            z: Float($0.at.z),
            radiusScaled: Float($0.radius * 0.7),
            height: Float($0.height)
        )
    }

    static func buildBarriers(course: Site.Course, gates: [Site.Gate], deck: (Site.Spot, Int) -> Double) -> ([WallBarrier], [GateCutout]) {
        var outWalls: [WallBarrier] = []
        var outCuts: [GateCutout] = []
        outWalls.reserveCapacity(course.legs.count)
        outCuts.reserveCapacity(gates.count)
        for (legIdx, leg) in course.legs.enumerated() {
            let a = SIMD2<Float>(Float(leg.from.x), Float(leg.from.z))
            let b = SIMD2<Float>(Float(leg.to.x), Float(leg.to.z))
            let ab = b - a
            let lenSq = max(1e-6, simd_length_squared(ab))
            let len = sqrt(lenSq)
            let mid = leg.point(0.5)
            let dA = Float(deck(leg.from, leg.wall))
            let dB = Float(deck(leg.to, leg.wall))
            let dM = Float(deck(mid, leg.wall))
            let top = min(dA, min(dB, dM)) - 0.75
            let start = outCuts.count
            for g in gates where g.id < course.gates.count && course.gates[g.id] == legIdx {
                if leg.gap(g.at) <= leg.thickness + 2.5 {
                    outCuts.append(GateCutout(along: Float(leg.share(g.at) * leg.length), halfWidth: Float(g.width) * 0.65))
                }
            }
            outWalls.append(WallBarrier(
                a: a, b: b, ab: ab, lengthSq: lenSq, length: len,
                topY: top, gateStart: start, gateCount: outCuts.count - start,
                trimStart: leg.first, trimEnd: leg.last
            ))
        }
        return (outWalls, outCuts)
    }

    static let (walls, cutouts): ([WallBarrier], [GateCutout]) = buildBarriers(
        course: Site.course,
        gates: Site.gates,
        deck: { Site.deck($0, on: $1) }
    )

    static func siteHeight(_ x: Float, _ z: Float) -> Float {
        var total: Float = 0
        var sum: Float = 0
        for i in 0..<zones.count {
            let zn = zones[i]
            let dx = x - zn.x
            let dz = z - zn.z
            let d = max(0, sqrt(dx * dx + dz * dz) - zn.radiusScaled)
            let u = d * 0.2
            let u2 = u * u
            let w = 1 / (1 + u2 * u2)
            total += w * zn.height
            sum += w
        }
        return total / max(sum, 1e-6)
    }

    static func occluded(eye: SIMD3<Float>, center: SIMD3<Float>, radius: Float) -> Bool {
        occluded(eye: eye, center: center, radius: radius, walls: walls, cutouts: cutouts)
    }

    static func occluded(
        eye: SIMD3<Float>,
        center: SIMD3<Float>,
        radius: Float,
        walls activeWalls: [WallBarrier],
        cutouts activeCutouts: [GateCutout]
    ) -> Bool {
        let delta = center - eye
        let distSq = simd_length_squared(delta)
        let r = max(0, radius)
        if distSq <= (r + 3.0) * (r + 3.0) { return false }

        let p0 = SIMD2<Float>(eye.x, eye.z)
        let p1 = SIMD2<Float>(center.x, center.z)
        let d2 = p1 - p0
        let horizLen = simd_length(d2)
        if horizLen < 2.0 { return false }
        let targetTopY = center.y + r

        for i in 0..<activeWalls.count {
            let w = activeWalls[i]
            let denom = d2.x * w.ab.y - d2.y * w.ab.x
            if abs(denom) < 1e-5 { continue }
            let qp = w.a - p0
            let t = (qp.x * w.ab.y - qp.y * w.ab.x) / denom
            if t <= 0.02 || t >= 0.98 { continue }
            let u = (qp.x * d2.y - qp.y * d2.x) / denom
            let along = u * w.length
            let edgeMargin = r + 0.75
            if w.trimStart ? (along <= edgeMargin) : (along < 0) { continue }
            if w.trimEnd ? (along >= w.length - edgeMargin) : (along > w.length) { continue }
            let rayY = eye.y + (targetTopY - eye.y) * t
            if rayY >= w.topY { continue }
            var nearGate = false
            let end = w.gateStart + w.gateCount
            var gIdx = w.gateStart
            while gIdx < end {
                let cut = activeCutouts[gIdx]
                if abs(along - cut.along) <= cut.halfWidth + r {
                    nearGate = true
                    break
                }
                gIdx += 1
            }
            if !nearGate { return true }
        }

        if horizLen > 24.0 {
            let steps = 6
            for s in 1...steps {
                let t = Float(s) / Float(steps + 1)
                let sx = p0.x + d2.x * t
                let sz = p0.y + d2.y * t
                let ridgeY = siteHeight(sx, sz) - 2.0
                let rayY = eye.y + (targetTopY - eye.y) * t
                if ridgeY > rayY { return true }
            }
        }
        return false
    }
}

struct DetailView {
    static let glideStart: Float = 0.85
    static let minimumScale: Float = 1180.0

    let eye: SIMD3<Float>
    let forward: SIMD3<Float>
    let right: SIMD3<Float>
    let up: SIMD3<Float>
    let velocity: SIMD3<Float>
    let drawableSize: SIMD2<Float>
    let zNear: Float
    let zFar: Float
    let tanHalfFovY: Float
    let tanHalfFovX: Float
    let focalPixels: Float
    let detailBias: Float
    let scale: Float
    let quality: Float
    let planeLeft: SIMD4<Float>
    let planeRight: SIMD4<Float>
    let planeBottom: SIMD4<Float>
    let planeTop: SIMD4<Float>
    let planeNear: SIMD4<Float>
    let planeFar: SIMD4<Float>

    static let fallback = DetailView(
        eye: SIMD3<Float>(0, 90, 80),
        forward: simd_normalize(SIMD3<Float>(0, -0.78, -0.62)),
        right: SIMD3<Float>(1, 0, 0),
        up: simd_normalize(SIMD3<Float>(0, 0.62, -0.78)),
        velocity: .zero,
        drawableSize: SIMD2<Float>(3024, 1964),
        zNear: 0.55,
        zFar: 700,
        tanHalfFovY: tan(48.0 * .pi / 360.0),
        tanHalfFovX: tan(48.0 * .pi / 360.0) * (3024.0 / 1964.0),
        focalPixels: 1964.0 / (2.0 * tan(48.0 * .pi / 360.0)),
        detailBias: 1.0,
        scale: 1964.0 / (2.0 * tan(48.0 * .pi / 360.0)),
        quality: 1.0
    )

    init(
        eye: SIMD3<Float>,
        forward: SIMD3<Float>,
        right: SIMD3<Float>,
        up: SIMD3<Float>,
        velocity: SIMD3<Float> = .zero,
        drawableSize: SIMD2<Float>,
        zNear: Float,
        zFar: Float,
        tanHalfFovY: Float,
        tanHalfFovX: Float,
        focalPixels: Float,
        detailBias: Float,
        scale: Float? = nil,
        quality: Float
    ) {
        self.eye = eye
        self.forward = forward
        self.right = right
        self.up = up
        self.velocity = velocity
        self.drawableSize = drawableSize
        self.zNear = max(0.05, zNear)
        self.zFar = max(self.zNear + 1, zFar)
        self.tanHalfFovY = max(0.01, tanHalfFovY)
        self.tanHalfFovX = max(0.01, tanHalfFovX)
        self.focalPixels = max(1, focalPixels)
        self.detailBias = max(0.25, min(1.5, detailBias))
        self.scale = max(Self.minimumScale, scale ?? (self.focalPixels * self.detailBias))
        self.quality = max(0, min(1, quality))

        func makePlane(_ normal: SIMD3<Float>, _ point: SIMD3<Float>) -> SIMD4<Float> {
            let n = simd_normalize(normal)
            return SIMD4<Float>(n.x, n.y, n.z, -simd_dot(n, point))
        }
        self.planeLeft = makePlane(forward * self.tanHalfFovX + right, eye)
        self.planeRight = makePlane(forward * self.tanHalfFovX - right, eye)
        self.planeBottom = makePlane(forward * self.tanHalfFovY + up, eye)
        self.planeTop = makePlane(forward * self.tanHalfFovY - up, eye)
        self.planeNear = makePlane(forward, eye + forward * self.zNear)
        self.planeFar = makePlane(-forward, eye + forward * self.zFar)
    }

    init(
        cameraNode: SCNNode,
        drawableSize: CGSize,
        detailBias: Float,
        scale: Float? = nil,
        quality: Float,
        velocity: SIMD3<Float> = .zero
    ) {
        let w = max(1, Float(drawableSize.width))
        let h = max(1, Float(drawableSize.height))
        let aspect = w / h
        let m = cameraNode.simdWorldTransform
        let cRight = simd_normalize(SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z))
        let cUp = simd_normalize(SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z))
        let cFwd = simd_normalize(SIMD3<Float>(-m.columns.2.x, -m.columns.2.y, -m.columns.2.z))
        let cEye = SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)

        let cam = cameraNode.camera
        let zn = Float(cam?.zNear ?? 0.55)
        let zf = Float(cam?.zFar ?? 700.0)
        let fovDeg = Float(cam?.fieldOfView ?? 48.0)
        let halfRad = max(1.0, min(170.0, fovDeg)) * Float.pi / 360.0
        let tanY: Float
        let tanX: Float
        if cam?.projectionDirection == .horizontal {
            tanX = tan(halfRad)
            tanY = tanX / aspect
        } else {
            tanY = tan(halfRad)
            tanX = tanY * aspect
        }
        let focal = h / (2.0 * max(0.01, tanY))
        self.init(
            eye: cEye, forward: cFwd, right: cRight, up: cUp, velocity: velocity,
            drawableSize: SIMD2<Float>(w, h),
            zNear: zn, zFar: zf,
            tanHalfFovY: tanY, tanHalfFovX: tanX,
            focalPixels: focal,
            detailBias: detailBias,
            scale: scale,
            quality: quality
        )
    }

    func pixelsPerMeter(distance: Float) -> Float {
        focalPixels / max(zNear, distance)
    }

    func pixelsPerMeter(at center: SIMD3<Float>, radius: Float = 0) -> Float {
        let dist = max(zNear, simd_distance(eye, center) - max(0, radius))
        return focalPixels / dist
    }

    func pixelsPerMeter(min bMin: SIMD3<Float>, max bMax: SIMD3<Float>) -> Float {
        let clamped = simd_clamp(eye, bMin, bMax)
        let dist = max(zNear, simd_distance(eye, clamped))
        return focalPixels / dist
    }

    func effectivePixelsPerMeter(distance: Float) -> Float {
        scale / max(zNear, distance)
    }

    func effectivePixelsPerMeter(at center: SIMD3<Float>, radius: Float = 0) -> Float {
        let dist = max(zNear, simd_distance(eye, center) - max(0, radius))
        return scale / dist
    }

    func pixels(size: Float, at center: SIMD3<Float>, radius: Float = 0) -> Float {
        let dist = max(zNear, simd_distance(eye, center) - max(0, radius))
        return size * scale / dist
    }

    func glide(distance: Float, error: Float) -> Float {
        let end = max(1e-4, error * scale)
        let t = (distance / end - Self.glideStart) / (1.0 - Self.glideStart)
        return max(0, min(1, t))
    }

    func projectedPixels(at center: SIMD3<Float>, size: Float, radius: Float = 0) -> Float {
        size * pixelsPerMeter(at: center, radius: radius)
    }

    func featureWeight(at center: SIMD3<Float>, size: Float, minPixels: Float = 1.0, fullPixels: Float = 3.0) -> Float {
        let px = size * effectivePixelsPerMeter(at: center)
        let span = max(0.001, fullPixels - minPixels)
        let t = max(0, min(1, (px - minPixels) / span))
        return t * t * (3 - 2 * t)
    }

    func inFrustum(center: SIMD3<Float>, radius: Float) -> Bool {
        let r = max(0, radius)
        let p = SIMD4<Float>(center.x, center.y, center.z, 1)
        if simd_dot(planeNear, p) + r < 0 { return false }
        if simd_dot(planeFar, p) + r < 0 { return false }
        if simd_dot(planeLeft, p) + r < 0 { return false }
        if simd_dot(planeRight, p) + r < 0 { return false }
        if simd_dot(planeBottom, p) + r < 0 { return false }
        if simd_dot(planeTop, p) + r < 0 { return false }
        return true
    }

    func inFrustum(min bMin: SIMD3<Float>, max bMax: SIMD3<Float>) -> Bool {
        let center = (bMin + bMax) * 0.5
        let radius = simd_length(bMax - bMin) * 0.5
        return inFrustum(center: center, radius: radius)
    }

    func occluded(center: SIMD3<Float>, radius: Float) -> Bool {
        SiteOccluder.occluded(eye: eye, center: center, radius: radius)
    }

    func visible(center: SIMD3<Float>, radius: Float, checkOcclusion: Bool = true) -> Bool {
        guard inFrustum(center: center, radius: radius) else { return false }
        if checkOcclusion && SiteOccluder.occluded(eye: eye, center: center, radius: radius) {
            return false
        }
        return true
    }

    func visible(min bMin: SIMD3<Float>, max bMax: SIMD3<Float>, checkOcclusion: Bool = true) -> Bool {
        let center = (bMin + bMax) * 0.5
        let radius = simd_length(bMax - bMin) * 0.5
        return visible(center: center, radius: radius, checkOcclusion: checkOcclusion)
    }

    func detail(
        at center: SIMD3<Float>,
        radius: Float = 0,
        thresholds: SIMD3<Float>,
        hysteresis: Float = 0.18,
        fadeSeconds: Float = 0.5,
        dt: Float,
        state: inout DetailState
    ) -> DetailLevel {
        let dist = max(zNear, simd_distance(eye, center) - max(0, radius))
        return detail(
            distance: dist,
            thresholds: thresholds,
            hysteresis: hysteresis,
            fadeSeconds: fadeSeconds,
            dt: dt,
            state: &state
        )
    }

    func detail(
        distance: Float,
        thresholds: SIMD3<Float>,
        hysteresis: Float = 0.18,
        fadeSeconds: Float = 0.5,
        dt: Float,
        state: inout DetailState
    ) -> DetailLevel {
        let ppm = (focalPixels / max(zNear, distance)) * detailBias
        let h = max(0, min(0.45, hysteresis))
        let maxLevel: Int
        if thresholds.z > 0 {
            maxLevel = 3
        } else if thresholds.y > 0 {
            maxLevel = 2
        } else if thresholds.x > 0 {
            maxLevel = 1
        } else {
            maxLevel = 0
        }

        func cutoff(_ idx: Int) -> Float {
            switch idx {
            case 0: return thresholds.x
            case 1: return thresholds.y
            default: return thresholds.z
            }
        }

        if !state.initialized {
            var initial = 0
            while initial < maxLevel && ppm < cutoff(initial) { initial += 1 }
            state.level = initial
            state.target = initial
            state.blend = 0
            state.initialized = true
            return DetailLevel(level: initial, nextLevel: initial, blend: 0, pixelsPerMeter: ppm)
        }

        var desired = state.target
        while desired > 0 && ppm > cutoff(desired - 1) * (1 + h) { desired -= 1 }
        while desired < maxLevel && ppm < cutoff(desired) * (1 - h) { desired += 1 }

        if desired != state.target {
            if desired == state.level && state.blend > 0 {
                let prev = state.target
                state.level = prev
                state.target = desired
                state.blend = 1 - state.blend
            } else {
                state.target = desired
                state.blend = 0
            }
        }

        if state.level != state.target {
            let step = max(0, dt) / max(0.05, fadeSeconds)
            state.blend = min(1, state.blend + step)
            if state.blend >= 1 {
                state.level = state.target
                state.blend = 0
            }
        } else {
            state.blend = 0
        }

        let smooth = state.blend * state.blend * (3 - 2 * state.blend)
        return DetailLevel(level: state.level, nextLevel: state.target, blend: smooth, pixelsPerMeter: ppm)
    }

    func animationStride(at center: SIMD3<Float>, radius: Float = 0) -> Int {
        let step = cadence(for: .animation, at: center, radius: radius, featureSize: 1.0, checkOcclusion: false)
        return step > 0 ? step : 4
    }

    func cadence(
        for kind: UpdateKind,
        at center: SIMD3<Float>,
        radius: Float = 0,
        featureSize: Float = 1.0,
        checkOcclusion: Bool = true
    ) -> Int {
        guard visible(center: center, radius: radius, checkOcclusion: checkOcclusion) else {
            return kind == .shadow ? 4 : 0
        }
        let px = max(0.001, featureSize) * effectivePixelsPerMeter(at: center, radius: radius)
        switch kind {
        case .animation:
            if px < 0.75 { return 0 }
            if px >= 18 { return 1 }
            if px >= 7 { return 2 }
            if px >= 2.5 { return 4 }
            return 8
        case .shadow:
            if px < 1.5 { return 0 }
            if px >= 22 { return 1 }
            if px >= 8 { return 2 }
            return 4
        case .particle:
            if px < 0.8 { return 0 }
            if px >= 16 { return 1 }
            if px >= 6 { return 2 }
            return 4
        }
    }

    func shouldUpdate(
        _ kind: UpdateKind,
        frame: Int,
        at center: SIMD3<Float>,
        radius: Float = 0,
        featureSize: Float = 1.0,
        phase: Int = 0,
        checkOcclusion: Bool = true
    ) -> Bool {
        let step = cadence(
            for: kind, at: center, radius: radius,
            featureSize: featureSize, checkOcclusion: checkOcclusion
        )
        guard step > 0 else { return false }
        return ((frame &+ phase) % step) == 0
    }
}

final class LazyLoader: @unchecked Sendable {
    private enum State: Int {
        case unloaded
        case building
        case ready
        case installed
        case removed
    }

    private struct Entry {
        var handle: Int
        var center: SIMD3<Float>
        var radius: Float
        var costBytes: Int
        var priority: Float
        var minPixelsPerMeter: Float
        var fadeSeconds: Float
        var state: State
        var generation: Int
        var installedAt: Double
        var evictedAt: Double
        var everBuilt: Bool
        var build: @Sendable () -> Any?
        var install: (Any?) -> Void
        var release: () -> Void
    }

    private struct ReadyItem {
        let index: Int
        let generation: Int
        let payload: Any?
    }

    var memoryLimitBytes: Int = 1_600 * 1024 * 1024
    var headroomAllowanceBytes: Int = 512 * 1024 * 1024
    var lowWaterRatio: Double = 0.85
    var evictionCooldownSeconds: Double = 3.0
    var rebuildCooldownSeconds: Double = 2.0
    var installBudgetMs: Double = 1.0
    var useProcessFootprint: Bool = true
    private(set) var baselineFootprintBytes: Int = 0
    private var baselineCaptured = false

    private let lockPtr: UnsafeMutablePointer<os_unfair_lock_s>
    private let workQueue: OperationQueue
    private var entries: [Entry] = []
    private var readyQueue: [ReadyItem] = []
    private var readyHead = 0
    private var nextHandle = 1

    private var inFlightCount = 0
    private var activeWorkers = 0
    private var peakConcurrency = 0
    private var installedCount = 0
    private var residentBytes = 0
    private var buildCount = 0
    private var repeatBuildCount = 0
    private var evictionCount = 0
    private var evicting = false
    private var lastInstallSliceMs = 0.0
    private var worstInstallSliceMs = 0.0
    private var avgItemInstallSec = 0.00015

    init(maxWorkers: Int = 2) {
        self.lockPtr = UnsafeMutablePointer<os_unfair_lock_s>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock_s())
        self.workQueue = OperationQueue()
        self.workQueue.name = "vesper.governor.loader"
        self.workQueue.maxConcurrentOperationCount = max(1, min(2, maxWorkers))
        self.workQueue.qualityOfService = .utility
    }

    deinit {
        workQueue.cancelAllOperations()
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    static func appFootprintBytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Int(info.phys_footprint)
    }

    func captureBaseline() {
        let nowBytes = Self.appFootprintBytes()
        os_unfair_lock_lock(lockPtr)
        baselineFootprintBytes = nowBytes
        baselineCaptured = true
        os_unfair_lock_unlock(lockPtr)
    }

    var effectiveMemoryLimitBytes: Int {
        if !useProcessFootprint { return max(1, memoryLimitBytes) }
        os_unfair_lock_lock(lockPtr)
        let base = baselineCaptured ? baselineFootprintBytes : 0
        os_unfair_lock_unlock(lockPtr)
        let relative = base > 0 ? base + max(0, headroomAllowanceBytes) : 0
        return max(1, max(memoryLimitBytes, relative))
    }

    @discardableResult
    func register(
        center: SIMD3<Float>,
        radius: Float,
        costBytes: Int,
        priority: Float = 1.0,
        minPixelsPerMeter: Float = 1.5,
        fadeSeconds: Float = 0.35,
        build: @escaping @Sendable () -> Any?,
        install: @escaping (Any?) -> Void,
        release: @escaping () -> Void
    ) -> RegionHandle {
        os_unfair_lock_lock(lockPtr)
        let h = nextHandle
        nextHandle += 1
        entries.append(Entry(
            handle: h,
            center: center,
            radius: max(0, radius),
            costBytes: max(0, costBytes),
            priority: max(0.01, priority),
            minPixelsPerMeter: max(0, minPixelsPerMeter),
            fadeSeconds: max(0.05, fadeSeconds),
            state: .unloaded,
            generation: 0,
            installedAt: -100,
            evictedAt: -100,
            everBuilt: false,
            build: build,
            install: install,
            release: release
        ))
        os_unfair_lock_unlock(lockPtr)
        return RegionHandle(rawValue: h)
    }

    func unregister(_ handle: RegionHandle) {
        var toRelease: (() -> Void)?
        os_unfair_lock_lock(lockPtr)
        if let idx = index(of: handle.rawValue) {
            if entries[idx].state == .installed {
                installedCount -= 1
                residentBytes = max(0, residentBytes - entries[idx].costBytes)
                toRelease = entries[idx].release
            }
            entries[idx].generation += 1
            entries[idx].state = .removed
        }
        os_unfair_lock_unlock(lockPtr)
        toRelease?()
    }

    func isReady(_ handle: RegionHandle) -> Bool {
        os_unfair_lock_lock(lockPtr)
        let ready: Bool
        if let idx = index(of: handle.rawValue) {
            ready = entries[idx].state == .installed
        } else {
            ready = false
        }
        os_unfair_lock_unlock(lockPtr)
        return ready
    }

    func fadeWeight(_ handle: RegionHandle, at now: Double) -> Float {
        os_unfair_lock_lock(lockPtr)
        let weight: Float
        if let idx = index(of: handle.rawValue), entries[idx].state == .installed {
            let age = max(0, Float(now - entries[idx].installedAt))
            let t = min(1, age / entries[idx].fadeSeconds)
            weight = t * t * (3 - 2 * t)
        } else {
            weight = 0
        }
        os_unfair_lock_unlock(lockPtr)
        return weight
    }

    func reset() {
        var releases: [() -> Void] = []
        os_unfair_lock_lock(lockPtr)
        for i in 0..<entries.count {
            if entries[i].state == .installed {
                releases.append(entries[i].release)
            }
            entries[i].generation += 1
            if entries[i].state != .removed {
                entries[i].state = .unloaded
                entries[i].installedAt = -100
                entries[i].evictedAt = -100
                entries[i].everBuilt = false
            }
        }
        readyQueue.removeAll(keepingCapacity: true)
        readyHead = 0
        inFlightCount = 0
        peakConcurrency = 0
        installedCount = 0
        residentBytes = 0
        buildCount = 0
        repeatBuildCount = 0
        evictionCount = 0
        evicting = false
        lastInstallSliceMs = 0
        worstInstallSliceMs = 0
        avgItemInstallSec = 0.00015
        os_unfair_lock_unlock(lockPtr)
        for fn in releases { fn() }
    }

    var stats: LoaderStats {
        os_unfair_lock_lock(lockPtr)
        var active = 0
        for i in 0..<entries.count where entries[i].state != .removed { active += 1 }
        let snap = LoaderStats(
            registeredCount: active,
            installedCount: installedCount,
            inFlightCount: inFlightCount,
            peakConcurrency: peakConcurrency,
            buildCount: buildCount,
            repeatBuildCount: repeatBuildCount,
            evictionCount: evictionCount,
            residentBytes: residentBytes,
            footprintBytes: useProcessFootprint ? Self.appFootprintBytes() : residentBytes,
            lastInstallSliceMs: lastInstallSliceMs,
            worstInstallSliceMs: worstInstallSliceMs
        )
        os_unfair_lock_unlock(lockPtr)
        return snap
    }

    func step(view: DetailView, now: Double) {
        if useProcessFootprint && !baselineCaptured {
            captureBaseline()
        }
        let sliceStart = CACurrentMediaTime()
        let budgetSec = max(0.0001, installBudgetMs * 0.001)
        var installedAny = false

        while true {
            let elapsed = CACurrentMediaTime() - sliceStart
            if installedAny && (elapsed >= budgetSec || elapsed + avgItemInstallSec > budgetSec) { break }
            if !installedAny && elapsed >= budgetSec * 0.9 { break }

            var item: ReadyItem?
            var installFn: ((Any?) -> Void)?
            os_unfair_lock_lock(lockPtr)
            while readyHead < readyQueue.count {
                let candidate = readyQueue[readyHead]
                readyHead += 1
                if candidate.index < entries.count,
                   entries[candidate.index].generation == candidate.generation,
                   entries[candidate.index].state == .ready
                {
                    entries[candidate.index].state = .installed
                    entries[candidate.index].installedAt = now
                    installedCount += 1
                    residentBytes += entries[candidate.index].costBytes
                    item = candidate
                    installFn = entries[candidate.index].install
                    break
                }
            }
            if readyHead >= readyQueue.count && !readyQueue.isEmpty {
                readyQueue.removeAll(keepingCapacity: true)
                readyHead = 0
            }
            os_unfair_lock_unlock(lockPtr)

            guard let ready = item, let fn = installFn else { break }
            let itemStart = CACurrentMediaTime()
            fn(ready.payload)
            let itemSec = CACurrentMediaTime() - itemStart
            avgItemInstallSec = avgItemInstallSec * 0.6 + itemSec * 0.4
            installedAny = true
            if CACurrentMediaTime() - sliceStart >= budgetSec { break }
        }

        let sliceMs = (CACurrentMediaTime() - sliceStart) * 1000.0
        os_unfair_lock_lock(lockPtr)
        lastInstallSliceMs = installedAny ? sliceMs : 0
        if installedAny && sliceMs > worstInstallSliceMs { worstInstallSliceMs = sliceMs }
        os_unfair_lock_unlock(lockPtr)

        evictIfNeeded(view: view, now: now)
        scheduleBuilds(view: view, now: now)
    }

    private func currentPressureBytes() -> Int {
        if useProcessFootprint {
            return max(residentBytes, Self.appFootprintBytes())
        }
        return residentBytes
    }

    private func evictIfNeeded(view: DetailView, now: Double) {
        let highWater = effectiveMemoryLimitBytes
        let lowWater = Int(Double(highWater) * max(0.5, min(0.95, lowWaterRatio)))
        var pressure = currentPressureBytes()

        os_unfair_lock_lock(lockPtr)
        if pressure > highWater {
            evicting = true
        } else if pressure <= lowWater {
            evicting = false
        }
        let shouldEvict = evicting
        os_unfair_lock_unlock(lockPtr)
        guard shouldEvict else { return }

        let speed = simd_length(view.velocity)
        let velDir = speed > 0.25 ? view.velocity / speed : view.forward

        while pressure > lowWater {
            var victimIdx = -1
            var worstScore: Float = -Float.infinity
            var victimRelease: (() -> Void)?
            var victimCost = 0

            os_unfair_lock_lock(lockPtr)
            for i in 0..<entries.count {
                let e = entries[i]
                guard e.state == .installed else { continue }
                if now - e.installedAt < evictionCooldownSeconds { continue }
                let vis = view.visible(center: e.center, radius: e.radius)
                let dist = max(1, simd_distance(view.eye, e.center) - e.radius)
                let delta = e.center - view.eye
                let deltaLen = simd_length(delta)
                let toEntry = deltaLen > 1e-4 ? delta / deltaLen : view.forward
                let ahead = simd_dot(toEntry, velDir)
                if vis && dist < 35 && pressure < Int(Double(highWater) * 1.15) { continue }
                var evictScore = dist / e.priority
                if !vis { evictScore *= 3.0 }
                if ahead < 0 { evictScore *= 1.6 }
                if evictScore > worstScore {
                    worstScore = evictScore
                    victimIdx = i
                }
            }
            if victimIdx >= 0 {
                entries[victimIdx].state = .unloaded
                entries[victimIdx].generation += 1
                entries[victimIdx].evictedAt = now
                installedCount -= 1
                victimCost = entries[victimIdx].costBytes
                residentBytes = max(0, residentBytes - victimCost)
                evictionCount += 1
                victimRelease = entries[victimIdx].release
            }
            os_unfair_lock_unlock(lockPtr)

            guard let fn = victimRelease else { break }
            fn()
            pressure = max(0, pressure - victimCost)
            if useProcessFootprint {
                pressure = min(pressure, Self.appFootprintBytes())
            }
        }

        os_unfair_lock_lock(lockPtr)
        if currentPressureBytes() <= lowWater { evicting = false }
        os_unfair_lock_unlock(lockPtr)
    }

    private func scheduleBuilds(view: DetailView, now: Double) {
        let highWater = effectiveMemoryLimitBytes
        let softCap = Int(Double(highWater) * 0.92)
        if currentPressureBytes() >= softCap { return }

        let speed = simd_length(view.velocity)
        let velDir = speed > 0.25 ? view.velocity / speed : view.forward
        let predictedEye = view.eye + view.velocity * 1.5

        while true {
            var chosenIdx = -1
            var chosenGen = 0
            var chosenBuild: (@Sendable () -> Any?)?

            os_unfair_lock_lock(lockPtr)
            if inFlightCount >= workQueue.maxConcurrentOperationCount || evicting {
                os_unfair_lock_unlock(lockPtr)
                break
            }

            var bestScore: Float = 0
            for i in 0..<entries.count {
                let e = entries[i]
                guard e.state == .unloaded else { continue }
                if now - e.evictedAt < rebuildCooldownSeconds { continue }

                let dist = max(0.5, simd_distance(view.eye, e.center) - e.radius)
                let aheadDist = max(0.5, simd_distance(predictedEye, e.center) - e.radius)
                let effDist = min(dist, aheadDist)
                let ppm = view.pixelsPerMeter(distance: effDist) * view.detailBias
                if ppm < e.minPixelsPerMeter { continue }

                let inFrustum = view.inFrustum(center: e.center, radius: e.radius)
                let occ = inFrustum ? view.occluded(center: e.center, radius: e.radius) : true
                let delta = e.center - view.eye
                let deltaLen = simd_length(delta)
                let dir = deltaLen > 1e-4 ? delta / deltaLen : view.forward
                let flightAlign = speed > 0.25 ? simd_dot(dir, velDir) : 0
                if occ && flightAlign < 0.45 && aheadDist > 30 { continue }

                let lookAlign = simd_dot(dir, view.forward)
                let visWeight: Float = inFrustum ? (occ ? 0.45 : 2.0) : (flightAlign > 0.35 ? 1.1 : 0.25)
                let score = e.priority * visWeight * (1.0 + max(0, flightAlign) * 1.8 + max(0, lookAlign) * 0.5) / (effDist + 4.0)
                if score > bestScore {
                    bestScore = score
                    chosenIdx = i
                }
            }

            if chosenIdx >= 0 {
                entries[chosenIdx].state = .building
                entries[chosenIdx].generation += 1
                chosenGen = entries[chosenIdx].generation
                chosenBuild = entries[chosenIdx].build
                if entries[chosenIdx].everBuilt {
                    repeatBuildCount += 1
                } else {
                    entries[chosenIdx].everBuilt = true
                }
                buildCount += 1
                inFlightCount += 1
            }
            os_unfair_lock_unlock(lockPtr)

            guard chosenIdx >= 0, let buildFn = chosenBuild else { break }
            let idx = chosenIdx
            let gen = chosenGen
            workQueue.addOperation { [weak self] in
                guard let self else { return }
                os_unfair_lock_lock(self.lockPtr)
                self.activeWorkers += 1
                if self.activeWorkers > self.peakConcurrency {
                    self.peakConcurrency = self.activeWorkers
                }
                os_unfair_lock_unlock(self.lockPtr)

                let payload = buildFn()

                os_unfair_lock_lock(self.lockPtr)
                self.activeWorkers -= 1
                self.inFlightCount = max(0, self.inFlightCount - 1)
                if idx < self.entries.count,
                   self.entries[idx].generation == gen,
                   self.entries[idx].state == .building
                {
                    self.entries[idx].state = .ready
                    self.readyQueue.append(ReadyItem(index: idx, generation: gen, payload: payload))
                }
                os_unfair_lock_unlock(self.lockPtr)
            }
        }
    }

    private func index(of rawHandle: Int) -> Int? {
        for i in 0..<entries.count where entries[i].handle == rawHandle {
            return i
        }
        return nil
    }
}

private final class GpuTimeProbe: NSObject, SCNNodeRendererDelegate {
    private static let commandBufferSelector = NSSelectorFromString("commandBuffer")
    private weak var governor: Governor?

    init(governor: Governor) {
        self.governor = governor
        super.init()
    }

    func renderNode(_ node: SCNNode, renderer: SCNRenderer, arguments: [String: Any]) {
        guard let governor, let encoder = renderer.currentRenderCommandEncoder else { return }
        let obj = encoder as AnyObject
        guard obj.responds(to: Self.commandBufferSelector),
              let buffer = obj.perform(Self.commandBufferSelector)?.takeUnretainedValue() as? MTLCommandBuffer
        else { return }
        governor.trackFromProbe(buffer)
    }
}

struct GovernorStep {
    static let tierCount = 5
    static let downThresholdMs = 15.2
    static let upThresholdMs = 11.2
    static let downHoldSeconds = 1.8
    static let upHoldSeconds = 6.0
    static let minStepIntervalSeconds = 4.0
    static let postDownUpLockoutSeconds = 8.0
    static let swingWindowSeconds = 12.0
    static let maxUpBackoffSeconds = 120.0
    static let silenceSeconds = 1.0
    static let warmupSeconds = 2.0
    static let emaAlpha = 0.08
    static let spikeClampMs = 40.0

    enum Reason: String, Equatable {
        case none = "none"
        case overBudget = "over-budget"
        case headroom = "headroom"
        case thermal = "thermal"
        case forced = "forced"
    }

    struct Outcome: Equatable {
        let tierChanged: Bool
        let previousTier: Int
        let newTier: Int
        let steppingDown: Bool
        let reason: Reason
        let enteredSilence: Bool
        let exitedSilence: Bool
        let silenceDuration: Double
    }

    private(set) var tier: Int = 0
    private(set) var emaMs: Double = 0
    private(set) var isSilent: Bool = false
    private(set) var overBudgetHold: Double = 0
    private(set) var headroomHold: Double = 0
    private(set) var upBackoffSeconds: Double = GovernorStep.postDownUpLockoutSeconds

    private var firstNow: Double = -1
    private var lastNow: Double = -1
    private var elapsed: Double = 0
    private var lastGpuNow: Double = -1
    private var silenceStartNow: Double = -1
    private var timeSinceChange: Double = GovernorStep.minStepIntervalSeconds
    private var timeSinceStepDown: Double = GovernorStep.postDownUpLockoutSeconds
    private var timeSinceStepUp: Double = 1000.0
    private var hasSample: Bool = false

    mutating func reset() {
        tier = 0
        emaMs = 0
        isSilent = false
        overBudgetHold = 0
        headroomHold = 0
        upBackoffSeconds = Self.postDownUpLockoutSeconds
        firstNow = -1
        lastNow = -1
        elapsed = 0
        lastGpuNow = -1
        silenceStartNow = -1
        timeSinceChange = Self.minStepIntervalSeconds
        timeSinceStepDown = Self.postDownUpLockoutSeconds
        timeSinceStepUp = 1000.0
        hasSample = false
    }

    mutating func forceTier(_ index: Int) {
        let clamped = max(0, min(Self.tierCount - 1, index))
        let down = clamped > tier
        tier = clamped
        overBudgetHold = 0
        headroomHold = 0
        timeSinceChange = 0
        if down { timeSinceStepDown = 0 }
    }

    @discardableResult
    mutating func tick(now: Double, gpuMs: Double?, minTier: Int = 0) -> Outcome {
        let floorTier = max(0, min(Self.tierCount - 1, minTier))
        let prevTier = tier
        guard now.isFinite else {
            return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: false, exitedSilence: false, silenceDuration: 0)
        }
        let heardGpu: Bool
        let validMs: Double
        if let ms = gpuMs, ms.isFinite, ms > 0 {
            heardGpu = true
            validMs = min(Self.spikeClampMs, max(0.2, ms))
        } else {
            heardGpu = false
            validMs = 0
        }

        if lastNow < 0 {
            firstNow = now
            lastNow = now
            if heardGpu {
                emaMs = validMs
                hasSample = true
                lastGpuNow = now
            }
            return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: false, exitedSilence: false, silenceDuration: 0)
        }

        let rawDt = max(0, now - lastNow)
        let dt = min(0.1, rawDt)
        lastNow = now
        guard dt > 0 else {
            return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: false, exitedSilence: false, silenceDuration: 0)
        }

        elapsed += dt
        timeSinceChange += dt
        timeSinceStepDown += dt
        timeSinceStepUp += dt

        var exitedSilence = false
        var silenceDuration = 0.0
        if heardGpu {
            emaMs = hasSample ? emaMs + (validMs - emaMs) * Self.emaAlpha : validMs
            hasSample = true
            if isSilent {
                exitedSilence = true
                silenceDuration = silenceStartNow >= 0 ? max(0, now - silenceStartNow) : 0
                isSilent = false
                silenceStartNow = -1
                overBudgetHold = 0
                headroomHold = 0
            }
            lastGpuNow = now
        }

        let silentFor = lastGpuNow >= 0 ? max(0, now - lastGpuNow) : max(0, now - firstNow)
        if silentFor >= Self.silenceSeconds {
            if !isSilent {
                isSilent = true
                silenceStartNow = lastGpuNow >= 0 ? lastGpuNow : firstNow
                overBudgetHold = 0
                headroomHold = 0
                return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: true, exitedSilence: false, silenceDuration: silentFor)
            }
            return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: false, exitedSilence: false, silenceDuration: silentFor)
        }

        if heardGpu, hasSample, tier < floorTier, timeSinceChange >= Self.minStepIntervalSeconds, tier < Self.tierCount - 1 {
            tier += 1
            overBudgetHold = 0
            headroomHold = 0
            timeSinceChange = 0
            timeSinceStepDown = 0
            return Outcome(tierChanged: true, previousTier: prevTier, newTier: tier, steppingDown: true, reason: .thermal, enteredSilence: false, exitedSilence: exitedSilence, silenceDuration: silenceDuration)
        }

        guard heardGpu, hasSample, elapsed >= Self.warmupSeconds else {
            return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: false, exitedSilence: exitedSilence, silenceDuration: silenceDuration)
        }

        if emaMs > Self.downThresholdMs {
            overBudgetHold += dt
            headroomHold = 0
        } else if emaMs < Self.upThresholdMs {
            headroomHold += dt
            overBudgetHold = max(0, overBudgetHold - dt * 2.0)
        } else {
            overBudgetHold = max(0, overBudgetHold - dt * 2.0)
            headroomHold = max(0, headroomHold - dt * 2.0)
        }

        if overBudgetHold >= Self.downHoldSeconds,
           timeSinceChange >= Self.minStepIntervalSeconds,
           tier < Self.tierCount - 1
        {
            if timeSinceStepUp <= Self.swingWindowSeconds {
                upBackoffSeconds = min(Self.maxUpBackoffSeconds, upBackoffSeconds * 2.0)
            }
            tier += 1
            overBudgetHold = 0
            headroomHold = 0
            timeSinceChange = 0
            timeSinceStepDown = 0
            return Outcome(tierChanged: true, previousTier: prevTier, newTier: tier, steppingDown: true, reason: .overBudget, enteredSilence: false, exitedSilence: exitedSilence, silenceDuration: silenceDuration)
        } else if headroomHold >= Self.upHoldSeconds,
                  timeSinceChange >= Self.minStepIntervalSeconds,
                  timeSinceStepDown >= upBackoffSeconds,
                  tier > floorTier
        {
            tier -= 1
            overBudgetHold = 0
            headroomHold = 0
            timeSinceChange = 0
            timeSinceStepUp = 0
            return Outcome(tierChanged: true, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .headroom, enteredSilence: false, exitedSilence: exitedSilence, silenceDuration: silenceDuration)
        }

        return Outcome(tierChanged: false, previousTier: prevTier, newTier: tier, steppingDown: false, reason: .none, enteredSilence: false, exitedSilence: exitedSilence, silenceDuration: silenceDuration)
    }
}

final class Governor: NSObject, SCNSceneRendererDelegate {
    private struct Tier {
        let targetQuality: Double
        let targetDetailBias: Float
    }

    private struct WeakTarget {
        weak var ref: AnyObject?
        let apply: (Double) -> Void
    }

    private struct ParticleRecord {
        weak var system: SCNParticleSystem?
        let baseRate: CGFloat
    }

    private static let sharedLock: UnsafeMutablePointer<os_unfair_lock_s> = {
        let p = UnsafeMutablePointer<os_unfair_lock_s>.allocate(capacity: 1)
        p.initialize(to: os_unfair_lock_s())
        return p
    }()
    private static var sharedDetail = DetailView.fallback
    private static var sharedScale: Float = 0
    private static var pendingScaleSnap = false
    private static weak var liveGovernor: Governor?
    static let loader = LazyLoader(maxWorkers: 2)

    static func recordGpuTime(_ ms: Double) {
        os_unfair_lock_lock(sharedLock)
        let g = liveGovernor
        os_unfair_lock_unlock(sharedLock)
        g?.recordGpuTime(ms)
    }

    static func track(_ commandBuffer: MTLCommandBuffer) {
        os_unfair_lock_lock(sharedLock)
        let g = liveGovernor
        os_unfair_lock_unlock(sharedLock)
        g?.track(commandBuffer)
    }

    static func forceTier(_ index: Int, atCut: Bool = false) {
        os_unfair_lock_lock(sharedLock)
        let g = liveGovernor
        os_unfair_lock_unlock(sharedLock)
        g?.forceTier(index, atCut: atCut)
    }

    static var detail: DetailView {
        os_unfair_lock_lock(sharedLock)
        let copy = sharedDetail
        os_unfair_lock_unlock(sharedLock)
        return copy
    }

    static var detailBias: Float {
        os_unfair_lock_lock(sharedLock)
        let b = sharedDetail.detailBias
        os_unfair_lock_unlock(sharedLock)
        return b
    }

    static var glideStart: Float { DetailView.glideStart }
    static var minimumScale: Float { DetailView.minimumScale }

    static var scale: Float {
        os_unfair_lock_lock(sharedLock)
        let s = sharedDetail.scale
        os_unfair_lock_unlock(sharedLock)
        return s
    }

    static var recommendedQuality: Float {
        os_unfair_lock_lock(sharedLock)
        let q = sharedDetail.quality
        os_unfair_lock_unlock(sharedLock)
        return q
    }

    static func warmOccluders() {
        _ = SiteOccluder.occluded(eye: .zero, center: SIMD3<Float>(0, 0, -10), radius: 1)
    }

    static func snapScale() {
        os_unfair_lock_lock(sharedLock)
        pendingScaleSnap = true
        sharedScale = 0
        os_unfair_lock_unlock(sharedLock)
    }

    @discardableResult
    static func updateView(
        camera: SCNNode,
        drawableSize: CGSize,
        detailBias: Float? = nil,
        quality: Float? = nil,
        velocity: SIMD3<Float> = .zero,
        dt: Float = 0
    ) -> Bool {
        os_unfair_lock_lock(sharedLock)
        let bias = detailBias ?? sharedDetail.detailBias
        let qual = quality ?? sharedDetail.quality
        let rawView = DetailView(
            cameraNode: camera,
            drawableSize: drawableSize,
            detailBias: bias,
            quality: qual,
            velocity: velocity
        )
        let targetScale = max(DetailView.minimumScale, rawView.focalPixels * rawView.detailBias)
        let snap = pendingScaleSnap || dt <= 0 || sharedScale <= 0
        pendingScaleSnap = false
        let nextScale: Float
        if !snap {
            let maxFactor = Float(pow(4.0, min(0.1, Double(dt))))
            nextScale = max(DetailView.minimumScale, min(sharedScale * maxFactor, max(sharedScale / maxFactor, targetScale)))
        } else {
            nextScale = targetScale
        }
        sharedScale = nextScale
        sharedDetail = DetailView(
            eye: rawView.eye,
            forward: rawView.forward,
            right: rawView.right,
            up: rawView.up,
            velocity: rawView.velocity,
            drawableSize: rawView.drawableSize,
            zNear: rawView.zNear,
            zFar: rawView.zFar,
            tanHalfFovY: rawView.tanHalfFovY,
            tanHalfFovX: rawView.tanHalfFovX,
            focalPixels: rawView.focalPixels,
            detailBias: rawView.detailBias,
            scale: nextScale,
            quality: rawView.quality
        )
        os_unfair_lock_unlock(sharedLock)
        return snap
    }

    private static let tiers: [Tier] = [
        Tier(targetQuality: 1.00, targetDetailBias: 1.00),
        Tier(targetQuality: 0.85, targetDetailBias: 0.85),
        Tier(targetQuality: 0.65, targetDetailBias: 0.72),
        Tier(targetQuality: 0.45, targetDetailBias: 0.60),
        Tier(targetQuality: 0.25, targetDetailBias: 0.48),
    ]

    private static let ringCapacity = 64
    private static let fadeDurationSeconds = 1.5
    private static let thermalRecoverySeconds = 60.0
    private static let emaAlpha = 0.08

    private weak var view: SCNView?
    private weak var scaleView: SCNView?
    private weak var delegateRenderer: AnyObject?
    private weak var headlessScene: SCNScene?
    private weak var headlessEye: SCNNode?
    private var headlessViewport: (() -> CGSize)?
    private weak var forwardedDelegate: SCNSceneRendererDelegate?
    private var forwarding = false
    private weak var shadowLight: SCNLight?
    private var displayLink: CADisplayLink?
    private var displayLinkFps: Float = 0

    var thermalStateProvider: () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    var logHandler: (String) -> Void = { NSLog("%@", $0) }
    private var thermalMinTier = 0
    private var thermalCalmSeconds = 0.0
    private var lastThermalState: ProcessInfo.ThermalState = .nominal

    private struct PictureBucket {
        var id: UInt64 = 0
        var pending: Int = 0
        var gpuMsSum: Double = 0
        var sealed: Bool = false
        var active: Bool = false
    }

    private let lockPtr: UnsafeMutablePointer<os_unfair_lock_s>
    private var completedHandler: MTLCommandBufferHandler!
    private var lastTrackedBufferId: ObjectIdentifier?
    private var inFlightBufferIds: [ObjectIdentifier?] = [ObjectIdentifier?](repeating: nil, count: 32)
    private var pictureBuckets: [PictureBucket] = [PictureBucket](repeating: PictureBucket(), count: 8)
    private var currentPictureId: UInt64 = 1
    private var hasUpdateBeat: Bool = false
    private var lastExternalGpuWall: Double = -1000
    private let gpuProbeNode = SCNNode()
    private var gpuProbeDelegate: GpuTimeProbe?

    private var ring: [Double]
    private var ringIndex = 0
    private var ringCount = 0
    private var gpuSampleCount = 0
    private var latestGpuMs = 0.0
    private var pendingGpuSum = 0.0
    private var pendingGpuCount = 0
    private var renderSampleCount = 0
    private var lastUpdateStamp = -1.0
    private var lastRenderStamp = -1.0
    private var renderStartStamp = -1.0
    private var latestEncodeMs = 0.0
    private var latestRenderIntervalMs = 0.0

    private var stepper = GovernorStep()
    private var lastFrameTime = -1.0
    private var elapsedSinceReset = 0.0

    private var lastCameraEye = SIMD3<Float>.zero
    private var lastCameraForward = SIMD3<Float>(0, 0, -1)
    private var lastCameraFov: Float = 48.0
    private var hasLastCameraEye = false
    private var smoothedVelocity = SIMD3<Float>.zero

    private var currentQuality = 1.0
    private var fadeStartQuality = 1.0
    private var fadeGoalQuality = 1.0
    private var currentDetailBias: Float = 1.0
    private var fadeStartBias: Float = 1.0
    private var fadeGoalBias: Float = 1.0
    private var fadeElapsed = 1.5
    private var lastAppliedQuality = -1.0

    private var baseShadowSize: CGFloat = 2048
    private var baseCascades = 3
    private var baseCaptured = false

    private var targets: [WeakTarget] = []
    private var particles: [ParticleRecord] = []
    private var targetsDiscovered = false
    private var lazyRechecked = false

    var currentTier: Int { stepper.tier }
    var isPictureSilent: Bool { stepper.isSilent }
    var detailBias: Float { currentDetailBias }
    var quality: Double { currentQuality }
    var viewDetail: DetailView { Self.detail }
    var loader: LazyLoader { Self.loader }

    init(view: SCNView) {
        self.view = view
        self.lockPtr = UnsafeMutablePointer<os_unfair_lock_s>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock_s())
        self.ring = [Double](repeating: 0, count: Self.ringCapacity)
        super.init()
        self.completedHandler = { [weak self] buffer in
            let start = buffer.gpuStartTime
            let end = buffer.gpuEndTime
            guard end > start else { return }
            self?.recordGpuSample((end - start) * 1000.0)
        }
        os_unfair_lock_lock(Self.sharedLock)
        Self.liveGovernor = self
        os_unfair_lock_unlock(Self.sharedLock)
        configureGpuProbe()
        installDelegate()
        captureBaseConfiguration()
        discoverTargets()
        attachGpuProbe()
        publishViewDetail(dt: 0)
    }

    init(scene: SCNScene, eye: SCNNode, viewport: @escaping () -> CGSize) {
        self.view = nil
        self.headlessScene = scene
        self.headlessEye = eye
        self.headlessViewport = viewport
        self.lockPtr = UnsafeMutablePointer<os_unfair_lock_s>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock_s())
        self.ring = [Double](repeating: 0, count: Self.ringCapacity)
        super.init()
        self.completedHandler = { [weak self] buffer in
            let start = buffer.gpuStartTime
            let end = buffer.gpuEndTime
            guard end > start else { return }
            self?.recordGpuSample((end - start) * 1000.0)
        }
        os_unfair_lock_lock(Self.sharedLock)
        Self.liveGovernor = self
        os_unfair_lock_unlock(Self.sharedLock)
        configureGpuProbe()
        captureBaseConfiguration()
        discoverTargets()
        attachGpuProbe()
        publishViewDetail(dt: 0)
    }

    deinit {
        disableDisplayLinkPacing()
        gpuProbeNode.rendererDelegate = nil
        gpuProbeNode.removeFromParentNode()
        if let view, view.delegate === self {
            view.delegate = forwardedDelegate
        } else if let renderer = delegateRenderer as? SCNSceneRenderer, renderer.delegate === self {
            renderer.delegate = forwardedDelegate
        }
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    private func configureGpuProbe() {
        let probe = GpuTimeProbe(governor: self)
        gpuProbeDelegate = probe
        gpuProbeNode.name = "governor-gpu-probe"
        gpuProbeNode.rendererDelegate = probe
        gpuProbeNode.renderingOrder = -99_999
        gpuProbeNode.castsShadow = false
        gpuProbeNode.simdPosition = SIMD3<Float>(0, 0, -2)
    }

    private func attachGpuProbe() {
        guard let eye = view?.pointOfView ?? headlessEye else { return }
        if gpuProbeNode.parent !== eye {
            gpuProbeNode.removeFromParentNode()
            eye.addChildNode(gpuProbeNode)
        }
    }

    func attachDelegate(to renderer: SCNSceneRenderer) {
        let obj = renderer as AnyObject
        if let existing = delegateRenderer, existing === obj {
            return
        }
        if let existing = delegateRenderer as? SCNSceneRenderer, existing.delegate === self {
            existing.delegate = forwardedDelegate
        }
        delegateRenderer = obj
        if let scnView = renderer as? SCNView {
            scaleView = scnView
        }
        installDelegate(on: renderer)
        if !baseCaptured {
            captureBaseConfiguration()
        }
        discoverTargets()
        attachGpuProbe()
    }

    func enableDisplayLinkPacing(fps: Float = 60) {
        guard let view else { return }
        disableDisplayLinkPacing()
        view.isPlaying = false
        view.rendersContinuously = false
        let link = view.displayLink(target: self, selector: #selector(displayLinkTick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        link.add(to: .main, forMode: .common)
        displayLink = link
        displayLinkFps = fps
    }

    func disableDisplayLinkPacing() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkFps = 0
    }

    @objc private func displayLinkTick(_ link: CADisplayLink) {
        guard let view else { return }
        view.sceneTime += max(0, min(0.1, link.targetTimestamp - link.timestamp))
        view.setNeedsDisplay(view.bounds)
    }

    func attach(_ target: QualityScalable) {
        let obj: AnyObject = target
        for existing in targets where existing.ref === obj { return }
        targets.append(WeakTarget(ref: obj) { [weak target] q in
            target?.quality = q
        })
        target.quality = currentQuality
    }

    func attach(owner: AnyObject, setQuality: @escaping (Double) -> Void) {
        for existing in targets where existing.ref === owner { return }
        targets.append(WeakTarget(ref: owner, apply: setQuality))
        setQuality(currentQuality)
    }

    func track(_ commandBuffer: MTLCommandBuffer) {
        let id = ObjectIdentifier(commandBuffer as AnyObject)
        os_unfair_lock_lock(lockPtr)
        let shouldAttach = id != lastTrackedBufferId
        if shouldAttach { lastTrackedBufferId = id }
        os_unfair_lock_unlock(lockPtr)
        if shouldAttach {
            commandBuffer.addCompletedHandler(completedHandler)
        }
    }

    func recordGpuTime(_ ms: Double) {
        guard ms.isFinite, ms > 0 else { return }
        os_unfair_lock_lock(lockPtr)
        lastExternalGpuWall = CACurrentMediaTime()
        os_unfair_lock_unlock(lockPtr)
        recordGpuSample(ms)
    }

    fileprivate func trackFromProbe(_ commandBuffer: MTLCommandBuffer) {
        let now = CACurrentMediaTime()
        let id = ObjectIdentifier(commandBuffer as AnyObject)
        var picId: UInt64 = 0
        var shouldAttach = false

        os_unfair_lock_lock(lockPtr)
        if now - lastExternalGpuWall < 0.5 {
            os_unfair_lock_unlock(lockPtr)
            return
        }
        var alreadySeen = false
        var freeSlot = -1
        for i in 0..<inFlightBufferIds.count {
            if inFlightBufferIds[i] == id {
                alreadySeen = true
                break
            }
            if freeSlot < 0 && inFlightBufferIds[i] == nil {
                freeSlot = i
            }
        }
        if !alreadySeen {
            if freeSlot >= 0 {
                inFlightBufferIds[freeSlot] = id
            }
            if !hasUpdateBeat {
                currentPictureId &+= 1
            }
            picId = currentPictureId
            let slot = Int(picId & 7)
            if !pictureBuckets[slot].active || pictureBuckets[slot].id != picId {
                pictureBuckets[slot] = PictureBucket(id: picId, pending: 1, gpuMsSum: 0, sealed: !hasUpdateBeat, active: true)
            } else {
                pictureBuckets[slot].pending += 1
            }
            shouldAttach = true
        }
        os_unfair_lock_unlock(lockPtr)

        guard shouldAttach else { return }
        commandBuffer.addCompletedHandler { [weak self] buf in
            guard let self else { return }
            let start = buf.gpuStartTime
            let end = buf.gpuEndTime
            let ms = end > start ? (end - start) * 1000.0 : 0
            var emitMs: Double = 0
            os_unfair_lock_lock(self.lockPtr)
            for i in 0..<self.inFlightBufferIds.count {
                if self.inFlightBufferIds[i] == id {
                    self.inFlightBufferIds[i] = nil
                    break
                }
            }
            let slot = Int(picId & 7)
            if self.pictureBuckets[slot].active && self.pictureBuckets[slot].id == picId {
                if ms > 0 { self.pictureBuckets[slot].gpuMsSum += ms }
                self.pictureBuckets[slot].pending = max(0, self.pictureBuckets[slot].pending - 1)
                if self.pictureBuckets[slot].sealed && self.pictureBuckets[slot].pending == 0 {
                    emitMs = self.pictureBuckets[slot].gpuMsSum
                    self.pictureBuckets[slot].active = false
                }
            }
            os_unfair_lock_unlock(self.lockPtr)
            if emitMs > 0 {
                self.recordGpuSample(emitMs)
            }
        }
    }

    func forceTier(_ index: Int, atCut: Bool = false) {
        let clamped = max(0, min(Self.tiers.count - 1, index))
        stepper.forceTier(clamped)
        let goal = Self.tiers[clamped]
        if atCut {
            currentQuality = goal.targetQuality
            fadeStartQuality = goal.targetQuality
            fadeGoalQuality = goal.targetQuality
            currentDetailBias = goal.targetDetailBias
            fadeStartBias = goal.targetDetailBias
            fadeGoalBias = goal.targetDetailBias
            fadeElapsed = Self.fadeDurationSeconds
            applyQuality(currentQuality)
        } else {
            fadeStartQuality = currentQuality
            fadeGoalQuality = goal.targetQuality
            fadeStartBias = currentDetailBias
            fadeGoalBias = goal.targetDetailBias
            fadeElapsed = 0
        }
    }

    func reset() {
        os_unfair_lock_lock(lockPtr)
        ringIndex = 0
        ringCount = 0
        gpuSampleCount = 0
        latestGpuMs = 0
        pendingGpuSum = 0
        pendingGpuCount = 0
        renderSampleCount = 0
        lastUpdateStamp = -1
        lastRenderStamp = -1
        renderStartStamp = -1
        latestEncodeMs = 0
        latestRenderIntervalMs = 0
        lastTrackedBufferId = nil
        for i in 0..<inFlightBufferIds.count { inFlightBufferIds[i] = nil }
        for i in 0..<pictureBuckets.count { pictureBuckets[i] = PictureBucket() }
        currentPictureId = 1
        hasUpdateBeat = false
        lastExternalGpuWall = -1000
        os_unfair_lock_unlock(lockPtr)

        stepper.reset()
        lastFrameTime = -1
        elapsedSinceReset = 0
        thermalMinTier = 0
        thermalCalmSeconds = 0
        lastThermalState = .nominal
        hasLastCameraEye = false
        smoothedVelocity = .zero

        currentQuality = 1.0
        fadeStartQuality = 1.0
        fadeGoalQuality = 1.0
        currentDetailBias = 1.0
        fadeStartBias = 1.0
        fadeGoalBias = 1.0
        fadeElapsed = Self.fadeDurationSeconds
        lastAppliedQuality = -1.0
        lazyRechecked = false

        if let view, view.delegate == nil { installDelegate() }
        captureBaseConfiguration()
        discoverTargets()
        attachGpuProbe()
        applyQuality(1.0)
        publishViewDetail(dt: 0)
    }

    static let still = CommandLine.arguments.contains { $0.hasPrefix("--views=") } && !CommandLine.arguments.contains("--govern")

    func frame(_ now: Double) {
        guard now.isFinite else { return }
        os_unfair_lock_lock(lockPtr)
        let gpuAvg: Double? = pendingGpuCount > 0 && !Self.still ? pendingGpuSum / Double(pendingGpuCount) : nil
        let latestGpu = latestGpuMs
        pendingGpuSum = 0
        pendingGpuCount = 0
        os_unfair_lock_unlock(lockPtr)

        if lastFrameTime < 0 {
            lastFrameTime = now
            _ = stepper.tick(now: now, gpuMs: gpuAvg, minTier: Self.still ? 0 : thermalMinTier)
            if !baseCaptured { captureBaseConfiguration() }
            if !targetsDiscovered { discoverTargets() }
            publishViewDetail(dt: 0)
            Self.loader.step(view: Self.detail, now: now)
            return
        }
        let rawDt = max(0, now - lastFrameTime)
        let dt = min(0.1, rawDt)
        lastFrameTime = now
        guard dt > 0 else { return }

        if !baseCaptured { captureBaseConfiguration() }
        if !targetsDiscovered { discoverTargets() }
        if !lazyRechecked && elapsedSinceReset >= 0.5 {
            lazyRechecked = true
            discoverTargets()
        }

        elapsedSinceReset += dt
        if !Self.still { updateThermal(dt) }
        publishViewDetail(dt: Float(dt), realDt: Float(rawDt))
        Self.loader.step(view: Self.detail, now: now)

        let outcome = stepper.tick(now: now, gpuMs: gpuAvg, minTier: Self.still ? 0 : thermalMinTier)
        if outcome.enteredSilence {
            logHandler(String(
                format: "Governor: no GPU time heard for %.2fs; holding tier %d (q=%.2f bias=%.2f)",
                outcome.silenceDuration, stepper.tier, currentQuality, Double(currentDetailBias)
            ))
            return
        }
        if outcome.exitedSilence {
            logHandler(String(
                format: "Governor: GPU timing resumed after %.2fs silence (tier=%d q=%.2f bias=%.2f)",
                outcome.silenceDuration, stepper.tier, currentQuality, Double(currentDetailBias)
            ))
        }
        if stepper.isSilent {
            return
        }

        if outcome.tierChanged {
            let goal = Self.tiers[outcome.newTier]
            let measuredMs = gpuAvg ?? latestGpu
            logHandler(String(
                format: "Governor: step %d -> %d (gpu=%.2fms ema=%.2fms reason=%@ q=%.2f->%.2f bias=%.2f->%.2f)",
                outcome.previousTier, outcome.newTier, measuredMs, stepper.emaMs,
                outcome.reason.rawValue, currentQuality, goal.targetQuality,
                Double(currentDetailBias), Double(goal.targetDetailBias)
            ))
            fadeStartQuality = currentQuality
            fadeGoalQuality = goal.targetQuality
            fadeStartBias = currentDetailBias
            fadeGoalBias = goal.targetDetailBias
            fadeElapsed = 0
        }
        updateFade(dt)
    }

    private func updateThermal(_ dt: Double) {
        let state = thermalStateProvider()
        lastThermalState = state
        let desiredFloor: Int
        switch state {
        case .critical:
            desiredFloor = 2
        case .serious:
            desiredFloor = 1
        default:
            desiredFloor = 0
        }
        if desiredFloor > thermalMinTier {
            thermalMinTier = desiredFloor
            thermalCalmSeconds = 0
        } else if desiredFloor < thermalMinTier {
            thermalCalmSeconds += dt
            if thermalCalmSeconds >= Self.thermalRecoverySeconds {
                thermalMinTier = max(desiredFloor, thermalMinTier - 1)
                thermalCalmSeconds = 0
            }
        } else {
            thermalCalmSeconds = 0
        }
    }

    var summary: String {
        os_unfair_lock_lock(lockPtr)
        let hasGpu = gpuSampleCount > 0
        let latest = latestGpuMs
        let encodeMs = latestEncodeMs
        let samples = gpuSampleCount
        let count = ringCount
        var copy = [Double]()
        copy.reserveCapacity(count)
        for i in 0..<count { copy.append(ring[i]) }
        os_unfair_lock_unlock(lockPtr)

        let p50: Double
        let p95: Double
        if !copy.isEmpty {
            copy.sort()
            p50 = copy[count / 2]
            p95 = copy[min(count - 1, Int(Double(count - 1) * 0.95))]
        } else {
            p50 = stepper.emaMs
            p95 = stepper.emaMs
        }

        let src = stepper.isSilent ? "silent" : (hasGpu ? "MTLCommandBuffer" : "waiting")
        let sSize = Int(baseShadowSize)
        let sCasc = shadowLight?.shadowCascadeCount ?? baseCascades
        let ls = Self.loader.stats
        let memMB = Double(ls.footprintBytes) / (1024.0 * 1024.0)
        let thName: String
        switch lastThermalState {
        case .nominal: thName = "nom"
        case .fair: thName = "fair"
        case .serious: thName = "serious"
        case .critical: thName = "crit"
        @unknown default: thName = "other"
        }
        return String(
            format: "tier=%d/%d src=%@ ms=%.2f (ema=%.2f p50=%.2f p95=%.2f enc=%.2f n=%d) shadow=%dx%d bias=%.2f sc=%.0f q=%.2f->%.2f th=%@(min=%d) targets=%d loaded=%d/%d mem=%.0fMB",
            stepper.tier, Self.tiers.count - 1, src, latest, stepper.emaMs, p50, p95, encodeMs, samples,
            sCasc, sSize,
            Double(currentDetailBias), Double(Self.scale), currentQuality, fadeGoalQuality, thName, thermalMinTier,
            targets.count, ls.installedCount, ls.registeredCount, memMB
        )
    }

    private func drawableSize(for scnView: SCNView) -> CGSize {
        if let cs = scnView.layer?.contentsScale, cs > 0 {
            let b = scnView.bounds.size
            if b.width > 0 && b.height > 0 {
                return CGSize(width: (b.width * cs).rounded(), height: (b.height * cs).rounded())
            }
        }
        return scnView.convertToBacking(scnView.bounds).size
    }

    private func publishViewDetail(dt: Float, realDt: Float = 0) {
        let pov: SCNNode?
        if let view {
            pov = view.pointOfView
        } else {
            pov = headlessEye
        }
        guard let pov else { return }
        let m = pov.simdWorldTransform
        let eye = SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        let fwd = simd_normalize(SIMD3<Float>(-m.columns.2.x, -m.columns.2.y, -m.columns.2.z))
        let fov = Float(pov.camera?.fieldOfView ?? 48.0)
        var cut = false
        let span = realDt > 0 ? realDt : dt
        if hasLastCameraEye && span > 0.0001 {
            let jump = simd_distance(eye, lastCameraEye)
            let turnDot = max(-1.0, min(1.0, simd_dot(fwd, lastCameraForward)))
            let turnDeg = acos(turnDot) * (180.0 / Float.pi)
            let posCut = jump > 12.0 && (jump / span) > 400.0
            let turnCut = turnDeg > 45.0 && (turnDeg / span) > 1500.0
            let poseCut = posCut || turnCut
            let fovRatio = max(fov, lastCameraFov) / max(1.0, min(fov, lastCameraFov))
            let fovCut = fovRatio > 1.08 && Double(fovRatio) > pow(4.0, Double(span))
            if poseCut || fovCut {
                cut = true
            }
            if poseCut {
                smoothedVelocity = .zero
            } else {
                let instVel = (eye - lastCameraEye) / span
                smoothedVelocity = smoothedVelocity + (instVel - smoothedVelocity) * min(1, dt * 8)
            }
        } else {
            smoothedVelocity = .zero
        }
        lastCameraEye = eye
        lastCameraForward = fwd
        lastCameraFov = fov
        hasLastCameraEye = true

        let rawSize: CGSize
        if let activeView = view ?? scaleView {
            rawSize = drawableSize(for: activeView)
        } else {
            rawSize = headlessViewport?() ?? .zero
        }
        let size = rawSize.width > 1 && rawSize.height > 1 ? rawSize : CGSize(width: 3024, height: 1964)
        _ = Self.updateView(
            camera: pov,
            drawableSize: size,
            detailBias: currentDetailBias,
            quality: Float(currentQuality),
            velocity: smoothedVelocity,
            dt: cut ? 0 : dt
        )
    }

    private func recordGpuSample(_ rawMs: Double) {
        os_unfair_lock_lock(lockPtr)
        latestGpuMs = rawMs
        gpuSampleCount += 1
        pendingGpuSum += rawMs
        pendingGpuCount += 1
        ring[ringIndex] = rawMs
        ringIndex = (ringIndex + 1) % Self.ringCapacity
        if ringCount < Self.ringCapacity { ringCount += 1 }
        os_unfair_lock_unlock(lockPtr)
    }

    private func installDelegate() {
        guard let view else { return }
        installDelegate(on: view)
    }

    private func installDelegate(on renderer: SCNSceneRenderer) {
        if renderer.delegate !== self {
            forwardedDelegate = renderer.delegate
            renderer.delegate = self
        }
    }

    private func captureBaseConfiguration() {
        let activeView = view ?? scaleView
        let activeScene = activeView?.scene ?? headlessScene
        if let root = activeScene?.rootNode {
            root.enumerateChildNodes { [weak self] node, stop in
                guard let self, let l = node.light, l.castsShadow, l.type == .directional else { return }
                let isNewLight = self.shadowLight !== l || !self.baseCaptured
                self.shadowLight = l
                if isNewLight {
                    self.baseShadowSize = l.shadowMapSize.width > 0 ? l.shadowMapSize.width : 2048
                    self.baseCascades = max(1, l.shadowCascadeCount)
                    self.baseCaptured = true
                }
                stop.pointee = true
            }
        }
        if shadowLight == nil && activeScene != nil {
            baseCaptured = true
        }
    }

    private func discoverTargets() {
        targets.removeAll(keepingCapacity: true)
        particles.removeAll(keepingCapacity: true)
        let activeView = view ?? scaleView
        if let field = activeView as? Field {
            attach(field.storm)
            attach(field.atmosphere)
            attach(field.grass)
            attach(field.clouds)
            targetsDiscovered = true
        } else if headlessScene != nil {
            targetsDiscovered = true
        }
        let activeScene = activeView?.scene ?? headlessScene
        if let root = activeScene?.rootNode {
            root.enumerateChildNodes { [weak self] node, _ in
                guard let self, let systems = node.particleSystems else { return }
                for s in systems where s.birthRate > 0 {
                    self.particles.append(ParticleRecord(system: s, baseRate: s.birthRate))
                }
            }
        }
    }

    private func updateFade(_ dt: Double) {
        if fadeElapsed < Self.fadeDurationSeconds {
            fadeElapsed = min(Self.fadeDurationSeconds, fadeElapsed + dt)
            let t = fadeElapsed / Self.fadeDurationSeconds
            let smooth = t * t * (3.0 - 2.0 * t)
            currentQuality = fadeStartQuality + (fadeGoalQuality - fadeStartQuality) * smooth
            currentDetailBias = fadeStartBias + (fadeGoalBias - fadeStartBias) * Float(smooth)
            if abs(currentQuality - lastAppliedQuality) > 0.002 || fadeElapsed >= Self.fadeDurationSeconds {
                applyQuality(currentQuality)
            }
        }
    }

    private func applyTier(_ index: Int, atCut: Bool) {
    }

    private func applyQuality(_ q: Double) {
        let clamped = min(1.0, max(0.0, q))
        lastAppliedQuality = clamped
        for i in 0..<targets.count {
            if targets[i].ref != nil {
                targets[i].apply(clamped)
            }
        }
        for i in 0..<particles.count {
            if let s = particles[i].system {
                s.birthRate = particles[i].baseRate * CGFloat(clamped)
            }
        }
    }

    private func recordUpdateTiming() {
        let now = CACurrentMediaTime()
        var emitMs: Double = 0
        os_unfair_lock_lock(lockPtr)
        hasUpdateBeat = true
        let prevId = currentPictureId
        let prevSlot = Int(prevId & 7)
        if pictureBuckets[prevSlot].active && pictureBuckets[prevSlot].id == prevId {
            pictureBuckets[prevSlot].sealed = true
            if pictureBuckets[prevSlot].pending == 0 {
                emitMs = pictureBuckets[prevSlot].gpuMsSum
                pictureBuckets[prevSlot].active = false
            }
        }
        currentPictureId &+= 1
        if lastUpdateStamp > 0 {
            let interval = (now - lastUpdateStamp) * 1000.0
            if interval > 0.5 && interval < 250.0 {
                latestRenderIntervalMs = interval
                renderSampleCount += 1
            }
        }
        lastUpdateStamp = now
        os_unfair_lock_unlock(lockPtr)
        if emitMs > 0 {
            recordGpuSample(emitMs)
        }
    }

    private func beginRenderTiming() {
        let now = CACurrentMediaTime()
        os_unfair_lock_lock(lockPtr)
        renderStartStamp = now
        os_unfair_lock_unlock(lockPtr)
    }

    private func endRenderTiming() {
        let now = CACurrentMediaTime()
        os_unfair_lock_lock(lockPtr)
        if renderStartStamp > 0 {
            latestEncodeMs = max(0, (now - renderStartStamp) * 1000.0)
        }
        lastRenderStamp = now
        os_unfair_lock_unlock(lockPtr)
    }

    private func forward(_ renderer: SCNSceneRenderer, _ call: (SCNSceneRendererDelegate) -> Void) {
        guard !forwarding else { return }
        forwarding = true
        defer { forwarding = false }
        if let next = forwardedDelegate, next !== self, renderer.delegate !== next {
            call(next)
        }
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard !forwarding else { return }
        recordUpdateTiming()
        forward(renderer) { $0.renderer?(renderer, updateAtTime: time) }
    }

    func renderer(_ renderer: SCNSceneRenderer, didApplyAnimationsAtTime time: TimeInterval) {
        forward(renderer) { $0.renderer?(renderer, didApplyAnimationsAtTime: time) }
    }

    func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
        forward(renderer) { $0.renderer?(renderer, didSimulatePhysicsAtTime: time) }
    }

    func renderer(_ renderer: SCNSceneRenderer, didApplyConstraintsAtTime time: TimeInterval) {
        forward(renderer) { $0.renderer?(renderer, didApplyConstraintsAtTime: time) }
    }

    func renderer(_ renderer: SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {
        guard !forwarding else { return }
        beginRenderTiming()
        forward(renderer) { $0.renderer?(renderer, willRenderScene: scene, atTime: time) }
    }

    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        guard !forwarding else { return }
        endRenderTiming()
        forward(renderer) { $0.renderer?(renderer, didRenderScene: scene, atTime: time) }
    }
}
