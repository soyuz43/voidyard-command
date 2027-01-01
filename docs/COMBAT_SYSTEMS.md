# Combat And Ship Systems Specification

Detailed reference moved out of `README.md`. For data-driven spatial scale (`engagement_scale`), camera framing, and missile flight scaling see [`ENGAGEMENT_SCALE.md`](ENGAGEMENT_SCALE.md).

## Core Combat And Live Systems

### Tactical Combat

Fixed 60 Hz simulation with seeded deterministic rolls, directional shield arcs and armor facings, weapons with gimbal limits/traversal and fire-control FSM (`Idle → Acquiring → Tracking → Firing → Cooldown`), formations (line/wedge/diamond), ROE stances, command queue (move/attack/attack-move/guard/hold/stop, shift-queue, cancel last), steering (seek/arrive/separation/cohesion/alignment/obstacle avoidance), click/drag selection, command card, RTS camera, and F3 tactical/structural/telemetry overlay.

### Structural Damage

Weapon rays resolve nearest-first through panel/girder/module OBBs with AP vs. AC penetration, breached/destroyed panels, spaced-armor gaps, overstress/fatigue modifiers, deterministic severing, BFS island detection, and `SectionDetacher`-spawned rigid-body detached sections that drift, spin, and lose command/subsystems. `resolve_ray_damage()` returns an `impact_events` stream (`panel_stopped`, `panel_penetrated`, `panel_breached`, `panel_destroyed`, `edge_hit`, `edge_severed`, plus module hits); `DefenseComponent` emits `shield_hit`/`armor_deflect`.

### Live Systems & Cascades

`ResourceNetwork.evaluate_live(core_design, links)` is the pure shared ruleset for shipyard, fleet summaries, and battle: adjacency is recomputed from live positions, blocked paths reuse the design-time validator, links with detached endpoints are kept as orphaned records, and a consumer is offline only when all routes/supplies for a resource are gone. `ShipCalculator.calculate_graph()` exposes per-module online states and aggregates only online DPS, shield capacity/regen, thrust, and utility bonuses while retaining `installed_*` totals; engines require both power and a fuel route. On structural mutation batches, combat re-evaluates the post-sever core graph, moves mounts to an `Offline` gate (dropping targets and slumping to rest yaw), clamps offline shield arcs, and lets zero-thrust ships drift with velocity and orders intact. `system_events` (`module_offline`/`module_online` with `cause: route_severed|supply_lost|detached|rerouted`) feed grouped battle-log lines, HUD offline badge/count, F3 offline-module tint + blocked-link coloring, telemetry (offline count, time to first offline, per-module duration, reroute attempts/successes), and ImpactEffects spark/flicker feedback. With online damage control, blocked auto links reroute through `auto_route_missing()` after an 8 s tick timer; manual links are hard-wired and never auto-rerouted, and without damage control route loss is permanent for the battle. Module HP and runtime fuel are modeled in Module Damage & Runtime Fuel below; no thrust fuel burn, analog flow, priority, or structure repair is modeled.

### Compartment Pressure & Venting

Sealed compartments are derived deterministically from blueprint bounds and panel OBBs (`CompartmentSystem`): a 1.0 m coordinate-compressed cell graph (cap 4096 cells) is flood-filled from exterior vacuum, enclosed regions become compartments, and `pressurized_seeds` module categories (crew/bridge/reactor) initialize at 101.3 kPa while unseeded voids start at 0 kPa. Each compartment stores volume, cells, boundary panels/areas, contained modules, pressure, and gas mass; topology recomputes only on structural mutation batches (panel breach/destroy, edge sever, detachment) and runtime pressure/geometry is never serialized. `PressureSystem` applies leak/openings (breached fraction 0.05–0.6 scaled by damage; destroyed = full panel area), exponential vent-to-vacuum `p_next = p * exp(-k * A_open / V * dt)`, and conservative no-overshoot equalization through breached internal boundaries; only active leaking/exchanging compartments are integrated per tick. Explosive decompression is analytic at topology change (drop rate >= threshold and A/V >= minimum ratio), one crossing per compartment: it logs one event, applies a bounded opposite-vent-normal impulse on `ShipController` (dv <= 6.0), applies weighted `pressure_load` damage to boundary panels/edges/modules through the existing damage functions (stable ID order, cascade depth <= 2 before connectivity), and applies a 4 s crew-shock debuff (accuracy x0.8, turn x0.7). `system_events` adds `compartment_breached`, `explosive_decompression`, `venting_started`, `venting_ended`; telemetry/F3/battle-log surfaces and deterministic vapor soft-quad FX complete the read. No new RNG draws.

