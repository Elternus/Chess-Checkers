extends Control
## Общий скрипт сцен боссфайтов. Пока это пустая заготовка:
## проверяет доступ и умеет вернуться назад. Саму битву добавим позже.

@export_enum("chess", "checkers", "chapaev") var game_id: String = "chess"


func _ready() -> void:
	# Защита: в сцену нельзя попасть, не выполнив условия.
	if not BossFights.is_unlocked(game_id):
		call_deferred("_leave")
		return
	GameSession.selected_game = game_id


func _on_return_button_pressed() -> void:
	_leave()


func _leave() -> void:
	get_tree().change_scene_to_file(BossFights.RETURN_SCENES[game_id])
