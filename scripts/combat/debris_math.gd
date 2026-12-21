extends RefCounted

## Pure, deterministic debris math. Every descriptor is derived from the impact
## event plus fixed data; sampling never touches the combat RNG or wall-clock
## time, so the same seed and orders always produce the same debris field.

const EPSILON := 0.000001
const HASH_OFFSET_BASIS := 2166136261
const HASH_PRIME := 16777619

const KIND_STOPPED := "panel_stopped"
const KIND_PENETRATED := "panel_penetrated"
const KIND_BREACHED := "panel_breached"
const KIND_DESTROYED := "panel_destroyed"
const KIND_EDGE_HIT := "edge_hit"
const KIND_EDGE_SEVERED := "edge_severed"
const KIND_DEFLECT := "armor_deflect"
const KIND_SHIELD_HIT := "shield_hit"

# Sampling channel indices. Each descriptor has one seed keyed by
# (tick, part_id, spawn_index, salt); channels mix that seed cheaply.
const CH_SPEED := 1
const CH_AZIMUTH := 2
const CH_RADIAL := 3
const CH_SIZE_X := 4
const CH_SIZE_Y := 5
const CH_SIZE_Z := 6
const CH_RING_RADIUS := 7
const CH_RING_LIFT := 8
const CH_RING_ANGLE := 9
const CH_TTL := 10
const CH_SPIN_X := 11
const CH_SPIN_Y := 12
const CH_SPIN_Z := 13
const CH_SPIN_MAGNITUDE := 14
const CH_ROT_X := 15
const CH_ROT_Y := 16
const CH_ROT_Z := 17
const CH_CHIP_SCALE := 18

static func _seed_key(tick: int, part_id: String, spawn_index: int, salt: int) -> int:
	var key := "%d|%s|%d|%d" % [tick, part_id, spawn_index, salt]
	var value := HASH_OFFSET_BASIS
	for index in range(key.length()):
		value = ((value ^ key.unicode_at(index)) * HASH_PRIME) & 0xFFFFFFFF
	return value

static func _descriptor_seed(base_seed: int, spawn_index: int) -> int:
	var value := (base_seed ^ (spawn_index * 0x9E3779B1)) & 0xFFFFFFFF
	value = (value ^ (value >> 16)) & 0xFFFFFFFF
	value = (value * 0x7FEB352D) & 0xFFFFFFFF
	value = (value ^ (value >> 15)) & 0xFFFFFFFF
	value = (value * 0x846CA68B) & 0xFFFFFFFF
	return (value ^ (value >> 16)) & 0xFFFFFFFF

static func _mix_unit(seed: int, channel: int) -> float:
	var value := (seed + channel * 0x9E3779B1) & 0xFFFFFFFF
	value = (value ^ (value >> 16)) & 0xFFFFFFFF
	value = (value * 0x7FEB352D) & 0xFFFFFFFF
	value = (value ^ (value >> 15)) & 0xFFFFFFFF
	value = (value * 0x846CA68B) & 0xFFFFFFFF
	value = (value ^ (value >> 16)) & 0xFFFFFFFF
	return float(value & 0xFFFFFF) / float(0x1000000)

static func _mix_range(seed: int, channel: int, minimum_value: float, maximum_value: float) -> float:
	return lerpf(minimum_value, maximum_value, _mix_unit(seed, channel))

## Deterministic unit float in [0, 1) keyed by tick, part id, spawn index, salt.
static func sample_unit(tick: int, part_id: String, spawn_index: int, salt: int) -> float:
	return _mix_unit(_seed_key(tick, part_id, spawn_index, salt), 0)

static func sample_range(tick: int, part_id: String, spawn_index: int, salt: int, minimum_value: float, maximum_value: float) -> float:
	return lerpf(minimum_value, maximum_value, sample_unit(tick, part_id, spawn_index, salt))

## Deterministic channel sample sharing the same (tick, part_id, spawn_index, salt) seed.
static func sample_channel(tick: int, part_id: String, spawn_index: int, salt: int, channel: int) -> float:
	return _mix_unit(_seed_key(tick, part_id, spawn_index, salt), channel)

static func _vector_field(source: Dictionary, key: String, fallback: Vector3) -> Vector3:
	var value = source.get(key, fallback)
	if value is Vector3:
		return value
	return fallback

static func _safe_normalized(value: Vector3, fallback: Vector3) -> Vector3:
	if value.length_squared() <= EPSILON:
		return fallback
	return value.normalized()

