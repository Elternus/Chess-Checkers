
extends Control

func _on_chess_button_pressed() -> void:
	GameSession.selected_game = "chess"
	get_tree().change_scene_to_file("res://scenes/variant_selection/chess_variant_selection.tscn")


func _on_checkers_button_pressed() -> void:
	GameSession.selected_game = "checkers"
	get_tree().change_scene_to_file("res://scenes/variant_selection/checkers_variant_selection.tscn")


func _on_chapaev_button_pressed() -> void:
	GameSession.selected_game = "chapaev"
	get_tree().change_scene_to_file("res://scenes/variant_selection/chapaev_variant_selection.tscn")


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main/main_menu.tscn")
