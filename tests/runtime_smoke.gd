extends Node

const MainScene = preload("res://scenes/main.tscn")
const MountComponentScript = preload("res://scripts/combat/components/mount_component.gd")
const OrderQueueComponentScript = preload("res://scripts/combat/components/order_queue_component.gd")

var _checks: int = 0
var _failures: Array[String] = []

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var test_save_path := "res://.userdata/smoke_designs.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.userdata"))
	GameState.save_path = test_save_path
	GameState.designs.clear()
	var main = MainScene.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._current_screen != null and main._current_screen.has_method("_on_battle_pressed"), "Main opens the shipyard.")
	_check(Catalog.hull_order.size() == 3, "Catalog autoload loaded three hulls.")
	_check(Catalog.components.size() == 20, "Catalog autoload loaded twenty modules.")
	var shipyard = main._current_screen
	_check(shipyard._design != null, "Shipyard selects a starting design.")
	shipyard._select_hull("bastion_frigate")
	await get_tree().process_frame
	_check(shipyard._selected_hull_id == "bastion_frigate", "Hull switching updates the shipyard.")
	_check(shipyard._slot_options.size() == 14, "Bastion exposes fourteen module slots.")

	var option: OptionButton = shipyard._slot_options.get("weapon_0")
	var rail_index := _find_option_index(option, "rail_cannon")
	_check(rail_index > 0, "Rail Cannon is available to weapon slots.")
	if rail_index > 0:
		option.select(rail_index)
		option.item_selected.emit(rail_index)
		await get_tree().process_frame
	_check(str(shipyard._design.assignments.get("weapon_0", "")) == "rail_cannon", "Slot edit updates the design.")
	_check(int(shipyard._stats.get("weapon_count", 0)) == 4, "Slot edit recalculates combat stats.")
	_check(not bool(shipyard._validation.get("valid", true)), "Power deficit invalidates the edited blueprint.")
	_check(shipyard._test_button.disabled, "Battle Test disables for an invalid blueprint.")

	var pulse_index := _find_option_index(option, "pulse_laser")
	if pulse_index > 0:
		option.select(pulse_index)
		option.item_selected.emit(pulse_index)
		await get_tree().process_frame
	_check(bool(shipyard._validation.get("valid", false)), "Restoring the pulse laser makes the blueprint valid.")
	_check(not shipyard._test_button.disabled, "Battle Test enables for a valid blueprint.")

	shipyard._name_edit.text = "Persisted Bastion"
	shipyard._on_name_changed("Persisted Bastion")
	shipyard._on_save_pressed()
	_check(GameState.designs.has("bastion_frigate"), "Shipyard Save stores the current blueprint.")
	_check(FileAccess.file_exists(test_save_path), "Shipyard Save writes the JSON file.")
	var expected_assignments: Dictionary = shipyard._design.assignments.duplicate(true)
	GameState.designs.clear()
	GameState._load_saved_designs()
	var loaded_design = GameState.get_design_for_hull("bastion_frigate")
	_check(loaded_design.name == "Persisted Bastion", "Saved design name persists through reload.")
	_check(loaded_design.assignments == expected_assignments, "Saved module assignments persist through reload.")
	shipyard._on_reset_pressed()
	_check(not GameState.designs.has("bastion_frigate"), "Shipyard Reset clears the saved blueprint.")
	_check(shipyard._design.name == "Bastion Line Cruiser", "Shipyard Reset restores the stock design.")
	_check(not shipyard._test_button.disabled, "Reset stock blueprint is battle-ready.")
	_check(shipyard._design.assignments == shipyard._stats.get("assignments", {}), "Reset stock blueprint has valid assignments.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save_path))
	GameState.save_path = GameState.SAVE_PATH

	main._show_battle(shipyard._design.duplicate_design())
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	_check(battle != null and battle.has_method("_toggle_pause"), "Main switches to the battle screen.")
	_check(battle._player_ships.size() == 2 and battle._enemy_ships.size() == 2, "Battle spawns a 2v2 trial.")
	_check(battle._camera != null, "Battle creates the tactical camera.")
	_check(battle._selection_box != null, "Battle creates the selection overlay.")
	var trial_design: ShipDesign = battle._player_design.duplicate_design()

	var mover: ShipController = battle._player_ships[0]
	var start_position := mover.global_position
	mover.issue_move(start_position + Vector3(0.0, 0.0, -5.0))
	for index in range(20):
		await get_tree().process_frame
	_check(mover.global_position.distance_to(start_position) > 0.5, "Ship follows a move order.")

	var selection: Array[ShipController] = [battle._player_ships[0], battle._player_ships[1]]
	battle._set_selection(selection)
	_check(battle._selected_ships.size() == 2, "Selection tracks two friendly ships.")

	battle._toggle_pause()
	_check(get_tree().paused, "Pause toggles the scene tree.")
	battle._toggle_pause()
	_check(not get_tree().paused, "Resume clears the scene tree pause.")

	for index in range(45):
		await get_tree().process_frame

	for enemy in battle._enemy_ships.duplicate():
		if is_instance_valid(enemy) and enemy.alive:
			enemy.apply_damage(999999.0)
	for index in range(4):
		await get_tree().process_frame
	_check(battle._finished, "Battle finishes when all hostiles are destroyed.")
	_check(battle._result_overlay.visible, "Result overlay is visible after victory.")
	_check(battle._result_title.text == "VICTORY", "Victory title is shown.")

	battle._on_back_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._current_screen != null and main._current_screen.has_method("_on_battle_pressed"), "Battle returns to the shipyard.")

	await _run_tactical_scenarios(main, trial_design)

	_finish()

