import Foundation

struct ParticipantThemeConcentration: Identifiable, Equatable {
    let themeID: UUID
    let themeName: String
    let colorIndex: Int
    let codingUnitCount: Int
    let totalCodingUnitCount: Int

    var id: UUID { themeID }
    var fraction: Double {
        guard totalCodingUnitCount > 0 else { return 0 }
        return Double(codingUnitCount) / Double(totalCodingUnitCount)
    }
}

struct ParticipantThemeTreeNode: Identifiable, Equatable {
    let themeID: UUID
    let themeName: String
    let parentID: UUID?
    let colorIndex: Int
    let codingUnitCount: Int
    let usedChildCount: Int

    var id: UUID { themeID }
}

enum ParticipantThemeMapAnalytics {
    static func codingUnitCounts(
        for interview: Interview,
        themes: [ThemeNode]
    ) -> [UUID: Int] {
        let themesByID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0) })
        var counts: [UUID: Int] = [:]

        for unit in interview.codingUnits {
            var relatedThemeIDs: Set<UUID> = []
            for assignedThemeID in unit.themeIDs {
                var currentID: UUID? = assignedThemeID
                var visited: Set<UUID> = []
                while let id = currentID,
                      let theme = themesByID[id],
                      visited.insert(id).inserted {
                    relatedThemeIDs.insert(id)
                    currentID = theme.parentID
                }
            }
            for themeID in relatedThemeIDs {
                counts[themeID, default: 0] += 1
            }
        }
        return counts
    }

    static func visibleTreeNodes(
        for interview: Interview,
        themes: [ThemeNode],
        expandedThemeIDs: Set<UUID>
    ) -> [ParticipantThemeTreeNode] {
        let counts = codingUnitCounts(for: interview, themes: themes)
        let grouped = Dictionary(grouping: themes, by: \.parentID)
        let sortedRoots = (grouped[nil] ?? [])
            .filter { counts[$0.id, default: 0] > 0 }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        var result: [ParticipantThemeTreeNode] = []
        var visited: Set<UUID> = []

        func append(_ theme: ThemeNode) {
            guard visited.insert(theme.id).inserted else { return }
            let usedChildren = (grouped[theme.id] ?? [])
                .filter { counts[$0.id, default: 0] > 0 }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            result.append(ParticipantThemeTreeNode(
                themeID: theme.id,
                themeName: theme.name,
                parentID: theme.parentID,
                colorIndex: theme.colorIndex,
                codingUnitCount: counts[theme.id, default: 0],
                usedChildCount: usedChildren.count
            ))
            guard expandedThemeIDs.contains(theme.id) else { return }
            for child in usedChildren { append(child) }
        }

        for root in sortedRoots { append(root) }
        return result
    }

    static func concentrations(
        for interview: Interview,
        themes: [ThemeNode]
    ) -> [ParticipantThemeConcentration] {
        let themesByID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0) })
        var rootCache: [UUID: UUID] = [:]

        func rootID(for themeID: UUID) -> UUID? {
            if let cached = rootCache[themeID] { return cached }
            guard var current = themesByID[themeID] else { return nil }
            var visited: Set<UUID> = [current.id]

            while let parentID = current.parentID,
                  let parent = themesByID[parentID],
                  visited.insert(parent.id).inserted {
                current = parent
            }
            rootCache[themeID] = current.id
            return current.id
        }

        var counts: [UUID: Int] = [:]
        for unit in interview.codingUnits {
            let roots = Set(unit.themeIDs.compactMap(rootID(for:)))
            for root in roots { counts[root, default: 0] += 1 }
        }

        return counts.compactMap { themeID, count in
            guard let theme = themesByID[themeID] else { return nil }
            return ParticipantThemeConcentration(
                themeID: themeID,
                themeName: theme.name,
                colorIndex: theme.colorIndex,
                codingUnitCount: count,
                totalCodingUnitCount: interview.codingUnits.count
            )
        }
        .sorted {
            if $0.codingUnitCount != $1.codingUnitCount {
                return $0.codingUnitCount > $1.codingUnitCount
            }
            return $0.themeName.localizedCaseInsensitiveCompare($1.themeName) == .orderedAscending
        }
    }

    static func childConcentrations(
        for interview: Interview,
        parentThemeID: UUID,
        themes: [ThemeNode]
    ) -> [ParticipantThemeConcentration] {
        let themesByID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0) })
        let children = themes.filter { $0.parentID == parentThemeID }

        func isDescendant(_ themeID: UUID, of ancestorID: UUID) -> Bool {
            var currentID: UUID? = themeID
            var visited: Set<UUID> = []
            while let id = currentID, visited.insert(id).inserted {
                if id == ancestorID { return true }
                currentID = themesByID[id]?.parentID
            }
            return false
        }

        let unitsInParent = interview.codingUnits.filter { unit in
            unit.themeIDs.contains { isDescendant($0, of: parentThemeID) }
        }

        return children.map { child in
            let count = unitsInParent.reduce(into: 0) { partialResult, unit in
                if unit.themeIDs.contains(where: { isDescendant($0, of: child.id) }) {
                    partialResult += 1
                }
            }
            return ParticipantThemeConcentration(
                themeID: child.id,
                themeName: child.name,
                colorIndex: child.colorIndex,
                codingUnitCount: count,
                totalCodingUnitCount: unitsInParent.count
            )
        }
        .sorted {
            if $0.codingUnitCount != $1.codingUnitCount {
                return $0.codingUnitCount > $1.codingUnitCount
            }
            return $0.themeName.localizedCaseInsensitiveCompare($1.themeName) == .orderedAscending
        }
    }

    static func usedChildConcentrations(
        for interview: Interview,
        parentThemeID: UUID,
        themes: [ThemeNode]
    ) -> [ParticipantThemeConcentration] {
        childConcentrations(
            for: interview,
            parentThemeID: parentThemeID,
            themes: themes
        )
        .filter { $0.codingUnitCount > 0 }
    }

    static func codingUnitCount(
        for interview: Interview,
        themeID: UUID,
        themes: [ThemeNode]
    ) -> Int {
        let themesByID = Dictionary(uniqueKeysWithValues: themes.map { ($0.id, $0) })

        func isDescendant(_ candidateID: UUID, of ancestorID: UUID) -> Bool {
            var currentID: UUID? = candidateID
            var visited: Set<UUID> = []
            while let id = currentID, visited.insert(id).inserted {
                if id == ancestorID { return true }
                currentID = themesByID[id]?.parentID
            }
            return false
        }

        return interview.codingUnits.reduce(into: 0) { count, unit in
            if unit.themeIDs.contains(where: { isDescendant($0, of: themeID) }) {
                count += 1
            }
        }
    }
}
