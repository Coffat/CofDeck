# Mascot and animation asset specification

## Character direction

Two original, compact, plush-like characters for a desk companion UI. Soft 3D-rendered appearance, pear/rounded silhouette, one-piece head/body, short limbs, cream facial patch, glossy round eyes, tiny curved smile and light blush. No nose, ears, costume props or imitation of an existing mascot. Keep visual cues original and avoid copying trademarked provider characters.

- **Cloo (working name, Claude-associated):** cream/beige/caramel palette, calm and observant; small asymmetry in brow/pose can distinguish silhouette.
- **Gemi (working name, Gemini-associated):** lavender and soft blue palette, curious and lively; distinct pose/tuft-free silhouette while retaining common material and face language.
- Names are configurable. Provider association is a user interface label, not a claim of endorsement or affiliation.

## Asset states and factual mapping

| State | Trigger | Visual direction | Fallback / guard |
|---|---|---|---|
| Relaxed/idle | Provider connected and no exceptional quota/agent state | Breathing, blink, very subtle sway | Static relaxed frame in reduced motion. |
| Happy | Verified healthy/high headroom signal exists under provider-specific semantics | Upright, bright expression | Do not compare provider-specific quotas as if equivalent. |
| Tired/low | Provider explicitly reports a configured low threshold | Lower posture, subdued eyes | If threshold unsupported, do not infer tired state. |
| Sleeping/exhausted | Provider explicitly reports exhausted/blocked state | Eyes closed, resting posture | Keep error/auth failure separate from quota exhausted. |
| Thinking | A supported agent integration reports active reasoning/work | Focused upward glance or small hand gesture | Do not imply provider quota is being consumed unless measured. |
| Working | Agent source reports active session | Intent pose, minimal looping | Distinct from quota state; combine as layered UI state only if clear. |
| Celebrating/reset | New valid provider reset transition observed | Brief bounce/celebration, then idle | One-shot, deduped, only after confirmed transition. |
| Confused/error | Adapter reports error/unavailable | Head tilt/question expression | Label actual error separately; never imply quota problem. |
| Disconnected/stale | Connection or source exceeds freshness threshold | Quiet static/looking away | Stale state cannot show “happy/live”. |

State priority when conditions overlap: disconnected/stale or error → authentication required → agent state overlay → provider quota state → idle. UI always includes text/accessible status; mascot never carries the only status meaning.

## Asset production and manifest

For each character produce neutral front/three-quarter and side reference, color/material sheet, expression sheet, approved source project, rendered stills, animation clips, transparent edges, thumbnail and license/provenance record. Manifest fields: `characterId`, `assetVersion`, `state`, `format`, `width`, `height`, `frameCount`, `durationMs`, `loop`, `reducedMotionFallback`, `sourceFile`, `checksum`, `license`, `createdBy`, `approvalStatus`.

Use pre-rendered animation (sprite sheet, animated WebP/APNG or a measured equivalent). Final format is selected after target-device decode/memory/thermal benchmark. Include static WebP/PNG fallback. Avoid real-time 3D renderer in the initial phone runtime.

## Runtime rules

- Explicit intensity: off / minimal / standard; global reduced-motion follows accessibility settings.
- Limit concurrent playback to visible mascot(s); pause off-screen and in ambient low-power mode.
- Avoid animation under tiny data tiles; use full animation only in a designated focal zone.
- State transitions are deterministic and debounced; reset celebration plays once per confirmed provider window transition.
- Asset download is not required in the first release; assets ship with the app and have bounded size.
- Contrast and hit targets are independent of mascot placement. No animated object covers buttons or quota text.

## Acceptance checks

1. Silhouette and palette distinguish Cloo and Gemi at thumbnail size.
2. All assets are original or have documented permission; no third-party character art is used.
3. Every animated state has a source event mapping and a static fallback.
4. Reduced-motion and off settings stop playback, not merely slow it.
5. Stale, disconnected, error and auth-required states cannot look like a fresh quota success.
6. Target Android test confirms acceptable decode memory, frame stability and heat under ambient use.
