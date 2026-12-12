class_name ChapaevGameLan
extends ChapaevGame
## «Чапаев» по сети (ENet), classic и competitive. Наследует игру от ChapaevGame.
##
## Схема: ХОСТ считает всю физику и правила. Клиент только показывает:
##   - клиент отправляет хосту свой удар (номер шашки и оттяжку);
##   - пока шашки движутся, хост ~30 раз в секунду шлёт их позиции (клиент плавно догоняет);
##   - вылет шашки, переворот и ударная волна приходят отдельными событиями;
##   - в конце хода (и раунда) хост шлёт полное состояние, и клиент сверяется с ним.
## Клиент видит поле повёрнутым на 180° относительно хоста, чтобы его шашки были снизу.
##
## GameSession (читает хост):
##   selected_variant — "competitive" | иначе classic
##   selected_color — цвет ХОСТА: "white" | "black" | "random"
##   selected_checkers_first_move — "host" | "client" | "random" | "nope" (первые белые)

@export_group("Соперник")
@export var opponent_rect: TextureRect           # фото соперника 100x100
@export var opponent_label: Label                # ник соперника
@export var default_opponent_avatar: Texture2D   # пока фото не пришло

@export_group("Анимация выбора первого хода")
@export var start_animation: AnimatedSprite2D
@export var animation_panel: Panel
@export var start_animation_white_first: String = "white_first"
@export var start_animation_black_first: String = "black_first"
@export var start_animation_hold_time: float = 0.6
@export var start_animation_hide_after: bool = true
## Играть ли анимацию при реванше (по ТЗ — нет, реванш считается рестартом).
@export var play_intro_on_rematch: bool = false

@export_group("Сеть")
## Сколько раз в секунду хост отправляет позиции шашек во время хода.
@export var snapshot_rate: float = 30.0
## Насколько быстро клиент догоняет позиции хоста (больше — резче).
@export var client_follow_speed: float = 20.0
@export_group("")

var network_game: bool = false
var host_is_white: bool = true        # цвет хоста; у клиента противоположный
var first_is_host: bool = true        # кто ходит первым в ТЕКУЩЕЙ серии (при реванше меняется)
var game_started: bool = false        # (хост) клиент загрузил сцену, партия пошла
var intro_enabled: bool = true
var intro_playing: bool = false
var state_received: bool = false      # (клиент) состояние от хоста получено
var match_over: bool = false          # партия (classic) или вся серия (competitive) закончена
var stats_recorded: bool = false
var opponent_nickname: String = ""
var opponent_card: OpponentCard = null

var host_rematch_ready: bool = false
var client_rematch_ready: bool = false
var rematch_request_sent: bool = false

var net_seq: int = 0                  # номер состояния: отсекает устаревшие снимки позиций
var snapshot_timer: float = 0.0
var snapshot_targets: Dictionary = {} # (клиент) id шашки -> позиция в системе клиента


func _ready() -> void:
	randomize()
	setup_network_game()
	setup_opponent_card()

	if start_animation != null:
		start_animation.hide()
	if animation_panel != null:
		animation_panel.hide()

	if not LanNetwork.client_game_scene_ready.is_connected(_on_client_game_scene_ready):
		LanNetwork.client_game_scene_ready.connect(_on_client_game_scene_ready)

	super._ready()   # создаёт доску и (у хоста) вызывает new_game()

	if not network_game:
		game_started = true
	elif multiplayer.is_server():
		status_label.text = "Ожидаем\nсоперника..."
		# Клиент мог загрузить сцену раньше хоста.
		for peer_id in LanNetwork.ready_game_peers:
			_on_client_game_scene_ready(peer_id)
	else:
		status_label.text = "Подключение\nк партии..."
		call_deferred("_notify_game_scene_ready")


func is_client() -> bool:
	if not network_game:
		return false

	if multiplayer.multiplayer_peer == null:
		return false

	return not multiplayer.is_server()


func is_host() -> bool:
	if not network_game:
		return true

	if multiplayer.multiplayer_peer == null:
		return false

	return multiplayer.is_server()


## Играет ли белыми ЭТО устройство.
func local_is_white() -> bool:
	if is_client():
		return not host_is_white
	return host_is_white


func first_mover_is_white() -> bool:
	return host_is_white if first_is_host else not host_is_white


func host_color_name() -> String:
	return "white" if host_is_white else "black"


func host_color_word() -> String:
	return "белые" if host_is_white else "чёрные"


