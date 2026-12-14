import Foundation

/// Thread-safe high-performance repository service backed by GitRunner.
actor GitRepository {
    let rootURL: URL
    let gitDirURL: URL?
    private let runner = GitRunner.shared

    // Simple bounded LRU-style cache for parsed diffs so rapid file switching is instantaneous
    private var diffCache: [String: DiffFile] = [:]
    private var diffCacheOrder: [String] = []
    private let maxDiffCacheEntries = 48

    init(rootURL: URL) {
        self.rootURL = rootURL.standardizedFileURL
        self.gitDirURL = GitRunner.resolveGitDir(for: self.rootURL)
    }

    func invalidateDiffCache() {
        diffCache.removeAll(keepingCapacity: true)
        diffCacheOrder.removeAll(keepingCapacity: true)
    }

    private func cachedDiff(forKey key: String) -> DiffFile? {
        diffCache[key]
    }

    private func storeCachedDiff(_ diff: DiffFile, forKey key: String) {
        diffCache[key] = diff
        if let idx = diffCacheOrder.firstIndex(of: key) {
            diffCacheOrder.remove(at: idx)
        }
        diffCacheOrder.append(key)
        if diffCacheOrder.count > maxDiffCacheEntries {
            let oldest = diffCacheOrder.removeFirst()
            diffCache.removeValue(forKey: oldest)
        }
    }

    // MARK: - Status (Parallel porcelain=v2 -z + numstat)

    func loadStatus() async throws -> RepoStatusSummary {
        async let statusTask = runner.run(
            ["status", "--porcelain=v2", "-z", "--branch", "--untracked-files=all"],
            in: rootURL
        )
        async let unstagedStatsTask = runner.run(
            ["diff", "--numstat", "-z"],
            in: rootURL,
            allowFailure: true
        )
        async let stagedStatsTask = runner.run(
            ["diff", "--cached", "--numstat", "-z"],
            in: rootURL,
            allowFailure: true
        )

        let (statusRes, unstagedStatsRes, stagedStatsRes) = try await (statusTask, unstagedStatsTask, stagedStatsTask)

        var summary = parsePorcelainV2(statusRes.stdout)
        if let gitDir = gitDirURL {
            summary.repoState = GitRunner.readOperationState(gitDir: gitDir)
        }

        let unstagedStats = parseNumstatZ(unstagedStatsRes.stdout)
        let stagedStats = parseNumstatZ(stagedStatsRes.stdout)

        for i in summary.unstaged.indices {
            if let stat = unstagedStats[summary.unstaged[i].path] {
                summary.unstaged[i].additions = stat.0
                summary.unstaged[i].deletions = stat.1
            }
        }
        for i in summary.staged.indices {
            if let stat = stagedStats[summary.staged[i].path] {
                summary.staged[i].additions = stat.0
                summary.staged[i].deletions = stat.1
            }
        }

        return summary
    }

    private func parsePorcelainV2(_ data: Data) -> RepoStatusSummary {
        var summary = RepoStatusSummary()
        let entries = splitByNullByte(data)
        var i = 0

        while i < entries.count {
            let entry = entries[i]
            i += 1
            if entry.isEmpty { continue }

            if entry.hasPrefix("# ") {
                if entry.hasPrefix("# branch.oid ") {
                    let oid = String(entry.dropFirst("# branch.oid ".count))
                    if oid == "(initial)" {
                        summary.isUnborn = true
                        summary.headOID = ""
                    } else {
                        summary.headOID = oid
                    }
                } else if entry.hasPrefix("# branch.head ") {
                    let head = String(entry.dropFirst("# branch.head ".count))
                    if head == "(detached)" {
                        summary.isDetachedHead = true
                        summary.branchName = summary.headOID.isEmpty ? "HEAD" : String(summary.headOID.prefix(7))
                    } else {
                        summary.branchName = head
                    }
                } else if entry.hasPrefix("# branch.upstream ") {
                    summary.upstream = String(entry.dropFirst("# branch.upstream ".count))
                } else if entry.hasPrefix("# branch.ab ") {
                    let parts = entry.dropFirst("# branch.ab ".count).split(separator: " ")
                    if parts.count == 2 {
                        summary.ahead = Int(parts[0].dropFirst()) ?? 0
                        summary.behind = Int(parts[1].dropFirst()) ?? 0
                    }
                }
            } else if entry.hasPrefix("1 ") {
                // Ordinary changed entry: 1 <XY> <sub> <mH> <mI> <mW> <hH> <hI> <path>
                if let (xy, path) = parseOrdinaryEntry(entry) {
                    appendChanges(xy: xy, path: path, oldPath: nil, into: &summary)
                }
            } else if entry.hasPrefix("2 ") {
                // Renamed or copied entry: 2 <XY> <sub> <mH> <mI> <mW> <hH> <hI> <X><score> <path>\0<origPath>\0
                let origPath = i < entries.count ? entries[i] : nil
                i += 1
                if let (xy, path) = parseRenamedEntry(entry) {
                    appendChanges(xy: xy, path: path, oldPath: origPath, into: &summary)
                }
            } else if entry.hasPrefix("u ") {
                // Unmerged entry: u <XY> <sub> <m1> <m2> <m3> <mW> <h1> <h2> <h3> <path>
                if let path = parseUnmergedPath(entry) {
                    summary.unstaged.append(FileChange(path: path, oldPath: nil, kind: .unmerged, isStaged: false))
                }
            } else if entry.hasPrefix("? ") {
                let path = String(entry.dropFirst(2))
                summary.unstaged.append(FileChange(path: path, oldPath: nil, kind: .untracked, isStaged: false))
            }
        }

        summary.staged.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        summary.unstaged.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return summary
    }

    private func parseOrdinaryEntry(_ line: String) -> (String, String)? {
        // 8 space-separated fields before path
        var spaces = 0
        var idx = line.startIndex
        var xyStart = line.startIndex
        var xyEnd = line.startIndex
        while idx < line.endIndex {
            if line[idx] == " " {
                spaces += 1
                if spaces == 1 {
                    xyStart = line.index(after: idx)
                } else if spaces == 2 {
                    xyEnd = idx
                } else if spaces == 8 {
                    let pathStart = line.index(after: idx)
                    return (String(line[xyStart..<xyEnd]), String(line[pathStart...]))
                }
            }
            idx = line.index(after: idx)
        }
        return nil
    }

    private func parseRenamedEntry(_ line: String) -> (String, String)? {
        // 9 space-separated fields before path
        var spaces = 0
        var idx = line.startIndex
        var xyStart = line.startIndex
        var xyEnd = line.startIndex
        while idx < line.endIndex {
            if line[idx] == " " {
                spaces += 1
                if spaces == 1 {
                    xyStart = line.index(after: idx)
                } else if spaces == 2 {
                    xyEnd = idx
                } else if spaces == 9 {
                    let pathStart = line.index(after: idx)
                    return (String(line[xyStart..<xyEnd]), String(line[pathStart...]))
                }
            }
            idx = line.index(after: idx)
        }
        return nil
    }

    private func parseUnmergedPath(_ line: String) -> String? {
        var spaces = 0
        var idx = line.startIndex
        while idx < line.endIndex {
            if line[idx] == " " {
                spaces += 1
                if spaces == 10 {
                    return String(line[line.index(after: idx)...])
                }
            }
            idx = line.index(after: idx)
        }
        return nil
    }

    private func appendChanges(xy: String, path: String, oldPath: String?, into summary: inout RepoStatusSummary) {
        let chars = Array(xy)
        guard chars.count == 2 else { return }
        let x = chars[0]
        let y = chars[1]
        if x != "." {
            summary.staged.append(FileChange(path: path, oldPath: oldPath, kind: mapStatusChar(x), isStaged: true))
        }
        if y != "." {
            summary.unstaged.append(FileChange(path: path, oldPath: nil, kind: mapStatusChar(y), isStaged: false))
        }
    }

    private func mapStatusChar(_ c: Character) -> ChangeKind {
        switch c {
        case "M": return .modified
        case "A": return .added
        case "D": return .deleted
        case "R": return .renamed
        case "C": return .copied
        case "T": return .typeChanged
        case "U": return .unmerged
        default: return .modified
        }
    }

    private func parseNumstatZ(_ data: Data) -> [String: (Int, Int)] {
        var map: [String: (Int, Int)] = [:]
        let tokens = splitByNullByte(data)
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            i += 1
            if token.isEmpty { continue }
            let parts = token.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count >= 3 else { continue }
            let adds = Int(parts[0]) ?? 0
            let dels = Int(parts[1]) ?? 0
            if parts[2].isEmpty {
                // Rename format in -z numstat: "<adds>\t<dels>\t\0<old>\0<new>\0"
                if i + 1 < tokens.count {
                    let newPath = tokens[i + 1]
                    i += 2
                    map[newPath] = (adds, dels)
                }
            } else {
                map[String(parts[2])] = (adds, dels)
            }
        }
        return map
    }

    // MARK: - Commit Log (Topological Order + Refs)

    func loadCommits(
        limit: Int = 500,
        search: String = "",
        scope: HistorySearchScope = .message,
        allBranches: Bool = true
    ) async throws -> [CommitSummary] {
        var args = [
            "log",
            "--topo-order",
            "-n", "\(limit)",
            "--format=%H%x1f%h%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cr%x1f%s%x1f%D%x1e"
        ]
        if allBranches {
            args.append("--all")
        }
        let trimmedSearch = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty {
            switch scope {
            case .message:
                args.append("--regexp-ignore-case")
                args.append("--grep=\(trimmedSearch)")
            case .author:
                args.append("--regexp-ignore-case")
                args.append("--author=\(trimmedSearch)")
            case .path:
                args.append("--")
                args.append(trimmedSearch)
            case .hash:
                // 支持前缀哈希直接过滤：先尝试解析单提交，否则在结果中按哈希前缀匹配
                let revRes = try? await runner.run(["rev-parse", "--verify", "\(trimmedSearch)^{commit}"], in: rootURL, allowFailure: true)
                if let revRes, revRes.exitCode == 0 {
                    let fullHash = revRes.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
                    args = [
                        "log",
                        "-n", "1",
                        "--format=%H%x1f%h%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cr%x1f%s%x1f%D%x1e",
                        fullHash
                    ]
                }
            }
        }

        let res = try await runner.run(args, in: rootURL, allowFailure: true)
        if res.exitCode != 0 {
            // Unborn repository (no commits yet)
            return []
        }

        let raw = res.stdoutString
        let records = raw.split(separator: "\u{1E}", omittingEmptySubsequences: true)
        var commits: [CommitSummary] = []
        commits.reserveCapacity(records.count)

        for record in records {
            let trimmed = record.trimmingCharacters(in: .newlines)
            if trimmed.isEmpty { continue }
            let fields = trimmed.split(separator: "\u{1F}", omittingEmptySubsequences: false)
            guard fields.count >= 9 else { continue }

            let hash = String(fields[0])
            if scope == .hash && !trimmedSearch.isEmpty && !hash.lowercased().hasPrefix(trimmedSearch.lowercased()) {
                continue
            }
            let shortHash = String(fields[1])
            let parents = fields[2].isEmpty ? [] : fields[2].split(separator: " ").map(String.init)
            let authorName = String(fields[3])
            let authorEmail = String(fields[4])
            let timestamp = Date(timeIntervalSince1970: TimeInterval(fields[5]) ?? 0)
            let relativeDate = Self.formatChineseRelativeDate(timestamp)
            let subject = String(fields[7])
            let refs = parseDecorations(String(fields[8]))

            commits.append(CommitSummary(
                hash: hash,
                shortHash: shortHash,
                parents: parents,
                authorName: authorName,
                authorEmail: authorEmail,
                timestamp: timestamp,
                relativeDate: relativeDate,
                subject: subject,
                refs: refs
            ))
        }

        return commits
    }

    private func parseDecorations(_ raw: String) -> [RefBadge] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }

        var badges: [RefBadge] = []
        for piece in trimmed.split(separator: ",") {
            let item = piece.trimmingCharacters(in: .whitespaces)
            if item.isEmpty { continue }
            if item.hasPrefix("HEAD -> ") {
                let branch = String(item.dropFirst("HEAD -> ".count))
                badges.append(RefBadge(name: branch, kind: .head))
            } else if item == "HEAD" {
                badges.append(RefBadge(name: "HEAD", kind: .head))
            } else if item.hasPrefix("tag: ") {
                badges.append(RefBadge(name: String(item.dropFirst("tag: ".count)), kind: .tag))
            } else if item.contains("/") {
                if item.hasSuffix("/HEAD") { continue }
                badges.append(RefBadge(name: item, kind: .remoteBranch))
            } else {
                badges.append(RefBadge(name: item, kind: .localBranch))
            }
        }
        return badges
    }

    // MARK: - Commit Detail

    func loadCommitDetail(for commit: CommitSummary) async throws -> CommitDetail {
        async let bodyTask = runner.run(
            ["show", "-s", "--format=%b", commit.hash],
            in: rootURL
        )
        async let statusTask = runner.run(
            ["diff-tree", "--no-commit-id", "--name-status", "-r", "-M", "--root", "-z", commit.hash],
            in: rootURL
        )
        async let numstatTask = runner.run(
            ["diff-tree", "--no-commit-id", "--numstat", "-r", "-M", "--root", "-z", commit.hash],
            in: rootURL
        )

        let (bodyRes, statusRes, numstatRes) = try await (bodyTask, statusTask, numstatTask)
        let body = bodyRes.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        let stats = parseNumstatZ(numstatRes.stdout)
        let binaryPaths = parseBinaryPaths(numstatRes.stdout)

        let tokens = splitByNullByte(statusRes.stdout)
        var files: [CommitFileChange] = []
        var i = 0
        while i < tokens.count {
            let code = tokens[i]
            i += 1
            if code.isEmpty { continue }
            let first = code.first ?? "M"
            if first == "R" || first == "C" {
                guard i + 1 < tokens.count else { break }
                let oldPath = tokens[i]
                let newPath = tokens[i + 1]
                i += 2
                let st = stats[newPath] ?? (0, 0)
                files.append(CommitFileChange(
                    commitHash: commit.hash,
                    path: newPath,
                    oldPath: oldPath,
                    kind: mapStatusChar(first),
                    additions: st.0,
                    deletions: st.1,
                    isBinary: binaryPaths.contains(newPath)
                ))
            } else {
                guard i < tokens.count else { break }
                let path = tokens[i]
                i += 1
                let st = stats[path] ?? (0, 0)
                files.append(CommitFileChange(
                    commitHash: commit.hash,
                    path: path,
                    oldPath: nil,
                    kind: mapStatusChar(first),
                    additions: st.0,
                    deletions: st.1,
                    isBinary: binaryPaths.contains(path)
                ))
            }
        }

        return CommitDetail(summary: commit, body: body, files: files)
    }

    private func parseBinaryPaths(_ data: Data) -> Set<String> {
        var result: Set<String> = []
        let tokens = splitByNullByte(data)
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            i += 1
            if token.isEmpty { continue }
            let parts = token.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count >= 3 else { continue }
            let isBin = parts[0] == "-" && parts[1] == "-"
            if parts[2].isEmpty {
                if i + 1 < tokens.count {
                    if isBin { result.insert(tokens[i + 1]) }
                    i += 2
                }
            } else if isBin {
                result.insert(String(parts[2]))
            }
        }
        return result
    }

    // MARK: - Diff Loading (Working Tree & Commit)

    func loadWorkingDiff(for file: FileChange, ignoreWhitespace: Bool = false) async throws -> DiffFile {
        if file.kind == .untracked {
            return loadUntrackedDiff(for: file)
        }

        let cacheKey = "work:\(file.isStaged):\(ignoreWhitespace):\(file.path):\(file.additions ?? -1):\(file.deletions ?? -1)"
        if let cached = cachedDiff(forKey: cacheKey) {
            return cached
        }

        var args = ["diff", "--no-ext-diff", "--no-color", "--unified=3", "-M"]
        if ignoreWhitespace {
            args.append("-w")
        }
        if file.isStaged {
            args.append("--cached")
        }
        args.append("--")
        args.append(file.path)

        let res = try await runner.run(args, in: rootURL, allowFailure: true)
        let parsed = DiffParser.parse(
            rawDiff: res.stdoutString,
            path: file.path,
            oldPath: file.oldPath,
            isStaged: file.isStaged
        )
        storeCachedDiff(parsed, forKey: cacheKey)
        return parsed
    }

    private func loadUntrackedDiff(for file: FileChange) -> DiffFile {
        let fullURL = rootURL.appendingPathComponent(file.path)
        let ext = file.fileExtension

        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fullURL.path),
              let size = attrs[.size] as? Int64 else {
            return .empty(path: file.path, isStaged: false)
        }

        if size > 2_000_000 {
            return DiffFile(
                path: file.path,
                oldPath: nil,
                isStaged: false,
                isBinary: false,
                isTooLarge: true,
                totalAdditions: 0,
                totalDeletions: 0,
                headerLines: [],
                hunks: [],
                fileExtension: ext
            )
        }

        guard let data = try? Data(contentsOf: fullURL, options: .mappedIfSafe) else {
            return .empty(path: file.path, isStaged: false)
        }

        // Fast binary sniff: check first 8KB for NUL byte
        let checkLen = min(data.count, 8192)
        if data.prefix(checkLen).contains(0) {
            return DiffFile(
                path: file.path,
                oldPath: nil,
                isStaged: false,
                isBinary: true,
                isTooLarge: false,
                totalAdditions: 0,
                totalDeletions: 0,
                headerLines: [],
                hunks: [],
                fileExtension: ext
            )
        }

        let content = String(decoding: data, as: UTF8.self)
        return DiffParser.makeUntrackedFileDiff(path: file.path, content: content)
    }

    func loadCommitFileDiff(commitHash: String, file: CommitFileChange, ignoreWhitespace: Bool = false) async throws -> DiffFile {
        let cacheKey = "commit:\(commitHash):\(ignoreWhitespace):\(file.path)"
        if let cached = cachedDiff(forKey: cacheKey) {
            return cached
        }

        var args = [
            "show",
            "--format=",
            "--no-ext-diff",
            "--no-color",
            "--unified=3",
            "-M"
        ]
        if ignoreWhitespace {
            args.append("-w")
        }
        args.append(contentsOf: [commitHash, "--", file.path])
        let res = try await runner.run(args, in: rootURL, allowFailure: true)
        let parsed = DiffParser.parse(
            rawDiff: res.stdoutString,
            path: file.path,
            oldPath: file.oldPath,
            isStaged: false
        )
        storeCachedDiff(parsed, forKey: cacheKey)
        return parsed
    }

    // MARK: - Staging, Unstaging, Discarding, Patch Apply

    func stage(paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        _ = try await runner.run(["add", "--"] + paths, in: rootURL)
        invalidateDiffCache()
    }

    func stageAll() async throws {
        _ = try await runner.run(["add", "-A"], in: rootURL)
        invalidateDiffCache()
    }

    func unstage(paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        let res = try await runner.run(["restore", "--staged", "--"] + paths, in: rootURL, allowFailure: true)
        if res.exitCode != 0 {
            // Fallback for unborn HEAD (initial commit)
            _ = try await runner.run(["rm", "--cached", "-f", "--"] + paths, in: rootURL)
        }
        invalidateDiffCache()
    }

    func unstageAll() async throws {
        let res = try await runner.run(["reset", "HEAD"], in: rootURL, allowFailure: true)
        if res.exitCode != 0 {
            _ = try await runner.run(["rm", "--cached", "-r", "."], in: rootURL)
        }
        invalidateDiffCache()
    }

    func discard(file: FileChange) async throws {
        if file.kind == .untracked {
            let fullURL = rootURL.appendingPathComponent(file.path)
            if FileManager.default.fileExists(atPath: fullURL.path) {
                try FileManager.default.trashItem(at: fullURL, resultingItemURL: nil)
            }
        } else if file.isStaged {
            _ = try await runner.run(["restore", "--staged", "--worktree", "--", file.path], in: rootURL)
        } else {
            _ = try await runner.run(["checkout", "--", file.path], in: rootURL)
        }
        invalidateDiffCache()
    }

    func applyPatch(_ patch: String, cached: Bool, reverse: Bool) async throws {
        var args = ["apply", "--unidiff-zero", "--whitespace=nowarn"]
        if cached { args.append("--cached") }
        if reverse { args.append("--reverse") }
        let data = Data(patch.utf8)
        _ = try await runner.run(args, in: rootURL, stdinData: data)
        invalidateDiffCache()
    }

    // MARK: - Commit & Amend

    func commit(message: String, amend: Bool) async throws {
        var args = ["commit", "-m", message]
        if amend {
            args.append("--amend")
        }
        _ = try await runner.run(args, in: rootURL)
        invalidateDiffCache()
    }

    func lastCommitMessage() async -> String {
        let res = try? await runner.run(["log", "-1", "--pretty=%B"], in: rootURL, allowFailure: true)
        return res?.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// 提取精简、高信息密度的 Diff 上下文供 AI 生成提交说明：
    /// 优先使用已暂存改动，若无暂存则回退至工作区未暂存改动与未跟踪文件；自动过滤 lock/生成文件并限制长度。
    func loadCommitDiffSummary(staged: [FileChange], unstaged: [FileChange]) async -> String {
        let useStaged = !staged.isEmpty
        let targetFiles = useStaged ? staged : unstaged
        guard !targetFiles.isEmpty else { return "" }

        let ignoredNames: Set<String> = [
            "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Podfile.lock",
            "Cargo.lock", "Package.resolved", "pubspec.lock", "composer.lock", "Gemfile.lock"
        ]

        var sections: [String] = []
        let scopeLabel = useStaged ? "已暂存改动" : "工作区改动（未暂存）"
        let fileList = targetFiles.prefix(40).map { "[\($0.kind.description)] \($0.path)" }.joined(separator: "\n")
        sections.append("### \(scopeLabel) 文件列表（共 \(targetFiles.count) 个）：\n\(fileList)")

        let trackedPaths = targetFiles
            .filter { $0.kind != .untracked }
            .map(\.path)
            .filter { path in
                let name = (path as NSString).lastPathComponent
                if ignoredNames.contains(name) { return false }
                if path.hasSuffix(".min.js") || path.hasSuffix(".min.css") || path.hasSuffix(".svg") { return false }
                return true
            }

        if !trackedPaths.isEmpty {
            var diffArgs = ["diff", "--no-ext-diff", "--no-color", "--unified=2", "-M"]
            if useStaged { diffArgs.append("--cached") }
            diffArgs.append("--")
            diffArgs.append(contentsOf: trackedPaths.prefix(25))

            if let res = try? await runner.run(diffArgs, in: rootURL, allowFailure: true) {
                let rawDiff = res.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawDiff.isEmpty {
                    let maxChars = 9_500
                    if rawDiff.count > maxChars {
                        sections.append("### 核心 Diff（已截断）：\n\(rawDiff.prefix(maxChars))\n…（其余部分省略）")
                    } else {
                        sections.append("### 核心 Diff：\n\(rawDiff)")
                    }
                }
            }
        }

        // 若包含未跟踪文本文件，附带少量头部片段以帮助 AI 理解新增功能
        let untrackedFiles = targetFiles.filter { $0.kind == .untracked }.prefix(4)
        var budget = 2_000
        for file in untrackedFiles where budget > 200 {
            let url = rootURL.appendingPathComponent(file.path)
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe),
               !data.prefix(2048).contains(0) {
                let snippet = String(decoding: data.prefix(budget), as: UTF8.self)
                sections.append("### 新增文件 \(file.path) 片段：\n\(snippet)")
                budget -= snippet.count
            }
        }

        return sections.joined(separator: "\n\n")
    }

    // MARK: - Branches & Remotes

    func loadBranches() async throws -> [BranchInfo] {
        let format = "%(HEAD)%1f%(refname)%1f%(refname:short)%1f%(upstream:short)%1f%(objectname:short)%1f%(committerdate:unix)%1f%(upstream:track,nobracket)"
        let res = try await runner.run(
            ["for-each-ref", "--sort=-committerdate", "--format=\(format)", "refs/heads", "refs/remotes"],
            in: rootURL,
            allowFailure: true
        )
        if res.exitCode != 0 { return [] }

        var branches: [BranchInfo] = []
        for line in res.stdoutString.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\u{1F}", omittingEmptySubsequences: false)
            guard parts.count >= 7 else { continue }
            let fullName = String(parts[1])
            let shortName = String(parts[2])
            if shortName.hasSuffix("/HEAD") || fullName.hasSuffix("/HEAD") { continue }

            let isCurrent = parts[0] == "*"
            let isRemote = fullName.hasPrefix("refs/remotes/")
            let upstream = parts[3].isEmpty ? nil : String(parts[3])
            let commitHash = String(parts[4])
            let date = TimeInterval(parts[5]).map { Date(timeIntervalSince1970: $0) }
            let track = String(parts[6])

            var ahead = 0
            var behind = 0
            for piece in track.split(separator: ",") {
                let p = piece.trimmingCharacters(in: .whitespaces)
                if p.hasPrefix("ahead ") {
                    ahead = Int(p.dropFirst("ahead ".count)) ?? 0
                } else if p.hasPrefix("behind ") {
                    behind = Int(p.dropFirst("behind ".count)) ?? 0
                }
            }

            branches.append(BranchInfo(
                name: shortName,
                fullName: fullName,
                isRemote: isRemote,
                isCurrent: isCurrent,
                upstream: upstream,
                commitHash: commitHash,
                commitDate: date,
                ahead: ahead,
                behind: behind
            ))
        }

        // Current branch first, then local branches, then remotes
        branches.sort { lhs, rhs in
            if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent }
            if lhs.isRemote != rhs.isRemote { return !lhs.isRemote }
            return (lhs.commitDate ?? .distantPast) > (rhs.commitDate ?? .distantPast)
        }
        return branches
    }

    func checkout(branch: BranchInfo) async throws {
        if branch.isRemote {
            // Strip remote prefix (e.g. origin/feature -> feature)
            let localName = branch.name.split(separator: "/", maxSplits: 1).last.map(String.init) ?? branch.name
            let res = try await runner.run(["checkout", localName], in: rootURL, allowFailure: true)
            if res.exitCode != 0 {
                _ = try await runner.run(["checkout", "-b", localName, "--track", branch.name], in: rootURL)
            }
        } else {
            _ = try await runner.run(["checkout", branch.name], in: rootURL)
        }
        invalidateDiffCache()
    }

    func checkoutCommit(hash: String) async throws {
        _ = try await runner.run(["checkout", hash], in: rootURL)
        invalidateDiffCache()
    }

    func createBranch(name: String, startPoint: String? = nil, checkout: Bool = true) async throws {
        var args = checkout ? ["checkout", "-b", name] : ["branch", name]
        if let startPoint, !startPoint.isEmpty {
            args.append(startPoint)
        }
        _ = try await runner.run(args, in: rootURL)
        invalidateDiffCache()
    }

    func deleteBranch(name: String, force: Bool = false) async throws {
        _ = try await runner.run(["branch", force ? "-D" : "-d", name], in: rootURL)
    }

    func merge(branchName: String) async throws {
        _ = try await runner.run(["merge", branchName], in: rootURL)
        invalidateDiffCache()
    }

    func rebase(onto branchName: String) async throws {
        _ = try await runner.run(["rebase", branchName], in: rootURL)
        invalidateDiffCache()
    }

    func fetch() async throws {
        _ = try await runner.run(["fetch", "--all", "--prune"], in: rootURL)
    }

    func pull(strategy: PullStrategy = .rebase) async throws {
        let args: [String]
        switch strategy {
        case .rebase:
            args = ["pull", "--rebase"]
        case .merge:
            args = ["pull", "--no-rebase"]
        case .ffOnly:
            args = ["pull", "--ff-only"]
        }
        _ = try await runner.run(args, in: rootURL)
        invalidateDiffCache()
    }

    func push(branchName: String, hasUpstream: Bool, forceWithLease: Bool = false) async throws {
        var args = ["push"]
        if forceWithLease {
            args.append("--force-with-lease")
        }
        if !hasUpstream {
            args.append(contentsOf: ["-u", "origin", branchName])
        }
        _ = try await runner.run(args, in: rootURL)
    }

    // MARK: - Conflict Resolution & In-Progress Operations

    func readConflictDocument(path: String) -> ConflictDocument? {
        let fullURL = rootURL.appendingPathComponent(path)
        guard let data = try? Data(contentsOf: fullURL, options: .mappedIfSafe),
              !data.prefix(min(data.count, 8192)).contains(0) else {
            return nil
        }
        let content = String(decoding: data, as: UTF8.self)
        return ConflictParser.parse(content: content, path: path)
    }

    func writeWorkingFile(path: String, content: String) throws {
        let fullURL = rootURL.appendingPathComponent(path)
        try content.write(to: fullURL, atomically: true, encoding: .utf8)
        invalidateDiffCache()
    }

    func resolveConflictWholeFile(path: String, useOurs: Bool) async throws {
        let side = useOurs ? "--ours" : "--theirs"
        _ = try await runner.run(["checkout", side, "--", path], in: rootURL)
        _ = try await runner.run(["add", "--", path], in: rootURL)
        invalidateDiffCache()
    }

    func continueOperation(state: RepoOperationState) async throws {
        switch state {
        case .merging:
            _ = try await runner.run(["-c", "core.editor=true", "merge", "--continue"], in: rootURL)
        case .rebasing:
            _ = try await runner.run(["-c", "core.editor=true", "rebase", "--continue"], in: rootURL)
        case .cherryPicking:
            _ = try await runner.run(["-c", "core.editor=true", "cherry-pick", "--continue"], in: rootURL)
        case .reverting:
            _ = try await runner.run(["-c", "core.editor=true", "revert", "--continue"], in: rootURL)
        case .clean:
            break
        }
        invalidateDiffCache()
    }

    func abortOperation(state: RepoOperationState) async throws {
        switch state {
        case .merging:
            _ = try await runner.run(["merge", "--abort"], in: rootURL)
        case .rebasing:
            _ = try await runner.run(["rebase", "--abort"], in: rootURL)
        case .cherryPicking:
            _ = try await runner.run(["cherry-pick", "--abort"], in: rootURL)
        case .reverting:
            _ = try await runner.run(["revert", "--abort"], in: rootURL)
        case .clean:
            break
        }
        invalidateDiffCache()
    }

    // MARK: - Tags

    func loadTags() async throws -> [TagInfo] {
        let format = "%(refname:short)%1f%(objectname:short)%1f%(creatordate:unix)%1f%(objecttype)%1f%(contents:subject)"
        let res = try await runner.run(
            ["for-each-ref", "--sort=-creatordate", "--format=\(format)", "refs/tags"],
            in: rootURL,
            allowFailure: true
        )
        if res.exitCode != 0 { return [] }

        var tags: [TagInfo] = []
        for line in res.stdoutString.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\u{1F}", omittingEmptySubsequences: false)
            guard parts.count >= 5 else { continue }
            let name = String(parts[0])
            let hash = String(parts[1])
            let ts = TimeInterval(parts[2]) ?? 0
            let relDate = ts > 0 ? Self.formatChineseRelativeDate(Date(timeIntervalSince1970: ts)) : ""
            let isAnnotated = String(parts[3]) == "tag"
            let message = String(parts[4]).trimmingCharacters(in: .whitespacesAndNewlines)
            tags.append(TagInfo(
                name: name,
                commitHash: hash,
                message: message,
                relativeDate: relDate,
                isAnnotated: isAnnotated
            ))
        }
        return tags
    }

    func createTag(name: String, target: String, message: String, pushToOrigin: Bool) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMsg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var args = ["tag"]
        if !cleanMsg.isEmpty {
            args.append(contentsOf: ["-a", cleanName, "-m", cleanMsg, target])
        } else {
            args.append(contentsOf: [cleanName, target])
        }
        _ = try await runner.run(args, in: rootURL)
        if pushToOrigin {
            _ = try await runner.run(["push", "origin", "refs/tags/\(cleanName)"], in: rootURL)
        }
    }

    func pushTag(name: String) async throws {
        _ = try await runner.run(["push", "origin", "refs/tags/\(name)"], in: rootURL)
    }

    func deleteTag(name: String) async throws {
        _ = try await runner.run(["tag", "-d", name], in: rootURL)
    }

    // MARK: - .gitignore Helper

    func addToGitignore(pattern: String) throws {
        let clean = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let ignoreURL = rootURL.appendingPathComponent(".gitignore")
        var existing = (try? String(contentsOf: ignoreURL, encoding: .utf8)) ?? ""
        let lines = existing.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.contains(clean) { return }
        if !existing.isEmpty && !existing.hasSuffix("\n") {
            existing.append("\n")
        }
        existing.append(clean + "\n")
        try existing.write(to: ignoreURL, atomically: true, encoding: .utf8)
        invalidateDiffCache()
    }

    // MARK: - Stashes

    func loadStashes() async throws -> [StashEntry] {
        let res = try await runner.run(
            ["stash", "list", "--format=%gd%x1f%at%x1f%gs"],
            in: rootURL,
            allowFailure: true
        )
        if res.exitCode != 0 { return [] }

        var stashes: [StashEntry] = []
        for (idx, line) in res.stdoutString.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            let parts = line.split(separator: "\u{1F}", omittingEmptySubsequences: false)
            guard parts.count >= 3 else { continue }
            let ref = String(parts[0])
            let date = Date(timeIntervalSince1970: TimeInterval(parts[1]) ?? 0)
            let relDate = Self.formatChineseRelativeDate(date)
            let rawMsg = String(parts[2])

            var branch: String? = nil
            var cleanMsg = rawMsg
            if let colonRange = rawMsg.range(of: ": ") {
                let prefix = String(rawMsg[..<colonRange.lowerBound])
                if let onRange = prefix.range(of: " on ") {
                    branch = String(prefix[onRange.upperBound...])
                }
                cleanMsg = String(rawMsg[colonRange.upperBound...])
            }
            stashes.append(StashEntry(index: idx, ref: ref, message: cleanMsg, relativeDate: relDate, branch: branch))
        }
        return stashes
    }

    func stashPush(message: String = "", includeUntracked: Bool = true) async throws {
        var args = ["stash", "push"]
        if includeUntracked { args.append("-u") }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            args.append("-m")
            args.append(trimmed)
        }
        _ = try await runner.run(args, in: rootURL)
        invalidateDiffCache()
    }

    func stashPop(ref: String) async throws {
        _ = try await runner.run(["stash", "pop", ref], in: rootURL)
        invalidateDiffCache()
    }

    func stashApply(ref: String) async throws {
        _ = try await runner.run(["stash", "apply", ref], in: rootURL)
        invalidateDiffCache()
    }

    func stashDrop(ref: String) async throws {
        _ = try await runner.run(["stash", "drop", ref], in: rootURL)
    }

    func loadStashFiles(ref: String) async throws -> [CommitFileChange] {
        async let statusTask = runner.run(
            ["stash", "show", "--include-untracked", "--name-status", "-z", ref],
            in: rootURL,
            allowFailure: true
        )
        async let numstatTask = runner.run(
            ["stash", "show", "--include-untracked", "--numstat", "-z", ref],
            in: rootURL,
            allowFailure: true
        )
        let (statusRes, numstatRes) = try await (statusTask, numstatTask)
        let stats = parseNumstatZ(numstatRes.stdout)
        let binaryPaths = parseBinaryPaths(numstatRes.stdout)

        let tokens = splitByNullByte(statusRes.stdout)
        var files: [CommitFileChange] = []
        var i = 0
        while i < tokens.count {
            let code = tokens[i]
            i += 1
            if code.isEmpty { continue }
            let first = code.first ?? "M"
            if first == "R" || first == "C" {
                guard i + 1 < tokens.count else { break }
                let oldPath = tokens[i]
                let newPath = tokens[i + 1]
                i += 2
                let st = stats[newPath] ?? (0, 0)
                files.append(CommitFileChange(
                    commitHash: ref,
                    path: newPath,
                    oldPath: oldPath,
                    kind: mapStatusChar(first),
                    additions: st.0,
                    deletions: st.1,
                    isBinary: binaryPaths.contains(newPath)
                ))
            } else {
                guard i < tokens.count else { break }
                let path = tokens[i]
                i += 1
                let st = stats[path] ?? (0, 0)
                files.append(CommitFileChange(
                    commitHash: ref,
                    path: path,
                    oldPath: nil,
                    kind: mapStatusChar(first),
                    additions: st.0,
                    deletions: st.1,
                    isBinary: binaryPaths.contains(path)
                ))
            }
        }
        return files
    }

    func loadStashFileDiff(ref: String, file: CommitFileChange, ignoreWhitespace: Bool = false) async throws -> DiffFile {
        var args = ["stash", "show", "--include-untracked", "-p", "--no-color", "--unified=3"]
        if ignoreWhitespace {
            args.append("-w")
        }
        args.append(contentsOf: [ref, "--", file.path])
        let res = try await runner.run(args, in: rootURL, allowFailure: true)
        return DiffParser.parse(
            rawDiff: res.stdoutString,
            path: file.path,
            oldPath: file.oldPath,
            isStaged: false
        )
    }

    // MARK: - Commit Actions

    func cherryPick(hash: String) async throws {
        _ = try await runner.run(["cherry-pick", hash], in: rootURL)
        invalidateDiffCache()
    }

    func revert(hash: String) async throws {
        _ = try await runner.run(["revert", "--no-edit", hash], in: rootURL)
        invalidateDiffCache()
    }

    func reset(to hash: String, mode: ResetMode) async throws {
        _ = try await runner.run(["reset", mode.gitFlag, hash], in: rootURL)
        invalidateDiffCache()
    }

    static func initRepository(at url: URL) async throws {
        _ = try await GitRunner.shared.run(["init"], in: url)
    }

    static func cloneRepository(from remoteURL: String, into destinationURL: URL) async throws {
        let parent = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        _ = try await GitRunner.shared.run(
            ["clone", "--", remoteURL.trimmingCharacters(in: .whitespacesAndNewlines), destinationURL.path],
            in: parent
        )
    }

    static func suggestedRepoName(from remoteURL: String) -> String {
        var cleaned = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        if cleaned.hasSuffix(".git") {
            cleaned.removeLast(4)
        }
        let lastComponent = cleaned.split(whereSeparator: { $0 == "/" || $0 == ":" }).last.map(String.init) ?? ""
        return lastComponent.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Chinese Relative Time & Fast Byte Splitting

    private static func formatChineseRelativeDate(_ date: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(date)))
        if seconds < 60 { return "刚刚" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) 分钟前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时前" }
        let days = hours / 24
        if days < 30 { return "\(days) 天前" }
        let months = days / 30
        if months < 12 { return "\(months) 个月前" }
        let years = days / 365
        return "\(years) 年前"
    }

    private func splitByNullByte(_ data: Data) -> [String] {
        guard !data.isEmpty else { return [] }
        var result: [String] = []
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            let count = rawBuffer.count
            var start = 0
            for i in 0..<count {
                if base[i] == 0 {
                    let slice = UnsafeBufferPointer(start: base + start, count: i - start)
                    result.append(String(decoding: slice, as: UTF8.self))
                    start = i + 1
                }
            }
            if start < count {
                let slice = UnsafeBufferPointer(start: base + start, count: count - start)
                result.append(String(decoding: slice, as: UTF8.self))
            }
        }
        return result
    }
}
