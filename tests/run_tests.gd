extends SceneTree

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_profile()
	_test_paginator()
	_test_epub()
	_test_spine()
	_test_meshes()
	await _test_book()
	await _test_turn()
	await _test_grab_intent()
	if _failures == 0:
		print("BOOK KIT TESTS: PASS")
		quit(0)
	else:
		print("BOOK KIT TESTS: ", _failures, " FAILURE(S)")
		quit(1)


func _test_profile() -> void:
	var profile := BookStyleProfile.new()
	profile.page_count = 160
	_check(profile.get_trim_size_m().x > 0.0, "trim width")
	_check(profile.get_sheet_count() == 80, "sheet count for 160 pages")
	_check(profile.get_cover_size_m().x > profile.get_trim_size_m().x, "cover overhang")
	_check(profile.get_page_texture_size().y > profile.get_page_texture_size().x, "page texture aspect")
	profile.page_count = 3
	_check(profile.get_sheet_count() == 2, "odd page count uses two sheets")
	_check(is_equal_approx(profile.get_stack_thickness_m(), 0.0004), "odd page stack thickness")


func _test_paginator() -> void:
	var text := ""
	for i in 20:
		text += "The quick brown fox jumps over the lazy dog. This line is long enough to wrap across the page and exercise the paginator. "
	var pages := BookPaginator.paginate(text, null)
	_check(pages.size() > 1, "paginator produces multiple pages")
	_check(not pages[0].is_empty(), "paginator first page has text")


func _test_epub() -> void:
	var doc := BookEpubParser.parse("res://demo/sample_book.epub")
	_check(doc != null, "sample EPUB parses")
	if not doc:
		return
	_check(doc.title == "The Little Book of Pages", "sample EPUB title")
	_check(doc.raw_text.length() > 100, "sample EPUB text")
	var pages := doc.get_paginated_pages(BookStyleProfile.new())
	_check(pages.size() >= 1, "sample EPUB paginates")
	if FileAccess.file_exists("res://alice-in-wonderland.epub"):
		var alice := BookEpubParser.parse("res://alice-in-wonderland.epub")
		_check(alice != null, "Alice EPUB parses")
		if alice:
			_check(alice.title.contains("Alice"), "Alice title")
			_check(alice.cover_texture != null, "Alice cover texture")
			_check(alice.get_paginated_pages(BookStyleProfile.new()).size() > 100, "Alice page count")


func _test_book() -> void:
	var book := (load("res://addons/book_kit/core/book_instance.tscn") as PackedScene).instantiate() as BookInstance
	book.style_profile = load("res://addons/book_kit/resources/presets/hardcover_olive.tres")
	book.document = BookEpubParser.parse("res://demo/sample_book.epub")
	root.add_child(book)
	await process_frame
	_check(book.pool != null, "book page pool")
	_check(book.pool.get_sheet_count() >= 1, "book sheet count")
	book.open_amount = 1.0
	_check(is_zero_approx(book.get_cover_open_y()), "open cover pivot")
	_check(is_equal_approx(book.get_cover_surface_y(), book.style_profile.get_board_thickness_m()), "open cover surface")
	book.pool.advance()
	_check(book.pool.current_page_index >= 1, "page advance")
	book.queue_free()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _test_spine() -> void:
	var profile: BookStyleProfile = load("res://addons/book_kit/resources/presets/hardcover_olive.tres")
	var spine := BookSpine.new(profile)
	spine.open_amount = 1.0
	_check(is_equal_approx(spine.front_hinge().x, -spine.length), "open spine lies flat")
	# Neighbouring sheets never come closer than a sheet's thickness.
	var closest := INF
	for i in range(spine.sheet_count - 1):
		var a := spine.unread_shape(i).points(24)
		var b := spine.unread_shape(i + 1).points(24)
		for q in a:
			for r in b:
				closest = minf(closest, q.distance_to(r))
	_check(closest >= spine.sheet_thickness * 0.999, "unread sheets nest a sheet apart")
	# A sheet lies flat at its stack height and is bound at the spine.
	var mid := spine.sheet_count / 2
	var shape := spine.unread_shape(mid)
	_check(is_equal_approx(shape.point_at(spine.page_width).y, spine.unread_height(mid)), "sheet lands at its stack height")
	_check(shape.hinge.is_equal_approx(spine.hinge(mid)) and spine.read_shape(mid).hinge.is_equal_approx(spine.hinge(mid)), "sheet bound at one spine point")


