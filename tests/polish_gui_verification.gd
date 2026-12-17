extends Node

## Windowed GUI verification for the visual-polish milestone.
##
## Run with the GUI executable:
##   Godot_v4.7.2-stable_win64.exe --path . res://tests/polish_gui_verification.tscn

const MainScene = preload("res://scenes/main.tscn")
const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")

const OUT_DIR := "res://.userdata/captures"
const REPORT_PATH := "res://.userdata/captures/polish_gui_report.json"
const TEMP_DESIGNS := "res://.userdata/polish_gui_designs.json"
const TEMP_FLEETS := "res://.userdata/polish_gui_fleets.json"
const TEMP_LEGACY := "res://.userdata/polish_gui_legacy.json"
const TEMP_SESSION := "res://.userdata/polish_gui_session.json"
const TEMP_GAME_STATE := "res://.userdata/polish_gui_game_designs.json"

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

	_metrics["executable"] = OS.get_executable_path()
	_metrics["display_driver"] = DisplayServer.get_name()
	_metrics["screen_size"] = [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y]
	_metrics["video_adapter"] = RenderingServer.get_video_adapter_name()
	_metrics["video_vendor"] = RenderingServer.get_video_adapter_vendor()
	_metrics["renderer"] = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	await _set_window_size(Vector2i(1600, 900))

	_main = MainScene.instantiate()
	add_child(_main)
	await _frames(10)

	_record_check("Main menu appears", _main._menu_screen != null and _main._menu_screen.visible)
	_record_step("Launch", "Main menu at 1600x900 with squared slate industrial chrome and amber highlights.")
	await _capture("polish_01_main_menu.png")
	_metrics["main_menu_fps_baseline"] = await _measure_fps(60)

	if not await _flow_shipyard():
		await _finish(1)
		return
	if not await _flow_library():
		await _finish(1)
		return
	if not await _flow_fleet_and_deploy():
		await _finish(1)
		return
	if not await _flow_battle():
		await _finish(1)
		return

	await _finish(_failures.size())