func _run_tactical_scenarios(main, trial_design: ShipDesign) -> void:
	await _scenario_turret_traversal(main, trial_design)
	await _scenario_flanking_differential(main, trial_design)
	await _scenario_formation_move(main, trial_design)
	await _scenario_queued_attack_move(main, trial_design)
	await _scenario_queued_move_sequence(main, trial_design)
	await _scenario_hold_fire(main, trial_design)
	await _scenario_cancel_last_order(main, trial_design)
	await _scenario_attack_move_los(main, trial_design)
	await _scenario_move_to_obstacle(main, trial_design)

func _open_paused_battle(main, design: ShipDesign):
	main._show_battle(design.duplicate_design())
	await get_tree().process_frame
	await get_tree().process_frame
	var battle = main._current_screen
	battle._toggle_pause()
	return battle

func _stage_ship(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	ship.global_position = point
	ship.rotation.y = yaw
	ship.velocity = Vector3.ZERO

func _park_ship(ship: ShipController, point: Vector3, yaw: float = 0.0) -> void:
	_stage_ship(ship, point, yaw)
	ship.max_speed = 0.0
	ship.sensor_range = 0.0
	ship.set_roe_stance("hold_fire")

func _scenario_turret_traversal(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	_check(battle != null and battle.has_method("advance_simulation"), "Tactical battle exposes manual fixed-tick stepping.")
	_check(battle._tick_rate == 60 and absf(battle._tick_delta - 1.0 / 60.0) < 0.0001, "Battle runs at a 60 Hz fixed simulation tick.")
	_check(battle._debug_overlay != null and battle._debug_button != null, "Battle creates the tactical debug overlay and toggle.")
	_check(battle._command_status_label != null and battle._roe_option != null and battle._formation_option != null, "Battle builds the command card with ROE and formation controls.")
	var tick_before: int = battle._simulation_tick
	await get_tree().process_frame
	await get_tree().process_frame
	_check(battle._simulation_tick == tick_before, "Paused frames do not advance the fixed simulation tick.")
	battle.advance_simulation(1.0 / 60.0)
	_check(battle._simulation_tick == tick_before + 1, "advance_simulation steps exactly one fixed tick per 1/60 second.")
	battle._toggle_debug_overlay()
	_check(battle._debug_enabled and battle._debug_overlay.debug_enabled and battle._debug_button.text.contains("ON"), "Debug toggle enables tactical debug visualization.")
	battle._debug_overlay.refresh()
	_check(battle._debug_overlay._debug_instance.visible, "Debug overlay renders firing arcs, shield arcs, and steering vectors when enabled.")
	battle._toggle_debug_overlay()
	_check(not battle._debug_enabled and not battle._debug_overlay.debug_enabled, "Debug toggle disables tactical debug visualization.")
	_check(not battle._debug_overlay._debug_instance.visible, "Debug overlay clears its geometry when disabled.")

	var player: ShipController = battle._player_ships[0]
	var target: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3.ZERO, 0.0)
	player.max_speed = 0.0
	player.sensor_range = 110.0
	player.set_roe_stance("aggressive")
	for mount in player.mount_components:
		mount.reset_tracking("test_setup")
		mount.current_yaw = 0.0
		mount.current_pitch = 0.0
	_park_ship(target, Vector3(30.0, 0.0, 0.0), PI)
	target.hull_hp = 40.0
	target.hull_max = 40.0
	target.hull_repair = 0.0
	target.defense.clear_shields()
	target._refresh_defense_mirror()
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[1], Vector3(-65.0, 0.0, -55.0))
	_check(absf(rad_to_deg(player.mount_components[0].current_yaw)) < 0.001, "Turreted mount begins at its rest yaw before target acquisition.")

	var states_observed := {"idle": true}
	for step in range(12):
		battle.advance_simulation(1.0 / 60.0)
		for mount in player.mount_components:
			states_observed[mount.state] = true
	var yaw_after_initial: float = rad_to_deg(player.mount_components[0].current_yaw)
	_check(yaw_after_initial > 5.0 and yaw_after_initial < 60.0, "Turret traverses gradually toward an off-bore target instead of snapping.")
	var shots_before := 0
	for mount in player.mount_components:
		shots_before += mount.total_shots
	_check(shots_before == 0 and target.alive, "Mounts hold fire while still traversing off-bore.")

	var max_yaw_deg := yaw_after_initial
	var ticks := 0
	while target.alive and ticks < 900:
		battle.advance_simulation(1.0 / 60.0)
		ticks += 1
		for mount in player.mount_components:
			states_observed[mount.state] = true
			max_yaw_deg = maxf(max_yaw_deg, rad_to_deg(mount.current_yaw))
	var total_shots := 0
	for mount in player.mount_components:
		total_shots += mount.total_shots
	_check(not target.alive, "Traversing turrets destroy an in-range target.")
	_check(total_shots > 0, "Turrets fire after completing traversal and acquisition.")
	_check(max_yaw_deg >= 85.0, "Turret yaw tracks the target across its firing arc.")
	_check(states_observed.has("idle") and states_observed.has("acquiring") and states_observed.has("tracking") and states_observed.has("firing") and states_observed.has("cooldown"), "Fire-control FSM visits Idle, Acquiring, Tracking, Firing, and Cooldown.")

