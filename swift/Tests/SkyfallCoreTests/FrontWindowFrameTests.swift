import CoreGraphics
import Testing
@testable import SkyfallCore

@Suite struct FrontWindowFrameTests {
    private let window = CGRect(x: 520, y: 128, width: 640, height: 512)
    private let helper = CGRect(x: 526, y: 134, width: 120, height: 70)

    @Test("The focused window wins over a helper window listed first")
    func focusedWindowWins() {
        #expect(pickFrontWindowFrame(focused: window) { [helper, window] } == window)
    }

    @Test("Without a usable focused window the first usable listed window is used")
    func listedFallback() {
        let tiny = CGRect(x: 526, y: 134, width: 66, height: 20)
        #expect(pickFrontWindowFrame(focused: tiny) { [tiny, window] } == window)
        #expect(pickFrontWindowFrame(focused: nil) { [tiny, window] } == window)
    }

    @Test("Hidden apps and minimized windows are not on screen")
    func hiddenOrMinimized() {
        #expect(!windowIsOnScreen(hidden: true, minimized: false))
        #expect(!windowIsOnScreen(hidden: false, minimized: true))
        #expect(windowIsOnScreen(hidden: false, minimized: false))
    }
}
