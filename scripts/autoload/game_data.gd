extends Node
## СКРИПТ 1 — хранилище данных (Autoload "GameData").
## Хранит настройки, сохраняет их на диск и загружает при запуске.
##
## Использование:
##   GameData.get_value(GameData.MUSIC_VOLUME)
##   GameData.set_value(GameData.THEME, "bw")
##   GameData.setting_changed.connect(_on_setting_changed)

## Кто-то изменил постоянную настройку.
signal setting_changed(key: String, value: Variant)
## Изменилась динамическая (не сохраняемая) переменная.
signal session_changed(key: String, value: Variant)
## Загружен другой скин (сменились префабы и превью). Подпишитесь, если игровая сцена
## должна пересоздать фигуры сразу при смене скина.
signal skin_change
## Получено новое достижение.
signal achievement_unlocked(achievement_id: String)

const SAVE_DIR := "user://saves"
const SAVE_PATH := "user://saves/settings.cfg"
const SECTION := "settings"
const ACHIEVEMENTS_SECTION := "achievements"

## Каталог достижений. Ключ словаря — постоянный ID достижения.
const ACHIEVEMENTS := {
	"chess_classic_easy_win": {
		"title": "Первая победа",
		"description": "Победи бота в классических шахматах на лёгкой сложности.",
	},
	"chess_classic_normal_win": {
		"title": "Достойный соперник",
		"description": "Победи бота в классических шахматах на средней сложности.",
	},
	"chess_classic_hard_win": {
		"title": "Гроссмейстер",
		"description": "Победи бота в классических шахматах на сложном уровне сложности.",
	},
	"chess_fischer_easy_win": {
		"title": "Нестандартный подход",
		"description": "Победи бота в шахматах Фишера на лёгкой сложности.",
	},
	"chess_fischer_normal_win": {
		"title": "Мастер случайности",
		"description": "Победи бота в шахматах Фишера на средней сложности.",
	},
	"chess_fischer_hard_win": {
		"title": "Повелитель Фишера",
		"description": "Победи бота в шахматах Фишера на сложном уровне сложности.",
	},
	"checkers_russian_classic_easy_win": {
		"title": "Первый ход",
		"description": "Победи бота в русских шашках на лёгкой сложности.",
	},
	"checkers_russian_classic_normal_win": {
		"title": "Стратег",
		"description": "Победи бота в русских шашках на средней сложности.",
	},
	"checkers_russian_classic_hard_win": {
		"title": "Гроссмейстер шашек",
		"description": "Победи бота в русских шашках на сложном уровне сложности.",
	},
	"checkers_english_classic_easy_win": {
		"title": "Юный джентельмен",
		"description": "Победи бота в английских шашках на лёгкой сложности.",
	},
	"checkers_english_classic_normal_win": {
		"title": "Лондонский тактик",
		"description": "Победи бота в английских шашках на средней сложности.",
	},
	"checkers_english_classic_hard_win": {
		"title": "Шашечный лорд",
		"description": "Победи бота в английских шашках на сложном уровне сложности.",
	},
	"checkers_russian_giveaway_easy_win": {
		"title": "Исскуство проигрывать",
		"description": "Победи бота в русских шашках (поддавки) на лёгкой сложности.",
	},
	"checkers_russian_giveaway_normal_win": {
		"title": "Мастер жертв",
		"description": "Победи бота в русских шашках (поддавки) на средней сложности.",
	},
	"checkers_russian_giveaway_hard_win": {
		"title": "Король поддавков",
		"description": "Победи бота в русских шашках (поддавки) на сложном уровне сложности.",
	},
	"checkers_english_giveaway_easy_win": {
		"title": "Добровольная жертва",
		"description": "Победи бота в английских шашках (поддавки) на лёгкой сложности.",
	},
	"checkers_english_giveaway_normal_win": {
		"title": "Британская хитрость",
		"description": "Победи бота в английских шашках (поддавки) на средней сложности.",
	},
	"checkers_english_giveaway_hard_win": {
		"title": "Великий жертвователь",
		"description": "Победи бота в английских шашках (поддавки) на сложном уровне сложности.",
	},
	"chapaev_classic_easy_win": {
		"title": "Пальцем в небо!",
		"description": "Победи бота в Чапаеве на лёгкой сложности.",
	},
	"chapaev_classic_normal_win": {
		"title": "Меткий стрелок",
		"description": "Победи бота в Чапаеве на средней сложности.",
	},
	"chapaev_classic_hard_win": {
		"title": "Чапаев одобряет",
		"description": "Победи бота в Чапаеве на сложном уровне сложности.",
	},
	"chapaev_competitive_easy_win": {
		"title": "Не промахнись",
		"description": "Победи бота в соревновательном Чапаеве на лёгкой сложности.",
	},
	"chapaev_competitive_normal_win": {
		"title": "Скилл или чит?",
		"description": "Победи бота в соревновательном Чапаеве на средней сложности.",
	},
	"chapaev_competitive_hard_win": {
		"title": "Абсолютный Чемпион",
		"description": "Победи бота в соревновательном Чапаеве на сложном уровне сложности.",
	},
	"chess_rook_checkmate": {
		"title": "THE ROOK!",
		"description": "Поставь мат ладьёй в любом варианте шахмат.",
	},
	"chapaev_last_flip_win": {
		"title": "Случайности не случайны",
		"description": "Победи в Чапаеве, оставшись без шашек, когда последняя шашка противника перевернулась на твою сторону.",
	},
	"chapaev_competitive_undefeated": {
		"title": "Без поражений",
		"description": "Победи в соревновательном Чапаеве, не проиграв ни одного раунда.",
	},
	"chapaev_competitive_hard_undefeated": {
		"title": "Как?",
		"description": "Победи бота на сложном уровне сложности в соревновательном Чапаеве, не проиграв ни одного раунда.",
	},
	"chess_boss_win": {
		"title": "Шах и мат, машина",
		"description": "Победите Теневой Орден.",
	},
	"checkers_boss_win": {
		"title": "Тотальная зачистка",
		"description": "Победите Железный легион.",
	},
	"chapaev_boss_win": {
		"title": "Идеальный рикошет",
		"description": "Победите Алый батальон.",
	},
	"complete_all_achievements": {
		"title": "Конец?",
		"description": "Выполни все достижения."
	}
}

