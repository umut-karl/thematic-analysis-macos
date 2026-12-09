import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

@MainActor
enum ParticipantThemeMapPDFRenderer {
    private static let pageSize = CGSize(width: 1_190, height: 842) // A3 landscape, points

    static func pdfData(
        interview: Interview,
        themes: [ThemeNode],
        language: AppLanguage = AppLocalization.language
    ) throws -> Data {
        let model = ParticipantMapPDFModel(interview: interview, themes: themes)
        let pages = ParticipantMapPDFPaginator.pages(model: model)
        let document = PDFDocument()

        for (index, page) in pages.enumerated() {
            let view = ParticipantMapPDFPageView(
                frame: CGRect(origin: .zero, size: pageSize),
                page: page,
                participantName: model.participantName,
                pageNumber: index + 1,
                pageCount: pages.count,
                language: language
            )
            let pageData = view.dataWithPDF(inside: view.bounds)
            guard let sourceDocument = PDFDocument(data: pageData),
                  let pdfPage = sourceDocument.page(at: 0) else {
                throw exportError()
            }
            document.insert(pdfPage, at: document.pageCount)
        }

        guard let data = document.dataRepresentation(), !data.isEmpty else {
            throw exportError()
        }
        return data
    }

    // Kept for focused renderer tests and small standalone SVG previews.
    static func pdfData(svg: String) throws -> Data {
        guard let image = NSImage(data: Data(svg.utf8)), image.size.width > 0, image.size.height > 0 else {
            throw exportError()
        }
        let view = ParticipantMapSVGPageView(frame: CGRect(origin: .zero, size: image.size))
        view.image = image
        return view.dataWithPDF(inside: view.bounds)
    }

    private static func exportError() -> NSError {
        NSError(
            domain: "ThematicAnalysis.ParticipantMapPDF",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: AppLocalization.string("Katılımcı haritası PDF olarak oluşturulamadı.")]
        )
    }
}

private struct ParticipantMapPDFTheme {
    let id: UUID
    let name: String
    let parentID: UUID?
    let rootID: UUID
    let colorIndex: Int
    let count: Int
    let depth: Int
    let path: [String]
}

private struct ParticipantMapPDFEvidence {
    let themeID: UUID
    let rootID: UUID
    let path: [String]
    let time: String
    let quote: String
    let order: Int
    let colorIndex: Int
    let continuation: Bool
}

private struct ParticipantMapPDFModel {
    let participantName: String
    let codingUnitCount: Int
    let roots: [ParticipantMapPDFTheme]
    let themesByRoot: [UUID: [ParticipantMapPDFTheme]]
    let evidenceByRoot: [UUID: [ParticipantMapPDFEvidence]]

    init(interview: Interview, themes: [ThemeNode]) {
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        participantName = participant.isEmpty ? interview.name : participant
        codingUnitCount = interview.codingUnits.count

        let visible = ParticipantThemeMapAnalytics.visibleTreeNodes(
            for: interview,
            themes: themes,
            expandedThemeIDs: Set(themes.map(\.id))
        )
        let sourceByID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0) })
        let visibleIDs = Set(visible.map(\.themeID))

        func path(for id: UUID) -> [ThemeNode] {
            var result: [ThemeNode] = []
            var currentID: UUID? = id
            var visited: Set<UUID> = []
            while let candidate = currentID,
                  let node = sourceByID[candidate],
                  visited.insert(candidate).inserted {
                result.append(node)
                currentID = node.parentID
            }
            return result.reversed()
        }

        let mappedThemes = visible.compactMap { visibleNode -> ParticipantMapPDFTheme? in
            let ancestry = path(for: visibleNode.themeID)
            guard let root = ancestry.first else { return nil }
            return ParticipantMapPDFTheme(
                id: visibleNode.themeID,
                name: visibleNode.themeName,
                parentID: visibleNode.parentID,
                rootID: root.id,
                colorIndex: visibleNode.colorIndex,
                count: visibleNode.codingUnitCount,
                depth: max(0, ancestry.count - 1),
                path: ancestry.map(\.name)
            )
        }
        roots = mappedThemes.filter { $0.parentID == nil }.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        themesByRoot = Dictionary(grouping: mappedThemes, by: \.rootID).mapValues { values in
            values.sorted { lhs, rhs in
                let left = lhs.path.joined(separator: " / ")
                let right = rhs.path.joined(separator: " / ")
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }
        }

        let segmentsByID = Dictionary(uniqueKeysWithValues: interview.segments.map { ($0.id, $0) })
        var evidence: [ParticipantMapPDFEvidence] = []
        for unit in interview.codingUnits {
            let segments = unit.segmentIDs.compactMap { segmentsByID[$0] }.sorted { $0.order < $1.order }
            let quote = segments.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else { continue }
            let time = [segments.first?.start, segments.last?.end]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "-")
            let order = segments.first?.order ?? Int.max

            for themeID in unit.themeIDs where visibleIDs.contains(themeID) {
                let ancestry = path(for: themeID)
                guard let root = ancestry.first else { continue }
                evidence.append(ParticipantMapPDFEvidence(
                    themeID: themeID,
                    rootID: root.id,
                    path: ancestry.map(\.name),
                    time: time,
                    quote: quote,
                    order: order,
                    colorIndex: sourceByID[themeID]?.colorIndex ?? 0,
                    continuation: false
                ))
            }
        }
        evidenceByRoot = Dictionary(grouping: evidence, by: \.rootID).mapValues { values in
            values.sorted { lhs, rhs in
                let left = lhs.path.joined(separator: " / ")
                let right = rhs.path.joined(separator: " / ")
                if left != right { return left.localizedCaseInsensitiveCompare(right) == .orderedAscending }
                return lhs.order < rhs.order
            }
        }
    }
}

