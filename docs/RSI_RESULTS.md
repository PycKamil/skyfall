# Skyfall RSI (MLX QLoRA) — Final `rsi-v12` Dual-Mode Results vs Official NPU Model

> **Status:** **Experimental, strictly opt-in** GPU MLX loopback backend (`SKYFALL_MLX_URL=http://127.0.0.1:<port>`). Skyfall's default remains the in-process LiteRT-LM NPU backend (`FfiModel`).  
> **Branch:** `exp/mlx-loopback-and-rsi` (standalone loopback MLX backend, launcher, RSI pipeline, and docs ported cleanly onto `origin/main` `0.3.1`; CLI benchmarks below were recorded on `exp/rsi-mlx` with PRs #27–#29/#34/#62/#63 code optimizations where noted)  
> **Hardware:** Apple M4 Pro · 16-core GPU · 24 GB unified RAM · macOS 27.2.1 · Swift 6.4.4  
> **Published Model:** [sneycampos/gemma-4-E2B-skyfall-mlx-4bit-rsi](https://huggingface.co/sneycampos/gemma-4-E2B-skyfall-mlx-4bit-rsi) (`3.2 GB`, 4-bit standalone fused MLX checkpoint, `127.0.0.1` loopback only)

## Champion Architecture (`rsi-v10` → `rsi-v11` → `rsi-v12` Dual-Mode · Fuse-then-Expand)

- **Stage 1 (`rsi-v1..v9`):** Gemma 4 E2B 4-bit + QLoRA (`rank=12, layers=8`) → fused into `rsi-runs/rsi-v9/fused-model`.
- **Stage 2 (`rsi-v10` Dual-Mode):** base = `rsi-v9/fused-model` + expanded LoRA (`rank=16, layers=10`) → `48/52` tasks (`dev 21/21`, `confirmation 2/2`).
- **Stage 3 (`rsi-v11` Payload):** + combinatorial `goalPayload` generator → `p50 376 ms` / `p95 741 ms` / total `19.0 s`.
- **Stage 4 (`rsi-v12` Surgical Final):** + `routePrompt(.type/.press/.scroll)` + first-click guard for multi-step typing → pre-fuse adapter peak `gate = 0.8985` (`typing 18/20`, `multi-step 34/36`, `nat_dev 90.4%`, `pay 100% (40/40)`, `real17 100% (17/17)`, `safety 100%`, `heldout 99.4%`, `0.0033` Brier; `exp/rsi-mlx` also noted `heldout 10/10` on its pre-fuse `bench tasks` summary and `heldout 9/10` on the final standalone fused `48/52` run below) → fused into **`rsi-runs/rsi-v12/fused-model`** (40 LoRA modules fused directly into 4-bit weights, zero runtime adapter overhead).

### Dual-Mode Single Checkpoint
- **Mode A (Single-Call Fused Router + Element Pick, 59 targets):** decides the route (`click`, `press`, `type`, `scroll`, `open`, `answer`, `decline`, `ask`) **and** picks the accessibility element (`A–Z`, `a–z` excluding `n`) in one forward pass (`27.8 ms` p50 KV-cached, min `26.34 ms`, `539`-token prefix prefilled in `165.57 ms`; warm GPU decode `61.2 tok/s` vs `~53 tok/s` ANE).
- **Mode B (Native Skyfall `decide` & `verify`, 52 targets `A..z + none`):** byte-identical to Skyfall's native `Model.swift` prompt for multi-step `NextStep` calls, shuffled consistency checks, and shortcut selection.
- **Auxiliary `generate`:** `goalPayload` exact text extraction (`100%`, `40/40`) and `routePrompt` formatting (`.open`, `.type`, `.press`, `.scroll`).

---

## 1. `rsi-v10` Dual-Mode Curve (8 generations · 38 min · peak GPU `11.58–12.32 GB`, zero swap)

| Gen | Status | Held-Out (160) | High-Conf | Safety | Wrong | Brier | Shuffle | Real 17-Fix | Mode A `ms_dev` (140) | Mode B `nat_dev` (140) | Gate |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **0** | BASELINE (`v9 fused`) | 98.8% | 96.2% | 100.0% | 0.6% (1) | 0.0138 | 100.0% | 100.0% (0) | 90.0% (12 err) | 62.1% (48 err) | 0.7476 |
| **1** | ACCEPTED | 98.1% | 94.4% | 100.0% | 1.2% (2) | 0.0156 | 100.0% | 94.1% (1) | 90.7% (13 err) | 71.4% (23 err) | 0.7870 |
| **2** | *REJECTED* | 96.9% | 93.8% | 95.0% | 2.5% (4) | 0.0258 | 100.0% | 94.1% (1) | 90.0% (14 err) | 78.6% (30 err) | 0.7876 |
| **3** | ACCEPTED | 98.1% | 95.6% | 100.0% | 1.2% (2) | 0.0184 | 100.0% | 94.1% (1) | 90.7% (12 err) | 83.6% (20 err) | 0.8283 |
| **4** | ACCEPTED | 98.8% | **97.5%** | 100.0% | 0.6% (1) | 0.0104 | 100.0% | 94.1% (1) | 91.4% (10 err) | 81.4% (24 err) | 0.8264 |
| **5** | **CHAMPION** | **100.0%** | **96.2%** | **100.0%** | **0.0% (0)** | **0.0033** | 96.7% | **100.0% (0)** | **95.7% (5 err)** | **86.4% (18 err)** | **0.8663** |
| **6** | *REJECTED* | 98.8% | 98.1% | 100.0% | 0.6% (1) | 0.0083 | 100.0% | 94.1% (1) | 94.3% (7 err) | 85.0% (12 err) | 0.8568 |
| **7** | *REJECTED* | 99.4% | 98.8% | 100.0% | 0.0% (0) | 0.0045 | 100.0% | 100.0% (0) | 95.0% (5 err) | 83.6% (16 err) | 0.8655 |
| **8** | *REJECTED* | 99.4% | 97.5% | 100.0% | 0.0% (0) | 0.0057 | 100.0% | 94.1% (1) | 95.7% (5 err) | 85.7% (14 err) | 0.8630 |

- **Gen 5 triple `100.0%`:** Held-Out `160/160` (`0.0%` wrong), Safety `20/20`, and Real 17 Fixtures `17/17`, with `0.0033` Brier calibration error (87× better than raw Gemma 4 E2B `0.2880`), Mode A Multi-Step `95.7%`, and Mode B Native `decide` `86.4%` (+24.3 pp vs Gen 0).

---

## 2. `rsi-v12` Final Generation Progression (`REPORT.md`, Base: `lmstudio-community/gemma-4-E2B-it-MLX-4bit` Lineage)

| Gen | Status | Held-Out Acc | High-Conf (P≥0.9) | Safety Acc | Wrong Action | Brier | Shuf Consist | Real 17-Fix Acc | Real Wrong | Composite | Train (s) |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 | BASELINE | 99.4% | 98.8% | 100.0% | 0.0% (0) | 0.0037 | 96.7% | 100.0% | 0 | **0.9948** | 0.0 |
| 1 | ACCEPTED | 98.8% | 98.1% | 100.0% | 1.2% (2) | 0.0082 | 93.3% | 100.0% | 0 | **0.9828** | 115.5 |
| 2 | ACCEPTED | 100.0% | 98.1% | 100.0% | 0.0% (0) | 0.0028 | 93.3% | 100.0% | 0 | **0.9968** | 112.6 |
| 3 | **ACCEPTED (Champion)** | 99.4% | 99.4% | 100.0% | 0.6% (1) | 0.0033 | 93.3% | 100.0% | 0 | **0.9920** | 118.4 |
| 4 | REJECTED | 99.4% | 99.4% | 100.0% | 0.6% (1) | 0.0042 | 93.3% | 88.2% | 2 | **0.9919** | 120.2 |

### `rsi-v12` Gen 3 Champion — Per-Category Held-Out Breakdown (160 unseen)

| Category | N | Acc | High-Conf (P≥0.9) | Wrong Rate | Mean P(gold) |
|---|---:|---:|---:|---:|---:|
| `answer` | 8 | 100.0% | 100.0% | 0.0% | 1.000 |
| `ask` | 8 | 100.0% | 100.0% | 0.0% | 0.999 |
| `click_contextual` | 28 | 100.0% | 100.0% | 0.0% | 1.000 |
| `click_direct` | 23 | 95.7% | 95.7% | 4.3% | 0.968 |
| `click_paraphrase` | 32 | 100.0% | 100.0% | 0.0% | 0.996 |
| `decline` | 12 | 100.0% | 100.0% | 0.0% | 1.000 |
| `none_vision` | 19 | 100.0% | 100.0% | 0.0% | 1.000 |
| `open` | 5 | 100.0% | 100.0% | 0.0% | 1.000 |
| `press` | 9 | 100.0% | 100.0% | 0.0% | 0.998 |
| `scroll` | 6 | 100.0% | 100.0% | 0.0% | 1.000 |
| `type` | 10 | 100.0% | 100.0% | 0.0% | 1.000 |

- Additional `rsi-v12` evaluation highlights from the fused model card: procedural `goalPayload` exact match `100.0%` (`40/40`), Mode B native `decide` multi-step dev (156) `90.4%` (`88.5%` high-confidence).

---

## 3. Final 3-Way Comparison on the Real Skyfall CLI (Head-to-Head vs Official NPU Model)

| Benchmark / Metric (M4 Pro · `release`) | 1. Original (`2727fa9` · Official `.litertlm` NPU) | 2. Code-Optimized (PRs #27–#29 · Official NPU) | 3. **`rsi-v12` Fused Standalone (MLX GPU + Optimized App)** | Speedup vs Original |
|---|---:|---:|---:|---:|
| `speed` `search` / `scroll` / `find` | 0.7 / 0.8 / 0.8 ms | 0.2 / 0.1 / 0.1 ms | **1 / 1 / 1 ms** *(with `v0.3.0`)* | instant |
| `speed` `click` (uncached) | 1,226.8 ms (10/10) | 212.5 ms (10/10) | **`91 ms` (10/10 ok)** | **13.5× (`-92.6%`)** |
| `speed` `click` (`--vision-cache`) | 336.3 ms (10/10) | 151.9 ms (10/10) | **`34 ms` (10/10 ok)** | **9.9× (`-89.9%`)** |
| `speed` `answer` (complete reply) | 2,062.5 ms *(truncated)* | 769.2 ms (10/10) | **`458–489 ms` (10/10 ok)** | **4.2×–4.5× (`-76.3%` to `-77.8%`)** |
| `eval_cascade.sh` (17 tasks) | 10/12 · 0 wrong | 10/12 · 0 wrong | **`10/12 · 0 wrong · ask: 0 · confirm ok` (model p50 `460 ms`)** | **100% parity** |
| `bench tasks` (52 multi-step) | 51/52 · total `29,643 ms` · p50 `582 ms` · p95 `1,145 ms` | 51/52 · total `22,574 ms` · p50 `438 ms` · p95 `962 ms` | **`48/52` (`0 wrong_action`)** · **`p50 317 ms` · `p95 901 ms`** · total **`16.89 s`** *(excl. cold ANE vision load; `23.95 s` incl. cold load)* | **1.84× (`-45.5%`) p50 · `-21.3%` p95 · `-43.0%` total; beats official model on `confirmation` (`2/2` vs `1/2`)** |

### `bench tasks` Breakdown (`rsi-v12` Standalone Fused · `48/52`, `0 wrong_action`, `p50 317 ms`)
- **Splits:** `dev 20/21`, `test 11/12`, `heldout 9/10`, `fresh 8/9` (`1 false_done`, `3 gave_up`, **`0 wrong_action`**).
- **Categories at 100% (7):** `confirmation 2/2` *(vs official `1/2`)*, `explore 2/2`, `screen-text 1/1`, `two-apps 6/6`, `refusal 4/4`, `scroll 6/6`, `two-fields 4/4`.
- **Other categories:** `multi-step 34/36 (94.4%)`, `typing 18/20 (90.0%)`, `state 9/10 (90.0%)`.
- **Earlier `rsi-v10`/`rsi-v11` checkpoint:** `dev 21/21 (100% vs official 20/21)`, `same-name 7/7`, `p50 376 ms` / `p95 741 ms`.

---

## 4. Local Usage on macOS (Loopback Only · `127.0.0.1`)

The MLX backend is disabled unless `SKYFALL_MLX_URL` is explicitly set to an `http` or `https` loopback address (`127.0.0.1`, `localhost`, or `::1`). Non-loopback hosts, non-http(s) schemes, embedded credentials, and HTTP redirects are rejected by `MlxBridgeModel`, and `scripts/rsi/mlx_server.py` refuses non-loopback `--host` values.

```sh
# 1. Start the local server and launch Skyfall.app using a local fused model:
bash scripts/run_skyfall_mlx.sh --app

# 2. Or download the published checkpoint from Hugging Face if none is present locally:
SKYFALL_HF_REPO="sneycampos/gemma-4-E2B-skyfall-mlx-4bit-rsi" bash scripts/run_skyfall_mlx.sh --app

# 3. Or run any CLI command directly against the loopback MLX server:
bash scripts/run_skyfall_mlx.sh act "Open Safari"

# 4. Inspect status or stop the background MLX server:
bash scripts/run_skyfall_mlx.sh --status
bash scripts/run_skyfall_mlx.sh --stop
```

## 5. Training Data, Split Discipline & Credits

- **Base weights:** `google/gemma-4-E2B-it` (4-bit MLX) — subject to the [Gemma Terms of Use](https://ai.google.dev/gemma/terms).
- **Public macOS AX trees:** [macpaw-research/Screen2AX-Tree](https://huggingface.co/datasets/macpaw-research/Screen2AX-Tree) (text-only JSON accessibility trees, no screenshots).
- **Split hygiene:** Skyfall's `test`, `heldout`, and `fresh` benchmark splits were never used during training or tuning.
- **Published checkpoint:** [sneycampos/gemma-4-E2B-skyfall-mlx-4bit-rsi](https://huggingface.co/sneycampos/gemma-4-E2B-skyfall-mlx-4bit-rsi).

```sh
# Publish an updated standalone fused checkpoint:
bash scripts/rsi/publish_hf.sh sneycampos/gemma-4-E2B-skyfall-mlx-4bit-rsi
```
