extends Node

signal theme_changed
signal file_error

var top_bar = null
var ui_theme
var save_timer : Timer = Timer.new()
var current_theme : Theme = preload("res://Themes/ObsidianGlassTheme/ObsidianGlass.tres")
const SAVED_LAYOUT_PATH := "user://layout.tres"

@warning_ignore("integer_division")
@onready var theme_settings : Dictionary = {
	theme_id = 0,
	cursor_style = 0,
	studio_glass_v2_migrated = true,
	auto_load = false,
	path = "",
	save_on_exit = false,
	fps = 24,
	as_apng = false,
	screen_size = Vector2(1152, 648),
	screen_pos = Vector2i(DisplayServer.screen_get_size(0).x/2- get_window().size.x/2,DisplayServer.screen_get_size(0).y/2- get_window().size.y/2),
	screen_window = 0,
	mode = 0,
	borders = true,
	
	right = -120,
	left = 40,
	properties = 0,
	layers = -100,
	file_manager = 0,
	lipsync_file_path = path_helper(get_writable_base_dir(), "/DefaultTraining.tres"),
	microphone = null,
	enable_trimmer = true,
	save_raw_sprite = false, #save the original sprite even when trimmed
	always_on_top = false,
	menu_popup = true,
	software_mode = 0,
	ui_scaling = 1.0,
	session = 0,
	auto_activate_websocket = false,
	websocket_id = 9321,
	custom_cursor_editor = true,
	custom_cursor_preview = true,
	custom_cursor_path = "",
	floaty_panning = true,
	hide_mini_view = false,
	hide_sprite_view = true,
	hide_bottom_bar = true,
	use_threading = false,
	language = "auto",
	save_unused_files = false,
	backend_type = "default",
	audio_capturer = 2,
	osf_pos_stren = 10,
	osf_pos_stren_y = 10,
	osf_mouth_strength = -0.05,
	osf_eye = 0.5,
	osf_eye2 =  0.5,
	phys_tick_per_frame = 60,
	phys_steps = 10,
	phys_jitter = 0.5,
	dev_mode = false,
	use_glob_input = false,
	recent_projects = [],
	autosave_enabled = true,
	autosave_interval_sec = 120,
	autosave_max_keep = 10,
}
var save_location = ""
var autosave_location = ""
var websocket_api = ""
var session_lock_path = ""
var unclean_recovery_info: Dictionary = {}
var _autosave_dirty_since_last: bool = false

func _enter_tree() -> void:
	save_location = path_helper(get_writable_base_dir(), "/Preferences.pRDat")
	autosave_location = path_helper(get_writable_base_dir(), "/autosaves")
	websocket_api = path_helper(get_writable_base_dir(), "/WebsocketDocumentation.txt")
	session_lock_path = autosave_location.path_join("session.lock")

func save_before_closing():
	if theme_settings.save_on_exit:
		if FileAccess.file_exists(Global.save_path):
			await SaveAndLoad.save_model(Global.save_path, false)
		else:
			await run_rolling_autosave(true)
		window_size_changed()
	write_session_lock(false, "")
	save()
	get_tree().quit()

func save() -> void:
	var save_file := FileAccess.open(save_location, FileAccess.WRITE)
	if not save_file:
		push_error("Settings: failed to open file for writing: %s" % FileAccess.get_open_error())
		file_error.emit("SAVE_FAILED", FileAccess.get_open_error())
		return
	save_file.store_var(theme_settings.duplicate(true))
	save_file.close()

func note_project_modified() -> void:
	_autosave_dirty_since_last = true

func mark_saved_clean(_path: String) -> void:
	_autosave_dirty_since_last = false
	write_session_lock(true, "")

func is_autosave_path(path: String) -> bool:
	if path.is_empty():
		return false
	var norm_p := path.replace("\\", "/")
	var norm_dir := autosave_location.replace("\\", "/").rstrip("/")
	return norm_p.begins_with(norm_dir + "/") or norm_p == norm_dir

