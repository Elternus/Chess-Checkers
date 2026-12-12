class_name ChapaevBoss
extends ChapaevGameBot
## Боссфайт «Алый батальон» (чапаев). Наследует игру против бота (физика, прицел,
## поиск удара ботом) и меняет правила: ходы по очереди, 5 фаз, боевой дух,
## звания, пленные, артиллерия, двойной ход бота.
##
## Файлы: boss_morale.gd (дух), boss_piece.gd (шашка), boss_phases.gd (построения),
## boss_morale_bar.gd (шкала).

const K = ChapaevBossPiece.Kind

const BATTLE_PHASES: int = 5
const PHASE_END_PAUSE: float = 2.2
const PHASE_COLOR_SECONDS: float = 3.0
## Номер мелодии из phase_music для каждой фазы (1..5).
const PHASE_MUSIC_INDEX: Array[int] = [1, 1, 1, 1, 2]

# --- Характеристики (подбирайте) ---
const PRISONER_FLIP_MULT: float = 0.55   # порог переворота пленного (меньше — переворачивается легче)
const PRISONER_LAUNCH_MULT: float = 0.7  # сила запуска пленного
const FLIP_IMMUNE_MORALE: int = 95       # с этого духа шашки босса не переворачиваются
## Дополнительная масса по званию (сложнее оттолкнуть).
const RANK_MASS: Dictionary = {
	K.GUARD: 1.0, K.LIEUTENANT: 1.15, K.MAJOR: 1.3,
	K.GENERAL: 1.5, K.LORD: 1.75, K.EMPEROR: 2.0,
}
## Прибавка духа за каждый ход бота, пока шашка на поле.
const RANK_PASSIVE: Dictionary = {
	K.LIEUTENANT: 1, K.MAJOR: 2, K.GENERAL: 3, K.LORD: 4,
}
## Потеря духа при выбывании шашки босса (вылет или переворот).
const MORALE_LOSS: Dictionary = {
	K.GUARD: 3, K.LIEUTENANT: 6, K.MAJOR: 9, K.GENERAL: 15, K.LORD: 20, K.EMPEROR: 100,
}
const MORALE_GAIN_KNOCK: int = 2          # выбита шашка игрока
const MORALE_GAIN_PASSIVE: int = 1        # за каждые 2 хода бота
## Лестница повышения звания.
const PROMOTION_LADDER: Array = [K.GUARD, K.LIEUTENANT, K.MAJOR, K.GENERAL, K.LORD]

# --- Император ---
const EMPEROR_WAVE_THRESHOLD: float = 250.0   # резкое изменение скорости, чтобы возникла волна
const EMPEROR_WAVE_RADIUS: float = 90.0
const EMPEROR_WAVE_SPEED: float = 220.0
## Штрафы бота при оценке удара, если император сам вылетит или окажется у края.
const EMPEROR_LOSS_PENALTY: float = 5000.0
const EMPEROR_EDGE_PENALTY: float = 250.0
## Во сколько раз ослабляются дополнительные удары императора.
## Отклонение угла (в градусах) при проверке надёжности удара императора.
const EMPEROR_ROBUST_DEG: float = 1.5
const EMPEROR_SPEED_FACTORS: Array[float] = [0.45, 0.6, 0.8]
const ARTILLERY_ERROR_PX_PER_DEG: float = 6.0 # погрешность метки = разброс прицела × это

@export_group("Правила")
## Сколько ударов подряд делает игрок за свой ход.
@export var player_moves_per_turn: int = 2
## Сколько шашек добавляется игроку в начале фазы, если их меньше базового числа (но не выше базового).
@export var reinforcement_count: int = 3
## Если при входе в последнюю фазу у игрока меньше шашек, чем это число...
@export var final_phase_min_pieces: int = 6
## ...на поле в случайных местах появляется столько шашек игрока.
@export var final_phase_bonus_pieces: int = 2
@export_group("Босс")
@export var boss_name: String = "Алый батальон"
@export var boss_avatar: Texture2D
## Префаб с анимациями: Гвардеец, Гвардеец_П, Лейтенант, Лейтенант_П, Майор, Майор_П,
## Генерал, Лорд-Командующий, Император, Пленный.
@export var boss_pieces_scene: PackedScene
@export_group("Боевой дух")
@export var morale_bar: ChapaevBossMoraleBar
@export var morale_icon: TextureRect
## 4 иконки по состояниям: Подавленный, Уверенный, Воодушевлённый, Несокрушимый.
@export var morale_icons: Array[Texture2D] = []
@export_group("Музыка фаз")
## 3 мелодии: [0] — фазы 1–2, [1] — фазы 3–4, [2] — фаза 5.
@export var phase_music: Array[AudioStream] = []
@export_group("Артиллерия")
## Сколько ходов (игрока и бота вместе) проходит до появления метки.
@export var artillery_period: int = 4
## Сколько ходов игрока проходит после появления метки до выстрела.
@export var artillery_player_turns: int = 2
@export var artillery_radius: float = 130.0
@export var artillery_max_speed: float = 650.0
@export var artillery_wave_color: Color = Color(1.0, 0.55, 0.2)
@export var artillery_marker_texture: Texture2D
## Сцена с AnimatedSprite2D взрыва (проигрывается один раз и удаляется).
@export var explosion_scene: PackedScene
@export var explosion_sound: AudioStream
@export_group("Повышение звания")
## Сцена с AnimatedSprite2D анимации повышения (проигрывается один раз над шашкой).
@export var promotion_scene: PackedScene
@export var promotion_sound: AudioStream
@export_group("Император")
@export var emperor_wave_color: Color = Color("#FFD23F")
@export_group("")

