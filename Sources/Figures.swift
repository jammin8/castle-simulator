import Foundation
import Metal
import SceneKit
import simd

struct FigureSpan: Sendable {
    var vertexBase: UInt32 = 0
    var vertexCount: UInt32 = 0
    var indexBase: UInt32 = 0
    var indexCount: UInt32 = 0
}

struct FigurePaint: Sendable {
    var a = SIMD4<Float>(repeating: 0)
    var b = SIMD4<Float>(repeating: 0)
    var c = SIMD4<Float>(repeating: 0)
    var d = SIMD4<Float>(repeating: 0)
}

struct FigureLook: Sendable {
    var parts = SIMD16<UInt16>(repeating: 0xFFFF)
    var blade: UInt16 = 0xFFFF
    var kit: UInt16 = 0
    var paint = FigurePaint()
    var width: Float = 1
    var depth: Float = 1
    var gear = Motion.Gear.none
}

final class Figures: @unchecked Sendable {
    static let shared = Figures()
    static let levels = 5
    static let vertexStride = 32
    static let vertexCaps = [4096, 1536, 512, 128, 64]
    static let joinedCaps = [320, 160]
    static let pixelsTall: [Float] = [500, 140, 80, 34, 0]

    private struct Part: Decodable { let name: String; let levels: [[UInt32]] }
    private struct Kit: Decodable { let people: String; let kind: Int; let role: Int; let weight: Double; let slots: [String: [String]] }
    private struct Book: Decodable { let parts: [Part]; let kits: [Kit] }
    private struct Choice { var weight: Float; var id: Int; var slots: [(String, [UInt16])]; var gear: Motion.Gear }

    let device: MTLDevice?
    let folder: URL?
    let vertices: MTLBuffer?
    let indices: MTLBuffer?
    let vertexTotal: Int
    let indexTotal: Int
    let names: [String]
    private let table: [[FigureSpan]]
    private var choices: [[Choice]] = []
    private var heads: [[UInt16]] = []
    private var beards: [[UInt16]] = []
    private var tucked: [[UInt16]] = []
    private let lock = NSLock()
    private var loaded: [String: MTLTexture]?

