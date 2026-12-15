import SwiftUI
import AppKit

/// High-performance AppKit NSTableView-backed virtualized Diff Viewer.
/// Supports both Unified and Split (Side-by-Side) modes, syntax highlighting,
/// intra-line diff emphasis, per-hunk actions, and interactive line-level selection.
struct NativeDiffView: NSViewRepresentable {
    let diff: DiffFile
    let mode: DiffDisplayMode
    let isInteractive: Bool // true in Working Tree Changes, false in read-only Commit Inspector
    @Binding var selectedLineIDs: Set<Int>
    var onStageHunk: ((DiffHunk) -> Void)?
    var onDiscardHunk: ((DiffHunk) -> Void)?
    var onApplySelectedLines: ((DiffHunk) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = VeinTheme.nsCanvas

        let tableView = NSTableView()
        tableView.headerView = nil
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.selectionHighlightStyle = .none
        tableView.backgroundColor = VeinTheme.nsCanvas
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.style = .plain
        tableView.rowSizeStyle = .custom

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("diffCol"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.scrollView = scrollView
        context.coordinator.applyFontScale(context.environment.veinFontScale)
        context.coordinator.rebuildRows(diff: diff, mode: mode, selectedIDs: selectedLineIDs)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        scrollView.backgroundColor = VeinTheme.nsCanvas
        context.coordinator.tableView?.backgroundColor = VeinTheme.nsCanvas

        let fontScaleChanged = context.coordinator.applyFontScale(context.environment.veinFontScale)
        let needsFullReload = context.coordinator.lastDiffID != diff.id ||
                              context.coordinator.lastDiffHash != diff.hashValue ||
                              context.coordinator.lastMode != mode ||
                              context.coordinator.lastIsInteractive != isInteractive

        if needsFullReload {
            context.coordinator.rebuildRows(diff: diff, mode: mode, selectedIDs: selectedLineIDs)
        } else if fontScaleChanged {
            context.coordinator.reloadForFontChange()
        } else if context.coordinator.lastSelectedIDs != selectedLineIDs {
            context.coordinator.updateSelectionState(selectedLineIDs)
        }
    }

    // MARK: - Flattened Virtual Row Model

    enum FlatRow {
        case hunkHeader(hunk: DiffHunk, isFirst: Bool)
        case unifiedLine(line: DiffLine, hunk: DiffHunk)
        case splitPair(left: DiffLine?, right: DiffLine?, hunk: DiffHunk)
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: NativeDiffView
        weak var tableView: NSTableView?
        weak var scrollView: NSScrollView?

        var rows: [FlatRow] = []
        var lastDiffID: String = ""
        var lastDiffHash: Int = 0
        var lastMode: DiffDisplayMode = .unified
        var lastIsInteractive: Bool = false
        var lastSelectedIDs: Set<Int> = []
        private var lastClickedLineID: Int?
        private var lastClickedHunkID: Int?

        private var language: SyntaxHighlighter.Language = .plain
        private var fontScale: CGFloat = 1.0
        private var codeFont = NSFont.monospacedSystemFont(ofSize: 12.2, weight: .regular)
        private var gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 10.8, weight: .regular)
        private var signFont = NSFont.monospacedSystemFont(ofSize: 12.0, weight: .semibold)

        init(parent: NativeDiffView) {
            self.parent = parent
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

        func reloadForFontChange() {
            guard let tableView else { return }
            let savedOrigin = scrollView?.contentView.bounds.origin ?? .zero
            tableView.reloadData()
            scrollView?.contentView.scroll(to: savedOrigin)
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
            language = SyntaxHighlighter.Language.detect(extension: diff.fileExtension)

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

            self.rows = built
            tableView?.reloadData()
            if !built.isEmpty {
                tableView?.scrollRowToVisible(0)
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

        private func pairLinesForSplit(hunk: DiffHunk) -> [FlatRow] {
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

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            let lineH = ceil(21 * fontScale)
            guard row < rows.count else { return lineH }
            switch rows[row] {
            case .hunkHeader(_, let isFirst):
                return isFirst ? ceil(34 * fontScale) : ceil(42 * fontScale)
            case .unifiedLine, .splitPair:
                return lineH
            }
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < rows.count else { return nil }
            let isDark = tableView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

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
                cell.configure(
                    line: line,
                    language: language,
                    codeFont: codeFont,
                    gutterFont: gutterFont,
                    signFont: signFont,
                    fontScale: fontScale,
                    isDark: isDark,
                    isInteractive: parent.isInteractive && (line.kind == .addition || line.kind == .deletion),
                    isSelected: isSelected,
                    onToggleSelect: { [weak self] shiftHeld in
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
                cell.configure(
                    left: left,
                    right: right,
                    language: language,
                    codeFont: codeFont,
                    gutterFont: gutterFont,
                    fontScale: fontScale,
                    isDark: isDark,
                    isInteractive: parent.isInteractive,
                    leftSelected: leftSel,
                    rightSelected: rightSel,
                    onToggleLine: { [weak self] line, shiftHeld in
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
    }
}

// MARK: - Hunk Header AppKit Cell

private final class HunkHeaderCellView: NSTableCellView {
    private let bgView = NSView()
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

        bgView.layer?.backgroundColor = VeinTheme.nsHunkHeaderBg.cgColor
        topDivider.layer?.backgroundColor = VeinTheme.nsHairline.cgColor
        bottomDivider.layer?.backgroundColor = VeinTheme.nsHairline.cgColor

        let shortRange = "@@ -\(hunk.oldStart),\(hunk.oldCount) +\(hunk.newStart),\(hunk.newCount) @@"
        rangeLabel.stringValue = shortRange
        contextLabel.stringValue = hunk.contextHeading

        primaryButton.isHidden = !isInteractive
        discardButton.isHidden = !isInteractive || isStaged || hunk.oldCount == 0

        if selectedCount > 0 {
            let verb = isStaged ? "取消暂存" : "暂存"
            primaryButton.configure(title: "\(verb) \(selectedCount) 行", style: .accent)
        } else {
            let verb = isStaged ? "取消此块" : "暂存此块"
            primaryButton.configure(title: verb, style: .neutral)
        }
        discardButton.configure(title: "放弃", style: .danger)

        needsLayout = true
    }

    override func layout() {
        super.layout()
        let topPad: CGFloat = isFirstHunk ? 0 : 8
        let barHeight = bounds.height - topPad
        bgView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        topDivider.frame = NSRect(x: 0, y: barHeight - 1, width: bounds.width, height: 1)
        bottomDivider.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)

        var rightEdge = bounds.width - 12
        if !primaryButton.isHidden {
            primaryButton.sizeToFit()
            let w = primaryButton.frame.width + 16
            let h: CGFloat = 21
            primaryButton.frame = NSRect(x: rightEdge - w, y: (barHeight - h) / 2, width: w, height: h)
            rightEdge -= (w + 6)
        }
        if !discardButton.isHidden {
            discardButton.sizeToFit()
            let w = discardButton.frame.width + 14
            let h: CGFloat = 21
            discardButton.frame = NSRect(x: rightEdge - w, y: (barHeight - h) / 2, width: w, height: h)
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

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 5
        font = NSFont.systemFont(ofSize: 11, weight: .medium)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, style: Style) {
        self.title = title
        self.currentStyle = style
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
                .font: NSFont.systemFont(ofSize: 10.8, weight: .medium),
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
    private var isInteractive: Bool = false
    private var isSelectedLine: Bool = false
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
        isInteractive: Bool,
        isSelected: Bool,
        onToggleSelect: @escaping (Bool) -> Void
    ) {
        self.line = line
        self.codeFont = codeFont
        self.gutterFont = gutterFont
        self.signFont = signFont
        self.fontScale = fontScale
        self.isInteractive = isInteractive
        self.isSelectedLine = isSelected
        self.onToggleSelect = onToggleSelect

        let attr = SyntaxHighlighter.highlight(
            line: line.text.replacingOccurrences(of: "\t", with: "    "),
            language: language,
            font: codeFont,
            isDark: isDark
        )
        // Apply intra-line word highlight spans
        if !line.intraLineRanges.isEmpty && !line.text.contains("\t") {
            let hlColor = line.kind == .addition ? VeinTheme.nsAddIntraBg : VeinTheme.nsDelIntraBg
            let maxLen = attr.length
            for span in line.intraLineRanges {
                if span.start >= 0 && span.start + span.length <= maxLen {
                    attr.addAttribute(.backgroundColor, value: hlColor, range: NSRange(location: span.start, length: span.length))
                }
            }
        }
        self.attributedCode = attr
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if isInteractive {
            let shift = event.modifierFlags.contains(.shift)
            onToggleSelect?(shift)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let line else { return }

        // Row background
        let rowBg: NSColor
        let gutterBg: NSColor
        let sign: String
        let signColor: NSColor

        if isSelectedLine {
            rowBg = VeinTheme.nsSelectedLineBg
            gutterBg = VeinTheme.nsAccent.withAlphaComponent(0.28)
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

        // Subtle selection accent bar on left edge
        if isSelectedLine {
            VeinTheme.nsAccent.setFill()
            NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
        }

        // Hairline separating gutter from code
        VeinTheme.nsHairline.setFill()
        NSRect(x: gutterWidth - 1, y: 0, width: 1, height: bounds.height).fill()

        // Line numbers (old & new)
        let numStyle = NSMutableParagraphStyle()
        numStyle.alignment = .right
        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: gutterFont,
            .foregroundColor: isSelectedLine ? VeinTheme.nsTextPrimary : VeinTheme.nsTextMuted,
            .paragraphStyle: numStyle
        ]

        let numH = ceil(gutterFont.ascender - gutterFont.descender + 2)
        let numY = (bounds.height - numH) / 2
        let colW = floor((gutterWidth - 14) / 2)
        if let oldN = line.oldLineNumber {
            NSString(string: "\(oldN)").draw(in: NSRect(x: 4, y: numY, width: colW, height: numH), withAttributes: numAttrs)
        }
        if let newN = line.newLineNumber {
            NSString(string: "\(newN)").draw(in: NSRect(x: 8 + colW, y: numY, width: colW, height: numH), withAttributes: numAttrs)
        }

        // +/- sign column
        let codeH = ceil(codeFont.ascender - codeFont.descender + 2)
        let codeY = (bounds.height - codeH) / 2
        let signAttrs: [NSAttributedString.Key: Any] = [
            .font: signFont,
            .foregroundColor: signColor
        ]
        NSString(string: sign).draw(at: NSPoint(x: gutterWidth + 8, y: codeY), withAttributes: signAttrs)

        // Code line
        if let attributedCode {
            attributedCode.draw(at: NSPoint(x: gutterWidth + ceil(24 * max(1.0, fontScale * 0.95)), y: codeY))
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
    private var isInteractive: Bool = false
    private var leftSelected: Bool = false
    private var rightSelected: Bool = false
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
        isInteractive: Bool,
        leftSelected: Bool,
        rightSelected: Bool,
        onToggleLine: @escaping (DiffLine, Bool) -> Void
    ) {
        self.leftLine = left
        self.rightLine = right
        self.codeFont = codeFont
        self.gutterFont = gutterFont
        self.fontScale = fontScale
        self.isInteractive = isInteractive
        self.leftSelected = leftSelected
        self.rightSelected = rightSelected
        self.onToggleLine = onToggleLine

        self.leftAttr = left.map { makeAttr(for: $0, language: language, font: codeFont, isDark: isDark) }
        self.rightAttr = right.map { makeAttr(for: $0, language: language, font: codeFont, isDark: isDark) }
        needsDisplay = true
    }

    private func makeAttr(
        for line: DiffLine,
        language: SyntaxHighlighter.Language,
        font: NSFont,
        isDark: Bool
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
        return attr
    }

    override func mouseDown(with event: NSEvent) {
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
            isSelected: leftSelected
        )
        drawHalf(
            rect: NSRect(x: midX, y: 0, width: bounds.width - midX, height: bounds.height),
            line: rightLine,
            attr: rightAttr,
            isLeft: false,
            isSelected: rightSelected
        )

        // Center hairline divider
        VeinTheme.nsHairline.setFill()
        NSRect(x: midX, y: 0, width: 1, height: bounds.height).fill()
    }

    private func drawHalf(rect: NSRect, line: DiffLine?, attr: NSAttributedString?, isLeft: Bool, isSelected: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: rect)

        guard let line else {
            // Empty filler pane
            VeinTheme.nsSidebar.withAlphaComponent(0.55).setFill()
            rect.fill()
            ctx.restoreGState()
            return
        }

        let rowBg: NSColor
        let gutterBg: NSColor
        if isSelected {
            rowBg = VeinTheme.nsSelectedLineBg
            gutterBg = VeinTheme.nsAccent.withAlphaComponent(0.28)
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

        let lineNum = isLeft ? line.oldLineNumber : line.newLineNumber
        let numH = ceil(gutterFont.ascender - gutterFont.descender + 2)
        if let n = lineNum {
            NSString(string: "\(n)").draw(
                in: NSRect(x: rect.minX + 4, y: (rect.height - numH) / 2, width: halfGutterWidth - 10, height: numH),
                withAttributes: numAttrs
            )
        }

        if let attr {
            let codeH = ceil(codeFont.ascender - codeFont.descender + 2)
            attr.draw(at: NSPoint(x: rect.minX + halfGutterWidth + 10, y: (rect.height - codeH) / 2))
        }

        ctx.restoreGState()
    }
}
