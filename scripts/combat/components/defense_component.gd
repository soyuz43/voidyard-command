class_name DefenseComponent
extends RefCounted

var arcs: Array[Dictionary] = []
var armor_total: float = 0.0
var armor_mitigation_scalar: float = 0.0
var armor_half_value: float = 0.0
var armor_mitigation_cap: float = 0.0
var shield_regen_delay: float = 0.0
var shield_flash_duration: float = 0.0
var deflection_min_armor_ratio: float = 0.0
var deflection_damage_multiplier: float = 1.0
var flash_timer: float = 0.0
var flash_arc_id: String = ""

func setup(stats: Dictionary, combat_config: Dictionary) -> void:
	arcs.clear()
	var defense: Dictionary = combat_config.get("defense", {})
	armor_total = float(stats.get("armor", 0.0))
	armor_mitigation_scalar = float(stats.get("armor_mitigation", ShipCalculator.armor_mitigation_for(armor_total, combat_config)))
	armor_half_value = float(defense.get("armor_half_value", 0.0))
	armor_mitigation_cap = float(defense.get("armor_mitigation_cap", 0.0))
	shield_regen_delay = float(defense.get("shield_regen_delay", 0.0))
	shield_flash_duration = float(defense.get("shield_flash_duration", 0.0))
	var deflection: Dictionary = defense.get("deflection", {})
	deflection_min_armor_ratio = float(deflection.get("min_armor_to_damage_ratio", 0.0))
	deflection_damage_multiplier = float(deflection.get("damage_multiplier", 1.0))

	var shield_capacity := float(stats.get("shield_capacity", 0.0))
	var shield_regen := float(stats.get("shield_regen", 0.0))
	var facing_armor_by_id: Dictionary = {}
	for raw_facing in stats.get("defense_facings", []):
		if raw_facing is Dictionary:
			var facing: Dictionary = raw_facing
			facing_armor_by_id[str(facing.get("id", ""))] = float(facing.get("armor", 0.0))
	for raw_arc in defense.get("arcs", []):
		var arc_def: Dictionary = raw_arc
		var share := float(arc_def.get("shield_share", 0.0))
		var arc_id := str(arc_def.get("id", ""))
		var arc_armor := float(facing_armor_by_id.get(arc_id, armor_total * float(arc_def.get("armor_multiplier", 0.0))))
		var arc_mitigation := _mitigation_for_armor(arc_armor)
		var capacity := shield_capacity * share
		arcs.append({
			"id": arc_id,
			"label": str(arc_def.get("label", "")),
			"center_deg": float(arc_def.get("center_deg", 0.0)),
			"width_deg": float(arc_def.get("width_deg", 90.0)),
			"shield_share": share,
			"shield_hp": capacity,
			"shield_max": capacity,
			"shield_regen": shield_regen * share,
			"online": capacity > 0.001,
			"regen_delay": 0.0,
			"armor_multiplier": float(arc_def.get("armor_multiplier", 0.0)),
			"armor": arc_armor,
			"armor_mitigation": arc_mitigation
		})