## Позиция из системы координат хоста в систему этого устройства (клиент видит поле повёрнутым).
func net_view(host_position: Vector2) -> Vector2:
	if is_client():
		return Vector2(FIELD_SIZE, FIELD_SIZE) - host_position
	return host_position


func find_piece(id: int) -> ChapaevPiece:
	for p in pieces:
		if p.piece_id == id:
			return p
	return null


func _on_return_button_pressed() -> void:
	await leave_network_game()
	get_tree().change_scene_to_file("res://scenes/opponent_selection/opponent_selection.tscn")


func _on_surrender_button_pressed() -> void:
	surrender()


func _on_rematch_button_pressed() -> void:
	request_rematch()


# ---------------------------------------------------------------- крючки базового класса

## Клиент ничего не создаёт сам: ждёт состояние от хоста.
func new_game() -> void:
	if is_client():
		return
	super.new_game()


## Хост решает цвета и порядок ходов по GameSession (как в шашках по сети).
func prepare_series() -> void:
	match str(GameSession.selected_color).to_lower():
		"white":
			host_is_white = true
		"black":
			host_is_white = false
		_:
			host_is_white = randf() < 0.5

	# Если первый ход задан явно, анимация не нужна.
	var first_move: String = str(GameSession.selected_checkers_first_move).to_lower()
	intro_enabled = not (first_move == "host" or first_move == "client")
	match first_move:
		"host":
			first_is_host = true
		"client":
			first_is_host = false
		"nope":
			first_is_host = host_is_white   # первые белые
		_:
			first_is_host = randf() < 0.5

	white_at_bottom = host_is_white   # хост внизу своим цветом
	first_is_white = first_mover_is_white()
	match_over = false
	stats_recorded = false


func is_human_turn() -> bool:
	if intro_playing or match_over:
		return false
	if not network_game:
		return true
	if is_host() and not game_started:
		return false
	if is_client() and not state_received:
		return false
	return white_turn == local_is_white()


func build_status_text() -> String:
	var text: String = super.build_status_text()
	if network_game and white_turn == local_is_white():
		text += "\nВаш ход"
	return text


## Ход закончился (или раунд начался): хост сообщает клиенту полное состояние.
func on_turn_ready() -> void:
	if intro_playing:
		return
	send_state(false)


func on_piece_fallen(piece: ChapaevPiece) -> void:
	AudioManager.play("piece_fly")
	if network_game and multiplayer.is_server() and game_started:
		rpc("rpc_piece_fallen", piece.piece_id)


func _on_piece_flipped(piece: ChapaevPiece) -> void:
	AudioManager.play("flip")
	if network_game and multiplayer.is_server() and game_started:
		rpc("rpc_piece_flipped", piece.piece_id)


func do_tap(piece: ChapaevPiece) -> void:
	super.do_tap(piece)
	if network_game and multiplayer.is_server() and game_started:
		rpc("rpc_wave", piece.position)


## Клиентские шашки не двигаются сами — только по данным хоста.
func create_piece(white: bool, pos: Vector2, sprite_scene: PackedScene) -> ChapaevPiece:
	var piece: ChapaevPiece = super.create_piece(white, pos, sprite_scene)
	if is_client():
		piece.freeze = true
	return piece


## Клиент не запускает шашку сам, а просит хост (оттяжка переводится в систему хоста).
func launch_piece(piece: ChapaevPiece, pull: Vector2) -> void:
	if is_client():
		state = State.MOVING   # ждём, пока хост просчитает ход
		rpc_id(1, "rpc_request_launch", piece.piece_id, -pull)
		return
	super.launch_piece(piece, pull)


## Конец раунда или серии: сразу сообщаем клиенту итог.
func finish_game(white_count: int, black_count: int) -> void:
	super.finish_game(white_count, black_count)
	send_state(false)


## Проверяет достижение «Последний переворот» по итогам переворотов раунда.
## Хост считает результат один раз и передаёт количество шашек клиенту,
## чтобы каждый игрок проверил достижение для своего локального цвета.
func on_round_resolved(
	white_before_flips: int,
	black_before_flips: int,
	white_after_flips: int,
	black_after_flips: int
) -> void:
	_check_last_flip_win_for_local_player(
		white_before_flips,
		black_before_flips,
		white_after_flips,
		black_after_flips
	)

	if network_game and multiplayer.is_server() and game_started:
		rpc(
			"rpc_check_last_flip_win",
			white_before_flips,
			black_before_flips,
			white_after_flips,
			black_after_flips
		)


