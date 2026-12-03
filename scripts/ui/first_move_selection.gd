extends Control

@export var title_label : Label

func _ready() -> void:
	match GameSession.selected_game:
		"chess":
			title_label.text = "Шахматы\nВыбор времени\nигры"
		"checkers":
			title_label.text = "Шашки\nВыбор первого\nхода"
		"chapaev":
			title_label.text = "Чапаев\nВыбор первого\nхода"

func _on_move_you_button_pressed() -> void:
	GameSession.selected_checkers_first_move = "host"
	match GameSession.selected_game:
		"checkers":
			match GameSession.selected_mode:
				"player":
					match GameSession.selected_connection:
						"network":
								get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
						"local":
								get_tree().change_scene_to_file("res://scenes/games/checkers/checkers_game.tscn")
				"computer":
					get_tree().change_scene_to_file("res://scenes/games/checkers/checkers_game_bot_hard.tscn")
		"chapaev":
			match GameSession.selected_mode:
				"player":
					match GameSession.selected_connection:
						"network":
								get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
						"local":
								get_tree().change_scene_to_file("res://scenes/games/chapaev/chapaev_game.tscn")
				"computer":
					get_tree().change_scene_to_file("res://scenes/games/chapaev/chapaev_game_bot_hard.tscn")
	
	


func _on_move_opponent_button_pressed() -> void:
	GameSession.selected_checkers_first_move = "client"
	match GameSession.selected_game:
		"checkers":
			match GameSession.selected_mode:
				"player":
					match GameSession.selected_connection:
						"network":
								get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
						"local":
								get_tree().change_scene_to_file("res://scenes/games/checkers/checkers_game.tscn")
				"computer":
					get_tree().change_scene_to_file("res://scenes/games/checkers/checkers_game_bot_hard.tscn")
		"chapaev":
			match GameSession.selected_mode:
				"player":
					match GameSession.selected_connection:
						"network":
								get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
						"local":
								get_tree().change_scene_to_file("res://scenes/games/chapaev/chapaev_game.tscn")
				"computer":
					get_tree().change_scene_to_file("res://scenes/games/chapaev/chapaev_game_bot_hard.tscn")
				
func _on_move_random_button_pressed() -> void:
	GameSession.selected_checkers_first_move = "random"
	match GameSession.selected_game:
		"checkers":
			match GameSession.selected_mode:
				"player":
					match GameSession.selected_connection:
						"network":
								get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
						"local":
								get_tree().change_scene_to_file("res://scenes/games/checkers/checkers_game.tscn")
				"computer":
					get_tree().change_scene_to_file("res://scenes/games/checkers/checkers_game_bot_hard.tscn")
		"chapaev":
			match GameSession.selected_mode:
				"player":
					match GameSession.selected_connection:
						"network":
								get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
						"local":
								get_tree().change_scene_to_file("res://scenes/games/chapaev/chapaev_game.tscn")
				"computer":
					get_tree().change_scene_to_file("res://scenes/games/chapaev/chapaev_game_bot_hard.tscn")

func _on_return_button_pressed() -> void:
	match GameSession.selected_mode:
		"player":
			match GameSession.selected_connection:
				"network":
					get_tree().change_scene_to_file("res://scenes/lan_selection/lan_selection.tscn")
				"local":
					get_tree().change_scene_to_file("res://scenes/multiplayer/multiplayer_selection.tscn")
		"computer":
			get_tree().change_scene_to_file("res://scenes/difficulty_selection/difficulty_selection.tscn")
	
	
