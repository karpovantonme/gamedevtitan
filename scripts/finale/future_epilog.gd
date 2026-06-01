# Future epilog — light narrative coda offered after non-terminal endings
# (Architect, Sleepy, Tranquility). Burned / Breaker / Greedy stay terminal
# and never reach this scene.
#
# Tone follows the Prologue: a handful of short stanzas, soft fade in / out,
# no economy. Each stanza is a one-line glimpse of the studio in era_future —
# a release headline, a quiet moment, a final breath. Player presses to
# advance; an "Закрыть" button is always visible.
#
# Pass 29 / Stream B — not a system, a coda. Anton can rewrite the lines
# without touching code; structure stays trivial.

class_name FutureEpilog
extends Control

signal closed

const FADE_IN_SEC: float = 1.2
const FADE_OUT_SEC: float = 1.4

# Stanzas are intentionally short and ambient — placeholder copy that Anton
# will rewrite. Tone: looking through a window into the future, not a sequel.
const STANZAS: Array[String] = [
	"Прошёл год после.",
	"Студия по-прежнему открыта по утрам — кофе варится сам.",
	"На полке появилась игра, в которой никто из вас не уверен.",
	"Она расходится тиражом, которому ты бы не поверил в 1972-м.",
	"В окне — голограмма соседнего города. В студии — те же лампы.",
	"Кошка спит на стуле, в котором сидел Бор. Стул не двигали.",
	"Кто-то нанял двух молодых. Они ходят тише, чем ходил ты.",
	"Игры теперь делают шестеро, или один, или нейросеть — какая разница.",
	"Ты заглянул и закрыл дверь. Хорошо, что заглянул.",
]

var _bg: ColorRect = null
var _label: Label = null
var _close_btn: Button = null
var _idx: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_layout()
	modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, FADE_IN_SEC)
	_show_stanza()


func _build_layout() -> void:
	_bg = ColorRect.new()
	_bg.color = Color(0.06, 0.07, 0.12, 0.92)
	_bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(640, 160)
	_label.add_theme_color_override("font_color", Color(0.92, 0.90, 0.84))
	_label.add_theme_font_size_override("font_size", 24)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_label)

	_close_btn = Button.new()
	_close_btn.text = "Закрыть"
	_close_btn.size_flags_horizontal = SIZE_SHRINK_END
	_close_btn.position = Vector2(0, 0)
	# Keep the close affordance visible on every stanza — compass rule "each
	# screen has a visible exit". Anchored to the top-right.
	_close_btn.anchor_left = 1.0
	_close_btn.anchor_right = 1.0
	_close_btn.offset_left = -120.0
	_close_btn.offset_right = -16.0
	_close_btn.offset_top = 16.0
	_close_btn.offset_bottom = 44.0
	_close_btn.pressed.connect(_fade_out_and_close)
	_style_close_button(_close_btn)
	add_child(_close_btn)


func _show_stanza() -> void:
	if _idx >= STANZAS.size():
		_fade_out_and_close()
		return
	_label.text = STANZAS[_idx]
	_label.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(_label, "modulate:a", 1.0, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_advance()
		accept_event()
	elif event is InputEventKey and (event as InputEventKey).pressed:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_fade_out_and_close()
		else:
			_advance()
		accept_event()


func _advance() -> void:
	_idx += 1
	_show_stanza()


func _fade_out_and_close() -> void:
	var tw: Tween = create_tween()
	tw.tween_property(self, "modulate:a", 0.0, FADE_OUT_SEC)
	tw.tween_callback(func ():
		closed.emit()
		queue_free()
	)


# Apply paper+ink styling to the close button so it matches the warm-paper
# design language used in Settings and other modals. The dark background of
# the epilog is intentional (meditative tone); only the button chrome is warmed.
func _style_close_button(btn: Button) -> void:
	var make_sb := func(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.corner_radius_top_left = 4
		sb.corner_radius_top_right = 4
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_bottom_right = 4
		sb.content_margin_left = 12.0
		sb.content_margin_right = 12.0
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
		return sb
	btn.add_theme_stylebox_override("normal",   make_sb.call(Colors.PAPER_3,  Colors.INK_FAINT, 1))
	btn.add_theme_stylebox_override("hover",    make_sb.call(Colors.PAPER_2,  Colors.MUSTARD_2, 1))
	btn.add_theme_stylebox_override("pressed",  make_sb.call(Colors.PAPER_4,  Colors.INK_SOFT,  2))
	btn.add_theme_stylebox_override("focus",    make_sb.call(Colors.PAPER_2,  Colors.MUSTARD_2, 2))
	btn.add_theme_stylebox_override("disabled", make_sb.call(Colors.PAPER_4,  Colors.PAPER_4,   1))
	btn.add_theme_color_override("font_color",         Colors.INK)
	btn.add_theme_color_override("font_hover_color",   Colors.INK)
	btn.add_theme_color_override("font_pressed_color", Colors.INK_PRESS)
	btn.add_theme_font_size_override("font_size", 14)
