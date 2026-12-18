import Foundation
import SwiftUI

enum QelthrixRESTError: Error, LocalizedError {
    case invalidURL
    case unsupportedSource
    case invalidRepository
    case invalidGroup
    case httpStatus(Int)
    case noCommits

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The repository URL is invalid."
        case .unsupportedSource:
            return "Use a GitHub or GitLab URL."
        case .invalidRepository:
            return "Enter an owner/repository or GitHub repository URL."
        case .invalidGroup:
            return "Enter a GitLab group slug or group URL."
        case .httpStatus(let code):
            return "The REST API returned HTTP status \(code)."
        case .noCommits:
            return "No commits were returned by this source."
        }
    }
}

struct QelthrixRepositoryReference: Equatable, Sendable {
    let source: ForgeSource
    let owner: String
    let repository: String
    let displayName: String
}

enum QelthrixRepositoryParser {
    static func parse(_ input: String, fallback: ForgeSource) -> QelthrixRepositoryReference? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        if let url = URL(string: value), let host = url.host?.lowercased() {
            let parts = url.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
            if host == "github.com" || host.hasSuffix(".github.com") {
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
                guard !parts.isEmpty else { return nil }
                let group = parts.joined(separator: "/")
                return QelthrixRepositoryReference(
                    source: .gitlab,
                    owner: parts.first ?? "",
                    repository: parts.dropFirst().joined(separator: "/"),
                    displayName: group
                )
            }
        }

        let parts = value
            .replacingOccurrences(of: ".git", with: "")
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }

        switch fallback {
        case .github:
            guard parts.count >= 2 else { return nil }
            let owner = parts[parts.count - 2]
            let repository = parts[parts.count - 1]
            return QelthrixRepositoryReference(
                source: .github,
                owner: owner,
                repository: repository,
                displayName: "\(owner)/\(repository)"
            )
        case .gitlab:
            guard !parts.isEmpty else { return nil }
            return QelthrixRepositoryReference(
                source: .gitlab,
                owner: parts.first ?? "",
                repository: parts.dropFirst().joined(separator: "/"),
                displayName: parts.joined(separator: "/")
            )
        }
    }
}

struct QelthrixCommitCalculator {
    let commits: [RepoCommitEvent]

    var exactCommitCount: Int {
        commits.count
    }

