class_name BoardNotation
extends Control
## Рамка с нумерацией вокруг шахматной доски: чёрная окантовка, на ней белые
## буквы a-h и цифры 1-8 (сверху, снизу, слева и справа), как на настоящей доске.
## Создаётся из кода одной строкой (см. create_for) и подстраивается под переворот
## доски (set_flipped).
## Как работает: рамка занимает место доски в сцене, а сама доска становится её
## дочерним узлом со смещением на ширину окантовки. Поэтому работает и тогда, когда
## доска лежит в контейнере (VBoxContainer и т.п.), и когда нет.

const FILES := "abcdefgh"

var _board_size: int = 8
var _frame_color: Color = Color.BLACK
var _text_color: Color = Color.WHITE
var _top_files: Array[Label] = []
var _bottom_files: Array[Label] = []
var _left_ranks: Array[Label] = []
var _right_ranks: Array[Label] = []


## Создаёт рамку вокруг board.
##   border_width — ширина окантовки в пикселях (на экране 540 px при доске 480 px — не больше 30)
##   cell_size    — размер клетки доски в пикселях
## Вызывать ПОСЛЕ того, как у доски заданы якоря и смещения (в setup_interface).
static func create_for(
		board: Control,
		border_width: float,
		cell_size: float,
		board_size: int = 8,
		frame_color: Color = Color.BLACK,
		text_color: Color = Color.WHITE) -> BoardNotation:
	var notation := BoardNotation.new()
	notation._build(board, border_width, cell_size, board_size, frame_color, text_color)
	return notation


func _build(board: Control, border_width: float, cell_size: float,
		board_size: int, frame_color: Color, text_color: Color) -> void:
	var parent := board.get_parent()
	if parent == null:
		push_error("BoardNotation: у доски нет родителя")
		return

	name = "BoardNotation"
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # сама рамка нажатия не перехватывает (клетки доски — получают)
	_board_size = board_size
	_frame_color = frame_color
	_text_color = text_color

	var side: float = cell_size * board_size
	var total: float = side + 2.0 * border_width
	custom_minimum_size = Vector2(total, total)

	if parent is Container:
		# Доска лежит в контейнере: рамка занимает её место и берёт на себя её размер.
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER  # по центру контейнера
		size_flags_vertical = board.size_flags_vertical
		size_flags_stretch_ratio = board.size_flags_stretch_ratio
	else:
		# Доска стоит на обычном Control: те же якоря, смещения шире на ширину окантовки.
		anchor_left = board.anchor_left
		anchor_top = board.anchor_top
		anchor_right = board.anchor_right
		anchor_bottom = board.anchor_bottom
		offset_left = board.offset_left - border_width
		offset_top = board.offset_top - border_width
		offset_right = board.offset_right + border_width
		offset_bottom = board.offset_bottom + border_width

	# Рамка встаёт в сцене на место доски, доска переезжает внутрь рамки.
	var board_index: int = board.get_index()
	parent.add_child(self)
	parent.move_child(self, board_index)
	board.reparent(self, false)

	# Доска внутри рамки: левый верхний угол, отступ = ширина окантовки.
	board.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	board.offset_left = border_width
	board.offset_top = border_width
	board.offset_right = border_width + side
	board.offset_bottom = border_width + side

	var font_size: int = maxi(int(border_width * 0.8), 10)
	for i in range(board_size):
		var offset: float = border_width + i * cell_size

		_top_files.append(_make_label(offset, 0.0-8, cell_size, border_width, font_size))
		_bottom_files.append(_make_label(offset, border_width + side-8, cell_size, border_width, font_size))

		_left_ranks.append(_make_label(0.0, offset, border_width, cell_size, font_size))
		_right_ranks.append(_make_label(border_width + side, offset, border_width, cell_size, font_size))

	set_flipped(false)


func _make_label(x: float, y: float, w: float, h: float, font_size: int) -> Label:
	var label := Label.new()
	label.position = Vector2(x, y)
	label.size = Vector2(w, h)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", _text_color)
	label.add_theme_font_size_override("font_size", font_size)

	add_child(label)

	# Смещаем только текст внутри Label
	label.add_theme_constant_override("line_spacing", 0)

	return label


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _frame_color)


## flipped = false: белые внизу (a..h слева направо, 8..1 сверху вниз).
## flipped = true: чёрные внизу (h..a слева направо, 1..8 сверху вниз).
func set_flipped(flipped: bool) -> void:
	for i in range(_top_files.size()):
		var file_index: int = (_board_size - 1 - i) if flipped else i
		var rank_number: int = (i + 1) if flipped else (_board_size - i)
		_top_files[i].text = FILES[file_index]
		_bottom_files[i].text = FILES[file_index]
		_left_ranks[i].text = str(rank_number)
		_right_ranks[i].text = str(rank_number)
