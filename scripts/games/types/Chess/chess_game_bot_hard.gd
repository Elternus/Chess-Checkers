extends Control

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (в пикселях).
## Экран 540 px, доска 480 px, поэтому значение не больше 30.
@export var board_border_width: float = 22.0
@export_group("Соперник")
@export var opponent_rect: TextureRect   # спрайт бота 100x100
@export var opponent_label: Label        # название бота, например chess-hard
@export_group("")

var PIECE_SCENE: PackedScene = GameData.get_chess_scene()


const piece_scale: Vector2 = Vector2(1.8, 1.8) 
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")

func _on_restart_button_pressed() -> void:
	# Инвалидируем незавершённые анимации/ходы предыдущей партии.
	board_generation += 1
	
	stats_recorded = false
	
	# Скрываем окно превращения пешки.
	promotion_popup.hide()

	# Сбрасываем ожидающее превращение.
	promotion_pending_piece = null
	promotion_pending_cell = null

	# Сбрасываем выбор фигуры и подсветку.
	selected_cell = null
	legal_move_cells.clear()

	# Случайно выбираем цвет бота; игрок получает противоположный цвет.
	if GameSession.selected_color == "random":
		bot_is_white = randf() < 0.5
	white_turn = true

	# Сбрасываем состояние рокировки.
	white_king_moved = false
	black_king_moved = false

	white_left_rook_moved = false
	white_right_rook_moved = false
	black_left_rook_moved = false
	black_right_rook_moved = false

	# При рестарте сохраняем стартовую расстановку только по выбору игрока.
	is_chess960 = GameSession.selected_variant == "chess 960"
	if is_chess960:
		if GameSession.save_position and not saved_initial_back_rank.is_empty():
			initial_back_rank = saved_initial_back_rank.duplicate()
		else:
			initial_back_rank = generate_chess960_back_rank()
			saved_initial_back_rank = initial_back_rank.duplicate()
	else:
		set_classic_back_rank()
		saved_initial_back_rank = initial_back_rank.duplicate()

	# Сбрасываем взятие на проходе.
	en_passant_target = Vector2i(-1, -1)
	en_passant_pawn_cell = Vector2i(-1, -1)

	# Сбрасываем последний ход.
	last_move_from = Vector2i(-1, -1)
	last_move_to = Vector2i(-1, -1)

	# Сбрасываем счётчик 50 ходов.
	halfmove_clock = 0
	
	bot_move_count = 0

	# Очищаем историю повторений и таблицу поиска.
	position_history.clear()
	transposition_table.clear()
	current_zobrist_hash = 0

	# Создаём новую доску.
	create_board()
	current_zobrist_hash = calculate_zobrist_hash()

	# Обновляем интерфейс.
	set_board_enabled(true)
	update_game_state()

	# Запоминаем начальную позицию.
	register_position()
	update_status()

	# Если бот играет белыми, он начинает первым.
	if bot_is_white:
		call_deferred("make_bot_move")

	print("Партия перезапущена. Цвет бота: ", "белые" if bot_is_white else "чёрные")

const BOARD_SIZE: int = 8
const CELL_SIZE: int = 60

var board_cells: Array[Button] = []

# Увеличивается при каждом рестарте, чтобы прерывать старые async-ходы.
var board_generation: int = 0

var board_notation: BoardNotation = null
var opponent_card: OpponentCard = null
var stats_recorded: bool = false   # итог партии записан в профиль (защита от двойной записи)

# Потом все, что связано с эимим переменными удалить
var current_zobrist_hash: int = 0
var bot_move_count: int = 0

# Настройки шахматного бота.
var bot_is_white: bool = false
var BOT_SEARCH_DEPTH: int = 3 if GameSession.selected_difficulty != "easy" else 1
var QUIESCENCE_MAX_DEPTH: int = 3 if GameSession.selected_difficulty == "hard" else 1
var QUIESCENCE_NODE_LIMIT: int = 100
const RANDOM_MOVE_TOLERANCE: int = 20

# Типы записей таблицы транспозиций.
const TT_EXACT: int = 0
const TT_LOWERBOUND: int = 1
const TT_UPPERBOUND: int = 2

const KNIGHT_OFFSETS: Array[Vector2i] = [
	Vector2i(-2, -1),
	Vector2i(-2, 1),
	Vector2i(-1, -2),
	Vector2i(-1, 2),
	Vector2i(1, -2),
	Vector2i(1, 2),
	Vector2i(2, -1),
	Vector2i(2, 1)
]

const ATTACK_DIRECTIONS: Array[Vector2i] = [
	Vector2i(-1, 0),
	Vector2i(1, 0),
	Vector2i(0, -1),
	Vector2i(0, 1),
	Vector2i(-1, -1),
	Vector2i(-1, 1),
	Vector2i(1, -1),
	Vector2i(1, 1)
]

# Таблица уже рассчитанных позиций.
var transposition_table: Dictionary = {}
const TRANSPOSITION_TABLE_MAX_SIZE: int = 100000
const TRANSPOSITION_TABLE_CLEANUP_SIZE: int = 50000

# Статистика работы таблицы транспозиций.
var tt_hits: int = 0
var tt_cutoffs: int = 0

# Данные для Zobrist Hashing.
var zobrist_piece_keys: Dictionary = {}
var zobrist_turn_key: int = 0
var zobrist_castling_keys: Array[int] = []
var zobrist_en_passant_keys: Array[int] = []
var zobrist_halfmove_keys: Array[int] = []

# Ценность шахматных фигур.
const PIECE_VALUES: Dictionary = {
	"Пешка": 100,
	"Конь": 320,
	"Слон": 330,
	"Башня": 500,
	"Ферзь": 900,
	"Король": 20000
}

const PAWN_PST = [
	[0, 0, 0, 0, 0, 0, 0, 0],
	[50, 50, 50, 50, 50, 50, 50, 50],
	[10, 10, 20, 30, 30, 20, 10, 10],
	[5, 5, 10, 25, 25, 10, 5, 5],
	[0, 0, 0, 20, 20, 0, 0, 0],
	[5, -5, -10, 0, 0, -10, -5, 5],
	[5, 10, 10, -20, -20, 10, 10, 5],
	[0, 0, 0, 0, 0, 0, 0, 0]
]

const KNIGHT_PST = [
	[-50, -40, -30, -30, -30, -30, -40, -50],
	[-40, -20, 0, 0, 0, 0, -20, -40],
	[-30, 0, 10, 15, 15, 10, 0, -30],
	[-30, 5, 15, 20, 20, 15, 5, -30],
	[-30, 0, 15, 20, 20, 15, 0, -30],
	[-30, 5, 10, 15, 15, 10, 5, -30],
	[-40, -20, 0, 5, 5, 0, -20, -40],
	[-50, -40, -30, -30, -30, -30, -40, -50]
]

const BISHOP_PST = [
	[-20, -10, -10, -10, -10, -10, -10, -20],
	[-10, 5, 0, 0, 0, 0, 5, -10],
	[-10, 10, 10, 10, 10, 10, 10, -10],
	[-10, 0, 10, 10, 10, 10, 0, -10],
	[-10, 5, 5, 10, 10, 5, 5, -10],
	[-10, 0, 5, 10, 10, 5, 0, -10],
	[-10, 0, 0, 0, 0, 0, 0, -10],
	[-20, -10, -10, -10, -10, -10, -10, -20]
]

const ROOK_PST = [
	[0, 0, 0, 5, 5, 0, 0, 0],
	[5, 10, 10, 10, 10, 10, 10, 5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[-5, 0, 0, 0, 0, 0, 0, -5],
	[0, 0, 0, 5, 5, 0, 0, 0]
]

const QUEEN_PST = [
	[-20, -10, -10, -5, -5, -10, -10, -20],
	[-10, 0, 5, 0, 0, 0, 0, -10],
	[-10, 5, 5, 5, 5, 5, 0, -10],
	[0, 0, 5, 5, 5, 5, 0, -5],
	[-5, 0, 5, 5, 5, 5, 0, -5],
	[-10, 0, 5, 5, 5, 5, 0, -10],
	[-10, 0, 0, 0, 0, 0, 0, -10],
	[-20, -10, -10, -5, -5, -10, -10, -20]
]

const KING_PST = [
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-30, -40, -40, -50, -50, -40, -40, -30],
	[-20, -30, -30, -40, -40, -30, -30, -20],
	[-10, -20, -20, -20, -20, -20, -20, -10],
	[20, 20, 0, 0, 0, 0, 20, 20],
	[20, 30, 10, 0, 0, 10, 30, 20]
]

# Оценка победы и поражения в поиске.
const MATE_SCORE: int = 100000

const LIGHT_COLOR: Color = Color("#F0D9B5")
const DARK_COLOR: Color = Color("#B58863")



var quiescence_nodes: int = 0

var white_king_cell: Button = null
var black_king_cell: Button = null

var legal_move_cells: Array[Button] = []
var selected_cell: Button = null
var white_turn: bool = true

var white_king_moved: bool = false
var black_king_moved: bool = false

var white_left_rook_moved: bool = false
var white_right_rook_moved: bool = false
var black_left_rook_moved: bool = false
var black_right_rook_moved: bool = false

# Начальная расстановка и координаты фигур для Chess960.
var is_chess960: bool = false
var initial_back_rank: Array[String] = [
	"Башня", "Конь", "Слон", "Ферзь",
	"Король", "Слон", "Конь", "Башня"
]
var saved_initial_back_rank: Array[String] = []
var white_king_start_column: int = 4
var black_king_start_column: int = 4
var white_queenside_rook_column: int = 0
var white_kingside_rook_column: int = 7
var black_queenside_rook_column: int = 0
var black_kingside_rook_column: int = 7
var zobrist_chess960_keys: Array[int] = []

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

var position_history: Dictionary = {}

@export var board: GridContainer
@export var status_label: Label
@export var return_button: Button
@export var restart_button: Button


func _ready() -> void:
	if GameSession.selected_difficulty == "hard":
		QUIESCENCE_NODE_LIMIT = 1000
	elif GameSession.selected_difficulty == "normal":
		QUIESCENCE_NODE_LIMIT = 300
	else: QUIESCENCE_NODE_LIMIT = 100
	
	if GameSession.selected_color == "white":
		bot_is_white = false
	elif GameSession.selected_color == "black":
		bot_is_white = true
	else:
		randomize()
		bot_is_white = randf() < 0.5
	
	white_turn = true
	randomize()
	is_chess960 = GameSession.selected_variant == "chess 960"
	if is_chess960:
		initial_back_rank = generate_chess960_back_rank()
	else:
		set_classic_back_rank()
	saved_initial_back_rank = initial_back_rank.duplicate()

	AudioManager.play("game_start")
	setup_interface()
	setup_opponent_card()
	create_board()
	initialize_zobrist_keys()
	
	current_zobrist_hash = calculate_zobrist_hash()
	
	update_status()
	setup_promotion_dialog()
	
	restart_button.pressed.connect(_on_restart_button_pressed)
	
	# Начинаем историю повторений с чистого листа.
	position_history.clear()

	# Запоминаем начальную позицию партии.
	register_position()
	update_status()

	# Если бот играет белыми, он начинает первым.
	if bot_is_white:
		call_deferred("make_bot_move")
	
	# Временная проверка стабильности Zobrist-хеша.
	var first_hash: int = calculate_zobrist_hash()
	var second_hash: int = calculate_zobrist_hash()
	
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

func apply_board_orientation() -> void:
	# Доска переворачивается порядком отображения клеток в GridContainer.
	# Сам GridContainer и кнопки не вращаем: так не зависит от pivot_offset
	# и фигуры/надписи остаются вертикальными.
	board.rotation = 0.0
	for cell in board_cells:
		cell.rotation = 0.0
	# Подписи вокруг доски: если бот играет белыми, игрок внизу чёрными — доска перевёрнута.
	if board_notation != null:
		board_notation.set_flipped(bot_is_white)


func create_board() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()

	# GridContainer размещает дочерние элементы слева направо и сверху вниз.
	# Когда игрок играет чёрными (бот белыми), добавляем клетки в обратном
	# порядке, чтобы снизу со стороны игрока оказались чёрные фигуры.
	for display_row in range(BOARD_SIZE):
		for display_column in range(BOARD_SIZE):
			var row: int = BOARD_SIZE - 1 - display_row if bot_is_white else display_row
			var column: int = BOARD_SIZE - 1 - display_column if bot_is_white else display_column
			var cell := Button.new()
			cell.set_meta("piece", false)
			cell.name = "Cell_%d_%d" % [row, column]
			
			# Метаданные всегда хранят настоящие шахматные координаты.
			cell.set_meta("row", row)
			cell.set_meta("column", column)
			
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
	
	board_cells.clear()

	for child in board.get_children():
		if child is Button:
			board_cells.append(child as Button)

	# Многие функции используют board_cells[row * 8 + column]. Поэтому
	# массив оставляем в логическом порядке, хотя визуально клетки могут
	# быть добавлены в обратном порядке.
	board_cells.sort_custom(func(a: Button, b: Button) -> bool:
		var a_row: int = int(a.get_meta("row"))
		var b_row: int = int(b.get_meta("row"))
		if a_row == b_row:
			return int(a.get_meta("column")) < int(b.get_meta("column"))
		return a_row < b_row
	)

	white_king_cell = find_king(true)
	black_king_cell = find_king(false)
	apply_board_orientation()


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


func set_classic_back_rank() -> void:
	initial_back_rank = [
		"Башня", "Конь", "Слон", "Ферзь",
		"Король", "Слон", "Конь", "Башня"
	]
	white_king_start_column = 4
	black_king_start_column = 4
	white_queenside_rook_column = 0
	white_kingside_rook_column = 7
	black_queenside_rook_column = 0
	black_kingside_rook_column = 7


