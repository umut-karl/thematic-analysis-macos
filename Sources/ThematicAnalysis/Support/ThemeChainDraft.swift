import SwiftUI

struct ThemeChainDraft {
    struct Level: Identifiable {
        let id = UUID()
        var name = ""
    }

    private(set) var levels = [Level()]

    var completedNames: [String] {
        levels.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    mutating func appendLevel() {
        guard let last = levels.indices.last else { return }
        let clean = levels[last].name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        levels[last].name = clean
        levels.append(Level())
    }

    func name(for id: UUID) -> String {
        levels.first(where: { $0.id == id })?.name ?? ""
    }

    mutating func setName(_ name: String, for id: UUID) {
        guard let index = levels.firstIndex(where: { $0.id == id }) else { return }
        levels[index].name = name
    }
}

extension Binding where Value == ThemeChainDraft {
    func nameBinding(for id: UUID) -> Binding<String> {
        // AppKit can finish editing after SwiftUI has removed a field. Resolve
        // its identity on every callback; a reset must not target a new draft.
        Binding<String>(
            get: { wrappedValue.name(for: id) },
            set: { wrappedValue.setName($0, for: id) }
        )
    }
}
