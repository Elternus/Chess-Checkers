extends Node
## Centralized one-shot sound effects. Uses the existing SFX bus and settings slider.
const ROOT := "res://assets/audio/sfx/"
const FILES := {
	"game_start": "game_start.wav",
	"move": "move.wav",
	"capture": "capture.wav",
	"multi_capture": "multi_capture.wav",
	"check": "check.wav",
	"checkmate": "checkmate.wav",
	"stalemate": "stalemate.wav",
	"castle": "castle.wav",
	"promotion": "promotion.wav",
	"error": "error.wav",
	"clock_tick": "clock_tick.wav",
	"clock_warning": "clock_warning.wav",
	"game_end": "game_end.wav",
	"piece_fly": "piece_fly.wav",
	"collision": "collision.wav",
	"flip": "flip.wav",
	"slide": "slide.wav",
	"button": "button_click.wav",
	"shotgun": "shotgun.wav",
	"shotgun_draw": "shotgun_draw.wav",
	"shotgun_holster": "shotgun_holster.wav",
	"ballista_shot": "ballista_shot.wav",
	"order_given": "order_given.wav"
}
var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _next_player := 0
const PLAYER_COUNT := 8
const MUSIC_PATH := "res://assets/audio/music/background_music.mp3"
const MUSIC_START_VOLUME_DB := -8.0

var _music_player: AudioStreamPlayer

var _menu_music_active := false
var _override_active := false

func _ready() -> void:
	for i in PLAYER_COUNT:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	for key in FILES:
		var path: String = ROOT + FILES[key]
		if ResourceLoader.exists(path):
			_streams[key] = load(path)

	# Background music uses its own bus so the existing Music volume setting works.
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "BackgroundMusic"
	_music_player.bus = "Music"
	_music_player.volume_db = MUSIC_START_VOLUME_DB
	add_child(_music_player)
	if ResourceLoader.exists(MUSIC_PATH):
		var music_stream := load(MUSIC_PATH) as AudioStreamMP3
		if music_stream != null:
			music_stream.loop = true
			_music_player.stream = music_stream
			_music_player.play()
	else:
		push_warning("AudioManager: background music not found: " + MUSIC_PATH)

func _input(event: InputEvent) -> void:
	# Mouse clicks on standard Godot buttons.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var hovered := get_viewport().gui_get_hovered_control()
		var button := _find_button_ancestor(hovered)
		if button != null and not button.disabled:
			play("button", -2.0)
		return

	# Keyboard activation of a focused standard button.
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			var focused := get_viewport().gui_get_focus_owner()
			var button := _find_button_ancestor(focused)
			if button != null and not button.disabled:
				play("button", -2.0)

func _find_button_ancestor(control: Control) -> BaseButton:
	var current := control
	while current != null:
		if current is BaseButton:
			return current as BaseButton
		current = current.get_parent() as Control
	return null

func play(event: String, volume_db: float = 0.0) -> void:
	if not _streams.has(event) or _players.is_empty():
		return
	var player := _players[_next_player]
	_next_player = (_next_player + 1) % PLAYER_COUNT
	player.stop()
	player.stream = _streams[event]
	player.volume_db = volume_db
	player.play()

func play_move() -> void:
	play("move", randf_range(-2.0, 1.0))


# ---- Отдельная музыка поверх обычной (например, для боссфайтов) ----
# Обычная фоновая музыка ставится на паузу и продолжается после stop_music_override().
var _override_player: AudioStreamPlayer
var _fade_tween: Tween

func play_music_override(stream: AudioStream, volume_db: float = MUSIC_START_VOLUME_DB) -> void:
	if stream == null:
		stop_music_override()
		return
	if _override_player == null:
		_override_player = AudioStreamPlayer.new()
		_override_player.name = "OverrideMusic"
		_override_player.bus = "Music"
		add_child(_override_player)
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	if _fade_tween != null:
		_fade_tween.kill()
		_fade_tween = null
	_override_player.stop()
	_override_player.stream = stream
	_override_player.volume_db = volume_db
	_override_player.play()
	_override_active = true
	_update_background_music_state()

func stop_music_override() -> void:
	if _fade_tween != null:
		_fade_tween.kill()
		_fade_tween = null
	if _override_player != null:
		_override_player.stop()
	_override_active = false
	_update_background_music_state()

## Плавно стихает музыка боссфайта и останавливается. Обычная музыка остаётся на паузе
## и вернётся только после stop_music_override() (при выходе из боссфайта).
func fade_out_music_override(duration: float = 2.5) -> void:
	if _override_player == null or not _override_player.playing:
		return
	if _fade_tween != null:
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_override_player, "volume_db", -80.0, duration)
	_fade_tween.tween_callback(_override_player.stop)

# ---- Музыкальный проигрыватель ----

func set_menu_music_active(active: bool) -> void:
	_menu_music_active = active
	_update_background_music_state()


func _update_background_music_state() -> void:
	if _music_player == null:
		return

	_music_player.stream_paused = _menu_music_active or _override_active
