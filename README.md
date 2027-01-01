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

- **Shipyard:** Freeform girder-graph builder for three hull classes (Kestrel corvette, Bastion frigate, Leviathan destroyer). Nodes/girders snap to a 3D grid with depth stepping; parts render from data through `ShipVisualBuilder` with a shared orbital dry dock, standard CAD navigation, a live corner **view triad**, explicit `BUILD` / `COMPONENTS` workspace tabs, one **layers strip** (Shell Solid/Ghost/Cutaway/Hidden, Silhouette, Modules, Conduits, Ports, Markers + rule filters, Stress, Grid, Dock), and port/network overlays.
- **Components view, layers & cutaway:** `I` (or the `COMPONENTS` tab) opens the interior workspace: shell panels switch to `Shell = Hidden` by default, external modules are ghosted, internal modules stay solid, and conduits are force-rendered at enlarged width. Standard CAD navigation uses MMB drag to orbit, Shift+MMB to pan, wheel to zoom, and RMB drag as the retained alternate orbit; Shift+drag and Alt+left drag remain pan aliases. Camera roll lives on the view triad ring (no Q/E roll): the corner widget projects the live camera basis into 2D primitives, clicking its TOP/SIDE/FRONT faces triggers the existing presets, dragging the ring rolls the camera, and double-clicking resets HERO with zero roll. The layers strip is the single home for layer state (hotkeys stay fast paths): Shell modes Solid / Ghost / Cutaway / Hidden, Silhouette (`H`), Modules, Conduits (`N`), Ports (`P`), Markers (+ per-rule filter chips shared with the work-order list), Stress, Grid, and Dock (`D`). `Shell = Cutaway` reveals an X/Y/Z axis selector and a 0–1 depth slider across hull bounds; parts whose centroid lies beyond the plane are hidden or ghosted per data-driven `beyond_mode` (ghosted parts stay pickable, hidden parts are excluded from picking), recomputed only on plane/revision change with shared cached ghost materials. The pure read-only `InteriorAudit` module flags conduits passing through non-conduit module OBBs, power and fuel links sharing raceway cells, blocked links, and serviceable modules enclosed on all six faces; findings become data-driven work-order cards in the right-panel `INTERIOR WORK ORDERS` section and depth-ignoring 3D primitive markers whose shape and palette tone come from `interior_audit.marker_shapes` (pin / linked bracket / ring). Markers are clickable within a data-driven pick radius, selecting the offending part, focusing its card, and pulsing offender + related objects. Audit findings are advisory only and never change blueprints or stats. Presentation-only layer/nav/cutaway state is persisted globally in `session.json` (active tab, layers, Shell/cutaway, camera preset+roll, marker/work-order filters, collapsed side panels); per-design workspace memory is deferred.
- **Clearance vs. rigidity tradeoff & interior relocation:** Resource auto-routing avoids non-conduit module footprint cells and raceway cells already used by the opposite resource when a clear structural channel exists (falling back to the legacy path only when the corridor is unavoidable); `REROUTE AUTO CONDUITS` re-routes existing non-manual links with one undo step. In COMPONENTS view, drag an internal module straight to a compatible port (moving past the ~6 px threshold) or select it and use `RELOCATE`: hover a mounting port for a ghost preview and a live unified Change Preview (performance, structure, interior + exact kept/rerouted/removed link deltas), plus a compact cursor HUD and temporary girder stress tint, then release/click to commit the same one-undo command. Rigidity never blocks a relocation or added component — it is shown beside clearance so players can deliberately trade hull stiffness for more usable internal space.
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

The shipyard input bindings are enumerated in one data-driven table, `data/shipyard_bindings.json` (`ShipyardBindings`), which is validated for collisions by formula and runtime smoke tests.

