class_name HardwareLab
extends Control

# Hardware Lab — Tier 5 endgame console builder.
# Opened from the "Железо" HUD button when tier5_unlocked.
# Fullscreen overlay over the main UI.
#
# Layout (3 columns):
#   LEFT:   8 OptionButtons keyed by component category (era-filtered).
#   CENTER: LivePreview (Sprite2D-style procedural draw) + stats + performance bar.
#   RIGHT:  price/cost/margin + competitor market share + analyst verdict + launch button.

signal dismissed()

const _LAB_SCRIPT: String = "res://scripts/ui/hardware_lab.gd"

# Categories in display order.
const CATEGORIES: Array[String] = [
	"cpu", "ram", "gpu", "sound",
	"storage", "cartridge_format", "cooling", "video_output"
]
const CATEGORY_LABELS: Dictionary = {
	"cpu": "Процессор",
	"ram": "Память",
	"gpu": "Графика",
	"sound": "Звук",
	"storage": "Хранилище",
	"cartridge_format": "Носитель",
	"cooling": "Охлаждение",
	"video_output": "Видеовыход",
}
const CATEGORY_ICONS: Dictionary = {
	"cpu": "⚙",
	"ram": "▤",
	"gpu": "▦",
	"sound": "♪",
	"storage": "💾",
	"cartridge_format": "🎴",
	"cooling": "❄",
	"video_output": "📺",
}

# Price slider.
const PRICE_MIN: float = 99.99
const PRICE_MAX: float = 499.99
const PRICE_DEFAULT: float = 199.99

# Own console identity (name + form factor + design).
# Default name keeps the legacy "TIGER PRO" feel for a first launch.
const DEFAULT_CONSOLE_NAME: String = "TIGER PRO"
const DEFAULT_FORM_FACTOR: String = "home"
const DEFAULT_DESIGN_ID: String = "classic_box"

# Form factors offered in the UI. Mobile is intentionally hidden until a later
# phase gate — PlatformsManager keeps the profile for the data model but the
# UI never offers it. Order matters: first entry becomes the leftmost button.
const VISIBLE_FORM_FACTORS: Array[String] = ["home", "handheld", "arcade"]

# Design library — placeholder silhouettes drawn procedurally. Each entry:
#   id        — stable string saved into GameState.own_console_design_id.
#   name      — short human label shown under the thumbnail / in the legend.
#   universal — true means the design works for any form factor; false means
#               it is gated to a specific form factor (handheld/arcade).
#   form      — if not universal, the form_factor id this design is bound to.
# Five designs: 3 universal + 1 handheld-specific + 1 arcade-specific. Picking
# a design that is not compatible with the current form factor is blocked in
# the UI (thumbnail disabled, tooltip explains).
const DESIGN_LIBRARY: Array = [
	{"id": "classic_box",   "name": "Классический бокс", "universal": true,  "form": ""},
	{"id": "slim",          "name": "Слим",              "universal": true,  "form": ""},
	{"id": "futuristic",    "name": "Футуристичный",     "universal": true,  "form": ""},
	{"id": "handheld_clam", "name": "Раскладушка",       "universal": false, "form": "handheld"},
	{"id": "arcade_cab",    "name": "Аркадный шкаф",     "universal": false, "form": "arcade"},
]

# DS canon: explicit console_id → PNG slug for the historical reference art.
# Consoles without a slug fall through to the procedural silhouette draw —
# future eras (ГолоСфера/НейроДек) and the leftover generic data ids
# (pc_8bit, handheld_b, advanced_pc) intentionally have no canon PNG.
const CONSOLE_ID_TO_SLUG: Dictionary = {
	"home_pc":              "lesopilka_2600",
	"arcade_box":           "mayak_tv_sport",
	"handheld_a":           "atar_5200",
	"home_console_a":       "rsn",
	"home_console_b":       "genesis_sega",
	"igrostation":          "igrostantsiya",
	"nintyatko_64":         "nintyatko_64",
	"mechtalyot":           "mechtalyot",
	"igrostation_2":        "igrostantsiya_2",
	"iksyaschik":           "ikyaschik",
	"chudo_dryn":           "chudo_dryn",
	"dva_ekrana":           "dva_ekrana",
	"karman_platform":      "karman_platforma",
	"slitok":               "slitok",
	"igrostation_5":        "igrostantsiya_5_ikyaschik_x",
	"iksyaschik_serii_iks": "igrostantsiya_5_ikyaschik_x",
	"oblakopotok":          "oblakopotok",
	"master_system":        "hoz_sistema",
	"super_rsn":            "super_rsn",
	"ezheruchka":           "ezheruchka",
}

# Friendly era labels for tooltip "Доступно с эпохи X" — keeps the UI from
# leaking raw era ids like "era_8bit" to the player.
const ERA_LABELS: Dictionary = {
	"era_dawn":   "Зари индустрии",
	"era_8bit":   "8-битной эпохи",
	"era_16bit":  "16-битной эпохи",
	"era_online": "Онлайн-эпохи",
	"era_hd":    "HD-эпохи",
}

# State.
var _components_data: Dictionary = {}   # category → Array[Dict]
var _analysts_templates: Array = []
var _option_buttons: Dictionary = {}    # category → OptionButton
var _current_price: float = PRICE_DEFAULT
var _preview_draw: Control              # draws the LivePreview
var _stats_labels: Dictionary = {}      # category → Label (right-side mini table)
var _perf_label: Label
var _cost_label: Label
var _margin_label: Label
var _revenue_forecast_label: Label
var _verdict_label: Label
var _market_bars: Dictionary = {}       # name → {bar: ColorRect, pct_label: Label}
var _launch_btn: Button
var _price_label_display: Label         # current price beneath the slider
var _scrim: ColorRect
# Last analyst template index (used to rotate verdict templates).
var _last_analyst_idx: int = -1

# Own console identity state.
# Loaded from GameState via defensive .get() so we never touch fields that
# might not exist yet. Saved back via .set() on launch.
var _console_name: String = DEFAULT_CONSOLE_NAME
var _form_factor_id: String = DEFAULT_FORM_FACTOR
var _design_id: String = DEFAULT_DESIGN_ID
# UI references for identity widgets (so live preview can read them back).
var _name_edit: LineEdit
var _form_buttons: Dictionary = {}      # form_id → {button: Button, ff: Dict}
var _design_buttons: Dictionary = {}    # design_id → {button: Button, entry: Dict}
var _preview_name_label: Label          # the big "TIGER PRO" label above preview


func _ready() -> void:
	_load_data()
	_load_identity_from_state()
	_build_ui()
	_apply_defaults()
	_refresh_all()
	_build_preview()
	# Re-render the canon silhouette when the era flips — the canon mapping is
	# keyed by era × form_factor, so a new era means a different historical
	# reference console fits the preview.
	if EraThemeManager != null and EraThemeManager.has_signal("theme_changed"):
		if not EraThemeManager.theme_changed.is_connected(_on_era_theme_changed):
			EraThemeManager.theme_changed.connect(_on_era_theme_changed)


func _on_era_theme_changed(_era_id: String) -> void:
	if _preview_draw != null and is_instance_valid(_preview_draw):
		_preview_draw.queue_redraw()


