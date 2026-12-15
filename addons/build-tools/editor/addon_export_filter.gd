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
const MINIGAME_HOST_DIRS := ["wechat", "bytedance", "douyin", "tiktok"]

var _managed_addons: Dictionary = {}
var _extra_excluded_paths: Dictionary = {}
var _scanned := false


func _get_name() -> String:
	# Export hooks run in name order. Prefix with "0 " so this filter runs
	# before Godot's built-in "GDScript" export plugin compiles scripts.
	return HOOK_NAME


const DATA_TYPES := ["json", "cfg", "ini", "csv", "xml", "txt", "bin", "bytes", "mp4", "webm", "gdshader", "gdshaderinc", "tres", "res", "tscn", "scn"]
const LIB_TYPES := ["dll", "so", "dylib", "a", "aar", "jar"]
var _added := {}
var _sidecars := {}
var _scene_root_key := ""


static func should_include_main_scene(output: String, mode: int) -> bool:
	if mode not in [EditorExportPreset.EXPORT_SELECTED_SCENES, EditorExportPreset.EXPORT_SELECTED_RESOURCES]:
		return false
	# Linux executables can be extensionless. Standalone packs are never roots.
	return not output.is_empty() and output.get_extension().to_lower() not in ["pck", "zip"]


# Godot exposes the preset file list as read-only. Use the export dialog's
# normal checkbox signal when it is editing this exact preset.
static func _check_scene_in_dialog(preset: EditorExportPreset, scene: String) -> bool:
	if not Engine.is_editor_hint():
		return false
	var root := EditorInterface.get_base_control().get_tree().root
	for dialog in root.find_children("*", "ProjectExportDialog", true, false):
		for inspector in dialog.find_children("*", "EditorInspector", true, false):
			if inspector.get_edited_object() != preset:
				continue
			for tree in dialog.find_children("*", "Tree", true, false):
				if tree.check_propagated_to_item.get_connections().is_empty():
					continue
				var item: TreeItem = tree.get_root()
				while item != null:
					if item.get_metadata(0) == scene and item.get_cell_mode(0) == TreeItem.CELL_MODE_CHECK:
						item.set_checked(0, true)
						item.propagate_check(0, true)
						return preset.has_export_file(scene)
					item = item.get_next_in_tree()
	return false


# Command-line exports have no active inspector. Keep unrelated sections,
# comments and editor options intact instead of reserializing the whole file.
static func save_main_scene(file: String, name: String, scene: String) -> Error:
	var text := FileAccess.get_file_as_string(file)
	var config := ConfigFile.new()
	var err := config.parse(text)
	if err != OK:
		return err
	for section in config.get_sections():
		if not section.begins_with("preset.") or not section.trim_prefix("preset.").is_valid_int():
			continue
		if config.get_value(section, "name", "") != name:
			continue
		if config.get_value(section, "export_filter", "") not in ["scenes", "resources"]:
			return ERR_INVALID_DATA
		var files: PackedStringArray = config.get_value(section, "export_files", PackedStringArray())
		if files.has(scene):
			return OK
		files.append(scene)
		var lines := text.split("\n")
		var start := -1
		var existing := -1
		for i in lines.size():
			var line := lines[i].strip_edges()
			if line.begins_with("["):
				if start >= 0:
					break
				if line == "[" + section + "]":
					start = i
			elif start >= 0 and line.get_slice("=", 0).strip_edges() == "export_files":
				existing = i
				break
		if start == -1:
			return ERR_INVALID_DATA
		var value := "export_files=" + var_to_str(files) + ("\r" if text.contains("\r\n") else "")
		if existing >= 0:
			lines[existing] = value
		else:
			lines.insert(start + 1, value)
		var updated := "\n".join(lines)
		if config.parse(updated) != OK or config.get_value(section, "export_files") != files:
			return ERR_INVALID_DATA
		var temp := file + ".%d.tmp" % OS.get_process_id()
		var writer := FileAccess.open(temp, FileAccess.WRITE)
		if not writer:
			return FileAccess.get_open_error()
		var stored := writer.store_string(updated)
		writer.close()
		if not stored or FileAccess.get_file_as_string(temp) != updated:
			err = ERR_FILE_CANT_WRITE
		elif FileAccess.get_file_as_string(file) != text:
			err = ERR_BUSY
		else:
			err = DirAccess.rename_absolute(temp, file)
		if err != OK:
			DirAccess.remove_absolute(temp)
		return err
	return ERR_DOES_NOT_EXIST


