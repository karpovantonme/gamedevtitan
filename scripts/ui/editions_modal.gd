class_name EditionsModal
extends ModalBase

# Editions modal — pick the edition mix for a release.
# Opens AFTER PressDistributionModal, BEFORE ReleaseManager.release().
# The player can select up to three editions simultaneously.
#
# Availability per era:
#   standard   — always (era_dawn+)
#   deluxe     — era_8bit+   (+30% price, +5 rating bonus)
#   collectors — era_16bit+  (physical box, x2 price, 7% print run, +10 rep)
#   digital    — future eras (era_online — locked until that era exists)
#
# Signal confirmed(editions: Array[String]) -> phase_0_ui._do_release().
# ESC / scrim-click -> confirmed(["standard"]) — never block the release.

signal confirmed(editions: Array)

# --- Constants (mirror ReleaseManager for UI preview) ---
const EDITION_PRICE_MULTIPLIER: Dictionary = {
	"standard":   1.0,
	"deluxe":     1.3,
	"collectors": 2.0,
	"digital":    0.7,
}
const EDITION_SALES_FRACTION: Dictionary = {
	"standard":   1.0,
	"deluxe":     0.20,
	"collectors": 0.07,
	"digital":    1.5,
}
const EDITION_RATING_BONUS: Dictionary = {
	"standard":   0,
	"deluxe":     5,
	"collectors": 10,
	"digital":    0,
}

# Era at which each edition unlocks (eras.json id).
# "" = always; "FUTURE" = does not yet exist in-game.
const EDITION_MIN_ERA: Dictionary = {
	"standard":   "",
	"deluxe":     "era_8bit",
	"collectors": "era_16bit",
	"digital":    "FUTURE",
}

const ERA_ORDER: Array[String] = ["era_dawn", "era_8bit", "era_16bit"]

# Per-card display data (label, glyph icon, description).
const EDITION_META: Dictionary = {
	"standard": {
		"name": "Стандарт",
		"icon": "★",
		"desc": "Базовая цена, базовый тираж. Работает всегда.",
	},
	"deluxe": {
		"name": "Делюкс",
		"icon": "✦",
		"desc": "Красивая обложка. +30% к цене, 20% от стандартного тиража, +5 к оценке.",
	},
	"collectors": {
		"name": "Коллекционка",
		"icon": "◆",
		"desc": "Физическая коробка: постер, артбук, статуэтка. ×2 цена, ограниченный тираж, +10 репутации.",
	},
	"digital": {
		"name": "Цифровая",
		"icon": "⬡",
		"desc": "Без физических затрат. Ниже цена, шире охват. Доступно в эпоху интернета.",
	},
}

const EDITIONS_ORDER: Array[String] = ["standard", "deluxe", "collectors", "digital"]
const MAX_SELECTED: int = 3

var _current_era_id: String = "era_dawn"
var _has_publisher_contract: bool = false
var _base_price: float = 500.0   # base copy price (from SalesManager) for preview

var _checkboxes: Dictionary = {}   # edition_id -> CheckBox
var _selected: Dictionary = {}     # edition_id -> bool

var _scrim: ColorRect
var _confirm_btn: Button
var _skip_btn: Button

