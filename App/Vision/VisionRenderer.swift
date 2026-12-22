import FlightCore
import MetalKit
import simd
import SwiftUI

/// Local frame: x east, y up, z south, meters, origin at sea level below `origin`.
struct LocalFrame: Sendable {
    let origin: Coordinate
    func point(_ c: Coordinate, _ altitudeM: Double) -> SIMD3<Float> {
        let north = (c.latitude - origin.latitude) * 111_320
        let east = Geo.difference(c.longitude, origin.longitude) * 111_320 * cos(origin.latitude * .pi / 180)
        // Terrain drops below the horizon with distance.
        let drop = (north * north + east * east) / (2 * 6_371_000)
        return SIMD3(Float(east), Float(altitudeM - drop), Float(-north))
    }
    func coordinate(east: Double, north: Double) -> Coordinate {
        Coordinate(origin.latitude + north / 111_320, origin.longitude + east / (111_320 * cos(origin.latitude * .pi / 180)))
    }
}

struct VisionCamera {
    var position: SIMD3<Float>
    var matrix: simd_float4x4
    static let verticalFOV: Float = 42 * .pi / 180

    /// `pitch` and `bank` follow the aircraft: nose up and right wing down are positive.
    init(position: SIMD3<Float>, track: Double, attitude: Attitude, aspect: Float) {
        self.position = position
        let yaw = Float(track * .pi / 180), pitch = Float(attitude.pitch * .pi / 180), bank = Float(attitude.bank * .pi / 180)
        let flat = SIMD3<Float>(sin(yaw), 0, -cos(yaw)), side = SIMD3<Float>(cos(yaw), 0, sin(yaw)), sky = SIMD3<Float>(0, 1, 0)
        let forward = flat * cos(pitch) + sky * sin(pitch), top = sky * cos(pitch) - flat * sin(pitch)
        let right = side * cos(bank) - top * sin(bank), up = top * cos(bank) + side * sin(bank)
        let view = simd_float4x4(rows: [
            SIMD4(right, -dot(right, position)), SIMD4(up, -dot(up, position)), SIMD4(-forward, dot(forward, position)), SIMD4(0, 0, 0, 1),
        ])
        let near: Float = 15, far: Float = 130_000, y = 1 / tan(Self.verticalFOV / 2)
        let projection = simd_float4x4(rows: [
            SIMD4(y / aspect, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, far / (near - far), near * far / (near - far)), SIMD4(0, 0, -1, 0),
        ])
        matrix = projection * view
    }

    func project(_ p: SIMD3<Float>, in size: CGSize) -> CGPoint? {
        let q = matrix * SIMD4(p, 1)
        guard q.w > 15 else { return nil }
        return CGPoint(x: CGFloat(q.x / q.w + 1) / 2 * size.width, y: CGFloat(1 - q.y / q.w) / 2 * size.height)
    }
}

/// Shaders and states, made once. The app prepares them at launch, away from the main thread.
final class VisionPipeline: @unchecked Sendable {
    static let shared = VisionPipeline()
    let device: MTLDevice, queue: MTLCommandQueue
    let terrain, shape, sky: MTLRenderPipelineState
    let depth: MTLDepthStencilState

    /// Xcode compiles the shaders. Builds made on Linux carry the source instead.
    private static func library(_ device: MTLDevice) -> MTLLibrary? {
        if let compiled = device.makeDefaultLibrary() { return compiled }
        guard let file = Bundle.main.url(forResource: "Terrain", withExtension: "metal"), let source = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return try? device.makeLibrary(source: source, options: nil)
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = Self.library(device) else { return nil }
        func pipeline(_ v: String, _ f: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v)
            d.fragmentFunction = library.makeFunction(name: f)
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = 4
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .lessEqual
        ds.isDepthWriteEnabled = true
        guard let terrain = pipeline("terrain_vertex", "terrain_fragment"), let shape = pipeline("shape_vertex", "shape_fragment"),
              let sky = pipeline("sky_vertex", "sky_fragment"), let depth = device.makeDepthStencilState(descriptor: ds) else { return nil }
        self.device = device; self.queue = queue; self.terrain = terrain; self.shape = shape; self.sky = sky; self.depth = depth
    }
}

final class VisionRenderer: NSObject, MTKViewDelegate {
    struct Uniforms { var matrix: simd_float4x4; var eye: SIMD4<Float>; var params: SIMD4<Float>; var inverse: simd_float4x4 }
    struct Mesh: @unchecked Sendable {
        var frame: LocalFrame
        var version: Int
        var vertices: MTLBuffer
        var indices: MTLBuffer
        var count: Int
        var shapes: MTLBuffer?
        var shapeCount: Int
        var hasGaps: Bool
    }

    private var device: MTLDevice { gpu.device }
    private let gpu: VisionPipeline
    private let model: AppModel
    private var mesh: Mesh?
    /// Shown at once when the view opens again nearby.
    @MainActor private static var latest: Mesh?
    private var isBuilding = false
    private var lastBuild = Date.distantPast

