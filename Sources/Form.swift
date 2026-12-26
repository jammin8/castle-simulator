import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum FormKind: UInt8, CaseIterable, Sendable {
    case cliff, slab, broken, boulders, coarseScree, fineScree, gravel, soil, turf, brush, forest, mud, bog, road, bedShallow, bedDeep, snow, cut, wallFace, lowerCourse, wallTop, paving, step, roof, timber, opening, block, dressed, rubble, lead, thatch

    static let names = ["cliff", "slab", "broken", "boulders", "coarse_scree", "fine_scree", "gravel", "soil", "turf", "brush", "forest", "mud", "bog", "road", "bed_shallow", "bed_deep", "snow", "cut", "wall_face", "lower_course", "wall_top", "paving", "step", "roof", "timber", "opening", "block", "dressed", "rubble", "lead", "thatch"]
}

struct FormMark: OptionSet, Sendable {
    var rawValue: UInt8
    static let walk = FormMark(rawValue: 1)
    static let climb = FormMark(rawValue: 2)
    static let wade = FormMark(rawValue: 4)
    static let block = FormMark(rawValue: 8)
}

struct FormSurface: Sendable {
    var height: Float
    var normal: SIMD3<Float>
    var kind: FormKind
    var piece: Int
    var mark: FormMark = .walk
}

struct FormFault: Error, CustomStringConvertible {
    var description: String
    init(_ text: String) { description = text }
}

struct FormIndex: Codable {
    struct Level: Codable {
        var level: Int
        var vertexCount: Int
        var indexCount: Int
        var vertices: Int
        var attributes: Int
        var indices: Int
        var ranges: [[Int]]
        var glide: Int?
    }

    struct Shine: Codable {
        var fire: Int
        var most: Float
    }

    struct Tile: Codable {
        var min: [Float]
        var max: [Float]
        var origin: [Int]
        var levels: [Level?]
        var lit: Bool?
        var litWithout: [Int]?
        var sky: [Int]?
        var cone: [Float]?
        var fires: [Shine]?
        var kinds: [Int]?
    }

    struct Group: Codable {
        var step: Float
        var tiles: [Tile]
    }

    struct Query: Codable {
        var x0: Float
        var z0: Float
        var cell: Float
        var columns: Int
        var rows: Int
        var points: [Int]
        var triangles: [Int]
        var starts: Int
        var list: [Int]
    }

    struct Ground: Codable {
        var x0: Float
        var z0: Float
        var step: Float
        var columns: Int
        var rows: Int
        var heights: Int
        var kinds: Int
        var normals: Int
        var depth: Int?
        var relief: Int?
        var masks: Int?
    }

    struct Blocks: Codable {
        var points: Int
        var corners: Int
        var vertices: Int
        var attributes: Int
        var glide: Int
        var indices: Int
        var end: Int
    }

    var kinds: [String]
    var blocks: Blocks
    var pieces: [String]
    var errors: [Float]
    var groups: [Group]
    var ground: Ground
    var outer: Ground?
    var query: Query?
    var site: String?
}

final class FormWorld: @unchecked Sendable {
    static let stride = 8
    static let magic = Array("VFORM003".utf8)

    let index: FormIndex
    let tiles: [FormIndex.Tile]
    let steps: [Float]
    let bytes: Int
    let data: UnsafeRawPointer
    let room: Int
    private let base: UnsafeMutableRawPointer
    private let around: [[Int]]

