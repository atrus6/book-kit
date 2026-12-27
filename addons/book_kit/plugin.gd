@tool
extends EditorPlugin

const BOOK_SCENE := "res://addons/book_kit/core/book_instance.tscn"
const DEFAULT_PRESET := "res://addons/book_kit/resources/presets/hardcover_olive.tres"
const DEMO_SCENE := "res://demo/studio.tscn"
const IMPORT_DIR := "res://book_kit_imports"
const TOOL_CREATE := "Book Kit: Create Book"
const TOOL_IMPORT := "Book Kit: Import EPUB as Book"

var _epub_importer: BookEpubImportPlugin
var _dock: BookKitDock
var _file_dialog: EditorFileDialog


func _enter_tree() -> void:
	_epub_importer = BookEpubImportPlugin.new()
	add_import_plugin(_epub_importer)
	add_tool_menu_item(TOOL_CREATE, _create_book)
	add_tool_menu_item(TOOL_IMPORT, _import_epub)
	_build_dock()


func _exit_tree() -> void:
	if _epub_importer:
		remove_import_plugin(_epub_importer)
		_epub_importer = null
	remove_tool_menu_item(TOOL_CREATE)
	remove_tool_menu_item(TOOL_IMPORT)
	if _dock:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
	if _file_dialog:
		_file_dialog.queue_free()
		_file_dialog = null


func _build_dock() -> void:
	_dock = BookKitDock.new()
	_dock.name = "Book Kit"
	_dock.create_book_requested.connect(_create_book)
	_dock.import_epub_requested.connect(_import_epub)
	_dock.open_demo_requested.connect(_open_demo)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)


func _create_book() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if not root:
		push_warning("Book Kit: open a scene before creating a book.")
		return
	var book := (load(BOOK_SCENE) as PackedScene).instantiate() as BookInstance
	book.style_profile = load(DEFAULT_PRESET)
	_add_to_scene(root, book, "Book")


func _import_epub() -> void:
	if _file_dialog:
		_file_dialog.queue_free()
	_file_dialog = EditorFileDialog.new()
	_file_dialog.title = "Import EPUB as Book"
	_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	_file_dialog.add_filter("*.epub", "EPUB books")
	_file_dialog.file_selected.connect(_on_epub_selected)
	EditorInterface.get_base_control().add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.62)


func _on_epub_selected(path: String) -> void:
	var document := BookEpubParser.parse(path)
	if not document:
		push_warning("Book Kit: could not read EPUB: " + path)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(IMPORT_DIR))
	var destination := IMPORT_DIR.path_join(path.get_file().get_basename() + ".tres")
	ResourceSaver.save(document, destination)
	EditorInterface.get_resource_filesystem().scan()

	var root := EditorInterface.get_edited_scene_root()
	if not root:
		return
	var book := (load(BOOK_SCENE) as PackedScene).instantiate() as BookInstance
	book.style_profile = load(DEFAULT_PRESET)
	book.document = document
	_add_to_scene(root, book, path.get_file().get_basename())


func _add_to_scene(root: Node, node: Node, node_name: String) -> void:
	node.name = node_name
	var undo := EditorInterface.get_editor_undo_redo()
	undo.create_action("Add Book Kit Book")
	undo.add_do_method(root, "add_child", node)
	undo.add_do_method(node, "set_owner", root)
	undo.add_undo_method(root, "remove_child", node)
	undo.add_undo_method(node, "queue_free")
	undo.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(node)


func _open_demo() -> void:
	if FileAccess.file_exists(DEMO_SCENE):
		EditorInterface.open_scene_from_path(DEMO_SCENE)
