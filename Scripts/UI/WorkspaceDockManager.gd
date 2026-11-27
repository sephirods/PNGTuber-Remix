extends Node
class_name WorkspaceDockManager

const PANEL_IDS := ["preview", "tools", "sprites", "file_manager", "inspector", "states"]
const PANEL_TITLES := {
	"preview": "Image & Normal Map",
	"tools": "Sprite Tools",
	"sprites": "Sprites",
	"file_manager": "File Manager",
	"inspector": "Inspector",
	"states": "States",
}

var control_root: Control = null
var left_side: Control = null
var left_panel: Control = null
var left_dock_host: VBoxContainer = null
var right_side: Control = null
var right_panel: Control = null
var right_dock_host: VBoxContainer = null
var mesh_panel: Control = null
var secondary_split: HSplitContainer = null
var main_split: HSplitContainer = null
var floating_layer: Control = null

var panels: Dictionary = {}  # id -> DockableWorkspacePanel
var layout_state: Dictionary = {}
var _drag_active_panel: Control = null
var _drag_start_mouse: Vector2 = Vector2.ZERO
var _drag_panel_offset: Vector2 = Vector2.ZERO
var _drag_was_docked: bool = false
var _context_menu: PopupMenu = null
var _context_panel_id: String = ""
var _saved_owners: Array = []


