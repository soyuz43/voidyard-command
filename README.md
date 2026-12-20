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
- **Parts and construction:** Four meter-dimensioned girder types, steel/aluminum panel materials (titanium/composite reserved), and 31 modules (37 buildable parts total). Every part carries meter `dimensions`, `ceil(dimensions / grid_unit)` footprints, and typed ports. `PlacementRuleEngine` validates snap, port compatibility/facing, overlap, hull envelope, budgets, and core connectivity. Adjacent resource ports auto-connect; non-adjacent ones auto-route deterministic A* links (`power` yellow, `fuel` orange) or manual links.
- **Stats and structure:** `ShipCalculator.calculate_design()` is the single stat source for mass, thrust, speed, turn, power, crew, shields, armor, DPS, range, accuracy, cost, fuel, connectivity, and delta-v. `LoadSolver` computes girder axial/bending stress, overstress, torque, imbalance, and advisory fatigue.
- **Designs, fleets, deployment:** Named designs (`user://designs.json`, v3 records with nested v4 blueprints), fleets of 2–4 slots (`user://fleets.json`, v1), stock designs/fleets (read-only; duplicate to edit), legacy migration, library with filters/compare, fleet validation, deploy screen, 2v2/3v3/4v4 and Test Sortie battles, and session memory (`user://session.json`). Design records have stable IDs; fleets reference IDs.
- **Test Sortie and iteration loop:** 1v1 launch from menu, shipyard current design, or a design card against stock Kestrel/Bastion/Leviathan or a passive Dummy Target, reusing the normal battle pipeline. Live placement stat deltas (`Mass/Cost/Power Margin/Delta-v/DPS/Crew`), procedural UI build SFX with rate limiting and per-part flashes, and four Start From tabs (Class Skeleton, Stock Ship, Your Design, Empty).
- **Tactical combat:** Fixed 60 Hz simulation with seeded deterministic rolls, directional shield arcs and armor facings, weapons with gimbal limits/traversal and fire-control FSM (`Idle → Acquiring → Tracking → Firing → Cooldown`), formations (line/wedge/diamond), ROE stances, command queue (move/attack/attack-move/guard/hold/stop, shift-queue, cancel last), steering (seek/arrive/separation/cohesion/alignment/obstacle avoidance), click/drag selection, command card, RTS camera, and F3 tactical/structural/telemetry overlay.
- **Structural damage:** Weapon rays resolve nearest-first through panel/girder OBBs with AP vs. AC penetration, breached/destroyed panels, spaced-armor gaps, overstress/fatigue modifiers, deterministic severing, BFS island detection, and `SectionDetacher`-spawned rigid-body detached sections that drift, spin, and lose command/subsystems. `resolve_ray_damage()` returns an `impact_events` stream (`panel_stopped`, `panel_penetrated`, `panel_breached`, `panel_destroyed`, `edge_hit`, `edge_severed`); `DefenseComponent` emits `shield_hit`/`armor_deflect`.
- **Live systems & cascades:** `ResourceNetwork.evaluate_live(core_design, links)` is the pure shared ruleset for shipyard, fleet summaries, and battle: adjacency is recomputed from live positions, blocked paths reuse the design-time validator, links with detached endpoints are kept as orphaned records, and a consumer is offline only when all routes/supplies for a resource are gone. `ShipCalculator.calculate_graph()` exposes per-module online states and aggregates only online DPS, shield capacity/regen, thrust, and utility bonuses while retaining `installed_*` totals; engines require both power and a fuel route. On structural mutation batches, combat re-evaluates the post-sever core graph, moves mounts to an `Offline` gate (dropping targets and slumping to rest yaw), clamps offline shield arcs, and lets zero-thrust ships drift with velocity and orders intact. `system_events` (`module_offline`/`module_online` with `cause: route_severed|supply_lost|detached|rerouted`) feed grouped battle-log lines, HUD offline badge/count, F3 offline-module tint + blocked-link coloring, telemetry (offline count, time to first offline, per-module duration, reroute attempts/successes), and ImpactEffects spark/flicker feedback. With online damage control, blocked auto links reroute through `auto_route_missing()` after an 8 s tick timer; manual links are hard-wired and never auto-rerouted, and without damage control route loss is permanent for the battle. No module HP, fuel burn, analog flow, priority, or structure repair is modeled.
- **Impact feedback:** Deterministic, visual-only ballistic MultiMesh debris (chunks/chips/sparks/deflection tracers) with directional ejecta/spall, caliber scaling, momentum inheritance, pause-safe TTL/heat cooling, breached-panel scorch tint, and preallocated caps. It uses no rigid bodies, no combat RNG, and does not affect combat state. Tune under `impact_fx` in `data/combat.json`; palette tokens live in `data/palette.json`.
- **Presentation:** One shared squared industrial `Theme`, all colors resolved through `data/palette.json` (teal player, crimson enemy, amber UI accent, cyan reserved for shields), smoke-enforced blue-dominance guardrail and no script color literals.

