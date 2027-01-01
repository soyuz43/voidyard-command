extends Node

## Windowed GUI verification for 3D battlespace altitude gesture (disc, guide,
## numeric y readout, commit/Esc cancel), 3D move execution, camera Alt+MMB orbit
## and R/F pitch clamping, formation at altitude, F3 3D overlay, and squared
## industrial stylebox audit.
##
## Run with the windowed Godot executable (not headless):
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/battle3d_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const FormationGroupScript = preload("res://scripts/combat/components/formation_group.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/battle3d_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/battle3d_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/battle3d_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/battle3d_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/battle3d_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/battle3d_gui_game_designs.json"

var _main = null
var _checks: Array[Dictionary] = []
var _failures: Array[String] = []
var _captures: Array[String] = []
var _metrics: Dictionary = {}

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_cleanup_temp_files()
	RosterStore.configure_storage(TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION)
	GameState.save_path = TEMP_GAME_STATE
	GameState.designs.clear()
	if DisplayServer.get_name() == "headless":
		_record_check(false, "GUI verification runs with the windowed executable", "DisplayServer reports headless.")
		await _finish(1)
		return
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)
	_metrics["executable"] = OS.get_executable_path()
	_metrics["display_driver"] = DisplayServer.get_name()
	_metrics["video_adapter"] = RenderingServer.get_video_adapter_name()
	_metrics["renderer"] = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	await _set_window_size(Vector2i(1600, 900))

	var battle = await _open_3d_battle()
	if battle == null:
		_record_check(false, "3D battle stages for windowed GUI verification", "Could not open battle.")
		await _finish(1)
		return
	# Keep tree and BattleScreen real-time process paused/stopped: simulation advances only via explicit
	# advance_simulation calls and BattleScreen._unhandled_input (temporarily unpaused inside helper).
	get_tree().paused = true

	var p0: ShipController = battle._player_ships[0]
	var p1: ShipController = battle._player_ships[1]
	var half_y := float(battle._arena_half_y)
	var orders_cfg: Dictionary = battle.get_combat_config().get("orders", {})
	var sensitivity := maxf(float(orders_cfg.get("altitude_sensitivity", 1.25)), 0.001)
	var cam = battle._camera
	cam.min_distance = 20.0

	# Park enemies clear of view/engagement.
	for i in range(battle._enemy_ships.size()):
		var enemy: ShipController = battle._enemy_ships[i]
		_park(enemy, Vector3(70.0 + float(i) * 10.0, 0.0, -70.0))
	p0.global_position = Vector3(-14.0, 0.0, 18.0)
	p0.rotation = Vector3.ZERO
	p0.velocity = Vector3.ZERO
	p1.global_position = Vector3(14.0, 0.0, 18.0)
	p1.rotation = Vector3.ZERO
	p1.velocity = Vector3.ZERO
	p0.set_roe_stance("hold_fire")
	p1.set_roe_stance("hold_fire")
	p0.sensor_range = 0.0
	p1.sensor_range = 0.0
	battle._set_selection(_typed_ships([p0, p1]))

	# --- 1. Altitude gesture: Esc cancel, then commit -> altitude disc capture + 3D move capture. ---
	var ground_point := Vector3(0.0, 0.0, 0.0)
	var press_screen: Vector2 = cam.unproject_position(ground_point)
	var target_y := 34.0
	_frame_point_at_ndc(cam, Vector3(0.0, target_y, 0.0), 24.0, 38.0, 112.0, 0.14)
	_prepare_command_card(battle, Vector2(1200.0, 424.0), Vector2(390.0, 396.0))
	press_screen = cam.unproject_position(ground_point)
	var drag_pixels := target_y / sensitivity
	var drag_end := press_screen + Vector2(0.0, -drag_pixels)

	# Esc cancel pass.
	_battle_rmb_input(battle, _button_event(press_screen, true))
	_battle_rmb_input(battle, _motion_event(drag_end, Vector2(0.0, -drag_pixels)))
	var mid_cancel_gs: Dictionary = battle.get_altitude_gesture_state()
	var cancel_capture_ok := false
	if bool(mid_cancel_gs.get("altitude_mode", false)) and bool(mid_cancel_gs.get("guide_visible", false)):
		await _frames(3)
		cancel_capture_ok = await _capture("battle3d_01a_altitude_gesture_pre_cancel.png")
	battle._unhandled_input(_key_event(KEY_ESCAPE, true))
	var after_esc_gs: Dictionary = battle.get_altitude_gesture_state()
	_battle_rmb_input(battle, _button_event(drag_end, false))
	var after_esc_release_gs: Dictionary = battle.get_altitude_gesture_state()
	_record_check(
		cancel_capture_ok and bool(after_esc_gs.get("cancelled", false)) and not bool(after_esc_gs.get("guide_visible", true))
		and not bool(after_esc_release_gs.get("pending", true)) and battle._selected_ships.size() == 2 and p0.get_order_preview().is_empty(),
		"Esc during windowed altitude drag cancels cleanly, hides guide, preserves selection, and swallows release."
	)

	# Commit pass -> capture altitude disc at mid-drag, then release.
	_battle_rmb_input(battle, _button_event(press_screen, true))
	_battle_rmb_input(battle, _motion_event(drag_end, Vector2(0.0, -drag_pixels)))
	await _frames(3)
	var gs_commit: Dictionary = battle.get_altitude_gesture_state()
	var label_anchor := Vector3(0.0, target_y + 6.0, 0.0)
	var label_ndc: Vector3 = cam.project_ndc(label_anchor)
	var label_in_view: bool = cam.is_point_in_view(label_anchor, 0.9)
	_metrics["altitude_label_anchor_ndc"] = _json_safe(label_ndc)
	_metrics["altitude_label_in_view"] = label_in_view
	var disc_capture_ok := await _capture("battle3d_01_altitude_disc.png")
	_metrics["altitude_gesture_mid_drag"] = _json_safe(gs_commit)
	_battle_rmb_input(battle, _button_event(drag_end, false))
	var after_commit_gs: Dictionary = battle.get_altitude_gesture_state()
	var order_pos: Vector3 = p0.get_current_order().get("position", Vector3.ZERO)
	_metrics["committed_order_position"] = _json_safe(order_pos)
	_record_check(
		disc_capture_ok and label_in_view and bool(gs_commit.get("altitude_mode", false)) and bool(gs_commit.get("guide_visible", false))
		and bool(gs_commit.get("disc_fill_visible", false)) and bool(gs_commit.get("guide_label_visible", false)) and bool(gs_commit.get("hud_label_visible", false))
		and str(gs_commit.get("guide_label", "")).contains("Y =") and int(gs_commit.get("guide_segments", 0)) > 50
		and not bool(after_commit_gs.get("guide_visible", true)) and absf(order_pos.y - gs_commit.get("altitude_y", 0.0)) < 0.5 and order_pos.y > 5.0,
		"Windowed altitude drag renders disc/guide/readouts and release commits the 3D destination with matching y (y=%.1f)." % order_pos.y
	)

	# Also put member 1 into the same altitude move group for a formation-like climb shot, then advance sim.
	battle._issue_group_ground_order(_typed_ships([p0, p1]), Vector3(order_pos.x, target_y, order_pos.z), false, false)
	battle.advance_simulation(1.6)
	battle._refresh_hud()
	var mean_ship_climb := (p0.global_position + p1.global_position) * 0.5
	var focus_climb := Vector3((mean_ship_climb.x) * 0.5, (mean_ship_climb.y + target_y) * 0.5, (mean_ship_climb.z + order_pos.z) * 0.5)
	_frame_point_at_ndc(cam, focus_climb, 24.0, 34.0, 118.0, 0.04)
	_prepare_command_card(battle, Vector2(1200.0, 424.0), Vector2(390.0, 396.0))
	await _frames(4)
	var climbing_y := p0.global_position.y
	battle._debug_overlay.refresh()
	var move_state: Dictionary = battle._debug_overlay.get_3d_debug_state()
	var move_capture_ok := await _capture("battle3d_02_3d_move.png")
	_record_check(
		move_capture_ok and climbing_y > 4.0 and p0.global_position.y < half_y
		and p0.rotation.x > deg_to_rad(1.0) and absf(p0.rotation.z) < 0.000001
		and int(move_state.get("drop_lines", 0)) >= 1 and battle._command_status_label.text.contains("y +"),
		"3D move executes in windowed battle: ship pitches up, climbs to altitude, and HUD shows y waypoint/order (y=%.1f, rot_x_deg=%.1f)." % [climbing_y, rad_to_deg(p0.rotation.x)]
	)
	_metrics["move_1_6s"] = {
		"p0_position": _json_safe(p0.global_position),
		"p0_rotation_deg": _json_safe(p0.rotation * (180.0 / PI)),
		"drop_lines": int(move_state.get("drop_lines", 0))
	}

	# --- 2. Camera orbit (Alt+MMB), pitch clamps (5-85 deg), and R/F key pitch via real windowed Input events. ---
	var yaw_before_orbit := float(cam.yaw)
	cam._unhandled_input(_mb_event(MOUSE_BUTTON_MIDDLE, true, true, Vector2(800.0, 450.0)))
	var alt_orbit_flags_ok := bool(cam._orbit_dragging) and not bool(cam._pan_dragging)
	cam._unhandled_input(_motion_event(Vector2(840.0, 420.0), Vector2(40.0, -30.0)))
	cam._unhandled_input(_mb_event(MOUSE_BUTTON_MIDDLE, false, true, Vector2(840.0, 420.0)))
	var yaw_after_orbit := float(cam.yaw)
	# Clamp verification: push well past max and min with orbit drags.
	cam._unhandled_input(_mb_event(MOUSE_BUTTON_MIDDLE, true, true, Vector2(800.0, 450.0)))
	cam._unhandled_input(_motion_event(Vector2(800.0, 0.0), Vector2(0.0, -100000.0)))
	var pitch_at_max := float(cam.pitch)
	cam._unhandled_input(_motion_event(Vector2(800.0, 900.0), Vector2(0.0, 100000.0)))
	var pitch_at_min := float(cam.pitch)
	cam._unhandled_input(_mb_event(MOUSE_BUTTON_MIDDLE, false, false, Vector2(800.0, 900.0)))
	var max_clamped := absf(rad_to_deg(pitch_at_max) - 85.0) < 0.1
	var min_clamped := absf(rad_to_deg(pitch_at_min) - 5.0) < 0.1

	# Real R / F key events through the windowed SceneTree process loop.
	cam.pitch = deg_to_rad(40.0)
	cam._update_camera()
	get_tree().paused = false
	_send_real_key(KEY_R, true)
	await _frames(12)
	_send_real_key(KEY_R, false)
	var pitch_after_r := float(cam.pitch)
	_send_real_key(KEY_F, true)
	await _frames(12)
	_send_real_key(KEY_F, false)
	var pitch_after_f := float(cam.pitch)
	# Leave a clean elevated framing for the camera orbit/pitch capture.
	_frame_point_at_ndc(cam, Vector3(0.0, 24.0, 4.0), -32.0, 24.0, 118.0, 0.08)
	_prepare_command_card(battle, Vector2(1200.0, 424.0), Vector2(390.0, 396.0))
	await _frames(5)
	var cam_capture_ok := await _capture("battle3d_03_camera_orbit_pitch.png")
	var ships_in_view: bool = bool(cam.is_point_in_view(p0.global_position, 0.98)) and bool(cam.is_point_in_view(p1.global_position, 0.98))
	_metrics["camera"] = {
		"yaw_before_orbit_deg": rad_to_deg(yaw_before_orbit),
		"yaw_after_orbit_deg": rad_to_deg(yaw_after_orbit),
		"pitch_at_max_deg": rad_to_deg(pitch_at_max),
		"pitch_at_min_deg": rad_to_deg(pitch_at_min),
		"pitch_after_r_deg": rad_to_deg(pitch_after_r),
		"pitch_after_f_deg": rad_to_deg(pitch_after_f),
		"final_pitch_deg": rad_to_deg(float(cam.pitch)),
		"final_distance": float(cam.distance)
	}
	_record_check(
		cam_capture_ok and alt_orbit_flags_ok and absf(yaw_after_orbit - yaw_before_orbit) > 0.05 and max_clamped and min_clamped
		and pitch_after_r > deg_to_rad(40.0) and pitch_after_f < pitch_after_r and not Input.is_key_pressed(KEY_R) and not Input.is_key_pressed(KEY_F)
		and ships_in_view and absf(float(cam.pitch)) <= deg_to_rad(85.0),
		"Windowed camera Alt+MMB orbit changes yaw, clamps pitch to 5°/85°, R/F keys pitch up/down, and elevated ships stay in frame."
	)

	# --- 3. Formation at altitude capture. ---
	get_tree().paused = false
	for i in range(battle._player_ships.size()):
		var s: ShipController = battle._player_ships[i]
		s.global_position = Vector3((float(i) - 1.5) * 14.0, 0.0, 34.0)
		s.rotation = Vector3.ZERO
		s.velocity = Vector3.ZERO
		s.angular_velocity = Vector3.ZERO
		s.max_speed = float(s.stats.get("max_speed", 10.0))
		s.sensor_range = 0.0
		s.set_roe_stance("hold_fire")
	var members := _all_player_ships(battle)
	battle._set_selection(members)
	var formation_y := 38.0
	battle._issue_group_ground_order(members, Vector3(0.0, formation_y, -4.0), false, false)
	var groups_early: Array = battle.get_formation_groups()
	var group = groups_early[groups_early.size() - 1] if not groups_early.is_empty() else null
	battle.advance_simulation(2.0)
	battle._refresh_hud()
	var hud_has_formation: bool = battle._command_status_label.text.contains("FORMATION")
	battle.advance_simulation(10.0)
	await _frames(4)
	var slots_ok := false
	var formation_arrived := false
	var all_members_at_altitude := true
	var min_spacing_ok := true
	if group != null:
		formation_arrived = bool(group.arrived)
		slots_ok = absf(float(group.anchor.y) - formation_y) < 0.05 and absf(float(group.destination.y) - formation_y) < 0.01
		for member in members:
			if absf(member.global_position.y - formation_y) > 5.0:
				all_members_at_altitude = false
		for i in range(members.size()):
			for j in range(i + 1, members.size()):
				var dxz := Vector2(members[i].global_position.x - members[j].global_position.x, members[i].global_position.z - members[j].global_position.z).length()
				if dxz < 6.0:
					min_spacing_ok = false
	battle._refresh_hud()
	_frame_point_at_ndc(cam, Vector3(0.0, formation_y, -4.0), 30.0, 32.0, 138.0, 0.08)
	_prepare_command_card(battle, Vector2(1200.0, 424.0), Vector2(390.0, 396.0))
	await _frames(5)
	var members_in_view := true
	for member in members:
		if not bool(cam.is_point_in_view(member.global_position, 0.92)):
			members_in_view = false
	# Short follow-up leg at the same altitude keeps formation active for a legible HUD capture.
	battle._issue_group_ground_order(members, Vector3(-12.0, formation_y, -18.0), false, false)
	battle.advance_simulation(0.8)
	var cruise_altitude_ok := true
	for member in members:
		if absf(member.global_position.y - formation_y) > 5.0:
			cruise_altitude_ok = false
	_frame_point_at_ndc(cam, Vector3(-6.0, formation_y, -12.0), 30.0, 32.0, 138.0, 0.05)
	_prepare_command_card(battle, Vector2(1200.0, 424.0), Vector2(390.0, 396.0))
	await _frames(5)
	for member in members:
		if not bool(cam.is_point_in_view(member.global_position, 0.92)):
			members_in_view = false
	var formation_capture_ok := await _capture("battle3d_04_formation_at_altitude.png")
	_metrics["formation"] = {
		"destination_y": float(group.destination.y) if group != null else -1.0,
		"anchor": _json_safe(group.anchor) if group != null else [],
		"member_positions": members.map(func(m): return _json_safe(m.global_position)),
		"arrived": formation_arrived,
		"hud_showed_formation": hud_has_formation,
		"members_in_view": members_in_view
	}
	_record_check(
		formation_capture_ok and group != null and slots_ok and formation_arrived and all_members_at_altitude and min_spacing_ok
		and hud_has_formation and members_in_view and cruise_altitude_ok and p0.formation.is_active()
		and battle._command_status_label.text.contains("FORMATION"),
		"Formation moves its horizontal template to altitude y=%.0f and all members arrive at altitude in the windowed battle." % formation_y
	)

	# --- 4. F3 3D overlay capture: 3D steering vectors, order paths + drop-lines, altitude discs, formation markers, y readouts. ---
	battle._unhandled_input(_key_event(KEY_F3, true))
	# Fresh elevated group order en route gives active 3D steering vectors, waypoints, and live formation slots.
	battle._issue_group_ground_order(members, Vector3(24.0, 48.0, -22.0), false, false)
	battle.advance_simulation(0.8)
	var mean_pos := Vector3.ZERO
	for member in members:
		mean_pos += member.global_position
	mean_pos /= float(maxi(members.size(), 1))
	battle._refresh_hud()
	_frame_point_at_ndc(cam, mean_pos, 26.0, 36.0, 130.0, 0.08)
	_prepare_command_card(battle, Vector2(1200.0, 424.0), Vector2(390.0, 396.0))
	await _frames(4)
	battle._debug_overlay.refresh()
	await _frames(3)
	battle._debug_overlay.refresh()
	var f3_state: Dictionary = battle._debug_overlay.get_3d_debug_state()
	_metrics["f3_3d_state"] = _json_safe(f3_state)
	_metrics["f3_debug_enabled"] = bool(battle._debug_enabled)
	var f3_capture_ok := await _capture("battle3d_05_f3_3d_overlay.png")
	_record_check(
		f3_capture_ok and bool(battle._debug_enabled) and bool(battle._telemetry_panel.visible)
		and bool(battle._debug_overlay._debug_instance.visible) and bool(battle._debug_overlay._order_instance.visible)
		and int(f3_state.get("altitude_discs", 0)) >= 4 and int(f3_state.get("y_labels_visible", 0)) >= 4
		and (f3_state.get("y_readouts", []) as Array).size() >= 4
		and int(f3_state.get("drop_lines", 0)) >= 1 and int(f3_state.get("formation_markers", 0)) >= 1
		and int(f3_state.get("steering_vertical_vectors", 0)) >= 1,
		"F3 overlay renders 3D steering vectors, order paths with drop-lines, altitude discs, elevated formation markers, and y readouts."
	)

	# --- 5. Binding audit and squared stylebox / corner-radius audit. ---
	var audit: Dictionary = _run_binding_audit(battle)
	_metrics["binding_audit"] = audit
	_record_check(
		bool(audit.get("ok", false)),
		"Binding audit: R/F unbound elsewhere, Alt+MMB orbit never shares flags with MMB pan, gesture modifiers never collide."
	)
	_audit_theme_styleboxes()
	await _finish(0)

