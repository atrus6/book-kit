class_name BookPage
extends Node3D
## One live sheet. Its shape comes from BookSpine: bound at its own point on
## the spine, it has a shape lying on the unread (right) stack and one lying
## on the read (left) stack. Turning bends it from one to the other: along
## the sheet, its direction is the blend of the two shapes' directions at
## that point, so it stays bound at the spine, keeps its length, and stands
## straight up halfway. A sag (it leans the way it's falling) and a whip (the
## fore-edge trails a fast turn) are added on top.
##
## Progress 0 is lying on the unread stack, 1 on the read stack; a spring
## drives it toward a target when released, and follows the hand directly
## while held.

const SPRING_STIFFNESS := 150.0
const SPRING_DAMPING := 12.25
const SPRING_STATE_CLAMP := 0.5
## Fore-edge droop toward the side the page leans (radians at the edge).
const SAG_ANGLE := 0.35
## Fore-edge lag per unit of turn speed (radians at the edge).
const WHIP_ANGLE := 0.3
const WHIP_VELOCITY_CLAMP := 2.0
## How much later the row away from the hand turns than the held row.
const TWIST_STRENGTH := 0.12
const MIN_VELOCITY_DT := 0.00833
## Integration steps per grid column along the sheet.
const SUBSTEPS := 4
## Samples of the fore-edge's position against progress (to follow a hand).
const EDGE_TABLE_SIZE := 49

var page_width: float
var page_height: float

var _mesh_instance: MeshInstance3D
var _material: Material
var _cols: int
var _rows: int
var _rest_positions: PackedVector3Array
var _positions: PackedVector3Array
## Arc length from the spine of each grid column.
var _col_u: PackedFloat32Array
var _col_uv: PackedFloat32Array

var _right: BookSpine.SheetShape
var _left: BookSpine.SheetShape
## Fore-edge X (book space) for progress 0..1, straight (no twist or whip).
var _edge_x: PackedFloat32Array

var _progress: float = 0.0
var _progress_velocity: float = 0.0
var _target_progress: float = 0.0
var _grab_z_t: float = 0.0
var _grab_offset_x: float = 0.0
var _simulating: bool = false
var _held: bool = false


func setup(mesh: ArrayMesh, material: Material, cols: int, rows: int, rest_positions: PackedVector3Array, p_page_width: float, p_page_height: float) -> void:
	_cols = cols
	_rows = rows
	_rest_positions = rest_positions.duplicate()
	page_width = p_page_width
	page_height = p_page_height
	_col_u = PackedFloat32Array()
	_col_uv = PackedFloat32Array()
	for c in cols:
		var u := _rest_positions[c].x
		_col_u.append(u)
		_col_uv.append(u / page_width if page_width > 0.0 else 0.0)

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "MeshInstance3D"
	_mesh_instance.mesh = mesh
	_material = material
	_mesh_instance.set_surface_override_material(0, _material)
	add_child(_mesh_instance)

	_positions = _rest_positions.duplicate()


## Where this sheet lies on each stack (both bound at the same spine point).
func set_shapes(right: BookSpine.SheetShape, left: BookSpine.SheetShape) -> void:
	_right = right
	_left = left
	_build_edge_table()
	_apply_curl()
	_upload_positions()


func set_flat_angle(angle: float) -> void:
	_simulating = false
	_held = false
	_progress = angle / PI
	_progress_velocity = 0.0
	_target_progress = _progress
	_apply_curl()
	_upload_positions()


## Follow a hand at [param target_local] (book space, X across the spread):
## the fore-edge is kept where it was relative to the hand when grabbed.
func drive_toward(target_local: Vector3) -> void:
	_simulating = true
	if not _held:
		_held = true
		_grab_offset_x = _edge_x_for_progress(get_progress()) - target_local.x
	_target_progress = _progress_for_edge_x(target_local.x + _grab_offset_x, get_progress())
	_grab_z_t = clampf(target_local.z / (page_height * 0.5), -1.0, 1.0)


func drive_to_progress(p: float) -> void:
	_simulating = true
	_held = false
	_target_progress = clampf(p, 0.0, 1.0)


func get_progress() -> float:
	return clampf(_progress, 0.0, 1.0)


func set_page_visible(v: bool) -> void:
	visible = v


func set_content_texture(texture: Texture2D) -> void:
	if _material is ShaderMaterial and texture:
		_material.set_shader_parameter("page_atlas", texture)


func get_material() -> Material:
	return _material


