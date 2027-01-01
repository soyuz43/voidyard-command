# Testing And Verification Harnesses

## Running the standard suite

```powershell
.\run.ps1 -Mode test  # uses $env:GODOT_BIN, or falls back to bundled default path / PATH
.\run.ps1 -Mode test -Godot "C:\path\to\Godot_v4.7.2-stable_win64_console.exe"
$env:GODOT_BIN = "C:\path\to\Godot_v4.7.2-stable_win64_console.exe"; .\run.ps1 -Mode test
```

Direct headless equivalents (from repo root with `godot` on PATH or `GODOT` set to the console binary):

```powershell
godot --headless --path . --script res://tests/smoke_test.gd
godot --headless --path . res://tests/runtime_smoke.tscn
godot --headless --path . res://tests/damage_control_scenario.tscn
godot --headless --path . res://tests/argus_battle_scenario.tscn
godot --headless --path . res://tests/carrier_battle_scenario.tscn
godot --headless --path . res://tests/gameplay_loop_scenario.tscn
```

## Suite coverage

- `tests/smoke_test.gd` — **674** formula/data checks (validation, ports/routing, module-footprint/opposite-resource routing avoidance + fallback, fuel/delta-v, live `evaluate_live` graph cases, online-vs-installed aggregation, stock-stat regression guard, structural combat, impact event/debris math, compartment derivation determinism/seeded-vs-void, breach-area scaling, exponential decay, equalization conservation, small-leak vs blowout classification, double-hull vacuum buffer, pressure-load cause/cascade cap, module integrity derivation/ratios, module OBB ray ordering/destroyed exclusion, tank vent to zero/dump burst, link rupture → blocked → reroute, structure-loss rupture, interior audit determinism/read-only rules/service-access/blocked-link coverage, work-order rule-table coverage/uniqueness/ack-key determinism+staleness/trial-copy plan purity, unified Change Preview section visibility/gauges/direction verdicts, additive `acknowledged_findings` normalization, layout tradeoff read-only snapshots/deltas/verdicts, marker-shape table coverage/palette tones, cheap link dispositions on hand-built graphs, trial-copy link-change evaluation purity/deltas, Change Preview interior link list, runtime-state never serialized/installed totals unchanged, binding-table collision/lookup audit, workspace state defaults/round-trip/filter consistency, cutaway plane/partition math, engagement-scale transform coverage (k=1 identity, every spatial constant, unscaled turn rates/geometry/ray ranges, `half_y` default, carrier thrust), bulk reroute trial-copy purity/summary equality, palette guardrail (210 tokens), visuals, dry dock, roster, preview, templates).
- `tests/runtime_smoke.gd` — **557** end-to-end checks (shipyard, save/load, Test Sortie routing, network links, tactical orders/formations/steering, structural severing/detachment, live systems cascade/mount slump/HUD/F3/telemetry/FX, pressure small-breach venting/vapor/blowout kick/shock/load cascade/bounded depth/telemetry/log/F3/replay determinism/victory, module reactor kill cascade, tank drain to engine fuel-offline, only-fuel-trunk rupture drift hulk, fuel-link reroute after rupture, HUD fuel readout, F3 module bars/tank readouts, wreck snapshot one-time vent FX, damage-control reroute/manual links/no-DC permanence, engines-out drift, replay + fx-on/off determinism, impact debris spawn/pause/TTL/caps/determinism, F3 reports, unified Change Preview rows/gauges, work-order apply/undo/ack/restore flows, acknowledgment save/load persistence, revision-cache invalidation, fleet/roster/deploy open-vs-acknowledged summaries, drag-to-relocate input path/threshold/cancel/deny, drag–guided commit parity, preview purity + zero pointer-move compile/audit/route counters, snap-signature cache hit/miss/invalidation, module+link undo/redo, ack staleness on moved modules, tint lifecycle, marker shapes/click-to-card/hover/empty-clear, view-triad faces/ring-roll/HERO reset, CAD nav + aliases, RMB+wheel/bracket depth, Q/E roll removal, layers strip/cutaway hide-vs-ghost picking/cache recompute, marker filter consistency, bulk reroute modal/cancel/apply/undo parity, workspace persistence round-trip and defaults, capital-scale battle resolution with base-times-scale stats/camera expectations, opening-camera viewport projection checks at 1v1/4v4/small, a real six-sensor missile flight to target, steering velocity-vs-direction arrow lengths, `DeployScreen` resolved-arena preview from both fleets, planar `half_y=0` clamp, and small-mode k=1 regression).
- `tests/damage_control_scenario.tscn` — **26** damage-control checks (shared-route drift, independent-route thrust preservation, feed-redundancy classification, ignition gating, vacuum venting, split/merge preservation, shared-trunk vs private-run isolation, alternate-route survival, reopen-versus-rupture, CO2 purge rules, reroute-respects-isolation, crew standardization timing with travel, shipyard stat/audit agreement, deterministic replay) plus seal/vent gating, forced vent stickiness, vacuum module offline/impassability, seal gas/transit blocking, seal→unseal restore, auto-vent gating + withheld-reason throttled feedback (crew pool, offline hatch, offline coordinator), no-RNG determinism, plus the windowed sandbox demo.
- `tests/gameplay_loop_scenario.tscn` — **6** headless checks for the thin Hold the Line loop: staging, timed wave pressure, wave log announcements, OBJECTIVE HELD on relief, command-link-loss defeat, and deterministic replay.
- `tests/argus_battle_scenario.tscn` — 4 headless capital-hull checks: a 2v2 Argus engagement stages, resolves inside the simulation cap, derives sealed compartments in battle, and replays byte-identically. Runs as part of `.\run.ps1 -Mode test`.
- `tests/carrier_battle_scenario.tscn` — **11** headless capital checks: stock carrier capital-scale staging (k=10, scaled extents/speed/range/camera, unscaled turn rate/hull), non-overlapping 1v1-4v4 spawn layouts, small-ship k=1 control staging, carrier sealed compartments, and byte-identical focus-fire replay. Runs as part of `.\run.ps1 -Mode test`.
- `tests/argus_gui_verification.gd/.tscn` — windowed harness for the Argus shipyard/battle/F3 view and squared-theme audit (requires the GUI executable; it refuses to run headless).
- `tests/argus_stock_builder.gd` — re-runnable generator for the two Argus stock designs.
- `tests/focus_fire_probe.gd` — headless scripted sustained Rail Cannon probe for steel/aluminum keels + single/double hull comparison + same-class stock 2v2 timing trials; reports combat telemetry, time-to-first-offline/cascade counts, time-to-first-decompression/explosive counts, pressure telemetry, module kills/fuel vent metrics, per-keel module/fuel probe reports, and fx counters.
- Windowed GUI harnesses (`Godot_v4.7.2-stable_win64.exe`): `workspace_gui_verification` (17 checks, 7 captures: view triad, CAD nav, layers strip, Leviathan cutaway peel, bulk modal, marker filters, reload persistence, orbit/cutaway frame times, zero-stylebox/rounded audit), `drag_gui_verification` (15 checks, 8 captures: drag ghost + cursor HUD, link-change preview, commit flash, marker shapes across pin/linked-bracket/ring, click-to-card, stress-tint lifecycle, Leviathan drag timing + frame time, zero-stylebox/rounded audit), `workorders_gui_verification` (19 checks, 5 captures: work-order cards per rule kind, per-fix preview, hover pulse on link+module, unified Change Preview gauges, apply/undo, acknowledge→save→reload→restore, Leviathan hover handler timing + frame time, zero-stylebox/rounded audit), `components_mode_gui_verification` (20 checks, 6 captures: exterior baseline, interior top view with hidden shell/ghosted externals/forced conduits, audit panel + 3D markers, Z roll and X/Y orbit, internal module picking, finding click-to-select, RELOCATE guided mode + self-free candidate, clearance/rigidity tradeoff panel, relocation commit/undo, REROUTE AUTO CONDUITS, exterior restore), `fuel_gui_verification` (5 checks, 5 captures: tank rupture fuel mist, reactor kill cascade, HUD fuel readout, F3 module bars/tank readouts, wreck vent handoff), `pressure_gui_verification` (5 checks, 4 captures: slow leak vapor plume, blowout plume + kick, F3 compartment fill/leak arrows/opening labels, battle log/telemetry lines), `systems_gui_verification` (5 checks, 3 captures: offline mount slump/HUD badge/grouped log, F3 offline-module + blocked-link coloring, damage-control reroute restore), `impact_gui_verification` (5 checks, 5 captures: breach, penetration exit spall, destroy burst, keel sever, ricochet + timing/fx report), `test_loop_gui_verification` (35 checks, 18 captures), `network_gui_verification` (11 checks, 8 captures), `drydock_gui_verification`, `shipbuilder_workflow_gui_verification`, plus earlier polish/fleet/legacy harnesses. Captures and reports are written under `.userdata/captures/`.

