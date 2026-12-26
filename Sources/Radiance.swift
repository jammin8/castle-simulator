import Metal
import QuartzCore
import SceneKit
import simd

struct RadianceGrid: Codable {
    var origin: SIMD3<Float>
    var step: SIMD3<Float>
    var count: SIMD3<Int32>

    var cells: Int { Int(count.x) * Int(count.y) * Int(count.z) }
    var top: SIMD3<Float> { origin + step * SIMD3<Float>(count &- 1) }

    func text(_ name: String) -> String {
        """
        constant float3 \(name)Origin = float3(\(origin.x), \(origin.y), \(origin.z));
        constant float3 \(name)Step = float3(\(step.x), \(step.y), \(step.z));
        constant float3 \(name)Count = float3(\(count.x), \(count.y), \(count.z));

        """
    }
}

struct RadianceChange: Codable {
    var name: String
    var low: SIMD3<Int32>
    var count: SIMD3<Int32>
    var scale: [Float]
    var offset: Int

    var cells: Int { Int(count.x) * Int(count.y) * Int(count.z) }
}

struct RadianceFire: Codable {
    var place: SIMD3<Float>
    var power: Float
}

struct RadianceHeader: Codable {
    var near: RadianceGrid
    var far: RadianceGrid
    var tints: [SIMD3<Float>]
    var skyLevel: Float
    var fires: [RadianceFire]
    var changes: [RadianceChange]
    var samples: Int
}

final class Radiance {
    static let shared = Radiance()
    static let origin = SIMD2(Float(Site.west), Float(Site.north))
    static let span = SIMD2(Float(Site.east - Site.west), Float(Site.south - Site.north))
    static let contactWide = 912, contactDeep = 808
    static let contactLow: Float = -16, contactTall: Float = 128
    static let mapSize = 32
    static let aureole = LightScale.moonDiffusion

    let header: RadianceHeader?
    private(set) var near: MTLTexture?
    private(set) var far: MTLTexture?
    private(set) var state: MTLTexture?
    private(set) var contact: MTLTexture?
    private let data: Data
    private let start: Int
    private var maps: [String: SCNMaterialProperty] = [:]
    private var adopted = Set<ObjectIdentifier>()
    private var goals: [Float] = []
    private var levels: [Float] = []
    private var last: Double?
    private var opened = false
    private var lamps: [(light: SCNLight, base: CGFloat, slot: Int)] = []
    private var shares: [SIMD4<Float>] = []
    private var owners: [SIMD4<Int32>] = []
    private var moons: [SCNLight] = []
    private weak var scene: SCNScene?
    private var flash: SCNLight?
    private var shade: [SIMD2<UInt16>] = []
    private var touched: [MTLRegion] = []
    private var stale: [MTLRegion] = []

    static var skyLevel: Float {
        let tone = SkyCycle.horizon + SkyCycle.zenith
        return Float(simd_dot(tone, SIMD3(0.2126, 0.7152, 0.0722)))
    }

    var active: Bool { header != nil && near != nil }
    var bytes: Int { [near, far, state, contact].compactMap { $0?.allocatedSize }.reduce(0, +) }

    convenience init() {
        self.init(url: Radiance.locate())
    }

