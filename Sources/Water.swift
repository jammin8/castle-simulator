import Foundation
import Metal
import SceneKit
import simd

private typealias W2 = SIMD2<Float>
private typealias W3 = SIMD3<Float>
private typealias W4 = SIMD4<Float>

private func wetStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func wetHash(_ i: Int, _ j: Int) -> Float {
    var v = UInt32(truncatingIfNeeded: i &* 374761393 &+ j &* 668265263)
    v = (v ^ (v >> 13)) &* 1274126177
    v = (v ^ (v >> 16)) &* 0x7feb352d
    return Float((v ^ (v >> 15)) >> 8) / 16777216
}

private func wetNoise(_ x: Float, _ z: Float) -> Float {
    let i = Int(floor(x)), j = Int(floor(z))
    let u = x - Float(i), v = z - Float(j)
    let s = u * u * (3 - 2 * u), t = v * v * (3 - 2 * v)
    let a = wetHash(i, j) * (1 - s) + wetHash(i + 1, j) * s
    let b = wetHash(i, j + 1) * (1 - s) + wetHash(i + 1, j + 1) * s
    return a + (b - a) * t
}

private struct WetDice {
    var seed: UInt64
    mutating func next() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }
}

private struct WetCells<T>: @unchecked Sendable {
    let at: UnsafeMutablePointer<T>
}

private func wetRows<T>(_ count: Int, _ blank: T, wide: Int, _ body: @escaping @Sendable (Int, WetCells<T>) -> Void) -> [T] {
    var out = [T](repeating: blank, count: count * wide)
    out.withUnsafeMutableBufferPointer { p in
        let cells = WetCells(at: p.baseAddress!)
        DispatchQueue.concurrentPerform(iterations: count) { body($0, cells) }
    }
    return out
}

private func wallGap(_ p: Site.Spot, _ wall: Site.Wall) -> Double { wall.gap(p) }

private func waterGround(_ x: Float, _ z: Float) -> Float { groundSurface(x, z) }

private struct WetStone {
    var at: W3
    var size: W3
    var turn: Float
    var level: Float
    var seed: Float
}

private struct WetSite {
    var at: W3
    var along: W2
    var power: Float
    var wide: Float
}

private final class WetReach: @unchecked Sendable {
    static let across = 44
    static let step: Float = 0.25
    static let gap: Float = 0.25
    static let half = Float(across - 1) * gap / 2

    let count: Int
    let centre: [W2]
    let along: [W2]
    let width: [Float]
    let start: Int
    var stones: [WetStone] = []
    var bed: [Float]
    var land: [Float]
    var depth: [Float]
    var pushS: [Float]
    var pushN: [Float]
    var level: [Float]
    var foam: [Float]
    var churn: [Float]
    var falls: [WetSite] = []

    init(_ line: [W3], seed: UInt64) {
        var rough: [W2] = [], wide: [Float] = []
        for k in 1..<line.count {
            let a = line[k - 1], b = line[k]
            let n = max(1, Int(hypot(b.x - a.x, b.y - a.y).rounded()))
            for i in 0..<(k == line.count - 1 ? n + 1 : n) {
                let p = a + (b - a) * Float(i) / Float(n)
                rough.append(W2(p.x, p.y))
                wide.append(p.z)
            }
        }
        func smooth(_ list: [W2], _ passes: Int) -> [W2] {
            var out = list
            for _ in 0..<passes {
                let old = out
                for k in 1..<(out.count - 1) { out[k] = old[k] * 0.5 + (old[k - 1] + old[k + 1]) * 0.25 }
            }
            return out
        }
        func heading(_ list: [W2], _ k: Int) -> W2 { simd_normalize(list[min(list.count - 1, k + 1)] - list[max(0, k - 1)]) }
        rough = smooth(rough, 6)
        var found = rough
        for k in rough.indices {
            let t = heading(rough, k), n = W2(-t.y, t.x)
            let row = (-12...12).map { o -> (Float, Float) in
                let p = rough[k] + n * Float(o) * 0.4
                return (Float(o) * 0.4, groundHeight(p.x, p.y))
            }
            let low = row.map(\.1).min()!
            var sum: Float = 0, mass: Float = 0
            for (o, h) in row { let w = exp(-(h - low) * 9) * exp(-o * o * 0.02); sum += o * w; mass += w }
            found[k] = rough[k] + n * (sum / mass)
        }
        found = smooth(found, 10)
        var path: [W2] = [found[0]], widths: [Float] = [wide[0]], spare: Float = 0
        for k in 1..<found.count {
            let a = found[k - 1], b = found[k], l = simd_length(b - a)
            var s = Self.step - spare
            while s <= l {
                path.append(a + (b - a) * (s / l))
                widths.append(wide[k - 1] + (wide[k] - wide[k - 1]) * s / l)
                s += Self.step
            }
            spare = l - (s - Self.step)
        }
        path = smooth(path, 12)
        count = path.count
        centre = path
        width = widths
        along = path.indices.map { heading(path, $0) }
        start = 0
        let total = count * Self.across
        bed = [Float](repeating: 0, count: total)
        land = bed
        depth = bed
        pushS = bed
        pushN = bed
        level = bed
        foam = bed
        churn = bed
        survey()
        place(seed)
        carve()
    }

    func spot(_ i: Int, _ j: Int) -> W2 {
        let t = along[i]
        return centre[i] + W2(-t.y, t.x) * (Float(j) * Self.gap - Self.half)
    }

    private func survey() {
        let wide = Self.across
        land = wetRows(count, Float(0), wide: wide) { [self] i, out in
            for j in 0..<wide { let p = spot(i, j); out.at[i * wide + j] = waterGround(p.x, p.y) }
        }
    }

    private func middle(_ i: Int) -> Float {
        let row = max(0, min(count - 1, i)) * Self.across + Self.across / 2
        return (land[row - 1] + land[row] + land[row + 1]) / 3
    }

    func slope(_ i: Int, _ reach: Int = 12) -> Float {
        let a = max(0, i - reach), b = min(count - 1, i + reach)
        return max(0.004, (middle(a) - middle(b)) / (Float(b - a) * Self.step))
    }

    private func place(_ seed: UInt64) {
        var dice = WetDice(seed: seed &* 7919 &+ 17)
        func add(_ i: Int, _ n: Float, _ size: W3, _ sink: Float) {
            guard i >= 0, i < count else { return }
            let j = min(Self.across - 2, max(1, Int((n + Self.half) / Self.gap + 0.5)))
            let t = along[i], p = centre[i] + W2(-t.y, t.x) * n
            stones.append(WetStone(at: W3(p.x, land[i * Self.across + j] - size.y * sink, p.y), size: size, turn: atan2(t.y, t.x) + dice.span(-0.7, 0.7), level: 0, seed: dice.next() * 100))
        }
        var next: Float = 2
        for i in 0..<count {
            let s = Float(i) * Self.step, fall = slope(i), w = width[i]
            if s >= next {
                let steep = wetStep(0.045, 0.10, fall)
                if steep > 0.2 {
                    let run = max(2.2, min(5.5, w * 1.5 / max(0.35, (fall * 6).squareRoot()))) * dice.span(0.75, 1.35)
                    let rise = min(0.62, run * fall * 0.8 + 0.06)
                    var n = -w * 1.12
                    while n < w * 1.12 {
                        let r = dice.span(0.26, 0.62) * (0.75 + 0.35 * rise)
                        let bow = (1 - (n / w) * (n / w)) * dice.span(0.2, 0.7)
                        add(i - Int(bow / Self.step), n + r * 0.8, W3(r * dice.span(0.9, 1.3), rise * dice.span(0.75, 1.35) + 0.1, r), 0.12)
                        n += r * dice.span(1.35, 2.1)
                    }
                    next = s + run
                } else {
                    let pick = dice.next()
                    let r = pick < 0.12 ? dice.span(0.35, 0.62) : dice.span(0.10, 0.34)
                    let side = dice.next() < 0.6 ? (dice.next() < 0.5 ? Float(-1) : 1) * dice.span(0.72, 1.35) : dice.span(-0.75, 0.75)
                    add(i, side * w, W3(r * dice.span(0.9, 1.5), r * dice.span(0.5, 0.95), r), 0.25)
                    next = s + dice.span(0.25, 1.3)
                }
            }
            if dice.next() < 0.45 {
                let side: Float = dice.next() < 0.5 ? -1 : 1
                let r = 0.05 + 0.16 * dice.next() * dice.next()
                add(i, side * (w * dice.span(0.95, 1.45)), W3(r * dice.span(0.9, 1.6), r * dice.span(0.45, 0.8), r), 0.2)
            }
        }
    }

    private func carve() {
        let wide = Self.across
        bed = land
        for i in 0..<count {
            for j in 0..<wide {
                let p = spot(i, j), n = Float(j) * Self.gap - Self.half
                let inside = 1 - wetStep(0.85, 1.15, abs(n) / width[i])
                bed[i * wide + j] += ((wetNoise(p.x * 1.3, p.y * 1.3) - 0.5) * 0.12 + (wetNoise(p.x * 0.35 + 9, p.y * 0.35) - 0.62) * 0.16) * inside
            }
        }
        for stone in stones where stone.size.x > 0.16 {
            let at = W2(stone.at.x, stone.at.z)
            guard let near = nearest(at) else { continue }
            let reach = Int(stone.size.x * 1.5 / Self.step) + 2, c = cos(stone.turn), s = sin(stone.turn)
            for i in max(0, near - reach)...min(count - 1, near + reach) {
                for j in 0..<wide {
                    let d = spot(i, j) - at
                    let u = (d.x * c + d.y * s) / stone.size.x, v = (d.y * c - d.x * s) / stone.size.z
                    let q = u * u + v * v
                    if q > 2.2 { continue }
                    let top = stone.at.y + stone.size.y * (q < 1 ? (1 - q * 0.85).squareRoot() : 0.39 * (1 - wetStep(1, 2.2, q)) * 0.9)
                    bed[i * wide + j] = max(bed[i * wide + j], top)
                }
            }
        }
    }

    func nearest(_ p: W2) -> Int? {
        var best = Int.max, far: Float = 36
        var i = 0
        while i < count {
            let d = simd_length_squared(centre[i] - p)
            if d < far { far = d; best = i }
            i += 4
        }
        guard best < count else { return nil }
        for k in max(0, best - 4)...min(count - 1, best + 4) {
            let d = simd_length_squared(centre[k] - p)
            if d < far { far = d; best = k }
        }
        return best
    }

