class_name CombatTelemetry
extends RefCounted

## Pure counter service over the existing combat events. It never forks or
## alters the damage pipeline: callers report what already happened and this
## class only aggregates.

var enabled: bool = true
var heavy_damage_threshold: float = 70.0
var _engagements: Dictionary = {}
var _order: Array[String] = []
var _sim_time: float = 0.0
var _systems: Dictionary = {
	"offline_count": 0,
	"online_count": 0,
	"first_offline_time": -1.0,
	"module_offline_duration": {},
	"module_offline_since": {},
	"reroute_attempts": 0,
	"reroute_successes": 0
}
var _fx: Dictionary = {
	"spawned": 0,
	"despawned": 0,
	"peak_live": 0,
	"evictions": 0,
	"live": 0,
	"by_kind": {}
}
var _pressure: Dictionary = {
	"compartments_breached": 0,
	"explosive_count": 0,
	"first_decompression_time": -1.0,
	"peak_vent_rate": 0.0,
	"gas_vented": 0.0,
	"pressure_at_kill": -1.0,
	"pressure_load_count": 0,
	"pressure_load_amount": 0.0
}
var _modules: Dictionary = {
	"kills_by_category": {},
	"first_kill_time": -1.0
}
var _fuel: Dictionary = {
	"vented": 0.0,
	"lost": 0.0,
	"link_ruptures": 0,
	"reroutes_after_rupture": 0
}

func configure(config: Dictionary) -> void:
	var telemetry_config: Dictionary = config.get("telemetry", {})
	heavy_damage_threshold = float(telemetry_config.get("heavy_damage_threshold", heavy_damage_threshold))
	enabled = bool(telemetry_config.get("enabled", enabled))

func begin_engagement(target_id: String, target_name: String, time: float) -> void:
	if not enabled or target_id.is_empty():
		return
	if _engagements.has(target_id):
		return
	_engagements[target_id] = {
		"target_id": target_id,
		"target_name": target_name,
		"start_time": time,
		"first_hit_time": -1.0,
		"first_sever_time": -1.0,
		"first_sever_edge": "",
		"kill_time": -1.0,
		"hits": 0,
		"heavy_hits": 0,
		"damage_dealt": 0.0,
		"edge_damage": {},
		"edge_hits": {},
		"edge_damage_at_first_sever": {},
		"heavy_keel_hits": 0,
		"heavy_keel_hits_before_first_sever": 0,
		"severed_edges": [],
		"severed_edge_details": [],
		"sections_detached": 0,
		"detached_events": [],
		"offline_count": 0,
		"online_count": 0,
		"first_offline_time": -1.0,
		"module_offline_duration": {},
		"module_offline_since": {},
		"reroute_attempts": 0,
		"reroute_successes": 0,
		"compartments_breached": 0,
		"explosive_count": 0,
		"first_decompression_time": -1.0,
		"peak_vent_rate": 0.0,
		"gas_vented": 0.0,
		"pressure_at_kill": -1.0,
		"pressure_load_count": 0,
		"pressure_load_amount": 0.0,
		"module_kills_by_category": {},
		"first_module_kill_time": -1.0,
		"fuel_vented": 0.0,
		"fuel_lost": 0.0,
		"link_ruptures": 0,
		"reroutes_after_rupture": 0
	}
	_order.append(target_id)

