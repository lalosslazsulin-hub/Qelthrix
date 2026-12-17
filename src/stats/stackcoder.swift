import Foundation

public struct QelthrixStackEntry: Codable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let category: String
    public let fileCount: Int
    public let byteCount: Int
    public let share: Double
    public let hexColor: String
}

public enum QelthrixStackCoder {
    private static let catalog: [String: (String, String, String)] = [
        "swift": ("Swift", "Language", "#F05138"),
        "c": ("C", "Systems", "#555555"),
        "h": ("C Header", "Systems", "#8E8E93"),
        "metal": ("Metal", "Graphics", "#AC39FF"),
        "ts": ("TypeScript", "Web", "#3178C6"),
        "py": ("Python", "Scripting", "#3572A5"),
        "json": ("JSON", "Data", "#292929"),
        "yml": ("YAML", "Config", "#CB171E")
    ]

    public static func encodeStack(from stats: [String: (files: Int, bytes: Int)]) -> [QelthrixStackEntry] {
        let totalBytes = max(stats.values.reduce(0) { $0 + $1.bytes }, 1)
        return stats.map { rawExt, metric in
            let key = rawExt.lowercased()
            let meta = catalog[key] ?? (key.isEmpty ? "Other" : key.uppercased(), "Other", fallbackHex(for: key))
            let ratio = Double(metric.bytes) / Double(totalBytes)
            return QelthrixStackEntry(id: key.isEmpty ? "_none" : key, name: meta.0, category: meta.1, fileCount: metric.files, byteCount: metric.bytes, share: ratio, hexColor: meta.2)
        }.sorted { $0.byteCount > $1.byteCount }
    }

    public static func serialize(_ entries: [QelthrixStackEntry]) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(entries)).flatMap { String(data: $0, encoding: .utf8) }
    }

    public static func decode(_ json: String) -> [QelthrixStackEntry] {
        guard let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([QelthrixStackEntry].self, from: data)) ?? []
    }

    private static func fallbackHex(for key: String) -> String {
        let hash = key.unicodeScalars.reduce(5381) { (($0 << 5) &+ $0) &+ Int($1.value) }
        return String(format: "#%06X", abs(hash) & 0xFFFFFF)
    }
}