# Stored before emit; consumed by _on_confirm_pressed.
var _pending_editions: Array = []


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
	card.custom_minimum_size = Vector2(680, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	wrap.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(vbox)

	# Title.
	var title_lbl := Label.new()
	title_lbl.theme_type_variation = "h2"
	title_lbl.text = "Выберите издание"
	vbox.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.theme_type_variation = "body"
	sub_lbl.text = "Можно выбрать до трёх изданий одновременно. Стандарт всегда включён."
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(sub_lbl)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Edition cards — horizontal row.
	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	vbox.add_child(cards_row)

	for ed_id in EDITIONS_ORDER:
		var ed_card := _build_edition_card(ed_id)
		cards_row.add_child(ed_card)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# Buttons.
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(btn_row)

	_skip_btn = Button.new()
	_skip_btn.text = "Только стандарт"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(_on_skip_pressed)
	btn_row.add_child(_skip_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "Подтвердить выбор"
	_confirm_btn.theme_type_variation = "Primary"
	_confirm_btn.focus_mode = Control.FOCUS_NONE
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)


func _build_edition_card(ed_id: String) -> Control:
	var meta: Dictionary = EDITION_META.get(ed_id, {})
	var available: bool = _is_edition_available(ed_id)
	var forced_standard: bool = (_has_publisher_contract and ed_id != "standard")

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"
	panel.custom_minimum_size = Vector2(148, 0)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not available or forced_standard:
		panel.modulate = Color(1, 1, 1, 0.45)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(inner)

	# Icon.
	var icon_lbl := Label.new()
	icon_lbl.theme_type_variation = "h1"
	icon_lbl.text = String(meta.get("icon", "?"))
	icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(icon_lbl)

	# Name.
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = String(meta.get("name", ed_id))
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(name_lbl)

	# Price multiplier.
	var price_mult: float = float(EDITION_PRICE_MULTIPLIER.get(ed_id, 1.0))
	var price_lbl := Label.new()
	price_lbl.theme_type_variation = "mono"
	price_lbl.text = "Цена: ×%.1f" % price_mult
	price_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(price_lbl)

	# Print run.
	var frac: float = float(EDITION_SALES_FRACTION.get(ed_id, 1.0))
	var tier_lbl := Label.new()
	tier_lbl.theme_type_variation = "small"
	var frac_text: String
	if frac >= 1.0:
		frac_text = "Тираж: ×%.1f" % frac
	else:
		frac_text = "Тираж: %d%%" % int(frac * 100.0)
	tier_lbl.text = frac_text
	tier_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tier_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	inner.add_child(tier_lbl)

	# Description.
	var desc_lbl := Label.new()
	desc_lbl.theme_type_variation = "small"
	desc_lbl.text = String(meta.get("desc", ""))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	inner.add_child(desc_lbl)

	# Rating bonus (if any).
	var rat_bonus: int = int(EDITION_RATING_BONUS.get(ed_id, 0))
	if rat_bonus > 0:
		var bonus_lbl := Label.new()
		bonus_lbl.theme_type_variation = "small"
		bonus_lbl.text = "+%d к оценке" % rat_bonus
		bonus_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bonus_lbl.add_theme_color_override("font_color", Colors.MUSTARD if Colors.has_method("has_color") else Colors.INK_SOFT)
		inner.add_child(bonus_lbl)

	# Separator.
	var sep := HSeparator.new()
	inner.add_child(sep)

	# Checkbox.
	var cb := CheckBox.new()
	cb.focus_mode = Control.FOCUS_NONE
	if not available or forced_standard:
		cb.disabled = true
		if forced_standard:
			cb.tooltip_text = "Издатель требует стандартное издание"
		else:
			var min_era: String = String(EDITION_MIN_ERA.get(ed_id, "FUTURE"))
			if min_era == "FUTURE":
				cb.tooltip_text = "Доступно в эпоху интернета"
			else:
				cb.tooltip_text = "Доступно с эпохи: %s" % min_era
	else:
		cb.toggled.connect(_on_checkbox_toggled.bind(ed_id))

	# Standard is always selected and cannot be toggled off.
	if ed_id == "standard":
		cb.set_pressed_no_signal(true)
		cb.disabled = true
		_selected["standard"] = true

	_checkboxes[ed_id] = cb
	inner.add_child(cb)

	return panel


func _is_edition_available(ed_id: String) -> bool:
	var min_era: String = String(EDITION_MIN_ERA.get(ed_id, ""))
	if min_era == "":
		return true
	if min_era == "FUTURE":
		return false
	var min_idx: int = ERA_ORDER.find(min_era)
	var cur_idx: int = ERA_ORDER.find(_current_era_id)
	if min_idx < 0:
		return false
	return cur_idx >= min_idx


# Populate the modal with data before showing it.
func populate(era_id: String, has_publisher_contract: bool = false, base_price: float = 500.0) -> void:
	_current_era_id = era_id
	_has_publisher_contract = has_publisher_contract
	_base_price = base_price
	# Initial selection: standard always on, rest off.
	_selected = {"standard": true, "deluxe": false, "collectors": false, "digital": false}


func _on_checkbox_toggled(pressed: bool, ed_id: String) -> void:
	if ed_id == "standard":
		return  # cannot toggle
	if pressed:
		# Count current non-standard selections.
		var count: int = _count_non_standard_selected()
		if count >= MAX_SELECTED - 1:
			# Hit the cap — bounce back.
			var cb: CheckBox = _checkboxes.get(ed_id)
			if cb != null:
				cb.set_pressed_no_signal(false)
			return
		_selected[ed_id] = true
	else:
		_selected[ed_id] = false
	_update_confirm_label()


func _count_non_standard_selected() -> int:
	var cnt: int = 0
	for ed_id in EDITIONS_ORDER:
		if ed_id == "standard":
			continue
		if bool(_selected.get(ed_id, false)):
			cnt += 1
	return cnt


func _update_confirm_label() -> void:
	if _confirm_btn == null:
		return
	var total: int = 0
	for ed_id in EDITIONS_ORDER:
		if bool(_selected.get(ed_id, false)):
			total += 1
	_confirm_btn.text = "Подтвердить (%d)" % total if total > 1 else "Подтвердить"


func _collect_editions() -> Array:
	var result: Array = []
	for ed_id in EDITIONS_ORDER:
		if bool(_selected.get(ed_id, false)):
			result.append(ed_id)
	if result.is_empty():
		result.append("standard")
	return result


func _on_confirm_pressed() -> void:
	_pending_editions = _collect_editions()
	confirmed.emit(_pending_editions)
	_dismiss()


func _on_skip_pressed() -> void:
	confirmed.emit(["standard"])
	_dismiss()


# ESC / scrim — fall back to standard only; never block the release.
func _handle_escape() -> void:
	_on_skip_pressed()


# Pop-in animation (mirrors PressDistributionModal).
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)
