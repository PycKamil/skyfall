#!/usr/bin/env python3
"""Local loopback-only (127.0.0.1) MLX inference server for Skyfall RSI benchmarking.

Serves Gemma 4 E2B 4-bit + optional RSI LoRA adapter with KV-cached single-call
Fused Router + Element Pick (`/fused_route`), `/decide`, `/generate`, and `/verify`.
"""
from __future__ import annotations

import argparse
import copy
import json
import re
import socket
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Dict, List, Optional, Tuple

LOOPBACK_HOSTS = {"127.0.0.1", "localhost", "::1"}
VALID_SLOTS = {"base", "shuffled", "shortcut"}
MAX_BODY_BYTES = 4 * 1024 * 1024
MAX_GENERATE_TOKENS = 2048


class _IPv6HTTPServer(HTTPServer):
    address_family = socket.AF_INET6

import mlx.core as mx
from mlx_lm import load, stream_generate
from mlx_lm.models.cache import make_prompt_cache

sys.path.insert(0, str(Path(__file__).resolve().parent))
from generator import (
    ALL_TARGETS,
    DIGIT_TO_ROUTE,
    ELEMENT_IDS,
    ROUTE_DIGITS,
    format_fused_prefix,
    format_fused_suffix,
    format_native_decide_prefix,
)
from scorer import (
    apply_lora,
    load_lora_weights,
    resolve_native_decide_token_ids,
    resolve_target_token_ids,
)

ITEM_RE = re.compile(r'^([A-Za-z0-9_]+)(?:\s+"(.*)")?$')


def parse_router_summary(summary: str) -> List[Dict[str, str]]:
    """Parse Skyfall's `role "label"; role "label"` summary back into element dicts."""
    if not summary.strip():
        return []
    out: List[Dict[str, str]] = []
    for chunk in summary.split("; "):
        part = chunk.strip()
        if not part:
            continue
        m = ITEM_RE.match(part)
        if m:
            out.append({"role": m.group(1), "label": m.group(2) or ""})
        else:
            out.append({"role": "AXElement", "label": part})
    return out[: len(ELEMENT_IDS)]


