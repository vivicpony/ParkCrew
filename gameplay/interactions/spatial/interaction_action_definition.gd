class_name InteractionActionDefinition
extends Resource


enum Kind {
	INSTANT,
	SHORT,
	HOLD,
	SERIES,
	COOPERATIVE,
	CYCLIC,
}

enum CancelBehavior {
	RESET,
	PRESERVE_STEP,
	PRESERVE_PROGRESS,
}


@export var action_id: StringName = &""
@export var display_name: String = ""
@export var target_component_id: StringName = &""
@export var semantic_effect_id: StringName = &""
@export var alternative_branch_id: StringName = &""
@export var kind: Kind = Kind.INSTANT
@export_range(0.0, 60.0, 0.05, "or_greater") var duration_s: float = 0.0
@export var cancel_behavior: CancelBehavior = CancelBehavior.RESET
@export_range(1, 4, 1) var minimum_participants: int = 1
@export var required_tool_id: StringName = &""
@export var required_item_id: StringName = &""
@export var consume_item_on_commit: bool = false
@export var prerequisites: Array[InteractionPrerequisiteDefinition] = []
@export var feedback: InteractionFeedbackDefinition


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if action_id.is_empty():
		errors.append("action_id is required")
	if display_name.is_empty():
		errors.append("display_name is required for action '%s'" % action_id)
	if target_component_id.is_empty():
		errors.append("target_component_id is required for action '%s'" % action_id)
	if semantic_effect_id.is_empty():
		errors.append("semantic_effect_id is required for action '%s'" % action_id)
	if duration_s < 0.0:
		errors.append("duration_s cannot be negative for action '%s'" % action_id)
	if minimum_participants < 1 or minimum_participants > 4:
		errors.append("minimum_participants must be in the 1-4 range for action '%s'" % action_id)
	if kind == Kind.COOPERATIVE and minimum_participants < 2:
		errors.append("cooperative action '%s' requires at least two participants" % action_id)
	if consume_item_on_commit and required_item_id.is_empty():
		errors.append("consumed item is not identified for action '%s'" % action_id)
	var prerequisite_ids: Dictionary[StringName, bool] = {}
	for prerequisite: InteractionPrerequisiteDefinition in prerequisites:
		if prerequisite == null:
			errors.append("action '%s' contains a null prerequisite" % action_id)
			continue
		if prerequisite_ids.has(prerequisite.prerequisite_id):
			errors.append(
				"action '%s' repeats prerequisite '%s'"
				% [action_id, prerequisite.prerequisite_id]
			)
		prerequisite_ids[prerequisite.prerequisite_id] = true
		for error: String in prerequisite.validation_errors():
			errors.append("action '%s': %s" % [action_id, error])
	if feedback == null:
		errors.append("feedback is required for action '%s'" % action_id)
	else:
		for error: String in feedback.validation_errors():
			errors.append("action '%s': %s" % [action_id, error])
	return errors
