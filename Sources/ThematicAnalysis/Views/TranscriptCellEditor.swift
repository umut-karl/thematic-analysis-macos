import SwiftUI

struct TranscriptCellEditor: View {
    let title: LocalizedStringKey
    let value: String
    var axis: Axis = .horizontal
    let hasPendingChange: () -> Bool
    let stageChange: (String) -> Void
    @State private var draft: String

    init(
        _ title: LocalizedStringKey,
        value: String,
        axis: Axis = .horizontal,
        hasPendingChange: @escaping () -> Bool,
        stageChange: @escaping (String) -> Void
    ) {
        self.title = title
        self.value = value
        self.axis = axis
        self.hasPendingChange = hasPendingChange
        self.stageChange = stageChange
        _draft = State(initialValue: value)
    }

    var body: some View {
        TextField(title, text: Binding(
            get: { draft },
            set: {
                draft = $0
                // Keep keystrokes local. Staging does not publish project changes.
                stageChange($0)
            }
        ), axis: axis)
        .onChange(of: value) {
            // A model refresh may arrive after the next keystroke. Only apply
            // external updates when there is no newer edit waiting to save.
            if !hasPendingChange(), draft != value { draft = value }
        }
    }
}
