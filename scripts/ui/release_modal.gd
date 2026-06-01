class_name ReleaseModal
extends ModalBase

# Section 4 (Pass 26) — Release as a moment.
#
# The release used to dump everything onto the screen in one paper-newspaper card:
# kicker, four critic rows, sales sparkline, effect cards, rating box, all at once.
# It read as a result tab. The compass calls for a SCENE in beats.
#
# Four beats, played in order. Each beat is its own container that fades in,
# holds for its own duration, then fades out as the next beat fades in.
#
#   Beat 1 — HYPE          (~3.5s)   cover, expectation text, no numbers
#   Beat 2 — FIRST SALES   (~5.0s)   prose thresholds, money credited HERE
#   Beat 3 — REVIEWS       (~3.6s per critic, up to 4) avatar + reason in prose
#   Beat 4 — VERDICT       (~stays)  one-line studio outcome + close button
#
# Money: the on-screen credit happens at Beat 2 start. ReleaseManager parks the
# revenue when called with defer_revenue=true. ReleaseModal calls
# ReleaseManager.commit_revenue(rg) right when Beat 2 enters — the player sees
# the HUD chip move together with "First hundred copies sold".
#
# Critic cards: avatar circle uses the publication colour from publications.json;
# the reason line is prose from CriticsManager.review_or_fallback(...) — never
# "67/100" or a number alone. Score is kept as a subtle badge (matter-of-fact),
# not the focal point.
#
# Platforms: legacy add-port flow still lives in Beat 4. Platform ids are
# resolved to Russian names through ContentLoader.get_console / PlatformsManager.
#
# ESC, scrim-click, close button, dismissed signal, get_modal_center() — kept
# identical to previous passes so phase_0_ui orchestration is unchanged.

const MODAL_W: float = 720.0
const MODAL_H: float = 640.0
const SCRIM_ALPHA: float = 0.5

# --- Display scale (Pass 27) ----------------------------------------------
# sales_units is a condensed audience unit emitted by ReleaseManager
# (audience × rating_factor × hype_mult ≈ a few hundred for an average release).
# Internally the economy treats one sales_unit as a "thousand-copy bucket",
# so the on-screen wording needs to multiply by this scale before being shown
# to the player — otherwise a hit looks like "416 copies" instead of "416k".
# DO NOT use this constant to rescale revenue or any balance value — it is
# strictly a UI translation between economy units and player-facing copies.
const DISPLAY_SCALE: int = 1000

# --- Beat timings ---------------------------------------------------------
const POP_IN_DURATION: float = 0.42
const BEAT_FADE_IN: float = 0.40       # how long each beat fades in
const BEAT_FADE_OUT: float = 0.30      # how long the previous beat fades out
const BEAT1_HOLD: float = 3.0          # hype beat — covers + breath
const BEAT2_HOLD: float = 4.6          # first sales beat
const BEAT3_PER_REVIEW: float = 3.4    # one review slide-in cadence
const BEAT4_INITIAL_HOLD: float = 0.0  # verdict stays until player clicks
const FADE_OUT_DURATION: float = 0.30

# Beat 2 sales-counter cadence: four prose thresholds, one tick per step.
const SALES_STEPS: int = 4

# --- Node refs ------------------------------------------------------------
var _scrim: ColorRect = null
var _card: PanelContainer = null
var _content: VBoxContainer = null

# Beat containers — each holds one beat's content, alpha-tweened in sequence.
var _beat1: Control = null
var _beat2: Control = null
var _beat3: Control = null
var _beat4: Control = null

# Beat 1 children we animate (cover scale + glow).
var _cover_node: Control = null

# Beat 2 children — prose ticker label + units count label.
var _sales_ticker_label: Label = null
var _sales_units_label: Label = null

# Beat 3 critics queue — list of {id, name, score, quote_text, publication_id}.
var _critic_queue: Array = []
var _critic_cards_box: VBoxContainer = null

# Beat 4 — verdict copy and close button.
var _verdict_label: Label = null
var _effects_summary_label: Label = null
var _close_button: Button = null

# Platform section (Pass 22 / A3) — lives in Beat 4 footer.
var _platform_section: Control = null
var _pending_added_platform: String = ""
var _ship_now_checkbox: CheckBox = null
var _port_info_label: Label = null
var _add_platform_btn: Button = null
var _project_ref: Project = null

# State for skip / orchestration.
var _reveal_tweens: Array[Tween] = []
var _final_sales_units: int = 0
var _final_revenue: int = 0
var _rg_ref: ReleasedGame = null
var _effects_ref: Dictionary = {}
var _skipped: bool = false
var _ready_done: bool = false
var _revenue_committed: bool = false

# Tracks the highest LegacyManager milestone index already celebrated for the
# current release — guards against firing the same toast twice if the sales
# ticker steps over multiple thresholds in one frame, and keeps idempotency
# across the skip path.
var _last_milestone_celebrated: int = -1

# Beat 3 internal state for skip.
var _critic_cards_built: int = 0


func _ready() -> void:
	super._ready()
	# Reveal modal: first ESC skips, second ESC closes.
	_escape_arms_close = false
	_attach_full_rect()
	_build_layout()
	TimeManager.push_modal_pause()
	_ready_done = true


func _build_layout() -> void:
	# Scrim — 50% ink, slightly heavier than event_modal because the moment matters.
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, SCRIM_ALPHA)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	# Scrim click — closes after the reveal sequence (player wants out).
	_install_scrim_click(_scrim)
	# Card centred via CenterContainer wrapper (see _attach_full_rect lesson 29).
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


