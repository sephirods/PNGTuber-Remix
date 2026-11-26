extends Node

var sprite_obj = preload("res://Misc/SpriteObject/sprite_object.tscn")
var comment_obj = preload("res://Misc/CommentObject/comment_object.tscn")
var mesh_obj = preload("res://Misc/MeshObject/mesh_object.tscn")
var append_obj = preload("res://Misc/AppendageObject/Appendage_object.tscn")

var has_folder : bool = false

@onready var layer_popup: PopupMenu = get_node_or_null("%LayerPopup")
@onready var replace_button: Button = get_node_or_null("%ReplaceButton")
@onready var duplicate_button: Button = get_node_or_null("%DuplicateButton")
@onready var delete_button: Button = get_node_or_null("%DeleteButton")
@onready var add_normal_button: Button = get_node_or_null("%AddNormalButton")
@onready var del_normal_button: Button = get_node_or_null("%DelNormalButton")
@onready var rotate_image_btn: Button = get_node_or_null("%RotateImage")
@onready var flip_h_btn: Button = get_node_or_null("%FlipH")
@onready var flip_v_btn: Button = get_node_or_null("%FlipV")
@onready var unlink_button: Button = get_node_or_null("%UnlinkButton")
@onready var layers_tree_ref: Tree = get_node_or_null("%LayersTree")

func _ready() -> void:
	Settings.theme_changed.connect(change_theme)
	Global.theme_update.connect(func(new_theme):
		if layer_popup != null and is_instance_valid(layer_popup):
			layer_popup.theme = new_theme
	)
	if layer_popup != null and is_instance_valid(layer_popup):
		layer_popup.theme = Settings.current_theme
	Global.deselect.connect(nullfy)
	Global.reinfo.connect(enable)
	nullfy()

func change_theme(index):
	if layer_popup != null and is_instance_valid(layer_popup):
		layer_popup.theme = Settings.current_theme

func nullfy():
	replace_button.disabled = true
	duplicate_button.disabled = true
	delete_button.disabled = true
	add_normal_button.disabled = true
	del_normal_button.disabled = true
	rotate_image_btn.disabled = true
	flip_h_btn.disabled = true
	flip_v_btn.disabled = true
	unlink_button.disabled = true

func enable():
	duplicate_button.disabled = false
	delete_button.disabled = false
	unlink_button.disabled = false
	rotate_image_btn.disabled = true
	flip_h_btn.disabled = true
	flip_v_btn.disabled = true
	
	has_folder = false
	for i in Global.held_sprites:
		if i.get_value("folder") or Global.held_sprites.size() > 1:
			add_normal_button.disabled = true
			del_normal_button.disabled = true
			replace_button.disabled = true
			has_folder = true
		elif !i.get_value("folder") && !has_folder:
			add_normal_button.disabled = false
			del_normal_button.disabled = false
			replace_button.disabled = false
		else:
			add_normal_button.disabled = false
			del_normal_button.disabled = false
			replace_button.disabled = false
		
		if i.get_value("folder") or has_folder:
			rotate_image_btn.disabled = true
			flip_h_btn.disabled = true
			flip_v_btn.disabled = true
			continue
		else:
			if i.referenced_data != null:
				if (i.referenced_data.is_apng or i.referenced_data.img_animated):
					rotate_image_btn.disabled = true
					flip_h_btn.disabled = true
					flip_v_btn.disabled = true
				else:
					rotate_image_btn.disabled = false
					flip_h_btn.disabled = false
					flip_v_btn.disabled = false

func _on_delete_button_pressed():
	if not Global.held_sprites.is_empty():
		UndoRedoManager.push_scene_snapshot()
	for i in Global.held_sprites:
		if i != null && is_instance_valid(i):
			if InputMap.has_action(i.disappear_keys):
				InputMap.erase_action(i.disappear_keys)
			if InputMap.has_action(str(i.sprite_id)):
				InputMap.erase_action(str(i.sprite_id))
			i.treeitem.free()
			i.free()
	Global.deselect.emit()
	Global.mark_dirty()
	Global.update_layers.emit(1)

