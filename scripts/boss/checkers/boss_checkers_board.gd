class_name BossCheckersBoard
extends RefCounted
## Лёгкая модель доски для боссфайта «Железный легион» (русские шашки + особые фигуры).
## Поле — массив из 64 чисел, индекс = row * 8 + column (row 0 — верх, сторона Легиона).
## Игрок (белые) стоит внизу и ходит вверх, Легион (чёрные) ходит вниз.
##
## Ход — Dictionary:
##   "from": int, "path": Array[int] (клетки приземления), "captured": Array[int],
##   "final": int (фигура после хода, с учётом превращения), "order": String (необязательно).
## Побитые шашки убираются только после завершения хода (турецкий удар), по русским правилам
## обязательно бить, но не обязательно бить максимальное число.

const SIZE := 8
const EMPTY := 0
# ---- Игрок (белые) ----
const MAN := 1
const KING := 2
# ---- Легион (чёрные) ----
const LEGIONARY := -1      # Легионер: обычная шашка
const LEGION_KING := -2    # Легионер_Д: дамка Легиона
const SHIELD := -3         # Щитоносец: нельзя срубить прыжком вверх (спереди)
const CENTURION := -4      # Центурион: дамка, которая ходит на 1 клетку
const BALLISTA := -5       # Баллиста: неподвижна, метит шашки игрока
const BANNER := -6         # Знамя: соседние шашки Легиона неуязвимы

# ---- Результат партии ----
const ONGOING := 0
const PLAYER_WIN := 1
const LEGION_WIN := 2
const BANNER_BREAKTHROUGH := 3   # Знамя дошло до конца поля
const DRAW := 4

const DIRS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)
]

# ---- Настройки (задаются из сцены, см. configure) ----
var start_reserve: int = 6
var ballista_interval: int = 6
var ballista_interval_phase2: int = 3
var spawn_interval: int = 4
var spawn_interval_phase2: int = 2
var bastion_turns: int = 2
## Ничья, если столько ходов каждой стороны подряд нет взятий и ходов простых шашек.
var quiet_moves_limit: int = 15
## Ничья в «мёртвой» позиции (нет простых шашек ни у кого, резерв пуст): полуходов без взятий.
var dead_position_quiet_plies: int = 10

# ---- Состояние ----
var cells: PackedInt32Array = PackedInt32Array()
var bastion: PackedInt32Array = PackedInt32Array()   # сколько ходов Легиона клетка ещё неуязвима
var white_to_move: bool = true
var breach: bool = false          # приказ «Пробой»: в этот ход можно рубить Щитоносца в лоб
var phase2: bool = false
var reserve: int = 6
var legion_turns: int = 0         # сколько ходов Легиона уже начато
var marked_sq: int = -1           # клетка, отмеченная Баллистой (-1 — нет)
var quiet_plies: int = 0


func configure(settings: Dictionary) -> void:
	start_reserve = int(settings.get("start_reserve", start_reserve))
	ballista_interval = int(settings.get("ballista_interval", ballista_interval))
	ballista_interval_phase2 = int(settings.get("ballista_interval_phase2", ballista_interval_phase2))
	spawn_interval = int(settings.get("spawn_interval", spawn_interval))
	spawn_interval_phase2 = int(settings.get("spawn_interval_phase2", spawn_interval_phase2))
	bastion_turns = int(settings.get("bastion_turns", bastion_turns))
	quiet_moves_limit = int(settings.get("quiet_moves_limit", quiet_moves_limit))
	dead_position_quiet_plies = int(settings.get("dead_position_quiet_plies", dead_position_quiet_plies))


func setup_initial() -> void:
	cells = PackedInt32Array()
	cells.resize(64)
	bastion = PackedInt32Array()
	bastion.resize(64)
	# Легион (тёмные клетки рядов 0-2).
	cells[1] = LEGIONARY
	cells[3] = CENTURION
	cells[5] = LEGIONARY
	cells[7] = CENTURION
	cells[8] = LEGIONARY
	cells[10] = BALLISTA
	cells[12] = BANNER
	cells[14] = LEGIONARY
	cells[17] = SHIELD
	cells[19] = LEGIONARY
	cells[21] = SHIELD
	cells[23] = LEGIONARY
	# Игрок.
	for row in range(5, 8):
		for column in range(SIZE):
			if (row + column) % 2 == 1:
				cells[row * SIZE + column] = MAN
	white_to_move = true
	breach = false
	phase2 = false
	reserve = start_reserve
	legion_turns = 0
	marked_sq = -1
	quiet_plies = 0


