import SwiftUI
import UniformTypeIdentifiers

struct AppRootView: View {
    @ObservedObject var library: ProjectLibraryStore

    var body: some View {
        Group {
            if let store = library.activeProjectStore {
                ContentView(store: store, onShowProjects: library.closeProject)
                    .id(library.activeProjectID)
            } else {
                ProjectWelcomeView(library: library)
            }
        }
        .sheet(isPresented: $library.isCreatingProject) {
            NewProjectView(library: library)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            library.activeProjectStore?.persist()
        }
    }
}

private struct ProjectWelcomeView: View {
    @ObservedObject var library: ProjectLibraryStore
    @AppStorage(AppLocalization.languageKey) private var appLanguage = AppLanguage.english.rawValue
    @State private var showImporter = false

    private var selectedLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguage) ?? .english
    }

    private func localized(_ source: String) -> String {
        AppLocalization.string(source, language: selectedLanguage)
    }

    var body: some View {
        HStack(spacing: 0) {
            welcomePanel
                .frame(width: 344)
                .background(.regularMaterial)

            Divider()

            projectLibrary
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.zip, .json],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case let .success(urls):
                Task {
                    for url in urls { await library.importProject(from: url) }
                }
            case let .failure(error):
                library.lastMessage = error.localizedDescription
            }
        }
    }

    private var welcomePanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                Image("BrandMark", bundle: .module)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 78, height: 78)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 7) {
                    Text(verbatim: localized("Tematik Analiz"))
                        .font(.system(size: 29, weight: .semibold))
                    Text(verbatim: localized("Görüşmeleri düzenleyin, kodlayın ve temalar arasındaki ilişkileri keşfedin."))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                }
            }

            VStack(spacing: 10) {
                Button {
                    library.isCreatingProject = true
                } label: {
                    Label {
                        Text(verbatim: localized("Yeni Proje"))
                    } icon: {
                        Image(systemName: "plus")
                    }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut("n", modifiers: .command)

                Button {
                    showImporter = true
                } label: {
                    Label {
                        Text(verbatim: localized("Proje Yedeği Aç…"))
                    } icon: {
                        Image(systemName: "folder")
                    }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding(.top, 34)

            Spacer(minLength: 32)

            SettingsLink {
                Label {
                    Text(verbatim: localized("Ayarlar"))
                } icon: {
                    Image(systemName: "gearshape")
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.vertical, 7)
        }
        .padding(.horizontal, 32)
        .padding(.top, 52)
        .padding(.bottom, 24)
    }

    private var projectLibrary: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: localized("Projeler"))
                        .font(.system(size: 27, weight: .semibold))
                    Spacer()
                    Text(verbatim: localized("\(library.projects.count) proje"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: localized("Son çalışmalarınız"))
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 24)

            if library.sortedProjects.isEmpty {
                emptyProjectLibrary
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(library.sortedProjects) { project in
                            ProjectLibraryRow(project: project, language: selectedLanguage) {
                                library.openProject(project)
                            }
                        }
                    }
                    .padding(1)
                }
            }

        }
        .frame(maxWidth: 900, maxHeight: .infinity)
        .padding(.horizontal, 42)
        .padding(.top, 48)
        .padding(.bottom, 22)
    }

    private var emptyProjectLibrary: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 52)

            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.accentColor.opacity(0.10))
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.tint)
                }
                .frame(width: 68, height: 68)
                .accessibilityHidden(true)

                VStack(spacing: 7) {
                    Text(verbatim: localized("Henüz proje yok"))
                        .font(.title2.weight(.semibold))
                    Text(verbatim: localized("Yeni bir çalışma başlatın veya daha önce oluşturduğunuz proje yedeğini açın."))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    Button {
                        library.isCreatingProject = true
                    } label: {
                        Label {
                            Text(verbatim: localized("Yeni Proje"))
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        showImporter = true
                    } label: {
                        Label {
                            Text(verbatim: localized("Yedekten Aç…"))
                        } icon: {
                            Image(systemName: "folder")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }

                Label {
                    Text(verbatim: localized("Projeleriniz bu Mac’te yerel olarak saklanır."))
                } icon: {
                    Image(systemName: "lock.shield")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 44)
            .padding(.vertical, 38)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
            }

            Spacer(minLength: 72)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ProjectLibraryRow: View {
    let project: ProjectLibraryItem
    let language: AppLanguage
    let action: () -> Void
    @State private var isHovered = false

    private func localized(_ source: String) -> String {
        AppLocalization.string(source, language: language)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 15) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(.tint.opacity(0.11))
                    Image(systemName: "doc.text")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.tint)
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Group {
                        Text(verbatim: localized(
                            "\((project.participantCount ?? 0).formatted()) katılımcı · \((project.codingUnitCount ?? 0).formatted()) kodlama"
                        ))
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 24)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(verbatim: localized("Son düzenleme"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(project.updatedAt, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.075) : Color(nsColor: .controlBackgroundColor))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isHovered ? Color.accentColor.opacity(0.28) : Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct NewProjectView: View {
    @ObservedObject var library: ProjectLibraryStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppLocalization.languageKey) private var appLanguage = AppLanguage.english.rawValue
    @State private var name = ""

    private var selectedLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguage) ?? .english
    }

    private func localized(_ source: String) -> String {
        AppLocalization.string(source, language: selectedLanguage)
    }

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: localized("Yeni Tematik Analiz Projesi"))
                    .font(.title2)
                    .fontWeight(.semibold)
                Text(verbatim: localized("Katılımcılar, transkriptler, temalar ve kodlamalar bu projede birlikte saklanır."))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: localized("Proje adı"))
                    .font(.callout)
                    .fontWeight(.medium)
                TextField(localized("Örn. Yapay Zekâ Görüşmeleri"), text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Button(localized("Vazgeç")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(localized("Proje Oluştur")) {
                    if library.createProject(named: name) { dismiss() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canCreate)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}
