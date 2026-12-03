extends Control

@export var button: Button 
@export var info_popup: PopupPanel 

func _ready() -> void:
	info_popup.hide()
	button.pressed.connect(_on_button_pressed)

func _on_button_pressed() -> void:
	info_popup.popup()
