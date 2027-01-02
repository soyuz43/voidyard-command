# Voidyard Command

An early **Godot 4.7** prototype for a 3D space RTS inspired by the tactical layer of *Empire at War*, built around a data-driven modular shipbuilder and deterministic tactical battles. Hulls, factions, names, and placeholder visuals are original.

## Quick Start

Requires **Godot 4.7.2** (standard build, GL Compatibility renderer).

```powershell
.\run.ps1                # Play
.\run.ps1 -Mode editor   # Open in the editor
.\run.ps1 -Mode test     # Run headless test suites
```

`run.ps1` uses `-Godot <path>` or `GODOT_BIN` when set, falling back to `godot` on `PATH`. You can also open `project.godot` in Godot and press **F5**.

## What Is In The Prototype

- **Modular shipbuilder:** Girder-graph construction on a 3D grid across **five hull classes** (Kestrel corvette, Bastion frigate, Leviathan destroyer, Argus dreadnought, Pennant super-carrier) with **35 module types** plus girders and panels, typed ports, A* power/fuel routing, and a load/stress solver.
- **Interior audit & workspace:** `BUILD` / `COMPONENTS` tabs, CAD camera with view triad, layers strip and part-granularity cutaway, advisory interior audit with clickable work-order cards and acknowledgments, unified Change Preview, and drag/guided relocation that trades clearance against rigidity with full undo.
- **Fleets & deployment:** Stock designs/fleets (duplicate to edit) and saved user designs (`v3` records / `v4` blueprints) in 2–4 slot fleets, library filters and compare, 2v2–4v4 battles, 1v1 Test Sortie, and `user://` persistence.
- **Tactical combat:** Fixed 60 Hz simulation with seeded rolls, directional shields and armor facings, gimbal/traversal weapons, formations, ROE stances, queued 3D orders, and 3D steering/yaw+pitch motion in arenas with `half_y > 0` (planar `half_y=0` small modes stay byte-identical). Rays resolve panel/girder/module OBBs on pitched hulls with severing and rigid-body detached sections; an F3 overlay exposes 3D steering/order/altitude readouts plus structural and telemetry layers.
- **Live ship systems:** One shared `ResourceNetwork` online/offline model in shipyard and battle, power/fuel cascades, damage-control rerouting, module HP, runtime tank fuel venting and link ruptures, compartment pressure and venting, physical `vent_hatch` seal & vent, and an opt-in damage-control crew/fire/valve simulation.
- **Capital scale:** A data-driven `engagement_scale` transform (`k=1` for small hulls; tunable `k` 8–12 for the 198 m Pennant carrier) scales arena bounds, spawns, weapon ranges, projectile speeds, ship speeds, and camera bounds while turn rates, geometry, damage, and fire rates stay unscaled.
- **Thin gameplay loop:** **Hold the Line** stages a stock Argus flagship against timed Bastion waves until 60 s relief. Keeping its `command_bridge` online is the objective; venting or losing the bridge cuts command link and fails the scenario.

Feature specs: [Shipyard](docs/SHIPYARD.md) · [Combat & ship systems](docs/COMBAT_SYSTEMS.md) · [Hull classes & capitals](docs/HULLS_AND_CAPITALS.md) · [Engagement scale](docs/ENGAGEMENT_SCALE.md) · [Damage control model](docs/DAMAGE_CONTROL.md)

## Essential Controls

| Context | Key inputs |
| --- | --- |
| Shipyard tools | `1`–`7` select/place · `Delete` remove · `Ctrl+Z` / `Ctrl+Y` undo/redo · `Ctrl+S` save · `F` fit camera · `Esc` cancel |
| Shipyard camera | MMB drag orbit · Shift+MMB pan · wheel zoom · triad ring drag roll · triad double-click HERO reset |
| Interior workspace | `I` switch `BUILD`/`COMPONENTS` · `H`/`D`/`N`/`P` layers · `E` explode · layers strip for Shell mode/cutaway/markers |
| Battle selection | Left click / Shift / drag select · `Ctrl+A` all friendly · `Esc` clear (cancels altitude drag first) |
| Battle orders | RMB click ground move / enemy attack · RMB hold + vertical drag altitude (`Esc` cancels) · command card `ALTITUDE` · `Ctrl`+RMB attack-move · Shift queue · `G`/`H`/`X` guard/hold/stop · `Backspace` cancel last |
| Battle camera / UI | WASD/arrows pan · `Q`/`E` yaw · `R`/`F` pitch · Alt+MMB orbit · wheel zoom · MMB pan · `1`–`5` ROE · `C` card · `P` pause · `F3` debug |

Full tables (command card seal/vent, navigation shortcuts, binding rules): [`docs/CONTROLS.md`](docs/CONTROLS.md). Shipyard bindings data: `data/shipyard_bindings.json`.