func add_recent_project(path: String) -> void:
	if path.is_empty() or path.begins_with("res://") or is_autosave_path(path):
		return
	if not FileAccess.file_exists(path):
		return
	var norm := path.replace("\\", "/")
	var recents: Array = []
	for item in theme_settings.get("recent_projects", []):
		var s := str(item).replace("\\", "/")
		if s != norm and not s.is_empty():
			recents.append(s)
	recents.insert(0, norm)
	if recents.size() > 10:
		recents.resize(10)
	theme_settings["recent_projects"] = recents
	save()

func get_recent_projects() -> Array:
	var valid: Array = []
	for item in theme_settings.get("recent_projects", []):
		var p := str(item)
		if FileAccess.file_exists(p):
			valid.append(p)
	if valid.size() != theme_settings.get("recent_projects", []).size():
		theme_settings["recent_projects"] = valid
		save()
	return valid

func clear_recent_projects() -> void:
	theme_settings["recent_projects"] = []
	save()

func write_session_lock(active: bool, last_autosave: String) -> void:
	if not DirAccess.dir_exists_absolute(autosave_location):
		DirAccess.make_dir_recursive_absolute(autosave_location)
	var data := {
		"active": active,
		"last_autosave": last_autosave,
		"save_path": Global.save_path,
		"timestamp": Time.get_datetime_string_from_system(false, true),
	}
	var f := FileAccess.open(session_lock_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))
		f.close()

func _check_previous_session_lock() -> void:
	unclean_recovery_info.clear()
	if not FileAccess.file_exists(session_lock_path):
		return
	var f := FileAccess.open(session_lock_path, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var j := JSON.new()
	if j.parse(txt) == OK and typeof(j.data) == TYPE_DICTIONARY:
		var d: Dictionary = j.data
		var last_auto := str(d.get("last_autosave", ""))
		if bool(d.get("active", false)) and not last_auto.is_empty() and FileAccess.file_exists(last_auto):
			unclean_recovery_info = d

func _sanitize_filename(raw: String) -> String:
	var cleaned := raw
	for ch in ["\\", "/", ":", "*", "?", "\"", "<", ">", "|", " "]:
		cleaned = cleaned.replace(ch, "_")
	return "Unsaved" if cleaned.is_empty() else cleaned

func run_rolling_autosave(force: bool = false) -> String:
	if not force:
		if not bool(theme_settings.get("autosave_enabled", true)):
			return ""
		if not Global.is_dirty or not _autosave_dirty_since_last:
			return ""
	if get_tree().get_nodes_in_group("Sprites").is_empty():
		return ""
	if not DirAccess.dir_exists_absolute(autosave_location):
		DirAccess.make_dir_recursive_absolute(autosave_location)
	var base := _sanitize_filename(Global.save_path.get_file().get_basename()) if not Global.save_path.is_empty() else "Unsaved"
	var dt := Time.get_datetime_dict_from_system()
	var stamp := "%04d-%02d-%02d_%02d-%02d-%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second]
	var snap_path := autosave_location.path_join("%s_%s.pngRemix" % [base, stamp])
	await SaveAndLoad.save_model(snap_path, true)
	if FileAccess.file_exists(snap_path):
		_autosave_dirty_since_last = false
		write_session_lock(true, snap_path)
		_prune_autosaves()
		return snap_path
	return ""

func _prune_autosaves() -> void:
	var items := get_autosave_list()
	var max_keep := int(theme_settings.get("autosave_max_keep", 10))
	for i in range(max_keep, items.size()):
		DirAccess.remove_absolute(items[i]["path"])

func get_autosave_list() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(autosave_location):
		return list
	var dir := DirAccess.open(autosave_location)
	if dir == null:
		return list
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".pngRemix"):
			var full_p := autosave_location.path_join(fname)
			var mtime := FileAccess.get_modified_time(full_p)
			var dt := Time.get_datetime_dict_from_unix_time(mtime)
			var time_str := "%04d-%02d-%02d %02d:%02d" % [dt.year, dt.month, dt.day, dt.hour, dt.minute]
			list.append({"path": full_p, "name": fname, "mtime": mtime, "time_str": time_str})
		fname = dir.get_next()
	dir.list_dir_end()
	list.sort_custom(func(a, b): return a["mtime"] > b["mtime"])
	return list

