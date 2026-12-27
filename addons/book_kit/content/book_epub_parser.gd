class_name BookEpubParser
extends RefCounted

const CONTAINER_PATH := "META-INF/container.xml"


static func parse(path: String) -> BookDocument:
	if not FileAccess.file_exists(path):
		push_warning("Book Kit: EPUB not found: " + path)
		return null
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		push_warning("Book Kit: could not open EPUB: " + path)
		return null

	var container_data := zip.read_file(CONTAINER_PATH)
	if container_data.is_empty():
		zip.close()
		push_warning("Book Kit: EPUB has no container.xml: " + path)
		return null

	var opf_path := _find_opf_path(container_data.get_string_from_utf8())
	if opf_path.is_empty():
		zip.close()
		push_warning("Book Kit: EPUB container has no rootfile: " + path)
		return null

	var opf_data := zip.read_file(opf_path)
	if opf_data.is_empty():
		zip.close()
		push_warning("Book Kit: EPUB OPF missing: " + opf_path)
		return null

	var opf := _parse_opf(opf_data.get_string_from_utf8())
	var doc := BookDocument.new()
	doc.source_path = path
	doc.title = opf.get("title", "")
	doc.author = opf.get("author", "")
	doc.language = opf.get("language", "")

	var chapters := PackedStringArray()
	for href in opf.get("spine", PackedStringArray()):
		var full_path := _resolve_zip_path(opf_path.get_base_dir(), href)
		var chapter_data := zip.read_file(full_path)
		if chapter_data.is_empty():
			continue
		var chapter_text := _extract_text(chapter_data.get_string_from_utf8())
		if not chapter_text.is_empty():
			chapters.append(chapter_text)

	var cover_href: String = opf.get("cover", "")
	if not cover_href.is_empty():
		var cover_path := _resolve_zip_path(opf_path.get_base_dir(), cover_href)
		var cover_data := zip.read_file(cover_path)
		if not cover_data.is_empty():
			doc.cover_texture = _image_from_bytes(cover_data)

	zip.close()
	doc.raw_text = "\n\n".join(chapters)
	if doc.raw_text.is_empty():
		push_warning("Book Kit: EPUB contained no readable text: " + path)
		return null
	return doc


static func _local_xml_name(node_name: String) -> String:
	var colon := node_name.find(":")
	if colon >= 0:
		return node_name.substr(colon + 1)
	return node_name


static func _find_opf_path(container_xml: String) -> String:
	var parser := XMLParser.new()
	if parser.open_buffer(container_xml.to_utf8_buffer()) != OK:
		return ""
	while parser.read() == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name() == "rootfile":
			return parser.get_named_attribute_value_safe("full-path")
	return ""


static func _parse_opf(opf_xml: String) -> Dictionary:
	var result := {"title": "", "author": "", "language": "", "spine": PackedStringArray(), "cover": ""}
	var parser := XMLParser.new()
	if parser.open_buffer(opf_xml.to_utf8_buffer()) != OK:
		return result

	var manifest: Dictionary = {}
	var current_text_field := ""
	var in_metadata := false
	var in_manifest := false
	var in_spine := false
	var metadata_values := {"title": "", "author": "", "language": ""}
	var spine_ids := PackedStringArray()
	var cover_id := ""
	var cover_candidate := ""

	while parser.read() == OK:
		var node_type := parser.get_node_type()
		if node_type == XMLParser.NODE_ELEMENT:
			var node_name := _local_xml_name(parser.get_node_name())
			if node_name == "metadata":
				in_metadata = true
			elif node_name == "manifest":
				in_manifest = true
			elif node_name == "spine":
				in_spine = true
			elif node_name == "item" and in_manifest:
				var item_id := parser.get_named_attribute_value_safe("id")
				var href := parser.get_named_attribute_value_safe("href")
				var media_type := parser.get_named_attribute_value_safe("media-type")
				var properties := parser.get_named_attribute_value_safe("properties")
				if not item_id.is_empty() and not href.is_empty():
					manifest[item_id] = href
				if properties.contains("cover-image"):
					result.cover = href
				elif media_type.begins_with("image/") and cover_candidate.is_empty():
					cover_candidate = href
			elif node_name == "itemref" and in_spine:
				if parser.get_named_attribute_value_safe("linear") != "no":
					spine_ids.append(parser.get_named_attribute_value_safe("idref"))
			elif in_metadata and (node_name == "title" or node_name == "creator" or node_name == "language"):
				current_text_field = "author" if node_name == "creator" else node_name
			elif node_name == "meta" and in_metadata:
				var meta_name := parser.get_named_attribute_value_safe("name")
				var meta_content := parser.get_named_attribute_value_safe("content")
				if meta_name == "cover" and not meta_content.is_empty():
					cover_id = meta_content
		elif node_type == XMLParser.NODE_TEXT:
			if in_metadata and not current_text_field.is_empty():
				metadata_values[current_text_field] += parser.get_node_data().strip_edges()
		elif node_type == XMLParser.NODE_ELEMENT_END:
			var node_name := _local_xml_name(parser.get_node_name())
			if node_name == "metadata":
				in_metadata = false
			elif node_name == "manifest":
				in_manifest = false
			elif node_name == "spine":
				in_spine = false
			elif node_name == current_text_field or (node_name == "creator" and current_text_field == "author"):
				current_text_field = ""

	result.title = metadata_values.title
	result.author = metadata_values.author
	result.language = metadata_values.language
	for id in spine_ids:
		if manifest.has(id):
			result.spine.append(manifest[id])
	if result.cover.is_empty() and not cover_id.is_empty():
		result.cover = manifest.get(cover_id, "")
	if result.cover.is_empty():
		result.cover = cover_candidate
	return result


