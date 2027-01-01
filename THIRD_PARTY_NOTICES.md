# Third-party notices

Everything Skyfall links, dlopens or downloads at runtime, with its license.
Code and scripts in this repository are MIT (see `LICENSE`); the items below
are not.

## Swift package dependencies

| Package | License | Use |
|---|---|---|
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) (Apple, 1.5.0) | Apache-2.0 | The `skyfall` CLI and the app's command surface |
| [AppUpdater](https://github.com/mxcl/AppUpdater) (Max Howell, 4.2.2) | Unlicense | Updates from GitHub releases |
| [Version](https://github.com/mxcl/Version) (Max Howell, 2.2.4) | Apache-2.0 | Used by AppUpdater |
| [swift-aec3](https://github.com/PycKamil/swift-aec3) (0.1.0), WebRTC's echo canceller in Swift, written after [sonora-aec3](https://github.com/dignifiedquire/sonora) | BSD-3-Clause, [below](#swift-aec3-webrtc) | Takes what the Mac plays out of the microphone |
| [MLX Swift](https://github.com/ml-explore/mlx-swift) (0.33.1) with MLX and MLX C | MIT, [below](#lip-reading) | Runs the lip reading model. It contains [fmt](https://github.com/fmtlib/fmt) (MIT), [JSON for Modern C++](https://github.com/nlohmann/json) (MIT), Apple's metal-cpp ([Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0)) and [PocketFFT](https://github.com/mreineck/pocketfft) (BSD-3-Clause) |
| [swift-numerics](https://github.com/apple/swift-numerics) (Apple, 1.1.1) | Apache-2.0 | Used by MLX Swift |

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
| [FLARE](https://github.com/jxzhanggg/FLARE) Large (optional lip reading, fetched from its authors' page) | MIT, [below](#lip-reading) |

SHA-256 of every artifact above: `config/models.lock`, `config/runtime.lock`
and `bench/voice/ASSETS.md`. FLARE's is in `swift/Sources/SkyfallLips/Flare/WeightsFetch.swift`.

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

## Lip reading

`swift/Sources/SkyfallLips` is written after these projects:

- [FLARE](https://github.com/jxzhanggg/FLARE) (MIT): the network, its tokenizer and its dictionary.
- [LipFlow](https://github.com/amywork777/lipflow) (MIT): lining up the mouth.
- [SkySilent](https://github.com/HS1CMU/SkySilent) (MIT) and
  [lip-dictation](https://github.com/batanus/lip-dictation) (MIT): how it learns one person's lips.
- [silent-dictation](https://github.com/KeWang0622/silent-dictation) ([Apache-2.0](https://github.com/KeWang0622/silent-dictation/blob/main/LICENSE)):
  practice recordings and how they are varied. Copyright 2026 Ke Wang and Silent Dictation contributors.

```
Copyright (c) 2026 Jing-Xuan Zhang (FLARE)
Copyright (c) 2026 Amy Zhou (LipFlow)
Copyright (c) 2026 Heath Sun (SkySilent)
Copyright (c) 2026 lip-dictation contributors
Copyright (c) 2023 ml-explore (MLX Swift, MLX C)
Copyright (c) 2023 Apple Inc. (MLX)
Copyright (c) 2012 - present, Victor Zverovich and {fmt} contributors
Copyright (c) 2013-2022 Niels Lohmann (JSON for Modern C++)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

PocketFFT:

```
Copyright (C) 2010-2018 Max-Planck-Society
All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.
* Redistributions in binary form must reproduce the above copyright notice, this
  list of conditions and the following disclaimer in the documentation and/or
  other materials provided with the distribution.
* Neither the name of the copyright holder nor the names of its contributors may
  be used to endorse or promote products derived from this software without
  specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## System components (not distributed)

- macOS frameworks: ScreenCaptureKit, ApplicationServices (AX), Speech /
  SpeechAnalyzer, AVFoundation, AppKit, Combine.
- The `say`(1) system voices (Samantha, Daniel, Sandy) used to synthesize the
  540 voice fixtures in `bench/voice/` — regenerated locally by
  `scripts/make_voice_wavs.sh`, not distributed.