class_name EndgameAnnouncementModal
extends Control

# P8 Артдир — Задача 1, «звон эпохи».
# Полноэкранный takeover-модал на ~4.8 секунд при входе в эндгейм
# (pending_event type=`campaign_complete`). Era-stamp display
# «%d · ЭПОХА ИТОГОВ» + intro lines + sequenced reveal 5 целей + кнопка
# «Начать эндгейм →».
#
# НЕ event_modal: эндгейм — не «ещё одно событие», а смена эпохи. У этого модала
# собственный layout (era-stamp + 5-row reveal + одиночная кнопка), плотнее
# scrim (0.7 vs 0.5 event_modal), длиннее sequence.
#
# Pause via TimeManager.push_modal_pause / pop_modal_pause — паттерн из
# ReleaseModal (release_modal.gd:73, 693).
#
# Использование:
#   var modal := EndgameAnnouncementModal.new()
#   modal.populate(event, goal_labels)
#   modal.choice_selected.connect(_on_endgame_announcement_choice)
#   parent.add_child(modal)
#   modal.appear()
#
# Где goal_labels = Array[String] из 5 русских названий целей по порядку
# EndgameManager.GOAL_IDS. Тексты берутся из EndgameManager — P7 уже наполнил.

signal choice_selected(event_id: int, choice_key: String)
signal dismissed()

const MODAL_W: float = 640.0
const SCRIM_ALPHA: float = 0.7    # плотнее event_modal — это главный момент

# Тайминги reveal-секвенции (длительности через Spacing.MOTION_*).
# Общая структура — см. phase-1-p8-artdir-endgame-finale.md §«Полная анимация».
const POP_IN_DURATION: float = 0.42       # MOTION_SLOW
const INTRO_LINE_FADE: float = 0.40
const INTRO_DELAY_STEP: float = 0.30
const INTRO_START: float = 0.42
const DIVIDER_FADE: float = 0.20
const DIVIDER_START: float = 1.42
const GOALS_HEADER_FADE: float = 0.30
const GOALS_HEADER_START: float = 1.62
const GOAL_FADE_DURATION: float = 0.30
const GOAL_DELAY_STEP: float = 0.30
const GOALS_START: float = 1.92
const CLOSE_BTN_FADE: float = 0.40
const CLOSE_BTN_START: float = 4.42
const STAMP_SHAKE_AMPL: float = 4.0
const STAMP_SHAKE_DURATION: float = 0.18

var _event_id: int = -1
var _scrim: ColorRect
var _card: PanelContainer
var _content: VBoxContainer
var _era_stamp_label: Label
var _intro_lines: Array[Label] = []
var _divider: HSeparator
var _goals_header: Label
var _goal_rows: Array[Control] = []
var _close_button: Button
var _option_key: String = "begin"
var _reveal_tweens: Array[Tween] = []
var _skipped: bool = false
var _ready_done: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Поднаследуем тему от parent (main theme — paper). Финал-тема НЕ применяется
	# здесь: это объявление эндгейма, ещё в основной игре.
	if theme == null and get_parent() is Control:
		theme = (get_parent() as Control).theme
	_build_layout()
	TimeManager.push_modal_pause()
	_ready_done = true


func _build_layout() -> void:
	# Scrim — INK 70% (плотнее event_modal).
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, SCRIM_ALPHA)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Card — центр экрана, MODAL_W min-width (высота auto).
	# Проход 2 / Этап 1: CenterContainer-обёртка вместо PRESET_CENTER +
	# position offset (баг центрирования на auto-grow Control).
	var card_wrap := CenterContainer.new()
	card_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	card_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_wrap)
	_card = PanelContainer.new()
	_card.theme_type_variation = "CardLg"
	_card.custom_minimum_size = Vector2(MODAL_W, 0)
	card_wrap.add_child(_card)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", Spacing.SPACE_3)
	_card.add_child(_content)


# Populate — заполняет содержимое. goal_labels — 5 строк по порядку
# EndgameManager.GOAL_IDS. Если P7 в endgame_manager переписал цели как
# нарратив — этот modal просто отображает их в чек-боксах.
func populate(event: Dictionary, goal_labels: Array) -> void:
	_event_id = int(event.get("id", -1))
	# Опция: берём первую (по спеке campaign_complete — единственная «begin»).
	var options: Array = event.get("options", [])
	if not options.is_empty():
		_option_key = String(options[0].get("key", "begin"))
	# Очищаем content.
	for child in _content.get_children():
		child.queue_free()
	_intro_lines.clear()
	_goal_rows.clear()
	# 1. Era-stamp.
	_build_era_stamp()
	# 2. Intro lines (2 строки).
	_build_intro_lines(event)
	# 3. Divider.
	_divider = HSeparator.new()
	_divider.modulate.a = 0.0
	_content.add_child(_divider)
	# 4. Goals header.
	_goals_header = Label.new()
	_goals_header.text = "ВПЕРЕДИ ПЯТЬ ВЕРШИН:"
	_goals_header.theme_type_variation = "caps"
	_goals_header.add_theme_color_override("font_color", Colors.INK)
	_goals_header.modulate.a = 0.0
	_content.add_child(_goals_header)
	# 5. 5 goal rows.
	for i in 5:
		var label_text: String = ""
		if i < goal_labels.size():
			label_text = String(goal_labels[i])
		else:
			label_text = "Цель %d" % (i + 1)
		var row := _make_goal_row(label_text)
		row.modulate.a = 0.0
		_content.add_child(row)
		_goal_rows.append(row)
	# 6. Кнопка «Начать эндгейм →» — invisible на старте.
	_build_close_button(options)


