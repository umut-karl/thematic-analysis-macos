import AppKit
import SwiftUI

/// Only the read/coding table crosses into AppKit. The store remains the owner
/// of selection, coding, persistence, and all transcript edits.
struct NativeTranscriptTable: NSViewRepresentable {
    let rows: [TranscriptSegment]
    @ObservedObject var store: AnalysisStore
    let expandsCodingUnitsOnSelection: Bool
    let canSeekInAudio: Bool
    let onSeekInAudio: ((TranscriptSegment) -> Void)?
    @Binding var numberWidth: Double
    @Binding var speakerWidth: Double
    @Binding var timeWidth: Double

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NativeTranscriptScrollView {
        let scroll = NativeTranscriptScrollView()
        let table = NativeTranscriptTableView()
        table.headerView = NSTableHeaderView()
        table.selectionHighlightStyle = .none
        table.allowsMultipleSelection = true
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.usesAutomaticRowHeights = false
        table.autoresizingMask = [.width]
        table.backgroundColor = .clear
        let specs: [(String, String, CGFloat, CGFloat, CGFloat)] = [
            ("check", "", 32, 32, 32),
            ("number", "#", numberWidth, 28, 72),
            ("speaker", "Konuşmacı", speakerWidth, 70, 240),
            ("time", "Zaman", timeWidth, 100, 220),
            ("text", "Metin", 400, 100, 10_000)
        ]
        for (id, title, width, minimum, maximum) in specs {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = AppLocalization.string(title)
            column.width = width
            column.minWidth = minimum
            column.maxWidth = maximum
            column.resizingMask = id == "check" ? [] : (id == "text" ? [.autoresizingMask, .userResizingMask] : [.userResizingMask])
            table.addTableColumn(column)
        }
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.chooseRow = { [weak coordinator = context.coordinator] index, checkbox in
            coordinator?.choose(index, checkbox: checkbox)
        }
        scroll.didLayout = { [weak coordinator = context.coordinator] in coordinator?.layoutRows() }
        context.coordinator.attach(table: table, scroll: scroll)
        return scroll
    }

    func updateNSView(_ nsView: NativeTranscriptScrollView, context: Context) {
        context.coordinator.update(self)
    }

