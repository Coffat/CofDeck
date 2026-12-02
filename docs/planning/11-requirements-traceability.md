# Requirements traceability matrix

This planning-level matrix links product requirement to architecture module, one of exactly three Master Tasks, implementation task, verification and acceptance outcome. Expand with concrete test case IDs as tests are implemented.

| Requirement | Architecture component | Master Task / subtask | Verification case | Acceptance criterion |
|---|---|---|---|---|
| R-01 Local-first, no cloud required | Gateway, pairing, local persistence | MT-01 / MT01-01, 04 | Pair on LAN with WAN unavailable | Local control works without public endpoint or cloud account. |
| R-02 Secure device pairing and revocation | Security layer, pairing manager | MT-01 / MT01-04 | Pair, reject replay, revoke | Only approved, non-revoked device sees state/executes actions. |
| R-03 TLS transport and reconnect | Protocol client/gateway | MT-01 / MT01-04, 07 | Drop/recover Wi-Fi | Authenticated reconnection; no duplicate action; stale state explicit. |
| R-04 Typed safe action registry | Action registry/executor | MT-01 / MT01-03, 05 | Invalid ID/args/injection test | Only registered schema-valid actions execute. |
| R-05 App launch/open/focus | Native integration | MT-01 / MT01-05 | Real app launch and missing target | Structured result, permission and failure feedback. |
| R-06 Basic system state | System monitor | MT-01 / MT01-06 | Compare host readings | Source/time displayed; unsupported metrics omitted. |
| R-07 Configurable responsive dashboard | Widget/layout engine | MT-01 / MT01-06; MT-02 / MT02-07 | Save/restart/rotation/import | Valid layout persists; invalid import does not corrupt it. |
| R-08 Quota from real supported sources | Provider adapter registry/quota engine | MT-02 / MT02-01, 02 | Live provider observation | Every value has source/time; unsupported stays unavailable. |
| R-09 Distinguish subscription/API/model windows | Quota model | MT-02 / MT02-02 | Provider contract comparison | No false normalization across semantics; only upstream fields shown. |
| R-10 Quota history/alerts | History/notification manager | MT-02 / MT02-03 | Threshold/reset transition | Verified transitions only; deduped and user-controllable. |
| R-11 Mascot identity/state and reduced motion | Asset manager/state mapper | MT-02 / MT02-04 | State-to-asset matrix | Original assets, correct factual mapping, static/reduced-motion mode. |
| R-12 Agent session awareness | Agent integration engine | MT-02 / MT02-05 | Live supported agent session | Source-backed states, no invented progress or approval bypass. |
| R-13 Workspace/project launch | Workspace service/action registry | MT-02 / MT02-06 | Start registered workspace | Only registered targets; results and health state available. |
| R-14 Docker visibility/control | Docker adapter/action registry | MT-02 / MT02-06 | Docker absent/unrelated target | Safe read capabilities; no unrelated destructive operations. |
| R-15 Workflow/macro execution | Workflow engine | MT-02 / MT02-06 | Dependency fail/cancel | Typed steps, bounded retry/timeouts, safe stop and audit. |
| R-16 Prompt/Git/context utilities | Local utilities/context rules | MT-02 / MT02-07 | Edit prompt, dirty repo, context switch | Local privacy; manual override/debounce works. |
| R-17 Ambient/standby and power control | Android lifecycle/ambient renderer | MT-03 / MT03-01 | 8-hour soak | User-configurable, measured and thermally acceptable. |
| R-18 Remaining utilities gated by consent | Capability registry | MT-03 / MT03-02 | Per-feature abuse/permission test | Only individually approved utilities ship. |
| R-19 Accessibility and responsive polish | Android/macOS UI | MT-03 / MT03-03 | TalkBack/text-scale/orientation | Critical flows are accessible and legible. |
| R-20 Security hardening/privacy | Security layer, persistence, release config | MT-03 / MT03-04 | Threat/secret scan | No open critical/high blockers; no secret leakage. |
| R-21 Full real integration and recovery tests | Test harness/observability | MT-03 / MT03-05 | E2E + failure matrix | Every marketed path has replayable live evidence. |
| R-22 Installable packages and docs | Packaging/update/onboarding | MT-03 / MT03-06 | Clean install | No development environment needed; setup and permissions clear. |
| R-23 Independent release sign-off | Traceability/release gate | MT-03 / MT03-07 | Reviewer samples claims/evidence | Requirements closed or explicitly deferred; go/no-go recorded. |

## Feature coverage notes

- Supported feature baseline includes all named product areas only when the linked integration passes its own source and security gates. Antigravity, USB, clipboard, remote trackpad, public plugins and broad agent control are not silently assumed complete.
- Calendar, media, clipboard and trackpad are explicitly gated within MT-03; if not selected, update this matrix to “deferred” with reason and user-visible effect.
- Requirement `R-14` currently accepts read-only Docker for the first supported subset. Mutating operations remain per-action opt-in and must not be represented as complete unless tested.
- After implementation starts, add concrete IDs (e.g. `PAIR-01`, `ACT-04`) and artifact links without adding another master task.
