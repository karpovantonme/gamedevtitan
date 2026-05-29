class_name CinematicReview
extends ModalBase

# P18-C: Cinematic Press Review — последовательный показ рецензий критиков
# с typewriter-эффектом и pop-in модификаторами.
#
# Триггер: после ReleasedGame создан + если критик получил промо-копию.
# Открывается из phase_0_ui после _do_release, показывает одного критика за раз.
#
# Layout: LEFT (30%) профиль | CENTER (40%) typewriter | RIGHT (30%) модификаторы
#
# ESC / «Пропустить» — сразу к итоговому score (пропустить typewriter).
# «Дальше →» — активна только после завершения typewriter.
#
# Сигналы:
#   skipped()  — игрок нажал Пропустить (cinematic_mode = "always_important" / "always")
#   finished() — typewriter завершён, игрок нажал «Дальше →»
#
# Вызывающий код (phase_0_ui) управляет очередью критиков, слушая finished/skipped.

signal finished()
signal skipped()

# Количество символов в кадр при typewriter (при 60fps и ~300 chars = ~5 sec).
const CHARS_PER_FRAME: int = 1
# Задержка перед первым pop-in модификатором (секунды).
const MODIFIER_FIRST_DELAY: float = 1.0
# Задержка между последовательными pop-in (секунды).
const MODIFIER_STEP_DELAY: float = 0.5

var _critic_data: Dictionary = {}
var _project: Project = null
var _review_entry: Dictionary = {}   # { score, quote, modifier_breakdown, ... }

# Typewriter state.
var _full_text: String = ""
var _current_chars: int = 0
var _typewriter_done: bool = false
var _typewriter_active: bool = false

# UI refs.
var _scrim: ColorRect
var _left_panel: VBoxContainer
var _center_panel: VBoxContainer
var _right_panel: VBoxContainer
var _avatar_label: Label
var _critic_name_label: Label
var _archetype_label: Label
var _mood_label: Label
var _goodwill_label: Label
var _review_label: RichTextLabel
var _score_label: Label
var _next_btn: Button
var _skip_btn: Button
var _modifier_list: VBoxContainer

# Layout constants.
const CARD_WIDTH_MIN: int = 960
const CARD_HEIGHT_MIN: int = 540
const LEFT_MIN_W: int = 200
const RIGHT_MIN_W: int = 220


func _ready() -> void:
	super._ready()
	_attach_full_rect()
	_build_layout()