    func solve(steps: Int = 1500, mean: Int = 400) {
        let wide = Self.across, count = count, total = count * wide
        let z = bed, dx = Self.step, g: Float = 9.81, rub: Float = 0.043 * 0.043
        let supply = (0..<count).map { 0.16 * width[$0] * width[$0] }
        var h = [Float](repeating: 0, count: total), a = h, b = h
        for i in 0..<count {
            let row = i * wide, s = max(0.01, slope(i, 16)), want = supply[i]
            let floor = z[row..<(row + wide)].min()!
            var low: Float = 0, high: Float = 1.2
            for _ in 0..<16 {
                let m = (low + high) / 2
                var q: Float = 0
                for j in 0..<wide { let d = floor + m - z[row + j]; if d > 0 { q += pow(d, 5 / 3) * s.squareRoot() / 0.05 * Self.gap } }
                if q > want { high = m } else { low = m }
            }
            for j in 0..<wide {
                let d = max(0, floor + low - z[row + j])
                h[row + j] = d
                a[row + j] = pow(d, 5 / 3) * s.squareRoot() / 0.05
            }
        }
        let inlet = (Array(h[0..<wide]), Array(a[0..<wide]))
        var fluxS = [W3](repeating: .zero, count: total + wide), pressS = [W2](repeating: .zero, count: total + wide)
        var h2 = h, a2 = a, b2 = b
        var sumH = [Float](repeating: 0, count: total), sumA = sumH, sumB = sumH, sumC = sumH
        let dt: Float = 0.016, band = 24, bands = (count + band - 1) / band
        func wave(_ hl: Float, _ ul: Float, _ vl: Float, _ zl: Float, _ hr: Float, _ ur: Float, _ vr: Float, _ zr: Float) -> (W3, W2) {
            let top = max(zl, zr)
            let l = max(0, hl + zl - top), r = max(0, hr + zr - top)
            if l < 1e-4 && r < 1e-4 { return (.zero, W2(0.5 * g * hl * hl, 0.5 * g * hr * hr)) }
            let cl = (g * l).squareRoot(), cr = (g * r).squareRoot()
            let sl = min(ul - cl, ur - cr, 0), sr = max(ul + cl, ur + cr, 0)
            let fl = W3(l * ul, l * ul * ul + 0.5 * g * l * l, l * ul * vl), fr = W3(r * ur, r * ur * ur + 0.5 * g * r * r, r * ur * vr)
            let f = (fl * sr - fr * sl + W3(r - l, r * ur - l * ul, r * vr - l * vl) * (sl * sr)) / max(1e-5, sr - sl)
            return (f, W2(f.y + 0.5 * g * (hl * hl - l * l), f.y + 0.5 * g * (hr * hr - r * r)))
        }
        for tick in 0..<(steps + mean) {
            z.withUnsafeBufferPointer { zp in h.withUnsafeBufferPointer { hp in a.withUnsafeBufferPointer { ap in b.withUnsafeBufferPointer { bp in
                fluxS.withUnsafeMutableBufferPointer { fp in pressS.withUnsafeMutableBufferPointer { pp in
                    let flux = WetCells(at: fp.baseAddress!), press = WetCells(at: pp.baseAddress!)
                    nonisolated(unsafe) let z = zp, h = hp, a = ap, b = bp
                    DispatchQueue.concurrentPerform(iterations: bands) { part in
                        for i in max(1, part * band)..<min(count, part * band + band) {
                            for j in 0..<wide {
                                let r = i * wide + j, l = r - wide
                                let hl = h[l], hr = h[r]
                                if hl < 1e-4 && hr < 1e-4 { flux.at[r] = .zero; press.at[r] = .zero; continue }
                                let il = hl > 0.002 ? 1 / hl : 0, ir = hr > 0.002 ? 1 / hr : 0
                                let (f, p) = wave(hl, a[l] * il, b[l] * il, z[l], hr, a[r] * ir, b[r] * ir, z[r])
                                flux.at[r] = f
                                press.at[r] = p
                            }
                        }
                    }
                } }
                h2.withUnsafeMutableBufferPointer { h2p in a2.withUnsafeMutableBufferPointer { a2p in b2.withUnsafeMutableBufferPointer { b2p in
                    fluxS.withUnsafeBufferPointer { fp in pressS.withUnsafeBufferPointer { pp in
                        nonisolated(unsafe) let z = zp, h = hp, a = ap, b = bp, flux = fp, press = pp
                        let ho = WetCells(at: h2p.baseAddress!), ao = WetCells(at: a2p.baseAddress!), bo = WetCells(at: b2p.baseAddress!)
                        DispatchQueue.concurrentPerform(iterations: bands) { part in
                            for i in part * band..<min(count, part * band + band) {
                                let row = i * wide
                                if i == 0 || i == count - 1 {
                                    for j in 0..<wide {
                                        let k = row + j, from = i == 0 ? k : k - wide
                                        ho.at[k] = i == 0 ? inlet.0[j] : h[from]
                                        ao.at[k] = i == 0 ? inlet.1[j] : a[from]
                                        bo.at[k] = i == 0 ? 0 : b[from]
                                    }
                                    continue
                                }
                                var back = W3.zero, thrust: Float = 0.5 * g * h[row] * h[row]
                                for j in 0..<wide {
                                    let k = row + j, hk = h[k], ik: Float = hk > 0.002 ? 1 / hk : 0
                                    var ahead = W3.zero, near: Float = 0.5 * g * hk * hk, far: Float = near
                                    if j + 1 < wide {
                                        let hn = h[k + 1], into: Float = hn > 0.002 ? 1 / hn : 0
                                        if hk > 1e-4 || hn > 1e-4 {
                                            let (f, p) = wave(hk, b[k] * ik, a[k] * ik, z[k], hn, b[k + 1] * into, a[k + 1] * into, z[k + 1])
                                            ahead = f
                                            near = p.x
                                            far = p.y
                                        }
                                    }
                                    let west = flux[k], east = flux[k + wide]
                                    let q = dt / dx
                                    var nh = hk - q * (east.x - west.x + ahead.x - back.x)
                                    var na = a[k] - q * (press[k + wide].x - press[k].y + ahead.z - back.z)
                                    var nb = b[k] - q * (east.z - west.z + near - thrust)
                                    back = ahead
                                    thrust = far
                                    if nh < 0.002 { nh = max(0, nh); na = 0; nb = 0 } else {
                                        let speed = (na * na + nb * nb).squareRoot() / nh
                                        let drag = 1 / (1 + dt * g * rub * speed / pow(nh, 4 / 3))
                                        let cap = min(1, 4.5 / max(speed, 0.01))
                                        na *= drag * cap
                                        nb *= drag * cap
                                    }
                                    ho.at[k] = nh
                                    ao.at[k] = na
                                    bo.at[k] = nb
                                }
                            }
                        }
                    } }
                } } }
            } } } }
            swap(&h, &h2)
            swap(&a, &a2)
            swap(&b, &b2)
            if tick >= steps {
                for k in 0..<total { sumH[k] += h[k]; sumA[k] += a[k]; sumB[k] += b[k]; sumC[k] += h[k] * h[k] }
            }
        }
        let share = 1 / Float(max(1, mean))
        for k in 0..<total {
            depth[k] = sumH[k] * share
            let d = depth[k]
            pushS[k] = d > 0.004 ? sumA[k] * share / d : 0
            pushN[k] = d > 0.004 ? sumB[k] * share / d : 0
            churn[k] = max(0, sumC[k] * share - d * d).squareRoot()
        }
        finish()
    }

    private func finish() {
        let wide = Self.across, total = count * wide, dx = Self.step
        level = [Float](repeating: 0, count: total)
        var last: Float = middle(0)
        for i in 0..<count {
            let row = i * wide
            var wet = (0..<wide).map { depth[row + $0] > 0.012 }
            let mid = wide / 2
            let limit = width[i] * 1.6 + 0.4
            for j in 0..<wide where abs(Float(j) * Self.gap - Self.half) > limit { wet[j] = false }
            let known = (0..<wide).filter { wet[$0] }
            if known.isEmpty { for j in 0..<wide { level[row + j] = last }; continue }
            for j in 0..<wide {
                let k = wet[j] ? j : known.min { abs($0 - j) + abs($0 - mid) / 50 < abs($1 - j) + abs($1 - mid) / 50 }!
                level[row + j] = bed[row + k] + depth[row + k]
            }
            last = level[row + mid]
        }
        for _ in 0..<2 {
            let old = level
            for i in 1..<(count - 1) {
                for j in 1..<(wide - 1) {
                    let k = i * wide + j
                    level[k] = old[k] * 0.6 + (old[k - 1] + old[k + 1]) * 0.12 + (old[k - wide] + old[k + wide]) * 0.08
                }
            }
        }
        var source = [Float](repeating: 0, count: total)
        for i in 1..<(count - 1) {
            for j in 1..<(wide - 1) {
                let k = i * wide + j, d = depth[k]
                if d < 0.015 { continue }
                let u = pushS[k], v = pushN[k], speed = hypot(u, v), froude = speed / (9.81 * d).squareRoot()
                func quick(_ q: Int) -> Float { hypot(pushS[q], pushN[q]) }
                let brake = max(0, -(u * (quick(k + wide) - quick(k - wide)) + v * (quick(k + 1) - quick(k - 1))) / (2 * dx))
                let ls = (level[k + wide] - level[k - wide]) / (2 * dx), ln = (level[k + 1] - level[k - 1]) / (2 * dx)
                let plunge = max(0, -(u * ls + v * ln))
                source[k] = brake * wetStep(0.6, 1.2, froude) * 0.55 + wetStep(0.35, 1.3, plunge) * 2.4 + max(0, abs(ls) - 0.45) * 0.5
            }
        }
        var air = [Float](repeating: 0, count: total)
        for _ in 0..<220 {
            let old = air
            for i in 1..<(count - 1) {
                for j in 1..<(wide - 1) {
                    let k = i * wide + j
                    if depth[k] < 0.01 { air[k] = 0; continue }
                    let u = pushS[k], v = pushN[k]
                    let gu = u > 0 ? old[k] - old[k - wide] : old[k + wide] - old[k]
                    let gv = v > 0 ? old[k] - old[k - 1] : old[k + 1] - old[k]
                    let mixed = (old[k - 1] + old[k + 1] + old[k - wide] + old[k + wide]) * 0.25 - old[k]
                    air[k] = min(1.4, max(0, old[k] + 0.03 * (source[k] * 1.5 - (u * gu + v * gv) / dx - old[k] * 1.5) + mixed * 0.03))
                }
            }
        }
        foam = air
        for i in 1..<(count - 1) {
            for j in 1..<(wide - 1) {
                let k = i * wide + j
                if depth[k] < 0.01 { churn[k] = 0; continue }
                let speed = hypot(pushS[k], pushN[k]), froude = speed / (9.81 * max(0.03, depth[k])).squareRoot()
                let twist = abs(pushN[k + wide] - pushN[k - wide] - pushS[k + 1] + pushS[k - 1]) / (2 * dx)
                churn[k] = min(1, 0.55 * wetStep(0.15, 1.3, froude) + 0.05 * twist + 0.7 * air[k] + churn[k] * 6)
            }
        }
        for n in stones.indices {
            guard let i = nearest(W2(stones[n].at.x, stones[n].at.z)) else { continue }
            let off = W2(stones[n].at.x, stones[n].at.z) - centre[i], t = along[i]
            let j = min(wide - 1, max(0, Int((off.x * -t.y + off.y * t.x + Self.half) / Self.gap + 0.5)))
            stones[n].level = level[i * wide + j]
        }
        falls = []
        var i = 4
        while i < count - 8 {
            var drop: Float = 0, best = i
            for q in i..<min(count - 5, i + 6) {
                let d = middleLevel(q - 2) - middleLevel(q + 3)
                if d > drop { drop = d; best = q }
            }
            if drop > 0.26 {
                let row = (best + 2) * wide
                var n: Float = 0, mass: Float = 0
                for j in 0..<wide { let w = depth[row + j] * max(0, pushS[row + j]); n += w * (Float(j) * Self.gap - Self.half); mass += w }
                if mass > 0.05 {
                    let t = along[best], p = centre[min(count - 1, best + 2)] + W2(-t.y, t.x) * (n / mass)
                    falls.append(WetSite(at: W3(p.x, middleLevel(best + 3), p.y), along: t, power: min(1, drop * 1.3), wide: width[best]))
                }
                i = best + 7
            } else { i += 6 }
        }
    }

    private func middleLevel(_ i: Int) -> Float {
        let row = max(0, min(count - 1, i)) * Self.across + Self.across / 2
        return (level[row - 3] + level[row - 1] + level[row + 1] + level[row + 3]) / 4
    }
}

private struct WetVertex {
    var place: W3
    var normal: W3
    var a: W4
    var b: W4
}

private final class WetMesh {
    var points: [WetVertex] = []
    var faces: [UInt32] = []

    func node(_ name: String, _ material: SCNMaterial, order: Int = 0) -> SCNNode {
        let size = MemoryLayout<WetVertex>.stride, data = points.withUnsafeBytes { Data($0) }
        func source(_ kind: SCNGeometrySource.Semantic, _ width: Int, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: kind, vectorCount: points.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: offset, dataStride: size)
        }
        let shape = SCNGeometry(sources: [source(.vertex, 3, 0), source(.normal, 3, 16), source(.texcoord, 2, 48), source(.texcoord, 2, 56), source(.texcoord, 2, 32)], elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        node.name = name
        node.castsShadow = false
        node.renderingOrder = order
        return node
    }
}

private struct WetBasin {
    static let step: Float = 0.25
    let origin: W2
    let wide: Int, tall: Int
    var map: [W4]
    var ground: [Float]

