class_name ChapaevGame
extends Control
## «Чапаев» на одном устройстве: физика, прицеливание, ударная волна, переворот,
## вылет за поле, передача хода, режимы classic и competitive.
##
## GameSession.selected_variant: "competitive" — серия раундов со сдвигом стартовых
## рядов, любое другое значение — classic (одна партия).
## Выбор первого хода нужен только для игры против бота и по сети. На одном устройстве
## первыми ходят белые, а в competitive — победитель прошлого раунда.
##
## От этого класса наследуется бот (chapaev_game_bot.gd): он переопределяет методы-«крючки»
## prepare_series(), on_turn_ready(), is_human_turn(), build_status_text(), on_match_finished().

enum State { WAITING, AIMING, MOVING, GAME_OVER }

const BOARD_SIZE: int = 8
const CELL_SIZE: int = 60
const FIELD_SIZE: float = BOARD_SIZE * CELL_SIZE  # 480
const LIGHT_COLOR: Color = Color("#F0D9B5")
const DARK_COLOR: Color = Color("#B58863")

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами (в пикселях, не больше 30).
@export var board_border_width: float = 22.0
@export_group("Шашки")
## Для песочницы: если задан, берётся вместо префаба из GameData.
@export var piece_scene: PackedScene
## Диаметр шашки в пикселях (клетка — 60).
@export var piece_diameter: float = 46.0
## Масштаб спрайта из префаба (подберите под размер картинки).
@export var sprite_scale: Vector2 = Vector2(1.6, 1.6)
@export_group("Запуск")
## Максимальная оттяжка в пикселях (при ней скорость максимальна).
@export var max_pull: float = 160.0
## Оттяжка меньше этого значения считается обычным нажатием (ударная волна).
@export var tap_threshold: float = 14.0
@export var max_launch_speed: float = 1000.0
## Торможение, пикселей/с². Меньше — шашка катится дальше.
@export var friction_decel: float = 450.0
## Упругость столкновений (0..1).
@export var restitution: float = 0.75
## Запас вокруг шашки для попадания пальцем.
@export var pick_margin: float = 12.0
@export_group("Линия прицела")
@export var aim_line_width: float = 5.0
## Длина одного штриха пунктира в пикселях.
@export var aim_dash_length: float = 12.0
@export_group("Соревновательный режим")
## Пауза после раунда перед началом следующего (секунды).
@export var next_round_delay: float = 2.5
@export_group("Ударная волна")
@export var wave_radius: float = 120.0
@export var wave_max_speed: float = 500.0
@export_group("Переворот")
@export var flip_enabled: bool = true
## Резкое изменение скорости шашки при ударе (px/с), с которого работает шанс переворота.
## При полном запуске в стоящую шашку оно около 700. Шанс растёт от порога до порога ×1.5.
@export var flip_speed_threshold: float = 400.0
@export var flip_max_chance: float = 0.6
## Печатать в Output силу ударов (изменение скорости) — помогает подобрать порог.
@export var flip_debug: bool = false
@export_group("")
@export var board: GridContainer
@export var status_label: Label
@export var return_button: Button
@export var restart_button: Button

var state: State = State.WAITING
var pieces: Array[ChapaevPiece] = []
var pieces_layer: Node2D
var aim_canvas: Node2D          # на нём рисуется пунктирная линия прицела
var aim_from: Vector2 = Vector2.ZERO
var aim_to: Vector2 = Vector2.ZERO
var aim_color: Color = Color.WHITE
var board_notation: BoardNotation = null

var white_turn: bool = true
var aim_piece: ChapaevPiece = null

# Данные текущего хода.
var mover_is_white: bool = true
var knocked_enemy: int = 0
var lost_own: int = 0
var moving_time: float = 0.0
var still_time: float = 0.0
var prev_velocity: Dictionary = {}  # шашка -> скорость в прошлом кадре
var last_collision_sound_ms: int = 0
const SETTLE_TIME: float = 0.25  # столько секунд всё должно стоять, чтобы ход закончился

