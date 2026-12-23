extends Node3D

## Visual-only impact debris scene service owned by BattleScreen. It renders
## ballistic MultiMesh debris (no physics bodies), advances only inside the
## fixed simulation step, and never reads the combat RNG or mutates combat state.

const DebrisMathScript = preload("res://scripts/combat/debris_math.gd")
const IMPACT_SHADER_PATH := "res://shaders/impact_fx.gdshader"
const VAPOR_SHADER_PATH := "res://shaders/vapor_fx.gdshader"

const BUCKET_CHUNK := 0
const BUCKET_SPARK := 1
const BUCKET_VAPOR := 2
const BUCKET_FUEL_MIST := 3

var _enabled := true
var _config: Dictionary = {}
var _components: Dictionary = {}
var _capacity_global := 2048
var _capacity_per_ship := 320
var _heat_cool_time := 1.4
var _fade_fraction := 0.28
var _chunks_multimesh: MultiMesh
var _sparks_multimesh: MultiMesh
var _vapor_multimesh: MultiMesh
var _fuel_mist_multimesh: MultiMesh
var _chunks_instance: MultiMeshInstance3D
var _sparks_instance: MultiMeshInstance3D
var _vapor_instance: MultiMeshInstance3D
var _fuel_mist_instance: MultiMeshInstance3D
var _material: ShaderMaterial
var _vapor_material: ShaderMaterial
var _fuel_mist_material: ShaderMaterial
var _slots: Array = []
var _free_slots: Array[int] = []
var _live_chunks: Array[int] = []
var _live_sparks: Array[int] = []
var _live_vapor: Array[int] = []
var _live_fuel_mist: Array[int] = []
var _ship_live: Dictionary = {}
var _live_total := 0
var _next_serial := 1
var _sim_time := 0.0
var _custom_template: Color
var _systems_config: Dictionary = {}
var _pressure_fx_config: Dictionary = {}
var _fuel_fx_config: Dictionary = {}
var _hash_salt := 7919
var _flicker_duration := 0.25
var _flicker_entries: Array[Dictionary] = []
var _counters: Dictionary = {
	"spawned": 0,
	"despawned": 0,
	"peak_live": 0,
	"evictions": 0,
	"live": 0,
	"by_kind": {}
}

func setup(combat_config: Dictionary, components: Dictionary) -> void:
	_config = combat_config.get("impact_fx", {}) if combat_config.get("impact_fx", {}) is Dictionary else {}
	_systems_config = combat_config.get("systems", {}) if combat_config.get("systems", {}) is Dictionary else {}
	var pressure_cfg: Dictionary = combat_config.get("pressure", {}) if combat_config.get("pressure", {}) is Dictionary else {}
	_pressure_fx_config = pressure_cfg.get("fx", {}) if pressure_cfg.get("fx", {}) is Dictionary else {}
	var fuel_cfg: Dictionary = combat_config.get("fuel_runtime", {}) if combat_config.get("fuel_runtime", {}) is Dictionary else {}
	_fuel_fx_config = fuel_cfg.get("fx", {}) if fuel_cfg.get("fx", {}) is Dictionary else {}
	_hash_salt = int(_config.get("hash_salt", 7919))
	var fx_systems: Dictionary = _systems_config.get("fx", {}) if _systems_config.get("fx", {}) is Dictionary else {}
	_flicker_duration = maxf(float(fx_systems.get("flicker_duration", 0.25)), 0.01)
	_components = components
	_enabled = bool(_config.get("enabled", true))
	_capacity_global = maxi(int(_config.get("max_instances_global", 2048)), 1)
	_capacity_per_ship = maxi(int(_config.get("max_instances_per_ship", 320)), 1)
	_heat_cool_time = maxf(float(_config.get("heat_cool_time", 1.4)), 0.01)
	_fade_fraction = clampf(float(_config.get("fade_fraction", 0.28)), 0.0, 1.0)
	_custom_template = PaletteData.color("scene.background")
	_material = ShaderMaterial.new()
	_material.shader = load(IMPACT_SHADER_PATH)
	_material.set_shader_parameter("hot_color", PaletteData.color("fx.debris.hot"))
	_material.set_shader_parameter("emission_energy", float(_config.get("emission_energy", 1.1)))
	_material.set_shader_parameter("heat_mix", float(_config.get("heat_mix", 0.68)))
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3.ONE
	_chunks_multimesh = _make_multimesh(box_mesh)
	_sparks_multimesh = _make_multimesh(box_mesh)
	var vapor_mesh := QuadMesh.new()
	vapor_mesh.size = Vector2(1.0, 1.0)
	_vapor_multimesh = _make_multimesh(vapor_mesh)
	_vapor_material = ShaderMaterial.new()
	_vapor_material.shader = load(VAPOR_SHADER_PATH)
	var fuel_mist_mesh := QuadMesh.new()
	fuel_mist_mesh.size = Vector2(1.0, 1.0)
	_fuel_mist_multimesh = _make_multimesh(fuel_mist_mesh)
	_fuel_mist_material = ShaderMaterial.new()
	_fuel_mist_material.shader = load(VAPOR_SHADER_PATH)
	var visible_aabb_config: Dictionary = _config.get("visible_aabb", {})
	var aabb_min := Vector3(-220.0, -80.0, -220.0)
	var aabb_size := Vector3(440.0, 160.0, 440.0)
	if visible_aabb_config.get("min", null) is Array and (visible_aabb_config.get("min", []) as Array).size() >= 3:
		aabb_min = Vector3(float(visible_aabb_config["min"][0]), float(visible_aabb_config["min"][1]), float(visible_aabb_config["min"][2]))
	if visible_aabb_config.get("size", null) is Array and (visible_aabb_config.get("size", []) as Array).size() >= 3:
		aabb_size = Vector3(float(visible_aabb_config["size"][0]), float(visible_aabb_config["size"][1]), float(visible_aabb_config["size"][2]))
	var custom_aabb := AABB(aabb_min, aabb_size)
	_chunks_instance = _make_instance("ImpactDebrisChunks", _chunks_multimesh, custom_aabb)
	_sparks_instance = _make_instance("ImpactDebrisSparks", _sparks_multimesh, custom_aabb)
	_vapor_instance = _make_instance("ImpactVapor", _vapor_multimesh, custom_aabb, _vapor_material)
	_fuel_mist_instance = _make_instance("ImpactFuelMist", _fuel_mist_multimesh, custom_aabb, _fuel_mist_material)
	_allocate_slots()
	_reset_counters()

