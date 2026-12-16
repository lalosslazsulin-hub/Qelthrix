import Foundation
import SwiftUI

enum QelthrixRESTError: Error, LocalizedError {
    case invalidURL
    case unsupportedHost
    case invalidRepositoryInput
    case invalidGroupInput
    case httpStatus(Int)
    case noCommits

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The repository URL is invalid."
        case .unsupportedHost:
            return "Use a GitHub or GitLab URL."
        case .invalidRepositoryInput:
            return "Enter an owner/repository or GitHub repository URL."
        case .invalidGroupInput:
            return "Enter a GitLab group slug or group URL."
        case .httpStatus(let code):
            return "The REST API returned HTTP status \(code)."
        case .noCommits:
            return "No commits were returned by the repository."
        }
    }
}

struct QelthrixRepositoryReference: Equatable, Sendable {
    let source: ForgeSource
    let owner: String
    let repository: String
    let displayName: String

    var gitHubAPIPath: String {
        "/repos/\(owner)/\(repository)"
    }
}

enum QelthrixRepositoryParser {
    static func parse(_ rawValue: String, fallbackSource: ForgeSource) -> QelthrixRepositoryReference? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let host = url.host?.lowercased() {
            if host == "github.com" || host.hasSuffix(".github.com") {
                let parts = cleanPath(url.path)
                guard parts.count >= 2 else { return nil }
                let owner = parts[0]
                let repository = parts[1].replacingOccurrences(of: ".git", with: "")
                guard !owner.isEmpty, !repository.isEmpty else { return nil }
                return QelthrixRepositoryReference(
                    source: .github,
                    owner: owner,
                    repository: repository,
                    displayName: "\(owner)/\(repository)"
                )
            }

            if host == "gitlab.com" || host.contains("gitlab") {
                let parts = cleanPath(url.path)
                guard parts.count >= 1 else { return nil }
                let group = parts.joined(separator: "/")
                return QelthrixRepositoryReference(
                    source: .gitlab,
                    owner: parts.first ?? "",
                    repository: parts.dropFirst().joined(separator: "/"),
                    displayName: group
                )
            }
        }

        let parts = trimmed
            .replacingOccurrences(of: "\.git", with: "")
            .split(separator: "/")
            .map(String.init)

        switch fallbackSource {
        case .github:
            guard parts.count >= 2 else { return nil }
            let owner = parts[parts.count - 2]
            let repository = parts.last ?? ""
            guard !owner.isEmpty, !repository.isEmpty else { return nil }
            return QelthrixRepositoryReference(
                source: .github,
                owner: owner,
                repository: repository,
                displayName: "\(owner)/\(repository)"
            )
        case .gitlab:
            let group = parts.joined(separator: "/")
            guard !group.isEmpty else { return nil }
            return QelthrixRepositoryReference(
                source: .gitlab,
                owner: parts.first ?? "",
                repository: parts.dropFirst().joined(separator: "/"),
                displayName: group
            )
        }
    }

    private static func cleanPath(_ path: String) -> [String] {
        path.split(separator: "/")
            .map { $0.replacingOccurrences(of: ".git", with: "") }
            .filter { !$0.isEmpty }
    }
}

struct QelthrixCommitCalculator {
    let commits: [RepoCommitEvent]

    var exactCommitCount: Int { commits.count }

    var uniqueAuthors: Set<String> {
        Set(commits.map { normalizedAuthor($0.author) }.filter { !$0.isEmpty })
    }

    var uniqueAuthorCount: Int { uniqueAuthors.count }

    var addedFileCount: Int {
        commits.flatMap(\.changes).filter { $0.action == .added }.count
    }

    var modifiedFileCount: Int {
        commits.flatMap(\.changes).filter { $0.action == .modified }.count
    }

    var deletedFileCount: Int {
        commits.flatMap(\.changes).filter { $0.action == .deleted }.count
    }

    var touchedFileCount: Int {
        Set(commits.flatMap(\.changes).map(\.path)).count
    }

    var firstCommitDate: Date? { commits.map(\.timestamp).min() }

    var lastCommitDate: Date? { commits.map(\.timestamp).max() }

    var averageChangesPerCommit: Double {
        guard !commits.isEmpty else { return 0 }
        return Double(commits.reduce(0) { $0 + $1.changes.count }) / Double(commits.count)
    }

