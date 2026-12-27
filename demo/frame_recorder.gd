class_name FrameRecorder
extends Node
## Records what the headset sees, for looking at problems off the headset.
##
## A spectator camera follows the XR camera (the head) and renders the scene
## into an off-screen viewport; while recording, each frame is saved as a
## JPEG under user://recordings/<timestamp>/. Toggle with B on the right
## controller (a haptic pulse marks start and stop); recordings stop by
## themselves after MAX_SECONDS. Saving reads the frame back from the GPU,
## so the frame rate drops while it runs.

const SIZE := Vector2i(1280, 960)
const FPS := 20.0
const MAX_SECONDS := 15.0
const BUTTON := "by_button"
## Roughly a headset eye's field of view (vertical, degrees).
const FOV := 90.0

var _viewport: SubViewport
var _camera: Camera3D
var _head: XRCamera3D
var _right: XRController3D
var _recording := false
var _dir := ""
var _frame := 0
var _elapsed := 0.0
var _since_frame := 0.0
var _was_pressed := false


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = get_viewport().msaa_3d
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.near = 0.02
	_viewport.add_child(_camera)


func _process(delta: float) -> void:
	if not is_instance_valid(_head) or not is_instance_valid(_right):
		_find_nodes()
		if not is_instance_valid(_head):
			return
	_camera.global_transform = _head.global_transform

	var pressed := is_instance_valid(_right) and _right.is_button_pressed(BUTTON)
	if pressed and not _was_pressed:
		if _recording:
			_stop()
		else:
			_start()
	_was_pressed = pressed

	if not _recording:
		return
	_elapsed += delta
	_since_frame += delta
	if _elapsed >= MAX_SECONDS:
		_stop()
		return
	if _since_frame >= 1.0 / FPS:
		_since_frame = 0.0
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if _recording:
			_viewport.get_texture().get_image().save_jpg("%s/frame_%04d.jpg" % [_dir, _frame], 0.85)
			_frame += 1


func _find_nodes() -> void:
	var root := get_tree().root
	var heads := root.find_children("*", "XRCamera3D", true, false)
	if not heads.is_empty():
		_head = heads[0]
	for c in root.find_children("*", "XRController3D", true, false):
		if (c as XRController3D).tracker == &"right_hand":
			_right = c


func _start() -> void:
	_dir = "user://recordings/%s" % Time.get_datetime_string_from_system().replace(":", "-")
	DirAccess.make_dir_recursive_absolute(_dir)
	_frame = 0
	_elapsed = 0.0
	_since_frame = 1.0
	_recording = true
	_pulse()
	print("recorder: started ", ProjectSettings.globalize_path(_dir))


func _stop() -> void:
	_recording = false
	_pulse()
	print("recorder: stopped, %d frames in %s" % [_frame, ProjectSettings.globalize_path(_dir)])


func _pulse() -> void:
	if is_instance_valid(_right):
		_right.trigger_haptic_pulse("haptic", 0.0, 0.5, 0.15, 0.0)
