# Voidyard Command

An early Godot 4.7 prototype for a 3D space RTS inspired by the tactical layer of Empire at War, with a data-driven modular shipbuilding system at its center. All hulls, factions, names, and placeholder visuals are original so the project does not depend on Star Wars intellectual property.

## Try It

The included launcher uses the exact Godot 4.7.2 executables on this machine, with a `godot` on PATH fallback:

- `.\run.ps1` and `.\run.ps1 -Mode editor` use the GUI executable `E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe`.
- `.\run.ps1 -Mode test` uses the console executable `E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe` headlessly.

```powershell
.\run.ps1
.\run.ps1 -Mode editor
.\run.ps1 -Mode test
```

You can also launch Godot directly:

```powershell
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe" --path "C:\Users\thisi\workspace\personal\Godot_Projects\emp-at-war-ripoff"
```

Or open `project.godot` in the Godot editor and press F5.

## Current Vertical Slice

- **Skeleton shipyard:** A freeform girder-graph builder with three hull classes (Kestrel corvette, Bastion frigate, Leviathan destroyer). Hulls map their legacy 8/14/22-slot budgets to graph node, edge, module, mass, and cost limits. Nodes and girders snap to a 3D grid on an XY build plane with Z depth stepping; visuals are placeholder cylinders, panels, and primitives with no mesh lofting.
- **Girders, materials, and plating:** Four girder types (`keel_beam`, `i_beam`, `truss_strut`, `cross_brace`) and available steel/aluminum materials are data-driven. Titanium and composite rows are reserved in data but hidden from the UI. Panels attach to edge faces, add hull mass and armor, and derive facing normals that feed the combat defense arcs. Outer and inner rings plate independently, making single-hull and double-hull layouts constructible with different mass and facing armor.
- **Modules and graph stats:** Twenty modules across reactors, engines, shields, weapons, armor, and utility systems mount to graph nodes with a hardpoint orientation. `ShipCalculator.calculate_design()` remains the single source of truth for mass, thrust, speed, turn rate, power, crew, shields, armor, DPS, range, accuracy, cost, and build time.
- **Structural solver and validation:** A deterministic core-rooted truss solver computes per-edge axial load, bending moment, stress ratio, and safe/marginal/overstressed classification. Overstressed girders, net torque from off-axis thrust, and mass imbalance are actionable warnings; disconnected structure, power deficit, missing engines, crew overflow, and hull budget excesses block launch.
- **Persistence:** Blueprint v2 graph designs and names are stored in `user://shipyard_designs.json` with deterministic ordering and fixed float precision. Legacy v1 slot blueprints load by migrating their assignments onto the hull's default graph skeleton.
- **Battle test:** A 2v2 custom-versus-stock trial on a 3D tactical plane with a fixed 60 Hz simulation, deterministic hit rolls, and victory/defeat detection. The battle scene loads graph-built ships through the same `ShipCalculator.calculate_design()` pipeline and uses graph-derived mass, thrust, speed, and mount orientations.
- **Fire control:** Every hardpoint mount has a data-driven firing arc (yaw and pitch gimbal limits), traversal rate, range and line-of-sight gates, and a per-mount FSM: `Idle -> Acquiring -> Tracking -> Firing -> Cooldown`. Fixed-forward mounts require ship facing; turreted mounts visibly traverse to track targets instead of snapping.
- **Directional defense:** Shields are split into fore/starboard/aft/port arcs with independent capacity, regeneration delay, and recharge. Armor is applied per facing, with shield/armor penetration and deflection hooks in the damage pipeline.
- **Formations:** Line, wedge, and diamond templates with anchor movement, heading-rotated slot offsets, hull-footprint-sized spacing, template cohesion, alignment, arrival behavior, and attack-move holding while members are engaged.
- **Rules of engagement:** Aggressive, Defensive, Stand Ground, Hold Fire, and Return Fire, each with data-driven acquisition range, scan contexts, pursuit flags/leashes, and weapon-release rules. Return Fire latches retaliation only after taking damage.
- **Command queue:** Move, attack, attack-move, guard, hold position, and stop orders with preemption, shift-queueing, last-order cancellation, waypoint markers, and a command card preview. Attack-move scans within acquisition range, engages visible threats per ROE, then resumes to its destination even when a threat is line-of-sight blocked.
- **Steering:** Seek, arrive, separation, cohesion, alignment, obstacle avoidance, hard obstacle resolution, obstacle-projected destinations, and unit-unit separation keep ships from stacking or clipping.
- **RTS controls:** Click selection, Shift-click selection, drag-box selection, Ctrl+A select all, ground move, enemy attack, attack-move, shift-queued orders, ROE hotkeys, guard/hold/stop, cancel last, tactical camera, pause, and a live debug overlay.
- **Visual feedback:** Procedural ship silhouettes with traversing mount pivots, directional shield impact flashes, shield/hull bars, selection rings, move markers, projectiles, explosions, live waypoint lines, and the F3 tactical debug overlay.

