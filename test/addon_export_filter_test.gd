extends SceneTree

const AddonExportFilter = preload("res://addons/build-tools/editor/addon_export_filter.gd")


func _init() -> void:
	var failed := false
	failed = not _test_hook_ordering() or failed
	failed = not _test_real_project_discovery() or failed
	failed = not _test_third_party_protection_and_filtering() or failed
	failed = not _test_collect_runtime_scripts() or failed
	failed = not _test_resource_routes() or failed
	failed = not _test_main_scene_exports() or failed
	failed = not _test_saved_scene_selection() or failed
	if failed:
		quit(1)
		return
	print("addon_export_filter_test.gd: ok")
	quit(0)


func _assert(cond: bool, msg: String) -> bool:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		return false
	return true


func _test_hook_ordering() -> bool:
	var hook_name: String = AddonExportFilter.HOOK_NAME
	return _assert(hook_name < "GDScript", "Hook name '%s' must sort before 'GDScript'" % hook_name)


func _test_real_project_discovery() -> bool:
	var discovered := AddonExportFilter.discover_managed_addons("res://addons/")
	var addons: Dictionary = discovered["addons"]
	var excludes: Dictionary = discovered["extra_excludes"]
	if not _assert(addons.has("res://addons/build-tools/"), "build-tools should be discovered"):
		return false
	if not _assert(addons.has("res://addons/texture-compression-manager/"), "texture-compression-manager should be discovered"):
		return false
	if not _assert(excludes.has("res://texture_compression.cfg"), "texture_compression.cfg should be in extra_excludes"):
		return false
	return true


func _test_third_party_protection_and_filtering() -> bool:
	var tmp := OS.get_temp_dir().path_join("godot_toolkit_filter_test_%d" % OS.get_process_id())
	var std_root := tmp + "/std_addon/"
	var third_party_root := tmp + "/third_party_addon/"

	_write_file(std_root + "plugin.cfg", "[plugin]\nname=\"Std\"\nscript=\"plugin.gd\"\nexport_layout=\"standard\"\neditor_exclude=\"res://std_editor.cfg\"\n")
	_write_file(std_root + "plugin.gd", "@tool\nextends EditorPlugin\n")
	_write_file(std_root + "editor/tool.gd", "@tool\nextends RefCounted\n")
	_write_file(std_root + "runtime/common.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/web/browser.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/native/shared.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/native/linux/lin.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/native/windows/win.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/minigame/shared.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/minigame/wechat/wx.gd", "extends RefCounted\n")
	_write_file(std_root + "runtime/minigame/bytedance/tt.gd", "extends RefCounted\n")

	# Third-party addon without export_layout="standard" (even if it has editor/ and runtime/!)
	_write_file(third_party_root + "plugin.cfg", "[plugin]\nname=\"ThirdParty\"\nscript=\"plugin.gd\"\n")
	_write_file(third_party_root + "plugin.gd", "@tool\nextends EditorPlugin\n")
	_write_file(third_party_root + "my_runtime.gd", "extends Node\n")
	_write_file(third_party_root + "editor/helper.gd", "extends RefCounted\n")
	_write_file(third_party_root + "runtime/native/something.gd", "extends RefCounted\n")

	var discovered := AddonExportFilter.discover_managed_addons(tmp)
	var addons: Dictionary = discovered["addons"]
	var excludes: Dictionary = discovered["extra_excludes"]

	var ok := true
	ok = _assert(addons.has(std_root), "std_addon must be managed") and ok
	ok = _assert(not addons.has(third_party_root), "third_party_addon must NOT be managed") and ok
	ok = _assert(excludes.has("res://std_editor.cfg"), "std_editor.cfg must be excluded") and ok

	var win := PackedStringArray(["windows", "pc"])
	var lin := PackedStringArray(["linuxbsd", "pc"])
	var wx := PackedStringArray(["web", "wasm32", "minigame", "wechat"])
	var dy := PackedStringArray(["web", "wasm32", "minigame", "douyin"])
	var web := PackedStringArray(["web", "wasm32"])

	# Third-party addon files must NEVER be skipped on any platform
	for features in [win, lin, wx, dy, web]:
		for tp_file in [
			third_party_root + "plugin.cfg",
			third_party_root + "plugin.gd",
			third_party_root + "my_runtime.gd",
			third_party_root + "editor/helper.gd",
			third_party_root + "runtime/native/something.gd",
		]:
			ok = _assert(not AddonExportFilter.should_skip_for_managed(tp_file, features, addons, excludes),
				"Third-party file must never be skipped: %s (%s)" % [tp_file, features]) and ok

	# Standard addon: plugin entry, editor/, and editor_exclude are always skipped
	for features in [win, wx, web]:
		ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "plugin.cfg", features, addons, excludes), "skip plugin.cfg") and ok
		ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "plugin.gd", features, addons, excludes), "skip plugin.gd") and ok
		ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "editor/tool.gd", features, addons, excludes), "skip editor/") and ok
		ok = _assert(AddonExportFilter.should_skip_for_managed("res://std_editor.cfg", features, addons, excludes), "skip editor_exclude") and ok
		ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/common.gd", features, addons, excludes), "keep common runtime") and ok

	# Native (linuxbsd -> linux)
	ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/native/shared.gd", lin, addons, excludes), "keep native shared on linuxbsd") and ok
	ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/native/linux/lin.gd", lin, addons, excludes), "keep linux on linuxbsd") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/native/windows/win.gd", lin, addons, excludes), "skip windows on linuxbsd") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/web/browser.gd", lin, addons, excludes), "skip web on linuxbsd") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/minigame/shared.gd", lin, addons, excludes), "skip minigame on linuxbsd") and ok

	# Regular browser Web
	ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/web/browser.gd", web, addons, excludes), "keep web on browser web") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/native/shared.gd", web, addons, excludes), "skip native on browser web") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/minigame/shared.gd", web, addons, excludes), "skip minigame on browser web") and ok

	# Minigame (wechat & douyin)
	ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/minigame/shared.gd", wx, addons, excludes), "keep minigame shared on wx") and ok
	ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/minigame/wechat/wx.gd", wx, addons, excludes), "keep wechat on wx") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/minigame/bytedance/tt.gd", wx, addons, excludes), "skip bytedance on wx") and ok
	ok = _assert(AddonExportFilter.should_skip_for_managed(std_root + "runtime/web/browser.gd", wx, addons, excludes), "skip web on wx") and ok
	ok = _assert(not AddonExportFilter.should_skip_for_managed(std_root + "runtime/minigame/bytedance/tt.gd", dy, addons, excludes), "keep bytedance on douyin") and ok

	_remove_dir_recursive(tmp)
	return ok


