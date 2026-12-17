import Foundation

/// Extracts and normalizes file extensions from repository or GitLab group file paths.
public enum QxExtensionHelper {
    public static let extensionlessLabel = "no-ext"

    /// Returns a lowercase extension without a leading dot, or `"no-ext"` for extensionless files.
    public static func extractExtension(from filePath: String) -> String {
        let trimmed = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return extensionlessLabel }

        let filename = (trimmed as NSString).lastPathComponent
        guard let dotIndex = filename.lastIndex(of: ".") else {
            return extensionlessLabel
        }

        // Treat dotfiles like `.gitignore` or `.env` as extensionless unless they have a second dot
        if dotIndex == filename.startIndex {
            let remainder = filename[filename.index(after: dotIndex)...]
            guard let secondDot = remainder.lastIndex(of: ".") else {
                return extensionlessLabel
            }
            let ext = String(remainder[remainder.index(after: secondDot)...]).lowercased()
            return ext.isEmpty ? extensionlessLabel : ext
        }

        let ext = String(filename[filename.index(after: dotIndex)...]).lowercased()
        return ext.isEmpty ? extensionlessLabel : ext
    }

    /// Aggregates raw file paths into sorted `QxExtensionStat` items.
    public static func summarize(
        filePaths: [String],
        limit: Int = 8
    ) -> [QxExtensionStat] {
        var counts: [String: Int] = [:]
        for path in filePaths {
            let ext = extractExtension(from: path)
            counts[ext, default: 0] += 1
        }

        return counts
            .map { ext, count in
                QxExtensionStat(
                    extensionName: ext,
                    fileCount: count,
                    commitTouches: count,
                    hexColor: QxColorResolver.hexColor(forExtension: ext)
                )
            }
            .sorted {
                if $0.fileCount != $1.fileCount {
                    return $0.fileCount > $1.fileCount
                }
                return $0.extensionName < $1.extensionName
            }
            .prefix(max(1, limit))
            .map { $0 }
    }
      }
