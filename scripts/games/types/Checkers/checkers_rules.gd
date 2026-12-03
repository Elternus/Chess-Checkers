class_name CheckersRules
extends RefCounted
## Чистая логика шашек без узлов сцены: русские и английские, обычные и поддавки.
## Используется всеми тремя скриптами (одно устройство, сеть, бот).
##
## Поле — массив из 64 чисел, индекс = row * 8 + column (row 0 — верх экрана):
##   0 пусто, 1 белая шашка, 2 белая дамка, -1 чёрная шашка, -2 чёрная дамка.
## Белые стоят снизу (строки 5-7) и ходят вверх (row уменьшается).
##
## Ход — Dictionary:
##   "from":     int        — клетка, откуда ходит шашка
##   "path":     Array[int] — клетки приземления по порядку (при простом ходе одна)
##   "captured": Array[int] — клетки побитых шашек; captured[i] побита прыжком в path[i]

const SIZE: int = 8
## Ничья, если столько полуходов подряд нет взятий и ходов простых шашек.
const QUIET_PLIES_LIMIT: int = 80
const DIRS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(-1, 1),
	Vector2i(1, -1), Vector2i(1, 1)
]

var flying_kings: bool = true            # русские: дамка ходит и бьёт на любое расстояние
var men_capture_backward: bool = true    # русские: простые шашки бьют и назад
var promotion_ends_turn: bool = false    # английские: превращение во время боя завершает ход
var giveaway: bool = false               # поддавки: выигрывает тот, кто потерял все шашки / остался без ходов

var board: Array[int] = []
var white_to_move: bool = true
var quiet_plies: int = 0


func _init() -> void:
	board.resize(SIZE * SIZE)
	board.fill(0)


## variant: "russian" или "english".
func configure(variant: String, is_giveaway: bool) -> void:
	giveaway = is_giveaway
	if variant == "english":
		flying_kings = false
		men_capture_backward = false
		promotion_ends_turn = true
	else:
		flying_kings = true
		men_capture_backward = true
		promotion_ends_turn = false


func reset() -> void:
	board.fill(0)
	for row in range(3):
		for column in range(SIZE):
			if (row + column) % 2 == 1:
				board[row * SIZE + column] = -1
	for row in range(5, 8):
		for column in range(SIZE):
			if (row + column) % 2 == 1:
				board[row * SIZE + column] = 1
	white_to_move = true
	quiet_plies = 0


# ---------------------------------------------------------------- координаты

static func row_of(index: int) -> int:
	return index >> 3


static func col_of(index: int) -> int:
	return index & 7


static func inside(row: int, column: int) -> bool:
	return row >= 0 and row < SIZE and column >= 0 and column < SIZE


## Имя клетки в обычной нотации: левая нижняя — a1.
static func square_name(index: int) -> String:
	return char(97 + col_of(index)) + str(SIZE - row_of(index))


## "c3-d4" для простого хода, "c3:e5:g7" для боя.
static func move_to_string(move: Dictionary) -> String:
	var captured: Array = move["captured"]
	var separator: String = ":" if not captured.is_empty() else "-"
	var parts := PackedStringArray()
	parts.append(square_name(int(move["from"])))
	for square in move["path"]:
		parts.append(square_name(int(square)))
	return separator.join(parts)


## Ищет среди допустимых ходов тот, чья запись совпала со строкой (для сети и бота).
static func find_move_by_string(text: String, legal: Array[Dictionary]) -> Dictionary:
	for move in legal:
		if move_to_string(move) == text:
			return move
	return {}


# ---------------------------------------------------------------- генерация ходов

## Все допустимые ходы стороны. Если есть взятие — только взятия (бить обязательно,
## в том числе в поддавках). Правила большинства нет: можно выбрать любую серию.
func get_legal_moves(for_white: bool = white_to_move) -> Array[Dictionary]:
	var captures: Array[Dictionary] = []
	for i in range(board.size()):
		var value: int = board[i]
		if value != 0 and (value > 0) == for_white:
			_gen_captures(i, captures)
	if not captures.is_empty():
		return captures

	var simple: Array[Dictionary] = []
	for i in range(board.size()):
		var value: int = board[i]
		if value != 0 and (value > 0) == for_white:
			_gen_simple(i, simple)
	return simple


func _gen_simple(origin: int, out: Array[Dictionary]) -> void:
	var value: int = board[origin]
	var is_king: bool = absi(value) == 2
	var forward: int = -1 if value > 0 else 1
	var row: int = row_of(origin)
	var column: int = col_of(origin)

	for direction in DIRS:
		if not is_king and direction.x != forward:
			continue
		var next_row: int = row + direction.x
		var next_column: int = column + direction.y
		while inside(next_row, next_column) and board[next_row * SIZE + next_column] == 0:
			out.append({
				"from": origin,
				"path": [next_row * SIZE + next_column],
				"captured": []
			})
			if not (is_king and flying_kings):
				break
			next_row += direction.x
			next_column += direction.y


func _gen_captures(origin: int, out: Array[Dictionary]) -> void:
	var piece: int = board[origin]
	# Убираем шашку с исходной клетки на время поиска: она может пройти через неё снова.
	board[origin] = 0
	_capture_dfs(origin, origin, piece, [], [], out)
	board[origin] = piece


