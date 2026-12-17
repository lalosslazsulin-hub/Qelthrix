import Foundation
import Metal
import MetalKit
import SwiftUI

public enum QxTarget: Hashable, Identifiable {
    case githubRepo(owner: String, name: String)
    case gitlabGroup(fullPath: String)

    public var id: String {
        switch self {
        case .githubRepo(let owner, let name): return "gh:\(owner)/\(name)"
        case .gitlabGroup(let fullPath): return "gl:\(fullPath)"
        }
    }

    public var title: String {
        switch self {
        case .githubRepo(let owner, let name): return "\(owner)/\(name)"
        case .gitlabGroup(let fullPath): return fullPath
        }
    }
}

public struct QxCommitRecord: Identifiable, Hashable {
    public let id: String
    public let timestamp: TimeInterval
    public let author: String
    public let projectPrefix: String
    public let filePaths: [String]
}

struct QxFileNode {
    var path: String
    var position: SIMD2<Float>
    var velocity: SIMD2<Float> = .zero
    var color: SIMD4<Float>
    var radius: Float
    var pulse: Float = 1.0
}

struct QxContributorBeam {
    var name: String
    var position: SIMD2<Float>
    var target: SIMD2<Float>
    var color: SIMD4<Float>
    var life: Float = 1.0
}

struct QxVertex {
    var position: SIMD2<Float>
    var color: SIMD4<Float>
}

@MainActor
public final class QxVisualizerEngine: NSObject, ObservableObject, MTKViewDelegate {
    @Published public var currentTimestamp: TimeInterval = 0
    @Published public var isPlaying: Bool = true
    @Published public var playbackSpeed: Double = 86_400 // 1 day per second
    @Published public var activeFileCount: Int = 0
    @Published public var activeContributorCount: Int = 0

    private var commits: [QxCommitRecord] = []
    private var cursor: Int = 0
    private var startTime: TimeInterval = 0
    private var endTime: TimeInterval = 0
    private var nodes: [String: QxFileNode] = [:]
    private var contributors: [String: QxContributorBeam] = [:]
    private var pipelineState: MTLRenderPipelineState?
    private var commandQueue: MTLCommandQueue?
    public var onFrameRendered: ((MTLTexture, MTLCommandQueue) -> Void)?

    public func load(target: QxTarget, commits: [QxCommitRecord]) {
        self.commits = commits.sorted { $0.timestamp < $1.timestamp }
        self.nodes.removeAll()
        self.contributors.removeAll()
        self.cursor = 0
        self.startTime = self.commits.first?.timestamp ?? 0
        self.endTime = self.commits.last?.timestamp ?? 0
        self.currentTimestamp = self.startTime
        self.activeFileCount = 0
        self.activeContributorCount = 0
    }

    public func seek(to timestamp: TimeInterval) {
        let clamped = min(max(timestamp, startTime), endTime)
        if clamped < currentTimestamp {
            nodes.removeAll()
            contributors.removeAll()
            cursor = 0
        }
        currentTimestamp = clamped
        ingestUpToCurrentTime()
    }

    func attachMetal(to view: MTKView) {
        guard let device = view.device ?? MTLCreateSystemDefaultDevice() else { return }
        view.device = device
        view.framebufferOnly = false
        view.clearColor = MTLClearColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
        commandQueue = device.makeCommandQueue()
        buildPipeline(device: device, pixelFormat: view.colorPixelFormat)
    }

