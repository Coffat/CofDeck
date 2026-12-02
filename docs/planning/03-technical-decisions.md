# Technical decisions and assumptions

## ADR-001 — Separate native Android and macOS applications

**Status:** proposed  
**Decision:** Kotlin/Jetpack Compose for Android; Swift/SwiftUI for macOS.  
**Reason:** the product depends on native lifecycle, local secure storage, macOS app launch and Android display behavior. A shared web UI would not remove the OS bridge work.  
**Trade-off:** two codebases and protocol discipline.  
**Revisit if:** a 1-week vertical slice proves native development is unmaintainable for the solo developer or a maintained framework provides equivalent OS security integration.

## ADR-002 — Mac is the execution and credential authority

**Status:** proposed  
**Decision:** Android sends typed action IDs; Mac validates, authorizes and executes. Provider secrets remain on Mac.  
**Reason:** limits impact of a lost/compromised phone and avoids transmitting provider credentials.  
**Trade-off:** Mac must be awake and companion running for control.

## ADR-003 — LAN TLS WebSocket first; USB deferred

**Status:** proposed  
**Decision:** `wss` over private LAN for first connection. Use QR/PIN pairing, mutual identity and revocation. Do not promise USB until spike.  
**Evidence:** Apple supplies native TLS-capable WebSocket task; Android ADB documentation requires debugging enablement and user trust authorization. That is suitable for development, but poor evidence of a consumer transport.  
**Trade-off:** firewall, guest Wi-Fi and client-isolation UX must be handled.  
**Revisit if:** user requires cable-only use or LAN cannot meet latency/reliability target.

## ADR-004 — No arbitrary remote shell

**Status:** accepted for planning  
**Decision:** do not expose freeform shell payloads. Support built-in typed actions and user-configured Mac-side Shortcuts/scripts by stable action ID and constrained parameters.  
**Reason:** escaping alone does not make shell command construction safe. Execution ownership, consent, output redaction and cancellation need a Mac-side boundary.

## ADR-005 — Provider adapters are provenance-first and read-only

**Status:** proposed  
**Decision:** each adapter declares upstream/source type, terms/support status, credential location, fields actually available, freshness, retry/backoff, and unsupported errors. No provider tokens on Android.  
**Reason:** CodexBar’s public provider list shows heterogeneous and sometimes experimental access routes; a shared quota schema can hide material distinctions.  
**Trade-off:** provider coverage will be uneven and some cards will be unavailable.

## ADR-006 — Pre-rendered mascot animations

**Status:** proposed  
**Decision:** use optimized WebP/APNG/sprite animation or another measured 2D playback format from original rendered assets; do not run real-time 3D on the old phone.  
**Reason:** predictable thermal, battery, memory and rendering cost. Select final format after Android device spike.

## ADR-007 — Internal extension points before a public plugin system

**Status:** proposed  
**Decision:** versioned widget/action registries in the app; no third-party code loading in initial product.  
**Reason:** Macro Deck’s plugin-store approach involves review/signing/trust infrastructure; reproducing it is a separate product/security commitment.

## ADR-008 — Local persistence is bounded and explicit

**Status:** proposed  
**Decision:** persist config, pairing metadata, short observation history and redacted action audit; store secrets in Keychain/Keystore. Do not persist clipboard content or raw provider payloads by default.  
**Open:** choose SQLite/SwiftData/Room only after migration and query needs are demonstrated.

## Assumptions to validate

| ID | Assumption | Validation |
|---|---|---|
| ASM-01 | User controls both Android phone and Mac on a private LAN. | Confirm target setup and router/client isolation behavior. |
| ASM-02 | Wi-Fi pairing is acceptable for first usable release. | Validate pairing usability; otherwise run USB spike before scope lock. |
| ASM-03 | macOS companion can request only the permissions needed for chosen actions. | Implement app launch/status vertical slice and inspect TCC prompts. |
| ASM-04 | At least one provider source can be used compliantly and stably. | Provider-by-provider source review and read-only spike. |
| ASM-05 | The spare phone runs an Android version compatible with selected Compose/API baseline. | Obtain model/API level and benchmark it. |
| ASM-06 | User values workspace/action safety more than maximal widget count. | Test paper prototype and task scenarios. |
| ASM-07 | Original mascot assets can be produced within solo-developer scope. | Prototype a consistent three-state set and estimate asset pipeline. |

## Decisions still open

- Minimum supported Android API and exact target handset.
- LAN discovery protocol, certificate creation/pinning lifecycle and pairing UX.
- Whether macOS app is sandboxed/notarized and resulting allowed integrations.
- Provider sources that pass source/terms review.
- Which workspace action is in the first release (app open only vs user-owned service start).
- Target performance budgets from benchmark rather than intuition.
