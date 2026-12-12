extends Control

const RETURN_SCENE := "res://scenes/extra/extra.tscn"

@export var list_container: VBoxContainer
@export var progress_label: Label


func _ready() -> void:
	_build_achievement_list()
	GameData.achievement_unlocked.connect(_on_achievement_unlocked)


func _exit_tree() -> void:
	if GameData.achievement_unlocked.is_connected(_on_achievement_unlocked):
		GameData.achievement_unlocked.disconnect(_on_achievement_unlocked)


func _build_achievement_list() -> void:
	for child in list_container.get_children():
		child.queue_free()

	var total := GameData.ACHIEVEMENTS.size()
	var unlocked := GameData.get_unlocked_achievements_count()
	progress_label.text = "Получено: %d / %d" % [unlocked, total]
	
	if unlocked == total - 1:
		var achievement_id = "complete_all_achievements"
		GameData.unlock_achievement(achievement_id)

	for achievement_id in GameData.ACHIEVEMENTS:
		var data: Dictionary = GameData.ACHIEVEMENTS[achievement_id]
		var is_unlocked := GameData.has_achievement(achievement_id)

		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(0, 100)
		list_container.add_child(panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		panel.add_child(row)

		var status := Label.new()
		status.text = "✓" if is_unlocked else "○"
		status.custom_minimum_size = Vector2(36, 0)
		status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		status.add_theme_font_size_override("font_size", 28)
		status.add_theme_color_override(
			"font_color",
			Color("#55B88A") if is_unlocked else Color("#888888")
		)
		row.add_child(status)

		var text_column := VBoxContainer.new()
		text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_column.add_theme_constant_override("separation", 4)
		row.add_child(text_column)

		var title := Label.new()
		title.text = str(data.get("title", achievement_id))
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_theme_font_size_override("font_size", 20)
		text_column.add_child(title)

		var description := Label.new()
		description.text = str(data.get("description", ""))
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.add_theme_color_override(
			"font_color",
			Color("#D0D0D0") if is_unlocked else Color("#888888")
		)
		text_column.add_child(description)

		var state := Label.new()
		state.text = "Выполнено" if is_unlocked else "Не выполнено"
		state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		state.add_theme_font_size_override("font_size", 13)
		state.add_theme_color_override(
			"font_color",
			Color("#55B88A") if is_unlocked else Color("#888888")
		)
		row.add_child(state)


func _on_achievement_unlocked(_achievement_id: String) -> void:
	_build_achievement_list()


func _on_return_button_pressed() -> void:
	get_tree().change_scene_to_file(RETURN_SCENE)