| Input | Action |
| --- | --- |
| `1`–`7` | Select / Place Node / Draw Edge / Plate Edge / Mount Module / Link Ports / Delete tool |
| `Delete` / `Backspace` (Select) | Delete selected part (core joint protected) |
| MMB drag | Orbit camera (primary CAD scheme) |
| Shift + MMB drag | Pan camera |
| Wheel | Zoom (RMB + wheel while a placement tool is active steps placement depth instead) |
| RMB drag | Alternate orbit (retained) |
| Shift + drag / Alt + left drag | Pan aliases (also honor Shift/Alt with MMB/RMB) |
| View triad face click (`TOP` / `SIDE` / `FRONT`) | Existing orthographic camera presets |
| View triad ring drag | Roll camera around its look axis (data-driven sensitivity; `Q`/`E` roll removed) |
| View triad double-click | HERO perspective preset with zero roll |
| `I` / `BUILD` `COMPONENTS` tabs | Switch workspace tabs (`BUILD` exterior vs `COMPONENTS` interior audit/work orders/layers) |
| Layers strip controls | Shell (Solid / Ghost / Cutaway / Hidden), Silhouette, Modules, Conduits, Ports, Markers + rule filters, Stress, Grid, Dock |
| Shell = Cutaway + axis/depth | X/Y/Z axis selector and 0–1 depth slider; part-granularity hide/ghost beyond the plane (view-only) |
| Drag an internal module (COMPONENTS + Select), or `RELOCATE` (module selected) | Move an existing module to a compatible mounting port; snap ghost + cursor HUD + link-change preview + stress tint; release on valid port commits one undoable step (Esc / invalid release cancels) |
| `REROUTE AUTO CONDUITS` (COMPONENTS panel) | Opens a pre-apply summary modal (one trial copy): rerouted links, still-cross-module count, mass/cost deltas, affected-link list; Apply commits one undoable step, Cancel leaves the blueprint untouched |
| RMB + wheel (placement active), or `[` `]` | Step placement depth axis |
| `F` | Fit camera |
| `H` / `D` / `N` / `P` | Layer hotkeys: Silhouette / Dock / Conduits / Ports |
| `F3` | Debug overlay |
| `E` | Pointer explode toggle (retained; no camera roll) |
| `HERO` `TOP` `SIDE` `FRONT` | Toolbar camera presets |
| `Ctrl+Z` / `Ctrl+Shift+Z` / `Ctrl+Y` | Undo / redo |
| `Ctrl+F` / `Ctrl+D` / `Ctrl+Shift+D` / `Ctrl+S` | Search catalog / duplicate selected part or design / duplicate design / save design |
| `F2` | Rename design |
| `Esc` | Cancel active tool/drag or dirty prompt |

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
| Command card `SEAL`/`UNSEAL` (toggle) | Seal the selected ship's at-risk compartment bulkheads, or reopen them when already sealed (restores gas exchange and crew/DC transit; logs each step) |
| Command card `VENT` (hold-to-confirm) | Emergency vent the selected ship's at-risk compartment to vacuum through an online `vent_hatch` (irreversible; logs the vent and pressure drop) |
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
- **Drag-to-relocate (COMPONENTS + Select):** Pressing an internal module and moving past `interior.drag_threshold_px` (6 px) starts the same trial-copy relocation planner/commit command as guided `RELOCATE` — identical target ⇒ byte-identical blueprint, undo entry, and audit findings. Drag ray-picks and snaps to the nearest compatible mounting port (port type, occupancy, AABB overlap, envelope, budgets, connectivity via `PlacementRuleEngine`), reuses the valid/warning/invalid placement ghost + snap dots, and commits one undoable composite command (module move + link drops/reroutes) that flashes the moved module and new links with existing place/connect cues. Release under threshold remains click-select; invalid/empty release denies and restores state; `Esc` restores pre-drag selection/tool/preview/blueprint exactly; undo/redo round-trips position and links; acknowledgment keys touching moved modules/links go stale and prune on save per 0.16.0 semantics.
- **Link-change preview, cursor HUD & stress tint:** A transient `HudPanel` label near the pointer echoes the cached Change Preview data (`Clearance Δ`, `Stress before → after`, `Mass/Cost Δ`, `Links: N rerouted · M dropped · ±X t`). The Change Preview card's Interior section lists exactly which links will be rerouted / removed / kept with per-link mass/cost deltas (`LinkChangePreview.evaluate_relocation()` on a trial copy). While a relocation candidate is live (drag or guided), girders are temporarily tinted by stress ratio using the F3 stress colors without enabling the debug overlay (optional silhouette outline tint); temporary materials clear on commit/cancel. Pointer motion within a snap performs zero compile/audit/route; candidate/link previews cache per revision + snap signature and full route evaluation runs once per distinct snap signature per revision (Leviathan cached snap-change handler ~1.1 ms; same-snap pointer moves ~0.14 ms in the harness).
- **Marker shapes & click-to-card:** `interior_audit.marker_shapes` maps each rule to a primitive-built marker: `conduit_through_module` → pin (danger), `power_fuel_crossing` → linked bracket (warn), `blocked_link` → ring (danger), `module_no_service_access` → ring (accent/amber). Markers are clickable within `interior_audit.marker_pick_radius` and take precedence over part picking; clicking selects the offending part, scrolls/focuses its work-order card, drives the footer hover readout, and reuses the 0.16.0 card-hover pulse for offender + related objects. Empty-space click clears selection/focus/pulse as before.
- **Acknowledgments:** The `ACKNOWLEDGE` button parks a card in an `ACKNOWLEDGED (N)` group with one-click `RESTORE`. Keys are deterministic `{rule_id}:{primary_part_token}` (shared-channel findings include both link IDs to remain unique). Acknowledgment is stored as the additive `acknowledged_findings` array on the v3 design record (missing = empty, no version bump, blueprints v4 untouched); keys whose parts are removed or re-keyed disappear on re-audit and are pruned on save. Acknowledgments are advisory and never silence blocking validation errors. Fleet validation warnings and roster/deploy summaries report open interior work orders as open and acknowledged ones as acknowledged.
- **Unified Change Preview card:** One contextual card replaces the old separate placement-preview and clearance/rigidity text blocks. Sections appear only when relevant to the action (`ChangePreview.sections_for_action()`): `locate` → none; `add_node` → Performance + Structure; `add_edge` / `add_panel` / `add_module` / `relocate_module` / `reroute_link` / `separate_raceway` → Performance + Structure + Interior. Performance rows use compare-screen direction semantics (green better / red worse); Structure and Interior rows render as compact flat `ProgressBar` gauges using `GaugeGood` / `GaugeWarn` / `GaugeDanger` / `GaugeNeutral` theme type variations with exact numbers in monospace variations beside them. No per-control styleboxes or rounded corners.
- **Revision/snap-signature cache:** `ShipyardEditor` caches the compiled before-state (compiled stats + audit) per document revision and clears it only when the revision changes or a new design loads. Candidate, relocation link-change, and work-order preview results are cached per revision + candidate/snap/action signature (link disposition derives cheaply from port adjacency + existing link records; the full trial route evaluation is cached once per distinct snap signature per revision). Pointer motion between ports does ghost transform + port pick only; work-order hover/preview trial copies still defer route evaluation except their one cached evaluation, so Leviathan hover and drag cycles read cache without running the full pipeline or auto-router per mouse move.
- **Deferred in this milestone:** CLEAR SPACE highlight for no-service-access cards and per-design workspace memory (0.18.0 added the standard CAD view triad, layers strip, part-granularity cutaway, marker filters, global workspace persistence, and bulk-reroute pre-apply summary).