func clone() -> BossCheckersBoard:
	var b := BossCheckersBoard.new()
	b.start_reserve = start_reserve
	b.ballista_interval = ballista_interval
	b.ballista_interval_phase2 = ballista_interval_phase2
	b.spawn_interval = spawn_interval
	b.spawn_interval_phase2 = spawn_interval_phase2
	b.bastion_turns = bastion_turns
	b.quiet_moves_limit = quiet_moves_limit
	b.dead_position_quiet_plies = dead_position_quiet_plies
	b.cells = cells.duplicate()
	b.bastion = bastion.duplicate()
	b.white_to_move = white_to_move
	b.breach = breach
	b.phase2 = phase2
	b.reserve = reserve
	b.legion_turns = legion_turns
	b.marked_sq = marked_sq
	b.quiet_plies = quiet_plies
	return b


# ------------------------------------------------------------------ вспомогательное

static func row_of(index: int) -> int:
	return index >> 3


static func col_of(index: int) -> int:
	return index & 7


static func inside(row: int, column: int) -> bool:
	return row >= 0 and row < SIZE and column >= 0 and column < SIZE


static func is_flying(value: int) -> bool:
	return value == KING or value == LEGION_KING


static func is_man_like(value: int) -> bool:
	return value == MAN or value == LEGIONARY or value == SHIELD or value == BANNER


## Превращение при достижении последнего ряда (Знамя и Центурион не превращаются).
static func promoted_piece(value: int, to_row: int) -> int:
	if value == MAN and to_row == 0:
		return KING
	if (value == LEGIONARY or value == SHIELD) and to_row == SIZE - 1:
		return LEGION_KING
	return value


func has_piece(value: int) -> bool:
	for i in 64:
		if cells[i] == value:
			return true
	return false


func count_white() -> int:
	var n := 0
	for i in 64:
		if cells[i] > 0:
			n += 1
	return n


func count_legion() -> int:
	var n := 0
	for i in 64:
		if cells[i] < 0:
			n += 1
	return n


func banner_square() -> int:
	for i in 64:
		if cells[i] == BANNER:
			return i
	return -1


## Стоит ли клетка вплотную (по диагонали) к Знамени.
func _near_banner(sq: int) -> bool:
	var r := row_of(sq)
	var c := col_of(sq)
	for d in DIRS:
		var rr: int = r + d.x
		var cc: int = c + d.y
		if inside(rr, cc) and cells[rr * SIZE + cc] == BANNER:
			return true
	return false


## Защищена ли шашка Легиона Знаменем (для подсветки клетки).
func is_banner_protected(sq: int) -> bool:
	var v := cells[sq]
	return v < 0 and v != BANNER and _near_banner(sq)


## Нельзя ли срубить фигуру на клетке sq. dir_row — направление прыжка по строкам
## (-1 — прыжок вверх, то есть удар по Щитоносцу спереди).
func _protected(sq: int, attacker_white: bool, dir_row: int) -> bool:
	var v := cells[sq]
	if attacker_white:
		if v == SHIELD and dir_row == -1 and not breach:
			return true
		if v != BANNER and _near_banner(sq):
			return true
		return false
	return bastion[sq] > 0


# ------------------------------------------------------------------ генерация ходов

## Допустимые ходы стороны. Если есть взятие — только взятия.
func get_legal_moves(for_white: bool) -> Array[Dictionary]:
	var captures: Array[Dictionary] = []
	for i in 64:
		var v := cells[i]
		if v != EMPTY and v != BALLISTA and (v > 0) == for_white:
			_gen_captures(i, captures)
	if not captures.is_empty():
		return captures

	var simple: Array[Dictionary] = []
	for i in 64:
		var v := cells[i]
		if v != EMPTY and v != BALLISTA and (v > 0) == for_white:
			_gen_simple(i, simple)
	return simple


## Приказ «Рывок»: шашка игрока ходит на 2 клетки по диагонали вперёд через пустую клетку.
func get_rush_moves() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in 64:
		if cells[i] != MAN:
			continue
		var r := row_of(i)
		var c := col_of(i)
		for dc in [-1, 1]:
			var mr: int = r - 1
			var mc: int = c + dc
			var tr: int = r - 2
			var tc: int = c + 2 * dc
			if not inside(tr, tc):
				continue
			if cells[mr * SIZE + mc] != EMPTY or cells[tr * SIZE + tc] != EMPTY:
				continue
			result.append({
				"from": i,
				"path": [tr * SIZE + tc],
				"captured": [],
				"final": promoted_piece(MAN, tr),
				"order": "rush"
			})
	return result


