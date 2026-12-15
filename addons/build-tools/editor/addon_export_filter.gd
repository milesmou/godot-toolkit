@tool
extends EditorExportPlugin
## Standard-layout addon export filter and platform runtime auto-includer.
##
## Only manages addons under res://addons/<name>/ whose plugin.cfg explicitly
## declares `export_layout="standard"` under [plugin], so third-party addons
## that do not follow this layout are never touched.

const HOOK_NAME := "0 Build Tools Addon Export Filter"
const ADDONS_ROOT := "res://addons/"
const LAYOUT_KEY := "export_layout"
const LAYOUT_STANDARD := "standard"
const EDITOR_EXCLUDE_KEY := "editor_exclude"
const NATIVE_OS_DIRS := ["windows", "macos", "linux", "android", "ios"]
const MINIGAME_HOST_DIRS := ["wechat", "bytedance"]

var _managed_addons: Dictionary = {}
var _extra_excluded_paths: Dictionary = {}
var _scanned := false


func _get_name() -> String:
	# Export hooks run in name order. Prefix with "0 " so this filter runs
	# before Godot's built-in "GDScript" export plugin compiles scripts.
	return HOOK_NAME


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	_refresh_managed_addons()

	var preset := get_export_preset()
	if preset == null:
		return
	if preset.get_export_filter() == EditorExportPreset.EXPORT_ALL_RESOURCES:
		return

	var exported_files := preset.get_files_to_export()
	for addon_prefix in _managed_addons.keys():
		for script_path in collect_runtime_scripts(addon_prefix, features):
			if exported_files.has(script_path) or _is_autoload_script(script_path):
				continue
			if FileAccess.file_exists(script_path):
				add_file(script_path, FileAccess.get_file_as_bytes(script_path), false)


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	if not _scanned:
		_refresh_managed_addons()
	if should_skip_for_managed(path, features, _managed_addons, _extra_excluded_paths):
		skip()


func _export_end() -> void:
	_scanned = false
	_managed_addons.clear()
	_extra_excluded_paths.clear()


func _refresh_managed_addons() -> void:
	var discovered := discover_managed_addons(ADDONS_ROOT)
	_managed_addons = discovered["addons"]
	_extra_excluded_paths = discovered["extra_excludes"]
	_scanned = true


static func discover_managed_addons(addons_root: String = ADDONS_ROOT) -> Dictionary:
	var addons: Dictionary = {}
	var extra_excludes: Dictionary = {}
	var normalized_root := addons_root if addons_root.ends_with("/") else addons_root + "/"
	var dir := DirAccess.open(normalized_root)
	if dir == null:
		return {"addons": addons, "extra_excludes": extra_excludes}

	dir.list_dir_begin()
	while true:
		var entry := dir.get_next()
		if entry.is_empty():
			break
		if entry.begins_with(".") or not dir.current_is_dir():
			continue
		var addon_prefix := normalized_root + entry + "/"
		var cfg_path := addon_prefix + "plugin.cfg"
		if not FileAccess.file_exists(cfg_path):
			continue
		var cfg := ConfigFile.new()
		if cfg.load(cfg_path) != OK:
			continue
		if str(cfg.get_value("plugin", LAYOUT_KEY, "")).strip_edges().to_lower() != LAYOUT_STANDARD:
			continue
		addons[addon_prefix] = true
		for exclude_path in _parse_editor_exclude(cfg.get_value("plugin", EDITOR_EXCLUDE_KEY, "")):
			extra_excludes[exclude_path] = true
	dir.list_dir_end()
	return {"addons": addons, "extra_excludes": extra_excludes}


static func _parse_editor_exclude(raw: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	if raw is PackedStringArray or raw is Array:
		for item in raw:
			var cleaned := str(item).strip_edges()
			if not cleaned.is_empty():
				result.append(cleaned)
	elif raw is String:
		for part in (raw as String).split(",", false):
			var cleaned := part.strip_edges()
			if not cleaned.is_empty():
				result.append(cleaned)
	return result


static func should_skip_for_managed(
	path: String,
	features: PackedStringArray,
	managed_addons: Dictionary,
	extra_excludes: Dictionary = {},
) -> bool:
	if extra_excludes.has(path):
		return true
	for addon_prefix in managed_addons.keys():
		if path.begins_with(addon_prefix):
			return should_skip_addon_path(addon_prefix, path, features)
	return false


static func should_skip_addon_path(
	addon_prefix: String,
	path: String,
	features: PackedStringArray,
) -> bool:
	var normalized_prefix := addon_prefix if addon_prefix.ends_with("/") else addon_prefix + "/"
	if not path.begins_with(normalized_prefix):
		return false
	var runtime_prefix := normalized_prefix + "runtime/"
	if not path.begins_with(runtime_prefix):
		return true

	var rel := path.trim_prefix(runtime_prefix)
	var is_minigame := features.has("minigame")
	var is_web := features.has("web") and not is_minigame

	if rel.begins_with("native/"):
		if is_minigame or is_web:
			return true
		var native_rel := rel.trim_prefix("native/")
		for os_name in NATIVE_OS_DIRS:
			if native_rel.begins_with(os_name + "/"):
				return not _has_native_os_feature(features, os_name)
		return false

	if rel.begins_with("minigame/"):
		if not is_minigame:
			return true
		var host_rel := rel.trim_prefix("minigame/")
		for host_name in MINIGAME_HOST_DIRS:
			if host_rel.begins_with(host_name + "/"):
				return not _has_minigame_host_feature(features, host_name)
		return false

	if rel.begins_with("web/"):
		return not is_web

	return false


static func collect_runtime_scripts(
	addon_prefix: String,
	features: PackedStringArray,
) -> PackedStringArray:
	var result := PackedStringArray()
	var normalized_prefix := addon_prefix if addon_prefix.ends_with("/") else addon_prefix + "/"
	var runtime_dir := normalized_prefix + "runtime/"
	_scan_runtime_dir(normalized_prefix, runtime_dir, features, result)
	result.sort()
	return result


static func _scan_runtime_dir(
	addon_prefix: String,
	current_dir: String,
	features: PackedStringArray,
	out: PackedStringArray,
) -> void:
	var dir := DirAccess.open(current_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	while true:
		var entry := dir.get_next()
		if entry.is_empty():
			break
		if entry.begins_with("."):
			continue
		var full_path := current_dir.path_join(entry)
		if dir.current_is_dir():
			_scan_runtime_dir(addon_prefix, full_path, features, out)
		elif entry.ends_with(".gd"):
			if not should_skip_addon_path(addon_prefix, full_path, features):
				out.append(full_path)
	dir.list_dir_end()


static func _is_autoload_script(path: String) -> bool:
	for prop in ProjectSettings.get_property_list():
		var name := str(prop.get("name", ""))
		if not name.begins_with("autoload/"):
			continue
		var value := str(ProjectSettings.get_setting(name, "")).trim_prefix("*")
		if value == path:
			return true
	return false


static func _has_native_os_feature(features: PackedStringArray, os_name: String) -> bool:
	if features.has(os_name):
		return true
	if os_name == "linux" and features.has("linuxbsd"):
		return true
	return false


static func _has_minigame_host_feature(features: PackedStringArray, host_name: String) -> bool:
	if host_name == "wechat":
		return features.has("wechat")
	if host_name == "bytedance":
		return features.has("bytedance") or features.has("douyin") or features.has("tiktok")
	return features.has(host_name)
