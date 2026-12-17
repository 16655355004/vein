---
title: "Vein v1.5.3 阶段4专家评审报告（用户体验全维度 + 性能/安全/边界专项）"
date: "2026-12-16"
stage: "阶段4"
mode: "标准全量评审"
target_ref: "main @ 24ed339 (v1.5.3)"
verdict: "有条件发布（三批代码整改已合入工作区并通过编译，待宿主机 swift test 与 UI 抽验后闭环）"
counts: { p0: 6, p1: 6, p2: 4, deferred: 3 }
previous_review: ""
status: "In Progress"
---

# Vein v1.5.3 专家评审报告（用户体验全维度 + 性能/安全/边界专项）

## 0. 评审基线与组局清单

### 评审元信息
- **评审日期**：2026-12-16
- **评审模式**：标准全量评审（双专项深审：1. 用户使用体验感/视觉感/适用感/实用感；2. 性能/安全/边界问题）
- **激活阶段**：阶段 4：完工与发布评审（Pre-Launch / Go-No-Go，针对现网 v1.5.3 版本的深度体检与门禁复核）
- **评审对象**：`Vein`（分支 `main`，Commit `24ed339`，版本 `1.5.3`）
- **项目画像与体量校准**：面向 macOS 15+ 的零第三方依赖纯原生中文 Git 客户端（Swift 5 模式 / AppKit + SwiftUI + CoreGraphics + FSEvents + CryptoKit，安装包约 3 MB）；体量定性为 **个人/开源原生桌面工具**（所有整改方案必须贴合零外部依赖、单人可维护的工程边界，拒绝重型 C 库绑定或过度架构）。
- **专项模块状态**：【财务领域专项加审模块】**未激活**（不涉及资金、账务、凭证或税务逻辑）。

### 材料来源与事实基线
- **已核实事实**：
  1. 完整审查了 `Sources/Vein/App/`（`VeinApp.swift`、`WorkspaceManager.swift`、`AppState.swift`）、`Sources/Vein/Engine/`（`GitRunner.swift`、`GitRepository.swift`、`FileWatcher.swift`、`DiffParser.swift`、`ConflictParser.swift`、`SyntaxHighlighter.swift`、`AICommitService.swift`、`AppUpdaterService.swift`）、`Sources/Vein/UI/`（`MainView.swift`、`Theme.swift`、`ChangesView.swift`、`HistoryView.swift`、`RepoSidebarView.swift`、`NativeDiffView.swift`、`NativeCommitGraphView.swift`、`ConflictResolverView.swift`、`CommandPaletteView.swift`）及 `scripts/build-app.sh`。
  2. 仓库内尚无 `docs/reviews/` 历史评审文档，本次为首次全量专家评审基线。
  3. 当前构建脚本 `scripts/build-app.sh` 在无 Apple 开发者证书时自动降级为 ad-hoc 签名（`codesign --sign -`）。
  4. 应用采用多标签页保活架构（`WorkspaceManager`），每个标签页独立持有 `AppState`、`GitRepository` 与 `FileWatcher`。
- **显式工程假设**：
  1. 目标用户既包含中小仓库的个人开发者，也包含同时打开 3~8 个业务仓库（含单仓数万文件/长行前端代码/Worktree 并行开发）的重度 macOS 工程师。
  2. 部分开源用户通过 GitHub Releases 下载的是 ad-hoc 签名版本而非公证后的 Developer ID 版本。

### 参会专家名单（7 席，不含主持人）
- **领衔把关专家（2 席）**：
  1. **资深产品与体验专家（UX/UI + 高级产品经理）** — 领衔议题一：深挖用户全操作动线、视觉感、适用感与实用感。
  2. **资深安全工程师** — 领衔议题二安全红线：排查命令注入、数据破坏、AI 隐私泄露与更新链信任边界。
- **常驻核心席（3 席）**：
  3. **资深解决方案架构师** — 模块边界、并发架构与反过度设计把关。
  4. **资深研发与性能专家** — FSEvents、子进程调度、Diff/图谱渲染与内存瓶颈实测推演。
  5. **资深 QA / 边界测试专家** — 异常路径、脏工作区、极限文件、冲突死角与验收闭环（DoD）。
- **动态召唤特邀专家（2 席）**：
  6. **平台底层与端侧分发专家** — 填补 macOS 原生 AppKit/SwiftUI 混排、Keychain 与签名更新、AppleScript 沙盒交互盲区。
  7. **AI 系统与评测专家** — 填补内置 AI Commit / AI Code Review 的 Prompt 注入、敏感凭据防外泄与上下文预算分配盲区。

---

## 一、核心争议交锋实录

### 争议议题 1：极简美学与 120Hz 原生绘制，是否牺牲了开发者最基础的“看代码、拷代码、键盘切文件”？
- **资深产品与体验专家（UX/UI）**：界面第一眼的视觉感（曜石黑/雪花白双主题、克制的发丝分割线、无冗余 Chrome）确实做得干净，但深度用 10 分钟就会撞墙。看 `NativeDiffView.swift`（第 38~42 行及第 477 行）：`tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle` 把列宽死锁在可视区宽度，`attributedCode.draw(at:)` 超出右边界直接被裁切。分栏模式下每半屏只有几百 pt，稍微长一点的 Swift/TS 代码行根本看不到尾巴，横向滚动条形同虚设！更离谱的是，Diff 里的代码既**不能划词选中**，也**没有右键复制行/复制块**，也**没有 `⌘F` 差异内搜索**——用户看历史提交想拷一行代码，还得切去外部编辑器。
- **资深研发与性能专家**：当初用直接 CoreGraphics `draw(_:)` 是为了保证 120Hz 虚拟化滚动零卡顿，如果把每行换成 `NSTextView` 内存和排版开销会飙升。
- **资深产品与体验专家（PM）**：性能是手段不是目的！一个 Git 客户端不能横向看长行、不能复制 Diff 代码，就像法拉利没有方向盘。同样的问题出现在“键盘优先”的承诺上：`NativeCommitGraphView.swift` 设了 `selectionHighlightStyle = .none` 只靠 `mouseDown` 回调，`ChangesView.swift` 用 SwiftUI `LazyVStack` + `onTapGesture`，结果用户按 `↑`/`↓` 方向键既不能在变更文件间切换，也不能在提交历史间步进，连 `Space` 暂存当前文件都做不到。
- **平台底层与端侧分发专家**：AppKit 根本不需要放弃 CoreGraphics 绘制就能同时拿满性能和体验：计算当前 Diff 最大行宽并动态设置 `NSTableColumn.width` 即可解锁原生水平滚动（分栏模式可提供“自动折行”开关或独立水平偏移）；选中行后支持 `⌘C` 复制选中行纯文本 + 右键“复制此行/复制此块”；`NSTableView` 启用标准 `selectedRow` 配合 `tableViewSelectionDidChange` 即可原生获得 `↑`/`↓` 键盘导航，零性能损耗。

