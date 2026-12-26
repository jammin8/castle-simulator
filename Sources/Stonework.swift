import AppKit
import Metal
import SceneKit
import simd

enum StoneKind: String, CaseIterable, Sendable { case rampart, dressed, paving, slate, timber, window }

struct StoneFlame: Equatable, Sendable {
    var place: SIMD3<Float>
    var candela: Float
    var soot: Float = 1
}

final class Stonework {
    static let shared = Stonework()
    static let cells = 128, most = 200
    static let lightMask = 1 << 9
    static let flameReach: Float = 11

    private var made: [StoneKind: SCNMaterial] = [:]
    private let grid: MTLTexture?
    private let table: MTLTexture?

    var wetness: Double = 0.4 {
        didSet {
            wetness = min(1, max(0, wetness))
            guard abs(wetness - oldValue) > 0.002 else { return }
            for m in made.values { m.setValue(NSNumber(value: Float(wetness)), forKey: "stoneWet") }
        }
    }

    var flames: [StoneFlame] = [] { didSet { if flames != oldValue { chart() } } }

    init(device: MTLDevice? = Scans.shared.device) {
        func plane(_ format: MTLPixelFormat, _ wide: Int, _ tall: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: tall, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            return device?.makeTexture(descriptor: d)
        }
        grid = plane(.rgba8Unorm, Self.cells, Self.cells)
        table = plane(.rgba32Float, Self.most + 1, 2)
        chart()
    }

    private func chart() {
        guard let grid, let table else { return }
        let lit = Array(flames.prefix(Self.most))
        var rows = [SIMD4<Float>](repeating: .zero, count: (Self.most + 1) * 2)
        for (i, f) in lit.enumerated() {
            rows[i + 1] = SIMD4(f.place, Float(LightScale.atOneMetre(Double(f.candela))))
            rows[Self.most + 1 + i + 1] = SIMD4(f.soot, Float(i) * 1.7, 0, 0)
        }
        rows.withUnsafeBytes { table.replace(region: MTLRegionMake2D(0, 0, Self.most + 1, 2), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: (Self.most + 1) * 16) }
        let low = SIMD2(Float(Site.west), Float(Site.north)), span = SIMD2(Float(Site.east - Site.west), Float(Site.south - Site.north))
        var marks = [SIMD4<UInt8>](repeating: .zero, count: Self.cells * Self.cells)
        for j in 0..<Self.cells {
            for i in 0..<Self.cells {
                let p = low + span * (SIMD2(Float(i), Float(j)) + 0.5) / Float(Self.cells)
                let near = lit.indices.map { ($0, simd_distance(p, SIMD2(lit[$0].place.x, lit[$0].place.z))) }.filter { $0.1 < Self.flameReach + 1.7 }.sorted { $0.1 < $1.1 }
                for (k, item) in near.prefix(4).enumerated() { marks[j * Self.cells + i][k] = UInt8(item.0 + 1) }
            }
        }
        marks.withUnsafeBytes { grid.replace(region: MTLRegionMake2D(0, 0, Self.cells, Self.cells), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: Self.cells * 4) }
    }

