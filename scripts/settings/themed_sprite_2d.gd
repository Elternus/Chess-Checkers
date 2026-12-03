class_name ThemedSprite2D
extends Sprite2D
## Sprite2D, который сам меняет картинку при смене темы
## (доска, фигуры и другие игровые объекты).

@export var light_texture: Texture2D
@export var dark_texture: Texture2D
@export var bw_texture: Texture2D


func _ready() -> void:
	add_to_group("themed")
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