# --- Состояние битвы ---
var morale: BossMorale = null
var phase: int = 1
var battle_over: bool = false
var phase_transition: bool = false
var promoted_this_phase: bool = false
var bot_turns_done: int = 0
var bot_moves_left: int = 0
var player_moves_left: int = 0
var artillery_counter: int = 0
var player_turns_since_mark: int = 0
var artillery_resolving: bool = false
var artillery_marks: Array[Dictionary] = []   # {"node": ArtilleryMarker, "pos": Vector2}

var cells: Array[ColorRect] = []
var _cur_light: Color = ChapaevBossPhases.LIGHT_COLORS[0]
var _cur_dark: Color = ChapaevBossPhases.DARK_COLORS[0]
var _color_tween: Tween = null
var _emperor_prev_velocity: Vector2 = Vector2.ZERO
var _next_emperor_wave_ms: int = 0
var _music_index: int = -1
# Данные для мысленной симуляции ударов бота (заполняются перед поиском удара).
var _sim_masses: PackedFloat32Array = PackedFloat32Array()
var _sim_emperor_index: int = -1


# ---------------------------------------------------------------- метка артиллерии

class ArtilleryMarker extends Node2D:
	var radius: float = 130.0
	var texture: Texture2D = null
	var spin_speed: float = 1.6
	var _age: float = 0.0
	var _sprite: Sprite2D = null

	func _ready() -> void:
		z_index = 25
		if texture != null:
			_sprite = Sprite2D.new()
			_sprite.texture = texture
			add_child(_sprite)

	func _process(delta: float) -> void:
		_age += delta
		modulate.a = 0.75 + 0.25 * sin(_age * 6.0)
		if _sprite != null:
			_sprite.rotation += spin_speed * delta
		else:
			rotation += spin_speed * delta
		queue_redraw()

	func _draw() -> void:
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(1.0, 0.25, 0.15, 0.4), 2.0, true)
		if _sprite == null:
			var c := Color(1.0, 0.25, 0.15, 0.9)
			draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 24, c, 3.0, true)
			draw_line(Vector2(-28, 0), Vector2(28, 0), c, 3.0)
			draw_line(Vector2(0, -28), Vector2(0, 28), c, 3.0)


# ---------------------------------------------------------------- запуск

func _ready() -> void:
	# Защита: в сцену нельзя попасть, не выполнив условия.
	if not BossFights.is_unlocked("chapaev"):
		call_deferred("_leave")
		return
	GameSession.selected_game = "chapaev"
	# Базовый бот читает эти значения; для босса фиксируем.
	GameSession.selected_variant = "classic"
	GameSession.selected_difficulty = "hard"

	morale = BossMorale.new()
	morale.changed.connect(_on_morale_changed)

	super._ready()

	# Базовый класс показал карточку обычного бота — заменяем на босса.
	opponent_card.show_player(boss_name, boss_avatar)

	# Кнопка «Назад» подключается из кода (как у остальных боссов), чтобы не зависеть от сцены.
	if return_button != null and not return_button.pressed.is_connected(_on_return_button_pressed):
		return_button.pressed.connect(_on_return_button_pressed)


func _exit_tree() -> void:
	AudioManager.stop_music_override()


func _on_return_button_pressed() -> void:
	_leave()


func _leave() -> void:
	get_tree().change_scene_to_file(BossFights.RETURN_SCENES["chapaev"])


## Новая битва (и первый запуск): всё с нуля.
func prepare_series() -> void:
	bot_is_white = false          # босс — чёрные
	white_at_bottom = true        # игрок всегда внизу
	first_is_white = true
	bot_thinking = false
	pending_intro = false
	first_launch = false
	phase = 1
	battle_over = false
	phase_transition = false
	promoted_this_phase = false
	bot_turns_done = 0
	bot_moves_left = 0
	player_moves_left = 0
	artillery_counter = 0
	player_turns_since_mark = 0
	artillery_resolving = false
	clear_artillery()
	morale.reset(0)


func start_round() -> void:
	if board_notation != null:
		board_notation.set_flipped(false)
	var kinds: Array = []
	for i in range(ChapaevBossPhases.BASE_PLAYER_COUNT):
		kinds.append(K.PLAYER)
	start_phase(1, kinds)


func build_cells() -> void:
	super.build_cells()
	cells.clear()
	for child in board.get_children():
		if child is ColorRect:
			cells.append(child)
	_set_board_colors(_cur_light, _cur_dark)


# ---------------------------------------------------------------- фазы

