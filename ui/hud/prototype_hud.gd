class_name PrototypeHud
extends CanvasLayer


@export var phase_manager_path: NodePath
@export var economy_path: NodePath
@export var ride_paths: Array[NodePath] = []
@export var player_path: NodePath
@export var network_session_path: NodePath
@export var save_manager_path: NodePath
@export var power_grid_path: NodePath
@export var ledger_path: NodePath
@export var weather_manager_path: NodePath
@export var construction_manager_path: NodePath
@export var upgrade_manager_path: NodePath
@export var objective_manager_path: NodePath
@export var workshop_path: NodePath
@export var crowd_path: NodePath

@onready var phase_label: Label = %PhaseLabel
@onready var cash_label: Label = %CashLabel
@onready var guest_label: Label = %GuestLabel
@onready var ride_label: Label = %RideLabel
@onready var prompt_label: Label = %PromptLabel
@onready var network_label: Label = %NetworkLabel
@onready var save_toast: Label = %SaveToast
@onready var power_label: Label = %PowerLabel
@onready var weather_label: Label = %WeatherLabel
@onready var build_label: Label = %BuildLabel
@onready var upgrade_label: Label = %UpgradeLabel
@onready var objective_label: Label = %ObjectiveLabel
@onready var inventory_label: Label = %InventoryLabel
@onready var summary_panel: PanelContainer = %SummaryPanel
@onready var summary_title: Label = %SummaryTitle
@onready var summary_body: Label = %SummaryBody

var _phase_manager: GamePhaseManager
var _economy: ParkEconomy
var _rides: Array[RideStateMachine] = []
var _player: PlayerController
var _network_session: NetworkSession
var _save_manager: SaveGameManager
var _power_grid: ParkPowerGrid
var _ledger: DailyFinanceLedger
var _weather_manager: WeatherManager
var _construction_manager: ConstructionManager
var _upgrade_manager: UpgradeManager
var _objective_manager: VerticalSliceObjectiveManager
var _workshop: WorkshopInventory
var _crowd: GuestCrowdSimulator
var _save_toast_remaining_s: float = 0.0
var _last_report: Dictionary = {}


func _ready() -> void:
	_phase_manager = get_node(phase_manager_path) as GamePhaseManager
	_economy = get_node(economy_path) as ParkEconomy
	for ride_path: NodePath in ride_paths:
		var ride := get_node(ride_path) as RideStateMachine
		assert(ride != null, "PrototypeHud ride path must resolve to RideStateMachine")
		_rides.append(ride)
	_player = get_node(player_path) as PlayerController
	_network_session = get_node(network_session_path) as NetworkSession
	_save_manager = get_node(save_manager_path) as SaveGameManager
	_power_grid = get_node(power_grid_path) as ParkPowerGrid
	_ledger = get_node(ledger_path) as DailyFinanceLedger
	_weather_manager = get_node(weather_manager_path) as WeatherManager
	_construction_manager = get_node(construction_manager_path) as ConstructionManager
	_upgrade_manager = get_node(upgrade_manager_path) as UpgradeManager
	_objective_manager = get_node(objective_manager_path) as VerticalSliceObjectiveManager
	_workshop = get_node(workshop_path) as WorkshopInventory
	_crowd = get_node(crowd_path) as GuestCrowdSimulator
	assert(_crowd != null, "PrototypeHud crowd path must resolve to GuestCrowdSimulator")
	_player.interaction_target_changed.connect(_on_interaction_target_changed)
	_save_manager.save_completed.connect(_on_save_completed)
	_save_manager.load_completed.connect(_on_load_completed)
	_save_manager.persistence_failed.connect(_on_persistence_failed)
	_ledger.report_ready.connect(_on_report_ready)
	_upgrade_manager.upgrade_installed.connect(_on_upgrade_installed)


