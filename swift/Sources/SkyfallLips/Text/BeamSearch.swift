import Foundation

struct Hypothesis: Sendable, Equatable {
    let tokens: [Int]
    let score: Float
    let logprob: Float

    init(tokens: [Int], score: Float, logprob: Float) {
        self.tokens = tokens
        self.score = score
        self.logprob = logprob
    }
}

private struct Candidate {
    let score: Float
    let src: Int
    let token: Int
}

/// FLARE's beam search, but runs the decoder on the
/// whole prefix each step (no cache). `logProbsForPrefixes` receives one token
/// sequence per live beam (each starting with EOS, id 2) and must return one
/// log-probability vector per beam (log_softmax over the vocabulary, last position).
func beamSearch(
    beam: Int = 10,
    maxLen: Int,
    minLen: Int = 1,
    logProbsForPrefixes: ([[Int]]) -> [[Float]]
) -> [Hypothesis] {
    precondition(beam > 0)
    precondition(maxLen >= 0)

    let eos = 2
    let pad = 1

    var tokens: [[Int]] = Array(repeating: [eos], count: beam)
    var scores: [Float] = Array(repeating: 0, count: beam)
    var finished: [Hypothesis] = []

    for step in 0...(maxLen) {
        let lprobsBatch = logProbsForPrefixes(tokens)
        precondition(lprobsBatch.count == tokens.count)
        let vocab = lprobsBatch.first?.count ?? 0
        precondition(vocab > eos)

        var candidates: [Candidate] = []
        candidates.reserveCapacity(tokens.count * vocab)

        for beamIndex in 0..<tokens.count {
            let lprobs = lprobsBatch[beamIndex]
            precondition(lprobs.count == vocab)
            if step == 0 && beamIndex > 0 {
                continue
            }
            for token in 0..<vocab {
                var lp = lprobs[token]
                if token == pad {
                    lp = -.infinity
                }
                if step >= maxLen {
                    if token == eos {
                        // keep the EOS logprob as-is (after PAD rule it's already fine)
                    } else {
                        lp = -.infinity
                    }
                }
                if step < minLen && token == eos {
                    lp = -.infinity
                }
                let total = scores[beamIndex] + lp
                candidates.append(Candidate(score: total, src: beamIndex, token: token))
            }
        }

        let topK = min(2 * beam, candidates.count)
        // Partial selection is enough, but sort is simple and small (vocab 1000 * beam 10).
        let top = candidates.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.src != b.src { return a.src < b.src }
            return a.token < b.token
        }.prefix(topK)

        var keepSrc: [Int] = []
        var keepTok: [Int] = []
        var keepScore: [Float] = []
        keepSrc.reserveCapacity(beam)
        keepTok.reserveCapacity(beam)
        keepScore.reserveCapacity(beam)

        var rank = 0
        for cand in top {
            if cand.score == -.infinity {
                break
            }
            if cand.token == eos {
                if rank < beam {
                    let hypTokens = Array(tokens[cand.src].dropFirst()) // drop initial EOS
                    let norm = Float(step + 1)
                    finished.append(Hypothesis(tokens: hypTokens, score: cand.score / norm, logprob: cand.score))
                }
            } else if keepSrc.count < beam {
                keepSrc.append(cand.src)
                keepTok.append(cand.token)
                keepScore.append(cand.score)
            }
            rank += 1
            if keepSrc.count >= beam && finished.count >= beam {
                // We have enough of both; continuing doesn't change outcome.
            }
        }

        if finished.count >= beam || keepSrc.isEmpty || step >= maxLen {
            break
        }

        while keepSrc.count < beam {
            keepSrc.append(keepSrc.last!)
            keepTok.append(keepTok.last!)
            keepScore.append(-.infinity)
        }

        var newTokens: [[Int]] = []
        var newScores: [Float] = []
        newTokens.reserveCapacity(beam)
        newScores.reserveCapacity(beam)
        for i in 0..<beam {
            var seq = tokens[keepSrc[i]]
            seq.append(keepTok[i])
            newTokens.append(seq)
            newScores.append(keepScore[i])
        }
        tokens = newTokens
        scores = newScores
    }

    return finished.sorted { a, b in
        if a.score != b.score { return a.score > b.score }
        return a.logprob > b.logprob
    }.prefix(beam).map { $0 }
}
