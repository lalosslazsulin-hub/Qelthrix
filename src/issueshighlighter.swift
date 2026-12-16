import SwiftUI

struct IssueBloomPulse: View {
    let isIssueCreated: Bool
    let position: CGPoint
    @State private var pulse: CGFloat = 0

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.white.opacity(1 - pulse), .clear], center: .center, startRadius: 2, endRadius: 90))
            .frame(width: 180, height: 180)
            .scaleEffect(0.2 + pulse * 1.3)
            .position(position)
            .blendMode(.plusLighter)
            .onChange(of: isIssueCreated) { _, created in
                guard created else { return }
                pulse = 0
                withAnimation(.easeOut(duration: 0.7)) { pulse = 1 }
            }
    }
}
