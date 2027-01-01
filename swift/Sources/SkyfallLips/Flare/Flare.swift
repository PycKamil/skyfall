import Foundation
import MLX

/// What was learnt for one face: per linear layer two small matrices, `a` (8 x inputs) and `b` (outputs x 8).
typealias Adapters = [String: (a: MLXArray, b: MLXArray)]

/// FLARE Large (https://github.com/jxzhanggg/FLARE, MIT) as plain functions over its weights. One clip at a time.
final class Flare {
    static let width = 768, layerCount = 18, vocabulary = 1000
    static let heads = 12, keyHeads = 2, decoderLayers = 6, decoderHeads = 4
    static let eos = 2
    static let pad = 1
    static let adapterScale: Float = 2

    private var w: [String: MLXArray]
    private let positions: MLXArray

    convenience init(model: URL) throws {
        // The part that sees the whole face is in the file and is not used.
        try self.init(weights: try loadArrays(url: model).filter { !$0.key.hasPrefix("encoder.face.") }.mapValues { $0.asType(.float32) })
    }

    init(weights: [String: MLXArray]) throws {
        w = weights
        for name in ["encoder.lip.proj.weight", "encoder.layers.17.mlp2.down_proj.weight", "decoder.embed_tokens.weight"] {
            guard weights[name] != nil else { throw FlareError("no \(name): not a FLARE Large file") }
        }
        // MLX wants the channels last, in the weights of convolutions too.
        for (name, x) in weights {
            switch x.ndim {
            case 3: w[name] = x.transposed(0, 2, 1)
            case 4: w[name] = x.transposed(0, 2, 3, 1)
            case 5: w[name] = x.transposed(0, 2, 3, 4, 1)
            default: break
            }
        }
        let half = Self.width / 2
        let rates = exp(MLXArray(0..<half).asType(.float32) * Float(-log(10000.0) / Double(half - 1)))
        let angles = MLXArray(0..<600).asType(.float32).expandedDimensions(axis: 1) * rates.expandedDimensions(axis: 0)
        positions = concatenated([sin(angles), cos(angles)], axis: 1)
        eval(positions)
    }

    private func linear(_ x: MLXArray, _ name: String, _ adapters: Adapters? = nil) -> MLXArray {
        var y = matmul(x, w[name + ".weight"]!.T)
        if let bias = w[name + ".bias"] { y = y + bias }
        if let adapter = adapters?[name] { y = y + Self.adapterScale * matmul(matmul(x, adapter.a.T), adapter.b.T) }
        return y
    }
    private func norm(_ x: MLXArray, _ name: String, eps: Float) -> MLXArray {
        layerNorm(x, weight: w[name + ".weight"]!, bias: w[name + ".bias"]!, eps: eps)
    }
    private func rms(_ x: MLXArray, _ name: String) -> MLXArray {
        rmsNorm(x, weight: w[name + ".weight"]!, eps: 1e-6)
    }

    /// Written out: MLX 0.33.1 cannot train through its fused attention at these sizes.
    private func attention(_ q: MLXArray, _ k: MLXArray, _ v: MLXArray, mask: MLXArray? = nil) -> MLXArray {
        var scores = matmul(q, k.transposed(0, 1, 3, 2)) / Float(q.dim(3)).squareRoot()
        if let mask { scores = scores + mask }
        return matmul(softmax(scores, axis: -1), v)
    }

    // MARK: Pictures to features

