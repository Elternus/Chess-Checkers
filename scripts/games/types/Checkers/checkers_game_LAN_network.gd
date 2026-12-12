extends Control
## Шашки по сети (ENet). Хост — единственный источник истины: проверяет ходы клиента
## и рассылает принятые ходы строками ("c3-d4", "c3:e5:g7"). Клиент повторяет их у себя.
## Правила — в CheckersRules (checkers_rules.gd).
##
## GameSession (читает хост):
##   selected_variant — "english" | "russian"; selected_checkers_variant — "giveaway" | "classic"
##   selected_color — цвет ХОСТА: "white" | "black" | "random"
##   selected_checkers_first_move — "host" | "client" | "random" | "nope" (первые белые)

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (в пикселях, не больше 30).
@export var board_border_width: float = 22.0
@export var board: GridContainer
@export var status_label: Label
@export var return_button: Button

@export_group("Соперник")
@export var opponent_rect: TextureRect           # фото соперника 100x100
@export var opponent_label: Label                # ник соперника
@export var default_opponent_avatar: Texture2D   # пока фото не пришло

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
## Играть ли анимацию при реванше (по ТЗ — нет, реванш считается рестартом).
@export var play_intro_on_rematch: bool = false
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
var opponent_card: OpponentCard = null
var opponent_nickname: String = ""
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

var variant_id: String = "russian"
var is_giveaway: bool = false

# --- сеть и партия ---
var network_game: bool = false
var host_is_white: bool = true        # цвет хоста; у клиента противоположный
var first_is_host: bool = true        # кто ходит первым в ТЕКУЩЕЙ партии (при реванше меняется)
var game_started: bool = false        # (хост) клиент уже загрузил сцену, партия пошла
var intro_enabled: bool = true        # играть ли анимацию перед первой партией
var state_received: bool = false      # (клиент) начальное состояние получено
var game_over: bool = false
var game_result: String = ""
var game_winner: String = "draw"      # "white" | "black" | "draw"
var stats_recorded: bool = false
var host_rematch_ready: bool = false
var client_rematch_ready: bool = false
var rematch_request_sent: bool = false

# --- доска ---
var cells: Array[Button] = []         # индекс = row * 8 + column
var piece_nodes: Array = []
var board_flipped: bool = false

var legal_moves: Array[Dictionary] = []
var selected_idx: int = -1
var selected_prefix: Array[int] = []
var last_from: int = -1
var last_to: int = -1

var busy: bool = false                # идёт анимация хода
var intro_playing: bool = false
var move_submitted: bool = false      # свой ход отправлен, ждём его подтверждения
var generation: int = 0               # растёт при каждой новой партии / новом состоянии
var position_counts: Dictionary = {}

# Очередь принятых ходов: {"text": String, "from_host": bool}.
var move_queue: Array[Dictionary] = []
var queue_running: bool = false
var pending_game_over: Dictionary = {}


func _ready() -> void:
	randomize()
	read_game_settings()

	checker_scene = GameData.get_checkers_scene()
	if checker_scene == null:
		push_error("CheckersGameLan: GameData не загрузил префаб шашек.")
		return

	rules = CheckersRules.new()
	rules.configure(variant_id, is_giveaway)

	setup_interface()
	create_board()
	setup_network_game()
	setup_opponent_card()
	set_board_enabled(false)

	if not LanNetwork.client_game_scene_ready.is_connected(_on_client_game_scene_ready):
		LanNetwork.client_game_scene_ready.connect(_on_client_game_scene_ready)

	if not network_game or multiplayer.is_server():
		# Хост: решает цвета и порядок ходов, но начинает, когда клиент загрузит сцену.
		prepare_host_game()
		update_board_orientation()
		if network_game:
			status_label.text = "Ожидаем\nсоперника..."
			# Клиент мог загрузить сцену раньше хоста.
			for peer_id in LanNetwork.ready_game_peers:
				_on_client_game_scene_ready(peer_id)
		else:
			game_started = true
			begin_game(intro_enabled)
	else:
		status_label.text = "Подключение\nк партии..."
		call_deferred("_notify_game_scene_ready")


