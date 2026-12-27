class_name BookPageRenderer
extends Node

const FOOTER_GAP := 12

var profile: BookStyleProfile
var viewport: SubViewport
var front_label: RichTextLabel
var back_label: RichTextLabel
var front_number: Label
var back_number: Label
var texture_size: Vector2i


func setup(p_profile: BookStyleProfile) -> void:
	profile = p_profile
	texture_size = profile.get_page_texture_size()
	var margin := profile.get_page_margin_px()
	var font := profile.get_page_font()
	var font_size := maxi(profile.page_font_size, 6)
	var line_spacing := maxi(profile.page_line_spacing_px, 0)
	var footer_height := int(ceil(font.get_height(font_size))) + FOOTER_GAP
	var text_size := Vector2(texture_size.x - margin * 2, texture_size.y - margin * 2 - footer_height)

	viewport = SubViewport.new()
	viewport.name = "PageViewport"
	viewport.size = Vector2i(texture_size.x * 2, texture_size.y)
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)

	var front_background := ColorRect.new()
	front_background.color = profile.page_color
	front_background.position = Vector2.ZERO
	front_background.size = Vector2(texture_size)
	front_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(front_background)

	var back_background := ColorRect.new()
	back_background.color = profile.page_color
	back_background.position = Vector2(texture_size.x, 0.0)
	back_background.size = Vector2(texture_size)
	back_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(back_background)

	front_label = _make_text_label(font, font_size, line_spacing)
	front_label.position = Vector2(margin, margin)
	front_label.size = text_size
	front_label.name = "FrontText"
	viewport.add_child(front_label)

	back_label = _make_text_label(font, font_size, line_spacing)
	back_label.position = Vector2(texture_size.x + margin, margin)
	back_label.size = text_size
	back_label.name = "BackText"
	viewport.add_child(back_label)

	front_number = _make_number_label(font, font_size)
	front_number.position = Vector2(margin, texture_size.y - margin - footer_height + FOOTER_GAP)
	front_number.size = Vector2(texture_size.x - margin * 2, footer_height)
	front_number.name = "FrontNumber"
	viewport.add_child(front_number)

	back_number = _make_number_label(font, font_size)
	back_number.position = Vector2(texture_size.x + margin, texture_size.y - margin - footer_height + FOOTER_GAP)
	back_number.size = Vector2(texture_size.x - margin * 2, footer_height)
	back_number.name = "BackNumber"
	viewport.add_child(back_number)


func _make_text_label(font: Font, font_size: int, line_spacing: int) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = false
	label.fit_content = false
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("normal_font", font)
	label.add_theme_font_size_override("normal_font_size", font_size)
	label.add_theme_color_override("default_color", profile.page_text_color)
	label.add_theme_constant_override("line_separation", line_spacing)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_number_label(font: Font, font_size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", maxi(font_size - 6, 8))
	label.add_theme_color_override("font_color", profile.page_text_color.lightened(0.18))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func set_pages(front_text: String, front_page_number: int, back_text: String, back_page_number: int) -> void:
	if not front_label:
		return
	front_label.text = front_text
	back_label.text = back_text
	front_number.text = str(front_page_number) if front_page_number > 0 and not front_text.is_empty() else ""
	back_number.text = str(back_page_number) if back_page_number > 0 and not back_text.is_empty() else ""
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func get_texture() -> ViewportTexture:
	if not viewport:
		return null
	return viewport.get_texture()