func _check_last_flip_win_for_local_player(
	white_before_flips: int,
	black_before_flips: int,
	white_after_flips: int,
	black_after_flips: int
) -> void:
	var player_is_white: bool = local_is_white()
	var player_before: int = white_before_flips if player_is_white else black_before_flips
	var enemy_before: int = black_before_flips if player_is_white else white_before_flips
	var player_after: int = white_after_flips if player_is_white else black_after_flips
	var enemy_after: int = black_after_flips if player_is_white else white_after_flips

	# До переворота у игрока не было шашек, у соперника оставалась одна.
	# После последнего переворота эта шашка перешла к игроку.
	if player_before == 0 and enemy_before == 1 and player_after == 1 and enemy_after == 0:
		GameData.unlock_achievement("chapaev_last_flip_win")


@rpc("authority", "call_remote", "reliable")
func rpc_check_last_flip_win(
	white_before_flips: int,
	black_before_flips: int,
	white_after_flips: int,
	black_after_flips: int
) -> void:
	if multiplayer.is_server():
		return
	_check_last_flip_win_for_local_player(
		white_before_flips,
		black_before_flips,
		white_after_flips,
		black_after_flips
	)


## Итог партии (classic) или всей серии (competitive).
func on_match_finished(winner: String) -> void:
	match_over = true
	record_match_stats(winner)


func _physics_process(delta: float) -> void:
	if is_client():
		return   # физику считает только хост
	super._physics_process(delta)

	if network_game and game_started and state == State.MOVING:
		snapshot_timer += delta
		if snapshot_timer >= 1.0 / snapshot_rate:
			snapshot_timer = 0.0
			send_snapshot()


## Клиент плавно подтягивает шашки к позициям хоста.
func _process(delta: float) -> void:
	if not is_client():
		return
	var follow: float = clampf(delta * client_follow_speed, 0.0, 1.0)
	for p in pieces:
		if snapshot_targets.has(p.piece_id):
			p.position = p.position.lerp(snapshot_targets[p.piece_id], follow)


# ---------------------------------------------------------------- анимация первого хода

func start_intro() -> void:
	var current_generation: int = generation
	intro_playing = true
	status_label.text = "Определяем, кто\nходит первым..."

	await play_start_animation(first_is_white)
	if current_generation != generation or not is_inside_tree():
		return

	intro_playing = false
	update_status()


func play_start_animation(white_first: bool) -> void:
	if start_animation == null or animation_panel == null:
		return

	var animation_name: String = start_animation_white_first if white_first else start_animation_black_first
	var frames := start_animation.sprite_frames
	if frames == null or not frames.has_animation(animation_name):
		push_warning("ChapaevGameLan: у start_animation нет анимации '%s'." % animation_name)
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


# ---------------------------------------------------------------- сеть: подключение

func setup_network_game() -> void:
	network_game = (
		multiplayer.multiplayer_peer != null
		and multiplayer.multiplayer_peer.get_connection_status()
			!= MultiplayerPeer.CONNECTION_DISCONNECTED
	)
	if not network_game:
		return

	if multiplayer.is_server():
		if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
			multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	else:
		if not multiplayer.server_disconnected.is_connected(_on_server_disconnected_game):
			multiplayer.server_disconnected.connect(_on_server_disconnected_game)


func _notify_game_scene_ready() -> void:
	if multiplayer.is_server() or multiplayer.multiplayer_peer == null:
		return
	LanNetwork.rpc_id(1, "rpc_client_game_scene_ready")


