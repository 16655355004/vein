import Foundation
import CoreServices

/// FSEvents 变更分级：区分仅工作区文件改动与影响提交历史/分支拓扑的 `.git` 引用改动。
enum FileWatchScope: Sendable {
    case worktreeOnly
    case refsAndHistory

    mutating func merge(_ other: FileWatchScope) {
        if other == .refsAndHistory {
            self = .refsAndHistory
        }
    }
}

/// Native macOS FSEvents watcher with intelligent Git-noise filtering, scope classification,
/// thread-safe cancellation, and coalescing debounce.
final class FileWatcher {
    private var streamRef: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.vein.fsevents", qos: .utility)
    // 以下两个字段仅在 `queue` 上读写，保证零数据竞争 (P2-4)
    private var debounceWorkItem: DispatchWorkItem?
    private var pendingScope: FileWatchScope?
    private let onChange: @Sendable (FileWatchScope) -> Void
    private let watchedPaths: [String]
    private let gitDirPrefixes: [String]

    private static let ignoredPathSegments: [String] = [
        "/.build/",
        "/DerivedData/",
        "/node_modules/",
        "/target/",
        "/dist/",
        "/.next/",
        "/.nuxt/",
        "/.venv/",
        "/__pycache__/",
        "/.gradle/",
        "/.idea/"
    ]

    convenience init(path: String, onChange: @escaping @Sendable (FileWatchScope) -> Void) {
        self.init(paths: [path], gitDirs: [], onChange: onChange)
    }

    init(paths: [String], gitDirs: [String] = [], onChange: @escaping @Sendable (FileWatchScope) -> Void) {
        var uniquePaths: [String] = []
        for p in paths where !p.isEmpty {
            let normalized = URL(fileURLWithPath: p).standardizedFileURL.path
            if !uniquePaths.contains(normalized) {
                uniquePaths.append(normalized)
            }
        }
        self.watchedPaths = uniquePaths
        self.gitDirPrefixes = gitDirs.compactMap { dir -> String? in
            guard !dir.isEmpty else { return nil }
            let normalized = URL(fileURLWithPath: dir).standardizedFileURL.path
            return normalized.hasSuffix("/") ? normalized : normalized + "/"
        }
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    func start() {
        stop()
        guard !watchedPaths.isEmpty else { return }

        let pathsToWatch = watchedPaths as CFArray
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPaths, _, _ in
            guard let info = clientCallBackInfo else { return }
            let watcher = Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue()
            guard let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] else { return }

            var aggregatedScope: FileWatchScope? = nil
            for i in 0..<min(numEvents, paths.count) {
                if let scope = watcher.classifyPath(paths[i]) {
                    if aggregatedScope == nil {
                        aggregatedScope = scope
                    } else {
                        aggregatedScope?.merge(scope)
                    }
                    if aggregatedScope == .refsAndHistory {
                        break
                    }
                }
            }
            if let scope = aggregatedScope {
                watcher.scheduleTrigger(scope: scope)
            }
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.12,
            flags
        ) else { return }

        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.streamRef = stream
    }

    func stop() {
        if let stream = streamRef {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            streamRef = nil
        }
        queue.sync {
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            pendingScope = nil
        }
    }

    private func classifyPath(_ path: String) -> FileWatchScope? {
        if path.hasSuffix(".DS_Store") { return nil }
        for ignored in Self.ignoredPathSegments where path.contains(ignored) {
            return nil
        }

        // Inside `.git` or a linked worktree's gitdir/commondir, classify index vs refs/HEAD
        if let gitRange = path.range(of: "/.git/") {
            let sub = String(path[gitRange.upperBound...])
            return classifyGitSubpath(sub)
        }

        for prefix in gitDirPrefixes where path.hasPrefix(prefix) {
            let sub = String(path.dropFirst(prefix.count))
            return classifyGitSubpath(sub)
        }

        return .worktreeOnly
    }

    private func classifyGitSubpath(_ sub: String) -> FileWatchScope? {
        if sub.hasSuffix(".lock") { return nil }
        if sub == "index" {
            return .worktreeOnly
        }
        if sub == "HEAD" || sub == "MERGE_HEAD" || sub == "REBASE_HEAD" ||
           sub == "CHERRY_PICK_HEAD" || sub == "REVERT_HEAD" ||
           sub == "FETCH_HEAD" || sub == "COMMIT_EDITMSG" || sub == "packed-refs" ||
           sub.hasPrefix("refs/") || sub.hasPrefix("worktrees/") {
            return .refsAndHistory
        }
        return nil
    }

    /// 始终在 `queue`（FSEvents 回调队列）上执行。
    private func scheduleTrigger(scope: FileWatchScope) {
        if pendingScope == nil {
            pendingScope = scope
        } else {
            pendingScope?.merge(scope)
        }
        debounceWorkItem?.cancel()
        let callback = self.onChange
        let item = DispatchWorkItem { [weak self] in
            guard let self, let finalScope = self.pendingScope else { return }
            self.pendingScope = nil
            self.debounceWorkItem = nil
            callback(finalScope)
        }
        debounceWorkItem = item
        queue.asyncAfter(deadline: .now() + 0.14, execute: item)
    }
}
