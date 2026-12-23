# Voidyard Command

An early Godot 4.7 prototype for a 3D space RTS inspired by the tactical layer of Empire at War, built around a data-driven modular shipbuilder. Hulls, factions, names, and placeholder visuals are original.

## Try It

```powershell
.\run.ps1                # game (uses Godot 4.7.2 GUI executable, or `godot` on PATH)
.\run.ps1 -Mode editor   # Godot editor
.\run.ps1 -Mode test     # headless formula + runtime smoke suites
```

You can also open `project.godot` in Godot 4.7 and press F5.

## What Is In The Prototype

- **Shipyard:** Freeform girder-graph builder for three hull classes (Kestrel corvette, Bastion frigate, Leviathan destroyer). Nodes/girders snap to a 3D grid with depth stepping; parts render from data through `ShipVisualBuilder` with a shared orbital dry dock, orbit/orthographic cameras, silhouette toggle, and port/network overlays.
- **Components view & interior audit:** `I` (or the `COMPONENTS` toolbar tab) switches to an orthographic top-down interior view: shell panels/silhouette are hidden, external modules are ghosted, internal modules stay solid, and power/fuel conduits are force-rendered at enlarged width. RMB/MMB drag orbits X/Y, while Ctrl+RMB/MMB drag or `Q`/`E` rolls the camera around Z. The pure read-only `InteriorAudit` module flags conduits passing through non-conduit module OBBs, power and fuel links sharing raceway cells, blocked links, and serviceable modules enclosed on all six faces; findings become data-driven work-order cards in the right-panel `INTERIOR WORK ORDERS` section and depth-ignoring 3D markers (uniform octahedrons). Audit findings are advisory only and never change blueprints or stats.
- **Clearance vs. rigidity tradeoff & interior relocation:** Resource auto-routing avoids non-conduit module footprint cells and raceway cells already used by the opposite resource when a clear structural channel exists (falling back to the legacy path only when the corridor is unavoidable); `REROUTE AUTO CONDUITS` re-routes existing non-manual links with one undo step. In COMPONENTS view, selecting a module exposes `RELOCATE`: hover a mounting port for a ghost preview and a live unified Change Preview (performance, structure, interior) and click to commit the move, re-routing its links. Rigidity never blocks a relocation or added component — it is shown beside clearance so players can deliberately trade hull stiffness for more usable internal space.
- **Interior work orders & unified Change Preview:** Every interior finding is a compact work-order card with severity, title, why, per-fix preview (`clearance Δ`, `rigidity Δ`, `mass/cost Δ`), rule-table primary/alternate actions, and Acknowledge. Hovering a card pulses the offending and related objects in 3D; Acknowledge parks it in a separate restorable group stored as additive `acknowledged_findings` on the v3 design record (blueprints v4 untouched), and fleet/deploy summaries show acknowledged items separately from open work orders. One contextual Change Preview card replaces the separate placement and clearance/rigidity blocks, conditionally showing Performance / Structure / Interior sections with compact flat gauges from theme type variations and monospace exact numbers. See Interior Work Orders & Unified Preview below.
- **Parts and construction:** Four meter-dimensioned girder types, steel/aluminum panel materials (titanium/composite reserved), and 31 modules (37 buildable parts total). Every part carries meter `dimensions`, `ceil(dimensions / grid_unit)` footprints, and typed ports. `PlacementRuleEngine` validates snap, port compatibility/facing, overlap, hull envelope, budgets, and core connectivity. Adjacent resource ports auto-connect; non-adjacent ones auto-route deterministic A* links (`power` yellow, `fuel` orange) or manual links.
- **Stats and structure:** `ShipCalculator.calculate_design()` is the single stat source for mass, thrust, speed, turn, power, crew, shields, armor, DPS, range, accuracy, cost, fuel, connectivity, and delta-v. `LoadSolver` computes girder axial/bending stress, overstress, torque, imbalance, and advisory fatigue.
- **Designs, fleets, deployment:** Named designs (`user://designs.json`, v3 records with nested v4 blueprints), fleets of 2–4 slots (`user://fleets.json`, v1), stock designs/fleets (read-only; duplicate to edit), legacy migration, library with filters/compare, fleet validation, deploy screen, 2v2/3v3/4v4 and Test Sortie battles, and session memory (`user://session.json`). Design records have stable IDs; fleets reference IDs.
- **Test Sortie and iteration loop:** 1v1 launch from menu, shipyard current design, or a design card against stock Kestrel/Bastion/Leviathan or a passive Dummy Target, reusing the normal battle pipeline. Live placement stat deltas (`Mass/Cost/Power Margin/Delta-v/DPS/Crew`), procedural UI build SFX with rate limiting and per-part flashes, and four Start From tabs (Class Skeleton, Stock Ship, Your Design, Empty).
- **Tactical combat:** Fixed 60 Hz simulation with seeded deterministic rolls, directional shield arcs and armor facings, weapons with gimbal limits/traversal and fire-control FSM (`Idle → Acquiring → Tracking → Firing → Cooldown`), formations (line/wedge/diamond), ROE stances, command queue (move/attack/attack-move/guard/hold/stop, shift-queue, cancel last), steering (seek/arrive/separation/cohesion/alignment/obstacle avoidance), click/drag selection, command card, RTS camera, and F3 tactical/structural/telemetry overlay.
- **Structural damage:** Weapon rays resolve nearest-first through panel/girder/module OBBs with AP vs. AC penetration, breached/destroyed panels, spaced-armor gaps, overstress/fatigue modifiers, deterministic severing, BFS island detection, and `SectionDetacher`-spawned rigid-body detached sections that drift, spin, and lose command/subsystems. `resolve_ray_damage()` returns an `impact_events` stream (`panel_stopped`, `panel_penetrated`, `panel_breached`, `panel_destroyed`, `edge_hit`, `edge_severed`, plus module hits); `DefenseComponent` emits `shield_hit`/`armor_deflect`.
- **Live systems & cascades:** `ResourceNetwork.evaluate_live(core_design, links)` is the pure shared ruleset for shipyard, fleet summaries, and battle: adjacency is recomputed from live positions, blocked paths reuse the design-time validator, links with detached endpoints are kept as orphaned records, and a consumer is offline only when all routes/supplies for a resource are gone. `ShipCalculator.calculate_graph()` exposes per-module online states and aggregates only online DPS, shield capacity/regen, thrust, and utility bonuses while retaining `installed_*` totals; engines require both power and a fuel route. On structural mutation batches, combat re-evaluates the post-sever core graph, moves mounts to an `Offline` gate (dropping targets and slumping to rest yaw), clamps offline shield arcs, and lets zero-thrust ships drift with velocity and orders intact. `system_events` (`module_offline`/`module_online` with `cause: route_severed|supply_lost|detached|rerouted`) feed grouped battle-log lines, HUD offline badge/count, F3 offline-module tint + blocked-link coloring, telemetry (offline count, time to first offline, per-module duration, reroute attempts/successes), and ImpactEffects spark/flicker feedback. With online damage control, blocked auto links reroute through `auto_route_missing()` after an 8 s tick timer; manual links are hard-wired and never auto-rerouted, and without damage control route loss is permanent for the battle. Module HP and runtime fuel are modeled in Module Damage & Runtime Fuel below; no thrust fuel burn, analog flow, priority, or structure repair is modeled.
- **Compartment pressure & venting:** Sealed compartments are derived deterministically from blueprint bounds and panel OBBs (`CompartmentSystem`): a 1.0 m coordinate-compressed cell graph (cap 4096 cells) is flood-filled from exterior vacuum, enclosed regions become compartments, and `pressurized_seeds` module categories (crew/bridge/reactor) initialize at 101.3 kPa while unseeded voids start at 0 kPa. Each compartment stores volume, cells, boundary panels/areas, contained modules, pressure, and gas mass; topology recomputes only on structural mutation batches (panel breach/destroy, edge sever, detachment) and runtime pressure/geometry is never serialized. `PressureSystem` applies leak/openings (breached fraction 0.05–0.6 scaled by damage; destroyed = full panel area), exponential vent-to-vacuum `p_next = p * exp(-k * A_open / V * dt)`, and conservative no-overshoot equalization through breached internal boundaries; only active leaking/exchanging compartments are integrated per tick. Explosive decompression is analytic at topology change (drop rate >= threshold and A/V >= minimum ratio), one crossing per compartment: it logs one event, applies a bounded opposite-vent-normal impulse on `ShipController` (dv <= 6.0), applies weighted `pressure_load` damage to boundary panels/edges/modules through the existing damage functions (stable ID order, cascade depth <= 2 before connectivity), and applies a 4 s crew-shock debuff (accuracy x0.8, turn x0.7). `system_events` adds `compartment_breached`, `explosive_decompression`, `venting_started`, `venting_ended`; telemetry/F3/battle-log surfaces and deterministic vapor soft-quad FX complete the read. No new RNG draws.
- **Module damage & runtime fuel:** Resolved module OBBs join the structural ray target set (`StructuralGeometry.build_metrics()` + `cast_ray()`): nearest entry wins, with ties ordered panel → impact-arc match → module → stable ID, and destroyed modules leave the active set. Module integrity is derived from `mass × per_mass_point × category multiplier` (reactor tough, weapon medium, fuel tank fragile; optional component `integrity_multiplier`), with intact → breached → destroyed ratios mirroring panels. Destroyed modules emit `module_destroyed` (`weapon_impact` or `pressure_load`), are excluded from `ShipController` stats rebuilds and `evaluate_live()` supply graphs, and their weapon mounts stay permanently offline (no reroute restore) while surviving reactors cascade through the existing 0.12.0 online/offline path. Runtime fuel (`FuelSystem`) keeps per-tank `{capacity, amount, integrity, opening_area}`, initialized full at spawn; breached tanks vent through the shared 0.13.0 orifice-area function with `fuel_runtime.tank_conductance` on an active-set-only tick, destroyed tanks dump remaining fuel in one burst, and runtime usable fuel is the sum of connected non-empty tanks. Fuel links carry line inventory: a ray intersecting a link path cell (or structure loss removing one) vents `line_volume_tonnes`, marks the link blocked, and enters the existing 0.12.0 damage-control reroute path (manual links remain hard-wired). Engines lose feed through the existing online gating path (`supply_lost` or `route_severed`). `system_events` adds `module_breached`, `module_destroyed`, `tank_ruptured`, `fuel_link_ruptured`, `fuel_vented` (start/end/burst/link totals, never per-tick spam); telemetry tracks module kills by category, time-to-first-module-kill, fuel vented/lost, link ruptures, and reroutes after rupture; F3 draws module integrity bars and tank level readouts; the battle HUD shows a runtime `FUEL REMAINING` readout; `ImpactEffects` adds a capped orange `ImpactFuelMist` soft-quad MultiMesh bucket with hash sampling. Wreck/detach handoff snapshots tank amounts and compartment pressures once; wrecks and detached sections never simulate pressure or fuel after handoff. Runtime module/fuel state is never serialized, and no fuel burn/refueling exists.
- **Impact feedback:** Deterministic, visual-only ballistic MultiMesh debris (chunks/chips/sparks/deflection tracers) with directional ejecta/spall, caliber scaling, momentum inheritance, pause-safe TTL/heat cooling, breached-panel scorch tint, and preallocated caps. It uses no rigid bodies, no combat RNG, and does not affect combat state. Vapor and orange fuel-mist instances add dedicated soft-quad MultiMesh buckets driven by pressure flow / fuel venting (hash-sampled spread, per-tick cap, TTL fade, palette-driven colors). Tune under `impact_fx`, `pressure.fx`, and `fuel_runtime.fx` in `data/combat.json`; palette tokens live in `data/palette.json`.
- **Presentation:** One shared squared industrial `Theme`, all colors resolved through `data/palette.json` (teal player, crimson enemy, amber UI accent, cyan reserved for shields), smoke-enforced blue-dominance guardrail and no script color literals.

