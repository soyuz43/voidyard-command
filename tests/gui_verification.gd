extends Node

## GUI-executable verification pass for the readability and tuning milestone.
##
## Run with the windowed Godot executable (not --headless):
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/gui_verification.tscn
##
## The Leviathan 2v2 is driven by the normal BattleScreen AI and fixed-tick
## simulation; no damage is injected. Frames are captured when the first keel
## girder actually severs and detaches a section.

const MainScene = preload("res://scenes/main.tscn")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/gui_verification_report.json"
const MAX_REALTIME_MS := 160000

var _main = null
var _detachment_events: Array[Dictionary] = []
var _keel_detachment: Dictionary = {}
var _keel_parent = null
var _keel_section = null
var _keel_section_origin := Vector3.ZERO
var _captured_detachment := false
var _capture_notes: Dictionary = {}
var _leviathan_bounds := Vector3.ZERO
var _kestrel_bounds := Vector3.ZERO

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	GameState.save_path = "res://.userdata/gui_verification_designs.json"
	GameState.designs.clear()
	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(8)
	_main._hide_menu()
	await _frames(4)

	var shipyard = _main._current_screen
	await _capture_shipyard(shipyard)
	await _capture_blueprint_comparison()
	var battle_report: Dictionary = await _run_capital_2v2()
	_write_report(battle_report)
	GameState.save_path = GameState.SAVE_PATH
	get_tree().paused = false
	get_tree().quit(0)

func _capture_shipyard(shipyard) -> void:
	shipyard._select_hull("leviathan_destroyer")
	await _frames(6)
	shipyard._editor.fit_camera_to_design()
	await _frames(4)
	await _capture("verify_shipyard_leviathan_skeleton.png")
	var skeleton_visuals: Dictionary = shipyard._editor.get_visual_result()
	_leviathan_bounds = _visual_bounds_size(skeleton_visuals)
	shipyard._editor.set_silhouette_enabled(true)
	shipyard._editor.fit_camera_to_design()
	await _frames(5)
	await _capture("verify_shipyard_leviathan_silhouette.png")
	var silhouette_visuals: Dictionary = shipyard._editor.get_visual_result()
	shipyard._editor.set_silhouette_enabled(false)
	shipyard._select_hull("kestrel_corvette")
	await _frames(6)
	shipyard._editor.fit_camera_to_design()
	await _frames(4)
	await _capture("verify_shipyard_kestrel_skeleton.png")
	var kestrel_visuals: Dictionary = shipyard._editor.get_visual_result()
	_kestrel_bounds = _visual_bounds_size(kestrel_visuals)
	print("SHIPYARD_VISUALS leviathan=%s silhouette=%s kestrel=%s" % [
		str(skeleton_visuals.get("counts", {})), str(silhouette_visuals.get("counts", {})),
		str(kestrel_visuals.get("counts", {}))])
	print("SHIPYARD_BOUNDS leviathan=%s kestrel=%s" % [
		str(_visual_bounds_size(skeleton_visuals)), str(_visual_bounds_size(kestrel_visuals))])

