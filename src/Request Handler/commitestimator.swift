import Foundation

/// Defines whether the visualization tracks a single GitHub repository or a GitLab group.
public enum QxScopeKind: String, Codable, Sendable {
    case githubRepository = "github_repository"
    case gitlabGroup = "gitlab_group"
}

/// Represents usage counts and resolved display colors for a file extension.
public struct QxExtensionStat: Codable, Identifiable, Hashable, Sendable {
    public var id: String { extensionName }
    public let extensionName: String
    public let fileCount: Int
    public let commitTouches: Int
    public let hexColor: String

    public init(
        extensionName: String,
        fileCount: Int,
        commitTouches: Int,
        hexColor: String
    ) {
        self.extensionName = extensionName
        self.fileCount = fileCount
        self.commitTouches = commitTouches
        self.hexColor = hexColor
    }
}

/// Represents a single data point on the commit activity timeline chart.
public struct QxActivityBucket: Codable, Identifiable, Hashable, Sendable {
    public var id: TimeInterval { timestamp }
    public let timestamp: TimeInterval
    public let commitCount: Int
    public let activeContributors: Int

    public init(timestamp: TimeInterval, commitCount: Int, activeContributors: Int) {
        self.timestamp = timestamp
        self.commitCount = commitCount
        self.activeContributors = activeContributors
    }
}

/// Complete payload rendered by the bottom statistics panel in Qelthrix.
public struct QxBottomStatsPayload: Codable, Sendable {
    public let scopeKind: QxScopeKind
    public let scopeIdentifier: String
    public let activeDateISO: String
    public let totalCommits: Int
    public let totalFiles: Int
    public let topExtensions: [QxExtensionStat]
    public let activitySeries: [QxActivityBucket]

    public init(
        scopeKind: QxScopeKind,
        scopeIdentifier: String,
        activeDateISO: String,
        totalCommits: Int,
        totalFiles: Int,
        topExtensions: [QxExtensionStat],
        activitySeries: [QxActivityBucket]
    ) {
        self.scopeKind = scopeKind
        self.scopeIdentifier = scopeIdentifier
        self.activeDateISO = activeDateISO
        self.totalCommits = totalCommits
        self.totalFiles = totalFiles
        self.topExtensions = topExtensions
        self.activitySeries = activitySeries
    }
      }
      
