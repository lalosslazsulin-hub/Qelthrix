import SwiftUI

// MARK: - Decoration Models

public enum AIStyleTheme: String, CaseIterable, Codable {
    case chatgpt
    case grok
    
    var primaryColor: Color {
        switch self {
        case .chatgpt: return Color(red: 0.06, green: 0.64, blue: 0.50) // OpenAI Emerald
        case .grok: return Color(red: 0.95, green: 0.95, blue: 0.97)    // Grok High-Contrast Silver/White
        }
    }
    
    var secondaryColor: Color {
        switch self {
        case .chatgpt: return Color(red: 0.45, green: 0.85, blue: 0.72)
        case .grok: return Color(red: 0.25, green: 0.27, blue: 0.32)
        }
    }
}

public enum AvatarDecorationType: String, CaseIterable, Codable, Identifiable {
    case none
    case orbitalRing
    case neuralHalo
    case cornerBadge
    case cyberVisor
    
    public var id: String { rawValue }
}

public struct QelthrixAvatarConfig: Codable {
    public var contributorID: String
    public var baseColorHex: String
    public var theme: AIStyleTheme
    public var decorations: [AvatarDecorationType]
    
    public init(
        contributorID: String,
        baseColorHex: String = "#4F46E5",
        theme: AIStyleTheme = .grok,
        decorations: [AvatarDecorationType] = [.orbitalRing, .cornerBadge]
    ) {
        self.contributorID = contributorID
        self.baseColorHex = baseColorHex
        self.theme = theme
        self.decorations = decorations
    }
}

// MARK: - Decorated Avatar View

public struct QelthrixDecoratedAvatarView: View {
    public let config: QelthrixAvatarConfig
    public let size: CGFloat
    @State private var isAnimating = false
    
    public init(config: QelthrixAvatarConfig, size: CGFloat = 56) {
        self.config = config
        self.size = size
    }
    
    public var body: some View {
        ZStack {
            // 1. Background / Halo Layer
            if config.decorations.contains(.neuralHalo) {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [config.theme.primaryColor.opacity(0.45), .clear],
                            center: .center,
                            startRadius: size * 0.35,
                            endRadius: size * 0.72
                        )
                    )
                    .frame(width: size * 1.4, height: size * 1.4)
                    .scaleEffect(isAnimating ? 1.06 : 0.94)
            }
            
            // 2. Base Avatar Core
            Circle()
                .fill(Color(hex: config.baseColorHex))
                .frame(width: size, height: size)
                .overlay(
                    Text(String(config.contributorID.prefix(2)).uppercased())
                        .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                )
            
            // 3. Visor Overlay
            if config.decorations.contains(.cyberVisor) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [config.theme.primaryColor, config.theme.secondaryColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: size * 0.72, height: size * 0.22)
                    .offset(y: -size * 0.08)
                    .shadow(color: config.theme.primaryColor.opacity(0.6), radius: 4)
            }
            
            // 4. Orbital Ring
            if config.decorations.contains(.orbitalRing) {
                Circle()
                    .trim(from: 0.1, to: 0.85)
                    .stroke(
                        AngularGradient(
                            colors: [config.theme.primaryColor, config.theme.secondaryColor, config.theme.primaryColor],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: max(2, size * 0.05), lineCap: .round)
                    )
                    .frame(width: size * 1.18, height: size * 1.18)
                    .rotationEffect(.degrees(isAnimating ? 360 : 0))
            }
            
            // 5. Corner AI Badge (ChatGPT Sparkle / Grok Slash)
            if config.decorations.contains(.cornerBadge) {
                aiBadge
                    .offset(x: size * 0.36, y: size * 0.36)
            }
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .onAppear {
            withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) {
                isAnimating = true
            }
        }
    }
    
    @ViewBuilder
    private var aiBadge: some View {
        let badgeSize = size * 0.34
        ZStack {
            Circle()
                .fill(config.theme == .chatgpt ? config.theme.primaryColor : Color.black)
                .frame(width: badgeSize, height: badgeSize)
                .overlay(
                    Circle()
                        .stroke(Color.white, lineWidth: max(1, size * 0.025))
                )
            
            Image(systemName: config.theme == .chatgpt ? "sparkles" : "slash.circle.fill")
                .font(.system(size: badgeSize * 0.55, weight: .bold))
                .foregroundColor(.white)
        }
    }
}

// MARK: - Hex Color Helper

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
// usage example:
struct AvatarDecorationPreview: View {
    var body: some View {
        HStack(spacing: 24) {
            QelthrixDecoratedAvatarView(
                config: QelthrixAvatarConfig(
                    contributorID: "dev01",
                    baseColorHex: "#10A37F",
                    theme: .chatgpt,
                    decorations: [.orbitalRing, .cornerBadge]
                ),
                size: 64
            )
            
            QelthrixDecoratedAvatarView(
                config: QelthrixAvatarConfig(
                    contributorID: "dev02",
                    baseColorHex: "#18181B",
                    theme: .grok,
                    decorations: [.neuralHalo, .cyberVisor, .cornerBadge]
                ),
                size: 64
            )
        }
        .padding()
        .background(Color.black.opacity(0.9))
    }
}