**【主持人收敛结论】**
Diff 不可横向阅读、不可复制代码直接击穿核心“实用感”，定级 **P0-4**（必须补齐长行横向滚动/折行开关与行/块复制能力）；文件列表与提交图谱缺失键盘 `↑`/`↓` 导航与 `Space` 暂存定级 **P1-2**；全局字号缩放（`veinFontScale`）在顶栏/标签栏/Hunk 按钮上的适配断层归入 **P2-1**。坚决否决引入重型文本编辑器框架，维持 AppKit CoreGraphics 轻量路线。

---

### 争议议题 2：“一键爽快操作” vs. “不可逆数据破坏红线”
- **资深安全工程师**：我直接拉响红线警报。代码里有四处高危破坏性操作**完全没有二次确认**，单次误点即可永久销毁用户工作成果：
  1. `AppState.swift:521` `discardHunk(_:)` 直接执行 `git apply --reverse`，比文件级放弃（有 `confirmationDialog`）还危险，因为 `NativeDiffView` 里“放弃”按钮就紧挨着“暂存此块”；
  2. `RepoSidebarView.swift:700` `强制删除分支 (-D)`、`740` `删除本地标签`、`770` `删除贮藏 (Drop)` 均在右键菜单里一点即删；
  3. `ConflictResolverView.swift:66` `RepoOperationBanner` 的“中止”按钮直接跑 `git rebase --abort` / `git merge --abort`，用户辛辛苦苦解了半小时冲突，手滑点错全军覆没；
  4. `ConflictResolverView.swift:283` 冲突块点击“采用当前/传入/保留双方”立刻 `writeWorkingFile` 落盘覆盖原文件，没有 `⌘Z` 撤销，也没有“已解决历史回退”。
- **资深产品与体验专家（UX）**：右键菜单里的 `role: .destructive` 只是标红文字，在 macOS 上不会自动弹确认框。而且我发现 `RepoSidebarView.swift:646` 侧栏右键的“并入指定分支 -> 直接并入/更新并入”绕过了 `MergeIntoBranchSheet` 里的脏工作区提醒，如果用户当前分支有未提交改动，快捷并入直接尝试 `git checkout <target>`，一旦没冲突切过去了再 `git merge` 撞冲突，用户的未提交改动就会跟另一个分支的冲突标记搅成一锅粥！
- **资深 QA / 边界测试专家**：我再补一刀：`ConflictResolverView` 对**二进制冲突**和**删改冲突（modify/delete）**是完全失效的。`GitRepository.swift:928` `readConflictDocument` 遇到二进制（含 NUL 字节）或本地被删除的文件直接返回 `nil`，然后 `ChangesView.swift:456` 跌落到普通 Diff，显示“二进制文件已变更”或“无文本差异”，连“采用当前版本 (Ours) / 采用传入版本 (Theirs)”按钮都消失了！而且 `ConflictParser` 明明解析了 diff3 的 `baseLines`，`ConflictBlockCard` 却压根没渲染它。

**【主持人收敛结论】**
4 处无确认不可逆操作直接触犯通用高危红线二，全部定级 **P0-3**，必须统一接入确认弹窗（`confirmationDialog`）；冲突解决器的撤销栈、diff3 基准展示及二进制/删改冲突兜底出口定级 **P1-4**；侧栏快捷并入与 `mergeBranch` 的脏工作区前置守卫及“合并成功但推送失败”的状态提示定级 **P1-5**。

---

### 争议议题 3：多标签页保活 + FSEvents 实时监听，在大仓与高频保存下会不会反向拖垮性能？
- **资深研发与性能专家**：`README.md` 主打“极致性能”，但代码里有三个隐蔽的性能炸弹和一处直接闪退 Bug：
  1. **存盘风暴**：`AppState.swift:255` 的 `FileWatcher` 回调无条件调用 `refreshAll(includeCommits: true, silent: true)`。开发者在 IDE 里每按一次 `⌘S`，0.14 秒后 Vein 就会并发拉起 7+ 个 Git 子进程（`status` + 2×`numstat` + `branches` + `worktrees` + `stashes` + `tags` + `submodules`），**紧接着重跑 `git log -n 601 --topo-order --all` 并全量重算 `GraphLayoutEngine`**！而且多标签页模式下，所有后台标签页的 `FileWatcher` 全部常驻运行；
  2. **进程泄漏与 SIGPIPE 闪退**：`GitRunner.swift:127` 的 `onCancel: {}` 是空的！快速切换文件、取消克隆或关闭标签页时，底层 `git` 子进程根本不会被 `terminate()`，且全程没有超时控制（SSH 卡死会永久挂死整个同步锁 `isSyncing`）。更致命的是第 102 行 `writeHandle.write(stdinData)` 用的是已废弃的 ObjC `FileHandle.write(_:)`，当 `git apply` 因 patch 异常提前退出关闭 stdin 管道时，会抛出未捕获的 `NSException` / 触发 `SIGPIPE` 直接崩掉整个 App！
  3. **大仓与大文件内存峰值**：`GitRepository.swift:41` 使用 `--untracked-files=all`，一旦用户不小心新建了未忽略的 `node_modules` 或数据目录，递归展开几万个文件会直接卡死主线程渲染；`DiffParser.swift:12` 虽然设了 `8,000` 行截断，但 `GitRunner` 已经把几十 MB 的原始 Diff 全量读进内存并转成 `String` 和行数组后才丢弃，白白吃爆内存，且用户连“强制查看前 500 行”的选项都没有。
