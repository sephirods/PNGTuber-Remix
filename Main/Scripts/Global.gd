extends Node2D

enum Mouth {
	Closed,
	Open,
	Screaming
}

signal key_pressed
signal blink

signal reinfo
signal animation_state
signal slider_values
signal light_info

signal speaking
signal not_speaking

signal update_anim
signal remake_layers
signal update_layers
signal update_layer_visib
signal reparent_objects
signal reparent_layers

signal new_file
signal load_model
signal project_updates

signal mode_changed
signal deselect
signal theme_update

signal update_pos_spins
signal update_offset_spins

signal delete_states
signal remake_states
signal remake_for_plus
signal reset_states

signal update_mouse_vel_pos
signal editing_for_changed
signal add_window
signal edit_windows

signal update_ui_pieces
signal image_replaced
signal add_new_image
signal delete_image
signal remake_image_manager
signal show_model_warning

signal dev_mode
signal mcp_activity(event_name: String)

# Remix version
@onready var version: String = ProjectSettings.get_setting("application/config/version")

var blink_timer : Timer = Timer.new()
var held_sprite = null
var held_sprites : Array[SpriteObject] = []
var tick = 0
var current_state : int = 0
var mouth := Mouth.Closed
var editing_for := Mouth.Closed:
	set(x):
		if x == editing_for: return
		editing_for = x
		editing_for_changed.emit()

var settings_dict : Dictionary = {
	sensitivity_limit = 1,
	volume_limit = 0.1,
	volume_delay = 0.5,
	blink_speed = 1,
	blink_chance = 10,
	checkinput = true,
	bg_color = Color.SLATE_GRAY,
	is_transparent = false,
	states = [{}],
	light_states = [{}],
	darken = false,
	anti_alias = true,

	dim_color = Color.DIM_GRAY,
	auto_save = false,
	auto_save_timer = 1.0,

	saved_inputs = [],
	zoom = Vector2(1,1),
	pan = Vector2(0, 0),

	should_delta = true,
	max_fps = 60,
	monitor = Monitor.ALL_SCREENS,
	snap_out_of_bounds = true,
	cycles = [],

	trimmed = false,
}

var image_manager_data : Array = []

var mode: int = 0: set = set_mode

var show_warning: bool = false:
	set(n_mode):
		show_model_warning.emit(n_mode)
		show_warning = n_mode

var new_rot = 0
var static_view : bool = false
var spinbox_held : bool = false
var simulated_mouth : String = "auto"
var simulated_blink : String = "auto"

var main = null
var sprite_container = null

var grid_visible: bool = false
var grid_snap: bool = false
var grid_size: float = 1.0
var grid_overlay: Node2D = null

func snap_position(pos: Vector2) -> Vector2:
	if !grid_snap or grid_size <= 0.0:
		return pos
	return Vector2(
		round(pos.x / grid_size) * grid_size,
		round(pos.y / grid_size) * grid_size
	)
var viewer = null
var viewport = null
var top_ui = null
var file_dialog : FileDialog = null
var light = null
var camera : Camera2D = null
var camera_pos : Node2D = null
var mesh_pointer : Node2D = null

var throwable_spawner : Node2D = null

var frame_counter : int = 0
const FRAME_INTERVAL : int = 3  # Run every 5 frames
var swtich_session_popup : Node = null
var over_tex : bool = false
var over_normal_tex : bool = false

var over_mesh_tex : bool = false
var mesh_text_node : Node = null

var mcp_paused : bool = false
var is_dirty : bool = false
var _suppress_dirty : bool = true
var save_path : String = "":
	set(v):
		save_path = v
		update_window_title()
var is_editor : bool = true:
	set(x):
		if x == is_editor:
			is_editor = x
			return
		is_editor = x
		Settings.change_cursor()

var image_data = ImageData.new()
var image_data_normal = ImageData.new()
var selected_mesh_inx : int = 1
var folder_texture : Texture2D = null

var obj : Object = Object.new()

func _ready():
	DisplayServer.register_additional_output(obj)
	var img = Image.create_empty(32,32, false, Image.FORMAT_RGBA8)
	folder_texture = ImageTexture.create_from_image(img)
	create_placeholders()
	get_window().min_size = Vector2(720,720)
	add_child(blink_timer)
	blinking()
	update_window_title()
	current_state = 0
	await get_tree().create_timer(0.3).timeout
	_suppress_dirty = false

