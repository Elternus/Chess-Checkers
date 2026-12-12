extends Control
## Боссфайт «Железный легион» (шашки). Правила и ходы — в BossCheckersBoard,
## бот — в BossCheckersAI, этот скрипт отвечает за доску на экране, ввод, приказы,
## Баллисту, резерв, вторую фазу и итог партии.

@export_group("Доска")
## Ширина чёрной окантовки с буквами и цифрами вокруг доски (не больше 30).
@export var board_border_width: float = 15.0
@export var board: GridContainer
@export_group("Интерфейс")
@export var status_label: Label
@export var return_button: Button
@export var restart_button: Button
## Сколько шашек осталось в резерве Легиона.
@export var reserve_label: Label
@export var reserve_label_format: String = "Резерв: %d"
@export_group("Соперник")
@export var opponent_rect: TextureRect
@export var opponent_label: Label
@export var opponent_avatar: Texture2D
@export var opponent_name: String = "Железный легион"
@export_group("Приказы")
@export var rush_button: Button
@export var rush_label: Label
@export var bastion_button: Button
@export var bastion_label: Label
@export var breach_button: Button
@export var breach_label: Label
## Сколько раз за битву можно использовать каждый приказ.
@export var order_uses: int = 1
@export var order_label_format: String = "%d"
## Цвет кнопки включённого приказа.
@export var order_active_color: Color = Color("#FFE066")
@export_group("Баллиста")
## Прицел поверх отмеченной шашки (если не задан — красное кольцо).
@export var crosshair_texture: Texture2D
@export_group("Префабы")
## Префаб фигур Легиона. Анимации: Легионер, Легионер_Д, Щитоносец, Центурион, Баллиста, Знамя.
@export var legion_pieces_scene: PackedScene
@export_group("Цвета")
## Клетка с шашкой Легиона, защищённой Знаменем.
@export var banner_protected_color: Color = Color("#FFE24D")
## Светлые и тёмные клетки во второй фазе (плавно краснеют до этих цветов).
@export var phase2_light_color: Color = Color("#E3A3A3")
@export var phase2_dark_color: Color = Color("#8E3030")
@export_group("Музыка")
@export var music_phase1: AudioStream
@export var music_phase2: AudioStream
@export_group("Правила (можно менять)")
@export var reserve_start: int = 6
@export var quiet_moves_limit: int = 15
@export var ballista_interval: int = 6
@export var ballista_interval_phase2: int = 3
@export var spawn_interval: int = 4
@export var spawn_interval_phase2: int = 2
@export var bastion_turns: int = 2
@export var phase2_duration: float = 5.0
@export_group("")

const BOARD_SIZE := 8
const CELL_SIZE := 60
const PIECE_SCALE := Vector2(1.8, 1.8)
const MOVE_ANIM_TIME := 0.22
const LEGION_THINK_DELAY := 0.3
const MUSIC_FADE_SECONDS := 2.5

const LIGHT_COLOR := Color("#F0D9B5")
const DARK_COLOR := Color("#B58863")
const SELECT_COLOR := Color("#E8C547")
const LAST_MOVE_COLOR := Color("#A5A5A5")
const HINT_COLOR := Color("#55B88A")
const PHASE2_TEXT := "Знамя пало!"

const LEGION_ANIM := {
	BossCheckersBoard.LEGIONARY: "Легионер",
	BossCheckersBoard.LEGION_KING: "Легионер_Д",
	BossCheckersBoard.SHIELD: "Щитоносец",
	BossCheckersBoard.CENTURION: "Центурион",
	BossCheckersBoard.BALLISTA: "Баллиста",
	BossCheckersBoard.BANNER: "Знамя",
}
const BALLISTA_CHARGED_ANIM := "Баллиста_З"   # заряженная: есть отмеченная цель
const WHITE_MAN_ANIM := "Шашка_Б"
const WHITE_KING_ANIM := "Дамка_Б"
const BASTION_MAN_ANIM := "Шашка_Ч"
const BASTION_KING_ANIM := "Дамка_Ч"

