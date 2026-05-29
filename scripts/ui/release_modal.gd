class_name ReleaseModal
extends ModalBase

# P5 Артдир — Задача 1. Релиз-секвенция «газета».
# Проход 2 / Этап 4 (P2-S4) — газетный treatment: kicker-strip, sales sparkline,
# stat-cards 2×2 для эффектов, tooltips критиков с quote+archetype.
# Полноэкранный модал 720×640, paper-эстетика, секции с поэтапным reveal'ом:
#   t=0.00   pop-in card (TRANS_BACK, scale 0.92→1.0 + alpha 0→1)
#   t=0.50   kicker strip + mustard rule (caps «РЕЛИЗ» + meta)
#   t=0.70   press rows fade-in последовательно (4 × 0.35с = 1.40с до t=2.10)
#   t=1.00   rating box appear (scale 0.7→1.0 + colour fade, 0.60с)
#   t=1.00   sales sparkline — бары pop-in один за другим параллельно (12 × 0.08с)
#   t=1.30   sales counter — tween_method от 0 до итога за 1.20с
#   t=2.00   effects cards pop-in 2×2 grid (4 × 0.35с = 1.40с до t=3.40)
#   t=3.40   «Дальше →» fade-in (раньше нажать нельзя — кнопка невидима)
# ESC = skip animation (force complete all tweens). Проход 4 / Этап 1:
# второе нажатие ESC — закрывает модал (через ModalBase _handle_escape).
# Scrim-click тоже закрывает (после reveal-секвенции — игрок готов идти дальше).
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

const MODAL_W: float = 720.0
const MODAL_H: float = 640.0  # P2-S4: подняли с 540 для kicker-strip + sparkline + effects-grid
const SCRIM_ALPHA: float = 0.5  # плотнее чем event_modal (0.4) — событие масштабнее

# P2-S4 Артдир: синтетическая release-curve продаж за 12 недель.
# Форма «pop → peak → длинный tail» типичная для релизов 80-х/90-х.
# Это НЕ реальная weekly_breakdown (её в SalesManager нет) — это иллюстрация.
# Если в Phase 2 появится реальная weekly_sales history — заменим, signature
# `_build_sales_sparkline(rg, project)` future-proof.
const RELEASE_CURVE: Array[float] = [0.40, 0.85, 1.00, 0.78, 0.55, 0.40, 0.30, 0.22, 0.16, 0.12, 0.09, 0.06]
const SPARKLINE_BARS: int = 12
const SPARKLINE_BAR_WIDTH: float = 28.0
const SPARKLINE_BAR_GAP: float = 4.0
const SPARKLINE_MAX_HEIGHT: float = 36.0  # P2-S4: компактнее, чтобы modal 640px влезал в 720 viewport

# Тайминги reveal-секвенции (P2-S4 — расширены до 3.4с).
const POP_IN_DURATION: float = 0.42         # MOTION_SLOW
const KICKER_START: float = 0.50
const KICKER_FADE_DURATION: float = 0.35
const CRITIC_FADE_DURATION: float = 0.35
const CRITIC_DELAY_STEP: float = 0.35
const CRITICS_START: float = 0.70
const RATING_BOX_DURATION: float = 0.60
const RATING_START: float = 1.00
const SALES_DURATION: float = 1.20  # P2-S4: ускорили с 1.50 — sparkline уже занимает внимание
const SALES_START: float = 1.30
const SPARKLINE_START: float = 1.00
const SPARKLINE_BAR_DURATION: float = 0.20
const SPARKLINE_BAR_DELAY_STEP: float = 0.06
const EFFECT_FADE_DURATION: float = 0.35
const EFFECT_DELAY_STEP: float = 0.35
const EFFECTS_START: float = 2.00
const CLOSE_BTN_START: float = 3.40
const CLOSE_BTN_FADE: float = 0.40
const FADE_OUT_DURATION: float = 0.30

var _scrim: ColorRect
var _card: PanelContainer
var _content: VBoxContainer
var _kicker_strip: Control  # P2-S4: газетный kicker — caps «РЕЛИЗ» + meta + mustard rule
var _critic_rows: Array[Control] = []
var _rating_box: PanelContainer
var _rating_number_label: Label
var _sales_units_label: Label
var _sales_revenue_label: Label
var _sparkline_bars: Array[ColorRect] = []  # P2-S4: 12 баров sales-curve
var _effect_cards: Array[Control] = []  # P2-S4: 4 stat-card вместо HBox-rows
var _close_button: Button
# Tween'ы reveal'а — храним чтобы убить при skip.
var _reveal_tweens: Array[Tween] = []
# Финальные значения для skip — нужно проставить если игрок скипнул.
var _final_sales_units: int = 0
var _final_revenue: int = 0
var _final_effect_deltas: Array = []  # parallel _effect_cards: список Dictionary с delta/note
var _skipped: bool = false
var _ready_done: bool = false

# Pass 22 / A3 — platform section state (populated in populate()).
var _platform_section: Control = null  # outer container for the platforms block
var _pending_added_platform: String = ""  # platform id chosen via "add platform" picker
var _ship_now_checkbox: CheckBox = null   # ship-now-port-later toggle
var _port_info_label: Label = null        # "delay +N weeks, cost −$X" info row
var _add_platform_btn: Button = null      # "Add another platform" trigger
var _project_ref: Project = null          # kept for port math at confirm time