# Entry point. Called by phase_0_ui._show_release_modal — same signature as before.
func populate(rg: ReleasedGame, project: Project, effects: Dictionary) -> void:
	# Clear previous content (safety on repeat populate).
	for child in _content.get_children():
		child.queue_free()
	_critic_queue.clear()
	_pending_added_platform = ""
	_ship_now_checkbox = null
	_port_info_label = null
	_add_platform_btn = null
	_project_ref = project
	_rg_ref = rg
	_effects_ref = effects
	# Re-arm milestone tracker for this release. Pre-seed with any milestones
	# the game already had recorded (e.g. resumed via skip + reopen) so we
	# don't re-celebrate a past million.
	_last_milestone_celebrated = -1
	if rg != null and not rg.milestones_passed.is_empty():
		for idx in rg.milestones_passed:
			if int(idx) > _last_milestone_celebrated:
				_last_milestone_celebrated = int(idx)
	# Fix the final sales/revenue numbers up-front so the on-screen ticker
	# has a target. Numbers themselves are not shown raw — only prose thresholds.
	if rg != null:
		_final_sales_units = max(0, rg.sales_units)
		_final_revenue = int(roundf(rg.revenue))
	# Build the four beat containers, all hidden (alpha 0).
	_beat1 = _build_beat1_hype(rg, project)
	_content.add_child(_beat1)
	_beat2 = _build_beat2_first_sales(rg, project)
	_content.add_child(_beat2)
	_beat3 = _build_beat3_reviews(rg, project)
	_content.add_child(_beat3)
	_beat4 = _build_beat4_verdict(rg, project, effects)
	_content.add_child(_beat4)
	# All beats start hidden; appear() reveals them in sequence.
	for b in [_beat1, _beat2, _beat3, _beat4]:
		if b != null:
			b.modulate.a = 0.0
			b.visible = false


# --- Beat 1 — HYPE ----------------------------------------------------------

func _build_beat1_hype(rg: ReleasedGame, project: Project) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(0, MODAL_H - 64)
	# Section caps tag — quiet, sets the stage.
	var tag := Label.new()
	tag.text = "ВЫХОД"
	tag.theme_type_variation = "caps"
	tag.add_theme_color_override("font_color", Colors.INK_FAINT)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tag)
	# Title — large, centred.
	var title := Label.new()
	title.text = "«%s»" % (rg.title if rg != null else "—")
	title.theme_type_variation = "h1"
	title.add_theme_color_override("font_color", Colors.INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	# Cover — front-and-centre. Scales 1.0 → 1.05 in appear(), see _start_beat1.
	# Wrapped in CenterContainer so pivot scaling stays anchored.
	var cover_wrap := CenterContainer.new()
	cover_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cover_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(cover_wrap)
	_cover_node = _make_cover(rg)
	cover_wrap.add_child(_cover_node)
	# Expectation prose — era-flavoured one-liner, no numbers.
	var prose := Label.new()
	prose.text = _hype_prose(rg, project)
	prose.theme_type_variation = "body"
	prose.add_theme_color_override("font_color", Colors.INK_SOFT)
	prose.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prose.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prose.custom_minimum_size = Vector2(MODAL_W - 80, 0)
	box.add_child(prose)
	return box


func _make_cover(rg: ReleasedGame) -> Control:
	# Bigger than the previous 96×128 snapshot — Beat 1 is the cover's moment.
	var cover := GameCover.new()
	cover.custom_minimum_size = Vector2(192, 256)
	cover.size = Vector2(192, 256)
	cover.pivot_offset = Vector2(96, 128)
	if rg != null:
		cover.populate(rg.title, rg.genre_id, rg.theme_id, rg.console_id)
	return cover


# Hype prose — era-aware, never numeric. Picks a tone from the era id.
func _hype_prose(rg: ReleasedGame, _project: Project) -> String:
	if rg == null:
		return "Тираж готов. Полки ждут. Команда смотрит на экран."
	var rel_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_id: String = String(EraManager.era_at_year(rel_year).get("id", ""))
	match era_id:
		"era_dawn":
			return "Картриджи уложены в коробку. Кто-то открыл «Игротехнику», кто-то ждёт звонка из магазина."
		"era_8bit":
			return "Дискеты разъехались по складам. Команда у кухонного стола: «ну вот, посмотрим»."
		"era_16bit":
			return "Реклама уже в журналах. Полки магазинов выстроились. Сегодня — день, к которому шли год."
		"era_3d":
			return "Дисковая копия в руке. Команда собралась у одного экрана. Сейчас.";
		"era_online":
			return "Серверы прогреты, патч готов. На форумах уже спорят — что будет завтра.";
		"era_modern":
			return "Зелёный билд ушёл в стор. Стрим запущен. Сейчас всё решится за часы.";
		_:
			return "Тираж ушёл к покупателю. Студия замерла."


# --- Beat 2 — FIRST SALES --------------------------------------------------

func _build_beat2_first_sales(rg: ReleasedGame, _project: Project) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_5)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(0, MODAL_H - 64)
	# Quiet kicker.
	var kicker := Label.new()
	kicker.text = "ПРОДАЖИ"
	kicker.theme_type_variation = "caps"
	kicker.add_theme_color_override("font_color", Colors.INK_FAINT)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(kicker)
	# Ticker — big prose, the thing the player should be watching.
	_sales_ticker_label = Label.new()
	_sales_ticker_label.text = ""
	_sales_ticker_label.theme_type_variation = "h1"
	_sales_ticker_label.add_theme_color_override("font_color", Colors.INK)
	_sales_ticker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sales_ticker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sales_ticker_label.custom_minimum_size = Vector2(MODAL_W - 80, 0)
	box.add_child(_sales_ticker_label)
	# Quiet copies sub-label, intentionally below the prose — supportive, not a number trophy.
	_sales_units_label = Label.new()
	_sales_units_label.text = ""
	_sales_units_label.theme_type_variation = "body"
	_sales_units_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_sales_units_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_sales_units_label)
	# Era-flavoured "the world is reading" trailer line.
	var trailer := Label.new()
	trailer.text = "Магазины открылись. Деньги пошли."
	trailer.theme_type_variation = "small"
	trailer.add_theme_color_override("font_color", Colors.INK_FAINT)
	trailer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(trailer)
	return box