func _capture_blueprint_comparison() -> void:
	var custom_design: ShipDesign = _make_custom_bastion_design()
	var hull: Dictionary = Catalog.get_hull(custom_design.hull_id)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(
		hull, custom_design, Catalog.components, Catalog.get_combat_config(), Catalog.shipbuilding)
	var validation: Dictionary = ShipCalculatorScript.validate_graph(hull, stats, custom_design, Catalog.shipbuilding)
	print("CUSTOM_BLUEPRINT valid=%s name=%s nodes=%d edges=%d panels=%d modules=%d mass=%.1f" % [
		str(validation.get("valid", false)), custom_design.name, custom_design.nodes.size(),
		custom_design.edges.size(), custom_design.panels.size(), custom_design.modules.size(), float(stats.get("mass", 0.0))])
	_main._show_battle(custom_design)
	await _frames(8)
	var battle = _main._current_screen
	if str(battle._player_design.name) != custom_design.name:
		push_error("Custom blueprint did not survive battle validation.")
	battle._toggle_pause()
	await _frames(3)
	battle._pause_overlay.visible = false
	var player_ship: ShipController = battle._player_ships[0]
	var enemy_ship: ShipController = battle._enemy_ships[0]
	battle._camera.yaw = deg_to_rad(38.0)
	battle._camera.pitch = deg_to_rad(48.0)
	battle._camera.target = player_ship.global_position
	battle._camera.distance = 36.0
	battle._camera._update_camera()
	await _frames(3)
	await _capture("verify_battle_custom_blueprint.png")
	battle._camera.target = enemy_ship.global_position
	battle._camera.distance = 36.0
	battle._camera._update_camera()
	await _frames(3)
	await _capture("verify_battle_stock_blueprint.png")
	battle._camera.yaw = 0.0
	battle._camera.pitch = deg_to_rad(60.0)
	battle._camera.target = Vector3.ZERO
	battle._camera.distance = 96.0
	battle._camera._update_camera()
	await _frames(3)
	await _capture("verify_battle_team_overview.png")
	var player_visual: Dictionary = player_ship.get_visual_result()
	var enemy_visual: Dictionary = enemy_ship.get_visual_result()
	print("BLUEPRINT_COMPARISON player_counts=%s enemy_counts=%s player_bounds=%s enemy_bounds=%s" % [
		str(player_visual.get("counts", {})), str(enemy_visual.get("counts", {})),
		str(_visual_bounds_size(player_visual)), str(_visual_bounds_size(enemy_visual))])
	var player_color: Color = player_ship._team_color()
	var enemy_color: Color = enemy_ship._team_color()
	print("TEAM_COLORS player=%s enemy=%s difference=%.3f" % [
		player_color.to_html(false), enemy_color.to_html(false), _color_difference(player_color, enemy_color)])
	print("HULL_BOUNDS kestrel_visual=%s player_custom=%s enemy_stock=%s" % [
		str(_kestrel_bounds),
		str(_visual_bounds_size(player_visual)), str(_visual_bounds_size(enemy_visual))])
	battle._toggle_pause()
	battle._on_back_pressed()
	await _frames(4)