## Controls

### Shipyard

- Select a hull on the left, or press `New Skeleton` to start from a core-only graph.
- Choose a tool, material, girder type, panel face/thickness, module type, mount normal, and build-plane depth before clicking in the 3D viewport.
- Press `Save` to write the current blueprint, `Reset` to restore the stock graph skeleton, or `BATTLE TEST` when the blueprint has no blocking errors.

| Input / control | Action |
| --- | --- |
| `Select` | Select a node, edge, panel, or module |
| `Place Node` | Click the active build plane to place a grid-snapped node |
| `Draw Edge` | Click two nodes to create a girder with the selected material and girder type |
| `Plate Edge` | Click an edge to add a panel on the selected face, material, and thickness |
| `Mount Module` | Click a node to mount the selected module at the selected normal |
| `Delete` | Remove the selected object; the core node is protected |
| Delete / Backspace | Delete the selected object from the keyboard |
| Right-mouse drag | Orbit camera |
| Middle-mouse drag or Alt + left drag | Pan camera |
| Mouse wheel | Zoom |
| Ctrl + Z / Ctrl + Shift + Z / Ctrl + Y | Undo / redo (also toolbar buttons) |
| F3 | Toggle the shipyard debug overlay |
| Build Plane Depth (Z) | Step the active XY build plane along Z using the grid unit |

### Battle

| Input | Action |
| --- | --- |
| Left click | Select one friendly ship |
| Shift + left click | Add or remove a friendly ship from selection |
| Left-drag | Box-select friendly ships |
| Ctrl + A | Select all living friendly ships |
| Right click ground | Move selected ships in a formation |
| Right click enemy | Attack that enemy |
| Ctrl + right click ground | Attack-move to that point (scan, engage, resume) |
| Shift + right click | Append the order to the queue instead of preempting |
| Command card `ATK-MOVE` | Arm attack-move for the next ground order |
| G | Guard current position |
| H | Hold position |
| X | Stop immediately and clear the queue |
| Backspace | Cancel the last queued order |
| 1 / 2 / 3 / 4 / 5 | Set ROE: Aggressive / Defensive / Stand Ground / Hold Fire / Return Fire |
| F3 | Toggle the tactical debug overlay (also a top-bar button) |
| WASD / arrow keys | Pan camera |
| Q / E | Rotate camera around the target |
| Mouse wheel | Zoom |
| Middle-mouse drag | Pan by dragging the map |
| P | Pause or resume the simulation |
| Escape | Clear selection |

`S` is reserved for camera panning; use `X`, the command-card `STOP` button, or the Stop order API to halt ships. Hold `Ctrl` to suppress keyboard camera panning while issuing Ctrl+A / Ctrl+right-click orders.

## Skeleton Shipbuilder

The ship is represented by a freeform girder graph rather than a list of slots. Nodes are structural joints, girders are edges, hull plates attach to edge faces, and modules mount to nodes. The graph is the authoritative source for structure, mass, armor facings, module layout, and combat hardpoints. Visuals remain placeholder primitives; there is no procedural hull mesh lofting in this milestone.

### Grid Placement and Build Plane

- `grid_unit` defaults to `0.5` from `data/shipbuilding.json`. Every node position is snapped on all three axes before it is stored or serialized.
- The primary build plane is the XY plane, with the ship running along +X. The `Build Plane Depth (Z)` control steps the active plane in Z; diagonal girders between grid nodes are allowed, but sub-grid and off-axis node placement are not.
- The editor supports node placement, node-to-node girder drawing, edge plating, module mounting, selection, deletion, camera orbit/pan/zoom, and a 100-step undo/redo command stack.
- `New Skeleton` creates a core-only graph. `Save` writes the v2 blueprint. `Reset` restores the hull's stock graph skeleton.

### Blueprint v2 Schema

```json
{
  "version": 2,
  "hull_class": "bastion_frigate",
  "grid_unit": 0.5,
  "nodes": [
    { "id": "core", "pos": [0.0, 0.0, 0.0] },
    { "id": "n001", "pos": [2.5, 0.0, 0.0] }
  ],
  "edges": [
    {
      "id": "e001",
      "a": "core",
      "b": "n001",
      "material": "steel",
      "girder_type": "keel_beam",
      "section_rating": 200000.0
    }
  ],
  "panels": [
    { "id": "p001", "edge": "e001", "face": "+z", "material": "steel", "thickness": 0.1 }
  ],
  "modules": [
    { "id": "m001", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0] }
  ],
  "fatigue": { "e001": 0.0 }
}
```

