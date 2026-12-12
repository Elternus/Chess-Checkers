extends Control
## Шашки против бота: русские / английские, обычная игра / поддавки, 3 сложности.
## Правила и поиск работают на CheckersRules (без узлов сцены), поэтому бот быстрый.
##
## GameSession:
##   selected_variant — "english" | "russian"; selected_checkers_variant — "giveaway" | "classic"
##   selected_difficulty — "easy" | "normal" | "hard"
##   selected_color — цвет ИГРОКА: "white" | "black" | "random"
##   selected_checkers_first_move — "host" (первым ходит игрок) | "client" (первым ходит бот)
##                                  | "random" | "nope" (первые белые)

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (в пикселях, не больше 30).
@export var board_border_width: float = 22.0
@export var board: GridContainer
@export var status_label: Label
@export var return_button: Button
@export var restart_button: Button

@export_group("Соперник")
@export var opponent_rect: TextureRect   # спрайт бота 100x100
@export var opponent_label: Label        # название бота

@export_group("Анимации шашек")
@export var white_checker_animation: String = "Шашка_Б"
@export var black_checker_animation: String = "Шашка_Ч"
@export var white_king_animation: String = "Дамка_Б"
@export var black_king_animation: String = "Дамка_Ч"

@export_group("Анимация выбора первого хода")
@export var start_animation: AnimatedSprite2D
@export var animation_panel: Panel
@export var start_animation_white_first: String = "white_first"
@export var start_animation_black_first: String = "black_first"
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

# --- настройки сложности ---
# depth — максимальная глубина итеративного поиска, time_ms — лимит времени на ход,
# tolerance — допуск оценки для случайного выбора среди почти равных ходов,
# random_moves — сколько первых ходов бота выбирается случайно в пределах допуска.
const DIFFICULTY: Dictionary = {
	"easy": {"depth": 1, "time_ms": 300, "tolerance": 60, "random_moves": 999},
	"normal": {"depth": 4, "time_ms": 800, "tolerance": 15, "random_moves": 2},
	"hard": {"depth": 10, "time_ms": 2000, "tolerance": 15, "random_moves": 2},
}

# --- оценка позиции ---
const WIN_SCORE: int = 100000
const INF_SCORE: int = 1000000
const MAN_VALUE: int = 100
const ADVANCE_BONUS: int = 6
const CENTER_BONUS: int = 4
const BACK_RANK_BONUS: int = 8
const KING_VALUE_RUSSIAN: int = 320
const KING_VALUE_ENGLISH: int = 200

var rules: CheckersRules
var checker_scene: PackedScene
var board_notation: BoardNotation = null
var opponent_card: OpponentCard = null
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

var variant_id: String = "russian"
var is_giveaway: bool = false
var difficulty: String = "normal"
var intro_enabled: bool = true       # анимация только при "random" и "nope"

var bot_is_white: bool = false
var bot_move_count: int = 0
var bot_thinking: bool = false

var cells: Array[Button] = []
var piece_nodes: Array = []
var board_flipped: bool = false

var legal_moves: Array[Dictionary] = []
var selected_idx: int = -1
var selected_prefix: Array[int] = []
var last_from: int = -1
var last_to: int = -1

var game_over: bool = false
var busy: bool = false
var intro_playing: bool = false
var generation: int = 0
var position_counts: Dictionary = {}
var stats_recorded: bool = false

# --- состояние поиска ---
var search_deadline_ms: int = 0
var search_aborted: bool = false
var search_nodes: int = 0
var search_ply_limit: int = 0


func _ready() -> void:
	randomize()
	read_game_settings()

	checker_scene = GameData.get_checkers_scene()
	if checker_scene == null:
		push_error("CheckersGameBot: GameData не загрузил префаб шашек.")
		return

	rules = CheckersRules.new()
	rules.configure(variant_id, is_giveaway)

	setup_interface()
	create_board()
	setup_opponent_card()

	if restart_button != null:
		restart_button.pressed.connect(_on_restart_button_pressed)

	start_new_game(intro_enabled)


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")


func _on_restart_button_pressed() -> void:
	if intro_playing:
		return
	# Рестарт — без анимации.
	start_new_game(false)