func _ready() -> void:
	super._ready()  # mouse_filter + theme inherit
	# Проход 4 / Этап 1: ESC ведёт себя двухтактно — первое нажатие skip, второе close.
	# До первого ESC _escape_arms_close=false → _handle_escape ничего не сделает,
	# но мы перехватим всё в _handle_escape сами.
	_escape_arms_close = false  # начинаем в режиме «reveal не пропущен»
	_attach_full_rect()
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
	# Проход 4 / Этап 1: scrim-click — закрывает модал. Кнопка-листенер ловит клики
	# поверх scrim'а; reveal-tween самого scrim'а её не задевает.
	_install_scrim_click(_scrim)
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
	# P2-S4: SPACE_2 (8px) вместо SPACE_3 — modal плотнее, помещается в 640.
	_content.add_theme_constant_override("separation", Spacing.SPACE_2)
	_card.add_child(_content)


# Populate — единственная точка входа. effects содержит {rep_delta, fan_delta,
# hype_at_release, prestige_delta}.
# P2-S4: убрали HSeparator-дивайдеры между секциями — mustard rule под caps
# уже разделяет отделы по-газетному. Двойной разделитель распирал modal за 640.
func populate(rg: ReleasedGame, project: Project, effects: Dictionary) -> void:
	# Очищаем content на случай повторного populate.
	for child in _content.get_children():
		child.queue_free()
	_critic_rows.clear()
	_effect_cards.clear()
	_sparkline_bars.clear()
	_final_effect_deltas.clear()
	_platform_section = null
	_pending_added_platform = ""
	_ship_now_checkbox = null
	_port_info_label = null
	_add_platform_btn = null
	_project_ref = project
	_kicker_strip = null
	# 1. Kicker strip (caps «РЕЛИЗ» + meta + mustard rule). P2-S4.
	_build_kicker_strip(rg, project)
	# 2. Snapshot row (обложка + meta).
	_build_snapshot(rg, project)
	# 3. Press cover (4 строки критиков + tooltips quote+archetype).
	_build_press_cover(project, rg)
	# 4. Final rating box.
	_build_rating_box(rg)
	# 5. Sales counter + sparkline 12 баров. P2-S4.
	_build_sales(rg, project)
	# 6. Effects 2×2 grid stat-cards. P2-S4.
	_build_effects_grid(effects)
	# 7. Pass 22 / A3 — platforms section (current + add port option).
	_build_platforms_section(rg, project)
	# 8. Close button row.
	_build_close_button()


# --- Build helpers -----------------------------------------------------------

func _make_divider() -> HSeparator:
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 1)
	return sep


# P2-S4: газетный «rule» — тонкая mustard-полоса под caps-заголовком отдела
# («ПРЕССА», «ПРОДАНО», «ЭФФЕКТ»). Воспроизводит верстку отделов газеты.
func _make_section_rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Colors.MUSTARD_2
	rule.custom_minimum_size = Vector2(0, 2)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return rule


# P2-S4: газетный kicker — заголовок выпуска. Caps «РЕЛИЗ» крупно, mustard rule,
# meta-строка «жанр · тема · консоль · нед N · YYYY г.» курсивом мелким INK_SOFT.
# Это контейнер для управления fade-in анимацией (modulate.a 0→1).
func _build_kicker_strip(rg: ReleasedGame, project: Project) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_1)
	box.modulate.a = 0.0  # старт reveal'а
	# Caps title «РЕЛИЗ: «X»». Сам title — h1, к нему mustard rule под спудом.
	var title := Label.new()
	title.text = "РЕЛИЗ: «%s»" % rg.title.to_upper()
	title.theme_type_variation = "h1"
	title.add_theme_color_override("font_color", Colors.INK)
	box.add_child(title)
	# Mustard rule под caps — газетный treatment.
	box.add_child(_make_section_rule())
	# Meta — жанр · тема · консоль · неделя · год. INK_SOFT, small.
	var genre_dict: Dictionary = ContentLoader.get_genre(rg.genre_id)
	var theme_dict: Dictionary = ContentLoader.get_theme(rg.theme_id)
	var console_dict: Dictionary = ContentLoader.get_console(rg.console_id)
	var genre_name: String = String(genre_dict.get("name", rg.genre_id))
	var theme_name: String = String(theme_dict.get("name", rg.theme_id))
	var console_name: String = String(console_dict.get("name", rg.console_id))
	var year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var meta := Label.new()
	meta.text = "%s · %s · %s · нед %d · %d г." % [genre_name, theme_name, console_name, rg.week_released, year]
	meta.theme_type_variation = "small"
	meta.add_theme_color_override("font_color", Colors.INK_SOFT)
	box.add_child(meta)
	_content.add_child(box)
	_kicker_strip = box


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


func _make_cover_placeholder(rg: ReleasedGame, _project: Project) -> Control:
	# Проход 7 / Этап 1 — процедурная обложка GameCover вместо буквенного glyph'а.
	# Размер 96×128 (3:4 бокс-арт пропорция) — газетный модал релиза показывает
	# полноценное «лицо» игры с темой/жанром/эпохой.
	var cover := GameCover.new()
	cover.custom_minimum_size = Vector2(96, 128)
	cover.size = Vector2(96, 128)
	cover.populate(rg.title, rg.genre_id, rg.theme_id, rg.console_id)
	return cover


