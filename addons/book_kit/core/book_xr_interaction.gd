class_name BookXRInteraction
extends Node3D

enum DragMode { NONE, COVER, PAGE_FORWARD, PAGE_BACKWARD, BOOK }

@export var book_path: NodePath
@export var left_hand_path: NodePath
@export var right_hand_path: NodePath
## Optional: a Node3D per hand to grab from (e.g. a pinch point between the
## fingertips). Left unset, the grab is at the controller's origin.
@export var left_grab_point_path: NodePath
@export var right_grab_point_path: NodePath
@export var grab_action: String = "grip"
@export var haptic_action: String = "haptic"
## A grip takes the whole book, so it needs a real squeeze: a natural pinch
## also lifts the grip to 0.73-0.76 on the Steam Frame, a grip goes past 0.95.
@export_range(0.0, 1.0) var grab_threshold: float = 0.85
@export_range(0.0, 1.0) var release_threshold: float = 0.6
@export var grab_distance: float = 0.065
## A pinch grabs too. [member pinch_action] (empty to ignore) is the
## controller's pinch input: the trigger, under the index finger, as
## OpenXR's hand interaction profile maps it.
@export var pinch_action: String = "trigger"
## A pinch only grazes the trigger (0.06 to 0.27 measured on the Steam
## Frame; it rests at 0), so it has its own, much lighter, thresholds.
@export_range(0.0, 1.0) var pinch_threshold: float = 0.12
@export_range(0.0, 1.0) var pinch_release_threshold: float = 0.05
## And with hand tracking (e.g. from the controllers' touch sensors), the
## thumb and index tips coming together: within [member pinch_distance] to
## grab, apart past [member pinch_release_distance] to let go.
@export var use_tracked_pinch: bool = true
## Holding a controller, thumb and index can't meet: on the Steam Frame a
## pinch measures 35 to 40 mm between the tips, a relaxed hold 55 mm and up.
@export var pinch_distance: float = 0.037
@export var pinch_release_distance: float = 0.044

var book: BookInstance
var _hands: Array[XRController3D] = []
var _modes: Dictionary = {}
var _pressed: Dictionary = {}
## Grab kinds: a grip takes the book, a pinch a page or the cover.
const GRIP := 0
const PINCH := 1
## Per hand: grip and pinch down, the kind of a press still looking for
## something to take, and the kind holding what it took.
var _grip_down: Dictionary = {}
var _pinch_down: Dictionary = {}
var _press_kind: Dictionary = {}
var _held_by: Dictionary = {}
var _grab_points: Dictionary = {}
## Holding the whole book: the book's transform relative to the hand, and
## the hand's recent motion (thrown on release).
var _book_offset := Transform3D.IDENTITY
var _book_prev := Transform3D.IDENTITY
var _book_velocity := Vector3.ZERO
var _book_spin := Vector3.ZERO
## How far the held book is pushed along its thickness to keep clear of the
## hand (see _clearance_push).
var _book_push := 0.0
## Which side of the held book the palm is on (see _clearance_push).
var _book_palm_below := true
## Seconds each hand has been pressing, and hands whose miss was logged.
var _press_time: Dictionary = {}
var _reported_miss: Dictionary = {}
## Optional: given an XRController3D, returns the hand's joints in that
## controller's space, palm first (TrackedHands.get_hand_points). With it, a
## held book keeps clear of the drawn hand instead of passing through it.
var hand_points_provider: Callable
## Logs, per hand every half second, the closest the tracked fingertips got
## and the highest trigger value (to tune the pinch thresholds).
const DEBUG_PINCH := false
## Logs each grab attempt and release with what drove it (grip, trigger,
## fingertip gap) and what it took hold of.
const LOG_GRABS := true
## How much of each frame's hand motion goes into the throw velocity.
const BOOK_THROW_SMOOTHING := 0.35
## Room left between a held book and the hand's joints (about a finger's
## half-thickness: joints sit inside the fingers).
const BOOK_CLEARANCE := 0.009
## How fast the push eases off when the hand stops needing it.
const BOOK_PUSH_EASE := 0.15
## After a grip or pinch starts, how long it keeps trying to take hold.
const GRAB_GRACE_SECONDS := 0.3
## Page heights handed to a hand clip shader (see get_hand_clip).
const CLIP_HEIGHT_SAMPLES := 16
var _pinch_log: Dictionary = {}
var _pinch_log_time := 0.0


func _ready() -> void:
	book = get_node_or_null(book_path) as BookInstance
	if not book:
		book = get_parent() as BookInstance
	var left := get_node_or_null(left_hand_path) as XRController3D
	var right := get_node_or_null(right_hand_path) as XRController3D
	if left:
		_hands.append(left)
		_grab_points[left] = left_grab_point_path
	if right:
		_hands.append(right)
		_grab_points[right] = right_grab_point_path


