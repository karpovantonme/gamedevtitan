class_name FinaleCurtainModal
extends ModalBase

# Curtain modal shown when pending_event.type == `meta_finale_started`.
# Replaces the standard event_modal with a theatrical pause:
#   - display caps title ("Партия завершена" in player copy)
#   - 2-4 summary lines
#   - single button to enter the finale
# Card uses paper-2 (not the finale palette): the player is still in the main
# game. The finale palette engages after apply_choice -> finale_triggered ->
# _show_finale_mode with a bg tween from PAPER to FIN_BG.
#
# Pause via TimeManager.push_modal_pause / pop_modal_pause (same as
# ReleaseModal). On click: choice_selected.emit(event_id, "enter").

signal choice_selected(event_id: int, choice_key: String)

const MODAL_W: float = 560.0
const SCRIM_ALPHA: float = 0.85   # near-black — pre-finale moment
const POP_IN_DURATION: float = 0.60
const TITLE_FADE: float = 0.40
const TITLE_START: float = 0.30
const TEXT_FADE: float = 0.40
const TEXT_START: float = 0.80
const TEXT_DELAY_STEP: float = 0.20
const BUTTON_FADE: float = 0.40
const BUTTON_START_AFTER_TEXTS: float = 0.50

var _event_id: int = -1
var _scrim: ColorRect
var _card: PanelContainer
var _content: VBoxContainer
var _title_label: Label
var _text_lines: Array[Label] = []
var _close_button: Button
var _option_key: String = "enter"
var _reveal_tweens: Array[Tween] = []
var _skipped: bool = false
var _ready_done: bool = false


func _ready() -> void:
	super._ready()  # mouse_filter + theme inherit
	# ESC is two-step: first skips the reveal, second dismisses.
	_escape_arms_close = false
	_attach_full_rect()
	_build_layout()
	TimeManager.push_modal_pause()
	_ready_done = true


func _build_layout() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, SCRIM_ALPHA)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Scrim-click dismisses (after skip-reveal).
	_install_scrim_click(_scrim)
	# CenterContainer wrapper instead of PRESET_CENTER + position offset
	# (avoids the centring bug on auto-grow Controls).
	var card_wrap := CenterContainer.new()
	card_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	card_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_wrap)
	_card = PanelContainer.new()
	_card.theme_type_variation = "CardLg"
	_card.custom_minimum_size = Vector2(MODAL_W, 0)
	card_wrap.add_child(_card)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", Spacing.SPACE_4)
	_card.add_child(_content)


func populate(event: Dictionary) -> void:
	_event_id = int(event.get("id", -1))
	var options: Array = event.get("options", [])
	if not options.is_empty():
		_option_key = String(options[0].get("key", "enter"))
	for child in _content.get_children():
		child.queue_free()
	_text_lines.clear()
	# Title.
	_title_label = Label.new()
	_title_label.text = "ПАРТИЯ ЗАВЕРШЕНА"
	_title_label.theme_type_variation = "h1"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_color_override("font_color", Colors.INK)
	_title_label.modulate.a = 0.0
	_content.add_child(_title_label)
	# Text lines come from event.summary.
	var summary: String = String(event.get("summary", ""))
	var lines: PackedStringArray = PackedStringArray()
	if summary.contains("\n"):
		for s in summary.split("\n", false):
			lines.append(String(s).strip_edges())
	else:
		lines.append(summary)
	for text in lines:
		if text.is_empty():
			continue
		var lbl := Label.new()
		lbl.text = text
		lbl.theme_type_variation = "body"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		lbl.modulate.a = 0.0
		_content.add_child(lbl)
		_text_lines.append(lbl)
	# Button — defaults to "Войти в финал →", overridden by options[0].label.
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_close_button = Button.new()
	var label_text: String = "Войти в финал →"
	if not options.is_empty():
		label_text = String(options[0].get("label", label_text))
		if not label_text.ends_with("→"):
			label_text = "%s →" % label_text
	_close_button.text = label_text
	_close_button.custom_minimum_size = Vector2(200, 0)
	_close_button.modulate.a = 0.0
	_close_button.pressed.connect(_on_close_pressed)
	btn_row.add_child(_close_button)
	_content.add_child(btn_row)


# === Animation =============================================================

func appear() -> void:
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.94, 0.94)
	# Defer pivot_offset to the first layout frame — before that size is still 0×0.
	await get_tree().process_frame
	_card.pivot_offset = _card.size / 2.0
	var tw_pop := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw_pop.tween_property(_card, "modulate:a", 1.0, POP_IN_DURATION)
	tw_pop.parallel().tween_property(_card, "scale", Vector2.ONE, POP_IN_DURATION)
	_reveal_tweens.append(tw_pop)
	# Slow scrim fade.
	_scrim.modulate.a = 0.0
	var tw_scrim := create_tween()
	tw_scrim.tween_property(_scrim, "modulate:a", 1.0, POP_IN_DURATION)
	_reveal_tweens.append(tw_scrim)
	# Title fade.
	var tw_title := create_tween()
	tw_title.tween_interval(TITLE_START)
	tw_title.tween_property(_title_label, "modulate:a", 1.0, TITLE_FADE)
	_reveal_tweens.append(tw_title)
	# Text lines — sequenced.
	for i in _text_lines.size():
		var lbl: Label = _text_lines[i]
		var delay: float = TEXT_START + float(i) * TEXT_DELAY_STEP
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(lbl, "modulate:a", 1.0, TEXT_FADE)
		_reveal_tweens.append(tw)
	# Button — after all text lines plus a beat.
	var btn_delay: float = TEXT_START + float(_text_lines.size()) * TEXT_DELAY_STEP + BUTTON_START_AFTER_TEXTS
	if _close_button != null:
		var tw_btn := create_tween()
		tw_btn.tween_interval(btn_delay)
		tw_btn.tween_property(_close_button, "modulate:a", 1.0, BUTTON_FADE)
		_reveal_tweens.append(tw_btn)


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
	if _title_label != null:
		_title_label.modulate.a = 1.0
	for lbl in _text_lines:
		if is_instance_valid(lbl):
			lbl.modulate.a = 1.0
	if _close_button != null and is_instance_valid(_close_button):
		_close_button.modulate.a = 1.0


# Two-step ESC: first skips the reveal, second closes.
func _handle_escape() -> void:
	if not _skipped:
		_skip_reveal()
		_escape_arms_close = true
	else:
		_dismiss()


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


func _exit_tree() -> void:
	if _ready_done:
		TimeManager.pop_modal_pause()
		_ready_done = false
