import Foundation

enum TranscriptEditableField: Hashable {
    case speaker, start, end, text

    var keyPath: WritableKeyPath<TranscriptSegment, String> {
        switch self {
        case .speaker: \.speaker
        case .start: \.start
        case .end: \.end
        case .text: \.text
        }
    }
}

struct TranscriptEditKey: Hashable {
    let interviewID: UUID
    let segmentID: UUID
    let field: TranscriptEditableField
}