## Architecture Overview

- **Data-driven JSON in `data/`:** Hulls, templates, components, shipbuilding, combat, arenas, palette, stock designs/fleets, and input bindings. Colors resolve from `data/palette.json` through one squared industrial `Theme` (no script color literals).
- **One stat & network model:** Shipyard, fleet summaries, and battle all consume `ShipCalculator` and pure `ResourceNetwork` evaluation. Runtime online states, module integrity, pressure, and fuel inventory are never serialized into blueprints (`v4`) or records (`v3`).
- **Deterministic simulation:** Pure graph/geometry/combat modules are isolated for headless tests. `BattleScreen` owns the fixed-tick loop, system events, and impact FX; `SectionDetacher` is the only rigid-body service; `RosterStore` owns `user://` I/O and migration.

Data schemas, script directory map, and invariants: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Testing

```powershell
.\run.ps1 -Mode test
```

Runs formula smoke tests (**712** checks), end-to-end runtime smoke tests (**595** checks), and four scenario suites (damage control 26, Argus battle 4, carrier battle 12, Hold the Line 6). Suite descriptions, windowed GUI verification harnesses, stock-design generators, and probes: [`docs/TESTING.md`](docs/TESTING.md).

## Known Prototype Limits

- **Strategic scope & AI:** No campaign, economy, strategic map, production queues, or multiplayer. Enemies use per-ship ROE plus a narrow deterministic altitude-band doctrine in `half_y > 0` arenas (no coordinated fleet strategy). Fleet cost is shown but not enforced.
- **3D combat interims:** Ships move/steer/accept altitude orders in 3D volumes (`half_y > 0`; capital `half_y = 1000 m`), but defense stays 4-arc (session 2 owns 6-arc remap), formation templates stay horizontal at anchor altitude (session 3 owns 3D templates), and hull roll is always `0` (yaw+pitch only). Compartment derivation is cell-based (4096-cell cap), and static pressure injury is limited to a timed crew-shock debuff.
- **Carriers & command authority:** No strike craft, launch/docking, pilot AI, or command-authority handoff. Pod bay-door and launch-tube annotations are data-only.
- **Resources & repair:** Power/fuel supply is binary per resource (no thrust fuel burn, refueling, brownouts, or analog flow) and there is no structure/module repair. Manual links are never auto-rerouted; lost routes are permanent without online damage control.
- **Seal & vent:** Requires an online `vent_hatch` for venting; breached boundaries cannot be door-sealed; crew evacuation races and vent-related crew deaths are not modeled.
- **Presentation & balance:** Primitive shared-mesh visuals (no hull lofting), visual-only debris without collision, 60 Hz fixed tick without render interpolation, UI-only audio, and first-pass balance (capital carrier duels are long attrition fights; the interior audit is advisory rather than a placement gate).

Measured tuning snapshots and the full engineering limits list: [`docs/BALANCE_AND_LIMITS.md`](docs/BALANCE_AND_LIMITS.md).

## Documentation

| Document | Contents |
| --- | --- |
| [`docs/CONTROLS.md`](docs/CONTROLS.md) | Complete shipyard, battle, and UI input tables |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Data files, script layout, persistence schemas, architecture invariants |
| [`docs/SHIPYARD.md`](docs/SHIPYARD.md) | Builder, interior audit, work orders, Change Preview, cutaway/layers/workspace specs |
| [`docs/COMBAT_SYSTEMS.md`](docs/COMBAT_SYSTEMS.md) | Tactical combat, structural damage, live power/fuel, pressure, module HP, seal/vent, DC sim, Hold the Line |
| [`docs/DAMAGE_CONTROL.md`](docs/DAMAGE_CONTROL.md) | Damage-control simulation model reference |
| [`docs/HULLS_AND_CAPITALS.md`](docs/HULLS_AND_CAPITALS.md) | Hull classes, Argus & Pennant specifications, generator extensions, loadout contract, pod seams |
| [`docs/ENGAGEMENT_SCALE.md`](docs/ENGAGEMENT_SCALE.md) | Capital `engagement_scale` similarity transform, camera framing, missile lifetime, arena preview |
| [`docs/HULL_TEMPLATE_SCHEMA.md`](docs/HULL_TEMPLATE_SCHEMA.md) | Closed hull-template JSON schema |
| [`docs/BALANCE_AND_LIMITS.md`](docs/BALANCE_AND_LIMITS.md) | Recorded tuning snapshots and full prototype limits |
| [`docs/TESTING.md`](docs/TESTING.md) | Test suite descriptions, headless/windowed harness commands, probes |
| [`CHANGELOG.md`](CHANGELOG.md) | Version history and unreleased changes |

## Changelog

See [`CHANGELOG.md`](CHANGELOG.md).
