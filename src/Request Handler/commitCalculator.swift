import Foundation

/// Models a single commit event within a GitHub repository or GitLab group.
public struct QxCommitRecord: Sendable, Hashable {
    public let sha: String
    public let author: String
    public let timestamp: TimeInterval
    public let projectScope: String
    public let filePaths: [String]
    public let additions: Int
    public let deletions: Int

    public init(
        sha: String,
        author: String,
        timestamp: TimeInterval,
        projectScope: String,
        filePaths: [String],
        additions: Int = 0,
        deletions: Int = 0
    ) {
        self.sha = sha
        self.author = author
        self.timestamp = timestamp
        self.projectScope = projectScope
        self.filePaths = filePaths
        self.additions = additions
        self.deletions = deletions
    }
}

/// Aggregated commit statistics computed for a Qelthrix visualization timeline.
public struct QxCommitMetrics: Sendable {
    public let totalCommits: Int
    public let uniqueAuthors: Int
    public let totalFilesTouched: Int
    public let totalAdditions: Int
    public let totalDeletions: Int
    public let startTimestamp: TimeInterval?
    public let endTimestamp: TimeInterval?
    public let extensionFrequencies: [String: Int]
    public let commitsPerBucket: [Int]
}

/// Calculates commit totals, author counts, file-extension distributions,
/// and time-bucketed activity series for Qelthrix.
public struct QelthrixCommitCalculator {
    public init() {}

    /// Computes commit metrics over a chronologically sorted list of commit records.
    ///
    /// - Parameters:
    ///   - records: Raw commit events from a repository or GitLab group.
    ///   - bucketCount: Number of intervals used for the timeline activity graph.
    ///   - deduplicateBySHA: Whether duplicate commit hashes should be collapsed.
    /// - Returns: A `QxCommitMetrics` summary ready for the Qelthrix UI and Metal engine.
    public func calculate(
        records: [QxCommitRecord],
        bucketCount: Int = 24,
        deduplicateBySHA: Bool = true
    ) -> QxCommitMetrics {
        let filtered: [QxCommitRecord]
        if deduplicateBySHA {
            var seen = Set<String>()
            filtered = records.filter { seen.insert("\($0.projectScope):\($0.sha)").inserted }
        } else {
            filtered = records
        }

        let sorted = filtered.sorted { $0.timestamp < $1.timestamp }
        guard let first = sorted.first, let last = sorted.last else {
            return QxCommitMetrics(
                totalCommits: 0,
                uniqueAuthors: 0,
                totalFilesTouched: 0,
                totalAdditions: 0,
                totalDeletions: 0,
                startTimestamp: nil,
                endTimestamp: nil,
                extensionFrequencies: [:],
                commitsPerBucket: Array(repeating: 0, count: max(1, bucketCount))
            )
        }

        var authors = Set<String>()
        var filesTouched = 0
        var additions = 0
        var deletions = 0
        var extCounts: [String: Int] = [:]

        let safeBuckets = max(1, bucketCount)
        var buckets = Array(repeating: 0, count: safeBuckets)
        let span = max(1.0, last.timestamp - first.timestamp)

        for record in sorted {
            authors.insert(record.author)
            filesTouched += record.filePaths.count
            additions += record.additions
            deletions += record.deletions

            for path in record.filePaths {
                let ext = extractExtension(from: path)
                extCounts[ext, default: 0] += 1
            }

            let ratio = (record.timestamp - first.timestamp) / span
            let index = min(safeBuckets - 1, max(0, Int(ratio * Double(safeBuckets))))
            buckets[index] += 1
        }

        return QxCommitMetrics(
            totalCommits: sorted.count,
            uniqueAuthors: authors.count,
            totalFilesTouched: filesTouched,
            totalAdditions: additions,
            totalDeletions: deletions,
            startTimestamp: first.timestamp,
            endTimestamp: last.timestamp,
            extensionFrequencies: extCounts,
            commitsPerBucket: buckets
        )
    }

    private func extractExtension(from path: String) -> String {
        let filename = (path as NSString).lastPathComponent
        guard let dotIndex = filename.lastIndex(of: "."), dotIndex != filename.startIndex else {
            return "none"
        }
        let ext = String(filename[filename.index(after: dotIndex)...]).lowercased()
        return ext.isEmpty ? "none" : ext
    }
}