static func _extract_text(xhtml: String) -> String:
	var text := xhtml
	text = _regex_replace(text, "(?is)<head\\b.*?</head>", "")
	text = _regex_replace(text, "(?is)<script\\b.*?</script>", "")
	text = _regex_replace(text, "(?is)<style\\b.*?</style>", "")
	text = _regex_replace(text, "(?is)<!--.*?-->", "")
	text = _regex_replace(text, "(?i)<br\\s*/?>", "\n")
	text = _regex_replace(text, "(?i)</(p|div|h[1-6]|li|tr|blockquote|section|article)>", "\n\n")
	text = _regex_replace(text, "(?i)<li\\b[^>]*>", "• ")
	text = _regex_replace(text, "(?i)<img\\b[^>]*alt=[\"']([^\"']*)[\"'][^>]*>", " $1 ")
	text = _regex_replace(text, "(?s)<[^>]+>", "")
	text = _decode_entities(text)
	text = text.replace("\r\n", "\n").replace("\r", "\n")
	text = _regex_replace(text, "[ \\t]+", " ")
	text = _regex_replace(text, "\\n[ ]+", "\n")
	text = _regex_replace(text, "\\n{3,}", "\n\n")
	return text.strip_edges()


static func _decode_entities(text: String) -> String:
	var decoded := text
	decoded = decoded.replace("&nbsp;", " ")
	decoded = decoded.replace("&amp;", "&")
	decoded = decoded.replace("&lt;", "<")
	decoded = decoded.replace("&gt;", ">")
	decoded = decoded.replace("&quot;", "\"")
	decoded = decoded.replace("&apos;", "'")
	decoded = decoded.replace("&#39;", "'")
	decoded = decoded.replace("&mdash;", "—")
	decoded = decoded.replace("&ndash;", "–")
	decoded = decoded.replace("&hellip;", "…")
	decoded = decoded.replace("&rsquo;", "’")
	decoded = decoded.replace("&lsquo;", "‘")
	decoded = decoded.replace("&ldquo;", "“")
	decoded = decoded.replace("&rdquo;", "”")
	var numeric := RegEx.new()
	numeric.compile("&#(x?[0-9a-fA-F]+);")
	for match_result in numeric.search_all(decoded):
		var token := match_result.get_string(1)
		var code := 0
		if token.begins_with("x") or token.begins_with("X"):
			code = token.substr(1).hex_to_int()
		else:
			code = token.to_int()
		if code > 0:
			decoded = decoded.replace(match_result.get_string(), String.chr(code))
	return decoded


static func _regex_replace(text: String, pattern: String, replacement: String) -> String:
	var regex := RegEx.new()
	if regex.compile(pattern) != OK:
		return text
	return regex.sub(text, replacement, true)


static func _resolve_zip_path(base_dir: String, href: String) -> String:
	var decoded := href.uri_decode()
	if decoded.begins_with("/"):
		decoded = decoded.substr(1)
	var combined := decoded if base_dir.is_empty() else base_dir.path_join(decoded)
	return combined.simplify_path()


static func _image_from_bytes(data: PackedByteArray) -> Texture2D:
	if data.size() < 12:
		return null
	var image := Image.new()
	var is_png := data[0] == 0x89 and data[1] == 0x50 and data[2] == 0x4e and data[3] == 0x47
	var is_jpg := data[0] == 0xff and data[1] == 0xd8
	var is_webp := data[0] == 0x52 and data[1] == 0x49 and data[2] == 0x46 and data[3] == 0x46
	if is_png and image.load_png_from_buffer(data) == OK:
		return ImageTexture.create_from_image(image)
	if is_jpg and image.load_jpg_from_buffer(data) == OK:
		return ImageTexture.create_from_image(image)
	if is_webp and image.load_webp_from_buffer(data) == OK:
		return ImageTexture.create_from_image(image)
	return null
