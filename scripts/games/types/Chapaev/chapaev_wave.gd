class_name ChapaevWave
extends Node2D
## Эффект ударной волны: расходящаяся окружность, которая гаснет.

var radius: float = 0.0
var alpha: float = 0.8
## Цвет волны (у императора и артиллерии свой).
var color: Color = Color.WHITE


## Вызывать ПОСЛЕ add_child().
func play(from_radius: float, to_radius: float, duration: float = 0.35) -> void:
	radius = from_radius
	z_index = 20
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "radius", to_radius, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "alpha", 0.0, duration)
	tween.chain().tween_callback(queue_free)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(color.r, color.g, color.b, alpha), 3.0, true)
