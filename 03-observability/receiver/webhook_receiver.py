"""Claude Platform webhook receiver (Standard Webhooks).

Stdlib only, so it runs on the stock python image with no build step.
Routes:
  POST /org     organization webhooks   (secret: ORG_WEBHOOK_SECRET)
  POST /agents  Managed Agents webhooks (secret: AGENTS_WEBHOOK_SECRET)
  GET  /healthz
Every verified event is logged as one JSON line; Container Apps ships stdout to
Log Analytics (ContainerAppConsoleLogs_CL).
"""

import base64
import binascii
import hashlib
import hmac
import json
import os
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOLERANCE_SECONDS = 5 * 60
MAX_BODY = 1 << 20
SECRETS = {
    "/org": "ORG_WEBHOOK_SECRET",
    "/agents": "AGENTS_WEBHOOK_SECRET",
}


def log(**fields):
    print(json.dumps({"ts": time.time(), **fields}), flush=True)


def verify(secret: str, msg_id: str, timestamp: str, body: bytes, signature_header: str) -> bool:
    if not (secret and msg_id and timestamp and signature_header):
        return False
    try:
        ts = int(timestamp)
    except ValueError:
        return False
    if abs(time.time() - ts) > TOLERANCE_SECONDS:
        return False
    if not secret.startswith("whsec_"):
        raise ValueError("signing secret is not a whsec_ value")
    try:
        key = base64.b64decode(secret.removeprefix("whsec_"), validate=True)
    except binascii.Error as exc:
        raise ValueError("signing secret is not valid base64") from exc
    signed = f"{msg_id}.{timestamp}.".encode() + body
    expected = base64.b64encode(hmac.new(key, signed, hashlib.sha256).digest()).decode()
    # Header holds space-separated "v1,<sig>" entries (several during secret rotation).
    for part in signature_header.split():
        version, _, sig = part.partition(",")
        if version == "v1" and hmac.compare_digest(sig, expected):
            return True
    return False


class Handler(BaseHTTPRequestHandler):
    def _reply(self, code: int, text: str = "") -> None:
        self.send_response(code)
        self.send_header("content-type", "text/plain")
        self.end_headers()
        self.wfile.write(text.encode())

    def do_GET(self):  # noqa: N802
        self._reply(200 if self.path == "/healthz" else 404, "ok" if self.path == "/healthz" else "")

    def do_POST(self):  # noqa: N802
        env_name = SECRETS.get(self.path)
        if env_name is None:
            return self._reply(404)
        length = int(self.headers.get("content-length") or 0)
        if length > MAX_BODY:
            return self._reply(413)
        body = self.rfile.read(length)
        try:
            ok = verify(
                os.environ.get(env_name, ""),
                self.headers.get("webhook-id", ""),
                self.headers.get("webhook-timestamp", ""),
                body,
                self.headers.get("webhook-signature", ""),
            )
        except ValueError as exc:
            # Misconfigured secret: answer 500 so the sender retries once it's fixed.
            log(source=self.path.strip("/"), verified=False, error=str(exc), webhook_id=self.headers.get("webhook-id"))
            return self._reply(500)
        if not ok:
            log(source=self.path.strip("/"), verified=False, webhook_id=self.headers.get("webhook-id"))
            return self._reply(401)
        try:
            event = json.loads(body)
        except json.JSONDecodeError:
            return self._reply(400)
        data = event.get("data") or {}
        log(
            source=self.path.strip("/"),
            verified=True,
            webhook_id=self.headers.get("webhook-id"),
            event_type=event.get("type") or data.get("type"),
            object_id=data.get("id"),
            event=event,
        )
        self._reply(200)

    def log_message(self, *_):  # keep stdout to our JSON lines
        pass


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    log(msg="listening", port=port, routes=sorted(SECRETS))
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
    sys.exit(0)
