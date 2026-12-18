// CommitSummary.swift
// Replaces commitSummary.ts — generates structured commit summaries from git diffs and metadata.

import Foundation

// MARK: - Domain Models

enum CommitChangeType: String, Codable, CaseIterable, Sendable {
    case feat
    case fix
    case refactor
    case perf
    case docs
    case test
    case build
    case ci
    case chore
    case style
    case revert

    var displayLabel: String {
        switch self {
        case .feat: return "Features"
        case .fix: return "Bug Fixes"
        case .refactor: return "Refactoring"
        case .perf: return "Performance"
        case .docs: return "Documentation"
        case .test: return "Tests"
        case .build: return "Build System"
        case .ci: return "CI/CD"
        case .chore: return "Chores"
        case .style: return "Code Style"
        case .revert: return "Reverts"
        }
    }
}

struct FileDiffStat: Codable, Equatable, Sendable {
    let path: String
    let additions: Int
    let deletions: Int
    let isBinary: Bool
    let status: FileChangeStatus

    enum FileChangeStatus: String, Codable, Sendable {
        case added
        case modified
        case deleted
        case renamed
    }

    var netDelta: Int { additions - deletions }
    var totalChurn: Int { additions + deletions }
}

struct CommitRecord: Codable, Identifiable, Sendable {
    let id: String
    let author: String
    let email: String
    let timestamp: Date
    let subject: String
    let body: String?
    let files: [FileDiffStat]
    let breakingChanges: [String]
    let issueReferences: [String]

    var totalAdditions: Int { files.reduce(0) { $0 + $1.additions } }
    var totalDeletions: Int { files.reduce(0) { $0 + $1.deletions } }
}

struct CommitSummaryReport: Codable, Sendable {
    let generatedAt: Date
    let rangeLabel: String
    let commitCount: Int
    let totalAdditions: Int
    let totalDeletions: Int
    let breakingChanges: [String]
    let issueReferences: [String]
    let groupedCommits: [CommitChangeType: [CommitRecord]]
    let topHotspots: [FileDiffStat]
    let highlights: [String]
}

// MARK: - Parser & Classifier

struct CommitClassifier: Sendable {
    private static let conventionalPattern = try? NSRegularExpression(
        pattern: #"^(feat|fix|refactor|perf|docs|test|build|ci|chore|style|revert)(\([^)]+\))?!?:\s*(.+)$"#,
        options: [.caseInsensitive]
    )

    private static let issuePattern = try? NSRegularExpression(
        pattern: #"(?i)\b(?:closes|fixes|resolves|refs?)?\s*#([0-9]+)\b"#,
        options: []
    )

    func classify(subject: String, body: String?) -> CommitChangeType {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex = Self.conventionalPattern,
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let typeRange = Range(match.range(at: 1), in: trimmed) {
            let token = trimmed[typeRange].lowercased()
            if let parsed = CommitChangeType(rawValue: token) {
                return parsed
            }
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("revert") { return .revert }
        if lower.contains("fix") || lower.contains("bug") || lower.contains("patch") { return .fix }
        if lower.contains("test") || lower.contains("spec") { return .test }
        if lower.contains("doc") || lower.contains("readme") { return .docs }
        if lower.contains("refactor") || lower.contains("clean") { return .refactor }
        if let body = body, body.lowercased().contains("breaking change") { return .refactor }
        return .chore
    }

    func extractIssues(from text: String) -> [String] {
        guard let regex = Self.issuePattern else { return [] }
        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: nsRange)
        var seen = Set<String>()
        var ordered: [String] = []
        for match in matches {
            if let range = Range(match.range(at: 1), in: text) {
                let tag = "#\(text[range])"
                if seen.insert(tag).inserted {
                    ordered.append(tag)
                }
            }
        }
        return ordered
    }
}

// MARK: - Summarizer Engine

