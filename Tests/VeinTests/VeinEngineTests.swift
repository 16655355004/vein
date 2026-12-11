import XCTest
@testable import Vein

final class VeinEngineTests: XCTestCase {
    func testDiffParserIntraLineAndHunkPatch() {
        let raw = """
        diff --git a/Hello.swift b/Hello.swift
        index 1111111..2222222 100644
        --- a/Hello.swift
        +++ b/Hello.swift
        @@ -1,4 +1,5 @@ struct Greeter
         let greeting = "Hello"
        -let name = "World"
        +let name = "Vein"
        +let fast = true
         print(greeting, name)
        """

        let diff = DiffParser.parse(rawDiff: raw, path: "Hello.swift", oldPath: nil, isStaged: false)
        XCTAssertEqual(diff.hunks.count, 1)
        XCTAssertEqual(diff.totalAdditions, 2)
        XCTAssertEqual(diff.totalDeletions, 1)

        let hunk = diff.hunks[0]
        XCTAssertEqual(hunk.contextHeading, "struct Greeter")
        XCTAssertEqual(hunk.lines.count, 5)

        // Intra-line diff should pinpoint "World" vs "Vein"
        let delLine = hunk.lines[1]
        let addLine = hunk.lines[2]
        XCTAssertEqual(delLine.kind, .deletion)
        XCTAssertEqual(addLine.kind, .addition)
        XCTAssertFalse(delLine.intraLineRanges.isEmpty)
        XCTAssertFalse(addLine.intraLineRanges.isEmpty)

        // Surgical line-level patch staging only the second addition (`let fast = true`)
        let secondAddID = hunk.lines[3].id
        let partialPatch = DiffParser.buildLineSelectionPatch(
            file: diff,
            hunk: hunk,
            selectedLineIDs: [secondAddID],
            reverse: false
        )
        XCTAssertNotNil(partialPatch)
        XCTAssertTrue(partialPatch!.contains("+let fast = true"))
        XCTAssertFalse(partialPatch!.contains("+let name = \"Vein\""))
        XCTAssertTrue(partialPatch!.contains(" let name = \"World\""))
    }

    func testGraphLayoutEngineMergeAndBranches() {
        let now = Date()
        let commits = [
            CommitSummary(hash: "c4", shortHash: "c4", parents: ["c3", "c2"], authorName: "A", authorEmail: "a@b", timestamp: now, relativeDate: "1m", subject: "Merge", refs: []),
            CommitSummary(hash: "c3", shortHash: "c3", parents: ["c1"], authorName: "A", authorEmail: "a@b", timestamp: now, relativeDate: "2m", subject: "Main", refs: []),
            CommitSummary(hash: "c2", shortHash: "c2", parents: ["c1"], authorName: "B", authorEmail: "b@b", timestamp: now, relativeDate: "3m", subject: "Feat", refs: []),
            CommitSummary(hash: "c1", shortHash: "c1", parents: [], authorName: "A", authorEmail: "a@b", timestamp: now, relativeDate: "4m", subject: "Init", refs: [])
        ]

        let layout = GraphLayoutEngine.computeLayout(for: commits)
        XCTAssertEqual(layout.count, 4)
        XCTAssertTrue(layout[0].isMerge)
        XCTAssertEqual(layout[0].outgoingEdges.count, 2)
        // c2 converges smoothly into c1's lane (column 1 -> column 0)
        XCTAssertEqual(layout[2].column, 1)
        XCTAssertEqual(layout[2].outgoingEdges.first?.toColumn, 0)
        XCTAssertEqual(layout[3].column, 0)
        XCTAssertEqual(layout[3].incomingEdges.count, 1)
    }

    func testLiveGitRepositoryEndToEnd() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("vein-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try await GitRepository.initRepository(at: tmpDir)
        _ = try await GitRunner.shared.run(["config", "user.name", "Vein Tester"], in: tmpDir)
        _ = try await GitRunner.shared.run(["config", "user.email", "test@vein.app"], in: tmpDir)

        let fileURL = tmpDir.appendingPathComponent("app.swift")
        try "let a = 1\nlet b = 2\nlet c = 3\n".write(to: fileURL, atomically: true, encoding: .utf8)

        let repo = GitRepository(rootURL: tmpDir)
        let status1 = try await repo.loadStatus()
        XCTAssertEqual(status1.unstaged.count, 1)
        XCTAssertEqual(status1.unstaged[0].kind, .untracked)

        try await repo.stageAll()
        try await repo.commit(message: "Initial commit", amend: false)

        // Modify two lines, stage only one via surgical line patch!
        try "let a = 10\nlet b = 2\nlet c = 30\n".write(to: fileURL, atomically: true, encoding: .utf8)
        let status2 = try await repo.loadStatus()
        XCTAssertEqual(status2.unstaged.count, 1)

        let diff = try await repo.loadWorkingDiff(for: status2.unstaged[0])
        XCTAssertEqual(diff.hunks.count, 1)
        let hunk = diff.hunks[0]
        let firstDelAndAdd = Set(hunk.lines.prefix(2).map(\.id))
        let patch = DiffParser.buildLineSelectionPatch(file: diff, hunk: hunk, selectedLineIDs: firstDelAndAdd, reverse: false)!
        try await repo.applyPatch(patch, cached: true, reverse: false)

        let status3 = try await repo.loadStatus()
        XCTAssertEqual(status3.staged.count, 1)
        XCTAssertEqual(status3.unstaged.count, 1)

        let commits = try await repo.loadCommits(limit: 10)
        XCTAssertEqual(commits.count, 1)
        XCTAssertEqual(commits[0].subject, "Initial commit")
    }

