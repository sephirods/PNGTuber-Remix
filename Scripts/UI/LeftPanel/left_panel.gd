extends Panel

@onready var camera_panel: Control = get_node_or_null("%CameraPanel")
@onready var sprite_preview_panel: Control = get_node_or_null("%BG")
@onready var layers_panel: Control = get_node_or_null("%LayersPanel")
@onready var file_manager_panel: Control = get_node_or_null("%FileManager")
@onready var v_split: VSplitContainer = get_node_or_null("%VSplit")
@onready var v_split_2: VSplitContainer = get_node_or_null("%VSplit2")

func _ready() -> void:
	Global.update_ui_pieces.connect(ui_pieces)
	await get_tree().create_timer(0.1).timeout

func _on_layers_view_split_dragged(offset: int) -> void:
	Settings.theme_settings.layers = offset
	Settings.save()

func ui_pieces():
	if camera_panel != null and is_instance_valid(camera_panel):
		camera_panel.visible = Settings.theme_settings.hide_mini_view
	if v_split != null and is_instance_valid(v_split):
		v_split.split_offset = Settings.theme_settings.layers
	if v_split_2 != null and is_instance_valid(v_split_2):
		v_split_2.split_offset = Settings.theme_settings.file_manager

func _on_v_split_dragged(offset: int) -> void:
	Settings.theme_settings.layers = offset
	Settings.save()

func _on_v_split_2_dragged(offset: int) -> void:
	Settings.theme_settings.file_manager = offset
	Settings.save()
