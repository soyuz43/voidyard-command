# Changelog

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
