extends RefCounted

## Runtime verification for 3D battlespace movement, orders, altitude gesture,
## camera orbit/pitch, formations at altitude, AI altitude doctrine, and
## half_y=0 planar byte-identical regression. Runs inside runtime_smoke.tscn
## where autoloads are active.

const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const AltitudeOrderScript = preload("res://scripts/combat/altitude_order.gd")

static func run(main, check_fn: Callable) -> void:
	await _check_motion_combat_formation_and_camera(main, check_fn)
	await _check_3d_regressions(main, check_fn)
	await _check_planar_half_y_zero_regression(main, check_fn)
	await _check_ai_altitude_and_3d_replay(main, check_fn)
	# Leave main in a clean unpaused shipyard state for subsequent suites.
	_tree().paused = false
	main._show_shipyard()
	await _tree().process_frame
	await _tree().process_frame

static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree

static func _record_id() -> String:
	return "stock_kestrel_corvette"

static func _make_custom_arena(half_y: float, half_xz: float = 160.0) -> Dictionary:
	var arena: Dictionary = RosterStore.get_arena("default_arena").duplicate(true)
	arena.erase("capital_spawn_rules")
	arena["engagement_scale"] = 1.0
	arena["half_x"] = half_xz
	arena["half_z"] = half_xz
	arena["half_y"] = half_y
	return arena

static func _open_arena_battle(main, arena: Dictionary, mode_size: int, design_id: String) -> Node:
	var record: Dictionary = RosterStore.get_design_record(design_id)
	if record.is_empty():
		record = RosterStore.get_design_record(_record_id())
	var slots_p: Array = []
	var slots_e: Array = []
	for i in range(mode_size):
		slots_p.append(record.duplicate(true))
		slots_e.append(record.duplicate(true))
	var config := {
		"ok": true,
		"mode_size": mode_size,
		"arena_id": "default_arena",
		"arena": arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "B3D Player",
		"enemy_fleet_name": "B3D Enemy",
		"player_slots": slots_p,
		"enemy_slots": slots_e,
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true,
		"enemy_passive": true
	}
	main._show_battle_config(config)
	_tree().paused = true
	await _tree().process_frame
	await _tree().process_frame
	return main._current_screen

