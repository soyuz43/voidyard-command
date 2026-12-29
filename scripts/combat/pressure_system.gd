class_name PressureSystem
extends RefCounted

## Pure deterministic pressure/venting flow model. Compartments vent to vacuum
## with p_next = p * exp(-k * A_open / V * dt), exchange gas conservatively
## across breached internal boundaries, and classify explosive decompression
## analytically at topology changes only. Never uses RNG.

const EPSILON := 0.000001
const CompartmentSystemScript = preload("res://scripts/combat/compartment_system.gd")

static func pressure_config(state: Dictionary) -> Dictionary:
	return CompartmentSystemScript.pressure_config(state)

static func is_enabled(state: Dictionary) -> bool:
	return bool(pressure_config(state).get("enabled", false))

static func opening_area(state: Dictionary, panel_id: String) -> float:
	var config := pressure_config(state)
	var panel_metrics: Dictionary = state.get("panel_metrics", {}) if state.get("panel_metrics", {}) is Dictionary else {}
	var metric = panel_metrics.get(panel_id, null)
	if not (metric is Dictionary):
		return 0.0
	var full_area := maxf(float((metric as Dictionary).get("length", 0.0)) * float((metric as Dictionary).get("span", 0.0)), 0.0)
	if full_area <= EPSILON:
		var half: Vector3 = (metric as Dictionary).get("half_extents", Vector3.ZERO)
		full_area = maxf(half.x * 2.0 * half.y * 2.0, 0.01)
	var panel_state := str(state.get("panel_state", {}).get(panel_id, "intact"))
	if panel_state == "destroyed":
		return full_area
	if panel_state != "breached":
		return 0.0
	var base := float(state.get("panel_base_integrity", {}).get(panel_id, 0.0))
	var current := float(state.get("panel_integrity", {}).get(panel_id, 0.0))
	var ratio := 0.0 if base <= EPSILON else clampf(current / base, 0.0, 1.0)
	return breach_opening_area(full_area, 1.0 - ratio, config)

## Shared 0.13.0 orifice-area function reused by panels and runtime fuel tanks.
static func breach_opening_area(full_area: float, damage_fraction: float, config: Dictionary) -> float:
	if full_area <= EPSILON:
		return 0.0
	var fraction_cfg := maxf(float(config.get("breach_area_fraction", 0.6)), 0.0)
	var minimum_fraction := clampf(float(config.get("breach_area_min_fraction", 0.05)), 0.0, 1.0)
	var maximum_fraction := clampf(float(config.get("breach_area_max_fraction", 0.6)), minimum_fraction, 1.0)
	var area_fraction := clampf(fraction_cfg * clampf(damage_fraction, 0.0, 1.0), minimum_fraction, maximum_fraction)
	return full_area * area_fraction

