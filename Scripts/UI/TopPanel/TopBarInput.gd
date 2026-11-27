extends Node

@onready var files_button: MenuButton = %FilesButton
@onready var mode_button: MenuButton = %ModeButton
@onready var bg_button: MenuButton = %BGButton
@onready var grid_button: MenuButton = %GridButton
@onready var about_button: MenuButton = %AboutButton
@onready var window_button: MenuButton = %WindowButton
@onready var demos_popup: PopupMenu = %Demos
@onready var background_popup: PopupPanel = %Background
@onready var bg_color_picker: ColorPicker = %BGColorPicker
@onready var preview_mode_check: CheckBox = %PreviewModeCheck
@onready var hide_ui_button: CheckBox = %HideUIButton
@onready var credit_popup: PopupPanel = %CreditPopUp
@onready var model_optimizer: Window = %ModelOptimizer

const FILE_IMPORT_ITEMS := [
	"TR_ADD_IMAGE",
	"TR_ADD_APPENDAGE",
	"TR_PSD_IMPORT",
]

const WindowMenuId := {
	TOGGLE_BORDERS = 0,
	SAVE_WINDOW_POSITIONS = 1,
	ALWAYS_ON_TOP = 2,
	CENTER_WINDOW = 3,
	RESET_WINDOW = 8,
	ADD_WINDOW = 4,
	MINI_VIEW = 5,
	SPRITE_VIEW = 6,
	BOTTOM_BAR = 7,
	EDIT_WINDOWS = 100,
}

var settings_scene := preload("res://UI/EditorUI/TopUI/Components/Settings_popup.tscn")
var tutorial_scene := preload("res://UI/EditorUI/TopUI/Components/tutorial_pop_up.tscn")

var file_import_submenu: PopupMenu = PopupMenu.new()
var recent_projects_submenu: PopupMenu = PopupMenu.new()
var autosave_history_submenu: PopupMenu = PopupMenu.new()
var view_menu_btn: MenuButton = null
var view_mode_submenu: PopupMenu = PopupMenu.new()
var view_theme_submenu: PopupMenu = PopupMenu.new()
var view_bg_submenu: PopupMenu = PopupMenu.new()
var view_grid_submenu: PopupMenu = PopupMenu.new()
var view_sim_submenu: PopupMenu = PopupMenu.new()
var view_panels_submenu: PopupMenu = PopupMenu.new()
var window_panels_submenu: PopupMenu = PopupMenu.new()
var grid_size_dialog: AcceptDialog = null
var grid_size_spinbox: SpinBox = null
var mcp_menu_btn: MenuButton = null
var _mcp_last_event_ms: int = 0
var _mcp_last_action_text: String = ""
var _mcp_status_timer: Timer = null
var sim_talk_btn: Button = null
var sim_blink_btn: Button = null
var sim_closed_btn: Button = null

@onready var file_submenu_item_demos: PopupMenu = %Demos


func _ready() -> void:
	get_viewport().transparent_bg = false
	RenderingServer.set_default_clear_color(Color.SLATE_GRAY)

	files_button.get_popup().id_pressed.connect(_on_files_id_pressed)
	mode_button.get_popup().id_pressed.connect(_on_mode_id_pressed)
	bg_button.get_popup().id_pressed.connect(_on_bg_id_pressed)
	grid_button.get_popup().id_pressed.connect(_on_grid_id_pressed)
	_setup_grid()
	about_button.get_popup().id_pressed.connect(_on_about_id_pressed)
	window_button.get_popup().id_pressed.connect(_on_window_id_pressed)

	Global.mode_changed.connect(_on_mode_changed)
	Global.theme_update.connect(_on_grid_theme_update)
	Global.deselect.connect(_deselect_everything)
	Global.dev_mode.connect(_check_dev_mode)

	for tr_name in FILE_IMPORT_ITEMS:
		file_import_submenu.add_item(tr_name)
	files_button.get_popup().set_item_submenu_node(4, file_import_submenu)
	file_import_submenu.id_pressed.connect(_on_file_import_id_pressed)

	file_submenu_item_demos.get_parent().remove_child(file_submenu_item_demos)
	files_button.get_popup().set_item_submenu_node(5, file_submenu_item_demos)
	file_submenu_item_demos.id_pressed.connect(_on_demos_id_pressed)

	files_button.get_popup().add_separator()
	files_button.get_popup().add_submenu_node_item("Recent Projects", recent_projects_submenu, 20)
	files_button.get_popup().add_submenu_node_item("Recover Autosave", autosave_history_submenu, 21)
	files_button.about_to_popup.connect(_refresh_files_submenus)
	recent_projects_submenu.id_pressed.connect(_on_recent_project_pressed)
	autosave_history_submenu.id_pressed.connect(_on_autosave_history_pressed)
	_refresh_files_submenus()

	_setup_studio_topbar_tools()

	_update_window_button()
	_check_auto_saves()
	await get_tree().physics_frame
	_on_mode_id_pressed(Settings.theme_settings.mode)


