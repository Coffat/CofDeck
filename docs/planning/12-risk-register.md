# Risk register

Ratings are planning judgments, to be updated with evidence. Probability/impact: H/M/L.

| ID | Risk | P/I | Early signal | Mitigation / response | Owner and gate |
|---|---|---|---|---|---|
| RK-01 | Workspace is empty, so existing architecture and user constraints are unknown. | H/H | Repository or Spec Kit appears later with conflicting conventions. | Reconcile before code; move docs to project convention and preserve approved requirements. | Product owner; MT01-01. |
| RK-02 | LAN client isolation or firewall prevents pairing. | M/H | Discovery or socket cannot reach Mac on common router. | QR locator/manual address fallback; explicit diagnostics; no public port; test guest network. | Connectivity; MT01-02/04. |
| RK-03 | USB expectation cannot be met without ADB debug setup. | H/M | Requires developer mode, trusted RSA prompt or installed tooling. | Wi-Fi first; USB separate spike; publish limits or defer. | Architecture; MT01-02. |
| RK-04 | Provider quota interfaces are private, unstable or disallowed. | H/H | No official supported source or terms unclear. | Per-provider approval; no scraping/bypass; unsupported is valid. | Provider owner; MT02-01. |
| RK-05 | Subscription quota and API usage are confused in UI. | M/H | Fields share names/units but not semantics. | Provider-specific window model and source provenance; contract review. | Data/UI; MT02-02. |
| RK-06 | Agent session parsing exposes prompts, paths or secrets. | M/H | Raw logs include terminal output or credentials. | Data minimization, opt-in fields, redaction, no raw retention. | Privacy; MT02-05. |
| RK-07 | Mac actions become remote shell/privilege escalation. | M/Critical | Feature pressure requests arbitrary commands. | Typed action IDs, Mac-side allowlist, no network shell, security review. | Security; MT01-05/MT03-04. |
| RK-08 | Duplicate execution after reconnect affects service/container. | M/H | Reconnect resends pending request. | Idempotency classes, dedupe, no auto-replay, exact confirmation. | Protocol; MT01-07. |
| RK-09 | Old Android overheats or drains while display stays on. | H/H | Rising temperature, high idle CPU or rapid discharge. | Measure target hardware; ambient dim/poll reduction; no permanent wake lock; stop claim if fail. | Performance; MT01-02/MT03-01. |
| RK-10 | Dual native stack exceeds solo developer maintenance capacity. | M/H | Build/toolchain drift and slow cross-platform changes. | Keep protocol small; generate contracts; defer breadth; re-evaluate after vertical slice. | Engineering; MT01-01. |
| RK-11 | Mascot animation art is expensive or inconsistent. | M/M | States require many unique frames or large asset payloads. | State grouping, pre-render tests, static fallback, prioritize 3 core states. | Design; MT02-04. |
| RK-12 | Feature breadth causes long delivery and weak quality. | H/H | Several integrations started without exit evidence. | Strict 3-task sequencing and gates; finish one vertical slice; defer optional utilities. | Product; all masters. |
| RK-13 | Dynamic plugin ecosystem expands attack surface. | M/H | Need to load untrusted scripts for user customization. | Internal registries only; no third-party code loading until sandbox/signing/review design. | Architecture; MT02-07/MT03-02. |
| RK-14 | macOS permissions/security prompts limit control or create poor onboarding. | M/H | Launch/focus action requires unexpected Accessibility/full disk access. | Use native APIs; request narrowly; report denied state; avoid bypass. | Mac integration; MT01-05. |
| RK-15 | Imported layout/workflow corrupts config or embeds executable content. | M/H | Unbounded/malformed import changes action schema. | Versioned strict schema, size caps, preview, atomic rollback, no executable content. | Persistence; MT01-06/MT03-02. |
| RK-16 | Reference project licensing/brand assets are misunderstood. | L/H | Code/art copied without notices or brand permission. | Exact commit/license and NOTICE review; no brand/assets reuse; record attribution. | Legal/engineering; MT01-01. |
| RK-17 | Kiosk/always-on requirements are not available on personal unmanaged phone. | H/M | Lock-task requires device owner/DPC. | Use screen-on/immersive mode and user guidance; do not promise kiosk. | Android UX; MT03-01. |
| RK-18 | Distribution signing/notarization requirements delay release. | M/H | Clean install warns or app cannot update cleanly. | Choose signing route early; test install/update on clean machine; document artifacts. | Release; MT03-06. |
| RK-19 | Clipboard or trackpad leaks sensitive data or enables abuse. | M/Critical | Background collection or invisible input control proposed. | Exclude by default; separate consent, threat review, visible state and local kill switch. | Security; MT03-02/04. |
| RK-20 | Test fixtures leak into production UI as fake fallback. | M/H | App shows demo quota when provider fails. | Compile-time/test-only fixture separation; release scan; outage test. | QA; MT01-07/MT03-05. |

## Highest priority risks

Resolve RK-01, RK-03, RK-04 and RK-09 before making scope/time commitments. RK-07 and RK-08 are architecture blockers and must be addressed before exposing control endpoints.
