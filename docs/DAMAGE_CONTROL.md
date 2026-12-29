# Damage-Control Simulation (0.19.0)

The damage-control simulation adds a first playable layer of localized damage
control to Voidyard Command: fuel releases are localized to compartments,
compartments carry oxygen/fuel/heat/fire state, the powered damage-control
module coordinates a bounded incident queue, crews isolate physical fuel
branches, and standardization determines how quickly a backup team can help
outside its home section.

The model is **opt-in**. Stock battles are unchanged until
`combat.damage_control_sim.enabled` is set to `true`.

---

## 1. Enabling the simulation

The feature is configured in `data/combat.json` → `damage_control_sim` and is
disabled by default. A sandbox battle can enable it without touching stock
data by passing a `combat_overrides` block in the battle configuration:

```gdscript
var battle_config := {
    "ok": true,
    "mode_size": 1,
    "player_slots": [record],
    "enemy_slots": [record],
    "combat_overrides": {"damage_control_sim": {"enabled": true}}
}
```

`BattleScreen._ready()` merges `combat_overrides` into the copied combat
configuration, so the override never mutates the shared catalog.

---

## 2. Fuel releases and accounting

`FuelSystem` resolves every tank or line release to a physical location and
books it exactly once:

| Quantity | Meaning |
|---|---|
| `total_lost` | Fuel removed from the supply (release) |
| `total_released` | Same event, kept for symmetry with `total_lost` |
| `retained_in_compartments` | Released fuel currently inside a compartment |
| `vented_outside` | Released fuel that left through an opening to vacuum |
| `burned_in_fire` | Released fuel consumed by compartment fire |
| `purged_in_branch` | Released fuel removed by a CO2 purge of an isolated branch |

`total_lost = retained + vented_outside + burned + purged` at all times. A
release is never counted twice: venting a compartment moves fuel from
`retained` to `vented_outside`, it does not increase `total_lost` again.

A release outside the hull resolves to exterior vacuum and cannot sustain a
fire.

---

## 3. Compartments: pressure, oxygen, fuel, fire

Pressure (0.14.0) and damage control keep separate state per compartment:

- `pressure` / `gas_mass` — the existing pressure model, unchanged.
- `oxygen_fraction` — oxidizer availability. A pressurized *inert* space
  (`inert_fraction`, default 0.0) is not the same as a pressurized habitable
  space (`habitable_fraction`, default 0.21, seeded by `crew`/`bridge`
  categories).
- `released_fuel` — fuel currently in the compartment.
- `heat` / `fire_active` — fire state and accumulated heat.

Ignition requires **all** of: released fuel above
`ignition_min_fuel_tonnes`, `oxygen_fraction` above `min_oxygen_fraction`,
pressure above `min_pressure_kpa`, and an explicit ignition event (a weapon
impact or a scripted incident). Decompression is a separate event: venting to
vacuum does not ignite anything by itself.

Fire consumes fuel and oxygen, produces heat, and vents the fuel it burns.
Heat above `damage_heat_threshold` applies damage through the existing
structural/module damage functions (`StructuralCombat.apply_fire_heat_loads`),
bounded by `max_damage_per_tick` and `max_targets_per_tick`.

Intact bulkheads contain fire. Fuel, oxygen and heat only move across a
breached opening (the same openings the pressure model uses). A fuel
connection is not a flame path.

### Topology changes

`CompartmentSystem._preserve_contents_on_topology_change()` preserves
compartment contents across geometry changes by cell overlap:

- Split: contents are distributed proportionally to overlapping cells.
- Merge: contents are recombined.
- Cells that leave the hull vent their contents to vacuum (recorded in
  `compartments.vent_losses`) instead of silently disappearing.

Oxygen and fire are never reinitialized just because a compartment id
changed.

---

## 4. Physical fuel branches and isolation valves

`FuelBranchGraph` (`scripts/combat/fuel_branch_graph.gd`) derives the
physical routing topology from the live fuel links:

- Each fuel link contributes its ordered routing cells.
- A cell used by more than one feed is **shared pipework**.
- A maximal run of shared cells of at least `shared_trunk_min_cells` is a
  **shared trunk** — a single point of failure for every feed in the run.

An isolation valve is placed on a **physical routing cell**, not on a whole
link. That is what makes isolation surgical:

