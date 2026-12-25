"""Run with python3 scripts/test_phonon_voice.py. Requires NumPy, no weights."""

import http.client
import json
import threading
import unittest
from types import SimpleNamespace

import numpy as np

from phonon_voice import Handler, HTTPServer


class HelperTests(unittest.TestCase):
    def setUp(self):
        self.server = HTTPServer(("127.0.0.1", 0), Handler)
        self.server.tts = SimpleNamespace(
            sample_rate=24000, synth=lambda *args, **kwargs: np.array([0.5, -0.5])
        )
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def post(self, status, headers=None, **fields):
        body = dict(model="phonon-31m", input="Open Notes.", response_format="pcm", allow_fallback=False)
        body.update(fields)
        client = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=3)
        self.addCleanup(client.close)
        client.request("POST", "/v1/audio/speech/stream", json.dumps(body),
                       {"Content-Type": "application/json", **(headers or {})})
        response = client.getresponse()
        self.assertEqual(response.status, status)
        if status == 200:
            self.assertEqual(response.getheader("Content-Length"), "4")
            self.assertEqual(len(response.read()), 4)

    def test_contract(self):
        self.post(200)
        self.post(403, {"Origin": "null"})
        self.post(403, {"Host": "example.invalid"})
        self.post(400, input="")
        self.post(400, allow_fallback=True)
        self.post(400, response_format="other")
        self.server.tts.synth = lambda *args, **kwargs: np.array([np.nan])
        self.post(503)


if __name__ == "__main__":
    unittest.main()