# Build the four prose-threshold messages keyed by the final unit count.
# Pass 27 recalibration: thresholds now operate in sales_units that map to
# DISPLAY_SCALE × copies on screen. An average release ≈ 200-500 sales_units
# (200k-500k copies); a hit ≈ 1000+ sales_units (1M+ copies).
#
# Buckets (sales_units → displayed copies):
#   0       — silence ("первые покупатели" / shelf silence)
#   1-50    — under 50k copies, slow burn
#   50-200  — 50k-200k, healthy local hit
#   200-500 — 200k-500k, regional buzz
#   500-1000 — 500k-1M, mainstream success
#   1000+   — 1M+, headline event
# Higher final = louder language. Never returns raw numbers in the prose.
func _sales_prose_steps(final_units: int) -> Array[String]:
	if final_units <= 0:
		return [
			"Первые покупатели зашли в магазины…",
			"Сегодня купили несколько коробок.",
			"Тираж стоит на полках.",
			"К концу недели — тишина.",
		]
	if final_units < 50:
		return [
			"Первая сотня…",
			"Кому-то понравилось — несут друзьям.",
			"Тираж расходится медленно, но идёт.",
			"К выходным — последние коробки на полке.",
		]
	if final_units < 200:
		return [
			"Первая тысяча!",
			"Расходится — магазины перезаказывают.",
			"Десять тысяч копий разошлось.",
			"К концу недели — второй тираж в печати.",
		]
	if final_units < 500:
		return [
			"Десять тысяч!",
			"Магазины перезаказывают по три раза.",
			"Сотня тысяч на руках у игроков.",
			"Пресса просит интервью.",
		]
	if final_units < 1000:
		return [
			"Сотня тысяч — за неделю!",
			"Очередь у магазинов до угла квартала.",
			"Полмиллиона копий разошлось.",
			"Заводы работают в две смены.",
		]
	return [
		"Тираж распродан за день!",
		"Полмиллиона ушло за выходные.",
		"Миллион копий — звонят из газет.",
		"Это — событие года.",
	]


# Human-readable "X тысяч / миллионов копий" rendering of a sales_units value.
# Always scales by DISPLAY_SCALE before phrasing so the player never sees the
# raw economy unit. Used in Beat 2 sub-label, Beat 4 verdict prose, and the
# celebration toast caption.
func _format_displayed_copies(units: int) -> String:
	var displayed: int = int(roundf(float(units) * DISPLAY_SCALE))
	if displayed <= 0:
		return "ни одной копии"
	if displayed < 1_000:
		return "%d копий" % displayed
	if displayed < 10_000:
		# ~1k-10k → "пять тысяч копий" range; round to nearest thousand.
		var k: int = int(roundf(float(displayed) / 1_000.0))
		return "%d тыс. копий" % max(1, k)
	if displayed < 1_000_000:
		# Use a tidy "NNN тыс." rendering — round to nearest 1k for clarity.
		var kk: int = int(roundf(float(displayed) / 1_000.0))
		return "%s тыс. копий" % _group_thousands(kk)
	# Millions — one decimal where it adds clarity.
	var m: float = float(displayed) / 1_000_000.0
	if m >= 10.0:
		return "%d млн копий" % int(roundf(m))
	# 1.x — 9.x millions: keep one decimal but drop ".0".
	var m_rounded: float = roundf(m * 10.0) / 10.0
	if absf(m_rounded - roundf(m_rounded)) < 0.05:
		return "%d млн копий" % int(roundf(m_rounded))
	return "%.1f млн копий" % m_rounded


# --- Beat 3 — REVIEWS ------------------------------------------------------

func _build_beat3_reviews(rg: ReleasedGame, project: Project) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_3)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(0, MODAL_H - 64)
	# Header.
	var header := Label.new()
	header.text = "ПРЕССА"
	header.theme_type_variation = "caps"
	header.add_theme_color_override("font_color", Colors.INK_FAINT)
	box.add_child(header)
	var rule := ColorRect.new()
	rule.color = Colors.MUSTARD_2
	rule.custom_minimum_size = Vector2(0, 2)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(rule)
	# Critic cards are appended one at a time in _play_beat3 via slide-in tweens.
	_critic_cards_box = VBoxContainer.new()
	_critic_cards_box.add_theme_constant_override("separation", Spacing.SPACE_3)
	box.add_child(_critic_cards_box)
	# Pre-compute the review queue so Beat 3 timing knows how many slides to play.
	_critic_queue = _gather_reviews(rg, project)
	return box


