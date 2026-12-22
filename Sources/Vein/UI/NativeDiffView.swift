import SwiftUI
import AppKit

/// 包装 NativeDiffView，提供 ⌘F Diff 内搜索栏、⌥↑/⌥↓ 改动块快速跳转、自动折行与复制反馈。
struct SearchableDiffView: View {
    let diff: DiffFile
    let mode: DiffDisplayMode
    let isInteractive: Bool
    var softWrap: Bool = false
    @Binding var selectedLineIDs: Set<Int>
    @Binding var activeHunkIndex: Int
    @Binding var hunkJumpNonce: Int
    var onStageHunk: ((DiffHunk) -> Void)? = nil
    var onDiscardHunk: ((DiffHunk) -> Void)? = nil
    var onApplySelectedLines: ((DiffHunk) -> Void)? = nil
    var onCopied: ((String) -> Void)? = nil

    @State private var isSearchPresented = false
    @State private var searchQuery = ""
    @State private var currentMatchCursor = 0
    @State private var keyMonitor: Any?
    @FocusState private var isSearchFieldFocused: Bool

    private var matchingRowIndices: [Int] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return NativeDiffView.computeMatchingRowIndices(diff: diff, mode: mode, query: q)
    }

    private var activeMatchRowIndex: Int? {
        let matches = matchingRowIndices
        guard !matches.isEmpty else { return nil }
        let idx = min(max(0, currentMatchCursor), matches.count - 1)
        return matches[idx]
    }

    private var hunkHeaderRowIndices: [Int] {
        NativeDiffView.computeHunkHeaderRowIndices(diff: diff, mode: mode)
    }

    private var targetHunkRowIndex: Int? {
        let indices = hunkHeaderRowIndices
        guard !indices.isEmpty else { return nil }
        let safeIdx = min(max(0, activeHunkIndex), indices.count - 1)
        return indices[safeIdx]
    }

    var body: some View {
        VStack(spacing: 0) {
            if isSearchPresented {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(VeinTheme.textMuted)

                    TextField("在当前 Diff 中搜索…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.8))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($isSearchFieldFocused)
                        .onSubmit {
                            stepMatch(by: NSEvent.modifierFlags.contains(.shift) ? -1 : 1)
                        }
                        .onExitCommand {
                            closeSearch()
                        }

                    let matches = matchingRowIndices
                    if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(matches.isEmpty ? "0 / 0" : "\(min(currentMatchCursor, max(0, matches.count - 1)) + 1) / \(matches.count)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundColor(matches.isEmpty ? VeinTheme.delText : VeinTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(VeinTheme.elevated)
                            .clipShape(Capsule())
                    }

                    Button {
                        stepMatch(by: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(VeinTheme.textSecondary)
                            .frame(width: 21, height: 20)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(matches.isEmpty)
                    .help("上一处匹配 (⇧↩)")

                    Button {
                        stepMatch(by: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(VeinTheme.textSecondary)
                            .frame(width: 21, height: 20)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(matches.isEmpty)
                    .help("下一处匹配 (↩)")

                    Button {
                        closeSearch()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(VeinTheme.textMuted)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help("关闭搜索 (Esc)")
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(VeinTheme.midPane.opacity(0.92))

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)
            }

            NativeDiffView(
                diff: diff,
                mode: mode,
                isInteractive: isInteractive,
                softWrap: softWrap,
                selectedLineIDs: $selectedLineIDs,
                searchQuery: isSearchPresented ? searchQuery : "",
                activeMatchRowIndex: isSearchPresented ? activeMatchRowIndex : nil,
                targetHunkRowIndex: targetHunkRowIndex,
                hunkJumpNonce: hunkJumpNonce,
                onStageHunk: onStageHunk,
                onDiscardHunk: onDiscardHunk,
                onApplySelectedLines: onApplySelectedLines,
                onCopied: onCopied
            )
        }
        .onChange(of: searchQuery) { _, _ in
            currentMatchCursor = 0
        }
        .onChange(of: diff.id) { _, _ in
            currentMatchCursor = 0
            activeHunkIndex = 0
        }
        .onAppear {
            installFindShortcutMonitor()
        }
        .onDisappear {
            removeFindShortcutMonitor()
        }
    }

    private func stepMatch(by delta: Int) {
        let count = matchingRowIndices.count
        guard count > 0 else { return }
        currentMatchCursor = (currentMatchCursor + delta + count) % count
    }

    private func stepHunk(by delta: Int) {
        let count = diff.hunks.count
        guard count > 0 else { return }
        activeHunkIndex = (activeHunkIndex + delta + count) % count
        hunkJumpNonce += 1
    }

    private func closeSearch() {
        isSearchPresented = false
        searchQuery = ""
        currentMatchCursor = 0
    }

    private func installFindShortcutMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == [.command], event.charactersIgnoringModifiers?.lowercased() == "f" {
                isSearchPresented = true
                DispatchQueue.main.async {
                    isSearchFieldFocused = true
                }
                return nil
            }
            if isSearchPresented, event.keyCode == 53 { // Escape
                closeSearch()
                return nil
            }
            // P1-4: ⌥↑ / ⌥↓ 快速跳转上一处 / 下一处改动块 (Hunk)
            if mods == [.option], !diff.hunks.isEmpty {
                if let responder = NSApp.keyWindow?.firstResponder,
                   responder is NSTextView || responder is NSTextField {
                    return event
                }
                if event.keyCode == 126 { // Option + Up
                    stepHunk(by: -1)
                    return nil
                }
                if event.keyCode == 125 { // Option + Down
                    stepHunk(by: 1)
                    return nil
                }
            }
            return event
        }
    }

    private func removeFindShortcutMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

/// High-performance AppKit NSTableView-backed virtualized Diff Viewer.
/// Supports both Unified and Split (Side-by-Side) modes, optional soft wrap or dynamic horizontal scrolling,
/// syntax highlighting, intra-line diff emphasis, per-hunk actions, hunk jumping, interactive line selection,
/// context-menu / ⌘C copy, and inline search highlighting.
struct NativeDiffView: NSViewRepresentable {
    let diff: DiffFile
    let mode: DiffDisplayMode
    let isInteractive: Bool // true in Working Tree Changes, false in read-only Commit Inspector
    var softWrap: Bool = false
    @Binding var selectedLineIDs: Set<Int>
    var searchQuery: String = ""
    var activeMatchRowIndex: Int? = nil
    var targetHunkRowIndex: Int? = nil
    var hunkJumpNonce: Int = 0
    var onStageHunk: ((DiffHunk) -> Void)? = nil
    var onDiscardHunk: ((DiffHunk) -> Void)? = nil
    var onApplySelectedLines: ((DiffHunk) -> Void)? = nil
    var onCopied: ((String) -> Void)? = nil

    nonisolated static func buildFlatRows(diff: DiffFile, mode: DiffDisplayMode) -> [FlatRow] {
        var built: [FlatRow] = []
        for (hIdx, hunk) in diff.hunks.enumerated() {
            built.append(.hunkHeader(hunk: hunk, isFirst: hIdx == 0))
            if mode == .unified {
                for line in hunk.lines {
                    built.append(.unifiedLine(line: line, hunk: hunk))
                }
            } else {
                built.append(contentsOf: pairLinesForSplit(hunk: hunk))
            }
        }
        return built
    }

    nonisolated static func computeHunkHeaderRowIndices(diff: DiffFile, mode: DiffDisplayMode) -> [Int] {
        let rows = buildFlatRows(diff: diff, mode: mode)
        var indices: [Int] = []
        for (idx, row) in rows.enumerated() {
            if case .hunkHeader = row {
                indices.append(idx)
            }
        }
        return indices
    }

    static func computeMatchingRowIndices(diff: DiffFile, mode: DiffDisplayMode, query: String) -> [Int] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        let rows = buildFlatRows(diff: diff, mode: mode)
        var indices: [Int] = []
        for (idx, row) in rows.enumerated() {
            switch row {
            case .hunkHeader:
                break
            case .unifiedLine(let line, _):
                if line.text.localizedCaseInsensitiveContains(needle) {
                    indices.append(idx)
                }
            case .splitPair(let left, let right, _):
                let leftMatch = left?.text.localizedCaseInsensitiveContains(needle) ?? false
                let rightMatch = right?.text.localizedCaseInsensitiveContains(needle) ?? false
                if leftMatch || rightMatch {
                    indices.append(idx)
                }
            }
        }
        return indices
    }

    nonisolated private static func pairLinesForSplit(hunk: DiffHunk) -> [FlatRow] {
        var out: [FlatRow] = []
        let lines = hunk.lines
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if line.kind == .context || line.kind == .noNewline {
                out.append(.splitPair(left: line, right: line, hunk: hunk))
                i += 1
            } else if line.kind == .deletion {
                var dels: [DiffLine] = []
                while i < lines.count && lines[i].kind == .deletion {
                    dels.append(lines[i])
                    i += 1
                }
                var adds: [DiffLine] = []
                while i < lines.count && lines[i].kind == .addition {
                    adds.append(lines[i])
                    i += 1
                }
                let maxCount = max(dels.count, adds.count)
                for k in 0..<maxCount {
                    let l = k < dels.count ? dels[k] : nil
                    let r = k < adds.count ? adds[k] : nil
                    out.append(.splitPair(left: l, right: r, hunk: hunk))
                }
            } else if line.kind == .addition {
                out.append(.splitPair(left: nil, right: line, hunk: hunk))
                i += 1
            }
        }
        return out
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = !softWrap
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = VeinTheme.nsCanvas
        scrollView.contentView.postsFrameChangedNotifications = true

        let tableView = DiffTableView()
        tableView.headerView = nil
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.selectionHighlightStyle = .none
        tableView.backgroundColor = VeinTheme.nsCanvas
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.style = .plain
        tableView.rowSizeStyle = .custom
        tableView.onCopyShortcut = { [weak coordinator = context.coordinator] in
            coordinator?.copySelectionOrFocusedLine()
        }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("diffCol"))
        column.resizingMask = []
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .noColumnAutoresizing

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        let menu = NSMenu()
        menu.delegate = context.coordinator
        tableView.menu = menu

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.scrollView = scrollView
        context.coordinator.installFrameObserver(on: scrollView.contentView)
        context.coordinator.applyFontScale(context.environment.veinFontScale)
        context.coordinator.lastSoftWrap = softWrap
        context.coordinator.lastHunkJumpNonce = hunkJumpNonce
        context.coordinator.lastActiveHunkRowIndex = targetHunkRowIndex
        context.coordinator.rebuildRows(diff: diff, mode: mode, selectedIDs: selectedLineIDs)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        scrollView.backgroundColor = VeinTheme.nsCanvas
        scrollView.hasHorizontalScroller = !softWrap
        context.coordinator.tableView?.backgroundColor = VeinTheme.nsCanvas

        let fontScaleChanged = context.coordinator.applyFontScale(context.environment.veinFontScale)
        let softWrapChanged = context.coordinator.lastSoftWrap != softWrap
        let needsFullReload = context.coordinator.lastDiffID != diff.id ||
                              context.coordinator.lastDiffHash != diff.hashValue ||
                              context.coordinator.lastMode != mode ||
                              context.coordinator.lastIsInteractive != isInteractive

        let searchChanged = context.coordinator.lastSearchQuery != searchQuery ||
                            context.coordinator.lastActiveMatchRowIndex != activeMatchRowIndex
        let hunkJumpTriggered = context.coordinator.lastHunkJumpNonce != hunkJumpNonce

        if needsFullReload {
            context.coordinator.lastSoftWrap = softWrap
            context.coordinator.lastSearchQuery = searchQuery
            context.coordinator.lastActiveMatchRowIndex = activeMatchRowIndex
            context.coordinator.lastHunkJumpNonce = hunkJumpNonce
            context.coordinator.lastActiveHunkRowIndex = targetHunkRowIndex
            context.coordinator.rebuildRows(diff: diff, mode: mode, selectedIDs: selectedLineIDs)
        } else if fontScaleChanged || softWrapChanged {
            context.coordinator.lastSoftWrap = softWrap
            context.coordinator.lastSearchQuery = searchQuery
            context.coordinator.lastActiveMatchRowIndex = activeMatchRowIndex
            context.coordinator.lastHunkJumpNonce = hunkJumpNonce
            context.coordinator.lastActiveHunkRowIndex = targetHunkRowIndex
            context.coordinator.reloadForLayoutChange()
        } else if context.coordinator.lastSelectedIDs != selectedLineIDs || searchChanged || hunkJumpTriggered {
            let matchRowChanged = context.coordinator.lastActiveMatchRowIndex != activeMatchRowIndex
            context.coordinator.lastSearchQuery = searchQuery
            context.coordinator.lastActiveMatchRowIndex = activeMatchRowIndex
            context.coordinator.lastHunkJumpNonce = hunkJumpNonce
            context.coordinator.lastActiveHunkRowIndex = targetHunkRowIndex
            context.coordinator.updateSelectionState(selectedLineIDs)
            if hunkJumpTriggered, let targetRow = targetHunkRowIndex {
                context.coordinator.scrollToRow(targetRow, alignTop: true)
            } else if matchRowChanged, let targetRow = activeMatchRowIndex {
                context.coordinator.scrollToRow(targetRow, alignTop: false)
            }
        }
    }

    // MARK: - Flattened Virtual Row Model

    enum FlatRow {
        case hunkHeader(hunk: DiffHunk, isFirst: Bool)
        case unifiedLine(line: DiffLine, hunk: DiffHunk)
        case splitPair(left: DiffLine?, right: DiffLine?, hunk: DiffHunk)
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var parent: NativeDiffView
        weak var tableView: NSTableView?
        weak var scrollView: NSScrollView?

        var rows: [FlatRow] = []
        var lastDiffID: String = ""
        var lastDiffHash: Int = 0
        var lastMode: DiffDisplayMode = .unified
        var lastIsInteractive: Bool = false
        var lastSoftWrap: Bool = false
        var lastSelectedIDs: Set<Int> = []
        var lastSearchQuery: String = ""
        var lastActiveMatchRowIndex: Int? = nil
        var lastHunkJumpNonce: Int = 0
        var lastActiveHunkRowIndex: Int? = nil

        private var lastClickedLineID: Int?
        private var lastClickedHunkID: Int?
        private var lastFocusedRowIndex: Int?
        private var contextRowIndex: Int = -1
        private var requiredContentWidth: CGFloat = 0
        private var lastMeasuredWrapWidth: CGFloat = 0
        private var wrappedRowHeightCache: [Int: CGFloat] = [:]
        private var frameObserver: NSObjectProtocol?

        private var language: SyntaxHighlighter.Language = .plain
        private var fontScale: CGFloat = 1.0
        private var codeFont = NSFont.monospacedSystemFont(ofSize: 12.2, weight: .regular)
        private var gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 10.8, weight: .regular)
        private var signFont = NSFont.monospacedSystemFont(ofSize: 12.0, weight: .semibold)

        init(parent: NativeDiffView) {
            self.parent = parent
        }

        deinit {
            if let obs = frameObserver {
                NotificationCenter.default.removeObserver(obs)
            }
        }

        func installFrameObserver(on clipView: NSClipView) {
            if let obs = frameObserver {
                NotificationCenter.default.removeObserver(obs)
            }
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak self] _ in
                self?.handleViewportResize()
            }
        }

        private func handleViewportResize() {
            let prevWidth = lastMeasuredWrapWidth
            updateColumnWidth()
            if lastSoftWrap, let scrollView {
                let newWidth = floor(max(scrollView.contentView.bounds.width, 320))
                if abs(newWidth - prevWidth) > 2 {
                    lastMeasuredWrapWidth = newWidth
                    wrappedRowHeightCache.removeAll(keepingCapacity: true)
                    tableView?.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<rows.count))
                    tableView?.reloadData()
                }
            }
        }

        @discardableResult
        func applyFontScale(_ scale: CGFloat) -> Bool {
            guard abs(scale - fontScale) > 0.001 else { return false }
            fontScale = scale
            codeFont = NSFont.monospacedSystemFont(ofSize: 12.2 * scale, weight: .regular)
            gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 10.8 * scale, weight: .regular)
            signFont = NSFont.monospacedSystemFont(ofSize: 12.0 * scale, weight: .semibold)
            return true
        }

        func reloadForLayoutChange() {
            guard let tableView else { return }
            let savedOrigin = scrollView?.contentView.bounds.origin ?? .zero
            wrappedRowHeightCache.removeAll(keepingCapacity: true)
            recomputeRequiredContentWidth()
            updateColumnWidth()
            tableView.reloadData()
            let targetX: CGFloat = lastSoftWrap ? 0 : savedOrigin.x
            scrollView?.contentView.scroll(to: NSPoint(x: targetX, y: savedOrigin.y))
            scrollView?.reflectScrolledClipView(scrollView!.contentView)
        }

        func rebuildRows(diff: DiffFile, mode: DiffDisplayMode, selectedIDs: Set<Int>) {
            lastDiffID = diff.id
            lastDiffHash = diff.hashValue
            lastMode = mode
            lastIsInteractive = parent.isInteractive
            lastSelectedIDs = selectedIDs
            lastClickedLineID = nil
            lastClickedHunkID = nil
            lastFocusedRowIndex = nil
            wrappedRowHeightCache.removeAll(keepingCapacity: true)
            language = SyntaxHighlighter.Language.detect(extension: diff.fileExtension)

            self.rows = NativeDiffView.buildFlatRows(diff: diff, mode: mode)
            recomputeRequiredContentWidth()
            updateColumnWidth()
            tableView?.reloadData()
            if !rows.isEmpty {
                tableView?.scrollRowToVisible(0)
            }
        }

        private func recomputeRequiredContentWidth() {
            guard !lastSoftWrap else {
                requiredContentWidth = 0
                return
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: codeFont]
            if lastMode == .unified {
                var candidates: [String] = []
                var maxCharCount = 0
                for row in rows {
                    if case .unifiedLine(let line, _) = row {
                        let expanded = line.text.replacingOccurrences(of: "\t", with: "    ")
                        let count = expanded.count
                        if count >= maxCharCount - 8 && count > 40 {
                            if count > maxCharCount { maxCharCount = count }
                            candidates.append(expanded)
                        }
                    }
                }
                let maxCodeW = candidates.suffix(12).reduce(CGFloat(0)) { acc, str in
                    max(acc, NSString(string: str).size(withAttributes: attrs).width)
                }
                let gutterW = ceil(94 * max(1.0, fontScale))
                let codeX = gutterW + ceil(24 * max(1.0, fontScale * 0.95))
                requiredContentWidth = ceil(codeX + maxCodeW + 44)
            } else {
                var candidates: [String] = []
                var maxCharCount = 0
                for row in rows {
                    if case .splitPair(let left, let right, _) = row {
                        for item in [left, right].compactMap({ $0 }) {
                            let expanded = item.text.replacingOccurrences(of: "\t", with: "    ")
                            let count = expanded.count
                            if count >= maxCharCount - 8 && count > 30 {
                                if count > maxCharCount { maxCharCount = count }
                                candidates.append(expanded)
                            }
                        }
                    }
                }
                let maxHalfCodeW = candidates.suffix(12).reduce(CGFloat(0)) { acc, str in
                    max(acc, NSString(string: str).size(withAttributes: attrs).width)
                }
                let halfGutterW = ceil(46 * max(1.0, fontScale))
                requiredContentWidth = ceil(2 * (halfGutterW + 10 + maxHalfCodeW + 32))
            }
        }

        func updateColumnWidth() {
            guard let tableView, let scrollView, let col = tableView.tableColumns.first else { return }
            let viewportW = max(scrollView.contentView.bounds.width, 320)
            let targetW = lastSoftWrap ? viewportW : max(viewportW, requiredContentWidth)
            lastMeasuredWrapWidth = floor(viewportW)
            if abs(col.width - targetW) > 1 {
                col.width = targetW
                tableView.sizeLastColumnToFit()
                var frame = tableView.frame
                if abs(frame.size.width - targetW) > 1 {
                    frame.size.width = targetW
                    tableView.frame = frame
                }
            }
        }

        func updateSelectionState(_ selectedIDs: Set<Int>) {
            lastSelectedIDs = selectedIDs
            guard let tableView else { return }
            let visible = tableView.rows(in: tableView.visibleRect)
            if visible.length > 0 {
                let indexSet = IndexSet(integersIn: visible.location..<(visible.location + visible.length))
                tableView.reloadData(forRowIndexes: indexSet, columnIndexes: IndexSet(integer: 0))
            }
        }

        func scrollToRow(_ rowIndex: Int, alignTop: Bool = false) {
            guard let tableView, let scrollView, rowIndex >= 0 && rowIndex < rows.count else { return }
            let rowRect = tableView.rect(ofRow: rowIndex)
            let visibleHeight = scrollView.contentView.bounds.height
            let maxY = max(0, tableView.bounds.height - visibleHeight)
            let rawY = alignTop ? max(0, rowRect.minY - 4) : (rowRect.midY - visibleHeight * 0.4)
            let targetY = min(max(0, rawY), maxY)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: scrollView.contentView.bounds.origin.x, y: targetY))
            }
            scrollView.reflectScrolledClipView(scrollView.contentView)
            updateSelectionState(lastSelectedIDs)
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            let lineH = ceil(21 * fontScale)
            guard row < rows.count else { return lineH }
            switch rows[row] {
            case .hunkHeader(_, let isFirst):
                return isFirst ? ceil(34 * fontScale) : ceil(42 * fontScale)
            case .unifiedLine(let line, _):
                guard lastSoftWrap else { return lineH }
                if let cached = wrappedRowHeightCache[row] { return cached }
                let colW = max(scrollView?.contentView.bounds.width ?? tableView.bounds.width, 320)
                let gutterW = ceil(94 * max(1.0, fontScale))
                let codeX = gutterW + ceil(24 * max(1.0, fontScale * 0.95))
                let availW = max(120, colW - codeX - 16)
                let measured = measureWrappedHeight(text: line.text, availableWidth: availW, minHeight: lineH)
                wrappedRowHeightCache[row] = measured
                return measured
            case .splitPair(let left, let right, _):
                guard lastSoftWrap else { return lineH }
                if let cached = wrappedRowHeightCache[row] { return cached }
                let colW = max(scrollView?.contentView.bounds.width ?? tableView.bounds.width, 320)
                let halfW = floor(colW / 2)
                let halfGutterW = ceil(46 * max(1.0, fontScale))
                let availW = max(80, halfW - halfGutterW - 18)
                let leftH = left.map { measureWrappedHeight(text: $0.text, availableWidth: availW, minHeight: lineH) } ?? lineH
                let rightH = right.map { measureWrappedHeight(text: $0.text, availableWidth: availW, minHeight: lineH) } ?? lineH
                let measured = max(leftH, rightH)
                wrappedRowHeightCache[row] = measured
                return measured
            }
        }

        private func measureWrappedHeight(text: String, availableWidth: CGFloat, minHeight: CGFloat) -> CGFloat {
            let expanded = text.replacingOccurrences(of: "\t", with: "    ")
            if expanded.isEmpty { return minHeight }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byCharWrapping
            let rect = NSString(string: expanded).boundingRect(
                with: NSSize(width: availableWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: codeFont, .paragraphStyle: style]
            )
            return max(minHeight, ceil(rect.height) + ceil(5 * fontScale))
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < rows.count else { return nil }
            let isDark = tableView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let needle = lastSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let isActiveMatch = (lastActiveMatchRowIndex == row)

            switch rows[row] {
            case .hunkHeader(let hunk, let isFirst):
                let id = NSUserInterfaceItemIdentifier("HunkHeaderCell")
                let cell = (tableView.makeView(withIdentifier: id, owner: self) as? HunkHeaderCellView)
                    ?? HunkHeaderCellView(identifier: id)

                let selectedInHunk = hunk.lines.reduce(0) { acc, l in
                    acc + (lastSelectedIDs.contains(l.id) ? 1 : 0)
                }

                cell.configure(
                    hunk: hunk,
                    isFirst: isFirst,
                    isInteractive: parent.isInteractive,
                    isStaged: parent.diff.isStaged,
                    isHighlightedHunk: lastHunkJumpNonce > 0 && lastActiveHunkRowIndex == row,
                    selectedCount: selectedInHunk,
                    fontScale: fontScale,
                    onPrimaryAction: { [weak self] in
                        guard let self else { return }
                        if selectedInHunk > 0 {
                            self.parent.onApplySelectedLines?(hunk)
                        } else {
                            self.parent.onStageHunk?(hunk)
                        }
                    },
                    onDiscardAction: { [weak self] in
                        self?.parent.onDiscardHunk?(hunk)
                    }
                )
                return cell

            case .unifiedLine(let line, let hunk):
                let id = NSUserInterfaceItemIdentifier("UnifiedLineCell")
                let cell = (tableView.makeView(withIdentifier: id, owner: self) as? UnifiedDiffLineCellView)
                    ?? UnifiedDiffLineCellView(identifier: id)

                let isSelected = lastSelectedIDs.contains(line.id)
                let isSearchHit = !needle.isEmpty && line.text.localizedCaseInsensitiveContains(needle)
                cell.configure(
                    line: line,
                    language: language,
                    codeFont: codeFont,
                    gutterFont: gutterFont,
                    signFont: signFont,
                    fontScale: fontScale,
                    isDark: isDark,
                    softWrap: lastSoftWrap,
                    isInteractive: parent.isInteractive && (line.kind == .addition || line.kind == .deletion),
                    isSelected: isSelected,
                    isSearchHit: isSearchHit,
                    isActiveSearchHit: isSearchHit && isActiveMatch,
                    onFocusRow: { [weak self, weak tableView] in
                        self?.lastFocusedRowIndex = row
                        if let tableView {
                            tableView.window?.makeFirstResponder(tableView)
                        }
                    },
                    onToggleSelect: { [weak self] shiftHeld in
                        self?.lastFocusedRowIndex = row
                        self?.handleLineClick(line: line, hunk: hunk, shiftHeld: shiftHeld)
                    }
                )
                return cell

            case .splitPair(let left, let right, let hunk):
                let id = NSUserInterfaceItemIdentifier("SplitLineCell")
                let cell = (tableView.makeView(withIdentifier: id, owner: self) as? SplitDiffLineCellView)
                    ?? SplitDiffLineCellView(identifier: id)

                let leftSel = left.map { lastSelectedIDs.contains($0.id) } ?? false
                let rightSel = right.map { lastSelectedIDs.contains($0.id) } ?? false
                let leftHit = !needle.isEmpty && (left?.text.localizedCaseInsensitiveContains(needle) ?? false)
                let rightHit = !needle.isEmpty && (right?.text.localizedCaseInsensitiveContains(needle) ?? false)
                cell.configure(
                    left: left,
                    right: right,
                    language: language,
                    codeFont: codeFont,
                    gutterFont: gutterFont,
                    fontScale: fontScale,
                    isDark: isDark,
                    softWrap: lastSoftWrap,
                    isInteractive: parent.isInteractive,
                    leftSelected: leftSel,
                    rightSelected: rightSel,
                    leftSearchHit: leftHit,
                    rightSearchHit: rightHit,
                    isActiveSearchHit: (leftHit || rightHit) && isActiveMatch,
                    onFocusRow: { [weak self, weak tableView] in
                        self?.lastFocusedRowIndex = row
                        if let tableView {
                            tableView.window?.makeFirstResponder(tableView)
                        }
                    },
                    onToggleLine: { [weak self] line, shiftHeld in
                        self?.lastFocusedRowIndex = row
                        self?.handleLineClick(line: line, hunk: hunk, shiftHeld: shiftHeld)
                    }
                )
                return cell
            }
        }

        private func handleLineClick(line: DiffLine, hunk: DiffHunk, shiftHeld: Bool) {
            guard parent.isInteractive else { return }
            guard line.kind == .addition || line.kind == .deletion else { return }

            var next = lastSelectedIDs
            // Keep line selections scoped to one hunk at a time for clean patch application
            if let prevHunk = lastClickedHunkID, prevHunk != hunk.id {
                next.removeAll()
            }

            if shiftHeld, let anchorID = lastClickedLineID {
                let low = min(anchorID, line.id)
                let high = max(anchorID, line.id)
                for l in hunk.lines where (l.kind == .addition || l.kind == .deletion) && l.id >= low && l.id <= high {
                    next.insert(l.id)
                }
            } else {
                if next.contains(line.id) {
                    next.remove(line.id)
                } else {
                    next.insert(line.id)
                }
            }

            lastClickedLineID = line.id
            lastClickedHunkID = hunk.id
            parent.selectedLineIDs = next
            updateSelectionState(next)
        }

        // MARK: - Copy & Context Menu (P0-4)

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let tableView else { return }
            let row = tableView.clickedRow
            guard row >= 0 && row < rows.count else { return }
            contextRowIndex = row

            switch rows[row] {
            case .unifiedLine, .splitPair:
                let copyLineItem = NSMenuItem(title: "复制此行代码", action: #selector(handleCopyClickedLine), keyEquivalent: "")
                copyLineItem.target = self
                menu.addItem(copyLineItem)

                if !lastSelectedIDs.isEmpty {
                    let copySelItem = NSMenuItem(title: "复制选中行（\(lastSelectedIDs.count) 行）", action: #selector(handleCopySelectedLines), keyEquivalent: "")
                    copySelItem.target = self
                    menu.addItem(copySelItem)
                }

                menu.addItem(.separator())

                let copyHunkItem = NSMenuItem(title: "复制整个改动块 (Hunk)", action: #selector(handleCopyHunk), keyEquivalent: "")
                copyHunkItem.target = self
                menu.addItem(copyHunkItem)

            case .hunkHeader:
                let copyHunkItem = NSMenuItem(title: "复制整个改动块 (Hunk)", action: #selector(handleCopyHunk), keyEquivalent: "")
                copyHunkItem.target = self
                menu.addItem(copyHunkItem)
            }
        }

        func copySelectionOrFocusedLine() {
            if !lastSelectedIDs.isEmpty {
                copySelectedLines()
                return
            }
            if let row = lastFocusedRowIndex, row >= 0 && row < rows.count {
                copyLine(at: row)
            }
        }

        @objc private func handleCopyClickedLine() {
            guard contextRowIndex >= 0 && contextRowIndex < rows.count else { return }
            copyLine(at: contextRowIndex)
        }

        @objc private func handleCopySelectedLines() {
            copySelectedLines()
        }

        @objc private func handleCopyHunk() {
            guard contextRowIndex >= 0 && contextRowIndex < rows.count else { return }
            let targetHunk: DiffHunk
            switch rows[contextRowIndex] {
            case .hunkHeader(let hunk, _): targetHunk = hunk
            case .unifiedLine(_, let hunk): targetHunk = hunk
            case .splitPair(_, _, let hunk): targetHunk = hunk
            }
            let text = targetHunk.lines
                .filter { $0.kind != .noNewline }
                .map(\.text)
                .joined(separator: "\n")
            writePasteboard(text, feedback: "已复制整个改动块（\(targetHunk.lines.count) 行）")
        }

        private func copyLine(at row: Int) {
            let text: String?
            switch rows[row] {
            case .unifiedLine(let line, _):
                text = line.text
            case .splitPair(let left, let right, _):
                text = right?.text ?? left?.text
            case .hunkHeader(let hunk, _):
                text = hunk.header
            }
            if let text {
                writePasteboard(text, feedback: "已复制此行代码")
            }
        }

        private func copySelectedLines() {
            var collected: [String] = []
            for hunk in parent.diff.hunks {
                for line in hunk.lines where lastSelectedIDs.contains(line.id) {
                    collected.append(line.text)
                }
            }
            guard !collected.isEmpty else { return }
            writePasteboard(collected.joined(separator: "\n"), feedback: "已复制 \(collected.count) 行代码")
        }

        private func writePasteboard(_ text: String, feedback: String) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            parent.onCopied?(feedback)
        }
    }
}