enum CommitSummaryError: Error, LocalizedError, Sendable {
    case emptyCommitList
    case encodingFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyCommitList:
            return "Cannot generate a commit summary from an empty commit list."
        case .encodingFailed(let reason):
            return "Failed to encode commit summary: \(reason)"
        }
    }
}

struct CommitSummaryGenerator: Sendable {
    let classifier: CommitClassifier
    let hotspotLimit: Int

    init(classifier: CommitClassifier = CommitClassifier(), hotspotLimit: Int = 5) {
        self.classifier = classifier
        self.hotspotLimit = max(1, hotspotLimit)
    }

    func generateReport(commits: [CommitRecord], rangeLabel: String) throws -> CommitSummaryReport {
        guard !commits.isEmpty else {
            throw CommitSummaryError.emptyCommitList
        }

        var grouped: [CommitChangeType: [CommitRecord]] = [:]
        for type in CommitChangeType.allCases {
            grouped[type] = []
        }

        var additionsSum = 0
        var deletionsSum = 0
        var breakingSet = Set<String>()
        var issueSet = Set<String>()
        var fileTotals: [String: FileDiffStat] = [:]

        for commit in commits {
            let category = classifier.classify(subject: commit.subject, body: commit.body)
            grouped[category, default: []].append(commit)

            additionsSum += commit.totalAdditions
            deletionsSum += commit.totalDeletions

            for change in commit.breakingChanges where !change.isEmpty {
                breakingSet.insert(change)
            }

            for issue in commit.issueReferences {
                issueSet.insert(issue)
            }
            let combinedText = [commit.subject, commit.body ?? ""].joined(separator: "\n")
            for issue in classifier.extractIssues(from: combinedText) {
                issueSet.insert(issue)
            }

            for file in commit.files {
                if var existing = fileTotals[file.path] {
                    existing = FileDiffStat(
                        path: file.path,
                        additions: existing.additions + file.additions,
                        deletions: existing.deletions + file.deletions,
                        isBinary: existing.isBinary || file.isBinary,
                        status: file.status
                    )
                    fileTotals[file.path] = existing
                } else {
                    fileTotals[file.path] = file
                }
            }
        }

        let hotspots = fileTotals.values
            .sorted { lhs, rhs in
                if lhs.totalChurn != rhs.totalChurn { return lhs.totalChurn > rhs.totalChurn }
                return lhs.path < rhs.path
            }
            .prefix(hotspotLimit)
            .map { $0 }

        let highlights = buildHighlights(
            commits: commits,
            grouped: grouped,
            additions: additionsSum,
            deletions: deletionsSum,
            breakingCount: breakingSet.count
        )

        return CommitSummaryReport(
            generatedAt: Date(),
            rangeLabel: rangeLabel,
            commitCount: commits.count,
            totalAdditions: additionsSum,
            totalDeletions: deletionsSum,
            breakingChanges: breakingSet.sorted(),
            issueReferences: issueSet.sorted(),
            groupedCommits: grouped,
            topHotspots: hotspots,
            highlights: highlights
        )
    }

    private func buildHighlights(
        commits: [CommitRecord],
        grouped: [CommitChangeType: [CommitRecord]],
        additions: Int,
        deletions: Int,
        breakingCount: Int
    ) -> [String] {
        var lines: [String] = []
        let authors = Set(commits.map(\.author)).count
        lines.append("Processed \(commits.count) commits across \(authors) contributor(s) (+\(additions)/-\(deletions)).")

        let featureCount = grouped[.feat]?.count ?? 0
        let fixCount = grouped[.fix]?.count ?? 0
        if featureCount > 0 || fixCount > 0 {
            lines.append("Shipped \(featureCount) feature(s) and resolved \(fixCount) bug fix(es).")
        }
        if breakingCount > 0 {
            lines.append("Contains \(breakingCount) breaking change(s) requiring migration notes.")
        }
        return lines
    }
}

// MARK: - Formatters

