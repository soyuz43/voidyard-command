class_name BlueprintDocument
extends ShipDesign

static func from_document_dict(data: Dictionary, config: Dictionary = {}) -> BlueprintDocument:
	var base := ShipDesign.from_dict(data, config)
	var document := BlueprintDocument.new()
	document.version = base.version
	document.design_id = base.design_id
	document.name = base.name
	document.hull_id = base.hull_id
	document.hull_class = base.hull_class
	document.grid_unit = base.grid_unit
	document.nodes = base.nodes.duplicate(true)
	document.edges = base.edges.duplicate(true)
	document.panels = base.panels.duplicate(true)
	document.modules = base.modules.duplicate(true)
	document.links = base.links.duplicate(true)
	document.fatigue = base.fatigue.duplicate(true)
	document.volumetric = base.volumetric
	document.hull_template = base.hull_template
	document.assignments = base.assignments.duplicate(true)
	document.load_error = base.load_error
	return document