static func _park(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	ship.global_position = point
	ship.rotation = Vector3(0.0, yaw, 0.0)
	ship.velocity = Vector3.ZERO
	ship.angular_velocity = Vector3.ZERO
	ship.max_speed = 0.0
	ship.sensor_range = 0.0
	ship.set_roe_stance("hold_fire")
	ship.order_queue.clear()

static func _mouse_press(screen_pos: Vector2, button_index: MouseButton, modifiers: Dictionary = {}) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = true
	event.position = screen_pos
	event.global_position = screen_pos
	event.alt_pressed = bool(modifiers.get("alt", false))
	event.ctrl_pressed = bool(modifiers.get("ctrl", false))
	event.shift_pressed = bool(modifiers.get("shift", false))
	return event

static func _mouse_release(screen_pos: Vector2, button_index: MouseButton, modifiers: Dictionary = {}) -> InputEventMouseButton:
	var event := _mouse_press(screen_pos, button_index, modifiers)
	event.pressed = false
	return event

static func _mouse_motion(screen_pos: Vector2, relative: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = screen_pos
	event.global_position = screen_pos
	event.relative = relative
	return event

static func _esc_event() -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.physical_keycode = KEY_ESCAPE
	key.pressed = true
	return key

static func _check_motion_combat_formation_and_camera(main, check_fn: Callable) -> void:
	var half_y := 60.0
	var battle = await _open_arena_battle(main, _make_custom_arena(half_y, 90.0), 2, _record_id())
	if battle == null or not is_instance_valid(battle) or battle._player_ships.size() < 2 or battle._enemy_ships.size() < 2:
		check_fn.call(false, "3D motion runtime battle stages with at least 2 ships per side.")
		return
	battle.set_impact_fx_enabled(false)
	var p0: ShipController = battle._player_ships[0]
	var p1: ShipController = battle._player_ships[1]
	var e0: ShipController = battle._enemy_ships[0]
	var e1: ShipController = battle._enemy_ships[1]
	_park(p1, Vector3(-70.0, 0.0, 70.0))
	_park(e0, Vector3(-75.0, 0.0, -75.0))
	_park(e1, Vector3(75.0, 0.0, -75.0))

	check_fn.call(
		battle._arena_half_y == half_y and absf(float(battle._simulation_config.get("arena_half_y", 0.0)) - half_y) < 0.001
		and absf(p0._arena_half_y - half_y) < 0.001,
		"Custom arena half_y reaches screen, simulation config, and ship movement bounds (half_y=%.1f)." % half_y
	)

	# 1. Climb toward an over-volume +y order: clamps destination to half_y, pitches nose up, roll=0, turn-rate bounds.
	_park(p0, Vector3(0.0, 0.0, 20.0), 0.0)
	p0.max_speed = float(p0.stats.get("max_speed", 10.0))
	p0.turn_rate = float(p0.stats.get("turn_rate", 30.0))
	p0.sensor_range = 0.0
	p0.set_roe_stance("hold_fire")
	var move_order := p0.issue_move(Vector3(0.0, half_y * 4.0, 20.0))
	check_fn.call(
		absf(float((move_order.get("position", Vector3.ZERO) as Vector3).y) - half_y) < 0.0001
		and absf(p0._clamp_point(Vector3(0.0, half_y * 3.0, 0.0)).y - half_y) < 0.0001
		and absf(p0._clamp_point(Vector3(0.0, -half_y * 3.0, 0.0)).y + half_y) < 0.0001,
		"Altitude orders and _clamp_point clamp to ±half_y on move and both signs of half-extents."
	)
	var dt: float = battle._tick_delta
	var max_turn_step := deg_to_rad(p0.turn_rate) * dt
	var saw_pitch_up := false
	var max_yaw_step_ratio := 0.0
	var max_pitch_step_ratio := 0.0
	var roll_nonzero := false
	var all_within_half_y := true
	var peak_y := 0.0
	for tick in range(900):
		var prev_rot := p0.rotation
		battle.advance_simulation(1.0 / 60.0)
		peak_y = maxf(peak_y, p0.global_position.y)
		if p0.rotation.x > deg_to_rad(2.0):
			saw_pitch_up = true
		if absf(p0.rotation.z) > 0.000001:
			roll_nonzero = true
		if absf(p0.global_position.y) > half_y + 0.0001:
			all_within_half_y = false
		var yaw_step := absf(wrapf(p0.rotation.y - prev_rot.y, -PI, PI))
		var pitch_step := absf(p0.rotation.x - prev_rot.x)
		max_yaw_step_ratio = maxf(max_yaw_step_ratio, yaw_step / maxf(max_turn_step, 0.000001))
		max_pitch_step_ratio = maxf(max_pitch_step_ratio, pitch_step / maxf(max_turn_step, 0.000001))
		if p0.get_current_order().is_empty():
			break
	check_fn.call(
		saw_pitch_up and peak_y > half_y * 0.5 and all_within_half_y and not roll_nonzero
		and p0.get_current_order().is_empty() and absf(p0.global_position.y - half_y) < 6.0,
		"Ship ordered to +y pitches nose up, climbs, and completes near +half_y without leaving the volume (peak y=%.1f)." % peak_y
	)
	check_fn.call(
		max_yaw_step_ratio <= 1.02 and max_pitch_step_ratio <= 1.02 and not roll_nonzero,
		"3D yaw and pitch steps stay within turn-rate rad/s limit per tick and roll stays zero (ratios %.3f/%.3f)." % [max_yaw_step_ratio, max_pitch_step_ratio]
	)
	# Outward y velocity at the ceiling is zeroed once clamped.
	p0.global_position = Vector3(0.0, half_y - 0.05, 0.0)
	p0.velocity = Vector3(0.0, 40.0, 0.0)
	p0._apply_motion_and_facing(dt, Vector3(0.0, 40.0, 0.0), Vector3.UP)
	check_fn.call(p0.global_position.y <= half_y and p0.velocity.y <= 0.0, "Velocity integration above half_y clamps position at half_y and zeroes outward vertical velocity.")

	# Dive to -half_y with negative pitch.
	p0.issue_stop()
	p0.global_position = Vector3(0.0, 0.0, 20.0)
	p0.rotation = Vector3.ZERO
	p0.velocity = Vector3.ZERO
	p0.issue_move(Vector3(0.0, -half_y * 3.0, 20.0))
	var saw_negative_pitch := false
	for tick in range(900):
		battle.advance_simulation(dt)
		if p0.rotation.x < -deg_to_rad(2.0):
			saw_negative_pitch = true
		if p0.get_current_order().is_empty():
			break
	check_fn.call(saw_negative_pitch and absf(p0.global_position.y + half_y) < 6.0, "Ship ordered down dives with negative pitch and reaches -half_y band.")

	# Attack-move, guard, hold all accept and clamp y.
	p0.issue_stop()
	p0.global_position = Vector3(10.0, 25.0, 10.0)
	p0.velocity = Vector3.ZERO
	var am := p0.issue_attack_move(Vector3(15.0, 200.0, -15.0))
	var gd := p0.issue_guard(Vector3(12.0, -200.0, 12.0), true)
	var hd := p0.issue_hold_position(true, Vector3(8.0, 50.0, 8.0))
	var hd_self := p0.issue_hold_position(true)
	p0.global_position.y = half_y + 5.0
	var hd_clamped := p0.issue_hold_position(true)
	check_fn.call(
		absf(float((am.get("position", Vector3.ZERO) as Vector3).y) - half_y) < 0.001
		and absf(float((gd.get("position", Vector3.ZERO) as Vector3).y) + half_y) < 0.001
		and absf(float((hd.get("position", Vector3.ZERO) as Vector3).y) - 50.0) < 0.001
		and absf(float((hd_self.get("position", Vector3.ZERO) as Vector3).y) - 25.0) < 0.001
		and absf(float((hd_clamped.get("position", Vector3.ZERO) as Vector3).y) - half_y) < 0.001,
		"Attack-move, guard, and hold orders accept y, hold current altitude, and clamp y to ±half_y."
	)
	p0.issue_stop()

	# 2. Structural rays on a pitched hull + 4-arc defense interim for a vertical hit.
	p0.rotation = Vector3(deg_to_rad(24.0), deg_to_rad(38.0), 0.0)
	p0.velocity = Vector3.ZERO
	var state: Dictionary = p0.structural_state
	var h_dim := float((p0.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var local_origin := Vector3(1.73, h_dim * 0.45 + 0.61, -25.0)
	var local_target := Vector3(0.41, h_dim * 0.45 - 0.23, 0.0)
	var world_origin: Vector3 = p0.to_global(local_origin)
	var world_target: Vector3 = p0.to_global(local_target)
	var world_dir := (world_target - world_origin).normalized()
	var local_ray: Array = p0.to_local_ray(world_origin, world_dir)
	var local_dir_expected := (local_target - local_origin).normalized()
	var direct_local_hits: Array = StructuralGeometryScript.cast_ray(
		state.get("edge_metrics", {}), state.get("panel_metrics", {}), state.get("panel_state", {}), state.get("active_edge_ids", {}),
		local_origin, local_dir_expected, 100.0
	)
	var mapped_local_hits: Array = StructuralGeometryScript.cast_ray(
		state.get("edge_metrics", {}), state.get("panel_metrics", {}), state.get("panel_state", {}), state.get("active_edge_ids", {}),
		local_ray[0], local_ray[1], 100.0
	)
	var ray_transform_ok: bool = (local_ray[0] as Vector3).distance_to(local_origin) < 0.001 and (local_ray[1] as Vector3).dot(local_dir_expected) > 0.99999
	var ray_match: bool = ray_transform_ok and not direct_local_hits.is_empty() and not mapped_local_hits.is_empty()
	if ray_match:
		ray_match = str(direct_local_hits[0].get("id", "")) == str(mapped_local_hits[0].get("id", "")) and absf(float(direct_local_hits[0].get("distance", 0.0)) - float(mapped_local_hits[0].get("distance", -1.0))) < 0.05
	check_fn.call(
		ray_match and absf(p0.rotation.z) < 0.000001,
		"Structural rays cast through to_local_ray resolve identically on a pitched (yaw+pitch) hull."
	)
	var vertical_hit: Dictionary = p0.apply_damage(20.0, p0.global_position + Vector3(0.0, 8.0, 0.0), Vector3.DOWN, "kinetic", {}, null, p0.global_position + Vector3(0.0, 40.0, 0.0))
	check_fn.call(
		["fore", "starboard", "aft", "port"].has(str(vertical_hit.get("arc", ""))) and p0.defense.arcs.size() == 4,
		"Impact from directly above keeps resolving through the interim 4-arc defense convention (arc=%s)." % str(vertical_hit.get("arc", ""))
	)

	# 3. 3D weapon range gate and pitch gimbal limits on pitched hulls.
	p0.rotation = Vector3.ZERO
	_park(p0, Vector3(0.0, 0.0, 20.0), 0.0)
	_park(e0, Vector3(0.0, 20.0, 20.0), 0.0)
	p0.set_roe_stance("aggressive")
	p0._refresh_defense_mirror()
	var mount: MountComponent = p0.mount_components[0]
	var range_m := maxf(mount.range, 10.0)
	# Horizontal distance = 0.5*range (< range), vertical offset = 0.95*range -> 3D distance = 1.07*range (> range).
	e0.global_position = Vector3(0.0, 0.95 * range_m, 20.0 + 0.5 * range_m)
	p0._update_weapons(0.1, e0)
	var gated_by_3d_range := not mount.target_in_range
	# Bring within 3D range (horizontal 0.3*range, vertical 0.2*range -> ~0.36*range) but level hull out of pitch arc if pitch limit < vertical angle.
	e0.global_position = Vector3(0.0, 0.6 * range_m, 20.0)
	p0._update_weapons(0.1, e0)
	var in_range_after := mount.target_in_range
	check_fn.call(gated_by_3d_range and in_range_after, "Weapon range gate uses 3D distance (horizontal inside range but 3D outside is out of range).")

	# Level hull with target overhead: mount pitch gimbal blocks fire while hull stays un-pitched (max_speed=0).
	mount.reset_tracking("test_reset")
	p0.issue_attack(e0)
	p0._on_order_preempted(false) # order already active; ensure clean tracking
	p0.order_queue.clear()
	p0.global_position = Vector3(0.0, 0.0, 20.0)
	p0.rotation = Vector3.ZERO
	p0.velocity = Vector3.ZERO
	p0.max_speed = 0.0
	for i in range(120):
		p0._simulation_attack(dt, {"target": e0})
	var shots_level: int = mount.total_shots
	var out_of_arc_level := not mount.target_in_arc and mount.pitch_limit_rad < deg_to_rad(85.0)
	var pitch_limit_expected := deg_to_rad(float(mount.spec.get("pitch_limit_deg", rad_to_deg(mount.pitch_limit_rad))))
	# Restore thrust and attack: hull pitches toward target so the target enters the existing pitch gimbal and fires.
	p0.max_speed = float(p0.stats.get("max_speed", 10.0))
	e0.set_roe_stance("hold_fire")
	var hull_before_hp := e0.hull_hp + e0.shield_hp
	for i in range(360):
		p0._simulation_attack(dt, {"target": e0})
	var pitch_limit_preserved := absf(mount.pitch_limit_rad - pitch_limit_expected) < 0.0001
	var shots_3d: int = mount.total_shots
	check_fn.call(
		(out_of_arc_level and shots_level == 0) and shots_3d > shots_level and pitch_limit_preserved and p0.rotation.x > deg_to_rad(10.0),
		"Overhead target is blocked by existing pitch gimbal on a level hull, then hull pitches up and fires within unchanged gimbal limits."
	)
	p0.order_queue.clear()

	# 4. Detachment inherits 3D motion (pure rotational cross-term + live detachment from a rising pitched ship).
	var parent_basis := Basis.from_euler(Vector3(deg_to_rad(22.0), deg_to_rad(35.0), 0.0))
	var pv := Vector3(3.0, 14.0, -5.0)
	var av := Vector3(0.4, 0.9, -0.3)
	var p_origin := Vector3(5.0, 10.0, 5.0)
	var pivot_world := p_origin + parent_basis * Vector3(2.0, 1.0, -3.0)
	var det_pure: Dictionary = StructuralCombatScript.compute_detached_motion(pv, av, p_origin, pivot_world, parent_basis, Vector3(1.0, 0.0, 0.0), p0.combat_config, 0)
	var expected_inherit: Vector3 = pv + av.cross(pivot_world - p_origin)
	var expected_sep_dir := (parent_basis * Vector3(1.0, 0.0, 0.0)).normalized()
	check_fn.call(
		(det_pure.get("inherited_linear_velocity", Vector3.ZERO) as Vector3).distance_to(expected_inherit) < 0.0001
		and absf((det_pure.get("inherited_linear_velocity", Vector3.ZERO) as Vector3).y - pv.y) > 0.01
		and (det_pure.get("separation_velocity", Vector3.ZERO) as Vector3).normalized().distance_to(expected_sep_dir) < 0.001,
		"compute_detached_motion inherits 3D linear + rotational velocity and pitched-basis separation direction."
	)

	# Live detachment on the proven Bastion sever fixture with a pitched, upward-moving hull.
	var live_det_info := await _live_vertical_detachment_check(main)
	check_fn.call(
		bool(live_det_info.get("spawned", false)) and float(live_det_info.get("inherited_y", 0.0)) > 5.0 and bool(live_det_info.get("basis_pitched", false)) and bool(live_det_info.get("inherit_exact", false)),
		"Live detached section from a pitched climbing hull inherits vertical linear velocity and pitched basis (inherited vy=%.2f)." % float(live_det_info.get("inherited_y", 0.0))
	)
	# Return to a clean paused custom 3D battle for the remaining formation, gesture, and camera checks.
	battle = await _open_arena_battle(main, _make_custom_arena(half_y, 90.0), 2, _record_id())
	battle.set_impact_fx_enabled(false)
	p0 = battle._player_ships[0]
	p1 = battle._player_ships[1]
	e0 = battle._enemy_ships[0]
	e1 = battle._enemy_ships[1]

	# 5. Formation translates horizontal template to anchor altitude (runtime arrival).
	_park(p0, Vector3(-12.0, 10.0, 30.0))
	_park(p1, Vector3(12.0, 10.0, 30.0))
	_park(e0, Vector3(-60.0, 0.0, -60.0))
	_park(e1, Vector3(60.0, 0.0, -60.0))
	p0.max_speed = float(p0.stats.get("max_speed", 10.0))
	p1.max_speed = float(p1.stats.get("max_speed", 10.0))
	p0.set_roe_stance("hold_fire")
	p1.set_roe_stance("hold_fire")
	var members: Array[ShipController] = [p0, p1]
	battle._set_selection(members)
	var formation_dest := Vector3(0.0, 45.0, -10.0)
	battle._issue_group_ground_order(members, formation_dest, false, false)
	var groups: Array = battle.get_formation_groups()
	if not groups.is_empty():
		var group = groups[groups.size() - 1]
		var offsets_horizontal := true
		for offset in group.get_slot_offsets():
			if absf(float((offset as Vector3).y)) > 0.000001:
				offsets_horizontal = false
		battle.advance_simulation(14.0)
		var arrived_3d: bool = group.arrived
		var slots_at_altitude := is_equal_approx(float(group.destination.y), 45.0) and absf(float(group.anchor.y) - 45.0) < 0.001
		for i in range(group.get_slot_offsets().size()):
			if absf(float(group.slot_target(i).y) - 45.0) > 0.001:
				slots_at_altitude = false
		var near_slots_3d: bool = p0.global_position.distance_to(group.slot_target(0)) < 5.0 and p1.global_position.distance_to(group.slot_target(1)) < 5.0
		var slot_ys_preserved := absf(p0.global_position.y - 45.0) < 5.0 and absf(p1.global_position.y - 45.0) < 5.0
		check_fn.call(slots_at_altitude and arrived_3d and near_slots_3d and slot_ys_preserved and offsets_horizontal, "Formation translates horizontal template to y=45, anchor arrives in 3D, and members settle at altitude (p0=%s p1=%s anchor=%s arrived=%s)." % [str(p0.global_position), str(p1.global_position), str(group.anchor), str(arrived_3d)])
	else:
		check_fn.call(false, "Formation group created for altitude order.")

	# 6. Altitude gesture state machine: threshold, guide + readout, release commit, Esc cancel, modifier/enemy audit, command card field.
	# Production _unhandled_input ignores mouse orders while the tree is paused; unpause for this synchronous input block only.
	_tree().paused = false
	_park(e0, Vector3(0.0, 0.0, -35.0))
	_park(e1, Vector3(60.0, 0.0, -60.0))
	_park(p1, Vector3(50.0, 0.0, 50.0))
	p0.issue_stop()
	p0.global_position = Vector3(0.0, 5.0, 25.0)
	p0.velocity = Vector3.ZERO
	battle._set_selection(members)
	battle._camera.target = Vector3.ZERO
	battle._camera.yaw = deg_to_rad(20.0)
	battle._camera.pitch = deg_to_rad(55.0)
	battle._camera.distance = 95.0
	battle._camera._update_camera()

	var press_screen: Vector2 = battle._camera.unproject_position(Vector3(-25.0, 0.0, 12.0))
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT))
	var gs0: Dictionary = battle.get_altitude_gesture_state()
	check_fn.call(bool(gs0.get("pending", false)) and not bool(gs0.get("altitude_mode", true)) and p0.get_current_order().is_empty(), "RMB press on ground starts pending gesture without issuing an order on press.")

	battle._unhandled_input(_mouse_motion(press_screen + Vector2(8.0, -12.0), Vector2(8.0, -12.0)))
	check_fn.call(not bool(battle.get_altitude_gesture_state().get("altitude_mode", true)), "Vertical drag below data-driven threshold stays planar mode (no altitude disc).")

	var drag_point := press_screen + Vector2(0.0, -80.0)
	battle._unhandled_input(_mouse_motion(drag_point, Vector2(0.0, -80.0)))
	var gs1: Dictionary = battle.get_altitude_gesture_state()
	check_fn.call(
		bool(gs1.get("altitude_mode", false)) and float(gs1.get("altitude_y", 0.0)) > 0.0
		and bool(gs1.get("guide_visible", false)) and bool(gs1.get("guide_label_visible", false))
		and bool(gs1.get("hud_label_visible", false)) and int(gs1.get("guide_segments", 0)) > 50
		and str(gs1.get("guide_label", "")).contains("Y =") and str(gs1.get("hud_label", "")).contains("Y ="),
		"Altitude mode shows vertical guide, altitude disc, Label3D numeric y readout, and HUD numeric readout."
	)
	battle._unhandled_input(_mouse_release(drag_point, MOUSE_BUTTON_RIGHT))
	var gs2: Dictionary = battle.get_altitude_gesture_state()
	var committed_y := float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y)
	check_fn.call(
		not bool(gs2.get("pending", true)) and not bool(gs2.get("altitude_mode", true)) and not bool(gs2.get("guide_visible", true))
		and committed_y > 0.0 and int(gs2.get("commit_count", 0)) == 1,
		"Releasing RMB in altitude mode commits the 3D destination with y and hides guide visuals (y=%.1f)." % committed_y
	)

	# Huge vertical drags clamp committed y to ±half_y.
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT))
	battle._unhandled_input(_mouse_motion(press_screen + Vector2(0.0, -100000.0)))
	battle._unhandled_input(_mouse_release(press_screen + Vector2(0.0, -100000.0), MOUSE_BUTTON_RIGHT))
	var top_y := float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y)
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT))
	battle._unhandled_input(_mouse_motion(press_screen + Vector2(0.0, 100000.0)))
	battle._unhandled_input(_mouse_release(press_screen + Vector2(0.0, 100000.0), MOUSE_BUTTON_RIGHT))
	var bottom_y := float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y)
	check_fn.call(absf(top_y - half_y) < 0.001 and absf(bottom_y + half_y) < 0.001, "Gesture altitudes beyond the arena slab clamp committed order y to ±half_y.")

	# Esc cancels altitude gesture cleanly, preserves selection, swallows matching release.
	p0.issue_stop()
	var cancel_before := int(battle.get_altitude_gesture_state().get("cancel_count", 0))
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT))
	battle._unhandled_input(_mouse_motion(press_screen + Vector2(0.0, -70.0)))
	check_fn.call(bool(battle.get_altitude_gesture_state().get("altitude_mode", false)), "Pre-cancel gesture enters altitude mode.")
	battle._unhandled_input(_esc_event())
	var gs_esc: Dictionary = battle.get_altitude_gesture_state()
	battle._unhandled_input(_mouse_release(press_screen + Vector2(0.0, -70.0), MOUSE_BUTTON_RIGHT))
	var gs_after_rel: Dictionary = battle.get_altitude_gesture_state()
	check_fn.call(
		not bool(gs_esc.get("altitude_mode", true)) and bool(gs_esc.get("cancelled", false))
		and not bool(gs_esc.get("guide_visible", true)) and int(gs_esc.get("cancel_count", 0)) == cancel_before + 1
		and p0.get_current_order().is_empty() and battle._selected_ships.has(p0)
		and p0.get_current_order().is_empty() and not bool(gs_after_rel.get("pending", true)),
		"Esc cancels altitude gesture (no order committed, guide hidden, selection preserved) and release is a no-op."
	)
	# Esc with no gesture still clears selection as before.
	battle._unhandled_input(_esc_event())
	check_fn.call(battle._selected_ships.is_empty(), "Esc with no altitude gesture retains its clear-selection binding.")

	# RMB-enemy attack never enters altitude drag (even after large motion); Ctrl+RMB attack-move and Shift queue work.
	_park(p1, Vector3(50.0, 0.0, 50.0))
	battle._set_selection(members)
	var enemy_screen: Vector2 = battle._camera.unproject_position(e0.global_position + Vector3.UP * 0.5)
	var picked = battle._ship_at_screen_position(enemy_screen)
	if picked != e0:
		# Aim camera straight at e0 so screen pick is unambiguous.
		battle._camera.target = Vector3(0.0, 0.0, 0.0)
		battle._camera.distance = 70.0
		battle._camera._update_camera()
		enemy_screen = battle._camera.unproject_position(e0.global_position)
		picked = battle._ship_at_screen_position(enemy_screen)
	battle._unhandled_input(_mouse_press(enemy_screen, MOUSE_BUTTON_RIGHT))
	battle._unhandled_input(_mouse_motion(enemy_screen + Vector2(0.0, -150.0)))
	battle._unhandled_input(_mouse_release(enemy_screen + Vector2(0.0, -150.0), MOUSE_BUTTON_RIGHT))
	check_fn.call(
		picked == e0 and str(p0.get_current_order().get("type", "")) == "attack"
		and not bool(battle.get_altitude_gesture_state().get("altitude_mode", true)) and not bool(battle.get_altitude_gesture_state().get("pending", true)),
		"RMB press on an enemy issues Attack immediately and never enters altitude mode despite subsequent vertical drag."
	)
	p0.issue_stop()
	p1.issue_stop()

	# Ctrl+RMB click -> planar attack-move; Ctrl+RMB drag -> altitude attack-move; Shift+RMB -> queued.
	battle._camera.target = Vector3.ZERO
	battle._camera.distance = 95.0
	battle._camera._update_camera()
	press_screen = battle._camera.unproject_position(Vector3(-25.0, 0.0, 12.0))
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT, {"ctrl": true}))
	battle._unhandled_input(_mouse_release(press_screen, MOUSE_BUTTON_RIGHT, {"ctrl": true}))
	check_fn.call(str(p0.get_current_order().get("type", "")) == "attack_move" and absf(float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y)) < 0.001, "Ctrl+RMB click commits planar attack-move with y=0.")
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT, {"ctrl": true}))
	battle._unhandled_input(_mouse_motion(press_screen + Vector2(0.0, -50.0)))
	battle._unhandled_input(_mouse_release(press_screen + Vector2(0.0, -50.0), MOUSE_BUTTON_RIGHT, {"ctrl": true}))
	check_fn.call(str(p0.get_current_order().get("type", "")) == "attack_move" and float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y) > 0.0, "Ctrl+RMB vertical drag commits altitude attack-move with y > 0.")

	var q_before: int = p0.order_queue.size()
	battle._unhandled_input(_mouse_press(press_screen, MOUSE_BUTTON_RIGHT, {"shift": true}))
	battle._unhandled_input(_mouse_motion(press_screen + Vector2(0.0, -40.0)))
	battle._unhandled_input(_mouse_release(press_screen + Vector2(0.0, -40.0), MOUSE_BUTTON_RIGHT, {"shift": true}))
	check_fn.call(
		p0.order_queue.size() == q_before + 1
		and float((p0.order_queue.orders[p0.order_queue.size() - 1].get("position", Vector3.ZERO) as Vector3).y) > 0.0,
		"Shift+RMB altitude drag appends a queued 3D order instead of preempting the active order."
	)

	# Command card ALTITUDE field commits an accessible altitude Move (and Enter handler).
	battle._last_ground_order_point = Vector3(6.0, 0.0, -8.0)
	battle._altitude_spin.value = 40.0
	battle._issue_altitude_field_order(false)
	var field_first_y := float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y)
	battle._altitude_spin.value = half_y * 4.0
	var via_append: Vector3 = battle._issue_altitude_field_order(true)
	battle._altitude_spin.value = 20.0
	battle._on_altitude_spin_submitted("20")
	check_fn.call(
		absf(field_first_y - 40.0) < 0.001 and absf(via_append.y - half_y) < 0.001
		and absf(float((p0.get_current_order().get("position", Vector3.ZERO) as Vector3).y) - 20.0) < 0.001
		and p0.order_queue.size() == 1 and float(battle._altitude_spin.max_value) == half_y,
		"Command card ALTITUDE SpinBox + MOVE Y (preempt/Shift queue) and Enter issue altitude orders clamped to ±half_y."
	)

	# Order paths in 3D with drop-lines to the plane on the selected ship's debug overlay.
	battle._set_selection(members)
	p0.issue_stop()
	p0.issue_move(Vector3(5.0, 20.0, 10.0))
	p0.issue_move(Vector3(-8.0, 40.0, -5.0), true)
	battle._debug_overlay.refresh()
	check_fn.call(
		bool(battle._debug_overlay._order_instance.visible) and int(battle._debug_overlay.get_3d_debug_state().get("drop_lines", 0)) >= 1,
		"Selected ships render 3D order waypoint paths with drop-lines to the reference plane."
	)
	# Clear selection so normal F3 off leaves waypoint overlay idle.
	battle._clear_selection()

	# 7. Camera orbit/pan/pitch clamp, Q/E/wheel unchanged, R/F keys via Input.parse_input_event, and binding audit.
	await _check_camera_runtime(battle, check_fn)
	_tree().paused = true

	get_tree_safe_unpause_and_back(main)
	await _tree().process_frame
	await _tree().process_frame

