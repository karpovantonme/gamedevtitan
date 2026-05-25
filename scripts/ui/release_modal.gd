class_name ReleaseModal
extends Control

# P5 Артдир — Задача 1. Релиз-секвенция «газета».
# Полноэкранный модал 720×540, paper-эстетика, секции с поэтапным reveal'ом:
#   t=0.0    pop-in card (TRANS_BACK, scale 0.92→1.0 + alpha 0→1)
#   t=0.5    critics rows fade-in одна за другой (4 строки, delay 0.15с)
#   t=0.5    rating box appear (scale 0.7→1.0 + цвет fade)
#   t=1.0    sales counter — tween_method от 0 до итога за 1.5с
#   t=2.0    effects list fade-in одна за другой
#   t=2.6    «Дальше →» fade-in (раньше нажать нельзя — кнопка невидима)
# ESC = skip animation (force complete all tweens), close только по кнопке.
#
# Pause-during-modal: push_modal_pause()/pop_modal_pause() в _ready/_dismiss
# через TimeManager. Игрок не теряет выбранную скорость — модал перекрывает
# время флагом, а после dismiss возвращает _process tick'и.
#
# Использование:
#   var modal := ReleaseModal.new()
#   modal.populate(released_game, project, effects)
#   modal.dismissed.connect(_on_release_modal_dismissed)
#   parent.add_child(modal)
#   modal.appear()

signal dismissed()

const MODAL_W: float = 720.0
const MODAL_H: float = 540.0
const SCRIM_ALPHA: float = 0.5  # плотнее чем event_modal (0.4) — событие масштабнее

# Тайминги reveal-секвенции.
const POP_IN_DURATION: float = 0.42         # MOTION_SLOW
const CRITIC_FADE_DURATION: float = 0.20
const CRITIC_DELAY_STEP: float = 0.15
const CRITICS_START: float = 0.50
const RATING_BOX_DURATION: float = 0.60
const SALES_DURATION: float = 1.50
const SALES_START: float = 1.00
const EFFECT_FADE_DURATION: float = 0.25
const EFFECT_DELAY_STEP: float = 0.15
const EFFECTS_START: float = 2.00
const CLOSE_BTN_START: float = 2.60
const CLOSE_BTN_FADE: float = 0.40
const FADE_OUT_DURATION: float = 0.30

var _scrim: ColorRect
var _card: PanelContainer
var _content: VBoxContainer
var _critic_rows: Array[Control] = []
var _rating_box: PanelContainer
var _rating_number_label: Label
var _sales_units_label: Label
var _sales_revenue_label: Label
var _effect_rows: Array[Control] = []
var _close_button: Button
# Tween'ы reveal'а — храним чтобы убить при skip.
var _reveal_tweens: Array[Tween] = []
# Финальные значения для skip — нужно проставить если игрок скипнул.
var _final_sales_units: int = 0
var _final_revenue: int = 0
var _final_effect_deltas: Array = []  # parallel _effect_rows: [{"label","delta","is_zero_dash"}]
var _skipped: bool = false
var _ready_done: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if theme == null and get_parent() is Control:
		theme = (get_parent() as Control).theme
	_build_layout()
	# P5: захват времени пока модал виден.
	TimeManager.push_modal_pause()
	_ready_done = true


func _build_layout() -> void:
	# Scrim 50% ink — плотнее event_modal.
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, SCRIM_ALPHA)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Card — центр экрана, 720×540 fixed (не auto-grow).
	# Проход 2 / Этап 1: CenterContainer-обёртка вместо PRESET_CENTER +
	# position offset (баг центрирования: переписывает абсолют вместо offset).
	var card_wrap := CenterContainer.new()
	card_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	card_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card_wrap)
	_card = PanelContainer.new()
	_card.theme_type_variation = "CardLg"
	_card.custom_minimum_size = Vector2(MODAL_W, MODAL_H)
	card_wrap.add_child(_card)
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", Spacing.SPACE_3)
	_card.add_child(_content)


