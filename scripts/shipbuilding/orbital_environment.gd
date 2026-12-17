class_name OrbitalEnvironment
extends Node3D

const DryDockBuilderScript = preload("res://scripts/shipbuilding/dry_dock_builder.gd")
const SKY_SHADER_PATH := "res://shaders/orbital_sky.gdshader"
const PLANET_SHADER_PATH := "res://shaders/orbital_planet.gdshader"
const ATMOSPHERE_SHADER_PATH := "res://shaders/orbital_atmosphere.gdshader"

var config: Dictionary = {}
var _world_environment: WorldEnvironment
var _planet: MeshInstance3D
var _atmosphere: MeshInstance3D
var _key_light: DirectionalLight3D
var _fill_light: DirectionalLight3D
var _planet_rotation_deg_per_sec: float = 0.0
var _built: bool = false

func _ready() -> void:
	_ensure_built()

func _process(delta: float) -> void:
	if not _built or _planet == null or is_zero_approx(_planet_rotation_deg_per_sec):
		return
	var turn := deg_to_rad(_planet_rotation_deg_per_sec * delta)
	_planet.rotate_object_local(Vector3.UP, turn)
	if _atmosphere != null:
		_atmosphere.rotate_object_local(Vector3.UP, turn)

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	config = DryDockBuilderScript.load_config()
	_build_environment()
	_build_planet()
	_build_lights()

func get_world_environment() -> WorldEnvironment:
	_ensure_built()
	return _world_environment

func get_planet() -> MeshInstance3D:
	_ensure_built()
	return _planet

func get_atmosphere() -> MeshInstance3D:
	_ensure_built()
	return _atmosphere

func get_key_light() -> DirectionalLight3D:
	_ensure_built()
	return _key_light

func get_fill_light() -> DirectionalLight3D:
	_ensure_built()
	return _fill_light

func get_planet_rotation_deg_per_sec() -> float:
	_ensure_built()
	return _planet_rotation_deg_per_sec

func _build_environment() -> void:
	var env_cfg: Dictionary = DryDockBuilderScript.config_dictionary(config, "environment", "dry_dock")
	var sky_cfg: Dictionary = DryDockBuilderScript.config_dictionary(env_cfg, "sky", "dry_dock.environment")
	var sky_path := "dry_dock.environment.sky"
	var environment := Environment.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = load(SKY_SHADER_PATH) as Shader
	sky_material.set_shader_parameter("deep_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(sky_cfg, "deep_color", sky_path), sky_path + ".deep_color"
	))
	sky_material.set_shader_parameter("horizon_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(sky_cfg, "horizon_color", sky_path), sky_path + ".horizon_color"
	))
	sky_material.set_shader_parameter("star_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(sky_cfg, "star_color", sky_path), sky_path + ".star_color"
	))
	sky_material.set_shader_parameter("star_bright_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(sky_cfg, "star_bright_color", sky_path), sky_path + ".star_bright_color"
	))
	sky_material.set_shader_parameter("star_scale", DryDockBuilderScript.config_float(sky_cfg, "star_scale", sky_path))
	sky_material.set_shader_parameter("star_density", DryDockBuilderScript.config_float(sky_cfg, "star_density", sky_path))
	sky_material.set_shader_parameter("star_bright_density", DryDockBuilderScript.config_float(sky_cfg, "star_bright_density", sky_path))
	sky_material.set_shader_parameter("star_brightness", DryDockBuilderScript.config_float(sky_cfg, "star_brightness", sky_path))
	sky_material.set_shader_parameter("twinkle_strength", DryDockBuilderScript.config_float(sky_cfg, "twinkle_strength", sky_path))
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME

	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.background_energy_multiplier = DryDockBuilderScript.config_float(env_cfg, "sky_energy", "dry_dock.environment")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = PaletteData.resolve_required(
		DryDockBuilderScript.config_string(env_cfg, "ambient_color", "dry_dock.environment"),
		"dry_dock.environment.ambient_color"
	)
	environment.ambient_light_energy = DryDockBuilderScript.config_float(env_cfg, "ambient_energy", "dry_dock.environment")
	environment.tonemap_mode = _tonemap_mode(
		DryDockBuilderScript.config_string(env_cfg, "tonemap_mode", "dry_dock.environment")
	)
	environment.tonemap_exposure = DryDockBuilderScript.config_float(env_cfg, "exposure", "dry_dock.environment")
	_world_environment = WorldEnvironment.new()
	_world_environment.name = "OrbitalWorldEnvironment"
	_world_environment.environment = environment
	add_child(_world_environment)