func _scenario_flanking_differential(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var fore_ship: ShipController = battle._player_ships[0]
	var flank_ship: ShipController = battle._player_ships[1]
	fore_ship.rotation.y = 0.0
	flank_ship.rotation.y = 0.0
	var fore_before: float = float(fore_ship.defense.get_arc("fore").get("shield_hp", 0.0))
	var starboard_before: float = float(flank_ship.defense.get_arc("starboard").get("shield_hp", 0.0))
	var hull_before: float = fore_ship.hull_hp
	var fore_result: Dictionary = fore_ship.apply_damage(600.0, fore_ship.global_position, Vector3(0.0, 0.0, 1.0))
	var flank_result: Dictionary = flank_ship.apply_damage(600.0, flank_ship.global_position, Vector3(-1.0, 0.0, 0.0))
	_check(str(fore_result.get("arc", "")) == "fore", "Impact from dead ahead resolves against the fore defense arc.")
	_check(str(flank_result.get("arc", "")) == "starboard", "Impact from the starboard beam resolves against the starboard defense arc.")
	_check(float(flank_result.get("hull_damage", 0.0)) > float(fore_result.get("hull_damage", 0.0)), "Flank hits deal more hull damage than fore hits on an identical ship.")
	_check(float(flank_result.get("shield_absorbed", 0.0)) < float(fore_result.get("shield_absorbed", 0.0)), "Fore shields absorb more damage than flank shields.")
	_check(float(fore_ship.defense.get_arc("fore").get("shield_hp", 0.0)) < fore_before, "Fore shield arc loses charge when hit from the front.")
	_check(absf(float(fore_ship.defense.get_arc("aft").get("shield_hp", 0.0)) - float(fore_ship.defense.get_arc("aft").get("shield_max", 0.0))) < 0.001, "A fore hit leaves the aft shield arc untouched.")
	_check(float(flank_ship.defense.get_arc("starboard").get("shield_hp", 0.0)) < starboard_before and absf(float(flank_ship.defense.get_arc("port").get("shield_hp", 0.0)) - float(flank_ship.defense.get_arc("port").get("shield_max", 0.0))) < 0.001, "A starboard hit drains only the starboard shield arc.")
	_check(fore_ship.hull_hp < hull_before and fore_ship.alive, "Directional damage applies hull damage while the ship survives.")
	_check(fore_ship.shield_hp < fore_ship.shield_max and absf(fore_ship.shield_hp - fore_ship.defense.get_total_shield()) < 0.01, "Directional shield mirror stays consistent with arc totals.")

func _scenario_formation_move(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var ship_a: ShipController = battle._player_ships[0]
	var ship_b: ShipController = battle._player_ships[1]
	for ship in battle._player_ships:
		ship.set_roe_stance("hold_fire")
	_park_ship(battle._enemy_ships[0], Vector3(-65.0, 0.0, -50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))
	_stage_ship(ship_a, Vector3(-14.0, 0.0, 28.0), 0.0)
	_stage_ship(ship_b, Vector3(14.0, 0.0, 28.0), 0.0)
	var members: Array[ShipController] = [ship_a, ship_b]
	var destination := Vector3(0.0, 0.0, 10.0)
	battle._set_selection(members)
	battle._issue_group_ground_order(members, destination, false, false)
	var groups: Array = battle.get_formation_groups()
	_check(groups.size() == 1, "A group ground order creates one formation group.")
	if groups.is_empty():
		return
	var group = groups[0]
	var templates: Dictionary = battle.get_combat_config().get("formations", {}).get("templates", {})
	var template: Dictionary = templates.get(str(group.template_id), {})
	var expected_spacing := float(template.get("spacing", 0.0))
	var slot_distance: float = group.slot_target(0).distance_to(group.slot_target(1))
	_check(slot_distance >= expected_spacing - 0.001, "Formation slots keep the template spacing.")
	var formations_config: Dictionary = battle.get_combat_config().get("formations", {})
	var clearance := float(formations_config.get("footprint_clearance", 0.0))
	var dimensions: Dictionary = ship_a.hull.get("dimensions", {})
	_check(float(group.template.get("spacing", 0.0)) >= float(dimensions.get("width", 0.0)) + clearance - 0.001, "Formation columns clear the largest member hull width.")
	_check(float(group.template.get("row_spacing", 0.0)) >= float(dimensions.get("length", 0.0)) + clearance - 0.001, "Formation rows clear the largest member hull length.")
	battle.advance_simulation(1.0 / 60.0)
	_check(ship_a.formation.is_active() and ship_b.formation.is_active() and ship_a.formation.slot_index != ship_b.formation.slot_index, "Each member receives a distinct formation slot.")
	_check(ship_a.get_order_preview().size() == 1 and str(ship_a.get_order_preview()[0].get("label", "")) == "Move", "Formation members receive a move order.")
	_check(ship_a.get_waypoints().size() == 1, "Formation movement exposes waypoint feedback.")
	battle._refresh_hud()
	_check(battle._command_status_label.text.contains("FORMATION"), "Command card reports the active formation and slot.")
	battle.advance_simulation(0.6)
	_check(not group.arrived, "Formation is still en route during its move.")
	_check(absf(group.slot_target(0).distance_to(group.slot_target(1)) - slot_distance) < 0.001, "Slot spacing holds while the formation moves.")
	var mid_separation := ship_a.global_position.distance_to(ship_b.global_position)
	_check(mid_separation > 4.0, "Formation members do not collapse into each other mid-move.")
	_check(ship_a.global_position.distance_to(Vector3(-14.0, 0.0, 28.0)) > 0.5 and ship_b.global_position.distance_to(Vector3(14.0, 0.0, 28.0)) > 0.5, "Both formation members advance on their move order.")
	battle.advance_simulation(12.0)
	var offsets: Array[Vector3] = group.get_slot_offsets()
	var expected_a: Vector3 = destination + offsets[0]
	var expected_b: Vector3 = destination + offsets[1]
	_check(ship_a.global_position.distance_to(expected_a) < 3.0 and ship_b.global_position.distance_to(expected_b) < 3.0, "Formation members arrive at their assigned slots.")
	var final_separation := ship_a.global_position.distance_to(ship_b.global_position)
	_check(final_separation >= 5.0 and final_separation <= 11.5, "Formation settles with clean spacing and no stacking.")
	_check(ship_a.get_order_preview().is_empty() and ship_b.get_order_preview().is_empty(), "Formation move orders complete on arrival.")

func _scenario_queued_attack_move(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var dummy: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3(-52.0, 0.0, 48.0), 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 110.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, -50.0))
	_park_ship(dummy, Vector3(-30.0, 0.0, -42.0), PI)
	dummy.hull_hp = 25.0
	dummy.hull_max = 25.0
	dummy.hull_repair = 0.0
	dummy.defense.clear_shields()
	dummy._refresh_defense_mirror()
	_park_ship(battle._enemy_ships[1], Vector3(68.0, 0.0, -53.0))

	var waypoint := Vector3(-58.0, 0.0, 50.0)
	var destination := Vector3(-55.0, 0.0, 25.0)
	var selection: Array[ShipController] = [player]
	battle._set_selection(selection)
	player.issue_move(waypoint)
	player.issue_attack_move(destination, true)
	_check(player.get_order_preview().size() == 2, "Shift-queued move and attack-move both stay in the command queue.")
	_check(player.get_waypoints().size() == 2, "Queued orders expose two waypoint markers.")
	_check(str(player.get_order_preview()[1].get("type", "")) == "attack_move", "Shift-queue appends the attack-move behind the active move.")
	battle._refresh_hud()
	var card_text: String = battle._command_status_label.text
	_check(card_text.contains("QUEUED: 2") and card_text.contains("Attack-Move"), "Command card reflects the queued orders.")
	battle._debug_overlay.refresh()
	_check(battle._debug_overlay._order_instance.visible, "Waypoint markers render for selected ships with queued orders.")

	var saw_move := false
	var saw_attack_move := false
	var saw_engagement := false
	var dummy_destroyed := false
	var arrived := false
	for tick_index in range(900):
		battle.advance_simulation(1.0 / 60.0)
		var order_type: String = str(player.get_current_order().get("type", ""))
		if order_type == "move":
			saw_move = true
		elif order_type == "attack_move":
			saw_attack_move = true
			if dummy.alive and player.is_engaged_this_tick():
				saw_engagement = true
		if not dummy.alive:
			dummy_destroyed = true
		if dummy_destroyed and player.get_order_preview().is_empty():
			arrived = true
			break
	_check(saw_move, "Queued move order executes first.")
	_check(saw_attack_move, "Queued attack-move becomes active after the move completes.")
	_check(saw_engagement, "Attack-move scans for threats and engages an enemy along its route.")
	_check(dummy_destroyed, "Attack-move destroys the engaged threat.")
	_check(arrived and player.global_position.distance_to(destination) <= 3.0, "Attack-move resumes movement and reaches its destination after the threat is gone.")
	_check(player.get_order_preview().is_empty(), "Queued orders are consumed in sequence.")

func _scenario_queued_move_sequence(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var dummy: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3(0.0, 0.0, 30.0), 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 110.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, -50.0))
	_park_ship(dummy, Vector3(0.0, 0.0, 10.0), PI)
	dummy.hull_repair = 0.0
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))

	var waypoint := Vector3(0.0, 0.0, 20.0)
	var destination := Vector3(25.0, 0.0, 35.0)
	player.issue_move(waypoint)
	player.issue_move(destination, true)
	var preview := player.get_order_preview()
	_check(preview.size() == 2, "Two shift-queued move orders are stored.")
	var second_id := int(preview[1].get("id", 0)) if preview.size() == 2 else 0
	var second_started := false
	var finished := false
	for tick_index in range(720):
		battle.advance_simulation(1.0 / 60.0)
		var current_id := int(player.get_current_order().get("id", 0))
		if current_id == second_id and second_id != 0:
			second_started = true
		if player.get_order_preview().is_empty():
			finished = true
			break
	_check(second_started, "A queued second move starts after the first arrives even with a hostile in weapon range.")
	_check(finished and player.global_position.distance_to(destination) <= 2.5, "Queued move sequence reaches its final destination.")