func _process(delta: float) -> void:
	if DEBUG_PINCH:
		_pinch_log_time += delta
		if _pinch_log_time >= 0.5:
			_pinch_log_time = 0.0
			for h: XRController3D in _pinch_log:
				print("pinch %s: closest tips %.1f mm, trigger %.2f, grabbing %s" % [h.name, _pinch_log[h][0] * 1000.0, _pinch_log[h][1], _pressed.get(h, false)])
			_pinch_log.clear()
	if not book:
		return
	for hand in _hands:
		# Grip and pinch are tracked apart: they mean different things (a
		# grip takes the book, a pinch a page or the cover).
		var was_grip: bool = _grip_down.get(hand, false)
		var was_pinch: bool = _pinch_down.get(hand, false)
		var grip := _grip_on(hand, was_grip)
		var pinch := _pinch_on(hand, was_pinch)
		_grip_down[hand] = grip
		_pinch_down[hand] = pinch
		_pressed[hand] = grip or pinch
		if DEBUG_PINCH:
			var entry: Array = _pinch_log.get(hand, [INF, 0.0])
			_pinch_log[hand] = [minf(entry[0], _tracked_pinch_gap(hand)), maxf(entry[1], hand.get_float(pinch_action))]

		if _modes.has(hand):
			# Held by whichever started it; letting that go releases.
			var holding := grip if _held_by[hand] == GRIP else pinch
			if holding:
				_drive(hand, delta)
			else:
				_release(hand)
			continue

		# A fresh grip (squeezed past the grip threshold) means the book; a
		# fresh pinch, a page or the cover. Grip wins if both start together.
		if grip and not was_grip:
			_start_press(hand, GRIP)
		elif pinch and not was_pinch and not grip:
			_start_press(hand, PINCH)
		var kind: int = _press_kind.get(hand, -1)
		var still_down := (kind == GRIP and grip) or (kind == PINCH and pinch)
		if not still_down:
			_press_kind.erase(hand)
			continue
		_press_time[hand] = _press_time.get(hand, 0.0) + delta
		# A grab starts from a fresh press (with a moment's grace to land on
		# target), not one held while the hand drifts into something.
		if _press_time[hand] <= GRAB_GRACE_SECONDS:
			_try_grab(hand, kind)


func _start_press(hand: XRController3D, kind: int) -> void:
	_press_kind[hand] = kind
	_press_time[hand] = 0.0
	_reported_miss.erase(hand)


func _try_grab(hand: XRController3D, kind: int) -> void:
	var local := book.to_local(_grab_position(hand))
	var candidate := _find_candidate(local, kind)
	if LOG_GRABS:
		if candidate != DragMode.NONE or not _reported_miss.has(hand):
			print("grab %s (%s): %s" % [hand.name, _grab_inputs(hand), DragMode.keys()[candidate] if candidate != DragMode.NONE else "nothing in reach at %s" % local.snapped(Vector3.ONE * 0.001)])
			_reported_miss[hand] = true
	if candidate == DragMode.NONE:
		return
	if candidate == DragMode.BOOK:
		if _mode_active(DragMode.BOOK):
			return
		_pick_up_book(hand)
	elif candidate == DragMode.COVER:
		if _mode_active(DragMode.COVER):
			return
		book.cover_controller.begin_drag()
	elif _mode_active(DragMode.PAGE_FORWARD) or _mode_active(DragMode.PAGE_BACKWARD):
		return
	elif candidate == DragMode.PAGE_FORWARD:
		var idx := book.pool.current_page_index
		if idx >= book.pool.get_sheet_count():
			return
		if not book.turn_controller.begin_turn(
			book.pool.get_active_page(), idx, 0.0, func() -> void: book.pool.advance()
		):
			return
	elif candidate == DragMode.PAGE_BACKWARD:
		var idx := book.pool.current_page_index - 1
		if idx < 0:
			return
		if not book.turn_controller.begin_turn(
			book.pool.get_prev_page(), idx, 1.0, func() -> void: book.pool.retreat()
		):
			return
	_modes[hand] = candidate
	_held_by[hand] = kind
	_press_kind.erase(hand)
	_pulse(hand)


func _drive(hand: XRController3D, delta: float) -> void:
	var mode: DragMode = _modes[hand]
	if mode == DragMode.BOOK:
		_carry_book(hand, delta)
		return
	var local := book.to_local(_grab_position(hand))
	if mode == DragMode.COVER:
		book.cover_controller.pose_from_target(local)
	else:
		book.turn_controller.pose_from_target(local)