func _test_collect_runtime_scripts() -> bool:
	var tmp := OS.get_temp_dir().path_join("godot_toolkit_collect_test_%d" % OS.get_process_id())
	var addon := tmp + "/my_addon/"
	for rel in [
		"runtime/common.gd",
		"runtime/web/browser.gd",
		"runtime/native/shared.gd",
		"runtime/native/windows/win.gd",
		"runtime/minigame/shared.gd",
		"runtime/minigame/wechat/wx.gd",
		"runtime/minigame/bytedance/tt.gd",
	]:
		_write_file(addon + rel, "extends RefCounted\n")

	var ok := true
	var check := func(label: String, features: PackedStringArray, expected: Array) -> bool:
		var got := AddonExportFilter.collect_runtime_scripts(addon, features)
		var got_rels: Array[String] = []
		for p in got:
			got_rels.append(p.trim_prefix(addon))
		expected.sort()
		return _assert(got_rels == expected, "%s: expected %s got %s" % [label, expected, got_rels])

	ok = check.call("web", PackedStringArray(["web", "wasm32"]), ["runtime/common.gd", "runtime/web/browser.gd"]) and ok
	ok = check.call("wechat", PackedStringArray(["web", "wasm32", "minigame", "wechat"]), ["runtime/common.gd", "runtime/minigame/shared.gd", "runtime/minigame/wechat/wx.gd"]) and ok
	ok = check.call("windows", PackedStringArray(["windows", "pc"]), ["runtime/common.gd", "runtime/native/shared.gd", "runtime/native/windows/win.gd"]) and ok

	_remove_dir_recursive(tmp)
	return ok


