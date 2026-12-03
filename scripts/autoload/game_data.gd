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
		"description": "Победи бота в классических шахматах на высокой сложности.",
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
		"description": "Победи бота в шахматах Фишера на высокой сложности.",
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
		"description": "Победи бота в русских шашках на сложной сложности.",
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
		"description": "Победи бота в английских шашках на сложной сложности.",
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
		"description": "Победи бота в русских шашках (поддавки) на сложной сложности.",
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
		"description": "Победи бота в английских шашках (поддавки) на сложной сложности.",
	},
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
	# Сигналы здесь не эмитим: SettingsApplier сам применит всё при старте.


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
	save_now()
	return true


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
