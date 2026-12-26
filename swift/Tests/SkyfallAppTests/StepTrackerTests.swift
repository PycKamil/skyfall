import AppKit
import SkyfallCore
import SkyfallL10n
import SkyfallSession
import SwiftUI
import Testing
@testable import SkyfallApp

@MainActor @Suite struct StepTrackerTests {
    private func cardSnapshot(detail: String?) -> SessionSnapshot {
        var snapshot = SessionSnapshot()
        snapshot.apply(.requestStarted(id: "1", text: "Open Safari"))
        snapshot.apply(.state(.acting))
        snapshot.apply(.stepsUpdated([
            Step(title: "Understand", status: .completed),
            Step(title: "Find target", status: .current, detail: detail),
        ]))
        return snapshot
    }

    /// Top Y of the first colored circle pixel in the given horizontal slice.
    private func circleTopY(in rep: NSBitmapImageRep, xs: Range<Int>, matches: (NSColor) -> Bool) -> Int? {
        for y in 0..<rep.pixelsHigh {
            for x in xs {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if matches(color) { return y }
            }
        }
        return nil
    }

    @Test("Step tracker grows to fit stage detail labels in every UI language")
    func fitsStageDetail() {
        _ = NSApplication.shared
        for language in UILanguage.available {
            let l10n = L10n(language: language)
            let withoutDetail = NSHostingView(rootView: PanelRoot(
                content: StepTrackerView(steps: cardSnapshot(detail: nil).steps).frame(width: 564),
                l10n: l10n
            )).fittingSize.height
            let withDetail = NSHostingView(rootView: PanelRoot(
                content: StepTrackerView(steps: cardSnapshot(detail: "model").steps).frame(width: 564),
                l10n: l10n
            )).fittingSize.height
            #expect(withoutDetail >= 42)
            #expect(withDetail >= withoutDetail + 10)

            let cardNoDetail = NSHostingView(rootView: PanelRoot(
                content: SkyfallCardView(snapshot: cardSnapshot(detail: nil)),
                l10n: l10n
            )).fittingSize.height
            let cardWithDetail = NSHostingView(rootView: PanelRoot(
                content: SkyfallCardView(snapshot: cardSnapshot(detail: "model")),
                l10n: l10n
            )).fittingSize.height
            #expect(cardWithDetail >= cardNoDetail + 10)
        }
    }

    @Test("Stage detail text stays visible and step circles align at the top")
    func keepsStageDetailAndAlignsCircles() throws {
        _ = NSApplication.shared
        let l10n = L10n(language: .simplifiedChinese)
        let steps = cardSnapshot(detail: "model").steps
        let tracker = StepTrackerView(steps: steps)
            .frame(width: SkyfallCardView.width - 36)
            .skyfallLocalization(l10n)
        let size = NSHostingView(rootView: tracker).fittingSize
        let renderer = ImageRenderer(
            content: tracker
                .frame(width: size.width, height: size.height)
                .clipped()
                .background(Color.white)
                // Pin light mode and accent color (`Color.accentColor` ignores `.tint` on macOS).
                .tint(.blue)
                .accentColor(.blue)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 1
        let cg = try #require(renderer.cgImage)
        let rep = NSBitmapImageRep(cgImage: cg)
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        #expect(height > 42)

        // The green check (no detail) and accent ring (with detail) share the same top edge.
        let greenTop = try #require(circleTopY(in: rep, xs: 0..<(width / 2)) {
            $0.greenComponent > 0.5 && $0.greenComponent > $0.redComponent + 0.2
        })
        let blueTop = try #require(circleTopY(in: rep, xs: (width / 2)..<width) {
            $0.blueComponent > 0.5 && $0.blueComponent > $0.redComponent + 0.2
        })
        #expect(abs(greenTop - blueTop) <= 1)

        // Below y = 42 is where the stage detail ("模型") renders.
        var ink = 0
        for y in 42..<height {
            for x in (width / 2)..<width {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent < 0.9 || color.greenComponent < 0.9 || color.blueComponent < 0.9 {
                    ink += 1
                }
            }
        }
        #expect(ink > 0)
    }
}