func _build_press_cover(project: Project, _rg: ReleasedGame) -> void:
	var header := Label.new()
	header.text = "ПРЕССА"
	header.theme_type_variation = "caps"
	_content.add_child(header)
	# P2-S4: mustard rule под caps-заголовком — газетный treatment.
	_content.add_child(_make_section_rule())
	# 4 строки критиков.
	var critics_data: Array = CriticsManager.evaluate(project)
	for c in critics_data:
		var row := _make_critic_row(c, project)
		row.modulate.a = 0.0  # старт reveal'а
		_content.add_child(row)
		_critic_rows.append(row)
	# Проход 4 / Этап 3 (прозрачность): один общий итоговый абзац — «Рейтинг
	# определила сильная команда программистов / слабый дизайн / нейтральный
	# тренд жанра». Связывает оценки 4 критиков с реальными причинами в студии.
	var summary_lbl := Label.new()
	summary_lbl.text = _build_press_summary(project)
	summary_lbl.theme_type_variation = "small"
	summary_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Итог появляется вместе с последней строкой критиков (последний reveal
	# в этой секции). Записываем как critic_row чтобы анимация общая.
	summary_lbl.modulate.a = 0.0
	_content.add_child(summary_lbl)
	_critic_rows.append(summary_lbl)


func _make_critic_row(critic: Dictionary, project: Project) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	# P2-S4: tooltip с цитатой + архетипом критика.
	# evaluate() уже положил оба поля; archetype может быть пустым (data/critics.json
	# отсутствует), quote тоже может — тогда tooltip остаётся пустым и Godot его
	# не показывает. Не падает ни на одной комбинации.
	var critic_name: String = String(critic.get("name", "?"))
	var quote_text: String = String(critic.get("quote", ""))
	var archetype: String = String(critic.get("archetype", ""))
	var tooltip_lines: Array[String] = []
	if quote_text != "":
		tooltip_lines.append(quote_text)
	if archetype != "":
		tooltip_lines.append("— %s (%s)" % [critic_name, archetype])
	if not tooltip_lines.is_empty():
		row.tooltip_text = "\n\n".join(tooltip_lines)
		row.mouse_filter = Control.MOUSE_FILTER_STOP  # row должен ловить hover для tooltip
	# Аватар критика 48×48. Читаем icon из data/critics.json через ContentLoader.
	# Fallback: ColorRect с первой буквой имени если icon пуст или файл не найден.
	var critic_id: String = String(critic.get("id", ""))
	var critic_data: Dictionary = ContentLoader.get_critic(critic_id)
	var icon_path: String = String(critic_data.get("icon", ""))
	var avatar_container := Control.new()
	avatar_container.custom_minimum_size = Vector2(48, 48)
	avatar_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# PNG-портреты Antigravity не импортированы Godot (нет .import файлов),
	# поэтому ResourceLoader.load() не найдёт их. Загружаем через Image.load_from_file()
	# с абсолютным путём (ProjectSettings.globalize_path переводит res:// → абс. путь).
	var loaded_texture: Texture2D = null
	if icon_path != "":
		var abs_path: String = ProjectSettings.globalize_path(icon_path)
		var img := Image.new()
		var err: Error = img.load(abs_path)
		if err == OK:
			loaded_texture = ImageTexture.create_from_image(img)
	if loaded_texture != null:
		var tex: TextureRect = TextureRect.new()
		tex.custom_minimum_size = Vector2(48, 48)
		tex.size = Vector2(48, 48)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.texture = loaded_texture
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		avatar_container.add_child(tex)
	else:
		# Fallback: цветной квадрат с первой буквой имени (icon пуст или файл не найден).
		var bg := ColorRect.new()
		bg.custom_minimum_size = Vector2(48, 48)
		bg.size = Vector2(48, 48)
		bg.color = Colors.PAPER_2
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var lbl := Label.new()
		lbl.text = critic_name.substr(0, 1).to_upper() if critic_name.length() > 0 else "?"
		lbl.theme_type_variation = "h2"
		lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		avatar_container.add_child(bg)
		avatar_container.add_child(lbl)
	row.add_child(avatar_container)
	# Имя.
	var name_lbl := Label.new()
	name_lbl.text = critic_name
	name_lbl.theme_type_variation = "body"
	name_lbl.add_theme_color_override("font_color", Colors.INK)
	name_lbl.custom_minimum_size = Vector2(120, 0)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_PASS  # пропускаем hover на row
	row.add_child(name_lbl)
	# Score.
	var score: int = int(critic.get("score", 0))
	var score_lbl := Label.new()
	score_lbl.text = "%d/100" % score
	score_lbl.theme_type_variation = "h3"
	score_lbl.add_theme_color_override("font_color", Colors.for_rating_dark(score))
	score_lbl.custom_minimum_size = Vector2(90, 0)
	score_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(score_lbl)
	# Проход 4 / Этап 3 (прозрачность): hint-строка — «коротко за что». Раньше
	# было только «(любит экшн)» / «(не любит экшн)». Теперь — конкретный фактор
	# (доминанта по quality стадий проекта × tone критика). Источник истины —
	# data/critics.json factor_blurbs. In-code fallback ниже на случай отсутствия.
	var hint_text: String = _build_critic_blurb(critic, project, score)
	var hint_lbl := Label.new()
	hint_lbl.text = hint_text
	hint_lbl.theme_type_variation = "small"
	hint_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(hint_lbl)
	return row


# Проход 4 / Этап 3 (прозрачность): короткое «за что» для строки критика.
# Логика:
#   • Сильно положительный/отрицательный genre_bias критика к жанру (>1.10 / <0.90):
#     возвращаем genre_love / genre_dislike (отношение перевешивает фактор).
#   • Иначе ищем стадию-фактор: при score >= 60 это самая сильная стадия проекта
#     (max quality) → «отметил/похвалил X». При score < 50 — самая слабая стадия
#     (min quality) → «холодно встретил/поморщился от X». Между 50..60 — neutral.
# Источник blurb'ов — data/critics.json factor_blurbs. Если массив отсутствует
# (старая critics.json или нет файла) — in-code fallback: общая фраза без цвета.
# data-driven подмена при появлении полного pool в Phase 2.
func _build_critic_blurb(critic: Dictionary, project: Project, score: int) -> String:
	if project == null:
		return ""
	var critic_id: String = String(critic.get("id", ""))
	var critic_data: Dictionary = ContentLoader.get_critic(critic_id)
	var factor_blurbs: Dictionary = critic_data.get("factor_blurbs", {})
	var genre_name_lc: String = String(ContentLoader.get_genre(project.genre_id).get("name", project.genre_id)).to_lower()
	# 1. Отношение к жанру — самый сильный сигнал.
	var bias: float = float(critic.get("genre_bias", 1.0))
	if bias >= 1.10:
		var raw_love: String = String(factor_blurbs.get("genre_love", ""))
		if raw_love != "":
			return "— %s" % raw_love.replace("{genre}", genre_name_lc)
		return "— любит %s" % genre_name_lc
	if bias <= 0.90:
		var raw_dislike: String = String(factor_blurbs.get("genre_dislike", ""))
		if raw_dislike != "":
			return "— %s" % raw_dislike.replace("{genre}", genre_name_lc)
		return "— не любит %s" % genre_name_lc
	# 2. Фактор по стадии проекта — самая сильная (при score≥60) или самая слабая (при score<50).
	var key: String = ""
	if score >= 60:
		var top_stage: String = _project_top_quality_stage(project)
		if top_stage != "":
			key = "praise_%s" % top_stage
	elif score < 50:
		var weak_stage: String = _project_weak_quality_stage(project)
		if weak_stage != "":
			key = "dismiss_%s" % weak_stage
	else:
		key = "neutral"
	if key != "":
		var raw: String = String(factor_blurbs.get(key, ""))
		if raw != "":
			return "— %s" % raw.replace("{genre}", genre_name_lc)
	# Fallback (no factor_blurbs): просто отношение к жанру или пусто.
	if bias > 1.05:
		return "— любит %s" % genre_name_lc
	if bias < 0.95:
		return "— не любит %s" % genre_name_lc
	return ""


# Стадия с максимальным накопленным качеством — «что вышло крепко».
func _project_top_quality_stage(project: Project) -> String:
	var best: String = ""
	var best_v: float = -1.0
	for stage in Project.STAGES:
		var q: float = float(project.quality.get(stage, 0.0))
		if q > best_v:
			best_v = q
			best = stage
	return best


# Стадия с минимальным накопленным качеством — «слабое место».
func _project_weak_quality_stage(project: Project) -> String:
	var worst: String = ""
	var worst_v: float = INF
	for stage in Project.STAGES:
		var q: float = float(project.quality.get(stage, 0.0))
		if q < worst_v:
			worst_v = q
			worst = stage
	return worst


# Проход 4 / Этап 3 (прозрачность): итог пресс-блока — словесная связка
# «Рейтинг определила сильная команда программистов / слабый дизайн / нейтральный
# тренд жанра». 3 факторные точки одной фразой. Без чисел.
func _build_press_summary(project: Project) -> String:
	if project == null:
		return ""
	# 1. Какая стадия проекта вытянула / подвела — по quality.
	var top: String = _project_top_quality_stage(project)
	var weak: String = _project_weak_quality_stage(project)
	# 2. Тренд платформы под жанр.
	var console_data: Dictionary = ContentLoader.get_console(project.console_id)
	var console_bias_map: Dictionary = console_data.get("genre_bias", {})
	var console_bias: float = float(console_bias_map.get(project.genre_id, 1.0))
	var market_phrase: String = ""
	if console_bias >= 1.10:
		market_phrase = "тренд платформы — в плюс"
	elif console_bias < 0.95:
		market_phrase = "тренд платформы — в минус"
	else:
		market_phrase = "тренд платформы нейтрален"
	# Собираем итог.
	const STAGE_LABEL_LC: Dictionary = {
		"design": "дизайн", "code": "программа", "art": "арт", "sound": "звук",
	}
	var top_l: String = String(STAGE_LABEL_LC.get(top, top))
	var weak_l: String = String(STAGE_LABEL_LC.get(weak, weak))
	# Если top == weak (все стадии равны или проект пуст) — без сильных-слабых.
	if top == weak:
		return "Рейтинг сложился из ровной работы команды; %s." % market_phrase
	return "Рейтинг вытянул %s; %s подвёл; %s." % [top_l, weak_l, market_phrase]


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
	# P2-S4: mustard rule под caps — газетный treatment.
	_content.add_child(_make_section_rule())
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
	# Top-row: только «≈ N копий» — итоговый доход убран (#18: продажи отвязаны от момента релиза).
	# Revenue label создаём but hidden — чтобы _animate_sales / _skip_reveal не падали.
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", Spacing.SPACE_4)
	# Label копий + «Игра вышла, продажи стартовали».
	_sales_units_label = Label.new()
	_sales_units_label.text = "≈ 0 копий"
	_sales_units_label.theme_type_variation = "h2"
	_sales_units_label.add_theme_color_override("font_color", Colors.INK)
	_sales_units_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_sales_units_label)
	# Revenue label — скрыт (#18). Сохраняем ссылку для совместимости с animate/skip.
	_sales_revenue_label = Label.new()
	_sales_revenue_label.visible = false
	top_row.add_child(_sales_revenue_label)
	_content.add_child(top_row)
	# Подпись-статус релиза вместо sparkline.
	var launched_lbl := Label.new()
	launched_lbl.text = "Игра вышла — продажи стартовали"
	launched_lbl.theme_type_variation = "small"
	launched_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	_content.add_child(launched_lbl)
	# Sparkline убрана (#18): _build_sales_sparkline(rg) не вызывается.
	# _sparkline_bars остаётся пустым — animate/skip итерируют по нему без проблем.


