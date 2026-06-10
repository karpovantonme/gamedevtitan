extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Architect".
# Condition: rep >= 90 + 3+ cult releases + 1+ franchise with 5+ games rated >= 80
# (FinaleManager.choose_ending → ARCHITECT).
#
# Placeholder visual:
#   - Warm gold-brown ColorRect background (replaced by art/finale/architect.png when ready)
#   - HBoxContainer with cover placeholders for each released game
#   - 4 Narrator lines (end_architect_1..4) with Label fallback text
#   - Legacy "legend" text (from _level_3_data) fading in under the lines
#   - "Start over" button revealed after 60 s
#
# Audio: voice_end_architect_N.ogg — empty strings until Anton records them.

const ENDING_DURATION_SEC: float = 60.0
const COVER_PLACEHOLDER_SIZE: Vector2 = Vector2(120, 160)
const BG_COLOR: Color = Color(0.45, 0.35, 0.2, 1.0)  # warm gold-brown fallback
const BG_PATH: String = "res://art/finale/architect.png"

@onready var _bg: ColorRect = $BG
@onready var _gallery_container: HBoxContainer = $VBox/ScrollContainer/Gallery
@onready var _narrator_label: Label = $VBox/NarratorLabel
@onready var _legacy_label: Label = $VBox/LegacyLabel
@onready var _restart_btn: Button = $VBox/RestartBtn

var _sequence_timer: float = 0.0
var _sequence_phase: int = 0  # 0=line1, 1=line2, 2=pause, 3=line4, 4=button
var _narrator_lines: Array[String] = [
	"[TODO Антон: end_architect_1] Ты дошёл. Архитектор. Тот, кто строил миры, пока другие их ломали.",
	"[TODO Антон: end_architect_2] Здесь твои игры. Каждая — мост в чужую жизнь, который ты собрал из ничего.",
	"",  # silence — music only
	"[TODO Антон: end_architect_4] Ты сделал то, что мало кому удаётся. Спасибо, что прошёл этот путь со мной.",
]
# Phase delays (seconds): phase0→1, 1→2, 2→3, 3→4 (button reveal)
var _phase_delays: Array[float] = [10.0, 8.0, 18.0, 12.0]


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_build_gallery()
	_load_legacy_text()
	_start_ending_sequence()


func _process(delta: float) -> void:
	_sequence_timer += delta
	_advance_sequence()


# ---------- UI builder ----------

func _build_ui() -> void:
	# Background: real PNG when available, ColorRect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		move_child(tex, 0)
		_bg.color = Color(0.0, 0.0, 0.0, 0.0)  # transparent — PNG takes over
	else:
		_bg.color = BG_COLOR

	# "Start over" button — hidden until the sequence completes.
	_restart_btn.text = "Начать заново"
	_restart_btn.visible = false
	_restart_btn.pressed.connect(_on_restart_pressed)

	_narrator_label.text = ""
	_narrator_label.add_theme_font_size_override("font_size", 20)
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_legacy_label.text = ""
	_legacy_label.add_theme_font_size_override("font_size", 14)
	_legacy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legacy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legacy_label.modulate = Color(1, 1, 1, 0.7)
	_legacy_label.visible = false


# ---------- Cover gallery ----------

func _build_gallery() -> void:
	var games: Array = []
	if Engine.has_singleton("GameState"):
		games = GameState.released_games
	if games.is_empty():
		for i in range(3):
			_add_cover_placeholder("Игра %d" % (i + 1), Color(0.55, 0.45, 0.3))
		return
	for game in games:
		var title: String = String(game.get("title", "Без названия")) if game is Dictionary else String(game.title)
		_add_cover_placeholder(title, Color(0.5 + randf() * 0.2, 0.4 + randf() * 0.2, 0.25 + randf() * 0.1))


func _add_cover_placeholder(title: String, bg_color: Color) -> void:
	var frame: PanelContainer = PanelContainer.new()
	frame.custom_minimum_size = COVER_PLACEHOLDER_SIZE

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_right = 4
	style.corner_radius_bottom_left = 4
	frame.add_theme_stylebox_override("panel", style)

	var lbl: Label = Label.new()
	lbl.text = title
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	frame.add_child(lbl)
	_gallery_container.add_child(frame)


# ---------- Legacy text ----------

func _load_legacy_text() -> void:
	var legacy_text: String = ""
	if Engine.has_singleton("FinaleManager"):
		legacy_text = FinaleManager.get_legacy_level_3_for_branch("default_legend")
	else:
		legacy_text = "Игра, которую вы сделали тридцать лет назад, до сих пор перевыпускается. " \
			+ "Имя студии произносят шёпотом — не потому что её боятся, а потому что она стала именем. " \
			+ "У кого-то на стене висит постер вашей первой игры, и этот кто-то — ребёнок, " \
			+ "который теперь сам делает игры."
	_legacy_label.text = legacy_text


# ---------- Narrator sequence ----------

func _start_ending_sequence() -> void:
	_sequence_phase = 0
	_sequence_timer = 0.0
	_show_narrator_line(0)
	_narrator_react("end_architect_1")


func _advance_sequence() -> void:
	if _sequence_phase >= _phase_delays.size():
		return
	if _sequence_timer >= _phase_delays[_sequence_phase]:
		_sequence_timer = 0.0
		_sequence_phase += 1
		match _sequence_phase:
			1:
				_show_narrator_line(1)
				_narrator_react("end_architect_2")
			2:
				# Pause — clear text, let the music breathe.
				_narrator_label.text = ""
			3:
				_show_narrator_line(3)
				_narrator_react("end_architect_4")
				_legacy_label.visible = true
				var tw: Tween = create_tween()
				tw.tween_property(_legacy_label, "modulate:a", 1.0, 3.0)
			4:
				_on_finish()


func _show_narrator_line(idx: int) -> void:
	if idx < _narrator_lines.size() and not _narrator_lines[idx].is_empty():
		_narrator_label.text = _narrator_lines[idx]


func _narrator_react(key: String) -> void:
	# Narrator may not be registered in headless tests — silently skip if absent.
	if Engine.has_singleton("Narrator"):
		Narrator.react(key)


# ---------- Finish ----------

func _on_finish() -> void:
	_restart_btn.visible = true
	_show_future_epilog_offer()
	# complete_ending() is the canonical way to set ENDING_DONE — never write finale_layer directly.
	FinaleManager.complete_ending(FinaleStateConst.Ending.ARCHITECT)


# Pass 29 / Stream B — offer the era_future epilog after a non-terminal
# ending. Architect is one of the three "studio stays alive" endings, so the
# coda is allowed. Terminal endings (Greedy / Burned / Breaker) do not call
# this helper at all.
func _show_future_epilog_offer() -> void:
	var btn := Button.new()
	btn.text = "Заглянуть в будущее"
	btn.size_flags_horizontal = SIZE_SHRINK_CENTER
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_left = -120.0
	btn.offset_right = 120.0
	btn.offset_top = -88.0
	btn.offset_bottom = -56.0
	btn.pressed.connect(func ():
		btn.queue_free()
		var epilog := preload("res://scripts/finale/future_epilog.gd").new()
		add_child(epilog)
	)
	add_child(btn)


func _on_restart_pressed() -> void:
	get_tree().reload_current_scene()
