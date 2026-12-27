class_name BookPagePool
extends Node3D
## The pages: four live sheets (the top of the read stack and the top three
## of the unread stack) and two solid page blocks standing in for the rest.
## All of them take their shape from [member spine], so every sheet stays
## bound to the spine and the gutter moves as the book is read.

const SLOT_OFFSETS: Array[int] = [-1, 0, 1, 2]
const ACTIVE_SLOT_INDEX := 1
const LIVE_UNREAD_COUNT := 3
const LIVE_READ_COUNT := 1
## Grid columns on a live sheet (at least): spaced closer near the spine,
## where it bends into the gutter.
const MIN_PAGE_COLUMNS := 20
const COLUMN_SPACING_POWER := 1.6
## Points along each curve of a page block's cross-section.
const BLOCK_SAMPLES := 28
## How far live sheets are raised off what lies under them (see
## BookSpine.unread_shape): sheets are a fifth of a millimetre apart, too
## close for the depth buffer at reading distance.
const LIVE_LIFT_M := 0.0006
## Within this of lying flat (progress 0 or 1), a sheet counts as resting.
const RESTING_EPSILON := 0.02

var profile: BookStyleProfile
var document: BookDocument
var spine: BookSpine
## The physics sheet that stands in for a live sheet while it's being turned
## (see begin_physics_turn); hidden otherwise.
var turning_sheet: BezierSurface
var current_page_index: int = 0
var page_width: float
var page_height: float

var _slots: Array[BookPage] = []
var _renderers: Array[BookPageRenderer] = []
var _pages: PackedStringArray
var _unread_block: MeshInstance3D
var _read_block: MeshInstance3D
var _edge_material: ShaderMaterial
var _plain_material: Material
## Whether each slot holds a sheet of the book (not past either end).
var _in_book: Array[bool] = [false, false, false, false]
## Slot the turning sheet stands in for (hidden meanwhile), or -1.
var _turning_slot := -1
var _turning_hinge := Vector2.ZERO
## Where the turning sheet would rest on each side (its floor there).
var _rest_right := PackedVector2Array()
var _rest_left := PackedVector2Array()


func setup(p_profile: BookStyleProfile, _right_board_top_y: float = 0.0, _left_board_top_y: float = 0.0) -> void:
	profile = p_profile
	spine = BookSpine.new(profile)

	var trim := profile.get_trim_size_m()
	page_width = trim.x
	page_height = trim.y

	var cols := maxi(profile.page_grid_cols * 2, MIN_PAGE_COLUMNS)
	var rows := profile.page_grid_rows
	var rest_grid := BookGenerator.generate_page_grid(page_width, page_height, cols, rows)
	for i in rest_grid.size():
		var t := float(i % cols) / float(cols - 1)
		rest_grid[i].x = page_width * pow(t, COLUMN_SPACING_POWER)
	var material := BookGenerator.build_page_material(profile)
	_plain_material = material

	for s in SLOT_OFFSETS.size():
		var slot := BookPage.new()
		slot.name = "PageSlot%d" % s
		add_child(slot)
		var slot_mesh := BookGenerator.build_cloth_mesh_from_positions(rest_grid, cols, rows)
		slot.setup(slot_mesh, material, cols, rows, rest_grid, page_width, page_height)
		_slots.append(slot)

	turning_sheet = BezierSurface.new()
	turning_sheet.name = "TurningSheet"
	turning_sheet.size = page_width
	turning_sheet.size_v = page_height
	turning_sheet.show_debug_handles = false
	turning_sheet.show_boundary = false
	# Bound along the spine: flattening to a still hand would fight that.
	turning_sheet.stiffen_when_still = false
	turning_sheet.visible = false
	add_child(turning_sheet)

	_edge_material = BookGenerator.build_page_edge_material(profile)
	_unread_block = _make_block("UnreadBlock")
	_read_block = _make_block("ReadBlock")

	current_page_index = 0
	refresh()


func set_document(p_document: BookDocument, p_pages: PackedStringArray = PackedStringArray()) -> void:
	document = p_document
	_pages = p_pages
	if _pages.is_empty() and document:
		_pages = document.get_paginated_pages(profile)
	_build_renderers()
	refresh()


## Follows the cover: the spine lies over as the book opens.
func set_open_amount(amount: float) -> void:
	if not spine or is_equal_approx(spine.open_amount, amount):
		return
	spine.open_amount = amount
	_update_shapes()


