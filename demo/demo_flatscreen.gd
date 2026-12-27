extends Node3D
## The book starts closed (BookInstance.open_amount defaults to 0). Drag the
## outer corner of the cover to open it, exactly like turning a page --
## pages only become reachable once the cover is fully open.

@onready var book: BookInstance = $Book
@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	camera.global_position = Vector3(0.22, 0.24, 0.24)
	camera.look_at(Vector3(0.0, 0.01, 0.0), Vector3.UP)

	var input := BookFlatscreenInteraction.new()
	input.name = "FlatscreenInteraction"
	add_child(input)
	input.setup(book, camera)
