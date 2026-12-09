import Foundation
import XCTest
@testable import ThematicAnalysis

final class ThemeMapLayoutTests: XCTestCase {
    func testTurkishSiblingOrderMatchesThemeList() {
        let root = ThemeNode(name: "Deneyimler", parentID: nil, colorIndex: 0)
        let children = ["Yapay zekâ ile etkileşim", "İş Birliği", "Sorumluluk"].map {
            ThemeNode(name: $0, parentID: root.id, colorIndex: 1)
        }
        let themes = [root] + children
        let layout = ThemeMapLayout(themes: themes, collapsed: [])
        let byID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0.name) })

        XCTAssertEqual(layout.edges.filter { $0.parent == root.id }.compactMap { byID[$0.child] },
                       ["İş Birliği", "Sorumluluk", "Yapay zekâ ile etkileşim"])
        assertMatchesList(themes)
    }

    @MainActor
    func testMapReflectsRenameMoveReorderAndDeletionWithoutChangingList() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let parent = try XCTUnwrap(store.addTheme(name: "Yeni ana tema", parentID: nil))
        let first = try XCTUnwrap(store.addTheme(name: "İlk alt tema", parentID: parent))
        let second = try XCTUnwrap(store.addTheme(name: "Son alt tema", parentID: parent))
        let leaf = try XCTUnwrap(store.addTheme(name: "Yaprak", parentID: second))
        XCTAssertTrue(store.reorderTheme(second, offset: -1))
        assertMatchesList(store.project.themes)
        XCTAssertEqual(ThemeMapLayout(themes: store.project.themes, collapsed: []).edges.filter { $0.parent == parent }.map(\.child), [second, first])

        XCTAssertTrue(store.renameTheme(second, name: "Değişen ad"))
        XCTAssertTrue(store.moveTheme(second, toParent: first))
        assertMatchesList(store.project.themes)
        let moved = ThemeMapLayout(themes: store.project.themes, collapsed: [])
        XCTAssertTrue(moved.edges.contains { $0.parent == first && $0.child == second })
        XCTAssertEqual(moved.pathNames[leaf], "Yeni ana tema › İlk alt tema › Değişen ad › Yaprak")
        _ = store.deleteTheme(second)
        assertMatchesList(store.project.themes)
        let deleted = ThemeMapLayout(themes: store.project.themes, collapsed: [])
        XCTAssertNil(deleted.positions[second])
        XCTAssertNil(deleted.positions[leaf])
        assertMatchesList(AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject()).project.themes)
    }

    func testCollapsingOnlyHidesDescendantsAndRetainsListPaths() {
        let root = ThemeNode(name: "Ana", parentID: nil, colorIndex: 0)
        let child = ThemeNode(name: "Alt", parentID: root.id, colorIndex: 1)
        let leaf = ThemeNode(name: "Yaprak", parentID: child.id, colorIndex: 2)
        let sibling = ThemeNode(name: "Diğer", parentID: root.id, colorIndex: 3)
        let themes = [root, child, leaf, sibling]
        let collapsed = ThemeMapLayout(themes: themes, collapsed: [child.id])
        XCTAssertEqual(Set(collapsed.positions.keys), [root.id, child.id, sibling.id])
        XCTAssertEqual(collapsed.childCounts[child.id], 1)
        XCTAssertEqual(collapsed.pathNames[leaf.id], "Ana › Alt › Yaprak")
        assertMatchesList(themes)
    }

    @MainActor
    func testCurrentProjectFixtureMatchesListAndFitsEntireMap() throws {
        guard let path = ProcessInfo.processInfo.environment["TEMATIK_THEME_FIXTURE_PATH"] else {
            throw XCTSkip("Güncel proje fixture yolu verilmedi")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let project = try JSONDecoder.tematik.decode(AnalysisProject.self, from: data)
        assertMatchesList(project.themes)
        let layout = ThemeMapLayout(themes: project.themes, collapsed: [])
        let camera = ThemeMapViewportState()
        let viewport = CGSize(width: 1_000, height: 700)
        camera.fit(layoutSize: layout.size, in: viewport)
        XCTAssertLessThanOrEqual(layout.size.width * camera.zoom, viewport.width - 69)
        XCTAssertLessThanOrEqual(layout.size.height * camera.zoom, viewport.height - 69)
    }

    private func assertMatchesList(_ themes: [ThemeNode], file: StaticString = #filePath, line: UInt = #line) {
        let catalog = ThemeCatalogIndex(themes: themes)
        let map = ThemeMapLayout(themes: themes, collapsed: [])
        XCTAssertEqual(map.rootIDs, catalog.roots.map(\.id), file: file, line: line)
        XCTAssertEqual(Set(map.positions.keys), Set(themes.map(\.id)), file: file, line: line)
        XCTAssertEqual(map.edges.count, themes.filter { $0.parentID != nil }.count, file: file, line: line)
        for theme in themes {
            XCTAssertEqual(map.pathNames[theme.id], catalog.pathName(for: theme.id), file: file, line: line)
            XCTAssertEqual(map.childCounts[theme.id], catalog.children(of: theme.id).count, file: file, line: line)
            XCTAssertEqual(map.edges.filter { $0.parent == theme.id }.map(\.child), catalog.children(of: theme.id).map(\.id), file: file, line: line)
            for child in catalog.children(of: theme.id) {
                XCTAssertTrue(map.edges.contains { $0.parent == theme.id && $0.child == child.id }, file: file, line: line)
            }
        }
    }
}
