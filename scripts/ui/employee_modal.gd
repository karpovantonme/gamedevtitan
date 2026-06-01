class_name EmployeeModal
extends ModalBase

# Модал сотрудника (HANDOFF §9.4): аватар, имя, навыки, мораль, отношения,
# последние тики, кнопки. Реализован как layout-вариация EventModal'а
# (та же сетка scrim + paper card + pop-in).
#
# Проход 3 / Этап 1 (UX-доводка): ESC закрывает модал; клик по scrim снаружи
# карточки тоже закрывает (через прозрачную кнопку на scrim — уже работает).
# Сырые числа навыков (0.30, 0.55) и морали (♥61/100) убраны — игрок видит
# полоски и сердечко без чисел, как и в карточках кандидатов.
#
# Проход 4 / Этап 1: переехал на ModalBase — ESC, scrim-click, full-rect+deferred
# теперь общие. Сам файл оставляет только специфический layout (avatar, skills,
# morale, relationships, train/fire).

signal train_pressed(employee_id: String, stage: String)
signal fire_pressed(employee_id: String)

const MODAL_MAX_WIDTH: int = 560

var _scrim: ColorRect
var _card: PanelContainer
var _employee_id: String = ""


func _ready() -> void:
	super._ready()  # mouse_filter + theme inherit
	_attach_full_rect()  # FULL_RECT + deferred size (фикс employee Прохода 3)
	_build_layout()


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.4)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Проход 4 / Этап 1: scrim-click через общий helper из ModalBase.
	_install_scrim_click(_scrim)
	# Проход 2 / Этап 1: CenterContainer-обёртка вместо PRESET_CENTER +
	# position offset (баг центрирования на auto-grow Control).
	var card_wrap := CenterContainer.new()
	card_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	card_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_wrap)
	_card = PanelContainer.new()
	_card.theme_type_variation = "CardLg"
	_card.custom_minimum_size = Vector2(MODAL_MAX_WIDTH, 0)
	card_wrap.add_child(_card)


