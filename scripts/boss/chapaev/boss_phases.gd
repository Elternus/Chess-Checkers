class_name ChapaevBossPhases
extends RefCounted
## Данные фаз боссфайта: названия, цвета клеток, построения. Поле — 480×480
## (клетка 60), босс сверху, игрок снизу. Всё считается в координатах поля.

const K = ChapaevBossPiece.Kind

const FIELD: float = 480.0
const CELL: float = 60.0
const BASE_PLAYER_COUNT: int = 8
const MAX_PLAYER_COUNT: int = 12

const PHASE_NAMES: Array[String] = [
	"Стена", "Клин", "Ромб", "Двойной эшелон", "Последний герой",
]
## Цвета светлых и тёмных клеток для каждой фазы (плавно переходят друг в друга).
const LIGHT_COLORS: Array[Color] = [
	Color("#EBD7C0"), Color("#EBC4BA"), Color("#E2AAA2"), Color("#C98F8F"), Color("#8C6868"),
]
const DARK_COLORS: Array[Color] = [
	Color("#9E6B4B"), Color("#A24F45"), Color("#8A3636"), Color("#5B2323"), Color("#2B1515"),
]


## Построение босса для фазы 1..4: массив {"kind", "pos"}.
static func boss_layout(phase: int) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	match phase:
		1:  # Стена: ряд из 8 гвардейцев, на 2-м ряду по центру лейтенант.
			for i in range(8):
				list.append({"kind": K.GUARD, "pos": Vector2(CELL * (i + 0.5), CELL * 0.5)})
			list.append({"kind": K.LIEUTENANT, "pos": Vector2(FIELD * 0.5, CELL * 1.5)})
		2:  # Клин: треугольник без основания, вершина смотрит на игрока, за ним майор.
			for p in [Vector2(240, 165), Vector2(195, 120), Vector2(285, 120),
					Vector2(150, 75), Vector2(330, 75), Vector2(105, 30), Vector2(375, 30)]:
				list.append({"kind": K.GUARD, "pos": p})
			list.append({"kind": K.MAJOR, "pos": Vector2(240, 75)})
		3:  # Ромб: 8 гвардейцев по контуру, угол к игроку, в центре генерал.
			for p in [Vector2(240, 195), Vector2(195, 157), Vector2(285, 157),
					Vector2(150, 120), Vector2(330, 120), Vector2(195, 82),
					Vector2(285, 82), Vector2(240, 45)]:
				list.append({"kind": K.GUARD, "pos": p})
			list.append({"kind": K.GENERAL, "pos": Vector2(240, 120)})
		4:  # Двойной эшелон: дуга гвардейцев, лорд-командующий, ещё линия гвардейцев.
			for p in [Vector2(240, 190), Vector2(175, 172), Vector2(305, 172),
					Vector2(127, 125), Vector2(353, 125)]:
				list.append({"kind": K.GUARD, "pos": p})
			list.append({"kind": K.LORD, "pos": Vector2(240, 110)})
			for x in [90, 150, 210, 270, 330, 390]:
				list.append({"kind": K.GUARD, "pos": Vector2(x, 30)})
	return list


## Построение игрока: kinds — виды шашек (1..12). Первые 8 — в нижнем ряду,
## остальные — во втором. Каждый ряд симметрично по центру поля.
static func player_layout(kinds: Array) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var first_row: int = mini(kinds.size(), BASE_PLAYER_COUNT)
	var second_row: int = kinds.size() - first_row
	var index: int = 0
	for row_info in [[first_row, FIELD - CELL * 0.5], [second_row, FIELD - CELL * 1.5]]:
		var count: int = row_info[0]
		var y: float = row_info[1]
		for i in range(count):
			var x: float = FIELD * 0.5 + (i - (count - 1) * 0.5) * CELL
			list.append({"kind": kinds[index], "pos": Vector2(x, y)})
			index += 1
	return list