func _setup_studio_topbar_tools() -> void:
	var edit_btn: MenuButton = get_parent().get_node_or_null("%EditButton") as MenuButton
	var hbox: HBoxContainer = files_button.get_parent() as HBoxContainer
	if hbox == null:
		return

	# Clean up TopBar clutter: keep loose controls accessible via Edit / View submenus
	mode_button.hide()
	bg_button.hide()
	grid_button.hide()
	preview_mode_check.hide()
	hide_ui_button.hide()
	var desel_btn := get_parent().get_node_or_null("%DeselectButton") as Control
	if desel_btn != null:
		desel_btn.hide()

	# Shortcut labels in Files menu
	var fp := files_button.get_popup()
	fp.set_item_text(0, "New Project  (Ctrl+N)")
	fp.set_item_text(1, "Open Project...  (Ctrl+O)")
	fp.set_item_text(2, "Save Project  (Ctrl+S)")
	fp.set_item_text(3, "Save Project As...  (Ctrl+Shift+S)")

	# Organize Edit menu with live Undo/Redo (Ctrl+Z / Ctrl+Y) + selection actions
	if edit_btn != null:
		edit_btn.show()
		edit_btn.text = "Edit"
		edit_btn.about_to_popup.connect(_refresh_edit_menu)
		edit_btn.get_popup().id_pressed.connect(_on_edit_id_pressed)
		_refresh_edit_menu()

	# Organized View menu (Mode, UI Theme, Background Color, Grid & Snap, Simulate Preview, Show UI, Pause Movement)
	view_menu_btn = MenuButton.new()
	view_menu_btn.text = "View"
	view_menu_btn.focus_mode = Control.FOCUS_NONE
	view_menu_btn.add_theme_font_size_override("font_size", 14)
	hbox.add_child(view_menu_btn)
	if edit_btn != null:
		hbox.move_child(view_menu_btn, edit_btn.get_index() + 1)

	view_panels_submenu.hide_on_checkable_item_selection = false
	window_panels_submenu.hide_on_checkable_item_selection = false

	var vp := view_menu_btn.get_popup()
	vp.add_submenu_node_item("Workspace Panels", view_panels_submenu, 5)
	vp.add_separator()
	vp.add_submenu_node_item("Mode", view_mode_submenu, 0)
	vp.add_submenu_node_item("UI Theme", view_theme_submenu, 1)
	vp.add_submenu_node_item("Background Color", view_bg_submenu, 2)
	vp.add_submenu_node_item("Grid & Snap", view_grid_submenu, 3)
	vp.add_submenu_node_item("Simulate Preview", view_sim_submenu, 4)
	vp.add_separator()
	vp.add_check_item("Show Editor UI  (Tab)", 10)
	vp.add_check_item("Pause Movement", 11)
	view_menu_btn.about_to_popup.connect(_refresh_view_menu)
	vp.id_pressed.connect(_on_view_menu_pressed)
	view_panels_submenu.id_pressed.connect(_on_window_panels_id_pressed)
	view_mode_submenu.id_pressed.connect(_on_mode_id_pressed)
	view_theme_submenu.id_pressed.connect(func(id: int):
		Settings._on_ui_theme_button_item_selected(id)
		_refresh_view_menu()
	)
	view_bg_submenu.id_pressed.connect(_on_bg_id_pressed)
	view_grid_submenu.id_pressed.connect(_on_grid_id_pressed)
	view_sim_submenu.id_pressed.connect(_on_view_sim_pressed)
	_refresh_view_menu()

	# Panels & Layout submenu inside Window menu
	var wp := window_button.get_popup()
	wp.add_separator()
	wp.add_submenu_node_item("Panels & Layout", window_panels_submenu, 200)
	window_button.about_to_popup.connect(_refresh_window_panels_submenu)
	window_panels_submenu.id_pressed.connect(_on_window_panels_id_pressed)

	mcp_menu_btn = MenuButton.new()
	mcp_menu_btn.text = "MCP"
	mcp_menu_btn.icon = preload("res://UI/Assets/McpSparkleIcon.png")
	mcp_menu_btn.flat = true
	mcp_menu_btn.focus_mode = Control.FOCUS_NONE
	mcp_menu_btn.modulate = Color(0.55, 1.0, 0.75)
	mcp_menu_btn.tooltip_text = "Click to inspect MCP server status & port"
	var mp := mcp_menu_btn.get_popup()
	mp.add_item("MCP Server: Ready (Port %d)" % WebsocketHandler.port, 99)
	mp.set_item_disabled(0, true)
	mp.add_separator()
	mp.add_check_item("Pause MCP", 0)
	mp.add_item("Save Snapshot Now", 1)
	mp.add_item("Copy ws://localhost:9321", 2)
	mp.id_pressed.connect(_on_mcp_menu_pressed)
	mcp_menu_btn.about_to_popup.connect(_refresh_mcp_popup)
	Global.mcp_activity.connect(_on_mcp_activity_flash)
	_mcp_status_timer = Timer.new()
	_mcp_status_timer.wait_time = 0.4
	_mcp_status_timer.one_shot = false
	_mcp_status_timer.timeout.connect(_update_mcp_status_badge)
	add_child(_mcp_status_timer)
	_mcp_status_timer.start()
	_update_mcp_status_badge()
	hbox.add_child(mcp_menu_btn)

	var sim_sep := VSeparator.new()
	sim_sep.custom_minimum_size = Vector2(4, 18)
	hbox.add_child(sim_sep)

	sim_talk_btn = _make_sim_quick_btn("Talk", "talk", true, "Simulate Talk (Toggle Mouth Open / Auto)")
	sim_talk_btn.pressed.connect(func(): _on_view_sim_pressed(0))
	hbox.add_child(sim_talk_btn)

	sim_blink_btn = _make_sim_quick_btn("Blink", "blink", false, "Trigger Blink Once")
	sim_blink_btn.pressed.connect(func(): _on_view_sim_pressed(1))
	hbox.add_child(sim_blink_btn)

	sim_closed_btn = _make_sim_quick_btn("Eyes Closed", "closed", true, "Hold Eyes Closed (Toggle Closed / Auto)")
	sim_closed_btn.pressed.connect(func(): _on_view_sim_pressed(2))
	hbox.add_child(sim_closed_btn)
	_update_sim_quick_buttons()


