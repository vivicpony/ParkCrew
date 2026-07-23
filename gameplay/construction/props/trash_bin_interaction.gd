class_name TrashBinInteraction
extends Interactable3D


@export var bin_path: NodePath = NodePath("..")

@onready var _bin: ParkTrashBin = get_node(bin_path) as ParkTrashBin


func can_interact(_interactor: Node) -> bool:
	return is_enabled and _bin.fill_units > 0


func interaction_prompt(_interactor: Node) -> String:
	if _bin.fill_units <= 0:
		return "Trash bin empty"
	return "[E] Empty trash bin · %d/%d" % [
		_bin.fill_units,
		ParkTrashBin.CAPACITY_UNITS,
	]


func interact(interactor: Node) -> bool:
	if not can_interact(interactor) or not _bin.request_empty():
		return false
	interaction_completed.emit(interactor)
	return true
