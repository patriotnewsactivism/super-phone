# Super-Phone (Android translator)

Source and build for the Android "translator" app: speech in -> structured action -> confirm gate -> Termux executor over Tailscale.

- **This repo (master):** Android source, build script, `PLAN-V0.2.md`, parser tests (`android/TestRules.java`), and the install sheet (`drive/INSTALL-SHEET.txt`). It is source/build only.
- **APK:** not in this repo. It ships in the Drive folder with a SHA-256; verify the hash against the APK before installing.
- **Legacy:** the earlier Termux listener (`wtp-listen`, `voice/`, `brain/`, `install.sh`) lives on branch `main`, tagged `legacy-termux-v0.1`. It is not merged into `master` and should not be used for anything new — it predates the confirm gate and auth.
