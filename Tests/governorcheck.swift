import Cocoa
import Metal
import QuartzCore
import SceneKit
import simd

enum Game {
    static let sieging = true
}

final class ProxyDelegate: NSObject, SCNSceneRendererDelegate {
    var updates = 0
    var didRenders = 0

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        updates += 1
    }

    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        didRenders += 1
    }
}

private func makePassthroughTechnique() -> SCNTechnique? {
    let dict: [String: Any] = [
        "passes": [
            "scenePass": [
                "draw": "DRAW_SCENE",
                "outputs": ["color": "COLOR"]
            ]
        ],
        "sequence": ["scenePass"],
        "symbols": [:]
    ]
    return SCNTechnique(dictionary: dict)
}

private func makeTestScene() -> (SCNScene, SCNNode, SCNLight) {
    let scene = SCNScene()
    let box = SCNBox(width: 2, height: 2, length: 2, chamferRadius: 0)
    box.firstMaterial?.lightingModel = .physicallyBased
    box.firstMaterial?.diffuse.contents = NSColor.gray
    let node = SCNNode(geometry: box)
    node.position = SCNVector3(0, 0, -8)
    scene.rootNode.addChildNode(node)

    let light = SCNLight()
    light.type = .directional
    light.castsShadow = true
    light.shadowMapSize = CGSize(width: 2048, height: 2048)
    light.shadowCascadeCount = 3
    let lightNode = SCNNode()
    lightNode.light = light
    lightNode.eulerAngles = SCNVector3(-0.7, 0.4, 0)
    scene.rootNode.addChildNode(lightNode)

    let eye = SCNNode()
    eye.camera = SCNCamera()
    eye.camera?.fieldOfView = 48
    eye.position = SCNVector3(0, 1, 0)
    scene.rootNode.addChildNode(eye)
    return (scene, eye, light)
}

private func runLoop(seconds: Double, onTick: ((Double) -> Void)? = nil) {
    let end = CACurrentMediaTime() + seconds
    while CACurrentMediaTime() < end {
        onTick?(CACurrentMediaTime())
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.015))
    }
}