func populate(emp: Employee) -> void:
	_employee_id = emp.id
	# Удаляем старый контент карточки (если populate вызвали повторно).
	for child in _card.get_children():
		child.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_3)
	_card.add_child(box)
	# Заголовок: аватар + имя.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", Spacing.SPACE_3)
	header.add_child(_make_avatar(emp))
	var name_box := VBoxContainer.new()
	name_box.add_theme_constant_override("separation", Spacing.SPACE_1)
	var name_lbl := Label.new()
	name_lbl.text = emp.employee_name
	name_lbl.theme_type_variation = "h2"
	name_box.add_child(name_lbl)
	var status_lbl := Label.new()
	status_lbl.text = "доступен" if emp.is_available() else "вне работы до недели %d" % emp.unavailable_until_week
	status_lbl.theme_type_variation = "small"
	name_box.add_child(status_lbl)
	header.add_child(name_box)
	box.add_child(header)
	box.add_child(HSeparator.new())
	# Навыки — 4 progress-bar по стадиям. Проход 3 / Этап 1: убрали сырые
	# значения (0.30, 0.55) — игрок видит только полоску, как в карточках
	# кандидатов после Этапа 3 Прохода 2.
	var skills_label := Label.new()
	skills_label.text = "Навыки"
	skills_label.theme_type_variation = "caps"
	box.add_child(skills_label)
	for stage in ["design", "code", "art", "sound"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_3)
		var stage_lbl := Label.new()
		stage_lbl.text = ({"design":"Дизайн","code":"Код","art":"Арт","sound":"Звук"}).get(stage, stage)
		stage_lbl.custom_minimum_size = Vector2(80, 0)
		row.add_child(stage_lbl)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = emp.skill_for(stage)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(280, 14)
		bar.add_theme_stylebox_override("fill", UIThemeBuilder.stage_fill(stage))
		row.add_child(bar)
		box.add_child(row)
	# Pass 26 / Agent-1 — mood is no longer a 0..100 bar. The previous version
	# still leaked the raw number (`morale_bar.value = emp.morale`), so the
	# screen carried "настроение 50" visually even after removing the text.
	# The replacement is a label + one short prose sentence — the same prose
	# the studio-room mood glyph tooltip uses, kept in sync via the helper
	# below. No numbers, no bar, no implicit progress reading.
	var morale_row := HBoxContainer.new()
	morale_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	morale_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var morale_caption := Label.new()
	morale_caption.theme_type_variation = "caps"
	morale_caption.text = "Настроение"
	morale_caption.custom_minimum_size = Vector2(120, 0)
	morale_row.add_child(morale_caption)
	var morale_prose := Label.new()
	morale_prose.theme_type_variation = "small"
	morale_prose.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	morale_prose.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	morale_prose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	morale_prose.text = _mood_prose_for(emp.morale)
	morale_prose.add_theme_color_override("font_color", _mood_color_for(emp.morale))
	morale_row.add_child(morale_prose)
	box.add_child(morale_row)
	# Отношения.
	var rel_label := Label.new()
	rel_label.theme_type_variation = "caps"
	rel_label.text = "Отношения"
	box.add_child(rel_label)
	var rels_text: Array[String] = []
	for other in GameState.team:
		if other.id == emp.id:
			continue
		var score: float = RelationshipsManager.get_score(emp.id, other.id)
		rels_text.append("%s = %+.0f" % [other.employee_name, score])
	var rels_value := Label.new()
	rels_value.theme_type_variation = "small"
	rels_value.text = ", ".join(rels_text) if rels_text.size() > 0 else "—"
	box.add_child(rels_value)
	# Кнопки: тренировки.
	# P9 Этап 4 — UX-вылизывание:
	#   • train-кнопки disabled получают tooltip с объяснением причины;
	#   • «Закрыть» — отдельной строкой с tooltip (ESC тоже работает).
	box.add_child(HSeparator.new())
	var btns_box := VBoxContainer.new()
	btns_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	var train_label := Label.new()
	train_label.theme_type_variation = "caps"
	train_label.text = "Тренировать ($ %.0f)" % UpgradesManager.TRAIN_COST
	btns_box.add_child(train_label)
	var train_row := HBoxContainer.new()
	train_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	var stage_names: Dictionary = {"design":"Дизайн","code":"Код","art":"Арт","sound":"Звук"}
	for stage in ["design", "code", "art", "sound"]:
		var btn := Button.new()
		btn.text = "+%s" % stage_names.get(stage, stage)
		var can: bool = UpgradesManager.can_train(emp.id, stage)
		btn.disabled = not can
		if not can:
			btn.tooltip_text = "Нет денег (нужно %.0f$), навык максимальный или сотрудник временно недоступен." % UpgradesManager.TRAIN_COST
		else:
			btn.tooltip_text = "Прокачать %s за $ %.0f." % [stage_names.get(stage, stage), UpgradesManager.TRAIN_COST]
		btn.pressed.connect(_on_train_button.bind(stage))
		train_row.add_child(btn)
	btns_box.add_child(train_row)
	# Проход 20.2 / S5 — Задача 13: кнопка «Уволить» → эмитит fire_pressed.
	# Размещаем отдельной строкой после train-кнопок, визуально ниже разделителя.
	var action_sep := HSeparator.new()
	btns_box.add_child(action_sep)
	var fire_row := HBoxContainer.new()
	fire_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	var fire_btn := Button.new()
	fire_btn.text = "Уволить"
	fire_btn.tooltip_text = "Уволить сотрудника. Команда потеряет мораль, текущий проект просядет по прогрессу."
	fire_btn.add_theme_color_override("font_color", Colors.MAGENTA)
	fire_btn.pressed.connect(_on_fire_pressed)
	fire_row.add_child(fire_btn)
	var close_btn := Button.new()
	close_btn.text = "Закрыть"
	close_btn.tooltip_text = "Закрыть карточку. Также: Esc или клик вне карточки."
	close_btn.pressed.connect(_dismiss)
	fire_row.add_child(close_btn)
	btns_box.add_child(fire_row)
	box.add_child(btns_box)


func _make_avatar(emp: Employee) -> Control:
	var size_px: int = 96
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(size_px, size_px)
	var bg := ColorRect.new()
	bg.color = Colors.PAPER_3
	bg.size = Vector2(size_px, size_px)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(bg)
	var png_path: String = _avatar_png_for(emp.id)
	if ResourceLoader.exists(png_path):
		var tex := TextureRect.new()
		tex.texture = load(png_path)
		tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# Урок CLAUDE.md §27: не использовать set_anchors_preset(FULL_RECT) на
		# TextureRect с явным размером — preset перебивает size.
		tex.size = Vector2(size_px, size_px)
		tex.custom_minimum_size = Vector2(size_px, size_px)
		wrap.add_child(tex)
	return wrap


