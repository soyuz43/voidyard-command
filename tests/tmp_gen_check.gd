extends SceneTree
const Gen = preload("res://scripts/shipbuilding/hull_template_generator.gd")
const Compiler = preload("res://scripts/shipbuilding/blueprint_compiler.gd")

func _initialize() -> void:
	print("START")
	for hull_id in ["kestrel_corvette", "bastion_frigate", "leviathan_destroyer"]:
		Gen.last_error = ""
		var bp: Dictionary = Gen.generate_blueprint(hull_id)
		print("HULL ", hull_id, " err=", Gen.last_error, " empty=", bp.is_empty())
		if bp.is_empty():
			continue
		print("  nodes=", bp.get("nodes", []).size(), " edges=", bp.get("edges", []).size(), " panels=", bp.get("panels", []).size(), " modules=", bp.get("modules", []).size(), " links=", bp.get("links", []).size())
		var compiled: Dictionary = Compiler.compile(bp)
		print("  compile ok=", compiled.get("ok"), " errors=", compiled.get("errors"), " warnings=", compiled.get("warnings"))
		print("  stats mass=", compiled.get("stats", {}).get("mass"), " cost=", compiled.get("stats", {}).get("cost"), " dv=", compiled.get("stats", {}).get("delta_v"))
	quit()