- `nodes` store grid-snapped `[x, y, z]` positions.
- `edges` store endpoint IDs, per-edge material and girder type, and the material-adjusted `section_rating`.
- `panels` attach to one edge face; thickness is clamped to the panel limits in data.
- `modules` mount to a node. `normal` is the required hardpoint orientation extension that feeds combat firing arcs and mount traversal.
- `fatigue` maps edge IDs to the reserved lifetime-load accumulator.

Saved designs are wrapped in `user://shipyard_designs.json` as:

```json
{
  "version": 2,
  "designs": {
    "bastion_frigate": {
      "design_id": "bastion_frigate",
      "name": "Bastion Line Cruiser",
      "blueprint": { "version": 2, "hull_class": "bastion_frigate", "grid_unit": 0.5, "nodes": [], "edges": [], "panels": [], "modules": [], "fatigue": {} }
    }
  }
}
```

`BlueprintSerializer` sorts nodes, edges, panels, modules, and fatigue keys by stable ID before output and rounds floats to `serialization_precision` (4 decimals), making v2 output deterministic across save/load round trips.

#### Legacy v1 Migration

`BlueprintSerializer.is_v1_blueprint()` recognizes legacy payloads that contain `assignments` or declare `version: 1`. `migrate_v1()` then:

1. Reads the hull's `default_frames` entry from `data/shipbuilding.json`.
2. Builds the default graph skeleton (nodes, girders, and outer panels).
3. Converts every `category_index` slot assignment into a mounted graph module using the category's default mount normal.
4. Preserves `design_id`, `name`, and hull identity.
5. Returns a v2 blueprint; the next save writes the migrated graph to storage. The legacy `assignments` map is retained only as migration input, not as a runtime combat path.

### Hull Budgets

The original slot distinction survives as graph budgets in `data/shipbuilding.json`:

| Hull class | Legacy slots | Max nodes | Max edges | Max module slots | Max mass (t) | Max cost (cr) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `kestrel_corvette` | 8 | 12 | 20 | 8 | 520 | 6500 |
| `bastion_frigate` | 14 | 20 | 34 | 14 | 1600 | 17000 |
| `leviathan_destroyer` | 22 | 32 | 60 | 22 | 3200 | 33000 |

### Girder and Material Data

Girder types in `data/shipbuilding.json`:

| Girder | Mass / length | Strength rating | Section area `A` | Section modulus `I/c` | Stiffness | Cost / length |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `keel_beam` | 4.0 | 200000 | 0.12 | 0.08 | 1.00 | 18.0 |
| `i_beam` | 2.2 | 180000 | 0.08 | 0.04 | 0.78 | 11.0 |
| `truss_strut` | 1.2 | 140000 | 0.04 | 0.015 | 0.48 | 7.0 |
| `cross_brace` | 0.9 | 120000 | 0.025 | 0.008 | 0.35 | 5.0 |

Materials in `data/shipbuilding.json`:

| Material | Mass x | Strength x | Stiffness x | Cost x | Endurance threshold | Panel density | Panel armor density | UI status |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `steel` | 1.00 | 1.00 | 1.00 | 1.00 | 0.40 | 60.0 | 120.0 | Available |
| `aluminum` | 0.65 | 0.60 | 0.333333 | 0.72 | None (no endurance limit) | 39.0 | 60.0 | Available |
| `titanium` | 0.72 | 1.15 | 0.68 | 1.80 | 0.46 | 48.0 | 145.0 | Reserved, hidden |
| `composite` | 0.48 | 1.35 | 0.82 | 2.60 | 0.52 | 32.0 | 170.0 | Reserved, hidden |

`MaterialLibrary.effective_girder()` derives per-edge values from girder type x material x length:

- `mass = length * mass_per_length * mass_multiplier`
- `strength = strength_rating * strength_multiplier`
- `stiffness = stiffness * stiffness_multiplier`
- `cost = length * cost_per_length * cost_multiplier`

Titanium and composite rows are present in data with `available: false` and `reserved: true`, but `MaterialLibrary.get_materials(config, false)` hides them from the editor.

### Static Truss Load Solver

`LoadSolver.solve()` is a deterministic pure function over the graph. Node, edge, panel, module, and fatigue keys are sorted before accumulation, and the spanning tree uses a core-rooted breadth-first traversal with sorted adjacency lists.

1. **Aggregate mass:** `M_total = sum(edge girder mass) + sum(panel mass) + sum(module mass)`.
2. **Thrust and acceleration:** each engine contributes `normal * thrust` in body coordinates; `F = sum(thrust vectors)` and `a = F / M_total`.
3. **Core-rooted load paths:** a spanning tree is rooted at the core node. Each subtree stores its total mass and mass moment, so every edge receives a downstream subtree mass and center of mass. Panel mass is carried by its host edge.
4. **Member loads:** the inertial load on the downstream subtree is `F_inertial = -a * M_subtree`. For edge unit direction `d`:
   - `F_axial = |F_inertial dot d|`
   - `F_transverse = |F_inertial - d * (F_inertial dot d)|`
   - `lever_arm = |(downstream_com - parent_pos) dot d|`
   - `M_bend = F_transverse * lever_arm`
