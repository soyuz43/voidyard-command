# Hull Classes And Capital Hulls

All design values live in `data/hulls.json` and `data/hull_templates.json`. There are five hull classes:

| Hull class | ID | Length (dimensions) | Notes |
| --- | --- | --- | --- |
| Kestrel-class Corvette | `kestrel_corvette` | 6.2 m | Small hull (`k=1`) |
| Bastion-class Frigate | `bastion_frigate` | 11.2 m | Small hull (`k=1`) |
| Leviathan-class Destroyer | `leviathan_destroyer` | 17.8 m | Small hull (`k=1`) |
| Argus-class Dreadnought | `argus_dreadnought` | 40 m hull record (see below) | Capital hull; below the capital-scale threshold |
| Pennant-class Super-Carrier | `pennant_carrier` | 198 m | Super-capital twin-pod carrier; triggers capital `engagement_scale` |

Hull records and budgets also live in `data/shipbuilding.json` (`hull_budgets`, `default_frames`). Generator template fields are documented in [`HULL_TEMPLATE_SCHEMA.md`](HULL_TEMPLATE_SCHEMA.md).

## Capital Ship / Carrier-Ready Hull (Argus, 0.20.0)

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
