import Foundation
import Testing
@testable import SkyfallApp

@Suite("Drawing on several displays")
struct DisplaySpaceTests {
    /// Main, one to the right that reaches lower, one above to the left.
    private let main = NSRect(x: 0, y: 0, width: 2560, height: 1440)
    private let right = NSRect(x: 2560, y: -746, width: 1728, height: 1117)
    private let above = NSRect(x: -500, y: 1440, width: 1920, height: 1080)
    private var space: DisplaySpace { DisplaySpace(screens: [main, right, above]) }

    @Test("A screen's corner counts from the main display's top-left corner")
    func origins() {
        #expect(space.origin(of: main) == .zero)
        #expect(space.origin(of: right) == CGPoint(x: 2560, y: 1069))
        #expect(space.origin(of: above) == CGPoint(x: -500, y: -1080))
    }

    @Test("A point is on the display that shows it")
    func screens() {
        #expect(space.screen(at: CGPoint(x: 20, y: 12)) == main)
        #expect(space.screen(at: CGPoint(x: 2580, y: 1081)) == right)
        #expect(space.screen(at: CGPoint(x: -480, y: -1068)) == above)
        #expect(space.screen(at: CGPoint(x: 2580, y: 500)) == nil)
        #expect(DisplaySpace(screens: []).screen(at: .zero) == nil)
    }
}