func _build_planet() -> void:
	var env_cfg: Dictionary = DryDockBuilderScript.config_dictionary(config, "environment", "dry_dock")
	var planet_cfg: Dictionary = DryDockBuilderScript.config_dictionary(env_cfg, "planet", "dry_dock.environment")
	var planet_path := "dry_dock.environment.planet"
	var center := DryDockBuilderScript.config_vector3(planet_cfg, "center", planet_path)
	var radius := DryDockBuilderScript.config_float(planet_cfg, "radius", planet_path)
	var sun_direction := DryDockBuilderScript.config_vector3(planet_cfg, "sun_direction", planet_path).normalized()
	if sun_direction.length_squared() <= 0.000001:
		sun_direction = Vector3(0.0, 1.0, 0.0)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 64
	sphere.rings = 32
	var planet_material := ShaderMaterial.new()
	planet_material.shader = load(PLANET_SHADER_PATH) as Shader
	planet_material.set_shader_parameter("surface_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(planet_cfg, "surface_color", planet_path), planet_path + ".surface_color"
	))
	planet_material.set_shader_parameter("highland_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(planet_cfg, "highland_color", planet_path), planet_path + ".highland_color"
	))
	planet_material.set_shader_parameter("cloud_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(planet_cfg, "cloud_color", planet_path), planet_path + ".cloud_color"
	))
	planet_material.set_shader_parameter("night_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(planet_cfg, "night_color", planet_path), planet_path + ".night_color"
	))
	planet_material.set_shader_parameter("atmosphere_color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(planet_cfg, "atmosphere_color", planet_path), planet_path + ".atmosphere_color"
	))
	planet_material.set_shader_parameter("sun_direction", sun_direction)
	planet_material.set_shader_parameter("surface_noise_scale", DryDockBuilderScript.config_float(planet_cfg, "surface_noise_scale", planet_path))
	planet_material.set_shader_parameter("mottling_scale", DryDockBuilderScript.config_float(planet_cfg, "mottling_scale", planet_path))
	planet_material.set_shader_parameter("cloud_scale", DryDockBuilderScript.config_float(planet_cfg, "cloud_scale", planet_path))
	planet_material.set_shader_parameter("cloud_strength", DryDockBuilderScript.config_float(planet_cfg, "cloud_strength", planet_path))
	planet_material.set_shader_parameter("terminator_softness", DryDockBuilderScript.config_float(planet_cfg, "terminator_softness", planet_path))
	_planet = MeshInstance3D.new()
	_planet.name = "OrbitalPlanet"
	_planet.mesh = sphere
	_planet.material_override = planet_material
	_planet.position = center
	_planet.scale = Vector3.ONE * radius
	_planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_planet)
	_planet_rotation_deg_per_sec = DryDockBuilderScript.config_float(planet_cfg, "rotation_deg_per_sec", planet_path)

	var atmosphere_cfg: Dictionary = DryDockBuilderScript.config_dictionary(env_cfg, "atmosphere", "dry_dock.environment")
	var atmosphere_path := "dry_dock.environment.atmosphere"
	var atmosphere_scale := DryDockBuilderScript.config_float(atmosphere_cfg, "scale", atmosphere_path)
	var atmosphere_material := ShaderMaterial.new()
	atmosphere_material.shader = load(ATMOSPHERE_SHADER_PATH) as Shader
	atmosphere_material.set_shader_parameter("color", PaletteData.resolve_required(
		DryDockBuilderScript.config_string(atmosphere_cfg, "color", atmosphere_path), atmosphere_path + ".color"
	))
	atmosphere_material.set_shader_parameter("energy", DryDockBuilderScript.config_float(atmosphere_cfg, "energy", atmosphere_path))
	atmosphere_material.set_shader_parameter("rim_power", DryDockBuilderScript.config_float(atmosphere_cfg, "rim_power", atmosphere_path))
	atmosphere_material.set_shader_parameter("sun_direction", sun_direction)
	_atmosphere = MeshInstance3D.new()
	_atmosphere.name = "OrbitalAtmosphere"
	_atmosphere.mesh = sphere
	_atmosphere.material_override = atmosphere_material
	_atmosphere.position = center
	_atmosphere.scale = Vector3.ONE * radius * atmosphere_scale
	_atmosphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_atmosphere)

func _build_lights() -> void:
	var lighting: Dictionary = DryDockBuilderScript.config_dictionary(config, "lighting", "dry_dock")
	var path := "dry_dock.lighting"
	_key_light = _make_directional_light(
		"OrbitalSunKey",
		DryDockBuilderScript.config_string(lighting, "key_color", path),
		DryDockBuilderScript.config_float(lighting, "key_energy", path),
		DryDockBuilderScript.config_array(lighting, "key_rotation_deg", path),
		DryDockBuilderScript.config_bool(lighting, "key_shadows", path)
	)
	_key_light.directional_shadow_max_distance = DryDockBuilderScript.config_float(
		lighting, "key_shadow_max_distance", path
	)
	add_child(_key_light)
	_fill_light = _make_directional_light(
		"OrbitalCoolFill",
		DryDockBuilderScript.config_string(lighting, "fill_color", path),
		DryDockBuilderScript.config_float(lighting, "fill_energy", path),
		DryDockBuilderScript.config_array(lighting, "fill_rotation_deg", path),
		false
	)
	add_child(_fill_light)

func _make_directional_light(
	node_name: String,
	color_token: String,
	energy: float,
	rotation_values: Array,
	shadows: bool
) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.name = node_name
	var euler := Vector3.ZERO
	if rotation_values.size() >= 3:
		euler = Vector3(float(rotation_values[0]), float(rotation_values[1]), float(rotation_values[2]))
	light.rotation_degrees = euler
	light.light_color = PaletteData.resolve_required(color_token, "dry_dock.lighting")
	light.light_energy = energy
	light.shadow_enabled = shadows
	light.shadow_bias = 0.05
	light.shadow_normal_bias = 1.5
	return light

func _tonemap_mode(mode_name: String) -> Environment.ToneMapper:
	match mode_name.to_lower():
		"linear":
			return Environment.TONE_MAPPER_LINEAR
		"reinhardt":
			return Environment.TONE_MAPPER_REINHARDT
		"aces":
			return Environment.TONE_MAPPER_ACES
		"agx":
			return Environment.TONE_MAPPER_AGX
		_:
			return Environment.TONE_MAPPER_FILMIC
