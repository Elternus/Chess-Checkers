extends Control

@export var title_label: Label

func _ready() -> void:
	match GameSession.selected_game:
		"chess":
			title_label.text = "Шахматы\nВыбор сложности\nбота"
		"checkers":
			title_label.text = "Шашки\nВыбор сложности\nбота"
		"chapaev":
			title_label.text = "Чапаев\nВыбор сложности\nбота"
		_:
			title_label.text = "Выбор сложности\nбота"

func _on_return_button_pressed():
	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file(
				"res://scenes/save_position_selection/save_position_selection.tscn"
			)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/variant_selection/checkers_variant_selection.tscn"
			)
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/variant_selection/chapaev_variant_selection.tscn"
			)
	
	


func _on_difficulty_easy_pressed():
	GameSession.selected_difficulty = "easy"
	match GameSession.selected_game:
		"chess":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/games/chess/chess_game_bot_hard.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/games/chess/chess_game_bot_hard.tscn"
					)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/first_move_selection/first_move_selection.tscn"
			)
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/first_move_selection/first_move_selection.tscn"
			)


func _on_difficulty_normal_pressed():
	GameSession.selected_difficulty = "normal"
	match GameSession.selected_game:
		"chess":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/games/chess/chess_game_bot_hard.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/games/chess/chess_game_bot_hard.tscn"
					)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/first_move_selection/first_move_selection.tscn"
			)
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/first_move_selection/first_move_selection.tscn"
			)


func _on_difficulty_hard_pressed():
	GameSession.selected_difficulty = "hard"
	match GameSession.selected_game:
		"chess":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/games/chess/chess_game_bot_hard.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/games/chess/chess_game_bot_hard.tscn"
					)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/first_move_selection/first_move_selection.tscn"
			)
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/first_move_selection/first_move_selection.tscn"
			)