func read_game_settings() -> void:
	variant_id = "english" if str(GameSession.selected_variant).to_lower() == "english" else "russian"
	is_giveaway = str(GameSession.selected_checkers_variant).to_lower() == "giveaway"

	difficulty = str(GameSession.selected_difficulty).to_lower()
	if not DIFFICULTY.has(difficulty):
		difficulty = "normal"

	# Если первый ход задан явно, анимация выбора не нужна.
	var first_move: String = str(GameSession.selected_checkers_first_move).to_lower()
	intro_enabled = not (first_move == "host" or first_move == "client")


## Цвет бота: игрок выбирает свой цвет; при "random" выбор делается заново на каждой партии.
func resolve_colors() -> void:
	match str(GameSession.selected_color).to_lower():
		"white":
			bot_is_white = false
		"black":
			bot_is_white = true
		_:
			bot_is_white = randf() < 0.5


## Кто ходит первым (true — белые).
func resolve_first_color() -> bool:
	match str(GameSession.selected_checkers_first_move).to_lower():
		"host":
			return not bot_is_white   # первым ходит игрок
		"client":
			return bot_is_white       # первым ходит бот
		"nope":
			return true
		_:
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


func setup_opponent_card() -> void:
	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	opponent_card.show_bot("checkers", GameSession.selected_difficulty)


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


## Шашки игрока всегда снизу: если игрок чёрными (бот белыми), доска переворачивается.
func flip_board(flipped: bool) -> void:
	if board_flipped == flipped:
		return
	board_flipped = flipped

	for visual_index in range(BOARD_SIZE * BOARD_SIZE):
		var logical_index: int = visual_index
		if flipped:
			logical_index = BOARD_SIZE * BOARD_SIZE - 1 - visual_index
		board.move_child(cells[logical_index], visual_index)
	board.queue_sort()

	if board_notation != null:
		board_notation.set_flipped(flipped)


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
		push_error("CheckersGameBot: в префабе не найден AnimatedSprite2D.")
		instance.queue_free()
		return null
	apply_piece_look(instance, is_white, is_king)

	var visual := visual_of(instance)
	visual.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	visual.scale = PIECE_SCALE
	visual.z_index = 1
	cell.add_child(instance)
	return instance


func apply_piece_look(instance: Node, is_white: bool, is_king: bool) -> void:
	var sprite := find_animated_sprite(instance)
	if sprite == null:
		return
	var animation_name := get_checker_animation(is_white, is_king, sprite)
	if animation_name.is_empty():
		push_error("CheckersGameBot: не найдена анимация шашки. Доступны: " + str(sprite.sprite_frames.get_animation_names()))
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
	bot_thinking = false
	game_over = false
	stats_recorded = false
	bot_move_count = 0

	rules.reset()
	resolve_colors()
	flip_board(bot_is_white)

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
	if rules.white_to_move == bot_is_white:
		make_bot_move()


func play_start_animation(white_first: bool) -> void:
	if start_animation == null:
		return

	var animation_name: String = start_animation_white_first if white_first else start_animation_black_first
	var frames := start_animation.sprite_frames
	if frames == null or not frames.has_animation(animation_name):
		push_warning("CheckersGameBot: у start_animation нет анимации '%s'." % animation_name)
		start_animation.hide()
		animation_panel.hide()
		return

	await get_tree().process_frame
	if not is_inside_tree():
		return

	start_animation.z_index = 50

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
	if game_over or busy or intro_playing or bot_thinking:
		return
	if rules.white_to_move == bot_is_white:
		return  # сейчас ход бота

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
			refresh_highlights()
			return

		if index == selected_idx:
			clear_selection()
			return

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
	var key: String = rules.position_key()
	var count: int = int(position_counts.get(key, 0)) + 1
	position_counts[key] = count
	if count >= 3:
		finish_game("Ничья!\nТроекратное повторение\nпозиции", "draw")
		return

	legal_moves = rules.get_legal_moves()
	var result: String = rules.evaluate(legal_moves)
	if result == "white":
		finish_game("Победили белые", "white")
	elif result == "black":
		finish_game("Победили чёрные", "black")
	elif result == "draw":
		finish_game("Ничья!\nДолго нет взятий\nи ходов шашек", "draw")
	else:
		refresh_highlights()
		update_status()
		# Если теперь ход бота — запускаем поиск.
		if rules.white_to_move == bot_is_white:
			call_deferred("make_bot_move")