    init(_ low: W2, _ high: W2) {
        origin = low
        let step = Self.step
        wide = Int((high.x - low.x) / step) + 1
        tall = Int((high.y - low.y) / step) + 1
        let wide = wide, tall = tall, count = wide * tall
        ground = wetRows(tall, Float(0), wide: wide) { j, out in
            for i in 0..<wide { out.at[j * wide + i] = waterGround(low.x + Float(i) * step, low.y + Float(j) * step) }
        }
        let base = ground
        func blur(_ list: [Float], _ r: Int) -> [Float] {
            var across = list
            let share = 1 / Float(2 * r + 1)
            for j in 0..<tall {
                var sum: Float = 0
                for q in -r...r { sum += list[j * wide + min(wide - 1, max(0, q))] }
                for i in 0..<wide {
                    across[j * wide + i] = sum * share
                    sum += list[j * wide + min(wide - 1, i + r + 1)] - list[j * wide + max(0, i - r)]
                }
            }
            var out = across
            for i in 0..<wide {
                var sum: Float = 0
                for q in -r...r { sum += across[min(tall - 1, max(0, q)) * wide + i] }
                for j in 0..<tall {
                    out[j * wide + i] = sum * share
                    sum += across[min(tall - 1, j + r + 1) * wide + i] - across[max(0, j - r) * wide + i]
                }
            }
            return out
        }
        let near = blur(blur(base, 8), 8), broad = blur(blur(base, 26), 26)
        let barred = wetRows(tall, Float(0), wide: wide) { j, out in
            for i in 0..<wide {
                let p = Site.Spot(Double(low.x + Float(i) * step), Double(low.y + Float(j) * step))
                var stop = Site.walls.contains { wallGap(p, $0) < $0.thickness / 2 + 0.9 }
                stop = stop || Site.buildings.contains {
                    let c = cos($0.heading), s = sin($0.heading), dx = p.x - $0.at.x, dz = p.z - $0.at.z
                    return abs(dx * c - dz * s) < $0.width / 2 + 0.7 && abs(dx * s + dz * c) < $0.depth / 2 + 0.7
                }
                out.at[j * wide + i] = stop ? 1 : 0
            }
        }
        var relief = [Float](repeating: 0, count: count)
        for j in 0..<tall {
            for i in 0..<wide {
                let k = j * wide + i, x = low.x + Float(i) * step, z = low.y + Float(j) * step
                let fine = (wetNoise(x * 0.42 + 5, z * 0.38) - 0.5) * 0.10 + (wetNoise(x * 1.1, z * 1.1 + 31) - 0.5) * 0.05 + (wetNoise(x * 2.3 + 7, z * 2.3) - 0.5) * 0.02
                relief[k] = base[k] - near[k] * 0.9 + fine + barred[k] * 0.5
            }
        }
        var filled = [Float](repeating: .infinity, count: count), seen = [Bool](repeating: false, count: count)
        var heap: [(Float, Int32)] = []
        heap.reserveCapacity(count / 4)
        func push(_ v: Float, _ k: Int) {
            heap.append((v, Int32(k)))
            var c = heap.count - 1
            while c > 0 {
                let p = (c - 1) / 2
                if heap[p].0 <= heap[c].0 { break }
                heap.swapAt(p, c)
                c = p
            }
        }
        func pop() -> (Float, Int) {
            let top = heap[0], tail = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = tail
                var p = 0
                while true {
                    var c = 2 * p + 1
                    if c >= heap.count { break }
                    if c + 1 < heap.count && heap[c + 1].0 < heap[c].0 { c += 1 }
                    if heap[p].0 <= heap[c].0 { break }
                    heap.swapAt(p, c)
                    p = c
                }
            }
            return (top.0, Int(top.1))
        }
        for j in 0..<tall {
            for i in 0..<wide where i == 0 || j == 0 || i == wide - 1 || j == tall - 1 {
                let k = j * wide + i
                seen[k] = true
                push(relief[k], k)
            }
        }
        while !heap.isEmpty {
            let (h, k) = pop()
            filled[k] = h
            let i = k % wide, j = k / wide
            for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = i + a, z = j + b
                if x < 0 || z < 0 || x >= wide || z >= tall { continue }
                let n = z * wide + x
                if seen[n] { continue }
                seen[n] = true
                push(max(h, relief[n]), n)
            }
        }
        var most = [Float](repeating: 0, count: count), mark = [Bool](repeating: false, count: count), queue: [Int] = []
        for start in 0..<count where !mark[start] && filled[start] - relief[start] > 0.001 {
            queue = [start]
            mark[start] = true
            var at = 0, deep: Float = 0
            while at < queue.count {
                let k = queue[at]
                at += 1
                deep = max(deep, filled[k] - relief[k])
                let i = k % wide
                for n in [i > 0 ? k - 1 : -1, i < wide - 1 ? k + 1 : -1, k - wide, k + wide] where n >= 0 && n < count && !mark[n] && filled[n] - relief[n] > 0.001 {
                    mark[n] = true
                    queue.append(n)
                }
            }
            if queue.count < 5 || deep < 0.012 { continue }
            for k in queue { most[k] = min(0.09, deep) }
        }
        for _ in 0..<5 {
            let old = most
            for j in 1..<(tall - 1) {
                for i in 1..<(wide - 1) {
                    let k = j * wide + i
                    if old[k] == 0 { most[k] = max(old[k - 1], old[k + 1], old[k - wide], old[k + wide]) }
                }
            }
        }
        map = [W4](repeating: W4(-0.2, 0, 0, 0), count: count)
        for j in 2..<(tall - 2) {
            for i in 2..<(wide - 2) {
                let k = j * wide + i
                if most[k] == 0 || barred[k] > 0 { continue }
                let slope = hypot(near[k + 2] - near[k - 2], near[k + 2 * wide] - near[k - 2 * wide]) / (4 * step)
                let low = wetStep(0.10, -0.12, near[k] - broad[k]), flat = 1 - wetStep(0.05, 0.14, slope)
                var spill = filled[k]
                if spill - relief[k] < 0.001 {
                    for n in [k - 1, k + 1, k - wide, k + wide, k - 2, k + 2, k - 2 * wide, k + 2 * wide] where filled[n] - relief[n] > 0.001 { spill = filled[n] }
                }
                let deep = max(-0.12, min(0.12, spill - relief[k]))
                map[k] = W4(deep, most[k], flat * (0.25 + 0.75 * low), 0)
            }
        }
    }
}

struct WaterSpot {
    var level: Float
    var depth: Float
    var flow: SIMD2<Float>
    var foam: Float
}

final class Water {
    static let lines: [(points: [SIMD3<Float>], seed: UInt64)] = [
        ([SIMD3(142, -172, 0.8), SIMD3(112, -142, 1.0), SIMD3(92, -112, 1.2), SIMD3(86, -92, 1.4), SIMD3(84, -64, 1.5), SIMD3(84, -34, 1.7), SIMD3(94, -8, 2.0), SIMD3(102.5, 5, 2.2), SIMD3(104, 16, 2.3), SIMD3(104, 46, 2.5), SIMD3(86, 78, 2.7), SIMD3(60, 104, 2.9), SIMD3(30, 142, 3.2), SIMD3(24, 190, 3.6), SIMD3(40, 230, 3.9)], 1),
        ([SIMD3(-150, 30, 0.7), SIMD3(-120, 46, 0.9), SIMD3(-96, 54, 1.1), SIMD3(-74, 66, 1.3), SIMD3(-58, 96, 1.5), SIMD3(-30, 121, 1.7), SIMD3(2, 132, 1.9), SIMD3(30, 142, 2.0)], 2),
        ([SIMD3(-84, -196, 0.5), SIMD3(-58, -180, 0.8), SIMD3(-30, -186, 1.1), SIMD3(-22, -214, 1.5), SIMD3(-34, -256, 1.9), SIMD3(-22, -308, 2.2)], 3),
    ]
    static let window: Float = 20.48
    static var text = WaterText()

    static func near(_ x: Float, _ z: Float) -> SIMD4<Float> { WaterNear.shared?.at(x, z) ?? SIMD4(60, 0, 0, 0) }
    static var nearMap: MTLTexture? { WaterNear.shared?.map }

    let root = SCNNode()
    var quality = 1.0
    private(set) var ready = false
    private(set) var rise: Float = 0
    private var fade: Float = 0
    private weak var scene: SCNScene?
    private weak var eye: SCNNode?
    private var reaches: [WetReach] = []
    private var cells: [SIMD2<Int32>: (Int32, Int32)] = [:]
    private var materials: [SCNMaterial] = []
    private var waiting: [() -> SCNNode] = []
    private var mist: SCNNode?
    private var pools: [SCNNode] = []
    private var last: Double?
    private var stir: WaterStir?
    private var spray: WaterSpray?
    private var basin: WetBasin?
    private var puddles: Float = 0

    init(_ made: Made, scene: SCNScene, eye: SCNNode, now: Bool = false) {
        self.scene = scene
        self.eye = eye
        root.name = "Water"
        scene.rootNode.addChildNode(root)
        stir = WaterStir()
        spray = WaterSpray()
        if let spray { root.addChildNode(spray.node) }
        install(made)
        if now {
            while !waiting.isEmpty { root.addChildNode(waiting.removeLast()()) }
            fade = 1
        }
    }

    struct Made: @unchecked Sendable {
        fileprivate var reaches: [WetReach]
        fileprivate var basin: WetBasin
        var skies: MTLTexture?
        var flows: [(flow: MTLTexture, shape: MTLTexture, sky: MTLTexture)]
        var ripple: MTLTexture?
        var pool: MTLTexture?
        fileprivate var sheets: [[WetMesh]]
        fileprivate var stones: [WetMesh]
        fileprivate var puddles: [WetMesh]
        fileprivate var mist: WetMesh
    }

    static func prepare() -> Made {
        let reaches = lines.map { WetReach($0.points, seed: $0.seed) }
        for reach in reaches { reach.solve() }
        let basin = WetBasin(SIMD2(-60, -40), SIMD2(112, 92))
        WaterNear.shared = WaterNear(reaches, basin)
        let shape = WaterHorizon()
        return Made(
            reaches: reaches, basin: basin, skies: shape.field(basin.origin, SIMD2(112, 92)),
            flows: reaches.compactMap { r in
                guard let f = flowMap(r), let s = shapeMap(r), let k = shape.line(r) else { return nil }
                return (f, s, k)
            },
            ripple: rippleMap(), pool: poolMap(basin), sheets: reaches.map(sheet), stones: boulders(reaches), puddles: pans(basin), mist: vapour(reaches))
    }

    private func install(_ made: Made) {
        guard made.flows.count == made.reaches.count, let ripple = made.ripple, let pool = made.pool, let skies = made.skies else { return }
        reaches = made.reaches
        basin = made.basin
        for (r, reach) in reaches.enumerated() {
            for i in 0..<reach.count {
                let c = reach.centre[i], cell = SIMD2(Int32(floor(c.x / 2)), Int32(floor(c.y / 2)))
                for dx in Int32(-3)...3 { for dz in Int32(-3)...3 {
                    let at = cell &+ SIMD2(dx, dz)
                    if let old = cells[at] {
                        let m = SIMD2((Float(at.x) + 0.5) * 2, (Float(at.y) + 0.5) * 2)
                        if simd_distance_squared(reaches[Int(old.0)].centre[Int(old.1)], m) <= simd_distance_squared(c, m) { continue }
                    }
                    cells[at] = (Int32(r), Int32(i))
                } }
            }
        }
        let sky = scene?.lightingEnvironment.contents as? MTLTexture
        func common(_ m: SCNMaterial) {
            bind(m, "rippleMap", ripple, .repeat)
            if let sky { bind(m, "skyMap", sky, .clamp) }
            if let map = stir?.shown { bind(m, "stirMap", map, .repeat) }
            materials.append(m)
        }
        let gravel = Scans.shared.has(.gravel), cliff = Scans.shared.has(.cliff)
        for (k, reach) in reaches.enumerated() {
            let m = Self.text.stream(gravel, sky: sky != nil)
            if gravel { _ = Scans.shared.bind(m, [.gravel]) }
            bind(m, "flowMap", made.flows[k].flow, .clamp)
            bind(m, "shapeMap", made.flows[k].shape, .clamp)
            bind(m, "horizonMap", made.flows[k].sky, .repeat)
            m.setValue(NSValue(scnVector4: SCNVector4(Float(reach.count) * WetReach.step, WetReach.half * 2 + WetReach.gap, WetReach.half, Float(k) * 13.7)), forKey: "waterSpan")
            common(m)
            for mesh in made.sheets[k] where !mesh.faces.isEmpty { waiting.append { mesh.node("Stream", m, order: 20) } }
        }
        let p = Self.text.puddle(gravel, sky: sky != nil)
        bind(p, "poolMap", pool, .clamp)
        bind(p, "horizonMap", skies, .clamp)
        p.setValue(NSValue(scnVector4: SCNVector4(made.basin.origin.x, made.basin.origin.y, Float(made.basin.wide) * WetBasin.step, Float(made.basin.tall) * WetBasin.step)), forKey: "waterSpan")
        common(p)
        for mesh in made.puddles where !mesh.faces.isEmpty {
            waiting.append { [weak self] in
                let node = mesh.node("Puddles", p, order: 19)
                self?.pools.append(node)
                return node
            }
        }
        let rock = Self.text.stone(cliff)
        if cliff { _ = Scans.shared.bind(rock, [.cliff]) }
        materials.append(rock)
        for mesh in made.stones where !mesh.faces.isEmpty {
            waiting.append {
                let node = mesh.node("Stream stones", rock)
                node.castsShadow = false
                return node
            }
        }
        if !made.mist.faces.isEmpty {
            let v = Self.text.vapour()
            bind(v, "rippleMap", ripple, .repeat)
            materials.append(v)
            waiting.append { made.mist.node("Fall mist", v, order: 30) }
        }
        if let m = spray?.node.geometry?.firstMaterial { materials.append(m) }
        for m in materials { m.setValue(NSNumber(value: Float(0)), forKey: "waterFade") }
        ready = true
    }

