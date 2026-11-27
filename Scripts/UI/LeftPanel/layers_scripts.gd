extends Node

signal sprite_info 

@export var layers_popup: PopupMenu 
@export var tree : Tree 
@export var layer_buttons : Node

var search_input: LineEdit = null
var _last_click_item: TreeItem = null
var _last_click_ms: int = 0
var _click_streak: int = 0
var _editing_item: TreeItem = null

@onready var popup_color: PopupPanel = get_node_or_null("%PopupColor")

func _ready() -> void:
	call_deferred("_setup_layer_search_bar")
	var root = tree.create_item()
	var test = tr("TR_MODEL")
	var text = "{0} ".format([test]) + str(0) 
	root.set_text(0, text)
	root.set_icon(0, preload("res://UI/Assets/FolderButton.png"))
	Global.new_file.connect(delete_layers)
	Global.remake_layers.connect(remake_layers)
	Global.update_layers.connect(update_layers)
	layers_popup.connect("id_pressed",choosing_layers_popup)
	if layers_popup != null and layers_popup.get_item_index(10) == -1:
		layers_popup.add_separator()
		layers_popup.add_item("Rename  (F2 / Triple-Click)", 10)
	tree.item_edited.connect(_on_layers_tree_item_edited)
	Global.deselect.connect(deselect_all)
	Global.update_layer_visib.connect(update_visib_buttons)
	Global.reparent_layers.connect(correct_rearrange)

func deselect_all():
	empty_sprites_array()

func choosing_layers_popup(id):
	var main = Global.main
	match id:
		0:
			main.load_sprites()
		1:  
			layer_buttons._on_folder_button_pressed()
		2:#replace
			main.replacing_sprite()
		3:#duplicate
			layer_buttons._on_duplicate_button_pressed()
		4:#Delete
			layer_buttons._on_delete_button_pressed()
		5:#add normal
			main.add_normal_sprite()
		6: #delete normal
			layer_buttons._on_del_normal_button_pressed()
		7: #Deselect
			Global.deselect.emit()
			tree.deselect_all()
		8:
			if Global.held_sprites.size() > 0:
				for i in Global.held_sprites:
					if i != null && is_instance_valid(i):
						pass
					else:
						return
					popup_color.position = get_viewport().get_mouse_position() + Vector2(0, popup_color.size.y / 2)
					popup_color.popup()
		9:
			SaveAndLoad.export_images(Global.held_sprites)
		10:
			if Global.held_sprites.size() > 0:
				var target_spr = Global.held_sprites[0]
				if target_spr != null and is_instance_valid(target_spr) and target_spr.treeitem != null and is_instance_valid(target_spr.treeitem):
					_start_inline_rename(target_spr.treeitem)

func update_layers(update_type : int, new_item = null, type : String = ""):
	match update_type:
		0:
			if new_item != null:
				add_new_layer_item(new_item, type)
	update_layers_count()

func add_new_layer_item(new_item, type, recolor = false, layer_color = Color.TRANSPARENT):
	var target_tree_parent: TreeItem = tree.get_root()
	var parent_sprite_obj = null
	if not recolor and new_item.parent_id != 0:
		for p in get_tree().get_nodes_in_group("Sprites"):
			if p != null and is_instance_valid(p) and p != new_item and p.sprite_id == new_item.parent_id and p.treeitem != null and is_instance_valid(p.treeitem):
				target_tree_parent = p.treeitem
				parent_sprite_obj = p
				break

	var new_layer_item : TreeItem = tree.create_item(target_tree_parent)
	new_layer_item.set_metadata(0,{
		sprite_object = new_item,
		parent = new_layer_item,
	})
	new_layer_item.set_icon_max_width(0,25)
	if type == "Sprite2D":
		if new_item.get_value("folder"):
			new_layer_item.set_icon(0,preload("res://UI/Assets/FolderButton.png"))
		else:
			ImageTrimmer.set_thumbnail(new_layer_item)
	elif type == "WiggleApp" or type == "Mesh" :
		ImageTrimmer.set_thumbnail(new_layer_item)
	
	elif type == "Comment":
		new_layer_item.set_icon(0,preload("res://UI/Assets/TextButton.png"))
		
	new_layer_item.set_text(0, new_item.sprite_name)
	new_layer_item.add_button(0, preload("res://UI/Assets/EyeButton.png"))
	if recolor && layer_color != Color.BLACK:
		new_layer_item.set_custom_bg_color(0, Color(layer_color.r, layer_color.g, layer_color.b, 0.45))
	new_item.treeitem = new_layer_item
	if not recolor:
		if parent_sprite_obj != null:
			target_tree_parent.collapsed = false
			parent_sprite_obj.is_collapsed = false
			correct_recolor()
		var anc: TreeItem = new_layer_item
		while anc != null and anc != tree.get_root():
			anc.visible = true
			if anc != new_layer_item:
				anc.collapsed = false
			anc = anc.get_parent()
		tree.scroll_to_item(new_layer_item)