5. **Stress:** `stress = F_axial / A + M_bend / (I/c)` and `stress_ratio = stress / strength`.
6. **Classification:** `ratio >= 1.0` is **overstressed**. Steel below its `0.40` endurance threshold is **safe**, and steel from `0.40` to `< 1.0` is **marginal**. Aluminum has no endurance limit, so any non-zero load below `1.0` is **marginal**.
7. **Superposition and torque:** multiple engine vectors are summed for net thrust. Net torque is `sum((engine_origin - ship_com) cross thrust_vector)`; mounting or placing engines off the +X thrust axis emits an actionable off-axis/torque warning. A center of mass too far from the core emits a mass-imbalance warning.

Overstressed girders are warnings, not blocking errors. Connectivity, missing engines, power balance, crew capacity, orphan references, and hull budgets are the blocking checks.

### Connectivity, Plating, and Double Hulls

`ConnectivityChecker.analyze()` runs a BFS from the core node. Every node must be reachable; disconnected components are blocking errors that report the orphaned node and edge IDs. Panels and modules that reference missing or disconnected edges/nodes are also blocking orphans.

Panels add area-based mass and armor:

- `area = edge_length * panel_span`
- `mass = area * thickness * panel_density`
- `armor = area * thickness * panel_armor_density`
- `cost = mass * cost_multiplier`

Panel normals use the existing combat convention through `PanelSystem.graph_to_combat_vector(v) = (v.z, v.y, -v.x)`:

| Graph panel face | Combat direction | Defense arc |
| --- | --- | --- |
| `+x` | `-Z` | fore |
| `-x` | `+Z` | aft |
| `+z` | `+X` | starboard |
| `-z` | `-X` | port |
| `+y` / `-y` | Vertical | Split by `panel.vertical_armor_share` across arcs |

No second facing convention exists: panel armor feeds the same `fore` / `starboard` / `aft` / `port` defense arcs consumed by `DefenseComponent`.

To construct a **double hull**, build and plate an outer girder ring with outward-facing panels, then build a smaller inner girder ring separated by a void gap and plate its outward-facing panels. Each shell is just edges and panels, so both contribute independently to panel mass, cost, and facing armor; the double-hull layout therefore shows measurably higher mass and armor by facing than a single-ring ship.

### Module Mounts and Combat Integration

- Modules mount to nodes and store a `normal` vector selected from `mount_normal_options`.
- `ModuleMountSystem` converts the graph orientation into the combat hardpoint normal and origin. Engine thrust uses `normal * thrust`; weapon mounts pass the same orientation into `MountComponent` firing arcs and turret traversal.
- `ShipCalculator.calculate_design()` delegates to `calculate_graph()`. It keeps the same derived-stat output consumed by the shipyard, `BattleScreen`, and `ShipController`: mass, thrust, TWR, speed, power, crew, shields/regeneration, armor by facing, DPS/effective DPS, mount traversal, range, accuracy, cost, and build time.
- `BattleScreen._ready()` loads the pending design through `GameState.get_battle_design()`, recalculates it with `ShipCalculator.calculate_design()`, and spawns graph-built ships with that exact aggregate. No second mass/thrust path exists.

### Shipyard Debug Overlay and Hover Readout

Press `F3` or the `DEBUG` button to toggle the shipyard debug overlay:

- **Stress heatmap:** girders are colored green (safe), yellow (marginal), or red (overstressed) from `stress` colors in `data/shipbuilding.json`.
- **Thrust arrows:** cyan arrows originate at engine mount nodes and point along each engine's thrust vector.
- **Node and edge IDs:** text labels identify every joint and girder.
- **Panel normals:** gold rays show each panel's facing normal.
- **Grid:** the active build grid and depth reference lines are highlighted.

Hovering a girder shows a live readout with its ID, material, girder type, length, mass, axial load, bending moment, stress ratio, classification, and reserved fatigue value.

### Fatigue Hook (Reserved)

Each edge has a `fatigue` float in the blueprint. `LoadSolver.accumulate_fatigue()` accumulates load events using `event_time_weight * clamped_delta * weighted_ratio^stress_exponent` (`stress_exponent = 2.0`). Steel edges below their endurance threshold do not accumulate; aluminum has no endurance limit and accumulates whenever loaded, using `aluminum_floor_ratio = 0.1` to avoid zero increments at very low stress.

This is a **reserved hook for a later service-life milestone only**. Fatigue is stored and displayed in the shipyard hover readout, and the battle simulation may update the accumulator, but it has no combat effect, no structural failure, and no lifespan or repair consequence in this milestone.

## Fixed Timestep and Order Latency

