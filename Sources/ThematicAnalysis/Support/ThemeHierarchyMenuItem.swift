import SwiftUI

struct ThemeHierarchyMenuItem: View {
    let node: ThemeNode
    @ObservedObject var store: AnalysisStore
    let choose: (UUID) -> Void

    var body: some View {
        let children = store.children(of: node.id)
        if children.isEmpty {
            Button(node.name) { choose(node.id) }
        } else {
            Menu(node.name) {
                Button("Bu temayı seç") { choose(node.id) }
                Divider()
                ForEach(children) { child in
                    ThemeHierarchyMenuItem(node: child, store: store, choose: choose)
                }
            }
        }
    }
}

struct ThemeHierarchyPickerButton: View {
    @ObservedObject var store: AnalysisStore
    let title: String
    var prominent = true
    var keepsPresentedAfterSelection = false
    var selectedThemeIDs: Set<UUID> = []
    var browserTitle = AppLocalization.string("Tema Seç")
    let choose: (UUID) -> Void
    @State private var isPresented = false

    var body: some View {
        Group {
            if prominent {
                pickerButton.buttonStyle(.borderedProminent)
            } else {
                pickerButton.buttonStyle(.bordered)
            }
        }
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            ThemeHierarchyBrowser(store: store, title: browserTitle, selectedThemeIDs: selectedThemeIDs) { id in
                choose(id)
                if !keepsPresentedAfterSelection { isPresented = false }
            }
            .frame(minWidth: 440, idealWidth: 500, minHeight: 520, idealHeight: 620)
        }
        .accessibilityHint("Tüm tema hiyerarşisini açar")
    }

    private var pickerButton: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label(title, systemImage: "list.bullet.indent")
                .lineLimit(1)
        }
    }
}

private struct ThemeHierarchyBrowser: View {
    @ObservedObject var store: AnalysisStore
    let title: String
    let selectedThemeIDs: Set<UUID>
    let choose: (UUID) -> Void
    @State private var query = ""
    @State private var expandedThemeIDs: Set<UUID> = []
    @State private var catalog = ThemeCatalogIndex(themes: [])

    private var searchResults: [ThemeCatalogEntry] { catalog.search(query) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.headline)
                    Text(store.project.themes.count.formatted()) + Text(" tema · tüm hiyerarşi")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Tümünü Aç") { withAnimation(.easeInOut(duration: 0.2)) { expandedThemeIDs = catalog.branchIDs } }
                    .disabled(expandedThemeIDs == catalog.branchIDs)
                Button("Daralt") { withAnimation(.easeInOut(duration: 0.2)) { expandedThemeIDs.removeAll() } }
                    .disabled(expandedThemeIDs.isEmpty)
            }
            .padding(14)

            TextField("Tema adında veya yolunda ara", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 14).padding(.bottom, 10)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ForEach(catalog.roots) { root in
                            ThemeHierarchyBrowserRow(
                                node: root,
                                depth: 0,
                                catalog: catalog,
                                selectedThemeIDs: selectedThemeIDs,
                                expandedThemeIDs: $expandedThemeIDs,
                                choose: choose
                            )
                        }
                    } else if searchResults.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .frame(maxWidth: .infinity).padding(.top, 50)
                    } else {
                        ForEach(searchResults) { entry in
                            Button { choose(entry.id) } label: {
                                HStack(spacing: 8) {
                                    Circle().fill(ThemePalette.color(entry.theme.colorIndex)).frame(width: 7, height: 7)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.theme.name).fontWeight(.medium)
                                        Text(entry.pathName)
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    Spacer()
                                    if selectedThemeIDs.contains(entry.id) {
                                        Image(systemName: "checkmark").foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)
                            .disabled(selectedThemeIDs.contains(entry.id))
                        }
                    }
                }
                .padding(8)
            }
        }
        .onAppear {
            expandedThemeIDs.removeAll()
            catalog = ThemeCatalogIndex(themes: store.project.themes)
        }
        .onChange(of: store.project.themes) {
            catalog = ThemeCatalogIndex(themes: store.project.themes)
        }
    }
}

private struct ThemeHierarchyBrowserRow: View {
    let node: ThemeNode
    let depth: Int
    let catalog: ThemeCatalogIndex
    let selectedThemeIDs: Set<UUID>
    @Binding var expandedThemeIDs: Set<UUID>
    let choose: (UUID) -> Void

    private var children: [ThemeNode] { catalog.children(of: node.id) }
    private var isExpanded: Bool { expandedThemeIDs.contains(node.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if children.isEmpty {
                    Color.clear.frame(width: 22, height: 22)
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if isExpanded { expandedThemeIDs.remove(node.id) }
                            else { expandedThemeIDs.insert(node.id) }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption).fontWeight(.semibold)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLocalization.string(isExpanded ? "Alt temaları daralt" : "Alt temaları aç"))
                }

                Button { choose(node.id) } label: {
                    HStack(spacing: 7) {
                        Circle().fill(ThemePalette.color(node.colorIndex)).frame(width: 7, height: 7)
                        Text(node.name)
                            .font(depth == 0 ? .callout.weight(.semibold) : .callout)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if !children.isEmpty {
                            Text("\(children.count)").font(.caption2).foregroundStyle(.tertiary)
                        }
                        if selectedThemeIDs.contains(node.id) {
                            Image(systemName: "checkmark").foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selectedThemeIDs.contains(node.id))
            }
            .padding(.leading, CGFloat(depth) * 15)
            .padding(.horizontal, 5).padding(.vertical, 3)

            if isExpanded {
                ForEach(children) { child in
                    ThemeHierarchyBrowserRow(
                        node: child,
                        depth: depth + 1,
                        catalog: catalog,
                        selectedThemeIDs: selectedThemeIDs,
                        expandedThemeIDs: $expandedThemeIDs,
                        choose: choose
                    )
                }
                .transition(.opacity)
            }
        }
    }
}
