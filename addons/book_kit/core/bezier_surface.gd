class_name BezierSurface
extends Node3D

const GRID := 4
const TESSELLATION := 24
const HANDLE_RADIUS := 0.006
const BOUNDARY_WIDTH := 0.002
const LABEL_OFFSET := 0.012
const LABEL_PIXEL_SIZE := 0.001
const LABEL_FONT_SIZE := 28
const CONSTRAINT_ITERATIONS := 8
const OVEREXTEND_SLACK := 0.002
const SUBSTEPS := 4
const GRAVITY := 3.0
const LINEAR_DAMPING := 10.0
const RELEASED_LINEAR_DAMPING := 13.0
const MIN_VELOCITY_DT := 0.00833
const POSITION_RELAXATION := 0.02
const MAX_SPEED := 0.5
const MAX_ENERGY_BUDGET := 1.0
const ENERGY_DRAIN_RATE := 1.0
const ENERGY_RECHARGE_RATE := 0.02
const FLAT_DRAIN_RATE := 0.00325
const ENERGY_REGROWTH_SLACK := 0.0005
const WAKE_MOVE_THRESHOLD := 0.001
const SETTLE_GRACE_SECONDS := 0.15
const BEND_STIFFEN_SECONDS := 0.3
const EXTRA_LENGTH_PASSES_DRAGGING := 8

const CHAIN := [0, 4, 8, 12, 13, 14, 15, 11, 7, 3]

const PERPENDICULAR_TRIPLES := [
	[4, 0, 1],
	[7, 3, 2],
	[13, 12, 8],
	[11, 15, 14],
]

const INTERIOR_STRUCTURAL_PAIRS := [
	[4, 5], [5, 6], [6, 7],
	[8, 9], [9, 10], [10, 11],
	[1, 5], [5, 9], [9, 13],
	[2, 6], [6, 10], [10, 14],
]

const BEND_LIMIT_TRIPLES := [
	[0, 4, 8], [4, 8, 12],
	[12, 13, 14], [13, 14, 15],
	[15, 11, 7], [11, 7, 3],
	[4, 5, 6], [5, 6, 7],
	[8, 9, 10], [9, 10, 11],
	[1, 5, 9], [5, 9, 13],
	[2, 6, 10], [6, 10, 14],
]

@export var size: float = 0.3
## Extent along Z (the spine edge, with the default pins); 0 or less means
## [member size] (square).
@export var size_v: float = 0.0
@export var floor_height: float = 0.0
@export var show_debug_handles: bool = true
@export var show_boundary: bool = true
@export var fixed_points: Array[int] = [0, 1, 2, 3]
@export var bend_limit_deg: float = 15.0
@export var bend_limit_deg_held_still: float = 0.0
## Held still, stiffen toward a flat sheet in the hand. Off for a sheet bound
## along an edge (a book page), where flattening to the hand fights the
## binding.
@export var stiffen_when_still: bool = true

## Optional floor that varies over the sheet: called with a control point in
## this node's space, returns the lowest Y it may have there. Unset, the
## floor is flat at [member floor_height].
var floor_fn: Callable

var _control_points: PackedVector3Array
var _velocities: PackedVector3Array
var _chain_rest_lengths: PackedFloat32Array
var _chain_arc_from_start: PackedFloat32Array
var _chain_arc_from_end: PackedFloat32Array
var _perp_rest_lengths: PackedFloat32Array
var _bend_limit_min_dist: PackedFloat32Array
var _bend_limit_l1: PackedFloat32Array
var _bend_limit_l2: PackedFloat32Array
var _interior_rest_lengths: PackedFloat32Array
var _surface_instance: MeshInstance3D
var _boundary_instance: MeshInstance3D
var _handles: Array[MeshInstance3D] = []
var _labels: Array[Label3D] = []

var _dragging: bool = false
var _drag_flat: int = -1
var _drag_target: Vector3 = Vector3.ZERO
var _drag_basis: Basis = Basis.IDENTITY
var _drag_has_basis: bool = false
var _drag_still_anchor: Vector3 = Vector3.ZERO
var _last_still_anchor: Vector3 = Vector3.ZERO
var _held_still_time: float = 0.0
var _energy_budget: float = 0.0
var _asleep: bool = true
var _min_kinetic_energy_seen: float = INF


