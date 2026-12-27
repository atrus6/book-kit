class_name BookInstance
extends RigidBody3D

@export var style_profile: BookStyleProfile
@export var document: BookDocument
@export_file("*.epub") var epub_path: String = ""
@export_range(0.0, 1.0) var open_amount: float = 0.0:
	set(value):
		open_amount = clampf(value, 0.0, 1.0)
		_update_cover_front_pose()

## Segments along the spine mesh's outside.
const SPINE_SEGMENTS := 12

var pool: BookPagePool
var turn_controller: BookPageTurnController
var cover_controller: BookCoverController

var _cover_front_pivot: Node3D
var _spine_mesh: MeshInstance3D
var _spine_label: Node3D
var _spine_label_text: Label3D
var _cover_title_label: Label3D
var _collision_shape: CollisionShape3D
var _cover_material: StandardMaterial3D


func _ready() -> void:
	if not style_profile:
		style_profile = BookStyleProfile.new()
	if not document and not epub_path.is_empty():
		document = BookEpubParser.parse(epub_path)
	if document:
		var pages := document.get_paginated_pages(style_profile)
		if pages.size() > 0 and pages.size() != style_profile.page_count:
			style_profile = style_profile.duplicate()
			style_profile.page_count = maxi(pages.size(), 2)
	_build()


func _build() -> void:
	var trim := style_profile.get_trim_size_m()
	var page_width := trim.x
	var page_height := trim.y
	var board_t := style_profile.get_board_thickness_m()
	var stack_t := style_profile.get_stack_thickness_m()
	var max_thickness := board_t * 2.0 + stack_t

	_build_collision(page_width, page_height, max_thickness)
	_build_covers(board_t)
	_build_grab_point(max_thickness)

	pool = BookPagePool.new()
	pool.name = "PagePool"
	add_child(pool)
	pool.setup(style_profile, board_t, board_t)
	if document:
		pool.set_document(document, document.get_paginated_pages(style_profile))

	turn_controller = BookPageTurnController.new()
	turn_controller.name = "PageTurnController"
	add_child(turn_controller)
	turn_controller.setup(pool)

	cover_controller = BookCoverController.new()
	cover_controller.name = "CoverController"
	add_child(cover_controller)
	cover_controller.setup(self)

	_update_cover_front_pose()


func _build_grab_point(max_thickness: float) -> void:
	var grab := Node3D.new()
	grab.name = "GrabPointSpine"
	grab.position = Vector3(0.0, max_thickness * 0.5, 0.0)
	var gxdk_script := "res://addons/godot-xr-development-kit/components/decorators/gxdk_grab_point.gd"
	if ResourceLoader.exists(gxdk_script):
		var script := load(gxdk_script)
		if script:
			grab.set_script(script)
	add_child(grab)


func _build_collision(page_width: float, page_height: float, max_thickness: float) -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(page_width, max_thickness, page_height)
	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "CollisionShape3D"
	_collision_shape.shape = shape
	_collision_shape.position = Vector3(page_width * 0.5, max_thickness * 0.5, 0.0)
	add_child(_collision_shape)
	_update_collision(open_amount)


func _build_covers(board_t: float) -> void:
	var cover_size := style_profile.get_cover_size_m()
	var _page_height := style_profile.get_trim_size_m().y
	_cover_material = BookGenerator.build_cover_material(style_profile)

	var cover_back := MeshInstance3D.new()
	cover_back.name = "CoverBack"
	cover_back.mesh = BookGenerator.build_beveled_box_mesh(Vector3(cover_size.x, board_t, cover_size.y), style_profile.get_cover_bevel_m())
	cover_back.set_surface_override_material(0, _cover_material)
	cover_back.position = Vector3(cover_size.x * 0.5, board_t * 0.5, 0.0)
	add_child(cover_back)

	_cover_front_pivot = Node3D.new()
	_cover_front_pivot.name = "CoverFrontPivot"
	add_child(_cover_front_pivot)

	var cover_front := MeshInstance3D.new()
	cover_front.name = "CoverFrontMesh"
	cover_front.mesh = BookGenerator.build_beveled_box_mesh(Vector3(cover_size.x, board_t, cover_size.y), style_profile.get_cover_bevel_m())
	cover_front.set_surface_override_material(0, _cover_material)
	# The pivot is the board's inner edge at the spine; closed, the board
	# lies on top of the pages (+Y), open it's flipped over onto the table.
	cover_front.position = Vector3(cover_size.x * 0.5, board_t * 0.5, 0.0)
	_cover_front_pivot.add_child(cover_front)

	_spine_mesh = MeshInstance3D.new()
	_spine_mesh.name = "SpineMesh"
	# The mesh is rebuilt as the spine moves (_update_spine); keep the material.
	_spine_mesh.material_override = _cover_material
	add_child(_spine_mesh)

	_build_spine_label()
	_build_cover_title(cover_size)


func _build_spine_label() -> void:
	if not style_profile.show_spine_label:
		return
	var label_width := style_profile.spine_label_width_mm * 0.001
	var label_height := style_profile.spine_label_height_mm * 0.001
	if label_width <= 0.0 or label_height <= 0.0:
		return
	_spine_label = Node3D.new()
	_spine_label.name = "SpineLabel"
	add_child(_spine_label)

	var plaque := MeshInstance3D.new()
	plaque.name = "SpineLabelPlaque"
	plaque.mesh = BookGenerator.build_beveled_box_mesh(Vector3(0.0008, label_height, label_width), 0.00025)
	plaque.set_surface_override_material(0, BookGenerator.build_label_material(style_profile))
	_spine_label.add_child(plaque)

	if not style_profile.spine_label_text.is_empty():
		_spine_label_text = Label3D.new()
		_spine_label_text.name = "SpineLabelText"
		_spine_label_text.text = style_profile.spine_label_text
		_spine_label_text.font = style_profile.title_font
		_spine_label_text.font_size = style_profile.spine_label_font_size
		_spine_label_text.pixel_size = 0.00026
		_spine_label_text.width = label_width / _spine_label_text.pixel_size
		_spine_label_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_spine_label_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_spine_label_text.modulate = style_profile.spine_label_text_color
		_spine_label_text.rotation_degrees = Vector3(0.0, -90.0, 0.0)
		_spine_label_text.position = Vector3.ZERO
		_spine_label_text.double_sided = true
		_spine_label.add_child(_spine_label_text)


