extends Control

const SCENE_PLAY := "res://scenes/game_selection/game_selection.tscn"
const SCENE_SETTINGS := "res://scenes/settings/settings.tscn"
const SCENE_EXTRA := "res://scenes/extra/extra.tscn"
const SCENE_PROFILE := "res://scenes/profile/profile.tscn"


func _on_play_button_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_PLAY)


func _on_settings_button_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_SETTINGS)


func _on_extra_button_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_EXTRA)


func _on_profile_button_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_PROFILE)


func _on_exit_button_pressed() -> void:
	get_tree().quit()
