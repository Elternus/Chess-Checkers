extends Control
## Боссфайт «Теневой Орден» (шахматы). Правила и ходы — в BossChessBoard,
## этот скрипт отвечает за доску на экране, ввод, анимации и итог партии.
## Этап 2: доска, ходы, карточка соперника, рестарт, музыка, статистика.
## Дробовик (удержание) и индикаторы уже подключены; туман — следующий этап.

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (не больше 30).
@export var board_border_width: float = 15.0
@export var board: GridContainer
@export_group("Интерфейс")
@export var status_label: Label
@export var return_button: Button
@export var restart_button: Button
@export_group("Соперник")
@export var opponent_rect: TextureRect
@export var opponent_label: Label
@export var opponent_avatar: Texture2D
@export var opponent_name: String = "Теневой Орден"
@export_group("Король игрока")
## Спрайт последней потерянной фигуры (скрыт, пока ничего не потеряно).
@export var last_lost_sprite: AnimatedSprite2D
## Контейнер патронов: в нём создаются TextureRect по числу патронов.
@export var ammo_container: HBoxContainer
@export var ammo_full_texture: Texture2D
@export var ammo_empty_texture: Texture2D
@export_group("Префабы")
## Префаб фигур Ордена: анимации Магистр_Ч, Знаменосец_Ч, Рыцарь_Ч, Командор_Ч, Ястреб_Ч, Туркопол_Ч.
@export var order_pieces_scene: PackedScene
@export_group("Музыка")
@export var music_before_fog: AudioStream
@export var music_after_fog: AudioStream
@export_group("Туман")
## Цвет скрытых клеток в тумане (клетки плавно темнеют до него).
@export var fog_color: Color = Color("#4A4A4A")
## Сколько секунд идёт переход ко второй фазе.
@export var fog_duration: float = 5.0
@export_group("")

const BOARD_SIZE := 8
const CELL_SIZE := 60
const PIECE_SCALE := Vector2(1.8, 1.8)
const MOVE_TIME := 0.22
const HOLD_SECONDS := 1.0
const BOT_THINK_DELAY := 0.35
const FOG_TEXT := "Туман надвигается..."
const MUSIC_FADE_SECONDS := 2.5

const LIGHT_COLOR := Color("#F0D9B5")
const DARK_COLOR := Color("#B58863")
const SELECTED_COLOR := Color("#E8C547")
const LAST_MOVE_COLOR := Color("#A5A5A5")
const HINT_COLOR := Color("#55B88A")

## Имя анимации для каждой фигуры в префабах.
const PIECE_ANIM := {
	BossChessBoard.PAWN: "Пешка_Б",
	BossChessBoard.KNIGHT: "Конь_Б",
	BossChessBoard.BISHOP: "Слон_Б",
	BossChessBoard.ROOK: "Башня_Б",
	BossChessBoard.QUEEN: "Ферзь_Б",
	BossChessBoard.KING: "Король_Б",
	BossChessBoard.MAGISTER: "Магистр_Ч",
	BossChessBoard.BANNERMAN: "Знаменосец_Ч",
	BossChessBoard.CHEVALIER: "Рыцарь_Ч",
	BossChessBoard.COMMANDER: "Командор_Ч",
	BossChessBoard.HAWK: "Ястреб_Ч",
	BossChessBoard.TURCOPOLE: "Туркопол_Ч",
}

var model: BossChessBoard = null
var cell_buttons: Array[Button] = []      # индекс = клетка 0..63
var sprites: Array = []                   # индекс = клетка, AnimatedSprite2D или null
var player_scene: PackedScene = null
var board_notation: BoardNotation = null
var opponent_card: OpponentCard = null
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

var selected_sq: int = -1
var selected_moves: Array[int] = []
var hint_squares: Array[int] = []
var last_from: int = -1
var last_to: int = -1

var busy: bool = false
var game_over: bool = false
var stats_recorded: bool = false
var generation: int = 0                   # растёт при рестарте и прерывает старые await

var shotgun_out: bool = false
var _hold_timer: SceneTreeTimer = null
var _hold_fired: bool = false

