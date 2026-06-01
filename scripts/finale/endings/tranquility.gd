extends Control

# P21 / B1 — E5: preload для FinaleStateConst (доступ к enum).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Проход 21 / A7 — Концовка «Спокойствие» (Tranquility) — СКРЫТАЯ.
#
# Контекст: finale_idle_seconds >= 30*60 (бездействие 30 минут в финале).
# Триггер срабатывает через Narrator.react("meta_idle_30") / FinaleManager.choose_ending().
#
# Placeholder визуал:
#   - Оранжево-розовый ColorRect (закат, Color(1.0, 0.6, 0.5, 1.0)).
#   - «Кошка» — placeholder ColorRect-эллипс (кружочек 60×40, тёплый цвет);
#     если ассет cat_sleep найден в studio_room — используем его.
#   - Label «здесь спит кошка» (placeholder).
#   - AudioStreamPlayer — placeholder (без реального stream; при наличии пустого
#     ресурса можно подключить; сейчас создаётся но остаётся без stream).
#   - Label реплики Рассказчика (серии end_tranquility_*).
#   - Медленный fade-out за 90 секунд.
#
# Геймплей: нет интерактивности. Только наблюдение.
#   Рассказчик произносит 3 реплики в течение 90 секунд, потом мягкий fade-out.
#
# Длительность: 90 с.

const ENDING_DURATION_SEC: float = 90.0

# Тайминги реплик (секунды от старта).
const NARRATOR_1_AT: float = 6.0    # end_tranquility_1: «Ты ничего не делаешь.»
const NARRATOR_2_AT: float = 35.0   # end_tranquility_2: тишина — только птицы
const NARRATOR_3_AT: float = 65.0   # end_tranquility_3: «Ожидание — твой последний свободный поступок.»
const FADEOUT_AT: float = 78.0      # начало fade-out

# Анимация кошки (покачивание).
const BG_PATH: String = "res://art/finale/tranquility.png"
const CAT_SWAY_AMP: float = 3.0
const CAT_SWAY_FREQ: float = 0.18   # very slow — sleeping breath

var _bg: ColorRect
var _cat_node: Control     # placeholder кружочек или Sprite2D
var _cat_label: Label
var _narrator_label: Label
var _audio_player: AudioStreamPlayer
var _fade_overlay: ColorRect

var _elapsed: float = 0.0
var _finished: bool = false
var _narrator_1_done: bool = false
var _narrator_2_done: bool = false
var _narrator_3_done: bool = false
var _fade_started: bool = false

# Позиция кошки (центрирована с небольшим смещением вниз).
var _cat_base_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_start_ending_sequence()


func _process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta

	# Реплики Рассказчика по таймингу.
	if not _narrator_1_done and _elapsed >= NARRATOR_1_AT:
		_narrator_1_done = true
		_play_narrator_1()
	if not _narrator_2_done and _elapsed >= NARRATOR_2_AT:
		_narrator_2_done = true
		_play_narrator_2()
	if not _narrator_3_done and _elapsed >= NARRATOR_3_AT:
		_narrator_3_done = true
		_play_narrator_3()

	# Fade-out.
	if not _fade_started and _elapsed >= FADEOUT_AT:
		_fade_started = true
		_start_fadeout()

	# Конец концовки.
	if _elapsed >= ENDING_DURATION_SEC:
		_trigger_finish()

	# Анимация кошки — медленное покачивание.
	_animate_cat(delta)


# --- UI ---

func _build_ui() -> void:
	# Background: real PNG when available, warm sunset ColorRect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(0.0, 0.0, 0.0, 0.0)  # transparent placeholder
		add_child(_bg)
	else:
		_bg = ColorRect.new()
		_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bg.color = Color(1.0, 0.6, 0.5, 1.0)
		add_child(_bg)

	# Попытка загрузить существующий cat asset.
	_cat_node = _try_load_cat_asset()
	add_child(_cat_node)

	# Label под кошкой.
	_cat_label = Label.new()
	_cat_label.text = "здесь спит кошка"
	_cat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cat_label.add_theme_font_size_override("font_size", 13)
	_cat_label.add_theme_color_override("font_color", Color(0.4, 0.2, 0.1, 0.6))
	_cat_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_cat_label.offset_top = 50.0
	_cat_label.offset_bottom = 80.0
	_cat_label.offset_left = -100.0
	_cat_label.offset_right = 100.0
	add_child(_cat_label)

	# AudioStreamPlayer — placeholder без реального stream.
	# При появлении assets/audio/birds_ambient.ogg — подключить вручную.
	_audio_player = AudioStreamPlayer.new()
	_audio_player.name = "BirdsAmbientPlayer"
	# [TODO Антон: _audio_player.stream = load("res://assets/audio/birds_ambient.ogg")]
	# _audio_player.autoplay = true
	# _audio_player.volume_db = -12.0
	add_child(_audio_player)

	# Narrator label — внизу экрана.
	_narrator_label = Label.new()
	_narrator_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_narrator_label.offset_top = -90.0
	_narrator_label.offset_bottom = -30.0
	_narrator_label.offset_left = -350.0
	_narrator_label.offset_right = 350.0
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_narrator_label.add_theme_font_size_override("font_size", 18)
	_narrator_label.add_theme_color_override("font_color", Color(0.2, 0.1, 0.05, 0.0))
	_narrator_label.text = ""
	add_child(_narrator_label)

	# Fade overlay.
	_fade_overlay = ColorRect.new()
	_fade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.color = Color(1.0, 0.95, 0.85, 0.0)  # тёплый белый fade
	add_child(_fade_overlay)


