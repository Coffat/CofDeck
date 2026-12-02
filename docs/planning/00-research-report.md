# CofDeck research report

**Status:** research synthesis for planning, not production validation  
**Reviewed:** 2026-11-28  
**Repository baseline:** the supplied workspace was empty; no source tree, git metadata, Spec Kit constitution, Android device, or `adb` executable was available. `xcodebuild` is present on the inspected Apple Silicon macOS host. Conclusions below distinguish published evidence from unverified product assumptions.

## Executive summary

CofDeck is feasible as a local-first Android controller paired with a macOS companion, but the original feature list is too broad for a credible first delivery. The strongest defensible architecture is a native Android client plus a small native macOS menu-bar companion, communicating over authenticated TLS WebSocket on the LAN. Implement Wi-Fi first. Treat USB as an experimental transport because the readily documented route, ADB reverse, requires developer options, USB debugging, a trusted RSA prompt, and a host-side ADB tool; this does not meet a plug-and-play consumer pairing promise.

Build a deliberately small action allowlist and observable protocol before adding dozens of widgets. Mac app launch/open/focus and basic system status are the first control slice. Arbitrary shell execution, remote approval of agent prompts, destructive Docker commands, clipboard sync, and remote trackpad are excluded from the initial slice and require separate threat reviews. Use deterministic state and explicit provenance; unavailable provider data must render as unavailable, never as a fabricated quota.

The research changes the original product emphasis: quota is not a reliable differentiator by itself. PhoneBox advertises a broad Android desk panel and AI coding status; CodexBar already aggregates a large and changing set of quota sources; AgentDeck focuses on local agent sessions across screens; Macro Deck provides customizable controls and a plugin protocol. CofDeck should differentiate through safe developer workspace actions, transparent capability reporting, a polished Android-first ambient dashboard, and original plush characters. Avoid copying their implementation wholesale; re-evaluate licenses and dependency boundaries before any reuse.

Recommended stack: Kotlin + Jetpack Compose on Android; Swift + SwiftUI for the macOS companion; SQLite-backed local configuration/history on each host as needed; versioned JSON protocol over `wss`; macOS Keychain and Android Keystore for secrets. Keep the macOS companion as the authority for actions and credentials. Use pre-rendered mascot animation assets rather than real-time 3D.

There is no evidence yet for working USB pairing, provider quotas on the user’s accounts, Antigravity access stability, old-device thermal behavior, or mascot asset cost. These are explicit gates, not assumptions to hide in implementation.

## Workspace and evidence boundary

- Inspected `CofDeck/`: empty; no source files, git repository, or project conventions existed at inspection time.
- Host inspection: Apple Silicon macOS; `xcodebuild` and Java exist; `adb` was not found on PATH. The user identified the target phone as realme 7 with realme UI 3.0, Wi-Fi available, and a USB cable connected to the Mac. A local USB inventory query did not return a Realme/Android match, so USB data access is not yet confirmed.
- realme's published specs list realme 7 Wi-Fi 2.4/5 GHz 802.11 a/b/g/n/ac; realme's UI 3.0 rollout page included realme 7, and the manufacturer describes UI 3.0 as Android 12-based. Confirm the handset's exact Android version/build in Settings because rollout and regional variants can differ. Sources: [realme 7 specs](https://www.realme.com/global/realme-7/specs), [realme UI 3.0 rollout](https://www.realme.com/my/realme-ui-3).
- Reference repositories were reviewed through their public repository pages, README/docs and published metadata. A full local clone, dependency graph/license scan, issue-by-issue triage, and executable source-level integration audit were not possible in this empty workspace. Do not represent this report as a complete source audit.
- The public source reflects a moving upstream snapshot; links should be rechecked when implementation starts.

## Reference project findings

