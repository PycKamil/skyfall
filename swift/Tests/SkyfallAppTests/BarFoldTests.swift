import AppKit
import SkyfallSession
import SwiftUI
import Testing
@testable import SkyfallApp

/// The bar folding to the orb and back.
@MainActor @Suite struct BarFoldTests {
    private func bar(listening: Bool) -> SkyfallBarView {
        var snapshot = SessionSnapshot()
        snapshot.state = listening ? .listening : .micMuted
        return SkyfallBarView(snapshot: snapshot)
    }

    private func update(_ panels: PanelController, listening: Bool) {
        panels.update(
            bar: bar(listening: listening), card: SkyfallCardView(snapshot: SessionSnapshot()),
            pointer: nil, targetPid: 0, hasPointer: false
        )
    }

    private func wait(_ done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !done(), .now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        #expect(done())
    }

    @Test func theSurfaceGrowsFromTheOrbToTheWholeBar() {
        func morph(_ progress: Double) -> BarMorph {
            BarMorph(
                progress: progress, bar: bar(listening: true), expanded: true,
                barSize: CGSize(width: 480, height: 56), orbCenter: CGPoint(x: 240, y: 34)
            )
        }
        #expect(morph(0).surface == CGRect(x: 218, y: 12, width: 44, height: 44))
        #expect(morph(0).markCenter == CGPoint(x: 240, y: 34))
        #expect(morph(1).surface == CGRect(x: 0, y: 0, width: 480, height: 56))
        #expect(morph(1).markCenter == CGPoint(x: 31, y: 28))
    }

    @Test func thePanelShrinksOnlyAfterTheBarHasFolded() async throws {
        _ = NSApplication.shared
        let panels = PanelController()
        update(panels, listening: true)
        let unfolded = panels.barPanel.frame
        #expect(unfolded.width > 300)
        update(panels, listening: false)
        #expect(panels.barPanel.frame == unfolded)
        // Other tests can hold the main thread, so wait for it, not for a time.
        let deadline = ContinuousClock.now + .seconds(10)
        while panels.barPanel.frame == unfolded, .now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(panels.barPanel.frame.size == NSSize(width: 44, height: 44))
    }

    @Test func foldingToTheOrbNearTheTopWhileTheCardClosesKeepsItsRoom() async throws {
        _ = NSApplication.shared
        let panels = PanelController()
        update(panels, listening: true)
        panels.showBar()
        panels.showCard()
        defer { panels.hideCard(); panels.hideBar() }

        let visible = panels.targetScreen.visibleFrame
        let unfolded = panels.barPanel.frame
        // Overshoot the top so the orb's frame is actually clamped while the
        // card still holds the bar away from the screen edge.
        panels.dragHUD(by: NSSize(width: 0, height: visible.height))
        let orbAtBottom = unfolded.height - BarMorph.orbSide / 2

        update(panels, listening: false)
        #expect(panels.barPanel.frame.height == unfolded.height)
        #expect(abs(panels.orbCenter.y - orbAtBottom) < 0.5)
        panels.hideCard()
        #expect(panels.cardPanel.isVisible)
        #expect(abs(panels.orbCenter.y - orbAtBottom) < 0.5)

        let foldedTop = visible.maxY - 8 - BarMorph.orbSide
        try await wait {
            panels.barPanel.frame.size == NSSize(width: BarMorph.orbSide, height: BarMorph.orbSide)
                && !panels.cardPanel.isVisible
                && abs(panels.barPanel.frame.minY - foldedTop) < 0.5
        }
        let center = CGPoint(x: BarMorph.orbSide / 2, y: BarMorph.orbSide / 2)
        #expect(abs(panels.orbCenter.x - center.x) < 0.5)
        #expect(abs(panels.orbCenter.y - center.y) < 0.5)
    }

    @Test func unfoldingAgainWhileFoldingKeepsTheBar() async throws {
        _ = NSApplication.shared
        let panels = PanelController()
        update(panels, listening: true)
        let unfolded = panels.barPanel.frame
        update(panels, listening: false)
        update(panels, listening: true)
        try await Task.sleep(for: PanelController.foldTime + .milliseconds(300))
        #expect(panels.barPanel.frame == unfolded)
    }

    /// "Hey Skyfall", and then silence: no update comes after the one that folds.
    @Test func theFoldedIconShowsTheLastUpdate() async throws {
        _ = NSApplication.shared
        let panels = PanelController()
        func update(awaitsPhrase: Bool) {
            var snapshot = SessionSnapshot()
            snapshot.apply(.state(.listening))
            snapshot.apply(.awaitsPhrase(awaitsPhrase))
            var bar = SkyfallBarView(snapshot: snapshot)
            bar.idle = .icon
            bar.wakes = true
            #expect(bar.isExpanded == !awaitsPhrase)
            panels.update(
                bar: bar, card: SkyfallCardView(snapshot: snapshot),
                pointer: nil, targetPid: 0, hasPointer: false
            )
        }
        update(awaitsPhrase: false)
        update(awaitsPhrase: true)
        // It keeps its content while it folds.
        #expect(!panels.shownBar.snapshot.awaitsPhrase)
        try await wait { panels.barPanel.frame.size == NSSize(width: BarMorph.orbSide, height: BarMorph.orbSide) }
        #expect(panels.shownBar.snapshot.awaitsPhrase)
    }

