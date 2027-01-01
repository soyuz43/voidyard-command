# Changelog

## [Unreleased]

### 3D Battlespace I — Movement, Orders & Camera

- **3D movement & steering core:** `SteeringComponent` seek/arrive/separation/cohesion/alignment/obstacle avoidance, hard sphere overlap resolution, and destination projection now operate in full `Vector3` (obstacles are data-position + radius spheres, supporting `[x,y,z]` and legacy `[x,z]` positions; 3D avoidance pushes perpendicular to 3D paths, LOS is segment-vs-sphere in 3D). `ShipController` integrates velocity in 3D, turns yaw+pitch (roll = 0, YXZ Euler) within unscaled turn rates, pitches toward climb/velocity/target directions, and clamps `±half_x`, `±half_y`, `±half_z` every tick through `_clamp_point` (zeroing outward vertical velocity at ceiling/floor). Capital spawn rules now declare real base `half_y = 100` (`1000 m` resolved at k=10); small arenas keep `half_y = 0`.
- **Exact planar degeneration (`half_y=0`):** zero y stays canonical `+0.0` (`var_to_bytes` byte-identical to pre-3D planar math, verified against literal legacy reference formulas in tests and pre/post binary hashes on 1500-tick battle runs), and no cross-products are introduced into planar steering paths. `half_y=0` arenas clamp all y-bearing orders to `+0.0` and remain byte-identical with FX on/off.
- **Altitude orders, serialization & command card:** `move`, `attack_move`, `guard`, and `hold_position` accept and store `y` clamped to `±half_y`; `OrderQueueComponent.serialize_orders()`/`restore_orders()` round-trip order `y` through JSON. RMB ground click stays planar (commits on release); RMB press-hold + vertical drag past data-driven `orders.altitude_drag_threshold_px` (24 px) enters altitude mode with a vertical guide line, concentric altitude disc, `Label3D` numeric `Y` readout, and HUD readout — release commits 3D, `Esc` cancels cleanly without clearing selection or committing on release. `Ctrl+RMB` (attack-move) and `Shift+RMB` (queue) compose cleanly with altitude drags, and RMB-enemy attack commits on press and never enters altitude mode. Command card gains an accessible `ALTITUDE` `SpinBox` + `MOVE Y` (or Enter) order path; waypoints render in 3D with drop-lines to `y=0`.
- **Camera orbit & pitch:** plain `MMB` pan, wheel zoom, `Q`/`E` yaw, default 60° pitch preset, and km-scale bounds are unchanged. `Alt+MMB` drag orbits yaw+pitch clamped by data-driven `camera.pitch_min_deg`/`pitch_max_deg` (5°–85°); new `R`/`F` pitch keys (`camera.pitch_key_speed_deg`) pass a full binding audit against `docs/CONTROLS.md` and `InputMap` (0 unmodified conflicts; LineEdit focus and Ctrl guarded).
- **3D combat & detachment compatibility:** target acquisition, pursuit/leashes, arrival, neighbour radii, and weapon range gates use 3D Euclidean distances; mount pitch gimbals are unchanged and hull pitch brings elevated targets into arc; structural rays via `to_local_ray` resolve on pitched hulls; `SectionDetacher` inherits 3D velocity (`v + ω × r`) and pitched basis (wrecks clamp to `±half_y`). Interim 4-arc defense (vertical impacts resolve through the existing 4-arc azimuth convention), horizontal formation templates translated to anchor altitude, and roll = 0 are explicitly preserved for later sessions.
- **AI altitude doctrine & 3D F3 overlay (Phase C completed):** deterministic pure `ai_commander.gd` doctrine (`combat.json` `ai_commander`) evaluates 3D sensor distances and vertical-offset thresholds at a fixed tick interval on idle firing-ROE enemy ships in `half_y > 0` arenas only, issuing altitude `Move` destinations without RNG or order preemption. F3 renders 3D steering vectors, 3D order paths + drop-lines, altitude discs, formation markers at altitude, and `y` `Label3D` readouts (`get_3d_debug_state()`).
- **Tests & windowed verification:** formula smoke **712** checks (+38), runtime smoke **595** checks (+38), `carrier_battle_scenario` **12** checks (+1), alongside damage-control (26), Argus (4), and Hold the Line (6). New windowed GUI harness `tests/battle3d_gui_verification.gd/.tscn` (**8 checks, 6 captures**) captures altitude disc (plus pre-cancel guide), 3D climb, camera orbit/pitch, formation at altitude, and F3 3D overlay, runs binding + squared-stylebox audits, and writes a JSON report. No blueprint/record schema bumps, no strike craft/launch/docking, no balance retune of damage/HP/armor/weapons.

### Added

- **Data-driven engagement similarity transform (`engagement_scale`)**: `data/arenas.json` now carries `engagement_scale` per arena/mode (small modes **k=1**, capital modes under `capital_spawn_rules` **k=10**, tunable 8-12) and a 3D-ready `half_y` (default **0** = planar slab). At battle-config resolution, `RosterStore.arena_for_records()` resolves capital layouts for hulls over the length threshold and scales arena half extents/spawn separations, while `BattleScreen._apply_arena_bounds()` pushes `RosterStore.build_engagement_scaled_combat_config()` through the combat config before spawning. It scales simulation extents/grid/arrival, obstacle positions/radii, scenario spawns, steering acceleration/arrival/slowdown/neighbor radius/separation padding/obstacle lookahead+margin, formation spacing/clearance, pursuit/acquisition/sensor radii, ship max speed/accel, weapon ranges/projectile speeds, camera distance/far/pan bounds, and debug overlay radii. Turn rates (rad/s), ship geometry, structural ray ranges, damage, fire rates, and RNG stay unscaled. Small modes take the k=1 identity path and remain byte-identical.
- **3D-ready arena schema + data-driven battle camera**: `half_y` is additive on the arena and capital rules (0 this session; ships still clamp `y=0`). `combat.json` gains a `camera` block (`fov`, `near`/`far`, default/min/max distance, pan bounds/margin, zoom steps) consumed by `RtsCamera`; pan bounds expand to the resolved arena and the opening view fits the player's resolved spawns. `ArenaPreview` reads scaled arena extents and renders the slab (planar when `half_y=0`, elevation strip otherwise).
- **Tests**: smoke suite now **674** checks with engagement-scale transform coverage (k=1 identity, every spatial constant, unscaled turn rates/geometry/ray ranges, `half_y` default, carrier thrust, debug vector scale split); runtime suite now **557** checks covering capital-scale battle resolution (base-times-scale stats/camera, spawn viewport projection, planar movement, real missile flight to target, steering arrow lengths, `DeployScreen` resolved preview) and small-mode k=1 regression; `carrier_battle_scenario` now **11** checks including scaled capital staging and the k=1 small-ship control.

- **Pennant-class super-capital carrier hull** (`pennant_carrier`, `data/hulls.json` + `data/hull_templates.json`): 198 x 74 x 25 m twin-flight-pod carrier with an armored sensor prow, widened midbody citadel, port/starboard sealed hangar pods, and a flat transom stern. Measured frame 332 nodes / 687 edges / 125 panels; stock design installs 58 modules, derives 14 sealed compartments, and is fully routed (0 blocked links, 0 offline modules).
- **Generator extension (opt-in, data-driven)**: `max_ring_edge_length` (subdivided cross-section rings and tiled caps/bulkheads), `pods` (secondary sealed shells with their own stations/panels/bulkheads/pylons/loadout), `routing_overrides`, and `loadout_x_overrides`. The four original hulls and both Argus stock designs generate byte-identical frames.
- **New command parts**: `battle_bridge`, `executive_station`, `flight_ops` (all category `bridge`, buildable and player-placeable).
- **Shipyard presentation**: per-hull `presentation` block - the carrier has no dry dock (fixture solver and retraction skipped, D no-ops) and widens the camera fit limits for a ~200 m hull.
- **Arena capital spawn rules**: point-blank capital spawn layouts plus arena half-extent overrides, engaged only when a participating hull exceeds the length threshold.
- **Tests**: carrier checks in `tests/smoke_test.gd` (frame budget, determinism, silhouette, pod sizing, command separation, routing, budget) and a new `tests/carrier_battle_scenario.tscn` (capital spawn separation, focus-fire telemetry, replay determinism) wired into `run.ps1 -Mode test`; `tests/carrier_stock_builder.gd` regenerates the stock design.
- **Pod seam annotations (recorded, not built)**: pods may declare `seams` - bay doors on pod end stations (`sealed`, traffic parallel to the pod axis, for larger craft) and launch-tube positions on a pod flank (`perpendicular`, larger-craft tubes forward-most). They are validated and resolved onto frame nodes inside the generator; no door/tube parts and no launch, docking, or strike-craft behaviour were added.
- **Pod schema hardening**: required/optional pod fields are validated with explicit defaults (station-only pylon indices must exist, a present pylon list must be non-empty, decks/overrides/loadout entries must be well formed, seam stations must exist, bay doors must sit on pod ends, the reserved `hull` shell id is rejected). A malformed pod now stops generation instead of misgenerating.
- **Tests**: loadout contract (present/absent/empty/malformed), skeleton-bare and stock-fitted regressions, centralized/distributed/hybrid flight-ops variants plus shipyard placement in pods and central hull, `_insert_sorted` ordering determinism under the generator's insertion pattern, pod schema and pod seam checks.

### Changed

- **Documentation restructure**: `README.md` slimmed to a concise overview, quick start, essential controls, architecture summary, and links (~89% fewer words); detailed specifications, full input tables, tuning snapshots, and test descriptions moved into `docs/` (`CONTROLS.md`, `ARCHITECTURE.md`, `SHIPYARD.md`, `COMBAT_SYSTEMS.md`, `HULLS_AND_CAPITALS.md`, `ENGAGEMENT_SCALE.md`, `TESTING.md`, `BALANCE_AND_LIMITS.md`).
- **Capital arena scale + carrier thrust adjustment**: the capital spawn layouts are stored at 0.45 of the original formation shape so the k=10 transform stages hulls clear of one another and inside scaled sensor/weapon range at 1v1-4v4; the 198 m hull no longer overhangs the drawn arena. `pennant_carrier` gains a recorded `thrust_multiplier: 7.0` in `data/hulls.json`, raising stock base speed from ~0.21 u/s to ~1.50 u/s (14.97 u/s at k=10), so km-scale transit is playable. No hull HP, armor, weapon, or structural values were retuned. Re-measured capital/small tuning values are recorded in `docs/BALANCE_AND_LIMITS.md`.
- **Generator loadout contract (one rule, no flags)**: `generate_blueprint()` treats a present `loadout` option as the complete module spec - `[]` means zero modules, pods included, and a non-empty list means exactly those modules - while an absent `loadout` resolves the hull template default (base loadout plus pod fittings) through one channel. The pod-always-mounting override is gone, so **Class Skeleton is bare for every hull** (the carrier skeleton now has 0 modules instead of 8 pod fittings) and a **Stock Ship** stays fully fitted. Malformed `loadout` values fail loudly.
- **Stock flight ops is centralized**: the stock carrier's primary `flight_ops` console moved from the pods to the central hull citadel; pods retain a crew pool and two emergency vent hatches. Flight ops remains an ordinary player-placeable part, so distributed (a console per pod) and hybrid (central primary plus one pod backup) builds stay available; doctrine is documented in `docs/HULLS_AND_CAPITALS.md`, not enforced by code. Stock design regenerated: 58 modules, 43 links, 14 compartments, fully routed (0 blocked links, 0 offline modules).

### Fixed

- **Scaled projectile flight reach**: `WeaponBolt.lifetime` used the unscaled 260 m reference distance against engagement-scaled speed, cutting a k=10 missile's flight to 2.5 s / 1950 m when six-sensor missile range is 2201.6 m. Travel reference and minimum-speed floor now scale by `engagement_scale` (passed from `BattleScreen.spawn_weapon_bolt` via `WeaponBolt.setup`), preserving k=1 flight time and reach relative to scaled range.
- **Opening battle camera frames the player's fleet**: the tactical camera opened at `Vector3.ZERO`, projecting capital blue spawns (~z=531 at k=10) below the viewport and leaving 4v4 outer wings past the sides. `RtsCamera.frame_points()` (invoked after `_spawn_fleets()`) centers on the resolved blue spawn centroid and fits distance within NDC margins; tests assert viewport projection rather than only span-at-target.
- **Deploy screen arena preview resolves scale**: `DeployScreen._refresh_all()` passed raw `get_arena()` data to `ArenaPreview` (small layout, no top-level half extents). It now resolves via `RosterStore.arena_for_records()` from both selected fleets' design records (and uses the resolved layout for note counts and launch layout validation).
- **Debug velocity arrows no longer grow by k^2**: `steering_vector_scale` stays unscaled for velocity arrows whose world velocities already scale by k, and a separate `steering_direction_scale = scale * k` multiplies the unit-length steering directions (`separation`, `cohesion`, `alignment`, `avoidance`).
- **Scale-tunable capital tests**: capital camera, speed, and turn-rate expectations in `runtime_smoke` and `carrier_battle_scenario` derive from base values times the arena `engagement_scale` rather than hardcoded k=10 numbers (verified with `engagement_scale` set to 8 and 12).
- **Capital arena half extents reach the simulation**: arena `half_x` / `half_z` overrides were applied to the battle screen's floor, border, and click clamps only. Ships read their bounds from the shared `combat.json` simulation block and clamp themselves every tick, so a hull staged at point-blank snapped back into the default 70 x 55 m box. `BattleScreen._apply_arena_bounds()` now writes the resolved extents into the simulation config before the world is built, which also covers wreckage and formation groups.
- **Trial and scenario battles resolve the capital spawn rules**: `build_legacy_trial_config()` (shipyard Trial, `carrier_battle_scenario`) and `build_scenario_battle_config()` returned the raw arena, so a super-capital hull spawned on the small-hull layout. Both now pass their participating designs through `arena_for_records()` like fleet battles and Test Sortie already did.
- **Per-hull camera limits no longer leak or reset the view**: `ShipyardCamera.apply_overrides()` used to mutate the shared settings, so a carrier's wide limits stayed for every later hull, and it re-ran `configure()`, which reset the preset to `hero`. Overrides are now layered on a stored base each time (an empty block restores it) and only re-apply limits, keeping preset, yaw/pitch/roll, and any active fit.
- **Dry dock preference survives a hull without a dock**: `set_dry_dock_available(false)` cleared `dry_dock_enabled`, so returning to a dock hull left the rig hidden until the user toggled it, and `set_layer_state()` could re-show it on a hull that has none. The preference is now left alone while unavailable, the rig visibility and layer toggle report the effective state, and the dock is rebuilt when a hull that has one comes back.

### Notes

- No strike craft, launch, docking, pilot, or command-authority handoff mechanics, no 3D movement/orders/formations/defense-arc conversion this session (movement stays planar at y=0), no shield-arc count change, and no weapon/hull/HP/armor retune beyond the scale transform + recorded carrier `thrust_multiplier`. No RNG added to sim code. No palette/stylebox changes. Pod seams are recorded dataset only: no door or tube parts and no open/close or launch behaviour.
- Deferred: 3D movement/orders/formations and 6-arc defense conversion (next milestones), structural region-fill tool (Phase C), inner-skin double hull, mass-independent carrier mobility model (thrust_multiplier is a recorded stopgap), carrier weapon-role/standoff balance, bulkhead panel-tag indexing, and data-file formatting churn. The previous cosmetic capital arena border overhang is resolved by the k=10 scaled arena.


## [0.22.0] - 2026-12-30

### Added

- **Thin gameplay loop — Hold the Line**. Main menu **HOLD THE LINE** stages the stock Argus carrier with damage control enabled against three scheduled raider waves (stock Bastion frigates at 0 s / 18 s / 38 s) and a 60 s relief timer.
- **Objective + pressure HUD**: live strip showing scenario title, relief countdown, waves spawned/total, and command link online/lost; wave arrivals are announced in the battle log.
- **Engineering consequence**: the objective requires the flagship's `command_bridge` module to be online. Venting the bridge compartment takes its modules offline and fails the run with `COMMAND LINK LOST`; flagship destruction fails with `FLAGSHIP LOST`; reaching relief wins with `OBJECTIVE HELD`.
- **Data-driven scenario config** in `data/combat.json` → `gameplay_loop.scenarios.hold_the_line` (hold seconds, command module type, wave schedule).
- **Tests**: new `tests/gameplay_loop_scenario.tscn` (6 checks: staging, timed waves, wave log, OBJECTIVE HELD, command-link-loss defeat, byte-identical replay), wired into `run.ps1 -Mode test`.

### Notes

