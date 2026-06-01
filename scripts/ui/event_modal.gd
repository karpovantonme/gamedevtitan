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

# P15-B D5: цвета виньетки по эпохе. Затемнение по краям + цветовой акцент.
const ERA_VIGNETTE_COLOR: Dictionary = {
	"era_dawn":  Color(0.30, 0.18, 0.08, 0.45),  # коричневый
	"era_8bit":  Color(0.55, 0.45, 0.05, 0.45),  # жёлтый / горчичный
	"era_16bit": Color(0.35, 0.05, 0.40, 0.45),  # пурпурный
}
const ERA_VIGNETTE_DEFAULT: Color = Color(0.0, 0.0, 0.0, 0.45)

var _event_id: int = -1
var _scrim: ColorRect
var _card: PanelContainer
var _content: VBoxContainer
var _vignette_rect: TextureRect
var _meta_label: Label
var _title_label: Label
var _description_label: Label
var _options_box: HBoxContainer
# P15-B D5: виньетка-оверлей (затемнение по краям экрана с цветовым акцентом эпохи).
var _vignette_overlay: ColorRect
# Pass 30.1 — era transition events spawn a fullscreen banner on dismiss so
# the moment is not just a line in the feed. _pending_era_id is captured in
# populate() and consumed in _on_choice_pressed().
var _pending_era_id: String = ""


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

	# P15-B D5: виньетка-оверлей — затемнение по краям + цветовой акцент эпохи.
	# Рисуется поверх scrim, под card-wrap, через CanvasTexture с радиальным gradient.
	# Используем градиентный ColorRect: custom draw через shader-lite (просто ColorRect
	# с прозрачным центром через GradientTexture2D).
	_vignette_overlay = ColorRect.new()
	_vignette_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Цвет по текущей эпохе — применяется в populate() когда эпоха известна.
	_vignette_overlay.color = Color(0.0, 0.0, 0.0, 0.0)  # прозрачный до populate
	# GradientTexture2D: прозрачный центр → акцент по краям (радиальный).
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0))      # центр прозрачный
	grad.set_color(1, Color(0, 0, 0, 1))      # край (цвет будет модулирован)
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill = GradientTexture2D.FILL_RADIAL
	grad_tex.fill_from = Vector2(0.5, 0.5)
	grad_tex.fill_to = Vector2(1.0, 0.5)
	var tex_rect := TextureRect.new()
	tex_rect.texture = grad_tex
	tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_overlay.add_child(tex_rect)
	add_child(_vignette_overlay)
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
	_vignette_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_vignette_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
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
	# Pass 30.1 — remember the era id for the dismiss banner. Empty for all
	# other event types so the helper stays a no-op.
	_pending_era_id = ""
	if event_type == "era_transition":
		_pending_era_id = String(event.get("new_era_id", ""))
	_meta_label.text = "СОБЫТИЕ · %s" % event_type.to_upper()
	_title_label.text = String(event.get("summary", ""))
	_description_label.text = ""
	# Vignette image.
	var vignette_path: String = String(VIGNETTE_MAP.get(event_type, "res://assets/vignettes/cat-in-studio.svg"))
	if ResourceLoader.exists(vignette_path):
		_vignette_rect.texture = load(vignette_path)
	# P15-B D5: применяем цветовой акцент виньетки по эпохе текущей игры.
	_apply_era_vignette()
	# Опции — кнопки.
	for child in _options_box.get_children():
		child.queue_free()
	for opt in event.get("options", []):
		var btn := Button.new()
		btn.text = String(opt.get("label", opt.get("key", "?")))
		var key: String = String(opt.get("key", ""))
		btn.pressed.connect(_on_choice_pressed.bind(key))
		_options_box.add_child(btn)


# P15-B D5: выставляем modulate виньетки по текущей эпохе.
func _apply_era_vignette() -> void:
	if _vignette_overlay == null:
		return
	# EraManager.current_era() возвращает текущую эпоху (safe — always returns dict).
	var era_id: String = String(EraManager.current_era().get("id", ""))
	var vignette_color: Color = ERA_VIGNETTE_COLOR.get(era_id, ERA_VIGNETTE_DEFAULT)
	_vignette_overlay.modulate = vignette_color


func _on_choice_pressed(choice_key: String) -> void:
	# Проход 4 / Этап 1: auto-close-after-action — нажатие опции закрывает модал.
	choice_selected.emit(_event_id, choice_key)
	_maybe_show_era_transition_banner()
	_dismiss()


# Pass 30.1 — when the dismissed event was an era_transition, drop the
# fullscreen "year + era + tagline" banner on top of the scene tree so the
# generation change reads as a moment, not just an entry in the feed.
func _maybe_show_era_transition_banner() -> void:
	if _pending_era_id == "":
		return
	var era_id: String = _pending_era_id
	_pending_era_id = ""
	var era: Dictionary = ContentLoader.get_era(era_id)
	if era.is_empty():
		return
	var banner_script: GDScript = load("res://scripts/ui/era_transition_banner.gd")
	if banner_script == null:
		return
	var banner: CanvasLayer = banner_script.new()
	var root: Node = get_tree().root
	if root == null:
		return
	root.add_child(banner)
	banner.call(
		"show_for",
		era_id,
		String(era.get("name", era_id)),
		String(era.get("tagline", "")),
	)


# Pop-in анимация (HANDOFF §6.4).
func appear() -> void:
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	# pivot_offset откладываем на первый layout-кадр — до layout size == Vector2.ZERO,
	# и анимация из угла вместо центра. После process_frame size уже посчитан.
	await get_tree().process_frame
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