The battle simulation runs at a fixed **60 Hz** (`tick_rate: 60` in `data/combat.json`) and is decoupled from rendering:

- `BattleScreen._process(delta)` accumulates real frame time (clamped to `max_ticks_per_frame * tick_delta`), then calls `_simulation_step(1.0 / 60.0)` zero or more times per rendered frame. Excess catch-up backlog is dropped instead of spiraling.
- Every ship, mount, projectile, shield arc, formation anchor, and steering integrator advances only inside `_simulation_step`; `WeaponBolt` has no `_process` of its own.
- Hit rolls use `BattleScreen._rng`, seeded from `simulation.rng_seed` (1337). Ship orbit direction is drawn from the same seeded stream, so an identical order sequence produces the same simulation result.
- Pausing stops the accumulator and freezes the world. `advance_simulation(seconds)` steps the simulation deterministically without waiting for rendered frames and is used by the headless runtime suite.
- Orders are enqueued directly from `_unhandled_input` / command-card callbacks and take effect on the next fixed tick (at most 16.7 ms later). `Stop` zeroes velocity immediately, and issuing a direct order resets mount tracking at once. Perceived command latency stays well under the 100 ms target.

## Combat Data Schema

All combat tuning lives in `data/combat.json`; weapons declare their mount-specific fields in `data/components.json`.

`data/combat.json` sections:

- `simulation`: `tick_rate`, `max_ticks_per_frame`, `rng_seed`, arena bounds/grid, `arrival_radius`, obstacle list (`id`, `position`, `radius`), and the 2v2 `scenario` spawn points/yaws.
- `engagement`: standoff and minimum-range fractions, orbit/chase/approach/retreat/guard-return speed fractions, target-scan LOS penalty, and minimum retreat distance.
- `mount_classes`: named classes (`fixed_forward`, `turret`) with `label`, `yaw_limit_deg`, `pitch_limit_deg`, `traversal_deg_per_sec`, `tracking_tolerance_deg`, `acquire_time`, `acquiring_timeout`, and `rest_yaw_deg`.
- `fire_control`: `cooldown_state_time` for the Cooldown state.
- `damage_types`: per-type `shield_penetration`, `armor_penetration`, `shield_damage_multiplier`, and `armor_damage_multiplier`.
- `defense`: four `arcs` (`id`, `label`, `center_deg`, `width_deg`, `shield_share`, `armor_multiplier`), `armor_half_value`, `armor_mitigation_cap`, `shield_regen_delay`, `shield_flash_duration`, and `deflection` thresholds.
- `steering`: max acceleration, stop deceleration, arrival/slowdown radii and speed floor, neighbor radius, separation padding/radius weight, separation/cohesion/alignment/avoidance weights, obstacle lookahead/margin, and collision radius factor.
- `formations`: `default_template`, `footprint_clearance` (extra spacing beyond the largest member hull width/length), plus `templates` (`columns`, `spacing`, `row_spacing`, `cohesion`, `speed_factor`).
- `roe`: `default_stance`, `order`, and `states` with `label`, `acquire_range_multiplier`, `can_fire`, `retaliate_only`, `scan_idle/guard/attack_move/move`, `pursue_idle/guard/attack_move/move`, `guard_pursuit_radius`, `idle_leash_radius`, and `attack_move_pursuit_radius`.
- `debug`: overlay arc radius/segments, shield radius factor, armor tick scale, order/formation marker radii, and steering vector scale.

Weapon entries in `data/components.json` add:

- `mount_class` (key into `mount_classes`)
- `traversal_deg_per_sec`, `tracking_tolerance_deg`
- `damage_type` (key into `damage_types`)
- `shield_penetration_bonus`, `armor_penetration_bonus`
- Optional per-module overrides: `yaw_limit_deg`, `pitch_limit_deg`, `acquire_time`, `acquiring_timeout`, `rest_yaw_deg`

`ShipCalculator.calculate_design()` (which delegates to `calculate_graph()`) combines these with hull, module, girder, material, and panel data to emit per-weapon mount specs plus aggregate `weapon_effective_dps`, `average_traversal_deg_per_sec`, `fixed_mount_count`, `turret_mount_count`, `defense_facings`, stress results, and budget usage. The shipyard displays effective DPS, turret/fixed traversal, directional armor, and max stress; the battle receives the identical stat dictionary.

## Tactical Debug Overlay

Press `F3` in battle (or the top-bar `DEBUG [F3]` button) to toggle the tactical debug overlay. The overlay redraws every frame from live simulation state and pauses with the world. The shipyard's separate F3 overlay is documented under `Skeleton Shipbuilder > Shipyard Debug Overlay and Hover Readout`.