# P2-S4: спарклайн продаж — 12 баров через ColorRect, без _draw().
# Высоты — RELEASE_CURVE × SPARKLINE_MAX_HEIGHT. Цвет — по итоговому rating
# (тот же что у rating box → визуальная связь). Бары начинают невидимыми и
# pop-in'ятся в _animate_sparkline_bars(). Подписи под линией: «1-я нед» / «12-я нед».
func _build_sales_sparkline(rg: ReleasedGame) -> void:
	var bar_color: Color = Colors.for_rating_dark(rg.rating)
	var holder := VBoxContainer.new()
	holder.add_theme_constant_override("separation", Spacing.SPACE_1)
	# Контейнер баров — HBoxContainer фиксированной высоты.
	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", int(SPARKLINE_BAR_GAP))
	bars_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	bars_row.custom_minimum_size = Vector2(0, SPARKLINE_MAX_HEIGHT)
	# Контейнер-обёртка нужен чтобы каждый бар имел свой fixed-height anchor.
	# Используем нижнее выравнивание чтобы бары росли снизу вверх.
	bars_row.size_flags_vertical = Control.SIZE_SHRINK_END
	for i in SPARKLINE_BARS:
		var raw: float = RELEASE_CURVE[i] if i < RELEASE_CURVE.size() else 0.05
		var bar_height: float = max(2.0, raw * SPARKLINE_MAX_HEIGHT)
		# Wrapper нужен чтобы прижать ColorRect к низу (имитация bottom-anchored bar).
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(SPARKLINE_BAR_WIDTH, SPARKLINE_MAX_HEIGHT)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bar := ColorRect.new()
		bar.color = bar_color
		bar.custom_minimum_size = Vector2(SPARKLINE_BAR_WIDTH, bar_height)
		bar.size = Vector2(SPARKLINE_BAR_WIDTH, bar_height)
		bar.position = Vector2(0, SPARKLINE_MAX_HEIGHT - bar_height)
		# Pivot снизу — pop-in scaleY 0→1 будет «вырастать снизу».
		bar.pivot_offset = Vector2(SPARKLINE_BAR_WIDTH * 0.5, bar_height)
		bar.scale = Vector2(1.0, 0.0)
		bar.modulate.a = 0.0
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Сохраняем target height чтобы skip восстановил.
		bar.set_meta("target_height", bar_height)
		slot.add_child(bar)
		bars_row.add_child(slot)
		_sparkline_bars.append(bar)
	holder.add_child(bars_row)
	# Подписи краёв «1-я нед» (LEFT) ... «12-я нед» (RIGHT).
	var caption_row := HBoxContainer.new()
	var left_lbl := Label.new()
	left_lbl.text = "1-я нед"
	left_lbl.theme_type_variation = "xs"
	left_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	caption_row.add_child(left_lbl)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption_row.add_child(spacer)
	var right_lbl := Label.new()
	right_lbl.text = "12-я нед"
	right_lbl.theme_type_variation = "xs"
	right_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	caption_row.add_child(right_lbl)
	holder.add_child(caption_row)
	_content.add_child(holder)