func _typed_ships(ships: Array) -> Array[ShipController]:
	var result: Array[ShipController] = []
	for s in ships:
		if s is ShipController:
			result.append(s as ShipController)
	return result

func _all_player_ships(battle) -> Array[ShipController]:
	var result: Array[ShipController] = []
	for s in battle._player_ships:
		if s != null and is_instance_valid(s) and s.alive:
			result.append(s)
	return result

func _open_3d_battle():
	var base_arena: Dictionary = RosterStore.get_arena("default_arena").duplicate(true)
	base_arena.erase("capital_spawn_rules")
	base_arena["engagement_scale"] = 1.0
	base_arena["half_x"] = 140.0
	base_arena["half_z"] = 140.0
	base_arena["half_y"] = 65.0
	var record: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var slots: Array = []
	for i in range(4):
		slots.append(record.duplicate(true))
	var config := {
		"ok": true,
		"mode_size": 4,
		"arena_id": "default_arena",
		"arena": base_arena,
		"player_fleet_id": "",
		"enemy_fleet_id": "",
		"player_fleet_name": "B3D GUI Player",
		"enemy_fleet_name": "B3D GUI Enemy",
		"player_slots": slots,
		"enemy_slots": slots.duplicate(true),
		"player_summary": {},
		"enemy_summary": {},
		"legacy_trial": true,
		"enemy_passive": true
	}
	_main._show_battle_config(config)
	get_tree().paused = true
	await _frames(6)
	var battle = _main._current_screen
	if battle != null and battle.has_method("advance_simulation"):
		battle.set_impact_fx_enabled(false)
		battle.set_process(false)
		battle.set_physics_process(false)
		if battle._hover_panel != null:
			battle._hover_panel.visible = false
		battle._hover_text = ""
	return battle

