extends Control

signal shipyard_requested
signal restart_requested(design: ShipDesign)
signal rematch_requested(battle_config: Dictionary)
signal change_enemy_requested(player_fleet_id: String)
signal test_sortie_requested
signal edit_design_requested(design_id: String)
signal menu_requested

const TacticalDebugOverlayScript = preload("res://scripts/combat/tactical_debug_overlay.gd")
const SectionDetacherScript = preload("res://scripts/combat/section_detacher.gd")
const ImpactEffectsScript = preload("res://scripts/combat/impact_effects.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")
const FormationGroupScript = preload("res://scripts/combat/components/formation_group.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const CombatTelemetryScript = preload("res://scripts/combat/combat_telemetry.gd")
const FloatingPanelScript = preload("res://scripts/ui/floating_panel.gd")
const AltitudeOrderScript = preload("res://scripts/combat/altitude_order.gd")
const AICommanderScript = preload("res://scripts/combat/ai_commander.gd")

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1

var _world: Node3D
var _camera: RtsCamera
var _hud_root: Control
var _selection_box: SelectionBox
var _debug_overlay: TacticalDebugOverlayScript
var _section_detacher: SectionDetacherScript
var _impact_effects = null
var _combat_config: Dictionary = {}
var _simulation_config: Dictionary = {}
var _arena_half_x: float = 0.0
var _arena_half_y: float = 0.0
var _arena_half_z: float = 0.0
var _grid_step: float = 0.0
var _tick_rate: int = 0
var _tick_delta: float = 0.0
var _max_ticks_per_frame: int = 0
var _accumulator: float = 0.0
var _simulation_tick: int = 0
var _obstacles: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _bolts: Array = []
var _formation_groups: Dictionary = {}
var _next_formation_id: int = 1
var _formation_template_id: String = ""
var _attack_move_mode: bool = false
var _debug_enabled: bool = false
var telemetry := CombatTelemetryScript.new()
var _player_design: ShipDesign
var _enemy_design: ShipDesign
var _player_stats: Dictionary = {}
var _enemy_stats: Dictionary = {}
var _player_compiled: Dictionary = {}
var _enemy_compiled: Dictionary = {}
var _hull: Dictionary = {}
var _player_ships: Array[ShipController] = []
var _enemy_ships: Array[ShipController] = []
var _selected_ships: Array[ShipController] = []
var _finished: bool = false
var _drag_active: bool = false
var _drag_start := Vector2.ZERO
var _drag_current := Vector2.ZERO
var _hud_refresh_timer: float = 0.0
var _allies_label: Label
var _hostiles_label: Label
var _selection_label: Label
var _offline_badge_label: Label
var _fuel_remaining_label: Label
var _system_events: Array[Dictionary] = []
var _systems_config: Dictionary = {}
var _pause_button: Button
var _pause_overlay: PanelContainer
var _result_overlay: ColorRect
var _result_title: Label
var _result_summary: Label
var _command_status_label: Label
var _command_panel: FloatingPanel
var _roe_option: OptionButton
var _formation_option: OptionButton
var _attack_move_button: Button
var _debug_button: Button
var _dc_seal_button: Button
var _battle_log_label: Label
var _telemetry_panel: PanelContainer
var _telemetry_label: Label
var _detachment_banner_panel: PanelContainer
var _detachment_banner_label: Label
var _detachment_banner_timer: float = 0.0
var _focus_assist_time: float = 0.0
var _focus_assist_duration: float = 0.0
var _focus_assist_origin: Vector3 = Vector3.ZERO
var _focus_assist_target: Vector3 = Vector3.ZERO
var _hover_label: Label
var _hover_panel: PanelContainer
var _battle_log: Array[String] = []
var _hover_text: String = ""
var _battle_config: Dictionary = {}
var _scenario_id: String = ""
var _scenario_config: Dictionary = {}
var _scenario_elapsed: float = 0.0
var _scenario_next_wave: int = 0
var _scenario_waves_total: int = 0
var _scenario_command_type: String = "command_bridge"
var _scenario_enemy_templates: Array[Dictionary] = []
var _scenario_red_positions: Array[Vector3] = []
var _scenario_red_yaw: float = 0.0
var _scenario_status_label: Label
var _scenario_result_reason: String = ""
var _mode_size: int = 0
var _arena_data: Dictionary = {}
var _player_fleet_name: String = "Player Fleet"
var _enemy_fleet_name: String = "Enemy Fleet"
var _player_slot_records: Array[Dictionary] = []
var _enemy_slot_records: Array[Dictionary] = []
var _player_losses: Array[String] = []
var _enemy_losses: Array[String] = []
var _result_log_label: Label
var _result_log_button: Button
var _result_log_scroll: ScrollContainer
var _match_label: Label
var _mode_label: Label
var _back_button: Button
var _result_buttons: Dictionary = {}
var _orders_config: Dictionary = {}
var _altitude_spin: SpinBox
var _altitude_move_button: Button
var _altitude_gesture_label: Label
var _altitude_guide_root: Node3D
var _altitude_guide_mesh: ImmediateMesh
var _altitude_guide_instance: MeshInstance3D
var _altitude_guide_label: Label3D
var _altitude_disc_fill: MeshInstance3D
var _altitude_guide_segment_count: int = 0
var _rmb_pending: bool = false
var _rmb_cancelled: bool = false
var _rmb_altitude_mode: bool = false
var _rmb_press_position := Vector2.ZERO
var _rmb_ground_point := Vector3.ZERO
var _rmb_append: bool = false
var _rmb_attack_move: bool = false
var _rmb_altitude_y: float = 0.0
var _altitude_commit_count: int = 0
var _altitude_cancel_count: int = 0
var _last_ground_order_point: Variant = null
var _ai_altitude_orders_issued: int = 0

func configure_battle(config: Dictionary) -> void:
	_battle_config = config.duplicate(true)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_config = Catalog.get_combat_config().duplicate(true)
	var combat_overrides = _battle_config.get("combat_overrides", {})
	if combat_overrides is Dictionary:
		for raw_key in (combat_overrides as Dictionary).keys():
			_combat_config[str(raw_key)] = (combat_overrides as Dictionary)[raw_key]
	_resolve_battle_config()
	_apply_arena_bounds()
	_systems_config = _combat_config.get("systems", {}) if _combat_config.get("systems", {}) is Dictionary else {}
	_simulation_config = _combat_config.get("simulation", {})
	_tick_rate = maxi(int(_simulation_config.get("tick_rate", 0)), 1)
	_tick_delta = 1.0 / float(_tick_rate)
	_max_ticks_per_frame = maxi(int(_simulation_config.get("max_ticks_per_frame", 0)), 1)
	_arena_half_x = float(_simulation_config.get("arena_half_x", _arena_half_x))
	_arena_half_z = float(_simulation_config.get("arena_half_z", _arena_half_z))
	_arena_half_y = float(_simulation_config.get("arena_half_y", _arena_half_y))

	_grid_step = maxf(float(_simulation_config.get("arena_grid_step", 0.0)), 1.0)
	_rng.seed = int(_simulation_config.get("rng_seed", 0))
	telemetry.configure(_combat_config.get("structural", {}))
	_parse_obstacles()
	var formations_config: Dictionary = _combat_config.get("formations", {})
	_formation_template_id = str(formations_config.get("default_template", ""))
	_orders_config = _combat_config.get("orders", {}) if _combat_config.get("orders", {}) is Dictionary else {}
	_init_scenario()
	_prepare_lead_designs()
	_build_world()
	_spawn_fleets()
	_frame_opening_camera()
	_build_hud()
	# Built after ships spawn so pre-existing ship instance IDs (and tie angles) never shift.
	_build_altitude_guide()
	_refresh_hud()

func _exit_tree() -> void:
	if _impact_effects != null and is_instance_valid(_impact_effects):
		_impact_effects.clear()
	get_tree().paused = false

func _resolve_battle_config() -> void:
	if _battle_config.is_empty() or not bool(_battle_config.get("ok", false)):
		_battle_config = RosterStore.build_legacy_trial_config(GameState.get_battle_design())
	if not bool(_battle_config.get("ok", false)):
		_battle_config = RosterStore.get_quick_battle_config()
	if not bool(_battle_config.get("ok", false)):
		_battle_config = {}
	_mode_size = int(_battle_config.get("mode_size", 0))
	_player_fleet_name = str(_battle_config.get("player_fleet_name", "Player Fleet"))
	_enemy_fleet_name = str(_battle_config.get("enemy_fleet_name", "Enemy Fleet"))
	_arena_data = _battle_config.get("arena", {}) if _battle_config.get("arena", {}) is Dictionary else {}
	if _arena_data.is_empty():
		_arena_data = RosterStore.get_arena(str(_battle_config.get("arena_id", "")))
	_player_slot_records = _collect_slot_records(_battle_config.get("player_slots", []))
	_enemy_slot_records = _collect_slot_records(_battle_config.get("enemy_slots", []))
	_scenario_id = str(_battle_config.get("scenario_id", ""))

## Arenas may override the simulation half extents (capital spawn rules do), so
## a super-capital hull is not staged inside the default engagement box.
##
## The override has to land in the shared simulation config, not only on this
## screen's floor and click clamps: ships clamp themselves every tick from it
## (ShipController._clamp_point), and wreckage and formation groups read the same
## config. Applying it here keeps the screen and the ships on one pair of bounds.
func _apply_arena_bounds() -> void:
	var engagement_scale := maxf(float(_arena_data.get("engagement_scale", 1.0)), 0.0)
	if engagement_scale <= 0.0:
		engagement_scale = 1.0
	_combat_config = RosterStore.build_engagement_scaled_combat_config(_combat_config, engagement_scale)
	_simulation_config = _combat_config.get("simulation", {}) if _combat_config.get("simulation", {}) is Dictionary else {}
	_simulation_config = (_simulation_config as Dictionary).duplicate(true)
	_combat_config["simulation"] = _simulation_config
	var half_x := float(_arena_data.get("half_x", 0.0))
	var half_z := float(_arena_data.get("half_z", 0.0))
	var half_y := RosterStore.arena_half_y(_arena_data) if _arena_data.has("half_y") else maxf(float(_simulation_config.get("arena_half_y", 0.0)), 0.0)
	_arena_half_x = float(_simulation_config.get("arena_half_x", 0.0))
	_arena_half_z = float(_simulation_config.get("arena_half_z", 0.0))
	_arena_half_y = half_y
	_simulation_config["arena_half_y"] = half_y
	if half_x > 0.0:
		_arena_half_x = half_x
		_simulation_config["arena_half_x"] = half_x
	if half_z > 0.0:
		_arena_half_z = half_z
		_simulation_config["arena_half_z"] = half_z

func _init_scenario() -> void:
	if _scenario_id.is_empty():
		return
	var loop_cfg = _combat_config.get("gameplay_loop", {})
	var scenarios = (loop_cfg as Dictionary).get("scenarios", {}) if loop_cfg is Dictionary else {}
	var cfg = (scenarios as Dictionary).get(_scenario_id, null) if scenarios is Dictionary else null
	if not (cfg is Dictionary) or (cfg as Dictionary).is_empty():
		_scenario_id = ""
		return
	_scenario_config = (cfg as Dictionary).duplicate(true)
	_scenario_command_type = str(_scenario_config.get("command_module_type", "command_bridge"))
	_scenario_waves_total = (_scenario_config.get("waves", []) as Array).size() if _scenario_config.get("waves", []) is Array else 0
	_scenario_enemy_templates = _enemy_slot_records.duplicate(true)
	var layout: Dictionary = {}
	var configured_layout = _battle_config.get("spawn_layout", {})
	if configured_layout is Dictionary and not (configured_layout as Dictionary).is_empty():
		layout = configured_layout
	else:
		layout = RosterStore.extract_spawn_layout(_arena_data, _mode_size)
	_scenario_red_positions.clear()
	if layout.get("red", []) is Array:
		_scenario_red_positions.assign(layout.get("red", []))
	if _scenario_red_positions.is_empty():
		var fallback = _combat_config.get("simulation", {}).get("scenario", {}).get("enemy_spawns", [])
		if fallback is Array:
			_scenario_red_positions.assign(_parse_spawn_points(fallback))
	if _scenario_red_positions.is_empty():
		_scenario_red_positions.append(Vector3(0.0, 0.0, -34.0))
	_scenario_red_yaw = deg_to_rad(float(layout.get("red_yaw_deg", 180.0)))

func _scenario_active() -> bool:
	return not _scenario_id.is_empty() and not _scenario_config.is_empty()

func _scenario_command_online() -> bool:
	var found := false
	for ship in _player_ships:
		if ship == null or not is_instance_valid(ship) or not ship.alive:
			continue
		var module_records: Dictionary = ship.structural_state.get("module_records", {}) if not ship.structural_state.is_empty() else {}
		var module_states: Dictionary = ship.structural_state.get("module_states", {}) if not ship.structural_state.is_empty() else {}
		for raw_id in module_records.keys():
			var mid := str(raw_id)
			var record: Dictionary = module_records.get(mid, {}) if module_records.get(mid, {}) is Dictionary else {}
			if str(record.get("type", "")) != _scenario_command_type:
				continue
			found = true
			var live: Dictionary = module_states.get(mid, {}) if module_states.get(mid, {}) is Dictionary else {}
			if bool(live.get("online", false)):
				return true
	return not found

func _collect_slot_records(raw_slots) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if raw_slots is Array:
		for raw in raw_slots:
			if raw is Dictionary:
				result.append((raw as Dictionary).duplicate(true))
	return result

func _record_to_model(record: Dictionary) -> ShipDesign:
	if record.is_empty():
		return null
	return RosterStore.blueprint_record_to_model(record, Catalog.shipbuilding)

func _compile_design(design: ShipDesign) -> Dictionary:
	if design == null:
		return {}
	return BlueprintCompiler.compile(design, {
		"config": Catalog.shipbuilding,
		"components": Catalog.components,
		"combat_config": _combat_config,
		"hulls": Catalog.hulls
	})

func _prepare_lead_designs() -> void:
	_player_design = _record_to_model(_player_slot_records[0]) if not _player_slot_records.is_empty() else null
	if _player_design == null:
		_player_design = GameState.get_battle_design()
	_player_compiled = _compile_design(_player_design)
	if not bool(_player_compiled.get("ok", false)) or _player_compiled.get("design", null) == null:
		_player_design = Catalog.make_default_design(_player_design.hull_id)
		_player_compiled = _compile_design(_player_design)
	_player_design = _player_compiled.get("design", _player_design)
	_player_stats = _player_compiled.get("stats", {})
	_hull = _player_compiled.get("hull", Catalog.get_hull(_player_design.hull_id))
	_enemy_design = _record_to_model(_enemy_slot_records[0]) if not _enemy_slot_records.is_empty() else null
	if _enemy_design == null:
		_enemy_design = Catalog.make_default_design(_player_design.hull_id)
	_enemy_compiled = _compile_design(_enemy_design)
	_enemy_design = _enemy_compiled.get("design", _enemy_design)
	_enemy_stats = _enemy_compiled.get("stats", {})

func _process(delta: float) -> void:
	if not get_tree().paused and not _finished:
		_accumulator += minf(delta, _tick_delta * float(_max_ticks_per_frame))
		var ticks := 0
		while _accumulator >= _tick_delta and ticks < _max_ticks_per_frame:
			_simulation_step(_tick_delta)
			_accumulator -= _tick_delta
			ticks += 1
		if ticks >= _max_ticks_per_frame:
			_accumulator = 0.0
	else:
		_accumulator = 0.0
	_hud_refresh_timer -= delta
	if _hud_refresh_timer <= 0.0:
		_hud_refresh_timer = 0.12
		_refresh_hud()
	_update_structural_hover()
	if _detachment_banner_timer > 0.0:
		_detachment_banner_timer = maxf(_detachment_banner_timer - delta, 0.0)
		if _detachment_banner_timer <= 0.0 and _detachment_banner_panel != null:
			_detachment_banner_panel.visible = false
	if _focus_assist_time > 0.0 and not get_tree().paused and not _finished:
		_focus_assist_time = maxf(_focus_assist_time - delta, 0.0)
		var progress := 1.0 - (_focus_assist_time / maxf(_focus_assist_duration, 0.001))
		_camera.target = _focus_assist_origin.lerp(_focus_assist_target, smoothstep(0.0, 1.0, progress))
		_camera._clamp_target()

func _build_world() -> void:
	_world = Node3D.new()
	_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_world)
	_setup_environment()
	_setup_arena()
	_setup_starfield()
	_camera = RtsCamera.new()
	_camera.target = Vector3.ZERO
	_world.add_child(_camera)
	_camera.configure(_combat_config.get("camera", {}), _arena_half_x, _arena_half_z)
	_debug_overlay = TacticalDebugOverlayScript.new()
	_world.add_child(_debug_overlay)
	_debug_overlay.setup(self)
	_section_detacher = SectionDetacherScript.new()
	_section_detacher.name = "SectionDetacher"
	_world.add_child(_section_detacher)
	_section_detacher.setup(_world, _combat_config, Catalog.shipbuilding, Catalog.components)
	_section_detacher.section_detached.connect(_on_section_detached)
	_impact_effects = ImpactEffectsScript.new()
	_impact_effects.name = "ImpactEffects"
	_world.add_child(_impact_effects)
	_impact_effects.setup(_combat_config, Catalog.components)

