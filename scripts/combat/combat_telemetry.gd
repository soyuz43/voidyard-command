class_name CombatTelemetry
extends RefCounted

## Pure counter service over the existing combat events. It never forks or
## alters the damage pipeline: callers report what already happened and this
## class only aggregates.

var enabled: bool = true
var heavy_damage_threshold: float = 70.0
var _engagements: Dictionary = {}
var _order: Array[String] = []
var _fx: Dictionary = {
	"spawned": 0,
	"despawned": 0,
	"peak_live": 0,
	"evictions": 0,
	"live": 0,
	"by_kind": {}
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
		"detached_events": []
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

func record_kill(target_id: String, time: float) -> void:
	var record := _record(target_id)
	if record.is_empty():
		return
	if float(record["kill_time"]) < 0.0:
		record["kill_time"] = time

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
	return record.duplicate(true)

func report() -> Dictionary:
	var engagements: Array = []
	for target_id in _order:
		engagements.append((_engagements[target_id] as Dictionary).duplicate(true))
	return {"engagements": engagements, "heavy_damage_threshold": heavy_damage_threshold, "fx": _fx.duplicate(true)}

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
		lines.append("  edge_damage_concentration=%.1f%% overall, %.1f%% at first sever (share held by the single most-damaged girder)" % [
			concentration(target_id) * 100.0, concentration_at_first_sever(target_id) * 100.0])
		var edges: Dictionary = record.get("edge_damage", {})
		var keys := edges.keys()
		keys.sort_custom(func(a, b): return float(edges[a]) > float(edges[b]))
		for index in range(mini(5, keys.size())):
			lines.append("    %s damage=%.1f hits=%d" % [str(keys[index]), float(edges[keys[index]]), int((record.get("edge_hits", {}) as Dictionary).get(keys[index], 0))])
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
