import Foundation

private struct SignalRun {
    var transitions: [(time: Double, from: Int, to: Int)] = []
    var enteredSilenceAt: [Double] = []
    var exitedSilenceAt: [Double] = []
    var finalTier: Int = 0
    var maxStepJump: Int = 0
    var minGapSeconds: Double = .infinity
}

private func runSignal(
    duration: Double,
    dt: Double = 1.0 / 60.0,
    minTier: (Double) -> Int = { _ in 0 },
    late: (Double, Int) -> Int = { _, _ in 0 },
    sample: (Double, Int) -> Double?
) -> SignalRun {
    var step = GovernorStep()
    var out = SignalRun()
    var t = 0.0
    var lastChangeTime = -1000.0
    while t <= duration {
        let prev = step.tier
        let ms = sample(t, prev)
        let res = step.tick(now: t, gpuMs: ms, late: late(t, prev), minTier: minTier(t))
        if res.enteredSilence { out.enteredSilenceAt.append(t) }
        if res.exitedSilence { out.exitedSilenceAt.append(t) }
        if res.tierChanged {
            let jump = abs(res.newTier - prev)
            out.maxStepJump = max(out.maxStepJump, jump)
            if lastChangeTime >= 0 {
                out.minGapSeconds = min(out.minGapSeconds, t - lastChangeTime)
            }
            lastChangeTime = t
            out.transitions.append((t, prev, res.newTier))
        }
        t += dt
    }
    out.finalTier = step.tier
    return out
}

@main
struct GovernorStepCheck {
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

        let steadyLow = runSignal(duration: 60) { _, _ in 10.0 }
        check(steadyLow.finalTier == 0 && steadyLow.transitions.isEmpty, "steady 10ms: stays tier 0, 0 transitions")

        let steadyDead = runSignal(duration: 60) { _, _ in 13.5 }
        check(steadyDead.finalTier == 0 && steadyDead.transitions.isEmpty, "steady 13.5ms (dead zone): stays tier 0, 0 transitions")

        let steadyHigh = runSignal(duration: 40) { _, _ in 18.0 }
        check(steadyHigh.finalTier == 4 && steadyHigh.transitions.count == 4, "steady 18ms: reaches tier 4 in 4 steps (\(steadyHigh.transitions.count))")
        check(steadyHigh.maxStepJump == 1, "steady 18ms: strictly one step at a time (maxJump=\(steadyHigh.maxStepJump))")
        check(steadyHigh.minGapSeconds >= 3.99, "steady 18ms: steps at least 4s apart (minGap=\(String(format: "%.2f", steadyHigh.minGapSeconds))s)")