# Режим competitive: сдвиг стартовых рядов в клетках (0..MAX_OFFSET от своего края).
const MAX_OFFSET: int = 6  # 6 = предпоследняя линия
var is_competitive: bool = false
var round_number: int = 1
var first_is_white: bool = true
var generation: int = 0  # растёт при новой серии, обрывает отложенный запуск раунда
var start_offset_white: int = 0
var start_offset_black: int = 0
## true — белые внизу (обычно); false — внизу чёрные (когда игрок играет чёрными).
var white_at_bottom: bool = true
var next_piece_id: int = 0   # номера шашек (одинаковы у хоста и клиента при игре по сети)
var last_result: String = ""  # "white" | "black" | "draw"


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")


func _ready() -> void:
	is_competitive = str(GameSession.selected_variant).to_lower() == "competitive"
	setup_interface()
	build_cells()
	build_aim_line()
	update_aim_color()
	# Цвет линии следует за темой (как цвет текста).
	if not SettingsApplier.theme_applied.is_connected(_on_theme_applied):
		SettingsApplier.theme_applied.connect(_on_theme_applied)
	if restart_button != null:
		restart_button.pressed.connect(new_game)
	new_game()


func setup_interface() -> void:
	# Те же настройки доски, что в шахматах и шашках (экран 540 x 960).
	board.columns = BOARD_SIZE
	board.add_theme_constant_override("h_separation", 0)
	board.add_theme_constant_override("v_separation", 0)
	board.custom_minimum_size = Vector2(FIELD_SIZE, FIELD_SIZE)

	board.set_anchors_preset(Control.PRESET_CENTER)
	board.offset_left = -240
	board.offset_top = -220
	board.offset_right = 240
	board.offset_bottom = 260

	board_notation = BoardNotation.create_for(board, board_border_width, CELL_SIZE, BOARD_SIZE)


## Клетки — только фон (не принимают нажатия), шашки лежат на отдельном слое.
func build_cells() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()

	for row in range(BOARD_SIZE):
		for column in range(BOARD_SIZE):
			var cell := ColorRect.new()
			cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
			cell.color = LIGHT_COLOR if (row + column) % 2 == 0 else DARK_COLOR
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			board.add_child(cell)

	# Node2D не участвует в раскладке контейнера: (0, 0) — левый верхний угол поля.
	pieces_layer = Node2D.new()
	pieces_layer.name = "PiecesLayer"
	board.add_child(pieces_layer)


func build_aim_line() -> void:
	aim_canvas = Node2D.new()
	aim_canvas.name = "AimLine"
	aim_canvas.z_index = 50
	aim_canvas.visible = false
	aim_canvas.draw.connect(_draw_aim_line)
	pieces_layer.add_child(aim_canvas)


func _draw_aim_line() -> void:
	aim_canvas.draw_dashed_line(aim_from, aim_to, aim_color, aim_line_width, aim_dash_length, true)


## Цвет линии берётся оттуда же, откуда цвет текста: Label Settings
## статус-метки, а если его нет — цвет шрифта из текущей темы.
func update_aim_color() -> void:
	if status_label.label_settings != null:
		aim_color = status_label.label_settings.font_color
	else:
		aim_color = status_label.get_theme_color("font_color", "Label")
	if aim_canvas != null:
		aim_canvas.queue_redraw()


func _on_theme_applied(_theme_id: String) -> void:
	update_aim_color()


# ---------------------------------------------------------------- партия

## Новая партия (в competitive — новая серия с нуля).
func new_game() -> void:
	AudioManager.play("game_start")
	generation += 1
	start_offset_white = 0
	start_offset_black = 0
	round_number = 1
	first_is_white = true
	prepare_series()
	start_round()


## Крючок для наследников: выбор цветов и первого хода перед новой серией.
func prepare_series() -> void:
	pass