func _on_duplicate_button_pressed():
	if Global.held_sprites.is_empty():
		return
	UndoRedoManager.push_scene_snapshot()
	var sprites = []
	var id_map = {}
	for sprite in Global.held_sprites:
		if sprite != null and is_instance_valid(sprite):
			var base = duplicate_single(sprite, id_map)
			sprites.append(base)
			var layers = layers_tree_ref.get_all_layeritems_with_parent(sprite.treeitem, true)
			for layer in layers:
				var t = layer.child.get_metadata(0).sprite_object
				var child = duplicate_child(base, t, id_map)
				sprites.append(child)
	if sprites.is_empty():
		return
	await get_tree().physics_frame
	Global.get_sprite_states(Global.current_state)
	Global.reparent_layers.emit(sprites)
	Global.reparent_objects.emit(sprites)

func duplicate_single(sprite, id_map):
	var obj = instantiate_by_type(sprite.sprite_type)
	copy_transform(sprite, obj)
	copy_images(sprite, obj)
	copy_common(sprite, obj)
	finalize_duplicate(sprite, obj, id_map)
	return obj

func duplicate_child(parent, t, id_map):
	var obj = instantiate_by_type(t.sprite_type)
	copy_transform(t, obj)
	copy_images(t, obj)
	copy_common(t, obj)
	finalize_child_duplicate(parent, t, obj, id_map)
	return obj

func instantiate_by_type(type):
	if type == "WiggleApp":
		return append_obj.instantiate()
	if type == "Comment":
		return comment_obj.instantiate()
	if type == "Mesh":
		return mesh_obj.instantiate()
	return sprite_obj.instantiate()

func copy_transform(src, dst):
	if src.sprite_type != "Comment" or src.sprite_type != "Mesh":
		dst.rotated = src.rotated
		dst.flipped_h = src.flipped_h
		dst.flipped_v = src.flipped_v
	if src.sprite_type == "Mesh":
		duplicate_mesh_data(src.get_node("%Sprite2D"), dst.get_node("%Sprite2D"))
	dst.position = src.position
	dst.scale = src.scale
	dst.sprite_data.scale = src.scale

func duplicate_mesh_data(src: CustomMesh, dst: CustomMesh) -> void:
	dst.original_vertices = src.original_vertices.duplicate()
	dst.base_vertices = src.base_vertices.duplicate()
	dst.deformed_vertices = src.deformed_vertices.duplicate()
	dst.internal_vertices = src.internal_vertices.duplicate()
	dst.triangles = src.triangles.duplicate()
	dst.get_layers().clear()
	for i in src.get_layers().size():
		dst.add_deform_layer()
		var layer = dst.get_layer(i)
		layer.bottom_left = src.get_layer(i).bottom_left.duplicate()
		layer.bottom_middle = src.get_layer(i).bottom_middle.duplicate()
		layer.bottom_right = src.get_layer(i).bottom_right.duplicate()
		
		layer.middle_left = src.get_layer(i).middle_left.duplicate()
		layer.middle_right = src.get_layer(i).middle_right.duplicate()
		layer.center = src.get_layer(i).center.duplicate()
	
		layer.top_left = src.get_layer(i).top_left.duplicate()
		layer.top_middle = src.get_layer(i).top_middle.duplicate()
		layer.top_right = src.get_layer(i).top_right.duplicate()
		
		layer.damping = src.get_layer(i).damping
		layer.stiffness = src.get_layer(i).stiffness
		layer.mass = src.get_layer(i).mass
		
		layer.sine_speed = src.get_layer(i).sine_speed
		layer.sine_amplitude = src.get_layer(i).sine_amplitude
		layer.noise_scale = src.get_layer(i).noise_scale
		layer.noise_speed = src.get_layer(i).noise_speed
		
	
	dst.texture = src.texture

func copy_images(src, dst):
	dst.used_image_id = src.used_image_id
	dst.used_image_id_normal = src.used_image_id_normal
	dst.referenced_data = src.referenced_data
	dst.referenced_data_normal = src.referenced_data_normal
	if src.sprite_type != "Comment" or src.sprite_type != "Mesh":
		if !src.get_value("folder"):
			var canv = CanvasTexture.new()
			var diff = ImageTextureLoaderManager.check_flips(dst.referenced_data.runtime_texture, dst)
			canv.diffuse_texture = diff
			if dst.used_image_id_normal != 0:
				var norm = ImageTextureLoaderManager.check_flips(dst.referenced_data_normal.runtime_texture, dst)
				canv.normal_texture = norm
			dst.get_node("%Sprite2D").texture = canv
		else:
			var canv = CanvasTexture.new()
			canv.diffuse_texture = Global.folder_texture
			dst.get_node("%Sprite2D").texture = canv

