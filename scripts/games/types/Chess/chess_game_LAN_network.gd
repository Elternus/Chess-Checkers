
extends Control

@export_group("Часы")
## Цвет времени игрока, чей сейчас ход, и игрока, который ждёт.
@export var clock_active_color: Color = Color("#FFD700")
@export var clock_inactive_color: Color = Color.WHITE
## Нижние часы — ваши, верхние — соперника (у обоих игроков).
@export var top_clock_rect: TextureRect
@export var top_clock_label: Label
@export var bottom_clock_rect: TextureRect
@export var bottom_clock_label: Label
@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (в пикселях, не больше 30).
@export var board_border_width: float = 22.0
@export_group("Соперник")
@export var opponent_rect: TextureRect       # фото соперника 100x100
@export var opponent_label: Label            # ник соперника
@export var default_opponent_avatar: Texture2D   # пока фото не пришло
@export_group("")

var _top_clock_settings: LabelSettings = null
var _bottom_clock_settings: LabelSettings = null

var PIECE_SCENE: PackedScene = GameData.get_chess_scene()

const piece_scale: Vector2 = Vector2(1.8, 1.8) 
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

func _on_return_button_pressed() -> void:
	await leave_network_game()
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

func _on_surrender_button_pressed() -> void:
	surrender()

func _on_rematch_button_pressed() -> void:
	request_rematch()

var network_game: bool = false
var applying_network_state: bool = false
var promotion_requester_id: int = 1
var game_over: bool = false
var game_result: String = ""
var host_rematch_ready: bool = false
var client_rematch_ready: bool = false
var rematch_request_sent: bool = false

var board_notation: BoardNotation = null
var opponent_card: OpponentCard = null
var opponent_nickname: String = ""
var game_winner: String = "draw"      # "white" | "black" | "draw"
var stats_recorded: bool = false      # итог записан в профиль (защита от двойной записи)

# Цвет хоста: true — белые, false — чёрные.
var host_is_white: bool = true

const BOARD_SIZE: int = 8
const CELL_SIZE: int = 60
var board_flipped: bool = false

const LIGHT_COLOR: Color = Color("#F0D9B5")
const DARK_COLOR: Color = Color("#B58863")

var legal_move_cells: Array[Button] = []
var selected_cell: Button = null
var white_turn: bool = true

var white_king_moved: bool = false
var black_king_moved: bool = false

var white_left_rook_moved: bool = false
var white_right_rook_moved: bool = false
var black_left_rook_moved: bool = false
var black_right_rook_moved: bool = false

# Вариант партии и исходные колонки короля/ладей для Chess960.
var is_chess960: bool = false
var white_king_start_column: int = 4
var black_king_start_column: int = 4
var white_queenside_rook_column: int = 0
var white_kingside_rook_column: int = 7
var black_queenside_rook_column: int = 0
var black_kingside_rook_column: int = 7
var initial_back_rank: Array[String] = []

# Клетки последнего выполненного хода.
var last_move_from: Vector2i = Vector2i(-1, -1)
var last_move_to: Vector2i = Vector2i(-1, -1)

# Клетка, на которую может переместиться
# пешка, выполняющая взятие на проходе.
var en_passant_target: Vector2i = Vector2i(-1, -1)

# Клетка пешки, которую можно взять на проходе.
var en_passant_pawn_cell: Vector2i = Vector2i(-1, -1)

# Данные ожидающего превращения.
var promotion_pending_piece: AnimatedSprite2D = null
var promotion_pending_cell: Button = null

# Окно выбора фигуры.
var promotion_popup: PopupPanel

var halfmove_clock: int = 0

# Шахматные часы.
var white_time_seconds: float = 0.0
var black_time_seconds: float = 0.0

var clock_increment: float = 0.0
var clock_enabled: bool = false
var clock_sync_timer: float = 0.0
var last_clock_tick_second: int = -1
var white_clock_warning_played: bool = false
var black_clock_warning_played: bool = false


var position_history: Dictionary = {}

@export var board: GridContainer
@export var status_label: Label
@export var return_button: Button


func _ready() -> void:
	is_chess960 = GameSession.selected_variant == "chess 960"
	if is_chess960:
		initial_back_rank = generate_chess960_back_rank()
	else:
		initial_back_rank = ["Башня", "Конь", "Слон", "Ферзь", "Король", "Слон", "Конь", "Башня"]
	AudioManager.play("game_start")
	setup_interface()
	create_board()
	update_status()
	setup_promotion_dialog()
	
	if not LanNetwork.client_game_scene_ready.is_connected(_on_client_game_scene_ready):
		LanNetwork.client_game_scene_ready.connect(_on_client_game_scene_ready)
	
	setup_chess_clock()
	
	setup_network_game()
	setup_opponent_card()
	update_board_orientation()
	
	# Начинаем историю повторений с чистого листа.
	position_history.clear()

	# Запоминаем начальную позицию партии.
	register_position()
	
	print("Белый король: ", find_king(true).name)
	print("Чёрный король: ", find_king(false).name)
	
	# Запрашиваем начальное состояние после загрузки сцены.
	if not multiplayer.is_server():
		call_deferred("_notify_game_scene_ready")
	else:
		# Проверяем, не успел ли клиент загрузить сцену раньше хоста.
		for peer_id in LanNetwork.ready_game_peers:
			_on_client_game_scene_ready(peer_id)
	
func update_status() -> void:
	if white_turn:
		status_label.text = "Ход белых"
	else:
		status_label.text = "Ход чёрных"

func setup_interface() -> void:
	# Настраиваем доску для экрана 540 x 960.
	board.columns = BOARD_SIZE
	board.add_theme_constant_override("h_separation", 0)
	board.add_theme_constant_override("v_separation", 0)
	board.custom_minimum_size = Vector2(480, 480)

	board.set_anchors_preset(Control.PRESET_CENTER)
	board.offset_left = -240
	board.offset_top = -220
	board.offset_right = 240
	board.offset_bottom = 260

	status_label.text = "Ход белых"
	
	# Чёрная рамка с буквами и цифрами вокруг доски.
	board_notation = BoardNotation.create_for(board, board_border_width, CELL_SIZE, BOARD_SIZE)

func create_board() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()

	for row in range(BOARD_SIZE):
		for column in range(BOARD_SIZE):
			var cell := Button.new()
			cell.name = "Cell_%d_%d" % [row, column]
			cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
			cell.focus_mode = Control.FOCUS_NONE
			cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER

			var color: Color
			if (row + column) % 2 == 0:
				color = LIGHT_COLOR
			else:
				color = DARK_COLOR

			set_cell_color(cell, color)
				
			cell.set_meta("base_color", color)
			cell.pressed.connect(_on_cell_pressed.bind(cell))
			
			board.add_child(cell)

			var animation_name := get_piece_animation(row, column)

			if animation_name != "":
				add_piece(cell, animation_name)


func update_move_marker(cell: Button) -> void:
	var marker := cell.get_node_or_null("MoveMarker") as Panel

	# Если клетка не является возможным ходом — скрываем маркер.
	if not show_move_hints or cell not in legal_move_cells:
		if marker != null:
			marker.visible = false
		return

	# Создаём маркер, если его ещё нет.
	if marker == null:
		marker = Panel.new()
		marker.name = "MoveMarker"
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.z_index = 10
		cell.add_child(marker)

	marker.visible = true

	var style := StyleBoxFlat.new()
	var target_piece := get_piece_in_cell(cell)
	
	marker.anchor_left = 0.5
	marker.anchor_top = 0.5
	marker.anchor_right = 0.5
	marker.anchor_bottom = 0.5

	if target_piece == null:
		# Пустая клетка — сплошная точка.
		style.bg_color = Color("#55B88A")
		style.set_corner_radius_all(7)

		marker.offset_left = -7
		marker.offset_top = -7
		marker.offset_right = 7
		marker.offset_bottom = 7
	else:
		# Клетка с фигурой — прозрачный центр и зелёная рамка.
		style.bg_color = Color.TRANSPARENT
		style.set_border_width_all(3)
		style.border_color = Color("#55B88A")
		style.set_corner_radius_all(30)

		marker.offset_left = -30
		marker.offset_top = -30
		marker.offset_right = 30
		marker.offset_bottom = 30

	marker.add_theme_stylebox_override("panel", style)


func get_piece_animation(row: int, column: int) -> String:
	if row == 0:
		return initial_back_rank[column] + "_Ч"
	if row == 1:
		return "Пешка_Ч"
	if row == 6:
		return "Пешка_Б"
	if row == 7:
		return initial_back_rank[column] + "_Б"
	return ""


func generate_chess960_back_rank() -> Array[String]:
	# Алгоритм Шарнальда: равномерный выбор одной из 960 расстановок.
	var n: int = randi_range(0, 959)
	var rank: Array[String] = ["", "", "", "", "", "", "", ""]

	var light_bishop: int = (n % 4) * 2 + 1
	n /= 4
	var dark_bishop: int = (n % 4) * 2
	n /= 4
	rank[light_bishop] = "Слон"
	rank[dark_bishop] = "Слон"

	var empty_squares: Array[int] = []
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)

	var queen_index: int = n % 6
	n /= 6
	rank[empty_squares[queen_index]] = "Ферзь"

	empty_squares.clear()
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)

	var knight_combinations: Array[Vector2i] = [
		Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3), Vector2i(0, 4),
		Vector2i(1, 2), Vector2i(1, 3), Vector2i(1, 4),
		Vector2i(2, 3), Vector2i(2, 4), Vector2i(3, 4)
	]
	var knight_pair: Vector2i = knight_combinations[n % 10]
	rank[empty_squares[knight_pair.x]] = "Конь"
	rank[empty_squares[knight_pair.y]] = "Конь"

	empty_squares.clear()
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)

	# Между ладьями всегда находится король.
	rank[empty_squares[0]] = "Башня"
	rank[empty_squares[1]] = "Король"
	rank[empty_squares[2]] = "Башня"

	var king_column: int = empty_squares[1]
	white_king_start_column = king_column
	black_king_start_column = king_column
	white_queenside_rook_column = empty_squares[0]
	white_kingside_rook_column = empty_squares[2]
	black_queenside_rook_column = empty_squares[0]
	black_kingside_rook_column = empty_squares[2]
	return rank


