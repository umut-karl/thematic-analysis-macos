import Combine
import Foundation
import XCTest
@testable import ThematicAnalysis

final class TranscriptTypingTests: XCTestCase {
    @MainActor
    func testTypingBurstDoesNotPublishProjectUntilCommittedAndKeepsFinalValue() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let interview = try XCTUnwrap(store.selectedInterview)
        let row = try XCTUnwrap(interview.segments.first)
        let key = TranscriptEditKey(interviewID: interview.id, segmentID: row.id, field: .text)
        var publications = 0
        let observer = store.$project.dropFirst().sink { _ in publications += 1 }
        defer { observer.cancel() }

        for count in 1...500 {
            store.stageTranscriptEdit(key, value: String(repeating: "a", count: count))
        }
        // Include deletion, an empty value, and Turkish input in the same burst.
        store.stageTranscriptEdit(key, value: "")
        store.stageTranscriptEdit(key, value: "Düzeltilmiş görüşme: ığüşöç İĞÜŞÖÇ")
        XCTAssertEqual(publications, 0)
        XCTAssertEqual(store.segment(row.id)?.text, row.text)
        XCTAssertTrue(store.hasPendingTranscriptEdit(key))

        store.persist()

        XCTAssertLessThanOrEqual(publications, 2)
        XCTAssertFalse(store.hasPendingTranscriptEdit(key))
        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(restored.segment(row.id)?.text, "Düzeltilmiş görüşme: ığüşöç İĞÜŞÖÇ")
        XCTAssertEqual(restored.selectedInterview?.codingUnits.map(\.id), interview.codingUnits.map(\.id))
    }

    @MainActor
    func testSwitchingParticipantsFlushesAllFieldsToOriginalInterview() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let first = try XCTUnwrap(store.selectedInterview)
        let row = try XCTUnwrap(first.segments.first)
        let second = Interview(name: "İkinci", participant: "K-02", segments: [])
        store.project.interviews.append(second)
        for (field, value) in [(TranscriptEditableField.speaker, "K-01"), (.start, "01:02"), (.end, "01:05"), (.text, "Son değişiklik")] {
            store.stageTranscriptEdit(TranscriptEditKey(interviewID: first.id, segmentID: row.id, field: field), value: value)
        }
        store.selectInterview(second.id)

        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let saved = try XCTUnwrap(restored.segment(row.id))
        XCTAssertEqual(saved.speaker, "K-01")
        XCTAssertEqual(saved.start, "01:02")
        XCTAssertEqual(saved.end, "01:05")
        XCTAssertEqual(saved.text, "Son değişiklik")
        XCTAssertTrue(restored.project.interviews.first(where: { $0.id == second.id })?.segments.isEmpty == true)
    }

    @MainActor
    func testMergeUsesPendingCorrectionsWithoutOverwritingMergedText() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let interview = try XCTUnwrap(store.selectedInterview)
        let rows = Array(interview.segments.prefix(2))
        for (row, text) in zip(rows, ["Düzeltilmiş ilk", "Düzeltilmiş ikinci"]) {
            store.stageTranscriptEdit(TranscriptEditKey(interviewID: interview.id, segmentID: row.id, field: .text), value: text)
        }
        store.selectedSegmentIDs = Set(rows.map(\.id))
        store.mergeSelectedTranscriptRows()
        store.persist()

        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(restored.segment(rows[0].id)?.text, "Düzeltilmiş ilk Düzeltilmiş ikinci")
        XCTAssertNil(restored.segment(rows[1].id))
    }

    @MainActor
    func testPauseAutomaticallySavesPendingText() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let interview = try XCTUnwrap(store.selectedInterview)
        let row = try XCTUnwrap(interview.segments.first)
        let key = TranscriptEditKey(interviewID: interview.id, segmentID: row.id, field: .text)
        store.stageTranscriptEdit(key, value: "Otomatik kayıt")

        try await Task.sleep(for: .seconds(1))

        XCTAssertFalse(store.hasPendingTranscriptEdit(key))
        XCTAssertEqual(AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject()).segment(row.id)?.text, "Otomatik kayıt")
    }
}
