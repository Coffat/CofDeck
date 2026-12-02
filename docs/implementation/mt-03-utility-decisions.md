# MT-03 optional utility decisions

**Date:** 2026-11-28

| Candidate | Decision | Reason / condition to revisit |
|---|---|---|
| Pomodoro | Not selected in this slice | Needs a product-priority decision and integration design with the incomplete dashboard/session flow. A local-only timer can be reconsidered without system permissions. |
| Media controls | Deferred | Requires media-session discovery and clear per-app controls; not needed to qualify the current core. |
| Clipboard sync | Deferred | Sensitive contents and Android/macOS background restrictions; requires a dedicated consent, preview, direction and retention design. |
| Remote trackpad/input | Deferred | High impact input injection and macOS Accessibility permission; requires visible active state, local kill switch and independent threat review. |
| USB transport | Deferred | Device authorization and realme/macOS feasibility are unverified; Wi-Fi pairing remains the planned baseline. |
| Public plugins | Out of initial release | Requires signed publisher identity, capability grants, sandboxing, review, revocation and uninstall design. No dynamic code execution is present. |

No user permission is inferred for a privacy-sensitive optional utility. This decision keeps MT03-02 from silently expanding product access while its selection gate remains open.