# --- Ключи настроек (константы, чтобы не опечататься в строках) ---
const LANGUAGE := "language"            # "ru" | "en"
const THEME := "theme"                  # "light" | "dark" | "bw"
const VHS := "vhs"                      # bool
const MUSIC_VOLUME := "music_volume"    # 0.0 .. 1.0
const SFX_VOLUME := "sfx_volume"        # 0.0 .. 1.0
const SHOW_HINTS := "show_hints"        # bool
const PIECE_SKIN := "piece_skin"        # "system" | "cream" | "glith"
const NICKNAME := "nickname"            # ник игрока для мультиплеера
const AVATAR_PATH := "avatar_path"      # путь к фото профиля

## Значения по умолчанию. Заодно это "схема": неизвестные ключи не принимаются.
const DEFAULTS := {
	LANGUAGE: "ru",
	THEME: "dark",
	VHS: false,
	MUSIC_VOLUME: 0.7,
	SFX_VOLUME: 0.7,
	SHOW_HINTS: true,
	PIECE_SKIN: "system",
	NICKNAME: "Игрок",
	AVATAR_PATH: "",
}

## Допустимые значения для настроек-"перечислений". Всё, чего тут нет
## (например, старое значение "color" из прошлой версии), заменяется на значение по умолчанию.
const ALLOWED := {
	LANGUAGE: ["ru", "en"],
	THEME: ["light", "dark", "bw"],
	PIECE_SKIN: ["system", "cream", "glith"],
}

var _values: Dictionary = {}
var achievements: Dictionary = {}
var _save_timer: Timer


func _ready() -> void:
	# Таймер-"дебаунс": ползунок шлёт десятки изменений в секунду,
	# а на диск мы пишем один раз через 0.5 с после последнего изменения.
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.5
	_save_timer.timeout.connect(save_now)
	add_child(_save_timer)

	_values = DEFAULTS.duplicate(true)
	load_from_disk()


# ---------------------------------------------------------------- постоянные данные

func get_value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		push_error("GameData: неизвестный ключ '%s'" % key)
		return
	if ALLOWED.has(key) and not (value in ALLOWED[key]):
		push_error("GameData: недопустимое значение '%s' для ключа '%s'" % [str(value), key])
		return
	if _values[key] == value:
		return  # ничего не изменилось — не шумим и не пишем на диск
	_values[key] = value
	setting_changed.emit(key, value)
	_save_timer.start()  # перезапускает отсчёт 0.5 с


