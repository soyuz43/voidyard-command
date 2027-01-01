# Engagement Scale And Arena Resolution

`data/arenas.json` is the single source of spatial engagement scale. Each arena
declares `engagement_scale` (small modes **k=1**; capital modes under
`capital_spawn_rules` use **k=10**, tunable in the 8-12 band) and `half_y`
(volume half-height; **default 0** on the small arena = planar reference slab).
`capital_spawn_rules` declares base `half_y: 100.0`, so resolved capital arenas
get **`half_y = 100 * k = 1000 m`** (volume half extents **3400 / 1000 / 2000 m**).
`arena_for_records()` resolves the capital layouts for hulls over the length
threshold and multiplies arena half extents (`half_x`, `half_y`, `half_z`) and
spawn separations by k. `BattleScreen._apply_arena_bounds()` pushes the same
transform through `RosterStore.build_engagement_scaled_combat_config()` before
ships spawn (and writes resolved `half_y` into `simulation.arena_half_y`):
simulation extents/grid/arrival, obstacle positions and radii, scenario spawns,
steering acceleration/arrival/slowdown/padding/lookahead/obstacle margin,
formation spacing/clearance, pursuit/acquisition (sensor) radii, ship max
speed/accel, weapon ranges and projectile speeds, camera distance/far/pan bounds,
and debug overlay radii all scale together. Turn rates (rad/s after `deg_to_rad`
of the deg/s `turn_rate` stat) stay unscaled so turning circles scale with the
engagement, and ship geometry, structural ray ranges, damage, fire rates, and RNG
are untouched. Small modes take the k=1 identity path and stay byte-identical.

## Vertical Semantics (`half_y`)

- **Volume:** the arena's `half_x` / `half_y` / `half_z` after `arena_for_records()`
  and `_apply_arena_bounds()` (i.e. already multiplied by `engagement_scale`).
  Ships read these through `simulation.arena_half_*` and clamp all three extents
  every tick in `ShipController._clamp_point` (and `_clamp_destination`).
- **`half_y = 0`:** planar slab. Y is forced to `+0.0` on clamp and on orders
  (`move`, `attack_move`, `guard`, `hold_position` including hold's current-position
  y), altitude drag cannot enter altitude mode, AI altitude doctrine returns before
  touching state, and ships never pitch (`rotation.x = 0`, roll `0`). Steering with
  all y inputs 0 is bit-for-bit identical to the pre-3D planar math (`var_to_bytes`
  equality, canonical `+0.0` y, no cross-products in planar steering paths).
- **`half_y > 0`:** genuine 3D volume. Orders, target acquisition, pursuit, guard
  anchors, weapon range gates, 3D sphere LOS, formation anchors, and steering
  resolve in 3D. Capital modes use `half_y = 1000 m` resolved by default; custom
  small-mode arenas may set their own `half_y > 0` at k=1.

## What Scales vs. What Never Scales

Scaled by k (spatial quantities):
- `orders.altitude_sensitivity` (world m per vertical drag pixel), `altitude_disc_radius`,
  `altitude_label_pixel_size`, `altitude_label_height_offset`, `altitude_field_step`.
- `ai_commander.min_vertical_offset`.
- Obstacle and spawn positions: 2-element `[x, z]` positions map to `(x, 0, z)` and
  scale x and z; additive 3-element `[x, y, z]` positions (or `Vector3`) scale all
  three components by k (`extract_spawn_points` and `_scale_spawn_layout`).

Never scaled by k (screen, angular, ratio, or tick values):
- `orders.altitude_drag_threshold_px` (screen pixels) and `altitude_disc_segments`.
- `camera.pitch_min_deg` / `camera.pitch_max_deg` (default 5°–85°), `camera.orbit_sensitivity`,
  `camera.pitch_key_speed_deg`. Angles and angular rates never scale by k.
- `ai_commander.evaluation_interval_ticks` and fractions (`min_half_y_fraction`,
  `sensor_range_fraction`, `climb_band_fraction`).

## Battle Camera And Opening Framing

The `camera` block in `data/combat.json` makes the tactical camera data-driven
(`fov`, `near`/`far`, default/min/max distance, pan bounds/margin, zoom steps,
`pitch_min_deg` 5 / `pitch_max_deg` 85, `orbit_sensitivity` 0.006, `pitch_key_speed_deg` 60).
Its bounds expand to the resolved arena. Default pitch is still **60°**, default
distance is `116 * k`, and km-scale bounds are unchanged. `Alt+MMB` orbit and `R`/`F`
pitch keys clamp pitch to `[pitch_min_deg, pitch_max_deg]`; plain `MMB` pan, `WASD`
pan, `Q`/`E` yaw, and wheel zoom are unchanged. The camera pan target remains on the
reference plane `y = 0` (`_clamp_target` keeps `target.y = 0`) — a camera readability
convention, not a constraint on ship y. When `half_y > 0`, `ArenaPreview` on
`DeployScreen` draws the slab elevation strip from the resolved capital `half_y`
(so Pennant previews now show `SLAB +/-1000 m`); `half_y = 0` arenas draw the exact
zero-depth planar slab as before.

## Missile Flight And Debug Arrow Scales

`WeaponBolt` keeps flight time invariant under the transform: its 260 m travel
reference and 20 m/s speed floor scale by `engagement_scale` (speed itself is
already scaled), so a 78 u/s missile's k=10 780 m/s shot flies ~3380 m before
expiry rather than stopping at ~1950 m short of a 2201.6 m six-sensor missile
range. In the F3 debug overlay `steering_vector_scale` stays unscaled for world
velocity arrows (already in scaled m/s, avoiding k^2 growth) while unit-length
steering directions use a separate `steering_direction_scale = scale * k`.

For recorded tuning measurements at k=1 and k=10 and scale-specific limits, see [`BALANCE_AND_LIMITS.md`](BALANCE_AND_LIMITS.md). 3D combat interims are listed in [`COMBAT_SYSTEMS.md`](COMBAT_SYSTEMS.md) and [`BALANCE_AND_LIMITS.md`](BALANCE_AND_LIMITS.md).
