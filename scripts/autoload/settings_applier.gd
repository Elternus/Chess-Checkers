extends Node
## СКРИПТ 3 — применяет настройки к игре (Autoload "SettingsApplier").
## В списке Autoload стоит ПОСЛЕ GameData.
##
## Слушает GameData.setting_changed и меняет:
##  - язык (TranslationServer),
##  - громкость аудио-шин Music и SFX,
##  - тему: Theme интерфейса, палитру, цвета LabelSettings, текстуры узлов,
##  - VHS-эффект (рассылка узлам группы "vhs_effect").

## Эмитится после смены темы (для скриптов, которым нужно перерисоваться).
signal theme_applied(theme_id: String)

# id темы -> файлы. id совпадают со значениями GameData.THEME.
# ПРОВЕРЬТЕ ПУТИ: они должны указывать на ваши реальные файлы.
const SKINS := {
	"system": {
		"chess": "res://resources/prefabs/figures/system_chess.res",
		"checkers": "res://resources/prefabs/figures/system_checkers.res",
		"chapaev": "res://resources/prefabs/figures/system_chapaev.res",
		"view": "res://assets/sprites/figures/System/System-Sheet.png",
	},
	"cream": {
		"chess": "res://resources/prefabs/figures/cream_chess.res",
		"checkers": "res://resources/prefabs/figures/cream_checkers.res",
		"chapaev": "res://resources/prefabs/figures/cream_chapaev.res",
		"view": "res://assets/sprites/figures/Cream/Cream-Sheet.png",
	},
	"glith": {
		"chess": "res://resources/prefabs/figures/glith_chess.res",
		"checkers": "res://resources/prefabs/figures/glith_checkers.res",
		"chapaev": "res://resources/prefabs/figures/glith_chapaev.res",
		"view": "res://assets/sprites/figures/Glith/Glith-Sheet.png",
	},
}
const THEMES := {
	"light": {
		"theme": "res://resources/themes/Light/Light.tres",
		"palette": "res://resources/themes/Light/Light_colors.tres",
	},
	"dark": {
		"theme": "res://resources/themes/Dark/Dark.tres",
		"palette": "res://resources/themes/Dark/Dark_colors.tres",
	},
	"bw": {
		"theme": "res://resources/themes/BW/BW.tres",
		"palette": "res://resources/themes/BW/BW_colors.tres",
	},
}

const DEFAULT_SKIN := "system"
const DEFAULT_THEME := "dark"
const THEMED_GROUP := "themed"        # узлы, которым нужна смена текстур
const VHS_GROUP := "vhs_effect"       # узлы VHS-эффекта (метод set_vhs_enabled(bool))

## Номер цвета палитры (0..9), который используется как фон за сценой.
## Поставьте тот номер, который у вас означает фон.
const BACKGROUND_COLOR_INDEX := 6

## Текущая тема и её палитра (ваш ресурс ColorPalette).
## Тип Resource, чтобы скрипт не зависел от имени вашего класса.
var theme_id: String = DEFAULT_THEME
var palette: Resource = null


func _ready() -> void:
	GameData.setting_changed.connect(_on_setting_changed)
	apply_all()


## Применить всё сразу — при старте приложения.
func apply_all() -> void:
	_apply_language(GameData.get_value(GameData.LANGUAGE))
	_apply_bus("Music", GameData.get_value(GameData.MUSIC_VOLUME))
	_apply_bus("SFX", GameData.get_value(GameData.SFX_VOLUME))
	_apply_theme(GameData.get_value(GameData.THEME))
	_apply_vhs(GameData.get_value(GameData.VHS))
	_apply_skin(GameData.get_value(GameData.PIECE_SKIN))


func _on_setting_changed(key: String, value: Variant) -> void:
	match key:
		GameData.LANGUAGE:
			_apply_language(value)
		GameData.MUSIC_VOLUME:
			_apply_bus("Music", value)
		GameData.SFX_VOLUME:
			_apply_bus("SFX", value)
		GameData.THEME:
			_apply_theme(value)
		GameData.VHS:
			_apply_vhs(value)
		GameData.PIECE_SKIN:
			_apply_skin(value)


