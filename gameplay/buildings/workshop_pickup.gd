class_name WorkshopPickup
extends Interactable3D


@export var inventory_path: NodePath
@export var part_id: StringName = WorkshopInventory.DRIVE_BELT

@onready var _inventory: WorkshopInventory = get_node(inventory_path) as WorkshopInventory


func _ready() -> void:
	assert(_inventory != null, "WorkshopPickup inventory path must resolve to WorkshopInventory")


func can_interact(_interactor: Node) -> bool:
	return is_enabled and _inventory.can_request_part_local(part_id)


func interaction_prompt(_interactor: Node) -> String:
	return _inventory.pickup_prompt()


func interact(interactor: Node) -> bool:
	if not can_interact(interactor) or not _inventory.request_part(part_id):
		return false
	interaction_completed.emit(interactor)
	return true
