extends SceneTree

var _args := PackedStringArray()


func _initialize() -> void:
	_args = OS.get_cmdline_user_args()
	call_deferred("_run")


func _run() -> void:
	if _args.size() < 2:
		quit()
		return
	var scene_path := _args[0]
	var output_path := _args[1]
	var scene_resource := load(scene_path) as PackedScene
	if not scene_resource:
		push_error("Could not load scene: " + scene_path)
		quit()
		return
	root.size = Vector2i(1280, 720)
	var scene := scene_resource.instantiate()
	root.add_child(scene)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(output_path)
	quit()