func reset_castling_state() -> void:
	white_king_moved = false
	black_king_moved = false
	white_left_rook_moved = false
	white_right_rook_moved = false
	black_left_rook_moved = false
	black_right_rook_moved = false

	white_king_start_column = 4
	black_king_start_column = 4
	white_queenside_rook_column = 0
	white_kingside_rook_column = 7
	black_queenside_rook_column = 0
	black_kingside_rook_column = 7

	if is_chess960 and initial_back_rank.size() == 8:
		for column in range(8):
			if initial_back_rank[column] == "Король":
				white_king_start_column = column
				black_king_start_column = column
			elif initial_back_rank[column] == "Башня":
				if column < white_king_start_column:
					white_queenside_rook_column = column
					black_queenside_rook_column = column
				else:
					white_kingside_rook_column = column
					black_kingside_rook_column = column


func add_piece(cell: Button, animation_name: String) -> void:
	var piece := PIECE_SCENE.instantiate() as AnimatedSprite2D
	piece.animation = animation_name
	piece.frame = 0
	piece.stop()

	piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)
	piece.scale = piece_scale
	piece.z_index = 1

	cell.add_child(piece)


func set_cell_color(cell: Button, color: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_border_width_all(0)
	style.set_content_margin_all(0)

	cell.add_theme_stylebox_override("normal", style)
	cell.add_theme_stylebox_override("hover", style)
	cell.add_theme_stylebox_override("pressed", style)
	cell.add_theme_stylebox_override("focus", style)




func _on_cell_pressed(cell: Button) -> void:
	var piece := get_piece_in_cell(cell)

	# Проверяем, запущена ли сетевая игра.
	var is_network_game := multiplayer.multiplayer_peer != null

	# Определяем цвет игрока.
	# Хост играет белыми, клиент — чёрными.
	var local_is_white := true

	if is_network_game:
		if multiplayer.is_server():
			local_is_white = host_is_white
		else:
			local_is_white = not host_is_white

	# Если фигура ещё не выбрана.
	if selected_cell == null:
		if piece == null:
			return

		# В сетевой игре нельзя выбирать фигуры соперника.
		if is_network_game:
			if is_white_piece(piece) != local_is_white:
				return

		# Нельзя выбирать фигуру, если сейчас не её ход.
		if is_white_piece(piece) != white_turn:
			return

		selected_cell = cell
		legal_move_cells = get_legal_moves_for_piece(cell)
		update_board_highlight()
		return

	# Если фигура уже выбрана.
	if selected_cell != null:

		# Повторное нажатие снимает выделение.
		if selected_cell == cell:
			selected_cell = null
			legal_move_cells.clear()
			update_board_highlight()
			return

		var selected_piece := get_piece_in_cell(selected_cell)

		if selected_piece == null:
			selected_cell = null
			legal_move_cells.clear()
			update_board_highlight()
			return

		# Проверяем, что выбранная фигура принадлежит игроку.
		if is_network_game:
			if is_white_piece(selected_piece) != local_is_white:
				selected_cell = null
				legal_move_cells.clear()
				update_board_highlight()
				return

		# Проверяем очередь хода.
		if is_white_piece(selected_piece) != white_turn:
			return

		# Chess960: рокировка выполняется нажатием на исходную клетку ладьи.
		# Обрабатываем это до переключения выделения на свою ладью.
		if is_chess960 and selected_piece.animation.begins_with("Король"):
			var selected_white := is_white_piece(selected_piece)
			var target_row := int(cell.name.split("_")[1])
			var target_col := int(cell.name.split("_")[2])
			var home_row := 7 if selected_white else 0
			var king_start := white_king_start_column if selected_white else black_king_start_column
			var kingside_rook := white_kingside_rook_column if selected_white else black_kingside_rook_column
			var queenside_rook := white_queenside_rook_column if selected_white else black_queenside_rook_column

			var target_piece := get_piece_in_cell(cell)
			if (
				target_row == home_row
				and target_piece != null
				and target_piece.animation.begins_with("Башня")
				and is_white_piece(target_piece) == selected_white
				and (target_col == kingside_rook or target_col == queenside_rook)
			):
				var can_kingside := target_col == kingside_rook
				if can_castle(selected_white, can_kingside):
					var previous_cell := selected_cell
					if is_network_game and not multiplayer.is_server():
						var from_parts := previous_cell.name.split("_")
						var to_parts := cell.name.split("_")
						rpc_id(1, "rpc_request_move", int(from_parts[1]), int(from_parts[2]), int(to_parts[1]), int(to_parts[2]))
					else:
						move_piece(previous_cell, cell)
					selected_cell = null
					legal_move_cells.clear()
					update_board_highlight()
					return

		# Если нажали на другую свою фигуру,
		# переключаем выделение.
		if piece != null:
			if is_white_piece(piece) == is_white_piece(selected_piece):

				if is_network_game:
					if is_white_piece(piece) != local_is_white:
						return

				selected_cell = cell
				legal_move_cells = get_legal_moves_for_piece(cell)
				update_board_highlight()
				return

		# Проверяем, является ли клетка допустимым ходом.
		if cell not in legal_move_cells:
			return

		var previous_cell := selected_cell

		if is_network_game and not multiplayer.is_server():

			# Клиент отправляет запрос хосту.
			var from_parts := previous_cell.name.split("_")
			var to_parts := cell.name.split("_")

			rpc_id(
				1,
				"rpc_request_move",
				int(from_parts[1]),
				int(from_parts[2]),
				int(to_parts[1]),
				int(to_parts[2])
			)

		else:
			# Хост или локальная игра выполняет ход.
			if network_game and multiplayer.is_server():
				promotion_requester_id = 1
			
			move_piece(previous_cell, cell)

		# Снимаем выделение.
		selected_cell = null
		legal_move_cells.clear()
		update_board_highlight()
		return




func get_piece_in_cell(cell: Button) -> AnimatedSprite2D:
	for child in cell.get_children():
		if child is AnimatedSprite2D:
			return child as AnimatedSprite2D

	return null

func is_white_piece(piece: AnimatedSprite2D) -> bool:
	return piece.animation.ends_with("_Б")



func move_piece(from_cell: Button, to_cell: Button) -> void:
	var piece := get_piece_in_cell(from_cell)

	if piece == null:
		return

	# Ходить можно только своей фигурой.
	if is_white_piece(piece) != white_turn:
		return
	
	# Рокировка Chess960 вызывается ходом короля на исходную клетку ладьи.
	# Клетки c/g остаются обычными ходами короля.
	if piece.animation.begins_with("Король"):
		var from_row: int = int(from_cell.name.split("_")[1])
		var from_column: int = int(from_cell.name.split("_")[2])
		var to_row: int = int(to_cell.name.split("_")[1])
		var to_column: int = int(to_cell.name.split("_")[2])
		var moving_white: bool = is_white_piece(piece)
		var home_row: int = 7 if moving_white else 0

		if is_chess960:
			var king_start: int = white_king_start_column if moving_white else black_king_start_column
			var kingside_rook: int = white_kingside_rook_column if moving_white else black_kingside_rook_column
			var queenside_rook: int = white_queenside_rook_column if moving_white else black_queenside_rook_column
			if from_row == home_row and to_row == home_row and from_column == king_start:
				var target_piece := get_piece_in_cell(to_cell)
				if (
					target_piece != null
					and target_piece.animation.begins_with("Башня")
					and is_white_piece(target_piece) == moving_white
				):
					if to_column == kingside_rook:
						if can_castle(moving_white, true):
							perform_castling(moving_white, true)
						else:
							print("Рокировка невозможна.")
						return
					if to_column == queenside_rook:
						if can_castle(moving_white, false):
							perform_castling(moving_white, false)
						else:
							print("Рокировка невозможна.")
						return
		else:
			if from_row == home_row and to_row == home_row and from_column == 4:
				if to_column == 6:
					if can_castle(moving_white, true):
						perform_castling(moving_white, true)
					else:
						print("Рокировка невозможна.")
					return
				elif to_column == 2:
					if can_castle(moving_white, false):
						perform_castling(moving_white, false)
					else:
						print("Рокировка невозможна.")
					return

	# Проверяем, является ли ход взятием на проходе.
	var is_en_passant_capture := false
	var en_passant_captured_piece: AnimatedSprite2D = null

	if piece.animation.begins_with("Пешка"):
		var from_row := int(from_cell.name.split("_")[1])
		var from_column := int(from_cell.name.split("_")[2])
		var to_row := int(to_cell.name.split("_")[1])
		var to_column := int(to_cell.name.split("_")[2])

		var direction: int = -1 if is_white_piece(piece) else 1

		if to_cell == get_cell_at(
			en_passant_target.x, en_passant_target.y
		) and get_piece_in_cell(to_cell) == null:
			if to_row == from_row + direction \
			and abs(to_column - from_column) == 1:
				var captured_cell: Button = get_cell_at(
					en_passant_pawn_cell.x,
					en_passant_pawn_cell.y
				)
				var captured_piece := get_piece_in_cell(captured_cell)

				if captured_piece != null \
				and captured_piece.animation.begins_with("Пешка") \
				and is_white_piece(captured_piece) != is_white_piece(piece):
					is_en_passant_capture = true
					en_passant_captured_piece = captured_piece
	
	# Проверяем правила движения фигуры.
	if not is_en_passant_capture and not is_valid_move(from_cell, to_cell, piece):
		AudioManager.play("error")
		return

	var target_piece := get_piece_in_cell(to_cell)

	# Короля нельзя срубить: партия должна завершаться матом.
	if target_piece != null:
		if target_piece.animation.begins_with("Король"):
			AudioManager.play("error")
			return

	# Временно убираем взятую фигуру.
	if target_piece != null:
		to_cell.remove_child(target_piece)

	# При взятии на проходе пешка находится на другой клетке.
	if is_en_passant_capture:
		var captured_cell: Button = get_cell_at(
			en_passant_pawn_cell.x,
			en_passant_pawn_cell.y
		)
		captured_cell.remove_child(en_passant_captured_piece)

	# Временно перемещаем свою фигуру.
	from_cell.remove_child(piece)
	to_cell.add_child(piece)

	piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)

	# Проверяем, не оставили ли мы своего короля под шахом.
	if is_king_in_check(white_turn):
		# Отменяем перемещение.
		to_cell.remove_child(piece)
		from_cell.add_child(piece)

		piece.position = Vector2(
			CELL_SIZE / 2.0,
			CELL_SIZE / 2.0
		)

		# Восстанавливаем побитую фигуру.
		if target_piece != null:
			to_cell.add_child(target_piece)

			target_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)
		
		if is_en_passant_capture:
			var captured_cell: Button = get_cell_at(
				en_passant_pawn_cell.x,
				en_passant_pawn_cell.y
			)
			captured_cell.add_child(en_passant_captured_piece)
			en_passant_captured_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

		print("Ход запрещён: король остаётся под шахом.")
		return
	
	# Обновляем счётчик полуходов для правила 50 ходов.
	var is_pawn_move: bool = piece.animation.begins_with("Пешка")
	var is_capture: bool = (
		target_piece != null or is_en_passant_capture
	)

	if is_pawn_move or is_capture:
		halfmove_clock = 0
	else:
		halfmove_clock += 1
	
	# Запоминаем перемещение короля.
	if piece.animation.begins_with("Король"):
		if is_white_piece(piece):
			white_king_moved = true
		else:
			black_king_moved = true

	# Запоминаем перемещение ладьи с начальной клетки.
	if piece.animation.begins_with("Башня"):
		var rook_row: int = int(from_cell.name.split("_")[1])
		var rook_col: int = int(from_cell.name.split("_")[2])
		if rook_row == 7 and is_white_piece(piece):
			if rook_col == white_queenside_rook_column:
				white_left_rook_moved = true
			if rook_col == white_kingside_rook_column:
				white_right_rook_moved = true
		elif rook_row == 0 and not is_white_piece(piece):
			if rook_col == black_queenside_rook_column:
				black_left_rook_moved = true
			if rook_col == black_kingside_rook_column:
				black_right_rook_moved = true

	# Если ход безопасен, окончательно удаляем побитую фигуру.
