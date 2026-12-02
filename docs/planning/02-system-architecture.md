# System architecture

## Recommendation

Two native clients with a Mac-authoritative local control plane:

- **Android client:** Kotlin, Jetpack Compose, lifecycle-aware state, local SQLite/config store, Android Keystore for device identity.
- **macOS companion:** Swift, SwiftUI menu-bar app with optional dashboard/editor window, Launch Services integration, Keychain for secrets, local SQLite only where durable history is needed.
- **Transport:** versioned JSON messages over WebSocket TLS (`wss`) on private LAN; discovery is advisory, pairing is explicit. Apple Foundation provides `URLSessionWebSocketTask` with TCP/TLS; Android uses a maintained WebSocket implementation selected during dependency review.
- **Action authority:** a Mac Action Registry dispatches only registered typed actions. The Android app cannot provide executable source code.
- **State:** Mac emits snapshots and events; Android persists only UI configuration and bounded cache. Cache has observed-at timestamp and stale policy.

## Component map

```mermaid
flowchart LR
  A[Android UI and widgets] --> B[Pairing and protocol client]
  B <-->|TLS WebSocket| C[Mac companion gateway]
  C --> D[Capability and action registry]
  D --> E[Native app and workspace services]
  C --> F[Provider and agent adapters]
  C --> G[Local state and audit store]
  C --> H[System monitor and notifications]
```

## Modules and dependency direction

| Module | Responsibility | Must not do |
|---|---|---|
| Android presentation | Compose screens, edit mode, accessibility, rendering states. | Hold Mac credentials or decide whether an action is authorized. |
| Android protocol client | Pairing flow, TLS identity, request correlation, reconnect/backoff, state cache. | Replay actions or trust discovery packets. |
| Mac gateway | Pairing sessions, authorization, schema validation, protocol version, event fan-out. | Execute arbitrary shell strings or expose provider secrets. |
| Capability registry | Advertise supported actions/read models and permission requirements. | Infer capability from UI visibility alone. |
| Action registry/executor | Typed actions, permission, validation, idempotency class, timeout, cancellation and result. | Accept unknown action IDs. |
| Native integrations | App discovery/launch, file/URL open, notifications, system readings. | Bypass OS permission prompts. |
| Provider adapter registry | Read-only source adapters; provenance, freshness and typed results. | Share provider tokens with phone or fabricate normalized fields. |
| Agent integration | Passive hooks/log/event observation per supported source. | Report invented progress or approve permissions. |
| Workflow engine | Compose only registered action definitions with bounded conditions/retries. | Build arbitrary executable code from network input. |
| Widget/layout engine | Versioned layout schema, constraints, profile config, migrations. | Own OS operations or credentials. |
| Persistence/audit | Pairing metadata, user config, bounded observations, redacted event audit. | Persist secrets/raw clipboard by default. |
| Security layer | Key management, TLS identity, pairing challenge, replay/rate defense, revocation. | Depend on UI-only checks. |

Dependencies point inward to domain contracts; platform modules implement ports. UI consumes read models and submits action requests. Provider and agent modules publish observations through a typed event interface. No microservices, cloud queue, LLM, or plugin sandbox is needed for the first releases.

## Protocol shape

- Envelope: `protocolVersion`, `messageId`, `type`, `sentAt`, `sessionId`, `payload`, `schemaVersion`.
- Requests include `requestId`, `actionId`, validated `arguments`, `idempotencyKey`, optional confirmation token.
- Responses include matching IDs, state, timestamps, error code and safe message.
- Events include monotonically increasing per-session sequence and event type; clients request a fresh snapshot when a gap is detected.
- Reject unknown major versions and unknown privileged message types. Ignore unknown optional fields only within compatible schema versions.
- Keep frame limits small; cap payload size and queue depth; apply backpressure/coalescing to high-rate metrics.

## Pairing and transport flow

1. Mac companion starts a LAN-only listener when enabled and shows an expiring pairing QR/PIN.
2. Android scans/enters challenge and verifies companion identity. Mac displays device name and asks user to approve.
3. Both sides derive/store device keys using supported cryptography; a short-lived bootstrap challenge is consumed once.
4. Subsequent `wss` session authenticates device; Mac advertises capabilities and sends snapshot.
5. Disconnect marks cache stale; reconnect requests snapshot/cursor and never replays actions.
6. Mac can revoke one device and rotates session credentials.

Discovery (Bonjour/mDNS or QR address) is only a locator. It is not trust. Wi-Fi network isolation and router behavior must be tested. USB transport is a separate adapter, not coupled to the domain protocol.

## Data domains

- `DeviceIdentity`, `PairingChallenge`, `TrustedDevice`, `SessionState`.
- `CapabilityDescriptor`, `ActionDefinition`, `ActionRequest`, `ActionExecution`.
- `ProviderObservation`, `QuotaWindow`, `UsageSource`, `FreshnessState`.
- `AgentSessionObservation`, `WorkspaceDefinition`, `WorkflowDefinition`, `WorkflowRun`.
- `DashboardProfile`, `WidgetInstance`, `LayoutGrid`, `AssetReference`.

Detailed fields and errors are in `05-data-model-and-protocol.md`.

## Operational design

- Mac companion: per-user app/launch item; no privileged daemon by default. Listener off until user enables pairing/control.
- Android: foreground UI updates while visible; low-rate adaptive reads; allow sleep when idle; explicit keep-screen-on choice. No permanent wake lock in baseline.
- Observability: local redacted logs with correlation IDs; never log auth tokens, raw clipboard, command contents, or unredacted provider response bodies.
- Update and migration: versioned local schema, backward-compatible protocol minor versions, fail-closed security changes.

## Decision limits

The choice of native stacks is a planning recommendation, not validated by a working prototype. Reopen if the Wi-Fi pairing spike, old-phone UI spike, or developer maintenance burden fails its gate. No feature should introduce a generic plugin runtime before signed package trust, permission model, sandbox boundary, and uninstall behavior are designed.