### Module Damage & Runtime Fuel

Resolved module OBBs join the structural ray target set (`StructuralGeometry.build_metrics()` + `cast_ray()`): nearest entry wins, with ties ordered panel → impact-arc match → module → stable ID, and destroyed modules leave the active set. Module integrity is derived from `mass × per_mass_point × category multiplier` (reactor tough, weapon medium, fuel tank fragile; optional component `integrity_multiplier`), with intact → breached → destroyed ratios mirroring panels. Destroyed modules emit `module_destroyed` (`weapon_impact` or `pressure_load`), are excluded from `ShipController` stats rebuilds and `evaluate_live()` supply graphs, and their weapon mounts stay permanently offline (no reroute restore) while surviving reactors cascade through the existing 0.12.0 online/offline path. Runtime fuel (`FuelSystem`) keeps per-tank `{capacity, amount, integrity, opening_area}`, initialized full at spawn; breached tanks vent through the shared 0.13.0 orifice-area function with `fuel_runtime.tank_conductance` on an active-set-only tick, destroyed tanks dump remaining fuel in one burst, and runtime usable fuel is the sum of connected non-empty tanks. Fuel links carry line inventory: a ray intersecting a link path cell (or structure loss removing one) vents `line_volume_tonnes`, marks the link blocked, and enters the existing 0.12.0 damage-control reroute path (manual links remain hard-wired). Engines lose feed through the existing online gating path (`supply_lost` or `route_severed`). `system_events` adds `module_breached`, `module_destroyed`, `tank_ruptured`, `fuel_link_ruptured`, `fuel_vented` (start/end/burst/link totals, never per-tick spam); telemetry tracks module kills by category, time-to-first-module-kill, fuel vented/lost, link ruptures, and reroutes after rupture; F3 draws module integrity bars and tank level readouts; the battle HUD shows a runtime `FUEL REMAINING` readout; `ImpactEffects` adds a capped orange `ImpactFuelMist` soft-quad MultiMesh bucket with hash sampling. Wreck/detach handoff snapshots tank amounts and compartment pressures once; wrecks and detached sections never simulate pressure or fuel after handoff. Runtime module/fuel state is never serialized, and no fuel burn/refueling exists.

### Impact Feedback

Deterministic, visual-only ballistic MultiMesh debris (chunks/chips/sparks/deflection tracers) with directional ejecta/spall, caliber scaling, momentum inheritance, pause-safe TTL/heat cooling, breached-panel scorch tint, and preallocated caps. It uses no rigid bodies, no combat RNG, and does not affect combat state. Vapor and orange fuel-mist instances add dedicated soft-quad MultiMesh buckets driven by pressure flow / fuel venting (hash-sampled spread, per-tick cap, TTL fade, palette-driven colors). Tune under `impact_fx`, `pressure.fx`, and `fuel_runtime.fx` in `data/combat.json`; palette tokens live in `data/palette.json`.

## Damage-Control Simulation (0.19.0)

An opt-in first playable damage-control layer: the same incident can cripple one ship and leave another limping because of compartment layout, routing, equipment, and crew readiness.

- **Localized releases.** Tank and line releases resolve to a compartment or to exterior vacuum, and fuel is booked once (`total_lost`) then tracked as retained, vented, burned, or purged.
- **Compartment fire.** Pressure, oxygen, released fuel, heat, and fire are separate per-compartment state. Ignition needs fuel, oxidizer, pressure, and an ignition event; a pressurized inert space is not habitable, and decompression is a separate event. Heat damage flows through the existing structural/module damage functions.
- **Physical isolation.** `FuelBranchGraph` derives shared pipework from the live fuel routes. A valve sits on a routing cell: closing one on a private run cuts only that feed, closing one on a shared trunk cuts every feed that crosses it. Reopening never repairs a rupture. A CO2 purge of an already isolated branch removes its fuel and leaves it carrying no usable fuel.
- **Design-time redundancy.** The shipyard's **Fuel Feed Redundancy** stat and the new `shared_fuel_trunk` interior-audit rule use the same topology the battle uses, so you can see a single point of failure before the fight (the stock Kestrel's two ion drives share 2.5 m of fuel routing; the Bastion's feeds are independent).
- **Routing that respects isolation.** Automatic recovery never rebuilds a route across an isolated branch and never re-routes a feed the crew deliberately cut.
- **Crew standardization.** Teams are formed by response-capable modules (damage control, command bridge, crew quarters) and have a home zone, a procedure profile, and a readiness value. A response runs travel → setup → work: a backup crew must cross the ship (destroyed bulkheads are never bypassed), a mismatched procedure adds 2 s of setup, and a fatigued team works slower. The team that can start soonest wins the incident, so a local crew beats a remote specialist and a standardized backup beats a mismatched one. Standardization never adds crew or bypasses destroyed access.
- **F3 overlay.** Compartment oxygen, released fuel, active fire, valve state (with `TRUNK` marking shared pipework), the current response job, and feed redundancy mode, plus causal log lines.