    static func dismantleNSView(_ nsView: NativeTranscriptScrollView, coordinator: Coordinator) {
        coordinator.finish()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var parent: NativeTranscriptTable
        weak var table: NativeTranscriptTableView?
        weak var scroll: NativeTranscriptScrollView?
        let heights = TranscriptRowHeightCache()
        private var rowHeights: [CGFloat] = []
        private var displayedRows: [TranscriptSegment] = []
        private var displayedInterviewID: UUID?
        private var badges: [UUID: (count: Int, help: String)] = [:]
        private var colors: [String: Int] = [:]
        private var textWidth: CGFloat = -1
        private var measuredSpeakerWidth: CGFloat = -1
        private var viewportWidth: CGFloat = -1
        private var isUpdating = false
        private var needsRestore = true
        private var boundsObserver: NSObjectProtocol?
        private var contextRow = -1

        init(_ parent: NativeTranscriptTable) { self.parent = parent }

        func attach(table: NativeTranscriptTableView, scroll: NativeTranscriptScrollView) {
            self.table = table
            self.scroll = scroll
            scroll.contentView.postsBoundsChangedNotifications = true
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.rememberPosition() }
            }
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.delegate = self
            table.menu = menu
        }

        func update(_ next: NativeTranscriptTable) {
            guard let table else { return }
            let interviewChanged = displayedInterviewID != next.store.selectedInterviewID
            let rowsChanged = displayedRows != next.rows
            let idsChanged = displayedRows.map(\.id) != next.rows.map(\.id)
            parent = next
            isUpdating = true
            defer { isUpdating = false }
            displayedInterviewID = next.store.selectedInterviewID
            needsRestore = needsRestore || interviewChanged || idsChanged
            displayedRows = next.rows
            colors = SpeakerPalette.indices(for: next.store.selectedInterview?.segments.map(\.speaker) ?? [])
            let index = CodingThemeIndex(codingUnits: next.store.selectedInterview?.codingUnits ?? [])
            let nextBadges = index.themeIDsBySegmentID.mapValues { ids in
                (count: ids.count, help: ids.map(next.store.themeName).sorted().joined(separator: ", "))
            }
            let badgeChanged = badges.count != nextBadges.count || badges.contains { id, badge in
                guard let next = nextBadges[id] else { return true }
                return badge.count != next.count || badge.help != next.help
            }
            badges = nextBadges
            for (id, width) in [("number", next.numberWidth), ("speaker", next.speakerWidth), ("time", next.timeWidth)] {
                if let column = table.tableColumns.first(where: { $0.identifier.rawValue == id }), abs(column.width - width) > 0.5 {
                    column.width = width
                    viewportWidth = -1
                }
            }
            if rowsChanged || badgeChanged {
                textWidth = -1
                calculateHeights()
                table.reloadData()
                // AppKit caches row geometry independently of the data source.
                // Text edits and badge changes can change wrapping without changing IDs.
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<displayedRows.count))
            }
            refreshSelection()
            table.needsLayout = true
            scroll?.needsLayout = true
        }

        func layoutRows() {
            guard let table, let scroll, !isUpdating else { return }
            isUpdating = true
            defer { isUpdating = false }
            let availableWidth = scroll.contentSize.width
            if availableWidth > 0, abs(viewportWidth - availableWidth) > 0.5 {
                viewportWidth = availableWidth
                // Let NSTableView account for its cell insets and spacing.
                // Shrink first so the old document width cannot clip the text.
                table.tableColumns[4].width = table.tableColumns[4].minWidth
                table.setFrameSize(NSSize(width: availableWidth, height: table.frame.height))
                table.sizeLastColumnToFit()
            }
            if calculateHeights() {
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<displayedRows.count))
            }
            if needsRestore, let interviewID = displayedInterviewID {
                if let target = parent.store.transcriptViewport.target(in: displayedRows, interviewID: interviewID),
                   let index = displayedRows.firstIndex(where: { $0.id == target }) {
                    let y = table.rect(ofRow: index).minY
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
                needsRestore = false
            }
        }

        @discardableResult private func calculateHeights() -> Bool {
            guard let table, table.tableColumns.count == 5 else { return false }
            let width = table.tableColumns[4].width - table.intercellSpacing.width
            let speaker = table.tableColumns[2].width - table.intercellSpacing.width
            guard abs(textWidth - width) > 0.5 || abs(measuredSpeakerWidth - speaker) > 0.5 || rowHeights.count != displayedRows.count else { return false }
            textWidth = width
            measuredSpeakerWidth = speaker
            rowHeights = heights.heights(rows: displayedRows, textWidth: width, speakerWidth: speaker, codedIDs: Set(badges.keys))
            return true
        }

        func numberOfRows(in tableView: NSTableView) -> Int { displayedRows.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            // O(1): no text measuring, theme lookups, or SwiftUI view creation.
            rowHeights.indices.contains(row) ? rowHeights[row] : 32
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let view = NativeTranscriptRowView()
            configure(view, at: row)
            return view
        }

        private func configure(_ view: NativeTranscriptRowView, at index: Int) {
            guard displayedRows.indices.contains(index) else { return }
            let row = displayedRows[index]
            view.accent = SpeakerPalette.index(for: row.speaker, in: colors).map { NSColor(SpeakerPalette.color($0)) }
            view.marked = parent.store.selectedSegmentIDs.contains(row.id)
            view.needsDisplay = true
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
            guard displayedRows.indices.contains(index), let id = tableColumn?.identifier else { return nil }
            let row = displayedRows[index]
            if id.rawValue == "check" {
                let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NativeTranscriptCheckCell) ?? NativeTranscriptCheckCell()
                cell.identifier = id
                cell.button.target = self
                cell.button.action = #selector(toggleCheck(_:))
                cell.button.state = parent.store.selectedSegmentIDs.contains(row.id) ? .on : .off
                cell.button.setAccessibilityLabel(AppLocalization.string("Satırı seç") + " \(row.order)")
                return cell
            }
            let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NativeTranscriptTextCell) ?? NativeTranscriptTextCell()
            cell.identifier = id
            cell.dot.isHidden = true
            cell.badge.isHidden = true
            cell.label.font = TranscriptRowHeightCache.font
            cell.label.textColor = .labelColor
            cell.label.maximumNumberOfLines = 0
            cell.label.toolTip = nil
            switch id.rawValue {
            case "number":
                cell.label.stringValue = row.order.formatted()
                cell.label.font = .systemFont(ofSize: 11)
                cell.label.textColor = .secondaryLabelColor
            case "speaker":
                cell.label.stringValue = row.speaker.isEmpty ? "—" : row.speaker
                cell.label.maximumNumberOfLines = 3
                if let color = SpeakerPalette.index(for: row.speaker, in: colors) {
                    cell.dot.isHidden = false
                    cell.dot.layer?.backgroundColor = NSColor(SpeakerPalette.color(color)).cgColor
                }
            case "time":
                cell.label.stringValue = row.start.isEmpty ? "—" : "\(row.start)–\(row.end)"
                cell.label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
                cell.label.maximumNumberOfLines = 1
            default:
                cell.label.stringValue = row.text.isEmpty ? AppLocalization.string("Boş satır") : row.text
                if let badge = badges[row.id] {
                    cell.badge.isHidden = false
                    cell.badge.stringValue = badge.count.formatted()
                    cell.badge.toolTip = badge.help
                }
            }
            cell.needsLayout = true
            return cell
        }

        func choose(_ index: Int, checkbox: Bool) {
            guard displayedRows.indices.contains(index) else { return }
            let row = displayedRows[index]
            if checkbox { parent.store.toggleTranscriptCheckbox(segmentID: row.id) }
            else {
                TranscriptRowSelectionAction.perform(row: row, store: parent.store,
                    expandsCodingUnit: parent.expandsCodingUnitsOnSelection, onSeekInAudio: parent.onSeekInAudio)
            }
            refreshSelection()
        }

        @objc private func toggleCheck(_ sender: NSButton) {
            guard let table else { return }
            choose(table.row(for: sender), checkbox: true)
        }

        private func refreshSelection() {
            guard let table else { return }
            let selected = IndexSet(displayedRows.indices.filter { parent.store.selectedSegmentIDs.contains(displayedRows[$0].id) })
            if table.selectedRowIndexes != selected { table.selectRowIndexes(selected, byExtendingSelection: false) }
            table.enumerateAvailableRowViews { view, index in
                if let row = view as? NativeTranscriptRowView { self.configure(row, at: index) }
                if let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? NativeTranscriptCheckCell {
                    cell.button.state = selected.contains(index) ? .on : .off
                }
            }
        }

        private func rememberPosition() {
            guard !isUpdating, !needsRestore, let table, let interviewID = displayedInterviewID else { return }
            let index = table.rows(in: table.visibleRect).location
            guard displayedRows.indices.contains(index) else { return }
            parent.store.transcriptViewport.remember(displayedRows[index], interviewID: interviewID)
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard !isUpdating, let table else { return }
            if abs(parent.numberWidth - table.tableColumns[1].width) > 0.5 { parent.numberWidth = table.tableColumns[1].width }
            if abs(parent.speakerWidth - table.tableColumns[2].width) > 0.5 { parent.speakerWidth = table.tableColumns[2].width }
            if abs(parent.timeWidth - table.tableColumns[3].width) > 0.5 { parent.timeWidth = table.tableColumns[3].width }
            viewportWidth = -1
            layoutRows()
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let table else { return }
            contextRow = table.row(at: table.convert(table.window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil))
            menu.removeAllItems()
            guard displayedRows.indices.contains(contextRow) else { return }
            if parent.onSeekInAudio != nil {
                let seek = NSMenuItem(title: AppLocalization.string("Seste Bu Satıra Git"), action: #selector(seekContextRow), keyEquivalent: "")
                seek.target = self
                seek.isEnabled = parent.canSeekInAudio && TranscriptTimecode.seconds(from: displayedRows[contextRow].start) != nil
                menu.addItem(seek)
            }
            let selected = parent.store.selectedSegmentIDs.contains(displayedRows[contextRow].id)
            let toggle = NSMenuItem(title: AppLocalization.string(selected ? "Satır Seçimini Kaldır" : "Satırı Seç"), action: #selector(toggleContextRow), keyEquivalent: "")
            toggle.target = self
            menu.addItem(toggle)
        }

        @objc private func seekContextRow() {
            if displayedRows.indices.contains(contextRow) { parent.onSeekInAudio?(displayedRows[contextRow]) }
        }
        @objc private func toggleContextRow() { choose(contextRow, checkbox: true) }

        func finish() {
            parent.store.transcriptViewport.flush()
            if let boundsObserver { NotificationCenter.default.removeObserver(boundsObserver) }
            boundsObserver = nil
        }
    }
}

