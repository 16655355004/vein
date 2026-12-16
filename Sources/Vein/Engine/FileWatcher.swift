import Foundation
import CoreServices

/// Native macOS FSEvents watcher with intelligent Git-noise filtering and coalescing debounce.
/// Zero polling overhead — only wakes when meaningful working tree or `.git` ref/index changes occur.
final class FileWatcher {
    private var streamRef: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.vein.fsevents", qos: .utility)
    private var debounceWorkItem: DispatchWorkItem?
    private let onChange: @Sendable () -> Void
    private let watchedPaths: [String]
    private let gitDirPrefixes: [String]

    convenience init(path: String, onChange: @escaping @Sendable () -> Void) {
        self.init(paths: [path], gitDirs: [], onChange: onChange)
    }

    init(paths: [String], gitDirs: [String] = [], onChange: @escaping @Sendable () -> Void) {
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

            var relevant = false
            for i in 0..<min(numEvents, paths.count) {
                let p = paths[i]
                if watcher.isRelevantPath(p) {
                    relevant = true
                    break
                }
            }
            if relevant {
                watcher.scheduleTrigger()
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
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        if let stream = streamRef {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            streamRef = nil
        }
    }

    private func isRelevantPath(_ path: String) -> Bool {
        // Ignore high-churn build/dependency caches
        if path.contains("/.build/") ||
           path.contains("/DerivedData/") ||
           path.contains("/node_modules/") ||
           path.hasSuffix(".DS_Store") {
            return false
        }

        // Inside `.git` or a linked worktree's gitdir/commondir, only care about state-changing files
        if let gitRange = path.range(of: "/.git/") {
            let sub = String(path[gitRange.upperBound...])
            return isRelevantGitSubpath(sub)
        }

        for prefix in gitDirPrefixes where path.hasPrefix(prefix) {
            let sub = String(path.dropFirst(prefix.count))
            return isRelevantGitSubpath(sub)
        }

        return true
    }

    private func isRelevantGitSubpath(_ sub: String) -> Bool {
        if sub.hasSuffix(".lock") { return false }
        if sub == "HEAD" || sub == "index" || sub == "MERGE_HEAD" || sub == "REBASE_HEAD" ||
           sub == "CHERRY_PICK_HEAD" || sub == "REVERT_HEAD" ||
           sub == "FETCH_HEAD" || sub == "COMMIT_EDITMSG" || sub == "packed-refs" ||
           sub.hasPrefix("refs/") || sub.hasPrefix("worktrees/") {
            return true
        }
        return false
    }

    private func scheduleTrigger() {
        debounceWorkItem?.cancel()
        let callback = self.onChange
        let item = DispatchWorkItem {
            callback()
        }
        debounceWorkItem = item
        queue.asyncAfter(deadline: .now() + 0.14, execute: item)
    }
}
