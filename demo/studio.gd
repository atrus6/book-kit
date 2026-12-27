extends Node3D

const PRESETS := [
	"res://addons/book_kit/resources/presets/hardcover_olive.tres",
	"res://addons/book_kit/resources/presets/hardcover_rust.tres",
	"res://addons/book_kit/resources/presets/hardcover_teal.tres",
	"res://addons/book_kit/resources/presets/hardcover_navy.tres",
	"res://addons/book_kit/resources/presets/hardcover_plum.tres",
	"res://addons/book_kit/resources/presets/hardcover_mustard.tres",
	"res://addons/book_kit/resources/presets/hardcover_cream.tres",
	"res://addons/book_kit/resources/presets/hardcover_sage.tres",
]

const ORBIT_SPEED := 0.005
const ZOOM_SPEED := 0.08
const FOCUS := Vector3(0.02, 0.04, 0.0)

@onready var book: BookInstance = $Book
@onready var camera: Camera3D = $Camera3D
@onready var status: Label = $UI/Status

var _preset_index := 0
var _orbiting := false
var _yaw := 0.0
var _pitch := 0.0
var _distance := 0.0
var _input: BookFlatscreenInteraction


func _ready() -> void:
	var offset := camera.position - FOCUS
	_distance = offset.length()
	_pitch = asin(offset.y / _distance)
	_yaw = atan2(offset.x, offset.z)
	_update_camera()
	_input = BookFlatscreenInteraction.new()
	_input.name = "FlatscreenInteraction"
	add_child(_input)
	_input.setup(book, camera)
	_update_status()


func _update_camera() -> void:
	var offset := Vector3(
		_distance * cos(_pitch) * sin(_yaw),
		_distance * sin(_pitch),
		_distance * cos(_pitch) * cos(_yaw)
	)
	camera.position = FOCUS + offset
	camera.look_at(FOCUS, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = event.pressed
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_distance = clampf(_distance * (1.0 - ZOOM_SPEED), 0.12, 1.5)
			_update_camera()
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_distance = clampf(_distance * (1.0 + ZOOM_SPEED), 0.12, 1.5)
			_update_camera()
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventMouseMotion and _orbiting:
		_yaw -= event.relative.x * ORBIT_SPEED
		_pitch = clampf(_pitch + event.relative.y * ORBIT_SPEED, deg_to_rad(5.0), deg_to_rad(80.0))
		_update_camera()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			book.open_amount = 0.0 if book.open_amount > 0.5 else 1.0
			_update_status()
		elif event.keycode == KEY_RIGHT:
			book.pool.advance()
			_update_status()
		elif event.keycode == KEY_LEFT:
			book.pool.retreat()
			_update_status()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_8:
			_preset_index = event.keycode - KEY_1
			_apply_preset()
		elif event.keycode == KEY_R:
			book.open_amount = 0.0
			book.pool.current_page_index = 0
			book.pool.refresh()
			_update_status()


func _apply_preset() -> void:
	var preset: BookStyleProfile = load(PRESETS[_preset_index])
	if not preset:
		return
	book.style_profile = preset
	book.set_cover_color(preset.base_color)
	_update_status()


func _update_status() -> void:
	if not status:
		return
	var title := book.document.title if book.document and not book.document.title.is_empty() else (book.style_profile.title_text if book.style_profile else "Book Kit")
	status.text = "%s\nCover: %s   Spread: %d / %d\n1-8 palette   Space cover   Left/Right pages   R reset   Right-drag orbit   Wheel zoom" % [
		title,
		"open" if book.open_amount > 0.5 else "closed",
		book.pool.current_page_index,
		book.pool.get_sheet_count(),
	]
