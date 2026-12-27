class_name BookSpine
extends RefCounted
## The one place the book's binding geometry comes from: the spine, where
## each sheet is bound into it, the shape every sheet takes on either side,
## and where the front board hinges. The spine mesh, the front cover, the
## live pages and both page-block stacks all read it, so they can't drift
## apart (each computing its own placement is what left pages lying loose
## on the desk, unattached to the spine).
##
## Everything is a cross-section in the book's local XY plane (X across the
## spread, Y up), extruded along Z by the page height.
##
## The spine is a straight run, as long as the page block is thick, starting
## at the back board's inner edge [method back_hinge]. Closed, it stands
## upright; as the book opens it lies over until, fully open, it's flat
## under the gutter. Sheet i is bound at its own point along it, in binding
## order (sheet 0, nearest the front cover, at the far end).
##
## A sheet leaves the spine square to it, curves over, and lands flat on its
## own layer of its stack. Every unread sheet's curve is an arc around the
## back board's hinge and every read sheet's around the front board's, with
## radii one sheet apart: neighbouring sheets nest without crossing, and the
## top sheets of a tall stack arc up out of the gutter as in a real book.

## A sheet's shape on one side: bound at [member hinge], leaving the spine
## at tangent angle [member start_angle] (radians, from +X), bending around
## an arc of [member radius] until it lies flat toward [member side] (+1
## right, the unread side; -1 left, the read side), then straight.
class SheetShape:
	var hinge: Vector2
	var start_angle: float
	var radius: float
	var side: int
	var length: float

	## Tangent angle at arc length [param u] from the hinge.
	func angle_at(u: float) -> float:
		if radius <= 0.0:
			return 0.0 if side > 0 else PI
		if side > 0:
			return maxf(start_angle - u / radius, 0.0)
		return minf(start_angle + u / radius, PI)

	## Point at arc length [param u] from the hinge (exact: arc, then line).
	func point_at(u: float) -> Vector2:
		var end_angle := 0.0 if side > 0 else PI
		if radius <= 0.0:
			return hinge + Vector2(cos(end_angle), sin(end_angle)) * u
		var sweep := absf(end_angle - start_angle)
		var arc_len := sweep * radius
		var a := angle_at(minf(u, arc_len))
		var p: Vector2
		if side > 0:
			var center := hinge + radius * Vector2(sin(start_angle), -cos(start_angle))
			p = center + radius * Vector2(-sin(a), cos(a))
		else:
			var center := hinge + radius * Vector2(-sin(start_angle), cos(start_angle))
			p = center + radius * Vector2(sin(a), -cos(a))
		if u > arc_len:
			p += Vector2(cos(end_angle), sin(end_angle)) * (u - arc_len)
		return p

	## Height of the sheet above [param x], or -INF where it doesn't reach
	## (between the spine and its own hinge, or past its fore-edge). The sheet
	## only ever runs one way in X from the hinge, so this is single-valued.
	func height_at_x(x: float) -> float:
		return BookSpine.height_on(points(HEIGHT_SAMPLES), x)

	## [param count] points from hinge to fore-edge, denser along the bend.
	func points(count: int) -> PackedVector2Array:
		var out := PackedVector2Array()
		for j in count:
			var t := float(j) / float(count - 1)
			out.append(point_at(length * pow(t, BEND_SAMPLE_POWER)))
		return out


## Spacing exponent for sampled curves: > 1 puts more points near the spine,
## where the bend is.
const BEND_SAMPLE_POWER := 1.6
## Points sampled along a sheet to look up its height (see height_at_x).
const HEIGHT_SAMPLES := 40

var sheet_count: int
## Thickness of one sheet (two pages of paper).
var sheet_thickness: float
var board_thickness: float
var page_width: float
## Run of the spine: the page block's thickness.
var length: float
## 0 closed .. 1 fully open (see BookInstance.open_amount).
var open_amount: float = 0.0