    func material(_ kind: StoneKind) -> SCNMaterial {
        if let found = made[kind] { return found }
        let m = SCNMaterial()
        m.name = "stonework-\(kind.rawValue)"
        made[kind] = m
        if kind == .window {
            m.lightingModel = .constant
            m.diffuse.contents = NSColor.black
            m.shaderModifiers = [.geometry: Self.carry, .surface: Self.window]
            return m
        }
        m.lightingModel = .physicallyBased
        m.metalness.contents = 0.0
        let scans = Self.scans(kind)
        guard let grid, let table, Scans.shared.bind(m, scans) else {
            let tone = scans[0].tone
            m.diffuse.contents = NSColor(cgColor: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!, components: [CGFloat(tone.x), CGFloat(tone.y), CGFloat(tone.z), 1])!)
            m.roughness.contents = 0.9
            return m
        }
        for (name, texture) in [("stoneGrid", grid), ("stoneTable", table)] { m.setValue(SCNMaterialProperty(contents: texture), forKey: name) }
        m.setValue(NSNumber(value: Float(wetness)), forKey: "stoneWet")
        m.shaderModifiers = [.geometry: Self.carry, .surface: Self.surface(kind)]
        return m
    }

    static func scans(_ kind: StoneKind) -> [Scan] {
        switch kind {
        case .rampart: [.castle, .ashlar]
        case .dressed: [.ashlar]
        case .paving: [.flagstone]
        case .slate: [.slate]
        case .timber: [.beam]
        case .window: []
        }
    }

    private static let varyings = """
    #pragma varyings
    float2 stoneAt;
    float2 stoneEnds;
    float4 stoneMark;
    float3 stoneWorld;
    """

    static let carry = """
    \(varyings)
    #pragma body
    out.stoneAt = _geometry.texcoords[0];
    out.stoneEnds = _geometry.texcoords[1];
    out.stoneMark = _geometry.color;
    out.stoneWorld = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;
    """

    private static let rects: [SIMD4<Float>] = [
        [98, 5, 230, 137], [331, 5, 212, 137], [545, 5, 249, 137],
        [30, 145, 165, 138], [199, 145, 264, 138], [465, 145, 124, 138], [593, 145, 133, 138],
        [13, 287, 251, 141], [265, 287, 135, 141], [402, 287, 311, 141],
        [666, 432, 251, 137], [219, 432, 305, 137], [526, 432, 135, 137],
        [4, 572, 126, 127], [132, 572, 230, 127], [364, 572, 85, 127], [452, 572, 250, 127]
    ]

    private static let library = """
    constant float4 stoneRects[\(rects.count)] = { \(rects.map { "float4(\($0.x / 700), \($0.y / 700), \($0.z / 700), \($0.w / 700))" }.joined(separator: ", ")) };

    struct StoneBlock { float2 id; float2 q; float2 size; };

    static float stoneLine(float i, float size, float seed, float play) {
        return (i + (scanHash(float2(i, seed)).x - 0.5) * play) * size;
    }

    static float3 stoneSpan(float x, float size, float seed, float play) {
        float i = floor(x / size);
        float lo = stoneLine(i, size, seed, play), hi = stoneLine(i + 1.0, size, seed, play);
        if (x < lo) { hi = lo; i -= 1.0; lo = stoneLine(i, size, seed, play); }
        else if (x >= hi) { lo = hi; i += 1.0; hi = stoneLine(i + 1.0, size, seed, play); }
        return float3(i, lo, hi);
    }

    static StoneBlock stoneLay(float2 p, float tall, float wide) {
        StoneBlock b;
        float3 row = stoneSpan(p.y, tall, 3.1, 0.62);
        float stretch = wide * mix(0.78, 1.3, scanHash(float2(row.x, 8.3)).x);
        float3 run = stoneSpan(p.x + scanHash(float2(row.x, 5.7)).x * 7.0, stretch, row.x * 1.37 + 11.0, 0.66);
        b.id = float2(run.x, row.x);
        b.size = float2(run.z - run.y, row.z - row.y);
        b.q = float2((p.x + scanHash(float2(row.x, 5.7)).x * 7.0 - run.y) / b.size.x, (p.y - row.y) / b.size.y);
        return b;
    }

    static float4 stoneFit(float2 id, float aspect) {
        float2 h = scanHash(id * 1.31 + 2.7);
        float best = 9.0;
        float4 r = stoneRects[0];
        for (int k = 0; k < 5; ++k) {
            int n = int(fract(h.x + float(k) * 0.381966) * \(rects.count).0) % \(rects.count);
            float off = abs(log(stoneRects[n].z / stoneRects[n].w / aspect));
            if (off < best) { best = off; r = stoneRects[n]; }
        }
        return r;
    }

    static float2 stoneSink(texture2d<float> packed, float2 at, float2 dx, float2 dy, float2 slide, float bend, float fade) {
        int steps = int(mix(12.0, 7.0, bend));
        float hop = 1.0 / float(steps), depth = 0.0, before = 0.0;
        float2 spot = at;
        for (int i = 0; i <= steps; ++i) {
            float2 s = at + slide * depth;
            float gap = 1.0 - packed.sample(scanSampler, float2(s.x, -s.y), gradient2d(float2(dx.x, -dx.y) * 2.0, float2(dy.x, -dy.y) * 2.0)).b;
            float over = depth - gap;
            if (over >= 0.0) {
                float t = over / max(over - before, 1e-4);
                return mix(at, mix(s, spot, saturate(t)), fade);
            }
            before = over;
            spot = s;
            depth += hop;
        }
        return mix(at, spot, fade);
    }

    static float3 stoneLean(float3 view, float3 position, float3 facing, float2 uv) {
        float3 px = dfdx(position), py = dfdy(position);
        float2 ux = dfdx(uv), uy = dfdy(uv);
        float3 a = cross(py, facing), b = cross(facing, px);
        float turn = dot(px, a) < 0.0 ? -1.0 : 1.0;
        float3 t = normalize((a * ux.x + b * uy.x) * turn + 1e-9), v = normalize((a * ux.y + b * uy.y) * turn + 1e-9);
        return float3(dot(view, t), dot(view, v), max(dot(view, facing), 0.22));
    }

    static ScanTexel stoneWeather(ScanTexel s, float3 world, float3 facing, float4 mark, float2 at, float wet, thread float &soaked) {
        float foot = mark.x, ledge = mark.y;
        float broad = scanBroad(world), grain = scanNoise(at * 6.3), fleck = scanNoise(at * 23.0 + 3.0);
        float deep = scanCrevice(s);
        s.color = scanDrift(s.color, world, 0.55);
        float upright = 1.0 - smoothstep(0.45, 0.85, abs(facing.y));
        float path = scanNoise(float2(at.x * 0.83 + 3.1 * scanNoise(at * float2(0.23, 0.11)), at.y * 0.09)) * 0.62 + scanNoise(float2(at.x * 2.9 + 1.3 * scanNoise(at * 0.7), at.y * 0.21 + 7.0)) * 0.38;
        float run = smoothstep(0.5, 0.78, path) * upright * exp(-max(ledge, 0.0) * mix(0.2, 0.75, scanNoise(float2(at.x * 0.6, 4.0))));
        float rise = foot + (broad - 0.5) * 1.6 + (grain - 0.5) * 0.35;
        float low = 1.0 - smoothstep(0.0, 1.7, rise);
        float north = saturate(0.5 - facing.z * 0.5);
        float damp = saturate(low * 0.95 + run * 0.55 + (north - 0.4) * 0.35 + (scanNoise(at * 0.19 + 40.0) - 0.62) * 0.8);
        s.color *= mix(float3(1.0), float3(0.50, 0.49, 0.46), saturate(run * (0.55 + 0.6 * grain) + smoothstep(0.55, 0.8, broad) * 0.32) * 0.85);
        s.color *= mix(float3(1.0), float3(0.60, 0.58, 0.52), low * (0.55 + 0.45 * deep));
        float splash = exp(-max(foot, 0.0) * 3.2) * (0.6 + 0.8 * grain);
        s = scanDirt(s, float3(0.060, 0.049, 0.036), saturate(splash + smoothstep(0.7, 0.98, facing.y) * 0.4));
        float bed = smoothstep(0.35, 0.95, facing.y) * 0.75 + damp * 0.55 + deep * 0.5 + (broad - 0.5) * 1.2 + (grain - 0.5) * 0.5;
        float moss = smoothstep(0.78, 1.25, bed);
        s = scanCoat(s, float3(0.052, 0.060, 0.026) * (0.55 + 0.9 * fleck), 0.96, moss * 0.8, 0.7);
        float scab = scanNoise(at * 2.1 + 60.0) * 0.55 + scanNoise(at * 7.9 + 20.0) * 0.45;
        float dry = 1.0 - smoothstep(0.35, 0.8, damp);
        float crust = smoothstep(0.62, 0.72, scab + (broad - 0.5) * 0.35 + (fleck - 0.5) * 0.12) * dry * (0.45 + 0.55 * s.height);
        float3 pale = mix(float3(0.29, 0.29, 0.255), float3(0.27, 0.215, 0.10), step(0.8, scanHash(floor(at * 0.7)).x) * 0.7);
        s.color = mix(s.color, pale * (0.7 + 0.6 * fleck), crust * 0.42);
        s.rough = mix(s.rough, 0.95, crust * 0.5);
        soaked = saturate(wet * (0.32 + 0.75 * damp + 0.35 * smoothstep(0.2, 0.8, facing.y)) * smoothstep(-0.8, -0.2, facing.y));
        return s;
    }

    static float3 stoneGlow(texture2d<float> grid, texture2d<float> table, float3 world, float3 facing, float3 flat_, float3 eye, thread ScanTexel &s, float open, float time) {
        float2 plan = (world.xz + flat_.xz * 0.6 - float2(\(Float(Site.west)), \(Float(Site.north)))) / float2(\(Float(Site.east - Site.west)), \(Float(Site.south - Site.north)));
        if (any(plan < 0.0) || any(plan >= 1.0)) return 0.0;
        uint4 near = uint4(grid.read(uint2(plan * \(cells).0)) * 255.0 + 0.5);
        float3 sum = 0.0;
        for (int k = 0; k < 4 && near[k] > 0u; ++k) {
            float4 lamp = table.read(uint2(near[k], 0)), more = table.read(uint2(near[k], 1));
            float3 to = lamp.xyz - world;
            float square = dot(to, to), far = sqrt(square);
            if (far > \(flameReach)) continue;
            float soot = more.x * scanSootAmount(world + float3(0.0, 0.0, 0.0), lamp.xyz - flat_ * dot(to, flat_), 0.34) * smoothstep(3.0, 0.8, abs(dot(to, flat_)));
            s = scanSoot(s, saturate(soot * 0.9));
            float beat = 0.93 + 0.05 * sin(time * 8.3 + more.y * 5.0) * sin(time * 3.1 + more.y) + 0.05 * sin(time * 13.7 + more.y * 2.3);
            float3 way = to / max(far, 0.01);
            float face = saturate(dot(facing, way)) * smoothstep(-0.02, 0.22, dot(flat_, way));
            float cup = mix(0.12, 1.0, smoothstep(0.93, 0.55, way.y));
            float edge = saturate(1.0 - pow(far / \(flameReach), 4.0));
            float reach = lamp.w * beat * cup * edge * edge / (square + 0.12) * mix(0.55, 1.0, open);
            float3 half_ = normalize(way + eye);
            float gloss = s.rough * s.rough, g2 = gloss * gloss;
            float nh = saturate(dot(facing, half_)), lobe = nh * nh * (g2 - 1.0) + 1.0;
            float shine = 0.04 * g2 / max(4.0 * lobe * lobe, 1e-4);
            sum += reach * face * (s.color * s.occlusion + min(shine, 4.0));
        }
        float3 tint = float3(\(LightScale.linear(LightScale.flameKelvin).x), \(LightScale.linear(LightScale.flameKelvin).y), \(LightScale.linear(LightScale.flameKelvin).z));
        return sum * tint;
    }
    """

    private static let opening = """
    float2 at = in.stoneAt;
    float2 dx = dfdx(at), dy = dfdy(at);
    float grainSize = max(length(dx), length(dy));
    float4 mark = in.stoneMark;
    float3 world = in.stoneWorld;
    float3 plain = normalize(_surface.normal);
    float3 flatWay = normalize((scn_frame.inverseViewTransform * float4(plain, 0.0)).xyz);
    float3 lean = stoneLean(normalize(_surface.view), _surface.position, plain, at);
    float close = 1.0 - smoothstep(0.0022, 0.0055, grainSize);
    float bend = saturate(lean.z);
    float2 slide = -lean.xy / lean.z;
    ScanTexel s;
    float strength = 1.0, hole = 0.0;
    """

    private static let blocks = """
    float2 waver = float2(scanNoise(at * 1.9 + 3.0), scanNoise(at * 1.3 + 31.0)) - 0.5;
    """

    private static func cut(_ body: String) -> String {
        """
        float4 r = stoneFit(b.id, max(b.size.x / max(b.size.y, 0.05), 0.3));
        float2 h = scanHash(b.id * 0.73 + 19.0);
        float2 way = float2(h.x < 0.5 ? -1.0 : 1.0, h.y < 0.35 ? -1.0 : 1.0);
        float2 k = float2(r.z, r.w) / b.size * way;
        float2 q = 0.5 + (saturate(b.q) - 0.5) * way;
        float2 uv = float2(r.x + q.x * r.z, -(r.y + (1.0 - q.y) * r.w));
        \(body)
        if (close > 0.0) uv = stoneSink(ashlarPacked, uv, dx * k, dy * k, slide * k * 0.035, bend, close);
        s = scanRead(\(Scans.maps(.ashlar)), uv, dx * k, dy * k);
        s.normal.xy *= way;
        float grey = dot(s.color, float3(0.3, 0.6, 0.1));
        s.color = mix(float3(grey), s.color, 0.62) * mix(0.72, 1.16, scanHash(b.id + 71.0).x) * mix(float3(0.95, 0.99, 1.05), float3(1.05, 1.0, 0.92), scanHash(b.id + 5.0).y);
        float2 rim = min(b.q, 1.0 - b.q) * b.size;
        float joint = 1.0 - smoothstep(0.004, 0.028, min(rim.x, rim.y) + (scanNoise(at * 19.0) - 0.5) * 0.02);
        s.occlusion *= 1.0 - 0.5 * joint;
        s.color *= 1.0 - 0.28 * joint;
        strength = 1.15;
        """
    }

    private static let finish = """
    float3 facing = scanNormal(_surface.position, plain, at, s.normal, strength);
    float soaked = 0.0;
    s = stoneWeather(s, world, flatWay, mark, at, stoneWet, soaked);
    s = scanWet(s, soaked, scanPool(world, flatWay, stoneWet), float3(0.0, 0.0, 1.0));
    float overhang = mix(0.42, 1.0, smoothstep(-0.05, 1.1, mark.y)) * mix(0.55, 1.0, smoothstep(-0.1, 0.9, mark.x));
    float shelter = saturate(mark.z) * overhang * (1.0 - hole * 0.8);
    float3 bump = normalize((scn_frame.inverseViewTransform * float4(facing, 0.0)).xyz);
    float3 eye = normalize((scn_frame.inverseViewTransform * float4(_surface.view, 0.0)).xyz);
    float3 fire = stoneGlow(stoneGrid, stoneTable, world, bump, flatWay, eye, s, shelter, scn_frame.time);
    float cavity = mix(1.0, s.occlusion, 0.7);
    _surface.diffuse = float4(s.color * cavity * (1.0 - hole * 0.75), 1.0);
    _surface.roughness = clamp(s.rough, 0.2, 1.0);
    _surface.metalness = 0.0;
    _surface.normal = facing;
    _surface.ambientOcclusion = s.occlusion * shelter;
    _surface.emission = float4(fire, 1.0);
    """

    static func surface(_ kind: StoneKind) -> String {
        let read: String
        switch kind {
        case .rampart:
            read = """
            \(blocks)
            StoneBlock b = stoneLay(at + waver * 0.05, 0.42, 0.78);
            float2 chance = scanHash(b.id * 1.9 + 43.0);
            float centre = mark.x + (0.5 - b.q.y) * b.size.y;
            float large = step(centre, 0.55 + 1.0 * chance.x) + step(chance.y, 0.035);
            float end = min(in.stoneEnds.x, in.stoneEnds.y);
            float3 lift = stoneSpan(at.y + waver.y * 0.02, 0.38, 3.1, 0.5);
            float quoin = fmod(abs(lift.x), 2.0) < 0.5 ? 0.42 : 0.80;
            quoin += (scanHash(float2(lift.x, 77.0)).x - 0.5) * 0.24;
            if (end + waver.x * 0.03 < quoin) {
                b.id = float2(in.stoneEnds.x < in.stoneEnds.y ? 501.0 : 733.0, lift.x);
                b.size = float2(quoin, lift.z - lift.y);
                b.q = float2(saturate((end + waver.x * 0.03) / quoin), saturate((at.y + waver.y * 0.02 - lift.y) / b.size.y));
                large = 1.0;
            }
            if (large > 0.5) {
                \(cut(""))
            } else {
                float patch_ = (scanNoise(at * float2(0.21, 0.29) + 5.0) * 0.7 + scanNoise(at * float2(0.61, 0.83) + 17.0) * 0.3) * 11.0;
                float i = floor(patch_), t = smoothstep(0.38, 0.62, patch_ - i);
                ScanTexel two[2];
                for (int n = 0; n < 2; ++n) {
                    if ((n == 0 && t >= 1.0) || (n == 1 && t <= 0.0)) continue;
                    float2 jump = scanHash(float2(i + float(n), 3.7));
                    float mirror = fract(jump.x * 7.31) < 0.5 ? -1.0 : 1.0;
                    float2 k = float2(mirror, 1.0) / \(Scan.castle.metres);
                    float2 uv = at * k + jump;
                    if (close > 0.0) uv = stoneSink(castlePacked, uv, dx * k, dy * k, slide * k * 0.055, bend, close);
                    two[n] = scanRead(\(Scans.maps(.castle)), uv, dx * k, dy * k);
                    two[n].normal.x *= mirror;
                    two[n].color *= mix(0.86, 1.1, jump.y);
                }
                s = t <= 0.0 ? two[0] : t >= 1.0 ? two[1] : scanMix(two[0], two[1], t, 1.0);
                float grey = dot(s.color, float3(0.3, 0.6, 0.1));
                s.color = mix(float3(grey), s.color, 0.72);
                float patchwork = smoothstep(0.68, 0.76, scanNoise(at * 0.17 + 90.0) + (scanNoise(at * 1.7) - 0.5) * 0.16);
                float fill = patchwork * (1.0 - smoothstep(0.45, 0.75, s.height));
                s.color = mix(s.color, float3(0.27, 0.255, 0.225) * (0.75 + 0.5 * scanNoise(at * 31.0)), fill * 0.75);
                s.normal.xy *= 1.0 - fill * 0.5;
                strength = 1.25;
            }
            if (chance.x > 0.988 && large < 0.5) {
                float2 rim = min(b.q, 1.0 - b.q) * b.size;
                hole = smoothstep(0.02, 0.07, min(rim.x, rim.y) + (scanNoise(at * 9.0) - 0.5) * 0.06);
                s.occlusion *= mix(1.0, mix(0.35, 0.12, b.q.y), hole);
                s.normal.y += (0.5 - b.q.y) * hole * 1.2;
            }
            """
        case .dressed:
            read = """
            \(blocks)
            StoneBlock b;
            if (mark.w >= 1.0) {
                b.q = saturate(in.stoneEnds);
                b.id = float2(floor(mark.w + 0.5), 9.0);
                b.size = float2(length(float2(dx.x, dy.x)) / max(length(float2(dfdx(in.stoneEnds.x), dfdy(in.stoneEnds.x))), 1e-5), length(float2(dx.y, dy.y)) / max(length(float2(dfdx(in.stoneEnds.y), dfdy(in.stoneEnds.y))), 1e-5));
                b.size = clamp(b.size, 0.05, 4.0);
            } else {
                b = stoneLay(at + waver * 0.03, 0.34, 0.60);
            }
            \(cut(""))
            """
        case .paving:
            read = """
            float2 uv = at / \(Scan.flagstone.metres);
            s = scanVaried(\(Scans.maps(.flagstone)), uv, dx / \(Scan.flagstone.metres), dy / \(Scan.flagstone.metres), 2.3, float2(1.0));
            """
        case .slate:
            read = """
            float2 uv = at / \(Scan.slate.metres);
            s = scanVaried(\(Scans.maps(.slate)), uv, dx / \(Scan.slate.metres), dy / \(Scan.slate.metres), 1.9, float2(1.0, 0.0));
            float2 tile = floor(float2(at.x * 4.7 + scanHash(float2(floor(at.y * 6.0), 2.0)).x, at.y * 6.0));
            s.color *= mix(0.7, 1.25, scanHash(tile).x);
            """
        case .timber:
            read = """
            float2 uv = at / \(Scan.beam.metres) * 0.5 + scanHash(float2(floor(mark.w), 3.0));
            s = scanVaried(\(Scans.maps(.beam)), uv, dx, dy, 3.1, float2(1.0));
            s.color *= mix(0.6, 1.0, scanHash(float2(floor(mark.w), 9.0)).x);
            """
        case .window:
            return window
        }
        return """
        #pragma arguments
        float stoneWet;
        texture2d<float> stoneGrid;
        texture2d<float> stoneTable;
        \(Scans.arguments(scans(kind)))
        \(varyings)
        #pragma declaration
        \(Scans.shader)
        \(library)
        #pragma body
        \(opening)
        \(read)
        \(finish)
        """
    }

    private static let window = """
    \(varyings)
    #pragma declaration
    static float paneNoise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        float4 h = fract(sin(float4(dot(i, float2(12.99, 78.23)), dot(i + float2(1, 0), float2(12.99, 78.23)), dot(i + float2(0, 1), float2(12.99, 78.23)), dot(i + 1.0, float2(12.99, 78.23)))) * 43758.55);
        return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
    }
    #pragma body
    float seed = in.stoneMark.w, lit = in.stoneMark.z;
    float2 size = max(in.stoneMark.xy, 0.05);
    float2 q = in.stoneAt / size;
    float3 facing = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    float3 out_ = -normalize((scn_frame.inverseViewTransform * float4(_surface.view, 0.0)).xyz);
    float3 across = normalize(cross(float3(0.0, 1.0, 0.0), facing));
    float3 ray = float3(dot(out_, across), out_.y, max(-dot(out_, facing), 0.12));
    float2 room = in.stoneAt + ray.xy / ray.z * 2.6;
    float2 candle = size * 0.5 + float2(fract(seed * 7.13) * 2.6 - 1.3, -0.5 + fract(seed * 3.7) * 0.7);
    float2 away = room - candle;
    float wall = 0.30 / (0.55 + dot(away, away)) * (0.55 + 0.75 * paneNoise(room * 2.3 + seed * 17.0));
    float beat = 0.95 + 0.05 * sin(scn_frame.time * 6.1 + seed * 40.0) * sin(scn_frame.time * 2.3 + seed * 9.0);
    float rimmed = smoothstep(0.0, 0.16, min(q.x, 1.0 - q.x)) * smoothstep(0.0, 0.12, q.y) * smoothstep(0.0, 0.2, 1.0 - q.y);
    float3 warm = float3(1.0, 0.43, 0.13) * wall * beat * mix(0.4, 1.0, rimmed);
    _surface.diffuse = float4(warm * lit + float3(0.004, 0.005, 0.006), 1.0);
    """
}