    private func buildPipeline(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct VertexIn { float2 pos; float4 color; };
        struct VertexOut { float4 pos [[position]]; float4 color; };
        vertex VertexOut qx_vert(const device VertexIn* v [[buffer(0)]], uint vid [[vertex_id]]) {
            VertexOut out;
            out.pos = float4(v[vid].pos, 0.0, 1.0);
            out.color = v[vid].color;
            return out;
        }
        fragment float4 qx_frag(VertexOut in [[stage_in]]) { return in.color; }
        """
        guard let lib = try? device.makeLibrary(source: source, options: nil),
              let vert = lib.makeFunction(name: "qx_vert"),
              let frag = lib.makeFunction(name: "qx_frag") else { return }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vert
        desc.fragmentFunction = frag
        desc.colorAttachments[0].pixelFormat = pixelFormat
        pipelineState = try? device.makeRenderPipelineState(descriptor: desc)
    }

    private func deterministicColor(for seed: String) -> SIMD4<Float> {
        var hash: UInt64 = 1469598103934665603
        for byte in seed.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        let r = Float((hash & 0xFF)) / 255.0 * 0.65 + 0.30
        let g = Float(((hash >> 8) & 0xFF)) / 255.0 * 0.65 + 0.30
        let b = Float(((hash >> 16) & 0xFF)) / 255.0 * 0.65 + 0.30
        return SIMD4<Float>(r, g, b, 1.0)
    }

    private func ingestUpToCurrentTime() {
        while cursor < commits.count && commits[cursor].timestamp <= currentTimestamp {
            let commit = commits[cursor]
            let devColor = deterministicColor(for: commit.author)
            var lastPos = SIMD2<Float>.zero

            for rawPath in commit.filePaths {
                let scopedPath = commit.projectPrefix.isEmpty ? rawPath : "\(commit.projectPrefix)/\(rawPath)"
                let ext = URL(fileURLWithPath: rawPath).pathExtension
                let extColor = deterministicColor(for: ext.isEmpty ? "noext" : ext)
                let dirSeed = URL(fileURLWithPath: scopedPath).deletingLastPathComponent().path
                let angle = deterministicColor(for: dirSeed).x * .pi * 2.0
                let anchor = SIMD2<Float>(cos(angle) * 0.45, sin(angle) * 0.45)

                if var existing = nodes[scopedPath] {
                    existing.pulse = 1.6
                    existing.color = extColor
                    nodes[scopedPath] = existing
                    lastPos = existing.position
                } else {
                    let jitter = SIMD2<Float>(Float.random(in: -0.12...0.12), Float.random(in: -0.12...0.12))
                    let pos = anchor + jitter
                    nodes[scopedPath] = QxFileNode(path: scopedPath, position: pos, color: extColor, radius: 0.014)
                    lastPos = pos
                }
            }

            let spawn = SIMD2<Float>(cos(Float(cursor)) * 0.85, sin(Float(cursor)) * 0.85)
            contributors[commit.author] = QxContributorBeam(name: commit.author, position: spawn, target: lastPos, color: devColor, life: 1.0)
            cursor += 1
        }
        activeFileCount = nodes.count
        activeContributorCount = contributors.count
    }

    private func stepSimulation(dt: Float) {
        if isPlaying && currentTimestamp < endTime {
            currentTimestamp = min(endTime, currentTimestamp + Double(dt) * playbackSpeed)
            ingestUpToCurrentTime()
        }
        for key in nodes.keys {
            guard var node = nodes[key] else { continue }
            node.position += node.velocity * dt
            node.velocity *= 0.92
            node.pulse = max(1.0, node.pulse - dt * 1.5)
            nodes[key] = node
        }
        for key in contributors.keys {
            guard var dev = contributors[key] else { continue }
            dev.position += (dev.target - dev.position) * min(1.0, dt * 5.0)
            dev.life -= dt * 0.65
            if dev.life <= 0 { contributors.removeValue(forKey: key) } else { contributors[key] = dev }
        }
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        stepSimulation(dt: 1.0 / 60.0)
        guard let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let pipeline = pipelineState,
              let queue = commandQueue,
              let cmdBuffer = queue.makeCommandBuffer(),
              let encoder = cmdBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }

        var vertices: [QxVertex] = []
        vertices.reserveCapacity((nodes.count + contributors.count) * 6)

        for node in nodes.values {
            let r = node.radius * node.pulse
            let p = node.position
            let c = node.color
            vertices.append(contentsOf: [
                QxVertex(position: p + SIMD2(-r, -r), color: c),
                QxVertex(position: p + SIMD2( r, -r), color: c),
                QxVertex(position: p + SIMD2( r,  r), color: c),
                QxVertex(position: p + SIMD2(-r, -r), color: c),
                QxVertex(position: p + SIMD2( r,  r), color: c),
                QxVertex(position: p + SIMD2(-r,  r), color: c)
            ])
        }

        for dev in contributors.values {
            let c = SIMD4<Float>(dev.color.x, dev.color.y, dev.color.z, max(0, dev.life))
            let s: Float = 0.018
            let p = dev.position
            vertices.append(contentsOf: [
                QxVertex(position: p + SIMD2(-s,  0), color: c),
                QxVertex(position: p + SIMD2( 0, -s), color: c),
                QxVertex(position: p + SIMD2( s,  0), color: c),
                QxVertex(position: p + SIMD2(-s,  0), color: c),
                QxVertex(position: p + SIMD2( s,  0), color: c),
                QxVertex(position: p + SIMD2( 0,  s), color: c)
            ])
        }

        if !vertices.isEmpty {
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(vertices, length: MemoryLayout<QxVertex>.stride * vertices.count, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
        }
        encoder.endEncoding()
        cmdBuffer.present(drawable)
        cmdBuffer.addCompletedHandler { [weak self] _ in
            self?.onFrameRendered?(drawable.texture, queue)
        }
        cmdBuffer.commit()
    }
}

