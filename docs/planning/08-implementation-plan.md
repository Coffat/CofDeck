# Implementation plan — exactly three Master Tasks

## Delivery strategy

Build a real, narrow vertical slice first: pair one Android device with one Mac; show a live connection state; launch one registered app; lose/recover connection without replay; save a basic dashboard. Only then grow provider awareness and mascots, then release polish and optional utilities.

Dependencies are sequential at the master-task level: **MT-01 → MT-02 → MT-03**. Some research/design packages can proceed before code, but no fourth master task is created. Individual task dependencies and parallel eligibility are in `09-tasks.md`.

## Master Task 01 — Foundation, Connectivity & Core Control

**Objective:** establish security, protocol and usable real control between Android and Mac.  
**Includes:** repository setup, research spikes, architecture contracts, app skeletons, design tokens, TLS pairing, protocol, local storage, action registry, app launcher, basic system status, dashboard edit foundation, reconnection and CI/tests.  
**Exit gate:** real Android and Mac devices pair; device revocation works; approved app action works; unauthorized/replayed/duplicate commands are rejected; disconnect and reconnect show stale/current state accurately; base layout saves/loads; integration evidence is reproducible; no production mock path.

## Master Task 02 — AI Awareness, Mascots & Developer Productivity

**Objective:** deliver CofDeck’s distinctive awareness/productivity capabilities on proven foundations.  
**Includes:** source-reviewed provider adapters, quota model/history/notifications, two production mascots and state mapping, dashboard completion, passive agent center, workspace launcher, Docker safe subset, typed workflow builder, prompt library, Git monitor, smart context switching and advanced layouts.  
**Exit gate:** each supported integration has live evidence and truthful unsupported behavior; mascot state reflects source-backed state; no fake quota or agent progress; user can operate only explicitly supported workspace/Docker/workflow actions; accessibility and UI review complete.

## Master Task 03 — Product Completion, Optimization & Release

**Objective:** make the product installable, stable and comfortable for daily long-running use.  
**Includes:** ambient/standby mode, selected extra utilities, themes/profiles/backup, accessibility, responsive polish, battery/thermal/security hardening, edge-case fixes, soak/E2E, packages, install/onboarding, docs and independent audit.  
**Exit gate:** signed/distributable Android APK and macOS app install from clean machines; no dev environment required; all supported requirements map to acceptance evidence; no critical/high security blockers; target handset passes documented soak; known limitations published.

## Master dependency graph

```mermaid
flowchart TD
  M1[MT-01 Foundation and core control] --> G1[Pairing and action evidence]
  G1 --> M2[MT-02 Awareness and productivity]
  M2 --> G2[Live integration and UX evidence]
  G2 --> M3[MT-03 Completion and release]
```

## Release sequencing and scope guard

- **Slice A:** pairing + launch action + stale/reconnect + basic dashboard.
- **Slice B:** only provider/agent adapters that pass source, permission and live-data gates.
- **Slice C:** workspace/workflows and safe Docker operations.
- **Slice D:** ambient, optional utilities, packaging and release qualification.
- If a high-risk spike fails, reduce scope or change transport/integration decision through an ADR. Do not quietly replace it with demo data.
- USB, remote trackpad, clipboard synchronization and public plugin runtime remain optional gates. If retained, their work is represented by subtasks under MT-03, never a fourth master task.

## Planning quality gates

1. Requirement/design contracts reviewed before implementation.
2. Protocol/security threat review before pairing/action endpoints.
3. Provider sources individually approved before implementing credential access.
4. Hardware measurements before performance promises.
5. Independent critical review and traceability check before each master-task exit.

## Estimates

Do not promise calendar duration from this plan. Complexity is relative (S/M/L/XL), and estimates should be converted to hours only after repository setup and developer availability are known. Research spikes can terminate a feature path early, which is valuable outcome rather than failed work.
