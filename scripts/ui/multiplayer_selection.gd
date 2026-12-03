
extends Control

func _on_local_device_button_pressed() -> void:
	GameSession.selected_connection = "local"
	print("Игра: ", GameSession.selected_game)
	print("Режим: ", GameSession.selected_mode)
	print("Подключение: ", GameSession.selected_connection)
	
	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file(
				"res://scenes/time_selection/time_selection.tscn"
			)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/games/checkers/checkers_game.tscn"
			)
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/games/chapaev/chapaev_game.tscn"
			)


func _on_network_button_pressed() -> void:
	GameSession.selected_connection = "network"

	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file(
				"res://scenes/lan_selection/lan_selection.tscn"
			)
		"checkers":
			get_tree().change_scene_to_file(
				"res://scenes/lan_selection/lan_selection.tscn"
			)
		"chapaev":
			get_tree().change_scene_to_file(
				"res://scenes/lan_selection/lan_selection.tscn"
			)
		_:
			print("Ошибка: игра не выбрана")


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")
