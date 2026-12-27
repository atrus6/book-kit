class_name BookPageTurnController
extends Node
## The single entry point that drives a page turn, whether the point comes
## from a VR hand (BookXRInteraction) or a mouse drag
## (BookFlatscreenInteraction): both only produce a point in book-local
## space and call pose_from_target.
##
## A turn is physical. The pool's physics sheet (a BezierSurface) stands in
## for the page, bound at the page's own point on the spine and starting in
## its resting shape. The control point nearest where the page was grabbed
## follows the hand; the rest of the sheet swings around the spine under the
## sheet's own constraints. Let go, it falls onto whichever side it leans
## toward (its floor there is where the page rests on that stack), and once
## it has settled the side it landed on decides the turn: the other side
## from where it started commits, the same side cancels. The live sheets
## then take over again in their resting shapes.
##
## "Side" is 0 for the unread (right) stack and 1 for the read (left) one,
## whichever way the page is being turned.

signal turn_committed
signal turn_canceled

## Settled: the free control points' summed squared speed stays under this
## for SETTLE_HOLD seconds (or SETTLE_TIMEOUT passes).
const SETTLE_ENERGY := 0.0002
const SETTLE_HOLD := 0.15
const SETTLE_TIMEOUT := 3.0

var pool: BookPagePool

var _dragging: bool = false
var _settling: bool = false
var _grabbed: bool = false
var _sheet: BezierSurface
var _starting_side: float
var _commit_action: Callable


func setup(p_pool: BookPagePool) -> void:
	pool = p_pool


## Begin turning [param page] (sheet [param idx]). [param starting_side] is
## 0 if it starts unread (a forward turn: the active page) or 1 if it starts
## read (a backward turn: the top of the read stack). [param commit_action]
## runs only if the page comes to rest on the other side (typically
## pool.advance for a forward commit, pool.retreat for a backward one).
## Returns false (and does nothing) while another turn is still going.
func begin_turn(page: BookPage, idx: int, starting_side: float, commit_action: Callable) -> bool:
	if _dragging or _settling:
		return false
	_dragging = true
	_grabbed = false
	_starting_side = starting_side
	_commit_action = commit_action
	_sheet = pool.begin_physics_turn(page, idx, starting_side)
	return true


func is_turning() -> bool:
	return _dragging or _settling


## target_book_local: a point in BookInstance's local space (wherever the
## turning hand or cursor is). The first call picks the control point
## nearest it to hold.
func pose_from_target(target_book_local: Vector3) -> void:
	if not pool or not _dragging:
		return
	var local := target_book_local - _sheet.position
	if not _grabbed:
		var held := _nearest_free_point(local)
		_sheet.start_drag(held.x, held.y)
		_grabbed = true
	_sheet.drag_to(local)


func end_turn() -> void:
	if not _dragging:
		return
	_dragging = false
	_settling = true
	_sheet.end_drag()

	var tree := pool.get_tree()
	var elapsed := 0.0
	var still := 0.0
	while elapsed < SETTLE_TIMEOUT and still < SETTLE_HOLD:
		await tree.process_frame
		var dt := pool.get_process_delta_time()
		elapsed += dt
		still = still + dt if _sheet.get_kinetic_energy() < SETTLE_ENERGY else 0.0

	var committed := not is_equal_approx(pool.turning_side(), _starting_side)
	pool.end_physics_turn()
	_settling = false
	if committed:
		_commit_action.call()
		turn_committed.emit()
	else:
		pool.refresh()
		turn_canceled.emit()


func _nearest_free_point(local: Vector3) -> Vector2i:
	var points := _sheet.get_control_points()
	var grid := BezierSurface.GRID
	@warning_ignore("integer_division")
	var best := Vector2i(grid - 1, grid / 2)
	var best_d := INF
	for i in grid:
		for j in grid:
			var flat := i * grid + j
			if flat in _sheet.fixed_points:
				continue
			var d := points[flat].distance_squared_to(local)
			if d < best_d:
				best_d = d
				best = Vector2i(i, j)
	return best