func auto_save():
	await run_rolling_autosave(false)

func setup_auto_save():
	var interval_sec := float(theme_settings.get("autosave_interval_sec", 120))
	if interval_sec < 60.0:
		interval_sec = 60.0
	save_timer.wait_time = interval_sec
	save_timer.one_shot = false
	if bool(theme_settings.get("autosave_enabled", true)):
		save_timer.start(interval_sec)
	else:
		save_timer.stop()

func _ready():
	if not DirAccess.dir_exists_absolute(autosave_location):
		DirAccess.make_dir_recursive_absolute(autosave_location)
	_check_previous_session_lock()
	write_session_lock(true, "")
	save_timer.timeout.connect(auto_save)
	save_timer.one_shot = false
	save_timer.wait_time = float(theme_settings.get("autosave_interval_sec", 120))
	add_child(save_timer)
	save_timer.start()
	await  get_tree().create_timer(0.1).timeout
	if get_tree().get_root().has_node("Main/%TopUI"):
		top_bar = get_tree().get_root().get_node("Main/%TopUI")
		
	if !FileAccess.file_exists(websocket_api):
		var save_data = FileAccess.open(websocket_api, FileAccess.WRITE)
		if save_data != null:
			save_data.store_string(WebsocketDoc.doc)
			save_data.close()

	if FileAccess.file_exists(save_location):
		var load_file = FileAccess.open(save_location, FileAccess.READ)
		var info = load_file.get_var()
		if info is Dictionary:
			theme_settings.merge(info, true)
			if not bool(info.get("studio_glass_v2_migrated", false)):
				theme_settings.theme_id = 0
				theme_settings["cursor_style"] = 0
				theme_settings["studio_glass_v2_migrated"] = true
				save()
			loaded_UI(theme_settings.theme_id)
			
			if theme_settings.screen_window == 0:
				get_window().mode = get_window().MODE_WINDOWED
			elif theme_settings.screen_window == 1:
				get_window().mode = get_window().MODE_MAXIMIZED
			elif theme_settings.screen_window == 2:
				get_window().mode = get_window().MODE_MINIMIZED
			
			if theme_settings.borders:
				get_window().borderless = false
			elif !theme_settings.borders:
				get_window().borderless = true
			get_window().always_on_top = theme_settings.always_on_top
			get_window().position = theme_settings.screen_pos
			
			update_tracking_backend()
		load_file.close()
		setup_auto_save()
		
	else:
		var create_file = FileAccess.open(save_location, FileAccess.WRITE)
		theme_settings.theme_id = 0
		if (create_file):
			create_file.store_var(theme_settings)
			create_file.close()
		else:
			push_error(FileAccess.get_open_error())
			file_error.emit("INITIAL_SAVE_ERROR", FileAccess.get_open_error())
		loaded_UI(theme_settings.theme_id)
		set_backed_default()
	
	get_window().size_changed.connect(window_size_changed)
	
	await get_tree().create_timer(0.05).timeout
	get_window().size = Settings.theme_settings.screen_size
	check_ui()
#	top_bar.check_data()
	if top_bar != null && is_instance_valid(top_bar):
		top_bar.sliders_revalue(Global.settings_dict)
	scale_window()
	lipsync_set_up()
	if theme_settings.microphone != null:
		
		if GlobalMicAudio.mic_input.get_device_names().has(theme_settings.microphone):
			var index_mic = GlobalMicAudio.mic_input.get_device_names().find(theme_settings.microphone)
			GlobalMicAudio.mic_input.set_microphone(index_mic)
			GlobalMicAudio.mic_input.start_audio()
		else:
			GlobalMicAudio.mic_input.set_microphone(0)
			GlobalMicAudio.mic_input.start_audio()

	change_cursor()
	Engine.physics_jitter_fix = theme_settings.phys_jitter
	Engine.physics_ticks_per_second = theme_settings.phys_tick_per_frame
	Engine.max_physics_steps_per_frame = theme_settings.phys_steps
	Global.dev_mode.emit(theme_settings.dev_mode)
	
	LanguageManager.language_changed.connect(_on_language_changed)
	LanguageManager.initialize(theme_settings.language)

