import SwiftUI

struct ParticipantThemeMapView: View {
    @ObservedObject var store: AnalysisStore
    @State private var selectedInterviewID: UUID?
    @State private var selectedThemeID: UUID?
    @State private var expandedThemeIDs: Set<UUID> = []
    @State private var viewportState = ThemeMapViewportState()
    @State private var viewportResetToken = 0

    private var selectedInterview: Interview? {
        guard let selectedInterviewID else { return nil }
        return store.project.interviews.first { $0.id == selectedInterviewID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Katılımcı Haritası")
                        .font(.title2)
                        .fontWeight(.semibold)
                    Text("Bir katılımcı seçerek kodlamalarının ana tema dallarındaki dağılımını görün.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(verbatim: String(
                    format: AppLocalization.string("%d katılımcı"),
                    store.project.interviews.count
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(16)

            Divider()

            HSplitView {
                participantList
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)

                Group {
                    if let selectedInterview {
                        ParticipantThemeMapDetail(
                            store: store,
                            interview: selectedInterview,
                            themes: store.project.themes,
                            expandedThemeIDs: $expandedThemeIDs,
                            selectedThemeID: $selectedThemeID,
                            viewportState: viewportState,
                            viewportResetToken: $viewportResetToken
                        )
                    } else {
                        ContentUnavailableView(
                            "Katılımcı seçin",
                            systemImage: "person.crop.circle.badge.questionmark",
                            description: Text("Tema yoğunluklarını görmek için soldaki listeden bir katılımcı seçin.")
                        )
                    }
                }
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            guard selectedInterviewID == nil else { return }
            selectedInterviewID = store.selectedInterviewID ?? store.project.interviews.first?.id
        }
        .onChange(of: selectedInterviewID) {
            selectedThemeID = nil
            expandedThemeIDs.removeAll()
            viewportState = ThemeMapViewportState()
            viewportResetToken += 1
        }
        .inspector(isPresented: Binding(
            get: { selectedThemeID != nil && selectedInterview != nil },
            set: { if !$0 { selectedThemeID = nil } }
        )) {
            if let selectedInterview, let selectedThemeID {
                ParticipantThemeEvidenceInspector(
                    store: store,
                    interview: selectedInterview,
                    themeID: selectedThemeID,
                    close: { self.selectedThemeID = nil }
                )
                .inspectorColumnWidth(min: 300, ideal: 360, max: 460)
            }
        }
    }

    private var participantList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Katılımcılar")
                    .font(.headline)
                Spacer()
                Text(store.project.interviews.count.formatted())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()

            if store.project.interviews.isEmpty {
                ContentUnavailableView("Katılımcı bulunamadı", systemImage: "person.2.slash")
            } else {
                List(selection: $selectedInterviewID) {
                    ForEach(Array(store.project.interviews.enumerated()), id: \.element.id) { index, interview in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(ParticipantPalette.color(index))
                                .frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(participantName(interview))
                                    .fontWeight(.medium)
                                    .lineLimit(1)
                                Text(verbatim: String(
                                    format: AppLocalization.string("%d kodlama birimi"),
                                    interview.codingUnits.count
                                ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                        .tag(interview.id)
                    }
                }
                .listStyle(.sidebar)
            }
        }
    }

    private func participantName(_ interview: Interview) -> String {
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        return participant.isEmpty ? interview.name : participant
    }
}

private struct ParticipantThemeMapDetail: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var store: AnalysisStore
    let interview: Interview
    let themes: [ThemeNode]
    @Binding var expandedThemeIDs: Set<UUID>
    @Binding var selectedThemeID: UUID?
    @Bindable var viewportState: ThemeMapViewportState
    @Binding var viewportResetToken: Int
    @State private var exportError: String?

    private var participantName: String {
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        return participant.isEmpty ? interview.name : participant
    }

    private var nodes: [ParticipantThemeTreeNode] {
        ParticipantThemeMapAnalytics.visibleTreeNodes(
            for: interview,
            themes: themes,
            expandedThemeIDs: expandedThemeIDs
        )
    }

