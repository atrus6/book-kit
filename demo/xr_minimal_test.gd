extends Node3D

@onready var start_xr: Node3D = $StartXR


func _ready() -> void:
	start_xr.xr_started.connect(func(): print("XR_MINIMAL_TEST: xr_started signal fired"))
	start_xr.xr_failed_to_start.connect(func(): print("XR_MINIMAL_TEST: xr_failed_to_start signal fired"))
	start_xr.xr_ended.connect(func(): print("XR_MINIMAL_TEST: xr_ended signal fired"))


func _process(_delta: float) -> void:
	if Engine.get_process_frames() % 120 == 0:
		print("XR_MINIMAL_TEST: still running, frame=", Engine.get_process_frames())