    private func bind(_ m: SCNMaterial, _ name: String, _ map: MTLTexture, _ wrap: SCNWrapMode) {
        let p = SCNMaterialProperty(contents: map)
        p.mipFilter = map.mipmapLevelCount > 1 ? .linear : .none
        p.minificationFilter = .linear
        p.magnificationFilter = .linear
        p.wrapS = wrap
        p.wrapT = wrap
        m.setValue(p, forKey: name)
    }

    func reset() {
        rise = 0
        last = nil
        stir?.clear()
        spray?.clear()
    }

    func restore(rise: Float) { self.rise = max(0, min(1, rise)) }

    func update(time: Double, weather: WeatherState, flash: Double = 0) {
        let dt = Float(max(0, min(30, time - (last ?? time))))
        last = time
        guard ready else { return }
        let rain = Float(weather.rain)
        rise += (rain - rise) * (1 - exp(-dt / (rain > rise ? 240 : 700)))
        puddles = Float(weather.puddles)
        if !waiting.isEmpty { root.addChildNode(waiting.removeLast()()) } else if fade < 1 { fade = min(1, fade + max(dt, 1 / 120) / 1.5) }
        let dry = puddles < 0.015
        for node in pools where node.isHidden != dry { node.isHidden = dry }
        let place = eye?.simdWorldPosition ?? .zero
        let phase = Float(time.truncatingRemainder(dividingBy: 3600)), air = Air.shared.state
        let glow = SkyCycle.horizon * 0.55 + SkyCycle.zenith * 0.45
        let moon = SkyCycle.moonLight * SkyCycle.direct
        let state = SCNVector4(rise * 0.10, rain, puddles, phase)
        let blow = SCNVector4(air.blow.x, air.blow.y, air.gust, air.phase)
        for m in materials {
            m.setValue(NSValue(scnVector4: state), forKey: "waterState")
            m.setValue(NSValue(scnVector4: blow), forKey: "waterAir")
            m.setValue(NSValue(scnVector4: SCNVector4(glow.x, glow.y, glow.z, 1 + 2 * flash)), forKey: "waterGlow")
            m.setValue(NSValue(scnVector4: SCNVector4(moon.x, moon.y, moon.z, 0)), forKey: "waterMoon")
            if fade <= 1 { m.setValue(NSNumber(value: fade), forKey: "waterFade") }
        }
        stir?.step(dt, around: SIMD2(place.x, place.z))
        spray?.step(time)
    }

    func disturb(x: Double, z: Double, radius: Double, strength: Double) {
        guard ready, radius > 0, x.isFinite, z.isFinite, let eye else { return }
        let p = SIMD2(Float(x), Float(z)), place = eye.simdWorldPosition
        guard let spot = spot(p.x, p.y), spot.depth > 0.008 else { return }
        let far = simd_distance(place, SIMD3(p.x, spot.level, p.y))
        guard Governor.detail.pixelsPerMeter(distance: far) > 14 else { return }
        let power = Float(min(4, max(0, strength)))
        if max(abs(p.x - place.x), abs(p.y - place.z)) < Self.window / 2 { stir?.add(p, Float(min(2, radius)), power * min(1, spot.depth * 12)) }
        if power > 0.35 { spray?.burst(SIMD3(p.x, spot.level, p.y), Float(min(1.5, radius)), power * min(1, 0.3 + spot.depth * 5), spot.flow, last ?? 0) }
    }

    func step(x: Double, z: Double, speed: Double) { disturb(x: x, z: z, radius: 0.13, strength: 0.25 + 0.22 * speed) }
    func hoof(x: Double, z: Double, speed: Double) { disturb(x: x, z: z, radius: 0.12, strength: 0.5 + 0.2 * speed) }
    func wheel(x: Double, z: Double, speed: Double) { disturb(x: x, z: z, radius: 0.22, strength: 0.15 + 0.3 * speed) }
    func strike(x: Double, z: Double, mass: Double, speed: Double) {
        let energy = 0.5 * max(0, mass) * speed * speed
        disturb(x: x, z: z, radius: min(1.5, 0.08 + 0.055 * cbrt(max(0, mass))), strength: min(4, 0.4 + 0.22 * pow(energy, 0.3)))
    }

    func spot(_ x: Float, _ z: Float) -> WaterSpot? {
        if let (r, k) = cells[SIMD2(Int32(floor(x / 2)), Int32(floor(z / 2)))] {
            let reach = reaches[Int(r)], p = SIMD2(x, z)
            var i = Int(k)
            for _ in 0..<12 {
                let move = Int((simd_dot(p - reach.centre[i], reach.along[i]) / WetReach.step).rounded())
                if move == 0 { break }
                i = min(reach.count - 1, max(0, i + move))
            }
            let t = reach.along[i], off = p - reach.centre[i], n = off.y * t.x - off.x * t.y
            if abs(n) < WetReach.half {
                let at = i * WetReach.across + min(WetReach.across - 1, max(0, Int((n + WetReach.half) / WetReach.gap + 0.5)))
                let deep = reach.level[at] + rise * 0.10 - reach.bed[at]
                if deep > 0 {
                    return WaterSpot(level: reach.level[at] + rise * 0.10, depth: deep, flow: t * reach.pushS[at] + SIMD2(-t.y, t.x) * reach.pushN[at], foam: reach.foam[at])
                }
            }
        }
        guard let basin else { return nil }
        let i = Int((x - basin.origin.x) / WetBasin.step + 0.5), j = Int((z - basin.origin.y) / WetBasin.step + 0.5)
        guard i >= 0, j >= 0, i < basin.wide, j < basin.tall else { return nil }
        let m = basin.map[j * basin.wide + i]
        let deep = m.x - m.y * (1 - min(1, puddles * (0.5 + 1.1 * m.z)))
        return deep > 0 && m.z > 0.05 ? WaterSpot(level: basin.ground[j * basin.wide + i] + 0.01, depth: deep, flow: .zero, foam: 0) : nil
    }

    func level(_ x: Double, _ z: Double) -> Double? { spot(Float(x), Float(z)).map { Double($0.level) } }