        var rng: UInt64 = 0x51ED27
        let noisy = runSignal(duration: 90) { _, _ in
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            let u = Double((rng >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
            return 13.2 + (u * 2.0 - 1.0) * 4.5
        }
        check(noisy.finalTier == 0 && noisy.transitions.isEmpty, "noisy 13.2+-4.5ms: stays tier 0, 0 transitions (\(noisy.transitions.count))")

        let oneSpike = runSignal(duration: 45) { t, _ in
            (t >= 10.0 && t < 10.05) ? 120.0 : 12.0
        }
        check(oneSpike.finalTier == 0 && oneSpike.transitions.isEmpty, "one 120ms spike on 12ms baseline: 0 transitions")

        let noNews = runSignal(duration: 60) { t, _ in
            if t < 6.0 { return 18.5 }
            if t < 26.0 { return nil }
            return 9.0
        }
        let silentStart = noNews.enteredSilenceAt.first ?? -1
        let silentEnd = noNews.exitedSilenceAt.first ?? -1
        let changesDuringSilence = noNews.transitions.filter { $0.time >= 6.0 && $0.time < 26.0 }
        check(silentStart >= 6.95 && silentStart <= 7.15, "no news: enters silence after 1.0s (at \(String(format: "%.2f", silentStart))s)")
        check(noNews.enteredSilenceAt.count == 1, "no news: entered silence logged once")
        check(changesDuringSilence.isEmpty, "no news: 0 tier changes during 20s silence")
        check(silentEnd >= 25.95 && silentEnd <= 26.15, "no news: exits silence when GPU time resumes (at \(String(format: "%.2f", silentEnd))s)")
        check(noNews.finalTier == 0, "no news: recovers cleanly to tier 0 after resume")

        let drift = runSignal(duration: 210) { t, _ in
            if t < 60 { return 9.0 + (t / 60.0) * 11.0 }
            if t < 180 { return 20.0 - ((t - 60.0) / 120.0) * 12.0 }
            return 8.0
        }
        let downSteps = drift.transitions.filter { $0.to > $0.from }
        let upSteps = drift.transitions.filter { $0.to < $0.from }
        check(downSteps.count == 4 && upSteps.count == 4 && drift.finalTier == 0, "slow drift 9->20->8ms: 4 down, 4 up, ends tier 0 (down=\(downSteps.count) up=\(upSteps.count) final=\(drift.finalTier))")
        check(drift.maxStepJump == 1 && drift.minGapSeconds >= 3.99, "slow drift: one step at a time, >=4s apart (minGap=\(String(format: "%.2f", drift.minGapSeconds))s)")

        let cliff = runSignal(duration: 120) { _, tier in
            tier == 0 ? 22.0 : 10.0
        }
        let cliffUps = cliff.transitions.filter { $0.to < $0.from }.map(\.time)
        check(cliff.transitions.count <= 9, "cliff 22/10ms over 120s: settles via backoff (\(cliff.transitions.count) changes, ups=\(cliffUps.map { String(format: "%.1f", $0) }))")
        check(cliff.maxStepJump == 1 && cliff.minGapSeconds >= 3.99, "cliff: strictly +-1 step and >=4s apart")

        let thermal = runSignal(duration: 15, minTier: { $0 >= 1.0 ? 2 : 0 }) { _, _ in 10.0 }
        check(thermal.finalTier == 2 && thermal.transitions.count == 2 && thermal.maxStepJump == 1 && thermal.minGapSeconds >= 3.99, "thermal floor 2: moves 0->1->2 one step at a time, >=4s apart")

        let silentHot = runSignal(duration: 20, minTier: { _ in 2 }) { _, _ in nil }
        let silentHotAt = silentHot.enteredSilenceAt.first ?? -1
        check(silentHot.finalTier == 0 && silentHot.transitions.isEmpty && silentHotAt >= 0.95 && silentHotAt <= 1.15, "silence from start with thermal floor 2: stays tier 0 with 0 transitions (silent at \(String(format: "%.2f", silentHotAt))s)")

        let night = runSignal(duration: 3000) { _, tier in tier == 0 ? 22.0 : 10.0 }
        check(night.transitions.count <= 21, "cliff over a night of 50 min: \(night.transitions.count) changes, last after \(Int(night.transitions.last?.time ?? 0)) s")
        let quietLast = night.transitions.filter { $0.time > 1500 }.count
        check(quietLast <= 6, "cliff: \(quietLast) changes in the second half of the night")

        let lateRun = runSignal(duration: 12, late: { t, tier in t > 5 && tier == 0 && Int(t * 60) % 15 == 0 ? 1 : 0 }) { _, _ in 14.0 }
        check(lateRun.transitions.first.map { $0.time < 6.5 && $0.to == 1 } ?? false && lateRun.transitions.count == 1, "pictures late by the chip at 14 ms: one step down within 1.5 s (\(lateRun.transitions.map { $0.time }))")
        let oneLate = runSignal(duration: 60, late: { t, _ in Int(t * 60) % 600 == 0 ? 1 : 0 }) { _, _ in 13.0 }
        check(oneLate.transitions.isEmpty, "one late picture in ten seconds: no step")
        let stuck = runSignal(duration: 80) { t, _ in t < 8 ? 18.0 : 13.0 }
        check(stuck.finalTier == 0 && stuck.minGapSeconds >= 3.99, "steady 13 ms without late pictures comes back to full (final=\(stuck.finalTier), \(stuck.transitions.count) changes)")

        var log = NightLog()
        for i in 0..<6000 {
            let t = Double(i) / 60
            let slow = i == 3000
            let mac = i > 4000 && i < 4060 && i % 6 == 0
            let hit = log.picture(slow ? 41 : mac ? 33.3 : 16.67, chip: slow ? 19 : 9)
            if hit != slow { failures.append("late cause at \(i)") }
            log.turn(i == 2000 ? 58 : 5)
            log.pass(1.0 / 60, clock: t, tier: 0, full: true)
        }
        log.state(memory: 4 << 30, pressure: 0, heat: 1, saving: false)
        print(log.line)
        check(log.line.contains("slowest picture 41 ms at 00:49") && log.line.contains("under 16.7 ms 99.8%") && log.line.contains("late by the chip 1, by something else 10") && log.line.contains("macOS busy 1 times") && log.line.contains("memory 4.0 GB") && log.line.contains("gave up nothing"), "night line tells the truth")

        if !failures.isEmpty {
            print("FAILED COUNT:", failures.count)
            exit(1)
        }
        print("ALL GOVERNOR STEP CHECKS PASSED")
        exit(0)
    }
}
