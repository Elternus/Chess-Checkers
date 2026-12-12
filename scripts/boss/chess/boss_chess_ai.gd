class_name BossChessAI
extends RefCounted
## Бот Теневого Ордена: перебор с альфа-бета отсечением на модели BossChessBoard.
## Итеративное углубление до MAX_DEPTH с лимитом времени. Работает только с данными
## (без нод), поэтому безопасно запускается в отдельном потоке.
##
## Туман: бот ищет ход на «доске знаний» — своих фигурах (точно) и фигурах игрока,
## которые видит или помнит (см. chess_boss.gd, build_bot_belief). Все клетки, нужные
## для ходов Ордена, ему видны, поэтому найденный ход всегда допустим на настоящей доске.

const MAX_DEPTH := 4
const TIME_LIMIT_MS := 3800
## Ходы, чья оценка не хуже лучшей на эту величину, считаются равноценными (случайный выбор).
const TOLERANCE := 15
const WIN_SCORE := 1000000
const INF_SCORE := 100000000

const VALUES := {
	BossChessBoard.PAWN: 100,
	BossChessBoard.KNIGHT: 320,
	BossChessBoard.BISHOP: 330,
	BossChessBoard.ROOK: 500,
	BossChessBoard.QUEEN: 900,
	BossChessBoard.KING: 20000,
	BossChessBoard.MAGISTER: 6000,
	BossChessBoard.BANNERMAN: 6000,
	BossChessBoard.CHEVALIER: 600,
	BossChessBoard.COMMANDER: 550,
	BossChessBoard.HAWK: 420,
	BossChessBoard.TURCOPOLE: 110,
}


class SearchContext extends RefCounted:
	var abort: bool = false          # можно выставить из основного потока
	var deadline: int = 0
	var check_king: bool = true      # false, если короля игрока на доске знаний нет


## Выбирает ход Ордена на доске знаний. Возвращает -1, если ходов нет.
static func pick_move(belief: BossChessBoard, ctx: SearchContext) -> int:
	var moves := belief.generate_moves(false)
	if moves.is_empty():
		return -1
	ctx.check_king = belief.find_piece(BossChessBoard.KING) != -1
	ctx.deadline = Time.get_ticks_msec() + TIME_LIMIT_MS

	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var ordered := _order_moves(belief, moves)
	var best_moves: Array[int] = [ordered[0]]
	var prev_best := -1

	for depth in range(1, MAX_DEPTH + 1):
		var root: Array[int] = ordered.duplicate()
		if prev_best != -1:
			root.erase(prev_best)
			root.push_front(prev_best)

		var scores: Dictionary = {}
		var iter_best := -INF_SCORE
		var best_move := root[0]
		for m in root:
			var child := belief.clone()
			child.apply(m)
			var alpha := -INF_SCORE if iter_best == -INF_SCORE else iter_best - TOLERANCE - 1
			var score := _search(child, depth - 1, alpha, INF_SCORE, ctx)
			if ctx.abort:
				break
			scores[m] = score
			if score > iter_best:
				iter_best = score
				best_move = m
		if ctx.abort:
			break  # недосчитанную глубину отбрасываем

		var candidates: Array[int] = []
		for m in scores:
			if scores[m] >= iter_best - TOLERANCE:
				candidates.append(m)
		if candidates.is_empty():
			candidates.append(best_move)
		best_moves = candidates
		prev_best = best_move
		if iter_best >= WIN_SCORE:
			break  # победа найдена

	return best_moves[rng.randi() % best_moves.size()]


static func _terminal(b: BossChessBoard, ctx: SearchContext) -> int:
	var has_king := false
	var mains := 0
	for sq in 64:
		var p := b.cells[sq]
		if p == BossChessBoard.KING:
			has_king = true
		elif BossChessBoard.is_main_piece(p):
			mains += 1
	if mains == 0:
		return BossChessBoard.PLAYER_WIN
	if ctx.check_king and not has_king:
		return BossChessBoard.ORDER_WIN
	return BossChessBoard.ONGOING


static func _search(b: BossChessBoard, depth: int, alpha: int, beta: int, ctx: SearchContext) -> int:
	if ctx.abort or Time.get_ticks_msec() > ctx.deadline:
		ctx.abort = true
		return 0

	var t := _terminal(b, ctx)
	if t == BossChessBoard.ORDER_WIN:
		return WIN_SCORE + depth
	if t == BossChessBoard.PLAYER_WIN:
		return -WIN_SCORE - depth
	if b.halfmove >= BossChessBoard.FIFTY_MOVE_PLIES:
		return 0
	if depth <= 0:
		return evaluate(b)

	var maximizing := not b.white_to_move
	var moves: Array[int]
	if maximizing:
		moves = b.generate_moves(false)
	else:
		moves = b.generate_moves(true)
		moves.append_array(b.shot_moves())
	if moves.is_empty():
		# У стороны нет ходов — она проиграла.
		return (-WIN_SCORE - depth) if maximizing else (WIN_SCORE + depth)

	var ordered := _order_moves(b, moves)
	if maximizing:
		var best := -INF_SCORE
		for m in ordered:
			var child := b.clone()
			child.apply(m)
			var score := _search(child, depth - 1, alpha, beta, ctx)
			if ctx.abort:
				return 0
			best = maxi(best, score)
			alpha = maxi(alpha, best)
			if alpha >= beta:
				break
		return best
	else:
		var best := INF_SCORE
		for m in ordered:
			var child := b.clone()
			child.apply(m)
			var score := _search(child, depth - 1, alpha, beta, ctx)
			if ctx.abort:
				return 0
			best = mini(best, score)
			beta = mini(beta, best)
			if alpha >= beta:
				break
		return best


## Сортирует ходы: сначала самые выгодные взятия и превращения.
static func _order_moves(b: BossChessBoard, moves: Array[int]) -> Array[int]:
	var packed: Array[int] = []
	for m in moves:
		var key := 0
		var victim := b.cells[BossChessBoard.mv_to(m)]
		if victim != BossChessBoard.EMPTY:
			key = int(VALUES.get(victim, 0)) + 50
		if BossChessBoard.mv_promo(m) != 0:
			key += 800
		packed.append((key << 24) | m)
	packed.sort()
	var result: Array[int] = []
	for i in range(packed.size() - 1, -1, -1):
		result.append(packed[i] & 0xFFFFFF)
	return result


## Оценка позиции с точки зрения Ордена (больше — лучше для Ордена).
static func evaluate(b: BossChessBoard) -> int:
	var score := 0
	var king_sq := -1
	for sq in 64:
		if b.cells[sq] == BossChessBoard.KING:
			king_sq = sq
			break
	var kr := king_sq >> 3
	var kc := king_sq & 7

	for sq in 64:
		var p := b.cells[sq]
		if p == BossChessBoard.EMPTY:
			continue
		var v: int = VALUES.get(p, 0)
		if BossChessBoard.is_order_piece(p):
			score += v
			var row := sq >> 3
			if p == BossChessBoard.TURCOPOLE:
				score += row * 8
			# Охотники приближаются к королю игрока (главные фигуры держатся в тылу).
			if king_sq != -1 and not BossChessBoard.is_main_piece(p) and p != BossChessBoard.TURCOPOLE:
				var dist: int = maxi(absi(row - kr), absi((sq & 7) - kc))
				score -= dist * 4
		else:
			score -= v
	return score
