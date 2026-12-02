# Product specification

**Product:** CofDeck — personal developer and AI-agent control center  
**Version:** Planning baseline 0.1 · 2026-11-28

## Vision

Turn a spare Android phone into a calm, glanceable companion for a Mac developer: show trustworthy local status, launch prepared workspaces, and run safe, user-approved actions. The Mac remains the authority for credentials and execution. The phone is a touch surface, not a remote shell.

## Users and primary job

Primary user: one developer with an Apple Silicon Mac and an older Android phone on the same private network. Core job: “At a glance, tell me what is happening on my Mac and let me start a known project action without switching context.” Secondary job: show supported AI-provider usage and agent activity where the data source is verified.

## Product principles

1. Local-first; no mandatory cloud account or separate subscription.
2. Truthful status with source, timestamp, staleness and explicit unavailable states.
3. Mac-authoritative credentials and action execution.
4. Safe-by-default action registry; no arbitrary commands from the phone.
5. Calm ambient UI and optional original plush characters; reduced motion always available.
6. Extensible internal contracts before public plugin execution.
7. Measure on the intended old phone before setting energy or performance promises.

## Scope by release

### First usable release (Master Task 01 gate)

- Native Android shell and macOS companion skeleton.
- One-time authenticated LAN pairing, revocation, heartbeat, reconnect and truthful stale state.
- Versioned typed protocol and local configuration persistence.
- Application discovery/launch, open URL/file/folder and a small set of native safe actions.
- Basic CPU/memory/battery/network readings where macOS APIs permit and with permissions documented.
- Editable basic dashboard layout, local save/restore, portrait/landscape adaptation.
- Secure logs with redaction, test harness and installable developer builds.

### Product identity expansion (Master Task 02 gate)

- Provider adapters only for sources that pass individual source and security review.
- Claude/Gemini first candidates; Codex and Antigravity remain gated by evidence and supportability.
- Quota history/notifications with provider-specific windows and explicit provenance.
- Two original production-quality mascots and deterministic state machine.
- Passive agent session center, workspace launcher, Docker read-only/list/log capabilities, safe workflows, prompt snippets, Git status and context switching as individual capabilities pass acceptance.
- Advanced dashboard profiles and layout customization.

### Product completion (Master Task 03 gate)

- Ambient mode, accessibility and visual polish; import/export and backup/restore.
- Remaining utilities selected by user value and separate threat review: Pomodoro, media controls, clipboard with consent/redaction, remote trackpad, deeper system metrics.
- Battery/thermal hardening, packaging/signing/install/onboarding, documentation, security review, end-to-end and soak evidence.

## Functional requirements

### Pairing and connection

- Pair only after explicit confirmation on both Mac and Android; QR encodes a short-lived challenge, never a long-term secret.
- Bind device identity to a revocable key. Reject replayed pairing challenges and expired sessions.
- Use TLS with pinned/trusted companion identity; do not expose a public listener or recommend port forwarding.
- Display connected, reconnecting, disconnected, stale and pairing-required states with last-seen time.
- On reconnect, sync state snapshots and event cursor. Never replay a non-idempotent action automatically.
- USB transport is not a baseline requirement until a spike proves a safe, simple supported path.

### Action control

- Phone invokes a registered action ID plus schema-validated arguments.
- Mac validates device authorization, action capability, parameters, rate and confirmation requirement before execution.
- Each execution returns accepted/running/succeeded/failed/cancelled/expired plus a correlation ID and safe human-readable result.
- Timeout and cancellation behavior are declared per action. Destructive and privacy-sensitive actions require confirmation on the Mac or a documented secure confirmation flow.
- First release supports launch/activate app, open URL, open selected file/folder and user-configured Shortcut/AppleScript references. No network-origin arbitrary shell string.

### Dashboard/widgets

- Core widgets: connection, clock/date, app launcher, workspace shortcut, system snapshot, quota slot and agent slot.
- Edit Mode required for layout changes. Save atomically; recover last valid configuration after corrupt import.
- Widget schemas declare required capability, data freshness, permissions, min/max size, orientation behavior and fallback state.
- Multiple profiles and import/export are Task 03. No third-party executable plugin model in initial releases.

### Provider usage and agent activity

- Provider adapter returns typed optional windows, reset timestamp, unit, measured value, limit, source kind, observed time and error state.
- Distinguish subscription quota, API billing, token counts and provider-specific credits.
- Do not derive percentages/reset countdown if inputs are missing. Mark stale after adapter-specific freshness threshold and surface source path.
- Agent session state is observational; no invented progress percent. Each adapter states supported actions separately from observation capability.
- Credential access stays on Mac, uses the native secure store or supported CLI session. Never ship provider tokens to Android.

### Workspaces, Docker and workflows

- Workspace is a Mac-owned, user-configured set of directory, app launch entries, service definitions and health checks.
- Start only services the user explicitly registered and which CofDeck started/owns; never kill an unrelated process/container.
- Initial Docker capability may be read-only. Mutations require per-action confirmation and ownership checks.
- Workflow steps are typed actions with dependencies, timeout, retry policy, stop-on-failure, cancellation and execution log. No dynamic script composition on Android.

### Mascots and ambient mode

- Cloo/Gemi are editable working names, original designs, separate palettes/silhouettes, no third-party character likeness.
- Mascot state derives only from actual provider/agent state; priority order documented in `13-mascot-asset-specification.md`.
- Provide static fallback, reduced-motion, intensity control and disable option.
- Ambient mode reduces brightness/update frequency and animation; user chooses timeout and quiet hours. Screen burn-in mitigation and target hardware soak required.

## Non-functional requirements

- Security: authenticated pairing, least privilege, validated actions, replay defense, rate limits, redacted audit logs, secure credential stores.
- Reliability: idempotent reads; action IDs/correlation IDs; no duplicate execution on reconnect; explicit stale state.
- Performance: set launch, latency, memory, battery and thermal budgets after the real-device benchmark. Do not claim numbers before evidence.
- Accessibility: dynamic text where practical, contrast, touch target review, TalkBack labels, reduced motion, keyboard navigation for Mac setup.
- Privacy: local-only by default; minimum data retention; no raw logs/clipboard or raw provider payload retention by default.
- Maintainability: module boundaries and adapter contracts; internal extension points before public plugin API.

## Explicit exclusions / gates

- No arbitrary shell command endpoint, bypass of macOS prompts, provider authentication bypass, automated agent approval, public remote access, cloud sync, or production fake data.
- USB, remote trackpad, clipboard synchronization, destructive Docker control, public plugin distribution, and broad provider coverage are gated by separate evidence and security decisions.
- “Always-on kiosk” is not guaranteed on unmanaged Android devices; use user-selected screen-on/immersive behavior and report platform limits.

## Success measures

1. A new trusted pair can be established and revoked with auditable test evidence.
2. A prepared app/workspace action reaches the correct Mac target with a clear result and no shell-string transport.
3. A lost connection never leaves the display falsely green or replays a hazardous command.
4. Every displayed quota datum is traceable to a source and observation time; unsupported sources are honestly unavailable.
5. Target phone passes measured soak and accessibility checks before release claims are made.