## Controls

### Shipyard

| Input | Action |
| --- | --- |
| `1`–`7` | Select / Place Node / Draw Edge / Plate Edge / Mount Module / Link Ports / Delete |
| `Delete` / `Backspace` (Select) | Delete selected part (core joint protected) |
| Right-drag or middle-drag / Shift+drag / wheel | Orbit / pan / zoom |
| Ctrl+right-drag or Ctrl+middle-drag, or `Q` / `E` in COMPONENTS | Roll camera around its look axis (Z) |
| `I` / `COMPONENTS` toolbar tab | Toggle EXTERIOR / COMPONENTS view (hull hidden, ghosts, conduit highlighting, audit) |
| `RELOCATE` (module selected) | Move an existing module to another mounting port; previews clearance vs. rigidity, re-routes links, undoable |
| `REROUTE AUTO CONDUITS` (COMPONENTS panel) | Re-route automatic links around module footprints and opposite-resource channels when clear paths exist |
| RMB + wheel (placement active), or `[` `]` | Step placement depth axis |
| `F` / `H` / `D` / `N` / `P` / `F3` | Fit camera / hull silhouette / dry dock / network links / ports / debug overlay |
| `HERO` `TOP` `SIDE` `FRONT` | Camera presets |
| `Ctrl+Z` / `Ctrl+Shift+Z` / `Ctrl+Y` | Undo / redo |
| `Ctrl+F` / `Ctrl+D` / `Ctrl+Shift+D` / `Ctrl+S` | Search catalog / duplicate part or design / duplicate design / save |
| `Esc` | Cancel active tool or dirty prompt |