func mark_dirty() -> void:
	if _suppress_dirty:
		return
	Settings.note_project_modified()
	if not is_dirty:
		is_dirty = true
		update_window_title()

func clear_dirty() -> void:
	is_dirty = false
	update_window_title()

func update_window_title() -> void:
	if not is_inside_tree() or get_window() == null:
		return
	var base_title := "PNGTuber-Remix MCP V" + str(version)
	var proj_label := save_path.get_file() if not save_path.is_empty() else "Unsaved"
	var dirty_mark := " *" if is_dirty else ""
	get_window().title = "%s — %s%s" % [base_title, proj_label, dirty_mark]

func get_selected_parent_sprite() -> Node:
	if held_sprites.size() >= 1:
		var candidate = held_sprites[0]
		if candidate != null and is_instance_valid(candidate) and candidate.get("sprite_object") != null and is_instance_valid(candidate.sprite_object):
			return candidate
	return null

func attach_new_sprite_to_parent(sprte_obj: Node, parent_sprite: Node) -> void:
	if sprte_obj == null or not is_instance_valid(sprte_obj):
		return
	if sprte_obj.get_parent() == null and sprite_container != null:
		sprite_container.add_child(sprte_obj)
	if parent_sprite != null and is_instance_valid(parent_sprite) and parent_sprite != sprte_obj and parent_sprite.get("sprite_object") != null and is_instance_valid(parent_sprite.sprite_object):
		var og_pos: Vector2 = sprte_obj.global_position
		if sprte_obj.get_parent() != null:
			sprte_obj.get_parent().remove_child(sprte_obj)
		parent_sprite.sprite_object.add_child(sprte_obj)
		sprte_obj.parent_id = parent_sprite.sprite_id
		sprte_obj.global_position = og_pos
		sprte_obj.sprite_data.position = sprte_obj.position

func _exit_tree() -> void:
	DisplayServer.unregister_additional_output(obj)

func create_placeholders():
	image_data.runtime_texture = preload("res://Misc/TestAssets/Placeholder.png")
	image_data_normal.runtime_texture = preload("res://Misc/TestAssets/Placeholder_n.png")

func set_mode(new_mode) -> void:
	if new_mode == mode: return
	mode = new_mode

	match mode:
		0:
			get_viewport().transparent_bg = false
			RenderingServer.set_default_clear_color(Color.SLATE_GRAY)
			if main.has_node("%Control"):
				main.get_node("%Control").show()
				var control = main.get_node("%Control")
				control.get_node("%RightPanel").show()
				control.get_node("%MeshPanel").hide()
				control.get_node("%BrushesPanel").hide()
				control.get_node("%BrushData").hide()
			is_editor = true
		1:
			RenderingServer.set_default_clear_color(settings_dict.bg_color)
			get_viewport().transparent_bg = settings_dict.is_transparent
			if main.has_node("%Control"):
				main.get_node("%Control").hide()
			is_editor = false
			if light != null && is_instance_valid(light):
				light.get_node("Grab").hide()
			deselect.emit()
			static_view = false
		2:
			get_viewport().transparent_bg = false
			RenderingServer.set_default_clear_color(Color.SLATE_GRAY)
			if main.has_node("%Control"):
				main.get_node("%Control").show()
				var control = main.get_node("%Control")
				control.get_node("%RightPanel").hide()
				control.get_node("%MeshPanel").show()
				control.get_node("%BrushesPanel").show()
				control.get_node("%BrushData").show()
			is_editor = true

	for i in Global.get_tree().get_nodes_in_group("Meshes"):
		i.get_node("%MeshEditor").queue_redraw()

	Settings.theme_settings.mode = mode
	Settings.save()
	mode_changed.emit(mode)

func blinking():
	blink_timer.wait_time = settings_dict.blink_speed
	blink_timer.start()
	await blink_timer.timeout
	if simulated_blink == "auto":
		var rand = randi() % int(settings_dict.blink_chance)
		if rand == 0:
			blink.emit()
	blinking()

func load_sprite_states(state):
	current_state = state
	for i in get_tree().get_nodes_in_group("Sprites"):
		i.get_state(current_state)

	reinfo.emit()
	animation_state.emit(current_state)
	light_info.emit(current_state)
	update_anim.emit()

