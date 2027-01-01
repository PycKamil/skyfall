import AppKit
import Foundation
@testable import SkyfallApp
import SkyfallL10n
import Testing

/// Every state of lip reading draws, in every language.
/// SKYFALL_LIP_SNAPSHOTS=<folder> keeps the pictures.
@MainActor
@Test(arguments: UILanguage.available)
func lipReadingDraws(_ language: UILanguage) throws {
    _ = NSApplication.shared
    let kept = ProcessInfo.processInfo.environment["SKYFALL_LIP_SNAPSHOTS"].map { URL(fileURLWithPath: $0) }
    let folder = (kept ?? FileManager.default.temporaryDirectory.appendingPathComponent("lips-\(UUID().uuidString)"))
        .appendingPathComponent(language.rawValue)
    defer { if kept == nil { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) } }
    try Snapshots.renderLips(to: folder, l10n: L10n(language: language))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 22)
}
