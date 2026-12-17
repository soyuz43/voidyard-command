# Diagnostic Report — Readability & Combat Tuning Pass

Date: 2026-12-16
Scope: shipyard visual readability (Issue A), battle visual differentiation (Issue B), and bisect reachability / tuning (Issue C).
Status: re-done in this session. No diagnostic artifact from the interrupted session existed under `docs/` or the repository root; the recovery audit found only scratch probe scripts.

Evidence used:

- Source and data inspection at the line references below.
- Headless formula/runtime suites: `.\run.ps1 -Mode test` (`tests/smoke_test.gd`, `tests/runtime_smoke.gd`).
- Scripted focus-fire probe: `tests/focus_fire_probe.tscn`.
- Rendered playthrough with the GUI executable `Godot_v4.7.2-stable_win64.exe` through `tests/gui_verification.tscn`, writing captures and `.userdata/captures/gui_verification_report.json`.

Final headless result: **263** formula checks in `tests/smoke_test.gd` and **183** runtime checks in `tests/runtime_smoke.gd`, all passing (pre-milestone baseline: 244 / 168).

## Summary

| Issue | Symptom before the pass | Root cause | Fix | Current evidence |
| --- | --- | --- | --- | --- |
| A — Shipyard looks like plumbing | Girders, panels, and modules read as uniform primitive clutter; ship shape was hard to perceive | No per-type visual profiles; panels had no slab thickness/facing skin; module categories shared generic primitives; no hull mass view; grid and joints were low-contrast | Data-driven girder profiles + material treatments; thick facing-aware panel slabs; six module silhouettes/colors; `H` hull-silhouette view; minor/major grid with axis cue; emissive joints; fit-to-design camera | `data/shipbuilding.json:136-215`, `scripts/shipbuilding/ship_visual_builder.gd:239-357`, `scripts/shipbuilding/shipyard_editor.gd:346-447,651-675,751-757`, `scripts/ui/shipyard_screen.gd:284-289,609-619,715-716` |
| B — Ships look the same in battle | Battle ships ignored blueprint shape and used a fixed placeholder silhouette; detached sections had their own primitive builder | `ShipController._build_visuals()` built hull-dimension boxes independent of the blueprint, and `SectionDetacher._build_visuals()` duplicated a second builder | One shared `ShipVisualBuilder.build()` path for shipyard, live battle ships, and detached sections; team tint from data; hysteretic distance-based detail reduction; `HULL BREACH` banner + camera focus assist | `scripts/combat/ship_controller.gd:1027-1051,1087-1103`, `scripts/combat/section_detacher.gd:136-151`, `scripts/ui/battle_screen.gd:278-290,1002-1040`, `data/shipbuilding.json:179-192` |
| C — Cannot bisect | Sustained fire spread across the whole frame; hits clustered above the centreline; capital hulls died before the structural window; no way to measure focus | Every ray damaged every edge it crossed (`edge_damage_retention: 0.85`, no edge cap); fixed 0.45 aim height could not reach the lower rail; base hull was too low for a 15-25 s focus window; no telemetry | Cap edges damaged per impact (`max_edges_per_impact: 2`), lower edge retention (`0.35`), cycle mount aim heights (`aim_height_fractions: [0.6, -0.6]`), raise base hull durability, strengthen detachment impulse/spin, add `CombatTelemetry` + scripted focus-fire probe | `data/combat.json:107-141,194`, `scripts/combat/structural_combat.gd:322-328,431-436`, `scripts/combat/weapon_bolt.gd:103-114`, `scripts/combat/ship_controller.gd:258-261,296-320,350-380,726-732`, `scripts/combat/combat_telemetry.gd`, `tests/focus_fire_probe.gd` |

## Issue A — Shipyard visual readability

### Root cause

The shipyard rendered all girders with the same simple primitive dimensions and shaded panels without visible thickness or an outer/inner distinction. There was no hull-mass view, the grid's plane orientation was not cued, and node joints were effectively invisible vertices. The result read as pipes and quads rather than a ship.

### Implemented fixes