    static func locate() -> URL? {
        var places: [URL] = []
        if let path = ProcessInfo.processInfo.environment["VESPER_FIGURES"] { places.append(URL(fileURLWithPath: path)) }
        if let r = Bundle.main.resourceURL { places += [r.appendingPathComponent("Figures"), r.appendingPathComponent("Assets/Figures")] }
        for start in [Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(), URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
            guard var at = start?.standardizedFileURL else { continue }
            while at.path != "/" { places.append(at.appendingPathComponent("Assets/Figures")); at.deleteLastPathComponent() }
        }
        return places.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("figures.mesh").path) }
    }

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice(), folder: URL? = Figures.locate()) {
        self.device = device
        self.folder = folder
        var book: Book?, points: MTLBuffer?, order: MTLBuffer?, vn = 0, xn = 0
        if let device, let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("figures.mesh"), options: .alwaysMapped), data.count > 20, data.prefix(4).elementsEqual("VRFG".utf8) {
            func word(_ i: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: i, as: UInt32.self)) } }
            let m = word(8), v = word(12), x = word(16)
            if word(4) == 1, data.count == 20 + m + v + x, v % 32 == 0, x % 6 == 0, let b = try? JSONDecoder().decode(Book.self, from: data.subdata(in: 20 ..< 20 + m)) {
                let fits = b.parts.allSatisfy { p in p.levels.count == 5 && p.levels.allSatisfy { $0.count == 4 && Int($0[0]) + Int($0[1]) <= v / 32 && Int($0[2]) + Int($0[3]) <= x / 2 } }
                let page = 131_072, room = max(page, (v + page - 1) / page * page)
                if fits, let p = device.makeBuffer(length: room, options: .storageModeShared), let o = device.makeBuffer(length: max(x, 4), options: .storageModeShared) {
                    data.withUnsafeBytes { raw in
                        p.contents().copyMemory(from: raw.baseAddress! + 20 + m, byteCount: v)
                        o.contents().copyMemory(from: raw.baseAddress! + 20 + m + v, byteCount: x)
                    }
                    p.label = "figure vertices"
                    o.label = "figure indices"
                    book = b; points = p; order = o; vn = v / 32; xn = x / 2
                }
            }
        }
        vertices = points
        indices = order
        vertexTotal = vn
        indexTotal = xn
        names = book?.parts.map(\.name) ?? []
        table = book?.parts.map { $0.levels.map { FigureSpan(vertexBase: $0[0], vertexCount: $0[1], indexBase: $0[2], indexCount: $0[3]) } } ?? []
        let find = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, UInt16($0)) })
        choices = Array(repeating: [], count: 6 * 12)
        for (p, people) in ["orcs", "goblins", "clans", "men", "elves", "dwarves"].enumerated() {
            heads.append((0 ..< 10).compactMap { find["\(people)/head-\($0)"] })
            tucked.append((0 ..< 10).compactMap { find["\(people)/head-\($0)-in"] })
            beards.append((0 ..< 10).map { find["\(people)/beard-\($0)"] ?? 0xFFFF })
            for (i, k) in (book?.kits ?? []).enumerated() where k.people == people {
                let slots = ["torso", "arms", "legs", "helm", "hair", "cloak", "shoulder", "back", "weapon", "off"].compactMap { s in k.slots[s].map { (s, $0.map { find["\(people)/\($0)"] ?? 0xFFFF }) } }
                let c = Choice(weight: Float(k.weight), id: i, slots: slots, gear: Figures.gear(k.slots["weapon"]?.first ?? "", k.slots["off"]?.first ?? ""))
                for kind in 0 ..< 3 where kind == k.kind || k.role > 0 { choices[p * 12 + k.role * 3 + kind].append(c) }
            }
        }
    }

    private static func gear(_ weapon: String, _ off: String) -> Motion.Gear {
        let shield = ["round", "kite", "heater", "slab", "buckler", "clad"].contains { off.hasSuffix($0) }
        switch weapon {
        case "weapon-banner": return .standard
        case "weapon-stick": return .drum
        case _ where off.hasSuffix("bow"): return .bow
        case "weapon-spear", "weapon-pike", "weapon-glaive": return shield ? .spearShield : .spear
        case "weapon-greataxe", "weapon-beardaxe" where !shield: return .axe
        case "weapon-hammer", "weapon-mallet", "weapon-pick": return shield ? .swordShield : .hammer
        default: return shield ? .swordShield : .sword
        }
    }

    var ready: Bool { vertices != nil }
    func span(_ part: UInt16, _ level: Int) -> FigureSpan { Int(part) < table.count ? table[Int(part)][level] : FigureSpan() }
    var bytes: Int { (vertices?.allocatedSize ?? 0) + (indices?.allocatedSize ?? 0) + (loaded?.values.reduce(0) { $0 + $1.allocatedSize } ?? 0) }

    func joined(_ look: FigureLook, level: Int) -> (vertices: Int, indices: Int) {
        var v = 0, x = 0
        for i in 0 ..< 16 where look.parts[i] != 0xFFFF {
            let s = span(look.parts[i], level)
            v += Int(s.vertexCount)
            x += Int(s.indexCount)
        }
        return (v, x)
    }

    @discardableResult func join(_ look: FigureLook, level: Int, vertices out: UnsafeMutableRawPointer, indices list: UnsafeMutablePointer<UInt16>) -> (vertices: Int, indices: Int) {
        guard let points = vertices?.contents(), let order = indices?.contents().assumingMemoryBound(to: UInt16.self) else { return (0, 0) }
        var v = 0, x = 0
        for i in 0 ..< 16 where look.parts[i] != 0xFFFF {
            let s = span(look.parts[i], level), count = Int(s.vertexCount), from = Int(s.indexBase)
            guard count > 0, v + count <= 65536 else { continue }
            (out + v * Self.vertexStride).copyMemory(from: points + Int(s.vertexBase) * Self.vertexStride, byteCount: count * Self.vertexStride)
            for k in 0 ..< Int(s.indexCount) { list[x + k] = order[from + k] + UInt16(v) }
            v += count
            x += Int(s.indexCount)
        }
        return (v, x)
    }

    static func level(pixels: Float) -> Int { pixelsTall.firstIndex { pixels >= $0 } ?? 4 }

    private static func pack(_ c: SIMD3<Float>) -> Float {
        let q = simd_clamp(c, .zero, SIMD3(repeating: 1))
        let s = SIMD3<Float>(q.x.squareRoot(), q.y.squareRoot(), q.z.squareRoot()) * 255
        return s.x.rounded() * 65536 + s.y.rounded() * 256 + s.z.rounded()
    }

    private static let skins: [[SIMD3<Float>]] = [
        [SIMD3(0.150, 0.112, 0.090), SIMD3(0.118, 0.094, 0.080), SIMD3(0.185, 0.134, 0.100), SIMD3(0.095, 0.076, 0.066)],
        [SIMD3(0.112, 0.102, 0.062), SIMD3(0.092, 0.084, 0.058), SIMD3(0.134, 0.102, 0.070), SIMD3(0.076, 0.068, 0.047)],
        [SIMD3(0.390, 0.245, 0.175), SIMD3(0.340, 0.205, 0.140), SIMD3(0.420, 0.270, 0.200), SIMD3(0.290, 0.170, 0.115)],
        [SIMD3(0.380, 0.235, 0.165), SIMD3(0.270, 0.155, 0.100), SIMD3(0.150, 0.084, 0.055), SIMD3(0.330, 0.200, 0.135), SIMD3(0.190, 0.105, 0.066)],
        [SIMD3(0.430, 0.300, 0.230), SIMD3(0.380, 0.260, 0.190), SIMD3(0.220, 0.135, 0.092), SIMD3(0.460, 0.330, 0.265)],
        [SIMD3(0.400, 0.240, 0.175), SIMD3(0.350, 0.200, 0.140), SIMD3(0.310, 0.180, 0.125), SIMD3(0.200, 0.115, 0.075)],
    ]
    private static let tiles: [[Float]] = [[3, 5, 3, 5], [2, 5, 2, 3], [1, 0, 2, 1], [0, 1, 3, 4, 3], [0, 4, 3, 0], [2, 1, 2, 3]]
    private static let hairs: [SIMD3<Float>] = [
        SIMD3(0.018, 0.014, 0.012), SIMD3(0.040, 0.026, 0.017), SIMD3(0.075, 0.044, 0.024), SIMD3(0.130, 0.084, 0.045), SIMD3(0.112, 0.052, 0.026),
        SIMD3(0.260, 0.180, 0.095), SIMD3(0.190, 0.180, 0.170), SIMD3(0.330, 0.320, 0.305),
    ]
    private static let hairRange: [[Int]] = [[0, 0, 0, 1, 6], [0, 1, 1, 6, 0], [1, 2, 3, 4, 5, 6], [0, 1, 2, 2, 3, 5, 6], [0, 1, 3, 5, 7, 5], [1, 2, 4, 4, 6, 7]]
    private static let cloths: [[SIMD3<Float>]] = [
        [SIMD3(0.063, 0.047, 0.040), SIMD3(0.044, 0.041, 0.038), SIMD3(0.080, 0.049, 0.038), SIMD3(0.073, 0.062, 0.047)],
        [SIMD3(0.074, 0.070, 0.049), SIMD3(0.087, 0.071, 0.049), SIMD3(0.056, 0.056, 0.044), SIMD3(0.067, 0.052, 0.040)],
        [SIMD3(0.083, 0.055, 0.044), SIMD3(0.073, 0.065, 0.052), SIMD3(0.052, 0.055, 0.056), SIMD3(0.095, 0.077, 0.056)],
        [SIMD3(0.049, 0.059, 0.070), SIMD3(0.061, 0.068, 0.074), SIMD3(0.041, 0.049, 0.061), SIMD3(0.077, 0.075, 0.070)],
        [SIMD3(0.055, 0.067, 0.059), SIMD3(0.073, 0.078, 0.074), SIMD3(0.044, 0.053, 0.050), SIMD3(0.083, 0.083, 0.077)],
        [SIMD3(0.089, 0.061, 0.041), SIMD3(0.071, 0.049, 0.040), SIMD3(0.056, 0.055, 0.052), SIMD3(0.081, 0.070, 0.050)],
    ]
    private static let undyed: [SIMD3<Float>] = [SIMD3(0.29, 0.262, 0.215), SIMD3(0.235, 0.198, 0.152), SIMD3(0.20, 0.17, 0.13), SIMD3(0.10, 0.085, 0.065), SIMD3(0.035, 0.033, 0.030)]
    private static let dyes: [[SIMD3<Float>]] = [[SIMD3(0.24, 0.08, 0.055), SIMD3(0.15, 0.02, 0.02)], [SIMD3(0.04, 0.085, 0.17), SIMD3(0.20, 0.24, 0.25)]]
    private static let hides: [SIMD3<Float>] = [SIMD3(0.041, 0.025, 0.016), SIMD3(0.029, 0.019, 0.014), SIMD3(0.055, 0.035, 0.021), SIMD3(0.021, 0.016, 0.013), SIMD3(0.068, 0.048, 0.031)]

    func look(people: Int, kind: Int, role: Int, seed: UInt32) -> FigureLook {
        var look = FigureLook()
        var step: UInt32 = 40
        func roll() -> Float { step += 1; return Motion.unitValue(seed, step) }
        func pick<T>(_ a: [T]) -> T { a[min(a.count - 1, Int(roll() * Float(a.count)))] }
        func bell() -> Float { (roll() + roll() + roll()) * 2 / 3 - 1 }
        let p = max(0, min(5, people)), list = choices.isEmpty ? [] : choices[p * 12 + max(0, min(3, role)) * 3 + max(0, min(2, kind))]
        guard !list.isEmpty, !heads[p].isEmpty else { return look }
        var at = roll() * list.reduce(0) { $0 + $1.weight }, chosen = list[list.count - 1]
        for c in list { at -= c.weight; if at < 0 { chosen = c; break } }
        look.kit = UInt16(chosen.id)
        look.gear = chosen.gear
        let h = min(heads[p].count - 1, Int(roll() * Float(heads[p].count)))
        var slot = 0
        func put(_ id: UInt16) { if id != 0xFFFF, slot < 16 { look.parts[slot] = id; slot += 1 } }
        put(heads[p][h])
        var covered = false, haired = false, shut = false
        for (name, options) in chosen.slots {
            let id = pick(options)
            if name == "helm", id != 0xFFFF { covered = true; shut = ["helm-13", "helm-14", "helm-16", "helm-17"].contains { names[Int(id)].hasSuffix($0) } }
            if name == "hair", id != 0xFFFF { haired = true }
            if name == "weapon", look.gear == .bow { look.blade = id } else { put(id) }
        }
        if covered, h < tucked[p].count { look.parts[0] = tucked[p][h] }
        if !shut { put(beards[p][h]) }
        func vary(_ c: SIMD3<Float>, _ value: Float, _ hue: Float) -> SIMD3<Float> { c * (1 + value * bell()) * SIMD3(1 + hue * bell(), 1, 1 + hue * bell()) }
        let tone = min(Self.skins[p].count - 1, Int(roll() * Float(Self.skins[p].count)))
        let hair = pick(Self.hairRange[p])
        let clear = Motion.unitValue(seed, 211) < 0.25, dye = Self.dyes[p < 3 ? 0 : 1][Motion.unitValue(seed, 212) < 0.5 ? 0 : 1]
        let dyed = clear ? dye : pick(Self.cloths[p]), second = roll() < 0.45 ? pick(Self.undyed) : pick(Self.cloths[p])
        let split = roll(), strong = clear ? Float(1) : split < 0.5 ? Float(0.55) : Float(1.45)
        look.paint.a = SIMD4(Self.pack(vary(Self.skins[p][tone] * 0.94, 0.22, 0.07)), Self.pack(vary(Self.hairs[hair], 0.3, 0.1)), Self.pack(vary(dyed * strong, 0.32, 0.10)), Self.pack(vary(second * (2 - strong), 0.32, 0.10)))
        let metal = Float(0.80 + 0.26 * roll()) * [0.62, 0.72, 0.86, 1.0, 1.08, 0.92][p]
        let emblem = roll() < 0.62 ? Float(p) : 6 + Float(Int(roll() * 2))
        look.paint.b = SIMD4(Self.pack(vary(pick(Self.undyed), 0.3, 0.06)), Self.pack(vary(pick(Self.hides), 0.35, 0.08)), metal, Self.tiles[p][tone] + 8 * Float(Int(roll() * 4)) + 64 * emblem + (covered ? 512 : 0) + (haired ? 1024 : 0) + (p < 2 ? 2048 : 0))
        look.width = 1 + 0.075 * bell()
        look.depth = 1 + 0.09 * bell()
        let use = role == 1 ? 0.35 : Float(0.35 + 0.65 * roll())
        look.paint.c = SIMD4(look.width, look.depth, 1 + 0.022 * bell(), use)
        let bloody = roll()
        look.paint.d = SIMD4(0.35 + 0.65 * roll(), bloody > 0.9 ? 0.25 + 3 * (bloody - 0.9) : 0, roll(), 0.25 + 0.75 * roll())
        return look
    }

    private func texture(_ name: String, _ color: Bool, into array: MTLTexture? = nil, slice: Int = 0, slices: Int = 1) -> MTLTexture? {
        guard let device, let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".ktx"), options: .alwaysMapped) else { return nil }
        let magic: [UInt8] = [0xAB, 0x4B, 0x54, 0x58, 0x20, 0x31, 0x31, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]
        guard data.count > 68, data.prefix(12).elementsEqual(magic) else { return nil }
        func word(_ at: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) } }
        let kind = word(28), wide = word(36), tall = word(40), levels = word(56), extra = word(60)
        let blocks: [Int: (Int, MTLPixelFormat, MTLPixelFormat)] = [0x0: (4, .astc_4x4_ldr, .astc_4x4_srgb), 0x2: (5, .astc_5x5_ldr, .astc_5x5_srgb), 0x4: (6, .astc_6x6_ldr, .astc_6x6_srgb), 0x7: (8, .astc_8x8_ldr, .astc_8x8_srgb)]
        guard word(12) == 0x04030201, kind >= 0x93B0, kind <= 0x93DD, let (side, plain, encoded) = blocks[kind & 0xF], (4 ... 8192).contains(wide), (4 ... 8192).contains(tall), (1 ... 14).contains(levels), extra < data.count else { return nil }
        let out: MTLTexture
        if let array {
            guard array.width == wide, array.height == tall, array.mipmapLevelCount == levels, array.pixelFormat == (color ? encoded : plain) else { return nil }
            out = array
        } else {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: color ? encoded : plain, width: wide, height: tall, mipmapped: levels > 1)
            plan.mipmapLevelCount = levels
            if slices > 1 { plan.textureType = .type2DArray; plan.arrayLength = slices }
            plan.usage = .shaderRead
            plan.storageMode = .shared
            guard let made = device.makeTexture(descriptor: plan) else { return nil }
            made.label = "figures " + name
            out = made
        }
        var at = 64 + extra
        for level in 0 ..< levels {
            guard at + 4 <= data.count else { return nil }
            let size = word(at), w = max(1, wide >> level), h = max(1, tall >> level), row = (w + side - 1) / side * 16
            at += 4
            guard size == row * ((h + side - 1) / side), at + size <= data.count else { return nil }
            data.withUnsafeBytes { out.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level, slice: slice, withBytes: $0.baseAddress! + at, bytesPerRow: row, bytesPerImage: size) }
            at += (size + 3) & ~3
        }
        return out
    }

    static let shapeSlices = slices + ["noise"]
    static let slices = ["wool", "linen", "leather", "fur", "steel", "mail", "wood", "skin", "strand"]

    func textures() -> [String: MTLTexture]? {
        lock.lock()
        defer { lock.unlock() }
        if let loaded { return loaded }
        guard let color = texture("atlas-color", true), let shape = texture("atlas-shape", false) else { return nil }
        var all = ["figureColor": color, "figureShape": shape]
        for (key, kind, encoded, list) in [("figureGrain", "color", true, Self.slices), ("figureGrainShape", "shape", false, Self.shapeSlices)] {
            var array: MTLTexture?
            for (i, s) in list.enumerated() {
                guard let t = texture("\(i)-\(s)-\(kind)", encoded, into: array, slice: i, slices: list.count) else { return nil }
                array = t
            }
            all[key] = array
        }
        loaded = all
        return all
    }

    @discardableResult
    func bind(_ material: SCNMaterial) -> Bool {
        guard let all = textures() else { return false }
        for (name, texture) in all { material.setValue(SCNMaterialProperty(contents: texture), forKey: name) }
        return true
    }

    static let arguments = """
    texture2d<float> figureColor;
    texture2d<float> figureShape;
    texture2d_array<float> figureGrain;
    texture2d_array<float> figureGrainShape;
    """

    static let maps = "figureColor, figureShape, figureGrain, figureGrainShape"

    static let shader = """
    struct FigureVertex { float3 position; float3 normal; float2 uv; float4 paint; uint4 bone; float4 weight; float material; float loose; };
    struct FigureTexel { float3 color; float3 normal; float rough; float metal; float occlusion; float through; };
    constant float3 figureBase[16] = {
        float3(0.35), float3(0.80), float3(0.05), float3(0.12), float3(0.20), float3(0.07, 0.045, 0.030), float3(0.10, 0.075, 0.055), float3(0.40, 0.395, 0.385),
        float3(0.33, 0.325, 0.315), float3(0.150, 0.098, 0.060), float3(0.44, 0.38, 0.28), float3(0.26, 0.205, 0.130), float3(0.215, 0.205, 0.195), float3(0.46, 0.33, 0.155), float3(0.14), float3(0.17) };
    constant int figureLayer[16] = { 7, -1, 8, 0, 1, 2, 3, 4, 5, 6, 2, 1, 4, 4, 1, 1 };
    constant float figureScale[16] = { 28.57, 1.0, 10.0, 3.70, 3.70, 2.5, 6.25, 2.0, 9.47, 2.0, 2.5, 7.4, 2.4, 3.0, 3.70, 3.0 };
    constant float figureRough[16] = { 0.52, 0.10, 0.50, 0.90, 0.88, 0.66, 0.84, 0.55, 0.60, 0.74, 0.48, 0.90, 0.66, 0.50, 0.86, 0.92 };

    static float3 figureUnpack(float v) { float r = floor(v / 65536.0), g = floor((v - r * 65536.0) / 256.0), b = v - r * 65536.0 - g * 256.0; float3 c = float3(r, g, b) / 255.0; return c * c; }
    static FigureVertex figureRead(uint4 a, uint4 b) {
        FigureVertex v;
        int3 q = int3(int(a.x << 16) >> 16, int(a.x) >> 16, int(a.y << 16) >> 16);
        v.position = float3(q) / 8192.0;
        uint w = a.y >> 16;
        v.material = float(w & 255u);
        v.loose = float((w >> 8) & 127u) / 127.0;
        v.bone = (uint4(a.z) >> uint4(0, 8, 16, 24)) & 255u;
        v.weight = float4((uint4(a.w) >> uint4(0, 8, 16, 24)) & 255u) / 255.0;
        float2 o = max(float2(int2(int(b.x << 16) >> 16, int(b.x) >> 16)) / 32767.0, -1.0);
        float3 n = float3(o, 1.0 - abs(o.x) - abs(o.y));
        if (n.z < 0.0) n.xy = (1.0 - abs(n.yx)) * select(float2(-1.0), float2(1.0), n.xy >= 0.0);
        v.normal = normalize(n);
        v.uv = float2(b.z & 65535u, b.z >> 16) / 8191.875;
        v.paint = float4((uint4(b.w) >> uint4(0, 8, 16, 24)) & 255u) / 255.0;
        return v;
    }

    static float3 figureTint(int mat, int tint, float4 a, float4 b) {
        float3 c = figureBase[mat];
        if (tint == 1) c = figureUnpack(a.x);
        else if (tint == 2) c = figureUnpack(a.y) * (mat == 6 ? 1.35 : 1.0) + (mat == 6 ? 0.012 : 0.0);
        else if (tint == 3) c = figureUnpack(a.z);
        else if (tint == 4) c = figureUnpack(a.w);
        else if (tint == 5) c = figureUnpack(b.x);
        else if (tint == 6) c = figureUnpack(b.y);
        else if (tint == 7) c *= b.z;
        else if (tint == 8) c = figureUnpack(a.z) * 1.15;
        return c;
    }

    static void figureWeather(thread float3 &color, thread float &rough, thread float &metal, float height, float n1, float n2, float occlusion, float wet, float mud, float blood, float grime, float bloodNoise) {
        float dirt = saturate(grime * (0.16 + 1.3 * (1.0 - occlusion)) * smoothstep(0.15, 0.95, n1 * 0.6 + n2 * 0.4));
        color = mix(color, float3(0.030, 0.025, 0.020), dirt * 0.55);
        rough = mix(rough, 0.86, dirt * 0.6);
        float reach = 0.10 + 0.24 * mud + 0.22 * (n1 - 0.5) + 0.10 * (n2 - 0.5);
        float low = smoothstep(reach + 0.12, reach - 0.08, height);
        float splash = smoothstep(0.80, 0.88, n2 + 0.10 * mud) * smoothstep(0.95, 0.25, height);
        float coat = saturate(max(low * (0.45 + 0.55 * mud), splash * mud * 0.8));
        float damp = saturate(max(wet, smoothstep(reach + 0.34, reach, height) * 0.9));
        float porous = 1.0 - metal;
        color *= 1.0 - 0.42 * damp * porous;
        rough = mix(rough, rough * 0.72, wet * porous * 0.7);
        color = mix(color, float3(0.040, 0.030, 0.021) * (0.45 + 1.1 * n2) * (0.7 + 0.6 * n1), coat * 0.88);
        rough = mix(rough, mix(0.88, 0.42, damp * n1), coat);
        metal *= 1.0 - coat * 0.9;
        float red = blood > 0.0 ? smoothstep(0.985 - 0.42 * blood, 1.0 - 0.36 * blood, bloodNoise) : 0.0;
        color = mix(color, float3(0.052, 0.006, 0.004), red * 0.85);
        rough = mix(rough, 0.34, red * 0.7);
        metal *= 1.0 - red * 0.8;
    }

    static float3 figureBend(float3 n, float3 px, float3 py, float2 dx, float2 dy, float2 slope) {
        float3 r1 = cross(py, n), r2 = cross(n, px);
        float side = dot(px, r1) < 0.0 ? -1.0 : 1.0;
        float3 t = (r1 * dx.x + r2 * dy.x) * side, b = (r1 * dx.y + r2 * dy.y) * side;
        float big = max(max(dot(t, t), dot(b, b)), 1.0e-20);
        return normalize(n + (t * slope.x + b * slope.y) * rsqrt(big));
    }

    static float2 figurePlace(float2 uv, int mat, int tint, float code) {
        if (uv.x > 1.5) return uv;
        if (mat == 0 && uv.y < 0.291) uv.x += fmod(code, 8.0) * 0.15625;
        else if (mat == 1) uv.y += floor(fmod(code, 64.0) / 8.0) * 0.0625;
        else if (tint == 8 && uv.y > 0.86) uv.x += floor(code / 64.0) * 0.125;
        return uv;
    }

    static FigureTexel figureShade(int mat, int tint, bool sheet, bool close, float3 n, float4 paint, float4 la, float4 lb, float4 lc, float4 ld, float height, float wet, float mud, float blood,
        float4 tone, float4 shape, float3 mean, float4 bump, float4 noise, float brim, thread float2 &slope) {
        float wear = paint.r, occlusion = paint.g, n1 = noise.b, n2 = noise.a;
        float3 base = figureTint(mat, tint, la, lb), color = base;
        float rough = figureRough[mat], metal = 0.0, through = paint.b;
        slope = float2(0.0);
        float2 fine = (bump.xy - 0.50196) * float2(2.0, -2.0), fold = sheet ? (shape.xy - 0.50196) * 2.0 : float2(0.0);
        if (mat == 0) {
            float cover = 1.0 - tone.a;
            color = base * (tone.rgb / 0.45) * mix(float3(1.0), mean, 0.6);
            float shaved = saturate(cover * 0.9);
            color = mix(color, min(figureUnpack(la.y) * 0.75, base * 0.30) + base * 0.16, shaved);
            float soil = saturate(ld.w * smoothstep(0.42, 0.78, n1) + 0.4 * (1.0 - shape.b));
            color *= mix(float3(1.0), float3(0.50, 0.44, 0.40), soil * 0.62);
            rough = clamp((sheet ? shape.a : 0.56) + 0.06 + (bump.a - 0.5) * 0.4 - 0.16 * smoothstep(0.45, 0.75, n2) * lc.w - 0.12 * wet, 0.24, 0.9);
            rough = mix(rough, 0.82, shaved);
            float hide = lb.w > 2047.5 ? 1.0 : 0.0;
            float blotch = smoothstep(0.40, 0.75, n1 * 0.55 + n2 * 0.45), pit = saturate((0.55 - bump.b) * 2.2);
            color *= mix(float3(1.0), mix(float3(1.10, 1.04, 0.92), float3(0.60, 0.62, 0.58), blotch), hide * 0.75) * (1.0 - 0.45 * pit * hide);
            rough = mix(rough, 0.74 + 0.12 * n2, hide * 0.8);
            occlusion *= shape.b * mix(shape.b, 1.0, 1.0 - 0.6 * hide) * brim;
            color *= brim * 0.35 + 0.65;
            color *= mix(float3(1.0), float3(1.10, 0.86, 0.80), saturate((1.0 - occlusion) * 1.2));
            slope = fine * 0.45 + fold * 0.8;
            float scalp = fmod(lb.w, 2048.0) > 1023.5 ? smoothstep(0.25, 0.75, wear + (n1 - 0.5) * 0.3) : 0.0;
            color = mix(color, figureUnpack(la.y) * (0.55 + 0.5 * n2), scalp * 0.94);
            rough = mix(rough, 0.62, scalp);
        } else if (mat == 1) {
            color = tone.rgb * tone.rgb * 0.62;
            rough = 0.13;
            occlusion *= 0.92 * mix(1.0, brim, 0.7);
        } else if (mat == 2) {
            color = base * (sheet ? tone.g / 0.42 : mean.g);
            rough = 0.48;
            occlusion *= sheet ? shape.b : bump.b;
            slope = fine * (sheet ? 0.2 : 0.8) + fold * 0.8;
            through = 0.25 * paint.b;
            if (sheet && wear > 0.01) {
                float open = smoothstep(0.30, 0.62, wear * 1.15 - tone.g * 0.75 + (n1 - 0.5) * 0.35);
                color = mix(color, figureTint(0, 1, la, lb) * mean * 0.8, open * 0.9);
                rough = mix(rough, 0.66, open);
            }
        } else if (mat == 7 || mat == 8 || mat == 12 || mat == 13) {
            color = base * mix(float3(1.0), mean, mat == 8 ? 0.9 : 0.75);
            float seam = saturate((1.0 - occlusion) * 1.5);
            float rust = saturate(smoothstep(0.72, 1.12, n1 * 0.34 + n2 * 0.42 + seam * 0.50 + 0.22 * lc.w + (mat == 12 ? 0.08 : 0.0)) * (mat == 13 ? 0.35 : 1.0) * (1.0 - 0.7 * wear) * (mat == 8 ? 1.0 : 1.0 - 0.80 * paint.b));
            through = 0.0;
            rough = mix(0.46, 0.68, n1) + (bump.a - 0.42) * 0.45 + (mat == 7 ? 0.0 : 0.08);
            rough = mix(rough, 0.40, wear * 0.55 * smoothstep(0.35, 0.65, n2));
            color *= (1.0 + 0.11 * wear) * (1.0 - (0.26 - 0.20 * paint.b) * smoothstep(0.30, 0.95, n2) * lc.w) * mix(float3(1.0), float3(0.84, 0.96, 1.12), paint.b);
            rough = mix(rough, 0.44, 0.75 * paint.b);
            float3 oxide = mat == 13 ? float3(0.10, 0.13, 0.09) : mix(float3(0.070, 0.036, 0.020), float3(0.130, 0.058, 0.024), n2);
            color = mix(color, oxide, rust * 0.85);
            metal = 1.0 - rust * 0.85;
            rough = clamp(mix(rough, 0.86, rust), 0.38, 0.92);
            slope = fine * (mat == 8 ? 1.2 : 0.7 - 0.45 * paint.b);
            if (mat == 8) { float gap = close ? smoothstep(0.30, 0.85, bump.b) : clamp(0.46 + (n2 - 0.5) * 0.5, 0.15, 0.8); color *= mix(0.03, 0.42, gap); slope += (noise.xy - 0.50196) * 0.55; metal *= mix(0.35, 0.92, gap); occlusion *= mix(1.0, bump.b, 0.9) * (sheet ? shape.b : 1.0); slope += fold * 0.55; rough = max(rough, mix(0.80, 0.56, gap)); }
            else { slope += (noise.xy - 0.50196) * 0.32; if (!close) rough = max(rough, 0.52); }
        } else {
            color = base * mean;
            rough += (bump.a - 0.75) * 0.25;
            occlusion *= mix(1.0, bump.b, 0.7);
            slope = fine * (mat == 5 ? 1.1 : 0.9) + fold * 0.6;
            if (tint == 8 && sheet) {
                float3 second = figureUnpack(la.w) * 1.7 + 0.035;
                float3 painted = mix(base, mix(second, float3(0.20, 0.18, 0.14), 0.25), tone.r) * (tone.g / 0.42);
                float3 bare = mat == 9 ? figureBase[9] * mean : painted * 0.7;
                color = mix(painted * mix(float3(1.0), mean, 0.35), bare, saturate(tone.b * (0.4 + 0.8 * lc.w)));
                rough = shape.a;
                occlusion *= shape.b;
            } else if (sheet) {
                color *= tone.rgb / 0.45;
                occlusion *= shape.b;
                rough = max(rough, shape.a);
            }
            color *= 0.80 + 0.40 * n1;
            color = mix(color, color * 1.35 + 0.008, wear * smoothstep(0.35, 0.7, n2) * (mat == 5 || mat == 9 ? 0.8 : 0.45));
        }
        color *= mix(0.26, 1.0, smoothstep(0.05, 0.80, occlusion));
        rough = mix(1.0, rough, smoothstep(0.10, 0.55, occlusion));
        figureWeather(color, rough, metal, height, n1, n2, occlusion, wet, mud * ld.x, max(blood, ld.y), ld.w, (1.0 - n1) * 0.62 + n2 * 0.38);
        FigureTexel o;
        o.color = max(color, 0.002);
        o.normal = n;
        o.rough = clamp(rough, 0.08, 1.0);
        o.metal = saturate(metal);
        o.occlusion = saturate(occlusion);
        o.through = through;
        return o;
    }

    static FigureTexel figureNear(float3 p, float3 n, float2 uv, float4 paint, float material, float4 la, float4 lb, float4 lc, float4 ld, float height, float wet, float mud, float blood,
        texture2d<float> colorMap, texture2d<float> shapeMap, texture2d_array<float> grainMap, texture2d_array<float> grainShape) {
        constexpr sampler s(filter::linear, mip_filter::linear, address::repeat);
        int mat = clamp(int(material + 0.5), 0, 15), tint = int(paint.a * 255.0 + 0.5);
        bool sheet = uv.x < 1.5;
        float3 px = dfdx(p), py = dfdy(p);
        float2 ux = dfdx(uv), uy = dfdy(uv);
        n = normalize(n);
        float4 tone = float4(0.45, 0.45, 0.45, 1.0), shape = float4(0.50196, 0.50196, 1.0, 0.0);
        if (sheet) {
            float2 at = figurePlace(uv, mat, tint, lb.w);
            tone = colorMap.sample(s, at, gradient2d(ux, uy));
            shape = shapeMap.sample(s, at, gradient2d(ux, uy));
        }
        float metres = sheet ? (mat == 0 ? (uv.y < 0.291 ? 3.2 : 1.6) : mat == 2 ? 1.4 : 5.389) : 1.0;
        float2 m = sheet ? uv * metres : uv - 2.0, mx = ux * metres, my = uy * metres;
        float2 drift = float2(ld.z * 7.31, ld.z * 3.77);
        float3 mean = float3(1.0);
        float4 bump = float4(0.50196, 0.50196, 1.0, 0.5);
        int layer = figureLayer[mat];
        if (layer >= 0) {
            float k = figureScale[mat];
            mean = grainMap.sample(s, m * k + drift, uint(layer), gradient2d(mx * k, my * k)).rgb / 0.35;
            bump = grainShape.sample(s, m * k + drift, uint(layer), gradient2d(mx * k, my * k));
        }
        float4 noise = grainShape.sample(s, m * 1.7 + drift.yx, 9u, gradient2d(mx * 1.7, my * 1.7));
        float brim = 1.0;
        if (mat == 1) brim = fmod(lb.w, 1024.0) > 511.5 ? 0.88 : 1.0;
        else if (mat == 0 && sheet && uv.y < 0.291 && fmod(lb.w, 1024.0) > 511.5) brim = mix(0.66, 1.0, smoothstep(0.138, 0.205, uv.y));
        float2 slope;
        FigureTexel o = figureShade(mat, tint, sheet, true, n, paint, la, lb, lc, ld, height, wet, mud, blood, tone, shape, mean, bump, noise, brim, slope);
        o.normal = figureBend(n, px, py, mx, my, slope);
        return o;
    }

    static FigureTexel figureMid(float3 p, float3 n, float2 uv, float4 paint, float material, float4 la, float4 lb, float4 lc, float4 ld, float height, float wet, float mud, float blood,
        texture2d<float> colorMap, texture2d<float> shapeMap, texture2d_array<float> grainMap, texture2d_array<float> grainShape) {
        constexpr sampler s(filter::linear, mip_filter::linear, address::repeat);
        int mat = clamp(int(material + 0.5), 0, 15), tint = int(paint.a * 255.0 + 0.5);
        bool sheet = uv.x < 1.5;
        float3 px = dfdx(p), py = dfdy(p);
        float2 ux = dfdx(uv), uy = dfdy(uv);
        n = normalize(n);
        float4 tone = float4(0.45, 0.45, 0.45, 1.0), shape = float4(0.50196, 0.50196, 1.0, 0.0), noise = float4(0.50196, 0.50196, 0.5, 0.5);
        float2 at = figurePlace(uv, mat, tint, lb.w);
        if (sheet) shape = shapeMap.sample(s, at, gradient2d(ux, uy));
        if (sheet && (mat < 3 || tint == 8)) tone = colorMap.sample(s, at, gradient2d(ux, uy));
        else {
            float k = sheet ? 9.16 : 1.7;
            noise = grainShape.sample(s, uv * k + float2(ld.z * 3.77, ld.z * 7.31), 9u, gradient2d(ux * k, uy * k));
        }
        float4 bump = float4(0.50196, 0.50196, mat == 8 ? 0.62 : mat == 3 || mat == 4 || mat == 5 || mat == 6 ? 0.85 : 1.0, mat == 7 || mat == 8 || mat == 12 || mat == 13 ? 0.46 : 0.75);
        float brim = 1.0;
        if (mat == 1) brim = fmod(lb.w, 1024.0) > 511.5 ? 0.88 : 1.0;
        else if (mat == 0 && sheet && uv.y < 0.291 && fmod(lb.w, 1024.0) > 511.5) brim = mix(0.66, 1.0, smoothstep(0.138, 0.205, uv.y));
        float2 slope;
        FigureTexel o = figureShade(mat, tint, sheet, false, n, paint, la, lb, lc, ld, height, wet, mud, blood, tone, shape, float3(1.0), bump, noise, brim, slope);
        o.normal = figureBend(n, px, py, ux, uy, slope);
        return o;
    }

    static FigureTexel figureFar(float3 n, float4 paint, float material, float4 la, float4 lb, float4 lc, float4 ld, float height, float wet, float mud, float blood) {
        int mat = clamp(int(material + 0.5), 0, 15), tint = int(paint.a * 255.0 + 0.5);
        float3 color = figureTint(mat, tint, la, lb);
        float rough = figureRough[mat], metal = 0.0, occlusion = paint.g;
        if (mat == 7 || mat == 8 || mat == 12 || mat == 13) { metal = 0.86; color = mix(color, float3(0.10, 0.05, 0.025), 0.12) * (mat == 8 ? 0.24 : 0.88); rough = mat == 8 ? 0.72 : 0.60; metal = mat == 8 ? 0.70 : 0.86; }
        if (mat == 1) color = float3(0.06, 0.055, 0.05);
        if (mat == 0) { color *= fmod(lb.w, 1024.0) > 511.5 ? 0.80 : 0.86; if (fmod(lb.w, 2048.0) > 1023.5) color = mix(color, figureUnpack(la.y) * 0.8, smoothstep(0.3, 0.7, paint.r)); }
        if (mat == 15 || mat == 3 || mat == 4) color *= 0.92;
        if (tint == 8) {
            uint crest = uint(paint.b * 255.0 + 0.5), which = uint(fmod(lb.w, 512.0) / 64.0);
            float3 second = figureUnpack(la.w) * 1.7 + 0.035;
            if ((crest >> which) & 1u) color = mix(color, mix(second, float3(0.20, 0.18, 0.14), 0.25), 0.85);
            color = mix(color, mat == 9 ? figureBase[9] : color, 0.20) * 0.86;
        }
        float vary1 = 0.5 + 0.30 * sin(height * 11.0 + n.x * 3.1 + ld.z * 37.0) + 0.16 * sin(height * 23.0 - n.x * 5.0 + ld.z * 71.0), vary2 = 0.5 + 0.42 * sin(height * 17.0 + n.z * 4.3 + ld.z * 53.0);
        color *= 0.84 + 0.32 * vary1;
        if (metal > 0.5) rough = clamp(rough + 0.16 * (vary2 - 0.5), 0.45, 0.8);
        color *= mix(0.22, 1.08, smoothstep(0.05, 0.92, occlusion));
        float bloody = 0.0;
        figureWeather(color, rough, metal, height, vary1, vary2, occlusion, wet, mud * ld.x, bloody, ld.w, 0.0);
        FigureTexel o;
        o.color = max(color, 0.002);
        o.normal = normalize(n);
        o.rough = rough;
        o.metal = metal;
        o.occlusion = occlusion;
        o.through = tint == 8 || metal > 0.5 ? 0.0 : paint.b;
        return o;
    }
    """
}
