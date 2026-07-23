class_name TestActivationProbeInteractable3D
extends Interactable3D


var hold_action: StringName = InputBootstrap.ACTION_TOOL_PRIMARY
var activated_actions: Array[StringName] = []
var canceled_actions: Array[StringName] = []


func activation_actions(_interactor: Node) -> Array[StringName]:
	return InputBootstrap.interaction_actions()


func activate(interactor: Node, input_action: StringName) -> bool:
	if not can_activate(interactor, input_action):
		return false
	activated_actions.append(input_action)
	return true


func activation_requires_hold(
	_interactor: Node,
	input_action: StringName
) -> bool:
	return input_action == hold_action


func cancel_activation(_interactor: Node, input_action: StringName) -> bool:
	if not activation_actions(_interactor).has(input_action):
		return false
	canceled_actions.append(input_action)
	return true
