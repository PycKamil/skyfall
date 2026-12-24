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

    @MainActor
    @Test("Recovery instructions grow the bar vertically within its width limit")
    func multilineError() {
        var snapshot = SessionSnapshot()
        snapshot.apply(.requestStarted(id: "a", text: "Click"))
        snapshot.apply(.error("Permission required"))
        let short = NSHostingView(rootView: SkyfallBarView(snapshot: snapshot)).fittingSize
        snapshot.apply(.error("""
            Skyfall needs Input Monitoring to click or type.
            Open System Settings and select Privacy & Security.
            Enable Input Monitoring for Skyfall.
            Then reopen Skyfall and try again.
            """))
        let expanded = NSHostingView(rootView: SkyfallBarView(snapshot: snapshot)).fittingSize
        #expect(expanded.height > short.height)
        #expect(expanded.width < 900)
    }

    @MainActor
    @Test("A long error without line breaks makes the bar as high as its wrapped text")
    func wrappedError() {
        func height(_ words: Int) -> CGFloat {
            var snapshot = SessionSnapshot()
            snapshot.apply(.requestStarted(id: "a", text: "Click"))
            snapshot.apply(.error(Array(repeating: "failure", count: words).joined(separator: " ")))
            let size = NSHostingView(rootView: SkyfallBarView(snapshot: snapshot)).fittingSize
            #expect(size.width < 900)
            return size.height
        }
        let short = height(1)
        let long = height(40)
        #expect(long > short)
        #expect(height(80) > long)
    }
}