func _ready() -> void:
	_control_points.resize(GRID * GRID)
	_velocities.resize(GRID * GRID)
	for i in GRID:
		for j in GRID:
			var x := size * float(i) / float(GRID - 1)
			var z := _size_v() * float(j) / float(GRID - 1)
			_control_points[i * GRID + j] = Vector3(x, 0.0, z)

	_chain_rest_lengths.resize(CHAIN.size() - 1)
	for k in CHAIN.size() - 1:
		_chain_rest_lengths[k] = _control_points[CHAIN[k]].distance_to(_control_points[CHAIN[k + 1]])

	_chain_arc_from_start.resize(CHAIN.size())
	_chain_arc_from_start[0] = 0.0
	for k in range(1, CHAIN.size()):
		_chain_arc_from_start[k] = _chain_arc_from_start[k - 1] + _chain_rest_lengths[k - 1]
	var chain_total := _chain_arc_from_start[CHAIN.size() - 1]
	_chain_arc_from_end.resize(CHAIN.size())
	for k in CHAIN.size():
		_chain_arc_from_end[k] = chain_total - _chain_arc_from_start[k]

	_perp_rest_lengths.resize(PERPENDICULAR_TRIPLES.size())
	for p in PERPENDICULAR_TRIPLES.size():
		var free_point: int = PERPENDICULAR_TRIPLES[p][0]
		var corner: int = PERPENDICULAR_TRIPLES[p][1]
		_perp_rest_lengths[p] = _control_points[free_point].distance_to(_control_points[corner])

	_interior_rest_lengths.resize(INTERIOR_STRUCTURAL_PAIRS.size())
	for i in INTERIOR_STRUCTURAL_PAIRS.size():
		var a: int = INTERIOR_STRUCTURAL_PAIRS[i][0]
		var b: int = INTERIOR_STRUCTURAL_PAIRS[i][1]
		_interior_rest_lengths[i] = _control_points[a].distance_to(_control_points[b])

	_bend_limit_min_dist.resize(BEND_LIMIT_TRIPLES.size())
	_bend_limit_l1.resize(BEND_LIMIT_TRIPLES.size())
	_bend_limit_l2.resize(BEND_LIMIT_TRIPLES.size())
	for i in BEND_LIMIT_TRIPLES.size():
		var t_a: int = BEND_LIMIT_TRIPLES[i][0]
		var t_mid: int = BEND_LIMIT_TRIPLES[i][1]
		var t_c: int = BEND_LIMIT_TRIPLES[i][2]
		_bend_limit_l1[i] = _control_points[t_a].distance_to(_control_points[t_mid])
		_bend_limit_l2[i] = _control_points[t_mid].distance_to(_control_points[t_c])
	_update_bend_limits(bend_limit_deg)

	_surface_instance = MeshInstance3D.new()
	_surface_instance.name = "Surface"
	add_child(_surface_instance)

	_boundary_instance = MeshInstance3D.new()
	_boundary_instance.name = "Boundary"
	add_child(_boundary_instance)

	if show_debug_handles:
		var handle_mat := StandardMaterial3D.new()
		handle_mat.albedo_color = Color(0.9, 0.25, 0.2)
		handle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		for i in GRID * GRID:
			var handle := MeshInstance3D.new()
			handle.name = "Handle%d" % i
			var sphere := SphereMesh.new()
			sphere.radius = HANDLE_RADIUS
			sphere.height = HANDLE_RADIUS * 2.0
			handle.mesh = sphere
			handle.set_surface_override_material(0, handle_mat)
			add_child(handle)
			_handles.append(handle)

			var label := Label3D.new()
			label.name = "Label%d" % i
			label.text = str(i)
			label.font_size = LABEL_FONT_SIZE
			label.pixel_size = LABEL_PIXEL_SIZE
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.modulate = Color(1.0, 1.0, 0.2)
			label.outline_size = 12
			label.outline_modulate = Color(0.0, 0.0, 0.0)
			add_child(label)
			_labels.append(label)

	_rebuild()

	var surface_mat := StandardMaterial3D.new()
	surface_mat.albedo_color = Color(0.96, 0.94, 0.88)
	surface_mat.roughness = 0.85
	surface_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_surface_instance.set_surface_override_material(0, surface_mat)

	if show_boundary:
		var boundary_mat := StandardMaterial3D.new()
		boundary_mat.albedo_color = Color(0.15, 0.85, 0.25)
		boundary_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_boundary_instance.set_surface_override_material(0, boundary_mat)