static func evaluate_topology(state: Dictionary, context: Dictionary = {}) -> Dictionary:
	var result := {
		"events": [],
		"log_lines": [],
		"explosives": [],
		"openings": [],
		"breached_count": 0
	}
	if state.is_empty() or not is_enabled(state):
		return result
	var topology := CompartmentSystemScript.ensure_topology(state)
	var config := pressure_config(state)
	var k := maxf(float(config.get("discharge_coefficient", 0.0)), 0.0)
	var initial_kpa := maxf(float(config.get("initial_kpa", 101.3)), 0.001)
	var end_kpa := maxf(float(config.get("venting_end_kpa", 0.25)), 0.0)
	var explosive_cfg: Dictionary = config.get("explosive", {}) if config.get("explosive", {}) is Dictionary else {}
	var min_drop_rate := maxf(float(explosive_cfg.get("min_drop_rate_kpa_per_s", 0.0)), 0.0)
	var min_area_volume_ratio := maxf(float(explosive_cfg.get("min_area_volume_ratio", 0.0)), 0.0)
	var tick := int(context.get("tick", 0))
	var compartments: Dictionary = topology.get("compartments", {})
	var order: Array = topology.get("order", [])
	var dc_state: Dictionary = state.get("damage_control_state", {}) if state.get("damage_control_state", {}) is Dictionary else {}
	var sealed_panels: Dictionary = dc_state.get("sealed_panels", {}) if dc_state.get("sealed_panels", {}) is Dictionary else {}
	var vented_compartments: Dictionary = dc_state.get("vented_compartments", {}) if dc_state.get("vented_compartments", {}) is Dictionary else {}
	var events: Array = result["events"]
	var log_lines: Array = result["log_lines"]
	var explosives: Array = result["explosives"]
	var survived_breaches := 0
	for raw_id in order:
		var compartment_id := str(raw_id)
		var compartment = compartments.get(compartment_id, null)
		if not (compartment is Dictionary):
			continue
		var comp: Dictionary = compartment
		var openings: Array = []
		var open_area := 0.0
		var external_open_area := 0.0
		var vent_normal_sum := Vector3.ZERO
		var reported: Dictionary = comp.get("reported_breaches", {}) if comp.get("reported_breaches", {}) is Dictionary else {}
		var boundary_entries: Array = comp.get("boundaries", [])
		for raw_boundary in boundary_entries:
			if not (raw_boundary is Dictionary):
				continue
			var boundary: Dictionary = raw_boundary
			var panel_id := str(boundary.get("panel_id", ""))
			var area := opening_area(state, panel_id)
			if area <= EPSILON:
				continue
			var neighbor := str(boundary.get("neighbor", ""))
			# Sealed intact internal boundaries block gas exchange.
			if not neighbor.is_empty() and sealed_panels.has(panel_id):
				continue
			var outward_normal: Vector3 = boundary.get("outward_normal", Vector3.UP)
			if outward_normal.length_squared() <= EPSILON:
				outward_normal = Vector3.UP
			outward_normal = outward_normal.normalized()
			var panel_center: Vector3 = boundary.get("center", Vector3.ZERO)
			openings.append({
				"panel_id": panel_id,
				"area": area,
				"full_area": float(boundary.get("area", 0.0)),
				"neighbor": neighbor,
				"center": panel_center,
				"outward_normal": outward_normal,
				"panel_normal": boundary.get("panel_normal", Vector3.UP)
			})
			open_area += area
			if neighbor.is_empty():
				external_open_area += area
				vent_normal_sum += outward_normal * area
			if not reported.has(panel_id):
				reported[panel_id] = true
				survived_breaches += 1
				var breach_event := {
					"kind": "compartment_breached",
					"compartment_id": compartment_id,
					"label": str(comp.get("label", compartment_id)),
					"panel_id": panel_id,
					"opening_area": area,
					"pressure_kpa": float(comp.get("pressure", 0.0)),
					"tick": tick
				}
				events.append(breach_event)
				log_lines.append("Compartment %s breached \u2014 panel %s (opening %.2f m\u00b2)." % [
					str(comp.get("label", compartment_id)), panel_id, area])
		# Forced vent (seal & vent order) is applied on every topology evaluation so
		# the external opening is sticky across topology re-evaluation.
		var forced_area := 0.0
		if bool(comp.get("forced_vent", false)) or vented_compartments.has(compartment_id):
			forced_area = maxf(float(comp.get("forced_vent_area", config.get("forced_vent_area", 0.22))), 0.0)
			comp["forced_vent"] = true
			comp["forced_vent_area"] = forced_area
		if forced_area > EPSILON:
			external_open_area += forced_area
			var forced_center: Vector3 = comp.get("forced_vent_center", comp.get("centroid", Vector3.ZERO))
			var forced_normal: Vector3 = comp.get("forced_vent_normal", Vector3.UP)
			if forced_normal.length_squared() <= EPSILON:
				forced_normal = Vector3.UP
			forced_normal = forced_normal.normalized()
			openings.append({
				"panel_id": "forced_vent_%s" % compartment_id,
				"area": forced_area,
				"full_area": forced_area,
				"neighbor": "",
				"center": forced_center,
				"outward_normal": forced_normal,
				"panel_normal": forced_normal,
				"forced": true
			})
			vent_normal_sum += forced_normal * forced_area
		comp["reported_breaches"] = reported
		comp["openings"] = openings
		comp["open_area"] = open_area
		comp["external_open_area"] = external_open_area
		var volume := maxf(float(comp.get("volume", 0.0)), EPSILON)
		var pressure := maxf(float(comp.get("pressure", 0.0)), 0.0)
		var drop_rate := k * external_open_area / volume * pressure
		var area_volume_ratio := external_open_area / volume
		comp["initial_drop_rate"] = drop_rate
		comp["flow_rate"] = k * external_open_area * clampf(pressure / initial_kpa, 0.0, 1.25)
		comp["vent_normal"] = vent_normal_sum.normalized() if vent_normal_sum.length_squared() > EPSILON else Vector3.ZERO
		var venting_active := external_open_area > EPSILON and pressure > end_kpa
		var was_venting := bool(comp.get("venting", false))
		if venting_active and not was_venting:
			comp["venting"] = true
			var start_event := {
				"kind": "venting_started",
				"compartment_id": compartment_id,
				"label": str(comp.get("label", compartment_id)),
				"opening_area": external_open_area,
				"pressure_kpa": pressure,
				"drop_rate": drop_rate,
				"tick": tick
			}
			events.append(start_event)
			log_lines.append("Venting started \u2014 compartment %s (opening %.2f m\u00b2)." % [
				str(comp.get("label", compartment_id)), external_open_area])
		elif not venting_active and was_venting and (external_open_area <= EPSILON or pressure <= end_kpa):
			comp["venting"] = false
			var end_event := {
				"kind": "venting_ended",
				"compartment_id": compartment_id,
				"label": str(comp.get("label", compartment_id)),
				"opening_area": external_open_area,
				"pressure_kpa": pressure,
				"tick": tick
			}
			events.append(end_event)
			log_lines.append("Venting ended \u2014 compartment %s (%.2f kPa)." % [
				str(comp.get("label", compartment_id)), pressure])
		var explosive := external_open_area > EPSILON and pressure > EPSILON \
			and drop_rate >= min_drop_rate - EPSILON \
			and area_volume_ratio >= min_area_volume_ratio - EPSILON
		var was_explosive := bool(comp.get("last_explosive", false))
		if explosive and not was_explosive:
			comp["last_explosive"] = true
			var descriptor := {
				"compartment_id": compartment_id,
				"label": str(comp.get("label", compartment_id)),
				"panel_id": _largest_opening_panel(openings, true),
				"opening_area": external_open_area,
				"open_area": open_area,
				"area_volume_ratio": area_volume_ratio,
				"initial_drop_rate": drop_rate,
				"pressure_kpa": pressure,
				"volume": volume,
				"gas_mass": float(comp.get("gas_mass", 0.0)),
				"vent_normal": comp["vent_normal"],
				"tick": tick
			}
			var explosive_event := {
				"kind": "explosive_decompression",
				"compartment_id": compartment_id,
				"label": str(comp.get("label", compartment_id)),
				"panel_id": descriptor.panel_id,
				"opening_area": external_open_area,
				"drop_rate": drop_rate,
				"initial_drop_rate": drop_rate,
				"area_volume_ratio": area_volume_ratio,
				"pressure_kpa": pressure,
				"tick": tick
			}
			events.append(explosive_event)
			log_lines.append("Explosive decompression \u2014 compartment %s (large shell breach)." % str(comp.get("label", compartment_id)))
			explosives.append(descriptor)
		elif not explosive:
			comp["last_explosive"] = false
	# Build deterministic exchange links across breached internal panels.
	var links: Array = []
	var seen_pairs: Dictionary = {}
	for raw_id in order:
		var compartment_id := str(raw_id)
		var comp = compartments.get(compartment_id, null)
		if not (comp is Dictionary):
			continue
		var boundary_entries: Array = (comp as Dictionary).get("boundaries", [])
		var openings: Array = (comp as Dictionary).get("openings", [])
		for raw_opening in openings:
			if not (raw_opening is Dictionary):
				continue
			var opening: Dictionary = raw_opening
			var neighbor := str(opening.get("neighbor", ""))
			if neighbor.is_empty():
				continue
			if not compartments.has(neighbor):
				continue
			var first_id := compartment_id if compartment_id < neighbor else neighbor
			var second_id := neighbor if compartment_id < neighbor else compartment_id
			var key := "%s|%s" % [first_id, second_id]
			if seen_pairs.has(key):
				continue
			seen_pairs[key] = true
			links.append({
				"a": first_id,
				"b": second_id,
				"panel_id": str(opening.get("panel_id", "")),
				"area": float(opening.get("area", 0.0))
			})
	links.sort_custom(func(first, second):
		var first_key := "%s|%s|%s" % [str((first as Dictionary).get("a", "")), str((first as Dictionary).get("b", "")), str((first as Dictionary).get("panel_id", ""))]
		var second_key := "%s|%s|%s" % [str((second as Dictionary).get("a", "")), str((second as Dictionary).get("b", "")), str((second as Dictionary).get("panel_id", ""))]
		return first_key < second_key
	)
	topology["exchange_links"] = links
	topology["venting_end_kpa"] = end_kpa
	_refresh_active_set(topology)
	result["openings"] = _collect_openings(topology)
	result["breached_count"] = survived_breaches
	return result