## Расставляет шашки новой фазы и начинает её. Первым ходит игрок.
func start_phase(new_phase: int, player_kinds: Array) -> void:
	phase = new_phase
	promoted_this_phase = false
	artillery_counter = 0
	player_turns_since_mark = 0
	artillery_resolving = false
	bot_moves_left = 0
	clear_artillery()
	clear_all_pieces()

	for entry in ChapaevBossPhases.boss_layout(phase):
		spawn_boss_piece(entry["kind"], entry["pos"])
	for entry in ChapaevBossPhases.player_layout(player_kinds):
		spawn_boss_piece(entry["kind"], entry["pos"])

	apply_phase_theme(phase, phase != 1)
	refresh_all_stats()
	white_turn = true
	player_moves_left = maxi(player_moves_per_turn, 1)
	state = State.WAITING
	update_status()
	on_turn_ready()


func clear_all_pieces() -> void:
	for p in pieces:
		if is_instance_valid(p):
			p.queue_free()
	pieces.clear()
	hide_aim()
	aim_piece = null
	next_piece_id = 0


func spawn_boss_piece(kind: ChapaevBossPiece.Kind, pos: Vector2) -> ChapaevBossPiece:
	var piece := ChapaevBossPiece.new()
	piece.friction_decel = friction_decel
	piece.flip_enabled = flip_enabled
	piece.flip_speed_threshold = flip_speed_threshold
	piece.flip_max_chance = flip_max_chance
	piece.setup_boss(kind, piece_diameter, get_sprite_scene(), boss_pieces_scene,
			sprite_scale, restitution)
	piece.piece_id = next_piece_id
	next_piece_id += 1
	piece.flipped.connect(_on_piece_flipped)
	piece.position = pos
	pieces_layer.add_child(piece)
	pieces.append(piece)
	apply_stats(piece)
	return piece


## Переход к следующей фазе (1→2, 2→3, 3→4) после того, как босс остался без шашек.
func next_phase() -> void:
	var gen := generation
	phase_transition = true
	state = State.GAME_OVER
	hide_aim()
	clear_artillery()
	status_label.text = "Фаза пройдена!\nГотовьтесь..."
	var kinds := carry_player_kinds()
	await get_tree().create_timer(PHASE_END_PAUSE).timeout
	if gen != generation or not is_inside_tree():
		return
	phase_transition = false
	start_phase(phase + 1, kinds)


## Перенос шашек игрока: >8 — во второй ряд (до 12, сначала обычные),
## 8 — без изменений, <8 — плюс reinforcement_count обычных (но не больше 8),
## пусто у обоих — две обычные.
func carry_player_kinds() -> Array:
	var normals: int = 0
	var prisoners: int = 0
	for p in pieces:
		var bp := p as ChapaevBossPiece
		if bp == null:
			continue
		if bp.kind == K.PLAYER:
			normals += 1
		elif bp.kind == K.PRISONER:
			prisoners += 1
	var total: int = normals + prisoners
	if total == 0:
		normals = 2
	elif total < ChapaevBossPhases.BASE_PLAYER_COUNT:
		normals += mini(reinforcement_count, ChapaevBossPhases.BASE_PLAYER_COUNT - total)
	elif total > ChapaevBossPhases.MAX_PLAYER_COUNT:
		var excess: int = total - ChapaevBossPhases.MAX_PLAYER_COUNT
		var cut_prisoners: int = mini(excess, prisoners)
		prisoners -= cut_prisoners
		normals -= excess - cut_prisoners
	var list: Array = []
	for i in range(normals):
		list.append(K.PLAYER)
	for i in range(prisoners):
		list.append(K.PRISONER)
	list.shuffle()
	return list


## Фаза 4 закончилась (осталась одна шашка босса или ни одной): начинается «Последний герой».
func enter_final_phase() -> void:
	var gen := generation
	phase_transition = true
	state = State.GAME_OVER
	hide_aim()
	clear_artillery()
	status_label.text = "Появляется император!"
	var survivors := boss_pieces()
	var player_count := count_side(true)
	await get_tree().create_timer(1.2).timeout
	if gen != generation or not is_inside_tree():
		return

	phase = 5
	promoted_this_phase = true
	artillery_counter = 0
	player_turns_since_mark = 0
	apply_phase_theme(5, true)

	if player_count < final_phase_min_pieces:
		for i in range(final_phase_bonus_pieces):
			spawn_boss_piece(K.PLAYER, random_free_position())

	var shell_hit: bool = false
	if survivors.size() == 1 and is_instance_valid(survivors[0]):
		# Последняя шашка становится императором на месте.
		var last := survivors[0]
		spawn_promotion_fx(last.position)
		play_sfx(promotion_sound)
		last.become(K.EMPEROR)
		apply_stats(last)
	else:
		# Две последние выбиты за один ход: император падает снарядом в центр поля.
		shell_hit = true
		var center := Vector2(ChapaevBossPhases.FIELD, ChapaevBossPhases.FIELD) * 0.5
		explode_at(center, artillery_radius, artillery_max_speed, artillery_wave_color)
		await get_tree().create_timer(0.3).timeout
		if gen != generation or not is_inside_tree():
			return
		spawn_boss_piece(K.EMPEROR, center)

	morale.lock_at_max()
	refresh_all_stats()
	phase_transition = false
	white_turn = false
	bot_moves_left = bot_moves_for_turn()
	if shell_hit:
		# Дожидаемся, пока шашки после взрыва остановятся.
		snapshot_velocities()
		begin_move()
		artillery_resolving = true
	else:
		state = State.WAITING
		update_status()
		on_turn_ready()


