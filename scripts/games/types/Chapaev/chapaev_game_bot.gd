class_name ChapaevGameBot
extends ChapaevGame
## «Чапаев» против бота (classic и competitive). Наследует всю игру от ChapaevGame
## (физика, правила, серия раундов) и добавляет бота, карточку соперника
## и анимацию выбора первого хода.
##
## GameSession:
##   selected_variant — "competitive" | иначе classic
##   selected_difficulty — "easy" | "normal" | "hard"
##   selected_color — цвет ИГРОКА: "white" | "black" | "random"
##   selected_checkers_first_move — "host" (первым ходит игрок) | "client" (бот)
##                                  | "random" | "nope" (первые белые)
##
## Как думает бот: перебирает возможные удары (шашка → цель → смещение прицела → сила),
## каждый прогоняет в собственной быстрой симуляции (те же круги, торможение и отскок),
## оценивает итог (сколько выбито, сколько потеряно, остаётся ли ход, кто ближе к краю)
## и выбирает лучший. Сложность задаёт время на размышление, допуск при выборе
## и погрешность самого удара.

@export_group("Соперник")
@export var opponent_rect: TextureRect   # спрайт бота 100x100
@export var opponent_label: Label        # название бота

@export_group("Анимация выбора первого хода")
@export var start_animation: AnimatedSprite2D
@export var animation_panel: Panel
@export var start_animation_white_first: String = "white_first"
@export var start_animation_black_first: String = "black_first"
@export var start_animation_hold_time: float = 0.6
@export var start_animation_hide_after: bool = true

@export_group("Бот")
## Сколько секунд бот «оттягивает» шашку перед ударом (показывает пунктир).
@export var bot_aim_time: float = 0.5
@export_group("")

# time_ms — время на поиск, tolerance — допуск оценки при выборе среди почти равных ударов,
# aim_error_deg / power_error — погрешность самого удара (как «дрогнувшая рука»).
const DIFFICULTY: Dictionary = {
	"easy": {"time_ms": 150, "tolerance": 80.0, "aim_error_deg": 16.0, "power_error": 0.20},
	"normal": {"time_ms": 600, "tolerance": 25.0, "aim_error_deg": 8.0, "power_error": 0.08},
	"hard": {"time_ms": 1400, "tolerance": 6.0, "aim_error_deg": 1.0, "power_error": 0.02},
}

const SIM_DT: float = 1.0 / 60.0
const SIM_MAX_STEPS: int = 300      # до 5 секунд движения
const SIM_STOP_SPEED: float = 8.0   # как stop_speed у ChapaevPiece
const SLICE_MS: int = 8             # столько мс считаем подряд, потом отдаём кадр интерфейсу

var opponent_card: OpponentCard = null
var difficulty: String = "normal"
var bot_is_white: bool = false
var bot_thinking: bool = false
var intro_enabled: bool = true     # анимация только при "random" и "nope"
var intro_playing: bool = false
var pending_intro: bool = false
var first_launch: bool = true
var competitive_series_without_losses: bool = true


func _ready() -> void:
	randomize()
	difficulty = str(GameSession.selected_difficulty).to_lower()
	if not DIFFICULTY.has(difficulty):
		difficulty = "normal"

	var first_move: String = str(GameSession.selected_checkers_first_move).to_lower()
	intro_enabled = not (first_move == "host" or first_move == "client")

	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	opponent_card.show_bot("chapaev", GameSession.selected_difficulty)

	if start_animation != null:
		start_animation.hide()
	if animation_panel != null:
		animation_panel.hide()

	super._ready()


# ---------------------------------------------------------------- крючки базового класса

func new_game() -> void:
	if intro_playing:
		return  # рестарт во время анимации игнорируем
	competitive_series_without_losses = true
	super.new_game()


## Цвета и первый ход выбираются заново при каждой новой партии/серии.
func prepare_series() -> void:
	match str(GameSession.selected_color).to_lower():
		"white":
			bot_is_white = false
		"black":
			bot_is_white = true
		_:
			bot_is_white = randf() < 0.5

	white_at_bottom = not bot_is_white   # игрок всегда снизу
	first_is_white = resolve_first_color()
	bot_thinking = false

	# Анимация — только при запуске сцены, при рестарте без неё.
	pending_intro = first_launch and intro_enabled
	first_launch = false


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