var promotion_popup: PopupPanel = null
var pending_promotion_moves: Array[int] = []

var fog_music_active: bool = false
var fog_started: bool = false
var fog_level: float = 0.0                 # 0 — тумана нет, 1 — клетки полностью затемнены
var fog_tween: Tween = null
var visibility: PackedByteArray = PackedByteArray()   # 1 — клетка видна игроку

# Бот: память о фигурах игрока (последние известные позиции) и потоки поиска.
var bot_memory: PackedInt32Array = PackedInt32Array()
var bot_ctx: BossChessAI.SearchContext = null
var bot_threads: Array[Thread] = []


func _ready() -> void:
	# Защита: в сцену нельзя попасть, не выполнив условия.
	if not BossFights.is_unlocked("chess"):
		call_deferred("_leave")
		return
	GameSession.selected_game = "chess"

	player_scene = GameData.get_chess_scene()
	if order_pieces_scene == null:
		push_error("ChessBoss: не задан order_pieces_scene (префаб фигур Ордена)")

	setup_interface()
	setup_opponent_card()
	setup_last_lost_sprite()
	setup_promotion_dialog()
	if not return_button.pressed.is_connected(_on_return_button_pressed):
		return_button.pressed.connect(_on_return_button_pressed)
	if not restart_button.pressed.is_connected(_on_restart_button_pressed):
		restart_button.pressed.connect(_on_restart_button_pressed)
	start_battle()


func _exit_tree() -> void:
	_stop_bot_threads()
	# Возвращаем обычную фоновую музыку при выходе из боссфайта.
	AudioManager.stop_music_override()


func _on_return_button_pressed() -> void:
	_leave()


func _leave() -> void:
	get_tree().change_scene_to_file(BossFights.RETURN_SCENES["chess"])


func _on_restart_button_pressed() -> void:
	start_battle()


# ------------------------------------------------------------------ запуск битвы

func start_battle() -> void:
	generation += 1
	game_over = false
	busy = false
	stats_recorded = false
	selected_sq = -1
	selected_moves.clear()
	hint_squares.clear()
	last_from = -1
	last_to = -1
	shotgun_out = false
	_hold_timer = null
	_hold_fired = false
	pending_promotion_moves.clear()
	fog_started = false
	fog_level = 0.0
	bot_memory = PackedInt32Array()
	if bot_ctx != null:
		bot_ctx.abort = true   # прерываем поиск прошлой партии
		bot_ctx = null
	if fog_tween != null:
		fog_tween.kill()
		fog_tween = null
	if promotion_popup != null:
		promotion_popup.hide()

	model = BossChessBoard.new()
	model.setup_initial()

	create_board()
	sync_pieces()
	refresh_visibility()
	apply_fog()
	refresh_king_color()
	refresh_last_lost()
	refresh_ammo()
	update_highlights()
	status_label.text = "Ваш ход"

	set_fog_music(false)
	AudioManager.play("game_start")


## Переключает музыку боссфайта: до тумана / после тумана.
func set_fog_music(after_fog: bool) -> void:
	fog_music_active = after_fog
	var stream: AudioStream = music_after_fog if after_fog else music_before_fog
	AudioManager.play_music_override(stream)


# ------------------------------------------------------------------ интерфейс

func setup_interface() -> void:
	board.columns = BOARD_SIZE
	board.add_theme_constant_override("h_separation", 0)
	board.add_theme_constant_override("v_separation", 0)
	board.custom_minimum_size = Vector2(480, 480)
	board.set_anchors_preset(Control.PRESET_CENTER)
	board.offset_left = -240
	board.offset_top = -220
	board.offset_right = 240
	board.offset_bottom = 260
	board_notation = BoardNotation.create_for(board, board_border_width, CELL_SIZE, BOARD_SIZE)
	board_notation.set_flipped(false)


func setup_opponent_card() -> void:
	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	opponent_card.show_player(opponent_name, opponent_avatar)