Enable it in a sandbox battle with a `combat_overrides` block (`{"damage_control_sim": {"enabled": true}}`) or flip `data/combat.json` → `damage_control_sim.enabled` (stock battles are unchanged while it is off). Model reference: [`DAMAGE_CONTROL.md`](DAMAGE_CONTROL.md).

```
SHARED ROUTE: engines_online=0 thrust=0.000 hull_hp=3900.00 feed=shared trunks=1 valves=[Hangar=isolated/trunk] fire=["B"]
INDEPENDENT ROUTE: engines_online=1 thrust=460.000 hull_hp=3900.00 feed=independent trunks=0 valves=[Hangar=isolated] fire=["B"]
CREW COMPATIBLE BACKUP: assigned=2 started=92 travel=1.5s setup=0.0s hops=1
CREW UNFAMILIAR BACKUP: assigned=2 started=211 travel=1.5s setup=2.0s hops=1
CREW LOCAL (in the zone): assigned=2 started=2 travel=0.0s setup=0.0s
```

## Seal & Vent (0.21.0)

`vent_hatch` is now a working mechanic instead of a placement seam.

- **Forced vent (`vent_section`)**: adds `forced_vent_area` to the target compartment's external opening. The pressure tick uses the existing vent math; the opening is re-applied on every topology re-evaluation so it stays sticky across damage. Requires an online `vent_hatch` in that compartment; without hardware the order is rejected with an actionable log line. Manual vent is deliberate and irreversible.
- **Vacuum consequences**: modules in a vented compartment go offline through the existing online gating (vacuum gating in `refresh_live_state`); the compartment becomes impassable to crew/DC transit, so response jobs reroute or cancel with `access_lost`. The vent plume is emitted through `ImpactEffects` vapor openings; a loud log line and pressure-gauge drop mark the event.
- **Seal (`seal_section` / `unseal_section`)**: sets a runtime `sealed` flag on the compartment's intact internal boundaries, removing them from gas exchange (`exchange_links`) and crew transit. The command-card `SEAL` button is a toggle: on an already-sealed section its label flips to `UNSEAL`, and pressing it reopens the section (restoring gas exchange and DC routing) with a log line. Breached boundaries cannot be door-sealed (patching is deferred).
- **Automatic DC vent**: only fires when the zone has an online `vent_hatch`, an online coordinator, and no crew response pool in that zone (evacuation race is D2, deferred). When withheld, one throttled log line per compartment/reason names the cause (crew pool present, offline hatch, or offline coordinator) — no silent no-ops.
- **Determinism / state**: all seal/vent state is runtime-only (no schema bump), uses no RNG, and the original three hulls remain byte-identical.

## Thin Gameplay Loop: Hold the Line (0.22.0)

The first playable objective loop, blending the fleet-command pressure of an Empire-at-War-style battle with the systems-consequence engineering of a Kerbal-style sim:

- **Objective**: from the main menu, **HOLD THE LINE** launches a single flagship (stock Argus carrier, damage control enabled). Keep the flagship alive and its `command_bridge` module online until relief arrives at 60 s. The HUD strip shows `RELIEF` seconds, `WAVES n/N`, and `COMMAND ONLINE/LOST`.
- **Enemy pressure**: raider waves (stock Bastion frigates) arrive on a fixed schedule (t=0, 18 s, 38 s); each wave is announced in the battle log and spawns at the arena's red points.
- **Consequence for damage/venting**: the objective is tied to the live `module_states` online gating. Venting a compartment takes its modules offline, so venting the bridge compartment cuts the command link and immediately fails the objective (`COMMAND LINK LOST`); losing the flagship fails as `FLAGSHIP LOST`. Surviving to relief ends in `OBJECTIVE HELD`.
- **Determinism**: scenario timing is tick-based with no gameplay RNG; wave schedules and objective state are data-driven in `data/combat.json` → `gameplay_loop.scenarios.hold_the_line`.
