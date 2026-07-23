class_name Interactable3D
extends Area3D


signal interaction_completed(interactor: Node)

@export var prompt: String = "Interact"
@export var is_enabled: bool = true


func can_interact(_interactor: Node) -> bool:
	return is_enabled


func interaction_prompt(_interactor: Node) -> String:
	return prompt if is_enabled else "Unavailable"


# Input actions describe how the player addresses this physical object. Feature
# semantics (for example "tighten_bolt") remain owned by the concrete point.
func activation_actions(_interactor: Node) -> Array[StringName]:
	return [InputBootstrap.ACTION_INTERACT]


func can_activate(interactor: Node, input_action: StringName) -> bool:
	return activation_actions(interactor).has(input_action) and can_interact(interactor)


func activate(interactor: Node, input_action: StringName) -> bool:
	if input_action != InputBootstrap.ACTION_INTERACT or not can_activate(
		interactor,
		input_action
	):
		return false
	return interact(interactor)


func requires_hold(_interactor: Node) -> bool:
	return false


func activation_requires_hold(interactor: Node, input_action: StringName) -> bool:
	return (
		input_action == InputBootstrap.ACTION_INTERACT
		and activation_actions(interactor).has(input_action)
		and requires_hold(interactor)
	)


func remains_in_hold_range(_interactor: Node3D) -> bool:
	return true


func remains_in_activation_range(
	interactor: Node3D,
	input_action: StringName
) -> bool:
	return (
		activation_actions(interactor).has(input_action)
		and remains_in_hold_range(interactor)
	)


func cancel_interaction(_interactor: Node) -> bool:
	return false


func cancel_activation(interactor: Node, input_action: StringName) -> bool:
	if (
		input_action != InputBootstrap.ACTION_INTERACT
		or not activation_actions(interactor).has(input_action)
	):
		return false
	return cancel_interaction(interactor)


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	interaction_completed.emit(interactor)
	return true
