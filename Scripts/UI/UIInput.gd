extends Node

var should_change: bool = false


func _ui_node(node_name: String) -> Node:
	var n := get_node_or_null("%" + node_name)
	if n != null and is_instance_valid(n):
		return n
	if get_parent() != null:
		n = get_parent().find_child(node_name, true, false)
	return n


func _ready() -> void:
	Global.reinfo.connect(reinfo)
	Global.deselect.connect(held_sprite_is_null)
	Global.show_model_warning.connect(show_model_warning)
	Global.dev_mode.connect(check_dev_mode)

	await get_tree().current_scene.ready
	held_sprite_is_null()

	var influ_rad := _ui_node("InfluRad") as SpinBox
	var influ_str := _ui_node("InfluStrength") as SpinBox
	if influ_rad != null:
		influ_rad.value = MeshEditor.influence_radius
		influ_rad.get_line_edit().add_theme_font_size_override("placeholder", 12)
	if influ_str != null:
		influ_str.value = MeshEditor.influence_strength
		influ_str.get_line_edit().add_theme_font_size_override("placeholder", 12)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		if _has_valid_held_sprite():
			held_sprite_is_true()
		else:
			held_sprite_is_null()


func check_dev_mode(_check: bool = false) -> void:
	pass
	# %Inspector.set_tab_hidden(7, !_check)


func show_model_warning(_warn: bool) -> void:
	var warn_node := _ui_node("ModelSizeWarning")
	if warn_node != null:
		warn_node.visible = _warn


#region Update Slider info
func _has_valid_held_sprite() -> bool:
	for i in Global.held_sprites:
		if i != null and is_instance_valid(i):
			return true
	return false


func held_sprite_is_null() -> void:
	var sp_id := _ui_node("SpriteID") as Label
	var par_id := _ui_node("ParentID") as Label
	var name_ed := _ui_node("Name") as LineEdit
	var adv_lip := _ui_node("AdvancedLipSync") as BaseButton
	if sp_id != null:
		sp_id.text = "%s %d" % [tr("TR_SPRITE_ID_LABEL"), 0]
	if par_id != null:
		par_id.text = "%s %d" % [tr("TR_PARENT_ID_LABEL"), 0]
	if name_ed != null:
		name_ed.editable = false
		name_ed.text = ""
	if adv_lip != null:
		adv_lip.disabled = true


func held_sprite_is_true() -> void:
	var sp_id := _ui_node("SpriteID") as Label
	var par_id := _ui_node("ParentID") as Label
	var name_ed := _ui_node("Name") as LineEdit
	var adv_lip := _ui_node("AdvancedLipSync") as BaseButton
	if name_ed != null:
		name_ed.editable = true
	if adv_lip != null:
		adv_lip.disabled = true

	for i in Global.held_sprites:
		if i != null and is_instance_valid(i):
			if i.sprite_type == "Sprite2D" and adv_lip != null:
				adv_lip.disabled = false

			if sp_id != null:
				sp_id.text = "%s %d" % [tr("TR_SPRITE_ID_LABEL"), int(i.sprite_id)]
			if par_id != null:
				par_id.text = "%s %d" % [tr("TR_PARENT_ID_LABEL"), int(i.parent_id)]


func reinfo() -> void:
	held_sprite_is_null()
	should_change = false

	var name_ed := _ui_node("Name") as LineEdit
	var adv_lip := _ui_node("AdvancedLipSync") as BaseButton
	var chain_tgt := _ui_node("ChainTarget") as OptionButton

	for i in Global.held_sprites:
		if i != null and is_instance_valid(i):
			if name_ed != null:
				name_ed.text = i.sprite_name
			if i.sprite_type == "Sprite2D" and adv_lip != null:
				adv_lip.button_pressed = i.get_value("advanced_lipsync")

	if _has_valid_held_sprite():
		held_sprite_is_true()

	if chain_tgt != null:
		chain_tgt.clear()
		chain_tgt.add_item("None")
		chain_tgt.select(0)

		var sp = null
		if Global.held_sprites.size() > 0:
			sp = Global.held_sprites[0]

		var index: int = 1
		for i in get_tree().get_nodes_in_group("Sprites"):
			chain_tgt.add_item(i.sprite_name)
			chain_tgt.set_item_metadata(index, i)

			if sp != null and is_instance_valid(sp):
				if sp.target_ik != null and is_instance_valid(sp.target_ik):
					if i == sp.target_ik:
						chain_tgt.select(index)

			index += 1

	should_change = true