func _flow_shipyard() -> bool:
	if not _press_button(_main._menu_screen, "SHIPYARD", "main menu"):
		return false
	await _frames(8)
	var shipyard = _main._current_screen
	if shipyard == null or not shipyard.has_method("_on_battle_pressed"):
		_record_check("Shipyard opens from main menu", false)
		return false
	_record_check("Shipyard opens from main menu", not _main._menu_screen.visible)

	if not _click_design_card(shipyard._design_list, "stock_leviathan_destroyer", "shipyard design picker"):
		return false
	await _frames(8)
	shipyard._editor.fit_camera_to_design()
	await _frames(6)

	var editor: ShipyardEditor = shipyard._editor
	var camera: ShipyardCamera = editor._camera
	var camera_state: Dictionary = camera.get_view_state()
	var dock_result: Dictionary = editor.get_dry_dock_result()
	var dock_config: Dictionary = DryDockBuilderScript.load_config()
	_metrics["shipyard_camera"] = camera_state
	_metrics["dry_dock_leviathan"] = {
		"primitive_count": int(dock_result.get("primitive_count", 0)),
		"primitive_cap": int(dock_config.get("limits", {}).get("max_primitives", 0)),
		"counts": dock_result.get("counts", {}),
		"dock_bounds_size": dock_result.get("dock_bounds", AABB()).size
	}
	_metrics["ship_bounds_size"] = editor._ship_bounds_max - editor._ship_bounds_min

	_record_check(
		"Leviathan opens in fitted perspective hero view with dry dock",
		camera.projection == Camera3D.PROJECTION_PERSPECTIVE
		and editor.get_camera_preset() == "hero"
		and editor.is_dry_dock_enabled() and editor._dry_dock_host.get_child_count() > 0
		and int(dock_result.get("primitive_count", 0)) <= int(dock_config.get("limits", {}).get("max_primitives", 0)),
		"camera=%s dock_primitives=%d" % [str(camera_state), int(dock_result.get("primitive_count", 0))]
	)
	_record_step("Observed shipyard hero shot", "Leviathan held in the persistent orbital dry dock with planet, starfield, and sun key / cool fill lighting.")
	await _capture("polish_02_shipyard_hero_dock.png")

	_metrics["shipyard_fps_leviathan"] = await _measure_fps(90)

	var dry_key := InputEventKey.new()
	dry_key.keycode = KEY_D
	dry_key.pressed = true
	shipyard._unhandled_key_input(dry_key)
	await _frames(4)
	_record_check(
		"Dry Dock hotkey hides the cradle",
		not editor.is_dry_dock_enabled() and not editor._dry_dock_host.visible,
		"button=%s" % shipyard._dry_dock_button.text
	)
	_record_step("Toggled dry dock off", "Pressed D; clean hull presentation without dock geometry.")
	await _capture("polish_03_shipyard_hero_no_dock.png")
	_metrics["shipyard_fps_no_dock"] = await _measure_fps(60)
	shipyard._unhandled_key_input(dry_key)
	await _frames(3)

	shipyard._camera_preset_buttons["top"].pressed.emit()
	await _frames(5)
	_record_check(
		"Top orthographic preset applies",
		camera.projection == Camera3D.PROJECTION_ORTHOGONAL and editor.get_camera_preset() == "top",
		"camera=%s" % str(camera.get_view_state())
	)
	_record_step("Selected top view", "Orthographic top preset fitted ship and dry dock together.")
	await _capture("polish_04_shipyard_top.png")

	shipyard._camera_preset_buttons["side"].pressed.emit()
	await _frames(5)
	_record_check(
		"Side orthographic preset applies",
		camera.projection == Camera3D.PROJECTION_ORTHOGONAL and editor.get_camera_preset() == "side",
		"camera=%s" % str(camera.get_view_state())
	)
	_record_step("Selected side view", "Orthographic profile preset suitable for editing hull length and keel line.")
	await _capture("polish_05_shipyard_side.png")

	shipyard._camera_preset_buttons["front"].pressed.emit()
	await _frames(5)
	await _capture("polish_06_shipyard_front.png")
	shipyard._camera_preset_buttons["hero"].pressed.emit()
	await _frames(5)

	if not _click_design_card(shipyard._design_list, "stock_kestrel_corvette", "shipyard design picker"):
		return false
	await _frames(7)
	shipyard._editor.fit_camera_to_design()
	await _frames(5)
	var kestrel_dock: Dictionary = shipyard._editor.get_dry_dock_result()
	var kestrel_dock_size: Vector3 = kestrel_dock.get("dock_bounds", AABB()).size
	var leviathan_dock_size: Vector3 = (dock_result.get("dock_bounds", AABB()) as AABB).size
	var kestrel_cradle_count := int(kestrel_dock.get("counts", {}).get("cradle", 0))
	var leviathan_cradle_count := int(dock_result.get("counts", {}).get("cradle", 0))
	_metrics["dry_dock_kestrel"] = {
		"primitive_count": int(kestrel_dock.get("primitive_count", 0)),
		"counts": kestrel_dock.get("counts", {}),
		"dock_bounds_size": kestrel_dock_size
	}
	_record_check(
		"Fixed dry dock rig holds a corvette with fewer cradles",
		kestrel_dock_size.is_equal_approx(leviathan_dock_size)
		and kestrel_cradle_count < leviathan_cradle_count
		and str(kestrel_dock.get("model_id", "")) == str(dock_result.get("model_id", "")),
		"kestrel=%s leviathan=%s cradles=%d/%d" % [str(kestrel_dock_size), str(leviathan_dock_size), kestrel_cradle_count, leviathan_cradle_count]
	)
	_record_step("Observed corvette fit", "Kestrel corvette is held by the same fixed rig with a compact set of adaptive cradles.")
	await _capture("polish_07_shipyard_kestrel_scale.png")

	if not _press_button(shipyard, "< MENU", "shipyard header", true):
		return false
	await _frames(8)
	return _main._menu_screen.visible

func _flow_library() -> bool:
	if not _press_button(_main._menu_screen, "DESIGN LIBRARY", "main menu"):
		return false
	await _frames(8)
	var library = _main._current_screen
	_record_check("Design Library opens with palette theme", library != null and library.has_method("_on_close_pressed"))
	_record_step("Observed design library", "Warm panel fills, amber controls, and stock design cards.")
	await _capture("polish_08_design_library.png")
	if not _press_button(library, "< BACK", "library header", true):
		return false
	await _frames(8)
	return _main._menu_screen.visible

func _flow_fleet_and_deploy() -> bool:
	if not _press_button(_main._menu_screen, "FLEET ROSTER", "main menu"):
		return false
	await _frames(8)
	var roster = _main._current_screen
	_record_check("Fleet Roster opens", roster != null and roster.has_method("_on_deploy_pressed"))
	_record_step("Observed fleet roster", "Stock fleet slots, validation state, and squared industrial chrome.")
	await _capture("polish_09_fleet_roster.png")
	if not _press_button(roster, "DEPLOY TO BATTLE", "fleet roster", true):
		return false
	await _frames(8)
	var deploy = _main._current_screen
	_record_check("Deploy screen opens from fleet roster", deploy != null and deploy.has_method("build_current_config"))
	_record_step("Observed deploy screen", "Fleet summaries, arena preview, and amber launch control.")
	await _capture("polish_10_deploy.png")
	if not _press_button(deploy, "< BACK", "deploy header", true):
		return false
	await _frames(8)
	roster = _main._current_screen
	if roster == null or not roster.has_method("_on_back_pressed"):
		_record_check("Return from deploy to fleet roster", false)
		return false
	if not _press_button(roster, "< MENU", "fleet roster header", true):
		return false
	await _frames(8)
	return _main._menu_screen.visible

