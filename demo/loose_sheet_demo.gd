extends Node3D

const PICK_PIXEL_RADIUS := 24.0

@onready var sheet: BezierSurface = $BezierSurface
@onready var camera: Camera3D = $Camera3D

var _dragging: bool = false
var _drag_index: Vector2i = Vector2i(-1, -1)
var _drag_plane: Plane


func _ready() -> void:
	sheet.fixed_points = []
	camera.global_position = Vector3(0.15, 0.35, 0.42)
	camera.look_at(Vector3(0.15, 0.0, 0.15), Vector3.UP)
	set_process_unhandled_input(true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_try_begin_drag(event.position)
		elif _dragging:
			_end_drag()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		_update_drag(event.position)
		get_viewport().set_input_as_handled()


func _try_begin_drag(screen_pos: Vector2) -> void:
	var idx := sheet.find_nearest_control_point(screen_pos, camera, PICK_PIXEL_RADIUS)
	if idx.x < 0:
		return
	_drag_index = idx
	_dragging = true
	sheet.start_drag(idx.x, idx.y)
	var world_pos := sheet.global_transform * sheet.get_control_point(idx.x, idx.y)
	var normal := -camera.global_transform.basis.z
	_drag_plane = Plane(normal, world_pos)
	get_viewport().set_input_as_handled()


func _update_drag(screen_pos: Vector2) -> void:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit = _drag_plane.intersects_ray(from, dir)
	if hit == null:
		return
	var local_pos: Vector3 = sheet.global_transform.affine_inverse() * hit
	sheet.drag_to(local_pos)


func _end_drag() -> void:
	_dragging = false
	sheet.end_drag()
