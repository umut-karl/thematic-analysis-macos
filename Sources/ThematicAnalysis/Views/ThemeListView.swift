import SwiftUI

struct ThemeListView: View {
    @ObservedObject var store: AnalysisStore
    @State private var query = ""
    @State private var selectedThemeID: UUID?
    @State private var expandedThemeIDs: Set<UUID> = []
    @State private var catalog = ThemeCatalogIndex(themes: [])
    @State private var isAddingTheme = false
    @State private var addParentID: UUID?
    @State private var newThemeName = ""
    @State private var pendingDeleteID: UUID?
    @State private var pendingRenameID: UUID?
    @State private var renamedThemeName = ""
    @State private var movingTheme: ThemeNode?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            themeContent
        }
        .onAppear { rebuildCatalog() }
        .onChange(of: store.project.themes) { rebuildCatalog() }
        .alert(addAlertTitle, isPresented: $isAddingTheme) {
            TextField("Tema adı", text: $newThemeName)
            Button("Vazgeç", role: .cancel) { resetAddTheme() }
            Button("Ekle") { addTheme() }
                .disabled(newThemeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            if let addParentID {
                Text(String(
                    format: AppLocalization.string("Yeni tema “%@” temasının altına eklenecek."),
                    store.themePathName(for: addParentID)
                ))
            } else {
                Text(AppLocalization.string("Yeni bir ana tema oluşturulacak."))
            }
        }
        .alert("Temayı Yeniden Adlandır", isPresented: Binding(
            get: { pendingRenameID != nil },
            set: { if !$0 { pendingRenameID = nil } }
        )) {
            TextField("Tema adı", text: $renamedThemeName)
            Button("Vazgeç", role: .cancel) { pendingRenameID = nil }
            Button("Kaydet") {
                if let id = pendingRenameID { store.renameTheme(id, name: renamedThemeName) }
                pendingRenameID = nil
            }
            .disabled(renamedThemeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .sheet(item: $movingTheme) { theme in
            ThemeMoveSheet(store: store, theme: theme) { parentID in
                if store.moveTheme(theme.id, toParent: parentID) {
                    selectedThemeID = theme.id
                    if let parentID { expandedThemeIDs.insert(parentID) }
                    query = ""
                    movingTheme = nil
                }
            }
        }
        .alert("Tema silinsin mi?", isPresented: deleteAlertBinding) {
            Button("Vazgeç", role: .cancel) { pendingDeleteID = nil }
            Button("Temayı Sil", role: .destructive) { confirmDelete() }
        } message: {
            Text(deleteAlertMessage)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Temalar").font(.title2.weight(.semibold))
                    Text(store.project.themes.count.formatted()) + Text(" tema · tüm hiyerarşi")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Tümünü Aç") {
                    withAnimation(.easeInOut(duration: 0.2)) { expandedThemeIDs = catalog.branchIDs }
                }
                .disabled(expandedThemeIDs == catalog.branchIDs || !trimmedQuery.isEmpty)
                Button("Daralt") {
                    withAnimation(.easeInOut(duration: 0.2)) { expandedThemeIDs.removeAll() }
                }
                .disabled(expandedThemeIDs.isEmpty || !trimmedQuery.isEmpty)
                Menu {
                    Button("Yeni Ana Tema") { beginAddingTheme(parentID: nil) }
                    Button("Seçili Temaya Alt Tema Ekle") { beginAddingTheme(parentID: selectedThemeID) }
                        .disabled(selectedThemeID == nil)
                } label: {
                    Label("Yeni Tema", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Menu {
                    if let id = selectedThemeID { rowMenu(for: id) }
                } label: {
                    Label("Tema İşlemleri", systemImage: "ellipsis.circle")
                }
                .disabled(selectedThemeID == nil)
                .fixedSize()

            }

            TextField("Tema adında veya yolunda ara", text: $query)
                .textFieldStyle(.roundedBorder)
        }
        .padding(18)
    }

    @ViewBuilder
    private var themeContent: some View {
        if store.project.themes.isEmpty {
            ContentUnavailableView("Henüz tema yok", systemImage: "tag", description: Text("Yeni Tema menüsünden ilk temanızı ekleyebilirsiniz."))
        } else if !trimmedQuery.isEmpty && searchResults.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if trimmedQuery.isEmpty {
                        ForEach(catalog.roots) { theme in
                            ThemeListRow(
                                theme: theme,
                                depth: 0,
                                catalog: catalog,
                                selectedThemeID: $selectedThemeID,
                                expandedThemeIDs: $expandedThemeIDs,
                                actions: { rowMenu(for: $0) }
                            )
                        }
                    } else {
                        ForEach(searchResults) { entry in
                            Button {
                                selectedThemeID = entry.id
                            } label: {
                                HStack(spacing: 10) {
                                    Circle().fill(ThemePalette.color(entry.theme.colorIndex)).frame(width: 8, height: 8)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.theme.name).fontWeight(.medium)
                                        Text(entry.pathName).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .contentShape(Rectangle())
                                .background(selectionBackground(for: entry.id), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .contextMenu { rowMenu(for: entry.id) }
                        }
                    }
                }
                .padding(10)
            }
        }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searchResults: [ThemeCatalogEntry] { catalog.search(trimmedQuery) }

    private var addAlertTitle: String {
        addParentID == nil ? AppLocalization.string("Yeni Ana Tema") : AppLocalization.string("Yeni Alt Tema")
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(get: { pendingDeleteID != nil }, set: { if !$0 { pendingDeleteID = nil } })
    }

    private var deleteAlertMessage: String {
        guard let id = pendingDeleteID else { return "" }
        let impact = store.themeDeletionImpact(for: id)
        let path = store.themePathName(for: id)
        if impact.themeCount > 1 && impact.assignmentCount > 0 {
            return String(
                format: AppLocalization.string("“%@” ile birlikte %d alt tema ve %d kodlama ataması silinecek. Bu işlem geri alınamaz."),
                path,
                impact.themeCount - 1,
                impact.assignmentCount
            )
        }
        if impact.themeCount > 1 {
            return String(
                format: AppLocalization.string("“%@” ile birlikte %d alt tema silinecek. Bu işlem geri alınamaz."),
                path,
                impact.themeCount - 1
            )
        }
        if impact.assignmentCount > 0 {
            return String(
                format: AppLocalization.string("“%@” teması ve %d kodlama ataması silinecek. Bu işlem geri alınamaz."),
                path,
                impact.assignmentCount
            )
        }
        return String(
            format: AppLocalization.string("“%@” teması silinecek. Bu işlem geri alınamaz."),
            path
        )
    }

    private func selectionBackground(for id: UUID) -> Color {
        selectedThemeID == id ? Color.secondary.opacity(0.14) : Color.clear
    }

    @ViewBuilder
    private func rowMenu(for id: UUID) -> some View {
        Button("Temayı Yeniden Adlandır") {
            renamedThemeName = store.themeName(id)
            pendingRenameID = id
        }
        Button("Temayı Taşı…") {
            movingTheme = store.project.themes.first(where: { $0.id == id })
        }
        if let node = store.project.themes.first(where: { $0.id == id }) {
            let siblings = store.children(of: node.parentID)
            Button("Yukarı Taşı") { store.reorderTheme(id, offset: -1) }
                .disabled(siblings.first?.id == id)
            Button("Aşağı Taşı") { store.reorderTheme(id, offset: 1) }
                .disabled(siblings.last?.id == id)
        }
        Divider()
        Button("Alt Tema Ekle") { beginAddingTheme(parentID: id) }
        Divider()
        Button("Temayı Sil", role: .destructive) { pendingDeleteID = id }
    }

    private func rebuildCatalog() {
        catalog = ThemeCatalogIndex(themes: store.project.themes)
        if let selectedThemeID, !store.project.themes.contains(where: { $0.id == selectedThemeID }) {
            self.selectedThemeID = nil
        }
    }

    private func beginAddingTheme(parentID: UUID?) {
        addParentID = parentID
        newThemeName = ""
        isAddingTheme = true
    }

    private func resetAddTheme() {
        isAddingTheme = false
        addParentID = nil
        newThemeName = ""
    }

    private func addTheme() {
        let parentID = addParentID
        guard let id = store.addTheme(name: newThemeName, parentID: parentID) else { return }
        selectedThemeID = id
        if let parentID { expandedThemeIDs.insert(parentID) }
        resetAddTheme()
    }

    private func confirmDelete() {
        guard let id = pendingDeleteID else { return }
        pendingDeleteID = nil
        _ = store.deleteTheme(id)
        if selectedThemeID == id { selectedThemeID = nil }
    }
}

private struct ThemeListRow<Actions: View>: View {
    let theme: ThemeNode
    let depth: Int
    let catalog: ThemeCatalogIndex
    @Binding var selectedThemeID: UUID?
    @Binding var expandedThemeIDs: Set<UUID>
    let actions: (UUID) -> Actions

    private var children: [ThemeNode] { catalog.children(of: theme.id) }
    private var isExpanded: Bool { expandedThemeIDs.contains(theme.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if children.isEmpty {
                    Color.clear.frame(width: 24, height: 24)
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if isExpanded { expandedThemeIDs.remove(theme.id) }
                            else { expandedThemeIDs.insert(theme.id) }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    selectedThemeID = theme.id
                } label: {
                    HStack(spacing: 10) {
                        Circle().fill(ThemePalette.color(theme.colorIndex)).frame(width: 8, height: 8)
                        Text(theme.name)
                            .font(depth == 0 ? .body.weight(.semibold) : .body)
                            .lineLimit(2)
                        Spacer()
                        if !children.isEmpty {
                            Text(children.count.formatted()).font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .contentShape(Rectangle())
                    .background(selectedThemeID == theme.id ? Color.secondary.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .contextMenu { actions(theme.id) }

                Menu { actions(theme.id) } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Tema İşlemleri")
            }
            .padding(.leading, CGFloat(depth) * 18)

            if isExpanded {
                ForEach(children) { child in
                    ThemeListRow(
                        theme: child,
                        depth: depth + 1,
                        catalog: catalog,
                        selectedThemeID: $selectedThemeID,
                        expandedThemeIDs: $expandedThemeIDs,
                        actions: actions
                    )
                }
                .transition(.opacity)
            }
        }
    }
}