    private var rootCount: Int { nodes.filter { $0.parentID == nil }.count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(participantName).font(.headline)
                    Text(verbatim: String(
                        format: AppLocalization.string("%d kodlama birimi · %d bağlı ana tema"),
                        interview.codingUnits.count,
                        rootCount
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                ParticipantThemeMapZoomControls(viewportState: viewportState)
                Button {
                    exportMap()
                } label: {
                    Label("Dışa Aktar", systemImage: "square.and.arrow.up")
                }
                Button("Tümünü Daralt") {
                    updateBranches { expandedThemeIDs.removeAll() }
                    fitAfterLayoutUpdate()
                }
                Button("Sığdır") { viewportResetToken += 1 }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            Divider()

            if nodes.isEmpty {
                ContentUnavailableView(
                    "Tema kullanımı henüz yok.",
                    systemImage: "point.3.filled.connected.trianglepath.dotted",
                    description: Text("Bu katılımcının kodlama birimlerine tema atandığında yoğunluk haritası burada oluşur.")
                )
            } else {
                let layout = ParticipantThemeTreeLayout(nodes: nodes)
                ParticipantThemeTreeViewport(
                    participantName: participantName,
                    codingUnitCount: interview.codingUnits.count,
                    nodes: nodes,
                    layout: layout,
                    selectedThemeID: $selectedThemeID,
                    expandedThemeIDs: $expandedThemeIDs,
                    viewportState: viewportState,
                    resetToken: $viewportResetToken
                )

                Divider()

                Text("Bir dalı açmak veya kapatmak için tema düğümüne tıklayın. Haritada yalnızca bu katılımcının kodlamalarında kullanılan dallar gösterilir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .alert("Dışa aktarma başarısız", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("Tamam", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private func updateBranches(_ update: () -> Void) {
        if reduceMotion { update() }
        else { withAnimation(.spring(response: 0.34, dampingFraction: 0.86), update) }
    }

    private func fitAfterLayoutUpdate() {
        Task { @MainActor in
            await Task.yield()
            viewportResetToken += 1
        }
    }

    private func exportMap() {
        do {
            _ = try ExportService.exportParticipantThemeMapPDF(
                interview: interview,
                themes: themes
            )
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct ParticipantThemeMapZoomControls: View {
    @Bindable var viewportState: ThemeMapViewportState

    var body: some View {
        Image(systemName: "minus.magnifyingglass")
        Slider(value: $viewportState.zoom, in: 0.2...2.2, onEditingChanged: { editing in
            if !editing { viewportState.baseZoom = viewportState.zoom }
        })
        .frame(width: 112)
        Image(systemName: "plus.magnifyingglass")
        Text("\(Int(viewportState.zoom * 100))%")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(width: 42)
    }
}

private struct ParticipantThemeTreeViewport: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let participantName: String
    let codingUnitCount: Int
    let nodes: [ParticipantThemeTreeNode]
    let layout: ParticipantThemeTreeLayout
    @Binding var selectedThemeID: UUID?
    @Binding var expandedThemeIDs: Set<UUID>
    @Bindable var viewportState: ThemeMapViewportState
    @Binding var resetToken: Int

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color(nsColor: .textBackgroundColor).opacity(0.42)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedThemeID = nil }

                ParticipantThemeTreeCanvas(
                    participantName: participantName,
                    codingUnitCount: codingUnitCount,
                    nodes: nodes,
                    layout: layout,
                    selectedThemeID: selectedThemeID,
                    expandedThemeIDs: expandedThemeIDs,
                    activate: activate
                )
                .frame(width: layout.size.width, height: layout.size.height)
                .scaleEffect(viewportState.zoom, anchor: .topLeading)
                .offset(viewportState.panOffset)
                .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.84), value: expandedThemeIDs)
            }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture(viewportSize: proxy.size))
            .simultaneousGesture(magnificationGesture(viewportSize: proxy.size))
            .onAppear {
                guard !viewportState.hasInitialFit else { return }
                viewportState.fit(layoutSize: layout.size, in: proxy.size)
            }
            .onChange(of: resetToken) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.88)) {
                    viewportState.fit(layoutSize: layout.size, in: proxy.size)
                }
            }
            .onChange(of: layout.center) { oldCenter, newCenter in
                let adjustment = CGSize(
                    width: (oldCenter.x - newCenter.x) * viewportState.zoom,
                    height: (oldCenter.y - newCenter.y) * viewportState.zoom
                )
                viewportState.panOffset = CGSize(
                    width: viewportState.panOffset.width + adjustment.width,
                    height: viewportState.panOffset.height + adjustment.height
                )
                viewportState.basePanOffset = viewportState.panOffset
            }
            .onChange(of: proxy.size) { oldSize, newSize in
                viewportState.preserveCenter(from: oldSize, to: newSize)
            }
        }
    }

    private func activate(_ node: ParticipantThemeTreeNode) {
        selectedThemeID = node.themeID
        guard node.usedChildCount > 0 else { return }
        if expandedThemeIDs.contains(node.themeID) {
            let descendantIDs = ParticipantThemeTreeLayout.descendantIDs(of: node.themeID, in: nodes)
            expandedThemeIDs.subtract(descendantIDs)
            expandedThemeIDs.remove(node.themeID)
        } else {
            expandedThemeIDs.insert(node.themeID)
        }
    }

    private func dragGesture(viewportSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) {
                    viewportState.panOffset = CGSize(
                        width: viewportState.basePanOffset.width + value.translation.width,
                        height: viewportState.basePanOffset.height + value.translation.height
                    )
                }
            }
            .onEnded { value in
                let current = CGSize(
                    width: viewportState.basePanOffset.width + value.translation.width,
                    height: viewportState.basePanOffset.height + value.translation.height
                )
                viewportState.panOffset = current
                viewportState.basePanOffset = current
            }
    }

    private func magnificationGesture(viewportSize: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let newZoom = min(max(viewportState.baseZoom * value, 0.2), 2.2)
                let center = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
                let contentX = (center.x - viewportState.basePanOffset.width) / max(viewportState.baseZoom, 0.01)
                let contentY = (center.y - viewportState.basePanOffset.height) / max(viewportState.baseZoom, 0.01)
                viewportState.zoom = newZoom
                viewportState.panOffset = CGSize(
                    width: center.x - contentX * newZoom,
                    height: center.y - contentY * newZoom
                )
            }
            .onEnded { _ in
                viewportState.baseZoom = viewportState.zoom
                viewportState.basePanOffset = viewportState.panOffset
            }
    }
}