## Reflects the incoming shot direction about a surface normal. A front-face
## normal opposes the incoming direction, so the reflection is ejecta back
## toward the shooter.
static func reflect_direction(direction: Vector3, normal: Vector3) -> Vector3:
	var safe_direction := _safe_normalized(direction, Vector3.FORWARD)
	var safe_normal := _safe_normalized(normal, Vector3.UP)
	var reflected := safe_direction - 2.0 * safe_direction.dot(safe_normal) * safe_normal
	if reflected.length_squared() <= EPSILON:
		return -safe_direction
	return reflected.normalized()

static func caliber_for(damage: float, fx_config: Dictionary, override_value: float = -1.0) -> float:
	var minimum_value := maxf(float(fx_config.get("caliber_min", 0.02)), 0.001)
	var maximum_value := maxf(float(fx_config.get("caliber_max", 0.08)), minimum_value)
	if override_value > 0.0:
		return clampf(override_value, minimum_value, maximum_value)
	var scale := maxf(float(fx_config.get("caliber_scale", 0.025)), 0.0)
	var raw := pow(maxf(damage, 0.0), 1.0 / 3.0) * scale
	return clampf(raw, minimum_value, maximum_value)

static func kind_counts(kind: String, fx_config: Dictionary) -> Dictionary:
	var kinds: Dictionary = fx_config.get("kinds", {})
	var entry = kinds.get(kind, {})
	if entry is Dictionary:
		return entry
	return {}

## Mirrors StructuralCombat.compute_detached_motion(): debris pieces inherit
## the parent ship's linear velocity plus the tangential term from its angular
## velocity at the impact point.
static func inherited_point_velocity(event: Dictionary) -> Vector3:
	var velocity := _vector_field(event, "ship_velocity", Vector3.ZERO)
	var angular := _vector_field(event, "ship_angular_velocity", Vector3.ZERO)
	var origin := _vector_field(event, "ship_origin_world", Vector3.ZERO)
	var point := _vector_field(event, "point_world", Vector3.ZERO)
	return velocity + angular.cross(point - origin)

static func damp_velocity(velocity: Vector3, damping: float, delta: float) -> Vector3:
	var factor := maxf(0.0, 1.0 - maxf(damping, 0.0) * maxf(delta, 0.0))
	return velocity * factor

static func direction_basis(direction: Vector3) -> Basis:
	var z_axis := _safe_normalized(direction, Vector3.FORWARD)
	var reference := Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := reference.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, z_axis)

