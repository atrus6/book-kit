extends Node3D

const GRAB_START_THRESHOLD := 0.8
const GRAB_HOLD_THRESHOLD := 0.6
const GRAB_MAX_DIST := 0.08
const MOVE_SPEED := 1.0
const MOVE_DEADZONE := 0.15
## Logs each grip press and release: grip, pinch point, nearest sheet point.
const DEBUG_GRAB := false

@onready var sheet: BezierSurface = $BezierSurface
@onready var player: Node3D = $Player
@onready var camera: XRCamera3D = $Player/XROrigin3D/XRCamera3D
@onready var left_hand: XRController3D = $Player/XROrigin3D/LeftHand
@onready var right_hand: XRController3D = $Player/XROrigin3D/RightHand

var _holding_hand: XRController3D = null
var _was_pressed: Dictionary = {}
var _hands: TrackedHands


func _ready() -> void:
	sheet.fixed_points = []
	_hands = TrackedHands.new()
	_hands.name = "TrackedHands"
	_hands.left_hand_path = left_hand.get_path()
	_hands.right_hand_path = right_hand.get_path()
	add_child(_hands)


func _pinch_position(hand: XRController3D) -> Vector3:
	return _hands.get_pinch_point(hand).global_position


func _process(delta: float) -> void:
	_update_movement(delta)
	_update_hand(left_hand)
	_update_hand(right_hand)


func _update_movement(delta: float) -> void:
	var input := (left_hand.get_vector2("primary") + right_hand.get_vector2("primary")).limit_length(1.0)
	if input.length() < MOVE_DEADZONE:
		return
	var forward := -camera.global_basis.z
	var right := camera.global_basis.x
	forward.y = 0.0
	right.y = 0.0
	var move := (forward.normalized() * input.y + right.normalized() * input.x) * MOVE_SPEED * delta
	player.global_position += move


func _update_hand(hand: XRController3D) -> void:
	var grip := hand.get_float("grip")
	var was_pressed: bool = _was_pressed.get(hand, false)
	var threshold := GRAB_HOLD_THRESHOLD if was_pressed else GRAB_START_THRESHOLD
	var pressed := grip > threshold
	_was_pressed[hand] = pressed

	var pinch_pos := _pinch_position(hand)
	if DEBUG_GRAB and pressed != was_pressed:
		var near := sheet.find_nearest_control_point_3d(pinch_pos, 10.0)
		var near_pos := sheet.global_transform * sheet.get_control_point(near.x, near.y) if near.x >= 0 else Vector3.INF
		print("grab %s: %s grip=%.2f pinch=%s controller=%s nearest point %s at %.3f m (limit %.2f)" % [
			hand.name, "press" if pressed else "release", grip, pinch_pos.snapped(Vector3.ONE * 0.001),
			hand.global_position.snapped(Vector3.ONE * 0.001), near, pinch_pos.distance_to(near_pos), GRAB_MAX_DIST])

	if pressed and _holding_hand == null:
		var idx := sheet.find_nearest_control_point_3d(pinch_pos, GRAB_MAX_DIST)
		if idx.x >= 0:
			_holding_hand = hand
			sheet.start_drag(idx.x, idx.y)
	elif not pressed and _holding_hand == hand:
		_holding_hand = null
		sheet.end_drag()

	if _holding_hand == hand:
		var inv := sheet.global_transform.affine_inverse()
		var local_pos: Vector3 = inv * pinch_pos
		var local_basis: Basis = inv.basis * hand.global_transform.basis
		var local_still_anchor: Vector3 = inv * hand.global_transform.origin
		sheet.drag_to_oriented(local_pos, local_basis, local_still_anchor)