- **资深解决方案架构师**：这里要按“个人开源工具”体量做精准手术，绝不建议去重写 `libgit2`。只要把 FSEvents 区分“工作区文件变更（只刷 `status`）”和“`.git/refs` / `HEAD` 变更（才刷分支与提交图谱）”，并对非激活标签页做“脏标记（dirty flag）+ 切回时懒刷新”，就能砍掉 85% 以上的无效子进程开销。

**【主持人收敛结论】**
`GitRunner` 取消不杀进程、无超时及 `FileHandle.write` 闪退风险定级 **P0-5**；FSEvents 细粒度刷新 + 后台标签页懒刷新定级 **P1-1**；`--untracked-files` 保护与大 Diff 字节上限前置截断定级 **P1-3**；`FileWatcher` 跨线程 `debounceWorkItem` 竞态与忽略目录补全归入 **P2-4**；引入 `libgit2` 归入 **暂缓项 DEF-1**。

---

### 争议议题 4：原生零依赖背后的隐蔽安全面——AppleScript 注入、Git Flag 注入、AI 隐私泄露与更新校验
- **资深安全工程师**：逐行审计后发现三类实质性安全漏洞，前两类直接命中红线一：
  1. **AppleScript 命令注入（P0）**：`AppState.swift:1170` `openInTerminal()` 直接把 `repo.path` 字符串拼进 `NSAppleScript`（`do script "cd " & quoted form of "\(repo.path)"`），完全没做引号和反斜杠转义（同文件 781 行 `openWorktreeInTerminal` 转义了，但这里漏了）。只要恶意仓库目录名包含双引号 `"`，点击“在终端中打开”即可执行任意 AppleScript/Shell 命令！其实 macOS 直接用 `NSWorkspace` 或 `/usr/bin/open -a Terminal <path>` 根本不需要 AppleScript，还免去 Automation 权限弹窗。
  2. **Git 参数注入（P0）**：`GitRepository.swift` 中 `checkout`、`createBranch`、`deleteBranch`、`merge`、`rebase`、`push`、`removeWorktree` 等十余处直接把分支名/路径拼进 `arguments` 而未加 `--`（或 `refs/heads/` 前缀校验）。当拉取到恶意命名的远程分支（如 `-u...` 或 `--upload-pack=...`）或恶意路径时存在参数注入风险。
  3. **更新链边界（P1）**：`AppUpdaterService.swift:448` 当当前应用是 ad-hoc 签名时，`readSigningTeamID` 返回 `nil`，导致 Team ID 校验静默跳过；`apply_update.sh` 仅等旧进程退出 10 秒就强行 `mv` 替换 `.app` 包；另外 `URLSession` 默认跟随重定向未二次校验跳转后的 Host。
- **AI 系统与评测专家**：AI 模块还有两个严重盲区：
  1. **敏感信息裸奔外发**：`GitRepository.swift:515` `loadCommitDiffSummary()` 会把工作区/暂存区以及最多 12 个未跟踪新增文件直接打包发给 DeepSeek/OpenAI 等云端接口——如果开发者刚新建了 `.env`、私钥 `.pem` 或在代码里临时写了 `sk-...` / 数据库密码，按一次 `⌥⌘G` 就直接泄露给第三方大模型了！
  2. **仓库规则 Prompt 注入**：同方法第 609 行会自动读取仓库根目录的 `.vein-commit-rules`、`.qoder/rules/commit.md` 并直接拼接到 System/User Prompt 中。Clone 外部开源仓库时，攻击者可在规则文件里植入恶意指令劫持 AI 审查结果或诱导生成恶意提交说明。
  3. **串行性能隐患**：`loadCommitDiffSummary()` 在循环里对最多 40 个文件**串行**执行 `git diff`，多文件提交时触发 AI 生成会有明显首字延迟。
- **平台底层与端侧分发专家**：补充一个端侧体验痛点：`AICommitService.swift` 把 API Key 存在 macOS 传统 Keychain，但 `scripts/build-app.sh` 无证书时走 ad-hoc 签名。每次 Vein 自动更新后二进制 CDHash 变化，macOS Keychain 都会把新版当成陌生程序，反复弹窗让用户输入开机密码授权访问 API Key，用户会非常崩溃。

**【主持人收敛结论】**
`openInTerminal()` AppleScript 注入定级 **P0-1**；Git 命令缺 `--` 参数注入定级 **P0-2**；AI Diff 敏感信息未脱敏外发与仓库规则 Prompt 注入定级 **P0-6**；自动更新器签名校验/替换脚本边界与 ad-hoc Keychain 授权问题定级 **P1-6**。

---

## 二、当前阶段专项体检

### 模块 A：用户体验四维深度体检（核心议题一）

| 体验维度 | 现状亮点（已验证） | 致命硬伤与高频痛点（带代码锚点） |
| :--- | :--- | :--- |
| **体验感（交互流畅度与防误触）** | 具备同步动态微动画（`OperationAnimations.swift`）、多标签独立状态保活、拖拽多仓打开、FSEvents 自动刷新。 | 1. **防误触缺失（P0-3）**：放弃 Hunk、强删分支 `-D`、删标签、删贮藏、中止合并/变基均无确认框。<br>2. **无撤销感**：冲突块点击解决直接写盘，不支持 `⌘Z` 撤销（P1-4）。<br>3. **状态错位**：`mergeBranch` 合并成功但推送失败时静默切回原分支，Toast 仅报推送错误，用户误以为合并回滚（P1-5）。 |
| **视觉感（美学、层级与缩放一致性）** | 曜石黑/雪花白双色阶克制耐看，CoreGraphics 抗锯齿贝塞尔图谱与词级高亮质感极佳，更新胶囊零噪音设计优秀。 | 1. **长行视觉截断（P0-4）**：`NativeDiffView` 分栏模式下代码超过 ~60 字符即被硬切，无横向滚动也无折行提示。<br>2. **字号缩放断层（P2-1）**：开启 130%~145% 大字号时，顶栏（44pt）、标签栏（30pt）、提交输入框（66/148pt）及 Hunk 按钮（21pt）未同步缩放，出现局部拥挤或比例失调。 |
| **适用感（键鼠习惯与场景贴合度）** | `⌘K` 命令面板覆盖面广、支持中文拼音/关键词前缀优先；不切分支更新落后分支与 Worktree 联动非常贴合真实多分支开发。 | 1. **键盘流断链（P1-2）**：文件变更列表与提交历史图谱均不支持 `↑`/`↓` 方向键切换选中项，也不支持 `Space` 快捷暂存。<br>2. **搜索反直觉（P2-3）**：历史搜索 `--grep` 默认走正则，搜 `[fix]`、`foo()` 等常见提交标题会匹配失败或行为异常。 |
| **实用感（核心工作流闭环能力）** | 覆盖暂存/Hunk/行级暂存、Stash 预览、Tag 管理、Worktree 全生命周期、AI 流式 Commit 与预审查。 | 1. **Diff 只看不给用（P0-4）**：无法在 Diff 中选中/复制代码，无法 `⌘F` 搜差异内容。<br>2. **冲突死角（P1-4）**：二进制冲突与删改冲突跌落为空占位视图，无“采用 Ours/Theirs”按钮；未显示 diff3 `base` 内容。<br>3. **暂存新文件放弃报错**：`GitRepository.swift:461` `discard(file:)` 对已暂存的新增文件执行 `git restore --staged --worktree` 会因 HEAD 不存在该文件而失败。 |

