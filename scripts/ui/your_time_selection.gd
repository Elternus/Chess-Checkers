
extends Control

@export var time_slider: HSlider
@export var time_value_label: Label

@export var increment_slider: HSlider
@export var increment_value_label: Label

@export var start_button: Button


const TIME_SELECTION_SCENE := "res://scenes/time_selection/time_selection.tscn"
const WAITING_ROOM_SCENE := "res://scenes/waiting_room/waiting_room.tscn"


func _ready() -> void:
	# Время по умолчанию — 10 минут.
	time_slider.value = GameSession.custom_time_minutes
	increment_slider.value = GameSession.custom_time_increment_seconds

	_update_time_label(time_slider.value)
	_update_increment_label(increment_slider.value)

	# Пользовательское время выбирает только хост.
	if GameSession.selected_connection == "network" and not LanNetwork.is_host:
		start_button.disabled = true


func _on_time_slider_value_changed(value: float) -> void:
	_update_time_label(value)


func _on_increment_slider_value_changed(value: float) -> void:
	_update_increment_label(value)


func _update_time_label(value: float) -> void:
	time_value_label.text = "%d мин." % int(value)


func _update_increment_label(value: float) -> void:
	if int(value) == 0:
		increment_value_label.text = "Без добавления"
	else:
		increment_value_label.text = "%d сек." % int(value)


func _on_start_button_pressed() -> void:
	if GameSession.selected_connection == "network" and not LanNetwork.is_host:
		return
	
	GameSession.custom_time_minutes = int(time_slider.value)
	GameSession.custom_time_increment_seconds = int(increment_slider.value)
	match GameSession.selected_connection:
		"network":
			match GameSession.selected_variant:
				"classic":
					get_tree().change_scene_to_file(WAITING_ROOM_SCENE)
				"chess 960":
					get_tree().change_scene_to_file(
						"res://scenes/save_position_selection/save_position_selection.tscn"
						)
		"local":
			get_tree().change_scene_to_file("res://scenes/games/chess/chess_game.tscn")


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file(TIME_SELECTION_SCENE)