# Маппинг emp.id → PNG аватар. Идентичен studio_room.gd::_avatar_svg_for —
# синхронизирован с Opus-A (studio_room). При изменении — менять в обоих файлах.
func _avatar_png_for(employee_id: String) -> String:
	const STARTER_OVERRIDES: Dictionary = {
		"starter_1": "res://assets/generated/characters/avatar_designer_m_01.png",
		"starter_2": "res://assets/generated/characters/avatar_coder_m_01.png",
	}
	const TEAM_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_artist_f_01.png",
		"res://assets/generated/characters/avatar_artist_m_01.png",
		"res://assets/generated/characters/avatar_coder_f_01.png",
		"res://assets/generated/characters/avatar_coder_m_01.png",
		"res://assets/generated/characters/avatar_designer_f_01.png",
		"res://assets/generated/characters/avatar_designer_m_01.png",
		"res://assets/generated/characters/avatar_sound_m_01.png",
	]
	const HIRE_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_staff_artist_f_02.png",
		"res://assets/generated/characters/avatar_staff_coder_m_02.png",
		"res://assets/generated/characters/avatar_staff_designer_f_02.png",
		"res://assets/generated/characters/avatar_staff_junior_m_02.png",
		"res://assets/generated/characters/avatar_staff_sound_m_02.png",
		"res://assets/generated/characters/avatar_staff_writer_f_01.png",
	]
	const SVG_FALLBACK: Array[String] = [
		"res://assets/characters/alisa.svg",
		"res://assets/characters/anya.svg",
		"res://assets/characters/dima.svg",
		"res://assets/characters/igor.svg",
	]
	# 1) Override для стартовой команды.
	if STARTER_OVERRIDES.has(employee_id):
		var override_path: String = String(STARTER_OVERRIDES[employee_id])
		if ResourceLoader.exists(override_path):
			return override_path
	# Детерминированный hash по emp.id.
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	# 2) Кандидаты найма (id начинается с "hire_") → пул _staff_ портретов.
	if employee_id.begins_with("hire_"):
		for i in HIRE_POOL.size():
			var p: String = HIRE_POOL[(h + i) % HIRE_POOL.size()]
			if ResourceLoader.exists(p):
				return p
	# 3) Остальные → TEAM_POOL по hash.
	else:
		for i in TEAM_POOL.size():
			var p: String = TEAM_POOL[(h + i) % TEAM_POOL.size()]
			if ResourceLoader.exists(p):
				return p
	# 4) SVG-fallback если PNG не импортированы.
	return SVG_FALLBACK[h % SVG_FALLBACK.size()]


# Pass 26 / Agent-1 — mood prose mirrors the studio-room glyph tooltip.
# If the bands here change, mirror them in `_MoodGlyph.kind_from_morale` so the
# room glyph and the modal prose never disagree about what the player sees.
func _mood_prose_for(morale: float) -> String:
	if morale >= 80.0:
		return "Сейчас он вдохновлён — идеи сами идут."
	if morale >= 60.0:
		return "Спокойно работает — день идёт ровно."
	if morale >= 30.0:
		return "Выгорает понемногу. Не помешает передышка."
	return "Совсем потерял огонь. Кажется, ему сейчас тяжело."


func _mood_color_for(morale: float) -> Color:
	if morale >= 80.0: return Colors.MUSTARD
	if morale >= 60.0: return Colors.LIME
	if morale >= 30.0: return Colors.BLUE
	return Colors.MAGENTA


# Проход 20.2 / S5 — Задача 13: кнопка «Уволить» → эмитит fire_pressed и закрывает модал.
func _on_fire_pressed() -> void:
	fire_pressed.emit(_employee_id)
	_dismiss()


func _on_train_button(stage: String) -> void:
	train_pressed.emit(_employee_id, stage)
	# Перерисуем — навыки обновились.
	var emp: Employee = GameState.find_employee(_employee_id)
	if emp != null:
		populate(emp)


func appear() -> void:
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	_card.pivot_offset = _card.size / 2.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_card, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.parallel().tween_property(_card, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	_scrim.modulate.a = 0.0
	var tw2 := create_tween().set_trans(Tween.TRANS_LINEAR)
	tw2.tween_property(_scrim, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.7)


# _dismiss наследуется из ModalBase (тот же fade + free). Override не нужен.