| Project | Published strengths relevant to CofDeck | Reuse stance | Caveat |
|---|---|---|---|
| [PhoneBox](https://github.com/ersinkoc/phonebox) | Android phone as customizable control panel; host agent for macOS/Windows/Linux; USB or paired Wi-Fi; drag/resize widgets; many AI sessions and system widgets. Repository page identifies MIT. | Study transport fallback, host-authoritative shortcuts, layout editor and capability boundaries. Consider isolated reuse only after source and notices review. | Direct product overlap is high. Current feature claims and internal architecture need source audit. Published setup says APK comes from releases, not app stores; verify distribution and signing before comparison. |
| [CodexBar](https://github.com/steipete/CodexBar) | Provider-specific usage adapters; README distinguishes OAuth/CLI/local sources, notes Gemini quota source and experimental Antigravity routes. | Treat as a research reference and possible subprocess/adapter inspiration only; prefer official supported interfaces. | Some provider routes rely on browser cookies, internal endpoints or experimental probes. These are not automatically acceptable or stable for CofDeck. User plan explicitly forbids auth bypass and unsupported access. |
| [AgentDeck](https://github.com/puritysb/AgentDeck) | Local agent session observation across native apps, Android and hardware surfaces; repository page identifies MIT. | Study event-driven session observation, honest capability labeling and multi-surface architecture. | Focus is agent status/control, not full developer workspace control. Current compatibility requirements are version-sensitive. Do not couple CofDeck to its internals without a reviewed API/license fit. |
| [Macro Deck](https://github.com/Macro-Deck-App/Macro-Deck) | Profiles, folders, widgets, workflow integrations, public plugin SDK/protocol, web-based editor/client. Repository page identifies Apache-2.0 and third-party notices. | Study widget schema, plugin packaging and editor concepts; avoid adopting a plugin ecosystem in MVP. | Macro Deck 3 is described upstream as active development and potentially incomplete/unstable. Its branding is expressly outside the Apache license. |

The repository snapshots surfaced substantial activity, but star counts and recent commits are weak proxies for maintenance quality. Before selecting a dependency, inspect the exact tag/commit, open and closed security issues, release cadence, transitive dependencies, platform support, and license obligations. No code is copied in this planning package.

### Source-level details visible in project documentation

- PhoneBox’s [contributing/security notes](https://github.com/ersinkoc/phonebox/blob/main/CONTRIBUTING.md) describe a loopback host reached through ADB reverse, with optional Wi-Fi endpoints allowlisted in `Lan.cs`, TLS pinned to the paired certificate, and a per-widget control check. Its phone sends identifiers, not commands/paths/URLs; provider tokens, keys and commands remain in the computer-side configuration. This is a strong pattern to study, while the ADB-first path still creates setup friction for CofDeck.
- AgentDeck’s [release notes](https://github.com/puritysb/AgentDeck/blob/master/CHANGELOG.md) document a same-machine browser-origin issue in a daemon/WebSocket trust path that was subsequently fixed. This reinforces that loopback and “local only” do not by themselves defend against malicious web pages; CofDeck must validate Host/Origin where relevant and authenticate every privileged request.
- AgentDeck’s [installation requirements](https://github.com/puritysb/AgentDeck/blob/master/docs/install.md) show a multi-runtime footprint (native Apple app plus Node bridge/tooling and native dependencies for some integrations). This is capable but not a model to copy blindly for a solo-maintained CofDeck.
- Macro Deck’s [repository documentation](https://github.com/Macro-Deck-App/Macro-Deck) explicitly describes a web-based host/client architecture, signed/reviewed Store packages and an Apache-2.0 code license with branding excluded. This supports studying its trust and editor concepts; it does not make its marketplace or branding free to reuse.
- CodexBar’s [provider overview](https://github.com/steipete/CodexBar) lists heterogeneous OAuth, CLI, browser-cookie and experimental source routes. The documentation alone does not establish that every route is an officially supported provider interface; CofDeck must review provider policy and terms separately.

These are source-backed design observations from published repository documentation, not a line-by-line audit of every source module or dependency. Exact commit-level code review, issue triage and license scanning remain MT01-01/02 work before any reuse decision.

## Architecture alternatives

| Option | Advantages | Costs and risks | Decision |
|---|---|---|---|
| Native Android + native macOS companion | Strong OS integration, dependable lifecycle, proper Keychain/Keystore use, native application discovery and launch, good touch/ambient performance. | Two app targets and language stacks; transport and protocol need explicit ownership. | **Recommend.** Keep the first release modular and narrow. |
| Android web/PWA + local macOS web backend | Fast shared UI; easy browser-based dashboard editor. | Background and kiosk limitations vary; weaker native integration; local TLS/origin hardening still required; packaging and device behavior less predictable. | Do not choose as the core application. A browser-based Mac editor can be reconsidered later. |
| Single cross-platform framework | Shared UI and fewer UI codebases. | Does not remove native macOS permission, application-control, or Android power work; plugin/native bridge complexity. | No demonstrated benefit for this product’s OS-specific control plane. Revisit only if a spike shows native cost is prohibitive. |
| WebSocket LAN + ADB reverse USB | Simple shared command protocol; WebSocket libraries/native APIs are established. | USB mode depends on ADB/debug authorization and installed host tooling; LAN needs pairing, TLS, discovery and firewall UX. | Wi-Fi is launch transport. USB is a separate feasibility gate, not a launch guarantee. |

## Integration findings

### Quota and usage

Quota is provider-owned and source-specific. CodexBar’s published provider list demonstrates that Claude, Gemini, Codex and Antigravity may be sourced differently; it labels Antigravity experimental and distinguishes OAuth, CLI, and local sources. This is evidence of implementation routes in that project, not a guarantee that those routes are officially supported or durable. CofDeck should start with a source transparency model (`official_api`, `supported_cli`, `local_supported_file`, `experimental`, `unsupported`) and only expose a provider when its source passes policy, credential, stability, and contract review.

Do not equate API billing with subscription quota. Do not compute “remaining” or reset time unless upstream gives the required values. Store observation timestamp, source kind, freshness, and provider-defined window IDs. Keep provider-specific detail behind adapters; normalized fields are optional and lossless raw provider payloads should not be retained by default.

### Agent status

Prefer official hooks or documented local event streams when available. Where not available, support only passive observation of explicit log formats and label it as best-effort. Never invent task percentage. “Working”, “waiting”, “completed”, and “failed” are only shown when an integration can distinguish them. Remote agent steering or permission approval is out of scope until agent vendors expose supported mechanisms and a separate approval security design is accepted.

### macOS control

Use native Launch Services / `NSWorkspace` for opening applications, URLs, files and folders. Focus/status queries may need app activation or Accessibility privileges depending on implementation; request such access only when the feature needs it and report denial clearly. Apple’s archived automation guide states GUI scripting uses accessibility and requires the user to enable it per app. AppleScript/Shortcuts are optional local actions configured and approved on the Mac. Android sends a registered action ID and validated arguments, never shell source.

### Android long-running use

Keep-screen-on is an explicit user setting. Avoid permanent CPU wake locks: Android’s guidance says wake locks can quickly drain battery and should be used only when necessary. Use foreground lifecycle and adaptive polling only for user-visible functionality; let the system suspend when idle. Kiosk/lock-task is not a normal consumer-app toggle: Android documents DPC allowlisting for lock task. CofDeck should use immersive mode/screen pinning instructions and device-specific fallback rather than claim managed-kiosk behavior.

## Preliminary UI direction

Three concepts should be validated with actual 16:9 and 20:9 device mockups:

1. **Twin companions:** two mascot/quota areas dominate the top half; quick actions form a compact lower dock. Warm and distinctive but can waste scarce screen area.
2. **Developer cockpit:** task/status strip, compact mascot pair, then launch/workspace actions. Highest information density, risk of looking like a crowded monitoring dashboard.
3. **Ambient desk tile:** one hero clock/connection line, mascot duo, quota as small truthful indicators, one configurable quick-action row. Best fit for always-visible phone beside Mac; detailed data lives on drill-in screens.

Recommend concept 3 as default, with concept 1 available as a profile. Validate thumb reach, glance comprehension, text legibility, status state colors, reduced-motion, and screen burn-in before locking tokens. Do not use decorative gradients/glass cards to imitate polish.

## Required spikes before implementation commitment

| Spike | Method and evidence | Pass condition | Current result |
|---|---|---|---|
| Wi-Fi pairing | Prototype Android ↔ Mac on guest and private LAN; pairing QR/PIN, certificate pinning, revoke, reconnect, replay test. | Pair/revoke and recover without public endpoint; stale state truthful; unauthorized device cannot execute. | Target realme 7 has Wi-Fi; spike not run until app skeleton and same-LAN test. |
| USB path | On target Android + Apple Silicon Mac, test ADB reverse after install; document setup, trust prompt, reconnect, USB mode. Explore non-ADB route separately. | Clear consumer setup with no hidden debug dependency, or classify USB experimental/defer. | Cable is connected, but `adb` is not installed and USB data recognition is not confirmed. Current recommendation: Wi-Fi first; USB remains deferred. |
| Provider evidence | For each provider, inspect official docs/CLI support and account permissions; implement read-only probe only after policy review. | Reproducible, permission-compliant source; provider-defined windows and resets; failure states. | Not run; no provider accounts or source implementation. |
| App discovery/launch | Native Swift spike enumerates installed apps and launches allowlisted bundle IDs, paths, URL/file. | No shell interpolation; explicit result and app-denied errors. | Not run. |
| Old-phone soak | 8-hour screen-on and ambient runs on actual target Android; collect thermal/battery/CPU/RAM, poll load and display brightness. | Targets set from measured baseline; no crash/reconnect storm; safe thermal behavior. | Not run; target device model unknown. |
| Mascot asset pipeline | Create two stills + 3-state animation prototype; compare WebP/APNG/Lottie/sprite sheet on device. | Visual consistency and state mapping at measured size; decode/memory budget; reduced-motion support. | Not run. |

## Sources checked (2026-11-28)

- [PhoneBox repository](https://github.com/ersinkoc/phonebox), README and linked setup/contributing pages.
- [CodexBar repository](https://github.com/steipete/CodexBar), README and provider overview.
- [AgentDeck repository](https://github.com/puritysb/AgentDeck), README and linked platform docs.
- [Macro Deck repository](https://github.com/Macro-Deck-App/Macro-Deck), README, developer docs and license notice.
- [Android: ADB](https://developer.android.com/tools/adb) and [run on hardware](https://developer.android.com/studio/run/device): USB debugging trust prompt and wireless debugging prerequisites.
- [Android: keep device awake](https://developer.android.com/develop/background-work/background-tasks/awake): prefer lightest suitable mechanism and avoid unnecessary wake locks.
- [Android: lock task mode](https://developer.android.com/work/dpc/dedicated-devices/lock-task-mode): kiosk-style lock task relies on DPC allowlisting.
- [Apple: UI automation guide](https://developer.apple.com/library/archive/documentation/LanguagesUtilities/Conceptual/MacAutomationScriptingGuide/AutomatetheUserInterface.html): GUI scripting uses accessibility and explicit permission.
- [Apple: URLSessionWebSocketTask](https://developer.apple.com/documentation/foundation/urlsessionwebsockettask): native message-oriented WebSocket transport over TCP/TLS.

## Independent critical review

**Blocking before implementation:** establish a real repository and target Android model; run the high-risk spikes; decide whether unsupported provider integrations are acceptable as visible gaps. Do not promise USB, quota completeness, or unattended kiosk mode in the product specification.

**Plan corrections applied:** narrowed the first integration slice; separated quota from agent state; made Mac the trust authority; moved USB, remote trackpad, clipboard, public plugin support, and destructive Docker actions behind later gates; made evidence/provenance part of every integration contract; defined exact three master tasks in `08-implementation-plan.md` and `09-tasks.md`.

**Residual uncertainty:** upstream provider rules/terms and endpoints can change. This report is a dated planning baseline, not legal advice or proof that any private/internal API is permitted.