# Создаём placeholder кошку: Control с custom _draw (эллипс).
func _try_load_cat_asset() -> Control:
	# [TODO Артдир: заменить на реальный cat asset когда появится]
	# Пробуем найти asset в studio_room.
	var cat_placeholder := _make_cat_placeholder()
	return cat_placeholder


func _make_cat_placeholder() -> Control:
	# Рисуем кошку как простой тёплый эллипс (placeholder).
	var node := Control.new()
	node.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	node.offset_left = -45.0
	node.offset_right = 45.0
	node.offset_top = -25.0
	node.offset_bottom = 25.0
	node.draw.connect(_draw_cat.bind(node))
	_cat_base_pos = Vector2(0.0, 0.0)  # относительно node
	return node


func _draw_cat(node: Control) -> void:
	if not is_instance_valid(node):
		return
	var rect := node.get_rect()
	var center := rect.size * 0.5
	# Тело кошки — оранжевый эллипс через polygon-апроксимацию.
	var rx: float = 42.0
	var ry: float = 26.0
	var body_pts := PackedVector2Array()
	var seg: int = 32
	for i in range(seg):
		var angle: float = i * TAU / seg
		body_pts.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	node.draw_colored_polygon(body_pts, Color(0.9, 0.6, 0.3, 0.9))
	# Ушки — два маленьких треугольника.
	var ear_l := PackedVector2Array([
		center + Vector2(-28.0, -20.0),
		center + Vector2(-18.0, -36.0),
		center + Vector2(-10.0, -20.0),
	])
	var ear_r := PackedVector2Array([
		center + Vector2(10.0, -20.0),
		center + Vector2(18.0, -36.0),
		center + Vector2(28.0, -20.0),
	])
	node.draw_colored_polygon(ear_l, Color(0.9, 0.6, 0.3, 0.9))
	node.draw_colored_polygon(ear_r, Color(0.9, 0.6, 0.3, 0.9))
	# Хвост — дуга.
	node.draw_arc(center + Vector2(30.0, 15.0), 20.0, PI * 0.5, PI * 1.5, 24, Color(0.85, 0.55, 0.25, 0.8), 3.0)


# Анимация кошки — медленное вертикальное покачивание (дыхание).
var _cat_sway_phase: float = 0.0

func _animate_cat(delta: float) -> void:
	if not is_instance_valid(_cat_node):
		return
	_cat_sway_phase += CAT_SWAY_FREQ * delta * TAU
	var sway: float = sin(_cat_sway_phase) * CAT_SWAY_AMP
	# Плавно двигаем кошку вверх-вниз.
	_cat_node.offset_top = -25.0 + sway
	_cat_node.offset_bottom = 25.0 + sway
	_cat_node.queue_redraw()


# --- Sequence ---

func _start_ending_sequence() -> void:
	_elapsed = 0.0
	_finished = false
	_narrator_1_done = false
	_narrator_2_done = false
	_narrator_3_done = false
	_fade_started = false
	_cat_sway_phase = 0.0

	# Мягкий fade-in из белого.
	_fade_overlay.color = Color(1.0, 0.95, 0.85, 1.0)
	var tw := create_tween()
	tw.tween_property(_fade_overlay, "color", Color(1.0, 0.95, 0.85, 0.0), 3.0)


func _play_narrator_1() -> void:
	_show_narrator_text("[TODO Антон: «Ты ничего не делаешь. Давно ли ты позволял себе ничего не делать?»]")
	if Engine.has_singleton("Narrator"):
		Engine.get_singleton("Narrator").react("end_tranquility_1", true)


func _play_narrator_2() -> void:
	# Тишина — только птицы; текст пустой.
	_narrator_label.text = ""
	_narrator_label.modulate = Color(0.2, 0.1, 0.05, 0.0)
	if Engine.has_singleton("Narrator"):
		Engine.get_singleton("Narrator").react("end_tranquility_2", true)


func _play_narrator_3() -> void:
	_show_narrator_text("[TODO Антон: «Ожидание — твой последний свободный поступок. Спасибо за него.»]")
	if Engine.has_singleton("Narrator"):
		Engine.get_singleton("Narrator").react("end_tranquility_3", true)


func _show_narrator_text(text: String) -> void:
	_narrator_label.text = text
	var tw := create_tween()
	tw.tween_property(_narrator_label, "modulate", Color(0.2, 0.1, 0.05, 1.0), 2.0)
	tw.tween_interval(18.0)
	tw.tween_property(_narrator_label, "modulate", Color(0.2, 0.1, 0.05, 0.0), 3.0)


func _start_fadeout() -> void:
	# Очень мягкий fade в тёплый белый (не чёрный — светлый финал).
	var tw := create_tween()
	tw.tween_property(_fade_overlay, "color", Color(1.0, 0.95, 0.85, 1.0), 12.0)


func _trigger_finish() -> void:
	if _finished:
		return
	_finished = true
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(_on_finish)


func _on_finish() -> void:
	# P21 / B1 — E5: complete_ending() вместо progress_to_layer(6).
	FinaleManager.complete_ending(FinaleStateConst.Ending.TRANQUILITY)
	_show_future_epilog_offer()


# Pass 29 / Stream B — sunset ending is the warmest non-terminal beat, so the
# future epilog fits naturally. Terminal endings (Greedy / Burned / Breaker)
# skip this offer entirely.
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


# Helper: рисуем заполненный эллипс через polygon (Control.draw_ellipse не существует в GDScript).
# Используется в _draw_cat.
