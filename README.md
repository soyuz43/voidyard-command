# Voidyard Command

An early Godot 4.7 prototype for a 3D space RTS inspired by the tactical layer of Empire at War, with a data-driven modular shipbuilding system at its center. All hulls, factions, names, and placeholder visuals are original so the project does not depend on Star Wars intellectual property.

## Try It

The included launcher uses the Godot 4.7.2 console executable on this machine, with a `godot` on PATH fallback:

```powershell
.\run.ps1
.\run.ps1 -Mode editor
.\run.ps1 -Mode test
```

You can also launch Godot directly:

```powershell
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe" --path "C:\Users\thisi\workspace\personal\Godot_Projects\emp-at-war-ripoff"
```

Or open `project.godot` in the Godot editor and press F5.

## Current Vertical Slice

- **Shipyard:** Three hulls (Kestrel corvette, Bastion frigate, Leviathan destroyer) with 8, 14, and 22 module slots respectively.
- **Modules:** Twenty modules across reactors, engines, shields, weapons, armor, and utility systems. Every slot is configured independently. Weapons declare a mount class (`fixed_forward` or `turret`), traversal rate, tracking tolerance, damage type, and penetration bonuses in data.
- **Derived stats:** Mass, thrust, speed, turn rate, power generation and draw, crew, armor mitigation, shields, regeneration, repair, DPS, effective DPS, mount counts/traversal, directional defense facings, range, hit chance, cost, and build time all come from one calculation path (`ShipCalculator`).
- **Validation:** Missing engines, power deficits, and crew overflow block launch. Empty slots, lack of weapons, low thrust-to-mass ratio, and a power margin under 5 percent produce warnings.
- **Persistence:** Saved blueprints and names are stored in `user://shipyard_designs.json`; each hull keeps one saved custom blueprint that can be saved or reset independently.
- **Battle test:** A 2v2 custom-versus-stock trial on a 3D tactical plane with a fixed 60 Hz simulation, deterministic hit rolls, and victory/defeat detection.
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

- Select a hull on the left.
- Pick one module per slot in the center loadout list.
- Press `Save` to write the current blueprint, or `Reset` to restore the stock loadout.
- Press `BATTLE TEST` when the blueprint has no blocking errors.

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

`ShipCalculator.calculate(...)` combines these with hull and module data to emit per-weapon mount specs plus aggregate `weapon_effective_dps`, `average_traversal_deg_per_sec`, `fixed_mount_count`, `turret_mount_count`, and `defense_facings`. The shipyard displays effective DPS and the turret/fixed traversal breakdown, and the battle receives the identical stat dictionary.

## Debug Overlay

Press `F3` (or the top-bar `DEBUG [F3]` button) to toggle the tactical debug overlay. The overlay redraws every frame from live simulation state and pauses with the world:

- **Firing arcs and mounts:** yaw gimbal arcs (`arc_preview_radius`, `arc_segments`), a vertical pitch gimbal span, the mount's current aim direction, and a target line to its tracked target. Mount colors follow the fire-control FSM: grey Idle, amber Acquiring, cyan Tracking, orange Firing, blue Cooldown.
- **Directional defenses:** shield arc rings colored from red (empty) to cyan (full), plus gold armor ticks scaled by each facing's mitigation.
- **Orders and waypoints:** diamond markers and path lines for queued orders, colored by order type (cyan Move, red Attack, amber Attack-Move, green Guard/Hold). Selected ships' order paths are drawn even when the full debug overlay is off.
- **Formations and steering:** gold formation slot diamonds and anchor-to-destination lines, orange obstacle rings, and steering arrows: green desired velocity, white actual velocity, red separation, blue cohesion, yellow alignment, magenta obstacle avoidance.

The overlay uses `debug` values from `data/combat.json` for all radii and vector scales.

## Architecture

```text
data/
  hulls.json                  Hull bases, dimensions, slot counts, stock loadouts
  components.json             All modules, raw stats, mount class, damage type, traversal
  combat.json                 Tick model, engagement, mounts, defenses, steering, formations, ROE, debug
scripts/core/
  ship_catalog.gd             Autoload: parses JSON and exposes catalog queries
  game_state.gd               Autoload: saved designs and pending battle design
scripts/shipbuilding/
  ship_design.gd              Serializable blueprint model
  ship_calculator.gd          Derived stats, validation, mount metadata, directional facings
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
  shipyard_screen.gd          Blueprint editor UI
  blueprint_preview.gd        Custom-drawn top-down blueprint preview
  battle_screen.gd            Fixed-tick loop, input, orders, HUD, command card, effects
  selection_box.gd            Drag selection rectangle
  ui_theme.gd                 Shared color palette and Theme builder
scenes/main.tscn              Root scene
tests/
  smoke_test.gd               Data, formula, validation, and component checks (120)
  runtime_smoke.gd / .tscn    Shipyard, save/load, and tactical scenarios (109)
CHANGELOG.md                  Milestone changelog
```