private enum ParticipantMapPDFPage {
    case overview(roots: [ParticipantMapPDFTheme], part: Int, partCount: Int, codingUnitCount: Int)
    case hierarchy(root: ParticipantMapPDFTheme, rows: [ParticipantMapPDFTheme], part: Int, partCount: Int)
    case evidence(root: ParticipantMapPDFTheme, cards: [ParticipantMapPDFEvidence])
}

private enum ParticipantMapPDFPaginator {
    private static let rootsPerOverviewPage = 8
    private static let hierarchyRowsPerPage = 13
    private static let evidenceWidth: CGFloat = 1_074
    private static let evidenceAvailableHeight: CGFloat = 620

    static func pages(model: ParticipantMapPDFModel) -> [ParticipantMapPDFPage] {
        var pages: [ParticipantMapPDFPage] = []
        let rootChunks = model.roots.chunked(maxCount: rootsPerOverviewPage)
        let safeRootChunks = rootChunks.isEmpty ? [[]] : rootChunks
        for (index, roots) in safeRootChunks.enumerated() {
            pages.append(.overview(
                roots: roots,
                part: index + 1,
                partCount: safeRootChunks.count,
                codingUnitCount: model.codingUnitCount
            ))
        }

        for root in model.roots {
            let rows = model.themesByRoot[root.id] ?? [root]
            let hierarchyChunks = rows.balancedChunked(maxCount: hierarchyRowsPerPage)
            for (index, chunk) in hierarchyChunks.enumerated() {
                pages.append(.hierarchy(
                    root: root,
                    rows: chunk,
                    part: index + 1,
                    partCount: hierarchyChunks.count
                ))
            }

            let evidence = (model.evidenceByRoot[root.id] ?? []).flatMap(splitEvidenceIfNeeded)
            var pageCards: [ParticipantMapPDFEvidence] = []
            var usedHeight: CGFloat = 0
            for card in evidence {
                let height = evidenceCardHeight(card, width: evidenceWidth)
                let required = height + (pageCards.isEmpty ? 0 : 14)
                if !pageCards.isEmpty, usedHeight + required > evidenceAvailableHeight {
                    pages.append(.evidence(root: root, cards: pageCards))
                    pageCards = []
                    usedHeight = 0
                }
                pageCards.append(card)
                usedHeight += height + (pageCards.count == 1 ? 0 : 14)
            }
            if !pageCards.isEmpty { pages.append(.evidence(root: root, cards: pageCards)) }
        }
        return pages
    }

    static func evidenceCardHeight(_ card: ParticipantMapPDFEvidence, width: CGFloat) -> CGFloat {
        72 + ParticipantMapPDFDrawing.textHeight(
            card.quote,
            width: width - 44,
            font: .systemFont(ofSize: 13),
            lineSpacing: 3
        )
    }