func _scenario_hold_fire(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var target: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3.ZERO, 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 110.0
	_park_ship(target, Vector3(0.0, 0.0, -30.0), PI)
	target.hull_repair = 0.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, 50.0))
	var selection: Array[ShipController] = [player]
	battle._set_selection(selection)
	battle._apply_roe_stance("hold_fire")
	battle._refresh_hud()
	_check(player.get_roe_stance() == "hold_fire" and not player.roe.can_fire(), "Hold Fire command sets the selected ship's ROE stance.")
	_check(battle._command_status_label.text.contains("Hold Fire"), "Command card shows the Hold Fire stance.")
	_check(battle._roe_option.item_count == 5 and str(battle._roe_option.get_item_metadata(battle._roe_option.selected)) == "hold_fire", "Command card ROE selector follows the active stance.")
	battle.advance_simulation(2.0)
	var hold_shots := 0
	for mount in player.mount_components:
		hold_shots += mount.total_shots
	_check(hold_shots == 0, "Hold Fire prevents weapon release while enemies are in range.")
	_check(absf(target.shield_hp - target.shield_max) < 0.01 and absf(target.hull_hp - target.hull_max) < 0.01, "Hold Fire leaves an in-range enemy undamaged.")
	_check(player.global_position.distance_to(Vector3.ZERO) < 0.5, "Hold Fire ship remains stationary without pursuing.")
	battle._apply_roe_stance("aggressive")
	battle._refresh_hud()
	_check(player.get_roe_stance() == "aggressive" and player.roe.can_fire(), "Changing ROE back to Aggressive restores weapons free.")
	_check(battle._command_status_label.text.contains("Aggressive"), "Command card updates after the ROE change.")
	battle.advance_simulation(2.0)
	var free_shots := 0
	for mount in player.mount_components:
		free_shots += mount.total_shots
	_check(free_shots > 0, "Aggressive ROE resumes fire on the same target.")
	_check(target.shield_hp < target.shield_max - 0.5 or target.hull_hp < target.hull_max - 0.5, "Restored fire damages the target's directional defenses.")