## Случайная свободная точка на поле: не у края, не рядом с другими шашками
## и не в центре (там может появиться император).
func random_free_position() -> Vector2:
	var field := ChapaevBossPhases.FIELD
	var center := Vector2(field, field) * 0.5
	var min_distance: float = piece_diameter * 1.5
	var best := Vector2.ZERO
	var best_gap: float = -1.0
	for attempt in range(80):
		var pos := Vector2(randf_range(40.0, field - 40.0), randf_range(40.0, field - 40.0))
		var gap: float = pos.distance_to(center) - artillery_radius * 0.6
		for p in pieces:
			gap = minf(gap, p.position.distance_to(pos) - min_distance)
		if gap >= 0.0:
			return pos
		if gap > best_gap:
			best_gap = gap
			best = pos
	return best


func apply_phase_theme(p: int, animate: bool) -> void:
	var to_light: Color = ChapaevBossPhases.LIGHT_COLORS[p - 1]
	var to_dark: Color = ChapaevBossPhases.DARK_COLORS[p - 1]
	if _color_tween != null:
		_color_tween.kill()
		_color_tween = null
	if animate and not cells.is_empty():
		var from_light := _cur_light
		var from_dark := _cur_dark
		_color_tween = create_tween()
		_color_tween.tween_method(func(t: float) -> void:
			_set_board_colors(from_light.lerp(to_light, t), from_dark.lerp(to_dark, t)),
			0.0, 1.0, PHASE_COLOR_SECONDS)
	else:
		_set_board_colors(to_light, to_dark)
	# Музыка: при смене мелодии включаем новую, при той же (фаза 1→2, 3→4) не перезапускаем.
	var index: int = PHASE_MUSIC_INDEX[clampi(p - 1, 0, PHASE_MUSIC_INDEX.size() - 1)]
	if p == 1 or index != _music_index:
		_music_index = index
		if index < phase_music.size() and phase_music[index] != null:
			AudioManager.play_music_override(phase_music[index])


func _set_board_colors(light: Color, dark: Color) -> void:
	_cur_light = light
	_cur_dark = dark
	for i in range(cells.size()):
		var row: int = i / BOARD_SIZE
		var column: int = i % BOARD_SIZE
		cells[i].color = light if (row + column) % 2 == 0 else dark


# ---------------------------------------------------------------- шашки и характеристики

func boss_pieces() -> Array[ChapaevBossPiece]:
	var list: Array[ChapaevBossPiece] = []
	for p in pieces:
		var bp := p as ChapaevBossPiece
		if bp != null and bp.is_boss_side() and not bp.is_fallen:
			list.append(bp)
	return list


func count_side(white: bool) -> int:
	var count: int = 0
	for p in pieces:
		if p.is_white == white and not p.is_fallen:
			count += 1
	return count


func has_kind(kind: ChapaevBossPiece.Kind) -> bool:
	for p in pieces:
		var bp := p as ChapaevBossPiece
		if bp != null and bp.kind == kind and not bp.is_fallen:
			return true
	return false


func boss_can_flip(kind: ChapaevBossPiece.Kind) -> bool:
	if kind != K.GUARD and kind != K.LIEUTENANT and kind != K.MAJOR:
		return false   # генерал, лорд, император не переворачиваются
	if has_kind(K.LORD) or has_kind(K.EMPEROR):
		return false   # пока на поле лорд или император, шашки бота не переворачиваются
	return morale.value < FLIP_IMMUNE_MORALE


## Масса, порог переворота и сила запуска шашки по её виду и боевому духу.
func apply_stats(p: ChapaevBossPiece) -> void:
	var c := BossMorale.sample(morale.value)
	match p.kind:
		K.PLAYER:
			p.mass = 1.0
			p.flip_enabled = flip_enabled
			p.flip_speed_threshold = flip_speed_threshold
			p.launch_multiplier = 1.0
		K.PRISONER:
			p.mass = 1.0
			p.flip_enabled = flip_enabled
			p.flip_speed_threshold = flip_speed_threshold * PRISONER_FLIP_MULT
			p.launch_multiplier = PRISONER_LAUNCH_MULT
		_:
			p.mass = float(RANK_MASS[p.kind]) * float(c["mass"])
			p.flip_speed_threshold = flip_speed_threshold * float(c["flip"])
			p.flip_enabled = flip_enabled and boss_can_flip(p.kind)
			p.launch_multiplier = 1.0


func refresh_all_stats() -> void:
	for p in pieces:
		var bp := p as ChapaevBossPiece
		if bp != null:
			apply_stats(bp)


## Потеря: у босса — минус дух по званию, у игрока — плюс дух боссу.
func register_loss(bp: ChapaevBossPiece) -> void:
	if bp.is_boss_side():
		if bp.kind == K.EMPEROR:
			morale.unlock()
		morale.add(-int(MORALE_LOSS[bp.kind]))
	else:
		morale.add(MORALE_GAIN_KNOCK)


func on_piece_fallen(piece: ChapaevPiece) -> void:
	super.on_piece_fallen(piece)
	var bp := piece as ChapaevBossPiece
	if bp != null:
		register_loss(bp)