func _build_layout() -> void:
	# Scrim.
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.55)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Scrim click = skip (не dismiss — нажимаем Пропустить).
	var scrim_btn := Button.new()
	scrim_btn.flat = true
	scrim_btn.focus_mode = Control.FOCUS_NONE
	scrim_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim_btn.pressed.connect(_on_skip_pressed)
	_scrim.add_child(scrim_btn)

	# CenterContainer для карточки.
	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	# Карточка — PanelContainer с бумажным стилем.
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(CARD_WIDTH_MIN, CARD_HEIGHT_MIN)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Colors.PAPER_2
	card_style.border_color = Colors.INK
	card_style.set_border_width_all(Spacing.BORDER_W)
	card_style.corner_radius_top_left     = Spacing.R_XL
	card_style.corner_radius_top_right    = Spacing.R_XL
	card_style.corner_radius_bottom_left  = Spacing.R_XL
	card_style.corner_radius_bottom_right = Spacing.R_XL
	card_style.shadow_color  = Colors.INK
	card_style.shadow_offset = Spacing.SHADOW_OFFSET_LG
	card_style.shadow_size   = 0
	card.add_theme_stylebox_override("panel", card_style)
	wrap.add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_top",    Spacing.SPACE_6)
	margin.add_theme_constant_override("margin_bottom", Spacing.SPACE_6)
	margin.add_theme_constant_override("margin_left",   Spacing.SPACE_6)
	margin.add_theme_constant_override("margin_right",  Spacing.SPACE_6)
	card.add_child(margin)

	var vbox_outer := VBoxContainer.new()
	vbox_outer.add_theme_constant_override("separation", Spacing.SPACE_4)
	margin.add_child(vbox_outer)

	# Заголовок строки «ПРЕСС-РЕЦЕНЗИЯ».
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox_outer.add_child(title_row)
	var header_lbl := Label.new()
	header_lbl.text = "ПРЕСС-РЕЦЕНЗИЯ"
	header_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	header_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	title_row.add_child(header_lbl)
	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(header_spacer)
	# Score badge справа в заголовке.
	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_score_label.add_theme_color_override("font_color", Colors.MUSTARD)
	_score_label.text = "—"
	title_row.add_child(_score_label)

	var sep_top := HSeparator.new()
	sep_top.add_theme_color_override("color", Colors.PAPER_4)
	vbox_outer.add_child(sep_top)

	# Основная трёхколонная строка.
	var three_col := HBoxContainer.new()
	three_col.add_theme_constant_override("separation", Spacing.SPACE_5)
	three_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox_outer.add_child(three_col)

	# --- LEFT (30%) — профиль критика ---
	_left_panel = VBoxContainer.new()
	_left_panel.add_theme_constant_override("separation", Spacing.SPACE_3)
	_left_panel.custom_minimum_size = Vector2(LEFT_MIN_W, 0)
	_left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_panel.size_flags_stretch_ratio = 0.3
	three_col.add_child(_left_panel)

	# Avatar placeholder — квадрат с монограммой.
	var avatar_wrap := CenterContainer.new()
	_left_panel.add_child(avatar_wrap)
	_avatar_label = Label.new()
	_avatar_label.custom_minimum_size = Vector2(80, 80)
	_avatar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_avatar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_avatar_label.add_theme_font_size_override("font_size", Spacing.FS_H2)
	_avatar_label.add_theme_color_override("font_color", Colors.PAPER_2)
	var av_style := StyleBoxFlat.new()
	av_style.bg_color = Colors.INK_2
	av_style.corner_radius_top_left     = Spacing.R_XL
	av_style.corner_radius_top_right    = Spacing.R_XL
	av_style.corner_radius_bottom_left  = Spacing.R_XL
	av_style.corner_radius_bottom_right = Spacing.R_XL
	_avatar_label.add_theme_stylebox_override("normal", av_style)
	avatar_wrap.add_child(_avatar_label)

	_critic_name_label = Label.new()
	_critic_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_critic_name_label.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	_critic_name_label.add_theme_color_override("font_color", Colors.INK)
	_left_panel.add_child(_critic_name_label)

	_archetype_label = Label.new()
	_archetype_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_archetype_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_archetype_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_archetype_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_left_panel.add_child(_archetype_label)

	var sep_left := HSeparator.new()
	sep_left.add_theme_color_override("color", Colors.PAPER_3)
	_left_panel.add_child(sep_left)

	_mood_label = Label.new()
	_mood_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_mood_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_left_panel.add_child(_mood_label)

	_goodwill_label = Label.new()
	_goodwill_label.add_theme_font_size_override("font_size", Spacing.FS_SM)
	_goodwill_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_left_panel.add_child(_goodwill_label)

	var left_spacer := Control.new()
	left_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_panel.add_child(left_spacer)

	# Вертикальный разделитель.
	var vsep_l := VSeparator.new()
	vsep_l.add_theme_color_override("color", Colors.PAPER_4)
	three_col.add_child(vsep_l)

	# --- CENTER (40%) — typewriter ---
	_center_panel = VBoxContainer.new()
	_center_panel.add_theme_constant_override("separation", Spacing.SPACE_3)
	_center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center_panel.size_flags_stretch_ratio = 0.4
	_center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	three_col.add_child(_center_panel)

	# Scroll для длинного текста.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_center_panel.add_child(scroll)

	_review_label = RichTextLabel.new()
	_review_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_review_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_review_label.fit_content = true
	_review_label.scroll_active = false
	_review_label.bbcode_enabled = false
	_review_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_review_label.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	_review_label.add_theme_color_override("default_color", Colors.INK)
	_review_label.visible_characters = 0
	scroll.add_child(_review_label)

	# Вертикальный разделитель.
	var vsep_r := VSeparator.new()
	vsep_r.add_theme_color_override("color", Colors.PAPER_4)
	three_col.add_child(vsep_r)

	# --- RIGHT (30%) — модификаторы ---
	_right_panel = VBoxContainer.new()
	_right_panel.add_theme_constant_override("separation", Spacing.SPACE_2)
	_right_panel.custom_minimum_size = Vector2(RIGHT_MIN_W, 0)
	_right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_panel.size_flags_stretch_ratio = 0.3
	three_col.add_child(_right_panel)

	var mods_header := Label.new()
	mods_header.text = "ФАКТОРЫ"
	mods_header.add_theme_font_size_override("font_size", Spacing.FS_SM)
	mods_header.add_theme_color_override("font_color", Colors.INK_FAINT)
	_right_panel.add_child(mods_header)

	var sep_mods := HSeparator.new()
	sep_mods.add_theme_color_override("color", Colors.PAPER_3)
	_right_panel.add_child(sep_mods)

	_modifier_list = VBoxContainer.new()
	_modifier_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	_right_panel.add_child(_modifier_list)

	var right_spacer := Control.new()
	right_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_panel.add_child(right_spacer)

	# --- Bottom row: кнопки ---
	var sep_bottom := HSeparator.new()
	sep_bottom.add_theme_color_override("color", Colors.PAPER_4)
	vbox_outer.add_child(sep_bottom)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox_outer.add_child(btn_row)

	_skip_btn = Button.new()
	_skip_btn.text = "Пропустить cinematic"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(_on_skip_pressed)
	btn_row.add_child(_skip_btn)

	_next_btn = Button.new()
	_next_btn.text = "Дальше →"
	_next_btn.theme_type_variation = "Primary"
	_next_btn.focus_mode = Control.FOCUS_NONE
	_next_btn.disabled = true   # активна только после typewriter
	_next_btn.pressed.connect(_on_next_pressed)
	btn_row.add_child(_next_btn)


