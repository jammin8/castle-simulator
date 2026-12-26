import Foundation
import Metal
import SceneKit

enum Scan: String, CaseIterable, Sendable {
    case castle, ashlar, cliff, slate, mud, dirt, gravel, grass, moss, oak, steel, mail, leather, cloth, bark, snow, flagstone
    case scree, soil, turf, thatch, timber, beam, wool, hide, leaf

    var metres: Float {
        switch self {
        case .castle, .thatch: 2.5
        case .ashlar, .gravel, .grass, .oak, .bark, .snow, .steel, .soil, .turf: 2
        case .cliff: 4
        case .slate: 1.5
        case .mud: 1.3
        case .dirt: 2.07
        case .moss: 3
        case .mail: 0.35
        case .leather: 0.4
        case .cloth, .wool: 0.27
        case .flagstone, .scree: 1.8
        case .timber: 1.87
        case .beam, .hide: 0.5
        case .leaf: 0.3
        }
    }

    var tone: SIMD3<Float> {
        switch self {
        case .castle: [0.235, 0.222, 0.200]
        case .ashlar: [0.255, 0.240, 0.215]
        case .cliff: [0.165, 0.160, 0.152]
        case .slate: [0.095, 0.100, 0.108]
        case .mud: [0.078, 0.062, 0.046]
        case .dirt: [0.120, 0.096, 0.071]
        case .gravel: [0.150, 0.144, 0.135]
        case .grass: [0.072, 0.078, 0.036]
        case .moss: [0.112, 0.116, 0.078]
        case .oak: [0.115, 0.090, 0.068]
        case .steel: [0.270, 0.248, 0.222]
        case .mail: [0.380, 0.375, 0.365]
        case .leather: [0.075, 0.050, 0.034]
        case .cloth: [0.420, 0.420, 0.420]
        case .bark: [0.098, 0.080, 0.064]
        case .snow: [0.720, 0.745, 0.780]
        case .flagstone: [0.175, 0.162, 0.148]
        case .scree: [0.150, 0.145, 0.137]
        case .soil: [0.058, 0.043, 0.031]
        case .turf: [0.066, 0.076, 0.034]
        case .thatch: [0.128, 0.108, 0.081]
        case .timber: [0.290, 0.212, 0.138]
        case .beam: [0.135, 0.116, 0.096]
        case .wool: [0.400, 0.400, 0.400]
        case .hide: [0.125, 0.084, 0.055]
        case .leaf: [0.060, 0.098, 0.030]
        }
    }

    var metallic: Bool { self == .steel || self == .mail }

    var relief: Float {
        switch self {
        case .castle: 0.09
        case .cliff: 0.35
        case .mud, .ashlar, .flagstone, .bark, .moss, .soil, .thatch: 0.05
        case .scree: 0.08
        case .slate, .gravel, .dirt, .snow: 0.03
        case .grass, .turf: 0.04
        case .oak, .timber, .beam: 0.015
        case .steel, .mail, .leather, .cloth, .wool, .hide: 0.003
        case .leaf: 0.001
        }
    }
}

struct ScanMaps: @unchecked Sendable {
    let albedo: MTLTexture
    let normal: MTLTexture
    let packed: MTLTexture

    var bytes: Int { albedo.allocatedSize + normal.allocatedSize + (packed.parent ?? packed).allocatedSize }
}

final class Scans: @unchecked Sendable {
    static let shared = Scans()

    let device: MTLDevice?
    let folder: URL?
    private let queue = DispatchQueue(label: "vesper.scans", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var slots: [Scan: Slot] = [:]

    private final class Slot: @unchecked Sendable {
        let gate = DispatchGroup()
        var maps: ScanMaps?
        var done = false
    }

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice(), folder: URL? = Scans.locate()) {
        self.device = device
        self.folder = folder
    }

