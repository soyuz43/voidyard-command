extends Node

## Windowed GUI verification for compartment pressure, venting, explosive
## decompression, vapor FX, F3 pressure view, and battle-log surfaces.
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/pressure_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/pressure_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/pressure_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/pressure_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/pressure_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/pressure_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/pressure_gui_game_designs.json"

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
	var staged := await _open_staged_battle()
	var battle = staged.get("battle")
	var target: ShipController = staged.get("target")
	if battle == null or target == null:
		_record_check(false, "Pressure GUI battle stages", "Could not open battle fixture.")
		await _finish(1)
		return
	var pressure_cfg: Dictionary = Catalog.get_combat_config().get("pressure", {}) if Catalog.get_combat_config().get("pressure", {}) is Dictionary else {}
	var topology: Dictionary = target.structural_state.get("compartments", {})
	_record_check(
		bool(topology.get("enabled", false))
		and not (topology.get("compartments", {}) as Dictionary).is_empty()
		and float(topology.get("compartments", {}).get("A", {}).get("pressure", 0.0)) > 0.0,
		"Volumetric Bastion derives a seeded pressurized compartment in battle."
	)
	var panel := _external_panel(target.structural_state, true)
	var panel_id := str(panel.get("panel_id", ""))
	var panel_base := float(target.structural_state.get("panel_base_integrity", {}).get(panel_id, 0.0))
	_runtime_pressure_ray(target, panel_id, panel_base * 0.48)
	battle.advance_simulation(0.28)
	await _frames(5)
	var leak_vapor: Dictionary = battle.get_impact_fx_counters()
	var leak_pressure := _first_pressure(target)
	var leak_capture_ok := await _capture("pressure_01_slow_leak_plume.png")
	var leak_log := "\n".join(battle.get_battle_log())
	_record_check(
		leak_capture_ok and leak_pressure < 101.3 and leak_pressure > 20.0
		and int((leak_vapor.get("by_kind", {}) as Dictionary).get("vapor", 0)) > 0
		and leak_log.contains("Venting started")
		and not leak_log.contains("Explosive decompression")
		and not target.system_events.any(func(event): return str(event.get("kind", "")) == "explosive_decompression"),
		"Slow breach capture shows a deterministic venting vapor plume without explosive classification."
	)
	_metrics["slow_leak"] = {
		"panel_id": panel_id,
		"pressure_after": leak_pressure,
		"vapor_spawned": int((leak_vapor.get("by_kind", {}) as Dictionary).get("vapor", 0)),
		"log": battle.get_battle_log()
	}
	var before_blow_log := "\n".join(battle.get_battle_log())
	_runtime_pressure_ray(target, panel_id, panel_base * 2.0)
	var blow_structural: Dictionary = target.last_damage_result.get("structural", {}) if target.last_damage_result.get("structural", {}) is Dictionary else {}
	var consequences: Array = blow_structural.get("pressure_consequences", [])
	var descriptor: Dictionary = consequences[0] if not consequences.is_empty() else {}
	var vent_local: Vector3 = descriptor.get("vent_normal", Vector3.ZERO)
	var vent_world := (target.global_transform.basis * vent_local).normalized() if vent_local.length_squared() > 0.000001 else Vector3.ZERO
	var applied: Vector3 = target.last_external_impulse
	var max_impulse := float(pressure_cfg.get("max_impulse_dv", 6.0))
	battle.advance_simulation(0.18)
	await _frames(5)
	var blow_vapor: Dictionary = battle.get_impact_fx_counters()
	var blow_capture_ok := await _capture("pressure_02_blowout_kick.png")
	var blow_log := "\n".join(battle.get_battle_log())
	var explosive_event: Dictionary = {}
	for raw_event in target.system_events:
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "explosive_decompression":
			explosive_event = raw_event
	var expected_line := "Explosive decompression \u2014 compartment %s (large shell breach)." % str(explosive_event.get("label", "A"))
	_record_check(
		blow_capture_ok and not explosive_event.is_empty()
		and applied.length() > 0.0 and applied.length() <= max_impulse + 0.0001
		and vent_world.length_squared() > 0.000001 and applied.dot(vent_world) < -0.0001
		and target.crew_shock_active
		and blow_log.contains(expected_line)
		and blow_log.contains("Venting started")
		and int((blow_vapor.get("by_kind", {}) as Dictionary).get("vapor", 0)) > int((leak_vapor.get("by_kind", {}) as Dictionary).get("vapor", 0)),
		"Blowout capture shows the explosive plume, bounded opposite-normal kick, crew shock, and decompression log line."
	)
	_metrics["blowout"] = {
		"impulse": applied.snapped(Vector3.ONE * 0.001),
		"impulse_length": applied.length(),
		"vent_normal_world": vent_world,
		"crew_shock_time": target.crew_shock_time_left,
		"vapor_spawned": int((blow_vapor.get("by_kind", {}) as Dictionary).get("vapor", 0)),
		"log": battle.get_battle_log()
	}
	# F3 pressure view: fill tint, leak arrows, opening-area labels.
	battle._toggle_debug_overlay()
	battle._debug_overlay.refresh()
	await _frames(4)
	var f3_capture_ok := await _capture("pressure_03_f3_pressure_view.png")
	var f3_state: Dictionary = battle._debug_overlay.get_compartment_debug_state()
	var labels: Array = f3_state.get("labels", [])
	_record_check(
		f3_capture_ok and battle._debug_enabled and bool(target._debug_visual_mode)
		and battle._debug_overlay._compartment_instance.visible
		and int(f3_state.get("compartments", 0)) >= 1
		and int(f3_state.get("openings", 0)) >= 1
		and int(f3_state.get("arrows", 0)) >= 1
		and not labels.is_empty() and str(labels[0]).contains("m2"),
		"F3 pressure view renders compartment fill tint, leak-direction arrows, and opening-area labels."
	)
	_metrics["f3"] = {
		"debug_state": f3_state,
		"compartment_mesh_visible": battle._debug_overlay._compartment_instance.visible,
		"label_nodes": battle._debug_overlay._compartment_labels_root.get_child_count()
	}
	# Log lines capture with F3 off so the battle log panel is readable.
	battle._toggle_debug_overlay()
	battle._debug_overlay.refresh()
	await _frames(3)
	var log_capture_ok := await _capture("pressure_04_log_lines.png")
	var final_log: Array = battle.get_battle_log()
	var report_text: String = battle.get_telemetry_report_text()
	var telemetry_record: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	_record_check(
		log_capture_ok
		and battle._battle_log_label != null and battle._battle_log_label.text.contains("Explosive decompression")
		and battle._battle_log_label.text.contains("Venting started")
		and final_log.any(func(line): return str(line).contains(expected_line))
		and int(telemetry_record.get("compartments_breached", 0)) >= 1
		and int(telemetry_record.get("explosive_count", 0)) >= 1
		and float(telemetry_record.get("time_to_first_decompression", -1.0)) >= 0.0
		and float(telemetry_record.get("peak_vent_rate", 0.0)) > 0.0
		and float(telemetry_record.get("gas_vented", 0.0)) > 0.0
		and int(telemetry_record.get("pressure_load_count", 0)) > 0
		and report_text.contains("PRESSURE breached=")
		and report_text.contains("explosive="),
		"Battle log panel and telemetry report surface decompression, venting, peak rate, gas vented, and pressure_load counts."
	)
	_metrics["surfaces"] = {
		"battle_log": final_log,
		"battle_log_label": str(battle._battle_log_label.text) if battle._battle_log_label != null else "",
		"telemetry_report": report_text
	}
	battle._on_back_pressed()
	await _frames(3)
	await _finish(0)