func delete_layers():
	tree.clear()
	var root = tree.create_item()
	root.set_text(0, "Model")
	root.set_icon(0, preload("res://UI/Assets/FolderButton.png"))
	root.set_icon_max_width(0,25)
	await get_tree().process_frame
	update_layers_count()

func remake_layers(sprites : Array = get_tree().get_nodes_in_group("Sprites")):
	delete_layers()
	for i in sprites:
		add_new_layer_item(i, i.sprite_type, true, i.layer_color)
		
	correct_rearrange(sprites)
	update_visib_buttons()
	collapsing(sprites)
	update_layers_count()
	if search_input != null and not search_input.text.strip_edges().is_empty():
		_filter_layers_tree(search_input.text)

func update_layers_count():
	var test = tr("TR_MODEL")
	var text = "{0} ".format([test]) + str(get_tree().get_nodes_in_group("Sprites").size()) 
	var root = tree.get_root()
	root.set_text(0, text)

func correct_rearrange(sprites : Array = get_tree().get_nodes_in_group("Sprites")):
	for i in sprites:
		for l in sprites:
			if i.parent_id == l.sprite_id:
				var parent = i.treeitem.get_parent()
				parent.remove_child(i.treeitem)
				l.treeitem.add_child(i.treeitem)
	correct_recolor()

func update_visib_buttons():
	for i in get_tree().get_nodes_in_group("Sprites"):
		if i.treeitem:
			if i.get_value("visible"):
				i.treeitem.set_button(0,0, preload("res://UI/Assets/EyeButton.png"))
			elif not i.get_value("visible"):
				i.treeitem.set_button(0,0, preload("res://UI/Assets/EyeButton2.png"))

func collapsing(sprites):
	for i in sprites:
		if i.treeitem.get_children().size() > 0:
			i.treeitem.collapsed = i.is_collapsed

func _on_layers_tree_item_collapsed(item: TreeItem) -> void:
	if item.get_metadata(0) != null:
		item.get_metadata(0).sprite_object.is_collapsed = item.collapsed

func _on_layers_tree_empty_clicked(_click_position: Vector2, _mouse_button_index: int) -> void:
	if Global.held_sprite != null && is_instance_valid(Global.held_sprite):
		if Global.held_sprite.has_node("%Origin"):
			Global.held_sprite.get_node("%Origin").hide()
	Global.held_sprite = null
	tree.deselect_all()
	Global.deselect.emit()

func _on_layers_tree_button_clicked(item: TreeItem, column: int, id: int, _mouse_button_index: int) -> void:
	if id == 0 && column == 0:
		var spr = item.get_metadata(0).sprite_object
		var old_vis: bool = spr.get_value("visible")
		var new_vis: bool = not old_vis
		spr.sprite_data.visible = new_vis
		spr.visible = new_vis
		spr.save_state(Global.current_state)
		UndoRedoManager.push_data([{
			"node": spr,
			"sprite_id": spr.sprite_id,
			"action": "visible",
			"value": old_vis,
			"new_val": new_vis,
			"state": Global.current_state
		}])
		if spr.visible:
			item.set_button(column, id, preload("res://UI/Assets/EyeButton.png"))
		elif not spr.visible:
			item.set_button(column, id, preload("res://UI/Assets/EyeButton2.png"))

