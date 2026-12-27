extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var path := "res://alice-in-wonderland.epub"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		path = args[0]
	var doc := BookEpubParser.parse(path)
	if not doc:
		print("PARSE FAILED")
		quit()
		return
	print("title=", doc.title)
	print("author=", doc.author)
	print("language=", doc.language)
	print("raw_len=", doc.raw_text.length())
	print("cover=", doc.cover_texture)
	var profile: BookStyleProfile = load("res://addons/book_kit/resources/presets/hardcover_olive.tres")
	var pages := doc.get_paginated_pages(profile)
	print("pages=", pages.size())
	for i in mini(pages.size(), 2):
		print("--- page ", i + 1, " ---")
		print(pages[i].substr(0, 500))
	quit()