# P2-S4: GridContainer 2×2 stat-cards вместо HBox-rows. Эффект релиза — главный
# приз, его надо показывать «крупно как трофеи». Каждая card: paper-2 bg, INK
# border 1.5px, R_SM corners, h1 delta + caps подпись. API populate не меняется —
# effects: Dictionary с rep_delta / fan_delta / hype_at_release / prestige_delta.
func _build_effects_grid(effects: Dictionary) -> void:
	var header := Label.new()
	header.text = "ЭФФЕКТ НА СТУДИЮ"
	header.theme_type_variation = "caps"
	_content.add_child(header)
	# P2-S4: mustard rule под caps — газетный treatment.
	_content.add_child(_make_section_rule())
	var card_data: Array = [
		{"label": "Репутация", "delta": float(effects.get("rep_delta", 0.0)), "note": ""},
		{"label": "Фанбаза",   "delta": float(effects.get("fan_delta", 0.0)), "note": ""},
		{"label": "Хайп",      "delta": -float(effects.get("hype_at_release", 0.0)), "note": "сброс"},
		{"label": "Престиж",   "delta": float(effects.get("prestige_delta", 0)), "note": ""},
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", Spacing.SPACE_3)
	grid.add_theme_constant_override("v_separation", Spacing.SPACE_3)
	for d in card_data:
		var card := _make_effect_card(d)
		card.modulate.a = 0.0  # старт reveal'а
		card.scale = Vector2(0.85, 0.85)
		grid.add_child(card)
		_effect_cards.append(card)
		_final_effect_deltas.append(d)
	_content.add_child(grid)


# P2-S4: одна stat-card 2×2 grid. PanelContainer paper-2 + INK border + R_SM
# corners + content_margin 12px. Inner VBox: h1 delta (large, color по знаку) +
# caps подпись (label + опциональный note в скобках).
func _make_effect_card(data: Dictionary) -> Control:
	var card := PanelContainer.new()
	# P2-S4: высота 68 (а не 86) — modal 640px не должен распирать viewport 720.
	card.custom_minimum_size = Vector2(150, 68)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Stylebox — газетный stat-card: paper-2 bg, INK border, R_SM corners.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = Spacing.R_SM
	sb.corner_radius_top_right = Spacing.R_SM
	sb.corner_radius_bottom_left = Spacing.R_SM
	sb.corner_radius_bottom_right = Spacing.R_SM
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_1  # 4px — компактнее
	sb.content_margin_bottom = Spacing.SPACE_1
	card.add_theme_stylebox_override("panel", sb)
	# Pivot — центр для scale tween.
	card.pivot_offset = Vector2(75, 34)
	# Inner content. separation=0 чтобы h1 + small были плотнее (карточка ниже).
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	# Дельта — крупное h1 число.
	var delta: float = float(data.get("delta", 0.0))
	var delta_lbl := Label.new()
	if absf(delta) < 0.5:
		delta_lbl.text = "—"
		delta_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	else:
		var sign_prefix: String = "+" if delta > 0.0 else "−"
		var abs_val: int = int(roundf(absf(delta)))
		delta_lbl.text = "%s%d" % [sign_prefix, abs_val]
		delta_lbl.add_theme_color_override("font_color", Colors.LIME_2 if delta > 0.0 else Colors.MAGENTA_2)
	delta_lbl.theme_type_variation = "h1"
	delta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(delta_lbl)
	# Caps подпись (label + note в скобках если есть).
	var note: String = String(data.get("note", ""))
	var label_text: String = String(data.get("label", "?"))
	if not note.is_empty():
		label_text = "%s · %s" % [label_text.to_lower(), note]
	else:
		label_text = label_text.to_lower()
	var name_lbl := Label.new()
	name_lbl.text = label_text
	name_lbl.theme_type_variation = "small"
	name_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(name_lbl)
	card.add_child(box)
	return card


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


# Pop-in + запуск sequenced reveal. P2-S4: total 3.4с (был 2.6с).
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
	_animate_kicker()         # t=0.50
	_animate_critics()        # t=0.70..2.10 (4 × 0.35)
	_animate_rating_box()     # t=1.00..1.60
	_animate_sparkline_bars() # t=1.00..1.72 (12 × 0.06 + 0.20)
	_animate_sales()          # t=1.30..2.50
	_animate_effects()        # t=2.00..3.40 (4 × 0.35)
	_animate_close_button()   # t=3.40..3.80


# P2-S4: kicker strip fade-in одним tween'ом.
func _animate_kicker() -> void:
	if _kicker_strip == null or not is_instance_valid(_kicker_strip):
		return
	var tw := create_tween()
	tw.tween_interval(KICKER_START)
	tw.tween_property(_kicker_strip, "modulate:a", 1.0, KICKER_FADE_DURATION)
	_reveal_tweens.append(tw)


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
	tw.tween_interval(RATING_START)
	tw.chain().tween_property(_rating_box, "modulate:a", 1.0, RATING_BOX_DURATION)
	tw.parallel().tween_property(_rating_box, "scale", Vector2.ONE, RATING_BOX_DURATION)
	_reveal_tweens.append(tw)
	# Цвет фона + border tween.
	var tw_bg := create_tween().set_parallel(true)
	tw_bg.tween_interval(RATING_START)
	tw_bg.chain().tween_property(sb, "bg_color", final_bg, RATING_BOX_DURATION)
	tw_bg.parallel().tween_property(sb, "border_color", final_border, RATING_BOX_DURATION)
	_reveal_tweens.append(tw_bg)


# P2-S4: sparkline bars — pop-in один за другим. scaleY 0→1 + alpha 0→1.
# Параллельно с rating box (оба запускаются в SPARKLINE_START=1.00с).
func _animate_sparkline_bars() -> void:
	for i in _sparkline_bars.size():
		var bar: ColorRect = _sparkline_bars[i]
		if not is_instance_valid(bar):
			continue
		var delay: float = SPARKLINE_START + float(i) * SPARKLINE_BAR_DELAY_STEP
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		tw.tween_interval(delay)
		tw.chain().tween_property(bar, "scale", Vector2(1.0, 1.0), SPARKLINE_BAR_DURATION)
		tw.parallel().tween_property(bar, "modulate:a", 1.0, SPARKLINE_BAR_DURATION)
		_reveal_tweens.append(tw)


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


# P2-S4: stat-cards pop-in 2×2 — alpha 0→1 + scale 0.85→1.0 с TRANS_BACK.
func _animate_effects() -> void:
	for i in _effect_cards.size():
		var card: Control = _effect_cards[i]
		if not is_instance_valid(card):
			continue
		var delay: float = EFFECTS_START + float(i) * EFFECT_DELAY_STEP
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_interval(delay)
		tw.chain().tween_property(card, "modulate:a", 1.0, EFFECT_FADE_DURATION)
		tw.parallel().tween_property(card, "scale", Vector2.ONE, EFFECT_FADE_DURATION)
		_reveal_tweens.append(tw)


func _animate_close_button() -> void:
	if _close_button == null:
		return
	var tw := create_tween()
	tw.tween_interval(CLOSE_BTN_START)
	tw.tween_property(_close_button, "modulate:a", 1.0, CLOSE_BTN_FADE)
	_reveal_tweens.append(tw)
	# Pass 22 / A3: platform section appears together with the close button.
	if _platform_section != null and is_instance_valid(_platform_section):
		var tw_plat := create_tween()
		tw_plat.tween_interval(CLOSE_BTN_START)
		tw_plat.tween_property(_platform_section, "modulate:a", 1.0, CLOSE_BTN_FADE)
		_reveal_tweens.append(tw_plat)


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
	# P2-S4: kicker strip — visible.
	if _kicker_strip != null and is_instance_valid(_kicker_strip):
		_kicker_strip.modulate.a = 1.0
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
	# P2-S4: sparkline bars — final scale + alpha.
	for bar in _sparkline_bars:
		if is_instance_valid(bar):
			bar.scale = Vector2.ONE
			bar.modulate.a = 1.0
	# Sales — final значения.
	_set_sales_units_text(_final_sales_units)
	_set_sales_revenue_text(_final_revenue)
	# P2-S4: effects cards — final scale + alpha.
	for card in _effect_cards:
		if is_instance_valid(card):
			card.modulate.a = 1.0
			card.scale = Vector2.ONE
	# Close button — visible (теперь можно закрывать).
	if _close_button != null and is_instance_valid(_close_button):
		_close_button.modulate.a = 1.0
	# Platform section — reveal together with the close button.
	if _platform_section != null and is_instance_valid(_platform_section):
		_platform_section.modulate.a = 1.0


# --- Pass 22 / A3: Platform section ---------------------------------------

# Build the "ПЛАТФОРМЫ" block:
#   - list of platforms already selected for this release
#   - "Add another platform" button → inline picker row
#   - ship-now-port-later checkbox (visible after adding a platform)
#   - port info label showing "+N weeks, −$X"
func _build_platforms_section(rg: ReleasedGame, project: Project) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_2)
	box.modulate.a = 0.0  # revealed together with close button
	var header := Label.new()
	header.text = "ПЛАТФОРМЫ"
	header.theme_type_variation = "caps"
	box.add_child(header)
	box.add_child(_make_section_rule())
	# List current platforms.
	var platforms: Array = []
	if project != null and not project.selected_platforms.is_empty():
		platforms = project.selected_platforms
	elif rg != null and rg.console_id != "":
		platforms = [rg.console_id]
	var tags_row := HBoxContainer.new()
	tags_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	for pid in platforms:
		var tag := _make_platform_tag(String(pid))
		tags_row.add_child(tag)
	# Exclusive badge.
	var is_excl: bool = (project != null and project.is_exclusive) or (platforms.size() == 1)
	if is_excl:
		var badge := Label.new()
		badge.text = "Эксклюзив"
		badge.theme_type_variation = "small"
		badge.add_theme_color_override("font_color", Colors.MUSTARD_2)
		tags_row.add_child(badge)
	box.add_child(tags_row)
	# "Add platform" button — only show if there are platforms available that are
	# not yet in the list (and we are pre-release, not re-inspecting a shipped game).
	var current_era_id: String = String(EraManager.current_era().get("id", ""))
	var available: Array = _extra_platforms_for_era(current_era_id, platforms)
	if not available.is_empty():
		_add_platform_btn = Button.new()
		_add_platform_btn.text = "Добавить платформу..."
		_add_platform_btn.custom_minimum_size = Vector2(200, 0)
		_add_platform_btn.pressed.connect(_on_add_platform_pressed.bind(available, project))
		box.add_child(_add_platform_btn)
	# Port info row — hidden until user picks an extra platform.
	_port_info_label = Label.new()
	_port_info_label.theme_type_variation = "small"
	_port_info_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_port_info_label.visible = false
	box.add_child(_port_info_label)
	# ship-now-port-later checkbox — hidden until user picks an extra platform.
	_ship_now_checkbox = CheckBox.new()
	_ship_now_checkbox.text = "Выпустить сейчас, порт выйдет позже"
	_ship_now_checkbox.theme_type_variation = "body"
	_ship_now_checkbox.visible = false
	box.add_child(_ship_now_checkbox)
	_content.add_child(box)
	_platform_section = box