    private static func splitEvidenceIfNeeded(_ evidence: ParticipantMapPDFEvidence) -> [ParticipantMapPDFEvidence] {
        let maximumQuoteHeight = evidenceAvailableHeight - 84
        if ParticipantMapPDFDrawing.textHeight(
            evidence.quote,
            width: evidenceWidth - 44,
            font: .systemFont(ofSize: 13),
            lineSpacing: 3
        ) <= maximumQuoteHeight {
            return [evidence]
        }

        var words = evidence.quote.split(whereSeparator: \.isWhitespace).map(String.init)
        var chunks: [String] = []
        while !words.isEmpty {
            var low = 1
            var high = words.count
            var best = 1
            while low <= high {
                let middle = (low + high) / 2
                let candidate = words.prefix(middle).joined(separator: " ")
                let height = ParticipantMapPDFDrawing.textHeight(
                    candidate,
                    width: evidenceWidth - 44,
                    font: .systemFont(ofSize: 13),
                    lineSpacing: 3
                )
                if height <= maximumQuoteHeight {
                    best = middle
                    low = middle + 1
                } else {
                    high = middle - 1
                }
            }
            chunks.append(words.prefix(best).joined(separator: " "))
            words.removeFirst(best)
        }
        return chunks.enumerated().map { index, quote in
            ParticipantMapPDFEvidence(
                themeID: evidence.themeID,
                rootID: evidence.rootID,
                path: evidence.path,
                time: evidence.time,
                quote: quote,
                order: evidence.order,
                colorIndex: evidence.colorIndex,
                continuation: index > 0
            )
        }
    }
}

private final class ParticipantMapPDFPageView: NSView {
    let page: ParticipantMapPDFPage
    let participantName: String
    let pageNumber: Int
    let pageCount: Int
    let language: AppLanguage

    init(
        frame: CGRect,
        page: ParticipantMapPDFPage,
        participantName: String,
        pageNumber: Int,
        pageCount: Int,
        language: AppLanguage
    ) {
        self.page = page
        self.participantName = participantName
        self.pageNumber = pageNumber
        self.pageCount = pageCount
        self.language = language
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        drawHeader()
        switch page {
        case let .overview(roots, part, partCount, codingUnitCount):
            drawOverview(roots: roots, part: part, partCount: partCount, codingUnitCount: codingUnitCount)
        case let .hierarchy(root, rows, part, partCount):
            drawHierarchy(root: root, rows: rows, part: part, partCount: partCount)
        case let .evidence(root, cards):
            drawEvidence(root: root, cards: cards)
        }
        drawFooter()
    }

    private func drawHeader() {
        ParticipantMapPDFDrawing.text(
            local("Katılımcı Tema Haritası", "Participant Theme Map"),
            in: CGRect(x: 48, y: 30, width: 760, height: 30),
            font: .systemFont(ofSize: 22, weight: .semibold),
            color: .labelColor
        )
        ParticipantMapPDFDrawing.text(
            participantName,
            in: CGRect(x: 48, y: 62, width: 760, height: 22),
            font: .systemFont(ofSize: 12, weight: .medium),
            color: .secondaryLabelColor
        )
        NSColor.separatorColor.setStroke()
        let line = NSBezierPath()
        line.move(to: CGPoint(x: 48, y: 98))
        line.line(to: CGPoint(x: bounds.width - 48, y: 98))
        line.lineWidth = 1
        line.stroke()
    }

    private func drawFooter() {
        NSColor.separatorColor.setStroke()
        let line = NSBezierPath()
        line.move(to: CGPoint(x: 48, y: bounds.height - 42))
        line.line(to: CGPoint(x: bounds.width - 48, y: bounds.height - 42))
        line.lineWidth = 1
        line.stroke()
        ParticipantMapPDFDrawing.text(
            "\(pageNumber) / \(pageCount)",
            in: CGRect(x: bounds.width - 150, y: bounds.height - 31, width: 102, height: 18),
            font: .monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            color: .secondaryLabelColor,
            alignment: .right
        )
    }

