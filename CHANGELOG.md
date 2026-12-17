# Changelog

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