var model: BossCheckersBoard = null
var rng := RandomNumberGenerator.new()
var checker_scene: PackedScene = null
var board_notation: BoardNotation = null
var opponent_card: OpponentCard = null
var show_move_hints: bool = GameData.get_value(GameData.SHOW_HINTS)

var cells: Array[Button] = []
var piece_nodes: Array = []
var crosshair_node: Control = null

var legal_moves: Array[Dictionary] = []
var forced_capture: bool = false
var selected_idx: int = -1
var selected_prefix: Array[int] = []
var last_from: int = -1
var last_to: int = -1

var busy: bool = false
var game_over: bool = false
var generation: int = 0
var stats_recorded: bool = false
var position_counts: Dictionary = {}

var orders_left: Dictionary = {}
var order_mode: String = ""          # "", "rush", "bastion"

var phase2_started: bool = false
var phase2_level: float = 0.0
var phase2_tween: Tween = null

var bot_ctx: BossCheckersAI.SearchContext = null
var bot_threads: Array[Thread] = []


func _ready() -> void:
	# Защита: в сцену нельзя попасть, не выполнив условия.
	if not BossFights.is_unlocked("checkers"):
		call_deferred("_leave")
		return
	GameSession.selected_game = "checkers"
	rng.randomize()

	checker_scene = GameData.get_checkers_scene()
	if legion_pieces_scene == null:
		push_error("CheckersBoss: не задан legion_pieces_scene (префаб фигур Легиона)")

	setup_interface()
	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	opponent_card.show_player(opponent_name, opponent_avatar)

	if not return_button.pressed.is_connected(_on_return_button_pressed):
		return_button.pressed.connect(_on_return_button_pressed)
	if not restart_button.pressed.is_connected(_on_restart_button_pressed):
		restart_button.pressed.connect(_on_restart_button_pressed)
	if rush_button != null:
		rush_button.pressed.connect(_on_rush_pressed)
	if bastion_button != null:
		bastion_button.pressed.connect(_on_bastion_pressed)
	if breach_button != null:
		breach_button.pressed.connect(_on_breach_pressed)

	start_battle()


func _exit_tree() -> void:
	_stop_bot_threads()
	# Возвращаем обычную фоновую музыку при выходе из боссфайта.
	AudioManager.stop_music_override()


func _on_return_button_pressed() -> void:
	_leave()


func _leave() -> void:
	get_tree().change_scene_to_file(BossFights.RETURN_SCENES["checkers"])


func _on_restart_button_pressed() -> void:
	start_battle()


# ------------------------------------------------------------------ запуск битвы

func start_battle() -> void:
	generation += 1
	game_over = false
	busy = false
	stats_recorded = false
	selected_idx = -1
	selected_prefix.clear()
	last_from = -1
	last_to = -1
	order_mode = ""
	phase2_started = false
	phase2_level = 0.0
	if phase2_tween != null:
		phase2_tween.kill()
		phase2_tween = null
	if bot_ctx != null:
		bot_ctx.abort = true   # прерываем поиск прошлой партии
		bot_ctx = null
	position_counts.clear()
	orders_left = {"rush": order_uses, "bastion": order_uses, "breach": order_uses}

	model = BossCheckersBoard.new()
	model.configure({
		"start_reserve": reserve_start,
		"ballista_interval": ballista_interval,
		"ballista_interval_phase2": ballista_interval_phase2,
		"spawn_interval": spawn_interval,
		"spawn_interval_phase2": spawn_interval_phase2,
		"bastion_turns": bastion_turns,
		"quiet_moves_limit": quiet_moves_limit,
	})
	model.setup_initial()

	create_board()
	sync_pieces()
	update_crosshair()
	recompute_legal()
	refresh_reserve()
	refresh_orders_ui()
	update_highlights()
	update_status()
	register_position()

	set_phase_music(false)
	AudioManager.play("game_start")


func set_phase_music(after_phase2: bool) -> void:
	AudioManager.play_music_override(music_phase2 if after_phase2 else music_phase1)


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