    init(path: String, site: (mark: String, needed: Bool)? = nil) throws {
        let file = open(path, O_RDONLY)
        guard file >= 0 else { throw FormFault("cannot open \(path)") }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_size >= 16 else { throw FormFault("file is too short") }
        let size = Int(info.st_size)
        guard let map = mmap(nil, size, PROT_READ, MAP_PRIVATE, file, 0), map != MAP_FAILED else { throw FormFault("cannot map the file") }
        var kept = false
        defer { if !kept { munmap(map, size) } }
        for (i, b) in Self.magic.enumerated() where map.load(fromByteOffset: i, as: UInt8.self) != b { throw FormFault("wrong magic") }
        let length = Int(UInt32(littleEndian: map.load(fromByteOffset: 8, as: UInt32.self)))
        let start = (12 + length + 15) / 16 * 16
        guard start <= size else { throw FormFault("index runs past the end") }
        let index: FormIndex
        do { index = try JSONDecoder().decode(FormIndex.self, from: Data(bytes: map + 12, count: length)) } catch { throw FormFault("index: \(error)") }
        if let site {
            if let made = index.site {
                guard made == site.mark else { throw FormFault("made for another plan (\(made), the game has \(site.mark)); make the file again") }
            } else if site.needed { throw FormFault("does not say which plan it was made for; make the file again") }
        }
        let room = size - start
        func fits(_ offset: Int, _ count: Int, _ each: Int, _ align: Int, _ name: String) throws {
            guard offset >= 0, count >= 0, offset <= room, count <= (room - offset) / each else { throw FormFault("\(name) runs past the end") }
            guard offset % align == 0 else { throw FormFault("\(name) is not aligned to \(align)") }
        }
        guard index.kinds == FormKind.names else { throw FormFault("kinds differ from the code: \(zip(index.kinds, FormKind.names).first { $0 != $1 }.map { "\($0) is \($1) here" } ?? "\(index.kinds.count) against \(FormKind.names.count)")") }
        let depth = index.errors.count
        let tiles = index.groups.flatMap(\.tiles), steps = index.groups.flatMap { g in g.tiles.map { _ in g.step } }
        guard steps.allSatisfy({ $0 > 0 && $0.significandBitPattern == 0 }) else { throw FormFault("step must be a power of two") }
        guard depth > 0, index.errors[0] >= 0, zip(index.errors, index.errors.dropFirst()).allSatisfy({ $0 * 2 <= $1 * 1.0001 }), index.errors.dropFirst().allSatisfy({ $0 > 0 }) else { throw FormFault("errors must at least double") }
        let blocks = index.blocks
        guard tiles.count * depth <= 65536 else { throw FormFault("\(tiles.count) tiles of \(depth) levels do not fit in 16 bits") }
        guard start % 16384 == 0, [blocks.vertices, blocks.attributes, blocks.glide, blocks.indices, blocks.end].allSatisfy({ $0 % 16384 == 0 }) else { throw FormFault("the blocks do not start on pages of 16 KB") }
        try fits(blocks.vertices, blocks.points, Self.stride, 16384, "points block")
        try fits(blocks.attributes, blocks.points, Self.stride, 16384, "attributes block")
        try fits(blocks.glide, blocks.points, Self.stride, 16384, "glide block")
        try fits(blocks.indices, blocks.corners, 2, 16384, "corners block")
        var points = 0, corners = 0
        for (t, tile) in tiles.enumerated() {
            guard tile.min.count == 3, tile.max.count == 3, tile.origin.count == 3, tile.levels.count == depth else { throw FormFault("tile \(t) is malformed") }
            guard tile.levels.contains(where: { $0 != nil }) else { throw FormFault("tile \(t) has no level") }
            for (k, level) in tile.levels.enumerated() {
                guard let level else { continue }
                let name = "tile \(t) level \(k)"
                guard level.level == k, level.vertexCount <= 65535, level.indexCount % 3 == 0 else { throw FormFault("\(name) is malformed") }
                try fits(level.vertices, level.vertexCount, Self.stride, 4, name + " vertices")
                try fits(level.attributes, level.vertexCount, Self.stride, 4, name + " attributes")
                try fits(level.indices, level.indexCount, 2, 2, name + " indices")
                if let glide = level.glide { try fits(glide, level.vertexCount, Self.stride, 4, name + " glide") }
                guard level.glide != nil || k == depth - 1 || !tile.levels[(k + 1)...].contains(where: { $0 != nil }) else { throw FormFault("\(name) has no glide targets") }
                guard level.vertices == blocks.vertices + points * Self.stride, level.attributes == blocks.attributes + points * Self.stride, level.glide ?? blocks.glide + points * Self.stride == blocks.glide + points * Self.stride, level.indices == blocks.indices + corners * 2 else { throw FormFault("\(name) is out of order in the blocks") }
                points += level.vertexCount
                corners += level.indexCount
                var at = 0
                for range in level.ranges {
                    guard range.count == 3, range[1] == at, range[2] >= 0, range[2] % 3 == 0, index.pieces.indices.contains(range[0]) else { throw FormFault("\(name) has a bad range") }
                    at += range[2]
                }
                guard at == level.indexCount else { throw FormFault("\(name) ranges do not cover its indices") }
            }
        }
        guard points == blocks.points, corners == blocks.corners else { throw FormFault("the blocks hold \(blocks.points) points and \(blocks.corners) corners, the tiles \(points) and \(corners)") }
        for (ground, name) in [(index.ground, "ground"), (index.outer ?? index.ground, "outer")] {
            guard ground.columns > 1, ground.rows > 1, ground.step > 0 else { throw FormFault("\(name) grid is malformed") }
            let cells = ground.columns * ground.rows
            try fits(ground.heights, cells, 4, 4, name + " heights")
            try fits(ground.kinds, cells, 1, 1, name + " kinds")
            try fits(ground.normals, cells, 3, 1, name + " normals")
            if let depth = ground.depth { try fits(depth, cells, 1, 1, name + " depth") }
            if let relief = ground.relief { try fits(relief, cells, 4, 4, name + " relief") }
            if let masks = ground.masks { try fits(masks, cells, 4, 4, name + " masks") }
        }
        if let q = index.query {
            guard q.cell > 0, q.columns > 0, q.rows > 0, q.points.count == 2, q.triangles.count == 2, q.list.count == 2 else { throw FormFault("query is malformed") }
            try fits(q.points[1], q.points[0], 12, 4, "query points")
            try fits(q.triangles[1], q.triangles[0], 16, 4, "query triangles")
            try fits(q.starts, q.columns * q.rows + 1, 4, 4, "query starts")
            try fits(q.list[1], q.list[0], 4, 4, "query list")
            let starts = UnsafeRawPointer(map) + start + q.starts, list = UnsafeRawPointer(map) + start + q.list[1], faces = UnsafeRawPointer(map) + start + q.triangles[1]
            var last: UInt32 = 0
            for i in 0...(q.columns * q.rows) { let v = (starts + i * 4).load(as: UInt32.self); guard v >= last, v <= q.list[0] else { throw FormFault("query starts must rise") }; last = v }
            for i in 0..<q.list[0] where (list + i * 4).load(as: UInt32.self) >= q.triangles[0] { throw FormFault("query list names a missing triangle") }
            for i in 0..<q.triangles[0] { for a in 0..<3 where (faces + i * 16 + a * 4).load(as: UInt32.self) >= q.points[0] { throw FormFault("query triangle names a missing point") } }
        }

        let slack: Float = 0.001
        let around = tiles.indices.map { t in
            tiles.indices.filter { o in o != t && (0..<3).allSatisfy { tiles[o].min[$0] <= tiles[t].max[$0] + slack && tiles[o].max[$0] >= tiles[t].min[$0] - slack } }
        }
        self.index = index
        self.tiles = tiles
        self.steps = steps
        self.around = around
        self.room = room
        base = map
        bytes = size
        data = UnsafeRawPointer(map) + start
        kept = true
    }

    deinit { munmap(base, bytes) }

    var depth: Int { index.errors.count }

