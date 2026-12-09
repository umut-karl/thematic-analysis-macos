import SwiftUI

struct ThemeMoveSheet: View {
    @ObservedObject var store: AnalysisStore
    let theme: ThemeNode
    let move: (UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var destinationID: UUID?

    private var destinations: [ThemeNode] {
        store.project.themes.filter {
            !store.theme($0.id, isDescendantOf: theme.id)
                && (query.isEmpty || store.themePathName(for: $0.id).localizedCaseInsensitiveContains(query))
        }.sorted {
            store.themePathName(for: $0.id).localizedCaseInsensitiveCompare(store.themePathName(for: $1.id)) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Temayı Taşı").font(.title2.weight(.semibold))
            Text(verbatim: store.themePathName(for: theme.id)).foregroundStyle(.secondary)
            Text("Alt temalar ve kodlama bağlantıları birlikte taşınır.")
            TextField("Tema adında veya yolunda ara", text: $query)
                .textFieldStyle(.roundedBorder)
            List {
                destinationRow(title: AppLocalization.string("Ana Tema Düzeyi"), id: nil)
                ForEach(destinations) { node in
                    destinationRow(title: store.themePathName(for: node.id), id: node.id)
                }
            }
            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Taşı") { move(destinationID) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(destinationID == theme.parentID)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .onAppear { destinationID = theme.parentID }
    }

    private func destinationRow(title: String, id: UUID?) -> some View {
        Button { destinationID = id } label: {
            HStack {
                Text(verbatim: title).frame(maxWidth: .infinity, alignment: .leading)
                if destinationID == id { Image(systemName: "checkmark") }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .accessibilityAddTraits(destinationID == id ? .isSelected : [])
    }
}