// MARK: - Custom NSTableView for ⌘C Copy

private final class DiffTableView: NSTableView {
    var onCopyShortcut: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == [.command], event.charactersIgnoringModifiers?.lowercased() == "c",
           window?.firstResponder === self {
            onCopyShortcut?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc func copy(_ sender: Any?) {
        onCopyShortcut?()
    }
}

// MARK: - Hunk Header AppKit Cell

private final class HunkHeaderCellView: NSTableCellView {
    private let bgView = NSView()
    private let activeAccentBar = NSView()
    private let topDivider = NSView()
    private let bottomDivider = NSView()
    private let rangeLabel = NSTextField(labelWithString: "")
    private let contextLabel = NSTextField(labelWithString: "")
    private let primaryButton = PillActionButton()
    private let discardButton = PillActionButton()

    private var onPrimary: (() -> Void)?
    private var onDiscard: (() -> Void)?
    private var isFirstHunk: Bool = true
    private var fontScale: CGFloat = 1.0

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        wantsLayer = true
        bgView.wantsLayer = true
        activeAccentBar.wantsLayer = true
        topDivider.wantsLayer = true
        bottomDivider.wantsLayer = true

        rangeLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        rangeLabel.textColor = VeinTheme.nsAccent
        rangeLabel.lineBreakMode = .byTruncatingTail

        contextLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        contextLabel.textColor = VeinTheme.nsTextSecondary
        contextLabel.lineBreakMode = .byTruncatingTail

        primaryButton.target = self
        primaryButton.action = #selector(didTapPrimary)

        discardButton.target = self
        discardButton.action = #selector(didTapDiscard)

        addSubview(bgView)
        bgView.addSubview(activeAccentBar)
        bgView.addSubview(topDivider)
        bgView.addSubview(bottomDivider)
        bgView.addSubview(rangeLabel)
        bgView.addSubview(contextLabel)
        bgView.addSubview(discardButton)
        bgView.addSubview(primaryButton)
    }

    @objc private func didTapPrimary() { onPrimary?() }
    @objc private func didTapDiscard() { onDiscard?() }

    func configure(
        hunk: DiffHunk,
        isFirst: Bool,
        isInteractive: Bool,
        isStaged: Bool,
        isHighlightedHunk: Bool,
        selectedCount: Int,
        fontScale: CGFloat,
        onPrimaryAction: @escaping () -> Void,
        onDiscardAction: @escaping () -> Void
    ) {
        self.isFirstHunk = isFirst
        self.fontScale = fontScale
        self.onPrimary = onPrimaryAction
        self.onDiscard = onDiscardAction

        rangeLabel.font = NSFont.monospacedSystemFont(ofSize: 11 * fontScale, weight: .medium)
        contextLabel.font = NSFont.monospacedSystemFont(ofSize: 11 * fontScale, weight: .regular)

        bgView.layer?.backgroundColor = (
            isHighlightedHunk
                ? VeinTheme.nsAccent.withAlphaComponent(0.14)
                : VeinTheme.nsHunkHeaderBg
        ).cgColor
        activeAccentBar.isHidden = !isHighlightedHunk
        activeAccentBar.layer?.backgroundColor = VeinTheme.nsAccent.cgColor
        topDivider.layer?.backgroundColor = VeinTheme.nsHairline.cgColor
        bottomDivider.layer?.backgroundColor = VeinTheme.nsHairline.cgColor

        let shortRange = "@@ -\(hunk.oldStart),\(hunk.oldCount) +\(hunk.newStart),\(hunk.newCount) @@"
        rangeLabel.stringValue = shortRange
        contextLabel.stringValue = hunk.contextHeading

        primaryButton.isHidden = !isInteractive
        discardButton.isHidden = !isInteractive || isStaged || hunk.oldCount == 0

        if selectedCount > 0 {
            let verb = isStaged ? "取消暂存" : "暂存"
            primaryButton.configure(title: "\(verb) \(selectedCount) 行", style: .accent, fontScale: fontScale)
        } else {
            let verb = isStaged ? "取消此块" : "暂存此块"
            primaryButton.configure(title: verb, style: .neutral, fontScale: fontScale)
        }
        discardButton.configure(title: "放弃", style: .danger, fontScale: fontScale)

        needsLayout = true
    }