    init(url: URL?, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let url, let device, let file = try? Data(contentsOf: url, options: .alwaysMapped), file.count > 8,
              file.prefix(4) == Data("VRAD".utf8) else {
            header = nil
            data = Data()
            start = 0
            return
        }
        data = file
        let length = Int(file.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        start = 8 + length
        header = try? JSONDecoder().decode(RadianceHeader.self, from: file.subdata(in: 8..<start))
        guard let header else { return }
        goals = header.changes.map { _ in 0 }
        levels = goals
        near = Self.volume(device, header.near)
        far = Self.volume(device, header.far)
        let line = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Self.mapSize, height: Self.mapSize + 1, mipmapped: false)
        line.storageMode = .shared
        state = device.makeTexture(descriptor: line)
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Unorm, width: Self.contactWide, height: Self.contactDeep, mipmapped: false)
        plan.storageMode = .shared
        contact = device.makeTexture(descriptor: plan)
        shade = [SIMD2<UInt16>](repeating: .zero, count: Self.contactWide * Self.contactDeep)
        contact?.replace(region: MTLRegionMake2D(0, 0, Self.contactWide, Self.contactDeep), mipmapLevel: 0, withBytes: shade, bytesPerRow: Self.contactWide * 4)
        for j in 0..<Self.mapSize {
            for i in 0..<Self.mapSize {
                let p = Self.origin + Self.span * (SIMD2(Float(i), Float(j)) + 0.5) / Float(Self.mapSize)
                let near = header.fires.indices.map { ($0, 1 / pow(1 + simd_distance(p, SIMD2(header.fires[$0].place.x, header.fires[$0].place.z)), 4)) }.sorted { $0.1 > $1.1 }.prefix(4)
                var w = SIMD4<Float>.zero, o = SIMD4<Int32>.zero
                for (k, item) in near.enumerated() { (o[k], w[k]) = (Int32(item.0), item.1) }
                shares.append(w.sum() > 0 ? w / w.sum() : .zero)
                owners.append(o)
            }
        }
        fill()
        tell(sky: 1, moon: 1, fires: header.fires.map { _ in 1 })
        for (name, texture) in [("radianceNear", near), ("radianceFar", far), ("radianceState", state), ("radianceContact", contact)] {
            maps[name] = SCNMaterialProperty(contents: texture!)
        }
    }

    static func locate() -> URL? {
        var places: [URL] = []
        if let path = ProcessInfo.processInfo.environment["VESPER_RADIANCE"] { places.append(URL(fileURLWithPath: path)) }
        if let resources = Bundle.main.resourceURL {
            places += [resources.appendingPathComponent("Radiance/vesper.rad"), resources.appendingPathComponent("Assets/Radiance/vesper.rad")]
        }
        for start in [Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent(), URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
            guard var at = start?.standardizedFileURL else { continue }
            while at.path != "/" {
                places.append(at.appendingPathComponent("Assets/Radiance/vesper.rad"))
                at.deleteLastPathComponent()
            }
        }
        return places.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func volume(_ device: MTLDevice, _ grid: RadianceGrid) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rgba16Float
        d.width = Int(grid.count.x)
        d.height = Int(grid.count.y) * 4
        d.depth = Int(grid.count.z)
        d.storageMode = .shared
        d.usage = .shaderRead
        return device.makeTexture(descriptor: d)
    }

    private func fill() {
        guard let header, let near, let far else { return }
        data.withUnsafeBytes { raw in
            var at = start
            for (grid, texture) in [(header.near, near), (header.far, far)] {
                let row = Int(grid.count.x) * 8, slice = row * Int(grid.count.y) * 4
                texture.replace(region: MTLRegionMake3D(0, 0, 0, texture.width, texture.height, texture.depth), mipmapLevel: 0, slice: 0, withBytes: raw.baseAddress! + at, bytesPerRow: row, bytesPerImage: slice)
                at += slice * Int(grid.count.z)
            }
        }
    }

    private func tell(sky: Float, moon: Float, fires: [Float]) {
        guard let header, let state else { return }
        let side = Self.mapSize
        var values = [SIMD4<Float16>](repeating: .zero, count: side * (side + 1))
        if !fires.isEmpty {
            for k in 0..<side * side {
                var level: Float = 0
                for n in 0..<4 { level += shares[k][n] * fires[Int(owners[k][n])] }
                values[k] = SIMD4<Float16>(SIMD4(header.tints[2] * level, 0))
            }
        }
        values[side * side] = SIMD4<Float16>(SIMD4(header.tints[0] * sky, 0))
        values[side * side + 1] = SIMD4<Float16>(SIMD4(header.tints[1] * moon, 0))
        state.replace(region: MTLRegionMake2D(0, 0, side, side + 1), mipmapLevel: 0, withBytes: values, bytesPerRow: side * 8)
    }

    func attach(_ scene: SCNScene) {
        guard let header, active else { return }
        light(scene.rootNode)
        lamps = []
        moons = []
        flash = nil
        self.scene = scene
        scene.rootNode.enumerateHierarchy { node, _ in
            guard let source = node.light else { return }
            if source.type == .directional, node.name?.hasPrefix("moon-") == true { moons.append(source) }
            if source.type == .directional, node.parent?.name == "storm" { flash = source }
            guard source.type == .omni else { return }
            let p = node.simdWorldPosition
            guard let k = header.fires.firstIndex(where: { simd_distance($0.place, p) < 0.5 }) else { return }
            lamps.append((source, CGFloat(header.fires[k].power) * .pi, k))
        }
    }

    func light(_ root: SCNNode) {
        guard active else { return }
        root.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            geometry.materials.forEach(light)
            geometry.levelsOfDetail?.forEach { $0.geometry?.materials.forEach(self.light) }
        }
    }

    func light(_ material: SCNMaterial) {
        guard active, let header, material.lightingModel != .constant, material.lightingModel != .shadowOnly,
              adopted.insert(ObjectIdentifier(material)).inserted else { return }
        var parts = material.shaderModifiers ?? [:]
        parts[.surface] = Self.merge(parts[.surface] ?? "", header, physical: material.lightingModel == .physicallyBased)
        material.shaderModifiers = parts
        for (name, map) in maps { material.setValue(map, forKey: name) }
    }

    func update(time: Double) {
        guard active else { return }
        let dt = min(0.1, max(0, time - (last ?? time)))
        last = time
        var fires = header?.fires.map { _ in Float(1) } ?? []
        for lamp in lamps { fires[lamp.slot] = Float(lamp.light.intensity / max(lamp.base, 1e-6)) }
        let bolt = Float((flash?.intensity ?? 0) / 1000)
        let full = LightScale.distantIntensity(LightScale.moonIlluminance * (1 - Self.aureole))
        let key = moons.isEmpty ? 1 : Float(moons.reduce(0) { $0 + $1.intensity } / full)
        let level = Self.skyLevel / max(header?.skyLevel ?? 0, 1e-4)
        tell(sky: level * Float(scene?.background.intensity ?? 1), moon: key + bolt * Float(1 / LightScale.moonIlluminance), fires: fires)
        for k in goals.indices where goals[k] != levels[k] {
            let next = min(goals[k], levels[k] + Float(dt / 1.4))
            blend(k, next - levels[k])
            levels[k] = next
        }
        guard let contact, !(touched.isEmpty && stale.isEmpty) else { return }
        shade.withUnsafeBufferPointer { cells in
            for r in stale + touched {
                contact.replace(region: r, mipmapLevel: 0, withBytes: cells.baseAddress! + r.origin.y * Self.contactWide + r.origin.x, bytesPerRow: Self.contactWide * 4)
            }
        }
        stale = []
    }

    @discardableResult func fall(_ name: String) -> Bool {
        guard let k = header?.changes.firstIndex(where: { $0.name == name }) else { return false }
        goals[k] = 1
        return true
    }

    func reset() {
        for k in goals.indices { goals[k] = 0 }
        if opened || levels.contains(where: { $0 > 0 }) { fill() }
        opened = false
        for k in levels.indices { levels[k] = 0 }
        clear()
    }

    func set(_ name: String, _ level: Float) {
        guard let k = header?.changes.firstIndex(where: { $0.name == name }) else { return }
        goals[k] = level
        blend(k, level - levels[k])
        levels[k] = level
    }

    private func blend(_ k: Int, _ amount: Float) {
        guard let header, let near, amount != 0 else { return }
        let change = header.changes[k]
        let wide = Int(change.count.x), tall = Int(change.count.y), deep = Int(change.count.z)
        var cells = [SIMD4<Float16>](repeating: .zero, count: wide * tall * deep)
        let rows = Int(header.near.count.y)
        data.withUnsafeBytes { raw in
            let source = (raw.baseAddress! + start + change.offset).assumingMemoryBound(to: Int8.self)
            for layer in 0..<4 {
                let region = MTLRegionMake3D(Int(change.low.x), Int(change.low.y) + layer * rows, Int(change.low.z), wide, tall, deep)
                near.getBytes(&cells, bytesPerRow: wide * 8, bytesPerImage: wide * tall * 8, from: region, mipmapLevel: 0, slice: 0)
                let from = layer * cells.count * 4, gain = change.scale[layer] * amount / 127
                for i in cells.indices {
                    let q = from + i * 4
                    let d = SIMD4(Float(source[q]), Float(source[q + 1]), Float(source[q + 2]), Float(source[q + 3]))
                    cells[i] = SIMD4<Float16>(SIMD4<Float>(cells[i]) + d * gain)
                }
                near.replace(region: region, mipmapLevel: 0, slice: 0, withBytes: cells, bytesPerRow: wide * 8, bytesPerImage: wide * tall * 8)
            }
        }
    }

    func open(x: Float, y: Float, z: Float, radius: Float, amount: Float = 0.8) {
        guard let grid = header?.near, let near else { return }
        let centre = SIMD3(x, y, z)
        let low = simd_clamp((centre - radius - grid.origin) / grid.step, .zero, SIMD3<Float>(grid.count &- 1))
        let high = simd_clamp((centre + radius - grid.origin) / grid.step, .zero, SIMD3<Float>(grid.count &- 1))
        let a = SIMD3<Int>(low.rounded(.down)), n = SIMD3<Int>(high.rounded(.up)) &- a &+ 1
        guard n.x > 1, n.y > 1, n.z > 1 else { return }
        var cells = [SIMD4<Float16>](repeating: .zero, count: n.x * n.y * n.z)
        for layer in 0..<4 {
            let region = MTLRegionMake3D(a.x, a.y + layer * Int(grid.count.y), a.z, n.x, n.y, n.z)
            near.getBytes(&cells, bytesPerRow: n.x * 8, bytesPerImage: n.x * n.y * 8, from: region, mipmapLevel: 0, slice: 0)
            for k in 0..<n.z {
                for i in 0..<n.x {
                    let above = SIMD4<Float>(cells[(k * n.y + n.y - 1) * n.x + i])
                    for j in 0..<n.y {
                        let p = grid.origin + grid.step * SIMD3(Float(a.x + i), Float(a.y + j), Float(a.z + k))
                        let w = amount * max(0, 1 - simd_length_squared(p - centre) / (radius * radius))
                        let q = (k * n.y + j) * n.x + i
                        cells[q] = SIMD4<Float16>(simd_mix(SIMD4<Float>(cells[q]), above, SIMD4(repeating: w)))
                    }
                }
            }
            near.replace(region: region, mipmapLevel: 0, slice: 0, withBytes: cells, bytesPerRow: n.x * 8, bytesPerImage: n.x * n.y * 8)
        }
        opened = true
    }

    func clear() {
        guard active else { return }
        shade.withUnsafeMutableBufferPointer { cells in
            for r in touched {
                for j in r.origin.y..<r.origin.y + r.size.height {
                    (cells.baseAddress! + j * Self.contactWide + r.origin.x).update(repeating: .zero, count: r.size.width)
                }
            }
        }
        stale += touched
        touched = []
    }

    private func press(_ dots: [SIMD2<Float>], y: Float, radius: Float, depth: Float) {
        guard active, let first = dots.first else { return }
        let scale = SIMD2(Float(Self.contactWide), Float(Self.contactDeep)) / Self.span
        let edge = SIMD2(Float(Self.contactWide), Float(Self.contactDeep)) - 1
        let base = UInt16(simd_clamp((y - Self.contactLow) / Self.contactTall, 0, 1) * 65535)
        let reach = scale * (radius * 2) + 1.5
        var low = (first - Self.origin) * scale, high = low
        shade.withUnsafeMutableBufferPointer { cells in
            for dot in dots {
                let p = (dot - Self.origin) * scale - 0.5
                let a = simd_clamp((p - reach).rounded(.up), .zero, edge), b = simd_clamp((p + reach).rounded(.down), .zero, edge)
                guard p.x > 2, p.y > 2, p.x < edge.x - 2, p.y < edge.y - 2 else { continue }
                low = simd_min(low, a)
                high = simd_max(high, b)
                for j in Int(a.y)...Int(b.y) {
                    for i in Int(a.x)...Int(b.x) {
                        let away = (SIMD2(Float(i), Float(j)) - p) / (scale * radius)
                        let fall = max(0, 1 - simd_length_squared(away) * 0.25)
                        let k = j * Self.contactWide + i
                        let old = Float(cells[k].x) / 65535
                        cells[k] = SIMD2(UInt16((1 - (1 - old) * (1 - depth * fall * fall)) * 65535), base)
                    }
                }
            }
        }
        low = simd_clamp(low, .zero, edge)
        high = simd_clamp(high, .zero, edge)
        touched.append(MTLRegionMake2D(Int(low.x), Int(low.y), Int(high.x) - Int(low.x) + 1, Int(high.y) - Int(low.y) + 1))
    }

    func press(x: Float, y: Float, z: Float, yaw: Float, width: Float, length: Float, depth: Float) {
        let c = cos(yaw), s = sin(yaw), r = max(0.35, min(width, length) * 0.5)
        let nx = max(1, Int(ceil(width / r))), nz = max(1, Int(ceil(length / r)))
        var dots: [SIMD2<Float>] = []
        for j in 0..<nz {
            for i in 0..<nx {
                let u = ((Float(i) + 0.5) / Float(nx) - 0.5) * width, v = ((Float(j) + 0.5) / Float(nz) - 0.5) * length
                dots.append(SIMD2(x + u * c + v * s, z - u * s + v * c))
            }
        }
        press(dots, y: y, radius: r, depth: depth)
    }

    func press(company place: SIMD3<Float>, yaw: Float, strength: Float) {
        let c = cos(yaw), s = sin(yaw), alive = Int(ceil(strength * 80))
        var dots: [SIMD2<Float>] = []
        for slot in 0..<80 where (slot * 37) % 80 < alive {
            let u = (Float(slot % 10) - 4.5) * 0.55, v = Float(slot / 10) * 0.58 - 1.95
            dots.append(SIMD2(place.x + u * c + v * s, place.z - u * s + v * c))
        }
        press(dots, y: place.y, radius: 0.3, depth: 0.42)
    }
}

