import SwiftUI
import Combine

struct AIPersonalityWeights: Equatable {
    var friendliness: Double // 0.0 (stoic) -> 1.0 (warm)
    var focus: Double        // 0.0 (relaxed) -> 1.0 (intense)
    var energy: Double       // 0.0 (calm) -> 1.0 (hyper)
    var adaptability: Double // Rate of morphological adjustment
}

final class QelthrixAvatarPersonalityEngine: ObservableObject {
    @Published private(set) var current: AIPersonalityWeights
    private var target: AIPersonalityWeights
    private var timer: AnyCancellable?

    init(initial: AIPersonalityWeights = .init(friendliness: 0.7, focus: 0.5, energy: 0.6, adaptability: 0.15)) {
        self.current = initial
        self.target = initial
        startAdaptationLoop()
    }

    // Adapts AI personality based on interaction context (e.g., rapid commits, idle, or review)
    func adapt(toActivity activityLevel: Double, sentiment: Double, deepWork: Bool) {
        target = AIPersonalityWeights(
            friendliness: min(max(0.3 + sentiment * 0.7, 0.0), 1.0),
            focus: deepWork ? 0.92 : max(0.25, 1.0 - activityLevel * 0.4),
            energy: min(max(0.2 + activityLevel * 0.8, 0.0), 1.0),
            adaptability: current.adaptability
        )
    }

    private func startAdaptationLoop() {
        timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                let rate = self.current.adaptability
                self.current.friendliness += (self.target.friendliness - self.current.friendliness) * rate
                self.current.focus += (self.target.focus - self.current.focus) * rate
                self.current.energy += (self.target.energy - self.current.energy) * rate
            }
    }
}

struct AdaptiveAIAvatarView: View {
    @ObservedObject var engine: QelthrixAvatarPersonalityEngine
    let accentColor: Color

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let w = engine.current
            let hoverY = sin(time * (2.0 + w.energy * 4.0)) * (1.5 + w.energy * 2.5)

            Canvas { context, size in
                let cx = size.width / 2
                let cy = (size.height / 2) + hoverY
                let radius = min(size.width, size.height) * 0.42

                // Base Head
                let headRect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: headRect), with: .color(accentColor))

                // Adaptive Eye Geometry
                let eyeSpacing = radius * (0.34 - w.focus * 0.06)
                let eyeRadius = radius * (0.08 + w.energy * 0.05)
                let eyeY = cy - radius * (0.08 + (1.0 - w.focus) * 0.06)

                for dir in [-1.0, 1.0] {
                    let ex = cx + dir * eyeSpacing
                    let eyeRect = CGRect(x: ex - eyeRadius, y: eyeY - eyeRadius, width: eyeRadius * 2, height: eyeRadius * 2)
                    context.fill(Path(ellipseIn: eyeRect), with: .color(.white))

                    // Adaptive Eyebrow Tilt
                    var brow = Path()
                    let tilt = (w.focus - 0.5) * 6.0 * dir
                    brow.move(to: CGPoint(x: ex - eyeRadius * 1.4, y: eyeY - eyeRadius * 1.8 - tilt))
                    brow.addLine(to: CGPoint(x: ex + eyeRadius * 1.4, y: eyeY - eyeRadius * 1.8 + tilt))
                    context.stroke(brow, with: .color(.white), lineWidth: 2.5)
                }

                // Adaptive Mouth Curve
                var mouth = Path()
                let mw = radius * (0.32 + w.friendliness * 0.16)
                let my = cy + radius * 0.34
                let curve = (w.friendliness - 0.35) * radius * 0.35
                mouth.move(to: CGPoint(x: cx - mw, y: my))
                mouth.addQuadCurve(to: CGPoint(x: cx + mw, y: my), control: CGPoint(x: cx, y: my + curve))
                context.stroke(mouth, with: .color(.white), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
            }
        }
        .frame(width: 120, height: 120)
    }
}
