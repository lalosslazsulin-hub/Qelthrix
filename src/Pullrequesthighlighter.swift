//=====================================================================
// QelthrixPullRequestVisualizer.swift
//=====================================================================

import Foundation
import simd

public enum PullRequestState {
    case open
    case closed

    fileprivate var branchOpacity: Float {
        switch self {
        case .open:
            return 1.0
        case .closed:
            return 0.0
        }
    }

    fileprivate var animationDuration: Float {
        switch self {
        case .open:
            return 0.6
        case .closed:
            return 0.35
        }
    }
}

public struct PullRequestEvent {
    public let branchID: String
    public let state: PullRequestState
}

public final class QelthrixBranchNode {

    public let id: String

    public var opacity: Float = 0.0

    public var wireframeIntensity: Float = 0.0

    public var isHighlighted: Bool {
        opacity > 0.0
    }

    public init(id: String) {
        self.id = id
    }

    public func animateOpacity(
        to target: Float,
        duration: Float
    ) {
        let clampedOpacity = min(max(target, 0.0), 1.0)
        let clampedDuration = max(duration, 0.0)
        opacity = clampedOpacity

        QelthrixNativeBridge.animateBranchOpacity(
            branchID: id,
            targetOpacity: clampedOpacity,
            duration: clampedDuration
        )
    }

    public func triggerWireframePulse() {
        wireframeIntensity = 1.0

        QelthrixNativeBridge.triggerWireframeEffect(
            branchID: id,
            intensity: wireframeIntensity
        )
    }

    public func disableWireframe() {
        wireframeIntensity = 0.0

        QelthrixNativeBridge.triggerWireframeEffect(
            branchID: id,
            intensity: 0.0
        )
    }
}

public final class PullRequestVisualizer {

    private var branches: [String: QelthrixBranchNode] = [:]

    public init() {}

    public var highlightedBranchIDs: [String] {
        branches
            .filter { $0.value.isHighlighted }
            .map(\.key)
            .sorted()
    }

    public func registerBranch(_ id: String) {
        let normalizedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedID.isEmpty else {
            return
        }

        branches[normalizedID] = QelthrixBranchNode(id: normalizedID)
    }

    public func unregisterBranch(_ id: String) {
        branches[id] = nil
    }

    public func branch(for id: String) -> QelthrixBranchNode? {
        branches[id]
    }

    public func handleEvent(
        _ event: PullRequestEvent
    ) {
        guard let branch = branches[event.branchID] else {
            return
        }

        switch event.state {

        case .open:

            branch.animateOpacity(
                to: event.state.branchOpacity,
                duration: event.state.animationDuration
            )

            branch.triggerWireframePulse()

        case .closed:

            branch.animateOpacity(
                to: event.state.branchOpacity,
                duration: event.state.animationDuration
            )

            branch.disableWireframe()
        }
    }
}

public enum QelthrixNativeBridge {

    public static func animateBranchOpacity(
        branchID: String,
        targetOpacity: Float,
        duration: Float
    ) {
        branchID.withCString { branchPointer in
            qxAnimateBranchOpacity(
                branchPointer,
                targetOpacity,
                duration
            )
        }
    }

    public static func triggerWireframeEffect(
        branchID: String,
        intensity: Float
    ) {
        let clampedIntensity = min(max(intensity, 0.0), 1.0)

        branchID.withCString { branchPointer in
            qxSetWireframeIntensity(
                branchPointer,
                clampedIntensity
            )
        }
    }
}

@_silgen_name("qxAnimateBranchOpacity")
func qxAnimateBranchOpacity(
    _ branchID: UnsafePointer<CChar>,
    _ opacity: Float,
    _ duration: Float
)

@_silgen_name("qxSetWireframeIntensity")
func qxSetWireframeIntensity(
    _ branchID: UnsafePointer<CChar>,
    _ intensity: Float
)

//=====================================================================
// Example Usage
//=====================================================================

let visualizer = PullRequestVisualizer()

visualizer.registerBranch("feature/login")

visualizer.handleEvent(
    PullRequestEvent(
        branchID: "feature/login",
        state: .open
    )
)

visualizer.handleEvent(
    PullRequestEvent(
        branchID: "feature/login",
        state: .closed
    )
)
