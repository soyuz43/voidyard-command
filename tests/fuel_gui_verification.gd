extends Node

## Windowed GUI verification for module damage, runtime fuel venting, HUD fuel
## readout, F3 module bars/tank readouts, and wreck vent handoff.
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/fuel_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/fuel_gui_verification_report.json"
const TEMP_DESIGNS := "res://.userdata/fuel_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/fuel_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/fuel_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/fuel_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/fuel_gui_game_designs.json"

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

	# Stage a custom module/fuel fixture in the real battle scene.
	_main._show_battle(_make_fuel_fixture_design())
	get_tree().paused = true
	await _frames(4)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("advance_simulation"):
		_record_check(false, "Fuel GUI battle stages", "Could not open battle fixture.")
		await _finish(1)
		return
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships:
		if ship != target:
			_park_ship(ship, Vector3(45.0, 0.0, 45.0))
	for ship in battle._enemy_ships:
		_park_ship(ship, Vector3(-45.0, 0.0, -45.0))
	_park_ship(target, Vector3.ZERO, 0.0)
	target.set_roe_stance("hold_fire")
	_set_camera(battle, Vector3.ZERO, 23.0, deg_to_rad(44.0), deg_to_rad(38.0))

	# 1. Tank rupture smoke -> orange fuel mist capture.
	var tank_base := float(target.structural_state.get("module_base_integrity", {}).get("m_tank", 0.0))
	_runtime_module_ray(target, "m_tank", tank_base * 0.45)
	battle.advance_simulation(0.30)
	await _frames(5)
	var mist_counters: Dictionary = battle.get_impact_fx_counters()
	var mist_particles := int((mist_counters.get("by_kind", {}) as Dictionary).get("fuel_mist", 0))
	var mist_capture_ok := await _capture("fuel_01_tank_rupture_mist.png")
	var tank_state: Dictionary = target.structural_state.get("fuel_state", {}).get("tanks", {}).get("m_tank", {})
	_record_check(
		mist_capture_ok and mist_particles > 0
		and str(target.structural_state.get("module_state", {}).get("m_tank", "")) == "breached"
		and float(tank_state.get("amount", 0.0)) < float(tank_state.get("capacity", 0.0))
		and float(tank_state.get("opening_area", 0.0)) > 0.0
		and target.system_events.any(func(event): return str(event.get("kind", "")) == "tank_ruptured")
		and target.system_events.any(func(event): return str(event.get("kind", "")) == "fuel_vented" and str(event.get("phase", "")) == "start"),
		"Tank rupture capture shows deterministic orange fuel-mist emitters and tank_ruptured/fuel_vented start events."
	)
	_metrics["tank_rupture"] = {
		"fuel_mist_spawned": mist_particles,
		"tank": tank_state.duplicate(true),
		"battle_log": battle.get_battle_log()
	}

	# 2. Reactor kill in place -> 0.12.0 cascade capture.
	var shield_before := float(target.stats.get("shield_capacity", 0.0))
	var dps_before := float(target.stats.get("weapon_dps", 0.0))
	_runtime_module_ray(target, "m_reactor", 60.0)
	battle.advance_simulation(0.35)
	await _frames(5)
	var reactor_capture_ok := await _capture("fuel_02_reactor_kill_cascade.png")
	var reactor_events: Array = battle.get_system_events()
	var reactor_killed := false
	var supply_lost_count := 0
	for raw_event in reactor_events:
		if not (raw_event is Dictionary):
			continue
		var event: Dictionary = raw_event
		if str(event.get("kind", "")) == "module_destroyed" and str(event.get("module_id", "")) == "m_reactor":
			reactor_killed = true
		if str(event.get("kind", "")) == "module_offline" and str(event.get("cause", "")) == "supply_lost":
			supply_lost_count += 1
	_record_check(
		reactor_capture_ok and reactor_killed and supply_lost_count >= 1
		and shield_before > 0.0 and absf(float(target.stats.get("shield_capacity", 0.0))) < 0.001
		and dps_before > 0.0 and float(target.stats.get("weapon_dps", 0.0)) <= 0.001
		and not target.mount_components.is_empty()
		and not target.mount_components[0].online
		and str(target.mount_components[0].state) == MountComponentScript.STATE_OFFLINE,
		"Reactor kill capture shows module_destroyed plus supply_lost battery/shield/mount cascade."
	)
	_metrics["reactor_cascade"] = {
		"shield_before": shield_before,
		"shield_after": float(target.stats.get("shield_capacity", 0.0)),
		"offline_module_count": int(target.stats.get("offline_module_count", 0)),
		"events": reactor_events.duplicate(true)
	}

	# 3. HUD runtime "Fuel remaining" readout capture.
	var selected: Array[ShipController] = [target]
	battle._set_selection(selected)
	battle._refresh_hud()
	await _frames(4)
	var hud_capture_ok := await _capture("fuel_03_hud_fuel_readout.png")
	var hud_fuel_text := str(battle._fuel_remaining_label.text) if battle._fuel_remaining_label != null else ""
	_record_check(
		hud_capture_ok and hud_fuel_text.contains("FUEL REMAINING")
		and hud_fuel_text.contains("/") and battle._selection_label.text.contains("SELECTED:"),
		"HUD capture shows the runtime FUEL REMAINING readout alongside the selected ship status."
	)
	_metrics["hud_fuel"] = {
		"fuel_label": hud_fuel_text,
		"selection_label": str(battle._selection_label.text)
	}

	# 4. F3 module integrity bars + tank level readouts capture.
	battle._toggle_debug_overlay()
	battle._debug_overlay.refresh()
	await _frames(5)
	var f3_capture_ok := await _capture("fuel_04_f3_module_bars.png")
	var f3_state: Dictionary = battle._debug_overlay.get_module_debug_state()
	_record_check(
		f3_capture_ok and battle._debug_enabled
		and int(f3_state.get("modules", 0)) >= 4 and int(f3_state.get("bars", 0)) >= 4
		and not (f3_state.get("tank_readouts", []) as Array).is_empty()
		and str((f3_state.get("tank_readouts", []) as Array)[0]).contains("FUEL")
		and battle._debug_overlay._module_labels_root.get_child_count() >= 1,
		"F3 capture renders module integrity bars and tank level readouts."
	)
	_metrics["f3"] = {
		"debug_state": f3_state,
		"label_nodes": battle._debug_overlay._module_labels_root.get_child_count()
	}
	battle._toggle_debug_overlay()
	await _frames(2)

	# 5. Wreck vent handoff capture on a volumetric sealed ship.
	_main._show_battle(_make_volumetric_design())
	get_tree().paused = true
	await _frames(4)
	var wreck_battle = _main._current_screen
	if wreck_battle != null and wreck_battle.has_method("advance_simulation"):
		var wreck_target: ShipController = wreck_battle._player_ships[0]
		for ship in wreck_battle._player_ships:
			if ship != wreck_target:
				_park_ship(ship, Vector3(45.0, 0.0, 45.0))
		for ship in wreck_battle._enemy_ships:
			_park_ship(ship, Vector3(-45.0, 0.0, -45.0))
		_park_ship(wreck_target, Vector3.ZERO, 0.0)
		_set_camera(wreck_battle, Vector3.ZERO, 24.0, deg_to_rad(46.0), deg_to_rad(36.0))
		var tanks_before: Dictionary = FuelSystemScript.tank_amount_snapshot(wreck_target.structural_state)
		var pressures_before: Dictionary = CompartmentSystemScript.pressure_snapshot(wreck_target.structural_state)
		var fx_before: Dictionary = wreck_battle.get_impact_fx_counters()
		wreck_target.apply_damage(999999.0, wreck_target.global_position, Vector3.ZERO, "kinetic")
		await _frames(3)
		var wreck_snapshot_capture_ok := await _capture("fuel_05_wreck_vent_handoff.png")
		var wrecks: Array = wreck_battle.get_wrecks()
		var wreck = wrecks[0] if not wrecks.is_empty() else null
		var wreck_state: Dictionary = wreck.get_debug_state() if wreck != null else {}
		var wreck_snapshot: Dictionary = wreck_state.get("wreck_snapshot", {}) if wreck_state.get("wreck_snapshot", {}) is Dictionary else {}
		var fx_after: Dictionary = wreck_battle.get_impact_fx_counters()
		var fuel_burst := int((fx_after.get("by_kind", {}) as Dictionary).get("fuel_mist", 0)) - int((fx_before.get("by_kind", {}) as Dictionary).get("fuel_mist", 0))
		_record_check(
			wreck_snapshot_capture_ok and wreck != null
			and not tanks_before.is_empty() and not pressures_before.is_empty()
			and (wreck_snapshot.get("tank_amounts", {}) as Dictionary) == tanks_before
			and (wreck_snapshot.get("compartment_pressures", {}) as Dictionary) == pressures_before
			and fuel_burst > 0,
			"Wreck handoff capture shows tank/pressure snapshot transfer and one-time deterministic vent FX."
		)
		_metrics["wreck_handoff"] = {
			"tank_amounts": wreck_snapshot.get("tank_amounts", {}),
			"compartment_pressures": wreck_snapshot.get("compartment_pressures", {}),
			"fuel_mist_burst": fuel_burst
		}
	else:
		_record_check(false, "Wreck handoff capture stages", "Volumetric wreck battle unavailable.")

	await _finish(0)