struct StonePoint {
    var point: SIMD3<Float>
    var normal: SIMD3<Float>
    var mark: SIMD4<Float>
    var at: SIMD2<Float>
    var ends: SIMD2<Float>
}

final class StoneMesh {
    typealias V = SIMD3<Float>
    typealias P = SIMD2<Float>
    static let far: Float = 99
    var points: [StonePoint] = []
    var links: [UInt32] = []
    var ground: Float = 0
    private var count = 1

    static func hash(_ p: V) -> Float {
        let v = sin(simd_dot(p, V(12.9898, 78.233, 37.719))) * 43758.547
        return v - floor(v)
    }

    static func noise(_ p: V) -> Float {
        let i = floor(p), f = p - i, u = f * f * (3 - 2 * f)
        var sum: Float = 0
        for k in 0..<8 {
            let o = V(Float(k & 1), Float((k >> 1) & 1), Float(k >> 2))
            let w = o * u + (1 - o) * (1 - u)
            sum += hash(i + o) * w.x * w.y * w.z
        }
        return sum
    }

    static func worn(_ p: V, _ amount: Float = 1) -> V {
        let a = V(noise(p * 0.7), noise(p * 0.7 + 19), noise(p * 0.7 + 47)) - 0.5
        let b = V(noise(p * 2.9 + 5), noise(p * 2.9 + 71), noise(p * 2.9 + 33)) - 0.5
        return p + (a * V(0.11, 0.06, 0.11) + b * V(0.05, 0.03, 0.05)) * amount
    }

