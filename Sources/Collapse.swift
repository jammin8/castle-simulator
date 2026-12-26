import Metal
import SceneKit
import simd

private typealias Vec = SIMD3<Float>

private let gravity: Float = 9.81
private let laneCenters: [Float] = [-30, -15, 0, 15, 30]
private let laneHalf: Float = 3.5

private let masonrySurface = """
#pragma body
float2 mason = _surface.diffuseTexcoord;
float carved = step(mason.x, 500.0);
float2 grain = mason * 5.0;
float2 cell = floor(grain);
float2 part = fract(grain);
part = part * part * (3.0 - 2.0 * part);
float ga = fract(sin(dot(cell, float2(12.99, 78.23))) * 4375.5);
float gb = fract(sin(dot(cell + float2(1, 0), float2(12.99, 78.23))) * 4375.5);
float gc = fract(sin(dot(cell + float2(0, 1), float2(12.99, 78.23))) * 4375.5);
float gd = fract(sin(dot(cell + float2(1, 1), float2(12.99, 78.23))) * 4375.5);
float speck = mix(mix(ga, gb, part.x), mix(gc, gd, part.x), part.y);
float row = floor(mason.y / 0.62);
float2 brick = float2(fract(mason.x / 1.45 + 0.5 * fract(row * 0.5) * 2.0), fract(mason.y / 0.62));
float2 gap = min(brick, 1.0 - brick) * float2(1.45, 0.62);
float joint = smoothstep(0.012, 0.045, min(gap.x, gap.y));
float shade = mix(0.72 + 0.5 * speck, (0.84 + 0.3 * speck) * mix(0.42, 1.0, joint), carved);
_surface.diffuse.rgb *= shade;
"""

private let dustVertex = """
#pragma arguments
float dustAge;

#pragma varyings
float2 dustUV;
float2 dustInfo;

#pragma body
float4 puff = _geometry.color;
float2 corner = _geometry.texcoords[0];
float age = max(dustAge - puff.y, 0.0);
float ratio = saturate(age / puff.z);
float3 start = _geometry.position.xyz;
float3 travel = _geometry.normal * (1.0 - exp(-1.7 * age)) / 1.7;
float3 middle = start + travel + float3(0.35, 0.16, 0.12) * age;
float size = puff.x * (0.3 + 1.05 * sqrt(ratio));
float turn = puff.w * 6.283 + age * (puff.w - 0.5) * 0.5;
float2 spun = float2(corner.x * cos(turn) - corner.y * sin(turn), corner.x * sin(turn) + corner.y * cos(turn));
float live = step(0.0001, age) * step(ratio, 0.999);
middle += (scn_frame.inverseViewTransform[0].xyz * spun.x + scn_frame.inverseViewTransform[1].xyz * spun.y) * size * live;
_geometry.position = float4(middle, 1.0);
_geometry.normal = float3(0.0, 1.0, 0.0);
out.dustUV = corner;
out.dustInfo = float2(smoothstep(0.0, 0.16, age) * pow(1.0 - ratio, 1.6) * live, puff.w);
"""

private let dustFragment = """
#pragma transparent
#pragma body
float2 duv = in.dustUV;
float value = 0.0;
float weight = 0.55;
float2 spot = duv * 1.7 + in.dustInfo.y * 57.0;
for (int octave = 0; octave < 3; octave++) {
    float2 c = floor(spot);
    float2 f = fract(spot);
    f = f * f * (3.0 - 2.0 * f);
    float a = fract(sin(dot(c, float2(12.99, 78.23))) * 4375.5);
    float b = fract(sin(dot(c + float2(1, 0), float2(12.99, 78.23))) * 4375.5);
    float d = fract(sin(dot(c + float2(0, 1), float2(12.99, 78.23))) * 4375.5);
    float e = fract(sin(dot(c + float2(1, 1), float2(12.99, 78.23))) * 4375.5);
    value += weight * mix(mix(a, b, f.x), mix(d, e, f.x), f.y);
    spot = spot * 2.1 + 9.0;
    weight *= 0.5;
}
float body = saturate(1.0 - length(duv));
float haze = smoothstep(0.0, 0.75, body) * smoothstep(0.12, 0.75, value + body * 0.35);
float alpha = haze * in.dustInfo.x * 0.82;
float3 tone = mix(float3(0.11, 0.12, 0.135), float3(0.27, 0.28, 0.29), saturate(value + 0.25 * duv.y));
_output.color = float4(tone * alpha, alpha);
"""

private struct Dice {
    var state: UInt64
    mutating func unit() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    mutating func ball() -> Vec { Vec(span(-1, 1), span(-1, 1), span(-1, 1)) }
}

private struct StoneVertex {
    var point: Vec
    var normal: Vec
    var tint: SIMD4<Float>
    var uv: SIMD2<Float>
}

private struct Chunk {
    var position: Vec
    var velocity = Vec.zero
    var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var spin = Vec.zero
    var half: Vec
    var tilt = Vec.zero
    var radius: Float
    var scale: Float = 0.985
    var wanted: Float = 0.985
    var delay: Float = 0
    var calm: Float = 0
    var landed = false
    var settled = false
    var fixed = false
    var small = false
    var first: Int
    var count: Int
}

private func clearOfLanes(_ x: Float, _ margin: Float) -> Float {
    for lane in laneCenters where abs(x - lane) < laneHalf + margin {
        return lane + (x < lane ? -1 : 1) * (laneHalf + margin)
    }
    return x
}