func _build_era_stamp() -> void:
	# Era-stamp — «1996 · ЭПОХА ИТОГОВ», display + caps + mustard.
	# Лёгкий paper-stamp shake при first frame (см. _animate_era_stamp).
	_era_stamp_label = Label.new()
	_era_stamp_label.text = "%d · ЭПОХА ИТОГОВ" % TimeManager.get_year()
	_era_stamp_label.theme_type_variation = "h1"
	_era_stamp_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	_era_stamp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(_era_stamp_label)


func _build_intro_lines(event: Dictionary) -> void:
	# 2 строки intro. Если P7 наполнил summary с переводом строки — split.
	# Иначе fallback на placeholder из спеки Артдира P8.
	var lines: PackedStringArray = PackedStringArray()
	var summary: String = String(event.get("summary", ""))
	if summary.contains("\n"):
		for s in summary.split("\n", false):
			lines.append(String(s).strip_edges())
	else:
		# Используем summary как одну строку + дополнительный intro fallback.
		if summary.is_empty():
			lines.append("Двадцать четыре года студии позади.")
			lines.append("Время подвести итоги.")
		else:
			lines.append(summary)
	for text in lines:
		var lbl := Label.new()
		lbl.text = text
		lbl.theme_type_variation = "body"
		lbl.add_theme_color_override("font_color", Colors.INK)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.modulate.a = 0.0
		_content.add_child(lbl)
		_intro_lines.append(lbl)