    /// [T, 88, 88] normalised pictures -> [T, 768].
    func frontEnd(_ x: MLXArray) -> MLXArray {
        let root = "encoder.lip.resnet."
        let clip = x.reshaped(1, x.dim(0), 88, 88, 1)
        var h = conv3d(clip, w[root + "frontend3D.0.weight"]!, stride: [1, 4, 4], padding: [2, 0, 0])
        h = norm(h, root + "frontend3D.1", eps: 1e-6).squeezed(axis: 0)
        for stage in 0..<4 {
            if stage > 0 {
                let down = root + "trunk.downsample_layers.\(stage)."
                h = conv2d(norm(h, down + "0", eps: 1e-6), w[down + "1.weight"]!, stride: 2, padding: stage == 2 ? 1 : 0)
                h = h + w[down + "1.bias"]!
            }
            for block in 0..<2 {
                let name = root + "trunk.stages.\(stage).\(block)."
                var y = conv2d(h, w[name + "dwconv.weight"]!, padding: IntOrPair([3, 3, 2, 1][stage]), groups: h.dim(3))
                y = linear(norm(y + w[name + "dwconv.bias"]!, name + "norm", eps: 1e-6), name + "pwconv1")
                y = y * 0.5 * (1 + erf(y / Float(2).squareRoot())) // the exact GELU
                h = h + w[name + "gamma"]! * linear(y, name + "pwconv2")
            }
        }
        h = norm(h.mean(axes: [1, 2]), root + "trunk.norm", eps: 1e-6)
        return linear(h, "encoder.lip.proj")
    }

    /// FLARE can also hear and see the whole face. Those streams are zeros here. [1, T, 768].
    func encoderInput(_ lip: MLXArray) -> MLXArray {
        let zeros = MLXArray.zeros([lip.dim(0), Self.width])
        let x = norm(concatenated([zeros, zeros, frontEnd(lip)], axis: 1), "encoder.layer_norm", eps: 1e-5)
        return linear(x, "encoder.post_extract_proj").expandedDimensions(axis: 0)
    }

    // MARK: Encoder

    static let adapterNames = (0..<layerCount).flatMap { layer in
        (["q", "k", "v", "o"].map { "self_attn.\($0)_proj" }
            + ["mlp1", "mlp2"].flatMap { m in ["gate", "up", "down"].map { "\(m).\($0)_proj" } })
            .map { "encoder.layers.\(layer).\($0)" }
    }

    /// (inputs, outputs) of a linear layer.
    func size(of layer: String) -> (Int, Int) {
        let weight = w[layer + ".weight"]!
        return (weight.dim(1), weight.dim(0))
    }


    func encoderLayers(_ input: MLXArray, adapters: Adapters? = nil) -> MLXArray {
        let t = input.dim(1), part = Self.width / Self.heads
        let rates = exp(MLXArray(stride(from: 0, to: part, by: 2)).asType(.float32) * Float(-log(1_000_000.0) / Double(part)))
        let half = MLXArray(0..<t).asType(.float32).expandedDimensions(axis: 1) * rates.expandedDimensions(axis: 0)
        let angles = concatenated([half, half], axis: 1), c = cos(angles), s = sin(angles)
        func turned(_ x: MLXArray) -> MLXArray {
            let halves = split(x, parts: 2, axis: -1)
            return x * c + concatenated([-halves[1], halves[0]], axis: -1) * s
        }
        func feedForward(_ x: MLXArray, _ name: String) -> MLXArray {
            let gate = linear(x, name + ".gate_proj", adapters)
            return linear(gate * sigmoid(gate) * linear(x, name + ".up_proj", adapters), name + ".down_proj", adapters)
        }
        var x = input
        for layer in 0..<Self.layerCount {
            let name = "encoder.layers.\(layer)."
            x = x + 0.5 * feedForward(rms(x, name + "input_layernorm1"), name + "mlp1")

            var h = rms(x, name + "input_layernorm2")
            func split(_ which: String, _ heads: Int) -> MLXArray {
                linear(h, name + "self_attn.\(which)_proj", adapters).reshaped(1, t, heads, part).transposed(0, 2, 1, 3)
            }
            let q = turned(split("q", Self.heads)), k = turned(split("k", Self.keyHeads)), v = split("v", Self.keyHeads)
            h = attention(q, repeated(k, count: Self.heads / Self.keyHeads, axis: 1), repeated(v, count: Self.heads / Self.keyHeads, axis: 1))
            x = x + linear(h.transposed(0, 2, 1, 3).reshaped(1, t, Self.width), name + "self_attn.o_proj", adapters)

            h = linear(rms(x, name + "conv.net.0"), name + "conv.net.1")
            let halves = MLX.split(h, parts: 2, axis: -1)
            h = conv1d(halves[0] * sigmoid(halves[1]), w[name + "conv.net.4.conv.weight"]!, padding: 7, groups: Self.width)
            h = rms(h + w[name + "conv.net.4.conv.bias"]!, name + "conv.net.6")
            x = x + linear(h * sigmoid(h), name + "conv.net.8")

            x = x + 0.5 * feedForward(rms(x, name + "input_layernorm3"), name + "mlp2")
            x = rms(x, name + "post_layernorm")
        }
        return x
    }

