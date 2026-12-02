# MT-02 reference reverse-engineering notes

**Date:** 2026-11-28  
**Method:** Combined read-only inspection of public reference repositories (GitHub MCP) **and** local REA (Reverse Engineer Anything) MCP binary/bundle analysis of installed macOS artifacts (`/Applications/CodexBar.app`, `/Applications/Claude.app`, `/Applications/Antigravity.app`). No reference source code, credentials, cookies, or proprietary assets were copied into CofDeck.

## REA artifact evidence ledger

| Target | SHA-256 / Bundle | REA Operations & Evidence IDs | Key Verified Observations |
|---|---|---|---|
| `/Applications/CodexBar.app` | `com.steipete.codexbar` v0.19.0 (`53`), Mach-O universal (`x86_64` + `arm64`), binary SHA-256 `a99b9902405d8b0d0c8c7c72587c8e506a163e03ddbce889f5c2497409f17388` | `inspect_artifact` (`ev_20a72a353c5c9fbe0c524b03a78ae2a90113a1a679f3d6634d56d7e429ef81d2`), `inspect_plist` (`ev_09805496cf1b0f03a74367d86d00686521d1c03d87ec12d686fdaf87c5acef92`), `inspect_signature` (`ev_731be230a980d1a932ec110bbe9e526fe61f7912dce1c06d45cceb4b9823599d`), `inspect_macho` (`ev_dd4186149560fbd00da864d8d59d49a6cabf5fef792d14720ee9c7b0305e91a6`), `dependencies` (`ev_735129e0fe1236f6f04602bcebb167ec03c1df4454aa90a6d5cb0898c224a7c8`), `exports` (`ev_5b15a10354fb6c25cde6de9149bd2d548d34b8578e18605049b2aeb9a139996a`), `trace_dylib_resolution` (`ev_db65232e4f87d2dcde29dfda64fc32e8c860ea458cbb1036889208b3a04253c0`) | Developer ID signed with hardened runtime (`LSUIElement=true`), `group.com.steipete.codexbar`, links `Sparkle.framework`, `CryptoKit`, `Security`, `LocalAuthentication`, `UserNotifications`, `WidgetKit`, `WebKit`. Mach-O exports confirm Swift core types `CodexBarCore.CodexStatusProbe` and `CodexBarCore.CodexUsageResponse` (`WindowSnapshot`, `RateLimitDetails`, `CreditDetails`, `PlanType`) plus separate helper binaries (`CodexBarCLI`, `CodexBarClaudeWatchdog`, `CodexBarWidget.appex`). |
| `/Applications/Claude.app` | `com.anthropic.claudefordesktop` v1.46388.4, Electron universal | `inspect_plist` (`ev_415c66aae5e286de6ca51285e7e6a11c7afb816d34d24e0a2f71a60825478141`), `inspect_electron_fuses` (`ev_3d86852e508f2327a955e4c99456af0be35afe227e5f7e1528a95220127926ac`), `inspect_artifact` with `integrity_policy=record-and-continue` (`ev_b3b4c9b2c56d98513372b259f9404dc01bd89bc6057075327e352aaf89587308`) | `NSUserActivityTypes` includes `com.anthropic.claude.code.session`. Electron fuses enforce `OnlyLoadAppFromAsar=enabled`, `EnableEmbeddedAsarIntegrityValidation=enabled`, `EnableCookieEncryption=enabled`, `RunAsNode=disabled`, `EnableNodeCliInspectArguments=disabled`. Confirms Claude Desktop does not expose an open local inspector/cookie-free quota RPC; CofDeck therefore keeps Claude subscription quota `unsupported` and limits Claude session observation to opt-in user-configured passive hooks (`ClaudeHookSessionAdapter`). |
| `/Applications/Antigravity.app` | `com.google.antigravity` v2.36.0, Electron arm64 | `inspect_plist` (`ev_10ead7ad15aa8e4747d99cf55f82827f2bdca8f3138eb1d55556f5b135c4b499`), `inspect_electron_fuses` (`ev_ae32b3a49b0803a26356d63147167cb7695499962d9bf4985a079cf1b095e84a`), `inspect_artifact` (`ev_50bb10ef198bab809bcc56960462010e7909a61dac3774459369fa1c4339b42c`) | `RunAsNode=enabled`, `EnableNodeCliInspectArguments=enabled`, `EnableEmbeddedAsarIntegrityValidation=disabled`, `OnlyLoadAppFromAsar=disabled`. Despite permissive Electron fuses, no documented machine-readable subscription quota or passive session API is advertised; CofDeck refuses to scrape internal Electron state and marks Antigravity quota and session observation `deferred`/`unsupported`. |

## Public repository targets inspected earlier

- [CodexBar provider architecture](https://github.com/steipete/CodexBar/blob/1351d7be780e549b380c6fb89d016336d6bd52e2/docs/provider.md)
- [PhoneBox product guide](https://github.com/ersinkoc/phonebox/blob/1368610660b42161f9401c7c/docs/GUIDE.md)
- [PhoneBox host agent](https://github.com/ersinkoc/phonebox/blob/5cd8e545399ef8779a046f5bbc4fae2b7a693e67/agent/PhoneBox.Agent/Program.cs)
- [AgentDeck device/event reference](https://github.com/puritysb/AgentDeck/blob/49bf364e366b130c7d1017a6842d58fc46ff9fb5/docs/devices.md)
- [AgentDeck protocol reference](https://github.com/puritysb/AgentDeck/blob/49bf364e366b130c7d1017a6842d58fc46ff9fb5/docs/protocol.md)

## Findings & CofDeck architectural decisions

1. **Descriptor-driven provider boundary (`CodexBar` evidence + `ProviderAdapterRegistry`):**
   - `CodexBar` isolates provider fetch/probe logic (`CodexStatusProbe`, `CodexUsageResponse`) inside `CodexBarCore` separate from AppKit/SwiftUI menu surfaces. CofDeck mirrors this via `ProviderAdapterRegistry` and `ProviderSourceApproval`, refusing unapproved adapters or mismatched provider identities.
2. **Strict rejection of cookie/local-probe scraping (`Claude.app` & `Antigravity.app` evidence):**
   - `Claude.app` enables `EnableCookieEncryption` and disables Node/Inspector fuses; `Antigravity.app` leaves Electron fuses open, yet neither exposes an officially documented machine-readable quota API. CofDeck keeps both `unsupported`/`deferred` rather than probing internal Electron sockets or cookies.
3. **Live-verified Codex App Server contract (`account/rateLimits/read` & `thread/list`):**
   - Executed directly against local `codex app-server` (`codex-cli 0.169.0-alpha.11.1`):
     - `account/rateLimits/read` emits async notifications (e.g. `remoteControl/status/changed`) prior to the JSON-RPC response, and returns `rateLimits` / `rateLimitsByLimitId.codex` with `primary` (`usedPercent`, `windowDurationMins`, `resetsAt`) and `secondary` windows. `CodexAppServerAdapter` and `CodexRateLimitDecoder` were verified live (`status=available`, `windows=2`).
     - `thread/list` returns session metadata (`id`, `status`, `cwd`, `createdAt`, `updatedAt`, plus `preview` and `turns`). `CodexSessionAdapter` was verified live (`sessions=25`) while discarding `preview`/`turns` and reducing `cwd` to basename `projectLabel`.
4. **REA ADB limitation in current session:**
   - Calling `rea:inspect_adb_client` and `rea:list_adb_devices` returned `capability_unavailable` because `REA_ADB_PATH` is not configured in the MCP server environment (`adb` exists at `/Users/vuthang/Library/Android/sdk/platform-tools/adb`).