# Pull saved identity (name + form factor + design) from GameState.
# Defensive: if a field does not exist (older save or first run), fall back
# to the constant default. Uses .get() with a default so we never read a
# non-existent property.
func _load_identity_from_state() -> void:
	var saved_name: Variant = GameState.get("own_console_name")
	if typeof(saved_name) == TYPE_STRING and String(saved_name) != "":
		_console_name = String(saved_name)
	var saved_form: Variant = GameState.get("own_console_form_factor")
	if typeof(saved_form) == TYPE_STRING and String(saved_form) != "":
		_form_factor_id = String(saved_form)
	var saved_design: Variant = GameState.get("own_console_design_id")
	if typeof(saved_design) == TYPE_STRING and String(saved_design) != "":
		_design_id = String(saved_design)
	# If the saved combination is now invalid (era moved, design not compatible
	# with the current form factor), repair it silently to a valid default.
	if not _is_form_factor_available(_form_factor_id):
		_form_factor_id = DEFAULT_FORM_FACTOR
	if not _is_design_compatible(_design_id, _form_factor_id):
		_design_id = DEFAULT_DESIGN_ID


func _load_data() -> void:
	# hardware_components.json
	var path_comp: String = "res://data/hardware_components.json"
	if FileAccess.file_exists(path_comp):
		var f := FileAccess.open(path_comp, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				_components_data = parsed.get("components", {}) as Dictionary
	# hardware_analysts.json
	var path_ana: String = "res://data/hardware_analysts.json"
	if FileAccess.file_exists(path_ana):
		var f := FileAccess.open(path_ana, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				var arr: Variant = parsed.get("templates", [])
				if typeof(arr) == TYPE_ARRAY:
					_analysts_templates = arr


func _build_ui() -> void:
	# Scrim (полупрозрачный фон).
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim = ColorRect.new()
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.color = Color(0.05, 0.04, 0.03, 0.92)
	add_child(_scrim)

	# Root panel.
	var root := PanelContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb_root := StyleBoxFlat.new()
	sb_root.bg_color = Colors.PAPER
	sb_root.border_color = Colors.INK
	sb_root.set_border_width_all(2)
	sb_root.set_corner_radius_all(0)
	sb_root.content_margin_left = Spacing.SPACE_4
	sb_root.content_margin_right = Spacing.SPACE_4
	sb_root.content_margin_top = Spacing.SPACE_3
	sb_root.content_margin_bottom = Spacing.SPACE_3
	root.add_theme_stylebox_override("panel", sb_root)
	add_child(root)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	root.add_child(root_vbox)

	# Header.
	_build_header(root_vbox)

	# 3-column layout.
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", Spacing.SPACE_4)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(columns)

	_build_left_column(columns)
	_build_center_column(columns)
	_build_right_column(columns)


func _build_header(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title_vbox)

	var h1 := Label.new()
	h1.text = "Лаборатория железа"
	h1.theme_type_variation = "h1"
	title_vbox.add_child(h1)

	var sub := Label.new()
	sub.text = "Соберите TIGER PRO — собственную игровую консоль. Доступно на Tier 5."
	sub.theme_type_variation = "body"
	sub.add_theme_color_override("font_color", Colors.INK_SOFT)
	title_vbox.add_child(sub)

	# Tier badge.
	var tier_pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.INK
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(Spacing.R_MD)
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	tier_pill.add_theme_stylebox_override("panel", sb)
	tier_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tier_pill)
	var tier_lbl := Label.new()
	tier_lbl.text = "★ TIER 5"
	tier_lbl.theme_type_variation = "h3"
	tier_lbl.add_theme_color_override("font_color", Colors.MUSTARD)
	tier_pill.add_child(tier_lbl)

	# Close button.
	var close_btn := Button.new()
	close_btn.text = "✕ Закрыть"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_on_close)
	row.add_child(close_btn)


func _build_left_column(parent: HBoxContainer) -> void:
	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(320, 0)
	vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	parent.add_child(vbox)

	# Console identity (name + form factor + design library) sits on top of
	# the components stack: the player decides what the console looks like
	# before tuning the silicon inside.
	_build_identity_section(vbox)

	var comp_sec_label := Label.new()
	comp_sec_label.text = "КОМПОНЕНТЫ"
	comp_sec_label.theme_type_variation = "caption"
	comp_sec_label.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(comp_sec_label)

	for cat in CATEGORIES:
		_build_component_row(vbox, cat)

	# Console development budget.
	var budget_sep := HSeparator.new()
	vbox.add_child(budget_sep)

	var budget_row := HBoxContainer.new()
	vbox.add_child(budget_row)
	var budget_lbl := Label.new()
	budget_lbl.text = "Себестоимость:"
	budget_lbl.theme_type_variation = "body"
	budget_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	budget_row.add_child(budget_lbl)
	_cost_label = Label.new()
	_cost_label.text = "$0"
	_cost_label.theme_type_variation = "h3"
	_cost_label.add_theme_color_override("font_color", Colors.MAGENTA_2)
	budget_row.add_child(_cost_label)


# Identity section: name LineEdit + form-factor radio bar + design library
# carousel. Laid out as a single PanelContainer card so it reads as a block
# visually distinct from components.
func _build_identity_section(parent: VBoxContainer) -> void:
	var sec_label := Label.new()
	sec_label.text = "ОБЛИК КОНСОЛИ"
	sec_label.theme_type_variation = "caption"
	sec_label.add_theme_color_override("font_color", Colors.INK_FAINT)
	parent.add_child(sec_label)

	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(Spacing.R_SM)
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	card.add_theme_stylebox_override("panel", sb)
	parent.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(vbox)

	# Name LineEdit row.
	var name_row := VBoxContainer.new()
	name_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	vbox.add_child(name_row)
	var name_lbl := Label.new()
	name_lbl.text = "Имя консоли"
	name_lbl.theme_type_variation = "caption"
	name_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	name_row.add_child(name_lbl)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = DEFAULT_CONSOLE_NAME
	_name_edit.text = _console_name
	_name_edit.max_length = 24
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.add_theme_color_override("font_placeholder_color", Colors.INK_FAINT)
	# Stylize so it matches the paper+ink UI rather than the engine default.
	var le_normal := StyleBoxFlat.new()
	le_normal.bg_color = Colors.PAPER
	le_normal.border_color = Colors.INK_FAINT
	le_normal.set_border_width_all(1)
	le_normal.set_corner_radius_all(Spacing.R_SM)
	le_normal.content_margin_left = Spacing.SPACE_2
	le_normal.content_margin_right = Spacing.SPACE_2
	le_normal.content_margin_top = Spacing.SPACE_1
	le_normal.content_margin_bottom = Spacing.SPACE_1
	_name_edit.add_theme_stylebox_override("normal", le_normal)
	var le_focus := le_normal.duplicate() as StyleBoxFlat
	le_focus.border_color = Colors.MUSTARD
	le_focus.set_border_width_all(2)
	_name_edit.add_theme_stylebox_override("focus", le_focus)
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.focus_exited.connect(_on_name_focus_exited)
	name_row.add_child(_name_edit)

	# Form factor selector row — horizontal button bar acting as a radio group.
	var form_row := VBoxContainer.new()
	form_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	vbox.add_child(form_row)
	var form_lbl := Label.new()
	form_lbl.text = "Форм-фактор"
	form_lbl.theme_type_variation = "caption"
	form_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	form_row.add_child(form_lbl)
	var form_bar := HBoxContainer.new()
	form_bar.add_theme_constant_override("separation", Spacing.SPACE_1)
	form_row.add_child(form_bar)
	for form_id in VISIBLE_FORM_FACTORS:
		_build_form_factor_button(form_bar, form_id)

	# Design library row — horizontal grid of small swatches.
	var design_row := VBoxContainer.new()
	design_row.add_theme_constant_override("separation", Spacing.SPACE_1)
	vbox.add_child(design_row)
	var design_lbl := Label.new()
	design_lbl.text = "Дизайн"
	design_lbl.theme_type_variation = "caption"
	design_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	design_row.add_child(design_lbl)
	var design_bar := HBoxContainer.new()
	design_bar.add_theme_constant_override("separation", Spacing.SPACE_1)
	design_row.add_child(design_bar)
	for entry in DESIGN_LIBRARY:
		_build_design_button(design_bar, entry as Dictionary)


