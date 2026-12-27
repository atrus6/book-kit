extends Node3D
## Full-book prototype: PAGE_COUNT individual BezierSurface sheets, each
## permanently hinged to the spine, stacked so every sheet sits at its own
## fixed height (matching a real book's slightly-rounded spine, where a
## sheet further from the cover is offset by the accumulated thickness of
## the sheets between it and the cover). Only the current top-of-unread-
## stack sheet is interactive; turning it through to the read side steps
## to the next one, so the whole book can be read front to back.

const PAGE_SIZE := 0.3
const PAGE_COUNT := 150
const PAGE_THICKNESS := 0.0006
const PICK_PIXEL_RADIUS := 24.0
const TURN_DECIDE_DELAY := 1.0

const CAM_FOCUS := Vector3(0.0, 0.05, 0.15)
const CAM_START_POS := Vector3(0.0, 0.32, 0.55)
const CAM_ORBIT_SPEED := 0.005
const CAM_ZOOM_SPEED := 0.08
const CAM_MIN_DIST := 0.15
const CAM_MAX_DIST := 1.5
const CAM_MIN_PITCH := deg_to_rad(5.0)
const CAM_MAX_PITCH := deg_to_rad(85.0)

@onready var camera: Camera3D = $Camera3D

var _pages: Array[BezierSurface] = []
var _read_count: int = 0

var _dragging: bool = false
var _drag_index: Vector2i = Vector2i(-1, -1)
var _drag_plane: Plane

var _settling: bool = false
var _settle_timer: float = 0.0

var _orbiting: bool = false
var _cam_yaw: float = 0.0
var _cam_pitch: float = 0.0
var _cam_dist: float = 0.0


func _ready() -> void:
	var offset := CAM_START_POS - CAM_FOCUS
	_cam_dist = offset.length()
	_cam_pitch = asin(offset.y / _cam_dist)
	_cam_yaw = atan2(offset.x, offset.z)
	_update_camera()

	for i in PAGE_COUNT:
		var page := BezierSurface.new()
		page.size = PAGE_SIZE
		page.show_debug_handles = false
		page.show_boundary = false
		page.position = Vector3(0.0, _unread_height(i), 0.0)
		add_child(page)
		_pages.append(page)

	set_process_unhandled_input(true)


## Resting height for page [param i] while still unread: it sits on top of
## every unread page behind it (indices > i), a count that never changes
## as pages ahead of it get read, so this never needs recomputing.
func _unread_height(i: int) -> float:
	return float(PAGE_COUNT - 1 - i) * PAGE_THICKNESS


## Resting height once page [param i] has been read: it stacks on top of
## every page read before it (indices < i, all read earlier since pages
## are read in order), likewise fixed for life once it's read.
func _read_height(i: int) -> float:
	return float(i) * PAGE_THICKNESS


func _current_page() -> BezierSurface:
	if _read_count >= PAGE_COUNT:
		return null
	return _pages[_read_count]


func _process(delta: float) -> void:
	var page := _current_page()
	if page == null:
		return
	var leaning_unread := page.get_control_point(3, 3).x >= 0.0
	page.floor_height = 0.0 if leaning_unread else (_read_height(_read_count) - _unread_height(_read_count))

	if _settling:
		_settle_timer -= delta
		if _settle_timer <= 0.0:
			_settling = false
			if not leaning_unread:
				_read_count += 1


func _update_camera() -> void:
	var offset := Vector3(
		_cam_dist * cos(_cam_pitch) * sin(_cam_yaw),
		_cam_dist * sin(_cam_pitch),
		_cam_dist * cos(_cam_pitch) * cos(_cam_yaw),
	)
	camera.global_position = CAM_FOCUS + offset
	camera.look_at(CAM_FOCUS, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = event.pressed
			get_viewport().set_input_as_handled()
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_cam_dist = clampf(_cam_dist * (1.0 - CAM_ZOOM_SPEED), CAM_MIN_DIST, CAM_MAX_DIST)
			_update_camera()
			get_viewport().set_input_as_handled()
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_cam_dist = clampf(_cam_dist * (1.0 + CAM_ZOOM_SPEED), CAM_MIN_DIST, CAM_MAX_DIST)
			_update_camera()
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventMouseMotion and _orbiting:
		_cam_yaw -= event.relative.x * CAM_ORBIT_SPEED
		_cam_pitch = clampf(_cam_pitch + event.relative.y * CAM_ORBIT_SPEED, CAM_MIN_PITCH, CAM_MAX_PITCH)
		_update_camera()
		get_viewport().set_input_as_handled()
		return

	if _settling:
		return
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
	var page := _current_page()
	if page == null:
		return
	var idx := page.find_nearest_control_point(screen_pos, camera, PICK_PIXEL_RADIUS)
	if idx.x < 0:
		return
	_drag_index = idx
	_dragging = true
	page.start_drag(idx.x, idx.y)
	var world_pos := page.global_transform * page.get_control_point(idx.x, idx.y)
	var normal := -camera.global_transform.basis.z
	_drag_plane = Plane(normal, world_pos)
	get_viewport().set_input_as_handled()


func _update_drag(screen_pos: Vector2) -> void:
	var page := _current_page()
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit = _drag_plane.intersects_ray(from, dir)
	if hit == null:
		return
	var local_pos: Vector3 = page.global_transform.affine_inverse() * hit
	if page.is_overextended(_drag_index.x, _drag_index.y, local_pos):
		_end_drag()
		return
	page.drag_to(local_pos)


func _end_drag() -> void:
	_dragging = false
	_current_page().end_drag()
	_settling = true
	_settle_timer = TURN_DECIDE_DELAY
