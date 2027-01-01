# Super-Phone companion app — v0.1 spec (build target: separate installable Android app)

Decided by Matthew: **separate app** (not a Termux GUI). Termux + listener stay as the
Mac/remote bridge; this app is the on-phone voice surface.

## v0.1 scope (one screen, one voice input, one proposed action)

- One Activity. Big **Speak** button → Android's `SpeechRecognizer`
  (`ACTION_RECOGNIZE_SPEECH`, i.e. the same mic Google uses; **no runtime permissions in
  v0.1** — no RECORD_AUDIO, no SMS, no accessibility).
- Transcript shown. Parser = the proven voxbridge rules, ported to Java:
  strip punctuation/filler, negation/compound/task-request guards fail closed
  ("do not open maps", "open maps and chrome" → refuse/clarify), then allowlist match
  (Maps, Chrome, YouTube, Gmail, Camera, Settings, Phone, Messages) with the same
  confidence/ambiguity thresholds. Unmapped → "I didn't catch one app — try again".
- **Approval lives inside the app:** a dialog showing the resolved app name, package and
  exact intent, with explicit **Yes** / **No** buttons. Default is No. No voice-approval
  in v0.1 — a spoken "yes" is not proof; it must be a tap.
- On Yes: `startActivity(ACTION_MAIN / CATEGORY_LAUNCHER / setPackage(pkg))`.
  On any failure: show the error; never auto-retry.
- Audit: append `{timestamp, transcript, resolved, decision}` to
  `getFilesDir()/superphone.log` (app-private). Never log other apps' content.
- Open URL is explicitly **out** of v0.1 (it needs an approval design for arbitrary
  destinations; keep to the app allowlist first).

## Acceptance checks (all must pass before Matthew installs anything)

1. Fresh install → app opens → tap Speak → say "open Google Maps" → dialog shows
   *Google Maps (com.google.android.apps.maps)* → tap Yes → Maps opens.
2. Say "do not open maps" / "open maps and chrome" / "set an alarm" → no dialog with an
   enabled action; app explains and asks again. Nothing launches.
3. Tap No on the confirm dialog → nothing launches, log records `decision: no`.
4. Airplane-mode / no speech service → app shows a clear error, no crash.
5. `adb shell pm list packages` unchanged by the app; Play Protect warning expected on
   sideload — note it to Matthew in advance.
6. Rotate the phone mid-dialog → dialog must still require an explicit tap (no
   state-loss auto-approve).

## Build path (this sandbox has NO Android SDK — verified)

```
# one-time toolchain (on the build host):
sdkmanager "platform-tools" "platforms;android-34" "build-tools;34.0.0"
./build.sh          # aapt2 link -> javac -> d8 -> zipalign -> apksigner
```

`build.sh` produces `dist/SuperPhone-v0.1.apk` signed with a debug (or Matthew's own) key.
Sideload on the phone (unknown-sources for this one install). Real-device test is required
before any wider capability; SMS/settings/accessibility are later phases, each with their
own permission prompt and safety review.

## Files

- `app/src/main/AndroidManifest.xml`
- `app/src/main/java/com/donmatthews/superphone/MainActivity.java`
- `app/src/main/res/layout/activity_main.xml`, `res/values/strings.xml`, `res/values/themes.xml`
- `build.sh` (no Gradle: aapt2 + javac + d8 + apksigner directly)
