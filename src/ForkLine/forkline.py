code = """import Foundation

public struct ForklineLinkReport: Codable, Sendable {
    public let sourceURL: URL
    public let hostType: String
    public let namespace: String
    public let targetName: String
    public let isGroupOrOrg: Bool
    public let normalizedCloneURL: URL
}

public enum ForklineAnalyzerError: Error, LocalizedError {
    case invalidURL
    case unsupportedHost(String)
    case missingRepositoryPath

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The provided string is not a valid URL."
        case .unsupportedHost(let host):
            return "Unsupported Git host: \\(host)."
        case .missingRepositoryPath:
            return "URL must include an owner, group, or repository path."
        }
    }
}

public final class ForklineLinkAnalyzer: Sendable {
    private static let blockedSegments: Set<String> = [
        "explore", "trending", "topics", "settings", "notifications", "issues", "pulls"
    ]
    public init() {}

    public func analyze(_ rawInput: String) throws -> ForklineLinkReport {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.contains("://") ? trimmed : "https://\\(trimmed)"
        guard let url = URL(string: candidate), let host = url.host?.lowercased() else {
            throw ForklineAnalyzerError.invalidURL
        }

        let hostType: String
        if host == "github.com" || host.hasSuffix(".github.com") {
            hostType = "github"
        } else if host == "gitlab.com" || host.contains("gitlab") {
            hostType = "gitlab"
        } else {
            throw ForklineAnalyzerError.unsupportedHost(host)
        }

        let cleanSegments = url.pathComponents
            .filter { $0 != "/" && !$0.isEmpty }
            .map { $0.hasSuffix(".git") ? String($0.dropLast(4)) : $0 }

        guard let first = cleanSegments.first, !Self.blockedSegments.contains(first.lowercased()) else {
            throw ForklineAnalyzerError.missingRepositoryPath
        }

        if hostType == "github" {
            let isOrg = cleanSegments.count == 1
            let target = isOrg ? first : cleanSegments[1]
            let clonePath = isOrg ? "/\\(first)" : "/\\(first)/\\(target).git"
            let cloneURL = URL(string: "https://\\(host)\\(clonePath)") ?? url
            return ForklineLinkReport(
                sourceURL: url, hostType: hostType, namespace: first,
                targetName: target, isGroupOrOrg: isOrg, normalizedCloneURL: cloneURL
            )
        }
        let isGroup = cleanSegments.count == 1 || cleanSegments.contains("-")
        let groupSegments = cleanSegments.prefix { $0 != "-" }
        let namespace = groupSegments.dropLast().joined(separator: "/")
        let target = groupSegments.last ?? first
        let cloneSuffix = isGroup ? "" : ".git"
        let cloneURL = URL(string: "https://\\(host)/\\(groupSegments.joined(separator: "/"))\\(cloneSuffix)") ?? url
        return ForklineLinkReport(
            sourceURL: url, hostType: hostType, namespace: namespace.isEmpty ? first : namespace,
            targetName: target, isGroupOrOrg: isGroup, normalizedCloneURL: cloneURL
        )
    }
}"""

lines = code.splitlines()
print("Line count:", len(lines))