class DockableWorkspacePanel extends PanelContainer:
	static var _hdr_icons: Dictionary = {}
	var panel_id: String = ""
	var manager: WorkspaceDockManager = null
	var header_panel: PanelContainer = null
	var title_label: Label = null
	var body_holder: MarginContainer = null
	var collapse_btn: Button = null
	var swap_btn: Button = null
	var float_btn: Button = null
	var up_btn: Button = null
	var down_btn: Button = null

	var _is_floating: bool = false
	var _is_collapsed: bool = false
	var _dock_side: String = "left"
	var _dock_resize_side: String = ""
	var _resizing_dir: Vector2i = Vector2i.ZERO
	var _resize_start_mouse: Vector2 = Vector2.ZERO
	var _resize_start_rect: Rect2 = Rect2()
	var _dragging_header: bool = false
	var _drag_press_mouse: Vector2 = Vector2.ZERO
	var _grab_offset: Vector2 = Vector2.ZERO

	var border_overlay: Control = null
	var left_grip: Control = null
	var right_grip: Control = null
	var bottom_grip: Control = null

	const RESIZE_MARGIN: float = 7.0

	func _ready() -> void:
		set_process(false)

	func setup(p_id: String, p_title: String, p_manager: WorkspaceDockManager) -> void:
		panel_id = p_id
		manager = p_manager
		name = "WorkspacePanel_" + p_id
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_PASS

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 2)
		add_child(vbox)

		header_panel = PanelContainer.new()
		header_panel.custom_minimum_size = Vector2(0, 26)
		header_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_panel.z_index = 2
		header_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		header_panel.mouse_default_cursor_shape = Control.CURSOR_MOVE
		header_panel.tooltip_text = "Drag to move/undock • Right-click for panel options"
		header_panel.gui_input.connect(_on_header_gui_input)
		vbox.add_child(header_panel)

		var hbox := HBoxContainer.new()
		hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_theme_constant_override("separation", 2)
		header_panel.add_child(hbox)

		title_label = Label.new()
		title_label.text = "⠿ " + p_title
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.clip_text = true
		title_label.add_theme_font_size_override("font_size", 12)
		title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(title_label)

		up_btn = _make_hdr_btn("▲", "Move panel up")
		up_btn.pressed.connect(func(): manager.nudge_panel(panel_id, -1))
		hbox.add_child(up_btn)

		down_btn = _make_hdr_btn("▼", "Move panel down")
		down_btn.pressed.connect(func(): manager.nudge_panel(panel_id, 1))
		hbox.add_child(down_btn)

		swap_btn = _make_hdr_btn("", "Move to opposite side dock (Left / Right)")
		swap_btn.icon = _get_hdr_icon("right")
		swap_btn.pressed.connect(func(): manager.swap_panel_dock(panel_id))
		hbox.add_child(swap_btn)

		float_btn = _make_hdr_btn("⧉", "Float / Dock panel window")
		float_btn.pressed.connect(func(): manager.toggle_panel_float(panel_id))
		hbox.add_child(float_btn)

		collapse_btn = _make_hdr_btn("▾", "Collapse / Expand panel")
		collapse_btn.pressed.connect(func(): manager.toggle_panel_collapsed(panel_id))
		hbox.add_child(collapse_btn)

		body_holder = MarginContainer.new()
		body_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body_holder.clip_contents = true
		body_holder.add_theme_constant_override("margin_left", 5)
		body_holder.add_theme_constant_override("margin_top", 2)
		body_holder.add_theme_constant_override("margin_right", 5)
		body_holder.add_theme_constant_override("margin_bottom", 5)
		vbox.add_child(body_holder)

		_setup_border_grips()
		sort_children.connect(_layout_border_overlay)

	func _setup_border_grips() -> void:
		border_overlay = Control.new()
		border_overlay.name = "BorderResizeOverlay"
		border_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		border_overlay.z_index = 10
		add_child(border_overlay)

		left_grip = Control.new()
		left_grip.name = "LeftBorderGrip"
		left_grip.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		left_grip.offset_top = 26
		left_grip.offset_right = 6
		left_grip.mouse_filter = Control.MOUSE_FILTER_STOP
		left_grip.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		left_grip.gui_input.connect(func(ev): _on_border_grip_gui_input(ev, Vector2i(-1, 0)))
		border_overlay.add_child(left_grip)

		right_grip = Control.new()
		right_grip.name = "RightBorderGrip"
		right_grip.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		right_grip.offset_top = 26
		right_grip.offset_left = -6
		right_grip.mouse_filter = Control.MOUSE_FILTER_STOP
		right_grip.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		right_grip.gui_input.connect(func(ev): _on_border_grip_gui_input(ev, Vector2i(1, 0)))
		border_overlay.add_child(right_grip)

		bottom_grip = Control.new()
		bottom_grip.name = "BottomBorderGrip"
		bottom_grip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		bottom_grip.offset_top = -6
		bottom_grip.mouse_filter = Control.MOUSE_FILTER_STOP
		bottom_grip.mouse_default_cursor_shape = Control.CURSOR_VSIZE
		bottom_grip.gui_input.connect(_on_bottom_grip_gui_input)
		border_overlay.add_child(bottom_grip)

	func _layout_border_overlay() -> void:
		if border_overlay != null:
			border_overlay.position = Vector2.ZERO
			border_overlay.size = size

	func _draw() -> void:
		if _is_floating and not _is_collapsed:
			var col := Color(0.85, 0.90, 0.98, 0.55)
			for k in range(3):
				var off := float(k) * 4.0
				draw_line(
					Vector2(size.x - 13.0 + off, size.y - 3.0),
					Vector2(size.x - 3.0, size.y - 13.0 + off),
					col,
					1.5,
					true
				)

	static func _dist_to_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
		var ab := b - a
		var denom := ab.length_squared()
		if denom <= 0.00001:
			return p.distance_to(a)
		var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
		return p.distance_to(a + ab * t)

	static func _draw_aa_seg(img: Image, a: Vector2, b: Vector2, radius: float) -> void:
		var w := img.get_width()
		var h := img.get_height()
		for py in range(h):
			for px in range(w):
				var p := Vector2(float(px) + 0.5, float(py) + 0.5)
				var d := _dist_to_seg(p, a, b)
				var alpha := clampf(radius + 0.6 - d, 0.0, 1.0)
				if alpha > 0.0:
					var old := img.get_pixel(px, py)
					img.set_pixel(px, py, Color(1.0, 1.0, 1.0, maxf(old.a, alpha)))

	static func _point_in_triangle(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
		var v0 := c - a
		var v1 := b - a
		var v2 := p - a
		var dot00 := v0.dot(v0)
		var dot01 := v0.dot(v1)
		var dot02 := v0.dot(v2)
		var dot11 := v1.dot(v1)
		var dot12 := v1.dot(v2)
		var denom := dot00 * dot11 - dot01 * dot01
		if absf(denom) < 0.00001:
			return false
		var inv := 1.0 / denom
		var u := (dot11 * dot02 - dot01 * dot12) * inv
		var v := (dot00 * dot12 - dot01 * dot02) * inv
		return u >= 0.0 and v >= 0.0 and (u + v) <= 1.0

	static func _draw_aa_triangle(img: Image, a: Vector2, b: Vector2, c: Vector2) -> void:
		var w := img.get_width()
		var h := img.get_height()
		for py in range(h):
			for px in range(w):
				var p := Vector2(float(px) + 0.5, float(py) + 0.5)
				var alpha := 0.0
				if _point_in_triangle(p, a, b, c):
					alpha = 1.0
				else:
					var d := minf(_dist_to_seg(p, a, b), minf(_dist_to_seg(p, b, c), _dist_to_seg(p, c, a)))
					alpha = clampf(0.8 - d, 0.0, 1.0)
				if alpha > 0.0:
					var old := img.get_pixel(px, py)
					img.set_pixel(px, py, Color(1.0, 1.0, 1.0, maxf(old.a, alpha)))

	static func _get_hdr_icon(kind: String) -> Texture2D:
		if _hdr_icons.has(kind):
			return _hdr_icons[kind]
		var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		match kind:
			"right":
				_draw_aa_seg(img, Vector2(2.0, 7.0), Vector2(8.5, 7.0), 1.05)
				_draw_aa_triangle(img, Vector2(12.5, 7.0), Vector2(7.5, 3.0), Vector2(7.5, 11.0))
			"left":
				_draw_aa_seg(img, Vector2(12.0, 7.0), Vector2(5.5, 7.0), 1.05)
				_draw_aa_triangle(img, Vector2(1.5, 7.0), Vector2(6.5, 3.0), Vector2(6.5, 11.0))
		var tex := ImageTexture.create_from_image(img)
		_hdr_icons[kind] = tex
		return tex

	func _make_hdr_btn(txt: String, tip: String) -> Button:
		var b := Button.new()
		b.text = txt
		b.expand_icon = false
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(20, 20)
		b.add_theme_font_size_override("font_size", 11)
		var empty := StyleBoxEmpty.new()
		b.add_theme_stylebox_override("normal", empty)
		b.add_theme_stylebox_override("hover", empty)
		b.add_theme_stylebox_override("pressed", empty)
		b.add_theme_stylebox_override("focus", empty)
		b.tooltip_text = tip
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		return b

	func apply_visual_flags(is_floating_mode: bool, is_collapsed: bool, dock_side: String) -> void:
		_is_floating = is_floating_mode
		_is_collapsed = is_collapsed
		_dock_side = dock_side
		if body_holder != null:
			body_holder.visible = not is_collapsed
		if collapse_btn != null:
			collapse_btn.text = "▸" if is_collapsed else "▾"
		if float_btn != null:
			float_btn.text = "▣" if is_floating_mode else "⧉"
			float_btn.tooltip_text = "Dock panel back to sidebar" if is_floating_mode else "Undock as floating palette"
		if swap_btn != null:
			swap_btn.visible = not is_floating_mode
			swap_btn.text = ""
			swap_btn.icon = _get_hdr_icon("right" if dock_side == "left" else "left")
		if up_btn != null:
			up_btn.visible = not is_floating_mode
		if down_btn != null:
			down_btn.visible = not is_floating_mode
		if left_grip != null:
			left_grip.visible = (is_floating_mode or dock_side == "right") and not is_collapsed
		if right_grip != null:
			right_grip.visible = (is_floating_mode or dock_side == "left") and not is_collapsed
		if bottom_grip != null:
			bottom_grip.visible = is_floating_mode and not is_collapsed
		if is_collapsed:
			size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			custom_minimum_size = Vector2(manager.get_panel_min_size(panel_id).x, 30)
		else:
			size_flags_vertical = Control.SIZE_EXPAND_FILL
			custom_minimum_size = manager.get_panel_min_size(panel_id)
		call_deferred("_layout_border_overlay")
		queue_redraw()

	func _get_resize_dir(local_pos: Vector2) -> Vector2i:
		if not _is_floating or _is_collapsed:
			return Vector2i.ZERO
		var dir := Vector2i.ZERO
		if local_pos.x <= RESIZE_MARGIN:
			dir.x = -1
		elif local_pos.x >= size.x - RESIZE_MARGIN:
			dir.x = 1
		if local_pos.y <= RESIZE_MARGIN:
			dir.y = -1
		elif local_pos.y >= size.y - RESIZE_MARGIN:
			dir.y = 1
		return dir

	func _clamp_float_pos(raw_pos: Vector2) -> Vector2:
		var vp_sz := get_viewport_rect().size
		return Vector2(
			clampf(raw_pos.x, 4.0, maxf(4.0, vp_sz.x - 100.0)),
			clampf(raw_pos.y, 38.0, maxf(38.0, vp_sz.y - 36.0))
		)

	func _gui_input(event: InputEvent) -> void:
		if not _is_floating:
			return
		if event is InputEventMouseMotion and _resizing_dir == Vector2i.ZERO and not _dragging_header:
			var d := _get_resize_dir(event.position)
			if d == Vector2i(1, 1) or d == Vector2i(-1, -1):
				mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
			elif d == Vector2i(1, -1) or d == Vector2i(-1, 1):
				mouse_default_cursor_shape = Control.CURSOR_BDIAGSIZE
			elif d.x != 0:
				mouse_default_cursor_shape = Control.CURSOR_HSIZE
			elif d.y != 0:
				mouse_default_cursor_shape = Control.CURSOR_VSIZE
			else:
				mouse_default_cursor_shape = Control.CURSOR_ARROW
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			move_to_front()
			var d := _get_resize_dir(event.position)
			if d != Vector2i.ZERO:
				_resizing_dir = d
				_resize_start_mouse = get_global_mouse_position()
				_resize_start_rect = Rect2(global_position, size)
				set_process(true)
				accept_event()

	func _on_header_gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				manager.open_header_context_menu(panel_id)
				header_panel.accept_event()
				return
			if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
				if _is_floating:
					move_to_front()
				_dragging_header = true
				_drag_press_mouse = get_global_mouse_position()
				_grab_offset = _drag_press_mouse - global_position
				set_process(true)
				header_panel.accept_event()

	func _on_border_grip_gui_input(event: InputEvent, dir: Vector2i) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if _is_floating:
				move_to_front()
				_resizing_dir = dir
				_resize_start_mouse = get_global_mouse_position()
				_resize_start_rect = Rect2(global_position, size)
				set_process(true)
			elif not _is_collapsed:
				_dock_resize_side = _dock_side
				set_process(true)
			get_viewport().set_input_as_handled()

	func _on_bottom_grip_gui_input(event: InputEvent) -> void:
		if not _is_floating or _is_collapsed:
			return
		var dir := Vector2i(0, 1)
		if event is InputEventMouseMotion or event is InputEventMouseButton:
			var lx: float = event.position.x
			if lx <= 14.0:
				dir = Vector2i(-1, 1)
			elif lx >= bottom_grip.size.x - 14.0:
				dir = Vector2i(1, 1)
		if event is InputEventMouseMotion:
			if dir == Vector2i(-1, 1):
				bottom_grip.mouse_default_cursor_shape = Control.CURSOR_BDIAGSIZE
			elif dir == Vector2i(1, 1):
				bottom_grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
			else:
				bottom_grip.mouse_default_cursor_shape = Control.CURSOR_VSIZE
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			move_to_front()
			_resizing_dir = dir
			_resize_start_mouse = get_global_mouse_position()
			_resize_start_rect = Rect2(global_position, size)
			set_process(true)
			bottom_grip.accept_event()

	func _input(event: InputEvent) -> void:
		if not _dragging_header and _resizing_dir == Vector2i.ZERO and _dock_resize_side.is_empty():
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_finish_active_interaction()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseMotion:
			_update_active_interaction()

	func _process(_delta: float) -> void:
		if not _dragging_header and _resizing_dir == Vector2i.ZERO and _dock_resize_side.is_empty():
			set_process(false)
			return
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_finish_active_interaction()
			return
		_update_active_interaction()

	func _update_active_interaction() -> void:
		if not _dock_resize_side.is_empty():
			manager.resize_dock_sidebar(_dock_resize_side, get_global_mouse_position().x, false)
			return
		if _dragging_header:
			var cur_mouse := get_global_mouse_position()
			if not _is_floating:
				if cur_mouse.distance_to(_drag_press_mouse) > 10.0:
					manager.undock_panel_at_mouse(panel_id, cur_mouse, _grab_offset)
					_grab_offset.x = clampf(_grab_offset.x, 20.0, maxf(24.0, size.x - 90.0))
					_grab_offset.y = clampf(_grab_offset.y, 4.0, 22.0)
					global_position = _clamp_float_pos(cur_mouse - _grab_offset)
			else:
				global_position = _clamp_float_pos(cur_mouse - _grab_offset)
		elif _resizing_dir != Vector2i.ZERO:
			var delta: Vector2 = get_global_mouse_position() - _resize_start_mouse
			var r := _resize_start_rect
			var min_sz: Vector2 = manager.get_panel_min_size(panel_id)
			if _resizing_dir.x == 1:
				r.size.x = maxf(min_sz.x, r.size.x + delta.x)
			elif _resizing_dir.x == -1:
				var new_w := maxf(min_sz.x, r.size.x - delta.x)
				r.position.x += r.size.x - new_w
				r.size.x = new_w
			if _resizing_dir.y == 1:
				r.size.y = maxf(min_sz.y, r.size.y + delta.y)
			elif _resizing_dir.y == -1:
				var new_h := maxf(min_sz.y, r.size.y - delta.y)
				r.position.y += r.size.y - new_h
				r.size.y = new_h
			r.position = _clamp_float_pos(r.position)
			global_position = r.position
			size = r.size

	func _finish_active_interaction() -> void:
		if not _dock_resize_side.is_empty():
			var side := _dock_resize_side
			_dock_resize_side = ""
			manager.resize_dock_sidebar(side, get_global_mouse_position().x, true)
		if _dragging_header:
			_dragging_header = false
			if _is_floating:
				manager.finish_float_drag(panel_id, self)
		if _resizing_dir != Vector2i.ZERO:
			_resizing_dir = Vector2i.ZERO
			manager.save_float_rect(panel_id, Rect2(global_position, size))
		set_process(false)


class DockResizeHandle extends Control:
	var panel_id: String = ""
	var dock_side: String = "left"
	var manager: WorkspaceDockManager = null
	var _dragging: bool = false
	var _hovered: bool = false
	var _start_mouse_y: float = 0.0
	var _start_height: float = 0.0

	func _init(p_id: String, side: String, mgr: WorkspaceDockManager) -> void:
		panel_id = p_id
		dock_side = side
		manager = mgr
		name = "DockResize_%s" % p_id
		custom_minimum_size = Vector2(0, 7)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_default_cursor_shape = Control.CURSOR_VSIZE
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "Drag to resize panel height"
		set_process(false)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			_hovered = true
			queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT:
			_hovered = false
			queue_redraw()

	func _draw() -> void:
		var col := Color(0.55, 0.78, 1.0, 0.85) if (_hovered or _dragging) else Color(0.70, 0.76, 0.86, 0.25)
		var pill_w := minf(36.0, maxf(12.0, size.x * 0.28))
		var x0 := (size.x - pill_w) * 0.5
		var y0 := (size.y - 2.0) * 0.5
		draw_rect(Rect2(x0, y0, pill_w, 2.0), col, true)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_dragging = true
			_start_mouse_y = get_global_mouse_position().y
			_start_height = manager.get_panel_dock_height(panel_id)
			set_process(true)
			queue_redraw()
			accept_event()

	func _input(event: InputEvent) -> void:
		if not _dragging:
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_finish_drag()
			accept_event()
		elif event is InputEventMouseMotion:
			_update_drag()

	func _process(_delta: float) -> void:
		if not _dragging:
			return
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_finish_drag()
		else:
			_update_drag()

	func _update_drag() -> void:
		if manager == null:
			return
		var dy := get_global_mouse_position().y - _start_mouse_y
		manager.resize_docked_panel(panel_id, dock_side, _start_height + dy, false)

	func _finish_drag() -> void:
		_dragging = false
		set_process(false)
		queue_redraw()
		if manager != null:
			var dy := get_global_mouse_position().y - _start_mouse_y
			manager.resize_docked_panel(panel_id, dock_side, _start_height + dy, true)


func initialize(ctrl: Control) -> void:
	control_root = ctrl
	name = "WorkspaceDockManager"
	main_split = ctrl.get_node_or_null("%MainSplit") as HSplitContainer
	secondary_split = ctrl.get_node_or_null("%SecondarySplit") as HSplitContainer
	left_side = ctrl.get_node_or_null("MainSplit/LeftSide") as Control
	left_panel = ctrl.get_node_or_null("%LeftPanel") as Control
	right_side = ctrl.get_node_or_null("MainSplit/SecondarySplit/RightSide") as Control
	right_panel = ctrl.get_node_or_null("%RightPanel") as Control
	mesh_panel = ctrl.get_node_or_null("%MeshPanel") as Control

	if left_panel == null or right_panel == null:
		return

	floating_layer = Control.new()
	floating_layer.name = "FloatingPanelsLayer"
	floating_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	floating_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(floating_layer)

	_record_original_owners(control_root)
	_setup_context_menu()
	_prepare_dock_hosts()
	_wrap_panels()
	_load_layout_from_settings()
	if int(Settings.theme_settings.right) > -110:
		var r_off := int(layout_state.get("right_split", -145))
		var l_off := int(layout_state.get("left_split", 60))
		Settings.theme_settings.left = l_off
		Settings.theme_settings.right = r_off
		if main_split != null:
			main_split.split_offset = l_off
		if secondary_split != null:
			secondary_split.split_offset = r_off
	rebuild_layout()
	Global.mode_changed.connect(func(_m): call_deferred("_sync_mesh_mode_visibility"))


func _record_original_owners(root: Node) -> void:
	_saved_owners.clear()
	_collect_owners_recursive(root)


func _collect_owners_recursive(node: Node) -> void:
	if node == null:
		return
	if node.owner != null:
		_saved_owners.append({"node": node, "owner": node.owner})
	for c in node.get_children():
		_collect_owners_recursive(c)


func _restore_original_owners() -> void:
	for entry in _saved_owners:
		var n: Node = entry["node"]
		var orig: Node = entry["owner"]
		if n != null and is_instance_valid(n) and orig != null and is_instance_valid(orig) and orig.is_ancestor_of(n):
			n.owner = orig


func _setup_context_menu() -> void:
	_context_menu = PopupMenu.new()
	_context_menu.name = "WorkspacePanelMenu"
	_context_menu.add_item("Move Up", 0)
	_context_menu.add_item("Move Down", 1)
	_context_menu.add_item("Move to Opposite Side (Left / Right)", 2)
	_context_menu.add_item("Float / Dock Window", 3)
	_context_menu.add_item("Collapse / Expand", 4)
	_context_menu.add_separator()
	_context_menu.add_item("Hide Panel", 5)
	_context_menu.add_item("Reset Workspace Layout", 6)
	_context_menu.id_pressed.connect(_on_context_menu_id)
	add_child(_context_menu)


func open_header_context_menu(p_id: String) -> void:
	_context_panel_id = p_id
	_context_menu.theme = Settings.current_theme
	var st: Dictionary = _get_panel_state(p_id)
	var mode_str: String = str(st.get("mode", "dock"))
	_context_menu.set_item_text(3, "Dock Back into Sidebar" if mode_str == "float" else "Undock as Floating Window")
	_context_menu.set_item_text(4, "Expand Panel" if bool(st.get("collapsed", false)) else "Collapse Panel")
	_context_menu.position = Vector2i(get_viewport().get_mouse_position())
	_context_menu.popup()


func _on_context_menu_id(id: int) -> void:
	match id:
		0:
			nudge_panel(_context_panel_id, -1)
		1:
			nudge_panel(_context_panel_id, 1)
		2:
			swap_panel_dock(_context_panel_id)
		3:
			toggle_panel_float(_context_panel_id)
		4:
			toggle_panel_collapsed(_context_panel_id)
		5:
			set_panel_visible(_context_panel_id, false)
		6:
			reset_layout()


func _prepare_dock_hosts() -> void:
	var empty_sb := StyleBoxEmpty.new()
	left_panel.add_theme_stylebox_override("panel", empty_sb)
	left_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_panel.clip_contents = true
	right_panel.add_theme_stylebox_override("panel", empty_sb)
	right_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_panel.clip_contents = true
	if left_side != null:
		left_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left_side.clip_contents = true
	if right_side != null:
		right_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_side.clip_contents = true

	var left_margin := left_panel.get_node_or_null("MarginContainer") as Control
	if left_margin != null:
		left_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left_margin.grow_horizontal = Control.GROW_DIRECTION_END
		left_margin.clip_contents = true
		left_margin.add_theme_constant_override("margin_right", 2)
	var left_vbox := left_panel.get_node_or_null("MarginContainer/VBox") as VBoxContainer
	if left_vbox != null:
		left_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var old_vsplit := left_panel.get_node_or_null("%VSplit")
	if old_vsplit != null:
		old_vsplit.visible = false
	left_dock_host = VBoxContainer.new()
	left_dock_host.name = "LeftDockHost"
	left_dock_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_dock_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_dock_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_dock_host.add_theme_constant_override("separation", 4)
	if left_vbox != null:
		left_vbox.add_child(left_dock_host)

	var right_margin := right_panel.get_node_or_null("Margin") as Control
	if right_margin != null:
		right_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_margin.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		right_margin.clip_contents = true
		right_margin.add_theme_constant_override("margin_left", 2)
	var right_vbox := right_panel.get_node_or_null("Margin/VBoxContainer") as VBoxContainer
	if right_vbox != null:
		right_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var old_rvsplit := right_vbox.get_node_or_null("VSplit")
		if old_rvsplit != null:
			old_rvsplit.visible = false
		right_dock_host = VBoxContainer.new()
		right_dock_host.name = "RightDockHost"
		right_dock_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right_dock_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
		right_dock_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_dock_host.add_theme_constant_override("separation", 4)
		right_vbox.add_child(right_dock_host)


func _wrap_panels() -> void:
	var preview_node := left_panel.get_node_or_null("%BG") as Control
	var layers_panel := left_panel.get_node_or_null("%LayersPanel") as Control
	var buttons_node := layers_panel.get_node_or_null("ButtonsPanel") as Control if layers_panel != null else null
	var layers_node := layers_panel.get_node_or_null("Layers") as Control if layers_panel != null else null
	var file_mgr_node := left_panel.get_node_or_null("%FileManager") as Control

	var right_vbox := right_panel.get_node_or_null("Margin/VBoxContainer") as VBoxContainer
	var name_line := right_vbox.get_node_or_null("Name") as Control if right_vbox != null else null
	var multi_lbl := right_vbox.get_node_or_null("MultistateEditingCue") as Control if right_vbox != null else null
	var ids_hbox := right_vbox.get_node_or_null("HBoxContainer") as Control if right_vbox != null else null
	var right_vsplit := right_vbox.get_node_or_null("VSplit") as Control if right_vbox != null else null
	var inspector_tab := right_vsplit.get_node_or_null("Inspector") as Control if right_vsplit != null else null
	var state_panel := right_vsplit.get_node_or_null("StatePanel") as Control if right_vsplit != null else null

	# Make Sprite Tools buttons flow cleanly in a true MarginContainer + HFlowContainer
	var tools_node: Control = null
	if buttons_node != null:
		tools_node = _make_tools_flow_layout(buttons_node)

	var preview_content: Control = preview_node.get_node_or_null("MarginContainer") as Control if preview_node != null else null
	if preview_content != null:
		preview_content.visible = true
		preview_content.custom_minimum_size = Vector2(150, 92)
		preview_node.visible = false
	elif preview_node != null:
		preview_node.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		preview_node.clip_contents = true
		preview_node.custom_minimum_size = Vector2(150, 92)

	# Hide duplicate inner headers where our draggable header already labels the section
	if file_mgr_node != null:
		var fm_lbl := file_mgr_node.get_node_or_null("PanelContainer/Vbox/Label") as Control
		if fm_lbl != null:
			fm_lbl.visible = false
	if layers_panel != null:
		var lp_lbl := layers_panel.get_node_or_null("%LabelPanel") as Control
		if lp_lbl != null:
			lp_lbl.visible = false

	# Assemble Inspector unit (Name + Multistate + IDs + Tabs) while keeping nodes owned by control_root
	var inspector_box := VBoxContainer.new()
	inspector_box.name = "InspectorBundle"
	inspector_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspector_box.add_theme_constant_override("separation", 4)
	for child in [name_line, multi_lbl, ids_hbox, inspector_tab]:
		if child != null and child.get_parent() != null:
			child.get_parent().remove_child(child)
			inspector_box.add_child(child)
	if inspector_tab != null:
		inspector_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inspector_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_relax_min_widths(inspector_box, 180.0)
	if state_panel != null:
		_relax_min_widths(state_panel, 160.0)

	var entries := {
		"preview": preview_content if preview_content != null else preview_node,
		"tools": tools_node if tools_node != null else buttons_node,
		"sprites": layers_node,
		"file_manager": file_mgr_node,
		"inspector": inspector_box,
		"states": state_panel,
	}
	for p_id in PANEL_IDS:
		var node: Control = entries.get(p_id, null)
		if node == null:
			continue
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		node.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var wp := DockableWorkspacePanel.new()
		wp.setup(p_id, PANEL_TITLES.get(p_id, p_id.capitalize()), self)
		wp.body_holder.add_child(node)
		panels[p_id] = wp

	# Hide emptied LayersPanel shell while keeping its LayersPanelScripts node alive
	if layers_panel != null:
		layers_panel.visible = false
		if layers_panel.get_parent() != null:
			layers_panel.get_parent().remove_child(layers_panel)
			left_panel.add_child(layers_panel)


func _relax_min_widths(root: Node, max_min_w: float) -> void:
	if root is Control:
		var c := root as Control
		if c.custom_minimum_size.x > max_min_w:
			c.custom_minimum_size.x = max_min_w
	for child in root.get_children():
		_relax_min_widths(child, max_min_w)


func _make_tools_flow_layout(buttons_panel: Control) -> Control:
	var vb := buttons_panel.get_node_or_null("VBoxContainer") as VBoxContainer
	if vb == null:
		return buttons_panel
	var row1 := vb.get_node_or_null("HBoxContainer")
	var row2 := vb.get_node_or_null("LayersButtons")

	var wrapper := MarginContainer.new()
	wrapper.name = "ToolsFlowWrapper"
	wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrapper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrapper.add_theme_constant_override("margin_left", 4)
	wrapper.add_theme_constant_override("margin_top", 4)
	wrapper.add_theme_constant_override("margin_right", 4)
	wrapper.add_theme_constant_override("margin_bottom", 4)

	var flow := HFlowContainer.new()
	flow.name = "ToolsFlow"
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	var collect: Array[Node] = []
	if row2 != null:
		for c in row2.get_children():
			collect.append(c)
	if row1 != null:
		for c in row1.get_children():
			collect.append(c)
	for c in collect:
		if c.get_parent() != null:
			c.get_parent().remove_child(c)
		c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		flow.add_child(c)
	wrapper.add_child(flow)
	buttons_panel.visible = false
	return wrapper


func get_panel_min_size(p_id: String) -> Vector2:
	match p_id:
		"preview":
			return Vector2(160, 88)
		"tools":
			return Vector2(160, 74)
		"sprites":
			return Vector2(170, 120)
		"file_manager":
			return Vector2(170, 110)
		"inspector":
			return Vector2(240, 180)
		"states":
			return Vector2(180, 96)
	return Vector2(170, 90)


func _default_layout() -> Dictionary:
	return {
		"panels": {
			"preview": {"dock": "left", "mode": "dock", "order": 0, "visible": true, "collapsed": false, "ratio": 0.20, "dock_height": 135.0, "float_rect": [300, 80, 260, 160]},
			"tools": {"dock": "left", "mode": "dock", "order": 1, "visible": true, "collapsed": false, "ratio": 0.17, "dock_height": 96.0, "float_rect": [300, 260, 260, 110]},
			"sprites": {"dock": "left", "mode": "dock", "order": 2, "visible": true, "collapsed": false, "ratio": 0.39, "dock_height": 310.0, "float_rect": [300, 120, 280, 340]},
			"file_manager": {"dock": "left", "mode": "dock", "order": 3, "visible": true, "collapsed": false, "ratio": 0.24, "dock_height": 220.0, "float_rect": [300, 200, 280, 260]},
			"inspector": {"dock": "right", "mode": "dock", "order": 0, "visible": true, "collapsed": false, "ratio": 0.78, "dock_height": 500.0, "float_rect": [640, 90, 390, 460]},
			"states": {"dock": "right", "mode": "dock", "order": 1, "visible": true, "collapsed": false, "ratio": 0.22, "dock_height": 130.0, "float_rect": [640, 420, 340, 140]},
		},
		"left_split": 60,
		"right_split": -145,
	}


func _load_layout_from_settings() -> void:
	var def := _default_layout()
	var saved = Settings.theme_settings.get("studio_panel_layout", null)
	if saved is Dictionary and saved.has("panels"):
		layout_state = saved.duplicate(true)
		for p_id in PANEL_IDS:
			if not layout_state["panels"].has(p_id):
				layout_state["panels"][p_id] = def["panels"][p_id].duplicate(true)
			elif not layout_state["panels"][p_id].has("dock_height"):
				layout_state["panels"][p_id]["dock_height"] = def["panels"][p_id]["dock_height"]
	else:
		layout_state = def


func _save_layout_to_settings() -> void:
	Settings.theme_settings["studio_panel_layout"] = layout_state.duplicate(true)
	Settings.save()


func _get_panel_state(p_id: String) -> Dictionary:
	return layout_state["panels"][p_id]


func rebuild_layout() -> void:
	if left_dock_host == null or right_dock_host == null:
		return

	# Detach all wrapped panels safely without freeing them
	for p_id in panels.keys():
		var wp: DockableWorkspacePanel = panels[p_id]
		if wp.get_parent() != null:
			wp.get_parent().remove_child(wp)

	_clear_split_containers(left_dock_host)
	_clear_split_containers(right_dock_host)

	var left_list: Array[String] = []
	var right_list: Array[String] = []

	for p_id in PANEL_IDS:
		if not panels.has(p_id):
			continue
		var wp: DockableWorkspacePanel = panels[p_id]
		var st := _get_panel_state(p_id)
		var is_vis := bool(st.get("visible", true))
		var is_col := bool(st.get("collapsed", false))
		var mode_str := str(st.get("mode", "dock"))
		var dock_side := str(st.get("dock", "left"))
		wp.visible = is_vis
		if not is_vis:
			floating_layer.add_child(wp)
			continue
		if mode_str == "float":
			wp.apply_visual_flags(true, is_col, dock_side)
			floating_layer.add_child(wp)
			var r_arr: Array = st.get("float_rect", [320, 120, 280, 260])
			var vp_sz := get_viewport().get_visible_rect().size
			var fx := clampf(float(r_arr[0]), 6.0, maxf(6.0, vp_sz.x - 140.0))
			var fy := clampf(float(r_arr[1]), 40.0, maxf(40.0, vp_sz.y - 80.0))
			var fw := maxf(get_panel_min_size(p_id).x, float(r_arr[2]))
			var fh := maxf(get_panel_min_size(p_id).y, float(r_arr[3]))
			wp.custom_minimum_size = Vector2(get_panel_min_size(p_id).x, 30.0 if is_col else get_panel_min_size(p_id).y)
			wp.global_position = Vector2(fx, fy)
			wp.size = Vector2(fw, 32.0 if is_col else fh)
		else:
			wp.apply_visual_flags(false, is_col, dock_side)
			if dock_side == "right":
				right_list.append(p_id)
			else:
				left_list.append(p_id)

	left_list.sort_custom(func(a, b): return int(_get_panel_state(a).get("order", 0)) < int(_get_panel_state(b).get("order", 0)))
	right_list.sort_custom(func(a, b): return int(_get_panel_state(a).get("order", 0)) < int(_get_panel_state(b).get("order", 0)))

	_populate_dock_column(left_dock_host, left_list, "left")
	_populate_dock_column(right_dock_host, right_list, "right")
	_update_dock_side_visibility(left_list, right_list)
	_restore_original_owners()


func _clear_split_containers(host: Control) -> void:
	for c in host.get_children():
		host.remove_child(c)
		c.queue_free()


func get_panel_dock_height(p_id: String) -> float:
	var min_h := get_panel_min_size(p_id).y
	var def := _default_layout()
	var fallback_h := float(def["panels"].get(p_id, {}).get("dock_height", 160.0))
	return maxf(min_h, float(_get_panel_state(p_id).get("dock_height", fallback_h)))


func resize_docked_panel(p_id: String, dock_side: String, target_h: float, save_now: bool) -> void:
	var wp: DockableWorkspacePanel = panels.get(p_id, null)
	if wp == null or not is_instance_valid(wp):
		return
	var min_sz := get_panel_min_size(p_id)
	var vp_h := maxf(360.0, get_viewport().get_visible_rect().size.y - 80.0)
	var new_h := clampf(target_h, min_sz.y, vp_h)
	layout_state["panels"][p_id]["dock_height"] = new_h
	if not bool(_get_panel_state(p_id).get("collapsed", false)):
		wp.custom_minimum_size = Vector2(min_sz.x, new_h)
		wp.size.y = new_h
	if save_now:
		_save_layout_to_settings()


func _fit_dock_heights(ids: Array[String]) -> Dictionary:
	var result := {}
	var vp_budget := maxf(360.0, get_viewport().get_visible_rect().size.y - 68.0)
	var fixed_h := 0.0
	var expanded_ids: Array[String] = []
	var expanded_min := 0.0
	var expanded_cur := 0.0
	var sep := 4.0

	for i in range(ids.size()):
		var p_id := ids[i]
		if i > 0:
			fixed_h += sep
		if bool(_get_panel_state(p_id).get("collapsed", false)):
			fixed_h += 30.0
		else:
			var h := get_panel_dock_height(p_id)
			var m := get_panel_min_size(p_id).y
			result[p_id] = h
			expanded_ids.append(p_id)
			expanded_cur += h
			expanded_min += m
			fixed_h += 7.0 + sep  # DockResizeHandle height + separation

	if expanded_ids.is_empty():
		return result

	var avail_expanded := maxf(expanded_min, vp_budget - fixed_h)
	if expanded_cur > avail_expanded and expanded_cur > expanded_min:
		var extra_have := expanded_cur - expanded_min
		var extra_keep := maxf(0.0, avail_expanded - expanded_min)
		var factor := extra_keep / extra_have
		for p_id in expanded_ids:
			var m := get_panel_min_size(p_id).y
			result[p_id] = m + (float(result[p_id]) - m) * factor
	return result


func _populate_dock_column(host: VBoxContainer, ids: Array[String], dock_side: String) -> void:
	if ids.is_empty():
		return

	var fitted_heights := _fit_dock_heights(ids)
	for p_id in ids:
		var wp: DockableWorkspacePanel = panels[p_id]
		var min_sz := get_panel_min_size(p_id)
		var is_col := bool(_get_panel_state(p_id).get("collapsed", false))
		wp.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		if is_col:
			wp.custom_minimum_size = Vector2(min_sz.x, 30.0)
			host.add_child(wp)
		else:
			var dh := float(fitted_heights.get(p_id, get_panel_dock_height(p_id)))
			wp.custom_minimum_size = Vector2(min_sz.x, dh)
			host.add_child(wp)
			var handle := DockResizeHandle.new(p_id, dock_side, self)
			host.add_child(handle)


func resize_dock_sidebar(dock_side: String, global_mouse_x: float, save_now: bool) -> void:
	var vp_w := maxf(800.0, get_viewport().get_visible_rect().size.x)
	if dock_side == "left" and main_split != null:
		var min_l := left_side.get_combined_minimum_size().x if left_side != null else 190.0
		var new_w := clampf(global_mouse_x - main_split.global_position.x, min_l, minf(560.0, vp_w * 0.45))
		var off := int(round(new_w - min_l))
		main_split.split_offset = off
		if save_now:
			layout_state["left_split"] = off
			Settings.theme_settings.left = off
			_save_layout_to_settings()
	elif dock_side == "right" and secondary_split != null:
		if right_side != null:
			right_side.custom_minimum_size = Vector2(240, 0)
		if right_panel != null:
			right_panel.custom_minimum_size = Vector2(240, 0)
		var min_r := right_side.get_combined_minimum_size().x if right_side != null else 240.0
		var right_edge := secondary_split.global_position.x + secondary_split.size.x
		var new_w := clampf(right_edge - global_mouse_x, min_r, minf(680.0, vp_w * 0.48))
		var off := -int(round(new_w - min_r))
		secondary_split.split_offset = off
		if save_now:
			layout_state["right_split"] = off
			Settings.theme_settings.right = off
			_save_layout_to_settings()


func _update_dock_side_visibility(left_list: Array[String], right_list: Array[String]) -> void:
	var has_mini := bool(Settings.theme_settings.get("hide_mini_view", false))
	var show_left := (not left_list.is_empty()) or has_mini
	if left_side != null:
		left_side.visible = show_left or (Global.mode == 2)
		left_panel.visible = show_left

	var has_right := not right_list.is_empty()
	if right_side != null:
		right_side.visible = has_right or (Global.mode == 2)
		if not has_right and Global.mode != 2:
			right_side.custom_minimum_size = Vector2(0, 0)
			right_panel.visible = false
		else:
			right_side.custom_minimum_size = Vector2(240, 0)
			right_panel.visible = (Global.mode != 2) and has_right


func _sync_mesh_mode_visibility() -> void:
	rebuild_layout()


func is_panel_visible(p_id: String) -> bool:
	return bool(_get_panel_state(p_id).get("visible", true))


func set_panel_visible(p_id: String, vis: bool) -> void:
	if not layout_state["panels"].has(p_id):
		return
	layout_state["panels"][p_id]["visible"] = vis
	_save_layout_to_settings()
	rebuild_layout()


func toggle_panel_visible(p_id: String) -> void:
	set_panel_visible(p_id, not is_panel_visible(p_id))


func toggle_panel_collapsed(p_id: String) -> void:
	var st := _get_panel_state(p_id)
	st["collapsed"] = not bool(st.get("collapsed", false))
	_save_layout_to_settings()
	rebuild_layout()


func toggle_panel_float(p_id: String) -> void:
	var st := _get_panel_state(p_id)
	var cur := str(st.get("mode", "dock"))
	if cur == "float":
		st["mode"] = "dock"
		st["order"] = 99
	else:
		if panels.has(p_id):
			var wp: DockableWorkspacePanel = panels[p_id]
			var sz := Vector2(maxf(wp.size.x, 260.0), maxf(wp.size.y, 180.0))
			var vp_sz := get_viewport().get_visible_rect().size
			var pos := Vector2(clampf(wp.global_position.x + 24.0, 40.0, vp_sz.x - sz.x - 20.0), clampf(wp.global_position.y, 50.0, vp_sz.y - sz.y - 20.0))
			st["float_rect"] = [pos.x, pos.y, sz.x, sz.y]
		st["mode"] = "float"
	_save_layout_to_settings()
	rebuild_layout()


func swap_panel_dock(p_id: String) -> void:
	var st := _get_panel_state(p_id)
	var cur_dock := str(st.get("dock", "left"))
	st["dock"] = "right" if cur_dock == "left" else "left"
	st["mode"] = "dock"
	st["order"] = 99
	_normalize_orders()
	_save_layout_to_settings()
	rebuild_layout()


func nudge_panel(p_id: String, delta: int) -> void:
	var st := _get_panel_state(p_id)
	var target_dock := str(st.get("dock", "left"))
	var peers: Array[String] = []
	for k in PANEL_IDS:
		var ks := _get_panel_state(k)
		if str(ks.get("mode", "dock")) == "dock" and str(ks.get("dock", "left")) == target_dock and bool(ks.get("visible", true)):
			peers.append(k)
	peers.sort_custom(func(a, b): return int(_get_panel_state(a).get("order", 0)) < int(_get_panel_state(b).get("order", 0)))
	var idx := peers.find(p_id)
	if idx == -1:
		return
	var new_idx := clampi(idx + delta, 0, peers.size() - 1)
	if new_idx == idx:
		return
	peers.remove_at(idx)
	peers.insert(new_idx, p_id)
	for i in range(peers.size()):
		layout_state["panels"][peers[i]]["order"] = i
	_save_layout_to_settings()
	rebuild_layout()


func _normalize_orders() -> void:
	for side in ["left", "right"]:
		var peers: Array[String] = []
		for k in PANEL_IDS:
			var ks := _get_panel_state(k)
			if str(ks.get("dock", "left")) == side:
				peers.append(k)
		peers.sort_custom(func(a, b): return int(_get_panel_state(a).get("order", 0)) < int(_get_panel_state(b).get("order", 0)))
		for i in range(peers.size()):
			layout_state["panels"][peers[i]]["order"] = i


func undock_panel_at_mouse(p_id: String, mouse_pos: Vector2, grab_offset: Vector2) -> void:
	var st := _get_panel_state(p_id)
	var wp: DockableWorkspacePanel = panels.get(p_id, null)
	var min_sz := get_panel_min_size(p_id)
	var sz := Vector2(maxf(min_sz.x, 260.0), maxf(min_sz.y, 220.0))
	if wp != null:
		sz = Vector2(maxf(wp.size.x, min_sz.x), clampf(wp.size.y, min_sz.y, 460.0))
	var clamped_grab := Vector2(
		clampf(grab_offset.x, 20.0, maxf(24.0, sz.x - 90.0)),
		clampf(grab_offset.y, 4.0, 22.0)
	)
	var vp_sz := get_viewport().get_visible_rect().size
	var pos := Vector2(
		clampf(mouse_pos.x - clamped_grab.x, 6.0, maxf(6.0, vp_sz.x - sz.x - 6.0)),
		clampf(mouse_pos.y - clamped_grab.y, 40.0, maxf(40.0, vp_sz.y - sz.y - 6.0))
	)
	st["mode"] = "float"
	st["collapsed"] = false
	st["float_rect"] = [pos.x, pos.y, sz.x, sz.y]
	rebuild_layout()
	if wp != null and is_instance_valid(wp):
		wp.move_to_front()


func finish_float_drag(p_id: String, wp: DockableWorkspacePanel) -> void:
	var vp_w := get_viewport().get_visible_rect().size.x
	var mouse_x := wp.get_global_mouse_position().x
	var st := _get_panel_state(p_id)
	if mouse_x <= 28.0:
		st["mode"] = "dock"
		st["dock"] = "left"
		st["order"] = 99
		_normalize_orders()
	elif mouse_x >= vp_w - 28.0:
		st["mode"] = "dock"
		st["dock"] = "right"
		st["order"] = 99
		_normalize_orders()
	else:
		st["float_rect"] = [wp.global_position.x, wp.global_position.y, wp.size.x, wp.size.y]
	_save_layout_to_settings()
	rebuild_layout()


func save_float_rect(p_id: String, rect: Rect2) -> void:
	var st := _get_panel_state(p_id)
	st["float_rect"] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	_save_layout_to_settings()


func show_all_panels() -> void:
	for p_id in PANEL_IDS:
		layout_state["panels"][p_id]["visible"] = true
	_save_layout_to_settings()
	rebuild_layout()


func dock_all_panels() -> void:
	for p_id in PANEL_IDS:
		layout_state["panels"][p_id]["mode"] = "dock"
		layout_state["panels"][p_id]["collapsed"] = false
	_normalize_orders()
	_save_layout_to_settings()
	rebuild_layout()


func reset_layout() -> void:
	layout_state = _default_layout()
	Settings.theme_settings.left = 60
	Settings.theme_settings.right = -145
	Settings.theme_settings.properties = 0
	Settings.theme_settings.layers = -100
	Settings.theme_settings.file_manager = 0
	if main_split != null:
		main_split.split_offset = 60
	if secondary_split != null:
		secondary_split.split_offset = -145
	_save_layout_to_settings()
	rebuild_layout()
