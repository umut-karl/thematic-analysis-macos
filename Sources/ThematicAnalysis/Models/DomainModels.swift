import Foundation
import SwiftUI

struct TranscriptSegment: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var order: Int
    var part: Int?
    var speaker: String
    var start: String
    var end: String
    var text: String
}

struct ThemeNode: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var parentID: UUID?
    var colorIndex: Int
    var note: String? = nil
    var sortOrder: Int? = nil

    static func precedes(_ lhs: ThemeNode, _ rhs: ThemeNode) -> Bool {
        let left = lhs.sortOrder ?? Int.max
        let right = rhs.sortOrder ?? Int.max
        if left != right { return left < right }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

struct CodingUnit: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var segmentIDs: [UUID]
    var themeIDs: Set<UUID>
    var memo: String
    var createdAt: Date = .now
}

struct ParticipantDetails: Codable, Hashable {
    var gender: String = ""
    var age: String = ""
    var education: String = ""
    var occupation: String = ""
    var employmentStatus: String = ""
    var sector: String = ""
    var experienceYears: String = ""
    var maritalStatus: String = ""
    var location: String = ""
    var notes: String = ""

    init(
        gender: String = "",
        age: String = "",
        education: String = "",
        occupation: String = "",
        employmentStatus: String = "",
        sector: String = "",
        experienceYears: String = "",
        maritalStatus: String = "",
        location: String = "",
        notes: String = ""
    ) {
        self.gender = gender
        self.age = age
        self.education = education
        self.occupation = occupation
        self.employmentStatus = employmentStatus
        self.sector = sector
        self.experienceYears = experienceYears
        self.maritalStatus = maritalStatus
        self.location = location
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case gender, age, education, occupation, employmentStatus, sector
        case experienceYears, maritalStatus, location, notes
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        gender = try values.decodeIfPresent(String.self, forKey: .gender) ?? ""
        age = try values.decodeIfPresent(String.self, forKey: .age) ?? ""
        education = try values.decodeIfPresent(String.self, forKey: .education) ?? ""
        occupation = try values.decodeIfPresent(String.self, forKey: .occupation) ?? ""
        employmentStatus = try values.decodeIfPresent(String.self, forKey: .employmentStatus) ?? ""
        sector = try values.decodeIfPresent(String.self, forKey: .sector) ?? ""
        experienceYears = try values.decodeIfPresent(String.self, forKey: .experienceYears) ?? ""
        maritalStatus = try values.decodeIfPresent(String.self, forKey: .maritalStatus) ?? ""
        location = try values.decodeIfPresent(String.self, forKey: .location) ?? ""
        notes = try values.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }
}

struct Interview: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var participant: String
    var participantDetails: ParticipantDetails?
    var importedAt: Date = .now
    var segments: [TranscriptSegment]
    var codingUnits: [CodingUnit] = []
    var audioRelativePath: String? = nil
}

struct AnalysisProject: Codable {
    var name: String
    var interviews: [Interview]
    var themes: [ThemeNode]
    var updatedAt: Date = .now
    var analysisMethodProfile: AnalysisMethodProfile? = nil
    var deletedDefaultThemePaths: Set<String>? = nil
}

enum WorkspaceSection: String, CaseIterable, Identifiable {
    case addParticipant = "Katılımcı Ekle"
    case participants = "Katılımcılar"
    case transcript = "Transkript"
    case coding = "Kodlama"
    case coded = "Kodlanmış Alıntılar"
    case overview = "Tüm Görüşmeler"
    case themeList = "Tema Listesi"
    case map = "Tema Haritası"
    case participantMap = "Katılımcı Haritası"
    case assistant = "Analiz Asistanı"
    case analysisContext = "Bağlam"
    case savedAnalyses = "Kaydedilen Analizler"
    case profile = "Baskınlık Profili"
    case frequency = "İçerik Analizi"
    case milesMatrix = "Miles–Huberman Matrisi"
    case prevalence = "Katılımcı Yaygınlığı"
    case frameworkMatrix = "Framework Matrix"

    var id: String { rawValue }
    var localizedTitle: LocalizedStringKey {
        switch self {
        case .assistant: "Sohbetler"
        default: LocalizedStringKey(rawValue)
        }
    }
    var symbol: String {
        switch self {
        case .addParticipant: "person.badge.plus"
        case .participants: "person.2"
        case .transcript: "tablecells"
        case .coding: "tag"
        case .coded: "line.3.horizontal.decrease.circle"
        case .overview: "person.3"
        case .themeList: "list.bullet.indent"
        case .map: "point.3.connected.trianglepath.dotted"
        case .participantMap: "person.2.wave.2"
        case .assistant: "bubble.left.and.bubble.right"
        case .analysisContext: "doc.text"
        case .savedAnalyses: "tray.full"
        case .profile: "chart.bar.xaxis"
        case .frequency: "chart.bar"
        case .milesMatrix: "square.grid.3x3"
        case .prevalence: "person.3.sequence"
        case .frameworkMatrix: "tablecells"
        }
    }

    static let indicatorSections: [WorkspaceSection] = [
        .profile,
        .frequency,
        .milesMatrix,
        .prevalence,
        .frameworkMatrix
    ]

    var analyticsModule: DebugLabModule? {
        switch self {
        case .profile: .profile
        case .frequency: .frequency
        case .milesMatrix: .milesMatrix
        case .prevalence: .prevalence
        case .frameworkMatrix: .frameworkMatrix
        default: nil
        }
    }

    var isIndicatorSection: Bool { Self.indicatorSections.contains(self) }
}
