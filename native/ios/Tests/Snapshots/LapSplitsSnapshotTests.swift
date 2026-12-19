import SnapshotTesting
import Testing
import UIKit
@testable import Selvan

/// Proves the snapshot setup end to end: a strict text `.dump` of the split data
/// (runs on any simulator) and an image of the split table (pinned simulator only).
///
/// Reference files live in `__Snapshots__/` next to this file. Record them with
/// `mise run test:record` on the pinned simulator and commit them.
@Suite("LapSplits snapshots")
struct LapSplitsSnapshotTests {
    private static let splits = LapSplits.splits(
        boundaries: [
            LapBoundary(ordinal: 1, cumulativeDistance: 1_000, cumulativeElapsed: 300),
            LapBoundary(ordinal: 2, cumulativeDistance: 2_100, cumulativeElapsed: 640),
        ],
        totalDistance: 3_000,
        totalElapsed: 900
    )

    @Test("the split data dump is stable")
    func splitsDump() {
        assertSnapshot(of: Self.splits, as: .dump)
    }

    @Test("the split table renders as recorded")
    @MainActor
    func splitsTableImage() {
        let table = LapSplitsView(usesPace: false)
        table.setSplits(Self.splits)
        table.backgroundColor = .white

        let size = CGSize(width: 390, height: 220)
        table.frame = CGRect(origin: .zero, size: size)
        table.layoutIfNeeded()

        ImageSnapshots.assert(table, size: size)
    }
}