    // MARK: Decoder

    /// The encoder's output as every decoder layer needs it; the same for all tokens of a clip.
    struct Memory { var layers: [(k: MLXArray, v: MLXArray)] }

    private func parted(_ x: MLXArray) -> MLXArray {
        x.reshaped(x.dim(0), x.dim(1), Self.decoderHeads, -1).transposed(0, 2, 1, 3)
    }

    func memory(_ encoded: MLXArray) -> Memory {
        Memory(layers: (0..<Self.decoderLayers).map {
            let name = "decoder.layers.\($0).encoder_attn."
            return (parted(linear(encoded, name + "k_proj")), parted(linear(encoded, name + "v_proj")))
        })
    }

    /// For every token the scores of the next one: [rows, L] -> [rows, L, 1000]. Every row starts with EOS.
    func decoderLogits(tokens: MLXArray, memory: Memory) -> MLXArray {
        let rows = tokens.dim(0), length = tokens.dim(1), embedding = w["decoder.embed_tokens.weight"]!
        let later = triu(MLXArray.full([length, length], values: MLXArray(-Float.infinity)), k: 1)
        func joined(_ x: MLXArray) -> MLXArray { x.transposed(0, 2, 1, 3).reshaped(rows, length, Self.width) }
        var x = embedding[tokens] + positions[(Self.pad + 1) ..< (Self.pad + 1 + length)]
        for (layer, sides) in memory.layers.enumerated() {
            let name = "decoder.layers.\(layer)."
            var h = norm(x, name + "self_attn_layer_norm", eps: 1e-5)
            let own = ["q", "k", "v"].map { parted(linear(h, name + "self_attn.\($0)_proj")) }
            h = attention(own[0], own[1], own[2], mask: later)
            x = x + linear(joined(h), name + "self_attn.out_proj")

            h = parted(linear(norm(x, name + "encoder_attn_layer_norm", eps: 1e-5), name + "encoder_attn.q_proj"))
            h = attention(h, sides.k, sides.v)
            x = x + linear(joined(h), name + "encoder_attn.out_proj")

            h = linear(norm(x, name + "final_layer_norm", eps: 1e-5), name + "fc1")
            x = x + linear(maximum(h, 0), name + "fc2")
        }
        return matmul(norm(x, "decoder.layer_norm", eps: 1e-5), embedding.T)
    }

    /// For the beam search: per row (all of one length) the log-probabilities of the next token.
    func nextLogProbs(_ rows: [[Int]], memory: Memory) -> [[Float]] {
        let length = rows[0].count
        let tokens = MLXArray(rows.flatMap { $0.map(Int32.init) }, [rows.count, length])
        let last = decoderLogits(tokens: tokens, memory: memory)[0..., length - 1]
        let flat = (last - logSumExp(last, axis: -1, keepDims: true)).asArray(Float.self)
        return (0..<rows.count).map { Array(flat[$0 * Self.vocabulary ..< ($0 + 1) * Self.vocabulary]) }
    }
}