### 模块 B：性能、安全与边界专项体检（核心议题二）

- **性能与并发**：
  - `AppState.swift:255` FSEvents 回调无区分触发全量 `refreshAll(includeCommits: true)`，高频保存时反复跑 `git log --all` + `GraphLayoutEngine`（P1-1）。
  - `GitRunner.swift:72` 每次执行命令在全局并发队列派发 3~4 个阻塞线程，缺乏并发度限制（Semaphore/TaskGroup 上限），多标签同时刷新有 GCD 线程池耗尽风险（并入 P0-5/P1-1 治理）。
  - `GitRepository.swift:562` AI Diff 采集对最多 40 个文件串行调用 `git diff`，建议改为单次 `git diff` 拆解或限流并发（并入 P0-6/P1-3 优化）。
- **安全与隐私**：
  - `AppState.swift:1170` `openInTerminal()` 未转义 AppleScript 字符串构成命令注入（P0-1）。
  - `GitRepository.swift` 多处分支/路径参数未加 `--` 存在 Flag 注入（P0-2）。
  - `GitRepository.swift:515` AI 上下文无敏感文件过滤与密钥正则脱敏，且自动加载不可信仓库规则文件构成 Prompt 注入（P0-6）。
  - `AppUpdaterService.swift` ad-hoc 签名跳过 TeamID 校验、更新脚本等待超时强删（P1-6）。
- **边界与异常**：
  - `GitRunner.swift:102,127` 取消不杀子进程、无超时控制、`FileHandle.write` 存在 SIGPIPE 崩溃隐患（P0-5）。
  - `DiffParser.swift:320` 末尾无换行符文件做行级暂存时 `.noNewline` 错位导致 `corrupt patch`（P2-2）。
  - `FileWatcher.swift:88` `stop()` 与 `scheduleTrigger()` 跨线程竞态访问 `debounceWorkItem`（P2-4）。

### 红线核验表

| 红线类别 | 核验条款 | 当前状态 | 触发锚点与说明 |
| :--- | :--- | :---: | :--- |
| 通用高危红线 1 | 高危安全缺陷（注入漏洞、敏感信息外泄、不可信输入直入高危链路） | **违背（触发 P0）** | `P0-1`（AppleScript 注入）、`P0-2`（Git Flag 注入）、`P0-6`（AI 凭据裸奔外发 + 仓库规则 Prompt 注入） |
| 通用高危红线 2 | 不可逆数据破坏风险（缺乏防误操作保护或可恢复机制） | **违背（触发 P0）** | `P0-3`（放弃 Hunk、强删分支 `-D`、删贮藏、中止合并/变基均无二次确认） |
| 财务领域红线 | 不适用（未激活） | — | 非财务/账务类项目 |

---

## 三、历史承诺核查

*(本次为 Vein 首次专家评审，无历史未关闭 P0/P1 记录。)*

---

## 四、分级裁决清单（含可验证销项标准）

