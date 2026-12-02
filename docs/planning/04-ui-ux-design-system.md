# UI/UX design system plan

## Chosen direction

**Cozy minimalism with a developer instrument feel.** Warm neutral surfaces, restrained provider accent colors, legible typography, a small number of meaningful states and original 3D-plush characters. The Android panel should be glanceable from a desk, usable by touch, and quiet enough to stay beside a Mac display.

## Layout concepts and selection

| Concept | Structure | Strength | Risk | Decision |
|---|---|---|---|---|
| Twin companions | Mascot pair and their provider status form the hero; quick actions below. | Strong product identity, easy emotional read. | Large characters may crowd a small phone; quota might dominate user’s attention. | Offer as optional profile. |
| Developer cockpit | Compact status strip, dense metrics, agent/workspace tiles and action grid. | Fast access to many controls. | Dashboard clutter and visual hierarchy collapse; highest “AI slop” risk. | Reject as default; borrow only density controls. |
| Ambient desk tile | Clock/connection line, small mascot scene, truthful quota summary, one row of pinned actions. | Good ambient glance and low attention cost; detailed screens remain one tap away. | Needs excellent drill-in and widget editor to avoid feeling limited. | **Default recommendation**, validate on target hardware. |

## Screen inventory

1. Pairing welcome and permission explainer.
2. Pair with Mac (QR/PIN, approve-device state, failed/expired challenge).
3. Home dashboard and disconnected/stale overlays.
4. Provider detail with source, last update, exact provider windows and reset semantics.
5. Agent session list/detail with capability limits and task state.
6. App/workspace launcher and action result.
7. Dashboard edit mode: add, move, resize, configure, save/discard.
8. Workflow runner/history (builder follows only after action contracts stabilize).
9. Docker list/logs; mutations hidden until capability enabled and confirmed.
10. Settings: connection/device revoke, screen behavior, privacy, reduced motion, theme, data retention.
11. Ambient mode and low battery/thermal fallback.
12. Mac companion setup, pairing approval, allowed actions, provider source diagnostics and logs.

## Design tokens (initial, subject to contrast tests)

- Surfaces: warm off-white `#F5F1EA`, paper `#FBF9F5`, elevated charcoal `#242522` for dark mode.
- Ink: `#242521`; secondary `#6D6D66`; border `#E5DED3`.
- Accent: restrained caramel for Cloo; lavender/soft blue for Gemi; green/amber/red only for status semantics, never decoration.
- Typography: native system sans; numeric tabular figures for timers; 12/14/16/20/28sp scale with display-size testing.
- Spacing: 4/8/12/16/24/32 dp; touch targets at least platform guidance and verified on smallest target.
- Shape: 12–18dp radius, mostly flat surfaces, one elevation level. Avoid nested cards and pervasive glass/gradient.

## Interaction rules

- Edit Mode is explicit and visually distinct; drag handles appear only while editing.
- Every actionable item has pressed, pending, result and disabled feedback.
- Dangerous action confirmation states the concrete target and consequence.
- Stale values retain timestamp and lose “live” emphasis; disconnected state is not a tiny badge.
- Quota card shows only fields reported by the source; “unknown” is not zero.
- Mascot animation never blocks text or reduces status contrast; it pauses in reduced-motion/ambient low-power mode.
- Error screens state a next step: reconnect, sign in on Mac, grant OS permission, or unsupported integration.

## Responsive behavior

- Design first at the user’s Android model in landscape, then test portrait as secondary mode.
- Use adaptive Compose layouts with min-width constraints; do not assume “phone in landscape” always yields wide space.
- Keep clock/status and connection accessible across profiles. On narrow screens collapse secondary metrics into drill-ins rather than shrinking text.
- Mac editor may use a larger canvas, but the Android runtime remains the source of truth for actual cell dimensions and touch feasibility.

## Validation before implementation lock

- Create three wireframes and run five task walkthroughs (pair, launch app, find stale quota, edit one tile, revoke device).
- Test 16:9 and 20:9 aspect ratios, smallest supported width, large text, dark mode and TalkBack.
- Compare glance recognition at desk distance; verify quota source and stale state can be understood without opening detail.
- Verify no burn-in-prone static high-contrast elements in ambient mode; rotate/shift layout and dim on user schedule.
- Freeze a design token file and component inventory only after evidence, not from a single screenshot.
