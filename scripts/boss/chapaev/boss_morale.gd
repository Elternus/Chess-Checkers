class_name BossMorale
extends RefCounted
## Боевой дух босса «Алый батальон» (0..100). Хранит значение, состояние и множители.
## Сам ничего не знает про шашки: игра вызывает add() при потерях/выбивании.

signal changed(value: int, state: int, delta: int)

enum State { SUPPRESSED, CONFIDENT, INSPIRED, UNBREAKABLE }

const MAX_VALUE: int = 100
## С какого значения начинается каждое состояние (по таблице из правил).
const STATE_STARTS: Array[int] = [0, 30, 60, 85]
const STATE_NAMES: Array[String] = ["Подавленный", "Уверенный", "Воодушевлённый", "Несокрушимый"]

## Кривая характеристик. Между строками значения плавно интерполируются.
## Колонки: [дух, масса (сложнее оттолкнуть), порог переворота (сложнее перевернуть),
##           разброс угла бота в градусах, разброс силы бота]
## На 0 всё как у шашек игрока (масса 1, порог ×1). Подбирайте цифры здесь.
const CURVE: Array = [
	[0, 1.00, 1.00, 10.0, 0.10],
	[30, 1.15, 1.30, 7.0, 0.07],
	[60, 1.40, 1.80, 4.0, 0.04],
	[85, 1.70, 2.60, 2.0, 0.02],
	[100, 1.80, 3.00, 1.0, 0.01],
]

var value: int = 0
## true — у босса император: дух всегда максимальный и не меняется.
var locked: bool = false


func reset(start_value: int = 0) -> void:
	locked = false
	value = clampi(start_value, 0, MAX_VALUE)
	changed.emit(value, get_state(), 0)


func lock_at_max() -> void:
	locked = true
	var delta := MAX_VALUE - value
	value = MAX_VALUE
	changed.emit(value, get_state(), delta)


func unlock() -> void:
	locked = false


func add(amount: int) -> void:
	if locked or amount == 0:
		return
	var new_value := clampi(value + amount, 0, MAX_VALUE)
	var delta := new_value - value
	if delta == 0:
		return
	value = new_value
	changed.emit(value, get_state(), delta)


func get_state() -> int:
	return state_of(value)


static func state_of(v: int) -> int:
	var result := 0
	for i in range(STATE_STARTS.size()):
		if v >= STATE_STARTS[i]:
			result = i
	return result


## {"mass", "flip", "aim_deg", "power_err"} для значения духа v.
static func sample(v: int) -> Dictionary:
	var x := float(clampi(v, 0, MAX_VALUE))
	for i in range(CURVE.size() - 1):
		var a: Array = CURVE[i]
		var b: Array = CURVE[i + 1]
		if x <= float(b[0]):
			var t := inverse_lerp(float(a[0]), float(b[0]), x)
			return {
				"mass": lerpf(float(a[1]), float(b[1]), t),
				"flip": lerpf(float(a[2]), float(b[2]), t),
				"aim_deg": lerpf(float(a[3]), float(b[3]), t),
				"power_err": lerpf(float(a[4]), float(b[4]), t),
			}
	var last: Array = CURVE[CURVE.size() - 1]
	return {"mass": float(last[1]), "flip": float(last[2]),
			"aim_deg": float(last[3]), "power_err": float(last[4])}