# Build a small label-tag for a platform id showing name + royalty %.
func _make_platform_tag(platform_id: String) -> Control:
	var tag := Label.new()
	var pname: String
	var royalty: int
	if PlatformsManager.is_own_console(platform_id):
		pname = GameState.get("own_console_name") if GameState.get("own_console_name") else "Ваша консоль"
		royalty = 0
	else:
		var p: Dictionary = PlatformsManager.get_platform(platform_id)
		pname = String(p.get("name", platform_id))
		royalty = int(p.get("royalty_pct", 0))
	var royalty_str: String = "0% (своя)" if royalty == 0 else "%d%% роялти" % royalty
	tag.text = "%s · %s" % [pname, royalty_str]
	tag.theme_type_variation = "body"
	tag.add_theme_color_override("font_color", Colors.INK)
	return tag


# Platforms from the current era that are NOT already in the project's list.
# Also appends own_console if GameState.has_own_console and not already present.
func _extra_platforms_for_era(era_id: String, already_selected: Array) -> Array:
	var out: Array = []
	for p in PlatformsManager.available_platforms_for_era(era_id):
		var pid: String = String(p.get("id", ""))
		if pid != "" and not already_selected.has(pid):
			out.append(p)
	if GameState.get("has_own_console") and not already_selected.has(PlatformsManager.OWN_CONSOLE_ID):
		out.append({
			"id": PlatformsManager.OWN_CONSOLE_ID,
			"name": GameState.get("own_console_name") if GameState.get("own_console_name") else "Ваша консоль",
			"royalty_pct": 0,
			"form_factor": "home",
			"base_audience_share": 0.35,
		})
	return out