func _setup_environment() -> void:
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = PaletteData.color("scene.background")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = PaletteData.color("scene.ambient")
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_environment.environment = environment
	_world.add_child(world_environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	light.light_color = PaletteData.color("scene.sun")
	light.light_energy = 1.25
	light.shadow_enabled = false
	_world.add_child(light)

func _setup_arena() -> void:
	# _arena_half_x / _arena_half_z already carry any arena override (_apply_arena_bounds).
	var plane_mesh := PlaneMesh.new()
	plane_mesh.size = Vector2(_arena_half_x * 2.0, _arena_half_z * 2.0)
	var plane_material := StandardMaterial3D.new()
	plane_material.albedo_color = PaletteData.color("battle.ground")
	plane_material.metallic = 0.15
	plane_material.roughness = 0.82
	var plane_instance := MeshInstance3D.new()
	plane_instance.mesh = plane_mesh
	plane_instance.material_override = plane_material
	plane_instance.position = Vector3(0.0, -1.25, 0.0)
	# In 3D volumes ships can descend below the reference plane; keep only the
	# see-through grid visible there so negative-altitude hulls and bolts stay visible.
	plane_instance.visible = _arena_half_y == 0.0
	_world.add_child(plane_instance)

	var grid := ImmediateMesh.new()
	var grid_material := StandardMaterial3D.new()
	grid_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grid_material.albedo_color = PaletteData.color("battle.grid")
	grid_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	grid_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid.surface_begin(Mesh.PRIMITIVE_LINES, grid_material)
	var x_steps := int(floor(_arena_half_x / _grid_step))
	var z_steps := int(floor(_arena_half_z / _grid_step))
	for x_index in range(-x_steps, x_steps + 1):
		var x := float(x_index) * _grid_step
		grid.surface_add_vertex(Vector3(x, -1.18, -_arena_half_z))
		grid.surface_add_vertex(Vector3(x, -1.18, _arena_half_z))
	for z_index in range(-z_steps, z_steps + 1):
		var z := float(z_index) * _grid_step
		grid.surface_add_vertex(Vector3(-_arena_half_x, -1.18, z))
		grid.surface_add_vertex(Vector3(_arena_half_x, -1.18, z))
	grid.surface_end()
	var grid_instance := MeshInstance3D.new()
	grid_instance.mesh = grid
	grid_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(grid_instance)

	var border_material := StandardMaterial3D.new()
	border_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	border_material.albedo_color = PaletteData.color("battle.border")
	border_material.emission_enabled = true
	border_material.emission = PaletteData.color("battle.border")
	border_material.emission_energy_multiplier = 0.55
	_add_world_box(Vector3(_arena_half_x * 2.0 + 0.5, 0.12, 0.32), Vector3(0.0, -1.16, -_arena_half_z), border_material)
	_add_world_box(Vector3(_arena_half_x * 2.0 + 0.5, 0.12, 0.32), Vector3(0.0, -1.16, _arena_half_z), border_material)
	_add_world_box(Vector3(0.32, 0.12, _arena_half_z * 2.0 + 0.5), Vector3(-_arena_half_x, -1.16, 0.0), border_material)
	_add_world_box(Vector3(0.32, 0.12, _arena_half_z * 2.0 + 0.5), Vector3(_arena_half_x, -1.16, 0.0), border_material)
	_build_obstacle_visuals()

func _setup_starfield() -> void:
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 0.35
	star_mesh.height = 0.7
	star_mesh.radial_segments = 4
	star_mesh.rings = 2
	var star_material := StandardMaterial3D.new()
	star_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_material.albedo_color = PaletteData.color("battle.star")
	star_material.emission_enabled = true
	star_material.emission = PaletteData.color("battle.star.emission")
	star_material.emission_energy_multiplier = 1.8
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = star_mesh
	multimesh.instance_count = 170
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	for index in range(multimesh.instance_count):
		var direction := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.25, 0.85), rng.randf_range(-1.0, 1.0))
		if direction.length_squared() < 0.01:
			direction = Vector3.UP
		direction = direction.normalized()
		var position := direction * rng.randf_range(220.0, 360.0)
		var star_scale := rng.randf_range(0.5, 1.9)
		multimesh.set_instance_transform(index, Transform3D(Basis().scaled(Vector3.ONE * star_scale), position))
	var star_instance := MultiMeshInstance3D.new()
	star_instance.multimesh = multimesh
	star_instance.material_override = star_material
	star_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(star_instance)

	var planet_mesh := SphereMesh.new()
	planet_mesh.radius = 48.0
	planet_mesh.height = 96.0
	planet_mesh.radial_segments = 48
	planet_mesh.rings = 24
	var planet_material := StandardMaterial3D.new()
	planet_material.albedo_color = PaletteData.color("battle.planet")
	planet_material.metallic = 0.05
	planet_material.roughness = 0.92
	var planet := MeshInstance3D.new()
	planet.mesh = planet_mesh
	planet.material_override = planet_material
	planet.position = Vector3(-170.0, 35.0, -250.0)
	planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(planet)

## Frames the opening camera on the resolved player fleet spawns so the player
## sees their fleet immediately (at point-blank capital staging, targeting the
## arena origin put blue ships below and outside the viewport).
func _frame_opening_camera() -> void:
	if _camera == null:
		return
	var points: Array = []
	for ship in _player_ships:
		if ship != null and is_instance_valid(ship):
			points.append(ship.global_position)
	if points.is_empty():
		var configured_layout = _battle_config.get("spawn_layout", {})
		var layout: Dictionary = configured_layout if configured_layout is Dictionary and not (configured_layout as Dictionary).is_empty() else RosterStore.extract_spawn_layout(_arena_data, _mode_size)
		if layout.get("blue", []) is Array:
			points = (layout.get("blue", []) as Array).duplicate()
	_camera.frame_points(points)

func _spawn_fleets() -> void:
	var layout: Dictionary = {}
	var configured_layout = _battle_config.get("spawn_layout", {})
	if configured_layout is Dictionary and not (configured_layout as Dictionary).is_empty():
		layout = configured_layout
	else:
		layout = RosterStore.extract_spawn_layout(_arena_data, _mode_size)
	var player_positions: Array[Vector3] = []
	var enemy_positions: Array[Vector3] = []
	if layout.get("blue", []) is Array:
		player_positions.assign(layout.get("blue", []))
	if layout.get("red", []) is Array:
		enemy_positions.assign(layout.get("red", []))
	var player_yaw := deg_to_rad(float(layout.get("blue_yaw_deg", 0.0)))
	var enemy_yaw := deg_to_rad(float(layout.get("red_yaw_deg", 180.0)))
	var count := maxi(_player_slot_records.size(), _enemy_slot_records.size())
	for index in range(count):
		var player_position: Vector3 = player_positions[index] if index < player_positions.size() else Vector3.ZERO
		var enemy_position: Vector3 = enemy_positions[index] if index < enemy_positions.size() else Vector3.ZERO
		if index < _player_slot_records.size():
			_spawn_ship_from_record(TEAM_PLAYER, _player_slot_records[index], player_position, player_yaw, index)
		if index < _enemy_slot_records.size() and not _scenario_active():
			_spawn_ship_from_record(TEAM_ENEMY, _enemy_slot_records[index], enemy_position, enemy_yaw, index)

func _spawn_ship_from_record(team: int, record: Dictionary, spawn_position: Vector3, yaw: float, index: int) -> void:
	var model := _record_to_model(record)
	if model == null:
		return
	var compiled := _compile_design(model)
	if compiled.get("design", null) == null:
		return
	model = compiled.get("design", model)
	var stats: Dictionary = compiled.get("stats", {})
	var label := "%s %d" % [str(record.get("name", model.name)), index + 1]
	_spawn_ship(team, model, stats, spawn_position, yaw, label, compiled)

func _spawn_ship(team: int, design: ShipDesign, stats: Dictionary, spawn_position: Vector3, yaw: float, label: String, compiled: Dictionary = {}) -> void:
	var ship := ShipController.new()
	ship.position = spawn_position
	ship.rotation.y = yaw
	_world.add_child(ship)
	var ship_hull: Dictionary = compiled.get("hull", Catalog.get_hull(design.hull_id)) if not compiled.is_empty() else Catalog.get_hull(design.hull_id)
	ship.setup(team, design, stats, ship_hull, self, label, _combat_config, compiled)
	ship.set_section_detacher(_section_detacher)
	if team == TEAM_ENEMY and bool(_battle_config.get("enemy_passive", false)):
		ship.set_roe_stance("hold_fire")
	ship.add_to_group("combat_ships")
	if team == TEAM_PLAYER:
		ship.add_to_group("player_ships")
		_player_ships.append(ship)
	else:
		ship.add_to_group("enemy_ships")
		_enemy_ships.append(ship)
	ship.destroyed.connect(_on_ship_destroyed)
	telemetry.begin_engagement("%s#%d" % [label, ship.get_instance_id()], label, 0.0)

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud_root = Control.new()
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.theme = theme
	layer.add_child(_hud_root)
	_hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_selection_box = SelectionBox.new()
	_hud_root.add_child(_selection_box)
	_selection_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top_bar()
	_build_scenario_hud()
	_build_bottom_bar()
	_build_command_card()
	_build_battle_log_panel()
	_build_telemetry_panel()
	_build_detachment_banner()
	_build_hover_panel()
	_build_pause_overlay()
	_build_result_overlay()

func _build_top_bar() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 0.0
	margin.anchor_top = 0.0
	margin.anchor_right = 1.0
	margin.anchor_bottom = 0.0
	margin.offset_left = 16.0
	margin.offset_top = 14.0
	margin.offset_right = -16.0
	margin.offset_bottom = 74.0
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	margin.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)

	_back_button = Button.new()
	if bool(_battle_config.get("legacy_trial", false)):
		_back_button.text = "< SHIPYARD"
	elif bool(_battle_config.get("test_sortie", false)):
		_back_button.text = "< TEST SORTIE"
	else:
		_back_button.text = "< MENU"
	_back_button.custom_minimum_size.x = 136 if bool(_battle_config.get("test_sortie", false)) else 114
	_back_button.pressed.connect(_on_back_pressed)
	row.add_child(_back_button)

	var match_box := VBoxContainer.new()
	match_box.add_theme_constant_override("separation", 0)
	row.add_child(match_box)
	var mode_title := "FLEET ENGAGEMENT"
	if bool(_battle_config.get("legacy_trial", false)):
		mode_title = "BLUEPRINT TRIAL"
	elif bool(_battle_config.get("test_sortie", false)):
		mode_title = "TEST SORTIE"
	_mode_label = _make_label(mode_title, 12, UiKit.COL_ACCENT)
	match_box.add_child(_mode_label)
	_match_label = _make_label("%s  vs  %s" % [_player_fleet_name, _enemy_fleet_name], 15, UiKit.COL_TEXT)
	match_box.add_child(_match_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var visuals: Dictionary = Catalog.shipbuilding.get("visuals", {})
	var spawn_count := maxi(_mode_size, maxi(_player_slot_records.size(), _enemy_slot_records.size()))
	_allies_label = _make_label("ALLIES %d" % spawn_count, 14, ShipVisualBuilderScript.team_label_color(visuals, TEAM_PLAYER))
	_allies_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_allies_label)
	_hostiles_label = _make_label("HOSTILES %d" % spawn_count, 14, ShipVisualBuilderScript.team_label_color(visuals, TEAM_ENEMY))
	_hostiles_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_hostiles_label)

	_debug_button = Button.new()
	_debug_button.text = "DEBUG [F3]"
	_debug_button.custom_minimum_size.x = 110
	_debug_button.pressed.connect(_toggle_debug_overlay)
	row.add_child(_debug_button)

	_pause_button = Button.new()
	_pause_button.text = "PAUSE [P]"
	_pause_button.custom_minimum_size.x = 112
	_pause_button.pressed.connect(_toggle_pause)
	row.add_child(_pause_button)
	var reset_button := Button.new()
	reset_button.text = "RESET"
	reset_button.pressed.connect(_on_restart_pressed)
	row.add_child(reset_button)

