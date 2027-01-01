import Testing
@testable import SkyfallLips

@Suite struct LipCheckTests {
    private func choose(_ guesses: [(String, Double)], _ sense: [String: Double]) async -> (text: String, sure: Bool)? {
        await LipCheck.choose(guesses.map { LipGuess(text: $0.0, score: $0.1) }) { $0.map { sense[$0] ?? 0 } }
    }

    @Test func aSensibleCloseSecondWins() async {
        let read = await choose(
            [("find a resume for apple pie", -0.50), ("find a recipe for apple pie", -0.55)],
            ["find a resume for apple pie": 0.2, "find a recipe for apple pie": 0.999])
        #expect(read?.text == "find a recipe for apple pie")
        #expect(read?.sure == true)
    }

    @Test func aClearFirstGuessIsAskedAboutAlone() async {
        let read = await LipCheck.choose([LipGuess(text: "scroll up", score: -0.1), LipGuess(text: "scroll out", score: -0.9)]) {
            $0 == ["scroll up"] ? [1] : nil
        }
        #expect(read?.text == "scroll up")
        #expect(read?.sure == true)
    }

    @Test func nonsenseIsMarked() async {
        let read = await choose([("bring a throw up after watching me", -1.0)], ["bring a throw up after watching me": 0.1])
        #expect(read?.sure == false)
    }

    @Test func noModelNoAnswer() async {
        #expect(await LipCheck.choose([LipGuess(text: "scroll up", score: -0.1)]) { _ in nil } == nil)
        #expect(await choose([], [:]) == nil)
    }

    @Test func withoutAModelTheRulesChoose() async {
        let guesses = [LipGuess(text: "oh but the mail", score: -0.3), LipGuess(text: "open savari", score: -0.4)]
        let read = await LipCheck.best(of: guesses, apps: ["Safari"], sense: nil)
        #expect(read.text == "open Safari" && read.sure)
        let doubted = await LipCheck.best(of: guesses, apps: ["Safari"]) { $0.map { _ in 0.1 } }
        #expect(!doubted.sure)
    }

    @Test func aSlowModelIsNotWaitedFor() async {
        let started = ContinuousClock.now
        let read = await LipCheck.best(of: [LipGuess(text: "open savari", score: -0.1)], apps: ["Safari"], sense: { _ in
            try? await Task.sleep(for: .seconds(20))
            return [0.1]
        }, patience: .milliseconds(50))
        #expect(read.text == "open Safari" && read.sure)
        #expect(ContinuousClock.now - started < .seconds(5))
    }
}