func get_sprite_states(state):
	if state != current_state:
		for i in get_tree().get_nodes_in_group("Sprites"):
			i.save_state(current_state)

	current_state = state
	for i in get_tree().get_nodes_in_group("Sprites"):
		i.get_state(current_state)

	reinfo.emit()
	animation_state.emit(current_state)
	light_info.emit(current_state)
	update_layer_visib.emit()
	update_anim.emit()

var _origin_key_undo_start: Dictionary = {}
var _sprite_key_undo_start: Dictionary = {}

func _input(_event : InputEvent):
	var rot_undo: Array = []
	for i in held_sprites:
		if i != null && is_instance_valid(i):
			if Input.is_action_pressed("ctrl"):
				if Input.is_action_pressed("scrollup"):
					var old_rot: float = i.sprite_data.rotation
					i.sprite_data.rotation -= 0.05
					rot(i)
					rot_undo.append({
						"node": i,
						"sprite_id": i.sprite_id,
						"action": "rotation",
						"value": old_rot,
						"new_val": i.sprite_data.rotation,
						"state": current_state
					})

				elif Input.is_action_pressed("scrolldown"):
					var old_rot: float = i.sprite_data.rotation
					i.sprite_data.rotation += 0.05
					rot(i)
					rot_undo.append({
						"node": i,
						"sprite_id": i.sprite_id,
						"action": "rotation",
						"value": old_rot,
						"new_val": i.sprite_data.rotation,
						"state": current_state
					})
	if not rot_undo.is_empty():
		UndoRedoManager.push_data(rot_undo)

func offset(i):
	i.get_node("%Grab").anchors_preset = Control.LayoutPreset.PRESET_FULL_RECT
	i.sprite_data.position = i.position
	i.sprite_data.offset = i.get_node("%Sprite2D").position
	StateButton.multi_edit(i.sprite_data.position, "position", i, i.states)
	StateButton.multi_edit(i.sprite_data.offset, "offset", i, i.states)
	i.save_state(current_state)

	update_offset_spins.emit()

func _process(delta):
	if settings_dict.should_delta:
		tick = wrap(tick + delta, 0, 922337203685477630)
	else:
		tick = wrap(tick + 1, 0, 922337203685477630)
	#	print(tick)
	if !spinbox_held:
		moving_origin(delta)
		moving_sprite(delta)

func _commit_origin_key_undo() -> void:
	if _origin_key_undo_start.is_empty():
		return
	var undo_entries: Array = []
	for s in _origin_key_undo_start.keys():
		if s != null and is_instance_valid(s):
			var snap: Dictionary = _origin_key_undo_start[s]
			var old_pos: Vector2 = snap["position"]
			var old_off: Vector2 = snap["offset"]
			if not s.sprite_data.position.is_equal_approx(old_pos) or not s.sprite_data.offset.is_equal_approx(old_off):
				undo_entries.append({
					"node": s,
					"sprite_id": s.sprite_id,
					"action": "position",
					"value": old_pos,
					"new_val": s.sprite_data.position,
					"state": current_state
				})
				undo_entries.append({
					"node": s,
					"sprite_id": s.sprite_id,
					"action": "offset",
					"value": old_off,
					"new_val": s.sprite_data.offset,
					"state": current_state
				})
	_origin_key_undo_start.clear()
	if not undo_entries.is_empty():
		UndoRedoManager.push_data(undo_entries)

func _commit_sprite_key_undo() -> void:
	if _sprite_key_undo_start.is_empty():
		return
	var undo_entries: Array = []
	for s in _sprite_key_undo_start.keys():
		if s != null and is_instance_valid(s):
			var old_pos: Vector2 = _sprite_key_undo_start[s]
			if not s.sprite_data.position.is_equal_approx(old_pos):
				undo_entries.append({
					"node": s,
					"sprite_id": s.sprite_id,
					"action": "position",
					"value": old_pos,
					"new_val": s.sprite_data.position,
					"state": current_state
				})
	_sprite_key_undo_start.clear()
	if not undo_entries.is_empty():
		UndoRedoManager.push_data(undo_entries)