func create_board() -> void:
	for child in board.get_children():
		board.remove_child(child)
		child.queue_free()
	cells.clear()
	piece_nodes.clear()
	crosshair_node = null

	for row in BOARD_SIZE:
		for column in BOARD_SIZE:
			var index: int = row * BOARD_SIZE + column
			var cell := Button.new()
			cell.name = "Cell_%d_%d" % [row, column]
			cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
			cell.focus_mode = Control.FOCUS_NONE
			cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			set_cell_color(cell, base_color_for(index))
			cell.pressed.connect(_on_cell_pressed.bind(index))
			board.add_child(cell)
			cells.append(cell)
			piece_nodes.append(null)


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
	for cell in cells:
		cell.disabled = not enabled


## Цвет клетки без подсветок; во второй фазе светлые и тёмные клетки плавно меняются.
func base_color_for(index: int) -> Color:
	var light: bool = ((index >> 3) + (index & 7)) % 2 == 0
	var base: Color = LIGHT_COLOR if light else DARK_COLOR
	var target: Color = phase2_light_color if light else phase2_dark_color
	return base.lerp(target, phase2_level)


func refresh_reserve() -> void:
	if reserve_label != null:
		reserve_label.text = reserve_label_format % model.reserve


# ------------------------------------------------------------------ шашки на доске

func look_key(value: int, bastioned: bool) -> int:
	return value * 4 + (1 if bastioned else 0)


func animation_for(value: int, bastioned: bool) -> String:
	# Для Баллисты флаг означает «заряжена».
	if value == BossCheckersBoard.BALLISTA and bastioned:
		return BALLISTA_CHARGED_ANIM
	if value < 0:
		return LEGION_ANIM.get(value, "")
	if value == BossCheckersBoard.KING:
		return BASTION_KING_ANIM if bastioned else WHITE_KING_ANIM
	return BASTION_MAN_ANIM if bastioned else WHITE_MAN_ANIM


func spawn_piece(cell: Button, value: int, bastioned: bool) -> Node:
	var scene: PackedScene = legion_pieces_scene if value < 0 else checker_scene
	if scene == null:
		return null
	var instance := scene.instantiate()
	var sprite := find_animated_sprite(instance)
	if sprite == null:
		push_error("CheckersBoss: в префабе не найден AnimatedSprite2D.")
		instance.queue_free()
		return null
	var anim := animation_for(value, bastioned)
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(anim):
		sprite.animation = anim
	else:
		push_warning("CheckersBoss: в префабе нет анимации '%s'" % anim)
	sprite.frame = 0
	sprite.stop()

	var visual := visual_of(instance)
	visual.position = Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	visual.scale = PIECE_SCALE
	visual.z_index = 1
	instance.set_meta("look", look_key(value, bastioned))
	cell.add_child(instance)
	return instance


func visual_of(instance: Node) -> Node2D:
	if instance is Node2D:
		return instance as Node2D
	return find_animated_sprite(instance)


func find_animated_sprite(node: Node) -> AnimatedSprite2D:
	if node is AnimatedSprite2D:
		return node as AnimatedSprite2D
	for child in node.get_children():
		var found := find_animated_sprite(child)
		if found != null:
			return found
	return null


func remove_piece_node(index: int) -> void:
	var node = piece_nodes[index]
	piece_nodes[index] = null
	if node != null and is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.queue_free()


## Приводит шашки на экране в соответствие с моделью.
func sync_pieces() -> void:
	for i in 64:
		var value: int = model.cells[i]
		# Для белых флаг — Бастион, для Баллисты — «заряжена» (есть отмеченная цель).
		var bastioned: bool = (value > 0 and model.bastion[i] > 0) \
			or (value == BossCheckersBoard.BALLISTA and model.marked_sq != -1)
		var want: int = look_key(value, bastioned) if value != 0 else 0
		var node = piece_nodes[i]
		if node != null and (not is_instance_valid(node) or int(node.get_meta("look")) != want):
			remove_piece_node(i)
			node = null
		if value != 0 and node == null:
			piece_nodes[i] = spawn_piece(cells[i], value, bastioned)


