import Foundation
import Testing
@testable import SkyfallCore
import func SkyfallLiteRT.withDrafterFallback

private final class MinimalMockModel: Model {
    var name: String { "minimal-mock" }
    var loadMs: Double { 0 }
    var lastDecideTask: String?
    var lastDecideShortlist: Int?
    var lastDecideCount: Int = 0
    var decideResult = ModelDecision(index: 0, p: 0.9)

    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }

    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        lastDecideTask = task
        lastDecideShortlist = shortlist
        lastDecideCount = elements.count
        return decideResult
    }

    func ground(image: URL, target: String) throws -> GroundPoint {
        GroundPoint(y: 0, x: 0)
    }
}

@Suite struct EngineOptimizationTests {
    @Test("An engine that fails with the drafter is made once more without it")
    func drafterFallback() throws {
        enum Failure: Error { case withDrafter, withoutDrafter }
        var tries: [Bool] = []
        func create(_ wanted: Bool, failing: Set<Bool>) throws -> (created: String, speculativeDecoding: Bool) {
            tries = []
            return try withDrafterFallback(speculativeDecoding: wanted) { on in
                tries.append(on)
                if failing.contains(on) { throw on ? Failure.withDrafter : Failure.withoutDrafter }
                return "engine"
            }
        }
        #expect(try create(true, failing: []).speculativeDecoding)
        #expect(tries == [true])
        #expect(try !create(true, failing: [true]).speculativeDecoding)
        #expect(tries == [true, false])
        #expect(try !create(false, failing: [true]).speculativeDecoding)
        #expect(tries == [false])
        // Not the drafter's fault: the plain engine's error is the one to report.
        #expect(throws: Failure.withoutDrafter) { try create(true, failing: [true, false]) }
        #expect(tries == [true, false])
    }

    @Test func packCStringsNullTerminatesContiguously() {
        let targets = ["A", "none", "café", "", "🚀"]
        let (buffer, offsets) = packCStringsForEngine(targets)
        #expect(offsets.count == targets.count)

        let expectedBytes = targets.reduce(0) { $0 + $1.utf8.count + 1 }
        #expect(buffer.count == expectedBytes)

        buffer.withUnsafeBufferPointer { raw in
            let base = raw.baseAddress!
            for (index, target) in targets.enumerated() {
                let offset = offsets[index]
                let decoded = String(cString: base.advanced(by: offset))
                #expect(decoded == target)
                #expect(buffer[offset + target.utf8.count] == 0)
            }
        }
    }

    @Test func packCStringsHandlesEmptyInput() {
        let (buffer, offsets) = packCStringsForEngine([])
        #expect(buffer.isEmpty)
        #expect(offsets.isEmpty)
    }