## Controls

### Shipyard

| Input | Action |
| --- | --- |
| `1`–`7` | Select / Place Node / Draw Edge / Plate Edge / Mount Module / Link Ports / Delete |
| `Delete` / `Backspace` (Select) | Delete selected part (core joint protected) |
| Right-drag or middle-drag / Shift+drag / wheel | Orbit / pan / zoom |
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

## Data And Architecture

All design values live in JSON under `data/`: `hulls.json`, `shipbuilding.json` (grid, budgets, girders/materials, panels, ports, routing, fuel, stress, visuals, default frames), `components.json`, `combat.json` (simulation, engagement, mounts, damage types, defense arcs, structural combat, `impact_fx`, `systems` live cascades/reroute, steering, formations, ROE, debug), `designs_stock.json`, `fleets_stock.json`, `arenas.json`, `palette.json`, `dry_dock.json`, and `starter_templates.json`.

Key scripts:

```text
scripts/core/         catalog (autoload), game state, roster persistence/migration/session, UI SFX, palette
scripts/shipbuilding/ parts, graph model, placement rules, resource network/A* + live evaluation,
                      load solver, panels, mounts, blueprint v1→v4 serializer/compiler, calculator,
                      stat preview, shipyard editor/camera, dry dock builder/prefab, orbital environment,
                      visual builder
scripts/combat/       ship controller (live systems gating + damage-control reroute), structural
                      geometry/combat (post-sever live evaluation + system_events), combat telemetry,
                      debris math, impact effects service, section detacher/detached section, weapon bolt,
                      tactical debug overlay, RTS camera, components/ (mount offline gate, defense arcs,
                      orders, ROE, steering, formation)
scripts/ui/           main router, menu, shipyard, design library + cards, fleet roster, deploy,
                      arena preview, test sortie picker, battle screen, floating command panel
shaders/              orbital sky/planet/atmosphere + shared impact_fx debris shader
tests/                smoke_test.gd, runtime_smoke.gd, focus_fire_probe.gd, GUI verification harnesses
```

**Architecture rule:** the shipyard, fleet summaries, and battlefield consume the same `ShipCalculator.calculate_design()` result and the same pure `ResourceNetwork.evaluate_live()` ruleset. Live online state is runtime-only and never serialized into blueprints (v4) or records (v3); links stay as-is. No second stat model exists. Pure graph/geometry/combat functions are isolated for deterministic tests; `SectionDetacher` is the only service that creates rigid bodies; `BattleScreen` owns the fixed-tick loop, system-event stream, and impact FX service. Blueprint serialization is deterministic v4 (sorted IDs, rounded floats); `RosterStore` owns `user://` IO and migration (legacy v2 designs and v1 slot payloads migrate into v4).

## Tests

```powershell
.\run.ps1 -Mode test
```

- `tests/smoke_test.gd` — **506** formula/data checks (validation, ports/routing, fuel/delta-v, live `evaluate_live` graph cases, online-vs-installed aggregation, stock-stat regression guard, structural combat, impact event/debris math, palette guardrail, visuals, dry dock, roster, preview, templates).
- `tests/runtime_smoke.gd` — **454** end-to-end checks (shipyard, save/load, Test Sortie routing, network links, tactical orders/formations/steering, structural severing/detachment, live systems cascade/mount slump/HUD/F3/telemetry/FX, damage-control reroute/manual links/no-DC permanence, engines-out drift, replay + fx determinism, impact debris spawn/pause/TTL/caps/determinism, F3 reports).
- `tests/focus_fire_probe.gd` — headless scripted sustained Rail Cannon probe for steel/aluminum keels + single/double hull comparison; reports combat telemetry, time-to-first-offline/cascade counts, and fx counters.
- Windowed GUI harnesses (`Godot_v4.7.2-stable_win64.exe`): `systems_gui_verification` (5 checks, 3 captures: offline mount slump/HUD badge/grouped log, F3 offline-module + blocked-link coloring, damage-control reroute restore), `impact_gui_verification` (5 checks, 5 captures: breach, penetration exit spall, destroy burst, keel sever, ricochet + timing/fx report), `test_loop_gui_verification` (35 checks, 18 captures), `network_gui_verification` (11 checks, 8 captures), `drydock_gui_verification`, `shipbuilder_workflow_gui_verification`, plus earlier polish/fleet/legacy harnesses. Captures and reports are written under `.userdata/captures/`.

