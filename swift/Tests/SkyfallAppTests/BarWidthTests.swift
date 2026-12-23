import AppKit
import SwiftUI
import Testing
import SkyfallSession
@testable import SkyfallApp

@Suite struct BarWidthTests {
    @MainActor
    @Test("Long status and target strings cannot stretch the expanded bar")
    func boundedWidth() {
        var snapshot = SessionSnapshot()
        snapshot.apply(.requestStarted(id: "a", text: "Explain"))
        let long = String(repeating: "A long paragraph ", count: 100)
        snapshot.apply(.statusText(long))
        snapshot.apply(.target(TargetInfo(appName: "Finder", pid: 1, location: long)))
        let host = NSHostingView(rootView: SkyfallBarView(snapshot: snapshot))
        let width = host.fittingSize.width
        #expect(width > 0)
        #expect(width < 900)
    }
}
