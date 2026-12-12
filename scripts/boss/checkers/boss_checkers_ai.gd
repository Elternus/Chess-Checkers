class_name BossCheckersAI
extends RefCounted
## Бот «Железного легиона»: минимакс с альфа-бета отсечением, итеративное углубление
## до MAX_DEPTH с лимитом времени. Работает только с данными модели (без нод),
## поэтому безопасно запускается в отдельном потоке.
##
## В переборе не учитываются приказы игрока, выстрелы Баллисты и выход резерва
## (они случайны или зависят от игрока): их бот учитывает в оценке позиции приближённо.

const MAX_DEPTH := 6
const TIME_LIMIT_MS := 3800
## Ходы с оценкой не хуже лучшей на эту величину считаются равноценными (случайный выбор).
const TOLERANCE := 4
const WIN_SCORE := 1000000
const INF_SCORE := 100000000
## Сколько раз подряд можно продлевать поиск на взятиях ниже горизонта.
const MAX_EXTENSION := 6


class SearchContext extends RefCounted:
	var abort: bool = false      # можно выставить из основного потока
	var deadline: int = 0


## Выбирает ход Легиона. Возвращает {} если ходов нет.
static func pick_move(board: BossCheckersBoard, ctx: SearchContext) -> Dictionary:
	var moves := board.get_legal_moves(false)
	if moves.is_empty():
		return {}
	if moves.size() == 1:
		return moves[0]

	ctx.deadline = Time.get_ticks_msec() + TIME_LIMIT_MS
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var ordered := _order_moves(moves)
	var best_moves: Array[Dictionary] = [ordered[0]]
	var prev_best_index := -1

	for depth in range(1, MAX_DEPTH + 1):
		var root: Array[Dictionary] = ordered.duplicate()
		if prev_best_index != -1:
			var first: Dictionary = root[prev_best_index]
			root.remove_at(prev_best_index)
			root.push_front(first)

		var scores: Array[int] = []
		var iter_best := -INF_SCORE
		var best_i := 0
		var finished := true
		for i in root.size():
			var child := board.clone()
			child.apply_move(root[i])
			var alpha := -INF_SCORE if iter_best == -INF_SCORE else iter_best - TOLERANCE - 1
			var score := _search(child, depth - 1, alpha, INF_SCORE, 0, ctx)
			if ctx.abort:
				finished = false
				break
			scores.append(score)
			if score > iter_best:
				iter_best = score
				best_i = i
		if not finished:
			break  # недосчитанную глубину отбрасываем

		var candidates: Array[Dictionary] = []
		for i in scores.size():
			if scores[i] >= iter_best - TOLERANCE:
				candidates.append(root[i])
		if candidates.is_empty():
			candidates.append(root[best_i])
		best_moves = candidates
		# Лучший ход этой глубины идёт первым на следующей.
		ordered = root
		prev_best_index = best_i
		# Следующая итерация ставит root[best_i] первым; индекс считаем по порядку ordered.
		if iter_best >= WIN_SCORE:
			break

	return best_moves[rng.randi() % best_moves.size()]


static func _search(b: BossCheckersBoard, depth: int, alpha: int, beta: int, ext: int, ctx: SearchContext) -> int:
	if ctx.abort or Time.get_ticks_msec() > ctx.deadline:
		ctx.abort = true
		return 0

	# Знамя дошло до конца поля — победа Легиона.
	for column in 8:
		if b.cells[56 + column] == BossCheckersBoard.BANNER:
			return WIN_SCORE + depth

	var maximizing := not b.white_to_move
	var legal := b.get_legal_moves(b.white_to_move)
	if legal.is_empty():
		if maximizing:
			# Легион без ходов: плохо; если есть резерв, партия не потеряна.
			return -(WIN_SCORE >> 1) if b.reserve > 0 else -WIN_SCORE - depth
		return WIN_SCORE + depth
	if b.reserve == 0 and b.quiet_plies >= b.quiet_moves_limit * 2:
		return 0

	if depth <= 0:
		# Не обрываем поиск посреди взятий.
		var has_capture: bool = not (legal[0]["captured"] as Array).is_empty()
		if not has_capture or ext >= MAX_EXTENSION:
			return evaluate(b)
		depth = 0
		ext += 1
	var next_depth := depth - 1 if depth > 0 else 0

	var ordered := _order_moves(legal)
	if maximizing:
		var best := -INF_SCORE
		for m in ordered:
			var child := b.clone()
			child.apply_move(m)
			var score := _search(child, next_depth, alpha, beta, ext, ctx)
			if ctx.abort:
				return 0
			best = maxi(best, score)
			alpha = maxi(alpha, best)
			if alpha >= beta:
				break
		return best
	var best_min := INF_SCORE
	for m in ordered:
		var child2 := b.clone()
		child2.apply_move(m)
		var score2 := _search(child2, next_depth, alpha, beta, ext, ctx)
		if ctx.abort:
			return 0
		best_min = mini(best_min, score2)
		beta = mini(beta, best_min)
		if alpha >= beta:
			break
	return best_min


## Сначала взятия с наибольшим числом побитых шашек.
static func _order_moves(moves: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = moves.duplicate()
	if not (result[0]["captured"] as Array).is_empty():
		result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (a["captured"] as Array).size() > (b["captured"] as Array).size())
	return result


## Оценка с точки зрения Легиона (больше — лучше для Легиона).
static func evaluate(b: BossCheckersBoard) -> int:
	var score := 0
	for i in 64:
		var v := b.cells[i]
		if v == BossCheckersBoard.EMPTY:
			continue
		var row := i >> 3
		match v:
			BossCheckersBoard.MAN:
				score -= 100 + (7 - row) * 6
			BossCheckersBoard.KING:
				score -= 330
			BossCheckersBoard.LEGIONARY:
				score += 100 + row * 6
			BossCheckersBoard.LEGION_KING:
				score += 330
			BossCheckersBoard.SHIELD:
				score += 145 + row * 5
			BossCheckersBoard.CENTURION:
				score += 260
			BossCheckersBoard.BALLISTA:
				score += 125
			BossCheckersBoard.BANNER:
				score += 160 + row * 12
				# Близость Знамени к последнему ряду — реальная угроза победы.
				if row >= 5:
					score += (row - 4) * 45
	# Резерв — материал, который ещё выйдет на доску.
	score += b.reserve * 85
	return score
 