    var authorNames: Set<String> {
        Set(commits.map(\.author).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    var authorCount: Int {
        authorNames.count
    }

    var addedCount: Int {
        commits.flatMap(\.changes).filter { $0.action == .added }.count
    }

    var modifiedCount: Int {
        commits.flatMap(\.changes).filter { $0.action == .modified }.count
    }

    var deletedCount: Int {
        commits.flatMap(\.changes).filter { $0.action == .deleted }.count
    }

    var touchedFileCount: Int {
        Set(commits.flatMap(\.changes).map(\.path)).count
    }

    var firstCommitDate: Date? {
        commits.map(\.timestamp).min()
    }

    var lastCommitDate: Date? {
        commits.map(\.timestamp).max()
    }

    var averageChangesPerCommit: Double {
        guard !commits.isEmpty else { return 0 }
        let total = commits.reduce(0) { $0 + $1.changes.count }
        return Double(total) / Double(commits.count)
    }
}

struct QelthrixTreeSnapshot: Equatable, Sendable {
    let directories: Set<String>
    let files: Set<String>
    let addedFiles: Set<String>
    let modifiedFiles: Set<String>
    let deletedFiles: Set<String>
}

enum QelthrixTreeBuilder {
    static func build(from commits: [RepoCommitEvent]) -> QelthrixTreeSnapshot {
        var directories = Set<String>()
        var files = Set<String>()
        var added = Set<String>()
        var modified = Set<String>()
        var deleted = Set<String>()

        for commit in commits {
            for change in commit.changes {
                let parts = change.path.split(separator: "/").map(String.init)
                var directory = ""
                for part in parts.dropLast() {
                    directory = directory.isEmpty ? part : "\(directory)/\(part)"
                    directories.insert(directory)
                }

                switch change.action {
                case .added:
                    files.insert(change.path)
                    added.insert(change.path)
                case .modified:
                    files.insert(change.path)
                    modified.insert(change.path)
                case .deleted:
                    files.remove(change.path)
                    deleted.insert(change.path)
                }
            }
        }

        return QelthrixTreeSnapshot(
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

enum QelthrixRepositoryActions {
    static func forLoad(reference: QelthrixRepositoryReference, commitCount: Int) -> [QelthrixActionDescriptor] {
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
                detail: "Built file and directory nodes",
                iconName: "point.3.connected.trianglepath.dotted"
            )
        ]
    }

    static func invalid(_ source: ForgeSource) -> [QelthrixActionDescriptor] {
        let detail = source == .github
            ? "Enter an owner/repository or GitHub URL."
            : "Enter a group slug or GitLab URL."
        return [QelthrixActionDescriptor(
            id: "invalid",
            title: "Check URL",
            detail: detail,
            iconName: "exclamationmark.triangle"
        )]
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
    @Published private(set) var treeSnapshot = QelthrixTreeSnapshot(
        directories: [],
        files: [],
        addedFiles: [],
        modifiedFiles: [],
        deletedFiles: []
    )

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func loadVisualization(source: ForgeSource, identifier: String, token: String? = nil) async {
        isLoading = true
        errorMessage = nil
        actions = []
        defer { isLoading = false }

        guard let parsed = QelthrixRepositoryParser.parse(identifier, fallback: source) else {
            actions = QelthrixRepositoryActions.invalid(source)
            errorMessage = source == .github
                ? QelthrixRESTError.invalidRepository.localizedDescription
                : QelthrixRESTError.invalidGroup.localizedDescription
            return
        }

        reference = parsed

        do {
            let loaded: [RepoCommitEvent]
            switch parsed.source {
            case .github:
                loaded = try await fetchGitHubHistory(reference: parsed, token: token)
            case .gitlab:
                loaded = try await fetchGitLabHistory(reference: parsed, token: token)
            }

            guard !loaded.isEmpty else { throw QelthrixRESTError.noCommits }

            let sorted = loaded.sorted { $0.timestamp < $1.timestamp }
            let calculator = QelthrixCommitCalculator(commits: sorted)
            events = sorted
            exactCommitCount = calculator.exactCommitCount
            treeSnapshot = QelthrixTreeBuilder.build(from: sorted)
            actions = QelthrixRepositoryActions.forLoad(reference: parsed, commitCount: exactCommitCount)
        } catch {
            events = []
            exactCommitCount = 0
            treeSnapshot = QelthrixTreeSnapshot(directories: [], files: [], addedFiles: [], modifiedFiles: [], deletedFiles: [])
            errorMessage = error.localizedDescription
        }
    }

    private func fetchGitHubHistory(reference: QelthrixRepositoryReference, token: String?) async throws -> [RepoCommitEvent] {
        var commits: [GitHubCommitDTO] = []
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
            applyBearerToken(token, to: &request)

            let (data, response) = try await session.data(for: request)
            try validate(response)
            let pageCommits = try JSONDecoder().decode([GitHubCommitDTO].self, from: data)
            commits.append(contentsOf: pageCommits)
            guard pageCommits.count == 100 else { break }
            page += 1
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        return try await withThrowingTaskGroup(of: RepoCommitEvent?.self) { group in
            for commit in commits {
                group.addTask {
                    let detailURL = URL(string: "https://api.github.com/repos/\(reference.owner)/\(reference.repository)/commits/\(commit.sha)")
                    guard let detailURL else { return nil }
                    var request = URLRequest(url: detailURL)
                    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                    applyBearerToken(token, to: &request)
                    let (data, response) = try await session.data(for: request)
                    try validate(response)
                    let detail = try JSONDecoder().decode(GitHubCommitDetailDTO.self, from: data)
                    let changes = detail.files.map { file -> CommitFileChange in
                        let action: FileAction
                        switch file.status {
                        case "added": action = .added
                        case "removed": action = .deleted
                        default: action = .modified
                        }
                        return CommitFileChange(path: file.filename, action: action)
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
    private func fetchGitLabHistory(reference: QelthrixRepositoryReference, token: String?) async throws -> [RepoCommitEvent] {
        let group = reference.displayName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? reference.displayName
        var projects: [GitLabProjectDTO] = []
        var components = URLComponents(string: "https://gitlab.com/api/v4/groups/\(group)/projects")
        components?.queryItems = [URLQueryItem(name: "include_subgroups", value: "true"), URLQueryItem(name: "per_page", value: "100")]
        guard let projectsURL = components?.url else { throw QelthrixRESTError.invalidURL }
        var projectRequest = URLRequest(url: projectsURL)
        applyGitLabToken(token, to: &projectRequest)
        let (projectData, projectResponse) = try await session.data(for: projectRequest)
        try validate(projectResponse)
        projects = try JSONDecoder().decode([GitLabProjectDTO].self, from: projectData)
        var events: [RepoCommitEvent] = []
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for project in projects {
            var commitComponents = URLComponents(string: "https://gitlab.com/api/v4/projects/\(project.id)/repository/commits")
            commitComponents?.queryItems = [URLQueryItem(name: "per_page", value: "100")]
            guard let commitURL = commitComponents?.url else { throw QelthrixRESTError.invalidURL }
            var commitRequest = URLRequest(url: commitURL)
            applyGitLabToken(token, to: &commitRequest)
            let (commitData, commitResponse) = try await session.data(for: commitRequest)
            try validate(commitResponse)
            let commits = try JSONDecoder().decode([GitLabCommitDTO].self, from: commitData)
            for commit in commits {
                var changes: [CommitFileChange] = []
                if let diffURL = URL(string: "https://gitlab.com/api/v4/projects/\(project.id)/repository/commits/\(commit.id)/diff") {
                    var diffRequest = URLRequest(url: diffURL)
                    applyGitLabToken(token, to: &diffRequest)
                    let (diffData, diffResponse) = try await session.data(for: diffRequest)
                    if (try? validate(diffResponse)) != nil {
                        let diffs = (try? JSONDecoder().decode([GitLabDiffDTO].self, from: diffData)) ?? []
                        changes = diffs.map { diff in
                            let action: FileAction = diff.new_file ? .added : (diff.deleted_file ? .deleted : .modified)
                            return CommitFileChange(path: diff.new_path.isEmpty ? diff.old_path : diff.new_path, action: action)
                        }
                    }
                }
                let date = formatter.date(from: commit.created_at) ?? Date(timeIntervalSince1970: 0)
                events.append(RepoCommitEvent(id: "\(project.id)-\(commit.id)", projectName: project.path_with_namespace, author: commit.author_name, timestamp: date, changes: changes))
            }
        }
        return events
    }
    private func applyBearerToken(_ token: String?, to request: inout URLRequest) { if let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") } }
    private func applyGitLabToken(_ token: String?, to request: inout URLRequest) { if let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty { request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN") } }
    private func validate(_ response: URLResponse) throws { guard let http = response as? HTTPURLResponse else { throw QelthrixRESTError.invalidURL }; guard (200...299).contains(http.statusCode) else { throw QelthrixRESTError.httpStatus(http.statusCode) } }
}
private struct GitHubCommitDTO: Decodable { let sha: String; let commit: InnerCommit }
private struct InnerCommit: Decodable { let author: InnerAuthor }
private struct InnerAuthor: Decodable { let name: String; let date: String }
private struct GitHubCommitDetailDTO: Decodable { let files: [GitHubFileDTO] }
private struct GitHubFileDTO: Decodable { let filename: String; let status: String }
private struct GitLabProjectDTO: Decodable { let id: Int; let path_with_namespace: String }
private struct GitLabCommitDTO: Decodable { let id: String; let author_name: String; let created_at: String }
private struct GitLabDiffDTO: Decodable { let old_path: String; let new_path: String; let new_file: Bool; let deleted_file: Bool }
// Qelthrix REST and visualization support.
// Qelthrix REST and visualization support.
// Qelthrix REST and visualization support.
// Qelthrix REST and visualization support.
// Qelthrix REST and visualization support.
// Qelthrix REST and visualization support.
// Qelthrix REST and visualization support.
  }
 }
}