func _make_sim_quick_btn(label_txt: String, icon_kind: String, is_toggle: bool, tip: String) -> Button:
	var b := Button.new()
	b.text = label_txt
	b.icon = _make_sim_icon(icon_kind)
	b.expand_icon = false
	b.toggle_mode = is_toggle
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.tooltip_text = tip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _sim_draw_seg(img: Image, a: Vector2, b: Vector2, radius: float) -> void:
	var ab := b - a
	var denom := ab.length_squared()
	for py in range(14):
		for px in range(14):
			var p := Vector2(float(px) + 0.5, float(py) + 0.5)
			var d: float
			if denom <= 0.00001:
				d = p.distance_to(a)
			else:
				var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
				d = p.distance_to(a + ab * t)
			var alpha := clampf(radius + 0.55 - d, 0.0, 1.0)
			if alpha > 0.0:
				var old := img.get_pixel(px, py)
				img.set_pixel(px, py, Color(1.0, 1.0, 1.0, maxf(old.a, alpha)))


func _make_sim_icon(kind: String) -> Texture2D:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	match kind:
		"talk":
			# Open oval mouth + sound wave arcs
			_sim_draw_seg(img, Vector2(2.0, 5.5), Vector2(6.5, 5.5), 0.9)
			_sim_draw_seg(img, Vector2(2.0, 5.5), Vector2(2.0, 8.5), 0.9)
			_sim_draw_seg(img, Vector2(6.5, 5.5), Vector2(6.5, 8.5), 0.9)
			_sim_draw_seg(img, Vector2(2.0, 8.5), Vector2(6.5, 8.5), 0.9)
			_sim_draw_seg(img, Vector2(9.2, 5.0), Vector2(9.8, 7.0), 0.75)
			_sim_draw_seg(img, Vector2(9.8, 7.0), Vector2(9.2, 9.0), 0.75)
			_sim_draw_seg(img, Vector2(11.6, 3.8), Vector2(12.4, 7.0), 0.75)
			_sim_draw_seg(img, Vector2(12.4, 7.0), Vector2(11.6, 10.2), 0.75)
		"blink":
			# Open eye almond + pupil
			_sim_draw_seg(img, Vector2(1.5, 7.0), Vector2(5.0, 4.0), 0.85)
			_sim_draw_seg(img, Vector2(5.0, 4.0), Vector2(9.0, 4.0), 0.85)
			_sim_draw_seg(img, Vector2(9.0, 4.0), Vector2(12.5, 7.0), 0.85)
			_sim_draw_seg(img, Vector2(1.5, 7.0), Vector2(5.0, 10.0), 0.85)
			_sim_draw_seg(img, Vector2(5.0, 10.0), Vector2(9.0, 10.0), 0.85)
			_sim_draw_seg(img, Vector2(9.0, 10.0), Vector2(12.5, 7.0), 0.85)
			_sim_draw_seg(img, Vector2(7.0, 7.0), Vector2(7.0, 7.0), 1.65)
		"closed":
			# Closed curved eyelid + 3 downward lashes
			_sim_draw_seg(img, Vector2(2.0, 5.8), Vector2(5.2, 8.2), 0.9)
			_sim_draw_seg(img, Vector2(5.2, 8.2), Vector2(8.8, 8.2), 0.9)
			_sim_draw_seg(img, Vector2(8.8, 8.2), Vector2(12.0, 5.8), 0.9)
			_sim_draw_seg(img, Vector2(4.2, 7.6), Vector2(3.4, 10.4), 0.75)
			_sim_draw_seg(img, Vector2(7.0, 8.2), Vector2(7.0, 11.2), 0.75)
			_sim_draw_seg(img, Vector2(9.8, 7.6), Vector2(10.6, 10.4), 0.75)
	return ImageTexture.create_from_image(img)


func _update_sim_quick_buttons() -> void:
	var talk_on := Global.simulated_mouth == "open"
	var closed_on := Global.simulated_blink == "closed"
	if sim_talk_btn != null:
		sim_talk_btn.set_pressed_no_signal(talk_on)
		sim_talk_btn.modulate = Color(0.40, 0.96, 1.0) if talk_on else Color(1.0, 1.0, 1.0, 0.92)
	if sim_blink_btn != null:
		sim_blink_btn.modulate = Color(0.40, 0.96, 1.0) if closed_on else Color(1.0, 1.0, 1.0, 0.92)
	if sim_closed_btn != null:
		sim_closed_btn.set_pressed_no_signal(closed_on)
		sim_closed_btn.modulate = Color(0.40, 0.96, 1.0) if closed_on else Color(1.0, 1.0, 1.0, 0.92)


func _apply_simulated_blink_all(closed: bool) -> void:
	for sprt in get_tree().get_nodes_in_group("Sprites"):
		if sprt != null and is_instance_valid(sprt) and sprt.has_node("%ReactionConfig"):
			sprt.get_node("%ReactionConfig").apply_simulated_blink(closed)


