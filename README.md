# Super-Phone (Android translator)

Source and build for the Android "translator" app: speech in -> structured action -> confirm gate -> Termux executor over Tailscale.

- **This repo (master):** Android source, build script, `PLAN-V0.2.md`, and the test corpus. It is source/build only.
- **APK and install sheet:** not in this repo. They ship as release assets / in the Drive folder with a SHA-256; verify the hash before installing.
- **Legacy:** the earlier Termux listener (`wtp-listen`, `voice/`, `brain/`, `install.sh`) lives on branch `main`, tagged `legacy-termux-v0.1`. It is not merged into `master` and should not be used for anything new — it predates the confirm gate and auth.