private final class RubbleField {
    static let columns = 208
    static let rows = 60
    static let cell: Float = 0.5
    var heights = [Float](repeating: 0, count: columns * rows)

    func clear() {
        for i in heights.indices { heights[i] = 0 }
    }

    func sample(_ x: Float, _ z: Float) -> Float {
        let u = min(max(x / Self.cell + 104, 0), Float(Self.columns) - 1.01)
        let v = min(max(z / Self.cell + 30, 0), Float(Self.rows) - 1.01)
        let i = Int(u), j = Int(v)
        let fx = u - Float(i), fz = v - Float(j)
        let k = j * Self.columns + i
        let a = heights[k] + (heights[k + 1] - heights[k]) * fx
        let b = heights[k + Self.columns] + (heights[k + Self.columns + 1] - heights[k + Self.columns]) * fx
        return a + (b - a) * fz
    }

    func deposit(_ x: Float, _ z: Float, _ reach: Float, _ top: Float) {
        let c = Self.cell
        let left = max(0, Int(((x - reach) / c + 104).rounded(.up)))
        let right = min(Self.columns - 1, Int((x + reach) / c + 104))
        let back = max(0, Int(((z - reach) / c + 30).rounded(.up)))
        let front = min(Self.rows - 1, Int((z + reach) / c + 30))
        guard left <= right, back <= front else { return }
        for j in back...front {
            for i in left...right {
                let k = j * Self.columns + i
                heights[k] = max(heights[k], top)
            }
        }
    }
}

private func stoneGeometry(_ sources: [SCNGeometrySource], _ count: Int, _ material: SCNMaterial) -> SCNGeometry {
    let element = SCNGeometryElement(indices: (0..<Int32(count)).map { $0 }, primitiveType: .triangles)
    let geometry = SCNGeometry(sources: sources, elements: [element])
    geometry.materials = [material]
    return geometry
}

private func stoneSources(_ buffer: MTLBuffer, _ count: Int) -> [SCNGeometrySource] {
    let stride = MemoryLayout<StoneVertex>.stride
    return [
        SCNGeometrySource(buffer: buffer, vertexFormat: .float3, semantic: .vertex, vertexCount: count, dataOffset: 0, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .float3, semantic: .normal, vertexCount: count, dataOffset: 16, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .float4, semantic: .color, vertexCount: count, dataOffset: 32, dataStride: stride),
        SCNGeometrySource(buffer: buffer, vertexFormat: .float2, semantic: .texcoord, vertexCount: count, dataOffset: 48, dataStride: stride)
    ]
}

private final class Pile {
    var chunks: [Chunk] = []
    var shape: [StoneVertex] = []
    var dice: Dice
    let node = SCNNode()
    private var frames: [SCNGeometry] = []
    private var buffers: [MTLBuffer] = []
    private var frame = 0
    private(set) var age: Float = 0
    private var remainder: Float = 0
    private(set) var asleep = false
    let center: Float

    init(center: Float, seed: UInt64) {
        self.center = center
        dice = Dice(state: seed)
    }

    func add(_ corners: [Vec], _ tint: Vec, carved: Int = -1, curve: Vec? = nil) {
        let middle = corners.reduce(Vec.zero, +) / 8
        let sides = [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]
        let first = shape.count
        var low = Vec(repeating: 100), high = Vec(repeating: -100)
        for p in corners {
            low = simd_min(low, p - middle)
            high = simd_max(high, p - middle)
        }
        let half = (high - low) * 0.5
        for (index, side) in sides.enumerated() {
            let ring = side.map { corners[$0] - middle }
            let outer = index == carved
            let flat = (ring[0] + ring[1] + ring[2] + ring[3]) / 4
            let bump = outer ? flat : flat * dice.span(0.82, 1.08) + dice.ball() * simd_reduce_min(half) * 0.13
            let color = outer ? tint : tint * dice.span(0.72, 0.98) + Vec(0.012, 0.01, 0.006)
            for k in 0..<4 {
                var a = ring[k], b = ring[(k + 1) % 4]
                var n = simd_cross(b - a, bump - a)
                if simd_dot(n, flat) < 0 { swap(&a, &b); n = -n }
                n = simd_length_squared(n) > 1e-12 ? simd_normalize(n) : Vec(0, 1, 0)
                for p in [a, b, bump] {
                    let world = p + middle
                    var uv: SIMD2<Float>
                    if outer, let curve {
                        uv = SIMD2(atan2(world.x - curve.x, world.z - curve.z) * 2.48 + 20, world.y)
                    } else if outer {
                        uv = SIMD2(world.x + 60, world.y)
                    } else {
                        uv = SIMD2(p.x + p.y * 0.4 + 1000, p.z + p.y * 0.8 + 40)
                    }
                    if !uv.x.isFinite { uv = .zero }
                    shape.append(StoneVertex(point: p, normal: n, tint: SIMD4(color, 1), uv: uv))
                }
            }
        }
        var chunk = Chunk(position: middle, half: half, radius: simd_reduce_min(half), first: first, count: shape.count - first)
        chunk.tilt = dice.ball() * 0.28
        chunks.append(chunk)
    }

