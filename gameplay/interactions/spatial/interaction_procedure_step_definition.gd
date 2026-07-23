class_name InteractionProcedureStepDefinition
extends Resource


@export var step_id: StringName = &""
@export var point_id: StringName = &""
@export var component_id: StringName = &""
@export var allowed_action_ids: Array[StringName] = []
@export var required_step_ids: Array[StringName] = []
@export var next_step_ids: Array[StringName] = []
@export var branch_id: StringName = &""
@export var parallel_group_id: StringName = &""
@export var persistent_progress: bool = true
@export var optional: bool = false


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if step_id.is_empty():
		errors.append("step_id is required")
	if point_id.is_empty():
		errors.append("point_id is required for step '%s'" % step_id)
	if component_id.is_empty():
		errors.append("component_id is required for step '%s'" % step_id)
	if allowed_action_ids.is_empty():
		errors.append("step '%s' requires at least one explicit action" % step_id)
	var seen_actions: Dictionary[StringName, bool] = {}
	for action_id: StringName in allowed_action_ids:
		if action_id.is_empty():
			errors.append("step '%s' contains an empty action_id" % step_id)
		elif seen_actions.has(action_id):
			errors.append("step '%s' repeats action '%s'" % [step_id, action_id])
		seen_actions[action_id] = true
	return errors