func load_from_disk() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		# Первый запуск (файла ещё нет): язык берём из системы.
		var sys_lang := OS.get_locale_language()
		_values[LANGUAGE] = sys_lang if sys_lang in ALLOWED[LANGUAGE] else "en"
		return
	for key in DEFAULTS:
		var loaded: Variant = cfg.get_value(SECTION, key, DEFAULTS[key])
		# Защита от испорченного файла: совпадает тип и значение допустимо.
		if typeof(loaded) != typeof(DEFAULTS[key]):
			continue
		if ALLOWED.has(key) and not (loaded in ALLOWED[key]):
			continue
		_values[key] = loaded
	# Сигналы здесь не эмитим: SettingsApplier сам применит всё при старте.

	# Загружаем только известные достижения с корректным булевым значением.
	achievements.clear()
	for achievement_id in ACHIEVEMENTS:
		if cfg.get_value(ACHIEVEMENTS_SECTION, achievement_id, false) == true:
			achievements[achievement_id] = true

	# Достижение «все достижения» действительно только если выполнены
	# ВСЕ текущие достижения из каталога. При добавлении нового ID старый
	# сохранённый флаг автоматически сбрасывается.
	var had_complete_flag: bool = bool(achievements.get("complete_all_achievements", false))
	var all_current_unlocked := _are_all_regular_achievements_unlocked()
	if not all_current_unlocked:
		achievements.erase("complete_all_achievements")
	elif not had_complete_flag:
		achievements["complete_all_achievements"] = true
	# Сигналы здесь не эмитим: SettingsApplier сам применит всё при старте.
	if had_complete_flag != achievements.get("complete_all_achievements", false):
		save_now()


func save_now() -> void:
	_save_timer.stop()
	# ВАЖНО: ConfigFile.save() сам папки не создаёт. Без этой строки
	# сохранение в "user://saves/..." молча не работало бы.
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var cfg := ConfigFile.new()
	for key in _values:
		cfg.set_value(SECTION, key, _values[key])
	for achievement_id in achievements:
		cfg.set_value(ACHIEVEMENTS_SECTION, achievement_id, true)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		push_error("GameData: не удалось сохранить настройки (код %d)" % err)


## Экстренное сохранение при закрытии, сворачивании и потере фокуса
## (на мобильной ОС приложение могут завершить без предупреждения).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST \
			or what == NOTIFICATION_APPLICATION_PAUSED \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		save_now()


# ---------------------------------------------------------------- достижения

## Отмечает достижение выполненным. Возвращает true, если оно получено впервые.
func unlock_achievement(achievement_id: String) -> bool:
	if not ACHIEVEMENTS.has(achievement_id):
		push_warning("GameData: неизвестное достижение '%s'" % achievement_id)
		return false
	if achievements.get(achievement_id, false):
		return false

	achievements[achievement_id] = true
	achievement_unlocked.emit(achievement_id)

	# Проверяем каталог целиком после каждого нового достижения.
	# Само мета-достижение исключено из списка обязательных.
	if achievement_id != "complete_all_achievements":
		_check_complete_all_achievements()

	save_now()
	return true


func _are_all_regular_achievements_unlocked() -> bool:
	for required_id in ACHIEVEMENTS:
		if required_id == "complete_all_achievements":
			continue
		if not achievements.get(required_id, false):
			return false
	return true


func _check_complete_all_achievements() -> void:
	if achievements.get("complete_all_achievements", false):
		return
	if _are_all_regular_achievements_unlocked():
		achievements["complete_all_achievements"] = true
		achievement_unlocked.emit("complete_all_achievements")