    func sheet(_ columns: [Float], _ rows: [Float], _ make: (Float, Float) -> StonePoint) {
        let first = UInt32(points.count), wide = UInt32(columns.count)
        for t in rows { for s in columns { points.append(make(s, t)) } }
        for j in 0..<UInt32(rows.count - 1) {
            for i in 0..<wide - 1 {
                let a = first + j * wide + i
                links += [a, a + 1, a + wide + 1, a, a + wide + 1, a + wide]
            }
        }
    }

    static func steps(_ low: Float, _ high: Float, _ size: Float, rim: Float = 0) -> [Float] {
        let n = max(1, Int(((high - low) / size).rounded(.up)))
        var out = (0...n).map { low + (high - low) * Float($0) / Float(n) }
        if rim > 0, high - low > rim * 3 {
            out.removeAll { ($0 > low && $0 < low + rim * 1.5) || ($0 < high && $0 > high - rim * 1.5) }
            out += [low + rim, high - rim]
            out.sort()
        }
        return out
    }

    func block(_ foot: V, _ size: V, _ out: V, at shift: P = .zero, fitted: Bool = false, ledge: Float = 9, open: Float = 1, chip: Float = 1, bottom: Bool = false) {
        let up = V(0, 1, 0), side = simd_normalize(simd_cross(up, out))
        let half = V(size.x / 2, size.y / 2, size.z / 2), mid = foot + up * half.y
        count += 1
        let id = Float(fitted ? count : 0)
        func place(_ l: V) -> V { mid + side * l.x + up * l.y + out * l.z }
        func turn(_ l: V) -> V { side * l.x + up * l.y + out * l.z }
        for face in 0..<6 {
            if face == 5 && !bottom { continue }
            let n = [V(0, 0, 1), V(1, 0, 0), V(0, 0, -1), V(-1, 0, 0), V(0, 1, 0), V(0, -1, 0)][face]
            let u = [V(1, 0, 0), V(0, 0, -1), V(-1, 0, 0), V(0, 0, 1), V(1, 0, 0), V(1, 0, 0)][face]
            let v = [V(0, 1, 0), V(0, 1, 0), V(0, 1, 0), V(0, 1, 0), V(0, 0, -1), V(0, 0, 1)][face]
            let hu = abs(simd_dot(u, half)), hv = abs(simd_dot(v, half)), hn = abs(simd_dot(n, half))
            let rim: Float = 0.035
            sheet(Self.steps(-hu, hu, 0.3, rim: rim), Self.steps(-hv, hv, 0.3, rim: rim)) { s, t in
                var l = u * s + v * t + n * hn
                let rx = hu - abs(s), ry = hv - abs(t)
                var lean = n
                if rx < 0.001 { lean += u * (s < 0 ? -0.75 : 0.75) }
                if ry < 0.001 { lean += v * (t < 0 ? -0.75 : 0.75) }
                let world = place(l)
                let edges = (rx < 0.001 ? 1 : 0) + (ry < 0.001 ? 1 : 0)
                if edges > 0 {
                    let bite = chip * (0.012 + 0.075 * pow(Self.noise(world * 3.7), 3) * Float(edges))
                    for axis in 0..<3 where half[axis] - abs(l[axis]) < 0.001 { l[axis] -= (l[axis] < 0 ? -1 : 1) * min(bite, half[axis] * 0.3) }
                }
                let p = Self.worn(place(l), chip)
                let run = face % 2 == 0 ? s : s + hu + size.x / 2
                return StonePoint(point: p, normal: simd_normalize(turn(lean)), mark: V4(p.y - self.ground, face == 4 ? 9 : ledge, open, id),
                                  at: P(run, face < 4 ? place(l).y : t) + shift, ends: fitted ? P((s + hu) / (2 * hu), (t + hv) / (2 * hv)) : P(Self.far, Self.far))
            }
        }
    }

    private func V4(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> SIMD4<Float> { SIMD4(a, b, c, d) }

    func geometry(_ material: SCNMaterial) -> SCNGeometry {
        let data = points.withUnsafeBytes { Data($0) }, stride = MemoryLayout<StonePoint>.stride
        func source(_ semantic: SCNGeometrySource.Semantic, _ path: PartialKeyPath<StonePoint>, _ width: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: semantic, vectorCount: points.count, usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: MemoryLayout<StonePoint>.offset(of: path)!, dataStride: stride)
        }
        let out = SCNGeometry(sources: [source(.vertex, \.point, 3), source(.normal, \.normal, 3), source(.color, \.mark, 4), source(.texcoord, \.at, 2), source(.texcoord, \.ends, 2)],
                              elements: [SCNGeometryElement(indices: links, primitiveType: .triangles)])
        out.materials = [material]
        return out
    }

    func node(_ kind: StoneKind) -> SCNNode {
        let node = SCNNode(geometry: geometry(Stonework.shared.material(kind)))
        node.name = "stonework-\(kind.rawValue)"
        return node
    }
}