# Single form-factor toggle button. Era-gating is respected: locked variants
# are visually muted and show a tooltip explaining when they unlock.
func _build_form_factor_button(parent: HBoxContainer, form_id: String) -> void:
	var profile: Dictionary = PlatformsManager.form_factor_profile(form_id)
	if profile.is_empty():
		return
	var btn := Button.new()
	btn.text = String(profile.get("name", form_id))
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var available: bool = _is_form_factor_available(form_id)
	btn.disabled = not available
	if not available:
		btn.tooltip_text = _form_factor_unlock_tooltip(form_id)
	btn.button_pressed = (form_id == _form_factor_id) and available
	btn.toggled.connect(_on_form_factor_toggled.bind(form_id))
	parent.add_child(btn)
	_form_buttons[form_id] = {"button": btn, "ff": profile}


# Single design swatch — a tiny square button with the design name as label.
# Compatibility with the current form factor decides whether it is enabled.
func _build_design_button(parent: HBoxContainer, entry: Dictionary) -> void:
	var design_id: String = String(entry.get("id", ""))
	var btn := Button.new()
	btn.text = String(entry.get("name", design_id))
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(0, 32)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var compatible: bool = _is_design_compatible(design_id, _form_factor_id)
	btn.disabled = not compatible
	if not compatible:
		var form_label: String = String(entry.get("form", ""))
		btn.tooltip_text = "Только для форм-фактора: %s" % form_label
	btn.button_pressed = (design_id == _design_id) and compatible
	btn.toggled.connect(_on_design_toggled.bind(design_id))
	parent.add_child(btn)
	_design_buttons[design_id] = {"button": btn, "entry": entry}


func _build_component_row(parent: VBoxContainer, category: String) -> void:
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(Spacing.R_SM)
	sb.content_margin_left = Spacing.SPACE_2
	sb.content_margin_right = Spacing.SPACE_2
	sb.content_margin_top = Spacing.SPACE_1
	sb.content_margin_bottom = Spacing.SPACE_1
	card.add_theme_stylebox_override("panel", sb)
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	card.add_child(row)

	# Icon.
	var icon_lbl := Label.new()
	icon_lbl.text = CATEGORY_ICONS.get(category, "○")
	icon_lbl.custom_minimum_size = Vector2(24, 0)
	row.add_child(icon_lbl)

	# Category label.
	var cat_lbl := Label.new()
	cat_lbl.text = CATEGORY_LABELS.get(category, category)
	cat_lbl.theme_type_variation = "caption"
	cat_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	cat_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(cat_lbl)

	# OptionButton.
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.focus_mode = Control.FOCUS_NONE
	_fill_option_button(opt, category)
	opt.item_selected.connect(_on_component_selected.bind(category))
	row.add_child(opt)
	_option_buttons[category] = opt


func _fill_option_button(opt: OptionButton, category: String) -> void:
	opt.clear()
	var items: Array = _components_data.get(category, [])
	var cur_era_id: String = String(EraManager.current_era().get("id", "era_dawn"))
	var era_order: Array[String] = GameState.TIER5_ERA_ORDER
	var cur_idx: int = era_order.find(cur_era_id)
	var first: bool = true
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var era_req: String = String(item.get("era_required", "era_dawn"))
		var req_idx: int = era_order.find(era_req)
		if req_idx > cur_idx:
			continue  # недоступно в текущую эпоху
		var perf: int = int(item.get("performance", 0))
		var cost: int = int(item.get("cost", 0))
		var label_text: String = "%s  ↑%d  $%s" % [
			item.get("name", ""),
			perf,
			_format_money(float(cost))
		]
		opt.add_item(label_text)
		opt.set_item_metadata(opt.item_count - 1, item.get("id", ""))
		if first:
			first = false


func _apply_defaults() -> void:
	# Pick the last (strongest) option in each category as the default.
	for cat in CATEGORIES:
		var opt: OptionButton = _option_buttons.get(cat) as OptionButton
		if opt == null or opt.item_count == 0:
			continue
		opt.selected = opt.item_count - 1
	# Sync console_config.
	_sync_config_from_ui()


func _sync_config_from_ui() -> void:
	for cat in CATEGORIES:
		var opt: OptionButton = _option_buttons.get(cat) as OptionButton
		if opt == null or opt.item_count == 0:
			continue
		var sel: int = opt.selected
		if sel < 0:
			sel = 0
		var comp_id: Variant = opt.get_item_metadata(sel)
		if typeof(comp_id) == TYPE_STRING:
			GameState.console_config[cat] = String(comp_id)


func _on_component_selected(_idx: int, _category: String) -> void:
	_sync_config_from_ui()
	_refresh_all()
	_build_preview()


# Identity event handlers.

func _on_name_changed(new_text: String) -> void:
	_console_name = new_text
	_refresh_preview_name()


# Snap an empty name back to the default so the preview never shows a blank
# label. Triggered when the user tabs/clicks out of the LineEdit.
func _on_name_focus_exited() -> void:
	if _console_name.strip_edges() == "":
		_console_name = DEFAULT_CONSOLE_NAME
		if _name_edit != null:
			_name_edit.text = _console_name
	_refresh_preview_name()


# Radio-style behaviour: when a form-factor button is turned on, others go
# off; when the user clicks the active button (turning it off), we re-enable
# it so the group always has exactly one selected member.
func _on_form_factor_toggled(pressed: bool, form_id: String) -> void:
	if not pressed:
		# Re-select current on the next frame to keep one form factor active.
		var same_btn: Button = _form_buttons.get(form_id, {}).get("button") as Button
		if same_btn != null and form_id == _form_factor_id:
			same_btn.set_pressed_no_signal(true)
		return
	if form_id == _form_factor_id:
		return
	_form_factor_id = form_id
	# Untoggle all other form buttons.
	for fid in _form_buttons.keys():
		var entry: Dictionary = _form_buttons[fid] as Dictionary
		var b: Button = entry.get("button") as Button
		if b != null and String(fid) != form_id:
			b.set_pressed_no_signal(false)
	# If the previously chosen design is incompatible with the new form
	# factor, fall back to the universal default.
	if not _is_design_compatible(_design_id, _form_factor_id):
		_design_id = DEFAULT_DESIGN_ID
	_refresh_design_buttons_for_form()
	_build_preview()