    private func normalizedAuthor(_ author: String) -> String {
        author.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct QelthrixTreeBuilder {
    struct Snapshot: Equatable, Sendable {
        let directories: Set<String>
        let files: Set<String>
        let addedFiles: Set<String>
        let modifiedFiles: Set<String>
        let deletedFiles: Set<String>
    }

    static func snapshot(for changes: [CommitFileChange]) -> Snapshot {
        var directories = Set<String>()
        var files = Set<String>()
        var added = Set<String>()
        var modified = Set<String>()
        var deleted = Set<String>()

        for change in changes {
            let components = change.path.split(separator: "/").map(String.init)
            if components.count > 1 {
                var directory = ""
                for component in components.dropLast() {
                    directory = directory.isEmpty ? component : "\(directory)/\(component)"
                    directories.insert(directory)
                }
            }

            files.insert(change.path)
            switch change.action {
            case .added:
                added.insert(change.path)
            case .modified:
                modified.insert(change.path)
            case .deleted:
                deleted.insert(change.path)
                files.remove(change.path)
            }
        }

        return Snapshot(
            directories: directories,
            files: files,
            addedFiles: added,
            modifiedFiles: modified,
            deletedFiles: deleted
        )
    }
}

struct QelthrixActionDescriptor: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let iconName: String
}

enum QelthrixRepositoryAction {
    static func fromLoad(
        source: ForgeSource,
        rawInput: String,
        commitCount: Int
    ) -> [QelthrixActionDescriptor] {
        guard let reference = QelthrixRepositoryParser.parse(rawInput, fallbackSource: source) else {
            return [QelthrixActionDescriptor(
                id: "invalid-url",
                title: "Check repository URL",
                detail: "The URL or identifier could not be parsed.",
                iconName: "exclamationmark.triangle"
            )]
        }

        let sourceName = reference.source == .github ? "GitHub" : "GitLab"
        return [
            QelthrixActionDescriptor(
                id: "source",
                title: "REST source",
                detail: "Loaded \(sourceName) history for \(reference.displayName)",
                iconName: "network"
            ),
            QelthrixActionDescriptor(
                id: "commits",
                title: "Commit calculator",
                detail: "\(commitCount) exact commit events",
                iconName: "number"
            ),
            QelthrixActionDescriptor(
                id: "tree",
                title: "Tree visualization",
                detail: "Graphing file and directory changes",
                iconName: "point.3.connected.trianglepath.dotted"
            )
        ]
    }
}

@MainActor
final class RepoHistoryService: ObservableObject {
    @Published private(set) var events: [RepoCommitEvent] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var actions: [QelthrixActionDescriptor] = []
    @Published private(set) var reference: QelthrixRepositoryReference?
    @Published private(set) var exactCommitCount = 0

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func loadVisualization(source: ForgeSource, identifier: String, token: String? = nil) async {
        isLoading = true
        errorMessage = nil
        actions = []

        defer { isLoading = false }

        guard let reference = QelthrixRepositoryParser.parse(identifier, fallbackSource: source) else {
            errorMessage = source == .github
                ? QelthrixRESTError.invalidRepositoryInput.localizedDescription
                : QelthrixRESTError.invalidGroupInput.localizedDescription
            return
        }

        self.reference = reference

        do {
            var loadedEvents: [RepoCommitEvent]
            switch reference.source {
            case .github:
                loadedEvents = try await fetchGitHubHistory(reference: reference, token: token)
            case .gitlab:
                loadedEvents = try await fetchGitLabHistory(reference: reference, token: token)
            }

            guard !loadedEvents.isEmpty else { throw QelthrixRESTError.noCommits }

            let sortedEvents = loadedEvents.sorted { $0.timestamp < $1.timestamp }
            let calculator = QelthrixCommitCalculator(commits: sortedEvents)
            events = sortedEvents
            exactCommitCount = calculator.exactCommitCount
            actions = QelthrixRepositoryAction.fromLoad(
                source: reference.source,
                rawInput: identifier,
                commitCount: exactCommitCount
            )
        } catch {
            events = []
            exactCommitCount = 0
            errorMessage = error.localizedDescription
        }
    }

