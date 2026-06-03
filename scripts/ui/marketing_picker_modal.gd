class_name MarketingPickerModal
extends ModalBase

# Marketing campaign picker — opens AFTER EditionsModal, BEFORE
# ReleaseManager.release() so the chosen level can feed into the press scoring
# pipeline (hype boost + cost) at the very top of release().
#
# Four levels:
#   none         — baseline, free, zero hype (default; sweep / headless path)
#   small        — 0.3× dev cost,  +15% hype (taper)
#   medium       — 0.8× dev cost,  +30% hype (taper)
#   blockbuster — 2.0× dev cost,  +50% hype (taper)
#
# Vocabulary shifts with the era (dawn/8bit/16bit → "продвижение"; CD onward →
# "маркетинг-кампания"). The taper is shown next to the bonus so the player
# can see when a low-quality game is wasting money. Signal
# confirmed(level: String) → phase_0_ui._open_marketing_picker handler.
# ESC / scrim-click → confirmed("none") — never block the release.

signal confirmed(level: String)

const LEVELS_ORDER: Array[String] = ["none", "small", "medium", "blockbuster"]

# Per-card display data. Icons stay glyph-only to match the paper+ink theme.
const LEVEL_ICONS: Dictionary = {
	"none":        "·",
	"small":       "✎",
	"medium":      "❖",
	"blockbuster": "★",
}

# Era id at the time of the release. Drives label_for() (early eras use
# friendlier wording) and the "title" copy on the modal.
var _era_id: String = "era_dawn"

# Project being released — used to compute cost and predicted hype bonus.
var _project: Project = null

# Currently highlighted level. Defaults to "none" so the picker is a no-op
# unless the player actively picks something else.
var _selected_level: String = "none"

# Per-level card panels so we can repaint selection state.
var _cards: Dictionary = {}    # level (String) -> PanelContainer

var _scrim: ColorRect
var _confirm_btn: Button


func _ready() -> void:
	super._ready()
	_attach_full_rect()
	_build_layout()


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.50)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	_install_scrim_click(_scrim)

	var wrap := CenterContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	var card := PanelContainer.new()
	card.theme_type_variation = "CardLg"
	card.custom_minimum_size = Vector2(820, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	wrap.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(vbox)

	# Title — era-aware. Early eras don't know the word "marketing".
	var title_lbl := Label.new()
	title_lbl.theme_type_variation = "h2"
	title_lbl.text = _resolve_title_for_era(_era_id)
	vbox.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.theme_type_variation = "body"
	sub_lbl.text = _resolve_subtitle_for_era(_era_id)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(sub_lbl)

	vbox.add_child(HSeparator.new())

	# Cards row — 4 levels left-to-right.
	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.add_child(cards_row)
	for lvl in LEVELS_ORDER:
		var c := _build_level_card(lvl)
		cards_row.add_child(c)
		_cards[lvl] = c

	vbox.add_child(HSeparator.new())

	# Button row — only confirm; cancel is ESC / scrim (= "none").
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(btn_row)

	_confirm_btn = Button.new()
	_confirm_btn.theme_type_variation = "Primary"
	_confirm_btn.focus_mode = Control.FOCUS_NONE
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)

	_refresh_selection_visuals()
	_update_confirm_label()


