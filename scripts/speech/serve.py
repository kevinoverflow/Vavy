"""Optional VieNeu v3 Turbo worker. Binds only to this Mac unless --host is set."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
from threading import Lock
import wave

import numpy as np
from voice_pack import ROOT, VOICES, load_model


class Worker(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/tts":
            return self.send_error(404)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 8192:
                return self.send_error(413)
            request = json.loads(self.rfile.read(size))
            text, voice = request["input"], request["voice"]
            if not isinstance(text, str) or not text.strip() or len(text) > 400 or voice not in VOICES:
                return self.send_error(400)
        except (ValueError, KeyError, TypeError):
            return self.send_error(400)

        if not self.server.busy.acquire(timeout=2):
            return self.send_error(503)
        try:
            model = self.server.model
            samples = model.infer(text.strip(), voice=voice)
            buffer = io.BytesIO()
            with wave.open(buffer, "wb") as audio:
                audio.setparams((1, 2, model.sample_rate, 0, "NONE", ""))
                audio.writeframes((np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes())
            body = buffer.getvalue()
        except Exception:
            return self.send_error(500)
        finally:
            self.server.busy.release()
        self.send_response(200)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The learner stopped playback or started recording.


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=8768)
    args = p.parse_args()
    with ThreadingHTTPServer((args.host, args.port), Worker) as server:
        server.busy = Lock()
        server.model = load_model(ROOT.parent / "speech-test/local/models", threads=4)
        print(f"VieNeu ready at http://{args.host}:{args.port}/tts", flush=True)
        server.serve_forever()