# Same radio logic as form factor: exactly one design is always active.
func _on_design_toggled(pressed: bool, design_id: String) -> void:
	if not pressed:
		var same_btn: Button = _design_buttons.get(design_id, {}).get("button") as Button
		if same_btn != null and design_id == _design_id:
			same_btn.set_pressed_no_signal(true)
		return
	if design_id == _design_id:
		return
	_design_id = design_id
	for did in _design_buttons.keys():
		var entry: Dictionary = _design_buttons[did] as Dictionary
		var b: Button = entry.get("button") as Button
		if b != null and String(did) != design_id:
			b.set_pressed_no_signal(false)
	_build_preview()


# Re-evaluate which design buttons are enabled given the current form factor
# and update the selected swatch. Called after a form-factor switch.
func _refresh_design_buttons_for_form() -> void:
	for did in _design_buttons.keys():
		var entry: Dictionary = _design_buttons[did] as Dictionary
		var b: Button = entry.get("button") as Button
		var design_entry: Dictionary = entry.get("entry") as Dictionary
		if b == null:
			continue
		var compatible: bool = _is_design_compatible(String(did), _form_factor_id)
		b.disabled = not compatible
		if not compatible:
			var form_label: String = String(design_entry.get("form", ""))
			b.tooltip_text = "Только для форм-фактора: %s" % form_label
		else:
			b.tooltip_text = ""
		b.set_pressed_no_signal(compatible and String(did) == _design_id)


func _refresh_preview_name() -> void:
	if _preview_name_label != null:
		var display: String = _console_name.strip_edges()
		if display == "":
			display = DEFAULT_CONSOLE_NAME
		_preview_name_label.text = display


func _build_center_column(parent: HBoxContainer) -> void:
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	parent.add_child(vbox)

	var sec_label := Label.new()
	sec_label.text = "ПРЕВЬЮ КОНСОЛИ"
	sec_label.theme_type_variation = "caption"
	sec_label.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(sec_label)

	# LivePreview box.
	var preview_card := PanelContainer.new()
	var sb_p := StyleBoxFlat.new()
	sb_p.bg_color = Color("#2A2018")
	sb_p.border_color = Colors.INK
	sb_p.set_border_width_all(2)
	sb_p.set_corner_radius_all(Spacing.R_MD)
	sb_p.content_margin_left = Spacing.SPACE_4
	sb_p.content_margin_right = Spacing.SPACE_4
	sb_p.content_margin_top = Spacing.SPACE_4
	sb_p.content_margin_bottom = Spacing.SPACE_4
	preview_card.add_theme_stylebox_override("panel", sb_p)
	preview_card.custom_minimum_size = Vector2(0, 200)
	preview_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(preview_card)

	# Console name — reads from _console_name so the live preview
	# reflects whatever the player types into the LineEdit on the left.
	_preview_name_label = Label.new()
	_preview_name_label.text = _console_name
	_preview_name_label.theme_type_variation = "h2"
	_preview_name_label.add_theme_color_override("font_color", Colors.MUSTARD)
	_preview_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_card.add_child(_preview_name_label)

	# DrawControl для консоли.
	_preview_draw = _make_preview_draw_control()
	preview_card.add_child(_preview_draw)

	# Compact stats table.
	var stats_card := PanelContainer.new()
	var sb_s := StyleBoxFlat.new()
	sb_s.bg_color = Colors.PAPER_2
	sb_s.border_color = Colors.INK
	sb_s.set_border_width_all(1)
	sb_s.set_corner_radius_all(Spacing.R_SM)
	sb_s.content_margin_left = Spacing.SPACE_3
	sb_s.content_margin_right = Spacing.SPACE_3
	sb_s.content_margin_top = Spacing.SPACE_2
	sb_s.content_margin_bottom = Spacing.SPACE_2
	stats_card.add_theme_stylebox_override("panel", sb_s)
	vbox.add_child(stats_card)

	var stats_grid := GridContainer.new()
	stats_grid.columns = 2
	stats_grid.add_theme_constant_override("h_separation", Spacing.SPACE_4)
	stats_grid.add_theme_constant_override("v_separation", Spacing.SPACE_1)
	stats_card.add_child(stats_grid)

	for cat in CATEGORIES:
		var lbl_k := Label.new()
		lbl_k.text = CATEGORY_LABELS.get(cat, cat)
		lbl_k.theme_type_variation = "caption"
		lbl_k.add_theme_color_override("font_color", Colors.INK_FAINT)
		stats_grid.add_child(lbl_k)
		var lbl_v := Label.new()
		lbl_v.theme_type_variation = "caption"
		lbl_v.text = "—"
		stats_grid.add_child(lbl_v)
		_stats_labels[cat] = lbl_v

	# Performance bar.
	var perf_card := PanelContainer.new()
	var sb_perf := StyleBoxFlat.new()
	sb_perf.bg_color = Colors.INK
	sb_perf.set_border_width_all(0)
	sb_perf.set_corner_radius_all(Spacing.R_SM)
	sb_perf.content_margin_left = Spacing.SPACE_3
	sb_perf.content_margin_right = Spacing.SPACE_3
	sb_perf.content_margin_top = Spacing.SPACE_2
	sb_perf.content_margin_bottom = Spacing.SPACE_2
	perf_card.add_theme_stylebox_override("panel", sb_perf)
	vbox.add_child(perf_card)

	var perf_row := HBoxContainer.new()
	perf_card.add_child(perf_row)

	var perf_lbl_key := Label.new()
	perf_lbl_key.text = "Performance points"
	perf_lbl_key.theme_type_variation = "caption"
	perf_lbl_key.add_theme_color_override("font_color", Colors.PAPER_3)
	perf_lbl_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	perf_row.add_child(perf_lbl_key)

	_perf_label = Label.new()
	_perf_label.text = "0"
	_perf_label.theme_type_variation = "h2"
	_perf_label.add_theme_color_override("font_color", Colors.LIME if Colors.get("LIME", null) != null else Color("#BCD942"))
	perf_row.add_child(_perf_label)


func _make_preview_draw_control() -> Control:
	var ctl := Control.new()
	ctl.custom_minimum_size = Vector2(180, 140)
	ctl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ctl.draw.connect(_draw_console.bind(ctl))
	return ctl


# Picks the canonical historical console whose silhouette should illustrate
# the player's current era × form_factor choice. Maps the player's abstract
# design picks back to a concrete piece of real-world inspiration the player
# would recognise from that era.
func _pick_canon_console_id_for_preview() -> String:
	var era_id: String = String(EraManager.current_era().get("id", ""))
	var form: String = _form_factor_id
	# Era × form → console_id (canon reference).
	const TABLE: Dictionary = {
		"era_dawn":   {"home": "home_pc",         "handheld": "handheld_a",   "arcade": "arcade_box"},
		"era_8bit":   {"home": "home_console_a",  "handheld": "",             "arcade": "arcade_box"},
		"era_16bit":  {"home": "home_console_b",  "handheld": "",             "arcade": ""},
		"era_cd":     {"home": "igrostation",     "handheld": "",             "arcade": ""},
		"era_online": {"home": "igrostation_2",   "handheld": "dva_ekrana",   "arcade": ""},
		"era_modern": {"home": "igrostation_5",   "handheld": "slitok",       "arcade": ""},
		"era_future": {"home": "",                "handheld": "",             "arcade": ""},
	}
	var row_v: Variant = TABLE.get(era_id, null)
	if row_v == null:
		return ""
	return String((row_v as Dictionary).get(form, ""))