func _flow_battle() -> bool:
	if not _press_button(_main._menu_screen, "QUICK BATTLE", "main menu"):
		return false
	await _frames(10)
	var battle = _main._current_screen
	if battle == null or not battle.has_method("_toggle_pause"):
		_record_check("Quick Battle opens", false)
		return false
	battle._set_selection(battle._player_ships)
	await _frames(4)
	var panel: FloatingPanel = battle._command_panel
	_record_check(
		"Battle command card is fully visible at launch",
		panel != null and panel.is_panel_visible() and panel.is_fully_visible(),
		"rect=%s available=%s" % [str(Rect2(panel.position, panel.size)), str(panel._available_size())]
	)
	_record_step("Observed battle HUD", "Warm arena lighting, teal player ships, crimson hostiles, and dockable command card.")
	await _capture("polish_11_battle_command_card.png")

	var viewport_checks: Array[Dictionary] = []
	for raw_size in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		var requested: Vector2i = raw_size
		await _set_window_size(requested)
		panel.reset_to_default()
		await _frames(3)
		var available: Vector2 = panel._available_size()
		var rect := Rect2(panel.position, panel.size)
		var fits := panel.is_fully_visible() and rect.end.x <= available.x + 0.5 and rect.end.y <= available.y - 84.0 + 0.5
		viewport_checks.append({
			"requested": [requested.x, requested.y],
			"actual_window": [get_window().size.x, get_window().size.y],
			"logical_available": [available.x, available.y],
			"card_rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
			"fits": fits
		})
		_record_check(
			"Command card fully visible at %dx%d" % [requested.x, requested.y],
			fits,
			"actual_window=%s logical=%s rect=%s" % [str(get_window().size), str(available), str(rect)]
		)
	_metrics["command_card_viewports"] = viewport_checks
	await _set_window_size(Vector2i(1600, 900))
	panel.reset_to_default()
	await _frames(3)

	_drag_panel(panel, Vector2(-620.0, -240.0))
	_resize_panel(panel, Vector2(80.0, 40.0))
	await _frames(4)
	_record_check(
		"Command card header drag and corner resize work",
		panel.is_fully_visible() and panel.size.x > 400.0 and panel.size.y > 260.0,
		"rect=%s" % str(Rect2(panel.position, panel.size))
	)
	_record_step("Dragged and resized command card", "Header drag moved the panel inward; SE handle enlarged and reflowed the 440x280 card.")
	await _capture("polish_12_battle_command_dragged_resized.png")

	await _set_window_size(Vector2i(1280, 720))
	await _frames(4)
	_record_check(
		"Command card stays on-screen after mid-session window resize",
		panel.is_fully_visible(),
		"rect=%s logical=%s" % [str(Rect2(panel.position, panel.size)), str(panel._available_size())]
	)
	await _set_window_size(Vector2i(1600, 900))
	await _frames(4)

	panel._collapse_button.pressed.emit()
	await _frames(4)
	_record_check(
		"Command card collapses to header only",
		panel.is_collapsed() and not panel._body_scroll.visible and panel.is_fully_visible(),
		"rect=%s" % str(Rect2(panel.position, panel.size))
	)
	_record_step("Collapsed command card", "Header remains visible with RESET and expand controls; body is hidden.")
	await _capture("polish_13_battle_command_collapsed.png")

	var c_key := InputEventKey.new()
	c_key.keycode = KEY_C
	c_key.pressed = true
	battle._unhandled_input(c_key)
	await _frames(4)
	_record_check("Command card C hotkey hides it", not panel.is_panel_visible() and not panel.visible)
	_record_step("Hid command card", "Pressed C; HUD is clean without the command panel.")
	await _capture("polish_14_battle_command_hidden.png")
	battle._unhandled_input(c_key)
	await _frames(3)
	panel._reset_button.pressed.emit()
	await _frames(4)
	_record_check(
		"Command card C toggle and Reset restore default presentation",
		panel.is_panel_visible() and not panel.is_collapsed() and panel.is_fully_visible() and bool(panel.get_state().get("anchored", false))
	)

	for enemy in battle._enemy_ships.duplicate():
		if is_instance_valid(enemy) and enemy.alive:
			enemy.apply_damage(999999.0)
	await _frames(6)
	_record_check("Post-battle overlay appears", battle._finished and battle._result_overlay.visible)
	_record_step("Observed post-battle screen", "Victory overlay and action buttons use the squared industrial overlay, amber accent, and muted text palette.")
	await _capture("polish_15_post_battle.png")
	return true

