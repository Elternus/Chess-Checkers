class_name BossChessBoard
extends RefCounted
## Лёгкая модель доски для боссфайта «Теневой Орден» (без нод и кнопок).
## Клетка — число 0..63: sq = row * 8 + col. row 0 — верх (сторона Ордена),
## row 7 — низ (игрок, белые). Фигура — число (см. константы ниже).
## Ход — одно число (см. make_move / mv_from / mv_to / mv_kind / mv_promo).
##
## Особенности режима: нет шахов и матов (срубается и король), у Ордена особые
## фигуры, у короля игрока — «ход как потерянная фигура» и дробовик.

# ---- Фигуры игрока (белые) ----
const EMPTY := 0
const PAWN := 1
const KNIGHT := 2
const BISHOP := 3
const ROOK := 4
const QUEEN := 5
const KING := 6
# ---- Фигуры Ордена (чёрные) ----
const MAGISTER := 11    # Магистр: король, но шаг 1 или 2 (без прыжка)
const BANNERMAN := 12   # Знаменосец: ровно 2 клетки, перепрыгивает
const CHEVALIER := 13   # Рыцарь: ладья + шаг по диагонали на 1
const COMMANDER := 14   # Командор: слон + шаг по прямой на 1
const HAWK := 15        # Ястреб: прыжок на 2 или 3 клетки по 8 направлениям
const TURCOPOLE := 16   # Туркопол: ходит по диагонали вперёд, рубит прямо вперёд

# ---- Виды хода ----
const K_NORMAL := 0
const K_CASTLE_K := 1   # короткая рокировка игрока
const K_CASTLE_Q := 2   # длинная рокировка игрока
const K_LOST := 3       # король ходит как последняя потерянная фигура
const K_SHOT := 4       # выстрел из дробовика (король остаётся на месте)

# ---- Результат партии ----
const ONGOING := 0
const PLAYER_WIN := 1
const ORDER_WIN := 2
const DRAW_RETREAT := 3   # «Теневой орден отступил»

const AMMO_MAX := 2
const SHOT_RANGE := 2
const FIFTY_MOVE_PLIES := 100

const KNIGHT_OFFSETS: Array[Vector2i] = [
	Vector2i(-2, -1), Vector2i(-2, 1), Vector2i(-1, -2), Vector2i(-1, 2),
	Vector2i(1, -2), Vector2i(1, 2), Vector2i(2, -1), Vector2i(2, 1)
]
const ORTH: Array[Vector2i] = [
	Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)
]
const DIAG: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)
]
const ALL8: Array[Vector2i] = [
	Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1),
	Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)
]

var cells: PackedInt32Array = PackedInt32Array()
var white_to_move: bool = true

# Рокировка есть только у игрока.
var king_moved: bool = false
var rook_left_moved: bool = false    # ладья a1 (клетка 56)
var rook_right_moved: bool = false   # ладья h1 (клетка 63)

## Последняя потерянная фигура игрока (0 — нет). Король может один раз сходить как она.
var last_lost: int = 0
var ammo: int = AMMO_MAX
var halfmove: int = 0


# ------------------------------------------------------------------ ходы как числа

static func make_move(from: int, to: int, kind: int = K_NORMAL, promo: int = 0) -> int:
	return from | (to << 6) | (kind << 12) | (promo << 16)

static func mv_from(m: int) -> int:
	return m & 63

static func mv_to(m: int) -> int:
	return (m >> 6) & 63

static func mv_kind(m: int) -> int:
	return (m >> 12) & 15

static func mv_promo(m: int) -> int:
	return (m >> 16) & 63

static func is_player_piece(p: int) -> bool:
	return p > 0 and p < 10

static func is_order_piece(p: int) -> bool:
	return p >= 11

static func is_main_piece(p: int) -> bool:
	return p == MAGISTER or p == BANNERMAN


# ------------------------------------------------------------------ настройка

