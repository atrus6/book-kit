class_name BookHandCut
extends SkeletonModifier3D
## While its hand holds the book, folds away any finger that goes into the
## book or out its far side (a thumb poking through the pages), so the hand
## reads as holding the book rather than passing through it.
##
## Runs after the finger tracking (a later sibling of TrackedHandModifier3D).
## For each finger it walks the joints out from the knuckle; at the first
## one past the book's surface, the bone leading to it is shortened along
## its length to end at the surface and everything beyond is scaled to
## nothing. Plain bone posing: a clipping shader did this per pixel, but in
## the Steam Frame's stereo pass it crashed the GPU driver.
##
## The surface comes from BookXRInteraction.get_hand_clip: past the book's
## underside if the palm is behind it, under its pages if in front.

## Scale given to folded-away bones (zero can upset skinning normals).
const FOLDED := 0.001
const FINGERS := ["Thumb", "Index", "Middle", "Ring", "Little"]
const JOINTS := ["Metacarpal", "Proximal", "Intermediate", "Distal", "Tip"]

var hand: XRController3D
## A BookXRInteraction (anything with get_hand_clip(hand)).
var interaction: Node

## Bone indices per finger, knuckle to tip.
var _chains: Array[PackedInt32Array] = []


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if not skeleton or not interaction or not is_instance_valid(hand):
		return
	var clip: Dictionary = interaction.get_hand_clip(hand)
	if clip.is_empty():
		return
	if _chains.is_empty():
		_find_chains(skeleton)
	var to_book: Transform3D = clip.world_to_book * skeleton.global_transform
	for chain in _chains:
		var prev_depth := 0.0
		for k in chain.size():
			var bone := chain[k]
			var depth := _depth(to_book * skeleton.get_bone_global_pose(bone).origin, clip)
			if depth <= 0.0:
				prev_depth = depth
				continue
			if k == 0:
				# The whole finger from its knuckle in: fold it all.
				skeleton.set_bone_pose_scale(bone, Vector3.ONE * FOLDED)
				break
			# Shorten the bone leading here to end at the surface, then fold
			# this joint (and so the rest of the finger) away.
			var lead := chain[k - 1]
			# (Coming in from off the book's footprint, it folds at the joint.)
			var reach := 1.0 if is_inf(prev_depth) else clampf(-prev_depth / (depth - prev_depth), FOLDED, 1.0)
			var scale := skeleton.get_bone_pose_scale(lead)
			skeleton.set_bone_pose_scale(lead, Vector3(scale.x, scale.y * reach, scale.z))
			skeleton.set_bone_pose_scale(bone, Vector3.ONE * FOLDED)
			break


## How far [param p] (book space) is past the cut surface: > 0 past it, < 0
## on the hand's side, -INF outside the book's footprint.
func _depth(p: Vector3, clip: Dictionary) -> float:
	var lo: Vector2 = clip.clip_min
	var hi: Vector2 = clip.clip_max
	if p.x < lo.x or p.x > hi.x or p.z < lo.y or p.z > hi.y:
		return -INF
	if clip.clip_side < 0.0:
		return p.y
	return _page_top(p.x, clip) - p.y


func _page_top(x: float, clip: Dictionary) -> float:
	var heights: PackedFloat32Array = clip.top_heights
	var x0: float = clip.top_x0
	var x1: float = clip.top_x1
	var t := clampf((x - x0) / maxf(x1 - x0, 1e-5), 0.0, 1.0) * (heights.size() - 1)
	var i := mini(int(t), heights.size() - 2)
	return lerpf(heights[i], heights[i + 1], t - i)


func _find_chains(skeleton: Skeleton3D) -> void:
	var prefix := "Left" if hand.tracker == &"left_hand" else "Right"
	for finger in FINGERS:
		var chain := PackedInt32Array()
		for joint in JOINTS:
			var bone := skeleton.find_bone(prefix + finger + joint)
			if bone >= 0:
				chain.append(bone)
		_chains.append(chain)
