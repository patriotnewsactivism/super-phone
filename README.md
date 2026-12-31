# super-phone

Control your Android phone by typing simple commands from your Mac, over your own private Tailscale network. Every action asks you to confirm first by typing `y`.

Examples: `open maps`, `brightness 40%`, `torch on`, `url https://example.com`, `text 5551234567 Running late`.

## Before you start

You need an Android phone and a Mac (or any computer).

## Setup steps

1. **Create a Tailscale account.** Go to https://tailscale.com and sign up (Google, Apple, or email works). This creates your own private network, called a tailnet.

2. **Put the phone on your tailnet.** On the phone, install **Tailscale** from the Google Play Store. Open it, sign in with the same account, and turn the switch ON. Allow the VPN prompt if Android asks.
   This step is manual: Termux cannot sign in to the Tailscale app for you.

3. **Install Termux and Termux:API from F-Droid.** Do not use the Play Store versions; they are outdated.
   - On the phone, open https://f-droid.org in the browser and install the F-Droid app.
   - In F-Droid, install **Termux**.
   - In F-Droid, install **Termux:API**. (Both must come from the same place.)

4. **Run the installer.** Open Termux and paste this line, then press Enter:

   ```
   bash <(curl -fsSL https://raw.githubusercontent.com/patriotnewsactivism/super-phone/main/install.sh)
   ```

5. **Approve the storage pop-up.** If Android asks to allow Termux to access files, tap **Allow**.

6. **Allow Termux:API permissions.** Open the Termux:API app once. Then go to Android Settings, Apps, Termux:API, Permissions, and allow what it asks for. For brightness, also allow **Modify system settings** (Settings, Apps, Special app access, Modify system settings, Termux:API).

7. **Write down the IP.** At the end, the installer prints your phone's Tailscale IP (like `100.73.14.36`) and a test line.

8. **Test from your Mac.**
   - Install Tailscale on the Mac from https://tailscale.com/download and sign in with the **same** account.
   - Open Terminal and type (use your phone's IP):

     ```
     nc 100.73.14.36 7777
     ```

   - Type `open maps` and press Enter.
   - It replies `About to run: ... Type y to fire:`. Type `y` and press Enter. Google Maps opens on the phone.
   - Type anything other than `y` to cancel. Type `quit` to disconnect.

## Commands

| Type this | What happens |
|---|---|
| `open maps`, `chrome`, `youtube`, `gmail`, `camera`, `settings`, `phone`, `messages`, `termux`, `tailscale`, `home` | Opens that app |
| `brightness 40%` or `brightness 100` | Sets brightness (percent or 0-255) |
| `torch on` / `torch off` | Flashlight |
| `volume 7` or `volume 3 ring` | Volume 0-15 |
| `url https://example.com` | Opens a web page |
| `text 5551234567 Hello` | Opens the Messages app with the text filled in; you tap Send |
| `sendtext 5551234567 Hello` | Sends the SMS directly after you type `y` |
| `help` | Lists commands |

Every request and decision is logged on the phone in `~/.wtp-exec/log.txt`.

## Troubleshooting

- **"Connection refused" or "nc: connect failed"**: the listener isn't running. Open Termux and run `wtp-listen &`, or just close and reopen Termux (it starts automatically when Termux opens).
- **Times out / can't reach the IP**: check Tailscale is ON on both the phone and the Mac, and both use the same account. Check the IP in the Tailscale app.
- **Listener stops after a while**: Android may stop Termux in the background. Turn off battery optimization for Termux (Settings, Apps, Termux, Battery, Unrestricted). For starting after reboot, install **Termux:Boot** from F-Droid.
- **Brightness, torch, or volume fails**: install the Termux:API app from the same source as Termux and grant its permissions (step 6).
- **Tailscale IP changed**: run the installer line again.

## Limits

- The phone only listens on its Tailscale address, so only devices on your tailnet can reach it. Anyone on your tailnet who connects can send commands, but each one still needs `y`.
- Some apps (like Maps) may not open if they aren't installed.
- `sendtext` sends a real SMS, which may cost money. The default `text` command only prepares the message.

## License

MIT