| 编号 | 优先级 | 所属维度 | 定位锚点（文件/模块/章节） | 具体隐患与触发场景 | 建议方案（P1须含选项） | 销项验收标准（DoD） | 主责角色 |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- | :--- |
| **P0-1** | **P0** | 安全 / 红线一 | `Sources/Vein/App/AppState.swift:1170` (`openInTerminal`) & `:781` (`openWorktreeInTerminal`) | `openInTerminal()` 直接拼接 `repo.path` 进入 `NSAppleScript` 未转义 `"` 与 `\`，打开含特殊字符路径的仓库时触发任意 AppleScript/Shell 命令注入，且额外触发系统 Automation 权限弹窗。 | 彻底移除 `NSAppleScript`，改用 `/usr/bin/open -a Terminal <path>`（或 `NSWorkspace.shared.openApplication` 传目录 URL）直接打开终端，零脚本拼接风险。 | 构造含 `"`、`$()`、空格与中文的测试目录，点击“在终端中打开”安全定位至该目录且无命令执行；全仓库 grep 无 `NSAppleScript` 拼接路径。 | 安全工程师 / 研发 |
| **P0-2** | **P0** | 安全 / 红线一 | `Sources/Vein/Engine/GitRepository.swift` (`checkout`, `createBranch`, `deleteBranch`, `merge`, `rebase`, `push`, `removeWorktree`, `addWorktree`, `createTag`) | 用户输入或远程同步的分支名/标签名/路径若以 `-` 开头（如恶意远程分支 `-c...`），直接传入 `git` 命令会被解析为参数选项（Git Flag Injection），或与同名文件产生歧义。 | 1. 所有接收分支/路径参数的 `git` 命令在位置参数前显式插入 `--`（或在 `checkout`/`merge`/`deleteBranch` 中校验 `git check-ref-format` 并拒绝 `-` 开头分支名）；<br>2. 对 `worktree remove` / `move` / `add` 路径前统一加 `--`。 | 新增单元测试覆盖 `-` 开头非法分支名与含 `--` 路径的拦截与安全传递；全量审计 `GitRepository.swift` 所有 `runner.run` 调用无未隔离用户输入。 | 安全工程师 / 研发 |
| **P0-3** | **P0** | 体验 & 安全 / 红线二 | `AppState.swift:521` (`discardHunk`)、`RepoSidebarView.swift:700/740/770`、`ConflictResolverView.swift:66` (`abortRepoOperation`)、`CommandPaletteView.swift:69` | 放弃 Hunk、强制删除分支 (`-D`)、删除本地标签、删除贮藏 (`dropStash`)、中止合并/变基 5 类不可逆破坏操作均为单击即执行，零二次确认，极易误触永久丢代码。 | 在 `AppState` 统一收口待确认状态（枚举 `PendingDestructiveAction`），在 `MainView` 挂载统一 `.confirmationDialog`，明确展示受影响的分支/贮藏/操作名及不可逆后果后再执行。 | 上述 5 类操作（含侧栏右键、Diff 按钮、横幅按钮与 `⌘K` 命令面板入口）均先弹出明确确认框，点取消零副作用，点确认正常执行。 | UX/产品 + 研发 |
| **P0-4** | **P0** | 实用感 & 视觉感 | `Sources/Vein/UI/NativeDiffView.swift` (`makeNSView`, `UnifiedDiffLineCellView`, `SplitDiffLineCellView`) | 1. `firstColumnOnlyAutoresizingStyle` 锁死列宽，长代码行被右边界硬裁切且无法横向滚动（分栏模式尤为严重）；<br>2. CoreGraphics 直接绘制文本导致无法选中/复制代码，且无 Diff 内搜索。 | 1. 统计当前 Diff 最大行宽并动态更新 `tableColumn.width` 解锁横向滚动，同时提供“自动折行”轻量开关；<br>2. 为 Diff 行增加右键菜单（复制此行 / 复制选中行 / 复制整个 Hunk）与 `⌘C` 复制选中行纯文本；<br>3. 增加轻量 `⌘F` 差异行过滤/高亮定位条。 | 1. 打开含 200+ 字符长行的文件，统一/分栏模式均可顺畅横向查看完整内容；<br>2. 选中行按 `⌘C` 或右键可复制纯代码（不含行号与 `+/-` 前缀）；<br>3. `⌘F` 可在当前 Diff 内定位并跳转匹配行。 | UX/UI + 研发性能 |
| **P0-5** | **P0** | 性能 & 边界 | `Sources/Vein/Engine/GitRunner.swift:56-135` | 1. `onCancel: {}` 为空，取消任务不终止 `Process`，快切标签或取消克隆会残留僵尸进程；<br>2. 全程无超时机制，SSH/网络卡死会永久锁死 `isSyncing`；<br>3. `writeHandle.write(stdinData)` 为废弃 ObjC API，子进程提前关闭 stdin 会触发未捕获异常/SIGPIPE 直接闪退。 | 1. 用线程安全盒保存 `Process`，在 `onCancel` 中调用 `process.terminate()`（必要时 SIGKILL）；<br>2. 增加可配置超时（本地命令 30s，远程命令 120s）并支持手动取消进行中操作；<br>3. 改用 `try? writeHandle.write(contentsOf: stdinData)` 并设置 `signal(SIGPIPE, SIG_IGN)`。 | 1. 单元测试验证取消 `Task` 后子进程在 500ms 内退出；<br>2. 模拟 `git apply` 拒绝非法 patch 时应用不闪退且返回清晰错误；<br>3. 模拟卡死命令触发超时后自动释放 `isSyncing` 锁。 | 研发性能 / QA |
| **P0-6** | **P0** | 安全 & AI 边界 | `Sources/Vein/Engine/GitRepository.swift:515-619` (`loadCommitDiffSummary`, `readRepositoryCommitRules`)、`AICommitService.swift` | 1. 未过滤 `.env`/`.pem`/`.key`/证书等敏感文件，也未对 Diff 中的 API Key/Token/私钥做脱敏即外发云端 LLM；<br>2. 静默读取不可信仓库的 `.vein-commit-rules` 等文件直接拼入 Prompt，存在 Prompt 注入风险。 | 1. 默认排除 `.env*`/`*.pem`/`*.key`/`*secret*`/`id_rsa*` 等敏感文件，并对常见密钥模式（`sk-`/`ghp_`/`AKIA`/`BEGIN PRIVATE KEY`）做 `[REDACTED]` 脱敏（本地 Ollama 可选放行）；<br>2. 仓库级规则文件需默认关闭或仅在用户首次确认信任该仓库后加载，且以数据块隔离放入 User Message 而非 System Prompt；<br>3. 首次向非本机端点发送代码前给出一次性隐私提示。 | 含 `.env` 与模拟 `sk-test123456` 的测试改动触发 AI 生成/审查时，抓包/单测确认外发上下文已彻底剔除或替换为 `[REDACTED]`；未信任仓库的 `.vein-commit-rules` 不自动生效。 | 安全工程师 / AI 专家 |
| **P1-1** | **P1** | 性能 | `Sources/Vein/App/AppState.swift:255-307` (`setupWatcher`, `refreshAll`)、`WorkspaceManager.swift` | FSEvents 每次文件保存都全量执行 `refreshAll(includeCommits: true)`（7+ 子进程 + 600 条 `git log` + 图谱重算），且所有后台标签页同时保活刷新，大仓/多仓场景下 CPU 飙升。 | **方案 A（推荐）**：`FileWatcher` 区分事件类型（工作区变更仅刷 `status` + 当前文件 Diff；仅当 `.git/HEAD`、`refs/`、`packed-refs` 变更时才刷分支与提交图谱），且后台非激活标签页仅置 `needsRefresh = true`，切回标签页时瞬间补刷。<br>**方案 B**：保持全量刷新，仅将防抖时间从 0.14s 拉长至 1.5s（仍无法避免后台标签页空转与 `git log` 浪费）。 | 在含 5,000+ 提交的仓库打开 3 个标签页并连续保存代码 10 次，实测后台标签页零 `git log` 进程派生，激活页仅触发 `status` 刷新。 | 研发性能 |
| **P1-2** | **P1** | 适用感（键盘流） | `NativeCommitGraphView.swift`、`ChangesView.swift` | `NativeCommitGraphView` 禁用表格选中态导致 `↑`/`↓` 方向键无效；`ChangesView` 文件列表无键盘焦点与 `↑`/`↓`/`Space` 快捷键，破坏“键盘优先”体验。 | **方案 A（推荐）**：`NativeCommitGraphView` 恢复 `NSTableView` 原生行选中（自定义高亮绘制保持视觉不变），支持 `↑`/`↓` 瞬切提交；`ChangesView` 监听局部键盘事件支持 `↑`/`↓` 切文件、`Space` 暂存/取消暂存。<br>**方案 B**：仅在 `⌘K` 命令面板中新增“上一个/下一个文件”命令（仍不符合原生列表直觉）。 | 在变更页与历史页均可通过 `↑`/`↓` 连续浏览文件/提交并实时联动右侧 Diff，变更页按 `Space` 可切换暂存状态。 | UX/产品 + 研发 |
| **P1-3** | **P1** | 性能 & 边界 | `GitRepository.swift:41,385,562`、`DiffParser.swift:12` | 1. `--untracked-files=all` 遇未忽略大目录会展开数万文件拖死 UI；<br>2. 大文件 Diff 先全量读进内存转 String 才判定 `> 8,000` 行丢弃；<br>3. AI 上下文串行跑最多 40 次 `git diff`。 | **方案 A（推荐）**：先用 `--untracked-files=normal`（或对超过 500 个未跟踪文件折叠目录提示）；`GitRunner` 增加最大 stdout 字节上限（如 4 MB）前置截断并提供“预览前 500 行”按钮；AI Diff 改为限流并发（4 并发）。<br>**方案 B**：仅维持 8,000 行截断提示，不改 `GitRunner`（仍无法避免 100MB 单行压缩文件吃爆内存）。 | 构造 50MB 单行 `.min.js` 变更与含 5,000 文件的未忽略目录，Vein 内存增量 < 30MB 且界面无卡顿。 | 研发性能 / QA |
| **P1-4** | **P1** | 体验 & 边界 | `ConflictResolverView.swift`、`ChangesView.swift:456`、`GitRepository.swift:928` | 1. 冲突解决直接写盘无 `⌘Z` 撤销；<br>2. diff3 `baseLines` 已解析但未展示；<br>3. 二进制/删改冲突（`readConflictDocument == nil`）跌落到空 Diff 占位页，无“采用 Ours/Theirs”解决按钮。 | **方案 A（推荐）**：在 `AppState` 为当前冲突文件维护轻量内存撤销栈（支持 `⌘Z` 回退上一步解决）；`ConflictBlockCard` 可折叠展示 diff3 共同祖先 `baseLines`；当 `file.kind == .unmerged` 且无文本冲突标记时，展示专属“二进制/删改冲突解决面板”提供“采用当前版本 (Ours) / 采用传入版本 (Theirs) / 删除文件”。<br>**方案 B**：仅在空占位页加一个“用外部编辑器打开”按钮（无法解决二进制/删改冲突）。 | 覆盖文本冲突撤销、diff3 基准展示、二进制冲突选 Ours/Theirs 三类场景的端到端验收通过。 | UX/UI + QA |
| **P1-5** | **P1** | 边界 & 体验 | `GitRepository.swift:692-763` (`mergeBranch`)、`RepoSidebarView.swift:646` (`quickMergeBranch`)、`GitRepository.swift:461` (`discard`) | 1. 侧栏“快捷并入”在工作区脏态时未阻断或自动 Stash，易将未提交改动带入目标分支冲突；<br>2. 合并成功但推送失败时静默切回原分支导致认知错位；<br>3. `discard(file:)` 对已暂存的新增文件执行 `git restore --staged --worktree` 会报错。 | **方案 A（推荐）**：跨分支 `quickMergeBranch` 检测到脏工作区时阻断并引导“先贮藏再并入”或弹窗确认；`mergeBranch` 区分“合并阶段失败”与“推送阶段失败”，推送失败时明确提示“已合并到本地 `<target>`，但推送失败”；`discard` 针对 `isStaged && kind == .added` 先 `rm --cached` 再移入废纸篓。<br>**方案 B**：仅在 Toast 文案里补充说明（仍可能污染目标分支工作区）。 | 1. 脏工作区触发快捷并入时安全拦截；<br>2. 模拟断网执行“合并并推送”时清晰告知本地已合并仅推送失败；<br>3. 放弃“已暂存的新增文件”成功移入废纸篓且不报错。 | QA / 研发 |
| **P1-6** | **P1** | 安全 & 端侧分发 | `AppUpdaterService.swift:315,448`、`AICommitService.swift:404`、`scripts/build-app.sh` | 1. ad-hoc 签名下 TeamID 校验被静默跳过；<br>2. `apply_update.sh` 仅等 10s 即强行 `mv` 替换，未校验旧进程是否已退出；<br>3. ad-hoc 签名更新后 CDHash 变更导致 macOS Keychain 反复弹窗要求输入密码访问 API Key。 | **方案 A（推荐）**：`apply_update.sh` 在 `kill -0` 超时后中止替换并退出而非强行覆盖；`URLSession` 代理校验重定向目标 Host；更新文档明确说明“申请稳定证书/自签固定证书”以消除 Keychain 重复授权，或在 AI 设置页提供“仅内存会话存储 / Keychain 存储”说明。<br>**方案 B**：仅修 `apply_update.sh` 退出守卫，暂不处理 ad-hoc Keychain 弹窗（开源无证书用户每次升级仍会弹密码框）。 | 模拟旧进程未退出时 `apply_update.sh` 安全中止且原 `.app` 完好；下载重定向至非白名单域名时被拦截拒绝。 | 端侧分发专家 / 安全 |
| **P2-1** | **P2** | 视觉感 | `MainView.swift`、`ChangesView.swift`、`NativeDiffView.swift` (`HunkHeaderCellView`) | 全局字号调至 130%~145% 时，顶栏（44pt）、标签栏（30pt）、提交框高度（66/148pt）、Toast 与 Hunk 按钮高度（21pt）未联动缩放，比例略显紧绷。 | 对提交框高度、`HunkHeaderCellView` 按钮字号与高度、标签栏行高按 `fontScale` 做温和比例系数（如 `1 + (fontScale - 1) * 0.6`）缩放。 | 在 85%、100%、145% 三档缩放下无文字截断或按钮溢出。 | UX/UI |
| **P2-2** | **P2** | 边界 | `Sources/Vein/Engine/DiffParser.swift:320` (`buildLineSelectionPatch`) | 文件末尾无换行符（`\ No newline at end of file`）时，部分行暂存若省略了末尾 `+`/`-` 行，`.noNewline` 仍被无条件保留，导致 `git apply` 报 `corrupt patch`。 | 在 `buildLineSelectionPatch` 中仅当紧邻的前一条有效行被保留进入 `patchLines` 时，才保留对应的 `.noNewline` 标记。 | 新增无末尾换行符文件的单行暂存/取消暂存单元测试并通过。 | QA / 研发 |
| **P2-3** | **P2** | 适用感 & 边界 | `Sources/Vein/Engine/GitRepository.swift:256-265` (`loadCommits`) | 历史搜索按“说明”或“作者”筛选时使用 `--grep` / `--author` 默认基本正则模式，用户输入 `[fix]`、`a+b`、`foo()` 时无法字面匹配。 | 默认追加 `--fixed-strings` 参数进行精确字面搜索（可选在搜索框菜单提供“正则模式”开关）。 | 搜索含 `[fix]`、`v1.5.3`、`a(b)` 的提交标题能精准命中。 | 研发 / QA |
| **P2-4** | **P2** | 并发 & 性能 | `Sources/Vein/Engine/FileWatcher.swift:88,121` | `stop()`（主线程/deinit）与 `scheduleTrigger()`（`com.vein.fsevents` 队列）无锁并发读写 `debounceWorkItem` 存在 Data Race；噪音过滤遗漏 `/target/`、`/.venv/`、`/dist/`、`/Pods/`、`/.next/`。 | 将 `debounceWorkItem` 的取消与置空统一 `queue.sync` 串行化，并扩展常见构建缓存目录过滤列表。 | 开启 Thread Sanitizer (TSan) 连续开关标签页无 Data Race 告警。 | 研发性能 |
| **DEF-1** | **暂缓** | 反过度设计 | `GitRunner.swift` / `GitRepository.swift` | 曾讨论用 `libgit2` 替换 CLI 子进程以消除进程创建开销。 | **明确延后**：当前体量为个人开源工具，引入 C 库将破坏零依赖 3MB 优势并带来 SSH/LFS/Credential Helper 兼容黑洞；落地 `P0-5` + `P1-1` 后性能已完全满足 99% 场景。 | — | 架构师 |
| **DEF-2** | **暂缓** | 反过度设计 | `ConflictResolverView.swift` | 曾讨论内置完整三栏可编辑文本冲突合并编辑器。 | **明确延后**：自研代码编辑器维护成本远超收益；落地 `P1-4`（撤销栈 + diff3 基准 + 二进制/删改兜底 + 外部编辑器联动）性价比最高。 | — | 产品 / 架构师 |
| **DEF-3** | **暂缓** | 反过度设计 | 全局信息架构 | 曾讨论增加完整代码文件树浏览与逐行 Git Blame 视图。 | **明确延后**：偏离轻量原生 Git 客户端核心定位，留待核心体验与安全边界全部清零后再评估。 | — | 产品经理 |

