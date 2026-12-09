import AppKit

@MainActor
final class TranscriptRowHeightCache {
    private struct Key: Hashable {
        let text: String
        let speaker: String
        let textWidth: Int
        let speakerWidth: Int
    }

    private var cache: [Key: CGFloat] = [:]
    private(set) var measurementCount = 0
    static let font = NSFont.systemFont(ofSize: 13)

    func heights(rows: [TranscriptSegment], textWidth: CGFloat, speakerWidth: CGFloat, codedIDs: Set<UUID>) -> [CGFloat] {
        rows.map { row in
            let key = Key(
                text: row.text,
                speaker: row.speaker,
                textWidth: Int(max(40, textWidth - (codedIDs.contains(row.id) ? 34 : 0)).rounded(.down)),
                speakerWidth: Int(max(30, speakerWidth - 14).rounded(.down))
            )
            if let height = cache[key] { return height }
            measurementCount += 1
            let textHeight = Self.measure(key.text, width: CGFloat(key.textWidth))
            let speakerHeight = min(48, Self.measure(key.speaker, width: CGFloat(key.speakerWidth)))
            let height = max(32, ceil(max(textHeight, speakerHeight)) + 16)
            cache[key] = height
            return height
        }
    }

    private static func measure(_ text: String, width: CGFloat) -> CGFloat {
        (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        ).height
    }
}