# Если взяли ладью на начальной клетке,
# соответствующая рокировка становится невозможной.
	if target_piece != null and target_piece.animation.begins_with("Башня"):
		var captured_row: int = int(to_cell.name.split("_")[1])
		var captured_col: int = int(to_cell.name.split("_")[2])
		if captured_row == 7 and is_white_piece(target_piece):
			if captured_col == white_queenside_rook_column:
				white_left_rook_moved = true
			if captured_col == white_kingside_rook_column:
				white_right_rook_moved = true
		elif captured_row == 0 and not is_white_piece(target_piece):
			if captured_col == black_queenside_rook_column:
				black_left_rook_moved = true
			if captured_col == black_kingside_rook_column:
				black_right_rook_moved = true

	
	
	# Удаляем взятую фигуру.
	if target_piece != null:
		target_piece.queue_free()
	
	if is_en_passant_capture:
		en_passant_captured_piece.queue_free()
	
	
	# Успешный ход завершён: прежняя возможность истекла.
	en_passant_target = Vector2i(-1, -1)
	en_passant_pawn_cell = Vector2i(-1, -1)
	
	# Если пешка прошла на две клетки,
	# разрешаем противнику взять её на проходе.
	if piece.animation.begins_with("Пешка"):
		var from_row := int(from_cell.name.split("_")[1])
		var to_row := int(to_cell.name.split("_")[1])

		if abs(to_row - from_row) == 2:
			var column := int(to_cell.name.split("_")[2])
			en_passant_target = Vector2i(
				(from_row + to_row) / 2,
				column
			)
			en_passant_pawn_cell = Vector2i(to_row, column)
	
	
	# Если пешка дошла до последней горизонтали,
	# ждём выбора фигуры.
	if piece.animation.begins_with("Пешка"):
		var destination_row := int(to_cell.name.split("_")[1])

		if destination_row == 0 or destination_row == 7:
			print("PROMOTION DEBUG")
			print("Is server: ", multiplayer.is_server())
			print("Requester ID: ", promotion_requester_id)
			print("White pawn: ", is_white_piece(piece))
			print("Local ID: ", multiplayer.get_unique_id())
			
			promotion_pending_piece = piece
			promotion_pending_cell = to_cell

			if network_game:
				if multiplayer.is_server():
					# Хост превратил пешку — окно только у хоста.
					if promotion_requester_id == 1:
						promotion_popup.popup_centered()
					else:
						# Клиент превратил пешку — окно только у клиента.
						rpc_id(promotion_requester_id, "rpc_show_promotion_popup")
				else:
					# Локальный клиентский ход здесь не выполняется.
					pass
			else:
				promotion_popup.popup_centered()

			return
	
	# Запоминаем координаты последнего хода.
	last_move_from = Vector2i(
		int(from_cell.name.split("_")[1]),
		int(from_cell.name.split("_")[2])
	)

	last_move_to = Vector2i(
		int(to_cell.name.split("_")[1]),
		int(to_cell.name.split("_")[2])
	)
	
	# Передаём ход противнику.
	add_clock_increment()
	AudioManager.play("capture" if is_capture else "move")
	white_turn = not white_turn
	
	if register_position():
		finish_game("Ничья! Троекратное повторение позиции")
		return
	
	update_game_state()
	
	if network_game and multiplayer.is_server():
		send_board_state()

	print(
		"Фигура перемещена: ",
		from_cell.name,
		" -> ",
		to_cell.name
	)




func can_castle(is_white: bool, kingside: bool) -> bool:
	var row: int = 7 if is_white else 0
	var king_start: int = white_king_start_column if is_white else black_king_start_column
	var rook_start: int = (white_kingside_rook_column if is_white else black_kingside_rook_column) if kingside else (white_queenside_rook_column if is_white else black_queenside_rook_column)
	var king_moved: bool = white_king_moved if is_white else black_king_moved
	var rook_moved: bool = (white_right_rook_moved if is_white else black_right_rook_moved) if kingside else (white_left_rook_moved if is_white else black_left_rook_moved)
	if king_moved or rook_moved:
		return false

	var king_cell: Button = get_cell_at(row, king_start)
	var rook_cell: Button = get_cell_at(row, rook_start)
	var king_piece := get_piece_in_cell(king_cell)
	var rook_piece := get_piece_in_cell(rook_cell)
	if king_piece == null or rook_piece == null:
		return false
	if not king_piece.animation.begins_with("Король") or is_white_piece(king_piece) != is_white:
		return false
	if not rook_piece.animation.begins_with("Башня") or is_white_piece(rook_piece) != is_white:
		return false

	var king_destination: int = 6 if kingside else 2
	var rook_destination: int = 5 if kingside else 3

	# Маршруты обеих фигур должны быть свободны, кроме исходных клеток
	# короля и участвующей ладьи.
	for column in range(8):
		if column == king_start or column == rook_start:
			continue
		var on_king_path: bool = _column_between(king_start, king_destination, column)
		var on_rook_path: bool = _column_between(rook_start, rook_destination, column)
		if (on_king_path or on_rook_path) and get_piece_in_cell(get_cell_at(row, column)) != null:
			return false

	if is_square_attacked(king_cell, not is_white):
		return false

	
	# Временно убираем обе фигуры.
	king_cell.remove_child(king_piece)
	rook_cell.remove_child(rook_piece)

	var safe: bool = true
	var step: int = signi(king_destination - king_start)

	# Проверяем все клетки, через которые проходит король.
	if step != 0:
		var column: int = king_start + step

		while true:
			var test_cell: Button = get_cell_at(row, column)

			test_cell.add_child(king_piece)
			king_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

			if is_square_attacked(test_cell, not is_white):
				safe = false

			test_cell.remove_child(king_piece)

			if not safe or column == king_destination:
				break

			column += step

	# Дополнительно проверяем конечную позицию
	# с ладьёй уже на её конечной клетке.
	var final_king_cell: Button = get_cell_at(row, king_destination)
	var final_rook_cell: Button = get_cell_at(row, rook_destination)

	final_king_cell.add_child(king_piece)
	final_rook_cell.add_child(rook_piece)

	king_piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)
	rook_piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)

	if is_square_attacked(final_king_cell, not is_white):
		safe = false

	# Возвращаем фигуры на исходные клетки.
	final_king_cell.remove_child(king_piece)
	final_rook_cell.remove_child(rook_piece)

	king_cell.add_child(king_piece)
	rook_cell.add_child(rook_piece)

	king_piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)
	rook_piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)

	return safe



func _column_between(start_column: int, end_column: int, column: int) -> bool:
	return column >= mini(start_column, end_column) and column <= maxi(start_column, end_column)