---

## 五、P1 拍板决策区与阶段准入裁决

### 1. 最终准入结论
**`有条件发布（修复 P0 并复审后上线）`**

核心理由：Vein v1.5.3 在视觉克制、原生性能底座与 Worktree/多仓工作流上已有很高的产品完成度，但当前存在 **AppleScript 命令注入（P0-1）、Git 参数注入（P0-2）、AI 敏感凭据无脱敏外发与规则 Prompt 注入（P0-6）** 三项高危安全缺陷，以及 **5 处不可逆数据破坏操作零确认（P0-3）、Diff 不可横向滚动与复制（P0-4）、GitRunner 取消不杀进程及 SIGPIPE 崩端风险（P0-5）**。以上 6 项 P0 必须全部修复并经定向复审销项后，方可作为稳定版向外部用户推送。

### 2. 待负责人拍板清单（P1 权衡项）
- [x] **P1-1**：选定 **方案 A（推荐：FSEvents 按工作区/refs 分级刷新 + 后台标签页懒刷新）**｜决策人：项目负责人｜日期：2026-12-16
- [x] **P1-2**：选定 **方案 A（推荐：原生 `↑`/`↓` 键盘导航 + `Space` 暂存）**｜决策人：项目负责人｜日期：2026-12-16
- [x] **P1-3**：选定 **方案 A（推荐：`--untracked-files` 保护 + 4MB 前置截断 + 预览前 500 行 + AI 并发 Diff）**｜决策人：项目负责人｜日期：2026-12-16
- [x] **P1-4**：选定 **方案 A（推荐：冲突解决撤销栈 + diff3 Base 展示 + 二进制/删改冲突专属面板）**｜决策人：项目负责人｜日期：2026-12-16
- [x] **P1-5**：选定 **方案 A（推荐：脏工作区快捷并入拦截 + 推送失败分阶段提示 + 已暂存新增文件正确放弃）**｜决策人：项目负责人｜日期：2026-12-16
- [x] **P1-6**：选定 **方案 A（推荐：更新脚本安全退出守卫 + 重定向 Host 校验 + ad-hoc Keychain 策略说明）**｜决策人：项目负责人｜日期：2026-12-16

