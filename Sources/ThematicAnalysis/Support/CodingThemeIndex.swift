import Foundation

struct ThemeSelectionAssignment: Identifiable, Equatable {
    let themeID: UUID
    let selectedSegmentCount: Int
    let totalSegmentCount: Int
    var id: UUID { themeID }
    var isPartial: Bool { selectedSegmentCount < totalSegmentCount }
}

/// One definition of assigned themes for both row badges and the selection panel.
struct CodingThemeIndex {
    let themeIDsBySegmentID: [UUID: Set<UUID>]

    init(codingUnits: [CodingUnit]) {
        var themes: [UUID: Set<UUID>] = [:]
        for unit in codingUnits {
            for segmentID in unit.segmentIDs {
                themes[segmentID, default: []].formUnion(unit.themeIDs)
            }
        }
        themeIDsBySegmentID = themes
    }

    func assignments(for selectedIDs: Set<UUID>) -> [ThemeSelectionAssignment] {
        var counts: [UUID: Int] = [:]
        for id in selectedIDs {
            for themeID in themeIDsBySegmentID[id] ?? [] { counts[themeID, default: 0] += 1 }
        }
        return counts.map { themeID, count in
            ThemeSelectionAssignment(themeID: themeID, selectedSegmentCount: count, totalSegmentCount: selectedIDs.count)
        }
    }
}
