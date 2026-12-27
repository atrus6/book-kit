class_name BookGenerator
extends RefCounted

const PAGE_CONTENT_SHADER_PATH := "res://addons/book_kit/style/shaders/page_content.gdshader"
const PAGE_EDGE_SHADER_PATH := "res://addons/book_kit/style/shaders/page_edges.gdshader"


## Builds the flat rest layout for a page's cloth grid: [param cols] x
## [param rows] points spanning local X 0..page_width (spine to fore-edge)
## and Z -page_height/2..+page_height/2, indexed row-major (index = row*cols
## + col). BookPage owns and simulates these; this only computes where they
## start.
static func generate_page_grid(page_width: float, page_height: float, cols: int, rows: int) -> PackedVector3Array:
	var positions := PackedVector3Array()
	positions.resize(cols * rows)
	var half_h := page_height * 0.5
	for r in rows:
		var z := lerpf(-half_h, half_h, float(r) / float(rows - 1))
		for c in cols:
			var x := lerpf(0.0, page_width, float(c) / float(cols - 1))
			positions[r * cols + c] = Vector3(x, 0.0, z)
	return positions


## Builds a triangle mesh from the current grid point [param positions]
## (row-major, cols x rows, matching generate_page_grid's layout), with
## per-vertex normals recomputed from the live positions so lighting is
## correct as the cloth deforms. Shared (indexed) vertices, not duplicated
## per triangle, so the surface shades as one continuous sheet.
static func build_cloth_mesh_from_positions(positions: PackedVector3Array, cols: int, rows: int, col_u: PackedFloat32Array = PackedFloat32Array()) -> ArrayMesh:
	var normals := _compute_grid_normals(positions, cols, rows)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for r in rows:
		for c in cols:
			var i := r * cols + c
			st.set_normal(normals[i])
			var u := col_u[c] if col_u.size() == cols else float(c) / float(cols - 1)
			st.set_uv(Vector2(u, float(r) / float(rows - 1)))
			st.add_vertex(positions[i])

	for r in rows - 1:
		for c in cols - 1:
			var i0 := r * cols + c
			var i1 := (r + 1) * cols + c
			var i2 := (r + 1) * cols + c + 1
			var i3 := r * cols + c + 1
			st.add_index(i0)
			st.add_index(i2)
			st.add_index(i1)
			st.add_index(i0)
			st.add_index(i3)
			st.add_index(i2)

	return st.commit()


