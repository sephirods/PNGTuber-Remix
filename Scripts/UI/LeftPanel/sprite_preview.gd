extends HBoxContainer

@onready var current_selected: TextureRect = get_node_or_null("%CurrentSelected")
@onready var current_selected_normal: TextureRect = get_node_or_null("%CurrentSelectedNormal")

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	Global.deselect.connect(nullfy)
	Global.reinfo.connect(enable)
	nullfy()


func nullfy():
	if current_selected != null:
		current_selected.texture = null
	if current_selected_normal != null:
		current_selected_normal.texture = null
	

func enable():
	if Global.held_sprites.size() > 0:
		if not Global.held_sprites[0].get_value("folder"):
			if Global.held_sprites[0].get_node("%Sprite2D") is CustomMesh:
				if current_selected_normal != null:
					current_selected_normal.texture = null
				if current_selected != null:
					current_selected.texture = Global.held_sprites[0].get_node("%Sprite2D").texture
				
			else:
				if current_selected_normal != null:
					current_selected_normal.texture = Global.held_sprites[0].get_node("%Sprite2D").texture.normal_texture
				if current_selected != null:
					current_selected.texture = Global.held_sprites[0].get_node("%Sprite2D").texture.diffuse_texture
		else:
			if current_selected != null:
				current_selected.texture = null
			if current_selected_normal != null:
				current_selected_normal.texture = null
	else:
		if current_selected != null:
			current_selected.texture = null
		if current_selected_normal != null:
			current_selected_normal.texture = null


func _on_current_selected_mouse_entered() -> void:
	Global.over_tex = true

func _on_current_selected_mouse_exited() -> void:
	Global.over_tex = false

func _on_current_selected_normal_mouse_entered() -> void:
	Global.over_normal_tex = true

func _on_current_selected_normal_mouse_exited() -> void:
	Global.over_normal_tex = false