func _on_return_button_pressed() -> void:
	await leave_network_game()
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")


func _on_surrender_button_pressed() -> void:
	surrender()


func _on_rematch_button_pressed() -> void:
	request_rematch()


func read_game_settings() -> void:
	variant_id = "english" if str(GameSession.selected_variant).to_lower() == "english" else "russian"
	is_giveaway = str(GameSession.selected_checkers_variant).to_lower() == "giveaway"


# ---------------------------------------------------------------- хост: подготовка партии

## Хост решает цвета и порядок ходов по GameSession и расставляет позицию.
func prepare_host_game() -> void:
	match str(GameSession.selected_color).to_lower():
		"white":
			host_is_white = true
		"black":
			host_is_white = false
		_:
			host_is_white = randf() < 0.5

	# Если первый ход задан явно ("host" / "client"), анимация не нужна — партия начинается сразу.
	var first_move: String = str(GameSession.selected_checkers_first_move).to_lower()
	intro_enabled = not (first_move == "host" or first_move == "client")

	match first_move:
		"host":
			first_is_host = true
		"client":
			first_is_host = false
		"nope":
			# Первые белые: ходит тот, кто играет белыми.
			first_is_host = host_is_white
		_:
			first_is_host = randf() < 0.5

	setup_position()


## Расставляет начальную позицию; первым ходит игрок first_is_host.
func setup_position() -> void:
	rules.reset()
	rules.white_to_move = first_mover_is_white()

	selected_idx = -1
	selected_prefix.clear()
	last_from = -1
	last_to = -1
	move_submitted = false

	position_counts.clear()
	position_counts[rules.position_key()] = 1

	rebuild_pieces()
	legal_moves = rules.get_legal_moves()
	refresh_highlights()


func first_mover_is_white() -> bool:
	return host_is_white if first_is_host else not host_is_white


func is_host_authority() -> bool:
	return not network_game or multiplayer.is_server()


func local_is_white() -> bool:
	if network_game and not multiplayer.is_server():
		return not host_is_white
	return host_is_white


func host_color_name() -> String:
	return "white" if host_is_white else "black"


func host_color_word() -> String:
	return "белые" if host_is_white else "чёрные"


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


## Переворачивает доску так, чтобы шашки этого игрока были снизу.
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


func update_board_orientation() -> void:
	flip_board(not local_is_white())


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
		push_error("CheckersGameLan: в префабе не найден AnimatedSprite2D.")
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
		push_error("CheckersGameLan: не найдена анимация шашки. Доступны: " + str(sprite.sprite_frames.get_animation_names()))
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


# ---------------------------------------------------------------- анимация первого хода

## Начинает партию: с анимацией выбора первого хода или сразу.
func begin_game(play_intro: bool) -> void:
	if play_intro:
		AudioManager.play("game_start")
		start_intro()
		return
	set_board_enabled(not game_over)
	update_status()
	process_move_queue()


## Запускает анимацию выбора первого хода; ход разрешён после её окончания.
func start_intro() -> void:
	var current_generation: int = generation
	intro_playing = true
	set_board_enabled(false)
	status_label.text = "Определяем, кто\nходит первым..."

	await play_start_animation(rules.white_to_move)
	if current_generation != generation or not is_inside_tree():
		return

	intro_playing = false
	set_board_enabled(not game_over)
	update_status()
	flush_pending_game_over()
	process_move_queue()