func tick(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer = maxf(0.0, flash_timer - delta)
		if flash_timer <= 0.0:
			flash_arc_id = ""
	for arc in arcs:
		if not bool(arc.get("online", true)):
			arc["shield_hp"] = minf(float(arc.get("shield_hp", 0.0)), maxf(float(arc.get("shield_max", 0.0)), 0.0))
			continue
		if float(arc["shield_hp"]) >= float(arc["shield_max"]):
			arc["shield_hp"] = float(arc["shield_max"])
			arc["regen_delay"] = 0.0
			continue
		var delay := float(arc.get("regen_delay", 0.0))
		if delay > 0.0:
			arc["regen_delay"] = maxf(0.0, delay - delta)
		else:
			arc["shield_hp"] = minf(float(arc["shield_max"]), float(arc["shield_hp"]) + float(arc.get("shield_regen", 0.0)) * delta)

func reconfigure(stats: Dictionary, combat_config: Dictionary) -> void:
	var old_hp: Dictionary = {}
	var old_delays: Dictionary = {}
	var old_online: Dictionary = {}
	for arc in arcs:
		var arc_id := str(arc.get("id", ""))
		old_hp[arc_id] = float(arc.get("shield_hp", 0.0))
		old_delays[arc_id] = float(arc.get("regen_delay", 0.0))
		old_online[arc_id] = bool(arc.get("online", true))
	setup(stats, combat_config)
	for index in range(arcs.size()):
		var arc: Dictionary = arcs[index]
		var arc_id := str(arc.get("id", ""))
		var capacity := maxf(float(arc.get("shield_max", 0.0)), 0.0)
		var now_online := bool(arc.get("online", true)) and capacity > 0.001
		arc["online"] = now_online
		var new_hp := minf(maxf(float(old_hp.get(arc_id, 0.0)), 0.0), capacity)
		if not now_online:
			new_hp = 0.0
		arc["shield_hp"] = new_hp
		var delay := float(old_delays.get(arc_id, 0.0))
		if now_online and not bool(old_online.get(arc_id, true)):
			delay = maxf(delay, shield_regen_delay)
		elif not now_online:
			delay = maxf(delay, shield_regen_delay)
		arc["regen_delay"] = delay
		arcs[index] = arc

func resolve_hit(amount: float, impact_direction: Vector3, ship_basis: Basis, damage_profile: Dictionary) -> Dictionary:
	if amount <= 0.0 or arcs.is_empty():
		return _empty_result()
	var arc_index := arc_index_for_impact(impact_direction, ship_basis)
	var arc: Dictionary = arcs[arc_index]
	var arc_id := str(arc.get("id", ""))

	var shield_penetration := clampf(float(damage_profile.get("shield_penetration", 0.0)), 0.0, 0.95)
	var shield_multiplier := maxf(float(damage_profile.get("shield_damage_multiplier", 1.0)), 0.0)
	var shield_bypassed := amount * shield_penetration
	var shieldable := maxf(0.0, amount - shield_bypassed) * shield_multiplier
	var shield_hp := float(arc.get("shield_hp", 0.0))
	var shield_absorbed := minf(shield_hp, shieldable)
	var shield_overflow := maxf(0.0, shieldable - shield_absorbed)
	if shield_absorbed > 0.0:
		arc["shield_hp"] = maxf(0.0, shield_hp - shield_absorbed)
		arc["regen_delay"] = shield_regen_delay
		arcs[arc_index] = arc
		flash_timer = maxf(flash_timer, shield_flash_duration)
		flash_arc_id = arc_id

	var remaining := maxf(0.0, amount - shield_absorbed)
	var armor_penetration := maxf(0.0, float(damage_profile.get("armor_penetration", 0.0)))
	var effective_armor := maxf(0.0, float(arc.get("armor", 0.0)) - armor_penetration)
	var armor_mitigation := _mitigation_for_armor(effective_armor)
	var deflection_multiplier := 1.0
	var deflected := false
	if effective_armor > 0.0 and remaining > 0.0 and deflection_min_armor_ratio > 0.0:
		var armor_ratio := effective_armor / remaining
		if armor_ratio >= deflection_min_armor_ratio:
			deflection_multiplier = deflection_damage_multiplier
			deflected = true
	var armor_damage_multiplier := maxf(float(damage_profile.get("armor_damage_multiplier", 1.0)), 0.0)
	var hull_damage := remaining * (1.0 - armor_mitigation) * deflection_multiplier * armor_damage_multiplier
	var armor_mitigated := maxf(0.0, remaining - hull_damage)
	var events: Array = []
	if shield_absorbed > 0.0:
		events.append({
			"kind": "shield_hit",
			"arc": arc_id,
			"amount": shield_absorbed,
			"shield_overflow": shield_overflow
		})
	if deflected:
		events.append({
			"kind": "armor_deflect",
			"arc": arc_id,
			"amount": remaining,
			"armor": effective_armor,
			"deflection_multiplier": deflection_multiplier
		})

	return {
		"arc": arc_id,
		"shield_arc": arc_id,
		"armor_arc": arc_id,
		"shield_absorbed": shield_absorbed,
		"shield_bypassed": shield_bypassed,
		"shield_overflow": shield_overflow,
		"remaining_after_shield": remaining,
		"armor_mitigated": armor_mitigated,
		"deflection_multiplier": deflection_multiplier,
		"hull_damage": hull_damage,
		"shield_arc_remaining": float(arc.get("shield_hp", 0.0)),
		"arc_armor_mitigation": armor_mitigation,
		"events": events
	}

func arc_index_for_impact(impact_direction: Vector3, ship_basis: Basis) -> int:
	if arcs.is_empty():
		return -1
	if impact_direction.length_squared() <= 0.000001:
		return 0
	var local_to_source := ship_basis.inverse() * (-impact_direction.normalized())
	var angle_deg := rad_to_deg(atan2(local_to_source.x, -local_to_source.z))
	var best_index := 0
	var best_difference := INF
	for index in range(arcs.size()):
		var center := float(arcs[index].get("center_deg", 0.0))
		var difference := absf(wrapf(angle_deg - center, -180.0, 180.0))
		if difference < best_difference:
			best_difference = difference
			best_index = index
	return best_index

func arc_id_for_impact(impact_direction: Vector3, ship_basis: Basis) -> String:
	var index := arc_index_for_impact(impact_direction, ship_basis)
	if index < 0:
		return ""
	return str(arcs[index].get("id", ""))

func get_total_shield() -> float:
	var total := 0.0
	for arc in arcs:
		total += float(arc.get("shield_hp", 0.0))
	return total

func get_total_capacity() -> float:
	var total := 0.0
	for arc in arcs:
		total += float(arc.get("shield_max", 0.0))
	return total

func get_total_regen() -> float:
	var total := 0.0
	for arc in arcs:
		total += float(arc.get("shield_regen", 0.0))
	return total

func get_max_regen_delay() -> float:
	var result := 0.0
	for arc in arcs:
		result = maxf(result, float(arc.get("regen_delay", 0.0)))
	return result

func get_arc(arc_id: String) -> Dictionary:
	for arc in arcs:
		if str(arc.get("id", "")) == arc_id:
			return arc
	return {}

func set_arc_shield(arc_id: String, value: float) -> void:
	for index in range(arcs.size()):
		if str(arcs[index].get("id", "")) == arc_id:
			arcs[index]["shield_hp"] = clampf(value, 0.0, float(arcs[index].get("shield_max", 0.0)))
			return

func clear_shields() -> void:
	for index in range(arcs.size()):
		arcs[index]["shield_hp"] = 0.0
		arcs[index]["regen_delay"] = shield_regen_delay
	flash_timer = 0.0
	flash_arc_id = ""

func _mitigation_for_armor(armor_value: float) -> float:
	if armor_value <= 0.0 or armor_half_value <= 0.0:
		return 0.0
	return minf(armor_mitigation_cap, armor_value / (armor_value + armor_half_value))

func _empty_result() -> Dictionary:
	return {
		"arc": "",
		"shield_arc": "",
		"armor_arc": "",
		"shield_absorbed": 0.0,
		"shield_bypassed": 0.0,
		"shield_overflow": 0.0,
		"remaining_after_shield": 0.0,
		"armor_mitigated": 0.0,
		"deflection_multiplier": 1.0,
		"hull_damage": 0.0,
		"shield_arc_remaining": 0.0,
		"arc_armor_mitigation": 0.0,
		"events": []
	}
