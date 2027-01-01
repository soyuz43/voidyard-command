extends SceneTree

const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const DefenseComponentScript = preload("res://scripts/combat/components/defense_component.gd")
const ROEComponentScript = preload("res://scripts/combat/components/roe_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const SteeringComponentScript = preload("res://scripts/combat/components/steering_component.gd")
const Battle3DSmokeChecks = preload("res://tests/battle3d_smoke_checks.gd")
const FormationGroupScript = preload("res://scripts/combat/components/formation_group.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const ConnectivityCheckerScript = preload("res://scripts/shipbuilding/connectivity_checker.gd")
const PanelSystemScript = preload("res://scripts/shipbuilding/panel_system.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const LoadSolverScript = preload("res://scripts/shipbuilding/load_solver.gd")
const BlueprintSerializerScript = preload("res://scripts/shipbuilding/blueprint_serializer.gd")
const StructuralCombatScript = preload("res://scripts/combat/structural_combat.gd")
const StructuralGeometryScript = preload("res://scripts/combat/structural_geometry.gd")
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")
const PressureSystemScript = preload("res://scripts/combat/pressure_system.gd")
const FuelSystemScript = preload("res://scripts/combat/fuel_system.gd")
const DamageControlSystemScript = preload("res://scripts/combat/damage_control_system.gd")
const FuelBranchGraphScript = preload("res://scripts/combat/fuel_branch_graph.gd")
const FuelRouteTopologyScript = preload("res://scripts/shipbuilding/fuel_route_topology.gd")
const DamageControlFixtureScript = preload("res://tests/damage_control_fixture.gd")
const CombatTelemetryScript = preload("res://scripts/combat/combat_telemetry.gd")
const DebrisMathScript = preload("res://scripts/combat/debris_math.gd")
const ShipVisualBuilderScript = preload("res://scripts/shipbuilding/ship_visual_builder.gd")
const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")
const ShipyardCameraScript = preload("res://scripts/shipbuilding/shipyard_camera.gd")
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const PartDefinitionScript = preload("res://scripts/shipbuilding/part_definition.gd")
const PlacementRuleEngineScript = preload("res://scripts/shipbuilding/placement_rule_engine.gd")
const BlueprintCompilerScript = preload("res://scripts/shipbuilding/blueprint_compiler.gd")
const BlueprintCommandStackScript = preload("res://scripts/shipbuilding/blueprint_command_stack.gd")
const BlueprintDocumentScript = preload("res://scripts/shipbuilding/blueprint_document.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const InteriorAuditScript = preload("res://scripts/shipbuilding/interior_audit.gd")
const LayoutTradeoffScript = preload("res://scripts/shipbuilding/layout_tradeoff.gd")
const InteriorWorkOrdersScript = preload("res://scripts/shipbuilding/interior_work_orders.gd")
const LinkChangePreviewScript = preload("res://scripts/shipbuilding/link_change_preview.gd")
const ChangePreviewScript = preload("res://scripts/shipbuilding/change_preview.gd")
const HullTemplateGeneratorScript = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const ShipyardBindingsScript = preload("res://scripts/shipbuilding/binding_table.gd")
const CutawayStateScript = preload("res://scripts/shipbuilding/cutaway_state.gd")
const WorkspaceStateScript = preload("res://scripts/shipbuilding/workspace_state.gd")
const BulkReroutePreviewScript = preload("res://scripts/shipbuilding/bulk_reroute_preview.gd")

class DummyFormationMember:
	extends RefCounted
	var max_speed: float = 20.0
	var alive: bool = true
	var engaged: bool = false
	var hull: Dictionary = {}

	func is_engaged_this_tick() -> bool:
		return engaged

var _checks: int = 0
var _failures: Array[String] = []

func _initialize() -> void:
	var hull_doc = _load_json("res://data/hulls.json")
	var component_doc = _load_json("res://data/components.json")
	var combat_doc = _load_json("res://data/combat.json")
	var shipbuilding_doc = _load_json("res://data/shipbuilding.json")
	if typeof(hull_doc) != TYPE_DICTIONARY or typeof(component_doc) != TYPE_DICTIONARY or typeof(combat_doc) != TYPE_DICTIONARY or typeof(shipbuilding_doc) != TYPE_DICTIONARY:
		_failures.append("Could not parse catalog JSON files.")
		_finish()
		return

	var hulls: Array = hull_doc.get("hulls", [])
	var shipbuilding: Dictionary = shipbuilding_doc
	var components: Dictionary = {}
	for raw_component in component_doc.get("components", []):
		var component: Dictionary = raw_component
		components[str(component.get("id", ""))] = component

	_check(hulls.size() == 5, "Catalog contains five hulls.")
	_check(components.size() == 35, "Catalog contains thirty-five modules.")

	for raw_hull in hulls:
		var hull: Dictionary = raw_hull
		var hull_id := str(hull.get("id", ""))
		_check(not hull.is_empty(), "Hull record is present.")
		_check(not ShipCalculatorScript.slot_keys_for_hull(hull).is_empty(), "%s exposes module slots." % hull_id)
		var design = ShipDesignScript.new()
		design.design_id = hull_id
		design.name = str(hull.get("default_name", hull_id))
		design.hull_id = hull_id
		design.assignments = hull.get("default_loadout", {}).duplicate(true)
		var stats: Dictionary = ShipCalculatorScript.calculate(hull, design.assignments, components)
		var validation: Dictionary = ShipCalculatorScript.validate(hull, stats)
		_check(bool(validation.get("valid", false)), "%s stock blueprint passes validation." % hull_id)
		if not validation.get("errors", []).is_empty():
			print("  validity errors for %s: %s" % [hull_id, str(validation["errors"])])
		_check(float(stats.get("power_balance", -1.0)) >= 0.0, "%s stock blueprint has non-negative power." % hull_id)
		_check(int(stats.get("engine_count", 0)) >= 2, "%s stock blueprint has at least two engines." % hull_id)
		_check(int(stats.get("weapon_count", 0)) >= 2, "%s stock blueprint has at least two weapons." % hull_id)
		_check(float(stats.get("max_speed", 0.0)) > 5.0, "%s stock blueprint moves faster than 5 u/s." % hull_id)
		_check(float(stats.get("cost", 0.0)) > float(hull.get("base_cost", 0.0)), "%s stock blueprint cost includes modules." % hull_id)
		_check(int(stats.get("slots_empty", -1)) == 0, "%s stock blueprint fills every slot." % hull_id)
		var restored = ShipDesignScript.from_dict(design.to_dict())
		_check(restored.hull_id == design.hull_id, "%s design round-trips hull id." % hull_id)
		_check(restored.assignments == design.assignments, "%s design round-trips assignments." % hull_id)

	var kestrel: Dictionary = hulls[0]
	var stock_stats: Dictionary = ShipCalculatorScript.calculate(kestrel, kestrel.get("default_loadout", {}), components)
	_check(int(stock_stats.get("slots_filled", 0)) == 8, "Kestrel fills eight slots.")
	_check(absf(float(stock_stats.get("power_balance", 0.0)) - 13.0) < 0.01, "Kestrel stock power margin is 13.")
	_check(absf(float(stock_stats.get("shield_capacity", 0.0)) - 190.0) < 0.01, "Kestrel stock shield capacity is 190.")
	_check(absf(float(stock_stats.get("average_accuracy", 0.0)) - 0.98) < 0.001, "Kestrel stock hit chance includes Targeting Uplink.")
	_check(absf(float(stock_stats.get("mass", 0.0)) - 246.0) < 0.01, "Kestrel stock mass totals 246 tonnes.")

	var no_engine: Dictionary = kestrel.get("default_loadout", {}).duplicate(true)
	no_engine.erase("engine_0")
	no_engine.erase("engine_1")
	var no_engine_stats: Dictionary = ShipCalculatorScript.calculate(kestrel, no_engine, components)
	var no_engine_validation: Dictionary = ShipCalculatorScript.validate(kestrel, no_engine_stats)
	_check(not bool(no_engine_validation.get("valid", true)), "Blueprint without engines is invalid.")

	var overloaded: Dictionary = {
		"reactor_0": "fission_core",
		"engine_0": "warp_drive",
		"engine_1": "warp_drive",
		"shield_0": "aegis_array",
		"weapon_0": "rail_cannon",
		"weapon_1": "rail_cannon",
		"armor_0": "ceramic_plating",
		"utility_0": "sensor_array"
	}
	var overloaded_stats: Dictionary = ShipCalculatorScript.calculate(kestrel, overloaded, components)
	var overloaded_validation: Dictionary = ShipCalculatorScript.validate(kestrel, overloaded_stats)
	_check(float(overloaded_stats.get("power_balance", 0.0)) < 0.0, "Overloaded blueprint reports a negative power balance.")
	_check(not bool(overloaded_validation.get("valid", true)), "Overloaded blueprint is invalid.")
	_check(float(overloaded_stats.get("max_weapon_range", 0.0)) > 125.0, "Sensor Array applies its range bonus.")

	var wrong_category: Dictionary = {
		"reactor_0": "pulse_laser",
		"engine_0": "ion_drive"
	}
	var wrong_stats: Dictionary = ShipCalculatorScript.calculate(kestrel, wrong_category, components)
	_check(int(wrong_stats.get("category_counts", {}).get("reactor", -1)) == 0, "A weapon in a reactor slot is ignored.")
	_check(wrong_stats.get("unfilled_slots", []).has("reactor_0"), "Mismatched modules leave their slot unfilled.")

	var combat: Dictionary = combat_doc
	_check(int(combat.get("simulation", {}).get("tick_rate", 0)) == 60, "Combat simulation defines a 60 Hz fixed tick.")
	_check(combat.get("mount_classes", {}).has("fixed_forward") and combat.get("mount_classes", {}).has("turret"), "Combat data defines fixed-forward and turreted mount classes.")
	_check(combat.get("defense", {}).get("arcs", []).size() == 4, "Combat data defines four directional defense arcs.")
	_check(combat.get("roe", {}).get("states", {}).size() == 5, "Combat data defines five ROE stances.")
	_check(combat.get("formations", {}).get("templates", {}).size() >= 3, "Combat data defines multiple formation templates.")

	var kestrel_combat_stats: Dictionary = ShipCalculatorScript.calculate(kestrel, kestrel.get("default_loadout", {}), components, combat)
	var bastion: Dictionary = hulls[1]
	var bastion_combat_stats: Dictionary = ShipCalculatorScript.calculate(bastion, bastion.get("default_loadout", {}), components, combat)
	var leviathan: Dictionary = hulls[2]
	var leviathan_combat_stats: Dictionary = ShipCalculatorScript.calculate(leviathan, leviathan.get("default_loadout", {}), components, combat)
	_check(float(kestrel_combat_stats.get("weapon_effective_dps", 0.0)) > 0.0, "Calculator derives effective weapon DPS.")
	_check(float(kestrel_combat_stats.get("average_traversal_deg_per_sec", 0.0)) > 0.0, "Calculator derives mount traversal rate.")
	_check(int(leviathan_combat_stats.get("fixed_mount_count", 0)) == 2, "Leviathan stock loadout reports two fixed-forward mounts.")
	_check(int(leviathan_combat_stats.get("turret_mount_count", 0)) == 4, "Leviathan stock loadout reports four turret mounts.")
	var defense_facings: Array = bastion_combat_stats.get("defense_facings", [])
	_check(defense_facings.size() == 4, "Calculator emits four defense facings.")
	var facing_shield_sum := 0.0
	for facing in defense_facings:
		facing_shield_sum += float(facing.get("shield_max", 0.0))
	_check(absf(facing_shield_sum - float(bastion_combat_stats.get("shield_capacity", 0.0))) < 0.01, "Directional shield capacities sum to total shield capacity.")
	var fore_mitigation := float(defense_facings[0].get("armor_mitigation", 0.0))
	var aft_mitigation := float(defense_facings[2].get("armor_mitigation", 0.0))
	_check(fore_mitigation > aft_mitigation, "Fore armor facing has stronger mitigation than aft facing.")

	var rail_spec: Dictionary = {}
	var pulse_spec: Dictionary = {}
	for weapon in leviathan_combat_stats.get("weapons", []):
		if str(weapon.get("mount_class", "")) == "fixed_forward":
			rail_spec = weapon
			break
	for weapon in kestrel_combat_stats.get("weapons", []):
		if str(weapon.get("component_id", "")) == "pulse_laser":
			pulse_spec = weapon
			break
	_check(not rail_spec.is_empty() and not pulse_spec.is_empty(), "Calculator emits fixed and turreted weapon mount specs.")
	var fire_control: Dictionary = combat.get("fire_control", {})
	var fixed_mount = MountComponentScript.new()
	fixed_mount.setup(rail_spec, fire_control)
	_check(fixed_mount.is_direction_in_arc(Vector3(0.0, 0.0, -1.0)), "Fixed-forward mount accepts its forward arc.")
	_check(not fixed_mount.is_direction_in_arc(Vector3(1.0, 0.0, 0.0)), "Fixed-forward mount rejects a broadside target.")

	var turret_mount = MountComponentScript.new()
	turret_mount.setup(pulse_spec, fire_control)
	_check(turret_mount.is_direction_in_arc(Vector3(1.0, 0.0, 0.0)), "Turret mount accepts a broadside target within gimbal.")
	_check(not turret_mount.is_direction_in_arc(Vector3(0.0, 0.0, 1.0)), "Turret mount rejects a target directly behind its arc.")
	var range_result: Dictionary = turret_mount.tick(1.0 / 60.0, self, Vector3(0.0, 0.0, -1.0), float(pulse_spec.get("range", 0.0)) + 50.0, true, true)
	_check(str(range_result.get("state", "")) == MountComponentScript.STATE_IDLE and str(range_result.get("gate", "")) == "range", "Mount rejects targets beyond weapon range.")
	var los_result: Dictionary = turret_mount.tick(1.0 / 60.0, self, Vector3(0.0, 0.0, -1.0), 20.0, false, true)
	_check(str(los_result.get("state", "")) == MountComponentScript.STATE_IDLE and str(los_result.get("gate", "")) == "los", "Mount rejects targets without line of sight.")

	var fsm_mount = MountComponentScript.new()
	fsm_mount.setup(pulse_spec, fire_control)
	var first_tick: Dictionary = fsm_mount.tick(1.0 / 60.0, self, Vector3(1.0, 0.0, 0.0), 35.0, true, true)
	_check(str(first_tick.get("state", "")) == MountComponentScript.STATE_ACQUIRING, "Mount enters Acquiring before tracking.")
	_check(float(first_tick.get("yaw_deg", 0.0)) > 0.0 and float(first_tick.get("yaw_deg", 0.0)) < 10.0, "Mount traversal advances gradually instead of snapping.")
	var seen_states := {str(first_tick.get("state", "")): true}
	var observed_firing := false
	for tick_index in range(120):
		var result: Dictionary = fsm_mount.tick(1.0 / 60.0, self, Vector3(1.0, 0.0, 0.0), 35.0, true, true)
		seen_states[str(result.get("state", ""))] = true
		if bool(result.get("fire", false)):
			observed_firing = true
	_check(seen_states.has(MountComponentScript.STATE_TRACKING), "Fire control reaches Tracking.")
	_check(seen_states.has(MountComponentScript.STATE_FIRING) and observed_firing, "Fire control reaches Firing and emits a shot.")
	_check(seen_states.has(MountComponentScript.STATE_COOLDOWN), "Fire control enters Cooldown after firing.")
	_check(seen_states.has(MountComponentScript.STATE_ACQUIRING), "Fire control passes through Acquiring.")

	var arc_blocked_mount = MountComponentScript.new()
	arc_blocked_mount.setup(rail_spec, fire_control)
	for tick_index in range(90):
		arc_blocked_mount.tick(1.0 / 60.0, self, Vector3(1.0, 0.0, 0.0), 20.0, true, true)
	_check(arc_blocked_mount.total_shots == 0 and arc_blocked_mount.state == MountComponentScript.STATE_IDLE, "Arc-blocked fixed mount never fires.")
	_check(absf(rad_to_deg(arc_blocked_mount.current_yaw) - float(rail_spec.get("yaw_limit_deg", 0.0))) < 0.25, "Arc-blocked mount stops traversal at its gimbal limit.")

	var defense = DefenseComponentScript.new()
	defense.setup(bastion_combat_stats, combat)
	_check(defense.arc_id_for_impact(Vector3(0.0, 0.0, 1.0), Basis.IDENTITY) == "fore", "Forward-facing impact resolves to the fore arc.")
	_check(defense.arc_id_for_impact(Vector3(-1.0, 0.0, 0.0), Basis.IDENTITY) == "starboard", "Right-side impact resolves to starboard.")
	_check(defense.arc_id_for_impact(Vector3(1.0, 0.0, 0.0), Basis.IDENTITY) == "port", "Left-side impact resolves to port.")
	_check(defense.arc_id_for_impact(Vector3(0.0, 0.0, -1.0), Basis.IDENTITY) == "aft", "Rear impact resolves to aft.")
	var kinetic_profile: Dictionary = combat.get("damage_types", {}).get("kinetic", {})
	defense.set_arc_shield("fore", 30.0)
	defense.set_arc_shield("starboard", 30.0)
	var shield_hit: Dictionary = defense.resolve_hit(20.0, Vector3(0.0, 0.0, 1.0), Basis.IDENTITY, kinetic_profile)
	_check(str(shield_hit.get("shield_arc", "")) == "fore" and float(shield_hit.get("shield_absorbed", 0.0)) > 0.0, "Shield damage drains the matching directional arc.")
	var fore_before_regen := float(defense.get_arc("fore").get("shield_hp", 0.0))
	defense.tick(1.0)
	_check(absf(float(defense.get_arc("fore").get("shield_hp", 0.0)) - fore_before_regen) < 0.001, "Hit shield arc waits through its regen delay.")
	_check(float(defense.get_arc("starboard").get("shield_hp", 0.0)) > 30.0, "Unhit shield arc regenerates independently.")

	var fore_defense = DefenseComponentScript.new()
	fore_defense.setup(bastion_combat_stats, combat)
	fore_defense.clear_shields()
	var flank_defense = DefenseComponentScript.new()
	flank_defense.setup(bastion_combat_stats, combat)
	flank_defense.clear_shields()
	var fore_result: Dictionary = fore_defense.resolve_hit(60.0, Vector3(0.0, 0.0, 1.0), Basis.IDENTITY, kinetic_profile)
	var flank_result: Dictionary = flank_defense.resolve_hit(60.0, Vector3(1.0, 0.0, 0.0), Basis.IDENTITY, kinetic_profile)
	_check(float(flank_result.get("hull_damage", 0.0)) > float(fore_result.get("hull_damage", 0.0)), "Flank armor facing takes more hull damage than fore armor.")
	var penetration_profile: Dictionary = kinetic_profile.duplicate(true)
	penetration_profile["shield_penetration"] = 0.5
	penetration_profile["armor_penetration"] = 0.0
	var normal_defense = DefenseComponentScript.new()
	normal_defense.setup(bastion_combat_stats, combat)
	var penetration_defense = DefenseComponentScript.new()
	penetration_defense.setup(bastion_combat_stats, combat)
	var normal_result: Dictionary = normal_defense.resolve_hit(100.0, Vector3(0.0, 0.0, 1.0), Basis.IDENTITY, kinetic_profile)
	var penetration_result: Dictionary = penetration_defense.resolve_hit(100.0, Vector3(0.0, 0.0, 1.0), Basis.IDENTITY, penetration_profile)
	_check(float(penetration_result.get("shield_absorbed", 0.0)) < float(normal_result.get("shield_absorbed", 0.0)), "Shield penetration bypasses part of the directional shield.")
	_check(float(penetration_result.get("hull_damage", 0.0)) > float(normal_result.get("hull_damage", 0.0)), "Shield penetration increases hull damage.")
	_check(absf(float(fore_result.get("deflection_multiplier", 0.0)) - 1.0) > 0.001, "Deflection hook modifies low-damage armor impacts.")

	var roe = ROEComponentScript.new()
	roe.setup(combat.get("roe", {}))
	_check(roe.stance == "aggressive" and roe.can_fire() and roe.can_auto_acquire("idle"), "Aggressive ROE acquires and fires automatically.")
	_check(absf(roe.acquire_range_multiplier("attack_move") - 1.25) < 0.001, "Aggressive attack-move uses the extended acquisition radius.")
	roe.set_stance("defensive")
	_check(roe.can_auto_acquire("guard") and not roe.can_pursue("attack_move"), "Defensive ROE guards without pursuing during attack-move.")
	roe.set_stance("stand_ground")
	_check(roe.can_auto_acquire("idle") and not roe.can_pursue("idle"), "Stand Ground fires but never pursues.")
	roe.set_stance("hold_fire")
	_check(not roe.can_fire() and roe.acquire_range_multiplier("attack_move") == 0.0, "Hold Fire disables acquisition and weapon release.")
	roe.set_stance("return_fire")
	_check(not roe.can_auto_acquire("idle"), "Return Fire waits for damage before acquiring a target.")
	roe.on_damaged(self)
	_check(roe.can_auto_acquire("idle") and roe.get_retaliation_target() == self, "Return Fire activates after taking damage.")
	roe.clear_retaliation()
	_check(not roe.can_auto_acquire("idle"), "Return Fire clears its trigger when retaliation ends.")
	_check(not roe.set_stance("invalid_stance") and roe.stance == "return_fire", "Invalid ROE transitions are rejected.")

	var queue = OrderQueueComponentScript.new()
	queue.issue(OrderQueueComponentScript.TYPE_MOVE, {"position": Vector3(1.0, 0.0, 0.0)}, false, 0)
	queue.issue(OrderQueueComponentScript.TYPE_MOVE, {"position": Vector3(2.0, 0.0, 0.0)}, true, 0)
	_check(queue.size() == 2 and queue.preempt_count == 0, "Shift-queued orders append without preempting.")
	_check(queue.preview()[0].get("status", "") == "active" and queue.preview()[1].get("status", "") == "queued", "Queue preview marks active and queued orders.")
	_check(queue.waypoints().size() == 2, "Queue exposes waypoint markers.")
	queue.issue(OrderQueueComponentScript.TYPE_ATTACK, {"target": self}, false, 1)
	_check(queue.size() == 1 and queue.preempt_count == 1 and queue.current_type() == OrderQueueComponentScript.TYPE_ATTACK, "New direct orders preempt the active order and clear the queue.")
	_check(str(queue.last_preempted_order.get("type", "")) == OrderQueueComponentScript.TYPE_MOVE, "Queue records the preempted order.")
	queue.issue(OrderQueueComponentScript.TYPE_ATTACK_MOVE, {"position": Vector3(5.0, 0.0, 0.0)}, true, 2)
	queue.cancel_last()
	_check(queue.size() == 1, "Cancel removes the last queued order without clearing the active order.")
	queue.issue(OrderQueueComponentScript.TYPE_MOVE, {"position": Vector3(6.0, 0.0, 0.0)}, true, 3)
	queue.issue(OrderQueueComponentScript.TYPE_STOP, {}, false, 4)
	_check(queue.is_empty() and queue.last_instant_order == OrderQueueComponentScript.TYPE_STOP, "Stop cancels the full queue immediately.")

	var line_template: Dictionary = combat.get("formations", {}).get("templates", {}).get("line", {})
	var line_offsets: Array = FormationGroupScript.compute_slot_offsets(4, line_template, Vector3.FORWARD)
	_check(line_offsets.size() == 4, "Line formation generates one slot per member.")
	_check(FormationGroupScript.minimum_spacing(line_offsets) >= float(line_template.get("spacing", 0.0)) - 0.001, "Formation slots preserve template spacing.")
	var rotated_offsets: Array = FormationGroupScript.compute_slot_offsets(2, line_template, Vector3.RIGHT)
	_check(absf(rotated_offsets[0].x - rotated_offsets[1].x) < 0.001 and absf(rotated_offsets[0].z - rotated_offsets[1].z) >= float(line_template.get("spacing", 0.0)) - 0.001, "Formation slots rotate with the movement heading.")
	var first_member = DummyFormationMember.new()
	var second_member = DummyFormationMember.new()
	var group = FormationGroupScript.new()
	group.setup(1, [first_member, second_member], Vector3.ZERO, Vector3(0.0, 0.0, -20.0), Vector3.FORWARD, "line", line_template, FormationGroupScript.MODE_MOVE, combat.get("simulation", {}), combat.get("steering", {}))
	var initial_slot_distance: float = group.slot_target(0).distance_to(group.slot_target(1))
	group.tick(0.5)
	_check(group.anchor.z < -1.0 and not group.arrived, "Formation anchor advances toward its destination.")
	_check(absf(group.slot_target(0).distance_to(group.slot_target(1)) - initial_slot_distance) < 0.001, "Formation slot spacing holds while moving.")
	group.tick(3.0)
	_check(group.arrived and group.anchor.distance_to(group.destination) < 0.001, "Formation anchor arrives at its destination.")
	group.mode = FormationGroupScript.MODE_ATTACK_MOVE
	first_member.engaged = true
	_check(group.should_hold_for_engagement(), "Attack-move formation holds while a member is engaged.")

	var formations_config: Dictionary = combat.get("formations", {})
	var clearance := float(formations_config.get("footprint_clearance", 0.0))
	var large_first = DummyFormationMember.new()
	var large_second = DummyFormationMember.new()
	large_first.hull = {"dimensions": {"width": 8.8, "length": 17.8}}
	large_second.hull = {"dimensions": {"width": 8.8, "length": 17.8}}
	var fitted_large: Dictionary = FormationGroupScript._fit_template_to_members(line_template, [large_first, large_second], formations_config)
	_check(float(fitted_large.get("spacing", 0.0)) >= 8.8 + clearance - 0.001, "Formation columns expand to clear the largest member hull width.")
	_check(float(fitted_large.get("row_spacing", 0.0)) >= 17.8 + clearance - 0.001, "Formation rows expand to clear the largest member hull length.")
	var small_first = DummyFormationMember.new()
	var small_second = DummyFormationMember.new()
	small_first.hull = {"dimensions": {"width": 3.0, "length": 6.2}}
	small_second.hull = {"dimensions": {"width": 3.0, "length": 6.2}}
	var fitted_small: Dictionary = FormationGroupScript._fit_template_to_members(line_template, [small_first, small_second], formations_config)
	_check(
		absf(float(fitted_small.get("spacing", 0.0)) - float(line_template.get("spacing", 0.0))) < 0.001
		and absf(float(fitted_small.get("row_spacing", 0.0)) - float(line_template.get("row_spacing", 0.0))) < 0.001,
		"Small hulls keep the template's authored spacing."
	)

	var steering = SteeringComponentScript.new()
	steering.setup(combat.get("steering", {}))
	_check(steering.seek(Vector3.ZERO, Vector3(10.0, 0.0, 0.0), 20.0).distance_to(Vector3(20.0, 0.0, 0.0)) < 0.001, "Seek steering points at full speed toward its target.")
	_check(steering.arrive(Vector3.ZERO, Vector3(0.5, 0.0, 0.0), 20.0).length() < 0.001, "Arrive steering stops inside the arrival radius.")
	var slowing_velocity: Vector3 = steering.arrive(Vector3.ZERO, Vector3(4.0, 0.0, 0.0), 20.0)
	_check(slowing_velocity.length() > 0.0 and slowing_velocity.length() < 20.0, "Arrive steering slows down near the target.")
	var separation_vec: Vector3 = steering.separation(Vector3.ZERO, 3.0, [{"position": Vector3(3.0, 0.0, 0.0), "radius": 3.0}])
	_check(separation_vec.x < 0.0, "Separation steering pushes away from a nearby unit.")
	var cohesion_vec: Vector3 = steering.cohesion(Vector3.ZERO, [{"position": Vector3(10.0, 0.0, 0.0), "ally": true}])
	_check(cohesion_vec.x > 0.0, "Cohesion steering pulls toward allies.")
	var alignment_vec: Vector3 = steering.alignment(Vector3.ZERO, [{"velocity": Vector3(5.0, 0.0, 0.0), "ally": true}])
	_check(alignment_vec.x > 0.0, "Alignment steering matches ally velocity.")
	var avoidance_vec: Vector3 = steering.obstacle_avoidance(Vector3.ZERO, Vector3(0.0, 0.0, -20.0), [{"position": Vector3(0.0, 0.0, -10.0), "radius": 4.0}])
	_check(avoidance_vec.length() > 0.1 and absf(avoidance_vec.x) > 0.1, "Obstacle avoidance steers around a blocking body.")
	var steering_result: Dictionary = steering.compute_velocity(1.0 / 60.0, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 20.0, 3.0, [{"position": Vector3(1.0, 0.0, 0.0), "radius": 3.0, "ally": true}], [])
	_check((steering_result.get("overlap_push", Vector3.ZERO) as Vector3).x < 0.0, "Unit-unit overlap produces a separation correction.")
	var low_cohesion_result: Dictionary = steering.compute_velocity(1.0 / 60.0, Vector3.ZERO, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), 20.0, 3.0, [], [], Vector3(0.0, 0.0, -10.0), true, Vector3.ZERO, 0.0)
	var high_cohesion_result: Dictionary = steering.compute_velocity(1.0 / 60.0, Vector3.ZERO, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), 20.0, 3.0, [], [], Vector3(0.0, 0.0, -10.0), true, Vector3.ZERO, 1.0)
	_check((high_cohesion_result.get("target_velocity", Vector3.ZERO) as Vector3).z < (low_cohesion_result.get("target_velocity", Vector3.ZERO) as Vector3).z, "Formation cohesion scale weights the pull toward the formation anchor.")
	var corrected_position: Vector3 = steering.resolve_obstacle_overlap(Vector3(0.0, 0.0, -10.0), 3.0, [{"position": Vector3(0.0, 0.0, -10.0), "radius": 4.0}])
	_check(corrected_position.distance_to(Vector3(0.0, 0.0, -10.0)) > 4.0, "Hard obstacle resolution pushes ships outside the obstacle radius.")

	_run_graph_checks(hulls, components, combat, shipbuilding)
	_run_visual_and_tuning_checks(hulls, components, combat, shipbuilding)
	_run_palette_and_dry_dock_checks(shipbuilding, components, combat)
	_run_shipbuilding_foundation_checks(hulls, components, combat, shipbuilding)
	_run_exposure_and_stock_checks(hulls, components, shipbuilding)
	_run_resource_network_checks(hulls, components, combat, shipbuilding)
	_run_live_systems_checks(hulls, components, combat, shipbuilding)
	_run_pressure_checks(hulls, components, combat, shipbuilding)
	_run_module_fuel_checks(hulls, components, combat, shipbuilding)
	_run_damage_control_checks(hulls, components, combat, shipbuilding)
	_run_seal_vent_checks(hulls, components, combat, shipbuilding)
	_run_argus_hull_checks(hulls, components, combat, shipbuilding)
	_run_carrier_hull_checks(hulls, components, combat, shipbuilding)
	_run_carrier_flight_ops_variants(hulls, components, combat, shipbuilding)
	_run_pod_schema_checks(components, shipbuilding)
	_run_pod_seam_checks(shipbuilding)
	_run_skeleton_ordering_checks(shipbuilding)
	_run_interior_audit_checks(hulls, components, combat, shipbuilding)
	_run_layout_tradeoff_checks(hulls, components, combat, shipbuilding)
	_run_work_order_formula_checks(hulls, components, combat, shipbuilding)
	_run_drag_formula_checks(hulls, components, combat, shipbuilding)
	_run_workspace_formula_checks(hulls, components, combat, shipbuilding)
	_run_engagement_scale_checks(hulls, components, combat, shipbuilding)
	Battle3DSmokeChecks.run(combat, Callable(self, "_check"))
	_run_roster_formula_checks.call_deferred(hulls, components, combat, shipbuilding)

func _run_interior_audit_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var interior: Dictionary = shipbuilding.get("interior", {}) if shipbuilding.get("interior", {}) is Dictionary else {}
	var interior_colors: Dictionary = interior.get("colors", {}) if interior.get("colors", {}) is Dictionary else {}
	_check(
		not interior.is_empty()
		and interior.has("service_categories")
		and interior.has("service_components")
		and float(interior.get("ghost_alpha", 0.0)) > 0.0
		and float(interior.get("network_scale", 0.0)) > 0.0
		and interior_colors.has("ghost")
		and interior_colors.has("error")
		and interior_colors.has("warning"),
		"Interior components config declares audit thresholds, ghosting, network scale, and palette-driven colors."
	)
	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_doc_dict: Dictionary = stock_doc if stock_doc is Dictionary else {}
	var blueprints: Dictionary = {}
	for raw_record in stock_doc_dict.get("designs", []):
		if raw_record is Dictionary:
			var record: Dictionary = raw_record
			var blueprint_value = record.get("blueprint", {})
			if blueprint_value is Dictionary:
				blueprints[str(record.get("id", ""))] = blueprint_value
	var kestrel: Dictionary = (blueprints.get("stock_kestrel_corvette", {}) as Dictionary).duplicate(true)
	var kestrel_before: String = JSON.stringify(kestrel)
	var first_report: Dictionary = InteriorAuditScript.analyze(kestrel, components, shipbuilding)
	var second_report: Dictionary = InteriorAuditScript.analyze(kestrel, components, shipbuilding)
	var first_findings: Array = first_report.get("findings", [])
	var second_findings: Array = second_report.get("findings", [])
	var first_ids: Array[String] = []
	var rule_counts: Dictionary = {}
	var sorted_ok := true
	var previous_id := ""
	for raw_finding in first_findings:
		var finding: Dictionary = raw_finding
		var finding_id := str(finding.get("id", ""))
		first_ids.append(finding_id)
		if not previous_id.is_empty() and finding_id < previous_id:
			sorted_ok = false
		previous_id = finding_id
		var rule := str(finding.get("rule", ""))
		rule_counts[rule] = int(rule_counts.get(rule, 0)) + 1
	var second_ids: Array[String] = []
	for raw_finding in second_findings:
		second_ids.append(str((raw_finding as Dictionary).get("id", "")))
	var errors := 0
	var warnings := 0
	for raw_finding in first_findings:
		if str((raw_finding as Dictionary).get("severity", "")) == InteriorAuditScript.SEVERITY_ERROR:
			errors += 1
		else:
			warnings += 1
	_check(
		JSON.stringify(kestrel) == kestrel_before,
		"Interior audit is read-only and never mutates the blueprint or links."
	)
	_check(
		not first_findings.is_empty()
		and sorted_ok
		and first_ids == second_ids
		and errors == int(first_report.get("error_count", -1))
		and warnings == int(first_report.get("warning_count", -1))
		and int(first_report.get("error_count", 0)) + int(first_report.get("warning_count", 0)) == first_findings.size(),
		"Interior audit returns deterministic sorted findings with consistent severity counts."
	)
	var stock_rule_counts: Dictionary = rule_counts.duplicate()
	for raw_record in stock_doc_dict.get("designs", []):
		if not (raw_record is Dictionary):
			continue
		var other_record: Dictionary = raw_record
		var other_id := str(other_record.get("id", ""))
		if other_id == "stock_kestrel_corvette":
			continue
		var other_blueprint = other_record.get("blueprint", {})
		if not (other_blueprint is Dictionary):
			continue
		var other_report: Dictionary = InteriorAuditScript.analyze(other_blueprint, components, shipbuilding)
		for raw_finding in other_report.get("findings", []):
			var other_rule := str((raw_finding as Dictionary).get("rule", ""))
			stock_rule_counts[other_rule] = int(stock_rule_counts.get(other_rule, 0)) + 1
	var has_all_rules: bool = (
		int(stock_rule_counts.get(InteriorAuditScript.RULE_CONDUIT_THROUGH_MODULE, 0)) > 0
		and int(stock_rule_counts.get(InteriorAuditScript.RULE_POWER_FUEL_CROSSING, 0)) > 0
		and int(stock_rule_counts.get(InteriorAuditScript.RULE_MODULE_NO_SERVICE_ACCESS, 0)) > 0
	)
	var finding_positions_ok := true
	for raw_finding in first_findings:
		var finding: Dictionary = raw_finding
		if not (finding.get("position", null) is Vector3) or str(finding.get("object_id", "")).is_empty() or str(finding.get("message", "")).is_empty():
			finding_positions_ok = false
	_check(
		has_all_rules and finding_positions_ok,
		"Interior audit covers conduit-through-module, shared power/fuel channels, and no-service-access rules with positioned findings."
	)
	var corrupted: Dictionary = kestrel.duplicate(true)
	var links: Array = corrupted.get("links", [])
	var blocked_link_id := ""
	if not links.is_empty() and links[0] is Dictionary:
		var blocked_link: Dictionary = links[0]
		blocked_link_id = str(blocked_link.get("id", ""))
		blocked_link["path"] = [[0.0, 0.0, 0.0], [4.0, 0.0, 0.0]]
	var corrupted_report: Dictionary = InteriorAuditScript.analyze(corrupted, components, shipbuilding)
	var blocked_found := false
	for raw_finding in corrupted_report.get("findings", []):
		var finding: Dictionary = raw_finding
		if str(finding.get("rule", "")) == InteriorAuditScript.RULE_BLOCKED_LINK and str(finding.get("object_id", "")) == blocked_link_id:
			blocked_found = true
	_check(
		blocked_found,
		"Interior audit reports links whose path no longer has a structural channel as blocked conduits."
	)
	var metrics: Dictionary = first_report.get("metrics", {})
	_check(
		int(metrics.get("active_link_count", 0)) > 0
		and int(metrics.get("serviceable_count", 0)) > 0
		and int(metrics.get("finding_count", -1)) == first_findings.size(),
		"Interior audit metrics summarize active links, serviceable modules, and findings."
	)


func _run_drag_formula_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	# Marker shapes mapped per rule in data, primitive names known, palette-resolved.
	var marker_shapes: Dictionary = InteriorAuditScript.marker_shapes(shipbuilding)
	var expected_shapes := {
		InteriorAuditScript.RULE_CONDUIT_THROUGH_MODULE: "pin",
		InteriorAuditScript.RULE_POWER_FUEL_CROSSING: "linked_bracket",
		InteriorAuditScript.RULE_BLOCKED_LINK: "ring",
		InteriorAuditScript.RULE_MODULE_NO_SERVICE_ACCESS: "ring"
	}
	var palette_doc = _load_json("res://data/palette.json")
	var palette_colors: Dictionary = (palette_doc as Dictionary).get("colors", {}) if palette_doc is Dictionary else {}
	var marker_shapes_ok := marker_shapes.size() >= 4
	var marker_color_tokens: Dictionary = {}
	for rule_id in expected_shapes.keys():
		var raw_spec = marker_shapes.get(rule_id, {})
		var spec: Dictionary = raw_spec if raw_spec is Dictionary else {}
		var shape := str(spec.get("shape", ""))
		var color_ref := str(spec.get("color", ""))
		var token := color_ref.trim_prefix("palette:")
		if shape != str(expected_shapes[rule_id]) or str(spec.get("tone", "")).is_empty() \
				or not color_ref.begins_with("palette:") or not palette_colors.has(token):
			marker_shapes_ok = false
		if InteriorAuditScript.marker_shape(str(rule_id), shipbuilding) != str(expected_shapes[rule_id]):
			marker_shapes_ok = false
		marker_color_tokens[rule_id] = token
	var rings_distinct: bool = str(marker_color_tokens.get(InteriorAuditScript.RULE_BLOCKED_LINK, "")) != str(marker_color_tokens.get(InteriorAuditScript.RULE_MODULE_NO_SERVICE_ACCESS, ""))
	var interior: Dictionary = shipbuilding.get("interior", {}) if shipbuilding.get("interior", {}) is Dictionary else {}
	_check(
		marker_shapes_ok and rings_distinct
		and InteriorAuditScript.marker_pick_radius(shipbuilding) > 0.0
		and float(interior.get("drag_threshold_px", 0.0)) > 0.0,
		"Marker shapes map all four audit rules to distinguishable data-driven primitives with palette colors and pick/drag radii."
	)

	# Hand-built graph: kept / reroute-eligible / manual-dropped dispositions.
	var fixture: Dictionary = _routing_loop_fixture(true)
	fixture["modules"].append({"id": "m003", "node": "e", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]})
	var route_auto: Dictionary = ResourceNetworkScript.route_between_ports(fixture, "m001", "power_in", "m000", "power_out_port", components, shipbuilding)
	var route_keep: Dictionary = ResourceNetworkScript.route_between_ports(fixture, "m003", "power_in", "m000", "power_out_port", components, shipbuilding)
	var route_manual: Dictionary = ResourceNetworkScript.route_between_ports(fixture, "m001", "power_in", "m000", "power_out_starboard", components, shipbuilding)
	if bool(route_auto.get("ok", false)) and bool(route_keep.get("ok", false)) and bool(route_manual.get("ok", false)):
		fixture["links"] = [
			{"id": "l001", "from_part": "m001", "from_port": "power_in", "to_part": "m000", "to_port": "power_out_port", "resource_type": "power", "path": InteriorWorkOrdersScript.normalize_path(route_auto.get("path", [])), "manual": false},
			{"id": "l002", "from_part": "m003", "from_port": "power_in", "to_part": "m000", "to_port": "power_out_port", "resource_type": "power", "path": InteriorWorkOrdersScript.normalize_path(route_keep.get("path", [])), "manual": false},
			{"id": "l003", "from_part": "m001", "from_port": "power_in", "to_part": "m000", "to_port": "power_out_starboard", "resource_type": "power", "path": InteriorWorkOrdersScript.normalize_path(route_manual.get("path", [])), "manual": true}
		]
	var cheap: Dictionary = LinkChangePreviewScript.cheap_disposition(fixture, "m001", components, shipbuilding)
	var cheap_counts: Dictionary = cheap.get("counts", {})
	_check(
		cheap_counts.get("kept", -1) == 1 and cheap_counts.get("reroute_eligible", -1) == 1 and cheap_counts.get("dropped", -1) == 1
		and (cheap.get("kept", []) as Array).has("l002")
		and (cheap.get("reroute_eligible", []) as Array).has("l001")
		and (cheap.get("dropped", []) as Array).has("l003"),
		"Cheap link disposition uses existing links + port adjacency: kept l002, reroute-eligible l001, manual-dropped l003."
	)
	# Full route evaluation stays pure and classifies links with mass/cost deltas.
	var module_one: Dictionary = {}
	for raw_module in fixture.get("modules", []):
		if raw_module is Dictionary and str((raw_module as Dictionary).get("id", "")) == "m001":
			module_one = raw_module
			break
	var params := {
		"host_type": "node", "host_id": "b", "node_id": "b", "host_port": "weapon_mount_pos_x",
		"normal_array": [1.0, 0.0, 0.0]
	}
	var source_before := JSON.stringify(fixture)
	var evaluated: Dictionary = LinkChangePreviewScript.evaluate_relocation(fixture, "m001", params, components, shipbuilding)
	var eval_counts: Dictionary = evaluated.get("counts", {})
	var after_source: Dictionary = evaluated.get("after_source", {}) if evaluated.get("after_source", {}) is Dictionary else {}
	var manual_survived := false
	var moved_ok := false
	for raw_link in after_source.get("links", []):
		if raw_link is Dictionary and bool((raw_link as Dictionary).get("manual", false)) \
				and (str((raw_link as Dictionary).get("from_part", "")) == "m001" or str((raw_link as Dictionary).get("to_part", "")) == "m001"):
			manual_survived = true
	for raw_module in after_source.get("modules", []):
		if raw_module is Dictionary and str((raw_module as Dictionary).get("id", "")) == "m001":
			moved_ok = str((raw_module as Dictionary).get("host_id", "")) == "b"
	var summary_text := str(evaluated.get("summary", ""))
	_check(
		bool(evaluated.get("ok", false)) and JSON.stringify(fixture) == source_before
		and eval_counts.get("kept", -1) == 1 and eval_counts.get("rerouted", -1) >= 1 and eval_counts.get("removed", -1) == 1
		and not manual_survived and moved_ok and summary_text.contains("rerouted") and summary_text.contains("dropped")
		and absf(float(evaluated.get("link_mass_delta", 0.0)) - (float(evaluated.get("link_mass_after", 0.0)) - float(evaluated.get("link_mass_before", 0.0)))) < 0.0001
		and (evaluated.get("links", []) as Array).size() == int(eval_counts.get("kept", 0)) + int(eval_counts.get("rerouted", 0)) + int(eval_counts.get("removed", 0)),
		"Trial-copy relocation route evaluation keeps non-touching links, reroutes automatic links, drops manual links, and reports mass/cost deltas without mutating the source."
	)
	# ChangePreview exposes link change rows/summary in the interior section.
	var before_stats := {"mass": 100.0, "cost": 1000.0, "power_balance": 0.0, "delta_v": 100.0, "crew_used": 1, "crew_capacity": 2,
		"load_result": {"max_stress_ratio": 0.2, "overstressed_edges": [], "balance_offset": 0.0, "torque_magnitude": 0.0}}
	var after_stats := {"mass": 101.0, "cost": 1100.0, "power_balance": 0.0, "delta_v": 100.0, "crew_used": 1, "crew_capacity": 2,
		"load_result": {"max_stress_ratio": 0.2, "overstressed_edges": [], "balance_offset": 0.0, "torque_magnitude": 0.0}}
	var link_changes := {"links": [{"id": "l001", "old_link_id": "l001", "new_link_id": "l009", "disposition": "rerouted", "mass_delta": 1.0, "cost_delta": 18.0}], "counts": {"rerouted": 1, "removed": 0, "kept": 2}, "link_mass_delta": 1.0, "link_cost_delta": 18.0, "summary": "1 rerouted · 0 dropped · +1.0 t"}
	var preview := ChangePreviewScript.build({"stats": before_stats, "audit": {"error_count": 1, "warning_count": 0}}, {"stats": after_stats, "audit": {"error_count": 1, "warning_count": 0}}, "relocate_module", {"link_changes": link_changes})
	var interior_section: Dictionary = {}
	for raw_section in preview.get("sections", []):
		if raw_section is Dictionary and str((raw_section as Dictionary).get("id", "")) == "interior":
			interior_section = raw_section
	_check(
		interior_section.has("links") and (interior_section.get("links", []) as Array).size() == 1
		and str(interior_section.get("link_summary", "")) == "1 rerouted · 0 dropped · +1.0 t"
		and str(preview.get("link_summary", "")) == str(interior_section.get("link_summary", ""))
		and str(preview.get("compact_summary", "")).contains("Links 1 rerouted"),
		"Unified Change Preview Interior section carries the per-signature link-change list and summary."
	)

func _routing_loop_fixture(include_loop: bool = true) -> Dictionary:
	var nodes: Array = [
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("a", 2.0, 0.0, 0.0),
		_node_record("b", 4.0, 0.0, 0.0),
		_node_record("c", 0.0, 0.0, 2.0),
		_node_record("d", 2.0, 0.0, 2.0),
		_node_record("e", 4.0, 0.0, 2.0)
	]
	var edges: Array = [
		_edge_record("e0", "core", "a", "steel", "keel_beam"),
		_edge_record("e1", "a", "b", "steel", "keel_beam")
	]
	if include_loop:
		edges.append_array([
			_edge_record("e2", "core", "c", "steel", "keel_beam"),
			_edge_record("e3", "c", "d", "steel", "keel_beam"),
			_edge_record("e4", "d", "e", "steel", "keel_beam"),
			_edge_record("e5", "e", "b", "steel", "keel_beam")
		])
	return _graph_source(nodes, edges, [], [
		{"id": "m000", "node": "core", "type": "fusion_core", "normal": [1.0, 0.0, 0.0]},
		{"id": "m001", "node": "b", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
		{"id": "m002", "node": "a", "type": "composite_plating", "normal": [1.0, 0.0, 0.0]}
	], {}, "bastion_frigate")

func _run_layout_tradeoff_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var loop_source := _routing_loop_fixture(true)
	var loop_route: Dictionary = ResourceNetworkScript.route_between_ports(
		loop_source, "m001", "power_in", "m000", "power_out_port", components, shipbuilding
	)
	var blocked_cell := Vector3i(5, 0, 0)
	var loop_cells: Array[Vector3i] = []
	if bool(loop_route.get("ok", false)):
		loop_cells = ResourceNetworkScript.link_path_cells({"path": loop_route.get("path", [])}, shipbuilding)
	var route_avoids_blocker: bool = bool(loop_route.get("ok", false)) and not bool(loop_route.get("fallback_through_module", true)) and not loop_cells.has(blocked_cell)
	if route_avoids_blocker:
		loop_source["links"].append({
			"id": "l900", "from_part": "m001", "from_port": "power_in",
			"to_part": "m000", "to_port": "power_out_port", "resource_type": "power",
			"path": loop_route.get("path", []), "manual": false
		})
	var loop_audit: Dictionary = InteriorAuditScript.analyze(loop_source, components, shipbuilding)
	var loop_penetration := false
	for raw_finding in loop_audit.get("findings", []):
		if str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_CONDUIT_THROUGH_MODULE:
			loop_penetration = true
	_check(
		route_avoids_blocker and not loop_penetration,
		"Auto-routing avoids non-conduit module footprint cells when an alternate structural loop exists, with no conduit-through-module finding."
	)
	var direct_source := _routing_loop_fixture(false)
	var direct_route: Dictionary = ResourceNetworkScript.route_between_ports(
		direct_source, "m001", "power_in", "m000", "power_out_port", components, shipbuilding
	)
	_check(
		bool(direct_route.get("ok", false)) and bool(direct_route.get("fallback_through_module", false)),
		"When the only corridor crosses a module footprint, routing falls back to the legacy path so connectivity is preserved."
	)
	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_entries: Array = (stock_doc as Dictionary).get("designs", []) if stock_doc is Dictionary else []
	var stock_separated := true
	for raw_entry in stock_entries:
		var entry: Dictionary = raw_entry
		var entry_id := str(entry.get("id", ""))
		if entry_id == "stock_kestrel_corvette" or entry_id == "stock_pennant_carrier":
			continue
		var blueprint: Dictionary = entry.get("blueprint", {})
		var network: Dictionary = ResourceNetworkScript.analyze(blueprint, components, shipbuilding)
		var power_cells: Dictionary = {}
		var fuel_cells: Dictionary = {}
		for raw_link in network.get("active_links", []):
			var link: Dictionary = raw_link
			var target := power_cells if str(link.get("resource_type", "")) == "power" else fuel_cells
			for cell in ResourceNetworkScript.link_path_cells(link, shipbuilding):
				target[cell] = true
		for cell in power_cells.keys():
			if fuel_cells.has(cell):
				stock_separated = false
		var report: Dictionary = InteriorAuditScript.analyze(blueprint, components, shipbuilding)
		for raw_finding in report.get("findings", []):
			if str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_POWER_FUEL_CROSSING:
				stock_separated = false
	_check(
		stock_separated,
		"Re-routed stock Bastion and Leviathan links keep power and fuel raceway cells separated."
	)
	# The carrier is far longer than the auto-router reach, so its generated
	# links share raceway cells with the opposite resource in places. That is a
	# reported Known Limit, not a regression of the original hulls.
	var carrier_blueprint: Dictionary = {}
	for raw_entry in stock_entries:
		if str((raw_entry as Dictionary).get("id", "")) == "stock_pennant_carrier":
			carrier_blueprint = (raw_entry as Dictionary).get("blueprint", {})
	var carrier_crossings := 0
	if not carrier_blueprint.is_empty():
		var carrier_report: Dictionary = InteriorAuditScript.analyze(carrier_blueprint, components, shipbuilding)
		for raw_finding in carrier_report.get("findings", []):
			if str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_POWER_FUEL_CROSSING:
				carrier_crossings += 1
	_check(
		not carrier_blueprint.is_empty() and carrier_crossings <= 24,
		"Carrier stock audits a bounded number of power/fuel raceway crossings (%d)." % carrier_crossings
	)
	var before_source := _routing_loop_fixture(true)
	var after_source := before_source.duplicate(true)
	var trimmed_edges: Array = []
	for raw_edge in after_source.get("edges", []):
		if str((raw_edge as Dictionary).get("id", "")) != "e2" and str((raw_edge as Dictionary).get("id", "")) != "e5":
			trimmed_edges.append(raw_edge)
	after_source["edges"] = trimmed_edges
	var before_json := JSON.stringify(before_source)
	var after_json := JSON.stringify(after_source)
	var tradeoff: Dictionary = LayoutTradeoffScript.evaluate(before_source, after_source, components, shipbuilding, combat)
	var delta: Dictionary = tradeoff.get("delta", {})
	var verdict := str(tradeoff.get("verdict", ""))
	var allowed_verdicts := [
		"tradeoff_clearance_for_rigidity", "tradeoff_rigidity_for_clearance", "improves_both",
		"worse_both", "less_rigid", "cleaner", "more_rigid", "dirtier", "neutral", "mixed"
	]
	_check(
		bool(tradeoff.get("ok", false))
			and JSON.stringify(before_source) == before_json
			and JSON.stringify(after_source) == after_json
			and float(delta.get("total_mass", 0.0)) < 0.0
			and allowed_verdicts.has(verdict)
			and not str(tradeoff.get("verdict_text", "")).is_empty()
			and tradeoff.get("before", {}).has("rigidity")
			and tradeoff.get("after", {}).has("clearance"),
		"Layout tradeoff snapshots structural rigidity and interior clearance side by side without mutating either blueprint."
	)
	var neutral: Dictionary = LayoutTradeoffScript.evaluate(before_source, before_source.duplicate(true), components, shipbuilding, combat)
	_check(
		str(neutral.get("verdict", "")) == "neutral"
			and int((neutral.get("delta", {}) as Dictionary).get("error_count", -1)) == 0
			and is_equal_approx(float((neutral.get("delta", {}) as Dictionary).get("max_stress_ratio", 1.0)), 0.0),
		"Layout tradeoff reports a neutral verdict when clearance and rigidity are unchanged."
	)

func _run_work_order_formula_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var rule_table: Dictionary = InteriorWorkOrdersScript.rule_table(shipbuilding)
	var required_rules: Array[String] = [
		InteriorAuditScript.RULE_CONDUIT_THROUGH_MODULE,
		InteriorAuditScript.RULE_POWER_FUEL_CROSSING,
		InteriorAuditScript.RULE_BLOCKED_LINK,
		InteriorAuditScript.RULE_MODULE_NO_SERVICE_ACCESS
	]
	var rule_table_ok := not rule_table.is_empty()
	for rule_id in required_rules:
		var raw_spec = rule_table.get(rule_id, {})
		var spec: Dictionary = raw_spec if raw_spec is Dictionary else {}
		var primary_action := str(spec.get("primary_action", ""))
		var labels = spec.get("action_labels", {})
		if spec.is_empty() or str(spec.get("title", "")).is_empty() or str(spec.get("why", "")).is_empty() \
				or primary_action.is_empty() or not InteriorWorkOrdersScript.KNOWN_ACTIONS.has(primary_action) \
				or not (labels is Dictionary) or not (labels as Dictionary).has(primary_action):
			rule_table_ok = false
		for raw_alt in spec.get("alternate_actions", []):
			var alt := str(raw_alt)
			if not InteriorWorkOrdersScript.KNOWN_ACTIONS.has(alt) or not (labels is Dictionary) or not (labels as Dictionary).has(alt):
				rule_table_ok = false
	_check(rule_table_ok, "Work-order rule table covers every finding kind with titles, why templates, and labeled primary/alternate actions.")
	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_entries: Array = (stock_doc as Dictionary).get("designs", []) if stock_doc is Dictionary else []
	var stock_blueprints: Dictionary = {}
	for raw_entry in stock_entries:
		if raw_entry is Dictionary:
			var entry: Dictionary = raw_entry
			var bp = entry.get("blueprint", {})
			if bp is Dictionary:
				stock_blueprints[str(entry.get("id", ""))] = bp
	var kestrel_bp: Dictionary = (stock_blueprints.get("stock_kestrel_corvette", {}) as Dictionary).duplicate(true)
	var corrupted_bp: Dictionary = kestrel_bp.duplicate(true)
	var corrupted_link_id := ""
	if not (corrupted_bp.get("links", []) as Array).is_empty():
		var link: Dictionary = (corrupted_bp.get("links", []) as Array)[0]
		corrupted_link_id = str(link.get("id", ""))
		link["path"] = [[0.0, 0.0, 0.0], [4.0, 0.0, 0.0]]
	var unmapped_total := 0
	var orders_ok := true
	var all_keys_unique := true
	var checked_reports := 0
	var sample_report: Dictionary = {}
	for source in [kestrel_bp, stock_blueprints.get("stock_bastion_frigate", {}), stock_blueprints.get("stock_leviathan_destroyer", {}), corrupted_bp]:
		if not (source is Dictionary) or (source as Dictionary).is_empty():
			continue
		checked_reports += 1
		var report: Dictionary = InteriorAuditScript.analyze(source, components, shipbuilding)
		if sample_report.is_empty():
			sample_report = report
		var order_set: Dictionary = InteriorWorkOrdersScript.build(report, [], shipbuilding, components)
		unmapped_total += (order_set.get("unmapped_rules", []) as Array).size()
		var findings_count := (report.get("findings", []) as Array).size()
		var orders: Array = order_set.get("orders", [])
		if orders.size() != findings_count:
			orders_ok = false
		var seen_keys: Dictionary = {}
		for raw_order in orders:
			var order: Dictionary = raw_order
			var order_key := str(order.get("key", ""))
			if order_key.is_empty() or seen_keys.has(order_key) or str(order.get("title", "")).is_empty() \
					or str(order.get("why", "")).is_empty() or (order.get("actions", []) as Array).is_empty():
				orders_ok = false
			seen_keys[order_key] = true
		# Keys must be globally unique within a report even when a link shares cells with multiple links.
		if seen_keys.size() != orders.size():
			all_keys_unique = false
	var blocked_orders: Dictionary = InteriorWorkOrdersScript.build_for_source(corrupted_bp, [], components, shipbuilding)
	var blocked_order: Dictionary = {}
	for raw_order in blocked_orders.get("open", []):
		if raw_order is Dictionary and str((raw_order as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_BLOCKED_LINK:
			blocked_order = raw_order
			break
	var blocked_finding: Dictionary = blocked_order.get("finding", {}) if blocked_order.get("finding", {}) is Dictionary else {}
	_check(
		checked_reports == 4 and unmapped_total == 0 and orders_ok and all_keys_unique and not blocked_order.is_empty(),
		"Every audit finding becomes exactly one work order card through the rule table with a unique deterministic key."
	)
	# Key determinism + acknowledgment grouping + staleness on part removal.
	var sample_findings: Array = sample_report.get("findings", [])
	var keys_first: Array[String] = []
	var keys_second: Array[String] = []
	for raw_finding in sample_findings:
		keys_first.append(InteriorWorkOrdersScript.key_for_finding(raw_finding))
		keys_second.append(InteriorWorkOrdersScript.key_for_finding(raw_finding))
	var unique_keys_ok := true
	var key_set: Dictionary = {}
	for key in keys_first:
		if key_set.has(key) or not key.begins_with("%s:" % str((sample_findings[keys_first.find(key)] as Dictionary).get("rule", ""))):
			unique_keys_ok = false
		key_set[key] = true
	var ack_key := keys_first[0] if not keys_first.is_empty() else ""
	var acked_set: Dictionary = InteriorWorkOrdersScript.build(sample_report, [ack_key, ack_key, "  "], shipbuilding, components)
	var normalized_ack := InteriorWorkOrdersScript.normalize_acknowledged_keys(["b:2", "a:1", "a:1", ""])
	var blocked_key := str(blocked_order.get("key", ""))
	var blocked_report: Dictionary = InteriorAuditScript.analyze(corrupted_bp, components, shipbuilding)
	var blocked_acked: Dictionary = InteriorWorkOrdersScript.build(blocked_report, [blocked_key], shipbuilding, components)
	var blocked_removed_source := corrupted_bp.duplicate(true)
	var remaining_links: Array = []
	for raw_link in blocked_removed_source.get("links", []):
		if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) == corrupted_link_id:
			continue
		remaining_links.append(raw_link)
	blocked_removed_source["links"] = remaining_links
	var stale_report: Dictionary = InteriorAuditScript.analyze(blocked_removed_source, components, shipbuilding)
	var stale_orders: Dictionary = InteriorWorkOrdersScript.build(stale_report, [blocked_key], shipbuilding, components)
	var stale_key_present := false
	for raw_order in stale_orders.get("acknowledged", []):
		if raw_order is Dictionary and str((raw_order as Dictionary).get("key", "")) == blocked_key:
			stale_key_present = true
	_check(
		keys_first == keys_second and unique_keys_ok and not ack_key.is_empty()
		and int(acked_set.get("acknowledged_count", -1)) == 1
		and int(acked_set.get("open_count", -2)) == sample_findings.size() - 1
		and normalized_ack == ["a:1", "b:2"]
		and int(blocked_acked.get("acknowledged_count", -1)) == 1
		and not stale_key_present and int(stale_orders.get("acknowledged_count", -1)) == 0,
		"Acknowledgment keys are deterministic, normalize uniquely, park the matching card, and vanish when the part is removed."
	)
	# Plan/preview purity.
	var corrupted_before := JSON.stringify(corrupted_bp)
	var plan: Dictionary = InteriorWorkOrdersScript.resolve_action_plan(blocked_order, corrupted_bp, components, shipbuilding)
	var plan_after_report: Dictionary = InteriorAuditScript.analyze(plan.get("after_source", {}), components, shipbuilding) if bool(plan.get("ok", false)) else {}
	var finding_gone_after_plan := bool(plan.get("ok", false))
	for raw_finding in plan_after_report.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("id", "")) == str(blocked_order.get("finding_id", "")):
			finding_gone_after_plan = false
	_check(
		bool(plan.get("ok", false)) and JSON.stringify(corrupted_bp) == corrupted_before
		and str(plan.get("link_id", "")) == corrupted_link_id and finding_gone_after_plan,
		"Work-order action planning runs on a trial copy and never mutates the source blueprint."
	)
	# Unified Change Preview: section visibility pure function + gauge/verdict model.
	var locate_sections: Array[String] = ChangePreviewScript.sections_for_action("locate")
	var node_sections: Array[String] = ChangePreviewScript.sections_for_action("add_node")
	var all_sections_ok := locate_sections.is_empty() and node_sections == ["performance", "structure"]
	for action in ["add_edge", "add_panel", "add_module", "relocate_module", "reroute_link", "separate_raceway"]:
		var action_sections: Array[String] = ChangePreviewScript.sections_for_action(str(action))
		if action_sections != ["performance", "structure", "interior"]:
			all_sections_ok = false
	_check(all_sections_ok, "Unified Change Preview section visibility is a pure function of the action type.")
	var before_stats := {
		"mass": 100.0, "cost": 5000, "power_balance": 10.0, "delta_v": 1000.0, "weapon_dps": 50.0, "crew_used": 10, "crew_capacity": 20,
		"max_stress_ratio": 0.4, "overstressed_edges": [],
		"load_result": {"max_stress_ratio": 0.4, "overstressed_edges": [], "balance_offset": 0.2, "torque_magnitude": 1.0}
	}
	var after_stats := {
		"mass": 104.0, "cost": 5200, "power_balance": 12.0, "delta_v": 1010.0, "weapon_dps": 50.0, "crew_used": 10, "crew_capacity": 20,
		"max_stress_ratio": 0.5, "overstressed_edges": ["e1"],
		"load_result": {"max_stress_ratio": 0.5, "overstressed_edges": ["e1"], "balance_offset": 0.3, "torque_magnitude": 1.5}
	}
	var before_audit := {"error_count": 3, "warning_count": 2, "findings": []}
	var after_audit := {"error_count": 1, "warning_count": 2, "findings": []}
	var preview_model: Dictionary = ChangePreviewScript.build(
		{"stats": before_stats, "audit": before_audit},
		{"stats": after_stats, "audit": after_audit},
		"reroute_link",
		{}
	)
	var sections: Array = preview_model.get("sections", [])
	var section_ids: Array[String] = []
	for raw_section in sections:
		section_ids.append(str((raw_section as Dictionary).get("id", "")))
	var rows: Dictionary = preview_model.get("rows_by_key", {}) if preview_model.get("rows_by_key", {}) is Dictionary else {}
	var mass_row: Dictionary = rows.get("mass", {})
	var stress_row: Dictionary = rows.get("max_stress_ratio", {})
	var clearance_row: Dictionary = rows.get("clearance_errors", {})
	var preview_model_ok := (
		section_ids == ["performance", "structure", "interior"]
		and str(mass_row.get("verdict", "")) == "worse"
		and str((rows.get("power_balance", {}) as Dictionary).get("verdict", "")) == "better"
		and str(stress_row.get("kind", "")) == "gauge"
		and is_equal_approx(float(stress_row.get("gauge_value", -1.0)), 0.5)
		and str(stress_row.get("verdict", "")) == "worse"
		and str(clearance_row.get("verdict", "")) == "better"
		and float(clearance_row.get("delta", 0.0)) == -2.0
		and str(preview_model.get("verdict_text", "")).length() > 0
		and str(preview_model.get("compact_summary", "")).contains("Clearance -2 err")
	)
	var locate_model: Dictionary = ChangePreviewScript.build(
		{"stats": before_stats, "audit": before_audit},
		{"stats": before_stats, "audit": before_audit},
		"locate",
		{}
	)
	var node_model: Dictionary = ChangePreviewScript.build(
		{"stats": before_stats, "audit": before_audit},
		{"stats": after_stats, "audit": after_audit},
		"add_node",
		{"is_weapon": true}
	)
	var node_section_ids: Array[String] = []
	for raw_section in node_model.get("sections", []):
		node_section_ids.append(str((raw_section as Dictionary).get("id", "")))
	_check(
		preview_model_ok and (locate_model.get("sections", []) as Array).is_empty()
		and node_section_ids == ["performance", "structure"]
		and (node_model.get("sections", []) as Array).size() == 2,
		"Unified Change Preview builds performance rows, flat-gauge structure/interior rows with direction verdicts, and omits irrelevant sections."
	)
	# Additive acknowledgment field normalization on the v3 design record (no version bump).
	var roster_script = load("res://scripts/core/roster_store.gd")
	var legacy_record: Dictionary = roster_script.normalize_design_record({"id": "ack_formula", "name": "Ack Formula", "hull_class": "kestrel_corvette", "blueprint": {}}, false, shipbuilding)
	var ack_record: Dictionary = roster_script.normalize_design_record({"id": "ack_formula2", "name": "Ack Formula 2", "hull_class": "kestrel_corvette", "blueprint": {}, "acknowledged_findings": ["b:2", "a:1", "a:1"]}, false, shipbuilding)
	_check(
		(legacy_record.get("acknowledged_findings", ["missing"]) as Array).is_empty()
		and (ack_record.get("acknowledged_findings", []) as Array) == ["a:1", "b:2"]
		and BlueprintSerializerScript.CURRENT_VERSION == 4
		and int(roster_script.DESIGN_SCHEMA_VERSION) == 3,
		"acknowledged_findings is an additive normalized field on the v3 design record with no blueprint/schema version bump."
	)

func _run_visual_and_tuning_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var visuals: Dictionary = shipbuilding.get("visuals", {})
	var profiles: Dictionary = visuals.get("girder_profiles", {})
	var girder_order := ["keel_beam", "i_beam", "truss_strut", "cross_brace"]
	var profiles_present := true
	var shapes := {}
	var widths: Array[float] = []
	var weights: Array[int] = []
	for girder_type in girder_order:
		var profile: Dictionary = profiles.get(girder_type, {})
		if profile.is_empty():
			profiles_present = false
			continue
		shapes[str(profile.get("shape", ""))] = true
		widths.append(float(profile.get("width", 0.0)))
		weights.append(int(profile.get("weight", 0)))
	_check(profiles_present and shapes.size() == 4, "Each girder type declares its own data-driven visual profile and distinct shape.")
	_check(
		widths.size() == 4 and widths[0] > widths[1] and widths[1] > widths[2] and widths[2] > widths[3]
		and weights[0] > weights[1] and weights[1] > weights[2] and weights[2] > weights[3],
		"Girder visual mass decreases from keel beam through I-beam and truss to cross brace."
	)
	var treatments: Dictionary = visuals.get("material_treatments", {})
	var steel_treatment: Dictionary = treatments.get("steel", {})
	var aluminum_treatment: Dictionary = treatments.get("aluminum", {})
	_check(
		not steel_treatment.is_empty() and not aluminum_treatment.is_empty()
		and str(steel_treatment.get("tint", "")) != str(aluminum_treatment.get("tint", ""))
		and absf(float(steel_treatment.get("brightness", 1.0)) - float(aluminum_treatment.get("brightness", 1.0))) > 0.3
		and absf(float(steel_treatment.get("roughness", 0.0)) - float(aluminum_treatment.get("roughness", 0.0))) > 0.15,
		"Steel and aluminum declare distinct data-driven tint, brightness, and roughness treatments."
	)
	var steel_color: Color = ShipVisualBuilderScript.girder_color(visuals, "keel_beam", "steel")
	var aluminum_color: Color = ShipVisualBuilderScript.girder_color(visuals, "keel_beam", "aluminum")
	_check(
		absf(steel_color.v - aluminum_color.v) > 0.15 and absf(steel_color.s - aluminum_color.s) > 0.1,
		"Steel and aluminum keel girders resolve to visibly different colors at a glance."
	)
	var panel_visual: Dictionary = visuals.get("panel", {})
	_check(
		float(panel_visual.get("visual_thickness", 0.0)) >= float(panel_visual.get("min_visual_thickness", 1.0))
		and float(panel_visual.get("visual_thickness", 0.0)) > 0.02
		and str(panel_visual.get("outer_color", "")) != str(panel_visual.get("inner_color", ""))
		and not str(panel_visual.get("outer_skin_color", "")).is_empty(),
		"Panels render as thick slabs with distinct outer/inner facing colors and an outer hull skin."
	)
	var module_visuals: Dictionary = visuals.get("modules", {})
	var module_shapes := {}
	var module_colors := {}
	for category in ["reactor", "engine", "shield", "weapon", "armor", "utility"]:
		var spec: Dictionary = module_visuals.get(category, {})
		module_shapes[str(spec.get("shape", ""))] = true
		module_colors[str(spec.get("color", ""))] = true
	_check(module_shapes.size() == 6 and module_colors.size() == 6, "All six module categories declare distinct silhouettes and colors.")
	var team_config: Dictionary = visuals.get("team", {})
	_check(
		not str(team_config.get("player_color", "")).is_empty() and not str(team_config.get("enemy_color", "")).is_empty()
		and str(team_config.get("player_color", "")) != str(team_config.get("enemy_color", ""))
		and ShipVisualBuilderScript.team_color(shipbuilding, 0) != ShipVisualBuilderScript.team_color(shipbuilding, 1),
		"Friendly and hostile team colors live in data and resolve to distinct colors."
	)
	var silhouette_visual: Dictionary = visuals.get("hull_silhouette", {})
	_check(
		not silhouette_visual.is_empty() and float(silhouette_visual.get("fill_alpha", 0.0)) > 0.0
		and float(silhouette_visual.get("outline_width", 0.0)) > 0.0,
		"Hull-silhouette view declares data-driven fill and outline styling."
	)
	var grid_visual: Dictionary = visuals.get("grid", {})
	_check(
		not grid_visual.is_empty() and str(grid_visual.get("minor_color", "")) != str(grid_visual.get("major_color", ""))
		and grid_visual.has("axis_color") and int(grid_visual.get("major_every", 0)) > 1,
		"Editor grid declares minor/major lines plus an oriented plane axis cue."
	)
	var joint_visual: Dictionary = visuals.get("node_joint", {})
	_check(float(joint_visual.get("radius", 0.0)) > 0.05 and float(joint_visual.get("emission", 0.0)) > 0.0, "Node joints declare visible emissive connection points.")
	var detail_config: Dictionary = visuals.get("detail", {})
	_check(
		float(detail_config.get("full_distance", 0.0)) > 0.0
		and float(detail_config.get("reduced_distance", 0.0)) > float(detail_config.get("full_distance", 0.0)),
		"Battle detail reduction thresholds are data-driven and hysteretic."
	)

	var host := Node3D.new()
	root.add_child(host)
	var girder_mesh_counts := {}
	for girder_type in girder_order:
		var graph := _graph_source(
			[_node_record("core", 0.0, 0.0, 0.0), _node_record("n001", 2.0, 0.0, 0.0)],
			[_edge_record("e000", "core", "n001", "steel", girder_type, 0.0)]
		)
		var design = ShipDesignScript.from_dict(graph, shipbuilding)
		var holder := Node3D.new()
		host.add_child(holder)
		var result: Dictionary = ShipVisualBuilderScript.build(holder, {
			"design": design, "config": shipbuilding, "combat_config": combat,
			"components": components, "detail": ShipVisualBuilderScript.DETAIL_FULL,
			"show_nodes": false, "show_panels": false, "show_modules": false
		})
		var edge_holder = (result.get("edge_nodes", {}) as Dictionary).get("e000", null)
		girder_mesh_counts[girder_type] = _mesh_descendant_count(edge_holder)
		holder.free()
	_check(
		girder_mesh_counts.get("keel_beam", 0) == 1 and girder_mesh_counts.get("i_beam", 0) == 3
		and girder_mesh_counts.get("truss_strut", 0) >= 5 and girder_mesh_counts.get("cross_brace", 0) == 2,
		"The visual builder turns girder profiles into four distinct mesh silhouettes (box, I-profile, lattice, crossed)."
	)

	var stock_hull: Dictionary = _hull_by_id(hulls, "leviathan_destroyer")
	var stock_blueprint: Dictionary = BlueprintSerializerScript.create_default_blueprint("leviathan_destroyer", stock_hull, components, shipbuilding)
	var stock_design = ShipDesignScript.from_dict(stock_blueprint, shipbuilding)
	var variant_blueprint: Dictionary = stock_blueprint.duplicate(true)
	(variant_blueprint["nodes"] as Array).append({"id": "n_outrigger", "pos": [0.0, 8.0, 1.0]})
	(variant_blueprint["edges"] as Array).append({"id": "e_outrigger", "a": "core", "b": "n_outrigger", "material": "aluminum", "girder_type": "truss_strut", "section_rating": 0.0})
	var variant_design = ShipDesignScript.from_dict(variant_blueprint, shipbuilding)
	var stock_holder := Node3D.new()
	host.add_child(stock_holder)
	var stock_result: Dictionary = ShipVisualBuilderScript.build(stock_holder, {
		"design": stock_design, "config": shipbuilding, "combat_config": combat, "components": components
	})
	var variant_holder := Node3D.new()
	host.add_child(variant_holder)
	var variant_result: Dictionary = ShipVisualBuilderScript.build(variant_holder, {
		"design": variant_design, "config": shipbuilding, "combat_config": combat, "components": components
	})
	_check(
		int(stock_result.get("counts", {}).get("girders", 0)) > 0
		and int(variant_result.get("counts", {}).get("girders", 0)) == int(stock_result.get("counts", {}).get("girders", 0)) + 1
		and int(stock_result.get("counts", {}).get("panels", 0)) > 0
		and int(stock_result.get("counts", {}).get("modules", 0)) > 0
		and (variant_result.get("bounds_max", Vector3.ZERO) as Vector3).y > (stock_result.get("bounds_max", Vector3.ZERO) as Vector3).y + 0.5,
		"The shared graph-to-visual builder renders distinct geometry for distinct blueprints from the same blueprint path."
	)
	var silhouette_holder := Node3D.new()
	host.add_child(silhouette_holder)
	var silhouette_result: Dictionary = ShipVisualBuilderScript.build(silhouette_holder, {
		"design": stock_design, "config": shipbuilding, "combat_config": combat, "components": components, "silhouette": true
	})
	_check(
		int(silhouette_result.get("counts", {}).get("silhouette", 0)) == 1
		and silhouette_holder.get_node_or_null("ShipVisuals/HullSilhouette") != null,
		"Hull-silhouette mode adds the filled convex hull outline through the shared builder."
	)
	host.free()

	var telemetry = CombatTelemetryScript.new()
	telemetry.configure(combat.get("structural", {}))
	telemetry.begin_engagement("target#1", "Target", 1.0)
	telemetry.record_hit("target#1", 96.0, 2.0)
	telemetry.record_edge_damage("target#1", "e001", 60.0, "keel_beam", "steel", "rail_cannon", 96.0, 2.0)
	telemetry.record_edge_damage("target#1", "e002", 20.0, "i_beam", "steel", "rail_cannon", 96.0, 3.0)
	telemetry.record_sever("target#1", "e001", "keel_beam", "steel", "rail_cannon", 5.0)
	telemetry.record_detachment("target#1", "s001", 3, 5.1)
	telemetry.record_kill("target#1", 20.0)
	var record: Dictionary = telemetry.get_engagement("target#1")
	var report_text: String = telemetry.format_report()
	_check(
		telemetry.enabled and int(record.get("hits", 0)) == 1 and int(record.get("heavy_hits", 0)) == 1
		and int(record.get("heavy_keel_hits", 0)) == 1 and int(record.get("heavy_keel_hits_before_first_sever", 0)) == 1
		and int(record.get("sections_detached", 0)) == 1 and absf(float(record.get("first_sever_time", 0.0)) - 5.0) < 0.001
		and absf(telemetry.concentration("target#1") - 0.75) < 0.001
		and absf(telemetry.concentration_at_first_sever("target#1") - 0.75) < 0.001,
		"CombatTelemetry aggregates hits, heavy keel hits before sever, per-edge damage, detachments, kill time, and focus concentration."
	)
	_check(
		report_text.contains("time_to_first_sever=4.00s") and report_text.contains("time_to_kill=19.00s")
		and report_text.contains("edge_damage_concentration=75.0% overall, 75.0% at first sever")
		and report_text.contains("e001 damage=60.0 hits=1"),
		"CombatTelemetry report text exposes per-edge damage, time-to-first-sever, time-to-kill, and concentration."
	)

	var structural: Dictionary = combat.get("structural", {})
	_check(
		float(structural.get("penetration", {}).get("edge_damage_retention", 1.0)) <= 0.4
		and int(structural.get("penetration", {}).get("max_edges_per_impact", 0)) >= 1
		and float(structural.get("detachment", {}).get("separation_impulse", 0.0)) >= 5.0
		and float(structural.get("detachment", {}).get("separation_spin_rad_per_sec", 0.0)) >= 0.6
		and structural.has("telemetry"),
		"Structural tuning concentrates impact energy on few girders, strengthens detachment separation, and declares telemetry config."
	)
	var rail: Dictionary = components.get("rail_cannon", {})
	var damage_type_entry: Dictionary = combat.get("damage_types", {}).get(str(rail.get("damage_type", "kinetic")), {})
	var rail_profile := {
		"name": str(rail.get("name", "Rail Cannon")), "weapon_id": "rail_cannon",
		"shield_penetration": clampf(float(damage_type_entry.get("shield_penetration", 0.0)) + float(rail.get("shield_penetration_bonus", 0.0)), 0.0, 0.95),
		"armor_penetration": maxf(0.0, float(damage_type_entry.get("armor_penetration", 0.0)) + float(rail.get("armor_penetration_bonus", 0.0))),
		"shield_damage_multiplier": float(damage_type_entry.get("shield_damage_multiplier", 1.0)),
		"armor_damage_multiplier": float(damage_type_entry.get("armor_damage_multiplier", 1.0))
	}
	var steel_shots := _shots_to_sever_mid_keel(stock_hull, stock_design, components, combat, shipbuilding, rail, rail_profile)
	var aluminum_design = _retint_keel_design(stock_design, "aluminum", shipbuilding)
	var aluminum_shots := _shots_to_sever_mid_keel(stock_hull, aluminum_design, components, combat, shipbuilding, rail, rail_profile)
	_check(
		steel_shots >= 3 and steel_shots <= 6 and aluminum_shots >= 1 and aluminum_shots < steel_shots,
		"Tuned steel keel severs in a bounded number of direct heavy hits while an aluminum keel severs faster under identical fire."
	)
	var single_result := _measure_layer_fixture(stock_hull, _make_layer_fixture(false, shipbuilding), components, combat, shipbuilding, rail, rail_profile, "e000")
	var double_result := _measure_layer_fixture(stock_hull, _make_layer_fixture(true, shipbuilding), components, combat, shipbuilding, rail, rail_profile, "e002")
	_check(
		int(double_result.get("first_damage_shot", 0)) > int(single_result.get("first_damage_shot", 0))
		and int(double_result.get("sever_shot", 0)) > int(single_result.get("sever_shot", 0))
		and absf(float(single_result.get("panel_mass", 0.0)) - float(double_result.get("panel_mass", 0.0))) < 0.001,
		"An equal-panel-mass double hull requires measurably more heavy fire before its inner girder is damaged or severed."
	)

func _run_palette_and_dry_dock_checks(shipbuilding: Dictionary, components: Dictionary, combat: Dictionary) -> void:
	var palette_doc = _load_json("res://data/palette.json")
	var dry_dock_doc = _load_json("res://data/dry_dock.json")
	_check(
		palette_doc is Dictionary and dry_dock_doc is Dictionary,
		"Palette and dry-dock data files parse as JSON objects."
	)
	if not (palette_doc is Dictionary) or not (dry_dock_doc is Dictionary):
		return
	var palette: Dictionary = palette_doc
	var dry_dock: Dictionary = dry_dock_doc
	var colors: Dictionary = palette.get("colors", {}) if palette.get("colors", {}) is Dictionary else {}
	var guardrail: Dictionary = palette.get("blue_guardrail", {}) if palette.get("blue_guardrail", {}) is Dictionary else {}
	var margin := float(guardrail.get("dominant_margin", 0.015))
	var exceptions: Dictionary = guardrail.get("exceptions", {}) if guardrail.get("exceptions", {}) is Dictionary else {}

	_check(
		int(palette.get("schema_version", 0)) == 1 and colors.size() >= 210
		and colors.has("ship.mount.offline") and colors.has("fx.system.flicker") and colors.has("ui.badge.offline")
		and colors.has("fx.debris.steel") and colors.has("fx.spark")
		and colors.has("fx.vapor") and colors.has("fx.fuel.mist")
		and colors.has("debug.module.intact") and colors.has("debug.module.breached")
		and colors.has("debug.module.destroyed") and colors.has("debug.module.bar")
		and colors.has("debug.module.tank")
		and colors.has("ui.accent") and colors.has("ship.team.player")
		and colors.has("ship.team.enemy") and colors.has("ship.module.shield")
		and colors.has("fx.debris.hot") and colors.has("fx.debris.steel")
		and colors.has("fx.debris.aluminum") and colors.has("fx.debris.titanium")
		and colors.has("fx.debris.composite") and colors.has("fx.spark")
		and colors.has("fx.ricochet") and colors.has("fx.scorch"),
		"Palette defines schema v1, broad coverage, UI accent, team colors, shield accent, and impact-debris tokens."
	)

	var invalid_colors: Array[String] = []
	var blue_violations: Array[String] = []
	var blue_allowed: Array[String] = []
	for raw_key in colors.keys():
		var token := str(raw_key)
		var hex_value := str(colors.get(raw_key, ""))
		if not _is_valid_hex_color(hex_value):
			invalid_colors.append("%s=%s" % [token, hex_value])
			continue
		var value := Color.from_string(hex_value, Color.MAGENTA)
		if _is_blue_dominant(value, margin):
			if exceptions.has(token):
				blue_allowed.append(token)
			else:
				blue_violations.append("%s=%s" % [token, hex_value])
	_check(invalid_colors.is_empty(), "Every palette token is a valid #RRGGBB or #RRGGBBAA color literal.")
	_check(
		blue_violations.is_empty(),
		"Palette guardrail rejects accidental blue-dominant colors outside explicit exceptions: %s" % str(blue_violations)
	)
	var whitelist_ok := blue_allowed.size() == exceptions.size()
	for raw_exception in exceptions.keys():
		if not blue_allowed.has(str(raw_exception)):
			whitelist_ok = false
	_check(
		whitelist_ok and blue_allowed.has("ship.module.shield") and blue_allowed.has("fx.shield"),
		"Blue whitelist contains only documented, actually blue-dominant shield tokens."
	)

	var palette_refs: Array[String] = []
	_collect_palette_refs(shipbuilding, palette_refs)
	_collect_palette_refs(components, palette_refs)
	_collect_palette_refs(combat, palette_refs)
	_collect_palette_refs(dry_dock, palette_refs)
	var missing_refs: Array[String] = []
	for raw_ref in palette_refs:
		var token := str(raw_ref).trim_prefix("palette:")
		if not colors.has(token):
			missing_refs.append(token)
	_check(
		not palette_refs.is_empty() and missing_refs.is_empty(),
		"All data-driven ship, UI, combat, and dry-dock palette references resolve to palette tokens."
	)
	var stray_hex: Array[String] = []
	_collect_hex_literals(shipbuilding, stray_hex)
	_collect_hex_literals(components, stray_hex)
	_collect_hex_literals(combat, stray_hex)
	_collect_hex_literals(dry_dock, stray_hex)
	_check(stray_hex.is_empty(), "Non-palette JSON data contains no raw color literals: %s" % str(stray_hex))
	var stray_script_colors: Array[String] = _find_raw_script_colors([
		"res://scripts/ui",
		"res://scripts/combat",
		"res://scripts/shipbuilding"
	])
	_check(
		stray_script_colors.is_empty(),
		"UI, combat, and ship-visual scripts contain no hardcoded color literals: %s" % str(stray_script_colors)
	)

	var ui_accent := _palette_color(colors, "ui.accent")
	var player_team := _palette_color(colors, "ship.team.player")
	var enemy_team := _palette_color(colors, "ship.team.enemy")
	var shield_cyan := _palette_color(colors, "ship.module.shield")
	var steel := _palette_color(colors, "ship.material.steel")
	var aluminum := _palette_color(colors, "ship.material.aluminum")
	_check(
		not _is_blue_dominant(ui_accent, margin)
		and not _is_blue_dominant(player_team, margin)
		and not _is_blue_dominant(enemy_team, margin)
		and not _is_blue_dominant(steel, margin)
		and not _is_blue_dominant(aluminum, margin),
		"UI accent, team colors, steel, and aluminum are not blue-dominant."
	)
	_check(
		_color_distance(player_team, enemy_team) > 0.25
		and _color_distance(ui_accent, player_team) > 0.25
		and _color_distance(ui_accent, enemy_team) > 0.25
		and _color_distance(shield_cyan, player_team) > 0.15
		and _color_distance(shield_cyan, enemy_team) > 0.15,
		"UI accent, player teal, enemy crimson, and shield cyan remain visually distinct."
	)

	var dimensions: Dictionary = dry_dock.get("dimensions", {}) if dry_dock.get("dimensions", {}) is Dictionary else {}
	var camera_settings: Dictionary = dry_dock.get("camera", {}) if dry_dock.get("camera", {}) is Dictionary else {}
	var limit_primitives := int(dry_dock.get("limits", {}).get("max_primitives", 0))
	_check(
		int(dry_dock.get("schema_version", 0)) == 1 and not dimensions.is_empty()
		and camera_settings.has("fov") and camera_settings.has("hero_yaw_deg") and camera_settings.has("hero_pitch_deg")
		and not dry_dock.get("materials", {}).is_empty() and not dry_dock.get("lighting", {}).is_empty()
		and limit_primitives >= 32,
		"Dry-dock config defines schema, dimensions, hero camera, materials, lighting, and a primitive cap."
	)

	var small_bounds := AABB(Vector3(-2.0, -0.5, -0.5), Vector3(4.0, 1.0, 1.0))
	var large_bounds := AABB(Vector3(-12.0, -3.0, -2.0), Vector3(24.0, 6.0, 4.0))
	var small_first: Dictionary = DryDockBuilderScript.generate(small_bounds)
	var small_second: Dictionary = DryDockBuilderScript.generate(small_bounds)
	var large_result: Dictionary = DryDockBuilderScript.generate(large_bounds)
	var small_dock_bounds: AABB = small_first.get("dock_bounds", AABB())
	var large_dock_bounds: AABB = large_result.get("dock_bounds", AABB())
	_check(
		str(small_first.get("signature", "")) == str(small_second.get("signature", ""))
		and str(small_first.get("transforms", [])) == str(small_second.get("transforms", []))
		and int(small_first.get("primitive_count", -1)) == int(small_second.get("primitive_count", -2)),
		"Dry-dock generation is deterministic for identical ship bounds."
	)
	_check(
		large_dock_bounds.size.x > small_dock_bounds.size.x
		and large_dock_bounds.size.z >= small_dock_bounds.size.z
		and int(large_result.get("counts", {}).get("cradle", 0)) > int(small_first.get("counts", {}).get("cradle", 0)),
		"Dry-dock cradle and footprint scale up with ship bounds."
	)
	_check(
		int(small_first.get("primitive_count", 0)) > 0 and int(large_result.get("primitive_count", 0)) <= limit_primitives
		and int(small_first.get("counts", {}).get("cradle", 0)) > 0
		and int(small_first.get("counts", {}).get("gantry", 0)) > 0
		and int(small_first.get("counts", {}).get("lights", 0)) >= 1
		and int(small_first.get("counts", {}).get("measurement", 0)) == 1,
		"Dry dock emits keel cradle, gantry, work lights, and measurement geometry within its primitive cap."
	)
	_check(
		small_dock_bounds.position.x <= small_bounds.position.x + 0.001
		and small_dock_bounds.position.y <= small_bounds.position.y + 0.001
		and small_dock_bounds.end.x >= small_bounds.end.x - 0.001
		and small_dock_bounds.end.y >= small_bounds.end.y - 0.001,
		"Dry-dock bounds enclose the ship's bounding box."
	)
	var capped_config := dry_dock.duplicate(true)
	(capped_config.get("limits", {}) as Dictionary)["max_primitives"] = 36
	var capped_result: Dictionary = DryDockBuilderScript.generate(large_bounds, capped_config)
	_check(
		int(capped_result.get("primitive_count", 999)) == 36,
		"Dry-dock primitive cap is enforced from data for oversized ships."
	)

	var ship_min := DryDockBuilderScript.bounds_min_from(small_bounds)
	var ship_max := DryDockBuilderScript.bounds_max_from(small_bounds)
	var dock_min := DryDockBuilderScript.bounds_min_from(small_dock_bounds)
	var dock_max := DryDockBuilderScript.bounds_max_from(small_dock_bounds)
	var combined_min := ship_min.min(dock_min)
	var combined_max := ship_max.max(dock_max)
	var aspect := 16.0 / 9.0
	var ship_fit: Dictionary = ShipyardCameraScript.compute_fit(ship_min, ship_max, aspect, Camera3D.PROJECTION_PERSPECTIVE, camera_settings)
	var combined_fit: Dictionary = ShipyardCameraScript.compute_fit(
		combined_min, combined_max, aspect, Camera3D.PROJECTION_PERSPECTIVE, camera_settings,
		float(camera_settings.get("dock_fit_padding", 1.12))
	)
	var ortho_fit: Dictionary = ShipyardCameraScript.compute_fit(
		combined_min, combined_max, aspect, Camera3D.PROJECTION_ORTHOGONAL, camera_settings,
		float(camera_settings.get("dock_fit_padding", 1.12))
	)
	var combined_radius := float(combined_fit.get("radius", 0.0))
	var perspective_distance := float(combined_fit.get("distance", 0.0))
	var limiting_half_fov := float(combined_fit.get("limiting_half_fov", 0.0))
	var ortho_size := float(ortho_fit.get("ortho_size", 0.0))
	_check(
		combined_radius > float(ship_fit.get("radius", 0.0))
		and perspective_distance > float(ship_fit.get("distance", 0.0))
		and (combined_fit.get("center", Vector3.ZERO) as Vector3).is_equal_approx((combined_min + combined_max) * 0.5),
		"Fit-to-design frames the combined ship and dry-dock bounds rather than the ship alone."
	)
	_check(
		perspective_distance * sin(limiting_half_fov) >= combined_radius - 0.001
		and ortho_size >= combined_radius * 2.0 - 0.001
		and ortho_size * aspect >= combined_radius * 2.0 - 0.001,
		"Camera fit math covers the combined bounds in both perspective and orthographic projections."
	)
	_run_adaptive_dry_dock_checks(dry_dock, shipbuilding)

func _run_adaptive_dry_dock_checks(dry_dock: Dictionary, shipbuilding: Dictionary) -> void:
	var environment: Dictionary = dry_dock.get("environment", {})
	var planet: Dictionary = environment.get("planet", {})
	var sky: Dictionary = environment.get("sky", {})
	var fixtures: Dictionary = dry_dock.get("fixtures", {})
	var work_area: Dictionary = fixtures.get("work_area", {})
	var placement: Dictionary = dry_dock.get("placement", {})
	var rig: Dictionary = dry_dock.get("rig", {})
	var keel: Dictionary = rig.get("keel_rail", {})
	var animation_duration := float(work_area.get("animation_duration", 0.0))
	_check(
		not str(dry_dock.get("model_id", "")).is_empty()
		and float(planet.get("radius", 0.0)) > 0.0
		and not sky.is_empty()
		and not rig.is_empty() and not keel.is_empty()
		and animation_duration >= 0.3 and animation_duration <= 0.5
		and not placement.get("colors", {}).is_empty()
		and not dry_dock.get("camera", {}).is_empty()
		and not dry_dock.get("lighting", {}).is_empty(),
		"Dry-dock data parses cleanly with environment, rig, fixture, placement, and camera fields."
	)

	var known_design := ShipDesignScript.from_dict({
		"version": 2,
		"design_id": "dock_probe",
		"name": "Dock Probe",
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [
			{"id": "n000", "pos": [0.0, 0.0, 0.0]},
			{"id": "n001", "pos": [3.0, 0.0, 0.0]},
			{"id": "n002", "pos": [6.0, 0.0, 0.0]},
			{"id": "n003", "pos": [3.0, 2.0, 1.0]}
		],
		"edges": [
			{"id": "e001", "a": "n000", "b": "n001", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0},
			{"id": "e002", "a": "n001", "b": "n002", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0}
		],
		"panels": [],
		"modules": [],
		"fatigue": {}
	}, shipbuilding)
	var extraction: Dictionary = DryDockBuilderScript.extract_ship_bounds(known_design, shipbuilding)
	var extracted_bounds: AABB = extraction.get("bounds", AABB())
	var spine: Dictionary = extraction.get("spine", {})
	var spine_start: Vector3 = spine.get("start", Vector3.ZERO)
	var spine_end: Vector3 = spine.get("end", Vector3.ZERO)
	_check(
		extracted_bounds.position.is_equal_approx(Vector3(-0.18, -0.18, -0.18))
		and extracted_bounds.size.is_equal_approx(Vector3(6.36, 2.36, 1.36))
		and int(spine.get("edge_count", 0)) == 2
		and str(spine.get("source", "")) == "keel_beam"
		and spine_start.is_equal_approx(Vector3(0.0, 0.0, 0.0))
		and spine_end.is_equal_approx(Vector3(6.0, 0.0, 0.0)),
		"Ship AABB and keel-spine extraction produce deterministic extents for a known blueprint."
	)

	var small_bounds := AABB(Vector3(-2.0, -0.5, -0.25), Vector3(4.0, 1.0, 0.5))
	var medium_bounds := AABB(Vector3(-4.0, -1.0, -0.4), Vector3(8.0, 2.0, 0.8))
	var large_bounds := AABB(Vector3(-7.0, -1.5, -0.5), Vector3(14.0, 3.0, 1.0))
	var bounds_cases := [small_bounds, medium_bounds, large_bounds]
	var plans: Array[Dictionary] = []
	var deterministic := true
	var placement_valid := true
	var inside_rail_limits := true
	var model_constant := true
	var rig_bounds_constant := true
	var expected_model := str(dry_dock.get("model_id", ""))
	var expected_rig_bounds: AABB = DryDockBuilderScript.get_rig_bounds()
	var rail_center := DryDockBuilderScript.config_vector3(keel, "center", "dry_dock.rig.keel_rail")
	var rail_size := DryDockBuilderScript.config_vector3(keel, "size", "dry_dock.rig.keel_rail")
	var rail_min_x := rail_center.x - rail_size.x * 0.5
	var rail_max_x := rail_center.x + rail_size.x * 0.5
	var cradle_counts: Array[int] = []
	for bounds_value in bounds_cases:
		var bounds: AABB = bounds_value
		var first: Dictionary = DryDockBuilderScript.solve_fixtures(bounds)
		var second: Dictionary = DryDockBuilderScript.solve_fixtures(bounds)
		plans.append(first)
		cradle_counts.append(int(first.get("counts", {}).get("cradle", 0)))
		deterministic = deterministic \
			and str(first.get("signature", "")) == str(second.get("signature", "")) \
			and int(first.get("primitive_count", -1)) == int(second.get("primitive_count", -2))
		model_constant = model_constant \
			and str(first.get("model_id", "")) == expected_model \
			and str(second.get("model_id", "")) == expected_model
		var plan_rig: AABB = first.get("rig_bounds", AABB())
		rig_bounds_constant = rig_bounds_constant \
			and plan_rig.position.is_equal_approx(expected_rig_bounds.position) \
			and plan_rig.size.is_equal_approx(expected_rig_bounds.size)
		var all_fixtures: Array = first.get("fixtures", [])
		var clamp_clearance := float(fixtures.get("clamps", {}).get("clearance", 0.0))
		var cradle_clearance := float(fixtures.get("cradle", {}).get("clearance", 0.0))
		for index_a in range(all_fixtures.size()):
			var fixture_a: Dictionary = all_fixtures[index_a]
			var rail_x := float(fixture_a.get("rail_x", INF))
			inside_rail_limits = inside_rail_limits and rail_x >= rail_min_x - 0.001 and rail_x <= rail_max_x + 0.001
			var pose_a: Dictionary = fixture_a.get("pose", {})
			var kind := str(fixture_a.get("kind", ""))
			if kind == "cradle":
				var pad_center: Vector3 = pose_a.get("pad_center", Vector3.ZERO)
				placement_valid = placement_valid and pad_center.y < bounds.position.y - cradle_clearance
			elif kind == "clamp":
				var grip: Vector3 = pose_a.get("grip", Vector3.ZERO)
				placement_valid = placement_valid and absf(grip.z) >= maxf(absf(bounds.position.z), absf(bounds.end.z)) + clamp_clearance
			elif kind == "end_brace":
				var plate_center: Vector3 = pose_a.get("plate_center", Vector3.ZERO)
				placement_valid = placement_valid and (
					plate_center.x < bounds.position.x - 0.1 or plate_center.x > bounds.end.x + 0.1
				)
			for index_b in range(index_a + 1, all_fixtures.size()):
				var fixture_b: Dictionary = all_fixtures[index_b]
				if str(fixture_b.get("kind", "")) != kind or str(fixture_b.get("side", "")) != str(fixture_a.get("side", "")):
					continue
				var grip_a := _fixture_anchor(fixture_a)
				var grip_b := _fixture_anchor(fixture_b)
				placement_valid = placement_valid and grip_a.distance_to(grip_b) > 0.05
	_check(
		deterministic and model_constant and rig_bounds_constant,
		"Fixture placement is deterministic and the same fixed dock model and rig bounds serve every ship size."
	)
	_check(
		placement_valid and inside_rail_limits and cradle_counts[0] < cradle_counts[2],
		"Adaptive cradles, clamps, and end stops stay non-overlapping, clear of the hull, and inside rail limits."
	)

	var shaping_bounds := AABB(Vector3(-5.0, -1.0, -3.0), Vector3(10.0, 2.0, 6.0))
	var shaping_input := {
		"bounds": shaping_bounds,
		"min": shaping_bounds.position,
		"max": shaping_bounds.end,
		"center": shaping_bounds.get_center(),
		"extents": shaping_bounds.size,
		"geometry": [
			{"aabb": AABB(Vector3(-4.5, -0.8, -0.5), Vector3(9.0, 1.0, 1.0)), "structural": true},
			{"aabb": AABB(Vector3(-3.0, -0.4, -1.4), Vector3(0.6, 0.8, 2.8)), "structural": true},
			{"aabb": AABB(Vector3(-0.4, -0.4, -2.1), Vector3(0.8, 0.8, 4.2)), "structural": true},
			{"aabb": AABB(Vector3(2.4, -0.4, -0.9), Vector3(0.6, 0.8, 1.8)), "structural": true}
		]
	}
	var shaping_plan: Dictionary = DryDockBuilderScript.solve_fixtures(shaping_input)
	var shaping_clear := true
	var shaping_monotonic := true
	var shaping_contact_outside := true
	var contact_by_station: Dictionary = {}
	var shaping_clamp_cfg: Dictionary = fixtures.get("clamps", {})
	var shaping_clearance := float(shaping_clamp_cfg.get("clearance", 0.0))
	var shaping_jaw := DryDockBuilderScript.config_vector3(shaping_clamp_cfg, "jaw_size", "dry_dock.fixtures.clamps")
	for raw_fixture in shaping_plan.get("fixtures", []):
		if not (raw_fixture is Dictionary):
			continue
		var fixture: Dictionary = raw_fixture
		if str(fixture.get("kind", "")) != "clamp":
			continue
		var side := float(fixture.get("side", 1.0))
		var pose: Dictionary = fixture.get("clamped", {})
		var base: Vector3 = pose.get("base", Vector3.ZERO)
		var elbow: Vector3 = pose.get("elbow", Vector3.ZERO)
		var grip: Vector3 = pose.get("grip", Vector3.ZERO)
		shaping_clear = shaping_clear and bool(fixture.get("clamped_path_clear", false))
		shaping_monotonic = shaping_monotonic \
			and (base.z - elbow.z) * side >= -0.001 \
			and (elbow.z - grip.z) * side >= -0.001
		var contact_z := float(fixture.get("contact_z", 0.0))
		shaping_contact_outside = shaping_contact_outside \
			and absf(grip.z) - absf(contact_z) >= shaping_clearance + shaping_jaw.z * 0.5 - 0.01
		contact_by_station[int(fixture.get("station_index", -1))] = absf(contact_z)
	var shaping_profile := absf(float(contact_by_station.get(0, 0.0)) - 1.4) <= 0.12 \
		and absf(float(contact_by_station.get(1, 0.0)) - 2.1) <= 0.12 \
		and absf(float(contact_by_station.get(2, 0.0)) - 0.9) <= 0.12
	_check(
		shaping_clear and shaping_monotonic and shaping_contact_outside and shaping_profile
		and int(shaping_plan.get("geometry_box_count", 0)) == 4,
		"Clamp jaws follow local ship cross-sections and articulated arms stay monotonic and collision-free."
	)

	var retract_config := dry_dock.duplicate(true)
	(retract_config.get("fixtures", {}).get("work_area", {}) as Dictionary)["retract_radius"] = 100.0
	var retracted_plan: Dictionary = DryDockBuilderScript.solve_fixtures(
		large_bounds, retract_config, {"active": true, "point": Vector3.ZERO}
	)
	var retracted_clear := true
	var retracted_all := true
	var retracted_fixtures: Array = retracted_plan.get("fixtures", [])
	for raw_fixture in retracted_fixtures:
		var fixture: Dictionary = raw_fixture
		retracted_all = retracted_all and bool(fixture.get("is_retracted", false))
		var retracted_pose: Dictionary = fixture.get("pose", {})
		var kind := str(fixture.get("kind", ""))
		if kind == "cradle":
			var pad_center: Vector3 = retracted_pose.get("pad_center", Vector3.ZERO)
			retracted_clear = retracted_clear and pad_center.y < large_bounds.position.y - 0.5
		elif kind == "clamp":
			var grip: Vector3 = retracted_pose.get("grip", Vector3.ZERO)
			retracted_clear = retracted_clear and absf(grip.z) > large_bounds.end.z + 0.5
		elif kind == "end_brace":
			var plate_center: Vector3 = retracted_pose.get("plate_center", Vector3.ZERO)
			retracted_clear = retracted_clear and (
				plate_center.x < large_bounds.position.x - 0.5 or plate_center.x > large_bounds.end.x + 0.5
			)
		var rail_x := float(retracted_pose.get("rail_point", Vector3(INF, 0.0, 0.0)).x if kind != "clamp" else retracted_pose.get("base", Vector3(INF, 0.0, 0.0)).x)
		inside_rail_limits = inside_rail_limits and rail_x >= rail_min_x - 0.001 and rail_x <= rail_max_x + 0.001
	_check(
		retracted_all and retracted_clear and inside_rail_limits,
		"Retracted fixtures remain inside rail limits and move clear of the ship hull."
	)

func _fixture_anchor(fixture: Dictionary) -> Vector3:
	var pose: Dictionary = fixture.get("pose", {})
	match str(fixture.get("kind", "")):
		"cradle":
			return pose.get("pad_center", Vector3.ZERO)
		"clamp":
			return pose.get("grip", Vector3.ZERO)
		"end_brace":
			return pose.get("plate_center", Vector3.ZERO)
	return Vector3.ZERO

func _is_valid_hex_color(value: String) -> bool:
	if not value.begins_with("#") or (value.length() != 7 and value.length() != 9):
		return false
	var digits := "0123456789abcdefABCDEF"
	for index in range(1, value.length()):
		if digits.find(value[index]) < 0:
			return false
	return true

func _is_blue_dominant(value: Color, margin: float) -> bool:
	return value.b > maxf(value.r, value.g) + margin

func _palette_color(colors: Dictionary, token: String) -> Color:
	return Color.from_string(str(colors.get(token, "#ff00ff")), Color.MAGENTA)

func _color_distance(first: Color, second: Color) -> float:
	return Vector3(first.r, first.g, first.b).distance_to(Vector3(second.r, second.g, second.b))

func _collect_palette_refs(value, refs: Array[String]) -> void:
	if value is Dictionary:
		for raw_child in (value as Dictionary).values():
			_collect_palette_refs(raw_child, refs)
	elif value is Array:
		for raw_child in value:
			_collect_palette_refs(raw_child, refs)
	elif value is String and str(value).begins_with("palette:"):
		refs.append(str(value).trim_prefix("palette:"))

func _collect_hex_literals(value, findings: Array[String]) -> void:
	if value is Dictionary:
		for raw_child in (value as Dictionary).values():
			_collect_hex_literals(raw_child, findings)
	elif value is Array:
		for raw_child in value:
			_collect_hex_literals(raw_child, findings)
	elif value is String and str(value).begins_with("#"):
		findings.append(str(value))

func _find_raw_script_colors(root_paths: Array[String]) -> Array[String]:
	var files: Array[String] = []
	for root_path in root_paths:
		_collect_gd_files(root_path, files)
	var hex_pattern := RegEx.new()
	hex_pattern.compile("#[0-9a-fA-F]{6}")
	var named_pattern := RegEx.new()
	named_pattern.compile("Color\\.[A-Z_]{2,}")
	var findings: Array[String] = []
	for file_path in files:
		if not FileAccess.file_exists(file_path):
			continue
		var lines := FileAccess.get_file_as_string(file_path).split("\n")
		for index in range(lines.size()):
			var line := str(lines[index])
			if line.contains("Color(") or hex_pattern.search(line) != null or named_pattern.search(line) != null:
				findings.append("%s:%d" % [file_path, index + 1])
	return findings

func _collect_gd_files(directory_path: String, output: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	for raw_file in directory.get_files():
		var file_name := str(raw_file)
		if file_name.ends_with(".gd"):
			output.append(directory_path.path_join(file_name))
	for raw_directory in directory.get_directories():
		var child_name := str(raw_directory)
		if not child_name.begins_with("."):
			_collect_gd_files(directory_path.path_join(child_name), output)

func _run_graph_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	_check(int(shipbuilding.get("schema_version", 0)) == 4, "Shipbuilding data declares schema version 4.")
	var budget_k: Dictionary = MaterialLibraryScript.get_hull_budget("kestrel_corvette", shipbuilding)
	var budget_b: Dictionary = MaterialLibraryScript.get_hull_budget("bastion_frigate", shipbuilding)
	var budget_l: Dictionary = MaterialLibraryScript.get_hull_budget("leviathan_destroyer", shipbuilding)
	_check(
		int(budget_k.get("legacy_slots", 0)) == 8
		and int(budget_b.get("legacy_slots", 0)) == 14
		and int(budget_l.get("legacy_slots", 0)) == 22,
		"Hull budgets preserve the 8/14/22 legacy slot counts."
	)
	_check(
		int(budget_k.get("max_nodes", 0)) < int(budget_b.get("max_nodes", 0))
		and int(budget_b.get("max_nodes", 0)) < int(budget_l.get("max_nodes", 0))
		and int(budget_k.get("max_edges", 0)) < int(budget_b.get("max_edges", 0))
		and int(budget_b.get("max_edges", 0)) < int(budget_l.get("max_edges", 0)),
		"Hull budgets scale graph complexity by class."
	)

	var available_materials: Dictionary = MaterialLibraryScript.get_materials(shipbuilding, false)
	var all_materials: Dictionary = MaterialLibraryScript.get_materials(shipbuilding, true)
	_check(available_materials.size() == 2 and available_materials.has("steel") and available_materials.has("aluminum"), "Only steel and aluminum are exposed to the builder.")
	var titanium: Dictionary = all_materials.get("titanium", {})
	var composite: Dictionary = all_materials.get("composite", {})
	_check(
		not titanium.is_empty() and not bool(titanium.get("available", true))
		and not composite.is_empty() and not bool(composite.get("available", true)),
		"Titanium and composite remain reserved data rows."
	)

	var steel_i: Dictionary = MaterialLibraryScript.effective_girder("i_beam", "steel", shipbuilding)
	var aluminum_i: Dictionary = MaterialLibraryScript.effective_girder("i_beam", "aluminum", shipbuilding)
	var aluminum_material: Dictionary = MaterialLibraryScript.get_material("aluminum", shipbuilding)
	_check(absf(float(aluminum_i.get("mass_per_length", 0.0)) - float(steel_i.get("mass_per_length", 0.0)) * float(aluminum_material.get("mass_multiplier", 0.0))) < 0.0001, "Aluminum girder mass derives from girder mass per length times material mass multiplier.")
	_check(absf(float(aluminum_i.get("strength_rating", 0.0)) - float(steel_i.get("strength_rating", 0.0)) * float(aluminum_material.get("strength_multiplier", 0.0))) < 0.01, "Aluminum girder strength derives from girder rating times material strength multiplier.")
	_check(absf(float(aluminum_i.get("stiffness", 0.0)) - float(steel_i.get("stiffness", 0.0)) * float(aluminum_material.get("stiffness_multiplier", 0.0))) < 0.0001, "Aluminum girder stiffness derives from girder stiffness times material stiffness multiplier.")
	_check(float(aluminum_i.get("cost_per_length", 0.0)) < float(steel_i.get("cost_per_length", 0.0)), "Aluminum is cheaper per length than steel.")

	var length_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 4.0, 0.0)],
		[_edge_record("e000", "core", "n001", "aluminum", "truss_strut")]
	)
	var length_load: Dictionary = LoadSolverScript.solve(length_graph, components, shipbuilding, combat)
	var length_edge: Dictionary = _find_edge_result(length_load, "e000")
	var aluminum_truss: Dictionary = MaterialLibraryScript.effective_girder("truss_strut", "aluminum", shipbuilding)
	_check(absf(float(length_edge.get("mass", 0.0)) - 4.0 * float(aluminum_truss.get("mass_per_length", 0.0))) < 0.0001, "Solver girder mass is length times material-adjusted girder mass.")

	var snap_graph = SkeletonGraphScript.new(shipbuilding)
	snap_graph.add_node(Vector3.ZERO, "core")
	var snapped_edge: Dictionary = snap_graph.add_edge("core", snap_graph.add_node(Vector3(4.0, 0.0, 0.0))["id"], "aluminum", "truss_strut")
	_check(absf(float(snapped_edge.get("section_rating", 0.0)) - float(aluminum_truss.get("strength_rating", 0.0))) < 0.01, "Edge section rating stores the material-adjusted girder strength.")

	for raw_hull in hulls:
		var hull: Dictionary = raw_hull
		var hull_id := str(hull.get("id", ""))
		var blueprint: Dictionary = BlueprintSerializerScript.create_default_blueprint(hull_id, hull, components, shipbuilding)
		var design = ShipDesignScript.from_dict(blueprint, shipbuilding)
		var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
		var validation: Dictionary = ShipCalculatorScript.validate_graph(hull, stats, design, shipbuilding)
		_check(
			bool(stats.get("graph_mode", false)) and float(stats.get("mass", 0.0)) > 0.0
			and float(stats.get("installed_thrust", 0.0)) > 0.0
			and _validation_has_warning(validation, "No powered weapons online"),
			"%s stock hull calculates through the graph pipeline with unrouted modules offline and installed totals retained." % hull_id)
		_check(bool(validation.get("valid", false)), "%s stock graph blueprint validates." % hull_id)
	var empty_design = ShipDesignScript.from_dict(BlueprintSerializerScript.create_empty_blueprint("kestrel_corvette", shipbuilding), shipbuilding)
	var empty_stats: Dictionary = ShipCalculatorScript.calculate_design(hulls[0], empty_design, components, combat, shipbuilding)
	var empty_validation: Dictionary = ShipCalculatorScript.validate_graph(hulls[0], empty_stats, empty_design, shipbuilding)
	_check(empty_design.nodes.size() == 1 and str(empty_design.nodes[0].get("id", "")) == "core", "New skeleton starts with only the core node.")
	_check(not bool(empty_validation.get("valid", true)), "Core-only skeleton is blocked until engines are installed.")

	var snapped := SkeletonGraphScript.snap_position(Vector3(0.74, -0.26, 0.24), 0.5, 4)
	_check(snapped.distance_to(Vector3(0.5, -0.5, 0.0)) < 0.00001, "Grid snapping quantizes each axis to the configured grid unit.")
	var snap_design_graph = SkeletonGraphScript.new(shipbuilding)
	snap_design_graph.add_node(Vector3(0.01, 0.01, 0.01), "core")
	var snapped_node: Dictionary = snap_design_graph.add_node(Vector3(1.26, 0.74, -0.24))
	var snapped_pos: Array = snapped_node.get("pos", [])
	_check(str(snapped_node.get("id", "")) == "n001" and absf(float(snapped_pos[0]) - 1.5) < 0.00001 and absf(float(snapped_pos[1]) - 0.5) < 0.00001 and absf(float(snapped_pos[2])) < 0.00001, "Graph nodes snap to deterministic grid coordinates on add.")

	var ion: Dictionary = components.get("ion_drive", {})
	var ion_mass := float(ion.get("mass", 0.0))
	var ion_thrust := float(ion.get("thrust", 0.0))
	var axial_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0)],
		[_edge_record("e000", "core", "n001", "steel", "i_beam")],
		[],
		[{"id": "m000", "node": "n001", "type": "ion_drive", "normal": [1.0, 0.0, 0.0]}]
	)
	var axial_load: Dictionary = LoadSolverScript.solve(axial_graph, components, shipbuilding, combat)
	var axial_edge: Dictionary = _find_edge_result(axial_load, "e000")
	var axial_expected_mass := 2.0 * float(steel_i.get("mass_per_length", 0.0)) + ion_mass
	_check(absf(float(axial_load.get("total_mass", 0.0)) - axial_expected_mass) < 0.001, "Total mass sums girder, panel, and module masses.")
	_check(absf(float(axial_edge.get("axial_load", 0.0)) - ion_thrust) < 0.01, "Axial solver load matches thrust carried by a straight beam.")
	_check(absf(float(axial_edge.get("bending_moment", 0.0))) < 0.001, "Pure axial thrust produces zero beam bending moment.")
	_check(absf(float(axial_edge.get("stress_ratio", 0.0)) - ion_thrust / float(steel_i.get("section_area", 1.0)) / float(steel_i.get("strength_rating", 1.0))) < 0.0001, "Axial stress ratio uses load over section area and material strength.")

	var bend_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0), _node_record("n002", 2.0, 2.0)],
		[_edge_record("e000", "core", "n001", "steel", "i_beam"), _edge_record("e001", "n001", "n002", "steel", "i_beam")],
		[],
		[{"id": "m000", "node": "n002", "type": "ion_drive", "normal": [0.0, 1.0, 0.0]}]
	)
	var bend_load: Dictionary = LoadSolverScript.solve(bend_graph, components, shipbuilding, combat)
	var bend_root_edge: Dictionary = _find_edge_result(bend_load, "e000")
	var bend_leg_edge: Dictionary = _find_edge_result(bend_load, "e001")
	var member_mass := 2.0 * float(steel_i.get("mass_per_length", 0.0))
	var bend_total_mass := 2.0 * member_mass + ion_mass
	var bend_accel := ion_thrust / bend_total_mass
	var expected_root_com_x := (2.0 * ion_mass + 2.0 * member_mass + 1.0 * member_mass) / bend_total_mass
	var expected_bending := ion_thrust * expected_root_com_x
	_check(absf(float(bend_root_edge.get("axial_load", 0.0))) < 0.01 and absf(float(bend_root_edge.get("transverse_force", 0.0)) - ion_thrust) < 0.01, "Force decomposition isolates transverse load on a side-thrust arm.")
	_check(absf(float(bend_root_edge.get("lever_arm", 0.0)) - expected_root_com_x) < 0.001 and absf(float(bend_root_edge.get("bending_moment", 0.0)) - expected_bending) < 0.01, "Bending moment equals transverse force times parent-referenced lever arm.")
	_check(absf(float(bend_leg_edge.get("axial_load", 0.0)) - bend_accel * (ion_mass + member_mass)) < 0.01 and absf(float(bend_leg_edge.get("bending_moment", 0.0))) < 0.001, "Downstream subtree mass feeds each connected girder in the rooted tree.")

	var multi_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0), _node_record("n002", 0.0, 2.0)],
		[_edge_record("e000", "core", "n001"), _edge_record("e001", "core", "n002")],
		[],
		[
			{"id": "m000", "node": "n001", "type": "ion_drive", "normal": [1.0, 0.0, 0.0]},
			{"id": "m001", "node": "n002", "type": "ion_drive", "normal": [0.0, 1.0, 0.0]}
		]
	)
	var multi_load: Dictionary = LoadSolverScript.solve(multi_graph, components, shipbuilding, combat)
	var multi_expected_mass := 2.0 * member_mass + 2.0 * ion_mass
	var multi_expected_thrust := Vector3(ion_thrust, ion_thrust, 0.0)
	_check(multi_load.get("thrust_sources", []).size() == 2 and (multi_load.get("total_thrust_vector", Vector3.ZERO) as Vector3).distance_to(multi_expected_thrust) < 0.01, "Multiple thrust sources superpose as body-frame vectors.")
	_check((multi_load.get("acceleration", Vector3.ZERO) as Vector3).distance_to(multi_expected_thrust / multi_expected_mass) < 0.0001, "Resultant acceleration equals superposed thrust divided by total mass.")

	var warp: Dictionary = components.get("warp_drive", {})
	var torque_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 0.0, 4.0)],
		[_edge_record("e000", "core", "n001")],
		[],
		[{"id": "m000", "node": "n001", "type": "warp_drive", "normal": [1.0, 0.0, 0.0]}]
	)
	var torque_load: Dictionary = LoadSolverScript.solve(torque_graph, components, shipbuilding, combat)
	var torque_limit := float(shipbuilding.get("physics", {}).get("torque_warning_threshold", 0.0))
	_check(float(torque_load.get("torque_magnitude", 0.0)) > torque_limit and _warnings_contain(torque_load, "net torque"), "Offset thrust flags a net-torque warning.")
	_check(not torque_load.get("off_axis_engines", []).has("m000"), "A forward-facing offset engine is flagged for torque, not off-axis angle.")

	var over_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 8.0, 0.0), _node_record("n002", 8.0, 8.0)],
		[
			_edge_record("e000", "core", "n001", "aluminum", "cross_brace"),
			_edge_record("e001", "n001", "n002", "aluminum", "cross_brace")
		],
		[],
		[
			{"id": "m000", "node": "n002", "type": "warp_drive", "normal": [0.0, 1.0, 0.0]},
			{"id": "m001", "node": "core", "type": "antimatter_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m002", "node": "core", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]}
		]
	)
	var over_stats: Dictionary = ShipCalculatorScript.calculate_graph(hulls[0], over_graph, components, combat, shipbuilding)
	var over_validation: Dictionary = ShipCalculatorScript.validate_graph(hulls[0], over_stats, over_graph, shipbuilding)
	var over_load: Dictionary = over_stats.get("load_result", {})
	_check(over_load.get("overstressed_edges", []).has("e000") and float(over_load.get("max_stress_ratio", 0.0)) > 1.0, "A long aluminum cantilever produces an overstressed girder.")
	_check(_warnings_contain(over_load, "Overstressed girder e000") and over_load.get("off_axis_engines", []).has("m000"), "Overstress and off-axis engine mounts surface as actionable warnings.")
	_check(bool(over_validation.get("valid", false)) and _validation_has_warning(over_validation, "Overstressed girder e000"), "Overstressed girders warn without blocking launch.")

	_run_graph_structure_checks(hulls, components, combat, shipbuilding)
	_run_structural_combat_checks(hulls, components, combat, shipbuilding)
	_run_impact_fx_checks(hulls, components, combat, shipbuilding)

func _run_graph_structure_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var disconnected_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0), _node_record("n002", 0.0, 2.0), _node_record("n003", 0.0, 4.0)],
		[_edge_record("e000", "core", "n001"), _edge_record("e001", "n002", "n003")]
	)
	var connectivity: Dictionary = ConnectivityCheckerScript.analyze(disconnected_graph, shipbuilding)
	var orphan_nodes: Array = connectivity.get("orphan_nodes", [])
	var orphan_edges: Array = connectivity.get("orphan_edges", [])
	_check(not bool(connectivity.get("connected", true)), "BFS rejects a graph with a detached component.")
	_check(orphan_nodes.size() == 2 and str(orphan_nodes[0]) == "n002" and str(orphan_nodes[1]) == "n003", "Connectivity reports orphaned node IDs in sorted order.")
	_check(orphan_edges.size() == 1 and str(orphan_edges[0]) == "e001", "Connectivity reports edges inside detached components.")
	var connected_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0)],
		[_edge_record("e000", "core", "n001")]
	)
	var connected_result: Dictionary = ConnectivityCheckerScript.analyze(connected_graph, shipbuilding)
	_check(bool(connected_result.get("connected", false)) and connected_result.get("orphan_nodes", []).is_empty() and connected_result.get("orphan_edges", []).is_empty(), "BFS accepts a graph connected to the core node.")

	var blocked_graph := _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0), _node_record("n002", 0.0, 2.0), _node_record("n003", 0.0, 4.0)],
		[_edge_record("e000", "core", "n001"), _edge_record("e001", "n002", "n003")],
		[],
		[
			{"id": "m000", "node": "core", "type": "antimatter_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m001", "node": "core", "type": "warp_drive", "normal": [1.0, 0.0, 0.0]}
		]
	)
	var blocked_stats: Dictionary = ShipCalculatorScript.calculate_graph(hulls[0], blocked_graph, components, combat, shipbuilding)
	var blocked_validation: Dictionary = ShipCalculatorScript.validate_graph(hulls[0], blocked_stats, blocked_graph, shipbuilding)
	_check(not bool(blocked_validation.get("valid", true)), "Disconnected components block launch validation.")
	_check(_validation_has_error(blocked_validation, "Disconnected structure") and _validation_has_error(blocked_validation, "n002") and _validation_has_error(blocked_validation, "n003"), "Disconnected validation identifies the orphaned nodes.")

	var raw_blueprint := {
		"version": 2,
		"hull_class": "kestrel_corvette",
		"grid_unit": 0.5,
		"nodes": [
			{"id": "n002", "pos": [1.23456, -0.00001, 0.0]},
			{"id": "core", "pos": [0.0, 0.0, 0.0]}
		],
		"edges": [
			{
				"id": "e001", "a": "core", "b": "n002", "material": "aluminum",
				"girder_type": "truss_strut", "section_rating": 999999.123456
			}
		],
		"panels": [
			{"id": "p001", "edge": "e001", "face": "+Z", "material": "steel", "thickness": 0.123456}
		],
		"modules": [
			{"id": "m001", "node": "n002", "type": "ion_drive", "normal": "+x"}
		],
		"fatigue": {"e001": 0.123456, "core": 0.00001}
	}
	var canonical: Dictionary = BlueprintSerializerScript.to_dict(raw_blueprint, shipbuilding)
	var required_keys := ["version", "hull_class", "grid_unit", "nodes", "edges", "panels", "modules", "links", "fatigue"]
	var schema_keys_ok := canonical.size() == required_keys.size()
	for key in required_keys:
		schema_keys_ok = schema_keys_ok and canonical.has(key)
	_check(schema_keys_ok and int(canonical.get("version", 0)) == 4, "Blueprint v4 serializes the exact required top-level schema.")
	var canonical_nodes: Array = canonical.get("nodes", [])
	var canonical_edges: Array = canonical.get("edges", [])
	var canonical_panels: Array = canonical.get("panels", [])
	var canonical_modules: Array = canonical.get("modules", [])
	var canonical_fatigue: Dictionary = canonical.get("fatigue", {})
	var node_two_pos: Array = (canonical_nodes[1] as Dictionary).get("pos", []) if canonical_nodes.size() > 1 else []
	_check(canonical_nodes.size() == 2 and str((canonical_nodes[0] as Dictionary).get("id", "")) == "core", "Blueprint serializer sorts nodes by stable ID.")
	_check(node_two_pos.size() == 3 and absf(float(node_two_pos[0]) - 1.2346) < 0.000001 and absf(float(node_two_pos[1])) < 0.000001, "Blueprint serializer rounds node coordinates to fixed precision.")
	_check(absf(float((canonical_edges[0] as Dictionary).get("section_rating", 0.0)) - 999999.1235) < 0.0001, "Blueprint serializer rounds edge section ratings to fixed precision.")
	_check(str((canonical_panels[0] as Dictionary).get("face", "")) == "+z" and absf(float((canonical_panels[0] as Dictionary).get("thickness", 0.0)) - 0.1235) < 0.0001, "Blueprint serializer canonicalizes panel faces and thickness.")
	var module_normal: Array = (canonical_modules[0] as Dictionary).get("normal", [])
	_check(module_normal.size() == 3 and absf(float(module_normal[0]) - 1.0) < 0.0001, "Blueprint serializer preserves hardpoint mount orientation.")
	var fatigue_keys: Array = canonical_fatigue.keys()
	_check(fatigue_keys.size() == 2 and str(fatigue_keys[0]) == "core" and absf(float(canonical_fatigue.get("e001", 0.0)) - 0.1235) < 0.0001, "Blueprint serializer sorts fatigue IDs and rounds values.")
	var first_json: String = BlueprintSerializerScript.stringify(canonical, true, shipbuilding)
	var second_json: String = BlueprintSerializerScript.stringify(canonical, true, shipbuilding)
	var round_design = ShipDesignScript.from_dict(canonical, shipbuilding)
	var round_json: String = BlueprintSerializerScript.stringify(round_design, true, shipbuilding)
	_check(first_json == second_json and first_json == round_json, "Blueprint v4 serialization is deterministic across a round trip.")

	var legacy_payload := {
		"version": 1,
		"design_id": "legacy_bastion",
		"name": "Legacy Bastion",
		"hull_id": "bastion_frigate",
		"assignments": {
			"reactor_0": "fusion_core",
			"engine_0": "plasma_drive",
			"engine_1": "plasma_drive"
		}
	}
	var migrated_design = ShipDesignScript.from_dict(legacy_payload, shipbuilding)
	var migrated_types: Dictionary = {}
	for module in migrated_design.modules:
		migrated_types[str(module.get("type", ""))] = true
	_check(int(migrated_design.version) == 4 and migrated_design.hull_id == "bastion_frigate" and migrated_design.name == "Legacy Bastion", "Legacy v1 blueprint migrates to a v4 graph design with identity preserved.")
	_check(migrated_design.nodes.size() > 1 and migrated_design.edges.size() > 0 and migrated_types.has("fusion_core") and migrated_types.has("plasma_drive"), "Legacy v1 assignments migrate onto a default skeleton with module mounts.")
	var migrated_stats: Dictionary = ShipCalculatorScript.calculate_design(hulls[1], migrated_design, components, combat, shipbuilding)
	_check(int(migrated_stats.get("engine_count", 0)) == 2 and absf(float(migrated_stats.get("power_generated", 0.0)) - 82.0) < 0.01, "Migrated v1 loadout evaluates through graph-driven stats.")
	var migrated_v2: Dictionary = BlueprintSerializerScript.to_dict(migrated_design, shipbuilding)
	_check(int(migrated_v2.get("version", 0)) == 4 and migrated_v2.has("nodes") and migrated_v2.has("fatigue"), "Migrated design saves back as blueprint v4.")

	var outer_nodes := [
		_node_record("core", 0.0, 0.0), _node_record("n001", 4.0, 0.0),
		_node_record("n002", 4.0, 2.0), _node_record("n003", 0.0, 2.0)
	]
	var outer_edges := [
		_edge_record("e000", "core", "n001", "steel", "i_beam"),
		_edge_record("e001", "n001", "n002", "steel", "i_beam"),
		_edge_record("e002", "n002", "n003", "steel", "i_beam"),
		_edge_record("e003", "n003", "core", "steel", "i_beam")
	]
	var outer_panels := [
		{"id": "p000", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.1},
		{"id": "p001", "edge": "e002", "face": "+z", "material": "steel", "thickness": 0.1}
	]
	var single_hull := _graph_source(outer_nodes, outer_edges, outer_panels)
	var double_nodes: Array = outer_nodes.duplicate(true)
	double_nodes.append_array([
		_node_record("n004", 1.0, 0.5), _node_record("n005", 3.0, 0.5),
		_node_record("n006", 3.0, 1.5), _node_record("n007", 1.0, 1.5)
	])
	var double_edges: Array = outer_edges.duplicate(true)
	double_edges.append_array([
		_edge_record("e004", "n004", "n005", "steel", "i_beam"),
		_edge_record("e005", "n005", "n006", "steel", "i_beam"),
		_edge_record("e006", "n006", "n007", "steel", "i_beam"),
		_edge_record("e007", "n007", "n004", "steel", "i_beam"),
		_edge_record("e008", "core", "n004", "steel", "truss_strut")
	])
	var double_panels: Array = outer_panels.duplicate(true)
	double_panels.append_array([
		{"id": "p002", "edge": "e004", "face": "+z", "material": "steel", "thickness": 0.1},
		{"id": "p003", "edge": "e006", "face": "+z", "material": "steel", "thickness": 0.1}
	])
	var double_hull := _graph_source(double_nodes, double_edges, double_panels)
	var single_stats: Dictionary = ShipCalculatorScript.calculate_graph(hulls[0], single_hull, components, combat, shipbuilding)
	var double_stats: Dictionary = ShipCalculatorScript.calculate_graph(hulls[0], double_hull, components, combat, shipbuilding)
	var unit_panel: Dictionary = MaterialLibraryScript.panel_properties("steel", 0.1, 1.0, shipbuilding)
	var expected_single_armor := 8.0 * float(unit_panel.get("armor", 0.0))
	var expected_double_armor := 12.0 * float(unit_panel.get("armor", 0.0))
	_check(int(single_stats.get("panel_count", 0)) == 2 and int(double_stats.get("panel_count", 0)) == 4, "Double hull adds an inner plated girder ring.")
	_check(absf(float(single_stats.get("armor_by_facing", {}).get("starboard", 0.0)) - expected_single_armor) < 0.01, "Single hull plating maps +Z panels to starboard armor.")
	_check(absf(float(double_stats.get("armor_by_facing", {}).get("starboard", 0.0)) - expected_double_armor) < 0.01 and float(double_stats.get("mass", 0.0)) > float(single_stats.get("mass", 0.0)), "Double hull measurably increases mass and facing armor.")
	_check(absf(float(double_stats.get("panel_mass", 0.0)) - float(single_stats.get("panel_mass", 0.0)) - 4.0 * float(unit_panel.get("mass", 0.0))) < 0.01, "Double hull inner panels add their full deterministic panel mass.")
	var starboard_facing: Dictionary = _find_facing(double_stats.get("defense_facings", []), "starboard")
	var defense = DefenseComponentScript.new()
	defense.setup(double_stats, combat)
	var starboard_arc: Dictionary = defense.get_arc("starboard")
	_check(absf(float(starboard_facing.get("armor", 0.0)) - expected_double_armor) < 0.01 and defense.arc_id_for_impact(Vector3(-1.0, 0.0, 0.0), Basis.IDENTITY) == "starboard", "Graph panel facings feed the combat directional defense arcs.")
	_check(absf(float(starboard_arc.get("armor", 0.0)) - expected_double_armor) < 0.01, "DefenseComponent consumes graph-derived facing armor unchanged.")
	var starboard_weights: Dictionary = PanelSystemScript.arc_weights_for_normal(Vector3(0.0, 0.0, 1.0), combat, shipbuilding)
	var fore_weights: Dictionary = PanelSystemScript.arc_weights_for_normal(Vector3(1.0, 0.0, 0.0), combat, shipbuilding)
	_check(absf(float(starboard_weights.get("starboard", 0.0)) - 1.0) < 0.001 and absf(float(fore_weights.get("fore", 0.0)) - 1.0) < 0.001 and PanelSystemScript.graph_to_combat_vector(Vector3.RIGHT).distance_to(Vector3.FORWARD) < 0.001, "Panel normals map onto the existing fore/starboard combat convention.")

	var mount_graph := _graph_source(
		[_node_record("core", 0.0, 0.0)],
		[],
		[],
		[{"id": "m000", "node": "core", "type": "plasma_battery", "normal": [0.0, 1.0, 0.0]}]
	)
	var mount_stats: Dictionary = ShipCalculatorScript.calculate_graph(hulls[0], mount_graph, components, combat, shipbuilding)
	var weapons: Array = mount_stats.get("weapons", [])
	var weapon: Dictionary = weapons[0] if not weapons.is_empty() else {}
	_check(str(weapon.get("hardpoint_orientation", "")) == "+y" and (weapon.get("mount_normal", Vector3.ZERO) as Vector3).distance_to(Vector3.UP) < 0.001, "Module mounts carry hardpoint orientation into combat weapon specs.")
	var mount_component = MountComponentScript.new()
	mount_component.setup(weapon, combat.get("fire_control", {}))
	var up_basis: Basis = ModuleMountSystemScript.basis_for_forward(Vector3.UP)
	var down_basis: Basis = ModuleMountSystemScript.basis_for_forward(Vector3.DOWN)
	_check(mount_component.is_direction_in_arc(Vector3.FORWARD) and not mount_component.is_direction_in_arc(Vector3.UP), "A vertical deck hardpoint aims horizontally along ship-forward so planar combat targets stay inside its firing arc.")
	_check((up_basis * Vector3.FORWARD).distance_to(Vector3.UP) < 0.001 and (down_basis * Vector3.FORWARD).distance_to(Vector3.DOWN) < 0.001, "Mount orientation bases are valid for vertical normals.")

	_check(MaterialLibraryScript.classify_stress("steel", 0.39, shipbuilding) == "safe" and MaterialLibraryScript.classify_stress("steel", 0.4, shipbuilding) == "marginal", "Steel stress below the endurance threshold is safe and at the threshold is marginal.")
	_check(MaterialLibraryScript.classify_stress("aluminum", 0.05, shipbuilding) == "marginal" and MaterialLibraryScript.classify_stress("aluminum", 1.0, shipbuilding) == "overstressed", "Aluminum has no safe endurance band below the overstress limit.")

	var fatigue_source: Dictionary = {"fatigue": {}}
	var synthetic_load := {
		"edge_results": [
			{"edge_id": "e_steel_safe", "material": "steel", "stress_ratio": 0.2},
			{"edge_id": "e_steel_active", "material": "steel", "stress_ratio": 0.6},
			{"edge_id": "e_alu_low", "material": "aluminum", "stress_ratio": 0.2},
			{"edge_id": "e_alu_mid", "material": "aluminum", "stress_ratio": 0.5},
			{"edge_id": "e_alu_high", "material": "aluminum", "stress_ratio": 1.0}
		]
	}
	var fatigue: Dictionary = LoadSolverScript.accumulate_fatigue(fatigue_source, synthetic_load, 1.0, shipbuilding)
	_check(absf(float(fatigue.get("e_steel_safe", 0.0))) < 0.000001 and float(fatigue.get("e_steel_active", 0.0)) > 0.0, "Steel skips fatigue below endurance and accumulates above it.")
	_check(float(fatigue.get("e_alu_low", 0.0)) > 0.0, "Aluminum accumulates fatigue below steel's endurance threshold.")
	var mid_fatigue := float(fatigue.get("e_alu_mid", 0.0))
	var high_fatigue := float(fatigue.get("e_alu_high", 0.0))
	_check(mid_fatigue > 0.0 and absf(high_fatigue / mid_fatigue - 4.0) < 0.01, "Fatigue accumulation is weighted super-linearly by stress ratio.")

	var reversed_graph: Dictionary = multi_graph_for_determinism(hulls, components, shipbuilding)
	var first_result: Dictionary = LoadSolverScript.solve(reversed_graph, components, shipbuilding, combat)
	var shuffled: Dictionary = reversed_graph.duplicate(true)
	shuffled["nodes"].reverse()
	shuffled["edges"].reverse()
	shuffled["modules"].reverse()
	var second_result: Dictionary = LoadSolverScript.solve(shuffled, components, shipbuilding, combat)
	_check(_load_signature(first_result) == _load_signature(second_result), "Solver output is deterministic under input ordering.")

func multi_graph_for_determinism(_hulls: Array, _components: Dictionary, _shipbuilding: Dictionary) -> Dictionary:
	return _graph_source(
		[_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0), _node_record("n002", 0.0, 2.0)],
		[_edge_record("e000", "core", "n001"), _edge_record("e001", "core", "n002")],
		[],
		[
			{"id": "m000", "node": "n001", "type": "ion_drive", "normal": [1.0, 0.0, 0.0]},
			{"id": "m001", "node": "n002", "type": "ion_drive", "normal": [0.0, 1.0, 0.0]}
		]
	)

func _run_structural_combat_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var kestrel: Dictionary = _hull_by_id(hulls, "kestrel_corvette")
	var bastion: Dictionary = _hull_by_id(hulls, "bastion_frigate")
	var structural: Dictionary = combat.get("structural", {})
	var integrity_cfg: Dictionary = structural.get("integrity", {})
	var penetration_cfg: Dictionary = structural.get("penetration", {})
	var detachment_cfg: Dictionary = structural.get("detachment", {})
	var debug_cfg: Dictionary = structural.get("debug", {})
	_check(
		structural.has("integrity") and structural.has("penetration") and structural.has("geometry") and structural.has("detachment") and structural.has("debug")
		and integrity_cfg.has("per_strength_point") and integrity_cfg.get("girder_multipliers", {}).has("keel_beam")
		and integrity_cfg.has("fatigue_modifier_scale") and integrity_cfg.has("fatigue_modifier_cap")
		and penetration_cfg.has("armor_class_scale") and penetration_cfg.has("edge_damage_retention") and penetration_cfg.has("spaced_gap_ap_cost_per_unit")
		and detachment_cfg.has("separation_impulse") and debug_cfg.has("hover_max_distance"),
		"Structural combat tuning (integrity, penetration, fatigue, detachment, debug) lives in data/combat.json."
	)
	var systems: Dictionary = combat.get("systems", {}) if combat.get("systems", {}) is Dictionary else {}
	var systems_reroute: Dictionary = systems.get("reroute", {}) if systems.get("reroute", {}) is Dictionary else {}
	_check(
		bool(systems.get("enabled", false))
		and absf(float(systems.get("offline_mount_rest_delay", 0.0)) - 0.6) < 0.001
		and bool(systems.get("log_transitions", false))
		and bool((systems.get("hud", {}) as Dictionary).get("offline_badge", false))
		and absf(float((systems.get("fx", {}) as Dictionary).get("flicker_duration", 0.0)) - 0.25) < 0.001
		and bool(systems_reroute.get("enabled", false))
		and bool(systems_reroute.get("requires_damage_control", false))
		and absf(float(systems_reroute.get("delay_seconds", 0.0)) - 8.0) < 0.001
		and bool(systems_reroute.get("respect_manual_links", false)),
		"data/combat.json systems block declares offline mount slump, log transitions, HUD badge, FX flicker, and reroute tuning."
	)

	var materials: Dictionary = shipbuilding.get("materials", {})
	var girder_types: Dictionary = shipbuilding.get("girder_types", {})
	var per_strength := float(integrity_cfg.get("per_strength_point", 0.0))
	var steel_i_beam := float(girder_types.get("i_beam", {}).get("strength_rating", 0.0)) * float(materials.get("steel", {}).get("strength_multiplier", 0.0)) * per_strength * float(integrity_cfg.get("girder_multipliers", {}).get("i_beam", 1.0)) * float(integrity_cfg.get("material_multipliers", {}).get("steel", 1.0))
	var aluminum_cross_brace := float(girder_types.get("cross_brace", {}).get("strength_rating", 0.0)) * float(materials.get("aluminum", {}).get("strength_multiplier", 0.0)) * per_strength * float(integrity_cfg.get("girder_multipliers", {}).get("cross_brace", 1.0)) * float(integrity_cfg.get("material_multipliers", {}).get("aluminum", 1.0))
	var steel_keel := float(girder_types.get("keel_beam", {}).get("strength_rating", 0.0)) * float(materials.get("steel", {}).get("strength_multiplier", 0.0)) * per_strength * float(integrity_cfg.get("girder_multipliers", {}).get("keel_beam", 1.0)) * float(integrity_cfg.get("material_multipliers", {}).get("steel", 1.0))
	var steel_panel_armor_density := float(materials.get("steel", {}).get("panel_armor_density", 0.0))
	var stop_ratio := float(penetration_cfg.get("ap_stop_ratio", 1.0))
	var retention_floor := float(penetration_cfg.get("retention_floor", 0.0))
	var retention_cap := float(penetration_cfg.get("retention_cap", 1.0))
	var edge_retention := float(penetration_cfg.get("edge_damage_retention", 0.0))

	var single_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0)]
	var single_edges := [_edge_record("e000", "core", "n001")]
	var single_panels := [_panel_record("p000", "e000", "+z", "steel", 0.1)]
	var ship_ray_origin := Vector3(20.0, 0.0, -1.0)
	var ship_ray_direction := Vector3(-1.0, 0.0, 0.0)
	var panel_armor_class := 0.1 * steel_panel_armor_density

	var low_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, single_panels)
	var low_state: Dictionary = low_fixture["state"]
	var low_result: Dictionary = StructuralCombatScript.resolve_ray_damage(low_state, ship_ray_origin, ship_ray_direction, 40.0, 20.0, {"armor_penetration": 5.0}, {"weapon": "Low AP Test", "weapon_id": "low_ap", "impact_arc": "starboard"})
	var low_hit: Dictionary = (low_result.get("hits", []) as Array)[0] if not (low_result.get("hits", []) as Array).is_empty() else {}
	_check(
		bool(low_result.get("stopped", false)) and not bool(low_result.get("penetrated", false))
		and (low_result.get("edges_hit", []) as Array).is_empty()
		and absf(StructuralCombatScript.get_edge_current_integrity(low_state, "e000") - steel_i_beam) < 0.001,
		"Low-AP round is stopped by steel plating without damaging the girder behind it."
	)
	_check(
		absf(float(low_hit.get("damage_applied", 0.0)) - 20.0 * float(penetration_cfg.get("stopped_panel_damage_multiplier", 0.0))) < 0.001
		and str(low_state.get("panel_state", {}).get("p000", "")) == "intact",
		"A stopped round only chips the panel by the configured stopped-panel multiplier."
	)

	var high_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, single_panels)
	var high_state: Dictionary = high_fixture["state"]
	var high_result: Dictionary = StructuralCombatScript.resolve_ray_damage(high_state, ship_ray_origin, ship_ray_direction, 40.0, 50.0, {"armor_penetration": 30.0}, {"weapon": "High AP Test", "weapon_id": "high_ap", "impact_arc": "starboard"})
	var high_hits: Array = high_result.get("hits", [])
	var high_panel_hit: Dictionary = high_hits[0] if not high_hits.is_empty() else {}
	var high_edges_hit: Array = high_result.get("edges_hit", [])
	var high_edge_hit: Dictionary = high_edges_hit[0] if not high_edges_hit.is_empty() else {}
	var expected_high_retention := clampf((30.0 - panel_armor_class * stop_ratio) / 30.0, retention_floor, retention_cap)
	_check(
		bool(high_result.get("penetrated", false)) and not bool(high_result.get("stopped", false))
		and bool(high_panel_hit.get("penetrated", false))
		and absf(float(high_panel_hit.get("retention", 0.0)) - expected_high_retention) < 0.001
		and high_hits.size() >= 2 and float(high_hits[1].get("distance", 0.0)) >= float(high_hits[0].get("distance", 0.0)),
		"Higher-AP round penetrates plating with AP-proportional retained damage in nearest-hit order."
	)
	_check(
		not high_edge_hit.is_empty() and str(high_edge_hit.get("id", "")) == "e000"
		and absf(float(high_edge_hit.get("damage_applied", 0.0)) - 50.0 * expected_high_retention) < 0.001
		and absf(float(high_result.get("damage_remaining", 0.0)) - 50.0 * expected_high_retention * edge_retention) < 0.001
		and str(high_state.get("panel_state", {}).get("p000", "")) == "destroyed"
		and not (high_state.get("active_panel_ids", {}) as Dictionary).has("p000")
		and absf(StructuralCombatScript.get_edge_current_integrity(high_state, "e000") - (steel_i_beam - 50.0 * expected_high_retention)) < 0.001,
		"A penetrating round continues into the girder behind the panel with configured edge retention."
	)

	var panel_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, single_panels)
	var panel_state: Dictionary = panel_fixture["state"]
	var panel_mass := float(MaterialLibraryScript.panel_properties("steel", 0.1, 2.0, shipbuilding).get("mass", 0.0))
	var panel_base_integrity := float(panel_state.get("panel_base_integrity", {}).get("p000", 0.0))
	_check(
		panel_base_integrity > 0.0 and absf(panel_base_integrity - panel_mass * float(integrity_cfg.get("panel_integrity_per_mass", 0.0))) < 0.001,
		"Panel integrity derives from panel mass and the configured integrity-per-mass."
	)
	StructuralCombatScript.apply_panel_damage(panel_state, "p000", panel_base_integrity * 0.2, {"weapon": "Test"})
	_check(str(panel_state.get("panel_state", {}).get("p000", "")) == "intact", "A lightly damaged panel stays intact.")
	StructuralCombatScript.apply_panel_damage(panel_state, "p000", panel_base_integrity * 0.25, {"weapon": "Test"})
	_check(str(panel_state.get("panel_state", {}).get("p000", "")) == "breached", "Panel integrity below the breach ratio marks the panel breached.")
	var panel_destroyed_result: Dictionary = StructuralCombatScript.apply_panel_damage(panel_state, "p000", panel_base_integrity, {"weapon": "Test"})
	_check(
		bool(panel_destroyed_result.get("destroyed", false))
		and str(panel_state.get("panel_state", {}).get("p000", "")) == "destroyed"
		and not (panel_state.get("active_panel_ids", {}) as Dictionary).has("p000"),
		"Panel integrity reaching zero marks the panel destroyed and removes it from the active panel set."
	)
	var destroyed_panel_debug: Array[Dictionary] = StructuralCombatScript.get_panel_debug_data(panel_state)
	var destroyed_debug_entry: Dictionary = destroyed_panel_debug[0] if not destroyed_panel_debug.is_empty() else {}
	_check(
		str(destroyed_debug_entry.get("state", "")) == "destroyed"
		and (destroyed_debug_entry.get("corners", []) as Array).size() == 4
		and str(destroyed_debug_entry.get("primary_arc", "")) == "starboard",
		"Panel debug data exposes state, facing arc, and quad corners."
	)
	var repeat_destroy_result: Dictionary = StructuralCombatScript.apply_panel_damage(panel_state, "p000", 10.0, {"weapon": "Test"})
	_check(bool(repeat_destroy_result.get("destroyed", false)) and float(repeat_destroy_result.get("damage", -1.0)) == 0.0, "Destroyed panels absorb no further damage.")
	var exposed_hits: Array = StructuralGeometryScript.cast_ray(panel_state.get("edge_metrics", {}), panel_state.get("panel_metrics", {}), panel_state.get("panel_state", {}), panel_state.get("active_edge_ids", {}), ship_ray_origin, ship_ray_direction, 40.0, "starboard")
	_check(not exposed_hits.is_empty() and str(exposed_hits[0].get("kind", "")) == "edge" and str(exposed_hits[0].get("id", "")) == "e000", "Destroyed panels are skipped by ray traversal, exposing the girder behind them.")
	var expose_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, single_panels)
	var expose_state: Dictionary = expose_fixture["state"]
	StructuralCombatScript.apply_panel_damage(expose_state, "p000", panel_base_integrity, {"weapon": "Test"})
	var expose_result: Dictionary = StructuralCombatScript.resolve_ray_damage(expose_state, ship_ray_origin, ship_ray_direction, 40.0, 50.0, {"armor_penetration": 0.0}, {"weapon": "Test"})
	var expose_hit: Dictionary = (expose_result.get("hits", []) as Array)[0] if not (expose_result.get("hits", []) as Array).is_empty() else {}
	_check(str(expose_hit.get("kind", "")) == "edge" and absf(float(expose_hit.get("damage_applied", 0.0)) - 50.0) < 0.001, "With the panel destroyed, a direct girder hit applies full damage without panel retention.")

	var chain_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 1.0, 0.0), _node_record("n002", 2.0, 0.0), _node_record("n003", 3.0, 0.0)]
	var chain_edges := [
		_edge_record("e000", "core", "n001", "steel", "i_beam"),
		_edge_record("e001", "n001", "n002", "aluminum", "cross_brace"),
		_edge_record("e002", "n002", "n003", "steel", "keel_beam", 100000.0)
	]
	var chain_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, chain_nodes, chain_edges)
	var chain_state: Dictionary = chain_fixture["state"]
	var expected_rated_keel := 100000.0 * per_strength * float(integrity_cfg.get("girder_multipliers", {}).get("keel_beam", 1.0)) * float(integrity_cfg.get("material_multipliers", {}).get("steel", 1.0))
	_check(
		absf(StructuralCombatScript.get_edge_base_integrity(chain_state, "e000") - steel_i_beam) < 0.001
		and absf(StructuralCombatScript.get_edge_base_integrity(chain_state, "e001") - aluminum_cross_brace) < 0.001
		and absf(StructuralCombatScript.get_edge_base_integrity(chain_state, "e002") - expected_rated_keel) < 0.001,
		"Girder integrity derives from material, girder type, and section rating data."
	)
	var partial_edge_hit: Dictionary = StructuralCombatScript.apply_edge_damage(chain_state, "e000", 50.0, {"weapon": "Heavy Rail", "weapon_id": "heavy_rail"})
	_check(
		not bool(partial_edge_hit.get("severed", true))
		and absf(StructuralCombatScript.get_edge_current_integrity(chain_state, "e000") - (steel_i_beam - 50.0)) < 0.001
		and absf(StructuralCombatScript.get_edge_integrity_ratio(chain_state, "e000") - (steel_i_beam - 50.0) / steel_i_beam) < 0.001,
		"Edge damage reduces current integrity proportionally until the severing threshold is reached."
	)
	var lethal_e002: Dictionary = StructuralCombatScript.apply_edge_damage(chain_state, "e002", expected_rated_keel + 5.0, {"weapon": "Heavy Rail", "weapon_id": "heavy_rail"})
	var lethal_e001: Dictionary = StructuralCombatScript.apply_edge_damage(chain_state, "e001", aluminum_cross_brace, {"weapon": "Heavy Rail", "weapon_id": "heavy_rail"})
	_check(bool(lethal_e002.get("severed", false)) and bool(lethal_e001.get("severed", false)) and (chain_state.get("pending_severed", []) as Array) == ["e002", "e001"], "Edges at or below the severing threshold queue for deterministic severing without immediate graph mutation.")
	var chain_finalize: Dictionary = StructuralCombatScript.finalize_pending_severing(chain_state, {"weapon": "Heavy Rail", "weapon_id": "heavy_rail", "source_id": "Smoke Batter"})
	var severed_order: Array = []
	for raw_severed in chain_finalize.get("severed_edges", []):
		severed_order.append(str((raw_severed as Dictionary).get("edge_id", "")))
	var chain_islands: Array = chain_finalize.get("islands", [])
	var chain_sections: Array = chain_finalize.get("detached_sections", [])
	_check(
		severed_order == ["e001", "e002"] and (chain_state.get("pending_severed", []) as Array).is_empty()
		and not (chain_state.get("active_edge_ids", {}) as Dictionary).has("e001")
		and not (chain_state.get("active_edge_ids", {}) as Dictionary).has("e002")
		and bool(chain_state.get("edge_severed", {}).get("e001", false)) and bool(chain_state.get("edge_severed", {}).get("e002", false)),
		"Simultaneous severs resolve in stable edge-ID order and mutate the active graph."
	)
	_check(
		chain_islands.size() == 3 and bool(chain_islands[0].get("is_core", false))
		and chain_islands[1].get("nodes", []) == ["n002"] and chain_islands[2].get("nodes", []) == ["n003"]
		and chain_sections.size() == 2,
		"Connectivity BFS detects a three-island split after simultaneous severs."
	)
	var chain_debug_islands: Array[Dictionary] = StructuralCombatScript.get_island_debug_data(chain_state)
	_check(
		chain_debug_islands.size() == 3 and bool(chain_debug_islands[0].get("is_core", false))
		and (chain_debug_islands[0].get("nodes", []) as Array).size() == 2
		and str(chain_debug_islands[1].get("node_ids", ["", ""])[0]) == "n002",
		"Debug island data reports core and detached islands with node positions."
	)
	var expected_log_a := StructuralCombatScript.format_battle_log_line("e001", "aluminum", "cross_brace", "Heavy Rail", ["n002"])
	var expected_log_b := StructuralCombatScript.format_battle_log_line("e002", "steel", "keel_beam", "Heavy Rail", ["n003"])
	var chain_logs: Array = chain_finalize.get("battle_log_lines", [])
	_check(
		chain_logs.size() == 2 and str(chain_logs[0]) == expected_log_a and str(chain_logs[1]) == expected_log_b,
		"Each detached island gets one battle-log line attributed to its boundary girder material and type."
	)

	var two_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 1.0, 0.0), _node_record("n002", 2.0, 0.0)]
	var two_edges := [_edge_record("e000", "core", "n001"), _edge_record("e001", "n001", "n002")]
	var two_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, two_nodes, two_edges)
	var two_state: Dictionary = two_fixture["state"]
	StructuralCombatScript.apply_edge_damage(two_state, "e001", 1000.0, {"weapon": "Test"})
	var pre_finalize_islands: Array[Dictionary] = StructuralCombatScript.find_islands(two_state)
	_check(pre_finalize_islands.size() == 1 and (two_state.get("active_edge_ids", {}) as Dictionary).has("e001"), "Pending severs do not mutate connectivity until finalize.")
	var two_result: Dictionary = StructuralCombatScript.finalize_pending_severing(two_state, {"weapon": "Test"})
	var two_islands: Array = two_result.get("islands", [])
	_check(
		two_islands.size() == 2 and bool(two_islands[0].get("is_core", false))
		and two_islands[0].get("nodes", []) == ["core", "n001"] and two_islands[1].get("nodes", []) == ["n002"],
		"Connectivity BFS detects a two-island split with the core island identified."
	)
	var empty_finalize: Dictionary = StructuralCombatScript.finalize_pending_severing(two_state, {"weapon": "Test"})
	_check((empty_finalize.get("severed_edges", []) as Array).is_empty() and not bool(empty_finalize.get("has_detachment", false)), "Finalizing with no pending severs is a no-op.")

	var over_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 1.0, 0.0), _node_record("n002", 2.0, 0.0)]
	var over_edges := [_edge_record("e000", "core", "n001"), _edge_record("e001", "n001", "n002")]
	var over_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, over_nodes, over_edges, [], [], {}, ["e000"])
	var over_state: Dictionary = over_fixture["state"]
	var overstress_multiplier := float(integrity_cfg.get("overstress_multiplier", 1.0))
	_check(
		absf(StructuralCombatScript.get_edge_base_integrity(over_state, "e000") - steel_i_beam * overstress_multiplier) < 0.001
		and absf(StructuralCombatScript.get_edge_base_integrity(over_state, "e001") - steel_i_beam) < 0.001,
		"Overstressed girders start with reduced effective integrity from the configured multiplier."
	)
	var overstress_damage := steel_i_beam * overstress_multiplier + 1.0
	StructuralCombatScript.apply_edge_damage(over_state, "e000", overstress_damage, {"weapon": "Test"})
	StructuralCombatScript.apply_edge_damage(over_state, "e001", overstress_damage, {"weapon": "Test"})
	_check((over_state.get("pending_severed", []) as Array).has("e000") and not (over_state.get("pending_severed", []) as Array).has("e001"), "A marginal overstressed girder severs sooner than an identical healthy girder.")

	var fatigue_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, [], [], {"e000": 0.4})
	var fatigue_state: Dictionary = fatigue_fixture["state"]
	var fatigue_modifier := StructuralCombatScript.get_fatigue_modifier(fatigue_state, "e000")
	var fatigue_effective := StructuralCombatScript.get_edge_effective_integrity(fatigue_state, "e000")
	_check(
		absf(fatigue_modifier - 0.4) < 0.0001 and absf(fatigue_effective - steel_i_beam * 0.6) < 0.001
		and absf(StructuralCombatScript.get_edge_base_integrity(fatigue_state, "e000") - steel_i_beam) < 0.001,
		"Fatigue modifier reduces effective girder integrity without changing base integrity."
	)
	var fatigue_only_finalize: Dictionary = StructuralCombatScript.finalize_pending_severing(fatigue_state, {})
	_check(
		(fatigue_only_finalize.get("severed_edges", []) as Array).is_empty()
		and (fatigue_state.get("active_edge_ids", {}) as Dictionary).has("e000")
		and not bool(fatigue_state.get("edge_severed", {}).get("e000", false)),
		"Fatigue alone never severs an edge or triggers spontaneous detachment."
	)
	var fresh_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges)
	var fresh_state: Dictionary = fresh_fixture["state"]
	StructuralCombatScript.apply_edge_damage(fatigue_state, "e000", fatigue_effective, {"weapon": "Test"})
	StructuralCombatScript.apply_edge_damage(fresh_state, "e000", fatigue_effective, {"weapon": "Test"})
	_check(
		(fatigue_state.get("pending_severed", []) as Array).has("e000")
		and not (fresh_state.get("pending_severed", []) as Array).has("e000"),
		"A fatigued girder severs under damage that an otherwise identical fresh girder survives."
	)
	var capped_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, [], [], {"e000": 5.0})
	var capped_state: Dictionary = capped_fixture["state"]
	var fatigue_cap := clampf(float(integrity_cfg.get("fatigue_modifier_cap", 0.0)), 0.0, 1.0)
	_check(absf(StructuralCombatScript.get_fatigue_modifier(capped_state, "e000") - fatigue_cap) < 0.0001, "Fatigue modifiers clamp to the configured cap.")

	var det_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 1.0, 0.0), _node_record("n002", 2.0, 0.0), _node_record("n003", 3.0, 0.0)]
	var det_edges := [
		_edge_record("e000", "core", "n001", "steel", "i_beam"),
		_edge_record("e001", "n001", "n002", "steel", "i_beam"),
		_edge_record("e002", "n002", "n003", "aluminum", "cross_brace")
	]
	var det_panels := [
		_panel_record("p001", "e001", "+z", "steel", 0.1),
		_panel_record("p002", "e002", "+z", "steel", 0.1),
		_panel_record("p003", "e002", "-z", "steel", 0.1)
	]
	var det_modules := [
		{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
		{"id": "m001", "node": "n001", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]},
		{"id": "m002", "node": "n002", "type": "plasma_drive", "normal": [-1.0, 0.0, 0.0]},
		{"id": "m003", "node": "n003", "type": "pulse_laser", "normal": [-1.0, 0.0, 0.0]}
	]
	var det_fixture := _make_structural_state(bastion, components, combat, shipbuilding, det_nodes, det_edges, det_panels, det_modules, {"e000": 0.2, "e001": 0.1, "e002": 0.3})
	var det_state: Dictionary = det_fixture["state"]
	var det_context := {"weapon": "Heavy Rail", "weapon_id": "heavy_rail", "source_id": "Smoke Attacker", "tick": 42}
	StructuralCombatScript.apply_panel_damage(det_state, "p002", 1000.0, det_context)
	StructuralCombatScript.apply_edge_damage(det_state, "e001", 1000.0, det_context)
	var det_result: Dictionary = StructuralCombatScript.finalize_pending_severing(det_state, det_context)
	var det_events: Array = det_result.get("detached_sections", [])
	var det_event: Dictionary = det_events[0] if not det_events.is_empty() else {}
	var det_design = det_event.get("design")
	var det_stats: Dictionary = det_event.get("stats", {})
	var det_node_ids: Array = []
	var det_edge_ids: Array = []
	var det_panel_ids: Array = []
	var det_module_ids: Array = []
	if det_design != null:
		for raw_node in det_design.nodes:
			det_node_ids.append(str((raw_node as Dictionary).get("id", "")))
		for raw_edge in det_design.edges:
			det_edge_ids.append(str((raw_edge as Dictionary).get("id", "")))
		for raw_panel in det_design.panels:
			det_panel_ids.append(str((raw_panel as Dictionary).get("id", "")))
		for raw_module in det_design.modules:
			det_module_ids.append(str((raw_module as Dictionary).get("id", "")))
	var det_schema_keys := ["section_id", "island_index", "node_ids", "edge_ids", "panel_ids", "module_ids", "disabled_modules", "destroyed_panel_ids", "design", "stats", "pivot_local", "separation_direction_local", "edge_snapshots", "panel_snapshots", "severed_edges"]
	var det_schema_ok := not det_event.is_empty()
	for key in det_schema_keys:
		det_schema_ok = det_schema_ok and det_event.has(key)
	_check(
		det_events.size() == 1 and bool(det_result.get("has_detachment", false)) and det_schema_ok
		and det_event.get("node_ids", []) == ["n002", "n003"] and det_event.get("edge_ids", []) == ["e002"]
		and det_event.get("panel_ids", []) == ["p003"] and det_event.get("module_ids", []) == ["m002", "m003"]
		and det_event.get("destroyed_panel_ids", []) == ["p002"],
		"Severing a bridge edge emits one detachment event with the documented schema and exact island subset."
	)
	_check(
		det_design != null and det_node_ids == ["n002", "n003"] and det_edge_ids == ["e002"] and det_panel_ids == ["p003"] and det_module_ids == ["m002", "m003"]
		and str(det_design.hull_id) == "bastion_frigate",
		"Detached section design preserves node transforms and copies only the island's nodes, edges, panels, and modules."
	)
	var det_node_two_pos: Array = (det_design.nodes[0] as Dictionary).get("pos", []) if det_design != null and det_design.nodes.size() > 0 else []
	var det_node_three_pos: Array = (det_design.nodes[1] as Dictionary).get("pos", []) if det_design != null and det_design.nodes.size() > 1 else []
	_check(
		det_node_two_pos.size() == 3 and absf(float(det_node_two_pos[0]) - 2.0) < 0.0001
		and det_node_three_pos.size() == 3 and absf(float(det_node_three_pos[0]) - 3.0) < 0.0001,
		"Detached section node coordinates retain their original ship-local transforms."
	)
	var det_fatigue_keys: Array = det_design.fatigue.keys() if det_design != null else []
	_check(
		det_fatigue_keys == ["e002"] and absf(float(det_design.fatigue.get("e002", 0.0)) - 0.3) < 0.0001,
		"Detached section design preserves fatigue only for the island's own edges."
	)
	_check(
		str(det_state.get("panel_state", {}).get("p001", "")) == "destroyed"
		and str(det_state.get("panel_state", {}).get("p002", "")) == "destroyed"
		and not (det_state.get("active_panel_ids", {}) as Dictionary).has("p001")
		and not (det_state.get("active_panel_ids", {}) as Dictionary).has("p002"),
		"Panels mounted on a severed girder are destroyed and excluded from the detached design."
	)
	_check(
		str(det_design.design_id).ends_with("_section_1") and (det_design.panels as Array).size() == 1
		and str((det_design.panels[0] as Dictionary).get("id", "")) == "p003",
		"Detached section gets a deterministic section design identity and excludes destroyed island panels."
	)

	var disabled_by_id: Dictionary = {}
	for raw_disabled in det_event.get("disabled_modules", []):
		var disabled: Dictionary = raw_disabled
		disabled_by_id[str(disabled.get("module_id", ""))] = disabled
	var disabled_engine: Dictionary = disabled_by_id.get("m002", {})
	var disabled_weapon: Dictionary = disabled_by_id.get("m003", {})
	_check(
		disabled_by_id.size() == 2 and str(disabled_engine.get("category", "")) == "engine" and not bool(disabled_engine.get("online", true))
		and str(disabled_engine.get("node", "")) == "n002"
		and str(disabled_weapon.get("category", "")) == "weapon" and not bool(disabled_weapon.get("online", true))
		and str(disabled_weapon.get("node", "")) == "n003",
		"Detached section reports every island module as offline with its category and node."
	)
	var plasma_thrust := float(components.get("plasma_drive", {}).get("thrust", 0.0))
	_check(
		int(det_stats.get("engine_count", 0)) == 1 and int(det_stats.get("weapon_count", 0)) == 1
		and absf(float(det_stats.get("installed_thrust", 0.0)) - plasma_thrust) < 0.001
		and float(det_stats.get("thrust", -1.0)) <= 0.001
		and float(det_stats.get("mass", 0.0)) > 0.0,
		"Detached section stats keep installed thrust/weapons for island mass while live online thrust is zero."
	)
	var expected_pivot: Vector3 = PanelSystemScript.graph_to_combat_vector(det_stats.get("center_of_mass", Vector3.ZERO))
	var det_pivot: Vector3 = det_event.get("pivot_local", Vector3.ZERO)
	var det_separation: Vector3 = det_event.get("separation_direction_local", Vector3.ZERO)
	_check(
		det_pivot.distance_to(expected_pivot) < 0.001 and det_separation.length() > 0.9
		and det_event.get("island_index", -1) == 0 and int(det_event.get("island_serial", 0)) == 1,
		"Detached section pivot comes from its recalculated center of mass and a normalized separation direction."
	)
	var core_design = det_result.get("core_design")
	var core_stats: Dictionary = det_result.get("core_stats", {})
	var core_node_ids: Array = []
	var core_edge_ids: Array = []
	var core_module_ids: Array = []
	if core_design != null:
		for raw_node in core_design.nodes:
			core_node_ids.append(str((raw_node as Dictionary).get("id", "")))
		for raw_edge in core_design.edges:
			core_edge_ids.append(str((raw_edge as Dictionary).get("id", "")))
		for raw_module in core_design.modules:
			core_module_ids.append(str((raw_module as Dictionary).get("id", "")))
	_check(
		core_design != null and core_node_ids == ["core", "n001"] and core_edge_ids == ["e000"] and core_module_ids == ["m000", "m001"],
		"Remaining core design is pruned to the core-connected island's nodes, edges, and modules."
	)
	_check(
		core_design != null and (core_design.panels as Array).is_empty()
		and not (core_design.edges as Array).any(func(raw_edge): return str((raw_edge as Dictionary).get("id", "")) == "e001"),
		"Core design excludes the severed bridge and panels that were mounted on it."
	)
	_check(
		int(core_stats.get("engine_count", -1)) == 0 and float(core_stats.get("thrust", -1.0)) <= 0.001
		and float(core_stats.get("max_speed", -1.0)) <= 0.001 and int(core_stats.get("weapon_count", -1)) == 0
		and absf(float(core_stats.get("shield_capacity", 0.0)) - float(components.get("deflector_mk1", {}).get("shield_capacity", 0.0))) < 0.001,
		"Core stats lose detached engines, weapons, and their contributions while retaining core-mounted systems."
	)
	_check(
		(det_state.get("active_node_ids", {}) as Dictionary).keys().size() == 2
		and (det_state.get("active_edge_ids", {}) as Dictionary).has("e000")
		and not (det_state.get("active_edge_ids", {}) as Dictionary).has("e002")
		and bool(det_state.get("edge_severed", {}).get("e001", false))
		and det_state.get("design") == core_design,
		"Core structural state is pruned to the core island after detachment."
	)
	var severed_debug_entries: Array[Dictionary] = StructuralCombatScript.get_edge_debug_data(det_state)
	var severed_entry: Dictionary = {}
	for raw_debug_edge in severed_debug_entries:
		if str((raw_debug_edge as Dictionary).get("edge_id", "")) == "e001":
			severed_entry = raw_debug_edge
	_check(
		not severed_entry.is_empty() and not bool(severed_entry.get("active", true)) and bool(severed_entry.get("severed", false))
		and absf(float(severed_entry.get("current_integrity", -1.0))) < 0.001
		and str((severed_entry.get("last_damage", {}) as Dictionary).get("weapon", "")) == "Heavy Rail",
		"Severed edges remain in debug snapshots with zero current integrity and their last damage event."
	)

	var parent_velocity := Vector3(2.0, 0.0, -1.0)
	var parent_angular := Vector3(0.0, 0.5, 0.0)
	var parent_origin := Vector3(10.0, 0.0, 5.0)
	var pivot_world := Vector3(12.0, 0.0, 3.0)
	var parent_basis := Basis(Vector3.UP, PI * 0.5)
	var separation_local := Vector3(0.0, 0.0, 1.0)
	var motion_zero: Dictionary = StructuralCombatScript.compute_detached_motion(parent_velocity, parent_angular, parent_origin, pivot_world, parent_basis, separation_local, combat, 0)
	var motion_one: Dictionary = StructuralCombatScript.compute_detached_motion(parent_velocity, parent_angular, parent_origin, pivot_world, parent_basis, separation_local, combat, 1)
	var expected_inherited := parent_velocity + parent_angular.cross(pivot_world - parent_origin)
	var impulse_speed := float(detachment_cfg.get("separation_impulse", 0.0))
	var expected_separation_world: Vector3 = ((parent_basis * separation_local.normalized()) * impulse_speed)
	var spin_raw: Array = detachment_cfg.get("separation_spin_axis", [0.35, 0.55, 0.2])
	var spin_axis_local := Vector3(float(spin_raw[0]), float(spin_raw[1]), float(spin_raw[2])).normalized()
	var spin_magnitude := float(detachment_cfg.get("separation_spin_rad_per_sec", 0.0))
	var expected_spin_world: Vector3 = ((parent_basis * spin_axis_local).normalized()) * spin_magnitude
	var motion_zero_inherited: Vector3 = motion_zero.get("inherited_linear_velocity", Vector3.ZERO)
	var motion_zero_linear: Vector3 = motion_zero.get("linear_velocity", Vector3.ZERO)
	var motion_zero_spin: Vector3 = motion_zero.get("separation_angular_velocity", Vector3.ZERO)
	var motion_zero_angular: Vector3 = motion_zero.get("angular_velocity", Vector3.ZERO)
	var motion_one_spin: Vector3 = motion_one.get("separation_angular_velocity", Vector3.ZERO)
	_check(
		motion_zero_inherited.distance_to(expected_inherited) < 0.0001
		and (motion_zero.get("inherited_angular_velocity", Vector3.ZERO) as Vector3).distance_to(parent_angular) < 0.0001
		and motion_zero_linear.distance_to(expected_inherited + expected_separation_world) < 0.0001,
		"Detached-section motion inherits parent linear and angular velocity at the detachment pivot plus separation impulse."
	)
	_check(
		motion_zero_spin.distance_to(expected_spin_world) < 0.0001 and impulse_speed > 0.0
		and motion_zero_angular.distance_to(parent_angular + expected_spin_world) < 0.0001
		and motion_one_spin.distance_to(-expected_spin_world) < 0.0001,
		"Detached sections receive deterministic separation spin, with alternating sign across multiple islands."
	)

	var solid_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0)]
	var solid_edges := [_edge_record("e000", "core", "n001")]
	var solid_panels := [_panel_record("p000", "e000", "+z", "steel", 0.1)]
	var spaced_nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0), _node_record("n002", 0.0, 0.0, -2.0), _node_record("n003", 2.0, 0.0, -2.0)]
	var spaced_edges := [
		_edge_record("e000", "core", "n001"),
		_edge_record("e001", "core", "n002"),
		_edge_record("e002", "n002", "n003"),
		_edge_record("e003", "n001", "n003")
	]
	var spaced_panels := [_panel_record("p_outer", "e000", "+z", "steel", 0.05), _panel_record("p_inner", "e002", "+z", "steel", 0.05)]
	var solid_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, solid_nodes, solid_edges, solid_panels)
	var spaced_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, spaced_nodes, spaced_edges, spaced_panels)
	var solid_state: Dictionary = solid_fixture["state"]
	var spaced_state: Dictionary = spaced_fixture["state"]
	_check(
		absf(float(solid_fixture["stats"].get("panel_mass", 0.0)) - float(spaced_fixture["stats"].get("panel_mass", 0.0))) < 0.001
		and float(solid_fixture["stats"].get("panel_mass", 0.0)) > 0.0,
		"Spaced double-hull comparison uses equal total panel mass."
	)
	var spaced_ray_origin := Vector3(20.0, 0.0, -1.0)
	var spaced_ray_direction := Vector3(-1.0, 0.0, 0.0)
	var solid_result: Dictionary = StructuralCombatScript.resolve_ray_damage(solid_state, spaced_ray_origin, spaced_ray_direction, 40.0, 32.0, {"armor_penetration": 16.0}, {"weapon": "AP16", "weapon_id": "ap16", "impact_arc": "starboard"})
	var spaced_result: Dictionary = StructuralCombatScript.resolve_ray_damage(spaced_state, spaced_ray_origin, spaced_ray_direction, 40.0, 32.0, {"armor_penetration": 16.0}, {"weapon": "AP16", "weapon_id": "ap16", "impact_arc": "starboard"})
	var solid_edges_hit: Array = solid_result.get("edges_hit", [])
	var spaced_edges_hit: Array = spaced_result.get("edges_hit", [])
	var spaced_panels_hit: Array = spaced_result.get("panels_hit", [])
	var solid_edge_hit: Dictionary = solid_edges_hit[0] if not solid_edges_hit.is_empty() else {}
	var outer_panel_hit: Dictionary = spaced_panels_hit[0] if not spaced_panels_hit.is_empty() else {}
	var inner_panel_hit: Dictionary = spaced_panels_hit[1] if spaced_panels_hit.size() > 1 else {}
	var expected_solid_damage := 32.0 * clampf((16.0 - panel_armor_class) / 16.0, retention_floor, retention_cap)
	_check(
		bool(solid_result.get("penetrated", false)) and not solid_edges_hit.is_empty()
		and str(solid_edge_hit.get("id", "")) == "e000"
		and absf(float(solid_edge_hit.get("damage_applied", 0.0)) - expected_solid_damage) < 0.001,
		"Solid plating of the comparison mass lets an AP16 round reach and damage its girder."
	)
	_check(
		spaced_panels_hit.size() == 2 and bool(outer_panel_hit.get("penetrated", false))
		and bool(inner_panel_hit.get("stopped", false)) and not bool(inner_panel_hit.get("penetrated", true))
		and float(inner_panel_hit.get("gap", 0.0)) >= float(penetration_cfg.get("spaced_gap_min_distance", 0.0))
		and float(inner_panel_hit.get("gap_ap_cost", 0.0)) > 0.0
		and float(inner_panel_hit.get("damage_applied", 32.0)) < float(outer_panel_hit.get("damage_applied", 0.0)),
		"Spaced armor charges AP cost across the void gap and stops the round at the inner layer."
	)
	var inner_edge_hit := false
	for raw_edge_hit in spaced_edges_hit:
		if str((raw_edge_hit as Dictionary).get("id", "")) == "e002":
			inner_edge_hit = true
	var spaced_inner_panel: Dictionary = spaced_state.get("panel_metrics", {}).get("p_inner", {})
	var spaced_inner_damage := float(spaced_state.get("panel_integrity", {}).get("p_inner", 0.0))
	_check(
		not inner_edge_hit and spaced_edges_hit.size() == 1 and str((spaced_edges_hit[0] as Dictionary).get("id", "")) == "e000"
		and not spaced_inner_panel.is_empty() and spaced_inner_damage > 0.0,
		"Spaced armor prevents the gap-costed round from reaching the inner girder, unlike solid plating."
	)

	var stock_blueprint: Dictionary = BlueprintSerializerScript.create_default_blueprint("bastion_frigate", bastion, components, shipbuilding)
	var stock_design = ShipDesignScript.from_dict(stock_blueprint, shipbuilding)
	var stock_stats: Dictionary = ShipCalculatorScript.calculate_design(bastion, stock_design, components, combat, shipbuilding)
	var stock_state: Dictionary = StructuralCombatScript.initialize_state(stock_design, stock_stats.get("load_result", {}), shipbuilding, combat, bastion, components)
	var aim_fraction := float(structural.get("geometry", {}).get("aim_height_fraction", 0.45))
	var aim_height := float((bastion.get("dimensions", {}) as Dictionary).get("height", 1.0)) * aim_fraction
	var stock_ray_origin := Vector3(0.0, aim_height, -20.0)
	var stock_ray_direction := Vector3(0.0, 0.0, 1.0)
	var stock_cast: Array = StructuralGeometryScript.cast_ray(stock_state.get("edge_metrics", {}), stock_state.get("panel_metrics", {}), stock_state.get("panel_state", {}), stock_state.get("active_edge_ids", {}), stock_ray_origin, stock_ray_direction, 40.0, "fore")
	var stock_first_hit: Dictionary = stock_cast[0] if not stock_cast.is_empty() else {}
	var stock_first_metric: Dictionary = stock_first_hit.get("metric", {})
	var stock_shot: Dictionary = StructuralCombatScript.resolve_ray_damage(stock_state, stock_ray_origin, stock_ray_direction, 40.0, 96.0, {"armor_penetration": 30.0}, {"weapon": "Heavy Rail", "weapon_id": "heavy_rail", "impact_arc": "fore"})
	var stock_panels_hit: Array = stock_shot.get("panels_hit", [])
	var stock_first_panel: Dictionary = stock_panels_hit[0] if not stock_panels_hit.is_empty() else {}
	_check(
		str(stock_first_hit.get("kind", "")) == "panel" and str(stock_first_metric.get("primary_arc", "")) == "fore"
		and str(stock_first_panel.get("primary_arc", "")) == "fore",
		"A fore-arc ray enters the capital ship through its fore-facing bow panel first."
	)
	var tie_panel_metrics := {
		"p_fore": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE, "primary_arc": "fore", "edge": "e000"},
		"p_aft": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE, "primary_arc": "aft", "edge": "e001"}
	}
	var tie_panel_states := {"p_fore": "intact", "p_aft": "intact"}
	var tie_active_edges := {"e000": true, "e001": true}
	var fore_tie_hits: Array = StructuralGeometryScript.cast_ray({}, tie_panel_metrics, tie_panel_states, tie_active_edges, Vector3(0.0, 0.0, -5.0), Vector3(0.0, 0.0, 1.0), 20.0, "fore")
	var aft_tie_hits: Array = StructuralGeometryScript.cast_ray({}, tie_panel_metrics, tie_panel_states, tie_active_edges, Vector3(0.0, 0.0, -5.0), Vector3(0.0, 0.0, 1.0), 20.0, "aft")
	_check(
		not fore_tie_hits.is_empty() and str(fore_tie_hits[0].get("id", "")) == "p_fore"
		and not aft_tie_hits.is_empty() and str(aft_tie_hits[0].get("id", "")) == "p_aft",
		"Equal-distance panel hits break ties in favor of the panel facing the impact arc."
	)

	var hover_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, single_nodes, single_edges, single_panels)
	var hover_state: Dictionary = hover_fixture["state"]
	StructuralCombatScript.apply_edge_damage(hover_state, "e000", 30.0, {"weapon": "Heavy Rail", "weapon_id": "heavy_rail", "source_id": "Smoke Attacker", "tick": 7})
	var hover_text: String = StructuralCombatScript.format_edge_hover(hover_state, "e000")
	var edge_debug_data: Array[Dictionary] = StructuralCombatScript.get_edge_debug_data(hover_state)
	var hover_edge_debug: Dictionary = edge_debug_data[0] if not edge_debug_data.is_empty() else {}
	var hover_panel_debug: Array[Dictionary] = StructuralCombatScript.get_panel_debug_data(hover_state)
	var hover_panel_entry: Dictionary = hover_panel_debug[0] if not hover_panel_debug.is_empty() else {}
	_check(
		hover_text.contains("material steel") and hover_text.contains("type i_beam") and hover_text.contains("| active |")
		and hover_text.contains("%.1f / %.1f effective" % [steel_i_beam - 30.0, steel_i_beam])
		and hover_text.contains("base %.1f" % steel_i_beam) and hover_text.contains("fatigue -0%")
		and hover_text.contains("last damage: Heavy Rail 30.0 dmg (Smoke Attacker)"),
		"Battle hover readout includes material, girder type, status, current/effective integrity, fatigue, and last damage."
	)
	_check(
		str(hover_edge_debug.get("material", "")) == "steel" and str(hover_edge_debug.get("girder_type", "")) == "i_beam"
		and absf(float(hover_edge_debug.get("current_integrity", 0.0)) - (steel_i_beam - 30.0)) < 0.001
		and absf(float(hover_edge_debug.get("effective_integrity", 0.0)) - steel_i_beam) < 0.001
		and str((hover_edge_debug.get("last_damage", {}) as Dictionary).get("weapon", "")) == "Heavy Rail"
		and str(hover_panel_entry.get("state", "")) == "intact"
		and (hover_panel_entry.get("corners", []) as Array).size() == 4
		and str(hover_panel_entry.get("primary_arc", "")) == "starboard",
		"Debug data getters expose edge integrity/fatigue/last-damage and panel quad state."
	)
	var hover_edge_ray: Dictionary = StructuralCombatScript.find_edge_for_ray(hover_state, ship_ray_origin, ship_ray_direction, 40.0)
	_check(str(hover_edge_ray.get("edge_id", "")) == "e000" and float(hover_edge_ray.get("distance", -1.0)) > 0.0, "Hover ray helper resolves the nearest active girder to a world-space ray.")

	var em_dash := "\u2014"
	var exact_log := "Girder e001 (aluminum cross_brace) severed by Heavy Rail " + em_dash + " section detached: n001,n002"
	var exact_log_no_section := "Girder e000 (steel i_beam) severed by Rail Cannon " + em_dash + " section detached: none"
	_check(
		StructuralCombatScript.format_battle_log_line("e001", "aluminum", "cross_brace", "Heavy Rail", ["n002", "n001"]) == exact_log
		and StructuralCombatScript.format_battle_log_line("e000", "steel", "i_beam", "Rail Cannon", []) == exact_log_no_section,
		"Battle log lines use the documented girder/material/type/weapon/island format."
	)

func _graph_source(nodes: Array, edges: Array, panels: Array = [], modules: Array = [], fatigue: Dictionary = {}, hull_class: String = "kestrel_corvette", links: Array = []) -> Dictionary:
	return {
		"version": 4,
		"hull_class": hull_class,
		"grid_unit": 0.5,
		"nodes": nodes,
		"edges": edges,
		"panels": panels,
		"modules": modules,
		"links": links,
		"fatigue": fatigue
	}

func _resource_route_fixture() -> Dictionary:
	return _graph_source(
		[
			_node_record("core", 0.0, 0.0, 0.0),
			_node_record("n1", 4.0, 0.0, 0.0),
			_node_record("n2", 4.0, 2.0, 0.0)
		],
		[
			_edge_record("e0", "core", "n1", "steel", "keel_beam"),
			_edge_record("e1", "n1", "n2", "steel", "keel_beam")
		],
		[],
		[
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [1.0, 0.0, 0.0]},
			{"id": "m001", "node": "n2", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
			{"id": "m002", "node": "n1", "type": "fuel_tank_medium", "normal": [-1.0, 0.0, 0.0]},
			{"id": "m003", "node": "core", "type": "plasma_drive", "normal": [-1.0, 0.0, 0.0]}
		],
		{},
		"bastion_frigate"
	)

func _pressure_volumetric_design(hull_id: String, components: Dictionary, shipbuilding: Dictionary):
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, components)
	return ShipDesignScript.from_dict(blueprint, shipbuilding)

func _pressure_state_for(design, hull_id: String, hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> Dictionary:
	var hull: Dictionary = _hull_by_id(hulls, hull_id)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
	return StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), shipbuilding, combat, hull, components)

func _pressure_box_graph(prefix: String, hx: float, hy: float, hz: float, include_core: bool = false, module_type: String = "") -> Dictionary:
	var nodes: Array = []
	var edges: Array = []
	var panels: Array = []
	if include_core:
		nodes.append({"id": "core", "pos": [0.0, 0.0, 0.0]})
	if module_type != "":
		pass
	var top_a := {"id": prefix + "_top_a", "pos": [-hx, hy, 0.0]}
	var top_b := {"id": prefix + "_top_b", "pos": [hx, hy, 0.0]}
	var bot_a := {"id": prefix + "_bot_a", "pos": [-hx, -hy, 0.0]}
	var bot_b := {"id": prefix + "_bot_b", "pos": [hx, -hy, 0.0]}
	var sp_a := {"id": prefix + "_sp_a", "pos": [-hx, 0.0, hz]}
	var sp_b := {"id": prefix + "_sp_b", "pos": [hx, 0.0, hz]}
	var sn_a := {"id": prefix + "_sn_a", "pos": [-hx, 0.0, -hz]}
	var sn_b := {"id": prefix + "_sn_b", "pos": [hx, 0.0, -hz]}
	var bp_a := {"id": prefix + "_bp_a", "pos": [hx, 0.0, -hz]}
	var bp_b := {"id": prefix + "_bp_b", "pos": [hx, 0.0, hz]}
	var bs_a := {"id": prefix + "_bs_a", "pos": [-hx, 0.0, -hz]}
	var bs_b := {"id": prefix + "_bs_b", "pos": [-hx, 0.0, hz]}
	nodes.append_array([top_a, top_b, bot_a, bot_b, sp_a, sp_b, sn_a, sn_b, bp_a, bp_b, bs_a, bs_b])
	var defs: Array = [
		[top_a, top_b, "+y", 2.0 * hz], [bot_a, bot_b, "-y", 2.0 * hz],
		[sp_a, sp_b, "+z", 2.0 * hy], [sn_a, sn_b, "-z", 2.0 * hy],
		[bp_a, bp_b, "+x", 2.0 * hy], [bs_a, bs_b, "-x", 2.0 * hy]
	]
	var edge_index := 0
	var panel_index := 0
	for raw_def in defs:
		var entry: Array = raw_def
		var edge_id := "%s_e%d" % [prefix, edge_index]
		edge_index += 1
		edges.append({"id": edge_id, "a": str((entry[0] as Dictionary).id), "b": str((entry[1] as Dictionary).id), "material": "steel", "girder_type": "i_beam", "section_rating": 0.0})
		panels.append({"id": "%s_p%d" % [prefix, panel_index], "edge": edge_id, "face": str(entry[2]), "material": "steel", "thickness": 0.05, "span": float(entry[3]), "shell": true})
		panel_index += 1
	return {"nodes": nodes, "edges": edges, "panels": panels}

func _pressure_box_design(components: Dictionary, shipbuilding: Dictionary, double_hull: bool = false):
	var graph := {
		"version": 4,
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [{"id": "core", "pos": [0.0, 0.0, 0.0]}],
		"edges": [],
		"panels": [],
		"modules": [{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]}],
		"links": [],
		"fatigue": {}
	}
	var outer := _pressure_box_graph("o", 6.0, 2.0, 4.0)
	(graph["nodes"] as Array).append_array(outer["nodes"])
	(graph["edges"] as Array).append_array(outer["edges"])
	(graph["panels"] as Array).append_array(outer["panels"])
	if double_hull:
		var inner := _pressure_box_graph("i", 2.0, 1.0, 1.5)
		(graph["nodes"] as Array).append_array(inner["nodes"])
		(graph["edges"] as Array).append_array(inner["edges"])
		(graph["panels"] as Array).append_array(inner["panels"])
	var host_nodes: Array = []
	for raw_node in graph["nodes"]:
		if raw_node is Dictionary and not str((raw_node as Dictionary).get("id", "")).begins_with("core"):
			if str((raw_node as Dictionary).get("id", "")).ends_with("_a"):
				host_nodes.append(str((raw_node as Dictionary).get("id", "")))
	var connect_index := 0
	for node_id in host_nodes:
		(graph["edges"] as Array).append({"id": "c_%d" % connect_index, "a": "core", "b": node_id, "material": "steel", "girder_type": "truss_strut", "section_rating": 0.0})
		connect_index += 1
	return ShipDesignScript.from_dict(graph, shipbuilding)

func _pressure_compartment_signature(state: Dictionary) -> String:
	var topology: Dictionary = state.get("compartments", {})
	var parts := PackedStringArray()
	for raw_id in topology.get("order", []):
		var comp_id := str(raw_id)
		var comp: Dictionary = (topology.get("compartments", {}) as Dictionary).get(comp_id, {})
		var boundary_ids := PackedStringArray()
		for raw_boundary in comp.get("boundaries", []):
			if raw_boundary is Dictionary:
				boundary_ids.append(str((raw_boundary as Dictionary).get("panel_id", "")))
		parts.append("%s:V=%.3f:P=%.3f:seed=%s:mods=%s:cells=%d:bnd=%s" % [
			comp_id, float(comp.get("volume", 0.0)), float(comp.get("pressure", 0.0)),
			str(bool(comp.get("seeded", false))), str(comp.get("module_ids", [])),
			(comp.get("cells", []) as Array).size(), ",".join(boundary_ids)])
	return "|".join(parts)

func _pressure_largest_external_panel(state: Dictionary, compartment_id: String, smallest: bool = false) -> Dictionary:
	var comp: Dictionary = state.get("compartments", {}).get("compartments", {}).get(compartment_id, {})
	var best: Dictionary = {}
	var best_area := -1.0 if not smallest else INF
	for raw_boundary in comp.get("boundaries", []):
		if not (raw_boundary is Dictionary):
			continue
		var boundary: Dictionary = raw_boundary
		if not str(boundary.get("neighbor", "")).is_empty():
			continue
		var area := float(boundary.get("area", 0.0))
		if (not smallest and area > best_area) or (smallest and area < best_area):
			best_area = area
			best = boundary
	return best

func _run_pressure_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var pressure_cfg: Dictionary = combat.get("pressure", {}) if combat.get("pressure", {}) is Dictionary else {}
	var explosive_cfg: Dictionary = pressure_cfg.get("explosive", {}) if pressure_cfg.get("explosive", {}) is Dictionary else {}
	var shock_cfg: Dictionary = pressure_cfg.get("shock", {}) if pressure_cfg.get("shock", {}) is Dictionary else {}
	var load_cfg: Dictionary = pressure_cfg.get("pressure_load", {}) if pressure_cfg.get("pressure_load", {}) is Dictionary else {}
	var fx_cfg: Dictionary = pressure_cfg.get("fx", {}) if pressure_cfg.get("fx", {}) is Dictionary else {}
	_check(
		bool(pressure_cfg.get("enabled", false))
		and absf(float(pressure_cfg.get("cell_size", 0.0)) - 1.0) < 0.001
		and int(pressure_cfg.get("max_cells", 0)) == 4096
		and (pressure_cfg.get("pressurized_seeds", []) as Array).has("crew")
		and (pressure_cfg.get("pressurized_seeds", []) as Array).has("bridge")
		and (pressure_cfg.get("pressurized_seeds", []) as Array).has("reactor")
		and absf(float(pressure_cfg.get("initial_kpa", 0.0)) - 101.3) < 0.001
		and float(pressure_cfg.get("discharge_coefficient", 0.0)) > 0.0
		and float(pressure_cfg.get("equalization_conductance", 0.0)) > 0.0
		and float(pressure_cfg.get("breach_area_fraction", 0.0)) > 0.0
		and float(pressure_cfg.get("breach_area_min_fraction", 0.0)) > 0.0
		and float(pressure_cfg.get("breach_area_max_fraction", 0.0)) > 0.0
		and absf(float(pressure_cfg.get("max_impulse_dv", 0.0)) - 6.0) < 0.001
		and int(pressure_cfg.get("max_cascade_depth", 0)) == 2
		and explosive_cfg.has("min_drop_rate_kpa_per_s") and explosive_cfg.has("min_area_volume_ratio")
		and absf(float(shock_cfg.get("duration", 0.0)) - 4.0) < 0.001
		and absf(float(shock_cfg.get("accuracy_multiplier", 0.0)) - 0.8) < 0.001
		and absf(float(shock_cfg.get("turn_multiplier", 0.0)) - 0.7) < 0.001
		and load_cfg.has("base_damage") and load_cfg.has("damaged_weight") and load_cfg.has("max_damage")
		and fx_cfg.has("max_vapor_per_tick") and fx_cfg.has("emission_rate_scale") and fx_cfg.has("color"),
		"data/combat.json pressure block declares cell grid, seeds, flow constants, thresholds, impulse cap, cascade depth, shock, loads, and FX caps."
	)
	# Derivation determinism on the volumetric Leviathan shell.
	var leviathan_design = _pressure_volumetric_design("leviathan_destroyer", components, shipbuilding)
	var leviathan_blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("leviathan_destroyer", components)
	var reversed_blueprint: Dictionary = leviathan_blueprint.duplicate(true)
	(reversed_blueprint["nodes"] as Array).reverse()
	(reversed_blueprint["edges"] as Array).reverse()
	(reversed_blueprint["panels"] as Array).reverse()
	(reversed_blueprint["modules"] as Array).reverse()
	var reversed_design = ShipDesignScript.from_dict(reversed_blueprint, shipbuilding)
	var leviathan_state: Dictionary = _pressure_state_for(leviathan_design, "leviathan_destroyer", hulls, components, combat, shipbuilding)
	var reversed_state: Dictionary = _pressure_state_for(reversed_design, "leviathan_destroyer", hulls, components, combat, shipbuilding)
	var leviathan_sig := _pressure_compartment_signature(leviathan_state)
	var reversed_sig := _pressure_compartment_signature(reversed_state)
	_check(
		not leviathan_sig.is_empty() and leviathan_sig == reversed_sig
		and (leviathan_state.get("compartments", {}).get("order", []) as Array).size() == 1
		and bool(leviathan_state.get("compartments", {}).get("compartments", {}).get("A", {}).get("seeded", false)),
		"Compartment derivation is deterministic under blueprint ordering and seeds the enclosed Leviathan volume at 101.3 kPa."
	)
	# Double-hull: seeded inner compartment plus 0 kPa confined void.
	var double_design = _pressure_box_design(components, shipbuilding, true)
	var double_state: Dictionary = _pressure_state_for(double_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var double_compartments: Dictionary = double_state.get("compartments", {}).get("compartments", {})
	var seeded_id := ""
	var void_id := ""
	for raw_id in double_state.get("compartments", {}).get("order", []):
		var comp_id := str(raw_id)
		var comp: Dictionary = double_compartments.get(comp_id, {})
		if bool(comp.get("seeded", false)):
			seeded_id = comp_id
		else:
			void_id = comp_id
	_check(
		not seeded_id.is_empty() and not void_id.is_empty()
		and absf(float(double_compartments[seeded_id].get("pressure", 0.0)) - 101.3) < 0.001
		and absf(float(double_compartments[void_id].get("pressure", 0.0))) < 0.001
		and float(double_compartments[seeded_id].get("volume", 0.0)) > 0.0
		and float(double_compartments[void_id].get("volume", 0.0)) > 0.0,
		"Double-hull derivation separates a seeded 101.3 kPa inner compartment from a 0 kPa confined void."
	)
	# Breach-area scaling: intact 0, breached fraction scales with damage, destroyed is full area.
	var area_design = _pressure_box_design(components, shipbuilding, false)
	var area_state: Dictionary = _pressure_state_for(area_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var area_panel := _pressure_largest_external_panel(area_state, "A", false)
	var area_pid := str(area_panel.get("panel_id", ""))
	var area_metric: Dictionary = area_state.get("panel_metrics", {}).get(area_pid, {})
	var full_area := float(area_metric.get("length", 0.0)) * float(area_metric.get("span", 0.0))
	var area_base := float(area_state.get("panel_base_integrity", {}).get(area_pid, 0.0))
	var intact_opening := PressureSystemScript.opening_area(area_state, area_pid)
	StructuralCombatScript.apply_panel_damage(area_state, area_pid, area_base * 0.45, {"weapon": "Pressure Test"})
	var breached_open_small := PressureSystemScript.opening_area(area_state, area_pid)
	StructuralCombatScript.apply_panel_damage(area_state, area_pid, area_base * 0.25, {"weapon": "Pressure Test"})
	var breached_open_large := PressureSystemScript.opening_area(area_state, area_pid)
	StructuralCombatScript.apply_panel_damage(area_state, area_pid, area_base * 2.0, {"weapon": "Pressure Test"})
	var destroyed_open := PressureSystemScript.opening_area(area_state, area_pid)
	var min_fraction := float(pressure_cfg.get("breach_area_min_fraction", 0.0))
	var max_fraction := float(pressure_cfg.get("breach_area_max_fraction", 1.0))
	_check(
		intact_opening == 0.0 and breached_open_small > 0.0 and breached_open_small < breached_open_large
		and breached_open_large <= full_area * max_fraction + 0.001
		and breached_open_small >= full_area * min_fraction - 0.001
		and absf(destroyed_open - full_area) < 0.001,
		"Opening area is zero intact, scales monotonically with breach damage within configured fraction bounds, and is full panel area when destroyed."
	)
	# Monotonic exponential decay to vacuum.
	var decay_design = _pressure_box_design(components, shipbuilding, false)
	var decay_state: Dictionary = _pressure_state_for(decay_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var decay_panel := _pressure_largest_external_panel(decay_state, "A", false)
	var decay_pid := str(decay_panel.get("panel_id", ""))
	var decay_base := float(decay_state.get("panel_base_integrity", {}).get(decay_pid, 0.0))
	StructuralCombatScript.apply_panel_damage(decay_state, decay_pid, decay_base * 2.0, {"weapon": "Pressure Test"})
	var decay_eval: Dictionary = PressureSystemScript.evaluate_topology(decay_state, {"tick": 1})
	var decay_area := PressureSystemScript.opening_area(decay_state, decay_pid)
	var decay_volume := float(decay_state["compartments"]["compartments"]["A"].get("volume", 1.0))
	var decay_p0 := float(decay_state["compartments"]["compartments"]["A"].get("pressure", 0.0))
	var decay_k := float(pressure_cfg.get("discharge_coefficient", 0.0))
	var monotonic := true
	var previous_pressure := decay_p0
	for step in range(60):
		PressureSystemScript.tick(decay_state, 1.0 / 60.0, step)
		var current_pressure := float(decay_state["compartments"]["compartments"]["A"].get("pressure", 0.0))
		if current_pressure > previous_pressure + 0.000001:
			monotonic = false
		previous_pressure = current_pressure
	var expected_p := decay_p0 * exp(-decay_k * decay_area / maxf(decay_volume, 0.000001) * 1.0)
	_check(
		not (decay_eval.get("explosives", []) as Array).is_empty()
		and absf(previous_pressure - expected_p) < 0.01 and monotonic and previous_pressure < decay_p0,
		"Vent-to-vacuum follows p_next = p * exp(-k * A_open / V * dt) monotonically across fixed ticks."
	)
	# Connected equalization conserves p*V and never overshoots.
	var equal_design = _pressure_box_design(components, shipbuilding, true)
	var equal_state: Dictionary = _pressure_state_for(equal_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var equal_inner_id := ""
	var equal_void_id := ""
	for raw_id in equal_state.get("compartments", {}).get("order", []):
		var comp_id := str(raw_id)
		if bool(equal_state["compartments"]["compartments"][comp_id].get("seeded", false)):
			equal_inner_id = comp_id
		else:
			equal_void_id = comp_id
	var exchange_panel_id := ""
	var inner_comp: Dictionary = equal_state["compartments"]["compartments"][equal_inner_id]
	for raw_boundary in inner_comp.get("boundaries", []):
		if raw_boundary is Dictionary and str((raw_boundary as Dictionary).get("neighbor", "")) == equal_void_id:
			exchange_panel_id = str((raw_boundary as Dictionary).get("panel_id", ""))
			break
	var exchange_base := float(equal_state.get("panel_base_integrity", {}).get(exchange_panel_id, 0.0))
	StructuralCombatScript.apply_panel_damage(equal_state, exchange_panel_id, exchange_base * 2.0, {"weapon": "Pressure Test"})
	var equal_eval: Dictionary = PressureSystemScript.evaluate_topology(equal_state, {"tick": 1})
	var total_gas_before := 0.0
	for raw_key in equal_state["compartments"]["compartments"].keys():
		total_gas_before += float(equal_state["compartments"]["compartments"][raw_key].get("gas_mass", 0.0))
	var high_before := float(inner_comp.get("pressure", 0.0))
	var low_before := float(equal_state["compartments"]["compartments"][equal_void_id].get("pressure", 0.0))
	var no_overshoot := true
	for step in range(600):
		PressureSystemScript.tick(equal_state, 1.0 / 60.0, step)
		var high_now := float(equal_state["compartments"]["compartments"][equal_inner_id].get("pressure", 0.0))
		var low_now := float(equal_state["compartments"]["compartments"][equal_void_id].get("pressure", 0.0))
		if high_now < low_before - 0.0001 or low_now > high_before + 0.0001 or high_now < low_now - 0.001:
			no_overshoot = false
	var total_gas_after := 0.0
	for raw_key in equal_state["compartments"]["compartments"].keys():
		total_gas_after += float(equal_state["compartments"]["compartments"][raw_key].get("gas_mass", 0.0))
	var final_diff := absf(float(equal_state["compartments"]["compartments"][equal_inner_id].get("pressure", 0.0)) - float(equal_state["compartments"]["compartments"][equal_void_id].get("pressure", 0.0)))
	_check(
		not (equal_eval.get("events", []) as Array).is_empty()
		and absf(total_gas_after - total_gas_before) < 0.001
		and no_overshoot and final_diff < 0.1 and high_before > low_before,
		"Connected compartments equalize through a breached internal panel conserving p*V without overshoot."
	)
	# Threshold classification: small breach leaks, destroyed panel blows out once per crossing.
	var class_design = _pressure_volumetric_design("bastion_frigate", components, shipbuilding)
	var class_state: Dictionary = _pressure_state_for(class_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var class_panel := _pressure_largest_external_panel(class_state, "A", true)
	var class_pid := str(class_panel.get("panel_id", ""))
	var class_base := float(class_state.get("panel_base_integrity", {}).get(class_pid, 0.0))
	StructuralCombatScript.apply_panel_damage(class_state, class_pid, class_base * 0.45, {"weapon": "Pressure Test"})
	var small_eval: Dictionary = PressureSystemScript.evaluate_topology(class_state, {"tick": 1})
	var small_explosives := (small_eval.get("explosives", []) as Array).size()
	var small_kinds: Array = []
	for raw_event in small_eval.get("events", []):
		if raw_event is Dictionary:
			small_kinds.append(str((raw_event as Dictionary).get("kind", "")))
	StructuralCombatScript.apply_panel_damage(class_state, class_pid, class_base * 2.0, {"weapon": "Pressure Test"})
	var blow_eval: Dictionary = PressureSystemScript.evaluate_topology(class_state, {"tick": 2})
	var blow_kinds: Array = []
	for raw_event in blow_eval.get("events", []):
		if raw_event is Dictionary:
			blow_kinds.append(str((raw_event as Dictionary).get("kind", "")))
	var repeat_eval: Dictionary = PressureSystemScript.evaluate_topology(class_state, {"tick": 3})
	_check(
		small_explosives == 0 and small_kinds.has("compartment_breached") and small_kinds.has("venting_started")
		and (blow_eval.get("explosives", []) as Array).size() == 1 and blow_kinds.has("explosive_decompression")
		and (repeat_eval.get("explosives", []) as Array).is_empty(),
		"A small breach never classifies explosive; destroying the shell blows out once and never retriggers per tick."
	)
	# Double-hull vacuum buffer: outer breach vents only the void, inner holds until its shell breaches.
	var buffer_design = _pressure_box_design(components, shipbuilding, true)
	var buffer_state: Dictionary = _pressure_state_for(buffer_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var buffer_seeded_id := ""
	var buffer_void_id := ""
	for raw_id in buffer_state.get("compartments", {}).get("order", []):
		var comp_id := str(raw_id)
		if bool(buffer_state["compartments"]["compartments"][comp_id].get("seeded", false)):
			buffer_seeded_id = comp_id
		else:
			buffer_void_id = comp_id
	var outer_panel := _pressure_largest_external_panel(buffer_state, buffer_void_id, false)
	var outer_pid := str(outer_panel.get("panel_id", ""))
	var outer_base := float(buffer_state.get("panel_base_integrity", {}).get(outer_pid, 0.0))
	StructuralCombatScript.apply_panel_damage(buffer_state, outer_pid, outer_base * 2.0, {"weapon": "Pressure Test", "tick": 1})
	var outer_finalize: Dictionary = StructuralCombatScript.finalize_pending_severing(buffer_state, {"weapon": "Pressure Test", "tick": 1})
	var outer_kinds: Array = []
	for raw_event in outer_finalize.get("pressure_events", []):
		if raw_event is Dictionary:
			outer_kinds.append(str((raw_event as Dictionary).get("kind", "")))
	var inner_pressure_after_outer := float(buffer_state["compartments"]["compartments"][buffer_seeded_id].get("pressure", 0.0))
	var inner_before_inner_breach := inner_pressure_after_outer
	for step in range(120):
		PressureSystemScript.tick(buffer_state, 1.0 / 60.0, step)
	inner_pressure_after_outer = float(buffer_state["compartments"]["compartments"][buffer_seeded_id].get("pressure", 0.0))
	var inner_panel := _pressure_largest_external_panel(buffer_state, buffer_seeded_id, false)
	var inner_boundary: Dictionary = {}
	var inner_comp_lookup: Dictionary = buffer_state["compartments"]["compartments"][buffer_seeded_id]
	for raw_boundary in inner_comp_lookup.get("boundaries", []):
		if raw_boundary is Dictionary and str((raw_boundary as Dictionary).get("neighbor", "")) == buffer_void_id:
			inner_boundary = raw_boundary
			break
	var inner_pid := str(inner_boundary.get("panel_id", ""))
	var inner_base := float(buffer_state.get("panel_base_integrity", {}).get(inner_pid, 0.0))
	StructuralCombatScript.apply_panel_damage(buffer_state, inner_pid, inner_base * 2.0, {"weapon": "Pressure Test", "tick": 2})
	var inner_finalize: Dictionary = StructuralCombatScript.finalize_pending_severing(buffer_state, {"weapon": "Pressure Test", "tick": 2})
	var inner_kinds: Array = []
	for raw_event in inner_finalize.get("pressure_events", []):
		if raw_event is Dictionary:
			inner_kinds.append(str((raw_event as Dictionary).get("kind", "")))
	for step in range(120):
		PressureSystemScript.tick(buffer_state, 1.0 / 60.0, step)
	var inner_pressure_after_inner_breach := float(buffer_state["compartments"]["compartments"][buffer_seeded_id].get("pressure", 0.0))
	_check(
		outer_kinds.has("compartment_breached") and not outer_kinds.has("explosive_decompression")
		and absf(inner_before_inner_breach - 101.3) < 0.001
		and absf(inner_pressure_after_outer - 101.3) < 0.001
		and inner_kinds.has("compartment_breached")
		and inner_pressure_after_inner_breach < inner_before_inner_breach - 0.01,
		"Outer shell breach vents only the 0 kPa void; the inner seeded compartment holds until its own shell breaches."
	)
	# Pressure load uses existing damage functions with pressure_load cause and bounded cascade depth.
	var load_design = _pressure_box_design(components, shipbuilding, false)
	var load_state: Dictionary = _pressure_state_for(load_design, "bastion_frigate", hulls, components, combat, shipbuilding)
	var load_panel := _pressure_largest_external_panel(load_state, "A", false)
	var load_pid := str(load_panel.get("panel_id", ""))
	var load_base := float(load_state.get("panel_base_integrity", {}).get(load_pid, 0.0))
	StructuralCombatScript.apply_panel_damage(load_state, load_pid, load_base * 2.0, {"weapon": "Pressure Test", "tick": 7})
	var load_finalize: Dictionary = StructuralCombatScript.finalize_pending_severing(load_state, {"weapon": "Pressure Test", "tick": 7})
	var load_records: Array = load_finalize.get("pressure_loads", [])
	var max_depth_seen := 0
	var has_pressure_cause := false
	for raw_load in load_records:
		if raw_load is Dictionary:
			max_depth_seen = maxi(max_depth_seen, int((raw_load as Dictionary).get("cascade_depth", 0)))
			if str((raw_load as Dictionary).get("cause", "")) == "pressure_load":
				has_pressure_cause = true
	for raw_panel_id in load_state.get("panel_last_damage", {}).keys():
		if raw_panel_id != load_pid and str((load_state["panel_last_damage"][raw_panel_id] as Dictionary).get("cause", "")) == "pressure_load":
			has_pressure_cause = true
			break
	_check(
		not load_records.is_empty() and has_pressure_cause
		and max_depth_seen <= int(pressure_cfg.get("max_cascade_depth", 2))
		and not (load_finalize.get("explosive_events", []) as Array).is_empty(),
		"Explosive decompression applies pressure_load damage through existing panel/edge functions within the cascade depth cap."
	)

func _module_fuel_fixture_graph() -> Dictionary:
	return _graph_source(
		[
			_node_record("core", 0.0, 0.0, 0.0),
			_node_record("n1", 2.0, 0.0, 0.0),
			_node_record("n2", 2.0, 0.0, 2.0),
			_node_record("n3", 0.0, 0.0, 2.0)
		],
		[
			_edge_record("e000", "core", "n1", "steel", "i_beam"),
			_edge_record("e001", "n1", "n2", "steel", "i_beam"),
			_edge_record("e002", "n2", "n3", "steel", "i_beam"),
			_edge_record("e003", "n3", "core", "steel", "i_beam")
		],
		[],
		[
			{"id": "m_reactor", "node": "core", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_engine", "node": "n1", "type": "plasma_drive", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_tank", "node": "n3", "type": "fuel_tank_small", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_dc", "node": "n2", "type": "damage_control", "normal": [0.0, 1.0, 0.0]},
			{"id": "m_weapon", "node": "n2", "type": "pulse_laser", "normal": [1.0, 0.0, 0.0]},
			{"id": "m_shield", "node": "n1", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]}
		],
		{},
		"bastion_frigate"
	)

func _module_fuel_state(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary, override_components: Dictionary = {}) -> Dictionary:
	var design = ShipDesignScript.from_dict(_module_fuel_fixture_graph(), shipbuilding)
	ResourceNetworkScript.auto_route_missing(design, components, shipbuilding)
	var hull: Dictionary = _hull_by_id(hulls, "bastion_frigate")
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), shipbuilding, combat, hull, components)
	return {"design": design, "stats": stats, "state": state, "hull": hull}

func _run_module_fuel_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var structural: Dictionary = combat.get("structural", {}) if combat.get("structural", {}) is Dictionary else {}
	var module_cfg: Dictionary = structural.get("integrity", {}).get("module_integrity", {}) if structural.get("integrity", {}).get("module_integrity", {}) is Dictionary else {}
	var fuel_cfg: Dictionary = combat.get("fuel_runtime", {}) if combat.get("fuel_runtime", {}) is Dictionary else {}
	var fuel_fx_cfg: Dictionary = fuel_cfg.get("fx", {}) if fuel_cfg.get("fx", {}) is Dictionary else {}
	var multipliers: Dictionary = module_cfg.get("category_multipliers", {}) if module_cfg.get("category_multipliers", {}) is Dictionary else {}
	_check(
		bool(fuel_cfg.get("enabled", false))
		and float(fuel_cfg.get("tank_conductance", 0.0)) > 0.0
		and float(fuel_cfg.get("line_volume_tonnes", 0.0)) > 0.0
		and fuel_fx_cfg.get("color", "") == "palette:fx.fuel.mist"
		and float(fuel_fx_cfg.get("max_mist_per_tick", 0)) > 0.0
		and float(module_cfg.get("per_mass_point", 0.0)) > 0.0
		and float(module_cfg.get("breach_ratio", 0.0)) > 0.0
		and multipliers.has("reactor") and multipliers.has("fuel_tank") and multipliers.has("weapon")
		and float(multipliers.get("reactor", 0.0)) > float(multipliers.get("weapon", 0.0))
		and float(multipliers.get("weapon", 0.0)) > float(multipliers.get("fuel_tank", 0.0)),
		"data/combat.json declares module integrity ratios/category multipliers (reactor tough, weapon medium, fuel tank fragile) and fuel runtime conductance/line volume/FX caps."
	)

	# Ray ordering across panels, modules, and edges: distance, panel, arc match, module, stable ID.
	var tie_panel_metrics := {
		"p_a": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE, "primary_arc": "aft", "edge": "e_panel"},
		"p_b": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE, "primary_arc": "fore", "edge": "e_panel2"}
	}
	var tie_edge_metrics := {
		"e_a": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE}
	}
	var tie_module_metrics := {
		"m_a": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE, "primary_arc": "fore"},
		"m_b": {"center": Vector3.ZERO, "basis": Basis.IDENTITY, "half_extents": Vector3.ONE, "primary_arc": "aft"}
	}
	var tie_hits: Array = StructuralGeometryScript.cast_ray(
		tie_edge_metrics, tie_panel_metrics, {"p_a": "intact", "p_b": "intact"},
		{"e_panel": true, "e_panel2": true, "e_a": true},
		Vector3(0.0, 0.0, -5.0), Vector3(0.0, 0.0, 1.0), 20.0, "fore",
		tie_module_metrics, {"m_a": "intact", "m_b": "intact"}
	)
	var tie_ids: Array[String] = []
	for raw_hit in tie_hits:
		tie_ids.append(str((raw_hit as Dictionary).get("id", "")))
	var destroyed_skip_hits: Array = StructuralGeometryScript.cast_ray(
		tie_edge_metrics, tie_panel_metrics, {"p_a": "intact", "p_b": "intact"},
		{"e_panel": true, "e_panel2": true, "e_a": true},
		Vector3(0.0, 0.0, -5.0), Vector3(0.0, 0.0, 1.0), 20.0, "fore",
		tie_module_metrics, {"m_a": "destroyed", "m_b": "intact"}
	)
	var skip_ids: Array[String] = []
	for raw_hit in destroyed_skip_hits:
		skip_ids.append(str((raw_hit as Dictionary).get("id", "")))
	_check(
		tie_ids.size() == 5 and tie_ids[0] == "p_b" and tie_ids[1] == "p_a"
		and tie_ids[2] == "m_a" and tie_ids[3] == "m_b" and tie_ids[4] == "e_a"
		and not skip_ids.has("m_a"),
		"cast_ray resolves panel > arc match > module > edge ties and excludes destroyed modules from the active set."
	)

	# Integrity derivation from mass, per_mass_point, category multiplier, and optional component multiplier.
	var instance: Dictionary = _module_fuel_state(hulls, components, combat, shipbuilding)
	var state: Dictionary = instance.get("state", {})
	var per_mass := float(module_cfg.get("per_mass_point", 1.0))
	var expected_tank := float(components.get("fuel_tank_small", {}).get("mass", 0.0)) * per_mass * float(multipliers.get("fuel_tank", 1.0))
	var expected_reactor := float(components.get("fusion_core", {}).get("mass", 0.0)) * per_mass * float(multipliers.get("reactor", 1.0))
	var expected_weapon := float(components.get("pulse_laser", {}).get("mass", 0.0)) * per_mass * float(multipliers.get("weapon", 1.0))
	var override_components: Dictionary = components.duplicate(true)
	override_components["pulse_laser"]["integrity_multiplier"] = 1.5
	var override_instance: Dictionary = _module_fuel_state(hulls, override_components, combat, shipbuilding)
	var override_state: Dictionary = override_instance.get("state", {})
	_check(
		absf(float(state.get("module_base_integrity", {}).get("m_tank", 0.0)) - expected_tank) < 0.001
		and absf(float(state.get("module_base_integrity", {}).get("m_reactor", 0.0)) - expected_reactor) < 0.001
		and absf(float(state.get("module_base_integrity", {}).get("m_weapon", 0.0)) - expected_weapon) < 0.001
		and absf(float(override_state.get("module_base_integrity", {}).get("m_weapon", 0.0)) - expected_weapon * 1.5) < 0.001,
		"Module integrity derives from mass x per_mass_point x category multiplier with optional component integrity_multiplier."
	)

	# Stock spawn contract: intact modules, full tanks, seeded pressure, installed totals unchanged.
	var leviathan_blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("leviathan_destroyer", components)
	var leviathan_design = ShipDesignScript.from_dict(leviathan_blueprint, shipbuilding)
	var leviathan_hull: Dictionary = _hull_by_id(hulls, "leviathan_destroyer")
	var leviathan_stats: Dictionary = ShipCalculatorScript.calculate_design(leviathan_hull, leviathan_design, components, combat, shipbuilding)
	var leviathan_state: Dictionary = StructuralCombatScript.initialize_state(leviathan_design, leviathan_stats.get("load_result", {}), shipbuilding, combat, leviathan_hull, components)
	var stock_intact := not (leviathan_state.get("module_metrics", {}) as Dictionary).is_empty()
	for raw_module_id in (leviathan_state.get("module_state", {}) as Dictionary).keys():
		if str(leviathan_state["module_state"][raw_module_id]) != "intact":
			stock_intact = false
	var stock_tanks_full := not (leviathan_state.get("fuel_state", {}).get("tanks", {}) as Dictionary).is_empty()
	for raw_tank_id in (leviathan_state.get("fuel_state", {}).get("tanks", {}) as Dictionary).keys():
		var tank: Dictionary = leviathan_state["fuel_state"]["tanks"][raw_tank_id]
		if absf(float(tank.get("amount", 0.0)) - float(tank.get("capacity", 0.0))) > 0.001:
			stock_tanks_full = false
	var stock_pressure_ok := false
	for raw_comp_id in (leviathan_state.get("compartments", {}).get("compartments", {}) as Dictionary).keys():
		var comp: Dictionary = leviathan_state["compartments"]["compartments"][raw_comp_id]
		if bool(comp.get("seeded", false)) and float(comp.get("pressure", 0.0)) > 0.0:
			stock_pressure_ok = true
	var runtime_serialization_before := BlueprintSerializerScript.stringify(leviathan_design, false, shipbuilding)
	var runtime_serialization_clean := not runtime_serialization_before.contains("fuel_state") \
		and not runtime_serialization_before.contains("module_state") \
		and not runtime_serialization_before.contains("module_integrity") \
		and not runtime_serialization_before.contains("ruptured_link_ids") \
		and not runtime_serialization_before.contains("compartments")
	_check(
		stock_intact and stock_tanks_full and stock_pressure_ok
		and absf(float(leviathan_stats.get("delta_v", 0.0)) - float(ShipCalculatorScript.calculate_design(leviathan_hull, leviathan_design, components, combat, shipbuilding).get("delta_v", 0.0))) < 0.001
		and absf(float(leviathan_stats.get("usable_fuel", 0.0)) - float(leviathan_stats.get("fuel_capacity", 0.0))) < 0.001
		and runtime_serialization_clean,
		"Stock Leviathan spawns with intact modules, full tanks, seeded pressure, unchanged installed fuel/delta-v totals, and runtime state never serialized."
	)

	# Module state transitions and destroyed-module exclusion from snapshot/stats/supply graph.
	var module_state: Dictionary = state.get("module_state", {})
	var module_base := float(state.get("module_base_integrity", {}).get("m_weapon", 0.0))
	var breach_result: Dictionary = StructuralCombatScript.apply_module_damage(state, "m_weapon", module_base * 0.45, {"tick": 5, "cause": "weapon_impact"})
	var breached_ok := str(module_state.get("m_weapon", "")) == "breached" and not (breach_result.get("events", []) as Array).is_empty()
	var breach_event: Dictionary = (breach_result.get("events", []) as Array)[0] if not (breach_result.get("events", []) as Array).is_empty() else {}
	var destroy_result: Dictionary = StructuralCombatScript.apply_module_damage(state, "m_weapon", module_base * 2.0, {"tick": 6, "cause": "weapon_impact"})
	var destroy_kind_ok := false
	for raw_event in destroy_result.get("events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_destroyed" \
				and str((raw_event as Dictionary).get("cause", "")) == "weapon_impact":
			destroy_kind_ok = true
	var pressure_destroy_state: Dictionary = _module_fuel_state(hulls, components, combat, shipbuilding).get("state", {})
	var pressure_result: Dictionary = StructuralCombatScript.apply_module_damage(pressure_destroy_state, "m_tank", 999.0, {"tick": 9, "cause": "pressure_load"})
	var pressure_cause_ok := false
	for raw_event in pressure_result.get("events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_destroyed" \
				and str((raw_event as Dictionary).get("cause", "")) == "pressure_load":
			pressure_cause_ok = true
	var snapshot_after_destroy = StructuralCombatScript.build_live_snapshot(state)
	var snapshot_module_ids: Array = []
	for raw_module in snapshot_after_destroy.modules:
		if raw_module is Dictionary:
			snapshot_module_ids.append(str((raw_module as Dictionary).get("id", "")))
	var live_after_destroy: Dictionary = StructuralCombatScript.refresh_live_state(state, {"tick": 7}, "")
	var core_stats_after_destroy: Dictionary = ShipCalculatorScript.calculate_graph(
		instance.get("hull", {}), state.get("design"), components, combat, shipbuilding, live_after_destroy.get("live_evaluation", {})
	)
	_check(
		breached_ok and str(breach_event.get("kind", "")) == "module_breached"
		and str(module_state.get("m_weapon", "")) == "destroyed"
		and destroy_kind_ok and pressure_cause_ok
		and not snapshot_module_ids.has("m_weapon")
		and int(core_stats_after_destroy.get("weapon_count", -1)) == 0
		and float(core_stats_after_destroy.get("weapon_dps", 1.0)) <= 0.001,
		"Modules transition intact -> breached -> destroyed at data ratios, emit cause-tagged events, and destroyed modules leave the stats/evaluate_live snapshot."
	)

	# Tank vent: exponential 0.13.0 orifice model, monotonic to zero, start/end events only.
	var vent_instance: Dictionary = _module_fuel_state(hulls, components, combat, shipbuilding)
	var vent_state: Dictionary = vent_instance.get("state", {})
	var tank_id := "m_tank"
	var tank_base := float(vent_state.get("module_base_integrity", {}).get(tank_id, 0.0))
	var vent_breach: Dictionary = StructuralCombatScript.apply_module_damage(vent_state, tank_id, tank_base * 0.45, {"tick": 20, "cause": "weapon_impact"})
	var tank_ref: Dictionary = vent_state.get("fuel_state", {}).get("tanks", {}).get(tank_id, {})
	var vent_event_kinds: Dictionary = {}
	for raw_event in vent_breach.get("events", []):
		if raw_event is Dictionary:
			vent_event_kinds[str((raw_event as Dictionary).get("kind", ""))] = true
	var opening := float(tank_ref.get("opening_area", 0.0))
	var capacity := float(tank_ref.get("capacity", 0.0))
	var amount_before := float(tank_ref.get("amount", 0.0))
	var k := float(fuel_cfg.get("tank_conductance", 0.0))
	var dt := 1.0 / 60.0
	var expected_after_tick := amount_before * exp(-k * opening / maxf(capacity, 0.000001) * dt)
	FuelSystemScript.tick(vent_state, dt, 21)
	var amount_after_tick := float(vent_state["fuel_state"]["tanks"][tank_id].get("amount", 0.0))
	var monotonic := true
	var tick_events := 0
	var previous_amount := amount_after_tick
	for step in range(2400):
		var tick_result: Dictionary = FuelSystemScript.tick(vent_state, dt, 22 + step)
		tick_events += (tick_result.get("events", []) as Array).size()
		var current_amount := float(vent_state["fuel_state"]["tanks"][tank_id].get("amount", 0.0))
		if current_amount > previous_amount + 0.000001:
			monotonic = false
		previous_amount = current_amount
		if current_amount <= 0.0 and (vent_state["fuel_state"].get("active_tanks", []) as Array).is_empty():
			break
	var vent_final: Dictionary = FuelSystemScript.get_snapshot(vent_state)
	var final_kinds: Dictionary = {}
	var event_count_total := 0
	# Final event was emitted on the drying tick; capture its kind from state totals/log parity.
	_check(
		vent_event_kinds.has("module_breached") and vent_event_kinds.has("tank_ruptured") and vent_event_kinds.has("fuel_vented")
		and opening > 0.0 and absf(amount_after_tick - expected_after_tick) < 0.001
		and monotonic and float(vent_state["fuel_state"]["tanks"][tank_id].get("amount", 0.0)) == 0.0
		and (vent_state["fuel_state"].get("active_tanks", []) as Array).is_empty()
		and tick_events <= 2 and absf(float(vent_final.get("total_vented", 0.0)) - capacity) < 0.01
		and FuelSystemScript.get_emitters(vent_state).is_empty(),
		"Breached tank vents via the 0.13.0 orifice function with tank_conductance monotonically to zero using start/end events only (no per-tick spam)."
	)

	# Destroyed tank dumps remaining amount in one burst and cuts engine fuel feed.
	var dump_instance: Dictionary = _module_fuel_state(hulls, components, combat, shipbuilding)
	var dump_state: Dictionary = dump_instance.get("state", {})
	var dump_tank_capacity := float(dump_state.get("fuel_state", {}).get("tanks", {}).get("m_tank", {}).get("capacity", 0.0))
	var dump_result: Dictionary = StructuralCombatScript.apply_module_damage(dump_state, "m_tank", 999.0, {"tick": 30, "cause": "weapon_impact"})
	var dump_burst_amount := -1.0
	var dump_saw_tank_ruptured := false
	for raw_event in dump_result.get("events", []):
		if not (raw_event is Dictionary):
			continue
		var dump_event: Dictionary = raw_event
		if str(dump_event.get("kind", "")) == "tank_ruptured":
			dump_saw_tank_ruptured = true
		if str(dump_event.get("kind", "")) == "fuel_vented" and str(dump_event.get("phase", "")) == "burst":
			dump_burst_amount = float(dump_event.get("amount", 0.0))
	var dump_snapshot_after: Dictionary = FuelSystemScript.get_snapshot(dump_state)
	var dump_supply_map: Dictionary = FuelSystemScript.fuel_supply_map(dump_state)
	var dump_live: Dictionary = StructuralCombatScript.refresh_live_state(dump_state, {"tick": 31}, "")
	var dump_eval: Dictionary = dump_live.get("live_evaluation", {})
	_check(
		dump_saw_tank_ruptured and absf(dump_burst_amount - dump_tank_capacity) < 0.001
		and float(dump_snapshot_after.get("usable_remaining", -1.0)) == 0.0
		and absf(float(dump_supply_map.get("m_tank", -1.0))) < 0.001
		and not bool((dump_eval.get("module_states", {}) as Dictionary).get("m_engine", {}).get("fuel", true))
		and not bool((dump_eval.get("module_states", {}) as Dictionary).get("m_engine", {}).get("online", true)),
		"Destroyed tank emits tank_ruptured plus one fuel_vented burst for its remaining amount and removes fuel supply through evaluate_live."
	)

	# Link rupture by ray: line volume vented, blocked, engine offline, then damage-control auto-reroute restores.
	var link_instance: Dictionary = _module_fuel_state(hulls, components, combat, shipbuilding)
	var link_state: Dictionary = link_instance.get("state", {})
	var fuel_link: Dictionary = {}
	for raw_link in link_state.get("link_records", []):
		if raw_link is Dictionary and str((raw_link as Dictionary).get("resource_type", "")) == "fuel":
			fuel_link = raw_link
			break
	var link_id := str(fuel_link.get("id", ""))
	var link_cells: Array[Vector3i] = ResourceNetworkScript.link_path_cells(fuel_link, shipbuilding)
	var grid_unit := float(MaterialLibraryScript.get_grid_unit(shipbuilding))
	var chosen_cell: Vector3i = link_cells[0] if not link_cells.is_empty() else Vector3i.ZERO
	var graph_center := Vector3(float(chosen_cell.x), float(chosen_cell.y), float(chosen_cell.z)) * grid_unit
	var combat_center := Vector3(graph_center.z, graph_center.y, -graph_center.x)
	var link_origin := combat_center + Vector3(0.0, 0.0, -3.0)
	var link_ray: Dictionary = FuelSystemScript.detect_ray_link_hits(link_state, link_origin, Vector3(0.0, 0.0, 1.0), 10.0, {"tick": 40})
	var ruptured_ok := (link_ray.get("ruptured_links", []) as Array).has(link_id)
	var ruptured_flag_before_reroute := str(link_state.get("ruptured_link_ids", {}).get(link_id, "")) == "true"
	var link_rupture_event := false
	var link_vent_event := false
	for raw_event in link_ray.get("events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "fuel_link_ruptured":
			link_rupture_event = str((raw_event as Dictionary).get("link_id", "")) == link_id
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "fuel_vented" \
				and str((raw_event as Dictionary).get("phase", "")) == "link":
			link_vent_event = absf(float((raw_event as Dictionary).get("amount", 0.0)) - float(fuel_cfg.get("line_volume_tonnes", -1.0))) < 0.0001
	var blocked_update: Dictionary = StructuralCombatScript.refresh_live_state(link_state, {"tick": 41}, "")
	var blocked_eval: Dictionary = blocked_update.get("live_evaluation", {})
	var engine_offline_event := false
	for raw_event in blocked_update.get("system_events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_offline" \
				and str((raw_event as Dictionary).get("module_id", "")) == "m_engine":
			engine_offline_event = str((raw_event as Dictionary).get("link_id", "")) == link_id
	var reroute_snapshot = StructuralCombatScript.build_live_snapshot(link_state)
	var kept_links: Array[Dictionary] = []
	for raw_link in link_state.get("link_records", []):
		if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) != link_id:
			kept_links.append(raw_link)
	reroute_snapshot.links = kept_links
	var created_links: Array = ResourceNetworkScript.auto_route_missing(reroute_snapshot, components, shipbuilding)
	link_state["link_records"] = StructuralCombatScript._duplicate_links(reroute_snapshot.links)
	var ruptured_ids: Dictionary = link_state.get("ruptured_link_ids", {}) if link_state.get("ruptured_link_ids", {}) is Dictionary else {}
	ruptured_ids.erase(link_id)
	link_state["ruptured_link_ids"] = ruptured_ids
	var rerouted_update: Dictionary = StructuralCombatScript.refresh_live_state(link_state, {"tick": 42}, "rerouted", reroute_snapshot)
	var rerouted_eval: Dictionary = rerouted_update.get("live_evaluation", {})
	var reroute_online_event := false
	for raw_event in rerouted_update.get("system_events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "module_online" \
				and str((raw_event as Dictionary).get("module_id", "")) == "m_engine" \
				and str((raw_event as Dictionary).get("cause", "")) == "rerouted":
			reroute_online_event = true
	_check(
		ruptured_ok and link_rupture_event and link_vent_event and ruptured_flag_before_reroute
		and str((blocked_eval.get("link_states", {}) as Dictionary).get(link_id, "")) == "blocked"
		and not bool((blocked_eval.get("module_states", {}) as Dictionary).get("m_engine", {}).get("fuel", true))
		and not bool((blocked_eval.get("module_states", {}) as Dictionary).get("m_engine", {}).get("online", true))
		and engine_offline_event
		and not created_links.is_empty() and reroute_online_event
		and bool((rerouted_eval.get("module_states", {}) as Dictionary).get("m_engine", {}).get("online", false)),
		"A fuel-link ray rupture vents line volume, marks the link blocked, takes the engine offline, and feeds the existing reroute path to restore online state."
	)

	# Structure loss removes a path cell and ruptures the fuel link once with cause structure_loss.
	var loss_instance: Dictionary = _module_fuel_state(hulls, components, combat, shipbuilding)
	var loss_state: Dictionary = loss_instance.get("state", {})
	loss_state["active_edge_ids"] = {}
	var loss_update: Dictionary = StructuralCombatScript.refresh_live_state(loss_state, {"tick": 50}, "")
	var structure_loss_ok := false
	for raw_event in loss_update.get("system_events", []):
		if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "fuel_link_ruptured" \
				and str((raw_event as Dictionary).get("cause", "")) == "structure_loss":
			structure_loss_ok = true
	_check(
		structure_loss_ok and not (loss_state.get("fuel_state", {}).get("link_ruptures", {}) as Dictionary).is_empty(),
		"Structure loss that removes a fuel path cell ruptures the link once with the structure_loss cause tag."
	)

func _run_damage_control_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var cfg: Dictionary = DamageControlFixtureScript.combat_config_from(combat)
	var hull: Dictionary = _hull_by_id(hulls, "bastion_frigate")
	_check(not DamageControlSystemScript.is_enabled({"combat_config": combat}) and DamageControlSystemScript.is_enabled({"combat_config": cfg}),
		"Damage-control simulation is disabled by default and can be enabled through config without touching stock battles.")

	# Ignition gating: fuel + oxidizer + pressure + ignition event are all required.
	var gate_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)
	var gate_state: Dictionary = gate_instance["state"]
	var hangar_id: String = DamageControlFixtureScript.hangar_compartment(gate_state)
	var empty_ignite: Dictionary = DamageControlSystemScript.ignite_compartment(gate_state, hangar_id, {"tick": 1})
	var gate_comp: Dictionary = gate_state["compartments"]["compartments"][hangar_id]
	gate_comp["released_fuel"] = 1.0
	gate_comp["oxygen_fraction"] = 0.0
	var inert_ignite: Dictionary = DamageControlSystemScript.ignite_compartment(gate_state, hangar_id, {"tick": 2})
	var inert_pressure := float(gate_comp.get("pressure", 0.0))
	gate_comp["oxygen_fraction"] = 0.21
	gate_comp["pressure"] = 0.0
	var vacuum_ignite: Dictionary = DamageControlSystemScript.ignite_compartment(gate_state, hangar_id, {"tick": 3})
	gate_comp["pressure"] = 101.3
	var lit_ignite: Dictionary = DamageControlSystemScript.ignite_compartment(gate_state, hangar_id, {"tick": 4})
	var outside_location: Dictionary = DamageControlSystemScript.resolve_release_location(gate_state, Vector3(50.0, 50.0, 50.0))
	_check(not bool(empty_ignite.get("ignited", true)) and str(empty_ignite.get("reason", "")) == "no_fuel"
		and not bool(inert_ignite.get("ignited", true)) and str(inert_ignite.get("reason", "")) == "no_oxidizer" and inert_pressure > 50.0
		and not bool(vacuum_ignite.get("ignited", true)) and str(vacuum_ignite.get("reason", "")) == "vacuum"
		and bool(lit_ignite.get("ignited", false)) and bool(gate_comp.get("fire_active", false))
		and bool(outside_location.get("exterior", false)) and str(outside_location.get("compartment_id", "x")) == "",
		"Fire ignites only with fuel, available oxidizer, pressure, and an ignition event; a pressurized inert space and exterior vacuum do not ignite.")

	# Localized release + vacuum venting accounting.
	var vent_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)
	var vent_state: Dictionary = vent_instance["state"]
	DamageControlFixtureScript.scripted_hangar_incident(vent_state, 1)
	var vent_hangar: String = DamageControlFixtureScript.hangar_compartment(vent_state)
	var vent_hangar_comp: Dictionary = vent_state["compartments"]["compartments"][vent_hangar]
	var retained_after_release := float(vent_hangar_comp.get("released_fuel", 0.0))
	var fuel_after_release: Dictionary = vent_state["fuel_state"]
	var supply_lost_before := float(fuel_after_release.get("total_lost", 0.0))
	var panel_id := ""
	for raw_boundary in vent_hangar_comp.get("boundaries", []):
		if raw_boundary is Dictionary and str((raw_boundary as Dictionary).get("neighbor", "")).is_empty():
			panel_id = str((raw_boundary as Dictionary).get("panel_id", ""))
			break
	StructuralCombatScript.apply_panel_damage(vent_state, panel_id, 9999.0, {"weapon": "Vent Test", "tick": 2})
	StructuralCombatScript.finalize_pending_severing(vent_state, {"weapon": "Vent Test", "tick": 2})
	for step in range(120):
		PressureSystemScript.tick(vent_state, 1.0 / 60.0, step)
		DamageControlSystemScript.tick(vent_state, 1.0 / 60.0, step)
	var vented_after: float = float(vent_hangar_comp.get("released_fuel", 0.0))
	var fuel_after_vent: Dictionary = vent_state["fuel_state"]
	_check(retained_after_release > 10.0 and vented_after < retained_after_release
		and absf(float(fuel_after_vent.get("total_lost", 0.0)) - supply_lost_before) < 0.001
		and float(fuel_after_vent.get("vented_outside", 0.0)) > 0.0
		and float(fuel_after_vent.get("total_vented", 0.0)) > 0.0
		and absf(float(fuel_after_vent.get("retained_in_compartments", 0.0)) + float(fuel_after_vent.get("vented_outside", 0.0)) + float(fuel_after_vent.get("burned_in_fire", 0.0)) - float(fuel_after_vent.get("total_lost", 0.0))) < 0.05,
		"Tank release localizes into the hangar; external breach vents retained fuel outside without re-counting supply loss or total vented.")

	# Compartment split/merge content preservation via cell overlap.
	var split_old_grid := {"nx": 4, "ny": 1, "nz": 1, "origin": Vector3.ZERO, "cell_size": 1.0}
	var split_previous := {
		"enabled": true, "grid": split_old_grid,
		"compartments": {"A": {"id": "A", "cells": [0, 1, 2, 3], "volume": 4.0, "gas_mass": 400.0, "oxygen_fraction": 0.21, "released_fuel": 4.0, "heat": 40.0, "fire_active": true, "fire_burned": 1.0}}
	}
	var split_topology := {
		"enabled": true, "grid": split_old_grid, "order": ["A", "B"],
		"compartments": {
			"A": {"id": "A", "cells": [0, 1], "volume": 2.0, "gas_mass": 200.0, "oxygen_fraction": 0.0, "released_fuel": 0.0, "heat": 0.0, "fire_active": false, "fire_burned": 0.0},
			"B": {"id": "B", "cells": [2, 3], "volume": 2.0, "gas_mass": 200.0, "oxygen_fraction": 0.0, "released_fuel": 0.0, "heat": 0.0, "fire_active": false, "fire_burned": 0.0}
		},
		"vent_losses": {"fuel": 0.0, "gas": 0.0, "fire_lost": false}
	}
	CompartmentSystemScript._preserve_contents_on_topology_change(split_topology, split_previous, split_old_grid, {})
	var merged_topology := {
		"enabled": true, "grid": split_old_grid, "order": ["A"],
		"compartments": {"A": {"id": "A", "cells": [0, 1, 2, 3], "volume": 4.0, "gas_mass": 0.0, "oxygen_fraction": 0.0, "released_fuel": 0.0, "heat": 0.0, "fire_active": false, "fire_burned": 0.0}},
		"vent_losses": {"fuel": 0.0, "gas": 0.0, "fire_lost": false}
	}
	CompartmentSystemScript._preserve_contents_on_topology_change(merged_topology, split_topology, split_old_grid, {})
	var split_a: Dictionary = split_topology["compartments"]["A"]
	var split_b: Dictionary = split_topology["compartments"]["B"]
	var merged: Dictionary = merged_topology["compartments"]["A"]
	_check(
		absf(float(split_a.get("released_fuel", 0.0)) - 2.0) < 0.001 and absf(float(split_b.get("released_fuel", 0.0)) - 2.0) < 0.001
		and bool(split_a.get("fire_active", false)) and bool(split_b.get("fire_active", false))
		and absf(float(split_a.get("oxygen_fraction", 0.0)) - 0.21) < 0.001 and absf(float(split_b.get("oxygen_fraction", 0.0)) - 0.21) < 0.001
		and absf(float(merged.get("released_fuel", 0.0)) - 4.0) < 0.001 and absf(float(merged.get("oxygen_fraction", 0.0)) - 0.21) < 0.001
		and absf(float(merged.get("heat", 0.0)) - 40.0) < 0.001 and bool(merged.get("fire_active", false)),
		"Compartment split distributes fuel/oxygen/heat/fire by cell overlap; merge recombines them without reinitializing or erasing fire.")

	# Isolation with and without an alternate route, and reopening never repairs a rupture.
	var iso_independent: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var iso_state: Dictionary = iso_independent["state"]
	var isolate_one: Dictionary = DamageControlSystemScript.set_valve_isolated(iso_state, "l_fuel_port", true, {"tick": 1})
	StructuralCombatScript.refresh_live_state(iso_state, {"tick": 1}, "isolated")
	var states_alt: Dictionary = DamageControlFixtureScript.engine_states(iso_state)
	var reopen_one: Dictionary = DamageControlSystemScript.reopen_valve(iso_state, "l_fuel_port", {"tick": 2})
	StructuralCombatScript.refresh_live_state(iso_state, {"tick": 2}, "reopened")
	var states_reopened: Dictionary = DamageControlFixtureScript.engine_states(iso_state)
	var shared_iso: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)
	var shared_state: Dictionary = shared_iso["state"]
	DamageControlSystemScript.set_valve_isolated(shared_state, "l_fuel_port", true, {"tick": 1})
	DamageControlSystemScript.set_valve_isolated(shared_state, "l_fuel_stbd", true, {"tick": 1})
	StructuralCombatScript.refresh_live_state(shared_state, {"tick": 1}, "isolated")
	var states_isolated: Dictionary = DamageControlFixtureScript.engine_states(shared_state)
	var rupture_state: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)["state"]
	FuelSystemScript.rupture_link(rupture_state, "l_fuel_port", {"cause": "test_rupture", "tick": 3})
	StructuralCombatScript.refresh_live_state(rupture_state, {"tick": 3}, "ruptured")
	DamageControlSystemScript.set_valve_isolated(rupture_state, "l_fuel_port", true, {"tick": 4})
	DamageControlSystemScript.reopen_valve(rupture_state, "l_fuel_port", {"tick": 5})
	StructuralCombatScript.refresh_live_state(rupture_state, {"tick": 5}, "reopened")
	var states_ruptured: Dictionary = DamageControlFixtureScript.engine_states(rupture_state)
	_check(bool(isolate_one.get("changed", false)) and not bool((states_alt["engine_port"] as Dictionary).get("online", true))
		and bool((states_alt["engine_stbd"] as Dictionary).get("online", false))
		and bool(reopen_one.get("changed", false)) and bool((states_reopened["engine_port"] as Dictionary).get("online", false))
		and not bool((states_isolated["engine_port"] as Dictionary).get("online", true))
		and not bool((states_isolated["engine_stbd"] as Dictionary).get("online", true))
		and not bool((states_ruptured["engine_port"] as Dictionary).get("online", true))
		and str(rupture_state.get("link_states", {}).get("l_fuel_port", "")) == "blocked",
		"Isolation cuts the branch; with an alternate route the engine stays online, without one it goes offline; reopening restores an intact branch but never repairs a ruptured link.")

	# Physical branch topology: shared trunks are detected, a private run only
	# cuts its own feed, and a shared trunk cuts every feed that crosses it.
	var topology_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)
	var topology_state: Dictionary = topology_instance["state"]
	var shared_graph: Dictionary = FuelBranchGraphScript.get_graph(topology_state)
	var redundancy: Dictionary = FuelBranchGraphScript.redundancy_summary(topology_state)
	var shared_cells: Array[String] = FuelBranchGraphScript.shared_cells(topology_state)
	var shared_trunk_isolated := false
	var trunk_state: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)["state"]
	if not shared_cells.is_empty():
		var trunk_cell: String = shared_cells[0]
		var trunk_result: Dictionary = DamageControlSystemScript.set_valve_isolated(trunk_state, trunk_cell, true, {"tick": 1})
		StructuralCombatScript.refresh_live_state(trunk_state, {"tick": 1}, "isolated")
		var trunk_states: Dictionary = DamageControlFixtureScript.engine_states(trunk_state)
		shared_trunk_isolated = not bool((trunk_states["engine_port"] as Dictionary).get("online", true)) \
			and not bool((trunk_states["engine_stbd"] as Dictionary).get("online", true))
	_check(shared_cells.size() > 0 and str(redundancy.get("mode", "")) == "shared"
		and shared_trunk_isolated and bool(isolate_one.get("changed", false)),
		"Shared fuel trunks are detected from link geometry and a valve on the shared run starves every feed that crosses it.")

	# A private (branch-specific) cut only starves its own engine.
	var private_state: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)["state"]
	var private_cut: Dictionary = DamageControlSystemScript.set_valve_isolated(private_state, "l_fuel_port", true, {"tick": 1})
	StructuralCombatScript.refresh_live_state(private_state, {"tick": 1}, "isolated")
	var private_states: Dictionary = DamageControlFixtureScript.engine_states(private_state)
	var cut_cell := ""
	for raw_cell in private_cut.get("cells", []):
		cut_cell = str(raw_cell)
	_check(not cut_cell.is_empty() and not FuelBranchGraphScript.is_shared_cell(private_state, cut_cell)
		and not bool((private_states["engine_port"] as Dictionary).get("online", true))
		and bool((private_states["engine_stbd"] as Dictionary).get("online", false)),
		"A valve on a private branch run only starves the equipment fed by that run.")

	# CO2 purge of an already isolated branch: no usable fuel while purged.
	var purge_state: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)["state"]
	DamageControlFixtureScript.scripted_hangar_incident(purge_state, 1)
	var purge_compartment: String = DamageControlFixtureScript.hangar_compartment(purge_state)
	var purge_refused: Dictionary = DamageControlSystemScript.purge_branch(purge_state, "l_fuel_port", {"tick": 2})
	DamageControlSystemScript.isolate_branch_in_compartment(purge_state, purge_compartment, {"tick": 3})
	StructuralCombatScript.refresh_live_state(purge_state, {"tick": 3}, "isolated")
	var purge_target := DamageControlSystemScript.resolve_valve_targets(purge_state, purge_compartment)
	var purge_result: Dictionary = DamageControlSystemScript.purge_branch(purge_state, purge_target[0] if not purge_target.is_empty() else "", {"tick": 4})
	var purge_comp: Dictionary = purge_state["compartments"]["compartments"][purge_compartment]
	var purge_fuel: Dictionary = purge_state["fuel_state"]
	var purge_states: Dictionary = DamageControlFixtureScript.engine_states(purge_state)
	_check(not bool(purge_refused.get("changed", true)) and str(purge_refused.get("reason", "")) == "not_isolated"
		and bool(purge_result.get("changed", false))
		and absf(float(purge_comp.get("released_fuel", 1.0))) < 0.001
		and not bool(purge_comp.get("fire_active", true))
		and float(purge_fuel.get("purged_in_branch", 0.0)) > 0.0
		and not bool((purge_states["engine_port"] as Dictionary).get("online", true))
		and bool((purge_states["engine_stbd"] as Dictionary).get("online", false)),
		"CO2 purge requires an already isolated branch, removes the branch fuel, extinguishes the compartment fire, and leaves the branch carrying no usable fuel.")

	# Automatic reroute must not rebuild a route across an isolated branch.
	var reroute_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var reroute_state: Dictionary = reroute_instance["state"]
	DamageControlSystemScript.set_valve_isolated(reroute_state, "l_fuel_port", true, {"tick": 1})
	StructuralCombatScript.refresh_live_state(reroute_state, {"tick": 1}, "isolated")
	var forbidden: Dictionary = DamageControlSystemScript.isolated_cells(reroute_state)
	var skipped: Dictionary = DamageControlSystemScript.isolation_skipped_consumers(reroute_state)
	var port_still_blocked := str(reroute_state.get("link_states", {}).get("l_fuel_port", "")) == "blocked"
	_check(port_still_blocked and not forbidden.is_empty() and skipped.has("engine_port|fuel"),
		"Automatic reroute skips consumers whose feed was deliberately isolated and may not cross an isolated run.")

	# End-to-end: a ruptured and deliberately isolated feed is not re-routed
	# behind the crew's back, while an untouched feed still gets repaired.
	var reroute_live = StructuralCombatScript.build_live_snapshot(reroute_state)
	var kept_links: Array[Dictionary] = []
	for raw_link in reroute_live.links:
		if raw_link is Dictionary and str((raw_link as Dictionary).get("id", "")) != "l_fuel_port":
			kept_links.append(raw_link)
	reroute_live.links = kept_links
	var created: Array[Dictionary] = ResourceNetworkScript.auto_route_missing(
		reroute_live, components, shipbuilding, forbidden, skipped)
	var rebuilt_port := false
	for raw_created in created:
		if raw_created is Dictionary and (str((raw_created as Dictionary).get("to_part", "")) == "engine_port" or str((raw_created as Dictionary).get("from_part", "")) == "engine_port"):
			rebuilt_port = true
	_check(not rebuilt_port, "A feed that was cut on purpose is not silently re-routed by the automatic recovery path.")

	# Procedure compatibility comparison and deterministic repeat.
	var compat := _run_dc_crew_probe(hull, components, shipbuilding, cfg, "fire", false)
	var mismatch := _run_dc_crew_probe(hull, components, shipbuilding, cfg, "general", false)
	var local := _run_dc_crew_probe(hull, components, shipbuilding, cfg, "general", true)
	_check(int(compat.get("started_tick", -1)) >= 0
		and int(mismatch.get("started_tick", -1)) - int(compat.get("started_tick", -1)) >= 115
		and absf(float(mismatch.get("setup_seconds", 0.0)) - float(compat.get("setup_seconds", 0.0)) - 2.0) < 0.001
		and int(local.get("started_tick", -1)) == int(local.get("assigned_tick", -1))
		and int(compat.get("team_count", 0)) == int(mismatch.get("team_count", -1))
		and int(compat.get("module_count", 0)) == int(mismatch.get("module_count", -1)),
		"Standardization: compatible remote team starts promptly, unfamiliar profile adds 2 s setup, local team pays no penalty, with identical layout/teams/equipment.")
	_check(float(compat.get("travel_seconds", 0.0)) > 0.0 and int(compat.get("hops", 0)) >= 1
		and absf(float(compat.get("travel_seconds", 0.0)) - float(mismatch.get("travel_seconds", 0.0))) < 0.001
		and int(local.get("hops", -1)) == 0 and absf(float(local.get("travel_seconds", -1.0))) < 0.001,
		"A backup team travels through the ship before it can work (identical travel in both runs); a team already in the incident zone has no travel.")

	# --- Crew model: explicit teams, readiness, capacity, access loss ----------
	var team_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var team_state: Dictionary = team_instance["state"]
	var team_snapshot: Dictionary = DamageControlSystemScript.team_snapshot(team_state)
	var team_ids: Array[String] = []
	for raw_id in team_snapshot.keys():
		team_ids.append(str(raw_id))
	team_ids.sort()
	var crew_quarters_team: Dictionary = team_snapshot.get("hangar", {}) if team_snapshot.has("hangar") else {}
	var damage_control_team: Dictionary = team_snapshot.get("m_dc", {}) if team_snapshot.has("m_dc") else {}
	_check(team_ids.size() == 2
		and team_snapshot.has("hangar") and team_snapshot.has("m_dc")
		and not team_snapshot.has("m_reactor")
		and not team_snapshot.has("engine_port")
		and int(crew_quarters_team.get("crew", 0)) == 12
		and str(crew_quarters_team.get("profile", "")) == "general"
		and int(damage_control_team.get("crew", 0)) == 2
		and str(damage_control_team.get("profile", "")) == "fire",
		"Only response-capable components field teams: crew quarters field a 12-person general team, damage control a 2-person fire team, and a reactor or engine fields no team.")

	# Two coordinators can work two incidents at once.
	var capacity_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true, true)
	var capacity_state: Dictionary = capacity_instance["state"]
	var capacity_snapshot: Dictionary = DamageControlSystemScript.response_job_snapshot(capacity_state)
	_check(DamageControlSystemScript.online_coordinator_count(capacity_state) == 2
		and int(capacity_snapshot.get("capacity", 0)) == 2
		and int(capacity_snapshot.get("teams", {}).size()) == 3,
		"Response capacity scales with online coordinators: two damage-control modules allow two concurrent jobs and field a third team.")

	# Readiness: working an incident tires the crew, and time restores it.
	var readiness_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var readiness_state: Dictionary = readiness_instance["state"]
	var readiness_teams: Dictionary = DamageControlSystemScript.team_snapshot(readiness_state)
	for raw_id in readiness_teams.keys():
		if str(raw_id) != "m_dc":
			DamageControlSystemScript.set_team_available(readiness_state, str(raw_id), false)
	DamageControlFixtureScript.scripted_hangar_incident(readiness_state, 1)
	var completed := false
	for tick in range(2, 220):
		var step := _dc_step(readiness_state, tick)
		for raw_event in step.get("events", []):
			if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "response_job_completed":
				completed = true
		if completed:
			break
	var tired_snapshot: Dictionary = DamageControlSystemScript.team_snapshot(readiness_state)
	var tired_team: Dictionary = tired_snapshot.get("m_dc", {}) if tired_snapshot.has("m_dc") else {}
	var tired_readiness := float(tired_team.get("readiness", 1.0))
	for tick in range(220, 320):
		_dc_step(readiness_state, tick)
	var rested_team: Dictionary = DamageControlSystemScript.team_snapshot(readiness_state).get("m_dc", {})
	var rested_readiness := float(rested_team.get("readiness", 0.0))
	_check(completed and tired_readiness < 0.75 and rested_readiness > tired_readiness and rested_readiness <= 1.0
		and int(tired_team.get("jobs_completed", 0)) >= 1,
		"Working an incident fatigues the crew (readiness drops below the degraded threshold) and readiness recovers over time without randomness.")

	# Access lost while the crew is moving: the job is cancelled, not silently lost.
	var cut_access_instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var cut_access_state: Dictionary = cut_access_instance["state"]
	var cut_access_teams: Dictionary = DamageControlSystemScript.team_snapshot(cut_access_state)
	for raw_id in cut_access_teams.keys():
		if str(raw_id) != "m_dc":
			DamageControlSystemScript.set_team_available(cut_access_state, str(raw_id), false)
	var hangar_zone := DamageControlFixtureScript.hangar_compartment(cut_access_state)
	var dc_zone := str((cut_access_teams.get("m_dc", {}) as Dictionary).get("home_zone", ""))
	DamageControlFixtureScript.scripted_hangar_incident(cut_access_state, 1)
	_dc_step(cut_access_state, 2)
	var bulkhead_panels: Array[String] = []
	var hangar_comp: Dictionary = (cut_access_state.get("compartments", {}) as Dictionary).get("compartments", {}).get(hangar_zone, {})
	for raw_boundary in hangar_comp.get("boundaries", []):
		if raw_boundary is Dictionary and str((raw_boundary as Dictionary).get("neighbor", "")) == dc_zone:
			var boundary_panel_id := str((raw_boundary as Dictionary).get("panel_id", ""))
			if not boundary_panel_id.is_empty() and not bulkhead_panels.has(boundary_panel_id):
				bulkhead_panels.append(boundary_panel_id)
	var cancelled := false
	var requeued := false
	var intact_skin_keeps_route := false
	if not bulkhead_panels.is_empty():
		# One skin of a double bulkhead is not enough: the crew still has the
		# intact skin to cross, so the route only closes when both are gone.
		var first_panel := bulkhead_panels[0]
		var first_base := float(cut_access_state.get("panel_base_integrity", {}).get(first_panel, 0.0))
		StructuralCombatScript.apply_panel_damage(cut_access_state, first_panel, first_base * 2.0, {"weapon": "Bulkhead Test", "tick": 3})
		intact_skin_keeps_route = DamageControlSystemScript.zone_distance(cut_access_state, dc_zone, hangar_zone) >= 0
		for boundary_panel in bulkhead_panels:
			var panel_base := float(cut_access_state.get("panel_base_integrity", {}).get(boundary_panel, 0.0))
			StructuralCombatScript.apply_panel_damage(cut_access_state, boundary_panel, panel_base * 2.0, {"weapon": "Bulkhead Test", "tick": 3})
		for tick in range(3, 12):
			var step := _dc_step(cut_access_state, tick)
			for raw_event in step.get("events", []):
				if raw_event is Dictionary and str((raw_event as Dictionary).get("kind", "")) == "response_job_cancelled":
					cancelled = true
		var post_snapshot: Dictionary = DamageControlSystemScript.response_job_snapshot(cut_access_state)
		requeued = (post_snapshot.get("pending_incidents", []) as Array).size() > 0
	_check(not bulkhead_panels.is_empty() and intact_skin_keeps_route and cancelled and requeued,
		"Cutting the route while a backup crew is en route cancels the response and re-queues the incident instead of losing it; one surviving bulkhead skin still keeps the route open.")
	var repeat_a: Dictionary = _run_dc_repeat_probe(hull, components, shipbuilding, cfg)
	var repeat_b: Dictionary = _run_dc_repeat_probe(hull, components, shipbuilding, cfg)
	_check(JSON.stringify(repeat_a) == JSON.stringify(repeat_b) and not (repeat_a.get("events", "") as String).is_empty(),
		"Damage-control tick sequence is deterministic across repeated runs.")
	var serene: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var serialized := BlueprintSerializerScript.stringify(serene["design"], false, shipbuilding)
	var access_state := {
		"combat_config": cfg,
		"panel_state": {"p_bulkhead": "destroyed"},
		"compartments": {
			"enabled": true, "order": ["A", "B"],
			"compartments": {
				"A": {"boundaries": [{"neighbor": "B", "panel_id": "p_bulkhead", "area": 1.0}]},
				"B": {"boundaries": [{"neighbor": "A", "panel_id": "p_bulkhead", "area": 1.0}]}
			}
		}
	}
	var access_intact := access_state.duplicate(true)
	(access_intact["panel_state"] as Dictionary)["p_bulkhead"] = "intact"
	_check(not serialized.contains("damage_control_state") and not serialized.contains("fire_active") and not serialized.contains("isolated_link_ids")
		and DamageControlSystemScript.is_zone_reachable(access_intact, "A", "B")
		and not DamageControlSystemScript.is_zone_reachable(access_state, "A", "B"),
		"Runtime fires, valve positions, team assignments, and response jobs never serialize into blueprints; destroyed access is not bypassed.")

	# --- Design-time observability (Phase B) ---------------------------------
	var shared_design = DamageControlFixtureScript.build_design(false, shipbuilding)
	var independent_design = DamageControlFixtureScript.build_design(true, shipbuilding)
	var shared_blueprint_before := BlueprintSerializerScript.stringify(shared_design, false, shipbuilding)
	var shared_audit: Dictionary = InteriorAuditScript.analyze(shared_design, components, shipbuilding)
	var independent_audit: Dictionary = InteriorAuditScript.analyze(independent_design, components, shipbuilding)
	var shared_blueprint_after := BlueprintSerializerScript.stringify(shared_design, false, shipbuilding)
	var shared_trunk_findings: Array[Dictionary] = []
	var independent_trunk_findings: Array[Dictionary] = []
	for raw_finding in shared_audit.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_SHARED_FUEL_TRUNK:
			shared_trunk_findings.append(raw_finding as Dictionary)
	for raw_finding in independent_audit.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_SHARED_FUEL_TRUNK:
			independent_trunk_findings.append(raw_finding as Dictionary)
	var trunk_finding: Dictionary = shared_trunk_findings[0] if not shared_trunk_findings.is_empty() else {}
	_check(not shared_trunk_findings.is_empty() and independent_trunk_findings.is_empty()
		and str(trunk_finding.get("severity", "")) == InteriorAuditScript.SEVERITY_WARNING
		and str(trunk_finding.get("title", "")) == "SHARED FUEL TRUNK"
		and str(trunk_finding.get("object_type", "")) == "link"
		and str(trunk_finding.get("related_type", "")) == "module"
		and float(trunk_finding.get("shared_meters", 0.0)) > 0.0
		and (trunk_finding.get("points", []) as Array).size() > 1
		and str(trunk_finding.get("message", "")).contains("one rupture disables both feeds")
		and shared_blueprint_before == shared_blueprint_after,
		"Interior audit flags a shared fuel trunk in the shared-route layout, stays silent for the bypass layout, and never mutates the blueprint.")

	var work_orders: Dictionary = InteriorWorkOrdersScript.build_for_source(shared_design, [], components, shipbuilding)
	var trunk_order: Dictionary = {}
	for raw_order in work_orders.get("orders", []):
		if raw_order is Dictionary and str((raw_order as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_SHARED_FUEL_TRUNK:
			trunk_order = raw_order as Dictionary
			break
	var trunk_why := str(trunk_order.get("why", ""))
	_check(not trunk_order.is_empty()
		and str(trunk_order.get("title", "")) == "SHARED FUEL TRUNK"
		and str(trunk_order.get("primary_action", "")) == "reroute_link"
		and (trunk_order.get("actions", []) as Array).size() >= 2
		and not trunk_why.contains("{") and trunk_why.contains("share")
		and trunk_why.contains("routing"),
		"The shared-trunk finding maps to a work order with a reroute action and a fully rendered explanation.")

	var shared_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, shared_design, components, combat, shipbuilding)
	var independent_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, independent_design, components, shipbuilding)
	var shared_redundancy: Dictionary = shared_stats.get("fuel_feed_redundancy", {}) if shared_stats.get("fuel_feed_redundancy", {}) is Dictionary else {}
	var independent_redundancy: Dictionary = independent_stats.get("fuel_feed_redundancy", {}) if independent_stats.get("fuel_feed_redundancy", {}) is Dictionary else {}
	var shared_validation: Dictionary = ShipCalculatorScript.validate_graph(hull, shared_stats, shared_design, shipbuilding)
	var independent_validation: Dictionary = ShipCalculatorScript.validate_graph(hull, independent_stats, independent_design, shipbuilding)
	var shared_warning_present := false
	var independent_warning_present := false
	for raw_warning in shared_validation.get("warnings", []):
		if str(raw_warning).contains("share") and str(raw_warning).contains("fuel trunk"):
			shared_warning_present = true
	for raw_warning in independent_validation.get("warnings", []):
		if str(raw_warning).contains("fuel trunk"):
			independent_warning_present = true
	_check(str(shared_redundancy.get("mode", "")) == "shared"
		and int(shared_redundancy.get("shared_trunk_count", 0)) > 0
		and (shared_redundancy.get("shared_feeds", []) as Array).size() > 0
		and str(independent_redundancy.get("mode", "")) == "independent"
		and int(independent_redundancy.get("shared_trunk_count", -1)) == 0
		and shared_warning_present and not independent_warning_present,
		"Design stats and validation report shared versus independent engine feeds, warning only when several engines share a trunk.")

	# Design-time advice and runtime isolation must use the same topology.
	var runtime_state: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)["state"]
	var runtime_trunks: Array[Dictionary] = FuelBranchGraphScript.shared_trunks(runtime_state)
	var design_topology: Dictionary = FuelRouteTopologyScript.analyze_source(shared_design, shipbuilding)
	var design_trunks: Array[Dictionary] = design_topology.get("shared_trunks", [])
	_check(design_trunks.size() == runtime_trunks.size()
		and (design_trunks[0].get("cells", []) as Array).size() == (runtime_trunks[0].get("cells", []) as Array).size(),
		"Design-time trunk detection and runtime branch topology agree, so yard advice matches battle isolation.")

	var independent_runtime_state: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)["state"]
	_check(FuelBranchGraphScript.shared_trunks(independent_runtime_state).is_empty()
		and str(FuelBranchGraphScript.redundancy_summary(independent_runtime_state).get("mode", "")) == "independent",
		"The bypass layout has no shared trunk at runtime, matching its independent design-time classification.")

	# Stock layouts: the twin-drive Kestrel really does share a fuel trunk, the
	# Bastion does not, and the audit always agrees with the redundancy stat.
	var stock_kestrel_blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("kestrel_corvette", components)
	var stock_kestrel = ShipDesignScript.from_dict(stock_kestrel_blueprint, shipbuilding)
	var stock_bastion_blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("bastion_frigate", components)
	var stock_bastion = ShipDesignScript.from_dict(stock_bastion_blueprint, shipbuilding)
	var kestrel_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, stock_kestrel, components, combat, shipbuilding)
	var bastion_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, stock_bastion, components, combat, shipbuilding)
	var kestrel_redundancy: Dictionary = kestrel_stats.get("fuel_feed_redundancy", {}) if kestrel_stats.get("fuel_feed_redundancy", {}) is Dictionary else {}
	var bastion_redundancy: Dictionary = bastion_stats.get("fuel_feed_redundancy", {}) if bastion_stats.get("fuel_feed_redundancy", {}) is Dictionary else {}
	var kestrel_audit: Dictionary = InteriorAuditScript.analyze(stock_kestrel, components, shipbuilding)
	var bastion_audit: Dictionary = InteriorAuditScript.analyze(stock_bastion, components, shipbuilding)
	var kestrel_trunk_findings := 0
	var bastion_trunk_findings := 0
	for raw_finding in kestrel_audit.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_SHARED_FUEL_TRUNK:
			kestrel_trunk_findings += 1
	for raw_finding in bastion_audit.get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == InteriorAuditScript.RULE_SHARED_FUEL_TRUNK:
			bastion_trunk_findings += 1
	_check(str(kestrel_redundancy.get("mode", "")) == "shared" and kestrel_trunk_findings >= 1
		and int(kestrel_redundancy.get("engine_feed_count", 0)) >= 2
		and str(bastion_redundancy.get("mode", "")) == "independent" and bastion_trunk_findings == 0
		and int(bastion_redundancy.get("engine_feed_count", 0)) >= 2,
		"Stock layouts expose their real fuel redundancy: the Kestrel's twin drives share a trunk (one rupture kills both) while the Bastion's feeds are independent.")

func _dc_step(state: Dictionary, tick: int) -> Dictionary:
	var events: Array = []
	PressureSystemScript.tick(state, 1.0 / 60.0, tick)
	FuelSystemScript.tick(state, 1.0 / 60.0, tick)
	var dc_tick: Dictionary = DamageControlSystemScript.tick(state, 1.0 / 60.0, tick)
	events.append_array(dc_tick.get("events", []))
	if not (dc_tick.get("damage_loads", []) as Array).is_empty():
		var fire_result: Dictionary = StructuralCombatScript.apply_fire_heat_loads(state, dc_tick.get("damage_loads", []), {"tick": tick})
		events.append_array(fire_result.get("events", []))
	if not (dc_tick.get("valve_changes", []) as Array).is_empty():
		var live_update: Dictionary = StructuralCombatScript.refresh_live_state(state, {"tick": tick}, "isolated")
		events.append_array(live_update.get("system_events", []))
	return {"events": events}

func _run_dc_crew_probe(hull: Dictionary, components: Dictionary, shipbuilding: Dictionary, cfg: Dictionary, profile: String, local_team: bool) -> Dictionary:
	var instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, true)
	var state: Dictionary = instance["state"]
	var dc_state: Dictionary = DamageControlSystemScript.get_dc_state(state)
	var teams: Dictionary = dc_state.get("teams", {})
	# Hold the available-team set constant: the local crew is committed
	# elsewhere, so the damage-control team is the only responder.
	for raw_team_id in teams.keys():
		var team_id := str(raw_team_id)
		if team_id != "m_dc":
			DamageControlSystemScript.set_team_available(state, team_id, false)
	if teams.has("m_dc"):
		DamageControlSystemScript.set_team_profile(state, "m_dc", profile)
		if local_team:
			(teams["m_dc"] as Dictionary)["home_zone"] = DamageControlFixtureScript.hangar_compartment(state)
	DamageControlFixtureScript.scripted_hangar_incident(state, 1)
	var assigned_tick := -1
	var started_tick := -1
	var travel_seconds := 0.0
	var setup_seconds := 0.0
	var hops := 0
	for tick in range(2, 400):
		_dc_step(state, tick)
		var snapshot: Dictionary = DamageControlSystemScript.response_job_snapshot(state)
		for raw_job in snapshot.get("active_jobs", []):
			var job: Dictionary = raw_job
			if assigned_tick < 0 and int(job.get("assigned_tick", -1)) >= 0:
				assigned_tick = int(job.get("assigned_tick", -1))
				travel_seconds = float(job.get("travel_seconds", 0.0))
				setup_seconds = float(job.get("setup_seconds", 0.0))
				hops = int(job.get("hops", 0))
			started_tick = int(job.get("started_tick", -1))
		if assigned_tick >= 0 and started_tick >= 0:
			break
	return {
		"assigned_tick": assigned_tick,
		"started_tick": started_tick,
		"travel_seconds": travel_seconds,
		"setup_seconds": setup_seconds,
		"hops": hops,
		"team_count": teams.size(),
		"module_count": (state.get("module_records", {}) as Dictionary).size()
	}

func _run_dc_repeat_probe(hull: Dictionary, components: Dictionary, shipbuilding: Dictionary, cfg: Dictionary) -> Dictionary:
	var instance: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)
	var state: Dictionary = instance["state"]
	DamageControlFixtureScript.scripted_hangar_incident(state, 1)
	var events: Array = []
	for tick in range(2, 182):
		events.append_array(_dc_step(state, tick).get("events", []))
	return {
		"events": JSON.stringify(events),
		"compartments": JSON.stringify(DamageControlSystemScript.compartment_snapshot(state)),
		"valves": JSON.stringify(DamageControlSystemScript.valve_snapshot(state)),
		"jobs": JSON.stringify(DamageControlSystemScript.response_job_snapshot(state)),
		"fuel": JSON.stringify(FuelSystemScript.get_snapshot(state)),
		"engines": JSON.stringify(DamageControlFixtureScript.engine_states(state))
	}

func _run_impact_fx_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var kestrel: Dictionary = _hull_by_id(hulls, "kestrel_corvette")
	var fx: Dictionary = combat.get("impact_fx", {}) if combat.get("impact_fx", {}) is Dictionary else {}
	var kinds: Dictionary = fx.get("kinds", {}) if fx.get("kinds", {}) is Dictionary else {}
	var ttl: Dictionary = fx.get("ttl", {}) if fx.get("ttl", {}) is Dictionary else {}
	var cones: Dictionary = fx.get("cone_deg", {}) if fx.get("cone_deg", {}) is Dictionary else {}
	var speeds: Dictionary = fx.get("speed", {}) if fx.get("speed", {}) is Dictionary else {}
	var damping: Dictionary = fx.get("damping", {}) if fx.get("damping", {}) is Dictionary else {}
	var colors: Dictionary = fx.get("colors", {}) if fx.get("colors", {}) is Dictionary else {}
	var scorch: Dictionary = fx.get("scorch", {}) if fx.get("scorch", {}) is Dictionary else {}
	var rail: Dictionary = components.get("rail_cannon", {}) if components.get("rail_cannon", {}) is Dictionary else {}
	_check(
		bool(fx.get("enabled", false)) and int(fx.get("max_instances_global", 0)) == 2048
		and int(fx.get("max_instances_per_ship", 0)) == 320
		and fx.has("hash_salt") and fx.has("caliber_scale") and fx.has("caliber_min") and fx.has("caliber_max")
		and fx.has("heat_cool_time") and not scorch.is_empty() and not colors.is_empty()
		and scorch.has("color") and scorch.has("tint_strength") and scorch.has("roughness") and scorch.has("metallic")
		and float(rail.get("debris_caliber", 0.0)) > 0.0,
		"Impact FX tuning (caps, hash salt, caliber, TTL, scorch, palette colors) lives in data/combat.json and weapon caliber override in components.json."
	)
	_check(
		kinds.size() == 9
		and int(kinds.get("system_offline", {}).get("sparks", 0)) == 6
		and int(kinds.get("panel_breached", {}).get("chunks", 0)) == 2 and int(kinds.get("panel_breached", {}).get("chips", 0)) == 6 and int(kinds.get("panel_breached", {}).get("sparks", 0)) == 6
		and int(kinds.get("panel_destroyed", {}).get("chunks", 0)) == 6 and int(kinds.get("panel_destroyed", {}).get("chips", 0)) == 14 and int(kinds.get("panel_destroyed", {}).get("sparks", 0)) == 12
		and int(kinds.get("edge_hit", {}).get("chunks", 0)) == 0 and int(kinds.get("edge_hit", {}).get("chips", 0)) == 3 and int(kinds.get("edge_hit", {}).get("sparks", 0)) == 5
		and int(kinds.get("edge_severed", {}).get("chunks", 0)) == 2 and int(kinds.get("edge_severed", {}).get("chips", 0)) == 8 and int(kinds.get("edge_severed", {}).get("sparks", 0)) == 10
		and int(kinds.get("armor_deflect", {}).get("tracers", 0)) == 1 and int(kinds.get("armor_deflect", {}).get("sparks", 0)) == 6
		and int(kinds.get("panel_stopped", {}).get("chunks", 0)) == 0 and int(kinds.get("panel_penetrated", {}).get("chunks", 0)) == 1
		and int(kinds.get("shield_hit", {}).get("sparks", 0)) >= 1,
		"Impact FX per-kind spawn counts match the configured breach/destroy/edge/sever/deflect baselines."
	)
	_check(
		ttl.keys().has("chunk") and ttl.keys().has("chip") and ttl.keys().has("spark") and ttl.keys().has("tracer")
		and float(ttl["chunk"][0]) >= 5.0 and float(ttl["chunk"][1]) <= 7.0
		and float(ttl["chip"][0]) >= 2.5 and float(ttl["chip"][1]) <= 4.0
		and float(ttl["spark"][0]) >= 0.25 and float(ttl["spark"][1]) <= 0.6
		and cones.has("ejecta") and cones.has("spall") and cones.has("spark")
		and speeds.has("chunk") and speeds.has("chip") and speeds.has("spark") and speeds.has("tracer")
		and damping.has("chunk") and damping.has("chip") and damping.has("spark") and damping.has("tracer"),
		"Impact FX TTL, cone, speed, and damping ranges are present in data."
	)
	_check(
		DebrisMathScript.KIND_STOPPED == "panel_stopped" and DebrisMathScript.KIND_PENETRATED == "panel_penetrated"
		and DebrisMathScript.KIND_BREACHED == "panel_breached" and DebrisMathScript.KIND_DESTROYED == "panel_destroyed"
		and DebrisMathScript.KIND_EDGE_HIT == "edge_hit" and DebrisMathScript.KIND_EDGE_SEVERED == "edge_severed"
		and DebrisMathScript.KIND_DEFLECT == "armor_deflect" and DebrisMathScript.KIND_SHIELD_HIT == "shield_hit",
		"Impact event schema declares stopped/penetrated/breached/destroyed/edge/sever/deflect/shield kinds."
	)

	var required_event_keys := ["kind", "part_id", "edge_id", "point_local", "normal_local", "direction_local", "damage", "residual_ap", "weapon_id", "damage_type", "material", "tick"]
	var nodes := [_node_record("core", 0.0, 0.0), _node_record("n001", 2.0, 0.0)]
	var edges := [_edge_record("e000", "core", "n001")]
	var panels := [_panel_record("p000", "e000", "+z", "steel", 0.1)]
	var ray_origin := Vector3(20.0, 0.0, -1.0)
	var ray_direction := Vector3(-1.0, 0.0, 0.0)
	var event_context := {"weapon": "FX Test", "weapon_id": "fx_test", "damage_type": "kinetic", "tick": 17, "impact_arc": "starboard"}

	var stopped_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, nodes, edges, panels)
	var stopped_result: Dictionary = StructuralCombatScript.resolve_ray_damage(stopped_fixture["state"], ray_origin, ray_direction, 40.0, 2.0, {"armor_penetration": 0.0}, event_context)
	var stopped_events: Array = stopped_result.get("impact_events", [])
	_check(stopped_events.size() == 1 and str(stopped_events[0].get("kind", "")) == "panel_stopped", "A stopped round emits one panel_stopped impact event.")

	var penetrated_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, nodes, edges, panels)
	var penetrated_result: Dictionary = StructuralCombatScript.resolve_ray_damage(penetrated_fixture["state"], ray_origin, ray_direction, 40.0, 2.0, {"armor_penetration": 30.0}, event_context)
	var penetrated_events: Array = penetrated_result.get("impact_events", [])
	_check(penetrated_events.size() >= 1 and str(penetrated_events[0].get("kind", "")) == "panel_penetrated", "A penetrating round emits a panel_penetrated event for the panel interaction.")

	var breach_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, nodes, edges, panels)
	var breach_state: Dictionary = breach_fixture["state"]
	var breach_base := float(breach_state.get("panel_base_integrity", {}).get("p000", 0.0))
	StructuralCombatScript.apply_panel_damage(breach_state, "p000", breach_base * 0.35, {"weapon": "Setup"})
	var breach_result: Dictionary = StructuralCombatScript.resolve_ray_damage(breach_state, ray_origin, ray_direction, 40.0, breach_base * 0.15, {"armor_penetration": 30.0}, event_context)
	var breach_events: Array = breach_result.get("impact_events", [])
	_check(breach_events.size() >= 1 and str(breach_events[0].get("kind", "")) == "panel_breached", "A penetrating round that crosses the breach ratio emits panel_breached.")

	var destroyed_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, nodes, edges, panels)
	var destroyed_result: Dictionary = StructuralCombatScript.resolve_ray_damage(destroyed_fixture["state"], ray_origin, ray_direction, 40.0, 50.0, {"armor_penetration": 30.0}, event_context)
	var destroyed_events: Array = destroyed_result.get("impact_events", [])
	_check(destroyed_events.size() >= 2 and str(destroyed_events[0].get("kind", "")) == "panel_destroyed" and str(destroyed_events[1].get("kind", "")) == "edge_hit", "A destroying shot emits panel_destroyed then edge_hit in ray order.")

	var edge_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, nodes, edges, panels)
	var edge_state: Dictionary = edge_fixture["state"]
	StructuralCombatScript.apply_panel_damage(edge_state, "p000", float(edge_state.get("panel_base_integrity", {}).get("p000", 0.0)) + 1.0, {"weapon": "Setup"})
	var edge_result: Dictionary = StructuralCombatScript.resolve_ray_damage(edge_state, ray_origin, ray_direction, 40.0, 1.0, {"armor_penetration": 0.0}, event_context)
	var edge_events: Array = edge_result.get("impact_events", [])
	_check(edge_events.size() == 1 and str(edge_events[0].get("kind", "")) == "edge_hit", "An exposed girder hit emits edge_hit.")

	var sever_fixture := _make_structural_state(kestrel, components, combat, shipbuilding, nodes, edges, panels)
	var sever_state: Dictionary = sever_fixture["state"]
	StructuralCombatScript.apply_panel_damage(sever_state, "p000", float(sever_state.get("panel_base_integrity", {}).get("p000", 0.0)) + 1.0, {"weapon": "Setup"})
	var sever_amount := StructuralCombatScript.get_edge_base_integrity(sever_state, "e000") * 2.0 + 10.0
	var sever_result: Dictionary = StructuralCombatScript.resolve_ray_damage(sever_state, ray_origin, ray_direction, 40.0, sever_amount, {"armor_penetration": 0.0}, event_context)
	var sever_events: Array = sever_result.get("impact_events", [])
	_check(sever_events.size() >= 1 and str(sever_events[0].get("kind", "")) == "edge_severed", "A lethal girder hit emits edge_severed.")

	var schema_ok := true
	var direction_ok := true
	var material_ok := true
	var tick_ok := true
	var weapon_ok := true
	var damage_type_ok := true
	var all_sample_events: Array = []
	all_sample_events.append_array(stopped_events)
	all_sample_events.append_array(penetrated_events)
	all_sample_events.append_array(breach_events)
	all_sample_events.append_array(destroyed_events)
	all_sample_events.append_array(edge_events)
	all_sample_events.append_array(sever_events)
	for raw_event in all_sample_events:
		if not (raw_event is Dictionary):
			schema_ok = false
			continue
		var event: Dictionary = raw_event
		for key in required_event_keys:
			if not event.has(key):
				schema_ok = false
		if not (event.get("point_local", null) is Vector3) or not (event.get("normal_local", null) is Vector3) or not (event.get("direction_local", null) is Vector3):
			schema_ok = false
		if event.get("direction_local", Vector3.ZERO).dot(ray_direction) < 0.99:
			direction_ok = false
		if str(event.get("material", "")) != "steel":
			material_ok = false
		if int(event.get("tick", -1)) != 17:
			tick_ok = false
		if str(event.get("weapon_id", "")) != "fx_test":
			weapon_ok = false
		if str(event.get("damage_type", "")) != "kinetic":
			damage_type_ok = false
	_check(
		schema_ok and direction_ok and material_ok and tick_ok and weapon_ok and damage_type_ok and not all_sample_events.is_empty(),
		"Every structural impact event carries the complete schema (part/edge ids, local point/normal/direction, damage, residual AP, weapon, damage type, material, tick)."
	)
	_check(
		str(stopped_events[0].get("part_id", "")) == "p000" and str(stopped_events[0].get("edge_id", "")) == "e000"
		and str(sever_events[0].get("part_id", "")) == "e000" and str(sever_events[0].get("edge_id", "")) == "e000",
		"Panel events carry both part and host edge ids; girder events use the edge id for both.")
	_check(
		float(stopped_events[0].get("residual_ap", -1.0)) >= 0.0 and float(penetrated_events[0].get("residual_ap", 0.0)) > 0.0
		and float(penetrated_events[0].get("damage", 0.0)) > 0.0,
		"Penetration events carry positive residual AP and applied damage."
	)

	# Defense events: shield_hit and armor_deflect.
	var shield_defense := DefenseComponentScript.new()
	shield_defense.setup({"armor": 0.0, "armor_mitigation": 0.0, "shield_capacity": 100.0, "shield_regen": 0.0}, combat)
	var shield_result: Dictionary = shield_defense.resolve_hit(10.0, Vector3(0.0, 0.0, 1.0), Basis.IDENTITY, {"armor_penetration": 0.0})
	var shield_result_events: Array = shield_result.get("events", [])
	_check(
		shield_result_events.size() == 1 and str((shield_result_events[0] as Dictionary).get("kind", "")) == "shield_hit"
		and float((shield_result_events[0] as Dictionary).get("amount", 0.0)) > 0.0,
		"DefenseComponent emits a structured shield_hit event without changing the damage pipeline."
	)
	var deflect_defense := DefenseComponentScript.new()
	deflect_defense.setup({"armor": 400.0, "armor_mitigation": 0.0, "shield_capacity": 0.0, "shield_regen": 0.0}, combat)
	var deflect_result: Dictionary = deflect_defense.resolve_hit(10.0, Vector3(0.0, 0.0, 1.0), Basis.IDENTITY, {"armor_penetration": 0.0})
	var deflect_result_events: Array = deflect_result.get("events", [])
	_check(
		deflect_result_events.size() == 1 and str((deflect_result_events[0] as Dictionary).get("kind", "")) == "armor_deflect"
		and str((deflect_result_events[0] as Dictionary).get("arc", "")) == "fore",
		"DefenseComponent emits a structured armor_deflect event when armor deflects the hit."
	)

	# Deterministic hash sampling.
	var first_sample := DebrisMathScript.sample_unit(42, "p000", 3, 7919)
	var second_sample := DebrisMathScript.sample_unit(42, "p000", 3, 7919)
	var other_tick := DebrisMathScript.sample_unit(43, "p000", 3, 7919)
	var other_index := DebrisMathScript.sample_unit(42, "p000", 4, 7919)
	var other_salt := DebrisMathScript.sample_unit(42, "p000", 3, 7920)
	_check(
		first_sample == second_sample and first_sample >= 0.0 and first_sample < 1.0
		and (first_sample != other_tick or first_sample != other_index or first_sample != other_salt)
		and sample_unit_pair_differs(first_sample, other_tick, other_index, other_salt),
		"Deterministic hash sampling is repeatable, in [0,1), and sensitive to tick, part, spawn index, and salt."
	)

	# Caliber math.
	var low_caliber := DebrisMathScript.caliber_for(0.001, fx)
	var high_caliber := DebrisMathScript.caliber_for(100000.0, fx)
	var override_caliber := DebrisMathScript.caliber_for(50.0, fx, 0.06)
	_check(
		absf(low_caliber - float(fx.get("caliber_min", 0.02))) < 0.0001
		and absf(high_caliber - float(fx.get("caliber_max", 0.08))) < 0.0001
		and absf(override_caliber - 0.06) < 0.0001,
		"Caliber defaults to damage^(1/3) * scale clamped to 0.02-0.08 m, with per-weapon override support."
	)

	# Descriptor directionality and descriptor determinism.
	var base_event := {
		"kind": "panel_penetrated", "part_id": "p000", "edge_id": "e000",
		"point_world": Vector3.ZERO, "normal_world": Vector3(1.0, 0.0, 0.0),
		"direction_world": Vector3(-1.0, 0.0, 0.0), "damage": 50.0, "tick": 23,
		"material": "steel", "part_span": 2.1, "part_thickness": 0.09,
		"ship_velocity": Vector3.ZERO, "ship_angular_velocity": Vector3.ZERO,
		"ship_origin_world": Vector3.ZERO, "ship_key": "test_ship", "weapon_id": ""
	}
	var penetration_descriptors := DebrisMathScript.build_descriptors(base_event, fx, 0.05)
	var penetration_repeat := DebrisMathScript.build_descriptors(base_event, fx, 0.05)
	_check(
		str(penetration_descriptors) == str(penetration_repeat)
		and penetration_descriptors.size() == 1 + 5 + 4
		and str(penetration_descriptors[0].get("class", "")) == "chunk"
		and str(penetration_descriptors[0].get("event_kind", "")) == "panel_penetrated",
		"Descriptor generation is deterministic and expands the configured chunk/chip/spark counts in stable order."
	)
	var chunk_along := 0
	var chunk_count := 0
	var chip_positive := 0
	var chip_negative := 0
	var spark_positive := 0
	var spark_negative := 0
	var chip_size_ok := true
	var chunk_size_ok := true
	var chunk_expected := clampf(2.1 / 3.0, float(fx.get("chunk_min", 0.05)), float(fx.get("chunk_max", 0.9))) * 0.68
	for raw_descriptor in penetration_descriptors:
		var descriptor: Dictionary = raw_descriptor
		var velocity: Vector3 = descriptor.get("velocity", Vector3.ZERO)
		var along := velocity.normalized().dot(Vector3(-1.0, 0.0, 0.0))
		var debris_class := str(descriptor.get("class", ""))
		if debris_class == "chunk":
			chunk_count += 1
			if along > 0.5:
				chunk_along += 1
			var size: Vector3 = descriptor.get("size", Vector3.ZERO)
			chunk_size_ok = chunk_size_ok and size.x >= chunk_expected - 0.001 and size.x <= chunk_expected * 1.28 * 1.28 + 0.05
		elif debris_class == "chip":
			if along > 0.0:
				chip_positive += 1
			else:
				chip_negative += 1
			var size: Vector3 = descriptor.get("size", Vector3.ZERO)
			chip_size_ok = chip_size_ok and maxf(size.x, maxf(size.y, size.z)) <= float(fx.get("caliber_max", 0.08)) + 0.0001 and minf(size.x, minf(size.y, size.z)) >= 0.005
		elif debris_class == "spark":
			if along > 0.0:
				spark_positive += 1
			else:
				spark_negative += 1
		var ttl_value := float(descriptor.get("ttl", -1.0))
		var class_ttl: Array = ttl.get(debris_class, [0.0, 999.0])
		var ttl_ok := ttl_value >= float(class_ttl[0]) - 0.001 and ttl_value <= float(class_ttl[1]) + 0.001
		if not ttl_ok:
			chip_size_ok = false
	_check(
		chunk_count == 1 and chunk_along == 1 and chip_positive >= 3 and chip_negative >= 1
		and spark_positive >= 1 and spark_negative >= 1 and chip_size_ok and chunk_size_ok,
		"Penetration exit spall follows the shot axis on the back face, with minor front ejecta, caliber-clamped chips, and in-range TTLs."
	)

	var stopped_event := base_event.duplicate(true)
	stopped_event["kind"] = "panel_stopped"
	stopped_event["normal_world"] = Vector3(1.0, 0.0, 0.0)
	var stopped_descriptors := DebrisMathScript.build_descriptors(stopped_event, fx, 0.05)
	var ejecta_ok := not stopped_descriptors.is_empty()
	for raw_descriptor in stopped_descriptors:
		var velocity: Vector3 = (raw_descriptor as Dictionary).get("velocity", Vector3.ZERO)
		if velocity.normalized().dot(Vector3(-1.0, 0.0, 0.0)) >= 0.0:
			ejecta_ok = false
	_check(ejecta_ok and stopped_descriptors.size() == 4 + 5, "Stopped-hit ejecta opposes the incoming shot axis.")

	var deflect_event := base_event.duplicate(true)
	deflect_event["kind"] = "armor_deflect"
	deflect_event["part_id"] = "armor"
	var deflect_descriptors := DebrisMathScript.build_descriptors(deflect_event, fx, 0.05)
	var tracer_count := 0
	var tracer_ok := false
	for raw_descriptor in deflect_descriptors:
		var descriptor: Dictionary = raw_descriptor
		if str(descriptor.get("class", "")) == "tracer":
			tracer_count += 1
			var velocity: Vector3 = descriptor.get("velocity", Vector3.ZERO)
			tracer_ok = velocity.normalized().dot(Vector3(-1.0, 0.0, 0.0)) < -0.5
	_check(tracer_count == 1 and tracer_ok and deflect_descriptors.size() == 7, "Armor deflection emits exactly one ricochet tracer along the reflection plus sparks.")

	# Momentum inheritance mirrors compute_detached_motion().
	var moving_event := base_event.duplicate(true)
	moving_event["ship_velocity"] = Vector3(0.0, 0.0, 5.0)
	moving_event["ship_angular_velocity"] = Vector3(0.0, 1.0, 0.0)
	moving_event["ship_origin_world"] = Vector3.ZERO
	moving_event["point_world"] = Vector3(1.0, 0.0, 0.0)
	moving_event["kind"] = "panel_stopped"
	var inherited := DebrisMathScript.inherited_point_velocity(moving_event)
	var moving_descriptors := DebrisMathScript.build_descriptors(moving_event, fx, 0.05)
	var rest_descriptors := DebrisMathScript.build_descriptors(stopped_event, fx, 0.05)
	var momentum_ok := inherited.is_equal_approx(Vector3(0.0, 0.0, 4.0))
	if moving_descriptors.size() != rest_descriptors.size():
		momentum_ok = false
	else:
		for index in range(moving_descriptors.size()):
			var moving_velocity: Vector3 = (moving_descriptors[index] as Dictionary).get("velocity", Vector3.ZERO)
			var rest_velocity: Vector3 = (rest_descriptors[index] as Dictionary).get("velocity", Vector3.ZERO)
			if not (moving_velocity - rest_velocity).is_equal_approx(inherited):
				momentum_ok = false
				break
	_check(momentum_ok, "Debris inherits v_ship + omega x r at the impact point, mirroring compute_detached_motion().")

	var damped := DebrisMathScript.damp_velocity(Vector3(10.0, 0.0, 0.0), 0.12, 1.0 / 60.0)
	_check(damped.is_equal_approx(Vector3(10.0 * (1.0 - 0.12 / 60.0), 0.0, 0.0)), "Ballistic damping scales velocity by the data-driven fixed-tick factor.")

	# Telemetry fx counters.
	var telemetry := CombatTelemetryScript.new()
	telemetry.record_fx_state({"spawned": 12, "despawned": 4, "peak_live": 9, "evictions": 2, "live": 8, "by_kind": {"panel_breached": 12}})
	var fx_report: Dictionary = telemetry.report().get("fx", {})
	_check(
		int(fx_report.get("spawned", 0)) == 12 and int(fx_report.get("despawned", 0)) == 4
		and int(fx_report.get("peak_live", 0)) == 9 and int(fx_report.get("evictions", 0)) == 2
		and int(telemetry.get_fx_counters().get("live", 0)) == 8
		and telemetry.format_report().contains("FX spawned=12")
		and str(fx_report.get("by_kind", {}).get("panel_breached", 0)) == "12",
		"CombatTelemetry stores and surfaces fx counters (spawned, despawned, peak live, evictions) in the report."
	)

func sample_unit_pair_differs(a: float, b: float, c: float, d: float) -> bool:
	return a != b and a != c and a != d

func _node_record(node_id: String, x: float, y: float, z: float = 0.0) -> Dictionary:
	return {"id": node_id, "pos": [x, y, z]}

func _edge_record(edge_id: String, node_a: String, node_b: String, material: String = "steel", girder_type: String = "i_beam", section_rating: float = 0.0) -> Dictionary:
	return {
		"id": edge_id,
		"a": node_a,
		"b": node_b,
		"material": material,
		"girder_type": girder_type,
		"section_rating": section_rating
	}

func _panel_record(panel_id: String, edge_id: String, face: String = "+z", material: String = "steel", thickness: float = 0.1) -> Dictionary:
	return {
		"id": panel_id,
		"edge": edge_id,
		"face": face,
		"material": material,
		"thickness": thickness
	}

func _mesh_descendant_count(node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var count := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		count += _mesh_descendant_count(child)
	return count

func _retint_keel_design(design: ShipDesign, material_id: String, shipbuilding: Dictionary) -> ShipDesign:
	var copy: ShipDesign = design.duplicate_design()
	var data: Dictionary = MaterialLibraryScript.load_config(shipbuilding)
	for raw_edge in copy.edges:
		var edge: Dictionary = raw_edge
		if str(edge.get("girder_type", "")) != "keel_beam":
			continue
		edge["material"] = material_id
		var effective: Dictionary = MaterialLibraryScript.effective_girder("keel_beam", material_id, data)
		edge["section_rating"] = float(effective.get("strength_rating", 0.0))
	return copy

func _shots_to_sever_mid_keel(
		hull: Dictionary,
		design: ShipDesign,
		components: Dictionary,
		combat: Dictionary,
		shipbuilding: Dictionary,
		rail: Dictionary,
		rail_profile: Dictionary
	) -> int:
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(
		design, stats.get("load_result", {}), shipbuilding, combat, hull, components
	)
	var geometry: Dictionary = (combat.get("structural", {}) as Dictionary).get("geometry", {})
	var height := float((hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var fractions: Array = geometry.get("aim_height_fractions", [0.45])
	var aim_height := height * float(fractions[0] if not fractions.is_empty() else 0.45)
	var origin := Vector3(30.0, aim_height, -0.5)
	var direction := Vector3(-1.0, 0.0, 0.0)
	var damage := float(rail.get("damage", 0.0))
	var weapon_name := str(rail.get("name", "Rail Cannon"))
	var context := {
		"weapon": weapon_name,
		"weapon_id": "rail_cannon",
		"impact_arc": "starboard"
	}
	for shot in range(1, 13):
		StructuralCombatScript.resolve_ray_damage(
			state, origin, direction, 60.0, damage, rail_profile, context
		)
		if bool((state.get("edge_severed", {}) as Dictionary).get("e014", false)):
			return shot
	return 999

func _make_layer_fixture(spaced: bool, shipbuilding: Dictionary) -> ShipDesign:
	var nodes: Array = [
		{"id": "e000_a", "pos": [0.0, 0.0, 0.0]},
		{"id": "e000_b", "pos": [4.0, 0.0, 0.0]}
	]
	var edges: Array = [
		{"id": "e000", "a": "e000_a", "b": "e000_b", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0}
	]
	var panels: Array = []
	if spaced:
		nodes.append({"id": "e001_a", "pos": [0.0, 0.0, -2.0]})
		nodes.append({"id": "e001_b", "pos": [4.0, 0.0, -2.0]})
		edges.append({"id": "e001", "a": "e000_a", "b": "e001_a", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0})
		edges.append({"id": "e002", "a": "e001_a", "b": "e001_b", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0})
		edges.append({"id": "e003", "a": "e000_b", "b": "e001_b", "material": "steel", "girder_type": "keel_beam", "section_rating": 0.0})
		panels.append({"id": "p_outer", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.1})
		panels.append({"id": "p_inner", "edge": "e002", "face": "+z", "material": "steel", "thickness": 0.1})
	else:
		panels.append({"id": "p000", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.2})
	var graph := _graph_source(nodes, edges, panels, [], {}, "leviathan_destroyer")
	return ShipDesignScript.from_dict(graph, shipbuilding)

func _measure_layer_fixture(
		hull: Dictionary,
		design: ShipDesign,
		components: Dictionary,
		combat: Dictionary,
		shipbuilding: Dictionary,
		rail: Dictionary,
		rail_profile: Dictionary,
		target_edge_id: String
	) -> Dictionary:
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(
		design, stats.get("load_result", {}), shipbuilding, combat, hull, components
	)
	var damage := float(rail.get("damage", 0.0))
	var context := {
		"weapon": str(rail.get("name", "Rail Cannon")),
		"weapon_id": "rail_cannon",
		"impact_arc": "starboard"
	}
	var total_target_damage := 0.0
	var first_damage_shot := 0
	var sever_shot := 0
	for shot in range(1, 13):
		var result: Dictionary = StructuralCombatScript.resolve_ray_damage(
			state, Vector3(30.0, 0.0, -2.0), Vector3(-1.0, 0.0, 0.0), 60.0, damage, rail_profile, context
		)
		var applied := 0.0
		for raw_hit in result.get("edges_hit", []):
			var hit: Dictionary = raw_hit
			if str(hit.get("id", "")) == target_edge_id:
				applied += float(hit.get("damage_applied", 0.0))
		total_target_damage += applied
		if first_damage_shot == 0 and applied > 0.0:
			first_damage_shot = shot
		if sever_shot == 0 and bool((state.get("edge_severed", {}) as Dictionary).get(target_edge_id, false)):
			sever_shot = shot
		if sever_shot > 0:
			break
	return {
		"first_damage_shot": first_damage_shot,
		"sever_shot": sever_shot,
		"target_damage": total_target_damage,
		"panel_mass": float(stats.get("panel_mass", 0.0))
	}

func _hull_by_id(hulls: Array, hull_id: String) -> Dictionary:
	for raw_hull in hulls:
		if raw_hull is Dictionary and str((raw_hull as Dictionary).get("id", "")) == hull_id:
			return raw_hull
	return {}

func _make_structural_state(
		hull: Dictionary,
		components: Dictionary,
		combat: Dictionary,
		shipbuilding: Dictionary,
		nodes: Array,
		edges: Array,
		panels: Array = [],
		modules: Array = [],
		fatigue: Dictionary = {},
		overstressed: Array = []
	) -> Dictionary:
	var graph := _graph_source(nodes, edges, panels, modules, fatigue, str(hull.get("id", "kestrel_corvette")))
	var design = ShipDesignScript.from_dict(graph, shipbuilding)
	var stats: Dictionary = ShipCalculatorScript.calculate_graph(hull, design, components, combat, shipbuilding)
	if not overstressed.is_empty():
		stats["load_result"]["overstressed_edges"] = overstressed.duplicate()
		stats["overstressed_edges"] = overstressed.duplicate()
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), shipbuilding, combat, hull, components)
	return {"design": design, "stats": stats, "state": state}

func _find_edge_result(load_result: Dictionary, edge_id: String) -> Dictionary:
	for raw in load_result.get("edge_results", []):
		if raw is Dictionary and str((raw as Dictionary).get("edge_id", "")) == edge_id:
			return raw
	return {}

func _warnings_contain(load_result: Dictionary, needle: String) -> bool:
	for raw_warning in load_result.get("warnings", []):
		if str(raw_warning).contains(needle):
			return true
	return false

func _validation_has_warning(validation: Dictionary, needle: String) -> bool:
	for raw_warning in validation.get("warnings", []):
		if str(raw_warning).contains(needle):
			return true
	return false

func _validation_has_error(validation: Dictionary, needle: String) -> bool:
	for raw_error in validation.get("errors", []):
		if str(raw_error).contains(needle):
			return true
	return false

func _issue_codes(issues) -> Array[String]:
	var result: Array[String] = []
	if issues is Array:
		for raw in issues:
			if raw is Dictionary:
				result.append(str((raw as Dictionary).get("code", "")))
	return result

func _blocking_issue_codes(issues) -> Array[String]:
	var result: Array[String] = []
	if issues is Array:
		for raw in issues:
			if raw is Dictionary and bool((raw as Dictionary).get("blocking", false)):
				var code := str((raw as Dictionary).get("code", ""))
				if not result.has(code):
					result.append(code)
	return result

func _compile_blocking_codes(blueprint: Dictionary, options: Dictionary) -> Array[String]:
	var result: Dictionary = BlueprintCompilerScript.compile(blueprint, options)
	return _blocking_issue_codes(result.get("issues", []))

func _mutate_node_site(blueprint: Dictionary, site_id: String, updates: Dictionary) -> bool:
	for raw_node in blueprint.get("nodes", []):
		if not (raw_node is Dictionary):
			continue
		for raw_site in (raw_node as Dictionary).get("sites", []):
			if not (raw_site is Dictionary):
				continue
			var site: Dictionary = raw_site
			if str(site.get("id", "")) != site_id:
				continue
			for key in updates.keys():
				site[str(key)] = updates[key]
			return true
	return false

func _mutate_panel_site(blueprint: Dictionary, site_id: String, updates: Dictionary) -> bool:
	for raw_panel in blueprint.get("panels", []):
		if not (raw_panel is Dictionary):
			continue
		for raw_site in (raw_panel as Dictionary).get("sites", []):
			if not (raw_site is Dictionary):
				continue
			var site: Dictionary = raw_site
			if str(site.get("id", "")) != site_id:
				continue
			for key in updates.keys():
				site[str(key)] = updates[key]
			return true
	return false

func _mutate_panel(blueprint: Dictionary, panel_id: String, updates: Dictionary) -> bool:
	for raw_panel in blueprint.get("panels", []):
		if not (raw_panel is Dictionary):
			continue
		var panel: Dictionary = raw_panel
		if str(panel.get("id", "")) != panel_id:
			continue
		for key in updates.keys():
			panel[str(key)] = updates[key]
		return true
	return false

func _shift_node_site(blueprint: Dictionary, site_id: String, offset: Vector3) -> bool:
	for raw_node in blueprint.get("nodes", []):
		if not (raw_node is Dictionary):
			continue
		for raw_site in (raw_node as Dictionary).get("sites", []):
			if not (raw_site is Dictionary):
				continue
			var site: Dictionary = raw_site
			if str(site.get("id", "")) != site_id:
				continue
			var current := SkeletonGraphScript.array_to_vector(site.get("world_position", site.get("position", [])))
			site["world_position"] = SkeletonGraphScript.vector_to_array(current + offset)
			return true
	return false

func _shift_panel_site(blueprint: Dictionary, site_id: String, offset: Vector3) -> bool:
	for raw_panel in blueprint.get("panels", []):
		if not (raw_panel is Dictionary):
			continue
		for raw_site in (raw_panel as Dictionary).get("sites", []):
			if not (raw_site is Dictionary):
				continue
			var site: Dictionary = raw_site
			if str(site.get("id", "")) != site_id:
				continue
			var current := SkeletonGraphScript.array_to_vector(site.get("world_position", site.get("position", [])))
			site["world_position"] = SkeletonGraphScript.vector_to_array(current + offset)
			return true
	return false

func _slot_total(hull: Dictionary) -> int:
	var total := 0
	var slots = hull.get("slots", {})
	if slots is Dictionary:
		for value in (slots as Dictionary).values():
			total += int(value)
	return total

func _stock_blueprint_for(hull_id: String, components: Dictionary, templates: Dictionary) -> Dictionary:
	var template_value = templates.get(hull_id, {})
	var template: Dictionary = template_value if template_value is Dictionary else {}
	var raw_loadout = template.get("stock_loadout", [])
	var loadout: Array = (raw_loadout as Array).duplicate(true) if raw_loadout is Array else []
	HullTemplateGeneratorScript.last_error = ""
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, components, {"loadout": loadout})
	if blueprint.is_empty():
		return blueprint
	blueprint.erase("name")
	blueprint.erase("design_id")
	blueprint.erase("hull_id")
	return blueprint

func _canonical_blueprint_json(blueprint: Dictionary, data: Dictionary) -> String:
	var canonical: Dictionary = BlueprintSerializerScript.from_dict(blueprint, data)
	var design = ShipDesignScript.from_dict(canonical, data)
	return JSON.stringify(BlueprintSerializerScript.to_dict(design, data), "", true, true)

func _string_list_contains(raw_values, needle: String) -> bool:
	if raw_values is Array:
		for raw in raw_values:
			if str(raw).contains(needle):
				return true
	return false

func _find_facing(facings: Array, facing_id: String) -> Dictionary:
	for raw in facings:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == facing_id:
			return raw
	return {}

func _load_signature(load_result: Dictionary) -> String:
	var parts := PackedStringArray()
	for raw in load_result.get("edge_results", []):
		var edge: Dictionary = raw
		parts.append("%s:%.8f:%.8f" % [str(edge.get("edge_id", "")), float(edge.get("stress_ratio", 0.0)), float(edge.get("bending_moment", 0.0))])
	return "|".join(parts)

func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		_failures.append("Missing file: %s" % path)
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _finish() -> void:
	if _failures.is_empty():
		print("SMOKE TEST OK: %d checks passed." % _checks)
		quit(0)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("SMOKE TEST FAILED: %d of %d checks failed." % [_failures.size(), _checks])
		quit(1)

func _run_shipbuilding_foundation_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var hull_map: Dictionary = {}
	for raw_hull in hulls:
		var hull: Dictionary = raw_hull
		hull_map[str(hull.get("id", ""))] = hull
	var core_id := MaterialLibraryScript.get_core_node_id(shipbuilding)
	var grid_unit := MaterialLibraryScript.get_grid_unit(shipbuilding)

	# Catalog contract: one authoritative list for UI, rules, visuals, and calculation.
	var available_parts: Array[PartDefinition] = PartCatalogScript.all_parts(shipbuilding, components, false)
	var all_parts: Array[PartDefinition] = PartCatalogScript.all_parts(shipbuilding, components, true)
	var category_counts: Dictionary = {}
	var unique_ids: Dictionary = {}
	var catalog_valid := true
	for definition in available_parts:
		category_counts[definition.category] = int(category_counts.get(definition.category, 0)) + 1
		if unique_ids.has(definition.id) or not definition.is_valid():
			catalog_valid = false
		unique_ids[definition.id] = true
		if definition.name.is_empty() or definition.icon.is_empty() or definition.visual_profile_id.is_empty():
			catalog_valid = false
		if definition.allowed_targets.is_empty() or definition.validation_requirements.is_empty():
			catalog_valid = false
		if definition.category != "node" and definition.gameplay_stats.is_empty():
			catalog_valid = false
		if definition.placement_behavior.is_empty():
			catalog_valid = false
	_check(
		available_parts.size() == 41 and all_parts.size() == 43 and catalog_valid
		and int(category_counts.get("girder", 0)) == 4 and int(category_counts.get("panel", 0)) == 2
		and int(category_counts.get("reactor", 0)) == 3 and int(category_counts.get("engine", 0)) == 3
		and int(category_counts.get("shield", 0)) == 3 and int(category_counts.get("weapon", 0)) == 5
		and int(category_counts.get("armor", 0)) == 3 and int(category_counts.get("utility", 0)) == 7
		and int(category_counts.get("fuel_tank", 0)) == 3 and int(category_counts.get("crew", 0)) == 1
		and int(category_counts.get("bridge", 0)) == 4 and int(category_counts.get("conduit", 0)) == 2
		and int(category_counts.get("hardpoint", 0)) == 1,
		"PartCatalog exposes one valid, complete, categorised catalog for every authored part."
	)
	_check(
		PartCatalogScript.get_part("girder:keel_beam", shipbuilding, components) != null
		and PartCatalogScript.get_part("panel:steel", shipbuilding, components) != null
		and PartCatalogScript.get_part("module:pulse_laser", shipbuilding, components) != null
		and PartCatalogScript.get_part("panel:titanium", shipbuilding, components) != null
		and PartCatalogScript.get_part("node:joint", shipbuilding) != null
		and PartCatalogScript.get_part("missing:part", shipbuilding, components) == null
		and PartCatalogScript.get_parts_for_category("panel", shipbuilding, components, false).size() == 2,
		"PartCatalog resolves stable prefixed IDs while keeping reserved panels out of the buildable list."
	)
	var node_definition: PartDefinition = PartCatalogScript.make_node_definition(shipbuilding)
	var girder_definition: PartDefinition = PartCatalogScript.get_part("girder:i_beam", shipbuilding, components)
	var panel_definition: PartDefinition = PartCatalogScript.get_part("panel:steel", shipbuilding, components)
	var module_definition: PartDefinition = PartCatalogScript.get_part("module:pulse_laser", shipbuilding, components)
	var module_ports_ok: bool = not module_definition.connection_ports.is_empty()
	var default_port_count := 0
	for port in module_definition.connection_ports:
		if str(port.get("id", "")) != "mount" or str(port.get("normal", "")) != str(port.get("face", "")):
			module_ports_ok = false
		if bool(port.get("default", false)):
			default_port_count += 1
	_check(
		node_definition.placement_behavior == PartDefinition.PLACEMENT_NODE
		and girder_definition.placement_behavior == PartDefinition.PLACEMENT_GIRDER
		and girder_definition.connection_ports.size() == 2
		and panel_definition.placement_behavior == PartDefinition.PLACEMENT_PANEL
		and module_definition.placement_behavior == PartDefinition.PLACEMENT_MODULE
		and module_ports_ok and default_port_count == 1
		and str(module_definition.parameters.get("default_normal", "")) == "+x",
		"Part definitions declare placement behavior, connection ports, and a single default module mount face."
	)

	var node_part: PartDefinition = PartCatalogScript.make_node_definition(shipbuilding)
	var girder_part: PartDefinition = PartCatalogScript.get_part("girder:keel_beam", shipbuilding, components)
	var panel_part: PartDefinition = PartCatalogScript.get_part("panel:steel", shipbuilding, components)
	var module_part: PartDefinition = PartCatalogScript.get_part("module:pulse_laser", shipbuilding, components)
	var base_nodes := [
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("n1", 2.0, 0.0, 0.0),
		_node_record("n2", 0.0, 2.0, 0.0)
	]
	var base_edges := [
		_edge_record("e0", "core", "n1", "steel", "keel_beam"),
		_edge_record("e1", "core", "n2", "steel", "keel_beam")
	]
	var base_source: Dictionary = _graph_source(base_nodes, base_edges, [], [], {}, "bastion_frigate")

	# Node placement: snapping, duplicate rejection, envelope, budgets, and candidate contract.
	var node_candidate = PlacementRuleEngineScript.evaluate(base_source, node_part, {
		"action": "add_node",
		"position": Vector3(1.24, 0.76, 0.01),
		"orientation": "+y"
	}, shipbuilding, components)
	var snapped_node_pos: Vector3 = node_candidate.transform.origin
	var node_snap_expected := SkeletonGraphScript.snap_position(Vector3(1.24, 0.76, 0.01), grid_unit)
	_check(
		node_candidate.valid and node_candidate.action == "add_node"
		and snapped_node_pos.is_equal_approx(node_snap_expected)
		and str(node_candidate.target.get("type", "")) == "work_plane"
		and str(node_candidate.parameters.get("new_node_id", "")).begins_with("n")
		and node_candidate.occupied_ids.is_empty()
		and snapped_node_pos.x / grid_unit == round(snapped_node_pos.x / grid_unit)
		and snapped_node_pos.y / grid_unit == round(snapped_node_pos.y / grid_unit)
		and snapped_node_pos.z / grid_unit == round(snapped_node_pos.z / grid_unit),
		"Node preview snaps to the active grid and returns a committed-ready transform and target."
	)
	var duplicate_node_candidate = PlacementRuleEngineScript.evaluate(base_source, node_part, {
		"action": "add_node",
		"position": Vector3.ZERO
	}, shipbuilding, components)
	_check(
		not duplicate_node_candidate.valid
		and duplicate_node_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_DUPLICATE_NODE)
		and duplicate_node_candidate.occupied_ids.has(core_id),
		"Duplicate joint preview is blocked and reports the occupied node ID."
	)
	var outside_node_candidate = PlacementRuleEngineScript.evaluate(base_source, node_part, {
		"action": "add_node",
		"position": Vector3(6.0, 0.0, 0.0)
	}, shipbuilding, components)
	_check(
		not outside_node_candidate.valid
		and outside_node_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_OUTSIDE_ENVELOPE),
		"Joint preview outside the hull envelope is rejected with a structured reason."
	)
	# Envelope axis mapping: X uses hull length, Y uses height, Z uses width.
	var envelope_source: Dictionary = _graph_source(
		[_node_record(core_id, 0.0, 0.0, 0.0)], [], [], [], {}, "kestrel_corvette"
	)
	var envelope_cases := [
		[Vector3(3.0, 0.0, 0.0), true],
		[Vector3(3.5, 0.0, 0.0), false],
		[Vector3(0.0, 0.5, 0.0), true],
		[Vector3(0.0, 1.0, 0.0), false],
		[Vector3(0.0, 0.0, 1.5), true],
		[Vector3(0.0, 0.0, 2.0), false]
	]
	var envelope_axes_ok := true
	for raw_case in envelope_cases:
		var envelope_case: Array = raw_case
		var envelope_point: Vector3 = envelope_case[0]
		var expect_valid := bool(envelope_case[1])
		var candidate = PlacementRuleEngineScript.evaluate(envelope_source, node_part, {
			"action": "add_node",
			"position": envelope_point
		}, shipbuilding, components)
		var outside := candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_OUTSIDE_ENVELOPE)
		if expect_valid and (not candidate.valid or outside):
			envelope_axes_ok = false
		if not expect_valid and (candidate.valid or not outside):
			envelope_axes_ok = false
	_check(
		envelope_axes_ok,
		"Envelope preview limits bind X to hull length, Y to height (Kestrel 0.9), and Z to width (Kestrel 3.0)."
	)
	var envelope_compile_axes_ok := true
	for raw_case in envelope_cases:
		var envelope_case: Array = raw_case
		var envelope_point: Vector3 = envelope_case[0]
		var expect_outside := not bool(envelope_case[1])
		var envelope_blueprint: Dictionary = _graph_source(
			[_node_record(core_id, 0.0, 0.0, 0.0), _node_record("n1", envelope_point.x, envelope_point.y, envelope_point.z)],
			[], [], [], {}, "kestrel_corvette"
		)
		var envelope_result: Dictionary = BlueprintCompilerScript.compile(envelope_blueprint, {
			"config": shipbuilding,
			"components": components,
			"hulls": hull_map
		})
		var found_outside := false
		for raw_issue in envelope_result.get("issues", []):
			if not (raw_issue is Dictionary):
				continue
			var issue: Dictionary = raw_issue
			if str(issue.get("code", "")) == "OUTSIDE_HULL_ENVELOPE" and str(issue.get("message", "")).contains("Node n1"):
				found_outside = true
		if found_outside != expect_outside:
			envelope_compile_axes_ok = false
	_check(
		envelope_compile_axes_ok,
		"Blueprint compilation enforces length-sized X, height-sized Y, and width-sized Z envelope limits."
	)
	var invalid_part_candidate = PlacementRuleEngineScript.evaluate(base_source, null, {"action": "add_node"}, shipbuilding, components)
	var unknown_action_candidate = PlacementRuleEngineScript.evaluate(base_source, node_part, {"action": "explode"}, shipbuilding, components)
	_check(
		not invalid_part_candidate.valid and invalid_part_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_INVALID_PART)
		and not unknown_action_candidate.valid and unknown_action_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_INVALID_PART),
		"Unknown or missing parts produce INVALID_PART instead of silent no-ops."
	)

	# Girder placement: snapping, endpoint adoption, duplicate/overlap/length/envelope/budget/connectivity.
	var girder_source: Dictionary = _graph_source([_node_record(core_id, 0.0, 0.0, 0.0)], [], [], [], {}, "bastion_frigate")
	var girder_candidate = PlacementRuleEngineScript.preview_girder(
		girder_source, "keel_beam", "steel", core_id, Vector3(2.04, 0.07, 0.0), "", shipbuilding, components
	)
	_check(
		girder_candidate.valid and girder_candidate.action == "add_edge"
		and str(girder_candidate.target.get("type", "")) == "grid_point"
		and (girder_candidate.parameters.get("end_position", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(2.0, 0.0, 0.0))
		and absf(float(girder_candidate.parameters.get("length", 0.0)) - 2.0) < 0.001
		and (girder_candidate.preview.get("a", Vector3.ZERO) as Vector3).is_equal_approx(Vector3.ZERO)
		and (girder_candidate.preview.get("b", Vector3.ZERO) as Vector3).is_equal_approx(Vector3(2.0, 0.0, 0.0))
		and (girder_candidate.parameters.get("end_position", Vector3.ZERO) as Vector3).is_equal_approx(
			SkeletonGraphScript.snap_position(Vector3(2.04, 0.07, 0.0), grid_unit)
		),
		"Girder anchor/endpoint preview snaps the endpoint and exposes the exact segment transform data."
	)
	var girder_commit_source: Dictionary = girder_source.duplicate(true)
	var girder_commit = PlacementRuleEngineScript.commit(girder_commit_source, girder_candidate, shipbuilding, components)
	_check(
		girder_commit.ok and girder_commit.reasons.is_empty()
		and not girder_commit.changed_ids.is_empty()
		and int((girder_commit_source.get("nodes", []) as Array).size()) == 2
		and int((girder_commit_source.get("edges", []) as Array).size()) == 1
		and int(girder_commit_source.get("version", 0)) == 4
		and str(girder_commit.operation.get("type", "")) == "add_edge"
		and girder_commit.message.contains("Girder placed"),
		"Committing a valid girder mutates the source once and returns the created IDs and operation."
	)
	var adopt_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "i_beam", "steel", "core", Vector3(2.10, 0.0, 0.0), "", shipbuilding, components
	)
	_check(
		not adopt_candidate.valid
		and str(adopt_candidate.target.get("type", "")) == "node"
		and str(adopt_candidate.target.get("id", "")) == "n1"
		and adopt_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_DUPLICATE_EDGE),
		"Girder endpoint snapping adopts a nearby existing joint and blocks a duplicate connection."
	)
	var same_endpoint_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3.ZERO, "", shipbuilding, components
	)
	_check(
		not same_endpoint_candidate.valid
		and same_endpoint_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_SAME_ENDPOINT),
		"Girder anchors cannot share the endpoint position and report SAME_ENDPOINT."
	)
	var overlap_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3(1.0, 0.0, 0.0), "", shipbuilding, components
	)
	_check(
		not overlap_candidate.valid
		and overlap_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_OVERLAP),
		"Collinear girder placement over an existing span reports GEOMETRY_OVERLAP."
	)
	var outside_girder_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3(6.0, 0.0, 0.0), "", shipbuilding, components
	)
	_check(
		not outside_girder_candidate.valid
		and outside_girder_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_OUTSIDE_ENVELOPE),
		"Girder endpoint placement outside the hull envelope is blocked."
	)
	var short_limit_config: Dictionary = shipbuilding.duplicate(true)
	short_limit_config["limits"]["min_edge_length"] = 1.0
	var short_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3(0.5, 0.0, 0.0), "", short_limit_config, components
	)
	var long_limit_config: Dictionary = shipbuilding.duplicate(true)
	long_limit_config["limits"]["max_edge_length"] = 1.0
	var long_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3(0.0, -1.5, 0.0), "", long_limit_config, components
	)
	_check(
		not short_candidate.valid and short_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_EDGE_TOO_SHORT)
		and not long_candidate.valid and long_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_EDGE_TOO_LONG),
		"Girder length limits block too-short and too-long spans with distinct reason codes."
	)
	var bad_material_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "unobtainium", "core", Vector3(0.0, -1.0, 0.0), "", shipbuilding, components
	)
	_check(
		not bad_material_candidate.valid
		and bad_material_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_INVALID_PART),
		"Girders backed by an unavailable material are rejected before mutation."
	)
	var orphan_source: Dictionary = _graph_source([
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("orphan", 4.0, 0.0, 0.0)
	], [], [], [], {}, "bastion_frigate")
	var disconnected_edge_candidate = PlacementRuleEngineScript.preview_girder(
		orphan_source, "keel_beam", "steel", "orphan", Vector3(4.0, 0.0, -1.0), "", shipbuilding, components
	)
	_check(
		not disconnected_edge_candidate.valid
		and disconnected_edge_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_CONNECTIVITY),
		"Girder placement on an isolated joint is rejected as DISCONNECTED_STRUCTURE."
	)
	var edge_budget_config: Dictionary = shipbuilding.duplicate(true)
	edge_budget_config["hull_budgets"]["bastion_frigate"]["max_edges"] = 2
	var edge_budget_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3(0.0, -1.5, 0.0), "", edge_budget_config, components
	)
	var node_budget_config: Dictionary = shipbuilding.duplicate(true)
	node_budget_config["hull_budgets"]["bastion_frigate"]["max_nodes"] = 3
	var node_budget_node_candidate = PlacementRuleEngineScript.evaluate(base_source, node_part, {
		"action": "add_node",
		"position": Vector3(1.0, 1.0, 0.0)
	}, node_budget_config, components)
	var node_budget_girder_candidate = PlacementRuleEngineScript.preview_girder(
		base_source, "keel_beam", "steel", "core", Vector3(0.0, -1.5, 0.0), "", node_budget_config, components
	)
	_check(
		not edge_budget_candidate.valid and edge_budget_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_BUDGET_EDGES)
		and not node_budget_node_candidate.valid and node_budget_node_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_BUDGET_NODES)
		and not node_budget_girder_candidate.valid and node_budget_girder_candidate.blocking_codes().has(PlacementRuleEngineScript.ERR_BUDGET_NODES),
		"Hull node and girder budgets block placements and identify the exhausted bucket."
	)
	# Panel placement: edge/face checks, parallel faces, duplicates, thickness clamps, envelope, connectivity.
	var panel_candidate = PlacementRuleEngineScript.preview_panel(base_source, "steel", "e0", "+z", 0.12, shipbuilding, components)
	_check(
		panel_candidate.valid and panel_candidate.action == "add_panel"
		and str(panel_candidate.target.get("type", "")) == "edge"
		and str(panel_candidate.target.get("id", "")) == "e0"
		and str(panel_candidate.target.get("face", "")) == "+z"
		and absf(float(panel_candidate.parameters.get("thickness", 0.0)) - 0.12) < 0.001
		and panel_candidate.occupied_ids.has("e0"),
		"Panel preview resolves a highlighted edge and explicit face with the requested thickness."
	)
	var thickness_low = PlacementRuleEngineScript.preview_panel(base_source, "steel", "e0", "+z", 0.001, shipbuilding, components)
	var thickness_high = PlacementRuleEngineScript.preview_panel(base_source, "steel", "e0", "+z", 5.0, shipbuilding, components)
	_check(
		thickness_low.valid and thickness_high.valid
		and absf(float(thickness_low.parameters.get("thickness", 0.0)) - 0.05) < 0.001
		and absf(float(thickness_high.parameters.get("thickness", 0.0)) - 0.3) < 0.001,
		"Panel thickness is clamped to the configured minimum and maximum before commitment."
	)
	var bad_face_panel = PlacementRuleEngineScript.preview_panel(base_source, "steel", "e0", "sideways", 0.1, shipbuilding, components)
	var parallel_panel = PlacementRuleEngineScript.preview_panel(base_source, "steel", "e0", "+x", 0.1, shipbuilding, components)
	var missing_edge_panel = PlacementRuleEngineScript.preview_panel(base_source, "steel", "missing", "+z", 0.1, shipbuilding, components)
	_check(
		not bad_face_panel.valid and bad_face_panel.blocking_codes().has(PlacementRuleEngineScript.ERR_INVALID_FACE)
		and not parallel_panel.valid and parallel_panel.blocking_codes().has(PlacementRuleEngineScript.ERR_FACE_PARALLEL)
		and not missing_edge_panel.valid and missing_edge_panel.blocking_codes().has(PlacementRuleEngineScript.ERR_TARGET_REQUIRED),
		"Panel preview rejects invalid, parallel, and missing targets with specific reason codes."
	)
	var panel_duplicate_source: Dictionary = _graph_source(
		base_nodes, base_edges, [_panel_record("p0", "e0", "+z", "steel", 0.1)], [], {}, "bastion_frigate"
	)
	var duplicate_panel = PlacementRuleEngineScript.preview_panel(panel_duplicate_source, "steel", "e0", "+z", 0.1, shipbuilding, components)
	_check(
		not duplicate_panel.valid and duplicate_panel.blocking_codes().has(PlacementRuleEngineScript.ERR_DUPLICATE_PANEL)
		and duplicate_panel.occupied_ids.has("p0"),
		"Duplicate panel preview is blocked and points at the occupying panel."
	)
	var high_side_nodes := [
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("hi_a", 0.0, 2.8, 0.0),
		_node_record("hi_b", 2.0, 2.8, 0.0)
	]
	var high_side_edges := [
		_edge_record("e0", "core", "hi_a", "steel", "keel_beam"),
		_edge_record("e1", "hi_a", "hi_b", "steel", "keel_beam")
	]
	var high_side_source: Dictionary = _graph_source(high_side_nodes, high_side_edges, [], [], {}, "bastion_frigate")
	var outside_panel = PlacementRuleEngineScript.preview_panel(high_side_source, "steel", "e1", "+z", 0.1, shipbuilding, components)
	_check(
		not outside_panel.valid and outside_panel.blocking_codes().has(PlacementRuleEngineScript.ERR_OUTSIDE_ENVELOPE),
		"Panel preview checks every corner against the hull envelope, not only the girder centre."
	)
	var panel_commit_source: Dictionary = base_source.duplicate(true)
	var panel_commit = PlacementRuleEngineScript.commit(panel_commit_source, panel_candidate, shipbuilding, components)
	_check(
		panel_commit.ok and panel_commit.changed_ids.size() == 1
		and str(panel_commit.operation.get("type", "")) == "add_panel"
		and str(panel_commit.operation.get("panel_id", "")).begins_with("p")
		and int((panel_commit_source.get("panels", []) as Array).size()) == 1
		and panel_commit.message.contains("Panel attached"),
		"Committing a valid panel adds one panel and returns its stable ID."
	)
	var orphan_panel_source: Dictionary = _graph_source([
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("oa", 4.0, 0.0, 0.0),
		_node_record("ob", 4.0, 0.5, 0.0)
	], [_edge_record("e0", "oa", "ob", "steel", "i_beam")], [], [], {}, "bastion_frigate")
	var disconnected_panel = PlacementRuleEngineScript.preview_panel(orphan_panel_source, "steel", "e0", "+z", 0.1, shipbuilding, components)
	_check(
		not disconnected_panel.valid and disconnected_panel.blocking_codes().has(PlacementRuleEngineScript.ERR_CONNECTIVITY),
		"Panels attached to an isolated girder are rejected as DISCONNECTED_STRUCTURE."
	)

	# Module placement: visible ports, default normals, ordinal stacking, occupancy, envelope, budgets, connectivity.
	var module_candidate = PlacementRuleEngineScript.preview_module(base_source, "pulse_laser", "core", "+y", "", shipbuilding, components)
	var selected_host_port_id := str(module_candidate.target.get("host_port", ""))
	var selected_host_port: Dictionary = {}
	for raw_port in ModuleMountSystemScript.host_ports(base_source, "node", "core", components, shipbuilding):
		if str((raw_port as Dictionary).get("id", "")) == selected_host_port_id:
			selected_host_port = raw_port
			break
	var selected_port_position: Vector3 = selected_host_port.get("position_world", Vector3.ZERO)
	var module_extent := ModuleMountSystemScript.extent_along_normal(module_part.dimensions, Vector3.UP)
	var expected_module_origin := selected_port_position + Vector3.UP * module_extent * 0.5
	_check(
		module_candidate.valid and module_candidate.action == "add_module"
		and str(module_candidate.target.get("type", "")) == "port"
		and str(module_candidate.target.get("id", "")) == "core:+y:0"
		and int(module_candidate.target.get("ordinal", -1)) == 0
		and module_candidate.transform.origin.is_equal_approx(expected_module_origin)
		and absf(float(module_candidate.parameters.get("port_ordinal", -1))) < 0.001,
		"Module preview resolves a real mounting port, category footprint height, and mount offset."
	)
	var default_normal_candidate = PlacementRuleEngineScript.preview_module(base_source, "pulse_laser", "core", "", "", shipbuilding, components)
	_check(
		default_normal_candidate.valid
		and str(default_normal_candidate.target.get("id", "")) == "core:+x:0"
		and str(default_normal_candidate.parameters.get("face", "")) == "+x",
		"Module placement without an explicit face uses the catalog default mount normal."
	)
	var stacked_module_source: Dictionary = _graph_source(
		base_nodes, base_edges, [], [{
			"id": "m000", "node": "core", "type": "pulse_laser", "normal": [0.0, 1.0, 0.0]
		}], {}, "leviathan_destroyer"
	)
	var stacked_module = PlacementRuleEngineScript.preview_module(stacked_module_source, "pulse_laser", "core", "+y", "", shipbuilding, components)
	var stack_clearance := float(shipbuilding.get("mounting", {}).get("stack_clearance", 0.06))
	var expected_stack_offset := selected_port_position + Vector3.UP * (module_extent * 1.5 + stack_clearance)
	_check(
		stacked_module.valid
		and str(stacked_module.target.get("id", "")) == "core:+y:1"
		and int(stacked_module.target.get("ordinal", -1)) == 1
		and stacked_module.transform.origin.is_equal_approx(expected_stack_offset),
		"Repeated modules on one face receive increasing port ordinals and explicit stacked transforms."
	)
	var occupied_module = PlacementRuleEngineScript.evaluate(stacked_module_source, module_part, {
		"action": "add_module",
		"component_id": "pulse_laser",
		"node_id": "core",
		"normal": "+y",
		"port_id": "core:+y:0"
	}, shipbuilding, components)
	_check(
		not occupied_module.valid and occupied_module.blocking_codes().has(PlacementRuleEngineScript.ERR_PORT_OCCUPIED),
		"Explicitly targeting an occupied mounting port reports PORT_OCCUPIED."
	)
	var missing_module_target = PlacementRuleEngineScript.preview_module(base_source, "pulse_laser", "", "+y", "", shipbuilding, components)
	var invalid_module_face = PlacementRuleEngineScript.preview_module(base_source, "pulse_laser", "core", "sideways", "", shipbuilding, components)
	var invalid_component = PlacementRuleEngineScript.evaluate(base_source, module_part, {
		"action": "add_module",
		"component_id": "not_a_component",
		"node_id": "core",
		"normal": "+x"
	}, shipbuilding, components)
	_check(
		not missing_module_target.valid and missing_module_target.blocking_codes().has(PlacementRuleEngineScript.ERR_TARGET_REQUIRED)
		and not invalid_module_face.valid and invalid_module_face.blocking_codes().has(PlacementRuleEngineScript.ERR_INVALID_FACE)
		and not invalid_component.valid and invalid_component.blocking_codes().has(PlacementRuleEngineScript.ERR_INVALID_COMPONENT),
		"Module preview rejects missing ports, invalid faces, and unknown components with structured codes."
	)
	var edge_module_source: Dictionary = _graph_source([
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("edge_node", 0.0, 1.75, 0.0)
	], [_edge_record("e0", "core", "edge_node", "steel", "keel_beam")], [], [], {}, "kestrel_corvette")
	var outside_module = PlacementRuleEngineScript.preview_module(edge_module_source, "pulse_laser", "edge_node", "+y", "", shipbuilding, components)
	_check(
		not outside_module.valid and outside_module.blocking_codes().has(PlacementRuleEngineScript.ERR_OUTSIDE_ENVELOPE),
		"Module mount points outside the hull envelope are blocked even when the joint itself is inside."
	)
	var module_budget_config: Dictionary = shipbuilding.duplicate(true)
	module_budget_config["hull_budgets"]["leviathan_destroyer"]["max_module_slots"] = 1
	var budget_module = PlacementRuleEngineScript.preview_module(stacked_module_source, "pulse_laser", "core", "+x", "", module_budget_config, components)
	var orphan_module_source: Dictionary = _graph_source([
		_node_record("core", 0.0, 0.0, 0.0),
		_node_record("orphan", 4.0, 0.0, 0.0)
	], [], [], [], {}, "bastion_frigate")
	var disconnected_module = PlacementRuleEngineScript.preview_module(orphan_module_source, "pulse_laser", "orphan", "+y", "", shipbuilding, components)
	_check(
		not budget_module.valid and budget_module.blocking_codes().has(PlacementRuleEngineScript.ERR_BUDGET_MODULES)
		and not disconnected_module.valid and disconnected_module.blocking_codes().has(PlacementRuleEngineScript.ERR_CONNECTIVITY),
		"Module budgets and core connectivity are enforced by the same preview rule path."
	)
	var module_commit_source: Dictionary = base_source.duplicate(true)
	var module_commit = PlacementRuleEngineScript.commit(module_commit_source, module_candidate, shipbuilding, components)
	var committed_modules: Array = module_commit_source.get("modules", [])
	var committed_module: Dictionary = committed_modules[0] if not committed_modules.is_empty() else {}
	_check(
		module_commit.ok and module_commit.changed_ids.size() == 1
		and str(module_commit.operation.get("type", "")) == "add_module"
		and str(module_commit.operation.get("port", "")) == "core:+y:0"
		and str(committed_module.get("port", "")) == "core:+y:0"
		and int(committed_module.get("port_ordinal", -1)) == 0,
		"Committing a valid module persists its resolved port ID and ordinal in blueprint data."
	)

	# Unified blocking contract: invalid candidates never mutate the document.
	var protected_source: Dictionary = base_source.duplicate(true)
	var protected_before := JSON.stringify(protected_source)
	var blocked_commit = PlacementRuleEngineScript.commit(protected_source, parallel_panel, shipbuilding, components)
	var null_commit = PlacementRuleEngineScript.commit(protected_source, null, shipbuilding, components)
	_check(
		not blocked_commit.ok and blocked_commit.reasons.size() > 0
		and blocked_commit.error_codes().has(PlacementRuleEngineScript.ERR_FACE_PARALLEL)
		and not blocked_commit.message.is_empty()
		and protected_source.get("nodes", []).size() == base_nodes.size()
		and protected_source.get("edges", []).size() == base_edges.size()
		and protected_source.get("panels", []).size() == 0
		and JSON.stringify(protected_source) == protected_before
		and not null_commit.ok and null_commit.error_codes().has(PlacementRuleEngineScript.ERR_INVALID_PART),
		"Invalid or missing candidates return structured blockers and leave the blueprint byte-identical."
	)
	var evaluate_commit_source: Dictionary = girder_source.duplicate(true)
	var evaluate_commit = PlacementRuleEngineScript.evaluate_and_commit(evaluate_commit_source, girder_part, {
		"action": "add_edge",
		"anchor_id": core_id,
		"position": Vector3(1.5, 0.0, 0.0),
		"material_id": "steel"
	}, shipbuilding, components)
	_check(
		evaluate_commit.ok and evaluate_commit.candidate != null and evaluate_commit.candidate.valid
		and evaluate_commit.changed_ids.size() == 2
		and int((evaluate_commit_source.get("nodes", []) as Array).size()) == 2
		and int((evaluate_commit_source.get("edges", []) as Array).size()) == 1,
		"Evaluate-and-commit applies one girder placement as a single operation with node and edge IDs."
	)
	# Compiler and document contract: one compile stage mirrors calculator, geometry, and validation.
	var compile_options := {
		"config": shipbuilding,
		"components": components,
		"combat_config": combat,
		"hulls": hull_map
	}
	var compile_parity_ok := true
	var compile_documents_ok := true
	var compile_geometry_ok := true
	var compile_failures: Array[String] = []
	for raw_hull in hulls:
		var hull: Dictionary = raw_hull
		var hull_id := str(hull.get("id", ""))
		var blueprint: Dictionary = BlueprintSerializerScript.create_default_blueprint(hull_id, hull, components, shipbuilding)
		var compiled: Dictionary = BlueprintCompilerScript.compile(blueprint, compile_options)
		if not bool(compiled.get("ok", false)) or compiled.get("design", null) == null:
			compile_parity_ok = false
			compile_failures.append("%s compile failed: %s" % [hull_id, str(compiled.get("errors", []))])
			continue
		var design: ShipDesign = compiled.get("design")
		var expected_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
		var actual_stats: Dictionary = compiled.get("stats", {})
		if (
			absf(float(actual_stats.get("mass", -1.0)) - float(expected_stats.get("mass", 0.0))) > 0.001
			or absf(float(actual_stats.get("thrust", -1.0)) - float(expected_stats.get("thrust", 0.0))) > 0.001
			or absf(float(actual_stats.get("cost", -1.0)) - float(expected_stats.get("cost", 0.0))) > 0.001
			or absf(float(actual_stats.get("max_speed", -1.0)) - float(expected_stats.get("max_speed", 0.0))) > 0.001
			or absf(float(actual_stats.get("weapon_dps", -1.0)) - float(expected_stats.get("weapon_dps", 0.0))) > 0.001
			or absf(float(actual_stats.get("power_balance", -2.0)) - float(expected_stats.get("power_balance", 0.0))) > 0.001
			or int(actual_stats.get("module_count", -1)) != int(expected_stats.get("module_count", 0))
		):
			compile_parity_ok = false
			compile_failures.append("%s stats mismatch" % hull_id)
		var document: Dictionary = compiled.get("document", {})
		var expected_fingerprint: String = JSON.stringify(document).sha256_text()
		if (
			int(document.get("version", 0)) != BlueprintSerializerScript.CURRENT_VERSION
			or str(compiled.get("fingerprint", "")) != expected_fingerprint
			or (document.get("nodes", []) as Array).size() != design.nodes.size()
			or (document.get("edges", []) as Array).size() != design.edges.size()
			or (document.get("modules", []) as Array).size() != design.modules.size()
		):
			compile_documents_ok = false
		var expected_geometry: Dictionary = StructuralGeometryScript.build_metrics(design, shipbuilding, combat)
		if str(compiled.get("geometry", {})) != str(expected_geometry):
			compile_geometry_ok = false
	_check(compile_parity_ok, "Compiled editor/calculator/combat stats match ShipCalculator for every hull: %s" % str(compile_failures))
	_check(compile_documents_ok, "Every compiled ship exposes a current v4 document, matching fingerprint, and complete design arrays.")
	_check(compile_geometry_ok, "Compiled structural geometry matches the shared StructuralGeometry build for every hull.")

	var malformed_compile: Dictionary = BlueprintCompilerScript.compile({
		"version": 5, "hull_class": "bastion_frigate", "nodes": []
	}, compile_options)
	var malformed_type_compile: Dictionary = BlueprintCompilerScript.compile({
		"version": 4, "hull_class": "bastion_frigate", "nodes": "not-an-array"
	}, compile_options)
	_check(
		not bool(malformed_compile.get("ok", true)) and malformed_compile.get("design", null) == null
		and _issue_codes(malformed_compile.get("issues", [])).has("MALFORMED_DOCUMENT")
		and not bool(malformed_type_compile.get("ok", true)) and malformed_type_compile.get("design", null) == null
		and _issue_codes(malformed_type_compile.get("issues", [])).has("MALFORMED_DOCUMENT"),
		"Compiler rejects unsupported versions and malformed payloads with MALFORMED_DOCUMENT and no partial design."
	)
	var empty_blueprint: Dictionary = BlueprintSerializerScript.create_empty_blueprint("bastion_frigate", shipbuilding)
	var empty_compiled: Dictionary = BlueprintCompilerScript.compile(empty_blueprint, compile_options)
	_check(
		not bool(empty_compiled.get("ok", true)) and empty_compiled.get("design", null) != null
		and not bool(empty_compiled.get("valid", true))
		and not (empty_compiled.get("errors", []) as Array).is_empty()
		and (empty_compiled.get("design") as ShipDesign).nodes.size() == 1,
		"Compiling an empty core-only ship produces a design with blocking validation errors."
	)
	var candidate_source: Dictionary = empty_blueprint.duplicate(true)
	var candidate_node = PlacementRuleEngineScript.evaluate(candidate_source, node_part, {
		"action": "add_node",
		"position": Vector3(1.0, 1.0, 0.0)
	}, shipbuilding, components)
	var candidate_compiled: Dictionary = BlueprintCompilerScript.compile_candidate(candidate_source, candidate_node, compile_options)
	_check(
		candidate_compiled.get("design", null) != null
		and (candidate_compiled.get("design") as ShipDesign).nodes.size() == 2
		and (candidate_source.get("nodes", []) as Array).size() == 1
		and not _issue_codes(candidate_compiled.get("issues", [])).has("MALFORMED_DOCUMENT"),
		"compile_candidate evaluates a cloned blueprint, leaves the source untouched, and retains the candidate change."
	)
	var document_source: Dictionary = BlueprintSerializerScript.create_default_blueprint(
		"bastion_frigate", hull_map.get("bastion_frigate", {}), components, shipbuilding
	)
	var document := BlueprintDocumentScript.from_document_dict(document_source, shipbuilding)
	_check(
		document is BlueprintDocument and document.version == BlueprintSerializerScript.CURRENT_VERSION
		and document.hull_id == "bastion_frigate" and document.hull_class == document.hull_id
		and document.nodes.size() == (document_source.get("nodes", []) as Array).size()
		and document.edges.size() == (document_source.get("edges", []) as Array).size()
		and document.panels.size() == (document_source.get("panels", []) as Array).size()
		and document.modules.size() == (document_source.get("modules", []) as Array).size(),
		"BlueprintDocument wraps the compiled v4 blueprint without losing its stable structural IDs or arrays."
	)
	# Serializer contract: version gates, malformed payload rejection, optional metadata, stable IDs.
	var unsupported_payload := {"version": 5, "hull_class": "bastion_frigate", "nodes": []}
	var unsupported_result: Dictionary = BlueprintSerializerScript.from_dict(unsupported_payload, shipbuilding)
	var unsupported_error := BlueprintSerializerScript.last_load_error
	var malformed_nodes := {"version": 3, "hull_class": "bastion_frigate", "nodes": "bad"}
	var malformed_validation: Dictionary = BlueprintSerializerScript.validate_payload(malformed_nodes, shipbuilding)
	var duplicate_nodes := {
		"version": 3, "hull_class": "bastion_frigate",
		"nodes": [_node_record("core", 0.0, 0.0, 0.0), _node_record("core", 1.0, 0.0, 0.0)],
		"edges": [], "panels": [], "modules": [], "fatigue": {}
	}
	var duplicate_validation: Dictionary = BlueprintSerializerScript.validate_payload(duplicate_nodes, shipbuilding)
	var dangling_edge := {
		"version": 3, "hull_class": "bastion_frigate",
		"nodes": [_node_record("core", 0.0, 0.0, 0.0)],
		"edges": [_edge_record("e0", "core", "missing")], "panels": [], "modules": [], "fatigue": {}
	}
	var dangling_validation: Dictionary = BlueprintSerializerScript.validate_payload(dangling_edge, shipbuilding)
	var bad_face_payload := {
		"version": 3, "hull_class": "bastion_frigate",
		"nodes": [_node_record("core", 0.0, 0.0, 0.0), _node_record("n1", 1.0, 0.0, 0.0)],
		"edges": [_edge_record("e0", "core", "n1")],
		"panels": [_panel_record("p0", "e0", "diagonal")], "modules": [], "fatigue": {}
	}
	var bad_face_validation: Dictionary = BlueprintSerializerScript.validate_payload(bad_face_payload, shipbuilding)
	var malformed_load: Dictionary = BlueprintSerializerScript.from_dict(dangling_edge, shipbuilding)
	var malformed_load_error := BlueprintSerializerScript.last_load_error
	_check(
		unsupported_result.is_empty() and unsupported_error.contains("Unsupported blueprint version 5")
		and not bool(malformed_validation.get("valid", true)) and _string_list_contains(malformed_validation.get("errors", []), "'nodes' must be an array")
		and not bool(duplicate_validation.get("valid", true)) and _string_list_contains(duplicate_validation.get("errors", []), "duplicate node ID 'core'")
		and not bool(dangling_validation.get("valid", true)) and _string_list_contains(dangling_validation.get("errors", []), "references a missing node")
		and not bool(bad_face_validation.get("valid", true)) and _string_list_contains(bad_face_validation.get("errors", []), "invalid face")
		and malformed_load.is_empty() and not malformed_load_error.is_empty(),
		"Serializer rejects unsupported versions and malformed graphs with visible, specific load errors."
	)
	var metadata_payload := {
		"version": 3,
		"hull_class": "bastion_frigate",
		"grid_unit": 0.5,
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0], "orientation": "+y"},
			{"id": "n001", "pos": [1.0, 0.0, 0.0], "orientation": [0.0, 0.0, 1.0]}
		],
		"edges": [{
			"id": "e000", "a": "core", "b": "n001", "material": "steel", "girder_type": "i_beam",
			"section_rating": 60.0, "orientation": "+z"
		}],
		"panels": [{
			"id": "p000", "edge": "e000", "face": "+z", "material": "steel", "thickness": 0.1, "port": "panel-mount"
		}],
		"modules": [{
			"id": "m000", "node": "core", "type": "pulse_laser", "normal": [0.0, 1.0, 0.0],
			"port": "core:+y:0", "port_ordinal": 0, "orientation": "+z"
		}],
		"fatigue": {"e000": 0.125}
	}
	var metadata_round_trip: Dictionary = BlueprintSerializerScript.from_dict(metadata_payload, shipbuilding)
	var metadata_design := ShipDesignScript.from_dict(metadata_round_trip, shipbuilding)
	var metadata_document := BlueprintDocumentScript.from_document_dict(metadata_round_trip, shipbuilding)
	var node_orientation_ok := false
	var edge_orientation_ok := false
	var panel_metadata_ok := false
	var module_metadata_ok := false
	for raw_node in metadata_round_trip.get("nodes", []):
		var node: Dictionary = raw_node
		if str(node.get("id", "")) == "core" and str(node.get("orientation", "")) == "+y":
			node_orientation_ok = true
		if str(node.get("id", "")) == "n001" and node.get("orientation", []) is Array and (node.get("orientation") as Array).size() == 3:
			node_orientation_ok = node_orientation_ok and absf(float(node["orientation"][2]) - 1.0) < 0.001
	for raw_edge in metadata_round_trip.get("edges", []):
		var edge: Dictionary = raw_edge
		edge_orientation_ok = str(edge.get("id", "")) == "e000" and str(edge.get("orientation", "")) == "+z"
	for raw_panel in metadata_round_trip.get("panels", []):
		var panel: Dictionary = raw_panel
		panel_metadata_ok = str(panel.get("id", "")) == "p000" and str(panel.get("port", "")) == "panel-mount"
	for raw_module in metadata_round_trip.get("modules", []):
		var module: Dictionary = raw_module
		module_metadata_ok = (
			str(module.get("id", "")) == "m000" and str(module.get("port", "")) == "core:+y:0"
			and int(module.get("port_ordinal", -1)) == 0 and str(module.get("orientation", "")) == "+z"
		)
	var metadata_json: String = BlueprintSerializerScript.stringify(metadata_round_trip, false, shipbuilding)
	var metadata_second: Dictionary = BlueprintSerializerScript.from_dict(JSON.parse_string(metadata_json), shipbuilding)
	_check(
		(metadata_round_trip.get("nodes", []) as Array).size() == 2 and (metadata_round_trip.get("edges", []) as Array).size() == 1
		and (metadata_round_trip.get("panels", []) as Array).size() == 1 and (metadata_round_trip.get("modules", []) as Array).size() == 1
		and node_orientation_ok and edge_orientation_ok and panel_metadata_ok and module_metadata_ok
		and metadata_design.nodes[0].get("id", "") == "core" and metadata_design.nodes[1].get("id", "") == "n001"
		and metadata_design.edges[0].get("id", "") == "e000" and metadata_design.panels[0].get("id", "") == "p000"
		and metadata_design.modules[0].get("id", "") == "m000"
		and metadata_document.modules[0].get("port", "") == "core:+y:0"
		and BlueprintSerializerScript.stringify(metadata_second, false, shipbuilding) == metadata_json,
		"Version 3 round trips optional orientation, panel port, and module port metadata with stable IDs."
	)
	var storage_wrapper := {
		"design_id": "stable_design_id",
		"name": "Stable Wrapper Name",
		"blueprint": metadata_round_trip
	}
	var storage_round_trip: Dictionary = BlueprintSerializerScript.from_storage_dict(storage_wrapper, shipbuilding)
	_check(
		str(storage_round_trip.get("design_id", "")) == "stable_design_id"
		and str(storage_round_trip.get("name", "")) == "Stable Wrapper Name"
		and str(storage_round_trip.get("hull_id", "")) == "bastion_frigate"
		and (storage_round_trip.get("nodes", []) as Array)[0].get("id", "") == "core",
		"Storage wrappers preserve design identity and stable blueprint node IDs."
	)
	# Transactional command stack contract.
	var stack = BlueprintCommandStackScript.new()
	stack.reset("fingerprint-a")
	var stack_dirty_initial: bool = stack.is_dirty("fingerprint-a")
	var stack_dirty_changed: bool = stack.is_dirty("fingerprint-b")
	stack.record({"version": 3, "nodes": []}, {"version": 3, "nodes": [{"id": "n001"}]}, "Place joint")
	stack.record({"version": 3, "nodes": [{"id": "n001"}]}, {"version": 3, "nodes": [{"id": "n001"}, {"id": "n002"}]}, "Place second joint")
	var undo_second: Dictionary = stack.undo()
	var undo_second_depth_ok: bool = stack.undo_depth() == 1 and stack.redo_depth() == 1 and stack.revision == 3
	var redo_second: Dictionary = stack.redo()
	var redo_second_depth_ok: bool = stack.undo_depth() == 2 and stack.redo_depth() == 0 and stack.revision == 4
	stack.undo()
	stack.record({"version": 3, "nodes": [{"id": "n001"}]}, {"version": 3, "nodes": [{"id": "n001"}, {"id": "n003"}]}, "Place alternate joint")
	var redo_cleared_ok: bool = not stack.can_redo() and stack.redo_depth() == 0 and stack.undo_depth() == 2 and stack.revision == 6
	stack.mark_saved("fingerprint-c")
	var saved_dirty_same: bool = stack.is_dirty("fingerprint-c")
	var saved_dirty_changed: bool = stack.is_dirty("fingerprint-d")
	_check(
		not stack_dirty_initial and stack_dirty_changed
		and str(undo_second.get("label", "")) == "Place second joint"
		and ((undo_second.get("snapshot", {}) as Dictionary).get("nodes", []) as Array).size() == 1
		and undo_second_depth_ok and str(redo_second.get("label", "")) == "Place second joint"
		and ((redo_second.get("snapshot", {}) as Dictionary).get("nodes", []) as Array).size() == 2
		and redo_second_depth_ok and redo_cleared_ok
		and not saved_dirty_same and saved_dirty_changed,
		"BlueprintCommandStack provides revisioned undo/redo, clears redo on new edits, and tracks dirty state against saved fingerprints."
	)
	var limit_stack = BlueprintCommandStackScript.new()
	limit_stack.reset("limit")
	for index in range(105):
		limit_stack.record({"index": index}, {"index": index + 1}, "Edit %d" % index)
	_check(
		limit_stack.undo_depth() == 100 and limit_stack.revision == 105,
		"BlueprintCommandStack bounds history while continuing to advance document revision."
	)

func _run_exposure_and_stock_checks(hulls: Array, components: Dictionary, shipbuilding: Dictionary) -> void:
	var hull_map: Dictionary = {}
	for raw_hull in hulls:
		var hull: Dictionary = raw_hull
		hull_map[str(hull.get("id", ""))] = hull
	var templates: Dictionary = HullTemplateGeneratorScript.load_templates(shipbuilding)
	var compile_options := {
		"config": shipbuilding,
		"components": components,
		"hulls": hull_map
	}
	var hull_ids: Array[String] = ["kestrel_corvette", "bastion_frigate", "leviathan_destroyer"]
	var expected_slots := {
		"kestrel_corvette": 8,
		"bastion_frigate": 14,
		"leviathan_destroyer": 22
	}
	var generated: Dictionary = {}
	var budget_nodes: Array[int] = []
	var budget_edges: Array[int] = []
	var generated_masses: Array[float] = []
	var generated_costs: Array[float] = []

	for hull_id in hull_ids:
		var blueprint: Dictionary = _stock_blueprint_for(hull_id, components, templates)
		_check(not blueprint.is_empty(), "%s generates from its template stock loadout." % hull_id)
		if blueprint.is_empty():
			continue
		generated[hull_id] = blueprint
		var result: Dictionary = BlueprintCompilerScript.compile(blueprint, compile_options)
		var blocking_codes := _blocking_issue_codes(result.get("issues", []))
		var stats: Dictionary = result.get("stats", {})
		var budget: Dictionary = shipbuilding.get("hull_budgets", {}).get(hull_id, {})
		var expected_slot_count := int(expected_slots[hull_id])
		var node_count := (blueprint.get("nodes", []) as Array).size()
		var edge_count := (blueprint.get("edges", []) as Array).size()
		var module_count := (blueprint.get("modules", []) as Array).size()
		var max_nodes := int(budget.get("max_nodes", -1))
		var max_edges := int(budget.get("max_edges", -1))
		var max_slots := int(budget.get("max_module_slots", -1))

		_check(
			bool(result.get("ok", false)) and blocking_codes.is_empty(),
			"%s volumetric stock blueprint validates without blocking errors." % hull_id
		)
		_check(
			max_nodes == node_count and max_edges == edge_count,
			"%s budgets raise max_nodes/max_edges only to fit the generated graph." % hull_id
		)
		_check(
			max_slots == expected_slot_count and module_count == expected_slot_count
			and _slot_total(hull_map.get(hull_id, {})) == expected_slot_count,
			"%s preserves %d module slots and fills them." % [hull_id, expected_slot_count]
		)
		_check(
			float(stats.get("mass", INF)) <= float(budget.get("max_mass", 0.0))
			and float(stats.get("cost", INF)) <= float(budget.get("max_cost", 0.0)),
			"%s generated mass and cost stay within their unchanged caps." % hull_id
		)
		_check(
			float(stats.get("delta_v", 0.0)) > 0.0
			and bool((result.get("connectivity", {}) as Dictionary).get("connected", false)),
			"%s generated stock graph is connected with positive delta-v." % hull_id
		)
		budget_nodes.append(max_nodes)
		budget_edges.append(max_edges)
		generated_masses.append(float(stats.get("mass", 0.0)))
		generated_costs.append(float(stats.get("cost", 0.0)))

	_check(
		budget_nodes.size() == 3
		and budget_nodes[0] < budget_nodes[1] and budget_nodes[1] < budget_nodes[2]
		and budget_edges[0] < budget_edges[1] and budget_edges[1] < budget_edges[2]
		and generated_masses[0] < generated_masses[1] and generated_masses[1] < generated_masses[2]
		and generated_costs[0] < generated_costs[1] and generated_costs[1] < generated_costs[2],
		"Raising budgets preserves Kestrel < Bastion < Leviathan class ordering."
	)
	var expected_role_words := ["picket", "line", "heavy"]
	var role_order_ok := hull_ids.size() == 3
	for index in range(hull_ids.size()):
		var role_hull: Dictionary = hull_map.get(hull_ids[index], {})
		var role_text := str(role_hull.get("role", "")).to_lower()
		role_order_ok = role_order_ok and not role_text.is_empty() and role_text.contains(str(expected_role_words[index]))
	_check(role_order_ok, "Stock hull classes keep picket, line, and heavy role ordering from Kestrel to Leviathan.")

	# Volumetric stock hull contract: beam, closed cross-sections, shell coverage,
	# internal rails, seam continuity, module separation, and outward normals.
	for hull_id in hull_ids:
		var shape_blueprint: Dictionary = generated.get(hull_id, {})
		var shape_template: Dictionary = templates.get(hull_id, {})
		var shape_hull: Dictionary = hull_map.get(hull_id, {})
		var station_positions: Array = shape_template.get("station_positions", [])
		var station_count := station_positions.size()
		var expected_shell_panels := 4 * (station_count - 1) + 2
		var max_beam := 0.0
		for raw_node in shape_blueprint.get("nodes", []):
			if raw_node is Dictionary:
				var node_pos: Array = (raw_node as Dictionary).get("pos", [])
				if node_pos.size() >= 3:
					max_beam = maxf(max_beam, absf(float(node_pos[2])) * 2.0)
		var declared_width := float((shape_hull.get("dimensions", {}) as Dictionary).get("width", 0.0))
		var template_beam := float(shape_template.get("shell_half_width", 0.0)) * 2.0
		_check(
			max_beam > 0.0 and template_beam > 0.0
			and absf(max_beam - template_beam) <= 0.02
			and max_beam <= declared_width + 0.001,
			"%s stock hull has a nonzero beam matching its template within the declared hull width." % hull_id
		)
		var shape_validation: Dictionary = HullTemplateGeneratorScript.validate_blueprint_geometry(
			shape_blueprint, shape_template, components, shipbuilding
		)
		var shape_shell: Dictionary = shape_validation.get("shell", {})
		var shape_modules: Dictionary = shape_validation.get("modules", {})
		var shape_compiled: Dictionary = BlueprintCompilerScript.compile(shape_blueprint, compile_options)
		var shape_metrics: Dictionary = (shape_compiled.get("geometry", {}) as Dictionary).get("panel_metrics", {})
		var hull_center_x := (float(station_positions[0]) + float(station_positions[station_count - 1])) * 0.5
		var combat_hull_center: Vector3 = PanelSystemScript.graph_to_combat_vector(Vector3(hull_center_x, 0.0, 0.0))
		var normals_outward := not shape_metrics.is_empty()
		for raw_panel in shape_blueprint.get("panels", []):
			if not (raw_panel is Dictionary) or not bool((raw_panel as Dictionary).get("shell", false)):
				continue
			var panel_metric: Dictionary = shape_metrics.get(str((raw_panel as Dictionary).get("id", "")), {})
			var panel_normal: Vector3 = panel_metric.get("normal", Vector3.ZERO)
			var panel_center: Vector3 = panel_metric.get("center", Vector3.ZERO)
			if panel_metric.is_empty() or panel_normal.length_squared() <= 0.000001 or panel_normal.dot(panel_center - combat_hull_center) <= 0.0:
				normals_outward = false
		_check(
			station_count >= 3
			and int(shape_shell.get("closed_sections", 0)) == station_count
			and int(shape_shell.get("shell_panels", 0)) == expected_shell_panels
			and int(shape_shell.get("covered_intervals", 0)) == expected_shell_panels
			and int(shape_shell.get("internal_rails", 0)) >= maxi(station_count - 1, 2)
			and int(shape_shell.get("rack_rails", 0)) >= 2
			and (shape_shell.get("errors", []) as Array).is_empty()
			and bool(shape_modules.get("valid", false))
			and (shape_modules.get("errors", []) as Array).is_empty()
			and normals_outward,
			"%s stock hull has %d closed cross-sections, full shell coverage, internal rails, no seams, no module overlap, and outward normals." % [hull_id, station_count]
		)

	# Stock placement exposure contract across all three hull classes.
	var exposure_by_category := {
		"engine": "through_hull",
		"weapon": "through_hull",
		"shield": "through_hull",
		"armor": "armor",
		"reactor": "internal",
		"fuel_tank": "internal",
		"crew": "internal",
		"bridge": "internal",
		"hardpoint": "internal",
		"conduit": "internal"
	}
	var exposure_by_component := {
		"targeting_uplink": "external",
		"sensor_array": "external",
		"radiator_array": "external",
		"damage_control": "internal",
		"capacitor_bank": "internal",
		"vector_thrusters": "through_hull"
	}
	var stock_armor_seen := false
	for hull_id in hull_ids:
		var resolved_stock: Array[Dictionary] = ModuleMountSystemScript.resolve_modules(
			generated.get(hull_id, {}), components, shipbuilding
		)
		var exposure_ok := not resolved_stock.is_empty()
		var seen_exposure_kinds := {}
		for raw_entry in resolved_stock:
			var entry: Dictionary = raw_entry
			var component_id := str(entry.get("type", ""))
			var category := str(entry.get("category", ""))
			var expected_exposure := ""
			if exposure_by_component.has(component_id):
				expected_exposure = str(exposure_by_component[component_id])
			elif exposure_by_category.has(category):
				expected_exposure = str(exposure_by_category[category])
			if expected_exposure.is_empty() \
					or str(entry.get("exposure", "")) != expected_exposure \
					or not bool(entry.get("host_valid", false)) \
					or not bool(entry.get("port_valid", false)):
				exposure_ok = false
			seen_exposure_kinds[component_id] = true
			seen_exposure_kinds["category:" + category] = true
			if category == "armor" and str(entry.get("exposure", "")) == "armor":
				stock_armor_seen = true
		for required_kind in ["category:engine", "category:weapon", "category:shield", "category:reactor", "category:fuel_tank"]:
			if not seen_exposure_kinds.has(str(required_kind)):
				exposure_ok = false
		if not seen_exposure_kinds.has("targeting_uplink") and not seen_exposure_kinds.has("sensor_array"):
			exposure_ok = false
		_check(
			exposure_ok,
			"%s stock modules place engines, weapons, and shields on through-hull sites, sensors on exterior sites, and internal/armor systems on interior/under-skin sites." % hull_id
		)
	_check(
		stock_armor_seen,
		"Stock armor modules across the fleet resolve to concealed under-skin exposure sites."
	)

	var kestrel_blueprint: Dictionary = generated.get("kestrel_corvette", {})
	var leviathan_blueprint: Dictionary = generated.get("leviathan_destroyer", {})

	# Legacy compatibility: untagged designs keep violations as non-blocking warnings.
	var legacy_default: Dictionary = BlueprintSerializerScript.create_default_blueprint(
		"kestrel_corvette", hull_map.get("kestrel_corvette", {}), components, shipbuilding
	)
	var legacy_default_result: Dictionary = BlueprintCompilerScript.compile(legacy_default, compile_options)
	var legacy_default_warnings: Array = legacy_default_result.get("warnings", [])
	_check(
		bool(legacy_default_result.get("ok", false))
		and (legacy_default_result.get("errors", []) as Array).is_empty()
		and _string_list_contains(legacy_default_warnings, "requires an internal exposure site")
		and _string_list_contains(legacy_default_warnings, "requires an aligned through-hull surface site")
		and _string_list_contains(legacy_default_warnings, "requires an exterior surface site")
		and _string_list_contains(legacy_default_warnings, "requires an armor under-skin site"),
		"Legacy untagged default blueprint stays load-compatible and reports exposure warnings only."
	)
	var legacy_generated: Dictionary = kestrel_blueprint.duplicate(true)
	legacy_generated.erase("volumetric")
	legacy_generated.erase("hull_template")
	var legacy_generated_mutated := _mutate_panel(legacy_generated, "p005", {"shell": false})
	var legacy_generated_result: Dictionary = BlueprintCompilerScript.compile(legacy_generated, compile_options)
	_check(
		legacy_generated_mutated
		and bool(legacy_generated_result.get("ok", false))
		and (legacy_generated_result.get("errors", []) as Array).is_empty()
		and _string_list_contains(legacy_generated_result.get("warnings", []), "shell-tagged")
		and _string_list_contains(legacy_generated_result.get("warnings", []), "not enclosed by shell coverage"),
		"Legacy designs without volumetric markers downgrade enclosure violations to warnings."
	)

	# Internal: complete enclosure, interior exposure surface, and no shell intersections.
	var missing_shell: Dictionary = kestrel_blueprint.duplicate(true)
	var missing_shell_mutated := _mutate_panel(missing_shell, "p005", {"shell": false})
	var missing_shell_codes := _compile_blocking_codes(missing_shell, compile_options)
	_check(
		missing_shell_mutated
		and missing_shell_codes.has("INCOMPLETE_ENCLOSURE")
		and missing_shell_codes.has("INVALID_EXPOSURE_SITE"),
		"Volumetric designs block modules when shell enclosure is incomplete."
	)
	var internal_missing: Dictionary = kestrel_blueprint.duplicate(true)
	var internal_missing_mutated := _mutate_node_site(internal_missing, "internal_site_02", {"exposure": "external"})
	_check(
		internal_missing_mutated
		and _compile_blocking_codes(internal_missing, compile_options).has("MISSING_EXPOSURE_SITE"),
		"Internal modules require an internal exposure site."
	)
	var internal_mismatch: Dictionary = kestrel_blueprint.duplicate(true)
	var internal_mismatch_mutated := _mutate_node_site(internal_mismatch, "internal_site_02", {"surface": "top"})
	_check(
		internal_mismatch_mutated
		and _compile_blocking_codes(internal_mismatch, compile_options).has("EXPOSURE_MISMATCH"),
		"Internal modules reject exterior-facing exposure surfaces."
	)
	var internal_intersection: Dictionary = kestrel_blueprint.duplicate(true)
	var internal_intersection_mutated := _shift_node_site(internal_intersection, "internal_site_02", Vector3(0.0, 0.6, 0.0))
	_check(
		internal_intersection_mutated
		and _compile_blocking_codes(internal_intersection, compile_options).has("SHELL_INTERSECTION"),
		"Internal modules cannot intersect shell panels."
	)

	# Through-hull: aligned shell surface site, substantial enclosure, permitted protrusion.
	var through_missing: Dictionary = kestrel_blueprint.duplicate(true)
	var through_missing_mutated := _mutate_panel_site(through_missing, "through_hull_site_03", {"exposure": ""})
	_check(
		through_missing_mutated
		and _compile_blocking_codes(through_missing, compile_options).has("MISSING_EXPOSURE_SITE"),
		"Through-hull modules require a through-hull exposure site."
	)
	var through_protrusion: Dictionary = kestrel_blueprint.duplicate(true)
	var through_protrusion_mutated := _mutate_panel_site(through_protrusion, "through_hull_site_03", {"protrusion_fraction": 0.8})
	var through_protrusion_codes := _compile_blocking_codes(through_protrusion, compile_options)
	_check(
		through_protrusion_mutated
		and through_protrusion_codes.has("THROUGH_HULL_PROTRUSION")
		and through_protrusion_codes.has("THROUGH_HULL_NOT_ENCLOSED"),
		"Through-hull modules remain substantially enclosed within permitted protrusion."
	)
	var through_alignment: Dictionary = kestrel_blueprint.duplicate(true)
	var through_alignment_mutated := _mutate_panel_site(through_alignment, "through_hull_site_03", {"normal": [1.0, 0.0, 0.0]})
	_check(
		through_alignment_mutated
		and _compile_blocking_codes(through_alignment, compile_options).has("THROUGH_HULL_ALIGNMENT"),
		"Through-hull modules must align with their shell surface normal."
	)
	var through_surface: Dictionary = kestrel_blueprint.duplicate(true)
	var through_surface_mutated := _mutate_panel_site(through_surface, "through_hull_site_03", {"surface": "bottom"})
	_check(
		through_surface_mutated
		and _compile_blocking_codes(through_surface, compile_options).has("INVALID_EXPOSURE_SITE"),
		"Through-hull sites must sit on the matching shell surface."
	)

	# External: shell exterior sites, alignment, and radiator deployment outside the shell.
	var external_missing: Dictionary = kestrel_blueprint.duplicate(true)
	var external_missing_mutated := _mutate_panel_site(external_missing, "external_site_06", {"exposure": "internal"})
	_check(
		external_missing_mutated
		and _compile_blocking_codes(external_missing, compile_options).has("MISSING_EXPOSURE_SITE"),
		"External modules require an exterior exposure site."
	)
	var external_alignment: Dictionary = kestrel_blueprint.duplicate(true)
	var external_alignment_mutated := _mutate_panel_site(external_alignment, "external_site_06", {"normal": [1.0, 0.0, 0.0]})
	var external_alignment_codes := _compile_blocking_codes(external_alignment, compile_options)
	_check(
		external_alignment_mutated
		and external_alignment_codes.has("EXTERNAL_ALIGNMENT")
		and external_alignment_codes.has("EXTERNAL_INSIDE_SHELL"),
		"External modules must align with and sit outside the shell surface."
	)
	var external_host: Dictionary = kestrel_blueprint.duplicate(true)
	var external_host_mutated := _mutate_panel(external_host, "p009", {"shell": false})
	_check(
		external_host_mutated
		and _compile_blocking_codes(external_host, compile_options).has("INVALID_EXPOSURE_SITE"),
		"External modules require a shell-tagged panel site."
	)
	var kestrel_template: Dictionary = templates.get("kestrel_corvette", {})
	var radiator_loadout: Array = (kestrel_template.get("stock_loadout", []) as Array).duplicate(true)
	var radiator_index := radiator_loadout.find("targeting_uplink")
	_check(radiator_index >= 0, "Kestrel stock loadout provides a targeting uplink fixture for radiator validation.")
	if radiator_index >= 0:
		radiator_loadout[radiator_index] = "radiator_array"
	var radiator_blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint(
		"kestrel_corvette", components, {"loadout": radiator_loadout}
	)
	var radiator_result: Dictionary = BlueprintCompilerScript.compile(radiator_blueprint, compile_options)
	_check(
		not radiator_blueprint.is_empty() and bool(radiator_result.get("ok", false)),
		"Radiator array generates cleanly on an exterior shell site."
	)
	var radiator_site_id := ""
	for raw_module in radiator_blueprint.get("modules", []):
		if raw_module is Dictionary and str((raw_module as Dictionary).get("type", "")) == "radiator_array":
			radiator_site_id = str((raw_module as Dictionary).get("host_port", ""))
			break
	var radiator_inside: Dictionary = radiator_blueprint.duplicate(true)
	var radiator_inside_mutated := _shift_panel_site(radiator_inside, radiator_site_id, Vector3(0.0, -0.25, 0.0))
	_check(
		not radiator_site_id.is_empty()
		and radiator_inside_mutated
		and _compile_blocking_codes(radiator_inside, compile_options).has("EXTERNAL_DEPLOYMENT"),
		"Radiators must deploy outside the shell."
	)
	var radiator_resolved: Array[Dictionary] = ModuleMountSystemScript.resolve_modules(
		radiator_blueprint, components, shipbuilding
	)
	var radiator_entry: Dictionary = {}
	for raw_entry in radiator_resolved:
		if raw_entry is Dictionary and str((raw_entry as Dictionary).get("type", "")) == "radiator_array":
			radiator_entry = raw_entry
			break
	_check(
		not radiator_entry.is_empty()
		and str(radiator_entry.get("exposure", "")) == "external"
		and str(radiator_entry.get("host_type", "")) == "panel"
		and bool(radiator_entry.get("host_valid", false))
		and bool(radiator_entry.get("port_valid", false))
		and (radiator_entry.get("center", Vector3.ZERO) as Vector3).y > float(kestrel_template.get("shell_half_height", 0.0)),
		"Radiator placement resolves to an exterior shell site deployed above the hull skin."
	)

	# Armor: concealed structural inserts under the skin.
	var armor_missing: Dictionary = leviathan_blueprint.duplicate(true)
	var armor_missing_mutated := _mutate_node_site(armor_missing, "armor_site_20", {"exposure": "internal"})
	_check(
		armor_missing_mutated
		and _compile_blocking_codes(armor_missing, compile_options).has("MISSING_EXPOSURE_SITE"),
		"Armor modules require an armor exposure site."
	)
	var armor_surface: Dictionary = leviathan_blueprint.duplicate(true)
	var armor_surface_mutated := _mutate_node_site(armor_surface, "armor_site_20", {"surface": "top"})
	_check(
		armor_surface_mutated
		and _compile_blocking_codes(armor_surface, compile_options).has("ARMOR_NOT_CONCEALED"),
		"Armor modules must remain concealed under the skin."
	)
	var armor_deep: Dictionary = leviathan_blueprint.duplicate(true)
	var armor_deep_mutated := _shift_node_site(armor_deep, "armor_site_20", Vector3(0.0, -0.81, 0.0))
	_check(
		armor_deep_mutated
		and _compile_blocking_codes(armor_deep, compile_options).has("ARMOR_NOT_CONCEALED"),
		"Armor deep inside the hull is reported as not concealed under the skin."
	)

	# Deterministic stock regeneration and wrapper metadata preservation.
	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_entries: Array = []
	var stock_schema_ok := typeof(stock_doc) == TYPE_DICTIONARY
	if stock_schema_ok:
		var stock_payload: Dictionary = stock_doc
		stock_schema_ok = float(stock_payload.get("schema_version", 0.0)) == 3.0 and stock_payload.get("designs", []) is Array
		if stock_schema_ok:
			stock_entries = stock_payload.get("designs", [])
	_check(stock_schema_ok, "designs_stock.json preserves its schema wrapper structure.")

	var expected_stock := {
		"stock_kestrel_corvette": {
			"hull_class": "kestrel_corvette",
			"name": "Kestrel Skirmisher",
			"tags": ["stock", "picket", "fast"],
			"notes": "Read-only stock design built from the standard Kestrel-class Corvette frame."
		},
		"stock_bastion_frigate": {
			"hull_class": "bastion_frigate",
			"name": "Bastion Line Cruiser",
			"tags": ["stock", "line", "balanced"],
			"notes": "Read-only stock design built from the standard Bastion-class Frigate frame."
		},
		"stock_leviathan_destroyer": {
			"hull_class": "leviathan_destroyer",
			"name": "Leviathan Dreadnought",
			"tags": ["stock", "capital", "heavy"],
			"notes": "Read-only stock design built from the standard Leviathan-class Destroyer frame."
		}
	}
	for record_id in expected_stock.keys():
		var expected: Dictionary = expected_stock[record_id]
		var record: Dictionary = {}
		for raw_entry in stock_entries:
			if raw_entry is Dictionary and str((raw_entry as Dictionary).get("id", "")) == str(record_id):
				record = raw_entry
				break
		_check(not record.is_empty(), "%s remains in designs_stock.json." % str(record_id))
		if record.is_empty():
			continue
		var hull_id := str(expected.get("hull_class", ""))
		_check(
			str(record.get("id", "")) == str(record_id)
			and str(record.get("hull_class", "")) == hull_id
			and bool(record.get("is_stock", false))
			and str(record.get("name", "")) == str(expected.get("name", ""))
			and str(record.get("created_at", "")) == "2026-01-01T00:00:00Z"
			and str(record.get("updated_at", "")) == "2026-01-01T00:00:00Z"
			and str(record.get("notes", "")) == str(expected.get("notes", ""))
			and JSON.stringify(record.get("tags", []), "") == JSON.stringify(expected.get("tags", []), "")
			and record.has("favorite") and bool(record.get("favorite", true)) == false,
			"%s wrapper metadata is preserved." % str(record_id)
		)
		var raw_blueprint = record.get("blueprint", {})
		var committed_blueprint: Dictionary = raw_blueprint if raw_blueprint is Dictionary else {}
		var regenerated: Dictionary = generated.get(hull_id, {})
		_check(
			not committed_blueprint.is_empty()
			and not regenerated.is_empty()
			and _canonical_blueprint_json(committed_blueprint, shipbuilding) == _canonical_blueprint_json(regenerated, shipbuilding),
			"%s committed graph matches deterministic regeneration from its template stock loadout." % str(record_id)
		)
		var committed_result: Dictionary = BlueprintCompilerScript.compile(committed_blueprint, compile_options)
		_check(
			bool(committed_result.get("ok", false))
			and float((committed_result.get("stats", {}) as Dictionary).get("delta_v", 0.0)) > 0.0,
			"%s committed stock blueprint validates with positive delta-v." % str(record_id)
		)

func _run_resource_network_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var grid_unit := float(shipbuilding.get("grid_unit", 0.0))
	var all_parts: Array[PartDefinition] = PartCatalogScript.all_parts(shipbuilding, components, true)
	var node_definition: PartDefinition = PartCatalogScript.make_node_definition(shipbuilding)
	var required_port_types := [
		"structural", "power_out", "power_in", "fuel_out", "fuel_in",
		"weapon_mount", "sensor_mount"
	]
	var declared_port_types: Array = shipbuilding.get("port_types", [])
	var port_type_contract_ok := grid_unit > 0.0 and absf(grid_unit - 0.5) < 0.0001
	for port_type in required_port_types:
		port_type_contract_ok = port_type_contract_ok and declared_port_types.has(port_type)
	var footprint_ok := grid_unit > 0.0
	var ports_use_declared_types := true
	for definition in all_parts:
		if definition.dimensions.x <= 0.0 or definition.dimensions.y <= 0.0 or definition.dimensions.z <= 0.0:
			footprint_ok = false
		if not definition.footprint.is_equal_approx(definition.dimensions):
			footprint_ok = false
		if grid_unit > 0.0:
			var expected_cells := Vector3i(
				maxi(1, ceili(definition.dimensions.x / grid_unit)),
				maxi(1, ceili(definition.dimensions.y / grid_unit)),
				maxi(1, ceili(definition.dimensions.z / grid_unit))
			)
			if definition.footprint_cells != expected_cells:
				footprint_ok = false
		for raw_port in definition.ports:
			if raw_port is Dictionary and not declared_port_types.has(str((raw_port as Dictionary).get("type", ""))):
				ports_use_declared_types = false
	if node_definition.dimensions.x <= 0.0 or node_definition.dimensions.y <= 0.0 or node_definition.dimensions.z <= 0.0:
		footprint_ok = false
	if grid_unit > 0.0:
		var expected_node_cells := Vector3i(
			maxi(1, ceili(node_definition.dimensions.x / grid_unit)),
			maxi(1, ceili(node_definition.dimensions.y / grid_unit)),
			maxi(1, ceili(node_definition.dimensions.z / grid_unit))
		)
		footprint_ok = footprint_ok and node_definition.footprint_cells == expected_node_cells
	for raw_port in node_definition.ports:
		if raw_port is Dictionary and not declared_port_types.has(str((raw_port as Dictionary).get("type", ""))):
			ports_use_declared_types = false
	_check(
		footprint_ok,
		"Every authored part carries positive meter dimensions; footprint cells equal ceil(dimensions / grid_unit)."
	)
	var small_reactor: PartDefinition = PartCatalogScript.get_part("module:fission_core", shipbuilding, components)
	var large_reactor: PartDefinition = PartCatalogScript.get_part("module:antimatter_core", shipbuilding, components)
	var point_defense: PartDefinition = PartCatalogScript.get_part("module:point_defense", shipbuilding, components)
	var rail_cannon: PartDefinition = PartCatalogScript.get_part("module:rail_cannon", shipbuilding, components)
	var proportions_ok := (
		small_reactor != null and large_reactor != null
		and large_reactor.dimensions.x > small_reactor.dimensions.x
		and large_reactor.dimensions.y > small_reactor.dimensions.y
		and large_reactor.dimensions.z > small_reactor.dimensions.z
		and point_defense != null and rail_cannon != null
		and rail_cannon.dimensions.x > point_defense.dimensions.x
		and rail_cannon.dimensions.y > point_defense.dimensions.y
		and rail_cannon.dimensions.z > point_defense.dimensions.z
	)
	_check(
		proportions_ok,
		"Large reactors and main guns are physically larger than small reactors and point-defense guns in meter dimensions."
	)
	var compatibility: Dictionary = shipbuilding.get("port_compatibility", {})
	var compatibility_ok := (
		port_type_contract_ok and ports_use_declared_types
		and (compatibility.get("structural", []) as Array).has("structural")
		and (compatibility.get("power_out", []) as Array).has("power_in")
		and (compatibility.get("power_in", []) as Array).has("power_out")
		and (compatibility.get("fuel_out", []) as Array).has("fuel_in")
		and (compatibility.get("fuel_in", []) as Array).has("fuel_out")
		and (compatibility.get("weapon_mount", []) as Array).has("weapon_mount")
		and (compatibility.get("sensor_mount", []) as Array).has("sensor_mount")
	)
	_check(
		compatibility_ok,
		"Catalog data declares all seven port types and the structural, power, fuel, weapon, and sensor compatibility matrix."
	)

	var edge_host_source := _graph_source(
		[_node_record("core", 0.0, 0.0, 0.0), _node_record("n1", 2.0, 0.0, 0.0)],
		[_edge_record("e1", "core", "n1", "steel", "keel_beam")],
		[], [], {}, "bastion_frigate"
	)
	var rejected_weapon := PlacementRuleEngineScript.preview_module_on_host(
		edge_host_source, "pulse_laser", "edge", "e1", "+y", "", "", shipbuilding, components
	)
	var rejected_message := rejected_weapon.message()
	_check(
		not rejected_weapon.valid
		and rejected_weapon.blocking_codes().has(PlacementRuleEngineScript.ERR_PORT_TYPE_MISMATCH)
		and rejected_message.contains("weapon_mount")
		and rejected_message.to_lower().contains("girder")
		and rejected_message.contains("e1")
		and rejected_message.contains("weapon hardpoint"),
		"Port-type compatibility rejects a weapon on a bare girder with structured, actionable feedback."
	)
	var accepted_weapon := PlacementRuleEngineScript.preview_module(
		edge_host_source, "pulse_laser", "core", "+y", "", shipbuilding, components
	)
	_check(
		accepted_weapon.valid
		and accepted_weapon.blocking_codes().is_empty()
		and str(accepted_weapon.target.get("type", "")) == "port"
		and str(accepted_weapon.target.get("host_port", "")).contains("weapon_mount"),
		"A weapon mounts successfully when the target exposes a matching weapon_mount port."
	)
	var fuel_host_source := _graph_source(
		[_node_record("core", 0.0, 0.0, 0.0), _node_record("n1", 2.0, 0.0, 0.0)],
		[_edge_record("e1", "core", "n1", "steel", "keel_beam")],
		[],
		[{"id": "m_tank", "node": "core", "type": "fuel_tank_small", "normal": [1.0, 0.0, 0.0]}],
		{}, "bastion_frigate"
	)
	var rejected_reactor := PlacementRuleEngineScript.preview_module_on_host(
		fuel_host_source, "fusion_core", "module", "m_tank", "+y", "", "", shipbuilding, components
	)
	_check(
		not rejected_reactor.valid
		and rejected_reactor.blocking_codes().has(PlacementRuleEngineScript.ERR_PORT_TYPE_MISMATCH)
		and rejected_reactor.message().contains("structural"),
		"Port-type compatibility prevents mounting a structural reactor on a fuel tank host with no structural port."
	)

	var adjacent_source := _graph_source(
		[_node_record("core", 0.0, 0.0, 0.0), _node_record("n1", -1.5, -1.0, 0.5)],
		[_edge_record("e0", "core", "n1", "steel", "keel_beam")],
		[],
		[
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, -1.0, 0.0]},
			{"id": "m001", "node": "n1", "type": "pulse_laser", "normal": [0.0, 0.0, -1.0]}
		],
		{}, "bastion_frigate"
	)
	var adjacent_network := ResourceNetworkScript.analyze(adjacent_source, components, shipbuilding)
	var adjacent_created := ResourceNetworkScript.auto_route_missing(adjacent_source, components, shipbuilding)
	var adjacent_links: Array = adjacent_network.get("adjacent_connections", [])
	_check(
		adjacent_links.size() == 1
		and str((adjacent_links[0] as Dictionary).get("resource_type", "")) == "power"
		and (adjacent_network.get("active_links", []) as Array).is_empty()
		and (adjacent_network.get("unconnected_consumers", []) as Array).is_empty()
		and (adjacent_network.get("warnings", []) as Array).is_empty()
		and adjacent_created.is_empty()
		and (adjacent_source.get("links", []) as Array).is_empty(),
		"Adjacent compatible power ports auto-connect without creating a link record."
	)

	var route_source := _resource_route_fixture()
	var route_before := ResourceNetworkScript.analyze(route_source, components, shipbuilding)
	_check(
		(route_before.get("unconnected_consumers", []) as Array).size() == 3
		and _string_list_contains(route_before.get("warnings", []), "no power connection — no route to a reactor")
		and _string_list_contains(route_before.get("warnings", []), "no fuel connection — no route to a fuel tank"),
		"Non-adjacent resource consumers are flagged with specific no-route warnings before links exist."
	)
	var created_links := ResourceNetworkScript.auto_route_missing(route_source, components, shipbuilding)
	var route_after := ResourceNetworkScript.analyze(route_source, components, shipbuilding)
	var active_links: Array = route_after.get("active_links", [])
	var paths_valid := not active_links.is_empty()
	for raw_link in active_links:
		var link: Dictionary = raw_link
		var path: Array = link.get("path", [])
		paths_valid = paths_valid and path.size() >= 2
		for point_index in range(path.size()):
			paths_valid = paths_valid and (path[point_index] as Array).size() >= 3
	_check(
		created_links.size() == 3 and active_links.size() == 3 and paths_valid
		and (route_after.get("unconnected_consumers", []) as Array).is_empty()
		and (route_after.get("blocked_links", []) as Array).is_empty(),
		"Auto-routing creates valid structural conduit paths for every non-adjacent power and fuel consumer."
	)
	var deterministic_source := _resource_route_fixture()
	var deterministic_created := ResourceNetworkScript.auto_route_missing(deterministic_source, components, shipbuilding)
	_check(
		deterministic_created.size() == created_links.size()
		and JSON.stringify(route_source.get("links", [])) == JSON.stringify(deterministic_source.get("links", [])),
		"Auto-routing is deterministic for identical structures and endpoints across fresh runs."
	)
	var mass_per_metre := float(shipbuilding.get("routing", {}).get("conduit_mass_per_metre", 0.0))
	var cost_per_metre := float(shipbuilding.get("routing", {}).get("conduit_cost_per_metre", 0.0))
	var link_mass := float(route_after.get("link_mass", 0.0))
	var link_cost := float(route_after.get("link_cost", 0.0))
	_check(
		mass_per_metre > 0.0 and cost_per_metre > 0.0 and link_mass > 0.0
		and absf(link_cost - link_mass * (cost_per_metre / mass_per_metre)) < 0.01,
		"Link mass and cost scale with the routed path length using catalog routing rates."
	)

	var blocked_source := route_source.duplicate(true)
	var kept_edges: Array = []
	for raw_edge in blocked_source.get("edges", []):
		if str((raw_edge as Dictionary).get("id", "")) != "e1":
			kept_edges.append(raw_edge)
	blocked_source["edges"] = kept_edges
	var blocked_network := ResourceNetworkScript.analyze(blocked_source, components, shipbuilding)
	_check(
		(blocked_network.get("blocked_links", []) as Array).size() > 0
		and _string_list_contains(blocked_network.get("blocked_link_warnings", []), "is blocked")
		and _string_list_contains(blocked_network.get("blocked_link_warnings", []), "route structure removed"),
		"Removing intermediate structure flags existing link records as blocked with the blocking reason."
	)

	var supplier_only_source := _graph_source(
		[_node_record("core", 0.0, 0.0, 0.0), _node_record("n1", 4.0, 0.0, 0.0)],
		[_edge_record("e0", "core", "n1", "steel", "keel_beam")],
		[],
		[
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [1.0, 0.0, 0.0]},
			{"id": "m001", "node": "n1", "type": "ion_drive", "normal": [1.0, 0.0, 0.0]}
		],
		{}, "bastion_frigate"
	)
	var bastion_hull := _hull_by_id(hulls, "bastion_frigate")
	var supplier_stats := ShipCalculatorScript.calculate_graph(
		bastion_hull, supplier_only_source, components, combat, shipbuilding
	)
	var supplier_validation := ShipCalculatorScript.validate_graph(
		bastion_hull, supplier_stats, supplier_only_source, shipbuilding
	)
	_check(
		bool(supplier_validation.get("valid", false))
		and _validation_has_warning(supplier_validation, "has no connected power consumers")
		and _validation_has_warning(supplier_validation, "has no power connection")
		and _validation_has_warning(supplier_validation, "has no fuel connection"),
		"Connectivity validation flags unconnected consumers and reports unloaded suppliers as non-blocking warnings."
	)
	_check(
		not bool(supplier_stats.get("fuel_connected", true))
		and float(supplier_stats.get("fuel_capacity", -1.0)) == 0.0
		and float(supplier_stats.get("delta_v", -1.0)) == 0.0
		and _validation_has_warning(supplier_validation, "No fuel tanks installed"),
		"An engine with no fuel tank connection is flagged and produces zero delta-v."
	)

	var g0 := float(shipbuilding.get("fuel", {}).get("g0", 0.0))
	var expected_delta_v := 500.0 * g0 * log(120.0 / 100.0)
	var actual_delta_v := ResourceNetworkScript.compute_delta_v(100.0, 20.0, 500.0, shipbuilding)
	_check(
		g0 > 0.0 and absf(actual_delta_v - expected_delta_v) < 0.0001,
		"Rocket-equation delta-v matches Isp * g0 * ln((dry + fuel) / dry)."
	)
	var zero_fuel_delta_v := ResourceNetworkScript.compute_delta_v(100.0, 0.0, 500.0, shipbuilding)
	var low_fuel_delta_v := ResourceNetworkScript.compute_delta_v(100.0, 20.0, 500.0, shipbuilding)
	var high_fuel_delta_v := ResourceNetworkScript.compute_delta_v(100.0, 40.0, 500.0, shipbuilding)
	_check(
		is_zero_approx(zero_fuel_delta_v) and high_fuel_delta_v > low_fuel_delta_v and low_fuel_delta_v > 0.0,
		"Zero fuel yields zero delta-v and additional fuel monotonically increases delta-v."
	)

	var route_stats := ShipCalculatorScript.calculate_graph(
		bastion_hull, route_source, components, combat, shipbuilding
	)
	var route_validation := ShipCalculatorScript.validate_graph(
		bastion_hull, route_stats, route_source, shipbuilding
	)
	var expected_fuel := float((components.get("fuel_tank_medium", {}) as Dictionary).get("fuel_capacity", 0.0))
	var expected_isp := float((components.get("plasma_drive", {}) as Dictionary).get("isp", 0.0))
	var expected_route_delta_v := ResourceNetworkScript.compute_delta_v(
		float(route_stats.get("mass", 0.0)),
		float(route_stats.get("usable_fuel", 0.0)),
		float(route_stats.get("weighted_isp", 0.0)),
		shipbuilding
	)
	_check(
		bool(route_stats.get("fuel_connected", false))
		and absf(float(route_stats.get("usable_fuel", 0.0)) - expected_fuel) < 0.001
		and absf(float(route_stats.get("weighted_isp", 0.0)) - expected_isp) < 0.001
		and absf(float(route_stats.get("delta_v", 0.0)) - expected_route_delta_v) < 0.001
		and float(route_stats.get("delta_v", 0.0)) > 0.0
		and bool(route_validation.get("valid", false)),
		"Connected fuel tanks supply usable fuel and ShipCalculator derives positive delta-v from the connected engines."
	)

	var canonical := BlueprintSerializerScript.to_dict(route_source, shipbuilding)
	var serialized := BlueprintSerializerScript.stringify(route_source, false, shipbuilding)
	var parsed = JSON.parse_string(serialized)
	var loaded_blueprint: Dictionary = BlueprintSerializerScript.from_dict(parsed, shipbuilding) if parsed is Dictionary else {}
	var loaded_link_design := ShipDesignScript.from_dict(loaded_blueprint, shipbuilding)
	var round_trip_links_ok := loaded_link_design.links.size() == 3
	var round_trip_has_power := false
	var round_trip_has_fuel := false
	for raw_link in loaded_link_design.links:
		var link: Dictionary = raw_link
		var resource_type := str(link.get("resource_type", ""))
		round_trip_has_power = round_trip_has_power or resource_type == "power"
		round_trip_has_fuel = round_trip_has_fuel or resource_type == "fuel"
		round_trip_links_ok = round_trip_links_ok \
			and not str(link.get("from_part", "")).is_empty() and not str(link.get("from_port", "")).is_empty() \
			and not str(link.get("to_part", "")).is_empty() and not str(link.get("to_port", "")).is_empty() \
			and (link.get("path", []) as Array).size() >= 2 and link.has("manual")
	_check(
		round_trip_links_ok and round_trip_has_power and round_trip_has_fuel
		and JSON.stringify(BlueprintSerializerScript.to_dict(loaded_link_design, shipbuilding)) == JSON.stringify(canonical),
		"Blueprint v4 save/load round-trips power and fuel link records and their paths deterministically."
	)

	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_entries: Array = (stock_doc as Dictionary).get("designs", []) if stock_doc is Dictionary else []
	var stock_valid: Dictionary = {}
	for raw_entry in stock_entries:
		var entry: Dictionary = raw_entry
		var blueprint: Dictionary = entry.get("blueprint", {})
		var design := ShipDesignScript.from_dict(blueprint, shipbuilding)
		var hull := _hull_by_id(hulls, design.hull_class)
		var stock_stats := ShipCalculatorScript.calculate_graph(hull, design, components, combat, shipbuilding)
		var stock_validation := ShipCalculatorScript.validate_graph(hull, stock_stats, design, shipbuilding)
		var connectivity: Dictionary = stock_stats.get("connectivity", {})
		stock_valid[design.hull_class] = (
			bool(stock_validation.get("valid", false))
			and int(design.version) == BlueprintSerializerScript.CURRENT_VERSION
			and float(stock_stats.get("fuel_capacity", 0.0)) > 0.0
			and float(stock_stats.get("delta_v", 0.0)) > 0.0
			and int(connectivity.get("blocked_link_count", -1)) == 0
			and not _validation_has_warning(stock_validation, "no power connection")
			and not _validation_has_warning(stock_validation, "no fuel connection")
		)
	_check(
		stock_entries.size() == 6 and stock_valid.get("kestrel_corvette", false),
		"Stock Kestrel Skirmisher validates with meter-dimensioned parts and connected fuel/power links."
	)
	_check(
		stock_valid.get("bastion_frigate", false),
		"Stock Bastion Line Cruiser validates with its updated fuel tank layout and resource links."
	)
	_check(
		stock_valid.get("leviathan_destroyer", false),
		"Stock Leviathan Dreadnought validates with its updated fuel tank layout and resource links."
	)

func _run_live_systems_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var bastion_hull: Dictionary = _hull_by_id(hulls, "bastion_frigate")
	var routed: Dictionary = _resource_route_fixture()
	ResourceNetworkScript.auto_route_missing(routed, components, shipbuilding)
	var initial: Dictionary = ResourceNetworkScript.evaluate_live(routed, null, components, shipbuilding)
	var initial_states: Dictionary = initial.get("module_states", {})
	var initial_links: Dictionary = initial.get("link_states", {})
	var initial_supplies: Dictionary = initial.get("supplies", {})
	_check(
		bool((initial_states.get("m001", {}) as Dictionary).get("online", false))
		and bool((initial_states.get("m003", {}) as Dictionary).get("online", false))
		and (initial_states.get("m003", {}) as Dictionary).get("fuel", null) == true
		and initial_links.size() == 3 and not initial_links.values().has("blocked")
		and (initial_supplies.get("power", []) as Array).has("m000")
		and (initial_supplies.get("fuel", []) as Array).has("m002"),
		"evaluate_live reports fully routed power and fuel module states, active links, and sorted supplies."
	)
	# Deterministic under input ordering.
	var reversed_routed: Dictionary = routed.duplicate(true)
	reversed_routed["modules"].reverse()
	reversed_routed["links"].reverse()
	var reversed_eval: Dictionary = ResourceNetworkScript.evaluate_live(reversed_routed, null, components, shipbuilding)
	_check(
		JSON.stringify(initial) == JSON.stringify(reversed_eval),
		"evaluate_live is deterministic and sorted under reversed module/link input order."
	)
	# Severed path edge -> offline; surviving routes stay online.
	var severed_graph: Dictionary = routed.duplicate(true)
	var kept_edges: Array = []
	for raw_edge in severed_graph.get("edges", []):
		if str((raw_edge as Dictionary).get("id", "")) != "e1":
			kept_edges.append(raw_edge)
	severed_graph["edges"] = kept_edges
	var severed_eval: Dictionary = ResourceNetworkScript.evaluate_live(severed_graph, null, components, shipbuilding)
	var severed_states: Dictionary = severed_eval.get("module_states", {})
	var severed_links: Dictionary = severed_eval.get("link_states", {})
	var weapon_link_id := ""
	for raw_link in routed.get("links", []):
		var routed_link: Dictionary = raw_link
		if str(routed_link.get("resource_type", "")) == "power" and (str(routed_link.get("from_part", "")) == "m001" or str(routed_link.get("to_part", "")) == "m001"):
			weapon_link_id = str(routed_link.get("id", ""))
	var severed_online_ok := not bool((severed_states.get("m001", {}) as Dictionary).get("online", true))
	var severed_survivor_ok := bool((severed_states.get("m002", {}) as Dictionary).get("online", false))
	var severed_link_ok := not weapon_link_id.is_empty() and str(severed_links.get(weapon_link_id, "")) == "blocked"
	_check(
		severed_online_ok and severed_survivor_ok and severed_link_ok,
		"A severed structural path edge blocks its conduit link and takes the consumer offline while surviving modules stay online."
	)
	# Live adjacency recomputed from positions, never cached.
	var adjacent_source := _graph_source(
		[_node_record("core", 0.0, 0.0, 0.0), _node_record("n1", -1.5, -1.0, 0.5)],
		[_edge_record("e0", "core", "n1", "steel", "keel_beam")],
		[],
		[
			{"id": "m000", "node": "core", "type": "fusion_core", "normal": [0.0, -1.0, 0.0]},
			{"id": "m001", "node": "n1", "type": "pulse_laser", "normal": [0.0, 0.0, -1.0]}
		],
		{}, "bastion_frigate"
	)
	var adjacent_eval: Dictionary = ResourceNetworkScript.evaluate_live(
		adjacent_source, [], components, shipbuilding
	)
	var adjacent_states: Dictionary = adjacent_eval.get("module_states", {})
	_check(
		bool((adjacent_states.get("m001", {}) as Dictionary).get("online", false))
		and str((adjacent_states.get("m001", {}) as Dictionary).get("power", false)) == "true"
		and (adjacent_eval.get("link_states", {}) as Dictionary).is_empty(),
		"evaluate_live recomputes adjacent port pairing from live positions without needing link records."
	)
	# Detached supplier -> orphaned link records excluded from the supply graph.
	var no_reactor: Dictionary = routed.duplicate(true)
	var modules_without_reactor: Array = []
	for raw_module in no_reactor.get("modules", []):
		if str((raw_module as Dictionary).get("id", "")) != "m000":
			modules_without_reactor.append(raw_module)
	no_reactor["modules"] = modules_without_reactor
	var orphan_eval: Dictionary = ResourceNetworkScript.evaluate_live(no_reactor, null, components, shipbuilding)
	var orphan_links: Dictionary = orphan_eval.get("link_states", {})
	var orphan_states: Dictionary = orphan_eval.get("module_states", {})
	var orphan_count := 0
	var orphan_weapon_link := false
	for raw_link in routed.get("links", []):
		var link: Dictionary = raw_link
		if str(link.get("from_part", "")) == "m000" or str(link.get("to_part", "")) == "m000":
			if str(orphan_links.get(str(link.get("id", "")), "")) == "orphaned":
				orphan_count += 1
		if str(link.get("resource_type", "")) == "power" and (str(link.get("from_part", "")) == "m001" or str(link.get("to_part", "")) == "m001") and str(orphan_links.get(str(link.get("id", "")), "")) == "orphaned":
			orphan_weapon_link = true
	_check(
		orphan_count >= 1 and orphan_weapon_link
		and not bool((orphan_states.get("m001", {}) as Dictionary).get("online", true))
		and (orphan_eval.get("supplies", {}) as Dictionary).get("power", []) == [],
		"A detached supplier marks its links orphaned (kept in states) and excludes them from the supply graph."
	)
	# Multi-supply consumer stays online until all supplies/routes are gone.
	var multi: Dictionary = routed.duplicate(true)
	multi["modules"].append({"id": "m004", "node": "n1", "type": "fusion_core", "normal": [0.0, 1.0, 0.0]})
	var multi_route: Dictionary = ResourceNetworkScript.route_between_ports(
		multi, "m001", "power_in", "m004", "power_out_port", components, shipbuilding
	)
	if bool(multi_route.get("ok", false)):
		multi["links"].append({
			"id": "l900", "from_part": "m001", "from_port": "power_in",
			"to_part": "m004", "to_port": "power_out_port", "resource_type": "power",
			"path": multi_route.get("path", []), "manual": false
		})
	var multi_full: Dictionary = ResourceNetworkScript.evaluate_live(multi, null, components, shipbuilding)
	var multi_without_reactor: Dictionary = multi.duplicate(true)
	var reduced_modules: Array = []
	for raw_module in multi_without_reactor.get("modules", []):
		if str((raw_module as Dictionary).get("id", "")) != "m000":
			reduced_modules.append(raw_module)
	multi_without_reactor["modules"] = reduced_modules
	var multi_one_supply: Dictionary = ResourceNetworkScript.evaluate_live(multi_without_reactor, null, components, shipbuilding)
	var multi_none: Dictionary = ResourceNetworkScript.evaluate_live(no_reactor, null, components, shipbuilding)
	_check(
		bool(multi_route.get("ok", false))
		and bool(((multi_full.get("module_states", {}) as Dictionary).get("m001", {}) as Dictionary).get("online", false))
		and bool(((multi_one_supply.get("module_states", {}) as Dictionary).get("m001", {}) as Dictionary).get("online", false))
		and not bool(((multi_none.get("module_states", {}) as Dictionary).get("m001", {}) as Dictionary).get("online", true)),
		"A multi-supply consumer stays online with one route/supply left and goes offline only when all are lost."
	)
	# Manual link is hard-wired and never auto-rerouted.
	var manual_source: Dictionary = routed.duplicate(true)
	var manual_link: Dictionary = ResourceNetworkScript.create_manual_link(
		manual_source, "m001", "power_in", "m000", "power_out_port", components, shipbuilding
	)
	var manual_before: Dictionary = ResourceNetworkScript.evaluate_live(manual_source, null, components, shipbuilding)
	var manual_blocked_graph: Dictionary = manual_source.duplicate(true)
	var manual_edges: Array = []
	for raw_edge in manual_blocked_graph.get("edges", []):
		if str((raw_edge as Dictionary).get("id", "")) != "e1":
			manual_edges.append(raw_edge)
	manual_blocked_graph["edges"] = manual_edges
	var manual_after: Dictionary = ResourceNetworkScript.evaluate_live(manual_blocked_graph, null, components, shipbuilding)
	var manual_reroute: Array = ResourceNetworkScript.auto_route_missing(manual_blocked_graph, components, shipbuilding)
	var manual_reroute_touched_consumer := false
	for raw_created in manual_reroute:
		if raw_created is Dictionary and (str((raw_created as Dictionary).get("from_part", "")) == "m001" or str((raw_created as Dictionary).get("to_part", "")) == "m001"):
			manual_reroute_touched_consumer = true
	_check(
		bool(manual_link.get("manual", false))
		and str(((manual_before.get("link_states", {}) as Dictionary).get(str(manual_link.get("id", "")), "")) == "active")
		and str(((manual_after.get("link_states", {}) as Dictionary).get(str(manual_link.get("id", "")), "")) == "blocked")
		and not bool(((manual_after.get("module_states", {}) as Dictionary).get("m001", {}) as Dictionary).get("online", true))
		and not manual_reroute_touched_consumer,
		"A manual link is preserved as hard-wired, blocks when its path is severed, and is never auto-rerouted."
	)
	# Online-only aggregation, installed totals, engine fuel requirement, and warning.
	var rich: Dictionary = _resource_route_fixture()
	rich["modules"].append({"id": "m004", "node": "core", "type": "deflector_mk1", "normal": [0.0, 1.0, 0.0]})
	rich["modules"].append({"id": "m005", "node": "n1", "type": "targeting_uplink", "normal": [0.0, 1.0, 0.0]})
	rich["modules"].append({"id": "m006", "node": "n1", "type": "damage_control", "normal": [0.0, 1.0, 0.0]})
	ResourceNetworkScript.auto_route_missing(rich, components, shipbuilding)
	var online_stats: Dictionary = ShipCalculatorScript.calculate_graph(bastion_hull, rich, components, combat, shipbuilding)
	var unrouted_graph: Dictionary = rich.duplicate(true)
	unrouted_graph["links"] = []
	var unrouted_stats: Dictionary = ShipCalculatorScript.calculate_graph(bastion_hull, unrouted_graph, components, combat, shipbuilding)
	var unrouted_validation: Dictionary = ShipCalculatorScript.validate_graph(
		bastion_hull, unrouted_stats, unrouted_graph, shipbuilding
	)
	_check(
		absf(float(online_stats.get("weapon_dps", 0.0)) - float(online_stats.get("installed_weapon_dps", -1.0))) < 0.001
		and absf(float(online_stats.get("shield_capacity", 0.0)) - float(online_stats.get("installed_shield_capacity", -1.0))) < 0.001
		and absf(float(online_stats.get("shield_regen", 0.0)) - float(online_stats.get("installed_shield_regen", -1.0))) < 0.001
		and absf(float(online_stats.get("thrust", 0.0)) - float(online_stats.get("installed_thrust", -1.0))) < 0.001
		and absf(float(online_stats.get("accuracy_bonus", 0.0)) - float(online_stats.get("installed_accuracy_bonus", -1.0))) < 0.001
		and absf(float(online_stats.get("hull_repair", 0.0)) - float(online_stats.get("installed_hull_repair", -1.0))) < 0.001
		and int(online_stats.get("offline_module_count", -1)) == 0,
		"Fully routed rich graph has identical online and installed DPS, shield, thrust, and utility totals."
	)
	_check(
		float(unrouted_stats.get("thrust", -1.0)) <= 0.001
		and float(unrouted_stats.get("installed_thrust", 0.0)) > 0.0
		and float(unrouted_stats.get("weapon_dps", -1.0)) <= 0.001
		and float(unrouted_stats.get("installed_weapon_dps", 0.0)) > 0.0
		and float(unrouted_stats.get("shield_capacity", -1.0)) <= 0.001
		and float(unrouted_stats.get("installed_shield_capacity", 0.0)) > 0.0
		and float(unrouted_stats.get("accuracy_bonus", -1.0)) <= 0.001
		and float(unrouted_stats.get("installed_accuracy_bonus", 0.0)) > 0.0
		and float(unrouted_stats.get("hull_repair", -1.0)) <= 0.001
		and float(unrouted_stats.get("installed_hull_repair", 0.0)) > 0.0
		and bool(unrouted_validation.get("valid", false))
		and _validation_has_warning(unrouted_validation, "No powered weapons online"),
		"Deliberately unrouted graphs aggregate zero online contributions, retain installed totals, and emit the non-blocking 'No powered weapons online.' warning."
	)
	var fuel_cut: Dictionary = rich.duplicate(true)
	var kept_links: Array = []
	for raw_link in fuel_cut.get("links", []):
		var link: Dictionary = raw_link
		if str(link.get("resource_type", "")) == "fuel" and (str(link.get("from_part", "")) == "m003" or str(link.get("to_part", "")) == "m003"):
			continue
		kept_links.append(raw_link)
	fuel_cut["links"] = kept_links
	var fuel_cut_stats: Dictionary = ShipCalculatorScript.calculate_graph(bastion_hull, fuel_cut, components, combat, shipbuilding)
	var engine_state: Dictionary = (fuel_cut_stats.get("module_states", {}) as Dictionary).get("m003", {})
	_check(
		bool(engine_state.get("power", false))
		and engine_state.get("fuel", null) == false
		and not bool(engine_state.get("online", true))
		and float(fuel_cut_stats.get("thrust", -1.0)) <= 0.001
		and float(fuel_cut_stats.get("installed_thrust", 0.0)) > 0.0
		and int(fuel_cut_stats.get("offline_module_count", 0)) >= 1,
		"An engine requires both power and a fuel route; losing fuel takes it offline and zeroes online thrust."
	)
	# Stock-stat regression guard: stock designs are fully routed and unchanged.
	var baseline := {
		"stock_kestrel_corvette": {"mass": 389.741990, "cost": 5697, "thrust": 440.0, "max_speed": 10.160568, "weapon_dps": 76.8, "weapon_effective_dps": 75.264, "shield_capacity": 190.0, "shield_regen": 8.0, "max_weapon_range": 68.0, "average_accuracy": 0.98, "turn_rate": 52.0, "hull_repair": 0.0},
		"stock_bastion_frigate": {"mass": 1057.956288, "cost": 14347, "thrust": 920.0, "max_speed": 7.826410, "weapon_dps": 160.8, "weapon_effective_dps": 153.384, "shield_capacity": 570.0, "shield_regen": 26.45, "max_weapon_range": 82.0, "average_accuracy": 0.955, "turn_rate": 34.0, "hull_repair": 4.0},
		"stock_leviathan_destroyer": {"mass": 2127.997709, "cost": 27548, "thrust": 1380.0, "max_speed": 5.836472, "weapon_dps": 237.36, "weapon_effective_dps": 227.0424, "shield_capacity": 950.0, "shield_regen": 43.7, "max_weapon_range": 125.44, "average_accuracy": 0.958333, "turn_rate": 22.0, "hull_repair": 4.0}
	}
	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_entries: Array = (stock_doc as Dictionary).get("designs", []) if stock_doc is Dictionary else []
	var stock_regression_ok := true
	var regression_checked := 0
	for raw_entry in stock_entries:
		var entry: Dictionary = raw_entry
		var entry_id := str(entry.get("id", ""))
		var design = ShipDesignScript.from_dict(entry.get("blueprint", {}), shipbuilding)
		var hull := _hull_by_id(hulls, design.hull_class)
		var stats: Dictionary = ShipCalculatorScript.calculate_graph(hull, design, components, combat, shipbuilding)
		var expected: Dictionary = baseline.get(entry_id, {})
		if expected.is_empty():
			# New hull classes are validated by their own checks below; the
			# regression guard only covers the pre-existing stock designs.
			continue
		regression_checked += 1
		stock_regression_ok = stock_regression_ok and int(stats.get("offline_module_count", -1)) == 0
		stock_regression_ok = stock_regression_ok and absf(float(stats.get("weapon_dps", 0.0)) - float(stats.get("installed_weapon_dps", -1.0))) < 0.001
		stock_regression_ok = stock_regression_ok and absf(float(stats.get("thrust", 0.0)) - float(stats.get("installed_thrust", -1.0))) < 0.001
		stock_regression_ok = stock_regression_ok and absf(float(stats.get("shield_capacity", 0.0)) - float(stats.get("installed_shield_capacity", -1.0))) < 0.001
		for key in expected.keys():
			var actual := float(stats.get(str(key), -99999.0))
			if absf(actual - float(expected[key])) > 0.001:
				stock_regression_ok = false
	_check(
		stock_regression_ok and regression_checked == 3,
		"Stock designs remain fully routed with online stats byte-equivalent to the pre-cascade baseline values."
	)
	# Grouped battle-log cause lines for shared offline transitions.
	var grouping_design = ShipDesignScript.new()
	grouping_design.links.append({"id": "l004", "from_part": "m000", "from_port": "power_out_port", "to_part": "m003", "to_port": "power_in", "resource_type": "power", "path": [[0, 0, 0], [0, 0, 1]], "manual": false})
	grouping_design.links.append({"id": "l005", "from_part": "m006", "from_port": "fuel_in", "to_part": "m002", "to_port": "fuel_out_port", "resource_type": "fuel", "path": [[0, 0, 0], [0, 1, 0]], "manual": false})
	var grouping_state := {
		"components": components,
		"combat_config": combat,
		"module_records": {
			"m003": {"id": "m003", "type": "pulse_laser"},
			"m005": {"id": "m005", "type": "pulse_laser"},
			"m006": {"id": "m006", "type": "plasma_drive"}
		},
		"module_states": {},
		"link_states": {}
	}
	var old_group_states := {
		"m003": {"power": true, "fuel": null, "online": true},
		"m005": {"power": true, "fuel": null, "online": true},
		"m006": {"power": true, "fuel": true, "online": true}
	}
	var old_group_links := {"l004": "active", "l005": "active"}
	var new_group_eval := {
		"module_states": {
			"m003": {"power": false, "fuel": null, "online": false},
			"m005": {"power": false, "fuel": null, "online": false},
			"m006": {"power": true, "fuel": false, "online": false}
		},
		"link_states": {"l004": "blocked", "l005": "blocked"},
		"supplies": {}
	}
	var grouped := StructuralCombatScript._build_system_transitions(
		grouping_state, grouping_design, old_group_states, old_group_links, new_group_eval, {"tick": 42}, ""
	)
	var grouped_lines: Array = grouped.get("system_log_lines", [])
	var grouped_events: Array = grouped.get("system_events", [])
	_check(
		grouped_lines.size() == 2
		and str(grouped_lines[0]) == "Battery offline: m003, m005 \u2014 power trunk l004 severed."
		and str(grouped_lines[1]) == "Drive offline \u2014 fuel route severed."
		and grouped_events.size() == 3
		and str((grouped_events[0] as Dictionary).get("cause", "")) == "route_severed"
		and str((grouped_events[0] as Dictionary).get("link_id", "")) == "l004"
		and int((grouped_events[0] as Dictionary).get("tick", 0)) == 42,
		"Battle log groups shared-cause offline transitions into 'Battery offline: ids — power trunk severed' and 'Drive offline — fuel route severed' lines."
	)
	# CombatTelemetry system events: offline count, time to first offline, per-module duration, reroutes.
	var system_telemetry = CombatTelemetryScript.new()
	system_telemetry.begin_engagement("t#1", "Target", 1.0)
	system_telemetry.record_system_event("t#1", {"kind": "module_offline", "module_id": "m001", "category": "weapon", "cause": "route_severed", "link_id": "l004", "tick": 120}, 3.0)
	system_telemetry.record_system_event("t#1", {"kind": "module_offline", "module_id": "m002", "category": "engine", "cause": "route_severed", "tick": 180}, 4.0)
	system_telemetry.record_system_event("t#1", {"kind": "module_online", "module_id": "m001", "category": "weapon", "cause": "rerouted", "tick": 480}, 9.0)
	system_telemetry.record_reroute("t#1", 1, 1, 9.0)
	system_telemetry.record_time(10.0)
	var system_record: Dictionary = system_telemetry.get_engagement("t#1")
	var system_report: Dictionary = system_telemetry.report()
	_check(
		int(system_record.get("offline_count", 0)) == 2
		and absf(float(system_record.get("time_to_first_offline", -1.0)) - 2.0) < 0.001
		and absf(float(system_record.get("module_offline_duration", {}).get("m001", 0.0)) - 6.0) < 0.001
		and absf(float(system_record.get("module_offline_duration", {}).get("m002", 0.0)) - 6.0) < 0.001
		and int(system_record.get("reroute_attempts", 0)) == 1
		and int(system_record.get("reroute_successes", 0)) == 1
		and int((system_report.get("systems", {}) as Dictionary).get("offline_count", 0)) == 2
		and system_telemetry.format_report().contains("systems offline=2 time_to_first_offline=2.00s"),
		"CombatTelemetry records offline count, time to first offline, per-module offline duration, and reroute attempts/successes."
	)

func _run_workspace_formula_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	# Binding table audit: one data-driven table, no collisions, Q/E roll removed.
	var table: Dictionary = ShipyardBindingsScript.load_table("res://data/shipyard_bindings.json", true)
	var validation: Dictionary = ShipyardBindingsScript.validate(table)
	_check(
		not table.is_empty() and bool(validation.get("ok", false))
		and (validation.get("collisions", []) as Array).is_empty()
		and (validation.get("unknown_keys", []) as Array).is_empty()
		and int(validation.get("binding_count", 0)) >= 30,
		"Shipyard binding table is data-driven, parses every key/mouse combo, and has no collisions: %s" % str(validation)
	)
	var action_ids := ShipyardBindingsScript.action_ids(table)
	var has_required_bindings := (
		action_ids.has("camera.orbit_mmb") and action_ids.has("camera.orbit_rmb")
		and action_ids.has("camera.pan_shift_drag") and action_ids.has("camera.pan_alt_left")
		and action_ids.has("camera.zoom_wheel") and action_ids.has("camera.roll_triad")
		and action_ids.has("placement.depth_wheel") and action_ids.has("placement.depth_step")
		and action_ids.has("view.components") and action_ids.has("view.silhouette")
		and action_ids.has("view.network") and action_ids.has("view.ports")
		and action_ids.has("view.debug") and action_ids.has("view.dock")
		and action_ids.has("view.explode") and action_ids.has("camera.fit")
		and action_ids.has("edit.undo") and action_ids.has("edit.redo")
		and action_ids.has("edit.save") and action_ids.has("edit.search")
		and action_ids.has("edit.delete") and action_ids.has("edit.cancel")
	)
	var roll_actions_removed := true
	for action_id in action_ids:
		var lowered := str(action_id).to_lower()
		if lowered.contains("q_roll") or lowered.contains("e_roll") or lowered.contains("roll_key") or lowered == "camera.roll_q" or lowered == "camera.roll_e":
			roll_actions_removed = false
	var key_lookup_ok := (
		ShipyardBindingsScript.action_for_key(table, KEY_1, false, false, false) == "tool.select"
		and ShipyardBindingsScript.action_for_key(table, KEY_7, false, false, false) == "tool.delete"
		and ShipyardBindingsScript.action_for_key(table, KEY_I, false, false, false) == "view.components"
		and ShipyardBindingsScript.action_for_key(table, KEY_E, false, false, false) == "view.explode"
		and ShipyardBindingsScript.action_for_key(table, KEY_Q, false, false, false) == ""
		and ShipyardBindingsScript.action_for_key(table, KEY_Z, true, false, false) == "edit.undo"
		and ShipyardBindingsScript.action_for_key(table, KEY_Z, true, true, false) == "edit.redo"
		and ShipyardBindingsScript.action_for_key(table, KEY_Y, true, false, false) == "edit.redo"
		and ShipyardBindingsScript.action_for_key(table, KEY_D, true, false, false) == "edit.duplicate"
		and ShipyardBindingsScript.action_for_key(table, KEY_D, true, true, false) == "edit.duplicate_design"
		and ShipyardBindingsScript.action_for_key(table, KEY_F, false, false, false) == "camera.fit"
		and ShipyardBindingsScript.action_for_key(table, KEY_F3, false, false, false) == "view.debug"
		and ShipyardBindingsScript.action_for_key(table, KEY_D, false, false, false) == "view.dock"
		and ShipyardBindingsScript.action_for_key(table, KEY_H, false, false, false) == "view.silhouette"
		and ShipyardBindingsScript.action_for_key(table, KEY_N, false, false, false) == "view.network"
		and ShipyardBindingsScript.action_for_key(table, KEY_P, false, false, false) == "view.ports"
		and ShipyardBindingsScript.action_for_key(table, KEY_ESCAPE, false, false, false) == "edit.cancel"
	)
	var mouse_lookup_ok := (
		ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_MIDDLE", "drag", false, false, false) == "camera.orbit_mmb"
		and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_RIGHT", "drag", false, false, false) == "camera.orbit_rmb"
		and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_MIDDLE", "drag", false, true, false) == "camera.pan_shift_drag"
		and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_LEFT", "drag", false, false, true) == "camera.pan_alt_left"
		and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_WHEEL", "wheel", false, false, false) == "camera.zoom_wheel"
		and ShipyardBindingsScript.action_for_mouse(table, "MOUSE_BUTTON_RIGHT", "wheel", false, false, false) == "placement.depth_wheel"
	)
	_check(
		has_required_bindings and roll_actions_removed and key_lookup_ok and mouse_lookup_ok,
		"Binding table maps tools, CAD orbit/pan/zoom, depth gestures, layers, and edit shortcuts while Q/E roll is absent."
	)

	# Workspace/layer state defaults, missing keys, round trip, and filter consistency.
	var defaults: Dictionary = WorkspaceStateScript.normalize_workspace({}, shipbuilding)
	var layers_default: Dictionary = defaults.get("layers", {})
	_check(
		str(defaults.get("active_tab", "")) == "build"
		and str(layers_default.get("shell_mode", "")) == "solid"
		and bool(layers_default.get("modules", false)) and bool(layers_default.get("conduits", false))
		and bool(layers_default.get("ports", false)) and bool(layers_default.get("markers", false))
		and bool(layers_default.get("grid", false)) and bool(layers_default.get("dock", false))
		and not bool(layers_default.get("silhouette", true)) and not bool(layers_default.get("stress", true))
		and str(layers_default.get("cutaway_axis", "")) == "x"
		and absf(float(layers_default.get("cutaway_depth", -1.0))) < 0.001
		and str(layers_default.get("cutaway_beyond_mode", "")) == "ghost"
		and (defaults.get("panel_collapsed", {}) as Dictionary).get("left", true) == false
		and (defaults.get("panel_collapsed", {}) as Dictionary).get("right", true) == false
		and (defaults.get("work_order_filter", []) as Array).size() == 5,
		"Missing workspace keys normalize to defaults (build tab, solid shell, all layers on, default cutaway, open panels)."
	)
	var custom_state := {
		"active_tab": "components",
		"layers": {
			"shell_mode": "cutaway", "silhouette": true, "modules": false, "conduits": false,
			"ports": false, "markers": true, "stress": true, "grid": false, "dock": false,
			"cutaway_axis": "z", "cutaway_depth": 0.42, "cutaway_beyond_mode": "hide",
			"marker_rule_filters": {"blocked_link": false, "power_fuel_crossing": false}
		},
		"camera_preset": "side", "camera_roll": 0.35,
		"panel_collapsed": {"left": true, "right": false}
	}
	var normalized_custom: Dictionary = WorkspaceStateScript.normalize_workspace(custom_state, shipbuilding)
	var serialized: Dictionary = WorkspaceStateScript.serialize_workspace(normalized_custom, shipbuilding)
	var round_trip: Dictionary = WorkspaceStateScript.normalize_workspace(serialized, shipbuilding)
	_check(
		round_trip == normalized_custom
		and str(normalized_custom.get("active_tab", "")) == "components"
		and str((normalized_custom.get("layers", {}) as Dictionary).get("shell_mode", "")) == "cutaway"
		and absf(float((normalized_custom.get("layers", {}) as Dictionary).get("cutaway_depth", 0.0)) - 0.42) < 0.001
		and absf(float(normalized_custom.get("camera_roll", 0.0)) - 0.35) < 0.001
		and bool((normalized_custom.get("panel_collapsed", {}) as Dictionary).get("left", false))
		and not (normalized_custom.get("work_order_filter", []) as Array).has("blocked_link")
		and not (normalized_custom.get("work_order_filter", []) as Array).has("power_fuel_crossing"),
		"Workspace state serializes and round-trips layers, shell/cutaway, camera preset+roll, filters, and collapsed panels."
	)
	var sample_report := {
		"findings": [
			{"id": "a", "rule": "blocked_link", "severity": "error"},
			{"id": "b", "rule": "conduit_through_module", "severity": "error"},
			{"id": "c", "rule": "module_no_service_access", "severity": "warning"}
		],
		"error_count": 2, "warning_count": 1, "metrics": {"finding_count": 3}
	}
	var filtered_report: Dictionary = WorkspaceStateScript.filter_audit_report(sample_report, {
		"blocked_link": false, "conduit_through_module": true,
		"power_fuel_crossing": true, "module_no_service_access": true
	})
	var filtered_rules: Array[String] = []
	for raw_finding in filtered_report.get("findings", []):
		filtered_rules.append(str((raw_finding as Dictionary).get("rule", "")))
	_check(
		filtered_rules.size() == 2 and not filtered_rules.has("blocked_link")
		and int(filtered_report.get("error_count", -1)) == 1
		and int(filtered_report.get("warning_count", -1)) == 1
		and int((filtered_report.get("metrics", {}) as Dictionary).get("finding_count", -1)) == 2,
		"Shared audit-rule filter removes disabled rules consistently and recomputes counts for markers and work orders."
	)

	# Cutaway plane math and deterministic partition (hide vs ghost).
	var bounds_min := Vector3(-2.0, -1.0, -4.0)
	var bounds_max := Vector3(6.0, 3.0, 8.0)
	var threshold_zero := CutawayStateScript.plane_threshold(bounds_min, bounds_max, "x", 0.0)
	var threshold_half := CutawayStateScript.plane_threshold(bounds_min, bounds_max, "x", 0.5)
	var threshold_one := CutawayStateScript.plane_threshold(bounds_min, bounds_max, "x", 1.0)
	var centroids := {
		"panel:p_front": Vector3(5.5, 0.0, 0.0),
		"panel:p_mid": Vector3(2.0, 0.0, 0.0),
		"panel:p_back": Vector3(-1.5, 0.0, 0.0),
		"module:m_mid": Vector3(2.5, 0.0, 0.0)
	}
	var partition_ghost: Dictionary = CutawayStateScript.partition(centroids, bounds_min, bounds_max, "x", 0.5, "ghost")
	var partition_hide: Dictionary = CutawayStateScript.partition(centroids, bounds_min, bounds_max, "x", 0.5, "hide")
	var partition_zero: Dictionary = CutawayStateScript.partition(centroids, bounds_min, bounds_max, "x", 0.0, "ghost")
	_check(
		absf(threshold_zero - 6.0) < 0.001 and absf(threshold_half - 2.0) < 0.001 and absf(threshold_one + 2.0) < 0.001
		and (partition_ghost.get("ghosted", []) as Array) == ["module:m_mid", "panel:p_front"]
		and (partition_ghost.get("visible", []) as Array) == ["panel:p_back", "panel:p_mid"]
		and (partition_hide.get("hidden", []) as Array) == ["module:m_mid", "panel:p_front"]
		and (partition_ghost.get("counts", {}) as Dictionary).get("ghosted", -1) == 2
		and (partition_zero.get("counts", {}) as Dictionary).get("hidden", -1) == 0
		and (partition_zero.get("counts", {}) as Dictionary).get("ghosted", -1) == 0,
		"Cutaway plane threshold spans hull bounds and partitions part centroids deterministically into visible/hidden/ghosted."
	)

	# Bulk reroute preview: one trial copy, deterministic summary, exact equality to compiled trial.
	var stock_kestrel: Dictionary = {}
	for raw in _load_json("res://data/designs_stock.json").get("designs", []):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == "stock_kestrel_corvette":
			stock_kestrel = ((raw as Dictionary).get("blueprint", {}) as Dictionary).duplicate(true)
			break
	var fixture_bp: Dictionary = stock_kestrel.duplicate(true)
	var fixture_links: Array = fixture_bp.get("links", [])
	if not fixture_links.is_empty() and fixture_links[0] is Dictionary:
		var first_link: Dictionary = fixture_links[0]
		first_link["path"] = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	var original_json := JSON.stringify(fixture_bp)
	var preview: Dictionary = BulkReroutePreviewScript.build(fixture_bp, components, shipbuilding, {
		"combat_config": combat, "hulls": {}
	})
	var preview_repeat: Dictionary = BulkReroutePreviewScript.build(fixture_bp, components, shipbuilding, {
		"combat_config": combat, "hulls": {}
	})
	var source_unchanged := JSON.stringify(fixture_bp) == original_json
	var compiled_after: Dictionary = BlueprintCompilerScript.compile(preview.get("trial_source", {}), {
		"config": shipbuilding, "components": components, "combat_config": combat, "hulls": {}
	})
	var after_stats: Dictionary = compiled_after.get("stats", {})
	var after_mass := float(after_stats.get("mass", 0.0))
	var after_cost := float(after_stats.get("cost", 0.0))
	var expected_mass_delta := after_mass - float((preview.get("stats_before", {}) as Dictionary).get("mass", 0.0))
	var expected_cost_delta := after_cost - float((preview.get("stats_before", {}) as Dictionary).get("cost", 0.0))
	var trial_cross_links := {}
	for raw_finding in (preview.get("findings_after", {}) as Dictionary).get("findings", []):
		if raw_finding is Dictionary and str((raw_finding as Dictionary).get("rule", "")) == "conduit_through_module":
			trial_cross_links[str((raw_finding as Dictionary).get("object_id", ""))] = true
	_check(
		bool(preview.get("ok", false)) and source_unchanged and preview == preview_repeat
		and int(preview.get("rerouted", 0)) > 0
		and int(preview.get("failed", 0)) == 0
		and (preview.get("trial_source", {}) as Dictionary) != fixture_bp
		and absf(float(preview.get("mass_delta", 0.0)) - expected_mass_delta) < 0.0001
		and absf(float(preview.get("cost_delta", 0.0)) - expected_cost_delta) < 0.0001
		and int(preview.get("still_cross_modules", -1)) == trial_cross_links.size()
		and (preview.get("affected_links", []) as Array).size() == int(preview.get("rerouted", 0)) + int(preview.get("failed", 0))
		and str(preview.get("summary", "")).contains("still cross modules")
		and str(preview.get("summary", "")).contains("mass"),
		"Bulk reroute preview runs once on a trial copy, stays pure/deterministic, and its summary matches the compiled trial copy exactly."
	)


func _run_engagement_scale_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var roster_script = load("res://scripts/core/roster_store.gd")
	var arena_doc: Dictionary = _load_json("res://data/arenas.json")
	var arena: Dictionary = arena_doc.get("arenas", {}).get("default_arena", {})
	var rules: Dictionary = arena.get("capital_spawn_rules", {}) if arena.get("capital_spawn_rules", {}) is Dictionary else {}
	_check(
		absf(float(arena.get("engagement_scale", -1.0)) - 1.0) < 0.001
		and arena.has("half_y") and absf(float(arena.get("half_y", -1.0))) < 0.001
		and float(rules.get("half_y", 0.0)) > 0.0
		and float(rules.get("engagement_scale", 0.0)) >= 8.0 and float(rules.get("engagement_scale", 0.0)) <= 12.0,
		"Arena schema keeps small-mode half_y=0 default while capital_spawn_rules declare a real half_y > 0 with k in 8-12."
	)
	_check(
		absf(roster_script.arena_half_y({}) - 0.0) < 0.001
		and absf(roster_script.arena_half_y({"half_y": 12.5}) - 12.5) < 0.001,
		"Arena half_y accessor defaults to 0 (planar slab) and preserves declared 3D slack."
	)
	var scale := float(rules.get("engagement_scale", 10.0))
	var combat_k1: Dictionary = roster_script.build_engagement_scaled_combat_config(combat, 1.0)
	_check(
		combat_k1 == combat and JSON.stringify(combat_k1) == JSON.stringify(combat),
		"Engagement scale k=1 is a byte-identical identity on the combat config."
	)
	var scaled: Dictionary = roster_script.build_engagement_scaled_combat_config(combat, scale)
	_check(
		absf(float(scaled.get("engagement_scale", 0.0)) - scale) < 0.001
		and absf(float(scaled.get("simulation", {}).get("arena_half_x", 0.0)) - float(combat.get("simulation", {}).get("arena_half_x", 0.0)) * scale) < 0.001
		and absf(float(scaled.get("simulation", {}).get("arena_half_z", 0.0)) - float(combat.get("simulation", {}).get("arena_half_z", 0.0)) * scale) < 0.001
		and absf(float(scaled.get("simulation", {}).get("arena_grid_step", 0.0)) - float(combat.get("simulation", {}).get("arena_grid_step", 0.0)) * scale) < 0.001
		and absf(float(scaled.get("simulation", {}).get("arrival_radius", 0.0)) - float(combat.get("simulation", {}).get("arrival_radius", 0.0)) * scale) < 0.001,
		"Engagement transform scales simulation extents, grid step, and arrival radius."
	)
	var base_sim: Dictionary = combat.get("simulation", {})
	var scaled_sim: Dictionary = scaled.get("simulation", {})
	var obstacles_ok := true
	var base_obstacles: Array = base_sim.get("obstacles", [])
	var scaled_obstacles: Array = scaled_sim.get("obstacles", [])
	if base_obstacles.size() != scaled_obstacles.size():
		obstacles_ok = false
	else:
		for index in range(base_obstacles.size()):
			var bo: Dictionary = base_obstacles[index]
			var so: Dictionary = scaled_obstacles[index]
			if absf(float(so.get("radius", 0.0)) - float(bo.get("radius", 0.0)) * scale) > 0.001:
				obstacles_ok = false
			var bp: Array = bo.get("position", [])
			var sp: Array = so.get("position", [])
			if bp.size() < 2 or sp.size() < 2 or absf(float(sp[0]) - float(bp[0]) * scale) > 0.001 or absf(float(sp[1]) - float(bp[1]) * scale) > 0.001:
				obstacles_ok = false
	_check(obstacles_ok, "Obstacle positions and radii scale with k.")
	var base_steering: Dictionary = combat.get("steering", {})
	var scaled_steering: Dictionary = scaled.get("steering", {})
	var steering_ok := true
	for key in ["max_acceleration", "stop_deceleration", "arrival_radius", "slowdown_radius", "neighbor_radius", "separation_padding", "obstacle_lookahead", "obstacle_margin"]:
		if absf(float(scaled_steering.get(key, 0.0)) - float(base_steering.get(key, 0.0)) * scale) > 0.001:
			steering_ok = false
	_check(steering_ok, "Steering acceleration, arrival/slowdown, padding, lookahead, and obstacle margin scale with k.")
	var base_roe: Dictionary = combat.get("roe", {})
	var scaled_roe: Dictionary = scaled.get("roe", {})
	var roe_ok := true
	for stance_id in (base_roe.get("states", {}) as Dictionary).keys():
		var base_stance: Dictionary = (base_roe.get("states", {}) as Dictionary)[stance_id]
		var scaled_stance: Dictionary = (scaled_roe.get("states", {}) as Dictionary).get(stance_id, {})
		for key in ["guard_pursuit_radius", "idle_leash_radius", "attack_move_pursuit_radius"]:
			if absf(float(scaled_stance.get(key, 0.0)) - float(base_stance.get(key, 0.0)) * scale) > 0.001:
				roe_ok = false
	_check(roe_ok and absf(float(scaled.get("engagement", {}).get("min_retreat_distance", 0.0)) - float(combat.get("engagement", {}).get("min_retreat_distance", 0.0)) * scale) < 0.001
		and absf(float(scaled.get("engagement", {}).get("target_scan_los_penalty", 0.0)) - float(combat.get("engagement", {}).get("target_scan_los_penalty", 0.0)) * scale) < 0.001,
		"Pursuit, acquisition (sensor/LOS penalty), and minimum retreat radii scale with k.")
	var base_formations: Dictionary = combat.get("formations", {})
	var scaled_formations: Dictionary = scaled.get("formations", {})
	var formation_scale_ok := absf(float(scaled_formations.get("footprint_clearance", 0.0)) - float(base_formations.get("footprint_clearance", 0.0)) * scale) < 0.001
	for template_id in (base_formations.get("templates", {}) as Dictionary).keys():
		var bt: Dictionary = (base_formations.get("templates", {}) as Dictionary)[template_id]
		var st: Dictionary = (scaled_formations.get("templates", {}) as Dictionary).get(template_id, {})
		for key in ["spacing", "row_spacing"]:
			if absf(float(st.get(key, 0.0)) - float(bt.get(key, 0.0)) * scale) > 0.001:
				formation_scale_ok = false
	_check(formation_scale_ok, "Formation spacing and footprint clearance scale with k.")
	var base_orders: Dictionary = combat.get("orders", {})
	var scaled_orders: Dictionary = scaled.get("orders", {})
	var orders_scale_ok := not base_orders.is_empty()
	for key in ["altitude_sensitivity", "altitude_disc_radius", "altitude_label_pixel_size", "altitude_label_height_offset", "altitude_field_step"]:
		if absf(float(scaled_orders.get(key, 0.0)) - float(base_orders.get(key, 0.0)) * scale) > 0.001:
			orders_scale_ok = false
		if absf(float(combat_k1.get("orders", {}).get(key, 0.0)) - float(base_orders.get(key, 0.0))) > 0.001:
			orders_scale_ok = false
	_check(
		orders_scale_ok
		and absf(float(scaled_orders.get("altitude_drag_threshold_px", 0.0)) - float(base_orders.get("altitude_drag_threshold_px", 0.0))) < 0.001
		and int(scaled_orders.get("altitude_disc_segments", 0)) == int(base_orders.get("altitude_disc_segments", 0)),
		"Altitude order world-space sensitivity/disc/label fields scale by k while screen threshold px and segments stay unscaled."
	)
	var base_ai_cfg: Dictionary = combat.get("ai_commander", {})
	var scaled_ai_cfg: Dictionary = scaled.get("ai_commander", {})
	_check(
		absf(float(scaled_ai_cfg.get("min_vertical_offset", 0.0)) - float(base_ai_cfg.get("min_vertical_offset", 0.0)) * scale) < 0.001
		and int(scaled_ai_cfg.get("evaluation_interval_ticks", 0)) == int(base_ai_cfg.get("evaluation_interval_ticks", 0))
		and absf(float(scaled_ai_cfg.get("climb_band_fraction", 0.0)) - float(base_ai_cfg.get("climb_band_fraction", 0.0))) < 0.001,
		"AI altitude doctrine min_vertical_offset scales by k while interval ticks and fractions stay unscaled."
	)
	var cfg_3d_test: Dictionary = {"simulation": {"obstacles": [{"id": "orb", "position": [10.0, 4.0, -6.0], "radius": 3.0}]}, "orders": base_orders}
	var scaled_3d_test: Dictionary = roster_script.build_engagement_scaled_combat_config(cfg_3d_test, 10.0)
	var orb_pos: Array = scaled_3d_test.get("simulation", {}).get("obstacles", [{}])[0].get("position", [])
	_check(
		orb_pos.size() == 3 and absf(float(orb_pos[0]) - 100.0) < 0.001 and absf(float(orb_pos[1]) - 40.0) < 0.001 and absf(float(orb_pos[2]) + 60.0) < 0.001,
		"3-element obstacle [x, y, z] positions scale all three components by engagement_scale."
	)
	_check(
		roster_script.extract_spawn_points([[5.0, 12.0, -7.0], [-3.0, 9.0]])[0].is_equal_approx(Vector3(5.0, 12.0, -7.0))
		and roster_script.extract_spawn_points([[5.0, 12.0, -7.0], [-3.0, 9.0]])[1].is_equal_approx(Vector3(-3.0, 0.0, 9.0)),
		"Spawn points support additive 3-element [x, y, z] coordinates while 2-element [x, z] spawns default to y=0."
	)
	var base_debug: Dictionary = combat.get("debug", {})
	var scaled_debug: Dictionary = scaled.get("debug", {})
	var debug_ok := true
	for key in ["arc_preview_radius", "armor_tick_scale", "order_marker_radius", "formation_slot_radius"]:
		if absf(float(scaled_debug.get(key, 0.0)) - float(base_debug.get(key, 0.0)) * scale) > 0.001:
			debug_ok = false
	var base_struct_debug: Dictionary = combat.get("structural", {}).get("debug", {})
	var scaled_struct_debug: Dictionary = scaled.get("structural", {}).get("debug", {})
	for key in ["hover_max_distance", "island_marker_radius"]:
		if absf(float(scaled_struct_debug.get(key, 0.0)) - float(base_struct_debug.get(key, 0.0)) * scale) > 0.001:
			debug_ok = false
	_check(debug_ok, "Debug overlay radii and hover pick distance scale with k.")
	_check(
		absf(float(scaled_debug.get("steering_vector_scale", 0.0)) - float(base_debug.get("steering_vector_scale", 0.0))) < 0.001
		and absf(float(scaled_debug.get("steering_direction_scale", 0.0)) - float(base_debug.get("steering_vector_scale", 0.0)) * scale) < 0.001
		and absf(float(combat.get("debug", {}).get("steering_vector_scale", 0.0)) - float(base_debug.get("steering_vector_scale", 0.0))) < 0.001,
		"Velocity arrow multiplier stays unscaled (world velocities already scale by k) while unit steering directions scale by k."
	)
	var base_camera: Dictionary = combat.get("camera", {})
	var scaled_camera: Dictionary = scaled.get("camera", {})
	var camera_ok := absf(float(scaled_camera.get("pitch_min_deg", 0.0)) - float(base_camera.get("pitch_min_deg", 5.0))) < 0.001 \
		and absf(float(scaled_camera.get("pitch_max_deg", 0.0)) - float(base_camera.get("pitch_max_deg", 85.0))) < 0.001 \
		and absf(float(scaled_camera.get("orbit_sensitivity", 0.0)) - float(base_camera.get("orbit_sensitivity", 0.006))) < 0.001 \
		and absf(float(scaled_camera.get("pitch_key_speed_deg", 0.0)) - float(base_camera.get("pitch_key_speed_deg", 60.0))) < 0.001
	for key in ["distance", "min_distance", "max_distance", "far", "bounds_x", "bounds_z", "bounds_margin", "zoom_step_min"]:
		if absf(float(scaled_camera.get(key, 0.0)) - float(base_camera.get(key, 0.0)) * scale) > 0.001:
			camera_ok = false
	_check(camera_ok and absf(float(scaled_camera.get("fov", 0.0)) - float(base_camera.get("fov", 0.0))) < 0.001,
		"Camera distance/far/pan bounds scale with k while FOV stays unchanged.")
	_check(
		scaled.get("structural", {}).get("geometry", {}) == combat.get("structural", {}).get("geometry", {})
		and absf(float(scaled.get("mount_classes", {}).get("turret", {}).get("traversal_deg_per_sec", 0.0)) - float(combat.get("mount_classes", {}).get("turret", {}).get("traversal_deg_per_sec", 0.0))) < 0.001
		and absf(float(scaled.get("structural", {}).get("detachment", {}).get("separation_spin_rad_per_sec", 0.0)) - float(combat.get("structural", {}).get("detachment", {}).get("separation_spin_rad_per_sec", 0.0))) < 0.001,
		"Structural ray ranges, mount turn rates (and gimbal limits), and spin rates stay unscaled."
	)
	# Ship stats: spatial outputs scale, turn rate and geometry stay hull-local.
	var carrier_hull: Dictionary = _hull_by_id(hulls, "pennant_carrier")
	var carrier_blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components)
	var carrier_design = ShipDesignScript.from_dict(carrier_blueprint, shipbuilding)
	var base_stats: Dictionary = ShipCalculatorScript.calculate_design(carrier_hull, carrier_design, components, combat, shipbuilding)
	var scaled_stats: Dictionary = ShipCalculatorScript.calculate_design(carrier_hull, carrier_design, components, scaled, shipbuilding)
	var base_weapon_range := float(base_stats.get("max_weapon_range", 0.0))
	var base_weapons: Array = base_stats.get("weapons", [])
	var scaled_weapons: Array = scaled_stats.get("weapons", [])
	var projectile_ok := not base_weapons.is_empty() and not scaled_weapons.is_empty()
	if projectile_ok:
		projectile_ok = absf(float(scaled_weapons[0].get("projectile_speed", 0.0)) - float(base_weapons[0].get("projectile_speed", 0.0)) * scale) < 0.01
	_check(
		absf(float(scaled_stats.get("max_speed", 0.0)) - float(base_stats.get("max_speed", 0.0)) * scale) < 0.01
		and absf(float(scaled_stats.get("sensor_range", 0.0)) - float(base_stats.get("sensor_range", 0.0)) * scale) < 0.01
		and absf(float(scaled_stats.get("max_weapon_range", 0.0)) - base_weapon_range * scale) < 0.01
		and absf(float(scaled_stats.get("turn_rate", 0.0)) - float(base_stats.get("turn_rate", 0.0))) < 0.001
		and projectile_ok
		and absf(float(scaled_stats.get("mass", 0.0)) - float(base_stats.get("mass", 0.0))) < 0.001
		and carrier_blueprint.get("nodes", []) == carrier_design.nodes.map(func(node): return node)
		and is_equal_approx(float(carrier_hull.get("dimensions", {}).get("length", 0.0)), 198.0),
		"Ship stats scale weapon range/projectile speed/max speed/sensor by k; turn rate, mass, and 198 m hull geometry stay unscaled."
	)
	_check(
		absf(float(base_stats.get("max_speed", 0.0)) - 1.4967) < 0.05 and float(carrier_hull.get("thrust_multiplier", 1.0)) > 1.0,
		"Pennant carrier thrust adjustment puts stock base speed at ~1.5 u/s before the engagement scale."
	)

func _run_roster_formula_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	await process_frame
	var hull_lookup: Dictionary = {}
	var hull_defaults: Dictionary = {}
	for raw_hull in hulls:
		var hull: Dictionary = raw_hull
		var hull_id := str(hull.get("id", ""))
		hull_lookup[hull_id] = hull
		hull_defaults[hull_id] = str(hull.get("default_name", hull.get("name", hull_id)))
	var base_dir := ProjectSettings.globalize_path("res://.userdata")
	if not DirAccess.dir_exists_absolute(base_dir):
		DirAccess.make_dir_recursive_absolute(base_dir)
	var prefix := "res://.userdata/formula_roster_"
	var temp_paths := [prefix + "designs.json", prefix + "fleets.json", prefix + "legacy.json", prefix + "session.json"]
	for path in temp_paths:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))
	var roster_script = load("res://scripts/core/roster_store.gd")
	var store = roster_script.new()
	store.configure_storage(temp_paths[0], temp_paths[1], temp_paths[2], temp_paths[3])

	# Stock data
	_check(store.stock_designs.size() == 6, "RosterStore loads six stock designs from data.")
	var stock_designs_ok := true
	for record in store.stock_designs:
		var stock_id := str(record.get("id", ""))
		var stock_hull := str(record.get("hull_class", ""))
		var stock_blueprint: Dictionary = record.get("blueprint", {}) if record.get("blueprint", {}) is Dictionary else {}
		if not bool(record.get("is_stock", false)) or str(record.get("name", "")).is_empty() or not hull_lookup.has(stock_hull) or (stock_blueprint.get("nodes", []) as Array).is_empty() or not store.has_design(stock_id):
			stock_designs_ok = false
	_check(stock_designs_ok, "Stock designs are read-only records tied to existing hull classes with graph blueprints.")
	var stock_fleet_sizes := {}
	var stock_fleets_ok: bool = not store.stock_fleets.is_empty()
	for fleet in store.stock_fleets:
		var slot_count := int(fleet.get("slot_count", 0))
		stock_fleet_sizes[slot_count] = true
		var slots: Array = fleet.get("slots", [])
		if not bool(fleet.get("is_stock", false)) or slots.size() != slot_count:
			stock_fleets_ok = false
		for raw_slot in slots:
			if raw_slot == null or not store.is_stock_design(str(raw_slot)):
				stock_fleets_ok = false
	_check(stock_fleet_sizes.has(2) and stock_fleet_sizes.has(3) and stock_fleet_sizes.has(4), "Stock fleets ship at least one read-only fleet per supported mode size (2, 3, 4).")
	_check(stock_fleets_ok, "Stock fleets are read-only and composed exclusively of stock designs.")

	# Arena / mode data
	var arena: Dictionary = store.get_default_arena()
	var supported_sizes: Array = store.supported_mode_sizes()
	_check(
		supported_sizes.size() == 3 and int(supported_sizes[0]) == 2 and int(supported_sizes[1]) == 3 and int(supported_sizes[2]) == 4,
		"Mode sizes are derived from arena data as [2, 3, 4]."
	)
	_check(bool(roster_script.validate_spawn_layouts(arena, [2, 3, 4]).get("valid", false)), "Arena data provides valid spawn layouts for 2v2, 3v3, and 4v4.")
	var symmetric_layouts_ok := true
	for size in [2, 3, 4]:
		var layout: Dictionary = roster_script.extract_spawn_layout(arena, int(size))
		var blue: Array = layout.get("blue", [])
		var red: Array = layout.get("red", [])
		if blue.size() != int(size) or red.size() != int(size):
			symmetric_layouts_ok = false
			continue
		if not is_equal_approx(float(layout.get("blue_yaw_deg", -1.0)), 0.0) or not is_equal_approx(float(layout.get("red_yaw_deg", -1.0)), 180.0):
			symmetric_layouts_ok = false
		for point in blue:
			var mirrored := Vector3(-(point as Vector3).x, 0.0, -(point as Vector3).z)
			var found := false
			for red_point in red:
				if mirrored.distance_to(red_point as Vector3) < 0.001:
					found = true
					break
			if not found:
				symmetric_layouts_ok = false
	_check(symmetric_layouts_ok, "Each spawn layout provides exactly N positions per team with half-turn symmetry and opposing yaws.")

	# Legacy v2 -> v3 migration
	var legacy_source_kestrel: Dictionary = (store.get_design_record("stock_kestrel_corvette").get("blueprint", {}) as Dictionary).duplicate(true)
	var legacy_source_bastion: Dictionary = (store.get_design_record("stock_bastion_frigate").get("blueprint", {}) as Dictionary).duplicate(true)
	var legacy_payload := {
		"version": 2,
		"designs": {
			"bastion_frigate": {"design_id": "legacy_bastion", "name": "Old Bastion", "blueprint": legacy_source_bastion.duplicate(true)},
			"kestrel_corvette": {"design_id": "legacy_kestrel", "name": "", "blueprint": legacy_source_kestrel.duplicate(true)}
		}
	}
	var migrated: Array = roster_script.migrate_legacy_payload(legacy_payload, shipbuilding, hull_defaults, "2026-01-02T00:00:00Z")
	_check(
		migrated.size() == 2
		and str((migrated[0] as Dictionary).get("id", "")) == "migrated_bastion_frigate"
		and str((migrated[1] as Dictionary).get("id", "")) == "migrated_kestrel_corvette"
		and not bool((migrated[0] as Dictionary).get("is_stock", true))
		and not bool((migrated[1] as Dictionary).get("is_stock", true)),
		"Legacy v2 migration produces deterministic non-stock design records sorted by hull."
	)
	_check(
		str((migrated[0] as Dictionary).get("name", "")) == "Old Bastion"
		and str((migrated[1] as Dictionary).get("name", "")) == str(hull_defaults.get("kestrel_corvette", ""))
		and str((migrated[0] as Dictionary).get("created_at", "")) == "2026-01-02T00:00:00Z",
		"Legacy migration preserves custom names and assigns the hull default name when unnamed."
	)
	var migration_lossless := true
	for index in range(2):
		var hull_key := "bastion_frigate" if index == 0 else "kestrel_corvette"
		var source_blueprint: Dictionary = legacy_payload["designs"][hull_key]["blueprint"]
		var migrated_blueprint: Dictionary = (migrated[index] as Dictionary).get("blueprint", {})
		for key in ["nodes", "edges", "panels", "modules", "fatigue"]:
			if migrated_blueprint.get(key) != source_blueprint.get(key):
				migration_lossless = false
	_check(migration_lossless, "Legacy v2 blueprints migrate losslessly (nodes, edges, panels, modules, fatigue).")

	var legacy_written_text := JSON.stringify(legacy_payload, "\t")
	var legacy_file := FileAccess.open(temp_paths[2], FileAccess.WRITE)
	if legacy_file != null:
		legacy_file.store_string(legacy_written_text)
		legacy_file.close()
	store.reload_all()
	var first_pass_ids: Array[String] = []
	for raw_design in store.user_designs:
		first_pass_ids.append(str((raw_design as Dictionary).get("id", "")))
	var legacy_text_after := FileAccess.get_file_as_string(temp_paths[2])
	_check(
		store.migrated_from_legacy
		and FileAccess.file_exists(temp_paths[0])
		and first_pass_ids == ["migrated_bastion_frigate", "migrated_kestrel_corvette"]
		and FileAccess.file_exists(temp_paths[2])
		and legacy_text_after == legacy_written_text,
		"First load migrates shipyard_designs.json into designs.json and leaves the legacy file untouched."
	)
	store.reload_all()
	var second_pass_ids: Array[String] = []
	for raw_design in store.user_designs:
		second_pass_ids.append(str((raw_design as Dictionary).get("id", "")))
	_check(
		not store.migrated_from_legacy
		and second_pass_ids == first_pass_ids
		and store.user_designs.size() == 2,
		"Repeated reloads do not duplicate migrated designs (idempotent migration)."
	)

	# Design CRUD, ID stability, copy-on-write
	var source_record: Dictionary = store.create_design("bastion_frigate", "Formula Source", {}, "stock_bastion_frigate")
	var source_id := str(source_record.get("id", ""))
	_check(
		not source_id.is_empty() and not bool(source_record.get("is_stock", true))
		and store.has_design(source_id) and not store.is_stock_design(source_id),
		"New design created from a stock template gets a fresh non-stock ID."
	)
	var source_blueprint_before := JSON.stringify(store.get_design_record(source_id).get("blueprint", {}), "")
	_check(
		store.rename_design(source_id, "Formula Renamed")
		and str(store.get_design_record(source_id).get("id", "")) == source_id
		and str(store.get_design_record(source_id).get("name", "")) == "Formula Renamed",
		"Renaming a design keeps its immutable ID."
	)
	var source_fleet: Dictionary = store.create_fleet("Formula Fleet", 2)
	var source_fleet_id := str(source_fleet.get("id", ""))
	store.update_fleet_record(source_fleet_id, {"name": "Formula Fleet", "slots": [source_id, null]})
	_check(
		str((store.get_fleet_record(source_fleet_id).get("slots", []) as Array)[0]) == source_id
		and roster_script.referencing_fleets(source_id, store.all_fleets()).size() == 1,
		"Fleets reference designs by stable ID and renames keep the reference valid."
	)
	var copy_record: Dictionary = store.duplicate_design(source_id, "Formula Copy")
	var copy_id := str(copy_record.get("id", ""))
	_check(
		copy_id != source_id and not copy_id.is_empty() and not store.is_stock_design(copy_id)
		and str((store.get_fleet_record(source_fleet_id).get("slots", []) as Array)[0]) == source_id
		and roster_script.referencing_fleets(copy_id, store.all_fleets()).is_empty(),
		"Duplicating a referenced design creates a new design and leaves fleet references on the source."
	)
	var copy_model = store.get_design_model(copy_id)
	copy_model.name = "Formula Copy Edited"
	copy_model.panels.pop_back()
	store.update_design_model(copy_id, copy_model)
	var source_after_copy_edit: Dictionary = store.get_design_record(source_id)
	var copy_after_edit: Dictionary = store.get_design_record(copy_id)
	var stock_panels := ((store.get_design_record("stock_bastion_frigate").get("blueprint", {}) as Dictionary).get("panels", []) as Array).size()
	var source_panels := ((source_after_copy_edit.get("blueprint", {}) as Dictionary).get("panels", []) as Array).size()
	var copy_panels := ((copy_after_edit.get("blueprint", {}) as Dictionary).get("panels", []) as Array).size()
	_check(
		JSON.stringify(source_after_copy_edit.get("blueprint", {}), "") == source_blueprint_before
		and source_panels == stock_panels
		and copy_panels == source_panels - 1
		and str(copy_after_edit.get("name", "")) == "Formula Copy Edited",
		"Copy-on-write: editing a duplicated design never mutates the source blueprint or its fleet's ship."
	)

	# Deletion policy
	var blocked_delete: Dictionary = store.delete_design(source_id)
	_check(
		not bool(blocked_delete.get("ok", true)) and bool(blocked_delete.get("blocked", false))
		and roster_script.referencing_fleets(source_id, store.all_fleets()).size() == 1
		and store.has_design(source_id),
		"Deleting a design referenced by a fleet is blocked and reports the referencing fleets."
	)
	var removed: Dictionary = store.delete_design_and_remove_from_fleets(source_id)
	var fleet_after_removal: Dictionary = store.get_fleet_record(source_fleet_id)
	_check(
		bool(removed.get("ok", false)) and not store.has_design(source_id)
		and (removed.get("changed_fleets", []) as Array).has("Formula Fleet")
		and (fleet_after_removal.get("slots", []) as Array)[0] == null,
		"Remove-from-fleets-and-delete clears referencing slots and deletes the design."
	)
	var copy_delete: Dictionary = store.delete_design(copy_id)
	_check(bool(copy_delete.get("ok", false)) and not store.has_design(copy_id), "Unreferenced designs delete cleanly.")
	var stock_delete: Dictionary = store.delete_design("stock_bastion_frigate")
	var stock_model = store.get_design_model("stock_bastion_frigate")
	stock_model.name = "Hacked Stock"
	_check(
		not bool(stock_delete.get("ok", true)) and bool(stock_delete.get("blocked", false))
		and not store.update_design_model("stock_bastion_frigate", stock_model)
		and not store.rename_design("stock_bastion_frigate", "Renamed Stock")
		and str(store.get_design_record("stock_bastion_frigate").get("name", "")) == "Bastion Line Cruiser",
		"Stock designs reject rename, edit, and delete."
	)
	var duplicated_stock_design: Dictionary = store.duplicate_design("stock_bastion_frigate", "Formula Stock Copy")
	var duplicated_stock_tags: Array = duplicated_stock_design.get("tags", [])
	_check(
		not bool(duplicated_stock_design.get("is_stock", true))
		and not duplicated_stock_tags.has("stock")
		and not str(duplicated_stock_design.get("notes", "")).begins_with("Read-only stock design"),
		"Duplicating a stock design removes stock-only metadata while preserving its blueprint template."
	)
	var stock_fleet_delete: Dictionary = store.delete_fleet("stock_fleet_2_picket")
	var duplicated_stock_fleet: Dictionary = store.duplicate_fleet("stock_fleet_2_picket", "Formula Picket")
	_check(
		not bool(stock_fleet_delete.get("ok", true)) and bool(stock_fleet_delete.get("blocked", false))
		and not store.update_fleet_record("stock_fleet_2_picket", {"name": "Changed"})
		and not duplicated_stock_fleet.is_empty()
		and not bool(duplicated_stock_fleet.get("is_stock", true)),
		"Stock fleets reject edit/delete but can be duplicated into editable fleets."
	)

	# Fleet validation
	var empty_fleet: Dictionary = store.create_fleet("Formula Empty", 2)
	var empty_id := str(empty_fleet.get("id", ""))
	var empty_result: Dictionary = store.validate_fleet(empty_id)
	_check(
		not bool(empty_result.get("valid", true)) and (empty_result.get("blocking_errors", []) as Array).size() == 2,
		"Fleet validation reports both empty slots as blocking."
	)
	_check(store.create_fleet("Formula Invalid Size", 5).is_empty(), "Fleet creation rejects unsupported mode sizes.")

	var valid_fleet: Dictionary = store.create_fleet("Formula Line", 2)
	var valid_id := str(valid_fleet.get("id", ""))
	store.update_fleet_record(valid_id, {"name": "Formula Line", "slots": ["stock_kestrel_corvette", "stock_bastion_frigate"]})
	var valid_result: Dictionary = store.validate_fleet(valid_id)
	_check(
		bool(valid_result.get("valid", false))
		and (valid_result.get("blocking_errors", []) as Array).is_empty()
		and int(valid_result.get("mode_size", 0)) == 2,
		"A fully populated fleet of valid stock designs passes validation."
	)
	store.update_fleet_record(valid_id, {"name": "Formula Line", "slots": ["stock_kestrel_corvette", "ghost_design_999"]})
	var missing_result: Dictionary = store.validate_fleet(valid_id)
	_check(
		not bool(missing_result.get("valid", true))
		and _validation_has_error({"errors": missing_result.get("blocking_errors", [])}, "missing design"),
		"A fleet slot referencing a missing design ID is blocked with a visible error."
	)
	var duplicate_fleet: Dictionary = store.create_fleet("Formula Twins", 2)
	var duplicate_id := str(duplicate_fleet.get("id", ""))
	store.update_fleet_record(duplicate_id, {"name": "Formula Twins", "slots": ["stock_bastion_frigate", "stock_bastion_frigate"]})
	_check(bool(store.validate_fleet(duplicate_id).get("valid", false)), "Duplicate designs across slots are allowed.")

	var broken_blueprint: Dictionary = BlueprintSerializerScript.create_empty_blueprint("bastion_frigate", shipbuilding)
	var broken_record: Dictionary = store.create_design("bastion_frigate", "Formula Broken", broken_blueprint)
	var broken_id := str(broken_record.get("id", ""))
	var broken_eval: Dictionary = store.get_design_evaluation(broken_id)
	_check(
		not bool(broken_eval.get("validation", {}).get("valid", true))
		and _validation_has_error({"errors": broken_eval.get("validation", {}).get("errors", [])}, "No engines installed"),
		"Core-only skeleton design is blocked by graph validation."
	)
	store.update_fleet_record(empty_id, {"name": "Formula Empty", "slots": ["stock_kestrel_corvette", broken_id]})
	var broken_fleet_result: Dictionary = store.validate_fleet(empty_id)
	_check(
		not bool(broken_fleet_result.get("valid", true))
		and _validation_has_error({"errors": broken_fleet_result.get("blocking_errors", [])}, "Formula Broken")
		and _validation_has_error({"errors": broken_fleet_result.get("blocking_errors", [])}, "No engines installed"),
		"A blocked design blocks its fleet and names the offending ship."
	)

	var unarmed_model = store.get_design_model("stock_kestrel_corvette")
	var kept_modules: Array[Dictionary] = []
	for module in unarmed_model.modules:
		var module_type := str((module as Dictionary).get("type", ""))
		var component: Dictionary = components.get(module_type, {})
		if str(component.get("category", "")) != "weapon":
			kept_modules.append(module)
	unarmed_model.modules = kept_modules
	var kept_module_ids: Dictionary = {}
	for module in kept_modules:
		kept_module_ids[str((module as Dictionary).get("id", ""))] = true
	var kept_links: Array[Dictionary] = []
	for raw_link in unarmed_model.links:
		var link: Dictionary = raw_link
		if kept_module_ids.has(str(link.get("from_part", ""))) and kept_module_ids.has(str(link.get("to_part", ""))):
			kept_links.append(link)
	unarmed_model.links = kept_links
	var unarmed_record: Dictionary = store.create_design_from_model(unarmed_model, "Formula Unarmed")
	var unarmed_id := str(unarmed_record.get("id", ""))
	var unarmed_validation: Dictionary = store.get_design_evaluation(unarmed_id).get("validation", {})
	_check(
		bool(unarmed_validation.get("valid", false)) and (unarmed_validation.get("warnings", []) as Array).size() > 0,
		"Unarmed design stays valid and surfaces warnings instead of blocking."
	)
	var unarmed_fleet: Dictionary = store.create_fleet("Formula Unarmed Fleet", 2)
	var unarmed_fleet_id := str(unarmed_fleet.get("id", ""))
	store.update_fleet_record(unarmed_fleet_id, {"name": "Formula Unarmed Fleet", "slots": [unarmed_id, unarmed_id]})
	var unarmed_fleet_validation: Dictionary = store.validate_fleet(unarmed_fleet_id)
	_check(
		bool(unarmed_fleet_validation.get("valid", false))
		and _validation_has_error({"errors": unarmed_fleet_validation.get("warnings", [])}, "no weapon-bearing ships"),
		"No-weapon warnings surface in fleet validation without blocking deployment."
	)

	# Fleet summary aggregation
	store.update_fleet_record(valid_id, {"name": "Formula Line", "slots": ["stock_kestrel_corvette", "stock_bastion_frigate"]})
	var summary: Dictionary = store.get_fleet_summary(valid_id)
	var kestrel_stats: Dictionary = store.get_design_evaluation("stock_kestrel_corvette").get("stats", {})
	var bastion_stats: Dictionary = store.get_design_evaluation("stock_bastion_frigate").get("stats", {})
	_check(
		absf(float(summary.get("total_mass", 0.0)) - (float(kestrel_stats.get("mass", 0.0)) + float(bastion_stats.get("mass", 0.0)))) < 0.001
		and int(summary.get("total_cost", 0)) == int(kestrel_stats.get("cost", 0)) + int(bastion_stats.get("cost", 0))
		and absf(float(summary.get("total_dps", 0.0)) - (float(kestrel_stats.get("weapon_dps", 0.0)) + float(bastion_stats.get("weapon_dps", 0.0)))) < 0.001
		and int(summary.get("total_crew", 0)) == int(kestrel_stats.get("crew_used", 0)) + int(bastion_stats.get("crew_used", 0))
		and int(summary.get("ship_count", 0)) == 2,
		"Fleet summary totals mass, cost, DPS, and crew from per-slot ShipCalculator values."
	)

	# Fleet CRUD / ordering
	store.update_fleet_record(valid_id, {"name": "Formula Line", "slots": ["stock_bastion_frigate", "stock_kestrel_corvette"]})
	var reorder_ok := str((store.get_fleet_record(valid_id).get("slots", []) as Array)[0]) == "stock_bastion_frigate"
	var dup_fleet_record: Dictionary = store.duplicate_fleet(valid_id, "Formula Line Copy")
	var dup_fleet_id := str(dup_fleet_record.get("id", ""))
	_check(
		reorder_ok
		and dup_fleet_id != valid_id and not bool(dup_fleet_record.get("is_stock", true))
		and (dup_fleet_record.get("slots", []) as Array)[0] == "stock_bastion_frigate"
		and store.rename_fleet(dup_fleet_id, "Formula Line Copy Renamed")
		and str(store.get_fleet_record(dup_fleet_id).get("id", "")) == dup_fleet_id
		and bool(store.delete_fleet(dup_fleet_id).get("ok", false))
		and not store.has_fleet(dup_fleet_id),
		"Fleet slots reorder by index; duplicate copies references, rename keeps ID, and user fleets delete cleanly."
	)

	# Compare mode
	var comparison: Dictionary = store.compare_designs(["stock_kestrel_corvette", "stock_bastion_frigate", "stock_leviathan_destroyer"])
	var rows_by_key: Dictionary = {}
	for raw_row in comparison.get("rows", []):
		rows_by_key[str((raw_row as Dictionary).get("key", ""))] = raw_row
	var mass_row: Dictionary = rows_by_key.get("mass", {})
	var dps_row: Dictionary = rows_by_key.get("weapon_dps", {})
	var twr_row: Dictionary = rows_by_key.get("twr", {})
	var fore_armor_row: Dictionary = rows_by_key.get("armor_fore", {})
	_check(
		bool(comparison.get("ok", false))
		and (comparison.get("rows", []) as Array).size() >= 13
		and (mass_row.get("deltas", []) as Array).size() == 3
		and float((mass_row.get("deltas", [0.0]) as Array)[1]) > 0.0
		and str((mass_row.get("verdicts", [""]) as Array)[1]) == "worse"
		and not bool(mass_row.get("higher_is_better", true)),
		"Compare deltas highlight higher mass as worse (lower is better)."
	)
	_check(
		float((dps_row.get("deltas", [0.0]) as Array)[1]) > 0.0
		and str((dps_row.get("verdicts", [""]) as Array)[1]) == "better"
		and float((fore_armor_row.get("deltas", [0.0]) as Array)[1]) > 0.0
		and str((fore_armor_row.get("verdicts", [""]) as Array)[1]) == "better"
		and str(comparison.get("direction_note", "")).contains("Lower is better"),
		"Compare deltas highlight higher DPS and armor as better and document stat directions."
	)
	_check(
		float((twr_row.get("deltas", [0.0]) as Array)[1]) < 0.0
		and str((twr_row.get("verdicts", [""]) as Array)[1]) == "worse"
		and bool(twr_row.get("higher_is_better", false))
		and not bool(store.compare_designs(["stock_kestrel_corvette"]).get("ok", true))
		and not bool(store.compare_designs(["stock_kestrel_corvette", "stock_bastion_frigate", "stock_leviathan_destroyer", "stock_kestrel_corvette"]).get("ok", true)),
		"Compare treats lower TWR as worse and accepts only 2-3 designs."
	)

	# Dangling references on load
	var damaged_fleets := {
		"version": 1,
		"next_fleet_number": 2,
		"stock_favorites": [],
		"fleets": [{
			"id": "fleet_0001",
			"name": "Damaged Roster",
			"is_stock": false,
			"slot_count": 2,
			"slots": ["stock_kestrel_corvette", "ghost_design_999"],
			"notes": "",
			"favorite": false,
			"created_at": "2026-01-01T00:00:00Z",
			"updated_at": "2026-01-01T00:00:00Z"
		}]
	}
	var damaged_file := FileAccess.open(temp_paths[1], FileAccess.WRITE)
	if damaged_file != null:
		damaged_file.store_string(JSON.stringify(damaged_fleets, "\t"))
		damaged_file.close()
	store.reload_all()
	var damaged_fleet: Dictionary = store.get_fleet_record("fleet_0001")
	var damaged_validation: Dictionary = store.validate_fleet(damaged_fleet)
	var warning_text := " | ".join(store.load_warnings)
	var deploy_attempt: Dictionary = store.build_battle_config("fleet_0001", "stock_fleet_2_picket")
	_check(
		not damaged_fleet.is_empty()
		and str((damaged_fleet.get("slots", []) as Array)[1]) == "ghost_design_999"
		and warning_text.contains("ghost_design_999")
		and not bool(damaged_validation.get("valid", true))
		and _validation_has_error({"errors": damaged_validation.get("blocking_errors", [])}, "ghost_design_999")
		and not bool(deploy_attempt.get("ok", true)),
		"Dangling fleet references load visibly invalid, warn on load, and block deployment."
	)
	var quick: Dictionary = store.get_quick_battle_config()
	_check(
		bool(quick.get("ok", false)) and bool(quick.get("quick_battle", false))
		and int(quick.get("mode_size", 0)) >= 2
		and str(quick.get("player_fleet_id", "")) != str(quick.get("enemy_fleet_id", "")),
		"Quick Battle config resolves distinct stock fleets for the default mode size."
	)
	_run_test_loop_formula_checks(hulls, components, combat, shipbuilding, store, temp_paths)

	store.free()
	for path in temp_paths:
		if FileAccess.file_exists(str(path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(path)))
	_finish()

func _run_test_loop_formula_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary, store, temp_paths: Array) -> void:
	var roster_script = load("res://scripts/core/roster_store.gd")
	var stat_preview_script = load("res://scripts/shipbuilding/stat_change_preview.gd")
	var mass_up: Dictionary = roster_script.compare_delta("mass", 50.0, 54.5)
	var cost_up: Dictionary = roster_script.compare_delta("cost", 1000.0, 1200.0)
	var crew_up: Dictionary = roster_script.compare_delta("crew_used", 4.0, 6.0)
	var power_up: Dictionary = roster_script.compare_delta("power_balance", 10.0, 20.0)
	var delta_v_down: Dictionary = roster_script.compare_delta("delta_v", 5000.0, 4900.0)
	var dps_up: Dictionary = roster_script.compare_delta("weapon_dps", 30.0, 42.0)
	var unchanged: Dictionary = roster_script.compare_delta("delta_v", 5000.0, 5000.0)
	_check(
		is_equal_approx(float(mass_up.get("delta", 0.0)), 4.5)
		and bool(mass_up.get("higher_is_better", true)) == false and str(mass_up.get("verdict", "")) == "worse"
		and float(cost_up.get("delta", 0.0)) > 0.0 and str(cost_up.get("verdict", "")) == "worse"
		and float(crew_up.get("delta", 0.0)) > 0.0 and str(crew_up.get("verdict", "")) == "worse"
		and float(power_up.get("delta", 0.0)) > 0.0 and str(power_up.get("verdict", "")) == "better"
		and float(delta_v_down.get("delta", 0.0)) < 0.0 and str(delta_v_down.get("verdict", "")) == "worse"
		and float(dps_up.get("delta", 0.0)) > 0.0 and str(dps_up.get("verdict", "")) == "better"
		and str(unchanged.get("verdict", "")) == "even",
		"Compare deltas are direction-aware for lower-is-better mass/cost/crew and higher-is-better power, delta-v, and DPS."
	)

	var starter_doc = _load_json("res://data/starter_templates.json")
	var starter_tabs: Array = starter_doc.get("tabs", []) if starter_doc is Dictionary else []
	var expected_tab_ids := ["skeleton", "stock", "user", "empty"]
	var starter_tabs_ok: bool = starter_tabs.size() == 4 and starter_doc is Dictionary and str(starter_doc.get("default_tab", "")) == "skeleton"
	for index in range(mini(starter_tabs.size(), expected_tab_ids.size())):
		var tab: Dictionary = starter_tabs[index]
		if (
			str(tab.get("id", "")) != str(expected_tab_ids[index])
			or str(tab.get("kind", "")) != str(expected_tab_ids[index])
			or str(tab.get("label", "")).is_empty()
			or str(tab.get("description", "")).is_empty()
		):
			starter_tabs_ok = false
	_check(
		starter_tabs_ok,
		"Starter template data defines Class Skeleton, Stock Ship, Your Design, and Empty with Class Skeleton as the default."
	)

	var arena_id: String = store.get_default_arena_id()
	var test_layout: Dictionary = store.get_test_sortie_spawn_layout(arena_id)
	var test_blue: Array = test_layout.get("blue", [])
	var test_red: Array = test_layout.get("red", [])
	var supported_test_sizes: Array = store.supported_mode_sizes()
	_check(
		test_blue.size() == 1 and test_red.size() == 1
		and (test_blue[0] as Vector3).distance_to(Vector3(0.0, 0.0, 28.0)) < 0.001
		and (test_red[0] as Vector3).distance_to(Vector3(0.0, 0.0, -28.0)) < 0.001
		and is_equal_approx(float(test_layout.get("blue_yaw_deg", -1.0)), 0.0)
		and is_equal_approx(float(test_layout.get("red_yaw_deg", -1.0)), 180.0)
		and not supported_test_sizes.has(1),
		"Test Sortie uses a dedicated one-ship-per-side spawn layout without adding 1v1 to supported fleet modes."
	)

	var preview_before := {
		"mass": 48.2,
		"cost": 3200.0,
		"power_generated": 100.0,
		"power_used": 70.0,
		"power_balance": 30.0,
		"delta_v": 5000.0,
		"weapon_dps": 40.0,
		"crew_used": 3.0,
		"crew_capacity": 10.0
	}
	var preview_after := {
		"mass": 52.7,
		"cost": 3800.0,
		"power_generated": 100.0,
		"power_used": 96.0,
		"power_balance": 4.0,
		"delta_v": 4800.0,
		"weapon_dps": 60.0,
		"crew_used": 5.0,
		"crew_capacity": 10.0
	}
	var weapon_delta: Dictionary = stat_preview_script.build_from_stats(preview_before, preview_after, true)
	var row_by_key: Dictionary = {}
	for raw_row in weapon_delta.get("rows", []):
		if raw_row is Dictionary:
			row_by_key[str((raw_row as Dictionary).get("key", ""))] = raw_row
	var mass_row: Dictionary = row_by_key.get("mass", {})
	var cost_row: Dictionary = row_by_key.get("cost", {})
	var power_row: Dictionary = row_by_key.get("power_balance", {})
	var delta_v_row: Dictionary = row_by_key.get("delta_v", {})
	var dps_row: Dictionary = row_by_key.get("weapon_dps", {})
	var crew_row: Dictionary = row_by_key.get("crew_used", {})
	_check(
		bool(weapon_delta.get("ok", false)) and row_by_key.size() == 6
		and is_equal_approx(float(mass_row.get("delta", 0.0)), 4.5) and str(mass_row.get("verdict", "")) == "worse"
		and is_equal_approx(float(cost_row.get("delta", 0.0)), 600.0) and str(cost_row.get("verdict", "")) == "worse"
		and is_equal_approx(float(power_row.get("delta", 0.0)), -26.0) and str(power_row.get("verdict", "")) == "worse"
		and is_equal_approx(float(delta_v_row.get("delta", 0.0)), -200.0) and str(delta_v_row.get("verdict", "")) == "worse"
		and is_equal_approx(float(dps_row.get("delta", 0.0)), 20.0) and str(dps_row.get("verdict", "")) == "better"
		and is_equal_approx(float(crew_row.get("delta", 0.0)), 2.0) and str(crew_row.get("verdict", "")) == "worse"
		and str(mass_row.get("display_text", "")) == "48.2 t \u2192 52.7 t (+4.5 t)"
		and str(cost_row.get("display_text", "")) == "3200 cr \u2192 3800 cr (+600 cr)",
		"Weapon placement preview computes mass, cost, power margin, delta-v, DPS, and crew deltas with signed display values and compare verdicts."
	)
	_check(
		bool(weapon_delta.get("power_warning_crossed", false))
		and str(weapon_delta.get("power_state_before", "")) == "ok"
		and str(weapon_delta.get("power_state_after", "")) == "warning",
		"Stat preview flags a placement that crosses the power-margin warning threshold."
	)
	var nonweapon_delta: Dictionary = stat_preview_script.build_from_stats(preview_before, preview_after, false)
	_check(
		bool(nonweapon_delta.get("ok", false)) and (nonweapon_delta.get("rows", []) as Array).size() == 5
		and not (nonweapon_delta.get("rows", []) as Array).any(func(row): return str((row as Dictionary).get("key", "")) == "weapon_dps"),
		"Non-weapon placement preview omits the DPS row."
	)
	_check(
		stat_preview_script.power_threshold_state({"power_generated": 100.0, "power_used": 101.0, "power_balance": -1.0}) == "overload"
		and stat_preview_script.power_threshold_state({"power_generated": 100.0, "power_used": 96.0, "power_balance": 4.0}) == "warning"
		and stat_preview_script.power_threshold_state({"power_generated": 100.0, "power_used": 70.0, "power_balance": 30.0}) == "ok",
		"Power-margin preview distinguishes normal, warning, and overload states."
	)

	var hull_map: Dictionary = {}
	for raw_hull in hulls:
		var hull_record: Dictionary = raw_hull
		hull_map[str(hull_record.get("id", ""))] = hull_record
	var compile_options := {
		"config": shipbuilding,
		"components": components,
		"combat_config": combat,
		"hulls": hull_map
	}
	var preview_source := {
		"version": BlueprintSerializerScript.CURRENT_VERSION,
		"hull_class": "bastion_frigate",
		"grid_unit": float(shipbuilding.get("grid_unit", 0.5)),
		"nodes": [
			{"id": "core", "pos": [0.0, 0.0, 0.0]},
			{"id": "n1", "pos": [2.0, 0.0, 0.0]}
		],
		"edges": [],
		"panels": [],
		"modules": [],
		"links": [],
		"fatigue": {}
	}
	var preview_source_before: String = JSON.stringify(preview_source)
	var node_part: PartDefinition = PartCatalogScript.make_node_definition(shipbuilding)
	var girder_part: PartDefinition = PartCatalogScript.get_part("girder:keel_beam", shipbuilding, components)
	var valid_candidate = PlacementRuleEngineScript.evaluate(preview_source, girder_part, {
		"action": "add_edge",
		"anchor_id": "core",
		"end_node_id": "n1",
		"material_id": "steel",
		"girder_type": "keel_beam"
	}, shipbuilding, components)
	var computed_preview: Dictionary = stat_preview_script.compute(preview_source, valid_candidate, compile_options)
	var computed_rows: Dictionary = {}
	for raw_row in computed_preview.get("rows", []):
		if raw_row is Dictionary:
			computed_rows[str((raw_row as Dictionary).get("key", ""))] = raw_row
	var computed_mass: Dictionary = computed_rows.get("mass", {})
	var expected_mass_delta := float((computed_preview.get("after_stats", {}) as Dictionary).get("mass", 0.0)) - float((computed_preview.get("before_stats", {}) as Dictionary).get("mass", 0.0))
	var invalid_candidate = PlacementRuleEngineScript.evaluate(preview_source, node_part, {
		"action": "add_node",
		"position": Vector3.ZERO
	}, shipbuilding, components)
	var invalid_preview: Dictionary = stat_preview_script.compute(preview_source, invalid_candidate, compile_options)
	_check(
		bool(computed_preview.get("ok", false)) and bool(valid_candidate.valid)
		and computed_rows.size() == 5
		and is_equal_approx(float(computed_mass.get("delta", 0.0)), expected_mass_delta)
		and expected_mass_delta > 0.0
		and JSON.stringify(preview_source) == preview_source_before
		and not bool(invalid_preview.get("ok", true))
		and (invalid_preview.get("rows", []) as Array).is_empty(),
		"Stat preview consumes a live placement candidate through BlueprintCompiler without mutating the source blueprint, and returns no rows for rejected candidates."
	)

	store.remember_test_matchup("stock_kestrel_corvette", "stock_leviathan_destroyer", arena_id)
	store.set_ui_sound_enabled(false)
	store.set_ui_sound_volume_db(-17.5)
	var session_exists := FileAccess.file_exists(str(temp_paths[3]))
	var session_payload = JSON.parse_string(FileAccess.get_file_as_string(str(temp_paths[3]))) if session_exists else null
	var session_dict: Dictionary = session_payload if session_payload is Dictionary else {}
	var raw_matchup: Dictionary = session_dict.get("last_test_matchup", {}) if session_dict.get("last_test_matchup", {}) is Dictionary else {}
	store.reload_all()
	var restored_matchup: Dictionary = store.get_last_test_matchup()
	var restored_session_ok: bool = (
		session_exists
		and str(raw_matchup.get("player_design_id", "")) == "stock_kestrel_corvette"
		and str(raw_matchup.get("enemy_design_id", "")) == "stock_leviathan_destroyer"
		and str(raw_matchup.get("arena_id", "")) == arena_id
		and str(restored_matchup.get("player_design_id", "")) == "stock_kestrel_corvette"
		and str(restored_matchup.get("enemy_design_id", "")) == "stock_leviathan_destroyer"
		and str(restored_matchup.get("arena_id", "")) == arena_id
		and not store.get_ui_sound_enabled()
		and is_equal_approx(store.get_ui_sound_volume_db(), -17.5)
	)
	_check(restored_session_ok, "Last Test Sortie matchup and UI sound settings persist through session.json and reload intact.")
	store.set_ui_sound_volume_db(-999.0)
	var clamped_low := is_equal_approx(store.get_ui_sound_volume_db(), -40.0)
	store.set_ui_sound_volume_db(99.0)
	var clamped_high := is_equal_approx(store.get_ui_sound_volume_db(), 0.0)
	_check(clamped_low and clamped_high, "UI sound volume settings clamp to the supported -40 dB to 0 dB range.")


func _run_seal_vent_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var cfg: Dictionary = DamageControlFixtureScript.combat_config_from(combat)
	var hull: Dictionary = _hull_by_id(hulls, "bastion_frigate")
	var inst: Dictionary = DamageControlFixtureScript.build_state_with(hull, components, shipbuilding, cfg, false)
	var state: Dictionary = inst["state"]
	var hangar_id: String = DamageControlFixtureScript.hangar_compartment(state)
	DamageControlFixtureScript.scripted_hangar_incident(state, 1)
	var rejected: Dictionary = DamageControlSystemScript.vent_section(state, hangar_id, {"tick": 2})
	var comp: Dictionary = state["compartments"]["compartments"][hangar_id]
	comp["forced_vent"] = true
	comp["forced_vent_area"] = 0.22
	PressureSystemScript.evaluate_topology(state, {"tick": 3})
	var sticky_ok := float(comp.get("external_open_area", 0.0)) >= 0.22 - 0.0001
	var sealed := DamageControlSystemScript.seal_section(state, hangar_id, {"tick": 4})
	_check(not bool(rejected.get("changed", true)) and str(rejected.get("reason", "")) == "no_vent_hatch"
		and sticky_ok and bool(sealed.get("changed", false)),
		"Seal/vent smoke: vent without hatch rejected, forced vent survives topology re-eval, seal closes intact boundaries.")
	_check(not DamageControlSystemScript.get_dc_state(state).get("sealed_panels", {}).is_empty(),
		"Seal/vent smoke: sealed boundaries are recorded as runtime-only damage-control state.")
	var unsealed: Dictionary = DamageControlSystemScript.unseal_section(state, hangar_id, {"tick": 5})
	var transit_restored := true
	for raw_boundary in comp.get("boundaries", []):
		if not (raw_boundary is Dictionary):
			continue
		var neighbor := str((raw_boundary as Dictionary).get("neighbor", ""))
		if neighbor.is_empty() or not state["compartments"]["compartments"].has(neighbor):
			continue
		if DamageControlSystemScript.zone_distance(state, hangar_id, neighbor) < 0:
			transit_restored = false
	_check(bool(unsealed.get("changed", false)) and DamageControlSystemScript.get_dc_state(state).get("sealed_panels", {}).is_empty() and transit_restored,
		"Seal/vent smoke: unseal restores gas exchange and crew/DC transit through the section.")

func _run_argus_hull_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	# --- Capital / carrier-ready hull (data + generated layout) -------------
	var hull: Dictionary = _hull_by_id(hulls, "argus_dreadnought")
	var budget: Dictionary = shipbuilding.get("hull_budgets", {}).get("argus_dreadnought", {})
	var dimensions: Dictionary = hull.get("dimensions", {})
	_check(
		not hull.is_empty()
		and str(hull.get("role", "")).to_lower().contains("capital")
		and float(dimensions.get("length", 0.0)) >= 30.0
		and float(dimensions.get("width", 0.0)) >= 12.0
		and int(hull.get("crew_capacity", 0)) >= 200
		and int(budget.get("max_nodes", 0)) > 0
		and int(budget.get("max_module_slots", 0)) >= 30,
		"Argus hull record declares a capital hull with its graph budget."
	)
	HullTemplateGeneratorScript.last_error = ""
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("argus_dreadnought", components)
	var node_count := (blueprint.get("nodes", []) as Array).size() if not blueprint.is_empty() else 0
	var edge_count := (blueprint.get("edges", []) as Array).size() if not blueprint.is_empty() else 0
	_check(
		not blueprint.is_empty()
		and node_count == int(budget.get("max_nodes", -1))
		and edge_count == int(budget.get("max_edges", -1))
		and (blueprint.get("modules", []) as Array).size() <= int(budget.get("max_module_slots", 0)),
		"Argus template generates a graph inside its declared budget."
	)
	var design = ShipDesignScript.from_dict(blueprint, shipbuilding)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
	var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), shipbuilding, combat, hull, components)
	var topology: Dictionary = state.get("compartments", {})
	var compartments: Dictionary = topology.get("compartments", {})
	var hangar_id := ""
	var hangar_volume := 0.0
	for raw_id in topology.get("order", []):
		var comp_id := str(raw_id)
		var comp: Dictionary = compartments.get(comp_id, {})
		if float(comp.get("volume", 0.0)) > hangar_volume:
			hangar_volume = float(comp.get("volume", 0.0))
			hangar_id = comp_id
	var hangar_module_types: Array[String] = []
	if not hangar_id.is_empty():
		for raw_mid in (compartments.get(hangar_id, {}) as Dictionary).get("module_ids", []):
			var record: Dictionary = (state.get("module_records", {}) as Dictionary).get(str(raw_mid), {})
			hangar_module_types.append(str(record.get("type", "")))
	_check(
		(topology.get("order", []) as Array).size() >= 6
		and hangar_volume >= 400.0
		and hangar_module_types.has("crew_quarters")
		and hangar_module_types.has("vent_hatch")
		and not hangar_module_types.has("fusion_core")
		and not hangar_module_types.has("antimatter_core"),
		"Argus derives sealed compartments with a large hangar bay that holds a crew pool and emergency vent hardware and no reactors."
	)
	# Carrier-readiness seams exist; the strike-craft systems explicitly do not.
	var forbidden_terms := ["fighter", "bomber", "strike_craft", "launch_bay", "launch_tube", "bay_door", "pilot", "flight_deck", "hangar_launch"]
	var carrier_systems: Array[String] = []
	for raw_id in components.keys():
		var component: Dictionary = components[raw_id]
		var haystack := ("%s %s %s" % [str(raw_id), str(component.get("name", "")), str(component.get("category", ""))]).to_lower()
		for term in forbidden_terms:
			if haystack.contains(term):
				carrier_systems.append(str(raw_id))
				break
	_check(carrier_systems.is_empty() and _slot_total(hull) > 0,
		"Catalog contains no strike-craft, launch, or pilot components: the hull is carrier-ready by layout only.")
	# --- Argus stock designs ---------------------------------------------
	var stock_doc = _load_json("res://data/designs_stock.json")
	var stock_entries: Array = (stock_doc as Dictionary).get("designs", []) if stock_doc is Dictionary else []
	var argus_records: Dictionary = {}
	for raw_entry in stock_entries:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		if str(entry.get("hull_class", "")) == "argus_dreadnought":
			argus_records[str(entry.get("id", ""))] = entry
	var stock_ok := true
	var hangar_ok := true
	for design_id in ["stock_argus_carrier", "stock_argus_siege"]:
		if not argus_records.has(design_id):
			stock_ok = false
			hangar_ok = false
			continue
		var stock_design = ShipDesignScript.from_dict((argus_records[design_id] as Dictionary).get("blueprint", {}), shipbuilding)
		var stock_stats: Dictionary = ShipCalculatorScript.calculate_design(hull, stock_design, components, combat, shipbuilding)
		var stock_validation: Dictionary = ShipCalculatorScript.validate_graph(hull, stock_stats, stock_design, shipbuilding)
		var connectivity: Dictionary = stock_stats.get("connectivity", {})
		if not bool(stock_validation.get("valid", false)) \
				or int(connectivity.get("blocked_link_count", -1)) != 0 \
				or int(stock_stats.get("offline_module_count", -1)) != 0 \
				or float(stock_stats.get("delta_v", 0.0)) <= 0.0 \
				or float(stock_stats.get("mass", INF)) > float(budget.get("max_mass", 0.0)) \
				or float(stock_stats.get("cost", INF)) > float(budget.get("max_cost", 0.0)):
			stock_ok = false
		var stock_state: Dictionary = StructuralCombatScript.initialize_state(stock_design, stock_stats.get("load_result", {}), shipbuilding, combat, hull, components)
		var stock_topology: Dictionary = stock_state.get("compartments", {})
		var stock_compartments: Dictionary = stock_topology.get("compartments", {})
		var best_id := ""
		var best_volume := 0.0
		for raw_id in stock_topology.get("order", []):
			var comp_id := str(raw_id)
			var comp: Dictionary = stock_compartments.get(comp_id, {})
			if float(comp.get("volume", 0.0)) > best_volume:
				best_volume = float(comp.get("volume", 0.0))
				best_id = comp_id
		var types: Array[String] = []
		if not best_id.is_empty():
			for raw_mid in (stock_compartments.get(best_id, {}) as Dictionary).get("module_ids", []):
				var record: Dictionary = (stock_state.get("module_records", {}) as Dictionary).get(str(raw_mid), {})
				types.append(str(record.get("type", "")))
		if best_volume < 400.0 or not types.has("crew_quarters") or not types.has("vent_hatch"):
			hangar_ok = false
	_check(stock_ok, "Both Argus stock designs validate, route fully, and stay inside the hull budget.")
	_check(hangar_ok, "Both Argus stock designs keep a large hangar compartment with a crew pool and vent hardware.")


func _run_carrier_hull_checks(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	# --- Twin-pod super-capital carrier (data + generated layout) -----------
	var hull: Dictionary = _hull_by_id(hulls, "pennant_carrier")
	var budget: Dictionary = shipbuilding.get("hull_budgets", {}).get("pennant_carrier", {})
	var dimensions: Dictionary = hull.get("dimensions", {})
	var presentation: Dictionary = hull.get("presentation", {})
	var camera_overrides: Dictionary = presentation.get("camera", {}) if presentation.get("camera", {}) is Dictionary else {}
	_check(
		not hull.is_empty()
		and str(hull.get("role", "")).to_lower().contains("super-capital")
		and float(dimensions.get("length", 0.0)) >= 150.0
		and int(budget.get("max_nodes", 0)) > 0
		and int(budget.get("max_module_slots", 0)) >= 60,
		"Pennant hull record declares a super-capital carrier with its graph budget."
	)
	_check(
		bool(presentation.get("dry_dock", true)) == false and float(camera_overrides.get("max_distance", 0.0)) > 260.0,
		"Carrier presentation data switches the dry dock off and widens the camera limits."
	)
	var template: Dictionary = HullTemplateGeneratorScript.get_template("pennant_carrier", shipbuilding)
	var pods: Array = template.get("pods", []) if template.get("pods", []) is Array else []
	_check(
		pods.size() == 2
		and int((pods[0] as Dictionary).get("side", 0)) == -1
		and int((pods[1] as Dictionary).get("side", 0)) == 1
		and float(template.get("max_ring_edge_length", 0.0)) > 0.0
		and bool(template.get("sealed_bulkheads", false)),
		"Carrier template declares port and starboard pods plus subdivided rings and sealed bulkheads."
	)
	HullTemplateGeneratorScript.last_error = ""
	var blueprint: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components)
	var node_count := (blueprint.get("nodes", []) as Array).size() if not blueprint.is_empty() else 0
	var edge_count := (blueprint.get("edges", []) as Array).size() if not blueprint.is_empty() else 0
	_check(
		not blueprint.is_empty()
		and node_count == int(budget.get("max_nodes", -1))
		and edge_count == int(budget.get("max_edges", -1)),
		"Pennant template generates a frame exactly at its measured node and edge budget."
	)
	HullTemplateGeneratorScript.last_error = ""
	var repeat: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components)
	_check(
		not repeat.is_empty() and _canonical_blueprint_json(repeat, shipbuilding) == _canonical_blueprint_json(blueprint, shipbuilding),
		"Pennant frame generation is deterministic across two runs."
	)
	# Original hulls keep their exact pre-carrier frames.
	var digest_ok := true
	for hull_id in ["kestrel_corvette", "bastion_frigate", "leviathan_destroyer", "argus_dreadnought"]:
		var generated: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, components)
		var frame_budget: Dictionary = shipbuilding.get("hull_budgets", {}).get(hull_id, {})
		if generated.is_empty() \
				or (generated.get("nodes", []) as Array).size() != int(frame_budget.get("max_nodes", -1)) \
				or (generated.get("edges", []) as Array).size() != int(frame_budget.get("max_edges", -1)):
			digest_ok = false
	_check(digest_ok, "Generator extension leaves the original four hull frames unchanged.")
	# Silhouette measured from the generated frame.
	var min_point := Vector3(INF, INF, INF)
	var max_point := Vector3(-INF, -INF, -INF)
	for raw_node in blueprint.get("nodes", []):
		var position := SkeletonGraphScript.array_to_vector((raw_node as Dictionary).get("pos", []))
		min_point = min_point.min(position)
		max_point = max_point.max(position)
	var measured_length := max_point.x - min_point.x
	var measured_height := max_point.y - min_point.y
	var measured_beam := max_point.z - min_point.z
	_check(
		absf(measured_length - 198.0) < 1.0 and absf(measured_beam - 74.0) < 1.0 and absf(measured_height - 25.0) < 1.0,
		"Carrier silhouette measures %.0f x %.0f x %.0f (target 198 x 74 x 25)." % [measured_length, measured_beam, measured_height]
	)
	# Pod sizing: internal clearance must hold a Leviathan hull plus margin.
	var leviathan: Dictionary = HullTemplateGeneratorScript.generate_blueprint("leviathan_destroyer", components)
	var leviathan_length := 0.0
	for raw_node in leviathan.get("nodes", []):
		leviathan_length = maxf(leviathan_length, absf(SkeletonGraphScript.array_to_vector((raw_node as Dictionary).get("pos", [])).x))
	var pod_clearance_ok := true
	for raw_pod in pods:
		var pod: Dictionary = raw_pod
		var pod_stations: Array = pod.get("station_positions", [])
		if pod_stations.size() < 3:
			pod_clearance_ok = false
			continue
		var pod_length := float(pod_stations[pod_stations.size() - 1]) - float(pod_stations[0])
		var pod_height := float(pod.get("half_height", 0.0)) * 2.0
		var pod_width := float(pod.get("half_width", 0.0)) * 2.0
		if pod_length < leviathan_length + 2.0 or pod_width < 9.0 or pod_height < 5.0:
			pod_clearance_ok = false
	_check(
		pod_clearance_ok and float(pods[0].get("station_positions", [])[-1] if not pods.is_empty() else 0.0) >= 40.0,
		"Both hangar pods clear a Leviathan-length hull with margin (Leviathan %.1f m, pods 84 m)." % leviathan_length
	)
	_check(
		absf(float(template.get("cross_sections", [{}])[0].get("width_scale", 0.0)) - 0.85) < 0.06,
		"Carrier stern cross section stays blunt (transom), unlike the tapered bow."
	)
	# --- Loadout contract -------------------------------------------------
	# `loadout` present = the complete module spec ([] means zero modules, pods
	# included); absent = the hull template default (base loadout plus pod
	# fittings). Class Skeleton passes [], so a skeleton is bare for every hull.
	HullTemplateGeneratorScript.last_error = ""
	var bare: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components, {"loadout": []})
	_check(
		not bare.is_empty() and (bare.get("modules", []) as Array).is_empty() and (bare.get("links", []) as Array).is_empty()
		and (bare.get("nodes", []) as Array).size() == node_count and (bare.get("edges", []) as Array).size() == edge_count,
		"Loadout contract: an explicit empty loadout builds the full carrier frame with zero modules, pods included."
	)
	HullTemplateGeneratorScript.last_error = ""
	var single: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components, {"loadout": ["flight_ops"]})
	var single_types: Array = []
	for raw_single_module in single.get("modules", []):
		single_types.append(str((raw_single_module as Dictionary).get("type", "")))
	_check(
		not single.is_empty() and single_types.size() == 1 and str(single_types[0]) == "flight_ops",
		"Loadout contract: a non-empty loadout mounts exactly those modules and nothing else (%s)." % str(single_types)
	)
	HullTemplateGeneratorScript.last_error = ""
	var malformed_loadout: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components, {"loadout": "not_a_list"})
	_check(
		malformed_loadout.is_empty() and HullTemplateGeneratorScript.last_error.contains("loadout"),
		"Loadout contract: a malformed loadout option fails loudly instead of generating a bare hull."
	)
	var default_module_count := (template.get("stock_loadout", []) as Array).size()
	for raw_default_pod in pods:
		default_module_count += ((raw_default_pod as Dictionary).get("loadout", []) as Array).size()
	var default_generated: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components)
	_check(
		not default_generated.is_empty()
		and (default_generated.get("modules", []) as Array).size() == default_module_count
		and default_module_count > 0,
		"Loadout contract: an absent loadout mounts the hull default in one channel (base + pod fittings = %d modules)." % default_module_count
	)
	# --- Stock carrier design ---------------------------------------------
	var stock_doc = _load_json("res://data/designs_stock.json")
	var carrier_record: Dictionary = {}
	for raw_entry in (stock_doc as Dictionary).get("designs", []) if stock_doc is Dictionary else []:
		if str((raw_entry as Dictionary).get("id", "")) == "stock_pennant_carrier":
			carrier_record = raw_entry
	var stock_ok := false
	var command_ok := false
	var pod_ok := false
	var routed_ok := false
	if not carrier_record.is_empty():
		var design = ShipDesignScript.from_dict(carrier_record.get("blueprint", {}), shipbuilding)
		var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
		var validation: Dictionary = ShipCalculatorScript.validate_graph(hull, stats, design, shipbuilding)
		var connectivity: Dictionary = stats.get("connectivity", {})
		stock_ok = bool(validation.get("valid", false)) \
			and float(stats.get("mass", INF)) <= float(budget.get("max_mass", 0.0)) \
			and float(stats.get("cost", INF)) <= float(budget.get("max_cost", 0.0)) \
			and (carrier_record.get("blueprint", {}).get("modules", []) as Array).size() <= int(budget.get("max_module_slots", 0))
		routed_ok = int(connectivity.get("blocked_link_count", -1)) == 0 and int(stats.get("offline_module_count", -1)) == 0
		var state: Dictionary = StructuralCombatScript.initialize_state(design, stats.get("load_result", {}), shipbuilding, combat, hull, components)
		var topology: Dictionary = state.get("compartments", {})
		var compartments: Dictionary = topology.get("compartments", {})
		var module_compartment: Dictionary = {}
		var module_type: Dictionary = {}
		for raw_id in topology.get("order", []):
			var comp: Dictionary = compartments.get(str(raw_id), {})
			for raw_mid in comp.get("module_ids", []):
				var module_id := str(raw_mid)
				module_compartment[module_id] = str(raw_id)
				module_type[module_id] = str((state.get("module_records", {}) as Dictionary).get(module_id, {}).get("type", ""))
		var bridge_compartments: Dictionary = {}
		var flight_ops_modules: Array[Dictionary] = []
		for raw_module in carrier_record.get("blueprint", {}).get("modules", []):
			var module: Dictionary = raw_module
			var module_id := str(module.get("id", ""))
			var type_id := str(module.get("type", ""))
			if type_id in ["command_bridge", "battle_bridge", "executive_station"]:
				bridge_compartments[type_id] = str(module_compartment.get(module_id, module_id))
			if type_id == "flight_ops":
				flight_ops_modules.append(module)
		command_ok = bridge_compartments.size() == 3 \
			and bridge_compartments["command_bridge"] != bridge_compartments["battle_bridge"] \
			and bridge_compartments["command_bridge"] != bridge_compartments["executive_station"] \
			and (topology.get("order", []) as Array).size() >= 8
		# Doctrine data: the stock primary flight ops is centralized inside the
		# citadel, and the pods keep crew quarters plus emergency vents only.
		var site_positions := _module_site_positions(carrier_record.get("blueprint", {}))
		var citadel_half_width := float(template.get("shell_half_width", 0.0))
		var flight_ops_positions: Array[Vector3] = []
		for raw_flight_module in flight_ops_modules:
			flight_ops_positions.append(site_positions.get(str((raw_flight_module as Dictionary).get("id", "")), Vector3.INF))
		stock_ok = stock_ok and flight_ops_positions.size() == 1 \
			and absf(flight_ops_positions[0].z) <= citadel_half_width \
			and flight_ops_positions[0].x >= -49.5 and flight_ops_positions[0].x <= 33.0
		pod_ok = _pod_fittings_match_doctrine(carrier_record.get("blueprint", {}), site_positions, template)
	_check(stock_ok, "Carrier stock design validates, stays in budget, and keeps its single flight-ops console inside the citadel.")
	_check(routed_ok, "Carrier stock design is fully routed: zero blocked links and zero offline modules.")
	_check(command_ok, "Primary bridge, battle bridge, and executive station sit in three separate compartments.")
	_check(pod_ok, "Stock pods carry crew quarters and emergency vents only; the primary flight-ops console lives in the central hull.")
	var forbidden_terms := ["fighter", "bomber", "strike_craft", "launch_bay", "launch_tube", "bay_door", "pilot", "flight_deck", "hangar_launch"]
	var carrier_systems: Array[String] = []
	for raw_id in components.keys():
		var component: Dictionary = components[raw_id]
		var haystack := ("%s %s %s" % [str(raw_id), str(component.get("name", "")), str(component.get("category", ""))]).to_lower()
		for term in forbidden_terms:
			if haystack.contains(term):
				carrier_systems.append(str(raw_id))
				break
	_check(carrier_systems.is_empty(), "Carrier command parts add no strike-craft, launch, bay-door, or tube components.")


## Module id -> world position of its mounting site, read from the host record's
## site list (a module carries its site id as host_port; hosts are nodes for
## interior modules and panels for through-hull / external ones). Used to tell
## which shell a module actually sits in.
func _module_site_positions(blueprint: Dictionary) -> Dictionary:
	var host_sites: Dictionary = {}
	for raw_host in (blueprint.get("nodes", []) as Array) + (blueprint.get("panels", []) as Array):
		if not (raw_host is Dictionary):
			continue
		var host: Dictionary = raw_host
		var sites: Dictionary = {}
		for raw_site in host.get("sites", []):
			if raw_site is Dictionary:
				sites[str((raw_site as Dictionary).get("id", ""))] = SkeletonGraphScript.array_to_vector(
					(raw_site as Dictionary).get("world_position", [])
				)
		host_sites[str(host.get("id", ""))] = sites
	var positions: Dictionary = {}
	for raw_module in blueprint.get("modules", []):
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var sites: Dictionary = host_sites.get(str(module.get("host_id", "")), {})
		positions[str(module.get("id", ""))] = sites.get(str(module.get("host_port", "")), Vector3.INF)
	return positions


## Every module outside the main hull beam band belongs to a pod shell: the
## stock carrier gives each pod a crew pool and two vents, never flight ops.
## Every module must resolve to a site, so an unresolved module cannot pass as
## "not in a pod".
func _pod_fittings_match_doctrine(blueprint: Dictionary, site_positions: Dictionary, template: Dictionary) -> bool:
	var half_width := float(template.get("shell_half_width", 0.0))
	var pod_types: Dictionary = {"port": [], "starboard": []}
	for raw_module in blueprint.get("modules", []):
		if not (raw_module is Dictionary):
			continue
		var module: Dictionary = raw_module
		var position: Vector3 = site_positions.get(str(module.get("id", "")), Vector3.INF)
		if not position.is_finite():
			return false
		if absf(position.z) <= half_width:
			continue
		var key := "port" if position.z < 0.0 else "starboard"
		var bucket: Array = pod_types[key]
		bucket.append(str(module.get("type", "")))
	for key in ["port", "starboard"]:
		var types: Array = pod_types[key]
		if types.size() != 3 or types.count("crew_quarters") != 1 or types.count("vent_hatch") != 2 or types.has("flight_ops"):
			return false
	return true


func _blueprint_design_report(hull: Dictionary, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary, blueprint: Dictionary) -> Dictionary:
	var design = ShipDesignScript.from_dict(blueprint, shipbuilding)
	var stats: Dictionary = ShipCalculatorScript.calculate_design(hull, design, components, combat, shipbuilding)
	var validation: Dictionary = ShipCalculatorScript.validate_graph(hull, stats, design, shipbuilding)
	var connectivity: Dictionary = stats.get("connectivity", {})
	return {
		"valid": bool(validation.get("valid", false)),
		"offline": int(stats.get("offline_module_count", -1)),
		"blocked": int(connectivity.get("blocked_link_count", -1)),
		"mass": float(stats.get("mass", 0.0)),
		"cost": float(stats.get("cost", 0.0))
	}


## Generates the carrier with a template variant (pod loadouts, and whether the
## central flight-ops console stays in the base loadout) through the default
## loadout channel, which is how a data author steers a build the same way the
## stock design does.
func _carrier_variant_blueprint(components: Dictionary, shipbuilding: Dictionary, pod_loadouts: Dictionary, base_flight_ops: bool) -> Dictionary:
	var template_doc = _load_json(HullTemplateGeneratorScript.TEMPLATES_PATH)
	if typeof(template_doc) != TYPE_DICTIONARY:
		return {}
	var templates: Dictionary = (template_doc as Dictionary).get("templates", {})
	if not (templates.get("pennant_carrier", {}) is Dictionary):
		return {}
	var carrier: Dictionary = (templates.get("pennant_carrier", {}) as Dictionary).duplicate(true)
	for raw_pod in carrier.get("pods", []):
		var pod: Dictionary = raw_pod
		var pod_id := str(pod.get("id", ""))
		if not pod_loadouts.has(pod_id):
			continue
		var pod_loadout: Array = (pod_loadouts[pod_id] as Array).duplicate(true)
		pod["loadout"] = pod_loadout
		var pod_overrides: Dictionary = pod.get("loadout_x_overrides", {}) if pod.get("loadout_x_overrides", {}) is Dictionary else {}
		for raw_key in pod_overrides.keys().duplicate():
			if not str(raw_key).is_valid_int() or int(str(raw_key)) >= pod_loadout.size():
				pod_overrides.erase(raw_key)
	if not base_flight_ops:
		# Drop the central console and re-key the per-entry station overrides so
		# they keep steering the entries they were authored for.
		var stock: Array = carrier.get("stock_loadout", [])
		var overrides: Dictionary = carrier.get("loadout_x_overrides", {}) if carrier.get("loadout_x_overrides", {}) is Dictionary else {}
		var kept_stock: Array = []
		var kept_overrides: Dictionary = {}
		for index in range(stock.size()):
			if str(stock[index]) == "flight_ops":
				continue
			var kept_index := kept_stock.size()
			kept_stock.append(str(stock[index]))
			if overrides.has(str(index)):
				kept_overrides[str(kept_index)] = overrides[str(index)]
		carrier["stock_loadout"] = kept_stock
		carrier["loadout_x_overrides"] = kept_overrides
	var config := shipbuilding.duplicate(true)
	config["hull_templates"] = {"templates": {"pennant_carrier": carrier}}
	HullTemplateGeneratorScript.last_error = ""
	return HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components, {"config": config})


func _flight_ops_positions(blueprint: Dictionary) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if blueprint.is_empty():
		return result
	var positions: Dictionary = _module_site_positions(blueprint)
	for raw_module in blueprint.get("modules", []):
		var module: Dictionary = raw_module
		if str(module.get("type", "")) == "flight_ops":
			result.append(positions.get(str(module.get("id", "")), Vector3.INF))
	return result


## Flight-ops doctrine is a build choice, not a rule: the centralized stock
## default, the distributed option (a console per pod), and the hybrid option
## (protected primary plus one pod backup) must all generate and validate.
func _run_carrier_flight_ops_variants(hulls: Array, components: Dictionary, combat: Dictionary, shipbuilding: Dictionary) -> void:
	var hull: Dictionary = _hull_by_id(hulls, "pennant_carrier")
	var template: Dictionary = HullTemplateGeneratorScript.get_template("pennant_carrier", shipbuilding)
	var half_width := float(template.get("shell_half_width", 0.0))
	var budget: Dictionary = shipbuilding.get("hull_budgets", {}).get("pennant_carrier", {})
	var max_mass := float(budget.get("max_mass", 0.0))
	var pod_loadout: Array = ["flight_ops", "crew_quarters", "vent_hatch", "vent_hatch"]

	var distributed: Dictionary = _carrier_variant_blueprint(components, shipbuilding, {"port_pod": pod_loadout, "stbd_pod": pod_loadout}, false)
	var distributed_positions: Array[Vector3] = _flight_ops_positions(distributed)
	var distributed_in_pods := 0
	for position in distributed_positions:
		if absf(position.z) > half_width:
			distributed_in_pods += 1
	var distributed_report: Dictionary = _blueprint_design_report(hull, components, combat, shipbuilding, distributed) if not distributed.is_empty() else {}
	_check(
		not distributed.is_empty() and distributed_positions.size() == 2 and distributed_in_pods == 2
		and bool(distributed_report.get("valid", false)) and int(distributed_report.get("offline", -1)) == 0
		and float(distributed_report.get("mass", INF)) <= max_mass,
		"Distributed flight ops (a console in each pod) generates, validates, and stays in budget (%d consoles, %d in pods)." % [
			distributed_positions.size(), distributed_in_pods]
	)

	var hybrid: Dictionary = _carrier_variant_blueprint(components, shipbuilding, {"port_pod": pod_loadout}, true)
	var hybrid_positions: Array[Vector3] = _flight_ops_positions(hybrid)
	var hybrid_central := 0
	var hybrid_pod := 0
	for position in hybrid_positions:
		if absf(position.z) <= half_width and position.x >= -49.5 and position.x <= 33.0:
			hybrid_central += 1
		elif absf(position.z) > half_width:
			hybrid_pod += 1
	var hybrid_report: Dictionary = _blueprint_design_report(hull, components, combat, shipbuilding, hybrid) if not hybrid.is_empty() else {}
	_check(
		not hybrid.is_empty() and hybrid_positions.size() == 2 and hybrid_central == 1 and hybrid_pod == 1
		and bool(hybrid_report.get("valid", false)) and int(hybrid_report.get("offline", -1)) == 0
		and float(hybrid_report.get("mass", INF)) <= max_mass,
		"Hybrid flight ops (protected primary plus one pod backup) generates, validates, and stays in budget (%d central, %d in a pod)." % [
			hybrid_central, hybrid_pod]
	)


func _pod_schema_errors(shipbuilding: Dictionary, mutate: Callable) -> Array[String]:
	var errors: Array[String] = []
	var template_doc = _load_json(HullTemplateGeneratorScript.TEMPLATES_PATH)
	if typeof(template_doc) != TYPE_DICTIONARY:
		errors.append("missing hull templates")
		return errors
	var templates: Dictionary = (template_doc as Dictionary).get("templates", {})
	if not (templates.get("pennant_carrier", {}) is Dictionary):
		errors.append("missing carrier template")
		return errors
	var carrier: Dictionary = (templates.get("pennant_carrier", {}) as Dictionary).duplicate(true)
	var carrier_pods: Array = carrier.get("pods", [])
	if carrier_pods.is_empty():
		errors.append("missing carrier pods")
		return errors
	mutate.call(carrier_pods[0], carrier)
	return HullTemplateGeneratorScript.validate_template_schema(carrier, shipbuilding)


func _errors_contain(errors: Array[String], needle: String) -> bool:
	for error_text in errors:
		if error_text.contains(needle):
			return true
	return false


## Pods must fail loudly: a missing or malformed pod field is an error, never a
## silently different pod.
func _run_pod_schema_checks(components: Dictionary, shipbuilding: Dictionary) -> void:
	var baseline: Array[String] = _pod_schema_errors(shipbuilding, func(_pod: Dictionary, _template: Dictionary) -> void: return)
	_check(baseline.is_empty(), "Carrier template passes pod schema validation as authored (%s)." % "; ".join(baseline))

	var cases := [
		["a missing required field", func(pod: Dictionary, _template: Dictionary) -> void: pod.erase("side"), "missing required field 'side'"],
		["a side that is not -1/1", func(pod: Dictionary, _template: Dictionary) -> void: pod["side"] = 0, "side must be -1 (port) or 1"],
		["non-increasing stations", func(pod: Dictionary, _template: Dictionary) -> void: (pod["station_positions"] as Array)[2] = -42.0, "strictly increasing"],
		["a pylon index outside the stations", func(pod: Dictionary, _template: Dictionary) -> void: pod["pylons"] = [0, 99], "outside the station range"],
		["an empty pylon list", func(pod: Dictionary, _template: Dictionary) -> void: pod["pylons"] = [], "at least one station index"],
		["an unknown pod field", func(pod: Dictionary, _template: Dictionary) -> void: pod["bay_door"] = {}, "Unknown pod field"],
		["a malformed deck", func(pod: Dictionary, _template: Dictionary) -> void: pod["decks"] = [{"x": "0"}], "decks.x must be numeric"],
		["a non-component loadout entry", func(pod: Dictionary, _template: Dictionary) -> void: pod["loadout"] = [42], "non-empty component ids"],
		["a pod override for a loadout entry that does not exist", func(pod: Dictionary, _template: Dictionary) -> void: pod["loadout_x_overrides"] = {"9": 0.0}, "outside the 0..2 loadout range"],
		["a negative gap", func(pod: Dictionary, _template: Dictionary) -> void: pod["gap"] = -1.0, "gap must not be negative"],
		["a non-positive ring limit", func(pod: Dictionary, _template: Dictionary) -> void: pod["max_ring_edge_length"] = 0.0, "max_ring_edge_length must be a positive number"],
		["the reserved shell id", func(pod: Dictionary, _template: Dictionary) -> void: pod["id"] = "hull", "reserved for the main hull"],
		["a bay door off the pod ends", func(pod: Dictionary, _template: Dictionary) -> void: pod["seams"]["bay_doors"] = [{"station": 3}], "must sit on a pod end station"],
		["a bay door that is not sealed", func(pod: Dictionary, _template: Dictionary) -> void: pod["seams"]["bay_doors"] = [{"station": 0, "state": "open"}], "must be 'sealed'"],
		["a launch tube that does not face perpendicular", func(pod: Dictionary, _template: Dictionary) -> void: pod["seams"]["launch_tubes"] = [{"station": 1, "flank": "outer", "facing": "parallel"}], "must be 'perpendicular'"],
		["a launch tube on a missing station", func(pod: Dictionary, _template: Dictionary) -> void: pod["seams"]["launch_tubes"] = [{"station": 99, "flank": "outer", "facing": "perpendicular"}], "outside the station range"],
		["an unknown seams field", func(pod: Dictionary, _template: Dictionary) -> void: pod["seams"]["doors"] = [], "unknown seams field"],
		["a hull override for a loadout entry that does not exist", func(_pod: Dictionary, template: Dictionary) -> void: template["loadout_x_overrides"] = {"999": 0.0}, "outside the 0.."]
	]
	for case in cases:
		var errors: Array[String] = _pod_schema_errors(shipbuilding, case[1])
		_check(
			_errors_contain(errors, str(case[2])),
			"Pod schema rejects %s (%s)." % [str(case[0]), str(case[2])]
		)

	# A malformed pod must stop generation entirely, not produce a different pod.
	var template_doc = _load_json(HullTemplateGeneratorScript.TEMPLATES_PATH)
	var templates: Dictionary = (template_doc as Dictionary).get("templates", {})
	var carrier: Dictionary = (templates.get("pennant_carrier", {}) as Dictionary).duplicate(true)
	var pod_list: Array = carrier.get("pods", [])
	if pod_list.is_empty():
		_check(false, "Carrier template exposes pods for the malformed-pod check.")
		return
	(pod_list[0] as Dictionary)["pylons"] = [0, 99]
	var config := shipbuilding.duplicate(true)
	config["hull_templates"] = {"templates": {"pennant_carrier": carrier}}
	HullTemplateGeneratorScript.last_error = ""
	var broken: Dictionary = HullTemplateGeneratorScript.generate_blueprint("pennant_carrier", components, {"config": config})
	_check(
		broken.is_empty() and HullTemplateGeneratorScript.last_error.contains("schema"),
		"A malformed pod fails generation loudly instead of misgenerating (%s)." % HullTemplateGeneratorScript.last_error
	)


## Recorded seams: pod ends are the future bay doors (sealed by default, traffic
## parallel to the pod axis) and pod flanks are the future launch-tube positions
## (perpendicular), with larger-craft tubes forward-most. Data only.
func _run_pod_seam_checks(shipbuilding: Dictionary) -> void:
	var template: Dictionary = HullTemplateGeneratorScript.get_template("pennant_carrier", shipbuilding)
	var pods: Array = template.get("pods", [])
	if pods.size() != 2:
		_check(false, "Carrier template exposes both pods for seam checks.")
		return
	var recorded_ok := true
	for raw_pod in pods:
		var pod: Dictionary = raw_pod
		var stations: Array = pod.get("station_positions", [])
		if stations.size() < 3:
			recorded_ok = false
			continue
		var last_index := stations.size() - 1
		var resolved: Dictionary = HullTemplateGeneratorScript.resolve_pod_seams(pod)
		var doors: Array = resolved.get("bay_doors", [])
		var tubes: Array = resolved.get("launch_tubes", [])
		var door_stations: Array = []
		for raw_door in doors:
			var door: Dictionary = raw_door
			door_stations.append(int(door.get("station", -1)))
			if str(door.get("state", "")) != "sealed" or str(door.get("traffic", "")) != "parallel_to_pod_axis":
				recorded_ok = false
		if door_stations != [0, last_index]:
			recorded_ok = false
		var larger_station := -1
		var fighter_station := -1
		for raw_tube in tubes:
			var tube: Dictionary = raw_tube
			if str(tube.get("flank", "")) != "outer" or str(tube.get("facing", "")) != "perpendicular":
				recorded_ok = false
			var tube_station := int(tube.get("station", -1))
			if str(tube.get("craft_class", "")) == "larger":
				larger_station = maxi(larger_station, tube_station)
			else:
				fighter_station = maxi(fighter_station, tube_station)
		if tubes.is_empty() or larger_station <= fighter_station:
			recorded_ok = false
	_check(
		recorded_ok,
		"Both pods record sealed bay doors on their end stations and an outer-flank tube row with larger-craft tubes forward-most."
	)

	# Frame tagging resolves the annotations onto generated nodes.
	var station := {
		"top_chain": ["a_top_port", "a_top_mid", "a_top_stbd"],
		"bot_chain": ["a_bot_port", "a_bot_mid", "a_bot_stbd"],
		"port_chain": ["a_top_port", "a_side_port", "a_bot_port"],
		"stbd_chain": ["a_top_stbd", "a_side_stbd", "a_bot_stbd"],
		"top_port": "a_top_port",
		"top_stbd": "a_top_stbd",
		"bot_port": "a_bot_port",
		"bot_stbd": "a_bot_stbd",
		"top_mid": "a_top_mid",
		"bot_mid": "a_bot_mid",
		"side_port": "a_side_port",
		"side_stbd": "a_side_stbd"
	}
	var station_list: Array = []
	for _index in range(6):
		station_list.append(station)
	var port_tagged: Dictionary = HullTemplateGeneratorScript._tag_pod_frame_seams(pods[0], {"stations": station_list, "side": -1})
	var starboard_tagged: Dictionary = HullTemplateGeneratorScript._tag_pod_frame_seams(pods[1], {"stations": station_list, "side": 1})
	var port_doors: Array = port_tagged.get("bay_doors", [])
	var port_tubes: Array = port_tagged.get("launch_tubes", [])
	var starboard_tubes: Array = starboard_tagged.get("launch_tubes", [])
	var door_ids: Array[String] = []
	if not port_doors.is_empty():
		for raw_id in port_doors[0].get("node_ids", []):
			door_ids.append(str(raw_id))
	_check(
		door_ids.size() == 8 and _strictly_increasing(door_ids)
		and door_ids.has("a_top_mid") and door_ids.has("a_bot_mid") and door_ids[0] == "a_bot_mid",
		"Bay-door tagging resolves a pod end onto its full perimeter ring nodes in canonical order (%d nodes)." % door_ids.size()
	)
	_check(
		not port_tubes.is_empty() and not starboard_tubes.is_empty()
		and str((port_tubes[0] as Dictionary).get("node_id", "")) == "a_side_port"
		and str((starboard_tubes[0] as Dictionary).get("node_id", "")) == "a_side_stbd",
		"Launch-tube tagging resolves the outer flank (port pod -> port side, starboard pod -> starboard side)."
	)


func _record_ids(records: Array) -> Array[String]:
	var ids: Array[String] = []
	for raw_record in records:
		if raw_record is Dictionary:
			ids.append(str((raw_record as Dictionary).get("id", "")))
	return ids


func _strictly_increasing(ids: Array) -> bool:
	for index in range(1, ids.size()):
		if str(ids[index]) <= str(ids[index - 1]):
			return false
	return true


## SkeletonGraph keeps its record arrays canonically sorted by id as records are
## inserted, and replay determinism leans on it. Assert the invariant under the
## generator's real pattern: node ids arrive in template order rather than
## lexicographic order, while edge and panel ids arrive from counters.
func _run_skeleton_ordering_checks(shipbuilding: Dictionary) -> void:
	var node_ids: Array[String] = [
		"frame_10_keel", "frame_09_keel", "core", "frame_10_top_port",
		"frame_01_bot_stbd", "frame_00_top_mid", "frame_09_bot_port", "deck_00_port"
	]
	var edge_specs := [
		["frame_09_keel", "frame_10_keel", "e001"],
		["core", "frame_00_top_mid", "e002"],
		["frame_01_bot_stbd", "frame_10_top_port", "e003"],
		["deck_00_port", "frame_09_bot_port", "e004"]
	]
	var panel_specs := [
		["e002", "+y", "p001"],
		["e003", "-z", "p002"],
		["e001", "+x", "p003"]
	]
	var module_specs := [["core", "m001"], ["frame_10_keel", "m002"], ["frame_00_top_mid", "m003"]]
	var graphs: Array = [SkeletonGraphScript.new(shipbuilding), SkeletonGraphScript.new(shipbuilding)]
	for graph_index in range(graphs.size()):
		var graph = graphs[graph_index]
		var reverse := graph_index == 1
		var order: Array = range(node_ids.size())
		if reverse:
			order.reverse()
		for raw_index in order:
			var index := int(raw_index)
			graph.add_node_exact(Vector3(float(index) * 3.0, 0.0, float(index % 3) * 3.0), node_ids[index])
		var edge_order: Array = range(edge_specs.size())
		if reverse:
			edge_order.reverse()
		for raw_index in edge_order:
			var spec: Array = edge_specs[int(raw_index)]
			graph.add_edge(str(spec[0]), str(spec[1]), "steel", "i_beam", str(spec[2]))
		var panel_order: Array = range(panel_specs.size())
		if reverse:
			panel_order.reverse()
		for raw_index in panel_order:
			var spec: Array = panel_specs[int(raw_index)]
			graph.add_panel(str(spec[0]), str(spec[1]), "steel", 0.05, str(spec[2]))
		var module_order: Array = range(module_specs.size())
		if reverse:
			module_order.reverse()
		for raw_index in module_order:
			var spec: Array = module_specs[int(raw_index)]
			graph.add_module_on_host("node", str(spec[0]), "crew_quarters", Vector3(1.0, 0.0, 0.0), "", "", str(spec[1]))

	var first = graphs[0]
	var second = graphs[1]
	var first_ids: Array = [
		_record_ids(first.nodes), _record_ids(first.edges), _record_ids(first.panels),
		_record_ids(first.modules), _record_ids(first.links)
	]
	var sorted_ok := true
	for ids in first_ids:
		if not _strictly_increasing(ids):
			sorted_ok = false
	_check(
		not (first.nodes as Array).is_empty() and not (first.edges as Array).is_empty()
		and not (first.panels as Array).is_empty() and sorted_ok,
		"Skeleton graph record arrays stay strictly sorted by unique id under generator-style insertion."
	)
	var first_dump := JSON.stringify([first.nodes, first.edges, first.panels, first.modules, first.links])
	var second_dump := JSON.stringify([second.nodes, second.edges, second.panels, second.modules, second.links])
	_check(
		first_dump == second_dump,
		"Insertion order does not change the graph arrays: forward and reversed insertion produce identical records."
	)
	first.sort_graph()
	_check(
		first_dump == JSON.stringify([first.nodes, first.edges, first.panels, first.modules, first.links]),
		"sort_graph() is a no-op on insertion-sorted arrays, so the already-sorted short circuit cannot change output."
	)
	# The generator path itself stays deterministic across runs for every hull.
	var deterministic_ok := true
	for hull_id in ["kestrel_corvette", "bastion_frigate", "leviathan_destroyer", "argus_dreadnought", "pennant_carrier"]:
		var run_a: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, {}, {"loadout": []})
		var run_b: Dictionary = HullTemplateGeneratorScript.generate_blueprint(hull_id, {}, {"loadout": []})
		if run_a.is_empty() or _canonical_blueprint_json(run_a, shipbuilding) != _canonical_blueprint_json(run_b, shipbuilding):
			deterministic_ok = false
	_check(deterministic_ok, "Bare-frame generation is deterministic across runs for every hull template.")
