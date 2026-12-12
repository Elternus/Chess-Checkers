class_name BossFights
extends RefCounted
## Общая логика боссфайтов: условия открытия, пути сцен, настройка кнопки.
## Условия — это ID достижений из GameData.ACHIEVEMENTS (все уже существуют).

## Для тестирования: true открывает все боссфайты без достижений.
## Перед релизом вернуть false.
const DEBUG_UNLOCK_ALL := false

## Какие достижения нужны для открытия боссфайта каждой игры.
const REQUIREMENTS: Dictionary = {
	"chess": [
		"chess_classic_hard_win",
		"chess_fischer_hard_win",
	],
	"checkers": [
		"checkers_russian_classic_hard_win",
		"checkers_english_classic_hard_win",
		"checkers_russian_giveaway_hard_win",
		"checkers_english_giveaway_hard_win",
	],
	"chapaev": [
		"chapaev_classic_hard_win",
		"chapaev_competitive_hard_win",
	],
}

## Сцены боссфайтов (пока пустые заготовки).
const BOSS_SCENES: Dictionary = {
	"chess": "res://scenes/boss_fights/chess_boss.tscn",
	"checkers": "res://scenes/boss_fights/checkers_boss.tscn",
	"chapaev": "res://scenes/boss_fights/chapaev_boss.tscn",
}

## Куда возвращаться из боссфайта (сцена выбора режима этой игры).
const RETURN_SCENES: Dictionary = {
	"chess": "res://scenes/variant_selection/chess_variant_selection.tscn",
	"checkers": "res://scenes/variant_selection/checkers_variant_selection.tscn",
	"chapaev": "res://scenes/variant_selection/chapaev_variant_selection.tscn",
}


## Открыт ли боссфайт игры ("chess" | "checkers" | "chapaev").
static func is_unlocked(game: String) -> bool:
	if DEBUG_UNLOCK_ALL:
		return true
	if not REQUIREMENTS.has(game):
		return false
	for achievement_id in REQUIREMENTS[game]:
		if not GameData.has_achievement(achievement_id):
			return false
	return true


## x — сколько условий выполнено, y — сколько всего.
static func get_progress(game: String) -> Vector2i:
	var required: Array = REQUIREMENTS.get(game, [])
	var done := 0
	for achievement_id in required:
		if GameData.has_achievement(achievement_id):
			done += 1
	return Vector2i(done, required.size())


## Названия ещё не полученных достижений, нужных для открытия.
static func get_missing_titles(game: String) -> PackedStringArray:
	var result := PackedStringArray()
	for achievement_id in REQUIREMENTS.get(game, []):
		if not GameData.has_achievement(achievement_id):
			var data: Dictionary = GameData.ACHIEVEMENTS.get(achievement_id, {})
			result.append(str(data.get("title", achievement_id)))
	return result


## Настраивает кнопку боссфайта: закрыта/открыта, подпись, переход в сцену.
## Вызывать из _ready() сцены выбора режима.
static func setup_button(button: Button, game: String) -> void:
	if button == null:
		return

	var unlocked := is_unlocked(game)
	button.disabled = not unlocked

	if unlocked:
		match game:
			"chess":
				button.text = "Теневой\nорден"
			"checkers":
				button.text = "Железный\nлегион"
			"chapaev":
				button.text = "Алый\nбатальон"
			_:
				button.text = "Битва с босом"
		button.tooltip_text = ""
	else:
		var progress := get_progress(game)
		button.text = "Битва с босом\n(закрыто %d/%d)" % [progress.x, progress.y]
		button.tooltip_text = "Нужно получить:\n" + "\n".join(get_missing_titles(game))

	if not button.pressed.is_connected(_on_boss_button_pressed.bind(button, game)):
		button.pressed.connect(_on_boss_button_pressed.bind(button, game))


static func _on_boss_button_pressed(button: Button, game: String) -> void:
	# Повторная проверка: кнопка могла быть включена вручную.
	if not is_unlocked(game):
		return
	button.get_tree().change_scene_to_file(BOSS_SCENES[game])
