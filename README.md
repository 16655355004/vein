# Vein

A hyper-fast, ultra-minimalist native Git client for macOS.

Built purely with **Swift, AppKit, SwiftUI, CoreGraphics, and FSEvents** — zero Electron, zero WebView, zero third-party dependencies.

## Highlights

- **Extreme Performance**
  - **120Hz Virtualized Diff Viewer** (`NSTableView` + direct CoreGraphics drawing) supporting both **Unified** and **Split** modes
  - **120Hz Topological Commit Graph** drawn directly with CoreGraphics Bezier rails
  - **Native `FSEvents` Watcher** with Git-noise filtering & 140ms coalescing debounce
  - **Parallel Async Git Engine** (`--porcelain=v2 -z`, non-blocking concurrent stdout/stderr pipes, LRU diff cache)
  - **Single-Pass Syntax Highlighter** + **Intra-line Word Diff Highlighting**
- **Surgical Staging**
  - File-level Stage / Unstage / Discard
  - **Hunk-level** Stage / Unstage / Discard
  - **Line-level** Stage / Unstage (click or Shift-click diff lines, then click `Stage N Lines`)
- **Minimalist Keyboard-First Workflow**
  - `⌘K` — Raycast-style Command Palette (commands, instant branch checkout, repo switcher, theme switch)
  - `⌘1` / `⌘2` — Changes / History
  - `⌘D` — Toggle Unified / Split Diff
  - `⌘↩` — Commit (with optional Amend)
  - `⌘O` — Open Repository (or drag & drop a Git folder onto the window)
  - `⌘B` — New Branch
  - `⌥⌘S` — Stash Working Changes
  - `⌘R` / `⌘P` / `⇧⌘P` — Fetch / Push / Pull

## Build & Run

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open Vein.app
```

Run tests:

```bash
swift test
```
