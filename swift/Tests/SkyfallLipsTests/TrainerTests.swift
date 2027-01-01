import MLX
import Testing
@testable import SkyfallLips

@Test func smoothedLossIsTorchs() {
    // Two classes at 3 : 1. 0.9 * ln(4/3) + 0.1 * (ln(4/3) + ln 4) / 2.
    let scores = MLXArray([Float(1.0986123), 0], [1, 2])
    #expect(abs(smoothedLoss(scores, MLXArray([Int32(0)])).item(Float.self) - 0.34261) < 1e-4)
}

@Test func slopesAreShortenedTogetherOnlyWhenTooLong() {
    let slopes = [MLXArray([Float(3)]), MLXArray([Float(4)])]
    let short = clipped(slopes, to: 2.5).map { $0.item(Float.self) }
    #expect(abs(short[0] - 1.5) < 1e-4 && abs(short[1] - 2) < 1e-4)
    #expect(clipped(slopes, to: 50).map { $0.item(Float.self) } == [3, 4])
}

@Test func firstAdamWStepIsTheRateAndTheDecay() {
    var values = [MLXArray([Float(1)])]
    var optimizer = AdamW(rate: 3e-4, shapes: values)
    optimizer.update(&values, [MLXArray([Float(0.5)])])
    #expect(abs(values[0].item(Float.self) - 0.999697) < 1e-6)
    // Second step, slope 0: mean 0.045 / 0.19, square 0.00024975 / 0.001999.
    optimizer.update(&values, [MLXArray([Float(0)])])
    #expect(abs(values[0].item(Float.self) - (0.999697 - 0.000003 - 3e-4 * 0.236842 / 0.353465)) < 1e-6)
}
