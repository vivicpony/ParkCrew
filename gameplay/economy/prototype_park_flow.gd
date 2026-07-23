class_name PrototypeParkFlow
extends Node


@export var phase_manager_path: NodePath
@export var ledger_path: NodePath
@export var power_grid_path: NodePath
@export var crowd_path: NodePath
@export var weather_manager_path: NodePath
@export var drink_kiosk_path: NodePath
@export var ride_paths: Array[NodePath] = []
@export var staff_paths: Array[NodePath] = []
@export_range(0, 25, 1) var entry_price: int = 6
@export_range(0, 15, 1) var ride_price: int = 3
@export_range(0, 20, 1) var average_food_price: int = 4

@onready var _phase_manager: GamePhaseManager = get_node(phase_manager_path) as GamePhaseManager
@onready var _ledger: DailyFinanceLedger = get_node(ledger_path) as DailyFinanceLedger
@onready var _power_grid: ParkPowerGrid = get_node(power_grid_path) as ParkPowerGrid
@onready var _crowd: GuestCrowdSimulator = get_node(crowd_path) as GuestCrowdSimulator
@onready var _weather_manager: WeatherManager = get_node(weather_manager_path) as WeatherManager
@onready var _drink_kiosk: DrinkKiosk = get_node(drink_kiosk_path) as DrinkKiosk

var _admitted_today: int = 0
var _main_shift_half_arrivals_processed: bool = false
var _rides: Array[RideStateMachine] = []
var _staff: Array[StaffMember] = []


func _ready() -> void:
	for ride_path: NodePath in ride_paths:
		var ride := get_node(ride_path) as RideStateMachine
		assert(ride != null, "PrototypeParkFlow ride path must resolve to RideStateMachine")
		_rides.append(ride)
		ride.npc_ride_completed.connect(_on_ride_npc_cycle_completed.bind(ride))
	assert(not _rides.is_empty(), "PrototypeParkFlow requires at least one ride")
	for staff_path: NodePath in staff_paths:
		var staff_member := get_node(staff_path) as StaffMember
		assert(staff_member != null, "PrototypeParkFlow staff path must resolve to StaffMember")
		_staff.append(staff_member)
	_phase_manager.phase_changed.connect(_on_phase_changed)
	_phase_manager.day_completed.connect(_on_day_completed)
	_drink_kiosk.guest_served.connect(_on_drink_guest_served)
	_begin_current_ledger_day()
	_crowd.set_active_guest_count(0)


func _process(_delta: float) -> void:
	match _phase_manager.current_phase:
		GamePhaseManager.Phase.MAIN_SHIFT:
			_process_main_shift_half_arrivals()
		GamePhaseManager.Phase.CLOSING:
			_update_closing_guest_drain()


func _on_phase_changed(_previous: GamePhaseManager.Phase, current: GamePhaseManager.Phase) -> void:
	match current:
		GamePhaseManager.Phase.PREPARATION:
			_admitted_today = 0
			_main_shift_half_arrivals_processed = false
			_crowd.set_active_guest_count(0)
			_begin_current_ledger_day()
		GamePhaseManager.Phase.OPENING:
			_process_arrival_share(0.20)
		GamePhaseManager.Phase.MAIN_SHIFT:
			_process_arrival_share(0.50)
		GamePhaseManager.Phase.PEAK:
			# Preserve the 75% milestone even when debug/tools skip over the
			# midpoint without allowing a process frame in between.
			if not _main_shift_half_arrivals_processed:
				_process_arrival_share(0.75)
				_main_shift_half_arrivals_processed = true
			_process_arrival_share(1.0)
		GamePhaseManager.Phase.CLOSING:
			# No new guests enter in Closing. Reaching this phase implies that
			# the complete daily cohort has already been admitted.
			_process_arrival_share(1.0)
			_update_closing_guest_drain()
		GamePhaseManager.Phase.SUMMARY:
			_crowd.set_active_guest_count(0)
			_settle_current_day()
			# Power simulation is local on every peer; reset its daily meter on
			# replicas too, after the host has calculated the authoritative cost.
			_power_grid.energy_used_kwh_equivalent = 0.0


