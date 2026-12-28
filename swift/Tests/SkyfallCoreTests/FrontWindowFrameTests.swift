import CoreGraphics
import Testing
@testable import SkyfallCore

@Suite struct FrontWindowFrameTests {
    private let window = CGRect(x: 520, y: 128, width: 640, height: 512)
    private let helper = CGRect(x: 526, y: 134, width: 120, height: 70)
    private let tiny = CGRect(x: 526, y: 134, width: 66, height: 20)

    @Test("The focused window wins over a helper window listed first")
    func focusedWindowWins() {
        #expect(pickFrontWindowFrame(listed: [helper, window]) { window } == window)
        #expect(pickFrontWindowFrame(listed: [helper, window]) { window.offsetBy(dx: 0.5, dy: 0) } == window)
    }

    @Test("Without a focused window the first usable one is taken")
    func listedFallback() {
        #expect(pickFrontWindowFrame(listed: [tiny, window, helper]) { nil } == window)
        #expect(pickFrontWindowFrame(listed: [tiny]) { window } == nil)
    }

    @Test("A focused window that is not on the screen is not the front one")
    func focusedElsewhere() {
        let elsewhere = CGRect(x: 0, y: 25, width: 900, height: 700)
        #expect(pickFrontWindowFrame(listed: [window, helper]) { elsewhere } == window)
        #expect(pickFrontWindowFrame(listed: []) { elsewhere } == nil)
    }

    @Test("Accessibility is not asked about an app with one window")
    func oneWindow() {
        var asked = false
        #expect(pickFrontWindowFrame(listed: [tiny, window]) { asked = true; return nil } == window)
        #expect(!asked)
    }
}