func _scenario_cancel_last_order(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	_stage_ship(player, Vector3(0.0, 0.0, 40.0), 0.0)
	player.set_roe_stance("hold_fire")
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[0], Vector3(-65.0, 0.0, -50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))
	player.issue_move(Vector3(0.0, 0.0, 15.0))
	battle.advance_simulation(0.6)
	_check(player.velocity.length() > 0.1, "Ship builds velocity before testing queued-order cancellation.")
	var active_id := int(player.get_current_order().get("id", 0))
	player.issue_move(Vector3(0.0, 0.0, -10.0), true)
	player.cancel_last_order()
	_check(
		player.get_order_preview().size() == 1 and int(player.get_current_order().get("id", 0)) == active_id,
		"Canceling the last queued order preserves the active order."
	)
	_check(player.velocity.length() > 0.1, "Canceling a trailing queued order does not interrupt active movement.")
	var z_after_cancel := player.global_position.z
	battle.advance_simulation(0.4)
	_check(
		player.get_order_preview().size() == 1 and player.global_position.z < z_after_cancel - 0.1,
		"Active movement continues after canceling a queued follow-up order."
	)
	player.cancel_last_order()
	_check(player.get_order_preview().is_empty() and player.velocity.length() < 0.01, "Canceling the sole active order clears the queue and stops the ship.")

