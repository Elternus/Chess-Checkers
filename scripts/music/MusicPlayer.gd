
extends PanelContainer

@export var audio_player: AudioStreamPlayer 

@export var play_button: Button 

@export var title_label: Label 
@export var author_label: Label

@export var current_time_label: Label 
@export var progress_slider: HSlider 
@export var duration_label: Label 


var duration: float = 0.0
var paused_position: float = 0.0
var is_paused: bool = false

func _ready() -> void:
	play_button.pressed.connect(_on_play_button_pressed)
	progress_slider.value_changed.connect(_on_progress_changed)
	audio_player.finished.connect(_on_audio_finished)


# Передача данных проигрывателю
func setup(music: AudioStream, title: String, author: String) -> void:
	audio_player.stream = music

	title_label.text = title
	author_label.text = author

	duration = music.get_length() if music != null else 0.0

	progress_slider.min_value = 0.0
	progress_slider.max_value = duration
	progress_slider.value = 0.0
	progress_slider.editable = duration > 0.0

	current_time_label.text = "00:00"
	duration_label.text = _format_time(duration)


func _process(_delta: float) -> void:
	if not audio_player.playing:
		return

	var current_position := audio_player.get_playback_position()

	progress_slider.set_value_no_signal(current_position)
	current_time_label.text = _format_time(current_position)


# Запуск и пауза
func _on_play_button_pressed() -> void:

	# Если музыка играет — ставим на паузу
	if audio_player.playing:
		paused_position = audio_player.get_playback_position()
		audio_player.stop()

		is_paused = true
		play_button.text = "▶"

		AudioManager.set_menu_music_active(false)

	# Если музыка была на паузе — продолжаем
	elif is_paused:
		audio_player.play(paused_position)

		is_paused = false
		play_button.text = "Ⅱ"

		AudioManager.set_menu_music_active(true)

	# Если музыка ещё не запускалась — начинаем сначала
	else:
		audio_player.play()

		play_button.text = "Ⅱ"

		AudioManager.set_menu_music_active(true)


# Перемотка
func _on_progress_changed(value: float) -> void:

	if audio_player.playing:
		audio_player.seek(value)

	elif is_paused:
		paused_position = value

	current_time_label.text = _format_time(value)


# Завершение композиции
func _on_audio_finished() -> void:
	play_button.text = "▶"

	paused_position = 0.0
	is_paused = false

	progress_slider.set_value_no_signal(0.0)
	current_time_label.text = "00:00"
	AudioManager.set_menu_music_active(false)


# Форматирование времени
func _format_time(seconds: float) -> String:
	var total_seconds := int(seconds)

	var minutes := total_seconds / 60
	var remaining_seconds := total_seconds % 60

	return "%02d:%02d" % [minutes, remaining_seconds]