# Loads the canon PNG for the active era × form_factor, or returns null when
# no canon art exists (future eras, unmapped era_id, or missing file).
func _canon_console_texture_or_null() -> Texture2D:
	var cid: String = _pick_canon_console_id_for_preview()
	if cid.is_empty():
		return null
	var slug: String = String(CONSOLE_ID_TO_SLUG.get(cid, ""))
	if slug.is_empty():
		return null
	var path: String = "res://assets/generated/consoles/console_%s.png" % slug
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	return res as Texture2D


func _draw_console(ctl: Control) -> void:
	# Canon PNG first — if the active era × form_factor maps to a historical
	# reference console, draw that fit-to-rect and skip the procedural path.
	# Player's _design_id is still saved into GameState; only the preview
	# renders the canon silhouette so the visual reads as "the era's machine".
	var canon_tex: Texture2D = _canon_console_texture_or_null()
	if canon_tex != null:
		var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
		var h: float = ctl.size.y if ctl.size.y > 0 else 140.0
		var tex_w: float = float(canon_tex.get_width())
		var tex_h: float = float(canon_tex.get_height())
		if tex_w > 0.0 and tex_h > 0.0:
			var scale: float = min(w / tex_w, h / tex_h)
			var draw_w: float = tex_w * scale
			var draw_h: float = tex_h * scale
			var dx: float = (w - draw_w) * 0.5
			var dy: float = (h - draw_h) * 0.5
			ctl.draw_texture_rect(canon_tex, Rect2(dx, dy, draw_w, draw_h), false)
			return
	# Procedural fallback path — dispatch by design id first. Each design has
	# its own silhouette. The form factor influences proportions inside the
	# design renderer. CPU/GPU/storage choices keep tinting individual details
	# so component pick still matters visually.
	var design: String = _design_id
	# Handheld and arcade designs only apply when the matching form factor is
	# active; otherwise the renderer falls back to "classic_box".
	if design == "handheld_clam" and _form_factor_id != "handheld":
		design = "classic_box"
	elif design == "arcade_cab" and _form_factor_id != "arcade":
		design = "classic_box"
	match design:
		"slim":
			_draw_design_slim(ctl)
		"futuristic":
			_draw_design_futuristic(ctl)
		"handheld_clam":
			_draw_design_handheld_clam(ctl)
		"arcade_cab":
			_draw_design_arcade_cab(ctl)
		_:
			_draw_design_classic_box(ctl)


# Read the GPU-driven accent colour. Centralised so every design uses the
# same mapping and the player sees consistent feedback when swapping GPUs.
func _led_color_for_gpu() -> Color:
	var gpu_id: String = String(GameState.console_config.get("gpu", "gpu_tile"))
	match gpu_id:
		"gpu_tile":   return Color("#BCD942")
		"gpu_mode7":  return Color("#42D4BC")
		"gpu_custom": return Color("#E53D7E")
		"gpu_3d":     return Color("#E5A93B")
	return Color("#BCD942")


# Classic box — the original Hardware Lab silhouette. Square body with top
# strip, storage slot, two controller ports. Scales by CPU power so upgrading
# CPU visibly grows the chassis.
func _draw_design_classic_box(ctl: Control) -> void:
	var cpu_id: String = String(GameState.console_config.get("cpu", "cpu_8bit"))
	var storage_id: String = String(GameState.console_config.get("storage", "storage_cart_4mbit"))
	var vid_id: String = String(GameState.console_config.get("video_output", "vid_rf"))
	var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
	var h: float = ctl.size.y if ctl.size.y > 0 else 140.0
	var cpu_idx: int = ["cpu_8bit", "cpu_16bit", "cpu_32bit", "cpu_64bit", "cpu_modern"].find(cpu_id)
	if cpu_idx < 0:
		cpu_idx = 0
	var body_w: float = 120.0 + float(cpu_idx) * 10.0
	var body_h: float = 70.0 + float(cpu_idx) * 5.0
	var bx: float = (w - body_w) * 0.5
	var by: float = (h - body_h) * 0.5 - 5.0
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#2A2018"))
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#1B1410"), false, 2.0)
	ctl.draw_rect(Rect2(bx, by, body_w, 16.0), Color("#1B1410"))
	ctl.draw_line(Vector2(bx + 10, by + 8), Vector2(bx + body_w - 10, by + 8), Color("#E5A93B"), 1.5)
	ctl.draw_circle(Vector2(bx + 12, by + body_h - 16), 4.0, _led_color_for_gpu())
	# Storage slot — wider for disc media.
	var slot_w: float
	var slot_h: float
	match storage_id:
		"storage_cart_4mbit", "storage_cart_16mbit":
			slot_w = 40.0; slot_h = 6.0
		"storage_cdrom":
			slot_w = 50.0; slot_h = 4.0
		"storage_dvd":
			slot_w = 55.0; slot_h = 3.0
		_:
			slot_w = 40.0; slot_h = 6.0
	var sx: float = bx + (body_w - slot_w) * 0.5
	var sy: float = by + 22.0
	ctl.draw_rect(Rect2(sx, sy, slot_w, slot_h), Color("#0E0604"))
	ctl.draw_rect(Rect2(sx, sy, slot_w, slot_h), Color("#1B1410"), false, 1.0)
	ctl.draw_circle(Vector2(bx + body_w - 12, by + body_h - 16), 4.0, Color("#E53D7E"))
	ctl.draw_circle(Vector2(bx + body_w - 22, by + body_h - 16), 4.0, Color("#2A6FDB"))
	# Controller cable thickness encodes video-output era.
	var cable_thickness: float
	match vid_id:
		"vid_rf":        cable_thickness = 3.0
		"vid_composite": cable_thickness = 2.5
		"vid_component": cable_thickness = 2.0
		"vid_hdmi":      cable_thickness = 1.5
		_:               cable_thickness = 2.5
	var port1_x: float = bx + body_w * 0.3
	var port2_x: float = bx + body_w * 0.5
	var port_y: float = by + body_h
	ctl.draw_rect(Rect2(port1_x - 6, port_y, 12, 6), Color("#1B1410"))
	ctl.draw_rect(Rect2(port2_x - 6, port_y, 12, 6), Color("#1B1410"))
	ctl.draw_line(Vector2(port1_x, port_y + 6), Vector2(port1_x - 8, port_y + 22), Color("#1B1410"), cable_thickness)
	ctl.draw_line(Vector2(port2_x, port_y + 6), Vector2(port2_x + 6, port_y + 22), Color("#1B1410"), cable_thickness)


# Slim — long horizontal slab. Half the height of classic box, accent stripe
# along the front.
func _draw_design_slim(ctl: Control) -> void:
	var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
	var h: float = ctl.size.y if ctl.size.y > 0 else 140.0
	var body_w: float = 150.0
	var body_h: float = 38.0
	var bx: float = (w - body_w) * 0.5
	var by: float = (h - body_h) * 0.5
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#2A2018"))
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#1B1410"), false, 2.0)
	# Accent stripe across the front.
	ctl.draw_rect(Rect2(bx + 8, by + body_h - 10, body_w - 16, 3.0), _led_color_for_gpu())
	# Power LED.
	ctl.draw_circle(Vector2(bx + 14, by + 12), 3.0, _led_color_for_gpu())
	# Disc slot — thin horizontal line.
	ctl.draw_rect(Rect2(bx + body_w * 0.4, by + 8, body_w * 0.5, 2.0), Color("#0E0604"))
	# Controller ports.
	ctl.draw_rect(Rect2(bx + body_w - 24, by + body_h - 6, 18, 4), Color("#1B1410"))


