# CofDeck task breakdown

Exactly three Master Tasks are defined below. `MT-01`, `MT-02`, and `MT-03` are the only master-level work items. Each implementation subtask includes objective, scope, dependencies, expected files/modules, approach, acceptance, verification/evidence, risk, complexity and parallelization.

## MT-01 — Foundation, Connectivity & Core Control

**Master objective:** create secure Android/macOS foundations and prove real, safe control.  
**Master scope:** planning spikes, repository/CI, protocol, native clients, pairing, action execution, app launch, basic status, layout foundation, reconnect.  
**Master dependencies:** none.  
**Master exit:** real-device pair/control/revoke/reconnect evidence; no production mocks; base dashboard persistence and security checks pass.

### MT01-01 — Repository, threat boundary and build foundation

- **Parent:** MT-01. **Objective:** turn the empty workspace into maintainable Android/macOS project structure. **Scope:** repository conventions, module skeletons, build scripts, dependency and license inventory, CI, local developer setup. **Dependencies:** none. **Expected files/modules:** root README, Android app, Mac app, shared protocol schemas, CI workflows, dependency/license manifest.
- **Approach:** choose repository layout after a short project bootstrap; pin toolchain/dependency versions; build both empty targets; CI runs format, compile and unit test; document supported local commands.
- **Acceptance:** clean checkout builds both targets; dependency licenses are inventoried; no credentials committed; CI reports deterministic build status.
- **Verification/evidence:** clean environment build and CI run. **Required evidence:** commands, toolchain versions, build logs and dependency/license report. **Risk:** Medium. **Complexity:** M. **Parallelizable:** partly; repo structure must be agreed before UI and protocol branches.

### MT01-02 — Feasibility spikes and target-device baseline

- **Parent:** MT-01. **Objective:** resolve transport, handset, app launch and thermal uncertainties before locking scope. **Scope:** execute `00-research-report.md` spikes for LAN pairing, USB feasibility, native app launch, provider policy reconnaissance (no credential scraping), and handset measurements. **Dependencies:** MT01-01 for prototype; actual device access. **Expected files/modules:** `spikes/`, measurement sheets, updated feasibility matrix and ADRs.
- **Approach:** one bounded prototype per risk; record setup, raw measurements and pass/fail; abort any path that requires unsupported auth bypass or uncontrolled shell.
- **Acceptance:** each spike has reproducible evidence and decision; target Android model/API is recorded; USB is either proven with complete setup or explicitly deferred.
- **Verification/evidence:** replay steps on target hardware. **Required evidence:** logs, screenshots/measurements, source links and decision record. **Risk:** High. **Complexity:** L. **Parallelizable:** yes, after baseline environment and hardware are available.

### MT01-03 — Domain contracts and versioned protocol

- **Parent:** MT-01. **Objective:** define interoperable request/event contracts before UI/control code. **Scope:** typed schemas, envelope, capability messages, errors, idempotency and version negotiation. **Dependencies:** MT01-01; MT01-02 transport direction. **Expected files/modules:** protocol schema directory, generated/handwritten models, contract fixtures and protocol docs.
- **Approach:** define smallest required schemas, validate at both peers, set payload limits and compatibility rules; synthetic fixtures remain test-only.
- **Acceptance:** unknown privileged messages fail closed; contract tests pass on both platforms; schema changes are versioned and reviewed.
- **Verification/evidence:** cross-platform contract tests and compatibility matrix. **Required evidence:** test output and schema revision. **Risk:** High. **Complexity:** M. **Parallelizable:** yes with UI design; not with gateway implementation.

### MT01-04 — Pairing, identity, secure transport and revocation

- **Parent:** MT-01. **Objective:** establish and revoke trusted Android devices over LAN. **Scope:** expiring QR/PIN challenge, explicit Mac approval, authenticated TLS, device key storage, session expiry, revoke and heartbeat. **Dependencies:** MT01-02 and MT01-03. **Expected files/modules:** Mac pairing manager/gateway; Android pairing client; Keychain/Keystore wrappers; security docs.
- **Approach:** discovery is locator only; bind session to key; test guest/client-isolated networks and reconnect; no long-lived secret in QR.
- **Acceptance:** paired device connects; unknown/revoked/replayed/expired identities cannot read or command; lost connection becomes visibly stale; keys never enter logs.
- **Verification/evidence:** integration and negative security tests on physical devices. **Required evidence:** test logs, pairing/revocation screen captures with secrets omitted, packet-level assertions. **Risk:** Critical. **Complexity:** XL. **Parallelizable:** no with action gateway; can parallelize UI mockups.

