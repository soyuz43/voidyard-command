class_name ROEComponent
extends RefCounted

signal stance_changed(stance: String)

var config: Dictionary = {}
var states: Dictionary = {}
var order: Array = []
var stance: String = "aggressive"
var phase: String = "idle"
var guard_anchor: Vector3 = Vector3.ZERO
var retaliation_target = null
var last_transition_reason: String = ""

func setup(roe_config: Dictionary, initial_stance: String = "") -> void:
	config = roe_config
	states = config.get("states", {})
	order = config.get("order", states.keys())
	var default_stance := str(config.get("default_stance", "aggressive"))
	stance = initial_stance if states.has(initial_stance) else default_stance
	if not states.has(stance) and not order.is_empty():
		stance = str(order[0])
	phase = "idle"
	retaliation_target = null

func set_stance(next_stance: String, reason: String = "command") -> bool:
	if not states.has(next_stance):
		return false
	var changed := next_stance != stance
	stance = next_stance
	phase = "idle"
	retaliation_target = null
	last_transition_reason = reason
	if changed:
		stance_changed.emit(stance)
	return changed

func set_guard_anchor(point: Vector3) -> void:
	guard_anchor = Vector3(point.x, point.y, point.z)

func on_damaged(attacker) -> void:
	if attacker == null or not is_instance_valid(attacker):
		return
	if is_retaliate_only():
		retaliation_target = attacker
		phase = "retaliating"
		last_transition_reason = "damaged"

func get_retaliation_target():
	if retaliation_target != null and is_instance_valid(retaliation_target):
		return retaliation_target
	retaliation_target = null
	if is_retaliate_only() and phase == "retaliating":
		phase = "idle"
	return null

func clear_retaliation() -> void:
	retaliation_target = null
	if phase == "retaliating":
		phase = "idle"

func mark_engaging(value: bool) -> void:
	if is_retaliate_only() and phase == "retaliating":
		return
	phase = "engaging" if value else "idle"

func current_state() -> Dictionary:
	return states.get(stance, {})

func stance_label() -> String:
	return str(current_state().get("label", stance.capitalize()))

func can_fire() -> bool:
	return bool(current_state().get("can_fire", false))

func is_retaliate_only() -> bool:
	return bool(current_state().get("retaliate_only", false))

func can_auto_acquire(context: String) -> bool:
	if not can_fire():
		return false
	if is_retaliate_only() and get_retaliation_target() == null:
		return false
	return bool(current_state().get("scan_%s" % context, false))

func acquire_range_multiplier(context: String) -> float:
	if not can_auto_acquire(context):
		return 0.0
	return maxf(float(current_state().get("acquire_range_multiplier", 0.0)), 0.0)

func can_pursue(context: String) -> bool:
	if not can_fire():
		return false
	if is_retaliate_only() and get_retaliation_target() == null:
		return false
	return bool(current_state().get("pursue_%s" % context, false))

func pursuit_radius(context: String) -> float:
	match context:
		"guard":
			return maxf(float(current_state().get("guard_pursuit_radius", 0.0)), 0.0)
		"attack_move":
			return maxf(float(current_state().get("attack_move_pursuit_radius", 0.0)), 0.0)
		"idle":
			return maxf(float(current_state().get("idle_leash_radius", 0.0)), 0.0)
		_:
			return 0.0

func get_debug_state() -> Dictionary:
	return {
		"stance": stance,
		"label": stance_label(),
		"phase": phase,
		"reason": last_transition_reason,
		"guard_anchor": guard_anchor,
		"retaliation_target": retaliation_target
	}
