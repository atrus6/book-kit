class_name BookPaginator
extends RefCounted

const FALLBACK_TEXTURE_WIDTH := 512
const FALLBACK_TEXTURE_HEIGHT := 792
const FALLBACK_FONT_SIZE := 22
const FALLBACK_MARGIN := 48
const FOOTER_GAP := 12


static func paginate(text: String, profile: BookStyleProfile) -> PackedStringArray:
	var normalized := text.replace("\r\n", "\n").replace("\r", "\n")
	if normalized.strip_edges().is_empty():
		return PackedStringArray()

	var texture_size := Vector2i(FALLBACK_TEXTURE_WIDTH, FALLBACK_TEXTURE_HEIGHT)
	var margin := FALLBACK_MARGIN
	var font: Font = ThemeDB.fallback_font
	var font_size := FALLBACK_FONT_SIZE
	var line_spacing := 4
	if profile:
		texture_size = profile.get_page_texture_size()
		margin = profile.get_page_margin_px()
		font = profile.get_page_font()
		font_size = maxi(profile.page_font_size, 6)
		line_spacing = maxi(profile.page_line_spacing_px, 0)

	var footer_height := font.get_height(font_size) + FOOTER_GAP
	var content_width := maxf(float(texture_size.x - margin * 2), 32.0)
	var content_height := maxf(float(texture_size.y - margin * 2) - footer_height, 32.0)
	var line_height := maxf(font.get_height(font_size) + float(line_spacing), 1.0)
	var max_lines := maxi(int(floor(content_height / line_height)), 1)

	var lines := _wrap_text(normalized, font, font_size, content_width)
	var pages := PackedStringArray()
	var current_lines := PackedStringArray()
	for line in lines:
		current_lines.append(line)
		if current_lines.size() >= max_lines:
			pages.append("\n".join(current_lines))
			current_lines = PackedStringArray()
	if not current_lines.is_empty():
		pages.append("\n".join(current_lines))
	return pages


static func _wrap_text(text: String, font: Font, font_size: int, max_width: float) -> PackedStringArray:
	var lines := PackedStringArray()
	var paragraphs := text.split("\n", true)
	for paragraph in paragraphs:
		var clean := paragraph.replace("\t", " ").strip_edges()
		if clean.is_empty():
			lines.append("")
			continue
		var words := clean.split(" ", false)
		var line := ""
		for word in words:
			var candidate := word if line.is_empty() else line + " " + word
			if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
				line = candidate
				continue
			if not line.is_empty():
				lines.append(line)
				line = ""
			if font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
				line = word
				continue
			var broken := _break_word(word, font, font_size, max_width)
			for i in broken.size():
				if i == broken.size() - 1:
					line = broken[i]
				else:
					lines.append(broken[i])
		if not line.is_empty():
			lines.append(line)
	return lines


static func _break_word(word: String, font: Font, font_size: int, max_width: float) -> PackedStringArray:
	var pieces := PackedStringArray()
	var current := ""
	for i in word.length():
		var character := word.substr(i, 1)
		var candidate := current + character
		if current.is_empty() or font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
			current = candidate
		else:
			pieces.append(current)
			current = character
	if not current.is_empty():
		pieces.append(current)
	return pieces