    @Test func theBarFoldsWhileNothingGoesOn() {
        var snapshot = SessionSnapshot()
        snapshot.apply(.awaitsPhrase(true))
        snapshot.apply(.state(.listening))
        snapshot.apply(.actingPolicy(.always))
        func isExpanded(_ idle: IdleBar) -> Bool {
            var bar = SkyfallBarView(snapshot: snapshot)
            bar.idle = idle
            bar.wakes = true
            return bar.isExpanded
        }
        #expect(isExpanded(.open))
        #expect(!isExpanded(.icon))
        #expect(!isExpanded(.hidden))
        // "Hey Skyfall", and then a pause.
        snapshot.apply(.awaitsPhrase(false))
        #expect(isExpanded(.icon))
        snapshot.apply(.awaitsPhrase(true))
        snapshot.apply(.requestStarted(id: "1", text: "Open Mail"))
        #expect(isExpanded(.hidden))
        snapshot.apply(.responseDone(.completed))
        snapshot.responseDoneAt = Date(timeIntervalSinceNow: -60)
        #expect(!isExpanded(.hidden))
    }

    @Test func aHiddenBarGoesAfterItHasFolded() async throws {
        _ = NSApplication.shared
        let panels = PanelController()
        update(panels, listening: true)
        panels.showBar()
        update(panels, listening: false)
        panels.hideBar()
        #expect(panels.barPanel.isVisible)
        let deadline = ContinuousClock.now + .seconds(10)
        while panels.barPanel.isVisible, .now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!panels.barPanel.isVisible)
        // Needed again while it folds: it stays.
        update(panels, listening: true)
        panels.showBar()
        update(panels, listening: false)
        panels.hideBar()
        update(panels, listening: true)
        panels.showBar()
        try await Task.sleep(for: PanelController.foldTime + .milliseconds(300))
        #expect(panels.barPanel.isVisible)
        panels.hideBar()
        #expect(!panels.barPanel.isVisible)
    }

    @Test func anIconAskedForWhileTheBarFoldsStays() async throws {
        _ = NSApplication.shared
        let panels = PanelController()
        update(panels, listening: true)
        panels.showBar()
        update(panels, listening: false)
        panels.hideBar()
        panels.showBar(toFront: false)
        try await Task.sleep(for: PanelController.foldTime + .milliseconds(300))
        #expect(panels.barPanel.isVisible)
        panels.hideBar()
    }

    @Test func theFoldedIconTellsWhetherTheMicrophoneIsOn() {
        func label(muted: Bool, awaitsPhrase: Bool) -> String {
            AppIconView(
                actsEverywhere: false, level: 0, muted: muted, folded: true, awaitsPhrase: awaitsPhrase
            ).accessibilityLabel
        }
        #expect(label(muted: true, awaitsPhrase: true) == "Skyfall, microphone muted")
        #expect(label(muted: false, awaitsPhrase: true) == "Skyfall, waiting for “Hey Skyfall”")
        #expect(label(muted: false, awaitsPhrase: false) == "Skyfall, microphone on")
    }

    @Test func theChoiceForTheIdleBarIsKept() {
        let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "skyfall.idle.\(UUID().uuidString)")!
        #expect(IdleBar.saved(in: defaults) == .icon)
        IdleBar.hidden.save(in: defaults)
        #expect(IdleBar.saved(in: defaults) == .hidden)
    }

    /// Set SKYFALL_FOLD_FRAMES to a folder to look at the steps in between.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKYFALL_FOLD_FRAMES"] != nil))
    func renderFrames() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SKYFALL_FOLD_FRAMES"]!)
        let view = bar(listening: true)
        let size = NSHostingView(rootView: view).fittingSize
        let orbCenter = CGPoint(x: size.width / 2, y: size.height - 22)
        let frames = VStack(spacing: 40) {
            ForEach([1, 0.8, 0.6, 0.4, 0.2, 0.05, 0], id: \.self) { progress in
                BarMorph(
                    progress: progress, bar: view, expanded: progress > 0, barSize: size,
                    orbCenter: orbCenter
                )
                .background {
                    FoldingBarShadow.Morph(progress: progress, barSize: size, orbCenter: orbCenter)
                        .padding(-PanelShadow.margin)
                }
            }
        }
        .padding(50).background(Color(white: 0.92)).environment(\.skyfallSnapshotSurface, true)
        let renderer = ImageRenderer(content: frames)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
            .write(to: folder.appendingPathComponent("fold.png"))
    }
}