    @Test func streamingTrimBufferMatchesFoundationTrim() {
        let sequences: [[String]] = [
            ["", "   ", "\n\t"],
            ["  ", "\n", "Hello", ", ", "world", "!", "  ", "\r\n"],
            ["\u{00A0}First", "   ", "\n\n", "Second", " line  ", "\t", "end\n"],
            ["a", " ", "b", " ", "c", " "],
            ["  trimmed  "],
            ["single", "\r\n", "\r\n", "next"],
        ]

        for chunks in sequences {
            var buffer = StreamingTrimBuffer()
            var raw = ""
            var previousTrimmed = ""
            var emissions: [String] = []
            var expectedEmissions: [String] = []

            for chunk in chunks {
                raw += chunk
                let expected = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if expected != previousTrimmed {
                    expectedEmissions.append(expected)
                    previousTrimmed = expected
                }
                if let emitted = buffer.append(chunk) {
                    emissions.append(emitted)
                    #expect(emitted == expected)
                }
                #expect(buffer.text == expected)
            }

            #expect(emissions == expectedEmissions)
            #expect(buffer.text == raw.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    @Test func streamingTrimBufferSplitsLeadingCombiningSequenceLikeFoundation() {
        let chunks = [" \u{0301}", "abc", " \n"]
        var buffer = StreamingTrimBuffer()
        var raw = ""
        for chunk in chunks {
            raw += chunk
            _ = buffer.append(chunk)
            #expect(buffer.text == raw.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    @Test func modelProtocolDefaultExtensionsWorkForMinimalMocks() throws {
        let mock = MinimalMockModel()
        let elements = [
            ModelElement(role: "Shortcut", label: "Reload"),
            ModelElement(role: "Shortcut", label: "Close Tab"),
        ]

        #expect(mock.recordedCallCount == 0)
        mock.resetRecordedCallCount()
        #expect(mock.recordedCallCount == 0)

        let decision = try mock.decideShortcuts(elements, task: "Reload page", shortlist: 2)
        #expect(decision.index == 0)
        #expect(decision.p == 0.9)
        #expect(mock.lastDecideTask == "Reload page")
        #expect(mock.lastDecideShortlist == 2)
        #expect(mock.lastDecideCount == 2)
    }

    @Test func preparedSelectionKeepsShortlistPrefixAndKeyConsistent() {
        let elements = [
            ModelElement(role: "AXButton", label: "Back"),
            ModelElement(role: "AXButton", label: "Forward"),
            ModelElement(role: "AXButton", label: "Reload Page"),
            ModelElement(role: "AXButton", label: "Bookmarks"),
        ]

        let fullA = preparedSelection(elements, task: "Go back", shortlist: nil)
        let fullB = preparedSelection(elements, task: "Reload page", shortlist: nil)
        #expect(fullA.key == fullB.key)
        #expect(fullA.lines == fullB.lines)
        #expect(fullA.indices == [0, 1, 2, 3])

        let shortReload = preparedSelection(elements, task: "Reload Page", shortlist: 2)
        let shortReloadAgain = preparedSelection(elements, task: "Click Reload Page", shortlist: 2)
        let shortBack = preparedSelection(elements, task: "Click Back", shortlist: 2)

        #expect(shortReload.key != fullA.key)
        #expect(shortReload.key == shortReloadAgain.key)
        #expect(shortReload.key != shortBack.key)
        #expect(shortReload.indices.count == 2)
        #expect(shortReload.candidates.count == 2)
        #expect(shortReload.indices[0] == 2)
        #expect(shortReload.candidates[0].label == "Reload Page")
        #expect(shortReload.candidates[0].id == "A")
        #expect(shortReload.lines == prefixLines(shortReload.candidates))
        #expect(shortReload.key == cacheKey(shortReload.lines))
    }

    @Test func needsConfirmationActionEvaluatesFocusedLazily() {
        var probes = 0
        func probeFocused() -> FocusedField? {
            probes += 1
            return FocusedField(role: "AXTextArea", inPage: true)
        }
        let button = Element(id: "A", role: "AXButton", label: "Archive", x: 0, y: 0, width: 40, height: 20, enabled: true)
        // Call directly (outside #expect's argument-capture macro) to test @autoclosure laziness.
        let clickConfirm = needsConfirmationAction(task: "click archive", action: .click(element: button, x: 20, y: 10), frontAppName: "Mail", focused: probeFocused())
        let scrollConfirm = needsConfirmationAction(task: "scroll down", action: .scroll(direction: .down, amount: 1, at: nil), frontAppName: "Safari", focused: probeFocused())
        let tabConfirm = needsConfirmationAction(task: "press cmd+t", action: .press(KeyCombo(machine: "cmd+t")!), frontAppName: "Safari", focused: probeFocused())
        #expect(!clickConfirm)
        #expect(!scrollConfirm)
        #expect(!tabConfirm)
        #expect(probes == 0)

        // Pressing Return on a web page actually needs the focused field.
        let returnConfirm = needsConfirmationAction(task: "submit it", action: .press(KeyCombo(machine: "return")!), frontAppName: "Safari", focused: probeFocused())
        #expect(returnConfirm)
        #expect(probes == 1)
    }

    @Test func visionCacheRetainsMultipleEntriesLRU() {
        let cache = VisionCache(capacity: 2)
        let k1 = VisionCache.key(imageData: Data("img1".utf8), target: "a")
        let k2 = VisionCache.key(imageData: Data("img2".utf8), target: "b")
        let k3 = VisionCache.key(imageData: Data("img3".utf8), target: "c")

        cache.storeGround(k1, GroundPoint(y: 10, x: 20))
        cache.storeGround(k2, GroundPoint(y: 30, x: 40))
        // Touch k1 so k2 becomes least-recently used.
        #expect(cache.ground(k1)?.x == 20)
        cache.storeGround(k3, GroundPoint(y: 50, x: 60))

        #expect(cache.ground(k1)?.x == 20)
        #expect(cache.ground(k2) == nil)
        #expect(cache.ground(k3)?.x == 60)
    }

    @Test func visionROIRoundTripsToFullImageCoordinates() {
        let windowArea = CGRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5)
        let roi = visionRegionOfInterest(for: windowArea)!
        #expect(abs(roi.minX - 0.5) < 1e-9)
        #expect(abs(roi.minY - 0.5) < 1e-9)
        #expect(abs(roi.width - 0.5) < 1e-9)
        #expect(abs(roi.height - 0.5) < 1e-9)

        // Vision box (0.2, 0.22, 0.46, 0.26) inside ROI (0.5, 0.5, 0.5, 0.5)
        // maps back to full-image Vision box (0.6, 0.61, 0.23, 0.13) -> top-left y = 1 - 0.74 = 0.26.
        let mapped = fullImageTopLeftFrame(CGRect(x: 0.2, y: 0.22, width: 0.46, height: 0.26), roi: roi)
        #expect(abs(mapped.minX - 0.6) < 1e-9)
        #expect(abs(mapped.minY - 0.26) < 1e-9)
        #expect(abs(mapped.width - 0.23) < 1e-9)
        #expect(abs(mapped.height - 0.13) < 1e-9)
    }
}