    private func drawOverview(
        roots: [ParticipantMapPDFTheme],
        part: Int,
        partCount: Int,
        codingUnitCount: Int
    ) {
        let sectionTitle = partCount > 1
            ? "\(local("Genel Bakış", "Overview")) \(part)/\(partCount)"
            : local("Genel Bakış", "Overview")
        ParticipantMapPDFDrawing.text(
            sectionTitle,
            in: CGRect(x: 48, y: 120, width: 600, height: 30),
            font: .systemFont(ofSize: 18, weight: .semibold),
            color: .labelColor
        )
        ParticipantMapPDFDrawing.text(
            local(
                "Haritada yalnızca katılımcının kodlamalarında kullanılan ana temalar yer alır.",
                "Only main themes used in this participant's coding are shown."
            ),
            in: CGRect(x: 48, y: 151, width: 780, height: 22),
            font: .systemFont(ofSize: 11),
            color: .secondaryLabelColor
        )

        let rowHeight: CGFloat = 68
        let rowGap: CGFloat = 12
        let stackHeight = CGFloat(max(1, roots.count)) * rowHeight + CGFloat(max(0, roots.count - 1)) * rowGap
        let startY = 190 + max(0, (560 - stackHeight) / 2)
        let participantRect = CGRect(x: 58, y: startY + stackHeight / 2 - 54, width: 270, height: 108)
        ParticipantMapPDFDrawing.card(participantRect, fill: NSColor(calibratedWhite: 0.97, alpha: 1), stroke: .tertiaryLabelColor, radius: 14, lineWidth: 1.4)
        ParticipantMapPDFDrawing.text(
            participantName,
            in: participantRect.insetBy(dx: 20, dy: 22),
            font: .systemFont(ofSize: 17, weight: .semibold),
            color: .labelColor
        )
        ParticipantMapPDFDrawing.text(
            String(format: local("%d kodlama birimi", "%d coding units"), codingUnitCount),
            in: CGRect(x: participantRect.minX + 20, y: participantRect.minY + 62, width: participantRect.width - 40, height: 20),
            font: .systemFont(ofSize: 11),
            color: .secondaryLabelColor
        )

        for (index, root) in roots.enumerated() {
            let rect = CGRect(x: 505, y: startY + CGFloat(index) * (rowHeight + rowGap), width: 610, height: rowHeight)
            let color = ParticipantMapPDFDrawing.color(root.colorIndex)
            let start = CGPoint(x: participantRect.maxX, y: participantRect.midY)
            let end = CGPoint(x: rect.minX, y: rect.midY)
            ParticipantMapPDFDrawing.connector(from: start, to: end, color: color)
            ParticipantMapPDFDrawing.card(rect, fill: color.withAlphaComponent(0.07), stroke: color, radius: 11, lineWidth: 1.4)
            ParticipantMapPDFDrawing.circle(center: CGPoint(x: rect.minX + 20, y: rect.midY), radius: 4, color: color)
            ParticipantMapPDFDrawing.text(
                root.name,
                in: CGRect(x: rect.minX + 35, y: rect.minY + 14, width: rect.width - 150, height: 24),
                font: .systemFont(ofSize: 14, weight: .semibold),
                color: .labelColor
            )
            ParticipantMapPDFDrawing.text(
                String(format: local("%d kodlama", "%d codings"), root.count),
                in: CGRect(x: rect.maxX - 125, y: rect.minY + 15, width: 100, height: 22),
                font: .monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                color: .secondaryLabelColor,
                alignment: .right
            )
            ParticipantMapPDFDrawing.text(
                local("Ayrıntılı hiyerarşi sonraki sayfalarda", "Detailed hierarchy follows"),
                in: CGRect(x: rect.minX + 35, y: rect.minY + 39, width: rect.width - 65, height: 18),
                font: .systemFont(ofSize: 10),
                color: .secondaryLabelColor
            )
        }
    }

