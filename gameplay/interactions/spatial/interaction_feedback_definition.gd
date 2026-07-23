class_name InteractionFeedbackDefinition
extends Resource


enum Phase {
	ANTICIPATION,
	PROGRESS,
	COMMIT,
	REJECTION,
	RECOVERY,
	AFTERMATH,
}


@export var anticipation: InteractionFeedbackPhaseDefinition
@export var progress: InteractionFeedbackPhaseDefinition
@export var commit: InteractionFeedbackPhaseDefinition
@export var rejection: InteractionFeedbackPhaseDefinition
@export var recovery: InteractionFeedbackPhaseDefinition
@export var aftermath: InteractionFeedbackPhaseDefinition


func phase_definition(phase: Phase) -> InteractionFeedbackPhaseDefinition:
	match phase:
		Phase.ANTICIPATION:
			return anticipation
		Phase.PROGRESS:
			return progress
		Phase.COMMIT:
			return commit
		Phase.REJECTION:
			return rejection
		Phase.RECOVERY:
			return recovery
		Phase.AFTERMATH:
			return aftermath
	return null


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	for phase: Phase in Phase.values():
		var definition: InteractionFeedbackPhaseDefinition = phase_definition(phase)
		if definition == null:
			errors.append("feedback phase '%s' is required" % Phase.keys()[phase])
			continue
		if (
			definition.allow_local_prediction
			and phase not in [Phase.ANTICIPATION, Phase.PROGRESS]
		):
			errors.append(
				"feedback phase '%s' cannot predict a host-owned outcome"
				% Phase.keys()[phase]
			)
		for error: String in definition.validation_errors():
			errors.append("%s: %s" % [Phase.keys()[phase], error])
	return errors
