import XCTest
import PDFKit
@testable import ThematicAnalysis

final class ParticipantThemeMapAnalyticsTests: XCTestCase {
    func testConcentrationsAggregateSubthemesIntoTheirRootWithoutDoubleCountingAUnit() throws {
        let root = ThemeNode(name: "Experiences", parentID: nil, colorIndex: 2)
        let child = ThemeNode(name: "Positive", parentID: root.id, colorIndex: 3)
        let other = ThemeNode(name: "Trust", parentID: nil, colorIndex: 4)
        let firstSegment = TranscriptSegment(order: 1, speaker: "A", start: "00:00", end: "00:03", text: "First")
        let secondSegment = TranscriptSegment(order: 2, speaker: "A", start: "00:04", end: "00:08", text: "Second")
        let thirdSegment = TranscriptSegment(order: 3, speaker: "A", start: "00:09", end: "00:12", text: "Third")
        let interview = Interview(
            name: "Interview",
            participant: "Participant",
            segments: [firstSegment, secondSegment, thirdSegment],
            codingUnits: [
                CodingUnit(segmentIDs: [firstSegment.id], themeIDs: [root.id, child.id], memo: ""),
                CodingUnit(segmentIDs: [secondSegment.id], themeIDs: [child.id], memo: ""),
                CodingUnit(segmentIDs: [thirdSegment.id], themeIDs: [other.id], memo: "")
            ]
        )

        let result = ParticipantThemeMapAnalytics.concentrations(
            for: interview,
            themes: [root, child, other]
        )

        XCTAssertEqual(result.map(\.themeID), [root.id, other.id])
        XCTAssertEqual(result.map(\.codingUnitCount), [2, 1])
        XCTAssertEqual(try XCTUnwrap(result.first).fraction, 2.0 / 3.0, accuracy: 0.0001)
    }

    func testConcentrationsDoNotMutateInterviewCoding() {
        let theme = ThemeNode(name: "Theme", parentID: nil, colorIndex: 0)
        let segment = TranscriptSegment(order: 1, speaker: "A", start: "", end: "", text: "Text")
        let interview = Interview(
            name: "Interview",
            participant: "Participant",
            segments: [segment],
            codingUnits: [CodingUnit(segmentIDs: [segment.id], themeIDs: [theme.id], memo: "Original memo")]
        )

        _ = ParticipantThemeMapAnalytics.concentrations(for: interview, themes: [theme])

        XCTAssertEqual(interview.codingUnits.count, 1)
        XCTAssertEqual(interview.codingUnits[0].themeIDs, [theme.id])
        XCTAssertEqual(interview.codingUnits[0].memo, "Original memo")
    }

    func testChildConcentrationsUseSelectedBranchAsDenominatorAndIncludeUnusedChildren() throws {
        let root = ThemeNode(name: "Experiences", parentID: nil, colorIndex: 0)
        let strategy = ThemeNode(name: "Strategies", parentID: root.id, colorIndex: 1)
        let collaboration = ThemeNode(name: "Collaboration", parentID: root.id, colorIndex: 2)
        let unused = ThemeNode(name: "Unused", parentID: root.id, colorIndex: 3)
        let leaf = ThemeNode(name: "Prompting", parentID: strategy.id, colorIndex: 4)
        let unrelated = ThemeNode(name: "Trust", parentID: nil, colorIndex: 5)
        let segments = (1...4).map {
            TranscriptSegment(order: $0, speaker: "A", start: "", end: "", text: "Row \($0)")
        }
        let interview = Interview(
            name: "Interview",
            participant: "Participant",
            segments: segments,
            codingUnits: [
                CodingUnit(segmentIDs: [segments[0].id], themeIDs: [leaf.id], memo: ""),
                CodingUnit(segmentIDs: [segments[1].id], themeIDs: [strategy.id], memo: ""),
                CodingUnit(segmentIDs: [segments[2].id], themeIDs: [collaboration.id], memo: ""),
                CodingUnit(segmentIDs: [segments[3].id], themeIDs: [unrelated.id], memo: "")
            ]
        )

        let result = ParticipantThemeMapAnalytics.childConcentrations(
            for: interview,
            parentThemeID: root.id,
            themes: [root, strategy, collaboration, unused, leaf, unrelated]
        )

        XCTAssertEqual(result.map(\.themeID), [strategy.id, collaboration.id, unused.id])
        XCTAssertEqual(result.map(\.codingUnitCount), [2, 1, 0])
        XCTAssertEqual(try XCTUnwrap(result.first).totalCodingUnitCount, 3)
        XCTAssertEqual(try XCTUnwrap(result.first).fraction, 2.0 / 3.0, accuracy: 0.0001)

        let usedChildren = ParticipantThemeMapAnalytics.usedChildConcentrations(
            for: interview,
            parentThemeID: root.id,
            themes: [root, strategy, collaboration, unused, leaf, unrelated]
        )
        XCTAssertEqual(usedChildren.map(\.themeID), [strategy.id, collaboration.id])
        XCTAssertEqual(
            ParticipantThemeMapAnalytics.codingUnitCount(
                for: interview,
                themeID: strategy.id,
                themes: [root, strategy, collaboration, unused, leaf, unrelated]
            ),
            2
        )
    }

