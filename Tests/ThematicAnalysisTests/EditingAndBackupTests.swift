import Foundation
import XCTest
@testable import ThematicAnalysis

final class EditingAndBackupTests: XCTestCase {
    @MainActor
    func testSelectingParticipantClearsPreviousTranscriptSelection() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let first = try XCTUnwrap(store.project.interviews.first)
        let second = Interview(
            name: "İkinci Görüşme",
            participant: "İkinci Katılımcı",
            segments: [TranscriptSegment(order: 1, speaker: "A", start: "00:00", end: "00:01", text: "İkinci kayıt")]
        )
        store.project.interviews.append(second)
        store.selectedSegmentIDs = [try XCTUnwrap(first.segments.first?.id)]
        store.selectedThemeIDs = [try XCTUnwrap(store.project.themes.first?.id)]

        store.selectInterview(second.id)

        XCTAssertEqual(store.selectedInterviewID, second.id)
        XCTAssertTrue(store.selectedSegmentIDs.isEmpty)
        XCTAssertTrue(store.selectedThemeIDs.isEmpty)
    }

    @MainActor
    func testParticipantInformationCanBeUpdatedWithoutChangingTranscriptOrCoding() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let interview = try XCTUnwrap(store.project.interviews.first)
        let segmentIDs = interview.segments.map(\.id)
        let codingUnitIDs = interview.codingUnits.map(\.id)
        var details = ParticipantDetails()
        details.gender = "Kadın"
        details.age = "38"
        details.education = "Doktora"
        details.occupation = "Araştırmacı"
        details.location = "Ankara"
        details.notes = "Takip görüşmesi planlandı."

        XCTAssertTrue(store.updateParticipant(
            interviewID: interview.id,
            participantName: "K-07",
            interviewName: "İkinci Görüşme",
            details: details
        ))

        let updated = try XCTUnwrap(store.project.interviews.first(where: { $0.id == interview.id }))
        XCTAssertEqual(updated.participant, "K-07")
        XCTAssertEqual(updated.name, "İkinci Görüşme")
        XCTAssertEqual(updated.participantDetails, details)
        XCTAssertEqual(updated.segments.map(\.id), segmentIDs)
        XCTAssertEqual(updated.codingUnits.map(\.id), codingUnitIDs)
    }

    @MainActor
    func testDuplicatingParticipantCreatesIndependentTranscriptCodingAndAudio() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let source = try XCTUnwrap(store.project.interviews.first)
        let audioSource = root.appendingPathComponent("source-audio.m4a")
        let audioData = Data("audio-fixture".utf8)
        try audioData.write(to: audioSource)
        try store.attachAudio(from: audioSource, to: source.id)

        let duplicateID = try XCTUnwrap(store.duplicateParticipant(interviewID: source.id))
        let duplicate = try XCTUnwrap(store.project.interviews.first(where: { $0.id == duplicateID }))
        let original = try XCTUnwrap(store.project.interviews.first(where: { $0.id == source.id }))

        XCTAssertNotEqual(duplicate.id, original.id)
        XCTAssertEqual(duplicate.participant, "\(original.participant) Copy")
        XCTAssertEqual(duplicate.segments.map(\.text), original.segments.map(\.text))
        XCTAssertTrue(Set(duplicate.segments.map(\.id)).isDisjoint(with: original.segments.map(\.id)))
        XCTAssertTrue(Set(duplicate.codingUnits.map(\.id)).isDisjoint(with: original.codingUnits.map(\.id)))
        XCTAssertEqual(duplicate.codingUnits.map(\.themeIDs), original.codingUnits.map(\.themeIDs))
        XCTAssertTrue(duplicate.codingUnits.allSatisfy {
            Set($0.segmentIDs).isSubset(of: Set(duplicate.segments.map(\.id)))
        })
        let originalAudio = try XCTUnwrap(store.audioURL(for: original.id))
        let duplicateAudio = try XCTUnwrap(store.audioURL(for: duplicate.id))
        XCTAssertNotEqual(originalAudio, duplicateAudio)
        XCTAssertEqual(try Data(contentsOf: duplicateAudio), audioData)
    }

    @MainActor
    func testDeletingParticipantRemovesOnlyThatParticipantAndItsAudio() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let source = try XCTUnwrap(store.project.interviews.first)
        let duplicateID = try XCTUnwrap(store.duplicateParticipant(interviewID: source.id))
        let duplicateAudioFolder = root
            .appendingPathComponent("Audio", isDirectory: true)
            .appendingPathComponent(duplicateID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: duplicateAudioFolder, withIntermediateDirectories: true)
        try Data("copy".utf8).write(to: duplicateAudioFolder.appendingPathComponent("copy.m4a"))

        XCTAssertTrue(store.deleteParticipant(interviewID: duplicateID))
        XCTAssertFalse(store.project.interviews.contains(where: { $0.id == duplicateID }))
        XCTAssertTrue(store.project.interviews.contains(where: { $0.id == source.id }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: duplicateAudioFolder.path))
        XCTAssertEqual(store.selectedInterviewID, source.id)

        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertFalse(restored.project.interviews.contains(where: { $0.id == duplicateID }))
        XCTAssertTrue(restored.project.interviews.contains(where: { $0.id == source.id }))
    }

    @MainActor
    func testThemeNarrativePersistsWithProject() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ThematicAnalysis-Theme-Note-Test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let themeID = try XCTUnwrap(store.project.themes.first?.id)

        store.updateThemeNote(themeID, note: "Bu tema katılımcının yapay zekâyı nasıl tanımladığını kapsar.")
        store.persist()

        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(restored.themeNote(themeID), "Bu tema katılımcının yapay zekâyı nasıl tanımladığını kapsar.")
    }

    @MainActor
    func testDeletingThemeRemovesDescendantsAndTheirCodingAssignments() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let segmentIDs = try XCTUnwrap(store.selectedInterview?.segments.prefix(2).map(\.id))
        let retainedThemeID = try XCTUnwrap(store.project.themes.first?.id)
        let createdIDs = store.addThemeChain(
            names: ["Silinecek Ana Tema", "Silinecek Alt Tema", "Silinecek Son Tema"],
            assigningToCurrentSelection: false
        )
        XCTAssertEqual(createdIDs.count, 3)
        store.selectedSegmentIDs = [segmentIDs[0]]
        _ = store.saveCodingSelection(themeIDs: [createdIDs[1], retainedThemeID], memo: "", keepSelection: true)
        store.selectedSegmentIDs = [segmentIDs[1]]
        _ = store.saveCodingSelection(themeIDs: [createdIDs[2]], memo: "", keepSelection: true)

        let impact = store.themeDeletionImpact(for: createdIDs[0])
        XCTAssertEqual(impact.themeCount, 3)
        XCTAssertEqual(impact.assignmentCount, 2)
        _ = store.deleteTheme(createdIDs[0])

        XCTAssertTrue(store.project.themes.allSatisfy { !createdIDs.contains($0.id) })
        let units = try XCTUnwrap(store.selectedInterview?.codingUnits)
        XCTAssertTrue(units.allSatisfy { $0.themeIDs.isDisjoint(with: createdIDs) })
        XCTAssertTrue(units.contains(where: { $0.themeIDs.contains(retainedThemeID) }))
        XCTAssertFalse(units.contains(where: { Set($0.segmentIDs) == [segmentIDs[1]] }))
    }

    @MainActor
    func testDeletedDefaultThemeDoesNotReturnAfterReload() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let defaultRoot = try XCTUnwrap(store.project.themes.first(where: { $0.parentID == nil && $0.name == "Experiences" }))
        let deletedPath = store.themePathName(for: defaultRoot.id)

        _ = store.deleteTheme(defaultRoot.id)

        let restored = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertFalse(restored.project.themes.contains(where: { restored.themePathName(for: $0.id) == deletedPath }))
        XCTAssertTrue(restored.project.deletedDefaultThemePaths?.contains(deletedPath) == true)
    }

    @MainActor
    func testMergingRowsPreservesTextAndRenumbersTranscript() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let before = try XCTUnwrap(store.selectedInterview?.segments)
        store.selectedSegmentIDs = Set(before.prefix(2).map(\.id))
        store.mergeSelectedTranscriptRows()
        let after = try XCTUnwrap(store.selectedInterview?.segments)
        XCTAssertEqual(after.count, before.count - 1)
        XCTAssertTrue(after[0].text.contains(before[0].text))
        XCTAssertTrue(after[0].text.contains(before[1].text))
        XCTAssertEqual(after.map(\.order), Array(1...after.count))
    }

    @MainActor
    func testDeletingRowRemovesItFromTranscript() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let before = try XCTUnwrap(store.selectedInterview?.segments)
        store.selectedSegmentIDs = [try XCTUnwrap(before.first?.id)]
        store.deleteSelectedTranscriptRows()
        XCTAssertEqual(store.selectedInterview?.segments.count, before.count - 1)
    }

    @MainActor
    func testReadsRestorableZipProjectArchive() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root.appendingPathComponent("store"), initialProject: TestProjectFactory.makeProject())
        let bundle = root.appendingPathComponent("Yedek", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try JSONEncoder.tematik.encode(store.project).write(to: bundle.appendingPathComponent("Proje-Verisi.json"))
        let archive = root.appendingPathComponent("proje.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--keepParent", bundle.path, archive.path]
        try process.run(); process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let restored = try ExportService.readProject(at: archive)
        XCTAssertEqual(restored.name, store.project.name)
        XCTAssertEqual(restored.interviews.count, store.project.interviews.count)
    }

    @MainActor
    func testAddingAnotherThemeSavesIntoSameCodingUnitAndKeepsSelection() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let segmentID = try XCTUnwrap(store.selectedInterview?.segments.first?.id)
        let themes = store.project.themes.prefix(2).map(\.id)
        XCTAssertEqual(themes.count, 2)
        store.selectedSegmentIDs = [segmentID]

        _ = store.saveCodingSelection(themeIDs: [themes[0]], memo: "İlk not", keepSelection: true)
        _ = store.saveCodingSelection(themeIDs: [themes[1]], memo: "", keepSelection: true)

        XCTAssertEqual(store.selectedSegmentIDs, [segmentID])
        let matching = store.selectedInterview?.codingUnits.filter { Set($0.segmentIDs) == [segmentID] }
        XCTAssertEqual(matching?.count, 1)
        XCTAssertEqual(matching?.first?.themeIDs, Set(themes))
    }

    @MainActor
    func testAddingThemeChainCreatesEveryLevelAndAssignsDeepestTheme() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let segmentID = try XCTUnwrap(store.selectedInterview?.segments.first?.id)
        store.selectedSegmentIDs = [segmentID]

        let ids = store.addThemeChain(
            names: ["Ana örüntü", "Alt örüntü", "Ayrıntılı örüntü"],
            assigningToCurrentSelection: true,
            memo: "Zincir notu"
        )

        XCTAssertEqual(ids.count, 3)
        let nodes = ids.compactMap { id in store.project.themes.first(where: { $0.id == id }) }
        XCTAssertEqual(nodes.map(\.name), ["Ana örüntü", "Alt örüntü", "Ayrıntılı örüntü"])
        XCTAssertNil(nodes[0].parentID)
        XCTAssertEqual(nodes[1].parentID, nodes[0].id)
        XCTAssertEqual(nodes[2].parentID, nodes[1].id)
        XCTAssertEqual(Set(nodes.map(\.colorIndex)).count, 3)
        XCTAssertEqual(store.themePathName(for: nodes[2].id), "Ana örüntü › Alt örüntü › Ayrıntılı örüntü")

        let codingUnit = try XCTUnwrap(store.selectedInterview?.codingUnits.first(where: { Set($0.segmentIDs) == [segmentID] }))
        XCTAssertEqual(codingUnit.themeIDs, [nodes[2].id])
        XCTAssertEqual(codingUnit.memo, "Zincir notu")
        XCTAssertEqual(store.selectedSegmentIDs, [segmentID])
    }

    @MainActor
    func testAddingThemeChainBelowExistingThemePreservesExistingData() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let parent = try XCTUnwrap(store.project.themes.first(where: { $0.name == "Experiences" }))
        let segmentID = try XCTUnwrap(store.selectedInterview?.segments.first?.id)
        let existingThemeIDs = Set(store.project.themes.map(\.id))
        let existingThemeCount = store.project.themes.count
        store.selectedSegmentIDs = [segmentID]

        let createdIDs = store.addThemeChain(
            names: ["Benzersiz deneyimler", "Dönüm noktaları"],
            parentID: parent.id,
            assigningToCurrentSelection: true,
            memo: "Alt tema zinciri"
        )

        XCTAssertEqual(createdIDs.count, 2)
        XCTAssertEqual(store.project.themes.count, existingThemeCount + 2)
        XCTAssertTrue(existingThemeIDs.isSubset(of: Set(store.project.themes.map(\.id))))
        let first = try XCTUnwrap(store.project.themes.first(where: { $0.id == createdIDs[0] }))
        let second = try XCTUnwrap(store.project.themes.first(where: { $0.id == createdIDs[1] }))
        XCTAssertEqual(first.parentID, parent.id)
        XCTAssertEqual(second.parentID, first.id)
        XCTAssertEqual(
            store.themePathName(for: second.id),
            "\(store.themePathName(for: parent.id)) › Benzersiz deneyimler › Dönüm noktaları"
        )
        let codingUnit = try XCTUnwrap(store.selectedInterview?.codingUnits.first(where: { Set($0.segmentIDs) == [segmentID] }))
        XCTAssertEqual(codingUnit.themeIDs, [second.id])
        XCTAssertEqual(codingUnit.memo, "Alt tema zinciri")
    }

    @MainActor
    func testMemoUpdatesAutomaticallyForCurrentCodingUnit() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let segmentID = try XCTUnwrap(store.selectedInterview?.segments.first?.id)
        let themeID = try XCTUnwrap(store.project.themes.first?.id)
        store.selectedSegmentIDs = [segmentID]
        _ = store.saveCodingSelection(themeIDs: [themeID], memo: "", keepSelection: true)

        store.updateMemoForCurrentSelection("  Otomatik not  ")

        XCTAssertEqual(store.memoForCurrentSelection(), "Otomatik not")
    }

    @MainActor
    func testRowClickSelectsCodingUnitButCheckboxesCanReduceItOneRowAtATime() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let segmentIDs = try XCTUnwrap(store.selectedInterview?.segments.prefix(3).map(\.id))
        let themeID = try XCTUnwrap(store.project.themes.first?.id)
        XCTAssertEqual(segmentIDs.count, 3)
        store.selectedSegmentIDs = Set(segmentIDs)
        _ = store.saveCodingSelection(themeIDs: [themeID], memo: "", keepSelection: false)

        store.selectTranscriptRow(segmentID: segmentIDs[1], expandingCodingUnit: true)
        XCTAssertEqual(store.selectedSegmentIDs, Set(segmentIDs))

        store.toggleTranscriptCheckbox(segmentID: segmentIDs[0])
        XCTAssertEqual(store.selectedSegmentIDs, Set(segmentIDs.dropFirst()))

        store.toggleTranscriptCheckbox(segmentID: segmentIDs[1])
        XCTAssertEqual(store.selectedSegmentIDs, [segmentIDs[2]])
    }

    @MainActor
    func testClickingAnotherRowReplacesPreviousSelection() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let segmentIDs = try XCTUnwrap(store.selectedInterview?.segments.prefix(4).map(\.id))
        XCTAssertEqual(segmentIDs.count, 4)

        store.selectTranscriptRow(segmentID: segmentIDs[0], expandingCodingUnit: false)
        XCTAssertEqual(store.selectedSegmentIDs, [segmentIDs[0]])

        store.selectTranscriptRow(segmentID: segmentIDs[3], expandingCodingUnit: false)
        XCTAssertEqual(store.selectedSegmentIDs, [segmentIDs[3]])

        store.toggleTranscriptCheckbox(segmentID: segmentIDs[1])
        XCTAssertEqual(store.selectedSegmentIDs, [segmentIDs[1], segmentIDs[3]])

        store.toggleTranscriptCheckbox(segmentID: segmentIDs[3])
        XCTAssertEqual(store.selectedSegmentIDs, [segmentIDs[1]])
    }

    @MainActor
    func testClickingTranscriptRowRequestsAudioSeekForThatExactRow() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let row = try XCTUnwrap(store.selectedInterview?.segments.dropFirst().first)
        var soughtRowID: UUID?

        TranscriptRowSelectionAction.perform(
            row: row,
            store: store,
            expandsCodingUnit: true,
            onSeekInAudio: { soughtRowID = $0.id }
        )

        XCTAssertTrue(store.selectedSegmentIDs.contains(row.id))
        XCTAssertEqual(soughtRowID, row.id)
    }



    private func themePath(for id: UUID?, in nodes: [UUID: ThemeNode]) -> [String] {
        var result: [String] = []
        var current = id.flatMap { nodes[$0] }
        while let node = current {
            result.append(node.name)
            current = node.parentID.flatMap { nodes[$0] }
        }
        return result.reversed()
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ThematicAnalysis-Tests-\(UUID().uuidString)")
    }
}
