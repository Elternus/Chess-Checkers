extends Node

signal connection_status_changed(message: String)
signal game_started
signal client_connected
signal client_game_scene_ready(peer_id: int)

var ready_game_peers: Array[int] = []
const PORT: int = 7777
const MAX_CLIENTS: int = 1

var is_host: bool = false
var network_connected: bool = false
var local_ip: String = ""


func _ready() -> void:
	multiplayer.connected_to_server.connect(
		_on_connected_to_server
	)

	multiplayer.connection_failed.connect(
		_on_connection_failed
	)

	multiplayer.server_disconnected.connect(
		_on_server_disconnected
	)

	multiplayer.peer_connected.connect(
		_on_peer_connected
	)


func create_game() -> Error:
	# Закрываем предыдущее соединение, если оно осталось
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null

	var peer := ENetMultiplayerPeer.new()

	var error := peer.create_server(PORT, MAX_CLIENTS)

	if error != OK:
		push_error(
			"Не удалось создать ENet-сервер: "
			+ error_string(error)
		)

		connection_status_changed.emit(
			"Не удалось\nсоздать сервер"
		)

		return error

	multiplayer.multiplayer_peer = peer

	is_host = true
	network_connected = true
	local_ip = get_local_ip()

	connection_status_changed.emit(
		"Сервер создан.\nОжидаем игрока..."
	)

	return OK


func connect_to_game(ip: String) -> Error:
	var peer := ENetMultiplayerPeer.new()

	var error := peer.create_client(ip, PORT)

	if error != OK:
		connection_status_changed.emit(
			"Не удалось\nподключиться"
		)
		return error

	multiplayer.multiplayer_peer = peer

	is_host = false
	network_connected = false

	connection_status_changed.emit(
		"Подключение\nк серверу..."
	)

	return OK


func _on_connected_to_server() -> void:
	network_connected = true

	connection_status_changed.emit(
		"Подключение успешно!"
	)

	game_started.emit()


func _on_connection_failed() -> void:
	network_connected = false

	multiplayer.multiplayer_peer = null

	connection_status_changed.emit(
		"Не удалось\nподключиться\nк серверу"
	)


func _on_server_disconnected() -> void:
	network_connected = false
	is_host = false

	multiplayer.multiplayer_peer = null

	connection_status_changed.emit(
		"Соединение с\nсервером потеряно"
	)


func get_local_ip() -> String:
	for address in IP.get_local_addresses():
		if address.begins_with("192.168.") \
		or address.begins_with("10.") \
		or address.begins_with("172."):
			return address

	return "IP не найден"


func disconnect_from_game() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()

	multiplayer.multiplayer_peer = null

	is_host = false
	network_connected = false


func _on_peer_connected(id: int) -> void:
	if not is_host:
		return

	if id > 1:
		client_connected.emit()

@rpc("any_peer", "call_remote", "reliable")
func rpc_client_game_scene_ready() -> void:
	if not multiplayer.is_server():
		return

	var peer_id := multiplayer.get_remote_sender_id()

	if not multiplayer.get_peers().has(peer_id):
		return

	if not ready_game_peers.has(peer_id):
		ready_game_peers.append(peer_id)

	print("Клиент загрузил игровую сцену: ", peer_id)

	client_game_scene_ready.emit(peer_id)
