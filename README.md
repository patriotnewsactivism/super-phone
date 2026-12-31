# Super Phone — Android quick setup (MVP)

Control **your own** Android from a Mac or another trusted device using plain text over your private Tailscale network. No Grok, AI provider, cloud brain, API subscription, public port, root access or shared account is needed for this version. Every supported action gets a preview and waits for a separate `y`.

## 1. Tailscale FIRST

1. Go to [tailscale.com](https://tailscale.com/) and create **your own account**. This creates a private tailnet (your personal network). Do not join anyone else's network for this setup.
2. On Android install [Tailscale](https://play.google.com/store/apps/details?id=com.tailscale.ipn). Open it and join your account. Approve Android's VPN prompt and turn the connection on.
3. If you want to use an **auth key** instead of normal sign-in: in your own [Tailscale Keys page](https://login.tailscale.com/admin/settings/keys), generate a one-time, short-expiry, non-reusable key. On the Tailscale Android sign-in screen, tap the three dots → **Use an auth key**, paste the key and confirm. See the [official mobile auth-key instructions](https://tailscale.com/docs/features/access-control/auth-keys#register-a-mobile-device-with-the-auth-key). Never paste that key into Termux, a chat, this installer, or a shared file. If your phone is already signed in, skip this; it already has its own authenticated node.
4. Look at the IP at the top of the Tailscale phone app (it starts with `100.`). Write it down. It is your **phone IP**.
5. On your Mac install [Tailscale](https://tailscale.com/download) and sign in to the same tailnet. Find the Mac's `100.x.x.x` address in the Tailscale devices list. This is your **controller IP**. You can add other personally trusted devices later using your account.

Android owns the VPN and its credential store. Termux cannot sign into the Tailscale Android app, accept a VPN dialog, or silently grant Android permissions, so those steps must happen in the apps. The installer uses your already-authenticated phone IP and restricts requests to the controller IPs you enter.

## 2. Install Termux

1. On Android open [F-Droid](https://f-droid.org/) and install it. Android may ask you to allow installing apps from that browser; approve only the official F-Droid download.
2. In F-Droid install **[Termux](https://f-droid.org/packages/com.termux/)** and **[Termux:API](https://f-droid.org/packages/com.termux.api/)**. Install both from the same source; do not mix F-Droid, GitHub or Play Store packages. Open Termux:API once.
3. In Android Settings → Apps → Termux:API → Permissions, allow permissions needed for your actions (Camera for flashlight, SMS and Phone if you want direct SMS). For brightness, also allow **Modify system settings** under Settings → Apps → Special app access. Only grant permissions you want to use. Direct SMS can charge your carrier; preparing an SMS does not send it.
4. Open Termux. On a new installation, wait until it finishes preparing the terminal.

## 3. One command to install

Paste this **one line into Termux** and press Enter:

```sh
curl -fL --proto '=https' https://raw.githubusercontent.com/patriotnewsactivism/super-phone/setup-v1/install.sh -o "$HOME/super-phone-setup.sh" && bash "$HOME/super-phone-setup.sh"
```

The release installer is self-contained. It asks for the phone and trusted controller Tailscale addresses (no auth key), pauses for the Android storage permission, installs dependencies, writes the local listener, creates a Termux-managed service, starts it, and prints the test command once the listener is ready. Tap **Allow** when the storage permission appears; if you decline, the setup stops and you can rerun it after granting access.

If you already have an older Super Phone listener running, the new installer stops its own supervised service only. If port 7777 is still occupied, stop the old listener from its original Termux session first; do not kill unrelated processes.

## 4. Test from your Mac

Open Terminal on the Mac. Replace `100.73.14.36` with **your phone IP** from step 1 (the installer prints the exact line):

```sh
nc 100.73.14.36 7777
```

Type `open maps`, press Enter. It should say:

```text
About to run: open Google Maps. Type y to fire:
```

Read the preview. Type `y` and press Enter. Google Maps should open on the unlocked phone if installed and Android permits launching an app. Type any other answer to cancel; test this once too. Disconnect with `quit`. A disconnection, missing/invalid approval or 60-second approval timeout never executes that request.

If Android blocks background app launches, keep Termux visible and the phone unlocked. Some Android versions may require the owner to grant a relevant display permission; don't disable security protections. A successful request means Android reported no error, not that the app was visibly opened or an SMS was delivered.

## Commands

| Type this | Result after approval |
|---|---|
| `open maps`, `chrome`, `youtube`, `gmail`, `camera`, `settings`, `phone`, `messages`, `termux`, `tailscale`, `home` | Open an installed app or Android screen |
| `brightness 40%` or `brightness 100` | Set brightness |
| `torch on` / `torch off` | Flashlight |
| `volume 7` / `volume 3 ring` | Set the specified audio stream; hardware limits vary |
| `url https://example.com` | Open in the browser |
| `text +15551234567 Running late` | Open a draft; tap Send yourself |
| `sendtext +15551234567 Running late` | Direct SMS after explicit `y`, only with manually granted SMS permission |
| `help` / `quit` | List commands / disconnect (no Android action) |

Use a real destination only when you intend to send a text. Every action is from a fixed command list; arbitrary terminal commands, taps, swipes, calls, files, and app installation are outside this MVP. The service isn't a public API and does not contact any AI model.

## 5. Keep it running or turn it off

- On the phone, open Termux again to start its service supervisor after an app restart. Android may suspend background activity; set Termux battery usage to **Unrestricted** only if you want ongoing access. An Android reboot may need Termux reopened; unattended boot is not promised.
- Pause it: `sv down super-phone`
- Resume: `sv up super-phone`
- Disable automatic starts: `sv-disable super-phone` (disconnect Tailscale for immediate network isolation).
- Add or replace controller devices: join them to your own tailnet, then rerun the installer and enter their IPs separated by spaces; existing logs are retained. Remove old controller IPs when retiring a device. Only list devices you trust.
- Review the private request audit from Termux: `cat ~/.wtp-exec/log.txt`. It records timestamp, controller, request ID, recognized request, decision and result; SMS contents and URL details are omitted. No telemetry is sent by the listener.
- If it fails, run `sv status super-phone` and `tail -20 ~/.wtp-exec/listener.out`. Check both Tailscale apps are connected, the phone allows incoming connections, and the addresses match the ones entered. The service refuses to listen on Wi-Fi or all interfaces. If Tailscale cannot bind to your phone's IP, stop and request help rather than opening a public port.

### Security boundary

The phone owner controls the tailnet membership and the local allowlist of trusted controller addresses. Tailscale carries the network authentication/encryption; the listener is intentionally not a public web service. The `y` approval comes from the controller terminal, so only approve on a controller you personally operate or explicitly trust. Do not share the tailnet with untrusted devices. The installer never collects a Tailscale auth key or any AI credential.

### Developer verification

```sh
bash -n install.sh
python3 -m unittest discover -s tests -v
```

Offline tests exercise the same text protocol over TCP with all Android actions mocked. Real Android VPN binding, permissions, app launches, SMS and service behavior need the on-device acceptance test above. No SMS was sent in automated tests. The existing experimental `brain/` and `voice/` sources are unchanged and **not installed or used** by this no-provider MVP.

MIT license.
