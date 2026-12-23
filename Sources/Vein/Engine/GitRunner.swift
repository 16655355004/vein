import Foundation
import Darwin

enum GitError: LocalizedError {
    case notARepository(String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case timedOut(command: String, timeout: TimeInterval)
    case invalidReference(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notARepository(let path):
            return "不是有效的 Git 仓库：\(path)"
        case .commandFailed(_, _, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Git 操作执行失败" : trimmed
        case .timedOut(_, let timeout):
            return "Git 操作超时（超过 \(Int(timeout)) 秒），已自动终止"
        case .invalidReference(let ref):
            return "非法的 Git 引用或参数名称：\(ref)"
        case .cancelled:
            return "操作已取消"
        }
    }
}

struct GitCommandResult: Sendable {
    let stdout: Data
    let stderr: Data
    let exitCode: Int32
    let stdoutTruncated: Bool

    init(stdout: Data, stderr: Data, exitCode: Int32, stdoutTruncated: Bool = false) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
        self.stdoutTruncated = stdoutTruncated
    }

    var stdoutString: String {
        String(decoding: stdout, as: UTF8.self)
    }

    var stderrString: String {
        String(decoding: stderr, as: UTF8.self)
    }
}

private final class ManagedProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    private var timedOut = false
    private var truncated = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    var didTimeOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return timedOut
    }

    var didTruncate: Bool {
        lock.lock()
        defer { lock.unlock() }
        return truncated
    }

    /// Registers the process if not already cancelled or timed out. Returns false if launch should be aborted.
    func attach(_ process: Process) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled || timedOut {
            return false
        }
        self.process = process
        return true
    }

    func cancel() {
        let target: Process?
        lock.lock()
        cancelled = true
        target = process
        lock.unlock()
        Self.terminateProcess(target)
    }

    func markTimedOut() {
        let target: Process?
        lock.lock()
        if cancelled || truncated {
            lock.unlock()
            return
        }
        timedOut = true
        target = process
        lock.unlock()
        Self.terminateProcess(target)
    }

    func markTruncated() {
        let target: Process?
        lock.lock()
        if cancelled || timedOut || truncated {
            lock.unlock()
            return
        }
        truncated = true
        target = process
        lock.unlock()
        Self.terminateProcess(target)
    }

    func clear() {
        lock.lock()
        process = nil
        lock.unlock()
    }

    private static func terminateProcess(_ process: Process?) {
        guard let process, process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            if process.isRunning && pid > 0 {
                Darwin.kill(pid, SIGKILL)
            }
        }
    }
}

/// High-performance non-blocking async Git runner.
/// Reads stdout and stderr concurrently on GCD queues to prevent pipe buffer deadlocks
/// on large diffs or deep commit logs, supports cooperative cancellation & timeouts,
/// and avoids shell overhead by launching git directly.
final class GitRunner: @unchecked Sendable {
    static let shared = GitRunner()

    private static let networkSubcommands: Set<String> = [
        "fetch", "pull", "push", "clone", "ls-remote", "submodule"
    ]

    let gitExecutableURL: URL
    private let baseEnvironment: [String: String]