# Заполнить и запустить cinematic для одного критика.
# critic_entry — элемент из CriticsManager.evaluate_with_breakdown().
# project — текущий проект (для контекстных данных).
func populate(critic_entry: Dictionary, project: Project) -> void:
	_review_entry = critic_entry
	_project = project
	_critic_data = {}
	# Ищем критика в GameState.critics по id.
	var cid: String = String(critic_entry.get("id", ""))
	for c in GameState.critics:
		if String(c.get("id", "")) == cid:
			_critic_data = c
			break

	# LEFT — профиль.
	var name_str: String = String(critic_entry.get("name", "?"))
	var initials: String = _make_initials(name_str)
	_avatar_label.text = initials
	_critic_name_label.text = name_str

	var archetype: String = String(critic_entry.get("archetype", ""))
	_archetype_label.text = archetype if archetype != "" else "неизвестный архетип"

	var mood: float = float(critic_entry.get("mood", 50.0))
	_mood_label.text = "Настроение: %d / 100" % int(mood)

	var goodwill: int = int(critic_entry.get("goodwill", 0))
	if goodwill != 0:
		_goodwill_label.text = "Симпатия к серии: %+d" % goodwill
		_goodwill_label.add_theme_color_override("font_color",
			Colors.MUSTARD if goodwill > 0 else Colors.INK_SOFT)
	else:
		_goodwill_label.text = "Первый контакт с серией"

	# Score.
	var score: int = int(critic_entry.get("score", 0))
	_score_label.text = "%d/100" % score
	var score_color: Color = Colors.MUSTARD
	if score >= 80:
		score_color = Color(0.3, 0.7, 0.3, 1.0)  # зелёный
	elif score <= 40:
		score_color = Color(0.8, 0.25, 0.2, 1.0) # красный
	_score_label.add_theme_color_override("font_color", score_color)

	# CENTER — typewriter текст.
	var quote: String = String(critic_entry.get("quote", ""))
	if quote == "":
		quote = "Эта игра оставила неоднозначное впечатление. Разработчики явно вложили душу, но результат говорит сам за себя."
	_full_text = quote
	_review_label.text = _full_text
	_review_label.visible_characters = 0
	_current_chars = 0
	_typewriter_done = false

	# RIGHT — сбросить модификаторы (появятся с задержкой).
	for child in _modifier_list.get_children():
		child.queue_free()
	# Скрыть их сразу — разворачиваем по таймерам.
	var breakdown: Array = critic_entry.get("modifier_breakdown", [])
	_schedule_modifiers(breakdown)


func _make_initials(full_name: String) -> String:
	var parts := full_name.split(" ", false)
	var result := ""
	for p in parts:
		if p.length() > 0:
			result += p[0].to_upper()
	return result.left(2)


