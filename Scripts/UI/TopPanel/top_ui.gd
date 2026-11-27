extends Control

signal settings_applied(settings_dict: Dictionary)

@onready var bg_color_picker: ColorPicker = %BGColorPicker
@onready var credit_label: Label = %CreditLabel
@onready var window_size_label: Label = %WindowSize
@onready var top_bar_input: Node = $TopBarInput
@onready var deselect_button: Button = %DeselectButton


func _ready() -> void:
	await get_tree().current_scene.ready
	apply_settings_to_ui(Global.settings_dict)

	Global.reinfo.connect(_on_info_held)
	Global.slider_values.connect(_on_slider_values)
	Global.deselect.connect(_on_info_deselected)

	credit_label.text = tr("TR_FULL_CREDITS") + "\n" + Global.version
	get_window().size_changed.connect(_on_window_size_changed)


func _on_info_held() -> void:
	pass


func _on_info_deselected() -> void:
	deselect_button.hide()


func _on_slider_values(settings_dict: Dictionary) -> void:
	apply_settings_to_ui(settings_dict)
	settings_applied.emit(settings_dict)


func apply_settings_to_ui(settings_dict: Dictionary) -> void:
	bg_color_picker.color = settings_dict.bg_color
	if top_bar_input != null and is_instance_valid(top_bar_input):
		(top_bar_input as Node).call("origin_alias")
	if Global.camera != null and is_instance_valid(Global.camera):
		Global.camera.zoom = settings_dict.zoom
		if Global.camera.get_parent() != null:
			Global.camera.get_parent().global_position = settings_dict.pan
	update_fps(settings_dict.max_fps)
	Settings.setup_auto_save()


func update_fps(value: int) -> void:
	if value == 241:
		Engine.max_fps = 0
	else:
		Engine.max_fps = value


func _on_window_size_changed() -> void:
	window_size_label.text = tr("TR_WINDOW_SIZE") + " " + str(get_window().size)


func _input(event: InputEvent) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		var is_spinbox_line := (focused is LineEdit) and (focused.get_parent() is SpinBox)
		if is_spinbox_line and Global.mode == 0 and (event.is_action_pressed("ui_undo", false, true) or event.is_action_pressed("ui_redo", false, true)):
			focused.release_focus()
		else:
			return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB and not event.ctrl_pressed and not event.alt_pressed:
			var ctrl: Control = Global.main.get_node_or_null("%Control") as Control
			if ctrl != null and Global.mode != 1:
				ctrl.visible = not ctrl.visible
				if top_bar_input != null and "hide_ui_button" in top_bar_input and top_bar_input.hide_ui_button != null:
					top_bar_input.hide_ui_button.button_pressed = ctrl.visible
				get_viewport().set_input_as_handled()
				return

	if Global.mode != 0:
		return
	if event.is_action_pressed("ui_undo", false, true):
		UndoRedoManager.undo()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_redo", false, true):
		UndoRedoManager.redo()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and not event.alt_pressed:
			if event.keycode == KEY_N:
				Global.main.new_file()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_O:
				Global.main.load_file()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_S:
				if event.shift_pressed:
					Global.main.save_as_file()
				else:
					if Global.save_path != "":
						SaveAndLoad.save_file(Global.save_path)
					else:
						Global.main.save_as_file()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_D and not Global.held_sprites.is_empty():
				var layers_panel = _find_layers_panel_scripts()
				if layers_panel != null:
					layers_panel._on_duplicate_button_pressed()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_G:
				var layers_panel = _find_layers_panel_scripts()
				if layers_panel != null:
					layers_panel._on_folder_button_pressed()
				get_viewport().set_input_as_handled()
		elif event.keycode == KEY_DELETE and not Global.held_sprites.is_empty():
			var layers_panel = _find_layers_panel_scripts()
			if layers_panel != null:
				layers_panel._on_delete_button_pressed()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and not Global.held_sprites.is_empty():
			Global.deselect.emit()
			get_viewport().set_input_as_handled()


func _find_layers_panel_scripts() -> Node:
	if Global.main == null:
		return null
	var ctrl: Node = Global.main.get_node_or_null("%Control")
	if ctrl == null:
		return null
	return ctrl.find_child("LayersPanelScripts", true, false)
