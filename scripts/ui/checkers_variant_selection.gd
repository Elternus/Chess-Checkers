extends Control

@export var boss_button: Button


func _ready() -> void:
	BossFights.setup_button(boss_button, "checkers")

func _on_russian_button_pressed() -> void:
	GameSession.selected_variant = "russian"
	GameSession.selected_checkers_first_move = "classic"
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

func _on_english_button_pressed() -> void:
	GameSession.selected_variant = "english"
	GameSession.selected_checkers_first_move = "classic"
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")
	
	
func _on_russian_giveaway_button_pressed() -> void:
	GameSession.selected_variant = "russian"
	GameSession.selected_checkers_variant = "giveaway"
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

func _on_english_giveaway_button_pressed() -> void:
	GameSession.selected_variant = "english"
	GameSession.selected_checkers_variant = "giveaway"
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/game_selection/game_selection.tscn")
