import CoreGraphics
import XCTest
@testable import ThematicAnalysis

final class ThemeMapViewportStateTests: XCTestCase {
    @MainActor
    func testZeroSizeDuringOpeningDoesNotLockInitialFitAtMinimumZoom() {
        let state = ThemeMapViewportState()
        let layout = CGSize(width: 2_000, height: 10_000)
        state.fit(layoutSize: layout, in: .zero)
        XCTAssertFalse(state.hasInitialFit)
        state.fit(layoutSize: layout, in: CGSize(width: 1_000, height: 700))
        XCTAssertTrue(state.hasInitialFit)
        XCTAssertGreaterThan(state.zoom, ThemeMapViewportState.minimumZoom)
    }

    @MainActor
    func testFitLargeHierarchyCanZoomOutBelowTwentyPercent() {
        let state = ThemeMapViewportState()
        let layout = CGSize(width: 5_000, height: 20_000)
        let viewport = CGSize(width: 1_000, height: 700)
        state.fit(layoutSize: layout, in: viewport)
        XCTAssertLessThan(state.zoom, 0.2)
        XCTAssertLessThanOrEqual(layout.width * state.zoom, viewport.width - 70)
        XCTAssertLessThanOrEqual(layout.height * state.zoom, viewport.height - 70)
    }

    func testResizePreservesZoomAndVisibleCenter() async {
        await MainActor.run {
            let state = ThemeMapViewportState()
            state.fit(layoutSize: CGSize(width: 1_200, height: 800), in: CGSize(width: 1_000, height: 700))
            state.zoom = 0.73
            state.baseZoom = 0.73
            state.panOffset = CGSize(width: 40, height: -25)
            state.basePanOffset = state.panOffset

            state.preserveCenter(
                from: CGSize(width: 1_000, height: 700),
                to: CGSize(width: 640, height: 700)
            )

            XCTAssertEqual(state.zoom, 0.73, accuracy: 0.0001)
            XCTAssertEqual(state.baseZoom, 0.73, accuracy: 0.0001)
            XCTAssertEqual(state.panOffset.width, -140, accuracy: 0.0001)
            XCTAssertEqual(state.panOffset.height, -25, accuracy: 0.0001)
            XCTAssertEqual(state.basePanOffset, state.panOffset)
        }
    }

    func testExplicitFitUpdatesCamera() async {
        await MainActor.run {
            let state = ThemeMapViewportState()

            state.fit(layoutSize: CGSize(width: 900, height: 600), in: CGSize(width: 970, height: 670))

            XCTAssertEqual(state.zoom, 1, accuracy: 0.0001)
            XCTAssertEqual(state.baseZoom, 1, accuracy: 0.0001)
            XCTAssertEqual(state.panOffset, CGSize(width: 35, height: 35))
            XCTAssertTrue(state.hasInitialFit)
        }
    }
}
