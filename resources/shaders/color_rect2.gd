extends ColorRect
## Анимированный фон (ColorRect с шейдером дизеринга).
## Размер "пикселя" ставится отсюда, а цвета шейдера берутся из палитры текущей темы
## (светлая / тёмная / чёрно-белая) и меняются сразу при смене темы в настройках.

@export var pixel_size: float = 10.0   # размер "пикселя" в экранных пикселях

## Номера цветов палитры (0..9) для шейдера:
## bg_color — цвет заливки, fg_color — цвет градиента.
@export_range(0, 9) var bg_color_index: int = 0
@export_range(0, 9) var fg_color_index: int = 1


func _ready() -> void:
	resized.connect(_update_grid)
	_update_grid()

	# Смена темы -> перекрашиваем шейдер. Стартовые цвета тоже берём сейчас.
	SettingsApplier.theme_applied.connect(_on_theme_applied)
	_update_colors()


func _on_theme_applied(_theme_id: String) -> void:
	_update_colors()


func _update_grid() -> void:
	var mat := material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("grid_size", size / pixel_size)


func _update_colors() -> void:
	var mat := material as ShaderMaterial
	if mat == null or SettingsApplier.palette == null:
		return
	mat.set_shader_parameter("bg_color", SettingsApplier.get_palette_color(bg_color_index))
	mat.set_shader_parameter("fg_color", SettingsApplier.get_palette_color(fg_color_index))
