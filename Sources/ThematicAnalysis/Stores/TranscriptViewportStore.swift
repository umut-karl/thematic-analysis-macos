import Foundation

@MainActor
final class TranscriptViewportStore {
    struct Location: Codable, Equatable {
        let segmentID: UUID
        let order: Int
    }

    private var locations: [String: Location] = [:]
    private let url: URL
    private var pendingSave: Task<Void, Never>?
    private var isDirty = false

    init(storageRoot: URL) {
        url = storageRoot.appendingPathComponent("transcript-positions.json")
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: Location].self, from: data) {
            locations = saved
        }
    }

    func remember(_ row: TranscriptSegment, interviewID: UUID) {
        let location = Location(segmentID: row.id, order: row.order)
        guard locations[interviewID.uuidString] != location else { return }
        locations[interviewID.uuidString] = location
        isDirty = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func target(in rows: [TranscriptSegment], interviewID: UUID) -> UUID? {
        guard let location = locations[interviewID.uuidString] else { return nil }
        if rows.contains(where: { $0.id == location.segmentID }) { return location.segmentID }
        // Filtering or deleting a row must not erase the original bookmark.
        // Prefer the following row when two visible rows are equally close.
        return rows.min {
            let left = abs($0.order - location.order)
            let right = abs($1.order - location.order)
            return left == right ? $0.order > $1.order : left < right
        }?.id
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty else { return }
        do {
            try JSONEncoder().encode(locations).write(to: url, options: .atomic)
            isDirty = false
        } catch {
            // Keep the in-memory bookmark and retry on the next save/exit.
        }
    }
}