## Navigation, Layers, Cutaway & Workspace

- **View triad:** a corner `Control` (`scripts/ui/view_triad.gd`) draws a palette-token, squared-corner panel using primitive 2D projections of the live camera basis (no second 3D viewport). Clickable `TOP` / `SIDE` / `FRONT` face chips call the existing orthographic presets, dragging the ring rolls the camera (sensitivity from `dry_dock.json` → `triad`), and double-clicking resets HERO with zero roll. `ShipyardCamera` keeps `roll` in its orbit/view state.
- **Layers strip:** replaces the scattered toolbar toggles as the single home for layer state. Rows: Shell (`Solid` / `Ghost` / `Cutaway` / `Hidden`), Silhouette (`H`), Modules, Conduits (`N`), Ports (`P`), Markers (+ per-rule filter chips `CONDUIT` / `RACEWAY` / `BLOCKED` / `ACCESS`), Stress, Grid, Dock (`D`). Hotkeys remain fast paths and stay synchronized with the strip. All presentation toggles are view-only: they never mutate the blueprint, revision, dirty flag, undo stack, stats, or audit.
- **Cutaway:** `data/shipbuilding.json` → `cutaway` defines axes, default axis/depth, `beyond_mode` (`ghost` default; `hide` supported), and shared ghost color/alpha. When Shell = Cutaway, the strip shows axis (X/Y/Z) and a 0–1 depth slider spanning hull bounds. The plane threshold slides from the max side toward the min side; parts whose centroid lies beyond are hidden (`hide`) or ghosted (`ghost`). Ghosted parts remain pickable; hidden parts are excluded from picking. Partition is part-granularity O(parts) and cached per revision + plane signature; moving the slider only recomputes on depth/axis/revision change, shares one cached ghost material, and performs no per-frame material allocation churn. The cutaway is view-only and has no shader clip planes, CSG, or mesh surgery.
- **Marker filters:** rule-type chips filter both 3D markers and the work-order list consistently through `WorkspaceState.filter_audit_report()`; filter state is persisted with layer state and normalized on load.
- **Workspace tabs & persistence:** `BUILD` and `COMPONENTS` workspace tabs host the existing exterior builder vs interior audit/work orders/tradeoff/relocation/layers surfaces. Last-used global workspace state is stored in `RosterStore` `session.json` under `shipyard_view` (additive keys, no schema bump): active tab, layers + Shell mode + cutaway axis/depth/mode, camera preset + roll, marker/work-order filters, and collapsed left/right panels. Missing keys normalize to defaults (`build`, solid shell, all layers on, cutaway X/0.0/ghost, open panels). Per-design workspace memory is deferred.
- **Bulk reroute summary:** `REROUTE AUTO CONDUITS` computes one pure trial copy (`BulkReroutePreview`) and opens a `ModalDialog` pre-apply summary: `N links re-routed · M still cross modules · mass +X t · cost +Y cr` plus the affected-link list. Apply commits the exact trial links as one undoable composite command (audit re-runs, acknowledgments go stale naturally); Cancel leaves the blueprint byte-identical. Per-finding `SEPARATE RACEWAY` keeps its 0.16.0 preview. No auto-fix or blocking gate is introduced.
- **Known limits:** cutaway is part-granularity (centroid partition, no per-triangle clipping); per-design workspace memory and CLEAR SPACE highlighting remain deferred.

## Data And Architecture

All design values live in JSON under `data/`: `hulls.json`, `shipbuilding.json` (grid, budgets, girders/materials, panels, ports, routing, fuel, stress, visuals, `interior` audit/ghost/network/drag-threshold/marker-pick controls, `interior_audit.work_order_rules` work-order table + `interior_audit.marker_shapes` marker table, `cutaway` axis/depth/beyond-mode/ghost controls, default frames), `shipyard_bindings.json` (single data-driven shipyard input binding table), `components.json` (optional per-component `integrity_multiplier`), `combat.json` (simulation, `camera` zoom/pan bounds, engagement, mounts, damage types, defense arcs, structural combat with `integrity.module_integrity` per-mass/category ratios and module ray retention, `fuel_runtime` tank conductance/line volume/venting end/breach bounds/fuel-mist FX caps, `impact_fx`, `systems` live cascades/reroute, `pressure` compartment/venting model + thresholds/impulse/cascade/shock/vapor/debug, steering, formations, ROE, debug), `designs_stock.json`, `fleets_stock.json`, `arenas.json` (`engagement_scale`, planar-ready `half_y`, capital spawn rules), `palette.json` (210 tokens, 2 documented blue exceptions; no new tokens were added for 0.18.0 triad/layers/cutaway — existing palette tokens only), `dry_dock.json` (camera + `triad` geometry/color/sensitivity controls), and `starter_templates.json`. Design records remain schema v3 with the additive `acknowledged_findings` array; blueprints remain schema v4; global workspace prefs remain additive keys inside `session.json` `shipyard_view`.

Key scripts:

```text
scripts/core/         catalog (autoload), game state, roster persistence/migration/session, UI SFX, palette
scripts/shipbuilding/ parts, graph model, placement rules, resource network/A* + live evaluation
                      (module-footprint and opposite-resource avoidance), load solver, panels, mounts,
                      blueprint v1→v4 serializer/compiler, calculator, stat preview, interior audit
                      (pure conduit clearance + service-access checks), interior work orders (rule-table
                      cards + trial-copy action plans), change preview (unified sections/gauges model),
                      link change preview (trial-copy link kept/rerouted/removed dispositions),
                      layout tradeoff (clearance vs. rigidity), link change preview, bulk reroute
                      preview (trial-copy summary/trial source), cutaway state (plane math/partition),
                      workspace state (layers/filters normalization/filtering), binding table
                      (data-driven input audit), shipyard editor/camera, dry dock builder/prefab,
                      orbital environment, visual builder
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
                      arena preview, test sortie picker, battle screen, floating command panel,
                      modal dialog, view triad widget
shaders/              orbital sky/planet/atmosphere + shared impact_fx debris shader + vapor_fx soft quads
tests/                smoke_test.gd, runtime_smoke.gd, focus_fire_probe.gd, GUI verification harnesses
```