func play_start_animation(white_first: bool) -> void:
	if start_animation == null:
		return

	var animation_name: String = start_animation_white_first if white_first else start_animation_black_first
	var frames := start_animation.sprite_frames
	if frames == null or not frames.has_animation(animation_name):
		push_warning("CheckersGameLan: у start_animation нет анимации '%s'." % animation_name)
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
	if game_over or busy or intro_playing or move_submitted:
		return
	if network_game and not game_started and multiplayer.is_server():
		return
	if rules.white_to_move != local_is_white():
		return  # сейчас ход соперника

	if selected_idx != -1:
		var candidates: Array[Dictionary] = []
		for move in legal_moves:
			if move_matches_prefix(move) and int((move["path"] as Array)[selected_prefix.size()]) == index:
				candidates.append(move)

		if not candidates.is_empty():
			selected_prefix.append(index)
			for move in candidates:
				if (move["path"] as Array).size() == selected_prefix.size():
					submit_local_move(move)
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


# ---------------------------------------------------------------- отправка и приём ходов

## Игрок завершил выбор хода: хост ставит его в очередь, клиент просит хоста.
func submit_local_move(move: Dictionary) -> void:
	var text: String = CheckersRules.move_to_string(move)
	move_submitted = true
	selected_idx = -1
	selected_prefix.clear()
	refresh_highlights()

	if network_game and not multiplayer.is_server():
		rpc_id(1, "rpc_request_move", text)
	else:
		enqueue_move(text, true)


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_move(move_text: String) -> void:
	if not multiplayer.is_server() or game_over:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return
	enqueue_move(move_text, false)


## Хост подтвердил ход (свой или клиента) — клиент повторяет его у себя.
@rpc("authority", "call_remote", "reliable")
func rpc_receive_move(move_text: String) -> void:
	if multiplayer.is_server() or not state_received:
		return
	enqueue_move(move_text, false)


func enqueue_move(text: String, from_host: bool) -> void:
	move_queue.append({"text": text, "from_host": from_host})
	process_move_queue()


## Применяет ходы по очереди; пока идёт анимация, следующие ждут.
func process_move_queue() -> void:
	if queue_running:
		return
	queue_running = true
	var current_generation: int = generation

	while not move_queue.is_empty():
		if intro_playing or game_over:
			break

		var item: Dictionary = move_queue.pop_front()
		var text: String = item["text"]

		if is_host_authority():
			# Проверяем, что ходит тот, чья сейчас очередь.
			var mover_is_white: bool = host_is_white if bool(item["from_host"]) else not host_is_white
			if rules.white_to_move != mover_is_white:
				reject_move(bool(item["from_host"]))
				continue

		var move: Dictionary = CheckersRules.find_move_by_string(text, legal_moves)
		if move.is_empty():
			if is_host_authority():
				reject_move(bool(item["from_host"]))
			elif network_game:
				request_resync()
			continue

		if network_game and multiplayer.is_server():
			rpc("rpc_receive_move", text)

		await perform_move(move)
		if current_generation != generation or not is_inside_tree():
			return

	queue_running = false
	if game_over:
		move_queue.clear()
	flush_pending_game_over()


## Хост отклонил ход: снимаем блокировку у автора и сверяем клиента с состоянием хоста.
func reject_move(from_host: bool) -> void:
	if from_host:
		move_submitted = false
	elif network_game and multiplayer.is_server():
		rpc("rpc_receive_state", create_state(false))


func perform_move(move: Dictionary) -> void:
	var current_generation: int = generation
	busy = true
	move_submitted = false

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
		finish_game("Ничья!\nТроекратное повторение\nпозиции")
		return

	legal_moves = rules.get_legal_moves()
	var result: String = rules.evaluate(legal_moves)
	if result == "white":
		finish_game("Победили белые", "white")
	elif result == "black":
		finish_game("Победили чёрные", "black")
	elif result == "draw":
		finish_game("Ничья!\nДолго нет взятий\nи ходов шашек")
	else:
		refresh_highlights()
		update_status()


func update_status() -> void:
	if game_over:
		return
	var must_capture: bool = false
	for move in legal_moves:
		if not (move["captured"] as Array).is_empty():
			must_capture = true
			break

	var text: String = "Ход белых" if rules.white_to_move else "Ход чёрных"
	if network_game and rules.white_to_move == local_is_white():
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


