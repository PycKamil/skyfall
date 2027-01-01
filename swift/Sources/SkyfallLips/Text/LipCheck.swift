import Foundation

/// One reading of a clip, with the lip reader's own score (closer to 0 is better).
struct LipGuess: Sendable, Equatable {
    var text: String
    var score: Double
}

/// The second check of a lip reading: Skyfall's own model says how much sense a sentence makes. It never
/// writes a word. Numbers from 84 readings of 36 sentences by one person: it took exact readings from 25 to
/// 29, and none of the 22 it doubted was right, so a doubt is worth showing.
public enum LipCheck {
    public static let instructions = """
        You check sentences written by a lip-reading model. Say yes when the sentence is correct English that a person \
        would really say, for example a request to a computer. Say no when words are wrong, made up or do not belong \
        together. Reply with only yes or no.
        """
    /// Below this the reading is shown as unsure.
    static let doubt = 0.99
    /// A first guess this far ahead of the second is not compared with the others: one question, not five.
    static let clearLead = 0.2
    static let weight = 0.2
    /// The model may still have to load, which takes a minute on a Mac short of memory. The reading does not wait for that.
    static let patience: Duration = .seconds(3)

    /// How much sense each sentence makes, 0 to 1; nil when there is no model to ask.
    public typealias Sense = @Sendable ([String]) async -> [Double]?

    /// The guess to show and whether it is sure; nil when the model gave no answer.
    static func choose(_ guesses: [LipGuess], sense: Sense) async -> (text: String, sure: Bool)? {
        guard let first = guesses.first else { return nil }
        let isClear = guesses.count < 2 || first.score - guesses[1].score >= clearLead
        let asked = isClear ? [first] : Array(guesses.prefix(5))
        guard let answers = await sense(asked.map(\.text)), answers.count == asked.count, answers.allSatisfy(\.isFinite) else { return nil }
        let marks = zip(asked, answers).map { $0.score + weight * log(max($1, 1e-4)) }
        let best = marks.indices.dropFirst().reduce(0) { marks[$1] > marks[$0] ? $1 : $0 }
        return (asked[best].text, answers[best] >= doubt)
    }

    /// With the check when it answers, else by the rules in `LipText`. App names are written as they are in any case.
    static func best(
        of guesses: [LipGuess], apps: [String], sense: Sense?, patience: Duration = patience
    ) async -> (text: String, sure: Bool) {
        var checked: (text: String, sure: Bool)?
        if let sense { checked = await choose(guesses) { await answer(to: $0, sense: sense, patience: patience) } }
        return (LipText.best(of: checked.map { [$0.text] } ?? guesses.map(\.text), apps: apps), checked?.sure ?? true)
    }

    /// The model's answer, or nil when it takes longer than `patience`.
    private static func answer(to sentences: [String], sense: @escaping Sense, patience: Duration) async -> [Double]? {
        let (answers, first) = AsyncStream.makeStream(of: [Double]?.self)
        let asking = Task { first.yield(await sense(sentences)) }
        let limit = Task {
            try? await Task.sleep(for: patience)
            first.yield(nil)
        }
        defer {
            asking.cancel()
            limit.cancel()
        }
        for await answer in answers { return answer }
        return nil
    }
}