func _run_capital_2v2() -> Dictionary:
	var leviathan: ShipDesign = Catalog.make_default_design("leviathan_destroyer")
	_main._show_battle(leviathan)
	await _frames(8)
	var battle = _main._current_screen
	battle._section_detacher.section_detached.connect(_on_section_detached)
	await _capture("verify_battle_leviathan_start.png")
	var start_realtime := Time.get_ticks_msec()
	var start_tick: int = battle._simulation_tick
	var detachment_snapshot: Dictionary = {}
	while not battle._finished and Time.get_ticks_msec() - start_realtime < MAX_REALTIME_MS:
		await get_tree().process_frame
		if not _captured_detachment and not _keel_detachment.is_empty():
			_captured_detachment = true
			# Let the separation impulse move the section and the banner settle.
			await get_tree().create_timer(0.35).timeout
			get_tree().paused = true
			battle._camera.target = Vector3.ZERO
			battle._camera.distance = 116.0
			battle._camera._update_camera()
			await _frames(2)
			await _capture("verify_battle_leviathan_detachment.png")
			detachment_snapshot = _detachment_snapshot(battle)
			battle._toggle_debug_overlay()
			battle._debug_overlay.refresh()
			await _frames(3)
			await _capture("verify_battle_leviathan_telemetry.png")
			battle._toggle_debug_overlay()
			if _keel_section != null and is_instance_valid(_keel_section):
				var focus: Vector3 = _keel_section.global_position
				if _keel_parent != null and is_instance_valid(_keel_parent):
					focus = focus.lerp(_keel_parent.global_position, 0.35)
				battle._camera.target = focus
				battle._camera.distance = 36.0
				battle._camera._update_camera()
				await _frames(3)
				await _capture("verify_battle_detached_closeup.png")
			battle._camera.target = Vector3.ZERO
			battle._camera.distance = 116.0
			battle._camera._update_camera()
			get_tree().paused = false
			await _frames(2)
	var real_elapsed := float(Time.get_ticks_msec() - start_realtime) / 1000.0
	var sim_elapsed := float(battle._simulation_tick - start_tick) / maxf(float(battle._tick_rate), 1.0)
	await _frames(3)
	await _capture("verify_battle_leviathan_end.png")
	var report := {
		"finished": bool(battle._finished),
		"real_elapsed_seconds": real_elapsed,
		"simulation_elapsed_seconds": sim_elapsed,
		"simulation_ticks": int(battle._simulation_tick - start_tick),
		"detachment_snapshot": detachment_snapshot,
		"telemetry_report": battle.get_telemetry_report_text(),
		"telemetry": battle.telemetry.report(),
		"battle_log": battle.get_battle_log(),
		"detachment_events": _detachment_events
	}
	print("\n=== GUI 2V2 VERIFICATION: LEVIATHAN VS STOCK LEVIATHAN ===")
	print("finished=%s real=%.2fs sim=%.2fs" % [str(report["finished"]), real_elapsed, sim_elapsed])
	print(battle.get_telemetry_report_text())
	print("DETACHMENT_SNAPSHOT %s" % JSON.stringify(detachment_snapshot))
	var log_text := "\n".join(battle.get_battle_log())
	print("LOG_NAMES_MATERIAL_AND_TYPE material=%s type=%s" % [
		str(log_text.contains("(steel ") or log_text.contains("(aluminum ")),
		str(log_text.contains("keel_beam") or log_text.contains("cross_brace") or log_text.contains("i_beam") or log_text.contains("truss_strut"))])
	var kill_lines: Array = []
	for raw_record in (report["telemetry"] as Dictionary).get("engagements", []):
		var record: Dictionary = raw_record
		if float(record.get("kill_time", -1.0)) >= 0.0:
			kill_lines.append("%s %.2fs" % [str(record.get("target_name", "")), float(record.get("kill_time", 0.0))])
	print("KILL_TIMES %s" % ", ".join(kill_lines))
	battle._on_back_pressed()
	await _frames(3)
	return report

func _on_section_detached(parent_ship, section, event: Dictionary, pivot_world: Vector3) -> void:
	var node_ids: Array = event.get("node_ids", [])
	var sever_info: Array = event.get("severed_edges", [])
	var girder_details: Array = []
	var has_keel := false
	for raw_info in sever_info:
		if not (raw_info is Dictionary):
			continue
		var info: Dictionary = raw_info
		girder_details.append({
			"edge_id": str(info.get("edge_id", "")),
			"material": str(info.get("material", "")),
			"girder_type": str(info.get("girder_type", "")),
			"weapon": str(info.get("weapon", "")),
			"source_id": str(info.get("source_id", ""))
		})
		if str(info.get("girder_type", "")) == "keel_beam":
			has_keel = true
	var record := {
		"parent_name": str(parent_ship.display_name) if parent_ship != null and is_instance_valid(parent_ship) else "",
		"team": int(parent_ship.team) if parent_ship != null and is_instance_valid(parent_ship) else -1,
		"section_id": str(event.get("section_id", "")),
		"node_count": node_ids.size(),
		"node_ids": node_ids.duplicate(),
		"edge_ids": (event.get("edge_ids", []) as Array).duplicate(),
		"module_ids": (event.get("module_ids", []) as Array).duplicate(),
		"severed_edges": girder_details,
		"pivot_world": pivot_world,
		"sim_time": float(event.get("sim_time", 0.0))
	}
	_detachment_events.append(record)
	if _keel_detachment.is_empty() and has_keel:
		_keel_detachment = record
		_keel_parent = parent_ship
		_keel_section = section
		_keel_section_origin = section.global_position if section != null and is_instance_valid(section) else pivot_world