### 3. 致命盲区追问（可能直接影响优先级）
1. **分发签名计划**：后续公开版是否计划接入 Apple Developer ID 签名与公证？若长期保持 ad-hoc 签名，`P1-6` 中自动更新器的证书链校验与 Keychain 每次更新弹密码问题会直接影响所有启用 AI 功能的真实用户。
2. **超大 Monorepo 目标边界**：Vein 是否将 10 万+ 文件、10 万+ 提交的超大型 Monorepo 纳入目标用户场景？若是，`P1-1` 与 `P1-3` 应直接提升至与 P0 同批次处理。
3. **外部编辑器集成预期**：用户是否期望在 Diff/冲突页直接一键跳转到指定 IDE（VS Code / Cursor / Xcode）并定位到具体行号，而不仅是系统默认应用？
4. **AI 功能默认策略**：对于使用云端 API（DeepSeek/OpenAI/Qwen）的用户，是否需要在 `P0-6` 中默认开启“敏感文件黑名单 + 密钥脱敏”，并允许用户在设置中查看即将发送的 Diff 摘要预览？

---

## 六、整改追踪与复审记录

### 整改追踪表（P0 / P1 / P2）

| 编号 | 优先级 | 简述 | 状态 (`Open / In Progress / Verified / Waived`) | 整改 Commit / PR | 复审备注 |
| :--- | :---: | :--- | :---: | :--- | :--- |
| P0-1 | P0 | 移除 `openInTerminal` AppleScript 注入 | `In Progress` | 工作区未提交（第 1 批） | 已改用 `NSWorkspace` / `open -a Terminal`，`swift build` 通过 |
| P0-2 | P0 | `GitRepository` 补齐 `--` 与分支名校验防 Flag 注入 | `In Progress` | 工作区未提交（第 1 批） | 已补齐 `validateRefName`/`validateCommitish`/`validateRemoteName` 与 `--` 隔离，已增单测 |
| P0-3 | P0 | 5 处不可逆破坏操作统一增加二次确认 | `In Progress` | 工作区未提交（第 1 批） | 已收口 `PendingDestructiveAction` + 统一 `.confirmationDialog` |
| P0-4 | P0 | `NativeDiffView` 支持长行横向滚动、代码复制与 `⌘F` | `In Progress` | 工作区未提交（第 2 批） | 已实现动态列宽横向滚动、`⌘C`/右键复制与 `SearchableDiffView` `⌘F` 搜索 |
| P0-5 | P0 | `GitRunner` 支持取消杀进程、超时与防 SIGPIPE 闪退 | `In Progress` | 工作区未提交（第 1 批） | 已加 `SIG_IGN`、`ManagedProcessBox` 终止兜底与 30s/120s 超时 |
| P0-6 | P0 | AI Diff 敏感文件过滤/密钥脱敏与仓库规则信任确认 | `In Progress` | 工作区未提交（第 1 批） | 已加 `AISecurityFilter`、云端一次性隐私确认与仓库规则显式信任开关 |
| P1-1 | P1 | FSEvents 分级刷新与后台标签页懒刷新 | `In Progress` | 工作区未提交（第 3 批） | 已区分 `.worktreeOnly`/`.refsAndHistory` 并在 `WorkspaceManager` 切回时补刷 |
| P1-2 | P1 | 文件变更列表与提交图谱支持 `↑`/`↓`/`Space` 键盘流 | `In Progress` | 工作区未提交（第 2 批） | 已同步 `NSTableView` 选中与 `ChangesView` 键盘监听（屏蔽输入焦点） |
| P1-3 | P1 | 大目录 `--untracked-files` 保护、大 Diff 前置截断与 AI 并发采集 | `In Progress` | 工作区未提交（第 3 批） | 已切 `--untracked-files=normal`、4MB 流式截断及 4 路并发 AI Diff |
| P1-4 | P1 | 冲突解决撤销栈、diff3 基准展示与二进制/删改兜底 | `In Progress` | 工作区未提交（第 2 批） | 已补齐 `ConflictParser.serialize` 撤销栈、diff3 折叠卡片与 `NonTextConflictResolverView` |
| P1-5 | P1 | 快捷并入脏态保护、推送失败分阶段提示与新增文件放弃修复 | `In Progress` | 工作区未提交（第 2 批） | 已修已暂存新增文件放弃、脏态拦截及本地已合并但推送失败提示 |
| P1-6 | P1 | 自动更新脚本退出守卫、重定向校验与 Keychain 策略 | `In Progress` | 工作区未提交（第 3 批） | `apply_update.sh` 延长等待至 15s 且超时中止；下载代理校验重定向 Host |
| P2-1 | P2 | 全局字号缩放适配（Hunk 按钮、提交框高度） | `In Progress` | 工作区未提交（第 2 批） | 已按 `fontScale` 联动缩放 |
| P2-2 | P2 | 行级暂存 `.noNewline` 错位修复 | `In Progress` | 工作区未提交（第 3 批） | 已增加 `lastLineEmitted` 跟踪 |
| P2-3 | P2 | 历史搜索默认 `--fixed-strings` 字面匹配 | `In Progress` | 工作区未提交（第 3 批） | `.message` / `.author` 搜索已追加 `--fixed-strings` |
| P2-4 | P2 | `FileWatcher` 跨线程竞态修复与构建目录噪音过滤扩展 | `In Progress` | 工作区未提交（第 3 批） | `stop()`/`debounceWorkItem` 统一 `queue.sync` 串行化并扩展忽略目录 |

### 复审记录
- **2026-12-16（初审）**：完成 v1.5.3（`24ed339`）双专项全量评审，共检出 P0 6 项、P1 6 项、P2 4 项、暂缓 3 项，裁决为「有条件发布（修复 P0 并复审后上线）」。
- **2026-12-16（P1 拍板）**：项目负责人确认 6 项 P1 权衡项（P1-1 ~ P1-6）全部采用推荐的 **方案 A**，待按批次推进整改与复审销项。
- **2026-12-16（三批整改落盘与编译验证）**：全部 3 批共 16 项整改（`P0-1`~`P0-6`、`P1-1`~`P1-6`、`P2-1`~`P2-4`）已完成代码实现，`swift build` 全量编译通过（退出码 0，耗时 4.81s）。
- **2026-12-16（宿主机单测验收）**：通过本地开发网关执行 `swift test`，修正 `testAISecurityFilterSensitiveFilesRedactionAndUntrustedRules` 中 `.vein-commit-rules` 夹具随初始提交落库后，全部 15 个单元测试通过（`Executed 15 tests, with 0 failures in 1.121s`），引擎层与安全边界自动化验证闭环，待手工抽验关键 UI 路径后可将状态更新为 `Verified`。
