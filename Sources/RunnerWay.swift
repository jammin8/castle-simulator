import Foundation

struct RunnerWay {
    typealias Spot = Site.Spot

    struct Threat: Codable, Equatable, Sendable {
        var at: Spot
        var eye: Double
        var bows: Bool
    }

    struct Rules: Sendable {
        var sight = 45.0
        var reach = 14.0
        var bow = 34.0
        var fear = 6.0
        var brush = 0.6
        var open = 0.35
        var strange = 1.5
        var apart = 18.0
        var most = 6000
    }

    var rules = Rules()

    func danger(_ p: Spot, _ height: Double, _ hide: Double, _ threats: [Threat], _ chart: Chart) -> Double {
        var sum = 0.0
        for t in threats {
            let d = hypot(t.at.x - p.x, t.at.z - p.z)
            guard d < rules.sight else { continue }
            if d < rules.reach { sum += 30; continue }
            let hidden = dead(p, height + 1.2, t, d, chart)
            sum += rules.fear * (1 - d / rules.sight) * (1 - rules.brush * hide) * (hidden ? 0.1 : 1) * (t.bows && d < rules.bow ? 2 : 1)
        }
        return sum
    }

    private func dead(_ p: Spot, _ high: Double, _ t: Threat, _ d: Double, _ chart: Chart) -> Bool {
        let n = Int(d / 6)
        guard n > 1 else { return false }
        for k in 1..<n {
            let s = Double(k) / Double(n), q = Spot(p.x + (t.at.x - p.x) * s, p.z + (t.at.z - p.z) * s)
            if let h = chart.height(q), h > high + (t.eye - high) * s { return true }
        }
        return false
    }

    func find(_ chart: Chart, from: Spot, to: Spot, threats: [Threat], shun: [Spot] = []) -> [Spot]? {
        let search = RunnerSearch(self, chart, from: from, to: to, threats: threats, shun: shun)
        search.run(.max)
        return search.path
    }
}

final class RunnerSearch {
    typealias Spot = Site.Spot
    typealias Ground = Siege.Ground

    private let way: RunnerWay
    private let chart: Chart
    private let from: Spot
    private let to: Spot
    private let threats: [RunnerWay.Threat]
    private let shun: [Spot]
    private let start: Int
    private let end: Int
    private let goal: Spot
    private var cost: [Double]
    private var came: [Int32]
    private var extra: [Double]
    private var heap: [(Double, Int)] = []
    private(set) var used = 0
    private(set) var over = false
    private(set) var path: [Spot]?

    init(_ way: RunnerWay, _ chart: Chart, from: Spot, to: Spot, threats: [RunnerWay.Threat], shun: [Spot] = []) {
        (self.way, self.chart, self.from, self.to, self.threats, self.shun) = (way, chart, from, to, threats, shun)
        start = Ground.nearest(Ground.cell(from.x, from.z)) { RunnerSearch.open($0, chart) } ?? -1
        end = Ground.nearest(Ground.cell(to.x, to.z)) { RunnerSearch.open($0, chart) } ?? -1
        goal = end < 0 ? to : Ground.spot(end)
        let count = Ground.columns * Ground.rows
        cost = [Double](repeating: .infinity, count: count)
        came = [Int32](repeating: -1, count: count)
        extra = [Double](repeating: -1, count: count)
        guard start >= 0, end >= 0 else { over = true; return }
        cost[start] = 0
        push((ahead(start), start))
    }

    private static func open(_ i: Int, _ chart: Chart) -> Bool {
        let p = Ground.spot(i)
        switch chart.look(p) {
        case .never: return false
        case .near: return chart.footing(p) == true
        case .far: return true
        }
    }

    private func ahead(_ i: Int) -> Double { let p = Ground.spot(i); return hypot(p.x - goal.x, p.z - goal.z) }

    private func weight(_ i: Int) -> Double {
        if extra[i] >= 0 { return extra[i] }
        let p = Ground.spot(i), close = chart.look(p) == .near, hide = close ? Ground.map.hide[i] : 0, rules = way.rules
        var sum = way.danger(p, chart.height(p) ?? 0, hide, threats, chart) + rules.open * (1 - hide) + (close ? 0 : rules.strange)
        if hypot(p.x - from.x, p.z - from.z) > rules.apart, hypot(p.x - goal.x, p.z - goal.z) > rules.apart, shun.contains(where: { hypot($0.x - p.x, $0.z - p.z) < rules.apart }) { sum += 3 }
        extra[i] = sum
        return sum
    }

    func run(_ most: Int) {
        guard !over else { return }
        let w = Ground.columns
        var left = most
        while left > 0 {
            guard !heap.isEmpty, used < way.rules.most else { over = true; return }
            let (f, i) = pop()
            if f > cost[i] + ahead(i) + 1e-6 { continue }
            used += 1
            left -= 1
            if i == end {
                var line = [to], k = i
                while k != start { k = Int(came[k]); line.append(Ground.spot(k)) }
                path = Array(line.reversed().dropFirst())
                over = true
                return
            }
            let c = i % w, r = i / w, here = chart.height(Ground.spot(i)) ?? 0
            for (dc, dr) in Ground.steps {
                let nc = c + dc, nr = r + dr
                guard nc >= 0, nc < w, nr >= 0, nr < Ground.rows else { continue }
                let j = nr * w + nc
                guard cost[j] > cost[i], RunnerSearch.open(j, chart) else { continue }
                if dc != 0, dr != 0, !RunnerSearch.open(r * w + nc, chart) || !RunnerSearch.open(nr * w + c, chart) { continue }
                let run = Ground.step * (dc != 0 && dr != 0 ? 1.41421356 : 1), rise = ((chart.height(Ground.spot(j)) ?? here) - here) / run
                let g = cost[i] + run * (1 + min(0.7, max(0, rise)) * 1.4 + min(0.7, max(0, -rise)) * 0.5 + weight(j))
                if g < cost[j] - 1e-9 { cost[j] = g; came[j] = Int32(i); push((g + ahead(j), j)) }
            }
        }
    }

    private func less(_ a: (Double, Int), _ b: (Double, Int)) -> Bool { a.0 < b.0 || a.0 == b.0 && a.1 < b.1 }

    private func push(_ x: (Double, Int)) {
        heap.append(x)
        var k = heap.count - 1
        while k > 0, less(heap[k], heap[(k - 1) / 2]) { heap.swapAt(k, (k - 1) / 2); k = (k - 1) / 2 }
    }

    private func pop() -> (Double, Int) {
        let top = heap[0], last = heap.removeLast()
        guard !heap.isEmpty else { return top }
        heap[0] = last
        var k = 0
        while true {
            var m = k
            for c in [2 * k + 1, 2 * k + 2] where c < heap.count && less(heap[c], heap[m]) { m = c }
            if m == k { break }
            heap.swapAt(k, m)
            k = m
        }
        return top
    }
}