enum SummaryOutputFormat: String, Sendable {
    case markdown
    case json
}

struct CommitSummaryFormatter: Sendable {
    func render(report: CommitSummaryReport, format: SummaryOutputFormat) throws -> String {
        switch format {
        case .markdown:
            return renderMarkdown(report)
        case .json:
            return try renderJSON(report)
        }
    }

    private func renderMarkdown(_ report: CommitSummaryReport) -> String {
        var lines: [String] = [
            "# Commit Summary: \(report.rangeLabel)",
            "",
            "- **Commits:** \(report.commitCount)",
            "- **Changes:** +\(report.totalAdditions) / -\(report.totalDeletions)",
            "- **Issues Referenced:** \(report.issueReferences.isEmpty ? "None" : report.issueReferences.joined(separator: ", "))",
            ""
        ]

        if !report.highlights.isEmpty {
            lines.append("## Highlights")
            for item in report.highlights {
                lines.append("- \(item)")
            }
            lines.append("")
        }

        if !report.breakingChanges.isEmpty {
            lines.append("## Breaking Changes")
            for change in report.breakingChanges {
                lines.append("- **BREAKING:** \(change)")
            }
            lines.append("")
        }

        for type in CommitChangeType.allCases {
            guard let items = report.groupedCommits[type], !items.isEmpty else { continue }
            lines.append("## \(type.displayLabel)")
            for commit in items {
                let shortSHA = String(commit.id.prefix(7))
                lines.append("- `\(shortSHA)` \(commit.subject) (*\(commit.author)*)")
            }
            lines.append("")
        }

        if !report.topHotspots.isEmpty {
            lines.append("## File Hotspots")
            for file in report.topHotspots {
                lines.append("- `\(file.path)` (+\(file.additions)/-\(file.deletions))")
            }
        }

        return lines.joined(separator: "\n")
    }

    private func renderJSON(_ report: CommitSummaryReport) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(report)
            guard let string = String(data: data, encoding: .utf8) else {
                throw CommitSummaryError.encodingFailed("UTF-8 conversion failed.")
            }
            return string
        } catch let error as CommitSummaryError {
            throw error
        } catch {
            throw CommitSummaryError.encodingFailed(error.localizedDescription)
        }
    }
}

// MARK: - CLI Entrypoint

@main
struct CommitSummaryCLI {
    static func main() {
        let sampleCommits = [
            CommitRecord(
                id: "9f8e7d6c5b4a3210",
                author: "Alex Rivera",
                email: "alex@example.com",
                timestamp: Date(),
                subject: "feat(summary): replace commitSummary.ts with Swift implementation",
                body: "Closes #412",
                files: [
                    FileDiffStat(path: "Sources/CommitSummary.swift", additions: 281, deletions: 0, isBinary: false, status: .added),
                    FileDiffStat(path: "src/commitSummary.ts", additions: 0, deletions: 310, isBinary: false, status: .deleted)
                ],
                breakingChanges: ["Removed legacy TypeScript commitSummary module exports."],
                issueReferences: ["#412"]
            ),
            CommitRecord(
                id: "1a2b3c4d5e6f7890",
                author: "Samira Patel",
                email: "samira@example.com",
                timestamp: Date(),
                subject: "fix(parser): handle scoped conventional commits with exclamation mark",
                body: nil,
                files: [
                    FileDiffStat(path: "Sources/CommitSummary.swift", additions: 14, deletions: 6, isBinary: false, status: .modified)
                ],
                breakingChanges: [],
                issueReferences: []
            )
        ]

        let generator = CommitSummaryGenerator()
        let formatter = CommitSummaryFormatter()

        do {
            let report = try generator.generateReport(commits: sampleCommits, rangeLabel: "v1.4.0..v1.5.0")
            let output = try formatter.render(report: report, format: .markdown)
            print(output)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            Foundation.exit(1)
        }
    }
}
  