func _capture_dfs(origin: int, position: int, piece: int, captured: Array, path: Array, out: Array[Dictionary]) -> void:
	var options: Array = _jump_options(position, piece, captured)
	if options.is_empty():
		if not captured.is_empty():
			out.append({
				"from": origin,
				"path": path.duplicate(),
				"captured": captured.duplicate()
			})
		return

	for option in options:
		var enemy: int = option["enemy"]
		var landings: Array = option["landings"]
		var new_captured: Array = captured.duplicate()
		new_captured.append(enemy)

		# Летающая дамка обязана приземлиться на клетку, с которой можно бить дальше,
		# если такая клетка есть.
		var chosen: Array = landings
		if landings.size() > 1:
			var continuing: Array = []
			for landing in landings:
				if not _jump_options(landing, piece, new_captured).is_empty():
					continuing.append(landing)
			if not continuing.is_empty():
				chosen = continuing

		for landing in chosen:
			var new_path: Array = path.duplicate()
			new_path.append(landing)
			var new_piece: int = piece
			if absi(piece) == 1 and row_of(landing) == (0 if piece > 0 else SIZE - 1):
				if promotion_ends_turn:
					out.append({
						"from": origin,
						"path": new_path,
						"captured": new_captured
					})
					continue
				new_piece = piece * 2  # русские: стала дамкой и бьёт дальше как дамка
			_capture_dfs(origin, landing, new_piece, new_captured, new_path, out)


## Возможные прыжки с клетки: [{"enemy": клетка, "landings": [клетки]}].
## Побитые в этой серии шашки остаются на поле и мешают (нельзя бить дважды).
func _jump_options(position: int, piece: int, captured: Array) -> Array:
	var result: Array = []
	var is_king: bool = absi(piece) == 2
	var forward: int = -1 if piece > 0 else 1
	var row: int = row_of(position)
	var column: int = col_of(position)

	for direction in DIRS:
		if not is_king and not men_capture_backward and direction.x != forward:
			continue

		if is_king and flying_kings:
			var scan_row: int = row + direction.x
			var scan_column: int = column + direction.y
			while inside(scan_row, scan_column) and board[scan_row * SIZE + scan_column] == 0:
				scan_row += direction.x
				scan_column += direction.y
			if not inside(scan_row, scan_column):
				continue
			var enemy: int = scan_row * SIZE + scan_column
			var enemy_value: int = board[enemy]
			if (enemy_value > 0) == (piece > 0) or captured.has(enemy):
				continue
			var landings: Array = []
			var land_row: int = scan_row + direction.x
			var land_column: int = scan_column + direction.y
			while inside(land_row, land_column) and board[land_row * SIZE + land_column] == 0:
				landings.append(land_row * SIZE + land_column)
				land_row += direction.x
				land_column += direction.y
			if not landings.is_empty():
				result.append({"enemy": enemy, "landings": landings})
		else:
			var middle_row: int = row + direction.x
			var middle_column: int = column + direction.y
			var land_row: int = row + direction.x * 2
			var land_column: int = column + direction.y * 2
			if not inside(middle_row, middle_column) or not inside(land_row, land_column):
				continue
			var middle: int = middle_row * SIZE + middle_column
			var middle_value: int = board[middle]
			if middle_value == 0 or (middle_value > 0) == (piece > 0) or captured.has(middle):
				continue
			if board[land_row * SIZE + land_column] != 0:
				continue
			result.append({"enemy": middle, "landings": [land_row * SIZE + land_column]})
	return result


# ---------------------------------------------------------------- применение хода

## Выполняет ход и возвращает запись для undo_move (понадобится боту).
func apply_move(move: Dictionary) -> Dictionary:
	var origin: int = move["from"]
	var path: Array = move["path"]
	var captured: Array = move["captured"]
	var destination: int = path.back()
	var piece: int = board[origin]

	var captured_values: Array = []
	for square in captured:
		captured_values.append(board[square])
		board[square] = 0
	board[origin] = 0

	# Простая шашка, побывавшая на последней горизонтали (в том числе посреди боя), становится дамкой.
	var promoted: bool = false
	if absi(piece) == 1:
		var last_row: int = 0 if piece > 0 else SIZE - 1
		for square in path:
			if row_of(int(square)) == last_row:
				promoted = true
				break
	board[destination] = piece * 2 if promoted else piece

	var undo := {
		"from": origin,
		"to": destination,
		"piece": piece,
		"captured": captured.duplicate(),
		"captured_values": captured_values,
		"promoted": promoted,
		"quiet_plies": quiet_plies,
		"white_to_move": white_to_move
	}

	if absi(piece) == 1 or not captured.is_empty():
		quiet_plies = 0
	else:
		quiet_plies += 1
	white_to_move = not white_to_move
	return undo


func undo_move(undo: Dictionary) -> void:
	board[int(undo["to"])] = 0
	board[int(undo["from"])] = int(undo["piece"])
	var captured: Array = undo["captured"]
	var values: Array = undo["captured_values"]
	for i in range(captured.size()):
		board[int(captured[i])] = int(values[i])
	quiet_plies = int(undo["quiet_plies"])
	white_to_move = bool(undo["white_to_move"])


# ---------------------------------------------------------------- состояние партии

## Результат для стороны, которая должна ходить: "" — игра идёт,
## "white" / "black" — победитель, "draw" — ничья по правилу тихих ходов.
## Нет ходов (или нет шашек): в обычной игре сторона проигрывает, в поддавках — выигрывает.
func evaluate(legal: Array[Dictionary]) -> String:
	if legal.is_empty():
		var winner_is_white: bool = white_to_move if giveaway else not white_to_move
		return "white" if winner_is_white else "black"
	if quiet_plies >= QUIET_PLIES_LIMIT:
		return "draw"
	return ""


## Строка для подсчёта повторений позиции (поле + чей ход).
func position_key() -> String:
	var key := PackedStringArray()
	for value in board:
		key.append(str(value))
	key.append("w" if white_to_move else "b")
	return ",".join(key)


func count_pieces(is_white: bool) -> int:
	var total: int = 0
	for value in board:
		if value != 0 and (value > 0) == is_white:
			total += 1
	return total
