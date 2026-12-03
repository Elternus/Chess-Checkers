extends Control

func _on_yes_button_pressed() -> void:
	GameSession.save_position = true
	match GameSession.selected_mode:
		"player":
			get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
		"computer":
			get_tree().change_scene_to_file("res://scenes/difficulty_selection/difficulty_selection.tscn")

func _on_no_button_pressed() -> void:
	GameSession.save_position = false
	match GameSession.selected_mode:
		"player":
			get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
		"computer":
			get_tree().change_scene_to_file("res://scenes/difficulty_selection/difficulty_selection.tscn")

func _on_return_button_pressed() -> void:
	match GameSession.selected_mode:
		"player":
			get_tree().change_scene_to_file("res://scenes/time_selection/time_selection.tscn")
		"computer":
			get_tree().change_scene_to_file("res://scenes/color_selection/color_selection.tscn")