### MT01-05 — Mac action registry and safe application controls

- **Parent:** MT-01. **Objective:** execute a limited set of useful typed actions safely. **Scope:** action/capability registry, schema validation, correlation IDs, timeouts, cancellation, launch/activate app, open URL/file/folder. **Dependencies:** MT01-03; MT01-04. **Expected files/modules:** Mac action engine, native launch adapter, action definitions, Android result presentation.
- **Approach:** use native APIs and configured allowlists; validate target; never interpolate network strings into shell; audit safe metadata only.
- **Acceptance:** registered action succeeds/fails with result; unknown IDs and invalid args are rejected; duplicate request cannot double-run; permission/target missing errors are understandable.
- **Verification/evidence:** integration tests using real installed apps plus malformed/replay tests. **Required evidence:** action trace with IDs, test output and OS permission state. **Risk:** High. **Complexity:** L. **Parallelizable:** partly after protocol/security interfaces stabilize.

### MT01-06 — Core dashboard, layout persistence and basic system state

- **Parent:** MT-01. **Objective:** deliver glanceable base dashboard and edit-mode foundation. **Scope:** status/clock, app launcher widget, connection state, minimal system readings, drag/reorder/resize, save/restore, portrait/landscape behavior. **Dependencies:** MT01-03, MT01-04, MT01-05; design token approval. **Expected files/modules:** Android Compose screens, layout schema/store, widget registry, Mac editor/config interface if needed.
- **Approach:** start with a constrained grid and few widget types; edit mode explicit; cache values with observed timestamp; no demo fallback at runtime.
- **Acceptance:** layout persists through restart; malformed import/config recovers prior valid state; disconnected state is clear; touch targets and landscape home work on target handset.
- **Verification/evidence:** UI tests, manual target-device run, orientation and persistence test. **Required evidence:** screen captures, test output, state timestamp validation. **Risk:** Medium. **Complexity:** L. **Parallelizable:** yes after protocol/layout schema decisions.

### MT01-07 — Reconnect, observability, CI quality and MT-01 exit review

- **Parent:** MT-01. **Objective:** ensure reconnect is safe and establish release evidence gates. **Scope:** backoff/jitter, snapshot resync, event sequence gaps, bounded redacted logs, audit metadata, integration test harness, failure injection, exit review. **Dependencies:** MT01-04, MT01-05, MT01-06. **Expected files/modules:** reconnect service, audit store, integration tests, CI jobs, MT-01 acceptance report.
- **Approach:** force network loss, Mac sleep/wake, app background/foreground and duplicate events; request new snapshot after gap; do not replay actions.
- **Acceptance:** state converges without duplicate commands; logs contain no canary secrets; CI and hardware evidence linked to requirements; no open critical defect.
- **Verification/evidence:** failure/recovery suite and independent gate review. **Required evidence:** reproducible commands, logs, test report and known limits. **Risk:** High. **Complexity:** L. **Parallelizable:** no for final review; sub-tests can be parallelized.

## MT-02 — AI Awareness, Mascots & Developer Productivity

**Master objective:** add truthful provider/agent awareness and safe productivity features.  
**Master scope:** provider adapters, quota history/notifications, mascots, dashboard completion, agents, workspaces, Docker, workflow, prompt library, Git, context rules.  
**Master dependencies:** MT-01 exit gate.  
**Master exit:** live evidence for each supported adapter; explicit unsupported states; correct mascot state; safe workspace/productivity operations; UI/accessibility review.

### MT02-01 — Provider source review and adapter framework

- **Parent:** MT-02. **Objective:** create adapter contracts and decide source eligibility per provider. **Scope:** source-kind enum, credentials boundary, optional window model, freshness/backoff, auth/rate-limit/error handling, official/source review for Claude/Gemini/Codex/Antigravity. **Dependencies:** MT01 exit; updated official provider documentation. **Expected files/modules:** provider adapter interfaces, source register, per-provider decision records.
- **Approach:** no adapter coding until source, terms/support status and data semantics are documented; read-only probe; unsupported is valid result.
- **Acceptance:** every provider is approved/deferred/unsupported with provenance; no cookies/private endpoints unless separately reviewed and explicitly allowed; no secrets cross to Android.
- **Verification/evidence:** adapter contract tests plus source/credential review. **Required evidence:** official source links, permission inventory, test logs. **Risk:** Critical. **Complexity:** L. **Parallelizable:** provider reviews can run independently.