func setup_last_lost_sprite() -> void:
	if last_lost_sprite == null:
		return
	last_lost_sprite.hide()
	# Если кадры не заданы в сцене — берём их из префаба обычных фигур.
	if last_lost_sprite.sprite_frames == null and player_scene != null:
		var tmp := player_scene.instantiate() as AnimatedSprite2D
		if tmp != null:
			last_lost_sprite.sprite_frames = tmp.sprite_frames
			tmp.free()


func create_board() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()
	cell_buttons.clear()
	sprites.clear()

	for sq in 64:
		var row := sq >> 3
		var column := sq & 7
		var cell := Button.new()
		cell.name = "Cell_%d_%d" % [row, column]
		cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
		cell.focus_mode = Control.FOCUS_NONE
		cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var color: Color = LIGHT_COLOR if (row + column) % 2 == 0 else DARK_COLOR
		cell.set_meta("base_color", color)
		set_cell_color(cell, color)
		cell.pressed.connect(_on_cell_pressed.bind(sq))
		cell.button_down.connect(_on_cell_down.bind(sq))
		cell.button_up.connect(_on_cell_up.bind(sq))
		board.add_child(cell)
		cell_buttons.append(cell)
		sprites.append(null)


func set_cell_color(cell: Button, color: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_border_width_all(0)
	style.set_content_margin_all(0)
	cell.add_theme_stylebox_override("normal", style)
	cell.add_theme_stylebox_override("hover", style)
	cell.add_theme_stylebox_override("pressed", style)
	cell.add_theme_stylebox_override("focus", style)
	cell.add_theme_stylebox_override("disabled", style)


func set_board_enabled(enabled: bool) -> void:
	for cell in cell_buttons:
		cell.disabled = not enabled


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

	var options := {
		"Ферзь": BossChessBoard.QUEEN,
		"Ладья": BossChessBoard.ROOK,
		"Слон": BossChessBoard.BISHOP,
		"Конь": BossChessBoard.KNIGHT,
	}
	for label_text in options:
		var button := Button.new()
		button.text = label_text
		button.custom_minimum_size = Vector2(180, 40)
		button.pressed.connect(_on_promotion_choice.bind(options[label_text]))
		container.add_child(button)


# ------------------------------------------------------------------ спрайты фигур

func make_sprite(piece: int) -> AnimatedSprite2D:
	var scene: PackedScene = order_pieces_scene if BossChessBoard.is_order_piece(piece) else player_scene
	if scene == null:
		return null
	var sprite := scene.instantiate() as AnimatedSprite2D
	if sprite == null:
		return null
	var anim: String = PIECE_ANIM[piece]
	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim):
		push_warning("ChessBoss: в префабе нет анимации '%s'" % anim)
	else:
		sprite.animation = anim
	sprite.frame = 0
	sprite.stop()
	sprite.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	sprite.scale = PIECE_SCALE
	sprite.z_index = 1
	sprite.set_meta("piece_id", piece)
	return sprite


## Приводит спрайты на доске в соответствие с моделью.
func sync_pieces() -> void:
	for sq in 64:
		var want: int = model.cells[sq]
		var have = sprites[sq]
		if have != null and (not is_instance_valid(have) or int(have.get_meta("piece_id")) != want):
			if is_instance_valid(have):
				if have.get_parent() != null:
					have.get_parent().remove_child(have)
				have.queue_free()
			sprites[sq] = null
			have = null
		if want != BossChessBoard.EMPTY and have == null:
			var sprite := make_sprite(want)
			if sprite != null:
				cell_buttons[sq].add_child(sprite)
				sprites[sq] = sprite
	refresh_king_color()


## Король с дробовиком — чёрный.
func refresh_king_color() -> void:
	var ksq := model.find_piece(BossChessBoard.KING)
	if ksq == -1:
		return
	var sprite = sprites[ksq]
	if sprite == null or not is_instance_valid(sprite):
		return
	var anim := "Король_Ч" if shotgun_out else "Король_Б"
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(anim):
		sprite.animation = anim
		sprite.frame = 0
		sprite.stop()