func _make_multimesh(mesh: Mesh) -> MultiMesh:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = 0
	return multimesh

func _make_instance(node_name: String, multimesh: MultiMesh, custom_aabb: AABB, material_override: Material = null) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.material_override = material_override if material_override != null else _material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.custom_aabb = custom_aabb
	add_child(instance)
	return instance

func _allocate_slots() -> void:
	_slots.clear()
	_free_slots.clear()
	_live_chunks.clear()
	_live_sparks.clear()
	_live_vapor.clear()
	_live_fuel_mist.clear()
	var default_color := PaletteData.color("fx.debris.steel")
	for index in range(_capacity_global):
		_slots.append({
			"active": false,
			"bucket": BUCKET_CHUNK,
			"serial": 0,
			"ship_key": "",
			"event_kind": "",
			"position": Vector3.ZERO,
			"velocity": Vector3.ZERO,
			"rotation": Vector3.ZERO,
			"angular_velocity": Vector3.ZERO,
			"facing": Vector3.ZERO,
			"size": Vector3.ONE,
			"ttl": 0.0,
			"max_ttl": 0.001,
			"heat": 0.0,
			"cools": false,
			"damping": 0.0,
			"color": default_color,
			"fade": 0.0
		})
		_free_slots.append(index)

func _reset_counters() -> void:
	_counters = {
		"spawned": 0,
		"despawned": 0,
		"peak_live": 0,
		"evictions": 0,
		"live": _live_total,
		"by_kind": {}
	}
	_ship_live.clear()
	_live_total = 0
	_next_serial = 1
	_sim_time = 0.0

func configure(combat_config: Dictionary, components: Dictionary) -> void:
	setup(combat_config, components)

func set_enabled(value: bool) -> void:
	_enabled = value
	if not value:
		clear()

func is_enabled() -> bool:
	return _enabled

func handle_events(events: Array) -> int:
	if not _enabled:
		return 0
	var spawned := 0
	for raw_event in events:
		if not (raw_event is Dictionary):
			continue
		var event: Dictionary = raw_event
		var caliber_override := _caliber_override_for(str(event.get("weapon_id", "")))
		var descriptors: Array[Dictionary] = DebrisMathScript.build_descriptors(event, _config, caliber_override)
		for descriptor in descriptors:
			if _spawn_descriptor(descriptor):
				spawned += 1
	_counters["live"] = _live_total
	return spawned

## Subscribes to offline transitions from the shared system_events stream:
## one small deterministic spark burst (reusing the 0.11.0 descriptor pipeline)
## plus a short emissive flicker at the module. Visual-only; never uses combat RNG.
func handle_system_events(events: Array, ship) -> int:
	if not _enabled:
		return 0
	var spawned := 0
	var ship_key := ""
	var ship_velocity := Vector3.ZERO
	var ship_angular := Vector3.ZERO
	var ship_origin := Vector3.ZERO
	var module_positions: Dictionary = {}
	if ship != null and is_instance_valid(ship):
		if ship.has_method("_telemetry_id"):
			ship_key = str(ship.call("_telemetry_id"))
		var velocity_value = ship.get("velocity")
		if velocity_value is Vector3:
			ship_velocity = velocity_value
		var angular_value = ship.get("angular_velocity")
		if angular_value is Vector3:
			ship_angular = angular_value
		var origin_value = ship.get("global_position")
		if origin_value is Vector3:
			ship_origin = origin_value
		if ship.has_method("get_visual_result"):
			var visual: Dictionary = ship.call("get_visual_result")
			var module_nodes: Dictionary = visual.get("module_nodes", {}) if visual.get("module_nodes", {}) is Dictionary else {}
			for raw_id in module_nodes.keys():
				var holder = module_nodes.get(raw_id, null)
				if holder is Node3D and is_instance_valid(holder):
					module_positions[str(raw_id)] = (holder as Node3D).global_position
	for raw_event in events:
		if not (raw_event is Dictionary):
			continue
		var event: Dictionary = raw_event
		var event_kind := str(event.get("kind", ""))
		if event_kind == "tank_ruptured" or event_kind == "fuel_vented" or event_kind == "fuel_link_ruptured":
			spawned += _handle_fuel_event(event, ship, ship_key, ship_velocity, ship_angular, ship_origin)
			continue
		if event_kind != "module_offline":
			continue
		var module_id := str(event.get("module_id", ""))
		var position: Vector3 = module_positions.get(module_id, ship_origin + Vector3.UP * 0.6)
		var tick := int(event.get("tick", 0))
		var synthetic := {
			"kind": "system_offline",
			"part_id": module_id,
			"edge_id": module_id,
			"point_world": position,
			"normal_world": Vector3.UP,
			"direction_world": Vector3.DOWN,
			"damage": 1.0,
			"tick": tick,
			"material": "",
			"part_span": 0.3,
			"part_thickness": 0.08,
			"ship_key": ship_key,
			"ship_velocity": ship_velocity,
			"ship_angular_velocity": ship_angular,
			"ship_origin_world": ship_origin,
			"weapon_id": ""
		}
		var descriptors: Array[Dictionary] = DebrisMathScript.build_descriptors(synthetic, _config)
		for descriptor in descriptors:
			if _spawn_descriptor(descriptor):
				spawned += 1
		_spawn_flicker(position, ship_key, tick)
	_counters["live"] = _live_total
	return spawned