static func build_ribbon_mesh(points: PackedVector3Array, width: float, closed: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := width * 0.5
	var n := points.size()
	var segments := n if closed else n - 1
	for i in segments:
		var a := points[i]
		var b := points[(i + 1) % n]
		var dir := b - a
		if dir.length_squared() < 0.000001:
			continue
		dir = dir.normalized()
		var perp := Vector3(-dir.z, 0.0, dir.x) * half
		var a0 := a - perp
		var a1 := a + perp
		var b0 := b - perp
		var b1 := b + perp
		st.set_normal(Vector3.UP)
		st.add_vertex(a0)
		st.add_vertex(b0)
		st.add_vertex(b1)
		st.set_normal(Vector3.UP)
		st.add_vertex(a0)
		st.add_vertex(b1)
		st.add_vertex(a1)
	return st.commit()


static func _compute_grid_normals(positions: PackedVector3Array, cols: int, rows: int) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(positions.size())
	for r in rows:
		for c in cols:
			var i := r * cols + c
			var left := positions[i - 1] if c > 0 else positions[i]
			var right := positions[i + 1] if c < cols - 1 else positions[i]
			var up := positions[i - cols] if r > 0 else positions[i]
			var down := positions[i + cols] if r < rows - 1 else positions[i]
			var n := (down - up).cross(right - left)
			normals[i] = n.normalized() if n.length_squared() > 0.000001 else Vector3.UP
	return normals


static func build_page_material(profile: BookStyleProfile) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = profile.page_color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func build_cover_material(profile: BookStyleProfile) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = profile.base_color
	mat.roughness = profile.roughness_base
	mat.metallic = 0.0
	mat.metallic_specular = 0.25
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func build_label_material(profile: BookStyleProfile) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = profile.spine_label_color
	mat.roughness = 0.9
	return mat


static func build_page_edge_material(profile: BookStyleProfile) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(PAGE_EDGE_SHADER_PATH)
	mat.set_shader_parameter("paper_color", profile.page_edge_color)
	mat.set_shader_parameter("line_color", profile.page_edge_color.darkened(0.18))
	mat.set_shader_parameter("line_strength", 0.28)
	return mat


static func build_page_content_material(profile: BookStyleProfile, texture: Texture2D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(PAGE_CONTENT_SHADER_PATH)
	mat.set_shader_parameter("page_atlas", texture)
	mat.set_shader_parameter("paper_color", profile.page_color)
	return mat


static func build_beveled_box_mesh(size: Vector3, bevel: float) -> ArrayMesh:
	var half := size * 0.5
	var b := clampf(bevel, 0.0, minf(half.x, minf(half.y, half.z)) * 0.48)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for axis in 3:
		for sign_value in [-1.0, 1.0]:
			var u_axis := (axis + 1) % 3
			var v_axis := (axis + 2) % 3
			var normal := Vector3.ZERO
			normal[axis] = sign_value
			var corners: Array[Vector2] = [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]
			var points: Array[Vector3] = []
			for corner in corners:
				var p := Vector3.ZERO
				p[axis] = sign_value * half[axis]
				p[u_axis] = corner.x * (half[u_axis] - b)
				p[v_axis] = corner.y * (half[v_axis] - b)
				points.append(p)
			_add_quad_oriented(
				st, points[0], points[1], points[2], points[3], normal,
				Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)
			)

	if b <= 0.000001:
		return st.commit()

	for axis_a in 3:
		for axis_b in range(axis_a + 1, 3):
			var axis_c := 3 - axis_a - axis_b
			for sign_a in [-1.0, 1.0]:
				for sign_b in [-1.0, 1.0]:
					var normal := Vector3.ZERO
					normal[axis_a] = sign_a
					normal[axis_b] = sign_b
					normal = normal.normalized()
					var p0 := Vector3.ZERO
					var p1 := Vector3.ZERO
					p0[axis_a] = sign_a * half[axis_a]
					p0[axis_b] = sign_b * (half[axis_b] - b)
					p0[axis_c] = half[axis_c] - b
					p1[axis_a] = sign_a * (half[axis_a] - b)
					p1[axis_b] = sign_b * half[axis_b]
					p1[axis_c] = half[axis_c] - b
					var p2 := p1
					var p3 := p0
					p2[axis_c] = -(half[axis_c] - b)
					p3[axis_c] = -(half[axis_c] - b)
					_add_quad_oriented(
						st, p0, p1, p2, p3, normal,
						Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0)
					)

	for sign_x in [-1.0, 1.0]:
		for sign_y in [-1.0, 1.0]:
			for sign_z in [-1.0, 1.0]:
				var normal := Vector3(sign_x, sign_y, sign_z).normalized()
				var p0 := Vector3(sign_x * half.x, sign_y * (half.y - b), sign_z * (half.z - b))
				var p1 := Vector3(sign_x * (half.x - b), sign_y * half.y, sign_z * (half.z - b))
				var p2 := Vector3(sign_x * (half.x - b), sign_y * (half.y - b), sign_z * half.z)
				_add_triangle_oriented(st, p0, p1, p2, normal)

	return st.commit()