func refresh_last_lost() -> void:
	if last_lost_sprite == null:
		return
	var lost: int = model.last_lost
	if lost == BossChessBoard.EMPTY:
		last_lost_sprite.hide()
		return
	var anim: String = PIECE_ANIM[lost]
	if last_lost_sprite.sprite_frames != null and last_lost_sprite.sprite_frames.has_animation(anim):
		last_lost_sprite.animation = anim
		last_lost_sprite.frame = 0
		last_lost_sprite.stop()
	last_lost_sprite.show()


func refresh_ammo() -> void:
	if ammo_container == null:
		return
	for child in ammo_container.get_children():
		ammo_container.remove_child(child)
		child.queue_free()
	for i in BossChessBoard.AMMO_MAX:
		var icon := TextureRect.new()
		icon.texture = ammo_full_texture if i < model.ammo else ammo_empty_texture
		icon.stretch_mode = TextureRect.STRETCH_KEEP
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ammo_container.add_child(icon)


# ------------------------------------------------------------------ подсветка

func update_highlights() -> void:
	for sq in 64:
		var cell := cell_buttons[sq]
		var color: Color = cell.get_meta("base_color")
		if not is_visible_square(sq):
			# Скрытая клетка: подсветок нет, цвет зависит от силы тумана.
			color = color.lerp(fog_color, fog_level)
		elif sq == selected_sq:
			color = SELECTED_COLOR
		elif sq == last_from or sq == last_to:
			color = LAST_MOVE_COLOR
		set_cell_color(cell, color)
		update_marker(cell, sq)


func update_marker(cell: Button, sq: int) -> void:
	var marker := cell.get_node_or_null("MoveMarker") as Panel
	if not show_move_hints or not hint_squares.has(sq):
		if marker != null:
			marker.visible = false
		return
	if marker == null:
		marker = Panel.new()
		marker.name = "MoveMarker"
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.z_index = 10
		cell.add_child(marker)
	marker.visible = true

	var style := StyleBoxFlat.new()
	marker.anchor_left = 0.5
	marker.anchor_top = 0.5
	marker.anchor_right = 0.5
	marker.anchor_bottom = 0.5
	# В тумане скрытая клетка выглядит пустой, даже если там стоит враг.
	if model.cells[sq] == BossChessBoard.EMPTY or not is_visible_square(sq):
		style.bg_color = HINT_COLOR
		style.set_corner_radius_all(7)
		marker.offset_left = -7
		marker.offset_top = -7
		marker.offset_right = 7
		marker.offset_bottom = 7
	else:
		style.bg_color = Color.TRANSPARENT
		style.set_border_width_all(3)
		style.border_color = HINT_COLOR
		style.set_corner_radius_all(30)
		marker.offset_left = -30
		marker.offset_top = -30
		marker.offset_right = 30
		marker.offset_bottom = 30
	marker.add_theme_stylebox_override("panel", style)


# ------------------------------------------------------------------ ввод игрока

func can_player_act() -> bool:
	return not busy and not game_over and model.white_to_move


func select_square(sq: int) -> void:
	selected_sq = sq
	selected_moves.clear()
	hint_squares.clear()
	var piece: int = model.cells[sq]
	if piece == BossChessBoard.KING and shotgun_out:
		hint_squares = model.shot_targets()
	else:
		for m in model.generate_moves(true):
			if BossChessBoard.mv_from(m) == sq:
				selected_moves.append(m)
				hint_squares.append(BossChessBoard.mv_to(m))
	update_highlights()


func deselect() -> void:
	selected_sq = -1
	selected_moves.clear()
	hint_squares.clear()
	update_highlights()


