class_name OrderQueueComponent
extends RefCounted

const TYPE_MOVE := "move"
const TYPE_ATTACK := "attack"
const TYPE_ATTACK_MOVE := "attack_move"
const TYPE_GUARD := "guard"
const TYPE_STOP := "stop"
const TYPE_HOLD_POSITION := "hold_position"
const ORDER_TYPES := [TYPE_MOVE, TYPE_ATTACK, TYPE_ATTACK_MOVE, TYPE_GUARD, TYPE_STOP, TYPE_HOLD_POSITION]

var orders: Array[Dictionary] = []
var next_order_id: int = 1
var preempt_count: int = 0
var cancelled_count: int = 0
var completed_count: int = 0
var last_issued_tick: int = 0
var last_preempted_order: Dictionary = {}
var last_completed_order: Dictionary = {}
var last_instant_order: String = ""

func issue(order_type: String, params: Dictionary = {}, append: bool = false, tick: int = 0) -> Dictionary:
	if not ORDER_TYPES.has(order_type):
		return {}
	last_issued_tick = tick
	if order_type == TYPE_STOP:
		cancelled_count += orders.size()
		orders.clear()
		last_instant_order = TYPE_STOP
		return {}
	if not append:
		if not orders.is_empty():
			preempt_count += 1
			last_preempted_order = orders[0]
		cancelled_count += orders.size()
		orders.clear()
	var order: Dictionary = params.duplicate()
	order["id"] = next_order_id
	next_order_id += 1
	order["type"] = order_type
	order["issued_tick"] = tick
	order["status"] = "active" if orders.is_empty() else "queued"
	orders.append(order)
	return order

func current() -> Dictionary:
	if orders.is_empty():
		return {}
	return orders[0]

func current_type() -> String:
	if orders.is_empty():
		return ""
	return str(orders[0].get("type", ""))

func complete_current(tick: int = 0) -> Dictionary:
	if orders.is_empty():
		return {}
	var completed: Dictionary = orders.pop_front()
	completed["completed_tick"] = tick
	last_completed_order = completed
	completed_count += 1
	_refresh_statuses()
	return current()

func cancel_current() -> Dictionary:
	if orders.is_empty():
		return {}
	var cancelled: Dictionary = orders.pop_front()
	cancelled_count += 1
	last_preempted_order = cancelled
	_refresh_statuses()
	return current()

func cancel_last() -> Dictionary:
	if orders.is_empty():
		return {}
	var cancelled: Dictionary = orders.pop_back()
	cancelled_count += 1
	last_preempted_order = cancelled
	_refresh_statuses()
	return current()

func clear() -> void:
	cancelled_count += orders.size()
	orders.clear()

func size() -> int:
	return orders.size()

func is_empty() -> bool:
	return orders.is_empty()

func preview() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index in range(orders.size()):
		var order: Dictionary = orders[index]
		var entry := {
			"index": index,
			"id": int(order.get("id", 0)),
			"type": str(order.get("type", "")),
			"label": order_type_label(str(order.get("type", ""))),
			"status": str(order.get("status", "queued")),
			"issued_tick": int(order.get("issued_tick", 0)),
			"formation_id": int(order.get("formation_id", -1))
		}
		if order.has("position"):
			entry["position"] = order["position"]
		if order.has("target"):
			var target = order["target"]
			entry["target_id"] = target.get_instance_id() if target != null and is_instance_valid(target) else 0
		result.append(entry)
	return result

func waypoints() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for order in orders:
		var order_type := str(order.get("type", ""))
		if order.has("position"):
			result.append({
				"id": int(order.get("id", 0)),
				"type": order_type,
				"position": order["position"],
				"target": null
			})
		elif order_type == TYPE_ATTACK:
			var target = order.get("target")
			if target != null and is_instance_valid(target):
				result.append({
					"id": int(order.get("id", 0)),
					"type": order_type,
					"position": target.global_position,
					"target": target
				})
	return result

static func order_type_label(order_type: String) -> String:
	match order_type:
		TYPE_MOVE:
			return "Move"
		TYPE_ATTACK:
			return "Attack"
		TYPE_ATTACK_MOVE:
			return "Attack-Move"
		TYPE_GUARD:
			return "Guard"
		TYPE_STOP:
			return "Stop"
		TYPE_HOLD_POSITION:
			return "Hold Position"
		_:
			return order_type.capitalize()

## JSON-safe snapshot of queued position orders (additive helper; runtime orders
## keep Vector3 positions and live target/formation references in memory).
func serialize_orders() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for order in orders:
		if not order.has("position"):
			continue
		var point: Vector3 = order["position"]
		var entry: Dictionary = {}
		for key in order.keys():
			var k := str(key)
			if k == "position" or k == "target" or k == "formation":
				continue
			entry[k] = order[key]
		entry["position"] = [point.x, point.y, point.z]
		entry["y"] = point.y
		result.append(entry)
	return result

## Restores position orders serialized by serialize_orders(). Preserves y.
func restore_orders(serialized: Array) -> void:
	orders.clear()
	for raw in serialized:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = (raw as Dictionary).duplicate(true)
		var point := Vector3.ZERO
		if entry.has("position"):
			var raw_pos = entry["position"]
			if raw_pos is Vector3:
				point = raw_pos
			elif raw_pos is Array and (raw_pos as Array).size() >= 3:
				point = Vector3(float((raw_pos as Array)[0]), float((raw_pos as Array)[1]), float((raw_pos as Array)[2]))
			elif raw_pos is Array and (raw_pos as Array).size() >= 2:
				point = Vector3(float((raw_pos as Array)[0]), 0.0, float((raw_pos as Array)[1]))
		elif entry.has("y"):
			point.y = float(entry.get("y", 0.0))
		entry["position"] = point
		entry.erase("y")
		orders.append(entry)
		if int(entry.get("id", 0)) >= next_order_id:
			next_order_id = int(entry.get("id", 0)) + 1
	_refresh_statuses()

static func serialize_order_point(point: Vector3) -> Dictionary:
	return {"position": [point.x, point.y, point.z], "x": point.x, "y": point.y, "z": point.z}

static func deserialize_order_point(raw: Dictionary, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if raw.has("position") and raw["position"] is Array and (raw["position"] as Array).size() >= 3:
		var arr: Array = raw["position"]
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if raw.has("x") and raw.has("z"):
		return Vector3(float(raw.get("x", fallback.x)), float(raw.get("y", fallback.y)), float(raw.get("z", fallback.z)))
	return fallback

func _refresh_statuses() -> void:
	for index in range(orders.size()):
		orders[index]["status"] = "active" if index == 0 else "queued"
