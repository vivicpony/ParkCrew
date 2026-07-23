class_name InteractionPrerequisiteDefinition
extends Resource


enum Source {
	FEATURE_FLAG,
	COMPONENT_STATE,
	PROCEDURE_STEP,
	INVENTORY,
	PERMISSION,
	PARTICIPANT_COUNT,
}

enum Comparison {
	IS_TRUE,
	IS_FALSE,
	EQUALS_ID,
	NOT_EQUALS_ID,
	AT_LEAST,
	AT_MOST,
}


@export var prerequisite_id: StringName = &""
@export var source: Source = Source.FEATURE_FLAG
@export var subject_id: StringName = &""
@export var comparison: Comparison = Comparison.IS_TRUE
@export var expected_id: StringName = &""
@export var expected_amount: int = 0
@export var rejection_reason: StringName = &"prerequisite_not_met"


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if prerequisite_id.is_empty():
		errors.append("prerequisite_id is required")
	if subject_id.is_empty():
		errors.append("subject_id is required for prerequisite '%s'" % prerequisite_id)
	if rejection_reason.is_empty():
		errors.append("rejection_reason is required for prerequisite '%s'" % prerequisite_id)
	if comparison in [Comparison.EQUALS_ID, Comparison.NOT_EQUALS_ID] and expected_id.is_empty():
		errors.append("expected_id is required for prerequisite '%s'" % prerequisite_id)
	if comparison in [Comparison.AT_LEAST, Comparison.AT_MOST] and expected_amount < 0:
		errors.append("expected_amount cannot be negative for prerequisite '%s'" % prerequisite_id)
	return errors