static func _cone_direction(seed: int, axis: Vector3, cone_radians: float) -> Vector3:
	var safe_axis := _safe_normalized(axis, Vector3.FORWARD)
	var reference := Vector3.UP if absf(safe_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var tangent := reference.cross(safe_axis).normalized()
	var bitangent := safe_axis.cross(tangent).normalized()
	var radial := cone_radians * sqrt(clampf(_mix_unit(seed, CH_RADIAL), 0.0, 1.0))
	var azimuth := _mix_unit(seed, CH_AZIMUTH) * TAU
	var offset := tangent * (cos(azimuth) * sin(radial)) + bitangent * (sin(azimuth) * sin(radial))
	var direction := safe_axis * cos(radial) + offset
	if direction.length_squared() <= EPSILON:
		return safe_axis
	return direction.normalized()

static func _range_pair(config: Dictionary, key: String, fallback_minimum: float, fallback_maximum: float) -> Array:
	var value = config.get(key, null)
	if value is Array and (value as Array).size() >= 2:
		var minimum_value := float((value as Array)[0])
		var maximum_value := float((value as Array)[1])
		return [minimum_value, maxf(minimum_value, maximum_value)]
	return [fallback_minimum, maxf(fallback_minimum, fallback_maximum)]

static func _debris_color_token(material_id: String, fx_config: Dictionary) -> String:
	var colors: Dictionary = fx_config.get("colors", {})
	var debris_colors: Dictionary = colors.get("debris", {})
	return str(debris_colors.get(material_id, debris_colors.get("default", "palette:fx.debris.steel")))

static func _ring_offset(seed: int, outward: Vector3, size_hint: float) -> Vector3:
	var safe_outward := _safe_normalized(outward, Vector3.UP)
	var reference := Vector3.UP if absf(safe_outward.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var tangent := reference.cross(safe_outward).normalized()
	var bitangent := safe_outward.cross(tangent).normalized()
	var angle := _mix_unit(seed, CH_RING_ANGLE) * TAU
	var radius := size_hint * _mix_range(seed, CH_RING_RADIUS, 0.35, 1.6)
	var lift := size_hint * _mix_range(seed, CH_RING_LIFT, 0.05, 0.55)
	return safe_outward * lift + tangent * (cos(angle) * radius) + bitangent * (sin(angle) * radius)

static func _debris_size(seed: int, base_size: float, minimum_jitter: float, maximum_jitter: float) -> Vector3:
	var jitter := _mix_range(seed, CH_SIZE_X, minimum_jitter, maximum_jitter)
	var first := maxf(base_size * jitter, 0.01)
	var second := first * _mix_range(seed, CH_SIZE_Y, 0.55, 1.05)
	var third := first * _mix_range(seed, CH_SIZE_Z, 0.55, 1.05)
	return Vector3(first, second, third)

static func _tumbling_descriptor(
		debris_class: String,
		event_kind: String,
		seed: int,
		ship_key: String,
		origin: Vector3,
		outward: Vector3,
		axis: Vector3,
		cone: float,
		inherited: Vector3,
		size: Vector3,
		speed_range: Array,
		ttl_range: Array,
		damping: float,
		spin_magnitude: float,
		color_token: String
	) -> Dictionary:
	var safe_outward := _safe_normalized(outward, Vector3.UP)
	var size_hint := maxf(minf(size.x, minf(size.y, size.z)), 0.02)
	var offset := _ring_offset(seed, safe_outward, size_hint)
	var speed_sample := _mix_range(seed, CH_SPEED, float(speed_range[0]), float(speed_range[1]))
	var cone_direction := _cone_direction(seed, axis, cone)
	var spin_x := _mix_range(seed, CH_SPIN_X, -1.0, 1.0)
	var spin_y := _mix_range(seed, CH_SPIN_Y, -1.0, 1.0)
	var spin_z := _mix_range(seed, CH_SPIN_Z, -1.0, 1.0)
	var spin_vector := Vector3(spin_x, spin_y, spin_z)
	if spin_vector.length_squared() <= EPSILON:
		spin_vector = Vector3.UP
	spin_vector = spin_vector.normalized() * spin_magnitude * _mix_range(seed, CH_SPIN_MAGNITUDE, 0.5, 1.5)
	var rotation := Vector3((spin_x + 1.0) * PI, (spin_y + 1.0) * PI, (spin_z + 1.0) * PI)
	return {
		"bucket": 0,
		"class": debris_class,
		"event_kind": event_kind,
		"ship_key": ship_key,
		"position": origin + offset,
		"velocity": inherited + cone_direction * speed_sample,
		"rotation": rotation,
		"angular_velocity": spin_vector,
		"size": size,
		"ttl": _mix_range(seed, CH_TTL, float(ttl_range[0]), float(ttl_range[1])),
		"heat": 1.0,
		"cools": true,
		"damping": damping,
		"color_token": color_token,
		"spawn_index": 0
	}

static func _streak_descriptor(
		debris_class: String,
		event_kind: String,
		seed: int,
		spawn_index: int,
		ship_key: String,
		origin: Vector3,
		axis: Vector3,
		cone: float,
		inherited: Vector3,
		thickness: float,
		stretch: float,
		speed_range: Array,
		ttl_range: Array,
		damping: float,
		color_token: String
	) -> Dictionary:
	var speed_sample := _mix_range(seed, CH_SPEED, float(speed_range[0]), float(speed_range[1]))
	var cone_direction := _cone_direction(seed, axis, cone)
	return {
		"bucket": 1,
		"class": debris_class,
		"event_kind": event_kind,
		"ship_key": ship_key,
		"position": origin,
		"velocity": inherited + cone_direction * speed_sample,
		"rotation": Vector3.ZERO,
		"angular_velocity": Vector3.ZERO,
		"size": Vector3(thickness, thickness, maxf(thickness, speed_sample * stretch)),
		"ttl": _mix_range(seed, CH_TTL, float(ttl_range[0]), float(ttl_range[1])),
		"heat": 1.0,
		"cools": false,
		"damping": damping,
		"color_token": color_token,
		"spawn_index": spawn_index
	}

## Expands one impact event into ordered, deterministic visual debris
## descriptors. Each descriptor carries world-space spawn state; the scene
## service integrates it on the fixed tick without touching combat state.
static func build_descriptors(event: Dictionary, fx_config: Dictionary, caliber_override: float = -1.0) -> Array[Dictionary]:
	var descriptors: Array[Dictionary] = []
	var kind := str(event.get("kind", ""))
	var counts := kind_counts(kind, fx_config)
	var chunk_count := maxi(int(counts.get("chunks", 0)), 0)
	var chip_count := maxi(int(counts.get("chips", 0)), 0)
	var spark_count := maxi(int(counts.get("sparks", 0)), 0)
	var tracer_count := maxi(int(counts.get("tracers", 0)), 0)
	if chunk_count + chip_count + spark_count + tracer_count <= 0:
		return descriptors
	var tick := int(event.get("tick", 0))
	var part_id := str(event.get("part_id", event.get("edge_id", "")))
	if part_id.is_empty():
		part_id = str(event.get("edge_id", ""))
	var salt := int(fx_config.get("hash_salt", 7919))
	var base_seed := _seed_key(tick, part_id, 0, salt)
	var ship_key := str(event.get("ship_key", ""))
	var material_id := str(event.get("material", ""))
	var damage := maxf(float(event.get("damage", 0.0)), 0.0)
	var point := _vector_field(event, "point_world", Vector3.ZERO)
	var direction := _safe_normalized(_vector_field(event, "direction_world", Vector3.FORWARD), Vector3.FORWARD)
	var normal := _safe_normalized(_vector_field(event, "normal_world", -direction), -direction)
	var reflected := reflect_direction(direction, normal)
	var thickness := clampf(float(event.get("part_thickness", 0.08)), 0.01, 4.0)
	var span := maxf(float(event.get("part_span", 1.0)), 0.1)
	var back_point := point + direction * thickness
	var inherited := inherited_point_velocity(event)
	var caliber := caliber_for(damage, fx_config, caliber_override)
	var chunk_minimum := maxf(float(fx_config.get("chunk_min", 0.05)), 0.005)
	var chunk_maximum := maxf(float(fx_config.get("chunk_max", 0.9)), chunk_minimum)
	var chunk_base := clampf(span / 3.0, chunk_minimum, chunk_maximum)
	var cone_config: Dictionary = fx_config.get("cone_deg", {})
	var ejecta_cone := deg_to_rad(clampf(float(cone_config.get("ejecta", 34.0)), 0.0, 89.0))
	var spall_cone := deg_to_rad(clampf(float(cone_config.get("spall", 22.0)), 0.0, 89.0))
	var spark_cone := deg_to_rad(clampf(float(cone_config.get("spark", 26.0)), 0.0, 89.0))
	var ttl_config: Dictionary = fx_config.get("ttl", {})
	var speed_config: Dictionary = fx_config.get("speed", {})
	var damping_config: Dictionary = fx_config.get("damping", {})
	var spin_config: Dictionary = fx_config.get("spin", {})
	var colors: Dictionary = fx_config.get("colors", {})
	var debris_color_token := _debris_color_token(material_id, fx_config)
	var spark_color_token := str(colors.get("spark", "palette:fx.spark"))
	var ricochet_color_token := str(colors.get("ricochet", "palette:fx.ricochet"))
	var shield_color_token := str(colors.get("shield", "palette:fx.shield"))
	var is_spall_kind := kind == KIND_PENETRATED or kind == KIND_BREACHED or kind == KIND_DESTROYED
	var is_deflect_kind := kind == KIND_DEFLECT
	var is_shield_kind := kind == KIND_SHIELD_HIT
	var chunk_ttl := _range_pair(ttl_config, "chunk", 5.0, 7.0)
	var chip_ttl := _range_pair(ttl_config, "chip", 2.5, 4.0)
	var spark_ttl := _range_pair(ttl_config, "spark", 0.25, 0.6)
	var tracer_ttl := _range_pair(ttl_config, "tracer", 0.22, 0.42)
	var chunk_speed := _range_pair(speed_config, "chunk", 2.5, 6.5)
	var chip_speed := _range_pair(speed_config, "chip", 4.0, 11.0)
	var spark_speed := _range_pair(speed_config, "spark", 9.0, 22.0)
	var tracer_speed := _range_pair(speed_config, "tracer", 28.0, 42.0)
	var chunk_damping := maxf(float(damping_config.get("chunk", 0.06)), 0.0)
	var chip_damping := maxf(float(damping_config.get("chip", 0.12)), 0.0)
	var spark_damping := maxf(float(damping_config.get("spark", 0.0)), 0.0)
	var tracer_damping := maxf(float(damping_config.get("tracer", 0.0)), 0.0)
	var chunk_spin := maxf(float(spin_config.get("chunk", 1.4)), 0.0)
	var chip_spin := maxf(float(spin_config.get("chip", 3.2)), 0.0)
	var spark_stretch := maxf(float(fx_config.get("spark_stretch", 0.045)), 0.001)
	var tracer_stretch := maxf(float(fx_config.get("tracer_stretch", 0.06)), 0.001)
	var spark_thickness := maxf(caliber * 0.32, 0.008)
	var chip_maximum := maxf(float(fx_config.get("caliber_max", 0.08)), 0.012)
	# Penetrating hits eject a small forward chip fan off the front face while
	# the main burst leaves the back face along the shot axis.
	var minor_front := 0
	if is_spall_kind and chip_count > 0:
		minor_front = maxi(1, chip_count / 4)
	var spawn_index := 0

	for index in range(chunk_count):
		var seed := _descriptor_seed(base_seed, spawn_index)
		var spall := is_spall_kind
		var origin := back_point if spall else point
		var outward := direction if spall else (reflected if (is_deflect_kind or is_shield_kind) else normal)
		var axis := direction if spall else reflected
		var cone := spall_cone if spall else ejecta_cone
		var chunk_size := _debris_size(seed, chunk_base, 0.68, 1.28)
		var descriptor := _tumbling_descriptor(
			"chunk", kind, seed, ship_key, origin, outward, axis, cone,
			inherited, chunk_size, chunk_speed, chunk_ttl, chunk_damping, chunk_spin,
			debris_color_token
		)
		descriptor["spawn_index"] = spawn_index
		descriptors.append(descriptor)
		spawn_index += 1

	for index in range(chip_count):
		var seed := _descriptor_seed(base_seed, spawn_index)
		var front_ejecta := not is_spall_kind or index < minor_front
		var origin := point if front_ejecta else back_point
		var outward := normal if front_ejecta else direction
		var axis := reflected if front_ejecta else direction
		var cone := ejecta_cone if front_ejecta else spall_cone
		var chip_scale := caliber * _mix_range(seed, CH_CHIP_SCALE, 0.65, 1.0)
		chip_scale = maxf(chip_scale, 0.012)
		var chip_size := _debris_size(seed, chip_scale, 0.72, 1.18)
		chip_size = Vector3(
			minf(chip_size.x, chip_maximum),
			minf(chip_size.y, chip_maximum),
			minf(chip_size.z, chip_maximum)
		)
		var descriptor := _tumbling_descriptor(
			"chip", kind, seed, ship_key, origin, outward, axis, cone,
			inherited, chip_size, chip_speed, chip_ttl, chip_damping, chip_spin,
			debris_color_token
		)
		descriptor["spawn_index"] = spawn_index
		descriptors.append(descriptor)
		spawn_index += 1

	for index in range(spark_count):
		var seed := _descriptor_seed(base_seed, spawn_index)
		var front_spark := true
		if is_spall_kind:
			# Split the spark fan across the exit spall and the front ejecta so
			# the penetration axis stays legible in both directions.
			front_spark = index % 2 == 0
		var origin := point if front_spark else back_point
		var axis := reflected if front_spark or not is_spall_kind else direction
		var cone := spark_cone if front_spark or not is_spall_kind else spall_cone
		var spark_descriptor := _streak_descriptor(
			"spark", kind, seed, spawn_index, ship_key, origin, axis, cone,
			inherited, spark_thickness, spark_stretch, spark_speed, spark_ttl,
			spark_damping, spark_color_token
		)
		descriptors.append(spark_descriptor)
		spawn_index += 1

	for index in range(tracer_count):
		var seed := _descriptor_seed(base_seed, spawn_index)
		var tracer_descriptor := _streak_descriptor(
			"tracer", kind, seed, spawn_index, ship_key, point, reflected,
			ejecta_cone * 0.25, inherited, spark_thickness * 0.72, tracer_stretch,
			tracer_speed, tracer_ttl, tracer_damping,
			shield_color_token if is_shield_kind else ricochet_color_token
		)
		descriptors.append(tracer_descriptor)
		spawn_index += 1

	return descriptors
