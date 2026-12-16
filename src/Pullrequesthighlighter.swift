//=====================================================================
// QelthrixPullRequestVisualizer.swift
//=====================================================================

import Foundation
import simd

public enum PullRequestState {
    case open
    case closed
}

public struct PullRequestEvent {
    public let branchID: String
    public let state: PullRequestState
}

public final class QelthrixBranchNode {

    public let id: String

    public var opacity: Float = 0.0

    public var wireframeIntensity: Float = 0.0

    public init(id: String) {
        self.id = id
    }

    public func animateOpacity(
        to target: Float,
        duration: Float
    ) {
        QelthrixNativeBridge.animateBranchOpacity(
            branchID: id,
            targetOpacity: target,
            duration: duration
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

    public func registerBranch(_ id: String) {
        branches[id] = QelthrixBranchNode(id: id)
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
                to: 1.0,
                duration: 0.6
            )

            branch.triggerWireframePulse()

        case .closed:

            branch.animateOpacity(
                to: 0.0,
                duration: 0.35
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
        qxAnimateBranchOpacity(
            branchID,
            targetOpacity,
            duration
        )
    }

    public static func triggerWireframeEffect(
        branchID: String,
        intensity: Float
    ) {
        qxSetWireframeIntensity(
            branchID,
            intensity
        )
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