    override func layout() {
        super.layout()
        let topPad: CGFloat = isFirstHunk ? 0 : 8
        let barHeight = bounds.height - topPad
        bgView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        activeAccentBar.frame = NSRect(x: 0, y: 0, width: 3, height: barHeight)
        topDivider.frame = NSRect(x: 0, y: barHeight - 1, width: bounds.width, height: 1)
        bottomDivider.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)

        let visibleW = enclosingScrollView?.contentView.bounds.width ?? bounds.width
        var rightEdge = min(bounds.width, max(visibleW, 360)) - 12
        let btnH = ceil(21 * max(1.0, fontScale))

        if !primaryButton.isHidden {
            primaryButton.sizeToFit()
            let w = primaryButton.frame.width + ceil(16 * max(1.0, fontScale))
            primaryButton.frame = NSRect(x: rightEdge - w, y: (barHeight - btnH) / 2, width: w, height: btnH)
            rightEdge -= (w + 6)
        }
        if !discardButton.isHidden {
            discardButton.sizeToFit()
            let w = discardButton.frame.width + ceil(14 * max(1.0, fontScale))
            discardButton.frame = NSRect(x: rightEdge - w, y: (barHeight - btnH) / 2, width: w, height: btnH)
            rightEdge -= (w + 10)
        }

