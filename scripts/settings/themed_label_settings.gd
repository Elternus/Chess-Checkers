class_name ThemedLabelSettings
extends LabelSettings
## LabelSettings, у которого цвет шрифта и цвет тени берутся из палитры текущей темы
## по номерам цветов (0..9). Создаётся как обычный ресурс
## (New Resource > ThemedLabelSettings) и назначается в поле Label Settings у Label.
## Регистрировать его нигде не нужно: ресурс сам запоминает себя при загрузке,
## а SettingsApplier обновляет все такие ресурсы при смене темы.
## Один файл используется многими Label, поэтому все они меняют цвет мгновенно.

## Номер цвета палитры (0..9) для шрифта.
@export_range(0, 9) var font_color_index: int = 0

## Номер цвета палитры (0..9) для тени.
## Чтобы тень была видна, задайте Shadow Size >= 1 и Shadow Offset (например, 2, 2).
@export_range(0, 9) var shadow_color_index: int = 1

## Все живые экземпляры (слабые ссылки, чтобы не мешать освобождению памяти).
static var _registry: Array = []


func _init() -> void:
	# Откладываем: на момент _init поля из .tres ещё не прочитаны, а загрузка
	# может идти не в основном потоке.
	_register.call_deferred()


func _register() -> void:
	_registry.append(weakref(self))
	# Ресурс загрузился позже старта темы (например, при открытии новой сцены) —
	# сразу красим в текущую палитру.
	if SettingsApplier.palette != null:
		apply_palette()


func apply_palette() -> void:
	font_color = SettingsApplier.get_palette_color(font_color_index)
	shadow_color = SettingsApplier.get_palette_color(shadow_color_index)


## Вызывается из SettingsApplier при смене темы.
static func apply_to_all() -> void:
	var alive: Array = []
	for ref in _registry:
		var settings = ref.get_ref()
		if settings != null:
			settings.apply_palette()
			alive.append(ref)
	_registry = alive  # заодно выбрасываем освобождённые