    func testVisibleTreeStartsWithUsedRootsAndExpandsOnlyPopulatedBranches() {
        let knowledge = ThemeNode(name: "Knowledge", parentID: nil, colorIndex: 0)
        let experience = ThemeNode(name: "Experience", parentID: nil, colorIndex: 1)
        let ontology = ThemeNode(name: "AI ontology", parentID: knowledge.id, colorIndex: 2)
        let literacy = ThemeNode(name: "AI literacy", parentID: knowledge.id, colorIndex: 3)
        let emptyChild = ThemeNode(name: "Unused", parentID: knowledge.id, colorIndex: 4)
        let unusedRoot = ThemeNode(name: "Unused root", parentID: nil, colorIndex: 5)
        let segments = (1...3).map {
            TranscriptSegment(order: $0, speaker: "A", start: "", end: "", text: "Row \($0)")
        }
        let interview = Interview(
            name: "Interview",
            participant: "Ayşe",
            segments: segments,
            codingUnits: [
                CodingUnit(segmentIDs: [segments[0].id], themeIDs: [ontology.id], memo: ""),
                CodingUnit(segmentIDs: [segments[1].id], themeIDs: [literacy.id], memo: ""),
                CodingUnit(segmentIDs: [segments[2].id], themeIDs: [experience.id], memo: "")
            ]
        )
        let themes = [knowledge, experience, ontology, literacy, emptyChild, unusedRoot]

        let collapsed = ParticipantThemeMapAnalytics.visibleTreeNodes(
            for: interview,
            themes: themes,
            expandedThemeIDs: []
        )
        XCTAssertEqual(Set(collapsed.map(\.themeID)), Set([knowledge.id, experience.id]))
        XCTAssertEqual(collapsed.first(where: { $0.id == knowledge.id })?.usedChildCount, 2)

        let expanded = ParticipantThemeMapAnalytics.visibleTreeNodes(
            for: interview,
            themes: themes,
            expandedThemeIDs: [knowledge.id]
        )
        XCTAssertEqual(
            Set(expanded.map(\.themeID)),
            Set([knowledge.id, experience.id, ontology.id, literacy.id])
        )
        XCTAssertFalse(expanded.contains(where: { $0.id == emptyChild.id }))
        XCTAssertFalse(expanded.contains(where: { $0.id == unusedRoot.id }))
    }

    func testSVGExportPlacesTheLinkedExcerptAfterItsAssignedTerminalTheme() {
        let root = ThemeNode(name: "Expectation", parentID: nil, colorIndex: 2)
        let context = ThemeNode(name: "Task context", parentID: root.id, colorIndex: 2)
        let importance = ThemeNode(name: "Task importance", parentID: context.id, colorIndex: 2)
        let unused = ThemeNode(name: "Unused ontology", parentID: root.id, colorIndex: 2)
        let segment = TranscriptSegment(
            order: 1,
            speaker: "A",
            start: "03:12",
            end: "03:18",
            text: "I read more because the task matters & I need context."
        )
        let interview = Interview(
            name: "Interview",
            participant: "Ayşe",
            segments: [segment],
            codingUnits: [CodingUnit(segmentIDs: [segment.id], themeIDs: [importance.id], memo: "")]
        )

        let svg = ParticipantThemeMapSVGExporter.document(
            interview: interview,
            themes: [root, context, importance, unused],
            language: .english
        )

        XCTAssertTrue(svg.contains("Task importance"))
        XCTAssertTrue(svg.contains("Linked excerpt · 03:12–03:18"))
        XCTAssertTrue(svg.contains("I read more because the task matters &amp; I need"))
        XCTAssertFalse(svg.contains("Unused ontology"))
        XCTAssertLessThan(
            try XCTUnwrap(svg.range(of: "Task importance")?.lowerBound),
            try XCTUnwrap(svg.range(of: "Linked excerpt")?.lowerBound)
        )
    }

    @MainActor
    func testParticipantMapPDFRendererCreatesAValidPDFDocument() throws {
        let svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="600" height="400" viewBox="0 0 600 400">
          <rect width="600" height="400" fill="#FFFFFF"/>
          <text x="40" y="80" font-family="-apple-system" font-size="24">Ayşe - Görevin önemi</text>
          <text x="40" y="130" font-family="-apple-system" font-size="16">Daha okuyayım çünkü görev önemli.</text>
        </svg>
        """

        let data = try ParticipantThemeMapPDFRenderer.pdfData(svg: svg)

        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        XCTAssertGreaterThan(data.count, 500)
    }

    @MainActor
    func testParticipantMapPDFUsesReadableA3PagesForHierarchyAndEvidence() throws {
        let root = ThemeNode(name: "Experiences", parentID: nil, colorIndex: 0)
        let child = ThemeNode(name: "Collaboration", parentID: root.id, colorIndex: 0)
        let leaf = ThemeNode(name: "Human oversight", parentID: child.id, colorIndex: 0)
        let segment = TranscriptSegment(
            order: 1,
            speaker: "A",
            start: "03:12",
            end: "03:30",
            text: String(repeating: "Readable linked evidence remains inside its card. ", count: 18)
        )
        let interview = Interview(
            name: "Interview",
            participant: "Ayşe",
            segments: [segment],
            codingUnits: [CodingUnit(segmentIDs: [segment.id], themeIDs: [leaf.id], memo: "")]
        )

        let data = try ParticipantThemeMapPDFRenderer.pdfData(
            interview: interview,
            themes: [root, child, leaf],
            language: .english
        )
        let document = try XCTUnwrap(PDFDocument(data: data))

        XCTAssertGreaterThanOrEqual(document.pageCount, 3)
        for index in 0..<document.pageCount {
            let bounds = try XCTUnwrap(document.page(at: index)).bounds(for: .mediaBox)
            XCTAssertEqual(bounds.width, 1_190, accuracy: 1)
            XCTAssertEqual(bounds.height, 842, accuracy: 1)
        }
    }
}