func _external_panel(state: Dictionary, smallest: bool) -> Dictionary:
	var topology: Dictionary = state.get("compartments", {})
	var compartments: Dictionary = topology.get("compartments", {})
	var best: Dictionary = {}
	var best_area := INF if smallest else -1.0
	for raw_id in topology.get("order", []):
		var comp: Dictionary = compartments.get(str(raw_id), {})
		if not bool(comp.get("seeded", false)):
			continue
		for raw_boundary in comp.get("boundaries", []):
			if not (raw_boundary is Dictionary):
				continue
			var boundary: Dictionary = raw_boundary
			if not str(boundary.get("neighbor", "")).is_empty():
				continue
			var area := float(boundary.get("area", 0.0))
			if (smallest and area < best_area) or (not smallest and area > best_area):
				best_area = area
				best = boundary
		break
	return best

func _first_pressure(ship: ShipController) -> float:
	var topology: Dictionary = ship.structural_state.get("compartments", {})
	for raw_id in topology.get("order", []):
		var comp: Dictionary = (topology.get("compartments", {}) as Dictionary).get(str(raw_id), {})
		if bool(comp.get("seeded", false)):
			return float(comp.get("pressure", 0.0))
	return 0.0

func _runtime_pressure_ray(ship: ShipController, panel_id: String, amount: float) -> Array:
	var state: Dictionary = ship.structural_state
	var metric: Dictionary = state.get("panel_metrics", {}).get(panel_id, {})
	if metric.is_empty():
		return []
	var center: Vector3 = metric.get("center", Vector3.ZERO)
	var normal: Vector3 = metric.get("normal", Vector3.UP)
	if normal.length_squared() <= 0.000001:
		normal = Vector3.UP
	normal = normal.normalized()
	var local_origin := center + normal * 4.0
	var local_direction := -normal
	var world_origin := ship.to_global(local_origin)
	var world_point := ship.to_global(center)
	var world_direction := (ship.global_transform.basis * local_direction).normalized()
	var profile := {
		"shield_penetration": 1.0,
		"armor_penetration": 1000.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Pressure Probe",
		"weapon_id": "pressure_probe"
	}
	var result: Dictionary = {}
	return ship._resolve_structural_impact(amount, world_point, world_direction, "kinetic", profile, null, world_origin, result, amount)

func _make_pressure_design() -> ShipDesign:
	var blueprint: Dictionary = HullTemplateGenerator.generate_blueprint("bastion_frigate", Catalog.components)
	return ShipDesign.from_dict(blueprint, Catalog.shipbuilding)

func _open_staged_battle() -> Dictionary:
	_main._show_battle(_make_pressure_design())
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
	target.set_roe_stance("hold_fire")
	var camera = battle._camera
	if camera != null:
		camera.min_distance = 8.0
		camera.max_distance = 148.0
		camera.distance = 21.0
		camera.pitch = deg_to_rad(46.0)
		camera.yaw = deg_to_rad(38.0)
		camera.target = Vector3.ZERO
		camera._update_camera()
	return {"battle": battle, "target": target}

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
	print("PRESSURE GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("PRESSURE GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().paused = false
	get_tree().quit(exit_code)