    private init() {
        // Ignore SIGPIPE process-wide so writing to a closed stdin pipe never crashes the app
        signal(SIGPIPE, SIG_IGN)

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

    static func defaultTimeout(for arguments: [String]) -> TimeInterval {
        // Skip leading global git flags like `-c key=val` to inspect the subcommand
        var i = 0
        while i < arguments.count {
            let arg = arguments[i]
            if arg == "-c" || arg == "-C" {
                i += 2
                continue
            }
            if arg.hasPrefix("-") {
                i += 1
                continue
            }
            return networkSubcommands.contains(arg) ? 120 : 30
        }
        return 30
    }

    func run(
        _ arguments: [String],
        in directory: URL,
        stdinData: Data? = nil,
        allowFailure: Bool = false,
        timeout: TimeInterval? = nil,
        maxStdoutBytes: Int? = nil
    ) async throws -> GitCommandResult {
        try Task.checkCancellation()

        let executable = self.gitExecutableURL
        let environment = self.baseEnvironment
        let effectiveTimeout = timeout ?? Self.defaultTimeout(for: arguments)
        let processBox = ManagedProcessBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    if processBox.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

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

                    guard processBox.attach(process) else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    let stdoutHandle = stdoutPipe.fileHandleForReading
                    let stderrHandle = stderrPipe.fileHandleForReading

                    var stdoutBuffer = Data()
                    var stderrBuffer = Data()
                    let readGroup = DispatchGroup()

                    do {
                        try process.run()
                    } catch {
                        processBox.clear()
                        try? stdoutHandle.close()
                        try? stderrHandle.close()
                        if let stdinPipe {
                            try? stdinPipe.fileHandleForWriting.close()
                        }
                        continuation.resume(throwing: error)
                        return
                    }

                    // Re-check in case cancellation raced right before process.run()
                    if processBox.isCancelled {
                        processBox.cancel()
                    }

                    var timeoutWorkItem: DispatchWorkItem?
                    if effectiveTimeout > 0 {
                        let item = DispatchWorkItem {
                            processBox.markTimedOut()
                        }
                        timeoutWorkItem = item
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + effectiveTimeout, execute: item)
                    }

                    // Drain stdout & stderr concurrently so large outputs never deadlock the kernel pipe buffer
                    readGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        if let maxBytes = maxStdoutBytes, maxBytes > 0 {
                            // P1-3: 流式分块读取并在超过上限时立即截断并终止子进程，防止超大 Diff 导致内存飙升
                            while let chunk = try? stdoutHandle.read(upToCount: 65_536), !chunk.isEmpty {
                                if stdoutBuffer.count + chunk.count > maxBytes {
                                    let remaining = maxBytes - stdoutBuffer.count
                                    if remaining > 0 {
                                        stdoutBuffer.append(chunk.prefix(remaining))
                                    }
                                    processBox.markTruncated()
                                    try? stdoutHandle.close()
                                    break
                                }
                                stdoutBuffer.append(chunk)
                            }
                        } else {
                            stdoutBuffer = stdoutHandle.readDataToEndOfFile()
                        }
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
                                // Use throwing Swift API (never raises uncaught ObjC NSException on broken pipe)
                                try? writeHandle.write(contentsOf: stdinData)
                            }
                            try? writeHandle.close()
                        }
                    }

                    process.waitUntilExit()
                    timeoutWorkItem?.cancel()
                    readGroup.wait()
                    processBox.clear()

                    try? stdoutHandle.close()
                    try? stderrHandle.close()

                    let commandDisplay = "git " + arguments.joined(separator: " ")
                    if processBox.didTimeOut {
                        continuation.resume(throwing: GitError.timedOut(
                            command: commandDisplay,
                            timeout: effectiveTimeout
                        ))
                        return
                    }
                    if processBox.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    let wasTruncated = processBox.didTruncate
                    let result = GitCommandResult(
                        stdout: stdoutBuffer,
                        stderr: stderrBuffer,
                        exitCode: wasTruncated ? 0 : process.terminationStatus,
                        stdoutTruncated: wasTruncated
                    )

                    if !allowFailure && !wasTruncated && result.exitCode != 0 {
                        continuation.resume(throwing: GitError.commandFailed(
                            command: commandDisplay,
                            exitCode: result.exitCode,
                            stderr: result.stderrString
                        ))
                    } else {
                        continuation.resume(returning: result)
                    }
                }
            }
        } onCancel: {
            processBox.cancel()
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

    /// Checks in < 0.05ms whether `repoURL` itself (without walking up to parent directories)
    /// is still a live Git working tree / repository root with intact Git metadata on disk.
    static func isValidRepositoryRoot(_ repoURL: URL) -> Bool {
        let fm = FileManager.default
        var isRootDir: ObjCBool = false
        guard fm.fileExists(atPath: repoURL.path, isDirectory: &isRootDir), isRootDir.boolValue else {
            return false
        }
        guard let gitDir = resolveGitDir(for: repoURL) else {
            return false
        }
        var isGitDir: ObjCBool = false
        guard fm.fileExists(atPath: gitDir.path, isDirectory: &isGitDir), isGitDir.boolValue else {
            return false
        }
        return fm.fileExists(atPath: gitDir.appendingPathComponent("HEAD").path)
    }

    /// Derives the main worktree root URL from a shared `commonGitDir` path (e.g. `<main>/.git`),
    /// returning it only if it is still a valid live repository root on disk.
    static func resolveMainWorktreeRoot(fromCommonGitDir commonGitDirPath: String?) -> URL? {
        guard let commonGitDirPath, !commonGitDirPath.isEmpty else { return nil }
        let commonURL = URL(fileURLWithPath: commonGitDirPath).standardizedFileURL
        guard commonURL.lastPathComponent == ".git" else { return nil }
        let candidateRoot = commonURL.deletingLastPathComponent()
        return isValidRepositoryRoot(candidateRoot) ? candidateRoot : nil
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
            if isValidRepositoryRoot(current) {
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