func _test_meshes() -> void:
	var profile: BookStyleProfile = load("res://addons/book_kit/resources/presets/hardcover_olive.tres")
	var spine := BookSpine.new(profile)
	spine.open_amount = 1.0
	var curves := spine.unread_block(10, 20)
	_check(_faces_outward(BookGenerator.build_page_block_mesh(curves[0], curves[1], 0.2)), "page block faces outward")
	var square := PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)])
	_check(_faces_outward(BookGenerator.build_prism_mesh(square, 1.0)), "prism faces outward")


## Every triangle winds clockwise seen from the side its normal points to
## (Godot's front face, as BookGenerator._add_quad_oriented builds them).
func _faces_outward(mesh: ArrayMesh) -> bool:
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		var count := indices.size() if indices.size() > 0 else verts.size()
		for t in range(0, count, 3):
			var ia := indices[t] if indices.size() > 0 else t
			var ib := indices[t + 1] if indices.size() > 0 else t + 1
			var ic := indices[t + 2] if indices.size() > 0 else t + 2
			var face := (verts[ib] - verts[ia]).cross(verts[ic] - verts[ia])
			if face.length_squared() < 1e-18:
				continue
			if face.dot(normals[ia] + normals[ib] + normals[ic]) > 0.0:
				return false
	return true


## A page dragged over the spine and let go falls onto the read stack and
## the turn commits; one barely lifted falls back.
func _test_turn() -> void:
	var book := (load("res://addons/book_kit/core/book_instance.tscn") as PackedScene).instantiate() as BookInstance
	book.style_profile = load("res://addons/book_kit/resources/presets/hardcover_olive.tres")
	book.freeze = true
	root.add_child(book)
	await process_frame
	book.open_amount = 1.0
	var pool := book.pool
	for k in 5:
		pool.advance()
	var w := pool.page_width
	# [fore-edge x (in page widths), lift on the way, lift held at the end]
	for case in [[-0.8, 0.1, 0.0, 6, "physics turn commits"], [0.75, 0.0, 0.05, 6, "physics turn falls back"]]:
		var y := pool.get_unread_y_for_index(pool.current_page_index)
		book.turn_controller.begin_turn(pool.get_active_page(), pool.current_page_index, 0.0, func() -> void: pool.advance())
		for f in 31:
			var t := f / 30.0
			book.turn_controller.pose_from_target(Vector3(lerpf(w, w * case[0], t), y + sin(PI * t) * case[1] + t * case[2], 0.0))
			await process_frame
		await book.turn_controller.end_turn()
		_check(pool.current_page_index == case[3], case[4])
	_check(not pool.turning_sheet.visible, "physics sheet hidden after a turn")
	book.queue_free()


## A grip anywhere on the book takes the book; a pinch takes a page by its
## edge (or the cover), never the book.
func _test_grab_intent() -> void:
	var book := (load("res://addons/book_kit/core/book_instance.tscn") as PackedScene).instantiate() as BookInstance
	book.style_profile = load("res://addons/book_kit/resources/presets/hardcover_olive.tres")
	book.freeze = true
	root.add_child(book)
	var xr := BookXRInteraction.new()
	book.add_child(xr)  # finds the book as its parent
	await process_frame
	book.open_amount = 1.0
	var pool := book.pool
	var edge := Vector3(pool.page_width, pool.get_unread_y_for_index(0), 0.0)
	var gutter := Vector3(-0.008, 0.01, 0.0)
	_check(xr._find_candidate(edge, BookXRInteraction.GRIP) == BookXRInteraction.DragMode.BOOK, "grip at a page edge takes the book")
	_check(xr._find_candidate(edge, BookXRInteraction.PINCH) == BookXRInteraction.DragMode.PAGE_FORWARD, "pinch at a page edge takes the page")
	_check(xr._find_candidate(gutter, BookXRInteraction.PINCH) == BookXRInteraction.DragMode.NONE, "pinch at the gutter takes nothing")
	book.queue_free()