func moving_origin(delta):
	var arrow_pressed: bool = (
		Input.is_action_pressed("up")
		or Input.is_action_pressed("down")
		or Input.is_action_pressed("left")
		or Input.is_action_pressed("right")
	)
	if arrow_pressed and _origin_key_undo_start.is_empty():
		for i in held_sprites:
			if i != null and is_instance_valid(i):
				_origin_key_undo_start[i] = {
					"position": i.sprite_data.position,
					"offset": i.sprite_data.offset
				}
	elif not arrow_pressed and not _origin_key_undo_start.is_empty():
		_commit_origin_key_undo()

	var click_origin_undo: Array = []
	var do_ctrl_click: bool = main != null and main.can_scroll and Input.is_action_pressed("ctrl") and Input.is_action_just_pressed("lmb")

	for i in held_sprites:
		if i != null && is_instance_valid(i):
			if Input.is_action_pressed("up"):
				i.get_node("%Sprite2D").global_position.y += 10 * delta
				i.global_position.y -= 10 * delta
				offset(i)
			elif Input.is_action_pressed("down"):
				i.get_node("%Sprite2D").global_position.y -= 10 * delta
				i.global_position.y += 10 * delta
				offset(i)
			if Input.is_action_pressed("left"):
				i.get_node("%Sprite2D").global_position.x += 10 * delta
				i.global_position.x -= 10 * delta
				offset(i)
			elif Input.is_action_pressed("right"):
				i.get_node("%Sprite2D").global_position.x -= 10 * delta
				i.global_position.x += 10 * delta
				offset(i)

			if do_ctrl_click:
				var old_pos: Vector2 = i.sprite_data.position
				var old_off: Vector2 = i.sprite_data.offset
				var of = i.get_parent().get_global_mouse_position() - i.global_position
				i.global_position += of
				i.get_node("%Sprite2D").global_position -= of
				offset(i)
				if not i.sprite_data.position.is_equal_approx(old_pos) or not i.sprite_data.offset.is_equal_approx(old_off):
					click_origin_undo.append({
						"node": i,
						"sprite_id": i.sprite_id,
						"action": "position",
						"value": old_pos,
						"new_val": i.sprite_data.position,
						"state": current_state
					})
					click_origin_undo.append({
						"node": i,
						"sprite_id": i.sprite_id,
						"action": "offset",
						"value": old_off,
						"new_val": i.sprite_data.offset,
						"state": current_state
					})

	if not click_origin_undo.is_empty():
		UndoRedoManager.push_data(click_origin_undo)

func rot(i):
	i.rotation = i.get_value("rotation")
	StateButton.multi_edit(i.sprite_data.rotation, "rotation", i, i.states)
	i.save_state(current_state)
	update_pos_spins.emit()

func moving_sprite(delta):
	var wasd_pressed: bool = (
		Input.is_action_pressed("w")
		or Input.is_action_pressed("s_move")
		or Input.is_action_pressed("a")
		or Input.is_action_pressed("d")
	)
	if wasd_pressed and _sprite_key_undo_start.is_empty():
		for i in held_sprites:
			if i != null and is_instance_valid(i):
				_sprite_key_undo_start[i] = i.sprite_data.position
	elif not wasd_pressed and not _sprite_key_undo_start.is_empty():
		_commit_sprite_key_undo()

	for i in held_sprites:
		if i != null && is_instance_valid(i):
			if Input.is_action_pressed("w"):
				i.position.y -= 10 * delta
				i.sprite_data.position.y -= 10 * delta
				update_spins()
			elif Input.is_action_pressed("s_move"):
				i.position.y += 10 * delta
				i.sprite_data.position.y += 10 * delta
				update_spins()

			if Input.is_action_pressed("a"):
				i.position.x -= 10 * delta
				i.sprite_data.position.x -= 10 * delta
				update_spins()

			elif Input.is_action_pressed("d"):
				i.position.x += 10 * delta
				i.sprite_data.position.x += 10 * delta
				update_spins()

func update_spins():
	for i in held_sprites:
		if i != null && is_instance_valid(i):
			i.save_state(current_state)
			update_pos_spins.emit()

func _physics_process(_delta: float) -> void:
	mouse_delay()
	if Input.is_action_just_pressed("debug_rep"):
		print_orphan_nodes()

func mouse_delay():
	frame_counter += 1
	if frame_counter >= FRAME_INTERVAL:
		update_mouse_vel_pos.emit()
		frame_counter = 0

func update_camera_smoothing() -> void:
	if !is_instance_valid(camera): return
	camera.position_smoothing_enabled = Settings.theme_settings.floaty_panning
