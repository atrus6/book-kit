class_name TrackedHands
extends Node
## Finger-tracked hands for two XRController3Ds carrying GXDK hand models.
##
## Adds a TrackedHandModifier3D to each hand's skeleton (in code: a node
## placed inside the instanced, non-editable hand model in a scene is dropped
## when the scene is exported) and keeps a "PinchPoint" Node3D on each
## controller, between the thumb and index tips of the hand as it's drawn.
## Point grab code at those nodes (BookXRInteraction's grab point paths) to
## grab where the fingers are rather than at the controller's origin.

@export var left_hand_path: NodePath
@export var right_hand_path: NodePath
## Optional BookXRInteraction to hand the tracked finger joints to, so a
## held book can keep clear of the fingers (see hand_points_provider).
@export var interaction_path: NodePath

## Pinch point for each controller, keyed by the XRController3D.
var pinch_points: Dictionary = {}

var _skeletons: Dictionary = {}
var _thumb_tips: Dictionary = {}
var _index_tips: Dictionary = {}
## Bones checked against a held book: all but the thumb (which rests on the
## front of the pages when holding a book).
var _body_bones: Dictionary = {}
## Those bones' positions in their controller's space, as last drawn.
var _hand_points: Dictionary = {}
## Each hand's BookHandCut (folding fingers away from a held book), and
## the interaction they ask what to cut.
var _cuts: Dictionary = {}
var _interaction: Node


func _ready() -> void:
	for path in [left_hand_path, right_hand_path]:
		var hand := get_node_or_null(path) as XRController3D
		if hand:
			_setup(hand)
	_interaction = get_node_or_null(interaction_path)
	for cut: BookHandCut in _cuts.values():
		cut.interaction = _interaction
	if _interaction and "hand_points_provider" in _interaction:
		_interaction.hand_points_provider = get_hand_points


func get_pinch_point(hand: XRController3D) -> Node3D:
	return pinch_points.get(hand)


func _setup(hand: XRController3D) -> void:
	var found := hand.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_warning("TrackedHands: no hand skeleton under %s" % hand.name)
		return
	var skeleton: Skeleton3D = found[0]
	var prefix := "Left" if hand.tracker == &"left_hand" else "Right"
	_skeletons[hand] = skeleton
	_thumb_tips[hand] = skeleton.find_bone(prefix + "ThumbTip")
	_index_tips[hand] = skeleton.find_bone(prefix + "IndexTip")
	# The palm first (this mesh has no palm bone: its middle metacarpal, mid-
	# palm), as a held book is pushed out to whichever side the palm is on.
	var bones := PackedInt32Array([skeleton.find_bone(prefix + "MiddleMetacarpal")])
	for b in skeleton.get_bone_count():
		if b != bones[0] and not skeleton.get_bone_name(b).contains("Thumb"):
			bones.append(b)
	_body_bones[hand] = bones
	_hand_points[hand] = PackedVector3Array()


	var modifier := TrackedHandModifier3D.new()
	modifier.name = "HandModifier"
	skeleton.add_child(modifier)
	# After the tracking, so it folds the fingers as tracked.
	var cut := BookHandCut.new()
	cut.name = "BookHandCut"
	cut.hand = hand
	skeleton.add_child(cut)
	_cuts[hand] = cut

	var pinch := Node3D.new()
	pinch.name = "PinchPoint"
	hand.add_child(pinch)
	pinch_points[hand] = pinch
	_place_pinch(hand)
	# Modifier results (the tracked fingers) are only visible to bone reads
	# while the skeleton updates; read anywhere else, the bones are back at
	# their open rest pose. So the pinch point is placed then.
	skeleton.skeleton_updated.connect(_place_pinch.bind(hand))


func _place_pinch(hand: XRController3D) -> void:
	var skeleton: Skeleton3D = _skeletons[hand]
	var thumb := skeleton.get_bone_global_pose(_thumb_tips[hand]).origin
	var index := skeleton.get_bone_global_pose(_index_tips[hand]).origin
	var pinch: Node3D = pinch_points[hand]
	pinch.global_position = skeleton.global_transform * ((thumb + index) * 0.5)
	# The rest of the hand, for keeping a held book clear of it.
	var to_hand := hand.global_transform.affine_inverse() * skeleton.global_transform
	var points := PackedVector3Array()
	for b in _body_bones[hand]:
		points.append(to_hand * skeleton.get_bone_global_pose(b).origin)
	_hand_points[hand] = points


## The hand's joints (palm first, no thumb) in [param hand]'s own space, as last
## drawn with the tracked fingers.
func get_hand_points(hand: XRController3D) -> PackedVector3Array:
	return _hand_points.get(hand, PackedVector3Array())