func perform_castling(is_white: bool, kingside: bool) -> void:
	AudioManager.play("castle")
	var row: int = 7 if is_white else 0
	var king_start: int = white_king_start_column if is_white else black_king_start_column
	var rook_start: int = (white_kingside_rook_column if is_white else black_kingside_rook_column) if kingside else (white_queenside_rook_column if is_white else black_queenside_rook_column)
	var king_destination: int = 6 if kingside else 2
	var rook_destination: int = 5 if kingside else 3

	var king_from: Button = get_cell_at(row, king_start)
	var rook_from: Button = get_cell_at(row, rook_start)
	var king_to: Button = get_cell_at(row, king_destination)
	var rook_to: Button = get_cell_at(row, rook_destination)
	var king_piece := get_piece_in_cell(king_from)
	var rook_piece := get_piece_in_cell(rook_from)
	if king_piece == null or rook_piece == null:
		return

	king_from.remove_child(king_piece)
	rook_from.remove_child(rook_piece)
	king_to.add_child(king_piece)
	rook_to.add_child(rook_piece)
	king_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	rook_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)

	if is_white:
		white_king_moved = true
		if kingside:
			white_right_rook_moved = true
		else:
			white_left_rook_moved = true
	else:
		black_king_moved = true
		if kingside:
			black_right_rook_moved = true
		else:
			black_left_rook_moved = true

	halfmove_clock += 1
	en_passant_target = Vector2i(-1, -1)
	en_passant_pawn_cell = Vector2i(-1, -1)
	last_move_from = Vector2i(row, king_start)
	last_move_to = Vector2i(row, king_destination)
	add_clock_increment()
	white_turn = not white_turn

	if register_position():
		finish_game("Ничья! Троекратное повторение позиции")
		return

	update_game_state()
	update_board_highlight()
	if network_game and multiplayer.is_server():
		send_board_state()

	print("Рокировка выполнена.")


func update_board_highlight() -> void:
	var checked_king_cell: Button = null

	if is_king_in_check(white_turn):
		checked_king_cell = find_king(white_turn)

	for child in board.get_children():
		if not child is Button:
			continue

		var cell := child as Button
		var base_color: Color = cell.get_meta("base_color")

		# Обновляем точку или кольцо возможного хода.
		update_move_marker(cell)

		var parts: PackedStringArray = cell.name.split("_")
		var row := int(parts[1])
		var col := int(parts[2])
		var cell_position := Vector2i(row, col)

		if cell == checked_king_cell:
			set_cell_color(cell, Color("#E85D5D"))
		elif cell == selected_cell:
			set_cell_color(cell, Color("#E8C547"))
		elif (
			cell_position == last_move_from
			or cell_position == last_move_to
		):
			set_cell_color(cell, Color("#A5A5A5"))
		else:
			set_cell_color(cell, base_color)





func is_valid_pawn_move(
	from_cell: Button,
	to_cell: Button,
	piece: AnimatedSprite2D
) -> bool:
	var from_row: int = int(from_cell.name.split("_")[1])
	var from_column: int = int(from_cell.name.split("_")[2])

	var to_row: int = int(to_cell.name.split("_")[1])
	var to_column: int = int(to_cell.name.split("_")[2])

	var direction: int
	var start_row: int

	if is_white_piece(piece):
		direction = -1
		start_row = 6
	else:
		direction = 1
		start_row = 1

	var row_difference: int = to_row - from_row
	var column_difference: int = abs(to_column - from_column)

	var target_piece := get_piece_in_cell(to_cell)

	# Движение прямо вперёд.
	if column_difference == 0:
		if target_piece != null:
			return false

		# На одну клетку.
		if row_difference == direction:
			return true

		# На две клетки с начальной позиции.
		if from_row == start_row and row_difference == direction * 2:
			var middle_row: int = from_row + direction
			var middle_cell := get_cell_at(middle_row, from_column)

			return get_piece_in_cell(middle_cell) == null

		return false

	# Взятие по диагонали.
	if column_difference == 1 and row_difference == direction:
		if target_piece == null:
			return false

		return is_white_piece(target_piece) != is_white_piece(piece)

	return false
	

func is_valid_move(
	from_cell: Button,
	to_cell: Button,
	piece: AnimatedSprite2D
) -> bool:
	if from_cell == to_cell:
		return false

	var from_row: int = int(from_cell.name.split("_")[1])
	var from_column: int = int(from_cell.name.split("_")[2])

	var to_row: int = int(to_cell.name.split("_")[1])
	var to_column: int = int(to_cell.name.split("_")[2])

	var row_difference: int = to_row - from_row
	var column_difference: int = to_column - from_column

	var target_piece := get_piece_in_cell(to_cell)

	# Нельзя брать собственную фигуру.
	if target_piece != null:
		if is_white_piece(target_piece) == is_white_piece(piece):
			return false

	var piece_name: String = piece.animation

	# Пешка.
	if piece_name.begins_with("Пешка"):
		return is_valid_pawn_move(from_cell, to_cell, piece)

	# Конь: две клетки в одном направлении и одна в другом.
	if piece_name.begins_with("Конь"):
		return (
			abs(row_difference) == 2
			and abs(column_difference) == 1
		) or (
			abs(row_difference) == 1
			and abs(column_difference) == 2
		)

	# Ладья: одна строка или один столбец.
	if piece_name.begins_with("Башня"):
		if row_difference != 0 and column_difference != 0:
			return false

		return is_path_clear(
			from_row,
			from_column,
			to_row,
			to_column
		)

	# Слон: движение по диагонали.
	if piece_name.begins_with("Слон"):
		if abs(row_difference) != abs(column_difference):
			return false

		return is_path_clear(
			from_row,
			from_column,
			to_row,
			to_column
		)

	# Ферзь: движение как у ладьи или слона.
	if piece_name.begins_with("Ферзь"):
		var is_straight: bool = (
			row_difference == 0
			or column_difference == 0
		)
		var is_diagonal: bool = (
			abs(row_difference) == abs(column_difference)
		)

		if not is_straight and not is_diagonal:
			return false

		return is_path_clear(
			from_row,
			from_column,
			to_row,
			to_column
		)

	# Король: одна клетка в любом направлении.
	if piece_name.begins_with("Король"):
		return (
			abs(row_difference) <= 1
			and abs(column_difference) <= 1
		)

	return false


func is_path_clear(
	from_row: int,
	from_column: int,
	to_row: int,
	to_column: int
) -> bool:
	var row_step: int = signi(to_row - from_row)
	var column_step: int = signi(to_column - from_column)

	var current_row: int = from_row + row_step
	var current_column: int = from_column + column_step

	while (
		current_row != to_row
		or current_column != to_column
	):
		var cell := get_cell_at(current_row, current_column)

		if get_piece_in_cell(cell) != null:
			return false

		current_row += row_step
		current_column += column_step

	return true


func get_cell_at(row: int, column: int) -> Button:
	# Проверяем допустимость координат.
	if row < 0 or row >= BOARD_SIZE:
		return null

	if column < 0 or column >= BOARD_SIZE:
		return null

	var cell_name := "Cell_%d_%d" % [row, column]

	return board.get_node_or_null(
		NodePath(cell_name)
	) as Button


func find_king(is_white: bool) -> Button:
	for child in board.get_children():
		if not child is Button:
			continue

		var cell := child as Button
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		if not piece.animation.begins_with("Король"):
			continue

		if is_white_piece(piece) == is_white:
			return cell

	return null
	

func is_king_in_check(is_white: bool) -> bool:
	var king_cell := find_king(is_white)

	if king_cell == null:
		return false
	# Короля атакуют фигуры противоположного цвета.
	return is_square_attacked(king_cell, not is_white)


func is_square_attacked(
	target_cell: Button,
	by_white: bool
) -> bool:
	for child in board.get_children():
		if not child is Button:
			continue

		var from_cell := child as Button
		var piece := get_piece_in_cell(from_cell)

		if piece == null:
			continue

		if is_white_piece(piece) != by_white:
			continue

		if piece.animation.begins_with("Пешка"):
			if is_pawn_attacking_cell(from_cell, target_cell, piece):
				return true
		else:
			if can_piece_attack_cell(from_cell, target_cell, piece):
				return true

	return false


func is_pawn_attacking_cell(
	from_cell: Button,
	target_cell: Button,
	piece: AnimatedSprite2D
) -> bool:
	var from_row: int = int(from_cell.name.split("_")[1])
	var from_column: int = int(from_cell.name.split("_")[2])

	var target_row: int = int(target_cell.name.split("_")[1])
	var target_column: int = int(target_cell.name.split("_")[2])

	var direction: int = -1 if is_white_piece(piece) else 1

	return (
		target_row - from_row == direction
		and abs(target_column - from_column) == 1
	)


func can_piece_attack_cell(
	from_cell: Button,
	target_cell: Button,
	piece: AnimatedSprite2D
) -> bool:
	var from_row: int = int(from_cell.name.split("_")[1])
	var from_column: int = int(from_cell.name.split("_")[2])

	var target_row: int = int(target_cell.name.split("_")[1])
	var target_column: int = int(target_cell.name.split("_")[2])

	var row_difference: int = target_row - from_row
	var column_difference: int = target_column - from_column

	var piece_name: String = piece.animation

	if piece_name.begins_with("Конь"):
		return (
			abs(row_difference) == 2
			and abs(column_difference) == 1
		) or (
			abs(row_difference) == 1
			and abs(column_difference) == 2
		)

	if piece_name.begins_with("Король"):
		return (
			abs(row_difference) <= 1
			and abs(column_difference) <= 1
			and (row_difference != 0 or column_difference != 0)
		)

	if piece_name.begins_with("Башня"):
		if row_difference != 0 and column_difference != 0:
			return false

	elif piece_name.begins_with("Слон"):
		if abs(row_difference) != abs(column_difference):
			return false

	elif piece_name.begins_with("Ферзь"):
		var is_straight: bool = (
			row_difference == 0 or column_difference == 0
		)
		var is_diagonal: bool = (
			abs(row_difference) == abs(column_difference)
		)

		if not is_straight and not is_diagonal:
			return false
	else:
		return false

	return is_path_clear(
		from_row,
		from_column,
		target_row,
		target_column
	)
	
	
	
