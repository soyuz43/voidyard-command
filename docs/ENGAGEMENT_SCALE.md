# Engagement Scale And Arena Resolution

`data/arenas.json` is the single source of spatial engagement scale. Each arena
declares `engagement_scale` (small modes **k=1**; capital modes under
`capital_spawn_rules` use **k=10**, tunable in the 8-12 band) and a 3D-ready
`half_y` (default **0**, a planar slab). `arena_for_records()` resolves the
capital layouts for hulls over the length threshold and multiplies the arena
half extents, spawn separations, and `half_y` by k. `BattleScreen._apply_arena_bounds()`
then pushes the same transform through `RosterStore.build_engagement_scaled_combat_config()`
before ships spawn: simulation extents/grid/arrival, obstacle positions and
radii, scenario spawns, steering acceleration/arrival/slowdown/padding/lookahead/obstacle
margin, formation spacing/clearance, pursuit/acquisition (sensor) radii, ship
max speed/accel, weapon ranges and projectile speeds, camera distance/far/pan
bounds, and debug overlay radii all scale together. Turn rates (rad/s) stay
unscaled so turning circles scale with the engagement, and ship geometry,
structural ray ranges, damage, fire rates, and RNG are untouched. Small modes
take the k=1 identity path and stay byte-identical.

The `camera` block in `data/combat.json` makes the tactical camera data-driven
(`fov`, `near`/`far`, default/min/max distance, pan bounds/margin, zoom steps).
Its bounds expand to the resolved arena. After spawning, `BattleScreen` fits
the opening view to the resolved player fleet spawns via `RtsCamera.frame_points()`:
the target centers on their centroid and distance zooms out from the configured
default only when needed (1v1 keeps `116*k` and places the blue hull at viewport
center; 4v4 frames all four blue hulls instead of leaving the outer wings off
screen). The capital spawn layout is the original formation shape scaled to 0.45
in base data so the k=10 staging is clear of hulls at 1v1-4v4 and already inside
scaled sensor/weapon range. The stock carrier's data `thrust_multiplier` (7.0)
raises its base speed from ~0.21 to ~1.50 u/s (~15 u/s at k=10), so it can
actually transit and maneuver in the km-scale arena.

`WeaponBolt` keeps flight time invariant under the transform: its 260 m travel
reference and 20 m/s speed floor scale by `engagement_scale` (speed itself is
already scaled), so a 78 u/s missile's k=10 780 m/s shot flies ~3380 m before
expiry rather than stopping at ~1950 m short of a 2201.6 m six-sensor missile
range. In the F3 debug overlay `steering_vector_scale` stays unscaled for world
velocity arrows (already in scaled m/s, avoiding k^2 growth) while unit-length
steering directions use a separate `steering_direction_scale = scale * k`.

Movement remains planar this session: ships clamp `y=0` even when `half_y` is
declared, and `ArenaPreview` draws the slab (a zero-depth planar slab for
`half_y=0`, a front elevation strip for nonzero `half_y`). `DeployScreen`
configures its `ArenaPreview` with `arena_for_records()` resolved from both
selected fleets' design records, so Pennant selections show the resolved
capital bounds and scaled layout. 3D movement/orders and the 6-arc defense
conversion are the next milestones.

For recorded tuning measurements at k=1 and k=10 and scale-specific limits, see [`BALANCE_AND_LIMITS.md`](BALANCE_AND_LIMITS.md).