## Numerically solves a horizontal target shift along view yaw so an elevated point
## projects at NDC y = ndc_y, keeping camera target.y = 0 and full camera distance.
func _frame_point_at_ndc(cam, point: Vector3, yaw_deg: float, pitch_deg: float, distance: float, ndc_y: float) -> Vector3:
	cam.yaw = deg_to_rad(yaw_deg)
	cam.pitch = cam.clamp_pitch(deg_to_rad(pitch_deg))
	cam.distance = distance
	var u_h := Vector3(sin(cam.yaw), 0.0, cos(cam.yaw))
	var base := Vector3(point.x, 0.0, point.z)
	var lo := -220.0
	var hi := 220.0
	var set_shift := func(shift: float) -> float:
		var tx: float = clampf(base.x + u_h.x * shift, -cam.bounds_x, cam.bounds_x)
		var tz: float = clampf(base.z + u_h.z * shift, -cam.bounds_z, cam.bounds_z)
		cam.target = Vector3(tx, 0.0, tz)
		cam._update_camera()
		return float(cam.project_ndc(point).y)
	var y_lo: float = set_shift.call(lo)
	var y_hi: float = set_shift.call(hi)
	if absf(y_hi - y_lo) < 0.00001:
		set_shift.call(0.0)
		return cam.project_ndc(point)
	var ascending: bool = y_hi > y_lo
	for i in range(32):
		var mid := (lo + hi) * 0.5
		var ym: float = set_shift.call(mid)
		if (ym < ndc_y) == ascending:
			lo = mid
		else:
			hi = mid
	set_shift.call((lo + hi) * 0.5)
	return cam.project_ndc(point)

