import Foundation
import MLX

/// Learns adapters for one face. The recipe is SkySilent's (MIT), after batanus/lip-dictation:
/// rank 8 on every linear layer of the encoder, everything else frozen, one clip per step.
final class Trainer {
    struct Example {
        var lip: MLXArray, tokens: [Int]
    }

    static let rank = 8
    private let flare: Flare
    private var values: [MLXArray] // a and b of each layer in turn
    private var optimizer: AdamW

    init(flare: Flare, seed: UInt64) {
        self.flare = flare
        let keys = MLXRandom.split(key: MLXRandom.key(seed), into: Flare.adapterNames.count)
        values = zip(Flare.adapterNames, keys).flatMap { name, key in
            let (inputs, outputs) = flare.size(of: name)
            return [MLXRandom.normal([Self.rank, inputs], key: key) / Float(inputs).squareRoot(), MLXArray.zeros([outputs, Self.rank])]
        }
        optimizer = AdamW(rate: 3e-4, shapes: values)
        eval(values)
    }

    var adapters: Adapters { Self.named(values) }

    private static func named(_ values: [MLXArray]) -> Adapters {
        var named: Adapters = [:]
        for (i, name) in Flare.adapterNames.enumerated() { named[name] = (values[2 * i], values[2 * i + 1]) }
        return named
    }

    /// One step on one clip; returns its loss before the step.
    func step(_ example: Example) -> Float {
        let start = flare.encoderInput(example.lip)
        eval(start) // the front ends do not learn: nothing is kept for them
        let flare = self.flare
        let input = MLXArray(([Flare.eos] + example.tokens).map(Int32.init), [1, example.tokens.count + 1])
        let target = MLXArray((example.tokens + [Flare.eos]).map(Int32.init), [example.tokens.count + 1])
        let losses = valueAndGrad({ (values: [MLXArray]) -> [MLXArray] in
            let encoded = flare.encoderLayers(start, adapters: Self.named(values))
            let scores = flare.decoderLogits(tokens: input, memory: flare.memory(encoded))
            return [smoothedLoss(scores.squeezed(axis: 0), target)]
        }, argumentNumbers: Array(values.indices))
        let (loss, slopes) = losses(values)
        optimizer.update(&values, clipped(slopes, to: 5))
        eval(values + optimizer.state + loss)
        return loss[0].item(Float.self)
    }
}

/// Cross-entropy averaged over the tokens; a tenth of the target is spread over all classes, as torch's label_smoothing=0.1.
/// scores: [L, classes], target: [L].
func smoothedLoss(_ scores: MLXArray, _ target: MLXArray, smoothing: Float = 0.1) -> MLXArray {
    let logs = scores - logSumExp(scores, axis: -1, keepDims: true)
    let right = takeAlong(logs, target.expandedDimensions(axis: 1), axis: 1).squeezed(axis: 1)
    return -((1 - smoothing) * right + smoothing * logs.mean(axis: 1)).mean()
}

/// All slopes made smaller by the same factor when their common length is over the limit.
func clipped(_ slopes: [MLXArray], to limit: Float) -> [MLXArray] {
    let length = sqrt(slopes.map { $0.square().sum() }.reduce(MLXArray(Float(0)), +))
    let factor = minimum(limit / (length + 1e-6), 1)
    return slopes.map { $0 * factor }
}

/// AdamW as in torch: decay first, then the step, with bias correction.
struct AdamW {
    let rate: Float
    private var mean: [MLXArray], square: [MLXArray], steps = 0
    var state: [MLXArray] { mean + square }

    init(rate: Float, shapes: [MLXArray]) {
        self.rate = rate
        mean = shapes.map { MLXArray.zeros($0.shape) }
        square = mean
    }

    mutating func update(_ values: inout [MLXArray], _ slopes: [MLXArray]) {
        steps += 1
        let fix1 = Float(1 - pow(0.9, Double(steps))), fix2 = Float(1 - pow(0.999, Double(steps)))
        for i in values.indices {
            mean[i] = 0.9 * mean[i] + 0.1 * slopes[i]
            square[i] = 0.999 * square[i] + 0.001 * slopes[i].square()
            values[i] = values[i] * (1 - rate * 0.01) - rate * (mean[i] / fix1) / (sqrt(square[i] / fix2) + 1e-8)
        }
    }
}
