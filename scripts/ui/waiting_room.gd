extends Control

@export var status_label: Label 
@export var ip_label: Label


func _ready() -> void:
	if LanNetwork.is_host:
		status_label.text = "Ожидаем\nподключения\nигрока..."
		ip_label.text = "IP подключения:\n" + LanNetwork.local_ip

		LanNetwork.client_connected.connect(
			_on_client_connected
		)


func _on_client_connected() -> void:
	status_label.text = "Игрок подключился!"

	await get_tree().create_timer(1.0).timeout
	
	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file(
						"res://scenes/games/chess/chess_game_LAN_network.tscn"
					)
		"checkers":
			get_tree().change_scene_to_file(
						"res://scenes/games/checkers/checkers_game_LAN_network.tscn"
					)
		"chapaev":
			get_tree().change_scene_to_file(
						"res://scenes/games/chapaev/chapaev_game_LAN_network.tscn"
					)


func _on_cancel_button_pressed() -> void:
	LanNetwork.disconnect_from_game()

	get_tree().change_scene_to_file(
		"res://scenes/opponent_selection/opponent_selection.tscn"
	)
