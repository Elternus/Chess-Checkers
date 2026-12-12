extends Control

@export var boss_button: Button

func _ready() -> void:
	BossFights.setup_button(boss_button, "chapaev")

func _on_classic_button_pressed() -> void:
	GameSession.selected_variant = "classic"
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

func _on_competitive_button_pressed() -> void:
	GameSession.selected_variant = "competitive"
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")
	


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/game_selection/game_selection.tscn")
