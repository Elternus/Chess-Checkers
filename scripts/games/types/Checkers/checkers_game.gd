extends Control
## Шашки на одном устройстве: русские / английские, обычная игра / поддавки.
## Вся логика правил — в CheckersRules (checkers_rules.gd), здесь только сцена.

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (в пикселях, не больше 30).
@export var board_border_width: float = 22.0
@export var board: GridContainer
@export var status_label: Label
@export var return_button: Button
## Необязательная кнопка рестарта.
@export var restart_button: Button

@export_group("Анимации шашек")
@export var white_checker_animation: String = "Шашка_Б"
@export var black_checker_animation: String = "Шашка_Ч"
@export var white_king_animation: String = "Дамка_Б"
@export var black_king_animation: String = "Дамка_Ч"

@export_group("Анимация выбора первого хода")
## AnimatedSprite2D в сцене; ставится в центр доски сам. Анимации не должны зацикливаться.
@export var start_animation: AnimatedSprite2D
@export var animation_panel: Panel
## Анимация, которая заканчивается «первыми ходят белые».
@export var start_animation_white_first: String = "white_first"
## Анимация, которая заканчивается «первыми ходят чёрные».
@export var start_animation_black_first: String = "black_first"
## Сколько секунд держать последний кадр.
@export var start_animation_hold_time: float = 0.6
@export var start_animation_hide_after: bool = true
@export_group("")

const BOARD_SIZE: int = 8
const CELL_SIZE: int = 60
const PIECE_SCALE: Vector2 = Vector2(1.8, 1.8)
const MOVE_ANIM_TIME: float = 0.22

const LIGHT_COLOR: Color = Color("#F0D9B5")
const DARK_COLOR: Color = Color("#B58863")
const SELECT_COLOR: Color = Color("#E8C547")
const LAST_MOVE_COLOR: Color = Color("#A5A5A5")
const HINT_COLOR: Color = Color("#55B88A")

var rules: CheckersRules
var checker_scene: PackedScene
var board_notation: BoardNotation = null
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

var variant_id: String = "russian"   # "russian" | "english"
var is_giveaway: bool = false

var cells: Array[Button] = []        # индекс = row * 8 + column
var piece_nodes: Array = []          # индекс клетки -> экземпляр префаба шашки или null

var legal_moves: Array[Dictionary] = []
var selected_idx: int = -1
var selected_prefix: Array[int] = [] # уже выбранные промежуточные клетки серии взятий
var last_from: int = -1
var last_to: int = -1

var game_over: bool = false
var busy: bool = false               # идёт анимация хода
var intro_playing: bool = false      # идёт анимация выбора первого хода
var generation: int = 0              # увеличивается при каждой новой партии
var position_counts: Dictionary = {}


func _ready() -> void:
	randomize()
	read_game_settings()

	checker_scene = GameData.get_checkers_scene()
	if checker_scene == null:
		push_error("CheckersGame: GameData не загрузил префаб шашек.")
		return

	rules = CheckersRules.new()
	rules.configure(variant_id, is_giveaway)

	setup_interface()
	create_board()

	if restart_button != null:
		restart_button.pressed.connect(_on_restart_button_pressed)

	# Первая партия — с анимацией выбора первого хода.
	start_new_game(true)


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")


func _on_restart_button_pressed() -> void:
	if intro_playing:
		return
	# Рестарт — без анимации.
	start_new_game(false)


## Читает вид и разновидность шашек из GameSession:
##   selected_variant — "english" | "russian"; selected_checkers_variant — "giveaway" | "classic".
func read_game_settings() -> void:
	variant_id = "english" if str(GameSession.selected_variant).to_lower() == "english" else "russian"
	is_giveaway = str(GameSession.selected_checkers_variant).to_lower() == "giveaway"


## Кто ходит первым (true — белые), по GameSession.selected_checkers_first_move:
## "nope" — первые белые, всё остальное ("random") — случайно. Одинаково для всех разновидностей.
func resolve_first_color() -> bool:
	if str(GameSession.selected_checkers_first_move).to_lower() == "nope":
		return true
	return randf() < 0.5


# ---------------------------------------------------------------- интерфейс и доска

func setup_interface() -> void:
	board.columns = BOARD_SIZE
	board.add_theme_constant_override("h_separation", 0)
	board.add_theme_constant_override("v_separation", 0)
	board.custom_minimum_size = Vector2(480, 480)
	board.set_anchors_preset(Control.PRESET_CENTER)
	board.offset_left = -240
	board.offset_top = -220
	board.offset_right = 240
	board.offset_bottom = 260

	board_notation = BoardNotation.create_for(board, board_border_width, CELL_SIZE, BOARD_SIZE)

	if start_animation != null:
		start_animation.hide()
		animation_panel.hide()


