import SwiftUI
import Charts

// MARK: - Codable Models

struct QelthrixBottomStats: Codable, Sendable {
    let schemaVersion: String
    let layout: StatsLayout
    let targetContext: TargetContext
    let timelineCursor: TimelineCursor
    let extensionMetrics: ExtensionMetrics
    let commitActivityGraph: CommitActivityGraph
}

struct StatsLayout: Codable, Sendable {
    let placement: String
    let platformAdapters: PlatformAdapters
    
    struct PlatformAdapters: Codable, Sendable {
        let iOS: AdapterConfig
        let macOS: AdapterConfig
    }
    
    struct AdapterConfig: Codable, Sendable {
        let maxVisibleExtensions: Int
        let graphHeight: CGFloat
        let compactMode: Bool
    }
}

struct TargetContext: Codable, Sendable {
    let provider: Provider
    let entityType: EntityType
    let identifier: String
    let displayName: String
    let activeProjectsCount: Int
    let projectFilter: String
    
    enum Provider: String, Codable, Sendable {
        case github, gitlab
    }
    
    enum EntityType: String, Codable, Sendable {
        case repository, group
    }
}

struct TimelineCursor: Codable, Sendable {
    let currentTimestamp: Date
    let formattedDate: String
    let relativeLabel: String
    let progressRatio: Double
    let activeCommitHash: String
    let activeProjectName: String?
}

struct ExtensionMetrics: Codable, Sendable {
    let indexingMode: String
    let totalTrackedFiles: Int
    let distinctExtensionCount: Int
    let fallbackRule: FallbackRule
    let breakdown: [ExtensionStat]
    
    struct FallbackRule: Codable, Sendable {
        let noExtensionLabel: String
        let unknownColorHex: String
        let hashColorFromExtensionString: Bool
    }
}

struct ExtensionStat: Codable, Identifiable, Sendable {
    var id: String { extensionName }
    let extensionName: String
    let displayName: String
    let colorHex: String?
    let fileCount: Int
    let percentage: Double
    let deltaSinceLastBucket: Int
    
    enum CodingKeys: String, CodingKey {
        case extensionName = "extension"
        case displayName, colorHex, fileCount, percentage, deltaSinceLastBucket
    }
    
    /// Resolves explicit hex or hashes the extension string deterministically
    func resolvedColor(fallbackRule: ExtensionMetrics.FallbackRule) -> Color {
        if let hex = colorHex, let color = Color(hex: hex) {
            return color
        }
        if fallbackRule.hashColorFromExtensionString {
            var hash: UInt64 = 5381
            for byte in extensionName.utf8 {
                hash = ((hash  16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
        }
      
