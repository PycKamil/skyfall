"""Optional single-user Phonon 31M server. Run manually on the same Mac."""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

import numpy as np


class Handler(BaseHTTPRequestHandler):
    timeout = 5

    def log_message(self, *_):
        pass  # Never log reply text or request paths.

    def do_POST(self):
        if (self.headers.get_all("Host") != [f"127.0.0.1:{self.server.server_port}"]
                or "Origin" in self.headers or self.headers.get_content_type() != "application/json"):
            return self.send_error(403)
        if self.path != "/v1/audio/speech/stream":
            return self.send_error(404)
        try:
            lengths = self.headers.get_all("Content-Length", [])
            if len(lengths) != 1 or not lengths[0].isdigit() or "Transfer-Encoding" in self.headers:
                return self.send_error(400)
            size = int(lengths[0])
            if not 0 < size <= 65536:
                return self.send_error(413)
            raw = self.rfile.read(size)
            if len(raw) != size:
                return self.send_error(400)
            body = json.loads(raw)
            if (body["model"] != "phonon-31m" or body["response_format"] != "pcm"
                    or body["allow_fallback"] is not False):
                return self.send_error(400)
            text = body["input"]
            if not isinstance(text, str) or not text.strip() or len(text) > 4000:
                return self.send_error(400)
        except (TypeError, ValueError, KeyError):
            return self.send_error(400)

        try:
            samples = self.server.tts.synth(text, voice="Delia", seed=0)
            if not np.isfinite(samples).all() or np.size(samples) > self.server.tts.sample_rate * 120:
                return self.send_error(503)
            pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes()
            if not pcm:
                return self.send_error(503)
        except Exception:
            return self.send_error(503)
        self.send_response(200)
        self.send_header("Content-Type", "audio/pcm")
        self.send_header("Content-Length", str(len(pcm)))
        self.send_header("X-Engine", "phonon")
        self.send_header("X-Audio-Format", "pcm_s16le;channels=1")
        self.send_header("X-Sample-Rate", str(self.server.tts.sample_rate))
        self.end_headers()
        try:
            self.wfile.write(pcm)
        except (BrokenPipeError, ConnectionResetError):
            pass  # Playback was interrupted.


def serve(port=8084):
    import ptts

    with HTTPServer(("127.0.0.1", port), Handler) as server:
        server.tts = ptts.TTS("hf://gradium/phonon-31m-en", lang="en", quant="q8")
        server.tts.synth("Ready.", voice="Delia", seed=0)
        print(f"Phonon ready on port {server.server_port}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    serve()