    fileprivate static func texture(_ format: MTLPixelFormat, _ wide: Int, _ tall: Int, _ deep: Int = 1, mips: Bool = false, _ body: UnsafeRawPointer, _ size: Int) -> MTLTexture? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let plan = MTLTextureDescriptor()
        plan.textureType = deep > 1 ? .type3D : .type2D
        plan.pixelFormat = format
        plan.width = wide
        plan.height = tall
        plan.depth = deep
        plan.usage = .shaderRead
        plan.mipmapLevelCount = mips ? Int(log2(Double(max(wide, tall)))) + 1 : 1
        guard let map = device.makeTexture(descriptor: plan) else { return nil }
        map.replace(region: MTLRegionMake3D(0, 0, 0, wide, tall, deep), mipmapLevel: 0, slice: 0, withBytes: body, bytesPerRow: wide * size, bytesPerImage: wide * tall * size)
        if mips, let commands = device.makeCommandQueue()?.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: map)
            blit.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
        }
        return map
    }

    fileprivate static func half(_ list: [W4], _ wide: Int, _ tall: Int, mips: Bool = false) -> MTLTexture? {
        let packed = list.map { SIMD4<Float16>($0) }
        return packed.withUnsafeBytes { texture(.rgba16Float, wide, tall, mips: mips, $0.baseAddress!, 8) }
    }

    private static func flowMap(_ r: WetReach) -> MTLTexture? {
        half((0..<(r.count * WetReach.across)).map { W4(r.pushS[$0], r.pushN[$0], max(-1, r.level[$0] - r.bed[$0]), r.foam[$0]) }, WetReach.across, r.count, mips: true)
    }

    private static func shapeMap(_ r: WetReach) -> MTLTexture? {
        let wide = WetReach.across
        return half((0..<(r.count * wide)).map { k in
            let i = k / wide, j = k % wide
            let a = max(0, i - 1), b = min(r.count - 1, i + 1), c = max(0, j - 1), d = min(wide - 1, j + 1)
            let ls = (r.level[b * wide + j] - r.level[a * wide + j]) / (Float(b - a) * WetReach.step), ln = (r.level[i * wide + d] - r.level[i * wide + c]) / (Float(d - c) * WetReach.gap)
            return W4(ls, ln, r.churn[k], wetStep(0.35, 1.2, -ls))
        }, wide, r.count, mips: true)
    }

    private static func poolMap(_ b: WetBasin) -> MTLTexture? { half(b.map, b.wide, b.tall, mips: true) }

    private static func rippleMap() -> MTLTexture? {
        let size = 256
        var dice = WetDice(seed: 90210)
        var waves: [(Float, Float, Float, Float)] = []
        for _ in 0..<110 {
            let k = 3 * pow(dice.next(), 1.7) * 11 + 2.5, a = dice.next() * 2 * .pi
            waves.append(((k * cos(a)).rounded(), (k * sin(a)).rounded(), dice.next() * 2 * .pi, pow(k, -1.55) * (0.5 + dice.next())))
        }
        let list = waves
        let cells = 19
        let seeds = (0..<(cells * cells)).map { _ in W3(dice.next(), dice.next(), dice.next()) }
        var out = wetRows(size, W4.zero, wide: size) { j, out in
            for i in 0..<size {
                let x = Float(i) / Float(size) * 2 * .pi, y = Float(j) / Float(size) * 2 * .pi
                var gx: Float = 0, gy: Float = 0, warp = W2.zero
                for w in list {
                    let p = w.0 * x + w.1 * y + w.2, s = sin(p), c = cos(p)
                    let sharp = w.3 * (c * (1 + 0.6 * s))
                    gx += sharp * w.0
                    gy += sharp * w.1
                    if abs(w.0) + abs(w.1) < 14 { warp += W2(s, c) * w.3 }
                }
                let u = Float(i) / Float(size) * Float(cells) + warp.x * 1.6, v = Float(j) / Float(size) * Float(cells) + warp.y * 1.6
                var a: Float = 9, b: Float = 9
                let ci = Int(floor(u)), cj = Int(floor(v))
                for q in -1...1 { for p in -1...1 {
                    let s = seeds[((cj + q) % cells + cells) % cells * cells + ((ci + p) % cells + cells) % cells]
                    let d = hypot(Float(ci + p) + s.x - u, Float(cj + q) + s.y - v) / (0.6 + 0.8 * s.z)
                    if d < a { b = a; a = d } else if d < b { b = d }
                } }
                out.at[j * size + i] = W4(gx, gy, 0, max(0, min(1, 1 - (b - a) * 1.5)))
            }
        }
        var power: Float = 0
        for v in out { power += v.x * v.x + v.y * v.y }
        let scale = 1 / (power / Float(out.count)).squareRoot()
        for k in out.indices { out[k].x *= scale; out[k].y *= scale; out[k].z = out[k].x * out[k].x + out[k].y * out[k].y }
        return half(out, size, size, mips: true)
    }

    private static func sheet(_ r: WetReach) -> [WetMesh] {
        let run = 64, wide = WetReach.across
        return stride(from: 0, to: r.count - 1, by: run).map { first in
            let mesh = WetMesh(), end = min(r.count - 1, first + run)
            for i in first...end {
                for j in 0..<wide {
                    let k = i * wide + j, p = r.spot(i, j), t = r.along[i]
                    let y = max(r.level[k], r.land[k] + 0.02)
                    mesh.points.append(WetVertex(place: W3(p.x, y, p.y), normal: W3(0, 1, 0), a: W4(t.x, t.y, 0, 0), b: W4((Float(i) + 0.5) / Float(r.count), (Float(j) + 0.5) / Float(wide), r.level[k], r.land[k])))
                }
            }
            for i in 0..<(end - first) {
                for j in 0..<(wide - 1) {
                    let k = UInt32(i * wide + j), w = UInt32(wide), row = (first + i) * wide + j
                    if (0...1).allSatisfy({ a in (0...1).allSatisfy { b in r.land[row + a * wide + b] > r.level[row + a * wide + b] + 0.55 } }) { continue }
                    mesh.faces += [k, k + 1, k + w, k + 1, k + w + 1, k + w]
                }
            }
            return mesh
        }
    }

    private static func boulders(_ reaches: [WetReach]) -> [WetMesh] {
        var shapes: [([W3], [UInt32])] = []
        for level in 1...3 {
            let q = (1 + Float(5).squareRoot()) / 2
            var p: [W3] = [W3(-1, q, 0), W3(1, q, 0), W3(-1, -q, 0), W3(1, -q, 0), W3(0, -1, q), W3(0, 1, q), W3(0, -1, -q), W3(0, 1, -q), W3(q, 0, -1), W3(q, 0, 1), W3(-q, 0, -1), W3(-q, 0, 1)].map(simd_normalize)
            var f: [UInt32] = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
            for _ in 0..<level {
                var made: [UInt64: UInt32] = [:], next: [UInt32] = []
                func middle(_ a: UInt32, _ b: UInt32) -> UInt32 {
                    let key = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
                    if let k = made[key] { return k }
                    p.append(simd_normalize(p[Int(a)] + p[Int(b)]))
                    made[key] = UInt32(p.count - 1)
                    return UInt32(p.count - 1)
                }
                for t in stride(from: 0, to: f.count, by: 3) {
                    let a = middle(f[t], f[t + 1]), b = middle(f[t + 1], f[t + 2]), c = middle(f[t + 2], f[t])
                    next += [f[t], a, c, f[t + 1], b, a, f[t + 2], c, b, a, b, c]
                }
                f = next
            }
            shapes.append((p, f))
        }
        var chunks: [SIMD2<Int32>: WetMesh] = [:]
        for reach in reaches {
            for stone in reach.stones {
                let shape = shapes[stone.size.x > 0.34 ? 2 : stone.size.x > 0.15 ? 1 : 0]
                let cell = SIMD2(Int32(floor(stone.at.x / 20)), Int32(floor(stone.at.z / 20)))
                let mesh = chunks[cell] ?? WetMesh()
                chunks[cell] = mesh
                let c = cos(stone.turn), s = sin(stone.turn), seed = stone.seed
                var dice = WetDice(seed: UInt64(seed * 1000) &+ 5)
                let cuts = (0..<7).map { _ -> W4 in
                    let d = simd_normalize(W3(dice.span(-1, 1), dice.span(-0.5, 1), dice.span(-1, 1)))
                    return W4(d, dice.span(0.62, 0.95))
                }
                let body = shape.0.map { v -> W3 in
                    var far: Float = 1
                    for cut in cuts {
                        let d = v.x * cut.x + v.y * cut.y + v.z * cut.z
                        if d > 0.05 {
                            let edge = cut.w / d
                            far = min(far, edge) - 0.05 * max(0, 0.1 - abs(far - edge)) * 5
                        }
                    }
                    far *= 0.93 + 0.14 * wetNoise(v.x * 2.1 + seed, v.z * 2.1 + v.y * 1.7) + 0.05 * wetNoise(v.x * 6 + seed, v.z * 6 + v.y * 5)
                    let p = v * far * stone.size
                    return W3(p.x * c - p.z * s, p.y, p.x * s + p.z * c)
                }
                var normals = [W3](repeating: .zero, count: body.count)
                for t in stride(from: 0, to: shape.1.count, by: 3) {
                    let i = Int(shape.1[t]), j = Int(shape.1[t + 1]), k = Int(shape.1[t + 2])
                    let n = simd_cross(body[j] - body[i], body[k] - body[i])
                    normals[i] += n
                    normals[j] += n
                    normals[k] += n
                }
                let first = UInt32(mesh.points.count)
                for k in body.indices { mesh.points.append(WetVertex(place: stone.at + body[k], normal: simd_normalize(normals[k]), a: W4(1, 0, 0, 1), b: W4(stone.level, seed, stone.at.y, stone.size.y))) }
                mesh.faces += shape.1.map { $0 + first }
            }
        }
        return Array(chunks.values)
    }

    private static func pans(_ b: WetBasin) -> [WetMesh] {
        let pace = 2, block = 64
        var out: [WetMesh] = []
        for bj in stride(from: 0, to: b.tall - pace, by: block) {
            for bi in stride(from: 0, to: b.wide - pace, by: block) {
                let mesh = WetMesh()
                var known: [Int: UInt32] = [:]
                func corner(_ i: Int, _ j: Int) -> UInt32 {
                    let k = j * b.wide + i
                    if let v = known[k] { return v }
                    let x = b.origin.x + Float(i) * WetBasin.step, z = b.origin.y + Float(j) * WetBasin.step
                    mesh.points.append(WetVertex(place: W3(x, b.ground[k] + 0.015, z), normal: W3(0, 1, 0), a: W4(1, 0, 0, 1), b: .zero))
                    known[k] = UInt32(mesh.points.count - 1)
                    return UInt32(mesh.points.count - 1)
                }
                for j in stride(from: bj, to: min(b.tall - 1 - pace, bj + block), by: pace) {
                    for i in stride(from: bi, to: min(b.wide - 1 - pace, bi + block), by: pace) {
                        var used = false
                        for q in 0...pace { for p in 0...pace { let m = b.map[(j + q) * b.wide + i + p]; if m.z > 0.02 && m.x > -0.05 { used = true } } }
                        if !used { continue }
                        let a = corner(i, j), c = corner(i + pace, j), d = corner(i, j + pace), e = corner(i + pace, j + pace)
                        mesh.faces += [a, d, c, c, d, e]
                    }
                }
                if !mesh.faces.isEmpty { out.append(mesh) }
            }
        }
        return out
    }

    private static func vapour(_ reaches: [WetReach]) -> WetMesh {
        let mesh = WetMesh()
        var dice = WetDice(seed: 4411)
        for reach in reaches {
            for fall in reach.falls {
                for _ in 0..<(2 + Int(fall.power * 5)) {
                    let side = dice.span(-0.7, 0.7) * fall.wide, seed = dice.next(), first = UInt32(mesh.points.count)
                    let p = fall.at + W3(-fall.along.y * side, 0.05, fall.along.x * side)
                    for (u, v) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)] {
                        mesh.points.append(WetVertex(place: p, normal: W3(0, 1, 0), a: W4(fall.along.x, fall.along.y, 0, 0), b: W4(u, v, seed, fall.power)))
                    }
                    mesh.faces += [first, first + 1, first + 2, first, first + 2, first + 3]
                }
            }
        }
        return mesh
    }
}

private struct WaterHorizon {
    let step: Float = 3
    let origin = W2(-240, -300)
    let wide = 164, tall = 194
    let height: [Float]

    init() {
        let step = step, origin = origin, wide = wide
        height = wetRows(tall, Float(0), wide: wide) { j, out in
            for i in 0..<wide {
                let x = origin.x + Float(i) * step, z = origin.y + Float(j) * step
                var h = groundHeight(x, z)
                let p = Site.Spot(Double(x), Double(z))
                for wall in Site.walls where wallGap(p, wall) < 2.2 { h = max(h, Float(Site.height(p.x, p.z) + wall.height)) }
                out.at[j * wide + i] = h
            }
        }
    }

    private func sweep(_ p: W2, _ y: Float, _ a: Float, _ near: Float) -> Float {
        let d = W2(cos(a), sin(a))
        var top: Float = 0, r = near
        while r < 150 {
            let q = (p + d * r - origin) / step
            let i = min(wide - 2, max(0, Int(q.x))), j = min(tall - 2, max(0, Int(q.y)))
            let u = max(0, min(1, q.x - Float(i))), v = max(0, min(1, q.y - Float(j))), k = j * wide + i
            let h = (height[k] * (1 - u) + height[k + 1] * u) * (1 - v) + (height[k + wide] * (1 - u) + height[k + wide + 1] * u) * v
            top = max(top, (h - y) / r)
            r *= 1.16
        }
        return top / (1 + top * top).squareRoot()
    }

    func line(_ reach: WetReach) -> MTLTexture? {
        let rows = (reach.count + 3) / 4
        let list = wetRows(rows, UInt8(0), wide: 32) { j, out in
            let i = min(reach.count - 1, j * 4 + 2), p = reach.centre[i], y = reach.level[i * WetReach.across + WetReach.across / 2]
            for a in 0..<32 {
                let angle = (Float(a) + 0.5) / 32 * 2 * .pi, d = W2(cos(angle), sin(angle))
                var top: Float = 0
                for r in [Float(2.5), 3.5, 5, 7] { let q = p + d * r; top = max(top, (groundHeight(q.x, q.y) - y) / r) }
                out.at[j * 32 + a] = UInt8(255 * max(top / (1 + top * top).squareRoot(), sweep(p, y, angle, 5)))
            }
        }
        return Self.map(list, 32, rows, 1)
    }

    func field(_ low: W2, _ high: W2) -> MTLTexture? {
        let list = wetRows(32 * 16, UInt8(0), wide: 40) { row, out in
            let a = row / 32, j = row % 32
            for i in 0..<40 {
                let p = low + (high - low) * W2((Float(i) + 0.5) / 40, (Float(j) + 0.5) / 32)
                out.at[row * 40 + i] = UInt8(255 * sweep(p, groundHeight(p.x, p.y), (Float(a) + 0.5) / 16 * 2 * .pi, 2.5))
            }
        }
        return Self.map(list, 40, 32, 16)
    }

    private static func map(_ list: [UInt8], _ wide: Int, _ tall: Int, _ deep: Int) -> MTLTexture? {
        let plan = MTLTextureDescriptor()
        plan.textureType = deep > 1 ? .type3D : .type2D
        plan.pixelFormat = .r8Unorm
        plan.width = wide
        plan.height = tall
        plan.depth = deep
        plan.usage = .shaderRead
        guard let map = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: plan) else { return nil }
        list.withUnsafeBytes { map.replace(region: MTLRegionMake3D(0, 0, 0, wide, tall, deep), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!, bytesPerRow: wide, bytesPerImage: wide * tall) }
        return map
    }
}

private final class WaterNear: @unchecked Sendable {
    nonisolated(unsafe) static var shared: WaterNear?
    let low = W2(-190, -250), wide = 190, tall = 240
    let cells: [W4]
    let map: MTLTexture?

    init(_ reaches: [WetReach], _ basin: WetBasin) {
        let marks = reaches.map { reach in
            stride(from: 0, to: reach.count, by: 6).map { i -> (W2, Float, Float, Float) in
                let row = i * WetReach.across
                var wet = 0, air: Float = 0
                for j in 0..<WetReach.across where reach.depth[row + j] > 0.02 { wet += 1; air = max(air, reach.foam[row + j]) }
                return (reach.centre[i], Float(wet) * WetReach.gap / 2, reach.level[row + WetReach.across / 2], min(1, air))
            }
        }.flatMap { $0 }
        let low = low
        let list = wetRows(tall, W4.zero, wide: wide) { j, out in
            for i in 0..<190 {
                let p = low + W2(Float(i) + 0.5, Float(j) + 0.5) * 2
                var best = W4(60, 0, 0, 0)
                for m in marks {
                    let d = simd_distance(p, m.0) - m.1
                    if d < best.x { best = W4(d, m.2, 0, m.3 * (1 - wetStep(2, 14, d))) }
                }
                best.z = 1 - wetStep(0, 7, best.x)
                let q = (p - basin.origin) / WetBasin.step
                let u = Int(q.x), v = Int(q.y)
                if u > 3, v > 3, u < basin.wide - 4, v < basin.tall - 4 {
                    var low: Float = 0
                    for b in -3...3 { for a in -3...3 { let c = basin.map[(v + b) * basin.wide + u + a]; if c.x > -0.03 { low += c.z / 49 } } }
                    best.z = max(best.z, min(1, low * 1.6))
                }
                out.at[j * 190 + i] = best
            }
        }
        cells = list
        map = Water.half(list, wide, tall)
    }

    func at(_ x: Float, _ z: Float) -> W4 {
        let u = max(0, min(Float(wide) - 1.001, (x - low.x) / 2 - 0.5)), v = max(0, min(Float(tall) - 1.001, (z - low.y) / 2 - 0.5))
        let i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j), k = j * wide + i
        return cells.withUnsafeBufferPointer { c in
            (c[k] * (1 - a) + c[k + 1] * a) * (1 - b) + (c[k + wide] * (1 - a) + c[k + wide + 1] * a) * b
        }
    }
}