        rangeLabel.sizeToFit()
        let labelH = ceil(16 * fontScale)
        let rangeW = min(rangeLabel.frame.width + 4, ceil(210 * fontScale))
        rangeLabel.frame = NSRect(x: 14, y: (barHeight - labelH) / 2, width: rangeW, height: labelH)

        let ctxX = 14 + rangeW + 10
        let ctxW = max(0, rightEdge - ctxX - 8)
        contextLabel.frame = NSRect(x: ctxX, y: (barHeight - labelH) / 2, width: ctxW, height: labelH)
    }
}

private final class PillActionButton: NSButton {
    enum Style { case neutral, accent, danger }
    private var currentStyle: Style = .neutral
    private var fontScale: CGFloat = 1.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 5
        font = NSFont.systemFont(ofSize: 11, weight: .medium)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, style: Style, fontScale: CGFloat = 1.0) {
        self.title = title
        self.currentStyle = style
        self.fontScale = fontScale
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        switch currentStyle {
        case .neutral:
            layer?.backgroundColor = VeinTheme.nsElevated.cgColor
            layer?.borderWidth = 1
            layer?.borderColor = VeinTheme.nsHairline.cgColor
            contentTintColor = VeinTheme.nsTextPrimary
        case .accent:
            layer?.backgroundColor = VeinTheme.nsAccent.withAlphaComponent(0.22).cgColor
            layer?.borderWidth = 1
            layer?.borderColor = VeinTheme.nsAccent.withAlphaComponent(0.45).cgColor
            contentTintColor = VeinTheme.nsAccent
        case .danger:
            layer?.backgroundColor = VeinTheme.nsDelBg.cgColor
            layer?.borderWidth = 1
            layer?.borderColor = VeinTheme.nsDelText.withAlphaComponent(0.3).cgColor
            contentTintColor = VeinTheme.nsDelText
        }
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.8 * fontScale, weight: .medium),
                .foregroundColor: contentTintColor ?? VeinTheme.nsTextPrimary
            ]
        )
    }
}