## Итог партии: показывает результат, блокирует доску и пишет статистику (один раз за партию).
## winner — "white", "black" или "draw".
func finish_game(text: String, winner: String = "draw") -> void:
	AudioManager.play("game_end")
	game_over = true
	bot_thinking = false
	status_label.text = text
	set_board_enabled(false)
	selected_idx = -1
	selected_prefix.clear()
	refresh_highlights()

	if stats_recorded:
		return
	stats_recorded = true

	var player_is_white: bool = not bot_is_white
	var outcome: String = "draw"
	if winner == "white" or winner == "black":
		outcome = "win" if (winner == "white") == player_is_white else "loss"
	PlayerStats.record_game("checkers", get_stats_mode(), "bot", outcome, GameSession.selected_difficulty)

	if outcome == "win":
		var variant_prefix := "checkers_russian" if variant_id == "russian" else "checkers_english"
		var checkers_variant := "giveaway" if is_giveaway else "classic"
		var difficulty_suffix := str(GameSession.selected_difficulty)
		var achievement_id := "%s_%s_%s_win" % [variant_prefix, checkers_variant, difficulty_suffix]
		GameData.unlock_achievement(achievement_id)

## Режим партии для истории в профиле (ключи локализации: MODE_GIVEAWAY, MODE_CLASSIC).
func get_stats_mode() -> String:
	return "giveaway" if is_giveaway else "classic"


func update_status() -> void:
	if game_over:
		return
	var must_capture: bool = false
	for move in legal_moves:
		if not (move["captured"] as Array).is_empty():
			must_capture = true
			break

	var text: String = "Ход белых" if rules.white_to_move else "Ход чёрных"
	if rules.white_to_move == bot_is_white:
		text += "\nБот думает..."
	else:
		text += "\nВаш ход"
		if must_capture:
			text += ". Нужно бить"
	status_label.text = text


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


# ---------------------------------------------------------------- ход бота

func make_bot_move() -> void:
	var current_generation: int = generation
	if game_over or bot_thinking or busy or intro_playing:
		return
	if rules.white_to_move != bot_is_white:
		return

	bot_thinking = true
	update_status()

	# Даём Godot один кадр на обновление интерфейса перед синхронным поиском.
	await get_tree().process_frame
	if current_generation != generation or not is_inside_tree():
		return

	var started: int = Time.get_ticks_msec()
	var best_move: Dictionary = find_best_move()
	print("Бот (шашки): ход найден за ", Time.get_ticks_msec() - started, " мс, узлов: ", search_nodes)

	bot_thinking = false
	if best_move.is_empty():
		return

	await perform_move(best_move)


## Итеративный поиск с альфа-бета отсечением (негамакс). Работает на логике CheckersRules,
## ходы на самом поле не выполняются.
func find_best_move() -> Dictionary:
	var moves: Array[Dictionary] = rules.get_legal_moves()
	if moves.is_empty():
		return {}
	bot_move_count += 1
	if moves.size() == 1:
		return moves[0]

	var config: Dictionary = DIFFICULTY[difficulty]
	var max_depth: int = int(config["depth"])
	var tolerance: int = int(config["tolerance"]) if bot_move_count <= int(config["random_moves"]) else 0

	search_deadline_ms = Time.get_ticks_msec() + int(config["time_ms"])
	search_aborted = false
	search_nodes = 0

	var best_move: Dictionary = moves[0]
	var scores: Array[int] = []
	var scored_moves: Array[Dictionary] = []   # порядок ходов, которому соответствуют scores

	for depth in range(1, max_depth + 1):
		search_ply_limit = depth + 6

		# Лучший ход прошлой итерации проверяем первым.
		var front: int = moves.find(best_move)
		if front > 0:
			var swap: Dictionary = moves[0]
			moves[0] = moves[front]
			moves[front] = swap

		var iteration_order: Array[Dictionary] = moves.duplicate()
		var iteration_scores: Array[int] = []
		var iteration_best: int = -INF_SCORE
		var iteration_best_move: Dictionary = moves[0]

		for move in moves:
			var score: int
			var undo: Dictionary = rules.apply_move(move)

			# Ход, после которого позиция повторится в третий раз, — ничья (оценка 0):
			# бот избегает её, когда выигрывает, и выбирает, когда проигрывает.
			if int(position_counts.get(rules.position_key(), 0)) >= 2:
				score = 0
			else:
				var alpha: int = iteration_best - tolerance
				score = -negamax(depth - 1, -INF_SCORE, -alpha, 1)

			rules.undo_move(undo)
			if search_aborted:
				break

			iteration_scores.append(score)
			if score > iteration_best:
				iteration_best = score
				iteration_best_move = move

		# Недосчитанную итерацию отбрасываем и оставляем результат прошлой глубины.
		if search_aborted:
			break

		best_move = iteration_best_move
		scores = iteration_scores
		scored_moves = iteration_order

		# Найден форсированный выигрыш — дальше искать незачем.
		if iteration_best >= WIN_SCORE - 100:
			break

	# Случайный выбор среди ходов, почти равных по оценке.
	if tolerance > 0 and scores.size() == scored_moves.size() and not scores.is_empty():
		var best_score: int = -INF_SCORE
		for score in scores:
			best_score = maxi(best_score, score)
		var candidates: Array[Dictionary] = []
		for i in range(scored_moves.size()):
			if scores[i] > best_score - tolerance:
				candidates.append(scored_moves[i])
		if not candidates.is_empty():
			best_move = candidates[randi_range(0, candidates.size() - 1)]

	return best_move