    func testUpdaterVersionAndSecurityChecks() throws {
        XCTAssertTrue(AppUpdaterService.isVersion("v1.0.1", newerThan: "1.0.0"))
        XCTAssertTrue(AppUpdaterService.isVersion("1.2.0", newerThan: "1.1.9"))
        XCTAssertFalse(AppUpdaterService.isVersion("1.0.0", newerThan: "1.0.0"))
        XCTAssertFalse(AppUpdaterService.isVersion("0.9.9", newerThan: "1.0.0"))

        let trustedZip = URL(string: "https://github.com/16655355004/vein/releases/download/v1.0.0/Vein-1.0.0.zip")!
        let trustedCDN = URL(string: "https://objects.githubusercontent.com/github-production-release-asset/123")!
        let untrustedRepo = URL(string: "https://github.com/evil/vein/releases/download/v1.0.0/Vein-1.0.0.zip")!
        let untrustedHTTP = URL(string: "http://github.com/16655355004/vein/releases/download/v1.0.0/Vein-1.0.0.zip")!

        XCTAssertTrue(AppUpdaterService.isTrustedGitHubReleaseURL(trustedZip))
        XCTAssertTrue(AppUpdaterService.isTrustedGitHubReleaseURL(trustedCDN))
        XCTAssertFalse(AppUpdaterService.isTrustedGitHubReleaseURL(untrustedRepo))
        XCTAssertFalse(AppUpdaterService.isTrustedGitHubReleaseURL(untrustedHTTP))

        // Verify SHA-256 computation
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vein-sha-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let sha = try AppUpdaterService.computeFileSHA256(at: tmp)
        XCTAssertEqual(sha, "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }

    func testAIConfigEndpointNormalizationAndCleaning() {
        XCTAssertEqual(
            AIConfig.normalizeCompletionsURL("https://api.deepseek.com")?.absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
        XCTAssertEqual(
            AIConfig.normalizeCompletionsURL("https://api.deepseek.com/v1/")?.absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
        XCTAssertEqual(
            AIConfig.normalizeCompletionsURL("https://x.com/v1/chat/completions")?.absoluteString,
            "https://x.com/v1/chat/completions"
        )
        XCTAssertNotNil(AIConfig.normalizeCompletionsURL("http://localhost:11434/v1"))
        XCTAssertNil(AIConfig.normalizeCompletionsURL("http://evil.com/v1"))
        XCTAssertNil(AIConfig.normalizeCompletionsURL(""))

        XCTAssertFalse(AIConfig(baseURL: AIConfig.defaultBaseURL, model: "deepseek-chat", apiKey: "").isConfigured)
        XCTAssertTrue(AIConfig(baseURL: AIConfig.defaultBaseURL, model: "deepseek-chat", apiKey: "sk-x").isConfigured)
        XCTAssertTrue(AIConfig(baseURL: "http://localhost:11434/v1", model: "qwen", apiKey: "").isConfigured)

        XCTAssertEqual(
            AICommitService.cleanGeneratedMessage("```\nfeat: 新增功能\n```"),
            "feat: 新增功能"
        )
        XCTAssertEqual(
            AICommitService.cleanGeneratedMessage("\"fix: 修复问题\""),
            "fix: 修复问题"
        )
    }

    func testCommitDiffSummaryFiltersLockFiles() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("vein-ai-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try await GitRepository.initRepository(at: tmpDir)
        _ = try await GitRunner.shared.run(["config", "user.name", "T"], in: tmpDir)
        _ = try await GitRunner.shared.run(["config", "user.email", "t@v.app"], in: tmpDir)
        try "a\n".write(to: tmpDir.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
        try "{}\n".write(to: tmpDir.appendingPathComponent("package-lock.json"), atomically: true, encoding: .utf8)

        let repo = GitRepository(rootURL: tmpDir)
        try await repo.stageAll()
        try await repo.commit(message: "init", amend: false)

        try "a\nb\n".write(to: tmpDir.appendingPathComponent("main.swift"), atomically: true, encoding: .utf8)
        try "{\"x\":1}\n".write(to: tmpDir.appendingPathComponent("package-lock.json"), atomically: true, encoding: .utf8)
        try await repo.stageAll()

        let status = try await repo.loadStatus()
        let ctx = await repo.loadCommitDiffSummary(staged: status.staged, unstaged: status.unstaged)
        XCTAssertTrue(ctx.contains("main.swift"))
        XCTAssertTrue(ctx.contains("+b"))
        XCTAssertFalse(ctx.contains("\"x\":1"))
    }
}