static func get_tree_safe_unpause_and_back(main) -> void:
	_tree().paused = false
	main._show_main_menu()

static func _check_camera_runtime(battle, check_fn: Callable) -> void:
	var cam = battle._camera
	var cfg_cam: Dictionary = battle.get_combat_config().get("camera", {})
	cam.pitch_min_deg = float(cfg_cam.get("pitch_min_deg", 5.0))
	cam.pitch_max_deg = float(cfg_cam.get("pitch_max_deg", 85.0))
	cam.pitch_by_degrees(0.0)
	cam.pitch = deg_to_rad(60.0)
	cam._update_camera()
	var max_rad := deg_to_rad(cam.pitch_max_deg)
	var min_rad := deg_to_rad(cam.pitch_min_deg)

	# Alt+MMB orbit via camera _unhandled_input.
	cam._unhandled_input(_mouse_press(Vector2(700.0, 450.0), MOUSE_BUTTON_MIDDLE, {"alt": true}))
	var orbit_started: bool = bool(cam._orbit_dragging) and not bool(cam._pan_dragging)
	var yaw_before: float = cam.yaw
	cam._unhandled_input(_mouse_motion(Vector2(700.0, 450.0), Vector2(40.0, -20000.0)))
	var high_clamped: bool = absf(cam.pitch - max_rad) < 0.0001 and absf(cam.yaw - yaw_before) > 0.01
	cam._unhandled_input(_mouse_motion(Vector2(700.0, 450.0), Vector2(0.0, 20000.0)))
	var low_clamped: bool = absf(cam.pitch - min_rad) < 0.0001
	cam._unhandled_input(_mouse_release(Vector2(700.0, 450.0), MOUSE_BUTTON_MIDDLE))
	check_fn.call(
		orbit_started and high_clamped and low_clamped and not bool(cam._orbit_dragging) and not bool(cam._pan_dragging),
		"Alt+MMB orbit engages orbit mode and clamps camera pitch between data-driven 5° and 85°."
	)

	# Plain MMB pan kept and leaves yaw/pitch unchanged.
	cam.pitch = deg_to_rad(60.0)
	cam._update_camera()
	var target_before: Vector3 = cam.target
	var yaw_pan: float = cam.yaw
	var pitch_pan: float = cam.pitch
	cam._unhandled_input(_mouse_press(Vector2(700.0, 450.0), MOUSE_BUTTON_MIDDLE))
	var pan_mode_ok: bool = bool(cam._pan_dragging) and not bool(cam._orbit_dragging)
	cam._unhandled_input(_mouse_motion(Vector2(725.0, 435.0), Vector2(25.0, -15.0)))
	cam._unhandled_input(_mouse_release(Vector2(725.0, 435.0), MOUSE_BUTTON_MIDDLE))
	check_fn.call(
		pan_mode_ok and cam.target.distance_to(target_before) > 0.1
		and absf(cam.yaw - yaw_pan) < 0.0001 and absf(cam.pitch - pitch_pan) < 0.0001 and cam.target.y == 0.0,
		"Plain MMB drag still pans the camera horizontally and leaves yaw and pitch unchanged."
	)

	# Wheel zoom still works after orbit.
	cam.distance = 90.0
	cam._update_camera()
	cam._unhandled_input(_mouse_press(Vector2(700.0, 450.0), MOUSE_BUTTON_WHEEL_UP))
	check_fn.call(cam.distance < 90.0 and cam.distance >= cam.min_distance, "Mouse wheel zoom still adjusts camera distance after orbit/pan.")

	# R / F pitch keys and Q/E yaw through Input state + camera _process.
	cam.pitch = deg_to_rad(60.0)
	cam._update_camera()
	_send_key(KEY_R, true)
	var r_held := Input.is_key_pressed(KEY_R)
	cam._process(1.0)
	var r_after: float = float(cam.pitch)
	cam._process(10.0)
	var r_max_clamped: bool = absf(cam.pitch - max_rad) < 0.0001
	_send_key(KEY_R, false)
	var r_released := not Input.is_key_pressed(KEY_R)

	cam.pitch = deg_to_rad(60.0)
	cam._update_camera()
	_send_key(KEY_F, true)
	cam._process(1.0)
	var f_after: float = float(cam.pitch)
	cam._process(10.0)
	var f_min_clamped: bool = absf(cam.pitch - min_rad) < 0.0001
	_send_key(KEY_F, false)
	var f_released := not Input.is_key_pressed(KEY_F)

	check_fn.call(
		r_held and r_after > deg_to_rad(60.0) and r_max_clamped and r_released
		and f_after < deg_to_rad(60.0) and f_min_clamped and f_released,
		"Pitch keys R (up toward max pitch) and F (down toward min pitch) work and clamp cleanly without sticking."
	)

	cam.yaw = 0.0
	cam._update_camera()
	_send_key(KEY_Q, true)
	cam._process(0.5)
	var q_yaw: float = cam.yaw
	_send_key(KEY_Q, false)
	_send_key(KEY_E, true)
	cam._process(0.5)
	var e_yaw: float = cam.yaw
	_send_key(KEY_E, false)
	check_fn.call(q_yaw < 0.0 and e_yaw > q_yaw and not Input.is_key_pressed(KEY_Q) and not Input.is_key_pressed(KEY_E), "Q/E camera yaw bindings are unchanged alongside R/F pitch.")

	# Binding audit: R/F absent from all battle hotkeys and absent from every InputMap action.
	var battle_reserved: Array = [
		KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT,
		KEY_Q, KEY_E, KEY_P, KEY_F3, KEY_C, KEY_ESCAPE,
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_G, KEY_H, KEY_X, KEY_BACKSPACE
	]
	var inputmap_conflicts: Array[String] = []
	for action in InputMap.get_actions():
		for input_event in InputMap.action_get_events(action):
			if input_event is InputEventKey:
				var key_ev := input_event as InputEventKey
				var unmodified: bool = not key_ev.ctrl_pressed and not key_ev.alt_pressed and not key_ev.meta_pressed
				if unmodified and (key_ev.keycode == KEY_R or key_ev.keycode == KEY_F or key_ev.physical_keycode == KEY_R or key_ev.physical_keycode == KEY_F):
					inputmap_conflicts.append(str(action))
	check_fn.call(
		not battle_reserved.has(KEY_R) and not battle_reserved.has(KEY_F) and inputmap_conflicts.is_empty(),
		"Binding audit: R/F pitch keys collide with no battle hotkey and no InputMap action (0 conflicts)."
	)

