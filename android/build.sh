#!/usr/bin/env bash
# Super-Phone v0.1 APK build — no Gradle: aapt2 -> javac -> d8 -> zipalign -> apksigner.
# Requires once: sdkmanager "platform-tools" "platforms;android-34" "build-tools;34.0.0"
# and a JDK 17+. Set ANDROID_HOME before running.
set -euo pipefail

: "${ANDROID_HOME:?$'Set ANDROID_HOME to your Android SDK path.'}"
API=android-34
BT="$ANDROID_HOME/build-tools/34.0.0"
PLATFORM="$ANDROID_HOME/platforms/$API/android.jar"
ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/app/src/main"
OUT="$ROOT/build"
DIST="${SUPERPHONE_DIST:-$ROOT/dist}"
APKNAME="SuperPhone-v0.1.apk"

command -v javac >/dev/null || { echo "javac (JDK 17+) not found"; exit 1; }
[ -f "$PLATFORM" ] || { echo "missing $PLATFORM — sdkmanager 'platforms;$API'"; exit 1; }

rm -rf "$OUT"; mkdir -p "$OUT/classes" "$OUT/compiled" "$DIST"

echo "[1/6] aapt2: resources + R.java"
"$BT/aapt2" compile --dir "$SRC/res" -o "$OUT/res.zip"
"$BT/aapt2" link -o "$OUT/unsigned.apk" -I "$PLATFORM" \
    --manifest "$SRC/AndroidManifest.xml" \
    --java "$OUT/gen" "$OUT/res.zip"

echo "[2/6] javac"
find "$SRC/java" "$OUT/gen" -name '*.java' | sort > "$OUT/sources.txt"
javac -source 17 -target 17 -nowarn -encoding UTF-8 \
    -classpath "$PLATFORM" -d "$OUT/classes" @"$OUT/sources.txt"

echo "[3/6] d8 (dex)"
find "$OUT/classes" -name '*.class' | sort > "$OUT/classes.txt"
"$BT/d8" --release --lib "$PLATFORM" --min-api 28 \
    --output "$OUT/compiled" @"$OUT/classes.txt"

echo "[4/6] package"
cp "$OUT/unsigned.apk" "$OUT/base.apk"
python3 - "$OUT/base.apk" "$OUT/compiled/classes.dex" <<'PY'
import sys, zipfile
apk, dex = sys.argv[1:3]
with zipfile.ZipFile(apk, "a", zipfile.ZIP_DEFLATED) as z:
    if "classes.dex" in z.namelist():
        raise SystemExit("classes.dex already present; refusing to duplicate it")
    z.write(dex, "classes.dex")
PY

echo "[5/6] zipalign"
"$BT/zipalign" -f 4 "$OUT/base.apk" "$OUT/aligned.apk"

echo "[6/6] sign"
# Keystore lives OUTSIDE the repo (default $HOME/.superphone/superphone-v01.keystore)
# so it never ships with the source. v0.1 identity only: for a permanent update
# path Matthew must own the key. Override with SUPERPHONE_KEYSTORE=...
KS="${SUPERPHONE_KEYSTORE:-$HOME/.superphone/superphone-v01.keystore}"
mkdir -p "$(dirname "$KS")"
if [ ! -f "$KS" ]; then
  echo "Creating NEW keystore at $KS (back this file up before any update build)."
  keytool -genkeypair -keystore "$KS" -storepass android \
      -keypass android -alias app -dname "CN=Super Phone" \
      -keyalg RSA -keysize 2048 -validity 10000 >/dev/null 2>&1
fi
# v2/v3 only: v1 signing appends META-INF entries after zipalign, which
# misaligns the archive; API 28+ (minSdk 28) reads v2/v3 fine.
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
    --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled true \
    --out "$DIST/$APKNAME" "$OUT/aligned.apk"
"$BT/apksigner" verify "$DIST/$APKNAME" && echo "verified signature"

echo
echo "built: $DIST/$APKNAME"
sha256sum "$DIST/$APKNAME"
echo "install on the phone (approve the sideload prompt yourself):"
echo "  adb install -r $DIST/$APKNAME"