static func _largest_opening_panel(openings: Array, external_only: bool) -> String:
	var best_id := ""
	var best_area := -1.0
	for raw_opening in openings:
		if not (raw_opening is Dictionary):
			continue
		var opening: Dictionary = raw_opening
		if external_only and not str(opening.get("neighbor", "")).is_empty():
			continue
		var area := float(opening.get("area", 0.0))
		var panel_id := str(opening.get("panel_id", ""))
		if area > best_area or (absf(area - best_area) <= EPSILON and panel_id < best_id):
			best_area = area
			best_id = panel_id
	return best_id

static func _refresh_active_set(topology: Dictionary) -> void:
	var active: Array = topology.get("active_compartments", [])
	active.clear()
	var compartments: Dictionary = topology.get("compartments", {})
	var order: Array = topology.get("order", [])
	var end_kpa := float(topology.get("venting_end_kpa", 0.25))
	var links: Array = topology.get("exchange_links", [])
	var linked: Dictionary = {}
	for raw_link in links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var a := str(link.get("a", ""))
		var b := str(link.get("b", ""))
		var comp_a = compartments.get(a, null)
		var comp_b = compartments.get(b, null)
		if not (comp_a is Dictionary) or not (comp_b is Dictionary):
			continue
		if float(link.get("area", 0.0)) <= EPSILON:
			continue
		if absf(float((comp_a as Dictionary).get("pressure", 0.0)) - float((comp_b as Dictionary).get("pressure", 0.0))) <= 0.000001:
			continue
		linked[a] = true
		linked[b] = true
	for raw_id in order:
		var compartment_id := str(raw_id)
		var comp = compartments.get(compartment_id, null)
		if not (comp is Dictionary):
			continue
		var external_area := float((comp as Dictionary).get("external_open_area", 0.0))
		var pressure := float((comp as Dictionary).get("pressure", 0.0))
		if (external_area > EPSILON and pressure > end_kpa) or linked.has(compartment_id):
			active.append(compartment_id)

