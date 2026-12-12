
extends Control

@export_group("Часы")
## Цвет времени игрока, чей сейчас ход, и игрока, который ждёт.
@export var clock_active_color: Color = Color("#FFD700")
@export var clock_inactive_color: Color = Color.WHITE
## Верхние часы — чёрные, нижние — белые (доска не переворачивается).
@export var top_clock_rect: TextureRect
@export var top_clock_label: Label
@export var bottom_clock_rect: TextureRect
@export var bottom_clock_label: Label
@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (в пикселях, не больше 30).
@export var board_border_width: float = 22.0
@export_group("")

var _top_clock_settings: LabelSettings = null
var _bottom_clock_settings: LabelSettings = null

var PIECE_SCENE: PackedScene = GameData.get_chess_scene()


const piece_scale: Vector2 = Vector2(1.8, 1.8) 
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

const BOARD_SIZE: int = 8
const CELL_SIZE: int = 60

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

# Вариант партии и исходные колонки короля/ладей.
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
var game_finished: bool = false
var last_clock_tick_second: int = -1
var white_clock_warning_played: bool = false
var black_clock_warning_played: bool = false
var board_notation: BoardNotation = null

var position_history: Dictionary = {}
var rook_checkmate_achievement_checked: bool = false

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
	setup_chess_clock()
	
	# Начинаем историю повторений с чистого листа.
	position_history.clear()

	# Запоминаем начальную позицию партии.
	register_position()
	
	print("Белый король: ", find_king(true).name)
	print("Чёрный король: ", find_king(false).name)
	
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
	var n := randi_range(0, 959)
	var rank: Array[String] = ["", "", "", "", "", "", "", ""]

	var light_bishop := (n % 4) * 2 + 1
	n /= 4
	var dark_bishop := (n % 4) * 2
	n /= 4
	rank[light_bishop] = "Слон"
	rank[dark_bishop] = "Слон"

	var empty_squares: Array[int] = []
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)
	var queen_index := n % 6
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

	# В трёх оставшихся клетках порядок всегда Ладья-Король-Ладья.
	empty_squares.clear()
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)
	rank[empty_squares[0]] = "Башня"
	rank[empty_squares[1]] = "Король"
	rank[empty_squares[2]] = "Башня"

	# Обе стороны используют одинаковую расстановку.
	var king_column := empty_squares[1]
	var rook_columns: Array[int] = [empty_squares[0], empty_squares[2]]
	white_king_start_column = king_column
	black_king_start_column = king_column
	white_queenside_rook_column = rook_columns[0]
	white_kingside_rook_column = rook_columns[1]
	black_queenside_rook_column = rook_columns[0]
	black_kingside_rook_column = rook_columns[1]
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

	if selected_cell == null and piece != null:
		if is_white_piece(piece) != white_turn:
			return

	if selected_cell != null:
		# Повторное нажатие только снимает выделение, но не запускает рокировку.
		if selected_cell == cell:
			selected_cell = null
			legal_move_cells.clear()
			update_board_highlight()
			return

		var selected_piece := get_piece_in_cell(selected_cell)

		# В Chess960 рокировка выполняется нажатием на исходную клетку ладьи.
		# Поэтому обычный ход короля на c/g не будет принят за рокировку.
		if selected_piece != null and selected_piece.animation.begins_with("Король") and is_chess960:
			var side_white := is_white_piece(selected_piece)
			var target_row := int(cell.name.split("_")[1])
			var target_col := int(cell.name.split("_")[2])
			var home_row := 7 if side_white else 0
			var kingside_rook := white_kingside_rook_column if side_white else black_kingside_rook_column
			var queenside_rook := white_queenside_rook_column if side_white else black_queenside_rook_column

			if target_row == home_row:
				if target_col == kingside_rook and can_castle(side_white, true):
					perform_castling(side_white, true)
					selected_cell = null
					legal_move_cells.clear()
					update_board_highlight()
					return
				if target_col == queenside_rook and can_castle(side_white, false):
					perform_castling(side_white, false)
					selected_cell = null
					legal_move_cells.clear()
					update_board_highlight()
					return

		if piece != null and selected_piece != null:
			if is_white_piece(piece) == is_white_piece(selected_piece):
				selected_cell = cell
				legal_move_cells = get_legal_moves_for_piece(cell)
				update_board_highlight()
				return

		var previous_cell := selected_cell
		move_piece(previous_cell, cell)
		selected_cell = null
		legal_move_cells.clear()
		update_board_highlight()
		return

	if piece != null:
		selected_cell = cell
		legal_move_cells = get_legal_moves_for_piece(cell)
		update_board_highlight()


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
	
	# В Chess960 рокировка выполняется нажатием на исходную клетку ладьи.
	# Это не конфликтует с обычным ходом короля на c/g.
	if piece.animation.begins_with("Король") and is_chess960:
		var from_row := int(from_cell.name.split("_")[1])
		var from_column := int(from_cell.name.split("_")[2])
		var to_row := int(to_cell.name.split("_")[1])
		var to_column := int(to_cell.name.split("_")[2])
		var is_white := is_white_piece(piece)
		var home_row := 7 if is_white else 0
		var king_start := white_king_start_column if is_white else black_king_start_column
		var kingside_rook := white_kingside_rook_column if is_white else black_kingside_rook_column
		var queenside_rook := white_queenside_rook_column if is_white else black_queenside_rook_column

		if from_row == home_row and to_row == home_row and from_column == king_start:
			if to_column == kingside_rook:
				if can_castle(is_white, true):
					perform_castling(is_white, true)
				else:
					print("Рокировка невозможна.")
				return
			if to_column == queenside_rook:
				if can_castle(is_white, false):
					perform_castling(is_white, false)
				else:
					print("Рокировка невозможна.")
				return

	# В классических шахматах рокировка по-прежнему выполняется ходом короля на c/g.
	elif piece.animation.begins_with("Король"):
		var from_row := int(from_cell.name.split("_")[1])
		var from_column := int(from_cell.name.split("_")[2])
		var to_row := int(to_cell.name.split("_")[1])
		var to_column := int(to_cell.name.split("_")[2])
		var is_white := is_white_piece(piece)
		var home_row := 7 if is_white else 0

		if from_row == home_row and to_row == home_row and from_column == 4:
			if to_column == 6:
				if can_castle(is_white, true):
					perform_castling(is_white, true)
				else:
					print("Рокировка невозможна.")
				return
			elif to_column == 2:
				if can_castle(is_white, false):
					perform_castling(is_white, false)
				else:
					print("Рокировка невозможна.")
				return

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
		var rook_row := int(from_cell.name.split("_")[1])
		var rook_col := int(from_cell.name.split("_")[2])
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
		var captured_row := int(to_cell.name.split("_")[1])
		var captured_col := int(to_cell.name.split("_")[2])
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
			promotion_pending_piece = piece
			promotion_pending_cell = to_cell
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
	
	# Добавляем инкремент игроку, который только что походил.
	add_clock_increment()

	# Передаём ход противнику.
	AudioManager.play("capture" if is_capture else "move")
	white_turn = not white_turn
	update_clock_labels()
	
	if register_position():
		AudioManager.play("game_end")
		status_label.text = "Ничья! Троекратное повторение позиции"
		set_board_enabled(false)
		return
	
	update_game_state()

	print(
		"Фигура перемещена: ",
		from_cell.name,
		" -> ",
		to_cell.name
	)




