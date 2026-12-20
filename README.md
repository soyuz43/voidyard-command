# Voidyard Command

An early Godot 4.7 prototype for a 3D space RTS inspired by the tactical layer of Empire at War, with a data-driven modular shipbuilding system at its center. All hulls, factions, names, and placeholder visuals are original so the project does not depend on Star Wars intellectual property.

## Try It

The included launcher uses the exact Godot 4.7.2 executables on this machine, with a `godot` on PATH fallback:

- `.\run.ps1` and `.\run.ps1 -Mode editor` use the GUI executable `E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe`.
- `.\run.ps1 -Mode test` uses the console executable `E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe` headlessly.

```powershell
.\run.ps1
.\run.ps1 -Mode editor
.\run.ps1 -Mode test
```

You can also launch Godot directly:

```powershell
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64.exe" --path "C:\Users\thisi\workspace\personal\Godot_Projects\emp-at-war-ripoff"
```

Or open `project.godot` in the Godot editor and press F5.

## Current Vertical Slice

- **Skeleton shipyard:** A freeform girder-graph builder with three hull classes (Kestrel corvette, Bastion frigate, Leviathan destroyer). Hulls map their legacy 8/14/22-slot budgets to graph node, edge, module, mass, and cost limits. Nodes and girders snap to a 3D grid on an XY build plane with Z depth stepping. Girders, panel slabs, modules, node joints, the editor grid, and an optional hull-silhouette view render from data through the shared `ShipVisualBuilder` (primitive-based, with no mesh lofting). The shipyard opens in a fitted 3/4 perspective hero shot with an orbit camera and a persistent orbital dry dock: one fixed rig for every hull class (keel spine rail, side gantry rails, end arches, station core and pylons) with adaptive cradles, clamp arms, and end braces that slide along the rails to hold the ship, under a lit planet, starfield, atmosphere rim, sun key light, and cool fill.
- **Girders, materials, and plating:** Four meter-dimensioned girder types (`keel_beam`, `i_beam`, `truss_strut`, `cross_brace`) and available steel/aluminum panel materials are data-driven. Titanium and composite rows are reserved in data but hidden from the UI. Panels attach to edge faces, add hull mass and armor, and derive facing normals that feed the combat defense arcs. Outer and inner rings plate independently, making single-hull and double-hull layouts constructible with different mass and facing armor.
- **Realistic catalog, modules, and graph stats:** Thirty-one data-driven modules cover reactors, engines, fuel tanks, shields, weapons, armor, crew quarters, a command bridge, utilities, hardpoints, and power/fuel conduit fallbacks. With four girder types and two buildable panel materials, the catalog holds 37 buildable parts (39 total including two reserved panel materials). Every authored part carries explicit `dimensions` in meters, and its footprint in grid cells is `ceil(dimensions / grid_unit)`. `ShipCalculator.calculate_design()` remains the single source of truth for mass, thrust, speed, turn rate, power, crew, shields, armor, DPS, range, accuracy, cost, build time, fuel, connectivity, and delta-v.
- **Ports, compatibility, and resource networks:** Parts declare typed mounting and resource ports (`structural`, `power_out`, `power_in`, `fuel_out`, `fuel_in`, `weapon_mount`, `sensor_mount`). `PlacementRuleEngine` enforces grid snap, port-type match and facing, port occupancy and stacking, AABB overlap, hull envelope, hull budgets, and core connectivity, returning structured rejections such as `PORT_TYPE_MISMATCH`. Adjacent compatible resource ports auto-connect; non-adjacent consumers auto-route deterministic A* conduit links through girder/panel interiors (32 m range), with manual `Link Ports` links and `power_conduit`/`fuel_line` catalog fallbacks. Connectivity validation surfaces unconnected consumers, unloaded suppliers, and blocked paths; power conduits render yellow, fuel conduits orange. Fuel is a design-time tonne resource feeding rocket-equation delta-v; there is no combat fuel consumption.
- **Structural solver and validation:** A deterministic core-rooted truss solver computes per-edge axial load, bending moment, stress ratio, and safe/marginal/overstressed classification. Overstressed girders, net torque from off-axis thrust, and mass imbalance are actionable warnings; disconnected structure, power deficit, missing engines, crew overflow, and hull budget excesses block launch.
- **Structural combat:** Weapon impacts ray-cast the live girder graph nearest-first through panel and edge oriented boxes. AP vs. AC penetration, breached panels, spaced-armor gaps, overstress-reduced and fatigue-reduced edge integrity, deterministic severing, BFS island detection, and `SectionDetacher`-spawned rigid-body detached sections turn the ship graph into destructible structure. `resolve_ray_damage()` also returns a pure `impact_events` stream (`panel_stopped` / `panel_penetrated` / `panel_breached` / `panel_destroyed` / `edge_hit` / `edge_severed`) for visual/FX consumers; `DefenseComponent` emits matching `shield_hit` / `armor_deflect` events. Detached sections drift, spin, lose all subsystem and command authority, and are logged with the failed girder's material and type.
- **Design library and persistence:** Named designs are first-class records in `user://designs.json` (schema v3), each holding a stable ID, name, hull class, nested v4 blueprint (including resource links), tags, notes, favorite flag, and timestamps. Designs are not tied to hull slots: multiple named designs can share a hull class. Stock designs are read-only data (`data/designs_stock.json`) that open in a preview and require **Duplicate to edit**. On first load, `RosterStore` migrates the legacy per-hull v2 file `user://shipyard_designs.json` into v3 records without modifying the original file.
- **Fleet roster and deployment:** Fleets in `user://fleets.json` (schema v1) reference design IDs in ordered slots and carry a data-driven `slot_count` (2, 3, or 4). The fleet editor validates empty slots, dangling references, blocking design errors, and non-blocking warnings; summaries reuse `ShipCalculator`. Cost is displayed and summed but **not enforced** (there is no economy yet). Arena spawn layouts in `data/arenas.json` drive 2v2, 3v3, and 4v4 deployment. The deploy screen matches fleets by slot count, spawns the exact roster designs, and attributes post-battle losses by design name.
- **Battle deployment:** A fleet-built battle on a 3D tactical plane with a fixed 60 Hz simulation, deterministic hit rolls, N-ship victory/defeat detection, and post-battle loss attribution. The battle scene loads graph-built ships through the same `ShipCalculator.calculate_design()` pipeline and renders them through the same `ShipVisualBuilder` graph-to-visual path as the shipyard, with team colors, blueprint-driven silhouettes, scale, and distance-based detail reduction.
- **Test Sortie iteration loop:** A 1v1 Test Sortie entry point reuses the existing `BattleScreen` spawn, AI, victory, and post-battle pipeline through a dedicated `test_sortie: true` config and `mode_size: 1`; no combat mode was forked. Launch from the shipyard with the current design pre-selected, from a design-library card, or from the main menu. Enemies are stock Kestrel, Bastion, and Leviathan designs plus a passive Dummy Target. The result overlay reuses the existing summary/log with Try Again, Edit Design, Battle Log, and Return to Menu actions; the last tested matchup persists in `session.json`.
- **Placement preview and tactile feedback:** While a placement candidate is live, the shipyard computes read-only current-versus-hypothetical deltas for mass, cost, power margin, delta-v, DPS, and crew through the existing `BlueprintCompiler`/`ShipCalculator` path, with compare-style green/red coloring and a power-warning threshold highlight. Committed placements and auto-routed connections use procedural `AudioStreamGenerator` cues on a dedicated `UI` bus plus restrained 0.16 s per-part emissive flashes. Hover, reject, validation-error, and validation-clear cues are distinct and rate-limited; mute and UI-bus volume persist in session state.
- **Starter templates:** New Design opens a Start From modal with Class Skeleton (default), Stock Ship, Your Design, and Empty options. Class Skeleton calls `HullTemplateGenerator` with no stock modules, stock/user options reuse the existing duplication path, and Empty preserves the core-only blueprint path.
- **Navigation, Quick Battle, Test Sortie, and session memory:** The main menu routes to Shipyard, Design Library, Fleet Roster, Deploy, Quick Battle, Test Sortie, and Quit, and exposes persisted build-SFX mute and UI-bus volume controls. Quick Battle launches a data-driven stock-fleet matchup. The last-used design, player fleet, enemy fleet, last Test Sortie matchup, build-sound settings, and battle command-card state are persisted in `user://session.json`.
- **Fire control:** Every hardpoint mount has a data-driven firing arc (yaw and pitch gimbal limits), traversal rate, range and line-of-sight gates, and a per-mount FSM: `Idle -> Acquiring -> Tracking -> Firing -> Cooldown`. Fixed-forward mounts require ship facing; turreted mounts visibly traverse to track targets instead of snapping.
- **Directional defense:** Shields are split into fore/starboard/aft/port arcs with independent capacity, regeneration delay, and recharge. Armor is applied per facing, with shield/armor penetration and deflection hooks in the damage pipeline.
- **Formations:** Line, wedge, and diamond templates with anchor movement, heading-rotated slot offsets, hull-footprint-sized spacing, template cohesion, alignment, arrival behavior, and attack-move holding while members are engaged.
- **Rules of engagement:** Aggressive, Defensive, Stand Ground, Hold Fire, and Return Fire, each with data-driven acquisition range, scan contexts, pursuit flags/leashes, and weapon-release rules. Return Fire latches retaliation only after taking damage.
- **Command queue:** Move, attack, attack-move, guard, hold position, and stop orders with preemption, shift-queueing, last-order cancellation, waypoint markers, and a floating command card. Attack-move scans within acquisition range, engages visible threats per ROE, then resumes to its destination even when a threat is line-of-sight blocked. The command card can be dragged, resized, collapsed, hidden with `C`, reset, and restored from session state.
- **Steering:** Seek, arrive, separation, cohesion, alignment, obstacle avoidance, hard obstacle resolution, obstacle-projected destinations, and unit-unit separation keep ships from stacking or clipping.
- **RTS controls:** Click selection, Shift-click selection, drag-box selection, Ctrl+A select all, ground move, enemy attack, attack-move, shift-queued orders, ROE hotkeys, guard/hold/stop, cancel last, tactical camera, pause, and a live debug overlay.
- **Combat visual feedback:** Graph-derived ship visuals with traversing mount pivots, directional shield impact flashes, shield/hull bars, selection rings, move markers, projectiles, explosions, live waypoint lines, detachment banners and camera focus assist, and the F3 tactical/structural/telemetry debug overlay. Physical impact feedback adds deterministic, visual-only ballistic debris: directional spall chunks and caliber-scaled chips, velocity-stretched sparks, one reflection-aligned ricochet tracer on armor deflection, persistent scorch tint on breached panels (destroyed panels leave the active panel set), and sim-time heat cooling. Debris renders through two palette-driven `MultiMeshInstance3D` nodes with preallocated ring buffers and oldest-first caps; it uses no `RigidBody3D` bodies, never draws from the combat RNG, and pauses with the fixed-tick simulation.
- **Palette and presentation:** Every UI, ship, combat-effect, and shipyard-environment color resolves through `data/palette.json`. The UI uses a squared dark slate/steel industrial theme applied from one shared `Theme` resource, with a single amber accent, technical monospace data type, warm steel/aluminum hull materials, teal player and crimson enemy teams, and deliberate cyan only for shields. `tests/smoke_test.gd` enforces the blue-dominance guardrail and script-level color-literal policy.

## Controls

### Navigation, Library, and Roster

| Input / control | Action |
| --- | --- |
| `Esc` | Close the compare overlay, return to the previous screen, or open the Save / Discard / Cancel prompt when unsaved changes exist |
| `< BACK` / `< MENU` | Return to the previous screen or main menu (prompts when dirty) |
| `Ctrl + S` | Save the active design or fleet (in the Design Library this flushes RosterStore saves) |
| `Ctrl + D` | Duplicate the active design or fleet |
| `F2` | Rename the active design or fleet |
| `Delete` (Design Library) | Delete the active design with confirmation when the focus is not in a text field |
| `Compare` | Select 2-3 designs, then open the side-by-side stat table; green deltas are better than the first selected design, red deltas are worse |
| `TEST SORTIE` | Pick one saved design and one stock enemy (or Dummy Target), then launch a 1v1 Test Sortie |
| `BUILD SFX` | Toggle procedural build UI sounds or adjust the UI-bus master volume; both persist in `session.json` |

### Shipyard

- Select a hull on the left to open its read-only stock design preview. Press `Duplicate to edit` to create an editable copy with a fresh ID, or press `NEW DESIGN` to open the Start From modal (Class Skeleton, Stock Ship, Your Design, or Empty).
- Choose a tool, material, girder type, panel face/thickness, module type, mount normal, and build-plane depth before clicking in the 3D viewport.
- While a placement tool is active, hold the right mouse button and use the wheel to step the active build plane along its depth axis without changing camera zoom; the ghost, grid, status banner, and sidebar depth control update immediately. A plain wheel still zooms the camera.
- Use the **parts tray** to pick a girder type, material, or module. Search by name/type/role or narrow the catalog to Structure or one subsystem category; the tray reports live match counts, keeps selected-item highlighting, and restores all 37 buildable parts when filters are cleared. Click a tray part to activate the matching tool, then click in the shipyard to place it. Click-to-select-then-click-to-place is the supported flow; drag-and-drop from the tray is not implemented.
- Selecting a joint, girder, panel, or module opens the persistent **selection bar** under the viewport. It exposes context actions without leaving Select mode: `ADD GIRDER` / `MOUNT` on joints, `PLATE EDGE` / `EXTEND` on girders, and `LINK PORTS` on modules, plus `DUPLICATE` and `DELETE`. The bar shows cascade impact before deletion, disables deletion on the protected core joint, and a visible `CANCEL [ESC]` button exits any active tool.
- Delete operations report the complete cascade (for example, removing a joint plus its connected girders and modules) in the center status strip. `Undo` restores the full structure; when a deletion left no selection, Undo also reselects the restored part. Undo/redo buttons show the exact action name in their tooltips, and duplicate finds the next valid panel face or module mounting face rather than failing on an occupied one.
- While a placement tool is active, a translucent ghost at the snapped position and four snap dots preview the result. Green is valid, amber is a warning, and red is invalid. Dock fixtures near the work point retract clear during placement and re-clamp once placement ends or is cancelled.
- While a valid placement candidate is live, the right-hand `PLACEMENT PREVIEW` panel shows read-only current -> new deltas for Mass, Cost, Power Margin, Delta-v, DPS, and Crew using the compare screen's green/red direction-aware styling. An invalid candidate hides the deltas and leaves the rejection message; committing clears the delta and makes the committed placement the new baseline.
- Build actions provide restrained tactile feedback: heavier placement cues for joints/keel beams, lighter cues for cross-braces/panels, a distinct connect cue plus green flash for auto-routed links, a soft deny cue for rejected commits, distinct validation error/clear cues, and a quiet throttled hover tick. Placed and connected parts receive a brief 0.16 s per-part flash; there is no screen shake, camera nudge, or build particle effect. Use `SFX ON/OFF` or the main-menu `BUILD SFX` controls to mute, and adjust the UI-bus master volume from the main menu.
- Use the design picker and library panel to switch designs, or use `Save`, `Save As`, `Duplicate`, `Rename`, `Delete`, `Favorite`, `Edit notes`, and `Edit tags` to manage the library.
- Press `Reset` to reload the hull's stock design preview, or `TEST SORTIE` when the blueprint has no blocking errors. `TEST SORTIE` opens the picker with the current design pre-selected.

| Input / control | Action |
| --- | --- |
| `Select` / `1` | Select a node, edge, panel, or module |
| `Place Node` / `2` | Click the active build plane to place a grid-snapped node |
| `Draw Edge` / `3` | Click two nodes to create a girder with the selected material and girder type |
| `Plate Edge` / `4` | Click an edge to add a panel on the selected face, material, and thickness |
| `Mount Module` / `5` | Click a node to mount the selected module at the selected normal |
| `Link Ports` / `6` | Click a resource source port, then a compatible target port, to create a manual routed link (`manual: true`) |
| `Delete` / `7` | Enter repeated delete mode; click parts to remove them, or delete the selected part in Select mode. The core joint is protected |
| Delete / Backspace | Delete the selected object from the keyboard while in Select mode |
| Ctrl + F | Focus the parts catalog search; Escape clears it and returns focus to the editor |
| Ctrl + D | Duplicate the selected ship part in Select mode, otherwise duplicate the whole design |
| Ctrl + Shift + D | Duplicate the whole design even when a part is selected |
| Right-mouse drag or middle-mouse drag | Orbit camera |
| Shift + drag (or Alt + left drag) | Pan camera |
| Mouse wheel | Zoom |
| Right mouse held + mouse wheel (placement active), or `[` / `]` | Step placement depth along the active work-plane axis |
| `HERO` / `TOP` / `SIDE` / `FRONT` buttons | Perspective hero or orthographic top/side/front presets |
| `F` or `FIT [F]` | Home/fit the camera on the current ship and fixed dry-dock rig together |
| `D` or `DRY DOCK ON/OFF [D]` | Toggle the fixed orbital dry-dock presentation |
| `N` or `NETWORK ON/OFF [N]` | Toggle power and fuel conduit rendering; link records are preserved while hidden |
| `P` or `PORTS ON/OFF [P]` | Toggle the port marker overlay; with it off, hovering a part or port still reveals that host's markers and the port-type readout |
| `SFX ON/OFF` | Toggle procedural build UI sounds without leaving the shipyard |
| Ctrl + Z / Ctrl + Shift + Z / Ctrl + Y | Undo / redo (also toolbar buttons) |
| H | Toggle the hull-silhouette view (also the `SILHOUETTE [H]` toolbar button) |
| F3 | Toggle the shipyard debug overlay |
| Build Plane Depth | Step the active build plane along its depth axis (Z on Front, Y on Floor, X on Side) using the grid unit |