static func _send_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

static func _check_3d_regressions(main, check_fn: Callable) -> void:
	var half_y := 5.0
	var half_xz := 80.0
	var battle = await _open_arena_battle(main, _make_custom_arena(half_y, half_xz), 2, _record_id())
	if battle == null or not is_instance_valid(battle) or battle._player_ships.size() < 2:
		check_fn.call(false, "3D regression arena stages.")
		return
	battle.set_impact_fx_enabled(false)
	var p0: ShipController = battle._player_ships[0]
	var p1: ShipController = battle._player_ships[1]

	# Issue 1: opaque PlaneMesh must not occlude ships/bolts below y = -1.25.
	var plane_found := false
	var plane_hidden := true
	for child in battle._world.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh is PlaneMesh:
			plane_found = true
			if (child as MeshInstance3D).visible:
				plane_hidden = false
	check_fn.call(plane_found and plane_hidden, "3D arena hides the opaque reference PlaneMesh while retaining its see-through grid.")

	# Issue 3: y=0 rocks in a half_y>0 volume draw as full spheres matching LOS/steering.
	var rock_3d_ok := false
	for obstacle in battle._obstacles:
		if str(obstacle.get("id", "")) != "derelict_alpha":
			continue
		var rock_pos: Vector3 = obstacle.get("position", Vector3.ZERO)
		var rock_radius := float(obstacle.get("radius", 0.0))
		for child in battle._world.get_children():
			if not (child is MeshInstance3D):
				continue
			var instance := child as MeshInstance3D
			if not (instance.mesh is SphereMesh):
				continue
			var sphere := instance.mesh as SphereMesh
			if absf(sphere.radius - rock_radius) > 0.001:
				continue
			if instance.position.distance_to(rock_pos) < 0.001 and is_equal_approx(sphere.height, rock_radius * 2.0) and instance.scale.is_equal_approx(Vector3.ONE):
				rock_3d_ok = true
	check_fn.call(rock_3d_ok, "3D arena renders a y=0 obstacle as a full sphere rather than a flattened slab rock.")

	# Issue 4: no opening centroid sentinel masquerading as a ground order; wing fallback uses current centroid.
	var initially_unset: bool = battle._last_ground_order_point == null
	_park(p0, Vector3(-18.0, 0.0, 20.0))
	_park(p1, Vector3(12.0, 1.0, 25.0))
	var wing_selection: Array[ShipController] = [p1]
	battle._set_selection(wing_selection)
	battle._last_ground_order_point = null
	battle._altitude_spin.value = 12.0
	var wing_destination: Vector3 = battle._issue_altitude_field_order(false)
	check_fn.call(initially_unset and wing_destination.distance_to(Vector3(12.0, half_y, 25.0)) < 0.001, "Before any ground order, MOVE Y targets the current selected wing/fleet centroid X/Z rather than an opening midpoint.")

	# Issue 2: focus on the real ALTITUDE LineEdit blocks pan, yaw, and pitch keys.
	var cam = battle._camera
	cam.target = Vector3(3.0, 0.0, -4.0)
	cam.yaw = 0.2
	cam.pitch = deg_to_rad(55.0)
	cam._update_camera()
	var line_edit: LineEdit = battle._altitude_spin.get_line_edit()
	if line_edit != null:
		line_edit.grab_focus()
	# Use non-cancelling pan keys only so a missing guard would visibly pan.
	var keys: Array[Key] = [KEY_RIGHT, KEY_UP, KEY_Q, KEY_R]
	for key in keys:
		_send_key(key, true)
	var target_before: Vector3 = cam.target
	var yaw_before: float = cam.yaw
	var pitch_before: float = cam.pitch
	cam._process(0.25)
	var focus_guard_ok: bool = line_edit != null and cam.target.distance_to(target_before) < 0.000001 and absf(cam.yaw - yaw_before) < 0.000001 and absf(cam.pitch - pitch_before) < 0.000001
	for key in keys:
		_send_key(key, false)
	if line_edit != null:
		line_edit.release_focus()
	cam._process(0.1)
	check_fn.call(focus_guard_ok and not Input.is_key_pressed(KEY_RIGHT) and not Input.is_key_pressed(KEY_Q) and not Input.is_key_pressed(KEY_R), "ALTITUDE LineEdit focus blocks arrow/WASD pan and Q/E/R/F camera controls until focus leaves.")

	# Issue 5: zero-thrust drift path zeroes outward y velocity at both vertical bounds.
	_park(p0, Vector3(0.0, half_y - 0.05, 30.0))
	p0.velocity = Vector3(2.0, 30.0, 0.0)
	p0._apply_motion_and_facing(battle._tick_delta, Vector3.ZERO, Vector3.ZERO)
	var ceiling_ok: bool = p0.global_position.y <= half_y and absf(p0.velocity.y) < 0.000001 and p0.velocity.x > 0.0
	_park(p0, Vector3(0.0, -half_y + 0.05, 30.0))
	p0.velocity = Vector3(2.0, -30.0, 0.0)
	p0._apply_motion_and_facing(battle._tick_delta, Vector3.ZERO, Vector3.ZERO)
	var floor_ok: bool = p0.global_position.y >= -half_y and absf(p0.velocity.y) < 0.000001 and p0.velocity.x > 0.0
	check_fn.call(ceiling_ok and floor_ok, "No-thrust drift clamps to ceiling/floor and clears outward velocity.y while preserving lateral drift.")

	# Issue 6: cramped half_y=5 over stock derelict_alpha (y=0, r=4.5) must escape sideways, not clamp back inside.
	var obstacle_center := Vector3(-33.0, 0.0, -8.0)
	var clearance := 4.5 + float(battle._combat_config.get("steering", {}).get("obstacle_margin", 2.2)) + p0.visual_radius * float(battle._combat_config.get("steering", {}).get("ship_collision_radius_factor", 0.35))
	var individual_ok := true
	for requested_y in [100.0, -100.0]:
		var dest: Vector3 = p0._clamp_destination(Vector3(obstacle_center.x, requested_y, obstacle_center.z))
		var order: Dictionary = p0.issue_move(Vector3(obstacle_center.x, requested_y, obstacle_center.z))
		var order_pos: Vector3 = order.get("position", Vector3.INF)
		for candidate in [dest, order_pos]:
			if absf(candidate.y) > half_y + 0.00001 or absf(candidate.x) > half_xz + 0.00001 or absf(candidate.z) > half_xz + 0.00001 or candidate.distance_to(obstacle_center) < clearance - 0.0001:
				individual_ok = false
	_park(p1, Vector3(10.0, 0.0, 30.0))
	_park(p0, Vector3(-10.0, 0.0, 30.0))
	var group_members: Array[ShipController] = [p0, p1]
	var group_dest: Vector3 = battle._issue_group_ground_order(group_members, Vector3(obstacle_center.x, 100.0, obstacle_center.z), false, false)
	var group_ok: bool = absf(group_dest.y) <= half_y + 0.00001 and absf(group_dest.x) <= half_xz + 0.00001 and absf(group_dest.z) <= half_xz + 0.00001 and group_dest.distance_to(obstacle_center) >= clearance and Vector2(group_dest.x - obstacle_center.x, group_dest.z - obstacle_center.z).length() > 1.0
	check_fn.call(individual_ok and group_ok, "Cramped half_y destination clamp and group-order projection escape obstacle sideways inside ±half_y.")

	_tree().paused = false
	main._show_main_menu()
	await _tree().process_frame
	await _tree().process_frame