Selecting a part exposes a selection bar with context actions (`ADD GIRDER`, `MOUNT`, `PLATE EDGE`, `EXTEND`, `LINK PORTS`, `DUPLICATE`, `DELETE`). Live placement preview shows six stat deltas; the parts tray filters by search/category and reports match counts.

### Battle

| Input | Action |
| --- | --- |
| Left click / Shift+click / drag | Select / toggle ship / box-select |
| `Ctrl+A` | Select all living friendly ships |
| Right click ground / enemy | Move in formation / attack |
| `Ctrl` + right click ground | Attack-move |
| Shift + right click | Queue order instead of preempting |
| `C` | Show/hide command card (state persisted) |
| `G` / `H` / `X` / `Backspace` | Guard / Hold / Stop / cancel last queued order |
| `1`–`5` | ROE: Aggressive / Defensive / Stand Ground / Hold Fire / Return Fire |
| `P` / `F3` / `Esc` | Pause / debug + telemetry overlay / clear selection |
| WASD or arrows / Q E / wheel / middle-drag | Pan / rotate / zoom / drag-pan |

Command card supports header drag, edge/corner resize, collapse (`-`/`+`), reset, and `C` hide/show.

### Navigation / Library / Roster

| Input / control | Action |
| --- | --- |
| `Esc` / `< BACK` / `< MENU` | Backtrack or dirty Save/Discard/Cancel prompt |
| `Ctrl+S` / `Ctrl+D` / `F2` / `Delete` | Save / duplicate / rename / delete active design or fleet |
| `Compare` | 2–3 design side-by-side stats; green better than first selection |
| `TEST SORTIE` | Pick a design and stock enemy for 1v1 battle |