# ---------------------------------------------------------------- сеть: подключение

func setup_network_game() -> void:
	network_game = (
		multiplayer.multiplayer_peer != null
		and multiplayer.multiplayer_peer.get_connection_status()
			!= MultiplayerPeer.CONNECTION_DISCONNECTED
	)
	if not network_game:
		return

	if multiplayer.is_server():
		if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
			multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	else:
		if not multiplayer.server_disconnected.is_connected(_on_server_disconnected_game):
			multiplayer.server_disconnected.connect(_on_server_disconnected_game)


func _notify_game_scene_ready() -> void:
	if multiplayer.is_server() or multiplayer.multiplayer_peer == null:
		return
	LanNetwork.rpc_id(1, "rpc_client_game_scene_ready")


## Хост: клиент загрузил сцену — отправляем профиль и состояние, начинаем партию.
func _on_client_game_scene_ready(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
		return

	send_local_profile_to(peer_id)

	var first_time: bool = not game_started
	game_started = true
	rpc_id(peer_id, "rpc_receive_state", create_state(first_time and intro_enabled))

	if first_time:
		begin_game(intro_enabled)


func request_resync() -> void:
	if network_game and not multiplayer.is_server():
		rpc_id(1, "rpc_request_state")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_state() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return
	rpc_id(sender_id, "rpc_receive_state", create_state(false))


func create_state(intro: bool) -> Dictionary:
	return {
		"variant": variant_id,
		"giveaway": is_giveaway,
		"board": rules.board.duplicate(),
		"white_to_move": rules.white_to_move,
		"quiet_plies": rules.quiet_plies,
		"position_counts": position_counts.duplicate(),
		"host_is_white": host_is_white,
		"first_is_host": first_is_host,
		"last_from": last_from,
		"last_to": last_to,
		"intro": intro,
		"game_over": game_over,
		"game_result": game_result,
		"game_winner": game_winner
	}


@rpc("authority", "call_remote", "reliable")
func rpc_receive_state(state: Dictionary) -> void:
	if multiplayer.is_server():
		return
	apply_state(state)


## Клиент полностью принимает состояние партии от хоста.
func apply_state(state: Dictionary) -> void:
	generation += 1
	busy = false
	queue_running = false
	intro_playing = false
	move_submitted = false
	move_queue.clear()
	pending_game_over = {}

	variant_id = str(state.get("variant", "russian"))
	is_giveaway = bool(state.get("giveaway", false))
	rules.configure(variant_id, is_giveaway)

	var board_data: Array = state["board"]
	for i in range(BOARD_SIZE * BOARD_SIZE):
		rules.board[i] = int(board_data[i])
	rules.white_to_move = bool(state["white_to_move"])
	rules.quiet_plies = int(state["quiet_plies"])
	position_counts = (state["position_counts"] as Dictionary).duplicate()

	host_is_white = bool(state["host_is_white"])
	first_is_host = bool(state["first_is_host"])
	last_from = int(state["last_from"])
	last_to = int(state["last_to"])

	game_over = bool(state["game_over"])
	game_result = str(state["game_result"])
	game_winner = str(state["game_winner"])
	if not game_over:
		host_rematch_ready = false
		client_rematch_ready = false
		rematch_request_sent = false
		stats_recorded = false

	selected_idx = -1
	selected_prefix.clear()
	state_received = true

	update_board_orientation()
	rebuild_pieces()
	legal_moves = rules.get_legal_moves()
	refresh_highlights()

	if game_over:
		status_label.text = game_result
		set_board_enabled(false)
		record_game_stats()
	elif bool(state["intro"]):
		start_intro()
	else:
		set_board_enabled(true)
		update_status()


# ---------------------------------------------------------------- конец партии

## winner — "white", "black" или "draw".
func finish_game(result: String, winner: String = "draw") -> void:
	if game_over:
		return
	AudioManager.play("game_end")
	game_over = true
	game_result = result
	game_winner = winner
	pending_game_over = {}
	move_queue.clear()

	status_label.text = result
	set_board_enabled(false)
	selected_idx = -1
	selected_prefix.clear()
	refresh_highlights()
	record_game_stats()

	# Результат рассылает хост (сдача и отключения известны только ему).
	if network_game and multiplayer.is_server():
		rpc("rpc_receive_game_over", result, winner)


@rpc("authority", "call_remote", "reliable")
func rpc_receive_game_over(result: String, winner: String) -> void:
	if multiplayer.is_server() or game_over:
		return
	# Если ещё идёт анимация или очередь ходов — применим результат позже.
	if busy or queue_running or intro_playing or not move_queue.is_empty():
		pending_game_over = {"text": result, "winner": winner}
		return
	finish_game(result, winner)


func flush_pending_game_over() -> void:
	if pending_game_over.is_empty():
		return
	if game_over:
		pending_game_over = {}
		return
	if busy or queue_running or intro_playing or not move_queue.is_empty():
		return
	var data: Dictionary = pending_game_over
	pending_game_over = {}
	finish_game(str(data["text"]), str(data["winner"]))


func surrender() -> void:
	if game_over or not network_game:
		return

	if multiplayer.is_server():
		var loser_is_white: bool = host_is_white
		finish_game(
			("Белые" if loser_is_white else "Чёрные") + " сдались!\nПобедили " + ("чёрные" if loser_is_white else "белые"),
			"black" if loser_is_white else "white"
		)
	else:
		rpc_id(1, "rpc_request_surrender")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_surrender() -> void:
	if not multiplayer.is_server() or game_over:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return

	var loser_is_white: bool = not host_is_white
	finish_game(
		("Белые" if loser_is_white else "Чёрные") + " сдались!\nПобедили " + ("чёрные" if loser_is_white else "белые"),
		host_color_name()
	)


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_leave() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return
	if not game_over:
		finish_game(
			"Клиент покинул партию!\nПобедили " + host_color_word(),
			host_color_name()
		)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if peer_id > 1 and not game_over:
		finish_game(
			"Клиент отключился!\nПобедили " + host_color_word(),
			host_color_name()
		)


func _on_server_disconnected_game() -> void:
	game_over = true
	game_result = "Хост покинул партию!\nПартия завершена"
	status_label.text = game_result
	set_board_enabled(false)


func leave_network_game() -> void:
	if multiplayer.multiplayer_peer == null:
		return

	set_board_enabled(false)
	var peer := multiplayer.multiplayer_peer

	if multiplayer.is_server():
		peer.close()
		multiplayer.multiplayer_peer = null
	else:
		rpc_id(1, "rpc_request_leave")
		# Даём RPC время дойти до хоста.
		await get_tree().create_timer(0.3).timeout
		if multiplayer.multiplayer_peer == peer:
			peer.close()
			multiplayer.multiplayer_peer = null


# ---------------------------------------------------------------- реванш

func request_rematch() -> void:
	if not game_over or multiplayer.multiplayer_peer == null:
		return

	if multiplayer.is_server():
		if host_rematch_ready:
			return
		host_rematch_ready = true
		status_label.text = "Вы согласились\nна реванш.\nОжидаем игрока..."
		rpc("rpc_rematch_status", host_rematch_ready, client_rematch_ready)
		check_rematch_ready()
	else:
		if rematch_request_sent:
			return
		rematch_request_sent = true
		status_label.text = "Вы согласились\nна реванш.\nОжидаем игрока..."
		rpc_id(1, "rpc_request_rematch")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_rematch() -> void:
	if not multiplayer.is_server() or not game_over:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.get_peers().has(sender_id):
		return
	if client_rematch_ready:
		return

	client_rematch_ready = true
	if host_rematch_ready:
		status_label.text = "Оба игрока\nсогласны!\nНачинаем реванш..."
	else:
		status_label.text = "Игрок согласен\nна реванш.\nОжидаем вас..."

	rpc("rpc_rematch_status", host_rematch_ready, client_rematch_ready)
	check_rematch_ready()


@rpc("authority", "call_remote", "reliable")
func rpc_rematch_status(host_ready: bool, client_ready: bool) -> void:
	host_rematch_ready = host_ready
	client_rematch_ready = client_ready

	if host_ready and client_ready:
		status_label.text = "Оба игрока\nсогласны!\nНачинаем реванш..."
	elif host_ready:
		status_label.text = "Игрок согласен\nна реванш.\nОжидаем вас..."
	elif client_ready:
		status_label.text = "Вы согласны\nна реванш.\nОжидаем игрока..."
	else:
		status_label.text = "Ожидаем согласия\nсоперника..."


func check_rematch_ready() -> void:
	if multiplayer.is_server() and host_rematch_ready and client_rematch_ready:
		start_rematch()


## Реванш в той же комнате: цвета остаются, а порядок начала меняется —
## кто ходил первым, теперь ходит вторым.
func start_rematch() -> void:
	if not multiplayer.is_server() or not game_over:
		return
	if not host_rematch_ready or not client_rematch_ready:
		return

	host_rematch_ready = false
	client_rematch_ready = false
	rematch_request_sent = false

	generation += 1
	game_over = false
	game_result = ""
	game_winner = "draw"
	stats_recorded = false
	busy = false
	queue_running = false
	intro_playing = false
	move_queue.clear()
	pending_game_over = {}

	first_is_host = not first_is_host
	setup_position()

	rpc("rpc_receive_state", create_state(play_intro_on_rematch))

	if play_intro_on_rematch:
		start_intro()
	else:
		set_board_enabled(true)
		update_status()


# ---------------------------------------------------------------- статистика и профиль соперника

## Режим партии для истории в профиле (ключи локализации: MODE_GIVEAWAY, MODE_CLASSIC).
func get_stats_mode() -> String:
	return "giveaway" if is_giveaway else "classic"


func record_game_stats() -> void:
	if stats_recorded or not game_over:
		return
	stats_recorded = true

	var outcome: String = "draw"
	if game_winner == "white" or game_winner == "black":
		outcome = "win" if (game_winner == "white") == local_is_white() else "loss"
	var kind: String = "network" if network_game else "local"
	PlayerStats.record_game("checkers", get_stats_mode(), kind, outcome, opponent_nickname)


func setup_opponent_card() -> void:
	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	if network_game:
		opponent_card.show_player(tr("OPP_NETWORK"), default_opponent_avatar)
	else:
		if opponent_rect != null:
			opponent_rect.hide()
		if opponent_label != null:
			opponent_label.hide()


## Отправляет СВОЙ ник и фото (100x100) указанному игроку.
func send_local_profile_to(peer_id: int) -> void:
	if multiplayer.is_server():
		if peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
			return
	elif peer_id != 1:
		return  # клиент отправляет профиль только хосту

	var profile: Dictionary = NetworkProfile.make_local()
	rpc_id(peer_id, "rpc_receive_opponent_profile", profile["nickname"], profile["avatar"])


@rpc("any_peer", "call_remote", "reliable")
func rpc_receive_opponent_profile(nickname: String, avatar_png: PackedByteArray) -> void:
	var sender_id: int = multiplayer.get_remote_sender_id()

	# Хост принимает профиль только от подключённого клиента, клиент — только от хоста.
	if multiplayer.is_server():
		if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
			return
	elif sender_id != 1:
		return

	opponent_nickname = NetworkProfile.parse_nickname(nickname)
	var photo: Texture2D = NetworkProfile.parse_avatar(avatar_png)

	if opponent_card != null:
		opponent_card.show_player(
			opponent_nickname if not opponent_nickname.is_empty() else tr("OPP_NETWORK"),
			photo if photo != null else default_opponent_avatar
		)

	# Клиент в ответ отправляет свой профиль хосту (хост не отвечает — иначе будет цикл).
	if not multiplayer.is_server():
		send_local_profile_to(1)