func _on_cell_pressed(sq: int) -> void:
	# Нажатие, завершающее долгое удержание короля, ходом не считается.
	if _hold_fired:
		return
	if not can_player_act():
		return

	var piece: int = model.cells[sq]

	if selected_sq == -1:
		if BossChessBoard.is_player_piece(piece):
			select_square(sq)
		return

	if selected_sq == sq:
		deselect()
		return

	var selected_piece: int = model.cells[selected_sq]

	# Король с дробовиком: нажатие на врага в зоне — выстрел, на пустую клетку — ничего.
	if selected_piece == BossChessBoard.KING and shotgun_out:
		if hint_squares.has(sq):
			var shot := BossChessBoard.make_move(selected_sq, sq, BossChessBoard.K_SHOT)
			deselect()
			execute_move(shot)
		elif BossChessBoard.is_player_piece(piece):
			select_square(sq)
		return

	# Другая своя фигура — переключаем выделение.
	if BossChessBoard.is_player_piece(piece):
		select_square(sq)
		return

	# Ход.
	var candidates: Array[int] = []
	for m in selected_moves:
		if BossChessBoard.mv_to(m) == sq:
			candidates.append(m)
	if candidates.is_empty():
		deselect()
		return

	# Превращение пешки: несколько ходов с разными promo.
	if candidates.size() > 1 and BossChessBoard.mv_promo(candidates[0]) != 0:
		pending_promotion_moves = candidates
		deselect()
		promotion_popup.popup_centered()
		return

	# Совпадение рокировки и хода «как ладья»: предпочитаем рокировку/обычный ход.
	var chosen: int = candidates[0]
	for m in candidates:
		if BossChessBoard.mv_kind(m) < BossChessBoard.mv_kind(chosen):
			chosen = m
	deselect()
	execute_move(chosen)


func _on_promotion_choice(promo: int) -> void:
	promotion_popup.hide()
	for m in pending_promotion_moves:
		if BossChessBoard.mv_promo(m) == promo:
			pending_promotion_moves.clear()
			if can_player_act():
				execute_move(m)
			return
	pending_promotion_moves.clear()


# ------------------------------------------------------------------ дробовик (удержание короля)

func _on_cell_down(sq: int) -> void:
	_cancel_hold()
	if not can_player_act():
		return
	if model.cells[sq] != BossChessBoard.KING:
		return
	var timer := get_tree().create_timer(HOLD_SECONDS)
	_hold_timer = timer
	timer.timeout.connect(_on_hold_finished.bind(timer, sq))


func _on_cell_up(_sq: int) -> void:
	_cancel_hold()
	# Флаг гасим в конце кадра: «pressed» от этого же отпускания уже обработан.
	if _hold_fired:
		call_deferred("_clear_hold_fired")


func _clear_hold_fired() -> void:
	_hold_fired = false


func _cancel_hold() -> void:
	_hold_timer = null


func _on_hold_finished(timer: SceneTreeTimer, sq: int) -> void:
	if timer != _hold_timer:
		return  # удержание отменено
	_hold_timer = null
	if not can_player_act() or model.cells[sq] != BossChessBoard.KING:
		return
	if model.ammo <= 0:
		return
	_hold_fired = true
	toggle_shotgun(sq)


func toggle_shotgun(king_sq: int) -> void:
	shotgun_out = not shotgun_out
	AudioManager.play("shotgun_draw" if shotgun_out else "shotgun_holster")
	status_label.text = "Король достал\nдробовик" if shotgun_out else "Король убрал\nдробовик"
	refresh_king_color()
	select_square(king_sq)


# ------------------------------------------------------------------ выполнение хода

