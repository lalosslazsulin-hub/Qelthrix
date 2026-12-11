import Foundation
import MetalKit
import simd

// Matches NodeInstance in visualization_shaders.metal
struct GPUInstanceData {
    var position: SIMD2<Float>
    var radius: Float
    var colorHex: UInt32
}

struct RendererUniforms {
    var viewportSize: SIMD2<Float>
    var cameraOffset: SIMD2<Float> = .zero
    var cameraZoom: Float = 1.0
}

final class QelthrixMetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    
    // Pointer to our C simulation engine
    private var engine: UnsafeMutablePointer<QxTimelineEngine>
    private var instanceBuffer: MTLBuffer?
    private var instanceCapacity: Int = 1024
    
    var cameraOffset: SIMD2<Float> = .zero
    var cameraZoom: Float = 1.0
    var isPlaying: Bool = true
    
    init?(mtkView: MTKView, engine: UnsafeMutablePointer<QxTimelineEngine>) {
        guard let device = mtkView.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else {
            return nil
        }
        
        self.device = device
        self.commandQueue = queue
        self.engine = engine
        
        mtkView.device = device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "qelthrix_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "qelthrix_fragment")
        descriptor.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat
        
        // Enable alpha blending for smooth circle edges
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].rgbBlendOperation = .add
        descriptor.colorAttachments[0].alphaBlendOperation = .add
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else {
            return nil
        }
        self.pipelineState = pipeline
        
        // Allocate shared-memory buffer (zero-copy between CPU & GPU on Apple Silicon)
        self.instanceBuffer = device.makeBuffer(
            length: MemoryLayout<GPUInstanceData>.stride * instanceCapacity,
            options: .storageModeShared
        )
        
        super.init()
        mtkView.delegate = self
    }
    
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    
    func draw(in view: MTKView) {
        let dt: Float = 1.0 / Float(view.preferredFramesPerSecond)
        
        // 1. Advance timeline & C physics simulation
        if isPlaying {
            let nextTime = engine.pointee.current_time + 3600 // Advance 1 hour per frame
            if nextTime <= engine.pointee.max_time {
                qx_engine_seek(engine, nextTime)
            }
        }
        qx_engine_step_physics(engine, dt)
        
        // 2. Pack active C nodes into the Metal buffer
        let totalNodes = Int(engine.pointee.node_count)
        guard totalNodes > 0, let cNodes = engine.pointee.nodes else { return }
        
        ensureBufferCapacity(totalNodes)
        guard let bufferPtr = instanceBuffer?.contents().bindMemory(to: GPUInstanceData.self, capacity: totalNodes) else {
            return
        }
        
        var activeCount = 0
        for i in 0..<totalNodes {
            let node = cNodes[i]
            if node.active {
                bufferPtr[activeCount] = GPUInstanceData(
                    position: SIMD2<Float>(node.x, node.y),
                    radius: node.radius,
                    colorHex: node.color_hex
                )
                activeCount += 1
            }
        }
        
        guard activeCount > 0,
              let drawable = view.currentDrawable,
              let passDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor) else {
            return
        }
        
        // 3. Encode instanced Metal draw call
        var uniforms = RendererUniforms(
            viewportSize: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            cameraOffset: cameraOffset,
            cameraZoom: cameraZoom
        )
        
        encoder.setRenderPipelineState(pipelineState)
        encoder.setVertexBuffer(instanceBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<RendererUniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: activeCount)
        encoder.endEncoding()
        
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
    
    private func ensureBufferCapacity(_ needed: Int) {
        guard needed > instanceCapacity else { return }
        while instanceCapacity < needed { instanceCapacity *= 2 }
        instanceBuffer = device.makeBuffer(
            length: MemoryLayout<GPUInstanceData>.stride * instanceCapacity,
            options: .storageModeShared
        )
    }
}