func _release(hand: XRController3D) -> void:
	var mode: DragMode = _modes[hand]
	_modes.erase(hand)
	if LOG_GRABS:
		print("release %s (%s): %s" % [hand.name, _grab_inputs(hand), DragMode.keys()[mode]])
	if mode == DragMode.BOOK:
		_drop_book()
	elif mode == DragMode.COVER:
		book.cover_controller.end_drag()
	else:
		book.turn_controller.end_turn()
	_pulse(hand)


## What a grab of [param kind] at [param local] (book space) takes: a grip,
## the book (anywhere on it); a pinch, the cover or a page by its edge.
func _find_candidate(local: Vector3, kind: int) -> DragMode:
	if kind == GRIP:
		if book.get_local_bounds().grow(grab_distance * 0.5).has_point(local):
			return DragMode.BOOK
		return DragMode.NONE
	var profile := book.style_profile
	var cover_size := profile.get_cover_size_m()
	var page_width := book.pool.page_width
	var page_height := book.pool.page_height
	var half_height := page_height * 0.5

	if book.open_amount < 0.98:
		var surface_y := book.get_cover_surface_y()
		if absf(local.x - cover_size.x) <= grab_distance \
			and absf(local.y - surface_y) <= grab_distance \
			and absf(local.z) <= half_height + grab_distance:
			return DragMode.COVER

	if book.open_amount > 0.9:
		var idx := book.pool.current_page_index
		if idx < book.pool.get_sheet_count():
			var y := book.pool.get_unread_y_for_index(idx)
			if absf(local.x - page_width) <= grab_distance \
				and absf(local.y - y) <= grab_distance \
				and absf(local.z) <= half_height + grab_distance:
				return DragMode.PAGE_FORWARD
		var prev := idx - 1
		if prev >= 0:
			var y := book.pool.get_read_y_for_index(prev)
			if absf(local.x + page_width) <= grab_distance \
				and absf(local.y - y) <= grab_distance \
				and absf(local.z) <= half_height + grab_distance:
				return DragMode.PAGE_BACKWARD
	return DragMode.NONE


func _mode_active(mode: DragMode) -> bool:
	for held_mode in _modes.values():
		if held_mode == mode:
			return true
	return false


func _pulse(hand: XRController3D) -> void:
	if hand.has_method("trigger_haptic_pulse"):
		hand.trigger_haptic_pulse(haptic_action, 0.0, 0.22, 0.045, 0.0)


## Where [param hand] grabs from: its grab point node if one was given (looked
## up each time, so it may be created after this node is ready), else the
## controller's origin.
func _grab_position(hand: XRController3D) -> Vector3:
	var path: NodePath = _grab_points.get(hand, NodePath())
	if not path.is_empty():
		var point := get_node_or_null(path) as Node3D
		if point:
			return point.global_position
	return hand.global_position


## Whether [param hand]'s grip is squeezed ([param was_down] picks the
## release threshold, so it doesn't flicker at the edge).
func _grip_on(hand: XRController3D, was_down: bool) -> bool:
	return hand.get_float(grab_action) > (release_threshold if was_down else grab_threshold)


## Whether [param hand] is pinching: a light trigger touch or the tracked
## thumb and index tips together.
func _pinch_on(hand: XRController3D, was_down: bool) -> bool:
	var limit := pinch_release_threshold if was_down else pinch_threshold
	if not pinch_action.is_empty() and hand.get_float(pinch_action) > limit:
		return true
	if use_tracked_pinch:
		return _tracked_pinch_gap(hand) < (pinch_release_distance if was_down else pinch_distance)
	return false


## Distance between the thumb and index fingertips of [param hand] from the
## hand tracker, or INF without tracking data.
func _tracked_pinch_gap(hand: XRController3D) -> float:
	var side := "left" if hand.tracker == &"left_hand" else "right"
	var tracker := XRServer.get_tracker("/user/hand_tracker/" + side) as XRHandTracker
	if not tracker or not tracker.has_tracking_data:
		return INF
	var thumb := tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_THUMB_TIP).origin
	var index := tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
	return thumb.distance_to(index)


## Takes the book in [param hand]: it keeps the pose it had relative to the
## hand when grabbed, and stops simulating while held.
func _pick_up_book(hand: XRController3D) -> void:
	_book_offset = hand.global_transform.affine_inverse() * book.global_transform
	_book_prev = book.global_transform
	_book_velocity = Vector3.ZERO
	_book_spin = Vector3.ZERO
	_book_push = 0.0
	book.freeze = true


