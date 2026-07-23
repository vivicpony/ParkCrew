class_name TestLegacyHoldProbeInteractable3D
extends Interactable3D


var interaction_count: int = 0
var cancel_count: int = 0


func requires_hold(_interactor: Node) -> bool:
	return true


func interact(interactor: Node) -> bool:
	if not can_interact(interactor):
		return false
	interaction_count += 1
	return true


func cancel_interaction(_interactor: Node) -> bool:
	cancel_count += 1
	return true