## Interior Work Orders & Unified Preview

- **Work-order rule table:** `data/shipbuilding.json` → `interior_audit.work_order_rules` maps every finding kind to a title, a `{token}` why-template, a primary action, optional alternate actions, and action labels. Mapping: `conduit_through_module` → `REROUTE` primary + `RELOCATE MODULE` alternate; `power_fuel_crossing` → `SEPARATE RACEWAY`; `blocked_link` → `REROUTE`; `module_no_service_access` → `LOCATE`. Every finding yields exactly one card; missing rule mappings are reported as `unmapped_rules` by the pure builder and covered by smoke tests.
- **Read-only per-fix preview:** Cards show the fix's trial-copy clearance, rigidity, mass, and cost deltas using the existing compiler/load-solver/audit path. Preview and hover never mutate the blueprint, document revision, command stack, or dirty flag. Applying a fix (`REROUTE` / `SEPARATE RACEWAY`) executes as one undoable step and re-runs the audit; `RELOCATE MODULE` opens guided relocation with the live Change Preview; `LOCATE` only selects/focuses.
- **Acknowledgments:** The `ACKNOWLEDGE` button parks a card in an `ACKNOWLEDGED (N)` group with one-click `RESTORE`. Keys are deterministic `{rule_id}:{primary_part_token}` (shared-channel findings include both link IDs to remain unique). Acknowledgment is stored as the additive `acknowledged_findings` array on the v3 design record (missing = empty, no version bump, blueprints v4 untouched); keys whose parts are removed or re-keyed disappear on re-audit and are pruned on save. Acknowledgments are advisory and never silence blocking validation errors. Fleet validation warnings and roster/deploy summaries report open interior work orders as open and acknowledged ones as acknowledged.
- **Unified Change Preview card:** One contextual card replaces the old separate placement-preview and clearance/rigidity text blocks. Sections appear only when relevant to the action (`ChangePreview.sections_for_action()`): `locate` → none; `add_node` → Performance + Structure; `add_edge` / `add_panel` / `add_module` / `relocate_module` / `reroute_link` / `separate_raceway` → Performance + Structure + Interior. Performance rows use compare-screen direction semantics (green better / red worse); Structure and Interior rows render as compact flat `ProgressBar` gauges using `GaugeGood` / `GaugeWarn` / `GaugeDanger` / `GaugeNeutral` theme type variations with exact numbers in monospace variations beside them. No per-control styleboxes or rounded corners.
- **Revision cache and deferred routing:** `ShipyardEditor` caches the compiled before-state (compiled stats + audit) per document revision and clears it only when the revision changes or a new design loads. Candidate and work-order preview results are cached per revision + candidate/action signature. Preview trial copies intentionally omit `auto_route_missing()`; link route evaluation happens on Apply (and once per work order per revision when cards are built), so Leviathan hover cycles read the cache without running the full pipeline or auto-router per mouse move.
- **Deferred in this milestone:** CLEAR SPACE highlight for no-service-access cards, drag-to-move internal modules, navigation triad/standard nav changes, cutaway slider, layers strip, and bulk-reroute preview summaries.