private struct ParticipantThemeTreeCanvas: View {
    let participantName: String
    let codingUnitCount: Int
    let nodes: [ParticipantThemeTreeNode]
    let layout: ParticipantThemeTreeLayout
    let selectedThemeID: UUID?
    let expandedThemeIDs: Set<UUID>
    let activate: (ParticipantThemeTreeNode) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.rootIDs, id: \.self) { rootID in
                if let position = layout.positions[rootID],
                   let node = nodes.first(where: { $0.id == rootID }) {
                    ParticipantThemeTreeConnector(from: layout.center, to: position, fromCenter: true)
                        .stroke(ThemePalette.color(node.colorIndex).opacity(0.62), lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            ForEach(layout.edges) { edge in
                if let from = layout.positions[edge.parent],
                   let to = layout.positions[edge.child],
                   let child = nodes.first(where: { $0.id == edge.child }) {
                    ParticipantThemeTreeConnector(from: from, to: to, fromCenter: false)
                        .stroke(ThemePalette.color(child.colorIndex).opacity(0.62), lineWidth: 1.7)
                        .allowsHitTesting(false)
                }
            }

            VStack(spacing: 5) {
                Image(systemName: "person.fill")
                    .foregroundStyle(.secondary)
                Text(participantName)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(verbatim: String(
                    format: AppLocalization.string("%d kodlama birimi"),
                    codingUnitCount
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(width: 150)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.secondary.opacity(0.55), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.07), radius: 5, y: 2)
            .position(layout.center)

            ForEach(nodes) { node in
                if let position = layout.positions[node.id] {
                    ParticipantThemeTreeNodeView(
                        node: node,
                        selected: selectedThemeID == node.id,
                        expanded: expandedThemeIDs.contains(node.id),
                        activate: { activate(node) }
                    )
                    .position(position)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
        }
    }
}

private struct ParticipantThemeTreeNodeView: View {
    let node: ParticipantThemeTreeNode
    let selected: Bool
    let expanded: Bool
    let activate: () -> Void

    var body: some View {
        Button(action: activate) {
            nodeContent
            .frame(width: 178)
            .frame(minHeight: 30)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                ThemePalette.color(node.colorIndex).opacity(0.11),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        ThemePalette.color(node.colorIndex),
                        lineWidth: selected ? 2.5 : (node.parentID == nil ? 1.7 : 1)
                    )
            )
            .shadow(color: .black.opacity(selected ? 0.13 : 0.04), radius: selected ? 5 : 2, y: 1)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(node.usedChildCount > 0 ? (expanded ? "Açık" : "Kapalı") : "")
    }

    private var nodeContent: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(ThemePalette.color(node.colorIndex))
                .frame(width: 7, height: 7)
            Text(node.themeName)
                .font(.callout)
                .fontWeight(node.parentID == nil ? .semibold : .regular)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(node.codingUnitCount.formatted())
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            disclosureIndicator
        }
    }

    @ViewBuilder
    private var disclosureIndicator: some View {
        if node.usedChildCount > 0 {
            Image(systemName: "chevron.right.circle.fill")
                .foregroundStyle(ThemePalette.color(node.colorIndex))
                .rotationEffect(.degrees(expanded ? 90 : 0))
        }
    }

    private var helpText: String {
        guard node.usedChildCount > 0 else {
            return AppLocalization.string("Bu katılımcının temaya bağlı alıntılarını göster")
        }
        return AppLocalization.string(expanded ? "Alt temaları daralt" : "Alt temaları aç")
    }

    private var accessibilityText: String {
        "\(node.themeName), " + String(
            format: AppLocalization.string("%d kodlama birimi"),
            node.codingUnitCount
        )
    }
}

