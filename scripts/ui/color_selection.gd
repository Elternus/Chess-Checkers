extends Control

@export var title_label: Label

func _ready() -> void:
	match GameSession.selected_game:
		"chess":
			title_label.text = "Шахматы\nВыбор цвета"
		"checkers":
			title_label.text = "Шашки\nВыбор цвета"
		_:
			title_label.text = "Выбор цвета"

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")


func _on_color_white_pressed() -> void:
	GameSession.selected_color = "white"
	match GameSession.selected_variant:
		"classic":
			get_tree().change_scene_to_file(
				"res://scenes/difficulty_selection/difficulty_selection.tscn"
				)
		"chess 960":
			get_tree().change_scene_to_file(
				"res://scenes/save_position_selection/save_position_selection.tscn"
			)

func _on_color_black_pressed() -> void:
	GameSession.selected_color = "black"
	match GameSession.selected_variant:
		"classic":
			get_tree().change_scene_to_file(
				"res://scenes/difficulty_selection/difficulty_selection.tscn"
				)
		"chess 960":
			get_tree().change_scene_to_file(
				"res://scenes/save_position_selection/save_position_selection.tscn"
			)

func _on_color_random_pressed() -> void:
	GameSession.selected_color = "random"
	match GameSession.selected_variant:
		"classic":
			get_tree().change_scene_to_file(
				"res://scenes/difficulty_selection/difficulty_selection.tscn"
				)
		"chess 960":
			get_tree().change_scene_to_file(
				"res://scenes/save_position_selection/save_position_selection.tscn"
			)