func _apply_inspector_rename(new_text: String) -> void:
	if Global.held_sprites.is_empty():
		return
	var trimmed := new_text.strip_edges()
	var name_ed := _ui_node("Name") as LineEdit
	if trimmed.is_empty():
		var first = Global.held_sprites[0]
		if first != null and is_instance_valid(first) and name_ed != null:
			name_ed.text = first.sprite_name
		return
	if Global.held_sprites.size() == 1:
		var first = Global.held_sprites[0]
		if first != null and is_instance_valid(first) and first.sprite_name == trimmed:
			return

	UndoRedoManager.push_scene_snapshot()
	if Global.held_sprites.size() <= 1:
		var s = Global.held_sprites[0]
		if s != null and is_instance_valid(s):
			if s.treeitem != null and is_instance_valid(s.treeitem):
				s.treeitem.set_text(0, trimmed)
			s.sprite_name = trimmed
			s.save_state(Global.current_state)
	else:
		for i in Global.held_sprites.size():
			var s = Global.held_sprites[i]
			if s != null and is_instance_valid(s):
				var label := trimmed + str(i + 1)
				if s.treeitem != null and is_instance_valid(s.treeitem):
					s.treeitem.set_text(0, label)
				s.sprite_name = label
				s.save_state(Global.current_state)
	Global.mark_dirty()


func _on_name_text_submitted(new_text) -> void:
	_apply_inspector_rename(str(new_text))
	Global.spinbox_held = false
	var name_ed := _ui_node("Name") as LineEdit
	if name_ed != null:
		name_ed.release_focus()
#endregion


#region Advanced-LipSync
func _on_advanced_lip_sync_toggled(toggled_on) -> void:
	if should_change:
		for i in Global.held_sprites:
			if i != null and is_instance_valid(i):
				if i.sprite_type == "Sprite2D":
					i.sprite_data.advanced_lipsync = toggled_on
					i.sprite_data.animation_speed = 1

					if toggled_on:
						i.get_node("%Sprite2D").hframes = 6
					else:
						i.get_node("%Sprite2D").hframes = 1

					i.advanced_lipsyc()
					i.get_node("%Sprite2D/Grab").anchors_preset = Control.LayoutPreset.PRESET_FULL_RECT
					i.save_state(Global.current_state)
					Global.reinfo.emit()


func _on_advanced_lip_sync_mouse_entered() -> void:
	%AdvancedLipSyncLabel.show()


func _on_advanced_lip_sync_mouse_exited() -> void:
	%AdvancedLipSyncLabel.hide()
#endregion


func _on_name_focus_entered() -> void:
	Global.spinbox_held = true


func _on_name_focus_exited() -> void:
	var name_ed := _ui_node("Name") as LineEdit
	if name_ed != null:
		_apply_inspector_rename(name_ed.text)
	Global.spinbox_held = false


func _on_chain_target_item_selected(index: int) -> void:
	var chain_tgt := _ui_node("ChainTarget") as OptionButton
	var selected = chain_tgt.get_item_metadata(index) if chain_tgt != null else null

	if selected != null and is_instance_valid(selected):
		for i in Global.held_sprites:
			i.target_ik = selected
	else:
		for i in Global.held_sprites:
			i.target_ik = null


func _on_influ_rad_value_changed(value: float) -> void:
	MeshEditor.influence_radius = value


func _on_influ_strength_value_changed(value: float) -> void:
	MeshEditor.influence_strength = value