func setup_initial() -> void:
	cells = PackedInt32Array()
	cells.resize(64)
	var order_row: Array[int] = [CHEVALIER, HAWK, COMMANDER, BANNERMAN, MAGISTER, COMMANDER, HAWK, CHEVALIER]
	var player_row: Array[int] = [ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK]
	for col in 8:
		cells[col] = order_row[col]
		cells[8 + col] = TURCOPOLE
		cells[48 + col] = PAWN
		cells[56 + col] = player_row[col]
	white_to_move = true
	king_moved = false
	rook_left_moved = false
	rook_right_moved = false
	last_lost = 0
	ammo = AMMO_MAX
	halfmove = 0


func clone() -> BossChessBoard:
	var b := BossChessBoard.new()
	b.cells = cells.duplicate()
	b.white_to_move = white_to_move
	b.king_moved = king_moved
	b.rook_left_moved = rook_left_moved
	b.rook_right_moved = rook_right_moved
	b.last_lost = last_lost
	b.ammo = ammo
	b.halfmove = halfmove
	return b


func find_piece(piece: int) -> int:
	for sq in 64:
		if cells[sq] == piece:
			return sq
	return -1


# ------------------------------------------------------------------ генерация ходов

## Все ходы стороны. Шахов нет, поэтому ходы «псевдолегальны» — других и не бывает.
## Для игрока (white = true) сюда входят рокировка и ходы короля «как потерянная фигура».
## Выстрелы дробовика не входят — см. shot_moves().
func generate_moves(white: bool) -> Array[int]:
	var moves: Array[int] = []
	for sq in 64:
		var p := cells[sq]
		if p == EMPTY:
			continue
		if white != is_player_piece(p):
			continue
		_gen_by_type(sq, p, white, moves)
	if white:
		_gen_castles(moves)
		_gen_lost_moves(moves)
	return moves


func _gen_by_type(sq: int, type: int, white: bool, moves: Array[int]) -> void:
	var r := sq >> 3
	var c := sq & 7
	match type:
		PAWN:
			_gen_pawn(sq, r, c, moves)
		KNIGHT:
			for off in KNIGHT_OFFSETS:
				_try(sq, r + off.x, c + off.y, white, moves)
		BISHOP:
			_slide(sq, r, c, DIAG, white, moves)
		ROOK:
			_slide(sq, r, c, ORTH, white, moves)
		QUEEN:
			_slide(sq, r, c, ALL8, white, moves)
		KING:
			for d in ALL8:
				_try(sq, r + d.x, c + d.y, white, moves)
		MAGISTER:
			for d in ALL8:
				_try(sq, r + d.x, c + d.y, white, moves)
				# На 2 клетки — только если промежуточная клетка свободна.
				var mr: int = r + d.x
				var mc: int = c + d.y
				if _inside(mr, mc) and cells[mr * 8 + mc] == EMPTY:
					_try(sq, r + 2 * d.x, c + 2 * d.y, white, moves)
		BANNERMAN:
			# Ровно 2 клетки, только по 4 недиагональным направлениям (прыгает).
			for d in ORTH:
				_try(sq, r + 2 * d.x, c + 2 * d.y, white, moves)
		CHEVALIER:
			_slide(sq, r, c, ORTH, white, moves)
			for d in DIAG:
				_try(sq, r + d.x, c + d.y, white, moves)
		COMMANDER:
			_slide(sq, r, c, DIAG, white, moves)
			for d in ORTH:
				_try(sq, r + d.x, c + d.y, white, moves)
		HAWK:
			# Прямо — на 2 или 3 клетки, по диагонали — только на 2 (прыгает).
			for d in ORTH:
				_try(sq, r + 2 * d.x, c + 2 * d.y, white, moves)
				_try(sq, r + 3 * d.x, c + 3 * d.y, white, moves)
			for d in DIAG:
				_try(sq, r + 2 * d.x, c + 2 * d.y, white, moves)
		TURCOPOLE:
			# Идёт по диагонали вперёд (вниз) на пустую клетку, рубит прямо вперёд.
			for dc in [-1, 1]:
				_try(sq, r + 1, c + dc, false, moves, true, false)
				# Первый ход (со стартового ряда): по диагонали на 2 клетки,
				# промежуточная клетка должна быть свободна, рубить так нельзя.
				if r == 1 and _inside(r + 1, c + dc) and cells[(r + 1) * 8 + c + dc] == EMPTY:
					_try(sq, r + 2, c + 2 * dc, false, moves, true, false)
			_try(sq, r + 1, c, false, moves, false, true)