### Battle

| Input | Action |
| --- | --- |
| Left click | Select one friendly ship |
| Shift + left click | Add or remove a friendly ship from selection |
| Left-drag | Box-select friendly ships |
| Ctrl + A | Select all living friendly ships |
| Right click ground | Move selected ships in a formation |
| Right click enemy | Attack that enemy |
| Ctrl + right click ground | Attack-move to that point (scan, engage, resume) |
| Shift + right click | Append the order to the queue instead of preempting |
| Command card `ATK-MOVE` | Arm attack-move for the next ground order |
| `C` | Show or hide the command card (state is preserved) |
| G | Guard current position |
| H | Hold position |
| X | Stop immediately and clear the queue |
| Backspace | Cancel the last queued order |
| 1 / 2 / 3 / 4 / 5 | Set ROE: Aggressive / Defensive / Stand Ground / Hold Fire / Return Fire |
| F3 | Toggle the tactical, structural, and combat-telemetry debug overlay (also a top-bar button) |
| WASD / arrow keys | Pan camera |
| Q / E | Rotate camera around the target |
| Mouse wheel | Zoom |
| Middle-mouse drag | Pan by dragging the map |
| P | Pause or resume the simulation |
| Escape | Clear selection |

`S` is reserved for camera panning; use `X`, the command-card `STOP` button, or the Stop order API to halt ships. Hold `Ctrl` to suppress keyboard camera panning while issuing Ctrl+A / Ctrl+right-click orders.

### Battle Command Card

- Drag the header bar to move the card; it clamps against the viewport and keeps clear of the bottom HUD bar.
- Drag any edge or corner handle to resize; the command controls reflow inside an internal scroll area and enforce the minimum size.
- Use `-` / `+` in the header to collapse or expand, and `RESET` to restore the default bottom-right position, size, and expanded state.
- Press `C` (also shown in the title and bottom HUD hint) to hide or show the card. Position, size, collapsed state, visibility, and default-anchor state persist in `user://session.json` through `RosterStore`.

## Design Library, Fleet Roster, and Deployment

### Design Library

- Named designs are independent of hull slots: create designs per hull from the library or shipyard, save them with names, and keep several per hull class.
- The grid card shows a live procedural silhouette thumbnail (a SubViewport using `ShipVisualBuilder`, not a placeholder), name, hull class, favorite star, mass/cost/TWR/DPS, modified timestamp, and an OK / WARN / BLOCKED validation badge.
- Filter by hull class or favorites, search by name/tags, and sort by name, hull, modified time, cost, or favorite.
- Per-card actions: Edit/Preview, Test Sortie, Duplicate, Rename, Delete, Favorite, and Compare. `Edit notes` and `Edit tags` live in the active-design action bar; tags are a freeform comma-separated string set. Test Sortie opens the picker with that card's design selected and preserves the library return path.
- `NEW DESIGN` opens the shared Start From modal on the default Class Skeleton tab. Class Skeleton, Stock Ship, Your Design, and Empty all create an editable record and open it in the shipyard.
- Compare mode accepts 2-3 designs, including designs of different hull classes, and shows side-by-side mass, cost, TWR, power balance, crew, DPS, range, accuracy, and armor by facing. Deltas are relative to the first selected design: green is better, red is worse. Lower is better for mass, cost, and crew used; higher is better for TWR, power balance, DPS, range, accuracy, and armor.
- Stock designs are read-only. **Duplicate to edit** creates a new non-stock design with a fresh ID; editing the copy never mutates the source or changes fleet references to the source.
- Deleting a design referenced by one or more fleets is blocked with a modal listing those fleets. The player can Cancel or choose **Remove from fleets and delete**, which leaves the affected slots empty. Stock designs cannot be deleted.
- Unsaved shipyard edits prompt Save / Discard / Cancel when switching designs, closing the shipyard, opening the library, or launching a battle.

### Fleet Roster

- Create a fleet by choosing a supported mode size (derived from `data/arenas.json`, currently 2, 3, or 4). The slot count defines the fleet's battle size.
- The three-region editor has a searchable/filterable design library on the left, slot cards in the center, and summary/validation/notes on the right. Clicking a design fills the next empty slot or the selected slot.
- Slots support add, replace, remove (leaves the slot empty), and arrow-button reorder. Duplicate designs across slots are allowed.
- Blocking validation: empty slots, missing/invalid design references, and referenced designs with blocking graph errors. Non-blocking warnings include overstress and fleets with no weapon-bearing ships.
- Fleet summary sums mass, cost, DPS, and crew across slots using `ShipCalculator`. Cost is displayed for planning only and is **not enforced**; no economy or budget layer exists.
- Fleet CRUD: new, rename, duplicate (copies slot references, not designs), delete, favorite, and notes. Stock fleets are read-only and can only be duplicated.
- Dangling references from manual file edits load visibly invalid with a warning; deployment stays blocked until the slot is repaired.

### Deploy, Battle, and Post-Battle