func _refresh_mcp_popup() -> void:
	if mcp_menu_btn == null:
		return
	var mp := mcp_menu_btn.get_popup()
	var header_idx := mp.get_item_index(99)
	if header_idx != -1:
		var last_suffix := ("  |  Last: " + _mcp_last_action_text) if not _mcp_last_action_text.is_empty() else ""
		if Global.mcp_paused:
			mp.set_item_text(header_idx, "MCP Server: Paused (Port %d)%s" % [WebsocketHandler.port, last_suffix])
		elif _is_mcp_currently_active():
			mp.set_item_text(header_idx, "MCP Server: Active (Port %d)%s" % [WebsocketHandler.port, last_suffix])
		else:
			mp.set_item_text(header_idx, "MCP Server: Ready (Port %d)%s" % [WebsocketHandler.port, last_suffix])
	var pause_idx := mp.get_item_index(0)
	if pause_idx != -1:
		mp.set_item_checked(pause_idx, Global.mcp_paused)


func _is_mcp_currently_active() -> bool:
	if Global.mcp_paused:
		return false
	if WebsocketHandler.peers.size() > 0:
		return true
	if _mcp_last_event_ms > 0 and (Time.get_ticks_msec() - _mcp_last_event_ms) < 4000:
		return true
	return false


func _update_mcp_status_badge() -> void:
	if mcp_menu_btn == null:
		return
	var recent_cmd := _mcp_last_event_ms > 0 and (Time.get_ticks_msec() - _mcp_last_event_ms) < 4000
	if Global.mcp_paused:
		mcp_menu_btn.text = "MCP Paused"
		mcp_menu_btn.modulate = Color(1.0, 0.72, 0.35)
	elif recent_cmd and not _mcp_last_action_text.is_empty():
		mcp_menu_btn.text = "MCP Active · " + _mcp_last_action_text
		mcp_menu_btn.modulate = Color(0.40, 0.96, 1.0)
	elif _is_mcp_currently_active():
		mcp_menu_btn.text = ("MCP Active · " + _mcp_last_action_text) if not _mcp_last_action_text.is_empty() else "MCP Active"
		mcp_menu_btn.modulate = Color(0.40, 0.96, 1.0)
	else:
		mcp_menu_btn.text = "MCP"
		mcp_menu_btn.modulate = Color(0.55, 1.0, 0.75)

	if _mcp_last_action_text.is_empty():
		mcp_menu_btn.tooltip_text = "Click to inspect MCP server status & port"
	else:
		mcp_menu_btn.tooltip_text = "Click to inspect MCP server status & port\nLast action: %s" % _mcp_last_action_text
	_update_sim_quick_buttons()


func _refresh_edit_menu() -> void:
	var edit_btn: MenuButton = get_parent().get_node_or_null("%EditButton") as MenuButton
	if edit_btn == null:
		return
	var ep := edit_btn.get_popup()
	ep.clear()
	var u_count := UndoRedoManager.undo_data.size()
	var r_count := UndoRedoManager.redo_data.size()
	var has_sel := not Global.held_sprites.is_empty()

	ep.add_item("Undo  (Ctrl+Z)  [%d/%d]" % [u_count, UndoRedoManager.MAX_HISTORY], 0)
	ep.set_item_disabled(0, u_count == 0)
	ep.add_item("Redo  (Ctrl+Y)  [%d/%d]" % [r_count, UndoRedoManager.MAX_HISTORY], 1)
	ep.set_item_disabled(1, r_count == 0)
	ep.add_separator()
	ep.add_item("Duplicate Selected  (Ctrl+D)", 2)
	ep.set_item_disabled(3, not has_sel)
	ep.add_item("Delete Selected  (Del)", 3)
	ep.set_item_disabled(4, not has_sel)
	ep.add_item("Deselect All  (Esc)", 4)
	ep.set_item_disabled(5, not has_sel)
	ep.add_separator()
	ep.add_item("Add Folder  (Ctrl+G)", 5)
	ep.add_item("Unlink Selected from Parent", 6)
	ep.set_item_disabled(8, not has_sel)


func _on_edit_id_pressed(id: int) -> void:
	var lps := _get_layers_panel_scripts()
	match id:
		0:
			UndoRedoManager.undo()
		1:
			UndoRedoManager.redo()
		2:
			if lps != null:
				lps._on_duplicate_button_pressed()
		3:
			if lps != null:
				lps._on_delete_button_pressed()
		4:
			Global.deselect.emit()
		5:
			if lps != null:
				lps._on_folder_button_pressed()
		6:
			if lps != null:
				lps._on_unlink_button_pressed()


func _get_layers_panel_scripts() -> Node:
	if Global.main == null:
		return null
	var ctrl: Node = Global.main.get_node_or_null("%Control")
	if ctrl == null:
		return null
	return ctrl.find_child("LayersPanelScripts", true, false)


func _get_dock_manager() -> Node:
	if Global.main == null:
		return null
	var ctrl: Node = Global.main.get_node_or_null("%Control")
	if ctrl == null:
		return null
	return ctrl.get_node_or_null("WorkspaceDockManager")


