import Foundation

/// Errors thrown when counter invariants or arithmetic bounds are violated.
public enum QelthrixCounterError: Error, LocalizedError, Sendable {
    case negativeIncrement(Int)
    case integerOverflow
    case integerUnderflow
    case emptyIdentifier

    public var errorDescription: String? {
        switch self {
        case .negativeIncrement(let value):
            return "Counter increment cannot be negative: \(value)."
        case .integerOverflow:
            return "Counter operation exceeded Int.max."
        case .integerUnderflow:
            return "Counter operation dropped below zero."
        case .emptyIdentifier:
            return "Scope or category identifier cannot be empty."
        }
    }
}

/// Immutable snapshot of Qelthrix visualization metrics at a point in time.
public struct QelthrixCounterSnapshot: Codable, Equatable, Sendable {
    public let scopeID: String
    public let totalCommits: Int
    public let activeFiles: Int
    public let activeContributors: Int
    public let commitsByProject: [String: Int]
    public let filesByExtension: [String: Int]
    public let capturedAt: Date

    public init(
        scopeID: String,
        totalCommits: Int,
        activeFiles: Int,
        activeContributors: Int,
        commitsByProject: [String: Int],
        filesByExtension: [String: Int],
        capturedAt: Date = Date()
    ) {
        self.scopeID = scopeID
        self.totalCommits = totalCommits
        self.activeFiles = activeFiles
        self.activeContributors = activeContributors
        self.commitsByProject = commitsByProject
        self.filesByExtension = filesByExtension
        self.capturedAt = capturedAt
    }
}

/// Thread-safe, overflow-checked counter for Qelthrix repositories and GitLab groups.
public actor QelthrixCounter {
    public let scopeID: String

    private var totalCommits: Int = 0
    private var commitsByProject: [String: Int] = [:]
    private var activeFilePaths: Set<String> = []
    private var activeContributors: Set<String> = []
    private var extensionCounts: [String: Int] = [:]

    public init(scopeID: String) throws {
        let trimmed = scopeID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw QelthrixCounterError.emptyIdentifier
        }
        self.scopeID = trimmed
    }

    // MARK: - Commit Counting

    /// Safely increments total commits and optional project-level commit counts.
    @discardableResult
    public func incrementCommits(by amount: Int = 1, projectID: String? = nil) throws -> Int {
        guard amount >= 0 else {
            throw QelthrixCounterError.negativeIncrement(amount)
        }

        let (nextTotal, overflow) = totalCommits.addingReportingOverflow(amount)
        guard !overflow else {
            throw QelthrixCounterError.integerOverflow
        }

        if let projectID {
            let cleanProject = projectID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanProject.isEmpty else {
                throw QelthrixCounterError.emptyIdentifier
            }
            let currentProjectCount = commitsByProject[cleanProject, default: 0]
            let (nextProjectCount, projectOverflow) = currentProjectCount.addingReportingOverflow(amount)
            guard !projectOverflow else {
                throw QelthrixCounterError.integerOverflow
            }
            commitsByProject[cleanProject] = nextProjectCount
        }

        totalCommits = nextTotal
        return totalCommits
    }

    // MARK: - File & Contributor Tracking

    /// Registers a file path in the active visualization tree and updates extension counts.
    public func registerFile(scopedPath: String) throws {
        let cleanPath = scopedPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPath.isEmpty else {
            throw QelthrixCounterError.emptyIdentifier
        }

        guard activeFilePaths.insert(cleanPath).inserted else {
            return
        }

        let ext = Self.normalizedExtension(for: cleanPath)
        let currentExtCount = extensionCounts[ext, default: 0]
        let (nextExtCount, overflow) = currentExtCount.addingReportingOverflow(1)
        guard !overflow else {
            activeFilePaths.remove(cleanPath)
            throw QelthrixCounterError.integerOverflow
        }
        extensionCounts[ext] = nextExtCount
    }

    /// Removes a deleted file path from active tracking and decrements its extension count safely.
    public func removeFile(scopedPath: String) throws {
        let cleanPath = scopedPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard activeFilePaths.remove(cleanPath) != nil else {
            return
        }

        let ext = Self.normalizedExtension(for: cleanPath)
        let currentExtCount = extensionCounts[ext, default: 0]
        guard currentExtCount > 0 else {
            throw QelthrixCounterError.integerUnderflow
        }

        if currentExtCount == 1 {
            extensionCounts.removeValue(forKey: ext)
        } else {
            extensionCounts[ext] = currentExtCount - 1
        }
    }

    /// Registers a unique contributor identifier.
    public func registerContributor(_ contributorID: String) throws {
        let cleanID = contributorID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else {
            throw QelthrixCounterError.emptyIdentifier
        }
        activeContributors.insert(cleanID)
    }

    // MARK: - Query & Reset

    /// Produces an immutable, thread-safe snapshot for the statistics panel or Metal HUD.
    public func snapshot() -> QelthrixCounterSnapshot {
        QelthrixCounterSnapshot(
            scopeID: scopeID,
            totalCommits: totalCommits,
            activeFiles: activeFilePaths.count,
            activeContributors: activeContributors.count,
            commitsByProject: commitsByProject,
            filesByExtension: extensionCounts
        )
    }

    /// Resets all tracked metrics back to zero.
    public func reset() {
        totalCommits = 0
        commitsByProject.removeAll(keepingCapacity: true)
        activeFilePaths.removeAll(keepingCapacity: true)
        activeContributors.removeAll(keepingCapacity: true)
        extensionCounts.removeAll(keepingCapacity: true)
    }

    // MARK: - Helpers

    private static func normalizedExtension(for path: String) -> String {
        let filename = (path as NSString).lastPathComponent
        let ext = (filename as NSString).pathExtension.lowercased()
        return ext.isEmpty ? "(no extension)" : ".\(ext)"
    }
}
