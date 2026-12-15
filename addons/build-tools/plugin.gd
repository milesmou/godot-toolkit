@tool
extends EditorPlugin

const AddonExportFilter = preload("editor/addon_export_filter.gd")

var _addon_export_filter: EditorExportPlugin


func _enter_tree() -> void:
	_addon_export_filter = AddonExportFilter.new()
	add_export_plugin(_addon_export_filter)
	Engine.set_meta("build_tools_minigame_files", Callable(self, "_minigame_files"))


func _exit_tree() -> void:
	Engine.remove_meta("build_tools_minigame_files")
	if _addon_export_filter:
		remove_export_plugin(_addon_export_filter)
		_addon_export_filter = null


# The host exporter owns its staging directory and commits it atomically.
func _minigame_files(host: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var features := PackedStringArray(["web", "minigame", host])
	var found := AddonExportFilter.discover_managed_addons()
	for prefix in found.addons:
		var cfg := ConfigFile.new()
		if cfg.load(prefix + "plugin.cfg") != OK:
			continue
		var entry := str(cfg.get_value("plugin", "minigame_entry", ""))
		for path in AddonExportFilter.collect_runtime_files(prefix, features):
			if found.extra_excludes.has(path) or AddonExportFilter.destination(path, features, false) != "external":
				continue
			var relative := path.trim_prefix(prefix)
			result.append({
				"source": path,
				"target": "js/libs/" + path.trim_prefix("res://addons/"),
				"import": relative == entry and path.get_extension() in ["js", "mjs"],
			})
	return result