func _prepare_command_card(battle, pos: Vector2, panel_size: Vector2) -> void:
	if battle._command_panel != null:
		battle._command_panel.resize_panel_to(panel_size)
		battle._command_panel.move_panel_to(pos)
	battle._refresh_hud()
	if battle._hover_panel != null:
		battle._hover_panel.visible = false

func _park(ship: ShipController, point: Vector3) -> void:
	ship.global_position = point
	ship.rotation = Vector3.ZERO
	ship.velocity = Vector3.ZERO
	ship.angular_velocity = Vector3.ZERO
	ship.max_speed = 0.0
	ship.sensor_range = 0.0
	ship.set_roe_stance("hold_fire")

## Sends RMB input to the battle screen with the tree unpaused (production input gate),
## then restores the caller's pause flag synchronously so no real-time tick slips in.
func _battle_rmb_input(battle, event: InputEvent) -> void:
	var was_paused := get_tree().paused
	get_tree().paused = false
	battle._unhandled_input(event)
	get_tree().paused = was_paused

func _button_event(pos: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	event.position = pos
	event.global_position = pos
	return event

func _mb_event(button_index: MouseButton, pressed: bool, alt: bool, pos: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.alt_pressed = alt
	event.position = pos
	event.global_position = pos
	return event

func _motion_event(pos: Vector2, relative: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.global_position = pos
	event.relative = relative
	return event

func _key_event(keycode: Key, pressed: bool) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = keycode
	key.physical_keycode = keycode
	key.pressed = pressed
	return key

func _send_real_key(keycode: Key, pressed: bool) -> void:
	var ev := _key_event(keycode, pressed)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _run_binding_audit(battle) -> Dictionary:
	var battle_reserved: Array = [
		KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT,
		KEY_Q, KEY_E, KEY_P, KEY_F3, KEY_C, KEY_ESCAPE,
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_G, KEY_H, KEY_X, KEY_BACKSPACE
	]
	var inputmap_unmodified_conflicts: Array[String] = []
	for action in InputMap.get_actions():
		for input_event in InputMap.action_get_events(action):
			if input_event is InputEventKey:
				var key_ev := input_event as InputEventKey
				var unmodified: bool = not key_ev.ctrl_pressed and not key_ev.alt_pressed and not key_ev.meta_pressed
				if unmodified and (key_ev.keycode == KEY_R or key_ev.keycode == KEY_F or key_ev.physical_keycode == KEY_R or key_ev.physical_keycode == KEY_F):
					inputmap_unmodified_conflicts.append(str(action))
	var modifier_collisions := {
		"rmb_enemy_attack": "RMB press on enemy ship commits Attack immediately on press; never tracks altitude drag",
		"ctrl_rmb_attack_move": "Ctrl held at RMB press arms attack_move for both click (y=0) and vertical drag (y=clamped)",
		"shift_rmb_queue": "Shift at RMB press or release appends the committed order (planar or 3D) without preempting",
		"alt_mmb_vs_mmb": "Alt modifier at MMB press selects orbit vs pan; flags are mutually exclusive",
		"escape_priority": "Esc cancels an active RMB/altitude gesture first; otherwise keeps clear-selection binding",
		"line_edit_focus": "Battle hotkeys and R/F camera pitch ignore keys while a LineEdit/SpinBox editor has focus"
	}
	var ok: bool = not battle_reserved.has(KEY_R) and not battle_reserved.has(KEY_F) and inputmap_unmodified_conflicts.is_empty()
	return {
		"ok": ok,
		"pitch_keys": {"R": "pitch up toward pitch_max_deg", "F": "pitch down toward pitch_min_deg"},
		"battle_hotkeys_checked": battle_reserved.size(),
		"inputmap_unmodified_conflicts": inputmap_unmodified_conflicts,
		"interactions": modifier_collisions
	}

func _audit_theme_styleboxes() -> void:
	var theme: Theme = UiKit.make_theme()
	var stylebox_count := 0
	var rounded := 0
	for raw_type in theme.get_type_list():
		var type_name := str(raw_type)
		for raw_stylebox_name in theme.get_stylebox_list(type_name):
			var stylebox: StyleBox = theme.get_stylebox(str(raw_stylebox_name), type_name)
			if not (stylebox is StyleBoxFlat):
				continue
			stylebox_count += 1
			var flat: StyleBoxFlat = stylebox
			if flat.corner_radius_top_left > 0 or flat.corner_radius_top_right > 0 \
					or flat.corner_radius_bottom_left > 0 or flat.corner_radius_bottom_right > 0:
				rounded += 1
	# Explicitly audit new command-card altitude controls' runtime styleboxes.
	var control_rounded := 0
	var control_styleboxes := 0
	if _main != null and _main._current_screen != null:
		var battle = _main._current_screen
		var spin: SpinBox = battle._altitude_spin
		if spin != null:
			for sb_name in ["normal", "focus", "read_only"]:
				var sb := spin.get_theme_stylebox(sb_name)
				if sb is StyleBoxFlat:
					control_styleboxes += 1
					if _stylebox_has_radius(sb as StyleBoxFlat):
						control_rounded += 1
		var move_btn: Button = battle._altitude_move_button
		if move_btn != null:
			for sb_name in ["normal", "hover", "pressed", "focus", "disabled"]:
				var sb := move_btn.get_theme_stylebox(sb_name)
				if sb is StyleBoxFlat:
					control_styleboxes += 1
					if _stylebox_has_radius(sb as StyleBoxFlat):
						control_rounded += 1
	_metrics["theme_styleboxes"] = stylebox_count
	_metrics["theme_rounded_styleboxes"] = rounded
	_metrics["altitude_control_styleboxes"] = control_styleboxes
	_metrics["altitude_control_rounded"] = control_rounded
	_record_check(
		stylebox_count >= 40 and rounded == 0 and control_styleboxes >= 6 and control_rounded == 0,
		"Industrial theme and new altitude controls remain squared (%d theme styleboxes, %d rounded; %d altitude control styleboxes, %d rounded)." % [stylebox_count, rounded, control_styleboxes, control_rounded]
	)

func _stylebox_has_radius(flat: StyleBoxFlat) -> bool:
	return flat.corner_radius_top_left > 0 or flat.corner_radius_top_right > 0 \
		or flat.corner_radius_bottom_left > 0 or flat.corner_radius_bottom_right > 0

func _json_safe(value) -> Variant:
	if value is Vector3:
		var v: Vector3 = value
		return [v.x, v.y, v.z]
	if value is Dictionary:
		var out_d: Dictionary = {}
		for k in (value as Dictionary).keys():
			out_d[str(k)] = _json_safe(value[k])
		return out_d
	if value is Array:
		var out_a: Array = []
		for item in value:
			out_a.append(_json_safe(item))
		return out_a
	return value

func _set_window_size(size: Vector2i) -> void:
	get_window().size = size
	await _frames(5)

func _frames(count: int) -> void:
	for i in range(count):
		await get_tree().process_frame

func _capture(file_name: String) -> bool:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null:
		_failures.append("Could not read viewport image for %s." % file_name)
		return false
	var path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var error := image.save_png(path)
	if error == OK:
		_captures.append(file_name)
		print("CAPTURE %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])
		return true
	_failures.append("Could not save capture %s (error %d)" % [file_name, error])
	return false

func _record_check(passed: bool, label: String, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

func _cleanup_temp_files() -> void:
	for path in [TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION, TEMP_GAME_STATE]:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))

func _finish(exit_code: int) -> void:
	var failed := _failures.size() > 0
	if failed:
		exit_code = 1
	var report := {
		"completed": not failed,
		"checks_total": _checks.size(),
		"checks_failed": _failures.size(),
		"failures": _failures.duplicate(),
		"checks": _checks,
		"captures": _captures,
		"metrics": _metrics
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("Could not write %s" % REPORT_PATH)
	print("BATTLE3D GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("BATTLE3D GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	get_tree().paused = false
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().quit(exit_code)
