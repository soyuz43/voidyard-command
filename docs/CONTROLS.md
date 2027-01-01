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
| Right click ground / enemy | Move in formation / attack |
| `Ctrl` + right click ground | Attack-move |
| Shift + right click | Queue order instead of preempting |
| `C` | Show/hide command card (state persisted) |
| `G` / `H` / `X` / `Backspace` | Guard / Hold / Stop / cancel last queued order |
| `1`–`5` | ROE: Aggressive / Defensive / Stand Ground / Hold Fire / Return Fire |
| `P` / `F3` / `Esc` | Pause / debug + telemetry overlay / clear selection |
| Command card `SEAL`/`UNSEAL` (toggle) | Seal the selected ship's at-risk compartment bulkheads, or reopen them when already sealed (restores gas exchange and crew/DC transit; logs each step) |
| Command card `VENT` (hold-to-confirm) | Emergency vent the selected ship's at-risk compartment to vacuum through an online `vent_hatch` (irreversible; logs the vent and pressure drop) |
| WASD or arrows / Q E / wheel / middle-drag | Pan / rotate / zoom / drag-pan |

Command card supports header drag, edge/corner resize, collapse (`-`/`+`), reset, and `C` hide/show.

### Navigation / Library / Roster

| Input / control | Action |
| --- | --- |
| `Esc` / `< BACK` / `< MENU` | Backtrack or dirty Save/Discard/Cancel prompt |
| `Ctrl+S` / `Ctrl+D` / `F2` / `Delete` | Save / duplicate / rename / delete active design or fleet |
| `Compare` | 2–3 design side-by-side stats; green better than first selection |
| `TEST SORTIE` | Pick a design and stock enemy for 1v1 battle |