## Крючок: вызывается, когда всё остановилось и можно ходить (или раунд только начался).
func on_turn_ready() -> void:
	pass


## Крючок: может ли сейчас ходить человек (у бота — только в его свой ход).
func is_human_turn() -> bool:
	return true


## Крючок: закончилась партия classic или вся серия competitive (winner: white/black/draw).
func on_match_finished(_winner: String) -> void:
	pass


## Вызывается после обработки переворотов и подсчёта шашек в каждом раунде.
## Наследники могут проверять особые условия раунда/серии.
func on_round_resolved(
	_white_before_flips: int,
	_black_before_flips: int,
	_white_after_flips: int,
	_black_after_flips: int
) -> void:
	pass


## Один раунд (в classic — единственная партия) с текущими сдвигами рядов.
func start_round() -> void:
	for p in pieces:
		if is_instance_valid(p):
			p.queue_free()
	pieces.clear()
	hide_aim()
	aim_piece = null

	white_turn = first_is_white
	last_result = ""
	spawn_pieces()

	if board_notation != null:
		board_notation.set_flipped(not white_at_bottom)

	state = State.WAITING
	update_status()
	on_turn_ready()


func get_sprite_scene() -> PackedScene:
	if piece_scene != null:
		return piece_scene
	# Имя метода предположительное: поправьте под ваш GameData.
	if GameData.has_method("get_chapaev_scene"):
		return GameData.call("get_chapaev_scene") as PackedScene
	return null  # без префаба шашки рисуются кружками


func spawn_pieces() -> void:
	next_piece_id = 0
	var sprite_scene := get_sprite_scene()
	# Сдвиг считается от своего края. Игрок всегда внизу, поэтому при white_at_bottom = false
	# ряды сторон меняются местами.
	var white_row: int = (BOARD_SIZE - 1 - start_offset_white) if white_at_bottom else start_offset_white
	var black_row: int = start_offset_black if white_at_bottom else (BOARD_SIZE - 1 - start_offset_black)

	for column in range(BOARD_SIZE):
		add_piece(true, white_row, column, sprite_scene)
		add_piece(false, black_row, column, sprite_scene)


func add_piece(white: bool, row: int, column: int, sprite_scene: PackedScene) -> void:
	create_piece(white, Vector2(
		column * CELL_SIZE + CELL_SIZE / 2.0,
		row * CELL_SIZE + CELL_SIZE / 2.0
	), sprite_scene)


## Создаёт шашку в точке pos (координаты поля) и кладёт на слой шашек.
func create_piece(white: bool, pos: Vector2, sprite_scene: PackedScene) -> ChapaevPiece:
	var piece := ChapaevPiece.new()
	piece.friction_decel = friction_decel
	piece.flip_enabled = flip_enabled
	piece.flip_speed_threshold = flip_speed_threshold
	piece.flip_max_chance = flip_max_chance
	piece.setup(white, piece_diameter, sprite_scene, sprite_scale, restitution)
	piece.piece_id = next_piece_id
	next_piece_id += 1
	piece.flipped.connect(_on_piece_flipped)
	piece.position = pos
	pieces_layer.add_child(piece)
	pieces.append(piece)
	return piece


## Крючок: шашка перевернулась во время хода (по сети хост сообщает об этом клиенту).
func _on_piece_flipped(_piece: ChapaevPiece) -> void:
	AudioManager.play("flip")
	pass


## Крючок: шашка выбыла с поля.
func on_piece_fallen(_piece: ChapaevPiece) -> void:
	AudioManager.play("piece_fly")
	pass


func update_status() -> void:
	status_label.text = build_status_text()


## Крючок: текст статуса во время игры (наследники дописывают свои строки).
func build_status_text() -> String:
	var text: String = "Ход белых" if white_turn else "Ход чёрных"
	if is_competitive:
		text += "\n" + series_info()
	return text


func series_info() -> String:
	return "Раунд %d (Б:%d Ч:%d)" % [round_number, start_offset_white, start_offset_black]