static func build_spine_mesh(height: float, depth: float, bulge: float, segments: int = 8) -> ArrayMesh:
	height = maxf(height, 0.0001)
	depth = maxf(depth, 0.0001)
	bulge = maxf(bulge, 0.0)
	segments = maxi(segments, 2)
	var half_depth := depth * 0.5
	var profile: Array[Vector2] = []
	for i in segments + 1:
		var t := float(i) / float(segments)
		profile.append(Vector2(-bulge * sin(PI * t), t * height))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in segments:
		var a := profile[i]
		var c := profile[i + 1]
		var tangent := (c - a).normalized()
		var normal_a := Vector3(-tangent.y, tangent.x, 0.0).normalized()
		var tangent_next := (profile[mini(i + 2, segments)] - c).normalized()
		var normal_b := Vector3(-tangent_next.y, tangent_next.x, 0.0).normalized()
		var normal := (normal_a + normal_b).normalized()
		var p0 := Vector3(a.x, a.y, -half_depth)
		var p1 := Vector3(c.x, c.y, -half_depth)
		var p2 := Vector3(c.x, c.y, half_depth)
		var p3 := Vector3(a.x, a.y, half_depth)
		_add_quad_oriented(
			st, p0, p1, p2, p3, normal,
			Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)
		)

	var inner_normal := Vector3.RIGHT
	_add_quad_oriented(
		st,
		Vector3(0.0, 0.0, -half_depth), Vector3(0.0, height, -half_depth),
		Vector3(0.0, height, half_depth), Vector3(0.0, 0.0, half_depth),
		inner_normal, Vector2.ZERO, Vector2(0.0, 1.0), Vector2.ONE, Vector2(1.0, 0.0)
	)

	for sign_z in [-1.0, 1.0]:
		var z: float = sign_z * half_depth
		var cap_normal := Vector3(0.0, 0.0, sign_z)
		for i in range(1, segments):
			var p0 := Vector3(profile[0].x, profile[0].y, z)
			var p1 := Vector3(profile[i].x, profile[i].y, z)
			var p2 := Vector3(profile[i + 1].x, profile[i + 1].y, z)
			_add_triangle_oriented(st, p0, p1, p2, cap_normal)

	return st.commit()


static func _add_quad_oriented(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3,
	uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2
) -> void:
	if (b - a).cross(c - a).dot(normal) > 0.0:
		var point_swap := b
		b = d
		d = point_swap
		var uv_swap := uv_b
		uv_b = uv_d
		uv_d = uv_swap
	_add_quad(st, a, b, c, d, normal, uv_a, uv_b, uv_c, uv_d)


static func _add_triangle_oriented(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	if (b - a).cross(c - a).dot(normal) > 0.0:
		var point_swap := b
		b = c
		c = point_swap
	st.set_normal(normal)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(b)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(c)


static func _add_quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3,
	uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2
) -> void:
	st.set_normal(normal)
	st.set_uv(uv_a)
	st.add_vertex(a)
	st.set_uv(uv_b)
	st.add_vertex(b)
	st.set_uv(uv_c)
	st.add_vertex(c)

	st.set_normal(normal)
	st.set_uv(uv_a)
	st.add_vertex(a)
	st.set_uv(uv_c)
	st.add_vertex(c)
	st.set_uv(uv_d)
	st.add_vertex(d)


## Extrudes the closed cross-section [param polygon] (book XY) along Z by
## [param depth], centred on Z = 0: side walls (smooth along curves, sharp
## at corners) plus end caps, as one surface.
static func build_prism_mesh(polygon: PackedVector2Array, depth: float) -> ArrayMesh:
	var all_edges := PackedInt32Array()
	for e in polygon.size():
		all_edges.append(e)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_prism_sides(st, polygon, depth, all_edges)
	_add_prism_caps(st, polygon, depth)
	return st.commit()