    func rock(_ place: Vec, _ size: Float, _ tint: Vec) {
        var corners: [Vec] = []
        let stretch = Vec(dice.span(0.7, 1.4), dice.span(0.5, 0.95), dice.span(0.7, 1.3)) * size
        for i in 0..<8 {
            let sign = Vec(i & 1 == 0 ? -1 : 1, i & 2 == 0 ? -1 : 1, i & 4 == 0 ? -1 : 1)
            corners.append(place + sign * stretch * Vec(dice.span(0.55, 1), dice.span(0.6, 1), dice.span(0.55, 1)))
        }
        add(corners, tint)
        chunks[chunks.count - 1].small = size < 0.16
    }

    func launch(_ index: Int, to goal: Vec, minimum: Float = 0.72) {
        let from = chunks[index].position
        let flight = max(minimum, sqrt(2 * max(0.1, from.y - goal.y) / gravity))
        chunks[index].velocity = Vec((goal.x - from.x) / flight, (goal.y - from.y) / flight + 0.5 * gravity * flight, (goal.z - from.z) / flight)
        chunks[index].spin = dice.ball() * (chunks[index].small ? 11 : 3.4)
    }

    func finish(_ device: MTLDevice, _ material: SCNMaterial, shadows: Bool) {
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(length: shape.count * MemoryLayout<StoneVertex>.stride, options: .storageModeShared) else { continue }
            let geometry = stoneGeometry(stoneSources(buffer, shape.count), shape.count, material)
            buffers.append(buffer)
            frames.append(geometry)
        }
        node.castsShadow = shadows
        write()
    }

    func advance(_ amount: Float, _ field: RubbleField) {
        guard !asleep else { return }
        remainder += min(amount, 1)
        var moved = false
        while remainder >= 1 / 90 {
            remainder -= 1 / 90
            step(1 / 90, field)
            moved = true
        }
        guard moved else { return }
        write()
        if chunks.allSatisfy({ $0.settled || $0.fixed }) {
            asleep = true
            let last = (frame + 2) % 3
            if frames.count == 3 {
                frames = [frames[last]]
                buffers = [buffers[last]]
            }
            shape = []
        }
    }

    private func step(_ dt: Float, _ field: RubbleField) {
        age += dt
        let late = max(0, age - 4)
        chunks.withUnsafeMutableBufferPointer { list in
            var active: [Int] = []
            active.reserveCapacity(list.count)
            for i in list.indices where !list[i].fixed && !list[i].settled && list[i].delay <= age {
                active.append(i)
                list[i].velocity.y -= gravity * dt
                list[i].position += list[i].velocity * dt
                let rate = simd_length(list[i].spin)
                if rate > 0.001 {
                    list[i].turn = simd_normalize(simd_quatf(angle: rate * dt, axis: list[i].spin / rate) * list[i].turn)
                }
                list[i].scale += (list[i].wanted - list[i].scale) * min(1, dt * 14)
            }
            active.sort { list[$0].position.x < list[$1].position.x }
            for a in active.indices {
                let i = active[a]
                if list[i].small { continue }
                for b in (a + 1)..<max(a + 1, active.count) {
                    let j = active[b]
                    if list[j].small { continue }
                    let gap = list[j].position - list[i].position
                    if gap.x > 1.5 { break }
                    let reach = (list[i].radius * list[i].scale + list[j].radius * list[j].scale) * (age < 1.2 ? 0.68 : 0.9)
                    let square = simd_length_squared(gap)
                    if square >= reach * reach || square < 1e-6 { continue }
                    let distance = sqrt(square)
                    let normal = gap / distance
                    let push = normal * min((reach - distance) * 0.25, 0.03)
                    list[i].position -= push
                    list[j].position += push
                    let closing = simd_dot(list[j].velocity - list[i].velocity, normal)
                    if closing < 0 {
                        let impulse = normal * closing * 0.58
                        list[i].velocity += impulse
                        list[j].velocity -= impulse
                        let twist = simd_cross(normal, list[j].velocity - list[i].velocity) * 0.12
                        list[i].spin += twist
                        list[j].spin += twist
                    }
                }
            }
            for i in active {
                var c = list[i]
                let size = c.half * c.scale
                let axes = simd_float3x3(c.turn)
                let extent = abs(axes[0].y) * size.x + abs(axes[1].y) * size.y + abs(axes[2].y) * size.z
                let flat = max(size.x, size.z) * 0.85
                if abs(c.position.z) < 2.3 + flat, c.position.y < 7, !c.small || abs(c.position.x - center) > 5 {
                    let side: Float = c.position.z < 0 ? -1 : 1
                    let wall = laneCenters.allSatisfy { abs(c.position.x - $0) > ($0 == -15 || $0 == 15 ? 5 : 4) }
                    if wall, abs(c.position.x - center) > 2.5 {
                        c.position.z += side * min(5 * dt, 2.3 + flat - abs(c.position.z))
                        if c.velocity.z * side < 0 { c.velocity.z *= -0.3 }
                    }
                }
                if abs(c.position.z) > 12 { c.velocity.z *= 1 - 5 * dt }
                let ground = field.sample(c.position.x, c.position.z)
                let floor = ground + extent * 0.9
                let safe = c.small ? c.position.x : clearOfLanes(c.position.x, abs(axes[0].x) * size.x + abs(axes[1].x) * size.y + abs(axes[2].x) * size.z)
                if c.position.y < floor {
                    let outside = safe - c.position.x
                    var slope = SIMD2(field.sample(c.position.x + 0.5, c.position.z) - field.sample(c.position.x - 0.5, c.position.z),
                                      field.sample(c.position.x, c.position.z + 0.5) - field.sample(c.position.x, c.position.z - 0.5))
                    if abs(outside) > 0.01 { slope.x = 0 }
                    let normal = simd_normalize(Vec(-min(max(slope.x, -1.5), 1.5), 1, -min(max(slope.y, -1.5), 1.5)))
                    let depth = floor - c.position.y
                    c.position.y += min(depth, max(0.03, depth * 0.35))
                    let speed = simd_dot(c.velocity, normal)
                    if speed < 0 {
                        let bounce: Float = speed < -1.4 ? (c.small ? 0.4 : 0.24) : 0
                        c.velocity -= normal * speed * (1 + bounce)
                        if speed < -2.5 {
                            if !c.landed, !c.small { c.wanted *= 0.74 }
                            c.landed = true
                            c.velocity.x *= 0.72
                            c.velocity.z *= 0.72
                        }
                    }
                    let drag = max(0, 1 - (3.2 + late * 2) * dt)
                    c.velocity.x *= drag
                    c.velocity.z *= drag
                    let rolling = Vec(c.velocity.z, 0, -c.velocity.x) / max(0.15, extent)
                    c.spin += (rolling * 0.7 - c.spin) * min(1, dt * 7)
                    if simd_length(slope) > 0.8 {
                        c.velocity.x -= slope.x * 3.5 * dt
                        c.velocity.z -= slope.y * 3.5 * dt
                    }
                    if abs(outside) > 0.06 {
                        let pace = max(1.6 + late, min(4.5, abs(outside) * 2.4)) * (outside < 0 ? -1 : 1)
                        c.velocity.x += (pace - c.velocity.x) * min(1, 9 * dt)
                        c.calm = 0
                    } else if simd_length(c.velocity) < 0.75 + late * 0.4 || late > 2.5 {
                        var best = axes[0]
                        for axis in [axes[1], axes[2]] where abs(axis.y) > abs(best.y) { best = axis }
                        if best.y < 0 { best = -best }
                        let goal = simd_normalize(normal + c.tilt)
                        c.spin = simd_cross(best, goal) * 7
                        c.calm += dt
                        if c.calm > 0.3 && (simd_dot(best, goal) > 0.985 || c.calm > 1.2) || late > 2.5 {
                            c.settled = true
                            c.position.y = max(c.position.y, ground + extent * 0.8)
                            c.velocity = .zero
                            c.spin = .zero
                            if !c.small { field.deposit(c.position.x, c.position.z, max(0.3, flat * 0.85), ground + extent * 1.05) }
                        }
                    }
                }
                list[i] = c
            }
        }
    }

    private func write() {
        guard frames.count == 3 else { return }
        let target = buffers[frame].contents().bindMemory(to: StoneVertex.self, capacity: shape.count)
        var low = Vec(repeating: 1000), high = Vec(repeating: -1000)
        shape.withUnsafeBufferPointer { source in
            for c in chunks {
                let axes = simd_float3x3(c.turn)
                let reach = Vec(repeating: simd_length(c.half) * 1.2)
                low = simd_min(low, c.position - reach)
                high = simd_max(high, c.position + reach)
                for k in c.first..<(c.first + c.count) {
                    var v = source[k]
                    v.point = axes * (v.point * c.scale) + c.position
                    v.normal = axes * v.normal
                    target[k] = v
                }
            }
        }
        let geometry = frames[frame]
        geometry.boundingBox = (SCNVector3(low), SCNVector3(high))
        node.geometry = geometry
        frame = (frame + 1) % 3
    }
}