func _on_layers_tree_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2:
		if Global.held_sprites.size() > 0:
			var spr = Global.held_sprites[0]
			if spr != null and is_instance_valid(spr) and spr.treeitem != null and is_instance_valid(spr.treeitem):
				_start_inline_rename(spr.treeitem)
				tree.accept_event()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var local_pos := tree.get_local_mouse_position()
		var clicked_item: TreeItem = tree.get_item_at_position(local_pos)
		if clicked_item == null or clicked_item == tree.get_root() or local_pos.x > tree.size.x - 34.0:
			_last_click_item = null
			_click_streak = 0
		else:
			var now_ms := Time.get_ticks_msec()
			if clicked_item == _last_click_item and (now_ms - _last_click_ms) <= 650:
				_click_streak += 1
			else:
				_last_click_item = clicked_item
				_click_streak = 1
			_last_click_ms = now_ms
			if _click_streak >= 3:
				_click_streak = 0
				_last_click_item = null
				_start_inline_rename(clicked_item)
				tree.accept_event()
				return

	if event.is_action_pressed("rmb"):
		var clicked_item: TreeItem = tree.get_item_at_position(tree.get_local_mouse_position())
		if clicked_item == null or clicked_item == tree.get_root():
			tree.deselect_all()
			Global.held_sprites.clear()
			Global.deselect.emit()
		elif not clicked_item.is_selected(0):
			tree.deselect_all()
			clicked_item.select(0)
			var meta = clicked_item.get_metadata(0)
			var cleaned: Array[SpriteObject] = []
			if meta != null and meta is Dictionary and meta.has("sprite_object") and is_instance_valid(meta["sprite_object"]):
				cleaned.append(meta["sprite_object"])
			Global.held_sprites = cleaned
			if Global.held_sprites.size() > 0:
				Global.reinfo.emit()
		var rename_idx := layers_popup.get_item_index(10)
		if rename_idx != -1:
			layers_popup.set_item_disabled(rename_idx, Global.held_sprites.is_empty())
		layers_popup.popup(Rect2i(get_parent().get_global_mouse_position().x, get_parent().get_global_mouse_position().y, 100, 100))


func _start_inline_rename(item: TreeItem) -> void:
	if item == null or not is_instance_valid(item) or item == tree.get_root():
		return
	var meta = item.get_metadata(0)
	if meta == null or not (meta is Dictionary) or not meta.has("sprite_object"):
		return
	_editing_item = item
	tree.deselect_all()
	item.select(0)
	call_deferred("_deferred_edit_tree_item", item)


func _deferred_edit_tree_item(item: TreeItem) -> void:
	if item == null or not is_instance_valid(item):
		return
	item.set_editable(0, true)
	item.select(0)
	tree.edit_selected(true)


func _on_layers_tree_item_edited() -> void:
	var item: TreeItem = tree.get_edited()
	if item == null:
		item = _editing_item
	_editing_item = null
	if item == null or not is_instance_valid(item):
		return
	item.set_editable(0, false)
	var meta = item.get_metadata(0)
	if meta == null or not (meta is Dictionary) or not meta.has("sprite_object"):
		return
	var spr = meta["sprite_object"]
	if spr == null or not is_instance_valid(spr):
		return
	var new_name := item.get_text(0).strip_edges()
	if new_name.is_empty() or new_name == spr.sprite_name:
		item.set_text(0, spr.sprite_name)
		return
	UndoRedoManager.push_scene_snapshot()
	spr.sprite_name = new_name
	item.set_text(0, new_name)
	spr.save_state(Global.current_state)
	Global.mark_dirty()
	Global.reinfo.emit()

func _on_layers_tree_multi_selected(item: TreeItem, _column: int, selected: bool) -> void:
	call_deferred("select_items", item, _column, selected)

func select_items(_item: TreeItem, _column: int, _selected: bool):
	var cleaned_array : Array[SpriteObject] = []
	for i in get_tree().get_nodes_in_group("Sprites"):
		if i.treeitem.is_selected(0):
			cleaned_array.append(i)
		
	Global.held_sprites = cleaned_array
	
	if Global.held_sprites.size() > 0:
		Global.reinfo.emit()
	else:
		Global.deselect.emit()

func empty_sprites_array():
	tree.deselect_all()
	Global.held_sprites.clear()

func _on_layer_color_color_changed(color: Color) -> void:
	for i in Global.held_sprites:
		if i != null && is_instance_valid(i):
			i.layer_color = color
			if color == Color.BLACK:
				i.treeitem.set_custom_bg_color(0,Color.TRANSPARENT)
			else:
				i.treeitem.set_custom_bg_color(0,Color(color.r, color.g, color.b, 0.45))
			correct_recolor()

func correct_recolor():
	var root = tree.get_root()
	if root == null:
		return

	var root_items = tree.get_all_layeritems(root, false)
	for item in root_items:
		recolor_recursive(item, Color.BLACK, false)