func has_legal_move(is_white: bool) -> bool:
	for child in board.get_children():
		if not child is Button:
			continue

		var from_cell := child as Button
		var piece := get_piece_in_cell(from_cell)

		if piece == null:
			continue

		if is_white_piece(piece) != is_white:
			continue

		for target_child in board.get_children():
			if not target_child is Button:
				continue

			var to_cell := target_child as Button

			if from_cell == to_cell:
				continue

			if not is_valid_move(from_cell, to_cell, piece):
				continue

			# Нельзя брать короля напрямую.
			var target_piece := get_piece_in_cell(to_cell)
			if target_piece != null:
				if target_piece.animation.begins_with("Король"):
					continue

			# Временно моделируем ход.
			if target_piece != null:
				to_cell.remove_child(target_piece)

			from_cell.remove_child(piece)
			to_cell.add_child(piece)

			var safe: bool = not is_king_in_check(is_white)

			# Восстанавливаем исходную позицию.
			to_cell.remove_child(piece)
			from_cell.add_child(piece)

			if target_piece != null:
				to_cell.add_child(target_piece)

			piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

			if target_piece != null:
				target_piece.position = Vector2(
					CELL_SIZE / 2.0,
					CELL_SIZE / 2.0
				)

			if safe:
				return true

	return false




func update_game_state() -> void:

	if game_over:
		status_label.text = game_result
		set_board_enabled(false)
		return

	var side_to_move: bool = white_turn
	var in_check: bool = is_king_in_check(side_to_move)
	var can_move: bool = has_legal_move(side_to_move)

	if not can_move:
		if in_check:
			finish_game(
				"Мат! Победили\n" +
				("чёрные" if side_to_move else "белые"),
				"black" if side_to_move else "white"
			)
		else:
			finish_game("Пат! Ничья")

		return

	if in_check:
		AudioManager.play("check")

	if is_insufficient_material():
		finish_game("Ничья!\nНедостаточно фигур\nдля мата")
		return

	if halfmove_clock >= 100:
		finish_game("Ничья! Правило 50 ходов")
		return

	if in_check:
		status_label.text = (
			"Шах! Ход белых" if side_to_move
			else "Шах! Ход чёрных"
		)
	else:
		update_status()



func is_insufficient_material() -> bool:
	var white_pieces: Array[String] = []
	var black_pieces: Array[String] = []

	for child in board.get_children():
		if not child is Button:
			continue

		var piece = get_piece_in_cell(child)
		if piece == null:
			continue

		var animation_name: String = piece.animation
		var piece_type: String = animation_name.split("_")[0]

		if piece_type == "Король":
			continue

		if is_white_piece(piece):
			white_pieces.append(piece_type)
		else:
			black_pieces.append(piece_type)

	# Король против короля.
	if white_pieces.is_empty() and black_pieces.is_empty():
		return true

	# Король и один слон или конь против короля.
	if white_pieces.size() == 1 and black_pieces.is_empty():
		if white_pieces[0] == "Слон" or white_pieces[0] == "Конь":
			return true

	if black_pieces.size() == 1 and white_pieces.is_empty():
		if black_pieces[0] == "Слон" or black_pieces[0] == "Конь":
			return true

	# Король и два коня против короля.
	if white_pieces.size() == 2 and black_pieces.is_empty():
		if white_pieces[0] == "Конь" and white_pieces[1] == "Конь":
			return true

	if black_pieces.size() == 2 and white_pieces.is_empty():
		if black_pieces[0] == "Конь" and black_pieces[1] == "Конь":
			return true

	return false






func set_board_enabled(enabled: bool) -> void:
	for child in board.get_children():
		if child is Button:
			child.disabled = not enabled


func setup_promotion_dialog() -> void:
	promotion_popup = PopupPanel.new()
	promotion_popup.name = "PromotionPopup"
	add_child(promotion_popup)

	var container := VBoxContainer.new()
	container.add_theme_constant_override("separation", 8)
	promotion_popup.add_child(container)

	var title := Label.new()
	title.text = "Выберите фигуру"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	container.add_child(title)

	var pieces: Array[String] = [
		"Ферзь",
		"Ладья",
		"Слон",
		"Конь"
	]

	for piece_name in pieces:
		var button := Button.new()
		button.text = piece_name
		button.custom_minimum_size = Vector2(180, 40)
		button.pressed.connect(
			_on_promotion_choice.bind(piece_name)
		)
		container.add_child(button)




func _on_promotion_choice(piece_name: String) -> void:
	print("PROMOTION CHOICE: ", piece_name)
	print("Is server: ", multiplayer.is_server())
	print("Pending piece: ", promotion_pending_piece)

	if network_game and not multiplayer.is_server():
		AudioManager.play("promotion")
		rpc_id(1, "rpc_submit_promotion", piece_name)
		promotion_popup.hide()
		return

	_finish_promotion(piece_name)


func _finish_promotion(piece_name: String) -> void:
	if promotion_pending_piece == null:
		return
	AudioManager.play("promotion")

	var animation_name := piece_name

	if piece_name == "Ладья":
		animation_name = "Башня"

	var color_suffix := "_Б" if is_white_piece(promotion_pending_piece) else "_Ч"

	promotion_pending_piece.animation = animation_name + color_suffix
	promotion_pending_piece.frame = 0
	promotion_pending_piece.stop()

	print("Пешка превращена в: ", promotion_pending_piece.animation)

	promotion_pending_piece = null
	promotion_pending_cell = null
	promotion_popup.hide()
	
	add_clock_increment()
	white_turn = not white_turn

	if register_position():
		finish_game("Ничья! Троекратное повторение позиции")
		
		if network_game and multiplayer.is_server():
			send_board_state()
		
		return

	update_game_state()

	if network_game and multiplayer.is_server():
		send_board_state()




func get_legal_moves_for_piece(from_cell: Button) -> Array[Button]:
	var legal_moves: Array[Button] = []

	var piece := get_piece_in_cell(from_cell)
	if piece == null:
		return legal_moves

	var moving_side := is_white_piece(piece)

	for child in board.get_children():
		if not child is Button:
			continue

		var to_cell := child as Button

		if to_cell == from_cell:
			continue
		
		# Chess960: специальный ход короля направлен на исходную клетку ладьи.
		# Это не перехватывает обычные ходы короля на c/g.
		if piece.animation.begins_with("Король"):
			var row: int = 7 if moving_side else 0
			var from_col: int = int(from_cell.name.split("_")[2])
			var to_row: int = int(to_cell.name.split("_")[1])
			var to_col: int = int(to_cell.name.split("_")[2])
			var king_start: int = white_king_start_column if moving_side else black_king_start_column

			if int(from_cell.name.split("_")[1]) == row and from_col == king_start and to_row == row:
				if is_chess960:
					var kingside_rook: int = white_kingside_rook_column if moving_side else black_kingside_rook_column
					var queenside_rook: int = white_queenside_rook_column if moving_side else black_queenside_rook_column
					var target_piece := get_piece_in_cell(to_cell)
					if (
						to_col == kingside_rook
						and target_piece != null
						and target_piece.animation.begins_with("Башня")
						and is_white_piece(target_piece) == moving_side
						and can_castle(moving_side, true)
					):
						legal_moves.append(to_cell)
						continue
					if (
						to_col == queenside_rook
						and target_piece != null
						and target_piece.animation.begins_with("Башня")
						and is_white_piece(target_piece) == moving_side
						and can_castle(moving_side, false)
					):
						legal_moves.append(to_cell)
						continue
				else:
					if to_col == 6 and can_castle(moving_side, true):
						legal_moves.append(to_cell)
						continue
					if to_col == 2 and can_castle(moving_side, false):
						legal_moves.append(to_cell)
						continue

		var is_en_passant_move := false

		if piece.animation.begins_with("Пешка"):
			var from_row := int(from_cell.name.split("_")[1])
			var from_col := int(from_cell.name.split("_")[2])
			var to_row := int(to_cell.name.split("_")[1])
			var to_col := int(to_cell.name.split("_")[2])

			var direction := -1 if is_white_piece(piece) else 1

			if (
				Vector2i(to_row, to_col) == en_passant_target
				and get_piece_in_cell(to_cell) == null
				and to_row - from_row == direction
				and abs(to_col - from_col) == 1
				and en_passant_pawn_cell == Vector2i(from_row, to_col)
			):
				var captured_cell := get_cell_at(
					en_passant_pawn_cell.x,
					en_passant_pawn_cell.y
				)
				var captured_piece := get_piece_in_cell(captured_cell)

				if (
					captured_piece != null
					and captured_piece.animation.begins_with("Пешка")
					and is_white_piece(captured_piece) != is_white_piece(piece)
				):
					is_en_passant_move = true

		if not is_en_passant_move:
			if not is_valid_move(from_cell, to_cell, piece):
				continue



		# Нельзя брать короля напрямую.
		var target_piece := get_piece_in_cell(to_cell)
		if target_piece != null:
			if target_piece.animation.begins_with("Король"):
				continue

		# Определяем, является ли ход взятием на проходе.
		var en_passant_captured_cell: Button = null
		var en_passant_captured_piece: Node2D = null

		if (
			piece.animation.begins_with("Пешка")
			and Vector2i(
				int(to_cell.name.split("_")[1]),
				int(to_cell.name.split("_")[2])
			) == en_passant_target
			and target_piece == null
		):
			en_passant_captured_cell = get_cell_at(
				en_passant_pawn_cell.x,
				en_passant_pawn_cell.y
			)

			en_passant_captured_piece = get_piece_in_cell(
				en_passant_captured_cell
			)

		# Временно убираем обычную взятую фигуру.
		if target_piece != null:
			to_cell.remove_child(target_piece)

		# При взятии на проходе временно убираем взятую пешку.
		if en_passant_captured_piece != null:
			en_passant_captured_cell.remove_child(
				en_passant_captured_piece
			)

		# Временно моделируем ход.
		from_cell.remove_child(piece)
		to_cell.add_child(piece)

		var safe := not is_king_in_check(moving_side)

		# Восстанавливаем исходную позицию.
		to_cell.remove_child(piece)
		from_cell.add_child(piece)

		if target_piece != null:
			to_cell.add_child(target_piece)

		if en_passant_captured_piece != null:
			en_passant_captured_cell.add_child(
				en_passant_captured_piece
			)

		piece.position = Vector2(
			CELL_SIZE / 2.0,
			CELL_SIZE / 2.0
		)

		if target_piece != null:
			target_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

		if en_passant_captured_piece != null:
			en_passant_captured_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

		if safe:
			legal_moves.append(to_cell)

	return legal_moves