func start_round() -> void:
	if not pending_intro:
		super.start_round()
		return

	pending_intro = false
	var current_generation: int = generation
	intro_playing = true
	super.start_round()
	status_label.text = "Определяем, кто\nходит первым..."

	await play_start_animation(first_is_white)
	if current_generation != generation or not is_inside_tree():
		return
	intro_playing = false
	update_status()
	on_turn_ready()


func is_human_turn() -> bool:
	return not intro_playing and not bot_thinking and white_turn != bot_is_white


func on_turn_ready() -> void:
	if intro_playing or state != State.WAITING:
		return
	if white_turn == bot_is_white:
		call_deferred("bot_move")


func build_status_text() -> String:
	var text: String = super.build_status_text()
	if white_turn == bot_is_white:
		text += "\nБот думает..."
	else:
		text += "\nВаш ход"
	return text


## Итог партии (classic) или всей серии (competitive) — в профиль игрока.
## Для режимов в профиле нужны ключи локализации MODE_CLASSIC и MODE_COMPETITIVE.
func on_round_resolved(
	white_before_flips: int,
	black_before_flips: int,
	white_after_flips: int,
	black_after_flips: int
) -> void:
	var player_is_white := not bot_is_white
	var player_before := white_before_flips if player_is_white else black_before_flips
	var enemy_before := black_before_flips if player_is_white else white_before_flips
	var player_after := white_after_flips if player_is_white else black_after_flips
	var enemy_after := black_after_flips if player_is_white else white_after_flips

	# Игрок уже не имел шашек до переворота; единственная оставшаяся
	# шашка противника перевернулась и стала шашкой игрока.
	if player_before == 0 and enemy_before == 1 and player_after == 1 and enemy_after == 0:
		GameData.unlock_achievement("chapaev_last_flip_win")

	# Поражение в любом раунде лишает серию условия «без проигрышных раундов».
	if is_competitive and player_after == 0 and enemy_after > 0:
		competitive_series_without_losses = false


func on_match_finished(winner: String) -> void:
	var player_is_white: bool = not bot_is_white
	var outcome: String = "draw"
	if winner == "white" or winner == "black":
		outcome = "win" if (winner == "white") == player_is_white else "loss"
	var mode: String = "competitive" if is_competitive else "classic"
	PlayerStats.record_game("chapaev", mode, "bot", outcome, GameSession.selected_difficulty)
	
	if outcome == "win":
		var variant_prefix := "chapaev_classic" if mode == "classic" else "chapaev_competitive"
		var difficulty_suffix := str(GameSession.selected_difficulty)
		var achievement_id := "%s_%s_win" % [variant_prefix, difficulty_suffix]
		GameData.unlock_achievement(achievement_id)
		if is_competitive and competitive_series_without_losses:
			GameData.unlock_achievement("chapaev_competitive_undefeated")
			if difficulty == "hard":
				GameData.unlock_achievement("chapaev_competitive_hard_undefeated")


# ---------------------------------------------------------------- анимация первого хода

func play_start_animation(white_first: bool) -> void:
	if start_animation == null or animation_panel == null:
		return

	var animation_name: String = start_animation_white_first if white_first else start_animation_black_first
	var frames := start_animation.sprite_frames
	if frames == null or not frames.has_animation(animation_name):
		push_warning("ChapaevGameBot: у start_animation нет анимации '%s'." % animation_name)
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


# ---------------------------------------------------------------- ход бота

func bot_move() -> void:
	var current_generation: int = generation
	if state != State.WAITING or bot_thinking or intro_playing:
		return
	if white_turn != bot_is_white:
		return

	bot_thinking = true
	update_status()

	# Кадр на обновление интерфейса перед расчётом.
	await get_tree().process_frame
	if current_generation != generation or not is_inside_tree():
		return

	var started: int = Time.get_ticks_msec()
	var shot: Dictionary = await find_best_shot(current_generation)
	if current_generation != generation or not is_inside_tree():
		return
	print("Бот (чапаев): удар найден за ", Time.get_ticks_msec() - started, " мс")

	if shot.is_empty():
		# Запасной вариант: простой тап любой своей шашкой.
		bot_thinking = false
		for p in pieces:
			if p.is_white == bot_is_white:
				launch_piece(p, Vector2.ZERO)
				return
		return

	var piece: ChapaevPiece = shot["piece"]
	var direction: Vector2 = shot["dir"]
	var speed: float = shot["speed"]

	# «Дрогнувшая рука»: чем слабее бот, тем больше погрешность.
	var config: Dictionary = DIFFICULTY[difficulty]
	var angle_error: float = deg_to_rad(randf_range(-1.0, 1.0) * float(config["aim_error_deg"]))
	var power_error: float = float(config["power_error"])
	direction = direction.rotated(angle_error)
	speed = clampf(speed * (1.0 + randf_range(-power_error, power_error)), 40.0, max_launch_speed)

	var pull: Vector2 = -direction * (speed / max_launch_speed) * max_pull
	await show_bot_aim(piece, pull)
	if current_generation != generation or not is_inside_tree() or not is_instance_valid(piece):
		return

	hide_aim()
	bot_thinking = false
	launch_piece(piece, pull)