# Build one entry per critic without going through CriticsManager.evaluate(),
# which has side-effects (records last_reviews, registers top-3 fullscreen
# review buffer, etc.). Those side-effects already fired when phase_0_ui
# called evaluate_with_breakdown before opening the modal; calling evaluate
# here a second time would double-register and could spawn fullscreen press
# overlays right on top of Beat 1.
#
# Instead: read GameState.critics directly, compute their score via the
# pure scorer (CriticsManager.critic_score), pull the cached quote, and fall
# back to the warm canned line if both data sources are silent.
func _gather_reviews(rg: ReleasedGame, project: Project) -> Array:
	if project == null or rg == null:
		return []
	# Determine era id at release time for fallback lookups.
	var rel_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_id: String = String(EraManager.era_at_year(rel_year).get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", ""))
	var bucket: String = _score_to_bucket(rg.rating)
	var baseline: float = PressRating.baseline_score(project)
	# Close the conception -> development -> release loop: the focus profile the
	# player shaped during development now colors the fallback review template
	# ("За графику: хвалят. — ...") so the verdict speaks back to the choices.
	# Empty dict = silently skip the angle, so old call sites stay safe.
	var focus_profile: Dictionary = ProjectManager.focus_profile_summary(project)
	var out: Array = []
	for critic in GameState.critics:
		var cid: String = String(critic.get("id", ""))
		var score: int = int(roundf(CriticsManager.critic_score(critic, project, baseline)))
		# Prefer the data/critics.json quote where available — keeps the existing
		# critic voice. Antigravity + warm fallback layer behind it.
		var quote_text: String = CriticsManager.quote_for(cid, project, score)
		if quote_text == "":
			quote_text = CriticsManager.review_or_fallback(rg.genre_id, era_id, bucket, focus_profile)
		out.append({
			"id": cid,
			"name": String(critic.get("name", "?")),
			"score": score,
			"quote": quote_text,
			"publication_id": CriticsManager.get_publication_id(cid),
		})
	return out


func _score_to_bucket(score: int) -> String:
	if score <= 30: return "1-30"
	if score <= 50: return "31-50"
	if score <= 70: return "51-70"
	if score <= 85: return "71-85"
	return "86-100"


# A single critic card: publication-coloured avatar circle, name + outlet, prose
# reason, small score chip. No raw "X/100" headline — the reason is the headline.
func _make_review_card(entry: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Colors.PAPER_2
	sb.border_color = Colors.INK_FAINT
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = Spacing.R_MD
	sb.corner_radius_top_right = Spacing.R_MD
	sb.corner_radius_bottom_left = Spacing.R_MD
	sb.corner_radius_bottom_right = Spacing.R_MD
	sb.content_margin_left = Spacing.SPACE_3
	sb.content_margin_right = Spacing.SPACE_3
	sb.content_margin_top = Spacing.SPACE_2
	sb.content_margin_bottom = Spacing.SPACE_2
	card.add_theme_stylebox_override("panel", sb)
	# Outer row: avatar | text column | small score chip.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(row)
	# Avatar — publication colour disc, initial letter.
	var avatar := _make_publication_avatar(entry)
	row.add_child(avatar)
	# Text column — name + outlet, then the prose reason.
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Spacing.SPACE_1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	col.add_child(head_row)
	var name_lbl := Label.new()
	name_lbl.text = String(entry.get("name", "?"))
	name_lbl.theme_type_variation = "h3"
	name_lbl.add_theme_color_override("font_color", Colors.INK)
	head_row.add_child(name_lbl)
	var sep_dot := Label.new()
	sep_dot.text = "·"
	sep_dot.theme_type_variation = "body"
	sep_dot.add_theme_color_override("font_color", Colors.INK_FAINT)
	head_row.add_child(sep_dot)
	var outlet_lbl := Label.new()
	outlet_lbl.text = _publication_name(entry)
	outlet_lbl.theme_type_variation = "body"
	outlet_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	head_row.add_child(outlet_lbl)
	# Prose reason — the headline of the card. The "за что", per the compass.
	var reason := Label.new()
	reason.text = String(entry.get("quote", ""))
	reason.theme_type_variation = "body"
	reason.add_theme_color_override("font_color", Colors.INK)
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(reason)
	# Quiet score chip on the right — present but small, so the prose leads.
	var score_chip := _make_score_chip(int(entry.get("score", 0)))
	row.add_child(score_chip)
	return card


func _make_publication_avatar(entry: Dictionary) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(56, 56)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Disc colour comes from publications.json so each outlet has a recognisable face.
	var pub_id: String = String(entry.get("publication_id", ""))
	var pub_dict: Dictionary = ContentLoader.get_publication(pub_id)
	var col_hex: String = String(pub_dict.get("color", ""))
	var disc_color: Color = Colors.INK_SOFT
	if col_hex != "":
		disc_color = Color(col_hex)
	# A square coloured tag; cheaper than a round disc and reads as a wood-stamp
	# style "outlet badge" on paper. Lesson 27: anchors_preset would override the
	# explicit size, so we drop anchors and trust custom_minimum_size + size.
	var disc := ColorRect.new()
	disc.custom_minimum_size = Vector2(56, 56)
	disc.size = Vector2(56, 56)
	disc.color = disc_color
	disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(disc)
	# Initial letter, centred.
	var name_str: String = String(entry.get("name", "?"))
	var initial: String = name_str.substr(0, 1).to_upper() if name_str.length() > 0 else "?"
	var lbl := Label.new()
	lbl.text = initial
	lbl.theme_type_variation = "h2"
	lbl.add_theme_color_override("font_color", Colors.PAPER_2)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(lbl)
	return wrap


func _make_score_chip(score: int) -> Control:
	# Tiny, unbold — present for completeness, not the focal point.
	var lbl := Label.new()
	lbl.text = "%d" % score
	lbl.theme_type_variation = "h3"
	lbl.add_theme_color_override("font_color", Colors.for_rating_dark(score))
	lbl.custom_minimum_size = Vector2(48, 0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return lbl


func _publication_name(entry: Dictionary) -> String:
	var pub_id: String = String(entry.get("publication_id", ""))
	if pub_id == "":
		return "пресса"
	var pub_dict: Dictionary = ContentLoader.get_publication(pub_id)
	return String(pub_dict.get("name", pub_id))


# --- Beat 4 — VERDICT ------------------------------------------------------

func _build_beat4_verdict(rg: ReleasedGame, project: Project, effects: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(0, MODAL_H - 64)
	# Header.
	var header := Label.new()
	header.text = "ИТОГ"
	header.theme_type_variation = "caps"
	header.add_theme_color_override("font_color", Colors.INK_FAINT)
	box.add_child(header)
	var rule := ColorRect.new()
	rule.color = Colors.MUSTARD_2
	rule.custom_minimum_size = Vector2(0, 2)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(rule)
	# Verdict — one-line, human, no numbers.
	_verdict_label = Label.new()
	_verdict_label.text = _verdict_prose(rg)
	_verdict_label.theme_type_variation = "h2"
	_verdict_label.add_theme_color_override("font_color", Colors.INK)
	_verdict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_verdict_label)
	# Studio effect summary — what it gave them, in human words. No "+12 / -5".
	_effects_summary_label = Label.new()
	_effects_summary_label.text = _effects_prose(effects)
	_effects_summary_label.theme_type_variation = "body"
	_effects_summary_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_effects_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_effects_summary_label)
	# Platform section — same legacy behaviour, but now sits in the verdict beat.
	_build_platforms_section(box, rg, project)
	# Push the close button row to the bottom of the verdict beat.
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	# Close button row.
	var row := HBoxContainer.new()
	var esc_hint := Label.new()
	esc_hint.text = "ESC — пропустить сцену"
	esc_hint.theme_type_variation = "xs"
	esc_hint.add_theme_color_override("font_color", Colors.INK_SOFT)
	esc_hint.modulate.a = 0.7
	row.add_child(esc_hint)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_close_button = Button.new()
	_close_button.text = "Закрыть"
	_close_button.custom_minimum_size = Vector2(140, 0)
	_close_button.pressed.connect(_on_close_pressed)
	row.add_child(_close_button)
	box.add_child(row)
	return box


# Verdict prose — keyed by rating, lightly varied by whether it was a hit.
# Beat 4 also appends a human "разошлась тиражом в ..." line when the release
# crossed at least the 100k-displayed threshold, so the player carries away a
# concrete sense of scale instead of a bare adjective.
func _verdict_prose(rg: ReleasedGame) -> String:
	if rg == null:
		return "Релиз состоялся. Сейчас рано судить."
	var r: int = rg.rating
	var base: String
	if r >= 85:
		base = "Хит. Будут вспоминать. Полку придётся расширить."
	elif r >= 70:
		base = "Удачный релиз — заметили, обсудили, любят."
	elif r >= 55:
		base = "Крепкий середняк, который заметили. Команда довольна."
	elif r >= 40:
		base = "Сонный релиз — почти не заметили, но команда выстояла."
	else:
		base = "Провал. Болезненно, но студия живёт дальше."
	# Append a concrete tirage line when the displayed copies crossed at least
	# the first milestone (100k). Below that, the verdict stays purely about
	# reception — adding "разошлась тиражом в 30 тыс." reads as bragging.
	if rg.sales_units >= LegacyManager.MILESTONE_THRESHOLDS[0]:
		base += "\nИгра разошлась тиражом в %s." % _format_displayed_copies(rg.sales_units)
	return base


# --- Milestone celebration (Pass 27) ---------------------------------------

# Fire a celebration when the running sales counter steps over a LegacyManager
# threshold. Multiple thresholds crossed in one tick produce one toast per
# threshold (queued back-to-back). Always idempotent — guarded by
# _last_milestone_celebrated so a re-enter / skip path doesn't duplicate.
func _check_and_celebrate_milestones(partial_units: int) -> void:
	if _rg_ref == null:
		return
	var top_now: int = LegacyManager.milestone_index_for(partial_units)
	while top_now > _last_milestone_celebrated:
		var next_idx: int = _last_milestone_celebrated + 1
		_fire_milestone_celebration(next_idx)
		_last_milestone_celebrated = next_idx


func _fire_milestone_celebration(milestone_idx: int) -> void:
	if _rg_ref == null:
		return
	# Persist on the ReleasedGame and the studio ledger.
	if not _rg_ref.milestones_passed.has(milestone_idx):
		_rg_ref.milestones_passed.append(milestone_idx)
	LegacyManager.record_milestone(_rg_ref.title, milestone_idx)
	# Player-facing toast. Feedback layer renders it warm-paper with a mustard
	# border (kind="era") — same visual language as era transitions, since a
	# milestone is the same "moment in history" beat.
	var label: String = LegacyManager.label_for(milestone_idx)
	var text: String = "🏆 %s!" % label
	if Feedback != null and Feedback.has_method("toast"):
		Feedback.toast(text, "era")


# Skip path: still write the legacy record for the final tirage so the studio
# ledger and per-game milestones_passed reflect what the player shipped, even
# though they bypassed the celebrating Beat 2. No toast — that would be jarring
# right after the player asked to skip.
func _record_final_milestones_silently() -> void:
	if _rg_ref == null:
		return
	var top_final: int = LegacyManager.milestone_index_for(_final_sales_units)
	while top_final > _last_milestone_celebrated:
		var idx: int = _last_milestone_celebrated + 1
		if not _rg_ref.milestones_passed.has(idx):
			_rg_ref.milestones_passed.append(idx)
		LegacyManager.record_milestone(_rg_ref.title, idx)
		_last_milestone_celebrated = idx


# Studio effect summary — human language, no signed numbers on screen.
func _effects_prose(effects: Dictionary) -> String:
	var parts: Array[String] = []
	var rep: float = float(effects.get("rep_delta", 0.0))
	var fan: float = float(effects.get("fan_delta", 0.0))
	var prestige: float = float(effects.get("prestige_delta", 0))
	if rep > 1.0:
		parts.append("репутация студии заметно выросла")
	elif rep < -1.0:
		parts.append("репутация просела")
	if fan > 50.0:
		parts.append("фанбаза расширилась")
	elif fan > 5.0:
		parts.append("у студии появились новые поклонники")
	elif fan < -50.0:
		parts.append("часть фанатов ушла")
	if prestige > 0.5:
		parts.append("в анналах студии — ещё одна заметная строчка")
	if parts.is_empty():
		return "Студия идёт дальше — без громких потерь и без громких приобретений."
	# Sentence-case the first word.
	parts[0] = parts[0].substr(0, 1).to_upper() + parts[0].substr(1)
	return ", ".join(parts) + "."


# --- Platform section (Pass 22 / A3) — kept inside Beat 4 ------------------

func _build_platforms_section(parent_box: VBoxContainer, rg: ReleasedGame, project: Project) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Spacing.SPACE_2)
	var header := Label.new()
	header.text = "ПЛАТФОРМЫ"
	header.theme_type_variation = "caps"
	header.add_theme_color_override("font_color", Colors.INK_FAINT)
	box.add_child(header)
	var rule := ColorRect.new()
	rule.color = Colors.PAPER_4
	rule.custom_minimum_size = Vector2(0, 1)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(rule)
	# Current platforms.
	var platforms: Array = []
	if project != null and not project.selected_platforms.is_empty():
		platforms = project.selected_platforms
	elif rg != null and rg.console_id != "":
		platforms = [rg.console_id]
	var tags_row := HBoxContainer.new()
	tags_row.add_theme_constant_override("separation", Spacing.SPACE_2)
	for pid in platforms:
		tags_row.add_child(_make_platform_tag(String(pid)))
	var is_excl: bool = (project != null and project.is_exclusive) or (platforms.size() == 1)
	if is_excl:
		var badge := Label.new()
		badge.text = "Эксклюзив"
		badge.theme_type_variation = "small"
		badge.add_theme_color_override("font_color", Colors.MUSTARD_2)
		tags_row.add_child(badge)
	box.add_child(tags_row)
	# Add-platform UI — only when there are extras available for the current era.
	var current_era_id: String = String(EraManager.current_era().get("id", ""))
	var available: Array = _extra_platforms_for_era(current_era_id, platforms)
	if not available.is_empty():
		_add_platform_btn = Button.new()
		_add_platform_btn.text = "Добавить платформу..."
		_add_platform_btn.custom_minimum_size = Vector2(200, 0)
		_add_platform_btn.pressed.connect(_on_add_platform_pressed.bind(available, project))
		box.add_child(_add_platform_btn)
	_port_info_label = Label.new()
	_port_info_label.theme_type_variation = "small"
	_port_info_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	_port_info_label.visible = false
	box.add_child(_port_info_label)
	_ship_now_checkbox = CheckBox.new()
	_ship_now_checkbox.text = "Выпустить сейчас, порт выйдет позже"
	_ship_now_checkbox.theme_type_variation = "body"
	_ship_now_checkbox.visible = false
	box.add_child(_ship_now_checkbox)
	parent_box.add_child(box)
	_platform_section = box


# Human-readable platform tag. Royalty rendered as "0% (своя)" or "N% роялти".
# Names come from ContentLoader so the player never sees raw ids like "advanced_pc".
func _make_platform_tag(platform_id: String) -> Control:
	var tag := Label.new()
	var pname: String
	var royalty: int
	if PlatformsManager.is_own_console(platform_id):
		var own_name_val: Variant = GameState.get("own_console_name")
		pname = String(own_name_val) if own_name_val != null and String(own_name_val) != "" else "Ваша консоль"
		royalty = 0
	else:
		# Prefer the friendly Russian name from data/consoles.json first; fall back
		# to PlatformsManager for licensed-only ids that are not in consoles.json.
		var cname: String = String(ContentLoader.get_console(platform_id).get("name", ""))
		if cname == "":
			var p: Dictionary = PlatformsManager.get_platform(platform_id)
			cname = String(p.get("name", platform_id))
			royalty = int(p.get("royalty_pct", 0))
		else:
			var p2: Dictionary = PlatformsManager.get_platform(platform_id)
			royalty = int(p2.get("royalty_pct", 0))
		pname = cname
	var royalty_str: String = "0% (своя)" if royalty == 0 else "%d%% роялти" % royalty
	tag.text = "%s · %s" % [pname, royalty_str]
	tag.theme_type_variation = "body"
	tag.add_theme_color_override("font_color", Colors.INK)
	return tag


# Platforms from the current era not already in the project's list, plus own_console.
func _extra_platforms_for_era(era_id: String, already_selected: Array) -> Array:
	var out: Array = []
	for p in PlatformsManager.available_platforms_for_era(era_id):
		var pid: String = String(p.get("id", ""))
		if pid != "" and not already_selected.has(pid):
			out.append(p)
	if GameState.get("has_own_console") and not already_selected.has(PlatformsManager.OWN_CONSOLE_ID):
		var own_name_val: Variant = GameState.get("own_console_name")
		var own_name: String = String(own_name_val) if own_name_val != null and String(own_name_val) != "" else "Ваша консоль"
		out.append({
			"id": PlatformsManager.OWN_CONSOLE_ID,
			"name": own_name,
			"royalty_pct": 0,
			"form_factor": "home",
			"base_audience_share": 0.35,
		})
	return out


func _on_add_platform_pressed(available: Array, project: Project) -> void:
	if _add_platform_btn == null or not is_instance_valid(_add_platform_btn):
		return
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
	if available.size() > 0:
		_on_platform_picked(0, picker, available, project)


func _on_platform_picked(index: int, picker: OptionButton, _available: Array, project: Project) -> void:
	var pid: String = String(picker.get_item_metadata(index))
	_pending_added_platform = pid
	var dev_weeks: int = 0
	if project != null:
		dev_weeks = project.weeks_in_dev(TimeManager.current_week)
	var port_weeks: int = PlatformsManager.compute_port_weeks(dev_weeks)
	var weekly_burn: float = _compute_weekly_burn()
	var port_cost: float = PlatformsManager.compute_port_money(port_weeks, weekly_burn)
	if _port_info_label != null and is_instance_valid(_port_info_label):
		_port_info_label.text = "Порт: задержка +%d нед, стоимость −$%s" % [port_weeks, _group_thousands(int(port_cost))]
		_port_info_label.visible = true
	if _ship_now_checkbox != null and is_instance_valid(_ship_now_checkbox):
		_ship_now_checkbox.visible = true


func _compute_weekly_burn() -> float:
	var total_monthly: float = 0.0
	for emp in GameState.team:
		total_monthly += float(emp.get("salary") if emp.get("salary") != null else 0.0)
	return maxf(500.0, total_monthly / 4.0)


# Finalise: if the player added an extra platform, commit it on dismiss.
func _finalise_platforms() -> void:
	if _pending_added_platform == "" or _project_ref == null:
		return
	var pid: String = _pending_added_platform
	var dev_weeks: int = _project_ref.weeks_in_dev(TimeManager.current_week)
	var port_weeks: int = PlatformsManager.compute_port_weeks(dev_weeks)
	var port_cost: float = PlatformsManager.compute_port_money(port_weeks, _compute_weekly_burn())
	var ship_now: bool = (_ship_now_checkbox != null and is_instance_valid(_ship_now_checkbox) and _ship_now_checkbox.button_pressed)
	if ship_now:
		GameState.spend_money(port_cost)
		var port_entry: Dictionary = {
			"game_title": _project_ref.title,
			"target_platform": pid,
			"release_week": TimeManager.current_week + port_weeks,
			"cost": port_cost,
		}
		GameState.pending_ports.append(port_entry)
	else:
		if not _project_ref.selected_platforms.has(pid):
			_project_ref.selected_platforms.append(pid)
		_project_ref.is_exclusive = (_project_ref.selected_platforms.size() == 1)
		GameState.spend_money(port_cost)


# --- Animation: orchestrate the four beats --------------------------------

func appear() -> void:
	# Card + scrim pop.
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.92, 0.92)
	_card.pivot_offset = _card.size / 2.0
	var tw_pop := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_pop.tween_property(_card, "modulate:a", 1.0, POP_IN_DURATION)
	tw_pop.parallel().tween_property(_card, "scale", Vector2.ONE, POP_IN_DURATION)
	_reveal_tweens.append(tw_pop)
	_scrim.modulate.a = 0.0
	var tw_scrim := create_tween()
	tw_scrim.tween_property(_scrim, "modulate:a", 1.0, Spacing.MOTION_BASE)
	_reveal_tweens.append(tw_scrim)
	# Kick off beat 1 immediately after pop-in.
	_start_beat1()


