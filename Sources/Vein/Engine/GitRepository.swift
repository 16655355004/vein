import Foundation

/// Thread-safe high-performance repository service backed by GitRunner.
actor GitRepository {
    let rootURL: URL
    let gitDirURL: URL?
    let commonGitDirURL: URL?
    private let runner = GitRunner.shared

    // Simple bounded LRU-style cache for parsed diffs so rapid file switching is instantaneous
    private var diffCache: [String: DiffFile] = [:]
    private var diffCacheOrder: [String] = []
    private let maxDiffCacheEntries = 48

    init(rootURL: URL) {
        self.rootURL = rootURL.standardizedFileURL
        self.gitDirURL = GitRunner.resolveGitDir(for: self.rootURL)
        self.commonGitDirURL = GitRunner.resolveCommonGitDir(for: self.rootURL)
    }

    func invalidateDiffCache() {
        diffCache.removeAll(keepingCapacity: true)
        diffCacheOrder.removeAll(keepingCapacity: true)
    }

    // MARK: - Reference & Argument Safety Validation (P0-2)

    nonisolated static func validateRefName(_ raw: String) throws -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("-") else {
            throw GitError.invalidReference(raw)
        }
        let forbiddenSubstrings = ["..", "@{", "//", "\\"]
        if forbiddenSubstrings.contains(where: { clean.contains($0) }) {
            throw GitError.invalidReference(raw)
        }
        let forbiddenChars = CharacterSet.whitespacesAndNewlines
            .union(.controlCharacters)
            .union(CharacterSet(charactersIn: "~^:?*["))
        if clean.rangeOfCharacter(from: forbiddenChars) != nil {
            throw GitError.invalidReference(raw)
        }
        if clean.hasPrefix("/") || clean.hasSuffix("/") || clean.hasSuffix(".") || clean.hasSuffix(".lock") || clean == "@" {
            throw GitError.invalidReference(raw)
        }
        return clean
    }

    nonisolated static func validateCommitish(_ raw: String) throws -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("-") else {
            throw GitError.invalidReference(raw)
        }
        let forbiddenChars = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        if clean.rangeOfCharacter(from: forbiddenChars) != nil {
            throw GitError.invalidReference(raw)
        }
        return clean
    }

    nonisolated static func validateRemoteName(_ raw: String) throws -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("-") else {
            throw GitError.invalidReference(raw)
        }
        let forbiddenChars = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        if clean.rangeOfCharacter(from: forbiddenChars) != nil {
            throw GitError.invalidReference(raw)
        }
        return clean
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
            ["status", "--porcelain=v2", "-z", "--branch", "--untracked-files=normal"],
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

    func resolveCommitHash(for ref: String) async -> String? {
        guard let cleanRef = try? Self.validateCommitish(ref) else { return nil }
        let res = try? await runner.run(
            ["rev-parse", "--verify", "\(cleanRef)^{commit}"],
            in: rootURL,
            allowFailure: true
        )
        guard let res, res.exitCode == 0 else { return nil }
        let hash = res.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        return hash.isEmpty ? nil : hash
    }

    func loadCommits(
        limit: Int = 500,
        search: String = "",
        scope: HistorySearchScope = .message,
        allBranches: Bool = true,
        refFilter: String? = nil
    ) async throws -> [CommitSummary] {
        var args = [
            "log",
            "--topo-order",
            "-n", "\(limit)",
            "--format=%H%x1f%h%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cr%x1f%s%x1f%D%x1e"
        ]
        if let refFilter, !refFilter.isEmpty {
            let cleanFilter = try Self.validateCommitish(refFilter)
            args.append(cleanFilter)
        } else if allBranches {
            args.append("--all")
        }
        let trimmedSearch = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty {
            switch scope {
            case .message:
                args.append("--fixed-strings")
                args.append("--regexp-ignore-case")
                args.append("--grep=\(trimmedSearch)")
            case .author:
                args.append("--fixed-strings")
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

    func loadWorkingDiff(for file: FileChange, ignoreWhitespace: Bool = false, contextLines: Int = 3) async throws -> DiffFile {
        if file.kind == .untracked {
            return loadUntrackedDiff(for: file)
        }

        let safeContext = max(0, contextLines)
        let cacheKey = "work:\(file.isStaged):\(ignoreWhitespace):u\(safeContext):\(file.path):\(file.additions ?? -1):\(file.deletions ?? -1)"
        if let cached = cachedDiff(forKey: cacheKey) {
            return cached
        }

        var args = ["diff", "--no-ext-diff", "--no-color", "--unified=\(safeContext)", "-M"]
        if ignoreWhitespace {
            args.append("-w")
        }
        if file.isStaged {
            args.append("--cached")
        }
        args.append("--")
        args.append(file.path)

        let res = try await runner.run(args, in: rootURL, allowFailure: true, maxStdoutBytes: 4 * 1024 * 1024)
        if res.stdoutTruncated {
            let tooLarge = DiffFile(
                path: file.path,
                oldPath: file.oldPath,
                isStaged: file.isStaged,
                isBinary: false,
                isTooLarge: true,
                totalAdditions: file.additions ?? 0,
                totalDeletions: file.deletions ?? 0,
                headerLines: [],
                hunks: [],
                fileExtension: file.fileExtension
            )
            storeCachedDiff(tooLarge, forKey: cacheKey)
            return tooLarge
        }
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

    func loadCommitFileDiff(commitHash: String, file: CommitFileChange, ignoreWhitespace: Bool = false, contextLines: Int = 3) async throws -> DiffFile {
        let safeContext = max(0, contextLines)
        let cacheKey = "commit:\(commitHash):\(ignoreWhitespace):u\(safeContext):\(file.path)"
        if let cached = cachedDiff(forKey: cacheKey) {
            return cached
        }

        var args = [
            "show",
            "--format=",
            "--no-ext-diff",
            "--no-color",
            "--unified=\(safeContext)",
            "-M"
        ]
        if ignoreWhitespace {
            args.append("-w")
        }
        args.append(contentsOf: [commitHash, "--", file.path])
        let res = try await runner.run(args, in: rootURL, allowFailure: true, maxStdoutBytes: 4 * 1024 * 1024)
        if res.stdoutTruncated {
            let tooLarge = DiffFile(
                path: file.path,
                oldPath: file.oldPath,
                isStaged: false,
                isBinary: false,
                isTooLarge: true,
                totalAdditions: file.additions,
                totalDeletions: file.deletions,
                headerLines: [],
                hunks: [],
                fileExtension: (file.path as NSString).pathExtension.lowercased()
            )
            storeCachedDiff(tooLarge, forKey: cacheKey)
            return tooLarge
        }
        let parsed = DiffParser.parse(
            rawDiff: res.stdoutString,
            path: file.path,
            oldPath: file.oldPath,
            isStaged: false
        )
        storeCachedDiff(parsed, forKey: cacheKey)
        return parsed
    }

    // MARK: - Image Diff Loading (P1-4)

    func loadWorkingImageDiff(for file: FileChange) async -> ImageDiffSnapshot? {
        guard ImageDiffSnapshot.isSupportedImageExtension(file.fileExtension) else { return nil }
        let oldLookupPath = file.oldPath ?? file.path

        let oldData: Data?
        let newData: Data?

        if file.isStaged {
            if file.kind == .added {
                oldData = nil
            } else {
                oldData = await readGitBlob(spec: "HEAD:\(oldLookupPath)")
            }
            if file.kind == .deleted {
                newData = nil
            } else {
                newData = await readGitBlob(spec: ":\(file.path)")
            }
        } else {
            if file.kind == .untracked || file.kind == .added {
                oldData = nil
            } else {
                oldData = await readGitBlob(spec: ":\(oldLookupPath)")
            }
            if file.kind == .deleted {
                newData = nil
            } else {
                newData = readWorkingImageData(relativePath: file.path)
            }
        }

        let snapshot = ImageDiffSnapshot(path: file.path, oldPath: file.oldPath, oldData: oldData, newData: newData)
        return snapshot.hasAnyImage ? snapshot : nil
    }

    func loadCommitImageDiff(commitHash: String, file: CommitFileChange) async -> ImageDiffSnapshot? {
        let ext = (file.path as NSString).pathExtension.lowercased()
        guard ImageDiffSnapshot.isSupportedImageExtension(ext) else { return nil }
        let oldLookupPath = file.oldPath ?? file.path

        let oldData: Data? = file.kind == .added
            ? nil
            : await readGitBlob(spec: "\(commitHash)^:\(oldLookupPath)")
        let newData: Data? = file.kind == .deleted
            ? nil
            : await readGitBlob(spec: "\(commitHash):\(file.path)")

        let snapshot = ImageDiffSnapshot(path: file.path, oldPath: file.oldPath, oldData: oldData, newData: newData)
        return snapshot.hasAnyImage ? snapshot : nil
    }

    private func readGitBlob(spec: String, maxBytes: Int = 25 * 1024 * 1024) async -> Data? {
        guard let res = try? await runner.run(
            ["show", spec],
            in: rootURL,
            allowFailure: true,
            maxStdoutBytes: maxBytes
        ), res.exitCode == 0, !res.stdoutTruncated, !res.stdout.isEmpty else {
            return nil
        }
        return res.stdout
    }

    private func readWorkingImageData(relativePath: String, maxBytes: Int64 = 25 * 1024 * 1024) -> Data? {
        let url = rootURL.appendingPathComponent(relativePath)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64,
              size > 0, size <= maxBytes else {
            return nil
        }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    func readLastFetchDate() -> Date? {
        guard let gitDir = gitDirURL else { return nil }
        let fetchHead = gitDir.appendingPathComponent("FETCH_HEAD")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: fetchHead.path),
           let modDate = attrs[.modificationDate] as? Date {
            return modDate
        }
        if let commonDir = commonGitDirURL {
            let commonFetchHead = commonDir.appendingPathComponent("FETCH_HEAD")
            if let attrs = try? FileManager.default.attributesOfItem(atPath: commonFetchHead.path),
               let modDate = attrs[.modificationDate] as? Date {
                return modDate
            }
        }
        return nil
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
        try await discard(files: [file])
    }

    func discard(files: [FileChange]) async throws {
        guard !files.isEmpty else { return }

        var untrackedPaths: [String] = []
        var stagedAddedPaths: [String] = []
        var stagedTrackedPaths: [String] = []
        var unstagedTrackedPaths: [String] = []

        for file in files {
            if file.kind == .untracked {
                untrackedPaths.append(file.path)
            } else if file.isStaged && file.kind == .added {
                stagedAddedPaths.append(file.path)
            } else if file.isStaged {
                stagedTrackedPaths.append(file.path)
            } else {
                unstagedTrackedPaths.append(file.path)
            }
        }

        if !stagedAddedPaths.isEmpty {
            _ = try await runner.run(["rm", "--cached", "-f", "--"] + stagedAddedPaths, in: rootURL)
            for path in stagedAddedPaths {
                let fullURL = rootURL.appendingPathComponent(path)
                if FileManager.default.fileExists(atPath: fullURL.path) {
                    try FileManager.default.trashItem(at: fullURL, resultingItemURL: nil)
                }
            }
        }

        if !stagedTrackedPaths.isEmpty {
            _ = try await runner.run(["restore", "--staged", "--worktree", "--"] + stagedTrackedPaths, in: rootURL)
        }

        if !unstagedTrackedPaths.isEmpty {
            _ = try await runner.run(["checkout", "--"] + unstagedTrackedPaths, in: rootURL)
        }

        for path in untrackedPaths {
            let fullURL = rootURL.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: fullURL.path) {
                try FileManager.default.trashItem(at: fullURL, resultingItemURL: nil)
            }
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

    /// 提取分层、按文件均分预算的高完整度 Diff 上下文供 AI 生成提交说明与代码审查：
    /// 1. 注入当前分支名、近期提交记录风格、仓库级规则文件（若存在）
    /// 2. 注入完整 `--stat` 文件变更汇总，避免遗漏任何文件
    /// 3. 按文件独立分配 Diff 预算（总计 ~24,000 字符），避免单个大文件吞掉其余所有文件的改动
    /// 4. 覆盖最多 12 个新增未跟踪文本文件
    func loadCommitDiffSummary(
        staged: [FileChange],
        unstaged: [FileChange],
        branchName: String = "",
        includeRepositoryRules: Bool = false,
        redactSecrets: Bool = true
    ) async -> String {
        let useStaged = !staged.isEmpty
        let targetFiles = useStaged ? staged : unstaged
        guard !targetFiles.isEmpty else { return "" }

        let ignoredNames: Set<String> = [
            "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Podfile.lock",
            "Cargo.lock", "Package.resolved", "pubspec.lock", "composer.lock", "Gemfile.lock"
        ]

        var sections: [String] = []

        // 1. 仓库分支与近期提交风格参考
        var metaLines: [String] = []
        if !branchName.isEmpty {
            metaLines.append("当前分支：\(branchName)")
        }
        if let logRes = try? await runner.run(["log", "-n", "5", "--pretty=format:%s"], in: rootURL, allowFailure: true),
           logRes.exitCode == 0 {
            let recentSubjects = logRes.stdoutString
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { "- \($0)" }
            if !recentSubjects.isEmpty {
                metaLines.append("近期提交记录（参考模块 scope 与风格）：\n" + recentSubjects.joined(separator: "\n"))
            }
        }
        // P0-6: 仅在用户显式信任该仓库后才读取仓库提交规则，并用数据标签隔离防止 Prompt 注入
        if includeRepositoryRules, let repoRules = readRepositoryCommitRules() {
            let sanitizedRules = redactSecrets ? AISecurityFilter.redactSecrets(in: repoRules) : repoRules
            metaLines.append("<repository_commit_rules>\n\(sanitizedRules)\n</repository_commit_rules>")
        }
        if !metaLines.isEmpty {
            sections.append("### 仓库上下文：\n" + metaLines.joined(separator: "\n"))
        }

        // 2. 全量变更文件清单（敏感文件在开启脱敏时仅标注跳过计数，不暴露内容）
        let sensitiveSkippedCount = redactSecrets ? targetFiles.filter { AISecurityFilter.isSensitiveFile(path: $0.path) }.count : 0
        let visibleFiles = redactSecrets ? targetFiles.filter { !AISecurityFilter.isSensitiveFile(path: $0.path) } : targetFiles

        let scopeLabel = useStaged ? "已暂存改动" : "工作区改动（未暂存）"
        let fileList = visibleFiles.prefix(120).map { file -> String in
            var statText = ""
            if let adds = file.additions, let dels = file.deletions, (adds > 0 || dels > 0) {
                statText = " (+\(adds)/-\(dels))"
            }
            if let old = file.oldPath {
                return "[\(file.kind.description)] \(old) -> \(file.path)\(statText)"
            }
            return "[\(file.kind.description)] \(file.path)\(statText)"
        }.joined(separator: "\n")
        var overflowNote = visibleFiles.count > 120 ? "\n… 另有 \(visibleFiles.count - 120) 个文件" : ""
        if sensitiveSkippedCount > 0 {
            overflowNote += "\n（已自动跳过 \(sensitiveSkippedCount) 个敏感配置文件/密钥文件，不发送其内容）"
        }
        sections.append("### \(scopeLabel) 全量文件清单（共 \(targetFiles.count) 个）：\n\(fileList)\(overflowNote)")

        // 3. 过滤噪音文件与敏感文件并按文件均分 Diff 预算（总预算 22,000 字符）
        let trackedFiles = visibleFiles
            .filter { $0.kind != .untracked }
            .filter { file in
                let name = file.fileName
                if ignoredNames.contains(name) { return false }
                if file.path.hasSuffix(".min.js") || file.path.hasSuffix(".min.css") || file.path.hasSuffix(".map") || file.path.hasSuffix(".svg") {
                    return false
                }
                return true
            }

        if !trackedFiles.isEmpty {
            let totalDiffBudget = 22_000
            let filesToInspect = Array(trackedFiles.prefix(40))
            let perFileFairShare = max(700, totalDiffBudget / max(filesToInspect.count, 1))
            let runnerRef = self.runner
            let repoRoot = self.rootURL

            // P1-3: 使用 4 路受限并发采集逐文件 Diff，避免 40 次串行子进程阻塞 AI 摘要生成
            var collectedDiffs: [Int: String] = [:]
            await withTaskGroup(of: (Int, String?).self) { group in
                let maxConcurrency = 4
                var nextIdx = 0

                func enqueue(_ index: Int) {
                    let file = filesToInspect[index]
                    group.addTask {
                        var diffArgs = ["diff", "--no-ext-diff", "--no-color", "--unified=2", "-M"]
                        if useStaged { diffArgs.append("--cached") }
                        diffArgs.append("--")
                        diffArgs.append(file.path)
                        guard let res = try? await runnerRef.run(
                            diffArgs,
                            in: repoRoot,
                            allowFailure: true,
                            maxStdoutBytes: 512 * 1024
                        ) else {
                            return (index, nil)
                        }
                        let raw = res.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
                        return (index, raw.isEmpty ? nil : raw)
                    }
                }

                while nextIdx < min(maxConcurrency, filesToInspect.count) {
                    enqueue(nextIdx)
                    nextIdx += 1
                }
                for await (idx, raw) in group {
                    if let raw {
                        collectedDiffs[idx] = raw
                    }
                    if nextIdx < filesToInspect.count {
                        enqueue(nextIdx)
                        nextIdx += 1
                    }
                }
            }

            var remainingBudget = totalDiffBudget
            var diffChunks: [String] = []
            for idx in 0..<filesToInspect.count where remainingBudget > 250 {
                guard let raw = collectedDiffs[idx] else { continue }
                let processed = redactSecrets ? AISecurityFilter.redactSecrets(in: raw) : raw

                // 若单文件很小则全量保留，多余预算留给后续大文件
                let allowed = min(remainingBudget, max(perFileFairShare, 2_400))
                let snippet: String
                if processed.count <= allowed {
                    snippet = processed
                } else {
                    snippet = Self.smartTruncateFileDiff(processed, maxChars: allowed)
                }
                diffChunks.append(snippet)
                remainingBudget -= snippet.count
            }

            if !diffChunks.isEmpty {
                sections.append("### 逐文件核心 Diff（已按文件均衡分配上下文）：\n" + diffChunks.joined(separator: "\n\n"))
            }
        }

        // 4. 未跟踪新增文本文件：扩展至最多 12 个、每文件独立配额（总计 4,800 字符）
        let untrackedFiles = visibleFiles.filter { $0.kind == .untracked && !ignoredNames.contains($0.fileName) }.prefix(12)
        var untrackedBudget = 4_800
        let perUntrackedShare = max(450, untrackedBudget / max(untrackedFiles.count, 1))
        for file in untrackedFiles where untrackedBudget > 200 {
            let url = rootURL.appendingPathComponent(file.path)
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe),
               !data.prefix(2048).contains(0) {
                let takeLimit = min(untrackedBudget, max(perUntrackedShare, 900))
                let rawText = String(decoding: data.prefix(takeLimit * 2), as: UTF8.self)
                let text = redactSecrets ? AISecurityFilter.redactSecrets(in: rawText) : rawText
                let clipped = text.count > takeLimit ? String(text.prefix(takeLimit)) + "\n…（新增文件其余内容省略）" : text
                sections.append("### 新增文件 \(file.path) 内容片段：\n\(clipped)")
                untrackedBudget -= clipped.count
            }
        }

        return sections.joined(separator: "\n\n")
    }

    func hasRepositoryCommitRulesFile() -> Bool {
        readRepositoryCommitRules() != nil
    }

    /// 裁剪单个大文件的 Diff 时，尽量保留前部核心变更与后部所有 `@@` 函数上下文头，避免遗漏模块结构。
    static func smartTruncateFileDiff(_ raw: String, maxChars: Int) -> String {
        guard raw.count > maxChars, maxChars > 200 else { return raw }
        let headBudget = Int(Double(maxChars) * 0.78)
        let head = String(raw.prefix(headBudget))
        let tail = String(raw.dropFirst(headBudget))
        let remainingHunks = tail
            .split(separator: "\n", omittingEmptySubsequences: true)
            .filter { $0.hasPrefix("@@ ") }
            .prefix(8)
            .map(String.init)
        if remainingHunks.isEmpty {
            return head + "\n…（此文件其余 Diff 已省略）"
        }
        return head + "\n…（此文件其余变更位置概览）：\n" + remainingHunks.joined(separator: "\n")
    }

    private func readRepositoryCommitRules() -> String? {
        let candidates = [
            ".vein-commit-rules",
            ".qoder/rules/commit.md",
            ".qoder/rules/git-commit.md"
        ]
        for rel in candidates {
            let url = rootURL.appendingPathComponent(rel)
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return String(trimmed.prefix(1200))
                }
            }
        }
        return nil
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
            let rawLocal = branch.name.split(separator: "/", maxSplits: 1).last.map(String.init) ?? branch.name
            let localName = try Self.validateRefName(rawLocal)
            let remoteRef = try Self.validateRefName(branch.name)
            let res = try await runner.run(["checkout", localName, "--"], in: rootURL, allowFailure: true)
            if res.exitCode != 0 {
                _ = try await runner.run(["checkout", "-b", localName, "--track", remoteRef, "--"], in: rootURL)
            }
        } else {
            let safeName = try Self.validateRefName(branch.name)
            _ = try await runner.run(["checkout", safeName, "--"], in: rootURL)
        }
        invalidateDiffCache()
    }

    func checkoutCommit(hash: String) async throws {
        let safeHash = try Self.validateCommitish(hash)
        _ = try await runner.run(["checkout", "--detach", safeHash], in: rootURL)
        invalidateDiffCache()
    }

    func createBranch(name: String, startPoint: String? = nil, checkout: Bool = true) async throws {
        let safeName = try Self.validateRefName(name)
        var args = checkout ? ["checkout", "-b", safeName] : ["branch", safeName]
        if let startPoint, !startPoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let safeStart = try Self.validateCommitish(startPoint)
            args.append(safeStart)
        }
        _ = try await runner.run(args, in: rootURL)
        invalidateDiffCache()
    }

    func deleteBranch(name: String, force: Bool = false) async throws {
        let safeName = try Self.validateRefName(name)
        _ = try await runner.run(["branch", force ? "-D" : "-d", "--", safeName], in: rootURL)
    }

    func merge(branchName: String) async throws {
        let safeName = try Self.validateRefName(branchName)
        _ = try await runner.run(["merge", safeName], in: rootURL)
        invalidateDiffCache()
    }

    func rebase(onto branchName: String) async throws {
        let safeName = try Self.validateRefName(branchName)
        _ = try await runner.run(["rebase", safeName], in: rootURL)
        invalidateDiffCache()
    }

    /// 无需切换当前分支，直接将非当前本地分支快进更新到其上游远程分支最新提交（等同 Fork 的 Update Branch）。
    func fastForwardUpdateBranch(_ branch: BranchInfo) async throws {
        guard !branch.isRemote else { return }
        if branch.isCurrent {
            try await pull(strategy: .ffOnly)
            return
        }
        let safeBranchName = try Self.validateRefName(branch.name)
        let remoteName: String
        let remoteBranch: String
        if let upstream = branch.upstream,
           let slashIdx = upstream.firstIndex(of: "/") {
            remoteName = try Self.validateRemoteName(String(upstream[..<slashIdx]))
            remoteBranch = try Self.validateRefName(String(upstream[upstream.index(after: slashIdx)...]))
        } else {
            remoteName = "origin"
            remoteBranch = safeBranchName
        }
        _ = try await runner.run(["fetch", remoteName, "\(remoteBranch):\(safeBranchName)"], in: rootURL)
        invalidateDiffCache()
    }

    /// 将源分支并入指定目标分支（支持更新并入、直接并入、合并后推送以及合并完成后自动切回原分支）。
    func mergeBranch(
        source: BranchInfo,
        into target: BranchInfo,
        updateTargetFirst: Bool,
        pushTargetAfter: Bool,
        returnToOriginalBranch: Bool,
        originalBranchName: String?,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        guard !target.isRemote else {
            throw GitError.commandFailed(command: "merge", exitCode: 1, stderr: "目标分支必须是本地分支")
        }

        var effectiveSource = source
        var effectiveTarget = target

        if updateTargetFirst {
            onProgress?("正在获取远程更新…")
            _ = try? await runner.run(["fetch", "--all", "--prune"], in: rootURL, allowFailure: true)

            // Fetch 后重新读取最新分支领先/落后状态，避免旧快照导致跳过快进更新
            let freshBranches = (try? await loadBranches()) ?? []
            if let matchedSource = freshBranches.first(where: { $0.fullName == source.fullName || ($0.isRemote == source.isRemote && $0.name == source.name) }) {
                effectiveSource = matchedSource
            }
            if let matchedTarget = freshBranches.first(where: { !$0.isRemote && ($0.fullName == target.fullName || $0.name == target.name) }) {
                effectiveTarget = matchedTarget
            }

            // 更新源分支（仅当落后且未分叉时安全快进；已有本地领先提交时保留本地提交）
            if !effectiveSource.isRemote && effectiveSource.behind > 0 && effectiveSource.ahead == 0 {
                onProgress?("正在快进更新 \(effectiveSource.name)…")
                if effectiveSource.isCurrent {
                    try await pull(strategy: .ffOnly)
                } else {
                    try await fastForwardUpdateBranch(effectiveSource)
                }
            }

            // 在切换分支前先校验并更新目标分支，避免分叉时把工作区停留在目标分支
            if effectiveTarget.upstream != nil && effectiveTarget.behind > 0 {
                if effectiveTarget.ahead > 0 {
                    throw GitError.commandFailed(
                        command: "merge",
                        exitCode: 1,
                        stderr: "目标分支 \(effectiveTarget.name) 与远程存在分叉（↑\(effectiveTarget.ahead) ↓\(effectiveTarget.behind)），无法自动快进更新，请先手动同步或改用「直接并入」"
                    )
                }
                if !effectiveTarget.isCurrent {
                    onProgress?("正在快进更新 \(effectiveTarget.name)…")
                    try await fastForwardUpdateBranch(effectiveTarget)
                }
            }
        }

        let safeSourceName = try Self.validateRefName(effectiveSource.name)
        let safeTargetName = try Self.validateRefName(effectiveTarget.name)
        let safeOriginalName: String? = try originalBranchName.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : try Self.validateRefName(trimmed)
        }

        let switchedToTarget = !effectiveTarget.isCurrent
        if switchedToTarget {
            onProgress?("正在切换到目标分支 \(safeTargetName)…")
            _ = try await runner.run(["checkout", safeTargetName, "--"], in: rootURL)
        }

        func restoreOriginalBranchIfSafe() async {
            guard returnToOriginalBranch,
                  switchedToTarget,
                  let orig = safeOriginalName,
                  orig != safeTargetName else { return }
            // 若当前处于合并冲突态，必须保留在目标分支让冲突解决器处理
            if let gitDir = GitRunner.resolveGitDir(for: rootURL),
               FileManager.default.fileExists(atPath: gitDir.appendingPathComponent("MERGE_HEAD").path) {
                return
            }
            _ = try? await runner.run(["checkout", orig, "--"], in: rootURL, allowFailure: true)
        }

        do {
            if updateTargetFirst && !switchedToTarget && effectiveTarget.upstream != nil && effectiveTarget.behind > 0 {
                onProgress?("正在快进更新 \(safeTargetName)…")
                try await pull(strategy: .ffOnly)
            }

            // 执行合并；若冲突会直接抛出错误并停留在目标分支供冲突解决器处理
            onProgress?("正在将 \(safeSourceName) 并入 \(safeTargetName)…")
            _ = try await runner.run(["merge", "--no-edit", safeSourceName], in: rootURL)

            var summary = updateTargetFirst
                ? "已更新并将 \(safeSourceName) 并入 \(safeTargetName)"
                : "已将 \(safeSourceName) 并入 \(safeTargetName)"

            if pushTargetAfter {
                onProgress?("正在推送 \(safeTargetName) 到远程…")
                do {
                    try await push(branchName: safeTargetName, hasUpstream: effectiveTarget.upstream != nil, forceWithLease: false)
                    summary += "并已推送"
                } catch let pushError {
                    // P1-5: 合并已在本地成功，推送失败时按原计划切回并明确告知用户本地已合并
                    await restoreOriginalBranchIfSafe()
                    invalidateDiffCache()
                    throw GitError.commandFailed(
                        command: "push",
                        exitCode: 1,
                        stderr: "本地已成功将 \(safeSourceName) 并入 \(safeTargetName)，但推送到远程失败：\(pushError.localizedDescription)"
                    )
                }
            }

            if returnToOriginalBranch,
               switchedToTarget,
               let orig = safeOriginalName,
               orig != safeTargetName {
                onProgress?("正在切回原分支 \(orig)…")
                _ = try await runner.run(["checkout", orig, "--"], in: rootURL)
                summary += "（已切回 \(orig)）"
            }

            invalidateDiffCache()
            return summary
        } catch {
            await restoreOriginalBranchIfSafe()
            invalidateDiffCache()
            throw error
        }
    }

    // MARK: - Worktrees

    func loadWorktrees() async throws -> [WorktreeInfo] {
        let res = try await runner.run(["worktree", "list", "--porcelain"], in: rootURL, allowFailure: true)
        guard res.exitCode == 0 else { return [] }
        let parsed = Self.parseWorktreesPorcelain(res.stdoutString, currentRootPath: GitRunner.canonicalPath(for: rootURL))
        return parsed.map { wt in
            guard !wt.isBare, !wt.isPrunable else { return wt }
            if !GitRunner.isValidRepositoryRoot(wt.url) {
                return WorktreeInfo(
                    path: wt.path,
                    headOID: wt.headOID,
                    branchName: wt.branchName,
                    isBare: wt.isBare,
                    isDetached: wt.isDetached,
                    isMain: wt.isMain,
                    isCurrent: wt.isCurrent,
                    isLocked: wt.isLocked,
                    lockReason: wt.lockReason,
                    isPrunable: true,
                    prunableReason: wt.prunableReason ?? "工作目录或 Git 关联已丢失"
                )
            }
            return wt
        }
    }

    nonisolated static func parseWorktreesPorcelain(_ output: String, currentRootPath: String) -> [WorktreeInfo] {
        let normalizedCurrent = GitRunner.canonicalPath(for: currentRootPath)
        let lines = output.components(separatedBy: .newlines)

        var worktrees: [WorktreeInfo] = []
        var currentPath: String? = nil
        var headOID = ""
        var branchName: String? = nil
        var isBare = false
        var isDetached = false
        var isLocked = false
        var lockReason: String? = nil
        var isPrunable = false
        var prunableReason: String? = nil

        func flushEntry() {
            guard let path = currentPath, !path.isEmpty else { return }
            let canonical = GitRunner.canonicalPath(for: path)
            let isMain = worktrees.isEmpty
            let isCurrent = canonical == normalizedCurrent
            worktrees.append(WorktreeInfo(
                path: path,
                headOID: headOID,
                branchName: branchName,
                isBare: isBare,
                isDetached: isDetached,
                isMain: isMain,
                isCurrent: isCurrent,
                isLocked: isLocked,
                lockReason: lockReason,
                isPrunable: isPrunable,
                prunableReason: prunableReason
            ))
            currentPath = nil
            headOID = ""
            branchName = nil
            isBare = false
            isDetached = false
            isLocked = false
            lockReason = nil
            isPrunable = false
            prunableReason = nil
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.isEmpty {
                flushEntry()
                continue
            }
            if line.hasPrefix("worktree ") {
                flushEntry()
                currentPath = String(line.dropFirst("worktree ".count))
            } else if line.hasPrefix("HEAD ") {
                headOID = String(line.dropFirst("HEAD ".count))
            } else if line.hasPrefix("branch ") {
                let ref = String(line.dropFirst("branch ".count))
                if ref.hasPrefix("refs/heads/") {
                    branchName = String(ref.dropFirst("refs/heads/".count))
                } else {
                    branchName = ref
                }
            } else if line == "bare" {
                isBare = true
            } else if line == "detached" {
                isDetached = true
            } else if line == "locked" {
                isLocked = true
            } else if line.hasPrefix("locked ") {
                isLocked = true
                let reason = String(line.dropFirst("locked ".count)).trimmingCharacters(in: .whitespaces)
                lockReason = reason.isEmpty ? nil : reason
            } else if line == "prunable" {
                isPrunable = true
            } else if line.hasPrefix("prunable ") {
                isPrunable = true
                let reason = String(line.dropFirst("prunable ".count)).trimmingCharacters(in: .whitespaces)
                prunableReason = reason.isEmpty ? nil : reason
            }
        }
        flushEntry()
        return worktrees
    }

    func addWorktree(at destinationURL: URL, mode: WorktreeAddMode) async throws {
        let cleanDest = destinationURL.standardizedFileURL
        let parent = cleanDest.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        var args = ["worktree", "add"]
        switch mode {
        case .newBranch(let name, let startPoint):
            let cleanName = try Self.validateRefName(name)
            args.append(contentsOf: ["-b", cleanName, "--", cleanDest.path])
            if let startPoint, !startPoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let cleanStart = try Self.validateCommitish(startPoint)
                args.append(cleanStart)
            }
        case .existingLocalBranch(let name):
            let cleanName = try Self.validateRefName(name)
            args.append(contentsOf: ["--", cleanDest.path, cleanName])
        case .existingRemoteBranch(let remoteBranch, let localName):
            let cleanLocal = try Self.validateRefName(localName)
            let cleanRemote = try Self.validateRefName(remoteBranch)
            // Check if local branch already exists
            let existsRes = try? await runner.run(["show-ref", "--verify", "--quiet", "refs/heads/\(cleanLocal)"], in: rootURL, allowFailure: true)
            if existsRes?.exitCode == 0 {
                args.append(contentsOf: ["--", cleanDest.path, cleanLocal])
            } else {
                args.append(contentsOf: ["--track", "-b", cleanLocal, "--", cleanDest.path, cleanRemote])
            }
        case .detached(let commitish):
            let cleanRef = commitish.trimmingCharacters(in: .whitespacesAndNewlines)
            args.append(contentsOf: ["--detach", "--", cleanDest.path])
            if !cleanRef.isEmpty {
                args.append(try Self.validateCommitish(cleanRef))
            }
        }

        _ = try await runner.run(args, in: rootURL)
    }

    func removeWorktree(path: String, force: Bool = false) async throws {
        let safePath = URL(fileURLWithPath: path).standardizedFileURL.path
        var args = ["worktree", "remove"]
        if force {
            args.append("--force")
        }
        args.append(contentsOf: ["--", safePath])
        _ = try await runner.run(args, in: rootURL)
    }

    func lockWorktree(path: String, reason: String? = nil) async throws {
        let safePath = URL(fileURLWithPath: path).standardizedFileURL.path
        var args = ["worktree", "lock"]
        if let reason, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args.append(contentsOf: ["--reason", reason.trimmingCharacters(in: .whitespacesAndNewlines)])
        }
        args.append(contentsOf: ["--", safePath])
        _ = try await runner.run(args, in: rootURL)
    }

    func unlockWorktree(path: String) async throws {
        let safePath = URL(fileURLWithPath: path).standardizedFileURL.path
        _ = try await runner.run(["worktree", "unlock", "--", safePath], in: rootURL)
    }

    func moveWorktree(from oldPath: String, to newPath: String) async throws {
        let safeOldPath = URL(fileURLWithPath: oldPath).standardizedFileURL.path
        let newURL = URL(fileURLWithPath: newPath).standardizedFileURL
        let parent = newURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        _ = try await runner.run(["worktree", "move", "--", safeOldPath, newURL.path], in: rootURL)
    }

    func pruneWorktrees() async throws {
        _ = try await runner.run(["worktree", "prune"], in: rootURL)
    }

    nonisolated static func suggestedWorktreeDirectoryName(from refName: String) -> String {
        var cleaned = refName.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("origin/") {
            cleaned = String(cleaned.dropFirst("origin/".count))
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        var result = ""
        var lastWasDash = false
        for scalar in cleaned.unicodeScalars {
            if allowed.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasDash = (scalar == "-")
            } else if !lastWasDash {
                result.append("-")
                lastWasDash = true
            }
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
    }

    nonisolated static func defaultWorktreeBaseDirectory(for mainWorktreeURL: URL) -> (url: URL, usesDotWorktrees: Bool) {
        let dotWorktrees = mainWorktreeURL.appendingPathComponent(".worktrees")
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: dotWorktrees.path, isDirectory: &isDir), isDir.boolValue {
            return (dotWorktrees, true)
        }
        return (mainWorktreeURL.deletingLastPathComponent(), false)
    }

    // MARK: - Submodules

    func loadSubmodules() async throws -> [SubmoduleInfo] {
        let gitmodules = rootURL.appendingPathComponent(".gitmodules")
        guard FileManager.default.fileExists(atPath: gitmodules.path) else { return [] }
        let res = try await runner.run(["submodule", "status"], in: rootURL, allowFailure: true)
        guard res.exitCode == 0 else { return [] }
        var items: [SubmoduleInfo] = []
        for rawLine in res.stdoutString.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            guard line.count > 2 else { continue }
            let statusChar = line.first ?? " "
            let rest = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            let parts = rest.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0].prefix(7))
            let path = String(parts[1])
            let desc = parts.count >= 3 ? String(parts[2]).trimmingCharacters(in: CharacterSet(charactersIn: "()")) : ""
            items.append(SubmoduleInfo(path: path, commitHash: hash, statusChar: statusChar, describe: desc))
        }
        return items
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
            let safeBranch = try Self.validateRefName(branchName)
            args.append(contentsOf: ["-u", "origin", safeBranch])
        }
        _ = try await runner.run(args, in: rootURL)
    }

    /// 无需切换当前分支，直接推送指定本地分支到远程。
    func pushLocalBranch(_ branch: BranchInfo, forceWithLease: Bool = false) async throws {
        guard !branch.isRemote else { return }
        if branch.isCurrent {
            try await push(branchName: branch.name, hasUpstream: branch.upstream != nil, forceWithLease: forceWithLease)
            return
        }
        let safeBranch = try Self.validateRefName(branch.name)
        var args = ["push"]
        if forceWithLease {
            args.append("--force-with-lease")
        }
        if let upstream = branch.upstream, let slashIdx = upstream.firstIndex(of: "/") {
            let remoteName = try Self.validateRemoteName(String(upstream[..<slashIdx]))
            let remoteBranch = try Self.validateRefName(String(upstream[upstream.index(after: slashIdx)...]))
            args.append(contentsOf: [remoteName, "\(safeBranch):\(remoteBranch)"])
        } else {
            args.append(contentsOf: ["-u", "origin", safeBranch])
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

    func removeConflictedFile(path: String) async throws {
        _ = try await runner.run(["rm", "-f", "--", path], in: rootURL)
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
        let cleanName = try Self.validateRefName(name)
        let safeTarget = try Self.validateCommitish(target)
        let cleanMsg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var args = ["tag"]
        if !cleanMsg.isEmpty {
            args.append(contentsOf: ["-a", "-m", cleanMsg, "--", cleanName, safeTarget])
        } else {
            args.append(contentsOf: ["--", cleanName, safeTarget])
        }
        _ = try await runner.run(args, in: rootURL)
        if pushToOrigin {
            _ = try await runner.run(["push", "origin", "refs/tags/\(cleanName)"], in: rootURL)
        }
    }

    func pushTag(name: String) async throws {
        let safeName = try Self.validateRefName(name)
        _ = try await runner.run(["push", "origin", "refs/tags/\(safeName)"], in: rootURL)
    }

    func deleteTag(name: String) async throws {
        let safeName = try Self.validateRefName(name)
        _ = try await runner.run(["tag", "-d", "--", safeName], in: rootURL)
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
        let safeRef = try Self.validateCommitish(ref)
        _ = try await runner.run(["stash", "pop", safeRef], in: rootURL)
        invalidateDiffCache()
    }

    func stashApply(ref: String) async throws {
        let safeRef = try Self.validateCommitish(ref)
        _ = try await runner.run(["stash", "apply", safeRef], in: rootURL)
        invalidateDiffCache()
    }

    func stashDrop(ref: String) async throws {
        let safeRef = try Self.validateCommitish(ref)
        _ = try await runner.run(["stash", "drop", safeRef], in: rootURL)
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
        let res = try await runner.run(args, in: rootURL, allowFailure: true, maxStdoutBytes: 4 * 1024 * 1024)
        if res.stdoutTruncated {
            return DiffFile(
                path: file.path,
                oldPath: file.oldPath,
                isStaged: false,
                isBinary: false,
                isTooLarge: true,
                totalAdditions: file.additions,
                totalDeletions: file.deletions,
                headerLines: [],
                hunks: [],
                fileExtension: (file.path as NSString).pathExtension.lowercased()
            )
        }
        return DiffParser.parse(
            rawDiff: res.stdoutString,
            path: file.path,
            oldPath: file.oldPath,
            isStaged: false
        )
    }

    // MARK: - Commit Actions

    func cherryPick(hash: String) async throws {
        let safeHash = try Self.validateCommitish(hash)
        _ = try await runner.run(["cherry-pick", safeHash], in: rootURL)
        invalidateDiffCache()
    }

    func revert(hash: String) async throws {
        let safeHash = try Self.validateCommitish(hash)
        _ = try await runner.run(["revert", "--no-edit", safeHash], in: rootURL)
        invalidateDiffCache()
    }

    func reset(to hash: String, mode: ResetMode) async throws {
        let safeHash = try Self.validateCommitish(hash)
        _ = try await runner.run(["reset", mode.gitFlag, safeHash], in: rootURL)
        invalidateDiffCache()
    }

    static func initRepository(at url: URL) async throws {
        _ = try await GitRunner.shared.run(["init"], in: url)
    }

    static func cloneRepository(from remoteURL: String, into destinationURL: URL) async throws {
        let cleanRemote = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanRemote.isEmpty, !cleanRemote.hasPrefix("-") else {
            throw GitError.invalidReference(remoteURL)
        }
        let parent = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        _ = try await GitRunner.shared.run(
            ["clone", "--", cleanRemote, destinationURL.path],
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
