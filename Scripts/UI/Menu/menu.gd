extends Control

var _quit_dialog_open: bool = false
var _quit_after_save_as: bool = false

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	Global.swtich_session_popup = %MenuScreenPopup
	await get_tree().create_timer(0.1).timeout
	#init_switch_session()
	await auto_load_model()
	if not Settings.unclean_recovery_info.is_empty():
		_show_crash_recovery_dialog(Settings.unclean_recovery_info)
	GlobInput.start_hook()
	Settings.update_tracking_backend()

func init_switch_session():
	if Settings.theme_settings.session == 1:
		Global.new_file.emit()
		for i in %Scene.get_children():
			i.queue_free()
		%Scene.add_child(%MenuScreenPopup.streamer_mode.instantiate())

func auto_load_model():
	var cmd_args: PackedStringArray = OS.get_cmdline_args()
	cmd_args.append_array(OS.get_cmdline_user_args())
	for raw_arg in cmd_args:
		var clean_arg := str(raw_arg).strip_edges().trim_prefix("\"").trim_suffix("\"")
		if clean_arg.get_extension().to_lower() == "pngremix" and FileAccess.file_exists(clean_arg):
			await get_tree().create_timer(0.1).timeout
			SaveAndLoad.load_file(clean_arg, true)
			return
	if Settings.theme_settings.auto_load:
		if FileAccess.file_exists(Settings.theme_settings.path):
			await get_tree().create_timer(0.1).timeout
			SaveAndLoad.load_file(Settings.theme_settings.path)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_handle_close_request()

func _perform_clean_quit() -> void:
	Settings.write_session_lock(false, "")
	Settings.window_size_changed()
	GlobInput.stop_hook()
	get_tree().quit()

func _handle_close_request() -> void:
	if _quit_dialog_open:
		return
	var has_sprites := not get_tree().get_nodes_in_group("Sprites").is_empty()
	if not has_sprites or not Global.is_dirty:
		_perform_clean_quit()
		return

	_quit_dialog_open = true
	var dlg := ConfirmationDialog.new()
	dlg.theme = Settings.current_theme
	dlg.title = "Unsaved Changes"
	dlg.dialog_text = "You have unsaved changes. What would you like to do before exiting?"
	dlg.ok_button_text = "Save & Quit"
	dlg.cancel_button_text = "Cancel"
	dlg.add_button("Don't Save", false, "discard")

	dlg.confirmed.connect(func():
		_quit_dialog_open = false
		dlg.queue_free()
		if not Global.save_path.is_empty() and not Global.save_path.begins_with("res://") and not Settings.is_autosave_path(Global.save_path):
			await SaveAndLoad.save_model(Global.save_path, false)
			_perform_clean_quit()
		else:
			_quit_after_save_as = true
			if not SaveAndLoad.save_completed.is_connected(_on_save_as_quit_completed):
				SaveAndLoad.save_completed.connect(_on_save_as_quit_completed, CONNECT_ONE_SHOT)
			if Global.file_dialog != null and not Global.file_dialog.canceled.is_connected(_on_save_as_quit_canceled):
				Global.file_dialog.canceled.connect(_on_save_as_quit_canceled, CONNECT_ONE_SHOT)
			Global.main.save_as_file()
	)
	dlg.custom_action.connect(func(action: StringName):
		if action == &"discard":
			_quit_dialog_open = false
			dlg.queue_free()
			await Settings.run_rolling_autosave(true)
			_perform_clean_quit()
	)
	dlg.canceled.connect(func():
		_quit_dialog_open = false
		dlg.queue_free()
	)
	get_tree().root.add_child(dlg)
	dlg.popup_centered()

func _on_save_as_quit_completed(_path: String, ok: bool) -> void:
	if _quit_after_save_as:
		_quit_after_save_as = false
		if ok:
			_perform_clean_quit()

func _on_save_as_quit_canceled() -> void:
	_quit_after_save_as = false

func _show_crash_recovery_dialog(info: Dictionary) -> void:
	var last_auto := str(info.get("last_autosave", ""))
	if last_auto.is_empty() or not FileAccess.file_exists(last_auto):
		return
	var dlg := ConfirmationDialog.new()
	dlg.theme = Settings.current_theme
	dlg.title = "Session Recovery"
	var ts := str(info.get("timestamp", ""))
	dlg.dialog_text = "PNGTuber-Remix closed unexpectedly.\nA recent autosave was found (%s):\n%s\n\nWould you like to recover it?" % [ts, last_auto.get_file()]
	dlg.ok_button_text = "Recover Autosave"
	dlg.cancel_button_text = "Ignore"
	dlg.confirmed.connect(func():
		dlg.queue_free()
		SaveAndLoad.load_file(last_auto, false)
	)
	dlg.canceled.connect(func():
		dlg.queue_free()
	)
	get_tree().root.add_child(dlg)
	dlg.popup_centered()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("save"):
		if Global.save_path:
			SaveAndLoad.save_file(Global.save_path)
		else:
			Global.main.save_as_file()
	if event.is_action_pressed("desel"):
		Global.deselect.emit()
