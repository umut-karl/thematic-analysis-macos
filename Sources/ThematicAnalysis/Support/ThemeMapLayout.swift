import Foundation
import CoreGraphics

struct ThemeMapLayout: Equatable {
    struct Edge: Identifiable, Equatable {
        let parent: UUID
        let child: UUID
        var id: UUID { child }
    }
    var positions: [UUID: CGPoint] = [:]
    var edges: [Edge] = []
    var rootIDs: [UUID] = []
    var childCounts: [UUID: Int] = [:]
    var colorIndexes: [UUID: Int] = [:]
    var pathNames: [UUID: String] = [:]
    var centerPosition: CGPoint = .zero
    var size = CGSize(width: 900, height: 600)

    init(themes: [ThemeNode], collapsed: Set<UUID>) {
        let catalog = ThemeCatalogIndex(themes: themes)
        childCounts = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, catalog.children(of: $0.id).count) })
        colorIndexes = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0.colorIndex) })

        pathNames = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, catalog.pathName(for: $0.id) ?? $0.name) })

        let roots = catalog.roots
        rootIDs = roots.map(\.id)
        let leftRoots = roots.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }
        let rightRoots = roots.enumerated().compactMap { !$0.offset.isMultiple(of: 2) ? $0.element : nil }

        func maximumDepth(_ node: ThemeNode, depth: Int = 0) -> Int {
            let children = collapsed.contains(node.id) ? [] : catalog.children(of: node.id)
            return children.map { maximumDepth($0, depth: depth + 1) }.max() ?? depth
        }
        let leftDepth = leftRoots.map { maximumDepth($0) }.max() ?? 0
        let rightDepth = rightRoots.map { maximumDepth($0) }.max() ?? 0
        let centerX = CGFloat(leftDepth + 1) * 250 + 210
        let rowHeight: CGFloat = 68
        var leftIDs: [UUID] = [], rightIDs: [UUID] = []

        func place(_ node: ThemeNode, depth: Int, direction: CGFloat, row: inout Int, sideIDs: inout [UUID]) -> CGFloat {
            sideIDs.append(node.id)
            let children = collapsed.contains(node.id) ? [] : catalog.children(of: node.id)
            let centerRow: CGFloat
            if children.isEmpty {
                centerRow = CGFloat(row)
                row += 1
            } else {
                var childRows: [CGFloat] = []
                for child in children {
                    edges.append(Edge(parent: node.id, child: child.id))
                    childRows.append(place(child, depth: depth + 1, direction: direction, row: &row, sideIDs: &sideIDs))
                }
                centerRow = ((childRows.first ?? 0) + (childRows.last ?? 0)) / 2
            }
            let x = direction < 0
                ? centerX - 240 - 190 - CGFloat(depth) * 250
                : centerX + 240 + CGFloat(depth) * 250
            positions[node.id] = CGPoint(x: x, y: centerRow * rowHeight)
            return centerRow
        }

        var leftRows = 0, rightRows = 0
        for root in leftRoots { _ = place(root, depth: 0, direction: -1, row: &leftRows, sideIDs: &leftIDs) }
        for root in rightRoots { _ = place(root, depth: 0, direction: 1, row: &rightRows, sideIDs: &rightIDs) }

        let totalRows = max(leftRows, rightRows, 1)
        let leftShift = CGFloat(totalRows - leftRows) * rowHeight / 2
        let rightShift = CGFloat(totalRows - rightRows) * rowHeight / 2
        for id in leftIDs { positions[id]?.y += leftShift }
        for id in rightIDs { positions[id]?.y += rightShift }

        let rightEdge = centerX + 240 + CGFloat(rightDepth) * 250 + 190
        size = CGSize(width: max(rightEdge + 30, centerX + 240), height: CGFloat(totalRows) * rowHeight + 50)
        centerPosition = CGPoint(x: centerX - 70, y: max(12, (size.height - 48) / 2))
    }
}
