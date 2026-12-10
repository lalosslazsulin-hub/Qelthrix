@MainActor
class RepoHistoryService: ObservableObject {
    @Published var events: [RepoCommitEvent] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    func loadVisualization(source: ForgeSource, identifier: String, token: String? = nil) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            switch source {
            case .github:
                // identifier format: "owner/repo"
                self.events = try await fetchGitHubHistory(repo: identifier, token: token)
            case .gitlab:
                // identifier format: "group-id-or-slug"
                self.events = try await fetchGitLabGroupHistory(group: identifier, token: token)
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - GitHub REST Fetcher
    private func fetchGitHubHistory(repo: String, token: String?) async throws -> [RepoCommitEvent] {
        guard let url = URL(string: "https://github.com") else {
            throw URLError(.badURL)
        }
        
        var request = URLRequest(url: url)
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, _) = try await URLSession.shared.data(for: request)
        let rawCommits = try JSONDecoder().decode([GitHubCommitDTO].self, from: data)
        let isoFormatter = ISO8601DateFormatter()

        // Fetch file trees for each commit in parallel
        return await withTaskGroup(of: RepoCommitEvent?.self) { group in
            for item in rawCommits {
                group.addTask {
                    guard let detailURL = URL(string: item.url) else { return nil }
                    var detailReq = URLRequest(url: detailURL)
                    if let token, !token.isEmpty {
                        detailReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    }
                    guard let (detailData, _) = try? await URLSession.shared.data(for: detailReq),
                          let detail = try? JSONDecoder().decode(GitHubCommitDetailDTO.self, from: detailData) else {
                        return nil
                    }

                    let changes = detail.files.map { file in
                        let action: FileAction = file.status == "added" ? .added : (file.status == "removed" ? .deleted : .modified)
                        return CommitFileChange(path: file.filename, action: action)
                    }

                    return RepoCommitEvent(
                        id: item.sha,
                        projectName: repo,
                        author: item.commit.author.name,
                        timestamp: isoFormatter.date(from: item.commit.author.date) ?? Date(),
                        changes: changes
                    )
                }
            }

            var results: [RepoCommitEvent] = []
            for await event in group {
                if let event { results.append(event) }
            }
            return results.sorted { $0.timestamp < $1.timestamp }
        }
    }

    // MARK: - GitLab Group Fetcher
    private func fetchGitLabGroupHistory(group: String, token: String?) async throws -> [RepoCommitEvent] {
        let encodedGroup = group.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? group
        guard let projectsURL = URL(string: "https://gitlab.com") else {
            throw URLError(.badURL)
        }

        var req = URLRequest(url: projectsURL)
        if let token, !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
        }

        let (data, _) = try await URLSession.shared.data(for: req)
        let projects = try JSONDecoder().decode([GitLabProjectDTO].self, from: data)
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var allEvents: [RepoCommitEvent] = []

        for project in projects {
            guard let commitsURL = URL(string: "https://gitlab.com") else { continue }
            var commitReq = URLRequest(url: commitsURL)
            if let token, !token.isEmpty {
                commitReq.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
            }

            guard let (cData, _) = try? await URLSession.shared.data(for: commitReq),
                  let commits = try? JSONDecoder().decode([GitLabCommitDTO].self, from: cData) else { continue }

            for commit in commits {
                // Fetch diff paths per commit
                guard let diffURL = URL(string: "https://gitlab.com") else { continue }
                var diffReq = URLRequest(url: diffURL)
                if let token, !token.isEmpty {
                    diffReq.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
                }

                let changes: [CommitFileChange]
                if let (dData, _) = try? await URLSession.shared.data(for: diffReq),
                   let diffs = try? JSONDecoder().decode([GitLabDiffDTO].self, from: dData) {
                    changes = diffs.map { diff in
                        let action: FileAction = diff.new_file ? .added : (diff.deleted_file ? .deleted : .modified)
                        // Prefix with project path so multiple group repos branch out cleanly
                        return CommitFileChange(path: "\(project.path_with_namespace)/\(diff.new_path)", action: action)
                    }
                } else {
                    changes = []
                }

                allEvents.append(RepoCommitEvent(
                    id: commit.id,
                    projectName: project.path_with_namespace,
                    author: commit.author_name,
                    timestamp: isoFormatter.date(from: commit.created_at) ?? Date(),
                    changes: changes
                ))
            }
        }

        return allEvents.sorted { $0.timestamp < $1.timestamp }
    }
}

// MARK: - API DTOs
private struct GitHubCommitDTO: Decodable {
    let sha: String
    let url: String
    let commit: CommitInner
    struct CommitInner: Decodable {
        let author: AuthorInner
        struct AuthorInner: Decodable {
            let name: String
            let date: String
        }
    }
}

private struct GitHubCommitDetailDTO: Decodable {
    let files: [FileDTO]
    struct FileDTO: Decodable {
        let filename: String
        let status: String
    }
}

private struct GitLabProjectDTO: Decodable {
    let id: Int
    let path_with_namespace: String
}

private struct GitLabCommitDTO: Decodable {
    let id: String
    let author_name: String
    let created_at: String
}

private struct GitLabDiffDTO: Decodable {
    let new_path: String
    let new_file: Bool
    let deleted_file: Bool
}