## Emits deterministic soft-quad vapor along vent openings. Emission rate is
## proportional to volumetric flow, capped per tick, and sampled by hash only.
func handle_pressure_emitters(emitters: Array, ship, tick: int, delta: float) -> int:
	if not _enabled or _pressure_fx_config.is_empty() or emitters.is_empty():
		return 0
	var spawned := 0
	var ship_key := ""
	var ship_velocity := Vector3.ZERO
	var origin_world := Vector3.ZERO
	var ship_basis := Basis.IDENTITY
	if ship != null and is_instance_valid(ship):
		if ship.has_method("_telemetry_id"):
			ship_key = str(ship.call("_telemetry_id"))
		var velocity_value = ship.get("velocity")
		if velocity_value is Vector3:
			ship_velocity = velocity_value
		var position_value = ship.get("global_position")
		if position_value is Vector3:
			origin_world = position_value
		var basis_value = ship.get("global_transform")
		if basis_value is Transform3D:
			origin_world = (basis_value as Transform3D).origin
			ship_basis = (basis_value as Transform3D).basis
	var max_per_tick := maxi(int(_pressure_fx_config.get("max_vapor_per_tick", 16)), 0)
	if max_per_tick <= 0:
		return 0
	var rate_scale := maxf(float(_pressure_fx_config.get("emission_rate_scale", 3.0)), 0.0)
	var spread_radians := deg_to_rad(clampf(float(_pressure_fx_config.get("spread_deg", 22.0)), 0.0, 89.0))
	var speed_range := _range_from_config("speed", 1.2, 3.4)
	var ttl_range := _range_from_config("ttl", 0.7, 1.4)
	var size_range := _range_from_config("size", 0.22, 0.62)
	var damping := maxf(float(_pressure_fx_config.get("damping", 0.5)), 0.0)
	var color_token := str(_pressure_fx_config.get("color", "palette:fx.vapor"))
	var salt := _hash_salt + 131
	for raw_emitter in emitters:
		if not (raw_emitter is Dictionary):
			continue
		var emitter: Dictionary = raw_emitter
		var flow := maxf(float(emitter.get("flow", 0.0)), 0.0)
		if flow <= 0.0001:
			continue
		var panel_id := str(emitter.get("panel_id", ""))
		var expected := flow * rate_scale * delta
		var base_count := int(floor(expected))
		var fraction := expected - float(base_count)
		var gate := DebrisMathScript.sample_channel(tick, panel_id, 0, salt, 19)
		var count := base_count + (1 if gate < fraction else 0)
		if count <= 0:
			continue
		var position_world: Vector3 = origin_world + ship_basis * (emitter.get("position_local", Vector3.ZERO) as Vector3)
		var normal_local: Vector3 = emitter.get("normal_local", Vector3.UP)
		var normal_world := ship_basis * normal_local
		if normal_world.length_squared() <= 0.000001:
			normal_world = Vector3.UP
		normal_world = normal_world.normalized()
		for index in range(count):
			if spawned >= max_per_tick:
				_counters["live"] = _live_total
				return spawned
			var scatter_seed_id := "%s|vapor" % panel_id
			var azimuth := DebrisMathScript.sample_channel(tick, scatter_seed_id, index, salt, 1) * TAU
			var radial := spread_radians * sqrt(DebrisMathScript.sample_channel(tick, scatter_seed_id, index, salt, 2))
			var tangent := DebrisMathScript.direction_basis(normal_world).x
			var bitangent := DebrisMathScript.direction_basis(normal_world).y
			var scatter := tangent * (cos(azimuth) * sin(radial)) + bitangent * (sin(azimuth) * sin(radial))
			var direction := (normal_world * cos(radial) + scatter).normalized()
			var speed := lerpf(float(speed_range[0]), float(speed_range[1]), DebrisMathScript.sample_channel(tick, scatter_seed_id, index, salt, 3))
			var ttl := lerpf(float(ttl_range[0]), float(ttl_range[1]), DebrisMathScript.sample_channel(tick, scatter_seed_id, index, salt, 4))
			var size := lerpf(float(size_range[0]), float(size_range[1]), DebrisMathScript.sample_channel(tick, scatter_seed_id, index, salt, 5))
			var jitter_angle := DebrisMathScript.sample_channel(tick, scatter_seed_id, index, salt, 6) * TAU
			var jitter_radius := size * 0.35
			var jitter := tangent * (cos(jitter_angle) * jitter_radius) + bitangent * (sin(jitter_angle) * jitter_radius)
			var descriptor := {
				"bucket": BUCKET_VAPOR,
				"class": "vapor",
				"event_kind": "vapor",
				"ship_key": ship_key,
				"position": position_world + normal_world * 0.05 + jitter,
				"velocity": ship_velocity + direction * speed,
				"rotation": Vector3.ZERO,
				"angular_velocity": Vector3.ZERO,
				"facing": normal_world,
				"size": Vector3(size, size, 1.0),
				"ttl": ttl,
				"heat": 0.0,
				"cools": false,
				"damping": damping,
				"color_token": color_token
			}
			if _spawn_descriptor(descriptor):
				spawned += 1
	_counters["live"] = _live_total
	return spawned

