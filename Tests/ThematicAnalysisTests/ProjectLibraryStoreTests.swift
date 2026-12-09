import Foundation
import XCTest
@testable import ThematicAnalysis

final class ProjectLibraryStoreTests: XCTestCase {
    @MainActor
    func testMigratesLegacyDefaultProjectNameToEnglish() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = UserDefaults.standard
        let previousLanguage = defaults.object(forKey: AppLocalization.languageKey)
        defaults.set(AppLanguage.english.rawValue, forKey: AppLocalization.languageKey)
        defer {
            if let previousLanguage { defaults.set(previousLanguage, forKey: AppLocalization.languageKey) }
            else { defaults.removeObject(forKey: AppLocalization.languageKey) }
        }

        let library = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)
        XCTAssertTrue(library.createProject(named: "Yeni Tematik Analiz"))
        library.closeProject()

        let reopened = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)
        XCTAssertEqual(reopened.projects.first?.name, "Untitled Project")
        let item = try XCTUnwrap(reopened.projects.first)
        reopened.openProject(item)
        XCTAssertEqual(reopened.activeProjectStore?.project.name, "Untitled Project")
    }

    @MainActor
    func testLegacyProjectIsCopiedIntoLibraryOnlyOnce() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let segment = TranscriptSegment(order: 1, speaker: "A", start: "00:00", end: "00:03", text: "Data to preserve")
        let legacy = AnalysisProject(
            name: "Existing Study",
            interviews: [Interview(name: "Interview", participant: "Participant A", segments: [segment])],
            themes: [],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let legacyURL = root.appendingPathComponent("active-project.json")
        try JSONEncoder.tematik.encode(legacy).write(to: legacyURL, options: .atomic)

        let firstLaunch = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)
        XCTAssertEqual(firstLaunch.projects.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))
        let item = try XCTUnwrap(firstLaunch.projects.first)
        firstLaunch.openProject(item)
        XCTAssertEqual(firstLaunch.activeProjectStore?.project.interviews.first?.segments.first?.text, "Data to preserve")
        firstLaunch.closeProject()

        let secondLaunch = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)
        XCTAssertEqual(secondLaunch.projects.count, 1)
    }

    @MainActor
    func testCreatesAndReopensIndependentProjects() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)

        XCTAssertTrue(library.createProject(named: "First Study"))
        XCTAssertEqual(library.activeProjectStore?.project.name, "First Study")
        XCTAssertEqual(library.activeProjectStore?.project.interviews.count, 0)
        XCTAssertEqual(library.activeProjectStore?.project.themes.count, 0)
        library.closeProject()

        XCTAssertTrue(library.createProject(named: "Second Study"))
        library.closeProject()
        XCTAssertEqual(Set(library.projects.map(\.name)), ["First Study", "Second Study"])

        let first = try XCTUnwrap(library.projects.first(where: { $0.name == "First Study" }))
        library.openProject(first)
        XCTAssertEqual(library.activeProjectStore?.project.name, "First Study")
    }

    @MainActor
    func testInstallsEditableSyntheticDemoWithoutChangingBlankProjectDefaults() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibraryStore(storageRoot: root)

        let demo = try XCTUnwrap(library.projects.first(where: { $0.isDemo == true }))
        library.openProject(demo)
        let project = try XCTUnwrap(library.activeProjectStore?.project)
        XCTAssertEqual(project.name, "Demo — AI-Assisted Work")
        XCTAssertEqual(project.interviews.count, 1)
        XCTAssertEqual(project.interviews[0].segments.count, 8)
        XCTAssertEqual(project.interviews[0].codingUnits.count, 5)
        XCTAssertEqual(project.themes.count, 11)
        XCTAssertTrue(project.themes.contains { theme in
            guard let parentID = theme.parentID,
                  let parent = project.themes.first(where: { $0.id == parentID }),
                  let grandparentID = parent.parentID else { return false }
            return project.themes.contains(where: { $0.id == grandparentID })
        })

        library.closeProject()
        XCTAssertTrue(library.createProject(named: "Blank Study"))
        XCTAssertTrue(library.activeProjectStore?.project.themes.isEmpty == true)
        XCTAssertTrue(library.activeProjectStore?.project.interviews.isEmpty == true)
        library.closeProject()

        let reopenedLibrary = ProjectLibraryStore(storageRoot: root)
        XCTAssertEqual(reopenedLibrary.projects.filter { $0.isDemo == true }.count, 1)
    }

    @MainActor
    func testRenamesActiveProjectAndPersistsTheNewName() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)

        XCTAssertTrue(library.createProject(named: "Eski Ad"))
        XCTAssertTrue(library.renameActiveProject(to: "  Yeni Araştırma  "))
        XCTAssertEqual(library.activeProjectStore?.project.name, "Yeni Araştırma")
        XCTAssertEqual(library.projects.first?.name, "Yeni Araştırma")
        library.closeProject()

        let reopened = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)
        let item = try XCTUnwrap(reopened.projects.first)
        XCTAssertEqual(item.name, "Yeni Araştırma")
        reopened.openProject(item)
        XCTAssertEqual(reopened.activeProjectStore?.project.name, "Yeni Araştırma")
    }

    @MainActor
    func testRejectsBlankProjectName() {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibraryStore(storageRoot: root, includeDemoProject: false)

        XCTAssertTrue(library.createProject(named: "Korunacak Ad"))
        XCTAssertFalse(library.renameActiveProject(to: "   "))
        XCTAssertEqual(library.activeProjectStore?.project.name, "Korunacak Ad")
    }

    @MainActor
    func testNewStoreStartsEmptyWithoutResearchSpecificDefaults() {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AnalysisStore(storageRoot: root)
        XCTAssertTrue(store.project.interviews.isEmpty)
        XCTAssertTrue(store.project.themes.isEmpty)
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ThematicAnalysis-Library-Tests-\(UUID().uuidString)")
    }
}
