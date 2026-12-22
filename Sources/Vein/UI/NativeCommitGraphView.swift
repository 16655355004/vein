import SwiftUI
import AppKit

/// High-performance AppKit NSTableView-backed Commit History & Topological Graph view.
/// Draws crisp anti-aliased Bezier graph rails directly in CoreGraphics at 120Hz.
struct NativeCommitGraphView: NSViewRepresentable {
    let rows: [GraphRowLayout]
    let selectedHash: String?
    let scrollRequestID: Int
    var uncommittedChangesCount: Int = 0
    var onSelectUncommitted: (() -> Void)? = nil
    let onSelect: (CommitSummary) -> Void
    let onCopySHA: (CommitSummary) -> Void
    let onCopySubject: (CommitSummary) -> Void
    let onCheckout: (CommitSummary) -> Void
    let onCreateBranch: (CommitSummary) -> Void
    let onCreateWorktree: (CommitSummary) -> Void
    let onCreateTag: (CommitSummary) -> Void
    let onCherryPick: (CommitSummary) -> Void
    let onRevert: (CommitSummary) -> Void
    let onReset: (CommitSummary, ResetMode) -> Void

    /// P2-1: 从作者名提取 1-2 位首字母（中文取首字，英文取首尾词首字母）。
    static func authorInitials(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "?" }
        if let firstScalar = trimmed.unicodeScalars.first, firstScalar.value >= 0x4E00 && firstScalar.value <= 0x9FFF {
            return String(trimmed.prefix(1))
        }
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "-" || $0 == "." })
        if parts.count >= 2, let a = parts.first?.first, let b = parts.last?.first {
            return String([a, b]).uppercased()
        }
        return String(trimmed.prefix(1)).uppercased()
    }

    /// P2-1: 基于稳定 FNV-1a 哈希将作者名映射到固定色板索引。
    static func authorColorIndex(for name: String) -> Int {
        var hash: UInt64 = 14695981039346656037
        for byte in name.lowercased().utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return Int(hash % UInt64(max(1, VeinTheme.graphLaneColors.count)))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = VeinTheme.nsMidPane

        let tableView = NSTableView()
        tableView.headerView = nil
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.selectionHighlightStyle = .none
        tableView.backgroundColor = VeinTheme.nsMidPane
        tableView.style = .plain
        tableView.rowHeight = 46

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("commitCol"))
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        let menu = NSMenu()
        menu.delegate = context.coordinator
        tableView.menu = menu

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.scrollView = scrollView
        context.coordinator.updateData(
            rows: rows,
            selectedHash: selectedHash,
            scrollRequestID: scrollRequestID,
            uncommittedCount: uncommittedChangesCount,
            fontScale: context.environment.veinFontScale,
            isInitialAttach: true
        )
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        scrollView.backgroundColor = VeinTheme.nsMidPane
        context.coordinator.tableView?.backgroundColor = VeinTheme.nsMidPane
        context.coordinator.updateData(
            rows: rows,
            selectedHash: selectedHash,
            scrollRequestID: scrollRequestID,
            uncommittedCount: uncommittedChangesCount,
            fontScale: context.environment.veinFontScale,
            isInitialAttach: false
        )
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var parent: NativeCommitGraphView
        weak var tableView: NSTableView?
        weak var scrollView: NSScrollView?
        var rows: [GraphRowLayout] = []
        var selectedHash: String?
        var uncommittedCount: Int = 0
        var fontScale: CGFloat = 1.0
        private var lastFingerprint: Int = 0
        private var lastHandledScrollRequestID: Int = 0
        private var contextCommit: CommitSummary?
        private var isSyncingSelection = false

        private var hasUncommittedRow: Bool { uncommittedCount > 0 }
        private var commitRowOffset: Int { hasUncommittedRow ? 1 : 0 }

        init(parent: NativeCommitGraphView) {
            self.parent = parent
        }

        func updateData(rows: [GraphRowLayout], selectedHash: String?, scrollRequestID: Int, uncommittedCount: Int, fontScale: CGFloat, isInitialAttach: Bool) {
            let newFingerprint = rows.count ^ (rows.first?.commit.hash.hashValue ?? 0) ^ (rows.last?.commit.hash.hashValue ?? 0) ^ (uncommittedCount &* 31)
            let dataChanged = newFingerprint != lastFingerprint || rows.count != self.rows.count || uncommittedCount != self.uncommittedCount
            let selChanged = selectedHash != self.selectedHash
            let scaleChanged = abs(fontScale - self.fontScale) > 0.001 || isInitialAttach
            let shouldScroll = (scrollRequestID > 0 && scrollRequestID != lastHandledScrollRequestID) || (isInitialAttach && scrollRequestID > 0)

            self.rows = rows
            self.selectedHash = selectedHash
            self.uncommittedCount = uncommittedCount
            self.fontScale = fontScale
            self.lastFingerprint = newFingerprint
            if shouldScroll {
                self.lastHandledScrollRequestID = scrollRequestID
            }

            guard let tableView else { return }
            if scaleChanged {
                tableView.rowHeight = ceil(46 * fontScale)
            }
            if dataChanged || scaleChanged {
                tableView.reloadData()
            } else if selChanged {
                let visible = tableView.rows(in: tableView.visibleRect)
                if visible.length > 0 {
                    tableView.reloadData(
                        forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)),
                        columnIndexes: IndexSet(integer: 0)
                    )
                }
            }

            // P1-2: 同步 NSTableView 选中行以原生支持 ↑/↓ 方向键导航
            if let hash = selectedHash, let idx = rows.firstIndex(where: { $0.commit.hash == hash }) {
                let tableIdx = idx + commitRowOffset
                if tableView.selectedRow != tableIdx {
                    isSyncingSelection = true
                    tableView.selectRowIndexes(IndexSet(integer: tableIdx), byExtendingSelection: false)
                    isSyncingSelection = false
                }
            } else if tableView.selectedRow != -1 {
                isSyncingSelection = true
                tableView.deselectAll(nil)
                isSyncingSelection = false
            }

            if shouldScroll, let targetHash = selectedHash {
                scrollToCommit(hash: targetHash)
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let tableView else { return }
            let row = tableView.selectedRow
            if hasUncommittedRow && row == 0 {
                parent.onSelectUncommitted?()
                return
            }
            let commitIdx = row - commitRowOffset
            guard commitIdx >= 0 && commitIdx < rows.count else { return }
            let commit = rows[commitIdx].commit
            if commit.hash != selectedHash {
                selectedHash = commit.hash
                parent.onSelect(commit)
                let visible = tableView.rows(in: tableView.visibleRect)
                if visible.length > 0 {
                    tableView.reloadData(
                        forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)),
                        columnIndexes: IndexSet(integer: 0)
                    )
                }
            }
        }

        private func scrollToCommit(hash: String) {
            guard let commitIdx = rows.firstIndex(where: { $0.commit.hash == hash }) else { return }
            let rowIndex = commitIdx + commitRowOffset
            DispatchQueue.main.async { [weak self] in
                guard let self, let tableView = self.tableView, let scrollView = self.scrollView else { return }
                guard rowIndex < tableView.numberOfRows else { return }
                let rowRect = tableView.rect(ofRow: rowIndex)
                let visibleHeight = scrollView.contentView.bounds.height
                let maxY = max(0, tableView.bounds.height - visibleHeight)
                let centeredY = min(max(0, rowRect.midY - visibleHeight * 0.42), maxY)
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: centeredY))
                }
                scrollView.reflectScrolledClipView(scrollView.contentView)
                let visible = tableView.rows(in: tableView.visibleRect)
                if visible.length > 0 {
                    tableView.reloadData(
                        forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)),
                        columnIndexes: IndexSet(integer: 0)
                    )
                }
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count + commitRowOffset
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            if hasUncommittedRow && row == 0 {
                let id = NSUserInterfaceItemIdentifier("UncommittedGraphCell")
                let cell = (tableView.makeView(withIdentifier: id, owner: self) as? UncommittedGraphCellView)
                    ?? UncommittedGraphCellView(identifier: id)
                let targetCol = rows.first?.column ?? 0
                cell.configure(
                    changesCount: uncommittedCount,
                    targetColumn: targetCol,
                    fontScale: fontScale,
                    onClick: { [weak self] in
                        self?.parent.onSelectUncommitted?()
                    }
                )
                return cell
            }

            let commitIdx = row - commitRowOffset
            guard commitIdx >= 0 && commitIdx < rows.count else { return nil }
            let id = NSUserInterfaceItemIdentifier("CommitGraphCell")
            let cell = (tableView.makeView(withIdentifier: id, owner: self) as? CommitGraphCellView)
                ?? CommitGraphCellView(identifier: id)

            let layout = rows[commitIdx]
            cell.configure(
                layout: layout,
                isSelected: layout.commit.hash == selectedHash,
                connectFromUncommittedTop: hasUncommittedRow && commitIdx == 0,
                fontScale: fontScale,
                onClick: { [weak self, weak tableView] in
                    if let tableView {
                        tableView.window?.makeFirstResponder(tableView)
                        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                    }
                    self?.parent.onSelect(layout.commit)
                }
            )
            return cell
        }

        // MARK: - Context Menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let tableView else { return }
            let clickedRow = tableView.clickedRow
            if hasUncommittedRow && clickedRow == 0 { return }
            let commitIdx = clickedRow - commitRowOffset
            guard commitIdx >= 0 && commitIdx < rows.count else { return }
            let commit = rows[commitIdx].commit
            self.contextCommit = commit

            let copyItem = NSMenuItem(title: "复制提交哈希 (\(commit.shortHash))", action: #selector(handleCopySHA), keyEquivalent: "")
            copyItem.target = self
            menu.addItem(copyItem)

            let copyMsgItem = NSMenuItem(title: "复制提交说明", action: #selector(handleCopySubject), keyEquivalent: "")
            copyMsgItem.target = self
            menu.addItem(copyMsgItem)

            menu.addItem(.separator())

            let branchItem = NSMenuItem(title: "从此提交新建分支…", action: #selector(handleCreateBranch), keyEquivalent: "")
            branchItem.target = self
            menu.addItem(branchItem)

            let worktreeItem = NSMenuItem(title: "从此提交新建 Worktree…", action: #selector(handleCreateWorktree), keyEquivalent: "")
            worktreeItem.target = self
            menu.addItem(worktreeItem)

            let tagItem = NSMenuItem(title: "从此提交新建标签…", action: #selector(handleCreateTag), keyEquivalent: "")
            tagItem.target = self
            menu.addItem(tagItem)

            let checkoutItem = NSMenuItem(title: "检出此提交", action: #selector(handleCheckout), keyEquivalent: "")
            checkoutItem.target = self
            menu.addItem(checkoutItem)

            menu.addItem(.separator())

            let cherryItem = NSMenuItem(title: "拣选此提交 (Cherry-Pick)", action: #selector(handleCherryPick), keyEquivalent: "")
            cherryItem.target = self
            menu.addItem(cherryItem)

            let revertItem = NSMenuItem(title: "还原此提交 (Revert)", action: #selector(handleRevert), keyEquivalent: "")
            revertItem.target = self
            menu.addItem(revertItem)

            menu.addItem(.separator())

            let resetRoot = NSMenuItem(title: "重置当前分支到此提交", action: nil, keyEquivalent: "")
            let resetSubmenu = NSMenu()
            let softItem = NSMenuItem(title: "软重置 (Soft) — 保留改动在暂存区", action: #selector(handleResetSoft), keyEquivalent: "")
            softItem.target = self
            resetSubmenu.addItem(softItem)

            let mixedItem = NSMenuItem(title: "混合重置 (Mixed) — 保留改动在工作区", action: #selector(handleResetMixed), keyEquivalent: "")
            mixedItem.target = self
            resetSubmenu.addItem(mixedItem)

            resetSubmenu.addItem(.separator())

            let hardItem = NSMenuItem(title: "硬重置 (Hard)… — 丢弃所有未提交改动", action: #selector(handleResetHard), keyEquivalent: "")
            hardItem.target = self
            resetSubmenu.addItem(hardItem)

            resetRoot.submenu = resetSubmenu
            menu.addItem(resetRoot)
        }

        @objc private func handleCopySHA() { if let c = contextCommit { parent.onCopySHA(c) } }
        @objc private func handleCopySubject() { if let c = contextCommit { parent.onCopySubject(c) } }
        @objc private func handleCreateBranch() { if let c = contextCommit { parent.onCreateBranch(c) } }
        @objc private func handleCreateWorktree() { if let c = contextCommit { parent.onCreateWorktree(c) } }
        @objc private func handleCreateTag() { if let c = contextCommit { parent.onCreateTag(c) } }
        @objc private func handleCheckout() { if let c = contextCommit { parent.onCheckout(c) } }
        @objc private func handleCherryPick() { if let c = contextCommit { parent.onCherryPick(c) } }
        @objc private func handleRevert() { if let c = contextCommit { parent.onRevert(c) } }
        @objc private func handleResetSoft() { if let c = contextCommit { parent.onReset(c, .soft) } }
        @objc private func handleResetMixed() { if let c = contextCommit { parent.onReset(c, .mixed) } }
        @objc private func handleResetHard() { if let c = contextCommit { parent.onReset(c, .hard) } }
    }
}

// MARK: - Commit Graph AppKit Cell (Direct CoreGraphics Bezier Rails)

private final class UncommittedGraphCellView: NSTableCellView {
    private var changesCount: Int = 0
    private var targetColumn: Int = 0
    private var fontScale: CGFloat = 1.0
    private var onClick: (() -> Void)?

    private let laneSpacing: CGFloat = 13
    private let graphLeftPad: CGFloat = 14

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override var isOpaque: Bool { true }
    required init?(coder: NSCoder) { fatalError() }

    func configure(changesCount: Int, targetColumn: Int, fontScale: CGFloat, onClick: @escaping () -> Void) {
        self.changesCount = changesCount
        self.targetColumn = targetColumn
        self.fontScale = fontScale
        self.onClick = onClick
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        VeinTheme.nsMidPane.setFill()
        bounds.fill()

        let cardRect = bounds.insetBy(dx: 6, dy: 3)
        VeinTheme.nsModText.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: cardRect, xRadius: 7, yRadius: 7).fill()

        let nodeX = graphLeftPad + CGFloat(targetColumn) * laneSpacing
        let midY = bounds.height / 2
        let radius: CGFloat = 4.2

        // Dashed connector downward to HEAD commit
        ctx.saveGState()
        ctx.setStrokeColor(VeinTheme.nsModText.withAlphaComponent(0.75).cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineDash(phase: 0, lengths: [3, 2.5])
        ctx.move(to: CGPoint(x: nodeX, y: midY - radius - 1))
        ctx.addLine(to: CGPoint(x: nodeX, y: 0))
        ctx.strokePath()

        // Dashed circle node
        let dotRect = CGRect(x: nodeX - radius, y: midY - radius, width: radius * 2, height: radius * 2)
        ctx.setFillColor(VeinTheme.nsMidPane.cgColor)
        ctx.fillEllipse(in: dotRect.insetBy(dx: -1.5, dy: -1.5))
        ctx.setLineWidth(1.6)
        ctx.setLineDash(phase: 0, lengths: [2.5, 2])
        ctx.strokeEllipse(in: dotRect)
        ctx.restoreGState()

        let s = fontScale
        let contentX = max(graphLeftPad + CGFloat(targetColumn + 1) * laneSpacing + 8, 34)
        let maxRightX = bounds.width - 14
        let topTextY = bounds.height * 0.52
        let metaY = max(4, bounds.height * 0.12)

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.2 * s, weight: .semibold),
            .foregroundColor: VeinTheme.nsModText
        ]
        let titleStr = NSString(string: "未提交改动")
        let titleSize = titleStr.size(withAttributes: titleAttrs)
        titleStr.draw(at: NSPoint(x: contentX, y: topTextY - 1), withAttributes: titleAttrs)

        let badgeText = NSString(string: "\(changesCount) 个文件")
        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.8 * s, weight: .semibold),
            .foregroundColor: VeinTheme.nsModText
        ]
        let badgeSize = badgeText.size(withAttributes: badgeAttrs)
        let badgeW = badgeSize.width + 10
        let badgeH = ceil(15 * s)
        let badgeX = contentX + titleSize.width + 7
        if badgeX + badgeW < maxRightX {
            let badgeRect = NSRect(x: badgeX, y: topTextY - 0.5, width: badgeW, height: badgeH)
            VeinTheme.nsModText.withAlphaComponent(0.16).setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 4, yRadius: 4).fill()
            badgeText.draw(at: NSPoint(x: badgeX + 5, y: topTextY + (badgeH - badgeSize.height) / 2 - 0.5), withAttributes: badgeAttrs)
        }

        let subStyle = NSMutableParagraphStyle()
        subStyle.lineBreakMode = .byTruncatingTail
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.6 * s, weight: .regular),
            .foregroundColor: VeinTheme.nsTextMuted,
            .paragraphStyle: subStyle
        ]
        NSString(string: "点击前往「变更」页查看与提交").draw(
            in: NSRect(x: contentX, y: metaY, width: max(0, maxRightX - contentX), height: ceil(14 * s)),
            withAttributes: subAttrs
        )
    }
}

private final class CommitGraphCellView: NSTableCellView {
    private var layoutData: GraphRowLayout?
    private var isSelectedRow: Bool = false
    private var connectFromUncommittedTop: Bool = false
    private var fontScale: CGFloat = 1.0
    private var onClick: (() -> Void)?

    private let laneSpacing: CGFloat = 13
    private let graphLeftPad: CGFloat = 14

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override var isOpaque: Bool { true }

    required init?(coder: NSCoder) { fatalError() }

    func configure(layout: GraphRowLayout, isSelected: Bool, connectFromUncommittedTop: Bool = false, fontScale: CGFloat, onClick: @escaping () -> Void) {
        self.layoutData = layout
        self.isSelectedRow = isSelected
        self.connectFromUncommittedTop = connectFromUncommittedTop
        self.fontScale = fontScale
        self.onClick = onClick
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    private func laneX(_ col: Int) -> CGFloat {
        graphLeftPad + CGFloat(col) * laneSpacing
    }

    private func laneColor(_ index: Int) -> NSColor {
        let colors = VeinTheme.graphLaneColors
        return colors[abs(index) % colors.count]
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout = layoutData, let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Background (always fill full opaque base first to prevent corner artifacts during scroll)
        VeinTheme.nsMidPane.setFill()
        bounds.fill()
        if isSelectedRow {
            VeinTheme.nsSelectedRow.setFill()
            let insetRect = bounds.insetBy(dx: 6, dy: 2)
            NSBezierPath(roundedRect: insetRect, xRadius: 7, yRadius: 7).fill()
        }

        let midY = bounds.height / 2
        let topY = bounds.height
        let bottomY: CGFloat = 0

        ctx.saveGState()
        ctx.setLineWidth(1.75)
        ctx.setLineCap(.round)

        // 0. Dashed top connector from Uncommitted Changes virtual row
        if connectFromUncommittedTop {
            ctx.saveGState()
            let x = laneX(layout.column)
            ctx.setStrokeColor(VeinTheme.nsModText.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(1.6)
            ctx.setLineDash(phase: 0, lengths: [3, 2.5])
            ctx.move(to: CGPoint(x: x, y: topY))
            ctx.addLine(to: CGPoint(x: x, y: midY))
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 1. Pass-through active lanes that don't touch this commit
        let incomingCols = Set(layout.incomingEdges.map { $0.fromColumn })
        let outgoingStarts = Set(layout.outgoingEdges.map { $0.fromColumn })
        for (col, colorIdx) in layout.activeColumnsBefore {
            if col == layout.column || incomingCols.contains(col) { continue }
            // Keep vertical line straight through the row
            let x = laneX(col)
            ctx.setStrokeColor(laneColor(colorIdx).withAlphaComponent(0.65).cgColor)
            ctx.move(to: CGPoint(x: x, y: topY))
            ctx.addLine(to: CGPoint(x: x, y: bottomY))
            ctx.strokePath()
        }
        _ = outgoingStarts

        // 2. Incoming edges (top -> commit node)
        for edge in layout.incomingEdges {
            let fromX = laneX(edge.fromColumn)
            let toX = laneX(edge.toColumn)
            ctx.setStrokeColor(laneColor(edge.colorIndex).cgColor)
            ctx.move(to: CGPoint(x: fromX, y: topY))
            if fromX == toX {
                ctx.addLine(to: CGPoint(x: toX, y: midY))
            } else {
                ctx.addCurve(
                    to: CGPoint(x: toX, y: midY),
                    control1: CGPoint(x: fromX, y: topY - (topY - midY) * 0.55),
                    control2: CGPoint(x: toX, y: midY + (topY - midY) * 0.55)
                )
            }
            ctx.strokePath()
        }

        // 3. Outgoing edges (commit node -> bottom)
        for edge in layout.outgoingEdges {
            let fromX = laneX(edge.fromColumn)
            let toX = laneX(edge.toColumn)
            ctx.setStrokeColor(laneColor(edge.colorIndex).cgColor)
            ctx.move(to: CGPoint(x: fromX, y: midY))
            if fromX == toX {
                ctx.addLine(to: CGPoint(x: toX, y: bottomY))
            } else {
                ctx.addCurve(
                    to: CGPoint(x: toX, y: bottomY),
                    control1: CGPoint(x: fromX, y: midY - (midY - bottomY) * 0.55),
                    control2: CGPoint(x: toX, y: bottomY + (midY - bottomY) * 0.55)
                )
            }
            ctx.strokePath()
        }

        // 4. Commit dot
        let nodeX = laneX(layout.column)
        let nodeColor = laneColor(layout.colorIndex)
        let radius: CGFloat = layout.isMerge ? 4.2 : 3.6
        let dotRect = CGRect(x: nodeX - radius, y: midY - radius, width: radius * 2, height: radius * 2)

        // Subtle halo separating node from rails
        ctx.setFillColor((isSelectedRow ? VeinTheme.nsElevated : VeinTheme.nsMidPane).cgColor)
        ctx.fillEllipse(in: dotRect.insetBy(dx: -1.8, dy: -1.8))

        if layout.isMerge {
            ctx.setStrokeColor(nodeColor.cgColor)
            ctx.setLineWidth(1.8)
            ctx.strokeEllipse(in: dotRect)
        } else {
            ctx.setFillColor(nodeColor.cgColor)
            ctx.fillEllipse(in: dotRect)
        }
        ctx.restoreGState()

        // 5. Text & Ref Pills
        let graphWidth = graphLeftPad + CGFloat(min(layout.maxColumns, 6)) * laneSpacing + 8
        let contentX = max(graphWidth, 34)
        let rightPad: CGFloat = 12

        // Top line: optional ref badges + subject
        var cursorX = contentX
        let s = fontScale
        let topTextY: CGFloat = bounds.height * 0.52
        let subjectH: CGFloat = ceil(16 * s)
        let pillH: CGFloat = ceil(15.5 * s)
        let maxTopX = bounds.width - rightPad

        for badge in layout.commit.refs.prefix(2) {
            let pillAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.8 * s, weight: .semibold),
                .foregroundColor: badgeTextColor(for: badge.kind)
            ]
            let titleStr = NSString(string: badge.name)
            let size = titleStr.size(withAttributes: pillAttrs)
            let pillW = min(size.width + 10, ceil(120 * s))
            if cursorX + pillW + 40 > maxTopX { break }

            let pillRect = NSRect(x: cursorX, y: topTextY - 1, width: pillW, height: pillH)
            badgeBgColor(for: badge.kind).setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 4, yRadius: 4).fill()

            titleStr.draw(
                in: NSRect(x: cursorX + 5, y: topTextY + (pillH - size.height) / 2 - 1, width: pillW - 10, height: size.height),
                withAttributes: pillAttrs
            )
            cursorX += pillW + 5
        }

        let subjectStyle = NSMutableParagraphStyle()
        subjectStyle.lineBreakMode = .byTruncatingTail
        let subjectAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.2 * s, weight: isSelectedRow ? .semibold : .medium),
            .foregroundColor: VeinTheme.nsTextPrimary,
            .paragraphStyle: subjectStyle
        ]
        let subjectW = max(0, maxTopX - cursorX)
        NSString(string: layout.commit.subject).draw(
            in: NSRect(x: cursorX, y: topTextY - 1, width: subjectW, height: subjectH),
            withAttributes: subjectAttrs
        )

        // Bottom line: P2-1 author initial avatar badge + author + relative date + short SHA
        let metaY: CGFloat = max(4, bounds.height * 0.12)
        let metaH: CGFloat = ceil(14 * s)
        let shaAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10.3 * s, weight: .regular),
            .foregroundColor: VeinTheme.nsTextMuted
        ]
        let shaStr = NSString(string: layout.commit.shortHash)
        let shaW = shaStr.size(withAttributes: shaAttrs).width
        shaStr.draw(at: NSPoint(x: maxTopX - shaW, y: metaY), withAttributes: shaAttrs)

        let avatarDiameter = ceil(14 * s)
        let avatarRect = NSRect(x: contentX, y: metaY + (metaH - avatarDiameter) / 2 - 0.5, width: avatarDiameter, height: avatarDiameter)
        let avatarColor = laneColor(NativeCommitGraphView.authorColorIndex(for: layout.commit.authorName))
        avatarColor.withAlphaComponent(0.22).setFill()
        NSBezierPath(ovalIn: avatarRect).fill()

        let initialStr = NSString(string: NativeCommitGraphView.authorInitials(for: layout.commit.authorName))
        let initialAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: max(7.5, 8.2 * s), weight: .bold),
            .foregroundColor: avatarColor
        ]
        let initialSize = initialStr.size(withAttributes: initialAttrs)
        initialStr.draw(
            at: NSPoint(
                x: avatarRect.midX - initialSize.width / 2,
                y: avatarRect.midY - initialSize.height / 2
            ),
            withAttributes: initialAttrs
        )

        let metaTextX = contentX + avatarDiameter + 5
        let metaStyle = NSMutableParagraphStyle()
        metaStyle.lineBreakMode = .byTruncatingTail
        let metaAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.8 * s, weight: .regular),
            .foregroundColor: VeinTheme.nsTextSecondary,
            .paragraphStyle: metaStyle
        ]
        let metaText = "\(layout.commit.authorName) · \(layout.commit.relativeDate)"
        let metaW = max(0, maxTopX - shaW - 8 - metaTextX)
        NSString(string: metaText).draw(
            in: NSRect(x: metaTextX, y: metaY, width: metaW, height: metaH),
            withAttributes: metaAttrs
        )
    }

    private func badgeBgColor(for kind: RefBadge.RefBadgeKind) -> NSColor {
        switch kind {
        case .head: return VeinTheme.nsAccent.withAlphaComponent(0.24)
        case .localBranch: return VeinTheme.nsAddText.withAlphaComponent(0.18)
        case .remoteBranch: return VeinTheme.nsTextSecondary.withAlphaComponent(0.16)
        case .tag: return VeinTheme.nsModText.withAlphaComponent(0.20)
        }
    }

    private func badgeTextColor(for kind: RefBadge.RefBadgeKind) -> NSColor {
        switch kind {
        case .head: return VeinTheme.nsAccent
        case .localBranch: return VeinTheme.nsAddText
        case .remoteBranch: return VeinTheme.nsTextSecondary
        case .tag: return VeinTheme.nsModText
        }
    }
}