func _build_cover_title(cover_size: Vector2) -> void:
	if not style_profile.show_cover_title or style_profile.title_text.is_empty():
		return
	_cover_title_label = Label3D.new()
	_cover_title_label.name = "CoverTitle"
	_cover_title_label.text = style_profile.title_text
	_cover_title_label.font = style_profile.title_font
	_cover_title_label.font_size = 42
	_cover_title_label.pixel_size = 0.00032
	_cover_title_label.width = cover_size.x / _cover_title_label.pixel_size
	_cover_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cover_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cover_title_label.modulate = style_profile.foil_color
	_cover_title_label.position = Vector3(cover_size.x * 0.5, style_profile.get_board_thickness_m() + 0.0006, 0.0)
	_cover_title_label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_cover_title_label.double_sided = true
	_cover_front_pivot.add_child(_cover_title_label)


func _update_cover_front_pose() -> void:
	if not _cover_front_pivot or not style_profile or not pool:
		return
	pool.set_open_amount(open_amount)
	var hinge := pool.spine.front_hinge()
	_cover_front_pivot.position = Vector3(hinge.x, hinge.y, 0.0)
	_cover_front_pivot.rotation = Vector3(0.0, 0.0, PI * open_amount)
	_update_spine()
	_update_spine_label()
	_update_collision(open_amount)


## The spine's covering: from the back board's edge to the front board's
## along the spine, a board's thickness thick on the outside, bowed out
## while the book is closed (the rounded back) and flattening as it opens.
func _update_spine() -> void:
	if not _spine_mesh or not style_profile:
		return
	_spine_mesh.mesh = BookGenerator.build_prism_mesh(_spine_outline(), style_profile.get_cover_size_m().y)


func _spine_outline() -> PackedVector2Array:
	var spine := pool.spine
	var board_t := style_profile.get_board_thickness_m()
	var along := spine.direction()
	var outward := -spine.leave_direction()
	var start := spine.back_hinge() - along * board_t
	var run := spine.length + board_t * 2.0
	var bulge := style_profile.get_spine_bulge_m() * (1.0 - 0.7 * open_amount)
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for i in SPINE_SEGMENTS + 1:
		var t := float(i) / float(SPINE_SEGMENTS)
		var p := start + along * run * t
		inner.append(p)
		outer.append(p + outward * (board_t + bulge * sin(PI * t)))
	outer.reverse()
	inner.append_array(outer)
	return inner


## The label sits on the middle of the spine's outside, turning with it.
func _update_spine_label() -> void:
	if not _spine_label:
		return
	_spine_label.visible = open_amount < 0.82
	if not _spine_label.visible:
		return
	var spine := pool.spine
	var board_t := style_profile.get_board_thickness_m()
	var middle := spine.back_hinge() + spine.direction() * spine.length * 0.5
	var bulge := style_profile.get_spine_bulge_m() * (1.0 - 0.7 * open_amount)
	var outside := middle - spine.leave_direction() * (board_t + bulge + 0.0004)
	_spine_label.position = Vector3(outside.x, outside.y, 0.0)
	_spine_label.rotation = Vector3(0.0, 0.0, spine.start_angle())
	if _spine_label_text:
		_spine_label_text.position = Vector3(-0.0007, 0.0, 0.0)


func _update_collision(p_open: float) -> void:
	if not _collision_shape or not style_profile:
		return
	var cover_size := style_profile.get_cover_size_m()
	var box := _collision_shape.shape as BoxShape3D
	if not box:
		return
	box.size.x = cover_size.x * (1.0 + p_open)
	_collision_shape.position.x = cover_size.x * 0.5 * (1.0 - p_open)


func set_cover_color(color: Color) -> void:
	if _cover_material:
		_cover_material.albedo_color = color


func set_document(p_document: BookDocument) -> void:
	document = p_document
	if not pool:
		return
	if document:
		pool.set_document(document, document.get_paginated_pages(style_profile))
	else:
		pool.set_document(null)


func load_epub(path: String) -> void:
	var loaded := BookEpubParser.parse(path)
	if loaded:
		set_document(loaded)


func get_cover_closed_y() -> float:
	return style_profile.get_board_thickness_m() + style_profile.get_stack_thickness_m()


func get_cover_open_y() -> float:
	return 0.0


func get_cover_open_surface_y() -> float:
	return style_profile.get_board_thickness_m()


func get_cover_surface_y() -> float:
	if not _cover_front_pivot or not style_profile:
		return 0.0
	# The board's upward face: its outside while closed (a board above the
	# spine edge), its inside once open (the spine edge itself, on top).
	return _cover_front_pivot.position.y + style_profile.get_board_thickness_m() * maxf(cos(PI * open_amount), 0.0)


## The book's extent in its own space (its collision box, which follows the
## cover open), for picking it up.
func get_local_bounds() -> AABB:
	if not _collision_shape:
		return AABB()
	var box := _collision_shape.shape as BoxShape3D
	return AABB(_collision_shape.position - box.size * 0.5, box.size)