# Populate — единственная точка входа. effects содержит {rep_delta, fan_delta,
# hype_at_release, prestige_delta}.
func populate(rg: ReleasedGame, project: Project, effects: Dictionary) -> void:
	# Очищаем content на случай повторного populate.
	for child in _content.get_children():
		child.queue_free()
	_critic_rows.clear()
	_effect_rows.clear()
	_final_effect_deltas.clear()
	# 1. Header band (заголовок «РЕЛИЗ: Х» + дата).
	_build_header(rg)
	_content.add_child(_make_divider())
	# 2. Snapshot row (обложка + meta).
	_build_snapshot(rg, project)
	_content.add_child(_make_divider())
	# 3. Press cover (4 строки критиков).
	_build_press_cover(project)
	_content.add_child(_make_divider())
	# 4. Final rating box.
	_build_rating_box(rg)
	_content.add_child(_make_divider())
	# 5. Sales counter (animated 0 → итог).
	_build_sales(rg, project)
	_content.add_child(_make_divider())
	# 6. Effects list (rep/fan/hype/prestige).
	_build_effects(effects)
	# 7. Close button row.
	_build_close_button()


# --- Build helpers -----------------------------------------------------------

func _make_divider() -> HSeparator:
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 1)
	return sep


func _build_header(rg: ReleasedGame) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_1)
	var title := Label.new()
	title.text = "РЕЛИЗ: «%s»" % rg.title.to_upper()
	title.theme_type_variation = "h1"
	title.add_theme_color_override("font_color", Colors.INK)
	box.add_child(title)
	var subtitle := Label.new()
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	subtitle.text = "%d Г. · НЕДЕЛЯ %d" % [year, rg.week_released]
	subtitle.theme_type_variation = "small"
	subtitle.add_theme_color_override("font_color", Colors.INK_SOFT)
	box.add_child(subtitle)
	_content.add_child(box)


func _build_snapshot(rg: ReleasedGame, project: Project) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_4)
	# Обложка-эскиз 96×96.
	var cover := _make_cover_placeholder(rg, project)
	row.add_child(cover)
	# Meta column.
	var meta_box := VBoxContainer.new()
	meta_box.add_theme_constant_override("separation", Spacing.SPACE_1)
	meta_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var genre_dict: Dictionary = ContentLoader.get_genre(rg.genre_id)
	var theme_dict: Dictionary = ContentLoader.get_theme(rg.theme_id)
	var console_dict: Dictionary = ContentLoader.get_console(rg.console_id)
	var genre_name: String = String(genre_dict.get("name", rg.genre_id))
	var theme_name: String = String(theme_dict.get("name", rg.theme_id))
	var console_name: String = String(console_dict.get("name", rg.console_id))
	var dominant_stage: String = project.dominant_stage() if project != null else "design"
	# Genre — крупно, цветом доминанты.
	var genre_lbl := Label.new()
	genre_lbl.text = "%s · %s" % [genre_name, console_name]
	genre_lbl.theme_type_variation = "h3"
	genre_lbl.add_theme_color_override("font_color", Colors.for_stage(dominant_stage))
	meta_box.add_child(genre_lbl)
	# Тема.
	var theme_lbl := Label.new()
	theme_lbl.text = "Тема: %s" % theme_name
	theme_lbl.theme_type_variation = "body"
	theme_lbl.add_theme_color_override("font_color", Colors.INK)
	meta_box.add_child(theme_lbl)
	# Эра.
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_name: String = String(EraManager.era_at_year(year).get("name", "?"))
	var era_lbl := Label.new()
	era_lbl.text = "Эра: %s" % era_name
	era_lbl.theme_type_variation = "body"
	era_lbl.add_theme_color_override("font_color", Colors.INK)
	meta_box.add_child(era_lbl)
	# Серия / новый IP.
	var series_text: String = "Серия: новый IP"
	if rg.franchise_id != "":
		var franchise_name: String = String(GameState.franchises.get(rg.franchise_id, {}).get("name", rg.franchise_id))
		series_text = "Серия: «%s», часть %d" % [franchise_name, rg.sequel_number]
	var series_lbl := Label.new()
	series_lbl.text = series_text
	series_lbl.theme_type_variation = "body"
	series_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	meta_box.add_child(series_lbl)
	row.add_child(meta_box)
	_content.add_child(row)


