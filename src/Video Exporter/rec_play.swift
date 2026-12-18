import Foundation
import AVFoundation
import Metal
import CoreVideo

public final class QelthrixScreenRecorder {
    public enum RecorderError: Error {
        case writerSetupFailed
        case pixelBufferPoolUnavailable
        case textureDimensionMismatch
        case notRecording
    }

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?

    private let renderQueue = DispatchQueue(label: "com.qelthrix.screenrecorder", qos: .userInitiated)
    private var isRecording = false
    private var frameIndex: Int64 = 0
    private var fps: Int32 = 60
    private var targetSize: CGSize = .zero

    public init() {}

    /// Starts an offline or real-time .mp4 recording session.
    public func startRecording(outputURL: URL, width: Int, height: Int, fps: Int32 = 60) throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
            throw RecorderError.writerSetupFailed
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: width * height * 12,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let sourcePixelBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: sourcePixelBufferAttributes
        )

        guard writer.canAdd(input) else {
            throw RecorderError.writerSetupFailed
        }

        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        self.assetWriter = writer
        self.videoInput = input
        self.pixelBufferAdaptor = adaptor
        self.targetSize = CGSize(width: width, height: height)
        self.fps = fps
        self.frameIndex = 0
        self.isRecording = true
    }

    /// Appends a single rendered Metal texture (BGRA8Unorm) to the video stream.
    public func appendFrame(from texture: MTLTexture) throws {
        guard isRecording,
              let input = videoInput,
              let adaptor = pixelBufferAdaptor else {
            throw RecorderError.notRecording
        }

        guard texture.width == Int(targetSize.width),
              texture.height == Int(targetSize.height) else {
            throw RecorderError.textureDimensionMismatch
        }

        while !input.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: 0.002)
        }

        guard let pool = adaptor.pixelBufferPool else {
            throw RecorderError.pixelBufferPoolUnavailable
        }

        var pixelBufferOut: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
        guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
            throw RecorderError.pixelBufferPoolUnavailable
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        if let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            let region = MTLRegionMake2D(0, 0, texture.width, texture.height)
            texture.getBytes(baseAddress, bytesPerRow: bytesPerRow, from: region, mipmapLevel: 0)
        }

        let presentationTime = CMTime(value: frameIndex, timescale: fps)
        adaptor.append(pixelBuffer, withPresentationTime: presentationTime)
        frameIndex += 1
    }

    /// Finalizes the .mp4 file and releases writer resources.
    public func stopRecording() async throws -> URL? {
        guard isRecording,
              let writer = assetWriter,
              let input = videoInput else {
            throw RecorderError.notRecording
        }

        isRecording = false
        input.markAsFinished()

        await writer.finishWriting()
        let outputURL = writer.outputURL

        self.assetWriter = nil
        self.videoInput = nil
        self.pixelBufferAdaptor = nil

        return writer.status == .completed ? outputURL : nil
    }
}