func copy_common(src, dst):
	dst.sprite_name = "Duplicate" + src.sprite_name
	if src.get_value("folder"):
		dst.sprite_data.folder = true
	dst.sprite_data = src.sprite_data.duplicate(true)
	dst.states = src.states.duplicate(true)
	dst.saved_keys = src.saved_keys.duplicate(true)
	dst.should_disappear = src.should_disappear
	dst.show_only = src.show_only
	dst.target_ik = src.target_ik
	dst.hold_to_show = src.hold_to_show
	dst.is_asset = src.is_asset
	dst.saved_event = src.saved_event
	dst.was_active_before = src.was_active_before
	dst.visible = dst.was_active_before
	dst.is_collapsed = src.is_collapsed
	dst.played_once = src.played_once
	dst.layer_color = src.layer_color
	Global.sprite_container.add_child(dst)
	dst.sprite_type = src.sprite_type
	if src.sprite_type != "Comment" or src.sprite_type != "Mesh":
		dst.get_node("%Grab").anchors_preset = Control.LayoutPreset.PRESET_FULL_RECT
	Global.update_layers.emit(0, dst, dst.sprite_type)
	dst.get_state(Global.current_state)
	if dst.sprite_type == "WiggleApp":
		dst.update_wiggle_parts()
	if dst.sprite_type == "Mesh":
		dst.get_node("%Sprite2D").interpolated_vertices.clear()
		dst.get_node("%Sprite2D").sync_deformation_arrays() 
		dst.get_node("%MeshEditor").queue_redraw()
		dst.get_node("%Sprite2D").queue_redraw()

func finalize_duplicate(src, obj, id_map):
	obj.sprite_id = randi()
	id_map[src.sprite_id] = obj.sprite_id
	obj.parent_id = src.parent_id

func finalize_child_duplicate(parent, t, obj, id_map):
	obj.sprite_id = randi()
	id_map[t.sprite_id] = obj.sprite_id
	if t.parent_id in id_map:
		obj.parent_id = id_map[t.parent_id]
	else:
		obj.parent_id = parent.sprite_id
	obj.global_position = t.global_position

func _on_replace_button_pressed():
	Global.main.replacing_sprite()

func _on_add_sprite_button_pressed():
	Global.main.load_sprites()

func _on_folder_button_pressed():
	UndoRedoManager.push_scene_snapshot()
	var sprte_obj = sprite_obj.instantiate()
	Global.sprite_container.add_child(sprte_obj)
	var canv = CanvasTexture.new()
	canv.diffuse_texture = Global.folder_texture
	sprte_obj.get_node("%Sprite2D").texture = canv
	sprte_obj.sprite_name = str("Folder")
	sprte_obj.sprite_data.folder = true
	sprte_obj.sprite_id = sprte_obj.get_instance_id()
	sprte_obj.disappear_keys = str(sprte_obj.sprite_id) + "Disappear"
	Global.attach_new_sprite_to_parent(sprte_obj, Global.get_selected_parent_sprite())
	var states = get_tree().get_nodes_in_group("StateButtons").size()
	for i in states:
		sprte_obj.states.append(sprte_obj.sprite_data.duplicate(true))
	sprte_obj.save_state(Global.current_state)
	Global.update_layers.emit(0, sprte_obj, "Sprite2D")
	Global.mark_dirty()

func _on_add_normal_button_pressed():
	Global.main.add_normal_sprite()

func _on_del_normal_button_pressed():
	if not Global.held_sprites.is_empty():
		UndoRedoManager.push_scene_snapshot()
	for sprite in Global.held_sprites:
		if sprite != null && is_instance_valid(sprite):
			if not sprite.get_value("folder"):
				sprite.used_image_id_normal = 0
				sprite.referenced_data_normal = null
				sprite.get_node("%Sprite2D").texture.normal_texture = null
				Global.reinfo.emit()

func _on_add_appendage_pressed() -> void:
	Global.main.load_append_sprites()

func _on_flip_h_pressed() -> void:
	if Global.held_sprites.is_empty():
		return
	var obj = Global.held_sprites[0]
	if ImageTextureLoaderManager.check_valid(obj, obj.referenced_data):
		UndoRedoManager.push_scene_snapshot()
		print("d")
		obj.flipped_h = !obj.flipped_h
		print(obj.flipped_h)
		check_flips(obj)
		ImageTrimmer.set_thumbnail(Global.held_sprites[0].treeitem)
		Global.reinfo.emit()
	else:
		return