func _make_cover_placeholder(rg: ReleasedGame, project: Project) -> Control:
	var wrap := PanelContainer.new()
	wrap.custom_minimum_size = Vector2(96, 96)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_3
	sb.border_color = Colors.INK
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	wrap.add_theme_stylebox_override("panel", sb)
	# Stage-цветной inset.
	var dominant_stage: String = project.dominant_stage() if project != null else "design"
	var inset := ColorRect.new()
	inset.color = Colors.for_stage(dominant_stage).lerp(Colors.PAPER_3, 0.4)
	inset.custom_minimum_size = Vector2(88, 88)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.add_child(inset)
	# Поверх — Label с буквенным glyph'ом жанра.
	var glyph := Label.new()
	var glyph_text: String = _genre_glyph(rg.genre_id)
	glyph.text = glyph_text
	glyph.theme_type_variation = "h1"
	glyph.add_theme_color_override("font_color", Colors.INK)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Glyph поверх inset — нужен как brother (Children order). Простой подход:
	# inset уже добавлен; glyph поверх как absolute через позиционирование.
	# PanelContainer держит только один child VBox обычно; обходим через Control wrap.
	wrap.queue_free()
	# Перестроим через Control + manual layout (PanelContainer заменяем).
	var root := Control.new()
	root.custom_minimum_size = Vector2(96, 96)
	# Sticker shadow imitation через ColorRect под основным.
	var shadow := ColorRect.new()
	shadow.color = Color(0, 0, 0, 0.35)
	shadow.size = Vector2(96, 96)
	shadow.position = Vector2(2, 2)
	root.add_child(shadow)
	# Основной paper-3 фон.
	var bg := ColorRect.new()
	bg.color = Colors.PAPER_3
	bg.size = Vector2(96, 96)
	bg.position = Vector2.ZERO
	root.add_child(bg)
	# Stage inset 88×88 центрировано.
	var inset2 := ColorRect.new()
	inset2.color = Colors.for_stage(dominant_stage).lerp(Colors.PAPER_3, 0.4)
	inset2.size = Vector2(88, 88)
	inset2.position = Vector2(4, 4)
	root.add_child(inset2)
	# Glyph центрировано.
	var glyph2 := Label.new()
	glyph2.text = glyph_text
	glyph2.theme_type_variation = "h1"
	glyph2.add_theme_color_override("font_color", Colors.INK)
	glyph2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph2.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph2.size = Vector2(96, 96)
	glyph2.position = Vector2.ZERO
	glyph2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(glyph2)
	# Ink border — 4 ColorRect полоски (т.к. это Control, не PanelContainer).
	var top_border := ColorRect.new()
	top_border.color = Colors.INK
	top_border.size = Vector2(96, 1.5)
	top_border.position = Vector2.ZERO
	root.add_child(top_border)
	var bot_border := ColorRect.new()
	bot_border.color = Colors.INK
	bot_border.size = Vector2(96, 1.5)
	bot_border.position = Vector2(0, 94.5)
	root.add_child(bot_border)
	var l_border := ColorRect.new()
	l_border.color = Colors.INK
	l_border.size = Vector2(1.5, 96)
	l_border.position = Vector2.ZERO
	root.add_child(l_border)
	var r_border := ColorRect.new()
	r_border.color = Colors.INK
	r_border.size = Vector2(1.5, 96)
	r_border.position = Vector2(94.5, 0)
	root.add_child(r_border)
	return root


func _genre_glyph(genre_id: String) -> String:
	# Двухбуквенный glyph жанра для обложки-эскиза.
	const GLYPHS: Dictionary = {
		"action": "Эк",
		"rpg": "РПГ",
		"strategy": "Ст",
		"puzzle": "Уз",
		"simulation": "Им",
		"racing": "Гс",
		"sports": "Сп",
		"shooter": "Шт",
		"adventure": "Пр",
		"platformer": "Пл",
	}
	return String(GLYPHS.get(genre_id, "?"))


func _build_press_cover(project: Project) -> void:
	var header := Label.new()
	header.text = "ПРЕССА"
	header.theme_type_variation = "caps"
	_content.add_child(header)
	# 4 строки критиков.
	var critics_data: Array = CriticsManager.evaluate(project)
	for c in critics_data:
		var row := _make_critic_row(c, project)
		row.modulate.a = 0.0  # старт reveal'а
		_content.add_child(row)
		_critic_rows.append(row)