func _on_language_changed(locale_code: String) -> void:
	theme_settings.language = locale_code
	save()

func update_tracking_backend():
	match theme_settings.backend_type:
		"windows":
			if OS.has_feature("windows"):
				GlobInput.backend = "windows"
			else:
				set_backed_default()
		"x11":
			if OS.has_feature("linux"):
				GlobInput.backend = "x11"
			else:
				set_backed_default()
		"macos":
			if OS.has_feature("macos"):
				GlobInput.backend = "macos"
			else:
				set_backed_default()
		"dummy":
			GlobInput.backend = "dummy"
		_:
			set_backed_default()

func set_backed_default():
	if OS.has_feature("windows"):
		GlobInput.backend = "windows"
	elif OS.has_feature("linux"):
		GlobInput.backend = "x11"
	elif OS.has_feature("macos"):
		GlobInput.backend = "macos"
	else:
		GlobInput.backend = "dummy"

func lipsync_set_up():
	var parent_path = Util.get_parent_path(save_location);
	if parent_path != save_location:
		theme_settings.lipsync_file_path = parent_path + "/DefaultTraining.tres"
	else:
		file_error.emit("INVALID_LIP_SYNC_PATH")
	if !FileAccess.file_exists(theme_settings.lipsync_file_path):
		LipSyncGlobals.file_data = preload("res://UI/Lipsync stuff/DefaultTraining.tres")
		LipSyncGlobals.save_file_as(theme_settings.lipsync_file_path)
		save()
	else:
		LipSyncGlobals.load_file(theme_settings.lipsync_file_path)

func scale_window():
	get_tree().get_root().get_window().content_scale_factor = theme_settings.ui_scaling

func window_size_changed():
	Settings.theme_settings.screen_size = get_window().size
	Settings.theme_settings.screen_pos = get_window().position
	if get_window().mode == get_window().MODE_MAXIMIZED:
		Settings.theme_settings.screen_window = 1
	elif get_window().mode == get_window().MODE_MINIMIZED:
		Settings.theme_settings.screen_window = 2
	else:
		Settings.theme_settings.screen_window = 0
		
	if Global.main != null && is_instance_valid(Global.main):
		if Global.main.has_node("%WindowSize"):
			Global.main.get_node("%WindowSize").text = tr("TR_WINDOW_SIZE") + " " + str(Settings.theme_settings.screen_size)
	save()

func check_ui():
	if top_bar != null && is_instance_valid(top_bar):
		if Settings.theme_settings.mode == 0:
			top_bar.get_node("%TopBarInput").choosing_mode(0)
		else:
			top_bar.get_node("%TopBarInput").choosing_mode(1)

func loaded_UI(id):
	_on_ui_theme_button_item_selected(id)

func _on_ui_theme_button_item_selected(index):
	match index:
		0:
			current_theme = preload("res://Themes/ObsidianGlassTheme/ObsidianGlass.tres")
		1:
			current_theme = preload("res://Themes/PureBlackGlassTheme/PureBlackGlass.tres")
		2:
			current_theme = preload("res://Themes/PureWhiteGlassTheme/PureWhiteGlass.tres")
		3:
			current_theme = preload("res://Themes/FrostAeroGlassTheme/FrostAeroGlass.tres")
		4:
			current_theme = preload("res://Themes/AmethystGlassTheme/AmethystGlass.tres")
		5:
			current_theme = preload("res://Themes/PurpleTheme/GUITheme.tres")
		6:
			current_theme = preload("res://Themes/BlueTheme/BlueTheme.tres")
		7:
			current_theme = preload("res://Themes/OrangeTheme/OrangeTheme.tres")
		8:
			current_theme = preload("res://Themes/WhiteTheme/WhiteTheme.tres")
		9:
			current_theme = preload("res://Themes/DarkTheme/DarkTheme.tres")
		10:
			current_theme = preload("res://Themes/GreenTheme/Green_theme.tres")
		11:
			current_theme = preload("res://Themes/FunkyTheme/Funkytheme.tres")
		12:
			current_theme = preload("res://Themes/FrutigerAeroTheme/FrutigerAero.tres")
		13:
			current_theme = null
		_:
			current_theme = preload("res://Themes/ObsidianGlassTheme/ObsidianGlass.tres")
	
	Settings.theme_settings.theme_id = index
	Global.theme_update.emit(current_theme)
	theme_changed.emit(index)
	save()