func update_crosshair() -> void:
	if crosshair_node != null and is_instance_valid(crosshair_node):
		if crosshair_node.get_parent() != null:
			crosshair_node.get_parent().remove_child(crosshair_node)
		crosshair_node.queue_free()
	crosshair_node = null
	if model.marked_sq == -1:
		return

	if crosshair_texture != null:
		var icon := TextureRect.new()
		icon.texture = crosshair_texture
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.z_index = 20
		crosshair_node = icon
	else:
		var ring := Panel.new()
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.set_anchors_preset(Control.PRESET_CENTER)
		ring.offset_left = -26
		ring.offset_top = -26
		ring.offset_right = 26
		ring.offset_bottom = 26
		ring.z_index = 20
		var style := StyleBoxFlat.new()
		style.bg_color = Color.TRANSPARENT
		style.set_border_width_all(4)
		style.border_color = Color("#E53935")
		style.set_corner_radius_all(26)
		ring.add_theme_stylebox_override("panel", style)
		crosshair_node = ring
	cells[model.marked_sq].add_child(crosshair_node)


# ------------------------------------------------------------------ подсветка

func update_highlights() -> void:
	var targets := get_next_targets()
	for i in 64:
		var cell := cells[i]
		var color: Color = base_color_for(i)
		if i == last_from or i == last_to:
			color = LAST_MOVE_COLOR
		if model.is_banner_protected(i):
			color = banner_protected_color
		if i == selected_idx or selected_prefix.has(i):
			color = SELECT_COLOR
		set_cell_color(cell, color)
		update_hint_marker(cell, show_move_hints and targets.has(i))


func update_hint_marker(cell: Button, is_visible_now: bool) -> void:
	var marker := cell.get_node_or_null("MoveMarker") as Panel
	if not is_visible_now:
		if marker != null:
			marker.visible = false
		return
	if marker == null:
		marker = Panel.new()
		marker.name = "MoveMarker"
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.z_index = 10
		marker.anchor_left = 0.5
		marker.anchor_top = 0.5
		marker.anchor_right = 0.5
		marker.anchor_bottom = 0.5
		marker.offset_left = -7
		marker.offset_top = -7
		marker.offset_right = 7
		marker.offset_bottom = 7
		var style := StyleBoxFlat.new()
		style.bg_color = HINT_COLOR
		style.set_corner_radius_all(7)
		marker.add_theme_stylebox_override("panel", style)
		cell.add_child(marker)
	marker.visible = true


func update_status() -> void:
	if game_over:
		return
	if not model.white_to_move:
		status_label.text = "Ход Легиона"
		return
	match order_mode:
		"rush":
			status_label.text = "Рывок:\nвыберите шашку"
			return
		"bastion":
			status_label.text = "Бастион:\nвыберите шашку"
			return
	var text := "Ваш ход"
	if forced_capture:
		text += ". Нужно бить"
	if model.breach:
		text += "\nПробой активен"
	elif model.marked_sq != -1:
		text += "\nБаллиста целится!"
	status_label.text = text


# ------------------------------------------------------------------ ввод игрока

func can_act() -> bool:
	return not game_over and not busy and model.white_to_move


func recompute_legal() -> void:
	legal_moves = model.get_legal_moves(true)
	forced_capture = not legal_moves.is_empty() and not (legal_moves[0]["captured"] as Array).is_empty()


func _on_cell_pressed(index: int) -> void:
	if not can_act():
		return

	# Приказ «Бастион»: выбираем шашку, которую нужно защитить.
	if order_mode == "bastion":
		var v: int = model.cells[index]
		if v > 0 and model.bastion[index] <= 0:
			use_bastion(index)
		return

	if selected_idx != -1:
		var candidates: Array[Dictionary] = []
		for move in legal_moves:
			if move_matches_prefix(move) and int((move["path"] as Array)[selected_prefix.size()]) == index:
				candidates.append(move)

		if not candidates.is_empty():
			selected_prefix.append(index)
			for move in candidates:
				if (move["path"] as Array).size() == selected_prefix.size():
					perform_move(move)
					return
			update_highlights()
			return

		if index == selected_idx:
			clear_selection()
			return

	var value: int = model.cells[index]
	if value > 0:
		for move in legal_moves:
			if int(move["from"]) == index:
				selected_idx = index
				selected_prefix.clear()
				update_highlights()
				return
		# Шашка есть, но ходить ей нельзя (например, обязательно бить другой).
		clear_selection()
		return

	# Нажатие на шашку Легиона: объясняем, почему её нельзя срубить.
	if value < 0 and selected_idx == -1:
		if model.is_banner_protected(index):
			status_label.text = "Знамя защищает\nэту шашку"
		elif value == BossCheckersBoard.SHIELD:
			status_label.text = "Щитоносец защищён\nот удара спереди"

	clear_selection()


