import Foundation
import SwiftUI

enum ForgeSource: String, Codable, CaseIterable {
    case github = "GitHub"
    case gitlab = "GitLab Group"
}

enum FileAction: String, Codable {
    case added = "A"
    case modified = "M"
    case deleted = "D"
}

struct CommitFileChange: Identifiable, Hashable {
    let id = UUID()
    let path: String
    let action: FileAction
}

struct RepoCommitEvent: Identifiable {
    let id: String
    let projectName: String // Repo name or GitLab subgroup/project path
    let author: String
    let timestamp: Date
    let changes: [CommitFileChange]
}
