extends "res://demo/studio.gd"


func _ready() -> void:
	super._ready()
	if book.document:
		book.pool.current_page_index = mini(12, book.pool.get_sheet_count() - 1)
		book.open_amount = 1.0
		book.pool.refresh()
		_update_status()