func get_position_key() -> String:
	var position_parts: Array[String] = []

	# Записываем расположение всех фигур.
	for child in board.get_children():
		if not child is Button:
			continue

		var cell := child as Button
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		position_parts.append(
			cell.name + ":" + piece.animation
		)

	# Учитываем, чей сейчас ход.
	position_parts.append("turn:" + str(white_turn))

	# Учитываем права на рокировку.
	position_parts.append("wk:" + str(not white_king_moved))
	position_parts.append("bk:" + str(not black_king_moved))
	position_parts.append("wlr:" + str(not white_left_rook_moved))
	position_parts.append("wrr:" + str(not white_right_rook_moved))
	position_parts.append("blr:" + str(not black_left_rook_moved))
	position_parts.append("brr:" + str(not black_right_rook_moved))
	position_parts.append("variant:" + ("960" if is_chess960 else "classic"))
	position_parts.append("wkfile:" + str(white_king_start_column))
	position_parts.append("bkfile:" + str(black_king_start_column))
	position_parts.append("wqrook:" + str(white_queenside_rook_column))
	position_parts.append("wkrook:" + str(white_kingside_rook_column))
	position_parts.append("bqrook:" + str(black_queenside_rook_column))
	position_parts.append("bkrook:" + str(black_kingside_rook_column))

	# Учитываем возможность взятия на проходе.
	position_parts.append(
		"ep:" + str(en_passant_target.x) + "," +
		str(en_passant_target.y)
	)

	return "|".join(position_parts)


func register_position() -> bool:
	var key: String = get_position_key()

	var count: int = position_history.get(key, 0)
	count += 1
	position_history[key] = count

	return count >= 3


func setup_network_game() -> void:
	network_game = (
		multiplayer.multiplayer_peer != null
		and multiplayer.multiplayer_peer.get_connection_status()
			!= MultiplayerPeer.CONNECTION_DISCONNECTED
	)

	if not network_game:
		return

	if multiplayer.is_server():
		if not multiplayer.peer_disconnected.is_connected(
			_on_peer_disconnected
		):
			multiplayer.peer_disconnected.connect(
				_on_peer_disconnected
			)
	else:
		if not multiplayer.server_disconnected.is_connected(
			_on_server_disconnected_game
		):
			multiplayer.server_disconnected.connect(
				_on_server_disconnected_game
			)


func get_cell_coordinates(cell: Button) -> Vector2i:
	var parts := cell.name.split("_")
	return Vector2i(int(parts[1]), int(parts[2]))


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_move(from_row: int, from_col: int,
		to_row: int, to_col: int) -> void:
	if game_over:
		return
	
	if not multiplayer.is_server():
		return

	var sender_id := multiplayer.get_remote_sender_id()

	if not multiplayer.get_peers().has(sender_id):
		return

	# Цвет клиента всегда противоположен цвету хоста.
	var client_is_white := not host_is_white

	# Клиент может ходить только в свою очередь.
	if white_turn != client_is_white:
		return

	var from_cell := get_cell_at(from_row, from_col)
	var to_cell := get_cell_at(to_row, to_col)
	var piece := get_piece_in_cell(from_cell)

	if piece == null:
		return

	# Клиент может передвигать только свои фигуры.
	if is_white_piece(piece) != client_is_white:
		return

	# Проверяем ход существующей функцией проекта.
	var legal_moves := get_legal_moves_for_piece(from_cell)

	if to_cell not in legal_moves:
		return

	promotion_requester_id = sender_id

	move_piece(from_cell, to_cell)


@rpc("authority", "call_remote", "reliable")
func rpc_receive_board_state(state: Dictionary) -> void:
	if multiplayer.is_server():
		return

	apply_board_state(state)

@rpc("any_peer", "call_remote", "reliable")
func rpc_submit_promotion(piece_name: String) -> void:
	print("PROMOTION RPC RECEIVED")
	print("Sender: ", multiplayer.get_remote_sender_id())
	print("Requester: ", promotion_requester_id)
	print("Piece: ", piece_name)
	print("Pending piece: ", promotion_pending_piece)
	
	if not multiplayer.is_server():
		return

	var sender_id := multiplayer.get_remote_sender_id()

	if sender_id != promotion_requester_id:
		return

	if promotion_pending_piece == null:
		return

	if piece_name not in ["Ферзь", "Ладья", "Башня", "Слон", "Конь"]:
		return

	_finish_promotion(piece_name)


@rpc("authority", "call_remote", "reliable")
func rpc_show_promotion_popup() -> void:
	if multiplayer.is_server():
		return

	promotion_popup.popup_centered()


func send_board_state() -> void:
	if not multiplayer.is_server():
		return

	var state := create_board_state()
	rpc("rpc_receive_board_state", state)


func create_board_state() -> Dictionary:
	var pieces: Dictionary = {}

	for row in range(BOARD_SIZE):
		for col in range(BOARD_SIZE):
			var cell := get_cell_at(row, col)
			var piece := get_piece_in_cell(cell)

			if piece != null:
				pieces[cell.name] = piece.animation

	return {
		"pieces": pieces,
		"white_turn": white_turn,
		"is_chess960": is_chess960,
		"save_position": GameSession.save_position,
		"initial_back_rank": initial_back_rank.duplicate(),
		"white_king_start_column": white_king_start_column,
		"black_king_start_column": black_king_start_column,
		"white_queenside_rook_column": white_queenside_rook_column,
		"white_kingside_rook_column": white_kingside_rook_column,
		"black_queenside_rook_column": black_queenside_rook_column,
		"black_kingside_rook_column": black_kingside_rook_column,
		
		"host_is_white": host_is_white,
		
		"custom_time_minutes": GameSession.custom_time_minutes,
		"custom_time_increment_seconds": GameSession.custom_time_increment_seconds,

		"white_king_moved": white_king_moved,
		"black_king_moved": black_king_moved,

		"white_left_rook_moved": white_left_rook_moved,
		"white_right_rook_moved": white_right_rook_moved,
		"black_left_rook_moved": black_left_rook_moved,
		"black_right_rook_moved": black_right_rook_moved,

		"en_passant_target": en_passant_target,
		"en_passant_pawn_cell": en_passant_pawn_cell,

		"last_move_from": last_move_from,
		"last_move_to": last_move_to,

		"halfmove_clock": halfmove_clock,
		
		"selected_time": GameSession.selected_time,
		"clock_enabled": clock_enabled,
		"clock_increment": clock_increment,
		"white_time_seconds": white_time_seconds,
		"black_time_seconds": black_time_seconds,
		
		"game_over": game_over,
		"game_result": game_result,
		"game_winner": game_winner
	}


func apply_board_state(state: Dictionary) -> void:
	applying_network_state = true

	is_chess960 = state.get("is_chess960", false)
	GameSession.selected_variant = "chess 960" if is_chess960 else "classic"
	GameSession.save_position = state.get("save_position", GameSession.save_position)
	initial_back_rank.clear()
	for piece_name in state.get("initial_back_rank", ["Башня", "Конь", "Слон", "Ферзь", "Король", "Слон", "Конь", "Башня"]):
		initial_back_rank.append(str(piece_name))
	white_king_start_column = int(state.get("white_king_start_column", 4))
	black_king_start_column = int(state.get("black_king_start_column", 4))
	white_queenside_rook_column = int(state.get("white_queenside_rook_column", 0))
	white_kingside_rook_column = int(state.get("white_kingside_rook_column", 7))
	black_queenside_rook_column = int(state.get("black_queenside_rook_column", 0))
	black_kingside_rook_column = int(state.get("black_kingside_rook_column", 7))

	var pieces: Dictionary = state["pieces"]

	# Удаляем все фигуры с доски.
	for row in range(BOARD_SIZE):
		for col in range(BOARD_SIZE):
			var cell := get_cell_at(row, col)

			for child in cell.get_children():
				if child is AnimatedSprite2D:
					cell.remove_child(child)
					child.queue_free()

	# Восстанавливаем фигуры.
	for cell_name in pieces:
		var cell := board.get_node_or_null(NodePath(cell_name))

		if cell == null:
			continue

		add_piece(cell, pieces[cell_name])

	white_turn = state["white_turn"]
	
	host_is_white = state.get("host_is_white", true)

	white_king_moved = state["white_king_moved"]
	black_king_moved = state["black_king_moved"]

	white_left_rook_moved = state["white_left_rook_moved"]
	white_right_rook_moved = state["white_right_rook_moved"]
	black_left_rook_moved = state["black_left_rook_moved"]
	black_right_rook_moved = state["black_right_rook_moved"]

	en_passant_target = state["en_passant_target"]
	en_passant_pawn_cell = state["en_passant_pawn_cell"]

	last_move_from = state["last_move_from"]
	last_move_to = state["last_move_to"]

	halfmove_clock = state["halfmove_clock"]
	
	GameSession.selected_time = state.get(
		"selected_time",
		"no time"
	)
	
	GameSession.custom_time_minutes = state.get(
		"custom_time_minutes",
		10
	)

	GameSession.custom_time_increment_seconds = state.get(
		"custom_time_increment_seconds",
		0
	)
	
	clock_enabled = state.get("clock_enabled", false)
	clock_increment = state.get("clock_increment", 0.0)

	white_time_seconds = state.get("white_time_seconds", 0.0)
	black_time_seconds = state.get("black_time_seconds", 0.0)

	update_clock_labels()
	
	game_over = state.get("game_over", false)
	game_result = state.get("game_result", "")
	game_winner = state.get("game_winner", "draw")
	
	if not game_over:
		host_rematch_ready = false
		client_rematch_ready = false
		rematch_request_sent = false
		stats_recorded = false
	
	selected_cell = null
	legal_move_cells.clear()

	update_board_highlight()
	update_game_state()
	update_board_orientation()
	
	# Разблокируем доску после получения новой партии.
	set_board_enabled(not game_over)
	
	applying_network_state = false
	
	if game_over:
		record_game_stats()