## Оценка позиции для стороны, которая ходит (чем больше, тем лучше ей).
func negamax(depth: int, alpha: int, beta: int, ply: int) -> int:
	search_nodes += 1
	if (search_nodes & 255) == 0 and Time.get_ticks_msec() >= search_deadline_ms:
		search_aborted = true
	if search_aborted:
		return 0

	var moves: Array[Dictionary] = rules.get_legal_moves()
	if moves.is_empty():
		# Нет ходов: сторона проигрывает (в поддавках — выигрывает). Быстрые победы лучше.
		return (WIN_SCORE - ply) if rules.giveaway else -(WIN_SCORE - ply)
	if rules.quiet_plies >= CheckersRules.QUIET_PLIES_LIMIT:
		return 0

	var has_capture: bool = not (moves[0]["captured"] as Array).is_empty()
	if depth <= 0:
		# Не обрываем поиск посреди обязательных взятий (кроме предела расширения).
		if not has_capture or ply >= search_ply_limit:
			return static_eval_for_side_to_move()

	# Взятия с большим числом побитых — первыми.
	if has_capture and moves.size() > 1:
		moves.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (a["captured"] as Array).size() > (b["captured"] as Array).size()
		)

	var best: int = -INF_SCORE
	for move in moves:
		var undo: Dictionary = rules.apply_move(move)
		var score: int = -negamax(depth - 1, -beta, -alpha, ply + 1)
		rules.undo_move(undo)
		if search_aborted:
			return 0

		if score > best:
			best = score
		if best > alpha:
			alpha = best
		if alpha >= beta:
			break
	return best


func static_eval_for_side_to_move() -> int:
	var score: int = static_eval_white()
	return score if rules.white_to_move else -score


## Оценка с точки зрения белых. В поддавках цель обратная, поэтому знак меняется.
func static_eval_white() -> int:
	var score: int = 0
	var king_value: int = KING_VALUE_RUSSIAN if rules.flying_kings else KING_VALUE_ENGLISH

	for i in range(BOARD_SIZE * BOARD_SIZE):
		var value: int = rules.board[i]
		if value == 0:
			continue
		var row: int = i >> 3
		var column: int = i & 7
		var piece_value: int = 0

		if absi(value) == 1:
			var advance: int = (7 - row) if value > 0 else row
			piece_value = MAN_VALUE + advance * ADVANCE_BONUS
			if column >= 2 and column <= 5:
				piece_value += CENTER_BONUS
			if (value > 0 and row == 7) or (value < 0 and row == 0):
				piece_value += BACK_RANK_BONUS
		else:
			# Дамка лучше всего чувствует себя ближе к центру.
			piece_value = king_value - int((absf(column - 3.5) + absf(row - 3.5)) * 2.0)

		score += piece_value if value > 0 else -piece_value

	return -score if rules.giveaway else score