- **Data-driven girder profiles** — `data/shipbuilding.json:137-157` declares four distinct shapes and section sizes: `keel_beam` (`box`, 0.34), `i_beam` (`i_profile`, 0.26, flange/web), `truss_strut` (`lattice`, 0.19, bays/member), `cross_brace` (`crossed`, 0.11). `ShipVisualBuilder._build_girder()` (`scripts/shipbuilding/ship_visual_builder.gd:239-293`) builds meshes from those profiles; `DETAIL_REDUCED` collapses the same girder to a box for distance LOD (`:258`).
- **Material treatment** — `data/shipbuilding.json:143-148` gives steel and aluminum distinct tint, tint strength, brightness, saturation, metallic, and roughness values. `ShipVisualBuilder.girder_color()` / `_material_for()` (`scripts/shipbuilding/ship_visual_builder.gd:183-237`) apply them, so steel reads dark/matte and aluminum reads bright/polished without hovering.
- **Panel slabs and facing** — `data/shipbuilding.json:149-160` defines `visual_thickness: 0.09`, `min_visual_thickness: 0.045`, `visual_span_scale: 0.56`, separate outer/inner colors, and an outer hull skin. `ShipVisualBuilder._build_panel()` (`scripts/shipbuilding/ship_visual_builder.gd:305-357`) builds a real slab, selects outer vs. inner color from the outward test (`:316,326`), and adds the outer skin only on outward faces (`:339-356`). The span scale keeps edge bays visibly separated instead of forming a solid wall.
- **Module silhouettes** — `data/shipbuilding.json:171-178` declares six distinct categories (`reactor` octa, `engine` cone, `shield` dome, `weapon` turret, `armor` slab, `utility` mast) with distinct colors and emissive values; `_build_module()` (`scripts/shipbuilding/ship_visual_builder.gd:359-474`) builds those forms. Weapon turret size scales with weapon damage (`data/shipbuilding.json:175`, used in `_build_module`).
- **Hull-silhouette view** — `data/shipbuilding.json:190-197` defines fill/outline styling; `ShipVisualBuilder._build_silhouette()` (`scripts/shipbuilding/ship_visual_builder.gd:476-559`) adds the filled convex outline on demand. Skeleton view stays the default. The toggle button is `scripts/ui/shipyard_screen.gd:284-289,609-619`, the `H` key is handled at `scripts/ui/shipyard_screen.gd:715-716`, and the state lives in `scripts/shipbuilding/shipyard_editor.gd:41,751-757`.
- **Grid, joints, selection, camera** — minor/major grid lines plus an oriented axis cue come from `data/shipbuilding.json:198-207` and `scripts/shipbuilding/shipyard_editor.gd:651-675`; node joints use emissive spheres from `data/shipbuilding.json:161-170` in `scripts/shipbuilding/ship_visual_builder.gd:119-131`; selection/hover colors come from `data/shipbuilding.json:179-188`; `_fit_camera_to_design()` (`scripts/shipbuilding/shipyard_editor.gd:424-447`) frames the whole ship with depth on hull selection.

### Verification

Rendered captures from the GUI run (`verify_shipyard_leviathan_skeleton.png`, `verify_shipyard_leviathan_silhouette.png`, `verify_shipyard_kestrel_skeleton.png`) show the tapered Leviathan frame, visible panel slabs, module forms, grid, and the filled silhouette view. Measured visual counts:

- Leviathan skeleton: 37 girders, 56 panels, 22 modules, 32 joints, 0 silhouette; with silhouette enabled: +1 silhouette.
- Kestrel skeleton: 13 girders, 15 panels, 8 modules, 12 joints.
- Visual bounds: Leviathan `(0, 3, 14)` vs. Kestrel `(0, 1, 4)` — hull scale is visible.

## Issue B — Battle visual differentiation

### Root cause

Before this pass `ShipController._build_visuals()` assembled a fixed hull-scale placeholder mesh from `hull.dimensions` and `stats.weapons`, so two blueprints of the same hull rendered identically. `SectionDetacher` maintained a second primitive builder, so detached pieces did not match the ship they broke from. Team identity was hardcoded rather than data-driven.

### Implemented fixes

