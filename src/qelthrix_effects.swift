import Foundation

public struct QxBloomUniforms: Equatable, Sendable {
    public var threshold: Float
    public var softKnee: Float
    public var intensity: Float
    public var scatterRadius: Float
    public var gaussianWeights: [Float]
    public var rewindWarpTint: Float

    public init(
        threshold: Float,
        softKnee: Float,
        intensity: Float,
        scatterRadius: Float,
        gaussianWeights: [Float],
        rewindWarpTint: Float
    ) {
        self.threshold = threshold
        self.softKnee = softKnee
        self.intensity = intensity
        self.scatterRadius = scatterRadius
        self.gaussianWeights = gaussianWeights
        self.rewindWarpTint = rewindWarpTint
    }
}

public struct QxTimelineSlider: Equatable, Sendable {
    public var minTimestamp: Int64
    public var maxTimestamp: Int64
    public var currentTimestamp: Int64
    public var normalizedPosition: Float
    public var scrubVelocity: Float
    public var isDragging: Bool
    public var isRewinding: Bool

    public init(
        minTimestamp: Int64,
        maxTimestamp: Int64,
        currentTimestamp: Int64,
        normalizedPosition: Float,
        scrubVelocity: Float,
        isDragging: Bool,
        isRewinding: Bool
    ) {
        self.minTimestamp = minTimestamp
        self.maxTimestamp = maxTimestamp
        self.currentTimestamp = currentTimestamp
        self.normalizedPosition = normalizedPosition
        self.scrubVelocity = scrubVelocity
        self.isDragging = isDragging
        self.isRewinding = isRewinding
    }
}

public final class QxFxController {
    public let minTimestamp: Int64
    public let maxTimestamp: Int64

    private var currentTimestamp: Int64
    private var normalizedPosition: Float
    private var scrubVelocity: Float = 0
    private var isDragging = false
    private var isRewinding = false
    private var rewindSpeedMultiplier: Float = 1

    public init(minTimestamp: Int64, maxTimestamp: Int64) {
        if maxTimestamp >= minTimestamp {
            self.minTimestamp = minTimestamp
            self.maxTimestamp = maxTimestamp
            currentTimestamp = minTimestamp
        } else {
            self.minTimestamp = maxTimestamp
            self.maxTimestamp = minTimestamp
            currentTimestamp = maxTimestamp
        }
        normalizedPosition = 0
    }

    public func sliderScrub(normalizedPosition: Float, dt: Float) {
        let previousPosition = self.normalizedPosition
        let nextPosition = Self.clamp(normalizedPosition, lower: 0, upper: 1)
        let safeDeltaTime = max(Float.ulpOfOne * 32, dt)

        scrubVelocity = (nextPosition - previousPosition) / safeDeltaTime
        currentTimestamp = timestamp(forNormalizedPosition: nextPosition)
        self.normalizedPosition = nextPosition
        isDragging = true
    }

    public func sliderEndScrub() {
        isDragging = false
        scrubVelocity = 0
        isRewinding = false
        rewindSpeedMultiplier = 1
    }

    public func triggerRewind(speedMultiplier: Float) {
        isRewinding = true
        rewindSpeedMultiplier = max(0.25, speedMultiplier.isFinite ? speedMultiplier : 1)
    }

    public func stepBackward(fraction: Float) {
        let safeFraction = Self.clamp(fraction.isFinite ? fraction : 0, lower: 0, upper: 1)
        let range = Double(maxTimestamp - minTimestamp)
        let decrement = Int64((range * Double(safeFraction)).rounded(.toNearestOrAwayFromZero))
        setTimestamp(currentTimestamp - decrement)
    }