func _gen_simple(origin: int, out: Array[Dictionary]) -> void:
	var v := cells[origin]
	var row := row_of(origin)
	var column := col_of(origin)

	if is_flying(v):
		for d in DIRS:
			var r: int = row + d.x
			var c: int = column + d.y
			while inside(r, c) and cells[r * SIZE + c] == EMPTY:
				out.append({"from": origin, "path": [r * SIZE + c], "captured": [], "final": v})
				r += d.x
				c += d.y
	elif v == CENTURION:
		for d in DIRS:
			var r: int = row + d.x
			var c: int = column + d.y
			if inside(r, c) and cells[r * SIZE + c] == EMPTY:
				out.append({"from": origin, "path": [r * SIZE + c], "captured": [], "final": v})
	else:
		var forward: int = -1 if v > 0 else 1
		for dc in [-1, 1]:
			var r: int = row + forward
			var c: int = column + dc
			if inside(r, c) and cells[r * SIZE + c] == EMPTY:
				out.append({
					"from": origin,
					"path": [r * SIZE + c],
					"captured": [],
					"final": promoted_piece(v, r)
				})


func _gen_captures(origin: int, out: Array[Dictionary]) -> void:
	var piece := cells[origin]
	# Убираем шашку с исходной клетки на время поиска: она может пройти через неё снова.
	cells[origin] = EMPTY
	_capture_dfs(origin, origin, piece, [], [], out)
	cells[origin] = piece


func _capture_dfs(origin: int, position: int, piece: int, captured: Array, path: Array, out: Array[Dictionary]) -> void:
	var options := _jump_options(position, piece, captured)
	if options.is_empty():
		if not captured.is_empty():
			out.append({
				"from": origin,
				"path": path.duplicate(),
				"captured": captured.duplicate(),
				"final": piece
			})
		return

	for option in options:
		var enemy: int = option["enemy"]
		var landings: Array = option["landings"]
		var new_captured: Array = captured.duplicate()
		new_captured.append(enemy)

		# Летающая дамка обязана приземлиться на клетку, с которой можно бить дальше.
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
			# Шашка, достигшая последнего ряда посреди боя, становится дамкой и бьёт дальше.
			var new_piece := promoted_piece(piece, row_of(int(landing)))
			_capture_dfs(origin, int(landing), new_piece, new_captured, new_path, out)


## Возможные прыжки с клетки: [{"enemy": клетка, "landings": [клетки]}].
func _jump_options(position: int, piece: int, captured: Array) -> Array:
	var result: Array = []
	var attacker_white: bool = piece > 0
	var flying := is_flying(piece)
	var row := row_of(position)
	var column := col_of(position)

	for d in DIRS:
		if flying:
			var sr: int = row + d.x
			var sc: int = column + d.y
			while inside(sr, sc) and cells[sr * SIZE + sc] == EMPTY:
				sr += d.x
				sc += d.y
			if not inside(sr, sc):
				continue
			var enemy: int = sr * SIZE + sc
			var ev := cells[enemy]
			if (ev > 0) == attacker_white or captured.has(enemy):
				continue
			if _protected(enemy, attacker_white, d.x):
				continue
			var landings: Array = []
			var lr: int = sr + d.x
			var lc: int = sc + d.y
			while inside(lr, lc) and cells[lr * SIZE + lc] == EMPTY:
				landings.append(lr * SIZE + lc)
				lr += d.x
				lc += d.y
			if not landings.is_empty():
				result.append({"enemy": enemy, "landings": landings})
		else:
			var mr: int = row + d.x
			var mc: int = column + d.y
			var lr2: int = row + d.x * 2
			var lc2: int = column + d.y * 2
			if not inside(mr, mc) or not inside(lr2, lc2):
				continue
			var middle: int = mr * SIZE + mc
			var mv := cells[middle]
			if mv == EMPTY or (mv > 0) == attacker_white or captured.has(middle):
				continue
			if cells[lr2 * SIZE + lc2] != EMPTY:
				continue
			if _protected(middle, attacker_white, d.x):
				continue
			result.append({"enemy": middle, "landings": [lr2 * SIZE + lc2]})
	return result


# ------------------------------------------------------------------ применение хода

## Выполняет ход. Возвращает {"captured_count", "banner_captured", "promoted"}.
func apply_move(move: Dictionary) -> Dictionary:
	var origin: int = move["from"]
	var path: Array = move["path"]
	var captured: Array = move["captured"]
	var destination: int = path.back()
	var piece := cells[origin]

	var banner_captured := false
	for sq in captured:
		if cells[int(sq)] == BANNER:
			banner_captured = true
		cells[int(sq)] = EMPTY
		bastion[int(sq)] = 0

	cells[origin] = EMPTY
	var final: int = int(move.get("final", piece))
	cells[destination] = final

	# Бастион едет вместе с шашкой.
	if destination != origin and bastion[origin] > 0:
		bastion[destination] = bastion[origin]
		bastion[origin] = 0

	var capture := not captured.is_empty()
	if reserve > 0 or capture or is_man_like(piece):
		quiet_plies = 0
	else:
		quiet_plies += 1

	# Закончился ход Легиона: бастионы теряют один ход действия.
	if not white_to_move:
		for i in 64:
			if bastion[i] > 0:
				bastion[i] -= 1

	white_to_move = not white_to_move
	breach = false
	return {
		"captured_count": captured.size(),
		"banner_captured": banner_captured,
		"promoted": final != piece
	}