    func position(_ tile: Int, _ place: UnsafeRawPointer) -> SIMD3<Float> {
        let q = place.loadUnaligned(as: SIMD4<Int16>.self), o = tiles[tile].origin
        return SIMD3(Float(Int(q.x) + o[0]), Float(Int(q.y) + o[1]), Float(Int(q.z) + o[2])) * steps[tile]
    }

    func neighbours(_ tile: Int) -> [Int] { around[tile] }

    func nearest(_ tile: Int, _ level: Int) -> Int {
        let levels = tiles[tile].levels
        for k in Swift.stride(from: min(level, depth - 1), through: 0, by: -1) where levels[k] != nil { return k }
        return levels.firstIndex { $0 != nil }!
    }

    static func glide(_ from: SIMD3<Float>, _ to: SIMD3<Float>, eye: SIMD3<Float>, start: Float, end: Float) -> SIMD3<Float> {
        let d = from - eye, t = max(0, min(1, ((d * d).sum().squareRoot() - start) / (end - start)))
        return t >= 1 ? to : from + (to - from) * t
    }

    func band(_ tile: Int, _ level: Int, _ scale: Float) -> (start: Float, end: Float)? {
        guard tiles[tile].levels[level]?.glide != nil else { return nil }
        let end = index.errors[level + 1] * scale
        return (end * FormChoice.start, end)
    }

    func points(_ tile: Int, _ level: Int, eye: SIMD3<Float>, scale: Float) -> [SIMD3<Float>] {
        guard let part = tiles[tile].levels[level] else { return [] }
        let band = band(tile, level, scale)
        return (0..<part.vertexCount).map { i in
            let p = position(tile, data + part.vertices + i * Self.stride)
            guard let band, let glide = part.glide else { return p }
            return Self.glide(p, position(tile, data + glide + i * Self.stride), eye: eye, start: band.start, end: band.end)
        }
    }

    var smallestScale: Float {
        var out: Float = 1
        for tile in tiles {
            let d = (0..<3).map { tile.max[$0] - tile.min[$0] }, size = (d[0] * d[0] + d[1] * d[1] + d[2] * d[2]).squareRoot()
            for (k, level) in tile.levels.enumerated() where level?.glide != nil && k + 2 < depth { out = max(out, size / (FormChoice.start * index.errors[k + 2] / index.errors[k + 1] - FormChoice.out) / index.errors[k + 1]) }
        }
        return out
    }

    func indexCount(_ tile: Int, _ level: Int, hidden: Set<Int>) -> Int {
        guard let part = tiles[tile].levels[level] else { return 0 }
        return hidden.isEmpty ? part.indexCount : part.ranges.reduce(0) { $0 + (hidden.contains($1[0]) ? 0 : $1[2]) }
    }

    func indices(_ tile: Int, _ level: Int, hidden: Set<Int>, into out: UnsafeMutableRawPointer) {
        guard let part = tiles[tile].levels[level] else { return }
        if hidden.isEmpty {
            out.copyMemory(from: data + part.indices, byteCount: part.indexCount * 2)
            return
        }
        var at = 0
        for range in part.ranges where !hidden.contains(range[0]) {
            (out + at * 2).copyMemory(from: data + part.indices + range[1] * 2, byteCount: range[2] * 2)
            at += range[2]
        }
    }

    private func grid(_ x: Float, _ z: Float) -> FormIndex.Ground {
        let g = index.ground
        guard let outer = index.outer, x < g.x0 || z < g.z0 || x > g.x0 + Float(g.columns - 1) * g.step || z > g.z0 + Float(g.rows - 1) * g.step else { return g }
        return outer
    }

    func height(_ x: Float, _ z: Float) -> Float {
        let g = grid(x, z)
        let (i, u) = Self.cell((x - g.x0) / g.step, g.columns), (j, v) = Self.cell((z - g.z0) / g.step, g.rows)
        let row = data + g.heights + (j * g.columns + i) * 4, next = row + g.columns * 4
        let a = row.load(as: Float.self), b = row.load(fromByteOffset: 4, as: Float.self)
        let c = next.load(as: Float.self), d = next.load(fromByteOffset: 4, as: Float.self)
        return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v
    }

    func normal(_ x: Float, _ z: Float) -> SIMD3<Float> {
        let g = grid(x, z)
        let (i, u) = Self.cell((x - g.x0) / g.step, g.columns), (j, v) = Self.cell((z - g.z0) / g.step, g.rows)
        func at(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let p = data + g.normals + (j * g.columns + i) * 3
            return SIMD3(Float(p.load(as: Int8.self)), Float(p.load(fromByteOffset: 1, as: Int8.self)), Float(p.load(fromByteOffset: 2, as: Int8.self)))
        }
        let upper = at(i, j) * (1 - u) + at(i + 1, j) * u, lower = at(i, j + 1) * (1 - u) + at(i + 1, j + 1) * u
        let sum = upper * (1 - v) + lower * v, size = (sum * sum).sum().squareRoot()
        return size > 0 ? sum / size : SIMD3(0, 1, 0)
    }

    func depthToRock(_ x: Float, _ z: Float) -> Float? {
        let g = index.ground
        guard let depth = g.depth, x.isFinite, z.isFinite, x >= g.x0, z >= g.z0, x <= g.x0 + Float(g.columns - 1) * g.step, z <= g.z0 + Float(g.rows - 1) * g.step else { return nil }
        let (i, u) = Self.cell((x - g.x0) / g.step, g.columns), (j, v) = Self.cell((z - g.z0) / g.step, g.rows)
        let row = data + depth + j * g.columns + i
        let near = [0, 1, g.columns, g.columns + 1].map { Float(row.load(fromByteOffset: $0, as: UInt8.self)) * 0.05 }
        return (near[0] * (1 - u) + near[1] * u) * (1 - v) + (near[2] * (1 - u) + near[3] * u) * v
    }