## Пунктир «оттягивается» от шашки, как будто бот целится.
func show_bot_aim(piece: ChapaevPiece, pull: Vector2) -> void:
	aim_from = piece.position
	aim_to = piece.position
	aim_canvas.visible = true
	aim_canvas.queue_redraw()

	var tween := create_tween()
	tween.tween_method(_set_bot_aim.bind(pull), 0.0, 1.0, bot_aim_time)
	await tween.finished
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.15).timeout


func _set_bot_aim(progress: float, pull: Vector2) -> void:
	aim_to = aim_from + pull * progress
	aim_canvas.queue_redraw()


# ---------------------------------------------------------------- поиск удара

## Возвращает {"piece", "dir", "speed"} или {} (если ничего не нашлось).
func find_best_shot(current_generation: int) -> Dictionary:
	var config: Dictionary = DIFFICULTY[difficulty]
	var count: int = pieces.size()

	var base_pos := PackedVector2Array()
	base_pos.resize(count)
	var white_flags := PackedByteArray()
	white_flags.resize(count)
	for i in range(count):
		base_pos[i] = pieces[i].position
		white_flags[i] = 1 if pieces[i].is_white else 0

	var candidates: Array[Dictionary] = build_candidates(base_pos, white_flags)
	if candidates.is_empty():
		return {}

	var deadline: int = Time.get_ticks_msec() + int(config["time_ms"])
	var slice_start: int = Time.get_ticks_msec()
	var scores: Array[float] = []
	var best_score: float = -INF

	for candidate in candidates:
		var score: float = evaluate_candidate(candidate, base_pos, white_flags)
		scores.append(score)
		best_score = maxf(best_score, score)

		var now: int = Time.get_ticks_msec()
		if now >= deadline:
			break
		if now - slice_start >= SLICE_MS:
			await get_tree().process_frame
			if current_generation != generation or not is_inside_tree():
				return {}
			slice_start = Time.get_ticks_msec()

	# Случайный выбор среди ударов, почти равных по оценке.
	var tolerance: float = float(config["tolerance"])
	var pool: Array[Dictionary] = []
	for i in range(scores.size()):
		if scores[i] >= best_score - tolerance:
			pool.append(candidates[i])

	var chosen: Dictionary = pool[randi_range(0, pool.size() - 1)]
	return {
		"piece": pieces[int(chosen["index"])],
		"dir": chosen["dir"],
		"speed": chosen["speed"],
	}


## Кандидаты: своя шашка → чужая шашка, прицел в центр и чуть левее/правее, три силы.
## Сначала идут самые перспективные (цель у края), чтобы при нехватке времени
## бот успел проверить лучшее.
func build_candidates(pos: PackedVector2Array, flags: PackedByteArray) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var count: int = pos.size()

	for i in range(count):
		if (flags[i] == 1) != bot_is_white:
			continue  # не моя шашка
		for j in range(count):
			if (flags[j] == 1) == bot_is_white:
				continue  # не цель
			var to_target: Vector2 = pos[j] - pos[i]
			var distance: float = to_target.length()
			if distance < 1.0:
				continue

			var side := Vector2(-to_target.y, to_target.x) / distance
			var need: float = sqrt(2.0 * friction_decel * distance)  # скорость, чтобы доехать
			var priority: float = edge_danger(pos[j]) * 2.0 - distance / FIELD_SIZE
			var speeds: Array[float] = [need * 1.1 + 60.0, need * 1.5 + 120.0, max_launch_speed]

			for offset in [-0.6, 0.0, 0.6]:
				var direction: Vector2 = (to_target + side * float(offset) * piece_diameter).normalized()
				var previous_speed: float = -1000.0
				for raw_speed in speeds:
					var speed: float = clampf(raw_speed, 60.0, max_launch_speed)
					if absf(speed - previous_speed) < 1.0:
						continue
					previous_speed = speed
					list.append({
						"index": i,
						"dir": direction,
						"speed": speed,
						"priority": priority - absf(float(offset)) * 0.3 + randf() * 0.4,
					})

	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["priority"]) > float(b["priority"])
	)
	return list


