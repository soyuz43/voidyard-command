extends Node

## Windowed GUI verification for live system cascades (power/fuel routes).
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/systems_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/systems_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/systems_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/systems_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/systems_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/systems_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/systems_gui_game_designs.json"

var _main = null
var _steps: Array[Dictionary] = []
var _checks: Array[Dictionary] = []
var _captures: Array[String] = []
var _failures: Array[String] = []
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
		_record_check("GUI verification runs with the windowed executable", false, "DisplayServer reports headless.")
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

	var staged := await _open_staged_battle()
	var battle = staged.get("battle")
	var target: ShipController = staged.get("target")
	if battle == null or target == null:
		_record_check("Systems GUI battle stages", false, "Could not open battle fixture.")
		await _finish(1)
		return
	var selected_typed: Array[ShipController] = [target]
	battle._set_selection(selected_typed)
	battle._refresh_hud()
	var pre_state: Dictionary = target.stats.get("module_states", {})
	var all_online := not (pre_state as Dictionary).is_empty()
	for raw_state in (pre_state as Dictionary).values():
		if raw_state is Dictionary and not bool((raw_state as Dictionary).get("online", true)):
			all_online = false
	var mount_before: MountComponentScript = target.mount_components[0]
	mount_before.current_yaw = deg_to_rad(42.0)
	mount_before.current_pitch = deg_to_rad(14.0)
	battle.advance_simulation(1.0 / 60.0)
	var pre_sever_yaw: float = target.mount_components[0].current_yaw
	var sever_result: Dictionary = _sever_edge_with_ray(target, "e001")
	var hit_edge := false
	for raw_hit in sever_result.get("structural", {}).get("edges_hit", []):
		if raw_hit is Dictionary and str((raw_hit as Dictionary).get("id", "")) == "e001":
			hit_edge = true
	var mount_after: MountComponentScript = target.mount_components[0]
	var post_module_states: Dictionary = target.stats.get("module_states", {})
	var offline_module_id := ""
	for raw_module_id in post_module_states.keys():
		var state_entry = post_module_states[raw_module_id]
		if state_entry is Dictionary and not bool((state_entry as Dictionary).get("online", true)):
			offline_module_id = str(raw_module_id)
			break
	_record_check(
		"Force-severing conduit edge e001 takes an engine/drive offline without yaw snap.",
		all_online and hit_edge and not offline_module_id.is_empty()
		and absf(mount_after.current_yaw - pre_sever_yaw) < 0.001
	)
	battle.advance_simulation(0.28)
	await _frames(4)
	var capture_slump_ok := await _capture("systems_01_offline_slump.png")
	var dimensionless := float(_log_value(battle, "time_to_first_offline"))
	var engagement: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	var log_lines: Array = battle.get_battle_log()
	var log_text := "\n".join(log_lines)
	_record_check(
		"HUD shows the offline badge/count and grouped battle-log line for the severed trunk.",
		_selection_contains_offline(battle, target)
		and log_text.contains("offline") and log_text.contains("fuel route") and log_text.contains("severed")
	)
	_record_check(
		"Offline mount slump capture written with telemetry first-offline timing.",
		capture_slump_ok and not log_lines.is_empty() and float(eng_prv(engagement, "time_to_first_offline", -1.0)) >= 0.0
	)
	_metrics["slump"] = {
		"pre_sever_yaw_deg": rad_to_deg(pre_sever_yaw),
		"mid_slump_yaw_deg": rad_to_deg(mount_after.current_yaw),
		"rest_yaw_deg": rad_to_deg(mount_after.rest_yaw),
		"state": str(mount_after.state),
		"offline_count": int(target.stats.get("offline_module_count", 0)),
		"battle_log": log_lines.duplicate()
	}
	await _frames(6)
	# F3 tinted modules and severed links.
	battle._toggle_debug_overlay()
	await _frames(4)
	var visual: Dictionary = target.get_visual_result()
	var module_nodes: Dictionary = visual.get("module_nodes", {})
	var link_nodes: Dictionary = visual.get("link_nodes", {})
	var offline_module_color := Color(0.0, 0.0, 0.0, 0.0)
	if not offline_module_id.is_empty() and module_nodes.has(offline_module_id):
		offline_module_color = _first_mesh_color(module_nodes[offline_module_id])
	var blocked_link_color := Color(0.0, 0.0, 0.0, 0.0)
	var blocked_link_id := ""
	for raw_link_id in link_nodes.keys():
		if str((target.structural_state.get("link_states", {}) as Dictionary).get(str(raw_link_id), "")) == "blocked":
			blocked_link_color = _first_mesh_color(link_nodes[raw_link_id])
			blocked_link_id = str(raw_link_id)
			break
	var capture_f3_ok := await _capture("systems_02_f3_links_modules.png")
	_record_check(
		"F3 capture shows offline module tint (ship.mount.offline) and severed link blocked color.",
		capture_f3_ok and battle._debug_enabled and bool(target._debug_visual_mode)
		and module_nodes.size() > 0 and link_nodes.size() > 0
		and _color_difference(offline_module_color, PaletteData.color("ship.mount.offline")) < 0.05
		and not blocked_link_id.is_empty()
		and _color_difference(blocked_link_color, PaletteData.color("ship.network.blocked")) < 0.05
	)
	_metrics["f3"] = {
		"offline_module_color": offline_module_color.to_html(false),
		"blocked_link_id": blocked_link_id,
		"blocked_link_color": blocked_link_color.to_html(false),
		"module_nodes": module_nodes.size(),
		"link_nodes": link_nodes.size()
	}
	battle._toggle_debug_overlay()
	await _frames(2)
	# Reroute restore after the damage-control delay.
	battle.advance_simulation(8.2)
	await _frames(5)
	var online_event := false
	for raw_event in battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online" \
				and str((raw_event as Dictionary).get("cause", "")) == "rerouted":
			online_event = true
	var restored_mount: MountComponentScript = target.mount_components[0]
	var restored_log := "\n".join(battle.get_battle_log())
	var final_engagement: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	var capture_restore_ok := await _capture("systems_03_rerouted_restore.png")
	var restored_states: Dictionary = target.stats.get("module_states", {})
	var restored_offline: Dictionary = restored_states.get(offline_module_id, {}) if restored_states.get(offline_module_id, {}) is Dictionary else {}
	_record_check(
		"Damage-control reroute restores the offline module, logs the online line, and records reroute telemetry.",
		capture_restore_ok and online_event
		and bool(restored_mount.online)
		and bool(restored_offline.get("online", false))
		and restored_log.contains("online") and restored_log.contains("damage-control reroute")
		and int(final_engagement.get("reroute_attempts", 0)) == 1
		and int(final_engagement.get("reroute_successes", 0)) == 1
		and float(target.stats.get("weapon_dps", 0.0)) > 0.0
	)
	_metrics["reroute"] = {
		"online_event": online_event,
		"mount_state": str(restored_mount.state),
		"weapon_dps": float(target.stats.get("weapon_dps", 0.0)),
		"attempts": int(final_engagement.get("reroute_attempts", 0)),
		"successes": int(final_engagement.get("reroute_successes", 0)),
		"battle_log": battle.get_battle_log(),
		"system_events": battle.get_system_events(),
		"telemetry_report": battle.get_telemetry_report_text()
	}
	battle._on_back_pressed()
	await _frames(3)
	await _finish(0)