func can_castle(is_white: bool, kingside: bool) -> bool:
	var row := 7 if is_white else 0
	var king_start := white_king_start_column if is_white else black_king_start_column
	var rook_start := (white_kingside_rook_column if is_white else black_kingside_rook_column) if kingside else (white_queenside_rook_column if is_white else black_queenside_rook_column)
	var king_moved := white_king_moved if is_white else black_king_moved
	var rook_moved := (white_right_rook_moved if is_white else black_right_rook_moved) if kingside else (white_left_rook_moved if is_white else black_left_rook_moved)
	if king_moved or rook_moved:
		return false

	var king_cell := get_cell_at(row, king_start)
	var rook_cell := get_cell_at(row, rook_start)
	var king_piece := get_piece_in_cell(king_cell)
	var rook_piece := get_piece_in_cell(rook_cell)
	if king_piece == null or rook_piece == null:
		return false
	if not king_piece.animation.begins_with("Король") or is_white_piece(king_piece) != is_white:
		return false
	if not rook_piece.animation.begins_with("Башня") or is_white_piece(rook_piece) != is_white:
		return false

	var king_destination := 6 if kingside else 2
	var rook_destination := 5 if kingside else 3

	# Все клетки маршрутов короля и ладьи должны быть свободны,
	# если не заняты самим королём или участвующей в рокировке ладьёй.
	for column in range(8):
		var must_check := false
		if column != king_start and column != rook_start:
			if _column_between(king_start, king_destination, column) or _column_between(rook_start, rook_destination, column):
				must_check = true
		if must_check and get_piece_in_cell(get_cell_at(row, column)) != null:
			return false

	# Король не может начинать, проходить или заканчивать под атакой.
	if is_square_attacked(king_cell, not is_white):
		return false

	# Убираем обе фигуры для корректной проверки маршрута (в том числе
	# когда ладья стоит на конечной клетке короля или наоборот).
	king_cell.remove_child(king_piece)
	rook_cell.remove_child(rook_piece)
	var safe := true
	var step := signi(king_destination - king_start)
	if step != 0:
		var column := king_start + step
		while true:
			var test_cell := get_cell_at(row, column)
			test_cell.add_child(king_piece)
			king_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
			if is_square_attacked(test_cell, not is_white):
				safe = false
			test_cell.remove_child(king_piece)
			if not safe or column == king_destination:
				break
			column += step
	king_cell.add_child(king_piece)
	rook_cell.add_child(rook_piece)
	king_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	rook_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	return safe