func _refresh_view_menu() -> void:
	if view_menu_btn == null:
		return
	var vp := view_menu_btn.get_popup()
	var idx_ui := vp.get_item_index(10)
	if idx_ui != -1 and Global.main != null:
		var ctrl: Control = Global.main.get_node_or_null("%Control") as Control
		vp.set_item_checked(idx_ui, ctrl != null and ctrl.visible)
	var idx_pause := vp.get_item_index(11)
	if idx_pause != -1:
		vp.set_item_checked(idx_pause, Global.static_view)

	view_mode_submenu.clear()
	view_mode_submenu.add_radio_check_item("Editor Mode", 0)
	view_mode_submenu.add_radio_check_item("Stream / Preview Mode", 1)
	if bool(Settings.theme_settings.get("dev_mode", false)):
		view_mode_submenu.add_radio_check_item("Meshes (WIP)", 2)
	for i in range(view_mode_submenu.item_count):
		view_mode_submenu.set_item_checked(i, view_mode_submenu.get_item_id(i) == Global.mode)

	view_theme_submenu.clear()
	var t_names := [
		"Obsidian Glass (Default)",
		"Pure Black Glass",
		"Pure White Glass",
		"Frost Aero Glass",
		"Amethyst Glass",
		"Purple (Classic)",
		"Blue (Classic)",
		"Orange (Classic)",
		"White (Classic)",
		"Dark (Classic)",
		"Green (Classic)",
		"Funky (Classic)",
		"Frutiger Aero",
		"None",
	]
	var cur_tid := int(Settings.theme_settings.get("theme_id", 0))
	for i in range(t_names.size()):
		view_theme_submenu.add_radio_check_item(t_names[i], i)
		view_theme_submenu.set_item_checked(i, i == cur_tid)

	view_bg_submenu.clear()
	var bg_labels := ["Red", "Blue", "Green", "Magenta", "Transparent", "Slate Gray", "Custom Color..."]
	for i in range(bg_labels.size()):
		view_bg_submenu.add_item(bg_labels[i], i)

	view_grid_submenu.clear()
	view_grid_submenu.add_check_item("Show Grid", 0)
	view_grid_submenu.set_item_checked(0, Global.grid_visible)
	view_grid_submenu.add_check_item("Snap Position", 1)
	view_grid_submenu.set_item_checked(1, Global.grid_snap)
	view_grid_submenu.add_item("Snap Size: %.1f px..." % Global.grid_size, 2)

	view_sim_submenu.clear()
	view_sim_submenu.add_check_item("Simulate Talk (Mouth Open)", 0)
	view_sim_submenu.set_item_checked(0, Global.simulated_mouth == "open")
	view_sim_submenu.add_item("Trigger Blink Once", 1)
	view_sim_submenu.add_check_item("Hold Eyes Closed", 2)
	view_sim_submenu.set_item_checked(2, Global.simulated_blink == "closed")
	_refresh_window_panels_submenu()
	_update_sim_quick_buttons()


func _on_view_menu_pressed(id: int) -> void:
	match id:
		10:
			var ctrl: Control = Global.main.get_node_or_null("%Control") as Control
			if ctrl != null:
				ctrl.visible = not ctrl.visible
				hide_ui_button.button_pressed = ctrl.visible
		11:
			Global.static_view = not Global.static_view
			preview_mode_check.button_pressed = Global.static_view
	_refresh_view_menu()


func _on_view_sim_pressed(id: int) -> void:
	match id:
		0:
			if Global.simulated_mouth == "open":
				Global.simulated_mouth = "auto"
				GlobalMicAudio.has_spoken = false
				Global.mouth = Global.Mouth.Closed
				Global.not_speaking.emit()
			else:
				Global.simulated_mouth = "open"
				GlobalMicAudio.has_spoken = true
				GlobalMicAudio.has_delayed = true
				Global.mouth = Global.Mouth.Open
				Global.speaking.emit()
		1:
			Global.simulated_blink = "closed"
			_apply_simulated_blink_all(true)
			await get_tree().create_timer(0.20).timeout
			if Global.simulated_blink == "closed":
				Global.simulated_blink = "auto"
				_apply_simulated_blink_all(false)
		2:
			if Global.simulated_blink == "closed":
				Global.simulated_blink = "auto"
				_apply_simulated_blink_all(false)
			else:
				Global.simulated_blink = "closed"
				_apply_simulated_blink_all(true)
	_update_sim_quick_buttons()
	_refresh_view_menu()


func _refresh_window_panels_submenu() -> void:
	var dm := _get_dock_manager()
	var items := [
		["preview", "Image & Normal Map", 0],
		["tools", "Sprite Tools", 1],
		["sprites", "Sprites", 2],
		["file_manager", "File Manager", 3],
		["inspector", "Inspector", 4],
		["states", "States", 5],
	]
	for sub: PopupMenu in [view_panels_submenu, window_panels_submenu]:
		sub.clear()
		for entry in items:
			var p_id: String = entry[0]
			var label: String = entry[1]
			var item_id: int = entry[2]
			sub.add_check_item(label, item_id)
			var vis := true
			if dm != null and dm.has_method("is_panel_visible"):
				vis = dm.is_panel_visible(p_id)
			var idx: int = sub.get_item_index(item_id)
			if idx != -1:
				sub.set_item_checked(idx, vis)
		sub.add_separator()
		sub.add_item("Show All Panels", 9)
		sub.add_item("Dock All Floating Panels", 10)
		sub.add_item("Reset Workspace Layout (Default)", 11)


func _on_window_panels_id_pressed(id: int) -> void:
	var dm := _get_dock_manager()
	if dm == null:
		return
	var id_map := {0: "preview", 1: "tools", 2: "sprites", 3: "file_manager", 4: "inspector", 5: "states"}
	if id_map.has(id):
		dm.toggle_panel_visible(id_map[id])
	elif id == 9:
		dm.show_all_panels()
	elif id == 10:
		dm.dock_all_panels()
	elif id == 11:
		dm.reset_layout()
	_refresh_window_panels_submenu()