static func tick(state: Dictionary, delta: float, tick: int = 0) -> Dictionary:
	var result := {"events": [], "log_lines": []}
	if state.is_empty() or delta <= 0.0 or not is_enabled(state):
		return result
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return result
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	if compartments.is_empty():
		return result
	var config := pressure_config(state)
	var k := maxf(float(config.get("discharge_coefficient", 0.0)), 0.0)
	var conductance := maxf(float(config.get("equalization_conductance", 0.0)), 0.0)
	var initial_kpa := maxf(float(config.get("initial_kpa", 101.3)), 0.001)
	var end_kpa := maxf(float(config.get("venting_end_kpa", 0.25)), 0.0)
	var active: Array = (topology as Dictionary).get("active_compartments", [])
	var events: Array = result["events"]
	var log_lines: Array = result["log_lines"]
	var gas_vented := float((topology as Dictionary).get("gas_vented", 0.0))
	var peak_rate := float((topology as Dictionary).get("peak_vent_rate", 0.0))
	var had_vent := false
	# Vent every active leaking compartment to exterior vacuum first.
	for raw_id in active:
		var compartment_id := str(raw_id)
		var comp = compartments.get(compartment_id, null)
		if not (comp is Dictionary):
			continue
		var external_area := float((comp as Dictionary).get("external_open_area", 0.0))
		if external_area <= EPSILON:
			continue
		var volume := maxf(float((comp as Dictionary).get("volume", 0.0)), EPSILON)
		var gas_mass := float((comp as Dictionary).get("gas_mass", 0.0))
		if gas_mass <= EPSILON:
			continue
		var decay := exp(-k * external_area / volume * delta)
		var next_mass := gas_mass * decay
		var removed := maxf(gas_mass - next_mass, 0.0)
		gas_vented += removed
		(comp as Dictionary)["gas_mass"] = next_mass
		var pressure := next_mass / volume
		(comp as Dictionary)["pressure"] = pressure
		var rate := k * external_area / volume * pressure
		if rate > peak_rate:
			peak_rate = rate
		(comp as Dictionary)["initial_drop_rate"] = rate
		(comp as Dictionary)["flow_rate"] = k * external_area * clampf(pressure / initial_kpa, 0.0, 1.25)
		had_vent = true
	# Connected compartments exchange gas toward equal pressure, conserving p*V.
	var links: Array = (topology as Dictionary).get("exchange_links", [])
	for raw_link in links:
		if not (raw_link is Dictionary):
			continue
		var link: Dictionary = raw_link
		var area := float(link.get("area", 0.0))
		if area <= EPSILON:
			continue
		var comp_a = compartments.get(str(link.get("a", "")), null)
		var comp_b = compartments.get(str(link.get("b", "")), null)
		if not (comp_a is Dictionary) or not (comp_b is Dictionary):
			continue
		var volume_a := maxf(float((comp_a as Dictionary).get("volume", 0.0)), EPSILON)
		var volume_b := maxf(float((comp_b as Dictionary).get("volume", 0.0)), EPSILON)
		var mass_a := float((comp_a as Dictionary).get("gas_mass", 0.0))
		var mass_b := float((comp_b as Dictionary).get("gas_mass", 0.0))
		var pressure_a := mass_a / volume_a
		var pressure_b := mass_b / volume_b
		var difference := pressure_b - pressure_a
		if absf(difference) <= 0.0000001:
			continue
		var denominator := (1.0 / volume_a) + (1.0 / volume_b)
		var lambda := conductance * area * denominator
		var factor := 1.0 - exp(-lambda * delta)
		var transfer := difference * factor / denominator
		if transfer > 0.0:
			transfer = minf(transfer, mass_b)
		else:
			transfer = -minf(-transfer, mass_a)
		if absf(transfer) <= EPSILON:
			continue
		(comp_a as Dictionary)["gas_mass"] = mass_a + transfer
		(comp_a as Dictionary)["pressure"] = (mass_a + transfer) / volume_a
		(comp_b as Dictionary)["gas_mass"] = mass_b - transfer
		(comp_b as Dictionary)["pressure"] = (mass_b - transfer) / volume_b
		had_vent = true
	# Check for compartments that have finished venting this tick.
	for raw_id in active:
		var compartment_id := str(raw_id)
		var comp = compartments.get(compartment_id, null)
		if not (comp is Dictionary):
			continue
		if not bool((comp as Dictionary).get("venting", false)):
			continue
		var external_area := float((comp as Dictionary).get("external_open_area", 0.0))
		var pressure := float((comp as Dictionary).get("pressure", 0.0))
		if external_area <= EPSILON or pressure <= end_kpa:
			(comp as Dictionary)["venting"] = false
			var event := {
				"kind": "venting_ended",
				"compartment_id": compartment_id,
				"label": str((comp as Dictionary).get("label", compartment_id)),
				"opening_area": external_area,
				"pressure_kpa": pressure,
				"tick": tick
			}
			events.append(event)
			log_lines.append("Venting ended \u2014 compartment %s (%.2f kPa)." % [
				str((comp as Dictionary).get("label", compartment_id)), pressure])
	(topology as Dictionary)["gas_vented"] = gas_vented
	(topology as Dictionary)["peak_vent_rate"] = peak_rate
	if had_vent:
		_refresh_active_set(topology)
	return result

