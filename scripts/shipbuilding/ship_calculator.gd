class_name ShipCalculator
extends RefCounted

const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const FuelRouteTopologyScript = preload("res://scripts/shipbuilding/fuel_route_topology.gd")

const CATEGORY_ORDER := ["reactor", "engine", "shield", "weapon", "armor", "utility"]
const CATEGORY_LABELS := {
	"reactor": "Reactor",
	"engine": "Engine",
	"shield": "Shield",
	"weapon": "Weapon",
	"armor": "Armor",
	"utility": "Utility"
}
const COMBAT_DATA_PATH := "res://data/combat.json"

static var _combat_cache: Dictionary = {}

static func get_combat_data(combat_config: Dictionary = {}) -> Dictionary:
	if not combat_config.is_empty():
		return combat_config
	if _combat_cache.is_empty() and FileAccess.file_exists(COMBAT_DATA_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(COMBAT_DATA_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			_combat_cache = parsed
	return _combat_cache

static func armor_mitigation_for(armor_value: float, combat_config: Dictionary = {}) -> float:
	var combat := get_combat_data(combat_config)
	var defense: Dictionary = combat.get("defense", {})
	var half_value: float = float(defense.get("armor_half_value", 0.0))
	var cap: float = float(defense.get("armor_mitigation_cap", 0.0))
	if armor_value <= 0.0 or half_value <= 0.0:
		return 0.0
	return minf(cap, armor_value / (armor_value + half_value))

static func slot_keys_for_hull(hull: Dictionary) -> Array[String]:
	var result: Array[String] = []
	var slots: Dictionary = hull.get("slots", {})
	for category in CATEGORY_ORDER:
		var count: int = int(slots.get(category, 0))
		for index in range(count):
			result.append("%s_%d" % [category, index])
	return result

static func slot_label(slot_key: String) -> String:
	var parts: PackedStringArray = slot_key.split("_")
	if parts.size() < 2:
		return slot_key.capitalize()
	var category: String = parts[0]
	var index: int = int(parts[1]) + 1
	return "%s %d" % [str(CATEGORY_LABELS.get(category, category.capitalize())), index]

static func weapon_hardpoint_local(hull: Dictionary, ordinal: int, count: int) -> Vector3:
	var dims: Dictionary = hull.get("dimensions", {})
	var width: float = float(dims.get("width", 4.0))
	var height: float = float(dims.get("height", 1.2))
	var length: float = float(dims.get("length", 8.0))
	if count <= 1:
		return Vector3(0.0, height * 0.35, -length * 0.22)
	if count == 2:
		var side: float = -1.0 if ordinal % 2 == 0 else 1.0
		return Vector3(side * width * 0.26, height * 0.35, -length * 0.12)
	var rows: int = ceili(float(count) / 2.0)
	var row: int = int(floori(float(ordinal) / 2.0))
	var t: float = 0.0 if rows <= 1 else float(row) / float(rows - 1)
	var z: float = lerpf(-length * 0.25, length * 0.20, t)
	var x: float
	if count % 2 == 1 and ordinal == count - 1:
		x = 0.0
	else:
		x = (-1.0 if ordinal % 2 == 0 else 1.0) * width * 0.28
	return Vector3(x, height * 0.35, z)

static func engine_hardpoint_local(hull: Dictionary, ordinal: int, count: int) -> Vector3:
	var dims: Dictionary = hull.get("dimensions", {})
	var width: float = float(dims.get("width", 4.0))
	var length: float = float(dims.get("length", 8.0))
	var x: float = 0.0
	if count > 1:
		x = lerpf(-width * 0.30, width * 0.30, float(ordinal) / float(count - 1))
	return Vector3(x, 0.0, length * 0.47)

static func calculate(hull: Dictionary, assignments: Dictionary, components: Dictionary, combat_config: Dictionary = {}) -> Dictionary:
	var combat := get_combat_data(combat_config)
	var spatial_scale := _spatial_scale(combat)
	var mount_classes: Dictionary = combat.get("mount_classes", {})
	var damage_types: Dictionary = combat.get("damage_types", {})
	var defense_config: Dictionary = combat.get("defense", {})
	var slot_keys := slot_keys_for_hull(hull)
	var valid_assignments: Dictionary = {}
	var assigned_modules: Array[Dictionary] = []
	var unfilled_slots: Array[String] = []
	var weapons: Array[Dictionary] = []
	var counts: Dictionary = {}
	var category_counts: Dictionary = {}
	for category in CATEGORY_ORDER:
		category_counts[category] = 0

	var component_mass: float = 0.0
	var component_cost: int = 0
	var component_build_time: float = 0.0
	var component_crew: int = 0
	var power_used: float = 0.0
	var power_generated: float = 0.0
	var armor_added: float = 0.0
	var shield_capacity: float = 0.0
	var shield_regen_base: float = 0.0
	var shield_regen_bonus: float = 0.0
	var hull_repair: float = 0.0
	var thrust: float = 0.0
	var range_bonus: float = 0.0
	var accuracy_bonus: float = 0.0
	var turn_rate_bonus: float = 0.0

	for slot_key in slot_keys:
		var parts: PackedStringArray = slot_key.split("_")
		var category: String = parts[0]
		var component_id: String = str(assignments.get(slot_key, "")).strip_edges()
		if component_id.is_empty() or not components.has(component_id):
			unfilled_slots.append(slot_key)
			continue
		var component: Dictionary = components[component_id]
		if str(component.get("category", "")) != category:
			unfilled_slots.append(slot_key)
			continue

		valid_assignments[slot_key] = component_id
		counts[component_id] = int(counts.get(component_id, 0)) + 1
		category_counts[category] = int(category_counts.get(category, 0)) + 1
		var component_name: String = str(component.get("name", component_id))
		assigned_modules.append({
			"slot": slot_key,
			"category": category,
			"component_id": component_id,
			"name": component_name
		})

		component_mass += float(component.get("mass", 0.0))
		component_cost += int(component.get("cost", 0))
		component_build_time += float(component.get("build_time", 0.0))
		component_crew += int(component.get("crew", 0))
		power_used += float(component.get("power_draw", 0.0))
		power_generated += float(component.get("power_generated", 0.0))
		armor_added += float(component.get("armor", 0.0))
		shield_capacity += float(component.get("shield_capacity", 0.0))
		shield_regen_base += float(component.get("shield_regen", 0.0))
		shield_regen_bonus += float(component.get("shield_regen_bonus", 0.0))
		hull_repair += float(component.get("hull_repair", 0.0))
		thrust += float(component.get("thrust", 0.0))
		range_bonus += float(component.get("range_bonus", 0.0))
		accuracy_bonus += float(component.get("accuracy_bonus", 0.0))
		turn_rate_bonus += float(component.get("turn_rate_bonus", 0.0))

		if category == "weapon":
			var mount_class := str(component.get("mount_class", "fixed_forward"))
			var mount_definition: Dictionary = mount_classes.get(mount_class, {})
			var damage_type := str(component.get("damage_type", "energy"))
			var damage_definition: Dictionary = damage_types.get(damage_type, {})
			var shield_penetration := clampf(
				float(damage_definition.get("shield_penetration", 0.0)) + float(component.get("shield_penetration_bonus", 0.0)),
				0.0,
				0.95
			)
			var armor_penetration := maxf(
				0.0,
				float(damage_definition.get("armor_penetration", 0.0)) + float(component.get("armor_penetration_bonus", 0.0))
			)
			weapons.append({
				"slot": slot_key,
				"visual_index": weapons.size(),
				"component_id": component_id,
				"name": component_name,
				"mount_class": mount_class,
				"mount_label": str(mount_definition.get("label", mount_class.capitalize())),
				"yaw_limit_deg": float(component.get("yaw_limit_deg", mount_definition.get("yaw_limit_deg", 0.0))),
				"pitch_limit_deg": float(component.get("pitch_limit_deg", mount_definition.get("pitch_limit_deg", 0.0))),
				"traversal_deg_per_sec": float(component.get("traversal_deg_per_sec", mount_definition.get("traversal_deg_per_sec", 0.0))),
				"tracking_tolerance_deg": float(component.get("tracking_tolerance_deg", mount_definition.get("tracking_tolerance_deg", 0.0))),
				"acquire_time": float(component.get("acquire_time", mount_definition.get("acquire_time", 0.0))),
				"acquiring_timeout": float(component.get("acquiring_timeout", mount_definition.get("acquiring_timeout", 0.0))),
				"rest_yaw_deg": float(component.get("rest_yaw_deg", mount_definition.get("rest_yaw_deg", 0.0))),
				"damage_type": damage_type,
				"shield_penetration": shield_penetration,
				"armor_penetration": armor_penetration,
				"shield_damage_multiplier": float(damage_definition.get("shield_damage_multiplier", 1.0)),
				"armor_damage_multiplier": float(damage_definition.get("armor_damage_multiplier", 1.0)),
				"damage": float(component.get("damage", 0.0)),
				"fire_rate": float(component.get("fire_rate", 0.0)),
				"base_range": float(component.get("range", 0.0)),
				"range": float(component.get("range", 0.0)),
				"projectile_speed": float(component.get("projectile_speed", 140.0)) * spatial_scale,
				"base_accuracy": float(component.get("accuracy", 0.0)),
				"accuracy": 0.0,
				"color": str(component.get("color", "palette:fx.muzzle"))
			})

	var base_mass: float = float(hull.get("base_mass", 0.0))
	var total_mass: float = base_mass + component_mass
	var power_balance: float = power_generated - power_used
	var crew_base: int = int(hull.get("crew_base", 0))
	var crew_capacity: int = int(hull.get("crew_capacity", 0))
	var crew_used: int = crew_base + component_crew
	var thrust_multiplier := maxf(float(hull.get("thrust_multiplier", 1.0)), 0.0)
	var max_speed: float = 0.0
	if total_mass > 0.0:
		max_speed = clampf((thrust * thrust_multiplier / total_mass) * 9.0, 0.0, float(hull.get("max_speed_cap", 30.0))) * spatial_scale
	var turn_rate: float = float(hull.get("base_turn_rate", 30.0)) * (1.0 + turn_rate_bonus)

	var max_weapon_range: float = 0.0
	var weapon_dps: float = 0.0
	var weapon_effective_dps: float = 0.0
	var accuracy_sum: float = 0.0
	var traversal_sum: float = 0.0
	var fixed_mount_count: int = 0
	var turret_mount_count: int = 0
	for index in range(weapons.size()):
		var weapon: Dictionary = weapons[index]
		var effective_range: float = float(weapon["base_range"]) * (1.0 + range_bonus) * spatial_scale
		weapon["range"] = effective_range
		weapon["accuracy"] = clampf(float(weapon["base_accuracy"]) + accuracy_bonus, 0.50, 0.99)
		var base_weapon_dps := float(weapon["damage"]) * float(weapon["fire_rate"])
		weapon["dps"] = base_weapon_dps
		weapon["effective_dps"] = base_weapon_dps * float(weapon["accuracy"])
		weapons[index] = weapon
		max_weapon_range = maxf(max_weapon_range, effective_range)
		weapon_dps += base_weapon_dps
		weapon_effective_dps += float(weapon["effective_dps"])
		accuracy_sum += float(weapon["accuracy"])
		traversal_sum += float(weapon.get("traversal_deg_per_sec", 0.0))
		if str(weapon.get("mount_class", "")) == "turret":
			turret_mount_count += 1
		else:
			fixed_mount_count += 1

	var average_accuracy: float = 0.0
	if weapons.size() > 0:
		average_accuracy = accuracy_sum / float(weapons.size())
	var armor_total: float = float(hull.get("base_armor", 0.0)) + armor_added
	var average_traversal: float = 0.0
	if weapons.size() > 0:
		average_traversal = traversal_sum / float(weapons.size())
	var armor_half_value: float = float(defense_config.get("armor_half_value", 0.0))
	var armor_mitigation_cap: float = float(defense_config.get("armor_mitigation_cap", 0.0))
	var armor_mitigation: float = armor_mitigation_for(armor_total, combat)
	var defense_facings: Array[Dictionary] = []
	for raw_arc in defense_config.get("arcs", []):
		var arc: Dictionary = raw_arc
		var shield_share: float = float(arc.get("shield_share", 0.0))
		var facing_armor: float = armor_total * float(arc.get("armor_multiplier", 0.0))
		var facing_mitigation: float = 0.0
		if facing_armor > 0.0 and armor_half_value > 0.0:
			facing_mitigation = minf(armor_mitigation_cap, facing_armor / (facing_armor + armor_half_value))
		defense_facings.append({
			"id": str(arc.get("id", "")),
			"label": str(arc.get("label", "")),
			"center_deg": float(arc.get("center_deg", 0.0)),
			"width_deg": float(arc.get("width_deg", 90.0)),
			"shield_max": shield_capacity * shield_share,
			"shield_regen": shield_regen_base * (1.0 + shield_regen_bonus) * shield_share,
			"armor": facing_armor,
			"armor_mitigation": facing_mitigation
		})
	var effective_shield_regen: float = shield_regen_base * (1.0 + shield_regen_bonus)
	var total_cost: int = int(hull.get("base_cost", 0)) + component_cost
	var total_build_time: float = float(hull.get("build_time", 0.0)) + component_build_time
	var slots_total: int = slot_keys.size()

	return {
		"hull_id": str(hull.get("id", "")),
		"hull_name": str(hull.get("name", "Unknown Hull")),
		"role": str(hull.get("role", "")),
		"assignments": valid_assignments,
		"assigned_modules": assigned_modules,
		"unfilled_slots": unfilled_slots,
		"counts": counts,
		"category_counts": category_counts,
		"engine_count": int(category_counts.get("engine", 0)),
		"shield_count": int(category_counts.get("shield", 0)),
		"slots_total": slots_total,
		"slots_filled": slots_total - unfilled_slots.size(),
		"slots_empty": unfilled_slots.size(),
		"weapons": weapons,
		"weapon_count": weapons.size(),
		"weapon_dps": weapon_dps,
		"weapon_effective_dps": weapon_effective_dps,
		"max_weapon_range": max_weapon_range,
		"average_traversal_deg_per_sec": average_traversal,
		"fixed_mount_count": fixed_mount_count,
		"turret_mount_count": turret_mount_count,
		"sensor_range": maxf(110.0 * spatial_scale, max_weapon_range + 30.0 * spatial_scale),
		"average_accuracy": average_accuracy,
		"mass": total_mass,
		"base_mass": base_mass,
		"thrust": thrust,
		"max_speed": max_speed,
		"turn_rate": turn_rate,
		"power_generated": power_generated,
		"power_used": power_used,
		"power_balance": power_balance,
		"crew_base": crew_base,
		"crew_used": crew_used,
		"crew_capacity": crew_capacity,
		"hull_hp": float(hull.get("base_hull", 0.0)),
		"armor": armor_total,
		"armor_mitigation": armor_mitigation,
		"defense_facings": defense_facings,
		"shield_capacity": shield_capacity,
		"shield_regen": effective_shield_regen,
		"hull_repair": hull_repair,
		"cost": total_cost,
		"build_time": total_build_time
	}

static func validate(hull: Dictionary, stats: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var engine_count: int = int(stats.get("engine_count", 0))
	var weapon_count: int = int(stats.get("weapon_count", 0))
	var power_generated: float = float(stats.get("power_generated", 0.0))
	var power_used: float = float(stats.get("power_used", 0.0))
	var power_balance: float = float(stats.get("power_balance", 0.0))
	var crew_used: int = int(stats.get("crew_used", 0))
	var crew_capacity: int = int(stats.get("crew_capacity", 0))

	if engine_count == 0:
		errors.append("No engines installed. The ship cannot maneuver.")
	if power_balance < -0.001:
		errors.append("Power deficit: %.0f more power is needed." % absf(power_balance))
	elif power_generated > 0.0 and power_used / power_generated > 0.95:
		warnings.append("Power margin is under 5 percent.")
	if crew_used > crew_capacity:
		errors.append("Crew overflow: %d crew required, %d bunks available." % [crew_used, crew_capacity])
	if weapon_count == 0:
		warnings.append("No weapons installed. This hull cannot fight.")
	if engine_count > 0 and float(stats.get("max_speed", 0.0)) < 5.0:
		warnings.append("Low thrust-to-mass ratio. The ship will be very slow.")
	if int(stats.get("slots_empty", 0)) > 0:
		warnings.append("%d empty slot(s) remain." % int(stats.get("slots_empty", 0)))

	return {
		"errors": errors,
		"warnings": warnings,
		"valid": errors.is_empty()
	}

static func calculate_design(hull: Dictionary, design: ShipDesign, components: Dictionary, combat_config: Dictionary = {}, shipbuilding_config: Dictionary = {}, live_evaluation: Dictionary = {}) -> Dictionary:
	return calculate_graph(hull, design, components, combat_config, shipbuilding_config, live_evaluation)

static func evaluate_design(hull: Dictionary, design: ShipDesign, components: Dictionary, combat_config: Dictionary = {}, shipbuilding_config: Dictionary = {}, live_evaluation: Dictionary = {}) -> Dictionary:
	var stats := calculate_design(hull, design, components, combat_config, shipbuilding_config, live_evaluation)
	var validation := validate_graph(hull, stats, design, shipbuilding_config)
	return {
		"stats": stats,
		"validation": validation
	}

## Design-time fuel-feed redundancy: does every engine have a private route,
## or do several feeds share one trunk (a single point of failure)?
static func _fuel_feed_redundancy(network: Dictionary, data: Dictionary) -> Dictionary:
	var component_map: Dictionary = FuelRouteTopologyScript.module_component_map(network.get("modules", []))
	var graph: Dictionary = FuelRouteTopologyScript.build(network.get("active_links", []), data, component_map)
	var redundancy: Dictionary = graph.get("redundancy", {}) if graph.get("redundancy", {}) is Dictionary else {}
	var pairs: Array[Dictionary] = FuelRouteTopologyScript.shared_feed_pairs(graph)
	var feeds: Array[Dictionary] = []
	for raw_pair in pairs:
		if not (raw_pair is Dictionary):
			continue
		var pair: Dictionary = raw_pair
		var links: Dictionary = graph.get("links", {})
		var first: Dictionary = links.get(str((pair.get("links", []) as Array)[0]), {}) if not (pair.get("links", []) as Array).is_empty() else {}
		var second: Dictionary = links.get(str((pair.get("links", []) as Array)[1]), {}) if (pair.get("links", []) as Array).size() > 1 else {}
		var first_consumer := str(first.get("consumer_part", ""))
		var second_consumer := str(second.get("consumer_part", ""))
		if first_consumer.is_empty() or second_consumer.is_empty() or first_consumer == second_consumer:
			continue
		feeds.append({
			"first_consumer": first_consumer,
			"second_consumer": second_consumer,
			"first_link": str(first.get("id", "")),
			"second_link": str(second.get("id", "")),
			"shared_meters": float(pair.get("length_m", 0.0))
		})
	feeds.sort_custom(func(first, second):
		return "%s|%s" % [str(first.get("first_consumer", "")), str(first.get("second_consumer", ""))] \
			< "%s|%s" % [str(second.get("first_consumer", "")), str(second.get("second_consumer", ""))]
	)
	var summary := redundancy.duplicate(true)
	summary["shared_feeds"] = feeds
	summary["redundant"] = bool(summary.get("redundant", true)) and feeds.is_empty()
	summary["mode"] = "independent" if feeds.is_empty() else "shared"
	return summary

static func calculate_graph(hull: Dictionary, source, components: Dictionary, combat_config: Dictionary = {}, shipbuilding_config: Dictionary = {}, live_evaluation: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(shipbuilding_config)
	var combat := get_combat_data(combat_config)
	var spatial_scale := _spatial_scale(combat)
	var mount_classes: Dictionary = combat.get("mount_classes", {})
	var damage_types: Dictionary = combat.get("damage_types", {})
	var defense_config: Dictionary = combat.get("defense", {})
	var load_result := LoadSolver.solve(source, components, data, combat)
	var network := ResourceNetworkScript.analyze(source, components, data)
	var systems_config: Dictionary = combat.get("systems", {}) if combat.get("systems", {}) is Dictionary else {}
	var systems_enabled := bool(systems_config.get("enabled", true))
	var live_result: Dictionary = live_evaluation
	if live_result.is_empty():
		if systems_enabled:
			live_result = ResourceNetworkScript.evaluate_live(source, null, components, data)
		else:
			live_result = {"module_states": {}, "link_states": {}, "supplies": {}}
	var live_module_states: Dictionary = live_result.get("module_states", {}) if live_result.get("module_states", {}) is Dictionary else {}
	var resolved_modules: Array = load_result.get("resolved_modules", [])
	var valid_assignments: Dictionary = {}
	var assigned_modules: Array[Dictionary] = []
	var weapons: Array[Dictionary] = []
	var counts: Dictionary = {}
	var category_counts: Dictionary = {}
	for category in CATEGORY_ORDER:
		category_counts[category] = 0
	var component_mass := 0.0
	var component_cost := 0
	var component_build_time := 0.0
	var component_crew := 0
	var power_used := 0.0
	var power_generated := 0.0
	var armor_added := 0.0
	var shield_capacity := 0.0
	var shield_regen_base := 0.0
	var shield_regen_bonus := 0.0
	var hull_repair := 0.0
	var range_bonus := 0.0
	var accuracy_bonus := 0.0
	var turn_rate_bonus := 0.0
	var installed_shield_capacity := 0.0
	var installed_shield_regen_base := 0.0
	var installed_shield_regen_bonus := 0.0
	var installed_hull_repair := 0.0
	var installed_range_bonus := 0.0
	var installed_accuracy_bonus := 0.0
	var installed_turn_rate_bonus := 0.0
	var online_thrust_vector := Vector3.ZERO
	var offline_modules: Array[String] = []
	var armor_by_facing: Dictionary = (load_result.get("armor_by_facing", {}) as Dictionary).duplicate(true)
	for raw_arc in defense_config.get("arcs", []):
		var arc_id := str((raw_arc as Dictionary).get("id", ""))
		if not armor_by_facing.has(arc_id):
			armor_by_facing[arc_id] = 0.0

	for raw_entry in resolved_modules:
		var entry: Dictionary = raw_entry
		if not bool(entry.get("component_valid", false)):
			continue
		var component: Dictionary = entry.get("component", {})
		var component_id := str(entry.get("type", ""))
		var component_name := str(component.get("name", component_id))
		var category := str(component.get("category", ""))
		var module_id := str(entry.get("id", ""))
		var category_index := int(category_counts.get(category, 0))
		category_counts[category] = category_index + 1
		counts[component_id] = int(counts.get(component_id, 0)) + 1
		valid_assignments[module_id] = component_id
		var module_live: Dictionary = live_module_states.get(module_id, {}) if live_module_states.get(module_id, {}) is Dictionary else {}
		var module_online := bool(module_live.get("online", true)) if not module_live.is_empty() else true
		if not module_online:
			offline_modules.append(module_id)
		assigned_modules.append({
			"slot": module_id,
			"module_id": module_id,
			"node": str(entry.get("node", "")),
			"category": category,
			"component_id": component_id,
			"name": component_name,
			"normal": entry.get("normal_array", [1.0, 0.0, 0.0]),
			"mount_origin": entry.get("combat_origin", Vector3.ZERO),
			"mount_normal": entry.get("combat_normal", Vector3(0.0, 0.0, -1.0)),
			"online": module_online,
			"power": bool(module_live.get("power", true)),
			"fuel": module_live.get("fuel", null)
		})
		component_mass += float(component.get("mass", 0.0))
		component_cost += int(component.get("cost", 0))
		component_build_time += float(component.get("build_time", 0.0))
		component_crew += int(component.get("crew", 0))
		power_used += float(component.get("power_draw", 0.0))
		power_generated += float(component.get("power_generated", 0.0))
		armor_added += float(component.get("armor", 0.0))
		installed_shield_capacity += float(component.get("shield_capacity", 0.0))
		installed_shield_regen_base += float(component.get("shield_regen", 0.0))
		installed_shield_regen_bonus += float(component.get("shield_regen_bonus", 0.0))
		installed_hull_repair += float(component.get("hull_repair", 0.0))
		installed_range_bonus += float(component.get("range_bonus", 0.0))
		installed_accuracy_bonus += float(component.get("accuracy_bonus", 0.0))
		installed_turn_rate_bonus += float(component.get("turn_rate_bonus", 0.0))
		if module_online:
			shield_capacity += float(component.get("shield_capacity", 0.0))
			shield_regen_base += float(component.get("shield_regen", 0.0))
			shield_regen_bonus += float(component.get("shield_regen_bonus", 0.0))
			hull_repair += float(component.get("hull_repair", 0.0))
			range_bonus += float(component.get("range_bonus", 0.0))
			accuracy_bonus += float(component.get("accuracy_bonus", 0.0))
			turn_rate_bonus += float(component.get("turn_rate_bonus", 0.0))
			if category == "engine":
				var thrust_vector_entry = entry.get("thrust_vector", Vector3.ZERO)
				if thrust_vector_entry is Vector3:
					online_thrust_vector += thrust_vector_entry

		if category == "armor" and float(component.get("armor", 0.0)) > 0.0:
			var armor_weights := PanelSystem.arc_weights_for_normal(entry.get("normal", Vector3.ZERO), combat, data)
			for arc_id in armor_weights.keys():
				armor_by_facing[arc_id] = float(armor_by_facing.get(arc_id, 0.0)) + float(component.get("armor", 0.0)) * float(armor_weights[arc_id])

		if category == "weapon":
			var mount_class := str(component.get("mount_class", "fixed_forward"))
			var mount_definition: Dictionary = mount_classes.get(mount_class, {})
			var damage_type := str(component.get("damage_type", "energy"))
			var damage_definition: Dictionary = damage_types.get(damage_type, {})
			var shield_penetration := clampf(
				float(damage_definition.get("shield_penetration", 0.0)) + float(component.get("shield_penetration_bonus", 0.0)),
				0.0,
				0.95
			)
			var armor_penetration := maxf(
				0.0,
				float(damage_definition.get("armor_penetration", 0.0)) + float(component.get("armor_penetration_bonus", 0.0))
			)
			var combat_normal: Vector3 = entry.get("combat_normal", Vector3(0.0, 0.0, -1.0))
			weapons.append({
				"slot": module_id,
				"module_id": module_id,
				"node": str(entry.get("node", "")),
				"visual_index": weapons.size(),
				"component_id": component_id,
				"name": component_name,
				"mount_class": mount_class,
				"mount_label": str(mount_definition.get("label", mount_class.capitalize())),
				"mount_origin": entry.get("combat_origin", Vector3.ZERO),
				"mount_normal": combat_normal,
				"mount_normal_graph": entry.get("normal", Vector3.RIGHT),
				"hardpoint_orientation": str(entry.get("normal_face", "+x")),
				"yaw_limit_deg": float(component.get("yaw_limit_deg", mount_definition.get("yaw_limit_deg", 0.0))),
				"pitch_limit_deg": float(component.get("pitch_limit_deg", mount_definition.get("pitch_limit_deg", 0.0))),
				"traversal_deg_per_sec": float(component.get("traversal_deg_per_sec", mount_definition.get("traversal_deg_per_sec", 0.0))),
				"tracking_tolerance_deg": float(component.get("tracking_tolerance_deg", mount_definition.get("tracking_tolerance_deg", 0.0))),
				"acquire_time": float(component.get("acquire_time", mount_definition.get("acquire_time", 0.0))),
				"acquiring_timeout": float(component.get("acquiring_timeout", mount_definition.get("acquiring_timeout", 0.0))),
				"rest_yaw_deg": float(component.get("rest_yaw_deg", mount_definition.get("rest_yaw_deg", 0.0))),
				"damage_type": damage_type,
				"shield_penetration": shield_penetration,
				"armor_penetration": armor_penetration,
				"shield_damage_multiplier": float(damage_definition.get("shield_damage_multiplier", 1.0)),
				"armor_damage_multiplier": float(damage_definition.get("armor_damage_multiplier", 1.0)),
				"damage": float(component.get("damage", 0.0)),
				"fire_rate": float(component.get("fire_rate", 0.0)),
				"base_range": float(component.get("range", 0.0)),
				"range": float(component.get("range", 0.0)),
				"projectile_speed": float(component.get("projectile_speed", 140.0)) * spatial_scale,
				"base_accuracy": float(component.get("accuracy", 0.0)),
				"accuracy": 0.0,
				"color": str(component.get("color", "palette:fx.muzzle")),
				"online": module_online,
				"power": bool(module_live.get("power", true)),
				"fuel": module_live.get("fuel", null)
			})

	var total_mass := float(load_result.get("total_mass", 0.0))
	var installed_thrust_vector: Vector3 = load_result.get("total_thrust_vector", Vector3.ZERO)
	var thrust_vector: Vector3 = online_thrust_vector if not live_module_states.is_empty() else installed_thrust_vector
	var installed_thrust := installed_thrust_vector.length()
	var thrust := thrust_vector.length()
	if live_module_states.is_empty() and systems_enabled:
		thrust = 0.0
	var physics: Dictionary = data.get("physics", {})
	var thrust_multiplier := maxf(float(hull.get("thrust_multiplier", 1.0)), 0.0)
	var max_speed := 0.0
	var installed_max_speed := 0.0
	if total_mass > 0.0:
		max_speed = clampf((thrust * thrust_multiplier / total_mass) * float(physics.get("max_speed_thrust_factor", 0.0)), 0.0, float(hull.get("max_speed_cap", 30.0))) * spatial_scale
		installed_max_speed = clampf((installed_thrust * thrust_multiplier / total_mass) * float(physics.get("max_speed_thrust_factor", 0.0)), 0.0, float(hull.get("max_speed_cap", 30.0))) * spatial_scale
	var twr := 0.0
	var installed_twr := 0.0
	if total_mass > 0.0 and float(physics.get("twr_gravity", 0.0)) > 0.0:
		twr = thrust / (total_mass * float(physics.get("twr_gravity", 0.0)))
		installed_twr = installed_thrust / (total_mass * float(physics.get("twr_gravity", 0.0)))
	var thrust_to_mass_ratio := thrust / total_mass if total_mass > 0.0 else 0.0
	var turn_rate: float = float(hull.get("base_turn_rate", 30.0)) * (1.0 + turn_rate_bonus)
	var installed_turn_rate: float = float(hull.get("base_turn_rate", 30.0)) * (1.0 + installed_turn_rate_bonus)
	var power_balance: float = power_generated - power_used
	var crew_base: int = int(hull.get("crew_base", 0))
	var crew_capacity: int = int(hull.get("crew_capacity", 0))
	var crew_used: int = crew_base + component_crew

	var max_weapon_range := 0.0
	var installed_max_weapon_range := 0.0
	var weapon_dps := 0.0
	var installed_weapon_dps := 0.0
	var weapon_effective_dps := 0.0
	var installed_weapon_effective_dps := 0.0
	var accuracy_sum := 0.0
	var installed_accuracy_sum := 0.0
	var online_weapon_count := 0
	var traversal_sum := 0.0
	var fixed_mount_count := 0
	var turret_mount_count := 0
	for index in range(weapons.size()):
		var weapon: Dictionary = weapons[index]
		var weapon_online := bool(weapon.get("online", true))
		var effective_range: float = float(weapon["base_range"]) * (1.0 + range_bonus) * spatial_scale
		var installed_range: float = float(weapon["base_range"]) * (1.0 + installed_range_bonus) * spatial_scale
		weapon["range"] = effective_range
		weapon["installed_range"] = installed_range
		weapon["accuracy"] = clampf(float(weapon["base_accuracy"]) + accuracy_bonus, 0.50, 0.99)
		weapon["installed_accuracy"] = clampf(float(weapon["base_accuracy"]) + installed_accuracy_bonus, 0.50, 0.99)
		var base_weapon_dps := float(weapon["damage"]) * float(weapon["fire_rate"])
		weapon["dps"] = base_weapon_dps
		weapon["effective_dps"] = base_weapon_dps * float(weapon["accuracy"])
		weapons[index] = weapon
		installed_max_weapon_range = maxf(installed_max_weapon_range, installed_range)
		installed_weapon_dps += base_weapon_dps
		installed_weapon_effective_dps += base_weapon_dps * float(weapon["installed_accuracy"])
		installed_accuracy_sum += float(weapon["installed_accuracy"])
		traversal_sum += float(weapon.get("traversal_deg_per_sec", 0.0))
		if str(weapon.get("mount_class", "")) == "turret":
			turret_mount_count += 1
		else:
			fixed_mount_count += 1
		if weapon_online:
			online_weapon_count += 1
			max_weapon_range = maxf(max_weapon_range, effective_range)
			weapon_dps += base_weapon_dps
			weapon_effective_dps += float(weapon["effective_dps"])
			accuracy_sum += float(weapon["accuracy"])

	var average_accuracy := accuracy_sum / float(online_weapon_count) if online_weapon_count > 0 else 0.0
	var installed_average_accuracy := installed_accuracy_sum / float(weapons.size()) if weapons.size() > 0 else 0.0
	var average_traversal := traversal_sum / float(weapons.size()) if weapons.size() > 0 else 0.0
	var total_armor := 0.0
	for arc_id in armor_by_facing.keys():
		total_armor += float(armor_by_facing[arc_id])
	var armor_half_value := float(defense_config.get("armor_half_value", 0.0))
	var armor_mitigation_cap := float(defense_config.get("armor_mitigation_cap", 0.0))
	var armor_mitigation := armor_mitigation_for(total_armor, combat)
	var defense_facings: Array[Dictionary] = []
	for raw_arc in defense_config.get("arcs", []):
		var arc: Dictionary = raw_arc
		var arc_id := str(arc.get("id", ""))
		var shield_share := float(arc.get("shield_share", 0.0))
		var facing_armor := float(armor_by_facing.get(arc_id, 0.0))
		var facing_mitigation := 0.0
		if facing_armor > 0.0 and armor_half_value > 0.0:
			facing_mitigation = minf(armor_mitigation_cap, facing_armor / (facing_armor + armor_half_value))
		defense_facings.append({
			"id": arc_id,
			"label": str(arc.get("label", "")),
			"center_deg": float(arc.get("center_deg", 0.0)),
			"width_deg": float(arc.get("width_deg", 90.0)),
			"shield_max": shield_capacity * shield_share,
			"shield_regen": shield_regen_base * (1.0 + shield_regen_bonus) * shield_share,
			"shield_online": shield_capacity > 0.001,
			"armor": facing_armor,
			"armor_mitigation": facing_mitigation,
			"panel_armor": float((load_result.get("armor_by_facing", {}) as Dictionary).get(arc_id, 0.0))
		})
	var effective_shield_regen := shield_regen_base * (1.0 + shield_regen_bonus)
	var installed_shield_regen := installed_shield_regen_base * (1.0 + installed_shield_regen_bonus)
	var construction: Dictionary = data.get("construction", {})
	var edge_build_time := 0.0
	var node_lookup := _graph_node_map(source)
	for raw_edge in _graph_array(source, "edges"):
		var edge: Dictionary = raw_edge
		var first: Dictionary = node_lookup.get(str(edge.get("a", "")), {})
		var second: Dictionary = node_lookup.get(str(edge.get("b", "")), {})
		if first.is_empty() or second.is_empty():
			continue
		var length := SkeletonGraph.array_to_vector(first.get("pos", [])).distance_to(SkeletonGraph.array_to_vector(second.get("pos", [])))
		edge_build_time += length * float(construction.get("girder_build_seconds_per_length", 0.0))
	var panel_build_time := float(load_result.get("panel_result", {}).get("area", 0.0)) * float(construction.get("panel_build_seconds_per_area", 0.0))
	var total_cost: int = int(hull.get("base_cost", 0)) + component_cost + roundi(float(load_result.get("edge_cost", 0.0)) + float(load_result.get("panel_cost", 0.0)) + float(load_result.get("link_cost", 0.0)))
	var total_build_time: float = float(hull.get("build_time", 0.0)) + component_build_time + edge_build_time + panel_build_time
	var budget := MaterialLibrary.get_hull_budget(str(hull.get("id", "")), data)
	var slots_total := int(budget.get("max_module_slots", 0))
	var slots_filled := assigned_modules.size()
	var usable_fuel := float(network.get("usable_fuel", 0.0))
	var weighted_isp := float(network.get("weighted_isp", 0.0))
	var delta_v := ResourceNetworkScript.compute_delta_v(total_mass, usable_fuel, weighted_isp, data)
	var live_warnings: Array = (network.get("warnings", []) as Array).duplicate()
	if systems_enabled and weapons.size() > 0 and online_weapon_count == 0:
		if not live_warnings.has("No powered weapons online."):
			live_warnings.append("No powered weapons online.")
	var live_link_states: Dictionary = live_result.get("link_states", {}) if live_result.get("link_states", {}) is Dictionary else {}
	var connectivity_summary := {
		"power_consumer_count": int(network.get("power_consumer_count", 0)),
		"powered_consumer_count": int(network.get("powered_consumer_count", 0)),
		"fuel_connected": bool(network.get("fuel_connected", false)),
		"total_fuel_capacity": float(network.get("total_fuel_capacity", 0.0)),
		"usable_fuel": usable_fuel,
		"engine_count": int(network.get("engine_count", 0)),
		"connected_engine_count": int(network.get("connected_engine_count", 0)),
		"adjacent_connection_count": (network.get("adjacent_connections", []) as Array).size(),
		"active_link_count": (network.get("active_links", []) as Array).size(),
		"blocked_link_count": (network.get("blocked_links", []) as Array).size(),
		"live_active_link_count": _count_state(live_link_states, "active"),
		"live_blocked_link_count": _count_state(live_link_states, "blocked"),
		"live_orphaned_link_count": _count_state(live_link_states, "orphaned"),
		"online_module_count": assigned_modules.size() - offline_modules.size(),
		"offline_module_count": offline_modules.size(),
		"warning_count": live_warnings.size()
	}
	return {
		"graph_mode": true,
		"hull_id": str(hull.get("id", "")),
		"hull_name": str(hull.get("name", "Unknown Hull")),
		"role": str(hull.get("role", "")),
		"assignments": valid_assignments,
		"assigned_modules": assigned_modules,
		"unfilled_slots": [],
		"counts": counts,
		"category_counts": category_counts,
		"engine_count": int(category_counts.get("engine", 0)),
		"shield_count": int(category_counts.get("shield", 0)),
		"slots_total": slots_total,
		"slots_filled": slots_filled,
		"slots_empty": maxi(0, slots_total - slots_filled),
		"node_count": _graph_array(source, "nodes").size(),
		"edge_count": _graph_array(source, "edges").size(),
		"panel_count": int(load_result.get("panel_result", {}).get("panel_count", 0)),
		"module_count": slots_filled,
		"weapons": weapons,
		"weapon_count": weapons.size(),
		"online_weapon_count": online_weapon_count,
		"weapon_dps": weapon_dps,
		"weapon_effective_dps": weapon_effective_dps,
		"installed_weapon_dps": installed_weapon_dps,
		"installed_weapon_effective_dps": installed_weapon_effective_dps,
		"max_weapon_range": max_weapon_range,
		"installed_max_weapon_range": installed_max_weapon_range,
		"average_traversal_deg_per_sec": average_traversal,
		"fixed_mount_count": fixed_mount_count,
		"turret_mount_count": turret_mount_count,
		"sensor_range": maxf(110.0 * spatial_scale, max_weapon_range + 30.0 * spatial_scale),
		"installed_sensor_range": maxf(110.0 * spatial_scale, installed_max_weapon_range + 30.0 * spatial_scale),
		"average_accuracy": average_accuracy,
		"installed_average_accuracy": installed_average_accuracy,
		"module_states": live_module_states.duplicate(true),
		"link_states": live_link_states.duplicate(true),
		"supplies": (live_result.get("supplies", {}) as Dictionary).duplicate(true),
		"fuel_feed_redundancy": _fuel_feed_redundancy(network, data),
		"offline_modules": offline_modules.duplicate(),
		"offline_module_count": offline_modules.size(),
		"online_module_count": assigned_modules.size() - offline_modules.size(),
		"live_evaluation": live_result.duplicate(true),
		"mass": total_mass,
		"base_mass": 0.0,
		"edge_mass": float(load_result.get("edge_mass", 0.0)),
		"panel_mass": float(load_result.get("panel_mass", 0.0)),
		"module_mass": float(load_result.get("module_mass", 0.0)),
		"link_mass": float(load_result.get("link_mass", 0.0)),
		"thrust": thrust,
		"thrust_vector": thrust_vector,
		"installed_thrust": installed_thrust,
		"installed_thrust_vector": installed_thrust_vector,
		"thrust_to_mass_ratio": thrust_to_mass_ratio,
		"twr": twr,
		"installed_twr": installed_twr,
		"max_speed": max_speed,
		"installed_max_speed": installed_max_speed,
		"turn_rate": turn_rate,
		"installed_turn_rate": installed_turn_rate,
		"range_bonus": range_bonus,
		"accuracy_bonus": accuracy_bonus,
		"turn_rate_bonus": turn_rate_bonus,
		"shield_regen_bonus": shield_regen_bonus,
		"installed_range_bonus": installed_range_bonus,
		"installed_accuracy_bonus": installed_accuracy_bonus,
		"installed_turn_rate_bonus": installed_turn_rate_bonus,
		"installed_shield_regen_bonus": installed_shield_regen_bonus,
		"power_generated": power_generated,
		"power_used": power_used,
		"power_balance": power_balance,
		"crew_base": crew_base,
		"crew_used": crew_used,
		"crew_capacity": crew_capacity,
		"hull_hp": float(hull.get("base_hull", 0.0)),
		"armor": total_armor,
		"armor_mitigation": armor_mitigation,
		"armor_by_facing": armor_by_facing,
		"defense_facings": defense_facings,
		"shield_capacity": shield_capacity,
		"shield_regen": effective_shield_regen,
		"installed_shield_capacity": installed_shield_capacity,
		"installed_shield_regen": installed_shield_regen,
		"hull_repair": hull_repair,
		"installed_hull_repair": installed_hull_repair,
		"cost": total_cost,
		"link_cost": float(load_result.get("link_cost", 0.0)),
		"build_time": total_build_time,
		"fuel_capacity": float(network.get("total_fuel_capacity", 0.0)),
		"usable_fuel": usable_fuel,
		"fuel_mass": usable_fuel,
		"wet_mass": total_mass + usable_fuel,
		"fuel_connected": bool(network.get("fuel_connected", false)),
		"weighted_isp": weighted_isp,
		"delta_v": delta_v,
		"connectivity": connectivity_summary,
		"resource_warnings": live_warnings,
		"load_result": load_result,
		"edge_results": load_result.get("edge_results", []),
		"max_stress_ratio": float(load_result.get("max_stress_ratio", 0.0)),
		"overstressed_edges": load_result.get("overstressed_edges", []),
		"center_of_mass": load_result.get("center_of_mass", Vector3.ZERO),
		"torque": load_result.get("torque", Vector3.ZERO),
		"torque_magnitude": float(load_result.get("torque_magnitude", 0.0)),
		"budget": budget
	}

static func _spatial_scale(combat: Dictionary) -> float:
	var scale := float(combat.get("engagement_scale", 1.0))
	if not is_finite(scale) or scale <= 0.0:
		return 1.0
	return scale

static func validate_graph(hull: Dictionary, stats: Dictionary, source, shipbuilding_config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibrary.load_config(shipbuilding_config)
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var engine_count := int(stats.get("engine_count", 0))
	var weapon_count := int(stats.get("weapon_count", 0))
	var power_generated := float(stats.get("power_generated", 0.0))
	var power_used := float(stats.get("power_used", 0.0))
	var power_balance := float(stats.get("power_balance", 0.0))
	var crew_used := int(stats.get("crew_used", 0))
	var crew_capacity := int(stats.get("crew_capacity", 0))
	var connectivity := ConnectivityChecker.analyze(source, data)
	if not bool(connectivity.get("core_present", false)):
		errors.append("Core node '%s' is missing." % str(connectivity.get("core_id", "core")))
	if not bool(connectivity.get("connected", false)):
		var orphan_nodes: Array = connectivity.get("orphan_nodes", [])
		var orphan_edges: Array = connectivity.get("orphan_edges", [])
		if not orphan_nodes.is_empty() or not orphan_edges.is_empty():
			errors.append("Disconnected structure: orphaned nodes [%s], orphaned edges [%s]." % [", ".join(orphan_nodes), ", ".join(orphan_edges)])
	var invalid_edges: Array = connectivity.get("invalid_edges", [])
	if not invalid_edges.is_empty():
		errors.append("Edges reference missing nodes: %s." % ", ".join(invalid_edges))
	var orphan_panels: Array = connectivity.get("orphan_panels", [])
	if not orphan_panels.is_empty():
		errors.append("Panels reference invalid or disconnected edges: %s." % ", ".join(orphan_panels))
	var orphan_modules: Array = connectivity.get("orphan_modules", [])
	if not orphan_modules.is_empty():
		errors.append("Modules reference invalid or disconnected nodes: %s." % ", ".join(orphan_modules))
	var budget: Dictionary = stats.get("budget", MaterialLibrary.get_hull_budget(str(stats.get("hull_id", "")), data))
	var budget_checks := [
		["node_count", "max_nodes", "node"],
		["edge_count", "max_edges", "edge"],
		["module_count", "max_module_slots", "module slot"]
	]
	for check in budget_checks:
		var actual := float(stats.get(str(check[0]), 0.0))
		var limit := int(budget.get(str(check[1]), 0))
		if limit > 0 and actual > float(limit):
			errors.append("Hull budget exceeded: %d %ss used, maximum is %d." % [int(actual), str(check[2]), limit])
	if not budget.is_empty():
		var max_mass := float(budget.get("max_mass", 0.0))
		if max_mass > 0.0 and float(stats.get("mass", 0.0)) > max_mass + 0.001:
			errors.append("Hull mass budget exceeded: %.1f t, maximum is %.1f t." % [float(stats.get("mass", 0.0)), max_mass])
		var max_cost := int(budget.get("max_cost", 0))
		if max_cost > 0 and int(stats.get("cost", 0)) > max_cost:
			errors.append("Hull cost budget exceeded: %d cr, maximum is %d cr." % [int(stats.get("cost", 0)), max_cost])
	if engine_count == 0:
		errors.append("No engines installed. The ship cannot maneuver.")
	if power_balance < -0.001:
		errors.append("Power deficit: %.0f more power is needed." % absf(power_balance))
	elif power_generated > 0.0 and power_used / power_generated > 0.95:
		warnings.append("Power margin is under 5 percent.")
	if crew_used > crew_capacity:
		errors.append("Crew overflow: %d crew required, %d bunks available." % [crew_used, crew_capacity])
	if weapon_count == 0:
		warnings.append("No weapons installed. This hull cannot fight.")
	if engine_count > 0 and float(stats.get("max_speed", 0.0)) < 5.0:
		warnings.append("Low thrust-to-mass ratio. The ship will be very slow.")
	if int(stats.get("panel_count", 0)) == 0:
		warnings.append("No hull panels installed. Armor is limited to mounted armor modules.")
	if weapon_count > 0 and int(stats.get("online_weapon_count", weapon_count)) == 0 and not warnings.has("No powered weapons online."):
		warnings.append("No powered weapons online.")
	var redundancy: Dictionary = stats.get("fuel_feed_redundancy", {}) if stats.get("fuel_feed_redundancy", {}) is Dictionary else {}
	if str(redundancy.get("mode", "")) == "shared":
		var shared_feeds: Array = redundancy.get("shared_feeds", []) if redundancy.get("shared_feeds", []) is Array else []
		var feed_count := int(redundancy.get("engine_feed_count", 0))
		if feed_count > 1 and not shared_feeds.is_empty():
			warnings.append("Engine feeds share %d fuel trunk%s: a single rupture disables every engine." % [
				shared_feeds.size(),
				"" if shared_feeds.size() == 1 else "s"
			])
	for raw_warning in stats.get("resource_warnings", []):
		var warning := str(raw_warning)
		if not warning.is_empty() and not warnings.has(warning):
			warnings.append(warning)
	var load_result: Dictionary = stats.get("load_result", {})
	for warning in load_result.get("warnings", []):
		if not warnings.has(str(warning)):
			warnings.append(str(warning))
	return {
		"errors": errors,
		"warnings": warnings,
		"valid": errors.is_empty(),
		"connectivity": connectivity,
		"resource_connectivity": stats.get("connectivity", {})
	}

static func _count_state(entries: Dictionary, state_name: String) -> int:
	var count := 0
	for key in entries.keys():
		if str(entries[key]) == state_name:
			count += 1
	return count

static func _graph_array(source, key: String) -> Array:
	if source == null:
		return []
	if source is Dictionary:
		var raw = (source as Dictionary).get(key, [])
		return raw if raw is Array else []
	var value = source.get(key)
	return value if value is Array else []

static func _graph_node_map(source) -> Dictionary:
	var result: Dictionary = {}
	for raw in _graph_array(source, "nodes"):
		if raw is Dictionary:
			result[str((raw as Dictionary).get("id", ""))] = raw
	return result
