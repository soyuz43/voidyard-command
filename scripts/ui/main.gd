extends Node

const ShipyardScreenScript = preload("res://scripts/ui/shipyard_screen.gd")
const BattleScreenScript = preload("res://scripts/ui/battle_screen.gd")

var _current_screen: Control = null
var _theme: Theme = null

func _ready() -> void:
	get_tree().paused = false
	_theme = UiKit.make_theme()
	get_tree().root.theme = _theme
	_show_shipyard()

func _show_shipyard() -> void:
	get_tree().paused = false
	var screen = ShipyardScreenScript.new()
	screen.battle_requested.connect(_on_battle_requested)
	_set_screen(screen)

func _on_battle_requested(design: ShipDesign) -> void:
	_show_battle(design)

func _show_battle(design: ShipDesign) -> void:
	get_tree().paused = false
	GameState.set_battle_design(design)
	var screen = BattleScreenScript.new()
	screen.shipyard_requested.connect(_show_shipyard)
	screen.restart_requested.connect(_show_battle)
	_set_screen(screen)

func _set_screen(screen: Control) -> void:
	if is_instance_valid(_current_screen):
		_current_screen.queue_free()
	_current_screen = screen
	screen.theme = _theme
	add_child(screen)