func move_matches_prefix(move: Dictionary) -> bool:
	if int(move["from"]) != selected_idx:
		return false
	var path: Array = move["path"]
	if path.size() <= selected_prefix.size():
		return false
	for i in selected_prefix.size():
		if int(path[i]) != selected_prefix[i]:
			return false
	return true


func clear_selection() -> void:
	selected_idx = -1
	selected_prefix.clear()
	update_highlights()


func get_next_targets() -> Array[int]:
	var targets: Array[int] = []
	if selected_idx == -1:
		return targets
	for move in legal_moves:
		if move_matches_prefix(move):
			var square: int = int((move["path"] as Array)[selected_prefix.size()])
			if not targets.has(square):
				targets.append(square)
	return targets


# ------------------------------------------------------------------ приказы

func refresh_orders_ui() -> void:
	var my_turn: bool = not game_over and not busy and model != null and model.white_to_move
	var free_to_order: bool = my_turn and not forced_capture and not model.breach
	_set_order_ui(rush_button, rush_label, int(orders_left.get("rush", 0)), free_to_order, order_mode == "rush")
	_set_order_ui(bastion_button, bastion_label, int(orders_left.get("bastion", 0)), free_to_order, order_mode == "bastion")
	_set_order_ui(breach_button, breach_label, int(orders_left.get("breach", 0)), my_turn, model.breach)


func _set_order_ui(button: Button, label: Label, count: int, enabled: bool, active: bool) -> void:
	if button != null:
		button.disabled = not (enabled and (count > 0 or active))
		button.self_modulate = order_active_color if active else Color.WHITE
	if label != null:
		label.text = order_label_format % count


func cancel_order_mode() -> void:
	if order_mode == "":
		return
	order_mode = ""
	recompute_legal()
	clear_selection()
	refresh_orders_ui()
	update_status()


func _on_rush_pressed() -> void:
	if not can_act():
		return
	if order_mode == "rush":
		cancel_order_mode()
		return
	if int(orders_left["rush"]) <= 0 or forced_capture or model.breach:
		return
	var rush_moves := model.get_rush_moves()
	if rush_moves.is_empty():
		status_label.text = "Рывок\nневозможен"
		return
	cancel_order_mode()
	order_mode = "rush"
	legal_moves = rush_moves
	clear_selection()
	refresh_orders_ui()
	update_status()


func _on_bastion_pressed() -> void:
	if not can_act():
		return
	if order_mode == "bastion":
		cancel_order_mode()
		return
	if int(orders_left["bastion"]) <= 0 or forced_capture or model.breach:
		return
	cancel_order_mode()
	order_mode = "bastion"
	clear_selection()
	refresh_orders_ui()
	update_status()


## «Пробой»: повторное нажатие до хода отменяет приказ и возвращает его.
func _on_breach_pressed() -> void:
	if not can_act():
		return
	cancel_order_mode()
	if model.breach:
		model.breach = false
		orders_left["breach"] = int(orders_left["breach"]) + 1
	else:
		if int(orders_left["breach"]) <= 0:
			return
		orders_left["breach"] = int(orders_left["breach"]) - 1
		model.breach = true
		AudioManager.play("order_given")
	recompute_legal()
	clear_selection()
	refresh_orders_ui()
	update_status()


func use_bastion(index: int) -> void:
	orders_left["bastion"] = int(orders_left["bastion"]) - 1
	order_mode = ""
	busy = true
	AudioManager.play("order_given")
	model.apply_bastion(index)
	selected_idx = -1
	selected_prefix.clear()
	sync_pieces()
	update_highlights()
	refresh_orders_ui()
	await after_player_action({})