**Architecture rule:** the shipyard, fleet summaries, and battlefield consume the same `ShipCalculator.calculate_design()` result and the same pure `ResourceNetwork.evaluate_live()` ruleset. Live online state, `evaluate_live()` runtime fuel/blocked-link filters, module integrity/state, compartment/pressure state, tank inventory, and link-rupture state are runtime-only and never serialized into blueprints (v4) or records (v3); links stay as-is. Design-time installed totals and delta-v remain unchanged by runtime fuel. No second stat model exists. Pure graph/geometry/combat functions are isolated for deterministic tests; `SectionDetacher` is the only service that creates rigid bodies; `BattleScreen` owns the fixed-tick loop, system-event stream, and impact FX service. Blueprint serialization is deterministic v4 (sorted IDs, rounded floats); `RosterStore` owns `user://` IO and migration (legacy v2 designs and v1 slot payloads migrate into v4).

## Damage-Control Simulation (0.19.0)

An opt-in first playable damage-control layer: the same incident can cripple one ship and leave another limping because of compartment layout, routing, equipment, and crew readiness.

- **Localized releases.** Tank and line releases resolve to a compartment or to exterior vacuum, and fuel is booked once (`total_lost`) then tracked as retained, vented, burned, or purged.
- **Compartment fire.** Pressure, oxygen, released fuel, heat, and fire are separate per-compartment state. Ignition needs fuel, oxidizer, pressure, and an ignition event; a pressurized inert space is not habitable, and decompression is a separate event. Heat damage flows through the existing structural/module damage functions.
- **Physical isolation.** `FuelBranchGraph` derives shared pipework from the live fuel routes. A valve sits on a routing cell: closing one on a private run cuts only that feed, closing one on a shared trunk cuts every feed that crosses it. Reopening never repairs a rupture. A CO2 purge of an already isolated branch removes its fuel and leaves it carrying no usable fuel.
- **Design-time redundancy.** The shipyard's **Fuel Feed Redundancy** stat and the new `shared_fuel_trunk` interior-audit rule use the same topology the battle uses, so you can see a single point of failure before the fight (the stock Kestrel's two ion drives share 2.5 m of fuel routing; the Bastion's feeds are independent).
- **Routing that respects isolation.** Automatic recovery never rebuilds a route across an isolated branch and never re-routes a feed the crew deliberately cut.
- **Crew standardization.** Teams are formed by response-capable modules (damage control, command bridge, crew quarters) and have a home zone, a procedure profile, and a readiness value. A response runs travel → setup → work: a backup crew must cross the ship (destroyed bulkheads are never bypassed), a mismatched procedure adds 2 s of setup, and a fatigued team works slower. The team that can start soonest wins the incident, so a local crew beats a remote specialist and a standardized backup beats a mismatched one. Standardization never adds crew or bypasses destroyed access.
- **F3 overlay.** Compartment oxygen, released fuel, active fire, valve state (with `TRUNK` marking shared pipework), the current response job, and feed redundancy mode, plus causal log lines.

Enable it in a sandbox battle with a `combat_overrides` block (`{"damage_control_sim": {"enabled": true}}`) or flip `data/combat.json` → `damage_control_sim.enabled` (stock battles are unchanged while it is off). Model reference: `docs/DAMAGE_CONTROL.md`.

```powershell
# Repeatable scenario (headless)
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path . res://tests/damage_control_scenario.tscn
# Windowed sandbox with the hangar incident running
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe" --path . res://tests/damage_control_scenario.tscn
```

```
SHARED ROUTE: engines_online=0 thrust=0.000 hull_hp=3900.00 feed=shared trunks=1 valves=[Hangar=isolated/trunk] fire=["B"]
INDEPENDENT ROUTE: engines_online=1 thrust=460.000 hull_hp=3900.00 feed=independent trunks=0 valves=[Hangar=isolated] fire=["B"]
CREW COMPATIBLE BACKUP: assigned=2 started=92 travel=1.5s setup=0.0s hops=1
CREW UNFAMILIAR BACKUP: assigned=2 started=211 travel=1.5s setup=2.0s hops=1
CREW LOCAL (in the zone): assigned=2 started=2 travel=0.0s setup=0.0s
```

## Capital Ship / Carrier-Ready Hull (0.20.0)

`argus_dreadnought` is a fourth hull class: a capital hull roughly 4-5x the
footprint of a Leviathan (20 x 6 x 40 m), 60 base crew, 220 bunks, 4500 hull
HP. It is **carrier-ready by layout only** - there are no strike craft,
launch mechanics, pilot AI, or flight-deck systems.

- **Hull record / budget / legacy frame**: `data/hulls.json`,
  `data/shipbuilding.json` -> `hull_budgets.argus_dreadnought` (151 nodes,
  359 edges, 40 module slots) and `default_frames.argus_dreadnought`.
- **Volumetric template**: `data/hull_templates.json` -> `argus_dreadnought`.
  It opts into new *optional* template fields that leave the three existing
  hulls byte-identical: `sealed_bulkheads` (transverse pressure bulkheads at
  the bulkhead stations), `outer_girder` / `brace_girder` /
  `outer_material` / `brace_material`, and `preferred_x_overrides` (per
  component/category station preference used to steer a hangar into its own
  section instead of post-hoc module surgery).
