@tool
class_name BookKitDock
extends VBoxContainer

signal create_book_requested
signal import_epub_requested
signal open_demo_requested


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "Book Kit"
	title.add_theme_font_size_override("font_size", 18)
	add_child(title)

	var description := Label.new()
	description.text = "Procedural hardcover books with real page turns and EPUB content."
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(180.0, 0.0)
	add_child(description)

	_add_button("Create Book", create_book_requested.emit)
	_add_button("Import EPUB as Book", import_epub_requested.emit)
	_add_button("Open Studio Demo", open_demo_requested.emit)

	var hint := Label.new()
	hint.text = "Or add a BookInstance node and assign a BookStyleProfile and BookDocument."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	add_child(hint)


func _add_button(label_text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = label_text
	button.pressed.connect(callback)
	add_child(button)
