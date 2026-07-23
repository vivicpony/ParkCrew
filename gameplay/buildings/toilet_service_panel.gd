class_name ToiletServicePanel
extends Interactable3D


@export var toilet_block_path: NodePath

@onready var toilet_block := get_node(toilet_block_path) as ToiletBlock


func _ready() -> void:
	assert(toilet_block != null, "ToiletServicePanel requires a ToiletBlock")


func can_interact(_interactor: Node) -> bool:
	return is_enabled and toilet_block.can_request_manual_action_local()


func interaction_prompt(_interactor: Node) -> String:
	return toilet_block.manual_action_prompt()


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	if not toilet_block.request_manual_context_action(interactor):
		return false
	interaction_completed.emit(interactor)
	return true
