class_name UtilityCartDriverSeat
extends Interactable3D


@export var cart_path: NodePath = NodePath("..")

@onready var _cart: UtilityCart = get_node_or_null(cart_path) as UtilityCart


func _ready() -> void:
	assert(_cart != null, "UtilityCartDriverSeat requires a UtilityCart")


func can_interact(interactor: Node) -> bool:
	if not is_enabled or _cart == null or interactor == null:
		return false
	if _cart.is_local_driver():
		return not _cart.has_pending_local_driver_intent()
	return (
		not _cart.has_driver()
		and not _cart.has_pending_local_driver_intent()
		and interactor.has_method(&"mount_utility_cart")
	)


func interaction_prompt(_interactor: Node) -> String:
	if _cart == null:
		return "Utility cart unavailable"
	if _cart.is_local_driver():
		return "[E] Exit utility cart"
	if _cart.has_pending_local_driver_intent():
		return "Requesting utility cart..."
	if _cart.has_driver():
		return "Utility cart in use"
	return "[E] Drive utility cart"


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	var request_started: bool
	if _cart.is_local_driver():
		request_started = _cart.request_exit_driver(_cart.local_peer_id())
	else:
		request_started = _cart.request_driver(interactor)
	if request_started:
		interaction_completed.emit(interactor)
	return request_started