# ---------------------------------------------------------------- язык

func _apply_language(lang: String) -> void:
	# Переключает все tr() и все Control с текстом-ключом (например, "MENU_PLAY").
	TranslationServer.set_locale(lang)


# ---------------------------------------------------------------- звук

## volume — линейное значение 0..1 с ползунка. В AudioBus громкость в децибелах,
## поэтому переводим через linear_to_db (иначе на слух регулировка будет "кривой").
func _apply_bus(bus_name: String, volume: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		push_warning("SettingsApplier: нет аудио-шины '%s' в AudioBusLayout" % bus_name)
		return
	AudioServer.set_bus_mute(idx, volume <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(volume, 0.0001, 1.0)))


# ---------------------------------------------------------------- тема

func _apply_theme(id: String) -> void:
	# Неизвестный id (например, мусор из старого сохранения) -> тема по умолчанию.
	if not THEMES.has(id):
		id = DEFAULT_THEME
	theme_id = id
	var files: Dictionary = THEMES[id]

	# 1) Палитра. Загружаем первой: её используют следующие шаги.
	var loaded_palette := _load_checked(files["palette"])
	if loaded_palette != null:
		palette = loaded_palette

	# 2) Theme всех Control: подменяем у корневого окна,
	#    все Control во всех сценах наследуют его автоматически.
	var loaded_theme := _load_checked(files["theme"]) as Theme
	if loaded_theme != null:
		get_tree().root.theme = loaded_theme

	if palette != null:
		# 3) Фон за сценой.
		RenderingServer.set_default_clear_color(get_palette_color(BACKGROUND_COLOR_INDEX))
		# 4) Цвет шрифта и тени у всех ThemedLabelSettings.
		ThemedLabelSettings.apply_to_all()

	# 5) Текстуры узлов (ThemedTextureRect, ThemedSprite2D) — немедленно.
	get_tree().call_group(THEMED_GROUP, "apply_theme", id)
	theme_applied.emit(id)


## Цвет текущей палитры по номеру 0..9.
## Это ЕДИНСТВЕННОЕ место, которое знает, как устроен ваш ресурс палитры.
## Поддержаны три частых варианта; оставьте тот, который у вас, остальные можно удалить.
func get_palette_color(index: int) -> Color:
	if palette == null:
		return Color.MAGENTA  # заметный цвет: палитра не загружена

	# Вариант 1: в ресурсе есть метод get_color(index) -> Color.
	if palette.has_method("get_color"):
		return palette.get_color(index)

	# Вариант 2: в ресурсе есть массив colors (Array[Color] или PackedColorArray).
	var list = palette.get("colors")
	if list != null and index >= 0 and index < list.size():
		return list[index]

	# Вариант 3: отдельные поля color_0 ... color_9 (или color0 ... color9).
	for pattern in ["color_%d", "color%d"]:
		var value = palette.get(pattern % index)
		if value is Color:
			return value

	push_error("SettingsApplier: не удалось прочитать цвет %d из палитры (см. get_palette_color)" % index)
	return Color.MAGENTA


func _load_checked(path: String) -> Resource:
	if not ResourceLoader.exists(path):
		push_warning("SettingsApplier: нет файла " + path)
		return null
	return load(path)

 
# ---------------------------------------------------------------- VHS

func _apply_vhs(enabled: bool) -> void:
	get_tree().call_group(VHS_GROUP, "set_vhs_enabled", enabled)

# ---------------------------------------------------------------- скин фигур

## Загружает префабы и превью выбранного скина и кладёт их в GameData.
## Одновременно в памяти хранится только текущий скин.
func _apply_skin(id: String) -> void:
	# Неизвестный id -> скин по умолчанию.
	if not SKINS.has(id):
		id = DEFAULT_SKIN
	var paths: Dictionary = SKINS[id]
	var chess := _load_checked(paths["chess"]) as PackedScene
	var checkers := _load_checked(paths["checkers"]) as PackedScene
	var chapaev := _load_checked(paths["chapaev"]) as PackedScene
	var preview := _load_checked(paths["view"]) as Texture2D
	GameData.set_skin_resources(chess, checkers, chapaev, preview)
