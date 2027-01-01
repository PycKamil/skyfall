# Pointing at controls on screenshots

`skyfall bench pointing` shows the model a screenshot, asks it to point at one
control and counts the points that land on it. It measures the last step a
click can take, used when neither the accessibility tree nor the text on the
screen has the target. It says nothing about the steps before it, so it is not
a success rate for clicks in Skyfall.

```sh
scripts/fetch_pointing.py          # 301 screenshots, 420 MB, once
swift/.build/release/skyfall bench pointing --verbose
swift/.build/release/skyfall bench pointing --model other.litertlm --label other --out other.json
```

The picture and the words are prepared as in the cascade: a JPEG at most 1440
pixels wide, and the request after `normalizePhrase`.

## Results

Points that landed on the control, on an M4 Pro, one model at a time under
`scripts/memguard.sh` (2026-12-26):

| set | cases | Gemma 1.0 | Gemma 1.1 | small pointer (256M) |
|---|---:|---:|---:|---:|
| `uipad` | 31 | 18 | 17 | 27 |
| `screenspot-v2` | 120 | 62 | 79 | 97 |
| `osworld-g` | 100 | 4 | 10 | 30 |
| `screenspot-pro` | 90 | 0 | 2 | 16 |
| no point given, all sets | 341 | 80 | 9 | 0 |
| median time | | 694 ms | 663 ms | 828 ms |

The small pointer is
[SmolVLM-256M-GUI-Grounding-CoreML](https://huggingface.co/avinash2468/SmolVLM-256M-GUI-Grounding-CoreML),
one look for each request. Its author scored it on these datasets before. It
looks at more of the picture than Gemma (up to 2048 pixels wide, in tiles), which
is why it is not faster for its size. Its peak memory footprint is 0.7 GB, that
of Gemma 1.1 is 1.3 GB (`/usr/bin/time -l`).

`osworld-g` and `screenspot-pro` are hard: most of their controls are under 40
pixels in the picture the model gets. Every answer is in
[pointing-1.0.json](../results/pointing-1.0.json),
[pointing-1.1.json](../results/pointing-1.1.json) and
[pointing-small-pointer.json](../results/pointing-small-pointer.json).

## Cases

Four sets, reported apart and never added up. No screenshot is in this repository; they are
downloaded from their publishers at a pinned revision and checked by SHA-256.

| set | what it is | cases | licence of the dataset |
|---|---|---:|---|
| `uipad` | [UiPad](https://huggingface.co/datasets/macpaw-research/UiPad), test split: every question about where to click with a usable box | 31 | MIT |
| `screenspot-v2` | [ScreenSpot-v2](https://huggingface.co/datasets/OS-Copilot/ScreenSpot-v2), computer screens of any system: 120 of 334 | 120 | Apache-2.0 |
| `osworld-g` | [OSWorld-G](https://github.com/xlang-ai/OSWorld-G), mostly Linux: 100 of the 469 with a box | 100 | Apache-2.0 |
| `screenspot-pro` | [ScreenSpot-Pro](https://huggingface.co/datasets/likaixin/ScreenSpot-Pro), professional macOS software on large displays: ten for each of nine apps | 90 | MIT |

Only UiPad and ScreenSpot-Pro are macOS throughout; look at those two first. The
last three are samples, so their scores are not those datasets' official ones.
Each sample is the cases with the lowest SHA-256 of their id (for ScreenSpot-v2,
of picture name and request), not a choice by hand. One OSWorld-G request was
left out because `normalizePhrase` leaves nothing of it.

UiPad asks questions ("Where do I click to reload the page?"). They were turned
into requests ("Reload the page") by fixed rules; `question` keeps the original.
`kind` is the dataset's own label, `icon` or `text`. ScreenSpot-Pro is the hard
one: half of its targets are smaller than about 38 by 12 pixels in the picture
the model gets. The scores are also given by the size of the target.

## The small pointer

```bash
hf download avinash2468/SmolVLM-256M-GUI-Grounding-CoreML --local-dir small-pointer
skyfall bench pointing --pointer small-pointer
```

`--pointer DIR` scores the small pointer (`SmallPointer.swift`) instead of the
model. It gets the whole request, which it was trained on, where Gemma gets the
phrase the app makes of it. `skyfall act --pointer DIR` uses it for a request;
the app uses it when its folder is `small-pointer` in the folder of models
(`~/Library/Application Support/Skyfall/models`), and is unchanged without it.
The scores are of its first look: the second look decides whether the app offers
the point at all.

The pointing part was trained on neither UiPad nor Screen2AX-Tree. The second
look was trained on Screen2AX-Tree, without the screens that resemble UiPad's;
at least five apps are in both.

## Reading the numbers

- 31 cases are few: a difference of two or three is chance. Compare two models
  case by case (`results` in the JSON), not only by their totals.
- Skyfall's Gemma was trained on UiPad's *training* split, which is why only the
  test split is here. Another model may have seen these screenshots: say so when
  reporting it.
- An answer without a point is a miss, as it is in the app. `error` in the JSON
  keeps what the model said.
- Do not tune on these cases.

To add a set, add its pictures and cases to `cases.json` under a new `set`
name. `box` is left, top, right, bottom as a share of the picture.