    private func fetchGitHubHistory(
        reference: QelthrixRepositoryReference,
        token: String?
    ) async throws -> [RepoCommitEvent] {
        var allCommits: [GitHubCommitDTO] = []
        var page = 1

        while true {
            var components = URLComponents(string: "https://api.github.com/repos/\(reference.owner)/\(reference.repository)/commits")
            components?.queryItems = [
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(page))
            ]
            guard let url = components?.url else { throw QelthrixRESTError.invalidURL }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            if let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let (data, response) = try await session.data(for: request)
            try validate(response)
            let pageCommits = try JSONDecoder().decode([GitHubCommitDTO].self, from: data)
            allCommits.append(contentsOf: pageCommits)
            guard pageCommits.count == 100 else { break }
            page += 1
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        return try await withThrowingTaskGroup(of: RepoCommitEvent?.self) { group in
            for commit in allCommits {
                group.addTask {
                    guard let detailURL = URL(string: "https://api.github.com/repos/\(reference.owner)/\(reference.repository)/commits/\(commit.sha)") else {
                        return nil
                    }
                    var request = URLRequest(url: detailURL)
                    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                    if let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
                        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    }
                    let (detailData, detailResponse) = try await self.session.data(for: request)
                    try validate(detailResponse)
                    let detail = try JSONDecoder().decode(GitHubCommitDetailDTO.self, from: detailData)
                    let changes = detail.files.map {
                        let action: FileAction
                        switch $0.status {
                        case "added": action = .added
                        case "removed": action = .deleted
                        default: action = .modified
                        }
                        return CommitFileChange(path: $0.filename, action: action)
                    }
                    let date = formatter.date(from: commit.commit.author.date)
                        ?? ISO8601DateFormatter().date(from: commit.commit.author.date)
                        ?? Date(timeIntervalSince1970: 0)
                    return RepoCommitEvent(
                        id: commit.sha,
                        projectName: reference.displayName,
                        author: commit.commit.author.name,
                        timestamp: date,
                        changes: changes
                    )
                }
            }

            var events: [RepoCommitEvent] = []
            for try await event in group {
                if let event { events.append(event) }
            }
            return events
        }
    }

    private func fetchGitLabHistory(
        reference: QelthrixRepositoryReference,
        token: String?
    ) async throws -> [RepoCommitEvent] {
        let encodedGroup = reference.displayName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? reference.displayName
        var allProjects: [GitLabProjectDTO] = []
        var page = 1

        while true {
            var components = URLComponents(string: "https://gitlab.com/api/v4/groups/\(encodedGroup)/projects")
            components?.queryItems = [
                URLQueryItem(name: "include_subgroups", value: "true"),
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(page))
            ]
            guard let url = components?.url else { throw QelthrixRESTError.invalidURL }
            var request = URLRequest(url: url)
            applyGitLabToken(token, to: &request)
            let (data, response) = try await session.data(for: request)
            try validate(response)
            let projects = try JSONDecoder().decode([GitLabProjectDTO].self, from: data)
            allProjects.append(contentsOf: projects)
            guard projects.count == 100 else { break }
            page += 1
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var allEvents: [RepoCommitEvent] = []

        for project in allProjects {
            var commitPage = 1
            while true {
                var commitComponents = URLComponents(string: "https://gitlab.com/api/v4/projects/\(project.id)/repository/commits")
                commitComponents?.queryItems = [
                    URLQueryItem(name: "per_page", value: "100"),
                    URLQueryItem(name: "page", value: String(commitPage))
                ]
                guard let commitURL = commitComponents?.url else { throw QelthrixRESTError.invalidURL }
                var commitRequest = URLRequest(url: commitURL)
                applyGitLabToken(token, to: &commitRequest)
                let (commitData, commitResponse) = try await session.data(for: commitRequest)
                try validate(commitResponse)
                let commits = try JSONDecoder().decode([GitLabCommitDTO].self, from: commitData)

                for commit in commits {
                    let diffURL = URL(string: "https://gitlab.com/api/v4/projects/\(project.id)/repository/commits/\(commit.id)/diff")
                    var diffRequest = URLRequest(url: diffURL ?? URL(string: "https://gitlab.com")!)
                    applyGitLabToken(token, to: &diffRequest)
                    let (diffData, diffResponse) = try await session.data(for: diffRequest)
                    let diffs = (try? validate(diffResponse)) == nil