    static func locate() -> URL? {
        var places: [URL] = []
        if let path = ProcessInfo.processInfo.environment["VESPER_SCANS"] { places.append(URL(fileURLWithPath: path)) }
        if let resources = Bundle.main.resourceURL {
            places += [resources.appendingPathComponent("Scans"), resources.appendingPathComponent("Assets/Scans")]
        }
        for start in [Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(), URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
            guard var at = start?.standardizedFileURL else { continue }
            while at.path != "/" {
                places.append(at.appendingPathComponent("Assets/Scans"))
                at.deleteLastPathComponent()
            }
        }
        return places.first { folder in
            Scan.allCases.contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent("\($0.rawValue)-albedo.ktx").path) }
        }
    }

    private func slot(_ scan: Scan) -> Slot {
        lock.lock()
        defer { lock.unlock() }
        if let found = slots[scan] { return found }
        let made = Slot()
        slots[scan] = made
        made.gate.enter()
        queue.async { [self] in
            let maps = read(scan)
            lock.lock()
            made.maps = maps
            made.done = true
            lock.unlock()
            made.gate.leave()
        }
        return made
    }

    func prepare(_ scans: [Scan] = Scan.allCases, then: (@MainActor @Sendable () -> Void)? = nil) {
        let all = DispatchGroup()
        for scan in scans {
            all.enter()
            slot(scan).gate.notify(queue: queue) { all.leave() }
        }
        guard let then else { return }
        all.notify(queue: .main) { MainActor.assumeIsolated { then() } }
    }

    func maps(_ scan: Scan) -> ScanMaps? {
        let slot = slot(scan)
        slot.gate.wait()
        return slot.maps
    }

    func ready(_ scan: Scan) -> ScanMaps? {
        let slot = slot(scan)
        lock.lock()
        defer { lock.unlock() }
        return slot.done ? slot.maps : nil
    }

    func has(_ scans: Scan...) -> Bool { scans.allSatisfy { maps($0) != nil } }

    var bytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return slots.values.reduce(0) { $0 + ($1.maps?.bytes ?? 0) }
    }

    private func read(_ scan: Scan) -> ScanMaps? {
        guard let albedo = texture(scan, "albedo", true), let normal = texture(scan, "normal", false), let packed = texture(scan, "packed", false) else { return nil }
        guard !scan.metallic, scan != .leaf else { return ScanMaps(albedo: albedo, normal: normal, packed: packed) }
        let swizzle = MTLTextureSwizzleChannels(red: .red, green: .green, blue: .blue, alpha: .zero)
        let plain = packed.makeTextureView(pixelFormat: packed.pixelFormat, textureType: .type2D, levels: 0..<packed.mipmapLevelCount, slices: 0..<1, swizzle: swizzle)
        return ScanMaps(albedo: albedo, normal: normal, packed: plain ?? packed)
    }

    private func texture(_ scan: Scan, _ part: String, _ color: Bool) -> MTLTexture? {
        guard let device, device.supportsFamily(.apple2), let folder,
              let data = try? Data(contentsOf: folder.appendingPathComponent("\(scan.rawValue)-\(part).ktx"), options: .alwaysMapped) else { return nil }
        let magic: [UInt8] = [0xAB, 0x4B, 0x54, 0x58, 0x20, 0x31, 0x31, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]
        guard data.count > 64, data.prefix(12).elementsEqual(magic) else { return nil }
        func word(_ at: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) } }
        guard word(12) == 0x04030201 else { return nil }
        let kind = word(28), wide = word(36), tall = word(40), levels = word(56), extra = word(60)
        let blocks: [Int: (Int, MTLPixelFormat, MTLPixelFormat)] = [
            0x0: (4, .astc_4x4_ldr, .astc_4x4_srgb), 0x2: (5, .astc_5x5_ldr, .astc_5x5_srgb),
            0x4: (6, .astc_6x6_ldr, .astc_6x6_srgb), 0x7: (8, .astc_8x8_ldr, .astc_8x8_srgb)
        ]
        guard kind >= 0x93B0, kind <= 0x93DD, let (side, plain, encoded) = blocks[kind & 0xF],
              (1...8192).contains(wide), (1...8192).contains(tall), (1...14).contains(levels), max(wide, tall) >> (levels - 1) >= 1, extra < data.count else { return nil }
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: color ? encoded : plain, width: wide, height: tall, mipmapped: levels > 1)
        plan.mipmapLevelCount = levels
        plan.usage = .shaderRead
        plan.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: plan) else { return nil }
        texture.label = "scan \(scan.rawValue) \(part)"
        var at = 64 + extra
        for level in 0..<levels {
            guard at + 4 <= data.count else { return nil }
            let size = word(at)
            at += 4
            let w = max(1, wide >> level), h = max(1, tall >> level)
            let row = (w + side - 1) / side * 16
            guard size == row * ((h + side - 1) / side), at + size <= data.count else { return nil }
            data.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level, withBytes: $0.baseAddress! + at, bytesPerRow: row) }
            at += (size + 3) & ~3
        }
        return texture
    }

    @discardableResult
    func dress(_ material: SCNMaterial, _ scan: Scan, unit: Float = 1, flip: Bool = true, tint: Bool = false) -> Bool {
        guard let maps = maps(scan) else { return false }
        let scale = CGFloat(unit / scan.metres)
        func set(_ property: SCNMaterialProperty, _ texture: MTLTexture, _ part: SCNColorMask) {
            property.contents = texture
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.minificationFilter = .linear
            property.magnificationFilter = .linear
            property.mipFilter = .linear
            property.maxAnisotropy = 8
            property.textureComponents = part
            property.contentsTransform = SCNMatrix4MakeScale(scale, flip ? -scale : scale, 1)
        }
        material.lightingModel = .physicallyBased
        if !tint { set(material.diffuse, maps.albedo, .all) }
        set(material.normal, maps.normal, .all)
        set(material.roughness, maps.packed, .red)
        set(material.ambientOcclusion, maps.packed, .green)
        if scan.metallic { set(material.metalness, maps.packed, .alpha) } else { material.metalness.contents = 0.0 }
        return true
    }

    @discardableResult
    func bind(_ material: SCNMaterial, _ scans: [Scan]) -> Bool {
        let found = scans.compactMap { scan in maps(scan).map { (scan, $0) } }
        guard found.count == scans.count else { return false }
        for (scan, maps) in found {
            for (part, texture) in [("Albedo", maps.albedo), ("Normal", maps.normal), ("Packed", maps.packed)] {
                let property = SCNMaterialProperty(contents: texture)
                property.wrapS = .repeat
                property.wrapT = .repeat
                property.mipFilter = .linear
                material.setValue(property, forKey: scan.rawValue + part)
            }
        }
        return true
    }

    static func arguments(_ scans: [Scan]) -> String {
        scans.flatMap { scan in ["Albedo", "Normal", "Packed"].map { "texture2d<float> \(scan.rawValue)\($0);" } }.joined(separator: "\n")
    }

    static func maps(_ scan: Scan) -> String { "\(scan.rawValue)Albedo, \(scan.rawValue)Normal, \(scan.rawValue)Packed" }

    static let fetches: [String: ClosedRange<Int>] = [
        "scanRead": 3...3, "scanVaried": 3...6, "scanTurned": 3...9, "scanTriplanar": 3...9, "scanBiplanar": 3...12
    ]

    static let shader = """
    constexpr sampler scanSampler(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));

    struct ScanTexel {
        float3 color;
        float3 normal;
        float rough;
        float occlusion;
        float height;
        float metal;
    };

    static float2 scanHash(float2 p) {
        float3 q = fract(p.xyx * float3(0.1031, 0.1030, 0.0973));
        q += dot(q, q.yzx + 33.33);
        return fract((q.xx + q.yz) * q.zy);
    }

    static float scanNoise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(scanHash(i).x, scanHash(i + float2(1, 0)).x, f.x), mix(scanHash(i + float2(0, 1)).x, scanHash(i + 1.0).x, f.x), f.y);
    }

    static ScanTexel scanRead(texture2d<float> albedo, texture2d<float> normal, texture2d<float> packed, float2 uv, float2 dx, float2 dy) {
        float2 at = float2(uv.x, -uv.y);
        gradient2d slope(float2(dx.x, -dx.y), float2(dy.x, -dy.y));
        float4 p = packed.sample(scanSampler, at, slope);
        ScanTexel s;
        s.color = albedo.sample(scanSampler, at, slope).rgb;
        s.normal = normal.sample(scanSampler, at, slope).xyz * 2.0 - 1.0;
        float span = clamp(length(s.normal), 0.5, 1.0);
        float spread = 2.0 * (1.0 - span * span) / (span * (3.0 - span * span));
        float gloss = max(p.r * p.r, 0.0025);
        s.rough = sqrt(sqrt(saturate(gloss * gloss + clamp(spread - 0.02, 0.0, 0.4))));
        s.occlusion = p.g;
        s.height = p.b;
        s.metal = p.a;
        return s;
    }

    static ScanTexel scanLerp(ScanTexel a, ScanTexel b, float t) {
        a.color = mix(a.color, b.color, t);
        a.normal = mix(a.normal, b.normal, t);
        a.rough = mix(a.rough, b.rough, t);
        a.occlusion = mix(a.occlusion, b.occlusion, t);
        a.height = mix(a.height, b.height, t);
        a.metal = mix(a.metal, b.metal, t);
        return a;
    }

    static float scanEdge(float a, float b, float t, float bite) {
        return saturate(0.5 + 0.5 * ((t * 2.0 - 1.0) * (1.0 + bite) + (b - a) * bite) / 0.35);
    }

    static ScanTexel scanMix(ScanTexel a, ScanTexel b, float t, float bite) {
        return scanLerp(a, b, scanEdge(a.height, b.height, t, bite));
    }

    static ScanTexel scanVaried(texture2d<float> albedo, texture2d<float> normal, texture2d<float> packed, float2 uv, float2 dx, float2 dy, float patchSize, float2 jump) {
        float k = (scanNoise(uv / patchSize) * 0.7 + scanNoise(uv / patchSize * 2.3 + 17.0) * 0.3) * 8.0;
        float i = floor(k), t = smoothstep(0.35, 0.65, k - i);
        float2 a = scanHash(float2(i, 3.7)) * jump, b = scanHash(float2(i + 1.0, 3.7)) * jump;
        if (t <= 0.0) return scanRead(albedo, normal, packed, uv + a, dx, dy);
        if (t >= 1.0) return scanRead(albedo, normal, packed, uv + b, dx, dy);
        return scanMix(scanRead(albedo, normal, packed, uv + a, dx, dy), scanRead(albedo, normal, packed, uv + b, dx, dy), t, 1.0);
    }

    static ScanTexel scanTurned(texture2d<float> albedo, texture2d<float> normal, texture2d<float> packed, float2 uv, float2 dx, float2 dy, float cell) {
        float2 st = uv / cell;
        st = float2(st.x - 0.57735027 * st.y, 1.15470054 * st.y);
        float2 base = floor(st), f = fract(st);
        float z = 1.0 - f.x - f.y;
        float s = step(0.0, -z), d = 2.0 * s - 1.0;
        float3 w = float3(-z * d, s - f.y * d, s - f.x * d);
        float2 corner[3] = { base + s, base + float2(s, 1.0 - s), base + float2(1.0 - s, s) };
        w = pow(max(w, 0.0), 4.0);
        w /= w.x + w.y + w.z;
        ScanTexel sum;
        sum.color = 0.0; sum.normal = 0.0; sum.rough = 0.0; sum.occlusion = 0.0; sum.height = 0.0; sum.metal = 0.0;
        float total = 0.0;
        for (int i = 0; i < 3; ++i) {
            if (w[i] < 0.02) continue;
            float2 seed = scanHash(corner[i] + 11.3);
            float angle = seed.x * 6.2831853;
            float c = cos(angle), n = sin(angle);
            float2x2 turn = float2x2(float2(c, n), float2(-n, c));
            ScanTexel one = scanRead(albedo, normal, packed, turn * uv + scanHash(corner[i] + 47.1), turn * dx, turn * dy);
            one.normal.xy = one.normal.xy * turn;
            float share = w[i] * (0.15 + one.height);
            sum.color += one.color * share;
            sum.normal += one.normal * share;
            sum.rough += one.rough * share;
            sum.occlusion += one.occlusion * share;
            sum.height += one.height * share;
            sum.metal += one.metal * share;
            total += share;
        }
        float keep = 1.0 / max(total, 1e-4);
        sum.color *= keep; sum.normal *= keep; sum.rough *= keep; sum.occlusion *= keep; sum.height *= keep; sum.metal *= keep;
        return sum;
    }

    static ScanTexel scanTriplanar(texture2d<float> albedo, texture2d<float> normal, texture2d<float> packed, float3 at, float3 dx, float3 dy, float3 facing, float strength) {
        float3 w = pow(abs(facing), 6.0);
        w /= w.x + w.y + w.z;
        w = max(w - 0.06, 0.0);
        ScanTexel sum;
        sum.color = 0.0; sum.normal = 0.0; sum.rough = 0.0; sum.occlusion = 0.0; sum.height = 0.0; sum.metal = 0.0;
        float total = 0.0;
        for (int i = 0; i < 3; ++i) {
            if (w[i] <= 0.0) continue;
            float2 uv = i == 0 ? at.zy : i == 1 ? at.xz : at.xy;
            float2 ux = i == 0 ? dx.zy : i == 1 ? dx.xz : dx.xy;
            float2 uy = i == 0 ? dy.zy : i == 1 ? dy.xz : dy.xy;
            ScanTexel one = scanRead(albedo, normal, packed, uv + float(i) * 0.371, ux, uy);
            float2 lean = one.normal.xy * strength;
            float3 tilt = i == 0 ? float3(0.0, lean.y, lean.x) : i == 1 ? float3(lean.x, 0.0, lean.y) : float3(lean, 0.0);
            float share = w[i] * (0.25 + one.height);
            sum.color += one.color * share;
            sum.normal += (facing + tilt) * share;
            sum.rough += one.rough * share;
            sum.occlusion += one.occlusion * share;
            sum.height += one.height * share;
            sum.metal += one.metal * share;
            total += share;
        }
        float keep = 1.0 / max(total, 1e-4);
        sum.color *= keep; sum.rough *= keep; sum.occlusion *= keep; sum.height *= keep; sum.metal *= keep;
        sum.normal = normalize(sum.normal);
        return sum;
    }

    static ScanTexel scanWet(ScanTexel s, float wet, float pool, float3 level) {
        float porous = smoothstep(0.35, 0.95, s.rough) * (1.0 - s.metal);
        s.color *= mix(1.0, mix(0.92, 0.55, porous), wet);
        s.rough = mix(s.rough, clamp(s.rough * 0.45, 0.16, 0.5), wet);
        float flood = smoothstep(-0.07, 0.07, pool * 1.14 - 0.07 - s.height);
        s.color *= mix(1.0, 0.5, flood);
        s.rough = mix(s.rough, 0.07, flood);
        s.occlusion = mix(s.occlusion, 1.0, flood);
        s.normal = normalize(mix(s.normal, level, flood * 0.97));
        return s;
    }

    static ScanTexel scanBiplanar(texture2d<float> albedo, texture2d<float> normal, texture2d<float> packed, float3 at, float3 dx, float3 dy, float3 facing, float strength, float patchSize) {
        float3 w = pow(abs(facing), 5.0);
        int least = w.x < w.y ? (w.x < w.z ? 0 : 2) : (w.y < w.z ? 1 : 2);
        w = max(w / (w.x + w.y + w.z) - 0.1, 0.0);
        w[least] = 0.0;
        ScanTexel sum;
        sum.color = 0.0; sum.normal = 0.0; sum.rough = 0.0; sum.occlusion = 0.0; sum.height = 0.0; sum.metal = 0.0;
        float total = 0.0;
        for (int i = 0; i < 3; ++i) {
            if (w[i] <= 0.0) continue;
            float2 uv = i == 0 ? at.zy : i == 1 ? at.xz : at.xy;
            float2 ux = i == 0 ? dx.zy : i == 1 ? dx.xz : dx.xy;
            float2 uy = i == 0 ? dy.zy : i == 1 ? dy.xz : dy.xy;
            ScanTexel one = scanVaried(albedo, normal, packed, uv + float(i) * 0.371, ux, uy, patchSize, float2(1.0));
            float2 lean = one.normal.xy * strength;
            float3 tilt = i == 0 ? float3(0.0, lean.y, lean.x) : i == 1 ? float3(lean.x, 0.0, lean.y) : float3(lean, 0.0);
            float share = w[i] * (0.1 + one.height * one.height);
            sum.color += one.color * share;
            sum.normal += (facing + tilt) * share;
            sum.rough += one.rough * share;
            sum.occlusion += one.occlusion * share;
            sum.height += one.height * share;
            sum.metal += one.metal * share;
            total += share;
        }
        float keep = 1.0 / max(total, 1e-5);
        sum.color *= keep; sum.rough *= keep; sum.occlusion *= keep; sum.height *= keep; sum.metal *= keep;
        sum.normal = normalize(sum.normal + facing * 1e-4);
        return sum;
    }

    static float scanBroad(float3 world) {
        float2 p = world.xz + world.y * float2(0.73, -0.61);
        return scanNoise(p * 0.13) * 0.45 + scanNoise(p * 0.41 + 9.1) * 0.33 + scanNoise(p * 1.7 + 31.7) * 0.22;
    }

    static float3 scanDrift(float3 color, float3 world, float amount) {
        float a = scanBroad(world) - 0.5, b = scanNoise(world.xz * 0.21 + world.y * 0.17 + 71.3) - 0.5;
        return color * max(1.0 + amount * (a * 0.9 + float3(0.12, 0.0, -0.14) * b), 0.2);
    }

    static float scanCrevice(ScanTexel s) {
        return saturate((1.0 - s.height) * 0.6 + (1.0 - s.occlusion) * 0.9 - 0.15);
    }

    static float scanMossAmount(float3 world, float3 facing, float crevice, float damp) {
        float want = smoothstep(-0.3, 0.8, facing.y) * 0.5 + crevice * 0.45 + damp * 0.6 - 0.62;
        return damp <= 0.0 ? 0.0 : smoothstep(0.0, 0.4, want + (scanBroad(world) - 0.5) * 1.3);
    }

    static float scanDirtAmount(float3 world, float3 facing, float crevice, float above) {
        float splash = exp(-max(above, 0.0) * 1.5) * (0.6 + 0.8 * scanNoise(world.xz * 2.3 + world.y));
        float ledge = smoothstep(0.55, 0.95, facing.y) * 0.35;
        return saturate(splash + ledge + crevice * 0.45 + (scanBroad(world) - 0.5) * 0.5);
    }

    static float scanStreak(float along, float up, float below) {
        float line = scanNoise(float2(along * 7.0, up * 0.35)) * 0.6 + scanNoise(float2(along * 23.0 + 5.0, up * 0.8)) * 0.4;
        return below < 0.0 ? 0.0 : smoothstep(0.52, 0.8, line) * exp(-below * 0.45);
    }

    static float scanSootAmount(float3 world, float3 flame, float radius) {
        float3 d = world - flame;
        float rise = max(d.y, 0.0), wide = radius * (1.0 + 0.3 * rise / radius);
        float side = dot(d.xz, d.xz) / (wide * wide);
        float under = smoothstep(-radius, 0.0, d.y);
        return saturate(exp(-side) * exp(-rise / (radius * 7.0)) * under * (0.75 + 0.5 * scanNoise(world.xz * 3.0 + world.y * float2(0.9, 1.3))));
    }

    static ScanTexel scanCoat(ScanTexel s, float3 color, float rough, float amount, float fill) {
        float t = smoothstep(0.0, 0.35, amount * 1.35 - mix(0.5, s.height, fill));
        s.color = mix(s.color, color, t);
        s.rough = mix(s.rough, rough, t);
        s.metal *= 1.0 - t;
        s.normal.xy *= 1.0 - 0.5 * t * fill;
        return s;
    }

    static ScanTexel scanDirt(ScanTexel s, float3 color, float amount) {
        s.color *= mix(float3(1.0), float3(0.8, 0.76, 0.7), amount * 0.6);
        return scanCoat(s, color, 0.93, amount * 0.85, 1.0);
    }

    static ScanTexel scanMoss(ScanTexel s, ScanTexel moss, float amount) {
        return scanMix(s, moss, amount, 1.0);
    }

    static ScanTexel scanSoot(ScanTexel s, float amount) {
        s.color = mix(s.color, s.color * 0.1 + 0.004, amount);
        s.rough = mix(s.rough, 0.92, amount * 0.8);
        s.metal *= 1.0 - amount * 0.85;
        return s;
    }

    static ScanTexel scanWorn(ScanTexel s, float edge, float3 bare) {
        float t = saturate(edge * (0.4 + 1.2 * s.height));
        s.color = mix(s.color, bare, t * 0.7);
        s.rough = mix(s.rough, s.rough * 0.78, t);
        return s;
    }

    static ScanTexel scanForged(ScanTexel s, float2 metres, float rust) {
        float fade = saturate(1.5 - max(fwidth(metres.x), fwidth(metres.y)) * 90.0);
        float2 lean = 0.0;
        for (int k = 0; k < 2 && fade > 0.0; ++k) {
            float2 p = metres * (k == 0 ? 17.0 : 29.0) + float(k) * 7.7, cell = floor(p);
            for (int j = -1; j <= 1; ++j) {
                for (int i = -1; i <= 1; ++i) {
                    float2 c = cell + float2(i, j), h = scanHash(c + 3.1);
                    float2 d = p - c - h;
                    float size = 0.35 + 0.4 * h.y;
                    lean += d * exp(-dot(d, d) / (size * size)) * (h.x - 0.15);
                }
            }
        }
        float flake = scanNoise(metres * 90.0) * 0.6 + scanNoise(metres * 260.0) * 0.4;
        float worn = smoothstep(0.55, 0.85, s.metal) * (1.0 - rust);
        float red = smoothstep(0.0, 0.4, rust * 1.3 - 0.55 + (scanNoise(metres * 5.0) * 0.6 + scanNoise(metres * 21.0) * 0.4 - s.metal * 0.3) * 0.7 * step(0.001, rust));
        float3 scale = float3(0.052, 0.05, 0.05) * (0.7 + 0.6 * flake);
        s.color = mix(mix(scale, float3(0.33, 0.32, 0.31), worn * 0.55), s.color * float3(0.62, 0.42, 0.3), red);
        s.metal = mix(mix(0.35, 0.95, worn), 0.05, red);
        s.rough = mix(mix(0.6 + 0.2 * (flake - 0.5), 0.42, worn), 0.9, red);
        s.normal = normalize(float3(s.normal.xy * 0.5 + lean * 0.3 * fade, max(s.normal.z, 0.3)));
        return s;
    }

    static float scanPool(float3 world, float3 facing, float soaked) {
        float flatness = smoothstep(0.94, 0.995, facing.y);
        float dip = scanNoise(world.xz * 0.35 + 4.0) * 0.6 + scanNoise(world.xz * 1.1 + 19.0) * 0.4;
        return flatness * smoothstep(1.03 - 0.42 * soaked, 1.2 - 0.42 * soaked, 1.0 - dip) * saturate(soaked * 4.0);
    }

    static ScanTexel scanRain(ScanTexel s, float3 world, float3 facing, float soaked, float3 level) {
        float lean = smoothstep(-0.35, 0.5, facing.y);
        float run = scanNoise(float2((world.x + world.z) * 5.0, world.y * 0.4));
        float wet = saturate(soaked * mix(0.25 + 0.9 * run, 1.1, lean));
        return scanWet(s, wet * smoothstep(-0.7, -0.1, facing.y), scanPool(world, facing, soaked), level);
    }

    static float scanCut(float opacity) {
        return saturate((opacity - 0.5) / max(fwidth(opacity), 1e-4) + 0.5);
    }

    static float3 scanThrough(float3 color, float3 facing, float3 toLight, float3 toEye, float thickness) {
        float3 seen = dot(facing, toEye) < 0.0 ? -facing : facing;
        float behind = saturate(-dot(seen, toLight));
        float3 glass = min(sqrt(max(color, 0.0)) * float3(0.8, 1.0, 0.35), 0.45 * (1.0 - saturate(color)));
        return glass * behind * exp(-3.0 * max(thickness, 0.0));
    }

    static float3 scanNormal(float3 position, float3 facing, float2 uv, float3 lean, float strength) {
        float3 px = dfdx(position), py = dfdy(position);
        float2 ux = dfdx(uv), uy = dfdy(uv);
        float3 a = cross(py, facing), b = cross(facing, px);
        float turn = dot(px, a) < 0.0 ? -1.0 : 1.0;
        float3 t = (a * ux.x + b * uy.x) * turn, v = (a * ux.y + b * uy.y) * turn;
        float keep = rsqrt(max(max(dot(t, t), dot(v, v)), 1e-20));
        return normalize((t * lean.x + v * lean.y) * keep * strength + facing * max(lean.z, 0.05));
    }
    """
}