func _gen_pawn(sq: int, r: int, c: int, moves: Array[int]) -> void:
	_try(sq, r - 1, c, true, moves, true, false)
	if r == 6 and cells[sq - 8] == EMPTY:
		_try(sq, r - 2, c, true, moves, true, false)
	for dc in [-1, 1]:
		_try(sq, r - 1, c + dc, true, moves, false, true)


func _gen_castles(moves: Array[int]) -> void:
	if king_moved or cells[60] != KING:
		return
	if not rook_right_moved and cells[63] == ROOK and cells[61] == EMPTY and cells[62] == EMPTY:
		moves.append(make_move(60, 62, K_CASTLE_K))
	if not rook_left_moved and cells[56] == ROOK and cells[57] == EMPTY and cells[58] == EMPTY and cells[59] == EMPTY:
		moves.append(make_move(60, 58, K_CASTLE_Q))


## Ход короля «как потерянная фигура». Обычные шаги короля на 1 клетку сюда не
## попадают (они и так доступны и потерянную фигуру не тратят).
func _gen_lost_moves(moves: Array[int]) -> void:
	if last_lost == EMPTY or last_lost == KING:
		return
	var ksq := find_piece(KING)
	if ksq == -1:
		return
	var kr := ksq >> 3
	var kc := ksq & 7
	var tmp: Array[int] = []
	if last_lost == PAWN:
		# Пешка: на 2 клетки вперёд (через пустую клетку), можно срубить на конце хода.
		if kr >= 1 and cells[ksq - 8] == EMPTY:
			_try(ksq, kr - 2, kc, true, tmp)
	else:
		_gen_by_type(ksq, last_lost, true, tmp)
	for m in tmp:
		var to := mv_to(m)
		var dr: int = absi((to >> 3) - kr)
		var dc: int = absi((to & 7) - kc)
		if maxi(dr, dc) <= 1:
			continue
		moves.append(make_move(ksq, to, K_LOST))


## Клетки врагов, в которые король может выстрелить из дробовика
## (8 направлений, до SHOT_RANGE клеток, первая же фигура на пути блокирует).
func shot_targets() -> Array[int]:
	var result: Array[int] = []
	if ammo <= 0:
		return result
	var ksq := find_piece(KING)
	if ksq == -1:
		return result
	var kr := ksq >> 3
	var kc := ksq & 7
	for d in ALL8:
		for dist in range(1, SHOT_RANGE + 1):
			var r: int = kr + d.x * dist
			var c: int = kc + d.y * dist
			if not _inside(r, c):
				break
			var p := cells[r * 8 + c]
			if p == EMPTY:
				continue
			if is_order_piece(p):
				result.append(r * 8 + c)
			break
	return result


func shot_moves() -> Array[int]:
	var result: Array[int] = []
	var ksq := find_piece(KING)
	for target in shot_targets():
		result.append(make_move(ksq, target, K_SHOT))
	return result


func _inside(r: int, c: int) -> bool:
	return r >= 0 and r < 8 and c >= 0 and c < 8


## Пробует добавить ход на клетку (r, c).
func _try(sq: int, r: int, c: int, white: bool, moves: Array[int],
		empty_ok: bool = true, capture_ok: bool = true) -> void:
	if not _inside(r, c):
		return
	var to := r * 8 + c
	var target := cells[to]
	if target == EMPTY:
		if not empty_ok:
			return
	else:
		if not capture_ok or is_player_piece(target) == white:
			return
	_add(moves, sq, to)