static func _check_planar_half_y_zero_regression(main, check_fn: Callable) -> void:
	var run_on: Dictionary = await _run_planar_fixture(main, true)
	var run_off: Dictionary = await _run_planar_fixture(main, false)
	check_fn.call(
		bool(run_on.get("y_zero_exact", false)) and bool(run_on.get("orders_clamped", false))
		and bool(run_on.get("moved", false)) and int(run_on.get("ai_orders", -1)) == 0
		and bool(run_on.get("plane_visible", false)),
		"half_y=0 arena clamps every y-bearing order to y=+0.0, never leaves y=0, and keeps the opaque reference plane visible."
	)
	check_fn.call(
		str(run_on.get("hash", "")) == str(run_off.get("hash", "")) and not str(run_on.get("hash", "")).is_empty(),
		"half_y=0 arena trajectory/orders/mount/wreck hash is byte-identical between impact_fx enabled and disabled runs (hash=%s)." % str(run_on.get("hash", "")).left(16)
	)

static func _run_planar_fixture(main, fx_enabled: bool) -> Dictionary:
	main._show_battle_config(RosterStore.get_quick_battle_config())
	_tree().paused = true
	await _tree().process_frame
	await _tree().process_frame
	var battle = main._current_screen
	battle.set_impact_fx_enabled(fx_enabled)
	var plane_visible := false
	for child in battle._world.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh is PlaneMesh and (child as MeshInstance3D).visible:
			plane_visible = true
	var p0: ShipController = battle._player_ships[0]
	var p1: ShipController = battle._player_ships[1]
	var e0: ShipController = battle._enemy_ships[0]
	var e1: ShipController = battle._enemy_ships[1]
	var all_ships: Array = [p0, p1, e0, e1]
	var starts := [Vector3(-14.0, 0.0, 28.0), Vector3(14.0, 0.0, 28.0), Vector3(-12.0, 0.0, -28.0), Vector3(16.0, 0.0, -28.0)]
	for i in range(all_ships.size()):
		var s: ShipController = all_ships[i]
		s.global_position = starts[i]
		s.rotation = Vector3(0.0, 0.0 if s.team == 0 else PI, 0.0)
		s.velocity = Vector3.ZERO
		s.angular_velocity = Vector3.ZERO
	var y_zero_exact: bool = float(battle._arena_half_y) == 0.0
	var orders_clamped := true
	var first_move := p0.issue_move(Vector3(10.0, 45.0, 6.0))
	if var_to_bytes((first_move.get("position", Vector3.ZERO) as Vector3).y) != var_to_bytes(0.0):
		orders_clamped = false
	p1.issue_move(Vector3(-10.0, -35.0, 6.0))
	e0.issue_attack(p0)
	var members: Array[ShipController] = [p0, p1]
	var component: Dictionary = Catalog.get_component("rail_cannon")
	var profile := {"shield_penetration": 0.5, "armor_penetration": 120.0, "shield_damage_multiplier": 1.0, "armor_damage_multiplier": 1.0, "weapon_name": "Rail Cannon", "weapon_id": "rail_cannon"}
	var samples: Array = []
	var max_motion := 0.0
	for tick in range(900):
		match tick:
			60: p0.issue_attack_move(Vector3(5.0, -30.0, -10.0), true)
			120: battle._issue_group_ground_order(members, Vector3(4.0, 50.0, -4.0), true, false)
			240: p1.issue_guard(Vector3(-18.0, 60.0, 12.0))
			300: p1.issue_hold_position(false, Vector3(-20.0, -25.0, 14.0))
			360: battle._issue_group_ground_order(members, Vector3(-12.0, -40.0, 8.0), false, true)
			480: p0.issue_move(Vector3(30.0, 70.0, 35.0))
			540: e1.issue_attack_move(Vector3(-15.0, 25.0, -10.0))
		for order in p0.order_queue.orders + p1.order_queue.orders:
			if order.has("position") and var_to_bytes(((order["position"] as Vector3).y)) != var_to_bytes(0.0):
				orders_clamped = false
		if tick % 12 == 0 and tick < 480 and e0.alive:
			var aim_local := Vector3(0.0, float((e0.hull.get("dimensions", {}) as Dictionary).get("height", 1.0)) * 0.45, -0.5)
			var hit_world: Vector3 = e0.global_position + e0.global_transform.basis * aim_local
			var ray_origin: Vector3 = hit_world + e0.global_transform.basis * Vector3(40.0, 0.0, 0.0)
			e0.apply_damage(float(component.get("damage", 90.0)), hit_world, (hit_world - ray_origin).normalized(), "kinetic", profile, null, ray_origin)
		if tick == 600 and e1.alive:
			e1.apply_damage(999999.0, e1.global_position, Vector3(0.0, 0.0, 1.0), "kinetic")
		if not battle._finished:
			battle._simulation_step(battle._tick_delta)
		for s in all_ships:
			if is_instance_valid(s):
				if var_to_bytes(s.global_position.y) != var_to_bytes(0.0) or absf(s.rotation.x) > 0.000001:
					y_zero_exact = false
				max_motion = maxf(max_motion, s.global_position.distance_to(starts[all_ships.find(s)]))
		if tick % 10 == 0:
			var row: Array = [tick]
			for s in all_ships:
				if is_instance_valid(s):
					var m_arr: Array = []
					for m in s.mount_components:
						m_arr.append([m.current_yaw, m.current_pitch, m.state, m.total_shots])
					row.append([s.global_position, s.velocity, s.rotation, s.hull_hp, s.shield_hp, s.order_queue.serialize_orders(), m_arr])
			for w in battle.get_wrecks():
				if is_instance_valid(w):
					row.append(w.global_position)
			samples.append(var_to_bytes(row).hex_encode())
	var out := {
		"hash": _sha_text("|".join(samples)),
		"y_zero_exact": y_zero_exact,
		"orders_clamped": orders_clamped,
		"moved": max_motion > 5.0,
		"ai_orders": battle.get_ai_altitude_orders_issued(),
		"plane_visible": plane_visible
	}
	_tree().paused = false
	main._show_main_menu()
	await _tree().process_frame
	await _tree().process_frame
	return out