func _build_scenario_hud() -> void:
	if not _scenario_active():
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 0.0
	margin.anchor_top = 0.0
	margin.anchor_right = 0.0
	margin.anchor_bottom = 0.0
	margin.offset_left = 16.0
	margin.offset_top = 82.0
	margin.offset_right = 620.0
	margin.offset_bottom = 118.0
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(panel)
	_scenario_status_label = _make_wrapped_label("", 12, UiKit.COL_ACCENT)
	panel.add_child(_scenario_status_label)
	_update_scenario_status()

func _update_scenario_status() -> void:
	if _scenario_status_label == null or not _scenario_active():
		return
	var hold := maxf(float(_scenario_config.get("hold_seconds", 60.0)), 0.0)
	var remaining := maxf(hold - _scenario_elapsed, 0.0)
	var title := str(_scenario_config.get("title", _scenario_id.to_upper()))
	_scenario_status_label.text = "%s  |  RELIEF %0.1fs  |  WAVES %d/%d  |  COMMAND %s" % [
		title, remaining, _scenario_next_wave, _scenario_waves_total,
		"ONLINE" if _scenario_command_online() else "LOST"]

func _build_bottom_bar() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 0.0
	margin.anchor_top = 1.0
	margin.anchor_right = 1.0
	margin.anchor_bottom = 1.0
	margin.offset_left = 16.0
	margin.offset_top = -70.0
	margin.offset_right = -16.0
	margin.offset_bottom = -14.0
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	margin.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)
	_selection_label = _make_label("NO SHIPS SELECTED", 14, UiKit.COL_MUTED)
	_selection_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selection_label.clip_text = true
	_selection_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_selection_label)
	_offline_badge_label = _make_label("", 12, PaletteData.color("ui.badge.offline"))
	_offline_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_offline_badge_label.visible = false
	row.add_child(_offline_badge_label)
	_fuel_remaining_label = _make_label("FUEL REMAINING --", 12, UiKit.COL_ACCENT)
	_fuel_remaining_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_fuel_remaining_label)
	var help_label := _make_label("RMB Move  |  Ctrl+RMB Attack-Move  |  Shift Queue  |  1-5 ROE  |  G Guard  |  H Hold  |  X Stop  |  C Card  |  F3 Debug", 11, UiKit.COL_MUTED)
	help_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(help_label)

func _build_command_card() -> void:
	_command_panel = FloatingPanelScript.new()
	_command_panel.name = "CommandCard"
	_hud_root.add_child(_command_panel)
	_command_panel.configure("COMMAND CARD  [C]", Vector2(360.0, 240.0), Vector2(300.0, 180.0), 84.0, 16.0)
	_command_panel.apply_state(RosterStore.get_command_card_state())
	_command_panel.state_changed.connect(_on_command_card_state_changed)
	var content := _command_panel.content_container()

	var formation_row := HBoxContainer.new()
	formation_row.add_theme_constant_override("separation", 8)
	content.add_child(formation_row)
	var formation_label := _make_label("FORMATION", 11, UiKit.COL_MUTED)
	formation_row.add_child(formation_label)
	_formation_option = OptionButton.new()
	_formation_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_formation_option.fit_to_longest_item = false
	_formation_option.clip_text = true
	_formation_option.tooltip_text = "Formation template used for group ground orders."
	_formation_option.item_selected.connect(_on_formation_template_selected)
	formation_row.add_child(_formation_option)

	var altitude_row := HBoxContainer.new()
	altitude_row.add_theme_constant_override("separation", 8)
	content.add_child(altitude_row)
	var altitude_label := _make_label("ALTITUDE", 11, UiKit.COL_MUTED)
	altitude_row.add_child(altitude_label)
	_altitude_spin = SpinBox.new()
	_altitude_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_altitude_spin.min_value = -_arena_half_y
	_altitude_spin.max_value = maxf(_arena_half_y, 0.0)
	_altitude_spin.step = maxf(float(_orders_config.get("altitude_field_step", 5.0)), 0.01)
	_altitude_spin.suffix = " m"
	_altitude_spin.allow_greater = false
	_altitude_spin.allow_lesser = false
	_altitude_spin.tooltip_text = "Target altitude y in metres (clamped to +/-half_y). Press MOVE Y or Enter to move selected ships to this altitude; Shift-click queues."
	altitude_row.add_child(_altitude_spin)
	var spin_line_edit := _altitude_spin.get_line_edit()
	if spin_line_edit != null:
		spin_line_edit.text_submitted.connect(_on_altitude_spin_submitted)
	_altitude_move_button = Button.new()
	_altitude_move_button.text = "MOVE Y"
	_altitude_move_button.tooltip_text = "Move selected ships to the last ground-order X/Z (or fleet centroid) at the ALTITUDE field y. Shift-click queues."
	_altitude_move_button.pressed.connect(_on_altitude_move_pressed)
	altitude_row.add_child(_altitude_move_button)

	var roe_row := HBoxContainer.new()
	roe_row.add_theme_constant_override("separation", 8)
	content.add_child(roe_row)
	var roe_label := _make_label("ROE", 12, UiKit.COL_MUTED)
	roe_row.add_child(roe_label)
	_roe_option = OptionButton.new()
	_roe_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roe_option.tooltip_text = "Rules of engagement for selected ships (hotkeys 1-5)."
	_roe_option.item_selected.connect(_on_roe_selected)
	roe_row.add_child(_roe_option)

	var button_row := HFlowContainer.new()
	button_row.add_theme_constant_override("h_separation", 5)
	button_row.add_theme_constant_override("v_separation", 5)
	content.add_child(button_row)
	_attack_move_button = Button.new()
	_attack_move_button.text = "ATK-MOVE"
	_attack_move_button.tooltip_text = "Arm attack-move for the next ground order. Ctrl+RMB also issues attack-move directly."
	_attack_move_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_attack_move_button.pressed.connect(_toggle_attack_move_mode)
	button_row.add_child(_attack_move_button)
	for entry in [["GUARD", "guard"], ["HOLD", "hold"], ["STOP", "stop"]]:
		var button := Button.new()
		button.text = str(entry[0])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_command_pressed.bind(str(entry[1])))
		button_row.add_child(button)
	var cancel_button := Button.new()
	cancel_button.text = "CANCEL"
	cancel_button.tooltip_text = "Remove the last queued order (Backspace)."
	cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_button.pressed.connect(_cancel_last_queued_order)
	button_row.add_child(cancel_button)
	_dc_seal_button = Button.new()
	_dc_seal_button.text = "SEAL"
	_dc_seal_button.tooltip_text = "Seal the selected ship's at-risk compartment bulkheads (blocks gas exchange and crew transit)."
	_dc_seal_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dc_seal_button.pressed.connect(_on_dc_seal_pressed)
	button_row.add_child(_dc_seal_button)
	var vent_button := Button.new()
	vent_button.text = "VENT"
	vent_button.tooltip_text = "Hold to confirm: emergency vent the selected ship's at-risk compartment to vacuum (irreversible)."
	vent_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vent_button.button_down.connect(_on_dc_vent_hold_started.bind(vent_button))
	vent_button.button_up.connect(_on_dc_vent_hold_released.bind(vent_button))
	button_row.add_child(vent_button)

	_command_status_label = _make_wrapped_label("", 12, UiKit.COL_TEXT)
	_command_status_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_command_status_label)

	var formations: Dictionary = _combat_config.get("formations", {})
	var templates: Dictionary = formations.get("templates", {})
	for template_id in templates.keys():
		var template: Dictionary = templates[template_id]
		var index := _formation_option.item_count
		_formation_option.add_item(str(template.get("label", str(template_id))), index)
		_formation_option.set_item_metadata(index, str(template_id))
		if str(template_id) == _formation_template_id:
			_formation_option.select(index)

	var roe_config: Dictionary = _combat_config.get("roe", {})
	var roe_states: Dictionary = roe_config.get("states", {})
	for stance in roe_config.get("order", roe_states.keys()):
		var state: Dictionary = roe_states.get(stance, {})
		var index := _roe_option.item_count
		_roe_option.add_item(str(state.get("label", str(stance).capitalize())), index)
		_roe_option.set_item_metadata(index, str(stance))

func _on_command_card_state_changed(state: Dictionary) -> void:
	RosterStore.set_command_card_state(state, true)

func _toggle_command_card_visibility() -> void:
	if _command_panel != null:
		_command_panel.toggle_visibility()

func _reset_command_card() -> void:
	if _command_panel != null:
		_command_panel.reset_to_default()

func _build_battle_log_panel() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 1.0
	margin.anchor_top = 0.0
	margin.anchor_right = 1.0
	margin.anchor_bottom = 0.0
	margin.offset_left = -516.0
	margin.offset_top = 134.0
	margin.offset_right = -16.0
	margin.offset_bottom = 374.0
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	panel.add_child(content)
	content.add_child(_make_label("BATTLE LOG", 11, UiKit.COL_ACCENT))
	_battle_log_label = _make_wrapped_label("NO STRUCTURAL LOSSES", 11, UiKit.COL_MUTED)
	_battle_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_battle_log_label)

func _build_telemetry_panel() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 0.0
	margin.anchor_top = 0.0
	margin.anchor_right = 0.0
	margin.anchor_bottom = 0.0
	margin.offset_left = 16.0
	margin.offset_top = 134.0
	margin.offset_right = 500.0
	margin.offset_bottom = 368.0
	_telemetry_panel = PanelContainer.new()
	_telemetry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_telemetry_panel.visible = false
	margin.add_child(_telemetry_panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	_telemetry_panel.add_child(content)
	content.add_child(_make_label("COMBAT TELEMETRY  [F3]", 11, UiKit.COL_ACCENT))
	_telemetry_label = _make_wrapped_label("", 11, UiKit.COL_TEXT)
	_telemetry_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_telemetry_label)

func _build_detachment_banner() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 0.5
	margin.anchor_top = 0.0
	margin.anchor_right = 0.5
	margin.anchor_bottom = 0.0
	margin.offset_left = -250.0
	margin.offset_top = 86.0
	margin.offset_right = 250.0
	margin.offset_bottom = 126.0
	_detachment_banner_panel = PanelContainer.new()
	_detachment_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detachment_banner_panel.visible = false
	margin.add_child(_detachment_banner_panel)
	_detachment_banner_label = _make_label("", 14, PaletteData.color("ui.accent.bright"))
	_detachment_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detachment_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detachment_banner_label.clip_text = true
	_detachment_banner_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_detachment_banner_panel.add_child(_detachment_banner_label)

func _build_hover_panel() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(margin)
	margin.anchor_left = 0.0
	margin.anchor_top = 1.0
	margin.anchor_right = 0.0
	margin.anchor_bottom = 1.0
	margin.offset_left = 16.0
	margin.offset_top = -116.0
	margin.offset_right = 796.0
	margin.offset_bottom = -82.0
	_hover_panel = PanelContainer.new()
	_hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_hover_panel)
	_hover_label = _make_wrapped_label("", 11, UiKit.COL_TEXT)
	_hover_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hover_panel.add_child(_hover_label)
	_hover_panel.visible = false

func _build_pause_overlay() -> void:
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_overlay = PanelContainer.new()
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.visible = false
	center.add_child(_pause_overlay)
	var label := _make_label("SIMULATION PAUSED", 26, UiKit.COL_ACCENT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_overlay.add_child(label)

func _build_result_overlay() -> void:
	_result_overlay = ColorRect.new()
	_result_overlay.color = UiKit.token("ui.overlay")
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_overlay.visible = false
	_hud_root.add_child(_result_overlay)
	_result_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_result_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(660, 0)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)
	_result_title = _make_label("VICTORY", 34, UiKit.COL_GOOD)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_result_title)
	_result_summary = _make_wrapped_label("", 15, UiKit.COL_TEXT)
	_result_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_result_summary)
	_result_log_scroll = ScrollContainer.new()
	_result_log_scroll.custom_minimum_size = Vector2(0, 132)
	_result_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_result_log_scroll.visible = false
	vbox.add_child(_result_log_scroll)
	_result_log_label = _make_wrapped_label("", 11, UiKit.COL_TEXT)
	_result_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_log_scroll.add_child(_result_log_label)
	var button_row := HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", 10)
	vbox.add_child(button_row)
	_result_buttons.clear()
	if bool(_battle_config.get("test_sortie", false)):
		var try_again_button := Button.new()
		try_again_button.text = "TRY AGAIN"
		try_again_button.custom_minimum_size = Vector2(130, 42)
		try_again_button.pressed.connect(_on_restart_pressed)
		button_row.add_child(try_again_button)
		_result_buttons["try_again"] = try_again_button
		var edit_button := Button.new()
		edit_button.text = "EDIT DESIGN"
		edit_button.custom_minimum_size = Vector2(140, 42)
		edit_button.pressed.connect(_on_edit_design_pressed)
		button_row.add_child(edit_button)
		_result_buttons["edit_design"] = edit_button
	else:
		var again_button := Button.new()
		again_button.text = "REMATCH"
		again_button.custom_minimum_size = Vector2(120, 42)
		again_button.pressed.connect(_on_restart_pressed)
		button_row.add_child(again_button)
		_result_buttons["rematch"] = again_button
		var enemy_button := Button.new()
		enemy_button.text = "CHANGE ENEMY"
		enemy_button.custom_minimum_size = Vector2(150, 42)
		enemy_button.pressed.connect(_on_change_enemy_pressed)
		button_row.add_child(enemy_button)
		_result_buttons["change_enemy"] = enemy_button
	_result_log_button = Button.new()
	_result_log_button.text = "BATTLE LOG"
	_result_log_button.custom_minimum_size = Vector2(130, 42)
	_result_log_button.pressed.connect(_toggle_result_log)
	button_row.add_child(_result_log_button)
	_result_buttons["battle_log"] = _result_log_button
	var menu_button := Button.new()
	menu_button.text = "RETURN TO MENU"
	menu_button.custom_minimum_size = Vector2(170, 42)
	menu_button.pressed.connect(_on_menu_pressed)
	button_row.add_child(menu_button)
	_result_buttons["menu"] = menu_button

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			var text_focused := _is_text_input_focused()
			if key.keycode == KEY_P and not text_focused:
				_toggle_pause()
				get_viewport().set_input_as_handled()
			elif key.keycode == KEY_F3:
				_toggle_debug_overlay()
				get_viewport().set_input_as_handled()
			elif key.keycode == KEY_C and not text_focused:
				_toggle_command_card_visibility()
				get_viewport().set_input_as_handled()
			elif key.keycode == KEY_ESCAPE and not _finished:
				if _rmb_pending or _rmb_altitude_mode:
					_cancel_altitude_gesture()
				else:
					_clear_selection()
				get_viewport().set_input_as_handled()
			elif key.keycode == KEY_A and key.ctrl_pressed and not _finished and not text_focused:
				_select_all_player_ships()
				get_viewport().set_input_as_handled()
			elif not _finished and not get_tree().paused and not text_focused:
				var roe_order: Array = _combat_config.get("roe", {}).get("order", [])
				var roe_index := -1
				match key.keycode:
					KEY_1:
						roe_index = 0
					KEY_2:
						roe_index = 1
					KEY_3:
						roe_index = 2
					KEY_4:
						roe_index = 3
					KEY_5:
						roe_index = 4
				if roe_index >= 0 and roe_index < roe_order.size():
					_apply_roe_stance(str(roe_order[roe_index]))
					get_viewport().set_input_as_handled()
				elif key.keycode == KEY_G:
					_on_command_pressed("guard")
					get_viewport().set_input_as_handled()
				elif key.keycode == KEY_H:
					_on_command_pressed("hold")
					get_viewport().set_input_as_handled()
				elif key.keycode == KEY_X:
					_on_command_pressed("stop")
					get_viewport().set_input_as_handled()
				elif key.keycode == KEY_BACKSPACE:
					_cancel_last_queued_order()
					get_viewport().set_input_as_handled()
		return
	# RMB release always resolves or clears a tracked RMB gesture first, even if paused mid-hold.
	if event is InputEventMouseButton:
		var release_button := event as InputEventMouseButton
		if release_button.button_index == MOUSE_BUTTON_RIGHT and not release_button.pressed:
			if _rmb_pending or _rmb_cancelled:
				_finish_rmb_gesture(release_button)
				_clear_rmb_gesture_state()
				get_viewport().set_input_as_handled()
			return
	if _finished or get_tree().paused:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_drag_active = true
				_drag_start = button.position
				_drag_current = button.position
				_selection_box.set_drag_rect(Rect2(_drag_start, Vector2.ZERO), false)
				get_viewport().set_input_as_handled()
			elif _drag_active:
				_drag_active = false
				_drag_current = button.position
				_selection_box.set_drag_rect(Rect2(), false)
				if _drag_start.distance_to(_drag_current) >= 8.0:
					_select_in_rect(_make_drag_rect(), button.shift_pressed)
				else:
					_select_at_position(button.position, button.shift_pressed)
				get_viewport().set_input_as_handled()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			_begin_rmb_gesture(button)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _rmb_pending:
		_update_rmb_altitude_drag(event as InputEventMouseMotion)
		if _rmb_altitude_mode:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _drag_active:
		var motion := event as InputEventMouseMotion
		_drag_current = motion.position
		var rect := _make_drag_rect()
		_selection_box.set_drag_rect(rect, rect.size.x >= 4.0 or rect.size.y >= 4.0)
		get_viewport().set_input_as_handled()

