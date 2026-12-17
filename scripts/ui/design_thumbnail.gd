class_name DesignThumbnail
extends Control

var _container: SubViewportContainer
var _viewport: SubViewport
var _world_root: Node3D
var _visual_root: Node3D
var _camera: Camera3D
var _built: bool = false
var _last_design: ShipDesign = null
var _last_team_color: Variant = null

func _ready() -> void:
	clip_contents = true
	custom_minimum_size = Vector2(180, 92)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_viewport()

func _ensure_viewport() -> void:
	if _built:
		return
	_built = true
	_container = SubViewportContainer.new()
	_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.size = Vector2i(360, 180)
	_container.add_child(_viewport)
	_world_root = Node3D.new()
	_viewport.add_child(_world_root)
	var world_environment := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = PaletteData.color("scene.background")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = PaletteData.color("scene.ambient")
	environment.ambient_light_energy = 0.8
	world_environment.environment = environment
	_world_root.add_child(world_environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, -35.0, 0.0)
	light.light_color = PaletteData.color("scene.sun")
	light.light_energy = 1.5
	light.shadow_enabled = false
	_world_root.add_child(light)
	_camera = Camera3D.new()
	_camera.fov = 42.0
	_camera.near = 0.05
	_camera.far = 500.0
	_world_root.add_child(_camera)
	_visual_root = Node3D.new()
	_world_root.add_child(_visual_root)

func set_record(record: Dictionary) -> void:
	if record.is_empty():
		_last_design = null
		_clear_visuals()
		return
	var model := RosterStore.blueprint_record_to_model(record, Catalog.shipbuilding)
	set_design(model)

func set_design(design: ShipDesign, team_color = null) -> void:
	_ensure_viewport()
	_last_design = design
	_last_team_color = team_color
	_clear_visuals()
	if design == null:
		return
	var visuals_config: Dictionary = Catalog.shipbuilding
	var result := ShipVisualBuilder.build(_visual_root, {
		"design": design,
		"config": visuals_config,
		"combat_config": Catalog.get_combat_config(),
		"components": Catalog.components,
		"detail": ShipVisualBuilder.DETAIL_REDUCED,
		"show_nodes": false,
		"show_panels": true,
		"show_modules": true,
		"silhouette": true,
		"team_color": team_color,
		"name": "ThumbnailVisuals"
	})
	_fit_camera(result)
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		resized.connect(_on_resized, CONNECT_ONE_SHOT)
		call_deferred("_refresh_viewport")

func _clear_visuals() -> void:
	if _visual_root == null:
		return
	for child in _visual_root.get_children():
		_visual_root.remove_child(child)
		child.queue_free()

func _fit_camera(result: Dictionary) -> void:
	if _camera == null:
		return
	var bounds_min: Vector3 = result.get("bounds_min", Vector3(-2.0, -1.0, -3.0))
	var bounds_max: Vector3 = result.get("bounds_max", Vector3(2.0, 1.0, 3.0))
	if is_inf(bounds_min.x) or is_inf(bounds_max.x):
		bounds_min = Vector3(-2.0, -1.0, -3.0)
		bounds_max = Vector3(2.0, 1.0, 3.0)
	var center := (bounds_min + bounds_max) * 0.5
	var radius := maxf((bounds_max - bounds_min).length() * 0.5, 1.0)
	_camera.position = center + Vector3(radius * 1.35, radius * 0.72, radius * 1.75)
	var look_direction := center - _camera.position
	if look_direction.length_squared() > 0.000001:
		_camera.transform = Transform3D(Basis.looking_at(look_direction.normalized(), Vector3.UP), _camera.position)

func _on_resized() -> void:
	_ensure_viewport()
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _refresh_viewport() -> void:
	if _viewport == null:
		return
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func get_viewport_node() -> SubViewport:
	return _viewport
