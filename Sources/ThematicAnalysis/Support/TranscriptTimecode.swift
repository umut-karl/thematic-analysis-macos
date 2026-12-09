import Foundation

enum TranscriptTimecode {
    static func seconds(from value: String) -> TimeInterval? {
        let components = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(components.count),
              let last = components.last,
              let seconds = Double(last),
              seconds >= 0 else { return nil }

        let whole = components.dropLast().map(String.init)
        guard whole.allSatisfy({ Int($0).map { $0 >= 0 } ?? false }) else { return nil }
        if components.count > 1, seconds >= 60 { return nil }

        switch whole.count {
        case 0:
            return seconds
        case 1:
            return Double(Int(whole[0])!) * 60 + seconds
        case 2:
            guard let hours = Int(whole[0]), let minutes = Int(whole[1]), minutes < 60 else { return nil }
            return Double(hours * 3_600 + minutes * 60) + seconds
        default:
            return nil
        }
    }

    static func display(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "00:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainder = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%02d:%02d", minutes, remainder)
    }
}