# ------------------------------------------------------------------ выполнение хода

func perform_move(move: Dictionary) -> void:
	var gen := generation
	busy = true
	var by_player: bool = model.white_to_move
	selected_idx = -1
	selected_prefix.clear()

	if String(move.get("order", "")) == "rush":
		orders_left["rush"] = int(orders_left["rush"]) - 1
		order_mode = ""
		AudioManager.play("order_given")

	var info := model.apply_move(move)
	var captured_count: int = int(info["captured_count"])
	if captured_count > 1:
		AudioManager.play("multi_capture")
	elif captured_count == 1:
		AudioManager.play("capture")
	else:
		AudioManager.play("move")
	if bool(info["promoted"]):
		AudioManager.play("promotion")

	last_from = int(move["from"])
	last_to = int((move["path"] as Array).back())
	update_highlights()
	refresh_orders_ui()

	await animate_move(move)
	if gen != generation or not is_inside_tree():
		return

	sync_pieces()
	update_crosshair()
	refresh_reserve()
	update_highlights()

	if by_player:
		await after_player_action(info)
	else:
		await after_legion_move()


func animate_move(move: Dictionary) -> void:
	var origin: int = int(move["from"])
	var path: Array = move["path"]
	var captured: Array = move["captured"]
	var destination: int = int(path.back())

	var node = piece_nodes[origin]
	piece_nodes[origin] = null
	if node == null or not is_instance_valid(node):
		return

	var visual := visual_of(node)
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	cells[destination].add_child(node)

	visual.position = local_position(origin, destination)
	visual.z_index = 5

	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	for i in path.size():
		tween.tween_property(visual, "position", local_position(int(path[i]), destination), MOVE_ANIM_TIME)
		if i < captured.size():
			tween.tween_callback(remove_piece_node.bind(int(captured[i])))
	await tween.finished

	if not is_instance_valid(node):
		return
	visual.z_index = 1
	piece_nodes[destination] = node


func local_position(cell_index: int, relative_to: int) -> Vector2:
	return (
		cells[cell_index].global_position
		- cells[relative_to].global_position
		+ Vector2(CELL_SIZE / 2.0, CELL_SIZE / 2.0)
	)


func register_position() -> bool:
	var key: String = model.position_key()
	var count: int = int(position_counts.get(key, 0)) + 1
	position_counts[key] = count
	return count >= 3


## После хода или приказа игрока: фаза 2 при срубленном Знамени, проверка итога, ход Легиона.
func after_player_action(info: Dictionary) -> void:
	var gen := generation
	if register_position():
		finish_battle(BossCheckersBoard.DRAW)
		return
	if bool(info.get("banner_captured", false)) and not phase2_started:
		await start_phase2()
		if gen != generation:
			return
	if check_end():
		return
	legion_turn()


func after_legion_move() -> void:
	var gen := generation
	var events := model.end_legion_turn(rng)
	await handle_events(events, gen)
	if gen != generation:
		return
	if register_position():
		finish_battle(BossCheckersBoard.DRAW)
		return
	if check_end():
		return
	begin_player_turn()


func begin_player_turn() -> void:
	recompute_legal()
	busy = false
	refresh_orders_ui()
	update_highlights()
	update_status()


func check_end() -> bool:
	var legal := model.get_legal_moves(model.white_to_move)
	var res := model.evaluate_state(legal)
	if res == BossCheckersBoard.ONGOING:
		return false
	finish_battle(res)
	return true


# ------------------------------------------------------------------ ход Легиона

