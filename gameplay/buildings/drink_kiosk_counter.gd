class_name DrinkKioskCounter
extends Interactable3D


@export var kiosk_path: NodePath

@onready var kiosk := get_node(kiosk_path) as DrinkKiosk


func _ready() -> void:
	assert(kiosk != null, "DrinkKioskCounter requires a DrinkKiosk")


func can_interact(_interactor: Node) -> bool:
	return is_enabled and kiosk.can_request_manual_action_local()


func interaction_prompt(_interactor: Node) -> String:
	return kiosk.manual_action_prompt()


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	if not kiosk.request_manual_context_action(interactor):
		return false
	interaction_completed.emit(interactor)
	return true