func _carry_book(hand: XRController3D, delta: float) -> void:
	var held := hand.global_transform * _book_offset
	# Out of the hand: applied at once when more is needed (never a frame
	# with fingers through the pages), eased off when less is.
	var push := _clearance_push(hand, held)
	if absf(push) > absf(_book_push) or signf(push) != signf(_book_push):
		_book_push = push
	else:
		_book_push = lerpf(_book_push, push, BOOK_PUSH_EASE)
	var next := held.translated_local(Vector3(0.0, _book_push, 0.0))
	if delta > 0.0:
		# Smoothed, so a jittery last frame doesn't decide the throw.
		var velocity := (next.origin - _book_prev.origin) / delta
		var turn := (next.basis * _book_prev.basis.inverse()).orthonormalized().get_rotation_quaternion()
		var spin := turn.get_axis() * turn.get_angle() / delta if turn.get_angle() > 1e-5 else Vector3.ZERO
		_book_velocity = _book_velocity.lerp(velocity, BOOK_THROW_SMOOTHING)
		_book_spin = _book_spin.lerp(spin, BOOK_THROW_SMOOTHING)
	book.global_transform = next
	_book_prev = next


## Lets the book go as a physics body, moving as the hand was.
func _drop_book() -> void:
	book.freeze = false
	book.linear_velocity = _book_velocity
	book.angular_velocity = _book_spin
	book.sleeping = false


## How far to move the book held at [param held] along its own thickness
## (+Y, the way the pages face) so [param hand] sits outside it: the hand's
## joints are checked against the book's surfaces where they are (the open
## pages' curved top, or the closed block), and the book is moved to the side
## the palm is on, just far enough that every joint over the book is past
## its surface. 0 when nothing is in the way.
func _clearance_push(hand: XRController3D, held: Transform3D) -> float:
	if not hand_points_provider.is_valid():
		return 0.0
	var points: PackedVector3Array = hand_points_provider.call(hand)
	if points.is_empty():
		return 0.0
	var to_book := held.affine_inverse() * hand.global_transform
	var open := book.open_amount > 0.98
	var bounds := book.get_local_bounds()
	var curves: Array[PackedVector2Array] = book.pool.top_curves() if open else []
	var half_page := book.pool.page_height * 0.5 + BOOK_CLEARANCE

	var palm := to_book * points[0]
	var palm_top := _book_top_at(palm.x, open, bounds, curves)
	var palm_below := palm.y < palm_top * 0.5
	_book_palm_below = palm_below
	var push := 0.0
	for p in points:
		var local := to_book * p
		if absf(local.z) > half_page or local.x < bounds.position.x - BOOK_CLEARANCE or local.x > bounds.end.x + BOOK_CLEARANCE:
			continue
		if palm_below:
			# Behind the book: every joint past its underside.
			push = maxf(push, local.y + BOOK_CLEARANCE)
		else:
			# In front: every joint above the pages.
			push = minf(push, local.y - _book_top_at(local.x, open, bounds, curves) - BOOK_CLEARANCE)
	return push


## Height of the book's upper surface at [param x] (its own space).
func _book_top_at(x: float, open: bool, bounds: AABB, curves: Array[PackedVector2Array]) -> float:
	if not open:
		return bounds.end.y
	var top := book.style_profile.get_board_thickness_m()
	for curve in curves:
		if curve.size() >= 2:
			top = maxf(top, BookSpine.height_on(curve, x))
	return top


func _grab_inputs(hand: XRController3D) -> String:
	return "grip %.2f, trigger %.2f, tips %.0f mm" % [
		hand.get_float(grab_action),
		hand.get_float(pinch_action) if not pinch_action.is_empty() else 0.0,
		_tracked_pinch_gap(hand) * 1000.0]


## How [param hand]'s drawing should be cut while it holds the book (for
## hiding the fingers inside the book or out its far side, as BookHandCut
## does):
## empty when it isn't holding the book, else world_to_book (Transform3D),
## clip_min / clip_max (the footprint's X and Z in book space), clip_side
## (-1 palm behind: cut past the underside; +1 in front: cut under the
## pages), top_heights (the pages' height at 16 even steps from top_x0 to
## top_x1).
func get_hand_clip(hand: XRController3D) -> Dictionary:
	if _modes.get(hand, DragMode.NONE) != DragMode.BOOK:
		return {}
	var bounds := book.get_local_bounds().grow(BOOK_CLEARANCE)
	var open := book.open_amount > 0.98
	var curves: Array[PackedVector2Array] = book.pool.top_curves() if open else []
	var heights := PackedFloat32Array()
	for k in CLIP_HEIGHT_SAMPLES:
		var x := lerpf(bounds.position.x, bounds.end.x, float(k) / float(CLIP_HEIGHT_SAMPLES - 1))
		heights.append(_book_top_at(x, open, bounds, curves))
	return {
		"world_to_book": book.global_transform.affine_inverse(),
		"clip_min": Vector2(bounds.position.x, bounds.position.z),
		"clip_max": Vector2(bounds.end.x, bounds.end.z),
		"clip_side": -1.0 if _book_palm_below else 1.0,
		"top_heights": heights,
		"top_x0": bounds.position.x,
		"top_x1": bounds.end.x,
	}
