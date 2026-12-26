import Metal
import QuartzCore
import SceneKit

struct PartHost {
    let scene: SCNScene
    let eye: SCNNode
    let ground: (Float, Float) -> Float
    let viewport: () -> CGSize
    var queue: MTLCommandQueue?
}

struct Moment {
    var stage = Stage()
    var siege: Siege?
    var plan: Nightfall?
    var masonry: MasonryLink?
    var fire: FireLink?
    var beasts: [Beasts.Pose] = []
    var jets: [Beasts.Jet] = []
    var trolls: [Int: Double] = [:]
    var news: [Siege.Event] = []
    var time = 0.0
    var dt = 0.0
    var wall = 0.0
    var paused = false
    var eye = SIMD3<Float>.zero
    var forward = SIMD3<Float>(0, 0, -1)
    var focus = SIMD3<Float>.zero
    var distance = 100.0
    var sky = WeatherState()
    var soldiers = UnsafeBufferPointer<Crowd.Soldier>(start: nil, count: 0)
    var blows = UnsafeBufferPointer<Crowd.Event>(start: nil, count: 0)
    var chosen: Set<Int> = []
    var quality: Float = 1
    var night: Double { stage.night }
}

class ScenePart {
    static var quality: Float = 1
    static var gaze: ((Siege, WeatherState, Bool) -> Stage)?
    let host: PartHost
    required init(_ host: PartHost) { self.host = host }
    func prepare() {}
    func attach() {}
    func reset(_ m: Moment) {}
    func update(_ m: Moment) {}
}

final class PartList {
    struct Entry { let name: String; let part: ScenePart; var cost = 0.0; var worst = 0.0 }
    private(set) var entries: [Entry] = []
    private(set) var frames = 0
    private var attached = false

    init(_ kinds: [(name: String, type: ScenePart.Type)], host: PartHost, arguments: [String] = CommandLine.arguments) {
        func names(_ key: String) -> Set<String>? {
            arguments.first { $0.hasPrefix(key) }.map { Set($0.dropFirst(key.count).lowercased().split(separator: ",").map(String.init)) }
        }
        let only = names("--only="), without = names("--without=") ?? []
        for kind in kinds {
            let name = kind.name.lowercased()
            guard only?.contains(name) ?? true, !without.contains(name) else { continue }
            entries.append(Entry(name: kind.name, part: kind.type.init(host)))
        }
    }

    func has(_ name: String) -> Bool { entries.contains { $0.name.lowercased() == name.lowercased() } }

    func load() {
        let parts = entries
        var spent = [Double](repeating: 0, count: parts.count)
        spent.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: parts.count) { i in
                let from = CACurrentMediaTime()
                Offstage.build { parts[i].part.prepare() }
                out[i] = CACurrentMediaTime() - from
            }
        }
        for (i, entry) in parts.enumerated() {
            let from = CACurrentMediaTime()
            entry.part.attach()
            print("part", entry.name, "prepare", Int(spent[i] * 1000), "ms attach", Int((CACurrentMediaTime() - from) * 1000), "ms")
        }
        attached = true
    }

    func reset(_ m: Moment) { entries.forEach { $0.part.reset(m) } }

    func update(_ m: Moment) {
        guard attached else { return }
        frames += 1
        for i in entries.indices {
            let from = CACurrentMediaTime()
            entries[i].part.update(m)
            let spent = (CACurrentMediaTime() - from) * 1000
            entries[i].cost += spent
            entries[i].worst = max(entries[i].worst, spent)
        }
    }

    func report() {
        for e in entries where frames > 0 {
            print("part", e.name, String(format: "main thread %.3f ms a frame, worst %.2f", e.cost / Double(frames), e.worst))
        }
    }

    func clearCosts() {
        frames = 0
        for i in entries.indices { entries[i].cost = 0; entries[i].worst = 0 }
    }
}
