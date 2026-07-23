class_name DailyFinanceLedger
extends Node


signal report_ready(report: Dictionary)
signal transaction_recorded(category: StringName, amount: int, is_revenue: bool)

const REPORT_HISTORY_LIMIT: int = 10

@export var economy_path: NodePath

@onready var _economy: ParkEconomy = get_node(economy_path) as ParkEconomy

var current_day: int = 0
var visitors: int = 0
var is_day_open: bool = false
var revenue: Dictionary[String, int] = {}
var expenses: Dictionary[String, int] = {}
var object_details: Dictionary[String, Dictionary] = {}
var reports: Array[Dictionary] = []
var _starting_cash: int = 0
var _network_revision: int = 0
var _report_sequence: int = 0
var _last_applied_network_revision: int = -1
var _last_applied_report_sequence: int = 0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)


func begin_day(day_number: int) -> void:
	if not _can_mutate_authoritative_economy():
		return
	current_day = day_number
	visitors = 0
	revenue.clear()
	expenses.clear()
	object_details.clear()
	_starting_cash = _economy.cash
	is_day_open = true
	_mark_summary_changed()


func record_visitors(count: int) -> void:
	assert(count >= 0, "Visitor increments cannot be negative")
	if count == 0 or not _can_mutate_authoritative_economy():
		return
	visitors += count
	_mark_summary_changed()


func record_revenue(category: StringName, amount: int, object_id: StringName = &"PARK") -> void:
	assert(amount >= 0, "Revenue cannot be negative")
	if amount == 0 or not _can_mutate_authoritative_economy():
		return
	var category_key: String = String(category)
	revenue[category_key] = revenue.get(category_key, 0) + amount
	_record_object_detail(category_key, String(object_id), amount)
	_economy.credit(amount, category)
	transaction_recorded.emit(category, amount, true)
	_mark_summary_changed()


func record_expense(category: StringName, amount: int, object_id: StringName = &"PARK") -> void:
	assert(amount >= 0, "Expense cannot be negative")
	if amount == 0 or not _can_mutate_authoritative_economy():
		return
	var category_key: String = String(category)
	expenses[category_key] = expenses.get(category_key, 0) + amount
	_record_object_detail(category_key, String(object_id), -amount)
	_economy.debit(amount, category)
	transaction_recorded.emit(category, amount, false)
	_mark_summary_changed()


func close_day() -> Dictionary:
	if not _can_mutate_authoritative_economy() or not is_day_open:
		return {}
	is_day_open = false
	var gross_revenue: int = _sum_values(revenue)
	var total_expenses: int = _sum_values(expenses)
	var report: Dictionary = {
		"day": current_day,
		"visitors": visitors,
		"starting_cash": _starting_cash,
		"entry_revenue": revenue.get("entry_revenue", 0),
		"ride_revenue": revenue.get("ride_revenue", 0),
		"food_revenue": revenue.get("food_revenue", 0),
		"merchandise_revenue": revenue.get("merchandise_revenue", 0),
		"cost_of_goods": expenses.get("cost_of_goods", 0),
		"wages": expenses.get("wages", 0),
		"power": expenses.get("power", 0),
		"maintenance": expenses.get("maintenance", 0),
		"event_expense": expenses.get("event_expense", 0),
		"construction": expenses.get("construction", 0),
		"park_fee": expenses.get("park_fee", 0),
		"gross_revenue": gross_revenue,
		"total_expenses": total_expenses,
		"net_profit": gross_revenue - total_expenses,
		"cash_after_orders": _economy.cash,
		"object_details": object_details.duplicate(true),
	}
	reports.append(report)
	while reports.size() > REPORT_HISTORY_LIMIT:
		reports.pop_front()
	_report_sequence += 1
	report_ready.emit(report)
	_mark_summary_changed()
	return report


func capture_persistent_state() -> Dictionary:
	return {
		"current_day": current_day,
		"visitors": visitors,
		"is_day_open": is_day_open,
		"starting_cash": _starting_cash,
		"revenue": revenue.duplicate(true),
		"expenses": expenses.duplicate(true),
		"object_details": object_details.duplicate(true),
		"reports": reports.duplicate(true),
		"report_sequence": _report_sequence,
	}


