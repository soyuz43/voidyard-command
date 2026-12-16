extends SceneTree

const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const ShipCalculatorScript = preload("res://scripts/shipbuilding/ship_calculator.gd")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const DefenseComponentScript = preload("res://scripts/combat/components/defense_component.gd")
const ROEComponentScript = preload("res://scripts/combat/components/roe_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")
const SteeringComponentScript = preload("res://scripts/combat/components/steering_component.gd")
const FormationGroupScript = preload("res://scripts/combat/components/formation_group.gd")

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
	if typeof(hull_doc) != TYPE_DICTIONARY or typeof(component_doc) != TYPE_DICTIONARY or typeof(combat_doc) != TYPE_DICTIONARY:
		_failures.append("Could not parse catalog JSON files.")
		_finish()
		return

	var hulls: Array = hull_doc.get("hulls", [])
	var components: Dictionary = {}
	for raw_component in component_doc.get("components", []):
		var component: Dictionary = raw_component
		components[str(component.get("id", ""))] = component

	_check(hulls.size() == 3, "Catalog contains three hulls.")
	_check(components.size() == 20, "Catalog contains twenty modules.")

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

	_finish()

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