func _detachment_snapshot(battle) -> Dictionary:
	var snapshot: Dictionary = {
		"event": _keel_detachment.duplicate(true),
		"banner_visible": battle._detachment_banner_panel != null and battle._detachment_banner_panel.visible,
		"banner_text": battle._detachment_banner_label.text if battle._detachment_banner_label != null else "",
		"battle_log": battle.get_battle_log(),
		"detached_count": battle.get_detached_sections().size(),
		"section_separation_distance": 0.0,
		"section_linear_velocity": Vector3.ZERO,
		"section_angular_velocity": Vector3.ZERO,
		"section_team": -1,
		"section_has_shared_visuals": false
	}
	if _keel_section != null and is_instance_valid(_keel_section):
		snapshot["section_separation_distance"] = _keel_section.global_position.distance_to(_keel_section_origin)
		snapshot["section_linear_velocity"] = _keel_section.linear_velocity
		snapshot["section_angular_velocity"] = _keel_section.angular_velocity
		snapshot["section_team"] = int(_keel_section.team)
		snapshot["section_has_shared_visuals"] = _keel_section.get_node_or_null("SectionVisuals") != null
	return snapshot

func _make_custom_bastion_design() -> ShipDesign:
	var graph := {
		"version": 2,
		"design_id": "bastion_ringrunner",
		"name": "Bastion Ringrunner",
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n001", "pos": [0.0, 2.5, 0.0]},
			{"id": "n002", "pos": [2.5, 0.0, 0.0]},
			{"id": "n003", "pos": [0.0, -2.5, 0.0]},
			{"id": "n004", "pos": [-2.5, 0.0, 0.0]}
		],
		"edges": [
			{"id": "e000", "a": "core", "b": "n001", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e001", "a": "core", "b": "n002", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e002", "a": "core", "b": "n003", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e003", "a": "core", "b": "n004", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e004", "a": "n001", "b": "n002", "material": "aluminum", "girder_type": "cross_brace", "section_rating": 0.0},
			{"id": "e005", "a": "n002", "b": "n003", "material": "aluminum", "girder_type": "cross_brace", "section_rating": 0.0},
			{"id": "e006", "a": "n003", "b": "n004", "material": "aluminum", "girder_type": "cross_brace", "section_rating": 0.0},
			{"id": "e007", "a": "n004", "b": "n001", "material": "aluminum", "girder_type": "cross_brace", "section_rating": 0.0}
		],
		"panels": [
			{"id": "p000", "edge": "e004", "face": "+x", "material": "steel", "thickness": 0.1},
			{"id": "p001", "edge": "e005", "face": "-z", "material": "steel", "thickness": 0.1},
			{"id": "p002", "edge": "e006", "face": "-x", "material": "steel", "thickness": 0.1},
			{"id": "p003", "edge": "e007", "face": "+z", "material": "steel", "thickness": 0.1}
		],
		"modules": [
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m001", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m002", "node": "n004", "type": "plasma_drive", "normal": [1.0, 0.0, 0.0]},
			{"id": "m003", "node": "n004", "type": "plasma_drive", "normal": [1.0, 0.0, 0.0]},
			{"id": "m004", "node": "core", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]},
			{"id": "m005", "node": "n001", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
			{"id": "m006", "node": "n003", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]}
		],
		"fatigue": {}
	}
	return ShipDesignScript.from_dict(graph, Catalog.shipbuilding)

func _visual_bounds_size(result: Dictionary) -> Vector3:
	return (result.get("bounds_max", Vector3.ZERO) as Vector3) - (result.get("bounds_min", Vector3.ZERO) as Vector3)

func _color_difference(first: Color, second: Color) -> float:
	return absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b)

func _frames(count: int) -> void:
	for index in range(count):
		await get_tree().process_frame

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	image.save_png(path)
	print("captured %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])

func _write_report(report: Dictionary) -> void:
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Could not write GUI verification report.")
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