func _on_morale_changed(value: int, state_index: int, _delta: int) -> void:
	if morale_bar != null:
		morale_bar.set_value(value)
	if morale_icon != null and state_index < morale_icons.size():
		morale_icon.texture = morale_icons[state_index]
	refresh_all_stats()


# ---------------------------------------------------------------- ввод и запуск

func is_human_turn() -> bool:
	return super.is_human_turn() and not phase_transition and not battle_over


## Пленный бьёт слабее.
func launch_piece(piece: ChapaevPiece, pull: Vector2) -> void:
	var bp := piece as ChapaevBossPiece
	if bp != null and bp.launch_multiplier != 1.0 and pull.length() >= tap_threshold:
		pull = pull.normalized() * maxf(pull.length() * bp.launch_multiplier, tap_threshold)
	super.launch_piece(piece, pull)


## Нажатие: тяжёлые шашки волна отталкивает слабее.
func do_tap(piece: ChapaevPiece) -> void:
	var wave := ChapaevWave.new()
	wave.position = piece.position
	pieces_layer.add_child(wave)
	wave.play(piece.radius, wave_radius)
	for other in pieces:
		if other == piece:
			continue
		var offset := other.position - piece.position
		var distance := offset.length()
		if distance <= 0.001 or distance >= wave_radius:
			continue
		var strength := 1.0 - distance / wave_radius
		other.linear_velocity += offset / distance * wave_max_speed * strength / maxf(other.mass, 1.0)


func _physics_process(delta: float) -> void:
	if state == State.MOVING:
		check_emperor_wave()
	super._physics_process(delta)


## При столкновении император создаёт маленькую жёлтую ударную волну.
func check_emperor_wave() -> void:
	var emperor: ChapaevBossPiece = null
	for p in pieces:
		var bp := p as ChapaevBossPiece
		if bp != null and bp.kind == K.EMPEROR and not bp.is_fallen:
			emperor = bp
			break
	if emperor == null:
		return
	var dv := (emperor.linear_velocity - _emperor_prev_velocity).length()
	_emperor_prev_velocity = emperor.linear_velocity
	var now_ms: int = Time.get_ticks_msec()
	if dv < EMPEROR_WAVE_THRESHOLD or now_ms < _next_emperor_wave_ms:
		return
	_next_emperor_wave_ms = now_ms + 500
	var wave := ChapaevWave.new()
	wave.color = emperor_wave_color
	wave.position = emperor.position
	pieces_layer.add_child(wave)
	wave.play(emperor.radius, EMPEROR_WAVE_RADIUS)
	for other in pieces:
		if other == emperor:
			continue
		var offset := other.position - emperor.position
		var distance := offset.length()
		if distance <= 0.001 or distance >= EMPEROR_WAVE_RADIUS:
			continue
		var strength := 1.0 - distance / EMPEROR_WAVE_RADIUS
		other.linear_velocity += offset / distance * EMPEROR_WAVE_SPEED * strength / maxf(other.mass, 1.0)
		prev_velocity[other] = other.linear_velocity   # не считать толчок ударом для переворота


# ---------------------------------------------------------------- конец хода

func end_turn() -> void:
	if battle_over or phase_transition:
		return

	resolve_flips()
	refresh_all_stats()
	if check_phase_flow():
		return

	# Заканчивалась ударная волна артиллерии или падения императора:
	# очередь уже определена, просто продолжаем.
	if artillery_resolving:
		artillery_resolving = false
		state = State.WAITING
		update_status()
		on_turn_ready()
		return

	var bot_moved: bool = not mover_is_white
	if bot_moved:
		bot_turns_done += 1
		apply_passive_morale()
		bot_moves_left -= 1
		white_turn = not (bot_moves_left > 0 and bot_double_allowed())
		if white_turn:
			player_moves_left = maxi(player_moves_per_turn, 1)
	else:
		player_moves_left -= 1
		if player_moves_left > 0:
			white_turn = true
		else:
			white_turn = false
			bot_moves_left = bot_moves_for_turn()

	# Артиллерия.
	var fire_due: bool = false
	var wanted: int = artillery_marks_wanted()
	if wanted == 0:
		clear_artillery()
		artillery_counter = 0
	elif artillery_marks.is_empty():
		artillery_counter += 1
		if artillery_counter >= artillery_period:
			spawn_artillery_marks(wanted)
	elif not bot_moved:
		player_turns_since_mark += 1
		if player_turns_since_mark >= artillery_player_turns:
			fire_due = true
	if fire_due:
		fire_artillery()
		return

	state = State.WAITING
	update_status()
	on_turn_ready()


## Перевёрнутые шашки в конце хода: шашка игрока → гвардеец, гвардеец → пленный,
## пленный → гвардеец, лейтенант и майор погибают.
func resolve_flips() -> void:
	for p in pieces.duplicate():
		var bp := p as ChapaevBossPiece
		if bp == null or not bp.pending_flip:
			continue
		register_loss(bp)
		match bp.kind:
			K.PLAYER, K.PRISONER:
				bp.become(K.GUARD)
			K.GUARD:
				bp.become(K.PRISONER)
			K.LIEUTENANT, K.MAJOR:
				pieces.erase(bp)
				bp.pending_flip = false
				bp.fall()
			_:
				bp.pending_flip = false
				bp.refresh_visual()
		if is_instance_valid(bp) and not bp.is_fallen:
			apply_stats(bp)


