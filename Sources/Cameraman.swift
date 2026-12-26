import Foundation

final class Cameraman {
    struct Shot {
        var pose: CameraPose
        var lens = 48.0
        var sway = (yaw: 0.0, pitch: 0.0, roll: 0.0)
        var sharp = SIMD3<Double>.zero
        var tempo = 1.0
        var cut = 0
        var portrait = false
    }

    struct Note {
        var kind: String
        var x: Double
        var z: Double
        var weight: Double
    }

    private struct Frame {
        var time: Double
        var cut: Int
        var shot: Shot
    }

    private struct Job {
        var stage: Stage
        var time: Double
        var reset = false
        var watch: CameraPose?
        var touch: (pose: CameraPose, time: Double)?
        var notes: [Note] = []
    }

    let director = Director()
    var ahead = 0.12
    var waits = false
    private(set) var clock = 100.0
    private(set) var late = 0
    private(set) var shot: Shot?
    var filming: Bool { shot != nil }
    var tempo: Double { shot?.tempo ?? 1 }

    private let queue = DispatchQueue(label: "cameraman", qos: .userInitiated)
    private let lock = NSLock()
    private var frames: [Frame] = []
    private var waiting: Job?
    private var working = false
    private var roll = 0
    private var issued: CameraPose?
    private var seen: CameraPose?
    private var touched = -Double.infinity
    private var called = -Double.infinity
    private var fresh = true
    private var resting = true
    private var pressed = false

    func prepare(ground: @escaping (Double, Double) -> Double) {
        queue.sync {
            director.terrain = ground
            director.prepare()
        }
    }

    func reset() {
        lock.withLock {
            roll += 1
            frames.removeAll()
            waiting = nil
        }
        issued = nil
        seen = nil
        shot = nil
        touched = -.infinity
        called = -.infinity
        fresh = true
        resting = true
        pressed = false
    }

    func touch() { pressed = true }

    func rest() {
        resting = true
        pressed = false
        shot = nil
    }

    private func yield(_ camera: CameraPose) {
        touched = clock
        seen = camera
        issued = nil
        shot = nil
    }

    func film(_ stage: Stage, camera: CameraPose, wall: Double, paused: Bool = false, notes: [Note] = []) -> CameraPose? {
        let gap = wall - called, begins = resting
        called = wall
        resting = false
        if !paused && !begins { clock += min(0.1, max(0, gap)) }
        var job = Job(stage: stage, time: clock + ahead, notes: notes)
        if begins {
            lock.withLock {
                roll += 1
                frames.removeAll()
                waiting = nil
            }
            touched = -.infinity
            issued = nil
            shot = nil
            if fresh && stage.time < 5 { job.reset = true } else { job.watch = camera }
            fresh = false
            seen = camera
        }
        if pressed || (!begins && (issued ?? seen).map { Cameraman.moved($0, camera) } ?? false) {
            pressed = false
            yield(camera)
            job.touch = (camera, clock)
        }
        send(job)
        guard clock - touched >= Director.idle else { return nil }
        guard let next = pick() else { return nil }
        shot = next
        issued = next.pose
        seen = nil
        return next.pose
    }

    private static func moved(_ a: CameraPose, _ b: CameraPose) -> Bool {
        abs(a.x - b.x) > 1e-4 || abs(a.z - b.z) > 1e-4 || abs(a.rise - b.rise) > 1e-4 || abs(a.angle - b.angle) > 1e-6 || abs(a.pitch - b.pitch) > 1e-6 || abs(a.distance - b.distance) > 1e-4
    }

    private func send(_ job: Job) {
        let idle: Bool = lock.withLock {
            var next = job
            if let old = waiting {
                next.reset = next.reset || old.reset
                next.watch = next.watch ?? old.watch
                next.touch = next.touch ?? old.touch
                next.notes = old.notes + next.notes
            }
            waiting = next
            if working { return false }
            working = true
            return true
        }
        guard idle else { return }
        if waits { queue.sync { work() } } else { queue.async { self.work() } }
    }

    private func work() {
        while true {
            let next: (Job, Int)? = lock.withLock {
                guard let job = waiting else {
                    working = false
                    return nil
                }
                waiting = nil
                return (job, roll)
            }
            guard let (job, number) = next else { return }
            if job.reset { director.reset() }
            if let pose = job.watch { director.watch(from: pose, time: job.time) }
            if let touch = job.touch { director.takeOver(touch.pose, time: touch.time) }
            for n in job.notes { director.note(n.kind, x: n.x, z: n.z, weight: n.weight, time: job.time) }
            let pose = director.shot(job.stage, time: job.time), s = director.sharp
            let shot = Shot(pose: pose, lens: director.lens, sway: director.sway, sharp: SIMD3(s.x, s.y, s.z), tempo: director.tempo, cut: director.cuts, portrait: director.portrait)
            lock.withLock {
                guard number == roll else { return }
                if let last = frames.last, last.time >= job.time { frames.removeLast() }
                frames.append(Frame(time: job.time, cut: director.cuts, shot: shot))
                if frames.count > 240 { frames.removeFirst(frames.count - 240) }
            }
        }
    }

    private func pick() -> Shot? {
        lock.withLock {
            guard let i = frames.lastIndex(where: { $0.time <= clock }) else { return nil }
            if i > 0 { frames.removeFirst(i) }
            let a = frames[0]
            guard frames.count > 1 else {
                if clock - a.time > 0.02 { late += 1 }
                return a.shot
            }
            let b = frames[1]
            guard b.cut == a.cut, b.time > a.time else { return a.shot }
            let t = min(1, max(0, (clock - a.time) / (b.time - a.time)))
            var s = a.shot
            func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
            let p = a.shot.pose, q = b.shot.pose
            s.pose = CameraPose(x: mix(p.x, q.x), z: mix(p.z, q.z), rise: mix(p.rise, q.rise), angle: p.angle + atan2(sin(q.angle - p.angle), cos(q.angle - p.angle)) * t, pitch: mix(p.pitch, q.pitch), distance: mix(p.distance, q.distance))
            s.lens = mix(a.shot.lens, b.shot.lens)
            s.sway = (mix(a.shot.sway.yaw, b.shot.sway.yaw), mix(a.shot.sway.pitch, b.shot.sway.pitch), mix(a.shot.sway.roll, b.shot.sway.roll))
            s.sharp = a.shot.sharp + (b.shot.sharp - a.shot.sharp) * t
            return s
        }
    }
}