func _is_text_input_focused() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	return vp.gui_get_focus_owner() is LineEdit

## RMB press audit: enemy hits issue attack immediately (never altitude drag);
## ground presses with a live selection track a potential click or vertical drag.
func _begin_rmb_gesture(button: InputEventMouseButton) -> void:
	_clear_rmb_gesture_state()
	var use_attack_move := button.ctrl_pressed or _attack_move_mode
	var append := button.shift_pressed
	var selected := _valid_selected_ships()
	if selected.is_empty():
		if _attack_move_mode:
			_set_attack_move_mode(false)
		return
	var clicked := _ship_at_screen_position(button.position)
	if clicked != null and clicked.team == TEAM_ENEMY:
		for ship in selected:
			ship.issue_attack(clicked, append)
		_spawn_move_marker(clicked.global_position, PaletteData.color("fx.attack_move"))
		if _attack_move_mode:
			_set_attack_move_mode(false)
		_refresh_hud()
		return
	var ground = _ground_point(button.position)
	if _attack_move_mode:
		_set_attack_move_mode(false)
	if ground == null or not (ground is Vector3):
		return
	_rmb_pending = true
	_rmb_cancelled = false
	_rmb_altitude_mode = false
	_rmb_press_position = button.position
	var ground_point: Vector3 = ground
	_rmb_ground_point = Vector3(ground_point.x, 0.0, ground_point.z)
	_rmb_append = append
	_rmb_attack_move = use_attack_move
	_rmb_altitude_y = 0.0

func _update_rmb_altitude_drag(motion: InputEventMouseMotion) -> void:
	if not _rmb_pending or _rmb_cancelled:
		return
	if not _rmb_altitude_mode:
		if AltitudeOrderScript.is_altitude_drag(
			_rmb_press_position,
			motion.position,
			float(_orders_config.get("altitude_drag_threshold_px", 24.0)),
			_arena_half_y
		):
			_rmb_altitude_mode = true
	if _rmb_altitude_mode:
		_rmb_altitude_y = AltitudeOrderScript.altitude_from_drag(
			_rmb_press_position.y,
			motion.position.y,
			float(_orders_config.get("altitude_sensitivity", 1.25)),
			_arena_half_y
		)
		_render_altitude_guide(_rmb_ground_point, _rmb_altitude_y)

func _finish_rmb_gesture(button: InputEventMouseButton) -> void:
	if not _rmb_pending or _rmb_cancelled:
		return
	var was_altitude := _rmb_altitude_mode
	var append := _rmb_append or button.shift_pressed
	var use_attack_move := _rmb_attack_move
	var ground := _rmb_ground_point
	var altitude_y := _clamp_altitude(_rmb_altitude_y) if was_altitude else 0.0
	# Clear state before committing so UI refresh sees a clean gesture state.
	_rmb_pending = false
	_rmb_altitude_mode = false
	_rmb_altitude_y = 0.0
	_hide_altitude_guide()
	var selected := _valid_selected_ships()
	if selected.is_empty():
		return
	var point := Vector3(ground.x, altitude_y, ground.z)
	var destination := _issue_group_ground_order(selected, point, append, use_attack_move)
	_spawn_move_marker(destination, PaletteData.color("fx.attack_move") if use_attack_move else PaletteData.color("fx.move"))
	if was_altitude:
		_altitude_commit_count += 1
	_refresh_hud()

## Esc during altitude mode cancels the gesture back to normal planar command
## state: no 3D order is committed and selection is preserved. The matching RMB
## release is swallowed until RMB is next released.
func _cancel_altitude_gesture() -> void:
	if not _rmb_pending and not _rmb_altitude_mode:
		return
	_altitude_cancel_count += 1
	_rmb_pending = false
	_rmb_altitude_mode = false
	_rmb_cancelled = true
	_rmb_altitude_y = 0.0
	_hide_altitude_guide()
	_refresh_hud()

func _clear_rmb_gesture_state() -> void:
	_rmb_pending = false
	_rmb_cancelled = false
	_rmb_altitude_mode = false
	_rmb_altitude_y = 0.0
	_rmb_append = false
	_rmb_attack_move = false
	_hide_altitude_guide()

func _clamp_altitude(value: float) -> float:
	return AltitudeOrderScript.clamp_altitude(value, _arena_half_y)

func get_altitude_gesture_state() -> Dictionary:
	return {
		"pending": _rmb_pending,
		"cancelled": _rmb_cancelled,
		"altitude_mode": _rmb_altitude_mode,
		"ground_point": _rmb_ground_point,
		"altitude_y": _rmb_altitude_y if _rmb_altitude_mode else 0.0,
		"commit_count": _altitude_commit_count,
		"cancel_count": _altitude_cancel_count,
		"guide_visible": _altitude_guide_root != null and is_instance_valid(_altitude_guide_root) and _altitude_guide_root.visible,
		"guide_label": _altitude_guide_label.text if _altitude_guide_label != null else "",
		"guide_label_visible": _altitude_guide_root != null and is_instance_valid(_altitude_guide_root) and _altitude_guide_root.visible and _altitude_guide_label != null and _altitude_guide_label.visible,
		"disc_fill_visible": _altitude_disc_fill != null and _altitude_guide_root != null and is_instance_valid(_altitude_guide_root) and _altitude_guide_root.visible,
		"hud_label": _altitude_gesture_label.text if _altitude_gesture_label != null else "",
		"hud_label_visible": _altitude_gesture_label != null and _altitude_gesture_label.visible,
		"guide_segments": _altitude_guide_segment_count
	}

func _make_drag_rect() -> Rect2:
	var top_left := Vector2(minf(_drag_start.x, _drag_current.x), minf(_drag_start.y, _drag_current.y))
	var bottom_right := Vector2(maxf(_drag_start.x, _drag_current.x), maxf(_drag_start.y, _drag_current.y))
	return Rect2(top_left, bottom_right - top_left)

func _select_at_position(screen_position: Vector2, additive: bool) -> void:
	var candidate := _ship_at_screen_position(screen_position)
	if candidate == null or candidate.team != TEAM_PLAYER:
		if not additive:
			_clear_selection()
		return
	if additive:
		if _selected_ships.has(candidate):
			_selected_ships.erase(candidate)
			candidate.set_selected(false)
			_refresh_hud()
		else:
			_selected_ships.append(candidate)
			candidate.set_selected(true)
			_refresh_hud()
	else:
		var selection: Array[ShipController] = [candidate]
		_set_selection(selection)

func _select_in_rect(rect: Rect2, additive: bool) -> void:
	var new_selection: Array[ShipController] = []
	if additive:
		for ship in _selected_ships:
			if is_instance_valid(ship) and ship.alive:
				new_selection.append(ship)
	for ship in _player_ships:
		if not is_instance_valid(ship) or not ship.alive:
			continue
		var world_position: Vector3 = ship.global_position + Vector3.UP
		if _camera.is_position_behind(world_position):
			continue
		var screen_position := _camera.unproject_position(world_position)
		if rect.has_point(screen_position) and not new_selection.has(ship):
			new_selection.append(ship)
	_set_selection(new_selection)

func _set_selection(ships: Array[ShipController]) -> void:
	for ship in _selected_ships:
		if is_instance_valid(ship):
			ship.set_selected(false)
	_selected_ships.clear()
	for ship in ships:
		if is_instance_valid(ship) and ship.alive and ship.team == TEAM_PLAYER and not _selected_ships.has(ship):
			_selected_ships.append(ship)
			ship.set_selected(true)
	_refresh_hud()

func _clear_selection() -> void:
	var empty: Array[ShipController] = []
	_set_selection(empty)

func _select_all_player_ships() -> void:
	var selection: Array[ShipController] = []
	for ship in _player_ships:
		if is_instance_valid(ship) and ship.alive:
			selection.append(ship)
	_set_selection(selection)

func _ship_at_screen_position(screen_position: Vector2) -> ShipController:
	var origin: Vector3 = _camera.project_ray_origin(screen_position)
	var direction: Vector3 = _camera.project_ray_normal(screen_position)
	var best: ShipController = null
	var best_distance := INF
	var candidates: Array[ShipController] = []
	candidates.append_array(_player_ships)
	candidates.append_array(_enemy_ships)
	for ship in candidates:
		if not is_instance_valid(ship) or not ship.alive:
			continue
		var to_ship: Vector3 = ship.global_position - origin
		var along := to_ship.dot(direction)
		if along < 0.0:
			continue
		var closest := origin + direction * along
		var distance := closest.distance_to(ship.global_position)
		var pick_radius := maxf(3.3, ship.visual_radius * 0.72)
		if distance <= pick_radius and distance < best_distance:
			best_distance = distance
			best = ship
	return best

func _issue_order_at(screen_position: Vector2, append: bool = false, attack_move: bool = false, altitude_y: Variant = null) -> void:
	var selected := _valid_selected_ships()
	if selected.is_empty():
		return
	var clicked := _ship_at_screen_position(screen_position)
	if clicked != null and clicked.team == TEAM_ENEMY:
		for ship in selected:
			ship.issue_attack(clicked, append)
		_spawn_move_marker(clicked.global_position, PaletteData.color("fx.attack_move"))
		return
	var ground = _ground_point(screen_position)
	if ground == null:
		return
	var target_point: Vector3 = ground
	if altitude_y is float or altitude_y is int:
		target_point.y = _clamp_altitude(float(altitude_y))
	var destination: Vector3 = _issue_group_ground_order(selected, target_point, append, attack_move)
	_spawn_move_marker(destination, PaletteData.color("fx.attack_move") if attack_move else PaletteData.color("fx.move"))

func _issue_group_ground_order(members: Array[ShipController], point: Vector3, append: bool, attack_move: bool) -> Vector3:
	if members.is_empty():
		return point
	point.y = _clamp_altitude(point.y)
	var max_radius := 0.0
	for member in members:
		if member != null and is_instance_valid(member) and member.alive:
			max_radius = maxf(max_radius, member.visual_radius)
	if members[0].steering != null:
		if _arena_half_y > 0.0:
			point = members[0].steering.resolve_destination_overlap_bounded(
				point,
				max_radius,
				_obstacles,
				Vector3(_arena_half_x, _arena_half_y, _arena_half_z)
			)
		else:
			point = members[0].steering.resolve_destination_overlap(point, max_radius, _obstacles)
			point.x = clampf(point.x, -_arena_half_x, _arena_half_x)
			point.z = clampf(point.z, -_arena_half_z, _arena_half_z)
			point.y = _clamp_altitude(point.y)
	_last_ground_order_point = Vector3(point.x, 0.0, point.z)
	var centroid := _fleet_centroid(members)
	var start_anchor := _fleet_tail_point(members) if append else centroid
	var heading := Vector3(point.x - start_anchor.x, 0.0, point.z - start_anchor.z)
	if heading.length_squared() <= 0.0001:
		heading = Vector3.FORWARD
	heading = heading.normalized()
	var formations: Dictionary = _combat_config.get("formations", {})
	var templates: Dictionary = formations.get("templates", {})
	var template: Dictionary = templates.get(_formation_template_id, {})
	if template.is_empty():
		_formation_template_id = str(formations.get("default_template", ""))
		template = templates.get(_formation_template_id, {})
	var group := FormationGroupScript.new()
	var steering_config: Dictionary = _combat_config.get("steering", {})
	var order_mode := FormationGroupScript.MODE_ATTACK_MOVE if attack_move else FormationGroupScript.MODE_MOVE
	group.setup(
		_next_formation_id,
		members,
		start_anchor,
		point,
		heading,
		_formation_template_id,
		template,
		order_mode,
		_simulation_config,
		steering_config,
		formations
	)
	_next_formation_id += 1
	_formation_groups[group.group_id] = group
	var order_type := OrderQueueComponentScript.TYPE_ATTACK_MOVE if attack_move else OrderQueueComponentScript.TYPE_MOVE
	var offsets := group.get_slot_offsets()
	for index in range(members.size()):
		var slot_target := group.destination + offsets[index] if index < offsets.size() else group.destination
		members[index].issue_formation_order(order_type, slot_target, group, index, append)
	return point