## Emits deterministic orange fuel-mist soft quads from active breached tank
## emitters, using the same hash sampling and per-tick cap discipline as vapor.
func handle_fuel_mist_emitters(emitters: Array, ship, tick: int, delta: float) -> int:
	if not _enabled or _fuel_fx_config.is_empty() or emitters.is_empty():
		return 0
	var spawned := 0
	var ship_key := ""
	var ship_velocity := Vector3.ZERO
	var origin_world := Vector3.ZERO
	var ship_basis := Basis.IDENTITY
	if ship != null and is_instance_valid(ship):
		if ship.has_method("_telemetry_id"):
			ship_key = str(ship.call("_telemetry_id"))
		var velocity_value = ship.get("velocity")
		if velocity_value is Vector3:
			ship_velocity = velocity_value
		var transform_value = ship.get("global_transform")
		if transform_value is Transform3D:
			origin_world = (transform_value as Transform3D).origin
			ship_basis = (transform_value as Transform3D).basis
	var max_per_tick := maxi(int(_fuel_fx_config.get("max_mist_per_tick", 16)), 0)
	if max_per_tick <= 0:
		return 0
	var rate_scale := maxf(float(_fuel_fx_config.get("emission_rate_scale", 3.0)), 0.0)
	var spread_radians := deg_to_rad(clampf(float(_fuel_fx_config.get("spread_deg", 24.0)), 0.0, 89.0))
	var speed_range := _fuel_range("speed", 1.4, 3.8)
	var ttl_range := _fuel_range("ttl", 0.7, 1.4)
	var size_range := _fuel_range("size", 0.22, 0.62)
	var damping := maxf(float(_fuel_fx_config.get("damping", 0.5)), 0.0)
	var color_token := str(_fuel_fx_config.get("color", "palette:fx.fuel.mist"))
	var salt := _hash_salt + 197
	for raw_emitter in emitters:
		if not (raw_emitter is Dictionary):
			continue
		var emitter: Dictionary = raw_emitter
		var flow := maxf(float(emitter.get("flow", 0.0)), 0.0)
		if flow <= 0.0001:
			continue
		var tank_id := str(emitter.get("tank_id", emitter.get("module_id", "")))
		var expected := flow * rate_scale * delta
		var base_count := int(floor(expected))
		var fraction := expected - float(base_count)
		var gate := DebrisMathScript.sample_channel(tick, tank_id, 0, salt, 23)
		var count := base_count + (1 if gate < fraction else 0)
		if count <= 0:
			continue
		var position_world: Vector3 = origin_world + ship_basis * (emitter.get("position_local", Vector3.ZERO) as Vector3)
		var normal_local: Vector3 = emitter.get("normal_local", Vector3.UP)
		var normal_world := ship_basis * normal_local
		if normal_world.length_squared() <= 0.000001:
			normal_world = Vector3.UP
		normal_world = normal_world.normalized()
		for index in range(count):
			if spawned >= max_per_tick:
				_counters["live"] = _live_total
				return spawned
			var seed_id := "%s|fuel_mist" % tank_id
			var azimuth := DebrisMathScript.sample_channel(tick, seed_id, index, salt, 1) * TAU
			var radial := spread_radians * sqrt(DebrisMathScript.sample_channel(tick, seed_id, index, salt, 2))
			var tangent := DebrisMathScript.direction_basis(normal_world).x
			var bitangent := DebrisMathScript.direction_basis(normal_world).y
			var scatter := tangent * (cos(azimuth) * sin(radial)) + bitangent * (sin(azimuth) * sin(radial))
			var direction := (normal_world * cos(radial) + scatter).normalized()
			var speed := lerpf(float(speed_range[0]), float(speed_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 3))
			var ttl := lerpf(float(ttl_range[0]), float(ttl_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 4))
			var size := lerpf(float(size_range[0]), float(size_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 5))
			var jitter_angle := DebrisMathScript.sample_channel(tick, seed_id, index, salt, 6) * TAU
			var jitter := tangent * (cos(jitter_angle) * size * 0.35) + bitangent * (sin(jitter_angle) * size * 0.35)
			var descriptor := {
				"bucket": BUCKET_FUEL_MIST,
				"class": "fuel_mist",
				"event_kind": "fuel_mist",
				"ship_key": ship_key,
				"position": position_world + normal_world * 0.05 + jitter,
				"velocity": ship_velocity + direction * speed,
				"rotation": Vector3.ZERO,
				"angular_velocity": Vector3.ZERO,
				"facing": normal_world,
				"size": Vector3(size, size, 1.0),
				"ttl": ttl,
				"heat": 0.0,
				"cools": false,
				"damping": damping,
				"color_token": color_token
			}
			if _spawn_descriptor(descriptor):
				spawned += 1
	_counters["live"] = _live_total
	return spawned

func handle_snapshot_vent(snapshot: Dictionary, world_origin: Vector3, ship_key: String, tick: int, ship = null) -> int:
	if not _enabled or snapshot.is_empty() or _fuel_fx_config.is_empty():
		return 0
	var spawned := 0
	var velocity := Vector3.ZERO
	if ship != null and is_instance_valid(ship):
		var velocity_value = ship.get("velocity")
		if velocity_value is Vector3:
			velocity = velocity_value
	var tank_amounts: Dictionary = snapshot.get("tank_amounts", {}) if snapshot.get("tank_amounts", {}) is Dictionary else {}
	var total_fuel := 0.0
	for raw_amount in tank_amounts.values():
		total_fuel += maxf(float(raw_amount), 0.0)
	var pressures: Dictionary = snapshot.get("compartment_pressures", {}) if snapshot.get("compartment_pressures", {}) is Dictionary else {}
	var pressure_sum := 0.0
	for raw_pressure in pressures.values():
		pressure_sum += maxf(float(raw_pressure), 0.0)
	var burst_count := maxi(int(_fuel_fx_config.get("burst_instances", 18)), 0)
	if total_fuel > 0.0001:
		spawned += _spawn_fuel_burst(world_origin, velocity, ship_key, tick, mini(burst_count, 12), "snapshot_fuel")
	if pressure_sum > 0.0:
		spawned += _spawn_vapor_burst(world_origin, velocity, ship_key, tick, mini(burst_count, 8), "snapshot_pressure")
	return spawned

