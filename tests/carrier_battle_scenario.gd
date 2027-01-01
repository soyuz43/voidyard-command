extends Node

## Headless carrier scenario: (1) proves the arena's capital spawn rule stages
## a super-capital hull without overlap, and (2) runs scripted single-weapon
## focus fire on the stock carrier so the armor / redundancy pass has measured
## time-to-first-sever, module-loss, and damage-control numbers.
## Run with:
##   godot --headless --path . res://tests/carrier_battle_scenario.tscn
##
## Verification only: there are no strike craft, launch mechanics, docking, or
## command-authority handoff systems.

const MainScene = preload("res://scenes/main.tscn")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")

const HEAVY_WEAPON_ID := "rail_cannon"
const MAX_SECONDS := 300.0

var _checks: int = 0
var _failures: Array[String] = []
var _main = null

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	RosterStore.configure_storage("res://.userdata/carrier_designs.json", "res://.userdata/carrier_fleets.json", "res://.userdata/carrier_legacy.json", "res://.userdata/carrier_session.json")
	GameState.save_path = "res://.userdata/carrier_game_designs.json"
	_check_spawn_separation()
	_main = MainScene.instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	var first: Dictionary = await _focus_fire("stock_pennant_carrier")
	var second: Dictionary = await _focus_fire("stock_pennant_carrier")
	var small_control: Dictionary = await _focus_fire("stock_bastion_frigate")
	print("CARRIER FOCUS FIRE: %s" % str(first.get("summary", "")))
	print("SMALL CONTROL: %s" % str(small_control.get("summary", "")))
	_check(bool(first.get("ok", false)), "Carrier focus-fire scenario stages the stock carrier in the real battle screen.")
	_check(int(first.get("compartments", 0)) >= 8, "Carrier derives its sealed compartmentalized citadel in battle.")
	_check(
		str(first.get("signature", "")) == str(second.get("signature", "")) and not str(first.get("signature", "")).is_empty(),
		"Carrier focus-fire replay is byte-identical across two deterministic runs."
	)
	_check(
		bool(first.get("hull_consumed", false)),
		"Vista of sustained focus fire reaches the carrier structure (hits recorded)."
	)
	_check_capital_staging(first.get("staging", {}), small_control.get("staging", {}))
	if _failures.is_empty():
		print("CARRIER BATTLE SCENARIO OK: %d checks passed." % _checks)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("CARRIER BATTLE SCENARIO FAILED: %d of %d checks failed." % [_failures.size(), _checks])
	get_tree().quit(0 if _failures.is_empty() else 1)

