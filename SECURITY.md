# Security

By default, Skyfall's security boundary is one Mac, one model,
and no network use except model downloads and update checks. The optional
local vision-answering server below is off by default and only talks HTTP to a
loopback address.

## The local-only boundary

- **Built-in inference is local.** The model runs in-process through `liblitert-lm.dylib`
  (Apple Neural Engine decode, GPU vision encoder). With built-in inference
  there is no server, no HTTP client and no subprocess on the hot path; apart
  from the optional loopback vision server below, the only network use is the
  onboarding download of the model files and the update check below.
- **Loopback only.** Anything that could talk to an inference endpoint is
  pinned to loopback or in-process; a non-loopback endpoint is rejected.
- **Nothing leaves the machine by default.** Screen frames, prompts, transcripts and
  action logs stay on the Mac. The app never appears in its own screen
  captures (both panels are `.sharingType .none`).
- **Optional local vision answering.** Off by default. When configured, visual
  questions can be sent to a local OpenAI-compatible vision server: the first
  hop is pinned to loopback (`127.0.0.1`, `localhost`, or `::1`), proxies are
  bypassed, and HTTP redirects are refused. Settings save only a validated,
  normalized loopback server root (no credentials, query, or fragment) and
  model; rejected drafts stay only in the Settings view.

- **Consent and precedence.** For the `skyfall` CLI, explicit flags
  (`--vision-server`, `--vision-model`, and `--vision-allow-live-screen` for
  live capture) take precedence, then `SKYFALL_VISION_*` environment variables
  (including `SKYFALL_VISION_ALLOW_LIVE_SCREEN`), then CLI defaults if set. The
  app reads only its own defaults and never those environment variables or CLI
  flags. In the app, turn on **Enable local vision answering** and enter the
  server and model; live front-window capture also needs the separate **Share
  the live focused window** switch. That grant is bound to the exact displayed
  validated server and model: editing the server or model, turning vision
  answering off, or clearing settings revokes it immediately, while changes
  made outside Settings revoke it when Skyfall next observes them (on reload,
  before a request, or before upload). Explicit image files do not share live
  screen pixels.

- **Capture and send checks.** Live capture uses isolated single-window capture
  (`SCContentFilter(desktopIndependentWindow:)`) and declines when the focused
  window cannot be uniquely matched. On both app and CLI live paths, Skyfall
  checks the frontmost app, focused window and focused field (refusing
  password/secure fields) around capture and again immediately before sending.
  App sessions additionally recheck their current configuration and consent
  immediately before upload. These are point-in-time checks, not continuous
  monitoring.

- **Size, cleanup and trust.** Live images fit within 800 × 512 pixels unless
  you choose higher resolution (up to 1440 pixels wide); explicit image files
  are sent at their original size. Captures are written to a temporary folder
  and deleted when the request completes; a crash or forced termination can
  leave a temporary file behind. Skyfall cannot verify what a user-selected
  local server logs, keeps, or forwards after receiving the image or question;
  it may retain earlier requests, and changing or clearing Skyfall's settings
  does not delete those copies. The local server is trusted.

## Permissions

| Permission | Why | If denied |
|---|---|---|
| Accessibility | Walk the frontmost app's AX tree | `--tree-file` fixtures still work; the live tree does not |
| Screen Recording | Capture frames for vision grounding and opt-in live visual answers | Vision grounds nothing; the tree path still works |
| Microphone | The voice path (optional) | Typed requests still work |

## Model integrity

- Every downloaded artifact is verified against the SHA-256 pinned in
  `config/models.lock` (onboarding) or `config/runtime.lock` (release builds);
  a mismatch deletes the file and reports.
- The app bundle is Developer ID signed with the hardened runtime and
  notarized; `spctl --assess` + `stapler validate` on a downloaded DMG prove
  the bundle and its ticket (docs/RELEASING.md, "Verifying a downloaded
  build").

## Updates

At launch and once a day the app asks the GitHub API for the list of Skyfall
releases; the request carries nothing about the user, and Settings turns it
off. A click on "Update and Relaunch" downloads the DMG. It is installed only
if it is signed with the same Developer ID team and has the same bundle id as
the running app, and the old version is put back if the new one does not start.

## Confirmation gate

Irreversible words in a task or an element label (`delete`, `submit`,
`empty trash`, …) set `needs_confirmation`; the cascade reports it and never
auto-acts, whatever the confidence. The app asks for a physical click before
such an action, unless the user chose "Never ask" in Settings: that turns off
every confirmation, is off by default and is explained each time it is chosen.

## Reporting

Open an issue, or email the maintainer for anything you would rather not
disclose publicly. Reports about the model boundary (an endpoint that leaves
loopback, a frame that leaves the machine, a download whose checksum is not
verified) are the most interesting ones.