    func kind(_ x: Float, _ z: Float) -> FormKind {
        let g = grid(x, z)
        let i = Self.cell((x - g.x0) / g.step + 0.5, g.columns + 1).0, j = Self.cell((z - g.z0) / g.step + 0.5, g.rows + 1).0
        return FormKind(rawValue: (data + g.kinds + j * g.columns + i).load(as: UInt8.self)) ?? .soil
    }

    func surfaces(_ x: Float, _ z: Float, without broken: Set<Int> = []) -> [FormSurface] {
        var out = [FormSurface(height: height(x, z), normal: normal(x, z), kind: kind(x, z), piece: 0)]
        guard let q = index.query else { return out }
        let u = (x - q.x0) / q.cell, v = (z - q.z0) / q.cell
        guard u >= 0, v >= 0, u < Float(q.columns), v < Float(q.rows) else { return out }
        let cell = data + q.starts + (Int(v) * q.columns + Int(u)) * 4
        func point(_ i: UInt32) -> SIMD3<Float> {
            let p = data + q.points[1] + Int(i) * 12
            return SIMD3(p.load(as: Float.self), p.load(fromByteOffset: 4, as: Float.self), p.load(fromByteOffset: 8, as: Float.self))
        }
        for i in cell.load(as: UInt32.self)..<cell.load(fromByteOffset: 4, as: UInt32.self) {
            let t = data + q.triangles[1] + Int((data + q.list[1] + Int(i) * 4).load(as: UInt32.self)) * 16
            let piece = Int(t.load(fromByteOffset: 14, as: UInt16.self))
            if broken.contains(piece) { continue }
            let a = point(t.load(as: UInt32.self)), e = point(t.load(fromByteOffset: 4, as: UInt32.self)) - a, f = point(t.load(fromByteOffset: 8, as: UInt32.self)) - a
            let n = SIMD3(e.y * f.z - e.z * f.y, e.z * f.x - e.x * f.z, e.x * f.y - e.y * f.x)
            guard n.y > 0 else { continue }
            let px = x - a.x, pz = z - a.z
            let b = (f.x * pz - f.z * px) / n.y, c = (e.z * px - e.x * pz) / n.y
            guard b >= -1e-5, c >= -1e-5, b + c <= 1 + 1e-5 else { continue }
            out.append(FormSurface(height: a.y + e.y * b + f.y * c, normal: n / (n * n).sum().squareRoot(), kind: FormKind(rawValue: t.load(fromByteOffset: 12, as: UInt8.self)) ?? .soil, piece: piece, mark: FormMark(rawValue: t.load(fromByteOffset: 13, as: UInt8.self))))
        }
        return out
    }

    func surface(_ x: Float, _ z: Float, near y: Float? = nil, reach: Float = 0.6, without broken: Set<Int> = []) -> FormSurface {
        guard let y else { return FormSurface(height: height(x, z), normal: normal(x, z), kind: kind(x, z), piece: 0) }
        let all = surfaces(x, z, without: broken)
        return all.filter { $0.height <= y + reach }.max { $0.height < $1.height } ?? all.min { $0.height < $1.height }!
    }

    private static func cell(_ v: Float, _ count: Int) -> (Int, Float) {
        guard v.isFinite else { return (0, 0) }
        let held = max(0, min(Float(count - 1), v)), i = min(count - 2, Int(held))
        return (i, held - Float(i))
    }

    func inspect() -> [String] {
        var faults = [String]()
        for (t, tile) in tiles.enumerated() {
            for (k, level) in tile.levels.enumerated() {
                guard let level else { continue }
                var worst: UInt16 = 0, bad = 0, lost = 0, strays = 0
                for i in 0..<level.indexCount { worst = max(worst, (data + level.indices + i * 2).load(as: UInt16.self)) }
                if level.indexCount > 0, worst >= level.vertexCount { faults.append("tile \(t) level \(k): index \(worst) of \(level.vertexCount) vertices") }
                for i in 0..<level.vertexCount {
                    let p = data + level.vertices + i * Self.stride
                    let v = position(t, p)
                    for a in 0..<3 where v[a] < tile.min[a] - 0.002 || v[a] > tile.max[a] + 0.002 { bad += 1; break }
                    if Int(p.load(fromByteOffset: 6, as: UInt16.self)) != t * depth + k { strays += 1 }
                    if Int((data + level.attributes + i * Self.stride).load(fromByteOffset: 6, as: UInt8.self)) >= FormKind.allCases.count { strays += 1 }
                    if Int((data + level.attributes + i * Self.stride).load(fromByteOffset: 4, as: UInt16.self)) >= index.pieces.count { strays += 1 }
                }
                if bad > 0 { faults.append("tile \(t) level \(k): \(bad) vertices outside its box") }
                if strays > 0 { faults.append("tile \(t) level \(k): \(strays) unknown kinds, pieces or tile numbers") }
                if let glide = level.glide, let next = tile.levels[k + 1] {
                    var known = Set<SIMD4<Int16>>()
                    for o in [t] + around[t] {
                        guard let part = tiles[o].levels[k + 1] else { continue }
                        for i in 0..<part.vertexCount {
                            var q = (data + part.vertices + i * Self.stride).loadUnaligned(as: SIMD4<Int16>.self)
                            q.w = 0
                            if o != t {
                                let v = position(o, data + part.vertices + i * Self.stride) / steps[t] - SIMD3(Float(tile.origin[0]), Float(tile.origin[1]), Float(tile.origin[2]))
                                guard abs(v.x) <= 32767, abs(v.y) <= 32767, abs(v.z) <= 32767 else { continue }
                                q = SIMD4(Int16(v.x), Int16(v.y), Int16(v.z), 0)
                            }
                            known.insert(q)
                        }
                    }
                    for i in 0..<level.vertexCount {
                        var q = (data + glide + i * Self.stride).loadUnaligned(as: SIMD4<Int16>.self)
                        q.w = 0
                        if !known.contains(q) { lost += 1 }
                    }
                    if lost > 0 { faults.append("tile \(t) level \(k): \(lost) of \(level.vertexCount) points glide to a place that is no point of level \(next.level)") }
                }
            }
        }
        return faults
    }