func _handle_fuel_event(event: Dictionary, ship, ship_key: String, ship_velocity: Vector3, ship_angular: Vector3, ship_origin: Vector3) -> int:
	var event_kind := str(event.get("kind", ""))
	var tick := int(event.get("tick", 0))
	var spawned := 0
	var burst_count := maxi(int(_fuel_fx_config.get("burst_instances", 18)), 0)
	var link_burst := maxi(int(_fuel_fx_config.get("link_burst_instances", 4)), 0)
	if event_kind == "tank_ruptured":
		var module_id := str(event.get("module_id", event.get("tank_id", "")))
		var position := _module_world_position(ship, module_id, ship_origin + Vector3.UP * 0.5)
		spawned += _spawn_fuel_burst(position, ship_velocity, ship_key, tick, mini(burst_count, 8), "tank_%s" % module_id)
	elif event_kind == "fuel_link_ruptured":
		var link_id := str(event.get("link_id", ""))
		var position := _link_world_position(ship, link_id, ship_origin + Vector3.DOWN * 0.2)
		spawned += _spawn_fuel_burst(position, ship_velocity, ship_key, tick, link_burst, "link_%s" % link_id)
	elif event_kind == "fuel_vented":
		var phase := str(event.get("phase", ""))
		if phase == "burst":
			var module_id := str(event.get("module_id", event.get("tank_id", "")))
			var position := _module_world_position(ship, module_id, ship_origin + Vector3.UP * 0.5)
			spawned += _spawn_fuel_burst(position, ship_velocity, ship_key, tick, burst_count, "dump_%s" % module_id)
		elif phase == "link":
			var link_id := str(event.get("link_id", ""))
			var position := _link_world_position(ship, link_id, ship_origin)
			spawned += _spawn_fuel_burst(position, ship_velocity, ship_key, tick, link_burst, "link_vent_%s" % link_id)
	return spawned

func _spawn_fuel_burst(origin: Vector3, inherited: Vector3, ship_key: String, tick: int, count: int, seed_id: String) -> int:
	if count <= 0 or _fuel_fx_config.is_empty():
		return 0
	var spawned := 0
	var color_token := str(_fuel_fx_config.get("color", "palette:fx.fuel.mist"))
	var spread_radians := deg_to_rad(clampf(float(_fuel_fx_config.get("spread_deg", 24.0)), 0.0, 89.0))
	var speed_range := _fuel_range("speed", 1.4, 3.8)
	var ttl_range := _fuel_range("ttl", 0.7, 1.4)
	var size_range := _fuel_range("size", 0.22, 0.62)
	var damping := maxf(float(_fuel_fx_config.get("damping", 0.5)), 0.0)
	var salt := _hash_salt + 211
	for index in range(count):
		var azimuth := DebrisMathScript.sample_channel(tick, seed_id, index, salt, 1) * TAU
		var radial := spread_radians * 1.6 * sqrt(DebrisMathScript.sample_channel(tick, seed_id, index, salt, 2))
		var direction := Vector3(cos(azimuth) * sin(radial), absf(cos(radial)) * 0.6 + 0.2, sin(azimuth) * sin(radial)).normalized()
		var speed := lerpf(float(speed_range[0]), float(speed_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 3)) * 0.9
		var ttl := lerpf(float(ttl_range[0]), float(ttl_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 4))
		var size := lerpf(float(size_range[0]), float(size_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 5))
		var jitter_angle := DebrisMathScript.sample_channel(tick, seed_id, index, salt, 6) * TAU
		var jitter_radius := size * 0.5
		var jitter := Vector3(cos(jitter_angle) * jitter_radius, sin(jitter_angle) * jitter_radius, 0.0)
		var descriptor := {
			"bucket": BUCKET_FUEL_MIST,
			"class": "fuel_mist",
			"event_kind": "fuel_mist",
			"ship_key": ship_key,
			"position": origin + jitter,
			"velocity": inherited + direction * speed,
			"rotation": Vector3.ZERO,
			"angular_velocity": Vector3.ZERO,
			"facing": direction,
			"size": Vector3(size, size, 1.0),
			"ttl": ttl,
			"heat": 0.0,
			"cools": false,
			"damping": damping,
			"color_token": color_token
		}
		if _spawn_descriptor(descriptor):
			spawned += 1
	return spawned

func _spawn_vapor_burst(origin: Vector3, inherited: Vector3, ship_key: String, tick: int, count: int, seed_id: String) -> int:
	if count <= 0 or _pressure_fx_config.is_empty():
		return 0
	var spawned := 0
	var color_token := str(_pressure_fx_config.get("color", "palette:fx.vapor"))
	var speed_range := _range_from_config("speed", 1.2, 3.4)
	var ttl_range := _range_from_config("ttl", 0.7, 1.4)
	var size_range := _range_from_config("size", 0.22, 0.62)
	var damping := maxf(float(_pressure_fx_config.get("damping", 0.5)), 0.0)
	var salt := _hash_salt + 223
	for index in range(count):
		var azimuth := DebrisMathScript.sample_channel(tick, seed_id, index, salt, 1) * TAU
		var direction := Vector3(cos(azimuth) * 0.6, 0.45 + DebrisMathScript.sample_channel(tick, seed_id, index, salt, 2) * 0.4, sin(azimuth) * 0.6).normalized()
		var speed := lerpf(float(speed_range[0]), float(speed_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 3))
		var ttl := lerpf(float(ttl_range[0]), float(ttl_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 4))
		var size := lerpf(float(size_range[0]), float(size_range[1]), DebrisMathScript.sample_channel(tick, seed_id, index, salt, 5))
		var descriptor := {
			"bucket": BUCKET_VAPOR,
			"class": "vapor",
			"event_kind": "vapor",
			"ship_key": ship_key,
			"position": origin,
			"velocity": inherited + direction * speed,
			"rotation": Vector3.ZERO,
			"angular_velocity": Vector3.ZERO,
			"facing": direction,
			"size": Vector3(size, size, 1.0),
			"ttl": ttl,
			"heat": 0.0,
			"cools": false,
			"damping": damping,
			"color_token": color_token
		}
		if _spawn_descriptor(descriptor):
			spawned += 1
	return spawned