func _make_critic_row(critic: Dictionary, project: Project) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	# Имя.
	var name_lbl := Label.new()
	name_lbl.text = String(critic.get("name", "?"))
	name_lbl.theme_type_variation = "body"
	name_lbl.add_theme_color_override("font_color", Colors.INK)
	name_lbl.custom_minimum_size = Vector2(120, 0)
	row.add_child(name_lbl)
	# Score.
	var score: int = int(critic.get("score", 0))
	var score_lbl := Label.new()
	score_lbl.text = "%d/100" % score
	score_lbl.theme_type_variation = "h3"
	score_lbl.add_theme_color_override("font_color", Colors.for_rating_dark(score))
	score_lbl.custom_minimum_size = Vector2(90, 0)
	row.add_child(score_lbl)
	# Hint (если genre_bias выраженный).
	var bias: float = float(critic.get("genre_bias", 1.0))
	var hint_text: String = ""
	if project != null:
		var genre_name: String = String(ContentLoader.get_genre(project.genre_id).get("name", project.genre_id))
		if bias > 1.05:
			hint_text = "(любит %s)" % genre_name.to_lower()
		elif bias < 0.95:
			hint_text = "(не любит %s)" % genre_name.to_lower()
	var hint_lbl := Label.new()
	hint_lbl.text = hint_text
	hint_lbl.theme_type_variation = "small"
	hint_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hint_lbl)
	return row


func _build_rating_box(rg: ReleasedGame) -> void:
	var wrap := HBoxContainer.new()
	wrap.add_theme_constant_override("separation", Spacing.SPACE_3)
	var label_lbl := Label.new()
	label_lbl.text = "ИТОГОВЫЙ РЕЙТИНГ"
	label_lbl.theme_type_variation = "caps"
	label_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(label_lbl)
	# Rating box 160×72.
	_rating_box = PanelContainer.new()
	_rating_box.custom_minimum_size = Vector2(160, 72)
	# Стартовый stylebox — paper-2 (фейдится в final цвет).
	var sb_start := StyleBoxFlat.new()
	sb_start.bg_color = Colors.PAPER_2
	sb_start.border_color = Colors.INK_SOFT
	sb_start.border_width_left = 2
	sb_start.border_width_right = 2
	sb_start.border_width_top = 2
	sb_start.border_width_bottom = 2
	sb_start.corner_radius_top_left = Spacing.R_MD
	sb_start.corner_radius_top_right = Spacing.R_MD
	sb_start.corner_radius_bottom_left = Spacing.R_MD
	sb_start.corner_radius_bottom_right = Spacing.R_MD
	sb_start.content_margin_left = Spacing.SPACE_3
	sb_start.content_margin_right = Spacing.SPACE_3
	sb_start.content_margin_top = Spacing.SPACE_2
	sb_start.content_margin_bottom = Spacing.SPACE_2
	_rating_box.add_theme_stylebox_override("panel", sb_start)
	# Сохраняем stylebox для tween'а bg_color/border_color.
	_rating_box.set_meta("stylebox", sb_start)
	_rating_box.set_meta("final_bg", Colors.for_rating_tint(rg.rating))
	_rating_box.set_meta("final_border", Colors.for_rating_dark(rg.rating))
	# Контент — число + «/100».
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_1)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_rating_number_label = Label.new()
	_rating_number_label.text = "%d" % rg.rating
	_rating_number_label.theme_type_variation = "h1"
	_rating_number_label.add_theme_color_override("font_color", Colors.for_rating_dark(rg.rating))
	box.add_child(_rating_number_label)
	var slash_lbl := Label.new()
	slash_lbl.text = "/100"
	slash_lbl.theme_type_variation = "small"
	slash_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	slash_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	box.add_child(slash_lbl)
	_rating_box.add_child(box)
	# Старт reveal'а: scale 0.7, alpha 0.
	_rating_box.modulate.a = 0.0
	_rating_box.scale = Vector2(0.7, 0.7)
	_rating_box.pivot_offset = Vector2(80, 36)
	wrap.add_child(_rating_box)
	_content.add_child(wrap)