func _fleet_centroid(members: Array[ShipController]) -> Vector3:
	var total := Vector3.ZERO
	var count := 0
	for ship in members:
		if ship != null and is_instance_valid(ship) and ship.alive:
			total += ship.global_position
			count += 1
	if count == 0:
		return Vector3.ZERO
	var avg_y := (total.y / float(count)) if _arena_half_y > 0.0 else 0.0
	return Vector3(total.x / float(count), avg_y, total.z / float(count))

func _fleet_tail_point(members: Array[ShipController]) -> Vector3:
	var latest := Vector3.ZERO
	var found := false
	for ship in members:
		if ship == null or not is_instance_valid(ship) or not ship.alive:
			continue
		var waypoints := ship.get_waypoints()
		if not waypoints.is_empty():
			latest = waypoints[waypoints.size() - 1].get("position", ship.global_position)
			found = true
			break
	if found:
		return Vector3(latest.x, latest.y if _arena_half_y > 0.0 else 0.0, latest.z)
	return _fleet_centroid(members)

func _valid_selected_ships() -> Array[ShipController]:
	var result: Array[ShipController] = []
	for ship in _selected_ships:
		if ship != null and is_instance_valid(ship) and ship.alive and ship.team == TEAM_PLAYER:
			result.append(ship)
	return result

func _on_command_pressed(command: String) -> void:
	if _finished:
		return
	var selected := _valid_selected_ships()
	if selected.is_empty():
		return
	match command:
		"guard":
			for ship in selected:
				ship.issue_guard(ship.global_position)
		"hold":
			for ship in selected:
				ship.issue_hold_position()
		"stop":
			for ship in selected:
				ship.issue_stop()
	_refresh_hud()

func _cancel_last_queued_order() -> void:
	for ship in _valid_selected_ships():
		ship.cancel_last_order()
	_refresh_hud()

func _apply_roe_stance(stance: String) -> void:
	for ship in _valid_selected_ships():
		ship.set_roe_stance(stance)
	_sync_roe_option()
	_refresh_hud()

func _on_roe_selected(index: int) -> void:
	if _roe_option == null or index < 0:
		return
	_apply_roe_stance(str(_roe_option.get_item_metadata(index)))

func _sync_roe_option() -> void:
	if _roe_option == null:
		return
	var selected := _valid_selected_ships()
	var stance := str(_combat_config.get("roe", {}).get("default_stance", "aggressive"))
	if not selected.is_empty():
		stance = selected[0].get_roe_stance()
	for index in range(_roe_option.item_count):
		if str(_roe_option.get_item_metadata(index)) == stance:
			_roe_option.select(index)
			return

func _on_formation_template_selected(index: int) -> void:
	if _formation_option == null or index < 0:
		return
	_formation_template_id = str(_formation_option.get_item_metadata(index))

func _on_altitude_move_pressed() -> void:
	_issue_altitude_field_order(Input.is_key_pressed(KEY_SHIFT))

func _on_altitude_spin_submitted(_text: String = "") -> void:
	_issue_altitude_field_order(Input.is_key_pressed(KEY_SHIFT))

## Accessible altitude path: issues a Move (or armed Attack-Move) order to the
## last ground-order X/Z (or fleet centroid X/Z) at the command-card ALTITUDE y.
func _issue_altitude_field_order(append: bool = false) -> Vector3:
	if _finished:
		return Vector3.ZERO
	var selected := _valid_selected_ships()
	if selected.is_empty():
		return Vector3.ZERO
	var field_y := float(_altitude_spin.value) if _altitude_spin != null else 0.0
	var target_y := _clamp_altitude(field_y)
	if _altitude_spin != null and not is_equal_approx(field_y, target_y):
		_altitude_spin.value = target_y
	var ground := Vector3.ZERO
	if _last_ground_order_point is Vector3:
		var last_point: Vector3 = _last_ground_order_point
		ground = Vector3(last_point.x, 0.0, last_point.z)
	else:
		var centroid := _fleet_centroid(selected)
		ground = Vector3(centroid.x, 0.0, centroid.z)
	var point := AltitudeOrderScript.destination_with_altitude(ground, target_y, _arena_half_y)
	var use_attack_move := _attack_move_mode
	var destination := _issue_group_ground_order(selected, point, append, use_attack_move)
	_spawn_move_marker(destination, PaletteData.color("fx.attack_move") if use_attack_move else PaletteData.color("fx.move"))
	if _attack_move_mode:
		_set_attack_move_mode(false)
	_refresh_hud()
	return destination

func _toggle_attack_move_mode() -> void:
	_set_attack_move_mode(not _attack_move_mode)

func _set_attack_move_mode(enabled: bool) -> void:
	_attack_move_mode = enabled
	if _attack_move_button != null:
		_attack_move_button.text = "ATK-MOVE [ARMED]" if enabled else "ATK-MOVE"

func _toggle_debug_overlay() -> void:
	_debug_enabled = not _debug_enabled
	if _debug_overlay != null:
		_debug_overlay.set_debug_enabled(_debug_enabled)
	if _debug_button != null:
		_debug_button.text = "DEBUG: ON [F3]" if _debug_enabled else "DEBUG [F3]"
	if _telemetry_panel != null:
		_telemetry_panel.visible = _debug_enabled
	if _telemetry_label != null and _debug_enabled:
		_telemetry_label.text = _telemetry_hud_text()
	_refresh_hud()

func get_telemetry_report_text() -> String:
	return telemetry.format_report()

func _telemetry_hud_text() -> String:
	var report: Dictionary = telemetry.report()
	var lines := PackedStringArray()
	if bool(_battle_config.get("test_sortie", false)):
		lines.append("TEST SORTIE %s vs %s" % [_player_fleet_name, _enemy_fleet_name])
	else:
		lines.append("FLEET %s [%dv%d] vs %s" % [_player_fleet_name, _mode_size, _mode_size, _enemy_fleet_name])
	lines.append("heavy threshold >= %.0f" % float(report.get("heavy_damage_threshold", 0.0)))
	for raw_record in report.get("engagements", []):
		var record: Dictionary = raw_record
		if int(record.get("hits", 0)) <= 0:
			continue
		var start := float(record.get("start_time", 0.0))
		var sever := float(record.get("first_sever_time", -1.0))
		var kill := float(record.get("kill_time", -1.0))
		var target_id := str(record.get("target_id", ""))
		lines.append("%s | dmg %.0f hits %d | 1st sever %s | kill %s" % [
			str(record.get("target_name", "?")), float(record.get("damage_dealt", 0.0)), int(record.get("hits", 0)),
			("%.1fs" % (sever - start)) if sever >= 0.0 else "never",
			("%.1fs" % (kill - start)) if kill >= 0.0 else "never"])
		lines.append("  detach %d | heavy keel %d (pre-sever %d) | focus %.0f%% at first sever" % [
			int(record.get("sections_detached", 0)), int(record.get("heavy_keel_hits", 0)),
			int(record.get("heavy_keel_hits_before_first_sever", 0)),
			telemetry.concentration_at_first_sever(target_id) * 100.0])
	var systems_report: Dictionary = report.get("systems", {}) if report.get("systems", {}) is Dictionary else {}
	lines.append("SYS offline %d | first %s | reroutes %d/%d" % [
		int(systems_report.get("offline_count", 0)),
		("%.1fs" % float(systems_report.get("time_to_first_offline", 0.0))) if float(systems_report.get("time_to_first_offline", -1.0)) >= 0.0 else "never",
		int(systems_report.get("reroute_attempts", 0)), int(systems_report.get("reroute_successes", 0))])
	var pressure_report: Dictionary = report.get("pressure", {}) if report.get("pressure", {}) is Dictionary else {}
	lines.append("PRESSURE breached %d | explosive %d | peak %.0f kPa/s | vented %.0f | loads %d" % [
		int(pressure_report.get("compartments_breached", 0)),
		int(pressure_report.get("explosive_count", 0)),
		float(pressure_report.get("peak_vent_rate", 0.0)),
		float(pressure_report.get("gas_vented", 0.0)),
		int(pressure_report.get("pressure_load_count", 0))])
	var modules_report: Dictionary = report.get("modules", {}) if report.get("modules", {}) is Dictionary else {}
	var fuel_report: Dictionary = report.get("fuel", {}) if report.get("fuel", {}) is Dictionary else {}
	var kill_counts: Dictionary = modules_report.get("kills_by_category", {}) if modules_report.get("kills_by_category", {}) is Dictionary else {}
	var kill_total := 0
	for raw_category in kill_counts.keys():
		kill_total += int(kill_counts[raw_category])
	lines.append("MODULES kills %d | first module kill %s | FUEL vented %.1f / lost %.1f | links %d | reroutes %d" % [
		kill_total,
		("%.1fs" % float(modules_report.get("time_to_first_module_kill", 0.0))) if float(modules_report.get("time_to_first_module_kill", -1.0)) >= 0.0 else "never",
		float(fuel_report.get("vented", 0.0)), float(fuel_report.get("lost", 0.0)),
		int(fuel_report.get("link_ruptures", 0)), int(fuel_report.get("reroutes_after_rupture", 0))])
	var fx_report: Dictionary = report.get("fx", {}) if report.get("fx", {}) is Dictionary else {}
	lines.append("FX spawned %d | live %d | peak %d | despawned %d | evicted %d" % [
		int(fx_report.get("spawned", 0)), int(fx_report.get("live", 0)),
		int(fx_report.get("peak_live", 0)), int(fx_report.get("despawned", 0)),
		int(fx_report.get("evictions", 0))])
	return "\n".join(lines)

func _hard_runtime_snapshot(ship) -> Dictionary:
	if ship == null or not is_instance_valid(ship):
		return {}
	var state: Dictionary = ship.structural_state if ship.structural_state is Dictionary else {}
	if state.is_empty():
		return {}
	return {
		"tank_amounts": FuelSystemScript.tank_amount_snapshot(state),
		"compartment_pressures": CompartmentSystemScript.pressure_snapshot(state)
	}

func _on_section_detached(parent_ship, section, event: Dictionary, pivot_world: Vector3) -> void:
	var team := int(parent_ship.team) if parent_ship != null and is_instance_valid(parent_ship) else TEAM_ENEMY
	var team_color := ShipVisualBuilderScript.team_color(Catalog.shipbuilding, team)
	spawn_impact(pivot_world, team_color.lightened(0.35), 1.8)
	if _impact_effects != null and is_instance_valid(_impact_effects) and parent_ship != null and is_instance_valid(parent_ship):
		var snapshot: Dictionary = _hard_runtime_snapshot(parent_ship)
		var ship_key := str(parent_ship.call("_telemetry_id")) if parent_ship.has_method("_telemetry_id") else ""
		_impact_effects.handle_snapshot_vent(snapshot, pivot_world, ship_key, _simulation_tick, parent_ship)
	var node_count := (event.get("node_ids", []) as Array).size()
	var section_id := str(event.get("section_id", "section"))
	var node_label := "%d node%s" % [node_count, "" if node_count == 1 else "s"]
	var banner_text := "HULL BREACH — %s detached (%s)" % [section_id, node_label]
	_show_detachment_banner(banner_text)
	_start_detachment_focus_assist(parent_ship, section, pivot_world)

func _show_detachment_banner(text: String) -> void:
	if _detachment_banner_panel == null or _detachment_banner_label == null:
		return
	_detachment_banner_label.text = text
	_detachment_banner_panel.visible = true
	_detachment_banner_timer = 3.2

func _start_detachment_focus_assist(parent_ship, section, pivot_world: Vector3) -> void:
	if _camera == null or get_tree().paused:
		return
	var safe_rect := get_viewport_rect().grow(-36.0)
	var pivot_on_screen := not _camera.is_position_behind(pivot_world) and safe_rect.has_point(_camera.unproject_position(pivot_world))
	if pivot_on_screen:
		return
	var parent_on_screen := false
	if parent_ship != null and is_instance_valid(parent_ship):
		var parent_position: Vector3 = parent_ship.global_position
		parent_on_screen = not _camera.is_position_behind(parent_position) and safe_rect.has_point(_camera.unproject_position(parent_position))
	if not parent_on_screen and not _selected_ships.has(parent_ship):
		return
	var destination := pivot_world
	if section != null and is_instance_valid(section):
		destination = pivot_world.lerp(section.global_position, 0.35)
	destination.y = 0.0
	_focus_assist_origin = _camera.target
	_focus_assist_target = destination
	_focus_assist_duration = 0.9
	_focus_assist_time = _focus_assist_duration

func add_battle_log_lines(lines: Array) -> void:
	for raw_line in lines:
		var line := str(raw_line)
		if line.is_empty():
			continue
		_battle_log.append(line)
	var max_lines := maxi(int(_combat_config.get("structural", {}).get("battle_log_max_lines", 6)), 1)
	while _battle_log.size() > max_lines:
		_battle_log.pop_front()
	_update_battle_log_label()

func _update_battle_log_label() -> void:
	if _battle_log_label == null:
		return
	if _battle_log.is_empty():
		_battle_log_label.text = "NO STRUCTURAL LOSSES"
		_battle_log_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
	else:
		_battle_log_label.text = "\n".join(_battle_log)
		_battle_log_label.add_theme_color_override("font_color", UiKit.COL_TEXT)

func get_system_events() -> Array[Dictionary]:
	return _system_events.duplicate(true)

func on_system_events(ship, events: Array, log_lines: Array = []) -> void:
	if not bool(_systems_config.get("enabled", true)):
		return
	var target_id := ""
	if ship != null and is_instance_valid(ship) and ship.has_method("_telemetry_id"):
		target_id = str(ship.call("_telemetry_id"))
	for raw_event in events:
		if not (raw_event is Dictionary):
			continue
		var event: Dictionary = (raw_event as Dictionary).duplicate(true)
		_system_events.append(event)
		if telemetry != null and not target_id.is_empty():
			var time := float(int(event.get("tick", _simulation_tick))) / float(maxi(_tick_rate, 1))
			telemetry.record_system_event(target_id, event, time)
	if bool(_systems_config.get("log_transitions", true)) and not log_lines.is_empty():
		add_battle_log_lines(log_lines)
	if _impact_effects != null and is_instance_valid(_impact_effects) and ship != null and is_instance_valid(ship):
		_impact_effects.handle_system_events(events, ship)
		_sync_impact_telemetry()
	_refresh_hud()