func generate_chess960_back_rank() -> Array[String]:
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
	rank[empty_squares[n % 6]] = "Ферзь"
	n /= 6

	empty_squares.clear()
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)
	var knight_combinations: Array[Vector2i] = [
		Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3), Vector2i(0, 4),
		Vector2i(1, 2), Vector2i(1, 3), Vector2i(1, 4),
		Vector2i(2, 3), Vector2i(2, 4), Vector2i(3, 4)
	]
	var pair: Vector2i = knight_combinations[n % 10]
	rank[empty_squares[pair.x]] = "Конь"
	rank[empty_squares[pair.y]] = "Конь"

	empty_squares.clear()
	for column in range(8):
		if rank[column] == "":
			empty_squares.append(column)
	rank[empty_squares[0]] = "Башня"
	rank[empty_squares[1]] = "Король"
	rank[empty_squares[2]] = "Башня"

	var king_col := empty_squares[1]
	white_king_start_column = king_col
	black_king_start_column = king_col
	white_queenside_rook_column = empty_squares[0]
	white_kingside_rook_column = empty_squares[2]
	black_queenside_rook_column = empty_squares[0]
	black_kingside_rook_column = empty_squares[2]
	return rank


func get_castling_rook_column(is_white: bool, kingside: bool) -> int:
	if is_white:
		return white_kingside_rook_column if kingside else white_queenside_rook_column
	return black_kingside_rook_column if kingside else black_queenside_rook_column


func get_king_start_column(is_white: bool) -> int:
	return white_king_start_column if is_white else black_king_start_column


func is_chess960_castling_move(from_cell: Button, to_cell: Button, is_white: bool) -> bool:
	if not is_chess960:
		return false
	var row := 7 if is_white else 0
	if int(from_cell.get_meta("row")) != row or int(to_cell.get_meta("row")) != row:
		return false
	if int(from_cell.get_meta("column")) != get_king_start_column(is_white):
		return false
	var target_col := int(to_cell.get_meta("column"))
	var target_piece := get_piece_in_cell(to_cell)
	if target_piece == null:
		return false
	if target_piece.get_meta("piece_type", "") != "Башня" or is_white_piece(target_piece) != is_white:
		return false
	return target_col == get_castling_rook_column(is_white, true) or target_col == get_castling_rook_column(is_white, false)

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

func add_piece(cell: Button, animation_name: String) -> void:
	var piece := PIECE_SCENE.instantiate() as AnimatedSprite2D
	piece.animation = animation_name
	piece.set_meta("piece_type", animation_name.get_slice("_", 0))
	piece.set_meta("is_white", animation_name.ends_with("_Б"))
	piece.frame = 0
	piece.stop()

	piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)
	piece.scale = piece_scale
	piece.z_index = 1

	cell.add_child(piece)
	set_cell_piece(cell, piece)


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
	
	# Нельзя выбирать фигуру соперника.
	if selected_cell == null and piece != null:
		if is_white_piece(piece) != white_turn:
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

		# В Chess960 нажатие на исходную клетку ладьи означает рокировку.
		if selected_piece != null and selected_piece.get_meta("piece_type", "") == "Король":
			var side_white := is_white_piece(selected_piece)
			if is_chess960_castling_move(selected_cell, cell, side_white):
				move_piece(selected_cell, cell)
				selected_cell = null
				legal_move_cells.clear()
				update_board_highlight()
				return

		# Если нажали на фигуру своего цвета, выбираем её вместо предыдущей.
		if piece != null and selected_piece != null:
			if is_white_piece(piece) == is_white_piece(selected_piece):
				selected_cell = cell
				legal_move_cells = get_legal_moves_for_piece(cell)
				update_board_highlight()
				return

		# Пробуем переместить фигуру или взять противника.
		var previous_cell := selected_cell
		move_piece(previous_cell, cell)

		# Снимаем выделение только после обработки хода.
		selected_cell = null
		legal_move_cells.clear()
		update_board_highlight()
		return

	# Если фигура ещё не выбрана, выбираем её.
	if piece != null:
		selected_cell = cell
		legal_move_cells = get_legal_moves_for_piece(cell)
		update_board_highlight()



func get_piece_in_cell(cell: Button) -> AnimatedSprite2D:
	if cell == null:
		return null
	var stored_piece = cell.get_meta("piece", false)
	if stored_piece is AnimatedSprite2D:
		return stored_piece
	return null


func is_white_piece(piece: AnimatedSprite2D) -> bool:
	return piece.get_meta("is_white", false)



func move_piece(from_cell: Button, to_cell: Button) -> void:
	var move_generation := board_generation
	if not is_instance_valid(from_cell) or not is_instance_valid(to_cell):
		return
	var piece := get_piece_in_cell(from_cell)

	if piece == null:
		return
	
	var piece_type: String = piece.get_meta("piece_type", "")
	var piece_is_white: bool = piece.get_meta("is_white", false)

	# Ходить можно только своей фигурой.
	if piece_is_white != white_turn:
		return
	
	# Рокировка Chess960 вызывается нажатием на исходную клетку ладьи.
	# В классических шахматах сохраняется ход короля на c/g.
	if piece_type == "Король":
		var from_row := int(from_cell.get_meta("row"))
		var from_column := int(from_cell.get_meta("column"))
		var to_row := int(to_cell.get_meta("row"))
		var to_column := int(to_cell.get_meta("column"))
		var home_row := 7 if piece_is_white else 0
		var is_castle := false
		var is_kingside := false

		if is_chess960:
			if is_chess960_castling_move(from_cell, to_cell, piece_is_white):
				is_castle = true
				is_kingside = to_column == get_castling_rook_column(piece_is_white, true)
		elif from_row == home_row and to_row == home_row and from_column == 4:
			if to_column == 6 or to_column == 2:
				is_castle = true
				is_kingside = to_column == 6

		if is_castle:
			if can_castle(piece_is_white, is_kingside):
				await perform_castling_with_animation(piece_is_white, is_kingside)
			else:
				print("Рокировка невозможна.")
			return

		# Проверяем, является ли ход взятием на проходе.
	var is_en_passant_capture := false
	var en_passant_captured_piece: AnimatedSprite2D = null

	if piece_type == "Пешка":
		var from_row := int(from_cell.name.split("_")[1])
		var from_column := int(from_cell.name.split("_")[2])
		var to_row := int(to_cell.name.split("_")[1])
		var to_column := int(to_cell.name.split("_")[2])

		var direction: int = -1 if piece_is_white else 1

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
				and captured_piece.get_meta("piece_type", "") == "Пешка" \
				and captured_piece.get_meta("is_white", false) != piece_is_white:
					is_en_passant_capture = true
					en_passant_captured_piece = captured_piece
	
	# Проверяем правила движения фигуры.
	if not is_en_passant_capture and not is_valid_move(from_cell, to_cell, piece):
		AudioManager.play("error")
		return

	var target_piece := get_piece_in_cell(to_cell)

	# Короля нельзя срубить: партия должна завершаться матом.
	if target_piece != null:
		if target_piece.get_meta("piece_type", "") == "Король":
			AudioManager.play("error")
			return

	# Временно убираем взятую фигуру.
	if target_piece != null:
		to_cell.remove_child(target_piece)
		set_cell_piece(to_cell, null)

	# При взятии на проходе пешка находится на другой клетке.
	if is_en_passant_capture:
		var captured_cell: Button = get_cell_at(
			en_passant_pawn_cell.x,
			en_passant_pawn_cell.y
		)
		captured_cell.remove_child(en_passant_captured_piece)
		set_cell_piece(captured_cell, null)

	# Временно перемещаем свою фигуру.
	from_cell.remove_child(piece)
	set_cell_piece(from_cell, null)
	
	to_cell.add_child(piece)
	set_cell_piece(to_cell, piece)

	# Пока проверяем легальность хода, визуально оставляем фигуру
	# в исходной точке. После проверки запустим плавное перемещение.
	piece.position = (
		from_cell.global_position - to_cell.global_position
		+ from_cell.size / 2.0
	)
	
	# Обновляем сохранённую клетку, если ходит король.
	var moving_king: bool = piece_type == "Король"

	if moving_king:
		if piece_is_white:
			white_king_cell = to_cell
		else:
			black_king_cell = to_cell

	# Проверяем, не оставили ли мы своего короля под шахом.
	if is_king_in_check(white_turn):
		# Отменяем перемещение.
		to_cell.remove_child(piece)
		set_cell_piece(to_cell, null)
		
		from_cell.add_child(piece)
		set_cell_piece(from_cell, piece)
		
		piece.position = Vector2(
			CELL_SIZE / 2.0,
			CELL_SIZE / 2.0
		)
		
			# Возвращаем сохранённую клетку короля.
		if moving_king:
			if piece_is_white:
				white_king_cell = from_cell
			else:
				black_king_cell = from_cell

		# Восстанавливаем побитую фигуру.
		if target_piece != null:
			to_cell.add_child(target_piece)
			set_cell_piece(to_cell, target_piece)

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
			set_cell_piece(captured_cell, en_passant_captured_piece)
			
			en_passant_captured_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

		print("Ход запрещён: король остаётся под шахом.")
		return

	# Сначала проигрываем анимацию хода игрока и только затем
	# продолжаем обработку хода и запускаем поиск бота.
	await animate_piece_move(piece, from_cell, to_cell)
	# Пока шла анимация, игрок мог нажать «Рестарт» и пересоздать доску.
	# В таком случае старые from_cell/to_cell уже нельзя читать.
	if move_generation != board_generation:
		return
	if not is_instance_valid(from_cell) or not is_instance_valid(to_cell) or not is_instance_valid(piece):
		return
	
	# Обновляем счётчик полуходов для правила 50 ходов.
	var is_pawn_move: bool = piece_type == "Пешка"
	var is_capture: bool = (
		target_piece != null or is_en_passant_capture
	)

	if is_pawn_move or is_capture:
		halfmove_clock = 0
	else:
		halfmove_clock += 1
	
	# Запоминаем перемещение короля.
	if piece_type == "Король":
		if piece_is_white:
			white_king_moved = true
		else:
			black_king_moved = true

	# Запоминаем перемещение ладьи с начальной клетки.
	if piece_type == "Башня":
		var moved_row := int(from_cell.get_meta("row"))
		var moved_col := int(from_cell.get_meta("column"))
		if piece_is_white and moved_row == 7:
			if moved_col == white_queenside_rook_column:
				white_left_rook_moved = true
			elif moved_col == white_kingside_rook_column:
				white_right_rook_moved = true
		elif not piece_is_white and moved_row == 0:
			if moved_col == black_queenside_rook_column:
				black_left_rook_moved = true
			elif moved_col == black_kingside_rook_column:
				black_right_rook_moved = true

	# Если ход безопасен, окончательно удаляем побитую фигуру.
# Если взяли ладью на начальной клетке,
# соответствующая рокировка становится невозможной.
	if target_piece != null and target_piece.get_meta("piece_type", "") == "Башня":
		var captured_row := int(to_cell.get_meta("row"))
		var captured_col := int(to_cell.get_meta("column"))
		if is_white_piece(target_piece) and captured_row == 7:
			if captured_col == white_queenside_rook_column:
				white_left_rook_moved = true
			elif captured_col == white_kingside_rook_column:
				white_right_rook_moved = true
		elif not is_white_piece(target_piece) and captured_row == 0:
			if captured_col == black_queenside_rook_column:
				black_left_rook_moved = true
			elif captured_col == black_kingside_rook_column:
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
	if piece_type == "Пешка":
		var from_row := int(from_cell.name.split("_")[1])
		var to_row := int(to_cell.name.split("_")[1])

		if abs(to_row - from_row) == 2:
			var column := int(to_cell.name.split("_")[2])
			en_passant_target = Vector2i(
				(from_row + to_row) >> 1,
				column
			)
			en_passant_pawn_cell = Vector2i(to_row, column)
	
	
	# Если пешка дошла до последней горизонтали,
	# ждём выбора фигуры.
	if piece_type == "Пешка":
		var destination_row := int(to_cell.name.split("_")[1])

		if destination_row == 0 or destination_row == 7:
			await animate_piece_move(piece, from_cell, to_cell)
			if move_generation != board_generation:
				return
			if not is_instance_valid(from_cell) or not is_instance_valid(to_cell) or not is_instance_valid(piece):
				return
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
	
	# Передаём ход противнику.
	AudioManager.play("capture" if is_capture else "move")
	white_turn = not white_turn
	
	if register_position():
		finish_game("Ничья! Троекратное повторение позиции")
		return
	
	update_game_state()
	
	if white_turn == bot_is_white:
		make_bot_move()

	print(
		"Фигура перемещена: ",
		from_cell.name,
		" -> ",
		to_cell.name
	)




func perform_castling_with_animation(is_white: bool, kingside: bool) -> void:
	AudioManager.play("castle")
	var castling_generation := board_generation
	var row := 7 if is_white else 0
	var king_from := get_cell_at(row, get_king_start_column(is_white))
	var rook_from := get_cell_at(row, get_castling_rook_column(is_white, kingside))
	var king_to := get_cell_at(row, 6 if kingside else 2)
	var rook_to := get_cell_at(row, 5 if kingside else 3)
	var king_piece := get_piece_in_cell(king_from)
	var rook_piece := get_piece_in_cell(rook_from)
	if king_piece == null or rook_piece == null:
		return

	# Сначала снимаем обе фигуры, чтобы корректно обработать пересечение и рокировку на месте.
	king_from.remove_child(king_piece)
	set_cell_piece(king_from, null)
	rook_from.remove_child(rook_piece)
	set_cell_piece(rook_from, null)

	king_to.add_child(king_piece)
	set_cell_piece(king_to, king_piece)
	rook_to.add_child(rook_piece)
	set_cell_piece(rook_to, rook_piece)

	king_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	rook_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	if is_white:
		white_king_cell = king_to
	else:
		black_king_cell = king_to

	if king_from != king_to:
		await animate_piece_move(king_piece, king_from, king_to)
		if castling_generation != board_generation:
			return
		if not is_instance_valid(king_piece) or not is_instance_valid(rook_piece):
			return
	if rook_from != rook_to:
		await animate_piece_move(rook_piece, rook_from, rook_to)
		if castling_generation != board_generation:
			return
		if not is_instance_valid(king_piece) or not is_instance_valid(rook_piece):
			return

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
	last_move_from = Vector2i(row, get_king_start_column(is_white))
	last_move_to = Vector2i(row, 6 if kingside else 2)
	white_turn = not white_turn

	if register_position():
		finish_game("Ничья! Троекратное повторение позиции")
		return

	update_game_state()
	update_board_highlight()
	if white_turn == bot_is_white:
		call_deferred("make_bot_move")