func restore_persistent_state(value: Dictionary) -> Error:
	if not _can_mutate_authoritative_economy():
		return ERR_UNAUTHORIZED
	var reports_value: Variant = value.get("reports")
	var revenue_value: Variant = value.get("revenue")
	var expenses_value: Variant = value.get("expenses")
	if (
		typeof(reports_value) != TYPE_ARRAY
		or typeof(revenue_value) != TYPE_DICTIONARY
		or typeof(expenses_value) != TYPE_DICTIONARY
	):
		return ERR_INVALID_DATA
	current_day = maxi(int(value.get("current_day", 0)), 0)
	visitors = maxi(int(value.get("visitors", 0)), 0)
	is_day_open = bool(value.get("is_day_open", false))
	_starting_cash = int(value.get("starting_cash", _economy.cash))
	revenue.assign(revenue_value as Dictionary)
	expenses.assign(expenses_value as Dictionary)
	object_details.assign(value.get("object_details", {}))
	reports.assign(reports_value as Array)
	while reports.size() > REPORT_HISTORY_LIMIT:
		reports.pop_front()
	_report_sequence = maxi(int(value.get("report_sequence", reports.size())), reports.size())
	_mark_summary_changed()
	return OK


func _record_object_detail(category: String, object_id: String, signed_amount: int) -> void:
	var category_details: Dictionary = object_details.get(category, {})
	category_details[object_id] = int(category_details.get(object_id, 0)) + signed_amount
	object_details[category] = category_details


func _sum_values(values: Dictionary[String, int]) -> int:
	var total: int = 0
	for key: String in values:
		total += values[key]
	return total


func _can_mutate_authoritative_economy() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer or multiplayer.is_server()


func _mark_summary_changed() -> void:
	if not _can_mutate_authoritative_economy():
		return
	_network_revision += 1
	if multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
		_apply_authoritative_summary.rpc(
			_network_revision,
			_report_sequence,
			_capture_network_summary()
		)


func _capture_network_summary() -> Dictionary:
	return {
		"current_day": current_day,
		"visitors": visitors,
		"is_day_open": is_day_open,
		"starting_cash": _starting_cash,
		"revenue": revenue.duplicate(true),
		"expenses": expenses.duplicate(true),
		"object_details": object_details.duplicate(true),
		"reports": reports.duplicate(true),
	}


func _send_snapshot_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server() or peer_id <= 1:
		return
	_apply_authoritative_summary.rpc_id(
		peer_id,
		_network_revision,
		_report_sequence,
		_capture_network_summary()
	)


func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		_send_snapshot_to_peer(peer_id)


func _on_connected_to_server() -> void:
	if _is_connected_client():
		_request_ledger_snapshot.rpc_id(1)


func _is_connected_client() -> bool:
	return (
		multiplayer.has_multiplayer_peer()
		and not multiplayer.is_server()
		and multiplayer.multiplayer_peer.get_connection_status()
		== MultiplayerPeer.CONNECTION_CONNECTED
	)


@rpc("any_peer", "call_remote", "reliable", 10)
func _request_ledger_snapshot() -> void:
	if not multiplayer.is_server():
		return
	_send_snapshot_to_peer(multiplayer.get_remote_sender_id())


@rpc("authority", "call_remote", "reliable", 10)
func _apply_authoritative_summary(
	revision: int,
	next_report_sequence: int,
	summary: Dictionary
) -> void:
	if _can_mutate_authoritative_economy() or revision <= _last_applied_network_revision:
		return
	if not _is_valid_network_summary(summary) or next_report_sequence < 0:
		return
	_last_applied_network_revision = revision
	current_day = maxi(int(summary["current_day"]), 0)
	visitors = maxi(int(summary["visitors"]), 0)
	is_day_open = bool(summary["is_day_open"])
	_starting_cash = int(summary["starting_cash"])
	revenue.assign(summary["revenue"] as Dictionary)
	expenses.assign(summary["expenses"] as Dictionary)
	object_details.assign(summary["object_details"] as Dictionary)
	reports.assign(summary["reports"] as Array)
	while reports.size() > REPORT_HISTORY_LIMIT:
		reports.pop_front()
	var has_new_report: bool = next_report_sequence > _last_applied_report_sequence
	_report_sequence = next_report_sequence
	_last_applied_report_sequence = next_report_sequence
	if has_new_report and not reports.is_empty():
		report_ready.emit(reports.back().duplicate(true))


func _is_valid_network_summary(summary: Dictionary) -> bool:
	return (
		typeof(summary.get("current_day")) == TYPE_INT
		and typeof(summary.get("visitors")) == TYPE_INT
		and typeof(summary.get("is_day_open")) == TYPE_BOOL
		and typeof(summary.get("starting_cash")) == TYPE_INT
		and typeof(summary.get("revenue")) == TYPE_DICTIONARY
		and typeof(summary.get("expenses")) == TYPE_DICTIONARY
		and typeof(summary.get("object_details")) == TYPE_DICTIONARY
		and typeof(summary.get("reports")) == TYPE_ARRAY
	)