- Closing a valve on a **private run** cuts only the feed that owns that run.
- Closing a valve on a **shared trunk** cuts every feed that crosses it.
- `representative_cell_for_link()` prefers private runs, so "cut this feed"
  picks the local branch valve nearest the consumer.
- `representative_cells_for_compartment()` picks the entry cell inside the
  affected compartment, so an incident isolates the feed *into that section*.

Reopening a valve restores flow only when the branch is intact. A ruptured
link stays ruptured and blocked: reopening a valve never repairs a rupture.

### CO2 purge

`purge_branch()` implements the allowed v1 inerting case: it requires the
branch to be **already isolated**, marks it purged, removes the released fuel
from the affected compartment (which extinguishes a fire there), and leaves
the branch carrying no usable fuel while purged. A purge never repairs a
rupture either.

---

## 5. Routing that respects isolation

The pre-existing automatic reroute path (0.12.0) may rebuild a route when a
feed is lost. With the damage-control simulation enabled it must not undo a
crew decision:

- `ResourceNetwork.auto_route_missing()` accepts `forbidden_cells` — a route
  that would cross an isolated cell is rejected, not merely deprioritized.
- `ResourceNetwork.auto_route_missing()` accepts `skip_consumers` — a feed
  that was cut on purpose is never re-routed to a different tank.
- `ShipController._schedule_reroute()` does not schedule a reroute for a link
  that is blocked by isolation.
- `StructuralCombat.refresh_live_state()` does not treat an isolation-blocked
  link as a structural rupture.

The live network is still the single source of truth for whether an engine
has fuel: isolation only removes the feed from the network, it never invents
flow.

---

## 6. Crew response and standardization

### Who fields a team

A **team** is an installed component listed in `teams.team_component_ids`
that also has a procedure profile in `teams.component_profiles`:

| Component | Profile | Team size |
|---|---|---|
| `damage_control` | `fire` | 2 (crew requirement) |
| `command_bridge` | `command` | 2 (crew requirement) |
| `crew_quarters` | `general` | 12 (berthed crew) |

A module's `crew` field is manpower to *operate* it, not a damage-control
team: a reactor with four crew does not field a firefighting team. Team size
is the component's `crew`, or its `crew_capacity` when it has no crew
requirement (crew quarters).

Each team has a **home zone** (the compartment its module is berthed in), a
**procedure profile**, an **availability** flag, and a **readiness** value.

### Priority policy (fixed, documented)

`response.priority_order` (default `fire`, `fuel_release`, `link_rupture`)
ranks incidents; ties break on incident id. Capacity is
`online coordinators x response.max_concurrent_jobs`, so a ship with two
powered damage-control modules can work two incidents at once.

### How long a response takes

A job runs through three phases:

1. **travel** — compartment hops through intact bulkheads ×
   `travel_seconds_per_hop` (1.5 s). A destroyed bulkhead is not a route:
   access is never bypassed. One surviving skin of a double bulkhead still
   keeps the route open.
2. **setup** — procedure unfamiliarity: `local_setup_seconds` (0.0) for a
   team already in the zone, `compatible_setup_seconds` (0.0) for a remote
   team with the matching profile, `mismatch_setup_seconds` (2.0) for a
   remote team with the wrong profile.
3. **work** — `job_duration_seconds` × the profile multiplier
   (`local_duration_multiplier` 0.9, `compatible_duration_multiplier` 1.0,
   `mismatch_duration_multiplier` 1.1). A local crew is slightly quicker on
   its own equipment, so standardization never makes a backup *better* than
   the crew standing in the section.

The team that can **start work soonest** wins the job (travel + setup, then
work multiplier, then team id). A local crew with the right gear therefore
beats a remote specialist, and a standardized backup beats a mismatched one.

### Readiness

Working an incident tires the crew: readiness drops by
`readiness.fatigue_after_job` (0.35) and recovers at
`readiness.recovery_per_second` (0.08/s). Below
`readiness.degraded_threshold` (0.75) the team works and sets up more slowly
(`degraded_setup_multiplier` 1.5, `degraded_work_multiplier` 1.35). Readiness
is continuous and deterministic — no RNG.

### Failure modes

- No online coordinator → no incident is ever assigned; the incident stays
  queued and is logged.
- No team can reach the zone → the incident stays pending (never silently
  dropped).
- The route is cut while a crew is en route → the job is cancelled with
  `response_job_cancelled` (reason `access_lost`), the team is released, and
  the incident is re-queued.
