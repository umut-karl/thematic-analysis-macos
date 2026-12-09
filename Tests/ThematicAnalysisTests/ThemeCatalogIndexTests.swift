import XCTest
@testable import ThematicAnalysis

final class ThemeCatalogIndexTests: XCTestCase {
    func testSearchUsesPrecomputedFullPathAndIgnoresDiacritics() {
        let root = ThemeNode(name: "Deneyimler", parentID: nil, colorIndex: 0)
        let child = ThemeNode(name: "İş birliği", parentID: root.id, colorIndex: 1)
        let leaf = ThemeNode(name: "Güven ilişkisi", parentID: child.id, colorIndex: 2)
        let index = ThemeCatalogIndex(themes: [leaf, root, child])

        let result = index.search("is birligi")

        XCTAssertEqual(result.map(\.theme.id), [child.id, leaf.id])
        XCTAssertEqual(result.last?.pathName, "Deneyimler › İş birliği › Güven ilişkisi")
    }

    func testHierarchyIndexReturnsSortedRootsChildrenAndBranches() {
        let secondRoot = ThemeNode(name: "Tutum", parentID: nil, colorIndex: 0)
        let firstRoot = ThemeNode(name: "Bilgi", parentID: nil, colorIndex: 1)
        let childB = ThemeNode(name: "Yöntem", parentID: firstRoot.id, colorIndex: 2)
        let childA = ThemeNode(name: "Araç", parentID: firstRoot.id, colorIndex: 3)
        let index = ThemeCatalogIndex(themes: [secondRoot, childB, firstRoot, childA])

        XCTAssertEqual(index.roots.map(\.name), ["Bilgi", "Tutum"])
        XCTAssertEqual(index.children(of: firstRoot.id).map(\.name), ["Araç", "Yöntem"])
        XCTAssertEqual(index.branchIDs, [firstRoot.id])
    }
}