# ---------------------------------------------------------------- ввод и прицел

func _input(event: InputEvent) -> void:
	if state == State.MOVING or state == State.GAME_OVER:
		return

	if event is InputEventMouseButton:
		var mouse_button := event as InputEventMouseButton
		if mouse_button.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse_button.pressed:
			begin_aim()
		else:
			finish_aim()
	elif event is InputEventMouseMotion and state == State.AIMING:
		update_aim()


func begin_aim() -> void:
	if state != State.WAITING or not is_human_turn():
		return

	var point := pieces_layer.get_local_mouse_position()
	var best: ChapaevPiece = null
	var best_distance: float = INF
	for p in pieces:
		if p.is_white != white_turn:
			continue
		var distance := p.position.distance_to(point)
		if distance <= p.radius + pick_margin and distance < best_distance:
			best = p
			best_distance = distance

	if best == null:
		return
	aim_piece = best
	state = State.AIMING
	update_aim()


func get_pull() -> Vector2:
	var pull := pieces_layer.get_local_mouse_position() - aim_piece.position
	return pull.limit_length(max_pull)


func update_aim() -> void:
	if aim_piece == null:
		return
	# Пунктир от шашки к пальцу (до максимальной оттяжки), цвет — по теме.
	aim_from = aim_piece.position
	aim_to = aim_piece.position + get_pull()
	aim_canvas.visible = true
	aim_canvas.queue_redraw()


func hide_aim() -> void:
	if aim_canvas != null:
		aim_canvas.visible = false


func finish_aim() -> void:
	if state != State.AIMING or aim_piece == null:
		return

	var pull := get_pull()
	var piece := aim_piece
	aim_piece = null
	hide_aim()

	launch_piece(piece, pull)


## Запуск шашки оттяжкой pull (направление — противоположное pull). Используют игрок и бот.
func launch_piece(piece: ChapaevPiece, pull: Vector2) -> void:
	AudioManager.play("slide")
	begin_move()
	if pull.length() < tap_threshold:
		do_tap(piece)
	else:
		piece.linear_velocity = -pull.normalized() * max_launch_speed * (pull.length() / max_pull)
	# Сам запуск и волна — не удары: запоминаем скорости, чтобы они не считались переворотом.
	snapshot_velocities()


func begin_move() -> void:
	state = State.MOVING
	mover_is_white = white_turn
	knocked_enemy = 0
	lost_own = 0
	moving_time = 0.0
	still_time = 0.0


## Обычное нажатие: шашка стоит, а соседние отталкиваются ударной волной.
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
		other.linear_velocity += offset / distance * wave_max_speed * strength


# ---------------------------------------------------------------- ход и правила

func _physics_process(delta: float) -> void:
	if state != State.MOVING:
		return

	moving_time += delta
	detect_impacts()
	check_fallen()

	var all_still := true
	for p in pieces:
		if p.linear_velocity.length() > 0.5:
			all_still = false
			break

	if all_still and moving_time > 0.1:
		still_time += delta
	else:
		still_time = 0.0

	if still_time >= SETTLE_TIME:
		end_turn()


func snapshot_velocities() -> void:
	prev_velocity.clear()
	for p in pieces:
		prev_velocity[p] = p.linear_velocity


## Удар = резкое изменение скорости шашки за один физический кадр.
## Трение меняет скорость на несколько px/с за кадр, столкновение — на сотни.
func detect_impacts() -> void:
	for p in pieces:
		var velocity := p.linear_velocity
		var previous: Vector2 = prev_velocity.get(p, velocity)
		var strength := (velocity - previous).length()
		if flip_debug and strength > 50.0:
			print("Чапаев: удар %.0f px/с (порог %.0f)" % [strength, flip_speed_threshold])
		# Один короткий деревянный звук на столкновение, даже если изменились
		# скорости сразу у обеих шашек.
		var now_ms: int = Time.get_ticks_msec()
		if strength > 90.0 and now_ms - last_collision_sound_ms >= 90:
			AudioManager.play("collision", randf_range(-3.0, 0.0))
			last_collision_sound_ms = now_ms
		p.register_impact(strength)
		prev_velocity[p] = velocity


