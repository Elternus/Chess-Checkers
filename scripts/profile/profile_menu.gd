extends Control
## Экран профиля. Две группы:
##  1) Информация: фото (всегда квадратное), ник, кнопка выбора фото.
##  2) Статистика: 6 счётов "победы / поражения / ничьи" и 5 последних партий.
## Данные берёт из GameData (ник, путь к фото) и PlayerStats (статистика).

const AVATAR_DIR := "user://profile"
const AVATAR_SIZE := 100            # сторона сохраняемого фото в пикселях
const NICKNAME_MAX_LENGTH := 16
const MAIN_MENU_SCENE := "res://scenes/main/main_menu.tscn"

# ---- Группа "Информация" ----
@export var avatar_rect: TextureRect
@export var nickname_edit: LineEdit
@export var choose_photo_button: Button
@export var return_button: Button
## Картинка, пока фото не выбрано.
@export var default_avatar: Texture2D
## Сторона квадрата, в котором показывается фото (в пикселях экрана).
@export var avatar_display_size: int = 100

# ---- Группа "Статистика": шесть подписей "победы / поражения / ничьи" ----
@export var chess_bot_label: Label
@export var chess_player_label: Label
@export var checkers_bot_label: Label
@export var checkers_player_label: Label
@export var chapaev_bot_label: Label
@export var chapaev_player_label: Label
## VBoxContainer с 5 строками (любые контейнеры, например Panel). Внутри каждой строки
## скрипт сам находит все Label (в порядке следования в дереве узлов, на любой глубине):
## 1-й — название партии, 2-й — соперник, 3-й — исход.
@export var recent_box: VBoxContainer

var _total_labels: Dictionary = {}
var _file_dialog: FileDialog


func _ready() -> void:
	_total_labels = {
		"chess_bot": chess_bot_label,
		"chess_player": chess_player_label,
		"checkers_bot": checkers_bot_label,
		"checkers_player": checkers_player_label,
		"chapaev_bot": chapaev_bot_label,
		"chapaev_player": chapaev_player_label,
	}

	_setup_avatar_rect()
	_setup_file_dialog()

	# 1) Показываем текущие данные (сигналы здесь ещё не подключены).
	nickname_edit.max_length = NICKNAME_MAX_LENGTH
	nickname_edit.text = GameData.get_value(GameData.NICKNAME)
	_show_saved_avatar()
	_refresh_stats()

	# 2) Подключаем реакции на действия пользователя.
	nickname_edit.text_submitted.connect(_on_nickname_submitted)
	nickname_edit.focus_exited.connect(_commit_nickname)
	choose_photo_button.pressed.connect(_on_choose_photo_pressed)
	if return_button != null:
		return_button.pressed.connect(_on_return_pressed)
	PlayerStats.stats_changed.connect(_refresh_stats)


func _exit_tree() -> void:
	# Если ник ещё печатали, а экран закрыли — сохраняем.
	_commit_nickname()


## Смена языка: подписи последних партий нужно перевести заново.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_recent()


# ================================================================ информация

## Фото всегда квадратное и одного размера, независимо от настроек в сцене.
func _setup_avatar_rect() -> void:
	var s := Vector2(avatar_display_size, avatar_display_size)
	avatar_rect.custom_minimum_size = s
	avatar_rect.size = s
	avatar_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED  # обрезает, а не растягивает
	avatar_rect.clip_contents = true
	avatar_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	avatar_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _show_saved_avatar() -> void:
	var tex := GameData.load_avatar_texture()
	avatar_rect.texture = tex if tex != null else default_avatar


# ---- ник ----

func _on_nickname_submitted(_text: String) -> void:
	_commit_nickname()
	nickname_edit.release_focus()  # заодно закрывает экранную клавиатуру


func _commit_nickname() -> void:
	var nick := nickname_edit.text.strip_edges()
	if nick.is_empty():
		# Пустой ник не принимаем: возвращаем прежний.
		nick = GameData.get_value(GameData.NICKNAME)
	nickname_edit.text = nick
	GameData.set_value(GameData.NICKNAME, nick)


# ---- фото ----

## Диалог выбора файла создаём в коде, чтобы не добавлять узел в сцену.
func _setup_file_dialog() -> void:
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	# Если платформа умеет системный диалог — будет он, иначе встроенный диалог Godot.
	_file_dialog.use_native_dialog = true
	_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	_file_dialog.file_selected.connect(_on_photo_selected)
	add_child(_file_dialog)


