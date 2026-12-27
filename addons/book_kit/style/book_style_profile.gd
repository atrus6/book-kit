@tool
class_name BookStyleProfile
extends Resource

enum TrimSizePreset { MASS_MARKET, TRADE_PAPERBACK, A5, A4, CUSTOM }
enum BindingType { PAPERBACK, HARDCOVER }
enum CoverMaterialType { LEATHER, CLOTH, PAPER_PRINTED, VINYL }
enum PageEdgeStyle { PLAIN, GILT, MARBLED, DECKLE }

@export_group("Size")
@export var trim_size_preset: TrimSizePreset = TrimSizePreset.TRADE_PAPERBACK
@export var custom_size_mm: Vector2 = Vector2(140.0, 216.0)
@export var cover_overhang_mm: float = 3.0

@export_group("Thickness")
@export_range(1, 2000) var page_count: int = 120
@export var paper_thickness_mm: float = 0.1
@export var binding_type: BindingType = BindingType.HARDCOVER
@export var board_thickness_mm: float = 2.0

@export_group("Material")
@export var cover_material: CoverMaterialType = CoverMaterialType.CLOTH
@export var base_color: Color = Color(0.26, 0.30, 0.064)
@export var accent_color: Color = Color(0.70, 0.61, 0.44)
@export var noise_seed: int = 0
@export var noise_scale: float = 8.0
@export var roughness_base: float = 0.82
@export var roughness_variance: float = 0.06
@export var wear_amount: float = 0.0
@export var wear_edge_bias: float = 0.0
@export var cover_bevel_mm: float = 1.4
@export var spine_bulge_mm: float = 3.5

@export_group("Palette")
@export var use_procedural_palette: bool = false
@export var palette_seed: int = 0

@export_group("Ornamentation")
@export var title_text: String = ""
@export var subtitle_text: String = ""
@export var author_text: String = ""
@export var title_font: Font
@export var show_cover_title: bool = false
@export var show_spine_label: bool = true
@export var spine_label_text: String = ""
@export var spine_label_width_mm: float = 20.0
@export var spine_label_height_mm: float = 10.0
@export var spine_label_color: Color = Color(0.70, 0.61, 0.44)
@export var spine_label_text_color: Color = Color(0.04, 0.03, 0.02)
@export var spine_label_font_size: int = 12
@export var emboss_strength: float = 0.5
@export var foil_color: Color = Color(0.83, 0.69, 0.22)
@export var cover_ornament_texture: Texture2D

@export_group("Page")
@export_range(4, 16) var page_grid_cols: int = 8
@export_range(3, 12) var page_grid_rows: int = 6
@export var page_color: Color = Color(0.88, 0.82, 0.71)
@export var page_font: Font
@export var page_font_size: int = 24
@export var page_text_color: Color = Color(0.04, 0.03, 0.02)
@export var page_margin_mm: float = 9.0
@export var page_line_spacing_px: int = 4
@export var page_texture_width: int = 512

@export_group("Page Edge")
@export var page_edge_style: PageEdgeStyle = PageEdgeStyle.PLAIN
@export var page_edge_color: Color = Color(0.77, 0.67, 0.48)


static func trim_size_mm(preset: TrimSizePreset, custom: Vector2) -> Vector2:
	match preset:
		TrimSizePreset.MASS_MARKET:
			return Vector2(108.0, 175.0)
		TrimSizePreset.TRADE_PAPERBACK:
			return Vector2(140.0, 216.0)
		TrimSizePreset.A5:
			return Vector2(148.0, 210.0)
		TrimSizePreset.A4:
			return Vector2(210.0, 297.0)
		_:
			return custom


func get_trim_size_m() -> Vector2:
	return trim_size_mm(trim_size_preset, custom_size_mm) * 0.001


func get_stack_thickness_m() -> float:
	return float(get_sheet_count()) * 2.0 * paper_thickness_mm * 0.001


func get_board_thickness_m() -> float:
	return board_thickness_mm * 0.001


func get_spine_thickness_m() -> float:
	return get_stack_thickness_m() + get_board_thickness_m() * 2.0


func get_page_block_size_m() -> Vector2:
	return get_trim_size_m()


func get_cover_size_m() -> Vector2:
	var trim := get_trim_size_m()
	var overhang := cover_overhang_mm * 0.001
	return Vector2(trim.x + overhang, trim.y + overhang * 2.0)


func get_cover_bevel_m() -> float:
	return cover_bevel_mm * 0.001


func get_spine_bulge_m() -> float:
	return spine_bulge_mm * 0.001


func get_sheet_count() -> int:
	return maxi(1, ceili(float(page_count) / 2.0))


func get_page_texture_size() -> Vector2i:
	var trim := get_trim_size_m()
	var width := maxi(page_texture_width, 128)
	var height := maxi(int(round(float(width) * trim.y / maxf(trim.x, 0.001))), 128)
	return Vector2i(width, height)


func get_page_margin_px() -> int:
	var trim := get_trim_size_m()
	var texture_size := get_page_texture_size()
	return maxi(int(round(page_margin_mm * 0.001 / maxf(trim.x, 0.001) * texture_size.x)), 8)


func get_page_font() -> Font:
	if page_font:
		return page_font
	return ThemeDB.fallback_font