func _slide(sq: int, r: int, c: int, dirs: Array[Vector2i], white: bool, moves: Array[int]) -> void:
	for d in dirs:
		var rr: int = r + d.x
		var cc: int = c + d.y
		while _inside(rr, cc):
			var to := rr * 8 + cc
			var target := cells[to]
			if target == EMPTY:
				_add(moves, sq, to)
			else:
				if is_player_piece(target) != white:
					_add(moves, sq, to)
				break
			rr += d.x
			cc += d.y


## Добавляет ход; при превращении добавляет все варианты.
func _add(moves: Array[int], from: int, to: int) -> void:
	var p := cells[from]
	var to_row := to >> 3
	if p == PAWN and to_row == 0:
		for promo in [QUEEN, ROOK, BISHOP, KNIGHT]:
			moves.append(make_move(from, to, K_NORMAL, promo))
	elif p == TURCOPOLE and to_row == 7:
		moves.append(make_move(from, to, K_NORMAL, CHEVALIER))
		moves.append(make_move(from, to, K_NORMAL, COMMANDER))
	else:
		moves.append(make_move(from, to))


# ------------------------------------------------------------------ выполнение хода

func apply(move: int) -> void:
	var from := mv_from(move)
	var to := mv_to(move)
	var kind := mv_kind(move)
	var promo := mv_promo(move)
	var p := cells[from]

	match kind:
		K_SHOT:
			cells[to] = EMPTY
			ammo -= 1
			halfmove = 0
		K_CASTLE_K:
			cells[60] = EMPTY
			cells[62] = KING
			cells[63] = EMPTY
			cells[61] = ROOK
			king_moved = true
			rook_right_moved = true
			halfmove += 1
		K_CASTLE_Q:
			cells[60] = EMPTY
			cells[58] = KING
			cells[56] = EMPTY
			cells[59] = ROOK
			king_moved = true
			rook_left_moved = true
			halfmove += 1
		_:
			var captured := cells[to]
			cells[to] = promo if promo != 0 else p
			cells[from] = EMPTY

			if captured != EMPTY:
				halfmove = 0
				if is_player_piece(captured):
					last_lost = captured
					if to == 56:
						rook_left_moved = true
					elif to == 63:
						rook_right_moved = true
			elif p == PAWN or p == TURCOPOLE:
				halfmove = 0
			else:
				halfmove += 1

			if p == KING:
				king_moved = true
			elif p == ROOK:
				if from == 56:
					rook_left_moved = true
				elif from == 63:
					rook_right_moved = true

			# Ход «как потерянная фигура» тратит её (новой потери от этого хода нет).
			if kind == K_LOST:
				last_lost = EMPTY

	white_to_move = not white_to_move


# ------------------------------------------------------------------ итог партии

## Быстрая проверка без генерации ходов: король пал / главные фигуры срублены.
func quick_result() -> int:
	var has_king := false
	var main_count := 0
	for sq in 64:
		var p := cells[sq]
		if p == KING:
			has_king = true
		elif is_main_piece(p):
			main_count += 1
	if not has_king:
		return ORDER_WIN
	if main_count == 0:
		return PLAYER_WIN
	return ONGOING


## Полная проверка итога партии.
func result() -> int:
	var q := quick_result()
	if q != ONGOING:
		return q
	if halfmove >= FIFTY_MOVE_PLIES:
		return DRAW_RETREAT

	# Остался один король против одной главной фигуры — довести партию до конца
	# нечем (если у короля нет ни патронов, ни «потерянной» фигуры).
	var player_count := 0
	var order_count := 0
	for sq in 64:
		var p := cells[sq]
		if p == EMPTY:
			continue
		if is_player_piece(p):
			player_count += 1
		else:
			order_count += 1
	if player_count == 1 and order_count == 1 and ammo == 0 and last_lost == EMPTY:
		return DRAW_RETREAT

	if generate_moves(white_to_move).is_empty():
		return ORDER_WIN if white_to_move else PLAYER_WIN
	return ONGOING