func _on_mcp_menu_pressed(id: int) -> void:
	var mp := mcp_menu_btn.get_popup()
	match id:
		0:
			Global.mcp_paused = not Global.mcp_paused
			var idx := mp.get_item_index(0)
			if idx != -1:
				mp.set_item_checked(idx, Global.mcp_paused)
			_update_mcp_status_badge()
		1:
			Settings.run_rolling_autosave(true)
		2:
			DisplayServer.clipboard_set("ws://localhost:" + str(WebsocketHandler.port))
			Global.project_updates.emit("MCP URL copied!")


func _on_mcp_activity_flash(event_name: String) -> void:
	if event_name != "peer_change":
		_mcp_last_action_text = event_name
		_mcp_last_event_ms = Time.get_ticks_msec()
	elif WebsocketHandler.peers.size() > 0:
		_mcp_last_event_ms = Time.get_ticks_msec()
	_update_mcp_status_badge()


func _refresh_files_submenus() -> void:
	recent_projects_submenu.clear()
	var recents: Array = Settings.get_recent_projects()
	if recents.is_empty():
		recent_projects_submenu.add_item("(No recent projects)", 999)
		recent_projects_submenu.set_item_disabled(0, true)
	else:
		for i in range(recents.size()):
			var p: String = str(recents[i])
			var label := "%d. %s  (%s)" % [i + 1, p.get_file(), p.get_base_dir().get_file()]
			recent_projects_submenu.add_item(label, i)
			recent_projects_submenu.set_item_metadata(i, p)
		recent_projects_submenu.add_separator()
		recent_projects_submenu.add_item("Clear Recent Projects", 998)

	autosave_history_submenu.clear()
	var autos := Settings.get_autosave_list()
	if autos.is_empty():
		autosave_history_submenu.add_item("(No autosaves yet)", 999)
		autosave_history_submenu.set_item_disabled(0, true)
	else:
		for i in range(min(autos.size(), 10)):
			var entry: Dictionary = autos[i]
			var idx := autosave_history_submenu.item_count
			autosave_history_submenu.add_item("%s — %s" % [entry["time_str"], entry["name"]], i)
			autosave_history_submenu.set_item_metadata(idx, entry["path"])
	autosave_history_submenu.add_separator()
	autosave_history_submenu.add_item("Save Snapshot Now", 997)
	autosave_history_submenu.add_item("Open Autosaves Folder", 998)


func _on_recent_project_pressed(id: int) -> void:
	if id == 998:
		Settings.clear_recent_projects()
		return
	if id == 999:
		return
	var idx := recent_projects_submenu.get_item_index(id)
	if idx == -1:
		return
	var p := str(recent_projects_submenu.get_item_metadata(idx))
	if FileAccess.file_exists(p):
		SaveAndLoad.load_file(p, true)


func _on_autosave_history_pressed(id: int) -> void:
	if id == 997:
		Settings.run_rolling_autosave(true)
		return
	if id == 998:
		OS.shell_open(ProjectSettings.globalize_path(Settings.autosave_location))
		return
	if id == 999:
		return
	var idx := autosave_history_submenu.get_item_index(id)
	if idx == -1:
		return
	var p := str(autosave_history_submenu.get_item_metadata(idx))
	if FileAccess.file_exists(p):
		SaveAndLoad.load_file(p, false)


func _check_dev_mode(enabled: bool = false) -> void:
	var popup := mode_button.get_popup()
	popup.clear()
	popup.add_item("TR_EDITOR", 0)
	popup.add_item("TR_PREVIEW", 1)
	if enabled:
		popup.add_item("Meshes (WIP)", 2)


func _update_window_button() -> void:
	var menu: PopupMenu = window_button.get_popup()

	var idx_always: int = menu.get_item_index(WindowMenuId.ALWAYS_ON_TOP)
	if idx_always != -1:
		menu.set_item_checked(idx_always, Settings.theme_settings.always_on_top)

	var idx_mini: int = menu.get_item_index(WindowMenuId.MINI_VIEW)
	if idx_mini != -1:
		menu.set_item_checked(idx_mini, Settings.theme_settings.hide_mini_view)

	var idx_sprite: int = menu.get_item_index(WindowMenuId.SPRITE_VIEW)
	if idx_sprite != -1:
		menu.set_item_checked(idx_sprite, Settings.theme_settings.hide_sprite_view)

	var idx_bottom: int = menu.get_item_index(WindowMenuId.BOTTOM_BAR)
	if idx_bottom != -1:
		menu.set_item_checked(idx_bottom, Settings.theme_settings.hide_bottom_bar)

	var edit_idx: int = menu.get_item_index(WindowMenuId.EDIT_WINDOWS)
	if edit_idx >= 0:
		menu.remove_item(edit_idx)

	for window in WindowHandler.windows:
		if not window.borderless:
			continue
		menu.add_item("Edit Windows", WindowMenuId.EDIT_WINDOWS)
		break


func _check_auto_saves() -> void:
	if not DirAccess.dir_exists_absolute(Settings.autosave_location):
		DirAccess.make_dir_absolute(Settings.autosave_location)


func _toggle_window_piece(id: int) -> void:
	var menu: PopupMenu = window_button.get_popup()
	var idx: int = menu.get_item_index(id)
	if idx == -1:
		return
	menu.toggle_item_checked(idx)
	Settings.set_ui_pieces(menu.is_item_checked(idx), id)
	Global.update_ui_pieces.emit()