The important architectural rule is that **the shipyard and the battlefield consume the exact same calculated stats**. There is no hidden second copy of ship stats in the combat scene. `ShipController` receives the result of `ShipCalculator.calculate(...)` and uses it at runtime. Combat behavior is split into small components (`MountComponent`, `DefenseComponent`, `OrderQueueComponent`, `ROEComponent`, `SteeringComponent`, `FormationComponent`) so `ship_controller.gd` coordinates rather than implements every rule, and `battle_screen.gd` owns the fixed-tick loop, input, HUD, and effects.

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

Add an object to `data/hulls.json`. Its `slots` dictionary defines slot counts by category, and `default_loadout` uses slot keys in the form `category_index`, starting at zero:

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

Hardpoint positions and ship visuals are generated from `dimensions`, assigned engines, and assigned weapons, so a new hull works without creating scene assets.

### Tune the simulation

- Formulas and validation live in `scripts/shipbuilding/ship_calculator.gd`.
- All combat balance lives in `data/combat.json` and the weapon/hull entries in `data/components.json` and `data/hulls.json`: tick rate, engagement ranges/speeds, mount classes, damage types, defense arcs, steering weights, formation templates, ROE tables, obstacles, spawns, and debug geometry scales.
- Scripts contain orchestration and visual/UI constants only; new balance values should go into data definitions.
- Camera defaults live in `scripts/combat/rts_camera.gd`.
- Ship geometry is built procedurally in `ShipController._build_visuals()`. This is intentionally replaceable by real model scenes later.

Run `.\run.ps1 -Mode test` after changing data or formulas.

## Suggested Build Order

The prototype is a foundation, not the full game. The highest-leverage next steps are:

1. **Combat follow-through:** subsystem targeting, damage states/critical hits, missile lock and interception, fighter squadrons, richer formation shapes, and an enemy AI that uses ROE, attack-move, and formations.
2. **Shipbuilding depth:** size-limited slots, hull-specific hardpoints, per-hardpoint firing arcs authored in the blueprint editor, heat/cooling, internal layout, power distribution, crew roles, supplies, refit/upgrade paths, multiple saved blueprints per hull, and a fleet roster.
3. **Strategic layer:** planets, economy, shipyard queues, logistics, tech progression, campaign persistence, and strategic AI.
4. **Content and polish:** original 3D models, VFX, audio, animations, tutorial, maps, mission objectives, and balance passes driven by automated match simulations.

## Known Prototype Limits

- There is one local blueprint trial mode; there is no campaign, economy, strategic map, production queue, multiplayer, or full opponent AI commander yet.
- Enemy ships use the stock blueprint and the default Aggressive ROE; they do not issue queued orders or choose formations.
- Simulation runs fixed 60 Hz steps without render interpolation; catch-up is capped at `max_ticks_per_frame`.
- Damage is directional by facing, but the impact bubble visual is still a single sphere; per-facing shield state is shown through the F3 debug arcs and status totals.
- Weapons resolve hits through accuracy rolls with homing visual bolts; there is no physical projectile collision or lead prediction, and no subsystem damage yet.
- Ships use primitive procedural meshes and no audio.
- Balance and pacing are initial values intended for iteration, not final tuning.
- Only one saved custom design per hull is stored.

## Tests

The headless test suite runs two scripts:

```powershell
.\run.ps1 -Mode test
```

- `tests/smoke_test.gd` — **120** data, formula, validation, and component checks: catalog integrity, stock loadouts, power/crew/validation rules, serialization, calculator DPS/traversal/facing derivation, mount arc/range/LOS gates, traversal lag and FSM states, directional hit resolution, penetration/deflection, ROE transition tables, queue preemption/append/cancel, formation slots/cohesion/footprint clearance, steering behaviors, and combat schema presence.
- `tests/runtime_smoke.gd` — **109** end-to-end checks: shipyard slot edits, invalid-blueprint gating, save/load, 2v2 spawning, selection, pause/resume, victory flow, plus tactical scenarios for fixed-tick stepping, debug overlay/command card creation, turret traversal kill across all fire-control states, fore-vs-flank damage differential, formation movement/slot spacing/arrival, shift-queued attack-move scan/engage/resume, queued move completion near a hostile, Hold Fire suppression and Aggressive restore, non-interruptive queued-order cancellation, LOS-blocked attack-move completion, obstacle-projected move destinations, and live waypoint/debug rendering.

## Changelog

See `CHANGELOG.md`. Latest entry: tactical combat depth vertical slice (firing arcs and turret traverse, directional defenses, formations and ROE, command queues and attack-move, steering, fixed 60 Hz tick, and the F3 debug overlay).
