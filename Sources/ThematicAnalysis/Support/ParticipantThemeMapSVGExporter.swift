import AppKit
import Foundation
import UniformTypeIdentifiers

enum ParticipantThemeMapSVGExporter {
    static func document(
        interview: Interview,
        themes: [ThemeNode],
        language: AppLanguage = AppLocalization.language
    ) -> String {
        let treeNodes = ParticipantThemeMapAnalytics.visibleTreeNodes(
            for: interview,
            themes: themes,
            expandedThemeIDs: Set(themes.map(\.id))
        )
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        let participantName = participant.isEmpty ? interview.name : participant
        let items = makeItems(interview: interview, treeNodes: treeNodes)
        let layout = ExportLayout(items: items)
        let title = AppLocalization.string("Katılımcı Tema Haritası", language: language)
        let codingUnitLabel = String(
            format: AppLocalization.string("%d kodlama birimi", language: language),
            interview.codingUnits.count
        )

        var body: [String] = []
        body.append("<rect width=\"100%\" height=\"100%\" fill=\"#F7F7F8\"/>")
        body.append(textElement(title, x: 34, y: 42, size: 24, weight: 650, color: "#202124"))
        body.append(textElement(participantName, x: 34, y: 68, size: 13, weight: 400, color: "#6F7278"))

        for edge in layout.edges {
            guard let start = layout.positions[edge.parent],
                  let end = layout.positions[edge.child],
                  let child = items.first(where: { $0.id == edge.child }) else { continue }
            body.append(connector(from: start, to: end, color: child.color))
        }
        for rootID in layout.rootIDs {
            guard let end = layout.positions[rootID],
                  let root = items.first(where: { $0.id == rootID }) else { continue }
            body.append(connector(from: layout.center, to: end, color: root.color, centerNode: true))
        }

        body.append(participantNode(
            name: participantName,
            detail: codingUnitLabel,
            center: layout.center
        ))
        for item in items {
            guard let center = layout.positions[item.id] else { continue }
            body.append(node(item, at: center, language: language))
        }

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(Int(layout.size.width))" height="\(Int(layout.size.height))" viewBox="0 0 \(Int(layout.size.width)) \(Int(layout.size.height))">
          <title>\(escape(title)) — \(escape(participantName))</title>
          \(body.joined(separator: "\n  "))
        </svg>
        """
    }

    private static func makeItems(
        interview: Interview,
        treeNodes: [ParticipantThemeTreeNode]
    ) -> [ExportItem] {
        let nodeIDs = Set(treeNodes.map(\.themeID))
        var result = treeNodes.map { node in
            ExportItem(
                id: node.themeID.uuidString,
                parentID: node.parentID?.uuidString,
                title: node.themeName,
                detail: nil,
                count: node.codingUnitCount,
                color: colorHex(node.colorIndex),
                kind: .theme
            )
        }
        let segmentsByID = Dictionary(uniqueKeysWithValues: interview.segments.map { ($0.id, $0) })

        for unit in interview.codingUnits {
            let segments = unit.segmentIDs.compactMap { segmentsByID[$0] }.sorted { $0.order < $1.order }
            let quote = segments.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else { continue }
            let time = [segments.first?.start, segments.last?.end]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "–")
            for themeID in unit.themeIDs where nodeIDs.contains(themeID) {
                result.append(ExportItem(
                    id: "\(themeID.uuidString)-\(unit.id.uuidString)",
                    parentID: themeID.uuidString,
                    title: time,
                    detail: quote,
                    count: nil,
                    color: result.first(where: { $0.id == themeID.uuidString })?.color ?? "#0A84FF",
                    kind: .evidence
                ))
            }
        }
        return result
    }

    private static func participantNode(name: String, detail: String, center: CGPoint) -> String {
        let width: CGFloat = 190
        let height: CGFloat = 74
        let x = center.x - width / 2
        let y = center.y - height / 2
        return """
        <g>
          <rect x="\(number(x))" y="\(number(y))" width="\(number(width))" height="\(number(height))" rx="12" fill="#FFFFFF" stroke="#73767C" stroke-width="1.5"/>
          \(textElement("●  \(name)", x: x + 16, y: y + 31, size: 15, weight: 650, color: "#26272A"))
          \(textElement(detail, x: x + 16, y: y + 54, size: 11, weight: 400, color: "#73767C"))
        </g>
        """
    }

    private static func node(_ item: ExportItem, at center: CGPoint, language: AppLanguage) -> String {
        let size = item.size
        let x = center.x - size.width / 2
        let y = center.y - size.height / 2
        switch item.kind {
        case .theme:
            let count = item.count.map(String.init) ?? ""
            return """
            <g>
              <rect x="\(number(x))" y="\(number(y))" width="\(number(size.width))" height="\(number(size.height))" rx="9" fill="\(item.color)" fill-opacity="0.10" stroke="\(item.color)" stroke-width="1.4"/>
              <circle cx="\(number(x + 13))" cy="\(number(center.y))" r="3.5" fill="\(item.color)"/>
              \(multilineText(item.title, x: x + 23, y: y + 19, width: size.width - 58, size: 12, weight: 600, color: "#252629", maxCharacters: 24))
              \(textElement(count, x: x + size.width - 15, y: center.y + 4, size: 10, weight: 500, color: "#72757B", anchor: "end"))
            </g>
            """
        case .evidence:
            let label = AppLocalization.string("Bağlı ifade", language: language)
            let title = item.title.isEmpty ? label : "\(label) · \(item.title)"
            return """
            <g>
              <rect x="\(number(x))" y="\(number(y))" width="\(number(size.width))" height="\(number(size.height))" rx="10" fill="#FFFFFF" stroke="\(item.color)" stroke-width="1.2"/>
              \(textElement(title, x: x + 15, y: y + 20, size: 10, weight: 650, color: item.color))
              \(multilineText(item.detail ?? "", x: x + 15, y: y + 42, width: size.width - 30, size: 12, weight: 400, color: "#303236", maxCharacters: 48))
            </g>
            """
        }
    }

    private static func connector(from: CGPoint, to: CGPoint, color: String, centerNode: Bool = false) -> String {
        let right = to.x > from.x
        let startHalfWidth: CGFloat = centerNode ? 95 : 105
        let endHalfWidth: CGFloat = 105
        let startX = from.x + (right ? startHalfWidth : -startHalfWidth)
        let endX = to.x + (right ? -endHalfWidth : endHalfWidth)
        let middleX = (startX + endX) / 2
        return "<path d=\"M \(number(startX)) \(number(from.y)) C \(number(middleX)) \(number(from.y)), \(number(middleX)) \(number(to.y)), \(number(endX)) \(number(to.y))\" fill=\"none\" stroke=\"\(color)\" stroke-opacity=\"0.70\" stroke-width=\"1.7\" stroke-linecap=\"round\"/>"
    }

    private static func multilineText(
        _ value: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        size: CGFloat,
        weight: Int,
        color: String,
        maxCharacters: Int
    ) -> String {
        let lines = wrappedLines(value, maxCharacters: maxCharacters)
        let spans = lines.enumerated().map { index, line in
            "<tspan x=\"\(number(x))\" dy=\"\(index == 0 ? 0 : size * 1.35)\">\(escape(line))</tspan>"
        }.joined()
        return "<text x=\"\(number(x))\" y=\"\(number(y))\" font-family=\"-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif\" font-size=\"\(number(size))\" font-weight=\"\(weight)\" fill=\"\(color)\">\(spans)</text>"
    }

    private static func textElement(
        _ value: String,
        x: CGFloat,
        y: CGFloat,
        size: CGFloat,
        weight: Int,
        color: String,
        anchor: String = "start"
    ) -> String {
        "<text x=\"\(number(x))\" y=\"\(number(y))\" text-anchor=\"\(anchor)\" font-family=\"-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif\" font-size=\"\(number(size))\" font-weight=\"\(weight)\" fill=\"\(color)\">\(escape(value))</text>"
    }

    private static func wrappedLines(_ value: String, maxCharacters: Int) -> [String] {
        let words = value.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [""] }
        var lines: [String] = []
        var current = ""
        for word in words {
            if current.isEmpty {
                current = word
            } else if current.count + word.count + 1 <= maxCharacters {
                current += " \(word)"
            } else {
                lines.append(current)
                current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func number(_ value: CGFloat) -> String {
        String(format: "%.1f", value)
    }

    private static func colorHex(_ index: Int) -> String {
        let colors = [
            "#FF8A1F", "#E5A900", "#0A84FF", "#AF52DE", "#00AFA5", "#FF2D55",
            "#159CB3", "#5856D6", "#32ADE6", "#9A7755", "#28A745", "#FF3B30"
        ]
        return colors[abs(index) % colors.count]
    }
}

private struct ExportItem {
    enum Kind: Equatable { case theme, evidence }

    let id: String
    let parentID: String?
    let title: String
    let detail: String?
    let count: Int?
    let color: String
    let kind: Kind

    var size: CGSize {
        switch kind {
        case .theme:
            let lineCount = max(1, ParticipantThemeMapSVGExporter.lineCount(title, maxCharacters: 24))
            return CGSize(width: 210, height: max(46, CGFloat(lineCount) * 16 + 20))
        case .evidence:
            let lineCount = max(1, ParticipantThemeMapSVGExporter.lineCount(detail ?? "", maxCharacters: 48))
            return CGSize(width: 360, height: CGFloat(lineCount) * 16.2 + 58)
        }
    }
}

private struct ExportLayout {
    struct Edge { let parent: String; let child: String }

    var positions: [String: CGPoint] = [:]
    var edges: [Edge] = []
    var rootIDs: [String] = []
    var center: CGPoint = .zero
    var size: CGSize = .zero

    init(items: [ExportItem]) {
        let grouped = Dictionary(grouping: items, by: \.parentID)
        let roots = (grouped[nil] ?? []).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        rootIDs = roots.map(\.id)

        func estimatedSpan(_ item: ExportItem) -> CGFloat {
            let children = grouped[item.id] ?? []
            guard !children.isEmpty else { return item.size.height + 24 }
            return children.reduce(0) { $0 + estimatedSpan($1) }
        }

        var leftRoots: [ExportItem] = []
        var rightRoots: [ExportItem] = []
        var leftSpan: CGFloat = 0
        var rightSpan: CGFloat = 0
        for root in roots.sorted(by: { estimatedSpan($0) > estimatedSpan($1) }) {
            let span = estimatedSpan(root)
            if leftSpan <= rightSpan {
                leftRoots.append(root)
                leftSpan += span
            } else {
                rightRoots.append(root)
                rightSpan += span
            }
        }
        leftRoots.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        rightRoots.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        func depth(_ item: ExportItem) -> Int {
            let children = grouped[item.id] ?? []
            return children.map { depth($0) + 1 }.max() ?? 0
        }
        let leftDepth = leftRoots.map(depth).max() ?? 0
        let rightDepth = rightRoots.map(depth).max() ?? 0
        let stepX: CGFloat = 390
        let centerX = CGFloat(leftDepth) * stepX + 530
        var leftIDs: [String] = []
        var rightIDs: [String] = []

        func place(
            _ item: ExportItem,
            level: Int,
            direction: CGFloat,
            cursor: inout CGFloat,
            sideIDs: inout [String]
        ) -> CGFloat {
            sideIDs.append(item.id)
            let children = (grouped[item.id] ?? []).sorted {
                if $0.kind != $1.kind { return $0.kind == .theme }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            let y: CGFloat
            if children.isEmpty {
                y = cursor + item.size.height / 2
                cursor += item.size.height + 24
            } else {
                var childCenters: [CGFloat] = []
                for child in children {
                    edges.append(Edge(parent: item.id, child: child.id))
                    childCenters.append(place(child, level: level + 1, direction: direction, cursor: &cursor, sideIDs: &sideIDs))
                }
                y = ((childCenters.first ?? cursor) + (childCenters.last ?? cursor)) / 2
            }
            let x = direction < 0
                ? centerX - 265 - CGFloat(level) * stepX
                : centerX + 265 + CGFloat(level) * stepX
            positions[item.id] = CGPoint(x: x, y: y)
            return y
        }

        var leftCursor: CGFloat = 0
        var rightCursor: CGFloat = 0
        for root in leftRoots { _ = place(root, level: 0, direction: -1, cursor: &leftCursor, sideIDs: &leftIDs) }
        for root in rightRoots { _ = place(root, level: 0, direction: 1, cursor: &rightCursor, sideIDs: &rightIDs) }

        let contentHeight = max(leftCursor, rightCursor, 160)
        let leftShift = (contentHeight - leftCursor) / 2 + 92
        let rightShift = (contentHeight - rightCursor) / 2 + 92
        for id in leftIDs { positions[id]?.y += leftShift }
        for id in rightIDs { positions[id]?.y += rightShift }

        let rightEdge = centerX + 265 + CGFloat(rightDepth) * stepX + 220
        size = CGSize(width: max(rightEdge + 40, centerX + 360), height: contentHeight + 184)
        center = CGPoint(x: centerX, y: 92 + contentHeight / 2)
    }
}

extension ParticipantThemeMapSVGExporter {
    fileprivate static func lineCount(_ value: String, maxCharacters: Int) -> Int {
        wrappedLines(value, maxCharacters: maxCharacters).count
    }
}
