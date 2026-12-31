#!/data/data/com.termux/files/usr/bin/bash
# super-phone installer for Termux on Android.
# Run in Termux:  bash <(curl -fsSL https://raw.githubusercontent.com/patriotnewsactivism/super-phone/main/install.sh)
#
# BEFORE this: install Tailscale from the Play Store, sign in, and turn it on.
# Termux cannot sign the Tailscale Android app in for you (the app has no command line),
# so that step is manual. This script only detects the Tailscale IP.
set -u

BASE_URL="${WTP_BASE_URL:-https://raw.githubusercontent.com/patriotnewsactivism/super-phone/main}"
PORT="${WTP_PORT:-7777}"
STATE="$HOME/.wtp-exec"

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf '\n!!  %s\n' "$*"; }
ask()  { # ask "prompt" -> REPLY; reads from the terminal even when piped
  REPLY=""
  if [ -r /dev/tty ]; then printf '%s' "$1" > /dev/tty; IFS= read -r REPLY < /dev/tty || REPLY=""; fi
}

if [ ! -d /data/data/com.termux/files/usr ]; then
  echo "This installer must be run inside Termux on Android."; exit 1
fi
mkdir -p "$STATE" "$HOME/bin"

# ---------- 1. Tailscale IP ----------
is_ts_ip() { [[ "$1" =~ ^100\.([0-9]{1,3})\.[0-9]{1,3}\.[0-9]{1,3}$ ]] && [ "${BASH_REMATCH[1]}" -ge 64 ] && [ "${BASH_REMATCH[1]}" -le 127 ]; }
detect_ip() {
  local ip
  for ip in $( { ip -4 -o addr 2>/dev/null; ifconfig 2>/dev/null; } | grep -oE '\b100\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\b' ); do
    if is_ts_ip "$ip"; then echo "$ip"; return 0; fi
  done
  return 1
}

say "Step 1: looking for your Tailscale connection"
if [ -n "${TS_AUTHKEY:-}" ]; then
  warn "TS_AUTHKEY was set, but Termux cannot use it to sign in the Tailscale Android app. Sign in inside the Tailscale app instead. Ignoring it."
fi
TS_IP=""
if [ -n "${WTP_TS_IP:-}" ] && is_ts_ip "$WTP_TS_IP"; then TS_IP="$WTP_TS_IP"; fi
[ -z "$TS_IP" ] && TS_IP="$(detect_ip || true)"
tries=0
while [ -z "$TS_IP" ] && [ $tries -lt 3 ]; do
  warn "No Tailscale address (100.x.y.z) found. Open the Tailscale app, make sure it is signed in and switched ON, then come back."
  ask "Press Enter to check again, or type the phone's Tailscale IP (shown in the Tailscale app): "
  if [ -n "$REPLY" ]; then
    if is_ts_ip "$REPLY"; then TS_IP="$REPLY"; else warn "That is not a Tailscale IP (it should start with 100.)."; fi
  else
    TS_IP="$(detect_ip || true)"
  fi
  tries=$((tries+1))
done
if [ -z "$TS_IP" ]; then
  warn "Still no Tailscale IP. Finish the Tailscale steps in the README, then run this installer again."
  exit 1
fi
echo "$TS_IP" > "$STATE/tailscale_ip"
echo "Tailscale IP: $TS_IP"

# ---------- 2. Storage permission ----------
say "Step 2: storage permission"
if [ -e "$HOME/storage" ]; then
  echo "Storage access already set up."
else
  echo "Android will show a pop-up asking to allow Termux to access files. Tap Allow."
  termux-setup-storage || true
  for _ in $(seq 1 60); do [ -e "$HOME/storage" ] && break; sleep 1; done
  if [ -e "$HOME/storage" ]; then echo "Storage access granted."
  else warn "Storage access not detected yet. That's OK for super-phone; continuing."; fi
fi

# ---------- 3. Packages ----------
say "Step 3: updating Termux and installing python + termux-api"
pkg update -y || warn "pkg update had a problem; trying to continue."
pkg install -y python termux-api || { warn "Could not install python/termux-api. Check your internet and run the installer again."; exit 1; }

# ---------- 4. Listener ----------
say "Step 4: installing the listener"
if [ -n "${WTP_LOCAL_LISTENER:-}" ]; then
  cp "$WTP_LOCAL_LISTENER" "$HOME/bin/wtp-listen"
else
  curl -fsSL "$BASE_URL/wtp-listen" -o "$HOME/bin/wtp-listen" || { warn "Download of wtp-listen failed."; exit 1; }
fi
chmod +x "$HOME/bin/wtp-listen"
python -m py_compile "$HOME/bin/wtp-listen" || { warn "wtp-listen failed its check."; exit 1; }

# ---------- 5. Autostart ----------
say "Step 5: starting automatically whenever Termux opens"
LINE='pgrep -f "bin/wtp-listen" >/dev/null 2>&1 || { ~/bin/wtp-listen >>~/.wtp-exec/listener.out 2>&1 & }  # super-phone'
touch "$HOME/.bashrc"
grep -qF '# super-phone' "$HOME/.bashrc" || printf '\n%s\n' "$LINE" >> "$HOME/.bashrc"
echo "Added to ~/.bashrc."
echo "Optional: install the Termux:Boot add-on (same source as Termux) to start it after a reboot."

# ---------- 6. Start now ----------
say "Step 6: starting the listener"
pkill -f "bin/wtp-listen" 2>/dev/null || true
sleep 1
WTP_TS_IP="$TS_IP" nohup "$HOME/bin/wtp-listen" >> "$STATE/listener.out" 2>&1 &
sleep 2
if pgrep -f "bin/wtp-listen" >/dev/null 2>&1; then echo "Listener is running."
else warn "Listener did not stay running. See $STATE/listener.out"; tail -5 "$STATE/listener.out" 2>/dev/null; fi

cat <<EOF

==========================================================
 super-phone is set up.

 Phone Tailscale IP: $TS_IP

 Install the Termux:API app too (same source as your Termux,
 usually F-Droid). Brightness, flashlight, volume and direct
 SMS need it. Opening apps works without it.

 Test from a Mac that is signed in to the same Tailscale account:
   nc $TS_IP $PORT
 then type:   open maps
 then type:   y
==========================================================
EOF