## Шашка выбыла, если больше половины её хитбокса за полем.
## Для круга и прямой кромки это ровно «центр вышел за край».
func check_fallen() -> void:
	var field := Rect2(Vector2.ZERO, Vector2(FIELD_SIZE, FIELD_SIZE))
	for i in range(pieces.size() - 1, -1, -1):
		var p := pieces[i]
		if field.has_point(p.position):
			continue
		pieces.remove_at(i)
		p.fall()
		on_piece_fallen(p)
		if p.is_white == mover_is_white:
			lost_own += 1
		else:
			knocked_enemy += 1


func end_turn() -> void:
	# Снимок количества шашек ДО применения переворотов нужен для особого достижения.
	var white_before_flips := 0
	var black_before_flips := 0
	for p in pieces:
		if p.is_white:
			white_before_flips += 1
		else:
			black_before_flips += 1

	# Перевёрнутые шашки, оставшиеся на поле, меняют цвет;
	# для прежнего владельца это потеря.
	for p in pieces:
		if not p.pending_flip:
			continue
		var was_movers: bool = p.is_white == mover_is_white
		p.commit_flip()
		if was_movers:
			lost_own += 1
		else:
			knocked_enemy += 1

	var white_count: int = 0
	var black_count: int = 0
	for p in pieces:
		if p.is_white:
			white_count += 1
		else:
			black_count += 1

	on_round_resolved(
		white_before_flips,
		black_before_flips,
		white_count,
		black_count
	)

	if white_count == 0 or black_count == 0:
		finish_game(white_count, black_count)
		return

	# Ход остаётся, только если выбил чужую и не потерял свою.
	if not (knocked_enemy > 0 and lost_own == 0):
		white_turn = not white_turn

	state = State.WAITING
	update_status()
	on_turn_ready()


func finish_game(white_count: int, black_count: int) -> void:
	AudioManager.play("game_end")
	state = State.GAME_OVER
	var result_text: String
	if white_count == 0 and black_count == 0:
		last_result = "draw"
		result_text = "Ничья!"
	elif black_count == 0:
		last_result = "white"
		result_text = "Победили белые!"
	else:
		last_result = "black"
		result_text = "Победили чёрные!"

	if not is_competitive:
		status_label.text = result_text
		on_match_finished(last_result)
		return

	# Серия: победа при максимальном сдвиге — конец; иначе сдвигаем ряды и ждём следующий раунд.
	if advance_series():
		status_label.text = result_text + "\nСерия окончена"
		on_match_finished(last_result)
		return

	status_label.text = result_text + "\n" + series_info() + "\nСледующий раунд..."
	var current_generation: int = generation
	await get_tree().create_timer(next_round_delay).timeout
	if current_generation != generation or not is_inside_tree():
		return
	round_number += 1
	start_round()


## Применяет итог раунда к сдвигам. Возвращает true, если серия закончена.
## Победитель на предпоследней линии (сдвиг MAX_OFFSET), выигравший ещё раз, выигрывает серию.
## Победитель сдвигается на 1 вперёд, проигравший на 1 назад (не ниже 0);
## при ничьей оба на 1 назад. Первым в следующем раунде ходит победитель.
func advance_series() -> bool:
	match last_result:
		"white":
			if start_offset_white >= MAX_OFFSET:
				return true
			start_offset_white += 1
			start_offset_black = maxi(0, start_offset_black - 1)
			first_is_white = true
		"black":
			if start_offset_black >= MAX_OFFSET:
				return true
			start_offset_black += 1
			start_offset_white = maxi(0, start_offset_white - 1)
			first_is_white = false
		_:
			start_offset_white = maxi(0, start_offset_white - 1)
			start_offset_black = maxi(0, start_offset_black - 1)
	return false