// MARK: - Unified Diff Line AppKit Cell (Direct CoreGraphics Draw for 120Hz Speed)

private final class UnifiedDiffLineCellView: NSTableCellView {
    private var line: DiffLine?
    private var attributedCode: NSAttributedString?
    private var codeFont: NSFont = NSFont.monospacedSystemFont(ofSize: 12.2, weight: .regular)
    private var gutterFont: NSFont = NSFont.monospacedDigitSystemFont(ofSize: 10.8, weight: .regular)
    private var signFont: NSFont = NSFont.monospacedSystemFont(ofSize: 12.0, weight: .semibold)
    private var fontScale: CGFloat = 1.0
    private var softWrap: Bool = false
    private var isInteractive: Bool = false
    private var isSelectedLine: Bool = false
    private var isSearchHit: Bool = false
    private var isActiveSearchHit: Bool = false
    private var onFocusRow: (() -> Void)?
    private var onToggleSelect: ((Bool) -> Void)?

    private var gutterWidth: CGFloat { ceil(94 * max(1.0, fontScale)) }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override var isOpaque: Bool { true }

    required init?(coder: NSCoder) { fatalError() }

    func configure(
        line: DiffLine,
        language: SyntaxHighlighter.Language,
        codeFont: NSFont,
        gutterFont: NSFont,
        signFont: NSFont,
        fontScale: CGFloat,
        isDark: Bool,
        softWrap: Bool,
        isInteractive: Bool,
        isSelected: Bool,
        isSearchHit: Bool,
        isActiveSearchHit: Bool,
        onFocusRow: @escaping () -> Void,
        onToggleSelect: @escaping (Bool) -> Void
    ) {
        self.line = line
        self.codeFont = codeFont
        self.gutterFont = gutterFont
        self.signFont = signFont
        self.fontScale = fontScale
        self.softWrap = softWrap
        self.isInteractive = isInteractive
        self.isSelectedLine = isSelected
        self.isSearchHit = isSearchHit
        self.isActiveSearchHit = isActiveSearchHit
        self.onFocusRow = onFocusRow
        self.onToggleSelect = onToggleSelect

        let attr = SyntaxHighlighter.highlight(
            line: line.text.replacingOccurrences(of: "\t", with: "    "),
            language: language,
            font: codeFont,
            isDark: isDark
        )
        if !line.intraLineRanges.isEmpty && !line.text.contains("\t") {
            let hlColor = line.kind == .addition ? VeinTheme.nsAddIntraBg : VeinTheme.nsDelIntraBg
            let maxLen = attr.length
            for span in line.intraLineRanges {
                if span.start >= 0 && span.start + span.length <= maxLen {
                    attr.addAttribute(.backgroundColor, value: hlColor, range: NSRange(location: span.start, length: span.length))
                }
            }
        }
        if softWrap, attr.length > 0 {
            let wrapStyle = NSMutableParagraphStyle()
            wrapStyle.lineBreakMode = .byCharWrapping
            attr.addAttribute(.paragraphStyle, value: wrapStyle, range: NSRange(location: 0, length: attr.length))
        }
        self.attributedCode = attr
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onFocusRow?()
        if isInteractive {
            let shift = event.modifierFlags.contains(.shift)
            onToggleSelect?(shift)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let line else { return }

        let rowBg: NSColor
        let gutterBg: NSColor
        let sign: String
        let signColor: NSColor

        if isSelectedLine {
            rowBg = VeinTheme.nsSelectedLineBg
            gutterBg = VeinTheme.nsAccent.withAlphaComponent(0.28)
        } else if isActiveSearchHit {
            rowBg = VeinTheme.nsModText.withAlphaComponent(0.28)
            gutterBg = VeinTheme.nsModText.withAlphaComponent(0.32)
        } else if isSearchHit {
            rowBg = VeinTheme.nsModText.withAlphaComponent(0.13)
            gutterBg = VeinTheme.nsModText.withAlphaComponent(0.16)
        } else {
            switch line.kind {
            case .addition:
                rowBg = VeinTheme.nsAddBg
                gutterBg = VeinTheme.nsAddGutterBg
            case .deletion:
                rowBg = VeinTheme.nsDelBg
                gutterBg = VeinTheme.nsDelGutterBg
            case .context, .noNewline:
                rowBg = VeinTheme.nsCanvas
                gutterBg = VeinTheme.nsCanvas
            }
        }

        switch line.kind {
        case .addition:
            sign = "+"
            signColor = VeinTheme.nsAddText
        case .deletion:
            sign = "-"
            signColor = VeinTheme.nsDelText
        case .context:
            sign = " "
            signColor = VeinTheme.nsTextMuted
        case .noNewline:
            sign = "\\"
            signColor = VeinTheme.nsTextMuted
        }

        rowBg.setFill()
        bounds.fill()

        gutterBg.setFill()
        NSRect(x: 0, y: 0, width: gutterWidth, height: bounds.height).fill()

        if isSelectedLine {
            VeinTheme.nsAccent.setFill()
            NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
        } else if isActiveSearchHit {
            VeinTheme.nsModText.setFill()
            NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
        }

        VeinTheme.nsHairline.setFill()
        NSRect(x: gutterWidth - 1, y: 0, width: 1, height: bounds.height).fill()

        let numStyle = NSMutableParagraphStyle()
        numStyle.alignment = .right
        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: gutterFont,
            .foregroundColor: isSelectedLine ? VeinTheme.nsTextPrimary : VeinTheme.nsTextMuted,
            .paragraphStyle: numStyle
        ]

        let singleLineH = ceil(21 * fontScale)
        let numH = ceil(gutterFont.ascender - gutterFont.descender + 2)
        let codeH = ceil(codeFont.ascender - codeFont.descender + 2)
        let topOffset: CGFloat = softWrap ? max(2, (singleLineH - codeH) / 2) : (bounds.height - codeH) / 2
        let numY: CGFloat = softWrap ? max(2, (singleLineH - numH) / 2) : (bounds.height - numH) / 2

        let colW = floor((gutterWidth - 14) / 2)
        if let oldN = line.oldLineNumber {
            NSString(string: "\(oldN)").draw(in: NSRect(x: 4, y: numY, width: colW, height: numH), withAttributes: numAttrs)
        }
        if let newN = line.newLineNumber {
            NSString(string: "\(newN)").draw(in: NSRect(x: 8 + colW, y: numY, width: colW, height: numH), withAttributes: numAttrs)
        }

        let signAttrs: [NSAttributedString.Key: Any] = [
            .font: signFont,
            .foregroundColor: signColor
        ]
        NSString(string: sign).draw(at: NSPoint(x: gutterWidth + 8, y: topOffset), withAttributes: signAttrs)

        let codeX = gutterWidth + ceil(24 * max(1.0, fontScale * 0.95))
        if let attributedCode {
            if softWrap {
                let codeRect = NSRect(
                    x: codeX,
                    y: topOffset,
                    width: max(80, bounds.width - codeX - 16),
                    height: max(codeH, bounds.height - topOffset)
                )
                attributedCode.draw(with: codeRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
            } else {
                attributedCode.draw(at: NSPoint(x: codeX, y: topOffset))
            }
        }
    }
}

// MARK: - Split (Side-by-Side) Diff Line AppKit Cell

private final class SplitDiffLineCellView: NSTableCellView {
    private var leftLine: DiffLine?
    private var rightLine: DiffLine?
    private var leftAttr: NSAttributedString?
    private var rightAttr: NSAttributedString?
    private var codeFont: NSFont = NSFont.monospacedSystemFont(ofSize: 12.2, weight: .regular)
    private var gutterFont: NSFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
    private var fontScale: CGFloat = 1.0
    private var softWrap: Bool = false
    private var isInteractive: Bool = false
    private var leftSelected: Bool = false
    private var rightSelected: Bool = false
    private var leftSearchHit: Bool = false
    private var rightSearchHit: Bool = false
    private var isActiveSearchHit: Bool = false
    private var onFocusRow: (() -> Void)?
    private var onToggleLine: ((DiffLine, Bool) -> Void)?