- **Compartment layout**: six sealed compartments - bow armour section, command
  bridge, machinery bay (reactors, damage control, capacitor), a **700 m3
  hangar bay**, and an aft fuel/antimatter section, plus two unpressurised
  sections. The hangar holds the pilot pool (`crew_quarters`) and emergency
  vent hardware (`vent_hatch`) and contains no reactors.
- **Stock designs** (`data/designs_stock.json`):
  `stock_argus_carrier` (hangar-focused, minimal weapons, 30 modules, mass
  8093 t, cost 51554, crew 124/220) and `stock_argus_siege` (heavy weapons,
  36 modules, mass 8356 t, cost 58843, crew 145/220). Both validate, route
  fully (no blocked links, no offline modules), and are selectable in Deploy
  and Test Sortie.
- **Regeneration**: `tests/argus_stock_builder.gd` regenerates both stock
  designs from the template (re-runnable; it replaces only Argus entries).

`vent_hatch` is now a functional seal/vent action (see **Seal & Vent (0.21.0)**);
crew evacuation before a vent (the evacuation race and crew deaths) remains
deferred.

```powershell
# Headless capital battle (balance + determinism)
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path . res://tests/argus_battle_scenario.tscn
# Windowed GUI verification (requires a display)
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe" --path . res://tests/argus_gui_verification.tscn
```

## Thin Gameplay Loop: Hold the Line (0.22.0)

The first playable objective loop, blending the fleet-command pressure of an Empire-at-War-style battle with the systems-consequence engineering of a Kerbal-style sim:

- **Objective**: from the main menu, **HOLD THE LINE** launches a single flagship (stock Argus carrier, damage control enabled). Keep the flagship alive and its `command_bridge` module online until relief arrives at 60 s. The HUD strip shows `RELIEF` seconds, `WAVES n/N`, and `COMMAND ONLINE/LOST`.
- **Enemy pressure**: raider waves (stock Bastion frigates) arrive on a fixed schedule (t=0, 18 s, 38 s); each wave is announced in the battle log and spawns at the arena's red points.
- **Consequence for damage/venting**: the objective is tied to the live `module_states` online gating. Venting a compartment takes its modules offline, so venting the bridge compartment cuts the command link and immediately fails the objective (`COMMAND LINK LOST`); losing the flagship fails as `FLAGSHIP LOST`. Surviving to relief ends in `OBJECTIVE HELD`.
- **Determinism**: scenario timing is tick-based with no gameplay RNG; wave schedules and objective state are data-driven in `data/combat.json` → `gameplay_loop.scenarios.hold_the_line`.

```powershell
# Headless thin-loop verification
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path . res://tests/gameplay_loop_scenario.tscn
```

## Seal & Vent (0.21.0)

`vent_hatch` is now a working mechanic instead of a placement seam.

- **Forced vent (`vent_section`)**: adds `forced_vent_area` to the target compartment's external opening. The pressure tick uses the existing vent math; the opening is re-applied on every topology re-evaluation so it stays sticky across damage. Requires an online `vent_hatch` in that compartment; without hardware the order is rejected with an actionable log line. Manual vent is deliberate and irreversible.
- **Vacuum consequences**: modules in a vented compartment go offline through the existing online gating (vacuum gating in `refresh_live_state`); the compartment becomes impassable to crew/DC transit, so response jobs reroute or cancel with `access_lost`. The vent plume is emitted through `ImpactEffects` vapor openings; a loud log line and pressure-gauge drop mark the event.
- **Seal (`seal_section` / `unseal_section`)**: sets a runtime `sealed` flag on the compartment's intact internal boundaries, removing them from gas exchange (`exchange_links`) and crew transit. The command-card `SEAL` button is a toggle: on an already-sealed section its label flips to `UNSEAL`, and pressing it reopens the section (restoring gas exchange and DC routing) with a log line. Breached boundaries cannot be door-sealed (patching is deferred).
- **Automatic DC vent**: only fires when the zone has an online `vent_hatch`, an online coordinator, and no crew response pool in that zone (evacuation race is D2, deferred). When withheld, one throttled log line per compartment/reason names the cause (crew pool present, offline hatch, or offline coordinator) — no silent no-ops.
- **Determinism / state**: all seal/vent state is runtime-only (no schema bump), uses no RNG, and the original three hulls remain byte-identical.

```powershell
# Windowed seal/vent verification (requires a display)
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe" --path . res://tests/seal_vent_gui_verification.tscn
```

## Super-Capital Carrier Hull (Pennant class)

`pennant_carrier` is a new **twin-flight-pod super-capital carrier** class. It is
original IP: function-first geometry only, no named or inscribed reference, no
alligator-head bow, no bone/ribbed surface treatment, no new palette tokens, no
meshes.

### Silhouette (measured from the generated frame)

| Feature | Detail |
| --- | --- |
| Length | 198 m (13 stations at 16.5 m) |
| Beam | 74 m (midbody 34 m + 6 m pylons + two 14 m pods) |
| Height | 25 m |
| Bow | Narrowed, windowless armored sensor prow (`width_scale 0.50`) |
| Midbody | Widened beam around the vitals (citadel) |
| Stern | Flat transom (`width_scale 0.85`), not a tapered point; engines on the transom, thrust axis on the hull centreline |
| Flight pods | Port + starboard, 84 m x 14 m x 10 m each, sealed hangar compartments on pylon edges |
| Flight ops | One primary `flight_ops` console in the central hull (citadel); each pod carries a crew pool and two emergency vent hatches |

