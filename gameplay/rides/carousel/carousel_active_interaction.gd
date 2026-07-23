class_name CarouselActiveInteraction
extends RefCounted


var intent: InteractionIntent
var action: InteractionActionDefinition
var elapsed_s: float = 0.0
var last_published_progress: float = 0.0


static func create(
	p_intent: InteractionIntent,
	p_action: InteractionActionDefinition
) -> CarouselActiveInteraction:
	var active := CarouselActiveInteraction.new()
	active.intent = p_intent.copy()
	active.action = p_action
	return active


func normalized_progress() -> float:
	if action == null or action.duration_s <= 0.0:
		return 1.0
	return clampf(elapsed_s / action.duration_s, 0.0, 1.0)