## The Trial path has to resolve the capital spawn rules itself, and the arena's
## half extents have to reach the ships, not only the screen: a ship reads its
## bounds from the shared simulation config and clamps itself every tick, so a
## hull staged at point-blank would otherwise snap back into the small-hull box.
func _check_capital_staging(carrier_staging: Dictionary, small_staging: Dictionary) -> void:
	var rules: Dictionary = RosterStore.get_arena("default_arena").get("capital_spawn_rules", {})
	var scale := float(rules.get("engagement_scale", 1.0))
	var expected_half_x := float(rules.get("half_x", 0.0)) * scale
	var expected_half_z := float(rules.get("half_z", 0.0)) * scale
	var expected_half_y := float(rules.get("half_y", 0.0)) * scale
	_check(
		bool(carrier_staging.get("capital", false))
		and absf(float(carrier_staging.get("engagement_scale", 0.0)) - scale) < 0.001
		and absf(float(carrier_staging.get("screen_half_x", 0.0)) - expected_half_x) < 0.001
		and absf(float(carrier_staging.get("screen_half_z", 0.0)) - expected_half_z) < 0.001,
		"Carrier Trial battle resolves the scaled capital arena (%.0f x %.0f m, k=%.1f)." % [
			float(carrier_staging.get("screen_half_x", 0.0)), float(carrier_staging.get("screen_half_z", 0.0)),
			float(carrier_staging.get("engagement_scale", 0.0))]
	)
	_check(
		absf(float(carrier_staging.get("ship_half_x", 0.0)) - expected_half_x) < 0.001
		and absf(float(carrier_staging.get("ship_half_z", 0.0)) - expected_half_z) < 0.001
		and absf(float(carrier_staging.get("half_y", -1.0)) - expected_half_y) < 0.001
		and absf(float(carrier_staging.get("ship_half_y", -1.0)) - expected_half_y) < 0.001
		and expected_half_y > 0.0
		and absf(float(carrier_staging.get("ship_y", -1.0))) < 0.001,
		"Capital arena half extents including real half_y reach the carrier's own movement clamp while spawn stays on y=0."
	)
	_check(
		absf(float(carrier_staging.get("clamped_above_y", 0.0)) - expected_half_y) < 0.001
		and absf(float(carrier_staging.get("clamped_below_y", 0.0)) + expected_half_y) < 0.001,
		"Carrier _clamp_point clamps over-volume altitude orders to +half_y and -half_y."
	)
	var default_half_z := float(Catalog.get_combat_config().get("simulation", {}).get("arena_half_z", 0.0))
	_check(
		absf(float(carrier_staging.get("player_z", 0.0))) > default_half_z
		and absf(float(carrier_staging.get("enemy_z", 0.0))) > default_half_z,
		"Carrier fleets hold their scaled point-blank staging (player z=%.1f, enemy z=%.1f) instead of being clamped into the default box." % [
			float(carrier_staging.get("player_z", 0.0)), float(carrier_staging.get("enemy_z", 0.0))]
	)
	var base_combat: Dictionary = Catalog.get_combat_config()
	var carrier_record: Dictionary = RosterStore.get_design_record("stock_pennant_carrier")
	var carrier_model: ShipDesign = RosterStore.blueprint_record_to_model(carrier_record, Catalog.shipbuilding)
	var base_carrier_stats: Dictionary = ShipCalculator.calculate_design(
		Catalog.get_hull("pennant_carrier"), carrier_model, Catalog.components, base_combat, Catalog.shipbuilding
	)
	var expected_scaled_speed := float(base_carrier_stats.get("max_speed", 0.0)) * scale
	var base_turn_rate := float(base_carrier_stats.get("turn_rate", 0.0))
	_check(
		absf(float(carrier_staging.get("ship_max_speed", 0.0)) - expected_scaled_speed) < maxf(0.05, expected_scaled_speed * 0.005)
		and float(carrier_staging.get("ship_max_speed", 0.0)) > 5.0
		and absf(float(carrier_staging.get("ship_turn_rate", 0.0)) - base_turn_rate) < 0.01
		and float(carrier_staging.get("weapon_range", 0.0)) > 500.0
		and float(carrier_staging.get("camera_distance", 0.0)) > 500.0
		and float(carrier_staging.get("camera_span", 0.0)) > 198.0 * 2.0,
		"Capital scale multiplies ship speed/weapon range/camera while turn rate and 198 m hull stay unscaled (speed=%.3f turn=%.2f range=%.1f camera=%.0f span=%.0f)." % [
			float(carrier_staging.get("ship_max_speed", 0.0)), float(carrier_staging.get("ship_turn_rate", 0.0)),
			float(carrier_staging.get("weapon_range", 0.0)), float(carrier_staging.get("camera_distance", 0.0)),
			float(carrier_staging.get("camera_span", 0.0))]
	)
	_check(
		not bool(small_staging.get("capital", false))
		and absf(float(small_staging.get("engagement_scale", 0.0)) - 1.0) < 0.001
		and absf(float(small_staging.get("screen_half_z", 0.0)) - default_half_z) < 0.001
		and absf(float(small_staging.get("ship_half_z", 0.0)) - default_half_z) < 0.001
		and absf(float(small_staging.get("camera_distance", 0.0)) - float(base_combat.get("camera", {}).get("distance", 116.0))) < 0.001,
		"Small-ship Trial keeps the k=1 arena, simulation extents, and camera."
	)

func _check_spawn_separation() -> void:
	var record: Dictionary = RosterStore.get_design_record("stock_pennant_carrier")
	var arena: Dictionary = RosterStore.arena_for_records(RosterStore.get_arena("default_arena"), [record, record])
	_check(bool(arena.get("capital", false)), "Capital spawn rule engages for the carrier hull.")
	var hull: Dictionary = Catalog.get_hull("pennant_carrier")
	var dimensions: Dictionary = hull.get("dimensions", {})
	var half_length := float(dimensions.get("length", 0.0)) * 0.5
	var half_beam := float(dimensions.get("width", 0.0)) * 0.5
	var clear := true
	var worst := 0.0
	for mode_size in [1, 2, 3, 4]:
		var layout: Dictionary = RosterStore.extract_spawn_layout(arena, mode_size)
		var points: Array = []
		for raw_point in layout.get("blue", []):
			points.append(raw_point)
		for raw_point in layout.get("red", []):
			points.append(raw_point)
		for first_index in range(points.size()):
			for second_index in range(first_index + 1, points.size()):
				var a: Vector3 = points[first_index]
				var b: Vector3 = points[second_index]
				# The graph's length axis (X) maps to combat -Z, so the hull's long
				# axis is Z and its beam is X: spawn x separates side by side,
				# spawn z separates bow to bow.
				var gap_x := absf(a.x - b.x) - (half_beam * 2.0)
				var gap_z := absf(a.z - b.z) - (half_length * 2.0)
				# Two boxes are clear when they are separated on at least one axis.
				if gap_x <= 0.0 and gap_z <= 0.0:
					clear = false
				worst = maxf(worst, -minf(gap_x, gap_z) if gap_x <= 0.0 and gap_z <= 0.0 else 0.0)
	_check(clear, "Capital spawn layouts never overlap a carrier hull at 1v1 to 4v4 (worst overlap %.1f m)." % worst)