func _process(_delta: float) -> void:
	phase_label.text = "Day %d  ·  %s  ·  %s" % [
		_phase_manager.day_number,
		_phase_manager.phase_name(),
		_format_time(_phase_manager.phase_remaining_s()),
	]
	cash_label.text = "$%s" % _economy.cash
	var satisfaction: float = _crowd.average_satisfaction()
	guest_label.text = "Guests %d  ·  Satisfaction %d  ·  Litter %d" % [
		_crowd.active_guest_count,
		roundi(satisfaction),
		_crowd.litter_count(),
	]
	guest_label.modulate = _satisfaction_color(satisfaction)
	network_label.text = _network_session.status_text()
	if _power_grid.source_online:
		power_label.text = "Power %.1f / %.1f kW · %s" % [
			_power_grid.current_draw_kw,
			_power_grid.available_power_kw(),
			_power_grid.state_name(),
		]
	else:
		power_label.text = "Power OFFLINE · Start generator in service yard"
	power_label.modulate = _power_state_color(_power_grid.state)
	weather_label.text = "Weather  ·  %s%s" % [
		_weather_manager.weather_name(),
		(
			"  ·  %02d:%02d" % [
				ceili(_weather_manager.weather_remaining_s) / 60,
				ceili(_weather_manager.weather_remaining_s) % 60,
			]
			if _weather_manager.current_weather != WeatherManager.Weather.CLEAR
			else ""
		),
	]
	var ride_lines: PackedStringArray = []
	for ride: RideStateMachine in _rides:
		ride_lines.append("%s  ·  %s%s" % [
			ride.definition.display_name,
			ride.state_name(),
			"  ·  DRIVE FAULT" if ride.has_fault else "",
		])
	ride_label.text = "\n".join(ride_lines)
	build_label.text = _construction_manager.status_text()
	build_label.visible = _phase_manager.current_phase != GamePhaseManager.Phase.SUMMARY
	build_label.modulate = (
		Color(0.98, 0.82, 0.3) if _construction_manager.is_build_mode_active else Color(1, 1, 1, 0.7)
	)
	upgrade_label.text = _upgrade_manager.offer_text()
	upgrade_label.visible = not upgrade_label.text.is_empty()
	objective_label.text = _objective_manager.status_text(multiplayer.get_unique_id())
	var drive_belt_count: int = _workshop.local_carried_part_count(WorkshopInventory.DRIVE_BELT)
	inventory_label.text = (
		"Carrying  ·  Drive Belt ×%d" % drive_belt_count
		if drive_belt_count > 0
		else ""
	)
	inventory_label.visible = drive_belt_count > 0
	if _save_toast_remaining_s > 0.0:
		_save_toast_remaining_s -= _delta
		save_toast.visible = true
	else:
		save_toast.visible = false
	if _phase_manager.current_phase != GamePhaseManager.Phase.SUMMARY:
		summary_panel.visible = false


func _on_interaction_target_changed(prompt_text: String) -> void:
	prompt_label.text = prompt_text


func _format_time(seconds: float) -> String:
	var total_seconds: int = ceili(seconds)
	return "%02d:%02d" % [total_seconds / 60, total_seconds % 60]


func _on_save_completed(slot_name: String) -> void:
	_show_save_toast("Saved · %s" % slot_name, Color(0.48, 0.92, 0.58))


func _on_load_completed(slot_name: String) -> void:
	_show_save_toast("Loaded · %s" % slot_name, Color(0.55, 0.8, 1.0))


func _on_persistence_failed(message: String) -> void:
	_show_save_toast("Save error · %s" % message, Color(1.0, 0.42, 0.35))


func _show_save_toast(message: String, color: Color) -> void:
	save_toast.text = message
	save_toast.modulate = color
	_save_toast_remaining_s = 2.5


func _power_state_color(state: ParkPowerGrid.GridState) -> Color:
	match state:
		ParkPowerGrid.GridState.NORMAL:
			return Color(0.48, 0.92, 0.58)
		ParkPowerGrid.GridState.CAPACITY_WARNING:
			return Color(1.0, 0.85, 0.3)
		ParkPowerGrid.GridState.OVERLOAD:
			return Color(1.0, 0.58, 0.2)
		_:
			return Color(1.0, 0.3, 0.25)


func _satisfaction_color(value: float) -> Color:
	if value >= 70.0:
		return Color(0.48, 0.92, 0.58)
	if value >= 40.0:
		return Color(0.98, 0.82, 0.3)
	return Color(1.0, 0.42, 0.35)


func _on_report_ready(report: Dictionary) -> void:
	_last_report = report.duplicate(true)
	_render_report()
	summary_panel.visible = true


func _on_upgrade_installed(_upgrade_id: StringName) -> void:
	if not _last_report.is_empty():
		_render_report()


func _render_report() -> void:
	var report: Dictionary = _last_report
	summary_title.text = "Day %d complete" % int(report.get("day", 0))
	summary_body.text = (
		"Visitors  %d\n"
		+ "Entry  $%d    Rides  $%d    Food  $%d\n"
		+ "Goods  -$%d    Wages  -$%d    Power  -$%d\n"
		+ "Maintenance  -$%d    Construction  -$%d\n"
		+ "Park fee  -$%d\n\n"
		+ "Net profit  %s$%d\n"
		+ "Cash after operations  $%d\nCurrent cash  $%d\n\n[N] Start next day"
	) % [
		int(report.get("visitors", 0)),
		int(report.get("entry_revenue", 0)),
		int(report.get("ride_revenue", 0)),
		int(report.get("food_revenue", 0)),
		int(report.get("cost_of_goods", 0)),
		int(report.get("wages", 0)),
		int(report.get("power", 0)),
		int(report.get("maintenance", 0)),
		int(report.get("construction", 0)),
		int(report.get("park_fee", 0)),
		"+" if int(report.get("net_profit", 0)) >= 0 else "−",
		absi(int(report.get("net_profit", 0))),
		int(report.get("cash_after_orders", 0)),
		_economy.cash,
	]