func _on_choose_photo_pressed() -> void:
	_file_dialog.title = tr("PROFILE_CHOOSE_PHOTO")
	var pictures := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if not pictures.is_empty() and DirAccess.dir_exists_absolute(pictures):
		_file_dialog.current_dir = pictures
	_file_dialog.popup_centered_ratio(0.9)


func _on_photo_selected(path: String) -> void:
	_import_avatar(path)


## Читает выбранную картинку, вырезает центральный квадрат, уменьшает до AVATAR_SIZE,
## сохраняет копию в user:// и запоминает путь в GameData.
## Копия нужна, чтобы фото не пропало, если исходный файл удалят или он окажется
## вне доступной приложению области.
func _import_avatar(source_path: String) -> bool:
	var img := Image.load_from_file(source_path)
	if img == null or img.is_empty():
		push_warning("Profile: не удалось открыть изображение " + source_path)
		return false

	var side := mini(img.get_width(), img.get_height())
	var x := int((img.get_width() - side) / 2.0)
	var y := int((img.get_height() - side) / 2.0)
	var square := img.get_region(Rect2i(x, y, side, side))
	square.resize(AVATAR_SIZE, AVATAR_SIZE, Image.INTERPOLATE_LANCZOS)

	DirAccess.make_dir_recursive_absolute(AVATAR_DIR)
	# Имя с временем: путь меняется, поэтому GameData видит изменение и сохраняет его.
	var new_path := "%s/avatar_%d.png" % [AVATAR_DIR, int(Time.get_unix_time_from_system())]
	if square.save_png(new_path) != OK:
		push_warning("Profile: не удалось сохранить фото в " + new_path)
		return false

	var old_path: String = GameData.get_value(GameData.AVATAR_PATH)
	GameData.set_value(GameData.AVATAR_PATH, new_path)
	if old_path.begins_with(AVATAR_DIR) and old_path != new_path:
		DirAccess.remove_absolute(old_path)  # удаляем прежнее фото, чтобы не копились файлы

	avatar_rect.texture = ImageTexture.create_from_image(square)
	return true


# ================================================================ статистика

func _refresh_stats() -> void:
	for category in _total_labels:
		var label: Label = _total_labels[category]
		if label == null:
			continue
		var t := PlayerStats.get_totals(category)
		label.text = "%d / %d / %d" % [t["win"], t["loss"], t["draw"]]  # победы / поражения / ничьи
	_refresh_recent()


func _refresh_recent() -> void:
	if recent_box == null:
		return
	var games := PlayerStats.get_recent()
	var rows := recent_box.get_children()
	for i in rows.size():
		var row := rows[i] as Control
		if row == null:
			continue
		var labels: Array[Label] = []
		_collect_labels(row, labels)
		if i >= games.size() or labels.size() < 3:
			row.visible = false  # партий меньше пяти — лишние строки скрываем
			continue
		row.visible = true
		var g: Dictionary = games[i]
		labels[0].text = _game_title(g)
		labels[1].text = _opponent_text(g)
		labels[2].text = tr(str(g["result"]).to_upper())


## Собирает все Label внутри узла (в глубину, в порядке следования в дереве).
## Для вашей структуры Panel > HBoxContainer > [VBoxContainer > [Game, Enemy], ..., Result]
## получится: Game, Enemy, Result.
func _collect_labels(node: Node, found: Array[Label]) -> void:
	for child in node.get_children():
		if child is Label:
			found.append(child)
		_collect_labels(child, found)


## "шахматы-блиц", "шашки-поддавки" (или просто игра, если режима нет).
func _game_title(g: Dictionary) -> String:
	var title := tr(str(g["game"]).to_upper())
	var mode := str(g.get("mode", ""))
	if not mode.is_empty():
		title += "-" + tr(mode.to_upper())
	return title


## Бот (со сложностью), человек за этим устройством или ник игрока по сети.
func _opponent_text(g: Dictionary) -> String:
	match str(g["opponent_kind"]):
		"bot":
			# Для бота в opponent_name лежит сложность: "easy" / "normal" / "hard".
			# В старых записях её нет — тогда просто "Бот".
			var difficulty := str(g.get("opponent_name", ""))
			if difficulty.is_empty():
				return tr("Bot (NNM)")
			return "%s (%s)" % [tr("Bot"), tr(difficulty.to_upper())]
		"local":
			return tr("Local")
		_:
			var opp_name := str(g.get("opponent_name", ""))
			return opp_name if not opp_name.is_empty() else tr("Network")


# ================================================================ навигация

func _on_return_pressed() -> void:
	_commit_nickname()
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