func on_reroute_attempt(ship, attempts: int, successes: int, time: float) -> void:
	if telemetry == null or ship == null or not is_instance_valid(ship):
		return
	var target_id := str(ship.call("_telemetry_id")) if ship.has_method("_telemetry_id") else ""
	if not target_id.is_empty():
		telemetry.record_reroute(target_id, attempts, successes, time)

func get_battle_log() -> Array[String]:
	return _battle_log.duplicate()

func get_detached_sections() -> Array:
	if _section_detacher == null:
		return []
	return _section_detacher.get_sections()

func get_wrecks() -> Array:
	if _section_detacher == null:
		return []
	return _section_detacher.get_wrecks()

func get_hover_text() -> String:
	return _hover_text

func _set_hover_text(value: String) -> void:
	_hover_text = value
	if _hover_label != null:
		_hover_label.text = value
	if _hover_panel != null:
		_hover_panel.visible = not value.is_empty()

func _update_structural_hover() -> void:
	if _camera == null:
		return
	if _finished:
		_set_hover_text("")
		return
	update_hover_at(get_viewport().get_mouse_position())

func update_hover_at(screen_position: Vector2) -> String:
	if _camera == null or _finished:
		_set_hover_text("")
		return ""
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	var structural_config: Dictionary = _combat_config.get("structural", {})
	var debug_config: Dictionary = structural_config.get("debug", {})
	var max_distance := maxf(float(debug_config.get("hover_max_distance", 12.0)), 0.0)
	var best_text := ""
	var best_distance := INF
	var candidates: Array[ShipController] = []
	for ship in _player_ships:
		if is_instance_valid(ship) and ship.alive:
			candidates.append(ship)
	for ship in _enemy_ships:
		if is_instance_valid(ship) and ship.alive:
			candidates.append(ship)
	for ship in candidates:
		if ship.structural_state.is_empty():
			continue
		var ship_basis := ship.global_transform.basis.orthonormalized()
		var local_origin := ship.to_local(origin)
		var local_direction := ship_basis.inverse() * direction
		var nearest: Dictionary = StructuralGeometryScript.nearest_edge_to_ray(
			ship.structural_state.get("edge_metrics", {}),
			ship.structural_state.get("active_edge_ids", {}),
			local_origin,
			local_direction,
			max_distance
		)
		if nearest.is_empty():
			continue
		var distance := float(nearest.get("distance", INF))
		if distance >= best_distance:
			continue
		var hover := StructuralCombatScript.format_edge_hover(ship.structural_state, str(nearest.get("edge_id", "")))
		if hover.is_empty():
			continue
		best_distance = distance
		best_text = "%s  |  %s" % [ship.display_name, hover]
	_set_hover_text(best_text)
	return best_text

func _ground_point(screen_position: Vector2):
	var origin: Vector3 = _camera.project_ray_origin(screen_position)
	var direction: Vector3 = _camera.project_ray_normal(screen_position)
	if absf(direction.y) < 0.001:
		return null
	var distance := -origin.y / direction.y
	if distance < 0.0:
		return null
	var point := origin + direction * distance
	point.y = 0.0
	point.x = clampf(point.x, -_arena_half_x, _arena_half_x)
	point.z = clampf(point.z, -_arena_half_z, _arena_half_z)
	return point

func _toggle_pause() -> void:
	if _finished:
		return
	get_tree().paused = not get_tree().paused
	_pause_button.text = "RESUME [P]" if get_tree().paused else "PAUSE [P]"
	_pause_overlay.visible = get_tree().paused
	if get_tree().paused and _drag_active:
		_drag_active = false
		_selection_box.set_drag_rect(Rect2(), false)
	if get_tree().paused and (_rmb_pending or _rmb_altitude_mode):
		_cancel_altitude_gesture()

func _on_back_pressed() -> void:
	get_tree().paused = false
	if bool(_battle_config.get("legacy_trial", false)) or str(_battle_config.get("return_target", "")) == "shipyard":
		shipyard_requested.emit()
	elif bool(_battle_config.get("test_sortie", false)) or str(_battle_config.get("return_target", "")) == "test_sortie":
		test_sortie_requested.emit()
	else:
		menu_requested.emit()

func _on_restart_pressed() -> void:
	get_tree().paused = false
	if bool(_battle_config.get("legacy_trial", false)):
		restart_requested.emit(_player_design.duplicate_design())
	else:
		rematch_requested.emit(_battle_config.duplicate(true))

func _on_change_enemy_pressed() -> void:
	get_tree().paused = false
	change_enemy_requested.emit(str(_battle_config.get("player_fleet_id", "")))

func _on_edit_design_pressed() -> void:
	get_tree().paused = false
	edit_design_requested.emit(str(_battle_config.get("player_design_id", "")))

func _on_menu_pressed() -> void:
	get_tree().paused = false
	menu_requested.emit()

func _toggle_result_log() -> void:
	if _result_log_scroll == null:
		return
	_result_log_scroll.visible = not _result_log_scroll.visible
	if _result_log_button != null:
		_result_log_button.text = "HIDE LOG" if _result_log_scroll.visible else "BATTLE LOG"

func _on_ship_destroyed(ship: ShipController) -> void:
	if ship != null and is_instance_valid(ship) and _impact_effects != null and is_instance_valid(_impact_effects):
		var wreck_snapshot: Dictionary = _hard_runtime_snapshot(ship)
		var wreck_key := str(ship.call("_telemetry_id")) if ship.has_method("_telemetry_id") else ""
		_impact_effects.handle_snapshot_vent(wreck_snapshot, ship.global_position, wreck_key, _simulation_tick, ship)
	if ship != null:
		var lost_name := str(ship.design.name) if ship.design != null else ""
		if lost_name.is_empty():
			lost_name = str(ship.display_name)
		if lost_name.is_empty():
			lost_name = "Unknown Ship"
		if int(ship.team) == TEAM_PLAYER:
			_player_losses.append(lost_name)
		else:
			_enemy_losses.append(lost_name)
	if ship != null and ship.formation != null:
		if ship.formation.group != null:
			ship.formation.group.remove_member(ship)
		ship.formation.clear()
	_selected_ships.erase(ship)
	_player_ships.erase(ship)
	_enemy_ships.erase(ship)
	_refresh_hud()
	if _finished:
		return
	if _scenario_active():
		if _player_ships.is_empty():
			_finish_scenario(false, "FLAGSHIP LOST")
		return
	if _enemy_ships.is_empty() and _player_ships.is_empty():
		_finish_battle(false, true)
	elif _enemy_ships.is_empty():
		_finish_battle(true)
	elif _player_ships.is_empty():
		_finish_battle(false)

func get_telemetry() -> CombatTelemetryScript:
	return telemetry

func _finish_battle(victory: bool, draw: bool = false) -> void:
	if _finished:
		return
	_finished = true
	var telemetry_report := telemetry.format_report()
	if not telemetry_report.is_empty():
		print("=== BATTLE TELEMETRY ===")
		print(telemetry_report)
	_set_hover_text("")
	_drag_active = false
	_selection_box.set_drag_rect(Rect2(), false)
	if get_tree().paused:
		get_tree().paused = false
		_pause_overlay.visible = false
		_pause_button.text = "PAUSE [P]"
	var loss_lines := "Ships lost - %s: %s\nShips lost - %s: %s" % [
		_player_fleet_name, _format_loss_list(_player_losses),
		_enemy_fleet_name, _format_loss_list(_enemy_losses)
	]
	var test_sortie := bool(_battle_config.get("test_sortie", false))
	if draw:
		_result_title.text = "DRAW"
		_result_title.add_theme_color_override("font_color", UiKit.COL_WARN)
		_result_summary.text = ("Both designs were destroyed.\n\n%s" if test_sortie else "Both fleets were destroyed.\n\n%s") % loss_lines
	elif victory:
		_result_title.text = "VICTORY"
		_result_title.add_theme_color_override("font_color", UiKit.COL_GOOD)
		_result_summary.text = ("Your design '%s' defeated '%s'.\n\n%s" if test_sortie else "Your fleet '%s' defeated '%s'.\n\n%s") % [_player_fleet_name, _enemy_fleet_name, loss_lines]
	else:
		_result_title.text = "DEFEAT"
		_result_title.add_theme_color_override("font_color", UiKit.COL_DANGER)
		_result_summary.text = ("Enemy design '%s' defeated '%s'.\n\n%s" if test_sortie else "Enemy fleet '%s' defeated '%s'.\n\n%s") % [_enemy_fleet_name, _player_fleet_name, loss_lines]
	if _scenario_active():
		var scenario_title := str(_scenario_config.get("title", _scenario_id.to_upper()))
		if victory:
			_result_title.text = "OBJECTIVE HELD"
			_result_title.add_theme_color_override("font_color", UiKit.COL_GOOD)
			_result_summary.text = "Scenario '%s' complete — %s.\n\n%s" % [scenario_title, _scenario_result_reason, loss_lines]
		else:
			_result_title.text = "OBJECTIVE FAILED"
			_result_title.add_theme_color_override("font_color", UiKit.COL_DANGER)
			_result_summary.text = "Scenario '%s' failed — %s.\n\n%s" % [scenario_title, _scenario_result_reason, loss_lines]
	if _result_log_label != null:
		_result_log_label.text = "\n".join(_battle_log) if not _battle_log.is_empty() else "NO STRUCTURAL LOSSES RECORDED"
	if _result_log_scroll != null:
		_result_log_scroll.visible = false
	if _result_log_button != null:
		_result_log_button.text = "BATTLE LOG"
	_result_overlay.visible = true

func _format_loss_list(losses: Array[String]) -> String:
	if losses.is_empty():
		return "none"
	var counts: Dictionary = {}
	var order: Array[String] = []
	for ship_name in losses:
		if not counts.has(ship_name):
			counts[ship_name] = 0
			order.append(ship_name)
		counts[ship_name] = int(counts[ship_name]) + 1
	var parts := PackedStringArray()
	for ship_name in order:
		var count := int(counts[ship_name])
		if count > 1:
			parts.append("%s x%d" % [ship_name, count])
		else:
			parts.append(ship_name)
	return ", ".join(parts)

func get_loss_report() -> Dictionary:
	return {
		"player": _player_losses.duplicate(),
		"enemy": _enemy_losses.duplicate(),
		"player_text": _format_loss_list(_player_losses),
		"enemy_text": _format_loss_list(_enemy_losses)
	}

func _refresh_hud() -> void:
	if _allies_label == null or _hostiles_label == null:
		return
	_update_fuel_remaining_label()
	_update_scenario_status()
	if _telemetry_label != null and _debug_enabled:
		_telemetry_label.text = _telemetry_hud_text()
	var player_alive := 0
	for ship in _player_ships:
		if is_instance_valid(ship) and ship.alive:
			player_alive += 1
	var enemy_alive := 0
	for ship in _enemy_ships:
		if is_instance_valid(ship) and ship.alive:
			enemy_alive += 1
	_allies_label.text = "ALLIES %d" % player_alive
	_hostiles_label.text = "HOSTILES %d" % enemy_alive

	var valid_selected: Array[ShipController] = []
	for ship in _selected_ships:
		if is_instance_valid(ship) and ship.alive and ship.team == TEAM_PLAYER:
			valid_selected.append(ship)
	_selected_ships = valid_selected
	if _selected_ships.is_empty():
		_selection_label.text = "NO SHIPS SELECTED  |  DRAG TO BOX-SELECT OR CTRL+A TO SELECT ALL"
		_selection_label.add_theme_color_override("font_color", UiKit.COL_MUTED)
		if _offline_badge_label != null:
			_offline_badge_label.visible = false
			_offline_badge_label.text = ""
		_update_command_card()
		return
	var total_shield := 0.0
	var total_shield_max := 0.0
	var total_hull := 0.0
	var total_hull_max := 0.0
	for ship in _selected_ships:
		total_shield += ship.shield_hp
		total_shield_max += ship.shield_max
		total_hull += ship.hull_hp
		total_hull_max += ship.hull_max
	var count := _selected_ships.size()
	var label := _player_design.name
	if count == 1:
		label = _selected_ships[0].display_name
	else:
		label = "%d SHIPS" % count
	var offline_count := 0
	for ship in _selected_ships:
		offline_count += int(ship.stats.get("offline_module_count", 0))
	var status_text := "SELECTED: %s  |  SHIELD %d/%d  |  HULL %d/%d" % [
		label,
		roundi(total_shield), roundi(total_shield_max),
		roundi(total_hull), roundi(total_hull_max)
	]
	if offline_count > 0 and bool(_systems_config.get("enabled", true)):
		status_text += "  |  SYSTEMS OFFLINE %d" % offline_count
	_selection_label.text = status_text
	_selection_label.add_theme_color_override("font_color", UiKit.COL_TEXT)
	if _offline_badge_label != null:
		var show_badge := offline_count > 0 and bool(_systems_config.get("enabled", true)) and bool((_systems_config.get("hud", {}) as Dictionary).get("offline_badge", true))
		_offline_badge_label.visible = show_badge
		_offline_badge_label.text = "OFFLINE %d" % offline_count if show_badge else ""
	_update_command_card()

func _update_fuel_remaining_label() -> void:
	if _fuel_remaining_label == null:
		return
	var ships: Array = []
	for ship in _selected_ships:
		if is_instance_valid(ship) and ship.alive:
			ships.append(ship)
	if ships.is_empty():
		for ship in _player_ships:
			if is_instance_valid(ship) and ship.alive:
				ships.append(ship)
	var usable := 0.0
	var capacity := 0.0
	for raw_ship in ships:
		var ship: ShipController = raw_ship
		if ship.structural_state.is_empty():
			continue
		var summary: Dictionary = FuelSystemScript.runtime_fuel_summary(ship.structural_state)
		usable += float(summary.get("usable_remaining", 0.0))
		capacity += float(summary.get("total_capacity", 0.0))
	if capacity > 0.0:
		_fuel_remaining_label.text = "FUEL REMAINING %.1f / %.1f t" % [usable, capacity]
	else:
		_fuel_remaining_label.text = "FUEL REMAINING --"