private struct ParticipantThemeTreeConnector: Shape {
    var from: CGPoint
    var to: CGPoint
    let fromCenter: Bool

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(from.x, from.y), AnimatablePair(to.x, to.y)) }
        set {
            from = CGPoint(x: newValue.first.first, y: newValue.first.second)
            to = CGPoint(x: newValue.second.first, y: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        let goesRight = to.x > from.x
        let fromHalfWidth: CGFloat = fromCenter ? 75 : 100
        let toHalfWidth: CGFloat = 100
        let startX = from.x + (goesRight ? fromHalfWidth : -fromHalfWidth)
        let endX = to.x + (goesRight ? -toHalfWidth : toHalfWidth)
        let middleX = (startX + endX) / 2
        var path = Path()
        path.move(to: CGPoint(x: startX, y: from.y))
        path.addCurve(
            to: CGPoint(x: endX, y: to.y),
            control1: CGPoint(x: middleX, y: from.y),
            control2: CGPoint(x: middleX, y: to.y)
        )
        return path
    }
}

private struct ParticipantThemeTreeLayout {
    struct Edge: Identifiable {
        let parent: UUID
        let child: UUID
        var id: UUID { child }
    }

    var positions: [UUID: CGPoint] = [:]
    var edges: [Edge] = []
    var rootIDs: [UUID] = []
    var center: CGPoint = .zero
    var size = CGSize(width: 900, height: 600)

    init(nodes: [ParticipantThemeTreeNode]) {
        let grouped = Dictionary(grouping: nodes, by: \.parentID)
        let roots = (grouped[nil] ?? []).sorted {
            $0.themeName.localizedCaseInsensitiveCompare($1.themeName) == .orderedAscending
        }
        rootIDs = roots.map(\.id)
        let leftRoots = roots.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }
        let rightRoots = roots.enumerated().compactMap { !$0.offset.isMultiple(of: 2) ? $0.element : nil }

        func maximumDepth(_ node: ParticipantThemeTreeNode, depth: Int = 0) -> Int {
            let children = grouped[node.id] ?? []
            return children.map { maximumDepth($0, depth: depth + 1) }.max() ?? depth
        }

        let leftDepth = leftRoots.map { maximumDepth($0) }.max() ?? 0
        let rightDepth = rightRoots.map { maximumDepth($0) }.max() ?? 0
        let centerX = CGFloat(leftDepth) * 235 + 345
        let rowHeight: CGFloat = 64
        var leftIDs: [UUID] = []
        var rightIDs: [UUID] = []

