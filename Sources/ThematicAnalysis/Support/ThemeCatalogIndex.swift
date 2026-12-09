import Foundation

struct ThemeCatalogEntry: Identifiable {
    let theme: ThemeNode
    let pathName: String
    let searchKey: String

    var id: UUID { theme.id }
}

struct ThemeCatalogIndex {
    let roots: [ThemeNode]
    let branchIDs: Set<UUID>
    private let childrenByParentID: [UUID: [ThemeNode]]
    private let entries: [ThemeCatalogEntry]
    private let entriesByID: [UUID: ThemeCatalogEntry]

    init(themes: [ThemeNode]) {
        let themesByID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0) })
        let nameOrder = ThemeNode.precedes
        roots = themes.filter { $0.parentID == nil }.sorted(by: nameOrder)

        var grouped: [UUID: [ThemeNode]] = [:]
        for theme in themes {
            if let parentID = theme.parentID { grouped[parentID, default: []].append(theme) }
        }
        childrenByParentID = grouped.mapValues { $0.sorted(by: nameOrder) }
        branchIDs = Set(grouped.keys)

        entries = themes.map { theme in
            var names: [String] = []
            var current: ThemeNode? = theme
            var visited: Set<UUID> = []
            while let node = current, visited.insert(node.id).inserted {
                names.append(node.name)
                current = node.parentID.flatMap { themesByID[$0] }
            }
            let pathName = names.reversed().joined(separator: " › ")
            return ThemeCatalogEntry(
                theme: theme,
                pathName: pathName,
                searchKey: Self.normalized("\(theme.name) \(pathName)")
            )
        }
        .sorted { $0.pathName.localizedCaseInsensitiveCompare($1.pathName) == .orderedAscending }
        entriesByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    }

    func pathName(for id: UUID) -> String? {
        entriesByID[id]?.pathName
    }

    func children(of parentID: UUID) -> [ThemeNode] {
        childrenByParentID[parentID] ?? []
    }

    func search(_ query: String, limit: Int? = nil) -> [ThemeCatalogEntry] {
        let key = Self.normalized(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty else { return [] }
        let matches = entries.lazy.filter { $0.searchKey.contains(key) }
        if let limit { return Array(matches.prefix(limit)) }
        return Array(matches)
    }

    private static func normalized(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }
}
