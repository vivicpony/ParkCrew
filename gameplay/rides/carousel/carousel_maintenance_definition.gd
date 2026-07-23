class_name CarouselMaintenanceDefinition
extends Resource


@export var procedure: InteractionProcedureDefinition
@export_range(0.0, 1.0, 0.01) var faulted_belt_condition: float = 0.28
@export_range(0.0, 1.0, 0.01) var tensioned_belt_condition: float = 0.62
@export_range(0.0, 1.0, 0.01) var replacement_belt_condition: float = 1.0
@export_range(4, 24, 1) var jog_detent_count: int = 8
@export_range(0, 23, 1) var initial_fault_detent: int = 3
@export_range(0, 23, 1) var service_alignment_detent: int = 0
@export_range(1, 1, 1) var pin_miss_extra_detents: int = 1
@export_range(2, 8, 1) var knock_diagnosis_hits_required: int = 3
@export_range(2, 12, 1) var ratchet_strokes_required: int = 6
@export_range(1, 20, 1) var temporary_repair_warning_cycle: int = 2
@export_range(2, 20, 1) var temporary_repair_fault_cycle: int = 3
@export_range(1, 600, 1) var claim_lease_ticks: int = 120
@export_range(0.01, 1.0, 0.01) var progress_publish_step: float = 0.1
@export_range(0.5, 1.0, 0.01) var family_program_motion_multiplier: float = 0.82
@export_range(0.5, 1.5, 0.01) var standard_program_motion_multiplier: float = 1.0


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if procedure == null:
		errors.append("Carousel maintenance procedure is required")
	else:
		errors.append_array(procedure.validation_errors())
	if faulted_belt_condition < 0.0 or faulted_belt_condition >= tensioned_belt_condition:
		errors.append("Faulted belt condition must be below the tensioned condition")
	if tensioned_belt_condition <= 0.0 or tensioned_belt_condition >= replacement_belt_condition:
		errors.append("Tensioned belt condition must be positive and lower than replacement")
	if replacement_belt_condition <= 0.0 or replacement_belt_condition > 1.0:
		errors.append("Replacement belt condition must be in the 0-1 range")
	if jog_detent_count < 4:
		errors.append("Carousel service jog requires at least four detents")
	if initial_fault_detent < 0 or initial_fault_detent >= jog_detent_count:
		errors.append("Initial fault detent must be inside the jog ring")
	if service_alignment_detent < 0 or service_alignment_detent >= jog_detent_count:
		errors.append("Service alignment detent must be inside the jog ring")
	if initial_fault_detent == service_alignment_detent:
		errors.append("Initial fault detent must begin away from the service fork")
	if pin_miss_extra_detents != 1:
		errors.append("A safe alignment-pin miss must advance exactly one detent")
	if knock_diagnosis_hits_required < 2:
		errors.append("Percussive diagnosis requires more than one deliberate hit")
	if ratchet_strokes_required < 2:
		errors.append("Belt ratchet requires an alternating series")
	if temporary_repair_warning_cycle <= 0:
		errors.append("Temporary repair warning cycle must be positive")
	if temporary_repair_fault_cycle <= temporary_repair_warning_cycle:
		errors.append("Temporary repair fault must follow its visible warning")
	if claim_lease_ticks <= 0:
		errors.append("Claim lease must be positive")
	if progress_publish_step <= 0.0 or progress_publish_step > 1.0:
		errors.append("Progress publish step must be in the 0-1 range")
	if (
		family_program_motion_multiplier <= 0.0
		or family_program_motion_multiplier >= standard_program_motion_multiplier
	):
		errors.append("Family program must move more gently than Standard")
	if standard_program_motion_multiplier <= 0.0:
		errors.append("Standard program motion multiplier must be positive")
	return errors