    func cracks(_ levels: [Int], eye: SIMD3<Float>, scale: Float, limit: Int = 4, glides: Bool = true) -> (open: Int, where: [SIMD3<Float>]) {
        struct Spot: Hashable { var x: UInt32, y: UInt32, z: UInt32 }
        struct Edge: Hashable { var a: Int32, b: Int32 }
        var names = [Spot: Int32](), places = [SIMD3<Float>](), edges = [Edge: Int32]()
        for t in tiles.indices {
            guard let part = tiles[t].levels[levels[t]] else { continue }
            let moved = points(t, levels[t], eye: eye, scale: glides ? scale : .greatestFiniteMagnitude)
            var ids = [Int32](repeating: 0, count: part.vertexCount)
            for i in 0..<part.vertexCount {
                let v = moved[i] + 0
                let spot = Spot(x: v.x.bitPattern, y: v.y.bitPattern, z: v.z.bitPattern)
                if let known = names[spot] { ids[i] = known } else { ids[i] = Int32(places.count); names[spot] = ids[i]; places.append(v) }
            }
            for f in Swift.stride(from: 0, to: part.indexCount, by: 3) {
                let c = (0..<3).map { ids[Int((data + part.indices + (f + $0) * 2).load(as: UInt16.self))] }
                if c[0] == c[1] || c[1] == c[2] || c[0] == c[2] { continue }
                for e in 0..<3 {
                    let a = c[e], b = c[(e + 1) % 3]
                    edges[Edge(a: min(a, b), b: max(a, b)), default: 0] += a < b ? 1 : -1
                }
            }
        }
        let low = (0...2).map { a in tiles.map { $0.min[a] }.min() ?? 0 }, high = (0...2).map { a in tiles.map { $0.max[a] }.max() ?? 0 }
        var open = 0, found = [SIMD3<Float>]()
        for (edge, sum) in edges where sum != 0 {
            let p = places[Int(edge.a)], q = places[Int(edge.b)]
            func rim(_ a: Int) -> Bool { abs(p[a] - low[a]) < 0.001 && abs(q[a] - low[a]) < 0.001 || abs(p[a] - high[a]) < 0.001 && abs(q[a] - high[a]) < 0.001 }
            if rim(0) || rim(2) { continue }
            open += 1
            if found.count < limit { found.append((p + q) / 2) }
        }
        return (open, found)
    }
}

struct FormView {
    var eye: SIMD3<Float>
    var planes: [SIMD4<Float>]
    var pixels: Float
    var near: Float
    var bias: Float = 1

    init(eye: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>, tanX: Float, tanY: Float, height: Float, near: Float, far: Float, bias: Float = 1, scale: Float? = nil) {
        func plane(_ n: SIMD3<Float>, _ p: SIMD3<Float>) -> SIMD4<Float> {
            let u = n / (n * n).sum().squareRoot()
            return SIMD4(u, -(u * p).sum())
        }
        self.eye = eye
        self.near = near
        self.bias = scale == nil ? bias : 1
        pixels = scale ?? height / (2 * tanY)
        planes = [
            plane(forward * tanX + right, eye), plane(forward * tanX - right, eye), plane(forward * tanY + up, eye), plane(forward * tanY - up, eye),
            plane(forward, eye + forward * near), plane(-forward, eye + forward * far),
        ]
    }

    func sees(_ low: SIMD3<Float>, _ high: SIMD3<Float>) -> Bool {
        for p in planes {
            let far = SIMD3(p.x > 0 ? high.x : low.x, p.y > 0 ? high.y : low.y, p.z > 0 ? high.z : low.z)
            if p.x * far.x + p.y * far.y + p.z * far.z + p.w < 0 { return false }
        }
        return true
    }

    func distance(_ low: SIMD3<Float>, _ high: SIMD3<Float>) -> Float {
        let d = eye.clamped(lowerBound: low, upperBound: high) - eye
        return max(near, (d * d).sum().squareRoot())
    }
}

struct FormChoice {
    static let start: Float = 0.85
    static let back: Float = 1.05
    static let out: Float = 1.1
    static let floor: Float = 1180
    static let swaps = 16
    static let spend: UInt64 = 400_000
    static let batch = 8
    var pixelError: Float = 1
    var triangles = 1_000_000

    func wanted(_ world: FormWorld, _ boxes: [(SIMD3<Float>, SIMD3<Float>)], eye: SIMD3<Float>, scale: Float, from now: [Int]?, stretch: Float = 1) -> [Int] {
        let errors = world.index.errors
        var levels = boxes.indices.map { t -> Int in
            let d = eye.clamped(lowerBound: boxes[t].0, upperBound: boxes[t].1) - eye, distance = (d * d).sum().squareRoot() * stretch
            var k = 0
            while k + 1 < errors.count, distance >= errors[k + 1] * scale * ((now?[t] ?? 0) > k ? Self.back : Self.out) { k += 1 }
            return world.nearest(t, k)
        }
        var again = true
        while again {
            again = false
            for t in levels.indices {
                for o in world.neighbours(t) where levels[t] > levels[o] + 1 {
                    let k = world.nearest(t, levels[o] + 1)
                    if k < levels[t] { levels[t] = k; again = true }
                }
            }
        }
        return levels
    }