func _update_command_card() -> void:
	if _command_status_label == null:
		return
	var selected := _valid_selected_ships()
	if selected.is_empty():
		_command_status_label.text = "NO SELECTION\nRMB: Move  |  Ctrl+RMB: Attack-Move\nShift: Queue  |  Backspace: Cancel Last"
		return
	_sync_roe_option()
	var stance := selected[0].get_roe_stance()
	var stance_label := selected[0].roe.stance_label()
	for ship in selected:
		if ship.get_roe_stance() != stance:
			stance_label = "Mixed"
			break
	var preview := selected[0].get_order_preview()
	var lines: Array[String] = []
	lines.append("ROE: %s  |  QUEUED: %d" % [stance_label, preview.size()])
	if preview.is_empty():
		lines.append("ORDER: Idle / Auto")
	else:
		for index in range(mini(preview.size(), 4)):
			var entry: Dictionary = preview[index]
			var marker := ">" if index == 0 else " "
			var target_text := ""
			if entry.has("position"):
				var position: Vector3 = entry["position"]
				if absf(position.y) > 0.001:
					target_text = " (%.0f, y %+.0f, %.0f)" % [position.x, position.y, position.z]
				else:
					target_text = " (%.0f, %.0f)" % [position.x, position.z]
			elif entry.has("target_id"):
				target_text = " [ship]"
			lines.append("%s %s%s" % [marker, str(entry.get("label", "Order")), target_text])
		if preview.size() > 4:
			lines.append("... +%d more" % (preview.size() - 4))
	var formation = selected[0].formation
	if formation != null and formation.is_active():
		lines.append("FORMATION: %s  |  SLOT %d" % [str(formation.group.template_id).capitalize(), formation.slot_index + 1])
	_update_dc_toggle_state(selected)
	var dc_line := _damage_control_status_line(selected)
	if not dc_line.is_empty():
		lines.append(dc_line)
	_command_status_label.text = "\n".join(lines)

func _dc_target_compartment(ship) -> String:
	if ship == null or not is_instance_valid(ship) or ship.structural_state.is_empty():
		return ""
	var topology = ship.structural_state.get("compartments", {})
	if not (topology is Dictionary):
		return ""
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	var ids: Array[String] = []
	for raw_id in (topology as Dictionary).get("order", []):
		ids.append(str(raw_id))
	ids.sort()
	for comp_id in ids:
		var comp = compartments.get(comp_id, null)
		if comp is Dictionary and bool((comp as Dictionary).get("fire_active", false)):
			return comp_id
	for comp_id in ids:
		var comp = compartments.get(comp_id, null)
		if comp is Dictionary and float((comp as Dictionary).get("pressure", 0.0)) > 0.0:
			return comp_id
	return ids[0] if not ids.is_empty() else ""

func _is_dc_compartment_sealed(ship, compartment_id: String) -> bool:
	if ship == null or not is_instance_valid(ship) or ship.structural_state.is_empty() or compartment_id.is_empty():
		return false
	var dc: Dictionary = DamageControlSystemScript.get_dc_state(ship.structural_state)
	var sealed_panels: Dictionary = dc.get("sealed_panels", {}) if dc.get("sealed_panels", {}) is Dictionary else {}
	if sealed_panels.is_empty():
		return false
	var topology = ship.structural_state.get("compartments", {})
	if not (topology is Dictionary):
		return false
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	var comp = compartments.get(compartment_id, null)
	if not (comp is Dictionary):
		return false
	for raw_boundary in (comp as Dictionary).get("boundaries", []):
		if raw_boundary is Dictionary and sealed_panels.has(str((raw_boundary as Dictionary).get("panel_id", ""))):
			return true
	return false

func _update_dc_toggle_state(selected: Array) -> void:
	if _dc_seal_button == null:
		return
	var sealed := false
	if not selected.is_empty():
		sealed = _is_dc_compartment_sealed(selected[0], _dc_target_compartment(selected[0]))
	_dc_seal_button.text = "UNSEAL" if sealed else "SEAL"
	_dc_seal_button.tooltip_text = ("Reopen the selected ship's sealed compartment bulkheads (restores gas exchange and crew transit)." if sealed else "Seal the selected ship's at-risk compartment bulkheads (blocks gas exchange and crew transit).")

func _on_dc_seal_pressed() -> void:
	var selected: Array = _valid_selected_ships()
	if selected.is_empty():
		return
	var comp_id := _dc_target_compartment(selected[0])
	if comp_id.is_empty():
		return
	if _is_dc_compartment_sealed(selected[0], comp_id):
		selected[0].request_unseal_section(comp_id)
	else:
		selected[0].request_seal_section(comp_id)
	_update_dc_toggle_state(selected)

func _on_dc_vent_hold_started(button: Button) -> void:
	var selected: Array = _valid_selected_ships()
	if selected.is_empty():
		return
	var comp_id := _dc_target_compartment(selected[0])
	if comp_id.is_empty():
		return
	selected[0].request_vent_section(comp_id)

func _on_dc_vent_hold_released(_button: Button) -> void:
	pass

## Damage-control readiness line for the command card (only when the
## damage-control simulation is enabled for this battle).
func _damage_control_status_line(selected: Array) -> String:
	var ship = selected[0]
	if ship == null or not is_instance_valid(ship):
		return ""
	if ship.structural_state.is_empty() or not DamageControlSystemScript.is_enabled(ship.structural_state):
		return ""
	var snapshot: Dictionary = DamageControlSystemScript.readiness_snapshot(ship.structural_state)
	var team_count := int(snapshot.get("team_count", 0))
	if team_count <= 0:
		return "DC: no response teams"
	var metrics: Dictionary = snapshot.get("metrics", {}) if snapshot.get("metrics", {}) is Dictionary else {}
	var jobs_total := int(metrics.get("jobs_total", 0))
	var jobs_local := int(metrics.get("jobs_local", 0))
	var jobs_reassigned := int(metrics.get("jobs_reassigned", 0))
	var parts := PackedStringArray()
	parts.append("DC: %d team%s" % [team_count, "" if team_count == 1 else "s"])
	parts.append("ready %d%%" % roundi(float(snapshot.get("readiness", 0.0)) * 100.0))
	parts.append("%d/%d jobs" % [int(snapshot.get("active_jobs", 0)), int(snapshot.get("capacity", 0))])
	if int(snapshot.get("pending_incidents", 0)) > 0:
		parts.append("%d pending" % int(snapshot.get("pending_incidents", 0)))
	if jobs_total > 0:
		parts.append("%d local/%d reassigned" % [jobs_local, jobs_reassigned])
	return "  |  ".join(parts)

func _simulation_step(delta: float) -> void:
	_simulation_tick += 1
	if telemetry != null:
		telemetry.record_time(float(_simulation_tick) / maxf(float(_tick_rate), 1.0))
	_tick_formations(delta)
	_tick_ai_commander()
	_step_impact_fx(delta)
	var ships: Array[ShipController] = []
	for ship in _player_ships:
		if ship != null and is_instance_valid(ship) and ship.alive:
			ships.append(ship)
	for ship in _enemy_ships:
		if ship != null and is_instance_valid(ship) and ship.alive:
			ships.append(ship)
	for ship in ships:
		if is_instance_valid(ship) and ship.alive:
			ship.simulation_tick(delta)
			_emit_pressure_vapor(ship, delta)
			_emit_fuel_mist(ship, delta)
	var live_bolts: Array = []
	for bolt in _bolts:
		if bolt != null and is_instance_valid(bolt) and not bolt.is_queued_for_deletion():
			bolt.simulation_tick(delta)
			if not bolt.is_queued_for_deletion():
				live_bolts.append(bolt)
	_bolts = live_bolts
	_sync_impact_telemetry()
	_update_scenario(delta)

## Deterministic fleet-level altitude doctrine hook (Phase C7). Only runs in
## arenas with real vertical extent (half_y > 0), only on idle enemy ships with
## firing ROE, at a fixed tick interval, with zero RNG draws. half_y=0 arenas
## return before touching any state, so planar simulation stays byte-identical.
func _tick_ai_commander() -> void:
	if _arena_half_y <= 0.0:
		return
	var ai_cfg: Dictionary = _combat_config.get("ai_commander", {}) if _combat_config.get("ai_commander", {}) is Dictionary else {}
	if not bool(ai_cfg.get("altitude_enabled", false)):
		return
	var interval := maxi(int(ai_cfg.get("evaluation_interval_ticks", 90)), 1)
	if _simulation_tick % interval != 0:
		return
	for ship in _enemy_ships:
		if ship == null or not is_instance_valid(ship) or not ship.alive:
			continue
		if ship.roe == null or not ship.roe.can_fire():
			continue
		if ship.order_queue != null and not ship.order_queue.is_empty():
			continue
		var best_target: ShipController = null
		var best_distance_3d := INF
		for candidate in _player_ships:
			if candidate == null or not is_instance_valid(candidate) or not candidate.alive:
				continue
			var d3 := ship.global_position.distance_to(candidate.global_position)
			if d3 < best_distance_3d:
				best_distance_3d = d3
				best_target = candidate
		if best_target == null:
			continue
		var decision: Dictionary = AICommanderScript.evaluate_altitude_destination(
			ship.global_position,
			best_target.global_position,
			_arena_half_y,
			ship.sensor_range,
			ai_cfg
		)
		if bool(decision.get("issue", false)) and decision.get("destination", null) is Vector3:
			var destination: Vector3 = decision["destination"]
			var order := ship.issue_move(destination)
			if not order.is_empty():
				_ai_altitude_orders_issued += 1

func get_ai_altitude_orders_issued() -> int:
	return _ai_altitude_orders_issued

func _spawn_scenario_wave(wave_index: int, wave: Dictionary) -> void:
	if _scenario_enemy_templates.is_empty():
		return
	var count := maxi(int(wave.get("count", 1)), 1)
	var label := str(wave.get("label", "Wave %d" % (wave_index + 1)))
	for index in range(count):
		var template: Dictionary = _scenario_enemy_templates[index % _scenario_enemy_templates.size()]
		var base: Vector3 = _scenario_red_positions[(index + wave_index) % _scenario_red_positions.size()]
		var offset := Vector3((float(index) - float(count - 1) * 0.5) * 4.0, 0.0, -float(wave_index) * 3.0)
		_spawn_ship_from_record(TEAM_ENEMY, template, base + offset, _scenario_red_yaw, 100 + wave_index * 10 + index)
	add_battle_log_lines(["WAVE %d/%d INBOUND — %s (x%d)" % [wave_index + 1, _scenario_waves_total, label, count]])

func _update_scenario(delta: float) -> void:
	if not _scenario_active() or _finished:
		return
	_scenario_elapsed += delta
	var waves: Array = _scenario_config.get("waves", []) if _scenario_config.get("waves", []) is Array else []
	while _scenario_next_wave < waves.size():
		var raw_wave = waves[_scenario_next_wave]
		if not (raw_wave is Dictionary):
			_scenario_next_wave += 1
			continue
		var wave: Dictionary = raw_wave
		if _scenario_elapsed < float(wave.get("at_seconds", 0.0)):
			break
		_spawn_scenario_wave(_scenario_next_wave, wave)
		_scenario_next_wave += 1
	if _player_ships.is_empty():
		_finish_scenario(false, "FLAGSHIP LOST")
		return
	if not _scenario_command_online():
		_finish_scenario(false, "COMMAND LINK LOST")
		return
	if _scenario_elapsed >= maxf(float(_scenario_config.get("hold_seconds", 60.0)), 0.0):
		_finish_scenario(true, "RELIEF FLEET ARRIVED")
		return
	_update_scenario_status()

func _finish_scenario(victory: bool, reason: String) -> void:
	_scenario_result_reason = reason
	_finish_battle(victory)

func _emit_pressure_vapor(ship, delta: float) -> void:
	if _impact_effects == null or not is_instance_valid(_impact_effects):
		return
	if ship == null or not is_instance_valid(ship) or not ship.alive:
		return
	if ship.structural_state.is_empty():
		return
	var topology = ship.structural_state.get("compartments", {})
	if not (topology is Dictionary) or not bool((topology as Dictionary).get("enabled", false)):
		return
	var emitters: Array = PressureSystemScript.get_emitters(ship.structural_state)
	if emitters.is_empty():
		return
	_impact_effects.handle_pressure_emitters(emitters, ship, _simulation_tick, delta)

func _emit_fuel_mist(ship, delta: float) -> void:
	if _impact_effects == null or not is_instance_valid(_impact_effects):
		return
	if ship == null or not is_instance_valid(ship) or not ship.alive:
		return
	if ship.structural_state.is_empty():
		return
	var emitters: Array = FuelSystemScript.get_emitters(ship.structural_state)
	if emitters.is_empty():
		return
	_impact_effects.handle_fuel_mist_emitters(emitters, ship, _simulation_tick, delta)

func _step_impact_fx(delta: float) -> void:
	if _impact_effects == null or not is_instance_valid(_impact_effects):
		return
	_impact_effects.step(delta)

func on_impact_events(events: Array) -> void:
	if _impact_effects == null or not is_instance_valid(_impact_effects):
		return
	_impact_effects.handle_events(events)
	_sync_impact_telemetry()

func _sync_impact_telemetry() -> void:
	if telemetry == null:
		return
	if _impact_effects == null or not is_instance_valid(_impact_effects):
		return
	telemetry.record_fx_state(_impact_effects.get_counters_ref())

func set_impact_fx_enabled(value: bool) -> void:
	if _impact_effects != null and is_instance_valid(_impact_effects):
		_impact_effects.set_enabled(value)
		_sync_impact_telemetry()

func get_impact_fx_counters() -> Dictionary:
	if _impact_effects == null or not is_instance_valid(_impact_effects):
		return {}
	return _impact_effects.get_counters()

func advance_simulation(seconds: float) -> void:
	if _tick_delta <= 0.0:
		return
	var tick_count := maxi(roundi(seconds / _tick_delta), 0)
	for index in range(tick_count):
		if _finished:
			break
		_simulation_step(_tick_delta)
	_hud_refresh_timer = 0.0

func _tick_formations(delta: float) -> void:
	var stale: Array = []
	for group_id in _formation_groups.keys():
		var group = _formation_groups[group_id]
		if group == null or not _formation_group_is_active(group):
			stale.append(group_id)
			continue
		group.tick(delta, group.should_hold_for_engagement())
	for group_id in stale:
		_formation_groups.erase(group_id)

func _formation_group_is_active(group) -> bool:
	for member in group.get_members():
		if member == null or not is_instance_valid(member) or not member.alive:
			continue
		if member.formation != null and member.formation.group == group:
			return true
		if member.order_queue != null:
			for order in member.order_queue.orders:
				if order.get("formation", null) == group:
					return true
	return false