        func place(
            _ node: ParticipantThemeTreeNode,
            depth: Int,
            direction: CGFloat,
            row: inout Int,
            sideIDs: inout [UUID]
        ) -> CGFloat {
            sideIDs.append(node.id)
            let children = (grouped[node.id] ?? []).sorted {
                $0.themeName.localizedCaseInsensitiveCompare($1.themeName) == .orderedAscending
            }
            let centerRow: CGFloat
            if children.isEmpty {
                centerRow = CGFloat(row)
                row += 1
            } else {
                var childRows: [CGFloat] = []
                for child in children {
                    edges.append(Edge(parent: node.id, child: child.id))
                    childRows.append(place(
                        child,
                        depth: depth + 1,
                        direction: direction,
                        row: &row,
                        sideIDs: &sideIDs
                    ))
                }
                centerRow = ((childRows.first ?? 0) + (childRows.last ?? 0)) / 2
            }
            let x = direction < 0
                ? centerX - 205 - CGFloat(depth) * 235
                : centerX + 205 + CGFloat(depth) * 235
            positions[node.id] = CGPoint(x: x, y: centerRow * rowHeight + 48)
            return centerRow
        }

        var leftRows = 0
        var rightRows = 0
        for root in leftRoots {
            _ = place(root, depth: 0, direction: -1, row: &leftRows, sideIDs: &leftIDs)
        }
        for root in rightRoots {
            _ = place(root, depth: 0, direction: 1, row: &rightRows, sideIDs: &rightIDs)
        }

        let totalRows = max(leftRows, rightRows, 1)
        let leftShift = CGFloat(totalRows - leftRows) * rowHeight / 2
        let rightShift = CGFloat(totalRows - rightRows) * rowHeight / 2
        for id in leftIDs { positions[id]?.y += leftShift }
        for id in rightIDs { positions[id]?.y += rightShift }

        let rightEdge = centerX + 205 + CGFloat(rightDepth) * 235 + 130
        size = CGSize(
            width: max(rightEdge, centerX + 330),
            height: max(CGFloat(totalRows) * rowHeight + 96, 360)
        )
        center = CGPoint(x: centerX, y: size.height / 2)
    }

    static func descendantIDs(
        of themeID: UUID,
        in nodes: [ParticipantThemeTreeNode]
    ) -> Set<UUID> {
        let grouped = Dictionary(grouping: nodes, by: \.parentID)
        var result: Set<UUID> = []
        func collect(_ parentID: UUID) {
            for child in grouped[parentID] ?? [] where result.insert(child.id).inserted {
                collect(child.id)
            }
        }
        collect(themeID)
        return result
    }
}

private struct ParticipantThemeEvidenceInspector: View {
    @ObservedObject var store: AnalysisStore
    let interview: Interview
    let themeID: UUID
    let close: () -> Void

    private var participantName: String {
        let participant = interview.participant.trimmingCharacters(in: .whitespacesAndNewlines)
        return participant.isEmpty ? interview.name : participant
    }

    private var evidence: [ParticipantThemeEvidence] {
        interview.codingUnits.compactMap { unit in
            guard unit.themeIDs.contains(where: { store.theme($0, isDescendantOf: themeID) }) else { return nil }
            let segments = interview.segments
                .filter { unit.segmentIDs.contains($0.id) }
                .sorted { $0.order < $1.order }
            return ParticipantThemeEvidence(
                id: unit.id,
                time: segments.first?.start ?? "",
                text: segments.map(\.text).joined(separator: " "),
                assignedThemePaths: unit.themeIDs
                    .filter { store.theme($0, isDescendantOf: themeID) }
                    .map(store.themePathName)
                    .sorted()
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.themeName(themeID))
                        .font(.title3)
                        .fontWeight(.semibold)
                    Text(store.themePathName(for: themeID))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Text(participantName)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help("Tema ayrıntılarını kapat")
            }
            .padding(16)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Bağlı alıntılar", systemImage: "text.quote")
                            .font(.callout)
                            .fontWeight(.semibold)
                        Spacer()
                        Text(evidence.count.formatted())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if evidence.isEmpty {
                        Text("Bağlı alıntı yok")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                    } else {
                        ForEach(evidence) { item in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text(item.time)
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                Text(item.text)
                                    .textSelection(.enabled)
                                ForEach(item.assignedThemePaths, id: \.self) { path in
                                    Text(path)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding(12)
            }
        }
    }
}

private struct ParticipantThemeEvidence: Identifiable {
    let id: UUID
    let time: String
    let text: String
    let assignedThemePaths: [String]
}