- The deploy screen is reachable from the main menu or from the fleet editor (where the player's fleet is preselected and locked). It shows the player fleet, an enemy picker filtered to the same mode size, the derived `NvN` mode label, an arena preview, and Launch.
- Enemy choices include stock fleets (marked `[STOCK]`) and the player's own fleets (marked `[YOUR FLEET]`) for quick mirror testing. Blocked fleets are visibly marked.
- Spawn positions come from `data/arenas.json` (`default_arena` / `Derelict Reach`) for the selected mode size: exactly N player positions and N enemy positions, symmetric under a half turn with opposing yaws. The arena schema retains its legacy `blue` / `red` keys for compatibility, while presentation uses the palette's teal player and crimson enemy colors. No spawn arrays or fixed 2-ship counts are hardcoded in battle scripts.
- `BattleScreen` builds each ship from its fleet slot's design blueprint through the existing model and visual pipeline. Victory/defeat checks read the live N-ship arrays; detached sections never keep a ship alive or become a separate victory condition.
- Fleet battles show Victory/Defeat, ships lost per side grouped by design name, and Rematch, Change Enemy, Battle Log, and Return to Menu. Test Sortie reuses the same overlay with Victory/Defeat and losses by design name, replacing the fleet actions with Try Again, Edit Design, Battle Log, and Return to Menu.
- Quick Battle launches the stock matchup configured in `data/fleets_stock.json` at the default mode size.
- The main menu remembers the last-used design, fleet, and enemy fleet in `user://session.json` so the player returns to where they left off.

## Iteration Loop: Test Sortie, Preview, Feedback, and Starters

### Test Sortie

- **Entry points:** Main menu `TEST SORTIE`, the shipyard `TEST SORTIE` button (current valid design pre-selected), and each design-library card's `TEST SORTIE` action (that card pre-selected). Picker Back returns to the screen that opened it; a shipyard -> library -> Test Sortie detour preserves the library's original shipyard return target.
- **Matchup:** Pick any saved design (including read-only stock previews) and one stock enemy from Kestrel, Bastion, or Leviathan. `Dummy Target` uses a stock Bastion hull with the enemy ROE forced to `hold_fire` for passive DPS testing. The tested design is the only friendly ship; there are no AI allies, fleet slots, or extra ships.
- **Pipeline reuse:** `RosterStore.build_test_sortie_config()` produces the existing battle config shape with `test_sortie: true`, `mode_size: 1`, one `player_slots`/`enemy_slots` entry per side, and the arena's `test_sortie_spawn_layout` (`+28` / `-28` on the tactical plane). `BattleScreen` receives that explicit layout and reuses ship spawning, AI, fixed-tick combat, victory detection, battle log, telemetry, and post-battle rendering. No combat mode or combat rule was changed.
- **Post-battle and loop:** The overlay reads Victory/Defeat, names both designs, and lists losses by design name. `TRY AGAIN` immediately rebuilds the identical matchup in a fresh battle (single click), `EDIT DESIGN` opens the shipyard with the tested design loaded, `BATTLE LOG` toggles the existing log, and `RETURN TO MENU` restores the main menu with a `Last test:` summary. The last player ID, enemy ID, and arena ID persist in `session.json`.

### Stat-change Preview

- `scripts/shipbuilding/stat_change_preview.gd` is a read-only delta calculator. It calls `BlueprintCompiler.compile_candidate()` for the candidate placement and diffs the derived stats against the current compiled design; `ShipCalculator` remains the only stat implementation.
- When a valid placement candidate is live, the shipyard's `PLACEMENT PREVIEW` panel shows six rows: Mass, Cost, Power Margin, Delta-v, DPS, and Crew. Each row formats as `current -> new (delta)` and uses the compare screen's direction-aware green/red styling. Crossing the configured power-margin warning threshold adds the explicit warning note and warning coloring.
- Invalid candidates hide the preview and leave only the existing rejection feedback. Hovering or previewing never mutates the blueprint, document revision, command stack, or dirty flag. Committing a previewed part updates the baseline immediately and clears all delta rows.

### Tactile Build Feedback

- `scripts/core/ui_sfx.gd` is an autoload that synthesizes short clicks with Godot's `AudioStreamGenerator` at runtime, so the milestone adds no external audio assets. All build cues route through a single `UI` bus whose volume and mute state are controlled from the main menu and persisted in `session.json`; the shipyard toolbar exposes the same on/off toggle.
- Events are distinct: `place_heavy` for joints/keel beams, `place_medium` for general modules, `place_light` for cross-braces/panels, `connect` for adjacent auto-connections and auto-routed links, `deny` for rejected placement commits, `validation_error`/`validation_clear` for validation transitions, and a quiet `hover` tick for part/port hover.
- `ShipyardEditor` flashes only the newly placed part (amber) or the created connection (green) for 0.16 s using a temporary emissive material. Adjacent compatible ports and auto-routed links trigger the secondary connect event; standalone modules do not. There is no screen shake, camera nudge, or build particle effect.
- `UiSfx` rate-limits repeated cues by event type (for example hover 500 ms, deny 320 ms, validation 400 ms, placement 120 ms, connect 160 ms) so repeated hover or rejected-preview input cannot produce a sound storm. Telemetry counters and a `sound_fired` signal support automated verification.

### Starter Templates

- `data/starter_templates.json` defines the four Start From tabs: Class Skeleton (`skeleton`, default), Stock Ship (`stock`), Your Design (`user`), and Empty (`empty`). The modal is shared by the shipyard and design library.
- Class Skeleton calls `HullTemplateGenerator.generate_blueprint(hull_id, Catalog.components, {"loadout": []})`, creating a fresh editable volumetric hull with no stock modules. Stock Ship and Your Design call the existing `RosterStore.duplicate_design()` path and leave their source record unchanged. Empty calls `BlueprintSerializer.create_empty_blueprint()` and preserves the core-only blank behavior.
- Selecting `CREATE DESIGN` closes the modal and opens the new design in the shipyard. The default tab and default hull selection remove the blank-canvas moment while leaving Empty available for hand-built starts.

### In-editor Comparison

- **Deferred.** The optional lowest-priority `vs. Stock` reference panel was not shipped in this milestone. No placeholder control was added; the existing 2-3 design library Compare overlay remains the current comparison surface. The deferral keeps the Test Sortie loop, stat preview, tactile feedback, and starter templates within the session guard.

## Skeleton Shipbuilder

The ship is represented by a freeform girder graph rather than a list of slots. Nodes are structural joints, girders are edges, hull plates attach to edge faces, and modules mount to nodes. The graph is the authoritative source for structure, mass, armor facings, module layout, combat hardpoints, and now visuals: the shipyard and battle both render the graph through `scripts/shipbuilding/ship_visual_builder.gd`. There is no procedural hull mesh lofting in this milestone.

### Grid Placement and Build Plane

- `grid_unit` defaults to `0.5` from `data/shipbuilding.json`. Every node position is snapped on all three axes before it is stored or serialized.
- Every catalog part carries explicit `dimensions` in meters (`width`, `height`, `depth` set in `data/shipbuilding.json` for girders/panels and `data/components.json` for modules). Its occupied footprint in grid cells is `ceil(dimensions / grid_unit)` per axis, computed by `PartCatalog.footprint_cells_for()`; at a 0.5 m grid a 2 x 2 x 2 m reactor covers 4 x 4 x 4 cells.
- Port `position` and `normal` offsets are authored in meters relative to the part origin or host surface. Module footprints are placed by real meter extents around the resolved host port, not by abstract slot counts.
- The primary build plane is the XY plane, with the ship running along +X. The `Build Plane Depth` control or right-mouse + wheel during placement steps the active plane along its normal (Z on Front, Y on Floor, X on Side); diagonal girders between grid nodes are allowed, but sub-grid and off-axis node placement are not.
- The editor supports node placement, node-to-node girder drawing, edge plating, module mounting, selection, deletion, camera orbit/pan/zoom, and a 100-step undo/redo command stack.
- `NEW DESIGN` opens the shared Start From modal (default `Class Skeleton`, generated through `HullTemplateGenerator`); its `Empty` option creates a core-only graph. `Save` writes the v4 blueprint (including resource links). `Reset` restores the hull's stock graph skeleton.

### Realistic Part Catalog

All catalog content is data-driven: girder cross-sections and segment lengths, panel material dimensions, joint dimensions, and module dimensions, ports, masses, costs, and resource values live in `data/shipbuilding.json` and `data/components.json`; scripts read them through `PartCatalog` and `PartDefinition`. The catalog holds **39 authored parts**: 4 girders, 4 panel materials (2 buildable, 2 reserved and hidden), and 31 modules. **37 parts are buildable** in the shipyard. Category order is data-driven (`part_categories` in `data/shipbuilding.json`) and drives the shipyard parts tray groups.

#### Girders

| Girder | Dimensions (m) | Mass / length (t/m) | Strength | Stiffness | Cost / length (cr) |
| --- | --- | ---: | ---: | ---: | ---: |
| `keel_beam` | 0.6 x 0.6 x 2.0 | 4.0 | 200000 | 1.00 | 18.0 |
| `i_beam` | 0.4 x 0.4 x 2.0 | 2.2 | 180000 | 0.78 | 11.0 |
| `truss_strut` | 0.3 x 0.3 x 2.0 | 1.2 | 140000 | 0.48 | 7.0 |
| `cross_brace` | 0.2 x 0.2 x 2.0 | 0.9 | 120000 | 0.35 | 5.0 |

A girder authors a 2.0 m segment, `a` / `b` structural end ports at `z = +/-1.0` m, and `surface_top` / `surface_bottom` structural ports at half-height (`y = +/-0.30`, `+/-0.20`, `+/-0.15`, `+/-0.12` m). Mass, strength, stiffness, and cost scale with edge length. The node joint (`node_definition`) is a 0.3 m cube with structural, weapon-mount, and sensor-mount ports on its six faces.

#### Panel materials

| Material | Dimensions (m, W x T x D) | Status | Panel density (t/m^3) | Panel armor density | Cost multiplier |
| --- | --- | --- | ---: | ---: | ---: |
| `steel` | 1.0 x 0.10 x 1.0 | Available | 60.0 | 120.0 | 1.00 |
| `aluminum` | 1.0 x 0.08 x 1.0 | Available | 39.0 | 60.0 | 0.72 |
| `titanium` | 1.0 x 0.10 x 1.0 | Reserved, hidden | 48.0 | 145.0 | 1.80 |
| `composite` | 1.0 x 0.14 x 1.0 | Reserved, hidden | 32.0 | 170.0 | 2.60 |

Placed panels pick a thickness per panel (0.05-0.30 m, default 0.10 m); area = edge length x panel span (1.0 m). Each material authors a `structural_outer` port on its outer face.

#### Modules (`data/components.json`)

| Part | Category | Dimensions (m, W x H x D) | Host mount | Power / resource stats | Key combat/utility stats | Mass (t) | Cost (cr) |
| --- | --- | --- | --- | --- | --- | ---: | ---: |
| `fission_core` | reactor | 1.0 x 1.2 x 1.0 | structural | +40 power | crew 4 | 18 | 300 |
| `fusion_core` | reactor | 1.4 x 1.8 x 1.4 | structural | +82 power | crew 6 | 32 | 850 |
| `antimatter_core` | reactor | 2.0 x 2.4 x 2.0 | structural | +140 power | crew 10 | 50 | 1700 |
| `ion_drive` | engine | 1.0 x 1.2 x 1.4 | structural | 18 power, 220 thrust, Isp 4200 s, burn 0.004 | crew 3 | 22 | 280 |
| `plasma_drive` | engine | 1.4 x 1.8 x 2.0 | structural | 34 power, 460 thrust, Isp 5200 s, burn 0.008 | crew 5 | 34 | 720 |
| `warp_drive` | engine | 2.0 x 2.4 x 2.8 | structural | 56 power, 760 thrust, Isp 6800 s, burn 0.016 | crew 8 | 50 | 1500 |
| `fuel_tank_small` | fuel_tank | 1.2 x 1.0 x 1.6 | structural | 24 t fuel | - | 6 | 180 |
| `fuel_tank_medium` | fuel_tank | 1.6 x 1.4 x 2.2 | structural | 60 t fuel | crew 1 | 14 | 420 |
| `fuel_tank_large` | fuel_tank | 2.2 x 2.0 x 3.0 | structural | 140 t fuel | crew 2 | 28 | 850 |
| `deflector_mk1` | shield | 0.8 x 0.8 x 0.8 | structural | 14 power | 190 shield, 8/s regen | 10 | 320 |
| `deflector_mk2` | shield | 1.2 x 1.2 x 1.2 | structural | 28 power | 380 shield, 15/s regen | 18 | 780 |
| `aegis_array` | shield | 1.8 x 1.8 x 1.8 | structural | 46 power | 680 shield, 24/s regen | 30 | 1600 |
| `pulse_laser` | weapon | 0.8 x 0.8 x 1.6 | `weapon_mount` | 7 power | 16 dmg, 2.4/s, range 68, acc 0.90 | 8 | 180 |
| `plasma_battery` | weapon | 1.2 x 1.2 x 2.0 | `weapon_mount` | 14 power | 42 dmg, 1.0/s, range 82, acc 0.85 | 14 | 360 |
| `rail_cannon` | weapon | 1.6 x 1.6 x 3.2 | `weapon_mount` | 18 power | 96 dmg, 0.38/s, range 112, acc 0.92 | 24 | 520 |
| `missile_pod` | weapon | 1.2 x 1.4 x 2.4 | `weapon_mount` | 10 power | 62 dmg, 0.55/s, range 128, acc 0.80 | 12 | 430 |
| `point_defense` | weapon | 0.6 x 0.6 x 0.8 | `weapon_mount` | 4 power | 8 dmg, 4.0/s, range 42, acc 0.86 | 4 | 120 |
| `ceramic_plating` | armor | 1.0 x 1.0 x 0.3 | structural | - | +16 armor | 30 | 180 |
| `composite_plating` | armor | 1.2 x 1.2 x 0.4 | structural | - | +34 armor | 55 | 420 |
| `reactive_plating` | armor | 1.4 x 1.4 x 0.6 | structural | - | +60 armor | 90 | 980 |
| `crew_quarters` | crew | 1.6 x 1.2 x 2.2 | structural | 2 power | +12 berths | 12 | 260 |
| `command_bridge` | bridge | 1.4 x 1.4 x 1.8 | structural | 6 power | crew 2, +6 berths | 16 | 620 |
| `targeting_uplink` | utility | 0.6 x 0.8 x 0.6 | structural | 5 power | crew 1, +8% accuracy | 4 | 350 |
| `sensor_array` | utility | 0.8 x 1.2 x 0.8 | `sensor_mount` | 6 power | crew 2, +12% range | 5 | 300 |
| `damage_control` | utility | 0.8 x 0.8 x 0.8 | structural | 5 power | crew 2, +4 hull repair, +15% shield regen | 6 | 320 |
| `vector_thrusters` | utility | 0.6 x 0.6 x 0.8 | structural | 4 power | crew 1, +18% turn rate | 5 | 280 |
| `capacitor_bank` | utility | 0.8 x 1.0 x 0.8 | structural | 2 power | 40 power storage | 8 | 340 |
| `radiator_array` | utility | 1.2 x 1.8 x 0.4 | structural | 3 power | 60 heat dissipation | 8 | 210 |
| `weapon_hardpoint` | hardpoint | 0.8 x 0.8 x 0.8 | structural | - | hosts `weapon_mount` + `sensor_mount` | 6 | 160 |
| `power_conduit` | conduit | 0.5 x 0.5 x 1.0 | structural | power pass-through | conduit fallback part | 2 | 90 |
| `fuel_line` | conduit | 0.5 x 0.5 x 1.0 | structural | fuel pass-through | conduit fallback part | 1.5 | 70 |

Reactors and fuel tanks are physically proportional: the Antimatter Core is 2.0 x 2.4 x 2.0 m versus 1.0 x 1.2 x 1.0 m for the Fission Core, and the Rail Cannon is 1.6 x 1.6 x 3.2 m versus 0.6 x 0.6 x 0.8 m for the Point-Defense Battery. `power_conduit` and `fuel_line` are catalog *parts* (with dimensions, mass, and cost) used as a fallback bridge; an auto-routed *link* is a connection record, not a part.

**Stock design updates:** The graph frames (nodes, edges, panels) for Kestrel, Bastion, and Leviathan are unchanged, but module records were re-bound to explicit host ports, one armor module per hull was replaced by its fuel tank (`fuel_tank_small`, `fuel_tank_medium`, `fuel_tank_large`) to make fuel and delta-v testable, and routed power/fuel links were authored. Final stock records contain: Kestrel 12 nodes / 13 edges / 15 panels / 8 modules / 8 links; Bastion 20 / 24 / 32 / 14 / 11; Leviathan 32 / 37 / 56 / 22 / 18. All three validate under the meter-dimensioned catalog and port rules.

### Visual Legend and Hull Silhouette

All ship visual parameters live under `visuals` in `data/shipbuilding.json`; color values are `palette:token` references, and the editor and battle scripts do not hardcode per-type visual constants.

| Element | Visual | Data |
| --- | --- | --- |
| `keel_beam` | Heaviest primary structural box (0.34 section), warm gunmetal (`#827a6f`) | `visuals.girder_profiles.keel_beam` |
| `i_beam` | Medium flanged I-profile (0.26 section, distinct flange and web), warm light steel (`#9a9082`) | `visuals.girder_profiles.i_beam` |
| `truss_strut` | Thin muted-sage lattice/tube (0.19 section, 4 bays, `#728c7c`) | `visuals.girder_profiles.truss_strut` |
| `cross_brace` | Thinnest brass crossed diagonal brace (0.11 section, `#b18a55`) | `visuals.girder_profiles.cross_brace` |
| Steel girder | Warm gray `#8f8474`, satin metallic treatment | `visuals.material_treatments.steel` |
| Aluminum girder | Silver-white `#f0ede6`, polished metallic treatment (distinct at a glance) | `visuals.material_treatments.aluminum` |
| Panel slab | 0.09-unit slab at 56% of the edge span; outer faces use warm hull gray `#81786c` plus a light skin `#c3b9aa`, inner faces use dark umber `#463f37`; outward faces are determined from the graph centroid | `visuals.panel` |
| Reactor module | Warm yellow-green `#c8c85c` emissive solid sized to the authored meter dimensions (large cores visibly larger) | `visuals.modules.reactor`, `data/components.json` |
| Engine module | Orange `#d97a3a` body sized to authored meter dimensions | `visuals.modules.engine`, `data/components.json` |
| Shield module | Deliberate cyan `#45bfd1` translucent dome (the only blue-dominant module category), meter-sized | `visuals.modules.shield` |
| Weapon module | Crimson `#c94a58` gun body sized to authored meter dimensions; a rail cannon is visibly much larger than a point-defense battery | `visuals.modules.weapon`, `data/components.json` |
| Armor module | Neutral steel `#7e7970` slab sized to authored dimensions | `visuals.modules.armor` |
| Utility / crew / bridge / hardpoint / conduit modules | Category colors from `visuals.modules`, primitive bodies sized to authored meter dimensions | `visuals.modules`, `data/components.json` |
| Power / fuel link | Yellow (`ship.network.power`) or orange (`ship.network.fuel`) conduit line along the link path; blocked links use `ship.network.blocked`; toggled by `NETWORK [N]` | `network_visuals`, `palette.json` |
| Port marker | Small color-coded marker at each port position, sized by `network_visuals.port_marker_radius`, shown on hover/selection or with `PORTS [P]` | `network_visuals.port_colors` |
| Node joint | Emissive warm-ivory sphere `#ded3c2` with amber core `#dba64b`; selection uses amber `#e3a64a` | `visuals.node_joint`, `visuals.selection` |
| Editor grid | Warm umber minor grid `#4d463e`, major grid `#756958` every 4 cells, and an amber axis cue `#d99a3e` showing the active build plane | `visuals.grid` |
| Team tint | Player teal `#2e9a8c`, enemy crimson `#c94a4f`; applies to combat hulls and detached sections; labels use `#45b8a7` / `#d96768` | `visuals.team` |

Press `H` or the `SILHOUETTE [H]` toolbar button to toggle the **hull-silhouette view**. Skeleton view is the default for editing; silhouette mode adds a filled convex hull (`fill_color`, `fill_alpha`) and an outline (`outline_color`, `outline_width`, `outline_lift`) so the ship's overall mass is legible without staring through girders. Selecting a hull or pressing `Reset` invokes `ShipyardEditor.fit_camera_to_design()`, which frames the combined ship + dry-dock bounds in the active preset; the default is the perspective 3/4 hero view.

The same `ShipVisualBuilder.build()` path renders shipyard ships, live battle ships, and detached sections. Module holders consume the authored `dimensions` in meters from the catalog instead of abstract cell counts, so a large reactor or rail cannon is visibly larger than a Fission Core or Point-Defense Battery. `ShipVisualBuilder._link_entries()` / `_build_link()` render link records as conduit lines along the stored meter path when the network overlay is enabled. In battle, distance-based detail reduction (`visuals.detail`: full <= 55, reduced >= 85 with hysteresis) re-runs the same graph builder at reduced detail; it is not a separate mesh path. There are no Blender assets or procedural hull lofting; primitives remain the readability bar.

### Palette and Theme

`data/palette.json` is the single source of truth for UI, ship, combat-effect, and environment colors (172 tokens at schema v1). `PaletteData` loads and caches the file, and JSON data files refer to colors as `"palette:token"`. UI styling comes from one shared Godot `Theme` resource at `res://themes/industrial_theme.tres`, loaded by `UiKit.make_theme()` and applied to `get_tree().root` and every screen by `scripts/ui/main.gd`.

- **One theme, no per-control styleboxes:** the theme is the source of truth for control surfaces, borders, text colors, fonts, focus rings, and state boxes. Screens opt into looks through theme type variations (`PrimaryButton`, `DestructiveButton`, `SmallButton`, `DataButton`, `ToolbarButton`, `InsetPanel`, `CardPanel`, `ModalPanel`, `HudPanel`, `FleetSlotSelectedPanel`, `SectionLabel`, `DataLabel`, `BadgeWarn`, etc.). Per-control `StyleBox` overrides in scenes and scripts were removed, along with the old `UiKit.make_box()` helper. `tests/runtime_smoke.gd` and the GUI harness audit controls for zero stylebox overrides.
- **Squared industrial geometry:** all 137 `StyleBoxFlat` resources in `themes/industrial_theme.tres` use zero corner radius and anti-aliasing off. Panel borders are one consistent pixel (`stroke_width` 1), selected/active cards and overlays use a 2 px border, and focus rings are squared, unfilled, 2 px amber borders (`focus_width` 2). Button, option-button, check-box, tab, list, tree, popup, tooltip, and scrollbar lookups all resolve through the theme.
- **Palette:** dark slate/steel surfaces (`ui.bg` `#101413`, `ui.panel` `#161b1a`, `ui.panel.alt` `#202726`), steel-gray borders (`ui.border` `#394442`, `ui.border.bright` `#65736f`), light steel text (`ui.text` `#dbe1de`, `ui.text.bright` `#f4f7f5`, muted `#8d9995`), amber accent (`ui.accent` `#e0a43a`, hover `#b7852d`, bright `#f2c66d`), and muted status colors (good `#68ad76`, warn `#dba843`, danger `#d26057`).
- **Typography:** one body stack (`Segoe UI`, falling back to Bahnschrift/Roboto/Noto Sans/DejaVu Sans) and one monospace data stack (`Cascadia Mono`, falling back to Consolas/DejaVu Sans Mono/monospace), defined as `SystemFont` resources in the theme. `DataLabel`, `HudLabel`, `HudHeaderLabel`, telemetry, and badges use the monospace face; titles and body copy use the sans stack.
- **Spacing constants:** the theme defines `space_xs` 4, `space_sm`, `space_md`, `space_lg`, `space_xl`, `space_2xl`, `space_3xl`, `space_4xl` 18, plus `grid_gutter` 10, `panel_margin` 14, `button_pad_x` 12, `button_pad_y` 7, `stroke_width` 1, and `focus_width` 2 on its `Industrial` type. Controls read them through `UiKit.theme_constant()` rather than per-scene magic numbers.
- **State coverage:** buttons define normal, hover, pressed, hover-pressed, disabled, and focus boxes for `Button`, `PrimaryButton`, `DestructiveButton`, `SmallButton`, `DataButton`, `ToolbarButton`, `OptionButton`, `CheckBox`, `CheckButton`, `MenuButton`, and `MenuBar`; selected/hover states are theme-defined for `ItemList`, `PopupMenu`, `TabBar`, `TabContainer`, `Tree`, and scrollbars. Selection on shipyard cards, library cards, and fleet slots uses the same amber accent weight.
- **Ship materials, modules, and teams:** ship materials keep warm steel `#8f8474` and silver-white aluminum `#f0ede6`; module categories are reactor yellow-green, engine orange, weapon crimson, shield cyan, armor steel, and utility muted green; player is teal `#2e9a8c` and enemy crimson `#c94a4f`.
- **Blue guardrail:** a token is blue-dominant when `blue > max(red, green) + 0.015`. Only `fx.shield` and `ship.module.shield` are whitelisted; the other 170 of 172 tokens (98.8%) are non-blue-dominant. `tests/smoke_test.gd` also rejects raw `Color(...)`, `Color.CONSTANT`, and hex literals in UI, combat, and ship-building scripts.
- **No global post-process:** the UI theme covers styleboxes and fonts only. The orbital look is built from scene shaders (`shaders/orbital_sky.gdshader`, `shaders/orbital_planet.gdshader`, `shaders/orbital_atmosphere.gdshader`) using `drydock.*` palette tokens; there is no full-screen post-process, shader grade, or fog pass. The battle environment uses the same `scene.*` and `battle.*` tokens.
- **Regenerating the resource:** the saved `themes/industrial_theme.tres` is generated from `data/palette.json` tokens by the local ignored helper `.userdata/build_theme.gd` (`Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://.userdata/build_theme.gd`). Runtime scripts load the saved resource and never construct styleboxes.

### Shipyard 3D Presentation and Dry Dock

`ShipyardEditor` hosts a dedicated `SubViewport` with a `_world_root`. Its persistent children are the instanced `OrbitalEnvironment` scene, `ShipyardCamera`, the ship `ShipVisualBuilder` root, the optional debug root, `DryDockHost` containing one persistent `OrbitalDryDock` instance (`res://scenes/drydock/dry_dock.tscn`), and a `PlacementPreview` root. The dock is instanced once and reused unchanged across hull switches.

- **Orbital environment:** `scenes/drydock/orbital_environment.tscn` builds a `WorldEnvironment` with a realtime shader sky (deep-space gradient and procedural starfield, `shaders/orbital_sky.gdshader`), a large lit planet sphere at radius 32 with procedural surface/highland/cloud/terminator shading (`shaders/orbital_planet.gdshader`), and a slightly larger emissive atmosphere shell (`shaders/orbital_atmosphere.gdshader`). A warm directional sun key (`scene.sun`, energy 1.55, shadows enabled) provides rim light, and a cool directional fill (`scene.fill`, energy 0.38) keeps the shadow side readable. The planet rotates slowly at 0.12 degrees/second; no fog or post-process is used.
- **Default camera and home/fit:** perspective, 40 degree FOV, 28 degree hero yaw, 16 degree hero pitch (`dry_dock.camera`). Right- or middle-mouse drag orbits, Shift + drag (or Alt + left drag) pans, the wheel zooms, and `HERO`, `TOP`, `SIDE`, and `FRONT` switch between perspective and orthographic presets. `FIT [F]` (or `F`) is the home / fit-to-design control: `ShipyardEditor.fit_camera_to_design()` frames the current ship plus the fixed dock rig using the data-driven `dock_fit_padding`. Design selection and `Reset` also re-fit. `D` or `DRY DOCK ON/OFF [D]` toggles dock presentation without changing the ship.
- **Fixed rig (`orbital_dock_mk1`):** `scenes/drydock/dry_dock.tscn` builds one hull-independent rig from `dry_dock.json`'s `rig` block: a keel spine rail with hazard stripes, support blocks, and panel-line detail; paired side gantry rails with station markers; two end arches with posts, top/base beams, diagonal braces, and four emissive work lights with `OmniLight3D`s; and a station core, spine, and pylons connecting back to an off-frame station structure. Fixed rig bounds are `[-12.8, -8.0, -5.8]` to `[12.8, 4.6, 5.8]` (25.6 x 12.6 x 11.6). The 89 fixed-rig primitives share one unit `BoxMesh` and data-driven industrial materials (frame, rail, cradle, fixture, station, hazard, accent, emissive light, panel lines). No hull class swaps, rescales, or rebuilds this rig.
- **Adaptive fixtures:** `DryDockBuilder.extract_ship_bounds(design, shipbuilding_config)` produces a deterministic ship AABB and keel spine (preferring `keel_beam` edges and falling back to the lowest node band). `DryDockBuilder.solve_fixtures(bounds, config, work_context)` is a pure deterministic solver over that AABB/spine: 2 to 5 keel cradles distribute evenly along the long axis, six two-link clamp arms reach in from the side rails at three stations per side, and two end braces bracket the bow and stern extents. Poses stay inside the keel rail limits, keep data-driven clearance from the hull, never overlap one another, and retract clear of small ships. Every plan carries a stable signature, so the same blueprint yields identical fixture positions across reloads.
- **Smooth kinematic articulation:** `OrbitalDryDock.apply_plan()` interpolates fixture poses with smoothstep over `fixtures.work_area.animation_duration` (0.42 seconds). Fixtures are placed kinematically from the AABB/spine with no `RigidBody3D` nodes or physics simulation. While a placement preview is active, fixtures whose anchor falls within `retract_radius` (2.55) of the work point slide/retract clear; they animate back to their clamped poses when the preview clears on placement completion or cancellation.
- **Placement preview:** active placement tools (`Place Node`, `Draw Edge`, `Plate Edge`, `Mount Module`) show an unshaded translucent ghost at the grid-snapped position and four snap dots. Colors come from `placement.colors` (`shipyard.preview.valid`, `.warning`, `.invalid`, and `.snap`). This is presentation only: grid snap, diagonal edges, material/girder assignment, validation, and placement rules are unchanged.
- **Data schema (`data/dry_dock.json`):** `schema_version` and `model_id`; `dimensions` (fixed-rig flag and extents); `limits` (`min_primitives` 12, `max_primitives` 160); `camera` (FOV, near/far, preset yaw/pitch, fit padding, dock fit padding, orbit/zoom/pan sensitivities, distance/ortho bounds, fallbacks); `environment` (`tonemap_mode`, `exposure`, ambient/sky energy, and procedural `sky`, `planet`, and `atmosphere` blocks); `lighting` (key/fill/work-light colors, energies, rotations, shadow distance); `materials` (11 industrial groups with palette color, metallic, roughness, emission); `ship_bounds` (node/edge radii, minimum half extents, keel-band extraction ratios); `rig` (keel rail, side rails, arches, station/pylons); `fixtures` (work-area timing/retraction plus cradle, clamp, and end-brace geometry); `placement` (ghost/snap dimensions, invalid scale, and colors). Scripts read every value through `DryDockBuilder.config_*` helpers; missing keys log schema errors.
- **Presentation only:** the dock and its fixtures never write to the blueprint, stats, validation, load solver, or combat state. Only fixture nodes move; the dock rig itself is fixed geometry shared by every hull class.

### Blueprint v4 Schema (with v1-v3 Migration)

```json
{
  "version": 4,
  "hull_class": "bastion_frigate",
  "grid_unit": 0.5,
  "nodes": [
    { "id": "core", "pos": [0.0, 0.0, 0.0] },
    { "id": "n001", "pos": [2.5, 0.0, 0.0] }
  ],
  "edges": [
    {
      "id": "e001",
      "a": "core",
      "b": "n001",
      "material": "steel",
      "girder_type": "keel_beam",
      "section_rating": 200000.0
    }
  ],
  "panels": [
    { "id": "p001", "edge": "e001", "face": "+z", "material": "steel", "thickness": 0.1 }
  ],
  "modules": [
    {
      "id": "m001",
      "node": "core",
      "type": "fusion_core",
      "normal": [0.0, 1.0, 0.0],
      "host_type": "node",
      "host_id": "core",
      "port": "core:+y:0",
      "port_ordinal": 0
    }
  ],
  "links": [
    {
      "id": "l001",
      "from_part": "m002",
      "from_port": "power_in",
      "to_part": "m001",
      "to_port": "power_out_port",
      "resource_type": "power",
      "path": [[0.0, 0.0, 0.0], [0.5, 0.0, 0.0], [1.0, 0.0, 0.0]],
      "manual": false
    }
  ],
  "fatigue": { "e001": 0.0 }
}
```

- `nodes` store grid-snapped `[x, y, z]` positions.
- `edges` store endpoint IDs, per-edge material and girder type, and the material-adjusted `section_rating`.
- `panels` attach to one edge face; thickness is clamped to the panel limits in data.
- `modules` mount to a node, girder edge, panel, or another module. They record the resolved host (`host_type`, `host_id`), mount `port`, and `port_ordinal`; `normal` is the hardpoint orientation extension that feeds combat firing arcs and mount traversal.
- `links` are resource connection records: `id`, `from_part`, `from_port`, `to_part`, `to_port`, `resource_type` (`power` or `fuel`), `path` (grid-sampled `[x, y, z]` points in meters from source to target), and `manual`. Adjacent compatible resource ports auto-connect without a link record; links only exist for non-adjacent routed connections.
- `fatigue` maps edge IDs to the lifetime-load accumulator consumed by combat as an advisory effective-integrity modifier.

Design records are stored in `user://designs.json` (schema v3). The `blueprint` field contains one v4 blueprint:

```json
{
  "version": 3,
  "next_design_number": 2,
  "stock_favorites": [],
  "designs": [
    {
      "id": "design_0001",
      "name": "Bastion Flak Escort",
      "hull_class": "bastion_frigate",
      "is_stock": false,
      "blueprint": { "version": 4, "hull_class": "bastion_frigate", "grid_unit": 0.5, "nodes": [], "edges": [], "panels": [], "modules": [], "links": [], "fatigue": {} },
      "tags": ["escort", "flak"],
      "notes": "Screens the line against strike craft.",
      "favorite": true,
      "created_at": "2026-12-16T00:00:00Z",
      "updated_at": "2026-12-16T00:00:00Z"
    }
  ]
}
```

Stock designs come from `data/designs_stock.json` and are always read-only; only user records are written to `designs.json`. IDs are deterministic and immutable across renames, and fleets reference IDs rather than names.

Fleets are stored in `user://fleets.json` (schema v1):

```json
{
  "version": 1,
  "next_fleet_number": 2,
  "stock_favorites": [],
  "fleets": [
    {
      "id": "fleet_0001",
      "name": "Picket Line",
      "is_stock": false,
      "slot_count": 3,
      "slots": ["design_0001", null, "stock_bastion_frigate"],
      "notes": "",
      "favorite": false,
      "created_at": "2026-12-16T00:00:00Z",
      "updated_at": "2026-12-16T00:00:00Z"
    }
  ]
}
```

`slots` always has `slot_count` entries; `null` marks an empty slot, and a missing design ID is loaded visibly as an invalid reference rather than dropped. Stock fleets live in `data/fleets_stock.json` and include at least one read-only fleet for each supported mode size.

#### Legacy v2 -> v3 Design Migration

On first load, if `user://designs.json` does not exist and `user://shipyard_designs.json` does, `RosterStore` migrates each per-hull v2 blueprint into a design record with a stable `migrated_<hull>` ID, a fresh timestamp, a `migrated` tag, the original name (or the hull default name if unnamed), and `is_stock: false`. The nested blueprint graph is preserved through `BlueprintSerializer` deterministic serialization. The original `user://shipyard_designs.json` file is left untouched. Because migration only runs when `designs.json` is absent, repeated launches are idempotent.

`BlueprintSerializer` normalizes and writes `version: 4`. It sorts nodes, edges, panels, modules, links, and fatigue keys by stable ID before output and rounds floats (including link path points) to `serialization_precision` (4 decimals), making output deterministic across save/load round trips. `from_dict()` accepts versions 1 through 4; earlier v2/v3 payloads are normalized into v4 with an empty `links` array, while v1 slot payloads run `migrate_v1()`.

#### Legacy v1 Migration

`BlueprintSerializer.is_v1_blueprint()` recognizes legacy payloads that contain `assignments` or declare `version: 1`. `migrate_v1()` then:

1. Reads the hull's `default_frames` entry from `data/shipbuilding.json`.
2. Builds the default graph skeleton (nodes, girders, and outer panels).
3. Converts every `category_index` slot assignment into a mounted graph module using the category's default mount normal.
4. Preserves `design_id`, `name`, and hull identity.
5. Returns a v4 blueprint (via `to_dict()`); the next save writes the migrated graph to storage. The legacy `assignments` map is retained only as migration input, not as a runtime combat path.

### Hull Budgets

The original slot distinction survives as graph budgets in `data/shipbuilding.json`:

| Hull class | Legacy slots | Max nodes | Max edges | Max module slots | Max mass (t) | Max cost (cr) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `kestrel_corvette` | 8 | 12 | 20 | 8 | 520 | 6500 |
| `bastion_frigate` | 14 | 20 | 34 | 14 | 1600 | 17000 |
| `leviathan_destroyer` | 22 | 32 | 60 | 22 | 3200 | 33000 |

### Girder and Material Data

Girder types in `data/shipbuilding.json`:

| Girder | Dimensions (m, W x H x D) | Mass / length | Strength rating | Section area `A` | Section modulus `I/c` | Stiffness | Cost / length |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `keel_beam` | 0.6 x 0.6 x 2.0 | 4.0 | 200000 | 0.12 | 0.08 | 1.00 | 18.0 |
| `i_beam` | 0.4 x 0.4 x 2.0 | 2.2 | 180000 | 0.08 | 0.04 | 0.78 | 11.0 |
| `truss_strut` | 0.3 x 0.3 x 2.0 | 1.2 | 140000 | 0.04 | 0.015 | 0.48 | 7.0 |
| `cross_brace` | 0.2 x 0.2 x 2.0 | 0.9 | 120000 | 0.025 | 0.008 | 0.35 | 5.0 |

Materials in `data/shipbuilding.json`:

| Material | Dimensions (m, W x H x D) | Mass x | Strength x | Stiffness x | Cost x | Endurance threshold | Panel density | Panel armor density | UI status |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `steel` | 1.0 x 0.10 x 1.0 | 1.00 | 1.00 | 1.00 | 1.00 | 0.40 | 60.0 | 120.0 | Available |
| `aluminum` | 1.0 x 0.08 x 1.0 | 0.65 | 0.60 | 0.333333 | 0.72 | None (no endurance limit) | 39.0 | 60.0 | Available |
| `titanium` | 1.0 x 0.10 x 1.0 | 0.72 | 1.15 | 0.68 | 1.80 | 0.46 | 48.0 | 145.0 | Reserved, hidden |
| `composite` | 1.0 x 0.14 x 1.0 | 0.48 | 1.35 | 0.82 | 2.60 | 0.52 | 32.0 | 170.0 | Reserved, hidden |

`MaterialLibrary.effective_girder()` derives per-edge values from girder type x material x length:

- `mass = length * mass_per_length * mass_multiplier`
- `strength = strength_rating * strength_multiplier`
- `stiffness = stiffness * stiffness_multiplier`
- `cost = length * cost_per_length * cost_multiplier`

Titanium and composite rows are present in data with `available: false` and `reserved: true`, but `MaterialLibrary.get_materials(config, false)` hides them from the editor.

### Ports, Compatibility, and Placement Rules

Every part definition carries typed ports. A port record (`PartCatalog._normalize_ports`) has `id`, `type`, `position` (offset in **meters** from the part origin or host surface), `normal` (outward direction), and optional `capacity` (resource throughput/capacity). Port types and the compatibility map live in `data/shipbuilding.json` (`port_types`, `port_compatibility`).

**Port types:**

- `structural` - structural mounting for reactors, engines, fuel tanks, shields, armor modules, crew quarters, command bridge, utilities, hardpoints, conduits, and the girder/panel/joint structure itself.
- `power_out` / `power_in` - resource type `power`; reactors supply on `power_out`, consumers demand on `power_in`.
- `fuel_out` / `fuel_in` - resource type `fuel`; fuel tanks supply on `fuel_out`, engines demand on `fuel_in`.
- `weapon_mount` - weapons require this port on the host. Node joints and Weapon Hardpoints provide it; bare girder edges and panels expose only `structural` ports.
- `sensor_mount` - the Sensor Array requires this port on the host. Node joints and Weapon Hardpoints provide it.

**Compatibility matrix** (`port_compatibility`, used for module mounting and for adjacent/link resource pairing):

| Port type | Compatible with |
| --- | --- |
| `structural` | `structural` |
| `power_out` | `power_in` |
| `power_in` | `power_out` |
| `fuel_out` | `fuel_in` |
| `fuel_in` | `fuel_out` |
| `weapon_mount` | `weapon_mount` |
| `sensor_mount` | `sensor_mount` |

Host ports are generated from data by `ModuleMountSystem.host_ports()`: node joints use `node_definition.ports` (structural + weapon_mount + sensor_mount on six faces), girder edges use the girder type's `ports` (`a`, `b`, `surface_top`, `surface_bottom`), panels use the material's `structural_outer`, and module hosts use the component's own `ports`. `ModuleMountSystem.module_port_world()` resolves module resource ports into world space in meters.

**Placement rules (`PlacementRuleEngine`):**

1. **Grid snap** - nodes and work-plane positions snap to `grid_unit` on all three axes (`SkeletonGraph.snap_position`); girder edges snap their endpoints.
2. **Port-type match** - for a module, `_evaluate_module()` computes the required host port from the component's `mount_type` via `_required_mount_port_type()`, then searches `ModuleMountSystem.host_ports()` for a port with that type facing the requested normal within `mounting.port_match_tolerance` (0.15). A mismatch rejects with `PORT_TYPE_MISMATCH` and an actionable message from `_structural_port_mismatch_message()`, naming the missing port type, target part, and destination hint (for example: `No weapon_mount port on target girder e1 (Keel Beam) - mount this pulse laser on a hull module or a weapon hardpoint.`). Occupied explicit ports reject with `PORT_OCCUPIED`; stackable parts receive increasing `port_ordinal` offsets using `mounting.stack_clearance`.
3. **Footprint non-overlap** - modules are placed by real meter extents around the host port; oriented AABBs are checked against every resolved module with `routing.overlap_tolerance` (`GEOMETRY_OVERLAP`). Girder collinear/projected span overlap is also checked (`GEOMETRY_OVERLAP`).
4. **Hull envelope** - every node, girder, and module corner is validated against the hull envelope plus `mounting.module_envelope_margin` (`OUTSIDE_HULL_ENVELOPE`).
5. **Budgets** - node, edge, and module counts, plus mass and cost budgets, are enforced against `hull_budgets` (`BUDGET_NODES`, `BUDGET_EDGES`, `BUDGET_MODULES`, and validation budget errors).
6. **Structural connectivity** - after a valid candidate is applied to a trial graph, `_validate_connected_after_commit()` runs `ConnectivityChecker.analyze()` (core-rooted BFS) and rejects orphaned edges, panels, or modules (`DISCONNECTED_STRUCTURE`).
7. **Girder/panel rules unchanged** - anchor/endpoint rules, duplicate-node/edge/panel checks, `FACE_PARALLEL_TO_EDGE`, edge length limits, and face validity remain in force.

**Adjacent auto-connect:** `ResourceNetwork._adjacent_connections()` pairs every `*_out` port with every `*_in` port of compatible type on a different module when the world positions are within `routing.adjacency_tolerance` (0.85 m) and the outward normals oppose (`dot <= -0.25`). Such ports are connected in the resource port graph with no link record. Conduit-capable modules (`power_conduit`, `fuel_line`) bridge their own `in` and `out` ports in the port graph, so a placed conduit part passes the resource through by adjacency.

### Resource Connectivity (Power and Fuel)

Power and fuel connectivity are graph-theoretic and deterministic: `scripts/shipbuilding/resource_network.gd` exposes pure static functions over the blueprint and uses no physics bodies or ray casts.

- **Resource ports:** `resource_types` in `data/shipbuilding.json` maps `power_out`/`power_in` to `power` and `fuel_out`/`fuel_in` to `fuel`. Reactors expose two `power_out` ports, fuel tanks expose two `fuel_out` ports, engines expose `power_in` and `fuel_in`, and shields, weapons, sensors, crew quarters, bridge, utilities, and conduits expose `power_in`.
- **Auto-connect:** adjacent compatible ports connect without a link record (see Ports above). Structural connectivity is separate: the core-rooted BFS from `ConnectivityChecker` requires every mounted part to be structurally connected.
- **Link records:** non-adjacent compatible ports connect through a link entry in `links`: `{id, from_part, from_port, to_part, to_port, resource_type, path, manual}`. A link is a connection record, not a catalog part. Link mass is `path_length * routing.conduit_mass_per_metre` (0.12 t/m) and link cost is `path_length * routing.conduit_cost_per_metre` (18 cr/m); `LoadSolver` includes link mass in total mass and `ShipCalculator` includes link cost in total cost.
- **Auto-route:** `ResourceNetwork.auto_route_missing()` runs after design edits (placement, deletion, load). It sorts unconnected consumers deterministically and, for each, evaluates compatible supply ports sorted by `module_id|port_id`. `route_between_ports()` snaps each endpoint to the nearest valid conduit channel cell (within `routing.channel_search_radius_cells = 4` cells) and runs A* in `_find_cell_path()` over **structure cells**: girder, panel, and module interiors are valid conduit channels, while void cells are not. Movement is 6-neighbour Manhattan grid steps using the data-driven `routing.neighbor_order`; the heuristic is Manhattan distance. The shortest path is accepted only within `routing.auto_route_max_length` (32.0 m); ties between equal-length suppliers prefer the lexicographically smaller supplier key. The stored `path` is the world-space polyline in meters: source port, accepted channel-cell centres (0.5 m grid), target port. Same structure + endpoints yields the same path across reloads (deterministic heap tie-break, sorted ports/modules/suppliers).
- **Manual links:** the `Link Ports` tool selects a resource source port and then a compatible target port; `ResourceNetwork.create_manual_link()` routes the same deterministic path and stores `manual: true`. A manual link for a consumer/resource replaces auto links for that consumer and prevents auto-routing from overriding it; deleting it re-enables auto-routing.
- **Conduit fallback:** when no structural route exists (void gap, blocked channel, or path over 32 m), no link is created and validation flags the consumer, for example `Main Battery (m003) has no power connection - no route to a reactor.`. The player fixes it by adding structure/parts to bridge the gap or by installing a `power_conduit` / `fuel_line` catalog part. The conduit is a real catalog part with dimensions (0.5 x 0.5 x 1.0 m), mass (2.0 t / 1.5 t), and cost (90 cr / 70 cr) that becomes a conduit channel; the routed link remains a separate connection record.
- **Validation semantics** (`ShipCalculator.validate_graph()`; resource findings are non-blocking warnings listed in the validation panel after blocking errors):
  * **Warning:** a consumer port with no path to any compatible supplier (`<Module> (<id>) has no power connection - no route to a reactor.` / `... no fuel connection - no route to a fuel tank.`), including engines with no fuel route.
  * **Warning:** a supplier with no connected consumers (`Supply <Module> (<id>) has no connected power consumers.`).
  * **Warning:** a link whose path became blocked by a later edit (`Power link l001 (m002 to m004) is blocked: route structure removed.`). The record is kept so the player can see and repair it; the connectivity summary reports `blocked` links.
  * **Warning:** engines installed with no fuel tanks at all (`No fuel tanks installed - engines have no usable fuel for delta-v.`).
  * **Blocking error (existing):** aggregate power supply below total demand (`Power deficit: ...`) remains a blocking error; a power margin under 5% remains a warning. The connectivity summary (`Power <powered>/<consumers> | Fuel <connected engines>/<engines>`) additionally reports whether consumers are actually connected, not just whether aggregate supply exists.
- **Fleet and deploy summaries:** `RosterStore.summarize_fleet_with_evaluations()` aggregates `total_delta_v`, `average_delta_v`, `min_delta_v`, fuel capacity/usable fuel, connected ships, and active/blocked link counts, displayed in the Fleet Roster and Deploy screens.

### Fuel and Delta-v (Design-Time Resource)

Fuel is a **design-time resource** in this milestone. Engines do not burn fuel during battle; fuel affects delta-v, mass, validation, and fleet summaries only.

- **Fuel unit:** tonnes (`fuel.unit = "tonne"`). Fuel tank capacities are `fuel_tank_small` 24 t, `fuel_tank_medium` 60 t, and `fuel_tank_large` 140 t. A tank's stored fuel mass is its capacity; tank dry mass is its catalog `mass` (6 / 14 / 28 t) and is included in dry mass. Only tanks connected to at least one engine's `fuel_in` port (via adjacency or link) contribute **usable fuel**; unconnected tank capacity is reported but not usable.
- **Engine fuel data:** each engine authors `isp` (seconds) and `fuel_burn_rate` (tonnes per second, design-time reference; not consumed in combat): Ion Drive Isp 4200 s / 0.004, Plasma Drive Isp 5200 s / 0.008, Warp Drive Isp 6800 s / 0.016.
- **Delta-v formula** (`ResourceNetwork.compute_delta_v()`): `delta_v = Isp_weighted * g0 * ln((m0) / mf)` where `m0 = dry_mass + usable_fuel`, `mf = dry_mass`, `g0 = fuel.g0 = 9.80665 m/s^2`, and `dry_mass` is the ship's total mass excluding usable fuel (girder + panel + module + link mass, including tank dry mass). `Isp_weighted` is the **thrust-weighted average** of connected engines' Isp: `sum(thrust_i * isp_i) / sum(thrust_i)` (with engine thrust from the catalog). If dry mass, usable fuel, weighted Isp, or `g0` is non-positive, delta-v is 0.0. More fuel monotonically increases delta-v; zero usable fuel yields zero delta-v.
- **Exposure:** `delta_v`, `weighted_isp`, `usable_fuel`, `fuel_capacity`, `fuel_connected`, and a `connectivity` summary are returned by `ShipCalculator.calculate_graph()`/`calculate_design()`; the shipyard LIVE PERFORMANCE panel shows `Fuel / Capacity` (with `(linked)` when connected) and `Delta-v ... | Isp ...`, and the fleet roster/deploy summaries show per-ship and fleet average/minimum delta-v and fuel. `tests/smoke_test.gd` and `tests/runtime_smoke.gd` cover the rocket equation, zero fuel, monotonic fuel, and engine-without-tank flags.
- **Boundary:** no real-time fuel consumption, no fuel burn in combat, no refueling, and no strategic fuel logistics in this milestone.

### Static Truss Load Solver

`LoadSolver.solve()` is a deterministic pure function over the graph. Node, edge, panel, module, and fatigue keys are sorted before accumulation, and the spanning tree uses a core-rooted breadth-first traversal with sorted adjacency lists.

1. **Aggregate mass:** `M_total = sum(edge girder mass) + sum(panel mass) + sum(module mass) + sum(link mass)`.
2. **Thrust and acceleration:** each engine contributes `normal * thrust` in body coordinates; `F = sum(thrust vectors)` and `a = F / M_total`.
3. **Core-rooted load paths:** a spanning tree is rooted at the core node. Each subtree stores its total mass and mass moment, so every edge receives a downstream subtree mass and center of mass. Panel mass is carried by its host edge.
4. **Member loads:** the inertial load on the downstream subtree is `F_inertial = -a * M_subtree`. For edge unit direction `d`:
   - `F_axial = |F_inertial dot d|`
   - `F_transverse = |F_inertial - d * (F_inertial dot d)|`
   - `lever_arm = |(downstream_com - parent_pos) dot d|`
   - `M_bend = F_transverse * lever_arm`
5. **Stress:** `stress = F_axial / A + M_bend / (I/c)` and `stress_ratio = stress / strength`.
6. **Classification:** `ratio >= 1.0` is **overstressed**. Steel below its `0.40` endurance threshold is **safe**, and steel from `0.40` to `< 1.0` is **marginal**. Aluminum has no endurance limit, so any non-zero load below `1.0` is **marginal**.
7. **Superposition and torque:** multiple engine vectors are summed for net thrust. Net torque is `sum((engine_origin - ship_com) cross thrust_vector)`; mounting or placing engines off the +X thrust axis emits an actionable off-axis/torque warning. A center of mass too far from the core emits a mass-imbalance warning.

Overstressed girders are warnings, not blocking errors. Connectivity, missing engines, power balance, crew capacity, orphan references, and hull budgets are the blocking checks.

### Connectivity, Plating, and Double Hulls

`ConnectivityChecker.analyze()` runs a BFS from the core node. Every node must be reachable; disconnected components are blocking errors that report the orphaned node and edge IDs. Panels and modules that reference missing or disconnected edges/nodes are also blocking orphans.

Panels add area-based mass and armor:

- `area = edge_length * panel_span`
- `mass = area * thickness * panel_density`
- `armor = area * thickness * panel_armor_density`
- `cost = mass * cost_multiplier`

Panel normals use the existing combat convention through `PanelSystem.graph_to_combat_vector(v) = (v.z, v.y, -v.x)`:

| Graph panel face | Combat direction | Defense arc |
| --- | --- | --- |
| `+x` | `-Z` | fore |
| `-x` | `+Z` | aft |
| `+z` | `+X` | starboard |
| `-z` | `-X` | port |
| `+y` / `-y` | Vertical | Split by `panel.vertical_armor_share` across arcs |

No second facing convention exists: panel armor feeds the same `fore` / `starboard` / `aft` / `port` defense arcs consumed by `DefenseComponent`.

To construct a **double hull**, build and plate an outer girder ring with outward-facing panels, then build a smaller inner girder ring separated by a void gap and plate its outward-facing panels. Each shell is just edges and panels, so both contribute independently to panel mass, cost, and facing armor; the double-hull layout therefore shows measurably higher mass and armor by facing than a single-ring ship.

### Module Mounts and Combat Integration

- Modules mount on a resolved host port on a node, girder edge, panel, or another module, and store the host (`host_type`, `host_id`), mount `port`, `port_ordinal`, and a `normal` vector selected from `mount_normal_options`. Placement requires a compatible host port type (`structural`, `weapon_mount`, or `sensor_mount`) and checks meter-dimensioned footprints for overlap.
- `ModuleMountSystem.resolve_modules()` computes each module's mounting origin, oriented meter AABB, nesting/stacking order, and combat hardpoint from the graph. Engine thrust uses `normal * thrust`; weapon mounts pass the same orientation into `MountComponent` firing arcs and turret traversal.
- `ShipCalculator.calculate_design()` delegates to `calculate_graph()`. It keeps the same derived-stat output consumed by the shipyard, `BattleScreen`, and `ShipController`: mass, thrust, TWR, speed, power, crew, shields/regeneration, armor by facing, DPS/effective DPS, mount traversal, range, accuracy, cost, and build time, plus fuel, usable fuel, weighted Isp, delta-v, and the connectivity summary. Link mass enters total mass; link cost enters total cost. Resource connectivity is validation/design-time only and does not alter combat mechanics or consume fuel in battle.
- `BattleScreen._ready()` loads the pending design through `GameState.get_battle_design()`, recalculates it with `ShipCalculator.calculate_design()`, and spawns graph-built ships with that exact aggregate. No second mass/thrust path exists.

### Shipyard Debug Overlay and Hover Readout

Press `F3` or the `DEBUG` button to toggle the shipyard debug overlay:

- **Stress heatmap:** girders are colored green (safe), yellow (marginal), or red (overstressed) from `stress` colors in `data/shipbuilding.json`.
- **Thrust arrows:** amber arrows (`ship.debug.thrust`) originate at engine mount nodes and point along each engine's thrust vector.
- **Node and edge IDs:** text labels identify every joint and girder.
- **Panel normals:** pale-gold rays (`ship.debug.normal`) show each panel's facing normal.
- **Grid:** the active build grid and depth reference lines are highlighted.

Hovering a girder shows a live readout with its ID, material, girder type, length, mass, axial load, bending moment, stress ratio, classification, and accumulated fatigue value.

**Network and port overlays:**

- `NETWORK ON/OFF [N]` toggles conduit rendering. Power links render as **yellow** segments (`palette:ship.network.power`), fuel links as **orange** (`palette:ship.network.fuel`), and blocked links in the blocked/danger color (`palette:ship.network.blocked`) along the stored path in meters. Toggling hides or restores link meshes only; link records remain in the blueprint. In the shipyard it is on by default; the battle scene also renders links through the same `ShipVisualBuilder` path.
- `PORTS ON/OFF [P]` toggles port markers. Markers are color-coded by port type (`network_visuals.port_colors`, radius `port_marker_radius`); nodes and edges host markers at their data positions. With the overlay off, hovering a part reveals that host's markers; hovering a marker shows the footer readout `PORT <port_id> [<type>] | capacity <n> | host <type> <id> | face <+x/-x/...>`. Selection also keeps the selected host's ports visible. This is the primary feedback for why a placement was rejected.
- LIVE PERFORMANCE shows `Power Used / Output` and a connectivity line (`Power <powered>/<consumers> | Fuel <connected engines>/<engines> | Links <n>`, plus `(<n> blocked)` when applicable). Fuel and Delta-v rows update live after each edit.

### Fatigue Modifier (Advisory)

Each edge has a `fatigue` float in the blueprint. `LoadSolver.accumulate_fatigue()` accumulates load events using `event_time_weight * clamped_delta * weighted_ratio^stress_exponent` (`stress_exponent = 2.0`). Steel edges below their endurance threshold do not accumulate; aluminum has no endurance limit and accumulates whenever loaded, using `aluminum_floor_ratio = 0.1` to avoid zero increments at very low stress.

In combat, the accumulator becomes an advisory structural-integrity modifier:

- `fatigue_modifier = clamp(fatigue * fatigue_modifier_scale, 0, fatigue_modifier_cap)`
- `effective_integrity = base_integrity * (1 - fatigue_modifier)`

`StructuralCombat.get_edge_effective_integrity()` applies this before incoming damage is subtracted, so a heavily cycled aluminum keel reaches zero sooner than a fresh steel one. Fatigue **never severs an edge by itself**: severing is queued only by actual damage in `apply_edge_damage()`. There is no fatigue bar, timer, spontaneous failure, repair penalty, or out-of-combat decay consequence in this milestone. The modifier is the bridge between the reserved skeleton-milestone fatigue hook and a future service-life milestone.

## Structural Combat

Structural combat is implemented as deterministic pure functions over the blueprint graph in `scripts/combat/structural_combat.gd` and `scripts/combat/structural_geometry.gd`. `ShipController.apply_damage()` first resolves shields and directional armor through `DefenseComponent`; only hull damage that survives that pass enters `StructuralCombat.resolve_ray_damage()`, using the incoming weapon's impact direction, origin, and armor-penetration profile. Severing mutates the graph itself, and `SectionDetacher` is the single service allowed to spawn detached rigid bodies.

### Ray Traversal and Penetration

- `StructuralGeometry.build_metrics()` converts edges and panels into ship-local oriented boxes (OBBs) derived from the same graph transforms used by combat. Panel metrics store thickness, armor class, facing normal, mass-derived integrity, and primary defense arc. Edge metrics store the girder envelope, material, girder type, and length.
- `StructuralGeometry.cast_ray()` tests active edge OBBs and non-destroyed panel OBBs, sorts by nearest entry distance, and advances the ray past each exit to resolve the next object along the ray. Ties prefer panels, then a matching `impact_arc` from the existing directional-defense convention (so a fore-arc hit resolves against fore-facing panels and edges first), then stable ID. Destroyed panels are skipped, exposing the girder behind them.
- A panel's armor class is `thickness * material.panel_armor_density * armor_class_scale`. A breached panel uses `armor_class * breached_armor_multiplier` on later hits.
- The incoming weapon profile supplies `armor_penetration` (AP) as a residual pool. Against a panel with armor class AC, the stop threshold is `AC * ap_stop_ratio`. If `residual_AP <= threshold` after any spaced-gap cost, the panel stops the ray: it takes `remaining_damage * stopped_panel_damage_multiplier` and the ray ends.
- Otherwise the round penetrates: `AP_after = max(0, AP_at_armor - AC)`, `retention = clamp(AP_after / AP_at_armor, retention_floor, retention_cap)`, the panel takes the current remaining damage, and the ray continues with `remaining_damage *= retention` and `residual_AP = AP_after`.
- **Spaced armor:** after a panel exit, a gap of at least `spaced_gap_min_distance` before the next panel costs `gap * spaced_gap_ap_cost_per_unit` AP before the next panel's AC comparison. A double hull with a void gap therefore loses AP in the gap and measurably reduces penetration and retained damage compared with solid plating of equal panel mass; the inner girder is reached with less residual AP and damage.
- Girder hits apply the full remaining damage to the edge, then continue with `remaining_damage *= edge_damage_retention`. All penetration constants (`retention_floor`, `retention_cap`, `ap_stop_ratio`, gap cost, edge retention, and breached-armor multiplier) live under `structural.penetration` in `data/combat.json`.
- Panel integrity starts at `max(panel_mass * panel_integrity_per_mass, minimum_panel_integrity)`. State transitions are `intact -> breached` when the remaining ratio reaches `panel_breach_ratio`, and `breached -> destroyed` when integrity reaches `panel_destroyed_ratio` or zero. Destroyed panels leave the active set, so subsequent rays resolve against the exposed girder.

### Girder Integrity and Severing

- Edge base integrity is data-driven: `base_integrity = section_rating * per_strength_point * girder_multipliers[girder_type] * material_multipliers[material]`, where `section_rating` is the material-adjusted girder strength stored on the edge.
- An edge flagged as overstressed by `LoadSolver.solve()` has its base integrity multiplied by `overstress_multiplier`, so a marginal design snaps sooner.
- Incoming edge damage accumulates in `edge_damage`. Current integrity is `max(effective_integrity - edge_damage, 0)`, where `effective_integrity = base_integrity * (1 - fatigue_modifier)`. An edge is queued as severed when current integrity reaches `severing_threshold` (`0.0` in the shipped data).
- `StructuralCombat.finalize_pending_severing()` sorts pending edge IDs, removes each severed edge from `active_edge_ids`, marks it severed, destroys panels hosted by that edge, and only then runs connectivity. When multiple edges reach zero in the same update, they are applied in stable ID order before any connectivity check.
- Severing mutates the active graph. The playable core's design and stats are rebuilt from the remaining core-connected island through `ShipCalculator.calculate_design()`, while removed edges no longer participate in ray traversal, connectivity, or structural stats.

### Islands, Detachment, and Subsystem Loss

- `StructuralCombat.find_islands()` runs a core-rooted BFS over active nodes and edges with sorted adjacency and stable node ordering. The core component is marked `is_core`; every other component becomes a detached island containing its nodes, internal edges, panels, and modules.
- For each detached island, `build_island_design()` creates a new `ShipDesign` preserving node positions (relative transforms), edge/panel/module records, and per-edge fatigue. `ShipCalculator.calculate_design()` recalculates mass, thrust, power, mounts, and hull stats for the island, and the core section is pruned and recalculated from its island.
- `SectionDetacher` is the single service that spawns detached sections. It creates a `DetachedSection` (`RigidBody3D`) with a compound `BoxShape3D` collision shape derived from the island's edge and panel metrics, shared graph-rendered visuals built by `ShipVisualBuilder` with the parent's team tint, computed island mass, and membership in the `detached_sections` group.
- `compute_detached_motion()` inherits the parent's linear velocity at the island center of mass (`v + omega x (pivot - parent_origin)`) and its angular velocity, then adds a deterministic separation impulse and spin from `structural.detachment`. The body uses gravity scale zero, data-driven damping, and no sleeping so it visibly drifts and tumbles. Detached sections do not receive orders, pathfind, fire, thrust, regenerate shields, or contribute power; their modules are recorded with `online: false`.
- Detached sections are separate combat entities: they are not in the player/enemy fleet lists or victory counts, and expose `DetachedSection.apply_damage()` so they can be ignored or destroyed independently. Destroying the core section ends the original ship; surviving detached sections do not keep that ship alive.
- **Command/bridge omission:** the component catalog has no bridge or command-module category, so detachment cannot transfer or revoke command authority from a bridge module. The core section remains the sole command authority for the original ship. This is documented as an omission rather than simulated with a fake category.

### Detachment Event Schema and Battle Log

`finalize_pending_severing()` returns a deterministic detachment summary. Each entry in `detached_sections` has this shape (`island_index` is zero-based within the event batch; `island_serial` is a monotonic one-based ship serial):

```json
{
  "section_id": "bastion_frigate_section_1",
  "island_index": 0,
  "island_serial": 1,
  "node_ids": ["n004", "n005"],
  "edge_ids": ["e003"],
  "panel_ids": ["p003"],
  "module_ids": ["m004"],
  "disabled_modules": [
    { "module_id": "m004", "type": "plasma_drive", "category": "engine", "node": "n004", "online": false }
  ],
  "destroyed_panel_ids": [],
  "design": "<ShipDesign>",
  "stats": { "mass": 120.0, "thrust": 0.0 },
  "pivot_local": [1.5, 0.0, 0.0],
  "separation_direction_local": [1.0, 0.0, 0.0],
  "edge_snapshots": [],
  "panel_snapshots": [],
  "severed_edges": [
    {
      "edge_id": "e002",
      "material": "aluminum",
      "girder_type": "truss_strut",
      "a": "n003",
      "b": "n004",
      "weapon": "heavy railgun",
      "source_id": "Player Ship 1",
      "tick": 412,
      "node_ids": ["n004", "n005"]
    }
  ]
}
```

The combat summary also includes `severed_edges`, `islands`, `core_design`, `core_stats`, and `battle_log_lines` when present. One log line is emitted per detached section, or one line for a severing that does not detach anything, using this exact format:

```text
Girder {edge_id} ({material} {girder_type}) severed by {weapon} — section detached: {node_ids}
```

`node_ids` is sorted and comma-separated, or `none` when no section detaches. The line names the material and girder type so design choices stay visible in the log, for example `Girder e002 (aluminum truss_strut) severed by heavy railgun — section detached: n004,n005`. The battle HUD keeps the most recent `structural.battle_log_max_lines` lines.

### Impact Event Schema and Visual Debris

`StructuralCombat.resolve_ray_damage()` returns an `impact_events` array alongside the legacy hit summaries. Each entry is one ray interaction and is emitted in ray order:

```json
{
  "kind": "panel_breached",
  "part_id": "p003",
  "edge_id": "e002",
  "point_local": [1.2, 0.1, 0.05],
  "normal_local": [0.0, 0.0, 1.0],
  "direction_local": [-1.0, 0.0, 0.0],
  "damage": 12.5,
  "residual_ap": 8.0,
  "weapon_id": "rail_cannon",
  "damage_type": "kinetic",
  "material": "steel",
  "tick": 412
}
```

`kind` is one of `panel_stopped`, `panel_penetrated`, `panel_breached`, `panel_destroyed`, `edge_hit`, or `edge_severed`. Panel events carry both `part_id` (panel id) and `edge_id` (host girder); girder events use the edge id for both. `point_local` / `normal_local` / `direction_local` are in ship-local combat space, the same frame structural geometry ray-casts against; `tick` is the 60 Hz simulation tick. The event schema is pure data: no combat state, RNG stream, or damage math changed. `DefenseComponent.resolve_hit()` returns its own `events` array (`shield_hit`, `armor_deflect`) without forking the damage pipeline. `ShipController.apply_damage()` enriches both streams with world-space point/normal/direction, parent linear/angular velocity, part span/thickness, and ship key, exposes them on the result as `impact_events`, and forwards them to `BattleScreen.on_impact_events()`.

`scripts/combat/debris_math.gd` is the pure descriptor generator for those events. It subdivides the hit part around the impact point into coarse outer chunks (~span/3, clamped by `impact_fx.chunk_min`/`chunk_max`) and fine inner chips (caliber-scaled, clamped 0.02–0.08 m; caliber defaults to `pow(damage, 1/3) * caliber_scale`, with an optional per-weapon `debris_caliber` entry in `data/components.json`). Directionality is data-driven and deterministic: stopped hits eject a cone around the reflected incoming vector off the front face; penetrations send the main spall cone along the incoming axis from the back face plus minor front ejecta; armor deflection emits one ricochet tracer along the reflection; shield hits emit sparks. Stale/penetrating destroyed panels burst along the shot axis; severed girders eject around the reflection. Momentum inheritance mirrors `compute_detached_motion()` (`v_ship + omega × r` at the impact point) plus the sampled ejection velocity. Sampling is a pure FNV/mix hash over `(tick, part_id, spawn_index, salt)` and never draws from the combat RNG. Descriptors include TTL, damping, spin, size, color token, and spawn index.

`scripts/combat/impact_effects.gd` is the `BattleScreen`-owned scene service (created in `_build_world`, stepped only inside `_simulation_step`, cleared on exit). It renders box chunks/chips and velocity-stretched sparks/tracers through exactly two `MultiMeshInstance3D` nodes sharing one `ShaderMaterial` (`shaders/impact_fx.gdshader`): per-instance color comes from palette material/spark/ricochet tokens and custom data carries heat plus fade alpha. Instances live in preallocated ring buffers with oldest-first eviction at `max_instances_global` and `max_instances_per_ship`; TTL despawns and sim-time heat cooling are pause-safe with no wall-clock use. Breached panels receive a persistent data-driven scorch tint in `ShipVisualBuilder` (`impact_fx.scorch`, per-panel material variant like the placement flash); destroyed panels are omitted from the active visual build and their disappearance is covered by the chunk burst. All tuning lives in `data/combat.json` under `impact_fx`, and debris colors live in `data/palette.json` (`fx.debris.hot`, `fx.debris.steel`, `fx.debris.aluminum`, `fx.debris.titanium`, `fx.debris.composite`, `fx.spark`, `fx.ricochet`, `fx.scorch`). Telemetry also records fx counters (`spawned`, `despawned`, `peak_live`, `evictions`, live) surfaced in F3 and the focus-fire probe.

### Fatigue in Combat (Advisory)

`StructuralCombat.initialize_state()` and `get_edge_effective_integrity()` apply the latent fatigue accumulator to effective integrity. A heavily cycled aluminum keel therefore enters combat with less effective integrity than a fresh steel one and reaches zero sooner under identical incoming damage. **Fatigue alone never severs an edge:** severing is queued only by `apply_edge_damage()` after actual damage reaches the threshold. There is no fatigue bar, timer, spontaneous failure, or decay consequence; the modifier exists solely as the bridge from the reserved skeleton-milestone hook to a future service-life milestone.

### Structural Debug Overlay and Hover

In battle, `F3` (or the `DEBUG [F3]` button) toggles the structural layer alongside the tactical overlay:

- **Edge integrity:** active edges are drawn in green, amber, or red from `structural.debug` ratio thresholds, with an integrity bar along each girder. Severed edges remain visible as dim red lines.
- **Panel penetration state:** panel outlines are cyan (`intact`), amber (`breached`), or red with a diagonal cross (`destroyed`).
- **Connectivity islands:** nodes and internal edges of each island use the `island_colors` palette with diamond node markers.
- **Detached sections:** each body in `detached_sections` gets a team-colored diamond, a white linear-velocity arrow, and an amber angular-velocity arrow, scaled by `structural.debug.detached_velocity_scale`.
- **Hover readout:** hovering an edge in the battle viewport shows ship name, edge ID, material, girder type, active/severed/detached status, current / effective / base integrity, fatigue penalty, and the weapon, amount, and source of the last damage event. The bottom-left hover panel and battle-log panel are built by `BattleScreen`.

Colors, ratio thresholds, hover distance, island marker radius, and velocity scale all come from `structural.debug` in `data/combat.json`.

### Combat Telemetry and Focus-Fire Tuning

`scripts/combat/combat_telemetry.gd` is a pure counter service fed by the existing combat events; it does not fork the damage pipeline. `ShipController` records hits, structural edge damage, sever events, detachments, and kills, and `BattleScreen` configures the service from `structural.telemetry` in `data/combat.json`. Per-engagement counters are:

- total hits, heavy hits (`>= structural.telemetry.heavy_damage_threshold`), and total damage dealt;
- per-edge damage and hit counts, plus the share held by the single most-damaged girder (overall and at first sever);
- time to first hit, time to first sever (with edge ID, material, and girder type), and time to kill;
- severed edge count and sections detached;
- heavy keel hits overall and before the first sever;
- debris fx counters (`spawned`, `despawned`, `peak_live`, `evictions`, live) recorded from the visual-only impact service, reported separately so fx-on/fx-off combat counters stay identical.

**Access:** press `F3` in battle (or `DEBUG [F3]`) to show the `COMBAT TELEMETRY [F3]` HUD panel alongside the tactical/structural overlay; press it again to hide the panel. The full report is always printed to the console at battle end and is available through `BattleScreen.get_telemetry_report_text()`.

**Scripted scenario:** run the focus-fire probe headless:

```powershell
& "E:\Video_Games\Godot_4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path . res://tests/focus_fire_probe.tscn
```

It spawns a stock Leviathan in the real battle screen, applies sustained fire from one real Rail Cannon (96 damage at 0.38 shots/s, 92% accuracy) at the upper mid-ship station, and reports the telemetry for steel and aluminum keels. Its second part compares equal-panel-mass single and double hulls.

#### Tuned Constants and Rationale

Tuning lives in `data/combat.json` `structural`, with hull durability in `data/hulls.json`:

| Constant | Before | After | Rationale |
| --- | ---: | ---: | --- |
| `penetration.edge_damage_retention` | 0.85 | 0.35 | Stops one bolt from smearing most of its energy across many girders. |
| `penetration.max_edges_per_impact` | (none) | 2 | Caps damage to the nearest two girders so sustained fire concentrates and can sever a member. |
| `geometry.aim_height_fractions` | (fixed 0.45) | `[0.6, -0.6]` | Cycles mount aim heights so upper and lower rails can both be hit and a transverse cut is reachable. |
| `detachment.separation_impulse` | 1.4 | 6.0 | Makes detached sections visibly separate at RTS camera distance. |
| `detachment.separation_spin_rad_per_sec` | 0.35 | 0.8 | Adds readable tumble to the detached piece. |
| `detachment.linear_damp` | 0.05 | 0.02 | Lets the section keep drifting after separation. |
| `telemetry.enabled` / `heavy_damage_threshold` | (none) | `true` / 70 | Defines "heavy" as weapon hits of 70+ raw damage and enables telemetry. |
| `defense.armor_mitigation_cap` | 0.75 | 0.5 | Keeps armor from stretching 2v2 capital fights past a playable window. |
| `base_hull` (Kestrel / Bastion / Leviathan) | 280 / 950 / 2200 | 1150 / 3900 / 8000 | Lets ships survive long enough for the 15–25 s keel-sever window and brings 2v2 resolutions into target. |

**Tuning target and achieved numbers.** The design target is a single heavy weapon severing a steel keel girder on a stock capital in **15–25 s** of sustained fire, with aluminum meaningfully faster, a double hull taking measurably more fire to reach the inner girder, and stock 2v2 fights resolving in roughly 15–30 s (corvette), 40–70 s (frigate), and 90–120 s (capital).

| Measurement | Result |
| --- | --- |
| Steel Leviathan keel `e014` (`steel keel_beam`), one Rail Cannon | **21.20 s**, 9 heavy keel hits before sever, 100% edge concentration |
| Aluminum Leviathan keel `e014` (`aluminum keel_beam`), same fire | **13.25 s**, 6 heavy keel hits, 100% concentration (37.5% faster) |
| Equal-panel-mass single vs. double hull, 12 × 96-damage shots (AP 30) | Inner girder first damaged on shot 1 vs. 2; severed on shot 4 vs. 6 (outer sever on shot 4 for both) |
| Leviathan 2v2 resolution | **107.6 s** deterministic / 110.65 s rendered GUI run |
| Bastion 2v2 resolution | **57.8 s** |
| Kestrel 2v2 resolution | **22.3 s** |
| Real rendered 2v2 first keel sever | `e014` `steel keel_beam` at **2.95 s** (multiple ships focusing the same station) |
| “HULL BREACH” detachment banner and focus assist | Shown on section detach; camera pans to off-screen detachments when the parent ship is on-screen/selected; battle log names `steel keel_beam`, weapon, and detached node IDs |

## Fixed Timestep and Order Latency

The battle simulation runs at a fixed **60 Hz** (`tick_rate: 60` in `data/combat.json`) and is decoupled from rendering:

- `BattleScreen._process(delta)` accumulates real frame time (clamped to `max_ticks_per_frame * tick_delta`), then calls `_simulation_step(1.0 / 60.0)` zero or more times per rendered frame. Excess catch-up backlog is dropped instead of spiraling.
- Every ship, mount, projectile, shield arc, formation anchor, and steering integrator advances only inside `_simulation_step`; `WeaponBolt` has no `_process` of its own.
- Hit rolls use `BattleScreen._rng`, seeded from `simulation.rng_seed` (1337). Ship orbit direction is drawn from the same seeded stream, so an identical order sequence produces the same simulation result.
- Pausing stops the accumulator and freezes the world. `advance_simulation(seconds)` steps the simulation deterministically without waiting for rendered frames and is used by the headless runtime suite.
- Orders are enqueued directly from `_unhandled_input` / command-card callbacks and take effect on the next fixed tick (at most 16.7 ms later). `Stop` zeroes velocity immediately, and issuing a direct order resets mount tracking at once. Perceived command latency stays well under the 100 ms target.

## Combat Data Schema

All combat tuning lives in `data/combat.json`; weapons declare their mount-specific fields in `data/components.json`.

`data/combat.json` sections:

- `simulation`: `tick_rate`, `max_ticks_per_frame`, `rng_seed`, arena bounds/grid, `arrival_radius`, and obstacle list (`id`, `position`, `radius`). Active battle spawn layouts live in `data/arenas.json` (`spawn_layouts`); the old `scenario` block remains only as a legacy compatibility field.
- `engagement`: standoff and minimum-range fractions, orbit/chase/approach/retreat/guard-return speed fractions, target-scan LOS penalty, and minimum retreat distance.
- `mount_classes`: named classes (`fixed_forward`, `turret`) with `label`, `yaw_limit_deg`, `pitch_limit_deg`, `traversal_deg_per_sec`, `tracking_tolerance_deg`, `acquire_time`, `acquiring_timeout`, and `rest_yaw_deg`.
- `fire_control`: `cooldown_state_time` for the Cooldown state.
- `damage_types`: per-type `shield_penetration`, `armor_penetration`, `shield_damage_multiplier`, and `armor_damage_multiplier`.
- `defense`: four `arcs` (`id`, `label`, `center_deg`, `width_deg`, `shield_share`, `armor_multiplier`), `armor_half_value`, `armor_mitigation_cap`, `shield_regen_delay`, `shield_flash_duration`, and `deflection` thresholds.
- `steering`: max acceleration, stop deceleration, arrival/slowdown radii and speed floor, neighbor radius, separation padding/radius weight, separation/cohesion/alignment/avoidance weights, obstacle lookahead/margin, and collision radius factor.
- `formations`: `default_template`, `footprint_clearance` (extra spacing beyond the largest member hull width/length), plus `templates` (`columns`, `spacing`, `row_spacing`, `cohesion`, `speed_factor`).
- `roe`: `default_stance`, `order`, and `states` with `label`, `acquire_range_multiplier`, `can_fire`, `retaliate_only`, `scan_idle/guard/attack_move/move`, `pursue_idle/guard/attack_move/move`, `guard_pursuit_radius`, `idle_leash_radius`, and `attack_move_pursuit_radius`.
- `debug`: tactical overlay arc radius/segments, shield radius factor, armor tick scale, order/formation marker radii, and steering vector scale.
- `structural`: edge integrity tuning (`per_strength_point`, girder/material multipliers, `overstress_multiplier`, fatigue modifier scale/cap, severing threshold, panel integrity/breach/destroyed ratios), penetration tuning (`armor_class_scale`, `ap_stop_ratio`, retention floor/cap, stopped damage, spaced-gap distance and AP cost, edge retention, breached-armor multiplier), OBB geometry envelopes, detachment physics (mass floor, separation impulse/spin, damping, collision layer/mask), `battle_log_max_lines`, and structural debug colors/scales.

Weapon entries in `data/components.json` add:

- `mount_class` (key into `mount_classes`)
- `traversal_deg_per_sec`, `tracking_tolerance_deg`
- `damage_type` (key into `damage_types`)
- `shield_penetration_bonus`, `armor_penetration_bonus`
- Optional per-module overrides: `yaw_limit_deg`, `pitch_limit_deg`, `acquire_time`, `acquiring_timeout`, `rest_yaw_deg`

`ShipCalculator.calculate_design()` (which delegates to `calculate_graph()`) combines these with hull, module, girder, material, and panel data to emit per-weapon mount specs plus aggregate `weapon_effective_dps`, `average_traversal_deg_per_sec`, `fixed_mount_count`, `turret_mount_count`, `defense_facings`, stress results, and budget usage. The shipyard displays effective DPS, turret/fixed traversal, directional armor, and max stress; the battle receives the identical stat dictionary.

## Tactical Debug Overlay

Press `F3` in battle (or the top-bar `DEBUG [F3]` button) to toggle the tactical and structural debug overlay. The overlay redraws every frame from live simulation state and pauses with the world. The same toggle also shows the `COMBAT TELEMETRY [F3]` HUD panel (documented under `Structural Combat > Combat Telemetry and Focus-Fire Tuning`). The shipyard's separate F3 overlay is documented under `Skeleton Shipbuilder > Shipyard Debug Overlay and Hover Readout`, and the battle structural layer is documented under `Structural Combat > Structural Debug Overlay and Hover`.

- **Firing arcs and mounts:** yaw gimbal arcs (`arc_preview_radius`, `arc_segments`), a vertical pitch gimbal span, the mount's current aim direction, and a target line to its tracked target. Mount colors follow the fire-control FSM: gray Idle, amber Acquiring, deliberate cyan Tracking, orange Firing, muted-green Cooldown.
- **Directional defenses:** shield arc rings colored from red (empty) to cyan (full), plus gold armor ticks scaled by each facing's mitigation.
- **Orders and waypoints:** diamond markers and path lines for queued orders, colored by order type (gold Move, crimson Attack, pale-gold Attack-Move, green Guard/Hold). Selected ships' order paths are drawn even when the full debug overlay is off.
- **Formations and steering:** gold formation slot diamonds and anchor-to-destination lines, orange obstacle rings, and steering arrows: green desired velocity, warm-white actual velocity, red separation, muted-green cohesion, gold alignment, mauve avoidance.
- **Structural state:** integrity-colored girder lines and bars, intact/breached/destroyed panel outlines, connectivity-island markers, and detached-section linear/angular velocity arrows.

The overlay uses `debug` values for tactical radii/vector scales and `structural.debug` values for structural colors, ratios, markers, hover distance, and detached velocity arrows from `data/combat.json`.

## Architecture

```text
data/
  hulls.json                  Hull bases, dimensions, legacy slot counts, stock identities
  components.json             Meter-dimensioned modules: dimensions, ports, raw stats, mount class, damage type, traversal, fuel/Isp
  combat.json                 Tick model, engagement, mounts, defenses, structural combat, impact_fx debris tuning, steering, formations, ROE, debug
  shipbuilding.json           Grid, part categories, hull budgets, girders/materials, ports, routing, fuel, stress, panels, visuals
  designs_stock.json          Read-only stock designs with nested v4 blueprints and resource links
  starter_templates.json      Start From modal tabs, labels, descriptions, and default Class Skeleton tab
  fleets_stock.json           Read-only stock fleets for sizes 2/3/4 plus Quick Battle selection
  arenas.json                 Default arena, mode descriptions, and N-ship spawn layouts for 2v2/3v3/4v4
  palette.json                Single source of truth for UI, ship, combat, team, and environment color tokens
  dry_dock.json               Dry-dock model id, camera, environment, lighting, materials, fixed rig, adaptive fixtures, placement preview, and limits
scripts/core/
  ship_catalog.gd             Autoload: parses JSON and exposes catalog queries
  game_state.gd               Autoload: legacy v2 saved-design compatibility and pending trial design
  roster_store.gd             Autoload: design/fleet persistence, migration, validation, compare, session, battle config
  ui_sfx.gd                   Autoload: procedural build SFX synthesis, UI bus, throttling, mute/volume, telemetry
  palette.gd                  PaletteData: palette JSON loader, token resolution, and required-reference validation
scripts/shipbuilding/
  part_definition.gd          Catalog part contract: dimensions, footprint cells, typed ports, mount type, stats
  part_catalog.gd             Catalog loader/normalizer, footprint-cell derivation, category and part queries
  ship_design.gd              Serializable blueprint v4 model
  skeleton_graph.gd           Grid snapping, node/edge/panel/module graph operations, stable IDs
  material_library.gd         Girder x material derivation, stress classification, panel properties
  connectivity_checker.gd     Core-rooted BFS connectivity and orphan detection
  placement_rule_engine.gd    Snap, port compatibility, footprint overlap, envelope, budgets, post-commit BFS, rejections
  resource_network.gd         Adjacent auto-connect, deterministic A* routing, manual links, blocked paths, delta-v
  load_solver.gd              Deterministic truss load solver, torque checks, fatigue hook
  panel_system.gd             Panel mass/armor/facing aggregation and combat-facing mapping
  module_mount_system.gd      Host-port resolution, meter module AABBs, combat hardpoint orientation, thrust vectors
  blueprint_serializer.gd     Deterministic v4 serialization, link records, and v1-v3 migration
  ship_calculator.gd          Graph stats, fuel/delta-v/connectivity, validation, mount metadata, facings
  stat_change_preview.gd      Read-only candidate-vs-current stat deltas using BlueprintCompiler/ShipCalculator
  shipyard_editor.gd          3D grid editor, orbital environment/dock host, placement ghost/snap dots, tools, undo/redo, debug overlay, hover readout
  shipyard_camera.gd          Orbit/pan/zoom, hero and orthographic presets, combined ship+dock fit
  dry_dock_builder.gd         AABB/keel-spine extraction, deterministic adaptive fixture solver, dry-dock data helpers
  dry_dock.gd                 OrbitalDryDock prefab: fixed rig geometry, adaptive fixture nodes, smoothstep pose animation
  orbital_environment.gd      WorldEnvironment, shader sky, lit planet/atmosphere, sun key and cool fill lights
  ship_visual_builder.gd      Shared graph-to-visual builder: meter-sized girders/panels/modules, joints, links, ports, silhouette, LOD
scripts/combat/
  ship_controller.gd          Component orchestrator: orders, ROE, motion, weapons, structural impacts, visuals
  structural_geometry.gd      Panel/edge OBB metrics, ray casts, nearest-hit sorting, hover edge picking
  structural_combat.gd        Pure graph state, AP/AC traversal, integrity/severing, BFS islands, events, logs
  combat_telemetry.gd         Per-engagement counters, fx counters, and formatted report over existing combat events
  debris_math.gd              Pure deterministic debris descriptors: hash sampling, cones, momentum inheritance, TTL/damping
  impact_effects.gd           BattleScreen-owned MultiMesh debris service: ring buffers, caps, TTL, sim-time heat cooling
  section_detacher.gd         Single service spawning detached-section RigidBody3D bodies
  detached_section.gd         Non-commandable detached rigid body with stats and independent destruction
  weapon_bolt.gd              Fixed-tick projectile travel and directional impact
  tactical_debug_overlay.gd   Live F3 overlay: arcs, defenses, orders, formations, steering, structure, islands, detached vectors
  rts_camera.gd               RTS camera pan, zoom, rotate, and middle-drag
  components/
    mount_component.gd        Per-mount arc/range/LOS gates, traversal lag, fire-control FSM
    defense_component.gd      Four shield arcs, armor facings, penetration, deflection, regen
    order_queue_component.gd  Order queue, preemption, append, cancel, preview, waypoints
    roe_component.gd          ROE state, scan/pursuit rules, retaliation latch
    steering_component.gd     Seek, arrive, separation, cohesion, alignment, avoidance, overlap
    formation_component.gd    Per-ship formation slot attachment
    formation_group.gd        Anchor movement, footprint-sized slots, arrival, attack-move hold
scripts/ui/
  main.gd                     Screen router: menu, shipyard, library, fleet roster, deploy, test sortie, battle
  main_menu_screen.gd         Entry menu, Test Sortie, Quick Battle, build-SFX controls, migration/session summary
  shipyard_screen.gd          Graph shipyard UI: design picker, stat preview, starter modal, SFX toggle, validation, CRUD, dirty prompts
  design_library_screen.gd    Full library grid, per-card Test Sortie, filters/sort, compare overlay, Start From modal, CRUD
  starter_template_modal.gd   Four-tab Start From modal: Class Skeleton, Stock Ship, Your Design, Empty
  test_sortie_screen.gd       Design/stock-enemy picker for the 1v1 Test Sortie entry point
  design_library_list.gd      Reusable searchable/filterable design picker for shipyard and fleet editor
  design_card.gd              Design card: live silhouette, stats, badge, favorite, compare, actions
  design_thumbnail.gd         SubViewport silhouette using the shared ShipVisualBuilder
  fleet_roster_screen.gd      Three-region fleet editor: library, slot cards, summary/validation/notes
  deploy_screen.gd            Fleet/enemy selection, mode-size gating, arena preview, Launch
  arena_preview.gd            Data-driven spawn-layout preview
  modal_dialog.gd             Reusable options/confirm/text modal
  battle_screen.gd            Fixed-tick loop, fleet/Test Sortie spawn, orders, HUD, parameterized result overlay, effects
  floating_panel.gd           Reusable draggable, resizable, collapsible, clamped, state-persisted panel
  selection_box.gd            Drag selection rectangle
  ui_theme.gd                 UiKit: loads shared industrial Theme, palette accessors, type-variation and spacing helpers
themes/
  industrial_theme.tres       Single squared industrial Godot Theme (all screens, states, type variations)
scenes/
  main.tscn                   Root scene
  drydock/
    dry_dock.tscn             Persistent fixed orbital dry-dock prefab (model orbital_dock_mk1)
    orbital_environment.tscn  Orbital sky, planet, atmosphere, sun key, and cool fill prefab
shaders/
  orbital_sky.gdshader        Procedural deep-space gradient and starfield
  orbital_planet.gdshader     Lit planet surface, cloud mottling, and terminator
  orbital_atmosphere.gdshader Rim/atmosphere glow shell
  impact_fx.gdshader          Shared MultiMesh debris shader: palette instance color, heat + fade custom data
assets/theme/                 Squared SVG theme icons (arrows, checkboxes, radios, spin arrows)
tests/
  smoke_test.gd               Data, formula, validation, preview, tactile, templates, structural, impact-fx, visual, palette, and roster checks (492)
  runtime_smoke.gd / .tscn    Graph shipyard, Test Sortie routing, preview, tactile, templates, network, camera, roster, deploy, GUI, and impact-fx paths (438)
  focus_fire_probe.gd / .tscn Scripted sustained heavy-weapon telemetry and single-vs-double-hull probe
  gui_verification.gd / .tscn Rendered GUI playthrough harness for shipyard and 2v2 verification captures
  fleet_gui_verification.gd / .tscn Interactive fleet-management click-through captures
  polish_gui_verification.gd / .tscn Interactive polish capture harness: palette, dry dock, camera presets, command card
  drydock_gui_verification.gd / .tscn Interactive dry-dock/restyle capture harness (22 checks, 12 captures)
  network_gui_verification.gd / .tscn Interactive network/port/scale/fleet click-through harness (11 checks, 8 captures)
  test_loop_gui_verification.gd / .tscn Windowed Test Sortie, stat-preview, tactile, and starter-template harness (35 checks, 18 captures)
  impact_gui_verification.gd / .tscn Windowed impact-feedback capture harness: breach, exit spall, destroy burst, keel sever, ricochet (5 checks, 5 captures)
CHANGELOG.md                  Milestone changelog
```

The important architectural rule is that **the shipyard, fleet summaries, and the battlefield consume the exact same graph-derived stats**. There is no hidden second copy of ship stats in the combat scene or roster. `RosterStore` owns `user://` IO, migration, stable IDs, validation, comparison, and fleet battle configs; UI screens call the store rather than touching files. `ShipController` receives the result of `ShipCalculator.calculate_design(...)` and uses it at runtime. The load solver, connectivity checker, panel aggregator, mount resolver, structural geometry, structural damage, and graph mutation routines are separate pure functions over the graph so they can be unit-tested deterministically. Combat behavior is split into small components (`MountComponent`, `DefenseComponent`, `OrderQueueComponent`, `ROEComponent`, `SteeringComponent`, `FormationComponent`) so `ship_controller.gd` coordinates rather than implements every rule; `SectionDetacher` owns detached rigid-body creation, and `battle_screen.gd` owns the fixed-tick loop, input, structural HUD/hover/log, and effects.

## Extending the Prototype

### Add a module

Add an object to `data/components.json` with:

- `id`, `name`, `category`, `description`
- `dimensions` in meters: `{ "width": ..., "height": ..., "depth": ... }` (grid footprint is derived as `ceil(dimensions / grid_unit)`)
- `mount_type`: `structural`, `weapon_mount`, or `sensor_mount`
- `ports`: typed mount/resource ports, each with `id`, `type`, `position` in meters, `normal`, and optional `capacity`
- `mass`, `crew`, `cost`, `build_time`
- `power_draw` or `power_generated`; engine `thrust`, `isp`, and `fuel_burn_rate`; fuel tank `fuel_capacity`
- Category fields: `thrust`, `shield_capacity`, `shield_regen`, `damage`, `fire_rate`, `range`, `accuracy`, `projectile_speed`, `color`, `armor`, `accuracy_bonus`, `range_bonus`, `hull_repair`, `shield_regen_bonus`, or `turn_rate_bonus`
- Weapon fields: `mount_class`, `traversal_deg_per_sec`, `tracking_tolerance_deg`, `damage_type`, `shield_penetration_bonus`, `armor_penetration_bonus`, plus optional `yaw_limit_deg`, `pitch_limit_deg`, `acquire_time`, `acquiring_timeout`, `rest_yaw_deg` overrides

Valid module categories are `reactor`, `engine`, `fuel_tank`, `shield`, `weapon`, `armor`, `crew`, `bridge`, `utility`, `hardpoint`, and `conduit`. The shipyard builds its parts tray and catalog groups from `data/components.json`, `data/shipbuilding.json` (`part_categories`), and `part_catalog.gd`; no UI or script maintains a hardcoded list. Port types, compatibility pairs, routing limits, conduit mass/cost, and fuel constants live under `port_types`, `port_compatibility`, `routing`, and `fuel` in `data/shipbuilding.json`.

### Add or retune combat data

- **Mount class:** add an entry under `mount_classes` in `data/combat.json` and reference it from a weapon's `mount_class`. Mounts read gimbal limits, traversal, tracking tolerance, and acquire timing from the class unless the module overrides them.
- **Damage type:** add an entry under `damage_types` with penetration and multiplier fields, then set `damage_type` on a weapon. `ShipCalculator` folds the type values and module bonuses into each weapon's `shield_penetration` and `armor_penetration`.
- **Defense arc:** add to `defense.arcs` with `center_deg`, `width_deg`, `shield_share`, and `armor_multiplier`. Keep the arcs full-circle and shield shares summing to 1.0; impact resolution picks the nearest arc center.
- **Structural combat:** tune edge integrity under `structural.integrity`, AP/AC and spaced-armor behavior under `structural.penetration`, ray envelopes under `structural.geometry`, detached-body motion under `structural.detachment`, and overlay/log limits under `structural.debug` and `structural.battle_log_max_lines`. Material/girder/panel physical properties stay in `data/shipbuilding.json`. Do not hardcode penetration or integrity constants in combat scripts.
- **Impact FX:** tune caps (`max_instances_global`, `max_instances_per_ship`), per-kind chunk/chip/spark/tracer counts, TTL/speed/cone/damping/spin ranges, caliber scale/clamps, heat-cool time, hash salt, scorch tint, and palette color tokens under top-level `impact_fx` in `data/combat.json`; optional per-weapon `debris_caliber` overrides live on component entries in `data/components.json`. Do not hardcode debris counts, speeds, or colors in `debris_math.gd` or `impact_effects.gd`.
- **Formation template:** add to `formations.templates` with `columns`, `spacing`, `row_spacing`, `cohesion`, and `speed_factor`. It appears automatically in the command-card formation selector. Slots expand to the largest member hull's width/length plus `formations.footprint_clearance`, but never shrink below the template's authored spacing.
- **ROE stance:** add to `roe.states` and to `roe.order`. Every stance must define `can_fire`, `retaliate_only`, `acquire_range_multiplier`, and the `scan_*` / `pursue_*` flags for `idle`, `guard`, `attack_move`, and `move`, plus the three pursuit radii.

### Add a hull

Add base stats to `data/hulls.json`, then add a graph budget and default frame to `data/shipbuilding.json`. `slots` and `default_loadout` in `hulls.json` remain the legacy v1 migration and stock-identity source; `default_frames` drives stock graph generation and legacy v1 migration into v4 blueprints:

```json
{
  "id": "example_frigate",
  "name": "Example-class Frigate",
  "default_name": "Example Line Ship",
  "role": "Escort",
  "description": "Short design note.",
  "base_cost": 3000,
  "base_mass": 260,
  "base_hull": 700,
  "base_armor": 8,
  "crew_base": 18,
  "crew_capacity": 80,
  "base_turn_rate": 38.0,
  "max_speed_cap": 24.0,
  "build_time": 32.0,
  "dimensions": { "width": 4.8, "height": 1.4, "length": 9.5 },
  "slots": { "reactor": 2, "engine": 2, "shield": 2, "weapon": 3, "armor": 2, "utility": 1 },
  "default_loadout": {
    "reactor_0": "fusion_core",
    "reactor_1": "fusion_core",
    "engine_0": "plasma_drive",
    "engine_1": "plasma_drive",
    "shield_0": "deflector_mk1",
    "shield_1": "deflector_mk1",
    "weapon_0": "pulse_laser",
    "weapon_1": "pulse_laser",
    "weapon_2": "plasma_battery",
    "armor_0": "ceramic_plating",
    "armor_1": "ceramic_plating",
    "utility_0": "targeting_uplink"
  }
}
```

Companion entry in `data/shipbuilding.json`:

```json
"hull_budgets": {
  "example_frigate": {
    "legacy_slots": 12,
    "max_nodes": 18,
    "max_edges": 30,
    "max_module_slots": 12,
    "max_mass": 1200.0,
    "max_cost": 14000
  }
},
"default_frames": {
  "example_frigate": {
    "stations": [-3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0],
    "half_height": 1.0,
    "vertical_every": 2,
    "outer_girder": "i_beam",
    "brace_girder": "cross_brace",
    "outer_material": "steel",
    "brace_material": "aluminum",
    "panel_material": "steel",
    "panel_thickness": 0.1,
    "structural_cut": { "enabled": true, "aft_stations": 1, "skip": "bottom" }
  }
}
```

The default frame generates the stock graph skeleton and panel layout, and its optional `bow_taper` array narrows early stations so stock ships do not read as plain rectangles. The optional `structural_cut` block omits one ring girder on a selected aft station so stock designs include a single-spar weak point that can be severed in the 2v2 trial; it affects generated stock frames only, not the graph model. Shipyard and battle visuals are built from the blueprint graph by `ShipVisualBuilder` using the data-driven profiles/treatments/module forms in `visuals`, so a new hull needs no mesh scene assets (only the `hull.dimensions` fallback for bars/camera framing). The graph stays authoritative for structure, mass, thrust, armor, mounted modules, and silhouette.

### Tune the simulation

- Derived formulas and validation live in `scripts/shipbuilding/ship_calculator.gd`; pure graph systems live in `skeleton_graph.gd`, `material_library.gd`, `connectivity_checker.gd`, `load_solver.gd`, `panel_system.gd`, `module_mount_system.gd`, and `blueprint_serializer.gd`. Combat graph functions live in `structural_geometry.gd` and `structural_combat.gd`; `section_detacher.gd` and `detached_section.gd` are the only scene-side detachment layer.
- All shipbuilding balance lives in `data/shipbuilding.json`: grid unit, hull budgets, girder types, material multipliers, stress thresholds/colors, panel geometry, physics warning thresholds, fatigue weights, construction rates, edge limits, mount normals, and default frames.
- All combat balance lives in `data/combat.json` and the weapon/hull entries in `data/components.json` and `data/hulls.json`: tick rate, engagement ranges/speeds, mount classes, damage types, defense arcs, structural integrity/penetration/detachment tuning, steering weights, formation templates, ROE tables, obstacles, spawns, and debug geometry scales.
- Scripts contain orchestration and visual/UI constants only; new balance values should go into data definitions.
- Camera defaults live in `scripts/combat/rts_camera.gd`.
- Shipyard and battle ships both render through the shared `scripts/shipbuilding/ship_visual_builder.gd`. `ShipyardEditor` owns only the grid, camera, selection, and debug overlay; `ShipController._build_graph_visuals()` and `SectionDetacher._build_visuals()` call the shared builder. Battle distance LOD re-runs the same builder at reduced detail. The builder is intentionally replaceable by real model scenes later.

Run `.\run.ps1 -Mode test` after changing data or formulas.

## Suggested Build Order

The prototype is a foundation, not the full game. The highest-leverage next steps are:

1. **Combat follow-through:** subsystem targeting, damage states/critical hits, missile lock and interception, fighter squadrons, richer formation shapes, and an enemy AI that uses ROE, attack-move, and formations.
2. **Shipbuilding depth:** hull mesh lofting, richer section/buckling/torsion physics, hardpoint-authored firing arcs, heat/cooling, internal layout, power distribution, crew roles, supplies, refit/upgrade paths, service-life/fatigue consequences, and design/fleet import/export.
3. **Strategic layer:** planets, economy, shipyard queues, logistics, tech progression, campaign persistence, and strategic AI.
4. **Content and polish:** original 3D models, combat VFX, combat/music audio, animations, tutorial, maps, mission objectives, and balance passes driven by automated match simulations.

## Known Prototype Limits

- There is no campaign, economy, strategic map, production queue, multiplayer, or full opponent AI commander yet. Fleet cost is displayed and summed but not enforced.
- Enemy fleets use the same per-ship Aggressive ROE; they do not issue queued orders, choose formations, or coordinate at fleet-command level.
- Simulation runs fixed 60 Hz steps without render interpolation; catch-up is capped at `max_ticks_per_frame`.
- Damage is directional by facing, and impacts now emit directional visual debris/spall plus shield/armor flash events; the remaining transient impact flash is still a simple sphere, per-facing shield state is shown through the F3 debug arcs and status totals, and debris is visual-only ballistic MultiMesh geometry with no collision, physics bodies, or gameplay effect.
- Weapons resolve hits through accuracy rolls with homing visual bolts; structural damage ray-casts the ship graph from the impact origin, but bolts still do not physically collide with world geometry or lead targets. There is no independent subsystem-targeting UI yet.
- There is no procedural hull mesh lofting; the shipyard and battle use the same graph-derived girder/panel/module primitive builder (`ShipVisualBuilder`), with data-driven profiles, panel slabs, module silhouettes, team tint, and an optional hull-silhouette fill.
- Interior compartment damage propagation beyond whole-section module disablement and bridge-module command authority are not implemented. Procedural debris fracturing exists only as the visual-only impact feedback described above (ballistic MultiMesh chunks/chips/sparks/tracers with no physics bodies or collision); detached sections remain single rigid bodies and surviving detached sections do not count toward victory. There is no subsystem/power-cascade simulation yet; the `impact_events` stream is the formal hook for a future milestone.
- Overstressed girders, net torque, and mass imbalance remain build-time warnings; overstress also reduces girder integrity in combat. Fatigue modifies effective integrity only and never causes failure by itself.
- Stock skeletons are filled to their node budget; use Start From -> `Class Skeleton` or delete stock nodes before expanding a stock frame.
- Ships use primitive procedural meshes. Procedural audio is limited to shipyard build UI cues and settings on the `UI` bus; there is no combat, environment, or music audio yet, and impact FX adds no combat audio, screen shake, camera nudge, or decals.
- Test Sortie is intentionally a sandbox 1v1 routing loop: there is no scoreboard, time trial, fleet composition, AI ally, or general 1v1 strategic mode. Its Dummy Target is a passive stock Bastion, not a separate damage model.
- The optional in-editor `vs. Stock` reference panel was deferred; the design-library Compare overlay remains the supported side-by-side comparison workflow.
- The dry dock is a fixed, deterministic primitive rig shared by every hull class; only its kinematic cradles, clamp arms, and end braces move to fit the current ship AABB/spine. Fixture poses are pure solver outputs with no physics bodies and never alter the ship blueprint, stats, validation, or combat. Individual dock pieces remain primitive approximations rather than authored hero meshes.
- `FloatingPanel` is currently applied only to the battle command card; the battle log and F3 telemetry panel remain fixed HUD elements.
- Fuel is a design-time resource: combat does not burn, refuel, or resupply fuel, and no strategic fuel logistics exist. Delta-v depends on connected fuel capacity and engine Isp.
- Resource connectivity is graph-theoretic (adjacent port pairing plus deterministic link routing). There is no per-part flow, priority, brownout, pipe-capacity, or real-time conduit simulation; aggregate power deficit remains the only blocking power-balance error.
- Conduit links and port markers are primitive colored line/marker visuals. They communicate routing and compatibility but are not authored cable meshes or animated flow effects.
- Balance and pacing are initial values intended for iteration, not final tuning.
- There is one arena (`Derelict Reach`) with data-driven spawn layouts for the supported mode sizes; there is no map selection.

## Tests

The headless test suite runs two scripts; a separate interactive GUI harness verifies the rendered surfaces and captures screenshots.

```powershell
.\run.ps1 -Mode test
```

- `tests/smoke_test.gd` — **492** data, formula, validation, preview, tactile, starter-template, structural, impact-fx, visual, palette, dry-dock, tuning, and roster checks (+24 over the previous 468): meter dimensions and grid footprint cells, port compatibility and rejection reasons, adjacent auto-connect, deterministic auto-route, connectivity validation, delta-v, fuel connectivity, read-only stat-preview deltas and verdicts, Test Sortie spawn layout and session round-trip, starter-template data, stock-design validation, blueprint v4 link round-trip, impact event schema completeness per interaction kind, DefenseComponent shield/deflect events, deterministic hash sampling, descriptor directionality, momentum inheritance, caliber clamps, TTL/range data, palette tokens, and telemetry fx counters.
- `tests/runtime_smoke.gd` — **438** end-to-end checks (+16 over the previous 422): non-adjacent reactor/weapon auto-routing, weapon rejection on a bare girder, blocked-link detection after structure deletion, save/load with links, fuel tank/engine connectivity, RMB+wheel placement-depth input, Test Sortie routing from all entry points and one-click relaunch, six-row stat preview, tactile cue events and throttling, starter-template creation, session persistence, real-hit debris spawning, two-MultiMesh draw-call budget, pause freeze, TTL despawn, per-ship cap eviction under sustained focus fire, zero extra RigidBody3D nodes, fx-on/off byte-identical log/telemetry/victory determinism, and F3/report fx counters.
- `tests/focus_fire_probe.gd` — scripted sustained Rail Cannon run now also prints `impact_fx` counters (`spawned`, `despawned`, `peak_live`, `evictions`, live, `by_kind`) for the steel and aluminum keel runs alongside the existing telemetry and hull-layer comparison.
- `tests/impact_gui_verification.gd` / `.tscn` — windowed GUI harness run with `Godot_v4.7.2-stable_win64.exe`: **5 checks, 0 failed, 5 captures** under `.userdata/captures/impact_01_panel_breach.png`, `impact_02_penetration_spall.png`, `impact_03_destroy_burst.png`, `impact_04_keel_sever.png`, and `impact_05_ricochet.png`, plus `.userdata/captures/impact_gui_verification_report.json` with per-scenario fx counters, descriptor-math timing, and fixed-tick/render frame-time stats.
- `tests/test_loop_gui_verification.gd` / `.tscn` — windowed harness run with `Godot_v4.7.2-stable_win64.exe`: **35 checks, 0 failed, 18 captures** under `.userdata/captures/test_loop_*.png`, with `.userdata/captures/test_loop_gui_report.json` and `.userdata/test_loop_gui_stdout.log` / `test_loop_gui_stderr.log`. Covers menu, shipyard, and design-library Test Sortie entry, the picker, battle, victory/defeat, Battle Log, one-click Try Again (scripted relaunch latency 256 ms), Edit Design, Return to Menu, stat preview and commit clearing, place/connect/deny/validation/hover cues, throttle suppression, UI bus settings, per-part flash IDs, all four starter tabs, and created-design editability. Screenshots cannot capture audio; the harness records `UiSfx.sound_fired` telemetry instead.
- `tests/network_gui_verification.gd` / `.tscn` — interactive GUI harness run with `Godot_v4.7.2-stable_win64.exe`: **11 checks, 0 failed, 8 captures** under `.userdata/captures/network_gui_*.png` and `.userdata/captures/network_gui_verification_report.json`. Covers stock Leviathan scale, meter-size comparisons, yellow power and orange fuel conduits, NETWORK/PORTS toggles, port hover markers, bare-girder weapon rejection, delta-v/connectivity stats, fleet roster, and deploy.
- `tests/drydock_gui_verification.gd` / `.tscn` — earlier interactive GUI harness run with `Godot_v4.7.2-stable_win64.exe`: **22 checks, 0 failed, 12 captures** under `.userdata/captures/drydock_*.png`, covering the restyled main menu, design library and compare overlay, fleet roster, deploy, Kestrel and Leviathan in the same persistent dock, placement preview, unsaved modal, battle HUD, F3 overlay, and post-battle screen. The harness also audits every visited surface for per-control stylebox overrides and rounded corners.
- Earlier GUI harnesses from the restyle milestone: `polish_gui_verification` passed **20 checks, 0 failed, 15 captures**; `fleet_gui_verification` passed **50 checks, 0 failed, 29 captures**; and the legacy `gui_verification` playthrough completed to a finished battle report with 11 detachment events.

The windowed harness is a scripted verification pass, not a human feel playtest. A manual playtest is still required to judge whether the impact debris reads well at RTS camera distance and whether the Test Sortie iteration loop feels tight. The optional in-editor `vs. Stock` reference panel was deferred; the design-library Compare overlay remains the supported side-by-side comparison workflow.

## Changelog

See `CHANGELOG.md`. Latest entry: 0.11.0 Physical impact feedback and deterministic debris (impact event stream, pure debris math, MultiMesh impact FX service, panel scorch tint, fx telemetry, and new formula/runtime/GUI verification); no voxels, physics-body debris, combat audio, screen shake, or subsystem cascades were added.