extension Radiance {
    static let arguments = """
    texture3d<float> radianceNear;
    texture3d<float> radianceFar;
    texture2d<float> radianceState;
    texture2d<float> radianceContact;

    """

    static func library(_ header: RadianceHeader) -> String {
        header.near.text("radianceNear") + header.far.text("radianceFar") + """
        constexpr sampler radianceLinear(filter::linear, address::clamp_to_edge);
        struct RadianceLight { float3 irradiance; float3 bounce; float sight; float3 bent; };
        struct RadianceCells { float4 sky; float4 moon; float4 fire; float4 open; };
        static RadianceCells radianceFetch(texture3d<float> volume, float3 at, float3 size) {
            float3 q = clamp(at, float3(0.0), size - 1.0) + 0.5;
            float3 k = 1.0 / float3(size.x, size.y * 4.0, size.z);
            RadianceCells c;
            c.sky = volume.sample(radianceLinear, q * k, level(0.0));
            c.moon = volume.sample(radianceLinear, (q + float3(0.0, size.y, 0.0)) * k, level(0.0));
            c.fire = volume.sample(radianceLinear, (q + float3(0.0, size.y * 2.0, 0.0)) * k, level(0.0));
            c.open = volume.sample(radianceLinear, (q + float3(0.0, size.y * 3.0, 0.0)) * k, level(0.0));
            return c;
        }
        static float radianceLobe(float4 l, float3 n) {
            float size = length(l.yzw);
            float ratio = min(size / max(l.x, 1e-5), 0.98);
            float q = 0.5 + 0.5 * dot(l.yzw, n) / max(size, 1e-6);
            float a = (1.0 - ratio) / (1.0 + ratio);
            return l.x * (a + (1.0 - a) * (2.0 + 2.0 * ratio) * pow(max(q, 1e-4), 1.0 + 2.0 * ratio));
        }
        static float radianceBeam(float4 l, float3 d, float focus) { return max(l.x + focus * dot(l.yzw, d), 0.0); }
        static RadianceLight radianceGather(float3 p, float3 n, float3 g, float3 r, float rough, texture3d<float> nearVolume, texture3d<float> farVolume, texture2d<float> state, texture2d<float> contactMap) {
            float3 lift = p + g * 0.55;
            float3 inNear = (lift - radianceNearOrigin) / radianceNearStep;
            float3 room = min(inNear + 0.5, radianceNearCount - 0.5 - inNear);
            float blend = saturate(min(min(room.x, room.z), radianceNearCount.y - 1.0 - inNear.y) * 0.4);
            RadianceCells c;
            if (blend > 0.0) { c = radianceFetch(nearVolume, inNear, radianceNearCount); }
            if (blend < 1.0) {
                RadianceCells w = radianceFetch(farVolume, (p + g * 1.5 - radianceFarOrigin) / radianceFarStep, radianceFarCount);
                if (blend > 0.0) {
                    c.sky = mix(w.sky, c.sky, blend);
                    c.moon = mix(w.moon, c.moon, blend);
                    c.fire = mix(w.fire, c.fire, blend);
                    c.open = mix(w.open, c.open, blend);
                } else { c = w; }
            }
            float3 sky = state.read(uint2(0, \(mapSize))).rgb;
            float3 moon = state.read(uint2(1, \(mapSize))).rgb;
            float2 plan = (p.xz - float2(\(origin.x), \(origin.y))) / float2(\(span.x), \(span.y));
            float2 chart = clamp(plan * \(mapSize).0, 0.5, \(mapSize).0 - 0.5) / float2(\(mapSize).0, \(mapSize + 1).0);
            float3 fire = state.sample(radianceLinear, chart, level(0.0)).rgb;
            float2 mark = contactMap.sample(radianceLinear, plan, level(0.0)).rg;
            float press = mark.r * exp(-max(p.y - mark.g * \(contactTall) - (\(contactLow)), 0.0) * 1.1);
            press *= step(abs(plan.x - 0.5), 0.499) * step(abs(plan.y - 0.5), 0.499) * step(abs(p.y - mark.g * \(contactTall) - (\(contactLow))), 6.0);
            float keep = 1.0 - press;
            RadianceLight o;
            o.irradiance = (sky * radianceLobe(c.sky, n) + moon * radianceLobe(c.moon, n) + fire * radianceLobe(c.fire, n)) * keep;
            float focus = 3.0 - rough * rough;
            o.sight = saturate(radianceBeam(c.open, r, focus)) * keep;
            o.bounce = (moon * radianceBeam(c.moon, r, focus) + fire * radianceBeam(c.fire, r, focus)) * keep;
            o.bent = c.open.yzw;
            return o;
        }

        """
    }