    private func drawHierarchy(
        root: ParticipantMapPDFTheme,
        rows: [ParticipantMapPDFTheme],
        part: Int,
        partCount: Int
    ) {
        let suffix = partCount > 1 ? "  \(part)/\(partCount)" : ""
        ParticipantMapPDFDrawing.text(
            "\(root.name) - \(local("Tema Hiyerarşisi", "Theme Hierarchy"))\(suffix)",
            in: CGRect(x: 48, y: 120, width: 850, height: 30),
            font: .systemFont(ofSize: 18, weight: .semibold),
            color: .labelColor
        )
        ParticipantMapPDFDrawing.text(
            local("Yalnızca kodlama içeren dallar gösterilir.", "Only branches containing coding are shown."),
            in: CGRect(x: 48, y: 151, width: 700, height: 20),
            font: .systemFont(ofSize: 11),
            color: .secondaryLabelColor
        )

        let color = ParticipantMapPDFDrawing.color(root.colorIndex)
        let rowHeight: CGFloat = 36
        let gap: CGFloat = 8
        for (index, theme) in rows.enumerated() {
            let y = 190 + CGFloat(index) * (rowHeight + gap)
            let indent = CGFloat(min(theme.depth, 10)) * 38
            let x = 78 + indent
            if theme.depth > 0 {
                NSColor.tertiaryLabelColor.setStroke()
                let guide = NSBezierPath()
                guide.move(to: CGPoint(x: x - 22, y: y - gap))
                guide.line(to: CGPoint(x: x - 22, y: y + rowHeight / 2))
                guide.line(to: CGPoint(x: x - 7, y: y + rowHeight / 2))
                guide.lineWidth = 1.4
                guide.stroke()
            }
            let rect = CGRect(x: x, y: y, width: bounds.width - x - 80, height: rowHeight)
            ParticipantMapPDFDrawing.card(rect, fill: color.withAlphaComponent(theme.depth == 0 ? 0.10 : 0.045), stroke: color.withAlphaComponent(0.72), radius: 8, lineWidth: theme.depth == 0 ? 1.5 : 1)
            ParticipantMapPDFDrawing.circle(center: CGPoint(x: rect.minX + 16, y: rect.midY), radius: 3.5, color: color)
            ParticipantMapPDFDrawing.text(
                theme.name,
                in: CGRect(x: rect.minX + 29, y: rect.minY + 8, width: rect.width - 145, height: 20),
                font: .systemFont(ofSize: 12, weight: theme.depth == 0 ? .semibold : .medium),
                color: .labelColor
            )
            ParticipantMapPDFDrawing.text(
                String(format: local("%d kodlama", "%d codings"), theme.count),
                in: CGRect(x: rect.maxX - 120, y: rect.minY + 8, width: 98, height: 20),
                font: .monospacedDigitSystemFont(ofSize: 10, weight: .regular),
                color: .secondaryLabelColor,
                alignment: .right
            )
        }
    }

    private func drawEvidence(root: ParticipantMapPDFTheme, cards: [ParticipantMapPDFEvidence]) {
        ParticipantMapPDFDrawing.text(
            "\(root.name) - \(local("Bağlı İfadeler", "Linked Excerpts"))",
            in: CGRect(x: 48, y: 120, width: 850, height: 30),
            font: .systemFont(ofSize: 18, weight: .semibold),
            color: .labelColor
        )
        ParticipantMapPDFDrawing.text(
            local("Her ifade, atandığı tam tema yoluyla birlikte gösterilir.", "Each excerpt is shown with its complete assigned theme path."),
            in: CGRect(x: 48, y: 151, width: 780, height: 20),
            font: .systemFont(ofSize: 11),
            color: .secondaryLabelColor
        )

        var y: CGFloat = 188
        for card in cards {
            let height = ParticipantMapPDFPaginator.evidenceCardHeight(card, width: 1_074)
            let rect = CGRect(x: 58, y: y, width: 1_074, height: height)
            let color = ParticipantMapPDFDrawing.color(card.colorIndex)
            ParticipantMapPDFDrawing.card(rect, fill: NSColor(calibratedWhite: 0.985, alpha: 1), stroke: NSColor.separatorColor, radius: 10, lineWidth: 1)
            color.setFill()
            CGRect(x: rect.minX, y: rect.minY, width: 5, height: rect.height).fill()

            let pathTitle = card.path.joined(separator: "  ›  ") + (card.continuation ? "  \(local("(devam)", "(continued)"))" : "")
            ParticipantMapPDFDrawing.text(
                pathTitle,
                in: CGRect(x: rect.minX + 22, y: rect.minY + 14, width: rect.width - 210, height: 20),
                font: .systemFont(ofSize: 11, weight: .semibold),
                color: color
            )
            ParticipantMapPDFDrawing.text(
                card.time,
                in: CGRect(x: rect.maxX - 175, y: rect.minY + 14, width: 145, height: 20),
                font: .monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                color: .secondaryLabelColor,
                alignment: .right
            )
            ParticipantMapPDFDrawing.text(
                card.quote,
                in: CGRect(x: rect.minX + 22, y: rect.minY + 46, width: rect.width - 44, height: rect.height - 58),
                font: .systemFont(ofSize: 13),
                color: .labelColor,
                lineSpacing: 3
            )
            y += height + 14
        }
    }