func get_control_point(i: int, j: int) -> Vector3:
	return _control_points[i * GRID + j]


func start_drag(i: int, j: int) -> void:
	var flat := i * GRID + j
	if flat in fixed_points:
		return
	_dragging = true
	_drag_flat = flat
	_drag_target = _control_points[flat]
	_drag_still_anchor = _drag_target
	_last_still_anchor = _drag_still_anchor
	_energy_budget = MAX_ENERGY_BUDGET
	_asleep = false
	_min_kinetic_energy_seen = INF


func drag_to(target_local: Vector3) -> void:
	if not _dragging:
		return
	_drag_target = target_local
	_drag_still_anchor = target_local
	_drag_has_basis = false


func drag_to_oriented(target_local: Vector3, target_basis: Basis, still_anchor_local: Vector3) -> void:
	if not _dragging:
		return
	_drag_target = target_local
	_drag_basis = target_basis
	_drag_has_basis = true
	_drag_still_anchor = still_anchor_local


func end_drag() -> void:
	_dragging = false
	_drag_flat = -1
	_drag_has_basis = false
	_asleep = false


func is_overextended(i: int, j: int, target_local: Vector3) -> bool:
	var flat := i * GRID + j
	var chain_idx := CHAIN.find(flat)
	if chain_idx < 0:
		return false
	var d_start := target_local.distance_to(_control_points[CHAIN[0]])
	var d_end := target_local.distance_to(_control_points[CHAIN[CHAIN.size() - 1]])
	return d_start > _chain_arc_from_start[chain_idx] + OVEREXTEND_SLACK \
		or d_end > _chain_arc_from_end[chain_idx] + OVEREXTEND_SLACK


