extends Control

const SCENE_TUTORIAL := "res://scenes/tutorial/tutorial.tscn"

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_TUTORIAL)
