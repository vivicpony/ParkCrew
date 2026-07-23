class_name InteractionFeedbackPhaseDefinition
extends Resource


enum LodPolicy {
	NEAR_ONLY,
	NEAR_AND_FAR,
	ALL_TIERS,
}


@export var cue_id: StringName = &""
@export var variant_ids: Array[StringName] = []
@export_range(0, 100, 1) var priority: int = 50
@export_range(0.0, 60.0, 0.05, "or_greater") var cooldown_s: float = 0.0
@export_range(0.0, 100.0, 0.25, "or_greater") var audience_radius_m: float = 8.0
@export var lod_policy: LodPolicy = LodPolicy.NEAR_AND_FAR
@export_range(1, 64, 1, "or_greater") var max_concurrency: int = 4
@export var allow_local_prediction: bool = false

@export_group("Accessibility")
@export var emits_audio: bool = true
@export var emits_visual: bool = true
@export var caption_key: StringName = &""
@export var has_non_audio_alternative: bool = true
@export var has_non_color_alternative: bool = true
@export var uses_camera_shake: bool = false
@export var uses_flashes: bool = false


func validation_errors() -> PackedStringArray:
	var errors := PackedStringArray()
	if cue_id.is_empty():
		errors.append("cue_id is required")
	if priority < 0 or priority > 100:
		errors.append("priority must be between 0 and 100 for cue '%s'" % cue_id)
	if cooldown_s < 0.0:
		errors.append("cooldown_s cannot be negative for cue '%s'" % cue_id)
	if audience_radius_m < 0.0:
		errors.append("audience_radius_m cannot be negative for cue '%s'" % cue_id)
	if max_concurrency < 1:
		errors.append("max_concurrency must be positive for cue '%s'" % cue_id)
	if emits_audio and caption_key.is_empty():
		errors.append("audio cue '%s' requires a caption_key" % cue_id)
	if emits_audio and not has_non_audio_alternative:
		errors.append("audio cue '%s' requires a non-audio alternative" % cue_id)
	if emits_visual and not has_non_color_alternative:
		errors.append("visual cue '%s' requires a non-color alternative" % cue_id)
	return errors