# Futuristic — angular polygon shell with bright accents.
func _draw_design_futuristic(ctl: Control) -> void:
	var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
	var h: float = ctl.size.y if ctl.size.y > 0 else 140.0
	var cx: float = w * 0.5
	var cy: float = h * 0.5
	# Hex-ish outline: 6 points forming a stretched hexagon.
	var pts: PackedVector2Array = PackedVector2Array([
		Vector2(cx - 70, cy - 10),
		Vector2(cx - 50, cy - 35),
		Vector2(cx + 50, cy - 35),
		Vector2(cx + 70, cy - 10),
		Vector2(cx + 50, cy + 35),
		Vector2(cx - 50, cy + 35),
	])
	var colors: PackedColorArray = PackedColorArray([Color("#2A2018"), Color("#2A2018"), Color("#2A2018"), Color("#2A2018"), Color("#2A2018"), Color("#2A2018")])
	ctl.draw_polygon(pts, colors)
	# Outline.
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		ctl.draw_line(a, b, Color("#1B1410"), 2.0)
	# GPU accent — a glowing diagonal band.
	ctl.draw_line(Vector2(cx - 30, cy - 20), Vector2(cx + 30, cy + 20), _led_color_for_gpu(), 3.0)
	# Power dot.
	ctl.draw_circle(Vector2(cx + 55, cy), 3.0, _led_color_for_gpu())


# Handheld clamshell — two stacked rounded rectangles with a hinge.
func _draw_design_handheld_clam(ctl: Control) -> void:
	var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
	var h: float = ctl.size.y if ctl.size.y > 0 else 140.0
	var body_w: float = 90.0
	var body_h: float = 100.0
	var bx: float = (w - body_w) * 0.5
	var by: float = (h - body_h) * 0.5
	# Upper half (screen side).
	ctl.draw_rect(Rect2(bx, by, body_w, body_h * 0.5), Color("#2A2018"))
	ctl.draw_rect(Rect2(bx, by, body_w, body_h * 0.5), Color("#1B1410"), false, 2.0)
	# Screen.
	var screen_pad: float = 8.0
	ctl.draw_rect(Rect2(bx + screen_pad, by + screen_pad, body_w - 2 * screen_pad, body_h * 0.5 - 2 * screen_pad), _led_color_for_gpu().lerp(Color.BLACK, 0.4))
	# Hinge.
	ctl.draw_rect(Rect2(bx + 4, by + body_h * 0.5 - 2, body_w - 8, 4.0), Color("#1B1410"))
	# Lower half (controls).
	ctl.draw_rect(Rect2(bx, by + body_h * 0.5 + 2, body_w, body_h * 0.5 - 2), Color("#2A2018"))
	ctl.draw_rect(Rect2(bx, by + body_h * 0.5 + 2, body_w, body_h * 0.5 - 2), Color("#1B1410"), false, 2.0)
	# D-pad cross.
	var dpad_cx: float = bx + 18
	var dpad_cy: float = by + body_h * 0.5 + 26
	ctl.draw_rect(Rect2(dpad_cx - 8, dpad_cy - 2, 16, 4), Color("#1B1410"))
	ctl.draw_rect(Rect2(dpad_cx - 2, dpad_cy - 8, 4, 16), Color("#1B1410"))
	# Two action buttons.
	ctl.draw_circle(Vector2(bx + body_w - 22, dpad_cy - 4), 4.0, Color("#E53D7E"))
	ctl.draw_circle(Vector2(bx + body_w - 12, dpad_cy + 4), 4.0, Color("#2A6FDB"))


# Arcade cabinet — tall vertical cabinet with marquee, screen, and joystick.
func _draw_design_arcade_cab(ctl: Control) -> void:
	var w: float = ctl.size.x if ctl.size.x > 0 else 180.0
	var h: float = ctl.size.y if ctl.size.y > 0 else 140.0
	var body_w: float = 80.0
	var body_h: float = 130.0
	var bx: float = (w - body_w) * 0.5
	var by: float = (h - body_h) * 0.5
	# Cabinet body.
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#2A2018"))
	ctl.draw_rect(Rect2(bx, by, body_w, body_h), Color("#1B1410"), false, 2.0)
	# Marquee.
	ctl.draw_rect(Rect2(bx, by, body_w, 18.0), _led_color_for_gpu())
	ctl.draw_rect(Rect2(bx, by, body_w, 18.0), Color("#1B1410"), false, 2.0)
	# Screen.
	ctl.draw_rect(Rect2(bx + 8, by + 26, body_w - 16, 42), Color("#0E0604"))
	ctl.draw_rect(Rect2(bx + 8, by + 26, body_w - 16, 42), Color("#1B1410"), false, 1.5)
	# Control panel.
	ctl.draw_rect(Rect2(bx + 4, by + 76, body_w - 8, 20), Color("#1B1410"))
	# Joystick.
	ctl.draw_line(Vector2(bx + 22, by + 86), Vector2(bx + 22, by + 80), Color("#E5A93B"), 2.0)
	ctl.draw_circle(Vector2(bx + 22, by + 80), 3.0, Color("#E5A93B"))
	# Two buttons.
	ctl.draw_circle(Vector2(bx + body_w - 26, by + 86), 3.0, Color("#E53D7E"))
	ctl.draw_circle(Vector2(bx + body_w - 14, by + 86), 3.0, Color("#2A6FDB"))
	# Coin slot.
	ctl.draw_rect(Rect2(bx + body_w * 0.5 - 6, by + body_h - 16, 12, 2.0), Color("#0E0604"))


