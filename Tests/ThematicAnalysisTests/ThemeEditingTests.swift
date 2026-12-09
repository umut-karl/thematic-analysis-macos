import Foundation
import XCTest
@testable import ThematicAnalysis

final class ThemeEditingTests: XCTestCase {
    @MainActor
    func testRenamingAndMovingDefaultBranchPersistWithoutRecreatingOldPaths() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        let branch = try XCTUnwrap(store.children(of: nil).first(where: { $0.name == "Experiences" }))
        let child = try XCTUnwrap(store.children(of: branch.id).first)
        let oldPath = store.themePathName(for: branch.id)
        let oldChildPath = store.themePathName(for: child.id)
        let destination = try XCTUnwrap(store.children(of: nil).first(where: { $0.id != branch.id }))
        let segment = try XCTUnwrap(store.selectedInterview?.segments.first)
        store.selectedSegmentIDs = [segment.id]
        store.saveCodingSelection(themeIDs: [child.id], memo: "Korunacak not", keepSelection: true)
        let count = store.project.themes.count

        XCTAssertTrue(store.renameTheme(branch.id, name: "  Yeni deneyimler  "))
        XCTAssertTrue(store.moveTheme(branch.id, toParent: destination.id))

        let restored = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(restored.project.themes.count, count)
        XCTAssertEqual(restored.themeName(branch.id), "Yeni deneyimler")
        XCTAssertEqual(restored.project.themes.first(where: { $0.id == branch.id })?.parentID, destination.id)
        XCTAssertEqual(restored.project.themes.first(where: { $0.id == child.id })?.parentID, branch.id)
        XCTAssertFalse(restored.project.themes.contains { restored.themePathName(for: $0.id) == oldPath })
        XCTAssertFalse(restored.project.themes.contains { restored.themePathName(for: $0.id) == oldChildPath })
        let unit = try XCTUnwrap(restored.codingUnit(containing: segment.id))
        XCTAssertTrue(unit.themeIDs.contains(child.id))
        XCTAssertEqual(unit.memo, "Korunacak not")
    }

    @MainActor
    func testInvalidMovesAndBlankRenameLeaveHierarchyUnchanged() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        let ids = store.addThemeChain(names: ["Üst", "Alt", "Yaprak"], assigningToCurrentSelection: false)
        let before = store.project.themes

        XCTAssertFalse(store.moveTheme(ids[0], toParent: ids[0]))
        XCTAssertFalse(store.moveTheme(ids[0], toParent: ids[2]))
        XCTAssertFalse(store.moveTheme(ids[1], toParent: UUID()))
        XCTAssertFalse(store.renameTheme(ids[0], name: " \n "))
        XCTAssertEqual(store.project.themes, before)
        XCTAssertTrue(store.moveTheme(ids[1], toParent: nil))
        XCTAssertNil(store.project.themes.first(where: { $0.id == ids[1] })?.parentID)
        XCTAssertEqual(store.project.themes.first(where: { $0.id == ids[2] })?.parentID, ids[1])
    }

    @MainActor
    func testManualOrderPersistsAndIsSharedByCatalogAndStore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        let original = store.children(of: nil).map(\.id)
        let second = original[1]
        XCTAssertTrue(store.reorderTheme(second, offset: -1))
        XCTAssertFalse(store.reorderTheme(second, offset: -1))
        XCTAssertTrue(store.renameTheme(second, name: "ZZZ Son İsim"))

        let restored = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        let ordered = restored.children(of: nil).map(\.id)
        XCTAssertEqual(ordered, [second, original[0]] + Array(original.dropFirst(2)))
        XCTAssertEqual(ThemeCatalogIndex(themes: restored.project.themes).roots.map(\.id), ordered)
    }

    func testLegacyThemesDecodeWithoutManualOrder() throws {
        let data = Data("{\"id\":\"\(UUID().uuidString)\",\"name\":\"Eski tema\",\"colorIndex\":0}".utf8)
        XCTAssertNil(try JSONDecoder().decode(ThemeNode.self, from: data).sortOrder)
    }

    @MainActor
    func testTranscriptCorrectionPersistsAndPreservesCodingAndSelection() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        let row = try XCTUnwrap(store.selectedInterview?.segments.first)
        let theme = try XCTUnwrap(store.project.themes.first)
        store.selectedSegmentIDs = [row.id]
        store.saveCodingSelection(themeIDs: [theme.id], memo: "Not", keepSelection: true)
        let units = store.selectedInterview?.codingUnits

        store.updateSegment(row.id) {
            $0.text = "Düzeltilen konuşma metni"
            $0.speaker = "K-01"
            $0.start = "00:01"
            $0.end = "00:05"
        }
        store.persist()

        XCTAssertEqual(store.selectedSegmentIDs, [row.id])
        let restored = AnalysisStore(storageRoot: folder, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(restored.segment(row.id)?.text, "Düzeltilen konuşma metni")
        XCTAssertEqual(restored.segment(row.id)?.speaker, "K-01")
        XCTAssertEqual(restored.segment(row.id)?.start, "00:01")
        XCTAssertEqual(restored.segment(row.id)?.end, "00:05")
        let savedUnits = try XCTUnwrap(restored.selectedInterview?.codingUnits)
        let originalUnits = try XCTUnwrap(units)
        XCTAssertEqual(savedUnits.map(\.id), originalUnits.map(\.id))
        XCTAssertEqual(savedUnits.map(\.segmentIDs), originalUnits.map(\.segmentIDs))
        XCTAssertEqual(savedUnits.map(\.themeIDs), originalUnits.map(\.themeIDs))
        XCTAssertEqual(savedUnits.map(\.memo), originalUnits.map(\.memo))
        for (saved, original) in zip(savedUnits, originalUnits) {
            XCTAssertEqual(saved.createdAt.timeIntervalSince1970, original.createdAt.timeIntervalSince1970, accuracy: 1)
        }
    }
}