## Хост: клиент загрузил сцену — отправляем профиль и состояние, начинаем партию.
func _on_client_game_scene_ready(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
		return

	send_local_profile_to(peer_id)

	var first_time: bool = not game_started
	game_started = true
	send_state(first_time and intro_enabled)

	if first_time:
		if intro_enabled:
			start_intro()
		else:
			update_status()


# ---------------------------------------------------------------- сеть: состояние и снимки

func build_state(intro: bool) -> Dictionary:
	var list: Array = []
	for p in pieces:
		list.append([p.piece_id, p.position, p.is_white])

	return {
		"seq": net_seq,
		"pieces": list,
		"state": int(state),
		"text": status_label.text,
		"white_turn": white_turn,
		"first_is_white": first_is_white,
		"host_is_white": host_is_white,
		"competitive": is_competitive,
		"round": round_number,
		"offset_white": start_offset_white,
		"offset_black": start_offset_black,
		"match_over": match_over,
		"winner": last_result,
		"intro": intro,
	}


func send_state(intro: bool) -> void:
	if not network_game or not multiplayer.is_server() or not game_started:
		return
	net_seq += 1
	rpc("rpc_receive_state", build_state(intro))


func send_snapshot() -> void:
	var ids := PackedInt32Array()
	var positions := PackedVector2Array()
	for p in pieces:
		ids.append(p.piece_id)
		positions.append(p.position)
	rpc("rpc_receive_snapshot", net_seq, ids, positions)


@rpc("authority", "call_remote", "reliable")
func rpc_receive_state(data: Dictionary) -> void:
	if multiplayer.is_server():
		return
	apply_state(data)


## Клиент полностью принимает состояние партии от хоста.
func apply_state(data: Dictionary) -> void:
	generation += 1
	intro_playing = false
	state_received = true
	net_seq = int(data["seq"])
	hide_aim()
	aim_piece = null

	host_is_white = bool(data["host_is_white"])
	is_competitive = bool(data["competitive"])
	round_number = int(data["round"])
	start_offset_white = int(data["offset_white"])
	start_offset_black = int(data["offset_black"])
	first_is_white = bool(data["first_is_white"])
	white_turn = bool(data["white_turn"])
	match_over = bool(data["match_over"])
	last_result = str(data["winner"])

	# Клиент всегда внизу своим цветом.
	white_at_bottom = not host_is_white
	if board_notation != null:
		board_notation.set_flipped(not white_at_bottom)

	if not match_over:
		stats_recorded = false
		host_rematch_ready = false
		client_rematch_ready = false
		rematch_request_sent = false

	sync_pieces(data["pieces"])

	if int(data["state"]) == int(State.GAME_OVER):
		state = State.GAME_OVER
		status_label.text = str(data["text"])
		if match_over:
			record_match_stats(last_result)
	else:
		state = State.WAITING
		if bool(data["intro"]):
			start_intro()
		else:
			update_status()


## Приводит шашки клиента в соответствие со списком [id, позиция, белая?] от хоста.
func sync_pieces(list: Array) -> void:
	var by_id: Dictionary = {}
	for p in pieces:
		by_id[p.piece_id] = p

	var keep: Dictionary = {}
	var sprite_scene := get_sprite_scene()

	for entry in list:
		var id: int = int(entry[0])
		var pos: Vector2 = net_view(entry[1] as Vector2)
		var white: bool = bool(entry[2])
		keep[id] = true

		var piece: ChapaevPiece = by_id.get(id)
		if piece == null:
			piece = create_piece(white, pos, sprite_scene)
			piece.piece_id = id
		else:
			piece.position = pos
			piece.is_white = white
			piece.pending_flip = false
			piece.refresh_visual()
		snapshot_targets[id] = pos

	for id in by_id:
		if keep.has(id):
			continue
		var stale: ChapaevPiece = by_id[id]
		pieces.erase(stale)
		snapshot_targets.erase(id)
		stale.queue_free()


@rpc("authority", "call_remote", "unreliable")
func rpc_receive_snapshot(seq: int, ids: PackedInt32Array, positions: PackedVector2Array) -> void:
	if multiplayer.is_server() or not state_received:
		return
	if seq != net_seq or state == State.GAME_OVER or intro_playing:
		return   # снимок от другого хода

	# Ход начал хост — блокируем ввод, пока шашки движутся.
	if state == State.WAITING:
		state = State.MOVING

	for i in range(mini(ids.size(), positions.size())):
		snapshot_targets[ids[i]] = net_view(positions[i])


@rpc("authority", "call_remote", "reliable")
func rpc_piece_fallen(id: int) -> void:
	if multiplayer.is_server():
		return
	var piece := find_piece(id)
	if piece == null:
		return
	pieces.erase(piece)
	snapshot_targets.erase(id)
	piece.fall()


@rpc("authority", "call_remote", "reliable")
func rpc_piece_flipped(id: int) -> void:
	if multiplayer.is_server():
		return
	var piece := find_piece(id)
	if piece != null:
		piece.apply_remote_flip()


@rpc("authority", "call_remote", "reliable")
func rpc_wave(host_position: Vector2) -> void:
	if multiplayer.is_server():
		return
	var wave := ChapaevWave.new()
	wave.position = net_view(host_position)
	pieces_layer.add_child(wave)
	wave.play(piece_diameter / 2.0, wave_radius)


## Клиент просит хост выполнить удар. pull — оттяжка в системе хоста.
@rpc("any_peer", "call_remote", "reliable")
func rpc_request_launch(piece_id: int, pull: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return

	var piece := find_piece(piece_id)
	var valid: bool = (
		game_started
		and state == State.WAITING
		and not match_over
		and not intro_playing
		and pull.is_finite()
		and piece != null
		and white_turn != host_is_white          # сейчас ход клиента
		and piece.is_white != host_is_white      # шашка принадлежит клиенту
	)
	if not valid:
		# Сверяем клиента с состоянием хоста и снимаем его блокировку.
		rpc_id(sender_id, "rpc_receive_state", build_state(false))
		return

	launch_piece(piece, pull.limit_length(max_pull))


# ---------------------------------------------------------------- конец партии

## Принудительное окончание (сдача, выход, отключение): завершает всю партию/серию.
func force_match_end(text: String, winner: String) -> void:
	if match_over:
		return
	generation += 1   # отменяем отложенный запуск следующего раунда
	match_over = true
	state = State.GAME_OVER
	last_result = winner
	hide_aim()
	aim_piece = null
	for p in pieces:
		p.linear_velocity = Vector2.ZERO

	status_label.text = text
	record_match_stats(winner)
	send_state(false)


func surrender() -> void:
	if match_over or not network_game:
		return

	if multiplayer.is_server():
		var loser_is_white: bool = host_is_white
		force_match_end(
			("Белые" if loser_is_white else "Чёрные") + " сдались!\nПобедили " + ("чёрные" if loser_is_white else "белые"),
			"black" if loser_is_white else "white"
		)
	else:
		rpc_id(1, "rpc_request_surrender")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_surrender() -> void:
	if not multiplayer.is_server() or match_over:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return

	var loser_is_white: bool = not host_is_white
	force_match_end(
		("Белые" if loser_is_white else "Чёрные") + " сдались!\nПобедили " + ("чёрные" if loser_is_white else "белые"),
		host_color_name()
	)


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_leave() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
		return
	if not match_over:
		force_match_end(
			"Клиент покинул партию!\nПобедили " + host_color_word(),
			host_color_name()
		)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if peer_id > 1 and not match_over:
		force_match_end(
			"Клиент отключился!\nПобедили " + host_color_word(),
			host_color_name()
		)


func _on_server_disconnected_game() -> void:
	print("Хост отключился. Клиент остаётся на игровом поле.")

	match_over = true
	game_started = false
	state = State.GAME_OVER
	generation += 1

	hide_aim()
	aim_piece = null

	for p in pieces:
		p.linear_velocity = Vector2.ZERO
		p.freeze = true

	status_label.text = "Хост покинул партию!\nПартия завершена"


func leave_network_game() -> void:
	if multiplayer.multiplayer_peer == null:
		return

	var peer := multiplayer.multiplayer_peer
	if multiplayer.is_server():
		peer.close()
		multiplayer.multiplayer_peer = null
	else:
		rpc_id(1, "rpc_request_leave")
		# Даём RPC время дойти до хоста.
		await get_tree().create_timer(0.3).timeout
		if multiplayer.multiplayer_peer == peer:
			peer.close()
			multiplayer.multiplayer_peer = null


# ---------------------------------------------------------------- реванш

func request_rematch() -> void:
	if not match_over or multiplayer.multiplayer_peer == null:
		return

	if multiplayer.is_server():
		if host_rematch_ready:
			return
		host_rematch_ready = true
		status_label.text = "Вы согласились\nна реванш.\nОжидаем игрока..."
		rpc("rpc_rematch_status", host_rematch_ready, client_rematch_ready)
		check_rematch_ready()
	else:
		if rematch_request_sent:
			return
		rematch_request_sent = true
		status_label.text = "Вы согласились\nна реванш.\nОжидаем игрока..."
		rpc_id(1, "rpc_request_rematch")


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_rematch() -> void:
	if not multiplayer.is_server() or not match_over:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if not multiplayer.get_peers().has(sender_id):
		return
	if client_rematch_ready:
		return

	client_rematch_ready = true
	if host_rematch_ready:
		status_label.text = "Оба игрока\nсогласны!\nНачинаем реванш..."
	else:
		status_label.text = "Игрок согласен\nна реванш.\nОжидаем вас..."

	rpc("rpc_rematch_status", host_rematch_ready, client_rematch_ready)
	check_rematch_ready()


@rpc("authority", "call_remote", "reliable")
func rpc_rematch_status(host_ready: bool, client_ready: bool) -> void:
	host_rematch_ready = host_ready
	client_rematch_ready = client_ready

	if host_ready and client_ready:
		status_label.text = "Оба игрока\nсогласны!\nНачинаем реванш..."
	elif host_ready:
		status_label.text = "Игрок согласен\nна реванш.\nОжидаем вас..."
	elif client_ready:
		status_label.text = "Вы согласны\nна реванш.\nОжидаем игрока..."
	else:
		status_label.text = "Ожидаем согласия\nсоперника..."


func check_rematch_ready() -> void:
	if multiplayer.is_server() and host_rematch_ready and client_rematch_ready:
		start_rematch()


## Реванш в той же комнате: цвета остаются, а порядок начала меняется —
## кто ходил первым, теперь ходит вторым. В competitive начинается новая серия.
func start_rematch() -> void:
	if not multiplayer.is_server() or not match_over:
		return
	if not host_rematch_ready or not client_rematch_ready:
		return

	host_rematch_ready = false
	client_rematch_ready = false
	rematch_request_sent = false

	generation += 1
	match_over = false
	stats_recorded = false
	start_offset_white = 0
	start_offset_black = 0
	round_number = 1
	first_is_host = not first_is_host
	first_is_white = first_mover_is_white()
	white_at_bottom = host_is_white

	# start_round() в конце вызовет on_turn_ready(), который и отправит состояние клиенту.
	# Если нужна анимация, отправляем состояние сами (с флагом intro) и запускаем её.
	intro_playing = play_intro_on_rematch
	start_round()
	if play_intro_on_rematch:
		send_state(true)
		start_intro()


# ---------------------------------------------------------------- статистика и профиль соперника

## Режим партии для истории в профиле (ключи локализации: MODE_CLASSIC, MODE_COMPETITIVE).
func get_stats_mode() -> String:
	return "competitive" if is_competitive else "classic"


func record_match_stats(winner: String) -> void:
	if stats_recorded:
		return
	stats_recorded = true

	var outcome: String = "draw"
	if winner == "white" or winner == "black":
		outcome = "win" if (winner == "white") == local_is_white() else "loss"
	var kind: String = "network" if network_game else "local"
	PlayerStats.record_game("chapaev", get_stats_mode(), kind, outcome, opponent_nickname)


func setup_opponent_card() -> void:
	opponent_card = OpponentCard.new(opponent_rect, opponent_label)
	if network_game:
		opponent_card.show_player(tr("OPP_NETWORK"), default_opponent_avatar)
	else:
		if opponent_rect != null:
			opponent_rect.hide()
		if opponent_label != null:
			opponent_label.hide()


## Отправляет СВОЙ ник и фото (100x100) указанному игроку.
func send_local_profile_to(peer_id: int) -> void:
	if multiplayer.is_server():
		if peer_id <= 1 or not multiplayer.get_peers().has(peer_id):
			return
	elif peer_id != 1:
		return  # клиент отправляет профиль только хосту

	var profile: Dictionary = NetworkProfile.make_local()
	rpc_id(peer_id, "rpc_receive_opponent_profile", profile["nickname"], profile["avatar"])


@rpc("any_peer", "call_remote", "reliable")
func rpc_receive_opponent_profile(nickname: String, avatar_png: PackedByteArray) -> void:
	var sender_id: int = multiplayer.get_remote_sender_id()

	# Хост принимает профиль только от подключённого клиента, клиент — только от хоста.
	if multiplayer.is_server():
		if sender_id <= 1 or not multiplayer.get_peers().has(sender_id):
			return
	elif sender_id != 1:
		return

	opponent_nickname = NetworkProfile.parse_nickname(nickname)
	var photo: Texture2D = NetworkProfile.parse_avatar(avatar_png)

	if opponent_card != null:
		opponent_card.show_player(
			opponent_nickname if not opponent_nickname.is_empty() else tr("OPP_NETWORK"),
			photo if photo != null else default_opponent_avatar
		)

	# Клиент в ответ отправляет свой профиль хосту (хост не отвечает — иначе будет цикл).
	if not multiplayer.is_server():
		send_local_profile_to(1)
