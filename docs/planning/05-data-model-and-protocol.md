# Data model and protocol contracts

## Message envelope

```json
{
  "protocolVersion": "1.0",
  "schemaVersion": 1,
  "messageId": "uuid",
  "type": "action.request",
  "sentAt": "ISO-8601 UTC",
  "sessionId": "opaque-session-id",
  "payload": {}
}
```

Transport authentication is separate from envelope fields. Never accept a self-asserted `deviceId` as authentication. Apply maximum message size, JSON depth, field allowlists and per-device rate limits.

## Core records

| Record | Required fields | Notes |
|---|---|---|
| `TrustedDevice` | internal ID, display name, public key reference, created/revoked time, last seen, permission set | No long-term shared password in QR. Key material stored in platform secure storage. |
| `CapabilityDescriptor` | capability ID, version, enabled, permission state, supported operations, limitations | Mac is source of truth; Android renders the advertised capability. |
| `ActionDefinition` | action ID, argument schema, risk class, required capability, timeout, idempotency class, confirmation policy | Only registered IDs execute. |
| `ActionRequest` | request ID, action ID, arguments, idempotency key, requested-at, optional user confirmation | Reject unknown fields and malformed values. |
| `ActionExecution` | execution ID, request ID, state, start/end, result code, safe message, cancellation support | Must distinguish rejected from failed and timed-out. |
| `ProviderObservation` | provider ID, product ID, source kind, status, observed-at, stale-after, optional windows, safe error code | No false defaults. `null` is not equivalent to zero. Wire schema: `protocol/observations.schema.json`. |
| `QuotaWindow` | provider-defined window ID, label, metric kind, used, limit, unit, resets-at | Store only provided fields. Keep subscription/API rate/billing/context/token/credit metrics distinct. |
| `AgentSessionObservation` | session ID, provider ID, source kind, observed state, optional project label, started/updated, confidence, supported controls | No prompt/path content or inferred progress percentage. Controls are advisory and still require the Mac action registry. |
| `WorkspaceDefinition` | ID/name, project path ref, app entries, registered service IDs, health checks, ownership policy | Sensitive paths remain Mac-side. Android gets a display label. |
| `WorkflowDefinition` | ID, typed step list, dependencies, timeout/retry, confirmation policy | Steps reference registered actions, not shell text. |
| `DashboardProfile` | ID/name/orientation, layout version, widget instances | Imported JSON validated and size-limited. |
| `WidgetInstance` | ID/type/version, grid position/size, configuration, capability dependency | Unknown widget gets safe placeholder; never executes imported code. |

## Action request lifecycle

States: `received → validated → awaiting_confirmation → running → succeeded | failed | cancelled | timed_out`. `rejected` is terminal before execution. Duplicate idempotency keys return the existing execution result for safe idempotent actions. Non-idempotent action duplicate requests are rejected or require fresh confirmation.

Error codes include `UNAUTHORIZED_DEVICE`, `CAPABILITY_DISABLED`, `PERMISSION_REQUIRED`, `ACTION_UNKNOWN`, `ARGUMENT_INVALID`, `CONFIRMATION_REQUIRED`, `CONFIRMATION_EXPIRED`, `RATE_LIMITED`, `TARGET_NOT_FOUND`, `EXECUTION_FAILED`, `TIMEOUT`, `CANCELLED`, `VERSION_UNSUPPORTED`, `STALE_STATE`, `INTERNAL_ERROR`. Error text must not expose secrets, full file paths or shell output by default.

## Event types

- `connection.heartbeat`, `connection.revoked`, `capabilities.snapshot`.
- `system.snapshot`, `provider.observation`, `agent.observation`.
- `action.state`, `workflow.state`, `notification.summary`.
- Every event includes `sequence`, `observedAt` and optional source timestamp. On sequence gap, client requests a snapshot and marks interim state stale.
- Coalesce rapidly changing metrics. Never coalesce terminal action results.

## Quota normalization rules

- Store `providerId`, `sourceKind`, `accountLabel` (user-defined alias only), `windowId`, `metricKind`, `used`, `limit`, `unit`, `resetsAt`, `observedAt`, `freshness`, `sourceStatus`.
- A percentage can be displayed only if both `used` and positive `limit` are supplied with compatible units; preserve upstream semantics and rounding note.
- Reset countdown is derived from a valid absolute reset timestamp and current clock; if clock is uncertain or timestamp absent, omit countdown.
- `unsupported`, `authentication_required`, `unavailable`, `stale`, `rate_limited`, `error`, and `loading` are distinct states.
- Do not store raw response bodies; diagnostics retain source name, HTTP/CLI category, timestamp, and redacted error code.
- A percentage is `used / limit * 100` only when both values are finite, non-negative usage and a positive upstream limit; if either is absent, omit the percentage. Do not clamp over-limit usage to 100%.
- A failed/deferred/unsupported provider observation carries no quota windows. Last-known good values remain a separate observation and become stale by timestamp; never relabel them as current.

## Pairing flow data

- Challenge: random nonce, short expiry, one-time use, Mac public key fingerprint, short display code.
- Approval: local Mac user action; device display name and permission summary are shown before acceptance.
- Session: short-lived credential derived/issued after approval; rotation and revocation supported.
- QR includes local endpoint locator and ephemeral challenge only. Never encode provider token, permanent private key or static password.

## Persistence and migration

- Mac persists trusted devices, action/workspace definitions, provider configuration references and bounded audit metadata.
- Android persists dashboard layout, theme, device public identity and bounded last-known read state.
- Migrations are versioned and transactional; malformed imports never overwrite working configuration.
- Retention: configurable short history for usage and action audit; no raw clipboard retention; redact paths and task text.

## Schema compatibility

- Semantic protocol major version for incompatible behavior; minor for optional backward-compatible fields.
- Both peers advertise supported protocol ranges during authenticated handshake.
- Security-critical unknown fields/types fail closed. Optional telemetry unknown fields may be ignored only when declared compatible.
- Contract tests use recorded synthetic fixtures and must label fixtures as test-only; production UI cannot silently fall back to fixtures.
