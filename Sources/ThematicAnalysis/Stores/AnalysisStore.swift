import AppKit
import Foundation
import SwiftUI

@MainActor
final class AnalysisStore: ObservableObject {
    @Published var project: AnalysisProject
    @Published var selectedInterviewID: UUID?
    @Published var selectedSegmentIDs: Set<UUID> = []
    @Published var selectedThemeIDs: Set<UUID> = []
    @Published var lastMessage = "Hazır"
    @Published var isImporting = false

    private let fileManager = FileManager.default
    let storageRoot: URL
    let transcriptViewport: TranscriptViewportStore
    private let saveURL: URL
    private let backupDirectory: URL
    private var pendingSaveTask: Task<Void, Never>?
    private var pendingTranscriptEdits: [TranscriptEditKey: String] = [:]

    init(storageRoot: URL? = nil, initialProject: AnalysisProject? = nil) {
        let base = storageRoot ?? Self.defaultStorageRoot()
        self.storageRoot = base
        transcriptViewport = TranscriptViewportStore(storageRoot: base)
        saveURL = base.appendingPathComponent("active-project.json")
        backupDirectory = base.appendingPathComponent("Backups", isDirectory: true)
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: saveURL),
           let saved = try? JSONDecoder.tematik.decode(AnalysisProject.self, from: data) {
            project = saved
        } else {
            project = initialProject ?? AnalysisProject(name: "Untitled Project", interviews: [], themes: [])
        }
        selectedInterviewID = project.interviews.first?.id
        if initialProject != nil {
            try? JSONEncoder.tematik.encode(project).write(to: saveURL, options: .atomic)
        }
    }

    var selectedInterview: Interview? {
        guard let selectedInterviewID else { return nil }
        return project.interviews.first(where: { $0.id == selectedInterviewID })
    }

    var selectedSegments: [TranscriptSegment] {
        selectedInterview?.segments.filter { selectedSegmentIDs.contains($0.id) }
            .sorted { $0.order < $1.order } ?? []
    }

    var selectedText: String { selectedSegments.map(\.text).joined(separator: " ") }

    func selectInterview(_ interviewID: UUID?) {
        guard selectedInterviewID != interviewID else { return }
        if !pendingTranscriptEdits.isEmpty { persist() }
        selectedInterviewID = interviewID
        selectedSegmentIDs.removeAll()
        selectedThemeIDs.removeAll()
    }

    func themeName(_ id: UUID) -> String {
        project.themes.first(where: { $0.id == id })?.name ?? "Silinmiş tema"
    }

    func themeNote(_ id: UUID) -> String {
        project.themes.first(where: { $0.id == id })?.note ?? ""
    }

    func updateThemeNote(_ id: UUID, note: String) {
        guard let index = project.themes.firstIndex(where: { $0.id == id }) else { return }
        project.themes[index].note = note.isEmpty ? nil : note
        schedulePersist()
    }

    var analysisMethodProfile: AnalysisMethodProfile {
        project.analysisMethodProfile ?? .general
    }

    func updateAnalysisMethodProfile(_ profile: AnalysisMethodProfile) {
        guard project.analysisMethodProfile != profile else { return }
        project.analysisMethodProfile = profile
        persist(message: "Analiz yöntemi güncellendi: \(profile.title)")
    }

    func themePath(for id: UUID) -> [ThemeNode] {
        var path: [ThemeNode] = []
        var current = project.themes.first(where: { $0.id == id })
        var visited: Set<UUID> = []
        while let node = current, !visited.contains(node.id) {
            visited.insert(node.id)
            path.append(node)
            current = node.parentID.flatMap { parent in project.themes.first(where: { $0.id == parent }) }
        }
        return path.reversed()
    }

    func themePathName(for id: UUID) -> String {
        themePath(for: id).map(\.name).joined(separator: " › ")
    }

    func theme(_ candidateID: UUID, isDescendantOf ancestorID: UUID) -> Bool {
        themePath(for: candidateID).contains(where: { $0.id == ancestorID })
    }

    func children(of parentID: UUID?) -> [ThemeNode] {
        project.themes.filter { $0.parentID == parentID }
            .sorted(by: ThemeNode.precedes)
    }

    func codingUnit(containing segmentID: UUID) -> CodingUnit? {
        selectedInterview?.codingUnits.first { $0.segmentIDs.contains(segmentID) }
    }

    func selectTranscriptRow(segmentID: UUID, expandingCodingUnit: Bool) {
        rememberTranscriptRow(segmentID)
        var selection: Set<UUID> = [segmentID]
        if expandingCodingUnit, let interview = selectedInterview {
            let relatedIDs = interview.codingUnits
                .filter { $0.segmentIDs.contains(segmentID) }
                .flatMap(\.segmentIDs)
            if !relatedIDs.isEmpty { selection = Set(relatedIDs) }
        }

        selectedSegmentIDs = selection
    }

    func toggleTranscriptCheckbox(segmentID: UUID) {
        rememberTranscriptRow(segmentID)
        if selectedSegmentIDs.contains(segmentID) {
            selectedSegmentIDs.remove(segmentID)
        } else {
            selectedSegmentIDs.insert(segmentID)
        }
    }

    private func rememberTranscriptRow(_ id: UUID) {
        if let interviewID = selectedInterviewID, let row = segment(id) {
            transcriptViewport.remember(row, interviewID: interviewID)
        }
    }

    func segment(_ id: UUID) -> TranscriptSegment? {
        selectedInterview?.segments.first(where: { $0.id == id })
    }

    func stageTranscriptEdit(_ key: TranscriptEditKey, value: String) {
        guard pendingTranscriptEdits[key] != value else { return }
        pendingTranscriptEdits[key] = value
        schedulePersist()
    }

    func hasPendingTranscriptEdit(_ key: TranscriptEditKey) -> Bool {
        pendingTranscriptEdits[key] != nil
    }

    private func commitPendingTranscriptEdits() {
        guard !pendingTranscriptEdits.isEmpty else { return }
        let edits = pendingTranscriptEdits
        pendingTranscriptEdits.removeAll()
        var updated = project
        var changed = false
        for (key, value) in edits {
            guard let interviewIndex = updated.interviews.firstIndex(where: { $0.id == key.interviewID }),
                  let segmentIndex = updated.interviews[interviewIndex].segments.firstIndex(where: { $0.id == key.segmentID }) else { continue }
            let path = key.field.keyPath
            if updated.interviews[interviewIndex].segments[segmentIndex][keyPath: path] != value {
                updated.interviews[interviewIndex].segments[segmentIndex][keyPath: path] = value
                changed = true
            }
        }
        if changed { project = updated }
    }

    func updateSegment(_ id: UUID, change: (inout TranscriptSegment) -> Void) {
        commitPendingTranscriptEdits()
        guard let interviewIndex = selectedInterviewIndex,
              let segmentIndex = project.interviews[interviewIndex].segments.firstIndex(where: { $0.id == id }) else { return }
        change(&project.interviews[interviewIndex].segments[segmentIndex])
        schedulePersist()
    }

    func audioURL(for interviewID: UUID?) -> URL? {
        guard let interviewID,
              let relativePath = project.interviews.first(where: { $0.id == interviewID })?.audioRelativePath,
              !relativePath.isEmpty else { return nil }
        let root = storageRoot.standardizedFileURL
        let url = root.appendingPathComponent(relativePath).standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else { return nil }
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    @discardableResult
    func attachAudio(from sourceURL: URL, to interviewID: UUID, persistChanges: Bool = true) throws -> URL {
        guard let interviewIndex = project.interviews.firstIndex(where: { $0.id == interviewID }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if didAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        let folder = storageRoot
            .appendingPathComponent("Audio", isDirectory: true)
            .appendingPathComponent(interviewID.uuidString, isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let cleanName = sourceURL.lastPathComponent.isEmpty ? "interview-audio" : sourceURL.lastPathComponent
        let destination = folder.appendingPathComponent(cleanName)
        let existingURL = project.interviews[interviewIndex].audioRelativePath.map {
            storageRoot.appendingPathComponent($0).standardizedFileURL
        }

        if sourceURL.standardizedFileURL != destination.standardizedFileURL {
            let stagingURL = folder.appendingPathComponent(".incoming-\(UUID().uuidString)-\(cleanName)")
            defer { try? fileManager.removeItem(at: stagingURL) }
            try fileManager.copyItem(at: sourceURL, to: stagingURL)

            if fileManager.fileExists(atPath: destination.path) {
                let backupURL = folder.appendingPathComponent(".replaced-\(UUID().uuidString)-\(cleanName)")
                try fileManager.moveItem(at: destination, to: backupURL)
                do {
                    try fileManager.moveItem(at: stagingURL, to: destination)
                    try? fileManager.removeItem(at: backupURL)
                } catch {
                    try? fileManager.moveItem(at: backupURL, to: destination)
                    throw error
                }
            } else {
                try fileManager.moveItem(at: stagingURL, to: destination)
            }
        } else if !fileManager.fileExists(atPath: destination.path) {
            throw CocoaError(.fileNoSuchFile)
        }

        project.interviews[interviewIndex].audioRelativePath = destination.path.replacingOccurrences(
            of: storageRoot.path + "/",
            with: ""
        )
        if let existingURL,
           existingURL != destination.standardizedFileURL,
           fileManager.fileExists(atPath: existingURL.path) {
            try? fileManager.removeItem(at: existingURL)
        }
        if persistChanges {
            persist(message: "Ses kaydı projeye eklendi: \(cleanName)")
        }
        return destination
    }

    func insertTranscriptRow() {
        commitPendingTranscriptEdits()
        guard let interviewIndex = selectedInterviewIndex else { return }
        let segments = project.interviews[interviewIndex].segments
        let selectedOrders = segments.filter { selectedSegmentIDs.contains($0.id) }.map(\.order)
        let insertionOrder = (selectedOrders.max() ?? segments.map(\.order).max() ?? 0) + 1
        let newRow = TranscriptSegment(order: insertionOrder, part: nil, speaker: "", start: "", end: "", text: "")
        let insertionIndex = segments.firstIndex(where: { $0.order >= insertionOrder }) ?? segments.endIndex
        project.interviews[interviewIndex].segments.insert(newRow, at: insertionIndex)
        renumberSegments(interviewIndex: interviewIndex)
        selectedSegmentIDs = [newRow.id]
        persist(message: "Yeni transkript satırı eklendi")
    }

    func mergeSelectedTranscriptRows() {
        commitPendingTranscriptEdits()
        guard selectedSegmentIDs.count >= 2, let interviewIndex = selectedInterviewIndex else { return }
        let selected = project.interviews[interviewIndex].segments
            .filter { selectedSegmentIDs.contains($0.id) }.sorted { $0.order < $1.order }
        guard let first = selected.first else { return }
        let removedIDs = Set(selected.dropFirst().map(\.id))
        let speakers = Array(Set(selected.map(\.speaker).filter { !$0.isEmpty })).sorted()

        if let firstIndex = project.interviews[interviewIndex].segments.firstIndex(where: { $0.id == first.id }) {
            project.interviews[interviewIndex].segments[firstIndex].text = selected.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
            project.interviews[interviewIndex].segments[firstIndex].start = first.start
            project.interviews[interviewIndex].segments[firstIndex].end = selected.last?.end ?? first.end
            project.interviews[interviewIndex].segments[firstIndex].speaker = speakers.joined(separator: " / ")
        }
        project.interviews[interviewIndex].segments.removeAll { removedIDs.contains($0.id) }
        for unitIndex in project.interviews[interviewIndex].codingUnits.indices {
            let oldIDs = project.interviews[interviewIndex].codingUnits[unitIndex].segmentIDs
            if oldIDs.contains(where: removedIDs.contains) {
                project.interviews[interviewIndex].codingUnits[unitIndex].segmentIDs = Array(Set(oldIDs.filter { !removedIDs.contains($0) } + [first.id]))
            }
        }
        renumberSegments(interviewIndex: interviewIndex)
        selectedSegmentIDs = [first.id]
        persist(message: "\(selected.count) satır tek satırda birleştirildi")
    }

    func deleteSelectedTranscriptRows() {
        commitPendingTranscriptEdits()
        guard !selectedSegmentIDs.isEmpty, let interviewIndex = selectedInterviewIndex else { return }
        let deleted = selectedSegmentIDs
        project.interviews[interviewIndex].segments.removeAll { deleted.contains($0.id) }
        for unitIndex in project.interviews[interviewIndex].codingUnits.indices {
            project.interviews[interviewIndex].codingUnits[unitIndex].segmentIDs.removeAll { deleted.contains($0) }
        }
        project.interviews[interviewIndex].codingUnits.removeAll { $0.segmentIDs.isEmpty }
        renumberSegments(interviewIndex: interviewIndex)
        selectedSegmentIDs.removeAll()
        persist(message: "\(deleted.count) transkript satırı silindi")
    }

    func assignSelection(memo: String) {
        _ = saveCodingSelection(themeIDs: selectedThemeIDs, memo: memo, keepSelection: false)
    }

    @discardableResult
    func saveCodingSelection(themeIDs: Set<UUID>, memo: String, keepSelection: Bool) -> UUID? {
        guard !selectedSegmentIDs.isEmpty, !themeIDs.isEmpty,
              let interviewIndex = selectedInterviewIndex else { return nil }
        let segmentIDs = selectedSegments.map(\.id)
        let segmentSet = Set(segmentIDs)
        let cleanMemo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        let unitID: UUID
        if let unitIndex = project.interviews[interviewIndex].codingUnits.firstIndex(where: { Set($0.segmentIDs) == segmentSet }) {
            project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs.formUnion(themeIDs)
            if !cleanMemo.isEmpty { project.interviews[interviewIndex].codingUnits[unitIndex].memo = cleanMemo }
            unitID = project.interviews[interviewIndex].codingUnits[unitIndex].id
        } else {
            let unit = CodingUnit(segmentIDs: segmentIDs, themeIDs: themeIDs, memo: cleanMemo)
            project.interviews[interviewIndex].codingUnits.append(unit)
            unitID = unit.id
        }
        selectedThemeIDs = themeIDsForCurrentSelection()
        if !keepSelection {
            selectedSegmentIDs.removeAll()
            selectedThemeIDs.removeAll()
        }
        persist(message: keepSelection ? "Tema kaydedildi; aynı ifadeye devam edebilirsiniz" : "Kodlama birimi kaydedildi")
        return unitID
    }

    func themeAssignmentsForCurrentSelection() -> [ThemeSelectionAssignment] {
        guard let interview = selectedInterview, !selectedSegmentIDs.isEmpty else { return [] }
        return CodingThemeIndex(codingUnits: interview.codingUnits).assignments(for: selectedSegmentIDs)
    }

    func themeIDsForCurrentSelection() -> Set<UUID> {
        Set(themeAssignmentsForCurrentSelection().map(\.themeID))
    }

    func memoForCurrentSelection() -> String {
        guard let interview = selectedInterview, !selectedSegmentIDs.isEmpty else { return "" }
        let selected = selectedSegmentIDs
        return interview.codingUnits.first(where: { Set($0.segmentIDs) == selected })?.memo ?? ""
    }

    func updateMemoForCurrentSelection(_ memo: String) {
        guard let interviewIndex = selectedInterviewIndex else { return }
        let selected = selectedSegmentIDs
        guard let unitIndex = project.interviews[interviewIndex].codingUnits.firstIndex(where: { Set($0.segmentIDs) == selected }) else { return }
        project.interviews[interviewIndex].codingUnits[unitIndex].memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        schedulePersist()
    }

    func removeThemeFromCurrentSelection(_ themeID: UUID) {
        guard let interviewIndex = selectedInterviewIndex, !selectedSegmentIDs.isEmpty else { return }
        let selected = selectedSegmentIDs
        var updated: [CodingUnit] = []
        for unit in project.interviews[interviewIndex].codingUnits {
            let affected = Set(unit.segmentIDs).intersection(selected)
            guard unit.themeIDs.contains(themeID), !affected.isEmpty else {
                updated.append(unit)
                continue
            }
            let unselected = unit.segmentIDs.filter { !selected.contains($0) }
            if !unselected.isEmpty {
                var retained = unit
                retained.segmentIDs = unselected
                updated.append(retained)
            }
            var edited = unit
            edited.segmentIDs = unit.segmentIDs.filter(selected.contains)
            edited.themeIDs.remove(themeID)
            if !edited.themeIDs.isEmpty {
                if !unselected.isEmpty { edited.id = UUID() }
                updated.append(edited)
            }
        }
        project.interviews[interviewIndex].codingUnits = updated
        selectedThemeIDs = themeIDsForCurrentSelection()
        persist(message: "Tema ataması kaldırıldı")
    }

    func removeThemeAssignments(unitID: UUID, interviewID: UUID, matching ancestorID: UUID) {
        guard let interviewIndex = project.interviews.firstIndex(where: { $0.id == interviewID }),
              let unitIndex = project.interviews[interviewIndex].codingUnits.firstIndex(where: { $0.id == unitID }) else { return }
        let retained = project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs.filter { !theme($0, isDescendantOf: ancestorID) }
        project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs = Set(retained)
        if project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs.isEmpty {
            project.interviews[interviewIndex].codingUnits.remove(at: unitIndex)
        }
        persist(message: "Tema ataması kaldırıldı")
    }

    func replaceThemeAssignments(unitID: UUID, interviewID: UUID, matching ancestorID: UUID, with replacementID: UUID) {
        guard let interviewIndex = project.interviews.firstIndex(where: { $0.id == interviewID }),
              let unitIndex = project.interviews[interviewIndex].codingUnits.firstIndex(where: { $0.id == unitID }) else { return }
        let retained = project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs.filter { !theme($0, isDescendantOf: ancestorID) }
        project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs = Set(retained)
        project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs.insert(replacementID)
        persist(message: "Tema ataması güncellendi")
    }

    func removeCodingUnit(_ id: UUID, interviewID: UUID) {
        guard let index = project.interviews.firstIndex(where: { $0.id == interviewID }) else { return }
        project.interviews[index].codingUnits.removeAll { $0.id == id }
        persist(message: "Kodlama kaldırıldı")
    }

    @discardableResult
    func addTheme(name: String, parentID: UUID?) -> UUID? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let colorIndex = nextThemeColorIndex()
        let node = ThemeNode(name: clean, parentID: parentID, colorIndex: colorIndex)
        project.themes.append(node)
        clearThemeDeletionMarker(for: node.id)
        persist(message: "“\(clean)” teması eklendi")
        return node.id
    }

    @discardableResult
    func addThemeChain(
        names: [String],
        parentID: UUID? = nil,
        assigningToCurrentSelection: Bool,
        memo: String = ""
    ) -> [UUID] {
        let cleanNames = names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleanNames.isEmpty else { return [] }
        if let parentID, !project.themes.contains(where: { $0.id == parentID }) { return [] }

        var currentParentID = parentID
        var ids: [UUID] = []
        var colorIndex = nextThemeColorIndex()
        for name in cleanNames {
            let node = ThemeNode(name: name, parentID: currentParentID, colorIndex: colorIndex)
            project.themes.append(node)
            ids.append(node.id)
            currentParentID = node.id
            colorIndex += 1
        }
        for id in ids { clearThemeDeletionMarker(for: id) }
        persist(message: "\(cleanNames.count) düzeyli tema eklendi")
        if assigningToCurrentSelection, let deepestID = ids.last {
            _ = saveCodingSelection(themeIDs: [deepestID], memo: memo, keepSelection: true)
        }
        return ids
    }

    @discardableResult
    func renameTheme(_ id: UUID, name: String) -> Bool {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let index = project.themes.firstIndex(where: { $0.id == id }) else { return false }
        guard project.themes[index].name != clean else { return true }
        preserveEditedThemePaths(rootedAt: id)
        project.themes[index].name = clean
        for childID in themeSubtreeIDs(rootedAt: id) { clearThemeDeletionMarker(for: childID) }
        persist()
        return true
    }

    @discardableResult
    func moveTheme(_ id: UUID, toParent parentID: UUID?) -> Bool {
        guard let index = project.themes.firstIndex(where: { $0.id == id }) else { return false }
        if let parentID {
            guard project.themes.contains(where: { $0.id == parentID }),
                  !theme(parentID, isDescendantOf: id) else { return false }
        }
        guard project.themes[index].parentID != parentID else { return true }
        let siblings = children(of: parentID)
        preserveEditedThemePaths(rootedAt: id)
        project.themes[index].parentID = parentID
        setThemeOrder(siblings.map(\.id) + [id])
        for childID in themeSubtreeIDs(rootedAt: id) { clearThemeDeletionMarker(for: childID) }
        persist()
        return true
    }

    @discardableResult
    func reorderTheme(_ id: UUID, offset: Int) -> Bool {
        guard let node = project.themes.first(where: { $0.id == id }) else { return false }
        var ids = children(of: node.parentID).map(\.id)
        guard let source = ids.firstIndex(of: id), ids.indices.contains(source + offset) else { return false }
        ids.swapAt(source, source + offset)
        setThemeOrder(ids)
        persist()
        return true
    }

    private func setThemeOrder(_ ids: [UUID]) {
        for (order, id) in ids.enumerated() {
            if let index = project.themes.firstIndex(where: { $0.id == id }) {
                project.themes[index].sortOrder = order
            }
        }
    }

    private func preserveEditedThemePaths(rootedAt id: UUID) {
        // Default themes are merged by path at launch. Remember the old paths so
        // a renamed or relocated branch is not recreated on the next launch.
        var paths = project.deletedDefaultThemePaths ?? []
        paths.formUnion(themeSubtreeIDs(rootedAt: id).map(themePathName(for:)))
        project.deletedDefaultThemePaths = paths
    }

    struct ThemeDeletionImpact {
        let themeCount: Int
        let assignmentCount: Int
    }

    func themeDeletionImpact(for themeID: UUID) -> ThemeDeletionImpact {
        let deletedIDs = themeSubtreeIDs(rootedAt: themeID)
        let assignmentCount = project.interviews.reduce(into: 0) { total, interview in
            for unit in interview.codingUnits {
                total += unit.themeIDs.intersection(deletedIDs).count
            }
        }
        return ThemeDeletionImpact(themeCount: deletedIDs.count, assignmentCount: assignmentCount)
    }

    @discardableResult
    func deleteTheme(_ themeID: UUID) -> ThemeDeletionImpact? {
        guard project.themes.contains(where: { $0.id == themeID }) else { return nil }
        let deletedIDs = themeSubtreeIDs(rootedAt: themeID)
        let deletedPaths = Set(deletedIDs.map(themePathName(for:)))
        let impact = themeDeletionImpact(for: themeID)

        project.themes.removeAll { deletedIDs.contains($0.id) }
        for interviewIndex in project.interviews.indices {
            for unitIndex in project.interviews[interviewIndex].codingUnits.indices {
                project.interviews[interviewIndex].codingUnits[unitIndex].themeIDs.subtract(deletedIDs)
            }
            project.interviews[interviewIndex].codingUnits.removeAll { $0.themeIDs.isEmpty }
        }
        selectedThemeIDs.subtract(deletedIDs)
        var tombstones = project.deletedDefaultThemePaths ?? []
        tombstones.formUnion(deletedPaths)
        project.deletedDefaultThemePaths = tombstones
        persist(message: "\(impact.themeCount) tema silindi")
        return impact
    }

    private func themeSubtreeIDs(rootedAt rootID: UUID) -> Set<UUID> {
        var result: Set<UUID> = [rootID]
        var changed = true
        while changed {
            changed = false
            for theme in project.themes where theme.parentID.map(result.contains) == true {
                if result.insert(theme.id).inserted { changed = true }
            }
        }
        return result
    }

    private func clearThemeDeletionMarker(for themeID: UUID) {
        let path = themePathName(for: themeID)
        project.deletedDefaultThemePaths?.remove(path)
    }

    private func nextThemeColorIndex() -> Int {
        (project.themes.map(\.colorIndex).max() ?? -1) + 1
    }

    func importTranscript(from url: URL) async {
        isImporting = true
        defer { isImporting = false }
        do {
            let rows = try TranscriptImporter.importFile(at: url)
            guard !rows.isEmpty else { throw ImportError.noRows }
            let displayName = url.deletingPathExtension().lastPathComponent
            let interview = Interview(name: displayName, participant: displayName, participantDetails: nil, segments: rows)
            project.interviews.append(interview)
            selectedInterviewID = interview.id
            persist(message: "\(rows.count) satır içe aktarıldı")
        } catch {
            lastMessage = "İçe aktarma başarısız: \(error.localizedDescription)"
        }
    }

    func createParticipant(name: String, details: ParticipantDetails, transcriptURL: URL) async -> Bool {
        isImporting = true
        defer { isImporting = false }
        do {
            let rows = try TranscriptImporter.importFile(at: transcriptURL)
            guard !rows.isEmpty else { throw ImportError.noRows }
            let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let interview = Interview(
                name: "\(cleanName) Transkripti",
                participant: cleanName,
                participantDetails: details,
                segments: rows
            )
            project.interviews.append(interview)
            selectedInterviewID = interview.id
            persist(message: "\(cleanName) eklendi · \(rows.count) satır içe aktarıldı")
            return true
        } catch {
            lastMessage = "Katılımcı eklenemedi: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func updateParticipant(
        interviewID: UUID,
        participantName: String,
        interviewName: String,
        details: ParticipantDetails
    ) -> Bool {
        let cleanParticipantName = participantName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanParticipantName.isEmpty else {
            lastMessage = "Katılımcı adı boş bırakılamaz"
            return false
        }
        guard let index = project.interviews.firstIndex(where: { $0.id == interviewID }) else {
            lastMessage = "Katılımcı bulunamadı"
            return false
        }

        let cleanInterviewName = interviewName.trimmingCharacters(in: .whitespacesAndNewlines)
        project.interviews[index].participant = cleanParticipantName
        project.interviews[index].name = cleanInterviewName.isEmpty
            ? "\(cleanParticipantName) Transkripti"
            : cleanInterviewName
        project.interviews[index].participantDetails = details
        persist(message: "\(cleanParticipantName) bilgileri güncellendi")
        return true
    }

    @discardableResult
    func duplicateParticipant(interviewID: UUID) -> UUID? {
        guard let source = project.interviews.first(where: { $0.id == interviewID }) else {
            lastMessage = "Katılımcı bulunamadı"
            return nil
        }

        let duplicateID = UUID()
        let segmentIDMap = Dictionary(uniqueKeysWithValues: source.segments.map { ($0.id, UUID()) })
        let segments = source.segments.map { segment in
            TranscriptSegment(
                id: segmentIDMap[segment.id] ?? UUID(),
                order: segment.order,
                part: segment.part,
                speaker: segment.speaker,
                start: segment.start,
                end: segment.end,
                text: segment.text
            )
        }
        let codingUnits = source.codingUnits.map { unit in
            CodingUnit(
                id: UUID(),
                segmentIDs: unit.segmentIDs.compactMap { segmentIDMap[$0] },
                themeIDs: unit.themeIDs,
                memo: unit.memo,
                createdAt: .now
            )
        }
        let participantName = uniqueDuplicateName(
            for: source.participant,
            existingNames: Set(project.interviews.map(\.participant))
        )
        let interviewName = uniqueDuplicateName(
            for: source.name,
            existingNames: Set(project.interviews.map(\.name))
        )
        let duplicate = Interview(
            id: duplicateID,
            name: interviewName,
            participant: participantName,
            participantDetails: source.participantDetails,
            importedAt: .now,
            segments: segments,
            codingUnits: codingUnits,
            audioRelativePath: nil
        )

        let sourceAudioURL = audioURL(for: source.id)
        project.interviews.append(duplicate)
        if let sourceAudioURL {
            do {
                try attachAudio(from: sourceAudioURL, to: duplicateID, persistChanges: false)
            } catch {
                project.interviews.removeAll { $0.id == duplicateID }
                let duplicateAudioFolder = storageRoot
                    .appendingPathComponent("Audio", isDirectory: true)
                    .appendingPathComponent(duplicateID.uuidString, isDirectory: true)
                try? fileManager.removeItem(at: duplicateAudioFolder)
                lastMessage = "Katılımcı çoğaltılamadı: \(error.localizedDescription)"
                return nil
            }
        }

        selectedInterviewID = duplicateID
        selectedSegmentIDs.removeAll()
        selectedThemeIDs.removeAll()
        persist(message: "\(participantName) çoğaltıldı")
        return duplicateID
    }

    @discardableResult
    func deleteParticipant(interviewID: UUID) -> Bool {
        guard let index = project.interviews.firstIndex(where: { $0.id == interviewID }) else {
            lastMessage = "Katılımcı bulunamadı"
            return false
        }

        let participantName = project.interviews[index].participant
        project.interviews.remove(at: index)
        let audioFolder = storageRoot
            .appendingPathComponent("Audio", isDirectory: true)
            .appendingPathComponent(interviewID.uuidString, isDirectory: true)
        try? fileManager.removeItem(at: audioFolder)

        if selectedInterviewID == interviewID {
            selectedInterviewID = project.interviews.isEmpty
                ? nil
                : project.interviews[min(index, project.interviews.count - 1)].id
            selectedSegmentIDs.removeAll()
            selectedThemeIDs.removeAll()
        }
        persist(message: "\(participantName) silindi")
        return true
    }

    private func uniqueDuplicateName(for sourceName: String, existingNames: Set<String>) -> String {
        let suffix = AppLocalization.language == .english ? "Copy" : "Kopya"
        let base = "\(sourceName) \(suffix)"
        guard existingNames.contains(base) else { return base }
        var number = 2
        while existingNames.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    @discardableResult
    func createTranscribedCase(
        participantName: String,
        interviewName: String,
        transcript: String,
        sourceFileName: String,
        model: String
    ) -> UUID? {
        let cleanParticipant = participantName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanParticipant.isEmpty else {
            lastMessage = "Yeni vaka için katılımcı adı gerekli"
            return nil
        }
        let segments = TranscriptionSegmenter.segments(from: transcript)
        guard !segments.isEmpty else {
            lastMessage = "Transkripsiyon boş olduğu için vaka oluşturulamadı"
            return nil
        }
        let cleanInterviewName = interviewName.trimmingCharacters(in: .whitespacesAndNewlines)
        var details = ParticipantDetails()
        details.notes = "Debug ses transkripsiyonu · Model: \(model) · Kaynak: \(sourceFileName)"
        let interview = Interview(
            name: cleanInterviewName.isEmpty ? "\(cleanParticipant) Transkripti" : cleanInterviewName,
            participant: cleanParticipant,
            participantDetails: details,
            segments: segments
        )
        project.interviews.append(interview)
        selectedInterviewID = interview.id
        selectedSegmentIDs.removeAll()
        selectedThemeIDs.removeAll()
        persist(message: "\(cleanParticipant) için \(segments.count) satırlık GPT transkripsiyonu eklendi")
        return interview.id
    }

    @discardableResult
    func createDiarizedCase(
        participantName: String,
        interviewName: String,
        participantDetails: ParticipantDetails? = nil,
        diarizedSegments: [OpenAITranscriptionSegment],
        speakerNames: [String: String],
        sourceFileName: String,
        model: String,
        sourceAudioURL: URL? = nil
    ) -> UUID? {
        let cleanParticipant = participantName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanParticipant.isEmpty else {
            lastMessage = "Yeni vaka için katılımcı adı gerekli"
            return nil
        }

        let segments = diarizedSegments.enumerated().compactMap { index, source -> TranscriptSegment? in
            let cleanText = source.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanText.isEmpty else { return nil }
            let mappedSpeaker = speakerNames[source.speaker]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displaySpeaker = mappedSpeaker.flatMap { $0.isEmpty ? nil : $0 } ?? source.speaker
            return TranscriptSegment(
                order: index + 1,
                part: nil,
                speaker: displaySpeaker,
                start: Self.formatAudioTime(source.start, rounding: .down),
                end: Self.formatAudioTime(source.end, rounding: .up),
                text: cleanText
            )
        }
        guard !segments.isEmpty else {
            lastMessage = "Zamanlı transkripsiyon boş olduğu için vaka oluşturulamadı"
            return nil
        }

        let cleanInterviewName = interviewName.trimmingCharacters(in: .whitespacesAndNewlines)
        var details = participantDetails ?? ParticipantDetails()
        let provenance = "Ses transkripsiyonu · Model: \(model) · Kaynak: \(sourceFileName)"
        let cleanNotes = details.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        details.notes = cleanNotes.isEmpty ? provenance : "\(cleanNotes)\n\(provenance)"
        let interview = Interview(
            name: cleanInterviewName.isEmpty ? "\(cleanParticipant) Transkripti" : cleanInterviewName,
            participant: cleanParticipant,
            participantDetails: details,
            segments: segments
        )
        let previousInterviewID = selectedInterviewID
        project.interviews.append(interview)
        selectedInterviewID = interview.id
        selectedSegmentIDs.removeAll()
        selectedThemeIDs.removeAll()
        if let sourceAudioURL {
            do {
                try attachAudio(from: sourceAudioURL, to: interview.id, persistChanges: false)
            } catch {
                project.interviews.removeAll { $0.id == interview.id }
                selectedInterviewID = previousInterviewID
                let audioFolder = storageRoot
                    .appendingPathComponent("Audio", isDirectory: true)
                    .appendingPathComponent(interview.id.uuidString, isDirectory: true)
                try? fileManager.removeItem(at: audioFolder)
                lastMessage = "Ses kaydı projeye eklenemedi: \(error.localizedDescription)"
                return nil
            }
        }
        persist(message: "\(cleanParticipant) için \(segments.count) zamanlı ve konuşmacılı satır eklendi")
        return interview.id
    }

    func importThemes(from url: URL) async {
        isImporting = true
        defer { isImporting = false }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let markdown = try String(contentsOf: url, encoding: .utf8)
            let imported = ThemeMarkdownImporter.parse(markdown)
            guard !imported.isEmpty else { throw ImportError.noRows }
            project.themes.append(contentsOf: imported)
            persist(message: "\(imported.count) tema düğümü içe aktarıldı")
        } catch {
            lastMessage = "Tema listesi içe aktarılamadı: \(error.localizedDescription)"
        }
    }

    func restoreProject(from url: URL) async {
        isImporting = true
        defer { isImporting = false }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            createBackup()
            project = try ExportService.readProject(at: url, restoringAttachmentsTo: storageRoot)
            selectedInterviewID = project.interviews.first?.id
            selectedSegmentIDs.removeAll()
            selectedThemeIDs.removeAll()
            persist(message: "Proje yedeği geri yüklendi")
        } catch {
            lastMessage = "Yedek açılamadı: \(error.localizedDescription)"
        }
    }

    func createBackup() {
        commitPendingTranscriptEdits()
        do {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let url = backupDirectory.appendingPathComponent("ThematicAnalysis_\(formatter.string(from: .now)).json")
            let data = try JSONEncoder.tematik.encode(project)
            try data.write(to: url, options: .atomic)
            lastMessage = "Yedek oluşturuldu: \(url.lastPathComponent)"
        } catch {
            lastMessage = "Yedek oluşturulamadı: \(error.localizedDescription)"
        }
    }

    func persist(message: String = "Değişiklikler kaydedildi") {
        transcriptViewport.flush()
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        commitPendingTranscriptEdits()
        do {
            project.updatedAt = .now
            try JSONEncoder.tematik.encode(project).write(to: saveURL, options: .atomic)
            lastMessage = message
        } catch {
            lastMessage = "Kaydetme hatası: \(error.localizedDescription)"
        }
    }

    private func schedulePersist() {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.persist()
        }
    }

    private func renumberSegments(interviewIndex: Int) {
        project.interviews[interviewIndex].segments.sort { $0.order < $1.order }
        for index in project.interviews[interviewIndex].segments.indices {
            project.interviews[interviewIndex].segments[index].order = index + 1
        }
    }

    private static func formatAudioTime(_ seconds: Double, rounding: FloatingPointRoundingRule) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(rounding)))
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let remainingSeconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }

    private var selectedInterviewIndex: Int? {
        guard let selectedInterviewID else { return nil }
        return project.interviews.firstIndex(where: { $0.id == selectedInterviewID })
    }

    private static func defaultStorageRoot() -> URL {
        if let override = ProcessInfo.processInfo.environment["THEMATIC_ANALYSIS_DATA_ROOT"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("ThematicAnalysis", isDirectory: true)
    }
}

extension JSONEncoder {
    static var tematik: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var tematik: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
