extends Node
## Статистика игрока (Autoload "PlayerStats").
## Хранит счёт побед/поражений/ничьих по 6 категориям и 5 последних партий,
## сохраняет их в отдельный файл user://saves/stats.cfg и загружает при запуске.
## Пользователь статистику не редактирует: игра только вызывает record_game().
##
## Использование (один раз, когда партия ЗАКОНЧИЛАСЬ):
##   PlayerStats.record_game("chess", "blitz", "bot", "win")
##   PlayerStats.record_game("checkers", "giveaway", "network", "loss", "Ник соперника")

## Статистика изменилась (можно обновить экран, если он открыт).
signal stats_changed

const SAVE_DIR := "user://saves"
const SAVE_PATH := "user://saves/stats.cfg"
const SECTION := "stats"
const MAX_RECENT := 5

# Допустимые идентификаторы (на экране они переводятся через tr()).
const GAMES := ["chess", "checkers", "chapaev"]
const OPPONENTS := ["bot", "local", "network"]  # бот / человек за этим же устройством / игрок по сети
const RESULTS := ["win", "loss", "draw"]

# Категории счёта: игра + "bot" (с ботом) или "player" (с игроком: локально или по сети).
const CATEGORIES := [
	"chess_bot", "chess_player",
	"checkers_bot", "checkers_player",
	"chapaev_bot", "chapaev_player",
]

var _totals: Dictionary = {}  # "chess_bot" -> {"win": 0, "loss": 0, "draw": 0}
var _recent: Array = []       # последние партии, новые первыми


func _ready() -> void:
	_reset_totals()
	load_from_disk()


# ---------------------------------------------------------------- запись

## Записывает итог завершённой партии.
##   game          — "chess" | "checkers" | "chapaev"
##   mode          — id режима, например "blitz" или "giveaway" ("" если режима нет)
##   opponent_kind — "bot" | "local" | "network"
##   result        — "win" | "loss" | "draw" (с точки зрения этого игрока)
##   opponent_name — ник соперника (нужен только для "network")
func record_game(game: String, mode: String, opponent_kind: String,
		result: String, opponent_name: String = "") -> void:
	if not (game in GAMES and opponent_kind in OPPONENTS and result in RESULTS):
		push_error("PlayerStats: неверные данные партии: %s / %s / %s" % [game, opponent_kind, result])
		return

	var category := category_of(game, opponent_kind)
	_totals[category][result] += 1

	_recent.push_front({
		"game": game,
		"mode": mode,
		"opponent_kind": opponent_kind,
		"opponent_name": opponent_name,
		"result": result,
		"time": int(Time.get_unix_time_from_system()),
	})
	if _recent.size() > MAX_RECENT:
		_recent.resize(MAX_RECENT)

	save_now()  # партии заканчиваются редко, поэтому пишем сразу
	stats_changed.emit()


## Категория счёта по игре и типу соперника.
func category_of(game: String, opponent_kind: String) -> String:
	return "%s_%s" % [game, "bot" if opponent_kind == "bot" else "player"]


# ---------------------------------------------------------------- чтение

## {"win": int, "loss": int, "draw": int} для категории из CATEGORIES.
func get_totals(category: String) -> Dictionary:
	return (_totals.get(category, {"win": 0, "loss": 0, "draw": 0}) as Dictionary).duplicate()


## Последние партии (до 5), новые первыми. Это копия, менять её безопасно.
func get_recent() -> Array:
	return _recent.duplicate(true)


## Полный сброс статистики (на экране профиля кнопки для этого нет).
func reset_all() -> void:
	_reset_totals()
	_recent.clear()
	save_now()
	stats_changed.emit()


# ---------------------------------------------------------------- диск

func _reset_totals() -> void:
	_totals.clear()
	for category in CATEGORIES:
		_totals[category] = {"win": 0, "loss": 0, "draw": 0}


func load_from_disk() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return  # первый запуск: статистика пустая

	# Защита от испорченного файла: всё читаем с проверкой типов.
	var saved_totals: Variant = cfg.get_value(SECTION, "totals", {})
	if saved_totals is Dictionary:
		for category in CATEGORIES:
			var entry: Variant = saved_totals.get(category, {})
			if entry is Dictionary:
				for result in RESULTS:
					_totals[category][result] = maxi(int(entry.get(result, 0)), 0)

	var saved_recent: Variant = cfg.get_value(SECTION, "recent", [])
	if saved_recent is Array:
		for item in saved_recent:
			if _is_valid_entry(item):
				_recent.append(item)
		if _recent.size() > MAX_RECENT:
			_recent.resize(MAX_RECENT)


func save_now() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "totals", _totals)
	cfg.set_value(SECTION, "recent", _recent)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		push_error("PlayerStats: не удалось сохранить статистику (код %d)" % err)


func _is_valid_entry(item: Variant) -> bool:
	return item is Dictionary \
		and str(item.get("game", "")) in GAMES \
		and str(item.get("opponent_kind", "")) in OPPONENTS \
		and str(item.get("result", "")) in RESULTS
