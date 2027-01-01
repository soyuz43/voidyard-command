class_name HullTemplateGenerator
extends RefCounted

const TEMPLATES_PATH := "res://data/hull_templates.json"
const SCHEMA_VERSION := 2
const TEMPLATE_FIELDS := [
	"label",
	"shell_half_width",
	"shell_half_height",
	"station_positions",
	"cross_sections",
	"frames",
	"bulkheads",
	"decks",
	"outer_skin_bands",
	"engine_sites",
	"stock_loadout"
]
## Optional template fields: capital hulls opt into heavier structure, sealed
## pressure bulkheads, and placement steering without changing the existing
## hull templates.
const TEMPLATE_OPTIONAL_FIELDS := [
	"sealed_bulkheads",
	"outer_girder",
	"brace_girder",
	"outer_material",
	"brace_material",
	"preferred_x_overrides",
	"max_ring_edge_length",
	"pods",
	"routing_overrides",
	"loadout_x_overrides"
]
## Optional pod fields. A pod is a secondary sealed shell with its own
## stations, panels, bulkheads, and module loadout that rides beside the main
## hull on pylon edges. Pods are opt-in: a hull template without a `pods`
## array generates exactly the geometry it always did.
const POD_FIELDS := ["id", "side", "station_positions", "cross_sections", "half_width", "half_height"]
const POD_OPTIONAL_FIELDS := [
	"z_center",
	"gap",
	"frames",
	"bulkheads",
	"decks",
	"max_ring_edge_length",
	"outer_skin_bands",
	"outer_girder",
	"brace_girder",
	"outer_material",
	"brace_material",
	"sealed_bulkheads",
	"pylons",
	"loadout",
	"preferred_x_overrides",
	"loadout_x_overrides",
	"seams"
]
const CROSS_SECTION_FIELDS := ["width_scale", "height_scale"]
## Pod fields that are defaulted when absent. A field that is present but
## malformed is an error (see _validate_pod_schema), so a default only ever
## stands in for something the template does not declare - a malformed pod must
## fail loudly instead of silently generating a different pod.
const POD_DEFAULTS := {
	"z_center": "side * (main half width + gap + pod half width) unless z_center is given",
	"gap": 0.0,
	"frames": [],
	"bulkheads": [],
	"decks": [],
	"max_ring_edge_length": "the hull template's max_ring_edge_length",
	"outer_skin_bands": "the hull template's outer_skin_bands",
	"outer_girder": "the hull template's outer_girder",
	"brace_girder": "the hull template's brace_girder",
	"outer_material": "the hull template's outer_material",
	"brace_material": "the hull template's brace_material",
	"sealed_bulkheads": true,
	"pylons": "the first, middle, and last pod station",
	"loadout": [],
	"preferred_x_overrides": {},
	"loadout_x_overrides": {},
	"seams": {}
}
## validate_shell reserves this id for the main hull shell group.
const RESERVED_SHELL_GROUP_ID := "hull"
## Recorded pod seams: the future strike-craft geometry, kept as data only.
## Bay doors sit on pod ends and stay sealed; launch tubes sit on a pod flank
## and face perpendicular to the pod axis. No module, panel, or behaviour is
## created from them.
const SEAM_FIELDS := ["bay_doors", "launch_tubes", "note"]
const SEAM_BAY_DOOR_FIELDS := ["station", "state", "traffic"]
const SEAM_LAUNCH_TUBE_FIELDS := ["station", "flank", "facing", "craft_class"]
const SEAM_BAY_DOOR_STATES := ["sealed"]
const SEAM_BAY_DOOR_TRAFFIC := ["parallel_to_pod_axis"]
const SEAM_LAUNCH_TUBE_FLANKS := ["outer", "inner"]
const SEAM_LAUNCH_TUBE_FACING := ["perpendicular"]
const DECK_FIELDS := ["x", "height_fraction", "width_fraction"]
const OUTER_SKIN_FIELDS := ["material", "thickness"]
const SURFACE_FACES := {
	"top": "+y",
	"bottom": "-y",
	"port": "-z",
	"starboard": "+z",
	"bow": "+x",
	"stern": "-x"
}
const PartCatalogScript = preload("res://scripts/shipbuilding/part_catalog.gd")
const ModuleMountSystemScript = preload("res://scripts/shipbuilding/module_mount_system.gd")
const ResourceNetworkScript = preload("res://scripts/shipbuilding/resource_network.gd")
const SkeletonGraphScript = preload("res://scripts/shipbuilding/skeleton_graph.gd")
const ShipDesignScript = preload("res://scripts/shipbuilding/ship_design.gd")
const BlueprintSerializerScript = preload("res://scripts/shipbuilding/blueprint_serializer.gd")
const MaterialLibraryScript = preload("res://scripts/shipbuilding/material_library.gd")

const EPSILON := 0.000001
const SHELL_MARGIN := 0.07
const MIN_OVERLAP_MARGIN := 0.01

static var _templates_cache: Dictionary = {}
static var last_error := ""