private final class WaterStir {
    static let size = 256
    let shown: MTLTexture
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private var state: [MTLTexture]
    private var pending: [SIMD4<Float>] = []
    private var quiet = 100.0
    private var debt: Float = 0
    private var turn = 0
    private let gate = DispatchSemaphore(value: 2)

    private struct Setup {
        var eye: SIMD2<Float>
        var count: Int32
        var clear: Int32
    }

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.code, options: nil), let work = library.makeFunction(name: "waterStir"),
              let pipeline = try? device.makeComputePipelineState(function: work) else { return nil }
        func map(_ format: MTLPixelFormat) -> MTLTexture? {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Self.size, height: Self.size, mipmapped: false)
            plan.usage = [.shaderRead, .shaderWrite]
            plan.storageMode = .private
            return device.makeTexture(descriptor: plan)
        }
        guard let a = map(.rgba16Float), let b = map(.rgba16Float), let c = map(.rgba16Float) else { return nil }
        (self.queue, self.pipeline, state, shown) = (queue, pipeline, [a, b], c)
        run(SIMD2(0, 0), clear: true)
    }

    func add(_ p: SIMD2<Float>, _ radius: Float, _ power: Float) {
        guard pending.count < 48 else { return }
        pending.append(SIMD4(p.x, p.y, max(0.09, radius), power))
        quiet = 0
    }

    func clear() {
        pending = []
        quiet = 100
        run(SIMD2(0, 0), clear: true)
    }

    func step(_ dt: Float, around eye: SIMD2<Float>) {
        guard quiet < 7 else { return }
        quiet += Double(dt)
        debt = min(0.05, debt + dt)
        var laps = 0
        while debt > 1 / 60, laps < 2 {
            debt -= 1 / 60
            laps += 1
            run(eye, clear: false)
        }
    }

    private func run(_ eye: SIMD2<Float>, clear: Bool) {
        guard clear || gate.wait(timeout: .now()) == .success else { return }
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { if !clear { gate.signal() }; return }
        var setup = Setup(eye: eye, count: Int32(pending.count), clear: clear ? 1 : 0)
        var list = pending.isEmpty ? [SIMD4<Float>.zero] : pending
        pending = []
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(state[turn], index: 0)
        encoder.setTexture(state[1 - turn], index: 1)
        encoder.setTexture(shown, index: 2)
        encoder.setBytes(&setup, length: MemoryLayout<Setup>.stride, index: 0)
        encoder.setBytes(&list, length: list.count * 16, index: 1)
        encoder.dispatchThreads(MTLSize(width: Self.size, height: Self.size, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
        turn = 1 - turn
        if !clear { commands.addCompletedHandler { [gate] _ in gate.signal() } }
        commands.commit()
    }

    private static let code = """
    #include <metal_stdlib>
    using namespace metal;
    struct Setup { float2 eye; int count; int clear; };
    kernel void waterStir(texture2d<float, access::read> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]],
        texture2d<float, access::write> shown [[texture(2)]], constant Setup& setup [[buffer(0)]], constant float4* hits [[buffer(1)]], uint2 at [[thread_position_in_grid]]) {
        if (setup.clear) { to.write(float4(0.0), at); shown.write(float4(0.0), at); return; }
        const uint m = 255;
        const float cell = 0.08;
        float2 base = (float2(at) + 0.5) * cell;
        float2 world = base + round((setup.eye - base) / 20.48) * 20.48;
        float4 c = from.read(at);
        float4 l = from.read(uint2((at.x + m) & m, at.y)), r = from.read(uint2((at.x + 1) & m, at.y));
        float4 u = from.read(uint2(at.x, (at.y + m) & m)), d = from.read(uint2(at.x, (at.y + 1) & m));
        float round4 = l.x + r.x + u.x + d.x;
        float next = 2.0 * c.x - c.y + 0.055 * (round4 - 4.0 * c.x);
        next = mix(next, round4 * 0.25, 0.018) * 0.985;
        float silt = mix(c.z, (l.z + r.z + u.z + d.z) * 0.25, 0.10) * 0.9955;
        float froth = mix(c.w, (l.w + r.w + u.w + d.w) * 0.25, 0.06) * 0.972;
        for (int i = 0; i < setup.count; ++i) {
            float4 h = hits[i];
            float q = length(world - h.xy) / h.z;
            if (q > 3.0) { continue; }
            next += h.w * 0.022 * (exp(-q * q) * 1.0 - 0.45 * exp(-(q - 1.5) * (q - 1.5) * 4.0));
            silt = min(1.0, silt + 0.16 * h.w * exp(-q * q * 0.5));
            froth = min(1.0, froth + 0.30 * h.w * exp(-(q - 0.8) * (q - 0.8) * 3.0));
        }
        float2 edge = abs(world - setup.eye) / 10.24;
        float keep = 1.0 - smoothstep(0.82, 0.96, max(edge.x, edge.y));
        next = clamp(next, -0.10, 0.10);
        to.write(float4(next, c.x, silt, froth) * keep, at);
        shown.write(float4(float2(r.x - l.x, d.x - u.x) / (2.0 * cell), silt, froth) * keep, at);
    }
    """
}

private final class WaterSpray {
    static let slots = 24, drops = 26
    let node: SCNNode
    private let buffer: MTLBuffer
    private var next = 0
    private var ends = 0.0
    private var dice = WetDice(seed: 771)

    private struct Drop {
        var place: SIMD4<Float>
        var speed: SIMD4<Float>
        var corner: SIMD4<Float>
    }

    init?() {
        let count = Self.slots * Self.drops * 4, size = MemoryLayout<Drop>.stride
        guard let device = MTLCreateSystemDefaultDevice(), let buffer = device.makeBuffer(length: count * size, options: .storageModeShared) else { return nil }
        memset(buffer.contents(), 0, count * size)
        self.buffer = buffer
        func source(_ kind: SCNGeometrySource.Semantic, _ format: MTLVertexFormat, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(buffer: buffer, vertexFormat: format, semantic: kind, vertexCount: count, dataOffset: offset, dataStride: size)
        }
        var faces: [UInt32] = []
        for k in 0..<UInt32(Self.slots * Self.drops) { faces += [k * 4, k * 4 + 1, k * 4 + 2, k * 4, k * 4 + 2, k * 4 + 3] }
        let shape = SCNGeometry(sources: [source(.vertex, .float3, 0), source(.normal, .float3, 16), source(.texcoord, .float2, 32), source(.texcoord, .float2, 40)], elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        shape.materials = [Water.text.spray()]
        shape.boundingBox = (SCNVector3(-300, -60, -330), SCNVector3(300, 120, 300))
        node = SCNNode(geometry: shape)
        node.name = "Water spray"
        node.castsShadow = false
        node.renderingOrder = 40
        node.isHidden = true
    }

    func clear() {
        memset(buffer.contents(), 0, buffer.length)
        node.isHidden = true
        ends = 0
    }

    func burst(_ p: SIMD3<Float>, _ radius: Float, _ power: Float, _ flow: SIMD2<Float>, _ time: Double) {
        let out = buffer.contents().bindMemory(to: Drop.self, capacity: buffer.length / MemoryLayout<Drop>.stride) + next * Self.drops * 4
        next = (next + 1) % Self.slots
        let start = Float(time.truncatingRemainder(dividingBy: 3600)), want = Int(Float(Self.drops) * min(1, 0.25 + power * 0.3))
        for k in 0..<Self.drops {
            let a = dice.span(0, 2 * .pi), lean = dice.span(0.25, 1), lift = (0.7 + power * 0.75) * dice.span(0.45, 1.1)
            let way = W3(cos(a) * lean * 0.7 + flow.x * 0.4, lift, sin(a) * lean * 0.7 + flow.y * 0.4) * W3(0.6 + power * 0.35, 1, 0.6 + power * 0.35)
            let at = p + W3(cos(a), 0, sin(a)) * radius * dice.span(0.3, 0.9)
            let size = k < want ? 0.003 + 0.010 * pow(dice.next(), 3) * min(1.6, 0.6 + power * 0.4) : 0
            for (q, c) in [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)].enumerated() {
                out[k * 4 + q] = Drop(place: W4(at, 0), speed: W4(way, 0), corner: W4(c.0, c.1, start, size))
            }
        }
        node.isHidden = false
        ends = time + 1.6
    }

    func step(_ time: Double) {
        if !node.isHidden && (time > ends || time < ends - 5) { node.isHidden = true }
    }
}

struct WaterText {
    static let arguments = """
    #pragma arguments
    texture2d<float> rippleMap;
    float4 waterState;
    float4 waterAir;
    float4 waterGlow;
    float4 waterMoon;
    float waterFade;
    """

    static let tools = """
    \(Air.metal)
    constexpr sampler waterWrap(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    constexpr sampler waterEdge(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constexpr sampler waterRing(filter::linear, s_address::repeat, t_address::clamp_to_edge);
    constexpr sampler waterDeep(filter::linear, s_address::clamp_to_edge, t_address::clamp_to_edge, r_address::repeat);
    constexpr sampler waterSky(filter::linear, mip_filter::linear);
    static inline float waterHash(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
    static float2 waterRain(float2 p, float time, float rain, float fine) {
        float2 sum = float2(0.0);
        for (int layer = 0; layer < 3; ++layer) {
            float size = layer == 0 ? 0.17 : layer == 1 ? 0.23 : 0.31;
            float2 q = (layer == 1 ? float2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) : p) / size + float(layer) * 17.3;
            float2 cell = floor(q);
            float seed = waterHash(cell + float(layer) * 3.1);
            float beat = time * (1.7 + 0.9 * seed) + seed * 19.0;
            float lap = floor(beat), age = beat - lap;
            float pick = waterHash(cell * 1.7 + lap * 0.37);
            if (pick > rain * 1.15) { continue; }
            float2 middle = 0.32 + 0.36 * float2(waterHash(cell + lap * 0.71), waterHash(cell - lap * 0.53));
            float2 away = q - cell - middle;
            float reach = length(away), front = age * 0.34;
            float gap = reach - front;
            float wave = sin(gap * 62.0) * exp(-gap * gap * 420.0) * (1.0 - age) * (1.0 - age);
            sum += away / max(reach, 0.01) * wave * (0.6 + 0.8 * seed);
        }
        return sum * fine;
    }
    static float waterCloud(texture2d<float> map, float2 p) {
        return map.sample(waterWrap, p * 0.137).w * 0.55 + map.sample(waterWrap, p.yx * 0.41 + 0.3).w * 0.45;
    }
    """

    var streamVertex = """
    #pragma varyings
    float3 waterWorld;
    float2 waterUV;
    float2 waterWay;
    #pragma body
    float2 heights = _geometry.texcoords[1];
    float3 p = _geometry.position.xyz;
    p.y = max(heights.x + waterState.x, heights.y + 0.02);
    out.waterWorld = p;
    out.waterUV = _geometry.texcoords[0];
    out.waterWay = _geometry.texcoords[2];
    float3 toEye = scn_frame.inverseViewTransform[3].xyz - p;
    float range = length(toEye);
    _geometry.position.xyz = p + toEye / max(range, 0.01) * min(0.6, range * 0.0022);
    """

    var streamSurface = """
    float3 wp = in.waterWorld;
    float2 T = normalize(in.waterWay), N = float2(-T.y, T.x);
    float2 uv = float2(in.waterUV.y, in.waterUV.x);
    float2 at = float2(uv.y * waterSpan.x, uv.x * waterSpan.y - waterSpan.z);
    float3 eyeGap = scn_frame.inverseViewTransform[3].xyz - wp;
    float range = length(eyeGap);
    float3 V = eyeGap / range;
    float px = max(length(dfdx(wp)), length(dfdy(wp)));
    float time = waterState.w;
    float4 flow = flowMap.sample(waterEdge, uv);
    float4 form = shapeMap.sample(waterEdge, uv);
    float rough = rippleMap.sample(waterWrap, wp.xz * 0.31).w - 0.45;
    float grit = rippleMap.sample(waterWrap, wp.zx * 1.27).w - 0.45;
    float depth = flow.z + waterState.x + rough * 0.05 + grit * 0.022;
    if (depth < -0.42) { discard_fragment(); }
    float speed = length(flow.xy);
    float turb = form.z;

    float rate = 0.55 + 0.55 * speed;
    float beat = time * 0.9 + rough * 0.35;
    float f0 = fract(beat), f1 = fract(beat + 0.5);
    float share = abs(1.0 - 2.0 * f0);
    float even = 1.0 / sqrt(share * share + (1.0 - share) * (1.0 - share));
    float2 drift = float2(flow.x, flow.y) / 0.9;
    float2 l0 = at - drift * (f0 - 0.5) + float2(floor(beat) * 0.37, 0.0), l1 = at - drift * (f1 - 0.5) + float2(floor(beat + 0.5) * 0.53 + 0.7, 0.31);
    float2 stretch = float2(1.0 / (1.0 + 0.55 * min(speed, 2.5)), 1.0);
    float broadTile = 0.55, fineTile = 1.9;
    float4 a = mix(rippleMap.sample(waterWrap, l1 * stretch * broadTile), rippleMap.sample(waterWrap, l0 * stretch * broadTile), share);
    float4 b = mix(rippleMap.sample(waterWrap, l1.yx * stretch.yx * fineTile + 0.2), rippleMap.sample(waterWrap, l0.yx * stretch.yx * fineTile + 0.2), share);
    float4 s = rippleMap.sample(waterWrap, float2(at.x * 0.42, at.y * 0.9) + float2(sin(time * 0.6), cos(time * 0.47)) * 0.012);
    float still = 1.0 - smoothstep(0.03, 0.30, turb);
    float2 breeze = airWind(float4(waterAir), float2(0.0), wp.xz, 0.3);
    float ruffle = min(0.05, length(breeze) * 0.012);
    float ampA = (0.018 + 0.17 * turb + ruffle * 0.4) * even;
    float ampB = (0.010 + 0.12 * turb + ruffle * 0.8) * even;
    float ampS = 0.20 * smoothstep(0.05, 0.5, turb) * (1.0 - 0.6 * smoothstep(0.7, 1.0, turb));
    float2 lean = a.xy * ampA + b.yx * ampB + s.xy * ampS;
    float loose = max(0.0, a.z - dot(a.xy, a.xy)) * ampA * ampA + max(0.0, b.z - dot(b.xy, b.xy)) * ampB * ampB + max(0.0, s.z - dot(s.xy, s.xy)) * ampS * ampS;
    lean += clamp(form.xy, -1.6, 1.6);
    float2 tilt = T * lean.x + N * lean.y;
    float fine = 1.0 - smoothstep(0.006, 0.022, px);
    if (waterState.y > 0.01) {
        if (fine > 0.0) { tilt += waterRain(wp.xz, time, waterState.y, fine) * 0.55 * (1.0 - 0.6 * turb); }
        loose += waterState.y * 0.010 * (1.0 - fine);
    }
    float4 stirred = stirMap.sample(waterWrap, wp.xz / 20.48);
    tilt += stirred.xy;
    float3 n = normalize(float3(-tilt.x, 1.0, -tilt.y));
    float nv = max(dot(n, V), 0.0);
    n = nv < 0.04 ? normalize(n + V * (0.04 - nv)) : n;
    nv = max(nv, 0.04);
    float alpha = clamp(sqrt(0.0009 + 2.0 * loose), 0.03, 0.6);
    float F = 0.02 + 0.98 * pow(1.0 - nv, 5.0) / (1.0 + 5.0 * alpha);

    float3 R = reflect(-V, n);
    R.y = abs(R.y);
    float turnAt = atan2(R.z, R.x) / 6.2831853;
    float hill = horizonMap.sample(waterRing, float2(turnAt, uv.y)).r;
    float blur = 0.03 + alpha * 0.6;
    float open = smoothstep(hill - blur, hill + blur, R.y);
    float3 heaven = WATERSKY(R, clamp(log2(alpha * 128.0) - 0.6, 0.0, 6.0));
    float3 around = WATERSKY(float3(0.0, 1.0, 0.0), 6.0) * waterGlow.w;
    float3 bankTone = (around * 0.55 + waterMoon.rgb * 0.16) * float3(0.060, 0.058, 0.050) * (0.7 + 0.6 * waterHash(floor(float2(turnAt * 40.0, 1.0))));
    bankTone = (around * 0.55 + waterMoon.rgb * 0.16) * float3(0.060, 0.058, 0.050);
    float3 mirror = mix(bankTone, heaven * waterGlow.w, open);

    float deep = max(depth, 0.0);
    float3 into = refract(-V, n, 0.752);
    float path = deep / max(0.35, -into.y);
    float2 floorAt = wp.xz + into.xz * path;
    float3 bedTone;
    float3 bedLean;
    WATERBED
    float3 keep = exp(-float3(3.1, 1.9, 2.3) * (path + deep));
    float3 murk = float3(0.020, 0.024, 0.017);
    float3 body = bedTone * keep * 0.80 + murk * (1.0 - keep);
    body = mix(body, float3(0.050, 0.041, 0.028), stirred.z * 0.6 * smoothstep(0.0, 0.06, deep));

    float4 fa = rippleMap.sample(waterWrap, l0 * float2(0.75, 1.15) * 1.3);
    float4 fb = rippleMap.sample(waterWrap, l1 * float2(0.75, 1.15) * 1.3);
    float lace = mix(fb.w, fa.w, share);
    float lace2 = mix(rippleMap.sample(waterWrap, l1 * 4.1).w, rippleMap.sample(waterWrap, l0 * 4.1).w, share);
    float air = flow.w + stirred.w * 0.8 + form.w * 0.35;
    float froth = lace * 0.62 + lace2 * 0.38;
    float cover = smoothstep(1.02 - air * 1.05, 1.30 - air * 0.75, froth + 0.28);
    cover = mix(cover, saturate(air * 0.62), smoothstep(0.02, 0.12, px));
    float bubbles = saturate(air * 0.55) * (1.0 - cover);
    float3 white = float3(0.50, 0.53, 0.54) * (0.72 + 0.35 * lace2);
    body = mix(body, float3(0.10, 0.12, 0.115), bubbles * 0.65);
    float3 tone = mix(body * (1.0 - F), white, cover);

    float skin = smoothstep(0.0, 0.012 + px * 0.5, depth);
    float shy = smoothstep(0.0, 0.05, depth);
    float damp = smoothstep(-0.30, -0.02, depth + rough * 0.10 + grit * 0.05) * 0.62;
    float sky = saturate(1.0 - hill * 0.55);
    float3 up = normalize(float3(-tilt.x * 0.4 * cover, 1.0, -tilt.y * 0.4 * cover) + bedLean * (1.0 - cover) * 0.8);
    _surface.normal = normalize((scn_frame.viewTransform * float4(n, 0.0)).xyz);
    _surface.tangent = normalize((scn_frame.viewTransform * float4(up, 0.0)).xyz);
    _surface.bitangent = float3(alpha, F * (1.0 - cover), 0.0);
    _surface.diffuse = float4(tone, 1.0);
    _surface.specular = float4(1.0);
    _surface.ambient = float4(0.0);
    _surface.emission = float4(tone * around * sky + mirror * F * (1.0 - cover), 1.0);
    _surface.multiply = float4(1.0);
    float thin = mix(0.55 + 0.45 * smoothstep(0.0, 0.10, deep), 1.0, cover);
    _surface.transparent = float4(1.0);
    _surface.reflective = float4(skin * mix(thin, 1.0, shy) * waterFade, damp * waterFade, 0.0, 0.0);
    """

    var puddleVertex = """
    #pragma varyings
    float3 waterWorld;
    #pragma body
    float3 p = _geometry.position.xyz;
    out.waterWorld = p;
    float3 toEye = scn_frame.inverseViewTransform[3].xyz - p;
    float range = length(toEye);
    _geometry.position.xyz = p + toEye / max(range, 0.01) * min(0.6, range * 0.0022);
    """

    var puddleSurface = """
    float3 wp = in.waterWorld;
    float3 eyeGap = scn_frame.inverseViewTransform[3].xyz - wp;
    float range = length(eyeGap);
    float3 V = eyeGap / range;
    float px = max(length(dfdx(wp)), length(dfdy(wp)));
    float time = waterState.w;
    float2 chart = (wp.xz - waterSpan.xy) / waterSpan.zw + float2(0.5) / float2(waterSpan.zw * 4.0);
    float4 pool = poolMap.sample(waterEdge, chart);
    float rough = rippleMap.sample(waterWrap, wp.xz * 0.23).w - 0.45;
    float grit = rippleMap.sample(waterWrap, wp.zx * 1.13).w - 0.45;
    float lumps = rippleMap.sample(waterWrap, wp.xz * 3.7).w - 0.45;
    float full = saturate(waterState.z * (0.5 + 1.1 * pool.z));
    float depth = pool.x - pool.y * (1.0 - full) - (1.0 - smoothstep(0.02, 0.12, pool.z)) * 0.1;
    depth += rough * 0.016 + grit * 0.009 + lumps * 0.004;
    if (depth < -0.035) { discard_fragment(); }
    float2 breeze = airWind(float4(waterAir), float2(0.0), wp.xz, 0.25);
    float blow = length(breeze);
    float2 way = breeze / max(blow, 0.01);
    float2 q = float2(dot(wp.xz, way), dot(wp.xz, float2(-way.y, way.x)));
    float size = smoothstep(0.0, 0.05, depth);
    float amp = min(0.035, blow * blow * 0.0022) * size;
    float4 a = rippleMap.sample(waterWrap, q * float2(1.5, 0.9) - float2(time * 0.33, 0.0));
    float4 b = rippleMap.sample(waterWrap, q * float2(2.9, 2.1) + float2(-time * 0.47, time * 0.05));
    float2 g = (a.xy + b.xy) * amp;
    float loose = (max(0.0, a.z - dot(a.xy, a.xy)) + max(0.0, b.z - dot(b.xy, b.xy))) * amp * amp;
    float2 tilt = way * g.x + float2(-way.y, way.x) * g.y;
    float fine = 1.0 - smoothstep(0.006, 0.022, px);
    if (waterState.y > 0.01) {
        if (fine > 0.0) { tilt += waterRain(wp.xz, time, waterState.y, fine) * 0.42 * size; }
        loose += waterState.y * 0.006 * (1.0 - fine) * size;
    }
    float4 stirred = stirMap.sample(waterWrap, wp.xz / 20.48);
    tilt += stirred.xy * size;
    float3 n = normalize(float3(-tilt.x, 1.0, -tilt.y));
    float nv = max(dot(n, V), 0.04);
    float alpha = clamp(sqrt(0.0006 + 2.0 * loose), 0.025, 0.5);
    float F = 0.02 + 0.98 * pow(1.0 - nv, 5.0) / (1.0 + 5.0 * alpha);
    float3 R = reflect(-V, n);
    R.y = abs(R.y);
    float turnAt = atan2(R.z, R.x) / 6.2831853;
    float hill = horizonMap.sample(waterDeep, float3(chart, turnAt)).r;
    float blur = 0.025 + alpha * 0.6;
    float open = smoothstep(hill - blur, hill + blur, R.y);
    float3 heaven = WATERSKY(R, clamp(log2(alpha * 128.0) - 0.6, 0.0, 6.0));
    float3 around = WATERSKY(float3(0.0, 1.0, 0.0), 6.0) * waterGlow.w;
    float3 bankTone = (around * 0.6 + waterMoon.rgb * 0.22) * float3(0.085, 0.080, 0.070);
    float3 mirror = mix(bankTone, heaven * waterGlow.w, open);
    float deep = max(depth, 0.0);
    float cloudy = 1.0 - exp(-deep * 26.0);
    float3 body = float3(0.030, 0.024, 0.017) * (0.8 + 0.5 * grit);
    body = mix(body, float3(0.055, 0.044, 0.030), stirred.z * 0.7);
    float froth = smoothstep(0.35, 0.8, stirred.w + lumps * 0.4) * 0.4;
    body = mix(body, float3(0.30, 0.29, 0.26), froth);
    float skin = smoothstep(0.0, 0.007 + px * 0.25, depth);
    float damp = smoothstep(-0.034, 0.0, depth) * 0.45;
    float3 up = normalize(float3(-tilt.x * 0.3, 1.0, -tilt.y * 0.3));
    _surface.normal = normalize((scn_frame.viewTransform * float4(n, 0.0)).xyz);
    _surface.tangent = normalize((scn_frame.viewTransform * float4(up, 0.0)).xyz);
    _surface.bitangent = float3(alpha, F * skin, 0.0);
    float see = mix(0.42, 0.93, cloudy);
    _surface.diffuse = float4(body * (1.0 - F), 1.0);
    _surface.specular = float4(1.0);
    _surface.ambient = float4(0.0);
    _surface.emission = float4(body * around * saturate(1.0 - hill * 0.55) + mirror * F, 1.0);
    _surface.multiply = float4(1.0);
    _surface.transparent = float4(1.0);
    float held = skin * smoothstep(0.012, 0.05, waterState.z) * waterFade;
    _surface.reflective = float4(held * max(see, F), damp * smoothstep(0.012, 0.05, waterState.z) * waterFade, 0.0, 0.0);
    """

    var light = """
    float3 moonHere = _light.intensity.rgb * (_light._att * M_1_PI_F);
    float3 wl = _light.direction;
    float lit = saturate(dot(_surface.tangent, wl));
    _lightingContribution.diffuse += moonHere * lit;
    float3 wh = normalize(wl + _surface.view);
    float a2 = _surface.bitangent.x * _surface.bitangent.x;
    float nh = saturate(dot(_surface.normal, wh)), nl = saturate(dot(_surface.normal, wl)), lh = saturate(dot(wl, wh));
    float d = nh * nh * (a2 - 1.0) + 1.0;
    float fs = 0.02 + 0.98 * pow(1.0 - lh, 5.0);
    float shine = a2 / (d * d) * fs * nl / (4.0 * max(0.1, lh * lh)) * step(0.0005, _surface.bitangent.y);
    _lightingContribution.specular += moonHere * min(shine, 6.0);
    """

    var output = """
    #pragma transparent
    #pragma body
    float wet = _surface.reflective.x, dark = _surface.reflective.y;
    float3 shown = _output.color.rgb;
    _output.color = float4(shown * wet, wet + (1.0 - wet) * dark);
    """

    var stoneVertex = """
    #pragma varyings
    float3 stoneWorld;
    float3 stoneFace;
    float2 stoneMark;
    #pragma body
    out.stoneWorld = _geometry.position.xyz;
    out.stoneFace = _geometry.normal;
    out.stoneMark = _geometry.texcoords[0];
    """

    var vapourVertex = """
    #pragma varyings
    float2 mistAt;
    float3 mistTone;
    float2 mistSeed;
    #pragma body
    float2 corner = _geometry.texcoords[0];
    float seed = _geometry.texcoords[1].x, power = _geometry.texcoords[1].y;
    float3 home = _geometry.position.xyz;
    float life = 2.2 + 1.8 * seed;
    float age = fract(waterState.w / life + seed * 7.31);
    float2 wind = airWind(float4(waterAir), float2(0.0), home.xz, 0.7) * 0.5;
    float2 way = _geometry.texcoords[2];
    float3 heart = home + float3(way.x, 0.0, way.y) * age * 0.9 + float3(wind.x, 0.55 + 0.4 * power, wind.y) * age * life * (0.25 + 0.4 * age);
    float size = (0.22 + 1.1 * age) * (0.55 + 0.7 * power);
    float3 eye = scn_frame.inverseViewTransform[3].xyz;
    float range = distance(eye, heart);
    float3 across = scn_frame.inverseViewTransform[0].xyz, above = scn_frame.inverseViewTransform[1].xyz;
    _geometry.position.xyz = heart + (across * corner.x + above * corner.y * 0.8) * size;
    float show = smoothstep(0.0, 0.15, age) * (1.0 - age) * (1.0 - age) * smoothstep(0.8, 3.0, range) * power * waterFade;
    out.mistAt = corner;
    out.mistSeed = float2(seed * 9.0 + age * 0.25, seed * 5.0 - age * 0.3);
    out.mistTone = float3(show * 0.34);
    """

    var vapourFragment = """
    #pragma transparent
    #pragma body
    float2 q = in.mistAt;
    float round = saturate(1.0 - dot(q, q));
    float puff = rippleMap.sample(rippleSampler, q * 0.09 + in.mistSeed).w * 0.6 + rippleMap.sample(rippleSampler, q * 0.21 + in.mistSeed.yx).w * 0.4;
    float veil = round * round * smoothstep(0.15, 0.85, puff + round * 0.25) * in.mistTone.x;
    float3 tone = waterGlow.rgb * 0.9 + waterMoon.rgb * 0.10;
    _output.color = float4(tone * veil, veil);
    """

    var sprayVertex = """
    #pragma varyings
    float2 dropAt;
    float dropShow;
    #pragma body
    float2 corner = _geometry.texcoords[0];
    float start = _geometry.texcoords[1].x, size = _geometry.texcoords[1].y;
    float age = waterState.w - start;
    float3 way = _geometry.normal;
    float3 p = _geometry.position.xyz + way * age - float3(0.0, 4.9 * age * age, 0.0);
    float3 speed = way - float3(0.0, 9.8 * age, 0.0);
    float alive = size > 0.0 && age >= 0.0 && age < 1.5 && p.y > _geometry.position.y - 0.03 ? 1.0 : 0.0;
    float3 eye = scn_frame.inverseViewTransform[3].xyz;
    float3 toEye = eye - p;
    float range = max(0.05, length(toEye));
    float pixel = 2.0 / scn_frame.projectionTransform[1][1] * scn_frame.inverseResolution.y * range;
    float wide = max(size, pixel * 0.7);
    float3 along = normalize(speed), across = normalize(cross(along, toEye));
    float reach = max(wide, length(speed) / 48.0 * 0.5);
    _geometry.position.xyz = p + (across * corner.x * wide + along * corner.y * reach) * alive;
    out.dropAt = corner;
    out.dropShow = alive * saturate(size / wide) * waterFade;
    """

    var sprayFragment = """
    #pragma transparent
    #pragma body
    float cover = saturate(1.0 - dot(in.dropAt, in.dropAt)) * in.dropShow * 0.75;
    float3 tone = waterGlow.rgb * 1.1 + waterMoon.rgb * 0.18;
    _output.color = float4(tone * cover, cover * 0.8);
    """

    private func fill(_ text: String, sky: Bool, bed: String) -> String {
        var out = text.replacingOccurrences(of: "WATERBED", with: bed)
        while let from = out.range(of: "WATERSKY(") {
            var depth = 1, at = from.upperBound, cut: String.Index?
            while depth > 0 {
                let c = out[at]
                if c == "(" { depth += 1 } else if c == ")" { depth -= 1 } else if c == ",", depth == 1 { cut = at }
                at = out.index(after: at)
            }
            let ray = out[from.upperBound..<cut!], level = out[out.index(after: cut!)..<out.index(before: at)]
            out.replaceSubrange(from.lowerBound..<at, with: sky ? "skyMap.sample(waterSky, \(ray), level(\(level))).rgb" : "waterGlow.rgb")
        }
        return out
    }

    private func base(_ m: SCNMaterial) {
        m.lightingModel = .blinn
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        for (name, value) in [("waterState", SCNVector4(0, 0, 0, 0)), ("waterAir", SCNVector4(3, 1, 0, 0)), ("waterGlow", SCNVector4(0.06, 0.08, 0.1, 1)), ("waterMoon", SCNVector4(1, 1, 1, 0))] {
            m.setValue(NSValue(scnVector4: value), forKey: name)
        }
        m.setValue(NSNumber(value: Float(0)), forKey: "waterFade")
    }

    func stream(_ gravel: Bool, sky: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        base(m)
        let bed = gravel ? """
        float2 bedUV = float2(floorAt.x, -floorAt.y) / 1.35;
        ScanTexel stones = scanRead(\(Scans.maps(.gravel)), bedUV, dfdx(float2(wp.x, -wp.z)) / 1.35, dfdy(float2(wp.x, -wp.z)) / 1.35);
        bedTone = stones.color * float3(0.62, 0.58, 0.46) * (0.65 + 0.8 * rippleMap.sample(waterWrap, floorAt * 0.19).w) * mix(0.55, 1.0, stones.occlusion);
        bedLean = float3(stones.normal.x, 0.0, -stones.normal.y);
        """ : """
        bedTone = float3(0.085, 0.080, 0.062) * (0.5 + rippleMap.sample(waterWrap, floorAt * 1.7).w);
        bedLean = float3(0.0);
        """
        m.shaderModifiers = [
            .geometry: Self.arguments + streamVertex,
            .surface: Self.arguments + """

            texture2d<float> flowMap;
            texture2d<float> shapeMap;
            texture2d<float> horizonMap;
            texture2d<float> stirMap;
            \(sky ? "texturecube<float> skyMap;" : "")
            float4 waterSpan;
            \(gravel ? Scans.arguments([.gravel]) : "")
            #pragma varyings
            float3 waterWorld;
            float2 waterUV;
            float2 waterWay;
            #pragma declaration
            \(gravel ? Scans.shader : "")
            \(Self.tools)
            #pragma body

            """ + fill(streamSurface, sky: sky, bed: bed),
            .lightingModel: light, .fragment: output,
        ]
        return m
    }

    func puddle(_ gravel: Bool, sky: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        base(m)
        m.shaderModifiers = [
            .geometry: Self.arguments + puddleVertex,
            .surface: Self.arguments + """

            texture2d<float> poolMap;
            texture3d<float> horizonMap;
            texture2d<float> stirMap;
            \(sky ? "texturecube<float> skyMap;" : "")
            float4 waterSpan;
            #pragma varyings
            float3 waterWorld;
            #pragma declaration
            \(Self.tools)
            #pragma body

            """ + fill(puddleSurface, sky: sky, bed: ""),
            .lightingModel: light, .fragment: output,
        ]
        return m
    }

    func stone(_ cliff: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        for name in ["waterState", "waterAir", "waterGlow", "waterMoon"] { m.setValue(NSValue(scnVector4: SCNVector4(0, 0, 0, 0)), forKey: name) }
        m.shaderModifiers = [
            .geometry: stoneVertex,
            .surface: """
            #pragma arguments
            float4 waterState;
            \(cliff ? Scans.arguments([.cliff]) : "")
            #pragma varyings
            float3 stoneWorld;
            float3 stoneFace;
            float2 stoneMark;
            #pragma declaration
            \(cliff ? Scans.shader : "")
            #pragma body
            float3 at = in.stoneWorld, face = normalize(in.stoneFace);
            \(cliff ? """
            float3 turned = (at + in.stoneMark.y * 3.7) / 1.7;
            ScanTexel s = scanTriplanar(\(Scans.maps(.cliff)), turned, dfdx(at) / 1.7, dfdy(at) / 1.7, face, 1.0);
            """ : "struct { float3 color; float3 normal; float rough; float occlusion; float height; } s; s.color = float3(0.16, 0.155, 0.147); s.normal = face; s.rough = 0.8; s.occlusion = 1.0; s.height = 0.5;")
            float above = at.y - in.stoneMark.x - waterState.x + (s.height - 0.5) * 0.06;
            float soak = 1.0 - smoothstep(0.015, 0.13, above);
            float moss = smoothstep(0.55, 0.9, face.y) * smoothstep(0.08, 0.2, above) * smoothstep(0.35, 0.7, fract(in.stoneMark.y * 0.37) + (0.5 - s.height) * 0.6);
            float3 tone = s.color * mix(float3(0.92), float3(0.80, 0.82, 0.72), smoothstep(0.0, 0.25, 0.25 - above)) * (0.75 + 0.5 * fract(in.stoneMark.y * 1.7));
            tone = mix(tone, float3(0.045, 0.052, 0.022) * (0.6 + 0.8 * s.height), moss * 0.7);
            float rain = waterState.y > 0.0 ? smoothstep(0.0, 0.25, waterState.y) : 0.0;
            soak = max(soak, rain * 0.75);
            _surface.diffuse = float4(tone * mix(1.0, 0.42, soak), 1.0);
            _surface.metalness = 0.0;
            _surface.roughness = mix(max(s.rough, 0.6), 0.24 + 0.2 * s.rough, soak);
            _surface.ambientOcclusion = s.occlusion * mix(0.45, 1.0, smoothstep(-0.05, 0.22, above));
            _surface.normal = normalize((scn_frame.viewTransform * float4(s.normal, 0.0)).xyz);
            """,
        ]
        return m
    }

    private func veil(_ vertex: String, _ fragment: String) -> SCNMaterial {
        let m = SCNMaterial()
        base(m)
        m.lightingModel = .constant
        m.shaderModifiers = [
            .geometry: Self.arguments + "\n#pragma declaration\n" + Air.metal + "\n" + vertex,
            .fragment: Self.arguments + "\n#pragma declaration\nconstexpr sampler rippleSampler(filter::linear, mip_filter::linear, address::repeat);\n" + fragment,
        ]
        return m
    }

    func vapour() -> SCNMaterial { veil(vapourVertex, vapourFragment) }

    func spray() -> SCNMaterial { veil(sprayVertex, sprayFragment) }
}
