import Foundation
import SnapshotTesting
import UIKit

/// Image snapshots are pixel-exact only on the Xcode and simulator pinned in
/// `.xcode-version` / `mise.toml`. `mise run test` sets `SELVAN_IMAGE_SNAPSHOTS=1`
/// when the run matches the pin and `0` otherwise; this gate turns a mismatch
/// into a loud skip instead of a spurious failure.
///
/// Text `.dump` snapshots do not go through here: they are strict everywhere.
@MainActor
enum ImageSnapshots {
    /// Even on the pin, CI runs sometimes draw `.secondary` text up to 2/255 off
    /// in a channel (Delta E up to 0.93). 0.98 accepts what the eye can't tell apart
    /// (Delta E ≤ 2); any moved or recoloured element still fails.
    static let perceptualPrecision: Float = 0.98

    /// Liquid Glass's specular rim can land a pixel or two differently between
    /// runs on the pin; this lets that many through (about 57 at 390×492 @3x).
    static let glassPrecision: Float = 0.9999

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["SELVAN_IMAGE_SNAPSHOTS"] == "1"
    }

    /// Asserts `view` against its recorded image, or skips with a warning off the pin.
    static func assert(
        _ view: UIView,
        size: CGSize,
        named name: String? = nil,
        fileID: StaticString = #fileID,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line,
        column: UInt = #column
    ) {
        guard warnIfDisabled(testName) else { return }
        assertSnapshot(
            of: view,
            as: .image(
                perceptualPrecision: perceptualPrecision,
                size: size,
                traits: UITraitCollection(userInterfaceStyle: .light)
            ),
            named: name,
            fileID: fileID,
            file: file,
            testName: testName,
            line: line,
            column: column
        )
    }

    /// For a view with Liquid Glass, which only draws through `drawHierarchy`
    /// with the view in the key window. The capture is flattened to 8-bit
    /// standard range: compared live, glass's extended-range pixels differ
    /// from the recorded PNG on most of the image.
    static func assertGlass(
        _ view: UIView,
        size: CGSize,
        named name: String? = nil,
        fileID: StaticString = #fileID,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line,
        column: UInt = #column
    ) {
        guard warnIfDisabled(testName) else { return }
        let format = UIGraphicsImageRendererFormat(for: UITraitCollection(userInterfaceStyle: .light))
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            _ = view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
        }
        assertSnapshot(
            of: image,
            as: .image(precision: glassPrecision, perceptualPrecision: perceptualPrecision),
            named: name,
            fileID: fileID,
            file: file,
            testName: testName,
            line: line,
            column: column
        )
    }

    private static func warnIfDisabled(_ testName: String) -> Bool {
        guard !isEnabled else { return true }
        FileHandle.standardError.write(Data((
            "\n⚠️⚠️⚠️ IMAGE SNAPSHOT SKIPPED: \(testName) — not on the pinned Xcode/simulator " +
            "(see native/ios/.xcode-version and mise.toml). Run `mise run test` for strict image checks.\n\n"
        ).utf8))
        return false
    }
}