func record_hit(target_id: String, amount: float, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	record["hits"] = int(record["hits"]) + 1
	record["damage_dealt"] = float(record["damage_dealt"]) + amount
	if float(record["first_hit_time"]) < 0.0:
		record["first_hit_time"] = time
	if amount >= heavy_damage_threshold:
		record["heavy_hits"] = int(record["heavy_hits"]) + 1

func record_edge_damage(target_id: String, edge_id: String, amount: float, girder_type: String, material: String, weapon_id: String, hit_damage: float, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty() or edge_id.is_empty():
		return
	var edges: Dictionary = record["edge_damage"]
	edges[edge_id] = float(edges.get(edge_id, 0.0)) + amount
	var edge_hits: Dictionary = record["edge_hits"]
	edge_hits[edge_id] = int(edge_hits.get(edge_id, 0)) + 1
	if girder_type == "keel_beam" and hit_damage >= heavy_damage_threshold:
		record["heavy_keel_hits"] = int(record["heavy_keel_hits"]) + 1
		if float(record["first_sever_time"]) < 0.0:
			record["heavy_keel_hits_before_first_sever"] = int(record["heavy_keel_hits_before_first_sever"]) + 1

func record_sever(target_id: String, edge_id: String, girder_type: String, material: String, weapon_id: String, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	var severed: Array = record["severed_edges"]
	if severed.has(edge_id):
		return
	severed.append(edge_id)
	(record["severed_edge_details"] as Array).append({
		"edge_id": edge_id,
		"girder_type": girder_type,
		"material": material,
		"weapon_id": weapon_id,
		"time": time
	})
	if float(record["first_sever_time"]) < 0.0:
		record["first_sever_time"] = time
		record["first_sever_edge"] = edge_id
		record["edge_damage_at_first_sever"] = (record["edge_damage"] as Dictionary).duplicate(true)

func record_detachment(target_id: String, section_id: String, node_count: int, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	record["sections_detached"] = int(record["sections_detached"]) + 1
	var events: Array = record["detached_events"]
	events.append({"section_id": section_id, "node_count": node_count, "time": time})

func record_time(time: float) -> void:
	_sim_time = maxf(_sim_time, time)

func record_system_event(target_id: String, event: Dictionary, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	_sim_time = maxf(_sim_time, time)
	var kind := str(event.get("kind", ""))
	var module_id := str(event.get("module_id", ""))
	if kind == "compartment_breached" or kind == "explosive_decompression":
		_sim_time = maxf(_sim_time, time)
		if kind == "compartment_breached":
			record["compartments_breached"] = int(record.get("compartments_breached", 0)) + 1
			_pressure["compartments_breached"] = int(_pressure.get("compartments_breached", 0)) + 1
		else:
			record["explosive_count"] = int(record.get("explosive_count", 0)) + 1
			_pressure["explosive_count"] = int(_pressure.get("explosive_count", 0)) + 1
			if float(record.get("first_decompression_time", -1.0)) < 0.0:
				record["first_decompression_time"] = time
			if float(_pressure.get("first_decompression_time", -1.0)) < 0.0:
				_pressure["first_decompression_time"] = time
		var drop_rate := float(event.get("drop_rate", event.get("initial_drop_rate", 0.0)))
		if drop_rate > float(record.get("peak_vent_rate", 0.0)):
			record["peak_vent_rate"] = drop_rate
		if drop_rate > float(_pressure.get("peak_vent_rate", 0.0)):
			_pressure["peak_vent_rate"] = drop_rate
		return
	if kind == "venting_started" or kind == "venting_ended":
		_sim_time = maxf(_sim_time, time)
		var rate := float(event.get("drop_rate", 0.0))
		if rate > float(record.get("peak_vent_rate", 0.0)):
			record["peak_vent_rate"] = rate
		if rate > float(_pressure.get("peak_vent_rate", 0.0)):
			_pressure["peak_vent_rate"] = rate
		return
	if kind == "module_destroyed":
		var category := str(event.get("category", "utility"))
		var record_kills: Dictionary = record.get("module_kills_by_category", {})
		record_kills[category] = int(record_kills.get(category, 0)) + 1
		record["module_kills_by_category"] = record_kills
		if float(record.get("first_module_kill_time", -1.0)) < 0.0:
			record["first_module_kill_time"] = time
		var global_kills: Dictionary = _modules.get("kills_by_category", {})
		global_kills[category] = int(global_kills.get(category, 0)) + 1
		_modules["kills_by_category"] = global_kills
		if float(_modules.get("first_kill_time", -1.0)) < 0.0:
			_modules["first_kill_time"] = time
		return
	if kind == "fuel_link_ruptured":
		record["link_ruptures"] = int(record.get("link_ruptures", 0)) + 1
		_fuel["link_ruptures"] = int(_fuel.get("link_ruptures", 0)) + 1
		return
	if kind == "fuel_vented":
		var vented_delta := maxf(float(event.get("amount", 0.0)), 0.0)
		if vented_delta > 0.0:
			record["fuel_vented"] = float(record.get("fuel_vented", 0.0)) + vented_delta
			record["fuel_lost"] = float(record.get("fuel_lost", 0.0)) + vented_delta
			_fuel["vented"] = float(_fuel.get("vented", 0.0)) + vented_delta
			_fuel["lost"] = float(_fuel.get("lost", 0.0)) + vented_delta
		return
	if module_id.is_empty():
		return
	if kind == "module_offline":
		record["offline_count"] = int(record.get("offline_count", 0)) + 1
		_systems["offline_count"] = int(_systems.get("offline_count", 0)) + 1
		if float(record.get("first_offline_time", -1.0)) < 0.0:
			record["first_offline_time"] = time
		if float(_systems.get("first_offline_time", -1.0)) < 0.0:
			_systems["first_offline_time"] = time
		var since: Dictionary = record["module_offline_since"]
		if not since.has(module_id):
			since[module_id] = time
		if not (_systems["module_offline_since"] as Dictionary).has(module_id):
			(_systems["module_offline_since"] as Dictionary)[module_id] = time
	elif kind == "module_online":
		record["online_count"] = int(record.get("online_count", 0)) + 1
		_systems["online_count"] = int(_systems.get("online_count", 0)) + 1
		var since_record: Dictionary = record["module_offline_since"]
		if since_record.has(module_id):
			var durations: Dictionary = record["module_offline_duration"]
			durations[module_id] = float(durations.get(module_id, 0.0)) + maxf(time - float(since_record[module_id]), 0.0)
			since_record.erase(module_id)
		var since_global: Dictionary = _systems["module_offline_since"]
		if since_global.has(module_id):
			var global_durations: Dictionary = _systems["module_offline_duration"]
			global_durations[module_id] = float(global_durations.get(module_id, 0.0)) + maxf(time - float(since_global[module_id]), 0.0)
			since_global.erase(module_id)

func record_reroute(target_id: String, attempts: int, successes: int, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	_sim_time = maxf(_sim_time, time)
	record["reroute_attempts"] = int(record.get("reroute_attempts", 0)) + maxi(attempts, 0)
	record["reroute_successes"] = int(record.get("reroute_successes", 0)) + maxi(successes, 0)
	_systems["reroute_attempts"] = int(_systems.get("reroute_attempts", 0)) + maxi(attempts, 0)
	_systems["reroute_successes"] = int(_systems.get("reroute_successes", 0)) + maxi(successes, 0)
	if int(record.get("link_ruptures", 0)) > 0 and successes > 0:
		record["reroutes_after_rupture"] = int(record.get("reroutes_after_rupture", 0)) + successes
	if int(_fuel.get("link_ruptures", 0)) > 0 and successes > 0:
		_fuel["reroutes_after_rupture"] = int(_fuel.get("reroutes_after_rupture", 0)) + successes

func record_pressure_load(target_id: String, load_id: String, kind: String, amount: float, applied: float, compartment_id: String, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	_sim_time = maxf(_sim_time, time)
	record["pressure_load_count"] = int(record.get("pressure_load_count", 0)) + 1
	record["pressure_load_amount"] = float(record.get("pressure_load_amount", 0.0)) + maxf(applied, 0.0)
	_pressure["pressure_load_count"] = int(_pressure.get("pressure_load_count", 0)) + 1
	_pressure["pressure_load_amount"] = float(_pressure.get("pressure_load_amount", 0.0)) + maxf(applied, 0.0)

func record_pressure_state(target_id: String, snapshot: Dictionary) -> void:
	var record := _record(target_id)
	if record.is_empty() or snapshot.is_empty():
		return
	var gas_vented := float(snapshot.get("gas_vented", 0.0))
	if gas_vented > float(record.get("gas_vented", 0.0)):
		record["gas_vented"] = gas_vented
	if gas_vented > float(_pressure.get("gas_vented", 0.0)):
		_pressure["gas_vented"] = gas_vented
	var peak := float(snapshot.get("peak_vent_rate", 0.0))
	if peak > float(record.get("peak_vent_rate", 0.0)):
		record["peak_vent_rate"] = peak
	if peak > float(_pressure.get("peak_vent_rate", 0.0)):
		_pressure["peak_vent_rate"] = peak

func time_to_first_decompression(target_id: String) -> float:
	var record: Dictionary = _engagements.get(target_id, {})
	if record.is_empty():
		return -1.0
	var first := float(record.get("first_decompression_time", -1.0))
	if first < 0.0:
		return -1.0
	return maxf(first - float(record.get("start_time", 0.0)), 0.0)

func time_to_first_offline(target_id: String) -> float:
	var record: Dictionary = _engagements.get(target_id, {})
	if record.is_empty():
		return -1.0
	var first := float(record.get("first_offline_time", -1.0))
	if first < 0.0:
		return -1.0
	return maxf(first - float(record.get("start_time", 0.0)), 0.0)

func module_offline_duration(target_id: String, module_id: String) -> float:
	var record: Dictionary = _engagements.get(target_id, {})
	if record.is_empty():
		return 0.0
	var durations: Dictionary = record.get("module_offline_duration", {})
	var total := float(durations.get(module_id, 0.0))
	var since: Dictionary = record.get("module_offline_since", {})
	if since.has(module_id):
		total += maxf(_sim_time - float(since[module_id]), 0.0)
	return total

func record_kill(target_id: String, time: float, pressure_at_kill: float = -1.0) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	if float(record["kill_time"]) < 0.0:
		record["kill_time"] = time
	if pressure_at_kill >= 0.0:
		record["pressure_at_kill"] = pressure_at_kill
		if pressure_at_kill > float(_pressure.get("pressure_at_kill", -1.0)):
			_pressure["pressure_at_kill"] = pressure_at_kill

func record_fx_state(counters: Dictionary) -> void:
	if counters.is_empty():
		return
	# Mutate in place and hold the shared by-kind dictionary so the per-tick
	# sync does not allocate; report() duplicates on demand.
	_fx["spawned"] = int(counters.get("spawned", 0))
	_fx["despawned"] = int(counters.get("despawned", 0))
	_fx["peak_live"] = int(counters.get("peak_live", 0))
	_fx["evictions"] = int(counters.get("evictions", 0))
	_fx["live"] = int(counters.get("live", 0))
	var by_kind = counters.get("by_kind", null)
	_fx["by_kind"] = by_kind if by_kind is Dictionary else {}

func get_fx_counters() -> Dictionary:
	return _fx.duplicate(true)

func get_engagement(target_id: String) -> Dictionary:
	var record: Dictionary = _engagements.get(target_id, {})
	if record.is_empty():
		return {}
	return _finalized_record(record)

func report() -> Dictionary:
	var engagements: Array = []
	for target_id in _order:
		engagements.append(_finalized_record(_engagements[target_id] as Dictionary))
	var systems_summary: Dictionary = {
		"offline_count": int(_systems.get("offline_count", 0)),
		"online_count": int(_systems.get("online_count", 0)),
		"time_to_first_offline": maxf(float(_systems.get("first_offline_time", -1.0)), 0.0) if float(_systems.get("first_offline_time", -1.0)) >= 0.0 else -1.0,
		"reroute_attempts": int(_systems.get("reroute_attempts", 0)),
		"reroute_successes": int(_systems.get("reroute_successes", 0)),
		"module_offline_duration": {}
	}
	var global_durations: Dictionary = _systems.get("module_offline_duration", {})
	for raw_module_id in global_durations.keys():
		var module_id := str(raw_module_id)
		var duration := float(global_durations[raw_module_id])
		var since: Dictionary = _systems.get("module_offline_since", {})
		if since.has(module_id):
			duration += maxf(_sim_time - float(since[module_id]), 0.0)
		(systems_summary["module_offline_duration"] as Dictionary)[module_id] = duration
	var global_since: Dictionary = _systems.get("module_offline_since", {})
	for raw_module_id in global_since.keys():
		var module_id := str(raw_module_id)
		if not (systems_summary["module_offline_duration"] as Dictionary).has(module_id):
			(systems_summary["module_offline_duration"] as Dictionary)[module_id] = maxf(_sim_time - float(global_since[raw_module_id]), 0.0)
	var pressure_summary := _pressure.duplicate(true)
	var earliest := -1.0
	for raw_engagement in engagements:
		var engagement: Dictionary = raw_engagement
		var first := float(engagement.get("first_decompression_time", -1.0))
		if first >= 0.0 and (earliest < 0.0 or first < earliest):
			earliest = first
	pressure_summary["first_decompression_time"] = earliest
	pressure_summary["time_to_first_decompression"] = maxf(earliest, 0.0) if earliest >= 0.0 else -1.0
	var modules_summary := _modules.duplicate(true)
	var first_kill := float(modules_summary.get("first_kill_time", -1.0))
	modules_summary["time_to_first_module_kill"] = maxf(first_kill, 0.0) if first_kill >= 0.0 else -1.0
	var fuel_summary := _fuel.duplicate(true)
	return {
		"engagements": engagements,
		"heavy_damage_threshold": heavy_damage_threshold,
		"fx": _fx.duplicate(true),
		"systems": systems_summary,
		"pressure": pressure_summary,
		"modules": modules_summary,
		"fuel": fuel_summary
	}

func _finalized_record(record: Dictionary) -> Dictionary:
	var copy: Dictionary = record.duplicate(true)
	var durations: Dictionary = (copy.get("module_offline_duration", {}) as Dictionary).duplicate(true)
	var since: Dictionary = copy.get("module_offline_since", {}) if copy.get("module_offline_since", {}) is Dictionary else {}
	for raw_module_id in since.keys():
		var module_id := str(raw_module_id)
		durations[module_id] = float(durations.get(module_id, 0.0)) + maxf(_sim_time - float(since[raw_module_id]), 0.0)
	copy["module_offline_duration"] = durations
	copy.erase("module_offline_since")
	var first := float(record.get("first_offline_time", -1.0))
	copy["time_to_first_offline"] = maxf(first - float(record.get("start_time", 0.0)), 0.0) if first >= 0.0 else -1.0
	var first_decompression := float(record.get("first_decompression_time", -1.0))
	copy["time_to_first_decompression"] = maxf(first_decompression - float(record.get("start_time", 0.0)), 0.0) if first_decompression >= 0.0 else -1.0
	var first_module_kill := float(record.get("first_module_kill_time", -1.0))
	copy["time_to_first_module_kill"] = maxf(first_module_kill - float(record.get("start_time", 0.0)), 0.0) if first_module_kill >= 0.0 else -1.0
	return copy

func concentration(target_id: String) -> float:
	var record: Dictionary = _engagements.get(target_id, {})
	if record.is_empty():
		return 0.0
	var edges: Dictionary = record.get("edge_damage", {})
	var total := 0.0
	var best := 0.0
	for edge_id in edges.keys():
		var value := float(edges[edge_id])
		total += value
		best = maxf(best, value)
	if total <= 0.0:
		return 0.0
	return best / total

## Share of all girder damage held by the single most-damaged girder, measured
## at the moment the first girder severed. A focused weapon lands most of its
## damage on one girder; a smearing weapon spreads it thin.
func concentration_at_first_sever(target_id: String) -> float:
	var record: Dictionary = _engagements.get(target_id, {})
	if record.is_empty():
		return 0.0
	return _share_of_best(record.get("edge_damage_at_first_sever", {}))

func _share_of_best(edges: Dictionary) -> float:
	var total := 0.0
	var best := 0.0
	for edge_id in edges.keys():
		var value := float(edges[edge_id])
		total += value
		best = maxf(best, value)
	if total <= 0.0:
		return 0.0
	return best / total

func format_report() -> String:
	var lines := PackedStringArray()
	for target_id in _order:
		var record: Dictionary = _engagements[target_id]
		var start := float(record.get("start_time", 0.0))
		var first_hit := float(record.get("first_hit_time", -1.0))
		var first_sever := float(record.get("first_sever_time", -1.0))
		var kill := float(record.get("kill_time", -1.0))
		lines.append("TELEMETRY %s: hits=%d heavy_hits=%d damage=%.1f" % [
			str(record.get("target_name", target_id)), int(record.get("hits", 0)),
			int(record.get("heavy_hits", 0)), float(record.get("damage_dealt", 0.0))])
		lines.append("  time_to_first_hit=%s time_to_first_sever=%s (edge %s) time_to_kill=%s" % [
			_format_span(start, first_hit), _format_span(start, first_sever),
			str(record.get("first_sever_edge", "")), _format_span(start, kill)])
		lines.append("  severed_edges=%d sections_detached=%d heavy_keel_hits=%d heavy_keel_hits_before_first_sever=%d" % [
			(record.get("severed_edges", []) as Array).size(), int(record.get("sections_detached", 0)),
			int(record.get("heavy_keel_hits", 0)), int(record.get("heavy_keel_hits_before_first_sever", 0))])
		var first_offline := float(record.get("first_offline_time", -1.0))
		var durations: Dictionary = record.get("module_offline_duration", {}) if record.get("module_offline_duration", {}) is Dictionary else {}
		var duration_parts := PackedStringArray()
		var duration_keys: Array = durations.keys()
		duration_keys.sort()
		for raw_module_id in duration_keys:
			duration_parts.append("%s=%.2fs" % [str(raw_module_id), float(durations[raw_module_id])])
		lines.append("  systems offline=%d time_to_first_offline=%s durations=[%s] reroutes=%d/%d" % [
			int(record.get("offline_count", 0)), _format_span(start, first_offline),
			", ".join(duration_parts), int(record.get("reroute_attempts", 0)), int(record.get("reroute_successes", 0))])
		lines.append("  pressure breached=%d explosive=%d first_decompression=%s peak_vent_rate=%.1f gas_vented=%.1f pressure_at_kill=%s loads=%d/%.1f" % [
			int(record.get("compartments_breached", 0)), int(record.get("explosive_count", 0)),
			_format_span(start, float(record.get("first_decompression_time", -1.0))),
			float(record.get("peak_vent_rate", 0.0)), float(record.get("gas_vented", 0.0)),
			("%.2f" % float(record.get("pressure_at_kill", 0.0))) if float(record.get("pressure_at_kill", -1.0)) >= 0.0 else "never",
			int(record.get("pressure_load_count", 0)), float(record.get("pressure_load_amount", 0.0))])
		lines.append("  modules kills_by_category=%s first_module_kill=%s fuel_vented=%.2f fuel_lost=%.2f link_ruptures=%d reroutes_after_rupture=%d" % [
			str(record.get("module_kills_by_category", {})),
			_format_span(start, float(record.get("first_module_kill_time", -1.0))),
			float(record.get("fuel_vented", 0.0)), float(record.get("fuel_lost", 0.0)),
			int(record.get("link_ruptures", 0)), int(record.get("reroutes_after_rupture", 0))])
		lines.append("  edge_damage_concentration=%.1f%% overall, %.1f%% at first sever (share held by the single most-damaged girder)" % [
			concentration(target_id) * 100.0, concentration_at_first_sever(target_id) * 100.0])
		var edges: Dictionary = record.get("edge_damage", {})
		var keys := edges.keys()
		keys.sort_custom(func(a, b): return float(edges[a]) > float(edges[b]))
		for index in range(mini(5, keys.size())):
			lines.append("    %s damage=%.1f hits=%d" % [str(keys[index]), float(edges[keys[index]]), int((record.get("edge_hits", {}) as Dictionary).get(keys[index], 0))])
	lines.append("PRESSURE breached=%d explosive=%d peak_vent_rate=%.1f gas_vented=%.1f pressure_at_kill=%.2f loads=%d/%.1f" % [
		int(_pressure.get("compartments_breached", 0)), int(_pressure.get("explosive_count", 0)),
		float(_pressure.get("peak_vent_rate", 0.0)), float(_pressure.get("gas_vented", 0.0)),
		float(_pressure.get("pressure_at_kill", -1.0)) if float(_pressure.get("pressure_at_kill", -1.0)) >= 0.0 else 0.0,
		int(_pressure.get("pressure_load_count", 0)), float(_pressure.get("pressure_load_amount", 0.0))])
	var module_kills: Dictionary = _modules.get("kills_by_category", {}) if _modules.get("kills_by_category", {}) is Dictionary else {}
	var kill_categories: Array = module_kills.keys()
	kill_categories.sort()
	var kill_parts := PackedStringArray()
	for raw_category in kill_categories:
		kill_parts.append("%s=%d" % [str(raw_category), int(module_kills[raw_category])])
	lines.append("MODULES kills=[%s] first_module_kill=%s FUEL vented=%.2f lost=%.2f link_ruptures=%d reroutes_after_rupture=%d" % [
		", ".join(kill_parts),
		("%.2fs" % float(_modules.get("first_kill_time", 0.0))) if float(_modules.get("first_kill_time", -1.0)) >= 0.0 else "never",
		float(_fuel.get("vented", 0.0)), float(_fuel.get("lost", 0.0)),
		int(_fuel.get("link_ruptures", 0)), int(_fuel.get("reroutes_after_rupture", 0))])
	lines.append("FX spawned=%d despawned=%d peak_live=%d evictions=%d live=%d" % [
		int(_fx.get("spawned", 0)), int(_fx.get("despawned", 0)),
		int(_fx.get("peak_live", 0)), int(_fx.get("evictions", 0)), int(_fx.get("live", 0))])
	return "\n".join(lines)

func _format_span(start: float, value: float) -> String:
	if value < 0.0:
		return "never"
	return "%.2fs" % maxf(value - start, 0.0)

func _record(target_id: String) -> Dictionary:
	if not enabled or target_id.is_empty():
		return {}
	if not _engagements.has(target_id):
		begin_engagement(target_id, target_id, 0.0)
	return _engagements[target_id]