# ------------------------------------------------------------------ туман войны

## Сколько главных фигур Ордена (Магистр, Знаменосец) ещё на доске.
func main_count() -> int:
	var n := 0
	for sq in 64:
		if is_main_piece(cells[sq]):
			n += 1
	return n


## Клетки, которые «видит» сторона: свои фигуры и все клетки, на которые смотрят
## её фигуры (скользящие — до первой фигуры включительно, у пешек ещё и клетки
## хода вперёд). Король игрока при наличии патронов видит ещё и зону выстрела.
## Возвращает 64 значения: 1 — клетка видна, 0 — скрыта туманом.
func visible_squares(white: bool) -> PackedByteArray:
	var vis := PackedByteArray()
	vis.resize(64)
	for sq in 64:
		var p := cells[sq]
		if p == EMPTY or white != is_player_piece(p):
			continue
		vis[sq] = 1
		_mark_sight(sq, p, vis)
	return vis


func _mark(vis: PackedByteArray, r: int, c: int) -> void:
	if _inside(r, c):
		vis[r * 8 + c] = 1


## Луч до первой фигуры включительно (не дальше max_dist клеток).
func _mark_ray(vis: PackedByteArray, r: int, c: int, dirs: Array[Vector2i], max_dist: int = 8) -> void:
	for d in dirs:
		var rr: int = r + d.x
		var cc: int = c + d.y
		var dist := 1
		while _inside(rr, cc) and dist <= max_dist:
			vis[rr * 8 + cc] = 1
			if cells[rr * 8 + cc] != EMPTY:
				break
			rr += d.x
			cc += d.y
			dist += 1


func _mark_sight(sq: int, p: int, vis: PackedByteArray) -> void:
	var r := sq >> 3
	var c := sq & 7
	match p:
		PAWN:
			_mark(vis, r - 1, c)
			if r == 6 and cells[sq - 8] == EMPTY:
				_mark(vis, r - 2, c)
			_mark(vis, r - 1, c - 1)
			_mark(vis, r - 1, c + 1)
		KNIGHT:
			for off in KNIGHT_OFFSETS:
				_mark(vis, r + off.x, c + off.y)
		BISHOP:
			_mark_ray(vis, r, c, DIAG)
		ROOK:
			_mark_ray(vis, r, c, ORTH)
		QUEEN:
			_mark_ray(vis, r, c, ALL8)
		KING:
			for d in ALL8:
				_mark(vis, r + d.x, c + d.y)
			if ammo > 0:
				_mark_ray(vis, r, c, ALL8, SHOT_RANGE)
		MAGISTER:
			for d in ALL8:
				_mark(vis, r + d.x, c + d.y)
				if _inside(r + d.x, c + d.y) and cells[(r + d.x) * 8 + c + d.y] == EMPTY:
					_mark(vis, r + 2 * d.x, c + 2 * d.y)
		BANNERMAN:
			for d in ORTH:
				_mark(vis, r + 2 * d.x, c + 2 * d.y)
		CHEVALIER:
			_mark_ray(vis, r, c, ORTH)
			for d in DIAG:
				_mark(vis, r + d.x, c + d.y)
		COMMANDER:
			_mark_ray(vis, r, c, DIAG)
			for d in ORTH:
				_mark(vis, r + d.x, c + d.y)
		HAWK:
			for d in ORTH:
				_mark(vis, r + 2 * d.x, c + 2 * d.y)
				_mark(vis, r + 3 * d.x, c + 3 * d.y)
			for d in DIAG:
				_mark(vis, r + 2 * d.x, c + 2 * d.y)
		TURCOPOLE:
			_mark(vis, r + 1, c)
			for dc in [-1, 1]:
				_mark(vis, r + 1, c + dc)
				if r == 1 and _inside(r + 1, c + dc) and cells[(r + 1) * 8 + c + dc] == EMPTY:
					_mark(vis, r + 2, c + 2 * dc)