func _make_live_design() -> ShipDesign:
	var graph := {
		"version": 4,
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n1", "pos": [2.0, 0.0, 0.0]},
			{"id": "n2", "pos": [2.0, 0.0, 2.0]},
			{"id": "n3", "pos": [0.0, 0.0, 2.0]}
		],
		"edges": [
			{"id": "e000", "a": "core", "b": "n1", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
			{"id": "e001", "a": "n1", "b": "n2", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
			{"id": "e002", "a": "n2", "b": "n3", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
			{"id": "e003", "a": "n3", "b": "core", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0}
		],
		"panels": [],
		"modules": [
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m001", "node": "n2", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
			{"id": "m002", "node": "n1", "type": "plasma_drive", "normal": [-1.0, 0.0, 0.0]},
			{"id": "m003", "node": "n3", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]},
			{"id": "m004", "node": "n2", "type": "damage_control", "normal": [0.0, 1.0, 0.0]}
		],
		"fatigue": {}
	}
	var design = ShipDesignScript.from_dict(graph, Catalog.shipbuilding)
	ResourceNetworkScript.auto_route_missing(design, Catalog.components, Catalog.shipbuilding)
	return design

func _open_staged_battle() -> Dictionary:
	_main._show_battle(_make_live_design())
	get_tree().paused = true
	await _frames(4)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("advance_simulation"):
		return {}
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships:
		if ship != target:
			_park_ship(ship, Vector3(45.0, 0.0, 45.0))
	for ship in battle._enemy_ships:
		_park_ship(ship, Vector3(-45.0, 0.0, -45.0))
	_park_ship(target, Vector3.ZERO, 0.0)
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")
	var camera = battle._camera
	if camera != null:
		camera.min_distance = 8.0
		camera.max_distance = 148.0
		camera.distance = 24.0
		camera.pitch = deg_to_rad(48.0)
		camera.yaw = deg_to_rad(38.0)
		camera.target = Vector3.ZERO
		camera._update_camera()
	return {"battle": battle, "target": target}

func _sever_edge_with_ray(ship: ShipController, edge_id: String, damage: float = 500.0) -> Dictionary:
	var state: Dictionary = ship.structural_state
	var metrics: Dictionary = state.get("edge_metrics", {})
	var metric: Dictionary = metrics.get(edge_id, {}) if metrics.get(edge_id, {}) is Dictionary else {}
	if metric.is_empty():
		return {}
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var center_sum := Vector3.ZERO
	var center_count := 0
	for raw_metric in metrics.values():
		if raw_metric is Dictionary:
			center_sum += (raw_metric as Dictionary).get("center", Vector3.ZERO)
			center_count += 1
	var hull_center := center_sum / float(maxi(center_count, 1))
	var outward := Vector3(center.x - hull_center.x, 0.0, center.z - hull_center.z)
	if outward.length_squared() <= 0.0001:
		outward = Vector3.RIGHT
	outward = outward.normalized()
	var local_origin := center + outward * 4.0
	var local_direction := -outward
	var world_origin := ship.to_global(local_origin)
	var world_point := ship.to_global(center)
	var world_direction := (ship.global_transform.basis * local_direction).normalized()
	ship.defense.clear_shields()
	ship._refresh_defense_mirror()
	var profile := {
		"shield_penetration": 0.95,
		"armor_penetration": 1000.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Heavy Rail",
		"weapon_id": "heavy_rail"
	}
	return ship.apply_damage(damage, world_point, world_direction, "kinetic", profile, null, world_origin)

func _selection_contains_offline(battle, _target) -> bool:
	return battle._selection_label.text.contains("SYSTEMS OFFLINE") \
		and battle._offline_badge_label != null and battle._offline_badge_label.visible \
		and battle._offline_badge_label.text.begins_with("OFFLINE")

func _log_value(battle, _key: String) -> float:
	var report: Dictionary = battle.telemetry.report()
	var systems: Dictionary = report.get("systems", {}) if report.get("systems", {}) is Dictionary else {}
	return float(systems.get("time_to_first_offline", -1.0))

func eng_prv(record: Dictionary, key: String, fallback: float) -> float:
	return float(record.get(key, fallback))

func _first_mesh_color(node) -> Color:
	if node == null or not is_instance_valid(node):
		return Color(0.0, 0.0, 0.0, 0.0)
	if node is MeshInstance3D:
		var mesh_instance: MeshInstance3D = node
		if mesh_instance.material_override is StandardMaterial3D:
			return (mesh_instance.material_override as StandardMaterial3D).albedo_color
	if node is Node:
		for child in node.get_children():
			var color := _first_mesh_color(child)
			if color.a > 0.0:
				return color
	return Color(0.0, 0.0, 0.0, 0.0)

func _color_difference(first: Color, second: Color) -> float:
	return absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b)

func _park_ship(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	ship.global_position = point
	ship.rotation.y = yaw
	ship.velocity = Vector3.ZERO
	ship.max_speed = 0.0
	ship.sensor_range = 0.0
	ship.set_roe_stance("hold_fire")

func _set_window_size(size: Vector2i) -> void:
	get_window().size = size
	await _frames(5)

func _frames(count: int) -> void:
	for index in range(count):
		await get_tree().process_frame

func _capture(file_name: String) -> bool:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var error := image.save_png(path)
	if error == OK:
		_captures.append(file_name)
		print("CAPTURE %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])
		return true
	_failures.append("Could not save capture %s (error %d)" % [file_name, error])
	return false

func _record_check(label: String, passed: bool, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

func _record_step(action: String, observed: String) -> void:
	_steps.append({"action": action, "observed": observed})
	print("STEP %s | %s" % [action, observed])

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
		"steps": _steps,
		"captures": _captures,
		"metrics": _metrics
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	else:
		push_error("Could not write %s" % REPORT_PATH)
	print("SYSTEMS GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("SYSTEMS GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().paused = false
	get_tree().quit(exit_code)