func _start_beat1() -> void:
	if _beat1 == null or not is_instance_valid(_beat1):
		return
	_beat1.visible = true
	# Fade-in.
	var tw := create_tween()
	tw.tween_property(_beat1, "modulate:a", 1.0, BEAT_FADE_IN)
	_reveal_tweens.append(tw)
	# Cover swell: 1.0 → 1.05 over the whole beat hold, then ease back.
	if _cover_node != null and is_instance_valid(_cover_node):
		var tw_cover := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw_cover.tween_property(_cover_node, "scale", Vector2(1.05, 1.05), BEAT1_HOLD * 0.6)
		tw_cover.tween_property(_cover_node, "scale", Vector2.ONE, BEAT1_HOLD * 0.4)
		_reveal_tweens.append(tw_cover)
	# Auto-advance to beat 2 after the hold.
	var t: SceneTreeTimer = get_tree().create_timer(BEAT_FADE_IN + BEAT1_HOLD)
	t.timeout.connect(_handoff_to_beat2)


func _handoff_to_beat2() -> void:
	if _skipped or not is_inside_tree():
		return
	# Fade beat 1 out and beat 2 in in parallel.
	if _beat1 != null and is_instance_valid(_beat1):
		var tw_out := create_tween()
		tw_out.tween_property(_beat1, "modulate:a", 0.0, BEAT_FADE_OUT)
		tw_out.tween_callback(func() -> void:
			if is_instance_valid(_beat1):
				_beat1.visible = false)
		_reveal_tweens.append(tw_out)
	_start_beat2()