## Приказ «Бастион»: шашку нельзя срубить (и убить выстрелом) несколько ходов Легиона.
## Приказ тратит ход игрока.
func apply_bastion(sq: int) -> void:
	bastion[sq] = bastion_turns
	if reserve == 0:
		quiet_plies += 1
	white_to_move = false
	breach = false


# ------------------------------------------------------------------ Баллиста и резерв

func current_ballista_interval() -> int:
	return ballista_interval_phase2 if phase2 else ballista_interval


func current_spawn_interval() -> int:
	return spawn_interval_phase2 if phase2 else spawn_interval


## Начало хода Легиона: сначала выстрел по ранее отмеченной шашке,
## затем (по расписанию) новая метка. Возвращает события [{"type": "kill"|"mark", "sq": int}].
func begin_legion_turn(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	legion_turns += 1

	if marked_sq != -1:
		if cells[marked_sq] > 0 and bastion[marked_sq] <= 0 and has_piece(BALLISTA):
			cells[marked_sq] = EMPTY
			bastion[marked_sq] = 0
			events.append({"type": "kill", "sq": marked_sq})
		marked_sq = -1

	if has_piece(BALLISTA) and legion_turns % current_ballista_interval() == 0:
		var target := _pick_mark_target(rng)
		if target != -1:
			marked_sq = target
			events.append({"type": "mark", "sq": target})
	return events


## Конец хода Легиона: по расписанию выходит новая шашка из резерва.
func end_legion_turn(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if reserve > 0 and legion_turns % current_spawn_interval() == 0:
		var spawned := spawn_from_reserve(rng)
		if spawned != -1:
			events.append({"type": "spawn", "sq": spawned})
	return events


## Выход шашки из резерва в случайную свободную клетку ряда 0. -1, если места нет.
func spawn_from_reserve(rng: RandomNumberGenerator) -> int:
	if reserve <= 0:
		return -1
	var free: Array[int] = []
	for column in SIZE:
		if column % 2 == 1 and cells[column] == EMPTY:
			free.append(column)
	if free.is_empty():
		return -1
	var sq: int = free[rng.randi() % free.size()]
	cells[sq] = LEGIONARY
	reserve -= 1
	quiet_plies = 0
	return sq


func _pick_mark_target(rng: RandomNumberGenerator) -> int:
	var best := -1
	var best_score := -1
	for i in 64:
		var v := cells[i]
		if v <= 0 or bastion[i] > 0:
			continue
		var score: int
		if v == KING:
			score = 100
		else:
			score = (SIZE - 1 - row_of(i)) * 10
		score += rng.randi() % 5
		if score > best_score:
			best_score = score
			best = i
	return best


# ------------------------------------------------------------------ итог партии

## Результат партии. legal — допустимые ходы стороны, которая должна ходить.
func evaluate_state(legal: Array[Dictionary]) -> int:
	for column in SIZE:
		if cells[(SIZE - 1) * SIZE + column] == BANNER:
			return BANNER_BREAKTHROUGH

	var whites := count_white()
	var legion := count_legion()
	if whites == 0:
		return LEGION_WIN
	if legion == 0 and reserve == 0:
		return PLAYER_WIN

	if legal.is_empty():
		if white_to_move:
			return LEGION_WIN
		# У Легиона нет ходов, но резерв есть: на этом ходу выйдет новая шашка.
		if reserve > 0:
			return ONGOING
		return PLAYER_WIN

	if reserve == 0:
		if quiet_plies >= quiet_moves_limit * 2:
			return DRAW
		if quiet_plies >= dead_position_quiet_plies and not _has_men():
			return DRAW
	return ONGOING


func _has_men() -> bool:
	for i in 64:
		if is_man_like(cells[i]):
			return true
	return false


## Строка для подсчёта повторений позиции.
func position_key() -> String:
	var key := PackedStringArray()
	for i in 64:
		key.append(str(cells[i]) + ("b" if bastion[i] > 0 else ""))
	key.append("w" if white_to_move else "l")
	key.append(str(reserve))
	key.append(str(legion_turns % 12))
	key.append(str(marked_sq))
	return ",".join(key)
