# Testing strategy and acceptance gates

## Test layers

| Layer | Purpose | Environment / evidence |
|---|---|---|
| Unit | Domain rules, quota normalization, state machine, idempotency, layout validation, workflow transitions. | Deterministic clocks and test doubles; clearly marked fixtures. |
| Contract | Android/Mac protocol and provider adapter schema compatibility. | Shared schema and fixture versions; incompatible schema fails closed. |
| Integration | Pairing, storage, Keychain/Keystore, native app launch, Docker/Git adapters. | Real OS APIs and isolated test accounts/projects. |
| UI | Pairing, dashboard, edit mode, stale/error states, accessibility semantics. | Android instrumentation and macOS UI tests; visual baselines reviewed. |
| End-to-end | User paths across Android, Mac companion and actual integrations. | Physical devices; live production-like sources, never mock-backed claims. |
| Security | Unauthorized device/action, replay, malformed arguments, flooding, secret leakage, confirmation expiry. | Negative tests, fuzz inputs, redaction canary scan and independent review. |
| Performance/power | Start/render/action latency, memory, traffic, battery, thermal, idle polling. | Target old Android phone and Mac; exact model/OS and conditions recorded. |
| Soak/recovery | Long runs, sleep/wake, background/foreground, Wi-Fi loss, provider outage. | At least an 8-hour target-device run before claiming desk-long stability. |

## Required scenario acceptance

| Scenario | Pass condition | Master / task |
|---|---|---|
| Pair Android with new Mac | Expiring challenge, explicit approval, authenticated connection, capability snapshot. | MT-01 / MT01-04 |
| Wrong/expired/reused pairing | Rejected without state disclosure. | MT-01 / MT01-04 |
| Revoke paired device | Revoked session loses access immediately and on reconnect. | MT-01 / MT01-04 |
| Wi-Fi drop/reconnect | Stale appears; snapshot converges; no action replay. | MT-01 / MT01-07 |
| Mac sleep/wake | Reconnect/backoff recovers or reports disconnected; no fake live state. | MT-01 / MT01-07; MT-03 / MT03-05 |
| Android background/foreground | UI lifecycle resumes with correct freshness, no reconnect storm. | MT-01 / MT01-07; MT-03 / MT03-05 |
| App launch success/failure | Correct app opens or clear target/permission failure is returned. | MT-01 / MT01-05 |
| Unknown/invalid action | Rejected at Mac gateway; no native call occurs. | MT-01 / MT01-05 |
| Duplicate/destructive action | Idempotency and confirmation prevent unintended second execution. | MT-01 / MT01-05; MT-02 / MT02-06 |
| Provider out of quota/auth expired | Source-backed state shown; no fabricated reset or percent. | MT-02 / MT02-02 |
| Provider changed/no response | Adapter degrades to stale/error/unsupported with bounded backoff. | MT-02 / MT02-02 |
| Agent active/waiting/completed | Only source-observed states shown; no invented progress. | MT-02 / MT02-05 |
| Workflow dependency failure | Failure state/log is clear; unsafe later steps do not execute; cancellation works. | MT-02 / MT02-06 |
| Docker unavailable/unrelated container | Read capability reports unavailable; no unrelated mutation. | MT-02 / MT02-06 |
| Dashboard save/restore/import | Valid config round trips; malformed config cannot erase last good layout. | MT-01 / MT01-06; MT-03 / MT03-02 |
| Mascot source state | Each animation maps to current valid observation; stale/error does not celebrate. | MT-02 / MT02-04 |
| Command injection attempt | Malicious parameter rejected or treated as inert typed data; no shell execution. | MT-01 / MT01-05; MT-03 / MT03-04 |
| Unauthorized command | Unpaired/revoked client cannot execute, regardless of UI state. | MT-01 / MT01-04 |
| Long-running use | Target handset completes soak without crash/thermal/power regression beyond measured budget. | MT-03 / MT03-01, MT03-05 |

## Performance budget method

Do not pre-fill target values by guess. MT01-02 measures baseline handset and Mac. For each metric record p50/p95, sample size, conditions, OS version, screen brightness, network and thermal state. Proposed user-visible targets are then reviewed and committed in a benchmark appendix:

- Cold start and dashboard first meaningful render.
- Tap-to-action accepted and completion latency.
- Foreground/ambient CPU, memory, network bytes and poll count.
- Battery drain per hour and thermal readings/OS thermal state.
- Reconnection convergence after network restoration.

Targets should include headroom and separate platform-dependent latency from app overhead.

## Evidence rules

- `PASS` links to reproducible command/scenario, tool/device version, raw or redacted log and result.
- A mock proves only isolated logic/UI behavior. It never proves provider, agent, OS-control or network production integration.
- Preserve failed runs and issue links; do not rerun until a pass and omit the failure context.
- Do not include secrets, raw clipboard, provider cookies or personal paths in published evidence.
- Evidence artifacts must be tied to a build SHA/version once the repository exists.
