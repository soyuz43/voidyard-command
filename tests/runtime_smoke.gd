extends Node

const MainScene = preload("res://scenes/main.tscn")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")
const FloatingPanelScript = preload("res://scripts/ui/floating_panel.gd")
const RosterStoreScript = preload("res://scripts/core/roster_store.gd")
const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const StatChangePreviewScript = preload("res://scripts/shipbuilding/stat_change_preview.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const ShipyardBindingsScript = preload("res://scripts/shipbuilding/binding_table.gd")
const Battle3DRuntimeChecks = preload("res://tests/battle3d_runtime_checks.gd")
const WorkspaceStateScript = preload("res://scripts/shipbuilding/workspace_state.gd")
const DamageControlFixtureScript = preload("res://tests/damage_control_fixture.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")

var _checks: int = 0
var _failures: Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var test_save_path := "res://.userdata/smoke_designs.json"
	var legacy_save_path := "res://.userdata/smoke_legacy_v1.json"
	_ensure_temp_dir()
	GameState.save_path = test_save_path
	GameState.designs.clear()
	var roster_paths := [
		"res://.userdata/smoke_roster_designs.json",
		"res://.userdata/smoke_roster_fleets.json",
		"res://.userdata/smoke_roster_legacy.json",
		"res://.userdata/smoke_roster_session.json"
	]
	for roster_path in roster_paths:
		if FileAccess.file_exists(str(roster_path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(roster_path)))
	RosterStore.configure_storage(roster_paths[0], roster_paths[1], roster_paths[2], roster_paths[3])
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._current_screen != null and main._current_screen.has_method("_on_battle_pressed"), "Main opens the shipyard.")
	_check(Catalog.hull_order.size() == 5, "Catalog autoload loaded five hulls.")
	_check(Catalog.components.size() == 35, "Catalog autoload loaded thirty-five modules.")
	var shipyard = main._current_screen
	_check(shipyard._design != null, "Shipyard selects a starting design.")
	shipyard._select_hull("bastion_frigate")
	await get_tree().process_frame
	_check(shipyard._selected_hull_id == "bastion_frigate", "Hull switching updates the shipyard.")
	var editor: ShipyardEditor = shipyard._editor
	_check(
		editor != null and editor._graph != null and editor._viewport != null and editor._viewport_container != null,
		"Graph shipyard creates its 3D editor SubViewport and skeleton graph."
	)
	_check(
		editor != null and editor._viewport.size.x > 0.0 and editor._viewport.size.y > 0.0,
		"Shipyard SubViewport receives a usable display size."
	)
	_check(
		shipyard._debug_button != null and shipyard._tool_buttons.size() == ShipyardEditor.TOOL_LABELS.size(),
		"Shipyard exposes graph tools and a debug toggle."
	)
	_run_theme_token_checks()
	await _run_shipyard_presentation_checks(shipyard, editor)
	await _run_dry_dock_runtime_checks(shipyard, editor)

	shipyard._on_new_skeleton_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	var core_id := MaterialLibrary.get_core_node_id(Catalog.shipbuilding)
	var new_skeleton_shell_panels := 0
	for raw_panel in shipyard._design.panels:
		if raw_panel is Dictionary and bool((raw_panel as Dictionary).get("shell", false)):
			new_skeleton_shell_panels += 1
	var expected_skeleton: Dictionary = HullTemplateGeneratorScript.generate_blueprint(
		"bastion_frigate", Catalog.components, {"loadout": []}
	)
	_check(
		bool(shipyard._design.volumetric) and shipyard._design.nodes.size() > 1
		and str(shipyard._design.hull_template) == "bastion_frigate"
		and new_skeleton_shell_panels > 0 and shipyard._design.modules.is_empty()
		and not expected_skeleton.is_empty()
		and BlueprintSerializer.stringify(shipyard._design, false, Catalog.shipbuilding) == BlueprintSerializer.stringify(expected_skeleton, false, Catalog.shipbuilding),
		"New skeleton generates the deterministic volumetric hull topology without stock modules."
	)
	_check(
		not bool(shipyard._validation.get("valid", true)) and shipyard._test_button.disabled,
		"Module-free volumetric skeleton is blocked until engines and systems are added."
	)

	var legacy_skeleton_blueprint := BlueprintSerializer.create_empty_blueprint("bastion_frigate", Catalog.shipbuilding)
	var legacy_skeleton_record := RosterStore.create_design("bastion_frigate", "Smoke Legacy Skeleton", legacy_skeleton_blueprint)
	shipyard.open_design(str(legacy_skeleton_record.get("id", "")))
	await get_tree().process_frame
	await get_tree().process_frame
	_run_placement_depth_input_checks(shipyard, editor)
	_check(
		shipyard._design.nodes.size() == 1 and str(shipyard._design.nodes[0].get("id", "")) == core_id
		and not bool(shipyard._design.volumetric),
		"Legacy empty skeleton fixture starts from the core node."
	)

	var n1: Dictionary = editor.add_node_at_grid(Vector3(0.24, 0.26, 0.12))
	var n1_pos := SkeletonGraph.array_to_vector(n1.get("pos", []))
	_check(
		n1_pos.is_equal_approx(Vector3(0.0, 0.5, 0.0)),
		"Placed nodes quantize deterministically to the configured 0.5 grid."
	)
	_check(
		int(shipyard._stats.get("node_count", 0)) == 2 and shipyard._stat_labels.get("structure") != null,
		"Live stats update immediately after placing a node."
	)
	var n2: Dictionary = editor.add_node_at_grid(Vector3(1.0, 0.0, 0.0))
	var n3: Dictionary = editor.add_node_at_grid(Vector3(0.0, -0.5, 0.0))
	var n4: Dictionary = editor.add_node_at_grid(Vector3(-1.0, 0.0, 0.0))
	var n1_id := str(n1.get("id", ""))
	var n2_id := str(n2.get("id", ""))
	var n3_id := str(n3.get("id", ""))
	var n4_id := str(n4.get("id", ""))

	editor.set_depth_offset(1.0)
	var depth_node: Dictionary = editor.add_node_at_grid(Vector3(1.0, 0.5, 1.0))
	_check(
		absf(editor.depth_offset - 1.0) < 0.001 and absf(SkeletonGraph.array_to_vector(depth_node.get("pos", [])).z - 1.0) < 0.001,
		"Depth stepping places nodes on an off-plane Z grid layer."
	)
	editor.delete_selection()
	editor.set_depth_offset(0.0)
	_check(int(shipyard._stats.get("node_count", 0)) == 5, "Depth test node deletes cleanly before continuing the build.")

	var e1: Dictionary = editor.add_edge_between(core_id, n1_id, "steel", "keel_beam")
	var e2: Dictionary = editor.add_edge_between(core_id, n2_id, "steel", "keel_beam")
	var e3: Dictionary = editor.add_edge_between(core_id, n3_id, "steel", "keel_beam")
	var e4: Dictionary = editor.add_edge_between(core_id, n4_id, "steel", "keel_beam")
	var e5: Dictionary = editor.add_edge_between(n1_id, n2_id, "aluminum", "cross_brace")
	var e6: Dictionary = editor.add_edge_between(n2_id, n3_id, "aluminum", "cross_brace")
	var e7: Dictionary = editor.add_edge_between(n3_id, n4_id, "aluminum", "cross_brace")
	var e8: Dictionary = editor.add_edge_between(n4_id, n1_id, "aluminum", "cross_brace")
	var e1_id := str(e1.get("id", ""))
	var e2_id := str(e2.get("id", ""))
	var e5_id := str(e5.get("id", ""))
	var e6_id := str(e6.get("id", ""))
	var e7_id := str(e7.get("id", ""))
	var e8_id := str(e8.get("id", ""))
	_check(
		not e1.is_empty() and not e8.is_empty() and int(shipyard._stats.get("edge_count", 0)) == 8,
		"Drawing edges with steel and aluminum girders updates the graph and live edge count."
	)
	var mass_after_edges := float(shipyard._stats.get("mass", 0.0))
	_check(
		mass_after_edges > 0.0 and str(shipyard._stat_labels.get("mass").text) == "%.1f t" % mass_after_edges,
		"Girder mass flows into the live stat panel."
	)

	var old_section := float(editor._graph.get_edge(e1_id).get("section_rating", 0.0))
	var edge_mass_before_update := float(shipyard._stats.get("edge_mass", 0.0))
	editor.select_object("edge", e1_id)
	var edge_updated := editor.update_selected_edge("aluminum", "truss_strut")
	var stored_e1: Dictionary = editor._graph.get_edge(e1_id)
	_check(
		edge_updated and str(stored_e1.get("material", "")) == "aluminum" and str(stored_e1.get("girder_type", "")) == "truss_strut"
		and float(stored_e1.get("section_rating", 0.0)) > 0.0 and float(stored_e1.get("section_rating", 0.0)) < old_section,
		"Per-edge material and girder edits update the selected girder and section rating."
	)
	_check(
		absf(float(shipyard._stats.get("edge_mass", 0.0)) - edge_mass_before_update) > 0.01,
		"Changing girder material/type recalculates edge mass live."
	)

	var p1: Dictionary = editor.plate_edge(e5_id, "+x", "steel", 0.1)
	var p2: Dictionary = editor.plate_edge(e6_id, "-z", "steel", 0.1)
	var p3: Dictionary = editor.plate_edge(e7_id, "-x", "steel", 0.1)
	var p4: Dictionary = editor.plate_edge(e8_id, "+z", "steel", 0.1)
	var p1_id := str(p1.get("id", ""))
	var panel_mass := float(shipyard._stats.get("panel_mass", 0.0))
	var armor_by_facing: Dictionary = shipyard._stats.get("armor_by_facing", {})
	_check(
		not p1.is_empty() and not p4.is_empty() and int(shipyard._stats.get("panel_count", 0)) == 4 and panel_mass > 0.0,
		"Plating edges adds panels and live panel mass."
	)
	_check(
		float(armor_by_facing.get("fore", 0.0)) > 0.0 and float(armor_by_facing.get("starboard", 0.0)) > 0.0
		and float(armor_by_facing.get("aft", 0.0)) > 0.0 and float(armor_by_facing.get("port", 0.0)) > 0.0,
		"Panel faces map to all four existing directional armor arcs."
	)
	var armor_label = shipyard._stat_labels.get("armor_facings")
	_check(
		armor_label != null and not str(armor_label.text).contains("--") and str(armor_label.text).contains("F"),
		"Armor by facing is visible in the live stat panel."
	)

	var reactor_a: Dictionary = editor.mount_module(core_id, "fusion_core", "+y")
	editor.mount_module(n2_id, "fusion_core", "+x")
	var engine_a: Dictionary = editor.mount_module(n2_id, "plasma_drive", "+x")
	var engine_b: Dictionary = editor.mount_module(n4_id, "plasma_drive", "+y")
	editor.mount_module(n4_id, "deflector_mk1", "-y")
	editor.mount_module(n3_id, "pulse_laser", "+x")
	editor.mount_module(n3_id, "pulse_laser", "+x")
	editor.mount_module(core_id, "fuel_tank_small", "+z")
	var engine_a_id := str(engine_a.get("id", ""))
	var engine_b_id := str(engine_b.get("id", ""))
	var stored_engine_a := _entry_by_id(shipyard._design.modules, engine_a_id)
	var stored_engine_b := _entry_by_id(shipyard._design.modules, engine_b_id)
	_check(
		not reactor_a.is_empty() and not engine_a.is_empty() and int(shipyard._stats.get("module_count", 0)) == 8,
		"Mounting reactor, engine, shield, and weapon modules updates the graph module count."
	)
	_check(
		stored_engine_a.get("normal", []) == [1.0, 0.0, 0.0] and stored_engine_b.get("normal", []) == [0.0, 1.0, 0.0]
		and reactor_a.get("normal", []) == [0.0, 1.0, 0.0],
		"Module mounts store their hardpoint orientation normal."
	)

	var stats: Dictionary = shipyard._stats
	var expected_stats: Dictionary = ShipCalculator.calculate_design(
		Catalog.get_hull("bastion_frigate"),
		shipyard._design,
		Catalog.components,
		Catalog.get_combat_config(),
		Catalog.shipbuilding
	)
	_check(
		bool(stats.get("graph_mode", false)) and int(stats.get("engine_count", 0)) == 2
		and int(stats.get("shield_count", 0)) == 1 and int(stats.get("weapon_count", 0)) == 2
		and float(stats.get("thrust", 0.0)) > 0.0 and float(stats.get("power_balance", 0.0)) >= 0.0
		and float(stats.get("weapon_dps", 0.0)) > 0.0 and float(stats.get("max_weapon_range", 0.0)) > 0.0
		and float(stats.get("average_accuracy", 0.0)) > 0.0,
		"Graph modules feed power, crew, thrust, shield, weapon, and accuracy stats."
	)
	_check(
		absf(float(stats.get("mass", 0.0)) - float(expected_stats.get("mass", 0.0))) < 0.001
		and absf(float(stats.get("thrust", 0.0)) - float(expected_stats.get("thrust", 0.0))) < 0.001
		and int(stats.get("cost", 0)) == int(expected_stats.get("cost", 0))
		and absf(float(stats.get("build_time", 0.0)) - float(expected_stats.get("build_time", 0.0))) < 0.001,
		"Shipyard live stats match the single ShipCalculator source of truth."
	)
	_check(
		str(shipyard._stat_labels.get("thrust").text) == "%.0f" % float(stats.get("thrust", 0.0))
		and str(shipyard._cost_label.text) == "%d cr" % int(stats.get("cost", 0))
		and str(shipyard._time_label.text) == "%.0f s" % float(stats.get("build_time", 0.0)),
		"Thrust, cost, and build time labels refresh after module mounts."
	)
	_check(
		bool(shipyard._validation.get("valid", false)) and not shipyard._test_button.disabled,
		"Completed graph blueprint passes blocking validation and enables Battle Test."
	)

	var hover_text := editor.get_hover_text_for_edge(e2_id)
	_check(
		hover_text.contains("steel") and hover_text.contains("keel_beam") and hover_text.contains("axial")
		and hover_text.contains("bend") and hover_text.contains("stress") and hover_text.contains("fatigue"),
		"Girder hover readout includes material, load, bending, stress, and reserved fatigue data."
	)

	shipyard._on_debug_pressed()
	var debug_counts: Dictionary = editor.get_last_debug_counts()
	_check(
		editor.debug_enabled and shipyard._debug_button.text.contains("ON")
		and int(debug_counts.get("stress_edges", 0)) == 8
		and int(debug_counts.get("panel_normals", 0)) == 4
		and int(debug_counts.get("thrust_arrows", 0)) == 2
		and int(debug_counts.get("node_ids", 0)) == 5
		and int(debug_counts.get("edge_ids", 0)) == 8
		and int(debug_counts.get("grid_lines", 0)) > 0,
		"Shipyard debug overlay draws stress heatmap, thrust arrows, panel normals, IDs, and grid."
	)
	shipyard._on_debug_pressed()
	var debug_off_counts: Dictionary = editor.get_last_debug_counts()
	_check(
		not editor.debug_enabled and not shipyard._debug_button.text.contains("ON")
		and int(debug_off_counts.get("stress_edges", -1)) == 0,
		"Toggling the debug overlay off clears its geometry and counts."
	)

	var mass_before_delete := float(shipyard._stats.get("mass", 0.0))
	var panel_mass_before_delete := float(shipyard._stats.get("panel_mass", 0.0))
	editor.select_object("panel", p1_id)
	var deleted := editor.delete_selection()
	_check(
		deleted and int(shipyard._stats.get("panel_count", -1)) == 3
		and float(shipyard._stats.get("panel_mass", 0.0)) < panel_mass_before_delete,
		"Deleting a selected panel updates graph counts and live mass."
	)
	_check(not shipyard._undo_button.disabled, "Undo is enabled after a graph mutation.")
	shipyard._on_undo_pressed()
	_check(
		int(shipyard._stats.get("panel_count", 0)) == 4
		and absf(float(shipyard._stats.get("mass", 0.0)) - mass_before_delete) < 0.001
		and not shipyard._redo_button.disabled,
		"Undo restores the deleted panel and its live stats."
	)
	shipyard._on_redo_pressed()
	_check(int(shipyard._stats.get("panel_count", 0)) == 3, "Redo reapplies the graph deletion and live stats.")
	shipyard._on_undo_pressed()
	_check(
		int(shipyard._stats.get("panel_count", 0)) == 4
		and absf(float(shipyard._stats.get("mass", 0.0)) - mass_before_delete) < 0.001
		and bool(shipyard._validation.get("valid", false)),
		"Undo restores the battle-ready graph after redo verification."
	)

	var orphan: Dictionary = editor.add_node_at_grid(Vector3(0.5, 0.5, 0.0))
	var orphan_id := str(orphan.get("id", ""))
	var disconnected_errors := _validation_error_text(shipyard._validation)
	_check(
		not bool(shipyard._validation.get("valid", true)) and shipyard._test_button.disabled,
		"Disconnected structure is a blocking validation error."
	)
	_check(
		disconnected_errors.contains("Disconnected structure") and disconnected_errors.contains(orphan_id),
		"Disconnected validation identifies the orphaned node ID."
	)
	shipyard._on_undo_pressed()
	_check(
		int(shipyard._stats.get("node_count", 0)) == 5 and bool(shipyard._validation.get("valid", false))
		and not shipyard._test_button.disabled,
		"Undoing an orphan node restores connectivity and battle readiness."
	)
	await _run_placement_preview_runtime_checks(shipyard, editor)
	_run_shipyard_foundation_runtime_checks(shipyard, editor)
	_run_shipbuilder_workflow_runtime_checks(shipyard, editor)

	shipyard._design.fatigue[e1_id] = 0.125
	shipyard._refresh_calculations()
	var fatigue_hover := editor.get_hover_text_for_edge(e1_id)
	_check(
		fatigue_hover.contains("fatigue 0.1250")
		and absf(float(shipyard._stats.get("mass", 0.0)) - float(expected_stats.get("mass", 0.0))) < 0.001,
		"Reserved fatigue is displayed in hover data without changing derived stats."
	)

	shipyard._name_edit.text = "Smoke Graph Bastion"
	shipyard._on_name_changed("Smoke Graph Bastion")
	shipyard._on_save_pressed()
	_check(
		GameState.designs.has("bastion_frigate") and FileAccess.file_exists(test_save_path),
		"Shipyard Save persists the graph blueprint and writes JSON."
	)
	var expected_blueprint: Dictionary = BlueprintSerializer.to_dict(shipyard._design, Catalog.shipbuilding)
	var expected_json: String = BlueprintSerializer.stringify(shipyard._design, false, Catalog.shipbuilding)
	var required_keys := ["version", "hull_class", "grid_unit", "nodes", "edges", "panels", "modules", "links", "fatigue"]
	var schema_ok := int(expected_blueprint.get("version", 0)) == BlueprintSerializer.CURRENT_VERSION and expected_blueprint.size() == required_keys.size()
	for key in required_keys:
		schema_ok = schema_ok and expected_blueprint.has(key)
	_check(schema_ok, "Blueprint v4 exposes the required top-level schema fields.")
	var saved_payload = JSON.parse_string(FileAccess.get_file_as_string(test_save_path))
	var storage_wrapper_ok := false
	if saved_payload is Dictionary:
		var payload: Dictionary = saved_payload
		var saved_designs = payload.get("designs", {})
		storage_wrapper_ok = (
			int(payload.get("version", 0)) == 2
			and saved_designs is Dictionary
			and (saved_designs as Dictionary).has("bastion_frigate")
		)
	_check(storage_wrapper_ok, "Saved persistence file uses the version 2 design wrapper.")
	GameState.designs.clear()
	GameState._load_saved_designs()
	var loaded_design: ShipDesign = GameState.get_design_for_hull("bastion_frigate")
	var loaded_json: String = BlueprintSerializer.stringify(loaded_design, false, Catalog.shipbuilding)
	var loaded_stats := ShipCalculator.calculate_design(
		Catalog.get_hull("bastion_frigate"),
		loaded_design,
		Catalog.components,
		Catalog.get_combat_config(),
		Catalog.shipbuilding
	)
	_check(
		loaded_design.name == "Smoke Graph Bastion" and loaded_json == expected_json and int(loaded_design.version) == BlueprintSerializer.CURRENT_VERSION,
		"Blueprint v4 survives a save/load round trip deterministically."
	)
	_check(
		absf(float(loaded_stats.get("mass", 0.0)) - float(expected_stats.get("mass", 0.0))) < 0.001
		and absf(float(loaded_stats.get("thrust", 0.0)) - float(expected_stats.get("thrust", 0.0))) < 0.001
		and int(loaded_stats.get("cost", 0)) == int(expected_stats.get("cost", 0)),
		"Reloaded graph blueprint reproduces mass, thrust, and cost."
	)

	_write_legacy_fixture(legacy_save_path)
	GameState.save_path = legacy_save_path
	GameState.designs.clear()
	GameState._load_saved_designs()
	var migrated_design: ShipDesign = GameState.get_design_for_hull("bastion_frigate")
	var migrated_types: Dictionary = {}
	for module in migrated_design.modules:
		migrated_types[str(module.get("type", ""))] = true
	_check(
		int(migrated_design.version) == BlueprintSerializer.CURRENT_VERSION and migrated_design.name == "Legacy Bastion"
		and migrated_design.nodes.size() > 1 and migrated_design.edges.size() > 0,
		"Legacy v1 blueprint loads by migrating onto a default graph skeleton."
	)
	_check(
		migrated_types.has("fusion_core") and migrated_types.has("plasma_drive") and migrated_types.has("pulse_laser"),
		"Migrated v1 slot assignments become mounted graph modules."
	)
	GameState.save_path = test_save_path

	var shipyard_visuals: Dictionary = editor.get_visual_result()
	_check(
		editor._layer_toggles.has("silhouette") and not editor.silhouette_enabled
		and not (editor._layer_toggles["silhouette"] as CheckBox).button_pressed
		and int(shipyard_visuals.get("counts", {}).get("girders", 0)) > 0
		and int(shipyard_visuals.get("counts", {}).get("panels", 0)) > 0
		and int(shipyard_visuals.get("counts", {}).get("modules", 0)) > 0
		and int(shipyard_visuals.get("counts", {}).get("joints", 0)) > 0
		and int(editor._last_debug_counts.get("grid_lines", 0)) > 0,
		"Shipyard defaults to skeleton view with data-driven girder, panel, module, joint, and grid geometry."
	)
	shipyard._on_silhouette_pressed()
	_check(
		editor.silhouette_enabled and (editor._layer_toggles["silhouette"] as CheckBox).button_pressed
		and int(editor.get_visual_result().get("counts", {}).get("silhouette", 0)) == 1
		and editor._visual_root.get_node_or_null("ShipGraphVisuals/ShipVisuals/HullSilhouette") != null,
		"Silhouette button adds the filled hull outline through the shared visual builder."
	)
	var silhouette_key := InputEventKey.new()
	silhouette_key.keycode = KEY_H
	silhouette_key.pressed = true
	shipyard._unhandled_key_input(silhouette_key)
	_check(
		not editor.silhouette_enabled and not (editor._layer_toggles["silhouette"] as CheckBox).button_pressed
		and int(editor.get_visual_result().get("counts", {}).get("silhouette", 0)) == 0,
		"Pressing H toggles the hull-silhouette view back to the default skeleton mode."
	)

	var graph_built_design: ShipDesign = shipyard._design.duplicate_design()
	main._show_battle(graph_built_design)
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	_check(battle != null and battle.has_method("_toggle_pause"), "Main switches to the battle screen.")
	_check(battle._player_ships.size() == 2 and battle._enemy_ships.size() == 2, "Battle spawns a 2v2 trial.")
	_check(battle._camera != null, "Battle creates the tactical camera.")
	_check(battle._selection_box != null, "Battle creates the selection overlay.")
	var base_combat: Dictionary = Catalog.get_combat_config()
	_check(
		absf(float(battle._combat_config.get("engagement_scale", 1.0)) - 1.0) < 0.001
		and JSON.stringify(battle._combat_config.get("steering", {})) == JSON.stringify(base_combat.get("steering", {}))
		and JSON.stringify(battle._combat_config.get("camera", {})) == JSON.stringify(base_combat.get("camera", {}))
		and absf(float(battle._combat_config.get("simulation", {}).get("arena_half_x", 0.0)) - float(base_combat.get("simulation", {}).get("arena_half_x", 0.0))) < 0.001
		and absf(float(battle._combat_config.get("simulation", {}).get("arena_half_z", 0.0)) - float(base_combat.get("simulation", {}).get("arena_half_z", 0.0))) < 0.001
		and JSON.stringify(battle._combat_config.get("structural", {})) == JSON.stringify(base_combat.get("structural", {}))
		and absf(battle._arena_half_y) < 0.001
		and absf(battle._camera.distance - float(base_combat.get("camera", {}).get("distance", 116.0))) < 0.001
		and absf(battle._camera.bounds_x - 68.0) < 0.001 and absf(battle._camera.bounds_z - 53.0) < 0.001,
		"Small-ship battle keeps the k=1 identity combat config, planar half_y=0, and default camera bounds."
	)
	var small_blue_visible := true
	for small_ship in battle._player_ships:
		if small_ship != null and is_instance_valid(small_ship) and not battle._camera.is_point_in_view(small_ship.global_position, 0.95):
			small_blue_visible = false
	_check(
		small_blue_visible and absf(battle._camera.target.z - float(battle._player_ships[0].global_position.z)) < 20.0,
		"Small-ship opening camera centers on the player fleet and projects every blue ship inside the viewport."
	)
	await _run_command_card_runtime_checks(battle, str(roster_paths[3]))
	var trial_design: ShipDesign = battle._player_design.duplicate_design()
	var expected_battle_stats: Dictionary = ShipCalculator.calculate_design(
		Catalog.get_hull("bastion_frigate"),
		graph_built_design,
		Catalog.components,
		Catalog.get_combat_config(),
		Catalog.shipbuilding
	)
	_check(
		int(battle._player_design.nodes.size()) == 5 and int(battle._player_design.edges.size()) == 8
		and int(battle._player_design.panels.size()) == 4 and int(battle._player_design.modules.size()) == 8,
		"Battle trial consumes the graph-built blueprint through the same pipeline."
	)
	_check(
		absf(float(battle._player_stats.get("mass", 0.0)) - float(expected_battle_stats.get("mass", 0.0))) < 0.001
		and absf(float(battle._player_stats.get("thrust", 0.0)) - float(expected_battle_stats.get("thrust", 0.0))) < 0.001
		and absf(float(battle._player_stats.get("max_speed", 0.0)) - float(expected_battle_stats.get("max_speed", 0.0))) < 0.001,
		"2v2 trial uses graph-derived mass, thrust, and speed."
	)
	var stock_enemy_design: ShipDesign = Catalog.make_default_design("bastion_frigate")
	var stock_enemy_record: Dictionary = RosterStore.get_design_record("stock_bastion_frigate")
	var stock_enemy_blueprint: Dictionary = stock_enemy_record.get("blueprint", {}) if stock_enemy_record.get("blueprint", {}) is Dictionary else {}
	_check(
		bool(stock_enemy_blueprint.get("volumetric", false))
		and battle._enemy_design.nodes.size() == (stock_enemy_blueprint.get("nodes", []) as Array).size()
		and battle._enemy_design.edges.size() == (stock_enemy_blueprint.get("edges", []) as Array).size()
		and battle._enemy_design.nodes.size() > stock_enemy_design.nodes.size(),
		"Stock enemy uses the regenerated volumetric stock graph."
	)
	var graph_player_ship: ShipController = battle._player_ships[0]
	_check(
		absf(float(graph_player_ship.stats.get("mass", 0.0)) - float(expected_battle_stats.get("mass", 0.0))) < 0.001
		and absf(float(graph_player_ship.stats.get("thrust", 0.0)) - float(expected_battle_stats.get("thrust", 0.0))) < 0.001
		and absf(graph_player_ship.max_speed - float(expected_battle_stats.get("max_speed", 0.0))) < 0.001,
		"Spawned graph-built ship carries the solver aggregate into flight simulation."
	)
	var enemy_visual_ship: ShipController = battle._enemy_ships[0]
	var player_visual_result: Dictionary = graph_player_ship.get_visual_result()
	var enemy_visual_result: Dictionary = enemy_visual_ship.get_visual_result()
	var player_bounds := _visual_bounds_size(player_visual_result)
	var enemy_bounds := _visual_bounds_size(enemy_visual_result)
	_check(
		graph_player_ship.get_node_or_null("ShipGraphVisuals/ShipVisuals") != null
		and enemy_visual_ship.get_node_or_null("ShipGraphVisuals/ShipVisuals") != null
		and int(player_visual_result.get("counts", {}).get("girders", 0)) == battle._player_design.edges.size()
		and int(player_visual_result.get("counts", {}).get("panels", 0)) == battle._player_design.panels.size()
		and int(player_visual_result.get("counts", {}).get("modules", 0)) == battle._player_design.modules.size()
		and int(enemy_visual_result.get("counts", {}).get("girders", 0)) == battle._enemy_design.edges.size()
		and int(player_visual_result.get("counts", {}).get("girders", 0)) != int(enemy_visual_result.get("counts", {}).get("girders", 0))
		and player_bounds.distance_to(enemy_bounds) > 0.5,
		"Battle ships render from their own blueprint graphs through the shared builder with distinct silhouettes and bounds."
	)
	var player_team_color: Color = graph_player_ship._team_color()
	var enemy_team_color: Color = enemy_visual_ship._team_color()
	_check(
		player_team_color.is_equal_approx(ShipVisualBuilderScript.team_color(Catalog.shipbuilding, 0))
		and enemy_team_color.is_equal_approx(ShipVisualBuilderScript.team_color(Catalog.shipbuilding, 1))
		and _color_difference(player_team_color, enemy_team_color) > 0.15,
		"Battle team tint resolves from shipbuilding data and is visibly distinct between friendly and hostile ships."
	)
	battle._camera.distance = 120.0
	battle._camera._update_camera()
	battle.advance_simulation(1.0 / 60.0)
	_check(
		graph_player_ship._visual_detail == ShipVisualBuilderScript.DETAIL_REDUCED
		and int(graph_player_ship.get_visual_result().get("counts", {}).get("girders", 0)) == battle._player_design.edges.size(),
		"Far RTS camera distance rebuilds the same graph at reduced detail without changing blueprint node counts."
	)
	battle._camera.distance = 30.0
	battle._camera._update_camera()
	battle.advance_simulation(1.0 / 60.0)
	_check(
		graph_player_ship._visual_detail == ShipVisualBuilderScript.DETAIL_FULL
		and int(graph_player_ship.get_visual_result().get("counts", {}).get("girders", 0)) == battle._player_design.edges.size(),
		"Close camera distance restores full girder detail through the same shared graph-to-visual path."
	)
	battle._camera.distance = 116.0
	battle._camera._update_camera()
	battle.advance_simulation(1.0 / 60.0)

	var mover: ShipController = battle._player_ships[0]
	var start_position := mover.global_position
	mover.issue_move(start_position + Vector3(0.0, 0.0, -5.0))
	for index in range(20):
		await get_tree().process_frame
	_check(mover.global_position.distance_to(start_position) > 0.5, "Ship follows a move order.")

	var selection: Array[ShipController] = [battle._player_ships[0], battle._player_ships[1]]
	battle._set_selection(selection)
	_check(battle._selected_ships.size() == 2, "Selection tracks two friendly ships.")

	battle._toggle_pause()
	_check(get_tree().paused, "Pause toggles the scene tree.")
	battle._toggle_pause()
	_check(not get_tree().paused, "Resume clears the scene tree pause.")

	for index in range(45):
		await get_tree().process_frame

	for enemy in battle._enemy_ships.duplicate():
		if is_instance_valid(enemy) and enemy.alive:
			enemy.apply_damage(999999.0)
	for index in range(4):
		await get_tree().process_frame
	_check(battle._finished, "Battle finishes when all hostiles are destroyed.")
	_check(battle._result_overlay.visible, "Result overlay is visible after victory.")
	_check(battle._result_title.text == "VICTORY", "Victory title is shown.")

	battle._on_back_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._current_screen != null and main._current_screen.has_method("_on_battle_pressed"), "Battle returns to the shipyard.")

	await _run_tactical_scenarios(main, trial_design)

	await _run_capital_scale_runtime_checks(main)
	await Battle3DRuntimeChecks.run(main, Callable(self, "_check"))
	await _run_roster_runtime_checks(main)
	await _run_resource_network_runtime_checks(main)
	await _run_view_mode_runtime_checks(main)
	await _run_picking_and_subsystem_runtime_checks(main)
	_run_hull_generator_runtime_checks()
	_run_seal_unseal_runtime_checks()
	await _run_test_loop_runtime_checks(main)
	await _run_workspace_runtime_checks(main)
	await _run_hull_presentation_runtime_checks(main)
	await _run_loadout_contract_runtime_checks(main)

	_finish()

## The loadout contract through the real UI: a class skeleton is bare for every
## hull (pods included), and flight ops is a player decision - a console can be
## placed in a pod or in the central hull, so distributed and hybrid builds are
## reachable even though the stock design centralizes the primary console.
func _run_loadout_contract_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var editor: ShipyardEditor = shipyard._editor
	if editor == null:
		_check(false, "Shipyard exposes an editor for loadout contract checks.")
		return
	var budget: Dictionary = Catalog.shipbuilding.get("hull_budgets", {}).get("pennant_carrier", {})
	shipyard._create_new_skeleton("pennant_carrier")
	await get_tree().process_frame
	_check(
		shipyard._design != null and str(shipyard._design.hull_id) == "pennant_carrier"
		and shipyard._design.modules.is_empty() and shipyard._design.links.is_empty()
		and shipyard._design.nodes.size() == int(budget.get("max_nodes", -1))
		and shipyard._design.edges.size() == int(budget.get("max_edges", -1))
		and not editor.read_only,
		"Carrier class skeleton starts bare through the shipyard: the full measured frame with zero modules, pods included."
	)

	var port_pod_node := ""
	var starboard_pod_node := ""
	var central_node := ""
	for raw_node in editor._graph.nodes:
		var node_id := str((raw_node as Dictionary).get("id", ""))
		if node_id.begins_with("port_pod_f") and node_id.ends_with("_keel") and port_pod_node.is_empty():
			port_pod_node = node_id
		elif node_id.begins_with("stbd_pod_f") and node_id.ends_with("_keel") and starboard_pod_node.is_empty():
			starboard_pod_node = node_id
		elif node_id.begins_with("frame_") and node_id.ends_with("_rack_stbd") and central_node.is_empty():
			central_node = node_id
	var flight_part: PartDefinition = Catalog.get_part_definition("module:flight_ops")
	var placements: Array[PlacementResult] = []
	for host_node_id in [port_pod_node, starboard_pod_node, central_node]:
		placements.append(editor.commit_placement_context(flight_part, {
			"action": "add_module",
			"node_id": host_node_id,
			"component_id": "flight_ops",
			"normal": "+x"
		}))
	var all_placed := not port_pod_node.is_empty() and not starboard_pod_node.is_empty() and not central_node.is_empty()
	for result in placements:
		if not result.ok:
			all_placed = false
	var flight_ops_ids: Array[String] = []
	for raw_module in editor._graph.modules:
		if str((raw_module as Dictionary).get("type", "")) == "flight_ops":
			flight_ops_ids.append(str((raw_module as Dictionary).get("host_id", "")))
	_check(
		all_placed and placements.size() == 3 and flight_ops_ids.size() == 3
		and flight_ops_ids.has(port_pod_node) and flight_ops_ids.has(starboard_pod_node)
		and flight_ops_ids.has(central_node),
		"Flight-ops consoles accept placement in both pods and in the central hull, so distributed and hybrid builds are reachable."
	)

## Per-hull presentation must be scoped to the hull that declares it: camera
## limits revert to the shared dock settings on the next hull, applying them
## leaves the current view alone, and a hull without a dock must not consume the
## user's dock preference.
func _run_hull_presentation_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var editor: ShipyardEditor = shipyard._editor
	if editor == null or editor._camera == null:
		_check(false, "Shipyard exposes an editor and camera for hull presentation checks.")
		return
	var camera = editor._camera
	var dock_camera: Dictionary = DryDockBuilderScript.config_dictionary(DryDockBuilderScript.load_config(), "camera", "dry_dock")
	var dock_max_distance := float(dock_camera.get("max_distance", 0.0))
	var dock_max_ortho := float(dock_camera.get("max_ortho_size", 0.0))
	var carrier: Dictionary = Catalog.get_hull("pennant_carrier")
	var carrier_presentation: Dictionary = carrier.get("presentation", {}) if carrier.get("presentation", {}) is Dictionary else {}
	var carrier_camera: Dictionary = carrier_presentation.get("camera", {}) if carrier_presentation.get("camera", {}) is Dictionary else {}
	var previous_preset: String = str(camera.preset)
	var previous_roll: float = float(camera.roll)
	var previous_dock: bool = editor.dry_dock_enabled

	# A dock hull first, with the dock on, so the preference is observable.
	editor.apply_hull_presentation({})
	editor.set_dry_dock_enabled(true)
	editor.set_camera_preset("side")
	editor.apply_hull_presentation(carrier)
	_check(
		absf(float(camera._max_distance()) - float(carrier_camera.get("max_distance", 0.0))) < 0.001
		and absf(float(camera._max_ortho_size()) - float(carrier_camera.get("max_ortho_size", 0.0))) < 0.001,
		"Carrier presentation widens the shipyard camera limits."
	)
	_check(str(camera.preset) == "side", "Applying hull presentation keeps the active camera preset.")
	_check(
		not editor.is_dry_dock_available() and not editor.is_dry_dock_enabled()
		and editor._dry_dock_host != null and not editor._dry_dock_host.visible,
		"Carrier hull stages without a dry dock rig."
	)
	_check(editor.dry_dock_enabled, "Dry dock preference is kept while the hull has no dock.")

	editor.apply_hull_presentation({})
	_check(
		editor.is_dry_dock_available() and editor.is_dry_dock_enabled()
		and editor._dry_dock_host != null and editor._dry_dock_host.visible,
		"Returning to a dock hull restores the dock the user had enabled."
	)
	_check(
		absf(float(camera._max_distance()) - dock_max_distance) < 0.001
		and absf(float(camera._max_ortho_size()) - dock_max_ortho) < 0.001,
		"Carrier camera overrides do not leak into the next hull."
	)

	editor.set_dry_dock_enabled(previous_dock)
	editor.set_camera_preset(previous_preset)
	camera.set_roll(previous_roll)
	shipyard._sync_dry_dock_button()

func _rt_mouse_button(editor: ShipyardEditor, button_index: int, pressed: bool, position: Vector2, shift: bool = false, alt: bool = false, ctrl: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.position = position
	event.shift_pressed = shift
	event.alt_pressed = alt
	event.ctrl_pressed = ctrl
	editor._on_viewport_input(event)

func _rt_mouse_motion(editor: ShipyardEditor, position: Vector2, relative: Vector2, button_mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.relative = relative
	event.button_mask = button_mask
	editor._on_viewport_input(event)

func _rt_key(shipyard, keycode: int, ctrl: bool = false, shift: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	shipyard._unhandled_key_input(event)

func _run_workspace_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	if shipyard == null or shipyard._editor == null:
		_check(false, "Workspace runtime checks open the shipyard.")
		return
	var stock_kestrel: Dictionary = RosterStore.get_stock_design_for_hull("kestrel_corvette")
	var fixture_record: Dictionary = RosterStore.create_design(
		"kestrel_corvette", "Runtime Workspace Fixture",
		(stock_kestrel.get("blueprint", {}) as Dictionary).duplicate(true)
	)
	var fixture_id := str(fixture_record.get("id", ""))
	shipyard.open_design(fixture_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var editor: ShipyardEditor = shipyard._editor
	shipyard._apply_workspace_state()
	await get_tree().process_frame
	editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)
	editor.set_shell_mode(ShipyardEditor.SHELL_SOLID)
	editor.set_markers_visible(true)
	editor.set_marker_rule_filters({})
	editor.set_camera_preset("hero")
	editor._camera.set_roll(0.0)
	await get_tree().process_frame
	RosterStore.set_shipyard_view_prefs({}, true)

	# Binding table + triad faces/ring/reset.
	var bindings: Dictionary = editor.get_bindings_table()
	var binding_validation: Dictionary = ShipyardBindingsScript.validate(bindings)
	_check(
		not bindings.is_empty() and bool(binding_validation.get("ok", false))
		and ShipyardBindingsScript.action_for_key(bindings, KEY_Q, false, false, false) == ""
		and ShipyardBindingsScript.action_for_key(bindings, KEY_E, false, false, false) == "view.explode",
		"Shipyard runtime uses the data-driven binding table with no collisions and Q/E roll removed."
	)
	var triad = editor._view_triad
	var face_rects: Dictionary = triad.get_face_rects()
	var axis_vectors: Dictionary = triad.get_axis_vectors()
	_check(
		triad != null and face_rects.has("top") and face_rects.has("side") and face_rects.has("front")
		and axis_vectors.has("x") and axis_vectors.has("y") and axis_vectors.has("z"),
		"View triad projects all three world axes and exposes clickable TOP/SIDE/FRONT face chips."
	)
	editor.set_camera_preset("hero")
	triad.simulate_face_click("top")
	await get_tree().process_frame
	var triad_top_ok := editor.get_camera_preset() == "top" and editor._camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	triad.simulate_face_click("side")
	await get_tree().process_frame
	var triad_side_ok := editor.get_camera_preset() == "side" and editor._camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	triad.simulate_face_click("front")
	await get_tree().process_frame
	var triad_front_ok := editor.get_camera_preset() == "front" and editor._camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	_check(triad_top_ok and triad_side_ok and triad_front_ok, "Triad face clicks trigger the existing TOP, SIDE, and FRONT orthographic presets.")
	var roll_before_triad: float = editor._camera.roll
	var basis_before_triad: Basis = editor._camera.global_transform.basis
	triad.simulate_roll_drag(0.45)
	await get_tree().process_frame
	var triad_roll_ok: bool = absf(angle_difference(roll_before_triad, editor._camera.roll)) > 0.4 		and not editor._camera.global_transform.basis.is_equal_approx(basis_before_triad)
	triad.simulate_hero_double_click()
	await get_tree().process_frame
	var triad_reset_ok: bool = editor.get_camera_preset() == "hero" 		and editor._camera.projection == Camera3D.PROJECTION_PERSPECTIVE 		and absf(editor._camera.roll) < 0.001
	_check(triad_roll_ok and triad_reset_ok, "Triad ring drag rolls the camera around its look axis and double-click resets HERO with zero roll.")

	# CAD navigation scheme and aliases.
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	var center: Vector2 = editor._viewport_container.size * 0.5
	var yaw_before_mmb: float = editor._camera.yaw
	_rt_mouse_button(editor, MOUSE_BUTTON_MIDDLE, true, center)
	_rt_mouse_motion(editor, center + Vector2(24.0, 0.0), Vector2(24.0, 0.0), MOUSE_BUTTON_MASK_MIDDLE)
	_rt_mouse_button(editor, MOUSE_BUTTON_MIDDLE, false, center + Vector2(24.0, 0.0))
	var mmb_orbit_ok: bool = not is_equal_approx(editor._camera.yaw, yaw_before_mmb) and editor.get_camera_preset() == "custom"
	var target_before_shift_mmb: Vector3 = editor._camera.target
	_rt_mouse_button(editor, MOUSE_BUTTON_MIDDLE, true, center, true)
	_rt_mouse_motion(editor, center + Vector2(18.0, 0.0), Vector2(18.0, 0.0), MOUSE_BUTTON_MASK_MIDDLE)
	_rt_mouse_button(editor, MOUSE_BUTTON_MIDDLE, false, center + Vector2(18.0, 0.0), true)
	var shift_mmb_pan_ok: bool = not editor._camera.target.is_equal_approx(target_before_shift_mmb)
	var yaw_before_rmb: float = editor._camera.yaw
	_rt_mouse_button(editor, MOUSE_BUTTON_RIGHT, true, center)
	_rt_mouse_motion(editor, center + Vector2(16.0, 0.0), Vector2(16.0, 0.0), MOUSE_BUTTON_MASK_RIGHT)
	_rt_mouse_button(editor, MOUSE_BUTTON_RIGHT, false, center + Vector2(16.0, 0.0))
	var rmb_orbit_ok: bool = not is_equal_approx(editor._camera.yaw, yaw_before_rmb)
	var target_before_alt_left: Vector3 = editor._camera.target
	_rt_mouse_button(editor, MOUSE_BUTTON_LEFT, true, center, false, true)
	_rt_mouse_motion(editor, center + Vector2(14.0, 0.0), Vector2(14.0, 0.0), MOUSE_BUTTON_MASK_LEFT)
	_rt_mouse_button(editor, MOUSE_BUTTON_LEFT, false, center + Vector2(14.0, 0.0), false, true)
	var alt_left_pan_ok: bool = not editor._camera.target.is_equal_approx(target_before_alt_left)
	var target_before_shift_left: Vector3 = editor._camera.target
	_rt_mouse_button(editor, MOUSE_BUTTON_LEFT, true, center, true)
	_rt_mouse_motion(editor, center + Vector2(10.0, 0.0), Vector2(10.0, 0.0), MOUSE_BUTTON_MASK_LEFT)
	_rt_mouse_button(editor, MOUSE_BUTTON_LEFT, false, center + Vector2(10.0, 0.0), true)
	var shift_left_pan_ok: bool = not editor._camera.target.is_equal_approx(target_before_shift_left)
	var distance_before_wheel: float = editor._camera.distance
	var wheel_event := InputEventMouseButton.new()
	wheel_event.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_event.pressed = true
	wheel_event.position = center
	editor._on_viewport_input(wheel_event)
	var wheel_zoom_ok: bool = editor._camera.distance < distance_before_wheel
	_check(
		mmb_orbit_ok and shift_mmb_pan_ok and rmb_orbit_ok and alt_left_pan_ok and shift_left_pan_ok and wheel_zoom_ok,
		"CAD scheme works: MMB orbit, Shift+MMB pan, wheel zoom, RMB alternate orbit, and Shift/Alt-left pan aliases."
	)
	# RMB+wheel placement depth and [ ] stepping stay intact.
	editor.set_camera_preset("hero")
	editor.set_work_plane(ShipyardEditor.WORK_PLANE_FRONT)
	editor.set_depth_offset(0.0)
	editor.set_tool(ShipyardEditor.TOOL_PANEL)
	_rt_mouse_button(editor, MOUSE_BUTTON_RIGHT, true, center)
	var right_wheel := InputEventMouseButton.new()
	right_wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	right_wheel.pressed = true
	right_wheel.position = center
	right_wheel.button_mask = MOUSE_BUTTON_MASK_RIGHT
	editor._on_viewport_input(right_wheel)
	_rt_mouse_button(editor, MOUSE_BUTTON_RIGHT, false, center)
	var rmb_wheel_depth_ok: bool = absf(editor.depth_offset - editor.grid_unit) < 0.001
	_rt_key(shipyard, KEY_BRACKETRIGHT)
	var bracket_depth_ok: bool = absf(editor.depth_offset - 2.0 * editor.grid_unit) < 0.001
	editor.cancel_placement()
	editor.set_depth_offset(0.0)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	_check(rmb_wheel_depth_ok and bracket_depth_ok, "RMB+wheel placement depth and [ ] depth stepping remain intact under the CAD scheme.")

	# Q/E no longer roll the camera; E still toggles explode.
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	var roll_before_qe: float = editor._camera.roll
	var explode_before_e: bool = editor.explode_enabled
	_rt_key(shipyard, KEY_Q)
	_rt_key(shipyard, KEY_E)
	await get_tree().process_frame
	var qe_roll_removed: bool = absf(editor._camera.roll - roll_before_qe) < 0.0001 and editor.explode_enabled != explode_before_e
	_check(qe_roll_removed, "Q no longer rolls the camera in COMPONENTS and E toggles explode without rolling.")
	editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)
	editor.set_shell_mode(ShipyardEditor.SHELL_SOLID)
	editor.set_camera_preset("hero")
	editor._camera.set_roll(0.0)

	# Layer toggles and cutaway/layers/nav never mutate blueprint, revision, dirty, undo, stats, or audit.
	await get_tree().process_frame
	var purity_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var purity_revision := editor.get_document_revision()
	var purity_undo := editor._command_stack.undo_depth()
	var purity_dirty: bool = bool(shipyard._dirty)
	var purity_stats := var_to_str(_runtime_scalar_stats(shipyard._stats))
	var purity_audit := JSON.stringify(editor.get_audit_report())
	var layer_strip_ok: bool = editor._layers_strip != null and editor._layer_toggles.size() == 8 		and editor._layer_shell_option != null and editor._layer_rule_buttons.size() >= 4
	editor.set_silhouette_enabled(true)
	editor.set_network_overlay_enabled(false)
	editor.set_port_overlay_enabled(false)
	editor.set_modules_visible(false)
	editor.set_markers_visible(false)
	editor.set_stress_overlay_enabled(true)
	editor.set_grid_visible(false)
	editor.set_dry_dock_enabled(false)
	editor.set_shell_mode(ShipyardEditor.SHELL_CUTAWAY)
	editor.set_cutaway_axis("y")
	editor.set_cutaway_depth(0.5)
	editor.set_cutaway_beyond_mode("hide")
	await get_tree().process_frame
	var layers_state: Dictionary = editor.get_layer_state()
	var grid_hidden_ok: bool = editor._grid_root != null and not editor._grid_root.visible
	var dock_hidden_ok: bool = editor._dry_dock_host != null and not editor._dry_dock_host.visible
	var purity_ok: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == purity_bp
		and editor.get_document_revision() == purity_revision
		and editor._command_stack.undo_depth() == purity_undo
		and bool(shipyard._dirty) == purity_dirty
		and var_to_str(_runtime_scalar_stats(shipyard._stats)) == purity_stats
		and JSON.stringify(editor.get_audit_report()) == purity_audit
	)
	_check(
		layer_strip_ok and grid_hidden_ok and dock_hidden_ok and purity_ok
		and not bool(layers_state.get("modules", true))
		and not bool(layers_state.get("conduits", true))
		and not bool(layers_state.get("grid", true))
		and str(layers_state.get("shell_mode", "")) == ShipyardEditor.SHELL_CUTAWAY,
		"Layers strip toggles drive visibility/modes and nav/layers/cutaway never mutate blueprint, revision, dirty, undo, stats, or audit."
	)

	# Cutaway recompute caching and hide/ghost picking behavior.
	editor.set_modules_visible(true)
	editor.set_shell_mode(ShipyardEditor.SHELL_SOLID)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	await get_tree().process_frame
	var solid_hit_panel := ""
	var solid_screen := Vector2(-1.0, -1.0)
	var solid_panels: Dictionary = editor.get_visual_result().get("panel_nodes", {})
	for raw_panel_id in solid_panels.keys():
		var holder = solid_panels[raw_panel_id]
		if not (holder is Node3D) or not (holder as Node3D).visible:
			continue
		var panel_id := str(raw_panel_id)
		var screen := editor._camera.unproject_position(_runtime_holder_world_center(holder as Node3D))
		if not _runtime_screen_in_viewport(editor, screen):
			continue
		var hit: Dictionary = editor.hit_test(screen)
		if str(hit.get("type", "")) == "panel" and str(hit.get("id", "")) == panel_id:
			solid_hit_panel = panel_id
			solid_screen = screen
			break
	editor.set_shell_mode(ShipyardEditor.SHELL_CUTAWAY)
	editor.set_cutaway_axis("x")
	editor.set_cutaway_depth(0.25)
	editor.set_cutaway_beyond_mode("hide")
	await get_tree().process_frame
	var cut_state_a: Dictionary = editor.get_cutaway_state()
	var recompute_a := int(cut_state_a.get("recompute_count", 0))
	editor.set_cutaway_depth(0.25)
	editor.orbit_camera(8.0, 0.0)
	var recompute_same := int(editor.get_cutaway_state().get("recompute_count", -1))
	editor.set_cutaway_depth(0.35)
	var recompute_b := int(editor.get_cutaway_state().get("recompute_count", 0))
	var cut_state_b: Dictionary = editor.get_cutaway_state()
	var cutaway_cache_ok: bool = recompute_same == recompute_a and recompute_b == recompute_a + 1
	var hidden_pick_ok := true
	if not solid_hit_panel.is_empty():
		var hidden_ids: Array = cut_state_a.get("hidden", []) if (cut_state_a.get("hidden", []) as Array).size() > 0 else cut_state_b.get("hidden", [])
		if not hidden_ids.has("panel:%s" % solid_hit_panel):
			# Choose a depth that hides the pickable panel.
			for step in range(1, 20):
				editor.set_cutaway_depth(float(step) * 0.05)
				var probe_state: Dictionary = editor.get_cutaway_state()
				if (probe_state.get("hidden", []) as Array).has("panel:%s" % solid_hit_panel):
					cut_state_b = probe_state
					break
		hidden_pick_ok = editor._is_part_hidden_from_pick("panel", solid_hit_panel)
		var hidden_hit: Dictionary = editor.hit_test(solid_screen)
		hidden_pick_ok = hidden_pick_ok and not (str(hidden_hit.get("type", "")) == "panel" and str(hidden_hit.get("id", "")) == solid_hit_panel)
	editor.set_cutaway_beyond_mode("ghost")
	await get_tree().process_frame
	var ghost_state: Dictionary = editor.get_cutaway_state()
	var ghost_pick_ok := false
	if not solid_hit_panel.is_empty():
		var ghost_pickable := not editor._is_part_hidden_from_pick("panel", solid_hit_panel)
		var ghost_hit: Dictionary = editor.hit_test(solid_screen)
		ghost_pick_ok = ghost_pickable and str(ghost_hit.get("type", "")) == "panel" and str(ghost_hit.get("id", "")) == solid_hit_panel
	_check(
		absf(float(cut_state_a.get("threshold", 0.0)) - float(cut_state_b.get("threshold", 0.0))) != 0.0
		and cutaway_cache_ok
		and int(ghost_state.get("counts", {}).get("ghosted", 0)) > 0
		and int(ghost_state.get("counts", {}).get("hidden", -1)) == 0
		and hidden_pick_ok and ghost_pick_ok,
		"Cutaway visibility recomputes only on plane/revision change; hidden parts are unpickable while ghosted parts stay pickable."
	)
	editor.set_shell_mode(ShipyardEditor.SHELL_SOLID)
	editor.set_cutaway_depth(0.0)
	editor.set_cutaway_beyond_mode("ghost")
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()

	# Marker filters stay consistent between 3D markers and work-order list.
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_markers_visible(true)
	editor.set_marker_rule_filters({})
	await get_tree().process_frame
	shipyard._refresh_interior_audit()
	await get_tree().process_frame
	var all_marker_entries: Array[Dictionary] = editor.get_audit_marker_entries()
	var all_rules: Dictionary = {}
	for entry in all_marker_entries:
		all_rules[str(entry.get("rule", ""))] = true
	var filtered_rule := ""
	if all_rules.has("conduit_through_module"):
		filtered_rule = "conduit_through_module"
	elif all_marker_entries.size() > 0:
		filtered_rule = str(all_marker_entries[0].get("rule", ""))
	var filter_consistency_ok := false
	if not filtered_rule.is_empty():
		editor.set_marker_rule_filter(filtered_rule, false)
		await get_tree().process_frame
		var filtered_entries: Array[Dictionary] = editor.get_audit_marker_entries()
		var marker_rules_ok := true
		for entry in filtered_entries:
			if str(entry.get("rule", "")) == filtered_rule:
				marker_rules_ok = false
		var list_rules_ok := true
		for raw_order in shipyard._work_order_set.get("orders", []):
			if raw_order is Dictionary and str((raw_order as Dictionary).get("rule", "")) == filtered_rule:
				list_rules_ok = false
		filter_consistency_ok = marker_rules_ok and list_rules_ok and filtered_entries.size() < all_marker_entries.size()
		editor.set_marker_rule_filter(filtered_rule, true)
		await get_tree().process_frame
	_check(
		filter_consistency_ok and not all_marker_entries.is_empty()
		and editor.get_audit_marker_entries().size() == all_marker_entries.size(),
		"Marker rule filters remove matching findings from both 3D markers and the work-order list consistently."
	)
	editor.set_markers_visible(false)
	_check(editor.get_audit_marker_entries().is_empty(), "Markers layer visibility hides all 3D audit markers.")
	editor.set_markers_visible(true)
	editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)

	# Bulk reroute pre-apply summary: cancel zero mutation, apply one undo step, undo round trip.
	var bulk_bp: Dictionary = (stock_kestrel.get("blueprint", {}) as Dictionary).duplicate(true)
	var bulk_links: Array = bulk_bp.get("links", [])
	if not bulk_links.is_empty() and bulk_links[0] is Dictionary:
		(bulk_links[0] as Dictionary)["path"] = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	var bulk_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Bulk Fixture", bulk_bp)
	var bulk_id := str(bulk_record.get("id", ""))
	shipyard.open_design(bulk_id)
	await get_tree().process_frame
	await get_tree().process_frame
	editor = shipyard._editor
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	var before_bulk_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var before_bulk_rev := editor.get_document_revision()
	var before_bulk_undo := editor._command_stack.undo_depth()
	var before_bulk_dirty: bool = bool(shipyard._dirty)
	var preview_open: Dictionary = editor.preview_reroute_auto_links()
	var preview_pure: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == before_bulk_bp
		and editor.get_document_revision() == before_bulk_rev
		and editor._command_stack.undo_depth() == before_bulk_undo
		and bool(shipyard._dirty) == before_bulk_dirty
	)
	shipyard._on_reroute_conduits_pressed()
	await get_tree().process_frame
	var modal_open: bool = shipyard._modal != null and shipyard._modal.is_open() 		and str(shipyard._modal._title_label.text) == "BULK REROUTE PREVIEW"
	var modal_text := str(shipyard._modal._message_label.text) if shipyard._modal != null else ""
	var summary_matches := modal_text.contains(str(preview_open.get("summary", "")))
	shipyard._modal._on_option_pressed("cancel")
	await get_tree().process_frame
	var cancel_ok: bool = (
		not shipyard._modal.is_open()
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == before_bulk_bp
		and editor.get_document_revision() == before_bulk_rev
		and editor._command_stack.undo_depth() == before_bulk_undo
		and bool(shipyard._dirty) == before_bulk_dirty
	)
	shipyard._on_reroute_conduits_pressed()
	await get_tree().process_frame
	var apply_modal_open: bool = shipyard._modal != null and shipyard._modal.is_open()
	if apply_modal_open:
		shipyard._modal._on_option_pressed("confirm")
		await get_tree().process_frame
	var applied_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var trial_links_json: String = JSON.stringify((preview_open.get("trial_source", {}) as Dictionary).get("links", []))
	var applied_links_json: String = JSON.stringify(editor.design.links)
	var apply_ok: bool = (
		apply_modal_open and applied_bp != before_bulk_bp
		and editor.get_document_revision() == before_bulk_rev + 1
		and editor._command_stack.undo_depth() == before_bulk_undo + 1
		and applied_links_json == trial_links_json
		and str(editor.get_undo_label()).to_lower().contains("reroute")
	)
	editor.undo()
	await get_tree().process_frame
	var undo_ok: bool = (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == before_bulk_bp
		and editor._command_stack.undo_depth() == before_bulk_undo
	)
	_check(
		preview_pure and modal_open and summary_matches and cancel_ok and apply_ok and undo_ok,
		"Bulk reroute summary opens a read-only trial-copy modal; Cancel is byte-identical, Apply equals the trial copy in one undo step, and Undo restores all links."
	)

	# Persistence round trip + defaults on missing keys.
	editor.set_view_mode(ShipyardEditor.VIEW_EXTERIOR)
	editor.set_layer_state({
		"shell_mode": "cutaway", "silhouette": true, "modules": true, "conduits": false,
		"ports": false, "markers": false, "stress": false, "grid": false, "dock": false,
		"cutaway_axis": "y", "cutaway_depth": 0.42, "cutaway_beyond_mode": "hide",
		"marker_rule_filters": {"blocked_link": false, "power_fuel_crossing": true, "conduit_through_module": true, "module_no_service_access": true}
	})
	editor.set_camera_preset("side")
	editor._camera.set_roll(0.31)
	shipyard._set_left_collapsed(true)
	shipyard._set_right_collapsed(false)
	shipyard._persist_workspace_state()
	await get_tree().process_frame
	RosterStore.reload_all()
	var reloaded_prefs: Dictionary = RosterStore.get_workspace_prefs()
	var reloaded_layers: Dictionary = reloaded_prefs.get("layers", {})
	var persisted_ok: bool = (
		str(reloaded_layers.get("shell_mode", "")) == "cutaway"
		and str(reloaded_layers.get("cutaway_axis", "")) == "y"
		and absf(float(reloaded_layers.get("cutaway_depth", 0.0)) - 0.42) < 0.001
		and str(reloaded_layers.get("cutaway_beyond_mode", "")) == "hide"
		and not bool(reloaded_layers.get("conduits", true))
		and not bool(reloaded_layers.get("markers", true))
		and not bool(reloaded_layers.get("marker_rule_filters", {}).get("blocked_link", true))
		and str(reloaded_prefs.get("camera_preset", "")) == "side"
		and absf(float(reloaded_prefs.get("camera_roll", 0.0)) - 0.31) < 0.001
		and bool((reloaded_prefs.get("panel_collapsed", {}) as Dictionary).get("left", false))
	)
	# Reopen the shipyard (fresh screen) so the persisted workspace is applied from session.json.
	main._show_shipyard(false, fixture_id)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	shipyard = main._current_screen
	editor = shipyard._editor
	await get_tree().process_frame
	var reapplied_layers: Dictionary = editor.get_layer_state()
	var reapply_ok: bool = (
		str(reapplied_layers.get("shell_mode", "")) == "cutaway"
		and str(reapplied_layers.get("cutaway_axis", "")) == "y"
		and absf(float(reapplied_layers.get("cutaway_depth", 0.0)) - 0.42) < 0.001
		and not bool(reapplied_layers.get("markers", true))
		and not bool((reapplied_layers.get("marker_rule_filters", {}) as Dictionary).get("blocked_link", true))
		and editor.get_camera_preset() == "side"
		and absf(editor._camera.roll - 0.31) < 0.001
		and shipyard._left_collapsed
	)
	RosterStore.set_shipyard_view_prefs({}, true)
	RosterStore.reload_all()
	var default_prefs: Dictionary = RosterStore.get_workspace_prefs()
	var defaults_ok: bool = (
		str(default_prefs.get("active_tab", "")) == "build"
		and str((default_prefs.get("layers", {}) as Dictionary).get("shell_mode", "")) == "solid"
		and bool((default_prefs.get("layers", {}) as Dictionary).get("conduits", false))
		and (default_prefs.get("work_order_filter", []) as Array).size() == 5
		and not bool((default_prefs.get("panel_collapsed", {}) as Dictionary).get("left", true))
	)
	_check(
		persisted_ok and reapply_ok and defaults_ok,
		"Workspace state (tab, layers, shell/cutaway, camera preset+roll, filters, collapsed panels) survives save/reload and missing keys reset to defaults."
	)
	shipyard._apply_workspace_state()
	await get_tree().process_frame

func _runtime_network_source(nodes: Array, edges: Array, modules: Array, links: Array = []) -> Dictionary:
	return {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": "bastion_frigate",
		"grid_unit": float(Catalog.shipbuilding.get("grid_unit", 0.5)),
		"nodes": nodes,
		"edges": edges,
		"panels": [],
		"modules": modules,
		"links": links,
		"fatigue": {}
	}

func _runtime_network_node(node_id: String, x: float, y: float, z: float = 0.0) -> Dictionary:
	return {"id": node_id, "pos": [x, y, z]}

func _runtime_network_edge(edge_id: String, node_a: String, node_b: String) -> Dictionary:
	return {
		"id": edge_id,
		"a": node_a,
		"b": node_b,
		"material": "steel",
		"girder_type": "keel_beam",
		"section_rating": 0.0
	}

func _runtime_network_module(module_id: String, node_id: String, component_id: String, normal: Array) -> Dictionary:
	return {"id": module_id, "node": node_id, "type": component_id, "normal": normal}

func _runtime_find_warning(warnings: Array, needle: String) -> String:
	for raw_warning in warnings:
		var warning := str(raw_warning)
		if warning.contains(needle):
			return warning
	return ""

func _runtime_link_touching(links: Array, resource_type: String, part_id: String) -> Dictionary:
	for raw_link in links:
		var link: Dictionary = raw_link
		if str(link.get("resource_type", "")) != resource_type:
			continue
		if str(link.get("from_part", "")) == part_id or str(link.get("to_part", "")) == part_id:
			return link
	return {}

func _run_resource_network_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var editor: ShipyardEditor = shipyard._editor

	var skeleton_model := ShipDesign.from_dict(
		_runtime_network_source(
			[
				_runtime_network_node("core", 0.0, 0.0, 0.0),
				_runtime_network_node("n1", 4.0, 0.0, 0.0),
				_runtime_network_node("n2", 4.0, 1.0, 0.0)
			],
			[
				_runtime_network_edge("e0", "core", "n1"),
				_runtime_network_edge("e1", "n1", "n2")
			],
			[]
		),
		Catalog.shipbuilding
	)
	var created: Dictionary = RosterStore.create_design_from_model(skeleton_model, "Runtime Network Fixture")
	var design_id := str(created.get("id", ""))
	shipyard.open_design(design_id)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		not design_id.is_empty() and editor != null
		and editor._graph.nodes.size() == 3 and editor._graph.edges.size() == 2
		and editor._graph.modules.is_empty()
		and not editor.read_only,
		"Runtime network fixture opens an editable three-joint, two-girder skeleton without modules."
	)

	var reactor: Dictionary = editor.mount_module("core", "fusion_core", "+x")
	await get_tree().process_frame
	var reactor_id := str(reactor.get("id", ""))
	_check(
		not reactor.is_empty() and editor._graph.modules.size() == 1
		and editor._graph.links.is_empty(),
		"Placing a reactor on the core joint succeeds through the editor placement path with no links required yet."
	)

	var engine: Dictionary = editor.mount_module("core", "plasma_drive", "-x")
	await get_tree().process_frame
	var engine_id := str(engine.get("id", ""))
	var engine_power_link := _runtime_link_touching(editor._graph.links, "power", engine_id)
	_check(
		not engine.is_empty() and not engine_power_link.is_empty()
		and (engine_power_link.get("path", []) as Array).size() >= 2
		and not _runtime_find_warning(shipyard._stats.get("resource_warnings", []), "no fuel connection").is_empty(),
		"Placing a non-adjacent engine auto-routes a power link through the structure while fuel remains to be supplied."
	)

	var tank: Dictionary = editor.mount_module("n1", "fuel_tank_medium", "-x")
	await get_tree().process_frame
	var tank_id := str(tank.get("id", ""))
	var engine_fuel_link := _runtime_link_touching(editor._graph.links, "fuel", engine_id)
	_check(
		not tank.is_empty() and not engine_fuel_link.is_empty()
		and (engine_fuel_link.get("path", []) as Array).size() >= 2
		and _runtime_link_touching(editor._graph.links, "fuel", tank_id).get("id", "") == engine_fuel_link.get("id", ""),
		"Placing a fuel tank auto-routes a fuel link along the girder structure to the engine."
	)

	var weapon: Dictionary = editor.mount_module("n2", "pulse_laser", "+x")
	await get_tree().process_frame
	var weapon_id := str(weapon.get("id", ""))
	var weapon_power_link := _runtime_link_touching(editor._graph.links, "power", weapon_id)
	var connected_stats: Dictionary = shipyard._stats
	var connected_summary: Dictionary = connected_stats.get("connectivity", {})
	_check(
		not weapon.is_empty() and not weapon_power_link.is_empty()
		and editor._graph.links.size() == 3
		and int(connected_summary.get("power_consumer_count", 0)) == 2
		and int(connected_summary.get("powered_consumer_count", 0)) == 2
		and bool(connected_summary.get("fuel_connected", false))
		and int(connected_summary.get("connected_engine_count", 0)) == 1
		and int(connected_summary.get("blocked_link_count", 0)) == 0
		and (connected_stats.get("resource_warnings", []) as Array).is_empty()
		and bool(shipyard._validation.get("valid", false)),
		"Placing a non-adjacent weapon auto-routes power, and validation passes with reactor and tank connectivity intact."
	)
	_check(
		float(connected_stats.get("usable_fuel", 0.0)) > 0.0
		and float(connected_stats.get("delta_v", 0.0)) > 0.0
		and connected_stats.get("delta_v") != null,
		"Connected fuel tank and engine feed usable fuel into live shipyard delta-v stats."
	)

	var rejected := editor.commit_placement_context(
		PartCatalog.get_part("module:pulse_laser", Catalog.shipbuilding, Catalog.components),
		{
			"action": "add_module",
			"component_id": "pulse_laser",
			"host_type": "edge",
			"host_id": "e1",
			"normal": "+x"
		}
	)
	var rejection_message := str(rejected.message if rejected != null else "")
	_check(
		rejected != null and not rejected.ok
		and rejected.error_codes().has("PORT_TYPE_MISMATCH")
		and rejection_message.contains("weapon_mount")
		and rejection_message.contains("girder e1")
		and rejection_message.contains("weapon hardpoint")
		and shipyard._placement_feedback_label.text.contains("weapon_mount")
		and editor._graph.modules.size() == 4,
		"Mounting a weapon on a bare girder is rejected with a structured missing-port reason surfaced in the shipyard UI."
	)

	shipyard._on_save_pressed()
	var links_saved: Array = BlueprintSerializer.to_dict(editor.design, Catalog.shipbuilding).get("links", [])
	var json_saved := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var stored_record: Dictionary = RosterStore.get_design_record(design_id)
	var stored_links: Array = (stored_record.get("blueprint", {}) as Dictionary).get("links", [])
	_check(
		links_saved.size() == 3 and stored_links.size() == 3
		and JSON.stringify(stored_links) == JSON.stringify(links_saved) and not bool(shipyard._dirty),
		"Saving a wired design persists its three link records through RosterStore."
	)

	RosterStore.reload_all()
	shipyard.open_design(design_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var links_reloaded: Array = BlueprintSerializer.to_dict(editor.design, Catalog.shipbuilding).get("links", [])
	var json_reloaded := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var round_trip_paths_ok := links_reloaded.size() == 3
	for raw_link in links_reloaded:
		var link: Dictionary = raw_link
		round_trip_paths_ok = round_trip_paths_ok and (link.get("path", []) as Array).size() >= 2
	_check(
		round_trip_paths_ok and json_reloaded == json_saved
		and not _runtime_link_touching(editor._graph.links, "power", weapon_id).is_empty()
		and not _runtime_link_touching(editor._graph.links, "fuel", engine_id).is_empty(),
		"Saving, reloading storage, and reopening the design round-trips all link records and routed paths."
	)

	editor.select_object("edge", "e1")
	var edge_deleted: bool = editor.delete_selection()
	await get_tree().process_frame
	var blocked_summary: Dictionary = shipyard._stats.get("connectivity", {})
	var blocked_warning := _runtime_find_warning(shipyard._validation.get("warnings", []), "is blocked")
	_check(
		edge_deleted and int(blocked_summary.get("blocked_link_count", 0)) >= 1
		and blocked_warning.contains("route structure removed")
		and editor._graph.links.size() == 3,
		"Deleting an intermediate girder leaves link records intact and flags their paths as blocked in validation."
	)

	var fuel_model := ShipDesign.from_dict(
		_runtime_network_source(
			[
				_runtime_network_node("core", 0.0, 0.0, 0.0),
				_runtime_network_node("n1", 4.0, 0.0, 0.0)
			],
			[_runtime_network_edge("e0", "core", "n1")],
			[_runtime_network_module("m000", "core", "fusion_core", [1.0, 0.0, 0.0])]
		),
		Catalog.shipbuilding
	)
	var fuel_created: Dictionary = RosterStore.create_design_from_model(fuel_model, "Runtime Fuel Fixture")
	var fuel_design_id := str(fuel_created.get("id", ""))
	shipyard.open_design(fuel_design_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var mounted_engine: Dictionary = editor.mount_module("core", "plasma_drive", "-x")
	await get_tree().process_frame
	var fuel_missing_warning := _runtime_find_warning(shipyard._stats.get("resource_warnings", []), "no fuel connection")
	var fuel_missing_summary: Dictionary = shipyard._stats.get("connectivity", {})
	_check(
		not fuel_design_id.is_empty() and not mounted_engine.is_empty()
		and not bool(fuel_missing_summary.get("fuel_connected", true))
		and float(shipyard._stats.get("delta_v", -1.0)) == 0.0
		and not fuel_missing_warning.is_empty()
		and fuel_missing_warning.contains("no route to a fuel tank"),
		"An engine on a reactor-powered design with no fuel tank is flagged and yields zero delta-v."
	)

	var mounted_tank: Dictionary = editor.mount_module("n1", "fuel_tank_medium", "-x")
	await get_tree().process_frame
	var fuel_connected_warning := _runtime_find_warning(shipyard._stats.get("resource_warnings", []), "no fuel connection")
	var fuel_connected_summary: Dictionary = shipyard._stats.get("connectivity", {})
	var fuel_link_after_tank := _runtime_link_touching(editor._graph.links, "fuel", str(mounted_engine.get("id", "")))
	_check(
		not mounted_tank.is_empty() and fuel_connected_warning.is_empty()
		and not fuel_link_after_tank.is_empty()
		and bool(fuel_connected_summary.get("fuel_connected", false))
		and int(fuel_connected_summary.get("connected_engine_count", 0)) == 1
		and float(shipyard._stats.get("usable_fuel", 0.0)) > 0.0
		and float(shipyard._stats.get("delta_v", 0.0)) > 0.0
		and bool(shipyard._validation.get("valid", false)),
		"Adding a fuel tank auto-routes a fuel link, clears the engine warning, and produces positive delta-v."
	)

func _run_view_mode_runtime_checks(main) -> void:
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var editor: ShipyardEditor = shipyard._editor
	RosterStore.set_shipyard_view_prefs({}, true)

	shipyard._select_hull("bastion_frigate")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		bool(editor.design.volumetric) and editor.explode_enabled
		and editor.explode_amount > 0.0 and editor.explode_amount <= ShipyardEditor.EXPLODE_LIMIT
		and shipyard._explode_checkbox.button_pressed
		and absf(float(shipyard._explode_slider.value) - editor.explode_amount) < 0.001,
		"Editor defaults to pointer-driven opaque explosion for volumetric designs."
	)

	editor.clear_selection()
	editor.set_port_overlay_enabled(false)
	editor.set_explode_enabled(false)
	editor.set_explode_amount(0.0)
	var empty_screen := _runtime_find_empty_screen(editor)
	if empty_screen.x >= 0.0:
		editor._update_hover(empty_screen)
	await get_tree().process_frame
	await get_tree().process_frame
	var closed_result: Dictionary = editor.get_visual_result()
	var closed_panels: Dictionary = _runtime_shell_panel_holders(closed_result)
	var panel_metrics: Dictionary = closed_result.get("panel_metrics", {})
	var full_span_ok := not closed_panels.is_empty()
	var closed_opaque_ok := full_span_ok
	var tags_ok := full_span_ok
	for raw_id in closed_panels.keys():
		var panel_id := str(raw_id)
		var holder: Node3D = closed_panels[panel_id]
		var metric: Dictionary = panel_metrics.get(panel_id, {})
		var authored_span := float(metric.get("span", 0.0))
		var body := _runtime_panel_body(holder)
		if body == null or not (body.mesh is BoxMesh) or authored_span <= 0.0 or absf((body.mesh as BoxMesh).size.y - authored_span) > 0.001:
			full_span_ok = false
		var material := _runtime_panel_material(holder)
		if material == null or material.albedo_color.a < 0.999 or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			closed_opaque_ok = false
		var tags = holder.get_meta("panel_tags", [])
		var normal: Vector3 = holder.get_meta("explode_normal", Vector3.ZERO)
		if not (tags is Array) or not (tags as Array).has("shell") or not (tags as Array).has("enclosure") or not (tags as Array).has("cutaway") or not (tags as Array).has("explode") or not (tags as Array).has("surface_mount") or str(holder.get_meta("panel_id", "")) != panel_id or normal.length_squared() <= 0.000001:
			tags_ok = false
	_check(full_span_ok, "Shell panels render at their full authored span rather than a visual shrink.")
	_check(closed_opaque_ok, "Closed shell panels render opaque with alpha transparency disabled.")
	_check(tags_ok, "Shell panels are tagged for enclosure, cutaway, exploded display, and surface mounting.")

	var default_holder := Node3D.new()
	main.add_child(default_holder)
	var default_result: Dictionary = ShipVisualBuilderScript.build(default_holder, {
		"design": editor.design,
		"config": Catalog.shipbuilding,
		"combat_config": Catalog.get_combat_config(),
		"components": Catalog.components,
		"detail": ShipVisualBuilderScript.DETAIL_REDUCED,
		"show_nodes": false
	})
	var default_shells := _runtime_shell_panel_holders(default_result)
	var default_closed_ok := not default_shells.is_empty()
	for raw_id in default_shells.keys():
		var default_material := _runtime_panel_material(default_shells[raw_id])
		if default_material == null or default_material.albedo_color.a < 0.999:
			default_closed_ok = false
	default_holder.queue_free()
	_check(default_closed_ok, "Default visual builds for thumbnails, previews, and battle stay closed and opaque.")

	var base_shell_origins := {}
	var target_panel_id := ""
	var target_panel_screen := Vector2(-1.0, -1.0)
	var panel_ids: Array[String] = []
	for raw_id in closed_panels.keys():
		panel_ids.append(str(raw_id))
	panel_ids.sort()
	for panel_id in panel_ids:
		var holder: Node3D = closed_panels[panel_id]
		var rest_position: Vector3 = holder.get_meta("rest_position", holder.transform.origin)
		base_shell_origins[panel_id] = rest_position
		var screen := editor._camera.unproject_position(_runtime_holder_world_center(holder))
		if target_panel_id.is_empty() and _runtime_screen_in_viewport(editor, screen):
			var hit: Dictionary = editor.hit_test(screen)
			if str(hit.get("type", "")) == "panel" and str(hit.get("id", "")) == panel_id:
				target_panel_id = panel_id
				target_panel_screen = screen
	_check(not target_panel_id.is_empty(), "A camera-facing shell panel can be targeted for local explosion.")

	var blueprint_before := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var design_panels_before := var_to_str(editor.design.panels)
	var stats_before := var_to_str(_runtime_scalar_stats(shipyard._stats))
	var metrics_before := var_to_str((editor.stats.get("geometry", {}) as Dictionary).get("panel_metrics", {}))
	var pick_centers_before := _runtime_panel_pick_centers(editor)
	editor.set_explode_amount(0.7)
	editor.set_explode_enabled(true)
	editor._update_hover(target_panel_screen)
	await get_tree().process_frame
	var stable_panel_holder = editor.get_visual_result().get("panel_nodes", {}).get(target_panel_id, null)
	var stable_instance_id: int = int(stable_panel_holder.get_instance_id()) if stable_panel_holder is Node else 0
	await get_tree().create_timer(0.45).timeout

	var exposed_result: Dictionary = editor.get_visual_result()
	var exposed_panels: Dictionary = _runtime_shell_panel_holders(exposed_result)
	var local_count := 0
	var moved_count := 0
	var lateral_ok := false
	var displacement_ok := exposed_panels.size() == closed_panels.size() and not exposed_panels.is_empty()
	var exposed_opaque_ok := true
	var stable_after = exposed_result.get("panel_nodes", {}).get(target_panel_id, null)
	var stable_after_id: int = int(stable_after.get_instance_id()) if stable_after is Node else 0
	var displaced_holder_stable: bool = stable_instance_id != 0 and stable_after_id == stable_instance_id
	for raw_id in exposed_panels.keys():
		var panel_id := str(raw_id)
		var holder: Node3D = exposed_panels[panel_id]
		var material := _runtime_panel_material(holder)
		if material == null or material.albedo_color.a < 0.999 or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			exposed_opaque_ok = false
		var rest_position: Vector3 = base_shell_origins.get(panel_id, holder.transform.origin)
		var delta: Vector3 = holder.transform.origin - rest_position
		var normal: Vector3 = holder.get_meta("explode_normal", Vector3.ZERO)
		var weight := float(editor._panel_exposure_weights.get(panel_id, 0.0))
		if weight > 0.01:
			local_count += 1
			if delta.length() > 0.02:
				moved_count += 1
			if delta.dot(normal.normalized()) <= 0.0:
				displacement_ok = false
			if delta.cross(normal.normalized()).length() > 0.005:
				lateral_ok = true
		elif delta.length() > 0.01:
			displacement_ok = false
	var target_weight := float(editor._panel_exposure_weights.get(target_panel_id, 0.0))
	var all_panel_nodes: Dictionary = exposed_result.get("panel_nodes", {})
	for raw_id in all_panel_nodes.keys():
		var holder_node = all_panel_nodes[raw_id]
		if holder_node is Node3D and not bool((holder_node as Node3D).get_meta("shell", false)):
			var interior_material := _runtime_panel_material(holder_node)
			if interior_material == null or interior_material.albedo_color.a < 0.999 or interior_material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				exposed_opaque_ok = false
	_check(
		displacement_ok and local_count > 0 and local_count < exposed_panels.size()
		and moved_count >= local_count and lateral_ok and target_weight > 0.9,
		"Cursor proximity opens a local opaque window of shell panels with normal lift and lateral peel."
	)
	_check(exposed_opaque_ok, "Pointer-driven explosion keeps shell and interior panels fully opaque.")
	_check(displaced_holder_stable, "Pointer-driven explosion animates existing panel nodes without rebuilding meshes.")
	_check(
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == blueprint_before
		and var_to_str(editor.design.panels) == design_panels_before
		and var_to_str(_runtime_scalar_stats(shipyard._stats)) == stats_before
		and var_to_str((editor.stats.get("geometry", {}) as Dictionary).get("panel_metrics", {})) == metrics_before
		and var_to_str(_runtime_panel_pick_centers(editor)) == var_to_str(pick_centers_before)
		and not bool(shipyard._dirty),
		"Pointer-driven explosion is visual-only: blueprint, panel geometry, pick centers, and statistics stay unchanged."
	)
	var displaced_mapped := 0
	for raw_id in exposed_panels.keys():
		var panel_id := str(raw_id)
		if float(editor._panel_exposure_weights.get(panel_id, 0.0)) <= 0.9:
			continue
		var moved_holder: Node3D = exposed_panels[panel_id]
		var moved_screen := editor._camera.unproject_position(_runtime_holder_world_center(moved_holder))
		if not _runtime_screen_in_viewport(editor, moved_screen):
			continue
		var moved_hit: Dictionary = editor.hit_test(moved_screen)
		if str(moved_hit.get("type", "")) == "panel" and str(moved_hit.get("id", "")) == panel_id:
			displaced_mapped += 1
	_check(displaced_mapped >= 1, "Displaced local shell panels remain pickable and map back to their panel IDs.")

	editor._update_hover(empty_screen)
	await get_tree().create_timer(0.65).timeout
	var closed_after := _runtime_shell_panel_holders(editor.get_visual_result())
	var closed_restored_ok := closed_after.size() == closed_panels.size() and not closed_after.is_empty()
	for raw_id in closed_after.keys():
		var panel_id := str(raw_id)
		var holder: Node3D = closed_after[panel_id]
		if holder.transform.origin.distance_to(base_shell_origins.get(panel_id, holder.transform.origin) as Vector3) > 0.01:
			closed_restored_ok = false
	_check(closed_restored_ok, "Moving the pointer away smoothly returns opaque shell panels to their closed rest pose.")

	editor.set_camera_preset("top")
	await get_tree().process_frame
	await get_tree().process_frame
	var top_empty_screen := _runtime_find_empty_screen(editor)
	editor.set_explode_amount(0.7)
	editor.set_explode_enabled(true)
	var top_panel_id := ""
	var top_rest_screen := Vector2(-1.0, -1.0)
	for panel_id in panel_ids:
		var holder: Node3D = closed_after.get(panel_id, null)
		if holder == null:
			continue
		var screen := editor._camera.unproject_position(_runtime_holder_world_center(holder))
		if not _runtime_screen_in_viewport(editor, screen):
			continue
		var hit: Dictionary = editor.hit_test(screen)
		if str(hit.get("type", "")) == "panel" and str(hit.get("id", "")) == panel_id:
			top_panel_id = panel_id
			top_rest_screen = screen
			break
	var top_movement_ok := false
	if not top_panel_id.is_empty():
		editor._update_hover(top_rest_screen)
		await get_tree().create_timer(0.45).timeout
		var top_holder = editor.get_visual_result().get("panel_nodes", {}).get(top_panel_id, null)
		if top_holder is Node3D:
			var top_moved_screen := editor._camera.unproject_position(_runtime_holder_world_center(top_holder))
			top_movement_ok = top_moved_screen.distance_to(top_rest_screen) > 0.75
	_check(top_movement_ok, "Local explosion creates visible screen-space separation in orthographic top view.")
	if top_empty_screen.x >= 0.0:
		editor._update_hover(top_empty_screen)
	else:
		editor._on_viewport_mouse_exited()
	await get_tree().create_timer(0.55).timeout
	editor.set_camera_preset("hero")
	await get_tree().process_frame

	RosterStore.set_shipyard_view_prefs({}, true)
	var legacy_view_blueprint := BlueprintSerializer.create_empty_blueprint("kestrel_corvette", Catalog.shipbuilding)
	var legacy_view_record := RosterStore.create_design("kestrel_corvette", "Runtime View Legacy", legacy_view_blueprint)
	shipyard.open_design(str(legacy_view_record.get("id", "")))
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		not bool(editor.design.volumetric) and not editor.explode_enabled
		and absf(editor.explode_amount) < 0.001
		and not shipyard._explode_checkbox.button_pressed
		and absf(float(shipyard._explode_slider.value)) < 0.001,
		"Non-volumetric legacy designs default to closed opaque view with zero explosion."
	)

	shipyard._select_hull("bastion_frigate")
	await get_tree().process_frame
	await get_tree().process_frame
	var volumetric_default_explode := editor.explode_enabled
	shipyard._explode_checkbox.button_pressed = false
	await get_tree().process_frame
	var off_prefs := RosterStore.get_shipyard_view_prefs()
	var toggled_off_ok := (
		volumetric_default_explode and not editor.explode_enabled
		and not bool(off_prefs.get("explode_enabled", true))
		and bool(off_prefs.get("explode_enabled_user_set", false))
	)
	shipyard._explode_slider.value = 0.75
	await get_tree().process_frame
	var slider_prefs := RosterStore.get_shipyard_view_prefs()
	var slider_ok := (
		absf(editor.explode_amount - 0.75) < 0.001
		and absf(float(slider_prefs.get("explode", 0.0)) - 0.75) < 0.001
		and bool(slider_prefs.get("explode_user_set", false))
	)
	RosterStore.reload_all()
	var reloaded_prefs := RosterStore.get_shipyard_view_prefs()
	var persisted_ok := (
		not bool(reloaded_prefs.get("explode_enabled", true))
		and absf(float(reloaded_prefs.get("explode", 0.0)) - 0.75) < 0.001
		and bool(reloaded_prefs.get("explode_enabled_user_set", false))
		and bool(reloaded_prefs.get("explode_user_set", false))
	)
	shipyard._apply_view_preferences(true)
	var applied_ok: bool = (
		not editor.explode_enabled
		and absf(editor.explode_amount - 0.75) < 0.001
		and not shipyard._explode_checkbox.button_pressed
		and absf(float(shipyard._explode_slider.value) - 0.75) < 0.001
	)
	_check(toggled_off_ok and slider_ok and persisted_ok and applied_ok, "Explode toggle and travel slider persist across sessions through RosterStore session storage.")

	shipyard._explode_checkbox.button_pressed = true
	await get_tree().process_frame
	RosterStore.reload_all()
	shipyard._apply_view_preferences(true)
	_check(editor.explode_enabled and shipyard._explode_checkbox.button_pressed, "Persisted pointer explosion state restores across sessions.")
	RosterStore.set_shipyard_view_prefs({"xray": true, "xray_user_set": true, "explode": 0.5}, true)
	var migrated_prefs := RosterStore.get_shipyard_view_prefs()
	_check(
		bool(migrated_prefs.get("explode_enabled", false))
		and bool(migrated_prefs.get("explode_enabled_user_set", false))
		and absf(float(migrated_prefs.get("explode", 0.0)) - 0.5) < 0.001,
		"Legacy X-ray session preferences migrate to the pointer explosion setting."
	)
	RosterStore.set_shipyard_view_prefs({}, true)

func _run_picking_and_subsystem_runtime_checks(main) -> void:
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var editor: ShipyardEditor = shipyard._editor
	shipyard._select_hull("bastion_frigate")
	await get_tree().process_frame
	await get_tree().process_frame
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_port_overlay_enabled(false)
	editor.clear_selection()
	editor.set_explode_enabled(false)
	editor.set_explode_amount(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var empty_screen := _runtime_find_empty_screen(editor)
	_check(empty_screen.x >= 0.0, "Editor viewport exposes empty space for selection clearing checks.")
	if empty_screen.x >= 0.0:
		editor._update_hover(empty_screen)

	var resolved_modules: Array[Dictionary] = ModuleMountSystemScript.resolve_modules(
		editor._graph, Catalog.components, Catalog.shipbuilding
	)
	var resolved_by_id := {}
	for raw_entry in resolved_modules:
		if raw_entry is Dictionary:
			resolved_by_id[str((raw_entry as Dictionary).get("id", ""))] = raw_entry
	var module_nodes: Dictionary = editor.get_visual_result().get("module_nodes", {})
	var module_ids: Array[String] = []
	for raw_id in module_nodes.keys():
		module_ids.append(str(raw_id))
	module_ids.sort()

	# Closed mode shields enclosed modules; local pointer explosion exposes them.
	var interior_candidates: Array[Dictionary] = []
	for module_id in module_ids:
		var entry: Dictionary = resolved_by_id.get(module_id, {})
		if str(entry.get("exposure", "")) != "internal":
			continue
		var screen := _runtime_module_screen(editor, module_id)
		if not _runtime_screen_in_viewport(editor, screen):
			continue
		var closed_hit: Dictionary = editor.hit_test(screen)
		if closed_hit.is_empty() or (str(closed_hit.get("type", "")) == "module" and str(closed_hit.get("id", "")) == module_id):
			continue
		var probe: Dictionary = editor._rest_shell_probe(screen)
		if probe.is_empty():
			continue
		interior_candidates.append({
			"id": module_id,
			"screen": screen,
			"closed_hit": closed_hit,
			"panel_id": str(probe.get("panel_id", ""))
		})
	var interior_id := ""
	var interior_screen := Vector2(-1.0, -1.0)
	var interior_closed_hit := {}
	var interior_open_hit := {}
	var interior_panel_id := ""
	var pick_min_weight := clampf(float(editor._panel_pointer_config().get("pick_min_weight", 0.65)), 0.0, 1.0)
	editor.set_explode_amount(0.85)
	editor.set_explode_enabled(true)
	for candidate in interior_candidates:
		var candidate_id := str(candidate.get("id", ""))
		var candidate_screen: Vector2 = candidate.get("screen", Vector2(-1.0, -1.0))
		editor._update_hover(candidate_screen)
		await get_tree().create_timer(0.45).timeout
		var open_hit: Dictionary = editor.hit_test(candidate_screen)
		var panel_id := str(candidate.get("panel_id", ""))
		if str(open_hit.get("type", "")) == "module" and str(open_hit.get("id", "")) == candidate_id \
				and float(editor._panel_exposure_weights.get(panel_id, 0.0)) >= pick_min_weight:
			interior_id = candidate_id
			interior_screen = candidate_screen
			interior_closed_hit = candidate.get("closed_hit", {})
			interior_open_hit = open_hit
			interior_panel_id = panel_id
			break
	var closed_blocked_by_shell := false
	if not interior_closed_hit.is_empty():
		var closed_type := str(interior_closed_hit.get("type", ""))
		if closed_type == "panel":
			var closed_panel_nodes: Dictionary = editor.get_visual_result().get("panel_nodes", {})
			var closed_holder = closed_panel_nodes.get(str(interior_closed_hit.get("id", "")), null)
			closed_blocked_by_shell = closed_holder is Node3D and bool((closed_holder as Node3D).get_meta("shell", false))
		elif closed_type == "module":
			var closed_entry: Dictionary = resolved_by_id.get(str(interior_closed_hit.get("id", "")), {})
			var closed_exposure := str(closed_entry.get("exposure", ""))
			closed_blocked_by_shell = closed_exposure == "through_hull" or closed_exposure == "external"
	_check(
		not interior_id.is_empty() and closed_blocked_by_shell and not interior_panel_id.is_empty()
		and str(interior_open_hit.get("type", "")) == "module"
		and str(interior_open_hit.get("id", "")) == interior_id,
		"Closed mode shields enclosed components behind the shell while local explosion exposes the same module to picking."
	)
	if not interior_id.is_empty():
		editor._update_hover(interior_screen)
		_check(
			editor.get_hovered_subsystem().is_empty() or editor.hover_type == "module",
			"Interior module hover state stays consistent with the opened shell window."
		)
	editor.set_explode_enabled(false)
	editor.set_explode_amount(0.0)
	editor._update_hover(empty_screen)
	if not interior_id.is_empty():
		await get_tree().create_timer(0.65).timeout

	# Exposed surface modules remain directly pickable in closed mode at their protruding geometry.
	editor.set_explode_enabled(false)
	editor.set_explode_amount(0.0)
	editor._update_hover(empty_screen)
	var exposed_module_id := ""
	for module_id in module_ids:
		var entry: Dictionary = resolved_by_id.get(module_id, {})
		var exposure := str(entry.get("exposure", ""))
		if exposure != "through_hull" and exposure != "external":
			continue
		var origin: Vector3 = entry.get("origin", Vector3.ZERO)
		var normal: Vector3 = entry.get("normal", Vector3.UP)
		var dimensions: Vector3 = entry.get("dimensions", Vector3.ONE)
		var protrusion := float(entry.get("protrusion", -1.0))
		var factors: Array = [0.2, 0.3, 0.4, 0.5, 0.6, 0.75] if protrusion > 0.0 else [0.1, 0.2, 0.3, 0.4]
		for raw_factor in factors:
			var factor := float(raw_factor)
			var distance := protrusion * factor if protrusion > 0.0 else dimensions.length() * factor * 0.5
			var probe_world := origin + normal * distance
			var probe_screen := editor._camera.unproject_position(probe_world)
			if not _runtime_screen_in_viewport(editor, probe_screen):
				continue
			var hit: Dictionary = editor.hit_test(probe_screen)
			if str(hit.get("type", "")) == "module" and str(hit.get("id", "")) == module_id:
				exposed_module_id = module_id
				break
		if not exposed_module_id.is_empty():
			break
	_check(
		not exposed_module_id.is_empty(),
		"Closed mode directly picks exposed surface-mounted modules at their protruding geometry."
	)

	# Panel selection toggles off on a second click and clears on empty space.
	editor.clear_selection()
	editor._update_hover(empty_screen)
	var shell_panel_id := ""
	var shell_panel_screen := Vector2(-1.0, -1.0)
	var shell_panel_nodes: Dictionary = editor.get_visual_result().get("panel_nodes", {})
	var panel_ids: Array[String] = []
	for raw_pid in shell_panel_nodes.keys():
		panel_ids.append(str(raw_pid))
	panel_ids.sort()
	for panel_id in panel_ids:
		var panel_holder = shell_panel_nodes[panel_id]
		if not (panel_holder is Node3D) or not bool((panel_holder as Node3D).get_meta("shell", false)):
			continue
		var screen := editor._camera.unproject_position(_runtime_holder_world_center(panel_holder as Node3D))
		if not _runtime_screen_in_viewport(editor, screen):
			continue
		var hit: Dictionary = editor.hit_test(screen)
		if str(hit.get("type", "")) == "panel" and str(hit.get("id", "")) == panel_id:
			shell_panel_id = panel_id
			shell_panel_screen = screen
			break
	var panel_toggle_ok := not shell_panel_id.is_empty()
	if panel_toggle_ok:
		editor._handle_left_click(shell_panel_screen)
		var selected_once: bool = editor.selection_type == "panel" and editor.selection_id == shell_panel_id
		editor._handle_left_click(shell_panel_screen)
		var cleared_on_repeat := editor.selection_type.is_empty() and editor.selection_id.is_empty()
		editor._handle_left_click(shell_panel_screen)
		var selected_again: bool = editor.selection_type == "panel" and editor.selection_id == shell_panel_id
		editor._handle_left_click(empty_screen)
		var cleared_on_empty := editor.selection_type.is_empty() and editor.selection_id.is_empty()
		panel_toggle_ok = selected_once and cleared_on_repeat and selected_again and cleared_on_empty
	_check(panel_toggle_ok, "Selecting a shell panel then clicking it again (or clicking empty space) clears selection.")

	# Subsystem definitions and data-driven membership.
	var subsystem_data: Dictionary = Catalog.shipbuilding.get("subsystems", {})
	var subsystem_order_data: Array = subsystem_data.get("order", [])
	var subsystem_definitions: Dictionary = subsystem_data.get("definitions", {})
	var subsystem_order: Array[String] = editor.get_subsystem_order()
	var subsystem_order_ok := subsystem_order_data.size() == 5 and subsystem_order.size() == 5
	for index in range(mini(subsystem_order_data.size(), subsystem_order.size())):
		subsystem_order_ok = subsystem_order_ok and str(subsystem_order_data[index]) == subsystem_order[index]
	var subsystem_labels_ok := subsystem_order_ok
	for subsystem_id in subsystem_order:
		var definition: Dictionary = subsystem_definitions.get(subsystem_id, {})
		var expected_label := str(definition.get("label", ""))
		if expected_label.is_empty() or editor.get_subsystem_label(subsystem_id) != expected_label:
			subsystem_labels_ok = false
	var membership_ok := (
		editor.get_component_subsystem("plasma_drive") == "propulsion"
		and editor.get_component_subsystem("vector_thrusters") == "propulsion"
		and editor.get_component_subsystem("rail_cannon") == "weapons"
		and editor.get_component_subsystem("deflector_mk2") == "defense"
		and editor.get_component_subsystem("damage_control") == "defense"
		and editor.get_component_subsystem("sensor_array") == "command_sensors"
		and editor.get_component_subsystem("targeting_uplink") == "command_sensors"
		and editor.get_component_subsystem("fusion_core") == "habitation_utilities"
		and editor.get_component_subsystem("fuel_tank_medium") == "habitation_utilities"
		and editor.get_component_subsystem("capacitor_bank") == "habitation_utilities"
	)
	_check(subsystem_labels_ok and membership_ok, "Subsystem order, labels, and membership resolve from data-driven definitions.")

	# Hovering a module highlights its subsystem and dims unrelated modules.
	editor.set_explode_enabled(true)
	editor.set_explode_amount(0.85)
	editor.clear_selection()
	editor._update_hover(empty_screen)
	await get_tree().process_frame
	var hovered_module_id := ""
	var hovered_screen := Vector2(-1.0, -1.0)
	var hovered_subsystem := ""
	var open_candidate := {}
	for module_id in module_ids:
		var screen := _runtime_module_screen(editor, module_id)
		if not _runtime_screen_in_viewport(editor, screen):
			continue
		var candidate_subsystem := editor.get_module_subsystem(module_id)
		if candidate_subsystem.is_empty() or editor.get_modules_in_subsystem(candidate_subsystem).size() < 2:
			continue
		var hit: Dictionary = editor.hit_test(screen)
		if str(hit.get("type", "")) == "module" and str(hit.get("id", "")) == module_id:
			hovered_module_id = module_id
			hovered_subsystem = candidate_subsystem
			hovered_screen = screen
			open_candidate = {}
			break
		if open_candidate.is_empty() and not editor._rest_shell_probe(screen).is_empty():
			open_candidate = {
				"id": module_id,
				"screen": screen,
				"subsystem": candidate_subsystem
			}
	if hovered_module_id.is_empty() and not open_candidate.is_empty():
		var candidate_id := str(open_candidate.get("id", ""))
		var candidate_screen: Vector2 = open_candidate.get("screen", Vector2(-1.0, -1.0))
		editor._update_hover(candidate_screen)
		await get_tree().create_timer(0.45).timeout
		var open_hit: Dictionary = editor.hit_test(candidate_screen)
		if str(open_hit.get("type", "")) == "module" and str(open_hit.get("id", "")) == candidate_id:
			hovered_module_id = candidate_id
			hovered_subsystem = str(open_candidate.get("subsystem", ""))
			hovered_screen = candidate_screen
	if not hovered_module_id.is_empty():
		editor._update_hover(empty_screen)
	var subsystem_members: Array[String] = editor.get_modules_in_subsystem(hovered_subsystem)
	var before_nodes: Dictionary = editor.get_visual_result().get("module_nodes", {})
	var matched_probe_id := ""
	var dim_probe_id := ""
	for module_id in module_ids:
		if module_id == hovered_module_id:
			continue
		if subsystem_members.has(module_id) and matched_probe_id.is_empty():
			matched_probe_id = module_id
		if not subsystem_members.has(module_id) and dim_probe_id.is_empty():
			dim_probe_id = module_id
	var original_matched_color := _runtime_first_mesh_color(before_nodes.get(matched_probe_id, null))
	var original_dim_color := _runtime_first_mesh_color(before_nodes.get(dim_probe_id, null))
	var hover_blueprint_before := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var hover_panels_before := var_to_str(editor.design.panels)
	var hover_modules_before := var_to_str(editor.design.modules)
	var hover_nodes_before := var_to_str(editor.design.nodes)
	var hover_links_before := var_to_str(editor.design.links)
	var hover_stats_before := var_to_str(_runtime_scalar_stats(shipyard._stats))
	var hover_dirty_before: bool = bool(shipyard._dirty)
	var hover_revision_before := editor._command_stack.revision
	var hover_undo_before := editor._command_stack.undo_depth()
	var hover_redo_before := editor._command_stack.redo_depth()
	var hover_highlight_ok := not hovered_module_id.is_empty()
	var hover_kinds_ok := hover_highlight_ok
	var hover_colors_ok := hover_highlight_ok
	if hover_highlight_ok:
		editor._update_hover(hovered_screen)
		hover_highlight_ok = (
			editor.hover_type == "module"
			and editor.hover_id == hovered_module_id
			and editor.get_hovered_subsystem() == hovered_subsystem
			and editor.get_highlighted_subsystem() == hovered_subsystem
		)
		var highlight_color := PaletteData.color("ship.hover")
		var dim_color := PaletteData.color("ship.marker.muted")
		var after_nodes: Dictionary = editor.get_visual_result().get("module_nodes", {})
		for raw_mid in after_nodes.keys():
			var module_id := str(raw_mid)
			var expected_kind := "matched" if subsystem_members.has(module_id) else "dim"
			if editor.get_subsystem_highlight_kind(module_id) != expected_kind:
				hover_kinds_ok = false
			var mesh_color := _runtime_first_mesh_color(after_nodes[raw_mid])
			var expected_color := highlight_color if expected_kind == "matched" else dim_color
			if not mesh_color.is_equal_approx(expected_color):
				hover_colors_ok = false
	_check(
		hover_highlight_ok and hover_kinds_ok and hover_colors_ok,
		"Hovering a module highlights every module in that subsystem with the hover color and dims unrelated modules."
	)
	var hover_state_preserved := (
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == hover_blueprint_before
		and var_to_str(editor.design.panels) == hover_panels_before
		and var_to_str(editor.design.modules) == hover_modules_before
		and var_to_str(editor.design.nodes) == hover_nodes_before
		and var_to_str(editor.design.links) == hover_links_before
		and var_to_str(_runtime_scalar_stats(shipyard._stats)) == hover_stats_before
		and bool(shipyard._dirty) == hover_dirty_before
		and editor._command_stack.revision == hover_revision_before
		and editor._command_stack.undo_depth() == hover_undo_before
		and editor._command_stack.redo_depth() == hover_redo_before
	)
	_check(hover_state_preserved, "Subsystem hover highlighting is visual-only and never mutates the design, stats, dirty flag, or undo stack.")
	var hover_clear_ok := hover_highlight_ok
	if hover_highlight_ok:
		editor._update_hover(empty_screen)
		var cleared_nodes: Dictionary = editor.get_visual_result().get("module_nodes", {})
		hover_clear_ok = editor.get_hovered_subsystem().is_empty() and editor.get_highlighted_subsystem().is_empty()
		for raw_mid in cleared_nodes.keys():
			if not editor.get_subsystem_highlight_kind(str(raw_mid)).is_empty():
				hover_clear_ok = false
		if not _runtime_first_mesh_color(cleared_nodes.get(matched_probe_id, null)).is_equal_approx(original_matched_color):
			hover_clear_ok = false
		if not _runtime_first_mesh_color(cleared_nodes.get(dim_probe_id, null)).is_equal_approx(original_dim_color):
			hover_clear_ok = false
	_check(hover_clear_ok, "Ending subsystem hover restores original module materials and removes highlight metadata.")

	# Persistent subsystem label controls, tested against an editable fixture.
	var editable_record: Dictionary = RosterStore.create_design_from_model(editor.design, "Runtime Subsystem Controls Fixture")
	var editable_id := str(editable_record.get("id", ""))
	var control_labels_count_ok: bool = shipyard._subsystem_labels.size() == 5
	var control_labels_visible_ok := control_labels_count_ok
	var control_labels_text_ok := control_labels_count_ok
	var control_labels_passive_ok := control_labels_count_ok
	for raw_id in subsystem_order_data:
		var subsystem_id := str(raw_id)
		var label = shipyard._subsystem_labels.get(subsystem_id, null)
		if not (label is Label):
			control_labels_count_ok = false
			continue
		var label_control: Label = label
		var definition: Dictionary = subsystem_definitions.get(subsystem_id, {})
		var expected_text := str(definition.get("label", ""))
		if not label_control.is_visible_in_tree():
			control_labels_visible_ok = false
		if expected_text.is_empty() or label_control.text != expected_text:
			control_labels_text_ok = false
		if label_control.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			control_labels_passive_ok = false
		for contextual in [shipyard._girder_controls, shipyard._panel_controls, shipyard._module_controls, shipyard._selection_controls, shipyard._work_plane_controls]:
			if contextual is Node and (contextual as Node).is_ancestor_of(label_control):
				control_labels_passive_ok = false
		for raw_signal in label_control.get_signal_list():
			if raw_signal is Dictionary and str((raw_signal as Dictionary).get("name", "")) == "pressed":
				control_labels_passive_ok = false
	_check(
		control_labels_count_ok and control_labels_visible_ok and control_labels_text_ok and control_labels_passive_ok,
		"Shipyard exposes five persistent, data-driven subsystem labels outside contextual tool controls."
	)
	var controls_persistence_ok := not editable_id.is_empty()
	if controls_persistence_ok:
		shipyard.open_design(editable_id)
		await get_tree().process_frame
		await get_tree().process_frame
		var controls_blueprint_before := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
		var controls_revision_before := editor._command_stack.revision
		var controls_undo_before := editor._command_stack.undo_depth()
		var controls_dirty_before: bool = bool(shipyard._dirty)
		for raw_tool in [ShipyardEditor.TOOL_NODE, ShipyardEditor.TOOL_EDGE, ShipyardEditor.TOOL_PANEL, ShipyardEditor.TOOL_MODULE, ShipyardEditor.TOOL_LINK, ShipyardEditor.TOOL_DELETE, ShipyardEditor.TOOL_SELECT]:
			shipyard._on_tool_pressed(str(raw_tool))
			await get_tree().process_frame
			for raw_id in subsystem_order_data:
				var label = shipyard._subsystem_labels.get(str(raw_id), null)
				if not (label is Label) or not (label as Label).is_visible_in_tree():
					controls_persistence_ok = false
			if BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) != controls_blueprint_before \
					or editor._command_stack.revision != controls_revision_before \
					or editor._command_stack.undo_depth() != controls_undo_before \
					or bool(shipyard._dirty) != controls_dirty_before:
				controls_persistence_ok = false
		shipyard._on_tool_pressed(ShipyardEditor.TOOL_SELECT)
		await get_tree().process_frame
		if editor._command_stack.undo_depth() != controls_undo_before or editor._command_stack.revision != controls_revision_before:
			controls_persistence_ok = false
	_check(controls_persistence_ok, "Subsystem labels remain visible across tool and context changes without mutating the design or undo stack.")

func _runtime_holder_world_center(holder) -> Vector3:
	if not (holder is Node3D) or not is_instance_valid(holder):
		return Vector3.ZERO
	var minimum := Vector3(INF, INF, INF)
	var maximum := Vector3(-INF, -INF, -INF)
	var found := false
	var stack: Array[Node] = [holder as Node3D]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mesh_instance: MeshInstance3D = node
			if mesh_instance.mesh != null:
				var box: AABB = mesh_instance.global_transform * mesh_instance.mesh.get_aabb()
				minimum = minimum.min(box.position)
				maximum = maximum.max(box.end)
				found = true
		for child in node.get_children():
			stack.append(child)
	if not found:
		return (holder as Node3D).global_transform.origin
	return (minimum + maximum) * 0.5

func _runtime_screen_in_viewport(editor: ShipyardEditor, point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, editor._viewport.size).has_point(point)

func _runtime_module_screen(editor: ShipyardEditor, module_id: String) -> Vector2:
	var module_nodes: Dictionary = editor.get_visual_result().get("module_nodes", {})
	var holder = module_nodes.get(module_id, null)
	if not (holder is Node3D):
		return Vector2(-1.0, -1.0)
	return editor._camera.unproject_position(_runtime_holder_world_center(holder))

func _runtime_find_empty_screen(editor: ShipyardEditor) -> Vector2:
	var size: Vector2 = editor._viewport.size
	var margin := 4.0
	var step := 16.0
	var y := margin
	while y < size.y - margin:
		var x := margin
		while x < size.x - margin:
			var point := Vector2(x, y)
			if editor.hit_test(point).is_empty():
				return point
			x += step
		y += step
	return Vector2(-1.0, -1.0)

func _runtime_first_mesh_color(holder) -> Color:
	if not (holder is Node3D) or not is_instance_valid(holder):
		return Color(0.0, 0.0, 0.0, 0.0)
	for raw_child in (holder as Node3D).get_children():
		if raw_child is MeshInstance3D:
			var material = (raw_child as MeshInstance3D).material_override
			if material is StandardMaterial3D:
				return (material as StandardMaterial3D).albedo_color
		elif raw_child is Node3D:
			var nested := _runtime_first_mesh_color(raw_child)
			if nested.a > 0.0:
				return nested
	return Color(0.0, 0.0, 0.0, 0.0)

func _runtime_shell_panel_holders(result: Dictionary) -> Dictionary:
	var holders := {}
	var panel_nodes: Dictionary = result.get("panel_nodes", {})
	for raw_id in panel_nodes.keys():
		var holder = panel_nodes[raw_id]
		if holder is Node3D and bool((holder as Node3D).get_meta("shell", false)):
			holders[str(raw_id)] = holder
	return holders

func _runtime_panel_body(holder: Node3D) -> MeshInstance3D:
	if holder == null:
		return null
	for raw_child in holder.get_children():
		if raw_child is MeshInstance3D:
			return raw_child
	return null

func _runtime_panel_material(holder: Node3D) -> StandardMaterial3D:
	var body := _runtime_panel_body(holder)
	if body == null:
		return null
	return body.material_override as StandardMaterial3D

func _runtime_scalar_stats(stats: Dictionary) -> Dictionary:
	var keys := ["mass", "cost", "thrust", "delta_v", "armor", "node_count", "edge_count", "panel_count", "module_count", "usable_fuel", "power_generated", "crew_used"]
	var result := {}
	for key in keys:
		result[key] = stats.get(key, null)
	return result

func _runtime_panel_pick_centers(editor: ShipyardEditor) -> Dictionary:
	var centers := {}
	for raw_panel in editor._graph.panels:
		var panel: Dictionary = raw_panel
		centers[str(panel.get("id", ""))] = editor._panel_center(panel)
	return centers

func _run_test_loop_runtime_checks(main) -> void:
	get_tree().paused = false
	var original_enabled: bool = UiSfx.enabled
	var original_volume: float = UiSfx.master_volume_db
	var ui_bus_index := AudioServer.get_bus_index("UI")
	_check(ui_bus_index >= 0, "UiSfx autoload creates a dedicated UI audio bus.")
	var player_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Test Sortie Kestrel", {}, "stock_kestrel_corvette")
	var player_id := str(player_record.get("id", ""))
	var player_evaluation: Dictionary = RosterStore.get_design_evaluation(player_id)
	_check(
		not player_id.is_empty() and not RosterStore.is_stock_design(player_id)
		and bool(player_evaluation.get("validation", {}).get("valid", false)),
		"Test Sortie runtime fixture creates a saved, flight-ready editable design."
	)
	var enemy_id := "stock_bastion_frigate"
	var dummy_config: Dictionary = RosterStore.build_test_sortie_config(player_id, "dummy")
	await _run_test_sortie_routing_checks(main, player_id, enemy_id, dummy_config)
	await _run_stat_preview_runtime_checks(main)
	await _run_work_order_runtime_checks(main)
	await _run_drag_relocation_runtime_checks(main)
	await _run_tactile_feedback_runtime_checks(main)
	await _run_starter_template_runtime_checks(main, player_id)
	UiSfx.set_enabled(original_enabled)
	UiSfx.set_master_volume_db(original_volume)
	main._show_main_menu()
	await get_tree().process_frame
	get_tree().paused = false

func _run_test_sortie_routing_checks(main, player_id: String, enemy_id: String, dummy_config: Dictionary) -> void:
	get_tree().paused = false
	var player_name := "Runtime Test Sortie Kestrel"
	var enemy_name := str(RosterStore.get_design_record(enemy_id).get("name", enemy_id))
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	if shipyard != null and not player_id.is_empty():
		shipyard.open_design(player_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard_entry_ok: bool = (
		shipyard != null and shipyard._test_button != null
		and str(shipyard._test_button.text) == "TEST SORTIE" and not bool(shipyard._test_button.disabled)
		and str(shipyard._current_design_id) == player_id
	)
	_check(shipyard_entry_ok, "Shipyard exposes an enabled TEST SORTIE entry for a flight-ready design.")
	if shipyard_entry_ok:
		shipyard._test_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var picker = main._current_screen
	var shipyard_picker_ok: bool = (
		picker != null and picker.has_method("get_selected_matchup")
		and str(picker._selected_player_id) == player_id
		and str(main._test_sortie_back_target) == "shipyard"
	)
	_check(shipyard_picker_ok, "Shipyard TEST SORTIE opens the picker with the current design pre-selected.")
	if shipyard_picker_ok and picker.has_method("_on_back_pressed"):
		picker._on_back_pressed()
		await get_tree().process_frame
		await get_tree().process_frame
	var back_shipyard = main._current_screen
	_check(
		back_shipyard != null and back_shipyard.has_method("_on_test_sortie_pressed")
		and str(back_shipyard._current_design_id) == player_id
		and back_shipyard._design != null and str(back_shipyard._design.name) == player_name
		and back_shipyard._editor != null and not back_shipyard._editor.read_only,
		"Test Sortie picker Back returns to the shipyard with the tested design loaded."
	)

	main._show_library("menu")
	await get_tree().process_frame
	await get_tree().process_frame
	var library = main._current_screen
	var library_card = library._cards.get(player_id, null) if library != null and library.has_method("_on_compare_pressed") else null
	var library_card_ok: bool = library_card != null and library_card._test_sortie_button != null and str(library_card._test_sortie_button.text) == "TEST SORTIE"
	_check(library_card_ok, "Design library exposes a per-card TEST SORTIE action.")
	if library_card_ok:
		library_card._test_sortie_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	picker = main._current_screen
	var library_picker_ok: bool = (
		picker != null and picker.has_method("get_selected_matchup")
		and str(picker._selected_player_id) == player_id
		and str(main._test_sortie_back_target) == "library"
	)
	_check(library_picker_ok, "Library card TEST SORTIE opens the picker with that design pre-selected and routes Back to the library.")
	if library_picker_ok and picker.has_method("_on_back_pressed"):
		picker._on_back_pressed()
		await get_tree().process_frame
		await get_tree().process_frame
	_check(
		main._current_screen != null and main._current_screen.has_method("_on_compare_pressed")
		and not main._current_screen.has_method("get_selected_matchup"),
		"Test Sortie picker Back from the library returns to the design library."
	)

	main._show_main_menu()
	await get_tree().process_frame
	var menu = main._menu_screen
	_check(
		menu != null and menu.visible and menu._sound_check != null and menu._volume_slider != null,
		"Main menu exposes TEST SORTIE and build-sound settings."
	)
	menu._on_action_pressed("test_sortie")
	await get_tree().process_frame
	await get_tree().process_frame
	picker = main._current_screen
	var menu_picker_ok: bool = (
		picker != null and picker.has_method("get_selected_matchup")
		and str(main._test_sortie_back_target) == "menu"
		and not str(picker._selected_player_id).is_empty()
	)
	_check(menu_picker_ok, "Main menu TEST SORTIE opens the picker and auto-selects a valid design.")
	if picker != null and picker.has_method("_on_back_pressed"):
		picker._on_back_pressed()
		await get_tree().process_frame
		await get_tree().process_frame
	_check(main._current_screen == null and menu.visible, "Test Sortie picker Back returns to the main menu.")

	var enemy_options: Array[Dictionary] = RosterStore.get_test_sortie_enemy_options()
	var enemy_ids: Array[String] = []
	var stock_options_ok := true
	for raw_option in enemy_options:
		var option: Dictionary = raw_option
		var option_id := str(option.get("id", ""))
		enemy_ids.append(option_id)
		if option_id != "dummy" and (bool(option.get("is_dummy", true)) or bool(option.get("passive", true))):
			stock_options_ok = false
	_check(
		enemy_ids.has("stock_kestrel_corvette") and enemy_ids.has("stock_bastion_frigate")
		and enemy_ids.has("stock_leviathan_destroyer") and enemy_ids.has("stock_argus_carrier")
		and enemy_ids.has("stock_argus_siege") and enemy_ids.has("stock_pennant_carrier") and enemy_ids.has("dummy")
		and enemy_options.size() == 7 and stock_options_ok,
		"Test Sortie enemy list offers every stock design plus a passive Dummy Target."
	)
	var rejected_user_enemy: Dictionary = RosterStore.build_test_sortie_config(player_id, player_id)
	var stock_config: Dictionary = RosterStore.build_test_sortie_config(player_id, enemy_id)
	var stock_enemy_slots: Array = stock_config.get("enemy_slots", []) if stock_config.get("enemy_slots", []) is Array else []
	var stock_enemy_slot: Dictionary = stock_enemy_slots[0] if not stock_enemy_slots.is_empty() else {}
	_check(
		not bool(rejected_user_enemy.get("ok", true))
		and str(rejected_user_enemy.get("error", "")).contains("stock"),
		"Test Sortie rejects saved user designs as enemies and allows stock designs only."
	)
	_check(
		bool(stock_config.get("ok", false)) and int(stock_config.get("mode_size", 0)) == 1
		and bool(stock_config.get("test_sortie", false)) and not bool(stock_config.get("enemy_passive", true))
		and (stock_config.get("player_slots", []) as Array).size() == 1 and stock_enemy_slots.size() == 1
		and str(stock_enemy_slot.get("id", "")) == enemy_id,
		"Test Sortie config is a 1v1 entry point into the battle pipeline using a stock enemy."
	)
	var dummy_enemy_slots: Array = dummy_config.get("enemy_slots", []) if dummy_config.get("enemy_slots", []) is Array else []
	var dummy_enemy_slot: Dictionary = dummy_enemy_slots[0] if not dummy_enemy_slots.is_empty() else {}
	_check(
		bool(dummy_config.get("ok", false)) and int(dummy_config.get("mode_size", 0)) == 1
		and bool(dummy_config.get("enemy_passive", false))
		and dummy_enemy_slots.size() == 1 and str(dummy_enemy_slot.get("id", "")) == "dummy"
		and str(dummy_enemy_slot.get("name", "")) == "Dummy Target"
		and str(dummy_config.get("enemy_fleet_name", "")) == "Dummy Target",
		"Test Sortie Dummy Target config is a 1v1 passive opponent."
	)

	main._show_main_menu()
	await get_tree().process_frame
	main._menu_screen._on_action_pressed("test_sortie")
	await get_tree().process_frame
	await get_tree().process_frame
	picker = main._current_screen
	var picker_ready: bool = picker != null and picker.has_method("select_player_design") and picker.has_method("select_enemy")
	if picker_ready:
		picker_ready = bool(picker.select_player_design(player_id)) and bool(picker.select_enemy(enemy_id)) and not bool(picker._launch_button.disabled)
	_check(picker_ready, "Test Sortie picker enables Launch once a valid design and stock enemy are selected.")
	var launch_battle = null
	var launched_ok := false
	if picker_ready:
		picker._launch_button.pressed.emit()
		launch_battle = main._current_screen
		launched_ok = (
			launch_battle != null and launch_battle.has_method("advance_simulation")
			and bool(launch_battle._battle_config.get("test_sortie", false))
			and int(launch_battle._mode_size) == 1
			and launch_battle._player_ships.size() == 1 and launch_battle._enemy_ships.size() == 1
			and _ships_match_spawn_layout(launch_battle, RosterStore.get_test_sortie_spawn_layout(), 1)
			and launch_battle._player_slot_records.size() == 1 and launch_battle._enemy_slot_records.size() == 1
			and str((launch_battle._player_slot_records[0] as Dictionary).get("id", "")) == player_id
			and str((launch_battle._enemy_slot_records[0] as Dictionary).get("id", "")) == enemy_id
		)
		if launch_battle.has_method("advance_simulation") and not get_tree().paused:
			launch_battle._toggle_pause()
	await get_tree().process_frame
	await get_tree().process_frame
	var stock_battle_header_ok: bool = (
		launch_battle != null and launch_battle.has_method("advance_simulation")
		and str(launch_battle._mode_label.text) == "TEST SORTIE" and str(launch_battle._back_button.text) == "< TEST SORTIE"
		and launch_battle._enemy_ships.size() == 1 and launch_battle._enemy_ships[0].get_roe_stance() != "hold_fire"
		and launch_battle._enemy_ships[0].roe.can_fire()
	)
	_check(launched_ok, "Test Sortie launches the selected design against the selected enemy in the 1v1 spawn layout.")
	_check(stock_battle_header_ok, "Stock Test Sortie battles show the Test Sortie header and spawn an armed stock opponent.")
	var matchup := RosterStore.get_last_test_matchup()
	_check(
		str(matchup.get("player_design_id", "")) == player_id
		and str(matchup.get("enemy_design_id", "")) == enemy_id
		and not str(matchup.get("arena_id", "")).is_empty(),
		"Launching a Test Sortie persists the last matchup in the session store."
	)
	if launch_battle != null and launch_battle.has_method("advance_simulation") and is_instance_valid(launch_battle._back_button):
		launch_battle._back_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var battle_back_picker = main._current_screen
	var battle_back_ok: bool = (
		battle_back_picker != null and battle_back_picker.has_method("get_selected_matchup")
		and str(battle_back_picker._selected_player_id) == player_id
		and str(battle_back_picker._selected_enemy_id) == enemy_id
		and str(main._test_sortie_back_target) == "menu"
	)
	_check(battle_back_ok, "Test Sortie battle Back returns to the picker with the last matchup pre-selected.")
	if battle_back_picker != null and battle_back_picker.has_method("_on_back_pressed"):
		battle_back_picker._on_back_pressed()
		await get_tree().process_frame
		await get_tree().process_frame
	_check(main._current_screen == null and menu.visible, "Test Sortie picker Back from a menu-launched battle returns to the main menu.")

	main._show_main_menu()
	await get_tree().process_frame
	main._menu_screen._on_action_pressed("test_sortie")
	await get_tree().process_frame
	await get_tree().process_frame
	picker = main._current_screen
	var launch_ready := false
	if picker != null and picker.has_method("select_player_design") and picker.has_method("select_enemy"):
		launch_ready = bool(picker.select_player_design(player_id)) and bool(picker.select_enemy(enemy_id))
	var victory_battle = null
	var victory_ready := false
	if launch_ready:
		picker._launch_button.pressed.emit()
		victory_battle = main._current_screen
		if victory_battle != null and victory_battle.has_method("advance_simulation"):
			victory_ready = (
				bool(victory_battle._battle_config.get("test_sortie", false))
				and victory_battle._player_slot_records.size() == 1 and victory_battle._enemy_slot_records.size() == 1
				and str((victory_battle._player_slot_records[0] as Dictionary).get("id", "")) == player_id
				and str((victory_battle._enemy_slot_records[0] as Dictionary).get("id", "")) == enemy_id
			)
			if not get_tree().paused:
				victory_battle._toggle_pause()
	await get_tree().process_frame
	await get_tree().process_frame
	var victory_finished_ok := false
	var victory_summary_ok := false
	var victory_buttons_ok := false
	var victory_log_ok := false
	var victory_instance_id := -1
	if victory_ready:
		victory_instance_id = int(victory_battle.get_instance_id())
		victory_battle._enemy_ships[0].apply_damage(999999.0)
		for index in range(4):
			await get_tree().process_frame
		victory_finished_ok = (
			bool(victory_battle._finished) and bool(victory_battle._result_overlay.visible)
			and str(victory_battle._result_title.text) == "VICTORY"
		)
		var summary_text := str(victory_battle._result_summary.text)
		victory_summary_ok = summary_text.contains(player_name) and summary_text.contains(enemy_name) and summary_text.contains("Ships lost")
		var buttons: Dictionary = victory_battle._result_buttons
		victory_buttons_ok = (
			buttons.has("try_again") and buttons.has("edit_design") and buttons.has("battle_log") and buttons.has("menu")
			and not buttons.has("rematch") and not buttons.has("change_enemy")
			and str((buttons["try_again"] as Button).text) == "TRY AGAIN"
			and str((buttons["edit_design"] as Button).text) == "EDIT DESIGN"
			and str((buttons["menu"] as Button).text) == "RETURN TO MENU"
		)
		var battle_log_button: Button = buttons.get("battle_log", null)
		if battle_log_button != null:
			battle_log_button.pressed.emit()
			await get_tree().process_frame
			victory_log_ok = bool(victory_battle._result_log_scroll.visible) and battle_log_button.text == "HIDE LOG"
			battle_log_button.pressed.emit()
			await get_tree().process_frame
			victory_log_ok = victory_log_ok and not bool(victory_battle._result_log_scroll.visible) and battle_log_button.text == "BATTLE LOG"
	_check(victory_finished_ok, "Destroying the stock enemy ends the Test Sortie in a Victory result screen.")
	_check(victory_summary_ok, "Test Sortie result summary names the tested design, enemy design, and ships lost.")
	_check(victory_buttons_ok, "Test Sortie Victory overlay offers Try Again, Edit Design, Battle Log, and Return to Menu without fleet rematch actions.")
	_check(victory_log_ok, "Test Sortie result overlay reuses the existing Battle Log toggle.")

	var retry_battle = null
	var retry_immediate_ok := false
	if victory_ready:
		var try_again_button: Button = victory_battle._result_buttons.get("try_again", null)
		if try_again_button != null:
			try_again_button.pressed.emit()
			retry_battle = main._current_screen
			retry_immediate_ok = (
				retry_battle != null and retry_battle.has_method("advance_simulation")
				and int(retry_battle.get_instance_id()) != victory_instance_id
				and bool(retry_battle._battle_config.get("test_sortie", false))
				and int(retry_battle._mode_size) == 1
				and retry_battle._player_ships.size() == 1 and retry_battle._enemy_ships.size() == 1
				and retry_battle._player_slot_records.size() == 1 and retry_battle._enemy_slot_records.size() == 1
				and str((retry_battle._player_slot_records[0] as Dictionary).get("id", "")) == player_id
				and str((retry_battle._enemy_slot_records[0] as Dictionary).get("id", "")) == enemy_id
				and _ships_match_spawn_layout(retry_battle, RosterStore.get_test_sortie_spawn_layout(), 1)
			)
			if retry_battle.has_method("advance_simulation") and not get_tree().paused:
				retry_battle._toggle_pause()
	await get_tree().process_frame
	await get_tree().process_frame
	var retry_ready: bool = retry_battle != null and retry_battle.has_method("advance_simulation")
	if retry_ready:
		retry_ready = retry_immediate_ok and not bool(retry_battle._finished)
	_check(retry_ready, "TRY AGAIN relaunches the identical Test Sortie matchup in a fresh battle with one click.")
	var retry_victory_ok := false
	if retry_battle != null and retry_battle.has_method("advance_simulation") and not bool(retry_battle._finished):
		retry_battle._enemy_ships[0].apply_damage(999999.0)
		for index in range(4):
			await get_tree().process_frame
		retry_victory_ok = bool(retry_battle._finished) and str(retry_battle._result_title.text) == "VICTORY"
		var edit_button: Button = retry_battle._result_buttons.get("edit_design", null)
		if edit_button != null:
			edit_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var edit_screen = main._current_screen
	var edit_loaded_ok: bool = (
		edit_screen != null and edit_screen.has_method("_on_test_sortie_pressed")
		and not edit_screen.has_method("advance_simulation")
		and str(edit_screen._current_design_id) == player_id
		and edit_screen._design != null and str(edit_screen._design.name) == player_name
		and edit_screen._editor != null and not edit_screen._editor.read_only
	)
	_check(retry_victory_ok, "The relaunched Test Sortie can be finished again and reaches the result overlay.")
	_check(edit_loaded_ok, "EDIT DESIGN returns directly to the shipyard with the tested design loaded and editable.")

	dummy_config = RosterStore.build_test_sortie_config(player_id, "dummy")
	main._show_battle_config(dummy_config)
	var dummy_battle = main._current_screen
	var dummy_ready: bool = dummy_battle != null and dummy_battle.has_method("advance_simulation")
	if dummy_ready and not get_tree().paused:
		dummy_battle._toggle_pause()
	await get_tree().process_frame
	await get_tree().process_frame
	var dummy_spawn_ok := false
	var dummy_hold_fire_ok := false
	var dummy_defeat_ok := false
	if dummy_ready:
		dummy_spawn_ok = (
			bool(dummy_battle._battle_config.get("test_sortie", false))
			and bool(dummy_battle._battle_config.get("enemy_passive", false))
			and str(dummy_battle._enemy_fleet_name) == "Dummy Target"
			and dummy_battle._enemy_slot_records.size() == 1 and dummy_battle._player_slot_records.size() == 1
			and str((dummy_battle._enemy_slot_records[0] as Dictionary).get("id", "")) == "dummy"
			and dummy_battle._player_ships.size() == 1 and dummy_battle._enemy_ships.size() == 1
			and dummy_battle._enemy_ships[0].get_roe_stance() == "hold_fire"
			and not dummy_battle._enemy_ships[0].roe.can_fire()
		)
		var dummy_player: ShipController = dummy_battle._player_ships[0]
		var dummy_enemy: ShipController = dummy_battle._enemy_ships[0]
		_stage_ship(dummy_player, Vector3.ZERO, 0.0)
		dummy_player.max_speed = 0.0
		dummy_player.sensor_range = 120.0
		dummy_player.set_roe_stance("aggressive")
		_park_ship(dummy_enemy, Vector3(24.0, 0.0, 0.0), PI)
		dummy_enemy.sensor_range = 120.0
		dummy_battle.advance_simulation(2.0)
		var dummy_shots := 0
		for mount in dummy_enemy.mount_components:
			dummy_shots += mount.total_shots
		dummy_hold_fire_ok = dummy_shots == 0 and bool(dummy_enemy.alive) and not dummy_enemy.roe.can_fire()
		if bool(dummy_enemy.alive) and bool(dummy_player.alive):
			dummy_player.apply_damage(999999.0)
			for index in range(4):
				await get_tree().process_frame
			dummy_defeat_ok = (
				bool(dummy_battle._finished) and bool(dummy_battle._result_overlay.visible)
				and str(dummy_battle._result_title.text) == "DEFEAT"
				and str(dummy_battle._result_summary.text).contains("Dummy Target")
				and str(dummy_battle._result_summary.text).contains(player_name)
			)
	_check(dummy_spawn_ok, "Dummy Target Test Sortie spawns a passive one-ship opponent with Hold Fire ROE.")
	_check(dummy_hold_fire_ok, "Dummy Target holds fire during simulated DPS testing.")
	_check(dummy_defeat_ok, "Destroying the player ship ends a Test Sortie in a Defeat result screen naming both designs.")
	if dummy_ready and dummy_battle._result_buttons.has("menu"):
		(dummy_battle._result_buttons["menu"] as Button).pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._current_screen == null and bool(main._menu_screen.visible) and not get_tree().paused, "Test Sortie Return to Menu closes the battle and restores the main menu.")
	main._menu_screen.refresh_summary()
	var session_text := str(main._menu_screen._session_label.text)
	_check(
		session_text.contains("Last test:") and session_text.contains(player_name) and session_text.contains("Dummy Target"),
		"Main menu summarizes the last tested matchup after returning from a Test Sortie."
	)

func _run_stat_preview_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var preview_blueprint: Dictionary = BlueprintSerializer.create_empty_blueprint("bastion_frigate", Catalog.shipbuilding)
	var preview_record: Dictionary = RosterStore.create_design("bastion_frigate", "Runtime Preview Fixture", preview_blueprint)
	var preview_id := str(preview_record.get("id", ""))
	if shipyard != null and not preview_id.is_empty():
		shipyard.open_design(preview_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var editor: ShipyardEditor = shipyard._editor if shipyard != null else null
	_check(
		not preview_id.is_empty() and editor != null and not editor.read_only
		and shipyard._change_preview_panel != null and not bool(shipyard._change_preview_panel.visible)
		and shipyard._change_preview_rows.is_empty(),
		"Shipyard builds a hidden unified Change Preview card for an editable design."
	)
	var blueprint_before := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) if editor != null else ""
	var revision_before := editor._command_stack.revision if editor != null else -1
	var undo_before := editor._command_stack.undo_depth() if editor != null else -1
	var mass_before := float(shipyard._stats.get("mass", 0.0)) if shipyard != null else 0.0
	var dirty_before: bool = bool(shipyard._dirty) if shipyard != null else false
	if shipyard != null and editor != null:
		shipyard._on_tray_part_pressed("module", "pulse_laser")
		editor.preview_at_world_position(Vector3.ZERO, {"type": "node", "id": "core"})
	await get_tree().process_frame
	var candidate = shipyard._active_placement_candidate if shipyard != null else null
	var candidate_valid: bool = candidate != null and bool(candidate.valid)
	var preview_options := {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	}
	var expected_preview: Dictionary = StatChangePreviewScript.compute(shipyard._design, candidate, preview_options) if candidate_valid and shipyard != null else {}
	var rows: Dictionary = shipyard._change_preview_rows if shipyard != null else {}
	var weapon_rows_ok: bool = bool(expected_preview.get("ok", false)) and shipyard != null and bool(shipyard._change_preview_panel.visible)
	for raw_key in ["mass", "cost", "power_balance", "delta_v", "weapon_dps", "crew_used"]:
		var info: Dictionary = rows.get(str(raw_key), {})
		var row: HBoxContainer = info.get("row", null)
		var value: Label = info.get("value", null)
		if row == null or value == null or not bool(row.visible) or str(value.text).is_empty():
			weapon_rows_ok = false
	var gauge_rows_ok: bool = true
	for raw_key in ["max_stress_ratio", "overstressed_edges", "balance_offset", "torque_magnitude", "clearance_errors", "clearance_warnings"]:
		var info: Dictionary = rows.get(str(raw_key), {})
		var gauge = info.get("gauge", null)
		if not (gauge is ProgressBar) or bool((gauge as ProgressBar).has_theme_stylebox_override("fill")) or bool((gauge as ProgressBar).has_theme_stylebox_override("background")):
			gauge_rows_ok = false
		elif not str((gauge as ProgressBar).theme_type_variation).begins_with("Gauge"):
			gauge_rows_ok = false
	_check(candidate_valid and weapon_rows_ok and gauge_rows_ok, "Hovering a valid weapon placement candidate shows all three Change Preview sections with performance rows and theme-variation gauges.")
	var expected_by_key: Dictionary = {}
	for raw_entry in expected_preview.get("rows", []):
		if raw_entry is Dictionary:
			expected_by_key[str((raw_entry as Dictionary).get("key", ""))] = raw_entry
	var mass_entry: Dictionary = expected_by_key.get("mass", {})
	var dps_entry: Dictionary = expected_by_key.get("weapon_dps", {})
	var mass_info: Dictionary = rows.get("mass", {})
	var dps_info: Dictionary = rows.get("weapon_dps", {})
	var mass_value: Label = mass_info.get("value", null)
	var dps_value: Label = dps_info.get("value", null)
	var text_colors_ok := false
	if mass_value != null and dps_value != null:
		var after_stats: Dictionary = expected_preview.get("after_stats", {}) if expected_preview.get("after_stats", {}) is Dictionary else {}
		var before_stats: Dictionary = expected_preview.get("before_stats", {}) if expected_preview.get("before_stats", {}) is Dictionary else {}
		text_colors_ok = (
			str(mass_value.text) == str(mass_entry.get("display_text", ""))
			and str(mass_value.text).contains("\u2192") and str(mass_value.text).contains("(+")
			and str(dps_value.text) == str(dps_entry.get("display_text", ""))
			and is_zero_approx(float(dps_entry.get("delta", 0.0)))
			and float(after_stats.get("installed_weapon_dps", 0.0)) > float(before_stats.get("installed_weapon_dps", 0.0))
			and mass_value.theme_type_variation == &"StatusDangerLabel"
			and mass_value.get_theme_color("font_color").is_equal_approx(UiKit.COL_DANGER)
			and dps_value.get_theme_color("font_color").is_equal_approx(UiKit.COL_MUTED)
		)
	_check(
		text_colors_ok
		and is_equal_approx(float(mass_entry.get("delta", 0.0)), float(mass_entry.get("after_value", 0.0)) - float(mass_entry.get("before_value", 0.0))),
		"Change Preview keeps mass online-delta formatting and shows zero online DPS for an unrouted weapon while installed DPS rises."
	)
	var blueprint_after_preview := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) if editor != null else ""
	_check(
		editor != null and blueprint_after_preview == blueprint_before
		and editor._command_stack.revision == revision_before
		and editor._command_stack.undo_depth() == undo_before
		and shipyard != null and bool(shipyard._dirty) == dirty_before,
		"Placement preview is read-only and leaves the blueprint, undo stack, and dirty state unchanged."
	)
	if shipyard != null and editor != null:
		shipyard._on_tray_part_pressed("module", "fusion_core")
		editor.preview_at_world_position(Vector3.ZERO, {"type": "node", "id": "core"})
	await get_tree().process_frame
	var reactor_candidate = shipyard._active_placement_candidate if shipyard != null else null
	rows = shipyard._change_preview_rows if shipyard != null else {}
	_check(
		reactor_candidate != null and bool(reactor_candidate.valid)
		and shipyard != null and bool(shipyard._change_preview_panel.visible)
		and not rows.has("weapon_dps"),
		"Non-weapon Change Previews omit the weapon DPS row."
	)
	if shipyard != null and editor != null:
		shipyard._on_tool_pressed(ShipyardEditor.TOOL_NODE)
		editor.preview_at_world_position(Vector3.ZERO, {})
	await get_tree().process_frame
	var invalid_candidate = editor._placement_candidate if editor != null else null
	var invalid_preview_ok: bool = (
		invalid_candidate != null and not bool(invalid_candidate.valid)
		and shipyard != null and not bool(shipyard._change_preview_panel.visible)
		and shipyard._placement_feedback_label != null
		and not str(shipyard._placement_feedback_label.text).strip_edges().is_empty()
	)
	_check(invalid_preview_ok, "Rejected placement candidates hide the Change Preview card and surface the rejection message.")
	var blueprint_before_reject := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) if editor != null else ""
	UiSfx.reset_telemetry()
	var rejected_result = editor.commit_placement_candidate(invalid_candidate) if editor != null and invalid_candidate != null else null
	var deny_events := int(UiSfx.get_event_counts().get("deny", 0))
	var blueprint_after_reject := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) if editor != null else ""
	_check(
		rejected_result != null and not bool(rejected_result.ok)
		and deny_events == 1 and blueprint_after_reject == blueprint_before_reject,
		"Committing a rejected placement plays the deny sound and leaves the blueprint unchanged."
	)
	UiSfx.reset_telemetry()
	var commit_result = null
	if shipyard != null and editor != null:
		shipyard._on_tray_part_pressed("module", "pulse_laser")
		editor.preview_at_world_position(Vector3.ZERO, {"type": "node", "id": "core"})
		await get_tree().process_frame
		var commit_candidate = shipyard._active_placement_candidate
		if commit_candidate != null:
			commit_result = editor.commit_placement_candidate(commit_candidate)
	await get_tree().process_frame
	var commit_ok: bool = commit_result != null and bool(commit_result.ok)
	var committed_module_id := ""
	if commit_result != null:
		committed_module_id = str(commit_result.operation.get("module_id", ""))
		if committed_module_id.is_empty() and not commit_result.changed_ids.is_empty():
			committed_module_id = str(commit_result.changed_ids[commit_result.changed_ids.size() - 1])
	var hidden_ok: bool = shipyard != null and not bool(shipyard._change_preview_panel.visible)
	var commit_flash_ids: Array[String] = editor.get_last_flash_ids() if editor != null else []
	_check(
		commit_ok and hidden_ok
		and editor != null and float(shipyard._stats.get("mass", 0.0)) > mass_before
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) != blueprint_before
		and editor.get_active_flash_count() > 0 and commit_flash_ids.has(committed_module_id)
		and int(UiSfx.get_event_counts().get("place_medium", 0)) == 1,
		"Committing the previewed placement clears the Change Preview card, updates the baseline, and flashes and sounds the placed part."
	)

func _run_work_order_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	if shipyard == null or shipyard._editor == null:
		_check(false, "Work-order runtime checks open the shipyard.")
		return
	var stock_record: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var fixture_blueprint: Dictionary = (stock_record.get("blueprint", {}) as Dictionary).duplicate(true)
	var fixture_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Work Order Fixture", fixture_blueprint)
	var fixture_id := str(fixture_record.get("id", ""))
	if fixture_id.is_empty():
		_check(false, "Work-order runtime fixture creates an editable design.")
		return
	shipyard.open_design(fixture_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var editor: ShipyardEditor = shipyard._editor
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	await get_tree().process_frame
	await get_tree().process_frame
	var report_before: Dictionary = editor.get_audit_report()
	var order_set: Dictionary = InteriorWorkOrdersScript.build(report_before, RosterStore.get_acknowledged_findings(fixture_id), Catalog.shipbuilding, Catalog.components)
	_check(
		bool(order_set.get("rule_table_present", false))
		and (order_set.get("unmapped_rules", []) as Array).is_empty()
		and int(order_set.get("open_count", 0)) > 0,
		"Work-order runtime fixture maps every audit finding through the data-driven rule table."
	)
	# Before-state cache and preview purity.
	var cache_start: Dictionary = editor.get_preview_cache_stats()
	var first_state: Dictionary = editor.get_before_state()
	var cache_after_first: Dictionary = editor.get_preview_cache_stats()
	var second_state: Dictionary = editor.get_before_state()
	var cache_after_second: Dictionary = editor.get_preview_cache_stats()
	_check(
		not first_state.get("stats", {}).is_empty()
		and not second_state.get("stats", {}).is_empty()
		and int(cache_after_first.get("before_builds", 0)) - int(cache_start.get("before_builds", 0)) <= 1
		and int(cache_after_second.get("before_builds", 0)) == int(cache_after_first.get("before_builds", 0))
		and int(cache_after_second.get("before_hits", 0)) == int(cache_after_first.get("before_hits", 0)) + 1
		and int(cache_after_second.get("revision", -1)) == editor.get_document_revision(),
		"Compiled before-state is cached per graph revision and reused across hover previews."
	)
	var fix_order: Dictionary = {}
	var fix_preview: Dictionary = {}
	for raw_order in order_set.get("open", []):
		if not (raw_order is Dictionary):
			continue
		var order: Dictionary = raw_order
		var preview: Dictionary = editor.get_work_order_preview(order)
		if bool(preview.get("ok", false)) and not bool(preview.get("guided", false)) and not bool(preview.get("no_change", false)):
			fix_order = order
			fix_preview = preview
			break
	var blueprint_before_preview := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var revision_before_preview := editor.get_document_revision()
	var undo_before_preview := editor._command_stack.undo_depth()
	var dirty_before_preview: bool = bool(shipyard._dirty)
	if not fix_order.is_empty():
		var repeat_preview: Dictionary = editor.get_work_order_preview(fix_order)
		var cache_after_repeat: Dictionary = editor.get_preview_cache_stats()
		var preview_ok_again: bool = bool(repeat_preview.get("ok", false))
		_check(
			bool(fix_preview.get("ok", false))
			and preview_ok_again
			and int(cache_after_repeat.get("work_order_entries", 0)) == int(cache_after_second.get("work_order_entries", -1))
			and int(cache_after_repeat.get("before_builds", 0)) == int(cache_after_second.get("before_builds", 0))
			and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == blueprint_before_preview
			and editor.get_document_revision() == revision_before_preview
			and editor._command_stack.undo_depth() == undo_before_preview
			and bool(shipyard._dirty) == dirty_before_preview
			and not (fix_preview.get("preview", {}) as Dictionary).is_empty(),
			"Work-order per-fix preview is read-only, cached per revision, and leaves blueprint, revision, undo stack, and dirty state untouched."
		)
	# Apply -> audit re-runs -> Undo restores.
	if not fix_order.is_empty():
		var fix_key := str(fix_order.get("key", ""))
		var fix_id := str(fix_order.get("finding_id", ""))
		var apply_result: Dictionary = editor.apply_work_order_fix(fix_order)
		await get_tree().process_frame
		var report_after: Dictionary = editor.get_audit_report()
		var keys_after: Array = InteriorWorkOrdersScript.active_keys(report_after, Catalog.shipbuilding)
		var finding_after_present := false
		for raw_finding in report_after.get("findings", []):
			if raw_finding is Dictionary and str((raw_finding as Dictionary).get("id", "")) == fix_id:
				finding_after_present = true
		var revision_after_apply: int = editor.get_document_revision()
		var cache_after_apply: Dictionary = editor.get_preview_cache_stats()
		_check(
			bool(apply_result.get("ok", false))
			and revision_after_apply > revision_before_preview
			and not keys_after.has(fix_key)
			and not finding_after_present
			and str(editor.get_undo_label()).to_lower().contains("work order")
			and int(cache_after_apply.get("revision", -1)) == revision_after_apply,
			"Applying a work order executes one undoable step, re-runs the audit, and invalidates the revision cache."
		)
		var state_after_apply: Dictionary = editor.get_before_state()
		var cache_after_rebuild: Dictionary = editor.get_preview_cache_stats()
		_check(
			int(cache_after_apply.get("revision", -1)) == revision_after_revision_check(editor)
			and int(cache_after_apply.get("before_builds", 0)) >= int(cache_after_second.get("before_builds", 0))
			and int(cache_after_rebuild.get("before_builds", 0)) > int(cache_after_second.get("before_builds", 0))
			and int(cache_after_rebuild.get("before_builds", 0)) <= int(cache_after_apply.get("before_builds", 0)) + 1
			and int(cache_after_rebuild.get("revision", -1)) == revision_after_revision_check(editor)
			and not state_after_apply.get("stats", {}).is_empty(),
			"Before-state cache rebuilds only after the committed work-order edit changes the revision."
		)
		editor.undo()
		await get_tree().process_frame
		var report_undone: Dictionary = editor.get_audit_report()
		var keys_undone: Array = InteriorWorkOrdersScript.active_keys(report_undone, Catalog.shipbuilding)
		_check(
			BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == blueprint_before_preview
			and keys_undone.has(fix_key),
			"Undo restores the blueprint and brings the resolved finding back on re-audit."
		)
	# Acknowledgment persistence / restore / stale keys.
	var ack_order: Dictionary = (order_set.get("open", []) as Array)[0] if not (order_set.get("open", []) as Array).is_empty() else {}
	var ack_key := str(ack_order.get("key", ""))
	var ack_ok: bool = not ack_key.is_empty() and RosterStore.acknowledge_finding(fixture_id, ack_key)
	var stored_after_ack: Array = RosterStore.get_acknowledged_findings(fixture_id)
	RosterStore.reload_all()
	var stored_after_reload: Array = RosterStore.get_acknowledged_findings(fixture_id)
	var eval_orders_after_reload: Dictionary = RosterStore.get_design_work_orders(fixture_id)
	var acknowledged_keys_after: Array[String] = []
	for raw_ack_order in eval_orders_after_reload.get("acknowledged", []):
		if raw_ack_order is Dictionary:
			acknowledged_keys_after.append(str((raw_ack_order as Dictionary).get("key", "")))
	var open_keys_after: Array[String] = []
	for raw_open_order in eval_orders_after_reload.get("open", []):
		if raw_open_order is Dictionary:
			open_keys_after.append(str((raw_open_order as Dictionary).get("key", "")))
	_check(
		ack_ok and stored_after_ack.has(ack_key) and stored_after_reload.has(ack_key)
		and acknowledged_keys_after.has(ack_key) and not open_keys_after.has(ack_key),
		"Acknowledgments persist through save/load round-trip and move the work order to the acknowledged group."
	)
	var stale_report: Dictionary = InteriorWorkOrdersScript.build_for_source(
		{"version": BlueprintSerializer.CURRENT_VERSION, "hull_class": "kestrel_corvette", "grid_unit": 0.5, "nodes": [], "edges": [], "panels": [], "modules": [], "links": [], "fatigue": {}},
		[ack_key, "blocked_link:removed_part"],
		Catalog.components,
		Catalog.shipbuilding
	)
	_check(
		int(stale_report.get("acknowledged_count", -1)) == 0
		and int(stale_report.get("open_count", -1)) == 0,
		"Stale acknowledgment keys whose parts were removed never resurrect or hide a work order."
	)
	var restore_ok: bool = RosterStore.restore_acknowledged_finding(fixture_id, ack_key)
	RosterStore.reload_all()
	var restored_orders: Dictionary = RosterStore.get_design_work_orders(fixture_id)
	var restored_open_keys: Array[String] = []
	for raw_open_order in restored_orders.get("open", []):
		if raw_open_order is Dictionary:
			restored_open_keys.append(str((raw_open_order as Dictionary).get("key", "")))
	_check(
		restore_ok and not RosterStore.get_acknowledged_findings(fixture_id).has(ack_key)
		and restored_open_keys.has(ack_key),
		"Restoring an acknowledged work order returns it to the open queue."
	)
	# Fleet / deploy summary acknowledged-vs-open.
	var fleet: Dictionary = RosterStore.create_fleet("Runtime Work Order Fleet", 2)
	var fleet_id := str(fleet.get("id", ""))
	RosterStore.update_fleet_record(fleet_id, {"name": "Runtime Work Order Fleet", "slots": [fixture_id, fixture_id]})
	var validation_open: Dictionary = RosterStore.validate_fleet(fleet_id)
	var summary_open: Dictionary = RosterStore.get_fleet_summary(fleet_id)
	var open_warning_found := false
	for raw_warning in validation_open.get("warnings", []):
		if str(raw_warning).contains("interior work order"):
			open_warning_found = true
	var fixture_orders_open: int = int(RosterStore.get_design_work_orders(fixture_id).get("open_count", 0))
	var fleet_ack_all := true
	for raw_open_order in RosterStore.get_design_work_orders(fixture_id).get("open", []):
		if raw_open_order is Dictionary and not RosterStore.acknowledge_finding(fixture_id, str((raw_open_order as Dictionary).get("key", ""))):
			fleet_ack_all = false
	var validation_acked: Dictionary = RosterStore.validate_fleet(fleet_id)
	var summary_acked: Dictionary = RosterStore.get_fleet_summary(fleet_id)
	var interior_warning_after := false
	for raw_warning in validation_acked.get("warnings", []):
		if str(raw_warning).contains("interior work order"):
			interior_warning_after = true
	var fixture_ack_count: int = int(RosterStore.get_design_work_orders(fixture_id).get("acknowledged_count", 0))
	_check(
		open_warning_found
		and int(summary_open.get("interior_open_count", 0)) > 0
		and int(summary_open.get("interior_acknowledged_count", -1)) == 0
		and int(summary_acked.get("interior_open_count", -1)) == 0
		and int(summary_acked.get("interior_acknowledged_count", 0)) == fixture_ack_count * 2
		and fixture_ack_count >= fixture_orders_open
		and not interior_warning_after
		and bool(validation_acked.get("valid", false))
		and fleet_ack_all,
		"Fleet summaries surface open interior work orders as warnings and acknowledged ones as acknowledged, not open."
	)
	main._show_fleet_roster(fleet_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var roster_screen = main._current_screen
	var roster_summary_text := ""
	if roster_screen != null and roster_screen.get("_validation_box") != null:
		for child in roster_screen._validation_box.get_children():
			if child is Label:
				roster_summary_text += str((child as Label).text) + "\n"
	main._show_deploy(fleet_id, true, false)
	await get_tree().process_frame
	await get_tree().process_frame
	var deploy_screen = main._current_screen
	var deploy_summary_text := ""
	if deploy_screen != null and deploy_screen.get("_player_summary_box") != null:
		for child in deploy_screen._player_summary_box.get_children():
			if child is Label:
				deploy_summary_text += str((child as Label).text) + "\n"
	_check(
		roster_summary_text.contains("Interior work orders") and roster_summary_text.contains("acknowledged")
		and deploy_summary_text.contains("Interior work orders") and deploy_summary_text.contains("acknowledged"),
		"Fleet roster and Deploy summaries display acknowledged interior work orders as acknowledged, not open."
	)

func revision_after_revision_check(editor: ShipyardEditor) -> int:
	return editor.get_document_revision()


func _run_drag_relocation_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	if shipyard == null or shipyard._editor == null:
		_check(false, "Drag relocation runtime checks open the shipyard.")
		return
	var stock_record: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var fixture_blueprint: Dictionary = (stock_record.get("blueprint", {}) as Dictionary).duplicate(true)
	var fixture_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Drag Fixture", fixture_blueprint)
	var fixture_id := str(fixture_record.get("id", ""))
	if fixture_id.is_empty():
		_check(false, "Drag relocation runtime fixture creates an editable design.")
		return
	shipyard.open_design(fixture_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var editor: ShipyardEditor = shipyard._editor
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	await get_tree().process_frame
	await get_tree().process_frame
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	await get_tree().process_frame
	var setup: Dictionary = _rt_drag_setup(editor)
	if setup.is_empty():
		_check(false, "Drag relocation fixture exposes an internal module and valid target port.")
		return
	var module_id := str(setup.get("module_id", ""))
	var target_id := str(setup.get("target_id", ""))
	var port_screen: Vector2 = _rt_port_screen(editor, target_id)
	var mod_screen: Vector2 = setup.get("module_screen", Vector2.ZERO)
	var empty_screen: Vector2 = _rt_drag_empty_screen(editor)
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	await get_tree().process_frame
	await get_tree().process_frame
	var pre_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var pre_rev := editor.get_document_revision()
	var pre_undo := editor._command_stack.undo_depth()
	var pre_dirty: bool = bool(shipyard._dirty)
	var pre_sel_type := editor.selection_type
	var pre_sel_id := editor.selection_id
	var pre_tool := editor.active_tool
	var edge_nodes: Dictionary = editor.get_visual_result().get("edge_nodes", {})
	var sample_mesh: MeshInstance3D = null
	var sample_material_before: Material = null
	for raw_edge_id in edge_nodes.keys():
		var holder = edge_nodes[raw_edge_id]
		if holder is Node3D:
			var found = _rt_first_mesh(holder as Node3D)
			if found != null:
				sample_mesh = found
				sample_material_before = sample_mesh.material_override
				break

	# Drag start + valid snap: pure preview, ghost/HUD/link-change/stress tint.
	var started := editor.begin_module_drag(module_id)
	editor.update_module_drag(port_screen)
	var drag_candidate = editor._drag_candidate
	var valid_snap := drag_candidate != null and bool(drag_candidate.valid)
	var hud: Dictionary = editor.get_drag_hud_state()
	var link_changes: Dictionary = editor.get_candidate_link_changes(drag_candidate) if drag_candidate != null else {}
	var preview: Dictionary = editor.get_change_preview_for_candidate(drag_candidate) if drag_candidate != null else {}
	var interior_links_ok := false
	for raw_section in preview.get("sections", []):
		if raw_section is Dictionary and str((raw_section as Dictionary).get("id", "")) == "interior":
			var interior_section: Dictionary = raw_section
			interior_links_ok = interior_section.has("links") and str(interior_section.get("link_summary", "")) == str(link_changes.get("summary", ""))
	var tint: Dictionary = editor.get_stress_tint_state()
	_check(
		started and valid_snap and bool(hud.get("visible", false))
		and str(hud.get("theme_variation", "")) == "HudPanel"
		and str(hud.get("lines", [])).contains("Clearance") and str(hud.get("lines", [])).contains("Stress")
		and str(hud.get("lines", [])).contains("Mass") and str(hud.get("lines", [])).contains("Links")
		and interior_links_ok and str(hud.get("links", "")).contains(str(link_changes.get("summary", "")))
		and bool(tint.get("active", false)) and int(tint.get("edge_meshes", 0)) > 0
		and not bool(tint.get("debug_enabled", true)),
		"Drag snap renders ghost + compact HUD with clearance/stress/mass/link summary from the cached Change Preview, plus stress tint without the debug overlay."
	)

	# Pointer motion between ports: zero compile/audit/route and no state mutation.
	var stats_before_moves: Dictionary = editor.get_drag_stats()
	editor.update_module_drag(port_screen + Vector2(1.0, 0.0))
	editor.update_module_drag(port_screen + Vector2(-1.0, 0.0))
	var stats_after_moves: Dictionary = editor.get_drag_stats()
	_check(
		BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bp
		and editor.get_document_revision() == pre_rev
		and editor._command_stack.undo_depth() == pre_undo
		and bool(shipyard._dirty) == pre_dirty
		and int(stats_after_moves.get("snap_evals", -1)) == int(stats_before_moves.get("snap_evals", -2))
		and int(stats_after_moves.get("compile_count", -1)) == int(stats_before_moves.get("compile_count", -2))
		and int(stats_after_moves.get("audit_count", -1)) == int(stats_before_moves.get("audit_count", -2))
		and int(stats_after_moves.get("route_count", -1)) == int(stats_before_moves.get("route_count", -2))
		and int(stats_after_moves.get("pointer_compile_count", -1)) == int(stats_before_moves.get("pointer_compile_count", -2))
		and int(stats_after_moves.get("pointer_audit_count", -1)) == int(stats_before_moves.get("pointer_audit_count", -2))
		and int(stats_after_moves.get("pointer_route_count", -1)) == int(stats_before_moves.get("pointer_route_count", -2)),
		"Pointer motion between ports performs zero compile/audit/route and leaves blueprint, revision, dirty flag, and undo stack untouched."
	)

	# Snap-signature cache hit/miss across no-port and back to same port.
	var cache_before_return: Dictionary = editor.get_preview_cache_stats()
	var drag_before_return: Dictionary = editor.get_drag_stats()
	editor.update_module_drag(empty_screen)
	var invalid_snap_candidate = editor._drag_candidate
	editor.update_module_drag(port_screen)
	var cache_after_return: Dictionary = editor.get_preview_cache_stats()
	var drag_after_return: Dictionary = editor.get_drag_stats()
	_check(
		invalid_snap_candidate != null and not bool(invalid_snap_candidate.valid)
		and int(drag_after_return.get("cache_hits", -1)) > int(drag_before_return.get("cache_hits", -2))
		and int(cache_after_return.get("link_evals", -1)) == int(cache_before_return.get("link_evals", -2))
		and int(cache_after_return.get("compile_count", -1)) == int(cache_before_return.get("compile_count", -2))
		and int(cache_after_return.get("audit_count", -1)) == int(cache_before_return.get("audit_count", -2))
		and int(cache_after_return.get("route_count", -1)) == int(cache_before_return.get("route_count", -2)),
		"Snap-signature caches hit when returning to the same port in the same revision (no re-route/compile/audit)."
	)

	# Esc restores pre-drag state exactly.
	var esc_cancelled: bool = editor.cancel_placement()
	var tint_after_cancel: Dictionary = editor.get_stress_tint_state()
	var material_restored := sample_mesh != null and sample_mesh.material_override == sample_material_before
	_check(
		esc_cancelled and not editor.is_dragging_module() and not editor.is_drag_pending()
		and not bool(editor.get_drag_hud_state().get("visible", true))
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bp
		and editor.get_document_revision() == pre_rev and editor._command_stack.undo_depth() == pre_undo
		and editor.selection_type == pre_sel_type and editor.selection_id == pre_sel_id
		and editor.active_tool == pre_tool and not editor.is_relocating_module()
		and editor.get_placement_preview_state().is_empty()
		and not bool(tint_after_cancel.get("active", true)) and material_restored,
		"Esc cancels an active drag and restores selection, tool, preview, blueprint, links, undo state, and temporary tint materials exactly."
	)

	# Invalid release denies without state change.
	UiSfx.reset_telemetry()
	editor.begin_module_drag(module_id)
	editor.update_module_drag(empty_screen)
	var invalid_result = editor.finish_module_drag()
	await get_tree().process_frame
	var deny_events := int(UiSfx.get_event_counts().get("deny", 0))
	_check(
		invalid_result != null and not bool(invalid_result.ok) and deny_events == 1
		and not editor.is_dragging_module() and editor.active_tool == ShipyardEditor.TOOL_SELECT
		and not bool(editor.get_drag_hud_state().get("visible", true))
		and not bool(editor.get_stress_tint_state().get("active", true))
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bp
		and editor.get_document_revision() == pre_rev and editor._command_stack.undo_depth() == pre_undo,
		"Releasing a drag on an invalid/empty target plays the deny cue and leaves the blueprint, links, revision, and undo stack unchanged."
	)

	# Scripted pointer press -> threshold motion -> port snap -> release path.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = mod_screen
	editor._on_viewport_input(press)
	var pending_after_press: bool = editor.is_drag_pending() and not editor.is_dragging_module()
	var small_motion := InputEventMouseMotion.new()
	small_motion.position = mod_screen + Vector2(2.0, 0.0)
	small_motion.relative = Vector2(2.0, 0.0)
	editor._on_viewport_input(small_motion)
	var still_pending_under_threshold: bool = editor.is_drag_pending() and not editor.is_dragging_module()
	var drag_motion := InputEventMouseMotion.new()
	drag_motion.position = mod_screen + Vector2(24.0, 0.0)
	drag_motion.relative = Vector2(22.0, 0.0)
	editor._on_viewport_input(drag_motion)
	var active_after_threshold: bool = editor.is_dragging_module()
	var invalid_motion := InputEventMouseMotion.new()
	invalid_motion.position = empty_screen
	invalid_motion.relative = empty_screen - drag_motion.position
	editor._on_viewport_input(invalid_motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = empty_screen
	editor._on_viewport_input(release)
	_check(
		pending_after_press and still_pending_under_threshold and active_after_threshold
		and not editor.is_dragging_module() and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == pre_bp,
		"Pointer press + sub-threshold motion stays pending, crossing the data-driven threshold starts drag, and invalid pointer release cancels cleanly."
	)

	# Valid drag commit, links+module undo/redo round-trip, commit flash/cues, ack staleness.
	var keys_before: Array = InteriorWorkOrdersScript.active_keys(editor.get_audit_report(), Catalog.shipbuilding)
	for raw_key in keys_before:
		RosterStore.acknowledge_finding(fixture_id, str(raw_key))
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	port_screen = _rt_port_screen(editor, target_id)
	editor.begin_module_drag(module_id)
	editor.update_module_drag(port_screen)
	var commit_candidate = editor._drag_candidate
	var expected_link_changes: Dictionary = editor.get_candidate_link_changes(commit_candidate) if commit_candidate != null else {}
	var drag_result = editor.finish_module_drag()
	var active_flash_immediate: int = editor.get_active_flash_count()
	var flash_ids: Array[String] = editor.get_last_flash_ids()
	var connect_flash_ids: Array[String] = editor.get_last_connect_flash_ids()
	await get_tree().process_frame
	await get_tree().process_frame
	var bp_after_drag := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var committed_expected := (
		drag_result != null and bool(drag_result.ok)
		and bp_after_drag != pre_bp
		and editor.get_document_revision() > pre_rev
		and editor._command_stack.undo_depth() == pre_undo + 1
		and editor.get_undo_label().to_lower().contains("relocate module")
		and active_flash_immediate > 0 and flash_ids.has(module_id)
		and (int(expected_link_changes.get("counts", {}).get("rerouted", 0)) == 0 or not connect_flash_ids.is_empty())
		and not bool(editor.get_drag_hud_state().get("visible", true))
		and not bool(editor.get_stress_tint_state().get("active", true))
	)
	_check(committed_expected, "Valid drag release commits one undoable relocation command, flashes the moved module and new links, and clears HUD/tint.")
	var keys_after: Array = editor.get_active_work_order_keys()
	var stale_keys: Array[String] = []
	for raw_key in keys_before:
		if not keys_after.has(str(raw_key)):
			stale_keys.append(str(raw_key))
	if not stale_keys.is_empty():
		shipyard._save_current_design()
		var remaining_ack: Array = RosterStore.get_acknowledged_findings(fixture_id)
		var stale_pruned := true
		for stale_key in stale_keys:
			if remaining_ack.has(stale_key):
				stale_pruned = false
		_check(stale_pruned, "Acknowledgment keys touching the moved module/link go stale after relocation and are pruned on save.")
	else:
		_check(keys_before.is_empty(), "Acknowledgment fixture has no open keys to stale on this relocation.")
	# Undo/redo restores module position AND links.
	editor.undo()
	await get_tree().process_frame
	var bp_after_undo := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	editor.redo()
	await get_tree().process_frame
	var bp_after_redo := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	editor.undo()
	await get_tree().process_frame
	var bp_after_second_undo := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	_check(
		bp_after_undo == pre_bp and bp_after_redo == bp_after_drag and bp_after_second_undo == pre_bp,
		"Undo restores the moved module and its original links; redo reapplies the relocation blueprint byte-identically."
	)

	# Drag vs guided parity: identical blueprint, undo depth/label, and audit findings.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	var parity_pre_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	port_screen = _rt_port_screen(editor, target_id)
	editor.begin_module_drag(module_id)
	editor.update_module_drag(port_screen)
	var drag_parity_result = editor.finish_module_drag()
	await get_tree().process_frame
	var parity_drag_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var parity_drag_audit := _rt_audit_signature(editor.get_audit_report())
	var parity_drag_undo_depth: int = editor._command_stack.undo_depth()
	var parity_drag_label := editor.get_undo_label()
	editor.undo()
	await get_tree().process_frame
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.select_object("module", module_id)
	port_screen = _rt_port_screen(editor, target_id)
	var guided_started := editor.begin_module_relocation()
	editor.update_placement_preview_at_screen(port_screen, {})
	var guided_candidate = editor._placement_candidate
	var guided_parity_result = editor.commit_placement_candidate(guided_candidate) if guided_candidate != null else null
	await get_tree().process_frame
	var parity_guided_bp := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var parity_guided_audit := _rt_audit_signature(editor.get_audit_report())
	var parity_guided_undo_depth: int = editor._command_stack.undo_depth()
	var parity_guided_label := editor.get_undo_label()
	_check(
		drag_parity_result != null and bool(drag_parity_result.ok)
		and guided_started and guided_parity_result != null and bool(guided_parity_result.ok)
		and parity_drag_bp == parity_guided_bp and parity_drag_bp != parity_pre_bp
		and parity_drag_audit == parity_guided_audit
		and parity_drag_undo_depth == parity_guided_undo_depth and parity_drag_label == parity_guided_label,
		"Drag commit and guided RELOCATE to the same module/port produce byte-identical blueprints, undo entries, and audit findings."
	)
	editor.undo()
	await get_tree().process_frame

	# Guided relocation tint lifecycle + cancel.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.select_object("module", module_id)
	port_screen = _rt_port_screen(editor, target_id)
	editor.begin_module_relocation()
	editor.update_placement_preview_at_screen(port_screen, {})
	var guided_tint: Dictionary = editor.get_stress_tint_state()
	var guided_candidate_live = editor._placement_candidate
	editor.cancel_placement()
	await get_tree().process_frame
	var guided_tint_after: Dictionary = editor.get_stress_tint_state()
	_check(
		guided_candidate_live != null and bool(guided_candidate_live.valid)
		and bool(guided_tint.get("active", false)) and int(guided_tint.get("edge_meshes", 0)) > 0
		and not bool(guided_tint.get("debug_enabled", true))
		and not bool(guided_tint_after.get("active", true))
		and int(guided_tint_after.get("edge_meshes", -1)) == 0,
		"Guided relocation candidates share the temporary stress tint and clear it on cancel."
	)

	# Markers: shape metadata, click-to-select + card focus + pulse, hover readout, empty click clear.
	editor.set_view_mode(ShipyardEditor.VIEW_COMPONENTS)
	await get_tree().process_frame
	await get_tree().process_frame
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.set_camera_preset("top")
	editor.fit_camera_to_design()
	await get_tree().process_frame
	var marker_entries: Array[Dictionary] = editor.get_audit_marker_entries()
	var marker_shapes_ok := not marker_entries.is_empty()
	for entry in marker_entries:
		var rule_id := str(entry.get("rule", ""))
		if str(entry.get("shape", "")) != InteriorAuditScript.marker_shape(rule_id, Catalog.shipbuilding):
			marker_shapes_ok = false
	var marker_click_ok := true
	var clicked_any := false
	for entry in marker_entries:
		var finding_id := str(entry.get("finding_id", ""))
		var click_result: Dictionary = editor.activate_audit_marker(finding_id)
		if click_result.is_empty():
			marker_click_ok = false
			continue
		var expected_type := str(click_result.get("object_type", ""))
		var expected_id := str(click_result.get("object_id", ""))
		if editor.selection_type != expected_type or editor.selection_id != expected_id:
			marker_click_ok = false
		var expected_key := ""
		for raw_order in shipyard._work_order_set.get("orders", []):
			if raw_order is Dictionary and str((raw_order as Dictionary).get("finding_id", "")) == finding_id:
				expected_key = str((raw_order as Dictionary).get("key", ""))
				break
		if expected_key.is_empty() or shipyard.get_focused_work_order_key() != expected_key:
			marker_click_ok = false
		var pulse_state: Dictionary = editor.get_work_order_pulse_state()
		if not bool(pulse_state.get("active", false)):
			marker_click_ok = false
		clicked_any = true
	var marker_screen_hit_ok := false
	for entry in marker_entries:
		var entry_position: Vector3 = entry.get("position", Vector3.ZERO)
		if editor._camera.is_position_behind(entry_position):
			continue
		var marker_screen := editor._camera.unproject_position(entry_position)
		var marker_hit: Dictionary = editor._hit_test_audit_marker(marker_screen)
		if not marker_hit.is_empty():
			editor._update_hover(marker_screen)
			var hover_text: String = editor.hover_text
			editor._handle_left_click(marker_screen)
			marker_screen_hit_ok = hover_text.contains("AUDIT") and not editor.selection_id.is_empty()
			break
	var marker_empty_click_ok := false
	var empty_click := _runtime_find_empty_screen(editor)
	if empty_click.x >= 0.0:
		editor._handle_left_click(empty_click)
		await get_tree().process_frame
		marker_empty_click_ok = editor.selection_id.is_empty() and shipyard.get_focused_work_order_key().is_empty() and not bool(editor.get_work_order_pulse_state().get("active", true))
	_check(
		marker_shapes_ok and clicked_any and marker_click_ok and marker_screen_hit_ok and marker_empty_click_ok,
		"Clickable audit markers use per-rule shapes, select the offending part, scroll/focus its work-order card, pulse offender+related objects, show hover readout, and clear on empty click."
	)

	# Cache invalidation across edits: undo/redo revision changes clear candidate/link caches.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.select_object("module", module_id)
	port_screen = _rt_port_screen(editor, target_id)
	editor.begin_module_drag(module_id)
	editor.update_module_drag(port_screen)
	editor.cancel_module_drag()
	var cache_before_edit: Dictionary = editor.get_preview_cache_stats()
	editor.begin_module_drag(module_id)
	editor.update_module_drag(port_screen)
	editor.finish_module_drag()
	await get_tree().process_frame
	var cache_after_edit: Dictionary = editor.get_preview_cache_stats()
	_check(
		int(cache_after_edit.get("revision", -1)) > int(cache_before_edit.get("revision", -1))
		and int(cache_after_edit.get("candidate_entries", -1)) <= 1
		and int(cache_after_edit.get("link_entries", -1)) <= 1,
		"Preview and link caches invalidate on revision change after a drag relocation edit."
	)

func _rt_drag_setup(editor: ShipyardEditor) -> Dictionary:
	var rules: Dictionary = Catalog.shipbuilding.get("exposure_rules", {})
	var resolved := editor._resolved_module_map()
	var module_ids: Array[String] = []
	for raw_id in resolved.keys():
		module_ids.append(str(raw_id))
	module_ids.sort()
	for module_id in module_ids:
		var entry: Dictionary = resolved.get(module_id, {})
		if editor._exposure_for_module_entry(entry, rules) != "internal":
			continue
		editor.set_tool(ShipyardEditor.TOOL_SELECT)
		editor.select_object("module", module_id)
		if not editor.begin_module_relocation():
			continue
		var part := PartCatalog.get_part("module:%s" % str(entry.get("type", "")), Catalog.shipbuilding, Catalog.components)
		var required_type := editor._required_port_type_for_part(part)
		var current_host := str(entry.get("host_id", ""))
		var current_port := str(entry.get("host_port", ""))
		var chosen: Dictionary = {}
		for raw_target in editor._port_targets:
			var target: Dictionary = raw_target
			if str(target.get("type", "")) != required_type:
				continue
			if str(target.get("host_type", "")) == "module" and str(target.get("host_id", "")) == module_id:
				continue
			if str(target.get("host_type", "")) == str(entry.get("host_type", "")) \
					and str(target.get("host_id", "")) == current_host \
					and str(target.get("port_id", "")) == current_port:
				continue
			var position: Vector3 = target.get("position", Vector3.ZERO)
			if editor._camera.is_position_behind(position):
				continue
			var screen := editor._camera.unproject_position(position)
			if not _runtime_screen_in_viewport(editor, screen):
				continue
			var hit: Dictionary = editor._port_hit_from_target(target)
			var candidate = editor._evaluate_placement_from(position, hit)
			if candidate != null and bool(candidate.valid):
				var module_center := editor._camera.unproject_position(entry.get("center", Vector3.ZERO))
				var press_point := Vector2(-1.0, -1.0)
				for offset in [Vector2.ZERO, Vector2(8.0, 0.0), Vector2(-8.0, 0.0), Vector2(0.0, 8.0), Vector2(0.0, -8.0), Vector2(16.0, 0.0), Vector2(-16.0, 0.0), Vector2(0.0, 16.0), Vector2(0.0, -16.0)]:
					var probe: Vector2 = module_center + offset
					if editor._hit_test_audit_marker(probe).is_empty() and editor._pick_internal_module_at_screen(probe) == module_id:
						press_point = probe
						break
				if press_point.x < 0.0:
					continue
				chosen = {
					"module_id": module_id,
					"port_screen": screen,
					"module_screen": press_point,
					"target_id": str(target.get("id", ""))
				}
				break
		editor.cancel_placement()
		if not chosen.is_empty():
			return chosen
	return {}

func _rt_port_screen(editor: ShipyardEditor, target_id: String) -> Vector2:
	for raw_target in editor._port_targets:
		if str((raw_target as Dictionary).get("id", "")) == target_id:
			return editor._camera.unproject_position((raw_target as Dictionary).get("position", Vector3.ZERO))
	return Vector2.ZERO

func _rt_drag_empty_screen(editor: ShipyardEditor) -> Vector2:
	var size: Vector2 = editor._viewport.size
	var step := 16.0
	var y := 4.0
	while y < size.y - 4.0:
		var x := 4.0
		while x < size.x - 4.0:
			var point := Vector2(x, y)
			if editor._hit_test_audit_marker(point).is_empty() \
					and editor._pick_drag_target_port(point).is_empty() \
					and editor._pick_internal_module_at_screen(point).is_empty():
				return point
			x += step
		y += step
	return Vector2(-1.0, -1.0)

func _rt_first_mesh(node: Node3D) -> MeshInstance3D:
	if node == null or not is_instance_valid(node):
		return null
	for child in node.get_children():
		if child is MeshInstance3D:
			return child as MeshInstance3D
		if child is Node3D:
			var nested := _rt_first_mesh(child as Node3D)
			if nested != null:
				return nested
	return null

func _rt_audit_signature(report: Dictionary) -> String:
	var parts: Array[String] = []
	for raw_finding in report.get("findings", []):
		if not (raw_finding is Dictionary):
			continue
		var finding: Dictionary = raw_finding
		var position = finding.get("position", Vector3.ZERO)
		var position_text := "%.3f,%.3f,%.3f" % [position.x, position.y, position.z] if position is Vector3 else str(position)
		parts.append("%s|%s|%s|%s|%s|%s|%s" % [
			str(finding.get("id", "")), str(finding.get("rule", "")), str(finding.get("severity", "")),
			str(finding.get("object_type", "")), str(finding.get("object_id", "")),
			str(finding.get("related_id", "")), position_text])
	parts.sort()
	return "%d|%d|%s" % [int(report.get("error_count", 0)), int(report.get("warning_count", 0)), "||".join(parts)]

func _run_tactile_feedback_runtime_checks(main) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	var fixture_model: ShipDesign = ShipDesign.from_dict(
		_runtime_network_source(
			[
				_runtime_network_node("core", 0.0, 0.0, 0.0),
				_runtime_network_node("n1", 2.0, 0.0, 0.0),
				_runtime_network_node("n2", 0.0, 0.0, 2.0)
			],
			[_runtime_network_edge("e0", "core", "n1")],
			[]
		),
		Catalog.shipbuilding
	)
	var fixture_record: Dictionary = RosterStore.create_design_from_model(fixture_model, "Runtime Tactile Fixture")
	var fixture_id := str(fixture_record.get("id", ""))
	if shipyard != null and not fixture_id.is_empty():
		shipyard.open_design(fixture_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var editor: ShipyardEditor = shipyard._editor if shipyard != null else null
	_check(
		not fixture_id.is_empty() and editor != null and not editor.read_only
		and editor._graph.nodes.size() == 3 and editor._graph.edges.size() == 1,
		"Tactile feedback fixture opens an editable three-joint, one-girder design."
	)
	var bus_index := AudioServer.get_bus_index("UI")
	UiSfx.set_enabled(true)
	UiSfx.set_master_volume_db(-14.0)
	_check(
		bus_index >= 0 and not AudioServer.is_bus_mute(bus_index)
		and is_equal_approx(AudioServer.get_bus_volume_db(bus_index), -14.0),
		"Build SFX volume routes through the single UI bus master volume."
	)
	UiSfx.set_enabled(true)
	shipyard._sync_sound_button()
	var toolbar_on: bool = shipyard._sound_button != null and str(shipyard._sound_button.text) == "SFX ON"
	shipyard._on_sound_toggled()
	var toolbar_off: bool = not UiSfx.enabled and shipyard._sound_button != null and str(shipyard._sound_button.text) == "SFX OFF"
	shipyard._on_sound_toggled()
	_check(
		toolbar_on and toolbar_off and UiSfx.enabled and str(shipyard._sound_button.text) == "SFX ON",
		"Shipyard toolbar SFX toggle stays synchronized with the UI bus mute state."
	)
	UiSfx.reset_telemetry()
	var placed_node: Dictionary = editor.add_node_at_grid(Vector3(-2.0, 0.0, 0.0)) if editor != null else {}
	var placed_node_id := str(placed_node.get("id", ""))
	var heavy_ok: bool = (
		editor != null and not placed_node.is_empty()
		and int(UiSfx.get_event_counts().get("place_heavy", 0)) == 1
		and editor.get_last_flash_ids().has(placed_node_id) and editor.get_active_flash_count() > 0
	)
	_check(heavy_ok, "Placing a structural joint fires the heavy placement sound and flashes the placed part.")
	UiSfx.reset_telemetry()
	var placed_edge: Dictionary = editor.add_edge_between("core", "n2", "steel", "cross_brace") if editor != null else {}
	var placed_edge_id := str(placed_edge.get("id", ""))
	var light_ok: bool = (
		editor != null and not placed_edge.is_empty()
		and int(UiSfx.get_event_counts().get("place_light", 0)) == 1
		and editor.get_last_flash_ids().has(placed_edge_id) and editor.get_active_flash_count() > 0
	)
	_check(light_ok, "Placing a cross-brace fires the lighter placement sound and flashes the placed part.")
	UiSfx.reset_telemetry()
	var reactor: Dictionary = editor.mount_module("core", "fusion_core", "+x") if editor != null else {}
	var reactor_id := str(reactor.get("id", ""))
	var reactor_ok: bool = (
		editor != null and not reactor.is_empty() and not reactor_id.is_empty()
		and int(UiSfx.get_event_counts().get("place_medium", 0)) == 1
		and int(UiSfx.get_event_counts().get("connect", 0)) == 0
	)
	_check(reactor_ok, "Placing a standalone module fires the medium placement sound without a connection event.")
	UiSfx.reset_telemetry()
	var weapon: Dictionary = editor.mount_module("n1", "pulse_laser", "+x") if editor != null else {}
	var weapon_id := str(weapon.get("id", ""))
	var connect_ids: Array[String] = editor.get_last_connect_flash_ids() if editor != null else []
	var connect_ok: bool = (
		editor != null and not weapon.is_empty() and not weapon_id.is_empty()
		and int(UiSfx.get_event_counts().get("place_medium", 0)) == 1
		and int(UiSfx.get_event_counts().get("connect", 0)) == 1
		and not connect_ids.is_empty() and editor.get_active_flash_count() > 0
	)
	_check(connect_ok, "Auto-routing a power link on module placement fires a distinct connect sound and flashes the connection.")
	var hover_screen := Vector2(-1.0, -1.0)
	if editor != null:
		var empty_screen := _runtime_find_empty_screen(editor)
		if empty_screen.x >= 0.0:
			editor._update_hover(empty_screen)
		var module_nodes: Dictionary = editor.get_visual_result().get("module_nodes", {})
		for raw_mid in module_nodes.keys():
			var point := _runtime_module_screen(editor, str(raw_mid))
			if _runtime_screen_in_viewport(editor, point) and not editor.hit_test(point).is_empty():
				hover_screen = point
				break
		if hover_screen.x < 0.0:
			var node_nodes: Dictionary = editor.get_visual_result().get("node_nodes", {})
			for raw_nid in node_nodes.keys():
				var holder = node_nodes[raw_nid]
				if holder is Node3D:
					var point := editor._camera.unproject_position(_runtime_holder_world_center(holder))
					if _runtime_screen_in_viewport(editor, point) and not editor.hit_test(point).is_empty():
						hover_screen = point
						break
		if empty_screen.x >= 0.0:
			editor._update_hover(empty_screen)
	UiSfx.reset_telemetry()
	if editor != null and hover_screen.x >= 0.0:
		editor._update_hover(hover_screen)
	_check(
		editor != null and hover_screen.x >= 0.0 and not str(editor.hover_type).is_empty()
		and int(UiSfx.get_event_counts().get("hover", 0)) == 1,
		"Hovering a part fires a single quiet hover tick through the UI bus."
	)
	var validation_blueprint := {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": "kestrel_corvette",
		"grid_unit": float(Catalog.shipbuilding.get("grid_unit", 0.5)),
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n1", "pos": [2.0, 0.0, 0.0]}
		],
		"edges": [
			{"id": "e0", "a": "core", "b": "n1", "material": "steel", "girder_type": "i_beam"}
		],
		"panels": [],
		"modules": [
			{"id": "m1", "node": "core", "type": "fusion_core", "normal": [1.0, 0.0, 0.0], "host_type": "node", "host_id": "core"},
			{"id": "m2", "node": "n1", "type": "ion_drive", "normal": [1.0, 0.0, 0.0], "host_type": "node", "host_id": "n1"}
		],
		"links": [],
		"fatigue": {}
	}
	var valid_record: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Validation Kestrel", validation_blueprint)
	var valid_id := str(valid_record.get("id", ""))
	if shipyard != null and not valid_id.is_empty():
		shipyard.open_design(valid_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var validation_initial_ok: bool = (
		shipyard != null and bool(shipyard._validation.get("valid", false))
		and bool(shipyard._has_validation_state)
	)
	_check(validation_initial_ok, "Validation feedback fixture opens in a valid flight-ready state.")
	var validation_error_ok := false
	var validation_clear_ok := false
	if shipyard != null and editor != null and validation_initial_ok:
		var node_part: PartDefinition = PartCatalog.make_node_definition(Catalog.shipbuilding)
		var isolated_candidate = null
		for raw_y in [0.0, 0.5, -0.5]:
			if isolated_candidate != null:
				break
			for xi in range(6, -7, -1):
				if isolated_candidate != null:
					break
				for zi in range(3, -4, -1):
					var probe := Vector3(float(xi) * 0.5, float(raw_y), float(zi) * 0.5)
					var probe_candidate = editor.preview_placement_context(node_part, {"action": "add_node", "position": probe, "orientation": []})
					if probe_candidate != null and bool(probe_candidate.valid):
						isolated_candidate = probe_candidate
						break
		if isolated_candidate != null:
			UiSfx.reset_telemetry()
			var isolated_result = editor.commit_placement_candidate(isolated_candidate)
			validation_error_ok = (
				isolated_result != null and bool(isolated_result.ok)
				and not bool(shipyard._validation.get("valid", true))
				and int(UiSfx.get_event_counts().get("validation_error", 0)) == 1
			)
			UiSfx.reset_telemetry()
			var undone: bool = editor.undo()
			validation_clear_ok = (
				undone and bool(shipyard._validation.get("valid", false))
				and int(UiSfx.get_event_counts().get("validation_clear", 0)) == 1
			)
	_check(validation_error_ok, "A validation state change from valid to blocked plays the validation error cue.")
	_check(validation_clear_ok, "Clearing the validation error through Undo plays the validation clear cue.")
	UiSfx.set_enabled(false)
	UiSfx.reset_telemetry()
	var muted_play: bool = UiSfx.play_place("heavy")
	var mute_index := AudioServer.get_bus_index("UI")
	_check(
		not muted_play and mute_index >= 0 and AudioServer.is_bus_mute(mute_index)
		and UiSfx.get_event_counts().is_empty()
		and int(UiSfx.get_suppressed_counts().get("place_heavy", 0)) == 1,
		"Muting build sounds mutes the UI bus and suppresses sound events."
	)
	UiSfx.set_enabled(true)
	_check(mute_index >= 0 and not AudioServer.is_bus_mute(mute_index), "Re-enabling build sounds unmutes the UI bus.")
	UiSfx.reset_telemetry()
	for index in range(20):
		UiSfx.play_hover()
	var hover_count := int(UiSfx.get_event_counts().get("hover", 0))
	var hover_suppressed := int(UiSfx.get_suppressed_counts().get("hover", 0))
	UiSfx.reset_telemetry()
	for index in range(12):
		UiSfx.play_deny()
	var deny_count := int(UiSfx.get_event_counts().get("deny", 0))
	var deny_suppressed := int(UiSfx.get_suppressed_counts().get("deny", 0))
	_check(
		hover_count == 1 and hover_suppressed == 19 and deny_count == 1 and deny_suppressed == 11,
		"Repeated hover ticks and deny cues are rate-limited so normal building cannot create a sound storm."
	)
	main._show_main_menu()
	await get_tree().process_frame
	var menu = main._menu_screen
	var sound_controls_ok := false
	if menu != null:
		UiSfx.set_enabled(true)
		UiSfx.set_master_volume_db(-10.0)
		menu.refresh_summary()
		sound_controls_ok = (
			menu._sound_check != null and bool(menu._sound_check.button_pressed)
			and str(menu._sound_check.text) == "ON"
			and menu._volume_slider != null and is_equal_approx(float(menu._volume_slider.value), -10.0)
			and menu._volume_value_label != null and str(menu._volume_value_label.text).contains("dB")
		)
		menu._on_sound_toggled(false)
		sound_controls_ok = sound_controls_ok and not UiSfx.enabled and AudioServer.is_bus_mute(bus_index) and str(menu._sound_check.text) == "OFF"
		menu._on_sound_toggled(true)
		sound_controls_ok = sound_controls_ok and UiSfx.enabled and not AudioServer.is_bus_mute(bus_index)
		menu._on_sound_volume_changed(-18.0)
		sound_controls_ok = sound_controls_ok and is_equal_approx(UiSfx.master_volume_db, -18.0) and is_equal_approx(AudioServer.get_bus_volume_db(bus_index), -18.0)
	_check(sound_controls_ok, "Main menu build-sound toggle and volume slider control the UI bus and persist through UiSfx.")

func _run_starter_template_runtime_checks(main, player_id: String) -> void:
	get_tree().paused = false
	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	if shipyard != null and not player_id.is_empty():
		shipyard.open_design(player_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var modal_ready: bool = shipyard != null and shipyard._starter_modal != null
	_check(modal_ready, "Shipyard owns a Starter Template modal for the New Design flow.")
	if not modal_ready:
		return
	shipyard._on_new_design_from_picker_pressed()
	await get_tree().process_frame
	var modal: StarterTemplateModal = shipyard._starter_modal
	var default_open_ok: bool = (
		modal.is_open()
		and str(modal.get_active_tab()) == "skeleton"
		and not str(modal.get_selected_item_id()).is_empty()
		and modal._create_button != null and not bool(modal._create_button.disabled)
	)
	_check(default_open_ok, "New Design opens the Start From modal on the Class Skeleton tab with a usable default selection.")

	var skeleton_selected: bool = modal.select_tab("skeleton") and modal.select_item("bastion_frigate")
	var skeleton_result: Dictionary = modal.create_selected() if skeleton_selected else {}
	var skeleton_record: Dictionary = skeleton_result.get("record", {}) if skeleton_result.get("record", {}) is Dictionary else {}
	var skeleton_id := str(skeleton_record.get("id", ""))
	var skeleton_model: ShipDesign = RosterStore.blueprint_record_to_model(skeleton_record, Catalog.shipbuilding) if not skeleton_record.is_empty() else null
	var expected_skeleton: Dictionary = HullTemplateGeneratorScript.generate_blueprint("bastion_frigate", Catalog.components, {"loadout": []})
	var skeleton_ok: bool = (
		bool(skeleton_result.get("ok", false))
		and not skeleton_id.is_empty() and not RosterStore.is_stock_design(skeleton_id)
		and skeleton_model != null and skeleton_model.volumetric and skeleton_model.nodes.size() > 1
		and skeleton_model.modules.is_empty()
		and str(skeleton_model.hull_template) == "bastion_frigate"
		and str(skeleton_record.get("hull_class", "")) == "bastion_frigate"
		and not expected_skeleton.is_empty()
		and BlueprintSerializer.stringify(skeleton_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(expected_skeleton, false, Catalog.shipbuilding)
	)
	_check(skeleton_ok, "Class Skeleton creates a fresh editable volumetric hull from HullTemplateGenerator with no stock modules.")

	var stock_source_before: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var stock_selected: bool = modal.select_tab("stock") and modal.select_item("stock_kestrel_corvette")
	var stock_result: Dictionary = modal.create_selected() if stock_selected else {}
	var stock_record: Dictionary = stock_result.get("record", {}) if stock_result.get("record", {}) is Dictionary else {}
	var stock_copy_id := str(stock_record.get("id", ""))
	var stock_source_after: Dictionary = RosterStore.get_design_record("stock_kestrel_corvette")
	var stock_copy_ok: bool = (
		bool(stock_result.get("ok", false))
		and not stock_copy_id.is_empty() and stock_copy_id != "stock_kestrel_corvette"
		and not RosterStore.is_stock_design(stock_copy_id)
		and not stock_source_before.is_empty() and bool(stock_source_after.get("is_stock", false))
		and BlueprintSerializer.stringify(stock_source_before.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(stock_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
		and BlueprintSerializer.stringify(stock_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(stock_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
	)
	_check(stock_copy_ok, "Stock Ship duplicates a stock design as a fresh editable copy without changing the stock record.")

	var player_source_before: Dictionary = RosterStore.get_design_record(player_id)
	var user_selected: bool = modal.select_tab("user") and modal.select_item(player_id)
	var user_result: Dictionary = modal.create_selected() if user_selected else {}
	var user_record: Dictionary = user_result.get("record", {}) if user_result.get("record", {}) is Dictionary else {}
	var user_copy_id := str(user_record.get("id", ""))
	var player_source_after: Dictionary = RosterStore.get_design_record(player_id)
	var user_copy_ok: bool = (
		bool(user_result.get("ok", false))
		and not player_source_before.is_empty() and not user_copy_id.is_empty()
		and user_copy_id != player_id and not RosterStore.is_stock_design(user_copy_id)
		and BlueprintSerializer.stringify(player_source_before.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(player_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
		and BlueprintSerializer.stringify(user_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(player_source_after.get("blueprint", {}), false, Catalog.shipbuilding)
	)
	_check(user_copy_ok, "Your Design clones the selected saved design under a fresh ID without altering the source.")

	var empty_selected: bool = modal.select_tab("empty") and modal.select_item("kestrel_corvette")
	var empty_result: Dictionary = modal.create_selected() if empty_selected else {}
	var empty_record: Dictionary = empty_result.get("record", {}) if empty_result.get("record", {}) is Dictionary else {}
	var empty_id := str(empty_record.get("id", ""))
	var empty_model: ShipDesign = RosterStore.blueprint_record_to_model(empty_record, Catalog.shipbuilding) if not empty_record.is_empty() else null
	var expected_empty: Dictionary = BlueprintSerializer.create_empty_blueprint("kestrel_corvette", Catalog.shipbuilding)
	var empty_ok: bool = (
		bool(empty_result.get("ok", false))
		and not empty_id.is_empty() and not RosterStore.is_stock_design(empty_id)
		and empty_model != null and empty_model.nodes.size() == 1
		and empty_model.edges.is_empty() and empty_model.panels.is_empty() and empty_model.modules.is_empty()
		and BlueprintSerializer.stringify(empty_record.get("blueprint", {}), false, Catalog.shipbuilding) == BlueprintSerializer.stringify(expected_empty, false, Catalog.shipbuilding)
	)
	_check(empty_ok, "Empty creates a core-only blueprint matching the existing blank design behavior.")

	var created_ids := [skeleton_id, stock_copy_id, user_copy_id, empty_id]
	var loaded_ok := true
	for raw_id in created_ids:
		var created_id := str(raw_id)
		if created_id.is_empty():
			loaded_ok = false
			continue
		shipyard.open_design(created_id)
		await get_tree().process_frame
		if (
			shipyard._design == null or str(shipyard._current_design_id) != created_id
			or bool(shipyard._load_error_active) or shipyard._editor == null or shipyard._editor.read_only
		):
			loaded_ok = false
	_check(loaded_ok, "Every starter template option produces a saved design that opens editable in the shipyard.")

	modal.select_tab("skeleton")
	modal.select_item("kestrel_corvette")
	var current_before := str(shipyard._current_design_id)
	modal._on_create_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	var integration_ok: bool = (
		not modal.is_open() and str(shipyard._current_design_id) != current_before
		and not str(shipyard._current_design_id).is_empty() and not RosterStore.is_stock_design(shipyard._current_design_id)
		and shipyard._design != null and str(shipyard._design.hull_class) == "kestrel_corvette"
		and shipyard._editor != null and not shipyard._editor.read_only
	)
	_check(integration_ok, "Creating a starter template through the modal button closes the modal and loads the new design in the shipyard.")

	main._show_library("menu")
	await get_tree().process_frame
	await get_tree().process_frame
	var library = main._current_screen
	var library_modal_ready: bool = library != null and library._starter_modal != null and library.has_method("_on_new_design_pressed")
	_check(library_modal_ready, "Design library owns the same Starter Template modal for its New Design action.")
	if library_modal_ready:
		library._on_new_design_pressed()
		await get_tree().process_frame
		var library_modal: StarterTemplateModal = library._starter_modal
		var library_modal_ok: bool = (
			library_modal.is_open() and str(library_modal.get_active_tab()) == "skeleton"
			and library_modal._create_button != null and not bool(library_modal._create_button.disabled)
		)
		library_modal._on_cancel_pressed()
		await get_tree().process_frame
		_check(library_modal_ok and not library_modal.is_open(), "Library New Design opens the Start From modal on the default tab and CANCEL dismisses it.")


func _run_seal_unseal_runtime_checks() -> void:
	var wrap: Dictionary = DamageControlFixtureScript.build_state(false)
	var state: Dictionary = wrap.get("state", {})
	var topology: Dictionary = state.get("compartments", {})
	var target := ""
	for raw_id in topology.get("order", []):
		var comp_id := str(raw_id)
		var seal: Dictionary = DamageControlSystemScript.seal_section(state, comp_id, {"tick": 1})
		if bool(seal.get("changed", false)):
			target = comp_id
			break
	var dc: Dictionary = DamageControlSystemScript.get_dc_state(state)
	var sealed_panels: Dictionary = dc.get("sealed_panels", {})
	var sealed_blocked := not sealed_panels.is_empty()
	var sealed_panel_ids: Array = sealed_panels.keys()
	var unseal: Dictionary = DamageControlSystemScript.unseal_section(state, target, {"tick": 2})
	var links_restored := true
	for raw_panel in sealed_panel_ids:
		for link in state["compartments"].get("exchange_links", []):
			if link is Dictionary and str((link as Dictionary).get("panel_id", "")) == str(raw_panel):
				links_restored = false
	# Transit through the target's boundaries is reachable again after unseal.
	var transit_restored := true
	for raw_boundary in state["compartments"]["compartments"][target].get("boundaries", []):
		if not (raw_boundary is Dictionary):
			continue
		var neighbor := str((raw_boundary as Dictionary).get("neighbor", ""))
		if neighbor.is_empty() or not state["compartments"]["compartments"].has(neighbor):
			continue
		if DamageControlSystemScript.zone_distance(state, target, neighbor) < 0:
			transit_restored = false
	_check(bool(unseal.get("changed", false)) and sealed_blocked and links_restored and transit_restored
		and DamageControlSystemScript.get_dc_state(state).get("sealed_panels", {}).is_empty(),
		"Seal then unseal restores gas exchange links and crew/DC transit routing through the section.")

func _run_hull_generator_runtime_checks() -> void:
	var hull_ids := ["kestrel_corvette", "bastion_frigate", "leviathan_destroyer", "argus_dreadnought", "pennant_carrier"]
	var templates: Dictionary = HullTemplateGeneratorScript.load_templates(Catalog.shipbuilding)
	var parsed_file = JSON.parse_string(FileAccess.get_file_as_string(HullTemplateGeneratorScript.TEMPLATES_PATH))
	_check(
		typeof(parsed_file) == TYPE_DICTIONARY
		and int((parsed_file as Dictionary).get("schema_version", 0)) == HullTemplateGeneratorScript.SCHEMA_VERSION
		and templates.size() == hull_ids.size(),
		"Hull templates load at the supported schema version with all five stock hulls."
	)
	var required_fields: Array[String] = []
	for raw_required in HullTemplateGeneratorScript.TEMPLATE_FIELDS:
		required_fields.append(str(raw_required))
	var expected_fields: Array[String] = required_fields.duplicate()
	for raw_optional in HullTemplateGeneratorScript.TEMPLATE_OPTIONAL_FIELDS:
		expected_fields.append(str(raw_optional))
	var removed_fields := [
		"form", "top_lanes", "side_rows", "bow_taper", "stern_taper",
		"stringers", "mount_sites"
	]
	var invalid_template: Dictionary = {}
	for hull_id in hull_ids:
		var template: Dictionary = templates.get(hull_id, {})
		var unknown_fields: Array[String] = []
		for raw_key in template.keys():
			if not expected_fields.has(str(raw_key)):
				unknown_fields.append(str(raw_key))
		var missing_fields: Array[String] = []
		for field in required_fields:
			if not template.has(field):
				missing_fields.append(str(field))
		var outer_skin: Dictionary = template.get("outer_skin_bands", {})
		var outer_skin_complete := outer_skin.size() == 2 and outer_skin.has("material") and outer_skin.has("thickness")
		var removed_absent := true
		for removed_field in removed_fields:
			if template.has(removed_field):
				removed_absent = false
		var nested_schema_ok := true
		for raw_section in template.get("cross_sections", []):
			if raw_section is Dictionary and (raw_section as Dictionary).size() != HullTemplateGeneratorScript.CROSS_SECTION_FIELDS.size():
				nested_schema_ok = false
		for raw_deck in template.get("decks", []):
			if not (raw_deck is Dictionary):
				nested_schema_ok = false
				continue
			for raw_key in (raw_deck as Dictionary).keys():
				if not HullTemplateGeneratorScript.DECK_FIELDS.has(str(raw_key)):
					nested_schema_ok = false
		_check(
			not template.is_empty() and unknown_fields.is_empty() and missing_fields.is_empty()
			and outer_skin_complete and removed_absent and nested_schema_ok
			and HullTemplateGeneratorScript.validate_template_schema(template, Catalog.shipbuilding).is_empty(),
			"%s template schema contains only consumed fields." % hull_id
		)
		if invalid_template.is_empty():
			invalid_template = template.duplicate(true)
			invalid_template["form"] = "removed_field"

		HullTemplateGeneratorScript.last_error = ""
		var first: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, {}, {})
		var first_error := HullTemplateGeneratorScript.last_error
		HullTemplateGeneratorScript.last_error = ""
		var second: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, {}, {})
		var second_error := HullTemplateGeneratorScript.last_error
		_check(
			not first.is_empty() and first_error.is_empty() and second_error.is_empty(),
			"%s generates cleanly without diagnostic errors." % hull_id
		)
		if first.is_empty():
			continue
		_check(
			not second.is_empty() and JSON.stringify(first, "") == JSON.stringify(second, ""),
			"%s regenerates deterministically from the same template." % hull_id
		)
		_check(
			str(first.get("name", "")) == str(template.get("label", "")),
			"%s template label supplies the default generated design name." % hull_id
		)
		var station_count: int = (template.get("station_positions", []) as Array).size()
		var expected_shell_panels := 4 * (station_count - 1) + 2
		var actual_shell_panels := 0
		for raw_panel in first.get("panels", []):
			if raw_panel is Dictionary and bool((raw_panel as Dictionary).get("shell", false)):
				actual_shell_panels += 1
		var geometry_validation: Dictionary = HullTemplateGeneratorScript.validate_blueprint_geometry(first, template, Catalog.components, Catalog.shipbuilding)
		var shell_validation: Dictionary = geometry_validation.get("shell", {})
		var module_validation: Dictionary = geometry_validation.get("modules", {})
		var template_pods: Array = template.get("pods", []) if template.get("pods", []) is Array else []
		_check(
			bool(geometry_validation.get("valid", false))
			and actual_shell_panels == int(shell_validation.get("shell_panels", -1))
			and (not template_pods.is_empty() or actual_shell_panels == expected_shell_panels)
			and int(shell_validation.get("covered_intervals", 0)) >= expected_shell_panels
			and int(shell_validation.get("closed_sections", 0)) >= 3
			and int(shell_validation.get("internal_rails", 0)) >= maxi(station_count - 1, 2)
			and int(shell_validation.get("rack_rails", 0)) >= 2,
			"%s shell is closed, outward-facing, multi-station, and internally railed." % hull_id
		)
		_check(
			bool(module_validation.get("valid", false)) and module_validation.get("errors", []).is_empty(),
			"%s regenerated modules do not overlap." % hull_id
		)
		var compiled: Dictionary = BlueprintCompilerScript.compile(first, {
			"config": Catalog.shipbuilding,
			"components": Catalog.components
		})
		var stats: Dictionary = compiled.get("stats", {})
		var load_result: Dictionary = compiled.get("load_result", {})
		var panel_metrics: Dictionary = (compiled.get("geometry", {}) as Dictionary).get("panel_metrics", {})
		var station_positions: Array = template.get("station_positions", [])
		var hull_center_x := (float(station_positions[0]) + float(station_positions[station_positions.size() - 1])) * 0.5
		var combat_hull_center := PanelSystemScript.graph_to_combat_vector(Vector3(hull_center_x, 0.0, 0.0))
		var compiled_normals_outward := not panel_metrics.is_empty()
		# A hull with pods is several closed shells, so outwardness is measured
		# against the centre of the shell the panel belongs to.
		var max_width_scale := 0.0
		for raw_section in template.get("cross_sections", []):
			max_width_scale = maxf(max_width_scale, float((raw_section as Dictionary).get("width_scale", 1.0)))
		var main_half_width := float(template.get("shell_half_width", 0.0)) * max_width_scale
		var shell_centers: Array[Vector3] = [combat_hull_center]
		var shell_extents: Array[float] = [main_half_width + 0.5]
		for raw_pod in template_pods:
			var pod: Dictionary = raw_pod
			var pod_half_width := float(pod.get("half_width", 0.0))
			var pod_z := float(int(pod.get("side", 1))) * (main_half_width + float(pod.get("gap", 0.0)) + pod_half_width)
			shell_centers.append(PanelSystemScript.graph_to_combat_vector(Vector3(hull_center_x, 0.0, pod_z)))
			shell_extents.append(pod_half_width + 0.5)
		for raw_panel in first.get("panels", []):
			if not (raw_panel is Dictionary) or not bool((raw_panel as Dictionary).get("shell", false)):
				continue
			var metric: Dictionary = panel_metrics.get(str((raw_panel as Dictionary).get("id", "")), {})
			var normal: Vector3 = metric.get("normal", Vector3.ZERO)
			var center: Vector3 = metric.get("center", Vector3.ZERO)
			if metric.is_empty() or normal.length_squared() <= 0.000001:
				compiled_normals_outward = false
				continue
			var shell_center := combat_hull_center
			for shell_index in range(shell_centers.size()):
				if absf(center.x - (shell_centers[shell_index] as Vector3).x) <= float(shell_extents[shell_index]):
					shell_center = shell_centers[shell_index]
					break
			if normal.dot(center - shell_center) <= 0.0:
				compiled_normals_outward = false
		_check(
			compiled_normals_outward,
			"%s compiled shell panel normals all face outward." % hull_id
		)
		var thrust_sources: Array = load_result.get("thrust_sources", [])
		var expected_engines := 0
		for raw_component_id in template.get("stock_loadout", []):
			if str((Catalog.components.get(str(raw_component_id), {}) as Dictionary).get("category", "")) == "engine":
				expected_engines += 1
		var all_sources_forward := thrust_sources.size() == expected_engines and expected_engines > 0
		for raw_source in thrust_sources:
			var vector: Vector3 = (raw_source as Dictionary).get("vector", Vector3.ZERO)
			var direction: Vector3 = (raw_source as Dictionary).get("direction", Vector3.ZERO)
			if vector.x <= 0.0 or absf(vector.y) > 0.001 or absf(vector.z) > 0.001 or direction.distance_to(Vector3.RIGHT) > 0.001:
				all_sources_forward = false
		var total_thrust: Vector3 = load_result.get("total_thrust_vector", Vector3.ZERO)
		var off_axis_warning := _runtime_find_warning(load_result.get("warnings", []), "Engine mount(s) off-axis")
		_check(
			all_sources_forward and total_thrust.x > 0.0 and absf(total_thrust.y) < 0.001 and absf(total_thrust.z) < 0.001
			and load_result.get("off_axis_engines", []).is_empty() and off_axis_warning.is_empty(),
			"%s stock engines report forward +x thrust without off-axis mount warnings." % hull_id
		)
		_check(
			float(stats.get("delta_v", 0.0)) > 0.0,
			"%s generated stock loadout has positive delta-v." % hull_id
		)
		var resolved_modules: Array[Dictionary] = ModuleMountSystemScript.resolve_modules(first, Catalog.components, Catalog.shipbuilding)
		var resolved_engines: Array[Dictionary] = []
		for entry in resolved_modules:
			if str(entry.get("category", "")) == "engine":
				resolved_engines.append(entry)
		var orientation_ok := resolved_engines.size() == expected_engines and expected_engines > 0
		for entry in resolved_engines:
			var outward_normal: Vector3 = entry.get("normal", Vector3.ZERO)
			var thrust_direction: Vector3 = entry.get("thrust_direction", Vector3.ZERO)
			var thrust_vector: Vector3 = entry.get("thrust_vector", Vector3.ZERO)
			if outward_normal.distance_to(Vector3.LEFT) > 0.001 or thrust_direction.distance_to(Vector3.RIGHT) > 0.001 or thrust_vector.x <= 0.0:
				orientation_ok = false
		_check(
			orientation_ok,
			"%s generated stern engines keep outward -x surface normals but thrust +x." % hull_id
		)
		if hull_id == "kestrel_corvette":
			var max_beam := 0.0
			for raw_node in first.get("nodes", []):
				var position := SkeletonGraph.array_to_vector((raw_node as Dictionary).get("pos", []))
				max_beam = maxf(max_beam, absf(position.z) * 2.0)
			_check(
				absf(max_beam - 2.7) < 0.01 and max_beam <= 3.0 + 0.0001,
				"Kestrel beam is 2.7 units and stays within its declared 3.0-unit width."
			)
	_check(
		not invalid_template.is_empty() and not HullTemplateGeneratorScript.validate_template_schema(invalid_template, Catalog.shipbuilding).is_empty(),
		"Template schema validation rejects removed or unknown fields."
	)
	var legacy_source := {
		"version": BlueprintSerializer.CURRENT_VERSION,
		"hull_class": "kestrel_corvette",
		"nodes": [
			_runtime_network_node("core", 0.0, 0.0),
			_runtime_network_node("n001", 2.0, 0.0),
			_runtime_network_node("n002", 2.0, 1.0)
		],
		"edges": [],
		"panels": [],
		"modules": [
			{"id": "m000", "node": "n001", "host_type": "node", "host_id": "n001", "type": "ion_drive", "normal": [1.0, 0.0, 0.0]},
			{"id": "m001", "node": "n002", "host_type": "node", "host_id": "n002", "type": "ion_drive", "normal": [-1.0, 0.0, 0.0]}
		],
		"links": []
	}
	var legacy_resolved: Array[Dictionary] = ModuleMountSystemScript.resolve_modules(legacy_source, Catalog.components, Catalog.shipbuilding)
	var legacy_forward: Dictionary = _entry_by_id(legacy_resolved, "m000")
	var legacy_reverse: Dictionary = _entry_by_id(legacy_resolved, "m001")
	var ion_thrust := float((Catalog.components.get("ion_drive", {}) as Dictionary).get("thrust", 0.0))
	_check(
		str(legacy_forward.get("exposure", "")).is_empty()
		and (legacy_forward.get("normal", Vector3.ZERO) as Vector3).distance_to(Vector3.RIGHT) < 0.001
		and (legacy_forward.get("thrust_vector", Vector3.ZERO) as Vector3).distance_to(Vector3.RIGHT * ion_thrust) < 0.01,
		"Legacy node-mounted engines keep direct normal-based +x thrust."
	)
	_check(
		str(legacy_reverse.get("exposure", "")).is_empty()
		and (legacy_reverse.get("thrust_vector", Vector3.ZERO) as Vector3).distance_to(Vector3.LEFT * ion_thrust) < 0.01,
		"Legacy node-mounted engines are not inverted without through-hull exposure."
	)

func _run_theme_token_checks() -> void:
	var theme: Theme = UiKit.make_theme()
	var button_normal := theme.get_stylebox("normal", "Button") as StyleBoxFlat
	_check(
		theme.get_color("font_color", "Label").is_equal_approx(PaletteData.color("ui.text"))
		and button_normal != null
		and button_normal.bg_color.is_equal_approx(PaletteData.color("ui.panel.alt"))
		and button_normal.border_color.is_equal_approx(PaletteData.color("ui.border"))
		and UiKit.COL_ACCENT.is_equal_approx(PaletteData.color("ui.accent"))
		and ShipVisualBuilderScript.team_color(Catalog.shipbuilding, 0).is_equal_approx(PaletteData.color("ship.team.player"))
		and ShipVisualBuilderScript.team_color(Catalog.shipbuilding, 1).is_equal_approx(PaletteData.color("ship.team.enemy")),
		"Runtime theme, UI accent, text, and ship team colors resolve directly from palette tokens."
	)
	var stylebox_count := 0
	var rounded_styleboxes := 0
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
				rounded_styleboxes += 1
	_check(
		stylebox_count >= 40 and rounded_styleboxes == 0,
		"Every Theme StyleBoxFlat uses squared corners (checked %d styleboxes, %d rounded)." % [stylebox_count, rounded_styleboxes]
	)
	var button_focus := theme.get_stylebox("focus", "Button") as StyleBoxFlat
	var required_states := {
		"Button": ["normal", "hover", "pressed", "disabled", "focus"],
		"OptionButton": ["normal", "hover", "pressed", "disabled", "focus"],
		"PopupMenu": ["panel", "hover"],
		"ItemList": ["panel", "selected", "selected_focus", "hovered"],
		"TabBar": ["tab_selected", "tab_unselected", "tab_hovered", "tab_focus"],
		"TabContainer": ["tab_selected", "tab_focus", "panel"],
		"PanelContainer": ["panel"]
	}
	var states_ok := true
	for raw_type in required_states.keys():
		var type_name := str(raw_type)
		for raw_state in required_states[raw_type]:
			states_ok = states_ok and theme.has_stylebox(str(raw_state), type_name)
	_check(
		states_ok
		and button_focus != null
		and button_focus.border_width_left == 2 and button_focus.border_width_top == 2
		and button_focus.border_color.is_equal_approx(PaletteData.color("ui.accent"))
		and not button_focus.draw_center
		and get_tree().root.theme == theme,
		"Theme defines squared 2px accent focus rings and full button/popup/list/tab/panel state coverage, applied at the tree root."
	)

func _run_shipyard_presentation_checks(shipyard, editor: ShipyardEditor) -> void:
	var dock_config: Dictionary = DryDockBuilderScript.load_config()
	var camera_settings: Dictionary = dock_config.get("camera", {})
	var camera: ShipyardCamera = editor._camera
	var hero_yaw := deg_to_rad(float(camera_settings.get("hero_yaw_deg", 43.0)))
	var hero_pitch := deg_to_rad(float(camera_settings.get("hero_pitch_deg", 20.0)))
	var camera_offset := camera.global_position - camera.target
	_check(
		camera != null and camera.current
		and camera.projection == Camera3D.PROJECTION_PERSPECTIVE
		and editor.get_camera_preset() == "hero"
		and absf(camera.yaw - hero_yaw) < 0.02 and absf(camera.pitch - hero_pitch) < 0.02
		and camera_offset.y > 0.1 and absf(camera_offset.x) > 0.1 and camera_offset.z > 0.1
		and camera._fit_active and camera._fit_include_dock,
		"Shipyard defaults to a fitted 3/4 perspective hero camera that includes the dry dock."
	)
	var dock_result: Dictionary = editor.get_dry_dock_result()
	var dock_bounds: AABB = dock_result.get("dock_bounds", AABB())
	var max_primitives := int(dock_config.get("limits", {}).get("max_primitives", 0))
	_check(
		editor._dry_dock_host.get_child_count() > 0
		and editor._dry_dock_host.get_parent() == editor._world_root
		and not editor._camera.is_ancestor_of(editor._dry_dock_host)
		and int(dock_result.get("primitive_count", 0)) > 0
		and int(dock_result.get("primitive_count", 0)) <= max_primitives
		and int(dock_result.get("counts", {}).get("cradle", 0)) > 0
		and int(dock_result.get("counts", {}).get("gantry", 0)) > 0
		and int(dock_result.get("counts", {}).get("lights", 0)) >= 1
		and dock_bounds.size.x >= editor._ship_bounds_max.x - editor._ship_bounds_min.x,
		"Procedural dry dock is world-attached, stays under its primitive cap, and surrounds the ship bounds."
	)

	editor.set_camera_preset("top")
	var top_ok := camera.projection == Camera3D.PROJECTION_ORTHOGONAL and editor.get_camera_preset() == "top" and absf(camera.pitch - PI * 0.5) < 0.02
	editor.set_camera_preset("side")
	var side_ok := camera.projection == Camera3D.PROJECTION_ORTHOGONAL and editor.get_camera_preset() == "side" and absf(camera.pitch) < 0.02
	editor.set_camera_preset("front")
	var front_ok := camera.projection == Camera3D.PROJECTION_ORTHOGONAL and editor.get_camera_preset() == "front" and absf(camera.yaw - PI * 0.5) < 0.02
	editor.set_camera_preset("hero")
	_check(
		top_ok and side_ok and front_ok and editor.get_camera_preset() == "hero"
		and camera.projection == Camera3D.PROJECTION_PERSPECTIVE and camera._fit_active,
		"Top, side, and front orthographic presets work and Hero restores the perspective shot."
	)

	var yaw_before := camera.yaw
	var distance_before := camera.distance
	editor.orbit_camera(24.0, -8.0)
	var orbit_ok := not is_equal_approx(camera.yaw, yaw_before) and editor.get_camera_preset() == "custom" and not camera._fit_active
	var target_before := camera.target
	editor.pan_camera(40.0, 10.0)
	var pan_ok := not camera.target.is_equal_approx(target_before)
	editor.zoom_camera(1.0)
	var zoom_ok := camera.distance < distance_before
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	_check(
		orbit_ok and pan_ok and zoom_ok and editor.get_camera_preset() == "hero" and camera._fit_active,
		"Shipyard orbit, pan, zoom, and fit-to-design camera controls update the camera state."
	)

	var dry_dock_key := InputEventKey.new()
	dry_dock_key.keycode = KEY_D
	dry_dock_key.pressed = true
	shipyard._unhandled_key_input(dry_dock_key)
	var dock_check: CheckBox = editor._layer_toggles.get("dock", null) as CheckBox
	var dock_off_ok: bool = not editor.is_dry_dock_enabled() and not editor._dry_dock_host.visible and dock_check != null and not dock_check.button_pressed
	shipyard._unhandled_key_input(dry_dock_key)
	editor.fit_camera_to_design()
	_check(
		dock_off_ok and editor.is_dry_dock_enabled() and editor._dry_dock_host.visible
		and dock_check != null and dock_check.button_pressed,
		"Dry Dock hotkey D toggles the dock layer off and back on while keeping the cradle world-attached."
	)

func _run_placement_depth_input_checks(shipyard, editor: ShipyardEditor) -> void:
	editor.set_work_plane(ShipyardEditor.WORK_PLANE_FRONT)
	editor.set_depth_offset(0.0)
	editor.set_tool(ShipyardEditor.TOOL_PANEL)
	var screen_position: Vector2 = editor._viewport_container.size * 0.5
	var right_press := InputEventMouseButton.new()
	right_press.button_index = MOUSE_BUTTON_RIGHT
	right_press.pressed = true
	right_press.position = screen_position
	editor._on_viewport_input(right_press)
	var camera_distance_before_depth: float = editor._camera.distance
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	wheel_up.position = screen_position
	wheel_up.button_mask = MOUSE_BUTTON_MASK_RIGHT
	editor._on_viewport_input(wheel_up)
	var depth_after_up: float = editor.depth_offset
	var preview_after_up: Dictionary = editor.get_placement_preview_state()
	var preview_position_up: Vector3 = preview_after_up.get("position", Vector3.ZERO)
	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	wheel_down.position = screen_position
	wheel_down.button_mask = MOUSE_BUTTON_MASK_RIGHT
	editor._on_viewport_input(wheel_down)
	var right_release := InputEventMouseButton.new()
	right_release.button_index = MOUSE_BUTTON_RIGHT
	right_release.pressed = false
	right_release.position = screen_position
	editor._on_viewport_input(right_release)
	var depth_gesture_ok := (
		absf(depth_after_up - editor.grid_unit) < 0.001
		and absf(preview_position_up.z - depth_after_up) < 0.001
		and absf(editor.depth_offset) < 0.001
		and is_equal_approx(editor._camera.distance, camera_distance_before_depth)
		and is_equal_approx(float(shipyard._depth_spin.value), editor.depth_offset)
		and str(preview_after_up.get("tool", "")) == ShipyardEditor.TOOL_PANEL
	)
	var plain_camera_distance: float = editor._camera.distance
	var plain_wheel := InputEventMouseButton.new()
	plain_wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	plain_wheel.pressed = true
	plain_wheel.position = screen_position
	editor._on_viewport_input(plain_wheel)
	var plain_zoom_ok := (
		editor._camera.distance < plain_camera_distance
		and absf(editor.depth_offset) < 0.001
	)
	var yaw_before_orbit_drag: float = editor._camera.yaw
	var orbit_press := InputEventMouseButton.new()
	orbit_press.button_index = MOUSE_BUTTON_RIGHT
	orbit_press.pressed = true
	orbit_press.position = screen_position
	editor._on_viewport_input(orbit_press)
	var orbit_motion := InputEventMouseMotion.new()
	orbit_motion.position = screen_position + Vector2(18.0, 0.0)
	orbit_motion.relative = Vector2(18.0, 0.0)
	editor._on_viewport_input(orbit_motion)
	editor._on_viewport_input(right_release)
	var orbit_drag_ok := not is_equal_approx(editor._camera.yaw, yaw_before_orbit_drag)
	editor.cancel_placement()
	editor.set_depth_offset(0.0)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	_check(
		depth_gesture_ok and plain_zoom_ok and orbit_drag_ok,
		"RMB + wheel steps placement depth along Z and refreshes the panel preview, while plain wheel zoom and RMB-drag orbit remain intact."
	)

func _run_dry_dock_runtime_checks(shipyard, editor: ShipyardEditor) -> void:
	var dock_config: Dictionary = DryDockBuilderScript.load_config()
	var expected_model := str(dock_config.get("model_id", ""))
	var expected_rig: AABB = DryDockBuilderScript.get_rig_bounds(dock_config)
	var animation_duration := DryDockBuilderScript.get_work_animation_duration(dock_config)
	var dock_instance = editor.get_dry_dock_instance()
	var dock_instance_id: int = int(dock_instance.get_instance_id()) if dock_instance != null else 0

	shipyard._select_hull("kestrel_corvette")
	var kestrel_animating: bool = editor._dry_dock_instance.is_animating()
	editor.settle_dry_dock_animation()
	await get_tree().process_frame
	var kestrel_plan: Dictionary = editor.get_dry_dock_result().duplicate(true)
	var kestrel_poses := _fixture_snapshot(editor)
	var kestrel_extents: Vector3 = kestrel_plan.get("ship_extents", Vector3.ZERO)
	var kestrel_count := int(kestrel_plan.get("counts", {}).get("cradle", 0))
	var kestrel_span := _end_stop_span(kestrel_plan)
	var kestrel_clamp_span := _clamp_x_span(kestrel_plan)
	var kestrel_arms_clear := _clamp_arms_geometry_ok(kestrel_plan)
	var kestrel_signature := str(kestrel_plan.get("signature", ""))
	var kestrel_model := str(kestrel_plan.get("model_id", ""))
	var kestrel_rig: AABB = kestrel_plan.get("rig_bounds", AABB())
	var kestrel_same_instance: bool = editor.get_dry_dock_instance() != null \
		and editor.get_dry_dock_instance().get_instance_id() == dock_instance_id
	var kestrel_cradle_pose: Dictionary = {}
	for raw_fixture in kestrel_plan.get("fixtures", []):
		if raw_fixture is Dictionary and str((raw_fixture as Dictionary).get("id", "")) == "cradle_00":
			kestrel_cradle_pose = (raw_fixture as Dictionary).get("pose", {})
			break

	shipyard._select_hull("leviathan_destroyer")
	var leviathan_animating: bool = editor._dry_dock_instance.is_animating()
	var leviathan_live_pose: Dictionary = editor.get_fixture_pose("cradle_00", false)
	var leviathan_live_pad: Vector3 = leviathan_live_pose.get("pad_center", Vector3.ZERO)
	var kestrel_cradle_pad: Vector3 = kestrel_cradle_pose.get("pad_center", Vector3.ZERO)
	var leviathan_live_matches_start: bool = leviathan_live_pad.is_equal_approx(kestrel_cradle_pad)
	editor.settle_dry_dock_animation()
	await get_tree().process_frame
	var leviathan_plan: Dictionary = editor.get_dry_dock_result().duplicate(true)
	var leviathan_extents: Vector3 = leviathan_plan.get("ship_extents", Vector3.ZERO)
	var leviathan_count := int(leviathan_plan.get("counts", {}).get("cradle", 0))
	var leviathan_span := _end_stop_span(leviathan_plan)
	var leviathan_clamp_span := _clamp_x_span(leviathan_plan)
	var leviathan_arms_clear := _clamp_arms_geometry_ok(leviathan_plan)
	var leviathan_rig: AABB = leviathan_plan.get("rig_bounds", AABB())
	var leviathan_model := str(leviathan_plan.get("model_id", ""))
	var leviathan_same_instance: bool = editor.get_dry_dock_instance() != null \
		and editor.get_dry_dock_instance().get_instance_id() == dock_instance_id
	var leviathan_target_pose: Dictionary = {}
	for raw_fixture in leviathan_plan.get("fixtures", []):
		if raw_fixture is Dictionary and str((raw_fixture as Dictionary).get("id", "")) == "cradle_00":
			leviathan_target_pose = (raw_fixture as Dictionary).get("pose", {})
			break
	var leviathan_settled_pose: Dictionary = editor.get_fixture_pose("cradle_00", true)
	var leviathan_settled_pad: Vector3 = leviathan_settled_pose.get("pad_center", Vector3.ZERO)
	var leviathan_target_pad: Vector3 = leviathan_target_pose.get("pad_center", Vector3.ZERO)
	var leviathan_moved: bool = leviathan_settled_pad.is_equal_approx(leviathan_target_pad) \
		and not leviathan_settled_pad.is_equal_approx(kestrel_cradle_pad)
	_check(
		kestrel_animating and leviathan_animating
		and animation_duration >= 0.3 and animation_duration <= 0.5
		and leviathan_live_matches_start and leviathan_moved,
		"Hull switch animates fixture poses over the configured 0.3-0.5 s window instead of jumping in one frame."
	)

	shipyard._select_hull("kestrel_corvette")
	editor.settle_dry_dock_animation()
	await get_tree().process_frame
	var return_plan: Dictionary = editor.get_dry_dock_result().duplicate(true)
	var return_poses := _fixture_snapshot(editor)
	var return_same_instance: bool = editor.get_dry_dock_instance() != null \
		and editor.get_dry_dock_instance().get_instance_id() == dock_instance_id
	var return_signature := str(return_plan.get("signature", ""))
	_check(
		kestrel_same_instance and leviathan_same_instance and return_same_instance
		and editor._dry_dock_host.get_child_count() == 1
		and kestrel_model == expected_model and leviathan_model == expected_model
		and str(return_plan.get("model_id", "")) == expected_model
		and kestrel_rig.position.is_equal_approx(expected_rig.position)
		and kestrel_rig.size.is_equal_approx(expected_rig.size)
		and leviathan_rig.position.is_equal_approx(expected_rig.position)
		and leviathan_rig.size.is_equal_approx(expected_rig.size),
		"One persistent dry-dock prefab instance and fixed rig bounds serve Kestrel, Leviathan, and the return switch."
	)
	_check(
		kestrel_extents.x < leviathan_extents.x
		and leviathan_span > kestrel_span + 0.5
		and leviathan_clamp_span > kestrel_clamp_span + 0.5
		and leviathan_count > kestrel_count,
		"Leviathan extends the clamps, end stops, and cradle count beyond Kestrel under the same rig."
	)
	_check(
		kestrel_arms_clear and leviathan_arms_clear
		and int(kestrel_plan.get("geometry_box_count", 0)) > 0
		and int(leviathan_plan.get("geometry_box_count", 0)) > 0,
		"Clamp arms use each ship's real cross-section geometry and stay outside the hull through their full shoulder-elbow-jaw path."
	)
	_check(
		return_signature == kestrel_signature
		and _fixture_snapshots_equal(kestrel_poses, return_poses),
		"Returning to Kestrel reproduces identical settled fixture positions and plan signature."
	)

	var orbital = editor.get_orbital_environment()
	var world_env: WorldEnvironment = orbital.get_world_environment() if orbital != null else null
	var planet: MeshInstance3D = orbital.get_planet() if orbital != null else null
	var atmosphere: MeshInstance3D = orbital.get_atmosphere() if orbital != null else null
	var key_light: DirectionalLight3D = orbital.get_key_light() if orbital != null else null
	var fill_light: DirectionalLight3D = orbital.get_fill_light() if orbital != null else null
	_check(
		world_env != null and world_env.environment != null and world_env.environment.sky != null
		and planet != null and planet.visible and planet.scale.x > 0.0
		and atmosphere != null and atmosphere.visible
		and key_light != null and fill_light != null
		and key_light.light_energy > fill_light.light_energy
		and key_light.shadow_enabled,
		"Orbital environment supplies a star sky, lit planet, atmosphere shell, key sun, and cool fill."
	)

	shipyard._select_hull("bastion_frigate")
	editor.settle_dry_dock_animation()
	await get_tree().process_frame

func _run_placement_preview_runtime_checks(shipyard, editor: ShipyardEditor) -> void:
	if editor.read_only or editor.design == null:
		_check(false, "Shipyard design is editable for placement-preview checks.")
		return
	var dock_config: Dictionary = DryDockBuilderScript.load_config()
	var preview_config: Dictionary = DryDockBuilderScript.config_dictionary(dock_config, "placement", "dry_dock")
	var colors: Dictionary = DryDockBuilderScript.config_dictionary(preview_config, "colors", "dry_dock.placement")
	var valid_color := PaletteData.resolve_required(
		DryDockBuilderScript.config_string(colors, "valid", "dry_dock.placement.colors"),
		"dry_dock.placement.colors.valid"
	)
	var warning_color := PaletteData.resolve_required(
		DryDockBuilderScript.config_string(colors, "warning", "dry_dock.placement.colors"),
		"dry_dock.placement.colors.warning"
	)
	var invalid_color := PaletteData.resolve_required(
		DryDockBuilderScript.config_string(colors, "invalid", "dry_dock.placement.colors"),
		"dry_dock.placement.colors.invalid"
	)
	var ghost_alpha := editor._placement_ghost_alpha
	var snap_dot_count := DryDockBuilderScript.config_int(preview_config, "snap_dot_count", "dry_dock.placement")

	editor.set_tool(ShipyardEditor.TOOL_NODE)
	var valid_preview: Dictionary = editor.preview_at_world_position(Vector3(3.5, 0.5, editor.depth_offset), {})
	var preview_material: StandardMaterial3D = editor._placement_preview_material
	var preview_mesh: MeshInstance3D = editor._placement_preview_mesh
	var dots_visible := editor._placement_preview_dots.size() == snap_dot_count
	for dot in editor._placement_preview_dots:
		dots_visible = dots_visible and dot.visible
	var valid_ok := (
		str(valid_preview.get("validity", "")) == "valid"
		and (valid_preview.get("color", Color.BLACK) as Color).is_equal_approx(valid_color)
		and bool(valid_preview.get("visible", false))
		and int(valid_preview.get("snap_dots", 0)) == snap_dot_count
		and dots_visible and preview_mesh != null and preview_mesh.visible
		and preview_material != null
		and preview_material.albedo_color.is_equal_approx(PaletteData.with_alpha(valid_color, ghost_alpha))
	)

	var core_pos := SkeletonGraph.array_to_vector(editor._graph.get_node("core").get("pos", []))
	var blocked_preview: Dictionary = editor.preview_at_world_position(core_pos, {})
	var blocked_ok := (
		str(blocked_preview.get("validity", "")) == "invalid"
		and (blocked_preview.get("color", Color.BLACK) as Color).is_equal_approx(invalid_color)
		and preview_material.albedo_color.is_equal_approx(PaletteData.with_alpha(invalid_color, ghost_alpha))
	)
	var warning_color_ok: bool = editor._placement_color_for("warning").is_equal_approx(warning_color)

	editor.set_tool(ShipyardEditor.TOOL_PANEL)
	var invalid_preview: Dictionary = editor.preview_at_world_position(Vector3.ZERO, {})
	var invalid_ok := (
		str(invalid_preview.get("validity", "")) == "invalid"
		and (invalid_preview.get("color", Color.BLACK) as Color).is_equal_approx(invalid_color)
		and preview_material.albedo_color.is_equal_approx(PaletteData.with_alpha(invalid_color, ghost_alpha))
	)
	_check(
		valid_ok and blocked_ok and invalid_ok and warning_color_ok,
		"Placement preview ghost and snap dots render with valid and blocked palette colors, with warning mapping preserved."
	)

	var fixtures_cfg: Dictionary = DryDockBuilderScript.config_dictionary(dock_config, "fixtures", "dry_dock")
	var work_cfg: Dictionary = DryDockBuilderScript.config_dictionary(fixtures_cfg, "work_area", "dry_dock.fixtures")
	var retract_radius := DryDockBuilderScript.config_float(work_cfg, "retract_radius", "dry_dock.fixtures.work_area")
	var plan: Dictionary = editor.get_dry_dock_result()
	var work_node_id := ""
	var work_node_pos := Vector3.ZERO
	var work_fixture_id := ""
	var best_distance := INF
	for raw_node in editor._graph.nodes:
		var node: Dictionary = raw_node
		var node_id := str(node.get("id", ""))
		var node_pos := SkeletonGraph.array_to_vector(node.get("pos", []))
		for raw_fixture in plan.get("fixtures", []):
			var fixture: Dictionary = raw_fixture
			var kind := str(fixture.get("kind", ""))
			var clamped_anchor := _fixture_anchor_for_pose(kind, fixture.get("clamped", {}))
			var retracted_anchor := _fixture_anchor_for_pose(kind, fixture.get("retracted_pose", {}))
			if clamped_anchor == Vector3.ZERO or retracted_anchor == Vector3.ZERO:
				continue
			var clamped_distance := Vector2(clamped_anchor.x - node_pos.x, clamped_anchor.y - node_pos.y).length()
			var retracted_distance := Vector2(retracted_anchor.x - node_pos.x, retracted_anchor.y - node_pos.y).length()
			if clamped_distance > retract_radius * 0.92 or retracted_distance > retract_radius * 0.92:
				continue
			if retracted_distance < best_distance:
				best_distance = retracted_distance
				work_node_id = node_id
				work_node_pos = node_pos
				work_fixture_id = str(fixture.get("id", ""))

	editor.set_tool(ShipyardEditor.TOOL_MODULE)
	editor.selected_module_type = "pulse_laser"
	var mount_preview: Dictionary = editor.preview_at_world_position(
		work_node_pos, {"type": "node", "id": work_node_id}
	)
	var retracted_ok: bool = (
		not work_fixture_id.is_empty()
		and str(mount_preview.get("validity", "")) == "valid"
		and editor.is_placement_work_active()
		and editor.is_fixture_retracted(work_fixture_id)
		and editor.are_nearby_fixtures_retracted(work_node_pos)
		and bool(editor._dry_dock_instance.is_animating())
	)
	var module_count_before := int(shipyard._stats.get("module_count", 0))
	var mounted: Dictionary = editor.mount_module(work_node_id, "pulse_laser", "+x")
	var new_plan: Dictionary = editor.get_dry_dock_result()
	var clamped_after_mount := false
	for raw_fixture in new_plan.get("fixtures", []):
		if raw_fixture is Dictionary and str((raw_fixture as Dictionary).get("id", "")) == work_fixture_id:
			clamped_after_mount = not bool((raw_fixture as Dictionary).get("is_retracted", true))
			break
	var re_clamp_animating: bool = editor._dry_dock_instance.is_animating()
	editor.settle_dry_dock_animation()
	var settled_after_mount: Dictionary = editor.get_fixture_pose(work_fixture_id, true)
	var re_clamped_ok := (
		not mounted.is_empty()
		and int(shipyard._stats.get("module_count", 0)) == module_count_before + 1
		and not editor.is_placement_work_active()
		and editor.get_placement_preview_state().is_empty()
		and clamped_after_mount and re_clamp_animating
		and not bool(settled_after_mount.get("retracted", true))
	)
	_check(
		retracted_ok and re_clamped_ok,
		"Placement preview near a fixture retracts it, and completing the module mount re-clamps it with animation."
	)
	editor.undo()
	await get_tree().process_frame
	_check(
		int(shipyard._stats.get("module_count", 0)) == module_count_before,
		"Undoing the verification module restores the pre-placement design."
	)

func _run_shipyard_foundation_runtime_checks(shipyard, editor: ShipyardEditor) -> void:
	if editor.read_only or editor.design == null:
		_check(false, "Shipyard design is editable for foundation runtime checks.")
		return
	editor.cancel_placement()
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	var core_id := MaterialLibrary.get_core_node_id(Catalog.shipbuilding)
	editor.select_object("node", core_id)
	var selection_type_before := editor.selection_type
	var selection_id_before := editor.selection_id
	var fingerprint_before := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var revision_before := editor.get_document_revision()
	var undo_before := editor._command_stack.undo_depth()

	var catalog_entries: Array[PartDefinition] = Catalog.get_part_definitions(false)
	var tray_keys_ok: bool = shipyard._parts_tray_buttons.size() == catalog_entries.size() and catalog_entries.size() == 41
	var catalog_selection_ok := true
	var selection_cancel_ok := true
	var catalog_errors: Array[String] = []
	for definition in catalog_entries:
		var group_key := "module"
		var expected_tool := ShipyardEditor.TOOL_MODULE
		if definition.category == "girder":
			group_key = "girder"
			expected_tool = ShipyardEditor.TOOL_EDGE
		elif definition.category == "panel":
			group_key = "material"
			expected_tool = ShipyardEditor.TOOL_PANEL
		var key := "%s:%s" % [group_key, definition.source_id]
		var button = shipyard._parts_tray_buttons.get(key, null)
		if not (button is Button) or (button as Button).disabled:
			tray_keys_ok = false
			catalog_errors.append("missing tray button %s" % key)
			continue
		shipyard._on_tray_part_pressed(group_key, definition.source_id)
		var preview: Dictionary = editor.get_placement_preview_state()
		var preview_meshes: Array[Node] = editor._part_preview_root.find_children("*", "MeshInstance3D", true, false)
		if (
			editor.active_tool != expected_tool
			or str(preview.get("part_id", "")) != definition.id
			or not bool(preview.get("has_part_preview", false))
			or preview_meshes.is_empty()
			or not bool(preview.get("visible", false))
		):
			catalog_selection_ok = false
			catalog_errors.append("%s tool=%s part=%s preview=%s meshes=%d" % [
				definition.id, editor.active_tool, str(preview.get("part_id", "")),
				str(preview.get("has_part_preview", false)), preview_meshes.size()
			])
		var cancelled: bool = editor.cancel_placement()
		if (
			not cancelled or editor.active_tool != ShipyardEditor.TOOL_SELECT
			or not editor.get_placement_preview_state().is_empty()
			or editor.selection_type != selection_type_before or editor.selection_id != selection_id_before
		):
			selection_cancel_ok = false
	_check(tray_keys_ok and catalog_selection_ok, "Every catalog choice resolves to its real part preview and expected placement tool: %s" % str(catalog_errors))
	_check(
		selection_cancel_ok
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == fingerprint_before
		and editor.get_document_revision() == revision_before
		and editor._command_stack.undo_depth() == undo_before,
		"Escape/cancel returns to selection mode, preserves selection, and leaves blueprint and undo history untouched."
	)

	editor.set_tool(ShipyardEditor.TOOL_NODE)
	shipyard._depth_spin.value = 0.5
	editor.set_depth_offset(0.5)
	var plane_ok := true
	var plane_details: Array[String] = []
	for plane_name in [ShipyardEditor.WORK_PLANE_FRONT, ShipyardEditor.WORK_PLANE_FLOOR, ShipyardEditor.WORK_PLANE_SIDE]:
		var index := _option_index_by_metadata(shipyard._work_plane_option, plane_name)
		if index < 0:
			plane_ok = false
			plane_details.append("missing option %s" % plane_name)
			continue
		shipyard._on_work_plane_selected(index)
		var preview: Dictionary = editor.preview_at_world_position(Vector3(1.2, 1.2, 1.2), {})
		var position: Vector3 = preview.get("position", Vector3.ZERO)
		var axis_label_ok := false
		var plane_value_ok := false
		match plane_name:
			ShipyardEditor.WORK_PLANE_FLOOR:
				axis_label_ok = shipyard._depth_label.text.contains("(Y)")
				plane_value_ok = absf(position.y - 0.5) < 0.001
			ShipyardEditor.WORK_PLANE_SIDE:
				axis_label_ok = shipyard._depth_label.text.contains("(X)")
				plane_value_ok = absf(position.x - 0.5) < 0.001
			_:
				axis_label_ok = shipyard._depth_label.text.contains("(Z)")
				plane_value_ok = absf(position.z - 0.5) < 0.001
		if editor.work_plane != plane_name or not bool(preview.get("visible", false)) or not axis_label_ok or not plane_value_ok:
			plane_ok = false
			plane_details.append("%s pos=%s label=%s" % [plane_name, str(position), shipyard._depth_label.text])
	editor.cancel_placement()
	var front_index := _option_index_by_metadata(shipyard._work_plane_option, ShipyardEditor.WORK_PLANE_FRONT)
	shipyard._depth_spin.value = 0.0
	if front_index >= 0:
		shipyard._on_work_plane_selected(front_index)
	editor.set_depth_offset(0.0)
	_check(plane_ok, "Construction work planes switch the depth axis, label, and snapped preview plane: %s" % str(plane_details))
	# Transactional edits: preview, selection, and camera never touch undo or dirty state.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.mark_saved()
	shipyard._update_dirty_state()
	var saved_fingerprint := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var saved_revision := editor.get_document_revision()
	var saved_undo_depth := editor._command_stack.undo_depth()
	var screen_dirty_baseline := bool(shipyard._dirty)
	var non_mutating_ok: bool = not editor.is_document_dirty() and bool(shipyard._dirty) == screen_dirty_baseline
	editor.set_tool(ShipyardEditor.TOOL_NODE)
	editor.preview_at_world_position(Vector3(1.0, 1.0, 0.0), {})
	editor.preview_at_world_position(Vector3(2.0, 1.0, 0.0), {})
	editor.cancel_placement()
	editor.select_object("node", core_id)
	editor.orbit_camera(18.0, -6.0)
	editor.pan_camera(30.0, 8.0)
	editor.zoom_camera(0.6)
	editor.set_camera_preset("hero")
	editor.fit_camera_to_design()
	shipyard._update_dirty_state()
	non_mutating_ok = (
		non_mutating_ok
		and editor.get_document_revision() == saved_revision
		and editor._command_stack.undo_depth() == saved_undo_depth
		and not editor.is_document_dirty() and bool(shipyard._dirty) == screen_dirty_baseline
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == saved_fingerprint
	)
	_check(non_mutating_ok, "Preview movement, selection, camera moves, and saving markers do not create undo entries or dirty the document.")

	var first_edge_id := str(editor._graph.edges[0].get("id", "")) if not editor._graph.edges.is_empty() else ""
	var invalid_panel_def: PartDefinition = Catalog.get_part_definition("panel:steel")
	var invalid_panel_result: PlacementResult = editor.commit_placement_context(invalid_panel_def, {
		"action": "add_panel",
		"edge_id": first_edge_id,
		"face": "sideways",
		"material_id": "steel",
		"thickness": 0.1
	})
	shipyard._update_dirty_state()
	_check(
		not invalid_panel_result.ok
		and invalid_panel_result.error_codes().has(PlacementRuleEngine.ERR_INVALID_FACE)
		and not invalid_panel_result.message.is_empty()
		and editor.get_document_revision() == saved_revision
		and editor._command_stack.undo_depth() == saved_undo_depth
		and not editor.is_document_dirty() and bool(shipyard._dirty) == screen_dirty_baseline
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == saved_fingerprint,
		"Blocked editor commits explain the rule, mutate nothing, and create no undo entry."
	)

	var module_def: PartDefinition = Catalog.get_part_definition("module:targeting_uplink")
	var modules_before := editor.design.modules.size()
	var visual_before_commit: Dictionary = editor.get_visual_result()
	var visual_root_before: Node = visual_before_commit.get("root", null)
	var commit_revision_before := editor.get_document_revision()
	var commit_undo_before := editor._command_stack.undo_depth()
	var module_result: PlacementResult = editor.commit_placement_context(module_def, {
		"action": "add_module",
		"node_id": core_id,
		"component_id": "targeting_uplink",
		"normal": "-y"
	})
	var visual_after_commit: Dictionary = editor.get_visual_result()
	var visual_counts_after: Dictionary = visual_after_commit.get("counts", {})
	shipyard._update_dirty_state()
	_check(
		module_result.ok and editor.design.modules.size() == modules_before + 1
		and editor.get_document_revision() == commit_revision_before + 1
		and editor._command_stack.undo_depth() == commit_undo_before + 1
		and editor.is_document_dirty() and bool(shipyard._dirty),
		"A valid placement commits one undoable command and marks the document dirty."
	)
	_check(
		visual_after_commit.get("root", null) == visual_root_before
		and int(visual_after_commit.get("reused", 0)) > 0
		and int(visual_after_commit.get("rebuilt", 0)) >= 1
		and int(visual_counts_after.get("girders", -1)) == editor.design.edges.size()
		and int(visual_counts_after.get("panels", -1)) == editor.design.panels.size()
		and int(visual_counts_after.get("modules", -1)) == editor.design.modules.size()
		and int(visual_counts_after.get("joints", -1)) == editor.design.nodes.size(),
		"Incremental commit updates only affected meshes while preserving the existing visual tree and exact part counts."
	)

	var runtime_compiled: Dictionary = shipyard._compiled
	var runtime_stats: Dictionary = runtime_compiled.get("stats", {})
	var direct_stats: Dictionary = ShipCalculator.calculate_design(
		Catalog.get_hull(editor.design.hull_class),
		editor.design,
		Catalog.components,
		Catalog.get_combat_config(),
		Catalog.shipbuilding
	)
	var runtime_geometry: Dictionary = runtime_compiled.get("geometry", {})
	var expected_runtime_geometry: Dictionary = StructuralGeometry.build_metrics(
		editor.design, Catalog.shipbuilding, Catalog.get_combat_config()
	)
	var runtime_document: Dictionary = runtime_compiled.get("document", {})
	_check(
		bool(runtime_compiled.get("ok", false))
		and int(runtime_document.get("version", 0)) == BlueprintSerializer.CURRENT_VERSION
		and absf(float(runtime_stats.get("mass", -1.0)) - float(direct_stats.get("mass", 0.0))) < 0.001
		and absf(float(runtime_stats.get("thrust", -1.0)) - float(direct_stats.get("thrust", 0.0))) < 0.001
		and int(runtime_stats.get("cost", -1)) == int(direct_stats.get("cost", 0))
		and absf(float(runtime_stats.get("max_speed", -1.0)) - float(direct_stats.get("max_speed", 0.0))) < 0.001
		and absf(float(shipyard._stats.get("mass", -1.0)) - float(direct_stats.get("mass", 0.0))) < 0.001
		and str(runtime_geometry) == str(expected_runtime_geometry),
		"Editor compilation, live stats, and structural geometry share the same calculator and geometry stage as combat."
	)

	var undo_ok: bool = editor.undo()
	var visual_after_undo: Dictionary = editor.get_visual_result()
	shipyard._update_dirty_state()
	_check(
		undo_ok and editor.design.modules.size() == modules_before
		and int(visual_after_undo.get("counts", {}).get("modules", -1)) == modules_before
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == saved_fingerprint
		and not editor.is_document_dirty() and bool(shipyard._dirty) == screen_dirty_baseline
		and editor.can_redo(),
		"Undo restores the committed module, visual count, fingerprint, and clean saved state."
	)
	var redo_ok: bool = editor.redo()
	shipyard._update_dirty_state()
	_check(
		redo_ok and editor.design.modules.size() == modules_before + 1
		and editor.is_document_dirty() and bool(shipyard._dirty) and not editor.can_redo(),
		"Redo reapplies the one module command and returns the document to a dirty state."
	)
	editor.undo()
	shipyard._update_dirty_state()

	var nodes_before_girder := editor.design.nodes.size()
	var edges_before_girder := editor.design.edges.size()
	var girder_undo_before := editor._command_stack.undo_depth()
	var girder_revision_before := editor.get_document_revision()
	var girder_def: PartDefinition = Catalog.get_part_definition("girder:truss_strut")
	var girder_result: PlacementResult = editor.commit_placement_context(girder_def, {
		"action": "add_edge",
		"anchor_id": core_id,
		"position": Vector3(0.0, 0.0, 0.5),
		"material_id": "steel",
		"girder_type": "truss_strut"
	})
	var girder_visual: Dictionary = editor.get_visual_result()
	shipyard._update_dirty_state()
	_check(
		girder_result.ok and girder_result.changed_ids.size() == 2
		and editor.design.nodes.size() == nodes_before_girder + 1
		and editor.design.edges.size() == edges_before_girder + 1
		and editor._command_stack.undo_depth() == girder_undo_before + 1
		and editor.get_document_revision() == girder_revision_before + 1
		and int(girder_visual.get("reused", 0)) > 0
		and int(girder_visual.get("counts", {}).get("girders", -1)) == editor.design.edges.size()
		and bool(shipyard._dirty),
		"A girder plus its new endpoint is committed as one transactional undo entry and one incremental visual refresh."
	)
	editor.undo()
	shipyard._update_dirty_state()
	_check(
		editor.design.nodes.size() == nodes_before_girder and editor.design.edges.size() == edges_before_girder
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == saved_fingerprint
		and not editor.is_document_dirty() and bool(shipyard._dirty) == screen_dirty_baseline,
		"Undoing a grouped girder placement removes the endpoint and edge together."
	)

	# Incremental refresh: selection changes rebuild only affected holders; silhouette toggles in place.
	var base_visual: Dictionary = editor.get_visual_result()
	var total_holders := 0
	for count_key in ["girders", "panels", "modules", "links", "joints"]:
		total_holders += int(base_visual.get("counts", {}).get(count_key, 0))
	editor.select_object("node", core_id)
	var selected_visual: Dictionary = editor.get_visual_result()
	_check(
		selected_visual.get("root", null) == visual_root_before
		and int(selected_visual.get("rebuilt", -1)) == 1
		and int(selected_visual.get("reused", -1)) == total_holders - 1,
		"Selection highlight refresh rebuilds only the selected part and reuses every other holder."
	)
	editor.select_object("", "")
	var cleared_visual: Dictionary = editor.get_visual_result()
	editor.set_silhouette_enabled(true)
	var silhouette_on_visual: Dictionary = editor.get_visual_result()
	var silhouette_on_node = editor._visual_root.get_node_or_null("ShipGraphVisuals/ShipVisuals/HullSilhouette")
	editor.set_silhouette_enabled(false)
	var silhouette_off_visual: Dictionary = editor.get_visual_result()
	_check(
		int(cleared_visual.get("rebuilt", -1)) == 1
		and int(silhouette_on_visual.get("rebuilt", -1)) == 1
		and int(silhouette_on_visual.get("reused", -1)) == total_holders
		and int(silhouette_on_visual.get("counts", {}).get("silhouette", 0)) == 1
		and silhouette_on_node != null
		and int(silhouette_off_visual.get("rebuilt", -1)) == 0
		and int(silhouette_off_visual.get("reused", -1)) == total_holders
		and int(silhouette_off_visual.get("counts", {}).get("silhouette", -1)) == 0
		and editor._visual_root.get_node_or_null("ShipGraphVisuals/ShipVisuals/HullSilhouette") == null,
		"Silhouette toggles add and remove only the guide mesh without rebuilding the authored ship."
	)
	# Load-error state is visible and read-only while preserving the current blueprint.
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()
	editor.mark_saved()
	shipyard._update_dirty_state()
	var design_reference: ShipDesign = editor.design
	var error_fingerprint := BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding)
	var error_revision := editor.get_document_revision()
	shipyard._show_load_error("Malformed blueprint data.")
	var blocked_attempt: Dictionary = editor.add_node_at_grid(Vector3(1.0, 1.0, 0.0))
	shipyard._on_tray_part_pressed("girder", "i_beam")
	_check(
		bool(shipyard._load_error_active) and shipyard._load_error_banner.visible
		and shipyard._load_error_label.text.contains("current blueprint was not modified")
		and editor.read_only and editor.active_tool == ShipyardEditor.TOOL_SELECT
		and editor.design == design_reference and blocked_attempt.is_empty()
		and editor.get_document_revision() == error_revision
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == error_fingerprint,
		"A malformed load shows a visible read-only error state and leaves the current design untouched."
	)
	shipyard._clear_load_error()
	editor.set_read_only(false)
	shipyard._apply_read_only_ui(false)
	shipyard._update_dirty_state()
	_check(
		not bool(shipyard._load_error_active) and not shipyard._load_error_banner.visible
		and not editor.read_only
		and not editor.is_document_dirty() and bool(shipyard._dirty) == screen_dirty_baseline
		and BlueprintSerializer.stringify(editor.design, false, Catalog.shipbuilding) == error_fingerprint,
		"Clearing a load error restores editing without mutating or dirtying the preserved blueprint."
	)

	var leviathan_hull: Dictionary = Catalog.get_hull("leviathan_destroyer")
	var leviathan_blueprint: Dictionary = BlueprintSerializer.create_default_blueprint(
		"leviathan_destroyer", leviathan_hull, Catalog.components, Catalog.shipbuilding
	)
	var compile_start := Time.get_ticks_msec()
	var leviathan_compiled: Dictionary = BlueprintCompiler.compile(leviathan_blueprint, {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": Catalog.get_combat_config(),
		"hulls": Catalog.hulls
	})
	var compile_elapsed := Time.get_ticks_msec() - compile_start
	_check(
		bool(leviathan_compiled.get("ok", false))
		and (leviathan_compiled.get("design", null) as ShipDesign).edges.size() == (leviathan_blueprint.get("edges", []) as Array).size()
		and compile_elapsed < 2000,
		"Largest hull compiles through the shared compiler within a practical interactive budget (%d ms)." % compile_elapsed
	)

func _run_shipbuilder_workflow_runtime_checks(shipyard, editor: ShipyardEditor) -> void:
	var original_design_id := str(shipyard._current_design_id)
	var original_hull_id := str(shipyard._selected_hull_id)
	var original_is_stock := bool(shipyard._is_stock_design_active())
	var original_model: ShipDesign = editor.design.duplicate_design()
	var workflow_blueprint := _runtime_network_source(
		[
			_runtime_network_node("core", 0.0, 0.0, 0.0),
			_runtime_network_node("n1", 2.0, 0.0, 0.0),
			_runtime_network_node("n2", 4.0, 0.0, 0.0)
		],
		[
			_runtime_network_edge("e0", "core", "n1"),
			_runtime_network_edge("e1", "n1", "n2")
		],
		[_runtime_network_module("m1", "n2", "capacitor_bank", [1.0, 0.0, 0.0])]
	)
	workflow_blueprint["panels"] = [
		{"id": "p0", "edge": "e0", "face": "+z", "material": "steel", "thickness": 0.1}
	]
	var workflow_record: Dictionary = RosterStore.create_design("bastion_frigate", "Workflow Verification", workflow_blueprint)
	shipyard.open_design(str(workflow_record.get("id", "")))
	editor.set_tool(ShipyardEditor.TOOL_SELECT)
	editor.clear_selection()

	var full_catalog_count := Catalog.get_part_definitions(false).size()
	shipyard._part_search_edit.text = "pulse laser"
	shipyard._on_part_search_changed("pulse laser")
	var search_ok: bool = (
		shipyard._parts_tray_buttons.size() == 1
		and shipyard._parts_tray_buttons.has("module:pulse_laser")
		and shipyard._parts_tray_summary_label.text.contains("1 of %d" % full_catalog_count)
	)
	shipyard._part_search_edit.text = ""
	var weapon_index := _option_index_by_metadata(shipyard._part_filter_option, "weapon")
	shipyard._part_filter_option.select(weapon_index)
	shipyard._on_part_filter_selected(weapon_index)
	var expected_weapon_count := Catalog.get_parts_for_category("weapon").size()
	var filter_ok: bool = (
		shipyard._parts_tray_buttons.size() == expected_weapon_count
		and expected_weapon_count > 0
		and shipyard._parts_tray_summary_label.text.contains("of %d" % full_catalog_count)
	)
	shipyard._part_filter_option.select(0)
	shipyard._on_part_filter_selected(0)
	_check(
		search_ok and filter_ok and shipyard._parts_tray_buttons.size() == full_catalog_count,
		"Parts catalog search and category filters hide non-matches, report match counts, and restore the full catalog."
	)

	editor.select_object("node", "n2")
	shipyard._update_contextual_controls()
	var node_actions_ok: bool = (
		shipyard._selection_controls.is_visible_in_tree()
		and shipyard._selection_add_button.visible
		and shipyard._selection_add_button.text == "ADD GIRDER"
		and shipyard._selection_secondary_button.visible
		and shipyard._selection_secondary_button.text == "MOUNT"
	)
	shipyard._on_selection_add_pressed()
	var anchored_ok: bool = editor.active_tool == ShipyardEditor.TOOL_EDGE and editor._edge_start_node == "n2"
	shipyard._on_cancel_placement_pressed()

	editor.select_object("edge", "e1")
	shipyard._update_contextual_controls()
	var panels_before_add := editor.design.panels.size()
	var edge_actions_ok: bool = (
		shipyard._selection_add_button.visible
		and shipyard._selection_add_button.text == "PLATE EDGE"
		and shipyard._selection_secondary_button.text == "EXTEND"
	)
	shipyard._on_selection_add_pressed()
	var plate_from_selection_ok: bool = (
		editor.design.panels.size() == panels_before_add + 1
		and editor.selection_type == "panel"
	)
	editor.undo()
	editor.select_object("edge", "e1")
	shipyard._on_selection_secondary_pressed()
	var extend_from_edge_ok: bool = editor.active_tool == ShipyardEditor.TOOL_EDGE and not editor._edge_start_node.is_empty()
	shipyard._on_cancel_placement_pressed()
	_check(
		node_actions_ok and anchored_ok and edge_actions_ok and plate_from_selection_ok and extend_from_edge_ok,
		"Selection bar exposes context add actions that anchor girders, plate edges, and extend from a girder end."
	)

	editor.select_object("panel", "p0")
	var panels_before_duplicate := editor.design.panels.size()
	var panel_duplicate: Dictionary = editor.duplicate_selection()
	var panel_duplicate_ok: bool = bool(panel_duplicate.get("ok", false)) and editor.design.panels.size() == panels_before_duplicate + 1
	if panel_duplicate_ok:
		editor.undo()
	editor.select_object("module", "m1")
	var modules_before_duplicate := editor.design.modules.size()
	var module_duplicate: Dictionary = editor.duplicate_selection()
	var module_duplicate_ok: bool = bool(module_duplicate.get("ok", false)) and editor.design.modules.size() == modules_before_duplicate + 1
	if module_duplicate_ok:
		editor.undo()
	_check(
		panel_duplicate_ok and module_duplicate_ok,
		"Duplicate finds the next valid panel face or module mounting face instead of failing on the occupied face."
	)

	var counts_before_delete := {
		"nodes": editor.design.nodes.size(),
		"edges": editor.design.edges.size(),
		"modules": editor.design.modules.size()
	}
	editor.select_object("node", "n2")
	shipyard._update_contextual_controls()
	var impact: Dictionary = editor.get_delete_impact()
	var impact_ok: bool = (
		bool(impact.get("ok", false))
		and int(impact.get("counts", {}).get("node", 0)) == 1
		and int(impact.get("counts", {}).get("edge", 0)) == 1
		and int(impact.get("counts", {}).get("module", 0)) == 1
		and int(impact.get("dependent_count", 0)) == 2
		and shipyard._selection_impact_label.visible
		and shipyard._selection_impact_label.text.contains("2")
	)
	shipyard._on_selection_delete_pressed()
	var delete_ok: bool = (
		editor.design.nodes.size() == int(counts_before_delete["nodes"]) - 1
		and editor.design.edges.size() == int(counts_before_delete["edges"]) - 1
		and editor.design.modules.size() == int(counts_before_delete["modules"]) - 1
		and editor.selection_type.is_empty()
		and shipyard._status_label.text.contains("+2")
		and shipyard._placement_feedback_label.text.contains("2 dependent")
		and shipyard._undo_button.tooltip_text.contains("Delete joint n2")
	)
	shipyard._on_undo_pressed()
	var undo_delete_ok: bool = (
		editor.design.nodes.size() == int(counts_before_delete["nodes"])
		and editor.design.edges.size() == int(counts_before_delete["edges"])
		and editor.design.modules.size() == int(counts_before_delete["modules"])
		and editor.selection_type == "node"
		and editor.selection_id == "n2"
		and shipyard._status_label.text.contains("Delete joint n2")
	)
	shipyard._on_redo_pressed()
	var redo_delete_ok: bool = (
		editor.design.nodes.size() == int(counts_before_delete["nodes"]) - 1
		and editor.design.edges.size() == int(counts_before_delete["edges"]) - 1
		and editor.design.modules.size() == int(counts_before_delete["modules"]) - 1
		and editor.selection_type.is_empty()
		and editor.selection_id.is_empty()
		and shipyard._status_label.text.contains("Redo: Delete joint n2")
	)
	editor.select_object("node", MaterialLibrary.get_core_node_id(Catalog.shipbuilding))
	shipyard._update_contextual_controls()
	var core_protected: Dictionary = editor.get_delete_impact()
	var protected_ok: bool = (
		bool(core_protected.get("protected", false))
		and shipyard._selection_delete_button.disabled
		and shipyard._selection_impact_label.text == "CORE PROTECTED"
	)
	_check(
		impact_ok and delete_ok and undo_delete_ok and redo_delete_ok and protected_ok,
		"Deletion reports cascading dependents, restores the removed part on Undo, clears stale selection on Redo, and keeps the core joint protected."
	)

	var hotkey_event := InputEventKey.new()
	hotkey_event.keycode = KEY_3
	hotkey_event.pressed = true
	shipyard._unhandled_key_input(hotkey_event)
	var tool_hotkey_ok: bool = editor.active_tool == ShipyardEditor.TOOL_EDGE
	shipyard._on_cancel_placement_pressed()
	_check(tool_hotkey_ok, "Number keys switch construction tools directly without mutating the design.")

	shipyard._part_search_edit.text = ""
	shipyard._part_filter_option.select(0)
	shipyard._on_part_filter_selected(0)
	editor.cancel_placement()
	if original_model != null:
		shipyard._apply_design_model(original_model, original_is_stock, original_design_id, original_hull_id)
		editor.set_tool(ShipyardEditor.TOOL_SELECT)
		editor.clear_selection()

func _option_index_by_metadata(option: OptionButton, value: String) -> int:
	if option == null:
		return -1
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == value:
			return index
	return -1

func _fixture_snapshot(editor: ShipyardEditor) -> Dictionary:
	var snapshot: Dictionary = {}
	for fixture_id in editor.get_fixture_ids():
		var pose: Dictionary = editor.get_fixture_pose(fixture_id, true)
		if pose.is_empty():
			continue
		snapshot[fixture_id] = pose
	return snapshot

func _fixture_snapshots_equal(first: Dictionary, second: Dictionary) -> bool:
	if first.is_empty() or first.size() != second.size():
		return false
	for raw_id in first.keys():
		var fixture_id := str(raw_id)
		if not second.has(fixture_id):
			return false
		var pose_a: Dictionary = first[raw_id]
		var pose_b: Dictionary = second[fixture_id]
		if pose_a.size() != pose_b.size():
			return false
		for raw_key in pose_a.keys():
			var key := str(raw_key)
			if not pose_b.has(key):
				return false
			var value_a = pose_a[key]
			var value_b = pose_b[key]
			if value_a is Vector3 and value_b is Vector3:
				if not (value_a as Vector3).is_equal_approx(value_b as Vector3):
					return false
			elif value_a is float or value_a is int:
				if absf(float(value_a) - float(value_b)) > 0.001:
					return false
			elif value_a != value_b:
				return false
	return true

func _fixture_anchor_for_pose(kind: String, pose: Dictionary) -> Vector3:
	match kind:
		"cradle":
			return pose.get("pad_center", Vector3.ZERO)
		"clamp":
			return pose.get("grip", Vector3.ZERO)
		"end_brace":
			return pose.get("plate_center", Vector3.ZERO)
	return Vector3.ZERO

func _end_stop_span(plan: Dictionary) -> float:
	var minimum := INF
	var maximum := -INF
	for raw_fixture in plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		if str(fixture.get("kind", "")) != "end_brace":
			continue
		var center := _fixture_anchor_for_pose("end_brace", fixture.get("clamped", {}))
		minimum = minf(minimum, center.x)
		maximum = maxf(maximum, center.x)
	if minimum == INF:
		return 0.0
	return maximum - minimum

func _clamp_x_span(plan: Dictionary) -> float:
	var minimum := INF
	var maximum := -INF
	for raw_fixture in plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		if str(fixture.get("kind", "")) != "clamp":
			continue
		var grip := _fixture_anchor_for_pose("clamp", fixture.get("clamped", {}))
		minimum = minf(minimum, grip.x)
		maximum = maxf(maximum, grip.x)
	if minimum == INF:
		return 0.0
	return maximum - minimum

func _clamp_arms_geometry_ok(plan: Dictionary) -> bool:
	var rig: AABB = plan.get("rig_bounds", AABB())
	for raw_fixture in plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		if str(fixture.get("kind", "")) != "clamp":
			continue
		if not bool(fixture.get("clamped_path_clear", false)):
			return false
		var pose: Dictionary = fixture.get("clamped", {})
		var base: Vector3 = pose.get("base", Vector3.ZERO)
		var elbow: Vector3 = pose.get("elbow", Vector3.ZERO)
		var grip: Vector3 = pose.get("grip", Vector3.ZERO)
		var side := float(fixture.get("side", 1.0))
		if (base.z - elbow.z) * side < -0.001 or (elbow.z - grip.z) * side < -0.001:
			return false
		if not rig.has_point(base) or not rig.has_point(elbow) or not rig.has_point(grip):
			return false
	return true

func _run_command_card_runtime_checks(battle, session_path: String) -> void:
	var panel: FloatingPanel = battle._command_panel
	var available: Vector2 = panel._available_size()
	var default_rect: Rect2 = panel.get_default_rect()
	_check(
		panel != null and panel.is_panel_visible() and not panel.is_collapsed()
		and panel.is_fully_visible() and default_rect.end.x <= available.x + 0.5
		and default_rect.end.y <= available.y - 80.0 + 0.5,
		"Battle command card opens fully visible inside the viewport above the bottom bar."
	)

	await _check_floating_panel_layout_and_gestures(battle)

	var min_size: Vector2 = panel.get_minimum_panel_size()
	panel.move_panel_to(available + Vector2(1000.0, 1000.0))
	var clamp_ok := panel.is_fully_visible() \
		and absf(panel.position.x + panel.size.x - available.x) < 1.0 \
		and absf(panel.position.y + panel.size.y - available.y) < 1.0
	panel.resize_panel_to(Vector2(8.0, 8.0))
	var min_ok := panel.is_fully_visible() \
		and panel.size.x >= min_size.x - 0.5 and panel.size.y >= min_size.y - 0.5 \
		and panel._body_scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO
	panel.resize_panel_to(Vector2(420.0, 250.0))
	panel.move_panel_to(Vector2(180.0, 140.0))
	panel.set_collapsed(true)
	var collapsed_ok := panel.is_collapsed() and not panel._body_scroll.visible \
		and absf(panel.size.y - panel._collapsed_height()) < 1.5

	var toggle_key := InputEventKey.new()
	toggle_key.keycode = KEY_C
	toggle_key.pressed = true
	battle._unhandled_input(toggle_key)
	var hidden_ok := not panel.is_panel_visible() and not panel.visible
	var stored_state: Dictionary = RosterStore.get_command_card_state()
	var saved_ok := bool(stored_state.get("collapsed", false)) \
		and not bool(stored_state.get("visible", true)) \
		and _array_pair_close(stored_state.get("size", []), 420.0, 250.0) \
		and _array_pair_close(stored_state.get("position", []), 180.0, 140.0)
	_check(
		clamp_ok and min_ok and collapsed_ok and hidden_ok and saved_ok,
		"Command card clamps drags to the viewport, enforces minimum resize, collapses to the header, and hides via C with state callbacks."
	)

	var session_ok := false
	if FileAccess.file_exists(session_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(session_path))
		if parsed is Dictionary and (parsed as Dictionary).get("command_card", {}) is Dictionary:
			var card: Dictionary = (parsed as Dictionary).get("command_card", {})
			session_ok = bool(card.get("collapsed", false)) and not bool(card.get("visible", true)) \
				and _array_pair_close(card.get("size", []), 420.0, 250.0) \
				and _array_pair_close(card.get("position", []), 180.0, 140.0)
	var reload_store = RosterStoreScript.new()
	reload_store.configure_storage(RosterStore.designs_path, RosterStore.fleets_path, RosterStore.legacy_designs_path, session_path)
	var reloaded: Dictionary = reload_store.get_command_card_state()
	_check(
		session_ok and bool(reloaded.get("collapsed", false)) and not bool(reloaded.get("visible", true))
		and _array_pair_close(reloaded.get("size", []), 420.0, 250.0)
		and _array_pair_close(reloaded.get("position", []), 180.0, 140.0),
		"Command card state persists in session.json and reloads through a fresh RosterStore instance."
	)

	var host_rect_size: Vector2 = battle._hud_root.size if battle._hud_root.size.x > 0.0 else available
	var restore_host := Control.new()
	restore_host.size = host_rect_size
	battle._hud_root.add_child(restore_host)
	var restored: FloatingPanel = FloatingPanelScript.new()
	restore_host.add_child(restored)
	restored.configure("COMMAND CARD  [C]", Vector2(360.0, 240.0), Vector2(300.0, 180.0), 84.0, 16.0)
	restored.apply_state(reloaded)
	await get_tree().process_frame
	var restored_state: Dictionary = restored.get_state()
	_check(
		restored.is_collapsed() and not restored.is_panel_visible() and restored.is_fully_visible()
		and _array_pair_close(restored_state.get("size", []), 420.0, 250.0)
		and _array_pair_close(restored_state.get("position", []), 180.0, 140.0),
		"Restored command card opens collapsed, hidden, and at its saved position and expanded size."
	)
	restore_host.queue_free()

	panel.reset_to_default()
	var reset_ok := panel.is_panel_visible() and not panel.is_collapsed() and panel.is_fully_visible() \
		and bool(panel.get_state().get("anchored", false))
	battle._unhandled_input(toggle_key)
	var hide_again_ok := not panel.is_panel_visible()
	battle._unhandled_input(toggle_key)
	var show_again_ok := panel.is_panel_visible()
	_check(
		reset_ok and hide_again_ok and show_again_ok,
		"Command card Reset returns to the default anchor and C toggles visibility in both directions."
	)
	reload_store.free()

func _check_floating_panel_layout_and_gestures(battle) -> void:
	var host := Control.new()
	host.position = Vector2.ZERO
	host.size = Vector2(1280.0, 720.0)
	battle._hud_root.add_child(host)
	var panel: FloatingPanel = FloatingPanelScript.new()
	host.add_child(panel)
	panel.configure("COMMAND CARD  [C]", Vector2(360.0, 240.0), Vector2(300.0, 180.0), 84.0, 16.0)
	panel.apply_state({})
	await get_tree().process_frame

	var size_ok := true
	for raw_size in [Vector2(1280.0, 720.0), Vector2(1600.0, 900.0), Vector2(1920.0, 1080.0)]:
		var target_size: Vector2 = raw_size
		host.size = target_size
		panel.apply_state({})
		await get_tree().process_frame
		var rect := Rect2(panel.position, panel.size)
		size_ok = size_ok and panel.is_fully_visible() \
			and rect.end.x <= target_size.x + 0.5 and rect.end.y <= target_size.y - 84.0 + 0.5
	_check(size_ok, "Command card default anchor stays fully visible at 1280x720, 1600x900, and 1920x1080.")

	host.size = Vector2(1920.0, 1080.0)
	panel.apply_state({})
	await get_tree().process_frame
	panel.move_panel_to(Vector2(1450.0, 820.0))
	panel.resize_panel_to(Vector2(420.0, 260.0))
	host.size = Vector2(1280.0, 720.0)
	panel._on_viewport_size_changed()
	await get_tree().process_frame
	var mid_resize_ok := panel.is_fully_visible() \
		and Rect2(panel.position, panel.size).end.x <= 1280.5 \
		and Rect2(panel.position, panel.size).end.y <= 720.5
	_check(mid_resize_ok, "Command card re-clamps fully into view after a mid-session window resize.")

	host.size = Vector2(1280.0, 720.0)
	panel.apply_state({})
	panel.move_panel_to(Vector2(200.0, 160.0))
	panel.resize_panel_to(Vector2(380.0, 240.0))
	var press_position := panel.position + Vector2(20.0, 12.0)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(20.0, 12.0)
	press.global_position = press_position
	panel._on_header_gui_input(press)
	var drag_delta := Vector2(44.0, 28.0)
	var motion := InputEventMouseMotion.new()
	motion.position = press_position + drag_delta
	motion.global_position = press_position + drag_delta
	panel._input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	release.global_position = motion.global_position
	panel._input(release)
	var drag_ok := panel.position.is_equal_approx(Vector2(244.0, 188.0)) and not panel._drag_active

	var size_before := panel.size
	var corner := panel.position + panel.size
	var resize_press := InputEventMouseButton.new()
	resize_press.button_index = MOUSE_BUTTON_LEFT
	resize_press.pressed = true
	resize_press.position = panel.size
	resize_press.global_position = corner
	panel._on_handle_gui_input(resize_press, "se")
	var resize_motion := InputEventMouseMotion.new()
	resize_motion.position = corner + Vector2(40.0, 26.0)
	resize_motion.global_position = corner + Vector2(40.0, 26.0)
	panel._input(resize_motion)
	var resize_release := InputEventMouseButton.new()
	resize_release.button_index = MOUSE_BUTTON_LEFT
	resize_release.pressed = false
	resize_release.position = resize_motion.position
	resize_release.global_position = resize_motion.global_position
	panel._input(resize_release)
	var resize_ok := absf(panel.size.x - (size_before.x + 40.0)) < 0.5 \
		and absf(panel.size.y - (size_before.y + 26.0)) < 0.5

	var corner_min := panel.position + panel.size
	var min_press := InputEventMouseButton.new()
	min_press.button_index = MOUSE_BUTTON_LEFT
	min_press.pressed = true
	min_press.position = panel.size
	min_press.global_position = corner_min
	panel._on_handle_gui_input(min_press, "se")
	var min_motion := InputEventMouseMotion.new()
	min_motion.position = corner_min - Vector2(2000.0, 2000.0)
	min_motion.global_position = corner_min - Vector2(2000.0, 2000.0)
	panel._input(min_motion)
	var min_release := InputEventMouseButton.new()
	min_release.button_index = MOUSE_BUTTON_LEFT
	min_release.pressed = false
	min_release.position = min_motion.position
	min_release.global_position = min_motion.global_position
	panel._input(min_release)
	var minimum := panel.get_minimum_panel_size()
	var min_size_ok := panel.size.x >= minimum.x - 0.5 and panel.size.y >= minimum.y - 0.5

	var drag_offscreen_pos := panel.position + Vector2(10.0, 10.0)
	var offscreen_press := InputEventMouseButton.new()
	offscreen_press.button_index = MOUSE_BUTTON_LEFT
	offscreen_press.pressed = true
	offscreen_press.position = Vector2(10.0, 10.0)
	offscreen_press.global_position = drag_offscreen_pos
	panel._on_header_gui_input(offscreen_press)
	var offscreen_motion := InputEventMouseMotion.new()
	offscreen_motion.position = drag_offscreen_pos + Vector2(5000.0, 5000.0)
	offscreen_motion.global_position = offscreen_motion.position
	panel._input(offscreen_motion)
	var offscreen_release := InputEventMouseButton.new()
	offscreen_release.button_index = MOUSE_BUTTON_LEFT
	offscreen_release.pressed = false
	offscreen_release.position = offscreen_motion.position
	offscreen_release.global_position = offscreen_motion.position
	panel._input(offscreen_release)
	var clamp_ok := panel.is_fully_visible() \
		and absf(panel.position.x + panel.size.x - 1280.0) < 1.0 \
		and absf(panel.position.y + panel.size.y - 720.0) < 1.0
	_check(
		drag_ok and resize_ok and min_size_ok and clamp_ok,
		"FloatingPanel pointer gestures move by header drag, resize from the corner, enforce minimum size, and clamp off-screen drags."
	)
	host.queue_free()

func _array_pair_close(raw_value, first_expected: float, second_expected: float) -> bool:
	if not (raw_value is Array) or (raw_value as Array).size() != 2:
		return false
	return absf(float(raw_value[0]) - first_expected) < 0.5 and absf(float(raw_value[1]) - second_expected) < 0.5

func _run_roster_runtime_checks(main) -> void:
	get_tree().paused = false

	# --- Full library flow ---
	var created: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Library Kestrel", {}, "stock_kestrel_corvette")
	var created_id := str(created.get("id", ""))
	_check(not created_id.is_empty() and not RosterStore.is_stock_design(created_id), "Library runtime: creation from a stock template yields a fresh non-stock design.")

	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	var shipyard = main._current_screen
	shipyard.open_design(created_id)
	await get_tree().process_frame
	_check(str(shipyard._current_design_id) == created_id and not bool(shipyard._dirty), "Shipyard opens a saved design without dirty state.")
	shipyard._on_name_changed("Runtime Library Kestrel Saved")
	_check(bool(shipyard._dirty), "Editing a design in the shipyard marks it dirty.")
	shipyard._on_save_pressed()
	_check(
		not bool(shipyard._dirty)
		and str(RosterStore.get_design_record(created_id).get("name", "")) == "Runtime Library Kestrel Saved",
		"Shipyard Save persists the edited design through RosterStore."
	)
	_check(
		RosterStore.rename_design(created_id, "Runtime Library Kestrel Renamed")
		and str(RosterStore.get_design_record(created_id).get("id", "")) == created_id,
		"Library rename keeps the design ID stable."
	)
	RosterStore.update_design_metadata(created_id, "Runtime note", ["fast", " fast ", "escort"])
	RosterStore.toggle_favorite_design(created_id)
	var meta_record: Dictionary = RosterStore.get_design_record(created_id)
	_check(
		str(meta_record.get("notes", "")) == "Runtime note"
		and (meta_record.get("tags", []) as Array) == ["fast", "escort"]
		and bool(meta_record.get("favorite", false)),
		"Design notes, deduplicated tags, and favorite metadata round-trip through the store."
	)

	main._show_library("menu")
	await get_tree().process_frame
	await get_tree().process_frame
	var library = main._current_screen
	library._on_duplicate_requested(created_id)
	await get_tree().process_frame
	var copy_id := ""
	for raw_design in RosterStore.get_user_designs():
		var design_record: Dictionary = raw_design
		if str(design_record.get("name", "")) == "Runtime Library Kestrel Renamed Copy":
			copy_id = str(design_record.get("id", ""))
			break
	_check(not copy_id.is_empty() and copy_id != created_id, "Library Duplicate creates a new named copy with a fresh ID.")
	library._on_compare_toggled(created_id, true)
	library._on_compare_toggled("stock_bastion_frigate", true)
	library._on_compare_pressed()
	_check(
		bool(library._compare_open) and library._compare_overlay.visible and library._compare_content.get_child_count() > 0,
		"Library Compare renders a side-by-side table for two designs of different hull classes."
	)
	library._close_compare()
	library._on_delete_requested(copy_id)
	_check(library._modal.is_open(), "Library Delete opens a confirmation modal for an unreferenced design.")
	library._modal._on_option_pressed("confirm")
	await get_tree().process_frame
	_check(not RosterStore.has_design(copy_id), "Confirming the library delete modal removes the copy.")
	RosterStore.reload_all()
	var reloaded_design: Dictionary = RosterStore.get_design_record(created_id)
	_check(
		not reloaded_design.is_empty()
		and str(reloaded_design.get("id", "")) == created_id
		and str(reloaded_design.get("name", "")) == "Runtime Library Kestrel Renamed"
		and str(reloaded_design.get("notes", "")) == "Runtime note"
		and bool(reloaded_design.get("favorite", false))
		and not RosterStore.has_design(copy_id),
		"Library saves, metadata, and deletions survive a full storage reload."
	)
	var second_kestrel: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Second Kestrel", {}, "stock_kestrel_corvette")
	var kestrel_custom_count := 0
	for raw_design in RosterStore.get_user_designs():
		if str((raw_design as Dictionary).get("hull_class", "")) == "kestrel_corvette":
			kestrel_custom_count += 1
	_check(
		not str(second_kestrel.get("id", "")).is_empty()
		and str(second_kestrel.get("id", "")) != created_id
		and kestrel_custom_count >= 2,
		"Multiple named designs coexist for the same hull class."
	)

	# --- Fleet roster flow ---
	var fleet_kestrel: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Fleet Kestrel", {}, "stock_kestrel_corvette")
	var fleet_bastion: Dictionary = RosterStore.create_design("bastion_frigate", "Runtime Fleet Bastion", {}, "stock_bastion_frigate")
	var fleet_kestrel_id := str(fleet_kestrel.get("id", ""))
	var fleet_bastion_id := str(fleet_bastion.get("id", ""))
	var fleet: Dictionary = RosterStore.create_fleet("Runtime Three", 3)
	var fleet_id := str(fleet.get("id", ""))
	main._show_fleet_roster(fleet_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var roster = main._current_screen
	_check(
		str(roster._current_fleet_id) == fleet_id
		and (roster._fleet.get("slots", []) as Array).size() == 3,
		"Fleet roster opens the chosen fleet with its data-driven slot count."
	)
	roster._on_design_chosen(fleet_kestrel_id)
	roster._on_design_chosen(fleet_bastion_id)
	roster._on_design_chosen(fleet_kestrel_id)
	_check(
		(roster._fleet.get("slots", []) as Array) == [fleet_kestrel_id, fleet_bastion_id, fleet_kestrel_id]
		and bool(roster._dirty),
		"Choosing designs fills successive empty slots and marks the fleet dirty."
	)
	_check(
		not roster._deploy_button.disabled and bool(RosterStore.validate_fleet(roster._fleet).get("valid", false)),
		"A fully filled valid fleet enables the Deploy button."
	)
	roster._move_slot(0, 1)
	_check(
		(roster._fleet.get("slots", []) as Array) == [fleet_bastion_id, fleet_kestrel_id, fleet_kestrel_id],
		"Fleet roster arrow reorder swaps adjacent slots."
	)
	roster._remove_slot(2)
	_check(
		(roster._fleet.get("slots", []) as Array)[2] == null and roster._deploy_button.disabled,
		"Removing a slot leaves it empty and disables Deploy."
	)
	roster._on_save_pressed()
	_check(
		not bool(roster._dirty)
		and (RosterStore.get_fleet_record(fleet_id).get("slots", []) as Array) == [fleet_bastion_id, fleet_kestrel_id, null],
		"Saving a fleet persists slot order and empty slots."
	)
	RosterStore.reload_all()
	var reloaded_fleet: Dictionary = RosterStore.get_fleet_record(fleet_id)
	var reloaded_validation: Dictionary = RosterStore.validate_fleet(reloaded_fleet)
	_check(
		(reloaded_fleet.get("slots", []) as Array) == [fleet_bastion_id, fleet_kestrel_id, null]
		and not bool(reloaded_validation.get("valid", true))
		and (reloaded_validation.get("blocking_errors", []) as Array).size() == 1,
		"Fleet reload preserves slot state and validation reflects the empty slot."
	)
	roster._load_fleet(fleet_id)
	roster._on_slot_add_pressed(2)
	roster._on_design_chosen(fleet_kestrel_id)
	roster._on_save_pressed()
	_check(
		bool(RosterStore.validate_fleet(fleet_id).get("valid", false))
		and (RosterStore.get_fleet_record(fleet_id).get("slots", []) as Array)[2] == fleet_kestrel_id,
		"Selecting an empty slot, choosing a design, and saving restores deployable validation."
	)
	var fleet_summary: Dictionary = RosterStore.get_fleet_summary(fleet_id)
	var bastion_stats: Dictionary = RosterStore.get_design_evaluation(fleet_bastion_id).get("stats", {})
	var kestrel_stats: Dictionary = RosterStore.get_design_evaluation(fleet_kestrel_id).get("stats", {})
	_check(
		absf(float(fleet_summary.get("total_mass", 0.0)) - (float(bastion_stats.get("mass", 0.0)) + 2.0 * float(kestrel_stats.get("mass", 0.0)))) < 0.01
		and absf(float(fleet_summary.get("total_dps", 0.0)) - (float(bastion_stats.get("weapon_dps", 0.0)) + 2.0 * float(kestrel_stats.get("weapon_dps", 0.0)))) < 0.01
		and int(fleet_summary.get("total_cost", 0)) == int(bastion_stats.get("cost", 0)) + 2 * int(kestrel_stats.get("cost", 0))
		and int(fleet_summary.get("total_crew", 0)) == int(bastion_stats.get("crew_used", 0)) + 2 * int(kestrel_stats.get("crew_used", 0)),
		"Fleet summary aggregates mass, cost, DPS, and crew across duplicate slot designs."
	)

	# --- Deletion with reference + dirty prompt ---
	var ref_design: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Referenced", {}, "stock_kestrel_corvette")
	var ref_design_id := str(ref_design.get("id", ""))
	var ref_fleet: Dictionary = RosterStore.create_fleet("Runtime Ref Fleet", 2)
	var ref_fleet_id := str(ref_fleet.get("id", ""))
	RosterStore.update_fleet_record(ref_fleet_id, {"name": "Runtime Ref Fleet", "slots": [ref_design_id, "stock_bastion_frigate"]})
	main._show_library("menu")
	await get_tree().process_frame
	await get_tree().process_frame
	library = main._current_screen
	library._on_delete_requested(ref_design_id)
	var in_use_modal_open: bool = library._modal.is_open() and str(library._modal._title_label.text).contains("In Use")
	library._modal._on_option_pressed("cancel")
	_check(in_use_modal_open and RosterStore.has_design(ref_design_id), "Referenced design deletion is blocked with a modal and Cancel keeps the design.")
	library._on_delete_requested(ref_design_id)
	library._modal._on_option_pressed("remove_and_delete")
	await get_tree().process_frame
	var ref_fleet_after: Dictionary = RosterStore.get_fleet_record(ref_fleet_id)
	_check(
		not RosterStore.has_design(ref_design_id)
		and (ref_fleet_after.get("slots", []) as Array)[0] == null
		and not bool(RosterStore.validate_fleet(ref_fleet_id).get("valid", true))
		and not bool(RosterStore.build_battle_config(ref_fleet_id, "stock_fleet_2_picket").get("ok", true)),
		"Remove-from-fleets-and-delete empties the slot and blocks deploy until repaired."
	)
	RosterStore.update_fleet_record(ref_fleet_id, {"name": "Runtime Ref Fleet", "slots": ["stock_kestrel_corvette", "stock_bastion_frigate"]})

	main._show_shipyard()
	await get_tree().process_frame
	await get_tree().process_frame
	shipyard = main._current_screen
	var dirty_design: Dictionary = RosterStore.create_design("kestrel_corvette", "Runtime Dirty Original", {}, "stock_kestrel_corvette")
	var dirty_id := str(dirty_design.get("id", ""))
	shipyard.open_design(dirty_id)
	await get_tree().process_frame
	shipyard._on_name_changed("Runtime Dirty Edited")
	shipyard._on_design_chosen("stock_kestrel_corvette")
	_check(
		shipyard._modal.is_open()
		and str(shipyard._current_design_id) == dirty_id
		and bool(shipyard._dirty)
		and str(RosterStore.get_design_record(dirty_id).get("name", "")) == "Runtime Dirty Original",
		"Switching away from a dirty design opens the Save / Discard / Cancel prompt without losing edits."
	)
	shipyard._modal._on_option_pressed("cancel")
	_check(
		str(shipyard._current_design_id) == dirty_id and bool(shipyard._dirty)
		and str(RosterStore.get_design_record(dirty_id).get("name", "")) == "Runtime Dirty Original",
		"Dirty prompt Cancel keeps the current design and its unsaved edits."
	)
	shipyard._on_design_chosen("stock_kestrel_corvette")
	shipyard._modal._on_option_pressed("save")
	await get_tree().process_frame
	_check(
		str(shipyard._current_design_id) == "stock_kestrel_corvette"
		and not bool(shipyard._dirty)
		and str(RosterStore.get_design_record(dirty_id).get("name", "")) == "Runtime Dirty Edited",
		"Dirty prompt Save persists the edit before completing the switch."
	)
	shipyard.open_design(dirty_id)
	await get_tree().process_frame
	shipyard._on_name_changed("Runtime Dirty Discarded")
	shipyard._on_design_chosen("stock_bastion_frigate")
	shipyard._modal._on_option_pressed("discard")
	await get_tree().process_frame
	_check(
		str(shipyard._current_design_id) == "stock_bastion_frigate"
		and not bool(shipyard._dirty)
		and str(RosterStore.get_design_record(dirty_id).get("name", "")) == "Runtime Dirty Edited",
		"Dirty prompt Discard reverts unsaved edits and completes the switch."
	)
	_check(
		shipyard._is_stock_design_active()
		and bool(shipyard._editor.read_only)
		and not shipyard._save_current_design()
		and str(RosterStore.get_design_record("stock_bastion_frigate").get("name", "")) == "Bastion Line Cruiser",
		"Stock designs open in the shipyard as read-only previews and reject saving."
	)
	shipyard._on_duplicate_to_edit_pressed()
	await get_tree().process_frame
	var dup_to_edit_id := str(shipyard._current_design_id)
	var stock_node_count := ((RosterStore.get_design_record("stock_bastion_frigate").get("blueprint", {}) as Dictionary).get("nodes", []) as Array).size()
	_check(
		not dup_to_edit_id.is_empty() and dup_to_edit_id != "stock_bastion_frigate"
		and not RosterStore.is_stock_design(dup_to_edit_id)
		and not bool(shipyard._editor.read_only)
		and ((RosterStore.get_design_record(dup_to_edit_id).get("blueprint", {}) as Dictionary).get("nodes", []) as Array).size() == stock_node_count,
		"Duplicate to edit creates an independent editable copy of a stock design."
	)

	# --- Deploy flow: 2v2 roster fidelity ---
	var p_kestrel: Dictionary = RosterStore.create_design("kestrel_corvette", "Player Kestrel A", {}, "stock_kestrel_corvette")
	var p_bastion: Dictionary = RosterStore.create_design("bastion_frigate", "Player Bastion B", {}, "stock_bastion_frigate")
	var p_kestrel_id := str(p_kestrel.get("id", ""))
	var p_bastion_id := str(p_bastion.get("id", ""))
	var player_fleet: Dictionary = RosterStore.create_fleet("Runtime Player 2", 2)
	var player_fleet_id := str(player_fleet.get("id", ""))
	RosterStore.update_fleet_record(player_fleet_id, {"name": "Runtime Player 2", "slots": [p_kestrel_id, p_bastion_id]})
	var enemy_fleet_id := "stock_fleet_2_picket"
	main._show_deploy(player_fleet_id, true, false, enemy_fleet_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var deploy = main._current_screen
	var candidates: Array = deploy.get_enemy_picker_candidates()
	var candidates_ok := candidates.has("stock_fleet_2_picket") and candidates.has("stock_fleet_2_battleline") and not candidates.has("stock_fleet_3_line") and not candidates.has("stock_fleet_4_taskforce")
	_check(
		deploy.get_selected_player_fleet_id() == player_fleet_id
		and deploy.get_selected_enemy_fleet_id() == enemy_fleet_id
		and candidates_ok,
		"Deploy screen preselects the player fleet and filters enemy options to the matching mode size."
	)
	_check(str(deploy._mode_label.text).contains("2v2"), "Deploy screen displays 2v2 derived from the fleet slot count.")
	var deploy_config: Dictionary = deploy.build_current_config()
	var deploy_player_slots: Array = deploy_config.get("player_slots", [])
	var deploy_enemy_slots: Array = deploy_config.get("enemy_slots", [])
	_check(
		bool(deploy_config.get("ok", false)) and int(deploy_config.get("mode_size", 0)) == 2
		and deploy_player_slots.size() == 2 and deploy_enemy_slots.size() == 2
		and str((deploy_player_slots[0] as Dictionary).get("name", "")) == "Player Kestrel A"
		and str((deploy_player_slots[1] as Dictionary).get("name", "")) == "Player Bastion B"
		and str((deploy_enemy_slots[0] as Dictionary).get("name", "")) == "Kestrel Skirmisher",
		"Deploy config carries the exact roster designs for both sides."
	)
	deploy._on_launch_pressed()
	var battle = main._current_screen
	var spawn2_ok := _ships_match_spawn_layout(battle, RosterStore.get_spawn_layout("", 2), 2)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(battle != null and battle.has_method("_toggle_pause") and int(battle._mode_size) == 2, "Launch transitions to battle with the fleet's mode size.")
	_check(battle._player_ships.size() == 2 and battle._enemy_ships.size() == 2, "2v2 deployment spawns two ships per side from the fleet rosters.")
	var expected_player_names := ["Player Kestrel A", "Player Bastion B"]
	var expected_player_hulls := ["kestrel_corvette", "bastion_frigate"]
	var expected_enemy_names := ["Kestrel Skirmisher", "Bastion Line Cruiser"]
	var expected_enemy_hulls := ["kestrel_corvette", "bastion_frigate"]
	var roster_match_ok := true
	for index in range(2):
		var player_ship: ShipController = battle._player_ships[index]
		var enemy_ship: ShipController = battle._enemy_ships[index]
		if player_ship.design == null or player_ship.design.name != expected_player_names[index] or player_ship.design.hull_id != expected_player_hulls[index]:
			roster_match_ok = false
		if enemy_ship.design == null or enemy_ship.design.name != expected_enemy_names[index] or enemy_ship.design.hull_id != expected_enemy_hulls[index]:
			roster_match_ok = false
	_check(roster_match_ok, "Spawned player and enemy ships match their fleet roster design names and hulls in slot order.")
	_check(spawn2_ok, "2v2 ships occupy the arena's data-driven blue/red spawn points.")
	for raw_enemy in battle._enemy_ships.duplicate():
		var enemy_ship: ShipController = raw_enemy
		if is_instance_valid(enemy_ship) and enemy_ship.alive:
			enemy_ship.apply_damage(999999.0)
	for _i in range(4):
		await get_tree().process_frame
	var loss2: Dictionary = battle.get_loss_report()
	_check(
		battle._finished and battle._result_title.text == "VICTORY" and battle._result_overlay.visible
		and loss2.get("enemy", []) == ["Kestrel Skirmisher", "Bastion Line Cruiser"]
		and (loss2.get("player", []) as Array).is_empty()
		and str(battle._result_summary.text).contains("Runtime Player 2")
		and str(battle._result_summary.text).contains("Picket Patrol")
		and str(battle._result_summary.text).contains("Kestrel Skirmisher"),
		"2v2 victory resolves and attributes enemy losses by design name in the post-battle summary."
	)
	battle._toggle_result_log()
	var log_toggle_ok: bool = battle._result_log_scroll.visible and battle._result_log_button.text == "HIDE LOG"
	battle._toggle_result_log()
	_check(log_toggle_ok and not battle._result_log_scroll.visible, "Post-battle summary exposes a toggleable battle log.")
	battle._on_restart_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	var rematch = main._current_screen
	_check(
		rematch != null and rematch != battle and rematch.has_method("_toggle_pause")
		and rematch._player_ships.size() == 2
		and str(rematch._player_fleet_name) == "Runtime Player 2"
		and str(rematch._enemy_fleet_name) == "Picket Patrol",
		"Post-battle Rematch relaunches the same fleets and mode size."
	)
	rematch._toggle_pause()
	rematch._on_change_enemy_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	var deploy_again = main._current_screen
	_check(
		deploy_again != null and deploy_again.has_method("get_enemy_picker_candidates")
		and deploy_again.get_selected_player_fleet_id() == player_fleet_id
		and bool(deploy_again._lock_player),
		"Post-battle Change Enemy opens the deploy screen locked to the same player fleet."
	)

	# --- 3v3 scenario ---
	var fleet3: Dictionary = RosterStore.create_fleet("Runtime Player 3", 3)
	var fleet3_id := str(fleet3.get("id", ""))
	RosterStore.update_fleet_record(fleet3_id, {"name": "Runtime Player 3", "slots": ["stock_kestrel_corvette", p_bastion_id, "stock_leviathan_destroyer"]})
	var config3: Dictionary = RosterStore.build_battle_config(fleet3_id, "stock_fleet_3_line")
	_check(bool(config3.get("ok", false)) and int(config3.get("mode_size", 0)) == 3, "Store builds a 3v3 battle config from 3-slot fleets and arena data.")
	main._show_battle_config(config3)
	var battle3 = main._current_screen
	var spawn3_ok := _ships_match_spawn_layout(battle3, RosterStore.get_spawn_layout("", 3), 3)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		battle3._player_ships.size() == 3 and battle3._enemy_ships.size() == 3
		and int(battle3._mode_size) == 3 and spawn3_ok
		and battle3._allies_label.text == "ALLIES 3" and battle3._hostiles_label.text == "HOSTILES 3"
		and battle3._match_label.text.contains("Runtime Player 3") and battle3._match_label.text.contains("Line Squadron")
		and battle3._telemetry_hud_text().contains("[3v3]"),
		"3v3 deployment spawns three ships per side on the data-driven layout with N-aware HUD and fleet telemetry."
	)
	for raw_enemy in battle3._enemy_ships.duplicate():
		var enemy_ship: ShipController = raw_enemy
		if is_instance_valid(enemy_ship) and enemy_ship.alive:
			enemy_ship.apply_damage(999999.0)
	for _i in range(4):
		await get_tree().process_frame
	var loss3: Dictionary = battle3.get_loss_report()
	_check(
		battle3._finished and battle3._result_title.text == "VICTORY"
		and loss3.get("enemy", []) == ["Kestrel Skirmisher", "Bastion Line Cruiser", "Bastion Line Cruiser"]
		and str(loss3.get("enemy_text", "")) == "Kestrel Skirmisher, Bastion Line Cruiser x2",
		"3v3 resolves to victory and groups enemy losses by design name."
	)

	# --- 4v4 scenario ---
	var fleet4: Dictionary = RosterStore.create_fleet("Runtime Player 4", 4)
	var fleet4_id := str(fleet4.get("id", ""))
	RosterStore.update_fleet_record(fleet4_id, {"name": "Runtime Player 4", "slots": ["stock_kestrel_corvette", p_bastion_id, "stock_leviathan_destroyer", "stock_kestrel_corvette"]})
	var config4: Dictionary = RosterStore.build_battle_config(fleet4_id, "stock_fleet_4_taskforce")
	_check(bool(config4.get("ok", false)) and int(config4.get("mode_size", 0)) == 4, "Store builds a 4v4 battle config from 4-slot fleets and arena data.")
	main._show_battle_config(config4)
	var battle4 = main._current_screen
	var spawn4_ok := _ships_match_spawn_layout(battle4, RosterStore.get_spawn_layout("", 4), 4)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		battle4._player_ships.size() == 4 and battle4._enemy_ships.size() == 4
		and int(battle4._mode_size) == 4 and spawn4_ok
		and battle4._allies_label.text == "ALLIES 4" and battle4._hostiles_label.text == "HOSTILES 4"
		and battle4._telemetry_hud_text().contains("[4v4]"),
		"4v4 deployment spawns four ships per side on the data-driven layout with N-aware HUD counts."
	)
	for raw_player in battle4._player_ships.duplicate():
		var player_ship: ShipController = raw_player
		if is_instance_valid(player_ship) and player_ship.alive:
			player_ship.apply_damage(999999.0)
	for _i in range(4):
		await get_tree().process_frame
	var loss4: Dictionary = battle4.get_loss_report()
	_check(
		battle4._finished and battle4._result_title.text == "DEFEAT"
		and loss4.get("player", []) == ["Kestrel Skirmisher", "Player Bastion B", "Leviathan Dreadnought", "Kestrel Skirmisher"]
		and str(loss4.get("player_text", "")) == "Kestrel Skirmisher x2, Player Bastion B, Leviathan Dreadnought"
		and (loss4.get("enemy", []) as Array).is_empty()
		and str(battle4._result_summary.text).contains("Leviathan Task Force"),
		"4v4 resolves to defeat when all player ships are destroyed and attributes losses by design name."
	)
	battle4._on_back_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._menu_screen.visible, "Post-battle Return to Menu shows the main menu.")

	# --- Quick Battle + session memory ---
	main._on_menu_quick_battle()
	await get_tree().process_frame
	await get_tree().process_frame
	var quick_battle = main._current_screen
	var quick_config: Dictionary = RosterStore.get_quick_battle_config()
	_check(
		quick_battle != null and quick_battle.has_method("_toggle_pause")
		and bool(quick_battle._battle_config.get("quick_battle", false))
		and int(quick_battle._mode_size) == int(quick_config.get("mode_size", 0))
		and quick_battle._player_ships.size() == int(quick_config.get("mode_size", 0))
		and quick_battle._enemy_ships.size() == int(quick_config.get("mode_size", 0))
		and str(quick_battle._player_fleet_name) == str(quick_config.get("player_fleet_name", "")),
		"Quick Battle launches the data-driven stock fleet matchup at the default mode size."
	)
	quick_battle.advance_simulation(4.0)
	var quick_player_shots := 0
	var quick_enemy_shots := 0
	for raw_player_ship in quick_battle._player_ships:
		for mount in (raw_player_ship as ShipController).mount_components:
			quick_player_shots += mount.total_shots
	for raw_enemy_ship in quick_battle._enemy_ships:
		for mount in (raw_enemy_ship as ShipController).mount_components:
			quick_enemy_shots += mount.total_shots
	_check(
		quick_player_shots > 0 and quick_enemy_shots > 0,
		"Quick Battle stock fleets engage and exchange fire instead of holding out-of-arc deck mounts."
	)
	quick_battle._on_menu_pressed()
	RosterStore.remember_design(created_id)
	RosterStore.remember_fleet(player_fleet_id)
	RosterStore.remember_enemy_fleet(enemy_fleet_id)
	RosterStore.reload_all()
	_check(
		RosterStore.get_last_design_id() == created_id
		and RosterStore.get_last_fleet_id() == player_fleet_id
		and RosterStore.get_last_enemy_fleet_id() == enemy_fleet_id,
		"Last-used design, fleet, and enemy fleet persist across a storage reload."
	)


func _run_capital_scale_runtime_checks(main) -> void:
	get_tree().paused = false
	var base_combat: Dictionary = Catalog.get_combat_config()
	var record: Dictionary = RosterStore.get_design_record("stock_pennant_carrier")
	var arena: Dictionary = RosterStore.arena_for_records(RosterStore.get_arena("default_arena"), [record, record])
	var rules: Dictionary = RosterStore.get_arena("default_arena").get("capital_spawn_rules", {})
	var scale := float(rules.get("engagement_scale", 1.0))
	_check(
		bool(arena.get("capital", false))
		and absf(float(arena.get("engagement_scale", 0.0)) - scale) < 0.001
		and absf(float(arena.get("half_x", 0.0)) - float(rules.get("half_x", 0.0)) * scale) < 0.001
		and absf(float(arena.get("half_z", 0.0)) - float(rules.get("half_z", 0.0)) * scale) < 0.001
		and absf(float(arena.get("half_y", -1.0)) - float(rules.get("half_y", 0.0)) * scale) < 0.001
		and float(arena.get("half_y", 0.0)) > 0.0,
		"Capital arena resolution applies the engagement transform to half_x, half_z, and real half_y."
	)
	main._show_battle_config({
		"ok": true, "mode_size": 1, "arena_id": "default_arena", "arena": arena,
		"player_fleet_id": "", "enemy_fleet_id": "",
		"player_fleet_name": "Scale Probe", "enemy_fleet_name": "Scale Probe",
		"player_slots": [record], "enemy_slots": [record],
		"player_summary": {}, "enemy_summary": {}, "legacy_trial": true
	})
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	if battle == null or not is_instance_valid(battle):
		_check(false, "Capital scale probe stages a battle screen.")
		return
	var player: ShipController = battle._player_ships[0] if not battle._player_ships.is_empty() else null
	var enemy: ShipController = battle._enemy_ships[0] if not battle._enemy_ships.is_empty() else null
	_check(player != null and enemy != null, "Capital scale probe spawns both carrier hulls.")
	if player == null or enemy == null:
		return
	var layout: Dictionary = RosterStore.extract_spawn_layout(arena, 1)
	var expected_blue: Vector3 = (layout.get("blue", []) as Array)[0]
	var expected_red: Vector3 = (layout.get("red", []) as Array)[0]
	_check(
		player.global_position.distance_to(expected_blue) < 5.0 and enemy.global_position.distance_to(expected_red) < 5.0
		and absf(player._arena_half_x - float(rules.get("half_x", 0.0)) * scale) < 0.001
		and absf(player._arena_half_y - float(rules.get("half_y", 0.0)) * scale) < 0.001
		and absf(player.global_position.y) < 0.001 and absf(enemy.global_position.y) < 0.001,
		"Scaled capital spawn separations and real half_y reach the ships while reference-plane spawns stay at y=0 (p=%s e=%s expected=%s/%s half=%s/%s y=%s/%s)." % [
			str(player.global_position), str(enemy.global_position), str(expected_blue), str(expected_red),
			str(player._arena_half_x), str(player._arena_half_y), str(player.global_position.y), str(enemy.global_position.y)]
	)
	var base_carrier_model: ShipDesign = RosterStore.blueprint_record_to_model(record, Catalog.shipbuilding)
	var base_carrier_stats: Dictionary = ShipCalculator.calculate_design(
		Catalog.get_hull(str(record.get("hull_class", "pennant_carrier"))), base_carrier_model,
		Catalog.components, base_combat, Catalog.shipbuilding
	)
	var expected_speed := float(base_carrier_stats.get("max_speed", 0.0)) * scale
	var expected_turn := float(base_carrier_stats.get("turn_rate", 0.0))
	var base_max_range := float(base_carrier_stats.get("max_weapon_range", 0.0)) * scale
	_check(
		absf(player.max_speed - expected_speed) < maxf(0.05, expected_speed * 0.005)
		and absf(player.turn_rate - expected_turn) < 0.01
		and absf(player._max_weapon_range() - base_max_range) < maxf(1.0, base_max_range * 0.01) and player.sensor_range > base_max_range
		and absf(float(battle._combat_config.get("steering", {}).get("max_acceleration", 0.0)) - float(base_combat.get("steering", {}).get("max_acceleration", 0.0)) * scale) < 0.001
		and absf(float(battle._combat_config.get("steering", {}).get("arrival_radius", 0.0)) - float(base_combat.get("steering", {}).get("arrival_radius", 0.0)) * scale) < 0.001
		and absf(float(battle._combat_config.get("steering", {}).get("slowdown_radius", 0.0)) - float(base_combat.get("steering", {}).get("slowdown_radius", 0.0)) * scale) < 0.001
		and absf(float(battle._combat_config.get("steering", {}).get("separation_padding", 0.0)) - float(base_combat.get("steering", {}).get("separation_padding", 0.0)) * scale) < 0.001
		and absf(float(battle._combat_config.get("steering", {}).get("obstacle_margin", 0.0)) - float(base_combat.get("steering", {}).get("obstacle_margin", 0.0)) * scale) < 0.001
		and absf(float(battle._combat_config.get("roe", {}).get("states", {}).get("aggressive", {}).get("guard_pursuit_radius", 0.0)) - float(base_combat.get("roe", {}).get("states", {}).get("aggressive", {}).get("guard_pursuit_radius", 0.0)) * scale) < 0.001
		and absf(float(battle._combat_config.get("debug", {}).get("arc_preview_radius", 0.0)) - float(base_combat.get("debug", {}).get("arc_preview_radius", 0.0)) * scale) < 0.001
		and absf(float(battle._debug_overlay._debug_config.get("arc_preview_radius", 0.0)) - float(base_combat.get("debug", {}).get("arc_preview_radius", 0.0)) * scale) < 0.001,
		"Capital battle resolves base-scaled speed/weapon range/steering/pursuit/debug constants while keeping turn rate unscaled."
	)
	var base_cam: Dictionary = base_combat.get("camera", {})
	var expected_cam_margin := float(base_cam.get("bounds_margin", 2.0)) * scale
	var expected_bounds_x := maxf(float(base_cam.get("bounds_x", 68.0)) * scale, float(arena.get("half_x", 0.0)) - expected_cam_margin)
	var expected_bounds_z := maxf(float(base_cam.get("bounds_z", 53.0)) * scale, float(arena.get("half_z", 0.0)) - expected_cam_margin)
	var player_ndc: Vector3 = battle._camera.project_ndc(player.global_position)
	_check(
		absf(battle._camera.distance - float(base_cam.get("distance", 116.0)) * scale) < 0.01
		and absf(battle._camera.min_distance - float(base_cam.get("min_distance", 36.0)) * scale) < 0.01
		and absf(battle._camera.max_distance - float(base_cam.get("max_distance", 148.0)) * scale) < 0.01
		and absf(battle._camera.far - float(base_cam.get("far", 700.0)) * scale) < 0.01
		and absf(battle._camera.bounds_x - expected_bounds_x) < 0.01
		and absf(battle._camera.bounds_z - expected_bounds_z) < 0.01,
		"Capital camera zoom/pan/far settings derive from base camera values times scale (distance=%.1f bounds=%.1f x %.1f)." % [
			float(battle._camera.distance), float(battle._camera.bounds_x), float(battle._camera.bounds_z)]
	)
	_check(
		battle._camera.is_point_in_view(expected_blue, 0.95)
		and battle._camera.is_point_in_view(player.global_position, 0.95)
		and absf(player_ndc.x) < 0.05 and absf(player_ndc.y) < 0.05
		and battle._camera.target.distance_to(expected_blue) < 1.0,
		"Capital opening camera centers on the blue spawn so the 198 m hull projects at viewport center, not below it (ndc=%s)." % str(player_ndc)
	)
	var start_pos: Vector3 = player.global_position
	battle.advance_simulation(1.0)
	var shots := 0
	for ship in battle._player_ships + battle._enemy_ships:
		if ship != null and is_instance_valid(ship):
			for mount in (ship as ShipController).mount_components:
				shots += mount.total_shots
	_check(
		shots > 0 and player.global_position.distance_to(start_pos) > 0.5
		and absf(player.global_position.y) < 0.001 and absf(enemy.global_position.y) < 0.001,
		"Capital ships maneuver and fire inside the km-scale engagement while planar orders stay on the y=0 reference plane."
	)
	await _run_capital_missile_flight_check(battle, player, enemy, scale)
	_run_capital_steering_arrow_check(battle, player, scale, base_combat)
	get_tree().paused = false
	battle._on_back_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	await _run_capital_opening_camera_4v4_check(main, record, scale)
	await _run_capital_deploy_preview_checks(main, scale, rules)

## Real missile flight: six powered sensor_array modules on a Pennant carrier
## push missile range to 128 * (1 + 6*0.12) * k = 220.16*k (2201.6 m at k=10),
## and the missile flies from a shooter to a target placed at 95% of that range
## (2091.5 m at k=10 — beyond the unscaled-lifetime 2.5 s / 1950 m cutoff).
func _run_capital_missile_flight_check(battle, player: ShipController, enemy: ShipController, scale: float) -> void:
	var missile_design := _build_six_sensor_missile_design()
	var missile_count := 0
	var sensor_count := 0
	for raw_module in missile_design.modules:
		var module_type := str((raw_module as Dictionary).get("type", ""))
		if module_type == "sensor_array":
			sensor_count += 1
		elif module_type == "missile_pod":
			missile_count += 1
	var scaled_combat: Dictionary = battle.get_combat_config()
	var hull: Dictionary = Catalog.get_hull("pennant_carrier")
	var scaled_stats: Dictionary = ShipCalculator.calculate_design(hull, missile_design, Catalog.components, scaled_combat, Catalog.shipbuilding)
	var base_stats: Dictionary = ShipCalculator.calculate_design(hull, missile_design, Catalog.components, Catalog.get_combat_config(), Catalog.shipbuilding)
	var missile_spec: Dictionary = {}
	for raw_weapon in scaled_stats.get("weapons", []):
		if str((raw_weapon as Dictionary).get("component_id", "")) == "missile_pod":
			missile_spec = raw_weapon
			break
	var missile_range := float(missile_spec.get("range", 0.0))
	var missile_speed := float(missile_spec.get("projectile_speed", 0.0))
	var base_missile_speed := 0.0
	var base_missile_range := 0.0
	for raw_base_weapon in base_stats.get("weapons", []):
		var bw: Dictionary = raw_base_weapon
		if str(bw.get("component_id", "")) == "missile_pod":
			base_missile_speed = float(bw.get("projectile_speed", 0.0))
			base_missile_range = float(bw.get("range", 0.0))
			break
	var target_distance := missile_range * 0.95
	_check(
		sensor_count == 6 and missile_count == 1 and not missile_spec.is_empty()
		and bool(missile_spec.get("online", false))
		and absf(missile_range - base_missile_range * scale) < 0.05 and base_missile_range > 200.0
		and absf(missile_speed - base_missile_speed * scale) < 0.05
		and target_distance > missile_speed * 2.5,
		"Six powered sensor arrays give an online missile at scaled range/speed reaching past the 2.5 s unscaled cutoff (range=%.1f speed=%.1f dist=%.1f)." % [
			missile_range, missile_speed, target_distance]
	)
	if missile_spec.is_empty() or target_distance <= 0.0:
		return

	# Isolate the flight probe from earlier shots and other ships' fire/movement.
	for old_bolt in battle._bolts:
		if old_bolt != null and is_instance_valid(old_bolt):
			old_bolt.queue_free()
	battle._bolts.clear()
	for ship in battle._player_ships + battle._enemy_ships:
		if ship == null or not is_instance_valid(ship):
			continue
		ship.set_roe_stance("hold_fire")
		ship.max_speed = 0.0
		ship.sensor_range = 0.0
		ship.velocity = Vector3.ZERO
		ship.angular_velocity = Vector3.ZERO
	player.global_position = Vector3.ZERO
	player.velocity = Vector3.ZERO
	enemy.global_position = Vector3(target_distance, 0.0, 0.0)
	enemy.velocity = Vector3.ZERO
	enemy.last_damage_result = {}

	var start := player.global_position + Vector3(0.0, 6.0, 0.0)
	battle.spawn_weapon_bolt(
		start, enemy, float(missile_spec.get("damage", 62.0)), missile_speed,
		PaletteData.color("fx.weapon.missile"), true, str(missile_spec.get("damage_type", "explosive")),
		player._damage_profile_from_spec(missile_spec), player, 0
	)
	var probe_bolt: WeaponBolt = battle._bolts[battle._bolts.size() - 1] as WeaponBolt if not battle._bolts.is_empty() else null
	if probe_bolt == null:
		_check(false, "Battle spawns a real WeaponBolt for the capital missile probe.")
		return
	var bolt_lifetime := float(probe_bolt.lifetime)
	var lifetime_reach := bolt_lifetime * missile_speed
	var elapsed := 0.0
	var step_dt := 0.05
	var max_steps := int(ceil((bolt_lifetime + 2.0) / step_dt))
	var freed_in_step := false
	for _step in range(max_steps):
		battle.advance_simulation(step_dt)
		elapsed += step_dt
		if not is_instance_valid(probe_bolt) or probe_bolt.is_queued_for_deletion():
			freed_in_step = true
			break
	await get_tree().process_frame
	var hit_result: Dictionary = enemy.last_damage_result
	var damage_amount := float(hit_result.get("hull_damage", 0.0)) + float(hit_result.get("shield_absorbed", 0.0))
	_check(
		freed_in_step and not is_instance_valid(probe_bolt)
		and lifetime_reach > target_distance
		and damage_amount > 0.0
		and elapsed > 2.5,
		"Real missile at k=%.1f survives past the old 2.5 s expiry and impacts a target at %.1f m (lifetime=%.2f s reach=%.1f m flight=%.2f s damage=%.1f)." % [
			scale, target_distance, bolt_lifetime, lifetime_reach, elapsed, damage_amount]
	)

## Debug velocity arrows must use unscaled steering_vector_scale on already
## scaled m/s velocities (15 m/s -> 36 m arrow, not 360 m), while unit-length
## steering directions scale by k separately.
func _run_capital_steering_arrow_check(battle, player: ShipController, scale: float, base_combat: Dictionary) -> void:
	if player.steering == null or battle._debug_overlay == null:
		_check(false, "Capital steering probe has steering state and tactical debug overlay.")
		return
	var base_arrow_scale := float(base_combat.get("debug", {}).get("steering_vector_scale", 2.4))
	var base_velocity := Vector3(15.0, 0.0, 0.0)
	player.steering.last_velocity = base_velocity
	player.steering.last_desired_velocity = base_velocity
	player.steering.last_separation = Vector3(1.0, 0.0, 0.0)
	player.steering.last_cohesion = Vector3(0.0, 0.0, 1.0)
	player.steering.last_alignment = Vector3(0.0, 0.0, -1.0)
	player.steering.last_avoidance = Vector3(-1.0, 0.0, 0.0)
	var lines: Array = []
	battle._debug_overlay._append_ship_debug(lines, player)
	var origin := player.global_position + Vector3.UP * 0.45
	var velocity_len := _arrow_shaft_length(lines, PaletteData.color("fx.steering.velocity"), origin)
	var desired_len := _arrow_shaft_length(lines, PaletteData.color("fx.steering.desired"), origin)
	var separation_len := _arrow_shaft_length(lines, PaletteData.color("fx.steering.separation"), origin)
	var cohesion_len := _arrow_shaft_length(lines, PaletteData.color("fx.steering.cohesion"), origin)
	var alignment_len := _arrow_shaft_length(lines, PaletteData.color("fx.steering.alignment"), origin)
	var avoidance_len := _arrow_shaft_length(lines, PaletteData.color("fx.steering.avoidance"), origin)
	var expected_velocity_len := base_velocity.length() * base_arrow_scale
	var expected_direction_len := base_arrow_scale * scale
	_check(
		absf(float(battle._debug_overlay._debug_config.get("steering_vector_scale", 0.0)) - base_arrow_scale) < 0.001
		and absf(velocity_len - expected_velocity_len) < 0.01
		and absf(desired_len - expected_velocity_len) < 0.01
		and absf(separation_len - expected_direction_len) < 0.01
		and absf(cohesion_len - expected_direction_len) < 0.01
		and absf(alignment_len - expected_direction_len) < 0.01
		and absf(avoidance_len - expected_direction_len) < 0.01,
		"Debug overlay draws 15 m/s velocity arrow at %.1f m (not %.1f m) and scales unit steering directions to %.1f m." % [
			velocity_len, expected_velocity_len * scale, separation_len]
	)

func _arrow_shaft_length(lines: Array, color: Color, origin: Vector3) -> float:
	for raw_line in lines:
		if not (raw_line is Array) or (raw_line as Array).size() < 3:
			continue
		var entry: Array = raw_line
		# Shaft segments all start at the steering origin and use the exact palette
		# color; matching origin avoids colliding palette hues (e.g. armor ticks).
		if entry[2] is Color and (entry[2] as Color).is_equal_approx(color) and (entry[0] as Vector3).is_equal_approx(origin):
			return (entry[0] as Vector3).distance_to(entry[1] as Vector3)
	return -1.0

## Builds a real Pennant carrier ShipDesign with six powered sensor_array modules
## and one powered missile_pod (rail/plasma/point-defense weapons removed).
func _build_six_sensor_missile_design() -> ShipDesign:
	var bp: Dictionary = (RosterStore.get_design_record("stock_pennant_carrier").get("blueprint", {}) as Dictionary).duplicate(true)
	var kept_modules: Array = []
	for raw_module in bp.get("modules", []):
		var m: Dictionary = raw_module
		if ["rail_cannon", "plasma_battery", "point_defense", "targeting_uplink"].has(str(m.get("type", ""))):
			continue
		kept_modules.append(m.duplicate(true))
	bp["modules"] = kept_modules
	var valid_ids := {}
	for m in kept_modules:
		valid_ids[str(m.get("id"))] = true
	var kept_links: Array = []
	for raw_link in bp.get("links", []):
		var link: Dictionary = raw_link
		if valid_ids.has(str(link.get("from_part"))) and valid_ids.has(str(link.get("to_part"))):
			kept_links.append(link)
	bp["links"] = kept_links
	var design := ShipDesign.from_dict(bp, Catalog.shipbuilding)
	_place_module_commit(design, "missile_pod", "frame_09_rack_port", "-y")
	var sensor_faces := ["+y", "+y", "+y", "+y", "-y"]
	for face in sensor_faces:
		_place_module_commit(design, "sensor_array", "frame_04_rack_port", str(face))
	ResourceNetworkScript.auto_route_missing(design, Catalog.components, Catalog.shipbuilding)
	return design

func _place_module_commit(design: ShipDesign, component_id: String, node_id: String, face: String) -> bool:
	var candidate := PlacementRuleEngine.preview_module(design, component_id, node_id, face, "", Catalog.shipbuilding, Catalog.components)
	if not candidate.valid:
		return false
	var result := PlacementRuleEngine.commit(design, candidate, Catalog.shipbuilding, Catalog.components)
	return result.ok

## 4v4 capital spawns spread to x=+/-1296: fitting the opening view to the
## resolved player fleet must put every blue ship and blue spawn inside the
## viewport (not merely satisfy a span-at-target ratio).
func _run_capital_opening_camera_4v4_check(main, record: Dictionary, scale: float) -> void:
	var records4: Array = [record, record, record, record]
	var all_records: Array = []
	all_records.append_array(records4)
	all_records.append_array(records4)
	var arena4: Dictionary = RosterStore.arena_for_records(RosterStore.get_arena("default_arena"), all_records)
	var layout4: Dictionary = RosterStore.extract_spawn_layout(arena4, 4)
	main._show_battle_config({
		"ok": true, "mode_size": 4, "arena_id": "default_arena", "arena": arena4,
		"player_fleet_id": "", "enemy_fleet_id": "",
		"player_fleet_name": "Capital 4v4", "enemy_fleet_name": "Capital 4v4",
		"player_slots": records4, "enemy_slots": records4,
		"player_summary": {}, "enemy_summary": {}, "return_target": "menu"
	})
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	var battle4 = main._current_screen
	var spawns_ok: bool = battle4 != null and battle4.get("_camera") != null and battle4._player_ships.size() == 4
	if spawns_ok:
		for ship in battle4._player_ships:
			if ship == null or not is_instance_valid(ship) or not battle4._camera.is_point_in_view(ship.global_position, 0.95):
				spawns_ok = false
		for raw_point in layout4.get("blue", []):
			if raw_point is Vector3 and not battle4._camera.is_point_in_view(raw_point, 0.95):
				spawns_ok = false
	var cam_dist4: float = float(battle4._camera.distance) if battle4 != null and battle4.get("_camera") != null else 0.0
	_check(spawns_ok, "Capital 4v4 opening camera fits every blue ship and resolved blue spawn inside the viewport (distance=%.1f)." % cam_dist4)
	get_tree().paused = false
	main._show_main_menu()
	await get_tree().process_frame
	await get_tree().process_frame

## Exercises the real DeployScreen with Pennant fleets selected through the UI
## and picker callbacks, verifying ArenaPreview receives an arena resolved from
## both selected fleets (340*scale x 200*scale bounds) rather than raw data.
func _run_capital_deploy_preview_checks(main, scale: float, rules: Dictionary) -> void:
	var prev_last_player := RosterStore.get_last_fleet_id()
	var prev_last_enemy := RosterStore.get_last_enemy_fleet_id()
	var pennant2: Dictionary = RosterStore.create_fleet("Capital Preview Pennant 2", 2)
	var pennant2_id := str(pennant2.get("id", ""))
	RosterStore.update_fleet_record(pennant2_id, {"slots": ["stock_pennant_carrier", "stock_pennant_carrier"]})
	var pennant4: Dictionary = RosterStore.create_fleet("Capital Preview Pennant 4", 4)
	var pennant4_id := str(pennant4.get("id", ""))
	RosterStore.update_fleet_record(pennant4_id, {"slots": ["stock_pennant_carrier", "stock_pennant_carrier", "stock_pennant_carrier", "stock_pennant_carrier"]})

	var small_fleet_id := "stock_fleet_2_picket"
	var expected_half_x := float(rules.get("half_x", 0.0)) * scale
	var expected_half_z := float(rules.get("half_z", 0.0)) * scale
	main._show_deploy(pennant2_id, false, false, small_fleet_id)
	await get_tree().process_frame
	await get_tree().process_frame
	var deploy = main._current_screen
	if deploy == null or deploy.get("_arena_preview") == null:
		_check(false, "Deploy screen with capital preview stages ArenaPreview.")
		RosterStore.delete_fleet(pennant2_id)
		RosterStore.delete_fleet(pennant4_id)
		return
	var preview = deploy._arena_preview
	var bounds_a: Dictionary = preview.get_preview_bounds()
	var resolved_a: Dictionary = RosterStore.arena_for_records(
		RosterStore.get_arena("default_arena"),
		[RosterStore.get_design_record("stock_pennant_carrier"), RosterStore.get_design_record("stock_pennant_carrier")]
	)
	_check(
		str(deploy._player_fleet_id) == pennant2_id and bool(preview.arena.get("capital", false))
		and absf(float(preview.arena.get("engagement_scale", 0.0)) - scale) < 0.001
		and absf(float(bounds_a.get("half_x", 0.0)) - expected_half_x) < 0.001
		and absf(float(bounds_a.get("half_z", 0.0)) - expected_half_z) < 0.001
		and absf(float(bounds_a.get("half_y", -1.0)) - float(rules.get("half_y", 0.0)) * scale) < 0.001
		and float(bounds_a.get("half_y", 0.0)) > 0.0
		and _preview_layout_matches(preview, resolved_a, 2)
		and preview.get_slab_depth_pixels(200.0, float(bounds_a.get("half_y", 0.0)), float(bounds_a.get("half_z", 1000.0))) > 0.0
		and preview.get_slab_depth_pixels(200.0, 0.0, float(bounds_a.get("half_z", 1000.0))) < 0.001,
		"DeployScreen shows resolved capital bounds (%.0f x %.0f, real half_y=%.0f) and slab elevation strip for Pennant fleets." % [
			float(bounds_a.get("half_x", 0.0)), float(bounds_a.get("half_z", 0.0)), float(bounds_a.get("half_y", 0.0))]
	)

	# Switch player picker to a small fleet via the real callback: preview returns to k=1.
	var small_index := _picker_index_for_metadata(deploy._player_picker, small_fleet_id)
	if small_index >= 0:
		deploy._on_player_picker_selected(small_index)
	var bounds_small: Dictionary = preview.get_preview_bounds()
	_check(
		small_index >= 0 and not bool(preview.arena.get("capital", false))
		and float(bounds_small.get("half_x", 99999.0)) < 1000.0 and float(bounds_small.get("half_z", 99999.0)) < 1000.0,
		"DeployScreen picker switch back to a small fleet restores the k=1 preview bounds."
	)

	# Player small + enemy Pennant via the enemy picker proves BOTH fleets feed arena_for_records.
	var enemy_pennant_index := _picker_index_for_metadata(deploy._enemy_picker, pennant2_id)
	if enemy_pennant_index >= 0:
		deploy._on_enemy_picker_selected(enemy_pennant_index)
	var bounds_b: Dictionary = preview.get_preview_bounds()
	_check(
		enemy_pennant_index >= 0 and str(deploy.get_selected_enemy_fleet_id()) == pennant2_id
		and str(deploy.get_selected_player_fleet_id()) == small_fleet_id
		and bool(preview.arena.get("capital", false))
		and absf(float(bounds_b.get("half_x", 0.0)) - expected_half_x) < 0.001
		and absf(float(bounds_b.get("half_z", 0.0)) - expected_half_z) < 0.001
		and _preview_layout_matches(preview, resolved_a, 2),
		"DeployScreen resolves capital preview bounds from the enemy fleet too when player fleet is small."
	)

	# 4v4 Pennant player fleet: mode size switches to 4 and still frames the scaled arena.
	deploy.set_player_fleet(pennant4_id)
	await get_tree().process_frame
	var bounds_c: Dictionary = preview.get_preview_bounds()
	var resolved_c: Dictionary = RosterStore.arena_for_records(
		RosterStore.get_arena("default_arena"),
		[
			RosterStore.get_design_record("stock_pennant_carrier"), RosterStore.get_design_record("stock_pennant_carrier"),
			RosterStore.get_design_record("stock_pennant_carrier"), RosterStore.get_design_record("stock_pennant_carrier")
		]
	)
	_check(
		int(preview.mode_size) == 4 and str(deploy.get_selected_player_fleet_id()) == pennant4_id
		and absf(float(bounds_c.get("half_x", 0.0)) - expected_half_x) < 0.001
		and absf(float(bounds_c.get("half_z", 0.0)) - expected_half_z) < 0.001
		and _preview_layout_matches(preview, resolved_c, 4),
		"DeployScreen 4v4 Pennant selection keeps resolved capital bounds and shows all four scaled blue spawns."
	)

	# Slab-depth rendering helper still draws elevation strip when half_y > 0.
	_check(
		preview.get_slab_depth_pixels(200.0, 50.0, float(bounds_c.get("half_z", 1000.0))) > 0.0,
		"DeployScreen ArenaPreview draws slab depth when half_y is present."
	)

	RosterStore.delete_fleet(pennant2_id)
	RosterStore.delete_fleet(pennant4_id)
	if not prev_last_player.is_empty() and RosterStore.has_fleet(prev_last_player):
		RosterStore.remember_fleet(prev_last_player)
	if not prev_last_enemy.is_empty() and RosterStore.has_fleet(prev_last_enemy):
		RosterStore.remember_enemy_fleet(prev_last_enemy)
	get_tree().paused = false
	main._show_main_menu()
	await get_tree().process_frame
	await get_tree().process_frame

func _picker_index_for_metadata(picker: OptionButton, metadata_value: String) -> int:
	if picker == null:
		return -1
	for index in range(picker.item_count):
		if str(picker.get_item_metadata(index)) == metadata_value:
			return index
	return -1

func _preview_layout_matches(preview, expected_arena: Dictionary, mode_size: int) -> bool:
	var expected_layout := RosterStore.extract_spawn_layout(expected_arena, mode_size)
	var actual_blue: Array = preview._layout.get("blue", []) if preview._layout.get("blue", []) is Array else []
	var actual_red: Array = preview._layout.get("red", []) if preview._layout.get("red", []) is Array else []
	var expected_blue: Array = expected_layout.get("blue", []) if expected_layout.get("blue", []) is Array else []
	var expected_red: Array = expected_layout.get("red", []) if expected_layout.get("red", []) is Array else []
	if actual_blue.size() != expected_blue.size() or actual_red.size() != expected_red.size() or actual_blue.is_empty():
		return false
	for index in range(actual_blue.size()):
		if (actual_blue[index] as Vector3).distance_to(expected_blue[index] as Vector3) > 0.01:
			return false
		if (actual_red[index] as Vector3).distance_to(expected_red[index] as Vector3) > 0.01:
			return false
	return true

func _run_tactical_scenarios(main, trial_design: ShipDesign) -> void:
	await _scenario_turret_traversal(main, trial_design)
	await _scenario_flanking_differential(main, trial_design)
	await _scenario_formation_move(main, trial_design)
	await _scenario_queued_attack_move(main, trial_design)
	await _scenario_queued_move_sequence(main, trial_design)
	await _scenario_hold_fire(main, trial_design)
	await _scenario_cancel_last_order(main, trial_design)
	await _scenario_attack_move_los(main, trial_design)
	await _scenario_move_to_obstacle(main, trial_design)
	await _scenario_live_systems_cascade(main)
	await _scenario_live_systems_reroute(main)
	await _scenario_structural_severing_detachment(main)
	await _scenario_structural_subsystem_loss(main)
	await _scenario_spaced_armor_penetration(main)
	await _scenario_tuned_focus_fire(main)
	await _scenario_pressure_decompression(main)
	await _scenario_module_fuel_runtime(main)
	await _scenario_impact_fx(main)

func _open_paused_battle(main, design: ShipDesign):
	main._show_battle(design.duplicate_design())
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	battle._toggle_pause()
	return battle

func _open_legacy_enemy_battle(main, design: ShipDesign):
	var config: Dictionary = RosterStore.build_legacy_trial_config(design.duplicate_design())
	if not bool(config.get("ok", false)):
		return await _open_paused_battle(main, design)
	var legacy_slots: Array = []
	for raw_slot in config.get("player_slots", []):
		if raw_slot is Dictionary:
			legacy_slots.append((raw_slot as Dictionary).duplicate(true))
	if not legacy_slots.is_empty():
		config["enemy_slots"] = legacy_slots
	main._show_battle_config(config)
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	battle._toggle_pause()
	return battle

func _stage_ship(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	ship.global_position = point
	ship.rotation.y = yaw
	ship.velocity = Vector3.ZERO

func _park_ship(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	_stage_ship(ship, point, yaw)
	ship.max_speed = 0.0
	ship.sensor_range = 0.0
	ship.set_roe_stance("hold_fire")

func _scenario_turret_traversal(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	_check(battle != null and battle.has_method("advance_simulation"), "Tactical battle exposes manual fixed-tick stepping.")
	_check(battle._tick_rate == 60 and absf(battle._tick_delta - 1.0 / 60.0) < 0.0001, "Battle runs at a 60 Hz fixed simulation tick.")
	_check(battle._debug_overlay != null and battle._debug_button != null, "Battle creates the tactical debug overlay and toggle.")
	_check(battle._command_status_label != null and battle._roe_option != null and battle._formation_option != null, "Battle builds the command card with ROE and formation controls.")
	var tick_before: int = battle._simulation_tick
	await get_tree().process_frame
	await get_tree().process_frame
	_check(battle._simulation_tick == tick_before, "Paused frames do not advance the fixed simulation tick.")
	battle.advance_simulation(1.0 / 60.0)
	_check(battle._simulation_tick == tick_before + 1, "advance_simulation steps exactly one fixed tick per 1/60 second.")
	battle._toggle_debug_overlay()
	_check(battle._debug_enabled and battle._debug_overlay.debug_enabled and battle._debug_button.text.contains("ON"), "Debug toggle enables tactical debug visualization.")
	battle._debug_overlay.refresh()
	_check(battle._debug_overlay._debug_instance.visible, "Debug overlay renders firing arcs, shield arcs, and steering vectors when enabled.")
	battle._toggle_debug_overlay()
	_check(not battle._debug_enabled and not battle._debug_overlay.debug_enabled, "Debug toggle disables tactical debug visualization.")
	_check(not battle._debug_overlay._debug_instance.visible, "Debug overlay clears its geometry when disabled.")

	var player: ShipController = battle._player_ships[0]
	var target: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3.ZERO, 0.0)
	player.max_speed = 0.0
	player.sensor_range = 110.0
	player.set_roe_stance("aggressive")
	for mount in player.mount_components:
		mount.reset_tracking("test_setup")
		mount.current_yaw = 0.0
		mount.current_pitch = 0.0
	_park_ship(target, Vector3(30.0, 0.0, 0.0), PI)
	target.hull_hp = 40.0
	target.hull_max = 40.0
	target.hull_repair = 0.0
	target.defense.clear_shields()
	target._refresh_defense_mirror()
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[1], Vector3(-65.0, 0.0, -55.0))
	_check(absf(rad_to_deg(player.mount_components[0].current_yaw)) < 0.001, "Turreted mount begins at its rest yaw before target acquisition.")

	var states_observed := {"idle": true}
	for step in range(12):
		battle.advance_simulation(1.0 / 60.0)
		for mount in player.mount_components:
			states_observed[mount.state] = true
	var yaw_after_initial: float = rad_to_deg(player.mount_components[0].current_yaw)
	_check(yaw_after_initial > 5.0 and yaw_after_initial < 60.0, "Turret traverses gradually toward an off-bore target instead of snapping.")
	var shots_before := 0
	for mount in player.mount_components:
		shots_before += mount.total_shots
	_check(shots_before == 0 and target.alive, "Mounts hold fire while still traversing off-bore.")

	var max_yaw_deg := yaw_after_initial
	var ticks := 0
	while target.alive and ticks < 900:
		battle.advance_simulation(1.0 / 60.0)
		ticks += 1
		for mount in player.mount_components:
			states_observed[mount.state] = true
			max_yaw_deg = maxf(max_yaw_deg, rad_to_deg(mount.current_yaw))
	var total_shots := 0
	for mount in player.mount_components:
		total_shots += mount.total_shots
	_check(not target.alive, "Traversing turrets destroy an in-range target.")
	_check(total_shots > 0, "Turrets fire after completing traversal and acquisition.")
	_check(max_yaw_deg >= 85.0, "Turret yaw tracks the target across its firing arc.")
	_check(states_observed.has("idle") and states_observed.has("acquiring") and states_observed.has("tracking") and states_observed.has("firing") and states_observed.has("cooldown"), "Fire-control FSM visits Idle, Acquiring, Tracking, Firing, and Cooldown.")
	battle._toggle_debug_overlay()
	battle._refresh_hud()
	var telemetry_report: String = battle.get_telemetry_report_text()
	_check(
		battle._debug_enabled and battle._telemetry_panel != null and battle._telemetry_panel.visible
		and battle._telemetry_label != null and battle._telemetry_label.text.contains("heavy threshold")
		and battle._telemetry_label.text.contains("hits") and battle._telemetry_label.text.contains("dmg"),
		"F3 debug overlay shows the combat telemetry HUD with per-engagement hit and damage counters."
	)
	_check(
		not telemetry_report.is_empty() and telemetry_report.contains("TELEMETRY ")
		and telemetry_report.contains("time_to_first_hit=") and telemetry_report.contains("edge_damage_concentration="),
		"Battle telemetry is also exposed as a complete console/report string."
	)
	battle._toggle_debug_overlay()
	_check(not battle._debug_enabled and not battle._telemetry_panel.visible, "Disabling F3 hides the telemetry HUD panel.")

func _scenario_flanking_differential(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var fore_ship: ShipController = battle._player_ships[0]
	var flank_ship: ShipController = battle._player_ships[1]
	fore_ship.rotation.y = 0.0
	flank_ship.rotation.y = 0.0
	var fore_before: float = float(fore_ship.defense.get_arc("fore").get("shield_hp", 0.0))
	var starboard_before: float = float(flank_ship.defense.get_arc("starboard").get("shield_hp", 0.0))
	var hull_before: float = fore_ship.hull_hp
	var fore_result: Dictionary = fore_ship.apply_damage(600.0, fore_ship.global_position, Vector3(0.0, 0.0, 1.0))
	var flank_result: Dictionary = flank_ship.apply_damage(600.0, flank_ship.global_position, Vector3(-1.0, 0.0, 0.0))
	_check(str(fore_result.get("arc", "")) == "fore", "Impact from dead ahead resolves against the fore defense arc.")
	_check(str(flank_result.get("arc", "")) == "starboard", "Impact from the starboard beam resolves against the starboard defense arc.")
	_check(float(flank_result.get("hull_damage", 0.0)) > float(fore_result.get("hull_damage", 0.0)), "Flank hits deal more hull damage than fore hits on an identical ship.")
	_check(float(flank_result.get("shield_absorbed", 0.0)) < float(fore_result.get("shield_absorbed", 0.0)), "Fore shields absorb more damage than flank shields.")
	_check(float(fore_ship.defense.get_arc("fore").get("shield_hp", 0.0)) < fore_before, "Fore shield arc loses charge when hit from the front.")
	_check(absf(float(fore_ship.defense.get_arc("aft").get("shield_hp", 0.0)) - float(fore_ship.defense.get_arc("aft").get("shield_max", 0.0))) < 0.001, "A fore hit leaves the aft shield arc untouched.")
	_check(float(flank_ship.defense.get_arc("starboard").get("shield_hp", 0.0)) < starboard_before and absf(float(flank_ship.defense.get_arc("port").get("shield_hp", 0.0)) - float(flank_ship.defense.get_arc("port").get("shield_max", 0.0))) < 0.001, "A starboard hit drains only the starboard shield arc.")
	_check(fore_ship.hull_hp < hull_before and fore_ship.alive, "Directional damage applies hull damage while the ship survives.")
	_check(fore_ship.shield_hp < fore_ship.shield_max and absf(fore_ship.shield_hp - fore_ship.defense.get_total_shield()) < 0.01, "Directional shield mirror stays consistent with arc totals.")

func _scenario_formation_move(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var ship_a: ShipController = battle._player_ships[0]
	var ship_b: ShipController = battle._player_ships[1]
	for ship in battle._player_ships:
		ship.set_roe_stance("hold_fire")
	_park_ship(battle._enemy_ships[0], Vector3(-65.0, 0.0, -50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))
	_stage_ship(ship_a, Vector3(-14.0, 0.0, 28.0), 0.0)
	_stage_ship(ship_b, Vector3(14.0, 0.0, 28.0), 0.0)
	var members: Array[ShipController] = [ship_a, ship_b]
	var destination := Vector3(0.0, 0.0, 10.0)
	battle._set_selection(members)
	battle._issue_group_ground_order(members, destination, false, false)
	var groups: Array = battle.get_formation_groups()
	_check(groups.size() == 1, "A group ground order creates one formation group.")
	if groups.is_empty():
		return
	var group = groups[0]
	var templates: Dictionary = battle.get_combat_config().get("formations", {}).get("templates", {})
	var template: Dictionary = templates.get(str(group.template_id), {})
	var expected_spacing := float(template.get("spacing", 0.0))
	var slot_distance: float = group.slot_target(0).distance_to(group.slot_target(1))
	_check(slot_distance >= expected_spacing - 0.001, "Formation slots keep the template spacing.")
	var formations_config: Dictionary = battle.get_combat_config().get("formations", {})
	var clearance := float(formations_config.get("footprint_clearance", 0.0))
	var dimensions: Dictionary = ship_a.hull.get("dimensions", {})
	_check(float(group.template.get("spacing", 0.0)) >= float(dimensions.get("width", 0.0)) + clearance - 0.001, "Formation columns clear the largest member hull width.")
	_check(float(group.template.get("row_spacing", 0.0)) >= float(dimensions.get("length", 0.0)) + clearance - 0.001, "Formation rows clear the largest member hull length.")
	battle.advance_simulation(1.0 / 60.0)
	_check(ship_a.formation.is_active() and ship_b.formation.is_active() and ship_a.formation.slot_index != ship_b.formation.slot_index, "Each member receives a distinct formation slot.")
	_check(ship_a.get_order_preview().size() == 1 and str(ship_a.get_order_preview()[0].get("label", "")) == "Move", "Formation members receive a move order.")
	_check(ship_a.get_waypoints().size() == 1, "Formation movement exposes waypoint feedback.")
	battle._refresh_hud()
	_check(battle._command_status_label.text.contains("FORMATION"), "Command card reports the active formation and slot.")
	battle.advance_simulation(0.6)
	_check(not group.arrived, "Formation is still en route during its move.")
	_check(absf(group.slot_target(0).distance_to(group.slot_target(1)) - slot_distance) < 0.001, "Slot spacing holds while the formation moves.")
	var mid_separation := ship_a.global_position.distance_to(ship_b.global_position)
	_check(mid_separation > 4.0, "Formation members do not collapse into each other mid-move.")
	_check(ship_a.global_position.distance_to(Vector3(-14.0, 0.0, 28.0)) > 0.5 and ship_b.global_position.distance_to(Vector3(14.0, 0.0, 28.0)) > 0.5, "Both formation members advance on their move order.")
	battle.advance_simulation(12.0)
	var offsets: Array[Vector3] = group.get_slot_offsets()
	var expected_a: Vector3 = destination + offsets[0]
	var expected_b: Vector3 = destination + offsets[1]
	_check(ship_a.global_position.distance_to(expected_a) < 3.0 and ship_b.global_position.distance_to(expected_b) < 3.0, "Formation members arrive at their assigned slots.")
	var final_separation := ship_a.global_position.distance_to(ship_b.global_position)
	_check(final_separation >= 5.0 and final_separation <= 11.5, "Formation settles with clean spacing and no stacking.")
	_check(ship_a.get_order_preview().is_empty() and ship_b.get_order_preview().is_empty(), "Formation move orders complete on arrival.")

func _scenario_queued_attack_move(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var dummy: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3(-52.0, 0.0, 48.0), 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 110.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, -50.0))
	_park_ship(dummy, Vector3(-30.0, 0.0, -42.0), PI)
	dummy.hull_hp = 25.0
	dummy.hull_max = 25.0
	dummy.hull_repair = 0.0
	dummy.defense.clear_shields()
	dummy._refresh_defense_mirror()
	_park_ship(battle._enemy_ships[1], Vector3(68.0, 0.0, -53.0))

	var waypoint := Vector3(-58.0, 0.0, 50.0)
	var destination := Vector3(-55.0, 0.0, 25.0)
	var selection: Array[ShipController] = [player]
	battle._set_selection(selection)
	player.issue_move(waypoint)
	player.issue_attack_move(destination, true)
	_check(player.get_order_preview().size() == 2, "Shift-queued move and attack-move both stay in the command queue.")
	_check(player.get_waypoints().size() == 2, "Queued orders expose two waypoint markers.")
	_check(str(player.get_order_preview()[1].get("type", "")) == "attack_move", "Shift-queue appends the attack-move behind the active move.")
	battle._refresh_hud()
	var card_text: String = battle._command_status_label.text
	_check(card_text.contains("QUEUED: 2") and card_text.contains("Attack-Move"), "Command card reflects the queued orders.")
	battle._debug_overlay.refresh()
	_check(battle._debug_overlay._order_instance.visible, "Waypoint markers render for selected ships with queued orders.")

	var saw_move := false
	var saw_attack_move := false
	var saw_engagement := false
	var dummy_destroyed := false
	var arrived := false
	for tick_index in range(900):
		battle.advance_simulation(1.0 / 60.0)
		var order_type: String = str(player.get_current_order().get("type", ""))
		if order_type == "move":
			saw_move = true
		elif order_type == "attack_move":
			saw_attack_move = true
			if dummy.alive and player.is_engaged_this_tick():
				saw_engagement = true
		if not dummy.alive:
			dummy_destroyed = true
		if dummy_destroyed and player.get_order_preview().is_empty():
			arrived = true
			break
	_check(saw_move, "Queued move order executes first.")
	_check(saw_attack_move, "Queued attack-move becomes active after the move completes.")
	_check(saw_engagement, "Attack-move scans for threats and engages an enemy along its route.")
	_check(dummy_destroyed, "Attack-move destroys the engaged threat.")
	_check(arrived and player.global_position.distance_to(destination) <= 3.0, "Attack-move resumes movement and reaches its destination after the threat is gone.")
	_check(player.get_order_preview().is_empty(), "Queued orders are consumed in sequence.")

func _scenario_queued_move_sequence(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var dummy: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3(0.0, 0.0, 30.0), 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 110.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, -50.0))
	_park_ship(dummy, Vector3(0.0, 0.0, 10.0), PI)
	dummy.hull_repair = 0.0
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))

	var waypoint := Vector3(0.0, 0.0, 20.0)
	var destination := Vector3(25.0, 0.0, 35.0)
	player.issue_move(waypoint)
	player.issue_move(destination, true)
	var preview := player.get_order_preview()
	_check(preview.size() == 2, "Two shift-queued move orders are stored.")
	var second_id := int(preview[1].get("id", 0)) if preview.size() == 2 else 0
	var second_started := false
	var finished := false
	for tick_index in range(720):
		battle.advance_simulation(1.0 / 60.0)
		var current_id := int(player.get_current_order().get("id", 0))
		if current_id == second_id and second_id != 0:
			second_started = true
		if player.get_order_preview().is_empty():
			finished = true
			break
	_check(second_started, "A queued second move starts after the first arrives even with a hostile in weapon range.")
	_check(finished and player.global_position.distance_to(destination) <= 2.5, "Queued move sequence reaches its final destination.")

func _scenario_hold_fire(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var target: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3.ZERO, 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 110.0
	_park_ship(target, Vector3(0.0, 0.0, -30.0), PI)
	target.hull_repair = 0.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, 50.0))
	var selection: Array[ShipController] = [player]
	battle._set_selection(selection)
	battle._apply_roe_stance("hold_fire")
	battle._refresh_hud()
	_check(player.get_roe_stance() == "hold_fire" and not player.roe.can_fire(), "Hold Fire command sets the selected ship's ROE stance.")
	_check(battle._command_status_label.text.contains("Hold Fire"), "Command card shows the Hold Fire stance.")
	_check(battle._roe_option.item_count == 5 and str(battle._roe_option.get_item_metadata(battle._roe_option.selected)) == "hold_fire", "Command card ROE selector follows the active stance.")
	battle.advance_simulation(2.0)
	var hold_shots := 0
	for mount in player.mount_components:
		hold_shots += mount.total_shots
	_check(hold_shots == 0, "Hold Fire prevents weapon release while enemies are in range.")
	_check(absf(target.shield_hp - target.shield_max) < 0.01 and absf(target.hull_hp - target.hull_max) < 0.01, "Hold Fire leaves an in-range enemy undamaged.")
	_check(player.global_position.distance_to(Vector3.ZERO) < 0.5, "Hold Fire ship remains stationary without pursuing.")
	battle._apply_roe_stance("aggressive")
	battle._refresh_hud()
	_check(player.get_roe_stance() == "aggressive" and player.roe.can_fire(), "Changing ROE back to Aggressive restores weapons free.")
	_check(battle._command_status_label.text.contains("Aggressive"), "Command card updates after the ROE change.")
	battle.advance_simulation(2.0)
	var free_shots := 0
	for mount in player.mount_components:
		free_shots += mount.total_shots
	_check(free_shots > 0, "Aggressive ROE resumes fire on the same target.")
	_check(target.shield_hp < target.shield_max - 0.5 or target.hull_hp < target.hull_max - 0.5, "Restored fire damages the target's directional defenses.")

func _scenario_cancel_last_order(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	_stage_ship(player, Vector3(0.0, 0.0, 40.0), 0.0)
	player.set_roe_stance("hold_fire")
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[0], Vector3(-65.0, 0.0, -50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))
	player.issue_move(Vector3(0.0, 0.0, 15.0))
	battle.advance_simulation(0.6)
	_check(player.velocity.length() > 0.1, "Ship builds velocity before testing queued-order cancellation.")
	var active_id := int(player.get_current_order().get("id", 0))
	player.issue_move(Vector3(0.0, 0.0, -10.0), true)
	player.cancel_last_order()
	_check(
		player.get_order_preview().size() == 1 and int(player.get_current_order().get("id", 0)) == active_id,
		"Canceling the last queued order preserves the active order."
	)
	_check(player.velocity.length() > 0.1, "Canceling a trailing queued order does not interrupt active movement.")
	var z_after_cancel := player.global_position.z
	battle.advance_simulation(0.4)
	_check(
		player.get_order_preview().size() == 1 and player.global_position.z < z_after_cancel - 0.1,
		"Active movement continues after canceling a queued follow-up order."
	)
	player.cancel_last_order()
	_check(player.get_order_preview().is_empty() and player.velocity.length() < 0.01, "Canceling the sole active order clears the queue and stops the ship.")

func _scenario_attack_move_los(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var target: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3(10.0, 0.0, 12.0), 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 60.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(target, Vector3(52.0, 0.0, 12.0), PI)
	target.hull_repair = 0.0
	_park_ship(battle._enemy_ships[1], Vector3(-65.0, 0.0, -50.0))
	_check(not battle.has_line_of_sight(player.global_position, target.global_position), "Obstacle blocks line of sight between staged ships.")
	var start_position := player.global_position
	var destination := Vector3(-10.0, 0.0, 12.0)
	player.issue_attack_move(destination)
	battle.advance_simulation(0.8)
	_check(player.global_position.distance_to(start_position) > 1.0, "Attack-move keeps advancing when the only threat is line-of-sight blocked.")
	var arrived := false
	for tick_index in range(720):
		battle.advance_simulation(1.0 / 60.0)
		if player.get_order_preview().is_empty() and player.global_position.distance_to(destination) <= 3.0:
			arrived = true
			break
	_check(
		arrived,
		"Attack-move reaches its destination instead of stalling on an unengageable blocked threat."
	)

func _scenario_move_to_obstacle(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var obstacles: Array[Dictionary] = battle.get_obstacles()
	var obstacle: Dictionary = obstacles[0]
	var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
	var obstacle_radius := float(obstacle.get("radius", 0.0))
	_stage_ship(player, obstacle_position + Vector3(23.0, 0.0, 0.0), 0.0)
	player.set_roe_stance("hold_fire")
	player.sensor_range = 0.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[0], Vector3(-65.0, 0.0, -50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))
	player.issue_move(obstacle_position)
	var order_position: Vector3 = player.get_current_order().get("position", obstacle_position)
	_check(order_position.distance_to(obstacle_position) >= obstacle_radius, "Move destinations inside an obstacle are projected to its edge.")
	battle.advance_simulation(10.0)
	_check(player.get_order_preview().is_empty(), "Move to an obstacle-projected destination completes.")
	_check(player.global_position.distance_to(obstacle_position) >= obstacle_radius, "Ship remains outside obstacle geometry after arrival.")

func _make_live_system_test_design(with_damage_control: bool, manual_weapon_link: bool = false) -> ShipDesign:
	var modules: Array = [
		{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
		{"id": "m001", "node": "n2", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
		{"id": "m002", "node": "n1", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]},
		{"id": "m003", "node": "n3", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]}
	]
	if with_damage_control:
		modules.append({"id": "m004", "node": "n2", "type": "damage_control", "normal": [0.0, 1.0, 0.0]})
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
	if manual_weapon_link:
		for raw_link in design.links:
			var link: Dictionary = raw_link
			if str(link.get("resource_type", "")) == "power" and (str(link.get("from_part", "")) == "m001" or str(link.get("to_part", "")) == "m001"):
				link["manual"] = true
	return design

func _sever_edge_with_ray(ship: ShipController, edge_id: String, damage: float = 500.0) -> Dictionary:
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

func _stage_live_system_battle(main, design: ShipDesign):
	var battle = await _open_paused_battle(main, design)
	var target: ShipController = battle._player_ships[0]
	_stage_ship(target, Vector3.ZERO, 0.0)
	_park_ship(battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")
	return {"battle": battle, "target": target}

func _scenario_live_systems_cascade(main) -> void:
	var staged = await _stage_live_system_battle(main, _make_live_system_test_design(false))
	var battle = staged.get("battle")
	var target: ShipController = staged.get("target")
	var target_id := target._telemetry_id()
	_check(
		float(target.stats.get("weapon_dps", 0.0)) > 0.0
		and float(target.stats.get("thrust", 0.0)) > 0.0
		and int(target.stats.get("offline_module_count", -1)) == 0
		and target.mount_components.size() == 1 and target.mount_components[0].online,
		"Live-system fixture starts fully routed with online weapon, engine, and mounts."
	)
	target.mount_components[0].current_yaw = deg_to_rad(42.0)
	target.mount_components[0].current_pitch = deg_to_rad(12.0)
	target.set_roe_stance("aggressive")
	target.sensor_range = 120.0
	target.order_queue.issue(OrderQueueComponentScript.TYPE_GUARD, {"position": Vector3.ZERO}, false, 0)
	battle.advance_simulation(1.0 / 60.0)
	target.set_roe_stance("hold_fire")
	target.sensor_range = 0.0
	var mount_before: MountComponentScript = target.mount_components[0]
	var pre_sever_yaw := mount_before.current_yaw
	var result: Dictionary = _sever_edge_with_ray(target, "e001", 500.0)
	var hit_edge := false
	for raw_hit in result.get("structural", {}).get("edges_hit", []):
		if raw_hit is Dictionary and str((raw_hit as Dictionary).get("id", "")) == "e001":
			hit_edge = true
	var mount_after: MountComponentScript = target.mount_components[0]
	var events: Array = battle.get_system_events()
	var weapon_event: Dictionary = {}
	for raw_event in events:
		if raw_event is Dictionary and str((raw_event as Dictionary).get("module_id", "")) == "m001" and str((raw_event as Dictionary).get("kind", "")) == "module_offline":
			weapon_event = raw_event
	_check(
		hit_edge and target.alive
		and bool(mount_after.online) == false
		and str(mount_after.state) == MountComponentScript.STATE_OFFLINE
		and mount_after.target_ref == null
		and absf(mount_after.current_yaw - pre_sever_yaw) < 0.001,
		"Force-severing a conduit-carrying edge drops the target and puts the mount Offline at the tick boundary without snapping yaw."
	)
	_check(
		not weapon_event.is_empty()
		and str(weapon_event.get("kind", "")) == "module_offline"
		and str(weapon_event.get("module_id", "")) == "m001"
		and str(weapon_event.get("category", "")) == "weapon"
		and str(weapon_event.get("cause", "")) == "route_severed"
		and not str(weapon_event.get("link_id", "")).is_empty()
		and weapon_event.has("tick")
		and not target.system_events.is_empty(),
		"Severing the route emits system_events with kind, module_id, category, cause route_severed, link_id, and tick."
	)
	var log_text := "\n".join(battle.get_battle_log())
	_check(
		log_text.contains("Battery offline") and log_text.contains("power trunk")
		and log_text.contains("severed") and battle._battle_log_label.text.contains("Battery offline"),
		"Battle log groups the offline transition into a readable cause line naming the severed power trunk."
	)
	_check(
		float(target.stats.get("weapon_dps", -1.0)) <= 0.001
		and float(target.stats.get("installed_weapon_dps", 0.0)) > 0.0
		and float(target.stats.get("max_weapon_range", -1.0)) <= 0.001
		and int(target.stats.get("offline_module_count", 0)) >= 1,
		"Online DPS and weapon range drop to zero while installed weapon totals remain recorded."
	)
	battle.advance_simulation(0.6)
	_check(
		str(mount_after.state) == MountComponentScript.STATE_OFFLINE
		and absf(mount_after.current_yaw - mount_after.rest_yaw) < 0.001
		and absf(mount_after.current_pitch) < 0.001
		and mount_after.total_shots == 0,
		"Offline mount slumps to rest_yaw over offline_mount_rest_delay and never fires while offline."
	)
	var selected_live: Array[ShipController] = [target]
	battle._set_selection(selected_live)
	battle._refresh_hud()
	var offline_count := int(target.stats.get("offline_module_count", 0))
	_check(
		battle._selection_label.text.contains("SYSTEMS OFFLINE")
		and battle._offline_badge_label != null and battle._offline_badge_label.visible
		and battle._offline_badge_label.text == "OFFLINE %d" % offline_count,
		"HUD ship status shows an offline badge/count when modules lose their route."
	)
	var engagement: Dictionary = battle.telemetry.get_engagement(target_id)
	var systems_summary: Dictionary = battle.telemetry.report().get("systems", {})
	_check(
		int(engagement.get("offline_count", 0)) >= 1
		and float(engagement.get("time_to_first_offline", -1.0)) >= 0.0
		and float(engagement.get("module_offline_duration", {}).get("m001", 0.0)) > 0.0
		and int(systems_summary.get("offline_count", 0)) >= 1,
		"CombatTelemetry records offline count, time to first offline, and per-module offline duration."
	)
	var fx_state: Dictionary = battle._impact_effects.get_debug_state()
	var fx_spawned: Dictionary = battle.get_impact_fx_counters()
	_check(
		int(fx_spawned.get("by_kind", {}).get("system_offline", 0)) >= 1
		and int(fx_spawned.get("spawned", 0)) > 0,
		"ImpactEffects subscribes to offline transitions for a small deterministic spark burst."
	)
	battle._toggle_debug_overlay()
	var target_visual: Dictionary = target.get_visual_result()
	var module_nodes: Dictionary = target_visual.get("module_nodes", {})
	var link_nodes: Dictionary = target_visual.get("link_nodes", {})
	var offline_module_color := Color(0.0, 0.0, 0.0, 0.0)
	if module_nodes.has("m001"):
		offline_module_color = _first_mesh_color(module_nodes["m001"])
	var blocked_link_color := Color(0.0, 0.0, 0.0, 0.0)
	var link_blocked_found := false
	for raw_link_id in link_nodes.keys():
		var link: Dictionary = target.structural_state.get("link_states", {})
		if str(link.get(str(raw_link_id), "")) == "blocked":
			blocked_link_color = _first_mesh_color(link_nodes[raw_link_id])
			link_blocked_found = true
			break
	_check(
		battle._debug_enabled and bool(target._debug_visual_mode)
		and module_nodes.size() > 0 and link_nodes.size() > 0
		and _color_difference(offline_module_color, PaletteData.color("ship.mount.offline")) < 0.05
		and link_blocked_found and _color_difference(blocked_link_color, PaletteData.color("ship.network.blocked")) < 0.05,
		"F3 tints offline modules with ship.mount.offline and draws severed links with the existing blocked color."
	)
	battle._toggle_debug_overlay()
	# Engine loss => zero online thrust and drift with velocity preserved.
	var drift_staged = await _stage_live_system_battle(main, _make_live_system_test_design(false))
	var drift_battle = drift_staged.get("battle")
	var drifter: ShipController = drift_staged.get("target")
	var drift_result: Dictionary = _sever_edge_with_ray(drifter, "e000", 500.0)
	var drift_hit := false
	for raw_hit in drift_result.get("structural", {}).get("edges_hit", []):
		if raw_hit is Dictionary and str((raw_hit as Dictionary).get("id", "")) == "e000":
			drift_hit = true
	drifter.velocity = Vector3(3.0, 0.0, -1.0)
	drifter.sensor_range = 0.0
	drifter.set_roe_stance("hold_fire")
	var drift_start: Vector3 = drifter.global_position
	var velocity_before: Vector3 = drifter.velocity
	drifter.issue_move(Vector3(20.0, 0.0, 20.0))
	drift_battle.advance_simulation(1.0)
	_check(
		drift_hit and int(drifter.stats.get("engine_count", 0)) == 1
		and float(drifter.stats.get("thrust", -1.0)) <= 0.001
		and float(drifter.stats.get("installed_thrust", 0.0)) > 0.0
		and drifter.max_speed <= 0.001
		and drifter.velocity.distance_to(velocity_before) < 0.001
		and drifter.global_position.distance_to(drift_start) > 1.0
		and not drifter.get_current_order().is_empty()
		and drifter.get_roe_stance() == "hold_fire",
		"Zero online thrust leaves a ship drifting with velocity and orders intact; ROE and victory rules are unchanged."
	)
	# Replay determinism of cascade events/log/telemetry on identical fixtures.
	var replay_a = await _run_cascade_signature(main)
	var replay_b = await _run_cascade_signature(main)
	_check(
		str(replay_a) == str(replay_b) and not replay_a.is_empty(),
		"Same seeded fixture and orders produce byte-identical cascade system_events, battle log, and telemetry."
	)

func _run_cascade_signature(main) -> Dictionary:
	var design: ShipDesign = _make_live_system_test_design(true)
	main._show_battle(design.duplicate_design())
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	var target: ShipController = battle._player_ships[0]
	_stage_ship(target, Vector3.ZERO, 0.0)
	_park_ship(battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")
	_sever_edge_with_ray(target, "e001", 500.0)
	battle.advance_simulation(8.5)
	var events: Array = battle.get_system_events()
	var log_lines: Array = battle.get_battle_log()
	var engagement: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	return {
		"events": JSON.stringify(events),
		"log": JSON.stringify(log_lines),
		"offline_count": int(engagement.get("offline_count", 0)),
		"first_offline": float(engagement.get("time_to_first_offline", -1.0)),
		"duration": JSON.stringify(engagement.get("module_offline_duration", {})),
		"reroutes": [int(engagement.get("reroute_attempts", 0)), int(engagement.get("reroute_successes", 0))]
	}

func _scenario_live_systems_reroute(main) -> void:
	# With an online damage-control module the blocked auto link is rerouted after delay.
	var staged = await _stage_live_system_battle(main, _make_live_system_test_design(true))
	var battle = staged.get("battle")
	var target: ShipController = staged.get("target")
	var target_id := target._telemetry_id()
	var quick_result: Dictionary = _sever_edge_with_ray(target, "e001", 500.0)
	battle.advance_simulation(1.0)
	_check(
		not target.mount_components.is_empty()
		and not target.mount_components[0].online
		and str(target.stats.get("module_states", {}).get("m004", {}).get("online", "")) == "true",
		"Reroute fixture loses its weapon route while a powered damage-control module remains online."
	)
	battle.advance_simulation(7.5)
	var online_event_found := false
	var rerouted_link_id := ""
	for raw_event in battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online" \
				and str((raw_event as Dictionary).get("module_id", "")) == "m001" \
				and str((raw_event as Dictionary).get("cause", "")) == "rerouted":
			online_event_found = true
			rerouted_link_id = str((raw_event as Dictionary).get("link_id", ""))
	var log_text := "\n".join(battle.get_battle_log())
	var engagement: Dictionary = battle.telemetry.get_engagement(target_id)
	_check(
		online_event_found
		and not target.mount_components.is_empty() and target.mount_components[0].online
		and str(target.mount_components[0].state) == MountComponentScript.STATE_IDLE
		and float(target.stats.get("weapon_dps", 0.0)) > 0.0
		and log_text.contains("Battery online") and log_text.contains("damage-control reroute")
		and int(engagement.get("reroute_attempts", 0)) >= 1
		and int(engagement.get("reroute_successes", 0)) == int(engagement.get("reroute_attempts", 0))
		and not (target.structural_state.get("link_states", {}) as Dictionary).values().has("blocked"),
		"Powered damage-control reroutes a blocked auto link after the delay, restores the mount to Idle, and logs the transition."
	)
	# Without damage control the route loss is permanent for the battle.
	var no_dc = await _stage_live_system_battle(main, _make_live_system_test_design(false))
	var no_dc_battle = no_dc.get("battle")
	var no_dc_ship: ShipController = no_dc.get("target")
	_sever_edge_with_ray(no_dc_ship, "e001", 500.0)
	no_dc_battle.advance_simulation(8.5)
	var no_dc_online := false
	for raw_event in no_dc_battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online":
			no_dc_online = true
	_check(
		not no_dc_online
		and not no_dc_ship.mount_components[0].online
		and int(no_dc_battle.telemetry.get_engagement(no_dc_ship._telemetry_id()).get("reroute_attempts", -1)) == 0
		and float(no_dc_ship.stats.get("weapon_dps", -1.0)) <= 0.001,
		"Without an online damage-control module the route loss is permanent and no reroute is attempted."
	)
	# Manual links are hard-wired: never auto-rerouted even with damage control.
	var manual = await _stage_live_system_battle(main, _make_live_system_test_design(true, true))
	var manual_battle = manual.get("battle")
	var manual_ship: ShipController = manual.get("target")
	_sever_edge_with_ray(manual_ship, "e001", 500.0)
	manual_battle.advance_simulation(8.5)
	var manual_online := false
	for raw_event in manual_battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online" \
				and str((raw_event as Dictionary).get("module_id", "")) == "m001":
			manual_online = true
	var manual_blocked := false
	for raw_link in manual_ship.structural_state.get("link_records", []):
		if raw_link is Dictionary and bool((raw_link as Dictionary).get("manual", false)):
			if str((manual_ship.structural_state.get("link_states", {}) as Dictionary).get(str((raw_link as Dictionary).get("id", "")), "")) == "blocked":
				manual_blocked = true
	_check(
		not manual_online and manual_blocked
		and not manual_ship.mount_components[0].online
		and str(manual_ship.stats.get("module_states", {}).get("m001", {}).get("online", true)) == "false",
		"Manual links stay hard-wired: a blocked manual route is never auto-rerouted even with online damage control."
	)

func _scenario_structural_severing_detachment(main) -> void:
	var stock_design: ShipDesign = Catalog.make_default_design("bastion_frigate")
	ResourceNetworkScript.auto_route_missing(stock_design, Catalog.components, Catalog.shipbuilding)
	var battle = await _open_legacy_enemy_battle(main, stock_design)
	var target: ShipController = battle._enemy_ships[0]
	var attacker: ShipController = battle._player_ships[0]
	_stage_ship(target, Vector3.ZERO, 0.0)
	_park_ship(attacker, Vector3(-45.0, 0.0, 45.0))
	_park_ship(battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")
	var parent_velocity_before := Vector3(2.0, 0.0, -1.0)
	var parent_angular_before := Vector3(0.0, 0.5, 0.0)
	target.velocity = parent_velocity_before
	target.angular_velocity = parent_angular_before
	var profile := {
		"shield_penetration": 0.95,
		"armor_penetration": 1000.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Heavy Rail",
		"weapon_id": "heavy_rail"
	}
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var geometry: Dictionary = (target.combat_config.get("structural", {}) as Dictionary).get("geometry", {})
	# Mounts cycle through the configured aim heights, so the battery covers both
	# the upper and the lower rail instead of only the band above the centreline.
	var aim_fractions: Array = geometry.get("aim_height_fractions", [float(geometry.get("aim_height_fraction", 0.45))])
	var weapons_before := int(target.stats.get("weapon_count", 0))
	var shots := 0
	var first_detachment_shot := -1
	var first_section = null
	var section = null
	while target.alive and shots < 40:
		var aim_height := height * float(aim_fractions[shots % aim_fractions.size()])
		var ray_origin := target.global_position + Vector3(0.0, aim_height, -20.0)
		var impact_point := target.global_position + Vector3(0.0, aim_height, 0.0)
		target.apply_damage(96.0, impact_point, Vector3(0.0, 0.0, 1.0), "kinetic", profile, attacker, ray_origin)
		shots += 1
		var current_sections: Array = battle.get_detached_sections()
		if first_section == null and not current_sections.is_empty():
			first_section = current_sections[0]
			first_detachment_shot = shots
		if int(target.stats.get("engine_count", 1)) == 0:
			for raw_section in current_sections:
				if int(raw_section.stats.get("engine_count", 0)) > 0:
					section = raw_section
					break
			break
	_check(
		target.alive and first_detachment_shot > 0 and first_detachment_shot <= 30 and section != null,
		"Sustained fore-arc heavy fire severs stock mid-section girders and detaches a section within the engagement window."
	)
	_check(
		section != null and section is RigidBody3D and section.is_in_group("detached_sections")
		and section.get_parent() == battle._world,
		"Detached section spawns through SectionDetacher as a RigidBody3D in the detached_sections group."
	)
	_check(
		section != null and not section.is_in_group("combat_ships")
		and battle.get_detached_sections().has(section) and not first_section.is_in_group("combat_ships"),
		"Detached section is a separate combat entity outside the command fleet lists."
	)
	if section != null:
		var section_debug: Dictionary = section.get_debug_state()
		_check(
			float(section.mass) > 0.0 and absf(float(section.mass) - maxf(float(section.stats.get("mass", 0.0)), 1.0)) < 0.001
			and section.hull_hp > 0.0 and section.get_node_ids().size() > 0 and section.get_module_ids().size() > 0,
			"Detached section rigid body mass and hull come from its recalculated island graph."
		)
		_check(
			bool(section_debug.get("offline", false)) and not bool(section_debug.get("commandable", true))
			and (section_debug.get("disabled_modules", []) as Array).size() > 0,
			"Detached section is offline and non-commandable, with all island modules disabled."
		)
		var inherited_linear: Vector3 = section.motion.get("inherited_linear_velocity", Vector3.ZERO)
		var expected_inherited := parent_velocity_before + parent_angular_before.cross(section.global_position - target.global_position)
		var inherited_angular: Vector3 = section.motion.get("inherited_angular_velocity", Vector3.ZERO)
		_check(
			inherited_linear.distance_to(expected_inherited) < 0.001
			and inherited_angular.distance_to(parent_angular_before) < 0.001,
			"Detached section inherits parent linear and angular velocity at the detachment pivot."
		)
		_check(
			section.linear_velocity.distance_to(expected_inherited) > 0.1
			and section.angular_velocity.distance_to(parent_angular_before) > 0.001,
			"Detached section receives a separation impulse and spin beyond its inherited motion."
		)
		var start_position: Vector3 = section.global_position
		var start_basis: Basis = section.global_transform.basis
		var was_finished: bool = battle._finished
		battle._finished = true
		get_tree().paused = false
		for index in range(8):
			await get_tree().physics_frame
		get_tree().paused = true
		battle._finished = was_finished
		_check(
			section.global_position.distance_to(start_position) > 0.01
			and section.global_transform.basis.get_euler().distance_to(start_basis.get_euler()) > 0.0001,
			"Detached section drifts and spins as an independent rigid body."
		)
		_check(
			section.team == target.team and section.get_node_or_null("SectionVisuals") != null,
			"Detached section retains its team and shared graph-rendered visuals."
		)
	_check(
		battle._detachment_banner_panel != null and battle._detachment_banner_panel.visible
		and battle._detachment_banner_label != null
		and battle._detachment_banner_label.text.contains("HULL BREACH")
		and battle._detachment_banner_label.text.contains("detached"),
		"Detachment raises a readable HULL BREACH banner naming the detached section."
	)
	var prior_focus_selection: Array[ShipController] = battle._selected_ships.duplicate()
	var focus_selection: Array[ShipController] = [target]
	battle._selected_ships = focus_selection
	get_tree().paused = false
	battle._start_detachment_focus_assist(target, section, Vector3(250.0, 0.0, 250.0))
	var focus_assist_started: bool = battle._focus_assist_time > 0.0
	get_tree().paused = true
	battle._focus_assist_time = 0.0
	battle._selected_ships = prior_focus_selection
	_check(focus_assist_started, "An off-screen detachment starts a brief camera focus assist when the parent ship is selected or on-screen.")
	_check(
		int(target.stats.get("engine_count", -1)) == 0 and float(target.stats.get("thrust", 0.0)) <= 0.001
		and target.max_speed <= 0.001 and target.velocity.distance_to(parent_velocity_before) < 0.001,
		"Detaching the aft engine section leaves zero online thrust and the core ship drifting with its velocity intact."
	)
	_check(
		section != null and int(section.stats.get("engine_count", 0)) > 0
		and float(section.stats.get("installed_thrust", 0.0)) > 0.0
		and float(section.stats.get("thrust", -1.0)) <= 0.001,
		"Detached engine section retains installed thrust data for its rigid-body mass while all live modules are offline."
	)
	# Weapon mounts have to be rebuilt from whatever island survived, and no
	# weapon may be invented or lost in the process.
	var section_weapons := 0
	for raw_section in battle.get_detached_sections():
		section_weapons += int(raw_section.stats.get("weapon_count", 0))
	var destroyed_weapon_modules := 0
	var destroyed_states: Dictionary = target.structural_state.get("module_state", {})
	for raw_module_id in destroyed_states.keys():
		if str(destroyed_states[raw_module_id]) != "destroyed":
			continue
		var module_record: Dictionary = target.structural_state.get("module_records", {}).get(str(raw_module_id), {})
		var comp: Dictionary = Catalog.components.get(str(module_record.get("type", "")), {})
		if str(comp.get("category", "")) == "weapon":
			destroyed_weapon_modules += 1
	_check(
		target.mount_components.size() == int(target.stats.get("weapon_count", 0))
		and int(target.stats.get("weapon_count", 0)) + section_weapons + destroyed_weapon_modules == weapons_before,
		"Core ship rebuilds its weapon mounts from the remaining island only."
	)
	var log_lines: Array[String] = battle.get_battle_log()
	var log_text := "\n".join(log_lines)
	var log_format_ok := log_text.contains("Girder ") and log_text.contains(") severed by Heavy Rail ")
	var log_material_ok := log_text.contains("(steel ") or log_text.contains("(aluminum ")
	_check(
		not log_lines.is_empty() and log_format_ok and log_material_ok
		and log_text.contains("section detached: n") and log_text.contains("\u2014"),
		"Battle log names girder ID, material, girder type, weapon, and detached node IDs."
	)
	_check(
		battle._battle_log_label != null and battle._battle_log_label.text.contains("Girder ")
		and battle._battle_log.size() <= int((battle._combat_config.get("structural", {}) as Dictionary).get("battle_log_max_lines", 6)),
		"Battle log HUD panel displays structural loss lines and respects the configured line cap."
	)
	var hover_ship: ShipController = target
	if (hover_ship.structural_state.get("active_edge_ids", {}) as Dictionary).is_empty():
		var candidates: Array = [attacker, battle._player_ships[1], battle._enemy_ships[1]]
		for raw_candidate in candidates:
			if raw_candidate is ShipController and is_instance_valid(raw_candidate) and raw_candidate.alive \
					and not (raw_candidate.structural_state.get("active_edge_ids", {}) as Dictionary).is_empty():
				hover_ship = raw_candidate
				break
	battle._camera.target = hover_ship.global_position
	battle._camera._update_camera()
	var hover_world := Vector3.ZERO
	for raw_edge_id in hover_ship.structural_state.get("active_edge_ids", {}).keys():
		var edge_metric: Dictionary = hover_ship.structural_state.get("edge_metrics", {}).get(str(raw_edge_id), {})
		if not edge_metric.is_empty():
			hover_world = hover_ship.global_transform * (edge_metric.get("center", Vector3.ZERO) as Vector3)
			break
	var screen_position: Vector2 = battle._camera.unproject_position(hover_world)
	var hover_text: String = battle.update_hover_at(screen_position)
	_check(
		hover_text.contains("Girder ") and hover_text.contains("material ") and hover_text.contains("type ")
		and hover_text.contains("integrity ") and hover_text.contains("effective") and hover_text.contains("fatigue")
		and hover_text.contains("last damage") and battle._hover_panel.visible,
		"Battle hover readout reports girder material, type, current/effective integrity, fatigue, and last damage."
	)
	battle._toggle_debug_overlay()
	battle._debug_overlay.refresh()
	var structural_lines: Array = []
	var detached_lines: Array = []
	battle._debug_overlay._append_structural_debug(structural_lines)
	battle._debug_overlay._append_detached_sections(detached_lines)
	_check(
		battle._debug_enabled and structural_lines.size() > 0 and detached_lines.size() > 0
		and battle._debug_overlay._debug_mesh.get_surface_count() > 0,
		"Debug overlay renders structural integrity, panel state, islands, and detached-section velocity vectors."
	)
	if section != null:
		var sections_snapshot: Array = battle.get_detached_sections()
		for raw_section in sections_snapshot:
			raw_section.apply_damage(raw_section.hull_max + 1.0)
		_check(sections_snapshot.size() >= 2 and battle.get_detached_sections().is_empty(), "Detached sections can be destroyed separately from their parent ship.")
	target.velocity = Vector3(3.0, 0.0, -2.0)
	target.angular_velocity = Vector3(0.0, 0.2, 0.0)
	target.apply_damage(999999.0, target.global_position, Vector3.ZERO, "kinetic")
	_check(
		not target.alive and battle._enemy_ships.size() == 1 and not battle._finished,
		"Destroying the core section ends that ship while victory waits on the remaining hostile fleet."
	)
	await get_tree().process_frame
	await get_tree().process_frame
	var wrecks: Array = battle.get_wrecks()
	var wreck = wrecks[0] if not wrecks.is_empty() else null
	var wreck_state: Dictionary = wreck.get_debug_state() if wreck != null else {}
	_check(
		wreck != null and wreck is Node3D and wreck.is_in_group("wrecks")
		and wreck.get_parent() == battle._world and not wreck.is_in_group("combat_ships")
		and not is_instance_valid(target) and bool(wreck_state.get("has_visual_root", false))
		and bool(wreck_state.get("visual_visible", false))
		and (wreck_state.get("velocity", Vector3.ZERO) as Vector3).length() > 0.1
		and (wreck_state.get("angular_velocity", Vector3.ZERO) as Vector3).length() > 0.05,
		"Destroying a ship leaves persistent drifting wreckage in the world after the combat ship is freed."
	)

func _scenario_structural_subsystem_loss(main) -> void:
	var battle = await _open_paused_battle(main, _make_subsystem_test_design())
	var ship: ShipController = battle._player_ships[0]
	var attacker: ShipController = battle._enemy_ships[0]
	_stage_ship(ship, Vector3.ZERO, 0.0)
	_park_ship(battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	ship.set_roe_stance("hold_fire")
	ship.sensor_range = 0.0
	_check(
		int(ship.stats.get("engine_count", 0)) == 1 and int(ship.stats.get("weapon_count", 0)) == 2
		and float(ship.max_speed) > 0.0 and ship.mount_components.size() == 2,
		"Subsystem test ship starts with one engine, two weapons, and two active mounts."
	)
	var engine_visuals_before := 0
	for module_id in ship._engine_visuals_by_module.keys():
		for visual in ship._engine_visuals_by_module[module_id]:
			if visual != null and is_instance_valid(visual) and visual.visible:
				engine_visuals_before += 1
	_check(engine_visuals_before > 0, "Engine visuals are visible before the engine section is severed.")
	var profile := {
		"shield_penetration": 0.95,
		"armor_penetration": 1000.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Heavy Rail",
		"weapon_id": "heavy_rail"
	}
	var ray_origin := Vector3(-20.0, 0.0, 1.0)
	var impact_point := Vector3(0.0, 0.0, 1.0)
	ship.apply_damage(500.0, impact_point, Vector3(1.0, 0.0, 0.0), "kinetic", profile, attacker, ray_origin)
	var sections: Array = battle.get_detached_sections()
	var section = sections[0] if not sections.is_empty() else null
	_check(
		ship.alive and section != null and section.get_node_ids() == ["n002", "n003"]
		and section.get_module_ids() == ["m003", "m004"],
		"Bridge hit severs e001 and detaches the aft engine-and-weapon island."
	)
	_check(
		int(ship.stats.get("engine_count", -1)) == 0 and float(ship.stats.get("thrust", 0.0)) <= 0.001
		and ship.max_speed <= 0.001 and ship.velocity.length() <= 0.001
		and int(ship.stats.get("weapon_count", 0)) == 1 and ship.mount_components.size() == 1,
		"Core ship loses the detached engine and off-section weapon from thrust, speed, and mounts."
	)
	var expected_shield := float(Catalog.components.get("deflector_mk1", {}).get("shield_capacity", 0.0))
	_check(
		absf(float(ship.stats.get("shield_capacity", 0.0)) - expected_shield) < 0.01,
		"Core ship retains its own core-mounted shield after pruning."
	)
	var visible_pivots := 0
	for visual_index in ship._mount_pivots.keys():
		var pivot = ship._mount_pivots[visual_index]
		if pivot != null and is_instance_valid(pivot) and pivot.visible:
			visible_pivots += 1
	var remaining_engine_visuals := 0
	for module_id in ship._engine_visuals_by_module.keys():
		for visual in ship._engine_visuals_by_module[module_id]:
			if visual != null and is_instance_valid(visual) and visual.visible:
				remaining_engine_visuals += 1
	_check(visible_pivots == 1 and remaining_engine_visuals == 0, "Detached weapon and engine hardware visuals are hidden on the core ship.")
	var section_debug: Dictionary = section.get_debug_state() if section != null else {}
	var disabled_ids: Array = []
	var disabled_online_ok := true
	if section != null:
		for raw_disabled in section.disabled_modules:
			var disabled: Dictionary = raw_disabled
			disabled_ids.append(str(disabled.get("module_id", "")))
			disabled_online_ok = disabled_online_ok and not bool(disabled.get("online", true))
	_check(
		section != null and disabled_online_ok and disabled_ids == ["m003", "m004"]
		and int(section.stats.get("engine_count", 0)) == 1 and int(section.stats.get("weapon_count", 0)) == 1
		and float(section.stats.get("installed_thrust", 0.0)) > 0.0
		and float(section.stats.get("thrust", -1.0)) <= 0.001
		and bool(section_debug.get("offline", false)) and not bool(section_debug.get("commandable", true)),
		"Detached engine/weapon section keeps installed stats but all live modules are offline and non-commandable."
	)
	var expected_log := "Girder e001 (steel i_beam) severed by Heavy Rail \u2014 section detached: n002,n003"
	_check(
		battle.get_battle_log().has(expected_log)
		and battle._battle_log_label.text.contains("Girder e001 (steel i_beam)"),
		"Battle log names the exact severed bridge, material, girder type, weapon, and detached node IDs."
	)
	if section != null:
		ship.apply_damage(999999.0, ship.global_position, Vector3.ZERO, "kinetic")
		_check(
			not ship.alive and section.alive and battle.get_detached_sections().has(section),
			"Destroying the core section ends the ship while the detached section remains a separate entity."
		)
		section.apply_damage(section.hull_max + 1.0)
		_check(not section.alive and battle.get_detached_sections().is_empty(), "Detached sections can be destroyed independently of the core ship.")

func _scenario_spaced_armor_penetration(main) -> void:
	var solid_battle = await _open_paused_battle(main, _make_armor_test_design(false))
	var solid_ship: ShipController = solid_battle._player_ships[0]
	_stage_ship(solid_ship, Vector3.ZERO, 0.0)
	_park_ship(solid_battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(solid_battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(solid_battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	solid_ship.set_roe_stance("hold_fire")
	solid_ship.sensor_range = 0.0
	var solid_result: Dictionary = _fire_armor_probe(solid_ship, solid_battle._enemy_ships[0])
	var solid_structural: Dictionary = solid_result.get("structural", {})
	var solid_edges: Array = solid_structural.get("edges_hit", [])
	var solid_panels: Array = solid_structural.get("panels_hit", [])
	var solid_edge_hit: Dictionary = solid_edges[0] if not solid_edges.is_empty() else {}
	var solid_panel_hit: Dictionary = solid_panels[0] if not solid_panels.is_empty() else {}
	_check(
		not solid_edges.is_empty() and str(solid_edge_hit.get("id", "")) == "e000"
		and float(solid_edge_hit.get("damage_applied", 0.0)) > 0.0 and bool(solid_panel_hit.get("penetrated", false))
		and float(solid_ship.structural_state.get("panel_integrity", {}).get("p000", 0.0)) > 0.0,
		"Runtime AP16 round penetrates a solid plate of comparable mass and damages the girder behind it."
	)
	var solid_hull_damage := float(solid_result.get("hull_damage", 0.0))

	var spaced_battle = await _open_paused_battle(main, _make_armor_test_design(true))
	var spaced_ship: ShipController = spaced_battle._player_ships[0]
	_stage_ship(spaced_ship, Vector3.ZERO, 0.0)
	_park_ship(spaced_battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(spaced_battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(spaced_battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	spaced_ship.set_roe_stance("hold_fire")
	spaced_ship.sensor_range = 0.0
	var spaced_result: Dictionary = _fire_armor_probe(spaced_ship, spaced_battle._enemy_ships[0])
	var spaced_structural: Dictionary = spaced_result.get("structural", {})
	var spaced_edges: Array = spaced_structural.get("edges_hit", [])
	var spaced_panels: Array = spaced_structural.get("panels_hit", [])
	var spaced_edge_hit: Dictionary = spaced_edges[0] if not spaced_edges.is_empty() else {}
	var spaced_outer_hit: Dictionary = spaced_panels[0] if not spaced_panels.is_empty() else {}
	var spaced_inner_hit: Dictionary = spaced_panels[1] if spaced_panels.size() > 1 else {}
	_check(
		absf(solid_hull_damage - float(spaced_result.get("hull_damage", 0.0))) < 0.001 and solid_hull_damage > 20.0,
		"Solid and spaced comparison designs take identical directional-defense hull damage before structural resolution."
	)
	_check(
		spaced_panels.size() == 2 and bool(spaced_outer_hit.get("penetrated", false))
		and bool(spaced_inner_hit.get("stopped", false)) and not bool(spaced_inner_hit.get("penetrated", true))
		and float(spaced_inner_hit.get("gap_ap_cost", 0.0)) > 0.0
		and spaced_edges.size() == 1 and str(spaced_edge_hit.get("id", "")) == "e000"
		and float(spaced_ship.structural_state.get("panel_integrity", {}).get("p_inner", 0.0)) > 0.0,
		"Runtime spaced double hull with equal panel mass charges AP across the void and stops the round before the inner girder."
	)

func _fire_armor_probe(ship: ShipController, attacker) -> Dictionary:
	var profile := {
		"shield_penetration": 0.0,
		"armor_penetration": 16.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "AP16",
		"weapon_id": "ap16"
	}
	var ray_origin := ship.global_position + Vector3(20.0, 0.0, -1.0)
	var impact_point := ship.global_position + Vector3(0.0, 0.0, -1.0)
	return ship.apply_damage(32.0, impact_point, Vector3(-1.0, 0.0, 0.0), "kinetic", profile, attacker, ray_origin)

func _runtime_pressure_design() -> ShipDesign:
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("bastion_frigate", Catalog.components)
	return ShipDesign.from_dict(blueprint, Catalog.shipbuilding)

func _runtime_pressure_panel(state: Dictionary, smallest: bool = true) -> Dictionary:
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

func _stage_pressure_target(battle):
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships:
		_park_ship(ship, Vector3(400.0, 0.0, 400.0) if ship != target else Vector3.ZERO)
	for ship in battle._enemy_ships:
		_park_ship(ship, Vector3(400.0, 0.0, 400.0))
	_park_ship(target, Vector3.ZERO, 0.0)
	target.set_roe_stance("hold_fire")
	return target

func _run_pressure_replay_signature(main) -> Dictionary:
	main._show_battle(_runtime_pressure_design())
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	var target = _stage_pressure_target(battle)
	var panel := _runtime_pressure_panel(target.structural_state, true)
	var panel_id := str(panel.get("panel_id", ""))
	var base := float(target.structural_state.get("panel_base_integrity", {}).get(panel_id, 0.0))
	_runtime_pressure_ray(target, panel_id, base * 0.48)
	battle.advance_simulation(0.2)
	_runtime_pressure_ray(target, panel_id, base * 2.0)
	battle.advance_simulation(0.5)
	var pressure_events: Array = []
	for raw_event in battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")).begins_with("compartment") or raw_event is Dictionary and (str((raw_event as Dictionary).get("kind", "")) == "explosive_decompression" or str((raw_event as Dictionary).get("kind", "")).begins_with("venting")):
			pressure_events.append(raw_event)
	var report: Dictionary = battle.telemetry.report()
	return {
		"log": JSON.stringify(battle.get_battle_log()),
		"events": JSON.stringify(pressure_events),
		"telemetry_pressure": JSON.stringify(report.get("pressure", {})),
		"pressure_snapshot": JSON.stringify(PressureSystemScript.get_snapshot(target.structural_state)),
		"velocity": JSON.stringify(target.velocity)
	}

func _scenario_pressure_decompression(main) -> void:
	# Headless runtime: force a small shell breach -> leak/venting/vapor -> blowout ->
	# bounded kick + shock + pressure_load cascade -> telemetry/log/F3 -> victory.
	var design := _runtime_pressure_design()
	var battle = await _open_paused_battle(main, design)
	var target = _stage_pressure_target(battle)
	var pressure_cfg: Dictionary = Catalog.get_combat_config().get("pressure", {}) if Catalog.get_combat_config().get("pressure", {}) is Dictionary else {}
	_check(
		not target.structural_state.is_empty()
		and bool((target.structural_state.get("compartments", {}) as Dictionary).get("enabled", false))
		and not (target.structural_state.get("compartments", {}).get("compartments", {}) as Dictionary).is_empty(),
		"Live battle ship derives sealed compartments at initialize_state."
	)
	var panel := _runtime_pressure_panel(target.structural_state, true)
	var panel_id := str(panel.get("panel_id", ""))
	var panel_base := float(target.structural_state.get("panel_base_integrity", {}).get(panel_id, 0.0))
	var small_events: Array = _runtime_pressure_ray(target, panel_id, panel_base * 0.48)
	var small_kinds: Dictionary = {}
	for raw_event in small_events:
		if raw_event is Dictionary:
			small_kinds[str((raw_event as Dictionary).get("kind", ""))] = true
	var small_log := "\n".join(battle.get_battle_log())
	var small_pressure := PressureSystemScript.get_snapshot(target.structural_state)
	var velocity_before_leak: Vector3 = target.velocity
	_check(
		str(target.structural_state.get("panel_state", {}).get(panel_id, "")) == "breached"
		and target.system_events.any(func(event): return str(event.get("kind", "")) == "compartment_breached")
		and target.system_events.any(func(event): return str(event.get("kind", "")) == "venting_started")
		and not target.system_events.any(func(event): return str(event.get("kind", "")) == "explosive_decompression")
		and small_log.contains("Venting started")
		and absf(float(small_pressure.get("max_pressure_kpa", 0.0)) - 101.3) < 0.01
		and velocity_before_leak.length() < 0.001,
		"A small shell breach starts venting and compartment_breached events without explosive classification or kick."
	)
	battle.advance_simulation(0.25)
	var pressure_after_leak := float(_first_compartment_pressure(target))
	var snapshot_after_leak: Dictionary = PressureSystemScript.get_snapshot(target.structural_state)
	var vapor_counters_after_leak: Dictionary = battle.get_impact_fx_counters()
	_check(
		pressure_after_leak < 101.3 and pressure_after_leak > 20.0
		and float(snapshot_after_leak.get("gas_vented", 0.0)) > 0.0
		and int((vapor_counters_after_leak.get("by_kind", {}) as Dictionary).get("vapor", 0)) > 0,
		"A slow leak vents monotonically and emits deterministic vapor soft quads through the impact FX service."
	)
	var blow_events: Array = _runtime_pressure_ray(target, panel_id, panel_base * 2.0)
	var blow_consequence: Dictionary = {}
	var blow_structural: Dictionary = target.last_damage_result.get("structural", {}) if target.last_damage_result.get("structural", {}) is Dictionary else {}
	var consequences: Array = blow_structural.get("pressure_consequences", [])
	if not consequences.is_empty():
		blow_consequence = consequences[0]
	var explosive_event: Dictionary = {}
	for raw_event in target.system_events:
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "explosive_decompression":
			explosive_event = raw_event
	var max_impulse := float(pressure_cfg.get("max_impulse_dv", 6.0))
	var vent_normal_local: Vector3 = blow_consequence.get("vent_normal", Vector3.ZERO)
	var vent_normal_world: Vector3 = (target.global_transform.basis * vent_normal_local).normalized() if vent_normal_local.length_squared() > 0.000001 else Vector3.ZERO
	var applied_impulse: Vector3 = target.last_external_impulse
	var kick_bounded := applied_impulse.length() > 0.0 and applied_impulse.length() <= max_impulse + 0.0001
	var kick_opposite := vent_normal_world.length_squared() > 0.000001 and applied_impulse.dot(vent_normal_world) < -0.0001
	var blow_log := "\n".join(battle.get_battle_log())
	var expected_log := "Explosive decompression \u2014 compartment %s (large shell breach)." % str(explosive_event.get("label", "A"))
	_check(
		not explosive_event.is_empty()
		and target.system_events.any(func(event): return str(event.get("kind", "")) == "compartment_breached")
		and blow_structural.get("pressure_consequences", []).size() == 1
		and kick_bounded and kick_opposite
		and blow_log.contains(expected_log)
		and target.crew_shock_active and target.crew_shock_time_left > 0.0
		and absf(target._shock_accuracy_multiplier() - 0.8) < 0.001
		and absf(target._shock_turn_multiplier() - 0.7) < 0.001,
		"Large opening classifies explosive decompression, emits the log line, kicks opposite the vent normal within the cap, and applies crew shock."
	)
	var loads: Array = blow_structural.get("pressure_loads", [])
	var max_load_depth := 0
	var load_causes := 0
	for raw_load in loads:
		if raw_load is Dictionary:
			max_load_depth = maxi(max_load_depth, int((raw_load as Dictionary).get("cascade_depth", 0)))
			if str((raw_load as Dictionary).get("cause", "")) == "pressure_load":
				load_causes += 1
	var cause_on_member := false
	for raw_panel_id in target.structural_state.get("panel_last_damage", {}).keys():
		if str((target.structural_state["panel_last_damage"][raw_panel_id] as Dictionary).get("cause", "")) == "pressure_load":
			cause_on_member = true
			break
	var telemetry_record: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	var pressure_report: Dictionary = battle.telemetry.report().get("pressure", {})
	_check(
		not loads.is_empty() and load_causes > 0 and max_load_depth <= int(pressure_cfg.get("max_cascade_depth", 2))
		and cause_on_member
		and int(telemetry_record.get("compartments_breached", 0)) >= 1
		and int(telemetry_record.get("explosive_count", 0)) >= 1
		and float(telemetry_record.get("time_to_first_decompression", -1.0)) >= 0.0
		and float(telemetry_record.get("peak_vent_rate", 0.0)) > 0.0
		and float(telemetry_record.get("gas_vented", 0.0)) > 0.0
		and int(telemetry_record.get("pressure_load_count", 0)) > 0
		and int(pressure_report.get("compartments_breached", 0)) >= 1
		and int(pressure_report.get("explosive_count", 0)) >= 1,
		"Pressure load damage uses cause pressure_load within the cascade depth cap and surfaces in combat telemetry."
	)
	battle.advance_simulation(0.25)
	var post_snapshot: Dictionary = PressureSystemScript.get_snapshot(target.structural_state)
	var vent_ended_seen := false
	battle._toggle_debug_overlay()
	battle._debug_overlay.refresh()
	var f3_state: Dictionary = battle._debug_overlay.get_compartment_debug_state()
	_check(
		float(post_snapshot.get("max_pressure_kpa", 101.3)) < pressure_after_leak
		and int(f3_state.get("compartments", 0)) >= 1
		and int(f3_state.get("openings", 0)) >= 1
		and int(f3_state.get("arrows", 0)) >= 1
		and not (f3_state.get("labels", []) as Array).is_empty()
		and (f3_state.get("labels", []) as Array)[0].contains("m2"),
		"F3 exposes compartment fill/leak arrows/opening-area labels while venting continues."
	)
	battle._toggle_debug_overlay()
	var replay_a = await _run_pressure_replay_signature(main)
	var replay_b = await _run_pressure_replay_signature(main)
	_check(
		JSON.stringify(replay_a) == JSON.stringify(replay_b) and not str(replay_a.get("events", "")).is_empty(),
		"Same seeded pressure fixture produces byte-identical logs, pressure system_events, telemetry, snapshots, and kick."
	)
	# Return to the main pressure battle and confirm victory still resolves.
	battle = main._current_screen
	await get_tree().process_frame
	for enemy in battle._enemy_ships.duplicate():
		if enemy != null and is_instance_valid(enemy) and enemy.alive:
			enemy.apply_damage(999999.0, enemy.global_position, Vector3(0.0, 0.0, 1.0), "kinetic")
	battle.advance_simulation(1.0 / 60.0)
	_check(
		battle._finished and battle._result_title.text == "VICTORY",
		"Victory still resolves after explosive decompression and pressure cascade damage."
	)

func _first_compartment_pressure(ship: ShipController) -> float:
	var topology: Dictionary = ship.structural_state.get("compartments", {})
	for raw_id in topology.get("order", []):
		var comp: Dictionary = (topology.get("compartments", {}) as Dictionary).get(str(raw_id), {})
		if bool(comp.get("seeded", false)):
			return float(comp.get("pressure", 0.0))
	return 0.0

func _module_fuel_runtime_design(with_damage_control: bool = false) -> ShipDesign:
	var modules: Array = [
		{"id": "m_reactor", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_engine", "node": "n1", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_tank", "node": "n3", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_shield", "node": "n2", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]},
		{"id": "m_weapon", "node": "n2", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]}
	]
	if with_damage_control:
		modules.append({"id": "m_dc", "node": "n2", "type": "damage_control", "normal": [0.0, -1.0, 0.0]})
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
		"weapon_name": "Module Probe",
		"weapon_id": "module_probe"
	}
	ship.defense.clear_shields()
	ship._refresh_defense_mirror()
	var result: Dictionary = {}
	return ship._resolve_structural_impact(amount, world_point, world_direction, "kinetic", profile, null, world_origin, result, amount)

func _runtime_fuel_link_ray(ship: ShipController, link_id: String, amount: float = 2.0) -> Array:
	var state: Dictionary = ship.structural_state
	var link: Dictionary = {}
	for raw_link in state.get("link_records", []):
		if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == link_id:
			link = raw_link
			break
	if link.is_empty():
		return []
	var cells: Array[Vector3i] = ResourceNetworkScript.link_path_cells(link, Catalog.shipbuilding)
	if cells.is_empty():
		return []
	var chosen: Vector3i = cells[mini(1, cells.size() - 1)]
	var grid_unit := float(MaterialLibrary.get_grid_unit(Catalog.shipbuilding))
	var graph_center := Vector3(float(chosen.x), float(chosen.y), float(chosen.z)) * grid_unit
	var combat_center := Vector3(graph_center.z, graph_center.y, -graph_center.x)
	var origin_local := combat_center + Vector3(0.0, 0.0, -3.0)
	var direction_local := Vector3(0.0, 0.0, 1.0)
	var world_origin: Vector3 = ship.to_global(origin_local)
	var world_point: Vector3 = ship.to_global(combat_center)
	var world_direction: Vector3 = (ship.global_transform.basis * direction_local).normalized()
	var profile := {
		"shield_penetration": 1.0,
		"armor_penetration": 1000.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": "Link Probe",
		"weapon_id": "link_probe"
	}
	ship.defense.clear_shields()
	ship._refresh_defense_mirror()
	var result: Dictionary = {}
	return ship._resolve_structural_impact(amount, world_point, world_direction, "kinetic", profile, null, world_origin, result, amount)

func _runtime_first_fuel_link(state: Dictionary) -> Dictionary:
	for raw_link in state.get("link_records", []):
		if raw_link is Dictionary and str((raw_link as Dictionary).get("resource_type", "")) == "fuel":
			return raw_link
	return {}

func _scenario_module_fuel_runtime(main) -> void:
	# 1. Destroy the reactor in place: module_destroyed + 0.12.0 battery/shield/engine cascade.
	var reactor_battle = await _open_paused_battle(main, _module_fuel_runtime_design(false))
	var reactor_target: ShipController = reactor_battle._player_ships[0]
	_stage_ship(reactor_target, Vector3.ZERO, 0.0)
	_park_ship(reactor_battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(reactor_battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(reactor_battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	reactor_target.max_speed = 0.0
	reactor_target.sensor_range = 0.0
	reactor_target.set_roe_stance("hold_fire")
	var shield_before := float(reactor_target.stats.get("shield_capacity", 0.0))
	var dps_before := float(reactor_target.stats.get("weapon_dps", 0.0))
	_runtime_module_ray(reactor_target, "m_reactor", 60.0)
	var mount_after = reactor_target.mount_components[0] if not reactor_target.mount_components.is_empty() else null
	var reactor_events: Array = reactor_battle.get_system_events()
	var reactor_kill_event := false
	var shield_offline_event := false
	var weapon_offline_event := false
	for raw_event in reactor_events:
		if not (raw_event is Dictionary):
			continue
		var event: Dictionary = raw_event
		if str(event.get("kind", "")) == "module_destroyed" and str(event.get("module_id", "")) == "m_reactor" \
				and str(event.get("category", "")) == "reactor" and str(event.get("cause", "")) == "weapon_impact":
			reactor_kill_event = true
		if str(event.get("kind", "")) == "module_offline" and str(event.get("cause", "")) == "supply_lost":
			if str(event.get("module_id", "")) == "m_shield":
				shield_offline_event = true
			if str(event.get("module_id", "")) == "m_weapon":
				weapon_offline_event = true
	var reactor_engagement: Dictionary = reactor_battle.telemetry.get_engagement(reactor_target._telemetry_id())
	var reactor_report: Dictionary = reactor_battle.telemetry.report()
	var reactor_modules_report: Dictionary = reactor_report.get("modules", {}) if reactor_report.get("modules", {}) is Dictionary else {}
	_check(
		str(reactor_target.structural_state.get("module_state", {}).get("m_reactor", "")) == "destroyed"
		and reactor_kill_event and shield_offline_event and weapon_offline_event
		and shield_before > 0.0 and absf(float(reactor_target.stats.get("shield_capacity", 0.0))) < 0.001
		and dps_before > 0.0 and float(reactor_target.stats.get("weapon_dps", 0.0)) <= 0.001
		and int(reactor_target.stats.get("offline_module_count", 0)) >= 2
		and mount_after != null and not mount_after.online and str(mount_after.state) == MountComponentScript.STATE_OFFLINE,
		"Destroying a reactor in place emits module_destroyed weapon_impact and cascades through 0.12.0 supply_lost offline states (shield, weapon mount, engine)."
	)
	_check(
		int((reactor_engagement.get("module_kills_by_category", {}) as Dictionary).get("reactor", 0)) >= 1
		and float(reactor_engagement.get("time_to_first_module_kill", -1.0)) >= 0.0
		and int((reactor_modules_report.get("kills_by_category", {}) as Dictionary).get("reactor", 0)) >= 1
		and reactor_battle.get_telemetry_report_text().contains("MODULES kills=[")
		and reactor_battle.get_telemetry_report_text().contains("first_module_kill="),
		"CombatTelemetry records module kills by category, time-to-first-module-kill, and exposes the module line in reports."
	)

	# 2. Breached tank vents monotonically to zero, then engine loses fuel feed through 0.12.0.
	var drain_battle = await _open_paused_battle(main, _module_fuel_runtime_design(false))
	var drain_target: ShipController = drain_battle._player_ships[0]
	_stage_ship(drain_target, Vector3.ZERO, 0.0)
	_park_ship(drain_battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(drain_battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(drain_battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	drain_target.max_speed = 0.0
	drain_target.sensor_range = 0.0
	drain_target.set_roe_stance("hold_fire")
	var drain_tank_base := float(drain_target.structural_state.get("module_base_integrity", {}).get("m_tank", 0.0))
	_runtime_module_ray(drain_target, "m_tank", drain_tank_base * 0.45)
	var drain_start_events: Array = drain_battle.get_system_events()
	var drain_tank_ruptured := false
	var drain_start_event := false
	for raw_event in drain_start_events:
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "tank_ruptured":
			drain_tank_ruptured = true
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "fuel_vented" \
				and str((raw_event as Dictionary).get("phase", "")) == "start":
			drain_start_event = true
	var tank_amount_series: Array[float] = []
	for step in range(720):
		drain_battle.advance_simulation(1.0 / 60.0)
		if step % 30 == 0:
			tank_amount_series.append(float(drain_target.structural_state.get("fuel_state", {}).get("tanks", {}).get("m_tank", {}).get("amount", 0.0)))
	var drain_monotonic := true
	for index in range(1, tank_amount_series.size()):
		if tank_amount_series[index] > tank_amount_series[index - 1] + 0.001:
			drain_monotonic = false
	var drain_snapshot: Dictionary = FuelSystemScript.get_snapshot(drain_target.structural_state)
	var drain_engine_offline := false
	var drain_fuel_end_event := false
	for raw_event in drain_battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "fuel_vented" \
				and str((raw_event as Dictionary).get("phase", "")) == "end":
			drain_fuel_end_event = true
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_offline" \
				and str((raw_event as Dictionary).get("module_id", "")) == "m_engine" \
				and str((raw_event as Dictionary).get("cause", "")) == "supply_lost":
			drain_engine_offline = true
	var drain_engine_state: Dictionary = drain_target.stats.get("module_states", {}).get("m_engine", {}) if drain_target.stats.get("module_states", {}).get("m_engine", {}) is Dictionary else {}
	var drain_fx: Dictionary = drain_battle.get_impact_fx_counters()
	var selected_drain: Array[ShipController] = [drain_target]
	drain_battle._set_selection(selected_drain)
	drain_battle._refresh_hud()
	var drain_hud_text := str(drain_battle._fuel_remaining_label.text) if drain_battle._fuel_remaining_label != null else ""
	_check(
		drain_tank_ruptured and drain_start_event and drain_monotonic and drain_fuel_end_event
		and float(drain_snapshot.get("total_remaining", -1.0)) == 0.0
		and float(drain_snapshot.get("usable_remaining", -1.0)) == 0.0
		and drain_engine_state.get("fuel", null) == false and not bool(drain_engine_state.get("online", true))
		and drain_engine_offline and float(drain_target.stats.get("thrust", -1.0)) <= 0.001
		and float(drain_target.stats.get("installed_thrust", 0.0)) > 0.0
		and int((drain_fx.get("by_kind", {}) as Dictionary).get("fuel_mist", 0)) > 0
		and drain_hud_text.contains("FUEL REMAINING") and drain_hud_text.contains("0.0 / 24.0"),
		"Breached tank vents monotonically to zero with fuel-mist FX, HUD fuel readout, and an engine fuel-offline cascade on the existing online path."
	)
	var drain_engagement: Dictionary = drain_battle.telemetry.get_engagement(drain_target._telemetry_id())
	var drain_report: Dictionary = drain_battle.telemetry.report()
	var drain_fuel_report: Dictionary = drain_report.get("fuel", {}) if drain_report.get("fuel", {}) is Dictionary else {}
	_check(
		float(drain_engagement.get("fuel_vented", 0.0)) > 0.0
		and float(drain_engagement.get("fuel_lost", 0.0)) > 0.0
		and float(drain_fuel_report.get("vented", 0.0)) > 0.0
		and drain_battle.get_telemetry_report_text().contains("FUEL vented="),
		"Telemetry records fuel vented/lost for breached tanks."
	)
	# F3 module integrity bars + tank level readouts.
	drain_battle._toggle_debug_overlay()
	drain_battle._debug_overlay.refresh()
	var f3_module_state: Dictionary = drain_battle._debug_overlay.get_module_debug_state()
	_check(
		drain_battle._debug_enabled and int(f3_module_state.get("modules", 0)) >= 4
		and int(f3_module_state.get("bars", 0)) >= 4
		and not (f3_module_state.get("tank_readouts", []) as Array).is_empty()
		and str((f3_module_state.get("tank_readouts", []) as Array)[0]).contains("FUEL")
		and drain_battle._debug_overlay._module_labels_root.get_child_count() >= 1,
		"F3 debug overlay renders module integrity bars and tank level readouts."
	)
	drain_battle._toggle_debug_overlay()

	# 3. Rupture the only fuel trunk (no damage control): blocked link, engine offline, drift hulk.
	var drift_battle = await _open_paused_battle(main, _module_fuel_runtime_design(false))
	var drift_target: ShipController = drift_battle._player_ships[0]
	_stage_ship(drift_target, Vector3.ZERO, 0.0)
	_park_ship(drift_battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(drift_battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(drift_battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	drift_target.max_speed = 0.0
	drift_target.sensor_range = 0.0
	drift_target.set_roe_stance("hold_fire")
	var trunk_link: Dictionary = _runtime_first_fuel_link(drift_target.structural_state)
	var trunk_id := str(trunk_link.get("id", ""))
	drift_target.velocity = Vector3(3.0, 0.0, -1.0)
	var drift_start: Vector3 = drift_target.global_position
	var velocity_before: Vector3 = drift_target.velocity
	drift_target.issue_move(Vector3(24.0, 0.0, 24.0))
	_runtime_fuel_link_ray(drift_target, trunk_id, 2.0)
	drift_battle.advance_simulation(1.0)
	var drift_link_blocked := str(drift_target.structural_state.get("link_states", {}).get(trunk_id, "")) == "blocked"
	var drift_fuel_event := false
	for raw_event in drift_battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "fuel_link_ruptured" \
				and str((raw_event as Dictionary).get("link_id", "")) == trunk_id:
			drift_fuel_event = true
	var drift_engagement: Dictionary = drift_battle.telemetry.get_engagement(drift_target._telemetry_id())
	var drift_report_fuel: Dictionary = drift_battle.telemetry.report().get("fuel", {})
	_check(
		drift_link_blocked and drift_fuel_event
		and int(drift_target.stats.get("engine_count", 0)) == 1
		and float(drift_target.stats.get("thrust", -1.0)) <= 0.001
		and float(drift_target.stats.get("installed_thrust", 0.0)) > 0.0
		and drift_target.max_speed <= 0.001
		and drift_target.velocity.distance_to(velocity_before) < 0.001
		and drift_target.global_position.distance_to(drift_start) > 1.0
		and not drift_target.get_current_order().is_empty()
		and drift_target.get_roe_stance() == "hold_fire"
		and int(drift_engagement.get("link_ruptures", 0)) >= 1
		and int(drift_report_fuel.get("link_ruptures", 0)) >= 1
		and float(drift_engagement.get("fuel_vented", 0.0)) >= 0.05
		and float(drift_target.structural_state.get("fuel_state", {}).get("tanks", {}).get("m_tank", {}).get("amount", 0.0)) > 23.9,
		"A ruptured only-fuel-trunk blocks the link, vents only line volume, leaves tanks full, takes the engine offline, and leaves a drifting hulk with orders intact."
	)
	# Victory resolves after these runtime module/fuel states.
	for raw_enemy in drift_battle._enemy_ships.duplicate():
		if raw_enemy != null and is_instance_valid(raw_enemy) and raw_enemy.alive:
			raw_enemy.apply_damage(999999.0, raw_enemy.global_position, Vector3(0.0, 0.0, 1.0), "kinetic")
	drift_battle.advance_simulation(1.0 / 60.0)
	_check(
		drift_battle._finished and drift_battle._result_title.text == "VICTORY",
		"Victory resolves after runtime module destruction and fuel venting/link rupture states."
	)

	# 4. DC-online fuel trunk rupture reroutes after the existing delay; telemetry counts reroute-after-rupture.
	var dc_battle = await _open_paused_battle(main, _module_fuel_runtime_design(true))
	var dc_target: ShipController = dc_battle._player_ships[0]
	_stage_ship(dc_target, Vector3.ZERO, 0.0)
	_park_ship(dc_battle._player_ships[1], Vector3(45.0, 0.0, 45.0))
	_park_ship(dc_battle._enemy_ships[0], Vector3(-45.0, 0.0, -45.0))
	_park_ship(dc_battle._enemy_ships[1], Vector3(45.0, 0.0, -45.0))
	dc_target.max_speed = 0.0
	dc_target.sensor_range = 0.0
	dc_target.set_roe_stance("hold_fire")
	var dc_link: Dictionary = _runtime_first_fuel_link(dc_target.structural_state)
	var dc_link_id := str(dc_link.get("id", ""))
	_runtime_fuel_link_ray(dc_target, dc_link_id, 2.0)
	dc_battle.advance_simulation(8.5)
	var dc_online_event := false
	for raw_event in dc_battle.get_system_events():
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online" \
				and str((raw_event as Dictionary).get("module_id", "")) == "m_engine" \
				and str((raw_event as Dictionary).get("cause", "")) == "rerouted":
			dc_online_event = true
	var dc_engagement: Dictionary = dc_battle.telemetry.get_engagement(dc_target._telemetry_id())
	_check(
		dc_online_event
		and bool((dc_target.stats.get("module_states", {}) as Dictionary).get("m_engine", {}).get("online", false))
		and int(dc_engagement.get("link_ruptures", 0)) >= 1
		and int(dc_engagement.get("reroutes_after_rupture", 0)) >= 1
		and not (dc_target.structural_state.get("link_states", {}) as Dictionary).values().has("blocked"),
		"Fuel-link rupture with online damage control enters the existing 8 s reroute path and telemetry records link ruptures plus reroutes after rupture."
	)

	# 5. Wreck handoff: SectionDetacher snapshots tank amounts + compartment pressures; one-time vent FX.
	var wreck_battle = await _open_paused_battle(main, _runtime_pressure_design())
	var wreck_target = _stage_pressure_target(wreck_battle)
	var wreck_tanks_before: Dictionary = FuelSystemScript.tank_amount_snapshot(wreck_target.structural_state)
	var wreck_pressures_before: Dictionary = CompartmentSystemScript.pressure_snapshot(wreck_target.structural_state)
	var wreck_fx_before: Dictionary = wreck_battle.get_impact_fx_counters()
	wreck_target.apply_damage(999999.0, wreck_target.global_position, Vector3.ZERO, "kinetic")
	await get_tree().process_frame
	await get_tree().process_frame
	var wrecks: Array = wreck_battle.get_wrecks()
	var wreck = wrecks[0] if not wrecks.is_empty() else null
	var wreck_state: Dictionary = wreck.get_debug_state() if wreck != null else {}
	var wreck_snapshot: Dictionary = wreck_state.get("wreck_snapshot", {}) if wreck_state.get("wreck_snapshot", {}) is Dictionary else {}
	var wreck_fx_after: Dictionary = wreck_battle.get_impact_fx_counters()
	_check(
		wreck != null and not wreck_tanks_before.is_empty() and not wreck_pressures_before.is_empty()
		and (wreck_snapshot.get("tank_amounts", {}) as Dictionary) == wreck_tanks_before
		and (wreck_snapshot.get("compartment_pressures", {}) as Dictionary).size() == wreck_pressures_before.size()
		and int((wreck_fx_after.get("by_kind", {}) as Dictionary).get("fuel_mist", 0)) > int((wreck_fx_before.get("by_kind", {}) as Dictionary).get("fuel_mist", 0)),
		"Wreck handoff snapshots tank amounts and compartment pressures onto the wreck and plays a one-time deterministic vent FX burst."
	)

func _scenario_impact_fx(main) -> void:
	var design: ShipDesign = Catalog.make_default_design("leviathan_destroyer")
	var battle = await _open_paused_battle(main, design)
	var service = battle._impact_effects
	_check(
		service != null and battle._telemetry_panel != null
		and service.is_enabled() and int(battle.get_impact_fx_counters().get("spawned", -1)) == 0,
		"Battle owns an impact FX service with a zeroed counter state at launch."
	)
	var fx_render_nodes: Array = []
	for child in service.get_children():
		if child is MultiMeshInstance3D:
			fx_render_nodes.append(child)
	var vapor_render_node: MultiMeshInstance3D = null
	var fuel_mist_render_node: MultiMeshInstance3D = null
	var debris_shared_material: Material = null
	for raw_node in fx_render_nodes:
		var mm_node: MultiMeshInstance3D = raw_node
		if str(mm_node.name) == "ImpactVapor":
			vapor_render_node = mm_node
		elif str(mm_node.name) == "ImpactFuelMist":
			fuel_mist_render_node = mm_node
		elif debris_shared_material == null:
			debris_shared_material = mm_node.material_override
	_check(
		fx_render_nodes.size() == 4
		and debris_shared_material != null and debris_shared_material is ShaderMaterial
		and vapor_render_node != null and vapor_render_node.multimesh != null
		and vapor_render_node.material_override is ShaderMaterial
		and vapor_render_node.material_override != debris_shared_material
		and fuel_mist_render_node != null and fuel_mist_render_node.multimesh != null
		and fuel_mist_render_node.material_override is ShaderMaterial
		and fuel_mist_render_node.material_override != debris_shared_material,
		"Debris renders through two shared-material MultiMesh nodes plus separate vapor and fuel-mist MultiMesh nodes."
	)
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships:
		_park_ship(ship, Vector3(400.0, 0.0, 400.0) if ship != target else Vector3.ZERO)
	for ship in battle._enemy_ships:
		_park_ship(ship, Vector3(400.0, 0.0, 400.0))
	_park_ship(target, Vector3.ZERO, 0.0)
	target.set_roe_stance("hold_fire")

	# Rigid-body count must only grow via SectionDetacher, never via debris.
	var detached_before: int = get_tree().get_nodes_in_group("detached_sections").size()
	var rigid_before: int = battle._world.find_children("*", "RigidBody3D", true, false).size()
	_check(rigid_before == detached_before, "Scene starts with no rigid bodies beyond SectionDetacher's detached sections.")

	var component: Dictionary = Catalog.get_component("rail_cannon")
	var damage_type := str(component.get("damage_type", "kinetic"))
	var profile := {
		"shield_penetration": 0.95,
		"armor_penetration": 200.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": str(component.get("name", "Rail Cannon")),
		"weapon_id": "rail_cannon"
	}
	var geometry: Dictionary = (target.combat_config.get("structural", {}) as Dictionary).get("geometry", {})
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var aim_height := height * float((geometry.get("aim_height_fractions", [0.45]) as Array)[0])
	var aim_point := target.global_position + Vector3(0.0, aim_height, -0.5)
	var muzzle := target.global_position + Vector3(40.0, aim_height, -0.5)
	var direction := Vector3(-1.0, 0.0, 0.0)
	var events_seen := 0
	var kinds_seen: Dictionary = {}
	for hit_index in range(4):
		var result: Dictionary = target.apply_damage(60.0, aim_point, direction, damage_type, profile, null, muzzle)
		var impact_events: Array = result.get("impact_events", [])
		events_seen += impact_events.size()
		for raw_event in impact_events:
			if raw_event is Dictionary:
				kinds_seen[str((raw_event as Dictionary).get("kind", ""))] = true
	_check(
		events_seen > 0 and target.alive,
		"Real weapon hits on a live ship produce structural impact events and keep the ship alive."
	)
	var counters_after_hits: Dictionary = battle.get_impact_fx_counters()
	_check(
		int(counters_after_hits.get("spawned", 0)) > 0 and int(counters_after_hits.get("live", 0)) > 0
		and int((counters_after_hits.get("by_kind", {}) as Dictionary).size()) > 0
		and battle.telemetry.get_fx_counters().get("spawned", 0) == counters_after_hits.get("spawned", 0),
		"Impact events spawn MultiMesh debris and update telemetry fx counters."
	)
	var detached_after_hits: int = get_tree().get_nodes_in_group("detached_sections").size()
	var rigid_after_hits: int = battle._world.find_children("*", "RigidBody3D", true, false).size()
	_check(
		rigid_after_hits - rigid_before == detached_after_hits - detached_before,
		"Impact debris adds zero RigidBody3D nodes beyond SectionDetacher output."
	)

	# Pause freezes debris motion and heat cooling; no wall-clock advancement.
	var live_before_pause := int(service.get_live_count())
	var sample_index := -1
	if not service._live_chunks.is_empty():
		sample_index = int(service._live_chunks[0])
	elif not service._live_sparks.is_empty():
		sample_index = int(service._live_sparks[0])
	_check(sample_index >= 0, "At least one live debris instance exists to verify pause behavior.")
	var sim_time_before := float(service._sim_time)
	var position_before := Vector3.ZERO
	var heat_before := 0.0
	if sample_index >= 0:
		var sample_slot: Dictionary = service._slots[sample_index]
		position_before = sample_slot.get("position", Vector3.ZERO)
		heat_before = float(sample_slot.get("heat", 0.0))
	get_tree().paused = true
	for frame in range(6):
		await get_tree().process_frame
	var frozen_ok := absf(float(service._sim_time) - sim_time_before) < 0.000001 and int(service.get_live_count()) == live_before_pause
	if sample_index >= 0:
		var frozen_slot: Dictionary = service._slots[sample_index]
		frozen_ok = frozen_ok and (frozen_slot.get("position", Vector3.ZERO) as Vector3).is_equal_approx(position_before) and absf(float(frozen_slot.get("heat", 0.0)) - heat_before) < 0.000001
	_check(frozen_ok, "Pause freezes debris motion, despawn timers, and sim-time heat cooling.")

	# Manual fixed-tick stepping advances sim time and expires short-lived sparks.
	var elapsed_before := float(service._sim_time)
	battle.advance_simulation(1.0 / 60.0)
	_check(
		float(service._sim_time) > elapsed_before + 0.015 and float(service._sim_time) <= elapsed_before + 0.017,
		"Debris only steps inside _simulation_step on the fixed tick."
	)
	var spawned_before_ttl := int(battle.get_impact_fx_counters().get("spawned", 0))
	battle.advance_simulation(9.0)
	var counters_after_ttl: Dictionary = battle.get_impact_fx_counters()
	_check(
		int(counters_after_ttl.get("despawned", 0)) > 0 and int(counters_after_ttl.get("live", 0)) == 0
		and int(counters_after_ttl.get("spawned", 0)) == spawned_before_ttl,
		"Debris TTL expires every live instance without spawning more."
	)

	# Sustained focus fire under one ship's key hits the per-ship cap and evicts oldest-first.
	var sustained_kinds: Dictionary = {}
	for hit_index in range(48):
		target.hull_hp = target.hull_max
		target.alive = true
		var result: Dictionary = target.apply_damage(2.0, aim_point, direction, damage_type, profile, null, muzzle)
		for raw_event in result.get("impact_events", []):
			if raw_event is Dictionary:
				sustained_kinds[str((raw_event as Dictionary).get("kind", ""))] = true
	var capped: Dictionary = battle.get_impact_fx_counters()
	var debug_state: Dictionary = service.get_debug_state()
	var per_ship_counts: Array = (debug_state.get("per_ship", {}) as Dictionary).values()
	var per_ship_max := 0
	for raw_count in per_ship_counts:
		per_ship_max = maxi(per_ship_max, int(raw_count))
	var cap_global := int(service._capacity_global)
	var cap_per_ship := int(service._capacity_per_ship)
	_check(
		int(capped.get("evictions", 0)) > 0 and int(capped.get("live", 0)) <= cap_per_ship
		and int(capped.get("peak_live", 0)) <= cap_per_ship and per_ship_max <= cap_per_ship
		and per_ship_max > 0 and cap_global >= cap_per_ship and int(capped.get("live", 0)) <= cap_global,
		"Sustained focus fire respects the per-ship cap and evicts oldest debris before exceeding it."
	)
	_check(
		sustained_kinds.size() > 0,
		"Sustained focus fire emits multiple real impact event kinds."
	)
	var report_text: String = battle.get_telemetry_report_text()
	battle._toggle_debug_overlay()
	battle._refresh_hud()
	var hud_text: String = battle._telemetry_label.text if battle._telemetry_label != null else ""
	_check(
		report_text.contains("FX spawned=") and report_text.contains("evictions=")
		and hud_text.contains("FX spawned") and hud_text.contains("evicted"),
		"Fx counters are surfaced in both the F3 HUD and the formatted telemetry report."
	)
	battle._toggle_debug_overlay()
	service.clear()
	_check(service.get_live_count() == 0 and int(battle.get_impact_fx_counters().get("live", 0)) == 0, "Impact FX service clears all live debris on cleanup.")

	# Deterministic battle: fx-on vs fx-off produce identical combat results.
	var fx_on := await _run_fx_determinism_battle(main, true)
	var fx_off := await _run_fx_determinism_battle(main, false)
	_check(
		str(fx_on.get("log", "")) == str(fx_off.get("log", ""))
		and str(fx_on.get("engagements", "")) == str(fx_off.get("engagements", ""))
		and int(fx_on.get("victory_tick", -1)) == int(fx_off.get("victory_tick", -1))
		and str(fx_on.get("result_title", "")) == str(fx_off.get("result_title", ""))
		and str(fx_on.get("hits", "")) == str(fx_off.get("hits", ""))
		and str(fx_on.get("system_events", "")) == str(fx_off.get("system_events", ""))
		and str(fx_on.get("systems", "")) == str(fx_off.get("systems", ""))
		and str(fx_on.get("modules", "")) == str(fx_off.get("modules", ""))
		and str(fx_on.get("fuel", "")) == str(fx_off.get("fuel", ""))
		and int(fx_on.get("fx_spawned", 0)) > 0 and int(fx_off.get("fx_spawned", 0)) == 0,
		"Same seed and orders produce byte-identical battle log, system_events, combat telemetry, and victory timing with impact_fx enabled and disabled."
	)
	_check(str(fx_on.get("log", "")).contains("Girder "), "Determinism battle exercises real structural loss in the battle log.")

func _run_fx_determinism_battle(main, fx_enabled: bool) -> Dictionary:
	var design: ShipDesign = Catalog.make_default_design("leviathan_destroyer")
	# Pause before any real-time frame can accumulate simulation ticks, so both
	# runs step the exact same fixed ticks regardless of FX render cost.
	main._show_battle(design.duplicate_design())
	get_tree().paused = true
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	battle.set_impact_fx_enabled(fx_enabled)
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships:
		if ship != target:
			_park_ship(ship, Vector3(400.0, 0.0, 400.0))
	for ship in battle._enemy_ships:
		_park_ship(ship, Vector3(400.0, 0.0, 400.0))
	_park_ship(target, Vector3.ZERO, 0.0)
	target.set_roe_stance("hold_fire")
	var component: Dictionary = Catalog.get_component("rail_cannon")
	var damage_type := str(component.get("damage_type", "kinetic"))
	var profile := {
		"shield_penetration": 0.95,
		"armor_penetration": 200.0,
		"shield_damage_multiplier": 1.0,
		"armor_damage_multiplier": 1.0,
		"weapon_name": str(component.get("name", "Rail Cannon")),
		"weapon_id": "rail_cannon"
	}
	var geometry: Dictionary = (target.combat_config.get("structural", {}) as Dictionary).get("geometry", {})
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var aim_height := height * float((geometry.get("aim_height_fractions", [0.45]) as Array)[0])
	var aim_point := target.global_position + Vector3(0.0, aim_height, -0.5)
	var muzzle := target.global_position + Vector3(40.0, aim_height, -0.5)
	var direction := Vector3(-1.0, 0.0, 0.0)
	for step in range(180):
		battle.advance_simulation(1.0 / 60.0)
		if step % 12 == 0 and target.alive:
			target.apply_damage(120.0, aim_point, direction, damage_type, profile, null, muzzle)
	for raw_enemy in battle._enemy_ships:
		var enemy: ShipController = raw_enemy
		if enemy != null and is_instance_valid(enemy) and enemy.alive:
			enemy.apply_damage(999999.0, enemy.global_position, Vector3.ZERO, "kinetic")
	battle.advance_simulation(1.0 / 60.0)
	var log_lines: Array[String] = battle.get_battle_log()
	var report: Dictionary = battle.telemetry.report()
	var engagement_hits: Array = []
	for raw_engagement in report.get("engagements", []):
		var record: Dictionary = raw_engagement
		engagement_hits.append({
			"target_name": str(record.get("target_name", "")),
			"hits": int(record.get("hits", 0)),
			"damage_dealt": float(record.get("damage_dealt", 0.0)),
			"first_sever_edge": str(record.get("first_sever_edge", "")),
			"first_sever_time": float(record.get("first_sever_time", -1.0)),
			"sections_detached": int(record.get("sections_detached", 0)),
			"severed_edges": (record.get("severed_edges", []) as Array).duplicate(),
			"kill_time": float(record.get("kill_time", -1.0))
		})
	return {
		"log": "\n".join(log_lines),
		"engagements": str(engagement_hits),
		"hits": str(engagement_hits),
		"victory_tick": int(battle._simulation_tick),
		"result_title": str(battle._result_title.text) if battle._result_title != null else "",
		"fx_spawned": int(battle.get_impact_fx_counters().get("spawned", 0)),
		"system_events": JSON.stringify(battle.get_system_events()),
		"systems": JSON.stringify(report.get("systems", {})),
		"modules": JSON.stringify(report.get("modules", {})),
		"fuel": JSON.stringify(report.get("fuel", {}))
	}

func _scenario_tuned_focus_fire(main) -> void:
	var steel := await _measure_runtime_focus_fire(main, "steel")
	var aluminum := await _measure_runtime_focus_fire(main, "aluminum")
	var steel_time := float(steel.get("time", -1.0))
	var aluminum_time := float(aluminum.get("time", -1.0))
	_check(
		str(steel.get("edge", "")) == "e014" and str(steel.get("material", "")) == "steel"
		and str(steel.get("girder_type", "")) == "keel_beam"
		and steel_time >= 15.0 and steel_time <= 25.0
		and float(steel.get("concentration", 0.0)) >= 0.95
		and float(steel.get("concentration_at_sever", 0.0)) >= 0.95
		and int(steel.get("heavy_before_sever", 0)) > 0
		and bool(steel.get("team_tint_distinct", false)),
		"Sustained nominal rail fire concentrates on e014 and severs a steel keel inside the tuned 15-25s window."
	)
	_check(
		str(aluminum.get("edge", "")) == "e014" and str(aluminum.get("material", "")) == "aluminum"
		and str(aluminum.get("girder_type", "")) == "keel_beam"
		and aluminum_time > 0.0 and aluminum_time < steel_time * 0.85
		and float(aluminum.get("concentration", 0.0)) >= 0.95
		and float(aluminum.get("concentration_at_sever", 0.0)) >= 0.95
		and int(steel.get("offline_count", 0)) >= 1
		and int(aluminum.get("offline_count", 0)) >= 1
		and float(aluminum.get("time_to_first_offline", -1.0)) >= 0.0
		and float(steel.get("time_to_first_offline", -1.0)) >= 0.0,
		"Aluminum keel severs meaningfully faster than steel and both keels cascade into live offline transitions under focused heavy fire."
	)

func _measure_runtime_focus_fire(main, material_id: String) -> Dictionary:
	var base_design: ShipDesign = Catalog.make_default_design("leviathan_destroyer")
	ResourceNetworkScript.auto_route_missing(base_design, Catalog.components, Catalog.shipbuilding)
	var design: ShipDesign = base_design if material_id == "steel" else _retint_keel_design(base_design, material_id)
	var battle = await _open_paused_battle(main, design)
	var target: ShipController = battle._player_ships[0]
	var attacker: ShipController = battle._player_ships[1]
	_park_ship(attacker, Vector3(400.0, 0.0, 400.0))
	_park_ship(battle._enemy_ships[0], Vector3(400.0, 0.0, 400.0))
	_park_ship(battle._enemy_ships[1], Vector3(400.0, 0.0, 400.0))
	_stage_ship(target, Vector3.ZERO, 0.0)
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")

	var team_tint_distinct := true
	if material_id == "steel":
		var player_color := _first_edge_albedo(target)
		var enemy_color := _first_edge_albedo(battle._enemy_ships[0])
		team_tint_distinct = player_color.a > 0.0 and enemy_color.a > 0.0 and _color_difference(player_color, enemy_color) > 0.15

	var component: Dictionary = Catalog.get_component("rail_cannon")
	var component_config: Dictionary = Catalog.get_combat_config()
	var damage_type := str(component.get("damage_type", "kinetic"))
	var type_entry: Dictionary = component_config.get("damage_types", {}).get(damage_type, {})
	var profile := {
		"shield_penetration": clampf(float(type_entry.get("shield_penetration", 0.0)) + float(component.get("shield_penetration_bonus", 0.0)), 0.0, 0.95),
		"armor_penetration": maxf(0.0, float(type_entry.get("armor_penetration", 0.0)) + float(component.get("armor_penetration_bonus", 0.0))),
		"shield_damage_multiplier": float(type_entry.get("shield_damage_multiplier", 1.0)),
		"armor_damage_multiplier": float(type_entry.get("armor_damage_multiplier", 1.0)),
		"weapon_name": str(component.get("name", "Rail Cannon")),
		"weapon_id": "rail_cannon"
	}
	var damage := float(component.get("damage", 0.0))
	var fire_rate := maxf(float(component.get("fire_rate", 0.0)), 0.001)
	var accuracy := float(component.get("accuracy", 0.0))
	var geometry: Dictionary = (component_config.get("structural", {}) as Dictionary).get("geometry", {})
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var fractions: Array = geometry.get("aim_height_fractions", [0.45])
	var aim_height := height * float(fractions[0] if not fractions.is_empty() else 0.45)
	var aim_station_z := -0.5
	var aim_point := target.global_position + Vector3(0.0, aim_height, aim_station_z)
	var muzzle := target.global_position + Vector3(40.0, aim_height, aim_station_z)
	var direction := Vector3(-1.0, 0.0, 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var cycle := 1.0 / fire_rate
	var dt := 1.0 / 60.0
	var elapsed := 0.0
	var next_shot := 0.0
	var shots := 0
	var hits := 0
	while elapsed < 40.0 and target.alive:
		battle.advance_simulation(dt)
		if elapsed >= next_shot:
			next_shot += cycle
			shots += 1
			if rng.randf() <= accuracy:
				hits += 1
				target.apply_damage(damage, aim_point, direction, damage_type, profile, null, muzzle)
				if bool((target.structural_state.get("edge_severed", {}) as Dictionary).get("e014", false)):
					break
		elapsed += dt

	var target_id := target._telemetry_id()
	var record: Dictionary = battle.telemetry.get_engagement(target_id)
	var sever_details: Array = record.get("severed_edge_details", [])
	var first_detail: Dictionary = sever_details[0] if not sever_details.is_empty() else {}
	return {
		"edge": str(record.get("first_sever_edge", "")),
		"material": str(first_detail.get("material", "")),
		"girder_type": str(first_detail.get("girder_type", "")),
		"time": float(record.get("first_sever_time", -1.0)),
		"concentration": battle.telemetry.concentration(target_id),
		"concentration_at_sever": battle.telemetry.concentration_at_first_sever(target_id),
		"heavy_before_sever": int(record.get("heavy_keel_hits_before_first_sever", 0)),
		"shots": shots,
		"hits": hits,
		"team_tint_distinct": team_tint_distinct,
		"time_to_first_offline": float(record.get("time_to_first_offline", -1.0)),
		"offline_count": int(record.get("offline_count", 0))
	}

func _make_subsystem_test_design() -> ShipDesign:
	var graph := {
		"version": 2,
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n001", "pos": [2.0, 0.0, 0.0]},
			{"id": "n002", "pos": [-2.0, 0.0, 0.0]},
			{"id": "n003", "pos": [-2.0, 0.0, 1.0]}
		],
		"edges": [
			{"id": "e000", "a": "core", "b": "n001", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
			{"id": "e001", "a": "core", "b": "n002", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0},
			{"id": "e002", "a": "n002", "b": "n003", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0}
		],
		"panels": [
			{"id": "p000", "edge": "e001", "face": "+z", "material": "steel", "thickness": 0.1}
		],
		"modules": [
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m001", "node": "n001", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]},
			{"id": "m002", "node": "n001", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
			{"id": "m003", "node": "n002", "type": "plasma_drive", "normal": [-1.0, 0.0, 0.0]},
			{"id": "m004", "node": "n003", "type": "pulse_laser", "normal": [-1.0, 0.0, 0.0]},
			{"id": "m005", "node": "n001", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]}
		],
		"fatigue": {}
	}
	var design = ShipDesign.from_dict(graph, Catalog.shipbuilding)
	ResourceNetworkScript.auto_route_missing(design, Catalog.components, Catalog.shipbuilding)
	return design

func _make_armor_test_design(spaced: bool) -> ShipDesign:
	var nodes: Array = [
		{"id": "core", "pos": [0.0, 0.0, 0.0]},
		{"id": "n001", "pos": [2.0, 0.0, 0.0]}
	]
	var edges: Array = [
		{"id": "e000", "a": "core", "b": "n001", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0}
	]
	var panels: Array = []
	if spaced:
		nodes.append({"id": "n002", "pos": [0.0, 0.0, -2.0]})
		nodes.append({"id": "n003", "pos": [2.0, 0.0, -2.0]})
		edges.append({"id": "e001", "a": "core", "b": "n002", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0})
		edges.append({"id": "e002", "a": "n002", "b": "n003", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0})
		edges.append({"id": "e003", "a": "n001", "b": "n003", "material": "steel", "girder_type": "i_beam", "section_rating": 0.0})
		panels.append({"id": "p_outer", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.05})
		panels.append({"id": "p_inner", "edge": "e002", "face": "+z", "material": "steel", "thickness": 0.05})
	else:
		panels.append({"id": "p000", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.1})
	var graph := {
		"version": 2,
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": nodes,
		"edges": edges,
		"panels": panels,
		"modules": [
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m001", "node": "n001", "type": "plasma_drive", "normal": [1.0, 0.0, 0.0]}
		],
		"fatigue": {}
	}
	return ShipDesign.from_dict(graph, Catalog.shipbuilding)

func _retint_keel_design(design: ShipDesign, material_id: String) -> ShipDesign:
	var copy: ShipDesign = design.duplicate_design()
	var data: Dictionary = MaterialLibrary.load_config(Catalog.shipbuilding)
	for raw_edge in copy.edges:
		var edge: Dictionary = raw_edge
		if str(edge.get("girder_type", "")) != "keel_beam":
			continue
		edge["material"] = material_id
		var effective: Dictionary = MaterialLibrary.effective_girder("keel_beam", material_id, data)
		edge["section_rating"] = float(effective.get("strength_rating", 0.0))
	return copy

func _visual_bounds_size(result: Dictionary) -> Vector3:
	return (result.get("bounds_max", Vector3.ZERO) as Vector3) - (result.get("bounds_min", Vector3.ZERO) as Vector3)

func _color_difference(first: Color, second: Color) -> float:
	return absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b)

func _first_edge_albedo(ship: ShipController) -> Color:
	var edge_nodes: Dictionary = ship.get_visual_result().get("edge_nodes", {})
	var keys: Array = edge_nodes.keys()
	keys.sort()
	for raw_key in keys:
		var color := _first_mesh_color(edge_nodes.get(raw_key, null))
		if color.a > 0.0:
			return color
	return Color(0.0, 0.0, 0.0, 0.0)

func _first_mesh_color(node) -> Color:
	if node == null or not is_instance_valid(node):
		return Color(0.0, 0.0, 0.0, 0.0)
	if node is MeshInstance3D:
		var mesh_instance: MeshInstance3D = node
		if mesh_instance.material_override is StandardMaterial3D:
			return (mesh_instance.material_override as StandardMaterial3D).albedo_color
	for child in node.get_children():
		var color := _first_mesh_color(child)
		if color.a > 0.0:
			return color
	return Color(0.0, 0.0, 0.0, 0.0)

func _ensure_temp_dir() -> void:
	var directory := ProjectSettings.globalize_path("res://.userdata")
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)

func _entry_by_id(entries: Array, entry_id: String) -> Dictionary:
	for raw in entries:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == entry_id:
			return raw
	return {}

func _validation_error_text(validation: Dictionary) -> String:
	var messages := PackedStringArray()
	for raw in validation.get("errors", []):
		messages.append(str(raw))
	return "\n".join(messages)

func _write_legacy_fixture(path: String) -> void:
	var payload := {
		"version": 1,
		"designs": {
			"bastion_frigate": {
				"version": 1,
				"design_id": "legacy_bastion",
				"name": "Legacy Bastion",
				"hull_id": "bastion_frigate",
				"assignments": {
					"reactor_0": "fusion_core",
					"reactor_1": "fusion_core",
					"engine_0": "plasma_drive",
					"engine_1": "plasma_drive",
					"shield_0": "deflector_mk1",
					"shield_1": "deflector_mk2",
					"weapon_0": "pulse_laser",
					"weapon_1": "pulse_laser",
					"weapon_2": "plasma_battery",
					"weapon_3": "plasma_battery",
					"armor_0": "ceramic_plating",
					"armor_1": "composite_plating",
					"utility_0": "targeting_uplink",
					"utility_1": "damage_control"
				}
			}
		}
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload, "\t"))
		file.close()

func _cleanup_temp_files() -> void:
	for path in [
		"res://.userdata/smoke_designs.json",
		"res://.userdata/smoke_legacy_v1.json",
		"res://.userdata/smoke_roster_designs.json",
		"res://.userdata/smoke_roster_fleets.json",
		"res://.userdata/smoke_roster_legacy.json",
		"res://.userdata/smoke_roster_session.json"
	]:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _finish() -> void:
	_cleanup_temp_files()
	GameState.save_path = GameState.SAVE_PATH
	RosterStore.reset_to_default_paths()
	get_tree().paused = false
	if _failures.is_empty():
		print("RUNTIME SMOKE OK: %d checks passed." % _checks)
		get_tree().quit(0)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("RUNTIME SMOKE FAILED: %d of %d checks failed." % [_failures.size(), _checks])
		get_tree().quit(1)

func _ships_match_spawn_layout(battle, layout: Dictionary, size: int) -> bool:
	if battle == null or battle._player_ships.size() != size or battle._enemy_ships.size() != size:
		return false
	var blue: Array = layout.get("blue", [])
	var red: Array = layout.get("red", [])
	if blue.size() != size or red.size() != size:
		return false
	for index in range(size):
		var player_ship: ShipController = battle._player_ships[index]
		var enemy_ship: ShipController = battle._enemy_ships[index]
		if player_ship.global_position.distance_to(blue[index]) > 0.01:
			return false
		if enemy_ship.global_position.distance_to(red[index]) > 0.01:
			return false
	return true