## A page block between two sheet curves, each from spine to fore-edge
## ([param top] above [param bottom]), extruded along Z by [param depth].
## Surface 0 is the paper faces (top and bottom sheets); surface 1 the cut
## edges (fore-edge, spine side, head and tail), for the page-edge material.
static func build_page_block_mesh(top: PackedVector2Array, bottom: PackedVector2Array, depth: float) -> ArrayMesh:
	var polygon := PackedVector2Array(top)
	var reversed_bottom := PackedVector2Array(bottom)
	reversed_bottom.reverse()
	polygon.append_array(reversed_bottom)
	# Edges: top curve, fore-edge, bottom curve (reversed), spine side.
	var paper := PackedInt32Array()
	var cut := PackedInt32Array()
	for e in polygon.size():
		var on_top := e < top.size() - 1
		var on_bottom := e >= top.size() and e < polygon.size() - 1
		if on_top or on_bottom:
			paper.append(e)
		else:
			cut.append(e)

	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_prism_sides(st, polygon, depth, paper)
	st.commit(mesh)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_prism_sides(st, polygon, depth, cut)
	_add_prism_caps(st, polygon, depth)
	st.commit(mesh)
	return mesh


## Walls for the given edges of [param polygon] (edge e runs from point e to
## point e+1). Normals point out of the polygon and are averaged with a
## neighbouring edge's where the outline turns gently (a sampled curve),
## kept separate at corners.
static func _add_prism_sides(st: SurfaceTool, polygon: PackedVector2Array, depth: float, edges: PackedInt32Array) -> void:
	var n := polygon.size()
	if n < 3:
		return
	var winding := 1.0 if _signed_area(polygon) > 0.0 else -1.0
	var normals: Array[Vector2] = []
	for e in n:
		var d := polygon[(e + 1) % n] - polygon[e]
		# Outward: to the right of the edge for a counter-clockwise outline.
		normals.append((Vector2(d.y, -d.x) * winding).normalized())
	var half := depth * 0.5
	for e in edges:
		var a := polygon[e]
		var b := polygon[(e + 1) % n]
		if a.distance_squared_to(b) < 1e-14:
			continue
		var na := _smooth_normal(normals[(e - 1 + n) % n], normals[e])
		var nb := _smooth_normal(normals[(e + 1) % n], normals[e])
		var verts := [Vector3(a.x, a.y, -half), Vector3(b.x, b.y, -half), Vector3(b.x, b.y, half), Vector3(a.x, a.y, half)]
		var norms := [Vector3(na.x, na.y, 0.0), Vector3(nb.x, nb.y, 0.0), Vector3(nb.x, nb.y, 0.0), Vector3(na.x, na.y, 0.0)]
		var face := Vector3(normals[e].x, normals[e].y, 0.0)
		var order := [0, 1, 2, 0, 2, 3]
		# Godot's front faces wind clockwise seen from outside (as in
		# _add_quad_oriented): cross product against the normal, not along it.
		if ((verts[1] - verts[0]) as Vector3).cross(verts[2] - verts[0]).dot(face) > 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for k in order:
			st.set_normal(norms[k])
			st.set_uv(Vector2(float(k == 1 or k == 2), float(k >= 2)))
			st.add_vertex(verts[k])


static func _smooth_normal(neighbour: Vector2, own: Vector2) -> Vector2:
	if neighbour.dot(own) > cos(deg_to_rad(40.0)):
		return (neighbour + own).normalized()
	return own


static func _add_prism_caps(st: SurfaceTool, polygon: PackedVector2Array, depth: float) -> void:
	var tris := Geometry2D.triangulate_polygon(polygon)
	if tris.is_empty():
		return
	var half := depth * 0.5
	for sign_z in [-1.0, 1.0]:
		var normal := Vector3(0.0, 0.0, sign_z)
		for t in range(0, tris.size(), 3):
			var a := polygon[tris[t]]
			var b := polygon[tris[t + 1]]
			var c := polygon[tris[t + 2]]
			_add_triangle_oriented(st, Vector3(a.x, a.y, sign_z * half), Vector3(b.x, b.y, sign_z * half), Vector3(c.x, c.y, sign_z * half), normal)


static func _signed_area(polygon: PackedVector2Array) -> float:
	var area := 0.0
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		area += a.x * b.y - b.x * a.y
	return area * 0.5