func _on_flip_v_pressed() -> void:
	if Global.held_sprites.is_empty():
		return
	var obj = Global.held_sprites[0]
	if ImageTextureLoaderManager.check_valid(obj, obj.referenced_data):
		UndoRedoManager.push_scene_snapshot()
		obj.flipped_v = !obj.flipped_v
		check_flips(obj)
		ImageTrimmer.set_thumbnail(Global.held_sprites[0].treeitem)
		Global.reinfo.emit()
	else:
		return

func _on_rotate_image_pressed() -> void:
	if Global.held_sprites.is_empty():
		return
	var obj = Global.held_sprites[0]
	if ImageTextureLoaderManager.check_valid(obj, obj.referenced_data):
		UndoRedoManager.push_scene_snapshot()
		obj.rotated = wrap(obj.rotated + 1, 0, 4)
		check_flips(obj)
		ImageTrimmer.set_thumbnail(Global.held_sprites[0].treeitem)
		Global.reinfo.emit()
	else:
		return

func _on_unlink_button_pressed() -> void:
	var has_unlinked : bool = false
	var pushed_snap := false
	for sprite in Global.held_sprites:
		if sprite != null and is_instance_valid(sprite):
			if sprite.get_parent() == Global.sprite_container or sprite.parent_id == 0:
				continue
			else:
				if not pushed_snap:
					UndoRedoManager.push_scene_snapshot()
					pushed_snap = true
				has_unlinked = true
				var og_pos = sprite.global_position
				sprite.get_parent().remove_child(sprite)
				sprite.parent_id = 0
				Global.sprite_container.add_child(sprite)
				await get_tree().physics_frame
				sprite.global_position = og_pos
				sprite.sprite_data.position = sprite.position
				sprite.save_state(Global.current_state)
	if has_unlinked:
		Global.remake_layers.emit()

func check_flips(obj):
	var sprite = obj.get_node("%Sprite2D")
	var diffused = ImageTextureLoaderManager.check_flips(obj.referenced_data.runtime_texture,obj )
	if sprite is CustomMesh:
		sprite.texture = diffused
	else:
		sprite.texture.diffuse_texture = diffused
	if obj.used_image_id_normal != 0:
		var normal = ImageTextureLoaderManager.check_flips(obj.referenced_data_normal.runtime_texture, obj)
		sprite.texture.normal_texture = normal


func _on_comments_button_pressed() -> void:
	UndoRedoManager.push_scene_snapshot()
	var sprte_obj = comment_obj.instantiate()
	Global.sprite_container.add_child(sprte_obj)
	sprte_obj.sprite_type = "Comment"
	sprte_obj.sprite_name = str("CommentBlock")
	sprte_obj.sprite_data.folder = true
	sprte_obj.sprite_id = sprte_obj.get_instance_id()
	sprte_obj.disappear_keys = str(sprte_obj.sprite_id) + "Disappear"
	Global.attach_new_sprite_to_parent(sprte_obj, Global.get_selected_parent_sprite())
	var states = get_tree().get_nodes_in_group("StateButtons").size()
	for i in states:
		sprte_obj.states.append(sprte_obj.sprite_data.duplicate(true))
	sprte_obj.save_state(Global.current_state)
	Global.update_layers.emit(0, sprte_obj, "Comment")
	Global.mark_dirty()


func _on_mesh_button_pressed() -> void:
	UndoRedoManager.push_scene_snapshot()
	var sprte_obj = mesh_obj.instantiate()
	Global.sprite_container.add_child(sprte_obj)
	sprte_obj.sprite_type = "Mesh"
	sprte_obj.sprite_name = str("Mesh")
	sprte_obj.sprite_id = sprte_obj.get_instance_id()
	sprte_obj.disappear_keys = str(sprte_obj.sprite_id) + "Disappear"
	Global.attach_new_sprite_to_parent(sprte_obj, Global.get_selected_parent_sprite())
	var states = get_tree().get_nodes_in_group("StateButtons").size()
	for i in states:
		sprte_obj.states.append(sprte_obj.sprite_data.duplicate(true))
	sprte_obj.save_state(Global.current_state)
	Global.update_layers.emit(0, sprte_obj, "Mesh")
	Global.mark_dirty()
