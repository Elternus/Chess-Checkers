class_name ChapaevBossPiece
extends ChapaevPiece
## Шашка боссфайта «Алый батальон». Расширяет ChapaevPiece видом (kind) и двумя
## префабами: шашки игрока (из скина) и шашки босса (анимации Гвардеец, Гвардеец_П, ...).
##
## Цвет-владелец: is_white == true — шашка игрока (PLAYER, PRISONER),
## is_white == false — шашка босса (GUARD ... EMPEROR).

enum Kind { PLAYER, PRISONER, GUARD, LIEUTENANT, MAJOR, GENERAL, LORD, EMPEROR }

## Имена анимаций в префабе босса. Для перевёрнутой стороны добавляется суффикс _П.
const BOSS_ANIMATIONS: Dictionary = {
	Kind.PRISONER: &"Пленный",
	Kind.GUARD: &"Гвардеец",
	Kind.LIEUTENANT: &"Лейтенант",
	Kind.MAJOR: &"Майор",
	Kind.GENERAL: &"Генерал",
	Kind.LORD: &"Лорд-Командующий",
	Kind.EMPEROR: &"Император",
}
const FLIPPED_SUFFIX: String = "_П"

## Запасная отрисовка (если префабов нет): буква и цвет.
const FALLBACK_LABELS: Dictionary = {
	Kind.PLAYER: "", Kind.PRISONER: "П", Kind.GUARD: "Г", Kind.LIEUTENANT: "Л",
	Kind.MAJOR: "М", Kind.GENERAL: "Ген", Kind.LORD: "ЛК", Kind.EMPEROR: "И",
}
const FALLBACK_COLORS: Dictionary = {
	Kind.PLAYER: Color("#EDEDED"), Kind.PRISONER: Color("#B9C6D6"),
	Kind.GUARD: Color("#8E1B1B"), Kind.LIEUTENANT: Color("#B0302A"),
	Kind.MAJOR: Color("#C4552B"), Kind.GENERAL: Color("#7A1230"),
	Kind.LORD: Color("#4D0A1C"), Kind.EMPEROR: Color("#E0B020"),
}

var kind: Kind = Kind.PLAYER
## Во сколько раз слабее запуск (у пленного < 1).
var launch_multiplier: float = 1.0

var player_sprite: AnimatedSprite2D = null
var boss_sprite: AnimatedSprite2D = null
var _visual_ready: bool = false


func setup_boss(new_kind: Kind, diameter: float, player_scene: PackedScene,
		boss_scene: PackedScene, sprite_scale: Vector2, bounce: float) -> void:
	kind = new_kind
	# Спрайт босса создаём до базового setup (он вызовет refresh_visual).
	if boss_scene != null:
		boss_sprite = boss_scene.instantiate() as AnimatedSprite2D
	super.setup(is_player_side_kind(kind), diameter, player_scene, sprite_scale, bounce)
	player_sprite = sprite
	if boss_sprite != null:
		boss_sprite.scale = sprite_scale
		add_child(boss_sprite)
	_visual_ready = true
	refresh_visual()


static func is_player_side_kind(k: Kind) -> bool:
	return k == Kind.PLAYER or k == Kind.PRISONER


func is_boss_side() -> bool:
	return not is_white


## Превращение: гвардеец ↔ пленный, шашка игрока → гвардеец, звание и т.д.
func become(new_kind: Kind) -> void:
	kind = new_kind
	is_white = is_player_side_kind(new_kind)
	pending_flip = false
	refresh_visual()


func visual_animation() -> StringName:
	if kind == Kind.PLAYER:
		return &"Низ_Ч" if pending_flip else &"Верх_Б"
	if kind == Kind.PRISONER:
		# Пленный перевернулся — станет гвардейцем.
		return &"Гвардеец" if pending_flip else &"Пленный"
	var base_name: String = String(BOSS_ANIMATIONS[kind])
	return StringName(base_name + FLIPPED_SUFFIX) if pending_flip else StringName(base_name)


func refresh_visual() -> void:
	if not _visual_ready:
		queue_redraw()
		return
	var use_boss: bool = kind != Kind.PLAYER
	if player_sprite != null:
		player_sprite.visible = not use_boss
	if boss_sprite != null:
		boss_sprite.visible = use_boss
	sprite = boss_sprite if use_boss else player_sprite
	if sprite != null:
		var anim: StringName = visual_animation()
		if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(anim):
			sprite.animation = anim
			sprite.frame = 0
			sprite.stop()
		else:
			push_warning("ChapaevBossPiece: в префабе нет анимации '%s'" % anim)
	queue_redraw()


func _draw() -> void:
	if sprite != null:
		return
	draw_circle(Vector2.ZERO, radius, FALLBACK_COLORS.get(kind, Color.WHITE))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32,
			Color("#FFFFFF") if pending_flip else Color("#808080"), 2.0, true)
	var text: String = FALLBACK_LABELS.get(kind, "")
	if text != "":
		var font := ThemeDB.fallback_font
		draw_string(font, Vector2(-radius * 0.5, 5.0), text,
				HORIZONTAL_ALIGNMENT_CENTER, radius, 14, Color.WHITE)
