import Foundation

struct ExtensionDotNode: Identifiable, Equatable {
    let id: String
    let path: String
    let x: Double
    let y: Double
    let extensionKey: String
    let label: String
    let colorCSS: String
}

enum ExtensionDotLabeler {
    static let knownColors: [String: String] = [
        ".swift": "#f05138",
        ".ts": "#3178c6",
        ".svelte": "#ff3e00",
        ".c": "#5c9ce6",
        ".metal": "#a87ffb",
        "(none)": "#9aa5b1"
    ]

    static func detectExtension(for filePath: String) -> String {
        let normalized = filePath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        guard let fileName = normalized.split(separator: "/").last.map(String.init),
              !fileName.isEmpty else {
            return "(none)"
        }
        if fileName.hasPrefix("."),
           fileName.dropFirst().firstIndex(of: ".") == nil {
            return fileName.lowercased()
        }
        guard let dot = fileName.lastIndex(of: "."),
              dot > fileName.startIndex,
              fileName.index(after: dot) < fileName.endIndex else {
            return "(none)"
        }
        return String(fileName[dot...]).lowercased()
    }

    static func colorHexOrHSL(for key: String) -> String {
        if let fixed = knownColors[key] { return fixed }
        var hash: UInt32 = 2_166_136_261
        for byte in key.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return "hsl(\(hash % 360) 68% 52%)"
    }

    static func labelDots(paths: [(id: String, path: String, x: Double, y: Double)]) -> [ExtensionDotNode] {
        paths.map { item in
            let ext = detectExtension(for: item.path)
            return ExtensionDotNode(id: item.id, path: item.path, x: item.x, y: item.y,
                                    extensionKey: ext, label: ext, colorCSS: colorHexOrHSL(for: ext))
        }
    }
}
