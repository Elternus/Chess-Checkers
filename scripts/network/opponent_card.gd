class_name OpponentCard
extends RefCounted
## Карточка соперника на игровой сцене: TextureRect 100x100 и Label.
##   show_bot("chess", "hard")  -> подпись "chess-hard" и спрайт бота этой сложности
##                                 (для текущей темы; при смене темы спрайт меняется сам)
##   show_player("Ник", фото)   -> ник и фото игрока по сети

const AVATAR_SIZE := 100

## Спрайты ботов: тема -> сложность -> путь. Всего 9 файлов 100x100.
## ЗАМЕНИТЕ "res://" НА РЕАЛЬНЫЕ ПУТИ. Темы совпадают с SettingsApplier.THEMES,
## сложности — со значениями GameSession.selected_difficulty.
const BOT_AVATARS := {
	"light": 
		{"easy": "res://assets/sprites/ui/all/profile/BotAvatar_Light_E.ase_layer_tex",
		 "normal": "res://assets/sprites/ui/all/profile/BotAvatar_Light_M.ase_layer_tex",
		 "hard": "res://assets/sprites/ui/all/profile/BotAvatar_Light_H.ase_layer_tex"},
	"dark": 
		{"easy": "res://assets/sprites/ui/all/profile/BotAvatar_Dark_E.ase_layer_tex",
		 "normal": "res://assets/sprites/ui/all/profile/BotAvatar_Dark_M.ase_layer_tex",
		 "hard": "res://assets/sprites/ui/all/profile/BotAvatar_Dark_H.ase_layer_tex"},
	"bw": 
		{"easy": "res://assets/sprites/ui/all/profile/BotAvatar_BW_E.ase_layer_tex",
		"normal": "res://assets/sprites/ui/all/profile/BotAvatar_BW_M.ase_layer_tex",
		"hard": "res://assets/sprites/ui/all/profile/BotAvatar_BW_H.ase_layer_tex"},
}

var _rect: TextureRect
var _label: Label
var _bot_difficulty: String = ""


func _init(rect: TextureRect, label: Label) -> void:
	_rect = rect
	_label = label
	if _rect != null:
		# Картинка всегда 100x100 и не растягивается.
		_rect.custom_minimum_size = Vector2(AVATAR_SIZE, AVATAR_SIZE)
		_rect.size = Vector2(AVATAR_SIZE, AVATAR_SIZE)
		_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_rect.clip_contents = true


func show_bot(game_id: String, difficulty: String) -> void:
	_bot_difficulty = difficulty
	if _label != null:
		_label.text = "%sBot-%s" % [game_id, difficulty]  # например chess-hard
	_apply_bot_texture()
	# Смена темы -> другой набор спрайтов.
	if not SettingsApplier.theme_applied.is_connected(_on_theme_applied):
		SettingsApplier.theme_applied.connect(_on_theme_applied)


func show_player(nickname: String, texture: Texture2D) -> void:
	_bot_difficulty = ""
	if _label != null:
		_label.text = nickname
	if _rect != null and texture != null:
		_rect.texture = texture


func _on_theme_applied(_theme_id: String) -> void:
	if _bot_difficulty.is_empty() or not is_instance_valid(_rect):
		return
	_apply_bot_texture()


func _apply_bot_texture() -> void:
	if _rect == null:
		return
	var theme_id: String = SettingsApplier.theme_id
	var by_theme: Dictionary = BOT_AVATARS.get(theme_id, BOT_AVATARS["dark"])
	var path: String = by_theme.get(_bot_difficulty, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		push_warning("OpponentCard: нет спрайта бота (%s, %s): %s" % [theme_id, _bot_difficulty, path])
		return
	_rect.texture = load(path)