    private func local(_ turkish: String, _ english: String) -> String {
        language == .english ? english : turkish
    }
}

private enum ParticipantMapPDFDrawing {
    static func color(_ index: Int) -> NSColor {
        let colors: [NSColor] = [
            NSColor(calibratedRed: 0.92, green: 0.40, blue: 0.10, alpha: 1),
            NSColor(calibratedRed: 0.78, green: 0.55, blue: 0.05, alpha: 1),
            NSColor(calibratedRed: 0.08, green: 0.43, blue: 0.86, alpha: 1),
            NSColor(calibratedRed: 0.60, green: 0.25, blue: 0.78, alpha: 1),
            NSColor(calibratedRed: 0.00, green: 0.57, blue: 0.53, alpha: 1),
            NSColor(calibratedRed: 0.83, green: 0.14, blue: 0.30, alpha: 1),
            NSColor(calibratedRed: 0.05, green: 0.51, blue: 0.63, alpha: 1),
            NSColor(calibratedRed: 0.30, green: 0.29, blue: 0.72, alpha: 1)
        ]
        return colors[abs(index) % colors.count]
    }

    static func card(_ rect: CGRect, fill: NSColor, stroke: NSColor, radius: CGFloat, lineWidth: CGFloat) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }

    static func circle(center: CGPoint, radius: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    static func connector(from: CGPoint, to: CGPoint, color: NSColor) {
        let middleX = from.x + (to.x - from.x) * 0.52
        let path = NSBezierPath()
        path.move(to: from)
        path.curve(
            to: to,
            controlPoint1: CGPoint(x: middleX, y: from.y),
            controlPoint2: CGPoint(x: middleX, y: to.y)
        )
        color.withAlphaComponent(0.74).setStroke()
        path.lineWidth = 2.2
        path.lineCapStyle = .round
        path.stroke()
    }

    static func text(
        _ value: String,
        in rect: CGRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left,
        lineSpacing: CGFloat = 0
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = lineSpacing
        (value as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
        )
    }

    static func textHeight(_ value: String, width: CGFloat, font: NSFont, lineSpacing: CGFloat) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = lineSpacing
        return ceil((value as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font, .paragraphStyle: paragraph]
        ).height)
    }
}

private final class ParticipantMapSVGPageView: NSView {
    var image: NSImage?
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        image?.draw(
            in: bounds,
            from: NSRect(origin: .zero, size: image?.size ?? .zero),
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }
}

private extension Array {
    func chunked(maxCount: Int) -> [[Element]] {
        guard maxCount > 0, !isEmpty else { return [] }
        return stride(from: 0, to: count, by: maxCount).map { start in
            Array(self[start..<Swift.min(start + maxCount, count)])
        }
    }

    func balancedChunked(maxCount: Int) -> [[Element]] {
        guard maxCount > 0, !isEmpty else { return [] }
        let chunkCount = Int(ceil(Double(count) / Double(maxCount)))
        let baseSize = count / chunkCount
        let largerChunkCount = count % chunkCount
        var result: [[Element]] = []
        var start = 0
        for index in 0..<chunkCount {
            let size = baseSize + (index < largerChunkCount ? 1 : 0)
            result.append(Array(self[start..<(start + size)]))
            start += size
        }
        return result
    }
}

extension ExportService {
    static func exportParticipantThemeMapPDF(
        interview: Interview,
        themes: [ThemeNode]
    ) throws -> URL? {
        let panel = NSSavePanel()
        panel.title = AppLocalization.string("Katılımcı Haritasını Dışa Aktar")
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = participant.isEmpty ? interview.name : participant
        panel.nameFieldStringValue = "\(safeParticipantMapExportName(name))-\(AppLocalization.string("Tema-Haritasi")).pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        let pdf = try ParticipantThemeMapPDFRenderer.pdfData(interview: interview, themes: themes)
        try pdf.write(to: destination, options: .atomic)
        return destination
    }

    private static func safeParticipantMapExportName(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return value.components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
