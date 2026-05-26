class_name PressDistributionModal
extends ModalBase

# P15-B / P15-A #7: модал «Распределить промо-копии» перед релизом игры.
# Открывается из phase_0_ui._on_release_pressed — после клика «Выпустить игру»,
# до вызова ReleaseManager.release(project).
#
# Игровая механика:
#   - каждая эпоха даёт N промо-копий (era_dawn=3, era_8bit=5, era_16bit=8).
#   - Игрок выбирает кому отправить промо через checkbox.
#   - «Подтвердить» → передаёт promo_recipients в confirmed сигнале.
#   - «Пропустить» → random distribute.
#   - ModalBase даёт ESC + scrim-click (dismiss без recipients → treated как skip).
#
# Интеграция: phase_0_ui слушает confirmed(recipients) и затем вызывает release.

signal confirmed(promo_recipients: Array)

# Количество копий по эпохе.
const COPIES_PER_ERA: Dictionary = {
	"era_dawn": 3,
	"era_8bit": 5,
	"era_16bit": 8,
}
const COPIES_DEFAULT: int = 3

var _era_id: String = ""
var _copies_total: int = COPIES_DEFAULT
var _checkboxes: Dictionary = {}     # critic_id -> CheckBox
var _critics_data: Array = []
var _selected_count: int = 0

var _scrim: ColorRect
var _title_label: Label
var _copies_label: Label
var _confirm_btn: Button
var _skip_btn: Button
var _critics_list: VBoxContainer


func _ready() -> void:
	super._ready()
	_attach_full_rect()
	_build_layout()


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.45)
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
	card.custom_minimum_size = Vector2(520, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	wrap.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(vbox)

	# Заголовок.
	_title_label = Label.new()
	_title_label.theme_type_variation = "h2"
	_title_label.text = "Распределить промо-копии"
	vbox.add_child(_title_label)

	var desc_lbl := Label.new()
	desc_lbl.theme_type_variation = "body"
	desc_lbl.text = "Критики, получившие копию, гарантированно напишут рецензию. Правильный жанр для архетипа даёт бонус к оценке."
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(desc_lbl)

	# Счётчик копий.
	_copies_label = Label.new()
	_copies_label.theme_type_variation = "mono"
	vbox.add_child(_copies_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Список критиков.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_critics_list = VBoxContainer.new()
	_critics_list.add_theme_constant_override("separation", Spacing.SPACE_2)
	scroll.add_child(_critics_list)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# Кнопки.
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(btn_row)

	_skip_btn = Button.new()
	_skip_btn.text = "Пропустить (случайно)"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(_on_skip_pressed)
	btn_row.add_child(_skip_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "Подтвердить"
	_confirm_btn.theme_type_variation = "Primary"
	_confirm_btn.focus_mode = Control.FOCUS_NONE
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)


# Заполняем модал данными проекта.
func populate(era_id: String) -> void:
	_era_id = era_id
	_copies_total = int(COPIES_PER_ERA.get(era_id, COPIES_DEFAULT))
	_selected_count = 0
	_checkboxes.clear()

	_update_copies_label()
	_rebuild_critics_list()


func _rebuild_critics_list() -> void:
	for child in _critics_list.get_children():
		child.queue_free()
	_checkboxes.clear()

	CriticsManager.ensure_generated()
	_critics_data = GameState.critics

	for critic in _critics_data:
		var cid: String = String(critic.get("id", ""))
		var row := _build_critic_row(critic)
		_critics_list.add_child(row)


func _build_critic_row(critic: Dictionary) -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_3)

	var cid: String = String(critic.get("id", ""))

	var cb := CheckBox.new()
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(_on_checkbox_toggled.bind(cid))
	hbox.add_child(cb)
	_checkboxes[cid] = cb

	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(info_vbox)

	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = String(critic.get("name", "?"))
	info_vbox.add_child(name_lbl)

	var archetype_lbl := Label.new()
	archetype_lbl.theme_type_variation = "small"
	archetype_lbl.text = "%s · mood=%d · sev=%.2f" % [
		String(critic.get("archetype", "")),
		int(critic.get("mood", 50)),
		float(critic.get("severity", 1.0))
	]
	archetype_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	info_vbox.add_child(archetype_lbl)

	return hbox


func _on_checkbox_toggled(pressed: bool, cid: String) -> void:
	if pressed:
		if _selected_count >= _copies_total:
			# Не разрешаем выбрать больше чем копий — отжать checkbox.
			var cb: CheckBox = _checkboxes.get(cid)
			if cb != null:
				cb.set_pressed_no_signal(false)
			return
		_selected_count += 1
	else:
		_selected_count = max(0, _selected_count - 1)

	_update_copies_label()
	_update_checkbox_disabled_states()


func _update_checkbox_disabled_states() -> void:
	var limit_reached: bool = (_selected_count >= _copies_total)
	for cid in _checkboxes:
		var cb: CheckBox = _checkboxes[cid]
		if cb == null:
			continue
		# Дисейблим незаотмеченные если лимит достигнут.
		if not cb.button_pressed:
			cb.disabled = limit_reached


func _update_copies_label() -> void:
	if _copies_label == null:
		return
	_copies_label.text = "Промо-копий: %d / %d выбрано" % [_selected_count, _copies_total]


func _on_confirm_pressed() -> void:
	var recipients: Array[String] = []
	for cid in _checkboxes:
		var cb: CheckBox = _checkboxes.get(cid)
		if cb != null and cb.button_pressed:
			recipients.append(cid)
	confirmed.emit(recipients)
	_dismiss()


func _on_skip_pressed() -> void:
	# Случайное распределение — выбираем _copies_total случайных критиков.
	var all_ids: Array[String] = []
	for critic in _critics_data:
		all_ids.append(String(critic.get("id", "")))
	all_ids.shuffle()
	var recipients: Array[String] = all_ids.slice(0, min(_copies_total, all_ids.size()))
	confirmed.emit(recipients)
	_dismiss()


# ESC без подтверждения → случайное распределение (не блокируем релиз).
func _handle_escape() -> void:
	_on_skip_pressed()


# Pop-in анимация (как EventModal).
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)