**Scale rationale.** The carrier is ~200 m in the game's compressed units. That
is ~5x the Argus hull record's advertised length and ~6.6x the Argus generated
frame, and ~14x a Leviathan. It is *not* a true-scale capital: proportions are
translated, meters are not. The pods clear a Leviathan-length hull (14.3 m
generated) with a large margin; that is a sizing constraint only - docking is
not implemented.

### Generator extension (data-driven, opt-in)

`HullTemplateGenerator` gained two additive, opt-in blocks. Hulls without them
generate byte-identical frames (verified by digest against the pre-change
baseline for all four original hulls and both Argus stock designs).

- `max_ring_edge_length` - subdivides each cross-section side so no ring edge
  exceeds the construction limit. The crown and side mids always land exactly on
  a chain node; caps and bulkheads are split into one transverse panel per
  segment so they still tile the whole cross section.
- `pods` - a secondary sealed shell with its own stations, panels, bulkheads,
  decks, pylon edges, and module loadout, built by the same ring/rail/panel
  code as the main hull.
- `routing_overrides` - per-hull auto-route reach and channel search radius
  (generation only) so a 198 m hull can be fully routed.
- `loadout_x_overrides` - per-loadout-entry preferred station, used to split
  reactors and damage-control coordinators across separate compartments.

### Loadout contract (generator)

`HullTemplateGenerator.generate_blueprint()` has exactly one rule, with no
flags and no second knob:

| `options` | Result |
| --- | --- |
| `loadout` present | It is the **complete** module spec. `[]` means zero modules, pods included; a non-empty list means exactly those modules. |
| `loadout` absent | The hull template default: the base loadout plus the pod fittings, resolved through one channel. |

The two shipyard call sites - **Class Skeleton** and the starter-template modal -
pass `[]`, so a skeleton is bare for every hull, pods included. A **Stock Ship**
asks for nothing and is fully fitted. `tests/carrier_stock_builder.gd`
regenerates the stock design through that same default path.

### Flight-ops doctrine

Flight ops is a build decision, not an enforced rule. `flight_ops` is an
ordinary catalog part and is player-placeable in a pod or in the central hull,
so all three shapes are buildable:

- **Centralized (stock default).** A single primary console inside the citadel.
  It sits inside the armored belt, so it is the survivable option, but it is one
  point of failure and it is farther from pod incidents, which makes damage
  control travel slower once that model lands.
- **Distributed.** One console per pod. Lose a pod and the other still flies,
  and DC response is local and fast - but pods sit outside the citadel, so this
  is the exposed, lightly armored option.
- **Hybrid.** A protected primary in the citadel plus a small backup console in
  one pod.

The choice is template and player data only; nothing in code requires a console
per pod, and no command-authority handoff exists.

### Pod seams (recorded, not built)

The eventual strike-craft milestone will need geometry long before it needs
mechanics, so the pod template records that geometry now as data annotations
(`seams` on each pod):

- **Pod ends are the future bay doors.** Larger craft would enter and leave
  through the pod ends with traffic parallel to the pod axis, and every door is
  recorded `sealed`. No door module exists.
- **Pod flanks are the future launch tubes.** Fighters would launch
  perpendicular from a tube row along the outer flank, with larger-craft tubes
  forward-most. No tube module exists.
- Proportions for that work: the pods are ~42% of hull length (84 m of 198 m),
  with room for a Leviathan-length hull.

There are deliberately no `bay_door` / `launch_tube` parts and no launch,
docking, or strike-craft behaviour: a door that cannot open is a dead module.
The annotations are validated (bay doors must sit on pod end stations, tubes
must face perpendicular, stations must exist) and are resolved onto frame nodes
inside the generator; they are not serialized into blueprints, which carry only
buildable structure and modules. The template data is the authoritative record.

### Hull budget (measured)

| Budget | Value |
| --- | --- |
| `max_nodes` / `max_edges` | 332 / 687 (exact frame) |
| `max_module_slots` | 80 (stock design installs 58) |
| `max_mass` / `max_cost` | 130,000 t / 300,000 (stock 96,816 t / 230,785) |
| Structure cells | ~28,400 (routing cap 120,000) |
| Compartments | 14 derived in battle |

### Command and survivability

All command parts are ordinary catalog parts and are player-placeable; nothing
is hardcoded. `command_bridge`, the new `battle_bridge` (secondary conn), and
the new `executive_station` (XO) are steered by template data into **three
physically separate compartments**; the stock `flight_ops` console is
centralized in the citadel (see Flight-ops doctrine).
Reactors are split across five compartments, the two damage-control
coordinators are separated, and sealed bulkheads seal every bay. Command-authority
handoff is explicitly **deferred** - the parts exist so the redundancy is
buildable, not because a handoff mechanic exists.

### Shipyard presentation

The carrier declares `presentation.dry_dock = false` in `data/hulls.json`. The
dock rig, its adaptive fixture solver, and placement retraction are skipped for
it and the D toggle no-ops; the orbital environment and planet stay. Its
`presentation.camera` block widens `max_distance`, `max_ortho_size`, and `far`
so the ship-only fit can frame ~200 m. Other hulls keep the dock unchanged.

### Arena and engagement scale