final class NativeTranscriptScrollView: NSScrollView {
    var didLayout: (() -> Void)?
    override func layout() { super.layout(); didLayout?() }
}

final class NativeTranscriptTableView: NSTableView {
    var chooseRow: ((Int, Bool) -> Void)?
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = row(at: point)
        guard index >= 0 else { return }
        window?.makeFirstResponder(self)
        chooseRow?(index, column(at: point) == 0)
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 125 || event.keyCode == 126 {
            let next = min(max(0, selectedRow + (event.keyCode == 125 ? 1 : -1)), numberOfRows - 1)
            if next >= 0 { chooseRow?(next, false); scrollRowToVisible(next) }
        } else if event.keyCode == 49, selectedRow >= 0 { chooseRow?(selectedRow, true) }
        else { super.keyDown(with: event) }
    }
}

private final class NativeTranscriptRowView: NSTableRowView {
    var accent: NSColor?
    var marked = false
    override func drawBackground(in dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let fill = marked ? NSColor.controlAccentColor.withAlphaComponent(0.14) : (accent?.withAlphaComponent(dark ? 0.17 : 0.08) ?? .clear)
        fill.setFill(); bounds.fill()
        if let accent { accent.setFill(); NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill() }
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
    override func drawSelection(in dirtyRect: NSRect) {}
}

private final class NativeTranscriptCheckCell: NSView {
    let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); addSubview(button) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layout() { super.layout(); button.frame = NSRect(x: 5, y: 6, width: 22, height: 22) }
}

private final class NativeTranscriptTextCell: NSView {
    let label = NSTextField(wrappingLabelWithString: "")
    let badge = NSTextField(labelWithString: "")
    let dot = NSView()
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
        label.isSelectable = false
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        badge.font = .systemFont(ofSize: 11)
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 9
        badge.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        addSubview(label); addSubview(dot); addSubview(badge)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let leading: CGFloat = dot.isHidden ? 0 : 14
        let trailing: CGFloat = badge.isHidden ? 0 : 34
        label.frame = NSRect(x: leading, y: 7, width: max(1, bounds.width - leading - trailing), height: max(18, bounds.height - 14))
        dot.frame = NSRect(x: 0, y: 12, width: 8, height: 8)
        badge.frame = NSRect(x: max(0, bounds.width - 28), y: 7, width: 26, height: 18)
    }
}
