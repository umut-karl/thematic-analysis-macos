import Foundation
import XCTest
@testable import ThematicAnalysis

final class TranscriptViewportTests: XCTestCase {
    @MainActor
    func testFilterFallbackDoesNotReplaceOriginalRow400() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let viewport = TranscriptViewportStore(storageRoot: root)
        let interviewID = UUID()
        let rows = (1...500).map(row)
        viewport.remember(rows[399], interviewID: interviewID)

        XCTAssertEqual(viewport.target(in: [rows[99], rows[299], rows[449]], interviewID: interviewID), rows[449].id)
        XCTAssertNil(viewport.target(in: [], interviewID: interviewID))
        XCTAssertEqual(viewport.target(in: rows, interviewID: interviewID), rows[399].id)
        viewport.flush()

        let reopened = TranscriptViewportStore(storageRoot: root)
        XCTAssertEqual(reopened.target(in: rows, interviewID: interviewID), rows[399].id)
    }

    @MainActor
    func testParticipantsAndProjectsKeepIndependentPositions() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let viewport = TranscriptViewportStore(storageRoot: root)
        let first = UUID(), second = UUID()
        let rows = [row(100), row(400)]
        viewport.remember(rows[0], interviewID: first)
        viewport.remember(rows[1], interviewID: second)

        XCTAssertEqual(viewport.target(in: rows, interviewID: first), rows[0].id)
        XCTAssertEqual(viewport.target(in: rows, interviewID: second), rows[1].id)
        XCTAssertNil(TranscriptViewportStore(storageRoot: root.appendingPathComponent("another-project")).target(in: rows, interviewID: first))
    }

    @MainActor
    func testDeletedRowResolvesToNearestAndManualNavigationUpdatesBookmark() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let viewport = TranscriptViewportStore(storageRoot: root)
        let interviewID = UUID()
        let before = row(399), current = row(400), after = row(401)
        viewport.remember(current, interviewID: interviewID)
        XCTAssertEqual(viewport.target(in: [before, after], interviewID: interviewID), after.id)
        viewport.remember(before, interviewID: interviewID)
        XCTAssertEqual(viewport.target(in: [before, current, after], interviewID: interviewID), before.id)
    }

    @MainActor
    func testRowClickAndCheckboxRememberLastInteractedRowAcrossStoreReload() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let interview = try XCTUnwrap(store.selectedInterview)
        let rows = interview.segments
        let first = try XCTUnwrap(rows.first)
        let last = try XCTUnwrap(rows.last)
        store.selectTranscriptRow(segmentID: last.id, expandingCodingUnit: true)
        XCTAssertEqual(store.transcriptViewport.target(in: rows, interviewID: interview.id), last.id)
        store.toggleTranscriptCheckbox(segmentID: first.id)
        store.persist()

        let reopened = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(reopened.transcriptViewport.target(in: rows, interviewID: interview.id), first.id)
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("TranscriptViewport-\(UUID().uuidString)")
    }

    private func row(_ order: Int) -> TranscriptSegment {
        TranscriptSegment(order: order, speaker: "A", start: "", end: "", text: "Satır \(order)")
    }
}
