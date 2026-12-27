extends Node
## Main scene of the Steam Frame build (feature tag "frame"). Exported Godot
## templates refuse a scene path on the command line, so scripts/frame-run
## passes `-- --scene=res://...` and this switches to it.

const DEFAULT_SCENE := "res://demo/vr_book.tscn"


func _ready() -> void:
	var scene := DEFAULT_SCENE
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			scene = arg.trim_prefix("--scene=")
	print("frame_launcher: loading ", scene)
	# Outlives the scene change (the launcher doesn't): B on the right
	# controller records what the headset sees (see FrameRecorder).
	var recorder := FrameRecorder.new()
	recorder.name = "FrameRecorder"
	get_tree().root.add_child.call_deferred(recorder)
	get_tree().change_scene_to_file.call_deferred(scene)