    private var halfGutterWidth: CGFloat { ceil(46 * max(1.0, fontScale)) }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override var isOpaque: Bool { true }

    required init?(coder: NSCoder) { fatalError() }

    func configure(
        left: DiffLine?,
        right: DiffLine?,
        language: SyntaxHighlighter.Language,
        codeFont: NSFont,
        gutterFont: NSFont,
        fontScale: CGFloat,
        isDark: Bool,
        softWrap: Bool,
        isInteractive: Bool,
        leftSelected: Bool,
        rightSelected: Bool,
        leftSearchHit: Bool,
        rightSearchHit: Bool,
        isActiveSearchHit: Bool,
        onFocusRow: @escaping () -> Void,
        onToggleLine: @escaping (DiffLine, Bool) -> Void
    ) {
        self.leftLine = left
        self.rightLine = right
        self.codeFont = codeFont
        self.gutterFont = gutterFont
        self.fontScale = fontScale
        self.softWrap = softWrap
        self.isInteractive = isInteractive
        self.leftSelected = leftSelected
        self.rightSelected = rightSelected
        self.leftSearchHit = leftSearchHit
        self.rightSearchHit = rightSearchHit
        self.isActiveSearchHit = isActiveSearchHit
        self.onFocusRow = onFocusRow
        self.onToggleLine = onToggleLine

        self.leftAttr = left.map { makeAttr(for: $0, language: language, font: codeFont, isDark: isDark, softWrap: softWrap) }
        self.rightAttr = right.map { makeAttr(for: $0, language: language, font: codeFont, isDark: isDark, softWrap: softWrap) }
        needsDisplay = true
    }