func create_board() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()
	cells.clear()
	piece_nodes.clear()

	for row in range(BOARD_SIZE):
		for column in range(BOARD_SIZE):
			var index: int = row * BOARD_SIZE + column
			var cell := Button.new()
			cell.name = "Cell_%d_%d" % [row, column]
			cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
			cell.focus_mode = Control.FOCUS_NONE
			cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER

			var color: Color = LIGHT_COLOR if (row + column) % 2 == 0 else DARK_COLOR
			set_cell_color(cell, color)
			cell.set_meta("base_color", color)
			cell.pressed.connect(_on_cell_pressed.bind(index))

			board.add_child(cell)
			cells.append(cell)
			piece_nodes.append(null)


func set_cell_color(cell: Button, color: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_border_width_all(0)
	style.set_content_margin_all(0)
	cell.add_theme_stylebox_override("normal", style)
	cell.add_theme_stylebox_override("hover", style)
	cell.add_theme_stylebox_override("pressed", style)
	cell.add_theme_stylebox_override("focus", style)
	cell.add_theme_stylebox_override("disabled", style)


func set_board_enabled(enabled: bool) -> void:
	for cell in cells:
		cell.disabled = not enabled


# ---------------------------------------------------------------- шашки на доске

func rebuild_pieces() -> void:
	for i in range(piece_nodes.size()):
		var node = piece_nodes[i]
		if node != null and is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
		piece_nodes[i] = null

	for i in range(BOARD_SIZE * BOARD_SIZE):
		var value: int = rules.board[i]
		if value != 0:
			piece_nodes[i] = spawn_piece(cells[i], value > 0, absi(value) == 2)


func spawn_piece(cell: Button, is_white: bool, is_king: bool) -> Node:
	var instance := checker_scene.instantiate()
	if find_animated_sprite(instance) == null:
		push_error("CheckersGame: в префабе не найден AnimatedSprite2D.")
		instance.queue_free()
		return null
	apply_piece_look(instance, is_white, is_king)

	var visual := visual_of(instance)
	visual.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	visual.scale = PIECE_SCALE
	visual.z_index = 1
	cell.add_child(instance)
	return instance


## Выставляет анимацию шашки/дамки нужного цвета.
func apply_piece_look(instance: Node, is_white: bool, is_king: bool) -> void:
	var sprite := find_animated_sprite(instance)
	if sprite == null:
		return
	var animation_name := get_checker_animation(is_white, is_king, sprite)
	if animation_name.is_empty():
		push_error("CheckersGame: не найдена анимация шашки. Доступны: " + str(sprite.sprite_frames.get_animation_names()))
		return
	sprite.animation = animation_name
	sprite.frame = 0
	sprite.stop()


func visual_of(instance: Node) -> Node2D:
	if instance is Node2D:
		return instance as Node2D
	return find_animated_sprite(instance)


func find_animated_sprite(node: Node) -> AnimatedSprite2D:
	if node is AnimatedSprite2D:
		return node as AnimatedSprite2D
	for child in node.get_children():
		var found := find_animated_sprite(child)
		if found != null:
			return found
	return null


func get_checker_animation(is_white: bool, is_king: bool, sprite: AnimatedSprite2D) -> String:
	var configured: String
	if is_white:
		configured = white_king_animation if is_king else white_checker_animation
	else:
		configured = black_king_animation if is_king else black_checker_animation

	var frames := sprite.sprite_frames
	if frames == null:
		return ""
	if not configured.is_empty() and frames.has_animation(configured):
		return configured

	# Запасной вариант: ищем подходящую анимацию по названию.
	for animation_name in frames.get_animation_names():
		var normalized: String = String(animation_name).to_lower()
		var side_matches: bool
		if is_white:
			side_matches = normalized.contains("б") or normalized.contains("бел") or normalized.contains("white")
		else:
			side_matches = normalized.contains("ч") or normalized.contains("черн") or normalized.contains("black")
		var type_matches: bool
		if is_king:
			type_matches = normalized.contains("дам") or normalized.contains("корол") or normalized.contains("king")
		else:
			type_matches = normalized.contains("шаш") or normalized.contains("checker") or normalized.contains("piece")
		if side_matches and type_matches:
			return animation_name
	return ""


# ---------------------------------------------------------------- начало партии

func start_new_game(play_intro: bool) -> void:
	AudioManager.play("game_start")
	generation += 1
	var current_generation: int = generation

	busy = false
	game_over = false
	rules.reset()

	var white_first: bool = resolve_first_color()
	rules.white_to_move = white_first

	selected_idx = -1
	selected_prefix.clear()
	last_from = -1
	last_to = -1

	position_counts.clear()
	position_counts[rules.position_key()] = 1

	rebuild_pieces()
	legal_moves = rules.get_legal_moves()
	refresh_highlights()

	if play_intro:
		intro_playing = true
		set_board_enabled(false)
		status_label.text = "Определяем, кто\nходит первым..."
		await play_start_animation(white_first)
		if current_generation != generation or not is_inside_tree():
			return
		intro_playing = false

	set_board_enabled(true)
	update_status()


func play_start_animation(white_first: bool) -> void:
	if start_animation == null:
		return

	var animation_name: String = start_animation_white_first if white_first else start_animation_black_first
	var frames := start_animation.sprite_frames
	if frames == null or not frames.has_animation(animation_name):
		push_warning("CheckersGame: у start_animation нет анимации '%s'." % animation_name)
		start_animation.hide()
		animation_panel.hide()
		return

	# Ждём кадр, чтобы контейнер доски успел разложить клетки.
	await get_tree().process_frame
	if not is_inside_tree():
		return

	start_animation.z_index = 50

	# Анимация обязана закончиться, иначе сигнал animation_finished не придёт.
	frames.set_animation_loop(animation_name, false)
	start_animation.animation = animation_name
	start_animation.frame = 0
	start_animation.show()
	animation_panel.show()
	start_animation.play()
	await start_animation.animation_finished

	if not is_inside_tree():
		return
	if start_animation_hold_time > 0.0:
		await get_tree().create_timer(start_animation_hold_time).timeout
	if is_instance_valid(start_animation) and start_animation_hide_after:
		start_animation.hide()
		animation_panel.hide()


# ---------------------------------------------------------------- ввод игрока

func _on_cell_pressed(index: int) -> void:
	if game_over or busy or intro_playing:
		return

	# 1. Продолжение или завершение хода выбранной шашки.
	if selected_idx != -1:
		var candidates: Array[Dictionary] = []
		for move in legal_moves:
			if move_matches_prefix(move) and int((move["path"] as Array)[selected_prefix.size()]) == index:
				candidates.append(move)

		if not candidates.is_empty():
			selected_prefix.append(index)
			for move in candidates:
				if (move["path"] as Array).size() == selected_prefix.size():
					perform_move(move)
					return
			# Серия взятий ещё не закончена: ждём следующую клетку.
			refresh_highlights()
			return

		if index == selected_idx:
			clear_selection()
			return

	# 2. Выбор своей шашки (только у той, у которой есть допустимый ход).
	var value: int = rules.board[index]
	if value != 0 and (value > 0) == rules.white_to_move:
		for move in legal_moves:
			if int(move["from"]) == index:
				selected_idx = index
				selected_prefix.clear()
				refresh_highlights()
				return

	clear_selection()


func move_matches_prefix(move: Dictionary) -> bool:
	if int(move["from"]) != selected_idx:
		return false
	var path: Array = move["path"]
	if path.size() <= selected_prefix.size():
		return false
	for i in range(selected_prefix.size()):
		if int(path[i]) != selected_prefix[i]:
			return false
	return true


func clear_selection() -> void:
	selected_idx = -1
	selected_prefix.clear()
	refresh_highlights()


## Клетки, на которые можно сделать следующий шаг выбранной шашкой.
func get_next_targets() -> Array[int]:
	var targets: Array[int] = []
	if selected_idx == -1:
		return targets
	for move in legal_moves:
		if move_matches_prefix(move):
			var square: int = int((move["path"] as Array)[selected_prefix.size()])
			if not targets.has(square):
				targets.append(square)
	return targets


# ---------------------------------------------------------------- выполнение хода

func perform_move(move: Dictionary) -> void:
	var current_generation: int = generation
	busy = true

	selected_idx = -1
	selected_prefix.clear()

	# Логика обновляется сразу, анимация только догоняет.
	var undo: Dictionary = rules.apply_move(move)
	var captured_count: int = (undo.get("captured", []) as Array).size()
	if captured_count > 1:
		AudioManager.play("multi_capture")
	elif captured_count == 1:
		AudioManager.play("capture")
	else:
		AudioManager.play("move")
	if bool(undo.get("promoted", false)):
		AudioManager.play("promotion")
	last_from = int(move["from"])
	last_to = int((move["path"] as Array).back())
	refresh_highlights()

	await animate_move(move, bool(undo["promoted"]))
	if current_generation != generation or not is_inside_tree():
		return

	busy = false
	after_move()


func animate_move(move: Dictionary, promoted: bool) -> void:
	var origin: int = int(move["from"])
	var path: Array = move["path"]
	var captured: Array = move["captured"]
	var destination: int = int(path.back())

	var node = piece_nodes[origin]
	piece_nodes[origin] = null
	if node == null or not is_instance_valid(node):
		return

	var visual := visual_of(node)
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	cells[destination].add_child(node)

	# Шашка едет по клеткам приземления; побитые исчезают в момент прыжка.
	visual.position = local_position(origin, destination)
	visual.z_index = 5

	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	for i in range(path.size()):
		tween.tween_property(visual, "position", local_position(int(path[i]), destination), MOVE_ANIM_TIME)
		if i < captured.size():
			tween.tween_callback(remove_piece_node.bind(int(captured[i])))
	await tween.finished

	if not is_instance_valid(node):
		return
	visual.z_index = 1
	piece_nodes[destination] = node
	if promoted:
		apply_piece_look(node, rules.board[destination] > 0, true)


## Положение центра клетки cell_index в координатах клетки relative_to.
func local_position(cell_index: int, relative_to: int) -> Vector2:
	return (
		cells[cell_index].global_position
		- cells[relative_to].global_position
		+ Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	)


func remove_piece_node(index: int) -> void:
	var node = piece_nodes[index]
	piece_nodes[index] = null
	if node != null and is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()


func after_move() -> void:
	# Троекратное повторение позиции.
	var key: String = rules.position_key()
	var count: int = int(position_counts.get(key, 0)) + 1
	position_counts[key] = count
	if count >= 3:
		finish_game("Ничья!\nТроекратное повторение\nпозиции")
		return

	legal_moves = rules.get_legal_moves()
	var result: String = rules.evaluate(legal_moves)
	if result == "white":
		finish_game("Победили белые")
	elif result == "black":
		finish_game("Победили чёрные")
	elif result == "draw":
		finish_game("Ничья!\nДолго нет взятий\nи ходов шашек")
	else:
		refresh_highlights()
		update_status()


## Итог партии. Статистика в профиль здесь не пишется (как и в шахматах на одном устройстве).
func finish_game(text: String) -> void:
	AudioManager.play("game_end")
	game_over = true
	status_label.text = text
	set_board_enabled(false)
	selected_idx = -1
	selected_prefix.clear()
	refresh_highlights()


func update_status() -> void:
	if game_over:
		return
	var must_capture: bool = false
	for move in legal_moves:
		if not (move["captured"] as Array).is_empty():
			must_capture = true
			break

	var side: String = "белых" if rules.white_to_move else "чёрных"
	if must_capture:
		status_label.text = "Ход %s\nНужно бить" % side
	else:
		status_label.text = "Ход " + side


# ---------------------------------------------------------------- подсветка

func refresh_highlights() -> void:
	var targets: Array[int] = get_next_targets()
	for i in range(cells.size()):
		var cell: Button = cells[i]
		var color: Color = cell.get_meta("base_color")
		if i == last_from or i == last_to:
			color = LAST_MOVE_COLOR
		if i == selected_idx or selected_prefix.has(i):
			color = SELECT_COLOR
		set_cell_color(cell, color)
		update_hint_marker(cell, show_move_hints and targets.has(i))


func update_hint_marker(cell: Button, is_visible_now: bool) -> void:
	var marker := cell.get_node_or_null("MoveMarker") as Panel
	if not is_visible_now:
		if marker != null:
			marker.visible = false
		return

	if marker == null:
		marker = Panel.new()
		marker.name = "MoveMarker"
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.z_index = 10
		marker.anchor_left = 0.5
		marker.anchor_top = 0.5
		marker.anchor_right = 0.5
		marker.anchor_bottom = 0.5
		marker.offset_left = -7
		marker.offset_top = -7
		marker.offset_right = 7
		marker.offset_bottom = 7
		var style := StyleBoxFlat.new()
		style.bg_color = HINT_COLOR
		style.set_corner_radius_all(7)
		marker.add_theme_stylebox_override("panel", style)
		cell.add_child(marker)
	marker.visible = true