- **Firing arcs and mounts:** yaw gimbal arcs (`arc_preview_radius`, `arc_segments`), a vertical pitch gimbal span, the mount's current aim direction, and a target line to its tracked target. Mount colors follow the fire-control FSM: grey Idle, amber Acquiring, cyan Tracking, orange Firing, blue Cooldown.
- **Directional defenses:** shield arc rings colored from red (empty) to cyan (full), plus gold armor ticks scaled by each facing's mitigation.
- **Orders and waypoints:** diamond markers and path lines for queued orders, colored by order type (cyan Move, red Attack, amber Attack-Move, green Guard/Hold). Selected ships' order paths are drawn even when the full debug overlay is off.
- **Formations and steering:** gold formation slot diamonds and anchor-to-destination lines, orange obstacle rings, and steering arrows: green desired velocity, white actual velocity, red separation, blue cohesion, yellow alignment, magenta obstacle avoidance.

The overlay uses `debug` values from `data/combat.json` for all radii and vector scales.

## Architecture

```text
data/
  hulls.json                  Hull bases, dimensions, legacy slot counts, stock identities
  components.json             All modules, raw stats, mount class, damage type, traversal
  combat.json                 Tick model, engagement, mounts, defenses, steering, formations, ROE, debug
  shipbuilding.json           Grid, hull budgets, girders, materials, stress, panels, physics, fatigue, frames
scripts/core/
  ship_catalog.gd             Autoload: parses JSON and exposes catalog queries
  game_state.gd               Autoload: v2 saved designs, v1 migration load, pending battle design
scripts/shipbuilding/
  ship_design.gd              Serializable blueprint v2 model
  skeleton_graph.gd           Grid snapping, node/edge/panel/module graph operations, stable IDs
  material_library.gd         Girder x material derivation, stress classification, panel properties
  connectivity_checker.gd     Core-rooted BFS connectivity and orphan detection
  load_solver.gd              Deterministic truss load solver, torque checks, fatigue hook
  panel_system.gd             Panel mass/armor/facing aggregation and combat-facing mapping
  module_mount_system.gd      Node-mounted hardpoint orientation and thrust vectors
  blueprint_serializer.gd     Deterministic v2 serialization and v1-to-v2 migration
  ship_calculator.gd          Graph-driven derived stats, validation, mount metadata, facings
  shipyard_editor.gd          3D grid editor, camera, tools, undo/redo, debug overlay, hover readout
scripts/combat/
  ship_controller.gd          Component orchestrator: orders, ROE, motion, weapons, visuals
  weapon_bolt.gd              Fixed-tick projectile travel and directional impact
  tactical_debug_overlay.gd   Live F3 overlay: arcs, defenses, orders, formations, steering
  rts_camera.gd               RTS camera pan, zoom, rotate, and middle-drag
  components/
    mount_component.gd        Per-mount arc/range/LOS gates, traversal lag, fire-control FSM
    defense_component.gd      Four shield arcs, armor facings, penetration, deflection, regen
    order_queue_component.gd  Order queue, preemption, append, cancel, preview, waypoints
    roe_component.gd          ROE state, scan/pursuit rules, retaliation latch
    steering_component.gd     Seek, arrive, separation, cohesion, alignment, avoidance, overlap
    formation_component.gd    Per-ship formation slot attachment
    formation_group.gd        Anchor movement, footprint-sized slots, arrival, attack-move hold
scripts/ui/
  main.gd                     Screen switching between shipyard and battle
  shipyard_screen.gd          Graph shipyard UI: tools, live stats, validation, persistence
  battle_screen.gd            Fixed-tick loop, input, orders, HUD, command card, effects
  selection_box.gd            Drag selection rectangle
  ui_theme.gd                 Shared color palette and Theme builder
scenes/main.tscn              Root scene
tests/
  smoke_test.gd               Data, formula, validation, and component checks (189)
  runtime_smoke.gd / .tscn    Graph shipyard, persistence, and tactical scenarios (138)
CHANGELOG.md                  Milestone changelog
```

The important architectural rule is that **the shipyard and the battlefield consume the exact same graph-derived stats**. There is no hidden second copy of ship stats in the combat scene. `ShipController` receives the result of `ShipCalculator.calculate_design(...)` and uses it at runtime. The load solver, connectivity checker, panel aggregator, and mount resolver are separate pure functions over the graph so they can be unit-tested and later reused for structural damage or service-life systems. Combat behavior is split into small components (`MountComponent`, `DefenseComponent`, `OrderQueueComponent`, `ROEComponent`, `SteeringComponent`, `FormationComponent`) so `ship_controller.gd` coordinates rather than implements every rule, and `battle_screen.gd` owns the fixed-tick loop, input, HUD, and effects.

## Extending the Prototype

### Add a module

Add an object to `data/components.json` with:

