import Foundation
import CoreServices
import Darwin

/// FSEvents 变更分级：区分仅工作区文件改动与影响提交历史/分支拓扑/Worktree 结构的 `.git` 引用改动。
enum FileWatchScope: Sendable {
    case worktreeOnly
    case refsAndHistory

    mutating func merge(_ other: FileWatchScope) {
        if other == .refsAndHistory {
            self = .refsAndHistory
        }
    }
}

/// Native macOS FSEvents watcher with intelligent Git-noise filtering, symlink-safe scope classification,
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
            let url = URL(fileURLWithPath: p)
            let standardized = url.standardizedFileURL.path
            let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
            for candidate in [standardized, canonical] where !candidate.isEmpty && !uniquePaths.contains(candidate) {
                uniquePaths.append(candidate)
            }
        }
        self.watchedPaths = uniquePaths
        self.gitDirPrefixes = Self.buildGitDirPrefixes(from: gitDirs)
        self.onChange = onChange
    }

    static func buildGitDirPrefixes(from gitDirs: [String]) -> [String] {
        var prefixes: [String] = []
        for dir in gitDirs where !dir.isEmpty {
            let url = URL(fileURLWithPath: dir)
            let variants = [
                url.standardizedFileURL.path,
                url.resolvingSymlinksInPath().standardizedFileURL.path
            ]
            for variant in variants where !variant.isEmpty {
                let withSlash = variant.hasSuffix("/") ? variant : variant + "/"
                if !prefixes.contains(withSlash) {
                    prefixes.append(withSlash)
                }
            }
        }
        // 优先匹配更具体的子目录（例如 `.git/worktrees/<name>/` 优先于 `.git/`）
        return prefixes.sorted { $0.count > $1.count }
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
        Self.classifyEventPath(path, gitDirPrefixes: gitDirPrefixes)
    }

    /// 对 FSEvents 上报路径进行分级：
    /// 先识别 `.git` / `gitDirPrefixes` 与 `.worktrees` 目录拓扑变更（避免被构建产物过滤规则误伤），再过滤常规构建噪音目录。
    static func classifyEventPath(_ path: String, gitDirPrefixes: [String] = []) -> FileWatchScope? {
        if path.hasSuffix("/.DS_Store") || path == ".DS_Store" { return nil }

        // 1. 优先匹配显式传入的 gitDir / commonGitDir（兼容附加 Worktree 与符号链接真实路径）
        for prefix in gitDirPrefixes {
            if path.hasPrefix(prefix) {
                let sub = String(path.dropFirst(prefix.count))
                return classifyGitSubpath(sub)
            }
            let exactGitDir = String(prefix.dropLast())
            if path == exactGitDir {
                return .refsAndHistory
            }
        }

        // 2. 匹配标准 `/.git/` 内部或 `/.git` 指针文件本身被删除/替换
        if let gitRange = path.range(of: "/.git/") {
            let sub = String(path[gitRange.upperBound...])
            return classifyGitSubpath(sub)
        }
        if path.hasSuffix("/.git") {
            return .refsAndHistory
        }

        // 3. `.worktrees` 容器目录本身的增删影响 Worktree 拓扑与分支状态
        if path.contains("/.worktrees/") || path.hasSuffix("/.worktrees") {
            return .refsAndHistory
        }

        // 4. 过滤构建产物与依赖缓存目录
        for ignored in Self.ignoredPathSegments where path.contains(ignored) {
            return nil
        }

        return .worktreeOnly
    }

    static func classifyGitSubpath(_ rawSub: String) -> FileWatchScope? {
        let sub = rawSub.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if sub.isEmpty { return .refsAndHistory }
        if sub.hasSuffix(".lock") { return nil }
        if sub == "index" {
            return .worktreeOnly
        }
        if sub == "HEAD" || sub == "ORIG_HEAD" || sub == "MERGE_HEAD" || sub == "REBASE_HEAD" ||
           sub == "CHERRY_PICK_HEAD" || sub == "REVERT_HEAD" ||
           sub == "FETCH_HEAD" || sub == "COMMIT_EDITMSG" || sub == "packed-refs" || sub == "config" ||
           sub == "refs" || sub.hasPrefix("refs/") ||
           sub == "worktrees" || sub.hasPrefix("worktrees/") ||
           sub == "logs" || sub.hasPrefix("logs/") {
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

/// 极轻量级目录存活监听器（基于内核 vnode `O_EVTONLY` + `DispatchSourceFileSystemObject`）：
/// 仅监听当前仓库根目录及所有外部同级/子目录 Worktree 根节点自身的删除、移动（如移入废纸篓）或卸载事件；
/// 目录内部任意文件读写均为 0 事件、0 开销，确保外部 `rm -rf` 或访达删除 Worktree 目录时毫秒级感知。
final class DirectoryLifelineWatcher {
    private let queue = DispatchQueue(label: "com.vein.dir-lifeline", qos: .utility)
    private var sources: [String: DispatchSourceFileSystemObject] = [:]
    private var debounceWorkItem: DispatchWorkItem?
    private let onDirectoryRemovedOrMoved: @Sendable () -> Void

    init(onDirectoryRemovedOrMoved: @escaping @Sendable () -> Void) {
        self.onDirectoryRemovedOrMoved = onDirectoryRemovedOrMoved
    }

    deinit {
        stop()
    }

    func updateWatchedDirectories(_ rawPaths: [String]) {
        let normalizedSet = Set(rawPaths.compactMap { raw -> String? in
            guard !raw.isEmpty else { return nil }
            return URL(fileURLWithPath: raw).resolvingSymlinksInPath().standardizedFileURL.path
        })

        queue.async { [weak self] in
            guard let self else { return }
            // 移除不再需要监听的目录句柄
            for existingPath in Array(self.sources.keys) where !normalizedSet.contains(existingPath) {
                if let src = self.sources.removeValue(forKey: existingPath) {
                    src.cancel()
                }
            }

            // 为新增目录挂载只读事件句柄
            for path in normalizedSet where self.sources[path] == nil {
                let fd = Darwin.open(path, O_EVTONLY)
                guard fd >= 0 else { continue }

                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: fd,
                    eventMask: [.delete, .rename, .revoke],
                    queue: self.queue
                )
                source.setEventHandler { [weak self] in
                    guard let self else { return }
                    // 立即释放句柄，避免移入废纸篓后占用导致系统无法清倒废纸篓
                    if let removed = self.sources.removeValue(forKey: path) {
                        removed.cancel()
                    }
                    self.scheduleCallback()
                }
                source.setCancelHandler {
                    Darwin.close(fd)
                }
                self.sources[path] = source
                source.resume()
            }
        }
    }

    func stop() {
        queue.sync {
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            let allSources = Array(sources.values)
            sources.removeAll()
            for src in allSources {
                src.cancel()
            }
        }
    }

    private func scheduleCallback() {
        debounceWorkItem?.cancel()
        let callback = self.onDirectoryRemovedOrMoved
        let item = DispatchWorkItem { [weak self] in
            self?.debounceWorkItem = nil
            callback()
        }
        debounceWorkItem = item
        queue.asyncAfter(deadline: .now() + 0.09, execute: item)
    }
}