func _on_day_completed(_day_number: int) -> void:
	# GamePhaseManager emits this on the same 19:15 boundary as the SUMMARY
	# phase change. The settlement guard makes observing both signals idempotent.
	_settle_current_day()


func _process_main_shift_half_arrivals() -> void:
	if _main_shift_half_arrivals_processed:
		return
	var midpoint_s: float = (
		_phase_manager.schedule.duration_for_phase(GamePhaseManager.Phase.MAIN_SHIFT) * 0.5
	)
	if _phase_manager.elapsed_in_phase_s < midpoint_s:
		return
	_main_shift_half_arrivals_processed = true
	_process_arrival_share(0.75)


func _update_closing_guest_drain() -> void:
	var closing_duration_s: float = maxf(
		_phase_manager.schedule.duration_for_phase(GamePhaseManager.Phase.CLOSING),
		0.001
	)
	var closing_progress: float = clampf(
		_phase_manager.elapsed_in_phase_s / closing_duration_s,
		0.0,
		1.0
	)
	var remaining_guests: int = ceili(float(_admitted_today) * (1.0 - closing_progress))
	_crowd.set_active_guest_count(remaining_guests)


func _begin_current_ledger_day() -> void:
	if not _is_authority():
		return
	if _ledger.is_day_open and _ledger.current_day == _phase_manager.day_number:
		return
	_ledger.begin_day(_phase_manager.day_number)


func _settle_current_day() -> void:
	if (
		not _is_authority()
		or not _ledger.is_day_open
		or _ledger.current_day != _phase_manager.day_number
	):
		return
	var power_cost: int = maxi(roundi(_power_grid.energy_used_kwh_equivalent * 0.18), 1)
	_ledger.record_expense(&"power", power_cost, &"GEN_SMALL_01")
	var maintenance_cost: int = 17 if _weather_manager.rain_occurred_today() else 15
	for ride: RideStateMachine in _rides:
		_ledger.record_expense(&"maintenance", maintenance_cost, ride.definition.object_id)
	for staff_member: StaffMember in _staff:
		_ledger.record_expense(
			&"wages",
			staff_member.daily_wage(),
			StringName("STAFF_%s" % staff_member.role_name().to_upper().replace(" ", "_"))
		)
	_ledger.record_expense(&"park_fee", 100)
	_ledger.close_day()


func _is_authority() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer or multiplayer.is_server()


func _on_drink_guest_served(_guest_id: int) -> void:
	if not _is_authority() or not _ledger.is_day_open:
		return
	_ledger.record_revenue(&"food_revenue", average_food_price, &"S02_DRINK")
	_ledger.record_expense(&"cost_of_goods", 1, &"S02_DRINK")


func _on_ride_npc_cycle_completed(
	guest_ids: Array[int],
	ride: RideStateMachine
) -> void:
	if (
		not _is_authority()
		or not _ledger.is_day_open
		or ride == null
		or guest_ids.is_empty()
		or _phase_manager.current_phase in [
			GamePhaseManager.Phase.PREPARATION,
			GamePhaseManager.Phase.SUMMARY,
		]
	):
		return
	var ticket_price: int = (
		ride.definition.ticket_price
		if ride.definition.ticket_price > 0
		else ride_price
	)
	_ledger.record_revenue(
		&"ride_revenue",
		guest_ids.size() * ticket_price,
		ride.definition.object_id
	)


func _process_arrival_share(cumulative_share: float) -> void:
	var target_admitted: int = (
		_crowd.guest_count
		if cumulative_share >= 1.0
		else roundi(float(_crowd.guest_count) * cumulative_share)
	)
	var arriving: int = maxi(target_admitted - _admitted_today, 0)
	_crowd.set_active_guest_count(target_admitted)
	if arriving == 0:
		return
	_admitted_today += arriving
	_ledger.record_visitors(arriving)
	_ledger.record_revenue(&"entry_revenue", arriving * entry_price, &"S01_GATE")