func _column_between(start_column: int, end_column: int, column: int) -> bool:
	return column >= mini(start_column, end_column) and column <= maxi(start_column, end_column)


func perform_castling(is_white: bool, kingside: bool) -> void:
	AudioManager.play("castle")
	var row := 7 if is_white else 0
	var king_start := white_king_start_column if is_white else black_king_start_column
	var rook_start := (white_kingside_rook_column if is_white else black_kingside_rook_column) if kingside else (white_queenside_rook_column if is_white else black_queenside_rook_column)
	var king_destination := 6 if kingside else 2
	var rook_destination := 5 if kingside else 3
	var king_from := get_cell_at(row, king_start)
	var rook_from := get_cell_at(row, rook_start)
	var king_to := get_cell_at(row, king_destination)
	var rook_to := get_cell_at(row, rook_destination)
	var king_piece := get_piece_in_cell(king_from)
	var rook_piece := get_piece_in_cell(rook_from)
	if king_piece == null or rook_piece == null:
		return

	# Сначала убираем обе фигуры, затем ставим на конечные клетки.
	king_from.remove_child(king_piece)
	rook_from.remove_child(rook_piece)
	if king_to == rook_to:
		return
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
	update_clock_labels()
	if register_position():
		AudioManager.play("game_end")
		status_label.text = "Ничья! Троекратное повторение позиции"
		set_board_enabled(false)
		return
	update_game_state()
	update_board_highlight()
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
	var cell_index: int = row * BOARD_SIZE + column
	return board.get_child(cell_index) as Button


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
	var side_to_move: bool = white_turn
	var in_check: bool = is_king_in_check(side_to_move)
	var can_move: bool = has_legal_move(side_to_move)

	if not can_move:
		if in_check:
			AudioManager.play("checkmate")
			var winner_is_white := not side_to_move
			if not rook_checkmate_achievement_checked:
				rook_checkmate_achievement_checked = true
				# Выдаём достижение после завершения update_game_state().
				GameData.call_deferred("try_unlock_rook_checkmate", board, winner_is_white)
			status_label.text = "Мат! Победили " + (
				"чёрные" if side_to_move else "белые"
			)
		else:
			AudioManager.play("stalemate")
			status_label.text = "Пат! Ничья"

		set_board_enabled(false)
		return

	if in_check:
		AudioManager.play("check")

	if is_insufficient_material():
		AudioManager.play("game_end")
		status_label.text = "Ничья! Недостаточно фигур для мата"
		set_board_enabled(false)
		return
	
	if halfmove_clock >= 100:
		AudioManager.play("game_end")
		status_label.text = "Ничья! Правило 50 ходов"
		set_board_enabled(false)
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
	game_finished = not enabled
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
	if promotion_pending_piece == null:
		return
	AudioManager.play("promotion")

	var animation_name := piece_name

	# В ресурсах игры ладья называется «Башня».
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
	update_clock_labels()
	
	if register_position():
		AudioManager.play("game_end")
		status_label.text = "Ничья! Троекратное повторение позиции"
		set_board_enabled(false)
		print("Ничья: троекратное повторение позиции.")
		return
	
	update_game_state()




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
		
		# В Chess960 специальный ход — нажатие на исходную клетку ладьи.
		# Клетки c/g остаются обычными ходами короля, если туда можно пойти.
		if piece.animation.begins_with("Король"):
			var row := 7 if moving_side else 0
			var from_col := int(from_cell.name.split("_")[2])
			var to_row := int(to_cell.name.split("_")[1])
			var to_col := int(to_cell.name.split("_")[2])
			var king_start := white_king_start_column if moving_side else black_king_start_column

			if int(from_cell.name.split("_")[1]) == row and from_col == king_start and to_row == row:
				if is_chess960:
					var kingside_rook := white_kingside_rook_column if moving_side else black_kingside_rook_column
					var queenside_rook := white_queenside_rook_column if moving_side else black_queenside_rook_column

					if to_col == kingside_rook and can_castle(moving_side, true):
						legal_moves.append(to_cell)
						continue
					if to_col == queenside_rook and can_castle(moving_side, false):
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