## Data And Architecture

All design values live in JSON under `data/`: `hulls.json`, `shipbuilding.json` (grid, budgets, girders/materials, panels, ports, routing, fuel, stress, visuals, `interior` audit/ghost/network controls, `interior_audit.work_order_rules` work-order table, default frames), `components.json` (optional per-component `integrity_multiplier`), `combat.json` (simulation, engagement, mounts, damage types, defense arcs, structural combat with `integrity.module_integrity` per-mass/category ratios and module ray retention, `fuel_runtime` tank conductance/line volume/venting end/breach bounds/fuel-mist FX caps, `impact_fx`, `systems` live cascades/reroute, `pressure` compartment/venting model + thresholds/impulse/cascade/shock/vapor/debug, steering, formations, ROE, debug), `designs_stock.json`, `fleets_stock.json`, `arenas.json`, `palette.json` (210 tokens, 2 documented blue exceptions; no new tokens were added for work orders), `dry_dock.json`, and `starter_templates.json`. Design records remain schema v3 with the additive `acknowledged_findings` array; blueprints remain schema v4.

Key scripts:

```text
scripts/core/         catalog (autoload), game state, roster persistence/migration/session, UI SFX, palette
scripts/shipbuilding/ parts, graph model, placement rules, resource network/A* + live evaluation
                      (module-footprint and opposite-resource avoidance), load solver, panels, mounts,
                      blueprint v1→v4 serializer/compiler, calculator, stat preview, interior audit
                      (pure conduit clearance + service-access checks), interior work orders (rule-table
                      cards + trial-copy action plans), change preview (unified sections/gauges model),
                      layout tradeoff (clearance vs. rigidity), shipyard editor/camera, dry dock
                      builder/prefab, orbital environment, visual builder
scripts/combat/       ship controller (live systems gating + damage-control reroute + pressure/fuel
                      runtime ticks), structural geometry/combat (module OBB ray targets, module
                      integrity/fuel state handoff, post-sever live evaluation + system_events + pressure
                      cascade finalize), compartment system (pure cell-graph derivation), pressure system
                      (pure vent/exchange/classification + shared orifice area), fuel system (runtime tank
                      inventory/venting/dump + link rupture), combat telemetry, debris math, impact effects
                      service (+ vapor & fuel-mist MultiMeshes), section detacher/detached section/wreckage
                      (snapshot-only handoff), weapon bolt, tactical debug overlay (+ pressure fill/leak and
                      module bars/tank readouts F3), RTS camera, components/ (mount offline/destroyed gate,
                      defense arcs, orders, ROE, steering, formation)
scripts/ui/           main router, menu, shipyard, design library + cards, fleet roster, deploy,
                      arena preview, test sortie picker, battle screen, floating command panel
shaders/              orbital sky/planet/atmosphere + shared impact_fx debris shader + vapor_fx soft quads
tests/                smoke_test.gd, runtime_smoke.gd, focus_fire_probe.gd, GUI verification harnesses
```