# One card per level. Click on the card body picks that level.
func _build_level_card(level: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"
	panel.custom_minimum_size = Vector2(180, 0)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(inner)

	# Glyph icon.
	var icon_lbl := Label.new()
	icon_lbl.theme_type_variation = "h1"
	icon_lbl.text = String(LEVEL_ICONS.get(level, "·"))
	icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(icon_lbl)

	# Level name — era-aware via MarketingManager.label_for.
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = _level_label(level)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(name_lbl)

	# Cost line.
	var cost_lbl := Label.new()
	cost_lbl.theme_type_variation = "mono"
	cost_lbl.text = _format_cost(level)
	cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(cost_lbl)

	# Hype bonus + quality taper hint.
	var bonus_lbl := Label.new()
	bonus_lbl.theme_type_variation = "small"
	bonus_lbl.text = _format_bonus(level)
	bonus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bonus_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	inner.add_child(bonus_lbl)

	inner.add_child(HSeparator.new())

	# Description line — era-aware copy hinting at what the campaign feels like.
	var desc_lbl := Label.new()
	desc_lbl.theme_type_variation = "small"
	desc_lbl.text = _level_description(level)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	inner.add_child(desc_lbl)

	# Click-anywhere selector — sits last so it doesn't block the inner labels'
	# layout. Invisible button on top of the card.
	var click := Button.new()
	click.flat = true
	click.focus_mode = Control.FOCUS_NONE
	click.set_anchors_preset(Control.PRESET_FULL_RECT)
	click.mouse_filter = Control.MOUSE_FILTER_STOP
	click.pressed.connect(_on_card_pressed.bind(level))
	panel.add_child(click)

	# Dim card when the player can't afford this level.
	if not _can_afford(level):
		panel.modulate = Color(1, 1, 1, 0.45)

	return panel


# Era-aware title — early eras use "продвижение", later eras "маркетинг".
func _resolve_title_for_era(era_id: String) -> String:
	if era_id == "era_dawn" or era_id == "era_8bit" or era_id == "era_16bit":
		return "Как продвигаем игру?"
	return "Маркетинговая кампания"


func _resolve_subtitle_for_era(era_id: String) -> String:
	if era_id == "era_dawn" or era_id == "era_8bit":
		return "Хороший выбор может подогреть интерес перед релизом. Деньги списываются сразу."
	if era_id == "era_16bit":
		return "Реклама усиливает хайп — но только если игра действительно хороша. Деньги списываются сразу."
	return "Кампания усиливает хайп пропорционально качеству игры. Деньги списываются при релизе."


# Read level label through the autoload — keeps era-awareness in one place.
func _level_label(level: String) -> String:
	var mm: Node = _get_marketing_manager()
	if mm == null:
		return level
	return String(mm.call("label_for", level, _era_id))


# Cost line: "Бесплатно" for none, "$X" for others. Uses dev_cost_estimate so
# the number matches what ReleaseManager will charge.
func _format_cost(level: String) -> String:
	if level == "none":
		return "Бесплатно"
	var mm: Node = _get_marketing_manager()
	if mm == null:
		return "—"
	var dev_cost: float = _dev_cost()
	var c: float = float(mm.call("cost_for", level, dev_cost))
	return "—%s$" % _format_money(c)


# Hype bonus preview: shows the effective bonus given the current predicted
# quality. Below the taper pivot we annotate "(низкое качество)" so the player
# sees why blockbuster isn't returning the full 50%.
func _format_bonus(level: String) -> String:
	if level == "none":
		return "—"
	var mm: Node = _get_marketing_manager()
	if mm == null:
		return "—"
	var q_norm: float = _predicted_quality_norm()
	var bonus: float = float(mm.call("hype_bonus_for", level, q_norm))
	var base_bonus: float = _level_base_bonus(level)
	if base_bonus <= 0.0:
		return "—"
	var pct: int = int(roundf(bonus * 100.0))
	var line: String = "+%d%% к хайпу" % pct
	# Taper hint when the bonus is below the promised ceiling.
	if bonus + 0.0001 < base_bonus:
		line += "  (низкое качество)"
	return line


# Description copy. Era-tilted: 16-bit and earlier dodge the word "marketing".
func _level_description(level: String) -> String:
	match level:
		"none":
			return "Игра выйдет как есть. Никаких трат."
		"small":
			if _is_early_era():
				return "Объявление в журнале, пара плакатов."
			return "Скромный таргет: соцсети, гик-форумы, точечные обзоры."
		"medium":
			if _is_early_era():
				return "Кампания в нескольких изданиях, рекламный буклет."
			return "Заметное присутствие: пресс-турне, баннеры, тизеры."
		"blockbuster":
			if _is_early_era():
				return "Громкая реклама — телеролик, витрины, постеры везде."
			return "Полномасштабный запуск: ТВ, билборды, инфлюенсеры."
		_:
			return ""


# Highlight the chosen card. The remaining cards stay at base modulate.
func _refresh_selection_visuals() -> void:
	for lvl in LEVELS_ORDER:
		var panel: PanelContainer = _cards.get(lvl)
		if panel == null:
			continue
		var is_selected: bool = (lvl == _selected_level)
		var affordable: bool = _can_afford(lvl)
		if not affordable:
			panel.modulate = Color(1, 1, 1, 0.45)
			continue
		# Selected card gets a soft mustard tint; others stay neutral.
		if is_selected:
			panel.modulate = Color(1.0, 0.97, 0.85, 1.0)
		else:
			panel.modulate = Color(1, 1, 1, 1)


func _update_confirm_label() -> void:
	if _confirm_btn == null:
		return
	if _selected_level == "none":
		_confirm_btn.text = "Выпустить без рекламы"
	else:
		_confirm_btn.text = "Запустить релиз"


func _on_card_pressed(level: String) -> void:
	if not _can_afford(level):
		return
	_selected_level = level
	_refresh_selection_visuals()
	_update_confirm_label()


func _on_confirm_pressed() -> void:
	confirmed.emit(_selected_level)
	_dismiss()


# ESC / scrim — fall back to "none"; never block the release.
func _handle_escape() -> void:
	confirmed.emit("none")
	_dismiss()


# Pop-in animation (mirrors EditionsModal).
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)