    static func apply(physical: Bool) -> String {
        """

        {
            float3 radiancePlace = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
            float3 radianceNormal = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
            float3 radianceFlat = normalize((scn_frame.inverseViewTransform * float4(_surface.geometryNormal, 0.0)).xyz);
            float3 radianceMirror = normalize((scn_frame.inverseViewTransform * float4(reflect(-_surface.view, _surface.normal), 0.0)).xyz);
            RadianceLight radianceHere = radianceGather(radiancePlace, radianceNormal, radianceFlat, radianceMirror, \(physical ? "_surface.roughness" : "1.0"), radianceNear, radianceFar, radianceState, radianceContact);
        \(physical ? """
            _surface.selfIllumination = float4(radianceHere.irradiance * _surface.ambientOcclusion, 1.0);
            float radianceFacing = saturate(dot(_surface.normal, _surface.view));
            float4 radianceFit = _surface.roughness * float4(-1.0, -0.0275, -0.572, 0.022) + float4(1.0, 0.0425, 1.04, -0.04);
            float radianceEdge = min(radianceFit.x * radianceFit.x, exp2(-9.28 * radianceFacing)) * radianceFit.x + radianceFit.y;
            float2 radianceScale = float2(-1.04, 1.04) * radianceEdge + radianceFit.zw;
            float3 radianceGloss = mix(float3(0.04), _surface.diffuse.rgb, _surface.metalness) * radianceScale.x + radianceScale.y;
            _surface.emission.rgb += radianceHere.bounce * radianceGloss * _surface.ambientOcclusion;
            _surface.ambientOcclusion *= radianceHere.sight;
        """ : """
            _surface.selfIllumination = float4(radianceHere.irradiance, 1.0);
        """)
        }

        """
    }

    static func merge(_ old: String, _ header: RadianceHeader, physical: Bool) -> String {
        var body = old
        func open(_ mark: String, _ text: String) {
            if let at = body.range(of: "#pragma \(mark)") {
                body.insert(contentsOf: "\n" + text, at: at.upperBound)
            } else {
                body = "#pragma \(mark)\n" + text + body
            }
        }
        if !body.contains("#pragma body") { body = "#pragma body\n" + body }
        open("declaration", library(header))
        open("arguments", arguments)
        return body + apply(physical: physical)
    }
}
