#!/usr/bin/env python3
"""super-phone brain: POST /intent {"text": "..."} -> {"command": <wtp-listen line>|null, "say": "..."}
Runs on the box, bound to the box tailnet IP. Reads OPENROUTER_API_KEY from env only.
"""
import json, os, re, sys, time, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

HOST = os.environ.get("BRAIN_HOST", "100.93.58.31")
PORT = int(os.environ.get("BRAIN_PORT", "7788"))
MODEL = os.environ.get("BRAIN_MODEL", "openai/gpt-oss-120b")
LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "brain.log")

APPS = ["maps", "chrome", "youtube", "gmail", "camera", "settings", "phone", "messages", "termux", "tailscale", "home"]
STREAMS = ["music", "ring", "alarm", "notification", "system", "call"]

SYSTEM = """You turn a person's sloppy, fragmented spoken words into ONE command for their Android phone.
The phone only accepts these exact command forms:
- open <app>        where <app> is one of: maps, chrome, youtube, gmail, camera, settings, phone, messages, termux, tailscale
- home              (go to the home screen)
- brightness <n>    where <n> is 0-255, or a percent like 50%
- torch on | torch off      (flashlight)
- volume <n> [stream]       where <n> is 0-15; stream optional: music, ring, alarm, notification, system, call
- url <https://address>     open a web page
- text <number> <message>   prepare a text message (the user taps Send)
- sendtext <number> <message>   ONLY if the user clearly says to send it directly
Reply with JSON only, no prose: {"command": "<one command line>", "say": "<short spoken confirmation, under 12 words>"}
If the request does not match any command, or is unclear, reply {"command": null, "say": "<short question or explanation>"}.
Rules: ignore filler words (uh, um, like, please, can you). Normalize speech: "the map thing" -> maps, "half" brightness -> 50%, "brighter" with no number -> 75%, "dim" -> 20%, "flashlight" with no on/off -> torch on, "louder" with no number -> volume 12, "quieter" -> volume 3, "mute" -> volume 0, "go home" -> home. Spoken numbers become digits ("five five five" -> 555). Never invent apps or commands outside the list. The "say" should describe the action and end with "Say yes to go." when command is not null."""

def log(msg):
    try:
        with open(LOG, "a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")
    except OSError:
        pass

def validate(cmd):
    """Return a normalized command string if it matches the grammar, else None."""
    if not isinstance(cmd, str):
        return None
    cmd = " ".join(cmd.strip().split())
    if not cmd or len(cmd) > 600 or any(ord(c) < 32 for c in cmd):
        return None
    w = cmd.split(" ")
    h = w[0].lower()
    if h == "home" and len(w) == 1:
        return "home"
    if h == "open" and len(w) == 2 and w[1].lower() in APPS:
        return "home" if w[1].lower() == "home" else "open " + w[1].lower()
    if h in APPS and len(w) == 1:
        return h
    if h == "brightness" and len(w) == 2:
        v = w[1]
        if v.endswith("%") and v[:-1].isdigit() and 0 <= int(v[:-1]) <= 100:
            return "brightness " + v
        if v.isdigit() and 0 <= int(v) <= 255:
            return "brightness " + v
        return None
    if h == "torch" and len(w) == 2 and w[1].lower() in ("on", "off"):
        return "torch " + w[1].lower()
    if h == "volume" and len(w) in (2, 3) and w[1].isdigit() and 0 <= int(w[1]) <= 15:
        if len(w) == 3 and w[2].lower() not in STREAMS:
            return None
        return "volume " + " ".join([w[1]] + [x.lower() for x in w[2:]])
    if h == "url" and len(w) == 2:
        u = w[1]
        if not re.match(r"^https?://", u, re.I):
            if re.match(r"^[a-z][a-z0-9+.-]*:", u, re.I):
                return None
            u = "https://" + u
        p = urlparse(u)
        if p.scheme in ("http", "https") and p.hostname and re.fullmatch(r"[A-Za-z0-9.-]+", p.hostname) and not re.search(r"[\"'\x60<>]", u):
            return "url " + u
        return None
    if h in ("text", "sendtext") and len(w) >= 3:
        num = re.sub(r"[-().]", "", w[1])
        if re.fullmatch(r"\+?[0-9]{3,15}", num):
            msg = cmd.split(" ", 2)[2].strip()
            if msg and len(msg) <= 500:
                return h + " " + num + " " + msg
        return None
    return None

def ask_model(text):
    key = os.environ.get("OPENROUTER_API_KEY")
    if not key:
        raise RuntimeError("OPENROUTER_API_KEY not set")
    body = json.dumps({"model": MODEL, "temperature": 0, "response_format": {"type": "json_object"},
                       "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": text}]}).encode()
    req = urllib.request.Request("https://openrouter.ai/api/v1/chat/completions", data=body,
                                 headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        data = json.load(r)
    content = data["choices"][0]["message"].get("content") or ""
    m = re.search(r"\{.*\}", content, re.S)
    return json.loads(m.group(0)) if m else {}

def think(text):
    text = (text or "").strip()[:500]
    if not text:
        return {"command": None, "say": "I didn't hear anything."}
    try:
        out = ask_model(text)
    except Exception as e:
        log("model error " + type(e).__name__)
        return {"command": None, "say": "The brain had a problem. Try again.", "error": type(e).__name__}
    cmd = validate(out.get("command")) if isinstance(out, dict) else None
    say = str(out.get("say") or "")[:200] if isinstance(out, dict) else ""
    if cmd is None:
        res = {"command": None, "say": say or "I didn't understand that. What should I do?"}
    else:
        res = {"command": cmd, "say": say or (cmd + ". Say yes to go.")}
    log("text=" + repr(text) + " -> " + json.dumps(res))
    return res

class H(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self.path == "/health":
            return self._send(200, {"ok": True, "model": MODEL})
        self._send(404, {"error": "not found"})

    def do_POST(self):
        if self.path != "/intent":
            return self._send(404, {"error": "not found"})
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if n > 4096:
                return self._send(413, {"error": "too large"})
            data = json.loads(self.rfile.read(n) or b"{}")
            text = data.get("text", "")
            if not isinstance(text, str):
                raise ValueError
        except Exception:
            return self._send(400, {"error": "expected JSON with a text field"})
        self._send(200, think(text))

    def log_message(self, fmt, *args):
        pass

if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--once":
        print(json.dumps(think(" ".join(sys.argv[2:]))))
        sys.exit(0)
    srv = ThreadingHTTPServer((HOST, PORT), H)
    log("brain listening on %s:%d model=%s" % (HOST, PORT, MODEL))
    print("brain listening on %s:%d" % (HOST, PORT), flush=True)
    srv.serve_forever()