- `id`, `name`, `category`, `description`
- `mass`, `crew`, `cost`, `build_time`
- `power_draw` or `power_generated`
- Category fields: `thrust`, `shield_capacity`, `shield_regen`, `damage`, `fire_rate`, `range`, `accuracy`, `projectile_speed`, `color`, `armor`, `accuracy_bonus`, `range_bonus`, `hull_repair`, `shield_regen_bonus`, or `turn_rate_bonus`
- Weapon fields: `mount_class`, `traversal_deg_per_sec`, `tracking_tolerance_deg`, `damage_type`, `shield_penetration_bonus`, `armor_penetration_bonus`, plus optional `yaw_limit_deg`, `pitch_limit_deg`, `acquire_time`, `acquiring_timeout`, `rest_yaw_deg` overrides

Valid categories are `reactor`, `engine`, `shield`, `weapon`, `armor`, and `utility`. The shipyard populates its dropdowns from the JSON file automatically.

### Add or retune combat data

- **Mount class:** add an entry under `mount_classes` in `data/combat.json` and reference it from a weapon's `mount_class`. Mounts read gimbal limits, traversal, tracking tolerance, and acquire timing from the class unless the module overrides them.
- **Damage type:** add an entry under `damage_types` with penetration and multiplier fields, then set `damage_type` on a weapon. `ShipCalculator` folds the type values and module bonuses into each weapon's `shield_penetration` and `armor_penetration`.
- **Defense arc:** add to `defense.arcs` with `center_deg`, `width_deg`, `shield_share`, and `armor_multiplier`. Keep the arcs full-circle and shield shares summing to 1.0; impact resolution picks the nearest arc center.
- **Formation template:** add to `formations.templates` with `columns`, `spacing`, `row_spacing`, `cohesion`, and `speed_factor`. It appears automatically in the command-card formation selector. Slots expand to the largest member hull's width/length plus `formations.footprint_clearance`, but never shrink below the template's authored spacing.
- **ROE stance:** add to `roe.states` and to `roe.order`. Every stance must define `can_fire`, `retaliate_only`, `acquire_range_multiplier`, and the `scan_*` / `pursue_*` flags for `idle`, `guard`, `attack_move`, and `move`, plus the three pursuit radii.

### Add a hull

Add base stats to `data/hulls.json`, then add a graph budget and default frame to `data/shipbuilding.json`. `slots` and `default_loadout` in `hulls.json` remain the legacy v1 migration and stock-identity source; `default_frames` drives stock graph generation and v1-to-v2 migration:

```json
{
  "id": "example_frigate",
  "name": "Example-class Frigate",
  "default_name": "Example Line Ship",
  "role": "Escort",
  "description": "Short design note.",
  "base_cost": 3000,
  "base_mass": 260,
  "base_hull": 700,
  "base_armor": 8,
  "crew_base": 18,
  "crew_capacity": 80,
  "base_turn_rate": 38.0,
  "max_speed_cap": 24.0,
  "build_time": 32.0,
  "dimensions": { "width": 4.8, "height": 1.4, "length": 9.5 },
  "slots": { "reactor": 2, "engine": 2, "shield": 2, "weapon": 3, "armor": 2, "utility": 1 },
  "default_loadout": {
    "reactor_0": "fusion_core",
    "reactor_1": "fusion_core",
    "engine_0": "plasma_drive",
    "engine_1": "plasma_drive",
    "shield_0": "deflector_mk1",
    "shield_1": "deflector_mk1",
    "weapon_0": "pulse_laser",
    "weapon_1": "pulse_laser",
    "weapon_2": "plasma_battery",
    "armor_0": "ceramic_plating",
    "armor_1": "ceramic_plating",
    "utility_0": "targeting_uplink"
  }
}
```

Companion entry in `data/shipbuilding.json`:

```json
"hull_budgets": {
  "example_frigate": {
    "legacy_slots": 12,
    "max_nodes": 18,
    "max_edges": 30,
    "max_module_slots": 12,
    "max_mass": 1200.0,
    "max_cost": 14000
  }
},
"default_frames": {
  "example_frigate": {
    "stations": [-3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0],
    "half_height": 1.0,
    "vertical_every": 2,
    "outer_girder": "i_beam",
    "brace_girder": "cross_brace",
    "outer_material": "steel",
    "brace_material": "aluminum",
    "panel_material": "steel",
    "panel_thickness": 0.1
  }
}
```

The default frame generates the stock graph skeleton and panel layout. Battle silhouettes and module mount visuals remain procedural from hull `dimensions` and calculated `stats.weapons`, so a new hull needs no mesh scene assets. The graph stays authoritative for structure, mass, thrust, armor, and mounted modules.

### Tune the simulation