func recolor_recursive(item: TreeItem, inherited_color: Color, is_inherited: bool):
	var meta = item.get_metadata(0)
	if meta == null or !meta.has("sprite_object"):
		return

	var sprite = meta.sprite_object
	if sprite == null:
		return

	var current_color = sprite.layer_color
	var use_color = current_color
	var use_inherited = is_inherited

	if current_color == Color.BLACK:
		use_color = inherited_color
		use_inherited = true
	else:
		use_inherited = false

	# Set color
	if use_color != Color.BLACK:
		var alpha = 0.35 if use_inherited else 0.45
		item.set_custom_bg_color(0, Color(use_color.r, use_color.g, use_color.b, alpha))
	else:
		item.set_custom_bg_color(0, Color.TRANSPARENT)

	# Recurse into children
	var child = item.get_first_child()
	while child:
		recolor_recursive(child, use_color, use_inherited)
		child = child.get_next()

func _setup_layer_search_bar() -> void:
	if search_input != null:
		return
	var layers_container: PanelContainer = get_parent() as PanelContainer
	if layers_container == null:
		return
	var margin_node: Control = layers_container.get_node_or_null("MarginContainer") as Control
	if margin_node == null:
		return
	var inner_vbox := VBoxContainer.new()
	inner_vbox.name = "LayersInnerVBox"
	inner_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner_vbox.add_theme_constant_override("separation", 4)

	var hbox := HBoxContainer.new()
	hbox.custom_minimum_size = Vector2(0, 28)
	hbox.add_theme_constant_override("separation", 3)

	search_input = LineEdit.new()
	search_input.placeholder_text = "Search sprites..."
	search_input.clear_button_enabled = true
	search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_input.text_changed.connect(_filter_layers_tree)
	hbox.add_child(search_input)

	var expand_btn := Button.new()
	expand_btn.text = "+"
	expand_btn.custom_minimum_size = Vector2(26, 26)
	expand_btn.focus_mode = Control.FOCUS_NONE
	expand_btn.tooltip_text = "Expand all folders"
	expand_btn.pressed.connect(func(): _set_all_collapsed(false))
	hbox.add_child(expand_btn)

	var collapse_btn := Button.new()
	collapse_btn.text = "-"
	collapse_btn.custom_minimum_size = Vector2(26, 26)
	collapse_btn.focus_mode = Control.FOCUS_NONE
	collapse_btn.tooltip_text = "Collapse all folders"
	collapse_btn.pressed.connect(func(): _set_all_collapsed(true))
	hbox.add_child(collapse_btn)

	layers_container.remove_child(margin_node)
	margin_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin_node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner_vbox.add_child(hbox)
	inner_vbox.add_child(margin_node)
	layers_container.add_child(inner_vbox)

func _set_all_collapsed(should_collapse: bool) -> void:
	var root := tree.get_root()
	if root == null:
		return
	var child := root.get_first_child()
	while child:
		_set_collapsed_recursive(child, should_collapse)
		child = child.get_next()

func _set_collapsed_recursive(item: TreeItem, should_collapse: bool) -> void:
	if item.get_child_count() > 0:
		item.collapsed = should_collapse
		var meta = item.get_metadata(0)
		if meta != null and meta is Dictionary and meta.has("sprite_object"):
			meta["sprite_object"].is_collapsed = should_collapse
	var child := item.get_first_child()
	while child:
		_set_collapsed_recursive(child, should_collapse)
		child = child.get_next()

func _filter_layers_tree(query: String) -> void:
	var root := tree.get_root()
	if root == null:
		return
	var q := query.strip_edges().to_lower()
	var child := root.get_first_child()
	while child:
		_filter_item_recursive(child, q)
		child = child.get_next()

func _filter_item_recursive(item: TreeItem, q: String) -> bool:
	var child_match := false
	var child := item.get_first_child()
	while child:
		if _filter_item_recursive(child, q):
			child_match = true
		child = child.get_next()

	if q.is_empty():
		item.visible = true
		var meta = item.get_metadata(0)
		if item.get_child_count() > 0 and meta != null and meta is Dictionary and meta.has("sprite_object"):
			item.collapsed = meta["sprite_object"].is_collapsed
		return true

	var self_match := q in item.get_text(0).to_lower()
	var is_vis := self_match or child_match
	item.visible = is_vis
	if child_match:
		item.collapsed = false
	return is_vis
