import QuartzCore
import SceneKit
import simd

private final class QueueFinder: NSObject, SCNNodeRendererDelegate {
    let lock = NSLock()
    private var found: MTLCommandQueue?
    var queue: MTLCommandQueue? {
        lock.lock()
        defer { lock.unlock() }
        return found
    }

    func renderNode(_ node: SCNNode, renderer: SCNRenderer, arguments: [String: Any]) {
        guard queue == nil, let next = renderer.commandQueue else { return }
        lock.lock()
        found = next
        lock.unlock()
    }
}

enum ArmyCrew {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var men: [ArmyFigure] = []
    nonisolated(unsafe) private static var holds: [ArmyHold] = []
    nonisolated(unsafe) private static var fallen: [UInt32] = []
    nonisolated(unsafe) private static var stamp = 0

    static func publish(_ men: [ArmyFigure], _ holds: [ArmyHold], fallen: [UInt32] = []) {
        lock.lock()
        self.men = men
        self.holds = holds
        self.fallen.append(contentsOf: fallen)
        stamp += 1
        lock.unlock()
    }

    static func clear() {
        lock.lock()
        men.removeAll()
        holds.removeAll()
        fallen.removeAll()
        stamp += 1
        lock.unlock()
    }

    static var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return stamp
    }

    static func take() -> (men: [ArmyFigure], holds: [ArmyHold], fallen: [UInt32], stamp: Int) {
        lock.lock()
        defer {
            fallen.removeAll()
            lock.unlock()
        }
        return (men, holds, fallen, stamp)
    }
}

final class ArmyPart: ScenePart {
    private var crowd: ArmyCrowd?
    private let finder = QueueFinder()
    private let probe = SCNNode()
    private let lock = NSLock()
    private let store = UnsafeMutablePointer<ArmyFigure>.allocate(capacity: ArmyPart.room)
    private let draft = UnsafeMutablePointer<ArmyFigure>.allocate(capacity: ArmyPart.room)
    private var gone: [UInt32] = [], leaving: [UInt32] = []
    private var count = 0, stamp = 0, drawn = -1, crewed = -1
    private var time = 0.0, bias: Float = 1, size = CGSize(width: 1500, height: 900)
    private var clear = false
    private var shown = simd_float4x4()
    private var gaze: DetailView?
    private var spent = 0.0, worst = 0.0, draws = 0
    private var sure: Float = 1, beat = 0.0, told = false
    private var known = [Bool](repeating: true, count: ArmyPart.companies)
    static let companies = 255
    static let room = 2800
    static let touring = CommandLine.arguments.contains { $0.hasPrefix("--views=") }
    private(set) static var detail: Float = 1

    private func settle(_ want: Float, _ gap: Float) -> Float {
        sure += min(0.08 * gap, max(-0.08 * gap, want - sure))
        return sure
    }


    deinit {
        store.deallocate()
        draft.deallocate()
    }

    override func prepare() {
        precondition(MemoryLayout<ArmyFigure>.stride == MemoryLayout<Crowd.Soldier>.stride)
        crowd = ArmyCrowd(limit: ArmyPart.room)
        crowd?.warmth = CampGlow.map
        crowd?.blind = { [weak self] _, spot in self?.gaze?.occluded(center: spot, radius: 0.6) ?? false }
        gone.reserveCapacity(512)
        leaving.reserveCapacity(512)
    }

    override func attach() {
        guard let crowd else { return }
        host.scene.rootNode.addChildNode(crowd.node)
        for d in crowd.dressings { for shadow in [false, true] { Warmup.also(d.shape, [d.look], shadow: shadow) } }
        probe.name = "army-queue"
        probe.rendererDelegate = finder
        host.eye.addChildNode(probe)
        probe.simdPosition = [0, 0, -2]
        let action = SCNAction.customAction(duration: 3600) { [weak self] _, _ in self?.draw() }
        crowd.node.runAction(.repeatForever(action), forKey: "army")
    }

    override func reset(_ m: Moment) {
        ArmyCrew.clear()
        lock.lock()
        clear = true
        gone.removeAll(keepingCapacity: true)
        count = 0
        for c in known.indices { known[c] = true }
        stamp += 1
        lock.unlock()
    }

    override func update(_ m: Moment) {
        let pixels = host.viewport()
        lock.lock()
        defer { lock.unlock() }
        count = min(ArmyPart.room, m.soldiers.count)
        if count > 0, let from = m.soldiers.baseAddress { memcpy(store, from, count * MemoryLayout<ArmyFigure>.stride) }
        for e in m.blows where e.what == 3 && e.flags & 2 != 0 && gone.count < 512 { gone.append(e.id) }
        let views = Sight.shared.views, open = Sight.shared.open
        for c in 0..<ArmyPart.companies { known[c] = open || c < views.count && views[c].sure }
        time = m.time
        bias = ArmyPart.touring ? 1 : m.quality
        if pixels.width > 1 { size = pixels }
        stamp += 1
    }

    private func draw() {
        guard let crowd, let queue = finder.queue else { return }
        let wall = CACurrentMediaTime(), gap = Float(min(0.25, max(0, wall - beat)))
        beat = wall
        lock.lock()
        let pose = host.eye.presentation.simdWorldTransform
        guard stamp != drawn || pose != shown || ArmyCrew.count != crewed else {
            lock.unlock()
            return
        }
        drawn = stamp
        shown = pose
        var amount = count
        let now = time, pixels = size, sharp = settle(bias, gap), wipe = clear, learned = known
        clear = false
        if amount > 0 { memcpy(draft, store, amount * MemoryLayout<ArmyFigure>.stride) }
        swap(&gone, &leaving)
        lock.unlock()
        let crew = ArmyCrew.take()
        crewed = crew.stamp
        for man in crew.men where amount < ArmyPart.room && (amount == 0 || draft[amount - 1].id < man.id) {
            draft[amount] = man
            amount += 1
        }
        crowd.hold(crew.holds)
        for c in 0..<ArmyPart.companies { crowd.know(c, learned[c]) }
        ArmyPart.detail = sharp
        gaze = DetailView(cameraNode: host.eye, drawableSize: pixels, detailBias: 1, quality: 1)
        if wipe { crowd.empty() }
        if !told, let man = (0..<amount).first(where: { draft[$0].people == 3 && draft[$0].flags & 2 != 0 }) {
            told = true
            NSLog("army: man %u, designed height %.2f m, at %.1f %.1f %.1f", draft[man].id, min(1.075, max(0.95, draft[man].scale)) * 1.76, draft[man].x, draft[man].y, draft[man].z)
        }
        for id in leaving { crowd.fall(id: id) }
        for id in crew.fallen { crowd.fall(id: id) }
        leaving.removeAll(keepingCapacity: true)
        crowd.update(UnsafeBufferPointer(start: draft, count: amount), view: RankView(host.eye, pixels, bias: sharp), time: now, wall: wall, queue: queue)
        let cost = CACurrentMediaTime() - wall
        spent += cost
        worst = max(worst, cost)
        draws += 1
        if draws == 600 {
            NSLog("army: draw mean %.2f ms worst %.2f ms, men %d, lying %d, detail %.2f", spent / 600 * 1000, worst * 1000, amount, crowd.lying, sure)
            spent = 0
            worst = 0
            draws = 0
        }
    }
}
