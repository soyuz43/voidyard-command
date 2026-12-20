extends Node

## Windowed GUI verification for physical impact feedback and deterministic debris.
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/impact_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const DebrisMathScript = preload("res://scripts/combat/debris_math.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/impact_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/impact_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/impact_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/impact_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/impact_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/impact_gui_game_designs.json"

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

	var scenarios := [
		{"id": "panel_breach", "kind": "panel_breached", "capture": "impact_01_panel_breach.png", "damage": 6.0, "armor_penetration": 200.0, "max_shots": 30, "clear_shields": false},
		{"id": "penetration_spall", "kind": "panel_penetrated", "capture": "impact_02_penetration_spall.png", "damage": 4.0, "armor_penetration": 200.0, "max_shots": 24, "clear_shields": false},
		{"id": "destroy_burst", "kind": "panel_destroyed", "capture": "impact_03_destroy_burst.png", "damage": 250.0, "armor_penetration": 250.0, "max_shots": 12, "clear_shields": false},
		{"id": "keel_sever", "kind": "edge_severed", "capture": "impact_04_keel_sever.png", "damage": 140.0, "armor_penetration": 250.0, "max_shots": 40, "clear_shields": false},
		{"id": "ricochet", "kind": "armor_deflect", "capture": "impact_05_ricochet.png", "damage": 1.0, "armor_penetration": 0.0, "max_shots": 12, "clear_shields": true}
	]
	_metrics["descriptor_math"] = _measure_descriptor_math()
	_metrics["scenarios"] = []
	for raw_scenario in scenarios:
		var scenario: Dictionary = raw_scenario
		var result := await _run_scenario(scenario)
		(_metrics["scenarios"] as Array).append(result)
		_record_check(
			"Capture %s" % str(scenario.get("capture", "")),
			bool(result.get("kind_observed", false)) and bool(result.get("captured", false)),
			"kind=%s events=%s spawned=%d" % [
				str(scenario.get("kind", "")), str(result.get("kinds_observed", {})),
				int(result.get("fx_spawned", 0))]
		)

	await _finish(0)

func _measure_descriptor_math() -> Dictionary:
	var fx: Dictionary = Catalog.get_combat_config().get("impact_fx", {})
	var event := {
		"kind": "panel_destroyed", "part_id": "p000", "edge_id": "e000",
		"point_world": Vector3.ZERO, "normal_world": Vector3(1.0, 0.0, 0.0),
		"direction_world": Vector3(-1.0, 0.0, 0.0), "damage": 250.0, "tick": 23,
		"material": "steel", "part_span": 2.1, "part_thickness": 0.09,
		"ship_velocity": Vector3.ZERO, "ship_angular_velocity": Vector3.ZERO,
		"ship_origin_world": Vector3.ZERO, "ship_key": "bench", "weapon_id": ""
	}
	var total_usec := 0
	var worst_usec := 0
	var samples := 200
	var descriptors := 0
	for index in range(samples):
		event["tick"] = index
		var start := Time.get_ticks_usec()
		var built: Array = DebrisMathScript.build_descriptors(event, fx, 0.06)
		var elapsed := Time.get_ticks_usec() - start
		total_usec += elapsed
		worst_usec = maxi(worst_usec, elapsed)
		descriptors = built.size()
	return {
		"event": "panel_destroyed",
		"descriptors": descriptors,
		"avg_ms": float(total_usec) / float(samples) / 1000.0,
		"worst_ms": float(worst_usec) / 1000.0
	}

func _run_scenario(scenario: Dictionary) -> Dictionary:
	var staged: Dictionary = await _open_staged_battle()
	var battle = staged.get("battle")
	var target: ShipController = staged.get("target")
	if battle == null or target == null:
		return {"id": str(scenario.get("id", "")), "kind_observed": false, "captured": false}
	if bool(scenario.get("clear_shields", false)):
		target.defense.clear_shields()
		target._refresh_defense_mirror()
	var aim: Dictionary = _aim_data(target, -0.5)
	var aim_point: Vector3 = aim.get("aim_point", Vector3.ZERO)
	var muzzle: Vector3 = aim.get("muzzle", Vector3.ZERO)
	var direction: Vector3 = aim.get("direction", Vector3(-1.0, 0.0, 0.0))
	var wanted := str(scenario.get("kind", ""))
	var damage := float(scenario.get("damage", 10.0))
	var armor_penetration := float(scenario.get("armor_penetration", 100.0))
	var max_shots := int(scenario.get("max_shots", 12))
	var kinds_observed: Dictionary = {}
	var shots := 0
	for shot_index in range(max_shots):
		if not target.alive:
			break
		shots += 1
		var result: Dictionary = _fire(target, aim_point, direction, muzzle, damage, armor_penetration)
		for raw_event in result.get("impact_events", []):
			if raw_event is Dictionary:
				kinds_observed[str((raw_event as Dictionary).get("kind", ""))] = true
		if kinds_observed.has(wanted):
			break
		battle.advance_simulation(1.0 / 60.0)
	var kind_observed := kinds_observed.has(wanted)
	# Step a short burst so debris is visibly in flight when the screenshot is taken.
	battle.advance_simulation(0.08)
	await _frames(4)
	var capture_name := str(scenario.get("capture", ""))
	var capture_ok := false
	if not capture_name.is_empty():
		capture_ok = await _capture(capture_name)
	var counters: Dictionary = battle.get_impact_fx_counters()
	_metrics["last_fx_counters"] = counters
	var scenario_metrics := {
		"id": str(scenario.get("id", "")),
		"kind_wanted": wanted,
		"kind_observed": kind_observed,
		"kinds_observed": kinds_observed,
		"shots": shots,
		"captured": capture_ok,
		"fx_spawned": int(counters.get("spawned", 0)),
		"fx_live": int(counters.get("live", 0)),
		"fx_peak_live": int(counters.get("peak_live", 0)),
		"fx_despawned": int(counters.get("despawned", 0)),
		"fx_evictions": int(counters.get("evictions", 0)),
		"fx_by_kind": counters.get("by_kind", {})
	}
	if str(scenario.get("id", "")) == "keel_sever":
		scenario_metrics["frame_time"] = await _measure_frame_times(battle)
		scenario_metrics["battle_log"] = battle.get_battle_log()
		scenario_metrics["telemetry_report"] = battle.get_telemetry_report_text()
	_record_step("Captured %s" % capture_name, "wanted %s; shots=%d; kinds=%s" % [wanted, shots, str(kinds_observed)])
	battle._on_back_pressed()
	await _frames(3)
	return scenario_metrics

func _measure_frame_times(battle) -> Dictionary:
	var tick_samples_us: Array[int] = []
	for index in range(90):
		var start := Time.get_ticks_usec()
		battle.advance_simulation(1.0 / 60.0)
		tick_samples_us.append(Time.get_ticks_usec() - start)
	var average_usec := 0.0
	var max_usec := 0
	for raw_sample in tick_samples_us:
		average_usec += float(raw_sample)
		max_usec = maxi(max_usec, int(raw_sample))
	average_usec /= float(maxi(tick_samples_us.size(), 1))
	var render_start := Time.get_ticks_usec()
	await _frames(30)
	var render_elapsed_usec := Time.get_ticks_usec() - render_start
	return {
		"tick_avg_ms": average_usec / 1000.0,
		"tick_max_ms": float(max_usec) / 1000.0,
		"render_frame_avg_ms": float(render_elapsed_usec) / 30000.0,
		"samples": tick_samples_us.size()
	}

func _open_staged_battle() -> Dictionary:
	var design: ShipDesign = Catalog.make_default_design("leviathan_destroyer")
	_main._show_battle(design.duplicate_design())
	get_tree().paused = true
	await _frames(4)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("advance_simulation"):
		return {}
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships:
		if ship != target:
			_park_ship(ship, Vector3(400.0, 0.0, 400.0))
	for ship in battle._enemy_ships:
		_park_ship(ship, Vector3(400.0, 0.0, 400.0))
	_park_ship(target, Vector3.ZERO, 0.0)
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")
	var camera = battle._camera
	if camera != null:
		camera.min_distance = 8.0
		camera.max_distance = 148.0
		camera.distance = 19.0
		camera.pitch = deg_to_rad(46.0)
		camera.yaw = deg_to_rad(32.0)
		camera.target = Vector3.ZERO
		camera._update_camera()
	var fx_hud: Dictionary = battle.telemetry.get_fx_counters()
	if int(fx_hud.get("spawned", 0)) != 0:
		_record_check("Fresh battle starts with zero impact debris", false, str(fx_hud))
	return {"battle": battle, "target": target}

func _aim_data(target: ShipController, station_z: float) -> Dictionary:
	var geometry: Dictionary = (target.combat_config.get("structural", {}) as Dictionary).get("geometry", {})
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var fractions: Array = geometry.get("aim_height_fractions", [0.45])
	var aim_height := height * float(fractions[0] if not fractions.is_empty() else 0.45)
	var origin: Vector3 = target.global_position
	return {
		"aim_point": origin + Vector3(0.0, aim_height, station_z),
		"muzzle": origin + Vector3(40.0, aim_height, station_z),
		"direction": Vector3(-1.0, 0.0, 0.0)
	}

func _fire(target: ShipController, aim_point: Vector3, direction: Vector3, muzzle: Vector3, damage: float, armor_penetration: float) -> Dictionary:
	var component: Dictionary = Catalog.get_component("rail_cannon")
	var damage_type := str(component.get("damage_type", "kinetic"))
	var profile := {
		"shield_penetration": 0.95,
		"armor_penetration": armor_penetration,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": str(component.get("name", "Rail Cannon")),
		"weapon_id": "rail_cannon"
	}
	return target.apply_damage(damage, aim_point, direction, damage_type, profile, null, muzzle)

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

func _record_step(action: String, observed: String) -> void:
	_steps.append({"action": action, "observed": observed})
	print("STEP %s | %s" % [action, observed])

func _record_check(label: String, passed: bool, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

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
	print("IMPACT GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("IMPACT GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().paused = false
	get_tree().quit(exit_code)
