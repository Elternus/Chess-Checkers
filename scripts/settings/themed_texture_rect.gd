class_name ThemedTextureRect
extends TextureRect
## TextureRect, который сам меняет картинку при смене темы.
## Используйте вместо обычного TextureRect и задайте три текстуры в инспекторе.
## Если для текущей темы текстура не задана, остаётся предыдущая.

@export var light_texture: Texture2D
@export var dark_texture: Texture2D
@export var bw_texture: Texture2D


func _ready() -> void:
	add_to_group("themed")  # SettingsApplier рассылает смену темы этой группе
	apply_theme(SettingsApplier.theme_id)


func apply_theme(theme_id: String) -> void:
	var tex: Texture2D = null
	match theme_id:
		"light":
			tex = light_texture
		"dark":
			tex = dark_texture
		"bw":
			tex = bw_texture
	if tex != null:
		texture = tex