##   winner — "white", "black" или "draw" (по умолчанию ничья)
func finish_game(result: String, winner: String = "draw") -> void:
	if result.begins_with("Мат!"):
		AudioManager.play("checkmate")
	elif result.begins_with("Пат!"):
		AudioManager.play("stalemate")
	else:
		AudioManager.play("game_end")

	if game_over:
		return
	# Выполняем выдачу достижения после завершения текущего вызова.
	if result.begins_with("Мат!") and (winner == "white" or winner == "black"):
		GameData.call_deferred("try_unlock_rook_checkmate", board, winner == "white")
 
	game_over = true
	game_result = result
	game_winner = winner
 
	status_label.text = result
	set_board_enabled(false)
	record_game_stats()
 
	print("Партия завершена: ", result)
 
	# Только хост рассылает результат (вместе с победителем).
	if network_game and multiplayer.is_server():
		send_board_state()
 


func surrender() -> void:
	if game_over:
		return

	if multiplayer.multiplayer_peer == null:
		return

	if multiplayer.is_server():
		var loser := "белые" if host_is_white else "чёрные"
		var winner := "чёрные" if host_is_white else "белые"

		finish_game(
			loser.capitalize() + " сдались!\nПобедили " + winner,
			"black" if host_is_white else "white"
		)
	else:
		rpc_id(1, "rpc_request_surrender")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_surrender() -> void:
	if not multiplayer.is_server():
		return

	if game_over:
		return

	var sender_id := multiplayer.get_remote_sender_id()
	print("Запрос на сдачу от клиента ID: ", sender_id)

	# Проверяем, что отправитель действительно подключён.
	if sender_id <= 1:
		print("Некорректный ID отправителя")
		return

	if not multiplayer.get_peers().has(sender_id):
		print("Такого подключённого клиента нет")
		return

	var client_is_white := not host_is_white

	var loser := "белые" if client_is_white else "чёрные"
	var winner := "чёрные" if client_is_white else "белые"

	finish_game(
		loser.capitalize() + " сдались!\nПобедили " + winner,
		host_color_name()
	)

@rpc("any_peer", "call_remote", "reliable")
func rpc_request_leave() -> void:
	if not multiplayer.is_server():
		return

	var sender_id := multiplayer.get_remote_sender_id()

	if sender_id <= 1:
		return

	if not multiplayer.get_peers().has(sender_id):
		return

	print("Клиент ", sender_id, " покидает партию")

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

	print("Соединение с\nхостом потеряно")


func leave_network_game() -> void:
	if multiplayer.multiplayer_peer == null:
		return

	set_board_enabled(false)

	var peer := multiplayer.multiplayer_peer

	if multiplayer.is_server():
		# Хост закрывает сервер.
		peer.close()
		multiplayer.multiplayer_peer = null
	else:
		# Клиент сначала сообщает хосту о выходе.
		rpc_id(1, "rpc_request_leave")

		# Даём RPC время дойти до хоста.
		await get_tree().create_timer(0.3).timeout

		# Закрываем соединение клиента.
		if multiplayer.multiplayer_peer == peer:
			peer.close()
			multiplayer.multiplayer_peer = null

	print("Выход из сетевой партии")


func request_rematch() -> void:
	if not game_over:
		return

	if multiplayer.multiplayer_peer == null:
		return

	if multiplayer.is_server():
		if host_rematch_ready:
			return

		host_rematch_ready = true

		status_label.text = "Вы согласились\nна реванш.\nОжидаем игрока..."

		rpc(
			"rpc_rematch_status",
			host_rematch_ready,
			client_rematch_ready
		)

		check_rematch_ready()

	else:
		if rematch_request_sent:
			return

		rematch_request_sent = true

		status_label.text = "Вы согласились\nна реванш.\nОжидаем игрока..."

		rpc_id(1, "rpc_request_rematch")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_rematch() -> void:
	if not multiplayer.is_server():
		return

	if not game_over:
		return

	var sender_id := multiplayer.get_remote_sender_id()

	if not multiplayer.get_peers().has(sender_id):
		return

	if client_rematch_ready:
		return

	client_rematch_ready = true

	# Обновляем текст непосредственно у хоста.
	if host_rematch_ready:
		status_label.text = "Оба игрока\nсогласны!\nНачинаем реванш..."
	else:
		status_label.text = "Игрок согласен\nна реванш.\nОжидаем вас..."

	# Отправляем обновлённый статус клиенту.
	rpc(
		"rpc_rematch_status",
		host_rematch_ready,
		client_rematch_ready
	)

	check_rematch_ready()

@rpc("authority", "call_remote", "reliable")
func rpc_rematch_status(
	host_ready: bool,
	client_ready: bool
) -> void:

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
	if not multiplayer.is_server():
		return

	if host_rematch_ready and client_rematch_ready:
		start_rematch()


func start_rematch() -> void:
	if not multiplayer.is_server():
		return

	if not game_over:
		return

	if not host_rematch_ready or not client_rematch_ready:
		return

	# Сбрасываем согласие игроков.
	host_rematch_ready = false
	client_rematch_ready = false
	rematch_request_sent = false

	# Сбрасываем результат партии.
	game_over = false
	game_result = ""
	game_winner = "draw"
	stats_recorded = false
	reset_chess_clock()

	# Меняем цвета игроков.
	host_is_white = not host_is_white
	update_board_orientation()

	# Белые всегда начинают первыми.
	white_turn = true

	# Вариант выбирается через GameSession. Новая позиция генерируется
	# только хостом, после чего передаётся клиенту через board state.
	is_chess960 = GameSession.selected_variant == "chess 960"
	if is_chess960:
		if not GameSession.save_position or initial_back_rank.size() != 8:
			initial_back_rank = generate_chess960_back_rank()
		else:
			# Восстанавливаем файлы короля и ладей из сохранённой расстановки.
			reset_castling_state()
	else:
		initial_back_rank = ["Башня", "Конь", "Слон", "Ферзь", "Король", "Слон", "Конь", "Башня"]
		reset_castling_state()

	# Сбрасываем права на рокировку.
	white_king_moved = false
	black_king_moved = false

	white_left_rook_moved = false
	white_right_rook_moved = false

	black_left_rook_moved = false
	black_right_rook_moved = false

	# Сбрасываем взятие на проходе.
	en_passant_target = Vector2i(-1, -1)
	en_passant_pawn_cell = Vector2i(-1, -1)

	# Сбрасываем последний ход.
	last_move_from = Vector2i(-1, -1)
	last_move_to = Vector2i(-1, -1)

	# Сбрасываем счётчик полуходов.
	halfmove_clock = 0

	# Сбрасываем выбранные клетки.
	selected_cell = null
	legal_move_cells.clear()

	# Сбрасываем ожидающее превращение.
	promotion_pending_piece = null
	promotion_pending_cell = null

	if promotion_popup != null:
		promotion_popup.hide()

	# Удаляем старые фигуры и восстанавливаем начальную позицию.
	for row in range(BOARD_SIZE):
		for col in range(BOARD_SIZE):
			var cell := get_cell_at(row, col)

			# Сначала полностью отсоединяем старые фигуры.
			for child in cell.get_children():
				if child is AnimatedSprite2D:
					cell.remove_child(child)
					child.queue_free()

	# Теперь клетки гарантированно свободны.
	# Восстанавливаем начальную расстановку.
	for row in range(BOARD_SIZE):
		for col in range(BOARD_SIZE):
			var cell := get_cell_at(row, col)
			var animation_name := get_piece_animation(row, col)

			if animation_name != "":
				add_piece(cell, animation_name)

	# Полностью очищаем историю повторений.
	position_history.clear()

	# Регистрируем начальную позицию новой партии.
	register_position()

	# Обновляем интерфейс.
	update_board_highlight()
	update_game_state()

	# Разрешаем ходы.
	set_board_enabled(true)

	# Отправляем новую доску клиенту.
	send_board_state()

	print("Началась новая партия — реванш!")


func flip_board(flipped: bool) -> void:
	if board_flipped == flipped:
		return

	board_flipped = flipped

	for visual_index in range(BOARD_SIZE * BOARD_SIZE):
		var logical_index := visual_index

		if flipped:
			logical_index = BOARD_SIZE * BOARD_SIZE - 1 - visual_index

		var row := logical_index / BOARD_SIZE
		var col := logical_index % BOARD_SIZE

		var cell_name := "Cell_%d_%d" % [row, col]
		var cell := board.get_node_or_null(cell_name)

		if cell != null:
			board.move_child(cell, visual_index)

	board.queue_sort()
	
	# Подписи вокруг доски переворачиваются вместе с доской.
	if board_notation != null:
		board_notation.set_flipped(flipped)


func update_board_orientation() -> void:
	var local_is_white := true

	if multiplayer.multiplayer_peer != null:
		if multiplayer.is_server():
			local_is_white = host_is_white
		else:
			local_is_white = not host_is_white

	flip_board(not local_is_white)