# Goal row — пустой чекбокс (14×14 border INK 2px) + body Label.
# По спеке Артдира П8 §«Структура announcement-модала эндгейма».
# Все 5 чек-боксов на этом экране показываются ПУСТЫМИ — это объявление того,
# что ВПЕРЕДИ; реальный прогресс показывается уже в endgame-card в правой
# колонке после dismiss.
func _make_goal_row(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	# Чекбокс — Control 14×14, нарисуем через ColorRect-border (4 полоски).
	var checkbox := Control.new()
	checkbox.custom_minimum_size = Vector2(14, 14)
	checkbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	checkbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 4 ColorRect для рамки 2px (top/bottom/left/right).
	for edge in ["top", "bottom", "left", "right"]:
		var bar := ColorRect.new()
		bar.color = Colors.INK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match edge:
			"top":
				bar.size = Vector2(14, 2)
				bar.position = Vector2.ZERO
			"bottom":
				bar.size = Vector2(14, 2)
				bar.position = Vector2(0, 12)
			"left":
				bar.size = Vector2(2, 14)
				bar.position = Vector2.ZERO
			"right":
				bar.size = Vector2(2, 14)
				bar.position = Vector2(12, 0)
		checkbox.add_child(bar)
	row.add_child(checkbox)
	# Label цели.
	var lbl := Label.new()
	lbl.text = text
	lbl.theme_type_variation = "body"
	lbl.add_theme_color_override("font_color", Colors.INK)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	return row


func _build_close_button(options: Array) -> void:
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_close_button = Button.new()
	var label_text: String = "Начать эндгейм →"
	if not options.is_empty():
		label_text = String(options[0].get("label", label_text))
		if not label_text.ends_with("→"):
			label_text = "%s →" % label_text
	_close_button.text = label_text
	_close_button.theme_type_variation = "h3"
	_close_button.custom_minimum_size = Vector2(220, 0)
	_close_button.modulate.a = 0.0
	_close_button.pressed.connect(_on_close_pressed)
	btn_row.add_child(_close_button)
	_content.add_child(btn_row)


# === Animation =============================================================

func appear() -> void:
	# Card pop-in (TRANS_BACK).
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	_card.pivot_offset = _card.size / 2.0
	var tw_pop := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_pop.tween_property(_card, "modulate:a", 1.0, POP_IN_DURATION)
	tw_pop.parallel().tween_property(_card, "scale", Vector2.ONE, POP_IN_DURATION)
	_reveal_tweens.append(tw_pop)
	# Scrim fade.
	_scrim.modulate.a = 0.0
	var tw_scrim := create_tween()
	tw_scrim.tween_property(_scrim, "modulate:a", 1.0, Spacing.MOTION_SLOW)
	_reveal_tweens.append(tw_scrim)
	# Era-stamp shake (после pop-in card'а).
	_animate_era_stamp_shake()
	# Sequenced reveal: intro → divider → goals_header → goals → close button.
	_animate_intro_lines()
	_animate_divider()
	_animate_goals_header()
	_animate_goals()
	_animate_close_button()


# «Paper-stamp» эффект: лёгкое scale-bump + горизонтальный shake.
# Запускается параллельно с pop-in card'а, видим сразу.
func _animate_era_stamp_shake() -> void:
	if _era_stamp_label == null:
		return
	_era_stamp_label.pivot_offset = _era_stamp_label.size / 2.0
	# Сначала bump scale 1.0 → 1.04 → 1.0 (легкий «штамп прокатился»).
	var tw_scale := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_scale.tween_interval(POP_IN_DURATION * 0.5)
	tw_scale.tween_property(_era_stamp_label, "scale", Vector2(1.04, 1.04), STAMP_SHAKE_DURATION)
	tw_scale.tween_property(_era_stamp_label, "scale", Vector2.ONE, STAMP_SHAKE_DURATION)
	_reveal_tweens.append(tw_scale)
	# И мелкий горизонтальный shake.
	var origin: Vector2 = _era_stamp_label.position
	var tw_shake := create_tween()
	tw_shake.tween_interval(POP_IN_DURATION * 0.5)
	tw_shake.tween_property(_era_stamp_label, "position:x", origin.x - STAMP_SHAKE_AMPL, STAMP_SHAKE_DURATION * 0.5)
	tw_shake.tween_property(_era_stamp_label, "position:x", origin.x + STAMP_SHAKE_AMPL, STAMP_SHAKE_DURATION * 0.5)
	tw_shake.tween_property(_era_stamp_label, "position:x", origin.x, STAMP_SHAKE_DURATION * 0.5)
	_reveal_tweens.append(tw_shake)


func _animate_intro_lines() -> void:
	for i in _intro_lines.size():
		var lbl: Label = _intro_lines[i]
		var delay: float = INTRO_START + float(i) * INTRO_DELAY_STEP
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(lbl, "modulate:a", 1.0, INTRO_LINE_FADE)
		_reveal_tweens.append(tw)


func _animate_divider() -> void:
	if _divider == null:
		return
	var tw := create_tween()
	tw.tween_interval(DIVIDER_START)
	tw.tween_property(_divider, "modulate:a", 1.0, DIVIDER_FADE)
	_reveal_tweens.append(tw)


func _animate_goals_header() -> void:
	if _goals_header == null:
		return
	var tw := create_tween()
	tw.tween_interval(GOALS_HEADER_START)
	tw.tween_property(_goals_header, "modulate:a", 1.0, GOALS_HEADER_FADE)
	_reveal_tweens.append(tw)


func _animate_goals() -> void:
	for i in _goal_rows.size():
		var row: Control = _goal_rows[i]
		var delay: float = GOALS_START + float(i) * GOAL_DELAY_STEP
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(row, "modulate:a", 1.0, GOAL_FADE_DURATION)
		_reveal_tweens.append(tw)


func _animate_close_button() -> void:
	if _close_button == null:
		return
	var tw := create_tween()
	tw.tween_interval(CLOSE_BTN_START)
	tw.tween_property(_close_button, "modulate:a", 1.0, CLOSE_BTN_FADE)
	_reveal_tweens.append(tw)


# Skip — ESC прокатывает все tween'ы. Кнопка появляется через 0.2с после skip.
# Тот же приём что в ReleaseModal (release_modal.gd:634).
func _skip_reveal() -> void:
	if _skipped:
		return
	_skipped = true
	for tw in _reveal_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_reveal_tweens.clear()
	if _card != null:
		_card.modulate.a = 1.0
		_card.scale = Vector2.ONE
	if _scrim != null:
		_scrim.modulate.a = 1.0
	if _era_stamp_label != null:
		_era_stamp_label.scale = Vector2.ONE
	for lbl in _intro_lines:
		if is_instance_valid(lbl):
			lbl.modulate.a = 1.0
	if _divider != null:
		_divider.modulate.a = 1.0
	if _goals_header != null:
		_goals_header.modulate.a = 1.0
	for row in _goal_rows:
		if is_instance_valid(row):
			row.modulate.a = 1.0
	if _close_button != null and is_instance_valid(_close_button):
		_close_button.modulate.a = 1.0


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			_skip_reveal()
			get_viewport().set_input_as_handled()


func _on_close_pressed() -> void:
	choice_selected.emit(_event_id, _option_key)
	_dismiss()


func _dismiss() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, Spacing.MOTION_BASE)
	tw.tween_callback(func():
		if _ready_done:
			TimeManager.pop_modal_pause()
			_ready_done = false
		dismissed.emit()
		queue_free())


# Защитный pop modal pause если node free'ится до dismiss.
func _exit_tree() -> void:
	if _ready_done:
		TimeManager.pop_modal_pause()
		_ready_done = false