    private func makeAttr(
        for line: DiffLine,
        language: SyntaxHighlighter.Language,
        font: NSFont,
        isDark: Bool,
        softWrap: Bool
    ) -> NSAttributedString {
        let attr = SyntaxHighlighter.highlight(
            line: line.text.replacingOccurrences(of: "\t", with: "    "),
            language: language,
            font: font,
            isDark: isDark
        )
        if !line.intraLineRanges.isEmpty && !line.text.contains("\t") {
            let hlColor = line.kind == .addition ? VeinTheme.nsAddIntraBg : VeinTheme.nsDelIntraBg
            let maxLen = attr.length
            for span in line.intraLineRanges where span.start >= 0 && span.start + span.length <= maxLen {
                attr.addAttribute(.backgroundColor, value: hlColor, range: NSRange(location: span.start, length: span.length))
            }
        }
        if softWrap, attr.length > 0 {
            let wrapStyle = NSMutableParagraphStyle()
            wrapStyle.lineBreakMode = .byCharWrapping
            attr.addAttribute(.paragraphStyle, value: wrapStyle, range: NSRange(location: 0, length: attr.length))
        }
        return attr
    }

    override func mouseDown(with event: NSEvent) {
        onFocusRow?()
        guard isInteractive else {
            super.mouseDown(with: event)
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        let midX = bounds.width / 2
        let shift = event.modifierFlags.contains(.shift)
        if pt.x < midX {
            if let l = leftLine, l.kind == .deletion {
                onToggleLine?(l, shift)
            }
        } else {
            if let r = rightLine, r.kind == .addition {
                onToggleLine?(r, shift)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let midX = floor(bounds.width / 2)
        drawHalf(
            rect: NSRect(x: 0, y: 0, width: midX, height: bounds.height),
            line: leftLine,
            attr: leftAttr,
            isLeft: true,
            isSelected: leftSelected,
            isSearchHit: leftSearchHit
        )
        drawHalf(
            rect: NSRect(x: midX, y: 0, width: bounds.width - midX, height: bounds.height),
            line: rightLine,
            attr: rightAttr,
            isLeft: false,
            isSelected: rightSelected,
            isSearchHit: rightSearchHit
        )

        VeinTheme.nsHairline.setFill()
        NSRect(x: midX, y: 0, width: 1, height: bounds.height).fill()
    }

    private func drawHalf(rect: NSRect, line: DiffLine?, attr: NSAttributedString?, isLeft: Bool, isSelected: Bool, isSearchHit: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: rect)

        guard let line else {
            VeinTheme.nsMidPane.withAlphaComponent(0.55).setFill()
            rect.fill()
            ctx.restoreGState()
            return
        }

        let rowBg: NSColor
        let gutterBg: NSColor
        if isSelected {
            rowBg = VeinTheme.nsSelectedLineBg
            gutterBg = VeinTheme.nsAccent.withAlphaComponent(0.28)
        } else if isSearchHit && isActiveSearchHit {
            rowBg = VeinTheme.nsModText.withAlphaComponent(0.28)
            gutterBg = VeinTheme.nsModText.withAlphaComponent(0.32)
        } else if isSearchHit {
            rowBg = VeinTheme.nsModText.withAlphaComponent(0.13)
            gutterBg = VeinTheme.nsModText.withAlphaComponent(0.16)
        } else if line.kind == .deletion {
            rowBg = VeinTheme.nsDelBg
            gutterBg = VeinTheme.nsDelGutterBg
        } else if line.kind == .addition {
            rowBg = VeinTheme.nsAddBg
            gutterBg = VeinTheme.nsAddGutterBg
        } else {
            rowBg = VeinTheme.nsCanvas
            gutterBg = VeinTheme.nsCanvas
        }

        rowBg.setFill()
        rect.fill()

        gutterBg.setFill()
        NSRect(x: rect.minX, y: 0, width: halfGutterWidth, height: rect.height).fill()

        if isSelected {
            VeinTheme.nsAccent.setFill()
            NSRect(x: rect.minX, y: 0, width: 3, height: rect.height).fill()
        } else if isSearchHit && isActiveSearchHit {
            VeinTheme.nsModText.setFill()
            NSRect(x: rect.minX, y: 0, width: 3, height: rect.height).fill()
        }

        VeinTheme.nsHairline.setFill()
        NSRect(x: rect.minX + halfGutterWidth - 1, y: 0, width: 1, height: rect.height).fill()

        let numStyle = NSMutableParagraphStyle()
        numStyle.alignment = .right
        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: gutterFont,
            .foregroundColor: isSelected ? VeinTheme.nsTextPrimary : VeinTheme.nsTextMuted,
            .paragraphStyle: numStyle
        ]

        let singleLineH = ceil(21 * fontScale)
        let lineNum = isLeft ? line.oldLineNumber : line.newLineNumber
        let numH = ceil(gutterFont.ascender - gutterFont.descender + 2)
        let codeH = ceil(codeFont.ascender - codeFont.descender + 2)
        let numY: CGFloat = softWrap ? max(2, (singleLineH - numH) / 2) : (rect.height - numH) / 2
        let codeY: CGFloat = softWrap ? max(2, (singleLineH - codeH) / 2) : (rect.height - codeH) / 2

        if let n = lineNum {
            NSString(string: "\(n)").draw(
                in: NSRect(x: rect.minX + 4, y: numY, width: halfGutterWidth - 10, height: numH),
                withAttributes: numAttrs
            )
        }

        if let attr {
            if softWrap {
                let codeRect = NSRect(
                    x: rect.minX + halfGutterWidth + 10,
                    y: codeY,
                    width: max(60, rect.width - halfGutterWidth - 18),
                    height: max(codeH, rect.height - codeY)
                )
                attr.draw(with: codeRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
            } else {
                attr.draw(at: NSPoint(x: rect.minX + halfGutterWidth + 10, y: codeY))
            }
        }

        ctx.restoreGState()
    }
}