func _build_renderers() -> void:
	for renderer in _renderers:
		renderer.queue_free()
	_renderers.clear()
	if _pages.is_empty():
		for slot in _slots:
			slot.set_material(_plain_material)
		return

	for slot in _slots:
		var renderer := BookPageRenderer.new()
		renderer.name = "PageRenderer"
		add_child(renderer)
		renderer.setup(profile)
		_renderers.append(renderer)
		var material := BookGenerator.build_page_content_material(profile, renderer.get_texture())
		slot.set_material(material)


func _make_block(node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	add_child(mi)
	return mi


func get_active_page() -> BookPage:
	return _slots[ACTIVE_SLOT_INDEX]


func get_prev_page() -> BookPage:
	return _slots[0]


func get_sheet_count() -> int:
	return profile.get_sheet_count()


## Height of sheet [param idx] lying flat on the unread stack.
func get_unread_y_for_index(idx: int) -> float:
	return spine.unread_height(idx)


## Height of sheet [param idx] lying flat on the read stack.
func get_read_y_for_index(idx: int) -> float:
	return spine.read_height(idx)


func advance() -> void:
	current_page_index = mini(current_page_index + 1, get_sheet_count())
	refresh()


func retreat() -> void:
	current_page_index = maxi(current_page_index - 1, 0)
	refresh()


## Puts every live sheet flat on its stack with its pages' content.
func refresh() -> void:
	var sheet_count := get_sheet_count()
	for s in SLOT_OFFSETS.size():
		var idx := current_page_index + SLOT_OFFSETS[s]
		var slot := _slots[s]
		_in_book[s] = idx >= 0 and idx < sheet_count
		if not _in_book[s]:
			slot.set_page_visible(false)
			continue
		slot.set_shapes(spine.unread_shape(idx, LIVE_LIFT_M), spine.read_shape(idx, LIVE_LIFT_M))
		slot.set_flat_angle(PI if idx < current_page_index else 0.0)
		_apply_content(s, idx)
	_update_blocks()
	_update_visibility()


func _process(_delta: float) -> void:
	_update_visibility()


## Shows the live sheets that can be seen: a sheet resting flat under another
## resting sheet on the same side is hidden (it's covered, and a fifth of a
## millimetre below, it would depth-fight). Sheets mid-turn always show, and
## uncover the one beneath them as they lift.
func _update_visibility() -> void:
	# Slots run in binding order (lower index nearer the front cover), so on
	# the unread side the first resting sheet is on top, on the read side the
	# last one.
	var unread_top := -1
	var read_top := -1
	for s in _slots.size():
		if not _in_book[s] or s == _turning_slot:
			continue
		var p := _slots[s].get_progress()
		if p < RESTING_EPSILON and unread_top < 0:
			unread_top = s
		elif p > 1.0 - RESTING_EPSILON:
			read_top = s
	for s in _slots.size():
		if not _in_book[s]:
			continue
		if s == _turning_slot:
			# The physics sheet is drawn in its place (and uncovers the sheet
			# beneath, as any sheet mid-turn does).
			_slots[s].set_page_visible(false)
			continue
		var p := _slots[s].get_progress()
		var covered := (p < RESTING_EPSILON and s != unread_top) \
			or (p > 1.0 - RESTING_EPSILON and s != read_top)
		_slots[s].set_page_visible(not covered)


## Reshapes everything for the spine as it is now, leaving each sheet's turn
## where it is.
func _update_shapes() -> void:
	var sheet_count := get_sheet_count()
	for s in SLOT_OFFSETS.size():
		var idx := current_page_index + SLOT_OFFSETS[s]
		if idx >= 0 and idx < sheet_count:
			_slots[s].set_shapes(spine.unread_shape(idx, LIVE_LIFT_M), spine.read_shape(idx, LIVE_LIFT_M))
	_update_blocks()


func _apply_content(slot_index: int, sheet_index: int) -> void:
	if _renderers.is_empty() or slot_index >= _renderers.size():
		return
	var front_index := sheet_index * 2
	var back_index := front_index + 1
	var front_text := _pages[front_index] if front_index >= 0 and front_index < _pages.size() else ""
	var back_text := _pages[back_index] if back_index >= 0 and back_index < _pages.size() else ""
	var renderer := _renderers[slot_index]
	renderer.set_pages(front_text, front_index + 1, back_text, back_index + 1)
	_slots[slot_index].set_content_texture(renderer.get_texture())


func _update_blocks() -> void:
	var sheet_count := get_sheet_count()
	# The blocks hold the sheets the live ones don't: unread below the live
	# three, read below the live one.
	var unread_top := current_page_index + LIVE_UNREAD_COUNT
	var read_top := current_page_index - 1 - LIVE_READ_COUNT
	_set_block(_unread_block, unread_top < sheet_count, spine.unread_block(unread_top, BLOCK_SAMPLES) if unread_top < sheet_count else [])
	_set_block(_read_block, read_top >= 0, spine.read_block(read_top, BLOCK_SAMPLES) if read_top >= 0 else [])


@warning_ignore("shadowed_variable_base_class")
func _set_block(block: MeshInstance3D, show: bool, curves: Array) -> void:
	block.visible = show
	if not show:
		return
	block.mesh = BookGenerator.build_page_block_mesh(curves[0], curves[1], page_height)
	block.set_surface_override_material(0, _plain_material)
	block.set_surface_override_material(1, _edge_material)


## Stands the physics sheet in for [param page] (sheet [param idx]), bound
## at the sheet's own point on the spine and starting in its resting shape
## on the side given by [param starting_side] (0 unread, 1 read). Its floor
## on each side is where the sheet would rest there, so it lands in the
## shape the live sheet takes back over. Returns the physics sheet.
func begin_physics_turn(page: BookPage, idx: int, starting_side: float) -> BezierSurface:
	var right := spine.unread_shape(idx, LIVE_LIFT_M)
	var left := spine.read_shape(idx, LIVE_LIFT_M)
	_rest_right = right.points(BookSpine.HEIGHT_SAMPLES)
	_rest_left = left.points(BookSpine.HEIGHT_SAMPLES)
	_turning_hinge = right.hinge
	_turning_slot = _slots.find(page)

	# Control points in the sheet's space: X from the spine, Z along it.
	var start := right if starting_side < 0.5 else left
	var grid := BezierSurface.GRID
	var points := PackedVector3Array()
	points.resize(grid * grid)
	for i in grid:
		var p := start.point_at(page_width * float(i) / float(grid - 1)) - _turning_hinge
		for j in grid:
			points[i * grid + j] = Vector3(p.x, p.y, page_height * float(j) / float(grid - 1))
	turning_sheet.position = Vector3(_turning_hinge.x, _turning_hinge.y, -page_height * 0.5)
	turning_sheet.floor_fn = _turning_floor
	turning_sheet.set_material(page.get_material())
	turning_sheet.set_shape(points)
	turning_sheet.visible = true
	_update_visibility()
	return turning_sheet


## Which side the turning sheet came to rest on: 1 read (its fore-edge left
## of its spine point), 0 unread.
func turning_side() -> float:
	var grid := BezierSurface.GRID
	var points := turning_sheet.get_control_points()
	var edge_x := 0.0
	for j in grid:
		edge_x += points[(grid - 1) * grid + j].x
	return 1.0 if edge_x < 0.0 else 0.0


func end_physics_turn() -> void:
	turning_sheet.visible = false
	turning_sheet.floor_fn = Callable()
	_turning_slot = -1
	_update_visibility()


## Floor for a control point of the turning sheet (its space): where the
## sheet rests on whichever side of its spine point the control point is.
func _turning_floor(local: Vector3) -> float:
	var x := local.x + _turning_hinge.x
	var rest := _rest_right if local.x >= 0.0 else _rest_left
	var h := BookSpine.height_on(rest, x)
	return h - _turning_hinge.y if h > -INF else -INF


## The pages' upper surface, as (unread top sheet, read top sheet) curves
## from the spine out (either may be empty); with height_on, how high the
## open book's pages come at a given X.
func top_curves() -> Array[PackedVector2Array]:
	var unread := PackedVector2Array()
	var read := PackedVector2Array()
	var idx := current_page_index
	if idx < get_sheet_count():
		unread = spine.unread_shape(idx, LIVE_LIFT_M).points(BookSpine.HEIGHT_SAMPLES)
	if idx > 0:
		read = spine.read_shape(idx - 1, LIVE_LIFT_M).points(BookSpine.HEIGHT_SAMPLES)
	return [unread, read]