func can_castle(is_white: bool, kingside: bool) -> bool:
	var row := 7 if is_white else 0
	var king_start := get_king_start_column(is_white)
	var rook_start := get_castling_rook_column(is_white, kingside)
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
	if king_piece.get_meta("piece_type", "") != "Король" or is_white_piece(king_piece) != is_white:
		return false
	if rook_piece.get_meta("piece_type", "") != "Башня" or is_white_piece(rook_piece) != is_white:
		return false

	var king_destination := 6 if kingside else 2
	var rook_destination := 5 if kingside else 3

	# Клетки обоих маршрутов должны быть свободны, кроме исходных клеток короля и ладьи.
	for column in range(8):
		var on_king_path := column >= mini(king_start, king_destination) and column <= maxi(king_start, king_destination)
		var on_rook_path := column >= mini(rook_start, rook_destination) and column <= maxi(rook_start, rook_destination)
		if on_king_path or on_rook_path:
			if column != king_start and column != rook_start:
				if get_piece_in_cell(get_cell_at(row, column)) != null:
					return false

	if is_square_attacked(king_cell, not is_white):
		return false

	# Проверяем клетки, по которым проходит король, временно убрав ладью.
	king_cell.remove_child(king_piece)
	set_cell_piece(king_cell, null)
	rook_cell.remove_child(rook_piece)
	set_cell_piece(rook_cell, null)
	var safe := true
	var step := signi(king_destination - king_start)
	if step != 0:
		var column := king_start + step
		while true:
			var test_cell := get_cell_at(row, column)
			test_cell.add_child(king_piece)
			set_cell_piece(test_cell, king_piece)
			king_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
			if is_square_attacked(test_cell, not is_white):
				safe = false
			test_cell.remove_child(king_piece)
			set_cell_piece(test_cell, null)
			if not safe or column == king_destination:
				break
			column += step
	king_cell.add_child(king_piece)
	set_cell_piece(king_cell, king_piece)
	rook_cell.add_child(rook_piece)
	set_cell_piece(rook_cell, rook_piece)
	king_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	rook_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	return safe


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
	from_row: int,
	from_column: int,
	to_row: int,
	to_column: int,
	target_piece: AnimatedSprite2D,
	piece_is_white: bool
) -> bool:
	var direction: int = -1 if piece_is_white else 1
	var start_row: int = 6 if piece_is_white else 1

	var row_difference: int = to_row - from_row
	var column_difference: int = abs(to_column - from_column)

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

		return target_piece.get_meta("is_white", false) != piece_is_white

	return false
	

