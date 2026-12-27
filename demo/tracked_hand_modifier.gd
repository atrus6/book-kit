class_name TrackedHandModifier3D
extends GXDKHandModifier3D
## GXDK's hand modifier, for a hand mesh parented to a plain XRController3D.
##
## GXDK only uses OpenXR hand tracking when the hand is a GXDKCollisionHand;
## under an XRController3D it always falls back to a trigger/grip curl. The
## Steam Frame's controllers report each finger through hand tracking (the
## controller data source: their touch sensors), so this reads the hand tracker
## directly and uses the curl only when that tracker has no data.
## The hand itself still follows the controller; only the fingers come from
## the tracker.

## Prints the right hand's raw joints every 3 s, in palm space and the palm in
## grip space (what fitted the anchor below to real Steam Frame data).
const DEBUG_DUMP := false

## -1 until the first frame, so the starting state is logged too.
var _was_tracked := -1
var _next_dump := 0


func _process_modification() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if not skeleton:
		return
	var parent := get_parent()
	while parent and not parent is XRNode3D:
		parent = parent.get_parent()
	if not parent or not (parent as XRNode3D).tracker in [&"left_hand", &"right_hand"]:
		return
	var side := "left" if (parent as XRNode3D).tracker == &"left_hand" else "right"

	var hand_tracker := XRServer.get_tracker("/user/hand_tracker/" + side) as XRHandTracker
	var tracked := hand_tracker != null and hand_tracker.has_tracking_data
	if int(tracked) != _was_tracked:
		_was_tracked = int(tracked)
		print("hand %s: fingers from %s" % [side,
			"hand tracking (source %d)" % hand_tracker.hand_tracking_source if tracked else "trigger/grip curl"])
	if tracked:
		if DEBUG_DUMP and side == "right" and Time.get_ticks_msec() >= _next_dump:
			_next_dump = Time.get_ticks_msec() + 3000
			_dump(hand_tracker, XRServer.get_tracker((parent as XRNode3D).tracker))
		_update_on_hand_tracker(skeleton, hand_tracker)
	else:
		_update_on_fallback(skeleton, XRServer.get_tracker((parent as XRNode3D).tracker))


## As GXDK's, with two fixes:
## - Joints are taken relative to the middle metacarpal and placed so it lands
##   on the mesh's own rest metacarpal. Godot's tracker already gives joints in
##   the humanoid bone axes this mesh uses (+Y along the bone), but its palm
##   frame has the fingers along +Y, where this mesh's skeleton has them along
##   -Z: relative to the palm, as GXDK does it, the whole hand comes out turned
##   a quarter turn and points back at the body.
## - A joint with no data still advances to the next joint (GXDK's `continue`
##   skips the increment, shifting every later finger).
func _update_on_hand_tracker(skeleton: Skeleton3D, hand_tracker: XRHandTracker) -> void:
	var bone_prefix := "Left" if hand_tracker.hand == XRHandTracker.TRACKER_HAND_LEFT else "Right"
	var middle_metacarpal_id := skeleton.find_bone(bone_prefix + "MiddleMetacarpal")
	if middle_metacarpal_id < 0:
		return
	var tracked_metacarpal := hand_tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL).orthonormalized()
	var to_skeleton := skeleton.get_bone_global_rest(middle_metacarpal_id) * tracked_metacarpal.affine_inverse()
	for joint in _bone_names.size():
		if hand_tracker.get_hand_joint_flags(joint) == 0:
			continue
		var bone_suffix := _bone_names[joint]
		var bone_idx := skeleton.find_bone(bone_prefix + bone_suffix)
		if bone_idx < 0:
			continue

		var joint_transform: Transform3D
		if keep_bone_length and bone_suffix in _fixed_position_bones:
			# Palm and wrist hang off the middle metacarpal, at the mesh's own offsets.
			joint_transform = skeleton.get_bone_global_rest(bone_idx)
		else:
			joint_transform = (to_skeleton * hand_tracker.get_hand_joint_transform(joint)).orthonormalized()

		var parent_idx := skeleton.get_bone_parent(bone_idx)
		if parent_idx >= 0:
			joint_transform = skeleton.get_bone_global_pose(parent_idx).inverse() * joint_transform

		if keep_bone_length and not bone_suffix in _fixed_position_bones:
			# Rotation only, so the mesh keeps its own bone lengths.
			skeleton.set_bone_pose_rotation(bone_idx, joint_transform.basis.get_rotation_quaternion())
		else:
			skeleton.set_bone_pose(bone_idx, joint_transform)


func _dump(hand_tracker: XRHandTracker, controller: XRPositionalTracker) -> void:
	var palm := hand_tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PALM)
	var inv := palm.affine_inverse()
	var v := func(x: Vector3) -> String: return "(%.3f %.3f %.3f)" % [x.x, x.y, x.z]
	var lines := ["DUMP right hand, in palm space (pos | -Z | +Y):"]
	# Palm, wrist, thumb metacarpal and tip, index proximal and tip, middle
	# metacarpal, proximal, intermediate and tip (XRHandTracker.HandJoint).
	for j in [0, 1, 2, 5, 7, 10, 11, 12, 13, 15]:
		var t := inv * hand_tracker.get_hand_joint_transform(j)
		lines.append("  %-2d %s | %s | %s  flags=%d" % [j, v.call(t.origin), v.call(-t.basis.z.normalized()),
			v.call(t.basis.y.normalized()), hand_tracker.get_hand_joint_flags(j)])
	if controller:
		var grip := controller.get_pose(&"grip")
		if grip:
			var g := grip.transform.affine_inverse() * palm
			lines.append("  palm in grip space: pos %s  -Z %s  +Y %s" % [v.call(g.origin), v.call(-g.basis.z), v.call(g.basis.y)])
	print("\n".join(lines))