private struct Cloud {
    let node: SCNNode
    let material: SCNMaterial
    let start: Double
    let length: Double
}

private struct Puff {
    var origin: Vec
    var velocity: Vec
    var size: Float
    var delay: Float
    var life: Float
}

final class Collapse {
    private let container = SCNNode()
    private let device = MTLCreateSystemDefaultDevice()
    private let stone = SCNMaterial()
    private let field = RubbleField()
    private var ruins: [Int: Pile] = [:]
    private var spalls: [Pile] = []
    private var craters: [Int: [SCNNode]] = [:]
    private var clouds: [Cloud] = []
    private var warmNodes: [SCNNode] = []
    private var clock: Double?
    private var serial: UInt64 = 1
    private let towers: [Float] = [-36.65, -23.35, -6.65, 6.65, 23.35, 36.65]
    private let base = Vec(0.35, 0.335, 0.305)

    init(root: SCNNode) {
        stone.lightingModel = .blinn
        stone.diffuse.contents = NSColor.white
        stone.specular.contents = NSColor(white: 0.16, alpha: 1)
        stone.shininess = 0.35
        stone.shaderModifiers = [.surface: masonrySurface]
        container.name = "Collapse"
        root.addChildNode(container)
        warm()
    }

    func reset() {
        ruins = [:]
        spalls = []
        craters = [:]
        clouds = []
        clock = nil
        serial = 1
        field.clear()
        for child in container.childNodes {
            if warmNodes.contains(where: { $0 === child }) { continue }
            child.removeFromParentNode()
        }
        if warmNodes.isEmpty { warm() }
    }

