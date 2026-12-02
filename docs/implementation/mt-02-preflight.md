# MT-02 preflight — source eligibility and dependency gate

**Reviewed:** 2026-11-28  
**State:** source review and cross-platform observation-model groundwork recorded; provider and agent integrations remain blocked by the MT-01 exit gate.

Reference reverse-engineering notes are in [`mt-02-reference-reverse-engineering.md`](mt-02-reference-reverse-engineering.md). That read-only public-source review confirms reusable architecture patterns, but also surfaces quota routes based on browser credentials and undocumented local interfaces that CofDeck will not adopt.

## Progress by subtask

| Subtask | Status | Reason / next gate |
|---|---|---|
| MT02-01 Provider source review and adapter framework | **Partial** | Official source decisions, provider-neutral contracts, and a fail-closed Mac adapter registry exist. Concrete adapters, credentials, and source contract tests await MT-01 exit and a supported read-only source. |
| MT02-02 Quota adapters and normalization | **Blocked** | Domain window model is in place; provider adapters require MT02-01 approval and live account evidence. |
| MT02-03 History and notifications | **Blocked** | Requires an approved quota adapter and verified source transitions. |
| MT02-04 Mascots and state machine | **Blocked** | Requires MT-01 design/runtime foundation plus provider/agent state contracts; asset/runtime integration not started. |
| MT02-05 Agent session monitor | **Model groundwork** | Typed passive session observation exists; source adapter and UI require MT-01 exit and supported source review. |
| MT02-06 Workspace, Git, Docker and workflow | **Blocked** | Requires MT01-05 and MT01-07, which are incomplete. |
| MT02-07 Prompt library, context switching, dashboard and gate review | **Blocked** | Depends on MT02-02/04/05/06. |

## Dependency decision

The implementation plan and `09-tasks.md` make the MT-01 exit gate a master dependency for MT-02. MT-01 is not exit-gate ready: Android Gradle sync is unresolved, Swift tests/build are unverified, and pairing/action execution have not been validated on the target phone. The cross-platform data contracts are transport-independent groundwork; quota/agent adapters, mascot runtime and workflow execution remain gated.

## Provider source decisions

| Provider/product | Officially documented observation available | What the source means | Preflight decision |
|---|---|---|---|
| Claude Code subscription | Claude Code has user-facing usage/limits surfaces and `/usage`; `/cost` reports session cost for API-key users. | A supported interactive display is not by itself a supported machine-readable integration contract. Anthropic API organization usage/cost is a separate API billing/usage product and must not be presented as Pro/Max subscription quota. | **Deferred** for automated subscription quota. Consider API usage only as a separately named API billing adapter after account/credential review. |
| Gemini Code Assist consumer / Gemini CLI consumer | Google documentation says consumer Gemini Code Assist IDE extensions and Gemini CLI stopped serving requests on 2026-06-18 for individual, Google AI Pro and Ultra consumer tiers, directing users to Antigravity. | Legacy consumer path is deprecated; its historical quotas are not a basis for a current adapter. Gemini Developer API quotas are project/API usage and are not Google AI plan or Antigravity subscription quota. | **Unsupported** for the deprecated consumer path. A distinct Gemini API project-usage adapter may be considered only if CofDeck explicitly supports API-key billing usage. |
| Codex subscription | Codex App Server documents `account/rateLimits/read` as a ChatGPT/Codex account rate-limit method, including provider-supplied primary/secondary usage percentages and reset metadata. | This is the user's Codex account rate-limit surface, distinct from OpenAI API organization/project rate limits and billing. The official CLI owns OAuth/session state. | **Supported via official CLI App Server**, read-only. Adapter added; live compatibility/auth observation still must be verified. |
| Antigravity subscription | Official Antigravity docs describe plan-dependent baseline quotas and expose `/usage` (alias `/quota`) in the CLI TUI. | Official interactive CLI visibility exists, but no public machine-readable quota contract was identified in this review. Quotas can change and are work-dependent, so extrapolating a percent from prompt count is invalid. | **Deferred** for automated subscription quota pending a documented machine-readable interface and permission review. Manual UI observation is not an adapter. |

## Adapter contract constraints carried forward

- Keep subscription quota, API request/rate limits, API billing/spend and context-window usage as distinct provider-specific products and window types.
- Treat all fields as optional; store source kind, observed-at time, freshness, provider/product, and the exact upstream window identifier when available.
- No browser cookie/session extraction, private endpoints, reverse-engineered protocol, or credential forwarding to Android.
- `unsupported`, `deferred`, `stale`, `auth_required`, `rate_limited`, and `error` are legitimate states; never manufacture a percent, reset time, or remaining count.
- A CLI TUI command is user-visible evidence, not an integration API. Revisit only when the provider publishes or explicitly supports machine-readable access.

## Required next evidence

1. Clear MT-01 exit gate with build/test evidence and real phone pairing/action evidence.
2. Recheck official docs and terms at release time.
3. Exercise the Codex adapter against the official signed-in CLI; do not request or handle credentials outside that CLI.
4. Obtain a redacted live observation on the user's own account; fixtures alone do not establish live support.

## Official sources reviewed

- Anthropic, [Models, usage, and limits in Claude Code](https://support.claude.com/en/articles/14552983-models-usage-and-limits-in-claude-code).
- Google, [Gemini Code Assist consumer accounts deprecation](https://developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals).
- Google, [Antigravity plans](https://antigravity.google/docs/plans) and [CLI model quotas `/usage`](https://antigravity.google/docs/cli/commands/usage).
- Google, [Gemini Developer API pricing and quotas](https://ai.google.dev/gemini-api/docs/pricing).
- OpenAI, [API rate limits](https://developers.openai.com/api/docs/guides/rate-limits).

