class_name ChapaevBossMoraleBar
extends Control
## Градиентная шкала боевого духа. Градиент всегда растянут на всю шкалу,
## заливка «открывает» его до текущего значения. Риски — границы состояний.

@export var max_value: float = 100.0
## Если не задан — используется красно-«алый» градиент по умолчанию.
@export var gradient: Gradient
@export var marks: PackedFloat32Array = PackedFloat32Array([30.0, 60.0, 85.0])
@export var background_color: Color = Color(0, 0, 0, 0.55)
@export var border_color: Color = Color(1, 1, 1, 0.85)
## Скорость анимации заливки, единиц духа в секунду.
@export var fill_speed: float = 90.0

var _shown: float = 0.0
var _target: float = 0.0


func _ready() -> void:
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(300, 26)
	if gradient == null:
		gradient = Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.3, 0.6, 0.85, 1.0])
		gradient.colors = PackedColorArray([
			Color("#5B7DB1"), Color("#D9B44A"), Color("#E07B39"),
			Color("#C41E3A"), Color("#7A0010"),
		])


func set_value(v: float, animate: bool = true) -> void:
	_target = clampf(v, 0.0, max_value)
	if not animate:
		_shown = _target
	queue_redraw()


func _process(delta: float) -> void:
	if is_equal_approx(_shown, _target):
		return
	_shown = move_toward(_shown, _target, fill_speed * delta)
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, background_color)
	var fill_width := size.x * _shown / max_value
	var step := 2.0
	var x := 0.0
	while x < fill_width:
		var w := minf(step, fill_width - x)
		var offset := clampf((x + w * 0.5) / size.x, 0.0, 1.0)
		draw_rect(Rect2(x, 0.0, w, size.y), gradient.sample(offset))
		x += step
	for m in marks:
		var mx := size.x * float(m) / max_value
		draw_line(Vector2(mx, 0.0), Vector2(mx, size.y), border_color, 1.0)
	draw_rect(rect, border_color, false, 2.0)
