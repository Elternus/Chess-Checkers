extends Control

const SCENE_CHESS := "res://scenes/tutorial/chess_tutorial.tscn"
const SCENE_CHECKERS := "res://scenes/tutorial/chckers_tutorial.tscn"
const SCENE_CHAPAEV := "res://scenes/tutorial/chapev_tutorial.tscn"
const BOSS_CHAPAEV := "res://scenes/tutorial/boss_tutorial.tscn"
const SCENE_MAIN := "res://scenes/extra/extra.tscn"




func _on_chess_tutorial_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_CHESS)


func _on_checkers_tutorial_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_CHECKERS)


func _on_chapaev_tutorial_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_CHAPAEV)
	

func _on_boss_tutorial_pressed() -> void:
	get_tree().change_scene_to_file(BOSS_CHAPAEV)


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_MAIN)
