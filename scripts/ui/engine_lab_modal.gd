class_name EngineLabModal
extends Control

# Engine Lab — soft-tech research modal (Pass 22.1 shaping / Flow A).
# Opened from the HUD "Технологии" / "Лаборатория движка" button.
# Lists every research node from era_dawn up to the current era; the player
# can spend money on any node they can afford. Each unlock grants a permanent
# additive bonus on a facet (design/code/art/sound) or a genre.
#
# Layout: full-screen scrim + centered paper card. Card body is a ScrollContainer
# with one PanelContainer per node (era headers between groups). Each card
# shows: name, lore, effect summary in human terms, cost, "Изучить" button.
#
# Era-aware chrome:
#   • era_dawn / era_8bit → title "Исследования технологий"
#   • era_cd and onwards  → title "Лаборатория движка"

signal dismissed()

# Era id → friendly label for grouping headers and the "future era" tooltip.
const ERA_LABELS: Dictionary = {
	"era_dawn":   "Заря индустрии",
	"era_8bit":   "8-битная эпоха",
	"era_16bit":  "16-битная эпоха",
	"era_cd":     "CD-эпоха",
	"era_online": "Онлайн-эпоха",
	"era_modern": "Современная эпоха",
	"era_future": "Будущее",
}

# Facet id → human label used in the effect summary.
const FACET_LABELS: Dictionary = {
	"design": "грань Дизайн",
	"code":   "грань Код",
	"art":    "грань Арт",
	"sound":  "грань Звук",
}

# Cards rebuilt on money changes so cost lines and disabled state stay live.
var _scrim: ColorRect
var _card: PanelContainer
var _list_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_rebuild_list()
	# Live refresh: money changes (after an unlock) drive cost availability;
	# era jumps (dev tool / endgame) extend the visible catalogue.
	if not GameState.money_changed.is_connected(_on_money_changed):
		GameState.money_changed.connect(_on_money_changed)


func _exit_tree() -> void:
	if GameState.money_changed.is_connected(_on_money_changed):
		GameState.money_changed.disconnect(_on_money_changed)


# ESC closes — mirror of ModalBase behaviour (this modal predates the
# CenterContainer pattern but follows the same shortcuts).
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			_dismiss()
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	# Scrim — paper-warm dim, click anywhere outside the card to dismiss.
	_scrim = ColorRect.new()
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.color = Color(0.05, 0.04, 0.03, 0.78)
	add_child(_scrim)
	var scrim_btn := Button.new()
	scrim_btn.flat = true
	scrim_btn.focus_mode = Control.FOCUS_NONE
	scrim_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim_btn.pressed.connect(_dismiss)
	_scrim.add_child(scrim_btn)

	# Centered paper card. CenterContainer wrapper for safe sizing — same
	# pattern Pass 2 cleanup applied to every modal in the codebase.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(720, 560)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER
	sb.border_color = Colors.INK
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(Spacing.R_LG)
	sb.content_margin_left = Spacing.SPACE_5
	sb.content_margin_right = Spacing.SPACE_5
	sb.content_margin_top = Spacing.SPACE_4
	sb.content_margin_bottom = Spacing.SPACE_4
	_card.add_theme_stylebox_override("panel", sb)
	center.add_child(_card)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", Spacing.SPACE_3)
	_card.add_child(root)

	_build_header(root)

	# Scroll body with the list of research nodes.
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 420)
	root.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_vbox)


func _build_header(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	parent.add_child(row)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title_vbox)

	var h1 := Label.new()
	h1.text = _current_title()
	h1.theme_type_variation = "h1"
	title_vbox.add_child(h1)

	var sub := Label.new()
	sub.text = "Исследуйте техники — каждая даёт постоянный бонус выбранной грани или жанру."
	sub.theme_type_variation = "body"
	sub.add_theme_color_override("font_color", Colors.INK_SOFT)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(440, 0)
	title_vbox.add_child(sub)

	var close_btn := Button.new()
	close_btn.text = "✕ Закрыть"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_dismiss)
	row.add_child(close_btn)

	var sep := HSeparator.new()
	parent.add_child(sep)


# Modal title shifts wording with the era — "research" stays appropriate for
# the early decades, "engine" reads natural from the CD era onward.
func _current_title() -> String:
	var era_id: String = String(EraManager.current_era().get("id", ""))
	if era_id == "era_dawn" or era_id == "era_8bit" or era_id == "era_16bit":
		return "Исследования технологий"
	return "Лаборатория движка"


func _rebuild_list() -> void:
	# Clear and repopulate. Cards are stateless w.r.t. each other; cheaper to
	# rebuild than to track which fields each card owns.
	for child in _list_vbox.get_children():
		child.queue_free()

	var era_id: String = String(EraManager.current_era().get("id", ""))
	var visible_techs: Array = EngineTechManager.techs_up_to_era(era_id)
	if visible_techs.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Первые технологии появятся в 8-битной эпохе."
		empty_lbl.theme_type_variation = "body"
		empty_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		_list_vbox.add_child(empty_lbl)
		return

	# Group by era — section header before each era's nodes.
	var current_section_era: String = ""
	for tech in visible_techs:
		var era_for_node: String = String((tech as Dictionary).get("era_id", ""))
		if era_for_node != current_section_era:
			current_section_era = era_for_node
			_build_era_header(era_for_node)
		_build_tech_card(tech as Dictionary)


func _build_era_header(era_id: String) -> void:
	var lbl := Label.new()
	lbl.text = ERA_LABELS.get(era_id, era_id)
	lbl.theme_type_variation = "caption"
	lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	_list_vbox.add_child(lbl)