# Called when the player clicks "Add platform". Shows an inline OptionButton
# picker replacing the button, then updates the port-info and ship-now rows.
func _on_add_platform_pressed(available: Array, project: Project) -> void:
	if _add_platform_btn == null or not is_instance_valid(_add_platform_btn):
		return
	# Replace the button with an OptionButton picker.
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(240, 0)
	for p in available:
		var pid: String = String(p.get("id", ""))
		var pname: String = String(p.get("name", pid))
		var royalty: int = int(p.get("royalty_pct", 0))
		var label: String = pname + (" · 0% (своя)" if royalty == 0 else " · %d%% роялти" % royalty)
		picker.add_item(label)
		picker.set_item_metadata(picker.item_count - 1, pid)
	var parent_node: Node = _add_platform_btn.get_parent()
	var btn_idx: int = _add_platform_btn.get_index()
	_add_platform_btn.queue_free()
	_add_platform_btn = null
	parent_node.add_child(picker)
	parent_node.move_child(picker, btn_idx)
	picker.item_selected.connect(_on_platform_picked.bind(picker, available, project))
	# Select first item immediately to initialise port info.
	if available.size() > 0:
		_on_platform_picked(0, picker, available, project)


# Called when the picker selection changes. Updates port info label and shows
# the ship-now checkbox.
func _on_platform_picked(index: int, picker: OptionButton, _available: Array, project: Project) -> void:
	var pid: String = String(picker.get_item_metadata(index))
	_pending_added_platform = pid
	# Compute port cost.
	var dev_weeks: int = 0
	if project != null:
		dev_weeks = project.weeks_in_dev(TimeManager.current_week)
	var port_weeks: int = PlatformsManager.compute_port_weeks(dev_weeks)
	# Weekly team burn: sum of team salaries / 4.
	var weekly_burn: float = _compute_weekly_burn()
	var port_cost: float = PlatformsManager.compute_port_money(port_weeks, weekly_burn)
	# Update the info label.
	if _port_info_label != null and is_instance_valid(_port_info_label):
		_port_info_label.text = "Порт: задержка +%d нед, стоимость −$%s" % [port_weeks, _group_thousands(int(port_cost))]
		_port_info_label.visible = true
	# Show ship-now checkbox.
	if _ship_now_checkbox != null and is_instance_valid(_ship_now_checkbox):
		_ship_now_checkbox.visible = true