func _scenario_attack_move_los(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var target: ShipController = battle._enemy_ships[0]
	_stage_ship(player, Vector3(10.0, 0.0, 12.0), 0.0)
	player.set_roe_stance("aggressive")
	player.sensor_range = 60.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(target, Vector3(52.0, 0.0, 12.0), PI)
	target.hull_repair = 0.0
	_park_ship(battle._enemy_ships[1], Vector3(-65.0, 0.0, -50.0))
	_check(not battle.has_line_of_sight(player.global_position, target.global_position), "Obstacle blocks line of sight between staged ships.")
	var start_position := player.global_position
	var destination := Vector3(-10.0, 0.0, 12.0)
	player.issue_attack_move(destination)
	battle.advance_simulation(0.8)
	_check(player.global_position.distance_to(start_position) > 1.0, "Attack-move keeps advancing when the only threat is line-of-sight blocked.")
	var arrived := false
	for tick_index in range(720):
		battle.advance_simulation(1.0 / 60.0)
		if player.get_order_preview().is_empty() and player.global_position.distance_to(destination) <= 3.0:
			arrived = true
			break
	_check(
		arrived,
		"Attack-move reaches its destination instead of stalling on an unengageable blocked threat."
	)

func _scenario_move_to_obstacle(main, trial_design: ShipDesign) -> void:
	var battle = await _open_paused_battle(main, trial_design)
	var player: ShipController = battle._player_ships[0]
	var obstacles: Array[Dictionary] = battle.get_obstacles()
	var obstacle: Dictionary = obstacles[0]
	var obstacle_position: Vector3 = obstacle.get("position", Vector3.ZERO)
	var obstacle_radius := float(obstacle.get("radius", 0.0))
	_stage_ship(player, obstacle_position + Vector3(23.0, 0.0, 0.0), 0.0)
	player.set_roe_stance("hold_fire")
	player.sensor_range = 0.0
	_park_ship(battle._player_ships[1], Vector3(-65.0, 0.0, 50.0))
	_park_ship(battle._enemy_ships[0], Vector3(-65.0, 0.0, -50.0))
	_park_ship(battle._enemy_ships[1], Vector3(65.0, 0.0, -50.0))
	player.issue_move(obstacle_position)
	var order_position: Vector3 = player.get_current_order().get("position", obstacle_position)
	_check(order_position.distance_to(obstacle_position) >= obstacle_radius, "Move destinations inside an obstacle are projected to its edge.")
	battle.advance_simulation(10.0)
	_check(player.get_order_preview().is_empty(), "Move to an obstacle-projected destination completes.")
	_check(player.global_position.distance_to(obstacle_position) >= obstacle_radius, "Ship remains outside obstacle geometry after arrival.")

func _find_option_index(option: OptionButton, component_id: String) -> int:
	if option == null:
		return -1
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == component_id:
			return index
	return -1

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _finish() -> void:
	get_tree().paused = false
	if _failures.is_empty():
		print("RUNTIME SMOKE OK: %d checks passed." % _checks)
		get_tree().quit(0)
	else:
		for failure in _failures:
			print("FAIL: %s" % failure)
		print("RUNTIME SMOKE FAILED: %d of %d checks failed." % [_failures.size(), _checks])
		get_tree().quit(1)