`data/arenas.json` is the single source of spatial engagement scale. Each arena
declares `engagement_scale` (small modes **k=1**; capital modes under
`capital_spawn_rules` use **k=10**, tunable in the 8-12 band) and a 3D-ready
`half_y` (default **0**, a planar slab). `arena_for_records()` resolves the
capital layouts for hulls over the length threshold and multiplies the arena
half extents, spawn separations, and `half_y` by k. `BattleScreen._apply_arena_bounds()`
then pushes the same transform through `RosterStore.build_engagement_scaled_combat_config()`
before ships spawn: simulation extents/grid/arrival, obstacle positions and
radii, scenario spawns, steering acceleration/arrival/slowdown/padding/lookahead/obstacle
margin, formation spacing/clearance, pursuit/acquisition (sensor) radii, ship
max speed/accel, weapon ranges and projectile speeds, camera distance/far/pan
bounds, and debug overlay radii all scale together. Turn rates (rad/s) stay
unscaled so turning circles scale with the engagement, and ship geometry,
structural ray ranges, damage, fire rates, and RNG are untouched. Small modes
take the k=1 identity path and stay byte-identical.

The `camera` block in `data/combat.json` makes the tactical camera data-driven
(`fov`, `near`/`far`, default/min/max distance, pan bounds/margin, zoom steps).
Its bounds expand to the resolved arena. After spawning, `BattleScreen` fits
the opening view to the resolved player fleet spawns via `RtsCamera.frame_points()`:
the target centers on their centroid and distance zooms out from the configured
default only when needed (1v1 keeps `116*k` and places the blue hull at viewport
center; 4v4 frames all four blue hulls instead of leaving the outer wings off
screen). The capital spawn layout is the original formation shape scaled to 0.45
in base data so the k=10 staging is clear of hulls at 1v1-4v4 and already inside
scaled sensor/weapon range. The stock carrier's data `thrust_multiplier` (7.0)
raises its base speed from ~0.21 to ~1.50 u/s (~15 u/s at k=10), so it can
actually transit and maneuver in the km-scale arena.

`WeaponBolt` keeps flight time invariant under the transform: its 260 m travel
reference and 20 m/s speed floor scale by `engagement_scale` (speed itself is
already scaled), so a 78 u/s missile's k=10 780 m/s shot flies ~3380 m before
expiry rather than stopping at ~1950 m short of a 2201.6 m six-sensor missile
range. In the F3 debug overlay `steering_vector_scale` stays unscaled for world
velocity arrows (already in scaled m/s, avoiding k^2 growth) while unit-length
steering directions use a separate `steering_direction_scale = scale * k`.

Movement remains planar this session: ships clamp `y=0` even when `half_y` is
declared, and `ArenaPreview` draws the slab (a zero-depth planar slab for
`half_y=0`, a front elevation strip for nonzero `half_y`). `DeployScreen`
configures its `ArenaPreview` with `arena_for_records()` resolved from both
selected fleets' design records, so Pennant selections show the resolved
capital bounds and scaled layout. 3D movement/orders and the 6-arc defense
conversion are the next milestones.

## Tests

```powershell
.\run.ps1 -Mode test
```

