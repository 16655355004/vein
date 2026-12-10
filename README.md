# Vein

面向 macOS 的极致性能、极简美学原生 Git 客户端（纯中文界面）。

基于纯原生 **Swift + AppKit + SwiftUI + CoreGraphics + FSEvents + CryptoKit** 构建 —— 零 Electron、零 WebView、零第三方依赖，安装包仅约 4 MB。

## 核心特性

- **极致性能**
  - **120Hz 虚拟化差异视图**（`NSTableView` + 直接 CoreGraphics 绘制），支持 **统一 / 分栏** 双模式
  - **120Hz 拓扑提交图谱**，直接用 CoreGraphics 绘制抗锯齿贝塞尔分支轨道
  - **原生 `FSEvents` 实时监听**，智能过滤噪音并防抖聚合
  - **并发异步 Git 引擎**（`--porcelain=v2 -z`、无死锁并发管道读取、LRU 差异缓存）
  - **单遍无正则语法高亮** + **行内词级差异高亮**
- **精细暂存**
  - 文件级暂存 / 取消暂存 / 放弃改动
  - **代码块（Hunk）级** 暂存 / 取消暂存 / 放弃
  - **行级** 暂存 / 取消暂存（点击或 Shift+点击任意增删行）
- **原生自动更新**
  - 基于 GitHub Releases API 自动检测新版本，后台静默下载
  - 强制 **CryptoKit SHA-256 哈希校验** + **Bundle ID / 代码签名 / Team ID 校验**
  - 一键「重启更新」原子替换并自动回滚保护
- **键盘优先极简交互**
  - `⌘K` — 命令面板（命令、快速切分支、切仓库、切外观、检查更新）
  - `⌘1` / `⌘2` — 变更 / 历史
  - `⌘D` — 切换统一 / 分栏对比
  - `⌘↩` — 提交 / 修订上次提交
  - `⌘O` — 打开本地仓库（也可直接拖入文件夹）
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