## Возвращает true, если дальше ход обрабатывать не нужно (фаза/битва закончилась).
func check_phase_flow() -> bool:
	var player_count := count_side(true)
	var boss_count := count_side(false)

	if phase == 5:
		if not has_kind(K.EMPEROR):
			finish_battle("draw" if player_count == 0 else "win")
			return true
		if player_count == 0:
			finish_battle("loss")
			return true
		return false

	if player_count == 0 and boss_count == 0:
		advance_phase()           # у обоих всё выбыло: следующая фаза с двумя шашками
		return true
	if player_count == 0:
		finish_battle("loss")
		return true
	if boss_count == 0:
		advance_phase()
		return true
	if boss_count == 1:
		if phase == 4:
			enter_final_phase()
			return true
		if not promoted_this_phase:
			promote_last_boss_piece()
	return false


func advance_phase() -> void:
	if phase == 4:
		enter_final_phase()
	else:
		next_phase()


## Повышение звания единственной шашки босса: один раз за фазу.
func promote_last_boss_piece() -> void:
	var left := boss_pieces()
	if left.size() != 1:
		return
	var p := left[0]
	var index: int = PROMOTION_LADDER.find(p.kind)
	if index == -1 or index >= PROMOTION_LADDER.size() - 1:
		return
	promoted_this_phase = true
	p.become(PROMOTION_LADDER[index + 1])
	apply_stats(p)
	spawn_promotion_fx(p.position)
	play_sfx(promotion_sound)


func apply_passive_morale() -> void:
	var gain: int = 0
	for k in RANK_PASSIVE:
		if has_kind(k):
			gain += int(RANK_PASSIVE[k])
	if bot_turns_done % 2 == 0:
		gain += MORALE_GAIN_PASSIVE
	morale.add(gain)


func bot_double_allowed() -> bool:
	return has_kind(K.MAJOR) or has_kind(K.LORD) or has_kind(K.EMPEROR)


func bot_moves_for_turn() -> int:
	return 2 if bot_double_allowed() else 1


func finish_battle(result: String) -> void:
	battle_over = true
	state = State.GAME_OVER
	hide_aim()
	clear_artillery()
	AudioManager.fade_out_music_override(2.5)
	match result:
		"win":
			status_label.text = "Победа!\nАлый батальон разбит"
			AudioManager.play("game_end")
		"loss":
			status_label.text = "Поражение!\nАлый батальон победил"
			AudioManager.play("game_end")
		_:
			status_label.text = "Ничья!\nПоле опустело"
			AudioManager.play("game_end")
	PlayerStats.record_game("chapaev", "boss", "bot", result, "boss")
	if result == "win":
		GameData.unlock_achievement("chapaev_boss_win")


# ---------------------------------------------------------------- артиллерия

func artillery_marks_wanted() -> int:
	if has_kind(K.EMPEROR):
		return 2
	if has_kind(K.GENERAL) or has_kind(K.LORD):
		return 1
	return 0


func clear_artillery() -> void:
	for m in artillery_marks:
		if is_instance_valid(m["node"]):
			m["node"].queue_free()
	artillery_marks.clear()
	player_turns_since_mark = 0


func spawn_artillery_marks(count: int) -> void:
	player_turns_since_mark = 0
	for point in choose_artillery_points(count):
		var marker := ArtilleryMarker.new()
		marker.radius = artillery_radius
		marker.texture = artillery_marker_texture
		marker.position = point
		pieces_layer.add_child(marker)
		artillery_marks.append({"node": marker, "pos": point})


## Бот целится туда, где больше шашек игрока и меньше своих, плюс погрешность по духу.
func choose_artillery_points(count: int) -> Array[Vector2]:
	var c := BossMorale.sample(morale.value)
	var error_px: float = float(c["aim_deg"]) * ARTILLERY_ERROR_PX_PER_DEG
	var result: Array[Vector2] = []
	var field := ChapaevBossPhases.FIELD
	for n in range(count):
		var best: Vector2 = Vector2(field * 0.5, field * 0.7)
		var best_score: float = -INF
		for candidate in pieces:
			if not candidate.is_white or candidate.is_fallen:
				continue
			var too_close := false
			for taken in result:
				if candidate.position.distance_to(taken) < artillery_radius * 1.2:
					too_close = true
			if too_close:
				continue
			var score: float = randf() * 0.3
			for other in pieces:
				var d: float = other.position.distance_to(candidate.position)
				if d >= artillery_radius:
					continue
				var weight: float = 1.0 - 0.5 * d / artillery_radius
				score += weight if other.is_white else -1.2 * weight
			if score > best_score:
				best_score = score
				best = candidate.position
		var offset := Vector2.from_angle(randf() * TAU) * randf() * error_px
		best = (best + offset).clamp(Vector2(20, 20), Vector2(field - 20, field - 20))
		result.append(best)
	return result