func _start_beat2() -> void:
	if _beat2 == null or not is_instance_valid(_beat2):
		return
	_beat2.visible = true
	# Credit the deferred revenue NOW — first sales beat = money lands on HUD.
	if not _revenue_committed and _rg_ref != null:
		var amount: float = ReleaseManager.commit_revenue(_rg_ref)
		_revenue_committed = true
		# If nothing was deferred (headless callers, legacy paths), the modal
		# still shows its prose — but the HUD will have been credited at release()
		# time so no extra step is needed.
		if amount <= 0.0 and _final_revenue == 0:
			# Defensive: keep the ticker honest.
			pass
	# Fade in.
	var tw := create_tween()
	tw.tween_property(_beat2, "modulate:a", 1.0, BEAT_FADE_IN)
	_reveal_tweens.append(tw)
	# Prose ticker — 4 steps, evenly spaced over BEAT2_HOLD.
	var steps: Array[String] = _sales_prose_steps(_final_sales_units)
	var step_interval: float = BEAT2_HOLD / float(steps.size())
	for i in steps.size():
		var step_text: String = steps[i]
		var idx: int = i
		var step_delay: float = step_interval * float(idx)
		var t_step: SceneTreeTimer = get_tree().create_timer(BEAT_FADE_IN + step_delay)
		t_step.timeout.connect(func() -> void:
			if _skipped:
				return
			if _sales_ticker_label != null and is_instance_valid(_sales_ticker_label):
				_sales_ticker_label.text = step_text
			# Partial sales_units at this step (linear interpolation across steps).
			var partial_units: int = int(roundf(float(_final_sales_units) * (float(idx + 1) / float(steps.size()))))
			# Quiet sub-label renders the running copy count in human prose,
			# always scaled by DISPLAY_SCALE so the player never sees raw units.
			if _sales_units_label != null and is_instance_valid(_sales_units_label):
				_sales_units_label.text = "≈ %s разошлось" % _format_displayed_copies(partial_units)
			# Milestone celebration — fire when the running count steps over a
			# LegacyManager threshold. Idempotent via _last_milestone_celebrated.
			_check_and_celebrate_milestones(partial_units))
	# Hand off to beat 3.
	var t: SceneTreeTimer = get_tree().create_timer(BEAT_FADE_IN + BEAT2_HOLD)
	t.timeout.connect(_handoff_to_beat3)