- Inspirations: Empire at War fleet pressure + Kerbal-style vessel-systems consequences; no economy/campaign layer yet.
- Deferred: D2 crew evacuation/deaths, bulkhead patching, carrier/strike craft, balance retune (Argus 2v2 still ~268 s; recommendation recorded in PR #8, not applied).

## [0.21.0] - 2026-12-29

### Added

- **Seal & Vent (D1)**: `vent_hatch` is now functional. `vent_section` adds a sticky `forced_vent_area` to the compartment's external opening (re-applied on every topology re-evaluation), drains pressure via existing vent math, forces the compartment's modules offline through vacuum gating, and makes the zone impassable to crew/DC transit (existing responses reroute or cancel with `access_lost`). Manual vent requires an online `vent_hatch` and is irreversible with a loud log line.
- **`seal_section` / `unseal_section`**: runtime damage-control orders that seal a compartment's intact internal boundaries, removing them from gas exchange links and crew transit, and reopen them again. The command-card `SEAL` control is a toggle that flips to `UNSEAL` on a sealed section and reopens it with a log line. Breached boundaries cannot be door-sealed (patching deferred).
- **Automatic DC vent**: fires only with an online `vent_hatch`, an online coordinator, and no crew response pool in the zone. Withheld attempts log one throttled line per compartment/reason (crew pool present, offline hatch, offline coordinator).
- **Data/config**: `data/combat.json` `damage_control_sim.seal_vent` block and `pressure.forced_vent_area` (0.22 m2); `data/components.json` `vent_hatch.behavior = "emergency_vent_hatch"`.
- **Command card**: SEAL/UNSEAL toggle and VENT controls for the selected ship's at-risk compartment.
- **Tests**: smoke suite now 599 checks, runtime suite 521 checks, damage-control scenario 26 checks (forced-vent math + topology re-apply, seal gas/transit block + unseal restore, vacuum impassability + module offline, hardware gating, auto-vent gating + withheld-reason feedback, no-RNG determinism); new windowed `tests/seal_vent_gui_verification.tscn` (12 checks, 4 captures: vent plume, sealed, unsealed toggle, squared-theme audit).
- **Docs**: README Seal & Vent section, Known Limits note, updated Tests/Architecture references.

### Deferred

- Crew deaths, evacuation race, and per-zone crew pools (D2).
- Bulkhead patching for breached boundaries.
- Balance retune: Argus 2v2 still measures ~268 s (target 180-240 s); recommendations recorded, nothing applied.

## [0.20.0] - 2026-12-28

### Added

- **Capital / carrier-ready hull `argus_dreadnought`.** A fourth hull class (~4-5x Leviathan footprint, 20 x 6 x 40 m, 60 base crew / 220 bunks, 4500 hull HP) in `data/hulls.json` with its graph budget (`hull_budgets.argus_dreadnought`: 151 nodes, 359 edges, 40 module slots, 9000 t, 66000 cr) and legacy default frame. Carrier readiness is layout only: no strike craft, launch mechanics, pilot AI, or dogfighting.
- **Volumetric Argus template** in `data/hull_templates.json` deriving six sealed compartments: bow armour section, command bridge, machinery bay, a **700 m3 hangar bay**, an aft fuel/antimatter section, and two unpressurised sections. The hangar holds the pilot pool (`crew_quarters`) and emergency vent hardware (`vent_hatch`) and contains no reactors.
- **Optional template fields** (existing hulls byte-identical): `sealed_bulkheads` (transverse pressure bulkheads at bulkhead stations - the previous generator emitted no bulkhead panels, so every hull derived a single compartment), `outer_girder` / `brace_girder` / `outer_material` / `brace_material`, and `preferred_x_overrides` (per component/category station preference so the hangar can be steered into its own section at generation time instead of post-hoc module surgery).
- **`vent_hatch` component** (utility, no ports, no stats) as the emergency-vent placement seam, plus `data/shipbuilding.json` exposure/subsystem routing for it.
- **Two Argus stock designs** in `data/designs_stock.json` - `stock_argus_carrier` (hangar-focused, minimal weapons) and `stock_argus_siege` (heavy weapons, extra crew quarters) - both validated, fully routed (no blocked links, no offline modules), inside budget, and selectable in Deploy and Test Sortie. `tests/argus_stock_builder.gd` regenerates them re-runnably.
- **Capital verification harnesses.** `tests/argus_battle_scenario.gd/.tscn` resolves a 2v2 Argus engagement headlessly and proves replay determinism (now part of `.\run.ps1 -Mode test`, along with the damage-control scenario); `tests/argus_gui_verification.gd/.tscn` captures the Argus shipyard, battle, and F3 pressure view plus a squared-theme audit.

### Changed

- `HullTemplateGenerator` validates and consumes the new optional fields, keeps its three existing templates byte-identical, and adds sealed-bulkhead panels plus override-aware placement.
- `RosterStore.get_test_sortie_enemy_options()` now lists **every** stock design instead of one per hull class, so a class can offer more than one role (the Argus carrier and siege builds both appear).
- Test expectations updated for the fourth hull, the 32nd component, and five stock designs; the pre-existing stock-stat regression guard still pins the three original designs byte-for-byte.

### Deferred

- No strike craft, fighters, bombers, launch mechanics, pilot AI, or dogfighting. `vent_hatch` is a placement seam with no mechanic behind it: there is no deliberate seal/vent damage-control action and no evacuate-before-vent crew race, so the milestone's "seal/vent mechanics working" acceptance is only met by the natural pressure model (compartments seal and vent through breaches), not by a command.
- The windowed `argus_gui_verification` harness was authored but not executed in this session (no display available); it refuses to run headless by design.
- Balance tuning beyond the first measurement is deferred: the hull is very slow (~1.5 u/s) and resolves a 2v2 at 268 s.

### Tests

- `tests/smoke_test.gd`: **596** checks (+19) covering the hull record and budget, template generation inside budget, the six sealed compartments with a hangar holding a crew pool and vent hardware and no reactors, the absence of any strike-craft/launch/pilot component, and both stock designs (validation, full routing, budget, hangar).
- `tests/runtime_smoke.gd`: **520** checks (+10) covering the fourth hull, the 32nd component, the four-hull template table with optional fields, and every stock design in the Test Sortie enemy list.
- `tests/argus_battle_scenario.tscn`: **4** checks, 0 failed - the 2v2 Argus engagement resolves at 268.03 s with a byte-identical replay (16 compartment breaches, 1 explosive decompression).
- `.\run.ps1 -Mode test` green (**596** formula + **520** runtime + **15** damage-control + **4** Argus battle).

## [0.19.0] - 2026-12-28

### Added

- **Damage-control simulation (opt-in).** `data/combat.json` → `damage_control_sim` (disabled by default) turns on a deterministic, fixed-tick damage-control layer: localized fuel releases, compartment oxygen/fuel/heat/fire state, a powered incident queue, physical fuel isolation valves, and crew response with procedure standardization. Stock battles are unchanged while the flag is off; a sandbox battle can enable it through a `combat_overrides` block in the battle configuration (`BattleScreen` merges overrides into its copied combat config, never into the catalog). Model reference: `docs/DAMAGE_CONTROL.md`.
- **Localized fuel releases with single-book accounting.** Tank and line releases resolve to a compartment or to exterior vacuum (`FuelSystem._account_release`). Supply loss (`total_lost`) is booked once, then tracked as `retained_in_compartments`, `vented_outside`, `burned_in_fire`, or `purged_in_branch`, so `total_lost = retained + vented + burned + purged` always holds and no release is counted twice. A fuel-only release outside the hull cannot sustain a fire.
- **Compartment oxygen and fire.** Compartments carry `oxygen_fraction` (habitable spaces seeded at 0.21, inert spaces at 0.0 — a pressurized inert space is not a pressurized habitable one), `released_fuel`, `heat`, and `fire_active`. Ignition requires fuel, available oxidizer, pressure, and an explicit ignition event; decompression stays a separate event. Fire consumes fuel and oxygen, produces heat, and applies heat damage through the existing structural/module damage functions (`StructuralCombat.apply_fire_heat_loads`, `cause: fire_heat`) with bounded per-tick damage batches. Intact bulkheads contain fire; only breached openings move fuel, oxygen, or heat.
- **Topology-safe compartment contents.** `CompartmentSystem._preserve_contents_on_topology_change()` distributes contents by cell overlap on a split, recombines them on a merge, and vents the contents of cells that leave the hull instead of dropping them. Oxygen and fire are not reinitialized when a compartment id changes.
- **Physical fuel-branch topology (`FuelBranchGraph`).** `scripts/combat/fuel_branch_graph.gd` derives shared pipework from live fuel-link paths: cells used by more than one feed are shared, and a run of at least `shared_trunk_min_cells` cells is a shared trunk — a single point of failure for every feed in that run. `redundancy_summary()` reports `shared` / `independent` feed redundancy and the trunk list.
- **Physical isolation valves.** A valve now sits on a routing cell instead of on a whole link: closing a valve on a private run starves only that feed, closing one on a shared trunk starves every feed that crosses it, and `representative_cell_for_link()` prefers private runs so "cut this feed" picks the local branch valve. Reopening restores an intact branch and never repairs a rupture. Manual actions are exposed as `ShipController.request_fuel_isolation()` / `request_fuel_purge()`.
- **CO2 purge of an isolated branch.** `DamageControlSystem.purge_branch()` implements the allowed v1 inerting case: it requires an already isolated branch, marks it purged, removes the released fuel from the affected compartment (extinguishing a fire there), and leaves the branch carrying no usable fuel while purged. It never repairs a rupture.
- **Routing that respects isolation.** `ResourceNetwork.auto_route_missing()` accepts `forbidden_cells` (a route crossing an isolated cell is rejected) and `skip_consumers` (a feed cut on purpose is never re-routed elsewhere). `ShipController._schedule_reroute()` no longer schedules recovery for isolation-blocked links, and `StructuralCombat.refresh_live_state()` no longer treats an isolation-blocked link as a structural rupture. The live network remains the single source of truth for whether an engine has fuel.
- **Crew response with observable standardization.** Teams (damage control, bridge, crew quarters) have a home zone, a procedure profile, and reachability that follows compartment adjacency and is broken by a destroyed bulkhead. The response queue uses a fixed documented priority (`fire` → `fuel_release` → `link_rupture`) with bounded concurrent jobs. A remote team with a matching profile starts promptly; a mismatched profile adds `mismatch_setup_seconds` (2 s) of setup; a team in its home zone pays no unfamiliarity penalty. Standardization never adds crew, bypasses destroyed access, or outruns a local crew on its own equipment.
- **F3 observability.** The tactical overlay now shows compartment oxygen, released fuel, active fire, isolation valve state (`OPEN` / `ISOLATED` / `PURGED`, with `TRUNK` marking shared pipework), the current response job, and the feed redundancy mode. Causal transitions are logged instead of every tick, e.g. `Hangar fire — Hangar fuel branch isolated (shared trunk) — engines remain online through stbd.`
- **Repeatable scenario harness.** `tests/damage_control_scenario.gd/.tscn` and `tests/damage_control_fixture.gd` provide matched carrier-like fixtures (fuel bay / hangar / engineering) with the same scripted hangar incident: a shared-route run (both feeds cross the section, ship drifts with hull intact) and an independent-route run (bypass spine, thrust preserved), plus the crew standardization comparison and a deterministic repeat check. The windowed mode opens a sandbox battle with the simulation enabled and the incident running.
- **Design-time fuel-feed redundancy (shipyard).** `FuelRouteTopology` (`scripts/shipbuilding/fuel_route_topology.gd`) is now the single owner of the shared-trunk definition and is used by both the shipyard and the battle simulation, so yard advice can never disagree with battle isolation. The LIVE PERFORMANCE panel gained a **Fuel Feed Redundancy** row (`independent (2 feeds)` / `shared (1 trunk)` / `no engine feed`), and `ShipCalculator` exposes `stats.fuel_feed_redundancy` plus a build warning (*"Engine feeds share 1 fuel trunk: a single rupture disables every engine."*) for designs with several engines on one trunk.
- **New interior audit rule `shared_fuel_trunk`.** The audit reports every pair of engine feeds that physically share routing (naming both engines and the shared length in meters), renders a linked-bracket marker on the shared run, and maps to a work order with a **REROUTE FEED** primary action and **RELOCATE MODULE** alternate. The rule also drives the new marker-filter chip (the persisted audit-rule filter set is now normalized against the live shipbuilding config instead of a stale hardcoded list). The finding is real, not cosmetic: the stock **Kestrel**'s two ion drives share 2.5 m of fuel routing (one rupture disables both), the stock **Bastion**'s feeds are independent, and the stock **Leviathan** has two of three drives sharing 3.0 m.
- **Explicit response teams.** Teams are now formed only by components listed in `damage_control_sim.teams.team_component_ids` that also have a procedure profile: `damage_control` (fire, 2 crew), `command_bridge` (command, 2 crew), and `crew_quarters` (general, 12 berthed crew). A module's `crew` cost is manpower to operate it, not a damage-control team — a reactor with four crew no longer fields a firefighting team. Team size is the component's `crew`, falling back to `crew_capacity`.
- **Travel, setup, and work are now a real response clock.** A job runs travel → setup → work. Travel is compartment hops through intact bulkheads × `travel_seconds_per_hop`; setup is procedure unfamiliarity (0 s local or matching profile, 2 s mismatched); work scales with the profile multiplier, with a local crew slightly quicker on its own gear (0.9 vs 1.0). The team that can start work soonest wins the incident, so a local crew beats a remote specialist and a standardized backup beats a mismatched one. A destroyed bulkhead is never crossed, and one surviving skin of a double bulkhead still keeps the route open.
- **Crew readiness.** Working an incident drops a team's readiness by 0.35; readiness recovers at 0.08/s with no randomness. A team below the 0.75 threshold sets up and works more slowly (×1.5 / ×1.35). Destroying a team's module makes it unavailable and re-assigns its incident.
- **Capacity scales with coordinators.** Response capacity is `online coordinators × response.max_concurrent_jobs`, so two powered damage-control modules work two incidents at once instead of sharing one global slot.
- **Failure handling for lost access.** If the route to an incident is cut while a crew is en route, the job is cancelled (`response_job_cancelled`, reason `access_lost`), the team is released, and the incident is re-queued instead of being silently lost.
- **Damage-control readiness readout.** `DamageControlSystem.readiness_snapshot()` exposes teams, capacity, active/pending jobs, and response history (jobs handled, local vs. reassigned, average setup and travel, profile-match rate). The battle command card shows a `DC:` summary line and the F3 overlay shows each job's phase.

### Changed

- `data/combat.json` gained the `damage_control_sim` block with oxygen, fire, isolation, response, and teams sections (including team/coordinator component lists, travel speed, and the readiness block). Every value is documented in `docs/DAMAGE_CONTROL.md`.
- `CompartmentSystem` carries the cell-index (`comp_of`) needed to map a routing cell to a compartment and preserves compartment contents across topology changes.
- `FuelSystem` release bookkeeping moved to a single `_account_release()` path; the existing fuel snapshot exposes the new retained/vented/burned/purged counters.
- `StructuralCombat` gained `apply_fire_heat_loads()`, a `fire_heat` damage cause, isolation-aware rupture detection, and `branch_isolated` / `branch_reopened` system-transition causes.
- `ShipController` runs the damage-control tick, applies fire heat through the existing damage functions, refreshes the live network after a valve change, emits the causal isolation line, and exposes manual isolation/purge actions.

### Deferred

- Detailed chemistry and detonation, fire spread through breached bulkheads, cross-ship crew transfer, a full crew UI, ship-wide fire-resistance stats, and design-time crew team/kit authoring remain out of scope for this pass.

### Tests

- `tests/smoke_test.gd`: **577** checks (+24) covering ignition gating, vacuum venting and single-book fuel accounting, split/merge content preservation, shared-trunk versus private-run isolation, alternate-route survival, reopen-versus-rupture semantics, CO2 purge rules, reroute-respects-isolation, procedure compatibility with travel, team formation rules, coordinator-scaled capacity, readiness fatigue and recovery, access-loss cancellation and re-queue, access blocking, serialization purity, deterministic repeats, and the design-time redundancy contract (audit rule, work order, stat, validation warning, design/runtime topology agreement, stock-layout reality).
- `tests/damage_control_scenario.tscn`: **15** checks, 0 failed — shared-route drift, independent-route thrust preservation, redundancy classification, crew standardization timing (compatible backup vs. unfamiliar backup vs. local crew), F3 overlay exposure, shipyard stat/audit agreement, and deterministic replay.
- `.\run.ps1 -Mode test` green (**577** formula + **510** runtime).

## [0.18.0] - 2026-12-23

### Added

- Standard CAD navigation + corner view triad: `ViewTriad` (`scripts/ui/view_triad.gd`) draws a palette-token, squared-corner widget from primitive 2D projections of the live camera basis (no second 3D viewport). Clicking projected `TOP` / `SIDE` / `FRONT` face chips triggers the existing orthographic presets, dragging the ring rolls `ShipyardCamera` around its look axis (geometry/color/sensitivity from `dry_dock.json` → `triad`), and double-clicking resets HERO with zero roll. `ShipyardCamera` keeps roll in its orbit state (`roll_sensitivity` added to camera config). MMB drag orbits, Shift+MMB pans, wheel zooms, RMB drag stays the alternate orbit, and Shift+drag / Alt+left drag remain documented pan aliases; RMB+wheel placement depth and `[` / `]` depth stepping are preserved. `Q` / `E` roll is removed (`E` still toggles explode). Existing hotkeys (`1`–`7`, `I`, `F`, `D`, `N`, `P`, `H`, `F3`, `Ctrl+F/Z/Y/D`, `Esc`, delete, rename) remain.
- Data-driven binding audit: `data/shipyard_bindings.json` + `ShipyardBindings` enumerate every shipyard key/mouse/widget input in one table; `validate()` asserts no collisions and smoke/runtime tests verify every action lookup. `ShipyardScreen` key dispatch and `ShipyardEditor` mouse navigation resolve through this table. All existing GUI harnesses whose inputs changed (`components_mode`, `network`, `polish`, etc.) were updated.
- One **layers strip** (`ShipyardEditor` overlay `HudStripPanel`) replaces the scattered toolbar layer toggles as the single home for layer state (hotkeys remain fast paths): Shell (`Solid` / `Ghost` / `Cutaway` / `Hidden`), Silhouette (`H`), Modules, Conduits (`N`), Ports (`P`), Markers (+ per-rule filter chips), Stress, Grid, Dock (`D`). Modules/conduits/ports/silhouette/dock/stress/grid/shell state are presentation-only. Toolbar toggles for network/ports/silhouette/dock were removed; explicit `BUILD` / `COMPONENTS` workspace tabs added.
- Part-granularity **cutaway**: `data/shipbuilding.json` → `cutaway` (`axes`, `default_axis`, `default_depth`, `beyond_mode` hide/ghost, `ghost_alpha`, `ghost_color`); `CutawayState` implements pure plane math and deterministic partition. When Shell = Cutaway, the layers strip shows an X/Y/Z axis selector and 0–1 depth slider across hull bounds; parts whose centroid lies beyond the plane are hidden or ghosted (ghosted parts stay pickable, hidden parts excluded from picking). Visibility partition is O(parts), cached per revision + plane signature, recomputed only on axis/depth/revision change, with one shared cached ghost material and no per-frame material allocation churn. No shader clip planes, CSG, or mesh surgery.
- **Marker filters:** rule-type chips in the Markers row filter 3D audit markers and the work-order list consistently through `WorkspaceState.filter_audit_report()` (counts recomputed for the filtered report); filter state persists with layer state.
- **Workspace persistence:** explicit `BUILD` / `COMPONENTS` workspace tabs; global last-used workspace state stored additively in `RosterStore` `session.json` → `shipyard_view`: active tab, layer visibilities + Shell mode + cutaway axis/depth/mode, camera preset + roll, marker/work-order filters, and left/right panel collapsed states. Missing keys normalize to defaults (`build`, solid shell, all layers on, cutaway X/0.0/ghost, all filters on, open panels). No schema version bump; blueprints v4 and records v3 untouched. Per-design workspace memory deferred.
- **Bulk reroute pre-apply summary:** `BulkReroutePreview` computes all reroutes on ONE pure trial copy (never mutating the source) and derives affected links, still-cross-module link count, and mass/cost deltas from the compiled trial copy. `REROUTE AUTO CONDUITS` opens a `ModalDialog` pre-apply summary: `N links re-routed · M still cross modules · mass +X t · cost +Y cr` plus affected-link list. Apply commits the exact trial links as one undoable composite command (`_command_stack.record`, revision bump, audit re-run, acks go stale naturally); Cancel leaves the blueprint byte-identical. Per-finding `SEPARATE RACEWAY` keeps its 0.16.0 preview.
- New windowed harness `tests/workspace_gui_verification.gd/.tscn` (17 checks, 7 captures, report JSON): view triad, CAD nav + aliases, layers strip, Leviathan cutaway peel, bulk modal apply/undo/cancel, marker filters, reload persistence, hide-vs-ghost picking, Leviathan orbit/cutaway frame times (handler avg ~0.21 ms orbit / ~7.40 ms cutaway at 40 slider steps; scripted frame avg recorded ~47-50 ms like prior harnesses; zero orbit recomputes, 40 depth recomputes), zero-stylebox/rounded audit across visited surfaces, and palette policy green.

### Changed

- `ShipyardEditor` now always builds panel/module/part holders in the visual tree and applies layer presentation through cached state transitions (visibility + shared ghost materials) rather than rebuilding; cutaway partition and ghost state are cached; picking skips hidden holders but keeps cutaway-ghosted parts pickable. `get_layer_state()`, `set_layer_state()`, `get_cutaway_state()`, `set_cutaway_axis/depth/beyond_mode()`, `set_shell_mode()`, marker filter/visibility setters, `preview_reroute_auto_links()`, `apply_reroute_preview()`, and `get_bindings_table()` expose state for tests and persistence.
- `ShipyardScreen` hosts `BUILD` / `COMPONENTS` workspace tabs, collapsible left/right panels (persisted), filtered work-order refresh (consistent with 3D markers), and the bulk reroute modal flow; `_unhandled_key_input` resolves bindings through `ShipyardBindings`.
- `RosterStore._normalize_shipyard_view_prefs()` delegates to `WorkspaceState.normalize_workspace()` (additive keys; legacy explode/xray keys still migrate); added `get_workspace_prefs()`, `set_workspace_prefs()`, `update_workspace_prefs()` while keeping existing explode setters.
- `ShipyardCamera.roll_by`/`set_roll` preserve the current preset name so camera preset + roll can be persisted independently; `set_preset` still resets roll to zero.
- `tests/smoke_test.gd` / `tests/runtime_smoke.gd` extended; existing harness expectations updated for the new layers strip/tabs/bulk modal (network harness updated for layer controls and current stock link count; components harness checks hidden shell visibility and applies the bulk modal).

### Deferred

- CLEAR SPACE highlighting for no-service-access cards and per-design workspace memory remain deferred. No auto-fix, blocking gates, pass/fail score, schema changes, new palette tokens (still 210 tokens / 2 blue exceptions), per-control styleboxes/rounded corners, combat/AI/fuel changes, or RNG were added. Cutaway is part-granularity (centroid partition only).

### Tests

- `tests/smoke_test.gd`: **553** checks (+7) covering binding-table uniqueness/lookup audit and Q/E roll removal, workspace defaults/round-trip/filter consistency, cutaway plane math + partition, and bulk reroute preview purity/determinism/summary-vs-compiled-trial equality.
- `tests/runtime_smoke.gd`: **510** checks (+13) covering triad faces/ring-roll/HERO reset, CAD nav + aliases, RMB+wheel/bracket depth, Q/E roll removal, layers strip pure-view assertions, cutaway cache/hide-vs-ghost picking, marker filter consistency, bulk preview/modal/cancel/apply/undo parity, and workspace persistence round-trip/defaults.
- `tests/workspace_gui_verification.gd/.tscn`: **17 checks, 0 failed, 7 captures**; Leviathan orbit handler avg ~0.21 ms, cutaway-slider handler avg ~7.40 ms (scripted frame avg recorded ~47-50 ms in the harness) with 0 orbit recomputes and 40 depth recomputes; visited-surface audit 0 stylebox overrides / 0 rounded overrides across 990 control visits; theme 145 styleboxes, 0 rounded. `.\run.ps1 -Mode test` green (**553** formula + **510** runtime).

## [0.17.0] - 2026-12-23

### Added

- Direct drag-to-relocate in the shipyard COMPONENTS view (`ShipyardEditor`): pressing an internal module and moving past the data-driven `interior.drag_threshold_px` (~6 px) starts a drag; release under threshold stays normal click-select. Drag ray-picks the nearest compatible host port and feeds the SAME trial-copy `PlacementRuleEngine` evaluation and `_commit_module_relocation` command as guided `RELOCATE`, so identical module + target yields byte-identical blueprint, undo entry, and audit findings. The ghost and snap dots reuse existing valid/warning/invalid placement colors; release on a valid port commits one undoable composite command (module move + link drops/reroutes), release on an invalid/empty target plays the deny cue and restores state, and `Esc` cancels back to the exact pre-drag state. Commit flashes the moved module and newly created links using the 0.16.0 0.16 s flash pattern and fires the rate-limited place/connect cues. Pointer press/motion/release, threshold, scripted drag APIs, and drag state counters are exposed for tests.
- Pure `LinkChangePreview` module (`scripts/shipbuilding/link_change_preview.gd`): cheap link dispositions (`kept` / `dropped` / `reroute-eligible`) derive from existing link records and module port definitions; `evaluate_relocation()` runs full trial-copy route evaluation once per distinct snap signature per revision, returning exactly which links are kept, rerouted, or removed with per-link and total mass/cost deltas, the routed `after_source`, and a compact summary (`N rerouted · M dropped · ±X t`).
- Cursor HUD during drag (`HudPanel` / `DataLabel` / `DataSmallLabel` theme variations, no styleboxes): compact transient label near the pointer showing clearance Δ, max stress before → after, mass/cost Δ, and the link summary from the SAME cached Change Preview data; direction coloring follows compare semantics; disappears on commit/cancel.
- Honest link-change preview in the unified Change Preview card: the Interior section lists exactly which links will be rerouted, removed/dropped, or kept with mass/cost deltas from the per-signature cached route evaluation (fast in-place card updates avoid rebuilding controls on every drag snap). The card signature/diff now includes link-change changes.
- Spatial tradeoff tint during live relocation candidates (drag or guided): girders temporarily tint by stress classification using the F3 stress palette colors without enabling the debug overlay (optional silhouette outline tint); material ledger restores originals on commit/cancel/tool change. No per-snap material allocation churn.
- Data-driven marker shapes in `data/shipbuilding.json` → `interior_audit.marker_shapes`: `conduit_through_module` → pin (danger), `power_fuel_crossing` → linked bracket (warn), `blocked_link` → ring (danger), `module_no_service_access` → ring (accent/amber), all primitive-built (`ArrayMesh` from Cylinder/Box/Torus primitives) with existing palette tokens; `interior_audit.marker_pick_radius` and `interior.drag_threshold_px` added. No new palette tokens (still 210, 2 blue exceptions).
- Clickable audit markers: markers take precedence over part picking within the data-driven pick radius in COMPONENTS Select; clicking selects the offending part, scrolls/focuses its work-order card, sets the footer hover readout pattern, and reuses the 0.16.0 card-hover pulse on offender + related objects; empty-space click clears selection/focus/pulse.
- New windowed harness `tests/drag_gui_verification.gd/.tscn` (15 checks, 8 captures): captures drag ghost + cursor HUD, link-change preview, commit flash, marker shapes across pin/linked-bracket/ring (Kestrel/Bastion/blocked fixtures), click-to-card, and stress tint; records Leviathan drag frame time and handler timings (same-snap avg ~0.14 ms; cached snap-change avg ~1.07 ms / max ~1.26 ms; frame avg recorded ~50 ms in the scripted harness); audits zero stylebox/rounded overrides across 1000 control visits; writes `.userdata/captures/drag_gui_report.json`.

### Changed

- `ShipyardEditor` extends the 0.16.0 revision preview cache scheme with snap-signature keys and relocation link caches: `get_relocation_link_changes()`, `get_candidate_link_changes()`, `get_link_change_preview()`, `get_audit_marker_entries()`, `get_drag_hud_state()`, `get_drag_stats()`, `get_stress_tint_state()`, `begin_module_drag()`, `update_module_drag()`, `finish_module_drag()`, `commit_module_drag()`, `cancel_module_drag()`, `activate_audit_marker()`. Pointer motion within a snap does ghost transform + cached port pick only (zero compile/audit/route, asserted via counters); candidate evaluation and preview/link route caches invalidate on revision change. Drag candidate UI updates are deferred to idle during drag while editor preview/HUD/tint stay synchronous. Port picking uses a prebuilt per-drag screen/id/hit cache, preview ghost materials reuse cached materials, and stress tint uses a persistent material ledger.
- `ChangePreview` accepts `options.link_changes`, adds `link_changes`/`links`/`link_summary` to previews, attaches `links`/`link_summary` to the Interior section, and includes link summary in `compact_summary`. `InteriorAudit` adds `marker_shapes()`, `marker_spec()`, `marker_shape()`, and `marker_pick_radius()`.
- `ShipyardScreen` connects `audit_marker_clicked` to focused/scrollable work-order cards, updates Change Preview rows/links in place for same-structure previews, shows per-link change rows in the Interior section, and clears marker focus/pulse on empty click.
- Guided relocation and drag share the same trial-copy relocation parameters/commit path; relocation preview now includes link drops/reroutes via the cached link-change route evaluation (instead of the prior module-only trial copy). Temporary stress tint is cleared on commit/cancel/tool/view changes and survives in-place visual refreshes.
- `tests/smoke_test.gd` remains palette-policy green with no hardcoded script colors; `tests/workorders_gui_verification` continues to pass unchanged; `tests/components_mode_gui_verification` picks a module point outside the marker pick radius to reflect marker precedence.

### Deferred

- Still deferred: CLEAR SPACE highlighting for no-service-access cards, navigation triad/standard CAD navigation changes, cutaway slider, layers strip, marker filters, and bulk-reroute preview summaries. No auto-fix button, blocking gates, pass/fail score, schema changes, new keys, combat-path changes, RNG, or per-control styleboxes/rounded corners were added.

### Tests

- `tests/smoke_test.gd`: **546** checks (+4) covering marker-shape mapping across all four rules with palette colors and drag/pick radii, cheap kept/reroute-eligible/manual-dropped link dispositions on a hand-built graph, pure trial-copy relocation route evaluation with link mass/cost deltas and exact kept/rerouted/removed entries, and unified Change Preview Interior link list/summary exposure.
- `tests/runtime_smoke.gd`: **497** checks (+13) covering pointer press/threshold/scripted drag input, drag preview purity + zero pointer-move compile/audit/route counters, snap-signature cache hit/miss/invalidation, Esc restore and invalid-release deny without state change, valid/guided commit parity (byte-identical blueprint/undo/audit), module+link undo/redo, ack staleness on moved modules, stress-tint lifecycle for drag and guided relocation, marker shapes/click-to-card/hover/empty clear, and cache invalidation across revisions.
- `tests/drag_gui_verification.gd/.tscn`: **15 checks, 0 failed, 8 captures** under `Godot_v4.7.2-stable_win64.exe`; Leviathan drag handler avg ~0.14 ms same-snap / ~1.07 ms cached snap-change (max ~1.26 ms), frame avg recorded ~49.7 ms; visited-surface audit: 0 stylebox overrides / 0 rounded overrides across 1000 control visits; theme 145 styleboxes, 0 rounded. `run.ps1 -Mode test` green (**546** formula + **497** runtime).


## [0.16.0] - 2026-12-22

### Added

- Pure work-order builder/planner (`scripts/shipbuilding/interior_work_orders.gd`): maps every `InteriorAudit` finding to one compact card (`key`, severity, rule-table title, rendered why, primary/alternate actions, labels, embedded finding). Rule presentation and action choices live in `data/shipbuilding.json` → `interior_audit.work_order_rules`: `conduit_through_module` → `REROUTE` + `RELOCATE MODULE`; `power_fuel_crossing` → `SEPARATE RACEWAY`; `blocked_link` → `REROUTE`; `module_no_service_access` → `LOCATE`. Deterministic action plans run on trial copies: `reroute_link` and `separate_raceway` re-route one link/one conflicting link through `ResourceNetwork.route_between_ports()` and verify the finding disappears before offering the fix; `relocate_module` returns a guided plan; `locate` never mutates.
- Unified Change Preview model (`scripts/shipbuilding/change_preview.gd`): pure `build(before_state, after_state, action, options)` + `sections_for_action(action)` visibility map (`locate` → none; `add_node` → performance+structure; `add_edge`/`add_panel`/`add_module`/`relocate_module`/`reroute_link`/`separate_raceway` → performance+structure+interior). Returns compare-semantics direction verdicts, mass/cost/power/delta-v/DPS/crew rows, and gauge metadata for max stress ratio, overstressed edges, balance offset, torque, clearance errors/warnings, plus the interior verdict and compact card summary.
- Right-panel `INTERIOR WORK ORDERS` queue and acknowledged group: cards show severity badge, title, why, per-fix preview summary (`Clearance Δ / Stress Δ / Mass Δ / Cost Δ`), rule-table action buttons, and `ACKNOWLEDGE`; acknowledged cards collapse into `ACKNOWLEDGED (N)` with one-click `RESTORE`. Hovering a card pulses the offending and related objects in 3D (link + penetrated module) when applicable and drives the unified preview; markers remain uniform octahedrons.
- Acknowledgment persistence: additive normalized `acknowledged_findings` array on schema v3 design records (`RosterStore.normalize_design_record()`, missing = empty, sorted unique, no version bump; blueprints v4 untouched). `RosterStore.acknowledge_finding()`, `restore_acknowledged_finding()`, `prune_acknowledged_findings()`, `get_acknowledged_findings()`, `get_design_work_orders()`. Keys are deterministic `{rule_id}:{primary_part_token}` (shared-channel findings include `power_id|fuel_id` so keys stay unique); stale keys whose parts were removed or re-keyed disappear on re-audit and are pruned on save. `RosterStore.evaluate_blueprint()` now includes work-order summary; fleet validation adds open interior work orders as advisory warnings and carries open/acknowledged counts on slot states/summaries; fleet roster and Deploy summaries display `Interior work orders: N open · M acknowledged`.
- Unified Change Preview card replaces the old separate placement-preview panel and `CLEARANCE ↔ RIGIDITY` text block (old blocks removed). Structure/Interior rows use flat `ProgressBar` gauges with new theme type variations `GaugeGood` / `GaugeWarn` / `GaugeDanger` / `GaugeNeutral`, direction-aware green/red, and exact numbers in monospace `StatusGoodLabel` / `StatusDangerLabel` / `DataSmallLabel` variations (no stylebox overrides, no rounded corners, no new palette tokens). Theme regenerated with the four gauge variations.
- Revision-cached previews (`ShipyardEditor`): compiled before-state (`BlueprintCompiler` stats + `InteriorAudit`) cached per document revision and cleared only when the revision changes or a new design loads; candidate previews cached by revision + candidate signature; work-order previews cached by revision + key + action. Preview trial copies deliberately omit `auto_route_missing()` — route evaluation is deferred to Apply (work-order card previews evaluate their one route once per revision, never per hover). `get_preview_cache_stats()` exposes revision/build/hit/entry counters for tests and harness metrics.
- New windowed harness `tests/workorders_gui_verification.gd/.tscn` (19 checks, 5 captures): work-order cards per rule kind, per-fix preview deltas, hover pulse on offending+related objects, unified gauges, RELOCATE alternate guided mode, apply/undo, acknowledge→save→reload→restore, Leviathan hover handler timing + frame time (handler avg ~0.26 ms; frame avg recorded), and zero-stylebox/rounded-corner audit of every visited surface.

### Changed

- `InteriorAudit` findings carry additive `related_name`, `resource`, `shared_cells`, and `block_reason` fields for rule-table why templates and card wording; rules/severity/positions unchanged.
- `ShipyardEditor` adds `get_before_state()`, `get_change_preview_for_candidate()`, `get_work_order_preview()`, `apply_work_order_fix()`, `focus_work_order()`, `begin_work_order_relocate()`, `get_active_work_order_keys()`, `set_work_order_hover()`, `clear_work_order_hover()`, and `get_work_order_pulse_state()`. Work-order apply mutates only the target link path, records one undo step, re-runs the audit, and normalizes route paths to stored blueprint arrays. `reroute_auto_links()` also normalizes paths.
- Route line application throughout work-order planning/apply normalizes route points to `[x, y, z]` arrays so compiled trial copies and snapshots stay canonical.
- Update loop pulse is deterministic (`sin` phase over `_process` delta); pulse materials restore cleanly before subsystem highlights and survive visual refreshes.
- Existing `components_mode_gui_verification` updated for work-order cards/unified preview (20 checks, 6 captures); `test_loop_gui_verification` updated to the unified preview field names.

### Deferred

- No CLEAR SPACE highlight on no-service-access cards, no drag-to-move internal modules, no navigation triad/standard nav changes, no cutaway slider, no layers strip, and no bulk-reroute summary (all later sessions). No auto-fix button, no rigidity/clearance placement gates, no pass/fail score, no combat-path changes, no save-format version bump for blueprints, and no per-control styleboxes.

### Tests

- `tests/smoke_test.gd`: **542** checks (+7) covering rule-table coverage/labeled actions, unique deterministic work-order keys, acknowledgment grouping/uniqueness/staleness on part removal, trial-copy plan purity, unified section visibility by action type, performance rows/flat-gauge model/direction verdicts, and additive `acknowledged_findings` normalization (v3 records, v4 blueprints).
- `tests/runtime_smoke.gd`: **484** checks (+11 over the 473 prior, with unified preview updates) covering unified Change Preview rows/gauges, work-order preview read-only behavior, apply→audit→undo, acknowledgment save/load/restore, before-state cache reuse and revision invalidation, stale keys, fleet validation/summary open-vs-acknowledged counts, and fleet roster/Deploy summary text.
- `tests/workorders_gui_verification.gd/.tscn`: **19 checks, 0 failed, 5 captures** under `Godot_v4.7.2-stable_win64.exe`; Leviathan hover handler avg ~0.26 ms / max ~0.30 ms (frame avg recorded ~50 ms in the scripted harness); visited-surface audit: 0 stylebox overrides and 0 rounded overrides across 1308 control visits; theme 145 styleboxes, 0 rounded.
- `tests/components_mode_gui_verification.gd/.tscn`: **20 checks, 0 failed, 6 captures**; `.\run.ps1 -Mode test` green (**542** formula + **484** runtime).

## [0.15.0] - 2026-12-22

### Added

- Pure `InteriorAudit` module (`scripts/shipbuilding/interior_audit.gd`) shared by the shipyard Components view and tests: deterministic, read-only analysis returning sorted findings `{id, rule, severity, title, message, object_type, object_id, related_type, related_id, position, points}` plus error/warning counts and metrics. Rules: `conduit_through_module` (link path samples inside non-endpoint, non-conduit module OBBs), `power_fuel_crossing` (power and fuel active links sharing one or more raceway grid cells with shared-cell point markers), `blocked_link` (routes rejected by `ResourceNetwork` validation), and `module_no_service_access` (serviceable internal modules with no free face-adjacent grid cell for maintenance clearance).
- `data/shipbuilding.json` `interior` block: audit margins, serviceable category/component lists (`reactor`, `fuel_tank`, `bridge`, `crew`, `damage_control`, `capacitor_bank`), ghost alpha, conduit network scale, marker size, and palette-driven colors (`ghost`, `error`, `warning`, `ok`, `focus`, `clearance`).
- Shipyard COMPONENTS view (`I` or toolbar tab): `ShipyardEditor.VIEW_COMPONENTS` hides shell panels/silhouette, ghosts non-internal modules with a translucent palette material, keeps internal modules solid, forces conduit rendering on, and widens link geometry. Camera enters orthographic `top` framing of the ship alone, adds a Z-axis roll (`ShipyardCamera.roll`, `apply_view_state()`), RMB/MMB orbit on X/Y, Ctrl+RMB/MMB drag roll and `Q`/`E` roll steps. Exterior panels/materials and the prior camera state restore on exit. Internal modules are directly pickable, ghost modules are skipped, and pointer shell explosion is disabled.
- Right-panel `COMPONENTS AUDIT` section lists findings as clickable buttons (selects the offending link/module and moves the camera target to the finding point); depth-ignoring 3D markers are placed in the viewport for each finding and shared-cell point. Audit recomputes on design load and every graph mutation through `ShipyardEditor.audit_changed`.
- Pure `LayoutTradeoff` module (`scripts/shipbuilding/layout_tradeoff.gd`): side-by-side `snapshot()` / `evaluate()` of structural rigidity (`LoadSolver`: max stress ratio, overstressed/marginal edges, balance offset, torque, mass, warnings) and interior clearance (`InteriorAudit`: error/warning counts), returning before/after, numeric deltas, change classes, and verdicts (`tradeoff_clearance_for_rigidity`, `tradeoff_rigidity_for_clearance`, `improves_both`, `worse_both`, `less_rigid`, `cleaner`, `more_rigid`, `dirtier`, `neutral`, `mixed`). Read-only and deterministic.
- Interior module relocation: selecting a module exposes a `RELOCATE` action (`ShipyardEditor.begin_module_relocation()`), entering guided mount mode with the module's component type. Candidates are evaluated against a temporary source without the module (no self-overlap, module budget reuses the slot), ghost-previewed, and committed in place by updating the module's host/host-port/ordinal/normal, dropping its old links, and auto-routing fresh links; selection returns to the moved module and the edit is a single undo step. Cancel returns to Select.
- `CLEARANCE ↔ RIGIDITY` panel in the right sidebar: always shows current rigidity/clearance metrics in COMPONENTS mode and renders a live before→after tradeoff for any hovered placement or relocation candidate (stress ratio, overstressed edges, clearance errors/warnings, verdict). Rigidity never blocks placement or relocation; it is juxtaposed with clearance so less-rigid layouts remain allowed.
- `REROUTE AUTO CONDUITS` button/action (`ShipyardEditor.reroute_auto_links()`): re-routes every non-manual link around non-conduit module footprints and opposite-resource raceways when a clear channel exists (single undo step, reports rerouted/fallback/failed counts; manual links stay hard-wired).
- New windowed harness `tests/components_mode_gui_verification.gd/.tscn` (20 checks, 6 captures): exterior baseline, interior top view with hidden shell/ghosted externals/forced conduits, audit panel and markers, Z roll and X/Y orbit, internal module picking, finding click-to-select, RELOCATE guided mode, self-free candidate evaluation, tradeoff preview/panel, relocation commit + undo, REROUTE AUTO CONDUITS action, and exterior restore.

### Changed

- `ResourceNetwork` auto-routing now treats non-conduit module footprint cells as obstacles (`module_obstacle_cells()`, `routing.module_obstacle_margin` 0.1) and avoids raceway cells already used by the opposite resource type (`opposite_resource_cells()`); routing tries module+resource clear, then module clear, then legacy fallback so connectivity is always preserved. Route results carry `fallback_through_module` / `fallback_shared_channel`. `route_between_ports`, `create_manual_link`, and `auto_route_missing` all use the new tiers.
- Stock designs (`data/designs_stock.json`) were re-routed with the obstacle-aware router. Stock audit findings dropped from Kestrel 10 / Bastion 11 / Leviathan 32 to **4 / 5 / 9** (Kestrel 2 shared-channel errors + 2 service-access warnings; Bastion 2 module penetrations + 3 service-access warnings; Leviathan 8 module penetrations + 1 service-access warning); Bastion and Leviathan now have zero shared power/fuel raceway cells. Longer clear routes changed link mass/cost slightly: stock mass/cost/max-speed baselines updated (Kestrel 389.742 t / 5697 cr / 10.160568, Bastion 1057.956 t / 14347 cr / 7.826410, Leviathan 2127.998 t / 27548 cr / 5.836472); combat constants were not retuned.
- `ShipyardEditor` visuals pass `show_panels`, forced `show_networks`, and `network_scale` to `ShipVisualBuilder` in both build and in-place refresh paths, and apply interior ghosting/audit markers without affecting `ShipCalculator` stats or blueprint serialization. `_fit_camera_to_design()` excludes the dry dock in COMPONENTS mode.
- `ShipyardCamera.get_view_state()` includes `roll`; presets reset roll to zero. `set_view_mode()` saves/restores the exterior camera state and resets panel exposure state when entering COMPONENTS.
- Audit findings remain advisory: no placement blocking and no new save fields. Stock routing findings now reflect unavoidable endpoint/clearance conflicts after obstacle-aware re-routing, and service-access warnings remain advisory.

### Deferred

- No 3D pipe-vs-girder collision solver, no placement-time clearance blocking, no persisted interior view preference per design, and no combat consumption of audit findings. Rigidity remains advisory (no hard stress gate); relocation re-routes links rather than letting the user hand-edit conduit paths, and manual links are never auto-rerouted.

### Tests

- `tests/smoke_test.gd`: **535** checks (+11) covering `interior` config and palette references, audit read-only non-mutation, deterministic sorted findings/severity counts, coverage of all four rules with positioned findings, blocked-link detection on a corrupted route, metrics consistency, obstacle-aware routing avoiding module footprint cells with a clear loop, legacy fallback when the only corridor is blocked, stock Bastion/Leviathan power/fuel cell separation, LayoutTradeoff read-only snapshots/deltas/verdicts, and neutral tradeoff verdicts.
- `tests/runtime_smoke.gd` remains **473** checks; **535** formula + **473** runtime green under `.\run.ps1 -Mode test`.
- `tests/components_mode_gui_verification.gd/.tscn`: **20 checks, 0 failed, 6 captures** under `Godot_v4.7.2-stable_win64.exe`.

## [0.14.0] - 2026-12-21

### Added

- Module OBB ray targets in `StructuralGeometry.build_metrics()`/`cast_ray()`: resolved modules from `ModuleMountSystem.resolve_modules()` join panels/edges as nearest-entry targets with tie order panel → impact-arc match → module → stable ID, and destroyed modules leave the active set. Module hits emit `module_breached`/`module_destroyed` impact events and continue the ray with `structural.integrity.module_integrity.ray_damage_retention`.
- Data-driven module integrity and state (`structural.integrity.module_integrity` in `data/combat.json`): base = component mass × `per_mass_point` × category multiplier (reactor tough, weapon medium, fuel tank fragile; optional per-component `integrity_multiplier` in `data/components.json`), mirroring panel states intact → breached → destroyed at `breach_ratio`/`destroyed_ratio`. `StructuralCombat.apply_module_damage()` records cause-tagged last damage (`weapon_impact` or `pressure_load`) and emits `module_breached`/`module_destroyed` (`category`, `cause`, `state`, `integrity`, `tick`).
- Destroyed-module gating and permanent mount disablement: destroyed modules are excluded from `build_live_snapshot()`/`build_island_design()` stats rebuilds and `evaluate_live()` supply graphs, reactors cascade through the existing 0.12.0 `module_offline` (`supply_lost`) path, and destroyed weapon mounts mark their existing `MountComponent` destroyed/offline (`MountComponent.set_destroyed()`, no reroute restore); detached sections still use the existing `detached` path.
- Pure runtime fuel service (`scripts/combat/fuel_system.gd`): per-tank state `{capacity, amount, integrity, opening_area}` initialized to capacity at spawn; runtime usable fuel is connected non-empty tanks via `evaluate_live()` runtime fuel filtering. Breached tanks vent through the shared 0.13.0 orifice-area function (`PressureSystem.breach_opening_area()`) with `fuel_runtime.tank_conductance` on an active-set-only tick; destroyed tanks dump remaining fuel in one burst; active-set-only emitters feed UX.
- Fuel-link rupture: a ray intersecting a fuel link path cell (`ResourceNetwork.link_path_cells()` + grid cell ray OBB) or structure loss removing a path cell calls `FuelSystem.rupture_link()`, vents `fuel_runtime.line_volume_tonnes`, marks the link blocked through `evaluate_live(..., runtime_blocked_links)`, emits `fuel_link_ruptured` with `ray_impact`/`structure_loss`, and enters the existing 0.12.0 reroute path (damage control may restore after 8 s; manual links stay hard-wired). Engines fed only by the ruptured route go offline via existing `module_offline` events/log/HUD.
- `system_events` adds `module_breached`, `module_destroyed`, `tank_ruptured`, `fuel_link_ruptured`, `fuel_vented` (start/end/burst/link deltas + cumulative totals, never per-tick spam). Wreck handoff snapshots tank amounts and compartment pressures onto `DetachedSection`/`Wreckage` at detach/death and plays a one-time deterministic vent FX burst; wrecks/detached sections never simulate pressure or fuel afterward.
- `ImpactEffects` adds a fourth capped soft-quad MultiMesh bucket `ImpactFuelMist` (orange palette family `fx.fuel.mist`, hash-sampled spread, per-tick cap, TTL/fade) driven by breached-tank emitters, rupture/dump bursts, and wreck snapshots. `data/combat.json` `fuel_runtime` holds conductance, line volume, venting end, breach area bounds, and fuel-mist FX caps; `structural.debug` adds module/tank F3 colors. Six new non-blue palette tokens (`fx.fuel.mist`, `debug.module.intact/breached/destroyed/bar/tank`; palette now 210 tokens, 2 blue exceptions unchanged).
- Telemetry and surfaces: `CombatTelemetry` tracks module kills by category, time-to-first-module-kill, fuel vented/lost, link ruptures, and reroutes-after-rupture (per engagement + global report lines); F3 renders module OBB integrity bars plus tank level readouts (`get_module_debug_state()`); battle HUD adds a runtime `FUEL REMAINING` label while design delta-v labels stay design-time.
- New windowed harness `tests/fuel_gui_verification.gd/.tscn` (5 checks, 5 captures): tank rupture mist, reactor kill cascade, HUD fuel readout, F3 module bars/tank readouts, wreck vent handoff, plus `.userdata/captures/fuel_gui_verification_report.json`.

### Changed

- `ShipController` ticks `FuelSystem` once per fixed simulation tick and re-evaluates `evaluate_live()` only on active-set empty/destroyed/ruptured events or structural mutation batches, rebuilding online stats through `ShipCalculator.calculate_graph()` (installed totals remain design-time). `_resolve_structural_impact()` merges direct module/fuel/link events ahead of live transitions and schedules the existing damage-control reroute for blocked links; `_attempt_reroute()` removes auto runtime-ruptured links from the reroute snapshot while preserving manual links.
- `ResourceNetwork.evaluate_live()` accepts optional `runtime_fuel` (skips empty tanks as suppliers, reports only connected non-empty supplies) and `runtime_blocked_links` (marks runtime-ruptured links blocked) without changing design-time shipyard/fleet calls.
- `PressureSystem.build_pressure_loads()` now includes contained modules as `pressure_load` loads; module destruction from decompression excludes them from live stats and emits `module_destroyed` cause `pressure_load`.
- Runtime-state boundaries documented: runtime module/fuel/pressure/rupture state is never serialized into blueprints v4 or records v3; no new save format, no combat RNG draws, no new `RigidBody3D` spawners; fuel is not consumed by thrust and there is no refueling/resupply.

### Deferred

- No fuel burn from thrust, refueling/resupply, strategic logistics, subsystem-targeting UI, crew model beyond 0.13.0 shock, AI/ROE/order changes, audio, structure/module repair, or hull-HP retune. Wreck/detached-section venting is a one-time snapshot FX only.

### Tests

- `tests/smoke_test.gd`: **524** checks (+9) covering `module_integrity`/`fuel_runtime` config and palette tokens (210), module ray tie order/destroyed exclusion, integrity derivation + component multiplier, stock intact/full-tank/seeded-pressure and non-serialization guards, module breach/destroy events + exclusion from stats/supply graph, tank exponential vent monotonic-to-zero with start/end-only events, destroyed-tank dump burst + fuel-offline, ray link rupture → blocked → engine offline → reroute synergy, and structure-loss rupture cause. Existing 0.12/0.13/impact checks remain green (tie-order/link expectations updated for intentional module/link targeting).
- `tests/runtime_smoke.gd`: **473** checks (+9) covering reactor kill in place → 0.12.0 `supply_lost` cascade + permanently offline mount, tank drain to engine fuel-offline with fuel-mist FX/HUD/telemetry, only-fuel-trunk rupture drift hulk with orders preserved and victory resolution, DC-online fuel-link reroute + reroutes-after-rupture telemetry, F3 module bars/tank readouts, wreck snapshot one-time vent FX, and fx-on/off determinism extended to module/fuel telemetry. Existing 0.12/0.13 scenarios remain green (fixtures/ray paths adapted where direct module/fuel-link hits now add intended side effects; debris draw-call check updated to 4 MultiMesh buckets).
- `tests/focus_fire_probe.gd` reports module kills/fuel vent telemetry, per-keel module/fuel fixture probes (steel and aluminum each 1 module kill + 140.00 t vented/lost), and same-class stock 2v2 timings; `tests/fuel_gui_verification.gd/.tscn`: **5 checks, 0 failed, 5 captures** with `Godot_v4.7.2-stable_win64.exe`. `.\run.ps1 -Mode test` green (**524** formula + **473** runtime).

### Verification

- Focus-fire keel e014 severs unchanged at **21.22 s steel / 13.25 s aluminum**; first offline 10.68 s / 10.62 s with 2 offline + 2/2 reroutes each. Stock 2v2 timing drift recorded: Kestrel **61.32 s**, Bastion **260.38 s**, Leviathan **176.57 s** (0.13: 32.15 / 144.90 / 107.77; modules/fuel/rupture interactions added, no hull-HP retune). Bastion first decompression 14.37 s, 2 explosives; Leviathan 1 explosive at 89.67 s; fuel vented Bastion 120 t, module kills Kestrel/Bastion/Leviathan 10/18/25.
- Deterministic replay/fx-on/off suites green; module OBB/ray tie tests deterministic; runtime fuel integration only iterates active ruptured tanks; stock designs spawn intact/pressurized with design-time totals unchanged.

## [0.13.0] - 2026-12-20

### Added

- Pure compartment derivation (`scripts/combat/compartment_system.gd`) at `StructuralCombat.initialize_state()`: uniform 1.0 m cell graph from hull bounds + active panel OBBs (cap 4096 cells), exterior flood-fill to vacuum, enclosed components grouped into deterministic sorted compartments `A, B, ...`, and pressure seeded from `pressure.pressurized_seeds` module categories (`crew`/`bridge`/`reactor`) at 101.3 kPa with unseeded voids at 0 kPa. Each compartment stores volume, cells, boundary panel IDs/areas, contained module IDs, pressure, and gas mass. Geometry-signature caching skips re-derivation on panel-state-only mutations; topology refresh runs only on structural mutation batches via `finalize_pending_severing()`.
- Pure pressure flow (`scripts/combat/pressure_system.gd`): opening area (`breached = breach_area_fraction * damage_ratio` clamped 0.05–0.6; `destroyed = full panel area`), vent-to-vacuum `p_next = p * exp(-k * A_open / V * dt)`, conservative no-overshoot equalization across breached internal boundaries (`equalization_conductance`), active-set-only per-tick integration with zero per-tick topology rebuild, gas-vented/peak-rate tracking, and deterministic opening emitter queries.
- Analytic explosive decompression classification at topology change (initial drop rate >= `explosive.min_drop_rate_kpa_per_s` AND `A_open/V >= min_area_volume_ratio`), one event per compartment crossing and never per-tick retrigger. Consequences: one-time capped `ShipController.apply_external_impulse()` kick opposite the area-weighted vent normal (delta-v <= `max_impulse_dv` 6.0, vented momentum / ship mass), weighted boundary `pressure_load` damage through the existing `apply_panel_damage`/`apply_edge_damage` functions with stable ID order and `max_cascade_depth` 2 before connectivity, and a timed 4 s crew-shock debuff (accuracy x0.8, turn x0.7). No new RNG draws.
- `system_events` extended with `compartment_breached`, `explosive_decompression`, `venting_started`, `venting_ended` and battle-log lines including `Explosive decompression — compartment B (large shell breach).` CombatTelemetry pressure counters (compartments breached, explosive count, time to first decompression, peak vent rate, gas vented, pressure at kill, pressure_load count/amount) surface in reports and F3 HUD. F3 overlay adds compartment pressure-fill tint (palette gradient), leak-direction arrows at external openings, and opening-area labels. `ImpactEffects` adds a deterministic third MultiMesh vapor bucket (`shaders/vapor_fx.gdshader`) with soft quads along the vent normal, hash-sampled spread, flow-proportional emission capped per tick, and TTL fade.
- `data/combat.json` `pressure` block holds cell size/max cells/bounds margin, seeds/initial pressure, discharge/equalization constants, breach-area bounds, vent end pressure, explosive thresholds, impulse/momentum constants, cascade depth, pressure-load tuning, shock debuff, vapor FX caps, and F3 debug palette tokens. Six new non-blue palette tokens `fx.vapor`, `debug.compartment.low/mid/high/leak/label` (palette now 204 tokens, 2 blue exceptions unchanged).
- New windowed harness `tests/pressure_gui_verification.gd/.tscn` (5 checks, 4 captures): slow-leak vapor plume, blowout plume + kick, F3 pressure view, battle-log/telemetry lines, plus `.userdata/captures/pressure_gui_verification_report.json`.

### Changed

- `StructuralCombat.apply_panel_damage()`/`apply_edge_damage()` record optional `cause` (e.g. `pressure_load`) on last-damage records; structural finalization refreshes pressure topology/classification only on mutation batches and merges pressure events/logs/loads/sever cascade results before connectivity refresh. `ShipController` ticks the active pressure set once per fixed simulation tick, applies pressure consequences/kick/shock, and records pressure snapshots/events; `BattleScreen` emits vapor from active openings per tick and reports pressure telemetry.
- Deck-test leakage false positives fixed by treating cell centers inside panel slabs as excluded solid cells, barrier masks only across opposite plane sides, and a small panel-footprint tolerance for coarse 1 m cells; all three stock volumetric hulls derive one sealed seeded compartment (Kestrel 14 m³, Bastion 67 m³, Leviathan 186 m³).
- Focus-fire probe now prints time-to-first-decompression/explosive-count/pressure telemetry and runs deterministic same-class stock 2v2 trials: Kestrel **32.15 s**, Bastion **144.90 s**, Leviathan **107.77 s** (Bastion first decompression 21.15 s, 2 explosives; steel/aluminum keel severs unchanged at 21.22 s / 13.25 s; no HP retune). README adds the Compartment Pressure & Venting section, `pressure` schema note, architecture tree, limits, tests, and tuning snapshot.
- 0.12.0 replay and impact fx-on/off determinism tests remain green; pressure events/log/telemetry/kick replay byte-identically with no combat RNG consumption and no new save format (pressure/compartments runtime-only, never written to blueprints v4 or records v3).

### Deferred

- No module OBB ray hits, module HP, fuel runtime state, or permanent crew/module decompression injury (deferred to 0.14.0). Crew-shock is a temporary 4 s accuracy/turn debuff only. No new RigidBody3D spawners, no per-tick topology rebuild, no AI/ROE/builder/launch-validation changes, no audio, no hull-HP retune.

### Tests

- `tests/smoke_test.gd`: **515** checks (+9) covering pressure data constants, derivation determinism under blueprint ordering, seeded vs confined 0 kPa double-hull compartments, breach-area scaling (intact/breached/destroyed), exponential decay against the analytic formula, equalization conservation/no-overshoot, small-breach vs blowout classification and one-crossing non-retrigger, double-hull vacuum buffer, and `pressure_load` cause/cascade depth cap; palette guardrail updated to 204 tokens.
- `tests/runtime_smoke.gd`: **464** checks (+10 incl. updated 3-MultiMesh FX budget) covering live seeded compartment derivation, slow breach venting/vapor without explosive classification, blowout log/kick/shock/pressure-load cascade/telemetry, F3 pressure view labels/arrows, byte-identical pressure replay signatures, victory resolution after pressure damage, and a separate vapor MultiMesh draw-call check.
- `tests/pressure_gui_verification.gd/.tscn`: **5 checks, 0 failed, 4 captures** with `Godot_v4.7.2-stable_win64.exe` (`pressure_01_slow_leak_plume.png` through `pressure_04_log_lines.png` + report JSON).
- `tests/focus_fire_probe.gd` reports pressure metrics and same-class stock 2v2 timings; `.\run.ps1 -Mode test` green (515 formula + 464 runtime).

## [0.12.0] - 2026-12-20

### Added

- Pure live resource evaluation `ResourceNetwork.evaluate_live(core_design, links)` returning deterministic sorted `{module_states, link_states, supplies}`: recomputes adjacency from live port positions, reuses the exact blocked-path validator, marks detached endpoints as `orphaned` records excluded from the supply graph, and keeps multi-supply consumers online until every route/supply is gone.
- Online-only aggregation in `ShipCalculator.calculate_graph()`: per-module online states, online-only DPS/weapon range, shield capacity/regen, thrust, accuracy/range/turn/repair utility bonuses, and engine gating requiring both power and fuel routes. Installed totals are preserved as `installed_*` fields, stock designs remain fully routed and byte-equivalent to their pre-cascade baseline, and unrouted graphs emit the non-blocking warning `No powered weapons online.`
- `data/combat.json` `systems` block (`enabled`, `offline_mount_rest_delay: 0.6`, `log_transitions`, `hud.offline_badge`, `fx.flicker_duration: 0.25`, and reroute `enabled/requires_damage_control/delay_seconds: 8.0/respect_manual_links`). New non-blue palette tokens `ship.mount.offline`, `fx.system.flicker`, and `ui.badge.offline` (palette now 198 tokens, 2 documented blue exceptions); `impact_fx.kinds.system_offline` reuses the 0.11.0 descriptor pipeline with one small spark burst.
- `system_events` stream (`module_offline`/`module_online`, `module_id`, `category`, `cause: route_severed|supply_lost|detached|rerouted`, optional `link_id`, `tick`) emitted on structural sever/detach and panel-destroyed-that-carries-a-path batches; grouped battle-log cause lines (`Battery offline: m003, m005 — power trunk l004 severed.`, `Drive offline — fuel route severed.`), HUD offline badge/count, F3 offline-module tint + severed-link blocked color, and `ImpactEffects` offline spark burst + emissive flicker.
- `CombatTelemetry` system counters: offline count, time to first offline, per-module offline duration, reroute attempts/successes, exposed in reports and F3 HUD.
- Stretch Phase B damage-control reroute: a blocked auto link with an online powered `damage_control` module schedules a deterministic tick-based timer (`delay_seconds` 8.0), then runs the existing deterministic `auto_route_missing()` path on the live graph, emits `module_online (cause: rerouted)` + log line, and records attempts/successes. Manual links are hard-wired and never auto-rerouted (design consequence); without damage control route loss is permanent for the battle.
- New windowed harness `tests/systems_gui_verification.gd/.tscn` (5 checks, 3 captures): offline mount slump/HUD badge/grouped log, F3 module/link coloring, and damage-control reroute restore, plus `.userdata/captures/systems_gui_verification_report.json`.

### Changed

- `StructuralCombat.finalize_pending_severing()` now re-evaluates the post-sever core graph via `evaluate_live` and passes the result into `ShipCalculator.calculate_design()`; panel destruction that carries a link path triggers a targeted re-evaluation. Evaluation runs only on structural mutation batches, never per tick.
- `MountComponent` has an `Offline` gate ahead of the FSM: power loss drops target, ceases fire, and slumps toward `rest_yaw_deg` over `offline_mount_rest_delay`; restore re-enters Idle. `DefenseComponent` derives arc capacities from online shields, clamps charge to new maxima, stops regen for offline arcs, and obeys regen delay on restore. Zero online thrust now leaves ships drifting with velocity, orders, and ROE intact.
- Shipyard DPS row is labelled `DPS (online)` and shows installed DPS in parentheses when they differ; placement preview compiles candidate modules through the same auto-routing step as editor commits. No new panels or save-format changes; live online state is runtime-only and never serialized into v4 blueprints or v3 records.
- Focus-fire probe now routes the default hull power network and reports time-to-first-offline/cascade counts: steel **21.22 s** sever / **10.68 s** first offline, aluminum **13.25 s** sever / **10.62 s** first offline, each with 2 offline modules and 2/2 reroutes. Deterministic stock 2v2 trial timings re-measured with cascades: Kestrel **45.75 s**, Bastion **105.75 s**, Leviathan **151.90 s**; hull HP/structural constants were not retuned.
- README adds Live Systems & Cascades, `systems` schema note, updated architecture tree, tuning snapshot, and updated limits; `docs/` untouched except README.

### Tests

- `tests/smoke_test.gd`: **506** checks (+14) covering evaluate_live hand-built graphs (severed edge offline, adjacency recompute, orphaned detached supplier, multi-supply, manual hard-wired), online-only aggregation + installed totals + engine power+fuel requirement + `No powered weapons online.`, stock-stat regression guard, grouped log cause formatting, telemetry system fields, and `systems`/palette counts.
- `tests/runtime_smoke.gd`: **454** checks (+16) covering force-severed conduit edge cascade, mount Offline/slump/drop target, grouped log, online DPS drop, HUD badge, F3 tint/link color, telemetry/FX, engines-out drift, replay + fx-on/off determinism including system_events, damage-control reroute restore, no-DC permanence, and manual-link non-reroute.
- `tests/systems_gui_verification.gd/.tscn`: **5 checks, 0 failed, 3 captures** with `Godot_v4.7.2-stable_win64.exe` (`.userdata/captures/systems_01_offline_slump.png`, `systems_02_f3_links_modules.png`, `systems_03_rerouted_restore.png` + report JSON).
- `tests/focus_fire_probe.gd` reports cascade/offline metrics and single/double hull comparison; `.
un.ps1 -Mode test` green.

### Notes

- Deferred/not done by design: no module HP, critical hits, subsystem-targeting UI, structure repair, fuel burn/consumption, brownouts/priority/analog flow, per-part flow simulation, AI/ROE/order changes, economy, audio, builder tool changes, or new rigid-body spawners; no combat RNG draws added. Detached section live stats remain offline (installed totals retained for island mass).
- Reroute attempts are capped at one per consumer per structural change; A* stays within existing routing bounds. Systems remain deterministic and allocation-free per tick outside active reroute timers.

## [0.11.0] - 2026-12-20

### Added

- Pure structural impact event stream (`resolve_ray_damage().impact_events`): one entry per ray interaction with `kind` (`panel_stopped`, `panel_penetrated`, `panel_breached`, `panel_destroyed`, `edge_hit`, `edge_severed`), `part_id`, `edge_id`, local `point_local` / `normal_local` / `direction_local`, `damage`, `residual_ap`, `weapon_id`, `damage_type`, `material`, and `tick`. `DefenseComponent.resolve_hit()` emits `shield_hit` / `armor_deflect` events without forking the damage pipeline, and `ShipController.apply_damage()` enriches both streams with world-space vectors, ship velocity/angular velocity, part span/thickness, and ship key, exposes them as `impact_events`, and forwards them to `BattleScreen.on_impact_events()`.
- Pure deterministic debris math (`scripts/combat/debris_math.gd`): two-ring radial subdivision into coarse outer chunks (~span/3) and fine caliber-scaled chips (0.02–0.08 m; default `pow(damage, 1/3) * caliber_scale`, optional per-weapon `debris_caliber` on `rail_cannon`), ejecta/spall/deflect directionality, momentum inheritance mirroring `compute_detached_motion()` (`v_ship + omega × r`), FNV/mix hash sampling keyed by `(tick, part_id, spawn_index, salt)` with no combat RNG use, and fixed-tick ballistic damping/TTL/heat-cooling helpers.
- Scene impact FX service (`scripts/combat/impact_effects.gd`, owned by `BattleScreen`): two `MultiMeshInstance3D` nodes (box chunks/chips and velocity-stretched sparks/tracers) sharing one `ShaderMaterial` (`shaders/impact_fx.gdshader`), per-instance palette color plus heat/fade custom data, preallocated ring buffers, oldest-first eviction at `max_instances_global` / `max_instances_per_ship`, manual visible AABB, fixed-tick stepping only inside `_simulation_step`, and pause-safe sim-time integration. No `RigidBody3D` nodes are added.
- Persistent data-driven scorch tint for breached panels in `ShipVisualBuilder` (per-panel material variant, no outer skin), with destroyed panels omitted from active visual builds; the debris burst covers the disappearance.
- Data-driven `impact_fx` block in `data/combat.json`: `enabled`, caps (`2048` global / `320` per ship), per-kind spawn counts (breach 2/6/6, destroy 6/14/12, edge hit 0/3/5, sever 2/8/10, deflect 1 tracer + 6 sparks, plus stopped/penetrated/shield baselines), TTL/speed/cone/damping/spin ranges, caliber scale/clamps, heat-cool time, hash salt, scorch styling, visible AABB, and palette color tokens. New non-blue-dominant palette tokens: `fx.debris.hot`, `fx.debris.steel`, `fx.debris.aluminum`, `fx.debris.titanium`, `fx.debris.composite`, `fx.spark`, `fx.ricochet`, `fx.scorch`.
- `CombatTelemetry` fx counters (`spawned`, `despawned`, `peak_live`, `evictions`, live, `by_kind`) surfaced in the F3 HUD, formatted report, end-of-battle console report, and `tests/focus_fire_probe.gd` output.
- Windowed verification harness `tests/impact_gui_verification.gd` / `.tscn`: 5 checks, 0 failed, 5 captures (`.userdata/captures/impact_01_panel_breach.png` through `impact_05_ricochet.png` covering breach, penetration exit spall, destroy burst, keel sever, and ricochet) plus `.userdata/captures/impact_gui_verification_report.json` with per-scenario fx telemetry, descriptor-math timing, battle log, and fixed-tick/render frame-time stats.

### Changed

- `BattleScreen` creates, configures, and steps the impact FX service alongside `SectionDetacher`; `ShipController` forwards impact events and passes panel states into `ShipVisualBuilder.build()` so breach/destroy visual state updates without changing combat state.
- Telemetry fx sync mutates in place and shares the counters dictionary so the fixed-tick path does not allocate per tick; the fx report is copied only on demand.

### Deferred

- None for this milestone. All prioritized items (1 event schema/forwarding, 2 chunks/chips MultiMesh + integration + caps/TTL + scorch, 3 sparks/ricochet/heat, 4 GUI harness) shipped. Voxels, octree, builder/port/routing/load-solver/validation changes, rigid-body debris, combat audio, screen shake, camera nudge, decals/projectors, subsystem/power cascades, and damage/balance/RNG-stream/blueprint-schema changes were explicitly out of scope.

### Tests

- Formula suite extended from 468 to **492** checks (+24): `impact_fx` data and component caliber override, per-kind spawn counts and TTL/cone/speed/damping data, palette tokens and counts, impact event schema completeness/direction/material/tick/weapon checks for stopped/penetrated/breached/destroyed/edge/sever interactions, `DefenseComponent` shield/deflect events, hash-sampling determinism and sensitivity, descriptor directionality (exit spall along shot axis, ejecta opposing it, one deflection tracer), caliber clamping, momentum inheritance and damping math, and telemetry fx counters.
- Runtime suite extended from 422 to **438** checks (+16): two-MultiMesh draw-call budget, real-hit debris spawning, zero extra `RigidBody3D` nodes, pause freeze of debris motion and heat cooling, fixed-tick stepping, TTL despawn, per-ship cap eviction under sustained focus fire, F3/report fx counters, fx-on/off byte-identical battle log/combat telemetry/victory timing, and real structural loss in the determinism battle.
- Headless regression: **492 formula checks and 438 runtime checks passed** (`.\run.ps1 -Mode test`, exit 0).
- Focus-fire probe reports fx counters for steel (523 spawned, peak 76, 0 evictions) and aluminum (499 spawned, peak 78, 0 evictions) keel runs with the existing sever timings unchanged.
- Windowed GUI regression: **5 checks, 0 failed, 5 captures** with `Godot_v4.7.2-stable_win64.exe`.

### Notes / Boundaries

- Debris is visual-only ballistic MultiMesh geometry with no collision, physics bodies, damage, or gameplay effect; `SectionDetacher` remains the only rigid-body service. FX never consumes `BattleScreen._rng` or mutates combat/structural state.
- The transient shield/hull impact flash is still a simple sphere; directional debris/spall and structured shield/deflect events now carry the physical read.
- Per-hit descriptor math averaged well under the 0.3 ms target for the heaviest configured burst (32 descriptors); performance numbers are recorded in the GUI report rather than asserted as checks to avoid machine-dependent flakiness.
- A human playtest is still required to judge whether the debris field reads well at RTS camera distance.

## [0.10.0] - 2026-12-18

### Added

- Test Sortie as a dedicated 1v1 entry point into the existing battle pipeline. It is reachable from the main menu, the shipyard (current design pre-selected), and each design-library card. The picker selects one saved/stock player design and one stock enemy (`Kestrel`, `Bastion`, or `Leviathan`), plus a passive `Dummy Target` using a stock Bastion with `hold_fire` ROE.
- `RosterStore.build_test_sortie_config()` reuses the existing battle-config shape with `test_sortie: true`, `mode_size: 1`, one ship per side, and the arena's `test_sortie_spawn_layout`. `BattleScreen` reuses spawning, AI, fixed-tick combat, victory detection, log, telemetry, and effects; fleet mode sizes remain 2/3/4 only.
- Parameterized Test Sortie post-battle overlay: Victory/Defeat, losses by design name, one-click `Try Again`, `Edit Design`, existing `Battle Log` toggle, and `Return to Menu`. The last tested player/enemy/arena IDs persist in `session.json`.
- Read-only placement stat preview (`scripts/shipbuilding/stat_change_preview.gd`) consuming the live placement candidate through `BlueprintCompiler.compile_candidate()` and comparing `ShipCalculator` results. Shows Mass, Cost, Power Margin, Delta-v, DPS for weapons, and Crew as `current -> new (delta)` with compare-screen direction-aware coloring and power-margin warning-threshold highlighting. Rejected candidates show no delta; committing refreshes the baseline and clears the preview.
- Procedural tactile build feedback (`scripts/core/ui_sfx.gd`) synthesized with `AudioStreamGenerator` on a dedicated `UI` bus: weight-class placement cues, distinct connect cue, soft deny cue, validation error/clear cues, and quiet hover tick. Per-event rate limiting prevents sound storms; mute and UI-bus volume persist in `session.json`.
- Per-part tactile flashes in `ShipyardEditor`: a 0.16 s amber emissive pulse for committed placement and a green pulse on connected parts/links only. No whole-ship flash, screen shake, camera nudge, or build particles.
- Shared Start From modal (`scripts/ui/starter_template_modal.gd`, `data/starter_templates.json`) with four tabs: Class Skeleton (default), Stock Ship, Your Design, and Empty. Class Skeleton uses `HullTemplateGenerator` with no stock modules; Stock Ship and Your Design reuse `RosterStore.duplicate_design()`; Empty preserves the core-only blueprint path.
- Windowed verification harness `tests/test_loop_gui_verification.gd` / `.tscn`: **35 checks, 0 failed, 18 captures** under `.userdata/captures/test_loop_*.png` plus `.userdata/captures/test_loop_gui_report.json`.

### Changed

- `BattleScreen` post-battle presentation is parameterized for fleet and Test Sortie actions instead of forking the battle screen. `main.gd` routing supports the new Test Sortie screen and preserves the library's original return target through shipyard -> library -> Test Sortie -> Back.
- Shipyard and design-library `NEW DESIGN` now open the Start From modal with Class Skeleton selected by default, reducing the blank-canvas start.
- Main menu exposes Test Sortie and persisted build-SFX mute/volume controls. `RosterStore` persists `last_test_matchup`, build-sound enabled state, and UI-bus volume in the existing `session.json`; design and blueprint formats are unchanged.

### Deferred

- Optional in-editor `vs. Stock` reference panel. The existing design-library Compare overlay remains the supported side-by-side comparison workflow; no placeholder was added.

### Tests

- Formula suite extended from 392 to **467** checks (+75): stat-preview signed deltas and direction verdicts, power-warning crossing, weapon-only DPS row, Test Sortie spawn layout and supported-mode guard, starter-template data contract, last-matchup and UI-sound session round-trip/volume clamping, and existing structural/visual/roster regressions.
- Runtime suite extended from 285 to **412** checks (+127): Test Sortie routes from main menu/shipyard/library, stock-only enemies and passive Dummy Target, launch/victory/defeat, one-click Try Again, Edit Design, Return to Menu, stat preview live/hidden/commit states, tactile event firing and throttling, UI bus setup, starter-template creation for all four tabs, and created-design editability.
- Windowed GUI regression: **35 checks, 0 failed, 18 captures**, including scripted Test Sortie Try Again relaunch in **256 ms** and recorded `UiSfx.sound_fired` telemetry for place, connect, deny, validation, and hover events.
- Headless regression: **467 formula checks and 412 runtime checks passed** (`.\run.ps1 -Mode test`, exit 0).

### Notes / Boundaries

- Only procedural shipyard/UI build audio shipped; there is no combat, environment, or music audio. Audio behavior was verified through signal/rate-limit telemetry because screenshots cannot capture sound.
- No combat mechanics, validation rules, port compatibility, load solver, blueprint/save schema, structural combat, or strategic-layer changes were made. Test Sortie is not a general 1v1 fleet mode; Dummy Target is a passive stock Bastion, not a separate damage model.
- Scripted windowed verification confirms routing and state but not subjective feel. A human playtest remains required before declaring the iteration-loop milestone complete.
- In-editor comparison was deferred; Test Sortie, stat preview, tactile feedback, and starter templates shipped.

## [0.9.0] - 2026-12-17

### Added

- Realistic, meter-dimensioned part catalog in `data/components.json` and `data/shipbuilding.json`: 31 modules (reactors, engines, fuel tanks, shields, weapons, armor, crew quarters, command bridge, utilities, hardpoints, and power/fuel conduits), four girder types, and four panel materials (two buildable, two reserved), for 39 authored parts / 37 buildable. Every part carries explicit `dimensions` in meters, mass, cost, and category data; grid footprints are derived as `ceil(dimensions / grid_unit)` at `grid_unit = 0.5` m.
- Typed port schema (`id`, `type`, meter `position`, `normal`, optional `capacity`) and data-driven port types/compatibility in `data/shipbuilding.json`: `structural`, `power_out`, `power_in`, `fuel_out`, `fuel_in`, `weapon_mount`, and `sensor_mount`. Host ports are resolved for nodes, girder edges, panels, and module hosts.
- Port-type compatibility in `PlacementRuleEngine` with facing/tolerance checks, occupied-port handling, oriented AABB footprint overlap, hull-envelope checks, existing budgets/BFS connectivity, and structured `PORT_TYPE_MISMATCH`, `PORT_OCCUPIED`, and `GEOMETRY_OVERLAP` feedback naming the missing port and destination hint (for example, a pulse laser on a bare keel beam).
- Pure deterministic resource network (`scripts/shipbuilding/resource_network.gd`): adjacent compatible port auto-connect, link records `{id, from_part, from_port, to_part, to_port, resource_type, path, manual}`, A* routing over girder/panel/module conduit-channel cells with lexicographic tie-breaking, 32 m auto-route range, manual source-to-target links, blocked-path detection, and link mass/cost (`0.12 t/m`, `18 cr/m`) included in ship totals.
- Design-time fuel and delta-v: tank `fuel_capacity` in tonnes, engine `isp` and `fuel_burn_rate`, connected usable fuel, thrust-weighted Isp, and `delta_v = Isp_weighted * 9.80665 * ln((dry_mass + usable_fuel) / dry_mass)` exposed by `ShipCalculator`, the shipyard LIVE PERFORMANCE panel, and fleet roster/deploy summaries.
- Resource validation warnings for unconnected consumers, suppliers with no consumers, links blocked by later structure edits, engines with no fuel tank, and missing fuel routes; aggregate power deficit remains the existing blocking error.
- Shipyard network readability: `NETWORK [N]` toggle for yellow power and orange fuel conduits (blocked links in the blocked color), `PORTS [P]` overlay and hover/selection port markers with type/capacity/host/face readout, and a `Link Ports` tool for manual routed links. Parts render at authored meter dimensions through the shared builder.
- Blueprint v4 serialization with canonical sorted `links`, validation of link endpoints/paths/resource types, and v1-v3 migration into v4 (v1 slot migration and earlier graph payloads receive an empty link list when none exist). Design records remain schema v3 with a nested v4 blueprint.
- Interactive GUI verification harness (`tests/network_gui_verification.gd` / `.tscn`): 11 checks, 0 failed, 8 captures under `.userdata/captures/network_gui_*.png` plus `.userdata/captures/network_gui_verification_report.json`, covering stock scale, meter-size comparison, power/fuel conduits, toggles, port hover, bare-girder rejection, resource stats, fleet roster, and deploy.
- Shipyard placement depth shortcut: while any placement tool is active, holding right mouse and scrolling steps the active work plane along its depth axis (Z on Front, Y on Floor, X on Side), refreshes the grid and preview immediately, and syncs the sidebar depth control without changing camera zoom. Plain wheel zoom and right-drag orbit remain unchanged.

### Changed

- `PartDefinition` and `PartCatalog` now carry meter dimensions, computed footprint cells, typed ports, `mount_type`, `conduit_capable`, and data-driven category grouping. `ModuleMountSystem` resolves host ports, meter module AABBs, and combat hardpoints from the same data.
- `ShipCalculator`/`LoadSolver` layer `ResourceNetwork.analyze()` over existing aggregate stats: link mass enters total/dry mass and link cost enters total cost; `calculate_graph()` exposes `delta_v`, `weighted_isp`, `usable_fuel`, `fuel_capacity`, `fuel_connected`, and connectivity counts. `LoadSolver` equilibrium/traversal equations are unchanged; its aggregate mass input now includes links.
- `ShipVisualBuilder.build()`/`refresh()` renders meter-dimensioned module primitives and shared conduit/port visuals for both shipyard and battle. Palette tokens were added for fuel/crew/bridge/hardpoint/conduit modules, power/fuel/blocked links, and port types.
- Stock designs Kestrel, Bastion, and Leviathan keep their existing graph frames, but module records were bound to explicit host ports, one armor module per hull was replaced by its class-appropriate fuel tank, and routed power/fuel links were authored (Kestrel 12 nodes / 13 edges / 15 panels / 8 modules / 8 links; Bastion 20 / 24 / 32 / 14 / 11; Leviathan 32 / 37 / 56 / 22 / 18). All three validate.
- `BlueprintSerializer.create_default_blueprint()` and the new `relayout_blueprint()` solve module placement through `PlacementRuleEngine` using the data-driven `layout_solver` priority and mount faces, so generated and relaid stock layouts obey the same port/overlap/envelope rules as manual placement.
- Fleet roster and deploy summaries now display per-ship/fleet delta-v, fuel, and connectivity status alongside existing mass/cost/validation data.

### Tests

- Formula suite extended from 371 to **392** checks (+21): meter dimensions and `ceil(dimensions / grid_unit)` footprints, port-type compatibility and rejection reasons, adjacent auto-connect, deterministic auto-route, connectivity validation, delta-v (known case, zero fuel, monotonic fuel), fuel connectivity, stock-design validation, and blueprint v4 link round-trip.
- Runtime suite extended from 273 to **285** checks (+12): non-adjacent reactor/weapon auto-routing, bare-girder weapon rejection with structured feedback, blocked-link detection after intermediate structure deletion, link save/load round-trip, and fuel tank/engine connectivity pass/fail paths.
- Headless regression: **392 formula checks and 285 runtime checks passed** (`.\run.ps1 -Mode test`, exit 0).
- GUI regression: **11 checks, 0 failed, 8 captures** with `Godot_v4.7.2-stable_win64.exe`.

### Notes / Boundaries

- Fuel is design-time only: no real-time combat fuel consumption, refueling, or strategic logistics. Engines do not burn fuel in battle.
- No combat-mechanics or strategic-layer changes were made; structural combat, grid snap, diagonal edges, and load-solver equations are unchanged.

## [0.8.0] - 2026-12-17

### Added

- Single shared squared industrial UI `Theme` at `res://themes/industrial_theme.tres` (137 `StyleBoxFlat` resources, every corner radius 0, anti-aliasing off), loaded by `UiKit.make_theme()` and applied to the scene root and every screen. Theme type variations cover primary, destructive, small, data, and toolbar buttons; inset, card, compare, fleet-slot, banner, modal, HUD, telemetry, blueprint, and overlay panels; section, field, data, HUD, title, subtitle, status, and muted labels; and status badges.
- Theme-owned state coverage for `Button`, `OptionButton`, `CheckBox`, `CheckButton`, `MenuButton`, `MenuBar`, `PopupMenu`, `ItemList`, `TabBar`, `TabContainer`, `Tree`, scrollbars, check boxes, and tooltips. Focus rings are squared, unfilled, 2 px amber borders; panel strokes are one pixel; selected/active cards use a 2 px accent border. Theme constants define `space_xs` 4 through `space_4xl` 18 plus `grid_gutter` 10, `panel_margin` 14, `button_pad_x` 12, `button_pad_y` 7, `stroke_width` 1, and `focus_width` 2. Body type uses the `Segoe UI` stack and data type uses the `Cascadia Mono` stack, both defined as `SystemFont` resources in the theme.
- Persistent orbital dry-dock prefab (`scenes/drydock/dry_dock.tscn`, model id `orbital_dock_mk1`) instanced once by the shipyard and reused unchanged for every hull class. The fixed 89-primitive rig contains a keel spine rail, paired side gantry rails, two end arches with work lights, a station core/spine, and mounting pylons inside fixed bounds `[-12.8, -8.0, -5.8]` to `[12.8, 4.6, 5.8]`.
- Orbital environment prefab (`scenes/drydock/orbital_environment.tscn`) with a shader starfield sky, radius-32 lit planet with surface/cloud/terminator shading, atmosphere rim shell, warm shadowed directional sun key, and cool directional fill. The planet rotates slowly at 0.12 degrees/second. All environment, camera, lighting, material, rig, fixture, and placement values live in `data/dry_dock.json`.
- Pure deterministic adaptive fixture solver (`DryDockBuilder.extract_ship_bounds`, `DryDockBuilder.solve_fixtures`): extracts the ship AABB and keel spine, then places 2-5 keel cradles, six two-link clamp arms, and two end braces within rail limits with data-driven hull clearance. Fixtures animate with smoothstep over 0.42 seconds, are fully kinematic, and produce identical positions for the same blueprint across reloads.
- Placement preview ghost and four snap dots colored green (valid), amber (warning), or red (invalid) from `data/dry_dock.json`. Dock fixtures near the work point retract while placing and re-clamp when the preview clears on completion or cancellation.
- Parts tray for girder types, materials, and modules. Clicking a part selects it and activates the matching placement tool (module parts switch to `Mount Module`), then a viewport click places it. Click-to-select-then-click-to-place is the shipped interaction; drag-and-drop from the tray was not implemented.
- Interactive GUI verification harness (`tests/drydock_gui_verification.gd` / `.tscn`) covering the restyled surfaces, orbital dock, hull switching, placement preview, modals, battle HUD, F3 overlay, and post-battle screen: 22 checks, 12 captures under `.userdata/captures/drydock_*.png`.

### Changed

- Replaced the UI's per-control styling with the single theme resource. `UiKit.make_box()` and per-control stylebox/corner-radius overrides were removed; scenes and scripts use theme type variations. `data/palette.json` now holds 172 tokens, with dark slate/steel UI chrome (`#101413`, `#161b1a`, `#202726`), steel borders (`#394442`, `#65736f`), amber accent (`#e0a43a` / `#b7852d` / `#f2c66d`), muted good/warn/danger status colors, and 170 of 172 tokens non-blue-dominant (the two shield cyan tokens remain the documented exceptions).
- Every UI surface now inherits the squared industrial theme: main menu, design library, compare overlay, fleet roster and slot cards, deploy screen, post-battle screen, shipyard HUD (design picker, stat/validation panels, library drawer, hover readout, silhouette, parts tray), battle HUD (selection, orders, command card, battle log, telemetry), F3 overlay, and Save/Discard/Cancel and delete modals.
- Shipyard fit-to-view (`FIT [F]` / `F`) acts as the home/fit-to-design control, framing the current ship together with the persistent fixed dock rig. `D` toggles dock presentation. Orbit, pan, zoom, and orthographic presets remain unchanged.
- **The dock rig geometry is fixed; fixtures adapt.** There are no per-hull dock models or dock variants, and no hull switch rebuilds the rig. Fixture articulation is presentation-only: the dock never modifies the blueprint, stats, validation, load solver, placement rules, or combat state.
- No audio pass landed in this milestone; ships and dock remain silent.

### Tests

- Formula suite extended from 320 to **325** checks: dry-dock data parse, AABB/keel-spine extraction for a known blueprint, deterministic non-overlapping fixture placement inside rail limits with hull clearance across small/medium/large blueprints, fixed model/rig constancy, and retracted fixture clearance.
- Runtime suite extended from 246 to **256** checks: squared theme/focus/state coverage, orbital environment composition, persistent dock instance and fixture re-articulation across hull switches with identical return positions, placement-preview valid/warning/invalid colors and snap dots, and work-area fixture retraction/re-clamp.
- Headless regression: **325 formula checks and 256 runtime checks passed**.
- GUI regression: **22 checks, 0 failed, 12 captures** using `Godot_v4.7.2-stable_win64.exe`; the harness audited visited surfaces at 1,633 controls with 0 stylebox overrides and 0 rounded overrides.
- Existing GUI harnesses re-run on the restyled build: `polish_gui_verification` passed **20 checks, 0 failed, 15 captures** (its dock-scale check now asserts the fixed rig plus adaptive cradle count), `fleet_gui_verification` passed **50 checks, 0 failed, 29 captures**, and the legacy `gui_verification` playthrough completed to a finished battle report with 11 detachment events.

### Performance / Limits

- Every measured surface (main menu, Kestrel shipyard, Leviathan shipyard) reported approximately 20 FPS in the GUI harness, including with vsync disabled. The 0.7.0 baseline reported the same 20 FPS cap on the main menu, so this is an environment presentation cap rather than a measurable dock regression; the 60/30 FPS targets were not independently proven on this host.
- GUI verification drove scripted UI input events through the real GUI executable and captured rendered frames rather than using a physical mouse; GPU frame timing and physical-mouse-only paths were verified interactively/scripted rather than by automated assertion.

## [0.7.0] - 2026-12-17

### Added

- `data/palette.json` (151 tokens, schema v1) as the single source of truth for UI chrome, accents, ship materials, module categories, team colors, combat effects, and shipyard/battle environment colors. `PaletteData` loads and resolves tokens at runtime; `UiKit` now builds the Godot theme from palette entries, and data files reference tokens as `"palette:token"`.
- Blue-dominance guardrail in `tests/smoke_test.gd`: a color is rejected when `blue > max(red, green) + 0.015` unless it appears in the palette whitelist. Only `fx.shield` and `ship.module.shield` are whitelisted. The suite also rejects unresolved palette references, raw hex outside `palette.json`, and raw `Color(...)`/`Color.CONSTANT` literals in UI, combat, and ship-building scripts.
- Reusable `FloatingPanel` control with header dragging, eight edge/corner resize handles, minimum-size enforcement, internal scroll reflow, collapse/expand, visibility toggle, reset-to-default, viewport clamping, and state-change callbacks.
- Battle command card now uses `FloatingPanel`: drag by header, resize from any edge/corner, collapse with `-`/`+`, hide/show with `C`, and reset with `RESET`. Full card state (`position`, `size`, `collapsed`, `visible`, `default_anchor`) persists in the existing `user://session.json` through `RosterStore` and is restored on launch.
- `ShipyardCamera` with perspective 3/4 hero framing, right/middle-mouse orbit, Shift/Alt pan, wheel zoom, orthographic top/side/front presets, and combined ship + dry-dock fit-to-view (`F`).
- Deterministic, scale-aware `DryDockBuilder` and `data/dry_dock.json` schema. The procedural dock emits a keel cradle, support gantry, amber accents, three emissive work-light rigs with `OmniLight3D`s, and a measurement grid. All dimensions, lighting, camera, backdrop, materials, and limits are data-driven.
- Warm procedural sky backdrop plus ambient, key, and fill lighting in the shipyard. No shadows are enabled, and all boxes share one unit `BoxMesh` across grouped `MultiMeshInstance3D` nodes; measurement lines share one `ImmediateMesh`.
- Interactive polish verification harness (`tests/polish_gui_verification.gd` / `.tscn`) covering palette/theme application, shipyard camera presets, dry-dock scaling/toggle, command-card viewport safety and interaction, and the full main-menu -> shipyard -> library -> roster -> deploy -> battle -> post-battle click-through. It produced 15 captures under `.userdata/captures/polish_*.png` and passed 20/20 checks.

### Changed

- Replaced the prior cool-blue visual language with a deliberate warm-neutral palette. The pre-fix audit found 86 of 128 unique raw color definitions (67.2%) and 139 of 245 color occurrences (56.7%) strictly blue-dominant. After migration, only 2 of 151 palette tokens (1.3%) are blue-dominant, both documented shield exceptions; 149 of 151 tokens (98.7%) are non-blue-dominant.
- **UI accent rationale:** amber `#d99a3e` (bright `#f0bc66`, hover `#a8752d`) replaces the former cyan `#4fd3ff`. Amber provides high contrast against warm charcoal chrome, reads as industrial shipyard instrumentation rather than generic sci-fi blue, and remains distinct from all six module-category hues.
- **Team-color rationale:** player is teal `#2e9a8c` and enemy is crimson `#c94a4f`, replacing blue `#38c7ff` vs red `#ff6157`. Teal retains conventional friendly/enemy readability without reusing the amber UI accent or shield cyan; crimson is a darker, less neon hostile hue.
- **Ship material rationale:** steel is warm gray `#8f8474`, aluminum is silver-white `#f0ede6`, titanium/composite and panel colors are warm neutrals, and hull skin is `#c3b9aa`. The former blue-gray steel/aluminum and blue outer skin are gone. Reactor yellow-green, engine orange, weapon crimson, shield cyan, armor steel, and utility muted green remain hue-separated.
- Rebuilt the shipyard environment from a solid `#06111f` void and ambient-only setup into a warm orbital dock bay with directional key/fill lighting and a gradient sky, so the ship reads as a 3D volume from the default hero shot.
- Fit-to-view frames the **ship and dry dock together**. This preserves capital-vs-corvette scale context and prevents the cradle/gantry from being cropped, at the cost of a slightly wider hero frame than ship-only fitting.
- All UI screens (main menu, shipyard, design library, fleet roster, deploy, battle HUD/command card/battle log/minimap/telemetry, post-battle), shared ship visuals, combat effects, and environment lighting now resolve colors through palette tokens. Arena preview and deploy copy now say player/enemy rather than blue/red.
- Battle command card default geometry is a 360x240 panel anchored 16 px from the right edge and 84 px above the bottom HUD. It fits at 1280x720, 1600x900, and 1920x1080 logical layouts, reflows through its internal scroll area at minimum size, and clamps after mid-session window resizes.

### Tests

- Formula suite extended from 302 to **320** checks (+18): palette schema/hex validity, blue-dominance guardrail with documented exceptions, accent/team/material separation, palette-reference resolution, no raw hex outside the palette, no raw color literals in UI/combat/ship-building scripts, deterministic scale-aware dry-dock generation under the primitive cap, and combined ship+dock fit math.
- Runtime suite extended from 232 to **246** checks (+14): palette-backed theme application, fitted hero presentation and world-attached dry dock, orthographic presets, orbit/pan/zoom/fit, `D` toggle, command-card drag/resize/min-size/clamp/collapse/visibility/reset, multi-viewport sizing, mid-session resize safety, and fresh-store persistence round-trip through `user://session.json`.
- Headless regression result: **320 formula checks and 246 runtime checks passed**.
- GUI regression result: **20 checks, 0 failed, 15 captures** using `Godot_v4.7.2-stable_win64.exe`.

### Performance

- Stock Leviathan dry dock: **57 primitives** (29 cradle, 17 gantry, 4 accents, 3 lights, 1 measurement) against the data cap of 160. Stock Kestrel: **41 primitives**.
- Captured in the GUI harness on the NVIDIA RTX 3050 test host: main-menu baseline **20.0 FPS**, Leviathan shipyard with dry dock **20.0 FPS**, and with the dock hidden **20.0 FPS**. Equal values indicate the capture host/harness is throttled at 20 FPS; the dock adds no measurable frame-cost delta in this run.

### Known Limits / Deferred

- The dry dock uses procedural primitives rather than authored hero assets. If it needs more visual richness later, a subsequent Blender milestone can replace selected gantry/light-rig pieces without touching the shared ship render path.
- `FloatingPanel` is applied only to the command card in this milestone. The battle log and F3 telemetry panel remain fixed HUD elements and are candidates for reuse in a later pass.

## [0.6.0] - 2026-12-16

### Added

- First-class design library backed by `user://designs.json` (schema v3): named designs with immutable IDs, hull class, nested v2 blueprint, tags, notes, favorite flag, timestamps, deterministic ordering, and CRUD (`create_design`, `save_designs`, `rename_design`, `duplicate_design`, `delete_design`, metadata updates).
- `RosterStore` autoload owning all `user://` design/fleet IO, stable ID allocation, validation, summary aggregation, compare-mode deltas, reference integrity, session memory, and battle-config construction. `ShipCalculator` remains the single stat source for per-design analysis and fleet totals.
- Legacy migration from `user://shipyard_designs.json` (v2 per-hull blueprints) to `user://designs.json` (v3 design records). Migration preserves the nested blueprint, leaves the original file untouched, and is idempotent.
- `user://fleets.json` (schema v1) fleet records with `slot_count`, ordered design-ID slots, empty-slot support, stock protection, duplicate/reference tracking, and validation.
- Read-only stock data in `data/designs_stock.json` (three stock hull designs) and `data/fleets_stock.json` (at least one stock fleet per supported mode size plus Quick Battle configuration).
- Design Library screen with live `ShipVisualBuilder` SubViewport thumbnails, search/hull/favorite filters, name/hull/modified/cost/favorite sorting, validation badges, favorite/rename/duplicate/delete/notes/tags actions, and 2-3 design compare mode with direction-aware deltas.
- Fleet Roster screen with three-region layout (searchable design library, slot cards, summary/validation/notes), size-driven creation (2/3/4), slot add/replace/remove/reorder, duplicate-slot allowance, stock-fleet read-only protection, and deploy gating.
- Data-driven mode sizes and arena spawn layouts in `data/arenas.json` for 2v2, 3v3, and 4v4, with symmetric blue/red positions and opposing yaws.
- Deploy screen with matching-size enemy filtering (stock and own fleets), arena preview, derived `NvN` display, and Launch.
- Battle spawn now reads the player and enemy fleet rosters and builds each ship from its referenced design blueprint. Victory/defeat, HUD counts, and post-battle loss attribution are N-ship generic and report losses by design name.
- Post-battle overlay actions: Rematch, Change Enemy, Battle Log, and Return to Menu.
- Main menu, Design Library navigation, Quick Battle, and last-used design/fleet/enemy-fleet memory in `user://session.json`.
- Reusable `ModalDialog`, `DesignCard`, `DesignLibraryList`, `DesignThumbnail`, and `ArenaPreview` UI components.
- Fleet-management GUI verification harness (`tests/fleet_gui_verification.gd` / `.tscn`) with click-through captures under `.userdata/captures/`.

### Changed

- Shipyard now edits a selected design record rather than a per-hull slot. Stock designs open as read-only previews with **Duplicate to edit**; Save As and Duplicate create fresh records while preserving the source and fleet references.
- Unsaved shipyard and fleet edits trigger Save / Discard / Cancel prompts before switching designs/fleets, leaving the screen, or deploying.
- Design deletion of referenced designs is blocked with the referencing fleet list and a **Remove from fleets and delete** option that leaves slots empty. Stock designs and stock fleets cannot be deleted.
- Dangling design references in fleet files load with visible invalid-slot warnings and block deployment instead of crashing or being silently dropped.
- Mode sizes are derived from arena data rather than hardcoded. Battle spawn loops, victory checks, HUD counts, and AI target selection operate over N ships; the legacy 2v2 trial config remains as a compatibility adapter.
- Fleet cost is displayed and summed in roster/deploy UI but is not enforced; no economy or budget system was added.
- F3 telemetry/HUD labels the active `NvN` fleet matchup.

### Tests

- Formula suite extended from 263 to **302** checks: stock data, migration losslessness/idempotence, stable IDs, copy-on-write independence, stock-duplicate metadata cleanup, fleet validation and summaries, deletion policy, dangling references, compare deltas, spawn layouts for sizes 2/3/4, and Quick Battle config.
- Runtime suite extended from 183 to **232** checks: end-to-end design library persistence, stock read-only preview and duplicate-to-edit, dirty prompts, fleet roster editing/reload, referenced-design deletion and repair, 2v2/3v3/4v4 roster-faithful deployment and resolution with loss attribution, post-battle navigation, Quick Battle, and session memory.

### Migration

- On first load without `user://designs.json`, `RosterStore` reads `user://shipyard_designs.json` v2, creates one v3 design record per existing hull blueprint (`migrated_<hull>` ID, original name or hull default, `migrated` tag, `is_stock: false`), writes `designs.json`, and leaves the legacy file untouched. Subsequent launches do not re-migrate because `designs.json` now exists.
- Existing v1 slot blueprints inside legacy data continue to migrate to v2 graph blueprints through `BlueprintSerializer.migrate_v1()` before being stored inside a v3 design record.

### Non-Goals Preserved

- No changes to strategic layer, economy, planets, production, tech, campaign AI, combat mechanics, modules, hull classes, or arena count.

## [0.5.0] - 2026-12-16

### Added

- Shared graph-to-visual renderer in `scripts/shipbuilding/ship_visual_builder.gd`: builds girders, panel slabs, module silhouettes, node joints, selection tint, team tint, optional hull silhouette, and bounds from a `ShipDesign` for the shipyard, live battle ships, and detached sections.
- Data-driven `visuals` block in `data/shipbuilding.json`: four girder profiles (box, flanged I-profile, lattice, crossed brace; decreasing width/depth 0.34/0.26/0.19/0.11), steel/aluminum tint and surface treatments, panel visual thickness (0.09) with outer/inner colors and outer hull skin, 0.56 panel span scale, six module shapes/colors, emissive node joints, selection colors, team colors (cyan `#38c7ff` / red `#ff6157`), hysteretic detail LOD thresholds (55/85), hull-silhouette fill/outline styling, and minor/major/axis grid styling.
- Hull-silhouette view toggle: `SILHOUETTE [H]` toolbar button and `H` hotkey; skeleton view remains the default for editing.
- `CombatTelemetry` (`scripts/combat/combat_telemetry.gd`): pure per-engagement counters for hits, heavy hits, damage, per-edge damage and concentration, time to first hit/sever/kill, severed edges, detached sections, and heavy keel hits before first sever; exposed as a console report and as the `COMBAT TELEMETRY [F3]` HUD panel behind the existing F3 toggle.
- Scripted focus-fire scenario `tests/focus_fire_probe.gd` / `.tscn`: one real Rail Cannon firing on a stock Leviathan's steel and aluminum keels, plus an equal-panel-mass single-vs-double-hull comparison.
- Rendered GUI verification harness `tests/gui_verification.gd` / `.tscn` and captures under `.userdata/captures/` (shipyard skeleton/silhouette, custom-vs-stock battle silhouettes, Leviathan 2v2 start/detachment/telemetry/closeup/end).
- `docs/DIAGNOSTIC_REPORT.md` covering Issues A (shipyard looks like plumbing), B (ships look the same in battle), and C (cannot bisect) with file:line evidence and measured verification results.

### Changed

- Battle ships now render from their actual blueprint graph through `ShipController._build_graph_visuals()` and the shared `ShipVisualBuilder`, replacing the fixed hull-dimension placeholder mesh that ignored blueprint shape. Two different blueprints of the same hull now produce visibly different silhouettes and bounds in combat, and ship scale tracks blueprint size (Kestrel 4 units, Bastion 8, Leviathan 14).
- Detached sections now use the same shared builder with the parent team tint (`SectionDetacher._build_visuals()`), replacing a second divergent primitive builder.
- Battle distance LOD re-runs the same graph builder with `DETAIL_REDUCED` (girder/panel simplification) using `visuals.detail` hysteresis instead of switching meshes; close range restores full detail.
- Detachment readability: `SectionDetacher` emits `section_detached`, and `BattleScreen` plays a team-colored impact burst, shows a `HULL BREACH — <section> detached (<n> nodes)` banner, and pans the camera to off-screen detachments when the parent ship is on-screen or selected. Battle log, telemetry panel, and banner layout were repositioned to avoid overlap.
- Shipyard presentation: emissive node joints, minor/major grid with a gold plane-axis cue, selection highlight from data, fit-to-design camera framing on hull selection/reset, stock-frame `bow_taper` arrays, and panel span separation so bays read as a frame rather than a solid wall.
- Structural impacts: rays now damage at most `max_edges_per_impact` girders nearest-first instead of smearing across every crossed member, and mounts cycle between configured aim heights so both rails of a ship can be hit.
- Strategic layer left unchanged; no new modules, hull classes, or gameplay systems were added.

### Combat Tuning

| Constant | Before | After | Rationale |
| --- | ---: | ---: | --- |
| `structural.penetration.edge_damage_retention` | 0.85 | 0.35 | Keeps a bolt from distributing most of its damage across many girders. |
| `structural.penetration.max_edges_per_impact` | (unbounded) | 2 | Concentrates sustained fire on the nearest girders so a targeted section can actually sever. |
| `structural.geometry.aim_height_fractions` | fixed 0.45 | `[0.6, -0.6]` | Cycles shots across upper and lower rails so a transverse cut is reachable. |
| `structural.detachment.separation_impulse` | 1.4 | 6.0 | Makes detachment separation visible at RTS camera distance. |
| `structural.detachment.separation_spin_rad_per_sec` | 0.35 | 0.8 | Readable tumble on the freed section. |
| `structural.detachment.linear_damp` | 0.05 | 0.02 | Lets the detached section keep drifting after separation. |
| `structural.telemetry.enabled` / `heavy_damage_threshold` | (none) | `true` / 70 | Enables the counter service and classifies 70+ raw-damage hits as heavy. |
| `defense.armor_mitigation_cap` | 0.75 | 0.5 | Prevents armor from stretching capital fights past a playable window. |
| `base_hull` Kestrel / Bastion / Leviathan (`data/hulls.json`) | 280 / 950 / 2200 | 1150 / 3900 / 8000 | Lets ships live through the 15–25 s keel-sever window and keeps stock 2v2 fights in target range. |

**Target window and rationale:** a steel keel girder on a stock capital should survive 15–25 s of one heavy weapon's sustained fire — long enough to be a visible structural fight and to let a 2v2 read as a capital engagement, short enough that a focused attacker can bisect the ship before hull death. The tuned steel result is **21.20 s**, with aluminum at **13.25 s** (37.5% faster). Equal-panel-mass double plating requires shot 6 to sever the inner girder versus shot 4 for single plating (first inner damage on shot 2 vs. shot 1). Stock 2v2 resolution times: Kestrel **22.3 s**, Bastion **57.8 s**, Leviathan **107.6 s** (deterministic 60 Hz runs), with the rendered GUI Leviathan match completing in **110.65 s real / 109.67 s simulated**.

### Tests

- `tests/smoke_test.gd` extended from 244 to **263** checks: girder visual profiles and distinct mesh shapes, decreasing visual mass, steel/aluminum treatment and resolved color difference, panel slab thickness/facing/outer skin, six module silhouettes/colors, team colors, silhouette styling, grid/axis and joint data, LOD thresholds, distinct shared-builder geometry for distinct blueprints, silhouette mesh, telemetry aggregation/report text, structural tuning config, steel-vs-aluminum focus severing, and single-vs-double-hull sever resistance.
- `tests/runtime_smoke.gd` extended from 168 to **183** checks: shipyard skeleton visuals, silhouette button and `H` key, blueprints rendering through the shared builder with distinct bounds, data-driven team tint, distance LOD round trip through the same path, F3 telemetry HUD show/hide and report text, detached section retaining team and shared visuals, `HULL BREACH` banner, camera focus assist, steel keel severing on `e014` inside the 15–25 s window with >=95% concentration, and aluminum severing meaningfully faster.
- `.\run.ps1 -Mode test` passes **263** data/formula checks and **183** runtime checks.

### Verification

- Rendered GUI pass (Godot GUI executable, normal fixed-tick battle AI, no injected damage): Leviathan Dreadnought vs. Stock Leviathan-class Destroyer 2v2. Finished `true`; `time_to_kill` 44.70 s and 110.03 s; first keel sever `e014` (`steel keel_beam`) at 2.95 s on the player side and 3.25 s on the stock side; captured detachment `leviathan_destroyer_section_2` (13 nodes, 8 modules) from severed `e017` (`steel keel_beam`, Rail Cannon), team 1, shared visuals retained, separated 1.93 units after 0.35 s at ~5.8 units/s linear velocity and ~0.87 rad/s spin. `HULL BREACH` banner, battle log (naming material and girder type), and F3 telemetry panel were visible in captures.
- Blueprint comparison in battle: custom 5-node Bastion Ringrunner (8 girders, 4 panels, 7 modules, bounds 5×5) vs. stock Bastion (24 girders, 32 panels, 14 modules, bounds 2×8), team color difference 1.839.
- Interactive caveat: this was an automated playthrough of the real GUI build and battle simulation with rendered frames and captures, not a human mouse-and-keyboard session.

### Notes

- No mesh lofting or new systems; visuals remain primitive meshes driven by blueprint data. At the default battle camera yaw ships face along the view direction and are foreshortened; orbit with `Q`/`E` or zoom to read the full profile.
- The stock-vs-stock Leviathan 2v2 in the deterministic run ends in a player defeat at ~110 s due to existing AI/arc asymmetry; duration remains in the stated 90–120 s capital target.

## [0.4.0] - 2026-12-16

### Added

- Graph-traversal structural combat in `scripts/combat/structural_geometry.gd` and `scripts/combat/structural_combat.gd`: deterministic nearest-first ray/OBB traversal across active girder envelopes and non-destroyed panels, nearest-hit tie breaking (panel, matching defense arc, stable ID), and ray continuation after penetration.
- AP vs. AC penetration model: armor class from panel thickness and material, stop-vs-penetrate threshold, residual AP and retained damage, breached-panel armor reduction, stopped-round chip damage, and spaced-armor gap AP cost so double hulls absorb more hits before interior girder damage than equal-panel-mass solid plating.
- Data-driven girder integrity derived from material, girder type, and section rating, with overstress reduction, fatigue-modified effective integrity, accumulated damage, deterministic stable-ID severing, and girder removal from the active graph.
- Core-rooted BFS connectivity analysis after severing (`find_islands`), graph-slice design reconstruction (`build_island_design`) preserving relative node transforms and per-edge fatigue, core pruning, and deterministic handling of simultaneous 2-island and 3-island splits.
- `SectionDetacher` service and `DetachedSection` (`RigidBody3D`): compound edge/panel collision shapes, recalculated graph mass, inherited linear velocity at the detachment pivot and parent angular velocity, deterministic separation impulse/spin, no gravity/sleep, damping, and `detached_sections` group registration.
- Subsystem disablement on detached sections: weapon, engine, reactor, shield, and other modules go offline, the core section prunes mounts/engine visuals and recalculates stats from its remaining island, and detached sections cannot receive orders, pathfind, fire, thrust, regenerate shields, or contribute power.
- Battle log entries naming the failed girder material and type, battle-log HUD panel, and bottom-left battle hover readout showing edge material, type, current/effective/base integrity, fatigue penalty, and last damage event.
- Battle F3 structural debug layer: integrity-colored girders and bars, intact/breached/destroyed panel outlines, connectivity-island markers, and detached-section linear/angular velocity arrows.
- `data/combat.json` `structural` tuning block covering integrity, penetration, geometry, detachment, battle-log capacity, and debug presentation; `data/shipbuilding.json` stock-frame `structural_cut` entries create a detachable aft section for the 2v2 combat scenario.

### Changed

- `ShipController.apply_damage()` now feeds post-shield/post-armor hull damage into structural ray resolution using the weapon impact origin, direction, and armor-penetration profile, then spawns detached sections through `SectionDetacher` and applies recalculated core stats. The existing directional shield/armor model remains authoritative and its resolution semantics are unchanged.
- `BattleScreen` owns the single `SectionDetacher`, battle-log panel, hover panel, detached-section query API, and structural debug integration while keeping detached sections out of fleet/victory lists.
- `TacticalDebugOverlay` renders the structural layer alongside existing tactical overlays, and `WeaponBolt` supplies the ray origin needed for graph traversal.
- Strategic layer left unchanged.

### Tests

- Data/formula suite extended from 189 to **244** checks: structural config presence, AP/AC stop vs. penetration and retained damage, panel intact/breached/destroyed transitions and exposure, edge integrity derivation, exact severing threshold and stable-ID pending/finalize order, overstress reduction, fatigue modifier/cap and non-severing fatigue-only behavior, 2-island and 3-island BFS detection, detachment event schema/subset/transform/fatigue preservation, subsystem disablement metadata and core stat pruning, detached linear/angular motion inheritance and separation spin, equal-panel-mass solid-vs-spaced-armor comparison, fore-facing first/tie ordering, hover/debug data, and exact battle-log formatting.
- Runtime suite extended from 138 to **168** checks: sustained heavy fore fire on the stock Bastion producing girder severing and aft detachment, RigidBody3D mass/velocity/spin/drift after physics frames, engine and weapon subsystem loss, battle-log HUD and line cap, battle hover readout, F3 structural debug rendering, independent detached-section destruction, and core-death victory behavior.
- `.\run.ps1 -Mode test` passes **244** data/formula checks and **168** runtime checks.

### Notes

- Fatigue modifies effective integrity and makes cycled girders fail sooner under incoming damage, but fatigue alone never severs an edge and has no separate failure, lifespan, or repair consequence in this milestone.
- The component catalog has no bridge/command-module category, so bridge-based command-authority transfer on detachment is omitted and documented in `README.md`; the core section remains the sole command authority for the original ship.
- Detached sections are separate rigid-body combat entities that can be ignored or destroyed independently; destroying the core section ends the original ship.

## [0.3.0] - 2026-12-16

### Added

- Girder-graph shipbuilder replacing slot-based hull construction as the primary editor: grid-snapped 3D nodes, girder edges, edge-mounted hull panels, and node-mounted modules.
- Blueprint v2 schema `{version, hull_class, grid_unit, nodes[], edges[], panels[], modules[], fatigue{}}` with deterministic ID ordering, fixed four-decimal float precision, and a versioned `user://shipyard_designs.json` storage wrapper. Legacy v1 slot blueprints migrate onto each hull's default graph skeleton and save back as v2.
- 3D shipyard editor with XY build plane, Z depth stepping, orbit/pan/zoom camera, node/edge/panel/module tools, selection, delete, 100-step undo/redo, and live hover readout.
- Data-driven `data/shipbuilding.json`: hull budgets mapped from 8/14/22 legacy slots, four girder types, steel/aluminum material tables, reserved titanium/composite rows hidden from the UI, stress thresholds, panel properties, physics warning thresholds, fatigue weights, and default stock frames.
- Deterministic static truss load solver: total mass aggregation, body-frame thrust and acceleration, core-rooted spanning tree with downstream subtree mass/center of mass, axial/transverse decomposition, bending moment, section stress, safe/marginal/overstressed classification, multi-thrust superposition, torque and mass-imbalance warnings.
- Core-rooted BFS connectivity validation with blocking disconnected-structure errors that identify orphaned nodes and edges.
- Panel system with per-face normals, mass, armor, and single/double-hull construction. Graph panel faces map through the existing combat conversion onto fore/starboard/aft/port defense arcs; vertical panels split armor across facings.
- Module node mounts with hardpoint orientation normals. Engine thrust and weapon mount orientation feed the existing combat mount/firing-arc and directional-defense systems.
- Shipyard debug overlay toggled with F3: stress heatmap, thrust arrows, node/edge IDs, panel facing normals, and grid, documented in `README.md`.
- Reserved per-edge fatigue accumulator hook: steel skips accumulation below its endurance threshold, aluminum always accumulates when loaded, and accumulation is weighted super-linearly by stress ratio. Fatigue is shown in the shipyard hover readout only and has no gameplay consequence.

### Changed

- `ShipCalculator` is graph-driven through `calculate_design()`/`calculate_graph()` while preserving the legacy slot calculation and validation API. Mass, thrust, speed, power, crew, shields, armor facings, DPS, range, accuracy, cost, build time, and validation remain centralized there.
- Stock designs are generated as graph skeletons from `default_frames`; battle ships consume the same graph aggregate and mount orientations instead of a second slot-based stat path.
- `GameState` persists v2 graph designs and transparently loads/migrates v1 assignments.
- `run.ps1` uses the GUI Godot executable for game/editor modes and the console executable for headless test mode on this machine.
- Strategic layer left unchanged.

### Tests

- Data/formula suite extended from 120 to **189** checks: girder/material derivation, axial and bending loads, multi-thrust superposition, torque and imbalance warnings, steel endurance threshold, aluminum no-endurance behavior, connectivity connected/disconnected BFS, grid-snap determinism, solver determinism, single-vs-double-hull mass/facing armor, panel-to-combat arc mapping, hardpoint orientation bases, blueprint v2 deterministic round trip, and v1-to-v2 migration.
- Runtime suite extended from 109 to **138** checks: graph shipyard creation, hull switching, SubViewport/tool setup, core-only skeleton, grid placement, depth stepping, edge drawing, per-edge material/type edits, plating/facing armor, module mounting normals, live stat updates, hover readout, debug overlay counts, delete/undo/redo, disconnected blocking, fatigue display, v2 save/load round trip, v1 fixture migration, and graph-built 2v2 battle mass/thrust/speed handoff alongside all tactical scenarios.

### Reserved Hook

- Fatigue data accumulates and serializes but does not affect combat stats, structural failure, repair, or lifespan in this milestone.

## [0.2.0] - 2026-12-16

### Added

- Hardpoint weapon mounts with data-driven firing arcs (yaw/pitch gimbal limits), traversal rates, range/LOS gates, tracking lag, and a per-mount fire-control FSM (`Idle -> Acquiring -> Tracking -> Firing -> Cooldown`).
- Fixed-forward and turreted mount classes in `data/combat.json`, with per-weapon overrides in `data/components.json`.
- Directional defense model: fore/starboard/aft/port shield arcs with independent capacity, regeneration delay, and recharge; armor multipliers per facing; shield/armor penetration and deflection hooks.
- Formation system with anchor movement, heading-rotated slot offsets, hull-footprint-sized spacing, template cohesion, alignment, arrival behavior, and attack-move holding while engaged. Added `line`, `wedge`, and `diamond` templates.
- Per-unit Rules of Engagement: Aggressive, Defensive, Stand Ground, Hold Fire, and Return Fire, driven by data tables covering acquisition ranges, scan contexts, pursuit leashes, and retaliation.
- Command queue supporting move, attack, attack-move, guard, hold position, and stop with preemption, shift-queueing, last-order cancellation, waypoint markers, queue preview, and a command card.
- Attack-move threat scanning, engagement per ROE, and automatic movement resumption.
- Steering layer: seek, arrive, separation, cohesion, alignment, obstacle avoidance, hard obstacle resolution, and unit-unit separation.
- Tactical debug overlay toggled with `F3` (or the `DEBUG [F3]` top-bar button): mount yaw arcs colored by fire-control state, pitch gimbal spans, target lines, shield arcs, armor ticks, order queues/waypoints, formation slots, obstacles, and steering vectors.
- `data/combat.json` combat schema and `Catalog`/`ShipCalculator` support for combat configuration, effective DPS, traversal, mount counts, and defense facings.

### Changed

- Battle simulation now runs on a fixed 60 Hz timestep with an accumulator (capped catch-up), deterministic seeded RNG, and manual `advance_simulation()` stepping for tests.
- `ShipController` delegates combat state to components (`MountComponent`, `DefenseComponent`, `OrderQueueComponent`, `ROEComponent`, `SteeringComponent`, `FormationComponent`).
- `WeaponBolt` advances in the fixed simulation tick and carries impact direction and damage profiles into directional damage resolution.
- Battle controls: Ctrl+right-click attack-move, Shift-queue orders, `1-5` ROE, `G` guard, `H` hold position, `X` stop (avoids the WASD camera-pan conflict), Backspace cancel last, command-card `CANCEL` and `ATK-MOVE` buttons.
- Shipyard now displays effective DPS and turret/fixed mount traversal, and weapon module summaries include mount class and traversal rate.
- Move orders now complete on arrival even when hostiles are in weapon range, letting queued follow-up orders execute instead of stalling.
- Canceling a trailing queued order preserves the active order and its motion; canceling the sole active order still clears the queue and stops immediately.
- Attack-move no longer stalls on a line-of-sight-blocked threat within weapon range, and move destinations inside obstacles are projected clear of obstacle geometry and steering avoidance.

### Tests

- Data/formula suite extended to 120 checks (arc gating, traversal/FSM, directional damage, penetration/deflection, ROE transitions, queue preemption, formation spacing/cohesion/footprint clearance, steering, combat data).
- Runtime suite extended to 109 checks with end-to-end scenarios: turret traversal kill, flanking damage differential, formation move, shift-queued attack-move, queued move completion, Hold Fire suppression/restore, non-interruptive queued-order cancellation, LOS-blocked attack-move completion, obstacle-projected destinations, and debug/waypoint rendering.

### Debug Visualization

- Press `F3` in battle to toggle the full tactical overlay; see the `Debug Overlay` section in `README.md` for color legend and contents.

## [0.1.0] - Initial Prototype

- Data-driven shipyard (3 hulls, 20 modules), derived stats, validation, blueprint persistence, and a 2v2 3D trial with selection, move/attack orders, shields, armor, regeneration, projectiles, explosions, pause, and RTS camera.
