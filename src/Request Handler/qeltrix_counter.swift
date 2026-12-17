import Foundation

/// A raw commit event used to calculate repository activity.
public struct QxRawCommit: Codable, Sendable, Hashable {
    public let timestamp: Int64
    public let authorID: String
    public let filePath: String
    public let additions: UInt32
    public let deletions: UInt32

    public init(
        timestamp: Int64,
        authorID: String,
        filePath: String,
        additions: UInt32 = 0,
        deletions: UInt32 = 0
    ) {
        self.timestamp = timestamp
        self.authorID = authorID
        self.filePath = filePath
        self.additions = additions
        self.deletions = deletions
    }
}

/// An aggregated commit bucket for a fixed time interval.
public struct QxCommitBucket: Codable, Sendable, Hashable {
    public let startTimestamp: Int64
    public let endTimestamp: Int64
    public let commitCount: Int
    public let additions: UInt64
    public let deletions: UInt64
    public let authors: [String]

    public init(
        startTimestamp: Int64,
        endTimestamp: Int64,
        commitCount: Int,
        additions: UInt64,
        deletions: UInt64,
        authors: [String]
    ) {
        self.startTimestamp = startTimestamp
        self.endTimestamp = endTimestamp
        self.commitCount = commitCount
        self.additions = additions
        self.deletions = deletions
        self.authors = authors
    }
}

/// JSON-ready commit statistics produced by `QxCommitCalculator`.
public struct QxCommitSummary: Codable, Sendable {
    public let total: Int
    public let bucketSeconds: Int64
    public let totalAdditions: UInt64
    public let totalDeletions: UInt64
    public let uniqueAuthors: Int
    public let buckets: [QxCommitBucket]

    public init(
        total: Int,
        bucketSeconds: Int64,
        totalAdditions: UInt64,
        totalDeletions: UInt64,
        uniqueAuthors: Int,
        buckets: [QxCommitBucket]
    ) {
        self.total = total
        self.bucketSeconds = bucketSeconds
        self.totalAdditions = totalAdditions
        self.totalDeletions = totalDeletions
        self.uniqueAuthors = uniqueAuthors
        self.buckets = buckets
    }
}

/// Calculates commit totals and fixed-size time buckets.
public final class QxCommitCalculator: @unchecked Sendable {
    public let bucketSeconds: Int64
    public let summary: QxCommitSummary

    private static func floorBucket(for timestamp: Int64, bucketSeconds: Int64) -> Int64 {
        let quotient = timestamp / bucketSeconds
        return timestamp >= 0 || timestamp % bucketSeconds == 0
            ? quotient
            : quotient - 1
    }

    public init(events: [QxRawCommit], bucketSeconds: Int64) {
        let safeBucketSeconds = max(1, bucketSeconds)
        let sortedEvents = events.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp < rhs.timestamp
            }
            if lhs.authorID != rhs.authorID {
                return lhs.authorID < rhs.authorID
            }
            return lhs.filePath < rhs.filePath
        }

        self.bucketSeconds = safeBucketSeconds

        guard let firstTimestamp = sortedEvents.first?.timestamp else {
            summary = QxCommitSummary(
                total: 0,
                bucketSeconds: safeBucketSeconds,
                totalAdditions: 0,
                totalDeletions: 0,
                uniqueAuthors: 0,
                buckets: []
            )
            return
        }

        let lastTimestamp = sortedEvents.last?.timestamp ?? firstTimestamp
        let firstBucket = Self.floorBucket(
            for: firstTimestamp,
            bucketSeconds: safeBucketSeconds
        )
        let lastBucket = Self.floorBucket(
            for: lastTimestamp,
            bucketSeconds: safeBucketSeconds
        )
        let bucketCount = lastBucket >= firstBucket
            ? Int(lastBucket - firstBucket) + 1
            : 0

        var authorsByBucket = Array(repeating: Set<String>(), count: bucketCount)
        var commitCounts = Array(repeating: 0, count: bucketCount)
        var additionsByBucket = Array(repeating: UInt64(0), count: bucketCount)
        var deletionsByBucket = Array(repeating: UInt64(0), count: bucketCount)
        var allAuthors = Set<String>()
        var totalAdditions: UInt64 = 0
        var totalDeletions: UInt64 = 0

        for event in sortedEvents {
            allAuthors.insert(event.authorID)
            let eventBucket = Self.floorBucket(
                for: event.timestamp,
                bucketSeconds: safeBucketSeconds
            )
            let bucketIndex = Int(eventBucket - firstBucket)
            if bucketIndex >= 0 && bucketIndex < bucketCount {
                commitCounts[bucketIndex] += 1
                authorsByBucket[bucketIndex].insert(event.authorID)
                additionsByBucket[bucketIndex] += UInt64(event.additions)
                deletionsByBucket[bucketIndex] += UInt64(event.deletions)
            }
            totalAdditions += UInt64(event.additions)
            totalDeletions += UInt64(event.deletions)
        }

        let buckets = (0..<bucketCount).map { index in
            let startTimestamp = (firstBucket + Int64(index)) * safeBucketSeconds
            return QxCommitBucket(
                startTimestamp: startTimestamp,
                endTimestamp: startTimestamp + safeBucketSeconds,
                commitCount: commitCounts[index],
                additions: additionsByBucket[index],
                deletions: deletionsByBucket[index],
                authors: authorsByBucket[index].sorted()
            )
        }

        summary = QxCommitSummary(
            total: sortedEvents.count,
            bucketSeconds: safeBucketSeconds,
            totalAdditions: totalAdditions,
            totalDeletions: totalDeletions,
            uniqueAuthors: allAuthors.count,
            buckets: buckets
        )
    }

    /// Returns the number of raw commit events represented by this calculator.
    public var total: Int {
        summary.total
    }

    /// Encodes the complete summary as compact JSON.
    public func exportJSON() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(summary) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Convenience factory matching the former C-style calculation entry point.
public func qx_commits_calculate(
    events: [QxRawCommit],
    bucketSeconds: Int64
) -> QxCommitCalculator {
    QxCommitCalculator(events: events, bucketSeconds: bucketSeconds)
}

public func qx_commits_total(_ calculator: QxCommitCalculator) -> Int {
    calculator.total
}

public func qx_commits_export_json(_ calculator: QxCommitCalculator) -> String? {
    calculator.exportJSON()
}