func _handoff_to_beat3() -> void:
	if _skipped or not is_inside_tree():
		return
	if _beat2 != null and is_instance_valid(_beat2):
		var tw_out := create_tween()
		tw_out.tween_property(_beat2, "modulate:a", 0.0, BEAT_FADE_OUT)
		tw_out.tween_callback(func() -> void:
			if is_instance_valid(_beat2):
				_beat2.visible = false)
		_reveal_tweens.append(tw_out)
	_start_beat3()


func _start_beat3() -> void:
	if _beat3 == null or not is_instance_valid(_beat3):
		return
	_beat3.visible = true
	var tw := create_tween()
	tw.tween_property(_beat3, "modulate:a", 1.0, BEAT_FADE_IN)
	_reveal_tweens.append(tw)
	# Slide-in one critic card at a time.
	var queue: Array = _critic_queue.duplicate()
	if queue.is_empty():
		# Nothing to read — go straight to the verdict beat after a short pause.
		var t_skip: SceneTreeTimer = get_tree().create_timer(BEAT_FADE_IN + 0.6)
		t_skip.timeout.connect(_handoff_to_beat4)
		return
	for i in queue.size():
		var entry: Dictionary = queue[i]
		var delay: float = BEAT_FADE_IN + float(i) * BEAT3_PER_REVIEW
		var t_card: SceneTreeTimer = get_tree().create_timer(delay)
		t_card.timeout.connect(func() -> void:
			if _skipped:
				return
			_spawn_review_card(entry))
	# After all reviews have shown plus one trailing breath — hand off.
	var total_beat3: float = BEAT_FADE_IN + float(queue.size()) * BEAT3_PER_REVIEW
	var t_end: SceneTreeTimer = get_tree().create_timer(total_beat3)
	t_end.timeout.connect(_handoff_to_beat4)


