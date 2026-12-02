# Integration feasibility matrix

**Rating key:** High = public supported API/path appears available, still requires spike; Medium = viable but version/permission constraints; Low/Unknown = no reliable evidence; Unsupported = no product promise.

| Integration | Feasibility | Candidate source/mechanism | Permission/credential boundary | Main risk | Plan / acceptance evidence |
|---|---|---|---|---|---|
| Android ↔ Mac Wi-Fi | Medium-high | realme 7 supports 2.4/5 GHz Wi-Fi; TLS WebSocket, explicit QR/PIN pairing, LAN discovery | Pair on both devices; local firewall | Guest Wi-Fi isolation, certificate lifecycle | User confirms Wi-Fi is available; spike on same-LAN and guest networks, revoke/reconnect, replay test. |
| USB ADB reverse | Low for consumer UX | `adb reverse` during dev or user-configured USB debugging | Developer options, USB debugging, RSA trust, Mac tooling | Cable connected; SDK ADB binary exists, but sandbox denied starting its local server and USB device authorization is unconfirmed | Defer; do not enable debug mode yet. Only claim if measured and setup friction is accepted. |
| USB accessory/network mode | Unknown | Requires device and macOS compatibility investigation | OS/device specific | USB gadget modes and Apple Silicon support vary | Separate exploratory spike; do not anchor architecture. |
| Launch app/open URL/file | High | macOS Launch Services / `NSWorkspace` | User-selected path/URL; no broad shell | Path/app missing, OS policy | Native spike, no shell interpolation, structured result. |
| App foreground/focus | Medium | `NSWorkspace` state/activation; Accessibility only if needed | May require Accessibility consent | Per-app behavior and OS prompts | Test supported apps and denied-permission state; avoid GUI scripting initially. |
| System CPU/memory/battery | Medium | Native process/system APIs | Some metrics constrained by OS | Different semantics and permissions | Define source and sampling budget; compare with Activity Monitor. |
| Claude quota | Medium/unknown | Official source if offered; supported CLI local interface | Mac-side auth | Product plan/source terms and endpoint changes | Verify official docs/CLI and account; read-only integration contract. No cookie scraping. |
| Gemini quota | Medium/unknown | Official API/CLI-supported auth only | Mac-side auth | Subscription quotas may differ from API usage; internal endpoints | Confirm explicit supported interface and field semantics before adapter. |
| Codex quota | Medium/unknown | Official API or supported CLI data | Mac-side auth | Subscription vs API usage mismatch | Keep distinct data model; source evidence and contract tests. |
| Antigravity quota | Low/experimental | No commitment until official supported path identified | Mac-side auth | Experimental/proprietary access instability | Display unsupported unless stable permissible source passes review. |
| Agent state (Codex/Claude/Gemini CLI) | Medium | Official hooks/events or documented local logs | Local filesystem access | Formats change; privacy of prompts and paths | Passive observation first; adapters state confidence and limitations. |
| Agent state (Antigravity) | Low/unknown | Official status/event API if available | Mac-side app | No stable public contract established in this planning review | Unsupported until verified. |
| Docker read/list/logs | High if Docker API/CLI available | Local Docker client API/CLI invoked by typed operation | User-installed Docker Desktop | Socket access is powerful; container labels/ownership | Read-only spike; never expose socket to Android. |
| Docker start/stop | Medium | Registered Compose project/service | User explicit registration | Affecting unrelated projects | Start only CofDeck-registered services; ownership and confirmation. |
| Git status | High | Local Git read-only command/library for registered repo | Mac-side repo path | Repository content/privacy | Read-only, return branch/dirty/ahead-behind only; sanitize remote names. |
| Shortcuts/AppleScript | Medium | Mac-side user-configured action reference | Automation/Accessibility prompt as applicable | Broad script permissions and unpredictable side effects | User creates/approves; typed action ID; timeout and result contract. |
| Background always-on Android | Medium-low | Visible activity, screen-on flag; optional foreground behavior if justified | User setting; device-specific | Battery, thermal, OEM task killer | Measure on handset; avoid permanent wake lock; quiet/ambient mode. |
| Kiosk/lock-task mode | Low for unmanaged consumer phone | Android lock task requires DPC allowlist; screen pinning is user-exitable | Device owner/DPC | User may not control device policy | Provide immersive/screen pinning guide only; no kiosk promise. |
| Clipboard sync | Medium technically / high privacy risk | User-approved platform clipboard APIs | Foreground/OS restrictions; user consent | Secret leakage, background limits | Task 03 separate review; off by default, no history by default. |
| Remote trackpad | Medium technically / high impact | Mac accessibility/input APIs | Accessibility permission | Input abuse, focus confusion | Task 03 gated spike; visible active state and local stop. |
| Mascot playback | High | Pre-rendered image animation/sprite assets | None | Decode/memory and visual mismatch | Device prototype; static/reduced-motion fallback; art consistency QA. |
| Calendar | Medium | Local calendar/ICS or provider API | User grant/account login | Scope creep and private event disclosure | Defer; display only opted-in summaries. |

## Reuse strategy

- **Reference:** study layouts, host/device pairing and adapter boundaries from PhoneBox; quota provenance patterns from CodexBar; session-event semantics from AgentDeck; widget schemas/editor/plugin trust concepts from Macro Deck.
- **Dependency:** no direct dependency chosen. Before taking code, inspect exact commit, license file, notices, transitive dependencies, update path, platform compatibility and code ownership. MIT permits broad reuse subject to notice/copyright obligations; Apache-2.0 includes license/notice and patent terms. Branding is separate from code licenses.
- **Build:** CofDeck-specific Mac-authoritative capability and action model, safe pairing/revocation, ambient dashboard, original mascots and transparent unsupported states.
- **Do not reuse:** provider cookie extraction, private/internal endpoints, arbitrary shell execution patterns, or assets/branding without a clear right to use them.

## Feasibility decision gate

Each integration is `approved`, `deferred`, or `unsupported` only after a source URL/commit, permission inventory, data contract, failure behavior, acceptance evidence and owner are attached. A unit test with a fixture proves adapter logic only; it does not prove live integration.