func set_material(material: Material) -> void:
	_material = material
	if _mesh_instance:
		_mesh_instance.set_surface_override_material(0, _material)


func _process(delta: float) -> void:
	if not _simulating:
		return
	if _held:
		var prev_progress := _progress
		_progress = _target_progress
		_progress_velocity = (_progress - prev_progress) / maxf(delta, MIN_VELOCITY_DT)
	else:
		var accel := SPRING_STIFFNESS * (_target_progress - _progress) - SPRING_DAMPING * _progress_velocity
		_progress_velocity += accel * delta
		_progress += _progress_velocity * delta
		_progress = clampf(_progress, -SPRING_STATE_CLAMP, 1.0 + SPRING_STATE_CLAMP)
	_apply_curl()
	_upload_positions()


## Direction of the sheet at arc length [param u], at turn progress [param p].
## [param bend] is the extra edge angle (sag and whip) in radians.
func _angle_at(u: float, p: float, bend: float) -> float:
	var a := lerpf(_right.angle_at(u), _left.angle_at(u), p)
	var t := u / page_width
	return a + bend * t * t


## Points along the sheet (one per grid column) from the spine.
func _profile(p: float, bend: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var pos := _right.hinge
	out.append(pos)
	for c in range(1, _cols):
		var u0 := _col_u[c - 1]
		var du := (_col_u[c] - u0) / SUBSTEPS
		for s in SUBSTEPS:
			var a := _angle_at(u0 + du * (s + 0.5), p, bend)
			pos += Vector2(cos(a), sin(a)) * du
		out.append(pos)
	return out


func _apply_curl() -> void:
	if not _right or not _left:
		return
	var shape_progress := clampf(_progress, 0.0, 1.0)
	var gate := sin(shape_progress * PI)
	var lean := cos(shape_progress * PI)
	var whip := clampf(_progress_velocity, -WHIP_VELOCITY_CLAMP, WHIP_VELOCITY_CLAMP)
	# Clockwise (negative) droops the edge right; it leans right below half.
	var bend := -(SAG_ANGLE * lean + WHIP_ANGLE * whip) * gate
	var half_h := page_height * 0.5
	for r in _rows:
		var z := _rest_positions[r * _cols].z
		var z_t := (z / half_h) if half_h > 0.0 else 0.0
		var row_progress := clampf(shape_progress + TWIST_STRENGTH * gate * (z_t - _grab_z_t), 0.0, 1.0)
		var row := _profile(row_progress, bend)
		for c in _cols:
			_positions[r * _cols + c] = Vector3(row[c].x, row[c].y, z)


func _build_edge_table() -> void:
	_edge_x = PackedFloat32Array()
	for k in EDGE_TABLE_SIZE:
		var p := float(k) / float(EDGE_TABLE_SIZE - 1)
		var row := _profile(p, 0.0)
		_edge_x.append(row[row.size() - 1].x)


func _edge_x_for_progress(p: float) -> float:
	if _edge_x.is_empty():
		return page_width * cos(clampf(p, 0.0, 1.0) * PI)
	var f := clampf(p, 0.0, 1.0) * (EDGE_TABLE_SIZE - 1)
	var k := mini(int(f), EDGE_TABLE_SIZE - 2)
	return lerpf(_edge_x[k], _edge_x[k + 1], f - k)


## Progress at which the fore-edge is at [param target_x]: the edge sweeps
## from the right (0) to the left (1); where it isn't monotonic, the answer
## nearest [param hint] wins.
func _progress_for_edge_x(target_x: float, hint: float) -> float:
	if _edge_x.is_empty():
		return clampf(acos(clampf(target_x / page_width, -1.0, 1.0)) / PI, 0.0, 1.0)
	if target_x >= _edge_x[0]:
		return 0.0
	if target_x <= _edge_x[EDGE_TABLE_SIZE - 1]:
		return 1.0
	var best := hint
	var best_d := INF
	for k in EDGE_TABLE_SIZE - 1:
		var a := _edge_x[k]
		var b := _edge_x[k + 1]
		if (target_x - a) * (target_x - b) > 0.0 or is_equal_approx(a, b):
			continue
		var p := (k + (target_x - a) / (b - a)) / float(EDGE_TABLE_SIZE - 1)
		var d := absf(p - hint)
		if d < best_d:
			best_d = d
			best = p
	return clampf(best, 0.0, 1.0)


func _upload_positions() -> void:
	_mesh_instance.mesh = BookGenerator.build_cloth_mesh_from_positions(_positions, _cols, _rows, _col_uv)