    func hit(index: Int, x: Double, y: Double, z: Double, destroyed: Bool, time: Double) {
        guard (0..<8).contains(index), ruins[index] == nil, x.isFinite, y.isFinite, z.isFinite, time.isFinite else { return }
        if clock == nil { clock = time }
        serial &+= 1
        let center = index < 2 ? (index == 0 ? Float(-15) : 15) : towers[index - 2]
        let (point, normal) = surface(index, center, Vec(Float(x), Float(y), Float(z)))
        if destroyed {
            for node in craters[index] ?? [] { node.removeFromParentNode() }
            craters[index] = nil
            shatter(index, center, point, normal, time)
        } else {
            crater(index, center, point, normal)
            spall(center, point, normal, time)
        }
    }

    func update(time: Double) {
        guard time.isFinite else { return }
        let amount = Float(max(0, time - (clock ?? time)))
        clock = time
        guard amount > 0 else { return }
        for index in ruins.keys.sorted() { ruins[index]?.advance(amount, field) }
        for pile in spalls { pile.advance(amount, field) }
        clouds.removeAll { cloud in
            let age = time - cloud.start
            if age > cloud.length || age < -0.01 {
                cloud.node.removeFromParentNode()
                return true
            }
            cloud.material.setValue(NSNumber(value: Float(age)), forKey: "dustAge")
            return false
        }
    }

    private func surface(_ index: Int, _ center: Float, _ raw: Vec) -> (Vec, Vec) {
        if index < 2 {
            let side: Float = raw.z < 0 ? -1 : 1
            return (Vec(min(max(raw.x, center - 4.3), center + 4.3), min(max(raw.y, 0.8), 6.4), side * min(max(abs(raw.z), 2), 2.8)), Vec(0, 0, side))
        }
        var out = Vec(raw.x - center, 0, raw.z)
        out = simd_length(out) > 0.05 ? simd_normalize(out) : Vec(0, 0, 1)
        return (Vec(center, min(max(raw.y, 0.8), 9.6), 0) + out * 2.5, out)
    }

    private func shatter(_ index: Int, _ center: Float, _ point: Vec, _ normal: Vec, _ time: Double) {
        let pile = Pile(center: center, seed: UInt64(index + 1) &* 7919 &+ serial)
        if index < 2 { wall(pile, center) } else { tower(pile, center, index) }
        plan(pile, index, center, point, normal)
        for _ in 0..<90 {
            let place = index < 2
                ? Vec(center + pile.dice.span(-4.6, 4.6), pile.dice.span(0.4, 7.2), pile.dice.span(-2, 2))
                : Vec(center, pile.dice.span(0.6, 10), 0) + { let a = $0 * 2 * Float.pi; return Vec(sin(a), 0, cos(a)) * 2.4 }(pile.dice.unit())
            pile.rock(place, pile.dice.span(0.05, 0.15), base * pile.dice.span(0.7, 1.1))
            let i = pile.chunks.count - 1
            let out = Vec(place.x - center, 0, place.z) * 0.5 + normal * pile.dice.span(-1.5, 3)
            pile.launch(i, to: Vec(place.x, 0.05, place.z) + out * pile.dice.span(0.4, 2.4), minimum: 0.8)
            pile.chunks[i].delay = pile.dice.span(0, 0.7) + simd_length(place - point) * 0.04
        }
        if let device { pile.finish(device, stone, shadows: true) }
        container.addChildNode(pile.node)
        ruins[index] = pile

        var puffs: [Puff] = []
        for i in 0..<64 {
            let angle = pile.dice.span(0, 2 * Float.pi)
            let out = Vec(sin(angle), 0, cos(angle))
            let ground = i >= 24
            let wide: Float = index < 2 ? 4.5 : 1.8
            let height = ground ? pile.dice.span(0.3, 1.4) : pile.dice.span(1, index < 2 ? 7 : 11)
            puffs.append(Puff(origin: Vec(center + pile.dice.span(-wide, wide), height, (pile.dice.unit() < 0.5 ? -1 : 1) * pile.dice.span(1.6, 3)),
                              velocity: out * (ground ? pile.dice.span(3, 8.5) : pile.dice.span(0.6, 2.4)) + Vec(0, pile.dice.span(0.1, 1.3), 0),
                              size: pile.dice.span(1.6, ground ? 3.6 : 2.8), delay: ground ? pile.dice.span(0.35, 1.6) : pile.dice.span(0, 0.6),
                              life: pile.dice.span(3.2, 6)))
        }
        emit(puffs, time)
    }

    private func lattice(_ nx: Int, _ ny: Int, _ nz: Int, _ at: (Int, Int, Int) -> Vec) -> (Int, Int, Int) -> [Vec] {
        var points: [Vec] = []
        for k in 0...nz { for j in 0...ny { for i in 0...nx { points.append(at(i, j, k)) } } }
        return { i, j, k in
            (0..<8).map { n in
                points[((k + (n >> 2)) * (ny + 1) + j + ((n >> 1) & 1)) * (nx + 1) + i + (n & 1)]
            }
        }
    }