func _on_window_id_pressed(id: int) -> void:
	match id:
		WindowMenuId.TOGGLE_BORDERS:
			Settings.toggle_borders()
		WindowMenuId.SAVE_WINDOW_POSITIONS:
			Settings.window_size_changed()
		WindowMenuId.ALWAYS_ON_TOP:
			var menu: PopupMenu = window_button.get_popup()
			var idx: int = menu.get_item_index(id)
			if idx == -1:
				return
			menu.toggle_item_checked(idx)
			Settings.set_always_on_top(menu.is_item_checked(idx))
		WindowMenuId.CENTER_WINDOW:
			Settings.center_window()
		WindowMenuId.ADD_WINDOW:
			Global.add_window.emit()
		WindowMenuId.MINI_VIEW, WindowMenuId.SPRITE_VIEW, WindowMenuId.BOTTOM_BAR:
			_toggle_window_piece(id)
		WindowMenuId.RESET_WINDOW:
			get_window().size = Vector2i(1152, 648)
			Settings.center_window()
			Settings.window_size_changed()
		WindowMenuId.EDIT_WINDOWS:
			Global.edit_windows.emit()


func _on_files_id_pressed(id: int) -> void:
	var main: Node = Global.main
	match id:
		0:
			main.new_file()
		1:
			main.load_file()
		2:
			if Global.save_path != "":
				SaveAndLoad.save_file(Global.save_path)
			else:
				main.save_as_file()
		3:
			main.save_as_file()
		4:
			pass
		5:
			_add_lipsync_config()
		6:
			SaveAndLoad.import_trimmed = false
			if Global.save_path == null or Global.save_path == "":
				_check_auto_saves()
				var save_location: String = Settings.autosave_location + "ReloadedFileBackup" + "/" + str(randi())
				SaveAndLoad.save_file(save_location)
				await get_tree().physics_frame
				SaveAndLoad.load_file(save_location)
			else:
				SaveAndLoad.save_file(Global.save_path)
				await get_tree().physics_frame
				SaveAndLoad.load_file(Global.save_path)
		7:
			SaveAndLoad.export_images(get_tree().get_nodes_in_group("Sprites"))
		11:
			if Global.swtich_session_popup != null and is_instance_valid(Global.swtich_session_popup):
				Global.swtich_session_popup.popup()
		13:
			model_optimizer.show()


func _on_file_import_id_pressed(id: int) -> void:
	var main: Node = Global.main
	match id:
		0:
			main.load_sprites()
		1:
			main.load_append_sprites()
		2:
			main.import_psd()


func _on_demos_id_pressed(id: int) -> void:
	match id:
		0:
			SaveAndLoad.load_file("res://DemoModels/PickleModel.pngRemix")
		1:
			SaveAndLoad.load_file("res://DemoModels/PickleModelWithNormalMap.pngRemix")
		2:
			SaveAndLoad.load_file("res://DemoModels/PickleModelFollowMouse.pngRemix")
		3:
			SaveAndLoad.load_file("res://DemoModels/PicklesModelJoypad.pngRemix")
		4:
			SaveAndLoad.load_file("res://DemoModels/PickleModelAssets.pngRemix")


func _on_mode_changed(new_mode: int) -> void:
	if Global.grid_overlay != null and is_instance_valid(Global.grid_overlay):
		Global.grid_overlay.visible = Global.grid_visible and new_mode != 1

	match new_mode:
		0, 2:
			%TopBar.show()
			hide_ui_button.button_pressed = true
		1:
			hide_ui_button.button_pressed = false
			preview_mode_check.button_pressed = false
			_deselect_everything()


func _on_mode_id_pressed(id: int) -> void:
	Global.mode = id


func _on_bg_id_pressed(id: int) -> void:
	Global.settings_dict.is_transparent = false

	match id:
		0:
			Global.settings_dict.bg_color = Color.RED
		1:
			Global.settings_dict.bg_color = Color.BLUE
		2:
			Global.settings_dict.bg_color = Color.GREEN
		3:
			Global.settings_dict.bg_color = Color.MAGENTA
		4:
			Global.settings_dict.bg_color = Color.DIM_GRAY
			Global.settings_dict.is_transparent = true
		5:
			Global.settings_dict.bg_color = Color.SLATE_GRAY
		6:
			background_popup.popup()

	if not Global.is_editor:
		RenderingServer.set_default_clear_color(Global.settings_dict.bg_color)
		get_viewport().transparent_bg = Global.settings_dict.is_transparent


func _on_about_id_pressed(id: int) -> void:
	match id:
		1:
			credit_popup.popup()
		2:
			get_parent().add_child(tutorial_scene.instantiate())


func _setup_grid() -> void:
	var overlay_script: Script = preload("res://Scripts/UI/Others/grid.gd")
	var origin: Node2D = null
	if Global.main != null and is_instance_valid(Global.main):
		origin = Global.main.get_node_or_null("SubViewportContainer/SubViewport/Node2D/Origin") as Node2D

	if origin == null:
		call_deferred("_setup_grid")
		return

	if Global.grid_overlay == null or !is_instance_valid(Global.grid_overlay):
		var overlay: Node2D = Node2D.new()
		overlay.set_script(overlay_script)
		overlay.name = "GridOverlay"
		origin.add_child(overlay)
		Global.grid_overlay = overlay

	Global.grid_overlay.visible = Global.grid_visible and Global.mode != 1

	var popup: PopupMenu = grid_button.get_popup()
	popup.set_item_checked(0, Global.grid_visible)
	popup.set_item_checked(1, Global.grid_snap)
	popup.set_item_text(2, "Snap Size: %.1f px" % Global.grid_size)

