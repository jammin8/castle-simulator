import Foundation

@main
struct MusicEvidence {
    static let rate = 48000.0
    static let seed: UInt64 = 1207
    static var root = URL(fileURLWithPath: "Build/Evidence/music", isDirectory: true)

    static func export(_ name: String, _ clip: StereoClip) throws {
        var data = Data(capacity: 44 + clip.left.count * 6)
        func word(_ value: Int, _ bytes: Int) { for i in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        data.append(contentsOf: Array("RIFF".utf8)); word(36 + clip.left.count * 6, 4)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); word(16, 4); word(1, 2); word(2, 2)
        word(Int(rate), 4); word(Int(rate) * 6, 4); word(6, 2); word(24, 2)
        data.append(contentsOf: Array("data".utf8)); word(clip.left.count * 6, 4)
        var body = [UInt8]()
        body.reserveCapacity(clip.left.count * 6)
        for i in clip.left.indices {
            for x in [clip.left[i], clip.right[i]] {
                let v = Int32((x * 8388607).rounded())
                body.append(UInt8(truncatingIfNeeded: v)); body.append(UInt8(truncatingIfNeeded: v >> 8)); body.append(UInt8(truncatingIfNeeded: v >> 16))
            }
        }
        data.append(contentsOf: body)
        try data.write(to: root.appendingPathComponent(name + ".wav"))
    }

    static func peak(_ clip: StereoClip) -> Float { zip(clip.left, clip.right).reduce(0) { max($0, abs($1.0), abs($1.1)) } }

    static func seam(_ x: [Float], _ at: Int) -> Double {
        var energy = 0.0
        let low = max(1, at - 4800), high = min(x.count - 1, at + 4800)
        for i in low..<high { energy += pow(Double(x[i] - x[i - 1]), 2) }
        return abs(Double(x[at] - x[at - 1])) / sqrt(energy / Double(high - low) + 1e-14)
    }

    static func seconds(_ work: () throws -> Void) rethrows -> Double {
        let start = clock()
        try work()
        return Double(clock() - start) / Double(CLOCKS_PER_SEC)
    }

    static func same(_ a: StereoClip, _ b: StereoClip) -> Bool { a.left == b.left && a.right == b.right }

    static func layers() throws {
        var clips = [ScoreLayer: StereoClip]()
        let cpu = seconds { for layer in ScoreLayer.allCases { clips[layer] = synthesizeScore(layer, sampleRate: rate) } }
        let bytes = clips.values.reduce(0) { $0 + ($1.left.count + $1.right.count) * 4 }
        print("launch CPU", cpu, "bytes", bytes)
        precondition(cpu < 6 && bytes < 90_000_000)
        for layer in ScoreLayer.allCases {
            let clip = clips[layer]!
            let n = clip.left.count
            precondition(n == Int(rate * 16) && clip.right.count == n && peak(clip) <= 0.8 && peak(clip) > 0.05)
            precondition((clip.left + clip.right).allSatisfy(\.isFinite))
            let wrapped = [clip.left, clip.right].map { seam($0 + $0[..<9600], n) }.max()!
            print("loop", layer.rawValue, "peak", peak(clip), "seam", wrapped)
            precondition(wrapped < 4)
            if layer == .victory || layer == .defeat { precondition(clip.left[0] == 0 && clip.left[n - 1] == 0) }
            try export("layer-" + layer.rawValue, clip)
        }
        precondition(same(clips[.dread]!, synthesizeScore(.dread, sampleRate: rate)))
    }

    static func streams(_ piece: MusicPiece) throws {
        if piece != .victory && piece != .defeat {
            var stream = MusicStream(piece, seed: seed, sampleRate: rate)
            var again = MusicStream(piece, seed: seed, sampleRate: rate)
            var left = [Float](), right = [Float]()
            var worst = 0.0
            var slowest = 0.0
            for k in 0..<8 {
                let moment = MusicMoment(phrase: 16 + k, watch: 3, army: .defenders)
                var clip = StereoClip(left: [], right: [], sampleRate: rate)
                slowest = max(slowest, seconds { clip = stream.render(moment) })
                precondition(clip.left.count == Int(rate * 16) && peak(clip) <= 0.8)
                if k < 2 { precondition(same(clip, again.render(moment))) }
                left += clip.left
                right += clip.right
                if k > 0 { worst = max(worst, seam(left, left.count - clip.left.count), seam(right, left.count - clip.left.count)) }
            }
            print("stream", piece.rawValue, "peak", max(left.map(abs).max()!, right.map(abs).max()!), "worst join", worst, "slowest phrase CPU", slowest)
            precondition(worst < 4 && slowest < 2)
            try export("stream-" + piece.rawValue, StereoClip(left: left, right: right, sampleRate: rate))
        }
    }