func fire_artillery() -> void:
	var gen := generation
	state = State.GAME_OVER   # на время выстрела ввод закрыт
	update_status()
	await get_tree().create_timer(0.4).timeout
	if gen != generation or not is_inside_tree():
		return
	var marks := artillery_marks.duplicate()
	artillery_marks.clear()
	for m in marks:
		explode_at(m["pos"], artillery_radius, artillery_max_speed, artillery_wave_color)
		if is_instance_valid(m["node"]):
			m["node"].queue_free()
		if marks.size() > 1:
			await get_tree().create_timer(0.25).timeout
			if gen != generation or not is_inside_tree():
				return
	artillery_counter = 0
	player_turns_since_mark = 0
	snapshot_velocities()
	begin_move()                 # state = MOVING: ждём, пока всё остановится
	artillery_resolving = true


## Взрыв в точке: эффект, звук и волна, сносящая шашки (тяжёлых — слабее).
func explode_at(point: Vector2, radius: float, max_speed: float, wave_color: Color) -> void:
	spawn_explosion_fx(point)
	play_sfx(explosion_sound)
	var wave := ChapaevWave.new()
	wave.color = wave_color
	wave.position = point
	pieces_layer.add_child(wave)
	wave.play(10.0, radius, 0.5)
	for p in pieces:
		var offset: Vector2 = p.position - point
		var distance: float = offset.length()
		if distance >= radius:
			continue
		var direction: Vector2 = Vector2.from_angle(randf() * TAU) if distance < 0.001 else offset / distance
		var strength: float = 1.0 - distance / radius
		p.linear_velocity += direction * max_speed * strength / maxf(p.mass, 1.0)


func spawn_explosion_fx(point: Vector2) -> void:
	spawn_fx(explosion_scene, point)


func spawn_promotion_fx(point: Vector2) -> void:
	spawn_fx(promotion_scene, point)


## Одноразовый анимированный эффект в точке поля.
func spawn_fx(scene: PackedScene, point: Vector2) -> void:
	if scene == null:
		return
	var fx := scene.instantiate()
	pieces_layer.add_child(fx)
	if fx is Node2D:
		(fx as Node2D).position = point
		(fx as Node2D).z_index = 30
	if fx is AnimatedSprite2D:
		var animated := fx as AnimatedSprite2D
		if animated.sprite_frames != null and animated.sprite_frames.has_animation(animated.animation):
			animated.sprite_frames.set_animation_loop(animated.animation, false)
		animated.animation_finished.connect(animated.queue_free)
		animated.play()
	else:
		get_tree().create_timer(1.5).timeout.connect(fx.queue_free)


func play_sfx(stream: AudioStream, volume_db: float = 0.0) -> void:
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.bus = "SFX"
	player.stream = stream
	player.volume_db = volume_db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


# ---------------------------------------------------------------- ход бота

## Бот перед поиском удара запоминает массы шашек (тяжёлые продолжают катиться
## после столкновения) и положение императора.
func find_best_shot(current_generation: int) -> Dictionary:
	_sim_masses.resize(pieces.size())
	_sim_emperor_index = -1
	for i in range(pieces.size()):
		_sim_masses[i] = maxf(pieces[i].mass, 0.1)
		var bp := pieces[i] as ChapaevBossPiece
		if bp != null and bp.kind == K.EMPEROR:
			_sim_emperor_index = i
	return await super.find_best_shot(current_generation)


## К обычным кандидатам для императора добавляем более слабые удары: тяжёлая шашка
## после столкновения катится дальше, и сильный удар чаще выбрасывает её за поле.
func build_candidates(pos: PackedVector2Array, flags: PackedByteArray) -> Array[Dictionary]:
	var list: Array[Dictionary] = super.build_candidates(pos, flags)
	if _sim_emperor_index < 0:
		return list
	# Император не бьёт «на максимум»: из трёх сил на каждое направление берём самую
	# слабую (хватает, чтобы доехать до цели) и добавляем ещё более мягкие.
	var weakest: Dictionary = {}   # направление -> самый слабый удар императора
	var kept: Array[Dictionary] = []
	for candidate in list:
		if int(candidate["index"]) != _sim_emperor_index:
			kept.append(candidate)
			continue
		var key: String = str(candidate["dir"])
		if not weakest.has(key) or float(candidate["speed"]) < float((weakest[key] as Dictionary)["speed"]):
			weakest[key] = candidate
	for key in weakest:
		var base_candidate: Dictionary = weakest[key]
		kept.append(base_candidate)
		for factor in EMPEROR_SPEED_FACTORS:
			var softer: Dictionary = base_candidate.duplicate()
			softer["speed"] = maxf(float(base_candidate["speed"]) * float(factor), 60.0)
			kept.append(softer)
	list = kept
	# Слабые удары имеют тот же приоритет, что и исходные, — сортируем заново,
	# чтобы они проверялись вместе с ними, а не после (иначе не хватит времени на поиск).
	list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return float(x["priority"]) > float(y["priority"])
	)
	return list


