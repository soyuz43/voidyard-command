# Data And Architecture

All design values live in JSON under `data/`: `hulls.json`, `shipbuilding.json` (grid, budgets, girders/materials, panels, ports, routing, fuel, stress, visuals, `interior` audit/ghost/network/drag-threshold/marker-pick controls, `interior_audit.work_order_rules` work-order table + `interior_audit.marker_shapes` marker table, `cutaway` axis/depth/beyond-mode/ghost controls, default frames), `shipyard_bindings.json` (single data-driven shipyard input binding table), `components.json` (optional per-component `integrity_multiplier`), `combat.json` (simulation, `camera` zoom/pan bounds, engagement, mounts, damage types, defense arcs, structural combat with `integrity.module_integrity` per-mass/category ratios and module ray retention, `fuel_runtime` tank conductance/line volume/venting end/breach bounds/fuel-mist FX caps, `impact_fx`, `systems` live cascades/reroute, `pressure` compartment/venting model + thresholds/impulse/cascade/shock/vapor/debug, steering, formations, ROE, debug), `designs_stock.json`, `fleets_stock.json`, `arenas.json` (`engagement_scale`, `half_y` volume half-height (`0` small default, `100` base -> `1000` capital resolved), capital spawn rules), `palette.json` (210 tokens, 2 documented blue exceptions; no new tokens were added for 0.18.0 triad/layers/cutaway — existing palette tokens only), `dry_dock.json` (camera + `triad` geometry/color/sensitivity controls), and `starter_templates.json`. Design records remain schema v3 with the additive `acknowledged_findings` array; blueprints remain schema v4; global workspace prefs remain additive keys inside `session.json` `shipyard_view`.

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
                      defense arcs, orders, ROE, 3D steering, formation; plus pure altitude_order.gd and ai_commander.gd helpers)
scripts/ui/           main router, menu, shipyard, design library + cards, fleet roster, deploy,
                      arena preview, test sortie picker, battle screen, floating command panel,
                      modal dialog, view triad widget
shaders/              orbital sky/planet/atmosphere + shared impact_fx debris shader + vapor_fx soft quads
tests/                smoke_test.gd, runtime_smoke.gd, focus_fire_probe.gd, GUI verification harnesses
```

**Architecture rule:** the shipyard, fleet summaries, and battlefield consume the same `ShipCalculator.calculate_design()` result and the same pure `ResourceNetwork.evaluate_live()` ruleset. Live online state, `evaluate_live()` runtime fuel/blocked-link filters, module integrity/state, compartment/pressure state, tank inventory, and link-rupture state are runtime-only and never serialized into blueprints (v4) or records (v3); links stay as-is. Design-time installed totals and delta-v remain unchanged by runtime fuel. No second stat model exists. Pure graph/geometry/combat functions are isolated for deterministic tests; `SectionDetacher` is the only service that creates rigid bodies; `BattleScreen` owns the fixed-tick loop, system-event stream, and impact FX service. Blueprint serialization is deterministic v4 (sorted IDs, rounded floats); `RosterStore` owns `user://` IO and migration (legacy v2 designs and v1 slot payloads migrate into v4).

## Roster, Saves & Presentation

- **Designs, fleets, deployment:** Named designs (`user://designs.json`, v3 records with nested v4 blueprints), fleets of 2–4 slots (`user://fleets.json`, v1), stock designs/fleets (read-only; duplicate to edit), legacy migration, library with filters/compare, fleet validation, deploy screen, 2v2/3v3/4v4 and Test Sortie battles, and session memory (`user://session.json`). Design records have stable IDs; fleets reference IDs.
- **Presentation:** One shared squared industrial `Theme`, all colors resolved through `data/palette.json` (teal player, crimson enemy, amber UI accent, cyan reserved for shields), smoke-enforced blue-dominance guardrail and no script color literals.

## Related References

- Hull template closed schema: [`HULL_TEMPLATE_SCHEMA.md`](HULL_TEMPLATE_SCHEMA.md)
- Damage-control model reference: [`DAMAGE_CONTROL.md`](DAMAGE_CONTROL.md)
- Input binding tables: [`CONTROLS.md`](CONTROLS.md) and `data/shipyard_bindings.json`