- Derived formulas and validation live in `scripts/shipbuilding/ship_calculator.gd`; pure graph systems live in `skeleton_graph.gd`, `material_library.gd`, `connectivity_checker.gd`, `load_solver.gd`, `panel_system.gd`, `module_mount_system.gd`, and `blueprint_serializer.gd`.
- All shipbuilding balance lives in `data/shipbuilding.json`: grid unit, hull budgets, girder types, material multipliers, stress thresholds/colors, panel geometry, physics warning thresholds, fatigue weights, construction rates, edge limits, mount normals, and default frames.
- All combat balance lives in `data/combat.json` and the weapon/hull entries in `data/components.json` and `data/hulls.json`: tick rate, engagement ranges/speeds, mount classes, damage types, defense arcs, steering weights, formation templates, ROE tables, obstacles, spawns, and debug geometry scales.
- Scripts contain orchestration and visual/UI constants only; new balance values should go into data definitions.
- Camera defaults live in `scripts/combat/rts_camera.gd`.
- Shipyard placeholders are built in `ShipyardEditor._build_*`; battle ship silhouettes are built procedurally in `ShipController._build_visuals()`. Both are intentionally replaceable by real model scenes later.

Run `.\run.ps1 -Mode test` after changing data or formulas.

## Suggested Build Order

The prototype is a foundation, not the full game. The highest-leverage next steps are:

1. **Combat follow-through:** subsystem targeting, damage states/critical hits, missile lock and interception, fighter squadrons, richer formation shapes, and an enemy AI that uses ROE, attack-move, and formations.
2. **Shipbuilding depth:** hull mesh lofting, richer section/buckling/torsion physics, hardpoint-authored firing arcs, heat/cooling, internal layout, power distribution, crew roles, supplies, refit/upgrade paths, service-life/fatigue consequences, multiple saved blueprints per hull, and a fleet roster.
3. **Strategic layer:** planets, economy, shipyard queues, logistics, tech progression, campaign persistence, and strategic AI.
4. **Content and polish:** original 3D models, VFX, audio, animations, tutorial, maps, mission objectives, and balance passes driven by automated match simulations.

## Known Prototype Limits

- There is one local blueprint trial mode; there is no campaign, economy, strategic map, production queue, multiplayer, or full opponent AI commander yet.
- Enemy ships use the stock blueprint and the default Aggressive ROE; they do not issue queued orders or choose formations.
- Simulation runs fixed 60 Hz steps without render interpolation; catch-up is capped at `max_ticks_per_frame`.
- Damage is directional by facing, but the impact bubble visual is still a single sphere; per-facing shield state is shown through the F3 debug arcs and status totals.
- Weapons resolve hits through accuracy rolls with homing visual bolts; there is no physical projectile collision or lead prediction, and no subsystem damage yet.
- There is no procedural hull mesh lofting; the shipyard uses girder/panel/module primitives and the battle uses procedural silhouettes.
- Structural combat damage, girder severing, section detachment, and interior compartment propagation are not implemented; the graph model is prepared for them later.
- Overstressed girders, net torque, and mass imbalance are actionable warnings only. Fatigue is a reserved accumulator with no failure, lifespan, or combat effect.
- Stock skeletons are filled to their node budget; use `New Skeleton` or delete stock nodes before expanding a stock frame.
- Ships use primitive procedural meshes and no audio.
- Balance and pacing are initial values intended for iteration, not final tuning.
- Only one saved custom design per hull is stored.

## Tests

The headless test suite runs two scripts:

```powershell
.\run.ps1 -Mode test
```

- `tests/smoke_test.gd` — **189** data, formula, validation, and component checks: catalog integrity, stock graph skeletons, hull budgets, girder/material derivation, axial load and bending moment, multi-thrust superposition and torque warnings, steel/aluminum stress classification, connectivity BFS with orphan IDs, grid snapping, deterministic solver ordering, fatigue accumulation rules, single-vs-double-hull mass/facing armor, panel-to-combat facing mapping, hardpoint orientation basis, deterministic v2 round trip, v1-to-v2 migration, and all prior combat formulas and schema checks.
- `tests/runtime_smoke.gd` — **138** end-to-end checks: graph shipyard opening, hull switching, SubViewport/tool creation, core-only skeleton startup, grid placement, Z depth stepping, edge drawing, per-edge material/type edits, plating and directional armor, module mounting normals, live stat and label updates, hover readout contents, debug overlay geometry counts, delete/undo/redo, disconnected-structure blocking, fatigue display without stat changes, v2 save/load round trip, legacy v1 migration, graph-built 2v2 mass/thrust/speed handoff, plus all tactical combat scenarios for turret traversal, flanking damage, formations, command queues, attack-move, ROE, obstacle avoidance, and debug rendering.

## Changelog

See `CHANGELOG.md`. Latest entry: skeleton shipbuilder milestone (girder-graph blueprint v2 and v1 migration, grid editor with undo/redo, girder/material system, deterministic truss load solver, connectivity validation, plating and double hulls, module hardpoints, shipyard debug overlay, reserved fatigue hook, and graph-driven combat integration).