**Architecture rule:** the shipyard, fleet summaries, and battlefield consume the same `ShipCalculator.calculate_design()` result and the same pure `ResourceNetwork.evaluate_live()` ruleset. Live online state, `evaluate_live()` runtime fuel/blocked-link filters, module integrity/state, compartment/pressure state, tank inventory, and link-rupture state are runtime-only and never serialized into blueprints (v4) or records (v3); links stay as-is. Design-time installed totals and delta-v remain unchanged by runtime fuel. No second stat model exists. Pure graph/geometry/combat functions are isolated for deterministic tests; `SectionDetacher` is the only service that creates rigid bodies; `BattleScreen` owns the fixed-tick loop, system-event stream, and impact FX service. Blueprint serialization is deterministic v4 (sorted IDs, rounded floats); `RosterStore` owns `user://` IO and migration (legacy v2 designs and v1 slot payloads migrate into v4).

## Tests

```powershell
.\run.ps1 -Mode test
```

- `tests/smoke_test.gd` — **542** formula/data checks (validation, ports/routing, module-footprint/opposite-resource routing avoidance + fallback, fuel/delta-v, live `evaluate_live` graph cases, online-vs-installed aggregation, stock-stat regression guard, structural combat, impact event/debris math, compartment derivation determinism/seeded-vs-void, breach-area scaling, exponential decay, equalization conservation, small-leak vs blowout classification, double-hull vacuum buffer, pressure-load cause/cascade cap, module integrity derivation/ratios, module OBB ray ordering/destroyed exclusion, tank vent to zero/dump burst, link rupture → blocked → reroute, structure-loss rupture, interior audit determinism/read-only rules/service-access/blocked-link coverage, work-order rule-table coverage/uniqueness/ack-key determinism+staleness/trial-copy plan purity, unified Change Preview section visibility/gauges/direction verdicts, additive `acknowledged_findings` normalization, layout tradeoff read-only snapshots/deltas/verdicts, runtime-state never serialized/installed totals unchanged, palette guardrail (210 tokens), visuals, dry dock, roster, preview, templates).
- `tests/runtime_smoke.gd` — **484** end-to-end checks (shipyard, save/load, Test Sortie routing, network links, tactical orders/formations/steering, structural severing/detachment, live systems cascade/mount slump/HUD/F3/telemetry/FX, pressure small-breach venting/vapor/blowout kick/shock/load cascade/bounded depth/telemetry/log/F3/replay determinism/victory, module reactor kill cascade, tank drain to engine fuel-offline, only-fuel-trunk rupture drift hulk, fuel-link reroute after rupture, HUD fuel readout, F3 module bars/tank readouts, wreck snapshot one-time vent FX, damage-control reroute/manual links/no-DC permanence, engines-out drift, replay + fx-on/off determinism, impact debris spawn/pause/TTL/caps/determinism, F3 reports, unified Change Preview rows/gauges, work-order apply/undo/ack/restore flows, acknowledgment save/load persistence, revision-cache invalidation, and fleet/roster/deploy open-vs-acknowledged summaries).
- `tests/focus_fire_probe.gd` — headless scripted sustained Rail Cannon probe for steel/aluminum keels + single/double hull comparison + same-class stock 2v2 timing trials; reports combat telemetry, time-to-first-offline/cascade counts, time-to-first-decompression/explosive counts, pressure telemetry, module kills/fuel vent metrics, per-keel module/fuel probe reports, and fx counters.
- Windowed GUI harnesses (`Godot_v4.7.2-stable_win64.exe`): `workorders_gui_verification` (19 checks, 5 captures: work-order cards per rule kind, per-fix preview, hover pulse on link+module, unified Change Preview gauges, apply/undo, acknowledge→save→reload→restore, Leviathan hover handler timing + frame time, zero-stylebox/rounded audit), `components_mode_gui_verification` (20 checks, 6 captures: exterior baseline, interior top view with hidden shell/ghosted externals/forced conduits, audit panel + 3D markers, Z roll and X/Y orbit, internal module picking, finding click-to-select, RELOCATE guided mode + self-free candidate, clearance/rigidity tradeoff panel, relocation commit/undo, REROUTE AUTO CONDUITS, exterior restore), `fuel_gui_verification` (5 checks, 5 captures: tank rupture fuel mist, reactor kill cascade, HUD fuel readout, F3 module bars/tank readouts, wreck vent handoff), `pressure_gui_verification` (5 checks, 4 captures: slow leak vapor plume, blowout plume + kick, F3 compartment fill/leak arrows/opening labels, battle log/telemetry lines), `systems_gui_verification` (5 checks, 3 captures: offline mount slump/HUD badge/grouped log, F3 offline-module + blocked-link coloring, damage-control reroute restore), `impact_gui_verification` (5 checks, 5 captures: breach, penetration exit spall, destroy burst, keel sever, ricochet + timing/fx report), `test_loop_gui_verification` (35 checks, 18 captures), `network_gui_verification` (11 checks, 8 captures), `drydock_gui_verification`, `shipbuilder_workflow_gui_verification`, plus earlier polish/fleet/legacy harnesses. Captures and reports are written under `.userdata/captures/`.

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

