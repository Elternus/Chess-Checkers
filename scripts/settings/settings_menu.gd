extends Control
## СКРИПТ 2 — экран настроек. Читает значения из GameData, показывает их в UI
## и записывает изменения обратно. Сам ничего не применяет:
## применением занимается SettingsApplier.

# Порядок в массивах ДОЛЖЕН совпадать с порядком пунктов в OptionButton.
const LANGUAGES := ["ru", "en"]
const THEMES := ["light", "dark", "bw"]
const SKINS := ["system", "cream", "glith"]

# Назначаются в инспекторе (перетащить узел в поле).
@export var language_option: OptionButton
@export var theme_option: OptionButton
@export var vhs_check: CheckBox
@export var music_slider: HSlider
@export var music_value_label: Label   # показывает громкость музыки: 0%..100%
@export var sfx_slider: HSlider
@export var sfx_value_label: Label     # показывает громкость эффектов: 0%..100%
@export var hints_check: CheckBox
@export var skins_option: OptionButton
@export var skin_preview_rect: TextureRect   # здесь показывается превью выбранного скина


func _ready() -> void:
	# 1) Показываем текущие значения. select() и *_no_signal не вызывают сигналы,
	#    поэтому на этом шаге мы случайно ничего не перезапишем.
	language_option.select(maxi(LANGUAGES.find(GameData.get_value(GameData.LANGUAGE)), 0))
	theme_option.select(maxi(THEMES.find(GameData.get_value(GameData.THEME)), 0))
	skins_option.select(maxi(SKINS.find(GameData.get_value(GameData.PIECE_SKIN)), 0))
	_update_skin_preview()  # превью текущего скина при загрузке
	vhs_check.set_pressed_no_signal(GameData.get_value(GameData.VHS))
	hints_check.set_pressed_no_signal(GameData.get_value(GameData.SHOW_HINTS))
	_setup_slider(music_slider, music_value_label, GameData.MUSIC_VOLUME)
	_setup_slider(sfx_slider, sfx_value_label, GameData.SFX_VOLUME)

	# 2) Только теперь подписываемся на изменения от пользователя.
	language_option.item_selected.connect(
		func(i: int): GameData.set_value(GameData.LANGUAGE, LANGUAGES[i]))
	theme_option.item_selected.connect(
		func(i: int): GameData.set_value(GameData.THEME, THEMES[i]))
	skins_option.item_selected.connect(func(i: int):
		GameData.set_value(GameData.PIECE_SKIN, SKINS[i])  # SettingsApplier синхронно загрузит скин
		_update_skin_preview())  # и сразу показываем его превью
	vhs_check.toggled.connect(
		func(on: bool): GameData.set_value(GameData.VHS, on))
	hints_check.toggled.connect(
		func(on: bool): GameData.set_value(GameData.SHOW_HINTS, on))

func _setup_slider(slider: HSlider, value_label: Label, key: String) -> void:
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.set_value_no_signal(GameData.get_value(key))
	_update_percent_label(value_label, slider.value)  # значение при загрузке
	slider.value_changed.connect(func(v: float):
		GameData.set_value(key, v)
		_update_percent_label(value_label, v))  # значение при изменении


## Показывает значение 0.0..1.0 как "0%".."100%".
func _update_percent_label(value_label: Label, value: float) -> void:
	if value_label != null:
		value_label.text = "%d%%" % roundi(value * 100.0)

## Показывает превью текущего скина (его уже загрузил SettingsApplier).
func _update_skin_preview() -> void:
	if skin_preview_rect != null:
		skin_preview_rect.texture = GameData.get_skin_preview()

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main/main_menu.tscn")