func _on_auto_load_check_toggled(toggled_on):
	Settings.theme_settings.auto_load = toggled_on
	save()

func _on_save_on_exit_check_toggled(toggled_on):
	Settings.theme_settings.save_on_exit = toggled_on
	save()

func toggle_borders():
	Settings.theme_settings.borders = !Settings.theme_settings.borders
	var s = Settings.theme_settings.screen_size
	if Settings.theme_settings.borders:
		get_window().borderless = false
		get_window().size = s
	else:
		get_window().borderless = true
		get_window().size = s
	save()

func _input(_event: InputEvent) -> void:
	if Input.is_action_just_pressed("toggle_borders"):
		toggle_borders()
	if Input.is_action_just_pressed("center_screen"):
		center_window()

@warning_ignore("integer_division")
func center_window():
	var i = DisplayServer.window_get_current_screen()
	var ds = DisplayServer.screen_get_size(i)
	get_window().position = DisplayServer.screen_get_position(i) + Vector2i(ds.x/2- get_window().size.x/2,ds.y/2- get_window().size.y/2)
	window_size_changed()

func set_always_on_top(toggle):
	Settings.theme_settings.always_on_top = toggle
	get_window().always_on_top = Settings.theme_settings.always_on_top
	save()

func get_custom_cursor() -> Image:
	var style := int(theme_settings.get("cursor_style", 0))
	var cursor: Image
	match style:
		0:
			cursor = (preload("res://Misc/TestAssets/CursorObsidianGlass.png") as Texture2D).get_image()
		1:
			cursor = (preload("res://Misc/TestAssets/CursorPureBlackGlass.png") as Texture2D).get_image()
		2:
			cursor = (preload("res://Misc/TestAssets/CursorPureWhiteGlass.png") as Texture2D).get_image()
		3:
			cursor = (preload("res://Misc/TestAssets/CursorFrostAero.png") as Texture2D).get_image()
		4:
			cursor = (preload("res://Misc/TestAssets/CursorAmethystGlass.png") as Texture2D).get_image()
		_:
			cursor = (preload("res://Misc/TestAssets/PicklesCursor.png") as Texture2D).get_image()
	if theme_settings.custom_cursor_path.is_empty(): return cursor
	if !FileAccess.file_exists(theme_settings.custom_cursor_path): return cursor
	var loaded := Image.load_from_file(theme_settings.custom_cursor_path)
	if loaded.get_height() > 256: return cursor
	if loaded.get_width() > 256: return cursor
	if !is_instance_valid(loaded): return cursor
	return loaded

func should_use_custom_cursor() -> bool:
	if Global.is_editor:
		return theme_settings.custom_cursor_editor
	else:
		return theme_settings.custom_cursor_preview

func change_cursor():
	if should_use_custom_cursor():
		Input.set_custom_mouse_cursor(get_custom_cursor())
	else:
		Input.set_custom_mouse_cursor(null)

func set_ui_pieces(val : int, id : int):
	if id == 5:
		theme_settings.hide_mini_view = val
	elif id == 6:
		theme_settings.hide_sprite_view = val
	elif id == 7:
		theme_settings.hide_bottom_bar = val
	save()

## Base folder for user-writable files. On macOS the executable sits inside the
## .app bundle, which is signed and may be read-only (App Translocation), so the
## user data folder is used instead.
func get_writable_base_dir() -> String:
	if OS.has_feature("macos"):
		return OS.get_user_data_dir()
	return OS.get_executable_path().get_base_dir()

func path_helper(path: String, dir: String = "") -> String:
	var target = ""
	var current = DirAccess.open(path)
	if current == null:
		target = OS.get_user_data_dir() + dir
		
	else:
		target = path + dir
	return target