func _write_file(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(content)
		f.close()


func _remove_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	while true:
		var entry := dir.get_next()
		if entry.is_empty():
			break
		if entry == "." or entry == "..":
			continue
		var full := path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir_recursive(full)
		else:
			DirAccess.remove_absolute(full)
	dir.list_dir_end()
	DirAccess.remove_absolute(path)


func _test_resource_routes() -> bool:
	var root := OS.get_temp_dir().path_join("route_test_%d" % OS.get_process_id()) + "/"
	var addon := root + "demo/"
	var base := addon + "runtime/"
	var win := PackedStringArray(["windows", "x86_64"])
	var android := PackedStringArray(["android", "arm64"])
	var wx := PackedStringArray(["web", "minigame", "wechat"])
	var ok := true
	for rel in ["data.json", "native/windows/codec.dll", "native/android/api.aar",
			"native/windows/src/build.json", "native/linux/lib.so", "minigame/wechat/wx.js",
			"minigame/douyin/tt.js", "hidden/.gdignore", "hidden/skip.json"]:
		_write_file(base + rel, "test")
	var manifest := base + "native/windows/codec.gdextension"
	_write_file(manifest, "[libraries]\nwindows.x86_64=\"codec.dll\"\n[dependencies]\nwindows={\"aux.dll\": \"\"}\n")
	var files := AddonExportFilter.collect_runtime_files(addon, win)
	var owned := AddonExportFilter.manifest_files(files)
	ok = _assert(files.size() == 3 and files.has(base + "data.json"), "native data and source exclusion") and ok
	ok = _assert(owned.has(base + "native/windows/codec.dll") and owned.has(base + "native/windows/aux.dll"), "manifest owns libraries and dependencies") and ok
	files = AddonExportFilter.collect_runtime_files(addon, wx)
	ok = _assert(files.size() == 2 and files.has(base + "minigame/wechat/wx.js"), "host filtering") and ok
	for row in [
		["shader.gdshader", win, "pack"], ["foo.dll", win, "shared"],
		["foo.debug.dll", win, "ignore"], ["foo.dll", android, "ignore"],
		["lib.arm64-v8a.so", android, "shared"], ["lib.x86_64.so", android, "ignore"],
		["plugin.aar", android, "gradle"], ["bridge.js", wx, "external"],
		["lib.so", PackedStringArray(["linuxbsd"]), "shared"],
		["lib.a", PackedStringArray(["ios"]), "static"],
		["lib.dylib", PackedStringArray(["macos"]), "shared"],
	]:
		ok = _assert(AddonExportFilter.destination(row[0], row[1], false) == row[2], "route " + row[0]) and ok
	ok = _assert(AddonExportFilter.library_tags("arm64-v8a/libtest.so", android) == PackedStringArray(["arm64"]), "Android ABI") and ok
	_remove_dir_recursive(root)
	return ok


func _test_main_scene_exports() -> bool:
	var ok := true
	for mode in [EditorExportPreset.EXPORT_SELECTED_SCENES, EditorExportPreset.EXPORT_SELECTED_RESOURCES]:
		for path in ["game.exe", "game.apk", "game", "game.html", "game.app"]:
			ok = _assert(AddonExportFilter.should_include_main_scene(path, mode), "application " + path) and ok
		for path in ["", "base.pck", "group.PCK", "assets.zip", "game.exe/patch.pck"]:
			ok = _assert(not AddonExportFilter.should_include_main_scene(path, mode), "pack " + path) and ok
	for mode in [EditorExportPreset.EXPORT_ALL_RESOURCES, EditorExportPreset.EXPORT_CUSTOMIZED]:
		ok = _assert(not AddonExportFilter.should_include_main_scene("game.exe", mode), "respect mode %s" % mode) and ok
	return ok


func _test_saved_scene_selection() -> bool:
	var tmp := OS.get_temp_dir().path_join("build-tools-presets-%d" % OS.get_process_id())
	var path := tmp.path_join("export_presets.cfg")
	var original := '[preset.0]\nname="App"\nexport_filter="resources"\nexport_files=PackedStringArray("res://old.tscn")\n'
	var other := '[preset.1]\nname="Pack"\nexport_filter="scenes"\n; keep this comment\n'
	_write_file(path, original + other)
	var scene := "res://demo/main.tscn"
	var ok := true
	for i in 2:
		ok = _assert(AddonExportFilter.save_main_scene(path, "App", scene) == OK, "save app preset") and ok
		var saved := FileAccess.get_file_as_string(path)
		ok = _assert(saved.ends_with(other), "other preset unchanged") and ok
		var cfg := ConfigFile.new()
		ok = _assert(cfg.parse(saved) == OK and cfg.get_value("preset.0", "export_files") == PackedStringArray(["res://old.tscn", scene]), "append scene exactly once") and ok
	ok = _assert(AddonExportFilter.save_main_scene(path, "Pack", scene) == OK, "create missing export_files") and ok
	var config := ConfigFile.new()
	ok = _assert(config.load(path) == OK and config.get_value("preset.1", "export_files") == PackedStringArray([scene]), "new selection saved") and ok
	_remove_dir_recursive(tmp)
	return ok