func _build_right_column(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, 0)
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_END
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# === Pricing strategy ===
	var price_sec := Label.new()
	price_sec.text = "СТРАТЕГИЯ ЦЕНЫ"
	price_sec.theme_type_variation = "caption"
	price_sec.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(price_sec)

	var price_card := PanelContainer.new()
	var sb_pc := StyleBoxFlat.new()
	sb_pc.bg_color = Colors.PAPER_2
	sb_pc.border_color = Colors.INK
	sb_pc.set_border_width_all(1)
	sb_pc.set_corner_radius_all(Spacing.R_SM)
	sb_pc.content_margin_left = Spacing.SPACE_3
	sb_pc.content_margin_right = Spacing.SPACE_3
	sb_pc.content_margin_top = Spacing.SPACE_2
	sb_pc.content_margin_bottom = Spacing.SPACE_2
	price_card.add_theme_stylebox_override("panel", sb_pc)
	vbox.add_child(price_card)

	var price_vbox := VBoxContainer.new()
	price_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	price_card.add_child(price_vbox)

	# Price slider.
	var slider_row := HBoxContainer.new()
	price_vbox.add_child(slider_row)
	var slider_lbl := Label.new()
	slider_lbl.text = "Цена:"
	slider_lbl.theme_type_variation = "body"
	slider_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_row.add_child(slider_lbl)
	_price_label_display = Label.new()
	_price_label_display.text = "$%.2f" % PRICE_DEFAULT
	_price_label_display.theme_type_variation = "h3"
	slider_row.add_child(_price_label_display)

	var slider := HSlider.new()
	slider.min_value = PRICE_MIN
	slider.max_value = PRICE_MAX
	slider.step = 5.0
	slider.value = PRICE_DEFAULT
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(_on_price_changed)
	price_vbox.add_child(slider)

	# Computation rows.
	_margin_label = _add_price_row(price_vbox, "Маржа:", "—", Colors.LIME if Colors.get("LIME", null) != null else Color("#BCD942"))
	_revenue_forecast_label = _add_price_row(price_vbox, "Прогноз выручки/год:", "—", Colors.MUSTARD)

	# === Competition ===
	var mkt_sec := Label.new()
	mkt_sec.text = "КОНКУРЕНЦИЯ"
	mkt_sec.theme_type_variation = "caption"
	mkt_sec.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(mkt_sec)

	var mkt_card := PanelContainer.new()
	var sb_mc := StyleBoxFlat.new()
	sb_mc.bg_color = Colors.PAPER_2
	sb_mc.border_color = Colors.INK
	sb_mc.set_border_width_all(1)
	sb_mc.set_corner_radius_all(Spacing.R_SM)
	sb_mc.content_margin_left = Spacing.SPACE_3
	sb_mc.content_margin_right = Spacing.SPACE_3
	sb_mc.content_margin_top = Spacing.SPACE_2
	sb_mc.content_margin_bottom = Spacing.SPACE_2
	mkt_card.add_theme_stylebox_override("panel", sb_mc)
	vbox.add_child(mkt_card)

	var mkt_vbox := VBoxContainer.new()
	mkt_vbox.add_theme_constant_override("separation", Spacing.SPACE_2)
	mkt_card.add_child(mkt_vbox)

	_build_market_bar(mkt_vbox, "snes_pro",  "SNES Pro",  Color("#2A6FDB"), Colors.INK)
	_build_market_bar(mkt_vbox, "genesis_ii","Genesis II", Color("#E53D7E"), Colors.INK)
	_build_market_bar(mkt_vbox, "tiger_pro", "TIGER PRO", Colors.MUSTARD,   Colors.MUSTARD)

	# === Verdict аналитиков ===
	var verdict_sec := Label.new()
	verdict_sec.text = "ПРОГНОЗ АНАЛИТИКОВ"
	verdict_sec.theme_type_variation = "caption"
	verdict_sec.add_theme_color_override("font_color", Colors.INK_FAINT)
	vbox.add_child(verdict_sec)

	var verdict_card := PanelContainer.new()
	var sb_vc := StyleBoxFlat.new()
	sb_vc.bg_color = Colors.PAPER_2
	sb_vc.border_color = Colors.INK
	sb_vc.set_border_width_all(1)
	sb_vc.set_corner_radius_all(Spacing.R_SM)
	sb_vc.content_margin_left = Spacing.SPACE_3
	sb_vc.content_margin_right = Spacing.SPACE_3
	sb_vc.content_margin_top = Spacing.SPACE_2
	sb_vc.content_margin_bottom = Spacing.SPACE_2
	verdict_card.add_theme_stylebox_override("panel", sb_vc)
	vbox.add_child(verdict_card)

	_verdict_label = Label.new()
	_verdict_label.theme_type_variation = "body"
	_verdict_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_verdict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_verdict_label.text = "Настройте конфигурацию, чтобы получить прогноз."
	verdict_card.add_child(_verdict_label)

	# === Launch button ===
	_launch_btn = Button.new()
	_launch_btn.text = "⚙ Запустить производство"
	_launch_btn.tooltip_text = "Запустить консоль в производство. Необратимо!"
	_launch_btn.focus_mode = Control.FOCUS_NONE
	_launch_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_launch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_launch_btn.pressed.connect(_on_launch_pressed)
	if GameState.console_in_production:
		_launch_btn.text = "✓ Производство запущено"
		_launch_btn.disabled = true
	vbox.add_child(_launch_btn)


func _add_price_row(parent: VBoxContainer, label: String, value: String, val_color: Color) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label
	lbl.theme_type_variation = "body"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var val_lbl := Label.new()
	val_lbl.text = value
	val_lbl.theme_type_variation = "h3"
	val_lbl.add_theme_color_override("font_color", val_color)
	row.add_child(val_lbl)
	return val_lbl


func _build_market_bar(parent: VBoxContainer, key: String, label: String, bar_color: Color, pct_color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	parent.add_child(row)

	var name_lbl := Label.new()
	name_lbl.text = label
	name_lbl.theme_type_variation = "caption"
	name_lbl.add_theme_color_override("font_color", pct_color)
	name_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(name_lbl)

	var bar_bg := PanelContainer.new()
	bar_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Colors.PAPER_3
	sb_bg.set_border_width_all(1)
	sb_bg.border_color = Colors.INK
	sb_bg.set_corner_radius_all(4)
	bar_bg.add_theme_stylebox_override("panel", sb_bg)
	bar_bg.custom_minimum_size = Vector2(0, 12)
	row.add_child(bar_bg)

	var bar_fill := ColorRect.new()
	bar_fill.color = bar_color
	bar_fill.anchor_left = 0.0
	bar_fill.anchor_right = 0.0
	bar_fill.anchor_top = 0.0
	bar_fill.anchor_bottom = 1.0
	bar_fill.offset_right = 0.0
	bar_fill.offset_top = 0.0
	bar_fill.offset_bottom = 0.0
	bar_bg.add_child(bar_fill)

	var pct_lbl := Label.new()
	pct_lbl.text = "0%"
	pct_lbl.theme_type_variation = "caption"
	pct_lbl.add_theme_color_override("font_color", pct_color)
	pct_lbl.custom_minimum_size = Vector2(36, 0)
	pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct_lbl)

	_market_bars[key] = {"bar": bar_fill, "pct": pct_lbl, "bar_bg": bar_bg}


func _on_price_changed(value: float) -> void:
	_current_price = value
	if _price_label_display != null:
		_price_label_display.text = "$%.2f" % value
	_refresh_economics()
	_refresh_verdict()


func _on_component_selected_wrapper(_idx: int, _cat: String) -> void:
	_on_component_selected(_idx, _cat)


func _refresh_all() -> void:
	_refresh_stats_labels()
	_refresh_performance()
	_refresh_economics()
	_refresh_market_bars()
	_refresh_verdict()


func _refresh_stats_labels() -> void:
	for cat in CATEGORIES:
		var val_lbl: Label = _stats_labels.get(cat) as Label
		if val_lbl == null:
			continue
		var chosen_id: String = String(GameState.console_config.get(cat, ""))
		var items: Array = _components_data.get(cat, [])
		for item in items:
			if String(item.get("id", "")) == chosen_id:
				val_lbl.text = String(item.get("name", "—"))
				break


func _refresh_performance() -> void:
	var total: int = GameState._compute_console_performance()
	if _perf_label != null:
		_perf_label.text = str(total)
	if _cost_label != null:
		_cost_label.text = "$%s" % _format_money(GameState.compute_console_cost())