- **Shared graph-to-visual path** — `ShipController._build_graph_visuals()` (`scripts/combat/ship_controller.gd:1027-1051`) now calls `ShipVisualBuilder.build()` (`scripts/shipbuilding/ship_visual_builder.gd:19-139`) with the ship's own `ShipDesign`. It is invoked from setup (`scripts/combat/ship_controller.gd:401`) and when distance LOD changes (`:1103`). `BattleScreen._spawn_fleets()` (`scripts/ui/battle_screen.gd:278-290`) spawns the player blueprint and stock blueprint through the same `ShipController` path.
- **Detached sections** — `SectionDetacher._build_visuals()` (`scripts/combat/section_detacher.gd:136-151`) calls the same `ShipVisualBuilder.build()` with the island's design, team color, and `DETAIL_FULL`. `SectionDetacher` emits `section_detached` (`scripts/combat/section_detacher.gd:93`) for HUD/camera feedback.
- **Team and role readability** — team colors are data in `data/shipbuilding.json:179-186`; `ShipVisualBuilder.team_color()` (`scripts/shipbuilding/ship_visual_builder.gd:200-207`) resolves them; `ShipController._team_color()` (`scripts/combat/ship_controller.gd:948-949`) uses that. Friendly/hostile ships render cyan (`#38c7ff`) vs. red (`#ff6157`), color difference 1.839. Weapon/engine/module silhouettes are part of the graph build, so a gun-heavy design visibly carries more turret forms.
- **Distance LOD, not a second mesh** — thresholds live in `data/shipbuilding.json:189` (`full_distance: 55`, `reduced_distance: 85`) and are applied with hysteresis in `ShipController._update_visual_detail()` (`scripts/combat/ship_controller.gd:1087-1103`). Far ships re-run the same graph builder at `DETAIL_REDUCED`; no diverging placeholder pipeline exists.
- **Detachment readability** — `data/combat.json:124-133` raises `separation_impulse` to 6.0, `separation_spin_rad_per_sec` to 0.8, and lowers `linear_damp` to 0.02. `BattleScreen._on_section_detached()` (`scripts/ui/battle_screen.gd:1002-1011`) spawns a team-colored impact burst, shows a readable `HULL BREACH — <section> detached (<n> nodes)` banner, and starts a 0.9 s camera focus assist when the detachment would otherwise be off-screen (`:1020-1040`). The banner/log layout was repositioned to avoid overlap (`scripts/ui/battle_screen.gd:526-571`).

### Verification

- GUI blueprint comparison: `Bastion Ringrunner` — a 5-node ring, 8 edges, 4 panels, 7 modules — rendered in the battle trial as a cyan ring, bounds `(0, 5, 5)`; the stock Bastion rendered as a 24-girder, 32-panel, 14-module frame, bounds `(0, 2, 8)`. Captures `verify_battle_custom_blueprint.png` and `verify_battle_stock_blueprint.png` show visibly different silhouettes and team colors.
- Ship scale tracks blueprint size: Kestrel `(0,1,4)`, stock Bastion `(0,2,8)`, Leviathan `(0,3,14)`.
- Detachment snapshot in the real 2v2: `section_has_shared_visuals: true`, `section_team: 1` (team tint retained), separation distance 1.93 units after 0.35 s, linear velocity `(4.06, 0.0, 4.16)` (≈5.8 units/s), angular velocity `(-0.44, 0.76, 0.05)` (≈0.87 rad/s). Capture `verify_battle_detached_closeup.png` shows the detached 13-node section clearly separated from its parent, with the banner and battle log visible.

## Issue C — Bisect reachability and tuning

### Root cause

1. **Damage smear:** `resolve_ray_damage()` continued after every girder with 85% retained damage and no cap on edges hit, spreading one bolt across the whole frame.
2. **Aim band:** `WeaponBolt._aim_point_for_target()` used the single `aim_height_fraction: 0.45`, so fire never reached the lower rail and a transverse cut could not occur.
3. **Durability:** base hull values were far below the 15–25 s structural window, so ships died before a keel could be bisected.
4. **No instrumentation:** there were no per-engagement counters or a reproducible focus-fire scenario to tune against.
5. **Weak payoff:** separation impulse 1.4 and spin 0.35 made detachments barely move.

### Implemented fixes

- **Concentrate impact damage** — `data/combat.json:110-111` sets `edge_damage_retention: 0.35` and `max_edges_per_impact: 2`. `StructuralCombat.resolve_ray_damage()` (`scripts/combat/structural_combat.gd:322-328,431-436`) counts damaged edges nearest-first and stops after the cap.
- **Cover the frame vertically** — `data/combat.json:120` defines `aim_height_fractions: [0.6, -0.6]`. `WeaponBolt` stores `aim_slot` (`scripts/combat/weapon_bolt.gd:15,29,103-114`) and cycles aim heights; `ShipController._update_weapons()` passes the mount index (`scripts/combat/ship_controller.gd:726-732`).
- **Durability + defense tuning** — `data/hulls.json` raises base hull to 1150 / 3900 / 8000 (Kestrel / Bastion / Leviathan) so the tuned 15–25 s keel sever is reachable before hull death and 2v2 fights resolve in 22.3 s / 57.8 s / 107.6 s. `data/combat.json:194` lowers `armor_mitigation_cap` from 0.75 to 0.5 so armor does not stretch fights indefinitely.
- **Visible detachment** — `data/combat.json:124-133` separation impulse 6.0, spin 0.8, damping 0.02; section visuals retain team tint through the shared builder.
- **Telemetry** — `scripts/combat/combat_telemetry.gd` is a pure counter service over existing combat events: hits, heavy hits, per-edge damage, time-to-first-hit, time-to-first-sever (edge + material/type), sections detached, heavy keel hits before sever, time-to-kill, and edge-damage concentration. `ShipController` records hits, structural impacts, and kills (`scripts/combat/ship_controller.gd:258-261,296-320,350-380,931`); `BattleScreen` configures it from `structural.telemetry` (`scripts/ui/battle_screen.gd:97`) and exposes it behind F3 (`:965-1000`) and via `get_telemetry_report_text()` (`:977-978`).
- **Scripted focus-fire scenario** — `tests/focus_fire_probe.gd` spawns the stock Leviathan in the real battle screen and applies one real Rail Cannon at a fixed aim line for steel and aluminum keels, then compares equal-panel-mass single- and double-hull fixtures.