func _include_main_scene(preset: EditorExportPreset, output: String) -> void:
	if not should_include_main_scene(output, preset.get_export_filter()):
		return
	var scene := str(preset.get_project_setting("application/run/main_scene"))
	if scene.begins_with("uid://"):
		var id := ResourceUID.text_to_id(scene)
		if not ResourceUID.has_id(id):
			return
		scene = ResourceUID.get_id_path(id)
	if not scene.begins_with("res://") or not FileAccess.file_exists(scene) or preset.has_export_file(scene):
		return
	if matches_filter(scene, preset.get_exclude_filter()):
		push_warning("build-tools: main scene explicitly excluded: " + scene)
		return
	if _check_scene_in_dialog(preset, scene):
		return
	var err := save_main_scene("res://export_presets.cfg", preset.get_preset_name(), scene)
	if err != OK:
		push_warning("build-tools: failed to save main scene for %s: %s" % [preset.get_preset_name(), error_string(err)])
	# The already loaded command-line preset is read-only. Its dependency pass walks
	# autoloads. Supply a temporary root only until the first file callback,
	# before project.binary is written. Never persist the temporary autoload.
	_scene_root_key = "autoload/BuildToolsExportRoot%d" % get_instance_id()
	while ProjectSettings.has_setting(_scene_root_key):
		_scene_root_key += "_"
	ProjectSettings.set_setting(_scene_root_key, scene)
	ProjectSettings.set_initial_value(_scene_root_key, scene)


func _clear_scene_root() -> void:
	if not _scene_root_key.is_empty():
		ProjectSettings.clear(_scene_root_key)
		_scene_root_key = ""


func _export_begin(features: PackedStringArray, debug: bool, output: String, _flags: int) -> void:
	_clear_scene_root()
	_refresh_managed_addons()
	_added.clear()
	_sidecars.clear()
	var preset := get_export_preset()
	if preset == null:
		return
	_include_main_scene(preset, output)
	var all_resources := preset.get_export_filter() == EditorExportPreset.EXPORT_ALL_RESOURCES
	var selected := preset.get_files_to_export()
	for prefix in _managed_addons:
		var files := collect_runtime_files(prefix, features)
		var owned := manifest_files(files)
		for path in files:
			if _extra_excluded_paths.has(path) or matches_filter(path, preset.get_exclude_filter()):
				continue
			var kind := destination(path, features, debug)
			match kind:
				"script", "pack":
					if selected.has(path) or matches_filter(path, preset.get_include_filter()):
						continue
					if all_resources and (kind == "script" or ResourceLoader.exists(path)):
						continue
					if kind == "script" and _is_autoload_script(path):
						continue
					if FileAccess.file_exists(path + ".import"):
						if not all_resources:
							_add_import(path, features)
						continue
					add_file(path, FileAccess.get_file_as_bytes(path), false)
					_added[path] = true
				"shared", "static":
					if owned.has(path) or output.get_extension().to_lower() == "pck":
						continue
					if kind == "static":
						add_ios_project_static_lib(path)
					else:
						var tags := library_tags(path, features)
						if features.has("android") and tags.is_empty():
							push_error("build-tools: ambiguous Android ABI for " + path)
							continue
						add_shared_object(path, tags, "")
				"external":
					if output.get_extension().to_lower() == "html":
						_sidecars[path] = output.get_base_dir().path_join(path.trim_prefix("res://"))


# Preserve the import remap instead of putting unconverted source images in PCK.
func _add_import(path: String, features: PackedStringArray) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path + ".import") != OK or not cfg.has_section("remap"):
		return
	var remap := ConfigFile.new()
	var copied := false
	for key in cfg.get_section_keys("remap"):
		var value: Variant = cfg.get_value("remap", key)
		if key == "path" or key.begins_with("path."):
			if key != "path" and not features.has(key.trim_prefix("path.")):
				continue
			var artifact := str(value).simplify_path()
			if not artifact.begins_with("res://.godot/imported/") or not FileAccess.file_exists(artifact):
				continue
			if not _added.has(artifact):
				add_file(artifact, FileAccess.get_file_as_bytes(artifact), false)
				_added[artifact] = true
			copied = true
		remap.set_value("remap", key, value)
	if copied:
		add_file(path + ".import", remap.encode_to_text().to_utf8_buffer(), false)
		_added[path] = true
	elif cfg.get_value("remap", "importer", "") == "keep":
		add_file(path, FileAccess.get_file_as_bytes(path), false)
		_added[path] = true
	else:
		push_warning("build-tools: no matching import for " + path)


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	_clear_scene_root()
	if not _scanned:
		_refresh_managed_addons()
	if _added.has(path) or should_skip_for_managed(path, features, _managed_addons, _extra_excluded_paths):
		skip()
		return
	for prefix in _managed_addons:
		if path.begins_with(prefix + "runtime/"):
			if path.get_extension().to_lower() in LIB_TYPES or destination(path, features, false) == "external":
				skip()
			return