func _init(profile: BookStyleProfile) -> void:
	sheet_count = profile.get_sheet_count()
	sheet_thickness = profile.paper_thickness_mm * 0.001 * 2.0
	board_thickness = profile.get_board_thickness_m()
	page_width = profile.get_trim_size_m().x
	length = sheet_count * sheet_thickness


## Direction the spine runs from the back board toward the front board.
func direction() -> Vector2:
	var a := PI * 0.5 * open_amount
	return Vector2(-sin(a), cos(a))


## Direction sheets leave the spine (square to it, away from its outside).
func leave_direction() -> Vector2:
	return Vector2(cos(start_angle()), sin(start_angle()))


func start_angle() -> float:
	return PI * 0.5 * open_amount


## Inner edge of the back board, where the spine starts (fixed: the back
## board is the book's base).
func back_hinge() -> Vector2:
	return Vector2(0.0, board_thickness)


## Inner edge of the front board, where the spine ends.
func front_hinge() -> Vector2:
	return back_hinge() + direction() * length


## How far along the spine sheet [param i] is bound.
func binding_distance(i: int) -> float:
	return (sheet_count - 1 - i + 0.5) * sheet_thickness


func hinge(i: int) -> Vector2:
	return back_hinge() + direction() * binding_distance(i)


## Sheet [param i] lying on the unread (right) stack. [param lift] widens its
## arc around the same binding point, raising it clear of whatever lies just
## under it (the stack, or the front board) so the two don't depth-fight.
func unread_shape(i: int, lift: float = 0.0) -> SheetShape:
	var shape := _unread_at(binding_distance(i))
	shape.radius += lift
	return shape


## Sheet [param i] lying on the read (left) stack ([param lift] as above).
func read_shape(i: int, lift: float = 0.0) -> SheetShape:
	var shape := _read_at(binding_distance(i))
	shape.radius += lift
	return shape


## Height sheet [param i] lies at, flat, on the unread stack (fully open).
func unread_height(i: int) -> float:
	return board_thickness + binding_distance(i)


## Height sheet [param i] lies at, flat, on the read stack (fully open).
func read_height(i: int) -> float:
	return board_thickness + length - binding_distance(i)


## Cross-section of the unread page block from sheet [param top] down to the
## back board, as (top curve, bottom curve), each from spine to fore-edge.
func unread_block(top: int, samples: int) -> Array[PackedVector2Array]:
	var top_shape := _unread_at(binding_distance(top) + sheet_thickness * 0.5)
	var bottom_shape := _unread_at(0.0)
	return [top_shape.points(samples), bottom_shape.points(samples)]


## Cross-section of the read page block from sheet [param top] down to the
## front board.
func read_block(top: int, samples: int) -> Array[PackedVector2Array]:
	var top_shape := _read_at(binding_distance(top) - sheet_thickness * 0.5)
	var bottom_shape := _read_at(length)
	return [top_shape.points(samples), bottom_shape.points(samples)]


func _unread_at(distance: float) -> SheetShape:
	var shape := SheetShape.new()
	shape.hinge = back_hinge() + direction() * distance
	shape.start_angle = start_angle()
	shape.radius = maxf(distance, 0.0)
	shape.side = 1
	shape.length = page_width
	return shape


func _read_at(distance: float) -> SheetShape:
	var shape := SheetShape.new()
	shape.hinge = back_hinge() + direction() * distance
	shape.start_angle = start_angle()
	shape.radius = maxf(length - distance, 0.0)
	shape.side = -1
	shape.length = page_width
	return shape


## Height of the curve through [param pts] (running one way in X, from the
## spine outward) above [param x]. Past the far end it carries on level (a
## sheet held out beyond the stack still rests at the stack's height); short
## of the near end, between the spine and the curve, it's -INF (no floor).
static func height_on(pts: PackedVector2Array, x: float) -> float:
	if pts.size() < 2:
		return -INF
	var outward := signf(pts[pts.size() - 1].x - pts[0].x)
	if (x - pts[pts.size() - 1].x) * outward >= 0.0:
		return pts[pts.size() - 1].y
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		if (x - a.x) * (x - b.x) <= 0.0 and not is_equal_approx(a.x, b.x):
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return -INF
