import Foundation
import XCTest
@testable import ThematicAnalysis

final class CodingThemeIndexTests: XCTestCase {
    func testMixedSelectionShowsUnionWithCoverageAndDeduplicatesOverlaps() {
        let a = UUID(), b = UUID(), c = UUID(), uncoded = UUID()
        let first = UUID(), second = UUID(), shared = UUID()
        let index = CodingThemeIndex(codingUnits: [
            CodingUnit(segmentIDs: [a, b], themeIDs: [first, shared], memo: "İlk not"),
            CodingUnit(segmentIDs: [b, c], themeIDs: [second, shared], memo: "İkinci not")
        ])
        let assignments = Dictionary(uniqueKeysWithValues: index.assignments(for: [a, b, c, uncoded]).map { ($0.themeID, $0) })
        XCTAssertEqual(Set(assignments.keys), [first, second, shared])
        XCTAssertEqual(assignments[first]?.selectedSegmentCount, 2)
        XCTAssertEqual(assignments[second]?.selectedSegmentCount, 2)
        XCTAssertEqual(assignments[shared]?.selectedSegmentCount, 3)
        XCTAssertEqual(assignments[shared]?.totalSegmentCount, 4)
        XCTAssertTrue(assignments.values.allSatisfy(\.isPartial))
        XCTAssertEqual(index.themeIDsBySegmentID[b], [first, second, shared])
        XCTAssertTrue(index.assignments(for: []).isEmpty)
        XCTAssertTrue(index.assignments(for: [uncoded]).isEmpty)
    }

    @MainActor
    func testSubsetAndMultipleCodingUnitsRemainVisibleWithoutExactMatch() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let rows = try XCTUnwrap(store.selectedInterview?.segments)
        let themes = Array(store.project.themes.prefix(2))
        store.selectedSegmentIDs = Set(rows.prefix(3).map(\.id))
        store.saveCodingSelection(themeIDs: [themes[0].id], memo: "İlk not", keepSelection: false)
        store.selectedSegmentIDs = [rows[2].id, rows[3].id]
        store.saveCodingSelection(themeIDs: [themes[1].id], memo: "İkinci not", keepSelection: false)
        let before = store.selectedInterview?.codingUnits

        store.selectedSegmentIDs = [rows[0].id, rows[2].id, rows[3].id]
        XCTAssertEqual(store.themeIDsForCurrentSelection(), Set(themes.map(\.id)))
        XCTAssertEqual(store.memoForCurrentSelection(), "")
        XCTAssertEqual(store.selectedInterview?.codingUnits, before)

        store.selectedSegmentIDs = [rows[2].id]
        XCTAssertEqual(store.themeIDsForCurrentSelection(), Set(themes.map(\.id)))
        XCTAssertTrue(store.themeAssignmentsForCurrentSelection().allSatisfy { !$0.isPartial })
    }

    @MainActor
    func testRemovingPartialAssignmentPreservesUnselectedRowsAndNotesAfterReload() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let rows = try XCTUnwrap(store.selectedInterview?.segments)
        let themes = Array(store.project.themes.prefix(2))
        store.selectedSegmentIDs = Set(rows.prefix(3).map(\.id))
        store.saveCodingSelection(themeIDs: Set(themes.map(\.id)), memo: "Korunacak not", keepSelection: false)
        store.selectedSegmentIDs = [rows[1].id]

        store.removeThemeFromCurrentSelection(themes[0].id)

        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let index = CodingThemeIndex(codingUnits: try XCTUnwrap(restored.selectedInterview?.codingUnits))
        XCTAssertEqual(index.themeIDsBySegmentID[rows[0].id], Set(themes.map(\.id)))
        XCTAssertEqual(index.themeIDsBySegmentID[rows[1].id], [themes[1].id])
        XCTAssertEqual(index.themeIDsBySegmentID[rows[2].id], Set(themes.map(\.id)))
        XCTAssertTrue(restored.selectedInterview?.codingUnits.allSatisfy { $0.memo == "Korunacak not" } == true)
        XCTAssertEqual(store.selectedSegmentIDs, [rows[1].id])
        XCTAssertEqual(store.selectedThemeIDs, [themes[1].id])
    }

    @MainActor
    func testRemovingLastThemeFromSubsetDoesNotDeleteOtherRowsCoding() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let rows = try XCTUnwrap(store.selectedInterview?.segments)
        let theme = try XCTUnwrap(store.project.themes.first)
        store.selectedSegmentIDs = [rows[0].id, rows[1].id]
        store.saveCodingSelection(themeIDs: [theme.id], memo: "Not", keepSelection: false)
        store.selectedSegmentIDs = [rows[0].id]
        store.removeThemeFromCurrentSelection(theme.id)

        let index = CodingThemeIndex(codingUnits: try XCTUnwrap(store.selectedInterview?.codingUnits))
        XCTAssertNil(index.themeIDsBySegmentID[rows[0].id])
        XCTAssertEqual(index.themeIDsBySegmentID[rows[1].id], [theme.id])
        XCTAssertTrue(store.themeIDsForCurrentSelection().isEmpty)
    }



    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("CodingThemeIndex-\(UUID().uuidString)")
    }
}