func _export_end() -> void:
	_clear_scene_root()
	for source in _sidecars:
		var target: String = _sidecars[source]
		var err := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		if err == OK:
			err = DirAccess.copy_absolute(ProjectSettings.globalize_path(source), target)
		if err != OK:
			push_error("build-tools: cannot copy %s to %s: %s" % [source, target, error_string(err)])
	_sidecars.clear()
	_added.clear()
	_scanned = false
	_managed_addons.clear()
	_extra_excluded_paths.clear()


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
	var libraries := PackedStringArray()
	var features := PackedStringArray(["android"])
	var discovered := discover_managed_addons()
	for prefix in discovered.addons:
		var cfg := ConfigFile.new()
		if cfg.load(prefix + "plugin.cfg") != OK or cfg.get_value("plugin", "android_libraries", "auto") == "custom":
			continue
		for path in collect_runtime_files(prefix, features):
			if not discovered.extra_excludes.has(path) and destination(path, features, debug) == "gradle":
				libraries.append(path)
	return libraries


static func matches_filter(path: String, patterns: String) -> bool:
	for item in patterns.split(",", false):
		var pattern := item.strip_edges()
		if path.matchn(pattern) or path.trim_prefix("res://").matchn(pattern):
			return true
	return false


const ABI_NAMES := {"arm64-v8a": "arm64", "armeabi-v7a": "arm32", "x86": "x86_32", "x86_32": "x86_32", "x86_64": "x86_64", "arm64": "arm64", "arm32": "arm32", "riscv64": "riscv64"}


static func library_tags(path: String, features: PackedStringArray) -> PackedStringArray:
	var tokens := path.to_lower().replace("/", ".").split(".")
	var available := PackedStringArray()
	for abi in ABI_NAMES:
		var arch: String = ABI_NAMES[abi]
		if tokens.has(abi):
			return PackedStringArray([arch])
		if features.has(arch) and not available.has(arch):
			available.append(arch)
	return available if available.size() == 1 else PackedStringArray()


static func destination(path: String, features: PackedStringArray, debug: bool) -> String:
	var ext := path.get_extension().to_lower()
	if ext == "gd":
		return "script"
	if ext in ["js", "mjs", "wasm"] and (features.has("web") or features.has("minigame")):
		return "external"
	if ext in DATA_TYPES or ext in ["png", "jpg", "jpeg", "webp", "svg", "ogg", "wav", "mp3", "ttf", "otf", "woff", "woff2", "ogv"]:
		return "pack"
	if ext not in LIB_TYPES or features.has("web") or features.has("minigame"):
		return "engine"
	var tags := path.to_lower().replace("/", ".").split(".")
	if tags.has("release" if debug else "debug"):
		return "ignore"
	for abi in ABI_NAMES:
		if tags.has(abi) and not features.has(ABI_NAMES[abi]) and not features.has(abi):
			return "ignore"
	if ext in ["aar", "jar"] and features.has("android"):
		return "gradle"
	if ext == "a" and features.has("ios"):
		return "static"
	if ext == "dll" and features.has("windows"):
		return "shared"
	if ext == "so" and (features.has("android") or _has_native_os_feature(features, "linux")):
		return "shared"
	if ext == "dylib" and features.has("macos"):
		return "shared"
	return "ignore"


# Manifest-owned libraries must only be processed by Godot's GDExtension exporter.
static func manifest_files(files: PackedStringArray) -> Dictionary:
	var owned := {}
	for path in files:
		if path.get_extension() != "gdextension":
			continue
		var cfg := ConfigFile.new()
		if cfg.load(path) != OK:
			continue
		for section in ["libraries", "dependencies"]:
			if not cfg.has_section(section):
				continue
			for key in cfg.get_section_keys(section):
				var value: Variant = cfg.get_value(section, key)
				var entries: Array = value.keys() if value is Dictionary else [value]
				for entry in entries:
					var file := str(entry)
					if not file.is_absolute_path():
						file = path.get_base_dir().path_join(file)
					owned[file.simplify_path()] = true
	return owned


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
	var scripts := PackedStringArray()
	for path in collect_runtime_files(addon_prefix, features):
		if path.ends_with(".gd"):
			scripts.append(path)
	return scripts


static func collect_runtime_files(addon_prefix: String, features: PackedStringArray) -> PackedStringArray:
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
		if dir.is_link(entry) or (entry == "src" and "/runtime/native/" in full_path):
			continue
		if dir.current_is_dir():
			if FileAccess.file_exists(full_path.path_join(".gdignore")):
				continue
			_scan_runtime_dir(addon_prefix, full_path, features, out)
		else:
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
	if host_name in ["bytedance", "douyin", "tiktok"]:
		return features.has(host_name) or (host_name == "bytedance" and (features.has("douyin") or features.has("tiktok")))
	return features.has(host_name)
