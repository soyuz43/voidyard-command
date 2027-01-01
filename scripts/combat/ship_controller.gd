class_name ShipController
extends Node3D

signal destroyed(ship)

const DefenseComponentScript = preload("res://scripts/combat/components/defense_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const ROEComponentScript = preload("res://scripts/combat/components/roe_component.gd")
const SteeringComponentScript = preload("res://scripts/combat/components/steering_component.gd")
const FormationComponentScript = preload("res://scripts/combat/components/formation_component.gd")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const LoadSolverScript = preload("res://scripts/shipbuilding/load_solver.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const CombatTelemetryScript = preload("res://scripts/combat/combat_telemetry.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1
const STATUS_BAR_WIDTH := 2.7
const STATUS_BAR_HEIGHT := 0.13

var team: int = TEAM_PLAYER
var design: ShipDesign
var stats: Dictionary = {}
var hull: Dictionary = {}
var combat_config: Dictionary = {}
var battle = null
var display_name: String = ""
var alive: bool = true

var hull_hp: float = 0.0
var hull_max: float = 0.0
var shield_hp: float = 0.0
var shield_max: float = 0.0
var shield_regen: float = 0.0
var shield_regen_delay: float = 0.0
var hull_repair: float = 0.0
var armor: float = 0.0
var armor_mitigation: float = 0.0
var max_speed: float = 0.0
var turn_rate: float = 0.0
var sensor_range: float = 110.0
var visual_radius: float = 3.0
var selected: bool = false
var velocity: Vector3 = Vector3.ZERO
var angular_velocity: Vector3 = Vector3.ZERO
var structural_state: Dictionary = {}
var section_detacher = null
var compiled: Dictionary = {}

var defense: DefenseComponentScript
var order_queue: OrderQueueComponentScript
var roe: ROEComponentScript
var steering: SteeringComponentScript
var formation: FormationComponentScript
var mount_components: Array[MountComponentScript] = []
var last_damage_result: Dictionary = {}

var _simulation_tick: int = 0
var _orbiting_direction: float = 1.0
var _guard_position: Vector3 = Vector3.ZERO
var _arena_half_x: float = 0.0
var _arena_half_y: float = 0.0
var _arena_half_z: float = 0.0
var _arrival_radius: float = 0.0
var _engagement: Dictionary = {}
var _engaged_this_tick: bool = false
var _mount_pivots: Dictionary = {}
var _mount_local_origins: Dictionary = {}
var _mount_muzzle_offsets: Dictionary = {}
var _mount_base_bases: Dictionary = {}
var _selection_ring: MeshInstance3D
var _shield_bubble: MeshInstance3D
var _shield_flash_time: float = 0.0
var _status_anchor: Node3D
var _shield_fill: MeshInstance3D
var _hull_fill: MeshInstance3D
var _shield_fill_material: StandardMaterial3D
var _hull_fill_material: StandardMaterial3D
var _bar_vertical_offset: float = 3.4
var _weapon_visual_by_module: Dictionary = {}
var _engine_visuals_by_module: Dictionary = {}
var _mount_base_visuals_by_module: Dictionary = {}
var _ship_visual_root: Node3D
var _last_visual_result: Dictionary = {}
var _visual_detail: String = ShipVisualBuilderScript.DETAIL_FULL
var _null_telemetry := CombatTelemetryScript.new()
var _systems_config: Dictionary = {}
var _debug_visual_mode: bool = false
var _reroute_timers: Dictionary = {}
var _reroute_attempted: Dictionary = {}
var system_events: Array[Dictionary] = []
var last_external_impulse: Vector3 = Vector3.ZERO
var _external_impulse_cause: String = ""
var _external_impulse_budget: float = 0.0
var _pressure_config: Dictionary = {}
var crew_shock_time_left: float = 0.0
var crew_shock_active: bool = false

func _ready() -> void:
	_null_telemetry.enabled = false

func setup(p_team: int, p_design: ShipDesign, p_stats: Dictionary, p_hull: Dictionary, p_battle, p_display_name: String = "", p_combat_config: Dictionary = {}, p_compiled: Dictionary = {}) -> void:
	team = p_team
	design = p_design.duplicate_design() if p_design != null else p_design
	stats = p_stats.duplicate(true)
	hull = p_hull
	battle = p_battle
	combat_config = ShipCalculator.get_combat_data(p_combat_config)
	_systems_config = combat_config.get("systems", {}) if combat_config.get("systems", {}) is Dictionary else {}
	_pressure_config = combat_config.get("pressure", {}) if combat_config.get("pressure", {}) is Dictionary else {}
	_external_impulse_budget = maxf(float(_pressure_config.get("max_impulse_dv", 6.0)), 0.0)
	last_external_impulse = Vector3.ZERO
	_external_impulse_cause = ""
	crew_shock_time_left = 0.0
	crew_shock_active = false
	compiled = p_compiled.duplicate(true) if not p_compiled.is_empty() else {}
	if compiled.is_empty() and design != null:
		compiled = BlueprintCompiler.compile(design, {
			"config": Catalog.shipbuilding,
			"components": Catalog.components,
			"combat_config": combat_config
		})
	if hull.is_empty():
		hull = compiled.get("hull", {})
	display_name = p_display_name
	if display_name.is_empty():
		display_name = design.name
	hull_max = float(stats.get("hull_hp", 1.0))
	hull_hp = hull_max
	shield_max = float(stats.get("shield_capacity", 0.0))
	shield_hp = shield_max
	shield_regen = float(stats.get("shield_regen", 0.0))
	hull_repair = float(stats.get("hull_repair", 0.0))
	armor = float(stats.get("armor", 0.0))
	armor_mitigation = float(stats.get("armor_mitigation", 0.0))
	max_speed = float(stats.get("max_speed", 0.0))
	turn_rate = float(stats.get("turn_rate", 0.0))
	sensor_range = maxf(float(stats.get("sensor_range", 0.0)), 0.0)
	if battle != null and battle.has_method("roll_unit"):
		_orbiting_direction = 1.0 if float(battle.roll_unit()) > 0.5 else -1.0
	else:
		_orbiting_direction = 1.0 if randf() > 0.5 else -1.0

	var simulation: Dictionary = combat_config.get("simulation", {})
	_arena_half_x = float(simulation.get("arena_half_x", 0.0))
	_arena_half_y = float(simulation.get("arena_half_y", 0.0))
	_arena_half_z = float(simulation.get("arena_half_z", 0.0))
	_arrival_radius = maxf(
		float(simulation.get("arrival_radius", 0.0)),
		float(combat_config.get("steering", {}).get("arrival_radius", 0.0))
	)
	_engagement = combat_config.get("engagement", {})

	defense = DefenseComponentScript.new()
	defense.setup(stats, combat_config)
	order_queue = OrderQueueComponentScript.new()
	roe = ROEComponentScript.new()
	roe.setup(combat_config.get("roe", {}))
	steering = SteeringComponentScript.new()
	steering.setup(combat_config.get("steering", {}))
	formation = FormationComponentScript.new()
	_guard_position = Vector3(global_position.x, global_position.y if _arena_half_y > 0.0 else 0.0, global_position.z)
	roe.set_guard_anchor(_guard_position)
	_refresh_defense_mirror()
	for weapon in stats.get("weapons", []):
		var mount := MountComponentScript.new()
		mount.setup(weapon, combat_config.get("fire_control", {}))
		mount.offline_rest_delay = maxf(float(_systems_config.get("offline_mount_rest_delay", 0.6)), 0.0)
		mount.set_online(bool(weapon.get("online", true)))
		mount_components.append(mount)
	_build_visuals()
	for raw_weapon in stats.get("weapons", []):
		if raw_weapon is Dictionary:
			var weapon: Dictionary = raw_weapon
			_weapon_visual_by_module[str(weapon.get("module_id", ""))] = int(weapon.get("visual_index", 0))
	if bool(stats.get("graph_mode", false)) and design != null and not design.nodes.is_empty():
		structural_state = StructuralCombatScript.initialize_state(
			design,
			stats.get("load_result", {}),
			Catalog.shipbuilding,
			combat_config,
			hull,
			Catalog.components,
			_compiled_geometry()
		)
	_build_status_bar()
	_update_status_bar()

func set_section_detacher(detacher) -> void:
	section_detacher = detacher

func issue_move(point: Vector3, append: bool = false) -> Dictionary:
	if not alive:
		return {}
	var order := order_queue.issue(OrderQueueComponentScript.TYPE_MOVE, {"position": _clamp_destination(point)}, append, _simulation_tick)
	if not order.is_empty() and not append:
		_on_order_preempted(false)
	return order

func issue_attack(target_ship, append: bool = false) -> Dictionary:
	if not alive or not is_instance_valid(target_ship) or not target_ship.alive or target_ship.team == team:
		return {}
	var order := order_queue.issue(OrderQueueComponentScript.TYPE_ATTACK, {"target": target_ship}, append, _simulation_tick)
	if not order.is_empty() and not append:
		_on_order_preempted(false)
	return order

func issue_attack_move(point: Vector3, append: bool = false) -> Dictionary:
	if not alive:
		return {}
	var order := order_queue.issue(OrderQueueComponentScript.TYPE_ATTACK_MOVE, {"position": _clamp_destination(point)}, append, _simulation_tick)
	if not order.is_empty() and not append:
		_on_order_preempted(false)
	return order

func issue_guard(point: Vector3 = global_position, append: bool = false) -> Dictionary:
	if not alive:
		return {}
	var order := order_queue.issue(OrderQueueComponentScript.TYPE_GUARD, {"position": _clamp_point(point)}, append, _simulation_tick)
	if not order.is_empty() and not append:
		_on_order_preempted(false)
	return order

func issue_hold_position(append: bool = false, point: Variant = null) -> Dictionary:
	if not alive:
		return {}
	var hold_point := Vector3(global_position.x, global_position.y if _arena_half_y > 0.0 else 0.0, global_position.z)
	if point is Vector3:
		hold_point = _clamp_point(point)
	else:
		hold_point.y = _clamp_altitude(hold_point.y)
	var order := order_queue.issue(OrderQueueComponentScript.TYPE_HOLD_POSITION, {"position": hold_point}, append, _simulation_tick)
	if not order.is_empty() and not append:
		_on_order_preempted(false)
	return order

func issue_stop() -> void:
	if not alive:
		return
	order_queue.issue(OrderQueueComponentScript.TYPE_STOP, {}, false, _simulation_tick)
	_on_order_preempted(true)

func issue_formation_order(order_type: String, point: Vector3, group, slot_index: int, append: bool = false) -> Dictionary:
	if not alive or group == null:
		return {}
	var params := {
		"position": _clamp_point(point),
		"formation": group,
		"formation_id": int(group.group_id),
		"slot_index": slot_index
	}
	var order := order_queue.issue(order_type, params, append, _simulation_tick)
	if not order.is_empty() and not append:
		_on_order_preempted(false)
	return order

func cancel_last_order() -> void:
	if not alive:
		return
	if order_queue.is_empty():
		return
	var cancelled_active := order_queue.size() == 1
	order_queue.cancel_last()
	if cancelled_active:
		_on_order_preempted(true)

func set_roe_stance(stance: String) -> bool:
	if not alive:
		return false
	return roe.set_stance(stance, "command")

func get_roe_stance() -> String:
	return roe.stance if roe != null else ""

func get_current_order() -> Dictionary:
	return order_queue.current() if order_queue != null else {}

func get_order_preview() -> Array[Dictionary]:
	return order_queue.preview() if order_queue != null else []

func get_waypoints() -> Array[Dictionary]:
	return order_queue.waypoints() if order_queue != null else []

func set_selected(value: bool) -> void:
	selected = value
	if _selection_ring != null:
		_selection_ring.visible = value and alive

func apply_damage(amount: float, hit_position: Vector3 = Vector3.ZERO, impact_direction: Vector3 = Vector3.ZERO, damage_type: String = "energy", damage_profile: Dictionary = {}, attacker = null, ray_origin: Variant = null) -> Dictionary:
	if not alive or amount <= 0.0:
		return {}
	var profile := damage_profile if not damage_profile.is_empty() else _damage_profile_for_type(damage_type)
	var result := defense.resolve_hit(amount, impact_direction, global_transform.basis, profile)
	var hull_damage := float(result.get("hull_damage", 0.0))
	hull_hp = maxf(0.0, hull_hp - hull_damage)
	last_damage_result = result
	_telemetry().record_hit(_telemetry_id(), amount, _simulation_time())
	if attacker != null and is_instance_valid(attacker) and attacker != self and attacker.team != team:
		roe.on_damaged(attacker)
	var effect_position := hit_position
	if effect_position == Vector3.ZERO:
		effect_position = global_position + Vector3.UP * 0.8
	var forwarded_events: Array = []
	forwarded_events.append_array(_defense_impact_events(result, effect_position, impact_direction, damage_type, profile))
	if hull_damage > 0.0 and not structural_state.is_empty() and impact_direction.length_squared() > 0.000001:
		forwarded_events.append_array(_resolve_structural_impact(hull_damage, hit_position, impact_direction, damage_type, profile, attacker, ray_origin, result, amount))
	result["impact_events"] = forwarded_events
	if not forwarded_events.is_empty() and battle != null and battle.has_method("on_impact_events"):
		battle.on_impact_events(forwarded_events)
	_refresh_defense_mirror()
	if float(result.get("shield_absorbed", 0.0)) > 0.0:
		_shield_flash_time = defense.flash_timer
		if _shield_bubble != null:
			_shield_bubble.visible = true
		if battle != null and battle.has_method("spawn_impact"):
			battle.spawn_impact(effect_position, _team_color().lightened(0.28), 0.8)
	if hull_damage > 0.0 and battle != null and battle.has_method("spawn_impact"):
		battle.spawn_impact(effect_position, PaletteData.color("fx.impact"), 1.0)
	_update_status_bar()
	if hull_hp <= 0.0:
		_die()
	return result

func _defense_impact_events(result: Dictionary, effect_position: Vector3, impact_direction: Vector3, damage_type: String, profile: Dictionary) -> Array:
	var enriched: Array = []
	var raw_events = result.get("events", [])
	if not (raw_events is Array):
		return enriched
	var direction := Vector3.FORWARD
	if impact_direction.length_squared() > 0.000001:
		direction = impact_direction.normalized()
	var normal_world := -direction
	var local_point := to_local(effect_position)
	var inverse_basis := global_transform.basis.orthonormalized().inverse()
	var local_direction := inverse_basis * direction
	if local_direction.length_squared() <= 0.000001:
		local_direction = Vector3.FORWARD
	local_direction = local_direction.normalized()
	var weapon_id := str(profile.get("weapon_id", damage_type))
	for raw_event in raw_events:
		if not (raw_event is Dictionary):
			continue
		var event: Dictionary = (raw_event as Dictionary).duplicate(true)
		event["part_id"] = ""
		event["edge_id"] = ""
		event["point_local"] = local_point
		event["normal_local"] = -local_direction
		event["direction_local"] = local_direction
		event["damage"] = float(event.get("amount", 0.0))
		event["residual_ap"] = 0.0
		event["weapon_id"] = weapon_id
		event["damage_type"] = damage_type
		event["material"] = ""
		event["tick"] = _simulation_tick
		event["point_world"] = effect_position
		event["normal_world"] = normal_world
		event["direction_world"] = direction
		event["ship_key"] = _telemetry_id()
		event["ship_velocity"] = velocity
		event["ship_angular_velocity"] = angular_velocity
		event["ship_origin_world"] = global_position
		enriched.append(event)
	return enriched

func _enrich_structural_event(raw_event: Dictionary, edge_metrics_before: Dictionary, panel_metrics_before: Dictionary) -> Dictionary:
	var event: Dictionary = raw_event.duplicate(true)
	var point_local := Vector3.ZERO
	if event.get("point_local", null) is Vector3:
		point_local = event["point_local"]
	var normal_local := Vector3.ZERO
	if event.get("normal_local", null) is Vector3:
		normal_local = event["normal_local"]
	var direction_local := Vector3.FORWARD
	if event.get("direction_local", null) is Vector3:
		direction_local = event["direction_local"]
	if direction_local.length_squared() > 0.000001:
		direction_local = direction_local.normalized()
	var basis := global_transform.basis
	var world_direction := basis * direction_local
	if world_direction.length_squared() > 0.000001:
		world_direction = world_direction.normalized()
	else:
		world_direction = Vector3.FORWARD
	var world_normal := basis * normal_local
	if world_normal.length_squared() > 0.000001:
		world_normal = world_normal.normalized()
	else:
		world_normal = -world_direction
	event["point_world"] = global_transform * point_local
	event["normal_world"] = world_normal
	event["direction_world"] = world_direction
	event["ship_key"] = _telemetry_id()
	event["ship_velocity"] = velocity
	event["ship_angular_velocity"] = angular_velocity
	event["ship_origin_world"] = global_position
	var part_id := str(event.get("part_id", ""))
	var panel_metric = panel_metrics_before.get(part_id, null)
	if panel_metric is Dictionary:
		var half: Vector3 = (panel_metric as Dictionary).get("half_extents", Vector3.ZERO)
		event["part_span"] = maxf(maxf(half.x * 2.0, half.y * 2.0), 0.1)
		event["part_thickness"] = maxf(half.z * 2.0, 0.02)
	else:
		var edge_id := str(event.get("edge_id", part_id))
		var edge_metric = edge_metrics_before.get(edge_id, null)
		if edge_metric is Dictionary:
			var size: Vector3 = (edge_metric as Dictionary).get("size", Vector3.ZERO)
			event["part_span"] = maxf(maxf(size.y, size.z), 0.1)
			event["part_thickness"] = maxf(minf(size.y, size.z), 0.02)
		else:
			event["part_span"] = 1.0
			event["part_thickness"] = 0.08
	return event

func _resolve_structural_impact(amount: float, hit_position: Vector3, impact_direction: Vector3, damage_type: String, profile: Dictionary, attacker, ray_origin: Variant, result: Dictionary, weapon_damage: float = -1.0) -> Array:
	var origin := hit_position
	if ray_origin is Vector3:
		origin = ray_origin
	elif hit_position == Vector3.ZERO:
		origin = global_position
	var context := {
		"weapon": str(profile.get("weapon_name", damage_type)),
		"weapon_id": str(profile.get("weapon_id", damage_type)),
		"source_id": _source_id_for(attacker),
		"tick": _simulation_tick,
		"damage_type": damage_type,
		"impact_arc": defense.arc_id_for_impact(impact_direction, global_transform.basis) if defense != null else "",
		"ignition_event": true
	}
	var geometry: Dictionary = combat_config.get("structural", {}).get("geometry", {})
	var ray_length := float(geometry.get("default_ray_length", 200.0))
	var edge_metrics_before: Dictionary = structural_state.get("edge_metrics", {}) if structural_state.get("edge_metrics", {}) is Dictionary else {}
	var panel_metrics_before: Dictionary = structural_state.get("panel_metrics", {}) if structural_state.get("panel_metrics", {}) is Dictionary else {}
	# Structural geometry is authored in ship-local combat space, so the incoming
	# world-space ray has to be brought into that frame before it is cast.
	var local_ray := to_local_ray(origin, impact_direction)
	var structural_result := StructuralCombatScript.resolve_ray_damage(
		structural_state,
		local_ray[0],
		local_ray[1],
		ray_length,
		amount,
		profile,
		context
	)
	result["structural"] = structural_result
	last_damage_result = result
	context_weapon_id = str(context.get("weapon_id", ""))
	var now_time := _simulation_time()
	for raw_consequence in structural_result.get("pressure_consequences", []):
		if not (raw_consequence is Dictionary):
			continue
		var consequence: Dictionary = raw_consequence
		var local_impulse := PressureSystemScript.compute_impulse_dv_local(structural_state, consequence)
		if local_impulse.length_squared() > 0.0000001:
			var world_impulse := global_transform.basis * local_impulse
			apply_external_impulse(world_impulse, "pressure_load")
		var shock_cfg: Dictionary = _pressure_config.get("shock", {}) if _pressure_config.get("shock", {}) is Dictionary else {}
		apply_crew_shock(float(shock_cfg.get("duration", 4.0)))
	_record_pressure_load_telemetry(structural_result, now_time)
	var structural_events: Array = []
	var panel_state_changed := false
	var destroyed_panels: Array[String] = []
	for raw_event in structural_result.get("impact_events", []):
		if raw_event is Dictionary:
			var enriched := _enrich_structural_event(raw_event as Dictionary, edge_metrics_before, panel_metrics_before)
			structural_events.append(enriched)
			var event_kind := str(enriched.get("kind", ""))
			if event_kind == "panel_breached" or event_kind == "panel_destroyed":
				panel_state_changed = true
			if event_kind == "panel_destroyed":
				var destroyed_id := str(enriched.get("part_id", ""))
				if not destroyed_id.is_empty() and not destroyed_panels.has(destroyed_id):
					destroyed_panels.append(destroyed_id)
	for raw_load in structural_result.get("pressure_loads", []):
		if raw_load is Dictionary and str((raw_load as Dictionary).get("kind", "")) == "panel":
			var load_panel_id := str((raw_load as Dictionary).get("id", ""))
			var load_state := str(structural_state.get("panel_state", {}).get(load_panel_id, "intact"))
			if load_state != "intact":
				panel_state_changed = true
			if load_state == "destroyed" and not destroyed_panels.has(load_panel_id):
				destroyed_panels.append(load_panel_id)
	# Classify heavy keel hits from the weapon's raw damage, not the hull
	# damage that survived shields and armor.
	_record_structural_telemetry(structural_result, weapon_damage if weapon_damage >= 0.0 else amount)
	if battle != null and battle.has_method("add_battle_log_lines"):
		battle.add_battle_log_lines(structural_result.get("battle_log_lines", []))
	var detached_sections: Array = structural_result.get("detached_sections", [])
	if not detached_sections.is_empty() and section_detacher != null:
		section_detacher.spawn_sections(self, detached_sections)
	if structural_result.has("core_design"):
		design = structural_result["core_design"]
		structural_state["design"] = design
	var live_update: Dictionary = {}
	var structural_batch := false
	var runtime_supply_change := bool(structural_result.get("fuel_supply_changed", false))
	if not runtime_supply_change:
		for raw_module_event in structural_result.get("module_events", []):
			if raw_module_event is Dictionary and str((raw_module_event as Dictionary).get("kind", "")) == "module_destroyed":
				runtime_supply_change = true
				break
	if not runtime_supply_change:
		for raw_system_event in structural_result.get("system_events", []):
			if raw_system_event is Dictionary and str((raw_system_event as Dictionary).get("kind", "")) == "module_destroyed":
				runtime_supply_change = true
				break
	if structural_result.has("core_stats"):
		if structural_result.has("core_compiled"):
			compiled = (structural_result["core_compiled"] as Dictionary).duplicate(true)
		elif structural_result.has("core_geometry"):
			compiled["geometry"] = (structural_result["core_geometry"] as Dictionary).duplicate(true)
		_apply_core_structural_stats(
			structural_result["core_stats"],
			structural_result.get("core_compiled", {}),
			structural_result.get("core_geometry", {})
		)
		live_update = {
			"live_evaluation": structural_result.get("live_evaluation", {}),
			"system_events": structural_result.get("system_events", []),
			"system_log_lines": structural_result.get("system_log_lines", [])
		}
		structural_batch = not (structural_result.get("severed_edges", []) as Array).is_empty() \
			or not (structural_result.get("ruptured_links", []) as Array).is_empty() \
			or runtime_supply_change
	elif panel_state_changed:
		var panel_route_affected := false
		for panel_id in destroyed_panels:
			if ResourceNetworkScript.panel_carries_link_path(
				structural_state.get("design"), panel_id, structural_state.get("link_records", []),
				Catalog.components, Catalog.shipbuilding):
				panel_route_affected = true
				break
		if panel_route_affected and not structural_state.is_empty():
			live_update = _refresh_live_after_state_change(context, "route_severed")
			live_update["system_events"] = (live_update.get("system_events", []) as Array).duplicate()
			live_update["system_log_lines"] = (live_update.get("system_log_lines", []) as Array).duplicate()
			(live_update["system_events"] as Array).append_array(structural_result.get("system_events", []))
			(live_update["system_log_lines"] as Array).append_array(structural_result.get("system_log_lines", []))
			structural_batch = not (live_update.get("live_evaluation", {}) as Dictionary).is_empty() \
				or runtime_supply_change or not (structural_result.get("ruptured_links", []) as Array).is_empty()
		elif runtime_supply_change and not structural_state.is_empty():
			live_update = _refresh_live_after_state_change(context, "")
			live_update = _merge_direct_structural_events(live_update, structural_result)
			structural_batch = true
		else:
			_build_graph_visuals(_team_color())
			if not (structural_result.get("system_events", []) as Array).is_empty() or not (structural_result.get("system_log_lines", []) as Array).is_empty():
				live_update = {
					"live_evaluation": {},
					"system_events": structural_result.get("system_events", []),
					"system_log_lines": structural_result.get("system_log_lines", [])
				}
	elif runtime_supply_change and not structural_state.is_empty():
		live_update = _refresh_live_after_state_change(context, "")
		live_update = _merge_direct_structural_events(live_update, structural_result)
		structural_batch = true
	elif not (structural_result.get("system_events", []) as Array).is_empty() or not (structural_result.get("system_log_lines", []) as Array).is_empty():
		live_update = {
			"live_evaluation": {},
			"system_events": structural_result.get("system_events", []),
			"system_log_lines": structural_result.get("system_log_lines", [])
		}
	if not live_update.is_empty():
		_emit_system_transitions(live_update.get("system_events", []), live_update.get("system_log_lines", []))
		if structural_batch:
			_schedule_reroute(live_update.get("live_evaluation", {}), true)
	return structural_events

func _refresh_live_after_state_change(context: Dictionary, cause_hint: String = "") -> Dictionary:
	if structural_state.is_empty():
		return {}
	var live_update: Dictionary = StructuralCombatScript.refresh_live_state(structural_state, context, cause_hint)
	var live_eval: Dictionary = live_update.get("live_evaluation", {}) if live_update.get("live_evaluation", {}) is Dictionary else {}
	if not live_eval.is_empty():
		design = structural_state.get("design")
		var new_stats: Dictionary = ShipCalculator.calculate_graph(
			hull, design, Catalog.components, combat_config, Catalog.shipbuilding, live_eval)
		_apply_core_structural_stats(new_stats)
	return live_update

func _merge_direct_structural_events(live_update: Dictionary, structural_result: Dictionary) -> Dictionary:
	var merged: Dictionary = live_update.duplicate()
	var events: Array = (structural_result.get("system_events", []) as Array).duplicate()
	events.append_array(merged.get("system_events", []))
	var logs: Array = (structural_result.get("system_log_lines", []) as Array).duplicate()
	logs.append_array(merged.get("system_log_lines", []))
	merged["system_events"] = events
	merged["system_log_lines"] = logs
	return merged

func _emit_system_transitions(events: Array, log_lines: Array) -> void:
	if not events.is_empty():
		for raw_event in events:
			if raw_event is Dictionary:
				system_events.append((raw_event as Dictionary).duplicate(true))
	if battle != null and battle.has_method("on_system_events"):
		battle.on_system_events(self, events, log_lines)
	elif battle != null and battle.has_method("add_battle_log_lines") and not log_lines.is_empty():
		battle.add_battle_log_lines(log_lines)

func _isolation_causal_line(valve_changes: Array) -> String:
	if valve_changes.is_empty() or structural_state.is_empty():
		return ""
	var topology: Dictionary = structural_state.get("compartments", {}) if structural_state.get("compartments", {}) is Dictionary else {}
	var compartments: Dictionary = topology.get("compartments", {}) if topology.get("compartments", {}) is Dictionary else {}
	var subject := "Damage control"
	for raw_id in topology.get("order", []):
		var comp_id := str(raw_id)
		var comp: Dictionary = compartments.get(comp_id, {})
		if bool(comp.get("fire_active", false)):
			subject = "%s fire" % DamageControlSystemScript.zone_display_label(structural_state, comp_id)
			break
	var snapshot: Dictionary = DamageControlSystemScript.valve_snapshot(structural_state)
	var isolated_labels: Array[String] = []
	for raw_cell_key in (snapshot.get("cells", {}) as Dictionary).keys():
		var cell_key := str(raw_cell_key)
		var valve: Dictionary = (snapshot.get("cells", {}) as Dictionary)[cell_key]
		if not bool(valve.get("isolated", false)):
			continue
		var branch_text := str(valve.get("label", cell_key))
		if bool(valve.get("shared", false)):
			branch_text += " (shared trunk)"
		isolated_labels.append(branch_text)
	isolated_labels.sort()
	var module_states: Dictionary = stats.get("module_states", {}) if stats.get("module_states", {}) is Dictionary else {}
	var module_records: Dictionary = structural_state.get("module_records", {}) if structural_state.get("module_records", {}) is Dictionary else {}
	var online_engines := 0
	var total_engines := 0
	for raw_module_id in module_records.keys():
		var module_id := str(raw_module_id)
		var record: Dictionary = module_records.get(module_id, {})
		var component_id := str(record.get("type", ""))
		if component_id.contains("engine") or component_id.contains("drive"):
			total_engines += 1
			var live: Dictionary = module_states.get(module_id, {}) if module_states.get(module_id, {}) is Dictionary else {}
			if bool(live.get("online", true)):
				online_engines += 1
	var isolated_text := ", ".join(isolated_labels)
	if isolated_text.is_empty():
		return ""
	if total_engines <= 0:
		return "%s \u2014 %s isolated." % [subject, isolated_text]
	if online_engines > 0:
		var active_labels: Array[String] = []
		var link_states: Dictionary = structural_state.get("link_states", {}) if structural_state.get("link_states", {}) is Dictionary else {}
		var link_records = structural_state.get("link_records", [])
		if link_records is Array:
			for raw_link in link_records:
				if raw_link is Dictionary and str((raw_link as Dictionary).get("resource_type", "")) == "fuel":
					var lid := str((raw_link as Dictionary).get("id", ""))
					if str(link_states.get(lid, "")) == "active":
						active_labels.append(DamageControlSystemScript.link_display_label(lid))
		active_labels.sort()
		return "%s \u2014 %s isolated \u2014 engines remain online through %s." % [subject, isolated_text, ", ".join(active_labels)]
	return "%s \u2014 %s isolated \u2014 all engine feeds lost; ship drifts." % [subject, isolated_text]

## Manual damage-control action: closes or opens the physical fuel isolation
## valve addressed by a branch cell, feed id, or compartment id. Returns the
## damage-control result so a command surface can report the outcome.
func request_fuel_isolation(target: String, isolated: bool = true) -> Dictionary:
	if structural_state.is_empty() or not DamageControlSystemScript.is_enabled(structural_state):
		return {"changed": false, "reason": "disabled"}
	var result: Dictionary = DamageControlSystemScript.set_valve_isolated(structural_state, target, isolated, {"tick": _simulation_tick, "reason": "manual_command"})
	if bool(result.get("changed", false)):
		var live_update: Dictionary = _refresh_live_after_state_change({"tick": _simulation_tick}, "isolated" if isolated else "reopened")
		(result["events"] as Array).append_array(live_update.get("system_events", []))
		(result["log_lines"] as Array).append_array(live_update.get("system_log_lines", []))
		var causal := _isolation_causal_line(result.get("links", []))
		if not causal.is_empty():
			(result["log_lines"] as Array).append(causal)
		_emit_system_transitions(result.get("events", []), result.get("log_lines", []))
	return result

## Manual CO2 purge of an already isolated branch.
func request_fuel_purge(target: String) -> Dictionary:
	if structural_state.is_empty() or not DamageControlSystemScript.is_enabled(structural_state):
		return {"changed": false, "reason": "disabled"}
	var result: Dictionary = DamageControlSystemScript.purge_branch(structural_state, target, {"tick": _simulation_tick, "reason": "manual_command"})
	if bool(result.get("changed", false)):
		var live_update: Dictionary = _refresh_live_after_state_change({"tick": _simulation_tick}, "isolated")
		(result["events"] as Array).append_array(live_update.get("system_events", []))
		(result["log_lines"] as Array).append_array(live_update.get("system_log_lines", []))
		_emit_system_transitions(result.get("events", []), result.get("log_lines", []))
	return result

## Manual emergency vent of a compartment through an online vent_hatch.
func request_vent_section(compartment_id: String) -> Dictionary:
	if structural_state.is_empty() or not DamageControlSystemScript.is_enabled(structural_state):
		return {"changed": false, "reason": "disabled", "events": [], "log_lines": []}
	var result: Dictionary = DamageControlSystemScript.vent_section(structural_state, compartment_id, {"tick": _simulation_tick, "reason": "manual_command"})
	if bool(result.get("changed", false)):
		var live_update: Dictionary = _refresh_live_after_state_change({"tick": _simulation_tick}, "vented")
		(result["events"] as Array).append_array(live_update.get("system_events", []))
		(result["log_lines"] as Array).append_array(live_update.get("system_log_lines", []))
		_emit_system_transitions(result.get("events", []), result.get("log_lines", []))
	return result

## Manual seal of a compartment's intact internal boundaries.
func request_seal_section(compartment_id: String) -> Dictionary:
	if structural_state.is_empty() or not DamageControlSystemScript.is_enabled(structural_state):
		return {"changed": false, "reason": "disabled", "events": [], "log_lines": []}
	var result: Dictionary = DamageControlSystemScript.seal_section(structural_state, compartment_id, {"tick": _simulation_tick, "reason": "manual_command"})
	if bool(result.get("changed", false)):
		_emit_system_transitions(result.get("events", []), result.get("log_lines", []))
	return result

## Manual reopen of a compartment's sealed internal boundaries.
func request_unseal_section(compartment_id: String) -> Dictionary:
	if structural_state.is_empty() or not DamageControlSystemScript.is_enabled(structural_state):
		return {"changed": false, "reason": "disabled", "events": [], "log_lines": []}
	var result: Dictionary = DamageControlSystemScript.unseal_section(structural_state, compartment_id, {"tick": _simulation_tick, "reason": "manual_command"})
	if bool(result.get("changed", false)):
		_emit_system_transitions(result.get("events", []), result.get("log_lines", []))
	return result

func _is_damage_control_online(module_states: Dictionary) -> bool:
	var module_records: Dictionary = structural_state.get("module_records", {}) if structural_state.get("module_records", {}) is Dictionary else {}
	var ids: Array[String] = []
	for raw_id in module_states.keys():
		ids.append(str(raw_id))
	ids.sort()
	for module_id in ids:
		var state: Dictionary = module_states.get(module_id, {}) if module_states.get(module_id, {}) is Dictionary else {}
		if not bool(state.get("online", false)):
			continue
		var record: Dictionary = module_records.get(module_id, {}) if module_records.get(module_id, {}) is Dictionary else {}
		if str(record.get("type", "")) == "damage_control":
			return true
	return false

func _link_consumer_and_resource(link: Dictionary) -> Array[String]:
	var resource_type := str(link.get("resource_type", ""))
	var module_records: Dictionary = structural_state.get("module_records", {}) if structural_state.get("module_records", {}) is Dictionary else {}
	var endpoints := [
		[str(link.get("from_part", "")), str(link.get("from_port", ""))],
		[str(link.get("to_part", "")), str(link.get("to_port", ""))]
	]
	for endpoint in endpoints:
		var part_id := str(endpoint[0])
		var port_id := str(endpoint[1])
		var record: Dictionary = module_records.get(part_id, {}) if module_records.get(part_id, {}) is Dictionary else {}
		var component: Dictionary = Catalog.components.get(str(record.get("type", "")), {}) if Catalog.components.get(str(record.get("type", "")), {}) is Dictionary else {}
		for raw_port in component.get("ports", []):
			if raw_port is Dictionary and str((raw_port as Dictionary).get("id", "")) == port_id:
				var port_type := str((raw_port as Dictionary).get("type", ""))
				if port_type.ends_with("_in"):
					return [part_id, resource_type]
	return ["", resource_type]

func _schedule_reroute(live_evaluation: Dictionary, structural_batch: bool) -> void:
	if not bool(_systems_config.get("enabled", true)):
		return
	var reroute_config: Dictionary = _systems_config.get("reroute", {}) if _systems_config.get("reroute", {}) is Dictionary else {}
	if not bool(reroute_config.get("enabled", false)):
		return
	if structural_batch:
		_reroute_timers.clear()
		_reroute_attempted.clear()
	var module_states: Dictionary = live_evaluation.get("module_states", {}) if live_evaluation.get("module_states", {}) is Dictionary else {}
	var link_states: Dictionary = live_evaluation.get("link_states", {}) if live_evaluation.get("link_states", {}) is Dictionary else {}
	if module_states.is_empty() or link_states.is_empty():
		return
	if bool(reroute_config.get("requires_damage_control", true)) and not _is_damage_control_online(module_states):
		return
	var delay_seconds := maxf(float(reroute_config.get("delay_seconds", 8.0)), 0.0)
	var simulation: Dictionary = combat_config.get("simulation", {})
	var tick_rate := maxi(int(simulation.get("tick_rate", 60)), 1)
	var delay_ticks := maxi(1, int(round(delay_seconds * float(tick_rate))))
	var raw_links = structural_state.get("link_records", [])
	if not (raw_links is Array):
		return
	var links: Array[Dictionary] = []
	for raw_link in raw_links:
		if raw_link is Dictionary:
			links.append(raw_link)
	links.sort_custom(func(first, second): return str(first.get("id", "")) < str(second.get("id", "")))
	for raw_link in links:
		var link: Dictionary = raw_link
		var link_id := str(link.get("id", ""))
		if str(link_states.get(link_id, "")) != "blocked":
			continue
		if bool(link.get("manual", false)):
			continue
		if DamageControlSystemScript.is_enabled(structural_state) and DamageControlSystemScript.is_link_blocked_by_isolation(structural_state, link_id):
			continue
		var consumer_info := _link_consumer_and_resource(link)
		var consumer_id := str(consumer_info[0])
		var resource_type := str(consumer_info[1])
		if consumer_id.is_empty() or not module_states.has(consumer_id):
			continue
		var key := "%s|%s" % [consumer_id, resource_type]
		if _reroute_attempted.has(key) or _reroute_timers.has(key):
			continue
		_reroute_timers[key] = delay_ticks

func _tick_reroute_timers() -> void:
	if _reroute_timers.is_empty():
		return
	var keys: Array[String] = []
	for raw_key in _reroute_timers.keys():
		keys.append(str(raw_key))
	keys.sort()
	var due: Array[String] = []
	for key in keys:
		var remaining := int(_reroute_timers.get(key, 0)) - 1
		if remaining <= 0:
			due.append(key)
			_reroute_timers.erase(key)
		else:
			_reroute_timers[key] = remaining
	if due.is_empty():
		return
	for raw_key in _reroute_timers.keys():
		_reroute_attempted[str(raw_key)] = true
	_reroute_timers.clear()
	for key in due:
		_reroute_attempted[key] = true
	_attempt_reroute(due)

func _attempt_reroute(due_keys: Array[String]) -> void:
	if structural_state.is_empty():
		return
	var reroute_config: Dictionary = _systems_config.get("reroute", {}) if _systems_config.get("reroute", {}) is Dictionary else {}
	var current_states: Dictionary = structural_state.get("module_states", {}) if structural_state.get("module_states", {}) is Dictionary else {}
	if bool(reroute_config.get("requires_damage_control", true)) and not _is_damage_control_online(current_states):
		return
	var snapshot = StructuralCombatScript.build_live_snapshot(structural_state)
	var ruptured: Dictionary = structural_state.get("ruptured_link_ids", {}) if structural_state.get("ruptured_link_ids", {}) is Dictionary else {}
	if not ruptured.is_empty():
		var kept_rupture_links: Array[Dictionary] = []
		for raw_link in snapshot.links:
			if raw_link is Dictionary:
				var link_ref: Dictionary = raw_link
				var link_ref_id := str(link_ref.get("id", ""))
				if ruptured.has(link_ref_id) and not bool(link_ref.get("manual", false)):
					continue
				kept_rupture_links.append(link_ref)
		snapshot.links = kept_rupture_links
	# A branch the crew deliberately isolated must not be silently re-routed:
	# new routes may not cross an isolated run, and consumers whose feed was
	# cut on purpose are skipped entirely.
	var forbidden_cells: Dictionary = {}
	var skip_consumers: Dictionary = {}
	if DamageControlSystemScript.is_enabled(structural_state):
		forbidden_cells = DamageControlSystemScript.isolated_cells(structural_state)
		skip_consumers = DamageControlSystemScript.isolation_skipped_consumers(structural_state)
	ResourceNetworkScript.auto_route_missing(snapshot, Catalog.components, Catalog.shipbuilding, forbidden_cells, skip_consumers)
	structural_state["link_records"] = StructuralCombatScript._duplicate_links(snapshot.links)
	if not ruptured.is_empty():
		var present_link_ids: Dictionary = {}
		for raw_link in structural_state["link_records"]:
			if raw_link is Dictionary:
				present_link_ids[str((raw_link as Dictionary).get("id", ""))] = true
		for raw_ruptured_id in ruptured.keys():
			if not present_link_ids.has(str(raw_ruptured_id)):
				ruptured.erase(raw_ruptured_id)
		structural_state["ruptured_link_ids"] = ruptured
	var live_update := StructuralCombatScript.refresh_live_state(structural_state, {"tick": _simulation_tick}, "rerouted", snapshot)
	var live_eval: Dictionary = live_update.get("live_evaluation", {})
	var online_events := 0
	for raw_event in live_update.get("system_events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online" and str((raw_event as Dictionary).get("cause", "")) == "rerouted":
			online_events += 1
	if not live_eval.is_empty():
		design = structural_state.get("design")
		var reroute_stats: Dictionary = ShipCalculator.calculate_graph(
			hull, design, Catalog.components, combat_config, Catalog.shipbuilding, live_eval)
		_apply_core_structural_stats(reroute_stats)
	_emit_system_transitions(live_update.get("system_events", []), live_update.get("system_log_lines", []))
	if battle != null and battle.has_method("on_reroute_attempt"):
		battle.on_reroute_attempt(self, due_keys.size(), online_events, _simulation_time())

func to_local_ray(world_origin: Vector3, world_direction: Vector3) -> Array[Vector3]:
	var local_origin := to_local(world_origin)
	var local_direction := global_transform.basis.orthonormalized().inverse() * world_direction
	if local_direction.length_squared() <= 0.000001:
		return [local_origin, Vector3(0.0, 0.0, 1.0)]
	return [local_origin, local_direction.normalized()]

func _telemetry() -> CombatTelemetryScript:
	if battle != null and battle.get("telemetry") != null:
		return battle.telemetry
	return _null_telemetry

func _telemetry_id() -> String:
	return "%s#%d" % [display_name, get_instance_id()]

func _simulation_time() -> float:
	var rate := 60.0
	var simulation: Dictionary = combat_config.get("simulation", {})
	if not simulation.is_empty():
		rate = maxf(float(simulation.get("tick_rate", 60.0)), 1.0)
	return float(_simulation_tick) / rate

func _record_structural_telemetry(structural_result: Dictionary, hit_amount: float) -> void:
	var telemetry := _telemetry()
	if telemetry == null:
		return
	var target_id := _telemetry_id()
	var now := _simulation_time()
	var edge_records: Dictionary = structural_state.get("edge_records", {})
	for raw_hit in structural_result.get("edges_hit", []):
		var hit: Dictionary = raw_hit
		var edge_id := str(hit.get("id", ""))
		var record: Dictionary = edge_records.get(edge_id, {})
		telemetry.record_edge_damage(
			target_id, edge_id, float(hit.get("damage_applied", 0.0)),
			str(record.get("girder_type", "")), str(record.get("material", "")),
			str(context_weapon_id), hit_amount, now)
	for raw_info in structural_result.get("severed_edges", []):
		var info: Dictionary = raw_info
		telemetry.record_sever(
			target_id, str(info.get("edge_id", "")), str(info.get("girder_type", "")),
			str(info.get("material", "")), str(info.get("weapon", "")), now)
	for raw_section in structural_result.get("detached_sections", []):
		var section: Dictionary = raw_section
		telemetry.record_detachment(
			target_id, str(section.get("section_id", "")), (section.get("node_ids", []) as Array).size(), now)

var context_weapon_id: String = ""

func _record_pressure_load_telemetry(structural_result: Dictionary, time: float) -> void:
	var telemetry := _telemetry()
	if telemetry == null:
		return
	var target_id := _telemetry_id()
	for raw_load in structural_result.get("pressure_loads", []):
		if raw_load is Dictionary:
			var load: Dictionary = raw_load
			telemetry.record_pressure_load(
				target_id, str(load.get("id", "")), str(load.get("kind", "")),
				float(load.get("amount", 0.0)), float(load.get("applied", 0.0)),
				str(load.get("compartment_id", "")), time)

func apply_external_impulse(delta_v: Vector3, cause: String = "") -> Vector3:
	if not alive or delta_v.length_squared() <= 0.000000001:
		return Vector3.ZERO
	var max_dv := maxf(float(_pressure_config.get("max_impulse_dv", 6.0)), 0.0)
	if max_dv <= 0.0:
		return Vector3.ZERO
	var budget := minf(_external_impulse_budget, max_dv)
	if budget <= 0.0:
		return Vector3.ZERO
	var applied := delta_v
	if applied.length() > budget:
		applied = applied.normalized() * budget
	velocity += applied
	_external_impulse_budget = maxf(_external_impulse_budget - applied.length(), 0.0)
	last_external_impulse = applied
	_external_impulse_cause = cause
	return applied

func apply_crew_shock(duration: float = -1.0) -> void:
	var shock_cfg: Dictionary = _pressure_config.get("shock", {}) if _pressure_config.get("shock", {}) is Dictionary else {}
	var configured := float(shock_cfg.get("duration", 4.0))
	var resolved := duration if duration > 0.0 else configured
	if resolved <= 0.0:
		return
	crew_shock_time_left = maxf(crew_shock_time_left, resolved)
	crew_shock_active = true

func get_crew_shock_time_left() -> float:
	return crew_shock_time_left

func _shock_accuracy_multiplier() -> float:
	if not crew_shock_active:
		return 1.0
	var shock_cfg: Dictionary = _pressure_config.get("shock", {}) if _pressure_config.get("shock", {}) is Dictionary else {}
	return clampf(float(shock_cfg.get("accuracy_multiplier", 1.0)), 0.0, 2.0)

func _shock_turn_multiplier() -> float:
	if not crew_shock_active:
		return 1.0
	var shock_cfg: Dictionary = _pressure_config.get("shock", {}) if _pressure_config.get("shock", {}) is Dictionary else {}
	return clampf(float(shock_cfg.get("turn_multiplier", 1.0)), 0.0, 2.0)

func _source_id_for(attacker) -> String:
	if attacker == null or not is_instance_valid(attacker):
		return ""
	if attacker is ShipController:
		return attacker.display_name if not attacker.display_name.is_empty() else str(attacker.name)
	return str(attacker.name)

func _apply_core_structural_stats(core_stats: Dictionary, core_compiled: Dictionary = {}, core_geometry: Dictionary = {}) -> void:
	if core_stats.is_empty():
		return
	stats = core_stats
	if not core_compiled.is_empty():
		compiled = core_compiled.duplicate(true)
	elif not core_geometry.is_empty():
		compiled["geometry"] = core_geometry.duplicate(true)
	hull_max = maxf(float(stats.get("hull_hp", hull_max)), 1.0)
	hull_hp = minf(hull_hp, hull_max)
	max_speed = float(stats.get("max_speed", 0.0))
	turn_rate = float(stats.get("turn_rate", 0.0))
	sensor_range = maxf(float(stats.get("sensor_range", 0.0)), 0.0)
	hull_repair = float(stats.get("hull_repair", 0.0))
	if defense != null:
		defense.reconfigure(stats, combat_config)
		_refresh_defense_mirror()
	# The core design lost girders, panels, and modules, so the ship has to be
	# re-rendered from the surviving graph or the hull would still look whole.
	_build_graph_visuals(_team_color())
	_rebuild_mounts_after_prune()
	_update_module_visual_visibility()
	_update_status_bar()

func _update_module_visual_visibility() -> void:
	var active_modules: Dictionary = {}
	for raw_module in stats.get("assigned_modules", []):
		if raw_module is Dictionary:
			active_modules[str((raw_module as Dictionary).get("module_id", ""))] = true
	for module_id in _engine_visuals_by_module.keys():
		var show_engine := active_modules.has(str(module_id))
		for node in _engine_visuals_by_module[module_id]:
			if node != null and is_instance_valid(node):
				node.visible = show_engine
	for module_id in _mount_base_visuals_by_module.keys():
		var mount_base = _mount_base_visuals_by_module[module_id]
		if mount_base != null and is_instance_valid(mount_base):
			mount_base.visible = active_modules.has(str(module_id))

func _rebuild_mounts_after_prune() -> void:
	var module_states: Dictionary = structural_state.get("module_state", {}) if structural_state.get("module_state", {}) is Dictionary else {}
	var previous_mounts: Dictionary = {}
	for old_mount in mount_components:
		var old_spec: Dictionary = old_mount.spec
		var old_id := str(old_spec.get("module_id", old_spec.get("slot", "")))
		if str(module_states.get(old_id, "intact")) == "destroyed":
			old_mount.set_destroyed()
		if not old_id.is_empty():
			previous_mounts[old_id] = {
				"yaw": old_mount.current_yaw,
				"pitch": old_mount.current_pitch,
				"online": old_mount.online,
				"offline_elapsed": old_mount.offline_elapsed,
				"offline_start_yaw": old_mount._offline_start_yaw,
				"offline_start_pitch": old_mount._offline_start_pitch
			}
	mount_components.clear()
	var weapons: Array = stats.get("weapons", [])
	var active_visual_indices: Dictionary = {}
	for raw_weapon in weapons:
		if not (raw_weapon is Dictionary):
			continue
		var weapon: Dictionary = raw_weapon
		var module_id := str(weapon.get("module_id", ""))
		if _weapon_visual_by_module.has(module_id):
			weapon["visual_index"] = int(_weapon_visual_by_module[module_id])
		var visual_index := int(weapon.get("visual_index", 0))
		active_visual_indices[visual_index] = true
		var mount := MountComponentScript.new()
		mount.setup(weapon, combat_config.get("fire_control", {}))
		mount.offline_rest_delay = maxf(float(_systems_config.get("offline_mount_rest_delay", 0.6)), 0.0)
		var previous: Dictionary = previous_mounts.get(module_id, {}) if previous_mounts.get(module_id, {}) is Dictionary else {}
		if not previous.is_empty():
			mount.current_yaw = float(previous.get("yaw", mount.current_yaw))
			mount.current_pitch = float(previous.get("pitch", mount.current_pitch))
			mount.offline_elapsed = float(previous.get("offline_elapsed", 0.0))
			mount._offline_start_yaw = float(previous.get("offline_start_yaw", mount.current_yaw))
			mount._offline_start_pitch = float(previous.get("offline_start_pitch", mount.current_pitch))
			mount.online = bool(previous.get("online", true))
		if str(module_states.get(module_id, "intact")) == "destroyed":
			mount.set_destroyed()
		else:
			mount.set_online(bool(weapon.get("online", true)))
		mount_components.append(mount)
	for visual_index in _mount_pivots.keys():
		var pivot = _mount_pivots[visual_index]
		if pivot != null and is_instance_valid(pivot):
			pivot.visible = active_visual_indices.has(visual_index)

func simulation_tick(delta: float) -> void:
	if not alive:
		return
	_simulation_tick += 1
	_engaged_this_tick = false
	_external_impulse_budget = maxf(float(_pressure_config.get("max_impulse_dv", 6.0)), 0.0)
	if crew_shock_time_left > 0.0:
		crew_shock_time_left = maxf(crew_shock_time_left - delta, 0.0)
	crew_shock_active = crew_shock_time_left > 0.0
	_update_visual_detail()
	_tick_reroute_timers()
	if not structural_state.is_empty():
		var pressure_tick: Dictionary = PressureSystemScript.tick(structural_state, delta, _simulation_tick)
		var pressure_events: Array = pressure_tick.get("events", [])
		var pressure_logs: Array = pressure_tick.get("log_lines", [])
		if not pressure_events.is_empty() or not pressure_logs.is_empty():
			_emit_system_transitions(pressure_events, pressure_logs)
		var topology = structural_state.get("compartments", {})
		if topology is Dictionary and bool((topology as Dictionary).get("enabled", false)):
			_telemetry().record_pressure_state(_telemetry_id(), PressureSystemScript.get_snapshot(structural_state))
		var fuel_tick: Dictionary = FuelSystemScript.tick(structural_state, delta, _simulation_tick)
		var fuel_events: Array = fuel_tick.get("events", [])
		var fuel_logs: Array = fuel_tick.get("log_lines", [])
		if bool(fuel_tick.get("supply_changed", false)):
			var fuel_update := _refresh_live_after_state_change({"tick": _simulation_tick}, "supply_lost")
			var combined_events: Array = fuel_events.duplicate()
			combined_events.append_array(fuel_update.get("system_events", []))
			var combined_logs: Array = fuel_logs.duplicate()
			combined_logs.append_array(fuel_update.get("system_log_lines", []))
			_emit_system_transitions(combined_events, combined_logs)
		elif not fuel_events.is_empty() or not fuel_logs.is_empty():
			_emit_system_transitions(fuel_events, fuel_logs)
		var dc_tick: Dictionary = DamageControlSystemScript.tick(structural_state, delta, _simulation_tick)
		var dc_events: Array = (dc_tick.get("events", []) as Array).duplicate()
		var dc_logs: Array = (dc_tick.get("log_lines", []) as Array).duplicate()
		var fire_loads: Array = dc_tick.get("damage_loads", []) if dc_tick.get("damage_loads", []) is Array else []
		if not fire_loads.is_empty():
			var fire_result: Dictionary = StructuralCombatScript.apply_fire_heat_loads(structural_state, fire_loads, {"tick": _simulation_tick})
			dc_events.append_array(fire_result.get("events", []))
			dc_logs.append_array(fire_result.get("log_lines", []))
		var valve_changes: Array = dc_tick.get("valve_changes", []) if dc_tick.get("valve_changes", []) is Array else []
		if not valve_changes.is_empty():
			var isolation_update: Dictionary = _refresh_live_after_state_change({"tick": _simulation_tick}, "isolated")
			dc_events.append_array(isolation_update.get("system_events", []))
			dc_logs.append_array(isolation_update.get("system_log_lines", []))
			var causal := _isolation_causal_line(valve_changes)
			if not causal.is_empty():
				dc_logs.append(causal)
		if not dc_events.is_empty() or not dc_logs.is_empty():
			_emit_system_transitions(dc_events, dc_logs)
	defense.tick(delta)
	if design != null and bool(stats.get("graph_mode", false)) and velocity.length_squared() > 0.0001:
		# Fatigue only modifies effective structural integrity in combat; it never severs edges on its own.
		LoadSolverScript.accumulate_fatigue(design, stats.get("load_result", {}), delta, Catalog.shipbuilding)
	if hull_repair > 0.0 and hull_hp > 0.0 and hull_hp < hull_max:
		hull_hp = minf(hull_max, hull_hp + hull_repair * delta)
	_refresh_defense_mirror()
	_update_shield_flash(delta)
	_update_status_anchor()
	_update_status_bar()

	var order := order_queue.current()
	_sync_formation(order)
	if order.is_empty():
		_simulation_idle(delta)
		return
	var order_type := str(order.get("type", ""))
	match order_type:
		OrderQueueComponentScript.TYPE_MOVE:
			_simulation_move(delta, order, false)
		OrderQueueComponentScript.TYPE_ATTACK_MOVE:
			_simulation_move(delta, order, true)
		OrderQueueComponentScript.TYPE_ATTACK:
			_simulation_attack(delta, order)
		OrderQueueComponentScript.TYPE_GUARD:
			_simulation_guard(delta, order, false)
		OrderQueueComponentScript.TYPE_HOLD_POSITION:
			_simulation_guard(delta, order, true)
		_:
			_simulation_idle(delta)

func _simulation_idle(delta: float) -> void:
	var target := _acquire_target("idle", _acquisition_range("idle"), _max_weapon_range())
	var desired_velocity := Vector3.ZERO
	var face_direction := Vector3.ZERO
	if target != null:
		var to_target := target.global_position - global_position
		var distance := to_target.length()
		if distance > 0.001:
			face_direction = to_target / distance
		if _can_pursue_from_anchor("idle", roe.pursuit_radius("idle")):
			desired_velocity = _engagement_velocity(target, distance, float(_engagement.get("chase_speed_fraction", 0.0)), face_direction)
		_mark_engaged()
	_apply_motion_and_facing(delta, desired_velocity, face_direction)
	_update_weapons(delta, target)

func _simulation_move(delta: float, order: Dictionary, attack_move: bool) -> void:
	var context := "attack_move" if attack_move else "move"
	var goal := _order_goal(order)
	var target := _acquire_target(context, _acquisition_range(context), _max_weapon_range())
	var desired_velocity := Vector3.ZERO
	var face_direction := Vector3.ZERO
	var max_weapon_range := _max_weapon_range()
	var stop_for_engagement := false

	if target != null:
		var to_target := target.global_position - global_position
		var distance := to_target.length()
		var target_visible := _has_line_of_sight(target.global_position)
		if distance > 0.001:
			face_direction = to_target / distance
		if attack_move:
			if distance <= max_weapon_range and target_visible:
				stop_for_engagement = true
				_mark_engaged()
			elif roe.can_pursue(context) and _can_pursue_from_anchor(context, roe.pursuit_radius(context)) and (target_visible or distance > max_weapon_range):
				desired_velocity = _seek_target_velocity(target, distance, float(_engagement.get("approach_speed_fraction", 0.0)))
				_mark_engaged()
		elif distance <= max_weapon_range and target_visible:
			_mark_engaged()

	if not stop_for_engagement:
		if attack_move and target != null and roe.can_pursue(context) and desired_velocity.length_squared() > 0.0001:
			face_direction = desired_velocity.normalized()
		else:
			desired_velocity = steering.arrive(global_position, goal, max_speed)
			if desired_velocity.length_squared() > 0.0001:
				face_direction = desired_velocity.normalized()

	if _is_order_arrived(order, goal):
		_complete_current_order()
		_apply_motion_and_facing(delta, Vector3.ZERO, Vector3.ZERO)
		_update_weapons(delta, null)
		return
	_apply_motion_and_facing(delta, desired_velocity, face_direction)
	_update_weapons(delta, target)

func _simulation_attack(delta: float, order: Dictionary) -> void:
	var target := _valid_enemy(order.get("target", null))
	if target == null:
		_complete_current_order()
		_apply_motion_and_facing(delta, Vector3.ZERO, Vector3.ZERO)
		_update_weapons(delta, null)
		return
	var to_target := target.global_position - global_position
	var distance := to_target.length()
	var direction := to_target / maxf(distance, 0.001) if distance > 0.0001 else Vector3.FORWARD
	var desired_velocity := Vector3.ZERO
	var max_weapon_range := _max_weapon_range()
	if max_weapon_range <= 0.0:
		var stop_distance := float(_engagement.get("min_retreat_distance", 0.0))
		if distance > stop_distance:
			desired_velocity = direction * max_speed * float(_engagement.get("approach_speed_fraction", 0.0))
	else:
		desired_velocity = _engagement_velocity(target, distance, float(_engagement.get("approach_speed_fraction", 0.0)), direction)
	_mark_engaged()
	_apply_motion_and_facing(delta, desired_velocity, direction)
	_update_weapons(delta, target)

func _simulation_guard(delta: float, order: Dictionary, hold_position: bool) -> void:
	_guard_position = _clamp_point(order.get("position", global_position))
	roe.set_guard_anchor(_guard_position)
	var target := _acquire_target("guard", _acquisition_range("guard"), _max_weapon_range())
	var desired_velocity := Vector3.ZERO
	var face_direction := Vector3.ZERO
	var max_weapon_range := _max_weapon_range()
	if target != null:
		var to_target := target.global_position - global_position
		var distance := to_target.length()
		if distance > 0.001:
			face_direction = to_target / distance
		if not hold_position and roe.can_pursue("guard") and _can_pursue_from_anchor("guard", roe.pursuit_radius("guard")):
			desired_velocity = _engagement_velocity(target, distance, float(_engagement.get("chase_speed_fraction", 0.0)), face_direction)
		if distance <= max_weapon_range or desired_velocity.length_squared() > 0.0001:
			_mark_engaged()
	elif not hold_position:
		var to_anchor := _guard_position - global_position
		if to_anchor.length() > _arrival_radius:
			desired_velocity = steering.arrive(global_position, _guard_position, max_speed * float(_engagement.get("guard_return_speed_fraction", 0.0)))
			if desired_velocity.length_squared() > 0.0001:
				face_direction = desired_velocity.normalized()
	_apply_motion_and_facing(delta, desired_velocity, face_direction)
	_update_weapons(delta, target)

func _engagement_velocity(target: ShipController, distance: float, approach_fraction: float, direction: Vector3) -> Vector3:
	var max_weapon_range := _max_weapon_range()
	if max_weapon_range <= 0.0:
		return direction * max_speed * approach_fraction
	var desired_max := max_weapon_range * float(_engagement.get("standoff_fraction", 0.0))
	var desired_min := max_weapon_range * float(_engagement.get("minimum_range_fraction", 0.0))
	var min_retreat := float(_engagement.get("min_retreat_distance", 0.0))
	if distance > desired_max:
		return direction * max_speed * approach_fraction
	if distance < desired_min and distance > min_retreat:
		return -direction * max_speed * float(_engagement.get("retreat_speed_fraction", 0.0))
	if direction.y == 0.0:
		var tangent := Vector3(-direction.z, 0.0, direction.x) * _orbiting_direction
		return tangent * max_speed * float(_engagement.get("orbit_speed_fraction", 0.0))
	# Horizontal orbit tangent is perpendicular to a 3D radial direction too (no cross product).
	var tangent_3d := Vector3(-direction.z, 0.0, direction.x)
	if tangent_3d.length_squared() > 0.0001:
		tangent_3d = tangent_3d.normalized()
	tangent_3d = tangent_3d * _orbiting_direction
	return tangent_3d * max_speed * float(_engagement.get("orbit_speed_fraction", 0.0))

func _seek_target_velocity(target: ShipController, distance: float, speed_fraction: float) -> Vector3:
	if distance <= 0.0001:
		return Vector3.ZERO
	var direction := (target.global_position - global_position) / distance
	return direction * max_speed * speed_fraction

func _acquire_target(context: String, acquire_range: float, max_weapon_range: float) -> ShipController:
	if roe == null or acquire_range <= 0.0 or not roe.can_auto_acquire(context):
		return null
	if roe.is_retaliate_only():
		var retaliator := _valid_enemy(roe.get_retaliation_target())
		if retaliator == null:
			roe.clear_retaliation()
		return retaliator
	var candidate := _find_threat(acquire_range)
	if context == "move" and candidate != null and max_weapon_range > 0.0 and _distance_to(candidate.global_position) > max_weapon_range:
		return null
	return candidate

func _acquisition_range(context: String) -> float:
	if roe == null:
		return 0.0
	return sensor_range * roe.acquire_range_multiplier(context)

func _find_threat(max_range: float) -> ShipController:
	if max_range <= 0.0:
		return null
	var best: ShipController = null
	var best_score := INF
	var los_penalty := float(_engagement.get("target_scan_los_penalty", 0.0))
	for node in get_tree().get_nodes_in_group("combat_ships"):
		var other := node as ShipController
		if other == null or other == self or not other.alive or other.team == team:
			continue
		var distance := _distance_to(other.global_position)
		if distance > max_range:
			continue
		var score := distance
		if not _has_line_of_sight(other.global_position):
			score += los_penalty
		if score < best_score:
			best_score = score
			best = other
	return best

func _can_pursue_from_anchor(context: String, leash_radius: float) -> bool:
	if not roe.can_pursue(context):
		return false
	if leash_radius <= 0.0:
		return true
	var anchor := _guard_position if context != "attack_move" else _order_goal(order_queue.current())
	return _distance_between(global_position, anchor) < leash_radius

func _apply_motion_and_facing(delta: float, desired_velocity: Vector3, face_direction: Vector3) -> void:
	if max_speed <= 0.0001:
		var drift_position := global_position + velocity * delta
		drift_position.y = drift_position.y if _arena_half_y > 0.0 else 0.0
		var unclamped_drift_y := drift_position.y
		global_position = _clamp_point(drift_position)
		_reset_outward_vertical_velocity(unclamped_drift_y)
		angular_velocity = Vector3.ZERO
		if not _engaged_this_tick:
			roe.mark_engaging(false)
		return
	var neighbors := _collect_neighbors()
	var obstacles := _get_obstacles()
	var formation_active := formation.is_active()
	var formation_anchor := Vector3.ZERO
	var formation_velocity := Vector3.ZERO
	var formation_cohesion := 1.0
	if formation_active:
		formation_anchor = formation.group.anchor
		formation_velocity = formation.group.anchor_velocity
		formation_cohesion = maxf(float(formation.group.template.get("cohesion", 1.0)), 0.0)
	var result := steering.compute_velocity(
		delta,
		global_position,
		velocity,
		desired_velocity,
		max_speed,
		visual_radius,
		neighbors,
		obstacles,
		formation_anchor,
		formation_active,
		formation_velocity,
		formation_cohesion
	)
	velocity = result.get("velocity", Vector3.ZERO)
	var next_position := global_position + velocity * delta
	next_position.y = next_position.y if _arena_half_y > 0.0 else 0.0
	next_position += result.get("overlap_push", Vector3.ZERO)
	next_position = steering.resolve_obstacle_overlap(next_position, visual_radius, obstacles)
	var unclamped_y := next_position.y
	global_position = _clamp_point(next_position)
	_reset_outward_vertical_velocity(unclamped_y)
	if face_direction.length_squared() > 0.0001:
		_turn_towards(face_direction, delta)
	elif velocity.length_squared() > 0.04:
		_turn_towards(velocity.normalized(), delta)
	if not _engaged_this_tick:
		roe.mark_engaging(false)

func _update_weapons(delta: float, target: ShipController) -> void:
	var weapons: Array = stats.get("weapons", [])
	var can_fire := roe != null and roe.can_fire()
	var fire_target: ShipController = target if can_fire else null
	var line_of_sight := fire_target != null and _has_line_of_sight(fire_target.global_position)
	for index in range(mount_components.size()):
		var mount := mount_components[index]
		var spec: Dictionary = weapons[index] if index < weapons.size() else {}
		var local_direction := Vector3.ZERO
		var distance := 0.0
		var los_clear := false
		if fire_target != null:
			var target_world := fire_target.global_position + Vector3.UP * 0.8
			var visual_index := int(spec.get("visual_index", index))
			var origin_local: Vector3 = _mount_local_origins.get(visual_index, Vector3.ZERO)
			var target_local := to_local(target_world)
			local_direction = target_local - origin_local
			distance = (fire_target.global_position - global_position).length()
			los_clear = line_of_sight
		var mount_result := mount.tick(delta, fire_target, local_direction, distance, los_clear, can_fire)
		_update_mount_visual(index, mount)
		if bool(mount_result.get("fire", false)) and fire_target != null:
			var accuracy := float(spec.get("accuracy", 0.0))* _shock_accuracy_multiplier()
			var did_hit := _roll_hit(accuracy)
			var muzzle := _get_mount_muzzle_world(index)
			var bolt_color := PaletteData.resolve(str(spec.get("color", "")), _team_color())
			var damage_type := str(spec.get("damage_type", "energy"))
			var damage_profile := _damage_profile_from_spec(spec)
			if battle != null and battle.has_method("spawn_weapon_bolt"):
				battle.spawn_weapon_bolt(
					muzzle,
					fire_target,
					float(spec.get("damage", 0.0)),
					float(spec.get("projectile_speed", 0.0)),
					bolt_color,
					did_hit,
					damage_type,
					damage_profile,
					self,
					index
				)

func _sync_formation(order: Dictionary) -> void:
	var group = order.get("formation", null)
	if group == null:
		if formation.is_active():
			formation.clear()
		return
	var slot_index := int(order.get("slot_index", -1))
	if formation.group != group or formation.slot_index != slot_index:
		formation.attach(group, slot_index)

func _order_goal(order: Dictionary) -> Vector3:
	if formation.is_active() and order.has("formation"):
		return _clamp_destination(formation.get_slot_target())
	return _clamp_destination(order.get("position", global_position))

func _is_order_arrived(order: Dictionary, goal: Vector3) -> bool:
	if formation.is_active() and order.has("formation") and not formation.group.arrived:
		return false
	return _distance_between(global_position, goal) <= _arrival_radius

func _complete_current_order() -> void:
	var completed := order_queue.current()
	var completed_type := str(completed.get("type", ""))
	if completed_type == OrderQueueComponentScript.TYPE_MOVE or completed_type == OrderQueueComponentScript.TYPE_ATTACK_MOVE:
		_guard_position = Vector3(global_position.x, global_position.y if _arena_half_y > 0.0 else 0.0, global_position.z)
		roe.set_guard_anchor(_guard_position)
	order_queue.complete_current(_simulation_tick)
	_on_order_preempted(false)

func _on_order_preempted(hard_stop: bool) -> void:
	for mount in mount_components:
		mount.reset_tracking("order_changed")
	if hard_stop:
		velocity = Vector3.ZERO
		_guard_position = Vector3(global_position.x, global_position.y if _arena_half_y > 0.0 else 0.0, global_position.z)
		roe.set_guard_anchor(_guard_position)
		formation.clear()

func _mark_engaged() -> void:
	_engaged_this_tick = true
	roe.mark_engaging(true)

func is_engaged_this_tick() -> bool:
	return _engaged_this_tick

func _collect_neighbors() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var neighbor_radius := float(combat_config.get("steering", {}).get("neighbor_radius", 0.0))
	for node in get_tree().get_nodes_in_group("combat_ships"):
		var other := node as ShipController
		if other == null or other == self or not other.alive:
			continue
		if global_position.distance_to(other.global_position) > neighbor_radius:
			continue
		result.append({
			"position": other.global_position,
			"radius": other.visual_radius,
			"velocity": other.velocity,
			"ally": other.team == team,
			"tie_angle": float(other.get_instance_id() % 360) * PI / 180.0
		})
	return result

func _get_obstacles() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if battle == null or not battle.has_method("get_obstacles"):
		return result
	var raw = battle.get_obstacles()
	if raw is Array:
		for item in raw:
			if item is Dictionary:
				result.append(item)
	return result

func _has_line_of_sight(target_position: Vector3) -> bool:
	if battle != null and battle.has_method("has_line_of_sight"):
		return bool(battle.has_line_of_sight(global_position, target_position, self))
	return true

func _roll_hit(accuracy: float) -> bool:
	if battle != null and battle.has_method("roll_hit"):
		return bool(battle.roll_hit(accuracy))
	return randf() <= accuracy

func _damage_profile_for_type(damage_type: String) -> Dictionary:
	var damage_types: Dictionary = combat_config.get("damage_types", {})
	var profile: Dictionary = damage_types.get(damage_type, {})
	return profile.duplicate()

func _damage_profile_from_spec(spec: Dictionary) -> Dictionary:
	return {
		"shield_penetration": float(spec.get("shield_penetration", 0.0)),
		"armor_penetration": float(spec.get("armor_penetration", 0.0)),
		"shield_damage_multiplier": float(spec.get("shield_damage_multiplier", 1.0)),
		"armor_damage_multiplier": float(spec.get("armor_damage_multiplier", 1.0)),
		"weapon_name": str(spec.get("name", spec.get("component_id", ""))),
		"weapon_id": str(spec.get("component_id", ""))
	}

func _refresh_defense_mirror() -> void:
	if defense == null:
		return
	shield_hp = defense.get_total_shield()
	shield_max = defense.get_total_capacity()
	shield_regen = defense.get_total_regen()
	shield_regen_delay = defense.get_max_regen_delay()
	armor_mitigation = defense.armor_mitigation_scalar

func _update_shield_flash(delta: float) -> void:
	if _shield_flash_time > 0.0:
		_shield_flash_time = maxf(0.0, _shield_flash_time - delta)
	if _shield_bubble != null:
		_shield_bubble.visible = defense != null and defense.flash_timer > 0.0

func _turn_towards(direction: Vector3, delta: float) -> void:
	if direction.length_squared() < 0.0001:
		return
	if direction.y == 0.0 and absf(rotation.x) <= 0.000001:
		# Exact legacy planar yaw path (bit-identical, roll stays 0).
		var desired_yaw := atan2(-direction.x, -direction.z)
		var difference := wrapf(desired_yaw - rotation.y, -PI, PI)
		var max_step := deg_to_rad(turn_rate)* _shock_turn_multiplier()* delta
		var previous_yaw := rotation.y
		rotation.y = wrapf(rotation.y + clampf(difference, -max_step, max_step), -PI, PI)
		if delta > 0.000001:
			angular_velocity = Vector3.UP * (wrapf(rotation.y - previous_yaw, -PI, PI) / delta)
		return
	# 3D yaw + pitch toward desired direction, roll = 0. Combined angular step is
	# bounded by the turn rate (stat is deg/s converted to rad/s, unscaled by k).
	var previous_pitch := rotation.x
	var previous_yaw_3d := rotation.y
	var prev_quat := quaternion
	var horizontal := sqrt(direction.x * direction.x + direction.z * direction.z)
	var desired_yaw_3d := atan2(-direction.x, -direction.z)
	var desired_pitch := clampf(atan2(direction.y, horizontal), -PI * 0.5, PI * 0.5)
	var yaw_diff := wrapf(desired_yaw_3d - rotation.y, -PI, PI)
	var pitch_diff := wrapf(desired_pitch - rotation.x, -PI, PI)
	var max_step_3d := deg_to_rad(turn_rate) * _shock_turn_multiplier() * delta
	var error_norm := sqrt(yaw_diff * yaw_diff + pitch_diff * pitch_diff)
	var step_yaw := yaw_diff
	var step_pitch := pitch_diff
	if error_norm > max_step_3d and error_norm > 0.0000001:
		var scale := max_step_3d / error_norm
		step_yaw = yaw_diff * scale
		step_pitch = pitch_diff * scale
	rotation = Vector3(clampf(rotation.x + step_pitch, -PI * 0.5, PI * 0.5), wrapf(rotation.y + step_yaw, -PI, PI), 0.0)
	if delta > 0.000001:
		var delta_quat := quaternion * prev_quat.inverse()
		if delta_quat.w < 0.0:
			delta_quat = -delta_quat
		var angle := delta_quat.get_angle()
		if angle > 0.0000001:
			angular_velocity = delta_quat.get_axis() * (angle / delta)
		else:
			angular_velocity = Vector3.UP * ((rotation.y - previous_yaw_3d) / delta) + Vector3.RIGHT * ((rotation.x - previous_pitch) / delta)

func _valid_enemy(target) -> ShipController:
	if target == null or not is_instance_valid(target):
		return null
	var ship := target as ShipController
	if ship == null or not ship.alive or ship.team == team:
		return null
	return ship

func _flat_distance_to(point: Vector3) -> float:
	return _flat_distance_between(global_position, point)

func _flat_distance_between(first: Vector3, second: Vector3) -> float:
	var offset := second - first
	offset.y = 0.0
	return offset.length()

func _flat(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)

func _max_weapon_range() -> float:
	var result := 0.0
	for spec in stats.get("weapons", []):
		result = maxf(result, float(spec.get("range", 0.0)))
	return result

func _clamp_altitude(value: float) -> float:
	return clampf(value, -_arena_half_y, _arena_half_y) if _arena_half_y > 0.0 else 0.0

func _clamp_point(point: Vector3) -> Vector3:
	# Clamps all three half extents every tick; half_y = 0 keeps exact planar y = +0.0.
	var result := Vector3(clampf(point.x, -_arena_half_x, _arena_half_x), _clamp_altitude(point.y), clampf(point.z, -_arena_half_z, _arena_half_z))
	if steering != null:
		var obstacles := _get_obstacles()
		if not obstacles.is_empty():
			result = steering.resolve_obstacle_overlap(result, visual_radius, obstacles)
			result.x = clampf(result.x, -_arena_half_x, _arena_half_x)
			result.z = clampf(result.z, -_arena_half_z, _arena_half_z)
			result.y = _clamp_altitude(result.y)
	return result

func _reset_outward_vertical_velocity(unclamped_y: float) -> void:
	if _arena_half_y <= 0.0:
		return
	if (unclamped_y > _arena_half_y and velocity.y > 0.0) or (unclamped_y < -_arena_half_y and velocity.y < 0.0):
		velocity.y = 0.0
	elif (global_position.y >= _arena_half_y and velocity.y > 0.0) or (global_position.y <= -_arena_half_y and velocity.y < 0.0):
		velocity.y = 0.0

func _clamp_destination(point: Vector3) -> Vector3:
	var result := _clamp_point(point)
	if steering == null:
		return result
	var obstacles := _get_obstacles()
	if obstacles.is_empty():
		return result
	if _arena_half_y > 0.0:
		return steering.resolve_destination_overlap_bounded(
			result,
			visual_radius,
			obstacles,
			Vector3(_arena_half_x, _arena_half_y, _arena_half_z)
		)
	result = steering.resolve_destination_overlap(result, visual_radius, obstacles)
	result.x = clampf(result.x, -_arena_half_x, _arena_half_x)
	result.z = clampf(result.z, -_arena_half_z, _arena_half_z)
	result.y = _clamp_altitude(result.y)
	return result

func _distance_to(point: Vector3) -> float:
	return (point - global_position).length()

func _distance_between(first: Vector3, second: Vector3) -> float:
	return (second - first).length()

func _get_mount_muzzle_world(mount_index: int) -> Vector3:
	var weapons: Array = stats.get("weapons", [])
	if mount_index < weapons.size():
		var visual_index := int(weapons[mount_index].get("visual_index", mount_index))
		if _mount_pivots.has(visual_index):
			var pivot: Node3D = _mount_pivots[visual_index]
			return pivot.to_global(_mount_muzzle_offsets.get(visual_index, Vector3.ZERO))
	return global_position + Vector3.UP * 0.8

func _update_mount_visual(mount_index: int, mount: MountComponentScript) -> void:
	var weapons: Array = stats.get("weapons", [])
	if mount_index >= weapons.size():
		return
	var visual_index := int(weapons[mount_index].get("visual_index", mount_index))
	if not _mount_pivots.has(visual_index):
		return
	var pivot: Node3D = _mount_pivots[visual_index]
	var base_basis: Basis = _mount_base_bases.get(visual_index, Basis.IDENTITY)
	pivot.basis = base_basis * Basis.from_euler(Vector3(mount.current_pitch, -mount.current_yaw, 0.0))

func take_visual_root_for_wreckage() -> Node3D:
	var root := _ship_visual_root
	_ship_visual_root = null
	_mount_pivots.clear()
	_mount_base_bases.clear()
	_mount_muzzle_offsets.clear()
	_mount_local_origins.clear()
	_mount_base_visuals_by_module.clear()
	_engine_visuals_by_module.clear()
	if root != null and is_instance_valid(root):
		if root.get_parent() == self:
			remove_child(root)
		return root
	return null

func _die() -> void:
	if not alive:
		return
	alive = false
	_telemetry().record_kill(_telemetry_id(), _simulation_time(), PressureSystemScript.get_max_pressure(structural_state))
	if section_detacher != null and section_detacher.has_method("spawn_wreckage"):
		section_detacher.spawn_wreckage(self)
	velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	order_queue.clear()
	formation.clear()
	for mount in mount_components:
		mount.reset_tracking("destroyed")
	if battle != null and battle.has_method("spawn_explosion"):
		battle.spawn_explosion(global_position, _team_color(), visual_radius)
	if _status_anchor != null:
		_status_anchor.queue_free()
		_status_anchor = null
	visible = false
	set_process(false)
	destroyed.emit(self)
	call_deferred("queue_free")

func _team_color() -> Color:
	return ShipVisualBuilderScript.team_color(Catalog.shipbuilding, team)

func get_debug_state() -> Dictionary:
	var mount_states: Array[Dictionary] = []
	for mount in mount_components:
		mount_states.append(mount.get_debug_state())
	return {
		"name": display_name,
		"team": team,
		"position": global_position,
		"velocity": velocity,
		"engaged": _engaged_this_tick,
		"crew_shock_active": crew_shock_active,
		"crew_shock_time_left": crew_shock_time_left,
		"last_external_impulse": last_external_impulse,
		"external_impulse_cause": _external_impulse_cause,
		"mounts": mount_states,
		"defense": defense.arcs if defense != null else [],
		"roe": roe.get_debug_state() if roe != null else {},
		"orders": order_queue.preview() if order_queue != null else [],
		"steering": {
			"desired": steering.last_desired_velocity if steering != null else Vector3.ZERO,
			"velocity": steering.last_velocity if steering != null else Vector3.ZERO,
			"separation": steering.last_separation if steering != null else Vector3.ZERO,
			"cohesion": steering.last_cohesion if steering != null else Vector3.ZERO,
			"alignment": steering.last_alignment if steering != null else Vector3.ZERO,
			"avoidance": steering.last_avoidance if steering != null else Vector3.ZERO
		}
	}

func _build_visuals() -> void:
	var dims: Dictionary = hull.get("dimensions", {})
	var width: float = float(dims.get("width", 0.0))
	var height: float = float(dims.get("height", 0.0))
	var length: float = float(dims.get("length", 0.0))
	visual_radius = maxf(length * 0.52, width * 0.78)
	_bar_vertical_offset = maxf(height * 1.25 + 2.2, 3.0)

	var team_color := _team_color()
	_build_graph_visuals(team_color)

	var ring_radius := maxf(width * 0.92, length * 0.62)
	var torus := TorusMesh.new()
	torus.inner_radius = ring_radius
	torus.outer_radius = ring_radius * 1.08
	torus.rings = 32
	torus.ring_segments = 6
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.albedo_color = PaletteData.color("ship.selection")
	ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_material.no_depth_test = true
	ring_material.render_priority = 1
	_selection_ring = MeshInstance3D.new()
	_selection_ring.mesh = torus
	_selection_ring.material_override = ring_material
	_selection_ring.position = Vector3(0.0, -0.9, 0.0)
	_selection_ring.visible = false
	_selection_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_selection_ring)

	var bubble_mesh := SphereMesh.new()
	bubble_mesh.radius = 1.0
	bubble_mesh.height = 2.0
	bubble_mesh.radial_segments = 24
	bubble_mesh.rings = 12
	var bubble_material := StandardMaterial3D.new()
	bubble_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bubble_material.albedo_color = PaletteData.with_alpha(team_color, 0.085)
	bubble_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bubble_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield_bubble = MeshInstance3D.new()
	_shield_bubble.mesh = bubble_mesh
	_shield_bubble.material_override = bubble_material
	_shield_bubble.scale = Vector3(visual_radius * 0.94, maxf(height * 1.45, visual_radius * 0.44), visual_radius * 0.94)
	_shield_bubble.position = Vector3(0.0, height * 0.15, 0.0)
	_shield_bubble.visible = false
	_shield_bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shield_bubble)

## Renders the ship from its blueprint graph through the same builder the
## shipyard editor uses, so a design looks identical in the editor and in battle.
func _build_graph_visuals(team_color: Color) -> void:
	_mount_pivots.clear()
	_mount_base_bases.clear()
	_mount_muzzle_offsets.clear()
	_mount_local_origins.clear()
	_mount_base_visuals_by_module.clear()
	_engine_visuals_by_module.clear()
	if _ship_visual_root != null and is_instance_valid(_ship_visual_root):
		remove_child(_ship_visual_root)
		_ship_visual_root.queue_free()
	_ship_visual_root = Node3D.new()
	_ship_visual_root.name = "ShipGraphVisuals"
	add_child(_ship_visual_root)
	if design == null:
		return
	var result: Dictionary = ShipVisualBuilderScript.build(_ship_visual_root, {
		"design": design,
		"config": Catalog.shipbuilding,
		"combat_config": combat_config,
		"components": Catalog.components,
		"detail": _visual_detail,
		"team_color": team_color,
		"show_nodes": bool(_visual_config().get("battle_node_joints", true)),
		"show_networks": _debug_visual_mode,
		"module_online": _online_module_map(),
		"link_states": stats.get("link_states", {}),
		"panel_states": structural_state.get("panel_state", {}),
		"metrics": _compiled_geometry()
	})
	_last_visual_result = result
	var module_nodes: Dictionary = result.get("module_nodes", {})
	var weapon_pivots: Dictionary = result.get("weapon_pivots", {})
	for raw_weapon in stats.get("weapons", []):
		if not (raw_weapon is Dictionary):
			continue
		var weapon: Dictionary = raw_weapon
		var module_id := str(weapon.get("module_id", ""))
		var visual_index := int(weapon.get("visual_index", 0))
		var pivot_info: Dictionary = weapon_pivots.get(module_id, {})
		if pivot_info.is_empty():
			continue
		var pivot: Node3D = pivot_info.get("pivot", null)
		if pivot == null or not is_instance_valid(pivot):
			continue
		_mount_pivots[visual_index] = pivot
		_mount_base_bases[visual_index] = pivot_info.get("base_basis", Basis.IDENTITY)
		_mount_muzzle_offsets[visual_index] = pivot_info.get("muzzle_offset", Vector3.ZERO)
		_mount_local_origins[visual_index] = pivot.position
		_mount_base_visuals_by_module[module_id] = pivot_info.get("holder", module_nodes.get(module_id, null))
	for raw_module in stats.get("assigned_modules", []):
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		if str(module.get("category", "")) != "engine":
			continue
		var module_id := str(module.get("module_id", ""))
		if module_nodes.has(module_id):
			_engine_visuals_by_module[module_id] = [module_nodes[module_id]]

func set_debug_visual_mode(enabled: bool) -> void:
	if _debug_visual_mode == enabled:
		return
	_debug_visual_mode = enabled
	_build_graph_visuals(_team_color())

func _online_module_map() -> Dictionary:
	var result: Dictionary = {}
	var states = stats.get("module_states", {})
	if states is Dictionary:
		for raw_id in (states as Dictionary).keys():
			var state = (states as Dictionary).get(raw_id, {})
			if state is Dictionary:
				result[str(raw_id)] = bool((state as Dictionary).get("online", true))
	return result

func _compiled_geometry() -> Dictionary:
	var geometry = compiled.get("geometry", {})
	if geometry is Dictionary and not (geometry as Dictionary).is_empty():
		return geometry
	var fallback = stats.get("geometry", {})
	return fallback if fallback is Dictionary else {}

func _visual_config() -> Dictionary:
	return Catalog.shipbuilding.get("visuals", {})

## Distance-based detail reduction: the battle view uses the exact same
## graph-to-visual builder as the shipyard, only dropping girder profile
## detail and outer panel skins once the RTS camera pulls far away.
func _update_visual_detail() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	var detail_config: Dictionary = _visual_config().get("detail", {})
	var full_distance := float(detail_config.get("full_distance", 55.0))
	var reduced_distance := maxf(float(detail_config.get("reduced_distance", full_distance + 30.0)), full_distance)
	var distance := camera.global_position.distance_to(global_position)
	var next_detail := _visual_detail
	if _visual_detail == ShipVisualBuilderScript.DETAIL_FULL and distance > reduced_distance:
		next_detail = ShipVisualBuilderScript.DETAIL_REDUCED
	elif _visual_detail == ShipVisualBuilderScript.DETAIL_REDUCED and distance < full_distance:
		next_detail = ShipVisualBuilderScript.DETAIL_FULL
	if next_detail == _visual_detail:
		return
	_visual_detail = next_detail
	_build_graph_visuals(_team_color())

func get_visual_result() -> Dictionary:
	return _last_visual_result
func _build_status_bar() -> void:
	_status_anchor = Node3D.new()
	_status_anchor.top_level = true
	add_child(_status_anchor)
	_update_status_anchor()

	var background_mesh := QuadMesh.new()
	background_mesh.size = Vector2(STATUS_BAR_WIDTH + 0.18, 0.54)
	var background := MeshInstance3D.new()
	background.mesh = background_mesh
	background.material_override = _make_billboard_material(UiKit.token("ui.overlay"), 2)
	background.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_anchor.add_child(background)

	var shield_mesh := QuadMesh.new()
	shield_mesh.size = Vector2(STATUS_BAR_WIDTH, STATUS_BAR_HEIGHT)
	_shield_fill_material = _make_billboard_material(PaletteData.color("fx.shield"), 3)
	_shield_fill = MeshInstance3D.new()
	_shield_fill.mesh = shield_mesh
	_shield_fill.material_override = _shield_fill_material
	_shield_fill.position = Vector3(0.0, 0.115, 0.01)
	_shield_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_anchor.add_child(_shield_fill)

	var hull_mesh := QuadMesh.new()
	hull_mesh.size = Vector2(STATUS_BAR_WIDTH, STATUS_BAR_HEIGHT)
	_hull_fill_material = _make_billboard_material(PaletteData.color("fx.hull"), 4)
	_hull_fill = MeshInstance3D.new()
	_hull_fill.mesh = hull_mesh
	_hull_fill.material_override = _hull_fill_material
	_hull_fill.position = Vector3(0.0, -0.115, 0.01)
	_hull_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_anchor.add_child(_hull_fill)

func _make_billboard_material(p_color: Color, p_priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = p_color
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.no_depth_test = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.render_priority = p_priority
	return material

func _update_status_anchor() -> void:
	if _status_anchor != null:
		_status_anchor.global_position = global_position + Vector3.UP * _bar_vertical_offset

func _update_status_bar() -> void:
	if _shield_fill == null or _hull_fill == null:
		return
	var half_width := STATUS_BAR_WIDTH * 0.5
	var shield_ratio := 0.0
	if shield_max > 0.0:
		shield_ratio = clampf(shield_hp / shield_max, 0.0, 1.0)
	_shield_fill.visible = shield_ratio > 0.005
	_shield_fill.scale.x = maxf(shield_ratio, 0.001)
	_shield_fill.position.x = -half_width + half_width * shield_ratio

	var hull_ratio := 0.0
	if hull_max > 0.0:
		hull_ratio = clampf(hull_hp / hull_max, 0.0, 1.0)
	_hull_fill.visible = hull_ratio > 0.005
	_hull_fill.scale.x = maxf(hull_ratio, 0.001)
	_hull_fill.position.x = -half_width + half_width * hull_ratio
	if hull_ratio > 0.55:
		_hull_fill_material.albedo_color = PaletteData.color("fx.hull")
	elif hull_ratio > 0.28:
		_hull_fill_material.albedo_color = PaletteData.color("fx.hull.warn")
	else:
		_hull_fill_material.albedo_color = PaletteData.color("fx.hull.crit")

func _add_box(parent: Node3D, box_size: Vector3, position_on_ship: Vector3, material: Material, rotation_y: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position_on_ship
	instance.rotation.y = rotation_y
	parent.add_child(instance)
	return instance
