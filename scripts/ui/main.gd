extends Node

const ShipyardScreenScript = preload("res://scripts/ui/shipyard_screen.gd")
const BattleScreenScript = preload("res://scripts/ui/battle_screen.gd")
const DesignLibraryScreenScript = preload("res://scripts/ui/design_library_screen.gd")
const FleetRosterScreenScript = preload("res://scripts/ui/fleet_roster_screen.gd")
const DeployScreenScript = preload("res://scripts/ui/deploy_screen.gd")
const MainMenuScreenScript = preload("res://scripts/ui/main_menu_screen.gd")
const TestSortieScreenScript = preload("res://scripts/ui/test_sortie_screen.gd")

var _current_screen: Control = null
var _theme: Theme = null
var _menu_screen: MainMenuScreen = null
var _deploy_return_fleet_id: String = ""
var _library_return_target: String = "menu"
var _test_sortie_back_target: String = "menu"
var _test_sortie_back_design_id: String = ""

func _ready() -> void:
	get_tree().paused = false
	_theme = UiKit.make_theme()
	get_tree().root.theme = _theme
	_show_shipyard(false)
	_build_menu()
	_menu_screen.visible = true
	_menu_screen.refresh_summary()

func _build_menu() -> void:
	_menu_screen = MainMenuScreen.new()
	_menu_screen.theme = _theme
	_menu_screen.z_index = 100
	add_child(_menu_screen)
	_menu_screen.shipyard_requested.connect(_on_menu_shipyard)
	_menu_screen.library_requested.connect(_on_menu_library)
	_menu_screen.fleets_requested.connect(_on_menu_fleets)
	_menu_screen.deploy_requested.connect(_on_menu_deploy)
	_menu_screen.quick_battle_requested.connect(_on_menu_quick_battle)
	_menu_screen.test_sortie_requested.connect(_on_menu_test_sortie)
	_menu_screen.scenario_requested.connect(_on_menu_scenario)
	_menu_screen.quit_requested.connect(_on_menu_quit)

func _hide_menu() -> void:
	if _menu_screen != null:
		_menu_screen.visible = false

func _show_main_menu() -> void:
	get_tree().paused = false
	if is_instance_valid(_current_screen):
		_current_screen.queue_free()
		_current_screen = null
	if _menu_screen != null:
		_menu_screen.visible = true
		_menu_screen.refresh_summary()
		_menu_screen.move_to_front()

func _on_menu_shipyard() -> void:
	if is_instance_valid(_current_screen) and _current_screen.has_method("_on_battle_pressed") and _current_screen.has_method("_on_menu_pressed"):
		_hide_menu()
		return
	_show_shipyard()

func _on_menu_library() -> void:
	_show_library("menu")

func _on_menu_fleets() -> void:
	_show_fleet_roster()

func _on_menu_deploy() -> void:
	_show_deploy("", false, true)

func _on_menu_quick_battle() -> void:
	var config := RosterStore.get_quick_battle_config()
	if bool(config.get("ok", false)):
		_show_battle_config(config)

func _on_menu_scenario() -> void:
	var config: Dictionary = RosterStore.build_scenario_battle_config("hold_the_line")
	if bool(config.get("ok", false)):
		_show_battle_config(config)

func _on_menu_test_sortie() -> void:
	_test_sortie_back_target = "menu"
	_test_sortie_back_design_id = ""
	_show_test_sortie("")

func _on_menu_quit() -> void:
	get_tree().quit()

func _show_shipyard(show_menu_after: bool = false, open_design_id: String = "") -> void:
	get_tree().paused = false
	var screen = ShipyardScreenScript.new()
	screen.battle_requested.connect(_on_battle_requested)
	screen.test_sortie_requested.connect(_on_shipyard_test_sortie_requested)
	screen.menu_requested.connect(_show_main_menu)
	screen.library_requested.connect(_on_shipyard_library_requested)
	_set_screen(screen)
	if not open_design_id.is_empty():
		screen.open_design(open_design_id)
	if show_menu_after:
		_show_main_menu()

func _on_shipyard_library_requested() -> void:
	_show_library("shipyard")

func _on_shipyard_test_sortie_requested(design_id: String) -> void:
	_test_sortie_back_target = "shipyard"
	_test_sortie_back_design_id = design_id
	_show_test_sortie(design_id)

