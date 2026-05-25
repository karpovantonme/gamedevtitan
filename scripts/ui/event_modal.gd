class_name EventModal
extends ModalBase

# Полноэкранный модал с painted vignette сверху + paper info-strip снизу.
# Дизайн-агент HANDOFF §5: scrim + PanelContainer (vignette + info paper).
# Pop-in анимация при появлении (TRANS_BACK, EASE_OUT — см. §6.4).
#
# Проход 4 / Этап 1: переехал на ModalBase. ESC + scrim-click работают из базы;
# выбор опции (`choice_selected.emit + _dismiss`) — это auto-close-after-action.
#
# Использование:
#   var modal := EventModal.new()
#   modal.populate(event_dict)
#   modal.choice_selected.connect(_on_modal_choice)
#   parent.add_child(modal)
#   modal.appear()  # запустит анимацию

signal choice_selected(event_id: int, choice_key: String)

const VIGNETTE_HEIGHT: int = 180
const MODAL_MAX_WIDTH: int = 640

var _event_id: int = -1
var _scrim: ColorRect
var _card: PanelContainer
var _content: VBoxContainer
var _vignette_rect: TextureRect
var _meta_label: Label
var _title_label: Label
var _description_label: Label
var _options_box: HBoxContainer


# Соответствие типов событий → имеющимся виньеткам в assets/vignettes/.
# Когда нарративный дизайнер пришлёт новые SVG — расширь.
const VIGNETTE_MAP: Dictionary = {
	"burnout":           "res://assets/vignettes/cat-in-studio.svg",
	"parental_leave":    "res://assets/vignettes/cat-in-studio.svg",
	"quit_offer":        "res://assets/vignettes/critic-review.svg",
	"retro_boom":        "res://assets/vignettes/release-day.svg",
	"market_downturn":   "res://assets/vignettes/critic-review.svg",
	"lawsuit":           "res://assets/vignettes/critic-review.svg",
	"talent_poach":      "res://assets/vignettes/critic-review.svg",
	"angel_investor":    "res://assets/vignettes/release-day.svg",
	"genre_hype_wave":   "res://assets/vignettes/release-day.svg",
	"expo_opportunity":  "res://assets/vignettes/release-day.svg",
	"campaign_complete": "res://assets/vignettes/release-day.svg",
	"meta_finale_started":"res://assets/vignettes/prologue-desk.svg",
}


func _ready() -> void:
	super._ready()  # mouse_filter + theme inherit
	_attach_full_rect()
	_build_layout()


func _build_layout() -> void:
	# Scrim — ink 40% (HANDOFF §5).
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.4)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Проход 4 / Этап 1: scrim-click — клик в пустое место закрывает модал.
	_install_scrim_click(_scrim)
	# Card — центр экрана, max-width 640px.
	# Проход 2 / Этап 1: было `PRESET_CENTER + position = -size/2` —
	# баг центрирования (переписывает абсолютную координату вместо
	# offset от anchor 0.5). CenterContainer-обёртка надёжна.
	var card_wrap := CenterContainer.new()
	card_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	card_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_wrap)
	_card = PanelContainer.new()
	_card.theme_type_variation = "CardLg"
	_card.custom_minimum_size = Vector2(MODAL_MAX_WIDTH, 0)
	card_wrap.add_child(_card)
	# Контент — vignette сверху + paper info снизу.
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", Spacing.SPACE_3)
	_card.add_child(_content)
	# Vignette TextureRect.
	_vignette_rect = TextureRect.new()
	_vignette_rect.custom_minimum_size = Vector2(0, VIGNETTE_HEIGHT)
	_vignette_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_content.add_child(_vignette_rect)
	# Meta (xs caps).
	_meta_label = Label.new()
	_meta_label.theme_type_variation = "xs"
	_content.add_child(_meta_label)
	# Title (h2).
	_title_label = Label.new()
	_title_label.theme_type_variation = "h2"
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(_title_label)
	# Description (body, soft).
	_description_label = Label.new()
	_description_label.theme_type_variation = "body"
	_description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(_description_label)
	# Buttons.
	_options_box = HBoxContainer.new()
	_options_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	_options_box.alignment = BoxContainer.ALIGNMENT_END
	_content.add_child(_options_box)


# Наполнить контентом из event Dictionary (стиль рубежей 2-7).
func populate(event: Dictionary) -> void:
	_event_id = int(event.get("id", -1))
	var event_type: String = String(event.get("type", ""))
	_meta_label.text = "СОБЫТИЕ · #%d · %s" % [_event_id, event_type.to_upper()]
	_title_label.text = String(event.get("summary", ""))
	_description_label.text = ""
	# Vignette.
	var vignette_path: String = String(VIGNETTE_MAP.get(event_type, "res://assets/vignettes/cat-in-studio.svg"))
	if ResourceLoader.exists(vignette_path):
		_vignette_rect.texture = load(vignette_path)
	# Опции — кнопки.
	for child in _options_box.get_children():
		child.queue_free()
	for opt in event.get("options", []):
		var btn := Button.new()
		btn.text = String(opt.get("label", opt.get("key", "?")))
		var key: String = String(opt.get("key", ""))
		btn.pressed.connect(_on_choice_pressed.bind(key))
		_options_box.add_child(btn)


func _on_choice_pressed(choice_key: String) -> void:
	# Проход 4 / Этап 1: auto-close-after-action — нажатие опции закрывает модал.
	choice_selected.emit(_event_id, choice_key)
	_dismiss()


# Pop-in анимация (HANDOFF §6.4).
func appear() -> void:
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	_card.pivot_offset = _card.size / 2.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_card, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.parallel().tween_property(_card, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	# Scrim фейдится мягче.
	_scrim.modulate.a = 0.0
	var tw2 := create_tween().set_trans(Tween.TRANS_LINEAR)
	tw2.tween_property(_scrim, "modulate:a", 1.0, Spacing.MOTION_BASE * 0.7)


# _dismiss наследуется из ModalBase. EventModal не делает modal_pause — это
# зона ответственности parent'а (phase_0_ui pushes/pops при show_event_modal).
