import XCTest
@testable import ThematicAnalysis

final class TranscriptImporterTests: XCTestCase {
    func testTranscriptDropSupportAcceptsSupportedFilesOnly() {
        XCTAssertTrue(TranscriptImporter.supportsFile(at: URL(fileURLWithPath: "/tmp/interview.XLSX")))
        XCTAssertTrue(TranscriptImporter.supportsFile(at: URL(fileURLWithPath: "/tmp/interview.csv")))
        XCTAssertTrue(TranscriptImporter.supportsFile(at: URL(fileURLWithPath: "/tmp/interview.tsv")))
        XCTAssertFalse(TranscriptImporter.supportsFile(at: URL(fileURLWithPath: "/tmp/interview.pdf")))
        XCTAssertFalse(TranscriptImporter.supportsFile(at: URL(string: "https://example.com/interview.csv")!))
    }

    func testMapsTurkishTranscriptHeaders() {
        let rows = [
            ["sira", "parca", "konusmaci", "baslangic", "bitis", "metin"],
            ["1", "2", "A", "00:01", "00:04", " İlk ifade "],
            ["2", "2", "B", "00:05", "00:08", "İkinci ifade"]
        ]
        let segments = TranscriptImporter.makeSegments(rows)
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(segments[0].order, 1)
        XCTAssertEqual(segments[0].part, 2)
        XCTAssertEqual(segments[0].speaker, "A")
        XCTAssertEqual(segments[0].text, "İlk ifade")
    }

    func testSkipsEmptyTextRows() {
        let rows = [["sira", "metin"], ["1", ""], ["2", "Bir ifade"]]
        XCTAssertEqual(TranscriptImporter.makeSegments(rows).map(\.order), [2])
    }

    func testOptionalXLSXFixture() throws {
        guard let path = ProcessInfo.processInfo.environment["TEMATIK_ANALIZ_FIXTURE"] else {
            throw XCTSkip("Yerel XLSX fixture yolu verilmedi")
        }
        let segments = try TranscriptImporter.importFile(at: URL(fileURLWithPath: path))
        XCTAssertEqual(segments.count, 480)
        XCTAssertEqual(segments.first?.speaker, "A")
        XCTAssertFalse(segments.last?.text.isEmpty ?? true)
    }

    func testParsesNestedThemeMarkdown() {
        let markdown = """
        # Temalar
        ## **Deneyimler**
        ### Etkileşim
        - Duygusal edinimler
        \t- Güvensizlik
        \t\t- Kaynak belirsizliği
        ## **Tutum ve inançlar**
        """
        let nodes = ThemeMarkdownImporter.parse(markdown)
        XCTAssertEqual(nodes.count, 6)
        XCTAssertNil(nodes[0].parentID)
        XCTAssertEqual(nodes[1].parentID, nodes[0].id)
        XCTAssertEqual(nodes[4].parentID, nodes[3].id)
        XCTAssertNil(nodes[5].parentID)
    }

    func testOptionalThemeFixture() throws {
        guard let path = ProcessInfo.processInfo.environment["TEMATIK_ANALIZ_THEME_FIXTURE"] else {
            throw XCTSkip("Yerel Markdown fixture yolu verilmedi")
        }
        let markdown = try String(contentsOfFile: path, encoding: .utf8)
        let nodes = ThemeMarkdownImporter.parse(markdown)
        XCTAssertGreaterThan(nodes.count, 180)
        XCTAssertEqual(nodes.filter { $0.parentID == nil }.count, 4)
    }

    func testLegacyInterviewWithoutDemographicsStillDecodes() throws {
        let interview = Interview(
            name: "Ayşe Transkripti",
            participant: "Ayşe",
            participantDetails: ParticipantDetails(gender: "Kadın"),
            segments: []
        )
        let encoded = try JSONEncoder.tematik.encode(interview)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "participantDetails")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder.tematik.decode(Interview.self, from: legacyData)
        XCTAssertEqual(decoded.participant, "Ayşe")
        XCTAssertNil(decoded.participantDetails)
    }

    func testLegacyParticipantDetailsGainNewOptionalFields() throws {
        let legacy = Data(#"{"gender":"Kadın","age":"35","education":"Lisans","occupation":"Araştırmacı","location":"Ankara","notes":""}"#.utf8)
        let details = try JSONDecoder().decode(ParticipantDetails.self, from: legacy)

        XCTAssertEqual(details.occupation, "Araştırmacı")
        XCTAssertEqual(details.location, "Ankara")
        XCTAssertEqual(details.employmentStatus, "")
        XCTAssertEqual(details.sector, "")
        XCTAssertEqual(details.experienceYears, "")
        XCTAssertEqual(details.maritalStatus, "")
    }

    @MainActor
    func testCreatesParticipantFromOptionalXLSXFixture() async throws {
        guard let path = ProcessInfo.processInfo.environment["TEMATIK_ANALIZ_FIXTURE"] else {
            throw XCTSkip("Yerel XLSX fixture yolu verilmedi")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ThematicAnalysis-Test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let before = store.project.interviews.count
        let details = ParticipantDetails(gender: "Kadın", age: "35", occupation: "Araştırmacı")
        let result = await store.createParticipant(name: "Fatma", details: details, transcriptURL: URL(fileURLWithPath: path))
        XCTAssertTrue(result)
        XCTAssertEqual(store.project.interviews.count, before + 1)
        XCTAssertEqual(store.selectedInterview?.name, "Fatma Transkripti")
        XCTAssertEqual(store.selectedInterview?.segments.count, 480)
        XCTAssertEqual(store.selectedInterview?.participantDetails?.occupation, "Araştırmacı")
    }

    @MainActor
    func testCreatingParticipantFromDroppedTranscriptPreservesExistingRecords() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ThematicAnalysis-Drop-Test-\(UUID().uuidString)")
        let transcript = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).csv")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: transcript)
        }
        try "sira,konusmaci,baslangic,bitis,metin\n1,A,00:00,00:03,Yeni görüşme".write(
            to: transcript,
            atomically: true,
            encoding: .utf8
        )
        let store = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        let existingIDs = Set(store.project.interviews.map(\.id))
        let existingCount = store.project.interviews.count

        let result = await store.createParticipant(
            name: "Yeni Katılımcı",
            details: ParticipantDetails(),
            transcriptURL: transcript
        )

        XCTAssertTrue(result)
        XCTAssertEqual(store.project.interviews.count, existingCount + 1)
        XCTAssertTrue(existingIDs.isSubset(of: Set(store.project.interviews.map(\.id))))
        XCTAssertEqual(store.selectedInterview?.participant, "Yeni Katılımcı")
        XCTAssertEqual(store.selectedInterview?.segments.map(\.text), ["Yeni görüşme"])
    }
}