func _module_world_position(ship, module_id: String, fallback: Vector3) -> Vector3:
	if ship != null and is_instance_valid(ship) and ship.has_method("get_visual_result") and not module_id.is_empty():
		var visual: Dictionary = ship.call("get_visual_result")
		var module_nodes: Dictionary = visual.get("module_nodes", {}) if visual.get("module_nodes", {}) is Dictionary else {}
		var holder = module_nodes.get(module_id, null)
		if holder is Node3D and is_instance_valid(holder):
			return (holder as Node3D).global_position
	return fallback

func _link_world_position(ship, link_id: String, fallback: Vector3) -> Vector3:
	if ship != null and is_instance_valid(ship) and ship.has_method("get_visual_result") and not link_id.is_empty():
		var visual: Dictionary = ship.call("get_visual_result")
		var link_nodes: Dictionary = visual.get("link_nodes", {}) if visual.get("link_nodes", {}) is Dictionary else {}
		var node = link_nodes.get(link_id, null)
		if node is Node3D and is_instance_valid(node):
			return (node as Node3D).global_position
	return fallback

func _fuel_range(key: String, fallback_min: float, fallback_max: float) -> Array:
	var raw = _fuel_fx_config.get(key, null)
	if raw is Array and (raw as Array).size() >= 2:
		return [float((raw as Array)[0]), float((raw as Array)[1])]
	return [fallback_min, fallback_max]

func _range_from_config(key: String, fallback_min: float, fallback_max: float) -> Array:
	var raw = _pressure_fx_config.get(key, null)
	if raw is Array and (raw as Array).size() >= 2:
		return [float((raw as Array)[0]), float((raw as Array)[1])]
	return [fallback_min, fallback_max]

func _spawn_flicker(position: Vector3, ship_key: String, tick: int) -> void:
	if not _enabled:
		return
	var color := PaletteData.color("fx.system.flicker")
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.34
	sphere_mesh.height = 0.68
	sphere_mesh.radial_segments = 10
	sphere_mesh.rings = 5
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = PaletteData.with_alpha(color, 0.72)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.2
	var node := MeshInstance3D.new()
	node.mesh = sphere_mesh
	node.material_override = material
	node.position = position
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_flicker_entries.append({
		"node": node,
		"material": material,
		"elapsed": 0.0,
		"duration": _flicker_duration,
		"base_color": color,
		"ship_key": ship_key,
		"tick": tick
	})

func _caliber_override_for(weapon_id: String) -> float:
	if weapon_id.is_empty():
		return -1.0
	var component = _components.get(weapon_id, null)
	if component is Dictionary:
		var override_value = (component as Dictionary).get("debris_caliber", null)
		if override_value != null:
			return float(override_value)
	return -1.0

func _spawn_descriptor(descriptor: Dictionary) -> bool:
	if _live_total >= _capacity_global and _live_total > 0:
		_evict_oldest_global()
	var ship_key := str(descriptor.get("ship_key", ""))
	if _capacity_per_ship > 0 and int(_ship_live.get(ship_key, 0)) >= _capacity_per_ship:
		_evict_oldest_for_ship(ship_key)
	if _free_slots.is_empty():
		return false
	var slot_index: int = _free_slots[_free_slots.size() - 1]
	_free_slots.remove_at(_free_slots.size() - 1)
	var slot: Dictionary = _slots[slot_index]
	var event_kind := str(descriptor.get("event_kind", ""))
	var bucket := int(descriptor.get("bucket", BUCKET_CHUNK))
	var ttl := maxf(float(descriptor.get("ttl", 0.01)), 0.001)
	slot["active"] = true
	slot["bucket"] = bucket
	slot["serial"] = _next_serial
	_next_serial += 1
	slot["ship_key"] = ship_key
	slot["event_kind"] = event_kind
	slot["position"] = descriptor.get("position", Vector3.ZERO)
	slot["velocity"] = descriptor.get("velocity", Vector3.ZERO)
	slot["rotation"] = descriptor.get("rotation", Vector3.ZERO)
	slot["angular_velocity"] = descriptor.get("angular_velocity", Vector3.ZERO)
	slot["facing"] = descriptor.get("facing", Vector3.ZERO)
	slot["size"] = descriptor.get("size", Vector3.ONE)
	slot["ttl"] = ttl
	slot["max_ttl"] = ttl
	slot["heat"] = clampf(float(descriptor.get("heat", 0.0)), 0.0, 1.0)
	slot["cools"] = bool(descriptor.get("cools", false))
	slot["damping"] = maxf(float(descriptor.get("damping", 0.0)), 0.0)
	slot["color"] = PaletteData.resolve(str(descriptor.get("color_token", "")), PaletteData.color("fx.debris.steel"))
	slot["fade"] = 1.0
	if bucket == BUCKET_CHUNK:
		_live_chunks.append(slot_index)
	elif bucket == BUCKET_VAPOR:
		_live_vapor.append(slot_index)
	elif bucket == BUCKET_FUEL_MIST:
		_live_fuel_mist.append(slot_index)
	else:
		_live_sparks.append(slot_index)
	_live_total += 1
	_ship_live[ship_key] = int(_ship_live.get(ship_key, 0)) + 1
	_counters["spawned"] = int(_counters.get("spawned", 0)) + 1
	_counters["live"] = _live_total
	_counters["peak_live"] = maxi(int(_counters.get("peak_live", 0)), _live_total)
	if not event_kind.is_empty():
		var by_kind: Dictionary = _counters["by_kind"]
		by_kind[event_kind] = int(by_kind.get(event_kind, 0)) + 1
	return true