func evaluate_candidate(candidate: Dictionary, base_pos: PackedVector2Array,
		flags: PackedByteArray) -> float:
	var count: int = base_pos.size()
	var pos: PackedVector2Array = base_pos.duplicate()
	var vel := PackedVector2Array()
	vel.resize(count)
	var alive := PackedByteArray()
	alive.resize(count)
	alive.fill(1)

	vel[int(candidate["index"])] = (candidate["dir"] as Vector2) * float(candidate["speed"])
	simulate(pos, vel, alive)
	return score_outcome(pos, alive, flags)


## Упрощённая копия физики игры: круги одинаковой массы, постоянное торможение,
## упругий отскок, вылет за поле. Переворот не учитывается (он случаен).
func simulate(pos: PackedVector2Array, vel: PackedVector2Array, alive: PackedByteArray) -> void:
	var count: int = pos.size()
	var diameter: float = piece_diameter
	var diameter_squared: float = diameter * diameter
	# Godot складывает упругость двух тел (и ограничивает единицей), поэтому
	# при одинаковых материалах реальный отскок — удвоенный restitution.
	var bounce: float = clampf(restitution * 2.0, 0.0, 1.0)
	var field := Rect2(Vector2.ZERO, Vector2(FIELD_SIZE, FIELD_SIZE))

	for step in range(SIM_MAX_STEPS):
		var any_moving: bool = false

		# Движение и торможение.
		for i in range(count):
			if alive[i] == 0:
				continue
			var velocity: Vector2 = vel[i]
			if velocity == Vector2.ZERO:
				continue
			any_moving = true
			pos[i] += velocity * SIM_DT
			if not field.has_point(pos[i]):
				alive[i] = 0
				vel[i] = Vector2.ZERO
				continue
			var speed: float = velocity.length()
			var new_speed: float = speed - friction_decel * SIM_DT
			if new_speed < SIM_STOP_SPEED:
				vel[i] = Vector2.ZERO
			else:
				vel[i] = velocity * (new_speed / speed)

		if not any_moving:
			break

		# Столкновения: хотя бы одна из шашек пары должна двигаться.
		for i in range(count):
			if alive[i] == 0 or vel[i] == Vector2.ZERO:
				continue
			for j in range(count):
				if j == i or alive[j] == 0:
					continue
				if j < i and vel[j] != Vector2.ZERO:
					continue  # пара уже обработана, когда i и j были наоборот
				var delta: Vector2 = pos[j] - pos[i]
				var distance_squared: float = delta.length_squared()
				if distance_squared >= diameter_squared or distance_squared < 0.0001:
					continue
				var distance: float = sqrt(distance_squared)
				var normal: Vector2 = delta / distance
				var closing: float = (vel[i] - vel[j]).dot(normal)
				if closing > 0.0:
					var impulse: float = closing * (1.0 + bounce) * 0.5
					vel[i] -= normal * impulse
					vel[j] += normal * impulse
				var push: float = (diameter - distance) * 0.5
				pos[i] -= normal * push
				pos[j] += normal * push


func score_outcome(pos: PackedVector2Array, alive: PackedByteArray, flags: PackedByteArray) -> float:
	var knocked: int = 0
	var lost: int = 0
	var own_left: int = 0
	var enemy_left: int = 0
	var danger: float = 0.0   # + если чужие шашки у края, − если свои

	for k in range(pos.size()):
		var mine: bool = (flags[k] == 1) == bot_is_white
		if alive[k] == 0:
			if mine:
				lost += 1
			else:
				knocked += 1
		elif mine:
			own_left += 1
			danger -= edge_danger(pos[k])
		else:
			enemy_left += 1
			danger += edge_danger(pos[k])

	var score: float = knocked * 100.0 - lost * 150.0 + danger * 20.0
	if knocked > 0 and lost == 0:
		score += 40.0   # ход остаётся у бота
	if enemy_left == 0 and own_left > 0:
		score += 10000.0
	elif own_left == 0 and enemy_left > 0:
		score -= 10000.0
	return score


## 0 — шашка далеко от края, 1 — на самом краю.
func edge_danger(point: Vector2) -> float:
	var distance_to_edge: float = minf(
		minf(point.x, FIELD_SIZE - point.x),
		minf(point.y, FIELD_SIZE - point.y)
	)
	return clampf(1.0 - distance_to_edge / 90.0, 0.0, 1.0)
