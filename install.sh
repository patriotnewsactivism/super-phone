#!/data/data/com.termux/files/usr/bin/bash
# Self-contained minimal Super Phone installer. No AI provider, no auth keys stored.
set -euo pipefail
umask 077

die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
say() { printf '\n==> %s\n' "$*"; }
ask() { printf '%s' "$1" >/dev/tty; IFS= read -r REPLY </dev/tty || die "Setup cancelled."; }
valid_ip() {
    local a b c d extra
    [[ "$1" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
    IFS=. read -r a b c d extra <<<"$1"
    [[ "$a" == 100 ]] && ((10#$b >= 64 && 10#$b <= 127 && 10#$c <= 255 && 10#$d <= 255)) &&
        [[ "$1" == "100.$((10#$b)).$((10#$c)).$((10#$d))" ]]
}
[[ -n "${PREFIX:-}" && "$PREFIX" == /data/data/com.termux/files/usr && -d "$PREFIX" ]] ||
    die "Open the F-Droid Termux app on your Android phone, not your Mac."
[[ -t 0 || -r /dev/tty ]] || die "Run this in the interactive Termux app."
STATE="$HOME/.wtp-exec"
BIN="$HOME/bin"
SERVICE="$PREFIX/var/service/super-phone"
mkdir -p "$STATE" "$BIN"
chmod 700 "$STATE"

say "1. Check Tailscale FIRST"
echo "Your phone must already be connected to your own Tailscale account."
echo "Use the Tailscale Android app (sign in or Use an auth key). Never enter a tailnet key here."
echo "Copy the phone's 100.x.x.x address from the top of Tailscale."
PHONE=""
if [[ -f "$STATE/tailscale_ip" ]]; then
    PHONE="$(cat "$STATE/tailscale_ip")"
fi
while true; do
    ask "Phone's Tailscale IPv4 address${PHONE:+ [$PHONE]}: "
    PHONE="${REPLY:-$PHONE}"
    valid_ip "$PHONE" && break
    echo "Enter the four-number address shown in the Tailscale phone app."
done

echo "The listener will only accept connections from devices you explicitly list."
echo "In the Tailscale devices list, copy the Mac's (or other trusted controller's) 100.x address."
DEFAULT_PEERS=""
if [[ -f "$STATE/allowed_peers" ]]; then DEFAULT_PEERS="$(tr '\n' ' ' < "$STATE/allowed_peers")"; fi
while true; do
    ask "Trusted controller Tailscale IP(s), separated by spaces${DEFAULT_PEERS:+ [$DEFAULT_PEERS]}: "
    read -r -a PEERS <<<"${REPLY:-$DEFAULT_PEERS}"
    good=1
    (( ${#PEERS[@]} > 0 )) || good=0
    for peer in "${PEERS[@]}"; do
        if ! valid_ip "$peer" || [[ "$peer" == "$PHONE" ]]; then good=0; fi
    done
    (( good )) && break
    echo "Enter at least one valid controller IP, different from the phone IP."
done

say "2. Approve Android storage access"
# The listener itself stores private files under Termux HOME, not shared storage.
# If access is declined we stop rather than pretend it was granted.
if [[ ! -d "$HOME/storage/shared" || ! -r "$HOME/storage/shared" ]]; then
    echo "Tap Allow when Android shows the Termux storage permission pop-up."
    termux-setup-storage || true
    for ((i=0; i<60; i++)); do
        [[ -d "$HOME/storage/shared" && -r "$HOME/storage/shared" ]] && break
        sleep 1
    done
    [[ -d "$HOME/storage/shared" && -r "$HOME/storage/shared" ]] ||
        die "Storage permission wasn't detected. In Android Settings > Apps > Termux > Permissions, grant Files and media, then paste the same installer command again."
fi
echo "Storage accessible."

say "3. Install the listener dependencies"
pkg update -y
pkg install -y python termux-api termux-services
# Check exact local binding before installing/enabling a listener; never use 0.0.0.0.
python - "$PHONE" <<'PY'
import socket,sys
with socket.socket() as s:
    try: s.bind((sys.argv[1],0))
    except OSError as e:
        raise SystemExit("Phone IP is not bindable. Check Tailscale is ON and the address is correct: "+str(e))
PY

say "4. Install the Super Phone listener and service"
export SVDIR="$PREFIX/var/service"
# Stop only this supervisor's service, not unrelated Termux processes.
if [[ -d "$SERVICE/supervise" ]]; then sv down "$SERVICE" || die "Could not stop previous Super Phone service."; fi
mkdir -p "$SERVICE"
touch "$SERVICE/down"
# Older installer added this exact marked startup line. Preserve a backup and remove only that line.
if [[ -f "$HOME/.bashrc" ]] && grep -qF '# super-phone' "$HOME/.bashrc"; then
    cp -p "$HOME/.bashrc" "$STATE/bashrc.before-service"
    sed '/# super-phone$/d' "$HOME/.bashrc" > "$STATE/bashrc.new"
    cat "$STATE/bashrc.new" > "$HOME/.bashrc"
    rm "$STATE/bashrc.new"
fi
printf '%s\n' "$PHONE" > "$STATE/tailscale_ip"
printf '%s\n' "${PEERS[@]}" > "$STATE/allowed_peers"
chmod 600 "$STATE/tailscale_ip" "$STATE/allowed_peers"
# The code below is embedded from wtp-listen at release build time.
cat > "$BIN/wtp-listen.new" <<'SUPER_PHONE_LISTENER'
#!/data/data/com.termux/files/usr/bin/python
# wtp-listen: text-command listener for an Android phone (Termux).
# Listens ONLY on the phone's Tailscale IP, port 7777 by default.
# Every action comes from a fixed table or a strictly validated argument list,
# and runs only after the client answers "y" to "About to run: ... Type y to fire:".
# Restart: ~/bin/wtp-listen &
import datetime, ipaddress, json, os, re, shlex, socket, subprocess, sys, threading, uuid
from urllib.parse import quote, urlparse

PORT = 7777
STATE = os.path.expanduser("~/.wtp-exec")
LOG = os.path.join(STATE, "log.txt")
IPFILE = os.path.join(STATE, "tailscale_ip")
PEERFILE = os.path.join(STATE, "allowed_peers")
READY = os.path.join(STATE, "ready")
LIMIT = 2048
APPROVAL_TIMEOUT = 60
LOG_LOCK = threading.Lock()
SLOTS = threading.BoundedSemaphore(4)
TAILNET = ipaddress.ip_network("100.64.0.0/10")

def log(event, **fields):
    """One private, JSON-lines request audit; never store SMS bodies or URL queries."""
    record = {"time": datetime.datetime.now(datetime.timezone.utc).isoformat(), "event": event, **fields}
    with LOG_LOCK:
        os.makedirs(STATE, mode=0o700, exist_ok=True)
        fd = os.open(LOG, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as f:
            os.fchmod(f.fileno(), 0o600)
            f.write(json.dumps(record, ensure_ascii=True) + "\n")

def is_tailnet_ip(s):
    try:
        ip = ipaddress.ip_address(s.strip())
    except ValueError:
        return False
    return ip.version == 4 and ip in TAILNET

def network_config():
    with open(IPFILE, encoding="utf-8") as f:
        host = f.read().strip()
    with open(PEERFILE, encoding="utf-8") as f:
        peers = frozenset(f.read().split())
    if not is_tailnet_ip(host) or not peers or any(not is_tailnet_ip(p) for p in peers):
        raise ValueError("Invalid phone or controller Tailscale addresses")
    # The phone itself is always allowed, so on-phone voice mode (wtp-voice) can connect.
    return host, peers | {host}

def launch(pkg):
    return ["am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER", "-p", pkg]

# Apps: keyword -> (label, argv)
APPS = {
    "maps":      ("Google Maps", launch("com.google.android.apps.maps")),
    "chrome":    ("Chrome", launch("com.android.chrome")),
    "youtube":   ("YouTube", launch("com.google.android.youtube")),
    "gmail":     ("Gmail", launch("com.google.android.gm")),
    "camera":    ("Camera", ["am", "start", "-a", "android.media.action.STILL_IMAGE_CAMERA"]),
    "settings":  ("Settings", ["am", "start", "-a", "android.settings.SETTINGS"]),
    "phone":     ("Phone dialer", ["am", "start", "-a", "android.intent.action.DIAL"]),
    "messages":  ("Messages", ["am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.APP_MESSAGING"]),
    "termux":    ("Termux", ["am", "start", "-n", "com.termux/.app.TermuxActivity"]),
    "tailscale": ("Tailscale", launch("com.tailscale.ipn")),
    "home":      ("Home screen", ["am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.HOME"]),
}
ALIASES = {
    "map": "maps", "google maps": "maps", "googlemaps": "maps",
    "browser": "chrome", "google chrome": "chrome", "internet": "chrome",
    "you tube": "youtube",
    "email": "gmail", "mail": "gmail",
    "setting": "settings",
    "dialer": "phone", "dial": "phone",
    "message": "messages", "texts": "messages", "messaging": "messages",
    "terminal": "termux",
    "home screen": "home", "launcher": "home",
}
FILLER = {"open", "launch", "start", "pull", "up", "bring", "show", "go", "to", "the", "my",
          "please", "app", "uh", "um", "hey", "can", "you", "gimme", "give", "me", "run", "set"}

HELP = (
    "Commands:\n"
    "  open <app>                 apps: " + ", ".join(sorted(APPS)) + "\n"
    "  brightness <0-255|0-100%>  e.g. brightness 40%\n"
    "  torch on|off               flashlight\n"
    "  volume <0-15> [stream]     stream: music (default), ring, alarm, notification, system, call\n"
    "  url <https://...>          open a web page\n"
    "  text <number> <message>    opens the SMS app prefilled; you tap Send\n"
    "  sendtext <number> <msg>    sends the SMS directly (still asks y first)\n"
    "  help | quit\n"
)
NUMBER_RE = re.compile(r"^\+?[0-9]{7,15}$")
STREAMS = {"music", "ring", "alarm", "notification", "system", "call"}

class Bad(Exception):
    pass

def clean_number(n):
    n = re.sub(r"[\s\-().]", "", n)
    if not NUMBER_RE.match(n):
        raise Bad("That phone number doesn't look right. Use digits, optionally starting with +.")
    return n

def check_message(msg):
    msg = msg.strip()
    if not msg:
        raise Bad("The message is empty.")
    if len(msg) > 500:
        raise Bad("The message is too long (max 500 characters).")
    if any(ord(c) < 32 and c not in "\n" for c in msg):
        raise Bad("The message contains unsupported characters.")
    return msg

def parse(line):
    """Return (name, description, argv) or raise Bad. Never builds a shell string."""
    if any(ord(c) < 32 or ord(c) == 127 for c in line):
        raise Bad("Control characters are not allowed.")
    raw = line.strip()
    low = raw.lower()
    words = raw.split()
    head = words[0].lower() if words else ""

    # --- commands with arguments ---
    if head in ("brightness",) or (head == "set" and len(words) > 1 and words[1].lower() == "brightness"):
        args = words[1:] if head == "brightness" else words[2:]
        args = [a for a in args if a.lower() != "to"]
        if len(args) != 1:
            raise Bad("Usage: brightness <0-255 or 0-100%>")
        v = args[0].lower().replace("percent", "%")
        if v.endswith("%"):
            num = v[:-1]
            if not num.isdigit() or not 0 <= int(num) <= 100:
                raise Bad("Brightness percent must be 0-100.")
            level = round(int(num) * 255 / 100)
        else:
            if not v.isdigit() or not 0 <= int(v) <= 255:
                raise Bad("Brightness must be 0-255, or 0-100%.")
            level = int(v)
        return ("brightness", f"set brightness to {level}/255", ["termux-brightness", str(level)])

    if head in ("torch", "flashlight"):
        if len(words) != 2 or words[1].lower() not in ("on", "off"):
            raise Bad("Usage: torch on  or  torch off")
        st = words[1].lower()
        return ("torch", f"turn flashlight {st}", ["termux-torch", st])

    if head == "volume" or (head == "set" and len(words) > 1 and words[1].lower() == "volume"):
        args = words[1:] if head == "volume" else words[2:]
        args = [a for a in args if a.lower() != "to"]
        stream = "music"
        if len(args) == 2:
            if args[1].lower() in STREAMS: stream = args[1].lower()
            elif args[0].lower() in STREAMS: stream, args = args[0].lower(), [args[1]]
            else: raise Bad("Unknown volume stream.")
        elif len(args) != 1:
            raise Bad("Usage: volume <0-15> [music|ring|alarm|notification|system|call]")
        if not args[0].isdigit() or not 0 <= int(args[0]) <= 15:
            raise Bad("Volume must be a whole number 0-15.")
        return ("volume", f"set {stream} volume to {int(args[0])}", ["termux-volume", stream, str(int(args[0]))])

    if head in ("url", "website") or (head in ("open", "go") and len(words) > 1 and (words[1].lower() in ("url", "website") or words[1].lower().startswith(("http://", "https://")))):
        rest = words[1:]
        if rest and rest[0].lower() in ("url", "website", "to"):
            rest = rest[1:]
        if len(rest) != 1:
            raise Bad("Usage: url <https://example.com>")
        u = rest[0]
        if re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", u) and not re.match(r"^https?://", u, re.I):
            raise Bad("Only http:// or https:// web addresses are allowed.")
        if not re.match(r"^https?://", u, re.I):
            u = "https://" + u
        p = urlparse(u)
        if p.scheme not in ("http", "https") or not p.hostname or not re.match(r"^[A-Za-z0-9.-]+$", p.hostname) or re.search(r"[\s\"'`<>]", u) or len(u) > 2000:
            raise Bad("That doesn't look like a valid http(s) web address.")
        return ("url", f"open web page {u}", ["am", "start", "-a", "android.intent.action.VIEW", "-d", u])

    if head in ("text", "sms", "sendtext", "sendsms") and len(words) >= 2:
        if len(words) < 3:
            raise Bad("Usage: text <number> <message>")
        num = clean_number(words[1])
        msg = check_message(raw.split(None, 2)[2])
        if head in ("sendtext", "sendsms"):
            return ("sendtext", f"DIRECTLY SEND an SMS to {num} saying \"{msg}\"", ["termux-sms-send", "-n", num, msg])
        return ("text", f"open the SMS app with a text to {num} saying \"{msg}\" (you tap Send)",
                ["am", "start", "-a", "android.intent.action.SENDTO", "-d", "smsto:" + num, "--es", "sms_body", msg])

    if head in ("help", "?"):
        return ("help", "", None)

    # --- app names ---
    w = [x for x in re.sub(r"[^a-z0-9 ]", " ", low).split()]
    if any(x in w for x in ("not", "never", "dont", "don", "cancel", "stop", "no")):
        raise Bad("Unclear or negative command. Nothing executed.")
    kept = [x for x in w if x not in FILLER]
    for cand in (" ".join(kept), " ".join(w)):
        key = cand if cand in APPS else ALIASES.get(cand)
        if key:
            label, argv = APPS[key]
            return (key, f"open {label}", argv)
    raise Bad("Unknown command.")

def explain_failure(name, out):
    low = out.lower()
    if name in ("brightness", "torch", "volume", "sendtext") and (
            "permission" in low or "not installed" in low or "api" in low and "error" in low or "connection" in low):
        return (" This needs the Termux:API app (installed from the same source as Termux)"
                + (" and, for brightness, the 'Modify system settings' permission for Termux:API." if name == "brightness" else "."))
    return ""

def run(name, argv):
    try:
        if name == "sendtext":
            p = subprocess.run(argv[:3], input=argv[3], capture_output=True, text=True, timeout=30)
        else:
            p = subprocess.run(argv, capture_output=True, text=True, timeout=30)
    except FileNotFoundError:
        return f"FAILED: {' '.join(argv[:1])} is not available on this phone."
    except subprocess.TimeoutExpired:
        return "FAILED: the command timed out."
    out = (p.stdout + p.stderr).strip()
    bad = p.returncode != 0 or re.search(r"(^|\n)\s*Error|Exception|No activities found|aborted", out, re.I)
    if name == "brightness" and not bad and "permission" in out.lower():
        bad = True
    res = ("FAILED: " if bad else "OK: ") + name
    if out and name not in ("text", "sendtext", "url"):
        res += " [" + out.replace("\n", " | ")[:300] + "]"
    if bad:
        res += explain_failure(name, out)
    return res

def audit_request(line):
    head = line.split(None, 1)[0].lower() if line.split() else ""
    if head in ("text", "sms", "sendtext", "sendsms"):
        return head + " [recipient and body omitted]"
    if head in ("url", "website") or "://" in line:
        return head + " [address omitted]"
    return line[:256]

def read_line(f):
    raw = f.readline(LIMIT + 1)
    if not raw:
        return None
    if len(raw) > LIMIT or not raw.endswith(b"\n"):
        raise Bad("Line too long or incomplete")
    return raw.rstrip(b"\r\n").decode("utf-8", errors="strict")

def handle(conn, addr, peers, executor=run):
    peer = addr[0]
    with conn:
        conn.settimeout(120)
        if peer not in peers:
            log("connection_rejected", peer=peer)
            return
        f = conn.makefile("rwb", buffering=0)
        def send(message):
            conn.sendall((message + "\n").encode("utf-8"))
        pending = None
        try:
            send("super-phone ready. Type 'help' for commands, e.g. 'open maps'.")
            while True:
                line = read_line(f)
                if line is None or line.strip().lower() in ("quit", "exit"):
                    return
                if not line.strip():
                    continue
                rid = uuid.uuid4().hex
                log("request", id=rid, peer=peer, request=audit_request(line))
                try:
                    name, desc, argv = parse(line)
                except (Bad, ValueError):
                    log("rejected", id=rid, peer=peer)
                    send("Unknown or invalid command. Type help.")
                    continue
                if name == "help":
                    log("help", id=rid, peer=peer)
                    send(HELP.rstrip())
                    continue
                pending = rid
                send(f"About to run: {desc}. Type y to fire:")
                conn.settimeout(APPROVAL_TIMEOUT)
                ans = read_line(f)
                conn.settimeout(120)
                if ans is None:
                    log("cancelled", id=rid, reason="disconnect")
                    pending = None
                    return
                if ans.strip().lower() != "y":
                    log("cancelled", id=rid, action=name)
                    pending = None
                    send("Cancelled.")
                    continue
                log("approved", id=rid, action=name)
                pending = None
                try:
                    result = executor(name, argv)
                except Exception:
                    result = "FAILED: action could not be executed"
                log("result", id=rid, action=name, success=result.startswith("OK:"))
                send(result)
        except (OSError, UnicodeError, Bad):
            if pending:
                log("cancelled", id=pending, reason="timeout, disconnect or invalid approval")
            else:
                log("connection_ended", peer=peer, reason="timeout, disconnect or invalid line")
        finally:
            f.close()

def main():
    os.umask(0o077)
    try:
        host, peers = network_config()
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind((host, PORT))  # Never bind all interfaces or fall back to Wi-Fi.
        srv.listen(4)
    except (OSError, ValueError) as e:
        print(f"wtp-listen: not started: {e}", file=sys.stderr)
        sys.exit(1)
    with open(READY, "w", encoding="utf-8") as f:
        f.write(f"{os.getpid()} {host} {PORT}\n")
    log("listening", address=host, port=PORT)
    print(f"wtp-listen listening on {host}:{PORT}", flush=True)
    def worker(conn, addr):
        try:
            handle(conn, addr, peers)
        finally:
            SLOTS.release()
    while True:
        conn, addr = srv.accept()
        if not SLOTS.acquire(blocking=False):
            conn.close()
            continue
        threading.Thread(target=worker, args=(conn, addr), daemon=True).start()

if __name__ == "__main__":
    main()
SUPER_PHONE_LISTENER
python -m py_compile "$BIN/wtp-listen.new"
mv "$BIN/wtp-listen.new" "$BIN/wtp-listen"
chmod 700 "$BIN/wtp-listen"
cat > "$SERVICE/run" <<EOF
#!$PREFIX/bin/sh
umask 077
export HOME="$HOME"
exec "$PREFIX/bin/python" "$BIN/wtp-listen" >>"$STATE/listener.out" 2>&1
EOF
chmod 700 "$SERVICE/run"
rm -f "$STATE/ready"
# The service supervisor is the supported Termux-services mechanism.
source "$PREFIX/etc/profile.d/start-services.sh"
for ((i=0; i<15; i++)); do
    [[ -d "$SERVICE/supervise" ]] && break
    sleep 1
done
[[ -d "$SERVICE/supervise" ]] || die "Service supervisor did not come up. Reopen Termux and run the installer again."
sv-enable super-phone
for ((i=0; i<10; i++)); do
    if [[ -f "$STATE/ready" ]]; then
        read -r pid host port < "$STATE/ready" || true
        if [[ "${host:-}" == "$PHONE" && "${port:-}" == 7777 ]] && kill -0 "$pid" 2>/dev/null &&
           sv status "$SERVICE" | grep -q '^run:'; then
            say "Super Phone listener is running on $PHONE:7777"
            echo "From your trusted Mac: nc $PHONE 7777"
            echo "Type open maps, press Enter; read the preview, then type y and press Enter."
            echo "If Android blocks opening an app, unlock the phone and keep Termux in the foreground."
            echo "Request log: $STATE/log.txt (SMS bodies and URL details omitted)"
            echo "Pause: sv down super-phone   Resume: sv up super-phone"
            echo "The Termux:API Android app must be installed separately for brightness, flashlight, volume and direct SMS."
            exit 0
        fi
    fi
    sleep 1
done
sv down "$SERVICE" >/dev/null 2>&1 || true
touch "$SERVICE/down"
die "Listener did not verify as ready. Check $STATE/listener.out. If an old listener is using port 7777, stop that one first, then rerun setup."