func _evict_oldest_global() -> void:
	var best_index := -1
	var best_serial := 0x7FFFFFFF
	for slot_index in _live_chunks:
		var serial := int((_slots[slot_index] as Dictionary).get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	for slot_index in _live_sparks:
		var serial := int((_slots[slot_index] as Dictionary).get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	for slot_index in _live_vapor:
		var serial := int((_slots[slot_index] as Dictionary).get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	for slot_index in _live_fuel_mist:
		var serial := int((_slots[slot_index] as Dictionary).get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	if best_index >= 0:
		_release_slot(best_index, true)

func _evict_oldest_for_ship(ship_key: String) -> void:
	var best_index := -1
	var best_serial := 0x7FFFFFFF
	for slot_index in _live_chunks:
		var slot: Dictionary = _slots[slot_index]
		if str(slot.get("ship_key", "")) != ship_key:
			continue
		var serial := int(slot.get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	for slot_index in _live_sparks:
		var slot: Dictionary = _slots[slot_index]
		if str(slot.get("ship_key", "")) != ship_key:
			continue
		var serial := int(slot.get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	for slot_index in _live_vapor:
		var slot: Dictionary = _slots[slot_index]
		if str(slot.get("ship_key", "")) != ship_key:
			continue
		var serial := int(slot.get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	for slot_index in _live_fuel_mist:
		var slot: Dictionary = _slots[slot_index]
		if str(slot.get("ship_key", "")) != ship_key:
			continue
		var serial := int(slot.get("serial", 0))
		if serial < best_serial:
			best_serial = serial
			best_index = slot_index
	if best_index >= 0:
		_release_slot(best_index, true)

func _release_slot(slot_index: int, eviction: bool) -> void:
	var slot: Dictionary = _slots[slot_index]
	var bucket := int(slot.get("bucket", BUCKET_CHUNK))
	if bucket == BUCKET_CHUNK:
		_live_chunks.erase(slot_index)
	elif bucket == BUCKET_VAPOR:
		_live_vapor.erase(slot_index)
	elif bucket == BUCKET_FUEL_MIST:
		_live_fuel_mist.erase(slot_index)
	else:
		_live_sparks.erase(slot_index)
	slot["active"] = false
	_free_slots.append(slot_index)
	_live_total = maxi(_live_total - 1, 0)
	var ship_key := str(slot.get("ship_key", ""))
	var remaining := int(_ship_live.get(ship_key, 0)) - 1
	if remaining <= 0:
		_ship_live.erase(ship_key)
	else:
		_ship_live[ship_key] = remaining
	if eviction:
		_counters["evictions"] = int(_counters.get("evictions", 0)) + 1
	else:
		_counters["despawned"] = int(_counters.get("despawned", 0)) + 1
	_counters["live"] = _live_total

## Advances every live piece on the fixed tick: ballistic motion, damping,
## tumbling, TTL despawn, and sim-time heat cooling (never wall-clock time).
func step(delta: float) -> void:
	if not _enabled:
		return
	_sim_time += delta
	_step_flickers(delta)
	_step_bucket(_live_chunks, delta)
	_step_bucket(_live_sparks, delta)
	_step_bucket(_live_vapor, delta)
	_step_bucket(_live_fuel_mist, delta)
	_counters["live"] = _live_total
	if _live_total > 0:
		_upload_multimeshes()
	else:
		_chunks_multimesh.instance_count = 0
		_sparks_multimesh.instance_count = 0
		_vapor_multimesh.instance_count = 0
		_fuel_mist_multimesh.instance_count = 0

func _step_bucket(live: Array[int], delta: float) -> void:
	var index := live.size() - 1
	while index >= 0:
		var slot_index := live[index]
		var slot: Dictionary = _slots[slot_index]
		var ttl := float(slot.get("ttl", 0.0)) - delta
		if ttl <= 0.0:
			_release_slot(slot_index, false)
		else:
			slot["ttl"] = ttl
			var velocity: Vector3 = slot.get("velocity", Vector3.ZERO)
			var damping := float(slot.get("damping", 0.0))
			if damping > 0.0:
				velocity = DebrisMathScript.damp_velocity(velocity, damping, delta)
				slot["velocity"] = velocity
			slot["position"] = (slot.get("position", Vector3.ZERO) as Vector3) + velocity * delta
			slot["rotation"] = (slot.get("rotation", Vector3.ZERO) as Vector3) + (slot.get("angular_velocity", Vector3.ZERO) as Vector3) * delta
			var heat := float(slot.get("heat", 0.0))
			if bool(slot.get("cools", false)):
				heat = maxf(0.0, heat - delta / _heat_cool_time)
				slot["heat"] = heat
			var max_ttl := maxf(float(slot.get("max_ttl", 0.001)), 0.001)
			var fade_window := maxf(max_ttl * _fade_fraction, 0.01)
			slot["fade"] = clampf(ttl / fade_window, 0.0, 1.0)
		index -= 1

func _step_flickers(delta: float) -> void:
	var index := _flicker_entries.size() - 1
	while index >= 0:
		var entry: Dictionary = _flicker_entries[index]
		var elapsed := float(entry.get("elapsed", 0.0)) + delta
		var duration := maxf(float(entry.get("duration", _flicker_duration)), 0.01)
		var node = entry.get("node", null)
		if elapsed >= duration:
			if node is Node3D and is_instance_valid(node):
				(node as Node3D).queue_free()
			_flicker_entries.remove_at(index)
		else:
			entry["elapsed"] = elapsed
			var phase := clampf(elapsed / duration, 0.0, 1.0)
			var pulse := 0.55 + 0.45 * sin(phase * PI * 6.0)
			var material = entry.get("material", null)
			var base_color: Color = entry.get("base_color", PaletteData.color("fx.system.flicker"))
			if material is StandardMaterial3D:
				var mat: StandardMaterial3D = material
				mat.albedo_color = PaletteData.with_alpha(base_color, clampf(0.72 * (1.0 - phase), 0.0, 1.0))
				mat.emission_energy_multiplier = 2.2 * pulse
			if node is Node3D and is_instance_valid(node):
				var scale_value := 0.7 + 0.45 * pulse
				(node as Node3D).scale = Vector3.ONE * scale_value
		index -= 1

func _upload_multimeshes() -> void:
	var chunk_count := _live_chunks.size()
	_chunks_multimesh.instance_count = chunk_count
	for output_index in range(chunk_count):
		var slot: Dictionary = _slots[_live_chunks[output_index]]
		var rotation: Vector3 = slot.get("rotation", Vector3.ZERO)
		var size: Vector3 = slot.get("size", Vector3.ONE)
		var basis := Basis.from_euler(rotation).scaled(size)
		_chunks_multimesh.set_instance_transform(output_index, Transform3D(basis, slot.get("position", Vector3.ZERO)))
		_chunks_multimesh.set_instance_color(output_index, slot.get("color", _custom_template))
		_chunks_multimesh.set_instance_custom_data(output_index, _custom_data(float(slot.get("heat", 0.0)), float(slot.get("fade", 0.0))))
	var spark_count := _live_sparks.size()
	_sparks_multimesh.instance_count = spark_count
	for output_index in range(spark_count):
		var slot: Dictionary = _slots[_live_sparks[output_index]]
		var velocity: Vector3 = slot.get("velocity", Vector3.FORWARD)
		var size: Vector3 = slot.get("size", Vector3.ONE)
		var basis := DebrisMathScript.direction_basis(velocity).scaled(size)
		_sparks_multimesh.set_instance_transform(output_index, Transform3D(basis, slot.get("position", Vector3.ZERO)))
		_sparks_multimesh.set_instance_color(output_index, slot.get("color", _custom_template))
		_sparks_multimesh.set_instance_custom_data(output_index, _custom_data(float(slot.get("heat", 0.0)), float(slot.get("fade", 0.0))))
	var vapor_count := _live_vapor.size()
	_vapor_multimesh.instance_count = vapor_count
	for output_index in range(vapor_count):
		var slot: Dictionary = _slots[_live_vapor[output_index]]
		var facing: Vector3 = slot.get("facing", Vector3.ZERO)
		if facing.length_squared() <= 0.000001:
			facing = slot.get("velocity", Vector3.FORWARD)
		var vapor_size: Vector3 = slot.get("size", Vector3.ONE)
		var vapor_basis := DebrisMathScript.direction_basis(facing).scaled(Vector3(maxf(vapor_size.x, 0.01), maxf(vapor_size.y, 0.01), 1.0))
		_vapor_multimesh.set_instance_transform(output_index, Transform3D(vapor_basis, slot.get("position", Vector3.ZERO)))
		_vapor_multimesh.set_instance_color(output_index, slot.get("color", _custom_template))
		_vapor_multimesh.set_instance_custom_data(output_index, _custom_data(float(slot.get("heat", 0.0)), float(slot.get("fade", 0.0))))
	var fuel_mist_count := _live_fuel_mist.size()
	_fuel_mist_multimesh.instance_count = fuel_mist_count
	for output_index in range(fuel_mist_count):
		var slot: Dictionary = _slots[_live_fuel_mist[output_index]]
		var facing: Vector3 = slot.get("facing", Vector3.ZERO)
		if facing.length_squared() <= 0.000001:
			facing = slot.get("velocity", Vector3.FORWARD)
		var mist_size: Vector3 = slot.get("size", Vector3.ONE)
		var mist_basis := DebrisMathScript.direction_basis(facing).scaled(Vector3(maxf(mist_size.x, 0.01), maxf(mist_size.y, 0.01), 1.0))
		_fuel_mist_multimesh.set_instance_transform(output_index, Transform3D(mist_basis, slot.get("position", Vector3.ZERO)))
		_fuel_mist_multimesh.set_instance_color(output_index, slot.get("color", _custom_template))
		_fuel_mist_multimesh.set_instance_custom_data(output_index, _custom_data(float(slot.get("heat", 0.0)), float(slot.get("fade", 0.0))))

func _custom_data(heat: float, fade: float) -> Color:
	var value := _custom_template
	value.r = clampf(heat, 0.0, 1.0)
	value.g = clampf(fade, 0.0, 1.0)
	return value

func clear() -> void:
	for slot_index in _live_chunks:
		var slot: Dictionary = _slots[slot_index]
		slot["active"] = false
		_free_slots.append(slot_index)
	for slot_index in _live_sparks:
		var slot: Dictionary = _slots[slot_index]
		slot["active"] = false
		_free_slots.append(slot_index)
	for slot_index in _live_vapor:
		var slot: Dictionary = _slots[slot_index]
		slot["active"] = false
		_free_slots.append(slot_index)
	for slot_index in _live_fuel_mist:
		var slot: Dictionary = _slots[slot_index]
		slot["active"] = false
		_free_slots.append(slot_index)
	_live_chunks.clear()
	_live_sparks.clear()
	_live_vapor.clear()
	_live_fuel_mist.clear()
	for entry in _flicker_entries:
		var node = entry.get("node", null)
		if node is Node3D and is_instance_valid(node):
			(node as Node3D).queue_free()
	_flicker_entries.clear()
	_ship_live.clear()
	_live_total = 0
	_counters["live"] = 0
	if _chunks_multimesh != null:
		_chunks_multimesh.instance_count = 0
	if _sparks_multimesh != null:
		_sparks_multimesh.instance_count = 0
	if _vapor_multimesh != null:
		_vapor_multimesh.instance_count = 0
	if _fuel_mist_multimesh != null:
		_fuel_mist_multimesh.instance_count = 0

func get_counters() -> Dictionary:
	var counters := _counters.duplicate(true)
	counters["live"] = _live_total
	return counters

func get_counters_ref() -> Dictionary:
	_counters["live"] = _live_total
	return _counters

func get_live_count() -> int:
	return _live_total

func get_live_counts_by_bucket() -> Array[int]:
	return [_live_chunks.size(), _live_sparks.size(), _live_vapor.size(), _live_fuel_mist.size()]

func get_debug_state() -> Dictionary:
	return {
		"enabled": _enabled,
		"sim_time": _sim_time,
		"live": _live_total,
		"live_chunks": _live_chunks.size(),
		"live_sparks": _live_sparks.size(),
		"live_vapor": _live_vapor.size(),
		"live_fuel_mist": _live_fuel_mist.size(),
		"flickers": _flicker_entries.size(),
		"per_ship": _ship_live.duplicate(),
		"counters": get_counters()
	}