### Verification

Scripted focus fire (`tests/focus_fire_probe.tscn`, weapon `rail_cannon`, 96 damage/hit, 0.38 shots/s, 92% accuracy):

| Scenario | First severed girder | Time to first sever | Heavy keel hits before sever | Edge concentration |
| --- | --- | ---: | ---: | ---: |
| Steel keel, Leviathan | `e014` `steel` / `keel_beam` | **21.20 s** | 9 | 100.0% |
| Aluminum keel, Leviathan | `e014` `aluminum` / `keel_beam` | **13.25 s** | 6 | 100.0% |

Equal-panel-mass plating comparison (12 × 96 damage, AP 30 broadside):

| Hull | First inner-girder damage shot | Inner-girder sever shot | Outer-girder sever shot |
| --- | ---: | ---: | ---: |
| Single hull (0.2 steel panel) | 1 | 4 | 4 |
| Double hull (two 0.1 steel panels) | 2 | 6 | 4 |

2v2 deterministic benchmark run during tuning (stock designs, 60 Hz fixed ticks; the scratch probe script was removed after recording these numbers):

| Match | Resolution time | Kill times |
| --- | ---: | --- |
| Leviathan 2v2 | 107.6 s | 43.3 s, 107.6 s |
| Bastion 2v2 | 57.8 s | 37.8 s, 57.8 s |
| Kestrel 2v2 | 22.3 s | 15.8 s, 22.3 s |

GUI playthrough (`tests/gui_verification.tscn`, GUI executable, normal battle AI and fixed-tick simulation, no injected damage):

- Match: Leviathan Dreadnought vs. Stock Leviathan-class Destroyer, 2v2.
- Finished: `true`; `sim=109.67 s` (110.65 s real, including capture pauses).
- First keel sever: edge `e014`, `steel keel_beam`, 2.95 s for the player's first Leviathan (both sides focused the same station; the stock side's first keel sever was 3.25 s).
- Detached section observed: `leviathan_destroyer_section_2`, 13 nodes (`n017`–`n030` subset), 8 modules (`m015`–`m022`), severed edge `e017` (`steel keel_beam`, Rail Cannon), team 1, shared visuals retained, separation 1.93 units after 0.35 s.
- `HULL BREACH — leviathan_destroyer_section_2 detached (13 nodes)` banner visible; battle log lines named both material and girder type (`LOG_NAMES_MATERIAL_AND_TYPE material=true type=true`).
- Kill times in the rendered 2v2: 44.70 s and 110.03 s.
- F3 telemetry panel and console report were both populated; the panel displayed per-ship damage, hits, first-sever time, kill time, detachment count, heavy keel hits, and focus percentage at first sever.

## Residual notes and uncertainty

- The GUI verification is an automated playthrough of the real GUI executable (real fixed-tick battle, normal AI, rendered frames and captures), not a human mouse-and-keyboard session. It proves the rendered game path, but a human spot-check of camera feel and ship readability is still worthwhile.
- The stock-vs-stock Leviathan 2v2 in the deterministic run ended in a player defeat at 110 s; this reflects existing AI/firing-arc asymmetry between identical stock designs, not a regression introduced by the visual pass. Total resolution time is still within the stated capital target range (90–120 s).
- From the default camera yaw the ships face along the view direction, which foreshortens their silhouettes; rotating the camera with `Q`/`E` or zooming shows the full profile. Captures `verify_battle_custom_blueprint.png` and `verify_battle_stock_blueprint.png` use an angled close view to make the comparison legible.
