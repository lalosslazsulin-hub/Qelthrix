import AVFoundation
import CoreVideo
import Metal
import MetalKit
import SwiftUI

enum VisualizationSource {
    case githubRepo(owner: String, repo: String)
    case gitlabGroup(groupPath: String)

    var slug: String {
        switch self {
        case .githubRepo(let owner, let repo):
            return "github-\(owner)-\(repo)"
        case .gitlabGroup(let groupPath):
            return "gitlab-\(groupPath.replacingOccurrences(of: "/", with: "-"))"
        }
    }
}

@MainActor
final class QelthrixScreenRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var recordedFrames: Int = 0
    @Published private(set) var lastSavedURL: URL?

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var frameIndex: Int64 = 0
    private var fps: Int32 = 60
    private var videoSize: CGSize = .zero
    private var activeOutputURL: URL?

    func startRecording(
        source: VisualizationSource,
        width: Int,
        height: Int,
        fps: Int32 = 60,
        outputDirectory: URL? = nil
    ) throws {
        guard !isRecording else { return }

        let dir = outputDirectory ?? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let timestamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let fileURL = dir.appendingPathComponent("Qelthrix-\(source.slug)-\(timestamp).mp4")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }

        let writer = try AVAssetWriter(outputURL: fileURL, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: width * height * 8,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true

        let bufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttributes
        )

        guard writer.canAdd(input) else {
            throw NSError(domain: "QelthrixRecorder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot attach video input."])
        }
        writer.add(input)

        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "QelthrixRecorder", code: 2)
        }
        writer.startSession(atSourceTime: .zero)

        self.assetWriter = writer
        self.videoInput = input
        self.pixelBufferAdaptor = adaptor
        self.videoSize = CGSize(width: width, height: height)
        self.fps = fps
        self.frameIndex = 0
        self.recordedFrames = 0
        self.activeOutputURL = fileURL
        self.isRecording = true
    }

    func appendMetalTexture(_ texture: MTLTexture, commandQueue: MTLCommandQueue) {
        guard isRecording,
              let input = videoInput,
              let adaptor = pixelBufferAdaptor,
              let pool = adaptor.pixelBufferPool,
              input.isReadyForMoreMediaData else { return }

        var pixelBufferOut: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut) == kCVReturnSuccess,
              let pixelBuffer = pixelBufferOut else { return }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let width = min(texture.width, Int(videoSize.width))
        let height = min(texture.height, Int(videoSize.height))

        let region = MTLRegionMake2D(0, 0, width, height)
        texture.getBytes(baseAddress, bytesPerRow: bytesPerRow, from: region, mipmapLevel: 0)

        let presentationTime = CMTime(value: frameIndex, timescale: fps)
        if adaptor.append(pixelBuffer, withPresentationTime: presentationTime) {
            frameIndex += 1
            recordedFrames = Int(frameIndex)
        }
    }

    func stopRecording() async -> URL? {
        guard isRecording, let writer = assetWriter, let input = videoInput else { return nil }
        isRecording = false
        input.markAsFinished()
        await writer.finishWriting()

        let savedURL = (writer.status == .completed) ? activeOutputURL : nil
        lastSavedURL = savedURL
        assetWriter = nil
        videoInput = nil
        pixelBufferAdaptor = nil
        return savedURL
    }
}

extension QelthrixScreenRecorder {
    /// Batch-records multiple GitHub repositories and GitLab groups sequentially into individual .mp4 files.
    func recordBatch(
        sources: [VisualizationSource],
        width: Int = 1920,
        height: Int = 1080,
        loadAndPlaySource: @escaping (VisualizationSource) async -> Void,
        waitUntilTimelineCompletes: @escaping () async -> Void
    ) async throws -> [URL] {
        var exportedFiles: [URL] = []
        for source in sources {
            try startRecording(source: source, width: width, height: height)
            await loadAndPlaySource(source)
            await waitUntilTimelineCompletes()
            if let url = await stopRecording() {
                exportedFiles.append(url)
            }
        }
        return exportedFiles
    }
}
