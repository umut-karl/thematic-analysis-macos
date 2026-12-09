import SwiftUI
import XCTest
@testable import ThematicAnalysis

final class ThemeChainDraftTests: XCTestCase {
    @MainActor
    private final class DraftBox {
        var draft = ThemeChainDraft()
        var binding: Binding<ThemeChainDraft> {
            Binding(get: { self.draft }, set: { self.draft = $0 })
        }
    }

    @MainActor
    func testLateEditingCallbacksAfterMultiLevelResetAreSafe() throws {
        let box = DraftBox()
        let first = box.binding.nameBinding(for: try XCTUnwrap(box.draft.levels.first?.id))
        first.wrappedValue = "İlk alt tema"
        box.draft.appendLevel()
        let second = box.binding.nameBinding(for: try XCTUnwrap(box.draft.levels.last?.id))
        second.wrappedValue = "İkinci alt tema"
        box.draft.appendLevel()
        let third = box.binding.nameBinding(for: try XCTUnwrap(box.draft.levels.last?.id))

        box.draft = ThemeChainDraft()

        // Text fields can read and write their old bindings during focus loss.
        XCTAssertEqual(second.wrappedValue, "")
        XCTAssertEqual(third.wrappedValue, "")
        first.wrappedValue = "Gecikmiş ilk alan"
        second.wrappedValue = "Gecikmiş ikinci alan"
        third.wrappedValue = "Gecikmiş üçüncü alan"
        XCTAssertTrue(box.draft.completedNames.isEmpty)
        XCTAssertEqual(box.draft.levels.count, 1)
    }

    @MainActor
    func testConsecutiveThemeCreationsKeepNewDraftIndependent() throws {
        let box = DraftBox()
        let old = box.binding.nameBinding(for: try XCTUnwrap(box.draft.levels.first?.id))
        old.wrappedValue = "İlk kayıt"
        XCTAssertEqual(box.draft.completedNames, ["İlk kayıt"])
        box.draft = ThemeChainDraft()
        let fresh = box.binding.nameBinding(for: try XCTUnwrap(box.draft.levels.first?.id))
        fresh.wrappedValue = "Yeni kayıt"
        old.wrappedValue = "Eski alanın son bildirimi"
        XCTAssertEqual(fresh.wrappedValue, "Yeni kayıt")
        XCTAssertEqual(box.draft.completedNames, ["Yeni kayıt"])
    }

    @MainActor
    func testAppendingLevelPreservesIdentityAndTrimsCompletedNames() throws {
        var draft = ThemeChainDraft()
        let firstID = try XCTUnwrap(draft.levels.first?.id)
        draft.appendLevel()
        XCTAssertEqual(draft.levels.count, 1)
        draft.setName("  Alt tema  ", for: firstID)
        draft.appendLevel()
        XCTAssertEqual(draft.levels.first?.id, firstID)
        XCTAssertNotEqual(draft.levels.last?.id, firstID)
        XCTAssertEqual(draft.completedNames, ["Alt tema"])
    }
}
