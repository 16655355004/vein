import Foundation

enum GitError: LocalizedError {
    case notARepository(String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notARepository(let path):
            return "不是有效的 Git 仓库：\(path)"
        case .commandFailed(_, _, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Git 操作执行失败" : trimmed
        case .cancelled:
            return "操作已取消"
        }
    }
}

struct GitCommandResult: Sendable {
    let stdout: Data
    let stderr: Data
    let exitCode: Int32

    var stdoutString: String {
        String(decoding: stdout, as: UTF8.self)
    }

    var stderrString: String {
        String(decoding: stderr, as: UTF8.self)
    }
}

/// High-performance non-blocking async Git runner.
/// Reads stdout and stderr concurrently on GCD queues to prevent pipe buffer deadlocks
/// on large diffs or deep commit logs, and avoids shell overhead by launching git directly.
final class GitRunner: @unchecked Sendable {
    static let shared = GitRunner()

    let gitExecutableURL: URL
    private let baseEnvironment: [String: String]

    private init() {
        let candidates = [
            "/usr/bin/git",
            "/opt/homebrew/bin/git",
            "/usr/local/bin/git"
        ]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            self.gitExecutableURL = URL(fileURLWithPath: found)
        } else {
            self.gitExecutableURL = URL(fileURLWithPath: "/usr/bin/git")
        }

        var env = ProcessInfo.processInfo.environment
        // Ensure standard paths are available for credential helpers, ssh, hooks, LFS
        let extraPaths = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let currentPath = env["PATH"], !currentPath.isEmpty {
            env["PATH"] = "\(currentPath):\(extraPaths)"
        } else {
            env["PATH"] = extraPaths
        }
        // Prevent git from hanging on interactive terminal prompts or pagers
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_PAGER"] = "cat"
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        self.baseEnvironment = env
    }

    func run(
        _ arguments: [String],
        in directory: URL,
        stdinData: Data? = nil,
        allowFailure: Bool = false
    ) async throws -> GitCommandResult {
        try Task.checkCancellation()

        let executable = self.gitExecutableURL
        let environment = self.baseEnvironment

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    process.executableURL = executable
                    process.arguments = arguments
                    process.currentDirectoryURL = directory
                    process.environment = environment

                    let stdoutPipe = Pipe()
                    let stderrPipe = Pipe()
                    process.standardOutput = stdoutPipe
                    process.standardError = stderrPipe

                    let stdinPipe: Pipe? = stdinData != nil ? Pipe() : nil
                    if let stdinPipe {
                        process.standardInput = stdinPipe
                    }

                    let stdoutHandle = stdoutPipe.fileHandleForReading
                    let stderrHandle = stderrPipe.fileHandleForReading

                    var stdoutBuffer = Data()
                    var stderrBuffer = Data()
                    let readGroup = DispatchGroup()

                    do {
                        try process.run()
                    } catch {
                        continuation.resume(throwing: error)
                        return
                    }

                    // Drain stdout & stderr concurrently so large outputs never deadlock the kernel pipe buffer
                    readGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        stdoutBuffer = stdoutHandle.readDataToEndOfFile()
                        readGroup.leave()
                    }

                    readGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        stderrBuffer = stderrHandle.readDataToEndOfFile()
                        readGroup.leave()
                    }

                    if let stdinData, let stdinPipe {
                        DispatchQueue.global(qos: .userInitiated).async {
                            let writeHandle = stdinPipe.fileHandleForWriting
                            if !stdinData.isEmpty {
                                writeHandle.write(stdinData)
                            }
                            try? writeHandle.close()
                        }
                    }

                    process.waitUntilExit()
                    readGroup.wait()

                    try? stdoutHandle.close()
                    try? stderrHandle.close()

                    let result = GitCommandResult(
                        stdout: stdoutBuffer,
                        stderr: stderrBuffer,
                        exitCode: process.terminationStatus
                    )

                    if !allowFailure && result.exitCode != 0 {
                        continuation.resume(throwing: GitError.commandFailed(
                            command: "git " + arguments.joined(separator: " "),
                            exitCode: result.exitCode,
                            stderr: result.stderrString
                        ))
                    } else {
                        continuation.resume(returning: result)
                    }
                }
            }
        } onCancel: {
            // Task cancellation propagates naturally when awaited callers discard stale work
        }
    }

    // MARK: - Sub-millisecond Direct Filesystem Fast-Paths

    /// Resolves the actual `.git` directory (handling worktrees and submodules where `.git` is a file)
    /// without spawning a subprocess.
    static func resolveGitDir(for repoURL: URL) -> URL? {
        let dotGit = repoURL.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDir) else {
            return nil
        }
        if isDir.boolValue {
            return dotGit
        }
        // Worktree or submodule: `.git` is a text file containing `gitdir: <path>`
        guard let content = try? String(contentsOf: dotGit, encoding: .utf8) else {
            return nil
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("gitdir:") else { return nil }
        let rawPath = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        if rawPath.hasPrefix("/") {
            return URL(fileURLWithPath: rawPath).standardizedFileURL
        } else {
            return repoURL.appendingPathComponent(rawPath).standardizedFileURL
        }
    }

    /// Resolves the shared common `.git` directory.
    /// For the main worktree this equals `gitDir`; for linked worktrees it follows `<gitDir>/commondir`.
    static func resolveCommonGitDir(for repoURL: URL) -> URL? {
        guard let gitDir = resolveGitDir(for: repoURL) else { return nil }
        let commonDirFile = gitDir.appendingPathComponent("commondir")
        guard let raw = try? String(contentsOf: commonDirFile, encoding: .utf8) else {
            return gitDir.standardizedFileURL
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return gitDir.standardizedFileURL }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed).standardizedFileURL
        } else {
            return gitDir.appendingPathComponent(trimmed).standardizedFileURL
        }
    }

    /// Returns a canonicalized filesystem path with symlinks resolved (handles macOS `/var` vs `/private/var`).
    static func canonicalPath(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func canonicalPath(for path: String) -> String {
        canonicalPath(for: URL(fileURLWithPath: path))
    }

    /// Walks upward from `url` to find the enclosing Git repository root in < 0.2ms.
    static func findRepoRoot(from url: URL) -> URL? {
        var current = url.standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: current.path, isDirectory: &isDir), !isDir.boolValue {
            current = current.deletingLastPathComponent()
        }
        while current.path != "/" && !current.path.isEmpty {
            if resolveGitDir(for: current) != nil {
                return current
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    /// Reads repository operational state (merging, rebasing, cherry-picking, reverting) directly from `.git`.
    static func readOperationState(gitDir: URL) -> RepoOperationState {
        let fm = FileManager.default
        if fm.fileExists(atPath: gitDir.appendingPathComponent("rebase-merge").path) ||
           fm.fileExists(atPath: gitDir.appendingPathComponent("rebase-apply").path) {
            return .rebasing
        }
        if fm.fileExists(atPath: gitDir.appendingPathComponent("MERGE_HEAD").path) {
            return .merging
        }
        if fm.fileExists(atPath: gitDir.appendingPathComponent("CHERRY_PICK_HEAD").path) {
            return .cherryPicking
        }
        if fm.fileExists(atPath: gitDir.appendingPathComponent("REVERT_HEAD").path) {
            return .reverting
        }
        return .clean
    }
}