## Копия симуляции бота, но с учётом масс: без этого бот считает императора
## лёгкой шашкой, «тормозящей» об цель, а в игре он катится дальше и вылетает.
func simulate(pos: PackedVector2Array, vel: PackedVector2Array, alive: PackedByteArray) -> void:
	var count: int = pos.size()
	var diameter: float = piece_diameter
	var diameter_squared: float = diameter * diameter
	var bounce: float = clampf(restitution * 2.0, 0.0, 1.0)
	var field := Rect2(Vector2.ZERO, Vector2(FIELD_SIZE, FIELD_SIZE))
	var masses := _sim_masses
	if masses.size() != count:
		masses = PackedFloat32Array()
		masses.resize(count)
		masses.fill(1.0)

	for step in range(SIM_MAX_STEPS):
		var any_moving: bool = false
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

		for i in range(count):
			if alive[i] == 0 or vel[i] == Vector2.ZERO:
				continue
			for j in range(count):
				if j == i or alive[j] == 0:
					continue
				if j < i and vel[j] != Vector2.ZERO:
					continue
				var delta: Vector2 = pos[j] - pos[i]
				var distance_squared: float = delta.length_squared()
				if distance_squared >= diameter_squared or distance_squared < 0.0001:
					continue
				var distance: float = sqrt(distance_squared)
				var normal: Vector2 = delta / distance
				var mass_i: float = masses[i]
				var mass_j: float = masses[j]
				var closing: float = (vel[i] - vel[j]).dot(normal)
				if closing > 0.0:
					var impulse: float = closing * (1.0 + bounce) / (1.0 / mass_i + 1.0 / mass_j)
					vel[i] -= normal * impulse / mass_i
					vel[j] += normal * impulse / mass_j
				var overlap: float = diameter - distance
				var total_mass: float = mass_i + mass_j
				pos[i] -= normal * overlap * mass_j / total_mass
				pos[j] += normal * overlap * mass_i / total_mass


## Для императора удар проверяется ещё и с небольшим отклонением угла и силы:
## если при малой неточности он вылетает за поле, удар считается плохим.
func evaluate_candidate(candidate: Dictionary, base_pos: PackedVector2Array,
		flags: PackedByteArray) -> float:
	var score: float = super.evaluate_candidate(candidate, base_pos, flags)
	if int(candidate["index"]) != _sim_emperor_index or score < -EMPEROR_LOSS_PENALTY * 0.5:
		return score
	var direction: Vector2 = candidate["dir"]
	var variants: Array[Dictionary] = []
	for sign_value in [-1.0, 1.0]:
		var rotated: Dictionary = candidate.duplicate()
		rotated["dir"] = direction.rotated(deg_to_rad(EMPEROR_ROBUST_DEG * sign_value))
		variants.append(rotated)
	var stronger: Dictionary = candidate.duplicate()
	stronger["speed"] = minf(float(candidate["speed"]) * 1.03, max_launch_speed)
	variants.append(stronger)
	for variant in variants:
		score = minf(score, super.evaluate_candidate(variant, base_pos, flags))
	return score


## Если после удара император вылетел — огромный штраф, у края — штраф поменьше.
func score_outcome(pos: PackedVector2Array, alive: PackedByteArray, flags: PackedByteArray) -> float:
	var score: float = super.score_outcome(pos, alive, flags)
	var e: int = _sim_emperor_index
	if e >= 0 and e < alive.size():
		if alive[e] == 0:
			score -= EMPEROR_LOSS_PENALTY
		else:
			score -= edge_danger(pos[e]) * EMPEROR_EDGE_PENALTY
	return score

func bot_move() -> void:
	var current_generation: int = generation
	if state != State.WAITING or bot_thinking or intro_playing or battle_over:
		return
	if white_turn != bot_is_white:
		return

	bot_thinking = true
	update_status()
	await get_tree().process_frame
	if current_generation != generation or not is_inside_tree():
		return

	var shot: Dictionary = await find_best_shot(current_generation)
	if current_generation != generation or not is_inside_tree():
		return

	if shot.is_empty():
		bot_thinking = false
		for p in pieces:
			if p.is_white == bot_is_white:
				launch_piece(p, Vector2.ZERO)
				return
		return

	var piece: ChapaevPiece = shot["piece"]
	var direction: Vector2 = shot["dir"]
	var speed: float = shot["speed"]

	# Точность бота зависит от боевого духа.
	var c := BossMorale.sample(morale.value)
	var angle_error: float = deg_to_rad(randf_range(-1.0, 1.0) * float(c["aim_deg"]))
	var power_error: float = float(c["power_err"])
	direction = direction.rotated(angle_error)
	speed = clampf(speed * (1.0 + randf_range(-power_error, power_error)), 40.0, max_launch_speed)

	var pull: Vector2 = -direction * (speed / max_launch_speed) * max_pull
	await show_bot_aim(piece, pull)
	if current_generation != generation or not is_inside_tree() or not is_instance_valid(piece):
		return

	hide_aim()
	bot_thinking = false
	launch_piece(piece, pull)


# ---------------------------------------------------------------- статус

func build_status_text() -> String:
	var text: String = ""
	if white_turn:
		var player_total: int = maxi(player_moves_per_turn, 1)
		var player_current: int = player_total - player_moves_left + 1
		text += "Ваш ход" + (" (%d/%d)" % [player_current, player_total] if player_total > 1 else "")
	else:
		var total: int = bot_moves_for_turn()
		var current: int = total - bot_moves_left + 1
		text += "Ход босса" + (" (%d/%d)" % [current, total] if total > 1 else "")
	if not artillery_marks.is_empty():
		var left: int = maxi(artillery_player_turns - player_turns_since_mark, 0)
		text += "\nОбстрел через %d ход(а) игрока!" % left
	return text