func _make_fuel_fixture_design() -> ShipDesign:
	var modules: Array = [
		{"id": "m_reactor", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_engine", "node": "n1", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_tank", "node": "n3", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_shield", "node": "n2", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_weapon", "node": "n2", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]}
	]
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
		"modules": modules,
		"fatigue": {}
	}
	var design = ShipDesign.from_dict(graph, Catalog.shipbuilding)
	ResourceNetworkScript.auto_route_missing(design, Catalog.components, Catalog.shipbuilding)
	return design

func _make_volumetric_design() -> ShipDesign:
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("bastion_frigate", Catalog.components)
	return ShipDesign.from_dict(blueprint, Catalog.shipbuilding)

func _runtime_module_ray(ship: ShipController, module_id: String, amount: float) -> Array:
	var state: Dictionary = ship.structural_state
	var metric: Dictionary = state.get("module_metrics", {}).get(module_id, {})
	if metric.is_empty():
		return []
	var center_local: Vector3 = metric.get("center", Vector3.ZERO)
	var origin_local := center_local + Vector3(0.0, 5.0, 0.0)
	var direction_local := Vector3(0.0, -1.0, 0.0)
	var world_origin: Vector3 = ship.to_global(origin_local)
	var world_point: Vector3 = ship.to_global(center_local)
	var world_direction: Vector3 = (ship.global_transform.basis * direction_local).normalized()
	var profile := {
		"shield_penetration": 1.0,
		"armor_penetration": 1000.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Fuel GUI Probe",
		"weapon_id": "fuel_gui_probe"
	}
	ship.defense.clear_shields()
	ship._refresh_defense_mirror()
	var result: Dictionary = {}
	return ship._resolve_structural_impact(amount, world_point, world_direction, "kinetic", profile, null, world_origin, result, amount)

func _park_ship(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	ship.global_position = point
	ship.rotation.y = yaw
	ship.velocity = Vector3.ZERO
	ship.max_speed = 0.0
	ship.sensor_range = 0.0
	ship.set_roe_stance("hold_fire")

func _set_camera(battle, target_point: Vector3, distance: float, pitch: float, yaw: float) -> void:
	var camera = battle._camera
	if camera == null:
		return
	camera.min_distance = 8.0
	camera.max_distance = 148.0
	camera.distance = distance
	camera.pitch = pitch
	camera.yaw = yaw
	camera.target = target_point
	camera._update_camera()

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
	print("FUEL GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("FUEL GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and not failed else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	_cleanup_temp_files()
	get_tree().paused = false
	get_tree().quit(exit_code)