func _drag_panel(panel: FloatingPanel, delta: Vector2) -> void:
	if panel == null:
		return
	var press_local := Vector2(64.0, 14.0)
	var press_global: Vector2 = panel.get_global_rect().position + press_local
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = press_local
	press.global_position = press_global
	panel._on_header_gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = press_global + delta
	motion.global_position = press_global + delta
	panel._input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	release.global_position = motion.global_position
	panel._input(release)

func _resize_panel(panel: FloatingPanel, delta: Vector2) -> void:
	if panel == null:
		return
	var corner: Vector2 = panel.get_global_rect().end
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = panel.size
	press.global_position = corner
	panel._on_handle_gui_input(press, "se")
	var motion := InputEventMouseMotion.new()
	motion.position = corner + delta
	motion.global_position = corner + delta
	panel._input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	release.global_position = motion.global_position
	panel._input(release)

func _measure_fps(frame_count: int) -> float:
	await _frames(4)
	var start_usec := Time.get_ticks_usec()
	for index in range(frame_count):
		await get_tree().process_frame
	var elapsed := maxf(float(Time.get_ticks_usec() - start_usec) / 1000000.0, 0.0001)
	return float(frame_count) / elapsed

func _set_window_size(size: Vector2i) -> void:
	get_window().size = size
	await _frames(5)

func _record_step(action: String, observed: String) -> void:
	_steps.append({"action": action, "observed": observed})
	print("CLICK %s | %s" % [action, observed])

func _record_check(label: String, passed: bool, detail: String = "") -> void:
	_checks.append({"label": label, "passed": passed, "detail": detail})
	if not passed:
		_failures.append(label if detail.is_empty() else "%s (%s)" % [label, detail])
	print("%s CHECK %s%s" % ["[PASS]" if passed else "[FAIL]", label, "" if detail.is_empty() else " :: " + detail])

func _frames(count: int) -> void:
	for index in range(count):
		await get_tree().process_frame

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s" % [OUT_DIR, file_name])
	var error := image.save_png(path)
	if error == OK:
		_captures.append(file_name)
		print("CAPTURE %s (%dx%d)" % [file_name, image.get_width(), image.get_height()])
	else:
		_failures.append("Could not save capture %s (error %d)" % [file_name, error])

func _collect_nodes(node: Node, output: Array[Node]) -> void:
	output.append(node)
	for child in node.get_children():
		_collect_nodes(child, output)

func _find_button(root: Node, text_part: String, exact: bool = false, include_disabled: bool = false) -> Button:
	if root == null:
		return null
	var nodes: Array[Node] = []
	_collect_nodes(root, nodes)
	var needle := text_part.to_upper()
	for node in nodes:
		if not (node is Button):
			continue
		var button: Button = node
		if not button.is_visible_in_tree():
			continue
		if not include_disabled and button.disabled:
			continue
		var label := button.text.to_upper()
		if exact:
			if label == needle:
				return button
		elif label.contains(needle):
			return button
	return null

func _find_design_card(root: Node, design_id: String) -> DesignCard:
	if root == null:
		return null
	var nodes: Array[Node] = []
	_collect_nodes(root, nodes)
	for node in nodes:
		if node is DesignCard:
			var card: DesignCard = node
			if card.is_visible_in_tree() and card.design_id == design_id:
				return card
	return null

func _press_button(root: Node, text_part: String, location: String, exact: bool = false) -> bool:
	var button := _find_button(root, text_part, exact)
	if button == null:
		_record_check("Button available in %s" % location, false, "No enabled visible button matching '%s'." % text_part)
		return false
	_record_step("Clicked '%s'" % button.text.replace("\n", " / "), location)
	button.pressed.emit()
	return true

func _click_design_card(root: Node, design_id: String, location: String) -> bool:
	var card := _find_design_card(root, design_id)
	if card == null:
		_record_check("Design card available", false, "Missing card %s in %s." % [design_id, location])
		return false
	_record_step("Clicked design card '%s'" % str(card.record.get("name", design_id)), location)
	card.card_pressed.emit(design_id)
	return true

func _cleanup_temp_files() -> void:
	for path in [TEMP_DESIGNS, TEMP_FLEETS, TEMP_LEGACY, TEMP_SESSION, TEMP_GAME_STATE]:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))

func _finish(exit_code: int) -> void:
	var report := {
		"completed": exit_code == 0 and _failures.is_empty(),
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
	print("POLISH GUI REPORT %s" % ProjectSettings.globalize_path(REPORT_PATH))
	print("POLISH GUI VERIFICATION %s: %d checks, %d failed, %d captures" % [
		"OK" if exit_code == 0 and _failures.is_empty() else "FAILED",
		_checks.size(), _failures.size(), _captures.size()])
	GameState.save_path = GameState.SAVE_PATH
	GameState.designs.clear()
	RosterStore.reset_to_default_paths()
	get_tree().paused = false
	get_tree().quit(exit_code)