# ------------------------------------------------------------
# Шахматные часы — настройки как в chess_game_LAN_network.
# ------------------------------------------------------------

func setup_chess_clock() -> void:
	clock_enabled = true
	clock_increment = 0.0
	last_clock_tick_second = -1
	white_clock_warning_played = false
	black_clock_warning_played = false
	game_finished = false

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
 
	# Белые — снизу, чёрные — сверху.
	bottom_clock_label.text = format_clock_time(white_time_seconds)
	top_clock_label.text = format_clock_time(black_time_seconds)
 
	# Активным цветом подсвечиваем часы того, чей сейчас ход.
	_set_clock_color(bottom_clock_label, _bottom_clock_settings,
		clock_active_color if white_turn else clock_inactive_color)
	_set_clock_color(top_clock_label, _top_clock_settings,
		clock_inactive_color if white_turn else clock_active_color)
 

func format_clock_time(seconds: float) -> String:
	var total_seconds := maxi(0, ceili(seconds))
	var minutes := total_seconds / 60
	var remaining_seconds := total_seconds % 60
	return "%02d:%02d" % [minutes, remaining_seconds]


func _process(delta: float) -> void:
	if not clock_enabled or game_finished:
		return

	if white_turn:
		white_time_seconds = maxf(0.0, white_time_seconds - delta)
	else:
		black_time_seconds = maxf(0.0, black_time_seconds - delta)

	_update_clock_audio()
	update_clock_labels()

	if white_time_seconds <= 0.0:
		white_time_seconds = 0.0
		status_label.text = "Время белых истекло!\nПобедили чёрные"
		set_board_enabled(false)
		update_clock_labels()
		return

	if black_time_seconds <= 0.0:
		black_time_seconds = 0.0
		status_label.text = "Время чёрных истекло!\nПобедили белые"
		set_board_enabled(false)
		update_clock_labels()
		return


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
	# white_turn ещё указывает на игрока, который только что сделал ход.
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
