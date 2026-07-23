class_name InteractionProcedureDefinition
extends Resource


@export var procedure_id: StringName = &""
@export var branch_ids: Array[StringName] = []
@export var entry_step_ids: Array[StringName] = []
@export var actions: Array[InteractionActionDefinition] = []
@export var steps: Array[InteractionProcedureStepDefinition] = []


func action_definition(action_id: StringName) -> InteractionActionDefinition:
	for action: InteractionActionDefinition in actions:
		if action != null and action.action_id == action_id:
			return action
	return null


func step_definition(step_id: StringName) -> InteractionProcedureStepDefinition:
	for step: InteractionProcedureStepDefinition in steps:
		if step != null and step.step_id == step_id:
			return step
	return null


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if procedure_id.is_empty():
		errors.append("procedure_id is required")
	if entry_step_ids.is_empty():
		errors.append("procedure '%s' requires at least one entry step" % procedure_id)

	var known_branches: Dictionary[StringName, bool] = {}
	for branch_id: StringName in branch_ids:
		if branch_id.is_empty():
			errors.append("procedure '%s' contains an empty branch_id" % procedure_id)
		elif known_branches.has(branch_id):
			errors.append("procedure '%s' repeats branch '%s'" % [procedure_id, branch_id])
		known_branches[branch_id] = true

	var known_actions: Dictionary[StringName, InteractionActionDefinition] = {}
	for action: InteractionActionDefinition in actions:
		if action == null:
			errors.append("procedure '%s' contains a null action" % procedure_id)
			continue
		if known_actions.has(action.action_id):
			errors.append("procedure '%s' repeats action '%s'" % [procedure_id, action.action_id])
		known_actions[action.action_id] = action
		for error: String in action.validation_errors():
			errors.append("procedure '%s': %s" % [procedure_id, error])
		if (
			not action.alternative_branch_id.is_empty()
			and not known_branches.has(action.alternative_branch_id)
		):
			errors.append(
				"action '%s' references unknown branch '%s'"
				% [action.action_id, action.alternative_branch_id]
			)

	var known_steps: Dictionary[StringName, InteractionProcedureStepDefinition] = {}
	for step: InteractionProcedureStepDefinition in steps:
		if step == null:
			errors.append("procedure '%s' contains a null step" % procedure_id)
			continue
		if known_steps.has(step.step_id):
			errors.append("procedure '%s' repeats step '%s'" % [procedure_id, step.step_id])
		known_steps[step.step_id] = step
		for error: String in step.validation_errors():
			errors.append("procedure '%s': %s" % [procedure_id, error])

	for entry_step_id: StringName in entry_step_ids:
		if not known_steps.has(entry_step_id):
			errors.append("procedure '%s' has unknown entry step '%s'" % [procedure_id, entry_step_id])

	for step: InteractionProcedureStepDefinition in steps:
		if step == null:
			continue
		if not step.branch_id.is_empty() and not known_branches.has(step.branch_id):
			errors.append("step '%s' references unknown branch '%s'" % [step.step_id, step.branch_id])
		for action_id: StringName in step.allowed_action_ids:
			var action: InteractionActionDefinition = known_actions.get(action_id)
			if action == null:
				errors.append("step '%s' references unknown action '%s'" % [step.step_id, action_id])
			elif action.target_component_id != step.component_id:
				errors.append(
					"action '%s' targets component '%s', not step component '%s'"
					% [action_id, action.target_component_id, step.component_id]
				)
		for required_step_id: StringName in step.required_step_ids:
			if not known_steps.has(required_step_id):
				errors.append(
					"step '%s' requires unknown step '%s'" % [step.step_id, required_step_id]
				)
		for next_step_id: StringName in step.next_step_ids:
			if not known_steps.has(next_step_id):
				errors.append("step '%s' points to unknown step '%s'" % [step.step_id, next_step_id])
	return errors
