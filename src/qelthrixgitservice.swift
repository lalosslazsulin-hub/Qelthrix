import Foundation

public enum QelthrixFileChangeType: Int32, Sendable {
    case add = 0
    case modify = 1
    case delete = 2
}

public struct QelthrixFileChange: Sendable {
    public let path: String
    public let type: QelthrixFileChangeType
}

public struct QelthrixCommitRecord: Identifiable, Sendable {
    public let id: String
    public let author: String
    public let timestamp: TimeInterval
    public let message: String
    public let changes: [QelthrixFileChange]
}

public struct QelthrixHistorySummary: Sendable {
    public let exactCommitCount: Int
    public let commits: [QelthrixCommitRecord]
    public let repositoryDirectory: URL
}

public enum QelthrixGitError: Error, LocalizedError {
    case unsupportedPlatform
    case gitCommandFailed(code: Int32, stderr: String)
    case invalidCommitCount(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            return "Subprocess git execution requires macOS."
        case .gitCommandFailed(let code, let stderr):
            return "Git exited with status \(code): \(stderr)"
        case .invalidCommitCount(let raw):
            return "Unable to parse exact commit count from: \(raw)"
        }
    }
}

public actor QelthrixGitHistoryService {
    private let gitExecutable = URL(fileURLWithPath: "/usr/bin/git")

    public init() {}

    public func downloadAndParseHistory(
        remoteURL: URL,
        destinationDirectory: URL,
        branch: String = "HEAD"
    ) async throws -> QelthrixHistorySummary {
        try await syncLocalRepository(remoteURL: remoteURL, localDirectory: destinationDirectory)
        let exactCount = try await calculateExactCommitCount(in: destinationDirectory, branch: branch)
        let commits = try await extractChronologicalCommits(in: destinationDirectory, branch: branch)
        return QelthrixHistorySummary(
            exactCommitCount: exactCount,
            commits: commits,
            repositoryDirectory: destinationDirectory
        )
    }

    private func syncLocalRepository(remoteURL: URL, localDirectory: URL) async throws {
        let gitFolder = localDirectory.appendingPathComponent(".git")
        if FileManager.default.fileExists(atPath: gitFolder.path) {
            _ = try await runGit(
                arguments: ["fetch", "--all", "--tags", "--prune"],
                workingDirectory: localDirectory
            )
        } else {
            try FileManager.default.createDirectory(
                at: localDirectory,
                withIntermediateDirectories: true
            )
            _ = try await runGit(
                arguments: ["clone", "--no-checkout", remoteURL.absoluteString, "."],
                workingDirectory: localDirectory
            )
        }
    }

    private func calculateExactCommitCount(in directory: URL, branch: String) async throws -> Int {
        let output = try await runGit(
            arguments: ["rev-list", "--count", branch],
            workingDirectory: directory
        )
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let count = Int(trimmed) else {
            throw QelthrixGitError.invalidCommitCount(trimmed)
        }
        return count
    }

    private func extractChronologicalCommits(
        in directory: URL,
        branch: String
    ) async throws -> [QelthrixCommitRecord] {
        let format = "COMMIT|%H|%an|%at|%s"
        let rawLog = try await runGit(
            arguments: [
                "log", branch,
                "--reverse",
                "--no-renames",
                "--name-status",
                "--pretty=format:\(format)"
            ],
            workingDirectory: directory
        )

        var records: [QelthrixCommitRecord] = []
        var currentHash: String?
        var currentAuthor = ""
        var currentTimestamp: TimeInterval = 0
        var currentMessage = ""
        var currentChanges: [QelthrixFileChange] = []

        func flushCurrentCommit() {
            guard let hash = currentHash else { return }
            records.append(QelthrixCommitRecord(
                id: hash,
                author: currentAuthor,
                timestamp: currentTimestamp,
                message: currentMessage,
                changes: currentChanges
            ))
        }

        for line in rawLog.split(whereSeparator: \.isNewline) {
            let text = String(line)
            if text.hasPrefix("COMMIT|") {
                flushCurrentCommit()
                let parts = text.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false)
                currentHash = parts.count > 1 ? String(parts[1]) : UUID().uuidString
                currentAuthor = parts.count > 2 ? String(parts[2]) : "Unknown"
                currentTimestamp = parts.count > 3 ? (TimeInterval(parts[3]) ?? 0) : 0
                currentMessage = parts.count > 4 ? String(parts[4]) : ""
                currentChanges = []
            } else if let tabIndex = text.firstIndex(of: "\t") {
                let status = text[..<tabIndex].trimmingCharacters(in: .whitespaces)
                let path = String(text[text.index(after: tabIndex)...])
                let changeType: QelthrixFileChangeType
                switch status.first {
                case "A": changeType = .add
                case "D": changeType = .delete
                default:  changeType = .modify
                }
                currentChanges.append(QelthrixFileChange(path: path, type: changeType))
            }
        }
        flushCurrentCommit()
        return records
    }

    private func runGit(arguments: [String], workingDirectory: URL) async throws -> String {
        #if os(macOS)
        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.executableURL = gitExecutable
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe
            process.terminationHandler = { proc in
                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(decoding: outData, as: UTF8.self)
                let stderr = String(decoding: errData, as: UTF8.self)
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: stdout)
                } else {
                    continuation.resume(throwing: QelthrixGitError.gitCommandFailed(
                        code: proc.terminationStatus,
                        stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    ))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
        #else
        throw QelthrixGitError.unsupportedPlatform
        #endif
    }
}
