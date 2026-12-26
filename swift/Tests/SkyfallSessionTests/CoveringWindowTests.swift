import Foundation
import Testing
@testable import SkyfallSession

@Suite struct CoveringWindowTests {
    private typealias Window = AXActions.WindowOverPoint
    private static let target: pid_t = 1, other: pid_t = 2, dock: pid_t = 3, page: pid_t = 4
    private let app = Window(layer: 0, owner: target, name: "Notes")
    private let clearDock = Window(layer: 20, owner: dock, name: "Dock")

    private func covering(_ windows: [Window], hit: [pid_t], menus: Bool = true) -> String? {
        AXActions.coveringWindow(windows, allowed: [Self.target], includingMenus: menus) { hit }?.name
    }

    @Test("Another app's popover or menu is in the way of an agent", arguments: [20, 25, 101])
    func popover(layer: Int) {
        let popover = Window(layer: layer, owner: Self.other, name: "Music")
        #expect(covering([popover, clearDock, app], hit: [Self.other]) == "Music")
        // Its content can be a web page, which has a process of its own.
        #expect(covering([popover, clearDock, app], hit: [Self.page, Self.other]) == "Music")
        #expect(covering([popover, clearDock, app], hit: [Self.other], menus: false) == nil)
    }

    @Test("The Dock's clear window and overlays that let clicks through are not")
    func clickedThrough() {
        let overlay = Window(layer: 25, owner: Self.other, name: "Overlay")
        #expect(covering([clearDock, app], hit: [Self.target]) == nil)
        #expect(covering([overlay, clearDock, app], hit: [Self.target]) == nil)
        // A web page of the app itself, with nothing but clear windows over it.
        #expect(covering([overlay, clearDock, app], hit: [Self.page, Self.target]) == nil)
    }

    @Test("The app's own menu is not in the way")
    func ownMenu() {
        #expect(covering([Window(layer: 101, owner: Self.target, name: "Notes"), clearDock, app], hit: [Self.target]) == nil)
    }

    @Test("An ordinary window is named, not the Dock above it", arguments: [true, false])
    func ordinary(menus: Bool) {
        let window = Window(layer: 3, owner: Self.other, name: "Music")
        #expect(covering([clearDock, window, app], hit: [Self.other], menus: menus) == "Music")
        #expect(covering([clearDock, window, app], hit: [Self.target], menus: menus) == nil)
    }

    @Test("Without an answer from Accessibility nothing is reported")
    func noAnswer() { #expect(covering([Window(layer: 3, owner: Self.other, name: "Music"), app], hit: []) == nil) }
}
