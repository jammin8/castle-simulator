import AppKit
import QuartzCore
import SceneKit

final class GovernorPart: ScenePart {
    private var governor: Governor?
    private var delegateAttached = false

    var summary: String { governor?.summary ?? "" }

    override func prepare() {
        Governor.warmOccluders()
    }

    override func attach() {
        Governor.loader.captureBaseline()
        governor = Governor(scene: host.scene, eye: host.eye, viewport: host.viewport)
        delegateAttached = false
        bindViewDelegate()
        ScenePart.quality = Governor.recommendedQuality
    }

    override func reset(_ m: Moment) {
        Governor.loader.reset()
        Governor.loader.captureBaseline()
        governor?.reset()
        bindViewDelegate()
        ScenePart.quality = 1
    }

    override func update(_ m: Moment) {
        if !delegateAttached {
            bindViewDelegate()
        }
        let now = m.wall > 0 ? m.wall : CACurrentMediaTime()
        governor?.frame(now)
        ScenePart.quality = Governor.recommendedQuality
    }

    private func bindViewDelegate() {
        guard !delegateAttached, let governor else { return }
        for window in NSApp.windows {
            if let root = window.contentView, let found = findSceneView(in: root) {
                governor.attachDelegate(to: found)
                delegateAttached = true
                return
            }
        }
    }

    private func findSceneView(in view: NSView) -> SCNView? {
        if let scn = view as? SCNView, scn.scene === host.scene {
            return scn
        }
        for sub in view.subviews {
            if let found = findSceneView(in: sub) {
                return found
            }
        }
        return nil
    }
}
