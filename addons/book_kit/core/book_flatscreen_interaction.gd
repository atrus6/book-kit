class_name BookFlatscreenInteraction
extends Node
## Lightweight mouse-drag interaction for the book without a VR headset or
## the XR Input Simulator -- useful for fast iteration. This is not a second
## implementation of the turning/opening logic: it only ever produces a 3D
## book-local point and hands it to BookCoverController.pose_from_target or
## BookPageTurnController.pose_from_target, exactly like the VR hand path
## added in Phase 2.
##
## There are two grab zones, one on each side of the spine, and each one's
## meaning depends on the book's current state -- always "whatever is
## currently the outermost thing on that pile":
##  - Right zone (unread stack): the front cover while it isn't fully open,
##    otherwise the next unread page (a forward turn).
##  - Left zone (read stack): the front cover, to close it again, if nothing
##    has been read yet; otherwise the most recently read page (a backward
##    turn).
## This is what makes both "turn a page back the other way" and "close the
## cover again" possible -- both piles are always grabbable from their own
## outer edge, matching how a real book works, rather than only supporting
## one direction.
##
## Phase 1 simplification: rather than raycasting against a dedicated
## corner/handle collider (BookPageCorner, introduced in Phase 2 alongside
## XR Tools), this raycasts the mouse against a plane at the relevant
## element's current height and starts a drag if the hit lands in the outer
## fraction (near the fore-edge), which is enough to test the mechanic
## without a headset.

enum DragMode { NONE, COVER, PAGE }

const GRAB_ZONE_FRACTION := 0.6

var book: BookInstance
var camera: Camera3D

var _drag_mode: DragMode = DragMode.NONE
var _drag_plane_y: float = 0.0


func setup(p_book: BookInstance, p_camera: Camera3D) -> void:
	book = p_book
	camera = p_camera
	set_process_unhandled_input(true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_try_begin_drag(event.position)
		elif _drag_mode != DragMode.NONE:
			_end_drag()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _drag_mode != DragMode.NONE:
		_update_drag(event.position)
		get_viewport().set_input_as_handled()


func _try_begin_drag(screen_pos: Vector2) -> void:
	if not camera or not book:
		return

	# Right zone: cover (if not fully open) or the next unread page.
	if book.open_amount < 1.0:
		@warning_ignore("inference_on_variant")
		var hit := _raycast_to_plane(screen_pos, book.get_cover_closed_y())
		if hit != null and _in_zone(hit, 1.0):
			_start_cover_drag(hit, book.get_cover_closed_y())
			return
	elif book.pool.current_page_index < book.pool.get_sheet_count():
		var idx := book.pool.current_page_index
		@warning_ignore("inference_on_variant")
		var hit := _raycast_to_plane(screen_pos, book.pool.get_unread_y_for_index(idx))
		if hit != null and _in_zone(hit, 1.0):
			_start_page_drag(hit, book.pool.get_unread_y_for_index(idx), book.pool.get_active_page(), idx, 0.0, func() -> void: book.pool.advance())
			return

	# Left zone: cover-close (nothing read yet) or the top of the read pile.
	if book.pool.current_page_index == 0:
		if book.open_amount > 0.0:
			@warning_ignore("inference_on_variant")
			var hit := _raycast_to_plane(screen_pos, book.get_cover_open_surface_y())
			if hit != null and _in_zone(hit, -1.0):
				_start_cover_drag(hit, book.get_cover_open_surface_y())
				return
	else:
		var idx := book.pool.current_page_index - 1
		@warning_ignore("inference_on_variant")
		var hit := _raycast_to_plane(screen_pos, book.pool.get_read_y_for_index(idx))
		if hit != null and _in_zone(hit, -1.0):
			_start_page_drag(hit, book.pool.get_read_y_for_index(idx), book.pool.get_prev_page(), idx, 1.0, func() -> void: book.pool.retreat())
			return


func _start_cover_drag(hit: Vector3, plane_y: float) -> void:
	_drag_mode = DragMode.COVER
	_drag_plane_y = plane_y
	book.cover_controller.begin_drag()
	book.cover_controller.pose_from_target(hit)
	get_viewport().set_input_as_handled()


func _start_page_drag(hit: Vector3, plane_y: float, page: BookPage, idx: int, starting_side: float, commit_action: Callable) -> void:
	_drag_mode = DragMode.PAGE
	_drag_plane_y = plane_y
	book.turn_controller.begin_turn(page, idx, starting_side, commit_action)
	book.turn_controller.pose_from_target(hit)
	get_viewport().set_input_as_handled()


func _update_drag(screen_pos: Vector2) -> void:
	@warning_ignore("inference_on_variant")
	var hit := _raycast_to_plane(screen_pos, _drag_plane_y)
	if hit == null:
		return
	if _drag_mode == DragMode.COVER:
		book.cover_controller.pose_from_target(hit)
	else:
		book.turn_controller.pose_from_target(hit)


func _end_drag() -> void:
	if _drag_mode == DragMode.COVER:
		book.cover_controller.end_drag()
	elif _drag_mode == DragMode.PAGE:
		book.turn_controller.end_turn()
	_drag_mode = DragMode.NONE


## side: +1.0 for the right (unread) zone, -1.0 for the left (read) zone.
func _in_zone(hit: Vector3, side: float) -> bool:
	if side * hit.x < book.pool.page_width * GRAB_ZONE_FRACTION:
		return false
	return absf(hit.z) <= book.pool.page_height * 0.5


func _raycast_to_plane(screen_pos: Vector2, local_y: float) -> Variant:
	var world_point := book.to_global(Vector3(0.0, local_y, 0.0))
	var world_normal := book.global_transform.basis.y.normalized()
	var plane := Plane(world_normal, world_point)

	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit = plane.intersects_ray(from, dir)
	if hit == null:
		return null
	return book.to_local(hit)