static func _check_ai_altitude_and_3d_replay(main, check_fn: Callable) -> void:
	var run_a: Dictionary = await _run_ai_fixture(main, true)
	var run_b: Dictionary = await _run_ai_fixture(main, false)
	var run_c: Dictionary = await _run_ai_fixture(main, true)
	check_fn.call(
		bool(run_a.get("phase1_no_ai", false)) and bool(run_a.get("phase2_dest", false)) and bool(run_a.get("phase2_climbed", false)),
		"AI commander gates on 3D sensor distance (not XZ distance) and issues an altitude destination within doctrine thresholds that the ship climbs toward (dest_y=%.1f, reached y=%.1f)." % [float(run_a.get("dest_y", 0.0)), float(run_a.get("climbed_y", 0.0))]
	)
	check_fn.call(
		str(run_a.get("hash", "")) == str(run_b.get("hash", "")) and str(run_a.get("hash", "")) == str(run_c.get("hash", "")) and not str(run_a.get("hash", "")).is_empty(),
		"3D AI altitude scenario replay is byte-identical across repeated runs and with impact FX on vs off (hash=%s)." % str(run_a.get("hash", "")).left(16)
	)

static func _run_ai_fixture(main, fx_enabled: bool) -> Dictionary:
	var battle = await _open_arena_battle(main, _make_custom_arena(120.0, 160.0), 1, _record_id())
	battle.set_impact_fx_enabled(fx_enabled)
	var p0: ShipController = battle._player_ships[0]
	var e0: ShipController = battle._enemy_ships[0]
	_park(p0, Vector3(0.0, 60.0, 85.0), 0.0)
	# Stand Ground can fire (AI altitude eligible) but never self-pursues in idle, isolating AI commander orders.
	p0.set_roe_stance("hold_fire")
	p0.max_speed = 0.0
	p0.velocity = Vector3.ZERO
	p0.sensor_range = 0.0
	e0.global_position = Vector3.ZERO
	e0.rotation = Vector3.ZERO
	e0.velocity = Vector3.ZERO
	e0.max_speed = float(e0.stats.get("max_speed", 10.0))
	e0.sensor_range = 100.0
	e0.set_roe_stance("stand_ground")
	e0.order_queue.clear()

	# Phase 1: planar distance 85 < sensor_range 100, 3D distance sqrt(85^2+60^2)=104 > 100.
	var samples: Array = []
	var phase1_no_ai := true
	for tick in range(200):
		battle.advance_simulation(1.0 / 60.0)
		if battle.get_ai_altitude_orders_issued() > 0 or e0.order_queue.size() > 0:
			phase1_no_ai = false

	# Phase 2: target moved within 3D envelope at +75 m altitude.
	p0.global_position = Vector3(0.0, 75.0, 20.0)
	p0.velocity = Vector3.ZERO
	e0.global_position = Vector3.ZERO
	e0.rotation = Vector3.ZERO
	e0.velocity = Vector3.ZERO
	var dest_y := 0.0
	var saw_dest := false
	var climbed_y := 0.0
	for tick in range(360):
		battle.advance_simulation(1.0 / 60.0)
		if not saw_dest and e0.order_queue.size() > 0 and str(e0.get_current_order().get("type", "")) == "move":
			var oy := float((e0.get_current_order().get("position", Vector3.ZERO) as Vector3).y)
			if oy > 1.0:
				dest_y = oy
				saw_dest = true
		climbed_y = maxf(climbed_y, e0.global_position.y)
		if tick % 5 == 0:
			var m_arr: Array = []
			for m in e0.mount_components:
				m_arr.append([m.current_yaw, m.current_pitch, m.state, m.total_shots])
			var p_m_arr: Array = []
			for m in p0.mount_components:
				p_m_arr.append([m.current_yaw, m.current_pitch, m.state, m.total_shots])
			samples.append(var_to_bytes([
				battle._simulation_tick,
				[e0.global_position, e0.velocity, e0.rotation, e0.hull_hp, e0.shield_hp, e0.order_queue.serialize_orders(), m_arr],
				[p0.global_position, p0.velocity, p0.rotation, p0.hull_hp, p0.shield_hp, p_m_arr],
				battle.get_ai_altitude_orders_issued(),
				battle.get_battle_log()
			]).hex_encode())
	var out := {
		"hash": _sha_text("|".join(samples)),
		"phase1_no_ai": phase1_no_ai,
		"phase2_dest": saw_dest and dest_y > 0.0 and dest_y <= 120.0,
		"phase2_climbed": climbed_y > 10.0,
		"dest_y": dest_y,
		"climbed_y": climbed_y
	}
	_tree().paused = false
	main._show_main_menu()
	await _tree().process_frame
	await _tree().process_frame
	return out

