extends Node

var sprite_selected : bool = false
var should_change : bool = false


func _ready() -> void:
	Global.reinfo.connect(enable)
	Global.deselect.connect(nullfy)
	nullfy()

func enable():
	nullfy()
	sprite_selected = false
	for i in Global.held_sprites:
		if i == null or !is_instance_valid(i): continue
		if i.sprite_type == "WiggleApp" && !sprite_selected:
			%AutoWagCheck.disabled = false
			%SyncAppendage.disabled = false
			%TextureModeOption.disabled = false
			%AnchorSprite.disabled = false
			
		else:
			sprite_selected = true
			nullfy()
	
	set_data()

func nullfy():
	%AutoWagCheck.disabled = true
	%TextureModeOption.disabled = true
	%AnchorSprite.disabled = true
	%SyncAppendage.disabled = true

func set_data():
	should_change = false
	if !sprite_selected:
		for i in Global.held_sprites:
			if i == null or !is_instance_valid(i): continue
			if i.sprite_type == "WiggleApp":
				get_parent().show()
				%AutoWagCheck.button_pressed = i.get_value("auto_wag")
				
				populate_anchor_data()
				match i.get_value("tile"):
					1:
						%TextureModeOption.select(1)
					2:
						%TextureModeOption.select(0)
	else:
		get_parent().hide()
	
	should_change = true

func _on_auto_wag_check_toggled(toggled_on):
	if should_change:
		var undo_redo_data: Array = []
		for i in Global.held_sprites:
			if i == null or !is_instance_valid(i): continue
			var old_val = i.sprite_data.auto_wag
			i.sprite_data.auto_wag = toggled_on
			if toggled_on:
				%AutoWagSettings.show()
				%WiggleAppsCurveBSlider.hide()
			if !toggled_on:
				i.get_node("%Sprite2D").curvature = i.get_value("wiggle_curve")
				%AutoWagSettings.hide()
				%WiggleAppsCurveBSlider.show()
			
			StateButton.multi_edit(toggled_on, "auto_wag", i, i.states)
			i.save_state(Global.current_state)
			undo_redo_data.append({node = i, sprite_id = i.sprite_id, action = "auto_wag", state = Global.current_state, value = old_val, new_val = toggled_on})
		if not undo_redo_data.is_empty():
			UndoRedoManager.push_data(undo_redo_data)

func _on_texture_mode_option_item_selected(index: int) -> void:
	if !should_change: return
	var undo_redo_data: Array = []
	match index:
		0:
			for i in Global.held_sprites:
				if i == null or !is_instance_valid(i): continue
				var old_val = i.sprite_data.tile
				i.sprite_data.tile = 2
				StateButton.multi_edit(2, "tile", i, i.states)
				i.get_node("%Sprite2D").texture_mode = 2
				i.get_node("%Sprite2D").texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
				i.save_state(Global.current_state)
				undo_redo_data.append({node = i, sprite_id = i.sprite_id, action = "tile", state = Global.current_state, value = old_val, new_val = 2})
		1:
			for i in Global.held_sprites:
				if i == null or !is_instance_valid(i): continue
				var old_val = i.sprite_data.tile
				i.sprite_data.tile = 1
				StateButton.multi_edit(1, "tile", i, i.states)
				i.get_node("%Sprite2D").texture_mode = 1
				i.get_node("%Sprite2D").texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
				i.save_state(Global.current_state)
				undo_redo_data.append({node = i, sprite_id = i.sprite_id, action = "tile", state = Global.current_state, value = old_val, new_val = 1})
	if not undo_redo_data.is_empty():
		UndoRedoManager.push_data(undo_redo_data)

func populate_anchor_data():
	%AnchorSprite.clear()
	%AnchorSprite.add_item("None")
	
	var ind = 1
	for i in get_tree().get_nodes_in_group("Sprites"):
		%AnchorSprite.add_item(i.sprite_name)
		%AnchorSprite.set_item_metadata(ind, i)
		if Global.held_sprites[0].get_value("anchor_id") == i.sprite_id:
			%AnchorSprite.select(ind)
			
		ind += 1
	
	%SyncAppendage.clear()
	%SyncAppendage.add_item("None")
	
	ind = 1
	for i in get_tree().get_nodes_in_group("Sprites"):
		if i.get_node("%Sprite2D") is WigglyAppendage2D:
			%SyncAppendage.add_item(i.sprite_name)
			%SyncAppendage.set_item_metadata(ind, i)
			if Global.held_sprites[0].get_value("sync_appendage") == i.sprite_id:
				%SyncAppendage.select(ind)
				
			ind += 1

func _on_anchor_sprite_item_selected(index: int) -> void:
	if !should_change:
		return
	var undo_redo_data: Array = []
	for i in Global.held_sprites:
		if i == null or !is_instance_valid(i): continue
		var old_val = i.sprite_data.anchor_id
		var new_val = null if index == 0 else %AnchorSprite.get_item_metadata(index).sprite_id
		i.sprite_data.anchor_id = new_val
		StateButton.multi_edit(i.sprite_data.anchor_id, "anchor_id", i, i.states)
		i.get_node("%Sprite2D").anchor_target = null if index == 0 else %AnchorSprite.get_item_metadata(index).get_node("%Sprite2D")
		i.save_state(Global.current_state)
		undo_redo_data.append({node = i, sprite_id = i.sprite_id, action = "anchor_id", state = Global.current_state, value = old_val, new_val = new_val})
	if not undo_redo_data.is_empty():
		UndoRedoManager.push_data(undo_redo_data)

func _on_sync_appendage_item_selected(index: int) -> void:
	if !should_change:
		return
	var undo_redo_data: Array = []
	for i in Global.held_sprites:
		if i == null or !is_instance_valid(i): continue
		var old_val = i.sprite_data.sync_appendage
		var new_val = null if index == 0 else %SyncAppendage.get_item_metadata(index).sprite_id
		i.sprite_data.sync_appendage = new_val
		StateButton.multi_edit(i.sprite_data.sync_appendage, "sync_appendage", i, i.states)
		i.get_node("%Sprite2D").sync_appendage = null if index == 0 else %SyncAppendage.get_item_metadata(index).get_node("%Sprite2D")
		i.save_state(Global.current_state)
		undo_redo_data.append({node = i, sprite_id = i.sprite_id, action = "sync_appendage", state = Global.current_state, value = old_val, new_val = new_val})
	if not undo_redo_data.is_empty():
		UndoRedoManager.push_data(undo_redo_data)