func _build_sales(rg: ReleasedGame, project: Project) -> void:
	var header := Label.new()
	header.text = "ПРОДАНО"
	header.theme_type_variation = "caps"
	_content.add_child(header)
	# P10-E1: единый источник истины — rg.sales_units (выставлен в ReleaseManager
	# по той же формуле audience * rating_factor * hype_mult). Tooltip миниатюры
	# и release modal читают одно и то же число. Fallback на старую формулу если
	# sales_units не выставлен (legacy save).
	if rg.sales_units > 0:
		_final_sales_units = rg.sales_units
	else:
		var sales_dict: Dictionary = SalesManager.breakdown(project, rg.rating)
		var audience: float = float(sales_dict.get("audience", 0.0))
		var rating_factor: float = float(sales_dict.get("rating_factor", 0.0))
		var hype_mult: float = float(sales_dict.get("hype_mult", 1.0))
		var units_raw: float = audience * rating_factor * hype_mult
		_final_sales_units = int(roundf(units_raw))
		if _final_sales_units < 0:
			_final_sales_units = 0
	_final_revenue = int(roundf(rg.revenue))
	# Label копий.
	_sales_units_label = Label.new()
	_sales_units_label.text = "≈ 0 копий"
	_sales_units_label.theme_type_variation = "h2"
	_sales_units_label.add_theme_color_override("font_color", Colors.INK)
	_content.add_child(_sales_units_label)
	# Label revenue.
	_sales_revenue_label = Label.new()
	_sales_revenue_label.text = "Доход: $ 0"
	_sales_revenue_label.theme_type_variation = "h3"
	_sales_revenue_label.add_theme_color_override("font_color", Colors.MUSTARD_2)
	_content.add_child(_sales_revenue_label)


func _build_effects(effects: Dictionary) -> void:
	var header := Label.new()
	header.text = "ЭФФЕКТ НА СТУДИЮ"
	header.theme_type_variation = "caps"
	_content.add_child(header)
	var rows: Array = [
		{"label": "Репутация", "delta": float(effects.get("rep_delta", 0.0)), "color": Colors.VIOLET, "note": ""},
		{"label": "Фанбаза",   "delta": float(effects.get("fan_delta", 0.0)), "color": Colors.LIME, "note": ""},
		{"label": "Хайп",      "delta": -float(effects.get("hype_at_release", 0.0)), "color": Colors.MAGENTA, "note": "сброшен"},
		{"label": "Престиж",   "delta": float(effects.get("prestige_delta", 0)), "color": Colors.MUSTARD, "note": ""},
	]
	for r in rows:
		var row := _make_effect_row(r)
		row.modulate.a = 0.0
		_content.add_child(row)
		_effect_rows.append(row)
		_final_effect_deltas.append(r)