func _build_tech_card(tech: Dictionary) -> void:
	var tech_id: String = String(tech.get("id", ""))
	var status: String = EngineTechManager.unlock_status(tech_id)
	var unlocked: bool = status == EngineTechManager.UNLOCK_ALREADY

	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2 if not unlocked else Colors.LIME_TINT
	sb.border_color = Colors.INK if not unlocked else Colors.LIME_2
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(Spacing.R_MD)
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	card.add_theme_stylebox_override("panel", sb)
	_list_vbox.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(row)

	# Left column — name + lore + effect summary.
	var text_vbox := VBoxContainer.new()
	text_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	row.add_child(text_vbox)

	var name_lbl := Label.new()
	name_lbl.text = String(tech.get("name", tech_id))
	name_lbl.theme_type_variation = "h3"
	text_vbox.add_child(name_lbl)

	var lore: String = String(tech.get("lore", ""))
	if not lore.is_empty():
		var lore_lbl := Label.new()
		lore_lbl.text = lore
		lore_lbl.theme_type_variation = "body"
		lore_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		lore_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lore_lbl.custom_minimum_size = Vector2(420, 0)
		text_vbox.add_child(lore_lbl)

	var effect_text: String = _format_effects(tech)
	if not effect_text.is_empty():
		var eff_lbl := Label.new()
		eff_lbl.text = effect_text
		eff_lbl.theme_type_variation = "body"
		eff_lbl.add_theme_color_override("font_color", Colors.INK)
		eff_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eff_lbl.custom_minimum_size = Vector2(420, 0)
		text_vbox.add_child(eff_lbl)

	# Right column — cost + action button.
	var action_vbox := VBoxContainer.new()
	action_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	action_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	action_vbox.custom_minimum_size = Vector2(160, 0)
	row.add_child(action_vbox)

	var cost_lbl := Label.new()
	cost_lbl.text = "$%s" % _format_money(float(tech.get("cost", 0.0)))
	cost_lbl.theme_type_variation = "h3"
	cost_lbl.add_theme_color_override("font_color", Colors.MAGENTA_2)
	cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_vbox.add_child(cost_lbl)

	var action_btn := Button.new()
	action_btn.focus_mode = Control.FOCUS_NONE
	action_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	action_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match status:
		EngineTechManager.UNLOCK_OK:
			action_btn.text = "Изучить"
			action_btn.disabled = false
			action_btn.pressed.connect(_on_unlock_pressed.bind(tech_id))
		EngineTechManager.UNLOCK_ALREADY:
			action_btn.text = "✓ Изучено"
			action_btn.disabled = true
			action_btn.tooltip_text = "Технология уже в арсенале студии."
		EngineTechManager.UNLOCK_NO_MONEY:
			action_btn.text = "Изучить"
			action_btn.disabled = true
			action_btn.tooltip_text = "Недостаточно средств."
		EngineTechManager.UNLOCK_FUTURE_ERA:
			action_btn.text = "Изучить"
			action_btn.disabled = true
			var era_for_node: String = String(tech.get("era_id", ""))
			action_btn.tooltip_text = "Доступно с эпохи: %s" % String(ERA_LABELS.get(era_for_node, era_for_node))
		_:
			action_btn.text = "—"
			action_btn.disabled = true
	action_vbox.add_child(action_btn)


# Builds a one- or two-line summary in plain Russian. Examples:
#   "+10% качества для жанра Гонки"
#   "+8% качества грани Код"
#   "+10% качества для жанров Боевик, Шутер"
func _format_effects(tech: Dictionary) -> String:
	var lines: PackedStringArray = []
	var facet_bonuses: Dictionary = tech.get("facet_bonuses", {}) as Dictionary
	if not facet_bonuses.is_empty():
		var parts: PackedStringArray = []
		for facet in facet_bonuses.keys():
			var pct: int = int(round(float(facet_bonuses[facet]) * 100.0))
			if pct == 0:
				continue
			parts.append("+%d%% %s" % [pct, FACET_LABELS.get(facet, facet)])
		if not parts.is_empty():
			lines.append("Качество: " + ", ".join(parts))

	var genre_bonuses: Dictionary = tech.get("genre_bonuses", {}) as Dictionary
	if not genre_bonuses.is_empty():
		var parts2: PackedStringArray = []
		for genre_id in genre_bonuses.keys():
			var pct: int = int(round(float(genre_bonuses[genre_id]) * 100.0))
			if pct == 0:
				continue
			parts2.append("+%d%% жанру %s" % [pct, _genre_label(String(genre_id))])
		if not parts2.is_empty():
			lines.append("Качество: " + ", ".join(parts2))
	return "\n".join(lines)


# Looks up the human genre name from data/genres.json; falls back to the id.
func _genre_label(genre_id: String) -> String:
	var g: Dictionary = ContentLoader.get_genre(genre_id)
	if g.is_empty():
		return genre_id
	return String(g.get("name", genre_id))


# Compact money formatter — same convention as the rest of the UI ($12k, $1.2M).
func _format_money(amount: float) -> String:
	var a: float = absf(amount)
	if a >= 1_000_000.0:
		return "%.1fM" % (amount / 1_000_000.0)
	if a >= 1_000.0:
		return "%.0fk" % (amount / 1_000.0)
	return "%.0f" % amount


func _on_unlock_pressed(tech_id: String) -> void:
	if EngineTechManager.unlock(tech_id):
		_rebuild_list()


# Money chip changed somewhere else in the game (e.g. weekly tick after the
# player unlocked something) — refresh the cards so cost availability is
# always current.
func _on_money_changed(_value: float) -> void:
	_rebuild_list()


func _dismiss() -> void:
	dismissed.emit()
	queue_free()
