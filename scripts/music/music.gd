extends Control

@export var music_list: Array[MusicData] = []
@export var player_scene: PackedScene
@export var music_container: VBoxContainer

@export var title_label_settings: LabelSettings
@export var author_label_settings: LabelSettings



func _ready() -> void:
	create_music_list()


func create_music_list() -> void:
	# Очищаем контейнер
	for child in music_container.get_children():
		child.queue_free()

	# Создаём элементы для каждой мелодии
	for music_data in music_list:
		if music_data == null:
			continue

		create_music_item(music_data)


func create_music_item(music_data: MusicData) -> void:
	var player = player_scene.instantiate()

	music_container.add_child(player)

	player.setup(
		music_data.music,
		music_data.title,
		music_data.author
	)
	
	
func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/extra/extra.tscn")
	AudioManager.set_menu_music_active(false)