    static func night() {
        let hour = 225
        let cells = (0..<hour).map { MusicPlan.cell($0, watch: 1 + $0 / 45, seed: seed) }
        var longest = 0
        for lag in 1..<hour {
            var run = 0
            for i in lag..<hour {
                run = cells[i] == cells[i - lag] ? run + 1 : 0
                longest = max(longest, run)
            }
        }
        print("hour of cells", cells.map(String.init).joined())
        print("longest repeated harmony run", longest, "phrases")
        for watch in 1...5 {
            let steady = (0..<hour).map { MusicPlan.cell($0, watch: watch, seed: seed) }
            precondition(!zip(steady, steady.dropFirst()).contains { $0 == $1 })
        }
        precondition(longest <= 16)
        for order in MusicPlan.watches.joined() { precondition(!zip(order, order.dropFirst() + order.prefix(1)).contains { $0 == $1 }) }
        for cell in MusicPlan.cells {
            for text in [cell.lead, cell.fragment, cell.reply, cell.gut] {
                let end = MusicPlan.notes(text).map { $0.beat + $0.beats }.max()!
                precondition(end <= 14.001, cell.name)
                precondition(MusicPlan.notes(text).allSatisfy { [2, 3, 5, 7, 9, 11, 0].contains(Int($0.pitch) % 12) })
            }
            precondition(abs(MusicPlan.chords(cell.harmony).reduce(0) { $0 + $1.beats } - 14) < 0.001)
        }
        let main = MusicPlan.notes(MusicPlan.watchMotif).map(\.pitch), stone = MusicPlan.notes(MusicPlan.defendersMotif).map(\.pitch)
        precondition(Array(main.reversed()) == stone)
    }

    static func journey() throws {
        let phrase = Int(rate * 16)
        let total = phrase * 15
        var left = [Float](repeating: 0, count: total), right = left
        func add(_ piece: MusicPiece, _ phrases: ClosedRange<Int>, _ gain: (Double) -> Double) {
            var stream = MusicStream(piece, seed: seed, sampleRate: rate)
            func lay(_ clip: StereoClip, _ at: Int) {
                for i in clip.left.indices where at + i < total {
                    let g = Float(gain(Double(at + i) / rate))
                    left[at + i] += clip.left[i] * g
                    right[at + i] += clip.right[i] * g
                }
            }
            for k in phrases {
                let watch = k < 3 ? 2 : k < 11 ? 3 : 5
                lay(stream.render(MusicMoment(phrase: 41 + k, watch: watch, army: .defenders)), k * phrase)
            }
            lay(stream.release(), (phrases.upperBound + 1) * phrase)
        }
        func smooth(_ x: Double) -> Double { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }
        func tension(_ t: Double) -> Double { 3 * (0.12 + 0.3 * smooth((t - 64) / 40) + 0.3 * smooth((t - 104) / 24) + 0.28 * smooth((t - 138) / 26)) }
        let action = { (t: Double) in smooth((t - 44) / 10) * (1 - smooth((t - 172) / 10)) }
        add(.lull, 0...3) { 1 - smooth(($0 - 50) / 14) }
        for (n, layer) in [MusicPiece.dread, .march, .battle, .desperation].enumerated() {
            add(layer, 2...10) { sqrt(max(0, 1 - abs(tension($0) - Double(n)))) * action($0) }
        }
        add(.dawn, 11...14) { 1 - smooth(($0 - 236) / 4) }
        let clip = StereoClip(left: left, right: right, sampleRate: rate)
        print("mix peak", peak(clip))
        precondition(peak(clip) <= 0.8)
        try export("mix-lull-build-battle-dawn", clip)
    }

    static func instruments() throws {
        for instrument in MusicInstrument.allCases {
            let line = instrument == .flute ? "A4:2.5 G4:0.5 B4:4 Eb4:3 D4:4" : instrument == .gut ? "D2:2 A2:2 D3:3 F3:2 G3:2 B3:3" : MusicPlan.watchMotif
            try export("instrument-" + instrument.rawValue, auditionMusic(instrument, line: line, sampleRate: rate))
        }
    }

    static func main() throws {
        if CommandLine.arguments.count > 1 { root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        setvbuf(stdout, nil, _IOLBF, 0)
        let part = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "all"
        if part == "all" || part == "plan" { night() }
        if part == "all" || part == "layers" { try layers() }
        for piece in MusicPiece.allCases where part == "all" || part == piece.rawValue { try streams(piece) }
        if part == "all" || part == "instruments" { try instruments() }
        if part == "all" || part == "mix" { try journey() }
        print("passed", part)
    }
}