- A team's module is destroyed mid-job → the team is unavailable and the
  incident is re-assigned to another team.
- A team with no readiness left is not a candidate until it recovers.

### Metrics

`DamageControlSystem.readiness_snapshot()` exposes per-ship readiness:
teams (profile, home zone, readiness, availability, jobs completed), capacity,
active/pending jobs, and aggregate history — jobs handled, how many were
local vs. reassigned, average setup and travel time, and the profile-match
rate. The battle command card shows a one-line summary
(`DC: 2 teams | ready 86% | 1/1 jobs | 3 local/1 reassigned`) and the F3
overlay shows each job's phase, travel, setup, and the active valve state.

---

## 7. Observability

### 7.1 Design time — see the single point of failure before the fight

`FuelRouteTopology` (`scripts/shipbuilding/fuel_route_topology.gd`) owns the
definition of a shared trunk and is used by **both** the shipyard and the
battle simulation, so the advice in the yard always matches the isolation
behavior in battle.

- **Shipyard stat.** The LIVE PERFORMANCE panel gained a **Fuel Feed
  Redundancy** row: `independent (2 feeds)` (green), `shared (1 trunk)`
  (amber), or `no engine feed`.
- **Interior audit rule.** `shared_fuel_trunk` (severity: warning) reports
  every pair of engine feeds that physically share routing, naming both
  engines and the shared length in meters. It renders as a linked-bracket
  marker on the shared run and becomes a work order with a **REROUTE FEED**
  primary action (and **RELOCATE MODULE** as the alternate).
- **Validation warning.** Designs with several engines on one trunk also get
  a build warning: *"Engine feeds share 1 fuel trunk: a single rupture
  disables every engine."*
- **Stock reality.** The audit is not cosmetic: the stock **Kestrel**'s two
  ion drives share 2.5 m of fuel routing (one rupture disables both), while
  the stock **Bastion**'s feeds are independent, and the **Leviathan** has
  two of three drives sharing 3.0 m.

### 7.2 Battle time

The F3 overlay shows, per ship:

- compartment oxygen fraction, released fuel, and active fire;
- isolation valve state (`OPEN` / `ISOLATED` / `PURGED`) with `TRUNK` marking
  valves on shared pipework;
- the current response job (incident kind, phase `TRAVEL` / `SETUP` / `WORK`,
  action, team, remaining timers);
- feed redundancy mode (`shared` / `independent`) and trunk count.

Causal transitions are logged rather than every tick, for example:

```
Hangar fire — Isolation valve closed — Hangar fuel branch isolated (shared trunk).
Drive offline — fuel branch isolated by damage control.
Hangar fire — Hangar fuel branch isolated (shared trunk) — engines remain online through stbd.
```

---

## 8. Running the scenario

Headless (repeatable checks):

```powershell
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless `
  --path "C:\Users\thisi\workspace\personal\Godot_Projects\emp-at-war-ripoff" `
  res://tests/damage_control_scenario.tscn
```

Windowed (sandbox battle with the simulation enabled and the hangar incident
already running):

```powershell
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe" --path `
  "C:\Users\thisi\workspace\personal\Godot_Projects\emp-at-war-ripoff" `
  res://tests/damage_control_scenario.tscn
```

Expected output:

```
SHARED ROUTE: engines_online=0 thrust=0.000 hull_hp=3900.00 feed=shared trunks=1 valves=[Hangar=isolated/trunk] fire=["B"]
INDEPENDENT ROUTE: engines_online=1 thrust=460.000 hull_hp=3900.00 feed=independent trunks=0 valves=[Hangar=isolated] fire=["B"]
```

The scenario also opens the shipyard with both fixture layouts and checks
that the **Fuel Feed Redundancy** stat and the interior audit agree with the
runtime classification.

The fixtures (`tests/damage_control_fixture.gd`) are matched carrier-like
hulls: three adjacent sections (fuel bay, hangar, engineering) with the same
scripted hangar incident. The only difference is the starboard fuel route —
through the affected section (shared) or over a bypass spine (independent).

---

## 9. Deferred

Detailed chemistry and detonation, fire spread through breached bulkheads,
cross-ship crew transfer, a full crew UI, ship-wide fire-resistance stats,
design-time crew team/kit authoring (teams are catalog-defined in v1), and
per-crew individual agents remain out of scope for this pass.
