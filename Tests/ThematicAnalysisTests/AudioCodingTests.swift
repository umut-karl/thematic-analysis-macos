import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import ThematicAnalysis

@MainActor
final class AudioCodingTests: XCTestCase {
    func testTranscriptTimecodeParsesSupportedFormats() {
        XCTAssertEqual(TranscriptTimecode.seconds(from: "20"), 20)
        XCTAssertEqual(TranscriptTimecode.seconds(from: "01:33"), 93)
        XCTAssertEqual(TranscriptTimecode.seconds(from: "01:02:03.5"), 3_723.5)
        XCTAssertNil(TranscriptTimecode.seconds(from: "01:72"))
        XCTAssertNil(TranscriptTimecode.seconds(from: "not-a-time"))
    }

    func testTranscriptTimecodeFormatsLongRecordings() {
        XCTAssertEqual(TranscriptTimecode.display(65.9), "01:05")
        XCTAssertEqual(TranscriptTimecode.display(3_723), "01:02:03")
    }

    func testAudioStatusMessagesLocalizeToEnglish() {
        XCTAssertEqual(
            AppLocalization.string("Ses kaydı projeye eklendi: interview.m4a", language: .english),
            "Audio attached to project: interview.m4a"
        )
        XCTAssertEqual(
            AppLocalization.string("Ses kaydı eklenemedi: permission denied", language: .english),
            "Could not attach audio: permission denied"
        )
        XCTAssertEqual(
            AppLocalization.string("Ses dosyasını bırak", language: .english),
            "Drop audio file"
        )
    }

    func testDroppedAudioFileSupportAcceptsAudioAndRejectsOtherFiles() {
        XCTAssertTrue(AudioFileSupport.isSupported(URL(fileURLWithPath: "/tmp/interview.M4A")))
        XCTAssertTrue(AudioFileSupport.isSupported(URL(fileURLWithPath: "/tmp/interview.wav")))
        XCTAssertTrue(AudioFileSupport.isSupported(URL(fileURLWithPath: "/tmp/interview.webm")))
        XCTAssertFalse(AudioFileSupport.isSupported(URL(fileURLWithPath: "/tmp/notes.pdf")))
        XCTAssertFalse(AudioFileSupport.isSupported(URL(string: "https://example.com/interview.mp3")!))
        XCTAssertTrue(AudioFileSupport.supportedContentTypes.contains(UTType(filenameExtension: "m4a")!))
        XCTAssertTrue(AudioFileSupport.supportedContentTypes.contains(UTType(filenameExtension: "mp3")!))
    }

    func testAttachingAudioCopiesItIntoProjectAndPersistsRelativePath() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: source)
        }
        try Data([0, 1, 2, 3]).write(to: source)
        let interview = Interview(name: "Test Interview", participant: "P1", segments: [])
        let project = AnalysisProject(name: "Audio Test", interviews: [interview], themes: [])
        let store = AnalysisStore(storageRoot: root, initialProject: project)

        let destination = try store.attachAudio(from: source, to: interview.id)

        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(store.audioURL(for: interview.id), destination)
        XCTAssertFalse(store.project.interviews[0].audioRelativePath?.hasPrefix(root.path) == true)

        let reopened = AnalysisStore(storageRoot: root, initialProject: TestProjectFactory.makeProject())
        XCTAssertEqual(reopened.audioURL(for: interview.id), destination)
    }

    func testReplacingAudioPreservesTranscriptCodingAndOtherInterviews() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let oldSource = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-old.m4a")
        let newSource = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-new.wav")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: oldSource)
            try? FileManager.default.removeItem(at: newSource)
        }
        try Data("old-audio".utf8).write(to: oldSource)
        try Data("new-audio".utf8).write(to: newSource)
        let firstSegment = TranscriptSegment(
            order: 1,
            speaker: "A",
            start: "00:00",
            end: "00:02",
            text: "Keep this"
        )
        let first = Interview(
            name: "First",
            participant: "P1",
            segments: [firstSegment],
            codingUnits: [CodingUnit(segmentIDs: [firstSegment.id], themeIDs: [], memo: "Keep memo")]
        )
        let second = Interview(name: "Second", participant: "P2", segments: [])
        let store = AnalysisStore(
            storageRoot: root,
            initialProject: AnalysisProject(name: "Audio Test", interviews: [first, second], themes: [])
        )
        let interviewIDs = store.project.interviews.map(\.id)
        let segmentIDs = store.project.interviews[0].segments.map(\.id)
        let codingIDs = store.project.interviews[0].codingUnits.map(\.id)
        let oldDestination = try store.attachAudio(from: oldSource, to: first.id)

        let newDestination = try store.attachAudio(from: newSource, to: first.id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldDestination.path))
        XCTAssertEqual(try Data(contentsOf: newDestination), Data("new-audio".utf8))
        XCTAssertEqual(store.project.interviews.map(\.id), interviewIDs)
        XCTAssertEqual(store.project.interviews[0].segments.map(\.id), segmentIDs)
        XCTAssertEqual(store.project.interviews[0].codingUnits.map(\.id), codingIDs)
    }

    func testFailedAudioReplacementKeepsExistingAudioAndRecords() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let oldSource = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-old.m4a")
        let missingSource = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-missing.m4a")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: oldSource)
        }
        let oldData = Data("old-audio".utf8)
        try oldData.write(to: oldSource)
        let protectedSegment = TranscriptSegment(
            order: 1,
            speaker: "A",
            start: "00:00",
            end: "00:02",
            text: "Keep this"
        )
        let interview = Interview(
            name: "Protected",
            participant: "P1",
            segments: [protectedSegment]
        )
        let store = AnalysisStore(
            storageRoot: root,
            initialProject: AnalysisProject(name: "Audio Test", interviews: [interview], themes: [])
        )
        let destination = try store.attachAudio(from: oldSource, to: interview.id)
        let relativePath = store.project.interviews[0].audioRelativePath
        let segmentIDs = store.project.interviews[0].segments.map(\.id)

        XCTAssertThrowsError(try store.attachAudio(from: missingSource, to: interview.id))

        XCTAssertEqual(store.project.interviews[0].audioRelativePath, relativePath)
        XCTAssertEqual(store.project.interviews[0].segments.map(\.id), segmentIDs)
        XCTAssertEqual(store.audioURL(for: interview.id), destination)
        XCTAssertEqual(try Data(contentsOf: destination), oldData)
    }
}
