import Foundation
import simd

/// Deterministically maps file extensions to curated or FNV-1a hashed hex colors.
public enum QxColorResolver {
    private static let knownColors: [String: String] = [
        "swift": "#F05138",
        "c": "#555555",
        "h": "#A0B2C6",
        "m": "#438EFF",
        "mm": "#6866FB",
        "metal": "#8E44AD",
        "ts": "#3178C6",
        "tsx": "#2F74C0",
        "js": "#F7DF1E",
        "py": "#3572A5",
        "rs": "#DEA584",
        "go": "#00ADD8",
        "md": "#083FA1",
        "json": "#292929",
        "yaml": "#CB171E",
        "yml": "#CB171E",
        "no-ext": "#7F8C8D"
    ]

    /// Resolves a hex color string (`#RRGGBB`) for any file extension.
    public static func hexColor(forExtension ext: String) -> String {
        let normalized = ext.lowercased()
        if let preset = knownColors[normalized] {
            return preset
        }

        let hash = fnv1a32(normalized)
        let hue = Double(hash % 360) / 360.0
        let saturation = 0.62 + Double((hash >> 8) % 20) / 100.0
        let brightness = 0.72 + Double((hash >> 16) % 18) / 100.0

        let rgb = hsbToRGB(h: hue, s: saturation, b: brightness)
        let r = Int(round(rgb.x * 255))
        let g = Int(round(rgb.y * 255))
        let b = Int(round(rgb.z * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Converts a `#RRGGBB` hex string into an RGBA `SIMD4<Float>` vector for Metal shaders.
    public static func simdColor(fromHex hex: String) -> SIMD4<Float> {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return SIMD4<Float>(0.5, 0.55, 0.6, 1.0)
        }
        let r = Float((value >> 16) & 0xFF) / 255.0
        let g = Float((value >> 8) & 0xFF) / 255.0
        let b = Float(value & 0xFF) / 255.0
        return SIMD4<Float>(r, g, b, 1.0)
    }

    private static func fnv1a32(_ input: String) -> UInt32 {
        var hash: UInt32 = 2166136261
        for byte in input.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16777619
        }
        return hash
    }

    private static func hsbToRGB(h: Double, s: Double, b: Double) -> SIMD3<Double> {
        let sector = floor(h * 6.0)
        let f = h * 6.0 - sector
        let p = b * (1.0 - s)
        let q = b * (1.0 - f * s)
        let t = b * (1.0 - (1.0 - f) * s)

        switch Int(sector) % 6 {
        case 0: return SIMD3(b, t, p)
        case 1: return SIMD3(q, b, p)
        case 2: return SIMD3(p, b, t)
        case 3: return SIMD3(p, q, b)
        case 4: return SIMD3(t, p, b)
        default: return SIMD3(b, p, q)
        }
    }
}
