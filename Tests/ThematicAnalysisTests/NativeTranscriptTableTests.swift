import AppKit
import SwiftUI
import XCTest
@testable import ThematicAnalysis

final class NativeTranscriptTableTests: XCTestCase {
    @MainActor
    func testHeightLookupDuringFastScrollNeverMeasuresText() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let rows = (1...1_000).map {
            TranscriptSegment(order: $0, speaker: "A", start: "", end: "",
                text: "Satır \($0): " + String(repeating: "Uzun görüşme metni. ", count: $0 % 12 + 1))
        }
        let interview = Interview(name: "Büyük görüşme", participant: "K-01", segments: rows)
        let store = AnalysisStore(storageRoot: root, initialProject: AnalysisProject(name: "Test", interviews: [interview], themes: []))
        let parent = NativeTranscriptTable(rows: rows, store: store, expandsCodingUnitsOnSelection: true,
            canSeekInAudio: false, onSeekInAudio: nil, numberWidth: .constant(32), speakerWidth: .constant(90), timeWidth: .constant(108))
        let coordinator = parent.makeCoordinator()
        let table = NativeTranscriptTableView()
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.intercellSpacing = NSSize(width: 8, height: 0)
        let scroll = NativeTranscriptScrollView()
        for name in ["check", "number", "speaker", "time", "text"] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(name))
            column.width = name == "text" ? 360 : 90
            column.minWidth = name == "text" ? 100 : 28
            column.resizingMask = name == "text" ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            table.addTableColumn(column)
        }
        table.dataSource = coordinator
        table.delegate = coordinator
        scroll.documentView = table
        coordinator.attach(table: table, scroll: scroll)
        defer { coordinator.finish() }
        coordinator.update(parent)
        scroll.setFrameSize(NSSize(width: 600, height: 700))
        coordinator.layoutRows()
        XCTAssertEqual(table.frame.width, scroll.contentSize.width, accuracy: 1)
        XCTAssertLessThan(table.tableColumns[4].width, 360)
        let measured = coordinator.heights.measurementCount
        XCTAssertGreaterThan(measured, 0)

        // Simulate repeated large jumps, in both directions, through all rows.
        for pass in 0..<10 {
            for index in rows.indices {
                let row = pass.isMultiple(of: 2) ? index : rows.count - index - 1
                XCTAssertGreaterThanOrEqual(coordinator.tableView(table, heightOfRow: row), 32)
            }
        }

        XCTAssertEqual(coordinator.heights.measurementCount, measured)

        // A saved edit must invalidate AppKit's own row geometry, even when
        // neither the row IDs nor the viewport width changed.
        var editedRows = rows
        editedRows[0].text = String(repeating: "Düzenlenen uzun metnin tamamı görünmeli. ", count: 80)
        let edited = NativeTranscriptTable(rows: editedRows, store: store, expandsCodingUnitsOnSelection: true,
            canSeekInAudio: false, onSeekInAudio: nil, numberWidth: .constant(32), speakerWidth: .constant(90), timeWidth: .constant(108))
        _ = table.rect(ofRow: 0)
        coordinator.update(edited)
        XCTAssertEqual(table.rect(ofRow: 0).height, coordinator.tableView(table, heightOfRow: 0), accuracy: 0.5)

        let cellWidth = table.frameOfCell(atColumn: 4, row: 0).width
        let label = NSTextField(wrappingLabelWithString: editedRows[0].text)
        label.font = TranscriptRowHeightCache.font
        label.maximumNumberOfLines = 0
        let needed = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: cellWidth, height: 100_000)).height
        XCTAssertGreaterThanOrEqual(table.rect(ofRow: 0).height - 14, needed)

        editedRows[0].text = "This synthetic transcript is used to check that edited text wraps across the full cell width and that the final words remain visible after saving the changes."
        coordinator.update(NativeTranscriptTable(rows: editedRows, store: store, expandsCodingUnitsOnSelection: true,
            canSeekInAudio: false, onSeekInAudio: nil, numberWidth: .constant(32), speakerWidth: .constant(90), timeWidth: .constant(108)))
        for width in stride(from: 240.0, through: 400.0, by: 1) {
            scroll.setFrameSize(NSSize(width: width + 384, height: 700))
            coordinator.layoutRows()
            label.stringValue = editedRows[0].text
            let actualWidth = table.frameOfCell(atColumn: 4, row: 0).width
            let required = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: actualWidth, height: 100_000)).height
            XCTAssertGreaterThanOrEqual(table.rect(ofRow: 0).height - 14, required, "Column width: \(width), cell width: \(actualWidth)")
        }
    }

    @MainActor
    func testHeightCacheAccountsForWrappingBadgeAndWidthChanges() {
        let cache = TranscriptRowHeightCache()
        let row = TranscriptSegment(order: 1, speaker: "A", start: "", end: "", text: String(repeating: "Konuşma metni ", count: 30))
        let wide = cache.heights(rows: [row], textWidth: 400, speakerWidth: 90, codedIDs: [])
        let measured = cache.measurementCount
        XCTAssertEqual(cache.heights(rows: [row], textWidth: 400, speakerWidth: 90, codedIDs: []), wide)
        XCTAssertEqual(cache.measurementCount, measured)
        let narrow = cache.heights(rows: [row], textWidth: 160, speakerWidth: 90, codedIDs: [])
        XCTAssertGreaterThan(narrow[0], wide[0])
        let withBadge = cache.heights(rows: [row], textWidth: 160, speakerWidth: 90, codedIDs: [row.id])
        XCTAssertGreaterThanOrEqual(withBadge[0], narrow[0])
    }

    @MainActor
    func testNativeRowAndCheckboxKeepExistingCodingSelectionBehavior() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let rows = try XCTUnwrap(store.selectedInterview?.segments)
        let theme = try XCTUnwrap(store.project.themes.first)
        store.selectedSegmentIDs = Set(rows.prefix(2).map(\.id))
        store.saveCodingSelection(themeIDs: [theme.id], memo: "Not", keepSelection: false)
        let parent = NativeTranscriptTable(rows: rows, store: store, expandsCodingUnitsOnSelection: true,
            canSeekInAudio: false, onSeekInAudio: nil, numberWidth: .constant(32), speakerWidth: .constant(90), timeWidth: .constant(108))
        let coordinator = parent.makeCoordinator()
        let table = NativeTranscriptTableView()
        let scroll = NativeTranscriptScrollView()
        coordinator.attach(table: table, scroll: scroll)
        defer { coordinator.finish() }
        coordinator.update(parent)

        coordinator.choose(0, checkbox: false)
        XCTAssertEqual(store.selectedSegmentIDs, Set(rows.prefix(2).map(\.id)))
        coordinator.choose(0, checkbox: true)
        XCTAssertEqual(store.selectedSegmentIDs, [rows[1].id])
    }
}
