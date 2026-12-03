extends Control

@export var title_label : Label

func _ready() -> void:
	match GameSession.selected_game:
		"chess":
			title_label.text = "Шахматы\nВыбор времени\nигры"
		"checkers":
			title_label.text = "Шашки\nВыбор времени\nигры"

func _on_no_time_button_pressed() -> void:
	GameSession.selected_time = "no time"
	match GameSession.selected_connection:
		"network":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/save_position_selection/save_position_selection.tscn"
						)
		"local":
				get_tree().change_scene_to_file("res://scenes/games/chess/chess_game.tscn")

func _on_rapid_button_pressed() -> void:
	GameSession.selected_time = "rapid"
	match GameSession.selected_connection:
		"network":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/save_position_selection/save_position_selection.tscn"
						)
		"local":
				get_tree().change_scene_to_file("res://scenes/games/chess/chess_game.tscn")

func _on_blitz_button_pressed() -> void:
	GameSession.selected_time = "blitz"
	match GameSession.selected_connection:
		"network":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/save_position_selection/save_position_selection.tscn"
						)
		"local":
				get_tree().change_scene_to_file("res://scenes/games/chess/chess_game.tscn")

func _on_bullet_button_pressed() -> void:
	GameSession.selected_time = "bullet"
	match GameSession.selected_connection:
		"network":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file("res://scenes/waiting_room/waiting_room.tscn")
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/save_position_selection/save_position_selection.tscn"
						)
		"local":
				get_tree().change_scene_to_file("res://scenes/games/chess/chess_game.tscn")

func _on_your_time_button_pressed() -> void:
	GameSession.selected_time = "your time"
	get_tree().change_scene_to_file("res://scenes/time_selection/your_time_selection.tscn")

func _on_return_button_pressed() -> void:
	match GameSession.selected_connection:
		"network":
			get_tree().change_scene_to_file("res://scenes/lan_selection/lan_selection.tscn")
		"local":
			get_tree().change_scene_to_file("res://scenes/multiplayer/multiplayer_selection.tscn")
