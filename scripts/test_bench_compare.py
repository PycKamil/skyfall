import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class BenchCompareTests(unittest.TestCase):
    def test_speed_summary_matches_recorded_run(self):
        run = {"ok": True, "stage": "rule", "action_ms": 1, "load_ms": 12}
        scenarios = ("search", "click", "scroll", "find", "answer")
        speed = {
            "machine": "Test Mac, macOS 27",
            "args": {"runs": 2, "seed": 0},
            "results": {name: [run, run] for name in scenarios},
        }
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "speed.json"
            empty = Path(tmp) / "empty.json"
            report = Path(tmp) / "RESULTS.md"
            source.write_text(json.dumps(speed))
            empty.write_text('{"results": {}}')
            subprocess.run([
                sys.executable, "-I", "-B", "-X", "utf8",
                str(Path(__file__).with_name("bench_compare.py")),
                "--speed", source, "--everyday", empty, "--out", report,
                "--baseline-zero", empty, "--baseline-measured", empty, "--baseline-planner", empty,
            ], check=True)
            text = report.read_text(encoding="utf-8")
        self.assertIn("2 runs per scenario, seed 0.", text)
        self.assertIn("Skyfall: Test Mac, 2 runs per scenario.", text)
        self.assertIn("| 2/2 |", text)