# Populate before showing — wires up project + era. Caller emits confirmed,
# we just need enough state to build labels.
func populate(project: Project, era_id: String) -> void:
	_project = project
	_era_id = era_id
	# Inherit whatever the project already has so a reopened picker doesn't
	# silently reset the player's pick.
	if project != null and String(project.marketing_level) != "":
		_selected_level = String(project.marketing_level)
	else:
		_selected_level = "none"


# --- helpers ---

func _is_early_era() -> bool:
	return _era_id == "era_dawn" or _era_id == "era_8bit" or _era_id == "era_16bit"


func _can_afford(level: String) -> bool:
	var mm: Node = _get_marketing_manager()
	if mm == null:
		return level == "none"
	return bool(mm.call("can_afford", level, _dev_cost()))


func _dev_cost() -> float:
	if _project == null:
		return 0.0
	return float(_project.dev_cost_estimate)


# Pulled out so the description / format helpers can see what the player would
# get at full quality, independent of the current taper.
func _level_base_bonus(level: String) -> float:
	var mm: Node = _get_marketing_manager()
	if mm == null:
		return 0.0
	var spec: Dictionary = mm.get("LEVEL_SPEC") if mm.get("LEVEL_SPEC") != null else {}
	var entry: Dictionary = spec.get(level, {}) as Dictionary
	return float(entry.get("hype_bonus", 0.0))


# Predicted quality norm — HypeManager already projects the final rating; we
# reuse it so the picker preview matches what ReleaseManager will compute.
func _predicted_quality_norm() -> float:
	if _project == null:
		return 0.0
	var predicted: int = HypeManager.predicted_rating(_project)
	return clampf(float(predicted) / 100.0, 0.0, 1.0)


func _get_marketing_manager() -> Node:
	# Autoload — fetch via scene tree root. Engine.get_singleton only sees
	# native singletons, not autoloads.
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("MarketingManager")


# Compact money formatter — same shape as the rest of the release UI strings.
# "$12,345" style would clash with the paper+ink ledger feel; we use a thin
# space + thousands grouping to match other modals.
func _format_money(amount: float) -> String:
	var n: int = int(roundf(amount))
	var s: String = str(n)
	# Insert thousand separators (narrow no-break space) from the right.
	var out: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count == 3 and i > 0:
			out = " " + out
			count = 0
	return out
