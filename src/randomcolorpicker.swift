import Foundation
import SwiftUI
import simd

/// Represents an RGBA color ready for Metal buffers and SwiftUI views.
public struct QxDotColor: Sendable, Hashable {
    public let r: Float
    public let g: Float
    public let b: Float
    public let a: Float

    /// Packed 32-bit RGBA hex integer (e.g., 0xFF3366FF) for C/Metal interop.
    public var rgbaHex: UInt32 {
        let red   = UInt32((r * 255.0).rounded()) & 0xFF
        let green = UInt32((g * 255.0).rounded()) & 0xFF
        let blue  = UInt32((b * 255.0).rounded()) & 0xFF
        let alpha = UInt32((a * 255.0).rounded()) & 0xFF
        return (red << 24) | (green << 16) | (blue << 8) | alpha
    }

    /// SIMD4 vector for direct upload to Metal vertex/instance buffers.
    public var simd4: SIMD4<Float> {
        SIMD4<Float>(r, g, b, a)
    }

    /// SwiftUI Color for statistics panels and extension legends.
    public var swiftUIColor: Color {
        Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }
}

/// Generates randomized, high-contrast colors for Qelthrix file dots.
public final class QelthrixFileColorGenerator {
    private var extensionCache: [String: QxDotColor] = [:]
    private var currentHue: Float = Float.random(in: 0..<1)
    private let goldenRatioConjugate: Float = 0.61803398875

    public init() {}

    /// Resets the palette so the next visualization run assigns brand-new random colors.
    public func randomizePalette() {
        extensionCache.removeAll()
        currentHue = Float.random(in: 0..<1)
    }

    /// Returns a random color for a file path.
    /// - Parameters:
    ///   - filePath: The repository file path (e.g., "Sources/Engine/Core.swift").
    ///   - groupByExtension: If `true`, files with the same extension share a random color
    ///     for the current session. If `false`, every single file dot gets its own unique random color.
    public func color(for filePath: String, groupByExtension: Bool = true) -> QxDotColor {
        if !groupByExtension {
            return generateVibrantRandomColor()
        }

        let ext = extractExtension(from: filePath)
        if let cached = extensionCache[ext] {
            return cached
        }

        let newColor = generateVibrantRandomColor()
        extensionCache[ext] = newColor
        return newColor
    }

    /// Uses Golden Ratio hue stepping with randomized saturation/brightness
    /// so random dots never look muddy or blend into a dark canvas.
    private func generateVibrantRandomColor() -> QxDotColor {
        currentHue = (currentHue + goldenRatioConjugate).truncatingRemainder(dividingBy: 1.0)
        // Add slight jitter so consecutive runs never repeat exact intervals
        let jitteredHue = (currentHue + Float.random(in: -0.04...0.04) + 1.0)
            .truncatingRemainder(dividingBy: 1.0)

        let saturation = Float.random(in: 0.68...0.92)
        let brightness = Float.random(in: 0.80...0.98)

        return hsvToRGB(h: jitteredHue, s: saturation, v: brightness, a: 1.0)
    }

    private func extractExtension(from path: String) -> String {
        let filename = (path as NSString).lastPathComponent
        guard let dotIndex = filename.lastIndex(of: "."),
              dotIndex != filename.startIndex else {
            return filename.lowercased() // Handles extensionless files like "Makefile" or "Dockerfile"
        }
        return String(filename[filename.index(after: dotIndex)...]).lowercased()
    }

    private func hsvToRGB(h: Float, s: Float, v: Float, a: Float) -> QxDotColor {
        let i = floor(h * 6.0)
        let f = h * 6.0 - i
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)

        let (r, g, b): (Float, Float, Float)
        switch Int(i) % 6 {
        case 0: (r, g, b) = (v, t, p)
        case 1: (r, g, b) = (q, v, p)
        case 2: (r, g, b) = (p, v, t)
        case 3: (r, g, b) = (p, q, v)
        case 4: (r, g, b) = (t, p, v)
        default: (r, g, b) = (v, p, q)
        }

        return QxDotColor(r: r, g: g, b: b, a: a)
    }
}
