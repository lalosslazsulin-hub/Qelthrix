import Foundation
public enum RequestHandlerGitSource: String, Codable, Sendable {
    case github
    case gitlab
}
public enum RequestHandlerLinkError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case invalidURL
    case unsupportedHost(String)
    case missingProject

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Enter a GitHub or GitLab repository or group link."
        case .invalidURL:
            return "The supplied Git link is invalid."
        case .unsupportedHost(let host):
            return "Unsupported Git host: \(host)"
        case .missingProject:
            return "The link does not contain a project or group path."
        }
    }
}
public struct RequestHandlerGitReference: Codable, Equatable, Sendable {
    public let source: RequestHandlerGitSource
    public let host: String
    public let namespace: String
    public let project: String
    public let fullPath: String
    public let displayName: String
    public let normalizedURL: URL

    public init(
        source: RequestHandlerGitSource,
        host: String,
        namespace: String,
        project: String,
        fullPath: String,
        displayName: String,
        normalizedURL: URL
    ) {
        self.source = source
        self.host = host
        self.namespace = namespace
        self.project = project
        self.fullPath = fullPath
        self.displayName = displayName
        self.normalizedURL = normalizedURL
    }
}
public enum RequestHandlerGitLinkParser {
    private static let ignoredGitHubSegments: Set<String> = [
        "explore", "topics", "trending", "collections", "settings",
        "notifications", "issues", "pulls", "actions", "security"
    ]
    public static func parse(_ input: String) throws -> RequestHandlerGitReference {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw RequestHandlerLinkError.emptyInput
        }
        if trimmed.contains("@"), trimmed.contains(":"),
           !trimmed.contains("://") {
            return try parseSSH(trimmed)
        }

        let candidate: String
        if trimmed.contains("://") {
            candidate = trimmed
        } else if trimmed.hasPrefix("gitlab.com/") ||
                    trimmed.hasPrefix("github.com/") {
            candidate = "https://\(trimmed)"
        } else {
            candidate = "https://\(trimmed)"
        }
        guard let url = URL(string: candidate),
              let host = url.host?.lowercased(),
              let source = source(for: host) else {
            if let url = URL(string: candidate),
               let host = url.host?.lowercased() {
                throw RequestHandlerLinkError.unsupportedHost(host)
            }
            throw RequestHandlerLinkError.invalidURL
        }
        var segments = url.pathComponents
            .filter { $0 != "/" && !$0.isEmpty }
            .map(cleanSegment)
        while segments.first?.lowercased() == "-" {
            segments.removeFirst()
        }
        guard !segments.isEmpty else {
            throw RequestHandlerLinkError.missingProject
        }

        if source == .github {
            guard segments.count >= 2 else {
                throw RequestHandlerLinkError.missingProject
            }
            guard !ignoredGitHubSegments.contains(segments[0].lowercased()) else {
                throw RequestHandlerLinkError.missingProject
            }
            let namespace = segments[0]
            let project = segments[1]
            return buildReference(
                source: .github,
                host: host,
                namespace: namespace,
                project: project,
                segments: [namespace, project]
            )
        }
        guard segments.count >= 1 else {
            throw RequestHandlerLinkError.missingProject
        }
        let project = segments.last ?? ""
        let namespaceSegments = segments.dropLast()
        let namespace = namespaceSegments.joined(separator: "/")
        return buildReference(
            source: .gitlab,
            host: host,
            namespace: namespace.isEmpty ? project : namespace,
            project: project,
            segments: segments
        )
    }
    private static func parseSSH(_ input: String) throws -> RequestHandlerGitReference {
        let pieces = input.split(separator: "@", maxSplits: 1)
        guard pieces.count == 2 else {
            throw RequestHandlerLinkError.invalidURL
        }
        let hostAndPath = pieces[1]
        guard let colon = hostAndPath.firstIndex(of: ":") else {
            throw RequestHandlerLinkError.invalidURL
        }
        let host = String(hostAndPath[..<colon]).lowercased()
        let path = String(hostAndPath[hostAndPath.index(after: colon)...])
        guard let source = source(for: host) else {
            throw RequestHandlerLinkError.unsupportedHost(host)
        }
        let segments = path.split(separator: "/")
            .map(String.init)
            .map(cleanSegment)
            .filter { !$0.isEmpty }
        guard !segments.isEmpty else {
            throw RequestHandlerLinkError.missingProject
        }
        if source == .github {
            guard segments.count >= 2 else {
                throw RequestHandlerLinkError.missingProject
            }
            return buildReference(
                source: .github,
                host: host,
                namespace: segments[0],
                project: segments[1],
                segments: Array(segments.prefix(2))
            )
        }
        let project = segments.last ?? ""
        let namespaceSegments = segments.dropLast()
        return buildReference(
            source: .gitlab,
            host: host,
            namespace: namespaceSegments.joined(separator: "/"),
            project: project,
            segments: segments
        )
    }
    private static func source(for host: String) -> RequestHandlerGitSource? {
        if host == "github.com" || host.hasSuffix(".github.com") {
            return .github
        }
        if host == "gitlab.com" || host.contains("gitlab") {
            return .gitlab
        }
        return nil
    }
    private static func cleanSegment(_ segment: String) -> String {
        segment.hasSuffix(".git") ? String(segment.dropLast(4)) : segment
    }
    private static func buildReference(
        source: RequestHandlerGitSource,
        host: String,
        namespace: String,
        project: String,
        segments: [String]
    ) -> RequestHandlerGitReference {
        let fullPath = segments.joined(separator: "/")
        let displayName = source == .github
            ? "\(namespace)/\(project)"
            : fullPath
        let normalizedURL = URL(string: "https://\(host)/\(fullPath)")!
        return RequestHandlerGitReference(
            source: source,
            host: host,
            namespace: namespace,
            project: project,
            fullPath: fullPath,
            displayName: displayName,
            normalizedURL: normalizedURL
        )
    }
}
public struct RequestHandlerCommitRecord: Codable, Equatable, Sendable {
    public let sha: String
    public let author: String
    public let timestamp: TimeInterval
    public let project: String
}
public struct RequestHandlerCommitMetrics: Codable, Equatable, Sendable {
    public let totalCommits: Int
    public let uniqueAuthors: Int
    public let firstTimestamp: TimeInterval?
    public let lastTimestamp: TimeInterval?
}
public struct RequestHandlerCommitCalculator: Sendable {
    public init() {}
    public func calculate(
        _ records: [RequestHandlerCommitRecord],
        deduplicateBySHA: Bool = true
    ) -> RequestHandlerCommitMetrics {
        var unique: [RequestHandlerCommitRecord] = records
        if deduplicateBySHA {
            var seen = Set<String>()
            unique = records.filter {
                seen.insert("\($0.project):\($0.sha)").inserted
            }
        }
        let timestamps = unique.map(\.timestamp)
        let authors = Set(unique.map(\.author).filter { !$0.isEmpty })
        return RequestHandlerCommitMetrics(
            totalCommits: unique.count,
            uniqueAuthors: authors.count,
            firstTimestamp: timestamps.min(),
            lastTimestamp: timestamps.max()
        )
    }
}