- `tests/smoke_test.gd` — **674** formula/data checks (validation, ports/routing, module-footprint/opposite-resource routing avoidance + fallback, fuel/delta-v, live `evaluate_live` graph cases, online-vs-installed aggregation, stock-stat regression guard, structural combat, impact event/debris math, compartment derivation determinism/seeded-vs-void, breach-area scaling, exponential decay, equalization conservation, small-leak vs blowout classification, double-hull vacuum buffer, pressure-load cause/cascade cap, module integrity derivation/ratios, module OBB ray ordering/destroyed exclusion, tank vent to zero/dump burst, link rupture → blocked → reroute, structure-loss rupture, interior audit determinism/read-only rules/service-access/blocked-link coverage, work-order rule-table coverage/uniqueness/ack-key determinism+staleness/trial-copy plan purity, unified Change Preview section visibility/gauges/direction verdicts, additive `acknowledged_findings` normalization, layout tradeoff read-only snapshots/deltas/verdicts, marker-shape table coverage/palette tones, cheap link dispositions on hand-built graphs, trial-copy link-change evaluation purity/deltas, Change Preview interior link list, runtime-state never serialized/installed totals unchanged, binding-table collision/lookup audit, workspace state defaults/round-trip/filter consistency, cutaway plane/partition math, engagement-scale transform coverage (k=1 identity, every spatial constant, unscaled turn rates/geometry/ray ranges, `half_y` default, carrier thrust), bulk reroute trial-copy purity/summary equality, palette guardrail (210 tokens), visuals, dry dock, roster, preview, templates).
- `tests/runtime_smoke.gd` — **557** end-to-end checks (shipyard, save/load, Test Sortie routing, network links, tactical orders/formations/steering, structural severing/detachment, live systems cascade/mount slump/HUD/F3/telemetry/FX, pressure small-breach venting/vapor/blowout kick/shock/load cascade/bounded depth/telemetry/log/F3/replay determinism/victory, module reactor kill cascade, tank drain to engine fuel-offline, only-fuel-trunk rupture drift hulk, fuel-link reroute after rupture, HUD fuel readout, F3 module bars/tank readouts, wreck snapshot one-time vent FX, damage-control reroute/manual links/no-DC permanence, engines-out drift, replay + fx-on/off determinism, impact debris spawn/pause/TTL/caps/determinism, F3 reports, unified Change Preview rows/gauges, work-order apply/undo/ack/restore flows, acknowledgment save/load persistence, revision-cache invalidation, fleet/roster/deploy open-vs-acknowledged summaries, drag-to-relocate input path/threshold/cancel/deny, drag–guided commit parity, preview purity + zero pointer-move compile/audit/route counters, snap-signature cache hit/miss/invalidation, module+link undo/redo, ack staleness on moved modules, tint lifecycle, marker shapes/click-to-card/hover/empty-clear, view-triad faces/ring-roll/HERO reset, CAD nav + aliases, RMB+wheel/bracket depth, Q/E roll removal, layers strip/cutaway hide-vs-ghost picking/cache recompute, marker filter consistency, bulk reroute modal/cancel/apply/undo parity, workspace persistence round-trip and defaults, capital-scale battle resolution with base-times-scale stats/camera expectations, opening-camera viewport projection checks at 1v1/4v4/small, a real six-sensor missile flight to target, steering velocity-vs-direction arrow lengths, `DeployScreen` resolved-arena preview from both fleets, planar `half_y=0` clamp, and small-mode k=1 regression).
- `tests/damage_control_scenario.tscn` — **26** damage-control checks (shared-route drift, independent-route thrust preservation, feed-redundancy classification, ignition gating, vacuum venting, split/merge preservation, shared-trunk vs private-run isolation, alternate-route survival, reopen-versus-rupture, CO2 purge rules, reroute-respects-isolation, crew standardization timing with travel, shipyard stat/audit agreement, deterministic replay) plus seal/vent gating, forced vent stickiness, vacuum module offline/impassability, seal gas/transit blocking, seal→unseal restore, auto-vent gating + withheld-reason throttled feedback (crew pool, offline hatch, offline coordinator), no-RNG determinism, plus the windowed sandbox demo.
- `tests/gameplay_loop_scenario.tscn` — **6** headless checks for the thin Hold the Line loop: staging, timed wave pressure, wave log announcements, OBJECTIVE HELD on relief, command-link-loss defeat, and deterministic replay.
- `tests/argus_battle_scenario.tscn` — 4 headless capital-hull checks: a 2v2 Argus engagement stages, resolves inside the simulation cap, derives sealed compartments in battle, and replays byte-identically. Runs as part of `.\run.ps1 -Mode test`.
- `tests/carrier_battle_scenario.tscn` � **11** headless capital checks: stock carrier capital-scale staging (k=10, scaled extents/speed/range/camera, unscaled turn rate/hull), non-overlapping 1v1-4v4 spawn layouts, small-ship k=1 control staging, carrier sealed compartments, and byte-identical focus-fire replay. Runs as part of `.\run.ps1 -Mode test`.
- `tests/argus_gui_verification.gd/.tscn` — windowed harness for the Argus shipyard/battle/F3 view and squared-theme audit (requires the GUI executable; it refuses to run headless).
- `tests/argus_stock_builder.gd` — re-runnable generator for the two Argus stock designs.
- `tests/focus_fire_probe.gd` — headless scripted sustained Rail Cannon probe for steel/aluminum keels + single/double hull comparison + same-class stock 2v2 timing trials; reports combat telemetry, time-to-first-offline/cascade counts, time-to-first-decompression/explosive counts, pressure telemetry, module kills/fuel vent metrics, per-keel module/fuel probe reports, and fx counters.
- Windowed GUI harnesses (`Godot_v4.7.2-stable_win64.exe`): `workspace_gui_verification` (17 checks, 7 captures: view triad, CAD nav, layers strip, Leviathan cutaway peel, bulk modal, marker filters, reload persistence, orbit/cutaway frame times, zero-stylebox/rounded audit), `drag_gui_verification` (15 checks, 8 captures: drag ghost + cursor HUD, link-change preview, commit flash, marker shapes across pin/linked-bracket/ring, click-to-card, stress-tint lifecycle, Leviathan drag timing + frame time, zero-stylebox/rounded audit), `workorders_gui_verification` (19 checks, 5 captures: work-order cards per rule kind, per-fix preview, hover pulse on link+module, unified Change Preview gauges, apply/undo, acknowledge→save→reload→restore, Leviathan hover handler timing + frame time, zero-stylebox/rounded audit), `components_mode_gui_verification` (20 checks, 6 captures: exterior baseline, interior top view with hidden shell/ghosted externals/forced conduits, audit panel + 3D markers, Z roll and X/Y orbit, internal module picking, finding click-to-select, RELOCATE guided mode + self-free candidate, clearance/rigidity tradeoff panel, relocation commit/undo, REROUTE AUTO CONDUITS, exterior restore), `fuel_gui_verification` (5 checks, 5 captures: tank rupture fuel mist, reactor kill cascade, HUD fuel readout, F3 module bars/tank readouts, wreck vent handoff), `pressure_gui_verification` (5 checks, 4 captures: slow leak vapor plume, blowout plume + kick, F3 compartment fill/leak arrows/opening labels, battle log/telemetry lines), `systems_gui_verification` (5 checks, 3 captures: offline mount slump/HUD badge/grouped log, F3 offline-module + blocked-link coloring, damage-control reroute restore), `impact_gui_verification` (5 checks, 5 captures: breach, penetration exit spall, destroy burst, keel sever, ricochet + timing/fx report), `test_loop_gui_verification` (35 checks, 18 captures), `network_gui_verification` (11 checks, 8 captures), `drydock_gui_verification`, `shipbuilder_workflow_gui_verification`, plus earlier polish/fleet/legacy harnesses. Captures and reports are written under `.userdata/captures/`.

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

## Combat Tuning Snapshot � Engagement Scale (k=10 capital / k=1 small)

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

- Seal & vent (D1) has no crew deaths or evacuation race yet; zones with a crew pool block automatic venting. No carriers, strike craft, or pilot AI exist; Argus remains carrier-ready by layout only. Balance was not retuned (Argus 2v2 still measures ~268 s).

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

## Changelog

See `CHANGELOG.md`. Latest entry: **0.19.0** — opt-in damage-control simulation with localized fuel releases, compartment oxygen/fire, physical fuel-branch isolation valves, routing that respects isolation, crew response with procedure standardization, F3 observability, and the repeatable `damage_control_scenario` harness; on top of 0.18.0 CAD navigation/layers/cutaway/workspace and 0.17.0 drag relocation.