@main
struct GovernorCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        var failures: [String] = []
        func check(_ cond: Bool, _ msg: String) {
            if cond {
                print("PASS:", msg)
            } else {
                print("FAIL:", msg)
                failures.append(msg)
            }
        }

        if CommandLine.arguments.contains("--check-still") {
            check(Governor.still, "still mode enabled when --views= passed without --govern")
            let s = SCNScene()
            let c = SCNNode()
            c.camera = SCNCamera()
            c.camera?.fieldOfView = 48.0
            c.position = SCNVector3(0, 10, 40)
            s.rootNode.addChildNode(c)
            let g = Governor(scene: s, eye: c, viewport: { CGSize(width: 3024, height: 1964) })
            g.thermalStateProvider = { .critical }
            g.logHandler = { _ in }
            var now = 10.0
            while now <= 16.0 {
                g.recordGpuTime(28.0)
                g.frame(now)
                now += 1.0 / 60.0
            }
            let fullScale = Float(1964.0 / (2.0 * tan((48.0 * .pi / 180.0) * 0.5)))
            check(g.currentTier == 0 && g.isPictureSilent, "still + 28ms GPU + critical heat: stays tier 0 and silent (\(g.summary))")
            check(abs(g.quality - 1.0) < 1e-6 && abs(Governor.recommendedQuality - 1.0) < 1e-4, "still + heat: quality stays 1.0")
            check(abs(g.detailBias - 1.0) < 1e-6 && abs(Governor.detail.detailBias - 1.0) < 1e-4, "still + heat: detailBias stays 1.0")
            check(abs(Governor.scale - fullScale) < 1.0, "still + heat: lens scale stays full (\(Governor.scale) vs \(fullScale))")
            if !failures.isEmpty { exit(1) }
            print("ALL STILL CHECKS PASSED")
            exit(0)
        }

        let (scene1, eye1, light1) = makeTestScene()
        let rect = NSRect(x: 0, y: 0, width: 320, height: 200)
        let win = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        let view = SCNView(frame: rect, options: nil)
        view.scene = scene1
        view.pointOfView = eye1
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .none
        view.wantsLayer = true
        view.layer?.contentsScale = 2.0
        view.isPlaying = true
        let proxy = ProxyDelegate()
        view.delegate = proxy
        win.contentView = view
        win.orderFront(nil)

        let gov = Governor(view: view)
        var logs: [String] = []
        gov.logHandler = { logs.append($0) }

        let tech = makePassthroughTechnique()
        check(tech != nil, "created passthrough SCNTechnique")
        eye1.camera?.technique = tech

        runLoop(seconds: 0.9) { now in
            gov.frame(now)
        }
        let techSummary = gov.summary
        print("TECHNIQUE_GPU:", techSummary, "updates=\(proxy.updates) didRenders=\(proxy.didRenders)")
        check(proxy.updates >= 15, "with technique: delegate forwarding keeps updateAtTime alive (\(proxy.updates))")
        check(proxy.didRenders <= 1, "with technique: didRenderScene suppressed as expected (\(proxy.didRenders))")
        check(techSummary.contains("src=MTLCommandBuffer"), "Rule 2: GpuTimeProbe captures real MTLCommandBuffer GPU time even with SCNTechnique")
        check(!techSummary.contains(" n=0)") && !techSummary.contains(" n=1)") && !techSummary.contains(" n=2)") && !techSummary.contains(" n=3)") && !techSummary.contains(" n=4)"), "Rule 2: GpuTimeProbe captures pooled command buffers every frame (no address-reuse drops)")
        check(!gov.isPictureSilent, "Rule 2: not silent while SCNView renders with SCNTechnique")

        view.isPlaying = false
        view.rendersContinuously = false
        let logsBeforeSilence = logs.count
        runLoop(seconds: 1.25) { now in
            gov.frame(now)
        }
        let silentSummary = gov.summary
        let silenceLogs = Array(logs.dropFirst(logsBeforeSilence))
        print("SILENT_GPU:", silentSummary, "logs=\(silenceLogs)")
        check(gov.isPictureSilent && silentSummary.contains("src=silent"), "Rule 2: no GPU time for >1.0s enters silence")
        check(gov.currentTier == 0 && abs(gov.quality - 1.0) < 1e-6, "Rule 2: holds tier 0 when no GPU time heard")
        check(silenceLogs.count == 1 && silenceLogs[0].contains("no GPU time"), "Rule 2: logs GPU silence exactly once")

        view.isPlaying = true
        runLoop(seconds: 0.45) { now in
            gov.frame(now)
        }
        check(!gov.isPictureSilent && logs.last?.contains("resumed") == true, "Rule 2: resumes GPU timing and logs recovery")

        for t in [1, 2, 3, 4, 0] {
            gov.forceTier(t, atCut: true)
            check(view.antialiasingMode == .none, "Rule 1 tier \(t): antialiasingMode untouched")
            check(abs(light1.shadowMapSize.width - 2048) < 1, "Rule 1 tier \(t): shadowMapSize untouched (2048)")
            check(light1.shadowCascadeCount == 3, "Rule 1 tier \(t): shadowCascadeCount untouched (3)")
            check(abs((view.layer?.contentsScale ?? 0) - 2.0) < 0.01, "Rule 1 tier \(t): contentsScale untouched (2.0)")
        }

        view.isPlaying = true
        gov.forceTier(2, atCut: true)
        gov.reset()
        check(Governor.footprint() > 10 << 20, "footprint read")
        win.orderOut(nil)

        let (scene2, eye2, _) = makeTestScene()
        var far = 1.0, near = 1.0
        let hgov = Governor(scene: scene2, eye: eye2) { CGSize(width: 3024, height: 1964) }
        hgov.attach(owner: scene2, .far) { far = $0 }
        hgov.attach(owner: eye2, .near) { near = $0 }
        var hlogs: [String] = []
        hgov.logHandler = { hlogs.append($0) }
        var t = 100.0
        for _ in 0..<450 {
            hgov.recordGpuTime(18.5)
            hgov.frame(t)
            t += 1.0 / 60.0
        }
        let steppedTier = hgov.currentTier
        check(steppedTier >= 1, "GPU over-budget stepped down to tier \(steppedTier)")
        check(hgov.summary.contains("src=MTLCommandBuffer"), "recordGpuTime reports src=MTLCommandBuffer")
        check(hlogs.contains { $0.contains("step 0 -> 1") && $0.contains("gpu=") && $0.contains("reason=over-budget") }, "Rule 3: logs step, chip time, and reason on step change (\(hlogs))")

        check(far <= 0.51 && near == 1 && Governor.recommendedQuality == 1, "first step gives up far things only (far \(far), near \(near))")
        let logCountBefore = hlogs.count
        var heldTier = steppedTier
        var heldQuality = hgov.quality
        var heldBias = hgov.detailBias
        var capturedHold = false
        for _ in 0..<120 {
            hgov.frame(t)
            if hgov.isPictureSilent && !capturedHold {
                capturedHold = true
                heldTier = hgov.currentTier
                heldQuality = hgov.quality
                heldBias = hgov.detailBias
            }
            t += 0.08
        }
        check(hgov.isPictureSilent, "Rule 2: enters silence after 1.0s without GPU time")
        check(hlogs.count == logCountBefore + 1, "Rule 2: logs silence once across 9.6s")
        check(hgov.currentTier == steppedTier && hgov.currentTier == heldTier && abs(hgov.quality - heldQuality) < 1e-6 && abs(hgov.detailBias - heldBias) < 1e-6, "Rule 2: held tier \(steppedTier) and quality/bias frozen during silence")

        hgov.reset()
        t = 200.0
        for _ in 0..<120 {
            hgov.recordGpuTime(9.0)
            hgov.frame(t)
            t += 0.12
        }
        check(hgov.currentTier == 0 && abs(hgov.quality - 1.0) < 1e-6, "Rule 2: 120ms main-thread stalls with 9ms GPU time hold tier 0")

        var legacyWalls: [WallBarrier] = []
        var legacyCuts: [GateCutout] = []
        for w in Site.walls {
            let a = SIMD2<Float>(Float(w.from.x), Float(w.from.z))
            let b = SIMD2<Float>(Float(w.to.x), Float(w.to.z))
            let ab = b - a
            let lenSq = max(1e-6, simd_length_squared(ab))
            let len = sqrt(lenSq)
            let mid = (a + b) * 0.5
            let base = min(Float(Site.height(w.from.x, w.from.z)), min(Float(Site.height(w.to.x, w.to.z)), Float(Site.height(Double(mid.x), Double(mid.y)))))
            let top = base + Float(w.height) - 0.75
            let start = legacyCuts.count
            for g in Site.gates where g.ring == w.ring {
                let gp = SIMD2<Float>(Float(g.at.x), Float(g.at.z))
                let u = max(0, min(1, simd_dot(gp - a, ab) / lenSq))
                let proj = a + ab * u
                if simd_distance(gp, proj) <= Float(w.thickness) + 2.5 {
                    legacyCuts.append(GateCutout(along: u * len, halfWidth: Float(g.width) * 0.65))
                }
            }
            legacyWalls.append(WallBarrier(
                a: a, b: b, ab: ab, lengthSq: lenSq, length: len,
                topY: top, gateStart: start, gateCount: legacyCuts.count - start,
                trimStart: true, trimEnd: true
            ))
        }
        let curWalls = SiteOccluder.walls
        let curCuts = SiteOccluder.cutouts
        check(curWalls.count == legacyWalls.count && curCuts.count == legacyCuts.count, "W127 parity: barrier/cutout counts match (\(curWalls.count)/\(curCuts.count))")
        var maxDelta: Float = 0
        for i in 0..<min(curWalls.count, legacyWalls.count) {
            let c = curWalls[i], l = legacyWalls[i]
            maxDelta = max(maxDelta, max(simd_distance(c.a, l.a), simd_distance(c.b, l.b)))
            maxDelta = max(maxDelta, max(abs(c.topY - l.topY), abs(c.length - l.length)))
            check(c.gateStart == l.gateStart && c.gateCount == l.gateCount && c.trimStart == l.trimStart && c.trimEnd == l.trimEnd, "W127 parity: wall \(i) gates/margins match")
        }
        for i in 0..<min(curCuts.count, legacyCuts.count) {
            maxDelta = max(maxDelta, max(abs(curCuts[i].along - legacyCuts[i].along), abs(curCuts[i].halfWidth - legacyCuts[i].halfWidth)))
        }
        check(maxDelta < 1e-4, "W127 parity: max geometric/topY/gate delta \(maxDelta) < 1e-4")

        var rayMismatches = 0
        let sampleEyes: [SIMD3<Float>] = [
            SIMD3(0, 2, 30), SIMD3(-30, 2, 20), SIMD3(30, 2, 20),
            SIMD3(-75, 16, -35), SIMD3(75, 4, -35), SIMD3(8, 18, -120)
        ]
        for eye in sampleEyes {
            for gx in stride(from: -60, through: 60, by: 15) {
                for gz in stride(from: -105, through: 10, by: 15) {
                    let pt = SIMD3<Float>(Float(gx), Float(Site.height(Double(gx), Double(gz))) + 1.0, Float(gz))
                    if SiteOccluder.occluded(eye: eye, center: pt, radius: 1.0, walls: curWalls, cutouts: curCuts) !=
                        SiteOccluder.occluded(eye: eye, center: pt, radius: 1.0, walls: legacyWalls, cutouts: legacyCuts) {
                        rayMismatches += 1
                    }
                }
            }
        }
        check(rayMismatches == 0, "W127 parity: 0 occlusion mismatches across \(sampleEyes.count * 72) rays")

        let bentLines = Site.walls.map { w -> [Site.Spot] in
            w.id == 0 ? [w.from, Site.Spot(-15, -6.2), w.to] : [w.from, w.to]
        }
        let bentCourse = Site.Course(walls: Site.walls, lines: bentLines, walks: Site.walls.map { _ in [Double]() }, gates: Site.gates)
        let (bWalls, bCuts) = SiteOccluder.buildBarriers(course: bentCourse, gates: Site.gates) { p, wall in
            let f = bentCourse.foot(p, on: wall), g = bentCourse.legs[f.leg]
            return g.walk ?? Site.height(f.at.x, f.at.z) + g.height
        }
        check(bWalls.count == legacyWalls.count + 1 && bWalls[0].trimStart && !bWalls[0].trimEnd && !bWalls[1].trimStart && bWalls[1].trimEnd, "W127 bent: 2-leg bent wall has outer margins only")
        let bentEye = SIMD3<Float>(-15, 2, 20)
        check(!SiteOccluder.occluded(eye: bentEye, center: SIMD3<Float>(-15, 1, -2.5), radius: 0.5, walls: bWalls, cutouts: bCuts), "W127 bent: 6.2m strip in front of bent leg is NOT occluded")
        check(SiteOccluder.occluded(eye: bentEye, center: SIMD3<Float>(-22, 1, -12.0), radius: 0.5, walls: bWalls, cutouts: bCuts), "W127 bent: behind bent leg IS occluded")
        check(SiteOccluder.occluded(eye: bentEye, center: SIMD3<Float>(-15, 1, -14.0), radius: 0.5, walls: bWalls, cutouts: bCuts), "W127 bent: behind interior bend vertex IS occluded")

        let hotScene = SCNScene()
        let hotCamNode = SCNNode()
        let hotCam = SCNCamera()
        hotCam.fieldOfView = 48.0
        hotCamNode.camera = hotCam
        hotCamNode.position = SCNVector3(0, 10, 40)
        hotScene.rootNode.addChildNode(hotCamNode)
        let hotGov = Governor(scene: hotScene, eye: hotCamNode, viewport: { CGSize(width: 3024, height: 1964) })
        hotGov.thermalStateProvider = { .critical }
        hotGov.logHandler = { _ in }
        var hotT = 100.0
        while hotT <= 105.0 {
            hotGov.frame(hotT)
            hotT += 1.0 / 60.0
        }
        let expectedFullScale = Float(1964.0 / (2.0 * tan((48.0 * .pi / 180.0) * 0.5)))
        check(hotGov.summary.contains("tier=0/4") && hotGov.summary.contains("src=silent"), "silent + critical heat: holds tier 0 and enters silence (\(hotGov.summary))")
        check(abs(Governor.recommendedQuality - 1.0) < 1e-4, "silent + critical heat: quality stays 1.0 (\(Governor.recommendedQuality))")
        check(abs(Governor.detail.detailBias - 1.0) < 1e-4, "silent + critical heat: detailBias stays 1.0 (\(Governor.detail.detailBias))")
        check(abs(Governor.scale - expectedFullScale) < 1.0, "silent + critical heat: lens scale stays full (\(Governor.scale) vs \(expectedFullScale))")

        if !failures.isEmpty {
            print("FAILED COUNT:", failures.count)
            exit(1)
        }
        print("ALL GOVERNOR CHECKS PASSED")
        exit(0)
    }
}