### MT02-02 — Implement only approved quota adapters and normalization

- **Parent:** MT-02. **Objective:** show provider usage without false equivalence. **Scope:** implement first approved adapters (Claude/Gemini candidates); Codex/Antigravity only if MT02-01 gates pass; normalize optional fields, caching, history and stale/error states. **Dependencies:** MT02-01. **Expected files/modules:** per-provider adapters, quota engine, persistence migration, detail screens.
- **Approach:** preserve provider-specific windows; derive percent/countdown only when valid inputs exist; use adaptive polling/backoff and no raw payload retention.
- **Acceptance:** live account evidence matches provider source; API billing is distinct from subscription quota; unavailable/auth-expired/stale are explicit; no invented fields.
- **Verification/evidence:** live integration plus fixture contract/negative tests. **Required evidence:** redacted source observation, timestamp, test logs and adapter version. **Risk:** High. **Complexity:** XL. **Parallelizable:** yes per approved provider, with shared model locked first.

### MT02-03 — Provider history, thresholds and notifications

- **Parent:** MT-02. **Objective:** make quota information useful without over-polling or false alerts. **Scope:** bounded history, user thresholds, reset notification, notification quiet hours and deduplication. **Dependencies:** MT02-02. **Expected files/modules:** local history store, notification manager, settings and tests.
- **Approach:** observe source-defined reset events/windows; dedupe based on provider/window/version; quiet hours and user opt-in.
- **Acceptance:** notifications occur only on verified transitions; rate limits back off; user can disable/clear history; no notification is inferred from a failed poll.
- **Verification/evidence:** deterministic clock tests and one live source test. **Required evidence:** event timeline, test output and privacy retention check. **Risk:** Medium. **Complexity:** M. **Parallelizable:** after quota contract stabilizes.

### MT02-04 — Original mascot assets and state machine

- **Parent:** MT-02. **Objective:** deliver Cloo/Gemi as cohesive original plush characters with honest expressions. **Scope:** design sheets, asset pipeline/manifest, idle and state clips, runtime, accessibility/reduced motion, provider/agent state priority. **Dependencies:** MT01 design tokens; provider/agent state contracts. **Expected files/modules:** source art, optimized assets, manifest, Compose renderer, state mapper and licenses/provenance.
- **Approach:** prototype playback format on target device; use pre-rendered animation; human review for originality and visual consistency; static fallback.
- **Acceptance:** both characters recognizable and distinct; each state maps to documented factual condition; no stale quota triggers fresh celebration; disabling motion removes animation; memory/thermal cost measured.
- **Verification/evidence:** asset render matrix, state mapping tests and device benchmark. **Required evidence:** approved source assets, manifest, device clips/measurements and mapping test output. **Risk:** Medium. **Complexity:** L. **Parallelizable:** art exploration can run in parallel with adapter work.

### MT02-05 — Agent session monitor and truthful capabilities

- **Parent:** MT-02. **Objective:** show passive agent sessions for integrations with supportable data sources. **Scope:** hooks/documented events/local log readers, session list/detail, waiting/completed/failed states, task/project labels, open corresponding terminal where supported. **Dependencies:** MT01 exit; agent source review. **Expected files/modules:** agent adapters, privacy/redaction rules, UI and contract tests.
- **Approach:** begin with one reliable source; adapter advertises observation/control separately; omit progress percent unless supplied.
- **Acceptance:** real sessions are distinguishable from fixtures; stale/malformed source is explicit; sensitive prompt/path fields follow user controls; no automatic approval.
- **Verification/evidence:** live session run, fixture contract tests and source-change failure test. **Required evidence:** redacted event trace, source links and test logs. **Risk:** High. **Complexity:** L. **Parallelizable:** per-agent adapter after session model is defined.

### MT02-06 — Workspace, Git, Docker safe subset and typed workflow

