@tool
extends EditorPlugin

const CompressionDialog = preload("editor/compression_dialog.gd")
const MENU_ITEM := "纹理压缩管理"

var _dialog: CompressionDialog
var _export_filter: EditorExportPlugin


class EditorOnlyExport extends EditorExportPlugin:
	const ADDON_PATH := "res://addons/texture_compression_manager/"

	func _get_name() -> String:
		# Run before Godot's GDScript exporter writes compiled scripts.
		return "0 Texture Compression Manager Editor Filter"

	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		if path.begins_with(ADDON_PATH + "editor/") or path in [
			ADDON_PATH + "plugin.gd", ADDON_PATH + "plugin.cfg", "res://texture_compression.cfg",
		]:
			skip()


func _enter_tree() -> void:
	_export_filter = EditorOnlyExport.new()
	add_export_plugin(_export_filter)
	add_tool_menu_item(MENU_ITEM, _open_manager)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_ITEM)
	remove_export_plugin(_export_filter)
	if is_instance_valid(_dialog):
		_dialog.queue_free()


func _open_manager() -> void:
	if not is_instance_valid(_dialog):
		_dialog = CompressionDialog.new()
		EditorInterface.get_base_control().add_child(_dialog)
	_dialog.open()