func _make_effect_row(data: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	# Точка цвета.
	var dot := ColorRect.new()
	dot.color = Color(data.get("color", Colors.INK))
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	# Имя.
	var name_lbl := Label.new()
	name_lbl.text = String(data.get("label", "?"))
	name_lbl.theme_type_variation = "body"
	name_lbl.add_theme_color_override("font_color", Colors.INK)
	name_lbl.custom_minimum_size = Vector2(120, 0)
	row.add_child(name_lbl)
	# Дельта.
	var delta: float = float(data.get("delta", 0.0))
	var delta_lbl := Label.new()
	if absf(delta) < 0.5:
		delta_lbl.text = "—"
		delta_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	else:
		var sign_prefix: String = "+" if delta > 0.0 else "−"
		var abs_val: int = int(roundf(absf(delta)))
		delta_lbl.text = "%s%d" % [sign_prefix, abs_val]
		var color_pos: bool = delta > 0.0
		delta_lbl.add_theme_color_override("font_color", Colors.LIME_2 if color_pos else Colors.MAGENTA_2)
	delta_lbl.theme_type_variation = "h3"
	delta_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(delta_lbl)
	# Note (если есть).
	var note_text: String = String(data.get("note", ""))
	if not note_text.is_empty():
		var note_lbl := Label.new()
		note_lbl.text = "(%s)" % note_text
		note_lbl.theme_type_variation = "small"
		note_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		row.add_child(note_lbl)
	# Сохраняем delta_lbl чтобы tween'ить число от 0 до final.
	row.set_meta("delta_label", delta_lbl)
	row.set_meta("final_delta", delta)
	return row


func _build_close_button() -> void:
	# P9 Задача 6: ESC-hint в левом углу row, кнопка «Дальше» — в правом.
	# Хинт видим с момента pop-in модала (modulate.a = 0.7 — шёпот, не реклама).
	# После ESC reveal обнулится, но hint остаётся — оба символа доступа сосуществуют.
	var row := HBoxContainer.new()
	var esc_hint := Label.new()
	esc_hint.text = "ESC — пропустить анимацию"
	esc_hint.theme_type_variation = "xs"
	esc_hint.add_theme_color_override("font_color", Colors.INK_SOFT)
	esc_hint.modulate.a = 0.7  # ненавязчивый — не отвлекает от рейтинга
	row.add_child(esc_hint)
	# Spacer — отталкивает кнопку «Дальше» вправо.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_close_button = Button.new()
	_close_button.text = "Дальше →"
	_close_button.custom_minimum_size = Vector2(140, 0)
	_close_button.modulate.a = 0.0  # появляется только в конце reveal'а
	_close_button.pressed.connect(_on_close_pressed)
	row.add_child(_close_button)
	_content.add_child(row)


# --- Animation ---------------------------------------------------------------

# Получить screen-центр модала (для bills animation в phase_0_ui).
# Должен быть вызван ДО queue_free().
func get_modal_center() -> Vector2:
	if _card == null or not is_instance_valid(_card):
		return Vector2.ZERO
	return _card.global_position + _card.size / 2.0


# Pop-in + запуск sequenced reveal.
func appear() -> void:
	# Card pop-in.
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	_card.pivot_offset = _card.size / 2.0
	var tw_pop := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_pop.tween_property(_card, "modulate:a", 1.0, POP_IN_DURATION)
	tw_pop.parallel().tween_property(_card, "scale", Vector2.ONE, POP_IN_DURATION)
	_reveal_tweens.append(tw_pop)
	# Scrim fade.
	_scrim.modulate.a = 0.0
	var tw_scrim := create_tween()
	tw_scrim.tween_property(_scrim, "modulate:a", 1.0, Spacing.MOTION_BASE)
	_reveal_tweens.append(tw_scrim)
	# Запускаем reveal-секвенцию (independent tweens с delays).
	_animate_critics()
	_animate_rating_box()
	_animate_sales()
	_animate_effects()
	_animate_close_button()


func _animate_critics() -> void:
	for i in _critic_rows.size():
		var row: Control = _critic_rows[i]
		var delay: float = CRITICS_START + float(i) * CRITIC_DELAY_STEP
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(row, "modulate:a", 1.0, CRITIC_FADE_DURATION)
		_reveal_tweens.append(tw)


func _animate_rating_box() -> void:
	if _rating_box == null:
		return
	var sb: StyleBoxFlat = _rating_box.get_meta("stylebox")
	var final_bg: Color = _rating_box.get_meta("final_bg")
	var final_border: Color = _rating_box.get_meta("final_border")
	# Fade + scale.
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(CRITICS_START)
	tw.chain().tween_property(_rating_box, "modulate:a", 1.0, RATING_BOX_DURATION)
	tw.parallel().tween_property(_rating_box, "scale", Vector2.ONE, RATING_BOX_DURATION)
	_reveal_tweens.append(tw)
	# Цвет фона + border tween.
	var tw_bg := create_tween().set_parallel(true)
	tw_bg.tween_interval(CRITICS_START)
	tw_bg.chain().tween_property(sb, "bg_color", final_bg, RATING_BOX_DURATION)
	tw_bg.parallel().tween_property(sb, "border_color", final_border, RATING_BOX_DURATION)
	_reveal_tweens.append(tw_bg)


func _animate_sales() -> void:
	if _sales_units_label == null or _sales_revenue_label == null:
		return
	# Tween_method на число копий.
	var tw_units := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw_units.tween_interval(SALES_START)
	tw_units.tween_method(_set_sales_units_text, 0, _final_sales_units, SALES_DURATION)
	_reveal_tweens.append(tw_units)
	# Tween_method на revenue.
	var tw_rev := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw_rev.tween_interval(SALES_START)
	tw_rev.tween_method(_set_sales_revenue_text, 0, _final_revenue, SALES_DURATION)
	_reveal_tweens.append(tw_rev)


func _set_sales_units_text(value: int) -> void:
	if _sales_units_label == null or not is_instance_valid(_sales_units_label):
		return
	_sales_units_label.text = "≈ %s копий" % _group_thousands(value)


func _set_sales_revenue_text(value: int) -> void:
	if _sales_revenue_label == null or not is_instance_valid(_sales_revenue_label):
		return
	_sales_revenue_label.text = "Доход: $ %s" % _group_thousands(value)


func _animate_effects() -> void:
	for i in _effect_rows.size():
		var row: Control = _effect_rows[i]
		var delay: float = EFFECTS_START + float(i) * EFFECT_DELAY_STEP
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(row, "modulate:a", 1.0, EFFECT_FADE_DURATION)
		_reveal_tweens.append(tw)


func _animate_close_button() -> void:
	if _close_button == null:
		return
	var tw := create_tween()
	tw.tween_interval(CLOSE_BTN_START)
	tw.tween_property(_close_button, "modulate:a", 1.0, CLOSE_BTN_FADE)
	_reveal_tweens.append(tw)


# Skip animation — все tween'ы kill(), всё ставим на final state.
# Вызывается из _input при ESC. Модал НЕ закрывается, только ускоряется reveal.
func _skip_reveal() -> void:
	if _skipped:
		return
	_skipped = true
	for tw in _reveal_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_reveal_tweens.clear()
	# Card — финальное состояние.
	if _card != null:
		_card.modulate.a = 1.0
		_card.scale = Vector2.ONE
	if _scrim != null:
		_scrim.modulate.a = 1.0
	# Critics — все visible.
	for row in _critic_rows:
		if is_instance_valid(row):
			row.modulate.a = 1.0
	# Rating box — final scale + color.
	if _rating_box != null and is_instance_valid(_rating_box):
		_rating_box.modulate.a = 1.0
		_rating_box.scale = Vector2.ONE
		var sb: StyleBoxFlat = _rating_box.get_meta("stylebox")
		if sb != null:
			sb.bg_color = _rating_box.get_meta("final_bg")
			sb.border_color = _rating_box.get_meta("final_border")
	# Sales — final значения.
	_set_sales_units_text(_final_sales_units)
	_set_sales_revenue_text(_final_revenue)
	# Effects — все visible.
	for row in _effect_rows:
		if is_instance_valid(row):
			row.modulate.a = 1.0
	# Close button — visible (теперь можно закрывать).
	if _close_button != null and is_instance_valid(_close_button):
		_close_button.modulate.a = 1.0


# Input — ESC скипает анимацию, НЕ закрывает модал.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			_skip_reveal()
			get_viewport().set_input_as_handled()


func _on_close_pressed() -> void:
	_dismiss()


func _dismiss() -> void:
	# Fade-out + emit dismissed.
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, FADE_OUT_DURATION)
	tw.parallel().tween_property(_card, "scale", Vector2(0.94, 0.94), FADE_OUT_DURATION)
	tw.tween_callback(func():
		# P5: после fade — снимаем pause counter, emit dismissed.
		if _ready_done:
			TimeManager.pop_modal_pause()
			_ready_done = false  # защита от double-pop
		dismissed.emit()
		queue_free())


# Защитный pop modal pause если node free'ится до dismiss (например parent_free).
func _exit_tree() -> void:
	if _ready_done:
		TimeManager.pop_modal_pause()
		_ready_done = false


# --- Helpers -----------------------------------------------------------------

static func _group_thousands(amount: int) -> String:
	var raw: String = str(absi(amount))
	var out: String = ""
	var i: int = raw.length() - 1
	var counter: int = 0
	while i >= 0:
		out = raw[i] + out
		counter += 1
		i -= 1
		if counter % 3 == 0 and i >= 0:
			out = " " + out
	if amount < 0:
		out = "−" + out
	return out