func _on_library_test_sortie_requested(design_id: String) -> void:
	_test_sortie_back_target = "library"
	_test_sortie_back_design_id = design_id
	_show_test_sortie(design_id)

func _show_test_sortie(player_design_id: String = "") -> void:
	get_tree().paused = false
	var screen = TestSortieScreenScript.new()
	screen.configure(player_design_id)
	screen.launch_requested.connect(_show_battle_config)
	screen.back_requested.connect(_on_test_sortie_back_requested)
	_set_screen(screen)

func _on_test_sortie_back_requested() -> void:
	match _test_sortie_back_target:
		"shipyard":
			_show_shipyard(false, _test_sortie_back_design_id)
		"library":
			_show_library(_library_return_target)
		_:
			_show_main_menu()

func _show_library(return_target: String = "menu") -> void:
	get_tree().paused = false
	_library_return_target = return_target
	var screen = DesignLibraryScreenScript.new()
	screen.edit_design_requested.connect(_on_library_edit_requested)
	screen.test_sortie_requested.connect(_on_library_test_sortie_requested)
	screen.close_requested.connect(func():
		if _library_return_target == "shipyard":
			_show_shipyard()
		else:
			_show_main_menu()
	)
	_set_screen(screen)

func _on_library_edit_requested(design_id: String) -> void:
	_show_shipyard(false, design_id)

func _show_fleet_roster(fleet_id: String = "") -> void:
	get_tree().paused = false
	var screen = FleetRosterScreenScript.new()
	screen.deploy_requested.connect(_on_fleet_deploy_requested)
	screen.back_requested.connect(_show_main_menu)
	_set_screen(screen)
	if not fleet_id.is_empty():
		screen.open_fleet(fleet_id)

func _on_fleet_deploy_requested(fleet_id: String) -> void:
	_show_deploy(fleet_id, true, false, "", fleet_id)

func _show_deploy(player_fleet_id: String = "", lock_player: bool = false, show_quick_battle: bool = false, enemy_fleet_id: String = "", return_fleet_id: String = "") -> void:
	get_tree().paused = false
	_deploy_return_fleet_id = return_fleet_id
	var screen = DeployScreenScript.new()
	screen.configure(player_fleet_id, lock_player, show_quick_battle, enemy_fleet_id)
	screen.launch_requested.connect(_show_battle_config)
	screen.back_requested.connect(_on_deploy_back_requested)
	_set_screen(screen)

func _on_deploy_back_requested() -> void:
	if not _deploy_return_fleet_id.is_empty():
		var return_id := _deploy_return_fleet_id
		_deploy_return_fleet_id = ""
		_show_fleet_roster(return_id)
	else:
		_show_main_menu()

func _show_battle_config(config: Dictionary) -> void:
	get_tree().paused = false
	if not bool(config.get("ok", false)):
		_show_main_menu()
		return
	var screen = BattleScreenScript.new()
	screen.shipyard_requested.connect(_show_shipyard)
	screen.restart_requested.connect(_show_battle)
	screen.rematch_requested.connect(_show_battle_config)
	screen.change_enemy_requested.connect(_on_battle_change_enemy_requested)
	screen.test_sortie_requested.connect(_on_battle_test_sortie_requested)
	screen.edit_design_requested.connect(_on_battle_edit_design_requested)
	screen.menu_requested.connect(_show_main_menu)
	screen.configure_battle(config)
	_set_screen(screen)

func _on_battle_requested(design: ShipDesign) -> void:
	_show_battle(design)

func _show_battle(design: ShipDesign) -> void:
	get_tree().paused = false
	GameState.set_battle_design(design)
	var config := RosterStore.build_legacy_trial_config(design)
	if bool(config.get("ok", false)):
		_show_battle_config(config)

func _on_battle_change_enemy_requested(player_fleet_id: String) -> void:
	if player_fleet_id.is_empty():
		_show_deploy("", false, false)
	else:
		_show_deploy(player_fleet_id, true, false)

func _on_battle_test_sortie_requested() -> void:
	var last_matchup := RosterStore.get_last_test_matchup()
	_show_test_sortie(str(last_matchup.get("player_design_id", "")))

func _on_battle_edit_design_requested(design_id: String) -> void:
	_show_shipyard(false, design_id)

func _set_screen(screen: Control) -> void:
	_hide_menu()
	if is_instance_valid(_current_screen):
		_current_screen.queue_free()
	_current_screen = screen
	screen.theme = _theme
	add_child(screen)
