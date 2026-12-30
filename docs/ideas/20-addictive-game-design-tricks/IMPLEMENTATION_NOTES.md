# Implementation Notes — Candidate Fits for Voidyard Command

**Status: untriaged brainstorming, not a spec.** These are guesses from the README alone; verify every seam against the actual code and existing systems before designing. Nothing here was implemented.

Context recap: Voidyard Command = data-driven modular shipbuilder (shipyard, components view, interior work orders, designs/fleets) + Test Sortie + deterministic 60 Hz tactical combat with structural damage, pressure/fuel systems, F3 overlays, deploy screen (2v2–4v4), and stock designs.

| # | Trick | Candidate fit in this game | Likely seam / caveat |
| --- | --- | --- | --- |
| 1 | Risk and Reward | Shipyard/deploy: risky loadout or risky engagement option pays more (e.g. exposed reactor for extra output, high-risk stock sortie multiplier). | Shipbuilder already has clearance-vs-rigidity tradeoffs; piggyback rather than add a parallel system. Must show risk before commit. |
| 2 | Press Your Luck | Test Sortie / battle: unbanked salvage or overcharge that can be banked or gambled; e.g. overstress reactor for damage until a threshold. | Battle state is deterministic and snapshot-driven; define exactly what is risked and when it cashes out. |
| 3 | The Combo Meter | Battle: sustained fire on one target / chain of module kills raises a temporary accuracy or fire-rate multiplier. | Fixed-60 Hz sim + telemetry already track continuous combat events; add as runtime-only battle state. |
| 4 | Perfect Timing | Shipyard or combat active ability: a timed window for overcharge/brace/deflect with a 3× payoff and normal fallback. | Godot input timing vs 60 Hz tick: quantize window to ticks; UI cue must be obvious. |
| 5 | Pick One of Three | Post-battle or campaign-style reward: choose 1 of 3 temporary refits/doctrine cards for a fleet or sortie. | Project has no meta-progression loop yet; simplest honest home is a Test Sortie modifier choice (pause + 3 options, each changes play). |
| 6 | Synergy | Shipbuilder: module tags (reactor/weapon/armor/conduit) with multiplicative cross-effects; e.g. cooling + laser, fuel + engine. | `ShipCalculator.calculate_graph()` exposes online module states — natural place to evaluate tag reactions; keep `data/` driven and avoid breaking stat invariants. |
| 7 | Hard Counters | Battle/roster: weapon-vs-armor counters (e.g. AP vs shields vs fast hulls) in a visible loop; mixed enemy fleets. | Existing directional shield arcs, armor facings, AP-vs-AC penetration already form partial counters; extend + make tells obvious in UI/F3. |
| 8 | One Resource, Two Uses | Battle: repurpose reactor power margin or crew between shields/weapons vs repair/damage control. | ResourceNetwork/evaluate_live already models power distribution; keep it scarce and earned, not passive-regen. |
| 9 | Telegraphed Danger | Battle: enemy ship weapon telegraphs before firing (pose/glow/audio) with wind-up → strike → recovery where it's vulnerable. | Fits `ImpactEffects` + fire-control FSM `Idle → Acquiring → Tracking → Firing → Cooldown`; make different weapons have different wind-ups. |
| 10 | The Power Spike | Battle: rare "overdrive" / reactor surge that briefly flips target priority so enemies flee/retreat. | Needs AI/ROE reaction (flee/rout behavior); countdown warning via HUD + audio; keep it rare and temporary. |
| 11 | The Comeback | Battle (multi-ship): give the side that's losing a chance-based boost (e.g. damage-control speed, repair tick). | Battle is seeded/deterministic; apply symmetrical rules to both sides and fade as gap closes; avoid invisible rubber-banding. |
| 12 | The Closing Space | Battle: shrinking combat boundary / escalating hazard zone to force engagement in Test Sortie and PvP-ish matches. | RTS space battlefield currently probably static; define zone as data-driven battle rule with early announcement and damage outside. |
| 13 | So Close | Deploy section / Test Sortie: battle-end summary showing objective progress (e.g. enemy core integrity %) and best attempt marker. | Battle-log/telemetry already aggregates events; surface a compact bar + retry button beneath it. Never fake the number. |
| 14 | Instant Retry | Test Sortie: single-button restart resetting state in memory (<1 s), no scene reload, skip death anim. | Check battle pipeline: if it spawns everything from a seeded setup, a clean in-memory reset is plausible; add smoke test. |
| 15 | The Surprise Reward | Wreck/salvage or Test Sortie rewards: mostly small, occasionally huge salvage/research drop with 5% + pity (30) and a short reveal. | Needs a reward concept to exist first; keep it free, no monetization framing (slide explicitly calls out selling surprise as a mistake). |
| 16 | Race Your Ghost | Test Sortie or shipyard time-trial: replay best battle/sortie as translucent ghost with live time/gap readout. | Recording 20 Hz pos/rot of key units over a deterministic battle is feasible from existing sim; ensure ghost is presentation-only. |
| 17 | The Hidden Shortcut | Shipbuilding or map: a hidden but hinted alternative (e.g. concealed route/gap or internal bypass conduit) that saves real time/skill. | Could live as an environmental or blueprint discovery; must be hinted visually and skill-gated, not random. |
| 18 | Tension and Release | Campaign/Test Sortie pacing: alternate enemy assault waves with quiet salvage/repair windows; peaks increase. | Fixed-test sorties can script wave schedule in `data/`; hidden "director" lite is optional. |
| 19 | Tools That Open the World | Metroidvania-style unlocks don't fit an RTS prototype; closest honest analog: a shipyard capability (e.g. unlock relay/mining tech) that visibly opens previously unreachable resources/areas. | Only pursue if a progression layer exists; otherwise skip. Don't build a fake locked door. |
| 20 | Systems That Collide | Battle: global elemental rules already partly present — fire/vent/decompression/fuel venting spreading, wind/spall, water? Extend with tag rules applying to all objects (modules, panels, sections, enemies). | PressureSystem/FuelSystem/ImpactEffects are already this pattern; generalize carefully without breaking determinism or existing tests. |

## Anti-patterns to carry into every design

- Don't ship a mechanic whose reward or risk is invisible (tricks 1, 4, 10, 18).
- Don't fake near-misses, timers, or rubber-banding (tricks 11, 13).
- Don't remove choices by auto-banking, auto-picking, or over-balancing synergy (tricks 2, 5, 6, 20).
- Don't gate fun behind monetization or gambling framing (trick 15's mistake).
