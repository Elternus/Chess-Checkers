extends Control

@onready var ip_label: Label = $MarginContainer/VBoxContainer/VBoxContainer/IPLabel
@onready var ip_input: LineEdit = $MarginContainer/VBoxContainer/VBoxContainer/IPInput
@onready var status_label: Label = $MarginContainer/VBoxContainer/VBoxContainer/StatusLabel

const CHESS_SCENE := "res://scenes/games/chess/chess_game_LAN_network.tscn"
const CHECKERS_SCENE := "res://scenes/games/checkers/checkers_game_LAN_network.tscn"
const CHAPAEV_SCENE := "res://scenes/games/chapaev/chapaev_game_LAN_network.tscn"


func _ready() -> void:
	LanNetwork.connection_status_changed.connect(
		_on_connection_status_changed
	)

	LanNetwork.game_started.connect(
		_on_game_started
	)

	ip_label.text = "IP-адрес сервера: "
	status_label.text = "Выберите действие"


func _on_create_game_button_pressed() -> void:
	var error := LanNetwork.create_game()

	if error == OK:
		ip_label.text = "Ваш IP: " + LanNetwork.local_ip
		
		match GameSession.selected_game:
			"chess":
				get_tree().change_scene_to_file("res://scenes/time_selection/time_selection.tscn")
			"checkers":
				get_tree().change_scene_to_file(
							"res://scenes/first_move_selection/first_move_selection.tscn"
						)
			"chapaev":
				get_tree().change_scene_to_file(
							"res://scenes/first_move_selection/first_move_selection.tscn"
						)

func _on_connect_button_pressed() -> void:
	var ip := ip_input.text.strip_edges()

	if ip.is_empty():
		status_label.text = "Введите IP-адрес\nсервера"
		return

	var error := LanNetwork.connect_to_game(ip)

	if error != OK:
		status_label.text = "Ошибка\nподключения"


func _on_connection_status_changed(message: String) -> void:
	status_label.text = message


func _on_game_started() -> void:
	match GameSession.selected_game:
		"chess":
			get_tree().change_scene_to_file(CHESS_SCENE)
		"checkers":
			get_tree().change_scene_to_file(CHECKERS_SCENE)
		"chapaev":
			get_tree().change_scene_to_file(CHAPAEV_SCENE)
		_:
			print("Ошибка: игра не выбрана")
	


func _on_return_button_pressed() -> void:
	LanNetwork.disconnect_from_game()

	get_tree().change_scene_to_file(
		"res://scenes/multiplayer/multiplayer_selection.tscn"
	)