func _refresh_economics() -> void:
	var cost: float = GameState.compute_console_cost()
	var margin: float = _current_price - cost
	var margin_pct: float = 0.0
	if _current_price > 0.0:
		margin_pct = (margin / _current_price) * 100.0
	# Sales forecast: performance × marketing × tuning multiplier.
	var total_perf: int = GameState._compute_console_performance()
	var marketing_factor: float = 0.5 + (GameState.reputation / 100.0)
	var estimated_units: float = float(total_perf) * marketing_factor * 200000.0
	var revenue_forecast: float = estimated_units * _current_price
	if _margin_label != null:
		var col := Color("#BCD942") if margin >= 0 else Colors.MAGENTA_2
		_margin_label.add_theme_color_override("font_color", col)
		_margin_label.text = "$%s (%.0f%%)" % [_format_money(margin), margin_pct]
	if _revenue_forecast_label != null:
		_revenue_forecast_label.text = "$%s" % _format_money(revenue_forecast)


func _refresh_market_bars() -> void:
	for key in _market_bars.keys():
		var entry: Dictionary = _market_bars[key] as Dictionary
		var bar_fill: ColorRect = entry.get("bar") as ColorRect
		var pct_lbl: Label = entry.get("pct") as Label
		var bar_bg: PanelContainer = entry.get("bar_bg") as PanelContainer
		var share: float = float(GameState.market_share.get(key, 0.0))
		if pct_lbl != null:
			pct_lbl.text = "%.0f%%" % share
		if bar_fill != null and bar_bg != null:
			# Wait one frame so bar_bg has a real size — use anchors meanwhile.
			bar_fill.anchor_right = clampf(share / 100.0, 0.0, 1.0)
			bar_fill.offset_right = 0.0


func _refresh_verdict() -> void:
	if _verdict_label == null or _analysts_templates.is_empty():
		return
	if GameState.console_config.is_empty():
		return
	# Rotate the template.
	_last_analyst_idx = (_last_analyst_idx + 1) % _analysts_templates.size()
	var template: Dictionary = _analysts_templates[_last_analyst_idx] as Dictionary
	var text: String = String(template.get("text", ""))
	# Fill placeholders.
	var total_perf: int = GameState._compute_console_performance()
	var perf_label: String = _performance_label(total_perf)
	var cost: float = GameState.compute_console_cost()
	var margin: float = _current_price - cost
	var margin_pct: float = 0.0
	if _current_price > 0.0:
		margin_pct = (margin / _current_price) * 100.0
	var market_share_est: float = float(total_perf) * (0.3 + GameState.reputation / 100.0 * 0.7)
	market_share_est = clampf(market_share_est, 1.0, 35.0)
	# Use the live console name so analyst quotes match the
	# label the player sees in the preview header.
	var display_name: String = _console_name.strip_edges()
	if display_name == "":
		display_name = DEFAULT_CONSOLE_NAME
	text = text.replace("{console_name}", display_name)
	text = text.replace("{performance_label}", perf_label)
	text = text.replace("{price}", _format_money(_current_price))
	text = text.replace("{cost}", _format_money(cost))
	text = text.replace("{margin_pct}", "%.0f" % margin_pct)
	text = text.replace("{market_share_estimate}", "%.0f" % market_share_est)
	_verdict_label.text = text


func _performance_label(perf: int) -> String:
	if perf <= 5:   return "слабой"
	if perf <= 10:  return "базовой"
	if perf <= 15:  return "хорошей"
	if perf <= 20:  return "высокой"
	return "максимальной"


func _build_preview() -> void:
	if _preview_draw != null and is_instance_valid(_preview_draw):
		_preview_draw.queue_redraw()


func _on_launch_pressed() -> void:
	if GameState.console_in_production:
		return
	if GameState.console_config.is_empty():
		return
	# Persist the identity tuple {name, form_factor, design_id}
	# plus a has_own_console flag. Defensive .set(): GameState may not declare
	# these as typed properties yet; dynamic set lets release / sales code
	# read them via GameState.get(field, default) without breaking older runs.
	# Pattern documented for A3 (release flow) and A4 (sales): the "player has
	# own console" check is GameState.get("has_own_console", false).
	var final_name: String = _console_name.strip_edges()
	if final_name == "":
		final_name = DEFAULT_CONSOLE_NAME
	GameState.set("own_console_name", final_name)
	GameState.set("own_console_form_factor", _form_factor_id)
	GameState.set("own_console_design_id", _design_id)
	GameState.set("has_own_console", true)
	GameState.console_in_production = true
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "hardware_lab_launched",
		"config": GameState.console_config.duplicate(),
		"price": _current_price,
		"console_name": final_name,
		"form_factor": _form_factor_id,
		"design_id": _design_id,
	})
	# Emit the canonical platform id ("own_console") so listeners that key off
	# PlatformsManager.OWN_CONSOLE_ID can match it directly. Legacy listeners
	# expecting "tiger_pro" stay covered through the event_log payload.
	GameState.console_launched.emit(PlatformsManager.OWN_CONSOLE_ID, GameState.console_config.duplicate())
	if _launch_btn != null:
		_launch_btn.text = "✓ Производство запущено"
		_launch_btn.disabled = true
	_refresh_verdict()


func _on_close() -> void:
	dismissed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and ke.keycode == KEY_ESCAPE:
			_on_close()


# --- Identity helpers ---

# Current era id used to gate form factors. Reads from EraManager to stay in
# sync with the rest of the game; defaults to "era_dawn" if EraManager is not
# initialised yet (early _ready order).
func _current_era_id() -> String:
	if EraManager == null:
		return "era_dawn"
	return String(EraManager.current_era().get("id", "era_dawn"))


# Wrapper around PlatformsManager.form_factor_available_in_era that hides the
# current era from callers. Keeps the gating logic in one place.
func _is_form_factor_available(form_id: String) -> bool:
	return PlatformsManager.form_factor_available_in_era(form_id, _current_era_id())


# Look up a design library entry by id; empty dict if unknown.
func _design_entry(design_id: String) -> Dictionary:
	for d in DESIGN_LIBRARY:
		if String(d.get("id", "")) == design_id:
			return d
	return {}


# A design is compatible with a form factor if it is universal, or if it is
# explicitly tagged with that form factor.
func _is_design_compatible(design_id: String, form_id: String) -> bool:
	var d: Dictionary = _design_entry(design_id)
	if d.is_empty():
		return false
	if bool(d.get("universal", true)):
		return true
	return String(d.get("form", "")) == form_id


# Tooltip explaining when a form factor will unlock. Falls back to a generic
# string if the era id is not in our friendly ERA_LABELS map.
func _form_factor_unlock_tooltip(form_id: String) -> String:
	var ff: Dictionary = PlatformsManager.form_factor_profile(form_id)
	if ff.is_empty():
		return "Недоступно"
	var min_era_v: Variant = ff.get("min_era", null)
	if min_era_v != null and String(min_era_v) != "":
		var friendly: String = String(ERA_LABELS.get(String(min_era_v), String(min_era_v)))
		return "Доступно с %s" % friendly
	var max_era_v: Variant = ff.get("max_era", null)
	if max_era_v != null and String(max_era_v) != "":
		var friendly_max: String = String(ERA_LABELS.get(String(max_era_v), String(max_era_v)))
		return "Доступно до конца %s" % friendly_max
	return "Недоступно в текущей эпохе"


# --- helpers ---

static func _format_money(v: float) -> String:
	var abs_v: float = absf(v)
	if abs_v >= 1_000_000.0:
		return "%.1fM" % (v / 1_000_000.0)
	if abs_v >= 1_000.0:
		return "%.0fK" % (v / 1_000.0)
	return "%.0f" % v