func find_nearest_control_point(screen_pos: Vector2, camera: Camera3D, max_pixel_dist: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := max_pixel_dist * max_pixel_dist
	for i in GRID:
		for j in GRID:
			var flat := i * GRID + j
			if flat in fixed_points:
				continue
			var world_pos := global_transform * _control_points[flat]
			if camera.is_position_behind(world_pos):
				continue
			var screen := camera.unproject_position(world_pos)
			var d := screen.distance_squared_to(screen_pos)
			if d < best_d:
				best_d = d
				best = Vector2i(i, j)
	return best


func find_nearest_control_point_3d(world_pos: Vector3, max_dist: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := max_dist * max_dist
	var local_pos: Vector3 = global_transform.affine_inverse() * world_pos
	for i in GRID:
		for j in GRID:
			var flat := i * GRID + j
			if flat in fixed_points:
				continue
			var d := local_pos.distance_squared_to(_control_points[flat])
			if d < best_d:
				best_d = d
				best = Vector2i(i, j)
	return best


func _chain_inv_mass(flat_index: int, pinned_flat_index: int) -> float:
	if flat_index in fixed_points or flat_index == pinned_flat_index:
		return 0.0
	return 1.0


func _rigid_flatten_blend(pinned_flat_index: int, t: float) -> void:
	if t <= 0.0 or pinned_flat_index < 0:
		return
	@warning_ignore("integer_division")
	var pin_i := pinned_flat_index / GRID
	var pin_j := pinned_flat_index % GRID
	var pin_pos := _control_points[pinned_flat_index]

	var u_dir: Vector3
	var v_dir: Vector3
	if _drag_has_basis:
		u_dir = -_drag_basis.z
		var raw_v := _drag_basis.x
		v_dir = raw_v - raw_v.dot(u_dir) * u_dir
		if v_dir.length_squared() < 0.000001:
			return
		v_dir = v_dir.normalized()
	else:
		var i_step := 1 if pin_i + 1 < GRID else -1
		var neighbor_i_flat := (pin_i + i_step) * GRID + pin_j
		u_dir = (_control_points[neighbor_i_flat] - pin_pos) * float(i_step)
		if u_dir.length_squared() < 0.000001:
			return
		u_dir = u_dir.normalized()

		var j_step := 1 if pin_j + 1 < GRID else -1
		var neighbor_j_flat := pin_i * GRID + (pin_j + j_step)
		var raw_v := (_control_points[neighbor_j_flat] - pin_pos) * float(j_step)
		v_dir = raw_v - raw_v.dot(u_dir) * u_dir
		if v_dir.length_squared() < 0.000001:
			return
		v_dir = v_dir.normalized()

	var rest_step := size / float(GRID - 1)
	var rest_step_v := _size_v() / float(GRID - 1)
	var pin_rest_x := float(pin_i) * rest_step
	var pin_rest_z := float(pin_j) * rest_step_v

	for flat in GRID * GRID:
		if flat in fixed_points or flat == pinned_flat_index:
			continue
		@warning_ignore("integer_division")
		var i := flat / GRID
		var j := flat % GRID
		var dx := float(i) * rest_step - pin_rest_x
		var dz := float(j) * rest_step_v - pin_rest_z
		var target := pin_pos + u_dir * dx + v_dir * dz
		_control_points[flat] = _control_points[flat].lerp(target, t)


func _update_bend_limits(angle_deg: float) -> void:
	var max_bend_angle := deg_to_rad(180.0 - angle_deg)
	for i in BEND_LIMIT_TRIPLES.size():
		var l1 := _bend_limit_l1[i]
		var l2 := _bend_limit_l2[i]
		_bend_limit_min_dist[i] = sqrt(l1 * l1 + l2 * l2 - 2.0 * l1 * l2 * cos(max_bend_angle))


func _process(delta: float) -> void:
	if _asleep and not _dragging:
		return
	if _dragging:
		if _drag_still_anchor.distance_to(_last_still_anchor) > WAKE_MOVE_THRESHOLD:
			_energy_budget = MAX_ENERGY_BUDGET
			_min_kinetic_energy_seen = INF
			_held_still_time = 0.0
			_asleep = false
		else:
			_held_still_time += delta
		_last_still_anchor = _drag_still_anchor
		var stiffen_t := clampf(_held_still_time / BEND_STIFFEN_SECONDS, 0.0, 1.0) if stiffen_when_still else 0.0
		_update_bend_limits(lerpf(bend_limit_deg, bend_limit_deg_held_still, stiffen_t))
		var h := maxf(delta, MIN_VELOCITY_DT) / float(SUBSTEPS)
		var pin_start := _control_points[_drag_flat]
		for s in SUBSTEPS:
			var pin_target := pin_start.lerp(_drag_target, float(s + 1) / float(SUBSTEPS))
			_substep(h, stiffen_t, pin_target)
	else:
		_update_bend_limits(bend_limit_deg)
		var h := maxf(delta, MIN_VELOCITY_DT) / float(SUBSTEPS)
		for _s in SUBSTEPS:
			_substep(h, 0.0, Vector3.ZERO)
	_rebuild()


func _substep(h: float, stiffen_t: float, pin_target: Vector3) -> void:
	var prev := _control_points.duplicate()
	var pinned_flat_index := _drag_flat if _dragging else -1

	if _asleep:
		if _dragging:
			_control_points[_drag_flat] = pin_target
			_velocities[_drag_flat] = (_control_points[_drag_flat] - prev[_drag_flat]) / h
		return

	for flat in GRID * GRID:
		if flat in fixed_points or flat == pinned_flat_index:
			continue
		if not _dragging:
			_velocities[flat].y -= GRAVITY * h
		_control_points[flat] += _velocities[flat] * h

	if _dragging:
		_control_points[_drag_flat] = pin_target

	_solve_constraints(pinned_flat_index)

	if _dragging:
		_solve_length_constraints_extra(pinned_flat_index, EXTRA_LENGTH_PASSES_DRAGGING)

	for flat in GRID * GRID:
		if flat in fixed_points:
			continue
		var floor_y := floor_height if not floor_fn.is_valid() else float(floor_fn.call(_control_points[flat]))
		if _control_points[flat].y < floor_y:
			_control_points[flat].y = floor_y

	_rigid_flatten_blend(pinned_flat_index, stiffen_t)

	var damping_rate := LINEAR_DAMPING if _dragging else RELEASED_LINEAR_DAMPING
	var damping := clampf(1.0 - damping_rate * h, 0.0, 1.0)
	for flat in GRID * GRID:
		if flat in fixed_points:
			continue
		_velocities[flat] = (_control_points[flat] - prev[flat]) / h
		if flat != pinned_flat_index:
			_velocities[flat] *= damping
		if _velocities[flat].length() > MAX_SPEED:
			_velocities[flat] = _velocities[flat].normalized() * MAX_SPEED

	if _dragging:
		var kinetic_energy := 0.0
		for flat in GRID * GRID:
			if flat in fixed_points or flat == pinned_flat_index:
				continue
			kinetic_energy += _velocities[flat].length_squared()
		_min_kinetic_energy_seen = minf(_min_kinetic_energy_seen, kinetic_energy)
		if _held_still_time >= SETTLE_GRACE_SECONDS:
			var regrowth := maxf(0.0, kinetic_energy - _min_kinetic_energy_seen - ENERGY_REGROWTH_SLACK)
			_energy_budget -= regrowth * ENERGY_DRAIN_RATE * h + FLAT_DRAIN_RATE * h
			_energy_budget = minf(MAX_ENERGY_BUDGET, _energy_budget + ENERGY_RECHARGE_RATE * h)
		if _energy_budget <= 0.0:
			_asleep = true
			for flat in GRID * GRID:
				if not (flat in fixed_points or flat == pinned_flat_index):
					_velocities[flat] = Vector3.ZERO


func _solve_length_constraints_extra(pinned_flat_index: int, passes: int) -> void:
	for _i in passes:
		for k in CHAIN.size() - 1:
			_solve_pair(CHAIN[k], CHAIN[k + 1], _chain_rest_lengths[k], pinned_flat_index)
		for i in INTERIOR_STRUCTURAL_PAIRS.size():
			_solve_pair(INTERIOR_STRUCTURAL_PAIRS[i][0], INTERIOR_STRUCTURAL_PAIRS[i][1], _interior_rest_lengths[i], pinned_flat_index)


func _solve_constraints(pinned_flat_index: int) -> void:
	for _iter in CONSTRAINT_ITERATIONS:
		for k in CHAIN.size() - 1:
			_solve_pair(CHAIN[k], CHAIN[k + 1], _chain_rest_lengths[k], pinned_flat_index)
		for i in INTERIOR_STRUCTURAL_PAIRS.size():
			_solve_pair(INTERIOR_STRUCTURAL_PAIRS[i][0], INTERIOR_STRUCTURAL_PAIRS[i][1], _interior_rest_lengths[i], pinned_flat_index)
		for p in PERPENDICULAR_TRIPLES.size():
			var free_point: int = PERPENDICULAR_TRIPLES[p][0]
			var corner: int = PERPENDICULAR_TRIPLES[p][1]
			var anchor: int = PERPENDICULAR_TRIPLES[p][2]
			var corner_fixed := corner in fixed_points
			var w_free := 1.0 if corner_fixed else _chain_inv_mass(free_point, pinned_flat_index)
			var w_corner := 0.0 if corner_fixed else _chain_inv_mass(corner, pinned_flat_index)
			var w_sum := w_free + w_corner
			if w_sum <= 0.0:
				continue
			var axis := (_control_points[anchor] - _control_points[corner]).normalized()
			var to_point := _control_points[free_point] - _control_points[corner]
			var perp := to_point - to_point.dot(axis) * axis
			if perp.length_squared() < 0.000001:
				continue
			var target_free := _control_points[corner] + perp.normalized() * _perp_rest_lengths[p]
			var error := (target_free - _control_points[free_point]) * POSITION_RELAXATION
			_control_points[free_point] += error * (w_free / w_sum)
			_control_points[corner] -= error * (w_corner / w_sum)
		for i in BEND_LIMIT_TRIPLES.size():
			_solve_min_distance(BEND_LIMIT_TRIPLES[i][0], BEND_LIMIT_TRIPLES[i][2], _bend_limit_min_dist[i], pinned_flat_index)


func _solve_min_distance(a: int, b: int, min_dist: float, pinned_flat_index: int) -> void:
	var wa := _chain_inv_mass(a, pinned_flat_index)
	var wb := _chain_inv_mass(b, pinned_flat_index)
	if wa + wb <= 0.0:
		return
	var delta := _control_points[b] - _control_points[a]
	var dist := delta.length()
	if dist >= min_dist or dist < 0.000001:
		return
	var diff := (dist - min_dist) / dist
	var corr := delta * diff / (wa + wb) * POSITION_RELAXATION
	_control_points[a] += corr * wa
	_control_points[b] -= corr * wb


func _solve_pair(a: int, b: int, rest: float, pinned_flat_index: int) -> void:
	var wa := _chain_inv_mass(a, pinned_flat_index)
	var wb := _chain_inv_mass(b, pinned_flat_index)
	if wa + wb <= 0.0:
		return
	var delta := _control_points[b] - _control_points[a]
	var dist := delta.length()
	if dist < 0.000001:
		return
	var diff := (dist - rest) / dist
	var corr := delta * diff / (wa + wb) * POSITION_RELAXATION
	_control_points[a] += corr * wa
	_control_points[b] -= corr * wb


static func _bernstein(t: float) -> PackedFloat32Array:
	var mt := 1.0 - t
	return PackedFloat32Array([mt * mt * mt, 3.0 * t * mt * mt, 3.0 * t * t * mt, t * t * t])


static func _bezier1d(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var b := _bernstein(t)
	return b[0] * p0 + b[1] * p1 + b[2] * p2 + b[3] * p3


func _eval(bu: PackedFloat32Array, bv: PackedFloat32Array) -> Vector3:
	var p := Vector3.ZERO
	for i in GRID:
		for j in GRID:
			p += bu[i] * bv[j] * _control_points[i * GRID + j]
	return p


func _edge_v0(t: float) -> Vector3:
	return _bezier1d(get_control_point(0, 0), get_control_point(1, 0), get_control_point(2, 0), get_control_point(3, 0), t)


func _edge_u1(t: float) -> Vector3:
	return _bezier1d(get_control_point(3, 0), get_control_point(3, 1), get_control_point(3, 2), get_control_point(3, 3), t)


func _edge_v1(t: float) -> Vector3:
	return _bezier1d(get_control_point(0, 3), get_control_point(1, 3), get_control_point(2, 3), get_control_point(3, 3), t)


func _edge_u0(t: float) -> Vector3:
	return _bezier1d(get_control_point(0, 0), get_control_point(0, 1), get_control_point(0, 2), get_control_point(0, 3), t)


func _rebuild() -> void:
	var cols := TESSELLATION + 1
	var rows := TESSELLATION + 1
	var positions := PackedVector3Array()
	positions.resize(cols * rows)
	for r in rows:
		var v := float(r) / float(rows - 1)
		var bv := _bernstein(v)
		for c in cols:
			var u := float(c) / float(cols - 1)
			var bu := _bernstein(u)
			positions[r * cols + c] = _eval(bu, bv)
	_surface_instance.mesh = BookGenerator.build_cloth_mesh_from_positions(positions, cols, rows)

	if show_boundary:
		var boundary := PackedVector3Array()
		for c in cols:
			boundary.append(_edge_v0(float(c) / float(cols - 1)))
		for c in cols:
			boundary.append(_edge_u1(float(c) / float(cols - 1)))
		for c in cols:
			boundary.append(_edge_v1(1.0 - float(c) / float(cols - 1)))
		for c in cols:
			boundary.append(_edge_u0(1.0 - float(c) / float(cols - 1)))
		_boundary_instance.mesh = BookGenerator.build_ribbon_mesh(boundary, BOUNDARY_WIDTH, true)

	if show_debug_handles:
		for i in GRID:
			for j in GRID:
				var idx := i * GRID + j
				var pos := _control_points[idx]
				_handles[idx].position = pos
				_labels[idx].position = pos + Vector3(0.0, LABEL_OFFSET, 0.0)


func _size_v() -> float:
	return size_v if size_v > 0.0 else size


## Puts the control points at [param points] (GRID x GRID, index i * GRID +
## j, this node's space) at rest, and wakes the sheet. Rest lengths keep
## coming from the flat layout, so a bent starting shape relaxes toward it.
func set_shape(points: PackedVector3Array) -> void:
	for flat in GRID * GRID:
		_control_points[flat] = points[flat]
		_velocities[flat] = Vector3.ZERO
	_asleep = false
	_held_still_time = 0.0
	_rebuild()


func get_control_points() -> PackedVector3Array:
	return _control_points


## Sum of squared speeds of the free control points (zero when at rest).
func get_kinetic_energy() -> float:
	var energy := 0.0
	for flat in GRID * GRID:
		if not flat in fixed_points:
			energy += _velocities[flat].length_squared()
	return energy


func set_material(material: Material) -> void:
	_surface_instance.set_surface_override_material(0, material)