    private func wall(_ pile: Pile, _ center: Float) {
        let nx = 9, ny = 9, nz = 3
        let cells = lattice(nx, ny, nz) { i, j, k in
            var p = Vec(center - 5 + 10 * Float(i) / Float(nx), 7.1 * Float(j) / Float(ny), -1.96 + 3.92 * Float(k) / Float(nz))
            let shift = pile.dice.ball() * Vec(0.3, 0.22, 0.3)
            if i > 0 && i < nx { p.x += shift.x }
            if j > 0 && j < ny { p.y += shift.y }
            if k > 0 && k < nz { p.z += shift.z }
            return p
        }
        for j in 0..<ny {
            for i in 0..<nx {
                for k in 0..<nz {
                    let tint = base * pile.dice.span(0.82, 1.12) * (0.7 + 0.045 * Float(j))
                    pile.add(cells(i, j, k), tint, carved: k == 0 ? 0 : k == nz - 1 ? 1 : -1)
                    let c = pile.chunks[pile.chunks.count - 1]
                    let inner = abs(c.position.x - center) - c.half.x
                    let limit = i == 0 || i == nx - 1 ? pile.dice.span(1.2, 4.6) : 0
                    if inner > laneHalf + 0.05 && c.position.y < limit { pile.chunks[pile.chunks.count - 1].fixed = true }
                }
            }
        }
        for i in 0..<6 {
            for side: Float in [-1, 1] {
                let x = center - 4.17 + Float(i) * 1.667
                let corners = (0..<8).map { n in
                    Vec(x + (n & 1 == 0 ? -0.54 : 0.54), n & 2 == 0 ? 7.1 : 8.05, side * 1.7 + (n & 4 == 0 ? -0.33 : 0.33)) + pile.dice.ball() * 0.05
                }
                pile.add(corners, base * pile.dice.span(1, 1.2), carved: side < 0 ? 0 : 1)
            }
        }
    }

    private func tower(_ pile: Pile, _ center: Float, _ index: Int) {
        let peaked = index == 4 || index == 5
        let top: Float = peaked ? 12.9 : 11
        let axis = Vec(center, 0, 0)
        let count = 11, rows = peaked ? 13 : 11
        func ring(_ i: Int) -> Float { Float(i % count) * 2 * Float.pi / Float(count) }
        var shifts: [Float] = []
        for _ in 0..<((rows + 1) * count * 2) { shifts.append(pile.dice.span(-1, 1)) }
        let shell = lattice(count, rows, 1) { i, j, k in
            let s = (j * count + i % count) * 2
            let angle = ring(i) + shifts[s] * 0.13
            var y = top * Float(j) / Float(rows)
            if j > 0 && j < rows { y += shifts[s + 1] * 0.24 }
            let outer: Float = j == 0 ? 2.85 : j == rows ? 2.86 : 2.5
            let r = k == 0 ? 1.25 : outer
            return axis + Vec(sin(angle) * r, y, cos(angle) * r)
        }
        for j in 0..<rows {
            let tone = 0.76 + 0.24 * Float(j) / Float(rows)
            for i in 0..<count {
                pile.add(shell(i, j, 0), base * pile.dice.span(0.85, 1.12) * tone, carved: 1, curve: axis)
                let limit = 1.5 + 1.0 * sin(Float(i) * 1.9 + center) + pile.dice.span(-0.3, 0.5)
                if j == 0 || pile.chunks[pile.chunks.count - 1].position.y < limit { pile.chunks[pile.chunks.count - 1].fixed = true }
            }
            for q in 0..<4 {
                let sx: Float = q & 1 == 0 ? -1 : 1, sz: Float = q & 2 == 0 ? -1 : 1
                let y = top * Float(j) / Float(rows)
                let corners = (0..<8).map { n in
                    axis + Vec(sx * (n & 1 == 0 ? 0.02 : 0.86), y + (n & 2 == 0 ? 0 : top / Float(rows) - 0.04), sz * (n & 4 == 0 ? 0.02 : 0.86)) + pile.dice.ball() * 0.02
                }
                pile.add(corners, base * pile.dice.span(0.55, 0.8))
                if j == 0 { pile.chunks[pile.chunks.count - 1].fixed = true }
            }
        }
        if peaked {
            let slate = Vec(0.042, 0.085, 0.125)
            let roof = lattice(9, 4, 1) { i, j, k in
                let t = Float(j) / 4
                let r = (3.2 * (1 - t) + 0.12) * (k == 0 ? 0.62 : 1)
                let angle = Float(i % 9) * 2 * Float.pi / 9
                return axis + Vec(sin(angle) * r, 13.2 + 5.5 * t - (k == 0 ? 0.25 : 0), cos(angle) * r)
            }
            for j in 0..<4 { for i in 0..<9 { pile.add(roof(i, j, 0), slate * pile.dice.span(0.85, 1.35)) } }
        } else {
            for i in 0..<8 {
                let a = Float(i) * Float.pi / 4
                let out = Vec(sin(a), 0, cos(a)), side = Vec(cos(a), 0, -sin(a))
                let corners = (0..<8).map { n in
                    axis + out * (n & 4 == 0 ? 2.35 : 2.88) + side * (n & 1 == 0 ? -0.53 : 0.53) + Vec(0, n & 2 == 0 ? 11 : 12.1, 0)
                }
                pile.add(corners, base * pile.dice.span(1, 1.15), carved: 1, curve: axis)
            }
        }
    }