    public func tick(dt: Float) {
        guard isRewinding, dt.isFinite, dt > 0 else { return }

        let safeDeltaTime = min(dt, 1)
        let range = Double(maxTimestamp - minTimestamp)
        let distance = range * 0.12 * Double(safeDeltaTime) * Double(rewindSpeedMultiplier)
        setTimestamp(currentTimestamp - Int64(distance.rounded(.toNearestOrAwayFromZero)))

        if currentTimestamp == minTimestamp {
            isRewinding = false
            rewindSpeedMultiplier = 1
        }
    }

    public var sliderState: QxTimelineSlider {
        QxTimelineSlider(
            minTimestamp: minTimestamp,
            maxTimestamp: maxTimestamp,
            currentTimestamp: currentTimestamp,
            normalizedPosition: normalizedPosition,
            scrubVelocity: scrubVelocity,
            isDragging: isDragging,
            isRewinding: isRewinding
        )
    }

    public func bloomUniforms(activeCommitBurst: Float) -> QxBloomUniforms {
        let burst = Self.clamp(activeCommitBurst.isFinite ? activeCommitBurst : 0, lower: 0, upper: 1)
        let rewind = isRewinding ? 1 : 0

        return QxBloomUniforms(
            threshold: 0.72 - burst * 0.12,
            softKnee: 0.18 + burst * 0.08,
            intensity: 1.0 + burst * 1.35,
            scatterRadius: 1.5 + burst * 2.25,
            gaussianWeights: [0.0625, 0.25, 0.375, 0.25, 0.0625],
            rewindWarpTint: Float(rewind) * (0.65 + min(rewindSpeedMultiplier, 2) * 0.15)
        )
    }

    private func setTimestamp(_ timestamp: Int64) {
        currentTimestamp = min(maxTimestamp, max(minTimestamp, timestamp))
        normalizedPosition = normalizedPosition(forTimestamp: currentTimestamp)
    }

    private func timestamp(forNormalizedPosition position: Float) -> Int64 {
        let range = Double(maxTimestamp - minTimestamp)
        let offset = range * Double(position)
        return min(maxTimestamp, max(minTimestamp, minTimestamp + Int64(offset.rounded(.toNearestOrAwayFromZero))))
    }

    private func normalizedPosition(forTimestamp timestamp: Int64) -> Float {
        let range = maxTimestamp - minTimestamp
        guard range > 0 else { return 0 }
        let position = Double(timestamp - minTimestamp) / Double(range)
        return Float(Self.clamp(Float(position), lower: 0, upper: 1))
    }

    private static func clamp<T: Comparable>(_ value: T, lower: T, upper: T) -> T {
        min(max(value, lower), upper)
    }
}

// C-compatible, snake-case entry points for existing native integrations.
public func qx_fx_create(minTimestamp: Int64, maxTimestamp: Int64) -> QxFxController {
    QxFxController(minTimestamp: minTimestamp, maxTimestamp: maxTimestamp)
}

public func qx_fx_destroy(_ controller: QxFxController) {
    _ = controller
}

public func qx_fx_slider_scrub(_ controller: QxFxController, normalizedPosition: Float, dt: Float) {
    controller.sliderScrub(normalizedPosition: normalizedPosition, dt: dt)
}

public func qx_fx_slider_end_scrub(_ controller: QxFxController) {
    controller.sliderEndScrub()
}

public func qx_fx_trigger_rewind(_ controller: QxFxController, speedMultiplier: Float) {
    controller.triggerRewind(speedMultiplier: speedMultiplier)
}

public func qx_fx_step_backward(_ controller: QxFxController, fraction: Float) {
    controller.stepBackward(fraction: fraction)
}

public func qx_fx_tick(_ controller: QxFxController, dt: Float) {
    controller.tick(dt: dt)
}

public func qx_fx_get_slider_state(_ controller: QxFxController) -> QxTimelineSlider {
    controller.sliderState
}

public func qx_fx_get_bloom_uniforms(
    _ controller: QxFxController,
    activeCommitBurst: Float
) -> QxBloomUniforms {
    controller.bloomUniforms(activeCommitBurst: activeCommitBurst)
}