- **Parent:** MT-02. **Objective:** start known projects and compose safe registered actions. **Scope:** workspace config, Git summary, Docker list/logs first, registered service health checks, workflow steps/dependencies/retry/timeout/cancel/history. **Dependencies:** MT01-05, MT01-07. **Expected files/modules:** workspace service, Git adapter, Docker adapter, workflow engine/editor, integration tests.
- **Approach:** user registers workspace locally; use ownership labels; no kill/remove/prune; actions use registry IDs; show confirmation for state changes.
- **Acceptance:** unrelated processes/containers cannot be stopped; workflow handles failure/cancel and logs each step; Docker unavailable is cleanly handled; Git output omits sensitive remotes.
- **Verification/evidence:** real Compose workspace test, unrelated-resource negative test, failure injection. **Required evidence:** run trace, test logs and ownership policy. **Risk:** Critical. **Complexity:** XL. **Parallelizable:** Git/Docker read-only adapters can be developed independently after action contracts.

### MT02-07 — Prompt library, context switching, dashboard completion and gate review

- **Parent:** MT-02. **Objective:** complete awareness UI and low-risk developer shortcuts. **Scope:** local prompt snippets, context profiles/rules/debounce/override, advanced widget profiles, dashboard hierarchy, accessibility and UX review. **Dependencies:** MT02-02, MT02-04, MT02-05, MT02-06. **Expected files/modules:** prompt store, context monitor/rules, widget registry, profile settings, UX report.
- **Approach:** context switching opt-in and debounced; profile change is reversible and user-overridable; no prompt content telemetry.
- **Acceptance:** supported context events switch only after debounce; manual pin wins; users can edit/delete prompts; home remains legible and no mock state is shipped; UX issues block release until resolved or documented.
- **Verification/evidence:** scenario tests, accessibility review and real Mac app context walkthrough. **Required evidence:** test output, screen captures and review checklist. **Risk:** Medium. **Complexity:** L. **Parallelizable:** prompt library can proceed independently; final dashboard review cannot.

## MT-03 — Product Completion, Optimization & Release

**Master objective:** qualify, package and document a stable daily-use product.  
**Master scope:** ambient, optional utilities, themes/profiles/backup, accessibility, responsive polish, optimization, hardening, E2E, packaging and audit.  
**Master dependencies:** MT-02 exit gate.  
**Master exit:** clean install on target Mac/Android, release evidence complete, no critical/high blockers, target device passes measured soak, limitations published.

### MT03-01 — Ambient/standby and battery/thermal optimization

- **Parent:** MT-03. **Objective:** support long desk sessions safely on the target phone. **Scope:** configurable idle timeout, dim/quiet hours, low-power animation, adaptive polling, OLED mitigation and platform fallback. **Dependencies:** MT02 dashboard/mascot; target device baseline. **Expected files/modules:** ambient mode, power policy, settings and benchmark harness.
- **Approach:** screen-on only by explicit setting; no permanent wake lock; measure idle and active conditions across user-selected brightness.
- **Acceptance:** 8-hour soak completes on target hardware without crash/reconnect storm; thermal/battery results meet measured budgets; fallback on unsupported wake/screen features is clear.
- **Verification/evidence:** device soak and thermal/battery capture. **Required evidence:** model/API, environment, sampling logs, test notes. **Risk:** High. **Complexity:** L. **Parallelizable:** no with final UI/performance tuning.

### MT03-02 — Optional utilities gated by privacy and threat review

- **Parent:** MT-03. **Objective:** add only selected remaining utilities with a distinct consent model. **Scope:** evaluate media, Pomodoro, clipboard, remote trackpad, calendar and any deferred USB/plugin path; implement only those accepted by value/security gates. **Dependencies:** MT-02; dedicated threat review; user priority decision. **Expected files/modules:** approved utility modules, capability descriptors, privacy/settings docs.
- **Approach:** run separate feasibility and abuse-case review for each; clipboard/trackpad/USB/plugins are not a bundled commitment; if rejected, record out-of-scope decision.
- **Acceptance:** each implemented feature has user consent, least privilege, test evidence, failure state and uninstall/disable path; no unapproved utility ships.
- **Verification/evidence:** feature-specific integration and security tests. **Required evidence:** decision record, test output and permission walkthrough. **Risk:** High. **Complexity:** per feature M–XL. **Parallelizable:** candidate spikes yes; final integration no.

### MT03-03 — Accessibility, responsive UI and visual consistency