    @MainActor
    init?(model: AppModel, view: MTKView) {
        guard let gpu = VisionPipeline.shared else { return nil }
        self.gpu = gpu
        self.model = model
        view.device = gpu.device
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = 4
        view.clearColor = MTLClearColor(red: 0.30, green: 0.52, blue: 0.74, alpha: 1)
        super.init()
        if let old = Self.latest, let fix = model.fix, Geo.distance(old.frame.origin, fix.coordinate) < 10 { mesh = old }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) { MainActor.assumeIsolated { render(view) } }

    @MainActor
    private func render(_ view: MTKView) {
        guard let eye = model.viewpoint(at: Date()), let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable, let buffer = gpu.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let fix = eye.fix
        rebuildIfNeeded(fix)
        if let mesh, view.drawableSize.height > 0 {
            // GPS altitude is often a few meters below the ground of the elevation model. The eye stays above
            // it, otherwise a parked aircraft looks at the terrain from below. The altitude tape is not changed.
            let ground = model.terrain.elevationM(fix.coordinate).map { max(0, $0) + 15 }
            let altitude = max(fix.altitudeFt * 0.3048, ground ?? -.infinity)
            let camera = VisionCamera(position: mesh.frame.point(fix.coordinate, altitude), track: eye.direction ?? 0,
                                      attitude: eye.attitude ?? Attitude(pitch: 0, bank: 0), aspect: Float(view.drawableSize.width / view.drawableSize.height))
            var u = Uniforms(matrix: camera.matrix, eye: SIMD4(camera.position, 1), params: SIMD4(0, 0, 0, 85_000), inverse: camera.matrix.inverse)
            encoder.setDepthStencilState(gpu.depth)
            encoder.setRenderPipelineState(gpu.sky)
            encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.setRenderPipelineState(gpu.terrain)
            encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
            encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint32, indexBuffer: mesh.indices, indexBufferOffset: 0)
            if let shapes = mesh.shapes {
                encoder.setRenderPipelineState(gpu.shape)
                encoder.setVertexBuffer(shapes, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.shapeCount)
            }
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    @MainActor
    private func rebuildIfNeeded(_ fix: Fix) {
        guard !isBuilding, Date().timeIntervalSince(lastBuild) > 1.5 else { return }
        let terrain = model.terrain, version = terrain.version
        if let mesh, Geo.distance(mesh.frame.origin, fix.coordinate) < 1.5, !(mesh.hasGaps && mesh.version != version) { return }
        isBuilding = true
        let center = fix.coordinate, device = device, box = BoundingBox(around: center, radiusNM: 22)
        var airports: [Airport] = [], obstacles: [Obstacle] = []
        for c in model.downloads.countries {
            airports += c.airports.filter { box.contains($0.coordinate) }
            obstacles += c.obstacles.filter { box.contains($0.coordinate) }
        }
        let a = airports, o = obstacles
        Task {
            let new = await Task.detached(priority: .userInitiated) {
                Self.build(center: center, terrain: terrain, version: version, airports: a, obstacles: o, device: device)
            }.value
            if let new { mesh = new; Self.latest = new }
            lastBuild = Date()
            isBuilding = false
        }
    }

    /// Two nested grids: 150 m cells close to the aircraft, 750 m cells out to 75 km.
    private static func build(center: Coordinate, terrain: TerrainStore, version: Int, airports: [Airport], obstacles: [Obstacle], device: MTLDevice) -> Mesh? {
        let frame = LocalFrame(origin: center), n = 200, missing: Float = -10_000
        var vertices: [Float] = [], indices: [UInt32] = [], hasGaps = false
        vertices.reserveCapacity(2 * (n + 1) * (n + 1) * 7)
        for (cell, isOuter) in [(150.0, false), (750.0, true)] {
            let base = UInt32(vertices.count / 7), half = Double(n) / 2 * cell
            var heights = [Double?](repeating: nil, count: (n + 1) * (n + 1)), points = [SIMD3<Float>](repeating: .zero, count: heights.count)
            for j in 0...n {
                for i in 0...n {
                    let c = frame.coordinate(east: Double(i) * cell - half, north: half - Double(j) * cell)
                    let h = terrain.elevationM(c), k = j * (n + 1) + i
                    if h == nil { hasGaps = true }
                    heights[k] = h
                    // The coarse grid sits slightly lower so it never covers the fine one.
                    points[k] = frame.point(c, max(0, h ?? 0) - (isOuter ? 25 : 0))
                }
            }
            for j in 0...n {
                for i in 0...n {
                    let k = j * (n + 1) + i
                    let west = points[j * (n + 1) + max(0, i - 1)], east = points[j * (n + 1) + min(n, i + 1)]
                    let north = points[max(0, j - 1) * (n + 1) + i], south = points[min(n, j + 1) * (n + 1) + i]
                    let normal = simd_normalize(simd_cross(south - north, east - west)), p = points[k]
                    vertices += [p.x, p.y, p.z, normal.x, normal.y, normal.z, heights[k].map { Float($0) } ?? missing]
                }
            }
            let hole = 14_000.0
            for j in 0..<n {
                for i in 0..<n {
                    let x = abs((Double(i) + 0.5) * cell - half), y = abs((Double(j) + 0.5) * cell - half)
                    if isOuter && x < hole && y < hole { continue }
                    let a = base + UInt32(j * (n + 1) + i), b = a + 1, c = a + UInt32(n + 1), d = c + 1
                    indices += [a, c, b, b, c, d]
                }
            }
        }
        var shapes: [Float] = []
        func triangle(_ p: [SIMD3<Float>], _ color: SIMD4<Float>) { for q in p { shapes += [q.x, q.y, q.z, color.x, color.y, color.z, color.w] } }
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ color: SIMD4<Float>) { triangle([a, b, c], color); triangle([a, c, d], color) }

        for airport in airports {
            for (r, heading, length) in runways(airport) {
                let width = max(18, r.widthM ?? 25) / 1852 / 2, steps = 12
                let start = r.threshold!, grass = [2, 13].contains(r.surface ?? -1)
                let color: SIMD4<Float> = r.isClosed ? SIMD4(0.8, 0.25, 0.2, 1) : grass ? SIMD4(0.45, 0.62, 0.32, 1) : SIMD4(0.36, 0.38, 0.41, 1)
                func edge(_ s: Int, _ side: Double, _ w: Double) -> SIMD3<Float> {
                    let along = Geo.destination(start, bearing: heading, distance: length / 1852 * Double(s) / Double(steps))
                    let c = Geo.destination(along, bearing: heading + side, distance: w)
                    return frame.point(c, (terrain.elevationM(along) ?? (airport.elevationFt ?? 0) * 0.3048) + 2)
                }
                for s in 0..<steps {
                    quad(edge(s, -90, width), edge(s, 90, width), edge(s + 1, 90, width), edge(s + 1, -90, width), color)
                    if !grass && s % 2 == 0 {
                        let lift = SIMD3<Float>(0, 0.6, 0)
                        quad(edge(s, -90, 0.0005) + lift, edge(s, 90, 0.0005) + lift, edge(s + 1, 90, 0.0005) + lift, edge(s + 1, -90, 0.0005) + lift, SIMD4(1, 1, 1, 1))
                    }
                }
            }
        }
        for o in obstacles {
            guard let ground = terrain.elevationM(o.coordinate) ?? o.elevationFt.map({ $0 * 0.3048 }) else { continue }
            let base = frame.point(o.coordinate, ground), top = base + SIMD3(0, Float(o.heightFt * 0.3048), 0), w: Float = 12
            let red = SIMD4<Float>(1, 0.35, 0.25, 1)
            triangle([base + SIMD3(-w, 0, 0), base + SIMD3(w, 0, 0), top], red)
            triangle([base + SIMD3(0, 0, -w), base + SIMD3(0, 0, w), top], red)
        }
        guard let v = device.makeBuffer(bytes: vertices, length: vertices.count * 4), let i = device.makeBuffer(bytes: indices, length: indices.count * 4) else { return nil }
        return Mesh(frame: frame, version: version, vertices: v, indices: i, count: indices.count,
                    shapes: shapes.isEmpty ? nil : device.makeBuffer(bytes: shapes, length: shapes.count * 4), shapeCount: shapes.count / 7, hasGaps: hasGaps)
    }