    private func plan(_ pile: Pile, _ index: Int, _ center: Float, _ point: Vec, _ normal: Vec) {
        for i in pile.chunks.indices {
            let c = pile.chunks[i]
            if c.fixed {
                field.deposit(c.position.x, c.position.z, max(c.half.x, c.half.z) * 0.8, c.position.y + c.half.y)
                continue
            }
            let dx = c.position.x - center
            let height = c.position.y
            var goal = Vec(0, 0.35, 0)
            if index < 2 {
                let side: Float = abs(dx) < 0.8 ? (pile.dice.unit() < 0.5 ? -1 : 1) : (dx < 0 ? -1 : 1)
                let away: Float = pile.dice.unit() < 0.42 ? normal.z : -normal.z
                let face: Float = abs(c.position.z) > 0.8 ? (c.position.z < 0 ? -1 : 1) : away
                goal.x = center + side * pile.dice.span(4.1, 7.6)
                goal.z = face * (2.9 + height * 0.42 * pile.dice.unit() + pile.dice.span(0, 1.7))
                if pile.dice.unit() < 0.12 {
                    goal.x = center + side * 4.35
                    goal.z = pile.dice.span(-2, 2)
                }
            } else {
                let lean = height * 0.16
                goal.x = center + dx * pile.dice.span(0.8, 1.5) - normal.x * lean + pile.dice.span(-0.6, 0.6)
                let face: Float = c.position.z == 0 || pile.dice.unit() < 0.2 ? -normal.z : c.position.z
                goal.z = (face < 0 ? -1 : 1) * (2.7 + pile.dice.unit() * (1 + height * 0.42)) - normal.z * lean
                goal.x = clearOfLanes(goal.x, 0.6)
            }
            pile.launch(i, to: goal)
            let distance = simd_length(c.position - point)
            pile.chunks[i].delay = min(0.55, max(0, distance - 1.3) * 0.075) + pile.dice.span(0, 0.1)
        }
        let order = pile.chunks.indices.filter { !pile.chunks[$0].fixed }.sorted { pile.chunks[$0].position.y < pile.chunks[$1].position.y }
        for (n, i) in order.enumerated() {
            let c = pile.chunks[i]
            for j in order[..<n] {
                let under = pile.chunks[j]
                if c.position.y - under.position.y < 1.5, abs(c.position.x - under.position.x) < 0.6, abs(c.position.z - under.position.z) < 0.6 {
                    pile.chunks[i].delay = min(pile.chunks[i].delay, under.delay + 0.07)
                }
            }
        }
    }

    private func spall(_ center: Float, _ point: Vec, _ normal: Vec, _ time: Double) {
        let pile = Pile(center: center, seed: serial &* 104729)
        let side = simd_cross(Vec(0, 1, 0), normal)
        for _ in 0..<16 {
            let place = point + normal * 0.15 + (side * pile.dice.span(-0.6, 0.6) + Vec(0, pile.dice.span(-0.5, 0.5), 0))
            pile.rock(place, pile.dice.span(0.05, 0.155), base * pile.dice.span(0.75, 1.15))
            let i = pile.chunks.count - 1
            pile.chunks[i].velocity = normal * pile.dice.span(1.5, 6.5) + side * pile.dice.span(-2.6, 2.6) + Vec(0, pile.dice.span(-0.5, 4), 0)
            pile.chunks[i].spin = pile.dice.ball() * 14
        }
        if let device { pile.finish(device, stone, shadows: false) }
        container.addChildNode(pile.node)
        spalls.append(pile)
        if spalls.count > 24 { spalls.removeFirst().node.removeFromParentNode() }
        var puffs: [Puff] = []
        for _ in 0..<10 {
            puffs.append(Puff(origin: point + normal * 0.2, velocity: normal * pile.dice.span(0.8, 4.2) + side * pile.dice.span(-1.3, 1.3) + Vec(0, pile.dice.span(-0.5, 1.4), 0),
                              size: pile.dice.span(0.6, 1.5), delay: pile.dice.span(0, 0.08), life: pile.dice.span(1, 2.2)))
        }
        emit(puffs, time)
    }

