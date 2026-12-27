class_name BookDocument
extends Resource

@export var title: String = ""
@export var author: String = ""
@export var language: String = ""
@export_multiline var raw_text: String = ""
@export var pages: PackedStringArray = PackedStringArray()
@export var cover_texture: Texture2D
@export var source_path: String = ""


func page_count() -> int:
	return pages.size()


func get_paginated_pages(profile: BookStyleProfile) -> PackedStringArray:
	if not pages.is_empty():
		return pages
	if raw_text.is_empty():
		return PackedStringArray()
	var text := raw_text
	if not title.is_empty() and not raw_text.substr(0, 240).contains(title):
		var heading := title
		if not author.is_empty():
			heading += "\n" + author
		text = heading + "\n\n" + text
	return BookPaginator.paginate(text, profile)


static func from_text(p_title: String, p_author: String, p_text: String) -> BookDocument:
	var doc := BookDocument.new()
	doc.title = p_title
	doc.author = p_author
	doc.raw_text = p_text
	return doc
