class_name NetworkProfile
extends RefCounted
## Профиль игрока для обмена по сети: ник и фото 100x100 (PNG).
## Данные берутся из профиля (GameData). Данные от соперника приходят по сети,
## поэтому перед использованием проверяются.

const AVATAR_SIZE := 100
const MAX_NICKNAME_LENGTH := 16
const MAX_AVATAR_BYTES := 200000
const MAX_SOURCE_DIMENSION := 512  # ограничение размера присланной картинки

## {"nickname": String, "avatar": PackedByteArray} — свой профиль для отправки.
static func make_local() -> Dictionary:
	var nickname: String = GameData.get_value(GameData.NICKNAME)
	var png := PackedByteArray()
	var texture := GameData.load_avatar_texture()
	if texture != null:
		var img := texture.get_image()
		if img != null and not img.is_empty():
			img.resize(AVATAR_SIZE, AVATAR_SIZE, Image.INTERPOLATE_LANCZOS)
			png = img.save_png_to_buffer()
	return {"nickname": nickname, "avatar": png}


## Очищает присланный ник.
static func parse_nickname(raw: String) -> String:
	return raw.strip_edges().substr(0, MAX_NICKNAME_LENGTH)


## Превращает присланный PNG в текстуру 100x100 (null, если данные неверные).
static func parse_avatar(png: PackedByteArray) -> Texture2D:
	if png.size() < 24 or png.size() > MAX_AVATAR_BYTES:
		return null
	# Размеры PNG лежат в заголовке (big-endian). Проверяем их ДО распаковки.
	var width: int = (png[16] << 24) | (png[17] << 16) | (png[18] << 8) | png[19]
	var height: int = (png[20] << 24) | (png[21] << 16) | (png[22] << 8) | png[23]
	if width <= 0 or height <= 0 or width > MAX_SOURCE_DIMENSION or height > MAX_SOURCE_DIMENSION:
		return null
	var img := Image.new()
	if img.load_png_from_buffer(png) != OK or img.is_empty():
		return null
	if img.get_width() != AVATAR_SIZE or img.get_height() != AVATAR_SIZE:
		img.resize(AVATAR_SIZE, AVATAR_SIZE, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)