    private func crater(_ index: Int, _ center: Float, _ point: Vec, _ normal: Vec) {
        var dice = Dice(state: serial &* 15485863)
        var vertices: [StoneVertex] = []
        let angle = atan2(normal.x, normal.z)
        let radius = dice.span(0.62, 0.95)
        func place(_ u: Float, _ v: Float, _ lift: Float) -> Vec {
            let y = max(0.05, point.y + v)
            if index < 2 { return Vec(point.x + u * normal.z, y, point.z + normal.z * lift) }
            let a = angle + u / 2.5
            return Vec(center + sin(a) * (2.5 + lift), y, cos(a) * (2.5 + lift))
        }
        func face(_ a: Vec, _ b: Vec, _ c: Vec, _ tint: Vec) {
            var n = simd_cross(b - a, c - a)
            guard simd_length_squared(n) > 1e-14 else { return }
            n = simd_normalize(n)
            let flip = simd_dot(n, normal) < 0
            if flip { n = -n }
            for p in flip ? [a, c, b] : [a, b, c] {
                vertices.append(StoneVertex(point: p, normal: n, tint: SIMD4(tint, 1), uv: SIMD2(p.x + p.z + 1000, p.y)))
            }
        }
        let count = 18
        let radii: [Float] = [0.3, 0.62, 0.86, 1.12]
        let lifts: [Float] = [0.035, 0.07, 0.17, 0.012]
        let tones: [Float] = [0.16, 0.34, 0.72, 1.0]
        var rings: [[Vec]] = []
        let edge = (0..<count).map { _ in dice.span(0.74, 1.22) }
        for r in 0..<4 {
            rings.append((0..<count).map { i in
                let a = Float(i) * 2 * Float.pi / Float(count)
                let size = radius * radii[r] * (1 + (edge[i] - 1) * Float(r + 1) / 4)
                return place(cos(a) * size, sin(a) * size, lifts[r] + (r == 3 ? 0 : dice.span(0, 0.03)))
            })
        }
        let core = place(0, 0, 0.03)
        for i in 0..<count {
            let next = (i + 1) % count
            face(core, rings[0][i], rings[0][next], base * tones[0])
            for r in 0..<3 {
                let tint = base * tones[r + 1] * dice.span(0.8, 1.15)
                face(rings[r][i], rings[r + 1][i], rings[r + 1][next], tint)
                face(rings[r][i], rings[r + 1][next], rings[r][next], tint * dice.span(0.85, 1.1))
            }
        }
        func crack(_ start: SIMD2<Float>, _ heading: Float, _ length: Float, _ width: Float, _ depth: Int) {
            var spot = start, way = heading
            let parts = 7
            for s in 0..<parts {
                way += dice.span(-0.55, 0.55)
                let next = spot + SIMD2(cos(way), sin(way)) * length / Float(parts)
                let cross = SIMD2(-sin(way), cos(way))
                let a = width * (1 - Float(s) / Float(parts)), b = width * (1 - Float(s + 1) / Float(parts))
                let p = spot + cross * a, q = spot - cross * a, r = next + cross * b, t = next - cross * b
                let tint = Vec(0.018, 0.018, 0.02)
                face(place(p.x, p.y, 0.03), place(q.x, q.y, 0.03), place(r.x, r.y, 0.03), tint)
                face(place(q.x, q.y, 0.03), place(t.x, t.y, 0.03), place(r.x, r.y, 0.03), tint)
                if depth > 0 && s == 3 { crack(next, way + (dice.unit() < 0.5 ? -0.8 : 0.8), length * 0.5, a * 0.7, 0) }
                spot = next
            }
        }
        for i in 0..<7 {
            let a = (Float(i) + dice.span(-0.3, 0.3)) * 2 * Float.pi / 7
            crack(SIMD2(cos(a), sin(a)) * radius * 0.9, a, dice.span(0.7, 1.9), dice.span(0.025, 0.05), 1)
        }
        guard let device, let buffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<StoneVertex>.stride, options: .storageModeShared) else { return }
        let geometry = stoneGeometry(stoneSources(buffer, vertices.count), vertices.count, stone)
        let reach = Vec(repeating: 4)
        geometry.boundingBox = (SCNVector3(point - reach), SCNVector3(point + reach))
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        container.addChildNode(node)
        craters[index, default: []].append(node)
        if craters[index]!.count > 8 { craters[index]!.removeFirst().removeFromParentNode() }
    }

    private func dust(_ puffs: [Puff]) -> (SCNNode, SCNMaterial) {
        var vertices: [StoneVertex] = []
        var low = Vec(repeating: 1000), high = Vec(repeating: -1000)
        for (n, puff) in puffs.enumerated() {
            let info = SIMD4(puff.size, puff.delay, puff.life, Float((n * 37) % 101) / 101)
            for corner in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, -1), SIMD2(1, 1), SIMD2(-1, 1)] {
                vertices.append(StoneVertex(point: puff.origin, normal: puff.velocity, tint: info, uv: corner))
            }
            low = simd_min(low, puff.origin - 10)
            high = simd_max(high, puff.origin + 10)
        }
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        material.blendMode = .alpha
        material.shaderModifiers = [.geometry: dustVertex, .fragment: dustFragment]
        material.setValue(NSNumber(value: Float(0)), forKey: "dustAge")
        let node = SCNNode()
        node.castsShadow = false
        node.renderingOrder = 20
        if let device, let buffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<StoneVertex>.stride, options: .storageModeShared) {
            let geometry = stoneGeometry(stoneSources(buffer, vertices.count), vertices.count, material)
            geometry.boundingBox = (SCNVector3(low), SCNVector3(high))
            node.geometry = geometry
        }
        return (node, material)
    }

    private func emit(_ puffs: [Puff], _ time: Double) {
        let (node, material) = dust(puffs)
        container.addChildNode(node)
        let length = puffs.map { $0.delay + $0.life }.max() ?? 0
        clouds.append(Cloud(node: node, material: material, start: time, length: Double(length)))
        if clouds.count > 20 { clouds.removeFirst().node.removeFromParentNode() }
    }

    private func warm() {
        guard let device else { return }
        let (haze, _) = dust([Puff(origin: Vec(0, -30, 0), velocity: .zero, size: 0, delay: 1, life: 1)])
        let blank = [StoneVertex](repeating: StoneVertex(point: Vec(0, -30, 0), normal: Vec(0, 1, 0), tint: .one, uv: .zero), count: 3)
        guard let buffer = device.makeBuffer(bytes: blank, length: 3 * MemoryLayout<StoneVertex>.stride, options: .storageModeShared) else { return }
        let block = SCNNode(geometry: stoneGeometry(stoneSources(buffer, 3), 3, stone))
        for node in [haze, block] {
            node.geometry?.boundingBox = (SCNVector3(-60, -30, -60), SCNVector3(60, 20, 60))
            container.addChildNode(node)
            warmNodes.append(node)
        }
    }
}
