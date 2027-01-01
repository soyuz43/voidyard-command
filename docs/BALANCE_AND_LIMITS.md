# Balance Snapshots And Known Prototype Limits

## Combat Tuning Snapshot (0.14.0 Re-measurement)

No hull HP or structural constants were retuned in 0.14.0. Re-measured with module ray targets, runtime fuel venting, and the existing pressure/live-systems cascades enabled:

| Measurement | Value |
| --- | --- |
| Focus-fire steel keel e014 sever | **21.22 s** |
| Focus-fire aluminum keel e014 sever | **13.25 s** |
| Focus-fire first offline (steel / aluminum) | 10.68 s / 10.62 s |
| Focus-fire cascades (steel / aluminum) | 2 offline modules + 2/2 reroutes each |
| Per-keel module/fuel fixture probe (steel / aluminum) | 1 module kill, **140.00 t vented/lost** each |
| Deterministic same-class stock 2v2 trial resolution (Kestrel / Bastion / Leviathan) | **61.32 s / 260.38 s / 176.57 s** (drifted from 0.13's 32.15 / 144.90 / 107.77 due to modules now absorbing/destroying and fuel-link/vent interactions; no HP retune) |
| Stock 2v2 telemetry (Kestrel / Bastion / Leviathan) | module kills 10 / 18 / 25; fuel vented 0 / 120 / 0 t; pressure explosives 0 / 2 / 1 (Bastion first decompression 14.37 s) |
| Argus 2v2 (carrier+siege vs carrier+siege) | **resolves at 268.03 s**; first girder sever 8.72 s on one ship / 97.33 s on the other; 5 girders severed, 0 sections detached; pressure breaches 16, explosive decompressions 1, gas vented 34948.5, pressure loads 23; replay byte-identical |

The heavy focus-fire keel window remains unchanged (21.22 s steel / 13.25 s aluminum; the aim line misses module OBBs). Stock 2v2 durations drifted longer with module HP/runtime fuel/fuel-link rupture behavior; hull HP and structural constants were deliberately not retuned this session.

## Combat Tuning Snapshot — Engagement Scale (k=10 capital / k=1 small)

Recorded after adding the engagement similarity transform and carrier thrust adjustment; no hull HP, armor, weapon, or structural value was retuned. Small-ship scenarios remain on the k=1 identity path, so their values are the unchanged 0.14/0.21 baselines.

| Measurement | Small modes (k=1) | Capital mode (k=10) |
| --- | --- | --- |
| Arena footprint | **140 x 110 m** (half 70/55) | **6800 x 4000 m** (half 3400/2000, `half_y=0`) |
| Ship max speed | Kestrel 10.16 / Bastion 7.83 / Leviathan 5.84 / Argus ~1.53 / carrier ~1.50 (unscaled) | Pennant carrier **14.97 u/s** (base x10); turn rate stays **7.08 deg/s** |
| Weapon range / projectile speed | Unchanged 68-128 m / 78-320 u/s | **681-1254 m / 780-3200 u/s** (carrier rail max 1254 m) |
| Focus fire (single Rail Cannon, 300 s) | Steel keel e014 first sever **21.22 s**; aluminum **13.25 s** | Pennant carrier: 107 hits / 10272 dmg, hull **40623/42000**, first sever **none**, kill not reached in 300 s |
| Same-class 2v2 time-to-kill | Kestrel **61.32 s** / Bastion **260.38 s** / Leviathan **176.57 s** | Argus 2v2 (small-mode threshold): **268.03 s**; carrier 1v1 trial: first shot **1.0 s**, first hit **0.45-0.47 s**, sustained hull loss ~17/s (formal 1v1 kill >2400 s; armor/shield attrition, no retune) |
| First girder sever / first hit | Argus 2v2: first hit 0.30-0.47 s; first sever **8.72 s / 97.33 s** | Carrier focus fire: first hit 0.15 s, first sever none; Argus trial unchanged (k=1) |
| Capital spawn separation -> standoff | N/A (small layout 56-68 m) | 1v1 spawn **1062 m** center-to-center; scales to **1028 m** standoff in **~1.1 s**; full 6.8 km arena crossing **~454 s** at 14.97 u/s |
| Camera framing | default 116 (min 36 / max 148), bounds 68 x 53, opening target on blue fleet centroid | default **1160** (min 360 / max 1480), bounds **3380 x 1980**, far 7000; opening target on blue spawn (1v1 hull at viewport center, 4v4 auto-fits all blue hulls) |

The carrier ladder is recorded rather than hidden: its stock loadout has only two rail cannons outranging the 1028 m max-range standoff (plasma batteries 918 m, point defense 470 m), and 42k hull / 2.12k shield / 101 regen make an unscripted carrier duel a long attrition fight. That is a weapon-role/balance question beyond this scale-transform session (weapon/hull retuning was a hard non-goal); transit times are playable and the Argus small-mode fight remains ~268 s.

## Known Prototype Limits

- **Carriers, strike craft & vent evacuation:** Strike craft, launch/docking, and pilot AI do not exist; Argus and Pennant carrier roles are layout-only. Seal & vent (D1) has no crew evacuation race or crew deaths, and zones with a crew pool block automatic venting. Balance was not retuned (Argus 2v2 still measures ~268 s).

- No campaign, economy, strategic map, production queue, multiplayer, or fleet-level AI commander; fleet cost is displayed but not enforced.
- Enemy ships all use per-ship Aggressive ROE and do not issue queued orders or coordinate at fleet level.
- Fixed 60 Hz simulation without render interpolation; catch-up capped at `max_ticks_per_frame`.
- Impact debris is visual-only ballistic MultiMesh geometry (no collision, physics bodies, or gameplay effect); `SectionDetacher` remains the only rigid-body service. Module HP/integrity now exists (`intact → breached → destroyed`), but there is still no subsystem-targeting UI (module hits are ray-derived), no critical-hit table, and no structure/module repair.
- Resource connectivity is now live-evaluated in battle (severed routes, destroyed suppliers, drained tanks, and ruptured fuel links take modules offline), but online/offline remains binary per resource: no thrust fuel burn, refueling/resupply, strategic logistics, brownouts, analog power flow, priority, or per-part flow/capacity simulation. Runtime fuel inventory, module integrity/state, and link-rupture state are runtime-only and never saved into v4 blueprints or v3 records; design-time `installed_*`, `fuel_capacity`, `usable_fuel`, and `delta_v` totals stay design-time. Manual links are hard-wired and are never auto-rerouted; without an online damage-control module, a lost route is permanent for the battle.
- There is no combat/environment audio, screen shake, camera nudge, or decals; procedural audio is only shipyard build UI cues on the `UI` bus.
- No procedural hull mesh lofting; ships use the shared primitive `ShipVisualBuilder` with data-driven profiles/panels/modules/silhouette.
- Interior propagation now exists as deterministic compartment pressure/venting, `pressure_load` cascade damage, and in-place module ray hits/integrity, but there is still no permanent crew/module pressure injury or bridge-module command authority; crew-shock is a timed accuracy/turn debuff only. Compartment/pressure, module, and runtime fuel state is runtime-only; detached sections remain single rigid bodies that do not count toward victory, and wrecks/detached sections snapshot tank amounts + compartment pressures once without simulating pressure or fuel afterward (wreck snapshot-only boundary).
- Compartment cells are a 1.0 m axis-aligned cell graph (cap 4096 cells), so very small custom hull shells can resolve coarsely; sealed topsides come from panel OBB barriers, and topology is recomputed only on structural mutation batches rather than per tick.
- Fatigue modifies effective integrity only and never causes failure by itself; overstress, torque, and imbalance are build warnings (overstress also reduces integrity).
- Stock skeletons fill their node budget; start from `Class Skeleton` or delete nodes to expand. In-editor `vs. Stock` comparison was deferred (library Compare overlay remains).
- Fuel now has runtime per-tank inventory that vents from breaches, dumps on tank destruction, and can lose feed through fuel-link ruptures, but there is still no thrust fuel burn, refueling/resupply, or strategic logistics; delta-v remains design-time capacity/Isp based. A fuel trunk rupture only vents line volume and blocks/reroutes the route; sustained tank drain comes from a breached/destroyed tank.
- Primitive colored conduit/port visuals communicate routing/compatibility but are not cable meshes or animated flow.
- The COMPONENTS interior audit is advisory: auto-routing now avoids non-conduit module footprint cells and opposite-resource raceways when a clear channel exists and falls back to the legacy path when unavoidable, so residual stock findings remain where the corridor itself crosses a module (Kestrel 4, Bastion 5, Leviathan 9 findings after re-route). Work-order acknowledgments park cards and are additive record metadata only; they never silence blocking validation errors. There is still no placement-time clearance blocking, 3D pipe-vs-beam collision solver, or hand-edited conduit path tool; service access is a single 0.5 m face-cell clearance check, rigidity never hard-blocks placement/relocation, and the components view does not persist as a saved design property.
- Normal CAD navigation, the view triad, layers strip, part-granularity cutaway slider, marker filters, workspace persistence, and bulk-reroute pre-apply summary are implemented in 0.18.0. Cutaway is part-granularity only (centroid partition, hide/ghost; no shader clip planes, CSG, or mesh surgery); per-design workspace memory is deferred (last-used global workspace state lives in `session.json`); CLEAR SPACE highlighting for no-service-access cards remains deferred. No auto-fix, blocking gates, pass/fail score, schema changes, new save keys outside `session.json`, combat-path changes, or RNG were added.
- The Argus capital hull is carrier-ready in layout only: no strike craft, fighters, bombers, launch mechanics, pilot AI, or dogfighting exist (and it remains below the k=10 capital length threshold; only the 198 m Pennant takes the capital scale path). The hangar bay is a real sealed compartment with a pilot-pool module and a `vent_hatch` placement seam, but there is no seal/vent *action* and no crew evacuation race yet, so the hull's carrier role is currently expressed through compartmentalisation and crew economics rather than a mechanic. The hull is also slow (about 1.5 u/s at 1.38k thrust and ~8.1k t) - a siege platform, not a maneuver unit.
- Balance/pacing values and the dry dock fixture rig are initial approximations for iteration. One arena (`Derelict Reach`) with data-driven spawn layouts and `engagement_scale` exists. Movement is still planar (`half_y=0`; ships clamp y=0) - 3D movement/orders/formations and the 6-arc defense conversion are the next milestones.
- The dry dock is a fixed deterministic primitive rig with kinematic fixtures; poses are solver outputs, not physics bodies, and never alter blueprints/stats/combat.
- Windowed harnesses are scripted verification passes; human playtesting is still needed for feel.

- **Pennant super-capital carrier**: layout only. No strike craft, launch, docking, pilot, or command-authority handoff mechanics exist. Pod seams (bay doors on pod ends, launch tubes on pod flanks) are recorded dataset only - no door or tube parts, no open/close or launch behaviour. Career construction presentation for a hull this size is deferred.
- **Pod seam annotations**: they live in `data/hull_templates.json` and are resolved onto frame nodes inside the generator; they are not persisted in blueprints, so a hand-built design keeps only its buildable structure and modules.
- **Carrier mobility**: the stock carrier now carries a recorded data adjustment `thrust_multiplier: 7.0` (`data/hulls.json`), raising base speed from ~0.21 u/s to ~1.50 u/s (14.97 u/s at k=10) so km-scale transit is playable (~454 s across the full 6.8 km arena, ~1.1 s spawn-to-standoff). The underlying mass-to-thrust model still reports the low-thrust design warning at k=1; the deeper model (mass-independent or hull-class speed term) remains future work.
- **Capital fire balance**: only the carrier's two rail cannons reach the 0.82 x max-range standoff at any scale; plasma batteries/point defense fall inside it once hulls stop at max-range standoff. Carrier 1v1 is therefore a long attrition fight (>2400 s projected) rather than a short duel. This session was limited to the scale transform and carrier thrust; weapon ranges/standoff/HP were not retuned.
- **Capital structural aim at range**: because ship geometry and structural ray ranges are intentionally hull-local unscaled, long-range capital weapon aim lines can graze the hull-local frame; capital focus-fire telemetry records no girder sever in the 300 s window even though hull/shield damage accumulates. Hull-local structural geometry and ray lengths were left untouched.
- **Planar movement**: `half_y` is present in the arena schema and `ArenaPreview` renders the slab, but ships still clamp `y=0` and all orders/formations/defenses are 2D; 3D conversion and 6-arc defense are deferred to the next milestones.
- **Carrier build warnings** (measured, non-blocking): off-axis thrust torque ~225 (engines sit on the transom centreline; the residual comes from module placement), 4 overstressed i-beam girders, shared fuel trunks, and bounded power/fuel raceway crossings in the auto-routed links.
- **Carrier auto-routing** uses a per-hull `routing_overrides` block at generation time only. Manual/auto routing of edited carrier designs in the shipyard still uses the global routing limits.
- **Double hull**: the citadel is expressed as widening, armored plating modules, and sealed bulkhead isolation plus redundancy - a second inner skin is not generated.
- **Structural region-fill tool**: deferred to a later session; not implemented.
- **Compartment resolution** for a 198 m hull falls back to a coarse cell size inside the 4096-cell cap; the grid margin now scales with the resolved cell size so at least one exterior layer always exists.
- **Cosmetic arena overhang**: resolved by the k=10 capital scale: the 198 m hull now sits well inside the 6800 x 4000 m arena at 1v1-4v4 (capital layouts are the original formation shape x0.45 before the x10 transform).
- **Deferred performance work**: interior bulkhead panel tagging in `hull_template_generator.gd` still rescans the panel list per bulkhead segment (fine at one capital hull; index it if capitals grow). No behaviour depends on the scan order.
- **Data-file formatting churn**: the JSON data files are pretty-printed (2-space indent, no trailing newline), and a stock-design regeneration rewrites the whole file, so unrelated entries can churn textually even when their content is unchanged. Content equality is checked, formatting is not policed.

- **Argus hull:** `argus_dreadnought` sits below the capital length threshold (`k=1` small layout) and is slow (~1.5 u/s at ~1.38k thrust and ~8.1k t) — a siege platform rather than a maneuver unit.

- **Planar movement:** `half_y` exists in the arena schema and `ArenaPreview` renders the slab, but ships clamp `y=0` and orders/formations/defenses are 2D; 3D conversion and 6-arc defense are deferred.

- **Pacing / arena count:** Balance/pacing values and the dry dock fixture rig are initial approximations; one arena (`Derelict Reach`) with data-driven spawn layouts and `engagement_scale` exists. Stock capital layouts sit well inside the 6800 x 4000 m scaled arena.

- **Carrier build warnings & routing:** Stock carrier auto-routing uses per-hull `routing_overrides` at generation time only (manual/auto routing of edited carrier designs in the shipyard uses global routing limits); measured non-blocking build warnings include off-axis thrust torque ~225, 4 overstressed i-beam girders, shared fuel trunks, and bounded raceway crossings.

- **Compartment cell resolution:** For a 198 m hull, compartment derivation falls back to a coarse cell size inside the 4096-cell cap; the grid margin scales with resolved cell size so at least one exterior layer exists.