The heavy focus-fire keel window remains unchanged (21.22 s steel / 13.25 s aluminum; the aim line misses module OBBs). Stock 2v2 durations drifted longer with module HP/runtime fuel/fuel-link rupture behavior; hull HP and structural constants were deliberately not retuned this session.

## Known Prototype Limits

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
- Deferred interior UX: CLEAR SPACE highlighting for no-service-access cards, drag-to-move internal modules, navigation triad / standard CAD navigation changes, cutaway slider, layers strip, and bulk-reroute preview summaries.
- Balance/pacing values and the dry dock fixture rig are initial approximations for iteration. One arena (`Derelict Reach`) with data-driven spawn layouts exists.
- The dry dock is a fixed deterministic primitive rig with kinematic fixtures; poses are solver outputs, not physics bodies, and never alter blueprints/stats/combat.
- Windowed harnesses are scripted verification passes; human playtesting is still needed for feel.

## Changelog

See `CHANGELOG.md`. Latest entry: **0.16.0** — interior work orders (rule-table cards, per-fix previews, apply/undo, acknowledgment persistence, fleet/deploy open-vs-acknowledged summaries), unified Change Preview card with theme-variation gauges replacing the old preview blocks, compiled before-state revision cache with deferred route evaluation, and the `workorders_gui_verification` harness; on top of 0.15.0 COMPONENTS view and interior audit.
