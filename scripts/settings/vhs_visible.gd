extends CanvasLayer

func _ready() -> void:
	add_to_group("vhs_effect")  # SettingsApplier рассылает включение/выключение этой группе
	set_vhs_enabled(GameData.get_value(GameData.VHS))  # значение при загрузке


## Вызывается из SettingsApplier при изменении настройки.
func set_vhs_enabled(enabled: bool) -> void:
	visible = enabled
