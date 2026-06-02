class_name EmployeeModal
extends ModalBase

# Employee modal: avatar, name, skills, mood, relationships, recent ticks
# and the train/fire buttons. Layout variation of the EventModal grid
# (scrim + paper card + pop-in).
#
# Player-facing numbers (raw skill values, mood/100) are intentionally absent —
# only bars and a single mood line. Inherits ModalBase for ESC handling,
# scrim-click dismissal and the full-rect + deferred-size lifecycle.

signal train_pressed(employee_id: String, stage: String)
signal fire_pressed(employee_id: String)

const MODAL_MAX_WIDTH: int = 560

var _scrim: ColorRect
var _card: PanelContainer
var _employee_id: String = ""


func _ready() -> void:
	super._ready()  # mouse_filter + theme inherit
	_attach_full_rect()  # FULL_RECT + deferred size to keep CenterContainer measurable on first frame
	_build_layout()


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.4)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Scrim-click dismissal via ModalBase helper.
	_install_scrim_click(_scrim)
	# CenterContainer wrapper instead of PRESET_CENTER + position offset
	# (avoids the centring bug on auto-grow Controls).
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
	# Clear the card content when populate() is called again.
	for child in _card.get_children():
		child.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_3)
	_card.add_child(box)
	# Header: avatar + name.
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
	# Skills — four progress bars (one per stage). No raw numbers shown to
	# the player; the bar is the read.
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
	# Mood is rendered as a single prose line, never a 0..100 bar. The bar
	# variant leaked the raw value visually; the prose mirrors the studio
	# room's mood-glyph tooltip and stays in sync via _mood_prose_for /
	# _mood_color_for below.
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
	# Relationships.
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
	# Training buttons. Disabled buttons carry tooltips that explain why; the
	# "Close" button has its own tooltip noting ESC also works.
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
	# Fire button: emits fire_pressed and sits on its own row below the
	# train buttons.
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
	# Current era resolved once — the modal is built per-open, no per-frame work.
	var current_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	# DS15: try the per-era canon portrait first. When present, the canon art
	# already encodes the era's visual treatment, so the P35 ERA_TREAT shader
	# is skipped on this branch.
	var canon_id: String = emp.canon_id if "canon_id" in emp else ""
	var canon_tex: Texture2D = null
	if canon_id != "":
		canon_tex = EraPortrait.texture_for(canon_id, current_era_id)
	if canon_tex != null:
		var tex := TextureRect.new()
		tex.texture = canon_tex
		if EraPortrait.is_pixel_era(current_era_id):
			tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.size = Vector2(size_px, size_px)
		tex.custom_minimum_size = Vector2(size_px, size_px)
		wrap.add_child(tex)
	else:
		# Legacy Antigravity PNG portrait + P35 ERA_TREAT shader fallback.
		var png_path: String = _avatar_png_for(emp.id)
		if ResourceLoader.exists(png_path):
			var tex := TextureRect.new()
			tex.texture = load(png_path)
			tex.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			# Do NOT set_anchors_preset(FULL_RECT) on a TextureRect with an
			# explicit size — the preset overrides the size in Godot 4.
			tex.size = Vector2(size_px, size_px)
			tex.custom_minimum_size = Vector2(size_px, size_px)
			wrap.add_child(tex)
			# P35 — same era shader as the studio room, applied to the modal portrait.
			EraAvatarTreat.apply_to(tex, current_era_id)
	# P35 — aging overlay sits on top of whatever portrait branch fired.
	EraAvatarTreat.attach_age_overlay(wrap, emp, current_era_id, size_px)
	return wrap


# Maps emp.id -> avatar PNG. Kept in sync with studio_room.gd::_avatar_svg_for —
# change both files together.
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
	# 1) Override the starter team.
	if STARTER_OVERRIDES.has(employee_id):
		var override_path: String = String(STARTER_OVERRIDES[employee_id])
		if ResourceLoader.exists(override_path):
			return override_path
	# Deterministic hash from emp.id.
	var h: int = 0
	for c in employee_id:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	# 2) Hired candidates (id starts with "hire_") use the staff portrait pool.
	if employee_id.begins_with("hire_"):
		for i in HIRE_POOL.size():
			var p: String = HIRE_POOL[(h + i) % HIRE_POOL.size()]
			if ResourceLoader.exists(p):
				return p
	# 3) Everyone else gets a TEAM_POOL slot.
	else:
		for i in TEAM_POOL.size():
			var p: String = TEAM_POOL[(h + i) % TEAM_POOL.size()]
			if ResourceLoader.exists(p):
				return p
	# 4) SVG fallback when the PNGs are not imported.
	return SVG_FALLBACK[h % SVG_FALLBACK.size()]


# Mood prose mirrors the studio-room glyph tooltip. Mirror any band changes in
# `_MoodGlyph.kind_from_morale` so the room glyph and modal prose stay in sync.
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


# Fire button: emit fire_pressed and dismiss the modal.
func _on_fire_pressed() -> void:
	fire_pressed.emit(_employee_id)
	_dismiss()


func _on_train_button(stage: String) -> void:
	train_pressed.emit(_employee_id, stage)
	# Repopulate — skills updated.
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


# _dismiss is inherited from ModalBase (fade + free) — no override needed.
