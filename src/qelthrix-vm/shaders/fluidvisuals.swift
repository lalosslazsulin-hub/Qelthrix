import Metal
import simd

struct FluidUniforms {
    var time: Float
    var resolution: SIMD2<Float>
    var fluidAlpha: Float
    var creationIntensity: Float
    var primaryColor: SIMD3<Float>
    var secondaryColor: SIMD3<Float>
    var attractorCount: Int32
}

struct FluidAttractor {
    var position: SIMD2<Float> // Normalized [0, 1]
    var weight: Float
}

final class FluidEffectPass {
    private let pipelineState: MTLRenderPipelineState
    private var smoothedAlpha: Float = 0.0
    private var smoothedIntensity: Float = 0.0

    init(device: MTLDevice, library: MTLLibrary, pixelFormat: MTLPixelFormat) throws {
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "fluidVertex")
        desc.fragmentFunction = library.makeFunction(name: "fluidFragment")
        desc.colorAttachments[0].pixelFormat = pixelFormat

        // Premultiplied alpha blending over your canvas background
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
    }

    func encode(
        into encoder: MTLRenderCommandEncoder,
        time: Float,
        viewportSize: CGSize,
        totalActiveFiles: Int,
        newlyCreatedFiles: Int,
        attractors: [FluidAttractor],
        primaryColor: SIMD3<Float> = SIMD3(0.18, 0.45, 0.95),
        secondaryColor: SIMD3<Float> = SIMD3(0.05, 0.85, 0.65)
    ) {
        // 1. Trigger strictly when > 10 files are applied (smooth ramp from 10 -> 18)
        let targetAlpha: Float = totalActiveFiles > 10
            ? min(Float(totalActiveFiles - 10) / 8.0, 1.0)
            : 0.0

        // 2. Scale strength based on how many files were created (saturates around 40 created files)
        let targetIntensity: Float = totalActiveFiles > 10
            ? min(Float(newlyCreatedFiles) / 40.0, 1.5)
            : 0.0

        // Exponential damping for smooth transitions when scrubbing
        smoothedAlpha += (targetAlpha - smoothedAlpha) * 0.12
        smoothedIntensity += (targetIntensity - smoothedIntensity) * 0.12

        // Skip GPU draw call completely when invisible
        guard smoothedAlpha > 0.001 else { return }

        let cappedAttractors = Array(attractors.prefix(16))
        var uniforms = FluidUniforms(
            time: time,
            resolution: SIMD2(Float(viewportSize.width), Float(viewportSize.height)),
            fluidAlpha: smoothedAlpha,
            creationIntensity: smoothedIntensity,
            primaryColor: primaryColor,
            secondaryColor: secondaryColor,
            attractorCount: Int32(cappedAttractors.count)
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<FluidUniforms>.stride, index: 0)

        if !cappedAttractors.isEmpty {
            cappedAttractors.withUnsafeBytes { ptr in
                encoder.setFragmentBytes(ptr.baseAddress!, length: ptr.count, index: 1)
            }
        }

        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
