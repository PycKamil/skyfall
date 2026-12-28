# Third-party notices

Everything Skyfall links, dlopens or downloads at runtime, with its license.
Code and scripts in this repository are MIT (see `LICENSE`); the items below
are not.

## Swift package dependencies

| Package | License | Use |
|---|---|---|
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) (Apple, 1.5.0) | Apache-2.0 | The `skyfall` CLI and the app's command surface |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) (0.17.7) | Apache-2.0 | Core ML recognition, without the optional NeMo text-processing binary |
| [AppUpdater](https://github.com/mxcl/AppUpdater) (Max Howell, 4.2.2) | Unlicense | Updates from GitHub releases |
| [Version](https://github.com/mxcl/Version) (Max Howell, 2.2.4) | Apache-2.0 | Used by AppUpdater |
| [swift-aec3](https://github.com/PycKamil/swift-aec3) (0.1.0), WebRTC's echo canceller in Swift, written after [sonora-aec3](https://github.com/dignifiedquire/sonora) | BSD-3-Clause, [below](#swift-aec3-webrtc) | Takes what the Mac plays out of the microphone |

## Runtime libraries (bundled, pinned in `config/runtime.lock`)

| Library | Source | License |
|---|---|---|
| `liblitert-lm.dylib` | `litert-lm-nightly 0.21.0.dev20261217` (PyPI) | [Google AI Edge LiteRT](https://github.com/google-ai-edge/LiteRT) — Apache-2.0 |
| `libLiteRtDispatch_AppleCoreAI.dylib` | `ai-edge-litert-sdk-apple-coreai-nightly 2.6.0.dev20261218` (PyPI) | Apache-2.0 (Apple Core AI dispatch for LiteRT) |
| `libsherpa-onnx-c-api.dylib`, `libonnxruntime.dylib` | sherpa-onnx 2.0.4 macOS arm64 shared tarball (GitHub release) | [Apache-2.0](https://github.com/k2-fsa/sherpa-onnx/blob/v2.0.4/LICENSE) (bundles [onnxruntime](https://github.com/microsoft/onnxruntime), MIT) |

## Models (downloaded by onboarding or in Settings, pinned in `config/models.lock`)

| Model | License |
|---|---|
| [Gemma 4 E2B Skyfall](https://huggingface.co/KamilPyc/gemma-4-E2B-skyfall-coreai) (Core AI, 4k context), a fine-tune of `google/gemma-4-E2B-it-qat-mobile-transformers` | [Apache-2.0](https://huggingface.co/KamilPyc/gemma-4-E2B-skyfall-coreai#licence) |
| Parakeet TDT 0.6B v3 int8 (sherpa-onnx export) | CC-BY-4.0 (weights), Apache-2.0 (packaging) |
| [Qwen3-ASR 0.6B](https://github.com/QwenLM/Qwen3-ASR) int8 (optional multilingual speech recognition, sherpa-onnx export) | [Apache-2.0](https://github.com/QwenLM/Qwen3-ASR/blob/main/LICENSE) |
| [Peel Listen 1](https://huggingface.co/BananaPeelLabs/peel-listen-1) 71 MB int8 (optional English speech recognition), a fine-tune of [SpeedASR-v1-65M](https://huggingface.co/SpeedAudio261119/SpeedASR-v1-65M); `PeelText.swift` is a port of its text formatting | [Apache-2.0](https://huggingface.co/BananaPeelLabs/peel-listen-1/blob/main/LICENSE) |
| Silero VAD v5 | [MIT](https://github.com/snakers4/silero-vad/blob/master/LICENSE) |
| [Kokoro v1.1-zh](https://huggingface.co/hexgrad/Kokoro-82M-v1.1-zh) (optional spoken replies, sherpa-onnx export) | Apache-2.0; its [eSpeak NG](https://github.com/espeak-ng/espeak-ng) data GPL-3.0-or-later |

SHA-256 of every artifact above: `config/models.lock`, `config/runtime.lock`
and `bench/voice/ASSETS.md`.

## swift-aec3 (WebRTC)

```
Copyright (c) 2011, The WebRTC Project Authors. All rights reserved.
Copyright (c) 2016, Arun Raghavan and contributors. All rights reserved.
Copyright (c) 2026, dignifiedquire. All rights reserved.
Copyright (c) 2026, Kamil Pyć. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

  * Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.

  * Redistributions in binary form must reproduce the above copyright
    notice, this list of conditions and the following disclaimer in
    the documentation and/or other materials provided with the
    distribution.

  * Neither the name of Google nor the names of its contributors may
    be used to endorse or promote products derived from this software
    without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## System components (not distributed)

- macOS frameworks: ScreenCaptureKit, ApplicationServices (AX), Speech /
  SpeechAnalyzer, AVFoundation, AppKit, Combine.
- The `say`(1) system voices (Samantha, Daniel, Sandy) used to synthesize the
  540 voice fixtures in `bench/voice/` — regenerated locally by
  `scripts/make_voice_wavs.sh`, not distributed.

## Optional local voice setup

The three recognition models are derived from
[NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
(© NVIDIA Corporation). The original and the following adaptations are
licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).
FluidInference converted each adaptation to Core ML. Skyfall downloads those
conversions on request without modifying the weights.

- [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) by
  moondream (vik), full-precision post-training.
  [Core ML revision](https://huggingface.co/FluidInference/parakeet-ultra-coreml/tree/95eaa59a39d4394f047a4dc5cce480388a60d1b6)
- [Parakeet Redux](https://huggingface.co/moondream/parakeet-redux) by
  moondream (vik), retrained with ternary encoder weights.
  [Core ML revision](https://huggingface.co/FluidInference/parakeet-redux-coreml/tree/8c5ef97a29cd120dc76b354b3f22b7fec3b486f9)
- [Phonon-2](https://huggingface.co/FermionResearch/Phonon-2) by
  Fermion Research, quantization-aware retraining for English.
  [Core ML revision](https://huggingface.co/FluidInference/phonon-2-coreml/tree/1702fc22e76f203d5ca464cd5d3ef130a45ce2c0)
  · [Fermion Research attribution, changes and training data](licenses/Phonon-2-NOTICE.txt)

In the app, see `Contents/Resources/THIRD_PARTY_NOTICES.md` and the
adjacent `licenses` directory for the Phonon-2 notice, FluidAudio’s Apache
2.0 license and its third-party notices. These include fastcluster
(BSD-2-Clause). The dependency’s full notice collection also covers optional
components that Skyfall does not enable.
