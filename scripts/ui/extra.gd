extends Control

func _on_achievements_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/achievements/achievements.tscn")

func _on_tutorial_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/tutorial/tutorial.tscn")
	
func _on_music_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/music/music.tscn")

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main/main_menu.tscn")