func legion_turn() -> void:
	var gen := generation
	busy = true
	refresh_orders_ui()
	status_label.text = "Ход Легиона"
	await get_tree().create_timer(LEGION_THINK_DELAY).timeout
	if gen != generation or game_over:
		return

	# Выстрел Баллисты по отмеченной шашке и новая метка.
	var events := model.begin_legion_turn(rng)
	await handle_events(events, gen)
	if gen != generation or game_over:
		return
	# Метка могла просто сняться (шашка ушла) — обновляем прицел и спрайт Баллисты.
	sync_pieces()
	update_crosshair()
	if check_end():
		return

	var moves := model.get_legal_moves(false)
	if moves.is_empty() and model.reserve > 0:
		# Ходить нечем: из резерва выходит новая шашка.
		var spawned := model.spawn_from_reserve(rng)
		var spawn_events: Array[Dictionary] = []
		if spawned != -1:
			spawn_events.append({"type": "spawn", "sq": spawned})
		await handle_events(spawn_events, gen)
		if gen != generation or game_over:
			return
		moves = model.get_legal_moves(false)
	if moves.is_empty():
		finish_battle(BossCheckersBoard.PLAYER_WIN)
		return

	var move: Dictionary = await compute_bot_move(gen)
	if gen != generation or game_over:
		return
	if move.is_empty():
		finish_battle(BossCheckersBoard.PLAYER_WIN)
		return
	perform_move(move)


func handle_events(events: Array[Dictionary], gen: int) -> void:
	for event in events:
		match String(event["type"]):
			"kill":
				AudioManager.play("ballista_shot")
				sync_pieces()
				update_crosshair()
				update_highlights()
				await get_tree().create_timer(0.45).timeout
			"mark":
				sync_pieces()
				update_crosshair()
				await get_tree().create_timer(0.25).timeout
			"spawn":
				AudioManager.play("move")
				sync_pieces()
				refresh_reserve()
				update_highlights()
				await get_tree().create_timer(0.25).timeout
		if gen != generation:
			return


## Запускает поиск хода в отдельном потоке (интерфейс не подвисает).
func compute_bot_move(gen: int) -> Dictionary:
	var ctx := BossCheckersAI.SearchContext.new()
	bot_ctx = ctx
	var snapshot := model.clone()

	var thread := Thread.new()
	bot_threads.append(thread)
	thread.start(BossCheckersAI.pick_move.bind(snapshot, ctx))
	while thread.is_alive():
		await get_tree().process_frame
	var result: Dictionary = {}
	if thread.is_started():
		result = thread.wait_to_finish()
	bot_threads.erase(thread)
	if gen != generation:
		return {}
	return result


func _stop_bot_threads() -> void:
	if bot_ctx != null:
		bot_ctx.abort = true
	for thread in bot_threads:
		if thread.is_started():
			thread.wait_to_finish()
	bot_threads.clear()


# ------------------------------------------------------------------ вторая фаза

func start_phase2() -> void:
	var gen := generation
	phase2_started = true
	model.phase2 = true
	status_label.text = PHASE2_TEXT
	set_phase_music(true)
	update_highlights()

	phase2_tween = create_tween()
	phase2_tween.tween_method(_set_phase2_level, 0.0, 1.0, phase2_duration)
	await phase2_tween.finished
	if gen != generation:
		return
	phase2_tween = null
	phase2_level = 1.0
	update_highlights()


func _set_phase2_level(value: float) -> void:
	phase2_level = value
	update_highlights()


# ------------------------------------------------------------------ итог

func finish_battle(res: int) -> void:
	game_over = true
	busy = true
	selected_idx = -1
	selected_prefix.clear()
	order_mode = ""
	set_board_enabled(false)
	update_highlights()
	refresh_orders_ui()
	AudioManager.fade_out_music_override(MUSIC_FADE_SECONDS)
	AudioManager.play("game_end")

	var outcome := "draw"
	match res:
		BossCheckersBoard.PLAYER_WIN:
			status_label.text = "Победа!\nЖелезный легион пал"
			outcome = "win"
		BossCheckersBoard.LEGION_WIN:
			status_label.text = "Поражение!\nЛегион победил"
			outcome = "loss"
		BossCheckersBoard.BANNER_BREAKTHROUGH:
			status_label.text = "Легион прорвался"
			outcome = "loss"
		_:
			status_label.text = "Железный легион отступил"

	if stats_recorded:
		return
	stats_recorded = true
	PlayerStats.record_game("checkers", "boss", "bot", outcome, "boss")
	if outcome == "win":
		GameData.unlock_achievement("checkers_boss_win")