static func load_templates(config: Dictionary = {}) -> Dictionary:
	var data := MaterialLibraryScript.load_config(config)
	if data.has("hull_templates") and data.get("hull_templates") is Dictionary:
		var inline: Dictionary = data.get("hull_templates", {})
		if inline.get("templates") is Dictionary:
			return (inline.get("templates") as Dictionary).duplicate(true)
		return inline.duplicate(true)
	if not _templates_cache.is_empty():
		return _templates_cache
	if not FileAccess.file_exists(TEMPLATES_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATES_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var parsed_schema := int((parsed as Dictionary).get("schema_version", 0))
	if parsed_schema != SCHEMA_VERSION:
		last_error = "Unsupported hull template schema version %d; expected %d." % [parsed_schema, SCHEMA_VERSION]
		return {}
	var raw_templates = (parsed as Dictionary).get("templates", {})
	if raw_templates is Dictionary:
		_templates_cache = (raw_templates as Dictionary).duplicate(true)
	return _templates_cache

static func get_template(hull_id: String, config: Dictionary = {}) -> Dictionary:
	var templates := load_templates(config)
	var raw = templates.get(hull_id, {})
	return raw if raw is Dictionary else {}

static func validate_template_schema(template: Dictionary, data: Dictionary = {}) -> Array[String]:
	var errors: Array[String] = []
	var config_data := data if not data.is_empty() else MaterialLibraryScript.load_config()
	if template.is_empty():
		errors.append("Template is empty.")
		return errors
	for raw_key in template.keys():
		var key := str(raw_key)
		if not TEMPLATE_FIELDS.has(key) and not TEMPLATE_OPTIONAL_FIELDS.has(key):
			errors.append("Unknown template field '%s'." % key)
	for field in TEMPLATE_FIELDS:
		if not template.has(field):
			errors.append("Missing required template field '%s'." % field)
	if not (template.get("label", "") is String) or str(template.get("label", "")).is_empty():
		errors.append("label must be a non-empty string.")
	var raw_stations = template.get("station_positions", [])
	var station_count := 0
	if not (raw_stations is Array):
		errors.append("station_positions must be an array.")
	else:
		station_count = (raw_stations as Array).size()
		if station_count < 3:
			errors.append("station_positions must define at least three cross sections.")
		var previous_x := -INF
		for raw_x in raw_stations:
			if not (raw_x is float or raw_x is int):
				errors.append("station_positions entries must be numeric.")
				continue
			var x := float(raw_x)
			if x <= previous_x:
				errors.append("station_positions must be strictly increasing.")
			previous_x = x
	var raw_sections = template.get("cross_sections", [])
	if not (raw_sections is Array):
		errors.append("cross_sections must be an array.")
	else:
		if station_count > 0 and (raw_sections as Array).size() != station_count:
			errors.append("cross_sections must contain one entry per station.")
		for raw_section in raw_sections:
			if not (raw_section is Dictionary):
				errors.append("cross_sections entries must be objects.")
				continue
			var section: Dictionary = raw_section
			for raw_key in section.keys():
				if not CROSS_SECTION_FIELDS.has(str(raw_key)):
					errors.append("Unknown cross_sections field '%s'." % str(raw_key))
			for field in CROSS_SECTION_FIELDS:
				if not section.has(field) or not (section.get(field) is float or section.get(field) is int):
					errors.append("cross_sections.%s must be numeric." % field)
				elif float(section.get(field, 0.0)) <= 0.0:
					errors.append("cross_sections.%s must be positive." % field)
	for field in ["shell_half_width", "shell_half_height"]:
		var value = template.get(field, null)
		if not (value is float or value is int) or float(value) <= 0.0:
			errors.append("%s must be a positive number." % field)
	for field in ["frames", "bulkheads"]:
		var raw_indices = template.get(field, [])
		if not (raw_indices is Array):
			errors.append("%s must be an array." % field)
			continue
		for raw_index in raw_indices:
			if not (raw_index is float or raw_index is int):
				errors.append("%s entries must be station indices." % field)
				continue
			if absf(float(raw_index) - roundf(float(raw_index))) > 0.0001:
				errors.append("%s entries must be whole station indices." % field)
				continue
			var index := int(raw_index)
			if index < 0 or (station_count > 0 and index >= station_count):
				errors.append("%s index %d is outside the station range." % [field, index])
	var raw_decks = template.get("decks", [])
	if not (raw_decks is Array):
		errors.append("decks must be an array.")
	else:
		for raw_deck in raw_decks:
			if not (raw_deck is Dictionary):
				errors.append("decks entries must be objects.")
				continue
			var deck: Dictionary = raw_deck
			for raw_key in deck.keys():
				if not DECK_FIELDS.has(str(raw_key)):
					errors.append("Unknown deck field '%s'." % str(raw_key))
			if not deck.has("x") or not (deck.get("x") is float or deck.get("x") is int):
				errors.append("decks.x must be numeric.")
			for field in ["height_fraction", "width_fraction"]:
				if not deck.has(field) or not (deck.get(field) is float or deck.get(field) is int):
					errors.append("decks.%s must be numeric." % field)
			if deck.has("height_fraction") and absf(float(deck.get("height_fraction", 0.0))) > 1.0:
				errors.append("decks.height_fraction must be within [-1, 1].")
			if deck.has("width_fraction"):
				var width_fraction := float(deck.get("width_fraction", 0.0))
				if width_fraction <= 0.0 or width_fraction > 1.0:
					errors.append("decks.width_fraction must be within (0, 1].")
	var raw_outer_skin = template.get("outer_skin_bands", {})
	if not (raw_outer_skin is Dictionary):
		errors.append("outer_skin_bands must be an object.")
	else:
		var outer_skin: Dictionary = raw_outer_skin
		for raw_key in outer_skin.keys():
			if not OUTER_SKIN_FIELDS.has(str(raw_key)):
				errors.append("Unknown outer_skin_bands field '%s'." % str(raw_key))
		for field in OUTER_SKIN_FIELDS:
			if not outer_skin.has(field):
				errors.append("Missing outer_skin_bands.%s." % field)
		var material := str(outer_skin.get("material", ""))
		if material.is_empty() or MaterialLibraryScript.get_material(material, config_data).is_empty():
			errors.append("outer_skin_bands.material must name a known material.")
		var thickness = outer_skin.get("thickness", null)
		if not (thickness is float or thickness is int) or float(thickness) <= 0.0:
			errors.append("outer_skin_bands.thickness must be positive.")
	var raw_engine_sites = template.get("engine_sites", [])
	if not (raw_engine_sites is Array):
		errors.append("engine_sites must be an array.")
	else:
		var seen_sites: Dictionary = {}
		for raw_site in raw_engine_sites:
			if not (raw_site is String):
				errors.append("engine_sites entries must be strings.")
				continue
			var site_id := str(raw_site)
			if site_id.is_empty() or seen_sites.has(site_id):
				errors.append("engine_sites entries must be unique non-empty strings.")
			seen_sites[site_id] = true
	var raw_loadout = template.get("stock_loadout", [])
	if not (raw_loadout is Array):
		errors.append("stock_loadout must be an array.")
	else:
		for raw_component in raw_loadout:
			if not (raw_component is String) or str(raw_component).is_empty():
				errors.append("stock_loadout entries must be component IDs.")
	# Optional structural member overrides (capital hulls need heavier frames).
	if template.has("sealed_bulkheads") and not (template.get("sealed_bulkheads") is bool):
		errors.append("sealed_bulkheads must be a boolean.")
	if template.has("preferred_x_overrides"):
		var raw_overrides = template.get("preferred_x_overrides")
		if not (raw_overrides is Dictionary):
			errors.append("preferred_x_overrides must be an object.")
		else:
			for raw_key in (raw_overrides as Dictionary).keys():
				if str(raw_key).is_empty():
					errors.append("preferred_x_overrides keys must be component ids or categories.")
					continue
				var raw_value = (raw_overrides as Dictionary)[raw_key]
				if not (raw_value is float or raw_value is int):
					errors.append("preferred_x_overrides.%s must be numeric." % str(raw_key))
	for field in ["outer_girder", "brace_girder"]:
		if not template.has(field):
			continue
		var girder_name := str(template.get(field, ""))
		if girder_name.is_empty() or MaterialLibraryScript.get_girder_type(girder_name, config_data).is_empty():
			errors.append("%s must name a known girder type." % field)
	for field in ["outer_material", "brace_material"]:
		if not template.has(field):
			continue
		var material_name := str(template.get(field, ""))
		if material_name.is_empty() or MaterialLibraryScript.get_material(material_name, config_data).is_empty():
			errors.append("%s must name a known material." % field)
	if template.has("max_ring_edge_length"):
		var ring_limit = template.get("max_ring_edge_length")
		if not (ring_limit is float or ring_limit is int) or float(ring_limit) <= 0.0:
			errors.append("max_ring_edge_length must be a positive number.")
	if template.has("loadout_x_overrides"):
		var stock_size := 0
		if template.get("stock_loadout", []) is Array:
			stock_size = (template.get("stock_loadout", []) as Array).size()
		_validate_index_overrides(template.get("loadout_x_overrides"), "loadout_x_overrides", stock_size, errors)
	if template.has("routing_overrides"):
		var raw_routing_overrides = template.get("routing_overrides")
		if not (raw_routing_overrides is Dictionary):
			errors.append("routing_overrides must be an object.")
		else:
			for raw_key in (raw_routing_overrides as Dictionary).keys():
				if not data.get("routing", {}).has(str(raw_key)):
					errors.append("routing_overrides.%s is not a known routing setting." % str(raw_key))
	if template.has("pods"):
		var raw_pods = template.get("pods")
		if not (raw_pods is Array):
			errors.append("pods must be an array.")
		else:
			var seen_pod_ids: Dictionary = {}
			for raw_pod in (raw_pods as Array):
				for raw_error in _validate_pod_schema(raw_pod, config_data):
					errors.append(str(raw_error))
				if raw_pod is Dictionary:
					var raw_pod_id := str((raw_pod as Dictionary).get("id", ""))
					if seen_pod_ids.has(raw_pod_id):
						errors.append("pod ids must be unique.")
					seen_pod_ids[raw_pod_id] = true
	return errors

static func _validate_pod_schema(raw_pod, config_data: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	if not (raw_pod is Dictionary):
		return ["pods entries must be objects."]
	var pod: Dictionary = raw_pod
	var pod_id := str(pod.get("id", ""))
	for raw_key in pod.keys():
		var key := str(raw_key)
		if not POD_FIELDS.has(key) and not POD_OPTIONAL_FIELDS.has(key):
			errors.append("Unknown pod field '%s'." % key)
	for field in POD_FIELDS:
		if not pod.has(field):
			errors.append("Pod '%s' is missing required field '%s'." % [pod_id, field])
	if pod_id.is_empty():
		errors.append("Pod id must be a non-empty string.")
	if pod.has("side"):
		var raw_side = pod.get("side")
		if not (raw_side is float or raw_side is int) or (int(raw_side) != -1 and int(raw_side) != 1):
			errors.append("Pod '%s' side must be -1 (port) or 1 (starboard)." % pod_id)
	for field in ["half_width", "half_height"]:
		var value = pod.get(field, null)
		if not (value is float or value is int) or float(value) <= 0.0:
			errors.append("Pod '%s' %s must be a positive number." % [pod_id, field])
	var raw_stations = pod.get("station_positions", [])
	var station_count := 0
	if not (raw_stations is Array):
		errors.append("Pod '%s' station_positions must be an array." % pod_id)
	else:
		station_count = (raw_stations as Array).size()
		if station_count < 3:
			errors.append("Pod '%s' station_positions must define at least three cross sections." % pod_id)
		var previous_x := -INF
		for raw_x in raw_stations:
			if not (raw_x is float or raw_x is int):
				errors.append("Pod '%s' station_positions entries must be numeric." % pod_id)
				continue
			var x := float(raw_x)
			if x <= previous_x:
				errors.append("Pod '%s' station_positions must be strictly increasing." % pod_id)
			previous_x = x
	var raw_sections = pod.get("cross_sections", [])
	if not (raw_sections is Array):
		errors.append("Pod '%s' cross_sections must be an array." % pod_id)
	else:
		if station_count > 0 and (raw_sections as Array).size() != station_count:
			errors.append("Pod '%s' cross_sections must contain one entry per station." % pod_id)
		for raw_section in raw_sections:
			if not (raw_section is Dictionary):
				errors.append("Pod '%s' cross_sections entries must be objects." % pod_id)
				continue
			var section: Dictionary = raw_section
			for raw_key in section.keys():
				if not CROSS_SECTION_FIELDS.has(str(raw_key)):
					errors.append("Pod '%s' has an unknown cross_sections field '%s'." % [pod_id, str(raw_key)])
			for field in CROSS_SECTION_FIELDS:
				if not section.has(field) or not (section.get(field) is float or section.get(field) is int):
					errors.append("Pod '%s' cross_sections.%s must be numeric." % [pod_id, field])
	for field in ["frames", "bulkheads"]:
		if not pod.has(field):
			continue
		var raw_indices = pod.get(field, [])
		if not (raw_indices is Array):
			errors.append("Pod '%s' %s must be an array." % [pod_id, field])
			continue
		for raw_index in raw_indices:
			if not (raw_index is float or raw_index is int) or absf(float(raw_index) - roundf(float(raw_index))) > 0.0001:
				errors.append("Pod '%s' %s entries must be whole station indices." % [pod_id, field])
				continue
			var station_index := int(raw_index)
			if station_index < 0 or (station_count > 0 and station_index >= station_count):
				errors.append("Pod '%s' %s index %d is outside the station range." % [pod_id, field, station_index])
	var pod_loadout_size := 0
	if pod.has("loadout"):
		var raw_pod_loadout = pod.get("loadout")
		if not (raw_pod_loadout is Array):
			errors.append("Pod '%s' loadout must be an array of component ids." % pod_id)
		else:
			pod_loadout_size = (raw_pod_loadout as Array).size()
			for raw_component in raw_pod_loadout:
				if not (raw_component is String) or str(raw_component).is_empty():
					errors.append("Pod '%s' loadout entries must be non-empty component ids." % pod_id)
	if pod.has("pylons"):
		var raw_pylons = pod.get("pylons")
		if not (raw_pylons is Array):
			errors.append("Pod '%s' pylons must be an array of pod station indices." % pod_id)
		else:
			if (raw_pylons as Array).is_empty():
				errors.append("Pod '%s' pylons must list at least one station index; omit the field for the default pylon stations." % pod_id)
			for raw_pylon_index in raw_pylons:
				_validated_index(raw_pylon_index, "Pod '%s' pylons" % pod_id, station_count, errors)
	if pod.has("sealed_bulkheads") and not (pod.get("sealed_bulkheads") is bool):
		errors.append("Pod '%s' sealed_bulkheads must be a boolean." % pod_id)
	for field in ["outer_girder", "brace_girder"]:
		if not pod.has(field):
			continue
		if MaterialLibraryScript.get_girder_type(str(pod.get(field, "")), config_data).is_empty():
			errors.append("Pod '%s' %s must name a known girder type." % [pod_id, field])
	for field in ["outer_material", "brace_material"]:
		if not pod.has(field):
			continue
		if MaterialLibraryScript.get_material(str(pod.get(field, "")), config_data).is_empty():
			errors.append("Pod '%s' %s must name a known material." % [pod_id, field])
	if pod.has("outer_skin_bands"):
		var raw_bands = pod.get("outer_skin_bands")
		if not (raw_bands is Dictionary):
			errors.append("Pod '%s' outer_skin_bands must be an object." % pod_id)
		else:
			var bands: Dictionary = raw_bands
			var material := str(bands.get("material", ""))
			if material.is_empty() or MaterialLibraryScript.get_material(material, config_data).is_empty():
				errors.append("Pod '%s' outer_skin_bands.material must name a known material." % pod_id)
			var thickness = bands.get("thickness", null)
			if not (thickness is float or thickness is int) or float(thickness) <= 0.0:
				errors.append("Pod '%s' outer_skin_bands.thickness must be positive." % pod_id)
	if pod_id == RESERVED_SHELL_GROUP_ID:
		errors.append("Pod id '%s' is reserved for the main hull shell." % RESERVED_SHELL_GROUP_ID)
	for field in ["gap", "z_center", "max_ring_edge_length"]:
		if not pod.has(field):
			continue
		var numeric = pod.get(field)
		if not (numeric is float or numeric is int):
			errors.append("Pod '%s' %s must be numeric." % [pod_id, field])
			continue
		if field == "gap" and float(numeric) < 0.0:
			errors.append("Pod '%s' gap must not be negative." % pod_id)
		if field == "max_ring_edge_length" and float(numeric) <= 0.0:
			errors.append("Pod '%s' max_ring_edge_length must be a positive number." % pod_id)
	if pod.has("decks"):
		var raw_pod_decks = pod.get("decks")
		if not (raw_pod_decks is Array):
			errors.append("Pod '%s' decks must be an array." % pod_id)
		else:
			for raw_pod_deck in raw_pod_decks:
				if not (raw_pod_deck is Dictionary):
					errors.append("Pod '%s' decks entries must be objects." % pod_id)
					continue
				var pod_deck: Dictionary = raw_pod_deck
				for raw_key in pod_deck.keys():
					if not DECK_FIELDS.has(str(raw_key)):
						errors.append("Pod '%s' has an unknown deck field '%s'." % [pod_id, str(raw_key)])
				if not pod_deck.has("x") or not (pod_deck.get("x") is float or pod_deck.get("x") is int):
					errors.append("Pod '%s' decks.x must be numeric." % pod_id)
				for field in ["height_fraction", "width_fraction"]:
					if not pod_deck.has(field) or not (pod_deck.get(field) is float or pod_deck.get(field) is int):
						errors.append("Pod '%s' decks.%s must be numeric." % [pod_id, field])
				if pod_deck.has("height_fraction") and absf(float(pod_deck.get("height_fraction", 0.0))) > 1.0:
					errors.append("Pod '%s' decks.height_fraction must be within [-1, 1]." % pod_id)
				if pod_deck.has("width_fraction"):
					var pod_width_fraction := float(pod_deck.get("width_fraction", 0.0))
					if pod_width_fraction <= 0.0 or pod_width_fraction > 1.0:
						errors.append("Pod '%s' decks.width_fraction must be within (0, 1]." % pod_id)
	if pod.has("preferred_x_overrides"):
		var raw_pod_overrides = pod.get("preferred_x_overrides")
		if not (raw_pod_overrides is Dictionary):
			errors.append("Pod '%s' preferred_x_overrides must be an object." % pod_id)
		else:
			for raw_key in (raw_pod_overrides as Dictionary).keys():
				var raw_value = (raw_pod_overrides as Dictionary)[raw_key]
				if not (raw_value is float or raw_value is int):
					errors.append("Pod '%s' preferred_x_overrides.%s must be numeric." % [pod_id, str(raw_key)])
	if pod.has("loadout_x_overrides"):
		_validate_index_overrides(pod.get("loadout_x_overrides"), "Pod '%s' loadout_x_overrides" % pod_id, pod_loadout_size, errors)
	if pod.has("seams"):
		_validate_pod_seams(pod.get("seams"), pod_id, station_count, errors)
	return errors

## Whole station index inside 0..count-1, or -1 after appending an error.
static func _validated_index(raw_value, label: String, count: int, errors: Array[String]) -> int:
	if not (raw_value is float or raw_value is int) or absf(float(raw_value) - roundf(float(raw_value))) > 0.0001:
		errors.append("%s entries must be whole station indices." % label)
		return -1
	var index := int(raw_value)
	if index < 0 or (count > 0 and index >= count):
		errors.append("%s index %d is outside the station range." % [label, index])
		return -1
	return index

## Per-loadout-entry station overrides: keys are whole loadout indices inside
## the loadout they steer, values are numbers. A key that addresses nothing is a
## template bug, not a no-op, so it fails here instead of misplacing modules.
static func _validate_index_overrides(raw_overrides, label: String, loadout_size: int, errors: Array[String]) -> void:
	if not (raw_overrides is Dictionary):
		errors.append("%s must be an object keyed by loadout index." % label)
		return
	for raw_key in (raw_overrides as Dictionary).keys():
		var key_text := str(raw_key)
		if not key_text.is_valid_int():
			errors.append("%s key '%s' must be a whole loadout index." % [label, key_text])
			continue
		var index := int(key_text)
		if index < 0 or (loadout_size > 0 and index >= loadout_size):
			errors.append("%s key %d is outside the 0..%d loadout range." % [label, index, maxi(loadout_size - 1, 0)])
		var raw_value = (raw_overrides as Dictionary)[raw_key]
		if not (raw_value is float or raw_value is int):
			errors.append("%s.%s must be numeric." % [label, key_text])

## Recorded pod seams (future strike-craft geometry). Only the shapes the future
## milestone can build from are accepted: bay doors on pod end stations that stay
## sealed, and launch-tube positions on a pod flank facing perpendicular to the
## pod axis.
static func _validate_pod_seams(raw_seams, pod_id: String, station_count: int, errors: Array[String]) -> void:
	if not (raw_seams is Dictionary):
		errors.append("Pod '%s' seams must be an object." % pod_id)
		return
	var seams: Dictionary = raw_seams
	for raw_key in seams.keys():
		if not SEAM_FIELDS.has(str(raw_key)):
			errors.append("Pod '%s' has an unknown seams field '%s'." % [pod_id, str(raw_key)])
	if seams.has("note") and not (seams.get("note") is String):
		errors.append("Pod '%s' seams.note must be a string." % pod_id)
	if seams.has("bay_doors"):
		var raw_doors = seams.get("bay_doors")
		if not (raw_doors is Array):
			errors.append("Pod '%s' seams.bay_doors must be an array." % pod_id)
		else:
			for raw_door in raw_doors:
				if not (raw_door is Dictionary):
					errors.append("Pod '%s' seams.bay_doors entries must be objects." % pod_id)
					continue
				var door: Dictionary = raw_door
				for raw_key in door.keys():
					if not SEAM_BAY_DOOR_FIELDS.has(str(raw_key)):
						errors.append("Pod '%s' has an unknown bay door field '%s'." % [pod_id, str(raw_key)])
				if not door.has("station"):
					errors.append("Pod '%s' bay doors must record a station index." % pod_id)
					continue
				var door_index := _validated_index(door.get("station"), "Pod '%s' bay door" % pod_id, station_count, errors)
				if door_index >= 0 and station_count > 0 and door_index != 0 and door_index != station_count - 1:
					errors.append("Pod '%s' bay door station %d must sit on a pod end station (0 or %d)." % [pod_id, door_index, station_count - 1])
				if door.has("state") and not SEAM_BAY_DOOR_STATES.has(str(door.get("state"))):
					errors.append("Pod '%s' bay door state must be 'sealed'; doors that cannot open yet are recorded, not modelled." % pod_id)
				if door.has("traffic") and not SEAM_BAY_DOOR_TRAFFIC.has(str(door.get("traffic"))):
					errors.append("Pod '%s' bay door traffic must be 'parallel_to_pod_axis'." % pod_id)
	if seams.has("launch_tubes"):
		var raw_tubes = seams.get("launch_tubes")
		if not (raw_tubes is Array):
			errors.append("Pod '%s' seams.launch_tubes must be an array." % pod_id)
		else:
			for raw_tube in raw_tubes:
				if not (raw_tube is Dictionary):
					errors.append("Pod '%s' seams.launch_tubes entries must be objects." % pod_id)
					continue
				var tube: Dictionary = raw_tube
				for raw_key in tube.keys():
					if not SEAM_LAUNCH_TUBE_FIELDS.has(str(raw_key)):
						errors.append("Pod '%s' has an unknown launch tube field '%s'." % [pod_id, str(raw_key)])
				for field in ["station", "flank", "facing"]:
					if not tube.has(field):
						errors.append("Pod '%s' launch tubes must record '%s'." % [pod_id, field])
				if tube.has("station"):
					_validated_index(tube.get("station"), "Pod '%s' launch tube" % pod_id, station_count, errors)
				if tube.has("flank") and not SEAM_LAUNCH_TUBE_FLANKS.has(str(tube.get("flank"))):
					errors.append("Pod '%s' launch tube flank must be 'outer' or 'inner'." % pod_id)
				if tube.has("facing") and not SEAM_LAUNCH_TUBE_FACING.has(str(tube.get("facing"))):
					errors.append("Pod '%s' launch tube facing must be 'perpendicular'." % pod_id)
				if tube.has("craft_class") and (not (tube.get("craft_class") is String) or str(tube.get("craft_class")).is_empty()):
					errors.append("Pod '%s' launch tube craft_class must be a non-empty string." % pod_id)

static func generate_design(hull_id: String, components: Dictionary = {}, options: Dictionary = {}) -> ShipDesign:
	var blueprint := generate_blueprint(hull_id, components, options)
	if blueprint.is_empty():
		return null
	var data := MaterialLibraryScript.load_config(options.get("config", {}))
	var design := ShipDesignScript.from_dict(blueprint, data)
	if options.has("design_id"):
		design.design_id = str(options.get("design_id", ""))
	if options.has("name"):
		design.name = str(options.get("name", design.name))
	return design

static func generate_blueprint(hull_id: String, components: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	last_error = ""
	var data := MaterialLibraryScript.load_config(options.get("config", {}))
	var template := get_template(hull_id, data)
	if template.is_empty():
		if last_error.is_empty():
			last_error = "No volumetric hull template is defined for '%s'." % hull_id
		return {}
	# Optional per-hull routing limits. A capital hull is far longer than the
	# default auto-route reach, so its template may widen the reach and the
	# channel search radius for generation only; every other hull keeps the
	# global routing settings and therefore its exact generated graph.
	if template.get("routing_overrides", {}) is Dictionary and not (template.get("routing_overrides", {}) as Dictionary).is_empty():
		data = data.duplicate(true)
		var routing: Dictionary = data.get("routing", {}) if data.get("routing", {}) is Dictionary else {}
		var overrides: Dictionary = template.get("routing_overrides", {})
		for raw_key in overrides.keys():
			routing[str(raw_key)] = overrides[raw_key]
		data["routing"] = routing
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var graph := SkeletonGraphScript.new(data)
	graph.hull_class = hull_id
	graph.grid_unit = MaterialLibraryScript.get_grid_unit(data)
	graph.volumetric = true
	graph.hull_template = str(options.get("template_id", hull_id))
	var context := _build_structure(graph, template, data)
	if not last_error.is_empty():
		return {}
	# Loadout contract. There is exactly one rule, no flags:
	#   * `loadout` present  -> it is the complete module spec. [] means zero
	#     modules, pods included; a non-empty list means exactly those modules.
	#   * `loadout` absent   -> the hull template default, i.e. the base
	#     stock loadout plus the pod fittings, resolved through one channel.
	# A class skeleton asks for [] and is therefore bare for every hull, pods
	# included; a stock ship asks for nothing and is fully fitted.
	var loadout_groups: Array[Dictionary] = []
	if options.has("loadout"):
		var raw_loadout = options.get("loadout", [])
		if not (raw_loadout is Array):
			last_error = "The 'loadout' option must be an array of component ids."
			return {}
		if not (raw_loadout as Array).is_empty():
			loadout_groups.append({
				"template": template,
				"context": context,
				"loadout": (raw_loadout as Array).duplicate(true),
				"pod_scope": false
			})
	else:
		var raw_stock = template.get("stock_loadout", [])
		if raw_stock is Array and not (raw_stock as Array).is_empty():
			loadout_groups.append({
				"template": template,
				"context": context,
				"loadout": (raw_stock as Array).duplicate(true),
				"pod_scope": false
			})
		for raw_pod in context.get("pods", []):
			if not (raw_pod is Dictionary):
				continue
			var pod_context: Dictionary = raw_pod
			var pod_template: Dictionary = pod_context.get("template", {}) if pod_context.get("template", {}) is Dictionary else {}
			var raw_pod_loadout = pod_template.get("loadout", [])
			if not (raw_pod_loadout is Array) or (raw_pod_loadout as Array).is_empty():
				continue
			loadout_groups.append({
				"template": pod_template,
				"context": pod_context,
				"loadout": (raw_pod_loadout as Array).duplicate(true),
				"pod_scope": true
			})
	_mount_loadout(graph, loadout_groups, component_map, data)
	if not last_error.is_empty():
		return {}
	ResourceNetworkScript.auto_route_missing(graph, component_map, data)
	graph.sort_graph()
	var result := BlueprintSerializerScript.to_dict(graph, data)
	var geometry_validation := validate_blueprint_geometry(result, template, component_map, data)
	if not bool(geometry_validation.get("valid", false)):
		last_error = "Generated hull geometry failed validation: %s" % " ".join(geometry_validation.get("errors", []))
		return {}
	if options.has("design_id"):
		result["design_id"] = str(options.get("design_id", ""))
	if options.has("name"):
		result["name"] = str(options.get("name", ""))
	elif not str(template.get("label", "")).is_empty():
		result["name"] = str(template.get("label", ""))
	return result

static func _build_structure(graph, template: Dictionary, data: Dictionary) -> Dictionary:
	var schema_errors := validate_template_schema(template, data)
	if not schema_errors.is_empty():
		last_error = "Hull template schema is invalid: %s" % " ".join(schema_errors)
		return {}
	var precision := int(data.get("serialization_precision", 4))
	var station_metrics := _template_station_metrics(template, precision)
	var station_xs: Array = station_metrics.get("xs", [])
	var station_ws: Array = station_metrics.get("ws", [])
	var station_hs: Array = station_metrics.get("hs", [])
	var core_id := MaterialLibraryScript.get_core_node_id(data)
	var min_edge := float(data.get("limits", {}).get("min_edge_length", 0.0))
	var max_edge := float(data.get("limits", {}).get("max_edge_length", INF))
	var shell_material := str(template.get("outer_skin_bands", {}).get("material", "steel"))
	var panel_thickness := maxf(float(template.get("outer_skin_bands", {}).get("thickness", 0.05)), 0.02)
	var frame_indices := _index_set(template.get("frames", []))
	var bulkhead_indices := _index_set(template.get("bulkheads", []))
	var edge_counter := {"value": 0}
	var panel_counter := {"value": 0}
	var core_node: Dictionary = graph.add_node_exact(Vector3.ZERO, core_id)
	if core_node.is_empty():
		last_error = "Could not create the core node."
		return {}
	var max_ring_edge := float(template.get("max_ring_edge_length", 0.0))
	var main := _build_shell_frame(
		graph,
		"frame_%02d",
		"deck_%02d",
		station_xs,
		station_ws,
		station_hs,
		0.0,
		frame_indices,
		bulkhead_indices,
		template.get("decks", []) if template.get("decks", []) is Array else [],
		shell_material,
		panel_thickness,
		str(template.get("outer_material", "steel")),
		str(template.get("brace_material", "aluminum")),
		str(template.get("outer_girder", "i_beam")),
		str(template.get("brace_girder", "cross_brace")),
		max_ring_edge,
		bool(template.get("sealed_bulkheads", false)),
		core_id,
		edge_counter,
		panel_counter,
		min_edge,
		max_edge,
		precision,
		data
	)
	if main.is_empty():
		return {}
	var pods: Array[Dictionary] = []
	var shell_groups: Array[Dictionary] = [{
		"id": "hull",
		"station_xs": station_xs,
		"station_ws": station_ws,
		"station_hs": station_hs,
		"z_center": 0.0,
		"max_ring_edge_length": max_ring_edge,
	}]
	var raw_pods = template.get("pods", [])
	if raw_pods is Array:
		var main_max_w := 0.0
		for raw_w in station_ws:
			main_max_w = maxf(main_max_w, float(raw_w))
		for raw_pod in raw_pods:
			if not (raw_pod is Dictionary):
				continue
			var pod: Dictionary = raw_pod
			var pod_id := str(pod.get("id", ""))
			var side := int(pod.get("side", 1))
			var pod_metrics := _pod_station_metrics(pod, precision)
			var pod_xs: Array = pod_metrics.get("xs", [])
			var pod_ws: Array = pod_metrics.get("ws", [])
			var pod_hs: Array = pod_metrics.get("hs", [])
			var pod_half_width := maxf(float(pod.get("half_width", 0.0)), 0.0)
			var pod_max_w := 0.0
			for raw_pod_w in pod_ws:
				pod_max_w = maxf(pod_max_w, float(raw_pod_w))
			var z_center := 0.0
			if pod.has("z_center"):
				z_center = float(pod.get("z_center", 0.0))
			else:
				z_center = float(side) * (main_max_w + maxf(float(pod.get("gap", 0.0)), 0.0) + pod_max_w)
			var pod_bands: Dictionary = pod.get("outer_skin_bands", {}) if pod.get("outer_skin_bands", {}) is Dictionary else {}
			var pod_shell_material := str(pod_bands.get("material", shell_material))
			var pod_thickness := maxf(float(pod_bands.get("thickness", panel_thickness)), 0.02)
			var pod_frame := _build_shell_frame(
				graph,
				"%s_f%%02d" % pod_id,
				"%s_deck_%%02d" % pod_id,
				pod_xs,
				pod_ws,
				pod_hs,
				z_center,
				_index_set(pod.get("frames", [])),
				_index_set(pod.get("bulkheads", [])),
				pod.get("decks", []) if pod.get("decks", []) is Array else [],
				pod_shell_material,
				pod_thickness,
				str(pod.get("outer_material", template.get("outer_material", "steel"))),
				str(pod.get("brace_material", template.get("brace_material", "aluminum"))),
				str(pod.get("outer_girder", template.get("outer_girder", "i_beam"))),
				str(pod.get("brace_girder", template.get("brace_girder", "cross_brace"))),
				float(pod.get("max_ring_edge_length", max_ring_edge)),
				bool(pod.get("sealed_bulkheads", true)),
				"",
				edge_counter,
				panel_counter,
				min_edge,
				max_edge,
				precision,
				data
			)
			if pod_frame.is_empty():
				return {}
			pod_frame["id"] = pod_id
			pod_frame["side"] = side
			pod_frame["half_width"] = pod_half_width
			pod_frame["max_w"] = pod_max_w
			pod_frame["template"] = pod
			pod_frame["seams"] = _tag_pod_frame_seams(pod, pod_frame)
			pods.append(pod_frame)
			shell_groups.append({
				"id": pod_id,
				"station_xs": pod_xs,
				"station_ws": pod_ws,
				"station_hs": pod_hs,
				"z_center": z_center,
				"max_ring_edge_length": float(pod.get("max_ring_edge_length", max_ring_edge)),
			})
			if not _build_pylons(graph, main, pod_frame, pod, edge_counter, min_edge, max_edge, str(template.get("outer_material", "steel")), str(template.get("outer_girder", "i_beam"))):
				return {}
	main["pods"] = pods
	main["shell_groups"] = shell_groups
	return main

## Builds one closed shell (the main hull or a pod) as a station ring series
## with longitudinal rails, shell panels, optional sealed bulkheads, and decks.
## Every shell uses the same ring/rail/panel rules so pods behave exactly like
## the hull they flank.
static func _build_shell_frame(
	graph,
	prefix_format: String,
	deck_prefix_format: String,
	station_xs: Array,
	station_ws: Array,
	station_hs: Array,
	z_center: float,
	frame_indices: Dictionary,
	bulkhead_indices: Dictionary,
	deck_entries: Array,
	shell_material: String,
	panel_thickness: float,
	frame_material: String,
	brace_material: String,
	outer_girder: String,
	brace_girder: String,
	max_ring_edge: float,
	sealed: bool,
	shared_keel_id: String,
	edge_counter: Dictionary,
	panel_counter: Dictionary,
	min_edge: float,
	max_edge: float,
	precision: int,
	data: Dictionary
) -> Dictionary:
	var stations: Array[Dictionary] = []
	var internal_hosts: Array[String] = []
	var top_panels: Array[String] = []
	var bottom_panels: Array[String] = []
	var port_panels: Array[String] = []
	var starboard_panels: Array[String] = []
	for index in range(station_xs.size()):
		var x := float(station_xs[index])
		var w := float(station_ws[index])
		var h := float(station_hs[index])
		var prefix := prefix_format % index
		var rack_offset := _rack_offset(w)
		var top_port := _node_id(graph, Vector3(x, h, _offset_z(-w, z_center)), "%s_top_port" % prefix, precision)
		var top_stbd := _node_id(graph, Vector3(x, h, _offset_z(w, z_center)), "%s_top_stbd" % prefix, precision)
		var bot_port := _node_id(graph, Vector3(x, -h, _offset_z(-w, z_center)), "%s_bot_port" % prefix, precision)
		var bot_stbd := _node_id(graph, Vector3(x, -h, _offset_z(w, z_center)), "%s_bot_stbd" % prefix, precision)
		var top_mid := _node_id(graph, Vector3(x, h, z_center), "%s_top_mid" % prefix, precision)
		var bot_mid := _node_id(graph, Vector3(x, -h, z_center), "%s_bot_mid" % prefix, precision)
		var side_port := _node_id(graph, Vector3(x, 0.0, _offset_z(-w, z_center)), "%s_side_port" % prefix, precision)
		var side_stbd := _node_id(graph, Vector3(x, 0.0, _offset_z(w, z_center)), "%s_side_stbd" % prefix, precision)
		var keel := shared_keel_id if (not shared_keel_id.is_empty() and absf(x) <= EPSILON) else _node_id(graph, Vector3(x, 0.0, z_center), "%s_keel" % prefix, precision)
		var rack_port := _node_id(graph, Vector3(x, 0.0, _offset_z(-rack_offset, z_center)), "%s_rack_port" % prefix, precision)
		var rack_stbd := _node_id(graph, Vector3(x, 0.0, _offset_z(rack_offset, z_center)), "%s_rack_stbd" % prefix, precision)
		var segments_tb := _ring_segments(w * 2.0, max_ring_edge)
		var segments_ps := _ring_segments(h * 2.0, max_ring_edge)
		stations.append({
			"x": x, "w": w, "h": h, "z_center": z_center,
			"top_port": top_port,
			"top_stbd": top_stbd,
			"bot_port": bot_port,
			"bot_stbd": bot_stbd,
			"top_mid": top_mid,
			"bot_mid": bot_mid,
			"side_port": side_port,
			"side_stbd": side_stbd,
			"keel": keel,
			"rack_port": rack_port,
			"rack_stbd": rack_stbd,
			"segments_tb": segments_tb,
			"segments_ps": segments_ps,
			"top_chain": _ring_chain(graph, top_port, Vector3(x, h, _offset_z(-w, z_center)), top_stbd, Vector3(x, h, _offset_z(w, z_center)), top_mid, prefix, "top", segments_tb, precision),
			"bot_chain": _ring_chain(graph, bot_port, Vector3(x, -h, _offset_z(-w, z_center)), bot_stbd, Vector3(x, -h, _offset_z(w, z_center)), bot_mid, prefix, "bot", segments_tb, precision),
			"port_chain": _ring_chain(graph, top_port, Vector3(x, h, _offset_z(-w, z_center)), bot_port, Vector3(x, -h, _offset_z(-w, z_center)), side_port, prefix, "port", segments_ps, precision),
			"stbd_chain": _ring_chain(graph, top_stbd, Vector3(x, h, _offset_z(w, z_center)), bot_stbd, Vector3(x, -h, _offset_z(w, z_center)), side_stbd, prefix, "stbd", segments_ps, precision),
		})
	for index in range(stations.size()):
		var station: Dictionary = stations[index]
		var rack_offset := _rack_offset(float(station["w"]))
		var is_frame := frame_indices.has(index) or bulkhead_indices.has(index)
		var ring_material := frame_material if is_frame else brace_material
		var ring_girder := outer_girder if is_frame else brace_girder
		_add_ring_chain(graph, station["top_chain"], ring_material, ring_girder, edge_counter, min_edge, max_edge, "frame top")
		_add_ring_chain(graph, station["bot_chain"], ring_material, ring_girder, edge_counter, min_edge, max_edge, "frame bottom")
		_add_ring_chain(graph, station["port_chain"], ring_material, ring_girder, edge_counter, min_edge, max_edge, "frame port")
		_add_ring_chain(graph, station["stbd_chain"], ring_material, ring_girder, edge_counter, min_edge, max_edge, "frame starboard")
		# A subdivided ring already carries the crown/side mids as chain nodes,
		# so the crown-to-corner braces only exist on unsplit (legacy) rings.
		if int(station["segments_tb"]) <= 1:
			_add_edge_if_long_enough(graph, station["top_mid"], station["top_port"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
			_add_edge_if_long_enough(graph, station["top_mid"], station["top_stbd"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
			_add_edge_if_long_enough(graph, station["bot_mid"], station["bot_port"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
			_add_edge_if_long_enough(graph, station["bot_mid"], station["bot_stbd"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
		_add_edge_if_long_enough(graph, station["side_port"], station["keel"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
		_add_edge_if_long_enough(graph, station["side_stbd"], station["keel"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
		for corner_key in ["top_port", "top_stbd", "bot_port", "bot_stbd"]:
			_add_edge_if_long_enough(graph, station["keel"], station[corner_key], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
		if rack_offset >= min_edge:
			_add_edge_if_long_enough(graph, station["rack_port"], station["keel"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
			_add_edge_if_long_enough(graph, station["rack_stbd"], station["keel"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
		else:
			_add_edge_if_long_enough(graph, station["rack_port"], station["side_port"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
			_add_edge_if_long_enough(graph, station["rack_stbd"], station["side_stbd"], brace_material, brace_girder, _next_edge_id(edge_counter), min_edge, max_edge)
		internal_hosts.append(str(station["keel"]))
		internal_hosts.append(str(station["rack_port"]))
		internal_hosts.append(str(station["rack_stbd"]))
		if not last_error.is_empty():
			return {}

	for index in range(stations.size() - 1):
		var first: Dictionary = stations[index]
		var second: Dictionary = stations[index + 1]
		for key in ["top_port", "top_stbd", "bot_port", "bot_stbd"]:
			_add_edge(graph, first[key], second[key], frame_material, outer_girder, _next_edge_id(edge_counter), min_edge, max_edge, "corner rail")
		_add_edge(graph, first["keel"], second["keel"], frame_material, "keel_beam", _next_edge_id(edge_counter), min_edge, max_edge, "keel rail")
		_add_edge(graph, first["top_mid"], second["top_mid"], shell_material, "i_beam", _next_edge_id(edge_counter), min_edge, max_edge, "top stringer")
		_add_edge(graph, first["bot_mid"], second["bot_mid"], shell_material, "i_beam", _next_edge_id(edge_counter), min_edge, max_edge, "bottom stringer")
		_add_edge(graph, first["side_port"], second["side_port"], shell_material, "i_beam", _next_edge_id(edge_counter), min_edge, max_edge, "port stringer")
		_add_edge(graph, first["side_stbd"], second["side_stbd"], shell_material, "i_beam", _next_edge_id(edge_counter), min_edge, max_edge, "starboard stringer")
		_add_edge_if_long_enough(graph, first["rack_port"], second["rack_port"], brace_material, "truss_strut", _next_edge_id(edge_counter), min_edge, max_edge)
		_add_edge_if_long_enough(graph, first["rack_stbd"], second["rack_stbd"], brace_material, "truss_strut", _next_edge_id(edge_counter), min_edge, max_edge)
		if not last_error.is_empty():
			return {}

	for index in range(stations.size() - 1):
		var first: Dictionary = stations[index]
		var second: Dictionary = stations[index + 1]
		var max_w := maxf(float(first["w"]), float(second["w"]))
		var max_h := maxf(float(first["h"]), float(second["h"]))
		top_panels.append(_add_shell_panel(graph, _edge_between(graph, str(first["top_mid"]), str(second["top_mid"])), "+y", shell_material, panel_thickness, max_w * 2.0, "top", _next_panel_id(panel_counter), data))
		bottom_panels.append(_add_shell_panel(graph, _edge_between(graph, str(first["bot_mid"]), str(second["bot_mid"])), "-y", shell_material, panel_thickness, max_w * 2.0, "bottom", _next_panel_id(panel_counter), data))
		port_panels.append(_add_shell_panel(graph, _edge_between(graph, str(first["side_port"]), str(second["side_port"])), "-z", shell_material, panel_thickness, max_h * 2.0, "port", _next_panel_id(panel_counter), data))
		starboard_panels.append(_add_shell_panel(graph, _edge_between(graph, str(first["side_stbd"]), str(second["side_stbd"])), "+z", shell_material, panel_thickness, max_h * 2.0, "starboard", _next_panel_id(panel_counter), data))
		if not last_error.is_empty():
			return {}

	var bow_station: Dictionary = stations[stations.size() - 1]
	var stern_station: Dictionary = stations[0]
	var cap_prefix := "frame" if not shared_keel_id.is_empty() else str(prefix_format).replace("_f%02d", "")
	var bow_panels := _add_cap_panels(graph, bow_station, "+x", "bow", "bow cap frame", cap_prefix, "bowcap", frame_material, outer_girder, shell_material, panel_thickness, max_ring_edge, edge_counter, panel_counter, min_edge, max_edge, precision, data)
	var stern_panels := _add_cap_panels(graph, stern_station, "-x", "stern", "stern cap frame", cap_prefix, "sterncap", frame_material, outer_girder, shell_material, panel_thickness, max_ring_edge, edge_counter, panel_counter, min_edge, max_edge, precision, data)
	if not last_error.is_empty():
		return {}
	var bow_panel := str(bow_panels[0]) if not bow_panels.is_empty() else ""
	var stern_panel := str(stern_panels[int(stern_panels.size() / 2.0)]) if not stern_panels.is_empty() else ""
	# Optional sealed pressure bulkheads: a transverse panel at every bulkhead
	# station splits the shell into sealed compartments. Off by default so the
	# existing hull templates keep their exact generated geometry.
	if sealed:
		for raw_index in bulkhead_indices:
			var bulkhead_index := int(raw_index)
			if bulkhead_index < 0 or bulkhead_index >= stations.size():
				continue
			var bulkhead_station: Dictionary = stations[bulkhead_index]
			var bulkhead_panels := _add_cap_panels(
				graph,
				bulkhead_station,
				"+x",
				"interior_bulkhead",
				"bulkhead frame",
				cap_prefix,
				"bulk%02d" % bulkhead_index,
				frame_material,
				outer_girder,
				shell_material,
				panel_thickness,
				max_ring_edge,
				edge_counter,
				panel_counter,
				min_edge,
				max_edge,
				precision,
				data
			)
			if not last_error.is_empty():
				return {}
			for bulkhead_panel_id in bulkhead_panels:
				for raw_panel in graph.panels:
					if raw_panel is Dictionary and str((raw_panel as Dictionary).get("id", "")) == str(bulkhead_panel_id):
						(raw_panel as Dictionary)["shell"] = false
						(raw_panel as Dictionary)["surface"] = "interior_bulkhead"
		if not last_error.is_empty():
			return {}
	for deck_index in range(deck_entries.size()):
		var deck = deck_entries[deck_index]
		if not (deck is Dictionary):
			continue
		var deck_x := clampf(float((deck as Dictionary).get("x", 0.0)), float(station_xs[0]), float(station_xs[station_xs.size() - 1]))
		var section := _section_at_x(station_xs, station_ws, station_hs, deck_x)
		var deck_y := float(section["h"]) * float((deck as Dictionary).get("height_fraction", 0.0))
		var deck_z := float(section["w"]) * clampf(float((deck as Dictionary).get("width_fraction", 0.5)), 0.05, 0.98)
		if deck_z * 2.0 < min_edge:
			continue
		var deck_prefix := deck_prefix_format % deck_index
		var deck_chain := _span_chain(
			graph,
			_node_id(graph, Vector3(deck_x, deck_y, _offset_z(-deck_z, z_center)), "%s_port" % deck_prefix, precision),
			Vector3(deck_x, deck_y, _offset_z(-deck_z, z_center)),
			_node_id(graph, Vector3(deck_x, deck_y, _offset_z(deck_z, z_center)), "%s_stbd" % deck_prefix, precision),
			Vector3(deck_x, deck_y, _offset_z(deck_z, z_center)),
			deck_prefix,
			"span",
			_ring_segments(deck_z * 2.0, max_ring_edge),
			precision
		)
		for chain_index in range(deck_chain.size() - 1):
			var beam := _add_edge(graph, str(deck_chain[chain_index]), str(deck_chain[chain_index + 1]), frame_material, outer_girder, _next_edge_id(edge_counter), min_edge, max_edge, "deck beam")
			if beam.is_empty():
				continue
			var deck_panel := _add_panel(graph, str(beam.get("id", "")), "+y", "aluminum", 0.05, _next_panel_id(panel_counter), data)
			if not deck_panel.is_empty():
				deck_panel["span"] = clampf(deck_z * 0.8, 0.5, 2.0)
				deck_panel["shell"] = false
				deck_panel["surface"] = "interior_deck"
		for raw_deck_host in deck_chain:
			internal_hosts.append(str(raw_deck_host))
		for raw_deck_host in deck_chain:
			_connect_to_nearest_host(graph, str(raw_deck_host), stations, min_edge, max_edge, edge_counter, brace_material, brace_girder)
	if not last_error.is_empty():
		return {}
	var host_positions: Dictionary = {}
	for raw_host in internal_hosts:
		var host_id := str(raw_host)
		var host_node: Dictionary = graph.get_node(host_id)
		if host_node.is_empty():
			continue
		host_positions[host_id] = SkeletonGraphScript.array_to_vector(host_node.get("pos", []))
	return {
		"stations": stations,
		"station_xs": station_xs,
		"station_ws": station_ws,
		"station_hs": station_hs,
		"z_center": z_center,
		"internal_hosts": internal_hosts,
		"host_positions": host_positions,
		"top_panels": top_panels,
		"bottom_panels": bottom_panels,
		"port_panels": port_panels,
		"starboard_panels": starboard_panels,
		"bow_panel": bow_panel,
		"stern_panel": stern_panel,
		"bow_panels": bow_panels,
		"stern_panels": stern_panels,
		"cap_segments": _ring_segments(float(bow_station["h"]) * 2.0, max_ring_edge) + _ring_segments(float(stern_station["h"]) * 2.0, max_ring_edge),
		"shell_material": shell_material,
		"panel_thickness": panel_thickness,
		"min_edge": min_edge,
		"max_edge": max_edge,
	}

## Ring segments needed to keep one cross-section side inside the construction
## edge limit. Odd counts are rounded up to an even count so the crown and side
## mids always land exactly on a chain node; a side that already fits stays a
## single legacy edge.
static func _ring_segments(span: float, max_ring_edge: float) -> int:
	if max_ring_edge <= 0.0 or span <= max_ring_edge + EPSILON:
		return 1
	var count := int(ceil(span / max_ring_edge - EPSILON))
	if count < 2:
		count = 2
	if count % 2 == 1:
		count += 1
	return count

static func _offset_z(value: float, z_center: float) -> float:
	return value if z_center == 0.0 else value + z_center

static func _ring_chain(graph, first_id: String, first_pos: Vector3, last_id: String, last_pos: Vector3, mid_id: String, prefix: String, side: String, segments: int, precision: int) -> Array[String]:
	var ids: Array[String] = []
	for index in range(segments + 1):
		var node_id := ""
		if index == 0:
			node_id = first_id
		elif index == segments:
			node_id = last_id
		elif index * 2 == segments:
			node_id = mid_id
		else:
			node_id = "%s_%s_%d" % [prefix, side, index]
		ids.append(_node_id(graph, first_pos.lerp(last_pos, float(index) / float(segments)), node_id, precision))
	return ids

static func _span_chain(graph, first_id: String, first_pos: Vector3, last_id: String, last_pos: Vector3, prefix: String, tag: String, segments: int, precision: int) -> Array[String]:
	var ids: Array[String] = []
	for index in range(segments + 1):
		var node_id := ""
		if index == 0:
			node_id = first_id
		elif index == segments:
			node_id = last_id
		else:
			node_id = "%s_%s_%d" % [prefix, tag, index]
		ids.append(_node_id(graph, first_pos.lerp(last_pos, float(index) / float(segments)), node_id, precision))
	return ids

## Closes one end cross section (or an interior bulkhead) with a vertical
## chain plus one transverse panel per segment, so a cap that is taller than
## the construction edge limit still tiles the whole cross section.
static func _add_cap_panels(
	graph,
	station: Dictionary,
	face: String,
	surface: String,
	label: String,
	prefix: String,
	tag: String,
	frame_material: String,
	outer_girder: String,
	shell_material: String,
	panel_thickness: float,
	max_ring_edge: float,
	edge_counter: Dictionary,
	panel_counter: Dictionary,
	min_edge: float,
	max_edge: float,
	precision: int,
	data: Dictionary
) -> Array[String]:
	var x := float(station["x"])
	var w := float(station["w"])
	var h := float(station["h"])
	var z_center := float(station.get("z_center", 0.0))
	var chain := _span_chain(
		graph,
		str(station["bot_mid"]),
		Vector3(x, -h, z_center),
		str(station["top_mid"]),
		Vector3(x, h, z_center),
		prefix,
		tag,
		_ring_segments(h * 2.0, max_ring_edge),
		precision
	)
	var edge_ids: Array[String] = []
	for index in range(chain.size() - 1):
		var edge := _add_edge(graph, str(chain[index]), str(chain[index + 1]), frame_material, outer_girder, _next_edge_id(edge_counter), min_edge, max_edge, label)
		if edge.is_empty():
			return []
		edge_ids.append(str(edge.get("id", "")))
	var panel_ids: Array[String] = []
	for edge_id in edge_ids:
		var panel_id := ""
		if surface == "interior_bulkhead":
			var bulkhead_panel := _add_panel(graph, edge_id, face, shell_material, panel_thickness, _next_panel_id(panel_counter), data)
			if bulkhead_panel.is_empty():
				continue
			bulkhead_panel["span"] = SkeletonGraphScript.fixed_float(maxf(w * 2.0, 0.25), int(data.get("serialization_precision", 4)))
			panel_id = str(bulkhead_panel.get("id", ""))
		else:
			panel_id = _add_shell_panel(graph, edge_id, face, shell_material, panel_thickness, w * 2.0, surface, _next_panel_id(panel_counter), data)
		if panel_id.is_empty():
			return []
		panel_ids.append(panel_id)
	return panel_ids

static func _add_ring_chain(graph, chain: Array, material: String, girder: String, edge_counter: Dictionary, min_edge: float, max_edge: float, label: String) -> void:
	for index in range(chain.size() - 1):
		_add_edge(graph, str(chain[index]), str(chain[index + 1]), material, girder, _next_edge_id(edge_counter), min_edge, max_edge, label)

## Pylon edges tie a pod to the nearest main-hull station on the same side so
## the pod shares one structural graph (and one conduit raceway) with the hull.
static func _build_pylons(graph, main: Dictionary, pod_frame: Dictionary, pod: Dictionary, edge_counter: Dictionary, min_edge: float, max_edge: float, material: String, girder: String) -> bool:
	var pod_stations: Array = pod_frame.get("stations", [])
	var main_stations: Array = main.get("stations", [])
	if pod_stations.is_empty() or main_stations.is_empty():
		return true
	var side := int(pod_frame.get("side", 1))
	var pod_inner_key := "side_stbd" if side < 0 else "side_port"
	var main_side_key := "side_port" if side < 0 else "side_stbd"
	var raw_pylons = pod.get("pylons", [])
	var pod_indices: Array[int] = []
	if raw_pylons is Array and not (raw_pylons as Array).is_empty():
		for raw_index in raw_pylons:
			if raw_index is float or raw_index is int:
				pod_indices.append(int(raw_index))
	else:
		pod_indices.append(0)
		pod_indices.append(int(pod_stations.size() / 2.0))
		pod_indices.append(pod_stations.size() - 1)
	for pod_index in pod_indices:
		if pod_index < 0 or pod_index >= pod_stations.size():
			continue
		var pod_station: Dictionary = pod_stations[pod_index]
		var best_index := 0
		var best_distance := INF
		for candidate in range(main_stations.size()):
			var candidate_station: Dictionary = main_stations[candidate]
			var distance := absf(float(candidate_station["x"]) - float(pod_station["x"]))
			if distance < best_distance - EPSILON:
				best_distance = distance
				best_index = candidate
		var from_id := str((main_stations[best_index] as Dictionary).get(main_side_key, ""))
		var to_id := str(pod_station.get(pod_inner_key, ""))
		if from_id.is_empty() or to_id.is_empty():
			continue
		_add_edge(graph, from_id, to_id, material, girder, _next_edge_id(edge_counter), min_edge, max_edge, "pylon")
		if not last_error.is_empty():
			return false
	return true

static func _pod_station_metrics(pod: Dictionary, precision: int) -> Dictionary:
	var xs: Array = []
	var ws: Array = []
	var hs: Array = []
	var half_width := float(pod.get("half_width", 0.0))
	var half_height := float(pod.get("half_height", 0.0))
	var raw_stations = pod.get("station_positions", [])
	var raw_sections = pod.get("cross_sections", [])
	if not (raw_stations is Array):
		return {"xs": xs, "ws": ws, "hs": hs}
	for index in range((raw_stations as Array).size()):
		var width_scale := 1.0
		var height_scale := 1.0
		if raw_sections is Array and index < (raw_sections as Array).size() and (raw_sections as Array)[index] is Dictionary:
			var section: Dictionary = (raw_sections as Array)[index]
			width_scale = float(section.get("width_scale", 1.0))
			height_scale = float(section.get("height_scale", 1.0))
		xs.append(SkeletonGraphScript.fixed_float(float((raw_stations as Array)[index]), precision))
		ws.append(maxf(half_width * width_scale, 0.0))
		hs.append(maxf(half_height * height_scale, 0.0))
	return {"xs": xs, "ws": ws, "hs": hs}

## The pod's recorded seams as read-only annotations: which station carries a
## future bay door (pod ends, sealed by default, traffic parallel to the pod
## axis) and which station carries a launch-tube position (a pod flank, facing
## perpendicular). Annotations only - they generate no nodes, edges, panels, or
## modules, and there is no door, tube, launch, or docking behaviour.
static func resolve_pod_seams(pod: Dictionary) -> Dictionary:
	var seams: Dictionary = pod.get("seams", {}) if pod.get("seams", {}) is Dictionary else {}
	var doors: Array[Dictionary] = []
	for raw_door in seams.get("bay_doors", []):
		if not (raw_door is Dictionary):
			continue
		var door: Dictionary = raw_door
		if not (door.get("station") is float or door.get("station") is int):
			continue
		doors.append({
			"station": int(door.get("station")),
			"state": str(door.get("state", "sealed")),
			"traffic": str(door.get("traffic", "parallel_to_pod_axis")),
			"surface": "pod_end"
		})
	var tubes: Array[Dictionary] = []
	for raw_tube in seams.get("launch_tubes", []):
		if not (raw_tube is Dictionary):
			continue
		var tube: Dictionary = raw_tube
		if not (tube.get("station") is float or tube.get("station") is int):
			continue
		tubes.append({
			"station": int(tube.get("station")),
			"flank": str(tube.get("flank", "outer")),
			"facing": str(tube.get("facing", "perpendicular")),
			"craft_class": str(tube.get("craft_class", "")),
			"surface": "pod_flank"
		})
	return {"bay_doors": doors, "launch_tubes": tubes}

## Tags the generated pod frame with the frame nodes its recorded seams fall
## on, so the eventual strike-craft milestone can find pod ends and flanks
## without re-deriving the geometry. The tagging lives in the generator frame and
## in the template schema; it is deliberately not serialized into blueprints,
## which carry only buildable structure and modules.
static func _tag_pod_frame_seams(pod: Dictionary, pod_frame: Dictionary) -> Dictionary:
	var resolved := resolve_pod_seams(pod)
	var stations: Array = pod_frame.get("stations", []) if pod_frame.get("stations", []) is Array else []
	var side := int(pod_frame.get("side", 1))
	for raw_door in resolved.get("bay_doors", []):
		var door: Dictionary = raw_door
		var index := int(door.get("station", -1))
		door["node_ids"] = _station_ring_node_ids(stations[index]) if index >= 0 and index < stations.size() else []
	for raw_tube in resolved.get("launch_tubes", []):
		var tube: Dictionary = raw_tube
		var tube_index := int(tube.get("station", -1))
		if tube_index < 0 or tube_index >= stations.size():
			tube["node_id"] = ""
			continue
		tube["node_id"] = _pod_flank_node_id(stations[tube_index], str(tube.get("flank", "outer")), side)
	return resolved

## Every perimeter node of one cross section, used for a pod end boundary.
static func _station_ring_node_ids(station: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for chain_key in ["top_chain", "bot_chain", "port_chain", "stbd_chain"]:
		var chain = station.get(chain_key, [])
		if not (chain is Array):
			continue
		for raw_id in chain:
			var chain_node_id := str(raw_id)
			if not chain_node_id.is_empty() and not ids.has(chain_node_id):
				ids.append(chain_node_id)
	for corner_key in ["top_port", "top_stbd", "bot_port", "bot_stbd", "top_mid", "bot_mid", "side_port", "side_stbd"]:
		var corner_node_id := str(station.get(corner_key, ""))
		if not corner_node_id.is_empty() and not ids.has(corner_node_id):
			ids.append(corner_node_id)
	ids.sort()
	return ids

## The flank node for one seam: the outer flank faces away from the hull, so a
## port pod (side -1) is outer on its port side and a starboard pod (side 1) is
## outer on its starboard side.
static func _pod_flank_node_id(station: Dictionary, flank: String, side: int) -> String:
	var outer_key := "side_port" if side < 0 else "side_stbd"
	if flank == "inner":
		outer_key = "side_stbd" if side < 0 else "side_port"
	return str(station.get(outer_key, ""))

static func validate_blueprint_geometry(blueprint: Dictionary, template: Dictionary, components: Dictionary = {}, data: Dictionary = {}) -> Dictionary:
	var config_data := data if not data.is_empty() else MaterialLibraryScript.load_config()
	var component_map := components if not components.is_empty() else PartCatalogScript._load_components()
	var errors: Array[String] = []
	var shell_validation := validate_shell(blueprint, template, config_data)
	for raw_error in shell_validation.get("errors", []):
		errors.append(str(raw_error))
	var module_validation := _validate_module_overlaps(blueprint, component_map, config_data)
	for raw_error in module_validation.get("errors", []):
		errors.append(str(raw_error))
	return {
		"valid": errors.is_empty(),
		"errors": errors,
		"shell": shell_validation,
		"modules": module_validation
	}

static func validate_shell(blueprint: Dictionary, template: Dictionary, data: Dictionary = {}) -> Dictionary:
	var config_data := data if not data.is_empty() else MaterialLibraryScript.load_config()
	var errors: Array[String] = []
	var nodes := _index_records(blueprint.get("nodes", []))
	var edges := _index_records(blueprint.get("edges", []))
	var precision := int(config_data.get("serialization_precision", 4))
	var all_shell_panels: Array[Dictionary] = []
	for raw_panel in blueprint.get("panels", []):
		if raw_panel is Dictionary and bool((raw_panel as Dictionary).get("shell", false)):
			all_shell_panels.append(raw_panel)
	if nodes.is_empty() or edges.is_empty():
		errors.append("Shell has no structural graph.")
		return {"valid": false, "errors": errors, "shell_panels": 0, "closed_sections": 0, "internal_rails": 0, "rack_rails": 0}
	var groups: Array[Dictionary] = []
	var main_metrics := _template_station_metrics(template, precision)
	var main_xs: Array = main_metrics.get("xs", [])
	var main_ws: Array = main_metrics.get("ws", [])
	var main_hs: Array = main_metrics.get("hs", [])
	var main_max_w := 0.0
	for raw_w in main_ws:
		main_max_w = maxf(main_max_w, float(raw_w))
	groups.append({
		"id": "hull",
		"station_xs": main_xs,
		"station_ws": main_ws,
		"station_hs": main_hs,
		"z_center": 0.0,
		"max_ring_edge_length": float(template.get("max_ring_edge_length", 0.0)),
		"z_extent": main_max_w,
	})
	var raw_pods = template.get("pods", [])
	if raw_pods is Array:
		for raw_pod in raw_pods:
			if not (raw_pod is Dictionary):
				continue
			var pod: Dictionary = raw_pod
			var pod_metrics := _pod_station_metrics(pod, precision)
			var pod_ws: Array = pod_metrics.get("ws", [])
			var pod_max_w := 0.0
			for raw_pod_w in pod_ws:
				pod_max_w = maxf(pod_max_w, float(raw_pod_w))
			var side := int(pod.get("side", 1))
			var z_center := 0.0
			if pod.has("z_center"):
				z_center = float(pod.get("z_center", 0.0))
			else:
				z_center = float(side) * (main_max_w + maxf(float(pod.get("gap", 0.0)), 0.0) + pod_max_w)
			groups.append({
				"id": str(pod.get("id", "pod")),
				"station_xs": pod_metrics.get("xs", []),
				"station_ws": pod_ws,
				"station_hs": pod_metrics.get("hs", []),
				"z_center": z_center,
				"max_ring_edge_length": float(pod.get("max_ring_edge_length", template.get("max_ring_edge_length", 0.0))),
				"z_extent": pod_max_w,
			})
	var tolerance := 0.002
	var panel_offset := float(config_data.get("panel", {}).get("offset", 0.0))
	var totals := {"shell_panels": 0, "covered_intervals": 0, "closed_sections": 0, "internal_rails": 0, "rack_rails": 0}
	for group in groups:
		var group_panels: Array[Dictionary] = []
		var group_z := float(group["z_center"])
		var z_extent := float(group["z_extent"]) + 0.5
		for panel in all_shell_panels:
			var endpoints := _ordered_edge_endpoints(edges.get(str(panel.get("edge", "")), {}), nodes)
			if endpoints.is_empty():
				continue
			var center_z := ((endpoints.get("start_pos", Vector3.ZERO) as Vector3).z + (endpoints.get("end_pos", Vector3.ZERO) as Vector3).z) * 0.5
			if absf(center_z - group_z) <= z_extent:
				group_panels.append(panel)
		var group_result := _validate_shell_group(group, group_panels, nodes, edges, tolerance, panel_offset, errors)
		for key in totals.keys():
			totals[key] = int(totals[key]) + int(group_result.get(key, 0))
	return {
		"valid": errors.is_empty(),
		"errors": errors,
		"shell_panels": int(totals["shell_panels"]),
		"covered_intervals": int(totals["covered_intervals"]),
		"closed_sections": int(totals["closed_sections"]),
		"internal_rails": int(totals["internal_rails"]),
		"rack_rails": int(totals["rack_rails"])
	}

static func _validate_shell_group(group: Dictionary, shell_panels: Array[Dictionary], nodes: Dictionary, edges: Dictionary, tolerance: float, panel_offset: float, errors: Array[String]) -> Dictionary:
	var station_xs: Array = group.get("station_xs", [])
	var station_ws: Array = group.get("station_ws", [])
	var station_hs: Array = group.get("station_hs", [])
	var z_center := float(group.get("z_center", 0.0))
	var max_ring_edge := float(group.get("max_ring_edge_length", 0.0))
	var group_id := str(group.get("id", "hull"))
	var station_count := station_xs.size()
	var result := {"shell_panels": shell_panels.size(), "covered_intervals": 0, "closed_sections": 0, "internal_rails": 0, "rack_rails": 0}
	if station_count < 3:
		errors.append("Shell '%s' requires at least three stations." % group_id)
		return result
	for panel in shell_panels:
		if not SURFACE_FACES.has(str(panel.get("surface", ""))):
			errors.append("Shell panel %s has an unknown surface." % str(panel.get("id", "")))
	var cap_segments_bow := _ring_segments(float(station_hs[station_count - 1]) * 2.0, max_ring_edge)
	var cap_segments_stern := _ring_segments(float(station_hs[0]) * 2.0, max_ring_edge)
	var expected_shell_panel_count := 4 * (station_count - 1) + cap_segments_bow + cap_segments_stern
	if shell_panels.size() != expected_shell_panel_count:
		errors.append("Shell '%s' has %d panels; expected %d." % [group_id, shell_panels.size(), expected_shell_panel_count])
	var covered_intervals := 0
	var last_end_nodes: Dictionary = {}
	for interval in range(station_count - 1):
		var x0 := float(station_xs[interval])
		var x1 := float(station_xs[interval + 1])
		var w0 := float(station_ws[interval])
		var w1 := float(station_ws[interval + 1])
		var h0 := float(station_hs[interval])
		var h1 := float(station_hs[interval + 1])
		for surface in ["top", "bottom", "port", "starboard"]:
			var panel := _find_shell_panel(shell_panels, surface, x0, x1, nodes, edges, tolerance)
			if panel.is_empty():
				errors.append("Shell gap: missing %s panel between stations %d and %d." % [surface, interval, interval + 1])
				continue
			var endpoints := _ordered_edge_endpoints(edges.get(str(panel.get("edge", "")), {}), nodes)
			if endpoints.is_empty():
				errors.append("Shell %s panel is not attached to a valid edge." % surface)
				continue
			var expected_face := str(SURFACE_FACES.get(surface, ""))
			var actual_normal := SkeletonGraphScript.face_normal(str(panel.get("face", "")))
			if actual_normal.dot(SkeletonGraphScript.face_normal(expected_face)) < 0.999:
				errors.append("Shell %s panel has an inward or invalid normal." % surface)
			var expected_span := 2.0 * maxf(w0, w1) if surface in ["top", "bottom"] else 2.0 * maxf(h0, h1)
			if float(panel.get("span", 0.0)) < expected_span - tolerance:
				errors.append("Shell %s panel does not span the full cross section." % surface)
			var first_pos: Vector3 = endpoints.get("start_pos", Vector3.ZERO)
			var second_pos: Vector3 = endpoints.get("end_pos", Vector3.ZERO)
			match surface:
				"top":
					if absf(first_pos.y - h0) > tolerance or absf(second_pos.y - h1) > tolerance or absf(first_pos.z - z_center) > tolerance or absf(second_pos.z - z_center) > tolerance:
						errors.append("Top shell panel does not follow the hull crown.")
				"bottom":
					if absf(first_pos.y + h0) > tolerance or absf(second_pos.y + h1) > tolerance or absf(first_pos.z - z_center) > tolerance or absf(second_pos.z - z_center) > tolerance:
						errors.append("Bottom shell panel does not follow the hull keel line.")
				"port":
					if absf(first_pos.z - (z_center - w0)) > tolerance or absf(second_pos.z - (z_center - w1)) > tolerance or absf(first_pos.y) > tolerance or absf(second_pos.y) > tolerance:
						errors.append("Port shell panel does not follow the port beam limit.")
				"starboard":
					if absf(first_pos.z - (z_center + w0)) > tolerance or absf(second_pos.z - (z_center + w1)) > tolerance or absf(first_pos.y) > tolerance or absf(second_pos.y) > tolerance:
						errors.append("Starboard shell panel does not follow the starboard beam limit.")
			var start_node := str(endpoints.get("start_node", ""))
			var end_node := str(endpoints.get("end_node", ""))
			if last_end_nodes.has(surface) and str(last_end_nodes[surface]) != start_node:
				errors.append("Shell gap: adjacent %s panels do not share a station seam." % surface)
			last_end_nodes[surface] = end_node
			covered_intervals += 1
	var bow_x := float(station_xs[station_count - 1])
	var stern_x := float(station_xs[0])
	if _validate_shell_cap(shell_panels, "bow", bow_x, float(station_ws[station_count - 1]), float(station_hs[station_count - 1]), z_center, cap_segments_bow, nodes, edges, tolerance, errors):
		covered_intervals += 1
	if _validate_shell_cap(shell_panels, "stern", stern_x, float(station_ws[0]), float(station_hs[0]), z_center, cap_segments_stern, nodes, edges, tolerance, errors):
		covered_intervals += 1
	var hull_center := Vector3((stern_x + bow_x) * 0.5, 0.0, z_center)
	for panel in shell_panels:
		var edge: Dictionary = edges.get(str(panel.get("edge", "")), {})
		var endpoints := _ordered_edge_endpoints(edge, nodes)
		if endpoints.is_empty():
			continue
		var first_pos: Vector3 = endpoints.get("start_pos", Vector3.ZERO)
		var second_pos: Vector3 = endpoints.get("end_pos", Vector3.ZERO)
		var normal := SkeletonGraphScript.face_normal(str(panel.get("face", "")))
		var thickness := float(panel.get("thickness", 0.0))
		var center := (first_pos + second_pos) * 0.5 + normal * (panel_offset + thickness * 0.5)
		if normal.dot(center - hull_center) <= 0.0:
			errors.append("Shell panel %s faces inward." % str(panel.get("id", "")))
	var closed_sections := 0
	for index in range(station_count):
		var x := float(station_xs[index])
		var w := float(station_ws[index])
		var h := float(station_hs[index])
		var ring_positions := _ring_perimeter_positions(x, w, h, z_center, _ring_segments(w * 2.0, max_ring_edge), _ring_segments(h * 2.0, max_ring_edge))
		var ring_ids: Array[String] = []
		var ring_ok := true
		for point in ring_positions:
			var found := _find_node_near(nodes, point, tolerance)
			if found.is_empty():
				ring_ok = false
				break
			ring_ids.append(found)
		if not ring_ok:
			errors.append("Cross section %d is missing a perimeter node." % index)
			continue
		var ring_closed := true
		for side_index in range(ring_ids.size()):
			if not _has_edge_between(edges, ring_ids[side_index], ring_ids[(side_index + 1) % ring_ids.size()]):
				ring_closed = false
				break
		if ring_closed:
			closed_sections += 1
		else:
			errors.append("Cross section %d is not a closed ring." % index)
	var required_sections := mini(3, station_count)
	if closed_sections < required_sections:
		errors.append("Shell has %d closed cross sections; expected at least %d." % [closed_sections, required_sections])
	var internal_rails := 0
	var rack_rails := 0
	for raw_edge in edges.values():
		var edge: Dictionary = raw_edge
		var first_node: Dictionary = nodes.get(str(edge.get("a", "")), {})
		var second_node: Dictionary = nodes.get(str(edge.get("b", "")), {})
		if first_node.is_empty() or second_node.is_empty():
			continue
		var first_pos := SkeletonGraphScript.array_to_vector(first_node.get("pos", []))
		var second_pos := SkeletonGraphScript.array_to_vector(second_node.get("pos", []))
		if absf(first_pos.y) > tolerance or absf(second_pos.y) > tolerance or absf(first_pos.x - second_pos.x) <= tolerance:
			continue
		var first_section := _section_at_x(station_xs, station_ws, station_hs, first_pos.x)
		var second_section := _section_at_x(station_xs, station_ws, station_hs, second_pos.x)
		if absf(first_pos.z - z_center) < float(first_section.get("w", 0.0)) - tolerance and absf(second_pos.z - z_center) < float(second_section.get("w", 0.0)) - tolerance:
			internal_rails += 1
			if absf(first_pos.z - z_center) > tolerance or absf(second_pos.z - z_center) > tolerance:
				rack_rails += 1
	if internal_rails < maxi(station_count - 1, 2):
		errors.append("Hull is missing internal keel mounting rails.")
	if rack_rails < 2:
		errors.append("Hull is missing off-center internal mounting rails.")
	result["covered_intervals"] = covered_intervals
	result["closed_sections"] = closed_sections
	result["internal_rails"] = internal_rails
	result["rack_rails"] = rack_rails
	return result

## Ordered perimeter points for one cross section, expanded along subdivided
## ring sides so the closure check walks the same chain the generator built.
static func _ring_perimeter_positions(x: float, w: float, h: float, z_center: float, segments_tb: int, segments_ps: int) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var top_port := Vector3(x, h, z_center - w)
	var top_stbd := Vector3(x, h, z_center + w)
	var bot_stbd := Vector3(x, -h, z_center + w)
	var bot_port := Vector3(x, -h, z_center - w)
	for index in range(segments_tb):
		points.append(top_port.lerp(top_stbd, float(index) / float(segments_tb)))
	for index in range(segments_ps):
		points.append(top_stbd.lerp(bot_stbd, float(index) / float(segments_ps)))
	for index in range(segments_tb):
		points.append(bot_stbd.lerp(bot_port, float(index) / float(segments_tb)))
	for index in range(segments_ps):
		points.append(bot_port.lerp(top_port, float(index) / float(segments_ps)))
	return points

static func _validate_module_overlaps(blueprint: Dictionary, components: Dictionary, data: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	var resolved := ModuleMountSystemScript.resolve_modules(blueprint, components, data)
	var valid_modules: Array[Dictionary] = []
	for entry in resolved:
		if not bool(entry.get("component_valid", false)) or not bool(entry.get("host_valid", false)):
			continue
		valid_modules.append({
			"id": str(entry.get("id", "")),
			"aabb": {
				"min": entry.get("aabb_min", Vector3.ZERO),
				"max": entry.get("aabb_max", Vector3.ZERO)
			}
		})
	for first_index in range(valid_modules.size()):
		for second_index in range(first_index + 1, valid_modules.size()):
			var first: Dictionary = valid_modules[first_index]
			var second: Dictionary = valid_modules[second_index]
			if _aabb_overlaps(first.get("aabb", {}), second.get("aabb", {}), MIN_OVERLAP_MARGIN):
				errors.append("Modules %s and %s overlap." % [str(first.get("id", "")), str(second.get("id", ""))])
	return {"valid": errors.is_empty(), "errors": errors, "module_count": valid_modules.size()}

static func _template_station_metrics(template: Dictionary, precision: int) -> Dictionary:
	var xs: Array = []
	var ws: Array = []
	var hs: Array = []
	var half_width := float(template.get("shell_half_width", 0.0))
	var half_height := float(template.get("shell_half_height", 0.0))
	var raw_stations = template.get("station_positions", [])
	var raw_sections = template.get("cross_sections", [])
	if not (raw_stations is Array):
		return {"xs": xs, "ws": ws, "hs": hs}
	for index in range((raw_stations as Array).size()):
		var width_scale := 1.0
		var height_scale := 1.0
		if raw_sections is Array and index < (raw_sections as Array).size() and (raw_sections as Array)[index] is Dictionary:
			var section: Dictionary = (raw_sections as Array)[index]
			width_scale = float(section.get("width_scale", 1.0))
			height_scale = float(section.get("height_scale", 1.0))
		xs.append(SkeletonGraphScript.fixed_float(float((raw_stations as Array)[index]), precision))
		ws.append(maxf(half_width * width_scale, 0.0))
		hs.append(maxf(half_height * height_scale, 0.0))
	return {"xs": xs, "ws": ws, "hs": hs}

static func _find_shell_panel(panels: Array[Dictionary], surface: String, x0: float, x1: float, nodes: Dictionary, edges: Dictionary, tolerance: float) -> Dictionary:
	for panel in panels:
		if str(panel.get("surface", "")) != surface:
			continue
		var endpoints := _ordered_edge_endpoints(edges.get(str(panel.get("edge", "")), {}), nodes)
		if endpoints.is_empty():
			continue
		var first_pos: Vector3 = endpoints.get("start_pos", Vector3.ZERO)
		var second_pos: Vector3 = endpoints.get("end_pos", Vector3.ZERO)
		if absf(first_pos.x - x0) <= tolerance and absf(second_pos.x - x1) <= tolerance:
			return panel
	return {}

static func _validate_shell_cap(panels: Array[Dictionary], surface: String, x: float, half_width: float, half_height: float, z_center: float, expected_segments: int, nodes: Dictionary, edges: Dictionary, tolerance: float, errors: Array[String]) -> bool:
	var cap_panels: Array[Dictionary] = []
	for panel in panels:
		if str(panel.get("surface", "")) != surface:
			continue
		var endpoints := _ordered_edge_endpoints(edges.get(str(panel.get("edge", "")), {}), nodes)
		if endpoints.is_empty():
			continue
		var first_pos: Vector3 = endpoints.get("start_pos", Vector3.ZERO)
		var second_pos: Vector3 = endpoints.get("end_pos", Vector3.ZERO)
		if absf(first_pos.x - x) <= tolerance and absf(second_pos.x - x) <= tolerance:
			cap_panels.append(panel)
	if cap_panels.is_empty():
		errors.append("Shell is missing its %s cap." % surface)
		return false
	if cap_panels.size() != expected_segments:
		errors.append("Shell %s cap has %d panels; expected %d." % [surface, cap_panels.size(), expected_segments])
		return false
	var valid := true
	var expected_face := str(SURFACE_FACES.get(surface, ""))
	var covered_y := -INF
	var lowest_y := INF
	var highest_y := -INF
	for panel in cap_panels:
		var actual_normal := SkeletonGraphScript.face_normal(str(panel.get("face", "")))
		if actual_normal.dot(SkeletonGraphScript.face_normal(expected_face)) < 0.999:
			errors.append("Shell %s cap has an inward or invalid normal." % surface)
			valid = false
		var endpoints := _ordered_edge_endpoints(edges.get(str(panel.get("edge", "")), {}), nodes)
		var first_pos: Vector3 = endpoints.get("start_pos", Vector3.ZERO)
		var second_pos: Vector3 = endpoints.get("end_pos", Vector3.ZERO)
		if absf(first_pos.z - z_center) > tolerance or absf(second_pos.z - z_center) > tolerance:
			errors.append("Shell %s cap does not close the end cross section." % surface)
			valid = false
		var low := minf(first_pos.y, second_pos.y)
		var high := maxf(first_pos.y, second_pos.y)
		lowest_y = minf(lowest_y, low)
		highest_y = maxf(highest_y, high)
		if covered_y > -INF and absf(low - covered_y) > tolerance:
			errors.append("Shell %s cap panels do not tile the cross section." % surface)
			valid = false
		covered_y = high
		if float(panel.get("span", 0.0)) < half_width * 2.0 - tolerance:
			errors.append("Shell %s cap does not span the full beam." % surface)
			valid = false
	if absf(lowest_y + half_height) > tolerance or absf(highest_y - half_height) > tolerance:
		errors.append("Shell %s cap does not close the end cross section." % surface)
		valid = false
	return valid

static func _index_records(raw) -> Dictionary:
	var result: Dictionary = {}
	if not (raw is Array):
		return result
	for raw_entry in raw:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		var entry_id := str(entry.get("id", ""))
		if not entry_id.is_empty():
			result[entry_id] = entry
	return result

static func _ordered_edge_endpoints(edge: Dictionary, nodes: Dictionary) -> Dictionary:
	if edge.is_empty():
		return {}
	var first_id := str(edge.get("a", ""))
	var second_id := str(edge.get("b", ""))
	var first_node: Dictionary = nodes.get(first_id, {})
	var second_node: Dictionary = nodes.get(second_id, {})
	if first_node.is_empty() or second_node.is_empty():
		return {}
	var first_pos := SkeletonGraphScript.array_to_vector(first_node.get("pos", []))
	var second_pos := SkeletonGraphScript.array_to_vector(second_node.get("pos", []))
	if first_pos.x <= second_pos.x:
		return {"start_node": first_id, "end_node": second_id, "start_pos": first_pos, "end_pos": second_pos}
	return {"start_node": second_id, "end_node": first_id, "start_pos": second_pos, "end_pos": first_pos}

static func _find_node_near(nodes: Dictionary, point: Vector3, tolerance: float) -> String:
	var ids: Array = nodes.keys()
	ids.sort()
	for raw_id in ids:
		var node_id := str(raw_id)
		var node: Dictionary = nodes.get(node_id, {})
		if SkeletonGraphScript.array_to_vector(node.get("pos", [])).distance_to(point) <= tolerance:
			return node_id
	return ""

static func _has_edge_between(edges: Dictionary, first_id: String, second_id: String) -> bool:
	for raw_edge in edges.values():
		var edge: Dictionary = raw_edge
		var a := str(edge.get("a", ""))
		var b := str(edge.get("b", ""))
		if (a == first_id and b == second_id) or (a == second_id and b == first_id):
			return true
	return false

## Mounts the resolved loadout groups. Each group is one shell's own placement
## pass: pod fittings install into their own shell using the same rules, and
## installed-module ids and site ids continue from the main hull so nothing
## collides across shells.
static func _mount_loadout(graph, loadout_groups: Array, components: Dictionary, data: Dictionary) -> void:
	var placed: Array[Dictionary] = []
	var item_offset := 0
	for raw_group in loadout_groups:
		if not (raw_group is Dictionary):
			continue
		var group: Dictionary = raw_group
		var loadout: Array = group.get("loadout", []) if group.get("loadout", []) is Array else []
		if loadout.is_empty():
			continue
		var group_template: Dictionary = group.get("template", {}) if group.get("template", {}) is Dictionary else {}
		var group_context: Dictionary = group.get("context", {}) if group.get("context", {}) is Dictionary else {}
		if not _mount_loadout_group(graph, group_template, group_context, loadout, components, data, placed, item_offset, bool(group.get("pod_scope", false))):
			return
		item_offset += loadout.size()

static func _mount_loadout_group(graph, template: Dictionary, context: Dictionary, loadout: Array, components: Dictionary, data: Dictionary, placed: Array[Dictionary], item_offset: int, pod_scope: bool) -> bool:
	var station_xs: Array = context.get("station_xs", [])
	var placements: Dictionary = {}
	var raw_index_overrides: Dictionary = template.get("loadout_x_overrides", {}) if template.get("loadout_x_overrides", {}) is Dictionary else {}
	var rules: Dictionary = data.get("exposure_rules", {})
	var internal_categories := _string_set(rules.get("internal_categories", []))
	var through_categories := _string_set(rules.get("through_hull_categories", []))
	var internal_components := _string_set(rules.get("internal_components", []))
	var through_components := _string_set(rules.get("through_hull_components", []))
	var external_components := _string_set(rules.get("external_components", []))
	var armor_categories := _string_set(rules.get("armor_categories", []))
	var protrusion_fractions: Dictionary = rules.get("protrusion_fraction", {})
	var engine_indices: Array[int] = []
	var internal_indices: Array[int] = []
	var through_indices: Array[int] = []
	var external_indices: Array[int] = []
	var armor_indices: Array[int] = []
	for index in range(loadout.size()):
		var component_id := str(loadout[index])
		var component: Dictionary = components.get(component_id, {})
		if component.is_empty():
			last_error = "Loadout references unknown component '%s'." % component_id
			return false
		var category := str(component.get("category", ""))
		if category == "engine":
			engine_indices.append(index)
		elif armor_categories.has(category):
			armor_indices.append(index)
		elif category in ["weapon", "shield"] or through_categories.has(category) or through_components.has(component_id):
			through_indices.append(index)
		elif external_components.has(component_id):
			external_indices.append(index)
		else:
			internal_indices.append(index)
	if pod_scope and not engine_indices.is_empty():
		last_error = "Pod loadouts cannot host engines; engines belong on the hull transom."
		return false
	for ordinal in range(engine_indices.size()):
		var index: int = engine_indices[ordinal]
		var placement := _place_engine(graph, template, context, str(loadout[index]), components.get(str(loadout[index]), {}), index + item_offset, ordinal, engine_indices.size(), placed, data)
		if placement.is_empty():
			return false
		placements[index] = placement
	for index in internal_indices:
		var component: Dictionary = components.get(str(loadout[index]), {})
		var category := str(component.get("category", ""))
		var preferred_x := _preferred_x_for_component(template, str(loadout[index]), category, station_xs)
		preferred_x = _loadout_x_override(raw_index_overrides, index, preferred_x)
		var placement := _place_internal(graph, context, component, str(loadout[index]), index + item_offset, preferred_x, placed, data, "internal", Vector3(1.0, 0.0, 0.0))
		if placement.is_empty():
			return false
		placements[index] = placement
	for index in through_indices:
		var component: Dictionary = components.get(str(loadout[index]), {})
		var category := str(component.get("category", ""))
		var fraction := float(protrusion_fractions.get(str(loadout[index]), protrusion_fractions.get(category, 0.36)))
		var preferred_x := _preferred_x_for_component(template, str(loadout[index]), category, station_xs)
		preferred_x = _loadout_x_override(raw_index_overrides, index, preferred_x)
		var placement := _place_top_surface(graph, context, component, str(loadout[index]), index + item_offset, preferred_x, placed, data, "through_hull", fraction)
		if placement.is_empty():
			return false
		placements[index] = placement
	for index in external_indices:
		var component: Dictionary = components.get(str(loadout[index]), {})
		var category := str(component.get("category", ""))
		var preferred_x := _preferred_x_for_component(template, str(loadout[index]), category, station_xs)
		preferred_x = _loadout_x_override(raw_index_overrides, index, preferred_x)
		var placement := _place_top_surface(graph, context, component, str(loadout[index]), index + item_offset, preferred_x, placed, data, "external", 0.0)
		if placement.is_empty():
			return false
		placements[index] = placement
	for index in armor_indices:
		var component: Dictionary = components.get(str(loadout[index]), {})
		var preferred_x := _preferred_x_for_component(template, str(loadout[index]), "armor", station_xs)
		preferred_x = _loadout_x_override(raw_index_overrides, index, preferred_x)
		var placement := _place_internal(graph, context, component, str(loadout[index]), index + item_offset, preferred_x, placed, data, "armor", Vector3(0.0, 1.0, 0.0))
		if placement.is_empty():
			return false
		placements[index] = placement
	for index in range(loadout.size()):
		var placement: Dictionary = placements.get(index, {})
		if placement.is_empty():
			last_error = "Missing placement for loadout entry %d." % (index + item_offset)
			return false
		var host_type := str(placement.get("host_type", "node"))
		var host_id := str(placement.get("host_id", ""))
		var site_id := str(placement.get("site_id", ""))
		var normal: Vector3 = placement.get("normal", Vector3.RIGHT)
		var module_id := "m%03d" % (index + item_offset + 1)
		var module: Dictionary = graph.add_module_on_host(host_type, host_id, str(loadout[index]), normal, site_id, "", module_id)
		if module.is_empty():
			last_error = "Could not add module %s." % module_id
			return false
	return true

static func _place_engine(graph, template: Dictionary, context: Dictionary, component_id: String, component: Dictionary, loadout_index: int, engine_ordinal: int, engine_count: int, placed: Array[Dictionary], data: Dictionary) -> Dictionary:
	var stations: Array = context.get("stations", [])
	var z_center := float(context.get("z_center", 0.0))
	var stern: Dictionary = stations[0]
	var stern_x := float(stern["x"])
	var stern_w := float(stern["w"])
	var stern_h := float(stern["h"])
	var sizes := _component_sizes(component, data)
	var normal := Vector3(-1.0, 0.0, 0.0)
	var extent := ModuleMountSystemScript.extent_along_normal(sizes, normal)
	var half := ModuleMountSystemScript.oriented_half_extents(sizes, ModuleMountSystemScript.basis_for_forward(normal))
	var rules: Dictionary = data.get("exposure_rules", {})
	var fractions: Dictionary = rules.get("protrusion_fraction", {})
	var fraction := float(fractions.get(component_id, fractions.get("engine", 0.36)))
	var protrusion := extent * fraction
	var z_limit := maxf(stern_w - SHELL_MARGIN - half.z, 0.0)
	var z := 0.0 if engine_count <= 1 else lerpf(-z_limit, z_limit, float(engine_ordinal) / float(engine_count - 1))
	if half.y > stern_h - SHELL_MARGIN + EPSILON:
		return _fail("Engine %s does not fit inside the stern cross-section." % component_id)
	var origin := Vector3(stern_x, 0.0, _offset_z(z, z_center))
	var center := origin + normal * (protrusion - extent * 0.5)
	var aabb := _aabb_for(center, half)
	if _overlaps_any(aabb, placed):
		return _fail("Engine %s overlaps another installed module." % component_id)
	placed.append(aabb)
	var site_names = template.get("engine_sites", [])
	var site_id := "stern_engine_%d" % engine_ordinal
	if site_names is Array and engine_ordinal < (site_names as Array).size():
		site_id = str((site_names as Array)[engine_ordinal])
	var site := {
		"id": site_id,
		"port_type": ModuleMountSystemScript._required_host_port_type(component, data),
		"world_position": SkeletonGraphScript.vector_to_array(origin),
		"normal": SkeletonGraphScript.vector_to_array(normal),
		"exposure": "through_hull",
		"surface": "stern",
		"protrusion_fraction": fraction,
		"reference_site": site_id,
	}
	_append_site(graph, "panel", str(context.get("stern_panel", "")), site)
	return {"host_type": "panel", "host_id": str(context.get("stern_panel", "")), "site_id": site_id, "normal": normal, "center": center, "aabb": aabb}

static func _place_internal(graph, context: Dictionary, component: Dictionary, component_id: String, loadout_index: int, preferred_x: float, placed: Array[Dictionary], data: Dictionary, exposure: String, normal: Vector3) -> Dictionary:
	var z_center := float(context.get("z_center", 0.0))
	var station_xs: Array = context.get("station_xs", [])
	var station_ws: Array = context.get("station_ws", [])
	var station_hs: Array = context.get("station_hs", [])
	var sizes := _component_sizes(component, data)
	var extent := ModuleMountSystemScript.extent_along_normal(sizes, normal)
	var half := ModuleMountSystemScript.oriented_half_extents(sizes, ModuleMountSystemScript.basis_for_forward(normal))
	var candidate_xs := _x_candidates(station_xs, preferred_x)
	var z_fractions := [0.0, -0.35, 0.35, -0.65, 0.65]
	var y_fractions := [0.0] if exposure == "armor" else [0.0, -0.35, 0.35]
	for x in candidate_xs:
		var x_min := float(x) - half.x
		var x_max := float(x) + half.x
		if x_min < float(station_xs[0]) + SHELL_MARGIN or x_max > float(station_xs[station_xs.size() - 1]) - SHELL_MARGIN:
			continue
		var range_limits := _range_interior(context, x_min, x_max)
		var limit_w := maxf(float(range_limits["w"]) - SHELL_MARGIN, 0.0)
		var limit_h := maxf(float(range_limits["h"]) - SHELL_MARGIN, 0.0)
		for yf in y_fractions:
			var center_y := (limit_h - half.y) if exposure == "armor" else float(yf) * limit_h
			if center_y + half.y > limit_h + EPSILON or center_y - half.y < -limit_h - EPSILON:
				continue
			for zf in z_fractions:
				var local_z := float(zf) * limit_w
				if absf(local_z) + half.z > limit_w + EPSILON:
					continue
				var center := Vector3(float(x), center_y, _offset_z(local_z, z_center))
				var aabb := _aabb_for(center, half)
				if _overlaps_any(aabb, placed):
					continue
				var anchor := center - normal * (extent * 0.5)
				var host_id := _nearest_internal_host(graph, context, center)
				if host_id.is_empty():
					continue
				var site_id := "%s_site_%02d" % [exposure, loadout_index]
				var site := {
					"id": site_id,
					"port_type": ModuleMountSystemScript._required_host_port_type(component, data),
					"world_position": SkeletonGraphScript.vector_to_array(anchor),
					"normal": SkeletonGraphScript.vector_to_array(normal),
					"exposure": exposure,
					"surface": "under_skin" if exposure == "armor" else "interior",
					"reference_site": site_id,
				}
				_append_site(graph, "node", host_id, site)
				placed.append(aabb)
				return {"host_type": "node", "host_id": host_id, "site_id": site_id, "normal": normal, "center": center, "aabb": aabb}
	return _fail("Could not fit %s inside the %s hull interior." % [component_id, exposure])

static func _place_top_surface(graph, context: Dictionary, component: Dictionary, component_id: String, loadout_index: int, preferred_x: float, placed: Array[Dictionary], data: Dictionary, exposure: String, protrusion_fraction: float) -> Dictionary:
	var z_center := float(context.get("z_center", 0.0))
	var station_xs: Array = context.get("station_xs", [])
	var station_ws: Array = context.get("station_ws", [])
	var station_hs: Array = context.get("station_hs", [])
	var top_panels: Array = context.get("top_panels", [])
	var sizes := _component_sizes(component, data)
	var normal := Vector3(0.0, 1.0, 0.0)
	var extent := ModuleMountSystemScript.extent_along_normal(sizes, normal)
	var half := ModuleMountSystemScript.oriented_half_extents(sizes, ModuleMountSystemScript.basis_for_forward(normal))
	var candidates: Array[Dictionary] = []
	for interval in range(station_xs.size() - 1):
		var x0 := float(station_xs[interval])
		var x1 := float(station_xs[interval + 1])
		for t in [0.5, 0.3, 0.7, 0.15, 0.85]:
			candidates.append({"x": lerpf(x0, x1, float(t)), "panel": str(top_panels[interval])})
	candidates.sort_custom(func(first, second):
		var first_d := absf(float(first.get("x", 0.0)) - preferred_x)
		var second_d := absf(float(second.get("x", 0.0)) - preferred_x)
		if absf(first_d - second_d) > 0.0001:
			return first_d < second_d
		return float(first.get("x", 0.0)) < float(second.get("x", 0.0))
	)
	var z_fractions := [0.0, -0.35, 0.35, -0.65, 0.65]
	for raw_candidate in candidates:
		var candidate: Dictionary = raw_candidate
		var x := float(candidate.get("x", 0.0))
		var section := _section_at_x(station_xs, station_ws, station_hs, x)
		var surface_y := float(section["h"])
		var x_min := x - half.x
		var x_max := x + half.x
		if x_min < float(station_xs[0]) + SHELL_MARGIN or x_max > float(station_xs[station_xs.size() - 1]) - SHELL_MARGIN:
			continue
		var range_limits := _range_interior(context, x_min, x_max)
		var limit_w := maxf(float(range_limits["w"]) - SHELL_MARGIN, 0.0)
		var limit_h := maxf(float(range_limits["h"]) - SHELL_MARGIN, 0.0)
		var max_hull_h := _range_max_height(context, x_min, x_max)
		if exposure == "external" and surface_y < max_hull_h - 0.02:
			continue
		for zf in z_fractions:
			var z := float(zf) * maxf(float(section["w"]) - SHELL_MARGIN, 0.0)
			var origin := Vector3(x, surface_y, _offset_z(z, z_center))
			var center: Vector3
			if exposure == "through_hull":
				var protrusion := extent * clampf(protrusion_fraction, 0.0, 0.95)
				center = origin + normal * (protrusion - extent * 0.5)
			else:
				center = origin + normal * (extent * 0.5)
			var aabb := _aabb_for(center, half)
			if aabb.min.z - z_center < -limit_w - EPSILON or aabb.max.z - z_center > limit_w + EPSILON:
				continue
			if exposure == "through_hull":
				if aabb.min.y < -limit_h - EPSILON:
					continue
			elif aabb.min.y < surface_y - EPSILON:
				continue
			if _overlaps_any(aabb, placed):
				continue
			var panel_id := str(candidate.get("panel", ""))
			var site_id := "%s_site_%02d" % [exposure, loadout_index]
			var site := {
				"id": site_id,
				"port_type": ModuleMountSystemScript._required_host_port_type(component, data),
				"world_position": SkeletonGraphScript.vector_to_array(origin),
				"normal": SkeletonGraphScript.vector_to_array(normal),
				"exposure": exposure,
				"surface": "top",
				"reference_site": site_id,
			}
			if exposure == "through_hull":
				site["protrusion_fraction"] = protrusion_fraction
			_append_site(graph, "panel", panel_id, site)
			placed.append(aabb)
			return {"host_type": "panel", "host_id": panel_id, "site_id": site_id, "normal": normal, "center": center, "aabb": aabb}
	return _fail("Could not find a free top-surface site for %s." % component_id)

## Preferred station x for one component: an optional per-component or
## per-category template override wins over the built-in category preference,
## so a hull can steer reactors into a machinery section and crew/vent
## hardware into a hangar bay without post-hoc module surgery.
## Optional preferred station x for one loadout entry, so a stock design can
## split same-type parts (reactors, damage-control coordinators, command
## decks) across physically separate compartments.
static func _loadout_x_override(raw_overrides: Dictionary, loadout_index: int, fallback: float) -> float:
	for raw_key in raw_overrides.keys():
		if str(raw_key) != str(loadout_index):
			continue
		var raw_value = raw_overrides[raw_key]
		if raw_value is float or raw_value is int:
			return float(raw_value)
	return fallback

static func _preferred_x_for_component(template: Dictionary, component_id: String, category: String, station_xs: Array) -> float:
	var raw_overrides = template.get("preferred_x_overrides", {})
	if raw_overrides is Dictionary:
		var overrides: Dictionary = raw_overrides
		if overrides.has(component_id) and (overrides[component_id] is float or overrides[component_id] is int):
			return float(overrides[component_id])
		if overrides.has(category) and (overrides[category] is float or overrides[category] is int):
			return float(overrides[category])
	return _preferred_x_for(category, station_xs)

static func _preferred_x_for(category: String, station_xs: Array) -> float:
	if station_xs.is_empty():
		return 0.0
	var first_x := float(station_xs[0])
	var last_x := float(station_xs[station_xs.size() - 1])
	var center_x := (first_x + last_x) * 0.5
	var length := maxf(last_x - first_x, 0.1)
	match category:
		"engine":
			return first_x
		"fuel_tank":
			return first_x + length * 0.30
		"weapon":
			return center_x + length * 0.10
		"shield":
			return center_x - length * 0.15
		"armor":
			return center_x - length * 0.10
		_:
			return center_x

static func _rack_offset(section_half_width: float) -> float:
	return maxf(section_half_width * 0.35, 0.0)

static func _component_sizes(component: Dictionary, data: Dictionary) -> Vector3:
	return PartCatalogScript.dimensions_from_data(component.get("dimensions", {}), Vector3.ONE * MaterialLibraryScript.get_grid_unit(data))

static func _aabb_for(center: Vector3, half: Vector3) -> Dictionary:
	return {"min": center - half, "max": center + half}

static func _overlaps_any(candidate: Dictionary, placed: Array[Dictionary]) -> bool:
	for raw_entry in placed:
		if _aabb_overlaps(candidate, raw_entry, MIN_OVERLAP_MARGIN):
			return true
	return false

static func _aabb_overlaps(first: Dictionary, second: Dictionary, tolerance: float = 0.0) -> bool:
	var first_min: Vector3 = first.get("min", Vector3.ZERO)
	var first_max: Vector3 = first.get("max", Vector3.ZERO)
	var second_min: Vector3 = second.get("min", Vector3.ZERO)
	var second_max: Vector3 = second.get("max", Vector3.ZERO)
	return (
		first_min.x < second_max.x - tolerance and first_max.x > second_min.x + tolerance
		and first_min.y < second_max.y - tolerance and first_max.y > second_min.y + tolerance
		and first_min.z < second_max.z - tolerance and first_max.z > second_min.z + tolerance
	)

static func _x_candidates(station_xs: Array, preferred_x: float) -> Array[float]:
	var values: Array[float] = []
	for index in range(station_xs.size()):
		values.append(float(station_xs[index]))
		if index < station_xs.size() - 1:
			values.append((float(station_xs[index]) + float(station_xs[index + 1])) * 0.5)
	values.sort_custom(func(first, second):
		var first_d := absf(first - preferred_x)
		var second_d := absf(second - preferred_x)
		if absf(first_d - second_d) > 0.0001:
			return first_d < second_d
		return first < second
	)
	return values

static func _section_at_x(station_xs: Array, station_ws: Array, station_hs: Array, x: float) -> Dictionary:
	if station_xs.is_empty():
		return {"w": 0.0, "h": 0.0}
	if x <= float(station_xs[0]):
		return {"w": float(station_ws[0]), "h": float(station_hs[0])}
	var last_index := station_xs.size() - 1
	if x >= float(station_xs[last_index]):
		return {"w": float(station_ws[last_index]), "h": float(station_hs[last_index])}
	for index in range(station_xs.size() - 1):
		var x0 := float(station_xs[index])
		var x1 := float(station_xs[index + 1])
		if x < x0 or x > x1:
			continue
		var t := 0.0 if absf(x1 - x0) <= EPSILON else (x - x0) / (x1 - x0)
		return {
			"w": lerpf(float(station_ws[index]), float(station_ws[index + 1]), t),
			"h": lerpf(float(station_hs[index]), float(station_hs[index + 1]), t),
		}
	return {"w": float(station_ws[last_index]), "h": float(station_hs[last_index])}

static func _range_interior(context: Dictionary, x_min: float, x_max: float) -> Dictionary:
	var station_xs: Array = context.get("station_xs", [])
	var station_ws: Array = context.get("station_ws", [])
	var station_hs: Array = context.get("station_hs", [])
	if station_xs.is_empty():
		return {"w": 0.0, "h": 0.0}
	var samples: Array[float] = [x_min, x_max, (x_min + x_max) * 0.5]
	for x in station_xs:
		var xv := float(x)
		if xv > x_min and xv < x_max:
			samples.append(xv)
	var min_w := INF
	var min_h := INF
	for sample in samples:
		var section := _section_at_x(station_xs, station_ws, station_hs, sample)
		min_w = minf(min_w, float(section["w"]))
		min_h = minf(min_h, float(section["h"]))
	return {"w": min_w, "h": min_h}

static func _range_max_height(context: Dictionary, x_min: float, x_max: float) -> float:
	var station_xs: Array = context.get("station_xs", [])
	var station_ws: Array = context.get("station_ws", [])
	var station_hs: Array = context.get("station_hs", [])
	var samples: Array[float] = [x_min, x_max, (x_min + x_max) * 0.5]
	for x in station_xs:
		var xv := float(x)
		if xv > x_min and xv < x_max:
			samples.append(xv)
	var max_h := 0.0
	for sample in samples:
		var section := _section_at_x(station_xs, station_ws, station_hs, sample)
		max_h = maxf(max_h, float(section["h"]))
	return max_h

static func _nearest_internal_host(graph, context: Dictionary, point: Vector3) -> String:
	var hosts: Array = context.get("internal_hosts", [])
	var cached: Dictionary = context.get("host_positions", {}) if context.get("host_positions", {}) is Dictionary else {}
	var best_id := ""
	var best_distance := INF
	for raw_host in hosts:
		var host_id := str(raw_host)
		var position: Vector3
		if cached.has(host_id):
			position = cached[host_id]
		else:
			var node: Dictionary = graph.get_node(host_id)
			if node.is_empty():
				continue
			position = SkeletonGraphScript.array_to_vector(node.get("pos", []))
		var distance := position.distance_to(point)
		if distance < best_distance - EPSILON or (absf(distance - best_distance) <= EPSILON and host_id < best_id):
			best_distance = distance
			best_id = host_id
	return best_id

static func _connect_to_nearest_host(graph, node_id: String, stations: Array, min_edge: float, max_edge: float, edge_counter: Dictionary, material: String, girder: String) -> void:
	var best_key := ""
	var best_distance := INF
	for raw_station in stations:
		var station: Dictionary = raw_station
		for key in ["top_port", "top_stbd", "bot_port", "bot_stbd", "keel"]:
			var candidate_id := str(station.get(key, ""))
			if candidate_id.is_empty() or candidate_id == node_id:
				continue
			var length: float = graph.edge_length_for_nodes(node_id, candidate_id)
			if length < min_edge - 0.0001 or length > max_edge + 0.0001:
				continue
			if length < best_distance - EPSILON:
				best_distance = length
				best_key = candidate_id
	if not best_key.is_empty():
		_add_edge_if_long_enough(graph, node_id, best_key, material, girder, _next_edge_id(edge_counter), min_edge, max_edge)

static func _node_id(graph, position: Vector3, node_id: String, precision: int) -> String:
	var rounded := Vector3(
		SkeletonGraphScript.fixed_float(position.x, precision),
		SkeletonGraphScript.fixed_float(position.y, precision),
		SkeletonGraphScript.fixed_float(position.z, precision)
	)
	var node: Dictionary = graph.add_node_exact(rounded, node_id)
	return str(node.get("id", "")) if not node.is_empty() else node_id

static func _next_edge_id(counter: Dictionary) -> String:
	counter["value"] = int(counter.get("value", 0)) + 1
	return "e%03d" % int(counter["value"])

static func _next_panel_id(counter: Dictionary) -> String:
	counter["value"] = int(counter.get("value", 0)) + 1
	return "p%03d" % int(counter["value"])

static func _add_edge(graph, first: String, second: String, material: String, girder: String, edge_id: String, min_edge: float, max_edge: float, label: String) -> Dictionary:
	if first.is_empty() or second.is_empty() or first == second:
		last_error = "Hull generator could not build %s (missing endpoint)." % label
		return {}
	var length: float = graph.edge_length_for_nodes(first, second)
	if length < min_edge - 0.0001 or length > max_edge + 0.0001:
		last_error = "Hull generator %s length %.3f is outside construction limits." % [label, length]
		return {}
	var edge: Dictionary = graph.add_edge(first, second, material, girder, edge_id)
	if edge.is_empty():
		last_error = "Hull generator could not build %s." % label
	return edge

static func _add_edge_if_long_enough(graph, first: String, second: String, material: String, girder: String, edge_id: String, min_edge: float, max_edge: float) -> Dictionary:
	if first.is_empty() or second.is_empty() or first == second:
		return {}
	var length: float = graph.edge_length_for_nodes(first, second)
	if length < min_edge - 0.0001 or length > max_edge + 0.0001:
		return {}
	return graph.add_edge(first, second, material, girder, edge_id)

static func _edge_between(graph, first: String, second: String) -> String:
	for raw_edge in graph.edges:
		var edge: Dictionary = raw_edge
		var a := str(edge.get("a", ""))
		var b := str(edge.get("b", ""))
		if (a == first and b == second) or (a == second and b == first):
			return str(edge.get("id", ""))
	return ""

static func _add_panel(graph, edge_id: String, face: String, material: String, thickness: float, panel_id: String, data: Dictionary) -> Dictionary:
	if edge_id.is_empty():
		last_error = "Hull generator could not plate an edge on %s." % face
		return {}
	var panel: Dictionary = graph.add_panel(edge_id, face, material, thickness, panel_id)
	if panel.is_empty():
		last_error = "Hull generator could not plate edge %s on %s." % [edge_id, face]
	return panel

static func _add_shell_panel(graph, edge_id: String, face: String, material: String, thickness: float, span: float, surface: String, panel_id: String, data: Dictionary) -> String:
	var panel := _add_panel(graph, edge_id, face, material, thickness, panel_id, data)
	if panel.is_empty():
		return ""
	panel["span"] = SkeletonGraphScript.fixed_float(maxf(span, 0.25), int(data.get("serialization_precision", 4)))
	panel["shell"] = true
	panel["surface"] = surface
	return panel_id

static func _append_site(graph, host_type: String, host_id: String, site: Dictionary) -> void:
	if host_id.is_empty():
		return
	var host: Dictionary = {}
	if host_type == "node":
		host = graph.get_node(host_id)
	elif host_type == "panel":
		for raw_panel in graph.panels:
			if raw_panel is Dictionary and str((raw_panel as Dictionary).get("id", "")) == host_id:
				host = raw_panel
				break
	if host.is_empty():
		return
	if not host.has("sites") or not (host.get("sites") is Array):
		host["sites"] = []
	(host.get("sites") as Array).append(site)

static func _index_set(raw) -> Dictionary:
	var result: Dictionary = {}
	if raw is Array:
		for entry in raw:
			if entry is float or entry is int:
				result[int(entry)] = true
	return result

static func _string_set(raw) -> Dictionary:
	var result: Dictionary = {}
	if raw is Array:
		for entry in raw:
			result[str(entry)] = true
	return result

static func _fail(message: String) -> Dictionary:
	last_error = message
	return {}
