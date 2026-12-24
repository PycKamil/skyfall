#!/usr/bin/env bash
# Regenerate the speech that VoicePipelineTests reads: bench/voice/echo-reply.wav
# and bench/voice/clips/. These files are committed, so they are made with
# Kokoro (Apache-2.0) and not with the macOS system voices.
#
#   scripts/make_voice_clips.sh [kokoro-directory]
#
# The directory is the unpacked `[tts]` archive of config/models.lock; the
# default is where Settings > Models installs it. Needs the sherpa-onnx tools
# in models/voice/sherpa-onnx (see bench/voice/ASSETS.md).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
kokoro="${1:-$HOME/Library/Application Support/Skyfall/models/voice/kokoro-multi-lang-v1_1}"
tts="$(echo "$root"/models/voice/sherpa-onnx/*/bin/sherpa-onnx-offline-tts)"
[ -f "$kokoro/model.onnx" ] || { echo "no Kokoro model in $kokoro" >&2; exit 1; }
[ -x "$tts" ] || { echo "no sherpa-onnx-offline-tts in models/voice/sherpa-onnx" >&2; exit 1; }
mkdir -p "$root/bench/voice/clips"

python3 - "$root/bench/voice" "$kokoro" "$tts" <<'EOF'
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

out, kokoro, tts = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
RATE = 16000

REPLY = (
    "Here is the plan. First, we capture a screenshot and build an accessibility tree from the "
    "frontmost application. Next, the decision cascade looks for a rule match, and if nothing "
    "matches we fall through to the vision model. The proposed action is shown in preview mode, "
    "so you can confirm it before anything is injected."
)
# File -> what is said, one entry per request, with a pause in between.
CLIPS = {
    "clips/stop.wav": ["Stop."],
    "clips/yes.wav": ["Yes."],
    "clips/no.wav": ["No."],
    "clips/close-named-window.wav": ["Close this Activity Monitor window."],
    "clips/open-and-add.wav": ["Open Calculator and add two and two."],
    "clips/two-requests.wav": ["Scroll down.", "Go back."],
}


def silence(seconds):
    return bytes(2 * int(RATE * seconds))


def speech(text):
    with tempfile.TemporaryDirectory() as tmp:
        raw, wav = Path(tmp) / "raw.wav", Path(tmp) / "16k.wav"
        subprocess.run(
            [tts, f"--kokoro-model={kokoro}/model.onnx", f"--kokoro-voices={kokoro}/voices.bin",
             f"--kokoro-tokens={kokoro}/tokens.txt",
             f"--kokoro-lexicon={kokoro}/lexicon-us-en.txt,{kokoro}/lexicon-zh.txt",
             "--sid=0", "--num-threads=4", f"--output-filename={raw}", text],
            check=True, capture_output=True)
        subprocess.run(["afconvert", "-f", "WAVE", "-d", f"LEI16@{RATE}", "-c", "1", raw, wav], check=True)
        with wave.open(str(wav)) as file:
            return file.readframes(file.getnframes())


def save(name, pcm):
    with wave.open(str(out / name), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(pcm)
    print(f"{name}: {len(pcm) / 2 / RATE:.1f} s")


save("echo-reply.wav", speech(REPLY))
for name, requests in CLIPS.items():
    save(name, silence(0.5) + silence(1.5).join(speech(text) for text in requests) + silence(1.0))
EOF
