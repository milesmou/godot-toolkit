@tool
extends EditorPlugin

const AddonExportFilter = preload("editor/addon_export_filter.gd")

var _addon_export_filter: EditorExportPlugin


func _enter_tree() -> void:
	_addon_export_filter = AddonExportFilter.new()
	add_export_plugin(_addon_export_filter)


func _exit_tree() -> void:
	if _addon_export_filter:
		remove_export_plugin(_addon_export_filter)
		_addon_export_filter = null