func _spawn_review_card(entry: Dictionary) -> void:
	if _critic_cards_box == null or not is_instance_valid(_critic_cards_box):
		return
	var card := _make_review_card(entry)
	# Slide-in from the right + fade-in.
	card.modulate.a = 0.0
	_critic_cards_box.add_child(card)
	_critic_cards_built += 1
	# Use modulate + a tiny pivot to keep things cheap. No layout fight with VBox.
	var tw := card.create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.35)


func _handoff_to_beat4() -> void:
	if _skipped or not is_inside_tree():
		return
	if _beat3 != null and is_instance_valid(_beat3):
		var tw_out := create_tween()
		tw_out.tween_property(_beat3, "modulate:a", 0.0, BEAT_FADE_OUT)
		tw_out.tween_callback(func() -> void:
			if is_instance_valid(_beat3):
				_beat3.visible = false)
		_reveal_tweens.append(tw_out)
	_start_beat4()


func _start_beat4() -> void:
	if _beat4 == null or not is_instance_valid(_beat4):
		return
	_beat4.visible = true
	var tw := create_tween()
	tw.tween_property(_beat4, "modulate:a", 1.0, BEAT_FADE_IN)
	_reveal_tweens.append(tw)


# --- Skip: fast-forward to the verdict ------------------------------------

func _skip_reveal() -> void:
	if _skipped:
		return
	_skipped = true
	# Kill running tweens.
	for tw in _reveal_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_reveal_tweens.clear()
	# Card / scrim — final state.
	if _card != null:
		_card.modulate.a = 1.0
		_card.scale = Vector2.ONE
	if _scrim != null:
		_scrim.modulate.a = 1.0
	# Hide first three beats, show verdict.
	for b in [_beat1, _beat2, _beat3]:
		if b != null and is_instance_valid(b):
			b.modulate.a = 0.0
			b.visible = false
	# Commit deferred revenue if it hasn't landed yet — player skipped past beat 2.
	if not _revenue_committed and _rg_ref != null:
		ReleaseManager.commit_revenue(_rg_ref)
		_revenue_committed = true
	# Record milestones for the final tirage even though Beat 2 was skipped —
	# silently, no toast, so a skip doesn't lose the legacy record. Verdict
	# prose will still mention the tirage on screen.
	_record_final_milestones_silently()
	# Make sure all critic cards exist on the verdict beat is bypassed — but since
	# they live in beat 3 which is hidden, no need to instantiate the rest.
	if _beat4 != null and is_instance_valid(_beat4):
		_beat4.modulate.a = 1.0
		_beat4.visible = true


# --- Public helpers --------------------------------------------------------

# Used by phase_0_ui for the bills-flight animation. Must be valid until queue_free.
func get_modal_center() -> Vector2:
	if _card == null or not is_instance_valid(_card):
		return Vector2.ZERO
	return _card.global_position + _card.size / 2.0


# Two-stage ESC: first press skips, second press closes.
func _handle_escape() -> void:
	if not _skipped:
		_skip_reveal()
		_escape_arms_close = true
	else:
		_dismiss()


func _on_close_pressed() -> void:
	_dismiss()


func _dismiss() -> void:
	# Settle platform changes before the modal closes.
	_finalise_platforms()
	# Defensive: if the player closes very early (impossible via the UI but
	# possible via test harnesses), make sure money is still credited so HUD
	# state matches GameState.released_games.
	if not _revenue_committed and _rg_ref != null:
		ReleaseManager.commit_revenue(_rg_ref)
		_revenue_committed = true
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, FADE_OUT_DURATION)
	tw.parallel().tween_property(_card, "scale", Vector2(0.94, 0.94), FADE_OUT_DURATION)
	tw.tween_callback(func() -> void:
		if _ready_done:
			TimeManager.pop_modal_pause()
			_ready_done = false
		dismissed.emit()
		queue_free())


func _exit_tree() -> void:
	if _ready_done:
		TimeManager.pop_modal_pause()
		_ready_done = false
	# Safety net for the same reason as _dismiss.
	if not _revenue_committed and _rg_ref != null:
		ReleaseManager.commit_revenue(_rg_ref)
		_revenue_committed = true


# --- Helpers ---------------------------------------------------------------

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