    /// Only runways whose threshold, heading and length are published are drawn. One direction per strip.
    static func runways(_ a: Airport) -> [(Runway, heading: Double, length: Double)] {
        var out: [(Runway, heading: Double, length: Double)] = []
        for r in a.runways {
            guard r.threshold != nil, let h = r.trueHeading, let l = r.lengthM, l > 0 else { continue }
            if out.contains(where: { abs(Geo.difference($0.heading, h + 180)) < 3 && abs($0.length - l) < 5 && Geo.distance($0.0.threshold!, r.threshold!) * 1852 > l * 0.7 }) { continue }
            out.append((r, h, l))
        }
        return out
    }
}

struct TerrainView: UIViewRepresentable {
    @Environment(AppModel.self) private var model
    var isPaused = false
    var framesPerSecond = 60
    /// Fewer pixels save power.
    var isSharp = true
    final class Holder { var renderer: VisionRenderer? }
    func makeCoordinator() -> Holder { Holder() }
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        context.coordinator.renderer = VisionRenderer(model: model, view: view)
        view.delegate = context.coordinator.renderer
        view.isAccessibilityElement = false
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {
        if view.isPaused != isPaused { view.isPaused = isPaused }
        if view.preferredFramesPerSecond != framesPerSecond { view.preferredFramesPerSecond = framesPerSecond }
        let scale = min(isSharp ? 3 : 1.4, max(1, context.environment.displayScale))
        if view.contentScaleFactor != scale { view.contentScaleFactor = scale }
    }
    static func dismantleUIView(_ view: MTKView, coordinator: Holder) { view.isPaused = true; view.delegate = nil }
}
