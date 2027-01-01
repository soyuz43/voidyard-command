# Controls

### Shipyard

Shipyard bindings live in `data/shipyard_bindings.json` (`ShipyardBindings`) and are validated for collisions by formula and runtime smoke tests.

| Input | Action |
| --- | --- |
| `1`–`7` | Select / Place Node / Draw Edge / Plate Edge / Mount Module / Link Ports / Delete tool |
| `Delete` / `Backspace` (Select) | Delete selected part (core joint protected) |
| MMB drag | Orbit camera (primary CAD scheme) |
| Shift + MMB drag | Pan camera |
| Wheel | Zoom (RMB + wheel while a placement tool is active steps placement depth instead) |
| RMB drag | Alternate orbit (retained) |
| Shift + drag / Alt + left drag | Pan aliases (also honor Shift/Alt with MMB/RMB) |
| View triad face click (`TOP` / `SIDE` / `FRONT`) | Existing orthographic camera presets |
| View triad ring drag | Roll camera around its look axis (data-driven sensitivity; `Q`/`E` roll removed) |
| View triad double-click | HERO perspective preset with zero roll |
| `I` / `BUILD` `COMPONENTS` tabs | Switch workspace tabs (`BUILD` exterior vs `COMPONENTS` interior audit/work orders/layers) |
| Layers strip controls | Shell (Solid / Ghost / Cutaway / Hidden), Silhouette, Modules, Conduits, Ports, Markers + rule filters, Stress, Grid, Dock |
| Shell = Cutaway + axis/depth | X/Y/Z axis selector and 0–1 depth slider; part-granularity hide/ghost beyond the plane (view-only) |
| Drag an internal module (COMPONENTS + Select), or `RELOCATE` (module selected) | Move an existing module to a compatible mounting port; snap ghost + cursor HUD + link-change preview + stress tint; release on valid port commits one undoable step (Esc / invalid release cancels) |
| `REROUTE AUTO CONDUITS` (COMPONENTS panel) | Opens a pre-apply summary modal (one trial copy): rerouted links, still-cross-module count, mass/cost deltas, affected-link list; Apply commits one undoable step, Cancel leaves the blueprint untouched |
| RMB + wheel (placement active), or `[` `]` | Step placement depth axis |
| `F` | Fit camera |
| `H` / `D` / `N` / `P` | Layer hotkeys: Silhouette / Dock / Conduits / Ports |
| `F3` | Debug overlay |
| `E` | Pointer explode toggle (retained; no camera roll) |
| `HERO` `TOP` `SIDE` `FRONT` | Toolbar camera presets |
| `Ctrl+Z` / `Ctrl+Shift+Z` / `Ctrl+Y` | Undo / redo |
| `Ctrl+F` / `Ctrl+D` / `Ctrl+Shift+D` / `Ctrl+S` | Search catalog / duplicate selected part or design / duplicate design / save design |
| `F2` | Rename design |
| `Esc` | Cancel active tool/drag or dirty prompt |

Selecting a part exposes a selection bar with context actions (`ADD GIRDER`, `MOUNT`, `PLATE EDGE`, `EXTEND`, `LINK PORTS`, `DUPLICATE`, `DELETE`). Live placement preview shows six stat deltas; the parts tray filters by search/category and reports match counts.

### Battle

| Input | Action |
| --- | --- |
| Left click / Shift+click / drag | Select / toggle ship / box-select |
| `Ctrl+A` | Select all living friendly ships |
| Right click ground (`RMB` click) | Move in formation on the reference plane `y = 0` (commits on release; planar click behavior unchanged) |
| Right click enemy (`RMB` on enemy) | Attack — commits immediately on press and never enters altitude drag |
| `Ctrl` + right click ground | Attack-move (`y = 0` on click; also supports vertical drag to altitude attack-move and Shift queue) |
| `Shift` + right click | Queue order instead of preempting (works for ground moves, altitude drags, and enemy attacks; Shift at press or release both queue) |
| `RMB` press-hold + vertical drag | **Altitude order**: dragging past `orders.altitude_drag_threshold_px` (default **24 px**) in an arena with `half_y > 0` enters altitude mode. Shows a vertical guide from the ground point, a concentric altitude disc at target `y`, a 3D `Label3D` numeric `Y = ... m` readout, and a HUD altitude readout. Dragging up increases `+y` and mirrors live `y` into the command card `ALTITUDE` field; release commits the 3D destination clamped to `±half_y` (the field retains that last altitude). `Esc` cancels the gesture (no order committed, selection preserved, matching RMB release swallowed). |
| Command card `ALTITUDE` field + `MOVE Y` / Enter | Accessible altitude path: `SpinBox` range `±half_y` with data step `orders.altitude_field_step` (scaled by k). Presses `MOVE Y` or `Enter` to issue a Move (or armed Attack-Move) order to the last ground-order X/Z (or fleet centroid X/Z) at the field `y`; Shift-click queues. |
| Command card `GUARD` / `HOLD` (`G` / `H`) | Guard / hold at current 3D position (preserves current altitude `y` clamped to `±half_y`); API `issue_guard(point)` / `issue_hold_position(append, point)` also accept explicit 3D `point` |
| `C` | Show/hide command card (state persisted) |
| `G` / `H` / `X` / `Backspace` | Guard / Hold / Stop / cancel last queued order |
| `1`–`5` | ROE: Aggressive / Defensive / Stand Ground / Hold Fire / Return Fire |
| `P` / `F3` / `Esc` | Pause / debug + telemetry overlay (3D vectors, waypoint drop-lines, altitude discs, formation markers, `y` readouts when `half_y > 0`) / clear selection (or cancel active altitude gesture) |
| Command card `SEAL`/`UNSEAL` (toggle) | Seal the selected ship's at-risk compartment bulkheads, or reopen them when already sealed (restores gas exchange and crew/DC transit; logs each step) |
| Command card `VENT` (hold-to-confirm) | Emergency vent the selected ship's at-risk compartment to vacuum through an online `vent_hatch` (irreversible; logs the vent and pressure drop) |
| WASD or arrows | Pan camera on the reference plane |
| `Q` / `E` | Camera yaw (unchanged) |
| `R` / `F` | Camera pitch angle **up** (`R`, toward `camera.pitch_max_deg`) / **down** (`F`, toward `camera.pitch_min_deg`), rate `camera.pitch_key_speed_deg` (60°/s) |
| Wheel | Zoom (`min_distance`–`max_distance`, unchanged) |
| MMB drag | Pan camera (unchanged; drag relative to yaw on the horizontal plane) |
| `Alt` + MMB drag | **Orbit camera yaw + pitch**: yaw rotates around the target; pitch changes by `-relative.y * camera.orbit_sensitivity` and clamps to `camera.pitch_min_deg`–`pitch_max_deg` (default **5°–85°**) |

