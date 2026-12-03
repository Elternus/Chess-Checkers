class_name ChapaevPiece
extends RigidBody2D
## Шашка для «Чапаева»: физическое тело + спрайт из префаба скина.
## Создаётся из кода (chapaev_game.gd), отдельной сцены не нужно.

signal flipped(piece: ChapaevPiece)

var is_white: bool = true        # логический цвет (владелец)
var pending_flip: bool = false   # перевёрнута в этом ходу (лежит «Низом»); в конце хода встанет «Верхом» уже другого цвета
var is_fallen: bool = false
var radius: float = 23.0
var piece_id: int = -1           # номер шашки (для сетевой игры)

# Значения ниже выставляет chapaev_game.gd.
var friction_decel: float = 450.0        # торможение, пикселей/с²
var stop_speed: float = 8.0              # ниже этой скорости шашка останавливается
var flip_enabled: bool = true
var flip_speed_threshold: float = 400.0   # резкое изменение скорости при ударе, px/с
var flip_max_chance: float = 0.6

var sprite: AnimatedSprite2D = null
var _sprite_base_scale: Vector2 = Vector2.ONE
var _next_flip_time_ms: int = 0


func setup(white: bool, diameter: float, sprite_scene: PackedScene,
		sprite_scale: Vector2, bounce: float) -> void:
	is_white = white
	radius = diameter / 2.0

	# Вид сверху: гравитации нет, вращение не нужно.
	gravity_scale = 0.0
	lock_rotation = true
	can_sleep = false
	continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
	linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	linear_damp = 0.0

	var material := PhysicsMaterial.new()
	material.bounce = bounce
	material.friction = 0.0
	physics_material_override = material

	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	add_child(shape)

	if sprite_scene != null:
		sprite = sprite_scene.instantiate() as AnimatedSprite2D
	if sprite != null:
		sprite.scale = sprite_scale
		_sprite_base_scale = sprite_scale
		add_child(sprite)
	refresh_visual()


## Имя анимации: «Верх_Б», «Низ_Ч» и т. д.
## Пока шашка перевёрнута в этом ходу — «Низ» цвета, в который она перейдёт;
## после конца хода она становится обычной («Верх») этого цвета.
func visual_animation() -> StringName:
	var white_now: bool = is_white != pending_flip
	return StringName(("Низ_" if pending_flip else "Верх_") + ("Б" if white_now else "Ч"))


func refresh_visual() -> void:
	if sprite != null:
		var anim := visual_animation()
		if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(anim):
			sprite.animation = anim
			sprite.frame = 0
			sprite.stop()
		else:
			push_warning("ChapaevPiece: в префабе нет анимации '%s'" % anim)
	queue_redraw()


## Запасная отрисовка, пока префаб не подключён (удобно для песочницы).
func _draw() -> void:
	if sprite != null:
		return
	var white_now: bool = is_white != pending_flip
	draw_circle(Vector2.ZERO, radius, Color("#EDEDED") if white_now else Color("#2B2B2B"))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, Color("#808080"), 2.0, true)


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	# Скольжение: постоянное торможение, как по столу.
	var velocity := state.linear_velocity
	var speed := velocity.length()
	if speed > 0.0:
		var new_speed := speed - friction_decel * state.step
		if new_speed < stop_speed:
			new_speed = 0.0
		state.linear_velocity = velocity * (new_speed / speed)


## Вызывается игрой после каждого физического кадра.
## strength — насколько резко изменилась скорость шашки за кадр (то есть удар).
func register_impact(strength: float) -> void:
	if not flip_enabled or is_fallen or strength <= flip_speed_threshold:
		return
	var now: int = Time.get_ticks_msec()
	if now < _next_flip_time_ms:
		return
	_next_flip_time_ms = now + 400  # один бросок кубика на удар
	var chance := clampf(
		(strength - flip_speed_threshold) / (flip_speed_threshold * 0.5), 0.0, 1.0
	) * flip_max_chance
	if randf() < chance:
		_do_flip()


## Для клиента в сетевой игре: показать переворот, который произошёл у хоста.
func apply_remote_flip() -> void:
	_do_flip()


func _do_flip() -> void:
	pending_flip = not pending_flip
	flipped.emit(self)
	if sprite == null:
		refresh_visual()
		return
	# «Монетка»: сжимаем спрайт, на середине меняем сторону.
	var tween := create_tween()
	tween.tween_property(sprite, "scale",
		Vector2(_sprite_base_scale.x, _sprite_base_scale.y * 0.15), 0.12)
	tween.tween_callback(refresh_visual)
	tween.tween_property(sprite, "scale", _sprite_base_scale, 0.12)


## В конце хода: если шашка осталась перевёрнутой — окончательно меняет цвет.
func commit_flip() -> bool:
	if not pending_flip:
		return false
	is_white = not is_white
	pending_flip = false
	refresh_visual()
	return true


## Шашка вылетела за поле: отключаем столкновения и плавно убираем.
func fall() -> void:
	if is_fallen:
		return
	is_fallen = true
	collision_layer = 0
	collision_mask = 0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "modulate:a", 0.0, 0.3)
	if sprite != null:
		tween.tween_property(sprite, "scale", _sprite_base_scale * 0.5, 0.3)
	tween.chain().tween_callback(queue_free)