func execute_move(move: int) -> void:
	if busy or game_over:
		return
	busy = true
	var gen := generation
	var from := BossChessBoard.mv_from(move)
	var to := BossChessBoard.mv_to(move)
	var kind := BossChessBoard.mv_kind(move)
	var mover: int = model.cells[from]
	var is_capture: bool = model.cells[to] != BossChessBoard.EMPTY
	var is_player_move: bool = BossChessBoard.is_player_piece(mover)

	last_from = from
	last_to = to
	if kind == BossChessBoard.K_SHOT:
		last_from = -1
		last_to = to

	# Фигура Ордена, ходящая из тумана, не должна быть видна во время хода.
	var visible_during: bool = is_player_move or is_visible_square(from)

	# Анимация.
	match kind:
		BossChessBoard.K_SHOT:
			pass
		BossChessBoard.K_CASTLE_K:
			await animate_moves([[60, 62], [63, 61]])
		BossChessBoard.K_CASTLE_Q:
			await animate_moves([[60, 58], [56, 59]])
		_:
			await animate_moves([[from, to]], visible_during)
	if gen != generation:
		return

	model.apply(move)
	sync_pieces()
	refresh_visibility()
	apply_fog()
	refresh_last_lost()
	refresh_ammo()

	# После выстрела патроны могли кончиться — дробовик убирается сам.
	if shotgun_out and model.ammo <= 0:
		shotgun_out = false
		refresh_king_color()
	# Любой ход игрока, кроме выстрела, убирает дробовик (король чёрным не остаётся).
	if is_player_move and kind != BossChessBoard.K_SHOT and shotgun_out:
		shotgun_out = false
		AudioManager.play("shotgun_holster")
		refresh_king_color()

	play_move_sound(kind, is_capture, BossChessBoard.mv_promo(move) != 0)
	update_highlights()

	var res := model.result()
	if res != BossChessBoard.ONGOING:
		finish_battle(res)
		return

	# Сруб первой главной фигуры запускает вторую фазу (туман).
	if not fog_started and model.main_count() == 1:
		await start_fog_phase()
		if gen != generation:
			return

	busy = false
	if model.white_to_move:
		status_label.text = "Ваш ход"
	else:
		status_label.text = "Ход Ордена"
		bot_turn()


func play_move_sound(kind: int, is_capture: bool, is_promotion: bool) -> void:
	if kind == BossChessBoard.K_SHOT:
		AudioManager.play("shotgun")
	elif kind == BossChessBoard.K_CASTLE_K or kind == BossChessBoard.K_CASTLE_Q:
		AudioManager.play("castle")
	elif is_promotion:
		AudioManager.play("promotion")
	else:
		AudioManager.play("capture" if is_capture else "move")


## Плавно двигает спрайты (пары [откуда, куда]). Ждёт завершения первой пары.
func animate_moves(pairs: Array, visible_during: bool = true) -> void:
	var first_tween: Tween = null
	for pair in pairs:
		var tween := start_sprite_tween(pair[0], pair[1], visible_during)
		if first_tween == null:
			first_tween = tween
	if first_tween != null:
		await first_tween.finished


func start_sprite_tween(from_sq: int, to_sq: int, visible_during: bool = true) -> Tween:
	var sprite = sprites[from_sq]
	if sprite == null or not is_instance_valid(sprite):
		return null
	var from_cell := cell_buttons[from_sq]
	var to_cell := cell_buttons[to_sq]

	# Срубленная фигура исчезает сразу.
	var captured = sprites[to_sq]
	if captured != null and captured != sprite and is_instance_valid(captured):
		if captured.get_parent() != null:
			captured.get_parent().remove_child(captured)
		captured.queue_free()
		sprites[to_sq] = null

	from_cell.remove_child(sprite)
	to_cell.add_child(sprite)
	sprites[from_sq] = null
	sprites[to_sq] = sprite
	sprite.visible = visible_during

	var start: Vector2 = from_cell.global_position + from_cell.size / 2.0
	sprite.position = start - to_cell.global_position
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(sprite, "position", to_cell.size / 2.0, MOVE_TIME)
	return tween


# ------------------------------------------------------------------ бот

func bot_turn() -> void:
	busy = true
	var gen := generation
	await get_tree().create_timer(BOT_THINK_DELAY).timeout
	if gen != generation or game_over:
		return

	var belief := build_bot_belief()
	var move: int = await compute_bot_move(belief, gen)
	if gen != generation or game_over:
		return
	if move == -1:
		# Ходов нет — Орден проиграл.
		finish_battle(BossChessBoard.PLAYER_WIN)
		return
	busy = false
	execute_move(move)


## Доска знаний бота: свои фигуры точно, фигуры игрока — только видимые боту
## или запомненные на клетках, которые бот сейчас не видит. До тумана бот видит всё.
func build_bot_belief() -> BossChessBoard:
	var belief := model.clone()
	if bot_memory.size() != 64:
		bot_memory.resize(64)
	var vis := model.visible_squares(false)
	for sq in 64:
		var seen: bool = not fog_started or vis[sq] == 1
		if seen:
			var p: int = model.cells[sq]
			bot_memory[sq] = p if BossChessBoard.is_player_piece(p) else BossChessBoard.EMPTY
		else:
			# На скрытой клетке бот знает только то, что запомнил.
			belief.cells[sq] = bot_memory[sq]
	return belief