- **Parent:** MT-03. **Objective:** ensure usable operation across target sizes and accessibility modes. **Scope:** TalkBack labels, text scaling, contrast, keyboard path for Mac setup, orientation, dark mode, reduced motion, empty/error states and visual polish. **Dependencies:** MT02-07. **Expected files/modules:** Android/macOS UI, design tokens, accessibility tests, visual snapshots.
- **Approach:** inspect at target device sizes; remove decorative density; verify touch and focus order; maintain screenshot baselines.
- **Acceptance:** required flows complete with enlarged text and screen reader; no clipped/overlapping critical state; contrast meets chosen platform standards; all error/empty/loading states present.
- **Verification/evidence:** manual accessibility walkthrough, automated semantics tests and visual regression. **Required evidence:** device screenshots, test report and issue closure list. **Risk:** Medium. **Complexity:** L. **Parallelizable:** yes by screen after design tokens freeze.

### MT03-04 — Security hardening and privacy review

- **Parent:** MT-03. **Objective:** close security issues discovered after feature integration. **Scope:** dependency scan, input fuzzing, threat-model update, key rotation/revocation, redaction, retention, permission audit, secure update/package configuration. **Dependencies:** all shipped features. **Expected files/modules:** security tests, dependency manifest, privacy documentation, release configuration.
- **Approach:** review each exposed operation from untrusted Android input; scan logs and diagnostics with canary secrets; remove unnecessary permissions and dependencies.
- **Acceptance:** no open critical/high security defect; all sensitive flows tested; no secret leakage; unsupported actions fail closed; dependency/license notices complete.
- **Verification/evidence:** static/dependency/security test output and independent review. **Required evidence:** versioned reports and remediation references. **Risk:** Critical. **Complexity:** XL. **Parallelizable:** review can parallelize; remediation is dependency-bound.

### MT03-05 — End-to-end, failure, soak and release qualification

- **Parent:** MT-03. **Objective:** verify clean real-world use, not only unit behavior. **Scope:** install, pair, launch, provider/agent view, workflow, disconnect/reconnect, Mac sleep/wake, Android background, provider expiry, Docker failure and long-running soak. **Dependencies:** MT03-01, MT03-03, MT03-04. **Expected files/modules:** E2E suite, device matrix, release qualification report.
- **Approach:** run on real Android and Mac; use test doubles only in isolated unit/UI tests; verify all production integrations against live sources.
- **Acceptance:** each advertised path has reproducible evidence; no production mock fallback; no blocker; regression and recovery results recorded.
- **Verification/evidence:** complete release scenario suite. **Required evidence:** commands, device/build versions, logs, screenshots, benchmark artifacts. **Risk:** High. **Complexity:** XL. **Parallelizable:** scenario groups yes; sign-off no.

### MT03-06 — Packaging, signing, onboarding and documentation

- **Parent:** MT-03. **Objective:** make install and first-run setup work without a development environment. **Scope:** macOS app packaging/signing/notarization route, Android APK signing, update/version policy, permission onboarding, pairing troubleshooting, user/developer docs. **Dependencies:** MT03-04; distribution decisions. **Expected files/modules:** release artifacts/config, install guide, troubleshooting, changelog and notices.
- **Approach:** build from clean checkout; install on clean test accounts/devices; document any OS prompts with current screenshots; no privileged setup hidden in scripts.
- **Acceptance:** fresh install launches and pairs; permissions are explained; update/revocation/uninstall steps work; release artifacts are checksummed and provenance recorded.
- **Verification/evidence:** clean-machine installation run. **Required evidence:** artifact hashes, signing state, install logs and guide review. **Risk:** High. **Complexity:** L. **Parallelizable:** documentation drafts can proceed while hardening continues; final verification cannot.

### MT03-07 — Independent release audit, traceability and closure

- **Parent:** MT-03. **Objective:** challenge product claims and close release readiness. **Scope:** independent code/UX/security/requirements review, traceability, known-limitations list, final blockers and go/no-go record. **Dependencies:** MT03-01 through MT03-06. **Expected files/modules:** final audit report, updated traceability matrix, release checklist, known limitations.
- **Approach:** reviewer not responsible for the feature implementation samples the claims and follows evidence; stale docs and unsupported marketing claims are removed.
- **Acceptance:** every requirement is implemented/tested/deferred with reason; all high-risk integrations have current source evidence; no serious blocker; release decision and residual risks are explicit.
- **Verification/evidence:** independent review and spot-check replay. **Required evidence:** signed-off checklist, test/evidence links, unresolved risk owners. **Risk:** High. **Complexity:** L. **Parallelizable:** no.
