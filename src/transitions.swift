import SwiftUI

// MARK: - Transition Curves & Presets

public enum QelthrixMotion {
    /// Fluid spring for moving between main screens (e.g., Start Page -> Visualizer)
    public static let stageSpring = Animation.spring(response: 0.55, dampingFraction: 0.84, blendDuration: 0.15)
    
    /// Snappy spring for interactive actions (e.g., opening stats panel, toggling decorations)
    public static let actionSpring = Animation.spring(response: 0.38, dampingFraction: 0.78, blendDuration: 0.1)
    
    /// Smooth ease for timeline scrubbing and opacity fades
    public static let atmosphericEase = Animation.easeInOut(duration: 0.32)
}

// MARK: - Custom AnyTransition Extensions

public extension AnyTransition {
    /// Smoothly scales, blurs, and fades views when switching app modes
    static var qelthrixSpatialMorph: AnyTransition {
        .asymmetric(
            insertion: .scale(scale: 0.94)
                .combined(with: .opacity)
                .combined(with: .modifier(
                    active: BlurModifier(radius: 12),
                    identity: BlurModifier(radius: 0)
                )),
            removal: .scale(scale: 1.05)
                .combined(with: .opacity)
                .combined(with: .modifier(
                    active: BlurModifier(radius: 10),
                    identity: BlurModifier(radius: 0)
                ))
        )
    }
    
    /// Slides up with a soft spring and fade for bottom sheets, timelines, and action bars
    static var qelthrixActionTray: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .bottom)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.97, anchor: .bottom)),
            removal: .move(edge: .bottom)
                .combined(with: .opacity)
        )
    }
}

private struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

// MARK: - App Action State & Coordinator

public enum QelthrixAppAction: Equatable {
    case landing
    case visualizing
    case inspectingStats
    case customizingAvatar
}

@MainActor
public final class QelthrixTransitionCoordinator: ObservableObject {
    @Published public private(set) var currentAction: QelthrixAppAction = .landing
    
    public init() {}
    
    public func transition(to nextAction: QelthrixAppAction) {
        guard currentAction != nextAction else { return }
        withAnimation(QelthrixMotion.stageSpring) {
            currentAction = nextAction
        }
    }
}

// MARK: - Seamless Action Container View

public struct QelthrixActionStageView<Landing: View, Canvas: View, Overlay: View>: View {
    @ObservedObject var coordinator: QelthrixTransitionCoordinator
    @Namespace private var heroNamespace
    
    let landingContent: (Namespace.ID) -> Landing
    let canvasContent: (Namespace.ID) -> Canvas
    let overlayContent: (QelthrixAppAction, Namespace.ID) -> Overlay
    
    public init(
        coordinator: QelthrixTransitionCoordinator,
        @ViewBuilder landing: @escaping (Namespace.ID) -> Landing,
        @ViewBuilder canvas: @escaping (Namespace.ID) -> Canvas,
        @ViewBuilder overlay: @escaping (QelthrixAppAction, Namespace.ID) -> Overlay
    ) {
        self.coordinator = coordinator
        self.landingContent = landing
        self.canvasContent = canvas
        self.overlayContent = overlay
    }
    
    public var body: some View {
        ZStack {
            // Base Stage Layer
            switch coordinator.currentAction {
            case .landing:
                landingContent(heroNamespace)
                    .transition(.qelthrixSpatialMorph)
                    .zIndex(1)
                
            case .visualizing, .inspectingStats, .customizingAvatar:
                canvasContent(heroNamespace)
                    .transition(.qelthrixSpatialMorph)
                    .zIndex(0)
            }
            
            // Floating Contextual Action Layer
            if coordinator.currentAction != .landing {
                VStack {
                    Spacer()
                    overlayContent(coordinator.currentAction, heroNamespace)
                        .transition(.qelthrixActionTray)
                }
                .zIndex(2)
            }
        }
    }
}

// MARK: - Interactive Button Press Feedback

public struct QelthrixTactileButtonStyle: ButtonStyle {
    public init() {}
    
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(QelthrixMotion.actionSpring, value: configuration.isPressed)
    }
}
// usage example:
struct QelthrixTransitionPreview: View {
    @StateObject private var coordinator = QelthrixTransitionCoordinator()
    
    var body: some View {
        QelthrixActionStageView(coordinator: coordinator) { namespace in
            // 1. Landing Screen
            VStack(spacing: 20) {
                Text("Watch a repo or group grow")
                    .font(.title2.bold())
                    .matchedGeometryEffect(id: "headerTitle", in: namespace)
                
                Button("Start Visualization") {
                    coordinator.transition(to: .visualizing)
                }
                .buttonStyle(QelthrixTactileButtonStyle())
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .matchedGeometryEffect(id: "primaryActionPill", in: namespace)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            
        } canvas: { namespace in
            // 2. Active Canvas Screen
            ZStack(alignment: .topLeading) {
                Color(white: 0.06).ignoresSafeArea()
                
                HStack {
                    Text("Live Timeline")
                        .font(.headline)
                        .matchedGeometryEffect(id: "headerTitle", in: namespace)
                    Spacer()
                    Button("Back") {
                        coordinator.transition(to: .landing)
                    }
                    .buttonStyle(QelthrixTactileButtonStyle())
                }
                .padding()
            }
            
        } overlay: { action, namespace in
            // 3. Morphing Bottom Action Tray
            HStack(spacing: 16) {
                Button("Timeline") { coordinator.transition(to: .visualizing) }
                Button("Stats") { coordinator.transition(to: .inspectingStats) }
                Button("Avatars") { coordinator.transition(to: .customizingAvatar) }
            }
            .buttonStyle(QelthrixTactileButtonStyle())
            .padding()
            .background(.ultraThinMaterial, in: Capsule())
            .matchedGeometryEffect(id: "primaryActionPill", in: namespace)
            .padding(.bottom, 24)
        }
        .preferredColorScheme(.dark)
    }
}