## Проверяет мат ладьёй и выдаёт общее шахматное достижение.
func try_unlock_rook_checkmate(board: Node, winner_is_white: bool) -> bool:
	if board == null or not is_instance_valid(board):
		return false

	var pieces_by_square: Dictionary = {}
	var rook_squares: Array[Vector2i] = []
	var king_square := Vector2i(-1, -1)

	for cell in board.get_children():
		if not cell is Button:
			continue

		var parts: PackedStringArray = str(cell.name).split("_")
		if parts.size() < 3:
			continue
		if not parts[1].is_valid_int() or not parts[2].is_valid_int():
			continue

		var square := Vector2i(int(parts[1]), int(parts[2]))

		var piece: AnimatedSprite2D = null
		var stored: Variant = cell.get_meta("piece", null)

		if stored is AnimatedSprite2D and is_instance_valid(stored):
			piece = stored
		else:
			for child in cell.get_children():
				if child is AnimatedSprite2D and is_instance_valid(child):
					piece = child
					break

		if piece == null:
			continue

		var animation_name := str(piece.animation)
		var is_white := bool(piece.get_meta(
			"is_white",
			animation_name.ends_with("_Б")
		))

		var piece_type := str(piece.get_meta("piece_type", ""))
		if piece_type.is_empty():
			piece_type = animation_name.get_slice("_", 0)

		pieces_by_square[square] = {
			"white": is_white,
			"type": piece_type
		}

		if piece_type == "Король" and is_white != winner_is_white:
			king_square = square

		if piece_type in ["Ладья", "Башня"] and is_white == winner_is_white:
			rook_squares.append(square)

	if king_square.x < 0:
		return false

	for rook_square in rook_squares:
		var same_row := rook_square.x == king_square.x
		var same_column := rook_square.y == king_square.y

		if not same_row and not same_column:
			continue

		if rook_square == king_square:
			continue

		var step := Vector2i(
			0 if same_column else (1 if king_square.x > rook_square.x else -1),
			0 if same_row else (1 if king_square.y > rook_square.y else -1)
		)

		var blocked := false

		# Максимум 7 клеток: бесконечный цикл невозможен.
		for distance in range(1, 8):
			var cursor := rook_square + step * distance

			if cursor == king_square:
				break

			if pieces_by_square.has(cursor):
				blocked = true
				break

		if not blocked:
			return unlock_achievement("chess_rook_checkmate")

	return false



## Проверяет, получено ли достижение.
func has_achievement(achievement_id: String) -> bool:
	return achievements.get(achievement_id, false)


## Возвращает число полученных достижений.
func get_unlocked_achievements_count() -> int:
	return achievements.size()



# ---------------------------------------------------------------- динамические данные
# Живут только пока запущена игра, на диск не пишутся.


var chess_scene: PackedScene = null     # префаб шахмат текущего скина
var checkers_scene: PackedScene = null  # префаб шашек текущего скина
var chapaev_scene: PackedScene = null  # префаб шашек текущего скина
var skin_preview: Texture2D = null      # картинка-превью текущего скина
## Вызывается из SettingsApplier после загрузки ресурсов скина.
func set_skin_resources(chess: PackedScene, checkers: PackedScene, chapaev: PackedScene, preview: Texture2D) -> void:
	chess_scene = chess
	checkers_scene = checkers
	chapaev_scene = chapaev
	skin_preview = preview


## Префаб шахмат текущего скина. Использование: GameData.get_chess_scene().instantiate()
func get_chess_scene() -> PackedScene:
	if chess_scene == null:
		push_error("GameData: префаб шахмат не загружен (проверьте SKINS в SettingsApplier)")
	return chess_scene


## Префаб шашек текущего скина.
func get_checkers_scene() -> PackedScene:
	if checkers_scene == null:
		push_error("GameData: префаб шашек не загружен (проверьте SKINS в SettingsApplier)")
	return checkers_scene


func get_chapaev_scene() -> PackedScene:
	if chapaev_scene == null:
		push_error("GameData: префаб чапаев не загружен (проверьте SKINS в SettingsApplier)")
	return chapaev_scene


## Превью текущего скина (для TextureRect).
func get_skin_preview() -> Texture2D:
	return skin_preview


## Удобные сокращения: сразу создают экземпляр префаба (или null, если префаб не загружен).
func instantiate_chess() -> Node:
	var scene := get_chess_scene()
	return scene.instantiate() if scene != null else null


func instantiate_checkers() -> Node:
	var scene := get_checkers_scene()
	return scene.instantiate() if scene != null else null


# ---------------------------------------------------------------- фото профиля

## Фото игрока как текстура (null, если фото не выбрано или файл пропал).
## Файл создаёт экран профиля; здесь только чтение, чтобы фото можно было
## показать где угодно (например, в лобби игры по сети).
func load_avatar_texture() -> Texture2D:
	var path: String = get_value(AVATAR_PATH)
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)