    func scale(_ world: FormWorld, _ boxes: [(SIMD3<Float>, SIMD3<Float>)], _ view: FormView) -> Float {
        let least = Self.floor, best = max(least, view.pixels * view.bias / pixelError)
        var scale = best
        while scale > least {
            let levels = wanted(world, boxes, eye: view.eye, scale: scale, from: nil)
            let total = levels.indices.reduce(0) { $0 + (view.sees(boxes[$1].0, boxes[$1].1) ? (world.tiles[$1].levels[levels[$1]]?.indexCount ?? 0) / 3 : 0) }
            if total <= triangles { break }
            scale = max(least, scale * 0.85)
        }
        return scale
    }
}

#if canImport(SceneKit)
import Metal
import SceneKit

struct FormCount {
    var triangles = 0
    var draws = 0
    var allTriangles = 0
    var tiles = 0
    var bufferBytes = 0
    var waiting = 0
}

final class WorldForm: @unchecked Sendable {
    let world: FormWorld
    let root = SCNNode()
    var choice = FormChoice()
    private(set) var wire = false
    private(set) var slowest = 0.0
    private(set) var late = 0
    private(set) var most = 0
    private(set) var parts = [0.0, 0.0, 0.0]

    private struct Part { var tile: Int, level: Int, geometry: SCNGeometry, bytes: Int, triangles: Int }
    static let unpack = """
    #pragma arguments
    float4 formPlace;
    float4 formBand;
    texture2d<float> formEye;
    #pragma body
    float4 formView = formEye.read(uint2(0, 0));
    float3 formFrom = (_geometry.position.xyz + formPlace.xyz) * formPlace.w;
    if (formBand.y > 0.0) {
        float4 formGoal = round(_geometry.color * 32767.0);
        float3 formTo = (formGoal.xyz + formPlace.xyz) * formPlace.w;
        float formEnd = formBand.y * formView.w;
        float formShare = saturate((distance(formFrom, formView.xyz) - formEnd * 0.85) / (formEnd * 0.15));
        int formPacked = int(formGoal.w);
        float2 formFlat = float2(float(as_type<char2>(short(formPacked)).x), float(as_type<char2>(short(formPacked)).y)) / 127.0;
        float3 formUp = float3(formFlat.x, 1.0 - abs(formFlat.x) - abs(formFlat.y), formFlat.y);
        float formFold = saturate(-formUp.y);
        formUp.x += formUp.x >= 0.0 ? -formFold : formFold;
        formUp.z += formUp.z >= 0.0 ? -formFold : formFold;
        _geometry.normal = normalize(mix(_geometry.normal, normalize(formUp), formShare));
        formFrom = formShare >= 1.0 ? formTo : formFrom + (formTo - formFrom) * formShare;
    }
    _geometry.color = float4(1.0);
    _geometry.position.xyz = formFrom + (formView.xyz - formFrom) * formBand.z;
    """

    private let device: MTLDevice
    private let boxes: [(SIMD3<Float>, SIMD3<Float>)]
    private let queue = DispatchQueue(label: "world.form", qos: .userInitiated)
    private let lock = NSLock()
    private var ready: [Part] = []
    private var stock: [[Int: Part]] = []
    private var built: [Set<Int>] = []
    private var last: UInt64 = 0
    private var latest: FormView?
    private var busy = false
    private var asked: [(Int, Bool)] = []
    private var hidden: Set<Int> = []
    private var nodes: [SCNNode] = []
    private var scale: Float = 0
    private var goal: Float = 0
    private var free: Float = 0
    private var arrived = false
    private let eyeTexture: MTLTexture
    private let eyeProperty: SCNMaterialProperty
    private let own: MTLCommandQueue
    var commandQueue: MTLCommandQueue?
    private var shown: [Part?]
    private let clay = SCNMaterial()
    private let pale = SCNMaterial()
    private let ink = SCNMaterial()

