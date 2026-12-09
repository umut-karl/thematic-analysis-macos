import SwiftUI

struct TranscriptScrollView<Content: View>: View {
    let rows: [TranscriptSegment]
    let interviewID: UUID?
    let viewport: TranscriptViewportStore
    @ViewBuilder let content: () -> Content
    @State private var restoredLayout: LayoutKey?
    @State private var visibleID: UUID?

    private struct LayoutKey: Hashable {
        let interviewID: UUID?
        let rowIDs: [UUID]
    }

    var body: some View {
        let layout = LayoutKey(interviewID: interviewID, rowIDs: rows.map(\.id))
        ScrollViewReader { proxy in
            ScrollView {
                content()
            }
            .scrollPosition(id: $visibleID, anchor: .top)
            .onChange(of: visibleID) { _, id in
                // Native scrolling owns this binding. Record row changes only,
                // without measuring every row on every scroll frame.
                guard restoredLayout == layout, let interviewID,
                      let row = rows.first(where: { $0.id == id }) else { return }
                viewport.remember(row, interviewID: interviewID)
            }
            .task(id: layout) {
                restoredLayout = nil
                guard let interviewID else { return }
                let target = viewport.target(in: rows, interviewID: interviewID)
                await Task.yield()
                guard !Task.isCancelled else { return }
                if let target {
                    visibleID = target
                    proxy.scrollTo(target, anchor: .top)
                }
                // Lazy stacks report their new visible row after layout. Do
                // not let those automatic callbacks replace the saved anchor.
                do { try await Task.sleep(for: .milliseconds(150)) }
                catch { return }
                restoredLayout = layout
            }
        }
        .onDisappear { viewport.flush() }
    }
}
