# Super-Phone v0.2 — smart brain, narrow executor (design)

## Trust boundary (no exceptions)

- **Model/planner runs on the controller** (the Mac, or a server). It sees speech
  transcripts + user text + optionally screen summary, and returns a **schema-constrained
  plan**. It never returns shell, never executes, never approves.
- **The phone has no model and no raw shell.** It receives the plan, validates it locally
  against Matthew's granted capabilities, renders the approval from **its own validated
  plan**, executes one step at a time, stops on unknown outcome, no auto-retry.

## Plan schema (example)

```json
{
  "plan_id": "p-9f3a…",
  "source": {"transcript_redacted": "open example.com and tell me what's there"},
  "steps": [
    {"id": 1, "kind": "open_url", "params": {"url": "https://example.com"},
     "review": "Open https://example.com in Chrome"},
    {"id": 2, "kind": "read_page", "params": {"url": "https://example.com"},
     "review": "Read the page and report its text"}
  ]
}
```

Allowed `kind` values (v0.2): `open_app` (exact package+component), `open_url`
(scheme + allowed domains), `read_page` (fetch via controller? or on-phone), `draft_text`
(no send), `none`. `send_sms` and `settings_change` are **not** in v0.2 — they require a
separate build with their own review and recipients.

## Local validation (phone, deterministic)

1. Every step kind is in the allowed set for that capability.
2. `open_app`: package + component must equal a configured allowlist entry.
3. `open_url`: scheme must be https (or http only to explicit allowlist); host must be
   allowed (or all hosts allowed only if Matthew grants "open any site").
4. `read_page`: same host rules; no credentials, no POST, no downloads.
5. Steps execute in order; a step with an unknown/missing result stops the plan and
   asks; nothing is retried automatically.
6. If the controller revises the plan after approval → new approval required.

## Capabilities (granted, revocable, per-action)

- `app.launches` (list of apps), `web.open` (domains or all), `web.read` (same).
- Each has on/off; revocation blocks new actions immediately and is logged.
- No "admin/all" switch. SMS/settings are separate later capabilities with their own grants.

## Approval

- Phone-rendered dialog: action, target, parameters, and the exact effect.
- Default No; no voice approval; dialog is not dismissible-to-yes.
- If the plan changes after approval → ask again.

## Privacy / logs

- SMS bodies and full transcripts redacted by default in logs; retention shown.
- Controller keeps the API key; the phone never receives it.

## What v0.2 needs from Matthew

1. A controller relay target (his Mac or a small server) and Grok/LLM access on it.
2. Which capabilities first: app launches + web open/read (proposed), SMS/settings later.
3. Whether web reads happen on the phone (needs INTERNET permission here) or on the
   controller and only text/result comes back (privacy-friendly; proposed default).

## Build notes

- v0.1 app currently has **no INTERNET permission** and no model, so a relay needs a
  new version (new versionCode, same key so it updates over v0.1).
- Phone renders approval; controller's description is never the thing approved.
