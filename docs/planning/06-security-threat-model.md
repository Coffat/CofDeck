# Security and privacy threat model

## Assets

- Mac control and user data: files, processes, apps, Docker projects, notifications.
- Provider credentials and account usage.
- Trusted device keys and pairing state.
- Workspace paths, task text, logs, clipboard and Git repository information.
- Integrity of action execution and displayed status.

## Trust boundaries

1. Android device and its user-installed apps.
2. Local network (can be hostile, shared, isolated, or spoofed).
3. Mac companion and macOS permission boundary.
4. Provider CLIs/files/network endpoints.
5. Imported dashboard/workflow config and user-authored local actions.

## Threat actors and abuse cases

| Threat | Example | Required mitigation |
|---|---|---|
| Lost phone | Attacker taps a previously paired control. | Mac-side device revocation, per-device permissions, session expiry, optional local approval for sensitive actions. |
| LAN attacker | Spoof discovery, replay pairing request, intercept commands. | TLS identity verification, one-time nonce, authenticated session, replay defense, no trust based on LAN presence. |
| Malicious app/config | Imported workflow changes a target or inserts a command. | Strict schema, action IDs only, path allowlist, no code execution, preview before import. |
| Command injection | Attacker puts shell metacharacters in path or args. | No shell endpoint; typed APIs, argument validation, safe process argument arrays for explicitly approved local actions. |
| Credential theft | Provider auth copied to Android or logs. | Mac-only secure store, OS credential APIs, redacted logs, no token in events. |
| Unauthorized execution | A hidden UI button sends a privileged action. | Authorization enforced in Mac gateway/action registry, not UI; capability and permission checks on every request. |
| Duplicate destructive action | Reconnect resends Docker stop/remove. | Non-idempotent classification, request IDs, dedupe store, never replay after reconnect, explicit confirmation. |
| Data leakage | Agent task/clipboard/path is sent to phone or retained. | Minimum necessary fields, user toggles, local redaction, no raw clipboard by default, bounded retention. |
| Denial of service | Message flood, oversized frame, reconnect storm. | Frame limits, rate limits, backoff/jitter, bounded queue, coalescing, circuit breaker. |
| Misleading state | UI shows stale quota as live or agent percent fabricated. | Provenance, timestamp, stale status, no inferred quota fields/progress. |

## Security controls required before first release

- Threat-model review attached to pairing/action design.
- Expiring pairing challenge with explicit Mac-side device approval.
- Authenticated encrypted transport; certificate/key validation; key rotation and per-device revocation.
- Action allowlist with schemas, least privilege, explicit capability map and OS permission diagnostics.
- Rate limiting, replay/duplicate handling, payload caps, timeouts and safe error contracts.
- Input validation at Mac boundary and process argument isolation.
- Secure storage via Keychain/Keystore; no secrets in preferences, QR, logs, crash reports or Android state.
- Redacted local audit events with access/retention controls.
- Destructive/privacy-sensitive action confirmation; confirmation binds to exact target and expires.
- Dependency inventory, license review, vulnerability scan and release signing plan.

## Permission design

- Pairing/control off until user explicitly enables it.
- Explain each permission at the point of need: Accessibility for UI automation, notifications, file/folder access, microphone/clipboard only if selected.
- Avoid broad Full Disk Access. Prefer user-selected file/folder scope and native app APIs.
- Denial maps to a clear `permission_required` state; no repeated nagging and no bypass.
- Accessibility-driven UI scripting is optional and fragile; require user approval in macOS settings as documented by Apple.

## High-risk features deferred

- **Arbitrary shell:** excluded. If revisited, commands must be created and approved on Mac, parameterized, versioned and restricted; Android invokes named action only.
- **Clipboard:** off by default, explicit direction, one-shot vs continuous choice, content preview/clear, secret redaction limits and retention review.
- **Trackpad/input injection:** separate threat review, visible active state, local kill switch, no stealth input.
- **Docker mutations:** ownership check and target-specific confirmation; volume/image prune remains excluded until dedicated safeguards.
- **Agent permission approval:** excluded; must not weaken agent’s own consent policy.
- **Plugins:** no dynamic code in early releases. A future plugin ecosystem needs signing, publisher identity, capability permissions, sandbox, review and revocation.

## Privacy policy behavior requirements

- Default data path stays on local network and local disk.
- Diagnostic export is opt-in, previews included fields, redacts tokens/paths and strips provider response bodies.
- Usage history can be cleared independently of dashboard config.
- No analytics/telemetry unless explicitly added with documented consent and endpoint.
- Audit log records action ID, device alias, time, outcome and confirmation metadata; not secret arguments or full output.

## Security acceptance evidence

1. Unpaired device cannot read state or execute actions.
2. Revoked device is rejected immediately and after reconnect.
3. Expired/reused pairing nonce and replayed command are rejected.
4. Invalid action ID, malformed arguments, oversized frame and excessive request rate do not execute.
5. Network loss/reconnect does not duplicate action.
6. Secret canary values do not appear in logs, diagnostics, Android payloads or crash artifacts.
7. Permission denial prevents the associated operation and is visible to user.
8. Destructive action confirmation is bound to target and expires.