class MlxEngine:
    def __init__(self, model_path: str, adapter_dir: Optional[str], rank: int, num_layers: int):
        mx.set_memory_limit(10 * 1024**3)
        mx.set_wired_limit(7 * 1024**3)
        mx.set_cache_limit(1024 * 1024**2)

        t0 = time.perf_counter()
        self.model, self.tokenizer = load(model_path)
        if adapter_dir:
            cfg_path = Path(adapter_dir) / "adapter_config.json"
            if cfg_path.exists():
                cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
                rank = int(cfg.get("rank", rank))
                num_layers = int(cfg.get("num_layers", num_layers))
            apply_lora(self.model, rank=rank, num_layers=num_layers, scale=float(rank * 2), dropout=0.0, use_grad_checkpoint=False)
            load_lora_weights(self.model, Path(adapter_dir))
            self.model.eval()
            print(f"Loaded RSI adapter from {adapter_dir} (rank={rank}, layers={num_layers})", flush=True)
        self.load_ms = (time.perf_counter() - t0) * 1000.0
        _, self.target_ids_mx = resolve_target_token_ids(self.tokenizer)
        _, self.native_ids_mx = resolve_native_decide_token_ids(self.tokenizer)
        self.yes_no_mx = mx.array([
            self.tokenizer.encode("yes", add_special_tokens=False)[0],
            self.tokenizer.encode("no", add_special_tokens=False)[0],
        ], dtype=mx.int32)
        self.none_tok_id = self.tokenizer.encode("none", add_special_tokens=False)[0]

        # KV cache slots: fused router+decide, plain decide, shuffled, shortcut
        self.caches: Dict[str, Tuple[str, object]] = {}
        self.last_app: str = "macOS"
        self.last_elements: List[Dict[str, str]] = []
        # Last fused click decision keyed by (task, prefix_key) so Skyfall's
        # follow-up `decide()` reuses it in 0.0 ms (true single-call fused!)
        self.last_fused_click: Optional[Tuple[str, List[Dict[str, str]], Optional[int], float]] = None

        # Warm Metal shaders once
        _ = self._get_or_prefill("warmup", "<|turn>system\nReady.<turn|>\n<|turn>user\n")
        print(f"MLX server ready in {self.load_ms:.1f} ms", flush=True)

    def _get_or_prefill(self, slot: str, prefix_str: str) -> Tuple[object, float]:
        cached = self.caches.get(slot)
        if cached is not None and cached[0] == prefix_str:
            return cached[1], 0.0
        t0 = time.perf_counter()
        toks = self.tokenizer.encode(prefix_str, add_special_tokens=True)
        cache = make_prompt_cache(self.model)
        _ = self.model(mx.array([toks], dtype=mx.int32), cache=cache)
        mx.eval([c.state for c in cache])
        self.caches[slot] = (prefix_str, cache)
        return cache, (time.perf_counter() - t0) * 1000.0

    def prepare_router(self, app_name: Optional[str], summary: str) -> float:
        self.last_app = app_name or "macOS"
        self.last_elements = parse_router_summary(summary)
        prefix = format_fused_prefix(self.last_app, self.last_elements)
        _, ms = self._get_or_prefill("fused", prefix)
        return ms

    def fused_route(self, task: str) -> Dict:
        prefix = format_fused_prefix(self.last_app, self.last_elements)
        base_cache, prefill_ms = self._get_or_prefill("fused", prefix)
        n_el = min(len(self.last_elements), len(ELEMENT_IDS))
        valid_idx = list(range(n_el)) + list(range(len(ELEMENT_IDS), len(ALL_TARGETS)))
        valid_mx = mx.array(valid_idx, dtype=mx.int32)

        t0 = time.perf_counter()
        sx = mx.array([self.tokenizer.encode(format_fused_suffix(task), add_special_tokens=False)], dtype=mx.int32)
        c = copy.deepcopy(base_cache)
        logits = self.model(sx, cache=c)[0, -1, self.target_ids_mx].astype(mx.float32)
        probs = mx.softmax(logits[valid_mx], axis=-1)
        mx.eval(probs)
        route_ms = (time.perf_counter() - t0) * 1000.0

        plist = probs.tolist()
        best_local = max(range(len(plist)), key=lambda i: plist[i])
        pred_global = valid_idx[best_local]
        pred = ALL_TARGETS[pred_global]
        p = float(plist[best_local])

        if pred in ELEMENT_IDS:
            el_idx = ELEMENT_IDS.index(pred)
            # Probability of click route = sum of all element probs + none prob
            click_p = float(sum(plist[: n_el + 1]))
            self.last_fused_click = (task, self.last_elements, el_idx, p)
            return {
                "route": "click",
                "p": max(p, click_p),
                "prefill_ms": prefill_ms,
                "route_ms": route_ms,
                "element_index": el_idx,
                "element_p": p,
            }
        elif pred == ROUTE_DIGITS["none"]:
            click_p = float(sum(plist[: n_el + 1]))
            self.last_fused_click = (task, self.last_elements, None, p)
            return {
                "route": "click",
                "p": max(p, click_p),
                "prefill_ms": prefill_ms,
                "route_ms": route_ms,
                "element_index": None,
                "element_p": p,
            }
        else:
            self.last_fused_click = None
            return {
                "route": DIGIT_TO_ROUTE[pred],
                "p": p,
                "prefill_ms": prefill_ms,
                "route_ms": route_ms,
            }

    def decide(self, elements: List[Dict[str, str]], task: str, slot: str = "base") -> Dict:
        n_el = min(len(elements), len(ELEMENT_IDS))
        # True single-call reuse ONLY when `fused_route` saw the exact same
        # ordered (role, label) element list (both for hits and for `none`).
        if slot == "base" and self.last_fused_click is not None:
            f_task, f_els, f_idx, f_p = self.last_fused_click
            self.last_fused_click = None
            same_list = (
                f_task == task
                and len(f_els) == n_el
                and all(
                    f_els[i]["label"] == elements[i]["label"] and f_els[i]["role"] == elements[i]["role"]
                    for i in range(n_el)
                )
            )
            if same_list:
                if f_idx is None:
                    return {"index": None, "p": f_p, "prefill_ms": 0.0, "decide_ms": 0.0, "reused_fused": True}
                if 0 <= f_idx < n_el:
                    return {"index": f_idx, "p": f_p, "prefill_ms": 0.0, "decide_ms": 0.0, "reused_fused": True}

        # Mode B: Skyfall's exact native `decide` prompt (`A..z` + `"none"`),
        # completely free of the 59-way router's `6=decline` prior so NextStep
        # multi-step calls, decideShuffled, and decideShortcuts are crisply calibrated!
        prefix = format_native_decide_prefix(elements[:n_el])
        base_cache, prefill_ms = self._get_or_prefill(slot, prefix)
        valid_idx = list(range(n_el)) + [len(ELEMENT_IDS)]
        valid_mx = mx.array(valid_idx, dtype=mx.int32)

        t0 = time.perf_counter()
        sx = mx.array([self.tokenizer.encode(format_fused_suffix(task), add_special_tokens=False)], dtype=mx.int32)
        c = copy.deepcopy(base_cache)
        logits = self.model(sx, cache=c)[0, -1, self.native_ids_mx].astype(mx.float32)
        probs = mx.softmax(logits[valid_mx], axis=-1)
        mx.eval(probs)
        decide_ms = (time.perf_counter() - t0) * 1000.0

        plist = probs.tolist()
        if n_el == 0:
            return {"index": None, "p": float(plist[0]), "prefill_ms": prefill_ms, "decide_ms": decide_ms, "reused_fused": False}
        best_local = max(range(len(plist)), key=lambda i: plist[i])
        p = float(plist[best_local])
        index = None if best_local == n_el else best_local
        return {"index": index, "p": p, "prefill_ms": prefill_ms, "decide_ms": decide_ms, "reused_fused": False}

    def generate_text(self, prompt: str, max_tokens: int) -> Dict:
        # Properly format Gemma 4 turn tags for both plain prompts (like
        # `payloadPrompt`) and system-wrapped prompts (`routePrompt`/`treeTextAnswer`).
        p = prompt.strip()
        if "<|turn>" not in p:
            p = f"<|turn>user\n{p}<turn|>\n<|turn>model\n"
        elif not p.endswith("<|turn>model"):
            p = p + "\n<|turn>model\n"
        else:
            p = p + "\n"
        t0 = time.perf_counter()
        first_ms: Optional[float] = None
        chunks: List[str] = []
        for resp in stream_generate(self.model, self.tokenizer, prompt=p, max_tokens=max_tokens):
            if first_ms is None:
                first_ms = (time.perf_counter() - t0) * 1000.0
            chunks.append(resp.text)
        total_ms = (time.perf_counter() - t0) * 1000.0
        text = "".join(chunks).strip()
        for marker in ("<turn|>", "<|turn>"):
            if marker in text:
                text = text.split(marker, 1)[0].strip()
        return {"text": text, "first_token_ms": first_ms or total_ms, "total_ms": total_ms}

    def verify(self, label: str, role: str, task: str) -> Dict:
        prefix = format_native_decide_prefix(self.last_elements)
        base_cache, _ = self._get_or_prefill("base", prefix)
        suffix = (
            f'{task}\n\nThe assistant proposes to click the element labelled "{label}" ({role}). '
            "Does clicking that element perform the request? Answer with one word: yes or no.<turn|>\n<|turn>model\n"
        )
        t0 = time.perf_counter()
        sx = mx.array([self.tokenizer.encode(suffix, add_special_tokens=False)], dtype=mx.int32)
        c = copy.deepcopy(base_cache)
        logits = self.model(sx, cache=c)[0, -1, self.yes_no_mx].astype(mx.float32)
        probs = mx.softmax(logits, axis=-1)
        mx.eval(probs)
        dt_ms = (time.perf_counter() - t0) * 1000.0
        p_yes = float(probs[0].item())
        return {"text": "yes" if p_yes >= 0.5 else "no", "p_yes": p_yes, "ms": dt_ms}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default="models/gemma-4-E2B-it-MLX-4bit")
    parser.add_argument("--adapter", default=None, help="Path to RSI LoRA champion directory")
    parser.add_argument("--host", default="127.0.0.1", help="Loopback bind host (127.0.0.1, localhost, or ::1)")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--rank", type=int, default=8)
    parser.add_argument("--num-layers", type=int, default=6)
    args = parser.parse_args()

    host = args.host.strip().lower()
    if host not in LOOPBACK_HOSTS:
        parser.error(f"--host must be a loopback address ({', '.join(sorted(LOOPBACK_HOSTS))}), got {args.host!r}")
    if not (1 <= args.port <= 65535):
        parser.error(f"--port must be between 1 and 65535, got {args.port}")

    engine = MlxEngine(args.model, args.adapter, args.rank, args.num_layers)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format, *a):
            return

        def _send(self, code: int, obj: Dict):
            raw = json.dumps(obj).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def do_GET(self):
            if self.path == "/health":
                self._send(200, {"ok": True, "load_ms": engine.load_ms})
            else:
                self._send(404, {"error": "not found"})

        def do_POST(self):
            try:
                raw_len = self.headers.get("Content-Length", "0")
                length = int(raw_len)
            except ValueError:
                self._send(400, {"error": "invalid Content-Length"})
                return
            if length < 0 or length > MAX_BODY_BYTES:
                self._send(413 if length > MAX_BODY_BYTES else 400, {"error": "invalid request body size"})
                return
            try:
                raw_body = self.rfile.read(length) if length else b""
                body = json.loads(raw_body.decode("utf-8")) if raw_body else {}
            except (UnicodeDecodeError, json.JSONDecodeError):
                self._send(400, {"error": "invalid JSON body"})
                return
            if not isinstance(body, dict):
                self._send(400, {"error": "JSON body must be an object"})
                return
            try:
                if self.path == "/prepare_router":
                    ms = engine.prepare_router(body.get("app_name"), str(body.get("summary", "")))
                    self._send(200, {"prefill_ms": ms})
                elif self.path == "/fused_route":
                    self._send(200, engine.fused_route(str(body["task"])))
                elif self.path == "/prepare":
                    els = body.get("elements", [])
                    slot = body.get("slot", "base")
                    if slot not in VALID_SLOTS:
                        self._send(400, {"error": f"invalid slot: {slot!r}"})
                        return
                    prefix = format_native_decide_prefix(els[: len(ELEMENT_IDS)])
                    _, ms = engine._get_or_prefill(slot, prefix)
                    self._send(200, {"prefill_ms": ms})
                elif self.path == "/decide":
                    slot = body.get("slot", "base")
                    if slot not in VALID_SLOTS:
                        self._send(400, {"error": f"invalid slot: {slot!r}"})
                        return
                    self._send(200, engine.decide(body.get("elements", []), str(body["task"]), slot=slot))
                elif self.path == "/generate":
                    max_tokens = max(1, min(int(body.get("max_tokens", 64)), MAX_GENERATE_TOKENS))
                    self._send(200, engine.generate_text(str(body["prompt"]), max_tokens))
                elif self.path == "/verify":
                    self._send(200, engine.verify(str(body["label"]), str(body["role"]), str(body["task"])))
                else:
                    self._send(404, {"error": "unknown route"})
            except (KeyError, TypeError, ValueError) as exc:
                self._send(400, {"error": str(exc)})
            except Exception as exc:
                self._send(500, {"error": str(exc)})

    server_cls = _IPv6HTTPServer if host == "::1" else HTTPServer
    server = server_cls((host, args.port), Handler)
    display_host = f"[{host}]" if host == "::1" else host
    print(f"Listening on http://{display_host}:{args.port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
