extends Control

@export var title_label: Label

func _ready() -> void:
	match GameSession.selected_game:
		"chess":
			title_label.text = "Шахматы\nвыбор режима"
		"checkers":
			title_label.text = "Шашки\nвыбор режима"
		"chapaev":
			title_label.text = "Чапаев\nвыбор режима"
		_:
			title_label.text = "Выбор режима"



func _on_computer_button_pressed() -> void:
	GameSession.selected_mode = "computer"
	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file("res://scenes/color_selection/color_selection.tscn")
		"checkers":
			get_tree().change_scene_to_file("res://scenes/difficulty_selection/difficulty_selection.tscn")
		"chapaev":
			get_tree().change_scene_to_file("res://scenes/difficulty_selection/difficulty_selection.tscn")


func _on_local_button_pressed() -> void:
	GameSession.selected_mode = "player"
	get_tree().change_scene_to_file("res://scenes/multiplayer/multiplayer_selection.tscn")


func _on_return_button_pressed() -> void:
	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file(
				"res://scenes/variant_selection/chess_variant_selection.tscn"
				)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/variant_selection/checkers_variant_selection.tscn"
				) 
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/variant_selection/chapaev_variant_selection.tscn"
				)