static func _collect_openings(topology: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var compartments: Dictionary = topology.get("compartments", {})
	var order: Array = topology.get("order", [])
	for raw_id in order:
		var compartment_id := str(raw_id)
		var comp = compartments.get(compartment_id, null)
		if not (comp is Dictionary):
			continue
		for raw_opening in (comp as Dictionary).get("openings", []):
			if not (raw_opening is Dictionary):
				continue
			var opening: Dictionary = (raw_opening as Dictionary).duplicate(true)
			opening["compartment_id"] = compartment_id
			opening["label"] = str((comp as Dictionary).get("label", compartment_id))
			opening["pressure_kpa"] = float((comp as Dictionary).get("pressure", 0.0))
			opening["flow_rate"] = float((comp as Dictionary).get("flow_rate", 0.0))
			result.append(opening)
	return result

static func build_pressure_loads(state: Dictionary, explosive: Dictionary, context: Dictionary = {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if state.is_empty() or not is_enabled(state):
		return result
	var config := pressure_config(state)
	var load_cfg: Dictionary = config.get("pressure_load", {}) if config.get("pressure_load", {}) is Dictionary else {}
	var explosive_cfg: Dictionary = config.get("explosive", {}) if config.get("explosive", {}) is Dictionary else {}
	var base_damage := maxf(float(load_cfg.get("base_damage", 0.0)), 0.0)
	if base_damage <= 0.0:
		return result
	var severity_scale := maxf(float(load_cfg.get("severity_scale", 0.0)), 0.0)
	var damaged_weight := maxf(float(load_cfg.get("damaged_weight", 0.0)), 0.0)
	var intact_weight := maxf(float(load_cfg.get("intact_weight", 1.0)), 0.0)
	var edge_ratio := clampf(float(load_cfg.get("edge_damage_ratio", 0.5)), 0.0, 1.0)
	var max_damage := maxf(float(load_cfg.get("max_damage", base_damage)), 0.0)
	var threshold := maxf(float(explosive_cfg.get("min_drop_rate_kpa_per_s", 1.0)), EPSILON)
	var drop_rate := float(explosive.get("initial_drop_rate", 0.0))
	var severity := clampf(1.0 + severity_scale * (drop_rate / threshold - 1.0), 1.0, 4.0)
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return result
	var compartment_id := str(explosive.get("compartment_id", ""))
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	var comp = compartments.get(compartment_id, null)
	if not (comp is Dictionary):
		return result
	var tick := int(context.get("tick", 0))
	var panel_loads: Array[Dictionary] = []
	var edge_amounts: Dictionary = {}
	var seen_panels: Dictionary = {}
	var boundary_entries: Array = (comp as Dictionary).get("boundaries", [])
	for raw_boundary in boundary_entries:
		if not (raw_boundary is Dictionary):
			continue
		var boundary: Dictionary = raw_boundary
		var panel_id := str(boundary.get("panel_id", ""))
		if panel_id.is_empty() or seen_panels.has(panel_id):
			continue
		if str(state.get("panel_state", {}).get(panel_id, "intact")) == "destroyed":
			continue
		seen_panels[panel_id] = true
		var base := float(state.get("panel_base_integrity", {}).get(panel_id, 0.0))
		var current := float(state.get("panel_integrity", {}).get(panel_id, 0.0))
		var ratio := 1.0 if base <= EPSILON else clampf(current / base, 0.0, 1.0)
		var weight := intact_weight + damaged_weight * (1.0 - ratio)
		var amount := minf(max_damage, base_damage * severity * weight)
		if amount <= EPSILON:
			continue
		panel_loads.append({
			"kind": "panel",
			"id": panel_id,
			"amount": amount,
			"compartment_id": compartment_id,
			"cause": "pressure_load",
			"tick": tick
		})
		var metric = state.get("panel_metrics", {}).get(panel_id, null)
		if metric is Dictionary:
			var edge_id := str((metric as Dictionary).get("edge", ""))
			if not edge_id.is_empty() and state.get("active_edge_ids", {}).has(edge_id):
				var edge_base := float(state.get("edge_base_integrity", {}).get(edge_id, 0.0))
				var edge_damage := float(state.get("edge_damage", {}).get(edge_id, 0.0))
				var effective := maxf(edge_base, EPSILON)
				var edge_ratio_remaining := clampf((effective - edge_damage) / effective, 0.0, 1.0)
				var edge_weight := intact_weight + damaged_weight * (1.0 - edge_ratio_remaining)
				var edge_amount := minf(max_damage, amount * edge_ratio * edge_weight / maxf(weight, EPSILON))
				edge_amounts[edge_id] = float(edge_amounts.get(edge_id, 0.0)) + edge_amount
	panel_loads.sort_custom(func(first, second): return str((first as Dictionary).get("id", "")) < str((second as Dictionary).get("id", "")))
	for load in panel_loads:
		result.append(load)
	var edge_ids: Array[String] = []
	for raw_edge_id in edge_amounts.keys():
		edge_ids.append(str(raw_edge_id))
	edge_ids.sort()
	for edge_id in edge_ids:
		var amount := float(edge_amounts[edge_id])
		if amount <= EPSILON:
			continue
		result.append({
			"kind": "edge",
			"id": edge_id,
			"amount": minf(max_damage, amount),
			"compartment_id": compartment_id,
			"cause": "pressure_load",
			"tick": tick
		})
	var module_ids: Array[String] = []
	for raw_module_id in (comp as Dictionary).get("module_ids", []):
		module_ids.append(str(raw_module_id))
	module_ids.sort()
	for module_id in module_ids:
		if str(state.get("module_state", {}).get(module_id, "intact")) == "destroyed":
			continue
		var module_base := float(state.get("module_base_integrity", {}).get(module_id, 0.0))
		var module_current := float(state.get("module_integrity", {}).get(module_id, 0.0))
		if module_base <= EPSILON:
			continue
		var module_ratio := clampf(module_current / module_base, 0.0, 1.0)
		var module_weight := intact_weight + damaged_weight * (1.0 - module_ratio)
		var module_amount := minf(max_damage, base_damage * severity * module_weight)
		if module_amount <= EPSILON:
			continue
		result.append({
			"kind": "module",
			"id": module_id,
			"amount": module_amount,
			"compartment_id": compartment_id,
			"cause": "pressure_load",
			"tick": tick
		})
	return result

static func compute_impulse_dv_local(state: Dictionary, explosive: Dictionary) -> Vector3:
	if state.is_empty() or not is_enabled(state):
		return Vector3.ZERO
	var config := pressure_config(state)
	var max_dv := maxf(float(config.get("max_impulse_dv", 6.0)), 0.0)
	if max_dv <= 0.0:
		return Vector3.ZERO
	var normal: Vector3 = explosive.get("vent_normal", Vector3.ZERO)
	if normal.length_squared() <= EPSILON:
		return Vector3.ZERO
	normal = normal.normalized()
	var k := maxf(float(config.get("discharge_coefficient", 0.0)), 0.0)
	var momentum_scale := maxf(float(config.get("vent_momentum_scale", 0.0)), 0.0)
	var mass_unit := maxf(float(config.get("mass_unit_kg", 1000.0)), 0.001)
	var gas_mass := maxf(float(explosive.get("gas_mass", 0.0)), 0.0)
	var hull: Dictionary = state.get("hull", {}) if state.get("hull", {}) is Dictionary else {}
	var ship_mass := 0.0
	var load_result = state.get("load_result", {})
	if load_result is Dictionary:
		ship_mass = maxf(float((load_result as Dictionary).get("total_mass", 0.0)), 0.0)
	if ship_mass <= 0.0:
		ship_mass = maxf(float(hull.get("base_mass", 1.0)), 1.0)
	var momentum := gas_mass * k * momentum_scale
	var delta_v := momentum / (ship_mass * mass_unit)
	delta_v = clampf(delta_v, 0.0, max_dv)
	return -normal * delta_v

static func get_max_pressure(state: Dictionary) -> float:
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return 0.0
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	var result := 0.0
	for raw_id in compartments.keys():
		var comp = compartments.get(raw_id, null)
		if comp is Dictionary:
			result = maxf(result, float((comp as Dictionary).get("pressure", 0.0)))
	return result

static func get_snapshot(state: Dictionary) -> Dictionary:
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return {"compartment_count": 0, "max_pressure_kpa": 0.0, "gas_vented": 0.0, "peak_vent_rate": 0.0, "venting_count": 0}
	var compartments: Dictionary = (topology as Dictionary).get("compartments", {})
	var max_pressure := 0.0
	var venting_count := 0
	for raw_id in compartments.keys():
		var comp = compartments.get(raw_id, null)
		if not (comp is Dictionary):
			continue
		max_pressure = maxf(max_pressure, float((comp as Dictionary).get("pressure", 0.0)))
		if bool((comp as Dictionary).get("venting", false)):
			venting_count += 1
	return {
		"compartment_count": compartments.size(),
		"max_pressure_kpa": max_pressure,
		"gas_vented": float((topology as Dictionary).get("gas_vented", 0.0)),
		"peak_vent_rate": float((topology as Dictionary).get("peak_vent_rate", 0.0)),
		"venting_count": venting_count
	}

static func get_openings(state: Dictionary) -> Array[Dictionary]:
	var topology = state.get("compartments", {})
	if not (topology is Dictionary):
		return []
	return _collect_openings(topology)

static func get_emitters(state: Dictionary) -> Array[Dictionary]:
	return CompartmentSystemScript.get_opening_emitters(state)
