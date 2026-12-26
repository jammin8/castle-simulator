import Accelerate
import AppKit
import AVFoundation

@main
struct FoleyEvidence {
    static let rate = 48000.0
    static let output = URL(fileURLWithPath: "Build/Evidence/foley", isDirectory: true)
    static let width = 360, height = 144
    static let fftSize = 2048
    static let transform = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD)!
    static let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: fftSize, isHalfWindow: false)

    static func bitmap(_ w: Int, _ h: Int) -> NSBitmapImageRep {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 3, bitsPerPixel: 24)!
    }

    static func analyze(_ clip: [Float], _ name: String, _ sheet: NSBitmapImageRep, _ index: Int) throws -> (Double, Double) {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let wav = try AVAudioFile(forWriting: output.appendingPathComponent(name + ".wav"), settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(clip.count))!
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData![0].update(from: clip, count: clip.count)
        try wav.write(from: buffer)
        let image = bitmap(width, height)
        let zeros = [Float](repeating: 0, count: fftSize)
        var frame = zeros, re = zeros, im = zeros
        var power = 0.0, moment = 0.0
        let bins = (0...height).map { Int(20 * pow(1000.0, Double($0) / Double(height)) * Double(fftSize) / rate) }
        for x in 0..<width {
            let start = (clip.count - fftSize) * x / (width - 1)
            for k in frame.indices { frame[k] = clip[start + k] * window[k] }
            vDSP_DFT_Execute(transform, frame, zeros, &re, &im)
            for k in 1..<(fftSize / 2) {
                let p = Double(re[k] * re[k] + im[k] * im[k])
                power += p
                moment += p * Double(k)
            }
            for y in 0..<height {
                let lo = max(1, bins[y])
                var value: Float = 0
                for k in lo..<max(lo + 1, bins[y + 1]) { value = max(value, re[k] * re[k] + im[k] * im[k]) }
                let b = min(1, max(0, (log10(value + 1e-12) + 4) / 8.5))
                let pixel = image.bitmapData! + 3 * ((height - y - 1) * width + x)
                pixel[0] = UInt8(min(255, 410 * b * b))
                pixel[1] = UInt8(255 * b * b * b)
                pixel[2] = UInt8(195 * sin(b * 3.1))
                if index >= 0 {
                    let row = index / 4 * (height + 2) + height - 1 - y
                    let col = index % 4 * (width + 2) + x
                    (sheet.bitmapData! + 3 * (row * (width + 2) * 4 + col)).update(from: pixel, count: 3)
                }
            }
        }
        try image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
        var remaining = 0.0
        let threshold = Double(vDSP.sumOfSquares(clip)) * 0.001
        var decay = clip.count
        while remaining < threshold && decay > 0 {
            decay -= 1
            remaining += Double(clip[decay] * clip[decay])
        }
        return (moment / power * rate / Double(fftSize), Double(decay) / rate)
    }

    static func main() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let sheet = bitmap((width + 2) * 4, (height + 2) * 6)
        let begin = clock()
        let bank = SoundCue.allCases.map { cue in
            (0..<4).map { synthesizeCue(cue, variant: $0, sampleRate: rate) }
        }
        let seconds = Double(clock() - begin) / Double(CLOCKS_PER_SEC)
        print("96 clips CPU \(seconds) s")
        for (index, cue) in SoundCue.allCases.enumerated() {
            var distance = 2.0, centroid = 0.0, decay = 0.0
            for (v, clip) in bank[index].enumerated() {
                let name = "\(cue.rawValue)-\(v)"
                precondition((0.2...9).contains(Double(clip.count) / rate), name)
                precondition(clip.allSatisfy { $0.isFinite && abs($0) <= 0.9 }, name)
                precondition(abs(clip.first!) < 0.0001 && abs(clip.last!) < 0.0001, name)
                precondition(abs(vDSP.mean(clip)) < 0.00001 && vDSP.rootMeanSquare(clip) > 0.003, name)
                precondition(clip == synthesizeCue(cue, variant: v, sampleRate: rate), name)
                for other in bank[index].prefix(v) {
                    let norm = sqrt(vDSP.sumOfSquares(clip) * vDSP.sumOfSquares(other))
                    distance = min(distance, 1 - Double(vDSP.dot(clip, other) / norm))
                }
                let stats = try analyze(clip, name, sheet, v == 0 ? index : -1)
                centroid += stats.0 / 4
                decay += stats.1 / 4
            }
            print(cue.rawValue, String(format: "energy centroid %.0f Hz, T−30 %.3f s, min cosine distance %.3f", centroid, decay, distance))
            precondition(distance > 0.05, cue.rawValue)
        }
        try sheet.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("overview.png"))
        vDSP_DFT_DestroySetup(transform)
        precondition(seconds < 3)
    }
}