func _is_valid_move_impl(
	from_cell: Button,
	to_cell: Button,
	piece: AnimatedSprite2D,
	target_piece: AnimatedSprite2D = null,
	target_piece_known: bool = false
) -> bool:
	if from_cell == to_cell:
		return false

	var from_row: int = from_cell.get_meta("row", 0)
	var from_column: int = from_cell.get_meta("column", 0)

	var to_row: int = to_cell.get_meta("row", 0)
	var to_column: int = to_cell.get_meta("column", 0)

	var row_difference: int = to_row - from_row
	var column_difference: int = to_column - from_column
	
	if not target_piece_known:
		target_piece = get_piece_in_cell(to_cell)
	
	var abs_row_difference: int = absi(row_difference)
	var abs_column_difference: int = absi(column_difference)

	# Нельзя брать собственную фигуру.
	var piece_is_white: bool = piece.get_meta("is_white", false)

	if target_piece != null:
		if target_piece.get_meta("is_white", false) == piece_is_white:
			return false

	var piece_type: String = piece.get_meta("piece_type", "")

	# Пешка.
	if piece_type == "Пешка":
		return is_valid_pawn_move(
			from_row,
			from_column,
			to_row,
			to_column,
			target_piece,
			piece_is_white
		)

	# Конь: две клетки в одном направлении и одна в другом.
	if piece_type == "Конь":
		return (
			abs_row_difference == 2
			and abs_column_difference == 1
		) or (
			abs_row_difference == 1
			and abs_column_difference == 2
		)

	# Ладья: одна строка или один столбец.
	if piece_type == "Башня":
		if row_difference != 0 and column_difference != 0:
			return false

		return is_path_clear(
			from_row,
			from_column,
			to_row,
			to_column
		)

	# Слон: движение по диагонали.
	if piece_type == "Слон":
		if abs_row_difference != abs_column_difference:
			return false

		return is_path_clear(
			from_row,
			from_column,
			to_row,
			to_column
		)

	# Ферзь: движение как у ладьи или слона.
	if piece_type == "Ферзь":
		var is_straight: bool = (
			row_difference == 0
			or column_difference == 0
		)
		var is_diagonal: bool = (
			abs_row_difference == abs_column_difference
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
	if piece_type == "Король":
		return (
			abs_row_difference <= 1
			and abs_column_difference <= 1
		)

	return false

func is_valid_move(
	from_cell: Button,
	to_cell: Button,
	piece: AnimatedSprite2D,
	target_piece: AnimatedSprite2D = null,
	target_piece_known: bool = false
) -> bool:
	return _is_valid_move_impl(
		from_cell,
		to_cell,
		piece,
		target_piece,
		target_piece_known
	)


func _is_path_clear_impl(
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
		var cell_index: int = (
			current_row * BOARD_SIZE + current_column
		)

		var stored_piece = board_cells[cell_index].get_meta("piece", false)

		if stored_piece is AnimatedSprite2D:
			return false

		current_row += row_step
		current_column += column_step

	return true

func is_path_clear(
	from_row: int,
	from_column: int,
	to_row: int,
	to_column: int
) -> bool:
	return _is_path_clear_impl(
		from_row,
		from_column,
		to_row,
		to_column
	)
	
func get_cell_row(cell: Button) -> int:
	return cell.get_meta("row")


func get_cell_column(cell: Button) -> int:
	return cell.get_meta("column")
	
func get_cell_at(row: int, column: int) -> Button:
	if (
		row < 0 or row >= BOARD_SIZE
		or column < 0 or column >= BOARD_SIZE
	):
		return null

	var cell_index: int = row * BOARD_SIZE + column

	if cell_index < 0 or cell_index >= board_cells.size():
		return null

	return board_cells[cell_index]



func find_king(is_white: bool) -> Button:

	# Используем сохранённую клетку, если она ещё действительна
	# и принадлежит текущей доске.
	var king_cell: Button = white_king_cell if is_white else black_king_cell

	if (
		is_instance_valid(king_cell)
		and king_cell.is_inside_tree()
	):
		return king_cell

	# Если старая клетка уничтожена или удалена,
	# ищем короля на новой доске.
	for cell in board_cells:

		if not is_instance_valid(cell):
			continue

		var piece := get_piece_in_cell(cell)

		if piece == null or not is_instance_valid(piece):
			continue

		if (
			piece.get_meta("piece_type", "") == "Король"
			and is_white_piece(piece) == is_white
		):
			return cell

	return null


func is_king_in_check(is_white: bool) -> bool:
	var king_cell := find_king(is_white)

	if king_cell == null:
		return false
	var result := is_square_attacked(
		king_cell,
		not is_white
	)

	return result


func is_square_attacked(
	target_cell: Button,
	by_white: bool
) -> bool:

	var target_row: int = get_cell_row(target_cell)
	var target_col: int = get_cell_column(target_cell)

	# 1. Проверяем пешек.
	var pawn_row := target_row + (1 if by_white else -1)

	for col_offset in range (-1, 2, 2):
		var pawn_col: int = target_col + col_offset

		if pawn_row < 0 or pawn_row >= BOARD_SIZE:
			continue

		if pawn_col < 0 or pawn_col >= BOARD_SIZE:
			continue

		var cell_index: int = pawn_row * BOARD_SIZE + pawn_col
		var stored_piece = board_cells[cell_index].get_meta("piece", false)

		if not stored_piece is AnimatedSprite2D:
			continue

		var piece: AnimatedSprite2D = stored_piece

		if piece != null:
			var piece_type: String = piece.get_meta("piece_type", "")
			var piece_is_white: bool = piece.get_meta("is_white", false)

			if piece_is_white == by_white and piece_type == "Пешка":
				return true

	for offset in KNIGHT_OFFSETS:
		var row: int = target_row + offset.x
		var col: int = target_col + offset.y

		if row < 0 or row >= BOARD_SIZE or col < 0 or col >= BOARD_SIZE:
			continue

		var cell_index: int = row * BOARD_SIZE + col
		var stored_piece = board_cells[cell_index].get_meta("piece", false)

		if not stored_piece is AnimatedSprite2D:
			continue

		var piece: AnimatedSprite2D = stored_piece

		if piece != null:
			var piece_type: String = piece.get_meta("piece_type", "")
			var piece_is_white: bool = piece.get_meta("is_white", false)

			if piece_is_white == by_white and piece_type == "Конь":
				return true

	# 3. Проверяем короля.
	for row_offset in range (-1, 2):
		for col_offset in range(-1, 2):

			if row_offset == 0 and col_offset == 0:
				continue

			var row: int = target_row + row_offset
			var col: int = target_col + col_offset

			if row < 0 or row >= BOARD_SIZE or col < 0 or col >= BOARD_SIZE:
				continue

			var cell_index: int = row * BOARD_SIZE + col
			var stored_piece = board_cells[cell_index].get_meta("piece", false)

			if not stored_piece is AnimatedSprite2D:
				continue

			var piece: AnimatedSprite2D = stored_piece

			if piece != null:
				var piece_type: String = piece.get_meta("piece_type", "")
				var piece_is_white: bool = piece.get_meta("is_white", false)

				if piece_is_white == by_white and piece_type == "Король":
					return true

	for direction in ATTACK_DIRECTIONS:

		var row: int = target_row + direction.x
		var col: int = target_col + direction.y
		
		var is_straight: bool = (
			direction.x == 0
			or direction.y == 0
		)

		while (
			row >= 0 and row < BOARD_SIZE
			and col >= 0 and col < BOARD_SIZE
		):

			var cell_index: int = row * BOARD_SIZE + col
			var stored_piece = board_cells[cell_index].get_meta("piece", false)

			if stored_piece is AnimatedSprite2D:
				var piece: AnimatedSprite2D = stored_piece

				var piece_type: String = piece.get_meta("piece_type", "")
				var piece_is_white: bool = piece.get_meta("is_white", false)

				if piece_is_white == by_white:
					if is_straight:
						if piece_type == "Башня" or piece_type == "Ферзь":
							return true
					else:
						if piece_type == "Слон" or piece_type == "Ферзь":
							return true

				break

			row += direction.x
			col += direction.y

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
				if target_piece.get_meta("piece_type", "") == "Король":
					continue

			# Временно моделируем ход.
			if target_piece != null:
				to_cell.remove_child(target_piece)

			from_cell.remove_child(piece)
			set_cell_piece(from_cell, null)
			
			to_cell.add_child(piece)
			set_cell_piece(to_cell, piece)
			
			# Обновляем сохранённую клетку короля при временном ходе.
			var moving_king: bool = (
				piece.get_meta("piece_type", "") == "Король"
			)

			if moving_king:
				if is_white:
					white_king_cell = to_cell
				else:
					black_king_cell = to_cell

			var safe: bool = not is_king_in_check(is_white)

			# Восстанавливаем исходную позицию.
			to_cell.remove_child(piece)
			set_cell_piece(to_cell, null)
			
			from_cell.add_child(piece)
			set_cell_piece(from_cell, piece)
			
			# Возвращаем сохранённую клетку короля.
			if moving_king:
				if is_white:
					white_king_cell = from_cell
				else:
					black_king_cell = from_cell

			if target_piece != null:
				to_cell.add_child(target_piece)
				set_cell_piece(to_cell, target_piece)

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
			finish_game(
				"Мат! Победили " + ("чёрные" if side_to_move else "белые"),
				"black" if side_to_move else "white"
			)
		else:
			finish_game("Пат! Ничья")
		return
 
	if is_insufficient_material():
		finish_game("Ничья! Недостаточно фигур для мата")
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

	if is_insufficient_material():
		status_label.text = "Ничья! Недостаточно фигур для мата"
		set_board_enabled(false)
		return
	
	if halfmove_clock >= 100:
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
	promotion_pending_piece.set_meta("piece_type", animation_name)
	promotion_pending_piece.set_meta(
		"is_white",
		color_suffix == "_Б"
	)
	promotion_pending_piece.frame = 0
	promotion_pending_piece.stop()

	print("Пешка превращена в: ", promotion_pending_piece.animation)

	promotion_pending_piece = null
	promotion_pending_cell = null
	promotion_popup.hide()

	white_turn = not white_turn
	
	if register_position():
		finish_game("Ничья! Троекратное повторение позиции")
		print("Ничья: троекратное повторение позиции.")
		return
	
	update_game_state()
	
	if white_turn == bot_is_white:
		make_bot_move()


func get_legal_moves_for_piece(
	from_cell: Button,
	tactical_only: bool = false
) -> Array[Button]:

	var legal_moves: Array[Button] = []

	var piece := get_piece_in_cell(from_cell)
	if piece == null:
		return legal_moves

	var piece_type: String = piece.get_meta("piece_type", "")
	var moving_side := is_white_piece(piece)

	# Получаем координаты исходной клетки.
	var from_row: int = from_cell.get_meta("row", 0)
	var from_col: int = from_cell.get_meta("column", 0)

	# Формируем список возможных клеток назначения.
	var candidate_cells: Array[Button] = []

	if piece_type == "Пешка":
		var direction: int = -1 if moving_side else 1

		# Движение на одну клетку вперёд.
		var forward_cell := get_cell_at(
			from_row + direction,
			from_col
		)

		if forward_cell != null:
			candidate_cells.append(forward_cell)

		# Двойной ход из начальной позиции.
		var starting_row: int = 6 if moving_side else 1

		if from_row == starting_row:
			var double_forward_cell := get_cell_at(
				from_row + direction * 2,
				from_col
			)

			if double_forward_cell != null:
				candidate_cells.append(double_forward_cell)

		# Взятия по диагонали и en passant.
		for col_offset in [-1, 1]:
			var diagonal_cell := get_cell_at(
				from_row + direction,
				from_col + col_offset
			)

			if diagonal_cell != null:
				candidate_cells.append(diagonal_cell)

	elif piece_type == "Конь":
		for offset in KNIGHT_OFFSETS:
			var target_row: int = from_row + offset.x
			var target_col: int = from_col + offset.y
			var target_cell := get_cell_at(target_row, target_col)

			if target_cell != null:
				candidate_cells.append(target_cell)

	elif (
		piece_type == "Башня"
		or piece_type == "Слон"
		or piece_type == "Ферзь"
	):
		for direction in ATTACK_DIRECTIONS:
			var is_straight: bool = (
				direction.x == 0 or direction.y == 0
			)

			if piece_type == "Башня" and not is_straight:
				continue

			if piece_type == "Слон" and is_straight:
				continue

			var target_row: int = from_row + direction.x
			var target_col: int = from_col + direction.y

			while (
				target_row >= 0 and target_row < BOARD_SIZE
				and target_col >= 0 and target_col < BOARD_SIZE
			):
				var cell_index: int = (
					target_row * BOARD_SIZE + target_col
				)
				var target_cell: Button = board_cells[cell_index]

				candidate_cells.append(target_cell)

				if target_cell.get_meta("piece", false) is AnimatedSprite2D:
					break

				target_row += direction.x
				target_col += direction.y

	elif piece_type == "Король":
		for row_offset in range(-1, 2):
			for col_offset in range(-1, 2):
				if row_offset == 0 and col_offset == 0:
					continue

				var target_cell := get_cell_at(
					from_row + row_offset,
					from_col + col_offset
				)

				if target_cell != null:
					candidate_cells.append(target_cell)

		# Специальные клетки для рокировки.
		if not tactical_only:
			var castle_row: int = 7 if moving_side else 0
			if is_chess960:
				var king_rook_cell := get_cell_at(castle_row, get_castling_rook_column(moving_side, true))
				var queen_rook_cell := get_cell_at(castle_row, get_castling_rook_column(moving_side, false))
				if king_rook_cell != null and not candidate_cells.has(king_rook_cell):
					candidate_cells.append(king_rook_cell)
				if queen_rook_cell != null and not candidate_cells.has(queen_rook_cell):
					candidate_cells.append(queen_rook_cell)
			else:
				var kingside_cell := get_cell_at(castle_row, 6)
				var queenside_cell := get_cell_at(castle_row, 2)
				if kingside_cell != null:
					candidate_cells.append(kingside_cell)
				if queenside_cell != null:
					candidate_cells.append(queenside_cell)

	else:
		candidate_cells = board_cells

	# Проверяем возможные клетки назначения.
	for to_cell in candidate_cells:

		if to_cell == from_cell:
			continue

		var to_row: int = to_cell.get_meta("row", 0)
		var to_col: int = to_cell.get_meta("column", 0)

		# Специальная проверка рокировки.
		if piece_type == "Король" and not tactical_only:
			var castle_row: int = 7 if moving_side else 0
			if from_row == castle_row and to_row == castle_row and from_col == get_king_start_column(moving_side):
				var castle_candidate := false
				var kingside := false
				if is_chess960:
					var possible_rook := get_piece_in_cell(to_cell)
					var is_own_rook: bool = (
						possible_rook != null
						and possible_rook.get_meta("piece_type", "") == "Башня"
						and is_white_piece(possible_rook) == moving_side
					)
					if is_own_rook and to_col == get_castling_rook_column(moving_side, true):
						castle_candidate = true
						kingside = true
					elif is_own_rook and to_col == get_castling_rook_column(moving_side, false):
						castle_candidate = true
						kingside = false
				else:
					if to_col == 6 or to_col == 2:
						castle_candidate = true
						kingside = to_col == 6

				if castle_candidate:
					if can_castle(moving_side, kingside):
						legal_moves.append(to_cell)
					continue

		var is_en_passant_move := false

		# Проверка взятия на проходе.
		if piece_type == "Пешка":
			var direction: int = -1 if moving_side else 1

			if (
				Vector2i(to_row, to_col) == en_passant_target
				and to_cell.get_meta("piece", false) == false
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
					and captured_piece.get_meta("piece_type", "") == "Пешка"
					and is_white_piece(captured_piece) != moving_side
				):
					is_en_passant_move = true

		# Получаем фигуру на целевой клетке.
		var stored_target = to_cell.get_meta("piece", false)

		var target_piece: AnimatedSprite2D = (
			stored_target
			if stored_target is AnimatedSprite2D
			else null
		)

		# Проверка превращения пешки.
		var is_promotion_move := (
			piece_type == "Пешка"
			and (
				(moving_side and to_row == 0)
				or (not moving_side and to_row == 7)
			)
		)

		if tactical_only:

			# Пропускаем тихие ходы,
			# кроме превращений и взятий на проходе.
			if (
				target_piece == null
				and not is_en_passant_move
				and not is_promotion_move
			):
				continue

			# Не рассматриваем взятия собственных фигур.
			if (
				target_piece != null
				and is_white_piece(target_piece) == moving_side
			):
				continue

		if not is_en_passant_move:
			if not is_valid_move(
				from_cell,
				to_cell,
				piece,
				target_piece,
				true
			):
				continue

		# Нельзя брать короля напрямую.
		if target_piece != null:
			var target_type: String = target_piece.get_meta(
				"piece_type",
				""
			)

			if target_type == "Король":
				continue

		# Определяем взятие на проходе.
		var en_passant_captured_cell: Button = null
		var en_passant_captured_piece: AnimatedSprite2D = null

		if (
			piece_type == "Пешка"
			and Vector2i(to_row, to_col) == en_passant_target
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
			set_cell_piece(to_cell, null)

		# Временно убираем пешку при en passant.
		if en_passant_captured_piece != null:
			en_passant_captured_cell.remove_child(
				en_passant_captured_piece
			)
			set_cell_piece(en_passant_captured_cell, null)

		# Временно моделируем ход.
		from_cell.remove_child(piece)
		set_cell_piece(from_cell, null)

		to_cell.add_child(piece)
		set_cell_piece(to_cell, piece)

		# Обновляем сохранённую клетку короля.
		var moving_king: bool = piece_type == "Король"

		if moving_king:
			if moving_side:
				white_king_cell = to_cell
			else:
				black_king_cell = to_cell

		var safe := not is_king_in_check(moving_side)

		# Восстанавливаем исходную позицию.
		to_cell.remove_child(piece)
		set_cell_piece(to_cell, null)

		from_cell.add_child(piece)
		set_cell_piece(from_cell, piece)

		# Восстанавливаем клетку короля.
		if moving_king:
			if moving_side:
				white_king_cell = from_cell
			else:
				black_king_cell = from_cell

		# Возвращаем обычную взятую фигуру.
		if target_piece != null:
			to_cell.add_child(target_piece)
			set_cell_piece(to_cell, target_piece)

		# Возвращаем пешку после en passant.
		if en_passant_captured_piece != null:
			en_passant_captured_cell.add_child(
				en_passant_captured_piece
			)

			set_cell_piece(
				en_passant_captured_cell,
				en_passant_captured_piece
			)

		# Восстанавливаем позиции фигур.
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

func get_all_tactical_moves(is_white: bool) -> Array[Dictionary]:

	var moves: Array[Dictionary] = []

	for from_cell in board_cells:

		var piece := get_piece_in_cell(from_cell)

		if piece == null:
			continue

		if is_white_piece(piece) != is_white:
			continue

		var legal_moves := get_legal_moves_for_piece(
			from_cell,
			true
		)
		
		var piece_type: String = piece.get_meta("piece_type", "")
		
		for to_cell in legal_moves:

			var move := {
				"from": from_cell,
				"to": to_cell
			}

			
			var to_row: int = to_cell.get_meta("row", 0)

			# Добавляем все варианты превращения.
			if piece_type == "Пешка" and (
				(is_white and to_row == 0)
				or (not is_white and to_row == 7)
			):

				for promotion in ["Ферзь", "Башня", "Слон", "Конь"]:

					var promotion_move := move.duplicate()
					promotion_move["promotion"] = promotion

					moves.append(promotion_move)

			else:
				moves.append(move)

	return moves


func get_all_legal_moves(is_white: bool) -> Array[Dictionary]:
	var moves: Array[Dictionary] = []

	for from_cell in board_cells:
		var piece := get_piece_in_cell(from_cell)

		if piece == null:
			continue

		# Пропускаем фигуры противоположного цвета.
		if is_white_piece(piece) != is_white:
			continue

		# Получаем допустимые ходы выбранной фигуры.
		var legal_moves := get_legal_moves_for_piece(from_cell)

		var piece_type: String = piece.get_meta("piece_type", "")

		for to_cell in legal_moves:
			var move := {
				"from": from_cell,
				"to": to_cell
			}

			var to_row: int = to_cell.get_meta("row", 0)

			# Добавляем четыре варианта превращения пешки.
			if piece_type == "Пешка" and (
				(is_white and to_row == 0)
				or (not is_white and to_row == 7)
			):
				for promotion in ["Ферзь", "Башня", "Слон", "Конь"]:
					var promotion_move := move.duplicate()
					promotion_move["promotion"] = promotion
					moves.append(promotion_move)
			else:
				moves.append(move)

	return moves

func get_piece_square_bonus(
	piece: AnimatedSprite2D,
	cell: Button
) -> int:

	var piece_type: String = piece.get_meta("piece_type", "")

	var row: int = cell.get_meta("row", 0)
	var column: int = cell.get_meta("column", 0)

	# Переворачиваем таблицу для чёрных фигур.
	if not is_white_piece(piece):
		row = 7 - row

	match piece_type:
		"Пешка":
			return PAWN_PST[row][column]

		"Конь":
			return KNIGHT_PST[row][column]

		"Слон":
			return BISHOP_PST[row][column]

		"Башня":
			return ROOK_PST[row][column]

		"Ферзь":
			return QUEEN_PST[row][column]

		"Король":
			return KING_PST[row][column]

	return 0

func count_legal_moves_for_side(is_white: bool) -> int:
	var legal_moves := get_all_legal_moves(is_white)

	var unique_moves: Dictionary = {}

	for move in legal_moves:
		var from_cell: Button = move["from"]
		var to_cell: Button = move["to"]

		var move_key: String = (
			str(from_cell.get_instance_id())
			+ "_"
			+ str(to_cell.get_instance_id())
		)

		unique_moves[move_key] = true

	return unique_moves.size()

func evaluate_mobility() -> int:
	var white_mobility: int = 0
	var black_mobility: int = 0

	for cell in board_cells:
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		var piece_type: String = piece.get_meta("piece_type", "")

		# Пока оцениваем мобильность коней,
		# слонов, ладей и ферзей.
		if piece_type not in ["Конь", "Слон", "Башня", "Ферзь"]:
			continue

		var mobility: int = get_piece_mobility(cell, piece)

		if is_white_piece(piece):
			white_mobility += mobility
		else:
			black_mobility += mobility

	var mobility_difference: int = (
		white_mobility - black_mobility
	)

	var mobility_score: int = mobility_difference * 2

	if bot_is_white:
		return mobility_score

	return -mobility_score

func get_piece_mobility(
	from_cell: Button,
	piece: AnimatedSprite2D
) -> int:

	var mobility: int = 0

	var piece_type: String = piece.get_meta("piece_type", "")
	var is_white: bool = is_white_piece(piece)

	var row: int = from_cell.get_meta("row", 0)
	var column: int = from_cell.get_meta("column", 0)

	# Мобильность коня.
	if piece_type == "Конь":

		for offset in KNIGHT_OFFSETS:
			var target_row: int = row + offset.x
			var target_column: int = column + offset.y

			if (
				target_row < 0 or target_row >= BOARD_SIZE
				or target_column < 0 or target_column >= BOARD_SIZE
			):
				continue

			var target_index: int = (
				target_row * BOARD_SIZE + target_column
			)

			var target_cell: Button = board_cells[target_index]

			if target_cell == null:
				continue

			var target_piece := get_piece_in_cell(target_cell)

			if target_piece == null:
				mobility += 1
			elif is_white_piece(target_piece) != is_white:
				mobility += 1

	# Мобильность фигур, перемещающихся по направлениям.
	elif (
		piece_type == "Башня"
		or piece_type == "Слон"
		or piece_type == "Ферзь"
	):

		for direction in ATTACK_DIRECTIONS:

			var is_straight: bool = (
				direction.x == 0 or direction.y == 0
			)

			if piece_type == "Башня" and not is_straight:
				continue

			if piece_type == "Слон" and is_straight:
				continue

			var target_row: int = row + direction.x
			var target_column: int = column + direction.y

			while true:

				if (
					target_row < 0 or target_row >= BOARD_SIZE
					or target_column < 0 or target_column >= BOARD_SIZE
				):
					break

				var target_index: int = (
					target_row * BOARD_SIZE + target_column
				)

				var target_cell: Button = board_cells[target_index]

				if target_cell == null:
					break

				var target_piece := get_piece_in_cell(target_cell)

				if target_piece == null:
					mobility += 1
				else:
					if is_white_piece(target_piece) != is_white:
						mobility += 1

					break

				target_row += direction.x
				target_column += direction.y

	return mobility

func evaluate_doubled_pawns() -> int:
	var score: int = 0

	var white_pawns_by_file := [0, 0, 0, 0, 0, 0, 0, 0]
	var black_pawns_by_file := [0, 0, 0, 0, 0, 0, 0, 0]

	# Подсчитываем пешки на каждой вертикали.
	for cell in board_cells:
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		if not piece.animation.begins_with("Пешка"):
			continue

		var column: int = int(cell.name.get_slice("_", 2))

		if is_white_piece(piece):
			white_pawns_by_file[column] += 1
		else:
			black_pawns_by_file[column] += 1

	# Оцениваем сдвоенные пешки.
	for column in range(BOARD_SIZE):
		var white_count: int = white_pawns_by_file[column]
		var black_count: int = black_pawns_by_file[column]

		if white_count > 1:
			var penalty: int = (white_count - 1) * 15

			if bot_is_white:
				score -= penalty
			else:
				score += penalty

		if black_count > 1:
			var penalty: int = (black_count - 1) * 15

			if not bot_is_white:
				score -= penalty
			else:
				score += penalty

	return score

func evaluate_isolated_pawns() -> int:
	var score: int = 0

	var white_pawns_by_file := [0, 0, 0, 0, 0, 0, 0, 0]
	var black_pawns_by_file := [0, 0, 0, 0, 0, 0, 0, 0]

	# Подсчитываем пешки на каждой вертикали.
	for cell in board_cells:
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		if not piece.animation.begins_with("Пешка"):
			continue

		var column: int = int(cell.name.get_slice("_", 2))

		if is_white_piece(piece):
			white_pawns_by_file[column] += 1
		else:
			black_pawns_by_file[column] += 1

	# Проверяем наличие дружественных пешек
	# на соседних вертикалях.
	for column in range(BOARD_SIZE):
		var white_has_neighbor := false
		var black_has_neighbor := false

		if column > 0:
			white_has_neighbor = white_pawns_by_file[column - 1] > 0
			black_has_neighbor = black_pawns_by_file[column - 1] > 0

		if column < BOARD_SIZE - 1:
			white_has_neighbor = white_has_neighbor or (
				white_pawns_by_file[column + 1] > 0
			)

			black_has_neighbor = black_has_neighbor or (
				black_pawns_by_file[column + 1] > 0
			)

		# Штрафуем изолированные пешки.
		if white_pawns_by_file[column] > 0 and not white_has_neighbor:
			var penalty: int = white_pawns_by_file[column] * 15

			if bot_is_white:
				score -= penalty
			else:
				score += penalty

		if black_pawns_by_file[column] > 0 and not black_has_neighbor:
			var penalty: int = black_pawns_by_file[column] * 15

			if not bot_is_white:
				score -= penalty
			else:
				score += penalty

	return score

func evaluate_passed_pawns() -> int:
	var score: int = 0

	# Собираем координаты всех пешек.
	var white_pawns: Array[Vector2i] = []
	var black_pawns: Array[Vector2i] = []

	for cell in board_cells:
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		if not piece.animation.begins_with("Пешка"):
			continue

		var row: int = int(cell.name.get_slice("_", 1))
		var column: int = int(cell.name.get_slice("_", 2))

		if is_white_piece(piece):
			white_pawns.append(Vector2i(row, column))
		else:
			black_pawns.append(Vector2i(row, column))

	# Проверяем проходные пешки белых.
	for pawn in white_pawns:
		var is_passed := true

		for enemy_pawn in black_pawns:
			var same_or_adjacent_file: bool = (
				abs(pawn.y - enemy_pawn.y) <= 1
			)

			var enemy_is_ahead: bool = (
				enemy_pawn.x < pawn.x
			)

			if same_or_adjacent_file and enemy_is_ahead:
				is_passed = false
				break

		if is_passed:
			var advancement: int = 6 - pawn.x
			var bonus: int = advancement * advancement * 5

			if bot_is_white:
				score += bonus
			else:
				score -= bonus

	# Проверяем проходные пешки чёрных.
	for pawn in black_pawns:
		var is_passed := true

		for enemy_pawn in white_pawns:
			var same_or_adjacent_file: bool = (
				abs(pawn.y - enemy_pawn.y) <= 1
			)

			var enemy_is_ahead: bool = (
				enemy_pawn.x > pawn.x
			)

			if same_or_adjacent_file and enemy_is_ahead:
				is_passed = false
				break

		if is_passed:
			var advancement: int = pawn.x - 1
			var bonus: int = advancement * advancement * 5

			if not bot_is_white:
				score += bonus
			else:
				score -= bonus

	return score

func evaluate_king_danger(is_white: bool) -> int:
	var king_cell := find_king(is_white)

	if king_cell == null:
		return 0

	var king_row: int = get_cell_row(king_cell)
	var king_col: int = get_cell_column(king_cell)

	var danger: int = 0

	for row_offset in range(-1, 2):
		for col_offset in range(-1, 2):

			if row_offset == 0 and col_offset == 0:
				continue

			var row: int = king_row + row_offset
			var col: int = king_col + col_offset

			if (
				row < 0 or row >= BOARD_SIZE
				or col < 0 or col >= BOARD_SIZE
			):
				continue

			var target_cell := get_cell_at(row, col)

			if target_cell == null:
				continue

			var target_piece := get_piece_in_cell(target_cell)

			# Не учитываем клетки, занятые своими фигурами.
			if target_piece != null:
				if is_white_piece(target_piece) == is_white:
					continue

			if is_square_attacked(target_cell, not is_white):
				danger += 1

	return danger * 15


func evaluate_position() -> int:
	var score: int = 0
	var white_pawns_by_file: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	var black_pawns_by_file: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	var white_pawns: Array[Vector2i] = []
	var black_pawns: Array[Vector2i] = []

	for cell in board_cells:
		var piece := get_piece_in_cell(cell)
		if piece == null:
			continue

		var piece_type: String = piece.get_meta("piece_type", "")
		var is_white: bool = is_white_piece(piece)
		var row: int = cell.get_meta("row", 0)
		var column: int = cell.get_meta("column", 0)
		var piece_value: int = PIECE_VALUES.get(piece_type, 0)
		var pawn_bonus: int = 0
		var activity_bonus: int = 0

		if piece_type == "Пешка":
			if is_white:
				pawn_bonus = (6 - row) * 10
				white_pawns_by_file[column] += 1
				white_pawns.append(Vector2i(row, column))
			else:
				pawn_bonus = (row - 1) * 10
				black_pawns_by_file[column] += 1
				black_pawns.append(Vector2i(row, column))

		if piece_type == "Башня":
			var has_pawn_on_file := false
			for check_row in range(BOARD_SIZE):
				var check_piece := get_piece_in_cell(board_cells[check_row * BOARD_SIZE + column])
				if check_piece != null and check_piece.get_meta("piece_type", "") == "Пешка":
					has_pawn_on_file = true
					break
			if not has_pawn_on_file:
				activity_bonus += 25
			if is_white and row == 1:
				activity_bonus += 40
			elif not is_white and row == 6:
				activity_bonus += 40

		var pst_bonus: int = get_piece_square_bonus(piece, cell)
		var total_value: int = piece_value + pawn_bonus + activity_bonus + pst_bonus
		if is_white == bot_is_white:
			score += total_value
		else:
			score -= total_value

	# Пешечная структура: считаем по уже собранным данным, без повторного обхода доски.
	for column in range(BOARD_SIZE):
		var wc: int = white_pawns_by_file[column]
		var bc: int = black_pawns_by_file[column]
		if wc > 1:
			var penalty: int = (wc - 1) * 15
			score += -penalty if bot_is_white else penalty
		if bc > 1:
			var penalty: int = (bc - 1) * 15
			score += penalty if bot_is_white else -penalty

		var white_neighbor := (column > 0 and white_pawns_by_file[column - 1] > 0) or (column < 7 and white_pawns_by_file[column + 1] > 0)
		var black_neighbor := (column > 0 and black_pawns_by_file[column - 1] > 0) or (column < 7 and black_pawns_by_file[column + 1] > 0)
		if wc > 0 and not white_neighbor:
			var penalty: int = wc * 15
			score += -penalty if bot_is_white else penalty
		if bc > 0 and not black_neighbor:
			var penalty: int = bc * 15
			score += penalty if bot_is_white else -penalty

	for pawn in white_pawns:
		var passed := true
		for enemy_pawn in black_pawns:
			if abs(pawn.y - enemy_pawn.y) <= 1 and enemy_pawn.x < pawn.x:
				passed = false
				break
		if passed:
			var advancement: int = 6 - pawn.x
			var bonus: int = advancement * advancement * 5
			score += bonus if bot_is_white else -bonus

	for pawn in black_pawns:
		var passed := true
		for enemy_pawn in white_pawns:
			if abs(pawn.y - enemy_pawn.y) <= 1 and enemy_pawn.x > pawn.x:
				passed = false
				break
		if passed:
			var advancement: int = pawn.x - 1
			var bonus: int = advancement * advancement * 5
			score += -bonus if bot_is_white else bonus

	score += evaluate_mobility()

	for king_is_white in [true, false]:
		var king_cell: Button = white_king_cell if king_is_white else black_king_cell
		if king_cell == null:
			continue
		var king_row: int = king_cell.get_meta("row", 0)
		var king_column: int = king_cell.get_meta("column", 0)
		var pawn_shield := 0
		var pawn_direction := -1 if king_is_white else 1
		var shield_row: int = king_row + pawn_direction
		if shield_row >= 0 and shield_row < BOARD_SIZE:
			for offset in [-1, 0, 1]:
				var shield_column: int = king_column + offset
				if shield_column < 0 or shield_column >= BOARD_SIZE:
					continue
				var shield_piece := get_piece_in_cell(board_cells[shield_row * BOARD_SIZE + shield_column])
				if shield_piece != null and is_white_piece(shield_piece) == king_is_white and shield_piece.get_meta("piece_type", "") == "Пешка":
					pawn_shield += 1
		var shield_score: int = pawn_shield * 15
		score += shield_score if king_is_white == bot_is_white else -shield_score

	score -= evaluate_king_danger(bot_is_white)
	score += evaluate_king_danger(not bot_is_white)
	if is_king_in_check(bot_is_white):
		score -= 50
	if is_king_in_check(not bot_is_white):
		score += 50
	return score


func evaluate_quiescence_limit() -> int:
	var score: int = evaluate_position()

	return score


# Генерирует случайный 64-битный ключ.
func generate_zobrist_random(rng: RandomNumberGenerator) -> int:
	return (int(rng.randi()) << 32) | int(rng.randi())


func initialize_zobrist_keys() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var piece_types := [
		"Пешка_Б", "Пешка_Ч",
		"Башня_Б", "Башня_Ч",
		"Конь_Б", "Конь_Ч",
		"Слон_Б", "Слон_Ч",
		"Ферзь_Б", "Ферзь_Ч",
		"Король_Б", "Король_Ч"
	]

	# Генерируем ключ для каждой фигуры на каждой клетке.
	for piece_type in piece_types:
		zobrist_piece_keys[piece_type] = []

		for square in range(64):
			zobrist_piece_keys[piece_type].append(generate_zobrist_random(rng))

	# Ключ очереди хода.
	zobrist_turn_key = generate_zobrist_random(rng)

	# Ключи прав на рокировку.
	zobrist_castling_keys.clear()
	for i in range(64):
		zobrist_castling_keys.append(generate_zobrist_random(rng))

	# Ключи начальной конфигурации Chess960 (позиции короля и двух ладей).
	zobrist_chess960_keys.clear()
	for i in range(24):
		zobrist_chess960_keys.append(generate_zobrist_random(rng))

	# Ключи возможности взятия на проходе.
	zobrist_en_passant_keys.clear()
	for i in range(64):
		zobrist_en_passant_keys.append(generate_zobrist_random(rng))
	
	zobrist_halfmove_keys.clear()

	# Создаём ключи для значений счётчика от 0 до 150.
	for i in range(101):
		zobrist_halfmove_keys.append(generate_zobrist_random(rng))
	
	# Очищаем таблицу перед использованием новых числовых ключей.
	transposition_table.clear()

func xor_piece_zobrist(
	piece: AnimatedSprite2D,
	cell: Button
) -> void:
	if piece == null or cell == null:
		return

	var piece_type: String = piece.animation
	if not zobrist_piece_keys.has(piece_type):
		return

	var row: int = get_cell_row(cell)
	var column: int = get_cell_column(cell)
	var square_index: int = row * BOARD_SIZE + column
	
	var board_index: int = board_cells.find(cell)

	if square_index != board_index:
		push_error(
			"Zobrist: несовпадение индексов клетки! "
			+ cell.name
			+ " row/column index: " + str(square_index)
			+ " board index: " + str(board_index)
		)

	current_zobrist_hash ^= (
		zobrist_piece_keys[piece_type][square_index]
	)

func get_castling_mask() -> int:
	var mask: int = 0

	if white_king_moved:
		mask |= 1
	if black_king_moved:
		mask |= 2
	if white_left_rook_moved:
		mask |= 4
	if white_right_rook_moved:
		mask |= 8
	if black_left_rook_moved:
		mask |= 16
	if black_right_rook_moved:
		mask |= 32

	return mask

func xor_position_state_zobrist() -> void:
	# Права на рокировку.
	var castling_mask: int = get_castling_mask()
	current_zobrist_hash ^= zobrist_castling_keys[castling_mask]

	# Возможность взятия на проходе.
	if en_passant_target != Vector2i(-1, -1):
		var ep_index: int = (
			en_passant_target.x * BOARD_SIZE
			+ en_passant_target.y
		)
		current_zobrist_hash ^= zobrist_en_passant_keys[ep_index]

	# Счётчик полуходов.
	var halfmove_index: int = clampi(halfmove_clock, 0, 100)
	current_zobrist_hash ^= zobrist_halfmove_keys[halfmove_index]

	# Очередь хода.
	if white_turn:
		current_zobrist_hash ^= zobrist_turn_key

# Проверяет, существует ли легальное взятие на проходе.
func has_legal_en_passant_capture() -> bool:
	if en_passant_target == Vector2i(-1, -1):
		return false

	var target_row: int = en_passant_target.x
	var target_col: int = en_passant_target.y

	var from_row: int = target_row + (1 if white_turn else -1)

	for col_offset in [-1, 1]:
		var from_col: int = target_col + col_offset

		var from_cell := get_cell_at(from_row, from_col)

		if from_cell == null:
			continue

		var piece := get_piece_in_cell(from_cell)

		if piece == null:
			continue

		if piece.get_meta("piece_type", "") != "Пешка":
			continue

		if is_white_piece(piece) != white_turn:
			continue

		var captured_cell := get_cell_at(
			en_passant_pawn_cell.x,
			en_passant_pawn_cell.y
		)

		var captured_piece := get_piece_in_cell(captured_cell)

		if captured_piece == null:
			continue

		if captured_piece.get_meta("piece_type", "") != "Пешка":
			continue

		if is_white_piece(captured_piece) == white_turn:
			continue

		var legal_moves := get_legal_moves_for_piece(from_cell)

		var target_cell := get_cell_at(target_row, target_col)

		if target_cell in legal_moves:
			return true

	return false


# Вычисляет Zobrist-хеш расположения фигур на доске.
func calculate_zobrist_hash() -> int:
	var hash_key: int = 0

	for square_index in range(board_cells.size()):
		var piece := get_piece_in_cell(board_cells[square_index])

		if piece == null:
			continue

		var piece_type: String = piece.animation

		if not zobrist_piece_keys.has(piece_type):
			continue

		hash_key ^= zobrist_piece_keys[piece_type][square_index]
	
	# Учитываем начальные клетки короля и ладей: после их перемещения
	# одинаковая расстановка фигур может иметь разные права на рокировку.
	if is_chess960:
		hash_key ^= zobrist_chess960_keys[white_king_start_column]
		hash_key ^= zobrist_chess960_keys[8 + white_queenside_rook_column]
		hash_key ^= zobrist_chess960_keys[16 + white_kingside_rook_column]

	# Учитываем сторону, которой принадлежит ход.
	if white_turn:
		hash_key ^= zobrist_turn_key
	
	# Формируем маску текущих прав на рокировку.
	var castling_mask: int = 0

	if white_king_moved:
		castling_mask |= 1
	if black_king_moved:
		castling_mask |= 2
	if white_left_rook_moved:
		castling_mask |= 4
	if white_right_rook_moved:
		castling_mask |= 8
	if black_left_rook_moved:
		castling_mask |= 16
	if black_right_rook_moved:
		castling_mask |= 32

	# Учитываем права на рокировку.
	hash_key ^= zobrist_castling_keys[castling_mask]
	
	# Учитываем возможность взятия на проходе.
	if en_passant_target != Vector2i(-1, -1):
		var en_passant_index: int = (
			en_passant_target.x * BOARD_SIZE
			+ en_passant_target.y
		)
		hash_key ^= zobrist_en_passant_keys[en_passant_index]
	
	# Учитываем счётчик полуходов для правила 50 ходов.
	var halfmove_index: int = clampi(halfmove_clock, 0, 100)
	hash_key ^= zobrist_halfmove_keys[halfmove_index]
	
	return hash_key



# Возвращает Zobrist-хеш текущей позиции.
func get_transposition_key() -> int:
	return current_zobrist_hash


func create_position_snapshot() -> Dictionary:
	var pieces: Array[Dictionary] = []

	# Сохраняем расположение и состояние всех фигур.
	for cell in board_cells:
		var piece := get_piece_in_cell(cell)

		if piece == null:
			continue

		pieces.append({
			"cell": cell,
			"piece": piece,
			"animation": piece.animation,
			"frame": piece.frame
		})

	return {
		"pieces": pieces,
		
		"white_king_cell": white_king_cell,
		"black_king_cell": black_king_cell,

		"white_turn": white_turn,

		"white_king_moved": white_king_moved,
		"black_king_moved": black_king_moved,

		"white_left_rook_moved": white_left_rook_moved,
		"white_right_rook_moved": white_right_rook_moved,
		"black_left_rook_moved": black_left_rook_moved,
		"black_right_rook_moved": black_right_rook_moved,

		"en_passant_target": en_passant_target,
		"en_passant_pawn_cell": en_passant_pawn_cell,

		"halfmove_clock": halfmove_clock,
		"position_history": position_history.duplicate(),

		"last_move_from": last_move_from,
		"last_move_to": last_move_to
	}


func restore_position_snapshot(snapshot: Dictionary) -> void:
	# Убираем все фигуры с клеток доски.
	for cell in board_cells:
		var piece := get_piece_in_cell(cell)

		if piece != null and piece.get_parent() == cell:
			cell.remove_child(piece)
		
		set_cell_piece(cell, null)

	# Возвращаем фигуры на сохранённые клетки.
	for entry in snapshot["pieces"]:
		var cell: Button = entry["cell"]
		var piece: AnimatedSprite2D = entry["piece"]

		piece.animation = entry["animation"]
		piece.frame = entry["frame"]

		piece.position = Vector2(
			CELL_SIZE / 2.0,
			CELL_SIZE / 2.0
		)

		cell.add_child(piece)
		set_cell_piece(cell, piece)

	# Восстанавливаем очередь хода.
	white_turn = snapshot["white_turn"]

	# Восстанавливаем права на рокировку.
	white_king_moved = snapshot["white_king_moved"]
	black_king_moved = snapshot["black_king_moved"]

	white_left_rook_moved = snapshot["white_left_rook_moved"]
	white_right_rook_moved = snapshot["white_right_rook_moved"]
	black_left_rook_moved = snapshot["black_left_rook_moved"]
	black_right_rook_moved = snapshot["black_right_rook_moved"]

	# Восстанавливаем взятие на проходе.
	en_passant_target = snapshot["en_passant_target"]
	en_passant_pawn_cell = snapshot["en_passant_pawn_cell"]

	# Восстанавливаем счётчики и историю.
	halfmove_clock = snapshot["halfmove_clock"]
	position_history = snapshot["position_history"].duplicate()

	# Восстанавливаем последний ход.
	last_move_from = snapshot["last_move_from"]
	last_move_to = snapshot["last_move_to"]
	
	white_king_cell = snapshot["white_king_cell"]
	black_king_cell = snapshot["black_king_cell"]

func create_search_move_snapshot(move: Dictionary) -> Dictionary:
	var from_cell: Button = move["from"]
	var to_cell: Button = move["to"]

	var moving_piece := get_piece_in_cell(from_cell)
	var captured_piece := get_piece_in_cell(to_cell)
	var is_promotion: bool = move.has("promotion")

	var snapshot := {
		"from_cell": from_cell,
		"to_cell": to_cell,
		"moving_piece": moving_piece,
		"captured_piece": captured_piece,
		"moving_animation": moving_piece.animation,
		"moving_frame": moving_piece.frame,
		"is_promotion": is_promotion,
		"moving_sprite_frames": moving_piece.sprite_frames,

		"white_king_cell": white_king_cell,
		"black_king_cell": black_king_cell,
		"white_turn": white_turn,

		"white_king_moved": white_king_moved,
		"black_king_moved": black_king_moved,

		"white_left_rook_moved": white_left_rook_moved,
		"white_right_rook_moved": white_right_rook_moved,
		"black_left_rook_moved": black_left_rook_moved,
		"black_right_rook_moved": black_right_rook_moved,

		"en_passant_target": en_passant_target,
		"en_passant_pawn_cell": en_passant_pawn_cell,
		"halfmove_clock": halfmove_clock,
		"zobrist_hash": current_zobrist_hash
	}

	# Сохраняем пешку, взятую на проходе.
	if (
		moving_piece.animation.begins_with("Пешка")
		and to_cell == get_cell_at(
			en_passant_target.x,
			en_passant_target.y
		)
		and captured_piece == null
		and en_passant_target != Vector2i(-1, -1)
	):
		var ep_cell := get_cell_at(
			en_passant_pawn_cell.x,
			en_passant_pawn_cell.y
		)

		snapshot["en_passant_captured_piece"] = get_piece_in_cell(ep_cell)
		snapshot["en_passant_captured_cell"] = ep_cell

	# Сохраняем ладью и конечные клетки для рокировки (включая Chess960).
	var castle_side := get_castling_side_for_move(from_cell, to_cell, is_white_piece(moving_piece))
	if moving_piece.get_meta("piece_type", "") == "Король" and castle_side != -1:
		var kingside := castle_side == 1
		var row := 7 if is_white_piece(moving_piece) else 0
		var rook_from := get_cell_at(row, get_castling_rook_column(is_white_piece(moving_piece), kingside))
		snapshot["is_castling"] = true
		snapshot["king_to"] = get_cell_at(row, 6 if kingside else 2)
		snapshot["rook"] = get_piece_in_cell(rook_from)
		snapshot["rook_from"] = rook_from
		snapshot["rook_to"] = get_cell_at(row, 5 if kingside else 3)

	return snapshot

func undo_search_move(snapshot: Dictionary) -> void:
	var from_cell: Button = snapshot["from_cell"]
	var to_cell: Button = snapshot["to_cell"]
	var moving_piece: AnimatedSprite2D = snapshot["moving_piece"]

	if snapshot.get("is_castling", false):
		var king_to: Button = snapshot["king_to"]
		var rook: AnimatedSprite2D = snapshot["rook"]
		var rook_from: Button = snapshot["rook_from"]
		var rook_to: Button = snapshot["rook_to"]

		if moving_piece.get_parent() != null:
			moving_piece.get_parent().remove_child(moving_piece)
		set_cell_piece(king_to, null)
		if rook.get_parent() != null:
			rook.get_parent().remove_child(rook)
		set_cell_piece(rook_to, null)

		from_cell.add_child(moving_piece)
		set_cell_piece(from_cell, moving_piece)
		rook_from.add_child(rook)
		set_cell_piece(rook_from, rook)

		moving_piece.animation = snapshot["moving_animation"]
		moving_piece.set_meta("piece_type", snapshot["moving_animation"].get_slice("_", 0))
		moving_piece.frame = snapshot["moving_frame"]
		moving_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
		rook.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)

		white_king_cell = snapshot["white_king_cell"]
		black_king_cell = snapshot["black_king_cell"]
		white_turn = snapshot["white_turn"]
		white_king_moved = snapshot["white_king_moved"]
		black_king_moved = snapshot["black_king_moved"]
		white_left_rook_moved = snapshot["white_left_rook_moved"]
		white_right_rook_moved = snapshot["white_right_rook_moved"]
		black_left_rook_moved = snapshot["black_left_rook_moved"]
		black_right_rook_moved = snapshot["black_right_rook_moved"]
		en_passant_target = snapshot["en_passant_target"]
		en_passant_pawn_cell = snapshot["en_passant_pawn_cell"]
		halfmove_clock = snapshot["halfmove_clock"]
		current_zobrist_hash = snapshot["zobrist_hash"]
		return
	moving_piece.sprite_frames = snapshot["moving_sprite_frames"]

	# Убираем основную фигуру с текущей клетки.
	if moving_piece.get_parent() != null:
		var current_cell := moving_piece.get_parent() as Button

		moving_piece.get_parent().remove_child(moving_piece)
		set_cell_piece(current_cell, null)

	from_cell.add_child(moving_piece)
	set_cell_piece(from_cell, moving_piece)

	moving_piece.animation = snapshot["moving_animation"]
	moving_piece.set_meta("piece_type", snapshot["moving_animation"].get_slice("_", 0))
	moving_piece.frame = snapshot["moving_frame"]
	moving_piece.position = Vector2(
		CELL_SIZE / 2.0,
		CELL_SIZE / 2.0
	)

	# Восстанавливаем взятую фигуру.
	var captured_piece: AnimatedSprite2D = snapshot["captured_piece"]

	if captured_piece != null:
		if captured_piece.get_parent() != to_cell:
			var current_parent := captured_piece.get_parent()

			if current_parent != null:
				current_parent.remove_child(captured_piece)

			to_cell.add_child(captured_piece)

		set_cell_piece(to_cell, captured_piece)

		captured_piece.position = Vector2(
			CELL_SIZE / 2.0,
			CELL_SIZE / 2.0
		)

	# Восстанавливаем пешку, взятую на проходе.
	if snapshot.has("en_passant_captured_piece"):
		var ep_piece: AnimatedSprite2D = snapshot["en_passant_captured_piece"]
		var ep_cell: Button = snapshot["en_passant_captured_cell"]

		if ep_piece != null:
			ep_cell.add_child(ep_piece)
			set_cell_piece(ep_cell, ep_piece)
			ep_piece.position = Vector2(
				CELL_SIZE / 2.0,
				CELL_SIZE / 2.0
			)

	# Возвращаем ладью на место после рокировки.
	if snapshot.has("rook"):
		var rook: AnimatedSprite2D = snapshot["rook"]
		var rook_from: Button = snapshot["rook_from"]
		var rook_to: Button = snapshot["rook_to"]

		if rook != null:
			if rook.get_parent() != null:
				var current_cell := rook.get_parent() as Button
				rook.get_parent().remove_child(rook)
				set_cell_piece(current_cell, null)

			rook_from.add_child(rook)
			set_cell_piece(rook_from, rook)

	# Восстанавливаем состояние игры.
	white_king_cell = snapshot["white_king_cell"]
	black_king_cell = snapshot["black_king_cell"]
	white_turn = snapshot["white_turn"]

	white_king_moved = snapshot["white_king_moved"]
	black_king_moved = snapshot["black_king_moved"]

	white_left_rook_moved = snapshot["white_left_rook_moved"]
	white_right_rook_moved = snapshot["white_right_rook_moved"]
	black_left_rook_moved = snapshot["black_left_rook_moved"]
	black_right_rook_moved = snapshot["black_right_rook_moved"]

	en_passant_target = snapshot["en_passant_target"]
	en_passant_pawn_cell = snapshot["en_passant_pawn_cell"]

	halfmove_clock = snapshot["halfmove_clock"]
	current_zobrist_hash = snapshot["zobrist_hash"]


func get_castling_side_for_move(from_cell: Button, to_cell: Button, is_white: bool) -> int:
	var row := 7 if is_white else 0
	if int(from_cell.get_meta("row")) != row or int(to_cell.get_meta("row")) != row:
		return -1
	if int(from_cell.get_meta("column")) != get_king_start_column(is_white):
		return -1
	var target_col := int(to_cell.get_meta("column"))
	if is_chess960:
		var target_piece := get_piece_in_cell(to_cell)
		if target_piece == null or target_piece.get_meta("piece_type", "") != "Башня" or is_white_piece(target_piece) != is_white:
			return -1
		if target_col == get_castling_rook_column(is_white, true):
			return 1
		if target_col == get_castling_rook_column(is_white, false):
			return 0
	else:
		if target_col == 6:
			return 1
		if target_col == 2:
			return 0
	return -1


func apply_search_move(move: Dictionary) -> void:
	var from_cell: Button = move["from"]
	var to_cell: Button = move["to"]

	var moving_piece := get_piece_in_cell(from_cell)

	if moving_piece == null:
		return

	var moving_is_white := is_white_piece(moving_piece)
	var castle_side := get_castling_side_for_move(from_cell, to_cell, moving_is_white)
	if moving_piece.get_meta("piece_type", "") == "Король" and castle_side != -1:
		var kingside := castle_side == 1
		var row := 7 if moving_is_white else 0
		var king_to := get_cell_at(row, 6 if kingside else 2)
		var rook_from := get_cell_at(row, get_castling_rook_column(moving_is_white, kingside))
		var rook_to := get_cell_at(row, 5 if kingside else 3)
		var rook_piece := get_piece_in_cell(rook_from)
		xor_position_state_zobrist()
		xor_piece_zobrist(moving_piece, from_cell)
		xor_piece_zobrist(rook_piece, rook_from)
		from_cell.remove_child(moving_piece)
		set_cell_piece(from_cell, null)
		rook_from.remove_child(rook_piece)
		set_cell_piece(rook_from, null)
		king_to.add_child(moving_piece)
		set_cell_piece(king_to, moving_piece)
		rook_to.add_child(rook_piece)
		set_cell_piece(rook_to, rook_piece)
		moving_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
		rook_piece.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
		if moving_is_white:
			white_king_cell = king_to
			white_king_moved = true
			if kingside:
				white_right_rook_moved = true
			else:
				white_left_rook_moved = true
		else:
			black_king_cell = king_to
			black_king_moved = true
			if kingside:
				black_right_rook_moved = true
			else:
				black_left_rook_moved = true
		xor_piece_zobrist(moving_piece, king_to)
		xor_piece_zobrist(rook_piece, rook_to)
		en_passant_target = Vector2i(-1, -1)
		en_passant_pawn_cell = Vector2i(-1, -1)
		halfmove_clock += 1
		white_turn = not white_turn
		xor_position_state_zobrist()
		return

	# Убираем из хеша старые параметры позиции.
	xor_position_state_zobrist()

	# Убираем перемещаемую фигуру с исходной клетки.
	xor_piece_zobrist(moving_piece, from_cell)

	var is_white := is_white_piece(moving_piece)
	var piece_type: String = moving_piece.animation.split("_")[0]
	
	# Запоминаем, является ли ход взятием на проходе.
	var is_en_passant := (
		piece_type == "Пешка"
		and to_cell.name == "Cell_%d_%d" % [
			en_passant_target.x,
			en_passant_target.y
		]
		and get_piece_in_cell(to_cell) == null
		and en_passant_target != Vector2i(-1, -1)
	)

	var captured_piece := get_piece_in_cell(to_cell)

	var is_capture := (
		captured_piece != null
		or is_en_passant
	)

	if captured_piece != null:
		xor_piece_zobrist(captured_piece, to_cell)
		set_cell_piece(to_cell, null)
	
	if captured_piece != null:
		var captured_type: String = captured_piece.animation.split("_")[0]
		var captured_is_white := is_white_piece(captured_piece)

		# Учитываем взятие ладьи на её исходной клетке Chess960.
		if captured_type == "Башня":
			var captured_row := int(to_cell.get_meta("row"))
			var captured_col := int(to_cell.get_meta("column"))
			if captured_is_white and captured_row == 7:
				if captured_col == white_queenside_rook_column:
					white_left_rook_moved = true
				elif captured_col == white_kingside_rook_column:
					white_right_rook_moved = true
			elif not captured_is_white and captured_row == 0:
				if captured_col == black_queenside_rook_column:
					black_left_rook_moved = true
				elif captured_col == black_kingside_rook_column:
					black_right_rook_moved = true

		to_cell.remove_child(captured_piece)
	
	# При взятии на проходе убираем пешку с соседней клетки.
	if is_en_passant:
		var captured_pawn_cell := get_cell_at(
			en_passant_pawn_cell.x,
			en_passant_pawn_cell.y
		)

		var captured_pawn := get_piece_in_cell(captured_pawn_cell)

		if captured_pawn != null:
			xor_piece_zobrist(captured_pawn, captured_pawn_cell)
			
			captured_pawn_cell.remove_child(captured_pawn)
			set_cell_piece(captured_pawn_cell, null)

	# Перемещаем основную фигуру.
	from_cell.remove_child(moving_piece)
	set_cell_piece(from_cell, null)
	
	to_cell.add_child(moving_piece)
	set_cell_piece(to_cell, moving_piece)
	
	# Обновляем положение короля.
	if piece_type == "Король":
		if is_white:
			white_king_cell = to_cell
		else:
			black_king_cell = to_cell
	
	# Выполняем выбранный вариант превращения пешки.
	if move.has("promotion"):
		var promotion_type: String = move["promotion"]
		var color_suffix := "Б" if is_white else "Ч"

		moving_piece.play(promotion_type + "_" + color_suffix)
		moving_piece.set_meta("piece_type", promotion_type)
		moving_piece.frame = 0
	
	# Добавляем фигуру на новую клетку.
	# При превращении используется уже новый тип фигуры.
	xor_piece_zobrist(moving_piece, to_cell)
	
	# Обновляем права на рокировку при движении короля.
	if piece_type == "Король":
		if is_white:
			white_king_moved = true
		else:
			black_king_moved = true

	# Обновляем права при перемещении ладьи с её исходной клетки.
	if piece_type == "Башня":
		var from_row := int(from_cell.get_meta("row"))
		var from_col := int(from_cell.get_meta("column"))
		if is_white and from_row == 7:
			if from_col == white_queenside_rook_column:
				white_left_rook_moved = true
			elif from_col == white_kingside_rook_column:
				white_right_rook_moved = true
		elif not is_white and from_row == 0:
			if from_col == black_queenside_rook_column:
				black_left_rook_moved = true
			elif from_col == black_kingside_rook_column:
				black_right_rook_moved = true

	# Сбрасываем предыдущую возможность взятия на проходе.
	en_passant_target = Vector2i(-1, -1)
	en_passant_pawn_cell = Vector2i(-1, -1)

	# Если пешка прошла две клетки, создаём новую возможность.
	if piece_type == "Пешка":
		var from_row := int(from_cell.name.get_slice("_", 1))
		var to_row := int(to_cell.name.get_slice("_", 1))

		if abs(to_row - from_row) == 2:
			en_passant_target = Vector2i(
				(from_row + to_row) >> 1,
				int(from_cell.name.get_slice("_", 2))
			)

		en_passant_pawn_cell = Vector2i(
			to_row,
			int(to_cell.name.get_slice("_", 2))
		)
	
	# Обновляем счётчик ходов без взятий и движения пешек.
	if piece_type == "Пешка" or is_capture:
		halfmove_clock = 0
	else:
		halfmove_clock += 1
	
	# Переключаем очередь хода.
	white_turn = not white_turn

	# Добавляем в хеш новые параметры позиции.
	xor_position_state_zobrist()

func quiescence_search(
	alpha: int,
	beta: int,
	depth: int
) -> int:
	var maximizing := white_turn == bot_is_white
	var in_check := is_king_in_check(white_turn)
	
	# Ограничиваем суммарное число узлов QS за один поиск хода.
	# Глубина тихого поиска при этом не меняется.
	if quiescence_nodes >= QUIESCENCE_NODE_LIMIT and not in_check:
		return evaluate_position()

	quiescence_nodes += 1

	# Ограничиваем дополнительную глубину поиска.
	if depth <= -2 and not in_check:
		return evaluate_position()

	var stand_pat: int = 0

	if not in_check:
		stand_pat = evaluate_position()
	# Если король не под шахом,
	# можем использовать статическую оценку.
	if not in_check:

		if depth <= 0:
			return stand_pat

		if maximizing:
			if stand_pat >= beta:
				return beta

			alpha = maxi(alpha, stand_pat)

		else:
			if stand_pat <= alpha:
				return alpha

			beta = mini(beta, stand_pat)

	# Получаем все легальные ходы.
	var moves: Array[Dictionary]

	if in_check:
		moves = get_all_legal_moves(white_turn)
	else:
		moves = get_all_tactical_moves(white_turn)
	# Упорядочиваем ходы для улучшения Alpha-Beta отсечений.
	if moves.size() > 2:
		var scored_moves: Array[Dictionary] = []

		for move in moves:
			scored_moves.append({
				"move": move,
				"score": get_move_order_score(move)
			})

		scored_moves.sort_custom(func(a, b):
			return a["score"] > b["score"]
		)

		for i in range(scored_moves.size()):
			moves[i] = scored_moves[i]["move"]
	# Если король под шахом,
	# необходимо рассматривать все защитные ходы.
	if in_check and moves.is_empty():

		if maximizing:
			return -MATE_SCORE

		return MATE_SCORE

	# Рассматриваем тактические ходы.
	for move in moves:
		var snapshot := create_search_move_snapshot(move)

		apply_search_move(move)

		var score := quiescence_search(
			alpha,
			beta,
			depth - 1
		)

		undo_search_move(snapshot)

		if maximizing:
			alpha = maxi(alpha, score)
		else:
			beta = mini(beta, score)

		if beta <= alpha:
			break

	if maximizing:
		return alpha

	return beta

# Удаляет половину записей с наименьшей глубиной анализа.
func remove_shallow_transposition_entries() -> void:
	var depths: Array[int] = []

	for position_key in transposition_table:
		var entry: Dictionary = transposition_table[position_key]
		depths.append(entry["depth"])

	# Сортируем глубины отдельно.
	depths.sort()

	# Определяем минимальную глубину сохраняемых записей.
	var keep_count: int = mini(
		TRANSPOSITION_TABLE_CLEANUP_SIZE,
		depths.size()
	)
	var threshold_index: int = depths.size() - keep_count
	var min_depth: int = depths[threshold_index]

	var new_table: Dictionary = {}

	var kept_count: int = 0

	for position_key in transposition_table:
		var entry: Dictionary = transposition_table[position_key]

		if entry["depth"] >= min_depth:
			new_table[position_key] = entry
			kept_count += 1

			if kept_count >= keep_count:
				break

	transposition_table = new_table


# Сохраняет результат поиска в таблицу транспозиций.
func store_transposition_entry(
	position_key: int,
	depth: int,
	score: int,
	flag: int,
	best_move: Dictionary
) -> void:
	var new_entry := {
		"depth": depth,
		"score": score,
		"flag": flag,
		"best_move": serialize_search_move(best_move)
	}

	# Получаем существующую запись, если она есть.
	var old_entry: Dictionary = transposition_table.get(
		position_key,
		{}
	)

	if not old_entry.is_empty():
		# Не заменяем более глубокий анализ поверхностным.
		if old_entry["depth"] > depth:
			return

		transposition_table[position_key] = new_entry
		return

	# Освобождаем место, если таблица заполнена.
	if transposition_table.size() >= TRANSPOSITION_TABLE_MAX_SIZE:
		remove_shallow_transposition_entries()

	# Добавляем новую позицию.
	transposition_table[position_key] = new_entry


func minimax_score(
	depth: int,
	alpha: int,
	beta: int
) -> int:
	
	# При достижении предельной глубины
	# продолжаем анализ тактических последовательностей.
	if depth <= 0:
		return quiescence_search(
			alpha,
			beta,
			QUIESCENCE_MAX_DEPTH
		)
	
	# Проверяем, анализировалась ли уже эта позиция.
	var position_key := get_transposition_key()
	
	# Сохраняем исходные границы поиска.
	var original_alpha := alpha
	var original_beta := beta
	
	var tt_entry: Dictionary = transposition_table.get(
		position_key,
		{}
	)

	# Проверяем таблицу транспозиций.
	if not tt_entry.is_empty():
		
		tt_hits += 1

		if tt_entry.has("flag") and tt_entry["depth"] >= depth:
			var tt_score: int = tt_entry["score"]
			var tt_flag: int = tt_entry["flag"]

			match tt_flag:
				TT_EXACT:
					tt_cutoffs += 1
					return tt_score
				TT_LOWERBOUND:
					alpha = maxi(alpha, tt_score)
				TT_UPPERBOUND:
					beta = mini(beta, tt_score)

			if alpha >= beta:
				tt_cutoffs += 1
				return tt_score

	# Получаем все допустимые ходы стороны, которой принадлежит очередь.
	var moves := get_all_legal_moves(white_turn)
	# Проверяем мат или пат.
	if moves.is_empty():
		if is_king_in_check(white_turn):
			if white_turn == bot_is_white:
				return -MATE_SCORE
			else:
				return MATE_SCORE

		return 0
	# Получаем лучший ход из таблицы транспозиций.
	var tt_move: Dictionary = {}

	if tt_entry.has("best_move"):
		tt_move = deserialize_search_move(tt_entry["best_move"])
	
	# Сначала перемещаем ход из таблицы транспозиций в начало.
	if not tt_move.is_empty():
		for i in range(moves.size()):
			if is_same_search_move(moves[i], tt_move):
				var best_tt_move: Dictionary = moves[i]
				moves.remove_at(i)
				moves.push_front(best_tt_move)
				break

	# Сортируем остальные ходы по оценке.
	var sort_start: int = 1 if (
		not moves.is_empty()
		and not tt_move.is_empty()
		and is_same_search_move(moves[0], tt_move)
	) else 0

	if moves.size() - sort_start > 1:
		var scored_moves: Array[Dictionary] = []

		# Один раз вычисляем оценку каждого хода.
		for i in range(sort_start, moves.size()):
			var move: Dictionary = moves[i]

			scored_moves.append({
				"move": move,
				"score": get_move_order_score(move)
			})

		# Сортируем по заранее вычисленным оценкам.
		scored_moves.sort_custom(func(a, b):
			return a["score"] > b["score"]
		)

		# Возвращаем ходы в исходный массив.
		for i in range(scored_moves.size()):
			moves[sort_start + i] = scored_moves[i]["move"]
	
	# Бот стремится увеличить оценку, игрок — уменьшить.
	var maximizing := white_turn == bot_is_white

	var best_score: int

	if maximizing:
		best_score = -MATE_SCORE * 2
	else:
		best_score = MATE_SCORE * 2
	
	var best_move: Dictionary = {}
	var searched_moves: int = 0

	for move in moves:
		var snapshot := create_search_move_snapshot(move)
		apply_search_move(move)
		var score: int
		if searched_moves == 0:
			score = minimax_score(depth - 1, alpha, beta)
		else:
			# Principal Variation Search: последующие ходы сначала
			# проверяются узким окном в один пункт.
			if maximizing:
				score = minimax_score(
					depth - 1,
					alpha,
					mini(beta, alpha + 1)
				)
				if score > alpha and score < beta:
					score = minimax_score(depth - 1, alpha, beta)
			else:
				score = minimax_score(
					depth - 1,
					maxi(alpha, beta - 1),
					beta
				)
				if score < beta and score > alpha:
					score = minimax_score(depth - 1, alpha, beta)
		searched_moves += 1
		undo_search_move(snapshot)

		if maximizing:
			if score > best_score:
				best_score = score
				best_move = move

			alpha = maxi(alpha, best_score)
		else:
			if score < best_score:
				best_score = score
				best_move = move

			beta = mini(beta, best_score)

		# Альфа-бета-отсечение.
		if beta <= alpha:
			break
	
	# Определяем тип результата поиска.
	var tt_flag: int = TT_EXACT

	if best_score <= original_alpha:
		tt_flag = TT_UPPERBOUND
	elif best_score >= original_beta:
		tt_flag = TT_LOWERBOUND

	# Сохраняем результат поиска в таблицу.
	store_transposition_entry(
		position_key,
		depth,
		best_score,
		tt_flag,
		best_move
	)
	
	return best_score


func find_best_move(is_white: bool) -> Dictionary:
	var best_move: Dictionary = {}
	var best_score := -MATE_SCORE * 2
	var alpha := -MATE_SCORE * 2
	var beta := MATE_SCORE * 2

	var original_snapshot := create_position_snapshot()

	white_turn = is_white
	current_zobrist_hash = calculate_zobrist_hash()

	var root_position_key := get_transposition_key()

	var moves := get_all_legal_moves(is_white)

	var previous_best_move: Dictionary = {}
	var iteration_move_scores: Dictionary = {}

	moves.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return get_move_order_score(a) > get_move_order_score(b)
	)

	for current_depth in range(1, BOT_SEARCH_DEPTH + 1):
		iteration_move_scores.clear()

		if not previous_best_move.is_empty():
			for i in range(moves.size()):
				if is_same_search_move(moves[i], previous_best_move):
					if i > 0:
						var first_move: Dictionary = moves[0]
						moves[0] = moves[i]
						moves[i] = first_move
					break

		var iteration_best_move: Dictionary = {}
		var iteration_best_moves: Array[Dictionary] = []
		var iteration_best_score := -MATE_SCORE * 2

		alpha = -MATE_SCORE * 2
		beta = MATE_SCORE * 2

		var searched_root_moves: int = 0

		for move in moves:
			var snapshot := create_search_move_snapshot(move)

			apply_search_move(move)

			var score: int

			if searched_root_moves == 0:
				score = minimax_score(
					current_depth - 1,
					alpha,
					beta
				)
			else:
				score = minimax_score(
					current_depth - 1,
					alpha,
					mini(beta, alpha + 1)
				)

				if score > alpha and score < beta:
					score = minimax_score(
						current_depth - 1,
						alpha,
						beta
					)

			searched_root_moves += 1

			undo_search_move(snapshot)

			# Полностью оцениваем ход, если его результат
			# потенциально может оказаться лучшим.
			if searched_root_moves > 1 and score >= iteration_best_score:
				var exact_snapshot := create_search_move_snapshot(move)

				apply_search_move(move)

				score = minimax_score(
					current_depth - 1,
					-MATE_SCORE * 2,
					MATE_SCORE * 2
				)

				undo_search_move(exact_snapshot)

			if score > iteration_best_score:
				iteration_best_score = score
				iteration_best_moves.clear()
				iteration_best_moves.append(move)

			elif score == iteration_best_score:
				iteration_best_moves.append(move)

			iteration_move_scores[
				serialize_search_move(move)
			] = score

			alpha = maxi(alpha, iteration_best_score)

				# По умолчанию выбираем лучший ход.
		if not iteration_best_moves.is_empty():
			iteration_best_move = iteration_best_moves[0]

		# Случайность действует только на первых двух ходах бота.
		if bot_move_count < 2:
			var candidate_moves: Array[Dictionary] = []

			for move in moves:
				var move_key: Dictionary = serialize_search_move(move)

				var move_score: int = iteration_move_scores.get(
					move_key,
					-MATE_SCORE * 2
				)

				if iteration_best_score - move_score <= RANDOM_MOVE_TOLERANCE:
					candidate_moves.append(move)

			if not candidate_moves.is_empty():
				var random_index := randi_range(
					0,
					candidate_moves.size() - 1
				)

				iteration_best_move = candidate_moves[random_index]
	
		best_move = iteration_best_move
		best_score = iteration_best_score
		previous_best_move = best_move
	
	restore_position_snapshot(original_snapshot)

	current_zobrist_hash = calculate_zobrist_hash()

	if not best_move.is_empty():
		store_transposition_entry(
			root_position_key,
			BOT_SEARCH_DEPTH,
			best_score,
			TT_EXACT,
			best_move
		)
	
	if not best_move.is_empty():
		bot_move_count += 1
	
	return best_move


# Преобразует ход в координаты, не сохраняя ссылки на кнопки.
func serialize_search_move(move: Dictionary) -> Dictionary:
	if move.is_empty():
		return {}

	var from_cell: Button = move["from"]
	var to_cell: Button = move["to"]

	var result := {
		"from_row": int(from_cell.name.get_slice("_", 1)),
		"from_col": int(from_cell.name.get_slice("_", 2)),
		"to_row": int(to_cell.name.get_slice("_", 1)),
		"to_col": int(to_cell.name.get_slice("_", 2))
	}

	if move.has("promotion"):
		result["promotion"] = move["promotion"]

	return result


# Восстанавливает ход с использованием актуальных клеток доски.
func deserialize_search_move(move: Dictionary) -> Dictionary:
	if move.is_empty():
		return {}

	var from_cell := get_cell_at(
		move["from_row"],
		move["from_col"]
	)

	var to_cell := get_cell_at(
		move["to_row"],
		move["to_col"]
	)

	var result := {
		"from": from_cell,
		"to": to_cell
	}

	if move.has("promotion"):
		result["promotion"] = move["promotion"]

	return result


func is_same_search_move(move_a: Dictionary, move_b: Dictionary) -> bool:
	if move_b.is_empty():
		return false

	return (
		move_a["from"] == move_b["from"]
		and move_a["to"] == move_b["to"]
		and move_a.get("promotion", "") == move_b.get("promotion", "")
	)


func get_move_order_score(move: Dictionary) -> int:
	var score: int = 0

	var from_cell: Button = move["from"]
	var to_cell: Button = move["to"]

	var moving_piece := get_piece_in_cell(from_cell)
	var target_piece := get_piece_in_cell(to_cell)

	if moving_piece == null:
		return score

	# Рокировка в Chess960 использует исходную клетку ладьи как код хода,
	# поэтому не должна оцениваться как взятие собственной ладьи.
	var castle_side := get_castling_side_for_move(from_cell, to_cell, is_white_piece(moving_piece))
	if moving_piece.get_meta("piece_type", "") == "Король" and castle_side != -1:
		score += 50
		return score

	# Приоритет взятия фигур.
	if target_piece != null:
		var attacker_type: String = moving_piece.get_meta("piece_type", "")
		var victim_type: String = target_piece.get_meta("piece_type", "")

		var attacker_value: int = PIECE_VALUES.get(attacker_type, 0)
		var victim_value: int = PIECE_VALUES.get(victim_type, 0)

		score += 10 * victim_value - attacker_value
	# Учитываем взятие на проходе.
	elif moving_piece.get_meta("piece_type", "") == "Пешка":
		var from_row: int = from_cell.get_meta("row", 0)
		var to_row: int = to_cell.get_meta("row", 0)
		var to_col: int = to_cell.get_meta("column", 0)

		if (
			from_row != to_row
			and en_passant_target != Vector2i(-1, -1)
			and Vector2i(to_row, to_col) == en_passant_target
		):
			score += 9 * PIECE_VALUES["Пешка"]

	# Приоритет превращения пешки.
	if move.has("promotion"):
		var promotion_type: String = move["promotion"]
		score += PIECE_VALUES.get(promotion_type, 0)

	return score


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
	position_parts.append("wkstart:" + str(white_king_start_column))
	position_parts.append("wqrook:" + str(white_queenside_rook_column))
	position_parts.append("wkrook:" + str(white_kingside_rook_column))
	position_parts.append("bkstart:" + str(black_king_start_column))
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


func make_bot_move() -> void:
	var bot_generation := board_generation
	# Защита от запуска поиска не в очередь бота.
	if white_turn != bot_is_white:
		return

	# Даём Godot один кадр на обновление интерфейса перед синхронным поиском.
	await get_tree().process_frame
	if bot_generation != board_generation:
		return

	quiescence_nodes = 0
	tt_hits = 0
	tt_cutoffs = 0
	
	var search_start_time: int = Time.get_ticks_msec()
	
	# Ищем лучший ход.
	var best_move := find_best_move(bot_is_white)
	var search_time: int = Time.get_ticks_msec() - search_start_time
	
	print("Время поиска хода: ", search_time, " мс")
	print("Quiescence nodes: ", quiescence_nodes)
	
	if best_move.is_empty():
		return

	var from_cell: Button = best_move["from"]
	var to_cell: Button = best_move["to"]

	# Выполняем найденный ход и дожидаемся его анимации.
	await move_piece(from_cell, to_cell)
	if bot_generation != board_generation:
		return
	if not is_instance_valid(from_cell) or not is_instance_valid(to_cell):
		return

	# Если бот выбрал превращение пешки,
	# выполняем его автоматически.
	if best_move.has("promotion"):
		var promotion_type: String = best_move["promotion"]
		var color_suffix := "_Б" if bot_is_white else "_Ч"

		var piece := get_piece_in_cell(to_cell)

		if piece != null:
			piece.animation = promotion_type + color_suffix
			# Обновляем не только внешний вид, но и тип фигуры в метаданных.
			# Иначе логика ходов продолжает считать превращённую фигуру пешкой.
			piece.set_meta("piece_type", promotion_type)
			piece.set_meta("is_white", bot_is_white)
			piece.frame = 0
			piece.stop()

		promotion_pending_piece = null
		promotion_pending_cell = null
		promotion_popup.hide()

		white_turn = not white_turn

		if register_position():
			finish_game("Ничья! Троекратное повторение позиции")
			return

		update_game_state()

# Плавно перемещает фигуру между центрами клеток.
# Функция ожидает завершения Tween, поэтому поиск следующего хода
# не блокирует отображение анимации предыдущего хода.
func animate_piece_move(
	piece: AnimatedSprite2D,
	from_cell: Button,
	to_cell: Button
) -> void:
	if piece == null or from_cell == null or to_cell == null:
		return

	var start_position: Vector2 = from_cell.global_position + from_cell.size / 2.0
	var target_position: Vector2 = to_cell.size / 2.0

	piece.position = start_position - to_cell.global_position

	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(piece, "position", target_position, 0.22)
	await tween.finished


func set_cell_piece(
	cell: Button,
	piece: AnimatedSprite2D
) -> void:
	if piece == null:
		cell.set_meta("piece", false)
	else:
		cell.set_meta("piece", piece)

## Карточка бота: подпись "chess-<сложность>" и спрайт (по теме и сложности).
func setup_opponent_card() -> void:
	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	opponent_card.show_bot("chess", GameSession.selected_difficulty)
 
 
## Режим партии для истории в профиле (в профиле переводится по ключам MODE_CLASSIC, MODE_CHESS960).
func get_stats_mode() -> String:
	return "chess960" if is_chess960 else "classic"
 
 
## Единая точка окончания партии: показывает результат, блокирует доску и
## записывает итог в профиль (один раз за партию).
##   winner — "white", "black" или "draw"
func finish_game(result_text: String, winner: String = "draw") -> void:
	if stats_recorded:
		return
	stats_recorded = true
	if result_text.begins_with("Мат!"):
		AudioManager.play("checkmate")
	elif result_text.begins_with("Пат!"):
		AudioManager.play("stalemate")
	else:
		AudioManager.play("game_end")

	status_label.text = result_text
	set_board_enabled(false)

	# Выдаём достижение один раз и после завершения текущего вызова.
	if result_text.begins_with("Мат!") and (winner == "white" or winner == "black"):
		GameData.call_deferred("try_unlock_rook_checkmate", board, winner == "white")

	var player_is_white: bool = not bot_is_white
	var outcome := "draw"
	if winner == "white" or winner == "black":
		outcome = "win" if (winner == "white") == player_is_white else "loss"
	PlayerStats.record_game("chess", get_stats_mode(), "bot", outcome, GameSession.selected_difficulty)

	# Достижения выдаются только за победу игрока над ботом.
	if outcome == "win":
		var variant_prefix := "chess_fischer" if is_chess960 else "chess_classic"
		var difficulty_suffix := str(GameSession.selected_difficulty)
		var achievement_id := "%s_%s_win" % [variant_prefix, difficulty_suffix]
		GameData.unlock_achievement(achievement_id)
 
 
