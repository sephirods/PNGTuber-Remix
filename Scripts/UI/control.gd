extends Control

const DockManagerScript := preload("res://Scripts/UI/WorkspaceDockManager.gd")
var dock_manager = null

func _ready() -> void:
	Global.update_ui_pieces.connect(ui_pieces)
	dock_manager = DockManagerScript.new()
	add_child(dock_manager)
	dock_manager.call_deferred("initialize", self)

func ui_pieces():
	if has_node("%VSplit"):
		%VSplit.split_offset = Settings.theme_settings.properties
	if int(Settings.theme_settings.left) < -100:
		Settings.theme_settings.left = 40
	if int(Settings.theme_settings.right) > 50:
		Settings.theme_settings.right = -120
	Settings.theme_settings.left = clampi(int(Settings.theme_settings.left), -40, 600)
	Settings.theme_settings.right = clampi(int(Settings.theme_settings.right), -700, 0)
	%MainSplit.split_offset = Settings.theme_settings.left
	%SecondarySplit.split_offset = Settings.theme_settings.right
	if dock_manager != null and is_instance_valid(dock_manager):
		dock_manager.rebuild_layout()

func _on_v_split_dragged(offset: int) -> void:
	Settings.theme_settings.properties = offset
	Settings.save()

func _on_main_split_dragged(offset: int) -> void:
	Settings.theme_settings.left = offset
	Settings.save()

func _on_secondary_split_dragged(offset: int) -> void:
	Settings.theme_settings.right = offset
	Settings.save()

func _on_inspector_tab_changed(tab: int) -> void:
	if tab == 7:
		ThrowablesSpawner.show_pointer_origin = true
	else:
		ThrowablesSpawner.show_pointer_origin = false
