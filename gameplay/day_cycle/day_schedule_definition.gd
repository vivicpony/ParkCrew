class_name DayScheduleDefinition
extends Resource


@export_group("Phase durations in real seconds")
@export_range(0.0, 3600.0, 1.0) var preparation_s: float = 180.0
@export_range(0.0, 3600.0, 1.0) var opening_s: float = 60.0
@export_range(0.0, 3600.0, 1.0) var main_shift_s: float = 660.0
@export_range(0.0, 3600.0, 1.0) var peak_s: float = 180.0
@export_range(0.0, 3600.0, 1.0) var closing_s: float = 75.0
@export_range(0.0, 3600.0, 1.0) var summary_s: float = 45.0


func total_duration_s() -> float:
	return preparation_s + opening_s + main_shift_s + peak_s + closing_s + summary_s


func duration_for_phase(phase_index: int) -> float:
	match phase_index:
		0:
			return preparation_s
		1:
			return opening_s
		2:
			return main_shift_s
		3:
			return peak_s
		4:
			return closing_s
		5:
			return summary_s
		_:
			return 0.0

