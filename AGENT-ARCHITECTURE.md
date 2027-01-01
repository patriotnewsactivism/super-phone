# Super-Phone Agent — architecture note (v0, 2026-12-31)

Matthew's target: a voice-first, always-available phone agent — hands-free speech in,
actions on the phone and on the web out, LLM planning, broad capabilities, permissions
granted and controlled by him. Not a command table.

## 1. Shape

    mic (always-on, foreground service)
      -> streaming ASR (realtime, partial transcripts)
      -> planner (LLM with tool schema + phone state + recent screen text)
      -> tool call(s)  <- structured JSON, never free-form shell
      -> policy gate (risk tier; Matthew's approval for consequential actions)
      -> executors on the phone
      -> verify result (screen state / HTTP / app log) -> feed back to planner
      -> spoken reply (TTS) + visible transcript / audit log

"Translator" is now the planner's tool-call decoder: sloppy speech -> intent + arguments,
with the tool schema bounding what can actually run.

## 2. Capability layers (weakest -> strongest)

| layer | gives | needs |
|---|---|---|
| A. Android intents / deep links (`am start`, `termux-open-url`, app URIs) | open apps, maps, dialer, share; send text via `termux-open`/intent extras | Termux + termux-am / termux-api (or the app itself) |
| B. App APIs via Termux:API | SMS, clipboard, brightness, torch, volume, location, notifications | Termux:API app + per-permission grants |
| C. Web brain (server-side, not on the phone) | search, fetch, read pages, cite sources, draft/summarise, make plans | LLM API with web tools; browser fetch |
| D. On-device UI automation: AccessibilityService (or Shizuku for a shell-level am/pm/input/settings) | tap/type/scroll through *any* app; the only route to "anything the phone can do" | app sideload, Accessibility enabled by hand, Shizuku via ADB once |
| E. Device owner / admin (dpm set-device-owner via ADB, no factory reset if done at setup) | lock/wipe, policy, silent permission control | one-time ADB provisioning; NOT root |

Root is not required for C/D/E, and E is optional.

## 3. Policy gate (must survive every phase)

- Every tool has a risk tier: `read` (get state/search/fetch), `navigate` (open app, open URL),
  `act` (type in app, submit form, change setting), `irreversible` (send SMS, call, purchase,
  delete, post, share location).
- read/navigate: can run on a single confirm-by-voice if the utterance was unambiguous;
  act: confirm dialog showing the exact tool + arguments; irreversible: explicit "yes" on screen
  (or long-press) — never inferred from a sloppy "yeah do it".
- The approval is for the **resolved** action, not the paraphrase. Same rule as voxbridge.
- Visible state: persistent notification "listening / acting", on-screen transcript,
  a stop word + hardware pause that cancels queued actions (voxbridge `pause` semantics).
- Web answers that claim facts must show their sources; no "most accurate" promise without them.
- Audit log: ts, transcript, tool, args, tier, approval, result. Redact message bodies by default.
- Permission grant is per capability, revocable in one screen; no blanket "admin all".

## 4. Phases (each ends in something demonstrable on the phone, with Matthew's approval)

P0 — Voice in, current scope out (no new privileges)
  Android app (or Termux + a thin launcher) with a foreground service: mic button / wake word ->
  streaming ASR -> planner -> `open_app` tool -> confirm -> `am start`. Reuses voxbridge
  translator + policy. Proves hands-free "open maps" and dictation to text.
  Check: no typing except the first permission grants.

P1 — Web brain (server-side tools)
  Add `web_search`, `fetch_url`, `read_page`, `draft_text`, `summarize` as server tools executed
  with the planner, with source citations returned to the phone. Proves "look this up / go to
  this site and tell me / quote this".
  Check: every factual answer carries URLs; the phone shows the transcript.

P2 — General app control (Accessibility + Shizuku)
  AccessibilityService with an explicit "allow Super-Phone to observe/control screen" grant;
  Shizuku optional for `input`/settings without accessibility. Tool loop: snapshot UI tree ->
  planner picks target node -> tap/type -> observe -> next. Bounded steps, stop on
  unexpected screens.
  Check: complete a 2-step flow in a non-Google app, with confirm at each `act` tier.

P3 — Proactivity + background
  Wake-word model, notification summary, scheduled tasks ("every morning at 8, tell me..."),
  device-owner optional for unattended admin (only if Matthew wants it).
  Check: phone locked + screen off, wake word routes correctly and stops on "stop".

## 5. Hard truths to decide up front

- Android 12+ kills background mic unless a foreground service with `microphone` type is
  running with a persistent notification; Android limits wake-word and screen-capture.
- Accessibility-driven control is powerful but fragile (UI changes) and Play-store policy
  hostile — this will be sideloaded, not Play.
- "Do anything" needs the LLM to see the screen; that means screen text leaves the phone
  unless we use an on-device model. Decide: cloud (capability, privacy cost) vs on-device
  (privacy, weaker). Likely hybrid: on-device wake word + intent; cloud planner for hard tasks.
- No agent is 100% accurate: verification + citations + approval is the safety design.

## 6. Build prerequisites (none of which this workspace has)

Android toolchain (JDK + SDK + Gradle) or EAS/React Native; a signing key; an LLM/ASR
provider key held on a server or encrypted on device; a phone with sideload permission;
one-time ADB for Shizuku/device-owner; explicit approval for each phone step.
Existing assets: voxbridge policy/approval layer (Python, 91 mocked tests), old wtp-listen
live on the phone; both stay as the executor fallback.