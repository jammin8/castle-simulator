import Foundation
#if os(macOS)
import Accelerate
import AppKit
import AVFoundation
#endif

@main
struct SoundEvidence {
    static let root = URL(fileURLWithPath: "Build/Evidence/score", isDirectory: true)
    static let rate = 48000.0

    static func export(_ name: String, _ clip: StereoClip) throws {
        #if os(Linux)
        let raw = root.appendingPathComponent(name + ".f32")
        var interleaved = [Float]()
        interleaved.reserveCapacity(clip.left.count * 2)
        for i in clip.left.indices {
            interleaved.append(clip.left[i])
            interleaved.append(clip.right[i])
        }
        try interleaved.withUnsafeBytes { try Data($0).write(to: raw) }
        defer { try? FileManager.default.removeItem(at: raw) }
        let encoder = Process()
        encoder.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        encoder.arguments = ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", "48000", "-ac", "2", "-i", raw.path,
                             "-filter_complex", "[0:a]showspectrumpic=s=512x192:legend=0:fscale=log[image]",
                             "-map", "0:a", "-c:a", "pcm_f32le", root.appendingPathComponent(name + ".wav").path,
                             "-map", "[image]", "-frames:v", "1", root.appendingPathComponent(name + ".png").path]
        try encoder.run()
        encoder.waitUntilExit()
        precondition(encoder.terminationStatus == 0)
        #else
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let frames = AVAudioFrameCount(clip.left.count)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        buffer.floatChannelData![0].update(from: clip.left, count: Int(frames))
        buffer.floatChannelData![1].update(from: clip.right, count: Int(frames))
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let file = try AVAudioFile(forWriting: root.appendingPathComponent(name + ".wav"), settings: settings)
        try file.write(from: buffer)
        let width = 512
        let height = 192
        let size = 2048
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 3, bitsPerPixel: 24)!
        let pixels = bitmap.bitmapData!
        let fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        defer { vDSP_destroy_fftsetup(fft) }
        var real = [Float](repeating: 0, count: size)
        var imaginary = real
        var window = real
        vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_NORM))
        for x in 0..<width {
            let start = x * (clip.left.count - size) / (width - 1)
            for i in 0..<size {
                real[i] = window[i] * clip.left[start + i]
                imaginary[i] = window[i] * clip.right[start + i]
            }
            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { im in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: im.baseAddress!)
                    vDSP_fft_zip(fft, &split, 1, 11, FFTDirection(FFT_FORWARD))
                }
            }
            for y in 0..<height {
                let lo = Int(pow(1024.0, Double(y) / Double(height)))
                let hi = max(lo + 1, Int(pow(1024.0, Double(y + 1) / Double(height))))
                var power: Float = 0
                for i in lo..<hi {
                    power += real[i] * real[i] + imaginary[i] * imaginary[i] + real[size-i] * real[size-i] + imaginary[size-i] * imaginary[size-i]
                }
                let value = min(1, max(0, (10 * log10(power / Float(hi-lo) + 1e-9) + 44) / 87))
                let p = ((height - y - 1) * width + x) * 3
                pixels[p] = UInt8(255 * value * value)
                pixels[p+1] = UInt8(229 * value)
                pixels[p+2] = UInt8(190 * sqrt(value))
            }
        }
        try bitmap.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name + ".png"))
        #endif
    }

    static func main() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let start = clock()
        var clips = AmbientBed.allCases.map { ($0.rawValue, synthesizeBed($0, sampleRate: rate), false) }
        clips += ScoreLayer.allCases.map { ("effect-" + $0.rawValue, synthesizeScore($0, sampleRate: rate), $0 == .victory || $0 == .defeat) }
        let cpu = Double(clock() - start) / Double(CLOCKS_PER_SEC)
        let bytes = clips.reduce(0) { $0 + ($1.1.left.count + $1.1.right.count) * MemoryLayout<Float>.stride }
        print("CPU seconds", cpu, "PCM bytes", bytes)
        precondition(cpu < 6 && bytes < 90_000_000)
        for (name, clip, ending) in clips {
            let n = clip.left.count
            precondition(clip.sampleRate == rate && n == clip.right.count)
            let seconds = Double(n) / rate
            precondition(ending ? (10...18).contains(seconds) : name.hasPrefix("effect-") ? seconds == 16 : (20...30).contains(seconds))
            var seam = 0.0
            var dc = 0.0
            var peak: Float = 0
            for channel in [clip.left, clip.right] {
                var sum = 0.0
                var deltaEnergy = 0.0
                for i in channel.indices {
                    precondition(channel[i].isFinite)
                    sum += Double(channel[i])
                    peak = max(peak, abs(channel[i]))
                    if i > 0 {
                        let d = Double(channel[i] - channel[i-1])
                        deltaEnergy += d * d
                    }
                }
                dc = max(dc, abs(sum / Double(n)))
                let jump = abs(Double(channel[0] - channel[n-1]))
                seam = max(seam, jump / sqrt(deltaEnergy / Double(n-1)))
                if ending { precondition(channel[0] == 0 && channel[n-1] == 0) }
            }
            var cross = 0.0
            var leftEnergy = 0.0
            var rightEnergy = 0.0
            for i in clip.left.indices {
                let l = Double(clip.left[i])
                let r = Double(clip.right[i])
                cross += l * r
                leftEnergy += l * l
                rightEnergy += r * r
            }
            let correlation = cross / sqrt(leftEnergy * rightEnergy)
            print(name, seconds, "peak", peak, "DC", dc, "seam/RMS step", seam, "correlation", correlation)
            precondition(peak <= 0.8 && peak > 0.05 && dc < 1e-6 && seam < 5 && abs(correlation) < 0.85)
            try export(name, clip)
        }
    }
}