## Запускает поиск в отдельном потоке (интерфейс не подвисает) и ждёт результат.
func compute_bot_move(belief: BossChessBoard, gen: int) -> int:
	var ctx := BossChessAI.SearchContext.new()
	bot_ctx = ctx
	var thread := Thread.new()
	bot_threads.append(thread)
	thread.start(BossChessAI.pick_move.bind(belief, ctx))
	while thread.is_alive():
		await get_tree().process_frame
	var result: int = -1
	if thread.is_started():
		result = thread.wait_to_finish()
	bot_threads.erase(thread)
	if gen != generation:
		return -1
	return result


func _stop_bot_threads() -> void:
	if bot_ctx != null:
		bot_ctx.abort = true
	for thread in bot_threads:
		if thread.is_started():
			thread.wait_to_finish()
	bot_threads.clear()


# ------------------------------------------------------------------ итог

func finish_battle(res: int) -> void:
	game_over = true
	busy = true
	deselect()
	reveal_all()
	AudioManager.fade_out_music_override(MUSIC_FADE_SECONDS)
	set_board_enabled(false)

	var outcome := "draw"
	match res:
		BossChessBoard.PLAYER_WIN:
			status_label.text = "Победа!\nТеневой Орден повержен"
			outcome = "win"
			AudioManager.play("checkmate")
		BossChessBoard.ORDER_WIN:
			status_label.text = "Поражение!\nВаш король пал"
			outcome = "loss"
			AudioManager.play("game_end")
		_:
			status_label.text = "Теневой орден отступил"
			AudioManager.play("stalemate")

	if stats_recorded:
		return
	stats_recorded = true
	PlayerStats.record_game("chess", "boss", "bot", outcome, "boss")
	if outcome == "win":
		GameData.unlock_achievement("chess_boss_win")


# ------------------------------------------------------------------ туман войны

func is_visible_square(sq: int) -> bool:
	return not fog_started or visibility.size() != 64 or visibility[sq] == 1


func refresh_visibility() -> void:
	visibility = model.visible_squares(true)


## Применяет туман: затемняет скрытые клетки и прячет на них фигуры Ордена.
func apply_fog() -> void:
	for sq in 64:
		var hidden: bool = fog_started and not is_visible_square(sq)
		if hidden:
			var cell := cell_buttons[sq]
			var base: Color = cell.get_meta("base_color")
			set_cell_color(cell, base.lerp(fog_color, fog_level))
		var sprite = sprites[sq]
		if sprite == null or not is_instance_valid(sprite):
			continue
		if BossChessBoard.is_order_piece(int(sprite.get_meta("piece_id"))):
			if hidden:
				sprite.modulate.a = 1.0 - fog_level
				sprite.visible = fog_level < 1.0
			else:
				sprite.modulate.a = 1.0
				sprite.visible = true


func _set_fog_level(value: float) -> void:
	fog_level = value
	apply_fog()


## Переход ко второй фазе: 5 секунд ходы остановлены, клетки плавно темнеют.
func start_fog_phase() -> void:
	var gen := generation
	fog_started = true
	fog_level = 0.0
	refresh_visibility()
	status_label.text = FOG_TEXT
	set_fog_music(true)
	update_highlights()

	fog_tween = create_tween()
	fog_tween.tween_method(_set_fog_level, 0.0, 1.0, fog_duration)
	await fog_tween.finished
	if gen != generation:
		return
	fog_tween = null
	fog_level = 1.0
	update_highlights()
	apply_fog()


## В конце партии туман исчезает: показываем всю доску.
func reveal_all() -> void:
	if not fog_started:
		return
	if fog_tween != null:
		fog_tween.kill()
		fog_tween = null
	visibility = PackedByteArray()
	visibility.resize(64)
	visibility.fill(1)
	fog_level = 0.0
	apply_fog()
	update_highlights()
