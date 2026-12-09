import SwiftUI

struct TranscriptTableView: View {
    @ObservedObject var store: AnalysisStore
    let codingMode: Bool
    var canSeekInAudio = false
    var onSeekInAudio: ((TranscriptSegment) -> Void)? = nil
    @State private var query = ""
    @State private var codedOnly = false
    @State private var isEditingTable = false
    @State private var showDeleteConfirmation = false
    @AppStorage("transcriptNumberColumnWidth") private var numberColumnWidth = 32.0
    @AppStorage("transcriptSpeakerColumnWidth") private var speakerColumnWidth = 90.0
    @AppStorage("transcriptTimeColumnWidth") private var timeColumnWidth = 108.0

    private var rows: [TranscriptSegment] {
        guard let interview = store.selectedInterview else { return [] }
        let codedIDs = codedOnly ? Set(interview.codingUnits.flatMap(\.segmentIDs)) : []
        return interview.segments.filter { segment in
            let matchesQuery = query.isEmpty || segment.text.localizedCaseInsensitiveContains(query)
                || segment.speaker.localizedCaseInsensitiveContains(query)
            let matchesCoding = !codedOnly || codedIDs.contains(segment.id)
            return matchesQuery && matchesCoding
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let interview = store.selectedInterview {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        if codingMode {
                            participantMenu(selectedInterview: interview)
                        } else {
                            Text(interview.name).font(.title2).fontWeight(.semibold)
                        }
                        Text(interview.segments.count.formatted()) + Text(" satır · ")
                            + Text(interview.codingUnits.count.formatted()) + Text(" kodlama birimi")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Yalnızca kodlanmış", isOn: $codedOnly).toggleStyle(.switch)
                    Button {
                        exportTranscript(interview)
                    } label: {
                        Label("Excel", systemImage: "square.and.arrow.up")
                    }
                    .help("Bu transkripti konuşmacı ve zaman bilgileriyle Excel olarak dışa aktar")
                    Group {
                        Divider().frame(height: 22)
                        if isEditingTable && !codingMode {
                            Button { store.insertTranscriptRow() } label: { Label("Satır Ekle", systemImage: "plus") }
                            Button { store.mergeSelectedTranscriptRows() } label: { Label("Birleştir", systemImage: "arrow.triangle.merge") }
                                .disabled(store.selectedSegmentIDs.count < 2)
                                .help("Seçili satırları metin ve zaman aralığı korunarak tek satır yap")
                            Button(role: .destructive) { showDeleteConfirmation = true } label: { Label("Sil", systemImage: "trash") }
                                .disabled(store.selectedSegmentIDs.isEmpty)
                        }
                        Button(AppLocalization.string(isEditingTable ? "Bitti" : "Tabloyu Düzenle")) {
                            isEditingTable.toggle()
                            if !isEditingTable { store.persist() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(16)
            }

            TranscriptGrid(
                rows: rows,
                store: store,
                isEditing: isEditingTable,
                numberColumnWidth: $numberColumnWidth,
                speakerColumnWidth: $speakerColumnWidth,
                timeColumnWidth: $timeColumnWidth,
                expandsCodingUnitsOnSelection: codingMode,
                canSeekInAudio: canSeekInAudio,
                onSeekInAudio: onSeekInAudio,
                interviewID: store.selectedInterviewID
            )
            .searchable(text: $query, prompt: "Metin veya konuşmacı ara")
            .overlay {
                if rows.isEmpty { ContentUnavailableView("Satır bulunamadı", systemImage: "text.magnifyingglass") }
            }

        }
        .onChange(of: store.selectedInterviewID) {
            if isEditingTable { store.persist() }
            isEditingTable = false
        }
        .onDisappear { if isEditingTable { store.persist() } }
        .alert("Seçili satırlar silinsin mi?", isPresented: $showDeleteConfirmation) {
            Button("Vazgeç", role: .cancel) {}
            Button("Satırları Sil", role: .destructive) { store.deleteSelectedTranscriptRows() }
        } message: {
            Text("Bu satırlara bağlı kodlamalar da güncellenecek ve proje otomatik kaydedilecek.")
        }
    }

    private func participantMenu(selectedInterview: Interview) -> some View {
        Menu {
            ForEach(store.project.interviews) { interview in
                Button {
                    store.selectInterview(interview.id)
                } label: {
                    HStack {
                        Text(participantMenuTitle(for: interview))
                        if interview.id == selectedInterview.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Text(selectedInterview.name)
                .font(.title2.weight(.semibold))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Katılımcı seç")
    }

    private func participantMenuTitle(for interview: Interview) -> String {
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        let interviewName = interview.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !participant.isEmpty,
              participant.compare(interviewName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame else {
            return interviewName
        }
        return "\(participant) — \(interviewName)"
    }

    private func exportTranscript(_ interview: Interview) {
        store.persist()
        let current = store.project.interviews.first(where: { $0.id == interview.id }) ?? interview
        do {
            if let url = try ExportService.exportTranscriptXLSX(current) {
                store.lastMessage = "Excel çıktısı kaydedildi: \(url.lastPathComponent)"
            }
        } catch {
            store.lastMessage = "Excel çıktısı oluşturulamadı: \(error.localizedDescription)"
        }
    }
}

private struct TranscriptGrid: View {
    let rows: [TranscriptSegment]
    @ObservedObject var store: AnalysisStore
    let isEditing: Bool
    @Binding var numberColumnWidth: Double
    @Binding var speakerColumnWidth: Double
    @Binding var timeColumnWidth: Double
    let expandsCodingUnitsOnSelection: Bool
    let canSeekInAudio: Bool
    let onSeekInAudio: ((TranscriptSegment) -> Void)?
    let interviewID: UUID?

    private var speakerIndices: [String: Int] {
        let source = store.selectedInterview?.segments.sorted { $0.order < $1.order } ?? rows
        return SpeakerPalette.indices(for: source.map(\.speaker))
    }

    var body: some View {
        if !isEditing {
            NativeTranscriptTable(
                rows: rows,
                store: store,
                expandsCodingUnitsOnSelection: expandsCodingUnitsOnSelection,
                canSeekInAudio: canSeekInAudio,
                onSeekInAudio: onSeekInAudio,
                numberWidth: $numberColumnWidth,
                speakerWidth: $speakerColumnWidth,
                timeWidth: $timeColumnWidth
            )
        } else {
            let colors = speakerIndices
            TranscriptScrollView(rows: rows, interviewID: interviewID, viewport: store.transcriptViewport) {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(rows) { row in
                            VStack(spacing: 0) {
                                TranscriptGridRow(
                                    row: row,
                                    store: store,
                                    isEditing: isEditing,
                                    numberColumnWidth: numberColumnWidth,
                                    speakerColumnWidth: speakerColumnWidth,
                                    timeColumnWidth: timeColumnWidth,
                                    speakerColorIndex: SpeakerPalette.index(for: row.speaker, in: colors),
                                    expandsCodingUnitsOnSelection: expandsCodingUnitsOnSelection,
                                    canSeekInAudio: canSeekInAudio,
                                    onSeekInAudio: onSeekInAudio,
                                    interviewID: interviewID
                                )
                                Divider().padding(.leading, 38)
                            }
                            .id(row.id)

                        }
                    } header: {
                        HStack(spacing: 8) {
                            Color.clear.frame(width: 22)
                            ResizableColumnHeader("#", width: $numberColumnWidth, range: 28...72)
                            ResizableColumnHeader("Konuşmacı", width: $speakerColumnWidth, range: 70...240)
                            ResizableColumnHeader("Zaman", width: $timeColumnWidth, range: 100...220)
                            Text("Metin").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.caption).fontWeight(.semibold).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 7).background(.bar)
                    }
                }
                .scrollTargetLayout()
            }
        }
    }
}

private struct TranscriptGridRow: View {
    let row: TranscriptSegment
    @ObservedObject var store: AnalysisStore
    let isEditing: Bool
    let numberColumnWidth: Double
    let speakerColumnWidth: Double
    let timeColumnWidth: Double
    let speakerColorIndex: Int?
    let expandsCodingUnitsOnSelection: Bool
    let canSeekInAudio: Bool
    let onSeekInAudio: ((TranscriptSegment) -> Void)?
    let interviewID: UUID?
    @Environment(\.colorScheme) private var colorScheme

    private var isSelected: Bool { store.selectedSegmentIDs.contains(row.id) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { toggleCheckbox() } label: {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .padding(.vertical, 7)
                    .frame(width: 28)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(AppLocalization.string(isSelected ? "Satır seçimini kaldır" : "Satırı seç"))

            if isEditing {
                rowContent.padding(.vertical, 7)
            } else {
                Button(action: selectRow) {
                    rowContent
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if let speakerColorIndex {
                Rectangle().fill(SpeakerPalette.color(speakerColorIndex)).frame(width: 3)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            if let onSeekInAudio {
                Button {
                    onSeekInAudio(row)
                } label: {
                    Label("Seste Bu Satıra Git", systemImage: "waveform.path")
                }
                .disabled(!canSeekInAudio || TranscriptTimecode.seconds(from: row.start) == nil)
                Divider()
            }
            Button(isSelected ? "Satır Seçimini Kaldır" : "Satırı Seç") {
                toggleCheckbox()
            }
        }
    }

    private var rowContent: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(row.order.formatted()).font(.caption).foregroundStyle(.secondary)
                .frame(width: numberColumnWidth, alignment: .leading).padding(.top, 4)

            if isEditing {
                editor("Konuşmacı", field: .speaker, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...3).frame(width: speakerColumnWidth)
                HStack(spacing: 3) {
                    editor("00:00", field: .start).textFieldStyle(.roundedBorder).frame(width: 48)
                    Text("–").foregroundStyle(.tertiary)
                    editor("00:00", field: .end).textFieldStyle(.roundedBorder).frame(width: 48)
                }.font(.caption).monospacedDigit().frame(width: timeColumnWidth)
                editor("Transkript metni", field: .text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                    .lineLimit(2...10)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    if let speakerColorIndex {
                        Circle().fill(SpeakerPalette.color(speakerColorIndex)).frame(width: 8, height: 8)
                    }
                    Text(verbatim: row.speaker.isEmpty ? "—" : row.speaker)
                        .font(.callout).fontWeight(.medium).lineLimit(3)
                }
                .frame(width: speakerColumnWidth, alignment: .leading).padding(.top, 2)
                Text(verbatim: row.start.isEmpty ? "—" : "\(row.start)–\(row.end)")
                    .font(.callout).monospacedDigit().frame(width: timeColumnWidth, alignment: .leading).padding(.top, 2)
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: row.text.isEmpty ? AppLocalization.string("Boş satır") : row.text)
                        .font(.callout)
                        .foregroundStyle(row.text.isEmpty ? .secondary : .primary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let unit = store.codingUnit(containing: row.id) {
                        Text("\(unit.themeIDs.count)")
                            .font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.tint.opacity(0.14), in: Capsule())
                            .help(unit.themeIDs.map(store.themeName).joined(separator: ", "))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func editor(_ title: LocalizedStringKey, field: TranscriptEditableField, axis: Axis = .horizontal) -> some View {
        let key = interviewID.map { TranscriptEditKey(interviewID: $0, segmentID: row.id, field: field) }
        return TranscriptCellEditor(
            title,
            value: row[keyPath: field.keyPath],
            axis: axis,
            hasPendingChange: { key.map(store.hasPendingTranscriptEdit) ?? false },
            stageChange: { value in
                if let key { store.stageTranscriptEdit(key, value: value) }
            }
        )
    }

    private func selectRow() {
        TranscriptRowSelectionAction.perform(
            row: row,
            store: store,
            expandsCodingUnit: expandsCodingUnitsOnSelection,
            onSeekInAudio: onSeekInAudio
        )
    }

    private func toggleCheckbox() {
        store.toggleTranscriptCheckbox(segmentID: row.id)
    }

    private var rowBackground: Color {
        if isSelected { return Color.accentColor.opacity(0.14) }
        if let speakerColorIndex {
            return SpeakerPalette.color(speakerColorIndex).opacity(colorScheme == .dark ? 0.17 : 0.08)
        }
        return row.order.isMultiple(of: 2) ? Color.secondary.opacity(0.035) : Color.clear
    }
}

enum TranscriptRowSelectionAction {
    @MainActor
    static func perform(
        row: TranscriptSegment,
        store: AnalysisStore,
        expandsCodingUnit: Bool,
        onSeekInAudio: ((TranscriptSegment) -> Void)?
    ) {
        store.selectTranscriptRow(
            segmentID: row.id,
            expandingCodingUnit: expandsCodingUnit
        )
        onSeekInAudio?(row)
    }
}

private struct ResizableColumnHeader: View {
    let title: String
    @Binding var width: Double
    let range: ClosedRange<Double>
    @State private var dragOrigin: Double?
    @State private var isHovering = false

    init(_ title: String, width: Binding<Double>, range: ClosedRange<Double>) {
        self.title = title
        self._width = width
        self.range = range
    }

    var body: some View {
        Text(LocalizedStringKey(title))
            .frame(width: width, alignment: .leading)
            .overlay(alignment: .trailing) {
                ZStack {
                    Rectangle()
                        .fill(isHovering ? Color.accentColor : Color.secondary.opacity(0.28))
                        .frame(width: isHovering ? 2 : 1)
                    Color.clear.frame(width: 10)
                }
                .contentShape(Rectangle())
                .onHover { hovering in
                    isHovering = hovering
                    if hovering { NSCursor.resizeLeftRight.push() }
                    else { NSCursor.pop() }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragOrigin == nil { dragOrigin = width }
                            width = clamped((dragOrigin ?? width) + value.translation.width)
                        }
                        .onEnded { _ in dragOrigin = nil }
                )
                .help("\(AppLocalization.string(title)) · \(AppLocalization.string("Kolon genişliğini değiştir"))")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(AppLocalization.string(title)) · \(AppLocalization.string("Kolon genişliği"))")
            .accessibilityValue("\(Int(width)) punto")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: width = clamped(width + 10)
                case .decrement: width = clamped(width - 10)
                @unknown default: break
                }
            }
    }

    private func clamped(_ proposed: Double) -> Double {
        min(max(proposed, range.lowerBound), range.upperBound)
    }
}