## Individual scenario and windowed harness commands

Replace `godot` below with the Godot 4.7.2 executable (use the `_console.exe` binary for headless runs; windowed GUI harnesses require the GUI executable and a display):

| Suite / harness | Command (`godot --path . <args>`) |
| --- | --- |
| Damage control (headless scenario) | `--headless res://tests/damage_control_scenario.tscn` |
| Damage control (windowed hangar sandbox) | `res://tests/damage_control_scenario.tscn` |
| Argus capital 2v2 battle (headless) | `--headless res://tests/argus_battle_scenario.tscn` |
| Argus shipyard/battle/F3 GUI verification | `res://tests/argus_gui_verification.tscn` |
| Carrier capital staging + focus fire (headless) | `--headless res://tests/carrier_battle_scenario.tscn` |
| Hold the Line loop (headless) | `--headless res://tests/gameplay_loop_scenario.tscn` |
| Seal & vent GUI verification | `res://tests/seal_vent_gui_verification.tscn` |
| Pennant stock design regeneration | `--headless --script res://tests/carrier_stock_builder.gd` |
| Argus stock designs regeneration | `--headless --script res://tests/argus_stock_builder.gd` |
| Focus-fire / balance probe (headless) | `--headless --script res://tests/focus_fire_probe.gd` |

Windowed harnesses write captures and reports under `.userdata/captures/`. Stock design generators rewrite `data/designs_stock.json` for their hull class only.
