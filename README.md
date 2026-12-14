# Vein

面向 macOS 的极致性能、极简美学原生 Git 客户端（纯中文界面）。

基于纯原生 **Swift + AppKit + SwiftUI + CoreGraphics + FSEvents + CryptoKit** 构建 —— 零 Electron、零 WebView、零第三方依赖，安装包仅约 3 MB。

## 快速安装

### 一键终端安装（推荐，自动校验 SHA-256 与签名并免 Gatekeeper 隔离）

```bash
curl -fsSL https://raw.githubusercontent.com/16655355004/vein/main/install.sh | bash
```

### 手动下载

前往 [GitHub Releases](https://github.com/16655355004/vein/releases/latest) 下载 `Vein-x.y.z.dmg` 或 `Vein-x.y.z.zip`，将 `Vein.app` 拖入「应用程序」即可使用。

## 核心特性

- **极致性能**
  - **120Hz 虚拟化差异视图**（`NSTableView` + 直接 CoreGraphics 绘制），支持 **统一 / 分栏** 双模式与 **忽略空白 (`-w`)** 开关
  - **120Hz 拓扑提交图谱**，直接用 CoreGraphics 绘制抗锯齿贝塞尔分支轨道，支持按 **说明 / 作者 / 路径 / 哈希** 多维筛选与分页加载
  - **原生 `FSEvents` 实时监听**，智能过滤噪音并防抖聚合
  - **并发异步 Git 引擎**（`--porcelain=v2 -z`、无死锁并发管道读取、LRU 差异缓存）
  - **单遍无正则语法高亮** + **行内词级差异高亮**
- **精细暂存与冲突解决**
  - 文件级、**代码块（Hunk）级** 与 **行级** 暂存 / 取消暂存 / 放弃改动
  - 变更文件实时筛选、右键一键添加 `.gitignore` / 访达定位 / 外部打开
  - **内置可视化冲突解决器**：支持标准与 diff3 冲突标记，逐块或整文件一键采用「当前更改 (Ours)」「传入更改 (Theirs)」「保留双方」，并提供合并 / 变基 / 拣选 / 还原进行中状态条（一键继续 / 中止）
- **完整日常 Git 工作流**
  - **克隆远程仓库**（HTTPS / SSH 自动识别目录名）
  - **灵活同步策略**：支持 `Rebase` / `Merge` / `FF-Only` 拉取策略切换、提交后自动推送、以及带二次确认的安全强推（`--force-with-lease`）
  - **分支、贮藏与标签**：分支合并 / 变基 / 强制删除；**Stash 改动详情预览** / 应用 / 弹出 / 删除；**Tag 标签管理**（轻量与附注标签、一键推送与删除）
  - **历史进阶操作**：右键支持 **Reset 重置**（Soft / Mixed / Hard 确认）、新建分支 / 标签、Cherry-Pick、Revert
- **原生 AI 辅助（OpenAI 兼容，内置 DeepSeek 预设）**
  - **AI 生成提交说明**（`⌥⌘G`）：自动过滤 lock 文件，生成中文 Conventional Commits
  - **AI 提交前代码审查**（`⇧⌥⌘R`）：提交前快速扫描潜在 Bug、边界问题、敏感信息与遗留调试代码
  - API Key 安全保存于本机 macOS 钥匙串，支持 DeepSeek、OpenAI、通义、本地 Ollama
- **原生安全自动更新**
  - 基于 GitHub Releases API 自动检测新版本并后台静默下载，支持预览更新日志
  - 强制 **CryptoKit SHA-256 哈希校验** + **Bundle ID / 代码签名 / Team ID 校验**
  - 一键「重启更新」原子替换并自动回滚保护
- **键盘优先极简交互**
  - `⌘K` — 命令面板（命令、快速切分支、切仓库、切外观、检查更新）
  - `⌘1` / `⌘2` — 变更 / 历史
  - `⌘D` — 切换统一 / 分栏对比
  - `⌘↩` — 提交 / 修订上次提交
  - `⌥⌘G` / `⇧⌥⌘R` — AI 生成提交说明 / AI 代码审查
  - `⌘O` / `⇧⌘O` — 打开本地仓库 / 克隆远程仓库（也可直接拖入文件夹）
  - `⌘B` — 新建分支
  - `⌥⌘S` — 贮藏当前改动
  - `⌘R` / `⌘P` / `⇧⌘P` — 获取 / 推送 / 拉取

## 构建与打包发布

仅构建应用：

```bash
./scripts/build-app.sh
open Vein.app
```

打包 DMG + ZIP + SHA-256 校验文件：

```bash
./scripts/package-release.sh
```

运行测试：

```bash
swift test
```