    init?(_ world: FormWorld) {
        guard let device = MTLCreateSystemDefaultDevice(), let own = device.makeCommandQueue() else { return nil }
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 1, height: 1, mipmapped: false)
        shape.usage = .shaderRead
        shape.storageMode = .private
        guard let eyeTexture = device.makeTexture(descriptor: shape) else { return nil }
        self.own = own
        self.eyeTexture = eyeTexture
        eyeProperty = SCNMaterialProperty(contents: eyeTexture)
        self.world = world
        self.device = device
        boxes = world.tiles.map { (SIMD3($0.min[0], $0.min[1], $0.min[2]), SIMD3($0.max[0], $0.max[1], $0.max[2])) }
        let planned = world.tiles.indices.map { world.nearest($0, world.depth - 1) }
        shown = Array(repeating: nil, count: planned.count)
        stock = Array(repeating: [:], count: planned.count)
        built = planned.map { [$0] }
        root.name = "World form"
        clay.lightingModel = .physicallyBased
        clay.diffuse.contents = NSColor(white: 0.62, alpha: 1)
        clay.roughness.contents = 0.95
        clay.metalness.contents = 0.0
        pale.lightingModel = .constant
        pale.diffuse.contents = NSColor(white: 0.93, alpha: 1)
        ink.lightingModel = .constant
        ink.diffuse.contents = NSColor(white: 0.12, alpha: 1)
        ink.fillMode = .lines
        let state = planned
        nonisolated(unsafe) var first = [Part?](repeating: nil, count: state.count)
        first.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: state.count) { t in out[t] = self.make(t, state[t], []) }
        }
        for t in state.indices {
            let node = SCNNode()
            node.name = "World form \(t)"
            nodes.append(node)
            root.addChildNode(node)
            if let part = first[t] { stock[t][part.level] = part; place(part) }
        }
    }

    private func make(_ tile: Int, _ level: Int, _ hidden: Set<Int>) -> Part? {
        guard let part = world.tiles[tile].levels[level] else { return nil }
        let count = world.indexCount(tile, level, hidden: hidden)
        let size = part.vertexCount * FormWorld.stride
        guard count > 0, size > 0, let points = device.makeBuffer(bytes: world.data + part.vertices, length: size, options: .storageModeShared), let extra = device.makeBuffer(bytes: world.data + part.attributes, length: size, options: .storageModeShared), let order = device.makeBuffer(length: count * 2, options: .storageModeShared) else {
            return Part(tile: tile, level: level, geometry: SCNGeometry(), bytes: 0, triangles: 0)
        }
        let targets = part.glide.flatMap { device.makeBuffer(bytes: world.data + $0, length: size, options: .storageModeShared) }
        world.indices(tile, level, hidden: hidden, into: order.contents())
        let sources = [
            SCNGeometrySource(buffer: points, vertexFormat: .short4, semantic: .vertex, vertexCount: part.vertexCount, dataOffset: 0, dataStride: FormWorld.stride),
            SCNGeometrySource(buffer: extra, vertexFormat: .char3Normalized, semantic: .normal, vertexCount: part.vertexCount, dataOffset: 0, dataStride: FormWorld.stride),
            SCNGeometrySource(buffer: targets ?? points, vertexFormat: .short4Normalized, semantic: .color, vertexCount: part.vertexCount, dataOffset: 0, dataStride: FormWorld.stride),
            SCNGeometrySource(buffer: extra, vertexFormat: .ushort2Normalized, semantic: .texcoord, vertexCount: part.vertexCount, dataOffset: 4, dataStride: FormWorld.stride),
        ]
        let element = SCNGeometryElement(buffer: order, primitiveType: .triangles, primitiveCount: count / 3, bytesPerIndex: 2)
        let geometry = SCNGeometry(sources: sources, elements: [element])
        let box = boxes[tile]
        _ = geometry.boundingBox
        geometry.boundingBox = (SCNVector3(box.0), SCNVector3(box.1))
        let o = world.tiles[tile].origin
        geometry.setValue(NSValue(scnVector4: SCNVector4(CGFloat(o[0]), CGFloat(o[1]), CGFloat(o[2]), CGFloat(world.steps[tile]))), forKey: "formPlace")
        geometry.setValue(eyeProperty, forKey: "formEye")
        geometry.setValue(band(tile, level, 0), forKey: "formBand")
        geometry.shaderModifiers = [.geometry: Self.unpack]
        geometry.materials = [clay]
        return Part(tile: tile, level: level, geometry: geometry, bytes: size * (targets == nil ? 2 : 3) + count * 2, triangles: count / 3)
    }

    private func band(_ tile: Int, _ level: Int, _ lift: CGFloat) -> NSValue {
        NSValue(scnVector4: SCNVector4(0, world.tiles[tile].levels[level]?.glide == nil ? 0 : CGFloat(world.index.errors[level + 1]), lift, 0))
    }

    private func place(_ part: Part) {
        shown[part.tile] = part
        let skin = wire ? pale : clay
        if part.geometry.firstMaterial !== skin { part.geometry.materials = [skin] }
        nodes[part.tile].geometry = part.geometry
        if wire { nodes[part.tile].childNodes.first?.geometry = outline(part) }
    }

    private func outline(_ part: Part) -> SCNGeometry {
        let copy = part.geometry.copy() as! SCNGeometry
        copy.materials = [ink]
        copy.setValue(part.geometry.value(forKey: "formPlace"), forKey: "formPlace")
        copy.setValue(eyeProperty, forKey: "formEye")
        copy.setValue(band(part.tile, part.level, 0.0012), forKey: "formBand")
        return copy
    }

    func setWire(_ on: Bool) {
        guard on != wire else { return }
        wire = on
        for t in nodes.indices {
            nodes[t].geometry?.materials = [on ? pale : clay]
            nodes[t].childNodes.forEach { $0.removeFromParentNode() }
            guard on, let part = shown[t], part.triangles > 0 else { continue }
            let line = SCNNode(geometry: outline(part))
            line.castsShadow = false
            nodes[t].addChildNode(line)
        }
    }

    func setPiece(_ piece: Int, hidden: Bool) {
        lock.withLock { asked.append((piece, hidden)) }
        wake()
    }

    func update(_ view: FormView, all: Bool = false) {
        func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
        let t0 = now(), clock = DispatchTime.now().uptimeNanoseconds
        let fresh = lock.withLock { () -> [Part] in
            let best = goal == 0 ? max(FormChoice.floor, view.pixels * view.bias / choice.pixelError) : goal
            let most = Float(pow(4, min(0.1, Double(clock - last) * 1e-9)))
            free = free == 0 || all ? best : min(max(best, free / most), free * most)
            scale = scale == 0 || all || !arrived ? free : min(max(free, scale / most), scale * most)
            if arrived, !all { scale = min(scale, max(limit(view), min(free, FormChoice.floor))) }
            latest = view
            defer { ready = [] }
            return ready
        }
        last = clock
        var swaps = [Part]()
        for part in fresh {
            stock[part.tile][part.level] = part
            if shown[part.tile]?.level == part.level { swaps.append(part) }
        }
        let must = swaps.count
        send(view.eye)
        let have = shown.indices.map { shown[$0]?.level ?? world.nearest($0, world.depth - 1) }
        let want = choice.wanted(world, boxes, eye: view.eye, scale: scale, from: have)
        var changes = want.indices.filter { want[$0] != have[$0] && stock[$0][want[$0]] != nil }
        if !all, changes.count > FormChoice.swaps {
            let errors = world.index.errors
            let due = Dictionary(uniqueKeysWithValues: changes.map { t -> (Int, Float) in
                let d = view.distance(boxes[t].0, boxes[t].1)
                if want[t] < have[t] { return (t, errors[have[t]] * scale / d) }
                guard have[t] + 2 < errors.count else { return (t, 0) }
                let across = boxes[t].1 - boxes[t].0
                return (t, (d + (across * across).sum().squareRoot()) / (FormChoice.start * errors[have[t] + 2] * scale))
            })
            changes = Array(changes.sorted { due[$0]! > due[$1]! }.prefix(FormChoice.swaps))
        }
        swaps += changes.map { stock[$0][want[$0]]! }
        let t1 = now()
        var done = 0
        while done < swaps.count, all || done < must || done < must + FormChoice.batch || now() - t1 < FormChoice.spend {
            let next = min(swaps.count, all || done < must ? max(must, all ? swaps.count : 0) : done + FormChoice.batch)
            SCNTransaction.begin()
            SCNTransaction.disableActions = true
            swaps[done..<next].forEach(place)
            SCNTransaction.commit()
            done = next
        }
        most = max(most, all ? 0 : done)
        let t2 = now()
        let keep = lock.withLock { built }
        for t in stock.indices where stock[t].count > 1 { stock[t] = stock[t].filter { keep[t].contains($0.key) || shown[t]?.level == $0.key } }
        late = want.indices.reduce(0) { $0 + (want[$1] != have[$1] && stock[$1][want[$1]] == nil ? 1 : 0) }
        if late == 0 { arrived = true }
        wake()
        let t3 = now()
        parts = [t1 - t0, t2 - t1, t3 - t2].map { Double($0) / 1e6 }
        slowest = max(slowest, Double(t3 - t0) * 1e-9)
    }

    private func limit(_ view: FormView) -> Float {
        let errors = world.index.errors
        var out = Float.infinity
        for t in shown.indices {
            guard let level = shown[t]?.level, level > 0, world.nearest(t, level - 1) < level else { continue }
            out = min(out, view.distance(boxes[t].0, boxes[t].1) / errors[level])
        }
        return out
    }

    private func send(_ eye: SIMD3<Float>) {
        var value = SIMD4(eye, scale)
        guard let bytes = device.makeBuffer(bytes: &value, length: 16), let commands = (commandQueue ?? own).makeCommandBuffer(), let copy = commands.makeBlitCommandEncoder() else { return }
        copy.copy(from: bytes, sourceOffset: 0, sourceBytesPerRow: 16, sourceBytesPerImage: 16, sourceSize: MTLSize(width: 1, height: 1, depth: 1), to: eyeTexture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
        copy.endEncoding()
        commands.commit()
    }

    func settle(_ view: FormView) {
        var calm = 0
        while calm < 4 {
            update(view, all: true)
            queue.sync {}
            calm = lock.withLock { ready.isEmpty && asked.isEmpty && !busy && scale == goal } && late == 0 ? calm + 1 : 0
        }
        slowest = 0
    }

    private func wake() {
        let go = lock.withLock { () -> Bool in
            if busy || latest == nil { return false }
            busy = true
            return true
        }
        if go { queue.async { self.work() } }
    }

    private func work() {
        let (view, orders, scale, free) = lock.withLock { () -> (FormView, [(Int, Bool)], Float, Float) in
            defer { asked = [] }
            return (latest!, asked, self.scale, self.free)
        }
        let best = choice.scale(world, boxes, view)
        for (piece, hide) in orders {
            if hide { hidden.insert(piece) } else { hidden.remove(piece) }
            for t in world.tiles.indices where world.tiles[t].levels.contains(where: { $0?.ranges.contains { $0[0] == piece } ?? false }) {
                let made = built[t].sorted().compactMap { make(t, $0, hidden) }
                lock.withLock { ready += made }
            }
        }
        let fine = choice.wanted(world, boxes, eye: view.eye, scale: free, from: nil, stretch: 0.75), coarse = choice.wanted(world, boxes, eye: view.eye, scale: scale, from: nil, stretch: 1.3)
        let needs = fine.indices.map { t in Set((min(fine[t], coarse[t])...max(fine[t], coarse[t])).filter { world.tiles[t].levels[$0] != nil }) }
        var tasks = needs.indices.flatMap { t in needs[t].subtracting(built[t]).map { (t, $0) } }
        let rank = boxes.indices.map { view.distance(boxes[$0].0, boxes[$0].1) + (view.sees(boxes[$0].0, boxes[$0].1) ? 0 : 200) }
        tasks.sort { rank[$0.0] < rank[$1.0] }
        let made = tasks.prefix(24).compactMap { make($0.0, $0.1, hidden) }
        lock.withLock {
            goal = best
            ready += made
            for t in needs.indices { built[t].formIntersection(needs[t]) }
            for (t, k) in tasks.prefix(24) { built[t].insert(k) }
            busy = false
        }
    }

    var scaleNow: Float { lock.withLock { scale } }

    var levels: [Int] { shown.enumerated().map { $1?.level ?? world.nearest($0, world.depth - 1) } }

    func count(_ view: FormView) -> FormCount {
        var out = FormCount()
        for part in shown {
            guard let part, part.triangles > 0 else { continue }
            out.tiles += 1
            out.allTriangles += part.triangles
            out.bufferBytes += part.bytes
            if view.sees(boxes[part.tile].0, boxes[part.tile].1) { out.draws += 1; out.triangles += part.triangles }
        }
        out.waiting = lock.withLock { ready.count }
        return out
    }
}

extension WorldForm {
    nonisolated(unsafe) static var current: WorldForm?
}
#endif