# Sum of employee salaries divided by 4 (rough weekly team burn).
# Returns a floor of 500 so the formula is never zero.
func _compute_weekly_burn() -> float:
	var total_monthly: float = 0.0
	for emp in GameState.team:
		total_monthly += float(emp.get("salary") if emp.get("salary") != null else 0.0)
	return maxf(500.0, total_monthly / 4.0)


# Confirm release: if ship-now is ticked, queue a pending port entry;
# otherwise the extra platform is added to selected_platforms (delaying release).
# Called from _dismiss via _finalise_platforms().
func _finalise_platforms() -> void:
	if _pending_added_platform == "" or _project_ref == null:
		return
	var pid: String = _pending_added_platform
	var dev_weeks: int = _project_ref.weeks_in_dev(TimeManager.current_week)
	var port_weeks: int = PlatformsManager.compute_port_weeks(dev_weeks)
	var port_cost: float = PlatformsManager.compute_port_money(port_weeks, _compute_weekly_burn())
	var ship_now: bool = (_ship_now_checkbox != null and is_instance_valid(_ship_now_checkbox) and _ship_now_checkbox.button_pressed)
	if ship_now:
		# Spend port money now; port follows as a queued event.
		GameState.spend_money(port_cost)
		var port_entry: Dictionary = {
			"game_title": _project_ref.title,
			"target_platform": pid,
			"release_week": TimeManager.current_week + port_weeks,
			"cost": port_cost,
		}
		GameState.pending_ports.append(port_entry)
	else:
		# Add the platform to the project's list (release is postponed).
		if not _project_ref.selected_platforms.has(pid):
			_project_ref.selected_platforms.append(pid)
		_project_ref.is_exclusive = (_project_ref.selected_platforms.size() == 1)
		GameState.spend_money(port_cost)


# Проход 4 / Этап 1: ESC двухтактный. Первое нажатие — skip reveal; второе —
# закрытие. ModalBase зовёт _handle_escape, мы переопределяем под reveal-логику.
func _handle_escape() -> void:
	if not _skipped:
		_skip_reveal()
		_escape_arms_close = true  # следующий ESC закроет
	else:
		_dismiss()


func _on_close_pressed() -> void:
	_dismiss()


func _dismiss() -> void:
	# Pass 22 / A3: finalise platform/port choices before fading out.
	_finalise_platforms()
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