## Combat Tuning Snapshot (0.12.0 Re-measurement)

No hull HP or structural constants were retuned in 0.12.0. Re-measured with systems cascades enabled:

| Measurement | Value |
| --- | --- |
| Focus-fire steel keel e014 sever | **21.22 s** |
| Focus-fire aluminum keel e014 sever | **13.25 s** |
| Focus-fire first offline (steel / aluminum) | **10.68 s / 10.62 s** |
| Focus-fire cascades (steel / aluminum) | 2 offline modules + 2/2 reroutes each |
| Deterministic stock 2v2 trial resolution (Kestrel / Bastion / Leviathan) | **45.75 s / 105.75 s / 151.90 s** |

The heavy focus-fire sever window remains coherent with the 21.20 s steel / 13.25 s aluminum tuning target while cascades add route-loss consequences before and after severing.

## Known Prototype Limits

- No campaign, economy, strategic map, production queue, multiplayer, or fleet-level AI commander; fleet cost is displayed but not enforced.
- Enemy ships all use per-ship Aggressive ROE and do not issue queued orders or coordinate at fleet level.
- Fixed 60 Hz simulation without render interpolation; catch-up capped at `max_ticks_per_frame`.
- Impact debris is visual-only ballistic MultiMesh geometry (no collision, physics bodies, or gameplay effect); `SectionDetacher` remains the only rigid-body service. `system_events` is the substrate for future cascade depth; there are no module HP, critical hits, subsystem-targeting UI, or structure repair.
- Resource connectivity is now live-evaluated in battle (severed routes and detached suppliers take modules offline), but online/offline is binary per resource: no fuel burn/consumption, brownouts, analog power flow, priority, or per-part flow/capacity simulation. Live online state is runtime-only and never saved into v4 blueprints or v3 records. Manual links are hard-wired and are never auto-rerouted; without an online damage-control module, a lost route is permanent for the battle.
- There is no combat/environment audio, screen shake, camera nudge, or decals; procedural audio is only shipyard build UI cues on the `UI` bus.
- No procedural hull mesh lofting; ships use the shared primitive `ShipVisualBuilder` with data-driven profiles/panels/modules/silhouette.
- Interior compartment damage propagation beyond whole-section module disablement and bridge-module command authority are not implemented. Detached sections are single rigid bodies and do not count toward victory.
- Fatigue modifies effective integrity only and never causes failure by itself; overstress, torque, and imbalance are build warnings (overstress also reduces integrity).
- Stock skeletons fill their node budget; start from `Class Skeleton` or delete nodes to expand. In-editor `vs. Stock` comparison was deferred (library Compare overlay remains).
- Fuel still has no in-combat burn, refueling, or strategic logistics; in combat it gates engines through a binary live fuel route, and delta-v remains design-time capacity/Isp based.
- Primitive colored conduit/port visuals communicate routing/compatibility but are not cable meshes or animated flow.
- Balance/pacing values and the dry dock fixture rig are initial approximations for iteration. One arena (`Derelict Reach`) with data-driven spawn layouts exists.
- The dry dock is a fixed deterministic primitive rig with kinematic fixtures; poses are solver outputs, not physics bodies, and never alter blueprints/stats/combat.
- Windowed harnesses are scripted verification passes; human playtesting is still needed for feel.

## Changelog

See `CHANGELOG.md`. Latest entry: **0.12.0** — live systems cascades (pure `evaluate_live`, online-only aggregation, offline mount/defense/engine gating, `system_events`, grouped battle log, HUD/F3/telemetry/FX surfaces, damage-control reroute, formula/runtime/GUI verification), on top of 0.11.0 impact feedback.