# Запланировать появление модификаторов с задержкой.
func _schedule_modifiers(breakdown: Array) -> void:
	for i in breakdown.size():
		var entry: Dictionary = breakdown[i]
		var delay: float = MODIFIER_FIRST_DELAY + float(i) * MODIFIER_STEP_DELAY
		var t := get_tree().create_timer(delay)
		t.timeout.connect(_spawn_modifier.bind(entry))


func _spawn_modifier(entry: Dictionary) -> void:
	if not is_inside_tree():
		return
	var label_text: String = String(entry.get("label", ""))
	var value: int = int(entry.get("value", 0))
	var color_key: String = String(entry.get("color", "neutral"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	row.modulate.a = 0.0
	row.scale = Vector2(0.7, 0.7)
	row.pivot_offset = Vector2(0, 0)
	_modifier_list.add_child(row)

	# Значение (±N).
	var val_lbl := Label.new()
	var value_str: String = "%+d" % value if value != 0 else "~"
	val_lbl.text = value_str
	val_lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	var val_color: Color = Colors.INK_SOFT
	if color_key == "green":
		val_color = Color(0.25, 0.65, 0.25, 1.0)
	elif color_key == "red":
		val_color = Color(0.75, 0.2, 0.18, 1.0)
	val_lbl.add_theme_color_override("font_color", val_color)
	val_lbl.custom_minimum_size = Vector2(36, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val_lbl)

	# Описание.
	var desc_lbl := Label.new()
	desc_lbl.text = label_text
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	desc_lbl.add_theme_color_override("font_color", Colors.INK_2)
	row.add_child(desc_lbl)

	# Pop-in анимация: scale 0.7→1.0, alpha 0→1.
	var tw := row.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(row, "scale", Vector2.ONE, 0.25)
	tw.parallel().tween_property(row, "modulate:a", 1.0, 0.2)


# Typewriter через _process.
func _process(delta: float) -> void:
	if not _typewriter_active or _typewriter_done:
		return
	if _review_label == null:
		return
	var total: int = _review_label.get_total_character_count()
	if total <= 0:
		_finish_typewriter()
		return
	_current_chars = min(_current_chars + CHARS_PER_FRAME, total)
	_review_label.visible_characters = _current_chars
	if _current_chars >= total:
		_finish_typewriter()


func _finish_typewriter() -> void:
	_typewriter_done = true
	_typewriter_active = false
	if _review_label != null:
		_review_label.visible_characters = -1  # показать всё
	if _next_btn != null:
		_next_btn.disabled = false


func appear() -> void:
	modulate.a = 0.0
	_typewriter_active = false
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)
	# Стартуем typewriter сразу после появления.
	tw.tween_callback(func():
		_typewriter_active = true)


func _on_skip_pressed() -> void:
	# Пропустить — завершить typewriter и все модификаторы мгновенно.
	_finish_typewriter()
	# Скрыть все незапущенные таймеры нет способа — просто показываем
	# все модификаторы сразу из breakdown.
	for child in _modifier_list.get_children():
		child.queue_free()
	var breakdown: Array = _review_entry.get("modifier_breakdown", [])
	for entry in breakdown:
		_spawn_modifier_instant(entry)
	skipped.emit()
	_dismiss()


func _spawn_modifier_instant(entry: Dictionary) -> void:
	var label_text: String = String(entry.get("label", ""))
	var value: int = int(entry.get("value", 0))
	var color_key: String = String(entry.get("color", "neutral"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	_modifier_list.add_child(row)

	var val_lbl := Label.new()
	val_lbl.text = "%+d" % value if value != 0 else "~"
	val_lbl.add_theme_font_size_override("font_size", Spacing.FS_BODY)
	var val_color: Color = Colors.INK_SOFT
	if color_key == "green":
		val_color = Color(0.25, 0.65, 0.25, 1.0)
	elif color_key == "red":
		val_color = Color(0.75, 0.2, 0.18, 1.0)
	val_lbl.add_theme_color_override("font_color", val_color)
	val_lbl.custom_minimum_size = Vector2(36, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = label_text
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_lbl.add_theme_font_size_override("font_size", Spacing.FS_SM)
	desc_lbl.add_theme_color_override("font_color", Colors.INK_2)
	row.add_child(desc_lbl)


func _on_next_pressed() -> void:
	finished.emit()
	_dismiss()


# ESC = пропустить (первое нажатие), закрыть (второе через ModalBase sentinel).
func _handle_escape() -> void:
	if not _typewriter_done:
		_on_skip_pressed()
	else:
		_dismiss()