func setup_chess_clock() -> void:
	clock_enabled = true
	clock_increment = 0.0
	last_clock_tick_second = -1
	white_clock_warning_played = false
	black_clock_warning_played = false

	match GameSession.selected_time:
		"no time":
			clock_enabled = false
			white_time_seconds = 0.0
			black_time_seconds = 0.0

		"rapid":
			white_time_seconds = 600.0
			black_time_seconds = 600.0

		"blitz":
			white_time_seconds = 180.0
			black_time_seconds = 180.0
			clock_increment = 2.0

		"bullet":
			white_time_seconds = 60.0
			black_time_seconds = 60.0
			clock_increment = 1.0

		"your time":
			white_time_seconds = GameSession.custom_time_minutes * 60.0
			black_time_seconds = GameSession.custom_time_minutes * 60.0
			clock_increment = GameSession.custom_time_increment_seconds

		_:
			clock_enabled = false
			white_time_seconds = 0.0
			black_time_seconds = 0.0

	create_clock_labels()
	update_clock_labels()


func create_clock_labels() -> void:
	if top_clock_label == null or bottom_clock_label == null:
		push_warning("Часы: назначьте top_clock_label и bottom_clock_label в инспекторе")
		return
	# Если у метки задан Label Settings, он перебивает цвет темы,
	# поэтому каждой метке даём собственную копию и красим её.
	_top_clock_settings = _own_label_settings(top_clock_label)
	_bottom_clock_settings = _own_label_settings(bottom_clock_label)
	_set_clock_visible(clock_enabled)
 
 
## Копирует Label Settings метки в её собственный экземпляр (null, если Label Settings не задан).
func _own_label_settings(label: Label) -> LabelSettings:
	var current: LabelSettings = label.label_settings
	if current == null:
		return null
	var copy := LabelSettings.new()
	copy.font = current.font
	copy.font_size = current.font_size
	copy.font_color = current.font_color
	copy.line_spacing = current.line_spacing
	copy.outline_size = current.outline_size
	copy.outline_color = current.outline_color
	copy.shadow_size = current.shadow_size
	copy.shadow_color = current.shadow_color
	copy.shadow_offset = current.shadow_offset
	label.label_settings = copy
	return copy
 
 
## Задаёт цвет шрифта метки: через её LabelSettings, а если его нет — через override темы.
func _set_clock_color(label: Label, settings: LabelSettings, color: Color) -> void:
	if settings != null:
		settings.font_color = color
	else:
		label.add_theme_color_override("font_color", color)
 
 
func _set_clock_visible(is_visible_now: bool) -> void:
	for node in [top_clock_rect, top_clock_label, bottom_clock_rect, bottom_clock_label]:
		if node != null:
			node.visible = is_visible_now
 
 
func update_clock_labels() -> void:
	if top_clock_label == null or bottom_clock_label == null:
		return
 
	_set_clock_visible(clock_enabled)  # при игре не на время всё скрыто
	if not clock_enabled:
		return
 
	# Игрок видит своё время снизу, время соперника сверху.
	var local_is_white: bool = is_local_player_white()
	var own_time: float = white_time_seconds if local_is_white else black_time_seconds
	var opponent_time: float = black_time_seconds if local_is_white else white_time_seconds
 
	bottom_clock_label.text = format_clock_time(own_time)
	top_clock_label.text = format_clock_time(opponent_time)
 
	# Активным цветом подсвечиваем часы того, чей сейчас ход.
	var own_turn: bool = white_turn == local_is_white
	_set_clock_color(bottom_clock_label, _bottom_clock_settings,
		clock_active_color if own_turn else clock_inactive_color)
	_set_clock_color(top_clock_label, _top_clock_settings,
		clock_inactive_color if own_turn else clock_active_color)
 




func format_clock_time(seconds: float) -> String:
	var total_seconds := maxi(0, ceili(seconds))
	var minutes := total_seconds / 60
	var remaining_seconds := total_seconds % 60

	return "%02d:%02d" % [minutes, remaining_seconds]


func _process(delta: float) -> void:
	if not clock_enabled or game_over:
		return

	# В сетевой игре время считает только хост.
	if network_game and not multiplayer.is_server():
		return

	if white_turn:
		white_time_seconds = maxf(
			0.0,
			white_time_seconds - delta
		)
	else:
		black_time_seconds = maxf(
			0.0,
			black_time_seconds - delta
		)

	_update_clock_audio()
	update_clock_labels()

	# Проверяем окончание времени.
	if white_time_seconds <= 0.0:
		white_time_seconds = 0.0
		finish_game("Время белых истекло!\nПобедили чёрные", "black")
		return

	if black_time_seconds <= 0.0:
		black_time_seconds = 0.0
		finish_game("Время чёрных истекло!\nПобедили белые", "white")
		return

	# Отправляем клиенту актуальное время два раза в секунду.
	if network_game:
		clock_sync_timer += delta

		if clock_sync_timer >= 0.5:
			clock_sync_timer = 0.0

			rpc(
				"rpc_receive_clock",
				white_time_seconds,
				black_time_seconds
			)

@rpc("authority", "call_remote", "unreliable")
func rpc_receive_clock(
	new_white_time: float,
	new_black_time: float
) -> void:
	if multiplayer.is_server():
		return

	white_time_seconds = new_white_time
	black_time_seconds = new_black_time

	update_clock_labels()


func _update_clock_audio() -> void:
	var active_time: float = white_time_seconds if white_turn else black_time_seconds
	if white_turn and active_time <= 20.0 and not white_clock_warning_played:
		AudioManager.play("clock_warning")
		white_clock_warning_played = true
	elif not white_turn and active_time <= 20.0 and not black_clock_warning_played:
		AudioManager.play("clock_warning")
		black_clock_warning_played = true

	var current_second: int = int(ceil(active_time))
	if current_second <= 10 and current_second != last_clock_tick_second:
		AudioManager.play("clock_tick")
	last_clock_tick_second = current_second


func add_clock_increment() -> void:
	if not clock_enabled:
		return

	# white_turn здесь ещё обозначает игрока,
	# который только что сделал ход.
	if white_turn:
		white_clock_warning_played = false
	else:
		black_clock_warning_played = false
	last_clock_tick_second = -1
	if white_turn:
		white_time_seconds += clock_increment
	else:
		black_time_seconds += clock_increment

	update_clock_labels()


func reset_chess_clock() -> void:
	clock_sync_timer = 0.0
	clock_increment = 0.0

	match GameSession.selected_time:
		"rapid":
			clock_enabled = true
			white_time_seconds = 600.0
			black_time_seconds = 600.0

		"blitz":
			clock_enabled = true
			white_time_seconds = 180.0
			black_time_seconds = 180.0
			clock_increment = 2.0

		"bullet":
			clock_enabled = true
			white_time_seconds = 60.0
			black_time_seconds = 60.0
			clock_increment = 1.0
		
		"your time":
			clock_enabled = true
			white_time_seconds = GameSession.custom_time_minutes * 60.0
			black_time_seconds = GameSession.custom_time_minutes * 60.0
			clock_increment = GameSession.custom_time_increment_seconds
		
		_:
			clock_enabled = false
			white_time_seconds = 0.0
			black_time_seconds = 0.0


	update_clock_labels()


func _on_client_connected() -> void:
	if not multiplayer.is_server():
		return

	print("Клиент подключился. Отправляем начальное состояние.")

	for peer_id in multiplayer.get_peers():
		rpc_id(
			peer_id,
			"rpc_receive_board_state",
			create_board_state()
		)


func _notify_game_scene_ready() -> void:
	if multiplayer.is_server():
		return

	if multiplayer.multiplayer_peer == null:
		return

	print("Клиент сообщает, что игровая сцена готова")

	LanNetwork.rpc_id(1, "rpc_client_game_scene_ready")



func _on_client_game_scene_ready(peer_id: int) -> void:
	if not multiplayer.is_server():
		return

	# Сначала проверяем, что игрок действительно подключён.
	if peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
		return

	# Только после проверки отправляем профиль.
	send_local_profile_to(peer_id)

	print("Отправляем начальное состояние клиенту: ", peer_id)

	rpc_id(
		peer_id,
		"rpc_receive_board_state",
		create_board_state()
	)



## Играет ли белыми ЭТО устройство (хост или клиент).
func is_local_player_white() -> bool:
	if network_game and not multiplayer.is_server():
		return not host_is_white
	return host_is_white
 
 
func host_color_name() -> String:
	return "white" if host_is_white else "black"
 
 
func host_color_word() -> String:
	return "белые" if host_is_white else "чёрные"
 
 
## Режим партии для истории в профиле. Ключи локализации: MODE_CHESS960, MODE_BLITZ,
## MODE_RAPID, MODE_BULLET, MODE_CUSTOM, MODE_CLASSIC.
func get_stats_mode() -> String:
	if is_chess960:
		return "chess960"
	match GameSession.selected_time:
		"blitz", "rapid", "bullet":
			return GameSession.selected_time
		"your time":
			return "custom"
	return "classic"
 
 
## Записывает итог партии в профиль ЭТОГО устройства (один раз за партию).
func record_game_stats() -> void:
	if stats_recorded or not game_over:
		return
	stats_recorded = true
 
	var outcome := "draw"
	if game_winner == "white" or game_winner == "black":
		outcome = "win" if (game_winner == "white") == is_local_player_white() else "loss"
	var kind := "network" if network_game else "local"
	PlayerStats.record_game("chess", get_stats_mode(), kind, outcome, opponent_nickname)
 
 
## Карточка соперника: ник и фото приходят по сети (см. rpc_receive_opponent_profile).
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
		return

	if peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
		return

	var profile: Dictionary = NetworkProfile.make_local()

	rpc_id(
		peer_id,
		"rpc_receive_opponent_profile",
		profile["nickname"],
		profile["avatar"]
	)

 
 
@rpc("any_peer", "call_remote", "reliable")
func rpc_receive_opponent_profile(nickname: String, avatar_png: PackedByteArray) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
 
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