func _on_grid_id_pressed(id: int) -> void:
	match id:
		0:
			Global.grid_visible = !Global.grid_visible
			if Global.grid_overlay != null and is_instance_valid(Global.grid_overlay):
				Global.grid_overlay.visible = Global.grid_visible
		1:
			Global.grid_snap = !Global.grid_snap
			if Global.grid_snap:
				for sprite in Global.held_sprites:
					var _snapped: Vector2 = Global.snap_position(sprite.position)
					sprite.position = _snapped
					sprite.sprite_data.position = _snapped
					sprite.save_state(Global.current_state)
			Global.update_pos_spins.emit()
		2:
			_show_grid_size_dialog()

	var popup: PopupMenu = grid_button.get_popup()
	popup.set_item_checked(0, Global.grid_visible)
	popup.set_item_checked(1, Global.grid_snap)
	popup.set_item_text(2, "Snap Size: %.1f px" % Global.grid_size)

func _on_grid_theme_update(new_theme: Theme = null) -> void:
	if grid_size_dialog != null and is_instance_valid(grid_size_dialog):
		grid_size_dialog.theme = new_theme if new_theme != null else Settings.current_theme

func _show_grid_size_dialog() -> void:
	if grid_size_dialog != null and is_instance_valid(grid_size_dialog):
		grid_size_dialog.theme = Settings.current_theme
		grid_size_dialog.popup_centered()
		grid_size_spinbox.grab_focus()
		grid_size_spinbox.get_line_edit().select_all()
		return

	grid_size_dialog = AcceptDialog.new()
	grid_size_dialog.theme = Settings.current_theme
	grid_size_dialog.title = "Grid Snap Size"
	grid_size_dialog.ok_button_text = "Apply"
	grid_size_dialog.min_size = Vector2i(320, 130)

	var container: VBoxContainer = VBoxContainer.new()
	container.add_theme_constant_override("separation", 8)
	grid_size_dialog.add_child(container)

	var label: Label = Label.new()
	label.text = "Snap distance (0.1 to 100 pixels):"
	container.add_child(label)

	grid_size_spinbox = SpinBox.new()
	grid_size_spinbox.min_value = 0.1
	grid_size_spinbox.max_value = 100.0
	grid_size_spinbox.step = 0.1
	grid_size_spinbox.value = Global.grid_size
	grid_size_spinbox.allow_greater = false
	grid_size_spinbox.allow_lesser = false
	grid_size_spinbox.tooltip_text = "Distance between snap points in pixels."
	container.add_child(grid_size_spinbox)

	grid_size_dialog.confirmed.connect(_apply_grid_size)
	get_tree().current_scene.add_child(grid_size_dialog)
	grid_size_dialog.popup_centered()
	grid_size_spinbox.grab_focus()
	grid_size_spinbox.get_line_edit().select_all()

func _apply_grid_size() -> void:
	if grid_size_spinbox == null:
		return
	Global.grid_size = clampf(grid_size_spinbox.value, 0.1, 100.0)

	if Global.grid_overlay != null and is_instance_valid(Global.grid_overlay):
		Global.grid_overlay.queue_redraw()

	if Global.grid_snap:
		for sprite in Global.held_sprites:
			var _snapped: Vector2 = Global.snap_position(sprite.position)
			sprite.position = _snapped
			sprite.sprite_data.position = _snapped
			sprite.save_state(Global.current_state)
		Global.update_pos_spins.emit()

	var popup: PopupMenu = grid_button.get_popup()
	popup.set_item_text(2, "Snap Size: %.1f px" % Global.grid_size)

func _notification(what: int) -> void:
	if not Global.is_editor:
		if what == MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN:
			%TopBar.show()
		elif what == MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT:
			%TopBar.hide()


func _on_inputs_button_pressed() -> void:
	Global.top_ui.add_child(settings_scene.instantiate())


func _on_color_picker_color_changed(color: Color) -> void:
	Global.settings_dict.bg_color = color
	if not Global.is_editor:
		RenderingServer.set_default_clear_color(color)


func update_bg_color(color: Color, transparency: bool) -> void:
	Global.settings_dict.bg_color = color
	Global.settings_dict.is_transparent = transparency
	bg_color_picker.color = color
	if not Global.is_editor:
		RenderingServer.set_default_clear_color(color)
		get_viewport().transparent_bg = transparency


func origin_alias() -> void:
	if Global.settings_dict.anti_alias:
		Global.sprite_container.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	else:
		Global.sprite_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS


func _on_hide_ui_button_toggled(toggled_on: bool) -> void:
	Global.main.get_node("%Control").visible = toggled_on


func _on_deselect_button_pressed() -> void:
	Global.deselect.emit()


func _deselect_everything() -> void:
	if Global.held_sprite != null and is_instance_valid(Global.held_sprite):
		if Global.held_sprite.has_node("%Origin"):
			Global.held_sprite.get_node("%Origin").hide()
	Global.held_sprite = null


func _on_preview_mode_check_toggled(toggled_on: bool) -> void:
	Global.static_view = toggled_on


func _on_background_focus_entered() -> void:
	Global.spinbox_held = true


func _on_background_focus_exited() -> void:
	Global.spinbox_held = false


func _add_lipsync_config() -> void:
	var lipsync := preload("res://UI/Lipsync stuff/lipsync_configuration_popup.tscn").instantiate()
	lipsync.name = "LipsyncConfigurationPopup"
	get_parent().add_child(lipsync)


func _on_window_button_about_to_popup() -> void:
	_update_window_button()