static func _sha_text(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _live_vertical_detachment_check(main) -> Dictionary:
	var battle = await _open_arena_battle(main, _make_custom_arena(80.0, 120.0), 1, "stock_bastion_frigate")
	var target: ShipController = battle._enemy_ships[0]
	_park(battle._player_ships[0], Vector3(45.0, 0.0, 45.0))
	_park(target, Vector3.ZERO, 0.0)
	target.max_speed = 0.0
	var profile := {
		"shield_penetration": 0.95, "armor_penetration": 1000.0,
		"shield_damage_multiplier": 1.0, "armor_damage_multiplier": 1.0,
		"weapon_name": "Heavy Rail", "weapon_id": "heavy_rail"
	}
	var edge_ids: Array[String] = []
	for raw_id in (target.structural_state.get("edge_metrics", {}) as Dictionary).keys():
		edge_ids.append(str(raw_id))
	edge_ids.sort()
	var live_detached = null
	var expected_pv := Vector3(3.0, 16.0, -5.0)
	var inherited_lin := Vector3.ZERO
	var basis_pitched := false
	for edge_id in edge_ids:
		if live_detached != null:
			break
		if not (target.structural_state.get("active_edge_ids", {}) as Dictionary).has(edge_id):
			continue
		target.hull_hp = target.hull_max
		target.defense.clear_shields()
		target.global_position = Vector3(0.0, 8.0, 0.0)
		target.rotation = Vector3(deg_to_rad(18.0), deg_to_rad(12.0), 0.0)
		target.velocity = expected_pv
		target.angular_velocity = Vector3.ZERO
		_sever_edge_ray(target, edge_id, 500.0, profile)
		var current_sections: Array = battle.get_detached_sections()
		if not current_sections.is_empty():
			live_detached = current_sections[0]
			var motion_dict: Dictionary = live_detached.get("motion") if live_detached.get("motion") is Dictionary else {}
			inherited_lin = motion_dict.get("inherited_linear_velocity", Vector3.ZERO)
			basis_pitched = absf((live_detached.global_transform.basis.z as Vector3).y) > 0.05
	var info := {
		"spawned": live_detached != null,
		"inherited_y": inherited_lin.y,
		"basis_pitched": basis_pitched,
		"inherit_exact": inherited_lin.distance_to(expected_pv) < 0.001
	}
	print("B3D_LIVE_DETACH spawned=", str(live_detached != null), " inherited=", str(inherited_lin), " basis_pitched=", str(basis_pitched))
	_tree().paused = false
	main._show_main_menu()
	await _tree().process_frame
	await _tree().process_frame
	return info

## Same edge-local outward-normal ray as runtime_smoke's _sever_edge_with_ray.
static func _sever_edge_ray(ship: ShipController, edge_id: String, damage: float, profile: Dictionary) -> Dictionary:
	var state: Dictionary = ship.structural_state
	var metrics: Dictionary = state.get("edge_metrics", {})
	var metric: Dictionary = metrics.get(edge_id, {}) if metrics.get(edge_id, {}) is Dictionary else {}
	if metric.is_empty():
		return {}
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var a: Vector3 = metric.get("a", Vector3.ZERO)
	var b: Vector3 = metric.get("b", Vector3.ZERO)
	var center_sum := Vector3.ZERO
	var center_count := 0
	for raw_metric in metrics.values():
		if raw_metric is Dictionary:
			center_sum += (raw_metric as Dictionary).get("center", Vector3.ZERO)
			center_count += 1
	var hull_center := center_sum / float(maxi(center_count, 1))
	var outward := Vector3(center.x - hull_center.x, 0.0, center.z - hull_center.z)
	if outward.length_squared() <= 0.0001:
		var edge_direction := b - a
		edge_direction.y = 0.0
		if edge_direction.length_squared() <= 0.0001:
			edge_direction = Vector3.RIGHT
		edge_direction = edge_direction.normalized()
		outward = Vector3(-edge_direction.z, 0.0, edge_direction.x)
	if outward.length_squared() <= 0.0001:
		outward = Vector3.RIGHT
	outward = outward.normalized()
	var local_origin := center + outward * 4.0
	var local_direction := -outward
	var world_origin: Vector3 = ship.to_global(local_origin)
	var world_point: Vector3 = ship.to_global(center)
	var world_direction: Vector3 = (ship.global_transform.basis * local_direction).normalized()
	return ship.apply_damage(damage, world_point, world_direction, "kinetic", profile, null, world_origin)