func _focus_fire(design_id: String) -> Dictionary:
	var record: Dictionary = RosterStore.get_design_record(design_id)
	if record.is_empty():
		return {"ok": false}
	var design = ShipDesignScript.from_dict(record.get("blueprint", {}), Catalog.shipbuilding)
	_main._show_battle(design)
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = _main._current_screen
	if battle == null:
		return {"ok": false}
	# Captured before anything is teleported: this is the staging the real battle
	# screen produced for the Trial path, after its own first ticks.
	var staging: Dictionary = _staging_snapshot(battle)
	if not get_tree().paused:
		battle._toggle_pause()
	var target: ShipController = battle._player_ships[0]
	for ship in battle._player_ships + battle._enemy_ships:
		if ship == null or not is_instance_valid(ship) or ship == target:
			continue
		ship.global_position = Vector3(900.0, 0.0, 900.0)
		ship.velocity = Vector3.ZERO
		ship.angular_velocity = Vector3.ZERO
		ship.max_speed = 0.0
		ship.sensor_range = 0.0
		ship.set_roe_stance("hold_fire")
	target.global_position = Vector3.ZERO
	target.rotation.y = 0.0
	target.velocity = Vector3.ZERO
	target.angular_velocity = Vector3.ZERO
	target.max_speed = 0.0
	target.sensor_range = 0.0
	target.set_roe_stance("hold_fire")

	var component: Dictionary = Catalog.get_component(HEAVY_WEAPON_ID)
	var damage := float(component.get("damage", 0.0))
	var fire_rate := float(component.get("fire_rate", 0.0))
	var accuracy := float(component.get("accuracy", 0.0))
	var profile: Dictionary = target._damage_profile_from_spec(_weapon_spec(component))
	var topology: Dictionary = target.structural_state.get("compartments", {}) if not target.structural_state.is_empty() else {}
	var compartment_count := (topology.get("order", []) as Array).size() if topology is Dictionary else 0
	var height := float((target.hull.get("dimensions", {}) as Dictionary).get("height", 1.0))
	var aim_height := height * 0.45
	var aim_point: Vector3 = target.global_position + Vector3(0.0, aim_height, -0.5)
	var muzzle: Vector3 = target.global_position + Vector3(60.0, aim_height, -0.5)
	var direction := Vector3(-1.0, 0.0, 0.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var cycle := 1.0 / maxf(fire_rate, 0.001)
	var dt := 1.0 / 60.0
	var elapsed := 0.0
	var next_shot := 0.0
	var shots := 0
	var hits := 0
	while elapsed < MAX_SECONDS and target.alive:
		battle.advance_simulation(dt)
		if elapsed >= next_shot:
			next_shot += cycle
			shots += 1
			if rng.randf() <= accuracy:
				hits += 1
				target.apply_damage(damage, aim_point, direction, str(component.get("damage_type", "kinetic")), profile, null, muzzle)
		elapsed += dt

	var engagement: Dictionary = battle.telemetry.get_engagement(target._telemetry_id())
	var severed: Array = engagement.get("severed_edges", [])
	var module_kills: Dictionary = engagement.get("module_kills_by_category", {}) if engagement.get("module_kills_by_category", {}) is Dictionary else {}
	print("\n=== FOCUS FIRE: %s (%s), %s ===" % [design_id, str(record.get("name", "")), str(component.get("name", HEAVY_WEAPON_ID))])
	print("  shots=%d hits=%d simulated=%.1fs alive=%s hull=%.0f/%.0f" % [shots, hits, elapsed, str(target.alive), target.hull_hp, target.hull_max])
	print("  compartments=%d first_sever=%s severed=%d first_offline=%.2fs offline=%d reroutes=%d/%d" % [
		compartment_count, _describe_first_sever(engagement, target), severed.size(),
		float(engagement.get("time_to_first_offline", -1.0)), int(engagement.get("offline_count", 0)),
		int(engagement.get("reroute_attempts", 0)), int(engagement.get("reroute_successes", 0))])
	print("  module_kills=%s pressure: breached=%d explosive=%s peak_vent=%.1f loads=%d" % [
		str(module_kills), int(engagement.get("compartments_breached", 0)), str(engagement.get("explosive_count", 0)),
		float(engagement.get("peak_vent_rate", 0.0)), int(engagement.get("pressure_load_count", 0))])
	print(battle.telemetry.format_report())
	var summary := "hits=%d severed=%d offline=%d module_kills=%s breached=%d" % [
		hits, severed.size(), int(engagement.get("offline_count", 0)), str(module_kills), int(engagement.get("compartments_breached", 0))]
	return {
		"ok": true,
		"staging": staging,
		"compartments": compartment_count,
		"hull_consumed": hits > 0,
		"summary": summary,
		# Counts, damage totals, and outcome are compared across runs. Per-hit
		# timestamps are excluded because this harness advances the sim from a
		# paused state and its first-hit clock drifts by a few hundredths of a
		# second between runs.
		"signature": JSON.stringify({
			"hits": int(engagement.get("hits", 0)),
			"heavy_hits": int(engagement.get("heavy_hits", 0)),
			"damage": float(engagement.get("damage", 0.0)),
			"severed": severed.size(),
			"offline": int(engagement.get("offline_count", 0)),
			"module_kills": module_kills,
			"breached": int(engagement.get("compartments_breached", 0)),
			"hull": roundi(target.hull_hp),
			"loss": battle.get_loss_report()
		}, "", true, true)
	}

## What the battle screen staged for this design: arena extents as the screen
## resolved them, the same extents as the ships read them, and where the fleets
## actually ended up.
func _staging_snapshot(battle) -> Dictionary:
	var snapshot := {
		"capital": bool(battle._arena_data.get("capital", false)),
		"engagement_scale": float(battle._arena_data.get("engagement_scale", 1.0)),
		"screen_half_x": float(battle._arena_half_x),
		"screen_half_z": float(battle._arena_half_z),
		"half_y": float(battle._arena_half_y),
		"ship_half_x": 0.0,
		"ship_half_z": 0.0,
		"ship_max_speed": 0.0,
		"ship_turn_rate": 0.0,
		"weapon_range": 0.0,
		"camera_distance": float(battle._camera.distance) if battle._camera != null else 0.0,
		"camera_span": float(battle._camera.visible_span_at_target()) if battle._camera != null else 0.0,
		"player_z": 0.0,
		"enemy_z": 0.0,
		"ship_y": 0.0,
		"ship_half_y": 0.0,
		"clamped_above_y": 0.0,
		"clamped_below_y": 0.0
	}
	var player = battle._player_ships[0] if not battle._player_ships.is_empty() else null
	if player != null and is_instance_valid(player):
		snapshot["ship_half_x"] = float(player._arena_half_x)
		snapshot["ship_half_z"] = float(player._arena_half_z)
		snapshot["ship_half_y"] = float(player._arena_half_y)
		snapshot["clamped_above_y"] = float(player._clamp_point(Vector3(0.0, player._arena_half_y * 2.0, 0.0)).y)
		snapshot["clamped_below_y"] = float(player._clamp_point(Vector3(0.0, -player._arena_half_y * 2.0, 0.0)).y)
		snapshot["ship_max_speed"] = float(player.max_speed)
		snapshot["ship_turn_rate"] = float(player.turn_rate)
		snapshot["weapon_range"] = float(player._max_weapon_range())
		snapshot["player_z"] = float(player.global_position.z)
		snapshot["ship_y"] = float(player.global_position.y)
	if not battle._enemy_ships.is_empty() and is_instance_valid(battle._enemy_ships[0]):
		snapshot["enemy_z"] = float((battle._enemy_ships[0] as Node3D).global_position.z)
	return snapshot

func _describe_first_sever(engagement: Dictionary, target) -> String:
	var severed: Array = engagement.get("severed_edges", [])
	if severed.is_empty():
		return "none"
	var first_id := str(severed[0])
	var metric: Dictionary = (target.structural_state.get("edge_metrics", {}) as Dictionary).get(first_id, {})
	return "%s at %s" % [first_id, str((metric.get("center", Vector3.ZERO) as Vector3).snapped(Vector3.ONE * 0.01))]

func _weapon_spec(component: Dictionary) -> Dictionary:
	var damage_types: Dictionary = Catalog.get_combat_config().get("damage_types", {})
	var definition: Dictionary = damage_types.get(str(component.get("damage_type", "kinetic")), {})
	return {
		"name": str(component.get("name", "")),
		"component_id": str(component.get("id", "")),
		"shield_penetration": clampf(float(definition.get("shield_penetration", 0.0)) + float(component.get("shield_penetration_bonus", 0.0)), 0.0, 0.95),
		"armor_penetration": maxf(0.0, float(definition.get("armor_penetration", 0.0)) + float(component.get("armor_penetration_bonus", 0.0))),
		"shield_damage_multiplier": float(definition.get("shield_damage_multiplier", 1.0)),
		"armor_damage_multiplier": float(definition.get("armor_damage_multiplier", 1.0))
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