Command card supports header drag, edge/corner resize, collapse (`-`/`+`), reset, and `C` hide/show; its body scrolls when the added altitude row exceeds the panel height.

### Battle Binding Audit (3D Battlespace I)

Audited against `scripts/ui/battle_screen.gd`, `scripts/combat/rts_camera.gd`, `data/shipyard_bindings.json`, `project.godot` (which has **no `[input]` section**), and Godot's built-in `InputMap` defaults. Programmatic audit checks run in both `tests/runtime_smoke.gd` (via `tests/battle3d_runtime_checks.gd`) and `tests/battle3d_gui_verification.gd` and pass with **0 conflicts**.

**Pitch keys `R` / `F` audit:**
- `R` has **no binding anywhere** in `scripts/` or `data/` prior to this milestone and no `InputMap` binding.
- `F` in battle was **unbound**. Shipyard `F` (fit camera) lives in `data/shipyard_bindings.json` / `binding_table.gd` and is handled only by the Shipyard screen's input handlers; Shipyard and Battle screens never coexist in the input tree (`Main._set_screen` frees the previous screen before/while adding the next). In battle `F` now decreases camera pitch.
- Godot's built-in `ui_filedialog_find` InputMap action binds `Ctrl+F`, scoped to `FileDialog` UI. It is a modifier chord, not bare `F`, and camera pitch explicitly requires `not Input.is_key_pressed(KEY_CTRL)` (and ignores keys while a `LineEdit` such as the altitude `SpinBox` editor has focus). Bare `R` / `F` have **0** unmodified `InputMap` conflicts.

**Mouse / modifier / cancel collision audit:**

| Combination | Outcome | Collision check |
| --- | --- | --- |
| RMB press on enemy (Shift/Ctrl optional) | `Attack` on that enemy immediately on press; Shift queues attack; no gesture state created | Cannot enter altitude mode or ground move even if cursor drags vertically afterwards |
| RMB ground click (vertical motion `< 24 px`) | Planar ground Move (or Attack-Move if Ctrl pressed / ATK-MOVE armed) on release | No order on press, exactly one order on release, matches legacy planar click destination |
| RMB ground press-hold + vertical drag `>= 24 px` (`half_y > 0`) | Enters altitude mode; vertical guide + disc + `Y` readout; release commits 3D destination clamped to `±half_y` | Only RMB tracks `_rmb_pending`; LMB box-select and MMB pan/orbit do not share state |
| `Esc` during altitude drag | Cancels gesture: hides guide/readouts, issues **no** order, preserves selection, marks release swallowed until RMB release | Esc's clear-selection hotkey runs only when no RMB/altitude gesture is active |
| `Esc` when no gesture active | Clears selection (or opens no prompt), unchanged | Original behavior preserved and covered by test |
| `Ctrl+RMB` click vs drag | Click = planar `attack_move` (`y=0`); drag = altitude `attack_move` (`y != 0`, clamped) | Shares one press flag `_rmb_attack_move` captured at press; Alt+MMB never touches RMB state |
| `Shift+RMB` click or drag | Appends order (`append=true`, queue grows, active order not preempted); Shift at release also queues | Queue semantics preserved for both planar and 3D orders |
| `MMB` drag vs `Alt+MMB` drag | `MMB` sets `_pan_dragging` only; `Alt+MMB` sets `_orbit_dragging` only; both clear on MMB release | Mutually exclusive booleans verified in tests |
| `R`/`F` while typing in command card `SpinBox` | SpinBox `LineEdit` has focus -> camera `R`/`F` skipped and battle letter/number hotkeys skipped | `_is_text_input_focused()` and `gui_get_focus_owner() is LineEdit` guards |

Small-mode arenas keep `half_y = 0` (planar slab), so altitude drag is a no-op there (RMB click remains a pure planar move). Capital arenas resolve `half_y = 1000 m` so altitude orders, vertical guide, and command-card `ALTITUDE` field work out of the box.

### Navigation / Library / Roster

| Input / control | Action |
| --- | --- |
| `Esc` / `< BACK` / `< MENU` | Backtrack or dirty Save/Discard/Cancel prompt |
| `Ctrl+S` / `Ctrl+D` / `F2` / `Delete` | Save / duplicate / rename / delete active design or fleet |
| `Compare` | 2–3 design side-by-side stats; green better than first selection |
| `TEST SORTIE` | Pick a design and stock enemy for 1v1 battle |