func _parse_obstacles() -> void:
	_obstacles.clear()
	for raw in _simulation_config.get("obstacles", []):
		if not (raw is Dictionary):
			continue
		var obstacle: Dictionary = raw
		var pos := _spatial_position_from_raw(obstacle.get("position", []), Vector3.INF)
		if pos == Vector3.INF:
			continue
		_obstacles.append({
			"id": str(obstacle.get("id", "")),
			"position": pos,
			"radius": float(obstacle.get("radius", 0.0))
		})

static func _spatial_position_from_raw(raw, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if raw is Vector3:
		return raw
	if raw is Array:
		var arr: Array = raw
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		if arr.size() >= 2:
			return Vector3(float(arr[0]), 0.0, float(arr[1]))
	return fallback

func _parse_spawn_points(raw) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if raw is Array:
		for item in raw:
			var point := _spatial_position_from_raw(item, Vector3.INF)
			if point != Vector3.INF:
				result.append(point)
	return result

func _build_obstacle_visuals() -> void:
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = PaletteData.color("battle.rock")
	rock_material.metallic = 0.25
	rock_material.roughness = 0.88
	var rim_material := StandardMaterial3D.new()
	rim_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim_material.albedo_color = PaletteData.color("battle.rock.rim")
	rim_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for obstacle in _obstacles:
		var radius := float(obstacle.get("radius", 0.0))
		var spawn_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var sphere := SphereMesh.new()
		sphere.radius = radius
		var rock := MeshInstance3D.new()
		rock.mesh = sphere
		rock.material_override = rock_material
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ring_mesh := TorusMesh.new()
		ring_mesh.inner_radius = radius
		ring_mesh.outer_radius = radius * 1.06
		ring_mesh.rings = 24
		ring_mesh.ring_segments = 6
		var rim := MeshInstance3D.new()
		rim.mesh = ring_mesh
		rim.material_override = rim_material
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _arena_half_y == 0.0:
			# Planar slab obstacle keeps its authored flattened presentation;
			# 3D volumes draw true spheres even when an obstacle sits at y = 0.
			sphere.height = radius * 1.2
			rock.position = Vector3(spawn_position.x, -0.2, spawn_position.z)
			rock.scale = Vector3(1.0, 0.45, 1.0)
			rim.position = Vector3(spawn_position.x, -1.1, spawn_position.z)
		else:
			# 3D obstacle is a true sphere at its data position + radius.
			sphere.height = radius * 2.0
			rock.position = spawn_position
			rim.position = spawn_position
		_world.add_child(rock)
		_world.add_child(rim)

func get_obstacles() -> Array[Dictionary]:
	return _obstacles

func has_line_of_sight(from_position: Vector3, to_position: Vector3, _ignore_ship = null) -> bool:
	# 3D ray segment vs. obstacle sphere; at y=0 arithmetic matches legacy XZ LOS.
	var segment := to_position - from_position
	var segment_length_sq := segment.length_squared()
	if segment_length_sq <= 0.000001:
		return true
	for obstacle in _obstacles:
		var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
		var radius := float(obstacle.get("radius", 0.0))
		var to_center := obstacle_position - from_position
		var t := clampf(to_center.dot(segment) / segment_length_sq, 0.0, 1.0)
		var closest := from_position + segment * t
		if (closest - obstacle_position).length() < radius:
			return false
	return true

func roll_hit(accuracy: float) -> bool:
	return _rng.randf() <= accuracy

func roll_unit() -> float:
	return _rng.randf()

func get_combat_config() -> Dictionary:
	return _combat_config

func get_selected_ships() -> Array[ShipController]:
	return _selected_ships

func get_formation_groups() -> Array:
	return _formation_groups.values()

func spawn_weapon_bolt(
		start: Vector3,
		target,
		damage: float,
		speed: float,
		color: Color,
		hit: bool,
		damage_type: String = "energy",
		damage_profile: Dictionary = {},
		source_ship = null,
		aim_slot: int = 0
	) -> void:
	var bolt := WeaponBolt.new()
	_world.add_child(bolt)
	var spatial_scale := float(_combat_config.get("engagement_scale", _arena_data.get("engagement_scale", 1.0)))
	bolt.setup(start, target, damage, speed, color, hit, damage_type, damage_profile, source_ship, aim_slot, spatial_scale)
	_bolts.append(bolt)

func spawn_impact(spawn_position: Vector3, color: Color, scale_multiplier: float = 1.0) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.42 * scale_multiplier
	sphere.height = 0.84 * scale_multiplier
	sphere.radial_segments = 8
	sphere.rings = 4
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.0
	var flash := MeshInstance3D.new()
	flash.mesh = sphere
	flash.material_override = material
	flash.position = spawn_position
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(flash)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(flash, "scale", Vector3.ONE * 2.1, 0.18)
	tween.tween_property(material, "albedo_color", PaletteData.with_alpha(color, 0.0), 0.18)
	tween.finished.connect(flash.queue_free)

func spawn_explosion(spawn_position: Vector3, color: Color, radius: float) -> void:
	for index in range(6):
		var direction := Vector3(randf_range(-1.0, 1.0), randf_range(-0.4, 1.0), randf_range(-1.0, 1.0))
		if direction.length_squared() < 0.01:
			direction = Vector3.UP
		var offset := direction.normalized() * randf_range(0.0, radius * 0.42)
		var flash_color := color.lerp(PaletteData.color("fx.flash"), randf_range(0.15, 0.55))
		spawn_impact(spawn_position + offset, flash_color, maxf(1.0, radius * randf_range(0.30, 0.48)))

func _spawn_move_marker(point: Vector3, color: Color) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 1.15
	torus.outer_radius = 1.50
	torus.rings = 28
	torus.ring_segments = 8
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.no_depth_test = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var marker := MeshInstance3D.new()
	marker.mesh = torus
	marker.material_override = material
	marker.position = Vector3(point.x, point.y + 0.25, point.z)
	marker.scale = Vector3.ONE * 0.45
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(marker)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(marker, "scale", Vector3.ONE * 1.5, 0.45)
	tween.tween_property(material, "albedo_color", PaletteData.with_alpha(color, 0.0), 0.45)
	tween.finished.connect(marker.queue_free)

func _build_altitude_guide() -> void:
	if _world == null:
		return
	_altitude_guide_root = Node3D.new()
	_altitude_guide_root.name = "AltitudeGuide"
	_world.add_child(_altitude_guide_root)
	_altitude_guide_mesh = ImmediateMesh.new()
	_altitude_guide_instance = MeshInstance3D.new()
	_altitude_guide_instance.name = "GuideLines"
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.render_priority = 2
	_altitude_guide_instance.material_override = material
	_altitude_guide_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_altitude_guide_instance.mesh = _altitude_guide_mesh
	_altitude_guide_root.add_child(_altitude_guide_instance)
	_altitude_guide_label = Label3D.new()
	_altitude_guide_label.name = "AltitudeReadout"
	_altitude_guide_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_altitude_guide_label.no_depth_test = true
	_altitude_guide_label.font_size = 28
	_altitude_guide_label.pixel_size = maxf(float(_orders_config.get("altitude_label_pixel_size", 0.09)), 0.001)
	_altitude_guide_label.outline_size = 6
	_altitude_guide_label.modulate = PaletteData.color("ui.accent.bright")
	_altitude_guide_label.outline_modulate = PaletteData.color("scene.background")
	_altitude_guide_label.render_priority = 4
	_altitude_guide_root.add_child(_altitude_guide_label)

	# Subtle translucent altitude disc fill (squared palette material; cull off so visible from below).
	_altitude_disc_fill = MeshInstance3D.new()
	_altitude_disc_fill.name = "AltitudeDiscFill"
	_altitude_disc_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var disc_cyl := CylinderMesh.new()
	disc_cyl.top_radius = 1.0
	disc_cyl.bottom_radius = 1.0
	disc_cyl.height = 0.05
	disc_cyl.radial_segments = 48
	disc_cyl.rings = 1
	_altitude_disc_fill.mesh = disc_cyl
	var fill_material := StandardMaterial3D.new()
	fill_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_material.albedo_color = PaletteData.with_alpha(PaletteData.color("fx.route"), 0.18)
	fill_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_altitude_disc_fill.material_override = fill_material
	_altitude_guide_root.add_child(_altitude_disc_fill)
	_altitude_guide_root.visible = false

	if _hud_root != null:
		_altitude_gesture_label = Label.new()
		_altitude_gesture_label.name = "AltitudeHudReadout"
		_altitude_gesture_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_altitude_gesture_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_altitude_gesture_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_altitude_gesture_label.add_theme_font_size_override("font_size", 15)
		_altitude_gesture_label.add_theme_color_override("font_color", UiKit.COL_ACCENT)
		_altitude_gesture_label.add_theme_constant_override("outline_size", 6)
		_altitude_gesture_label.add_theme_color_override("font_outline_color", PaletteData.color("scene.background"))
		_altitude_gesture_label.anchor_left = 0.5
		_altitude_gesture_label.anchor_right = 0.5
		_altitude_gesture_label.anchor_top = 1.0
		_altitude_gesture_label.anchor_bottom = 1.0
		_altitude_gesture_label.offset_left = -300.0
		_altitude_gesture_label.offset_right = 300.0
		_altitude_gesture_label.offset_top = -116.0
		_altitude_gesture_label.offset_bottom = -88.0
		_altitude_gesture_label.visible = false
		_hud_root.add_child(_altitude_gesture_label)

func _render_altitude_guide(ground_point: Vector3, y: float) -> void:
	if _altitude_guide_mesh == null or _altitude_guide_root == null:
		return
	_altitude_guide_mesh.clear_surfaces()
	_altitude_guide_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	_altitude_guide_segment_count = 0
	var stem_color := PaletteData.color("ui.accent.bright")
	var disc_color := PaletteData.color("fx.route")
	var ground_color := PaletteData.with_alpha(PaletteData.color("ui.accent"), 0.75)
	var gx := ground_point.x
	var gz := ground_point.z
	_guide_segment(Vector3(gx, 0.0, gz), Vector3(gx, y, gz), stem_color)
	var radius := maxf(float(_orders_config.get("altitude_disc_radius", 9.0)), 0.5)
	var segments := maxi(int(_orders_config.get("altitude_disc_segments", 48)), 12)
	# Ground-plane reference ring.
	var ground_ring_radius := radius * 0.45
	for i in range(24):
		var a0 := TAU * float(i) / 24.0
		var a1 := TAU * float(i + 1) / 24.0
		_guide_segment(
			Vector3(gx + cos(a0) * ground_ring_radius, 0.0, gz + sin(a0) * ground_ring_radius),
			Vector3(gx + cos(a1) * ground_ring_radius, 0.0, gz + sin(a1) * ground_ring_radius),
			ground_color
		)
	# Altitude disc: outer and inner rings plus crosshair spokes and radial ticks.
	var outer_color := stem_color
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		_guide_segment(
			Vector3(gx + cos(a0) * radius, y, gz + sin(a0) * radius),
			Vector3(gx + cos(a1) * radius, y, gz + sin(a1) * radius),
			outer_color
		)
		_guide_segment(
			Vector3(gx + cos(a0) * radius * 0.62, y, gz + sin(a0) * radius * 0.62),
			Vector3(gx + cos(a1) * radius * 0.62, y, gz + sin(a1) * radius * 0.62),
			disc_color
		)
		if i % 4 == 0:
			_guide_segment(
				Vector3(gx + cos(a0) * radius, y, gz + sin(a0) * radius),
				Vector3(gx + cos(a0) * radius * 1.16, y, gz + sin(a0) * radius * 1.16),
				stem_color
			)
	for spoke in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		_guide_segment(Vector3(gx, y, gz) + (spoke as Vector3) * (radius * 0.15), Vector3(gx, y, gz) + (spoke as Vector3) * (radius * 1.28), disc_color)
	_altitude_guide_mesh.surface_end()
	if _altitude_disc_fill != null:
		_altitude_disc_fill.position = Vector3(gx, y, gz)
		_altitude_disc_fill.scale = Vector3(radius, 1.0, radius)
	var height_offset := maxf(float(_orders_config.get("altitude_label_height_offset", 3.0)), 0.5)
	var formatted_y := "%+.1f m" % y
	var label_pos := Vector3(gx, y + maxf(height_offset, radius * 0.85), gz)
	# Size pixel_size from true camera-to-label distance so glyph height stays ~30 screen px.
	var dist_to_label := 60.0
	var fov_deg := 46.0
	var viewport_h := 900.0
	if _camera != null and is_instance_valid(_camera):
		dist_to_label = maxf(_camera.global_position.distance_to(label_pos), 5.0)
		fov_deg = _camera.fov
		if _camera.get_viewport() != null:
			viewport_h = maxf(_camera.get_viewport().get_visible_rect().size.y, 1.0)
	var world_per_px := (2.0 * dist_to_label * tan(deg_to_rad(fov_deg * 0.5))) / viewport_h
	_altitude_guide_label.pixel_size = maxf((30.0 * world_per_px) / 28.0, 0.0005)
	_altitude_guide_label.text = "Y = %s" % formatted_y
	# Above the disc top so the vertical stem (ending at y) never crosses the text.
	_altitude_guide_label.position = label_pos
	_altitude_guide_label.visible = true
	_altitude_guide_root.visible = true
	if _altitude_gesture_label != null:
		_altitude_gesture_label.text = "ALTITUDE  Y = %s   |   release RMB commits   |   Esc cancels to planar" % formatted_y
		_altitude_gesture_label.visible = true
	# Mirror live drag altitude into the command card ALTITUDE field (no order side effect).
	if _altitude_spin != null:
		_altitude_spin.value = _clamp_altitude(y)

func _guide_segment(a: Vector3, b: Vector3, color: Color) -> void:
	_altitude_guide_mesh.surface_set_color(color)
	_altitude_guide_mesh.surface_add_vertex(a)
	_altitude_guide_mesh.surface_set_color(color)
	_altitude_guide_mesh.surface_add_vertex(b)
	_altitude_guide_segment_count += 1

func _hide_altitude_guide() -> void:
	if _altitude_guide_mesh != null:
		_altitude_guide_mesh.clear_surfaces()
	if _altitude_guide_root != null and is_instance_valid(_altitude_guide_root):
		_altitude_guide_root.visible = false
	if _altitude_gesture_label != null and is_instance_valid(_altitude_gesture_label):
		_altitude_gesture_label.visible = false
	_altitude_guide_segment_count = 0

func _add_world_box(box_size: Vector3, spawn_position: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = spawn_position
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(instance)
	return instance

func _make_wrapped_label(text: String, font_size: int, color: Color) -> Label:
	var label := _make_label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
