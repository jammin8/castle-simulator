import Foundation
import Metal

private func responseAtHalfSecond(fps: Double) -> Double {
    var step = GovernorStep()
    let dt = 1.0 / fps
    var t = 0.0
    step.tick(now: t, gpuMs: 10.0)
    t += dt
    while t <= 0.50 + dt * 0.5 {
        step.tick(now: t, gpuMs: 20.0)
        t += dt
    }
    return step.emaMs
}

@main
struct Governor33Check {
    static func main() {
        var failures: [String] = []
        func check(_ ok: Bool, _ msg: String) {
            if ok {
                print("PASS:", msg)
            } else {
                print("FAIL:", msg)
                failures.append(msg)
            }
        }

        let r30 = responseAtHalfSecond(fps: 30)
        let r60 = responseAtHalfSecond(fps: 60)
        let r120 = responseAtHalfSecond(fps: 120)
        print(String(format: "TAU_0.5S: 30fps=%.2fms 60fps=%.2fms 120fps=%.2fms (ideal=16.32ms)", r30, r60, r120))
        check(abs(r30 - 16.32) < 0.35 && abs(r60 - 16.32) < 0.35 && abs(r120 - 16.32) < 0.35, "0.5s smoothing matches 1-1/e across 30/60/120 fps")
        check(abs(r30 - r120) < 0.35, "smoothing time constant is framerate-independent")

        var step = GovernorStep()
        var t = 0.0
        var changes = 0
        var maxJump = 0
        var minGap = Double.infinity
        var lastAt = -100.0
        while t <= 40.0 {
            let prev = step.tier
            let res = step.tick(now: t, gpuMs: 18.0)
            if res.tierChanged {
                changes += 1
                maxJump = max(maxJump, abs(res.newTier - prev))
                if lastAt >= 0 { minGap = min(minGap, t - lastAt) }
                lastAt = t
            }
            t += 1.0 / 60.0
        }
        check(step.tier == 4 && changes == 4 && maxJump == 1 && minGap >= 3.99, "18ms sustained: 4 steps, +-1 at a time, minGap=\(String(format: "%.2f", minGap))s")

        var silentStep = GovernorStep()
        t = 0.0
        var sawSilence = false
        while t <= 12.0 {
            let res = silentStep.tick(now: t, gpuMs: t < 5.0 ? 18.5 : nil)
            if res.enteredSilence { sawSilence = true }
            t += 0.08
        }
        check(sawSilence && silentStep.isSilent && silentStep.tier == 1, "no chip time holds tier 1 across 80ms main-thread stalls")

        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            check(false, "Metal device unavailable")
            exit(1)
        }
        var realSamples: [Double] = []
        let done = DispatchSemaphore(value: 0)
        for _ in 0..<5 {
            guard let cb = queue.makeCommandBuffer() else { continue }
            cb.addCompletedHandler { buf in
                let ms = (buf.gpuEndTime - buf.gpuStartTime) * 1000.0
                if ms > 0 { realSamples.append(ms) }
                done.signal()
            }
            cb.commit()
            _ = done.wait(timeout: .now() + 2)
        }
        check(realSamples.count == 5, "real MTLCommandBuffer gpuStartTime/gpuEndTime produced \(realSamples.count)/5 samples (mean=\(String(format: "%.3f", realSamples.reduce(0, +) / Double(max(1, realSamples.count))))ms)")

        var liveStep = GovernorStep()
        t = 0.0
        for s in realSamples {
            liveStep.tick(now: t, gpuMs: s)
            t += 1.0 / 60.0
        }
        check(!liveStep.isSilent && liveStep.tier == 0 && liveStep.emaMs > 0, "real MTLCommandBuffer samples drive GovernorStep cleanly (ema=\(String(format: "%.3f", liveStep.emaMs))ms)")

        if !failures.isEmpty {
            print("FAILED COUNT:", failures.count)
            exit(1)
        }
        print("ALL GOVERNOR 33 CHECKS PASSED")
        exit(0)
    }
}
