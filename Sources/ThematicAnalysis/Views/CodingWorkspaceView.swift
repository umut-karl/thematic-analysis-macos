import SwiftUI

struct CodingWorkspaceView: View {
    @ObservedObject var store: AnalysisStore
    @State private var memo = ""
    @StateObject private var audioPlayer = AudioPlaybackController()
    @State private var isAudioPlayerCollapsed = true

    var body: some View {
        HSplitView {
            TranscriptTableView(
                store: store,
                codingMode: true,
                canSeekInAudio: audioPlayer.hasAudio,
                onSeekInAudio: seekInAudio
            )
            .frame(minWidth: 480, idealWidth: 760)

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if store.selectedSegmentIDs.isEmpty {
                            ContentUnavailableView("Seçili ifade yok", systemImage: "text.badge.checkmark")
                                .frame(maxWidth: .infinity, minHeight: 360)
                        } else {
                            selectedExcerpt
                            InlineThemeAssignmentView(store: store, memo: memo)
                            AnalyticMemoEditor(text: Binding(
                                get: { memo },
                                set: { memo = $0; store.updateMemoForCurrentSelection($0) }
                            ))
                        }
                    }
                    .padding(18)
                }
                Divider()
                CodingAudioPlayerView(store: store, player: audioPlayer, isCollapsed: $isAudioPlayerCollapsed)
            }
            .frame(minWidth: 390, idealWidth: 560)
        }
        .onAppear {
            syncSelectionDetails()
            loadSelectedInterviewAudio()
        }
        .onChange(of: store.selectedSegmentIDs) { syncSelectionDetails() }
        .onChange(of: store.selectedInterviewID) { loadSelectedInterviewAudio() }
    }

    private var selectedExcerpt: some View {
        GroupBox("Seçilen ifade") {
            HStack(alignment: .top, spacing: 10) {
                Text(store.selectedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if canSeekToSelectedSegment {
                    Button { seekToSelectedSegment() } label: { Image(systemName: "waveform") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Seçili satırın sesine git")
                        .accessibilityLabel("Seçili satırın sesine git")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var canSeekToSelectedSegment: Bool {
        audioPlayer.hasAudio && store.selectedSegments.first.flatMap { TranscriptTimecode.seconds(from: $0.start) } != nil
    }

    private func syncSelectionDetails() {
        store.selectedThemeIDs = store.themeIDsForCurrentSelection()
        memo = store.memoForCurrentSelection()
    }

    private func loadSelectedInterviewAudio() {
        audioPlayer.load(url: store.audioURL(for: store.selectedInterviewID), title: store.selectedInterview?.name ?? AppLocalization.string("Görüşme Kaydı"))
    }

    private func seekInAudio(_ segment: TranscriptSegment) {
        guard audioPlayer.hasAudio, let seconds = TranscriptTimecode.seconds(from: segment.start) else { return }
        audioPlayer.seek(to: seconds)
        isAudioPlayerCollapsed = false
    }

    private func seekToSelectedSegment() {
        guard let segment = store.selectedSegments.first else { return }
        seekInAudio(segment)
    }
}

private struct InlineThemeAssignmentView: View {
    @ObservedObject var store: AnalysisStore
    let memo: String
    @State private var query = ""
    @State private var isCreatingTheme = false
    @State private var draft = ThemeChainDraft()
    @State private var creationParentThemeID: UUID?
    @State private var catalog = ThemeCatalogIndex(themes: [])
    @FocusState private var focusedDraftID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Temalar").font(.headline)
                Spacer()
                if !assignedThemeIDs.isEmpty {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Kaydedildi")
                }
            }

            HStack(spacing: 8) {
                TextField("Tema adında veya yolunda ara", text: $query)
                    .textFieldStyle(.roundedBorder)
                ThemeHierarchyPickerButton(
                    store: store,
                    title: AppLocalization.string("Listeden Seç"),
                    prominent: false,
                    keepsPresentedAfterSelection: true,
                    selectedThemeIDs: fullyAssignedThemeIDs
                ) { assign($0, clearsQuery: false) }
            }

            if !trimmedQuery.isEmpty { searchResultList }
            if !assignedThemeIDs.isEmpty { assignedThemes }

            Divider()

            if isCreatingTheme {
                themeChainEditor
            } else {
                Button { beginCreatingTheme() } label: { Label("Yeni Tema", systemImage: "plus") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.primary)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 1)
        }
        .onAppear { rebuildCatalog() }
        .onChange(of: store.project.themes) { rebuildCatalog() }
    }

    private var searchResultList: some View {
        VStack(spacing: 0) {
            if searchResults.isEmpty {
                Text("Arama sonucu yok")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            } else {
                ForEach(searchResults) { entry in
                    let theme = entry.theme
                    Button { assign(theme.id) } label: {
                        HStack(spacing: 9) {
                            Circle().fill(ThemePalette.color(theme.colorIndex)).frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.name).foregroundStyle(.primary)
                                Text(entry.pathName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if assignedThemeIDs.contains(theme.id) {
                                Image(systemName: "checkmark").foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .disabled(fullyAssignedThemeIDs.contains(theme.id))
                    if theme.id != searchResults.last?.id { Divider() }
                }
            }
        }
        .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var assignedThemes: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(sortedAssignedThemeIDs, id: \.self) { id in
                let color = store.project.themes.first(where: { $0.id == id }).map { ThemePalette.color($0.colorIndex) } ?? .secondary
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4)
                    Text(store.themePathName(for: id))
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let assignment = assignments.first(where: { $0.themeID == id }), assignment.isPartial {
                        Text(String(format: AppLocalization.string("%d/%d satıra atanmış"), assignment.selectedSegmentCount, assignment.totalSegmentCount))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button { store.removeThemeFromCurrentSelection(id) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Tema atamasını kaldır")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private var themeChainEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let parentTheme = creationParentTheme {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(ThemePalette.color(parentTheme.colorIndex))
                            .frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Üst tema")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(store.themePathName(for: parentTheme.id))
                                .font(.callout)
                                .lineLimit(1)
                        }
                        Button { clearCreationParent() } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Üst temayı kaldır")
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                }

                Spacer(minLength: 0)

                ThemeHierarchyPickerButton(
                    store: store,
                    title: AppLocalization.string(creationParentThemeID == nil ? "Üst Tema Seç" : "Üst Temayı Değiştir"),
                    prominent: false,
                    selectedThemeIDs: creationParentThemeID.map { [$0] } ?? [],
                    browserTitle: AppLocalization.string("Üst Tema Seç")
                ) { selectCreationParent($0) }
            }

            ForEach(draft.levels) { level in
                if level.id == draft.levels.last?.id {
                    HStack(spacing: 8) {
                        TextField(fieldPlaceholder(for: level.id), text: $draft.nameBinding(for: level.id))
                            .textFieldStyle(.roundedBorder)
                            .focused($focusedDraftID, equals: level.id)
                            .onSubmit { appendDraftLevel() }
                        Button { appendDraftLevel() } label: { Image(systemName: "plus") }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(level.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .help("Alt düzey ekle")
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
                        Text(level.name.trimmingCharacters(in: .whitespacesAndNewlines)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 24)
                }
            }

            HStack {
                Button("Vazgeç") { cancelCreatingTheme() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Tamam") { completeThemeChain() }
                    .buttonStyle(.bordered)
                    .tint(.secondary)
                    .disabled(completedDraftNames.isEmpty)
            }
        }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var searchResults: [ThemeCatalogEntry] {
        catalog.search(trimmedQuery, limit: 10)
    }

    private var assignments: [ThemeSelectionAssignment] { store.themeAssignmentsForCurrentSelection() }
    private var assignedThemeIDs: Set<UUID> { Set(assignments.map(\.themeID)) }
    private var fullyAssignedThemeIDs: Set<UUID> {
        Set(assignments.filter { !$0.isPartial }.map(\.themeID))
    }

    private var sortedAssignedThemeIDs: [UUID] {
        assignedThemeIDs.sorted {
            store.themePathName(for: $0).localizedCaseInsensitiveCompare(store.themePathName(for: $1)) == .orderedAscending
        }
    }

    private var completedDraftNames: [String] {
        draft.completedNames
    }

    private var creationParentTheme: ThemeNode? {
        guard let creationParentThemeID else { return nil }
        return store.project.themes.first(where: { $0.id == creationParentThemeID })
    }

    private func assign(_ themeID: UUID, clearsQuery: Bool = true) {
        _ = store.saveCodingSelection(themeIDs: [themeID], memo: memo, keepSelection: true)
        if clearsQuery { query = "" }
    }

    private func rebuildCatalog() {
        catalog = ThemeCatalogIndex(themes: store.project.themes)
        if let creationParentThemeID,
           !store.project.themes.contains(where: { $0.id == creationParentThemeID }) {
            self.creationParentThemeID = nil
        }
    }

    private func beginCreatingTheme() {
        draft = ThemeChainDraft()
        creationParentThemeID = nil
        isCreatingTheme = true
        focusedDraftID = draft.levels.last?.id
    }

    private func appendDraftLevel() {
        draft.appendLevel()
        focusedDraftID = draft.levels.last?.id
    }

    private func cancelCreatingTheme() {
        focusedDraftID = nil
        draft = ThemeChainDraft()
        creationParentThemeID = nil
        isCreatingTheme = false
    }

    private func completeThemeChain() {
        let names = completedDraftNames
        guard !names.isEmpty else { return }
        _ = store.addThemeChain(
            names: names,
            parentID: creationParentThemeID,
            assigningToCurrentSelection: true,
            memo: memo
        )
        cancelCreatingTheme()
        query = ""
    }

    private func fieldPlaceholder(for id: UUID) -> LocalizedStringKey {
        id == draft.levels.first?.id && creationParentThemeID == nil ? "Ana tema başlığı" : "Alt tema başlığı"
    }

    private func selectCreationParent(_ themeID: UUID) {
        creationParentThemeID = themeID
        focusedDraftID = draft.levels.last?.id
    }

    private func clearCreationParent() {
        creationParentThemeID = nil
        focusedDraftID = draft.levels.last?.id
    }
}
