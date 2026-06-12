class_name PressRoom
extends Control

# Press Room screen. Opened by the "Пресса" HUD button as a fullscreen
# overlay over the main game. The press MEDIUM changes with the era:
#   print  (era_dawn / 8bit / 16bit)   — magazine mastheads, circulation,
#                                        critic portraits, journalist transfers.
#   web    (era_cd / era_online)        — review aggregator portal: URL bar,
#                                        meta-score squares, domains, visits,
#                                        leaderboard.
#   stream (era_modern / era_future)    — creator channels: video thumb,
#                                        LIVE/VOD, @handles, subs/views,
#                                        trending clips and live chat.
# Same publications and critics, reframed for the dominant medium of the era.
#
# Data: data/publications.json (load on _ready) + CriticsManager + GameState +
# AntigravityContent.media_events / trends / critic_reviews. Where Antigravity
# has no PUBLICATIONS index, derived web/stream/critic fields use the DS13
# reference (PRESS_MEDIUM in PressRoom.jsx) as fallback.
#
# ESC / scrim click / pressing the Press button again — all dismiss.
#
# phase_0_ui.gd creates the PressRoom, add_childs it, then calls show().
# On dismiss it emits dismissed() so phase_0_ui can remove it.

signal dismissed()

# Era → medium routing. Drives _resolve_medium() at _ready.
const ERA_TO_MEDIUM: Dictionary = {
	"era_dawn": "print",
	"era_8bit": "print",
	"era_16bit": "print",
	"era_cd": "web",
	"era_online": "web",
	"era_modern": "stream",
	"era_future": "stream",
}

# Hand-curated journalist transitions — print rail lore hook.
const LORE_TRANSITIONS: Array[Dictionary] = [
	{"who": "Найджел Браун", "what": "ушёл из Mega-Press в Console Gazette", "year": 1985},
	{"who": "Гарри Хейзман", "what": "пришёл в 8-Bit Hero из фриланса", "year": 1984},
	{"who": "Григор Калинин", "what": "основал колонку в Pixel & Print", "year": 1985},
]

# Derived per-publication web/stream/critic descriptors. Indexed by publication
# id. Mirrors PressRoom.jsx PUBLICATIONS reference — used when AntigravityContent
# has no aggregator/stream data of its own.
const PUB_DERIVED: Dictionary = {
	"pub_igrotekhnika": {
		"domain": "igrotech.ru", "visits": "1.2M/мес", "web_score": 78,
		"handle": "@igrotech", "subs": "480K", "views": "120K", "live": false,
		"critic_lead": "Хольгер Шмидт", "critic_arch": "грубый объективист",
	},
	"pub_mega_press": {
		"domain": "mega-press.de", "visits": "3.4M/мес", "web_score": 71,
		"handle": "@megapress", "subs": "1.8M", "views": "540K", "live": true,
		"critic_lead": "", "critic_arch": "ищут звезду после ухода Найджела",
	},
	"pub_console_gazette": {
		"domain": "consolegazette.co.uk", "visits": "820K/мес", "web_score": 74,
		"handle": "@cgazette", "subs": "610K", "views": "95K", "live": false,
		"critic_lead": "Найджел Браун", "critic_arch": "циничный англичанин",
	},
	"pub_8bit_hero": {
		"domain": "8bithero.jp", "visits": "340K/мес", "web_score": 83,
		"handle": "@8bithero", "subs": "290K", "views": "210K", "live": true,
		"critic_lead": "Гарри Хейзман", "critic_arch": "ностальгик ретро",
	},
	"pub_pixel_print": {
		"domain": "pixelandprint.net", "visits": "210K/мес", "web_score": 66,
		"handle": "@pixelprint", "subs": "155K", "views": "48K", "live": false,
		"critic_lead": "Григор Калинин", "critic_arch": "академический разборщик",
	},
}

# Live stream rail — chat lines fallback. Used only when
# AntigravityContent.team_replies_by_category["world"] is empty (content pack
# not loaded yet). The live build resolves the chat in _resolve_stream_chat()
# below — closes the P34 stream-chat debt.
const STREAM_CHAT_FALLBACK: Array[Dictionary] = [
	{"handle": "retro_andy", "color_key": "blue", "text": "это же чистый шедевр"},
	{"handle": "nova_plays", "color_key": "magenta", "text": "саундтрек 10/10"},
	{"handle": "kotik", "color_key": "lime", "text": "уже предзаказал коллекционку"},
]

# Chat handle colors cycle through these in order — keeps the visual rhythm of
# blue/magenta/lime stripes of the placeholder.
const STREAM_CHAT_COLORS: Array[String] = ["blue", "magenta", "lime"]

var _publications: Array = []
var _scrim: ColorRect
var _medium: String = "print"
var _content_root: VBoxContainer
var _side_panel: PanelContainer
var _kicker_label: Label
var _title_label: Label
var _sub_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parent_size: Vector2 = get_parent_area_size()
	if parent_size.x > 0 and parent_size.y > 0:
		set_deferred("size", parent_size)
	_load_publications()
	_resolve_medium()
	_build_layout()


func _load_publications() -> void:
	var path := "res://data/publications.json"
	if not FileAccess.file_exists(path):
		push_warning("PressRoom: publications.json not found at %s" % path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("PressRoom: cannot open publications.json")
		return
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not parsed is Dictionary:
		push_warning("PressRoom: failed to parse publications.json")
		return
	_publications = Array((parsed as Dictionary).get("publications", []))


# Reads the current era id from EraManager and picks the matching medium.
# Defaults to "print" for eras not listed in ERA_TO_MEDIUM (safe for prologue
# / null era state).
func _resolve_medium() -> void:
	var era: Dictionary = EraManager.current_era()
	var era_id: String = String(era.get("id", ""))
	_medium = String(ERA_TO_MEDIUM.get(era_id, "print"))


func _build_layout() -> void:
	# Scrim — ink 50%, click dismisses.
	_scrim = ColorRect.new()
	_scrim.color = Color(Colors.INK.r, Colors.INK.g, Colors.INK.b, 0.5)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)
	var scrim_btn := Button.new()
	scrim_btn.flat = true
	scrim_btn.focus_mode = Control.FOCUS_NONE
	scrim_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim_btn.pressed.connect(_dismiss)
	_scrim.add_child(scrim_btn)

	# Main panel — centred large card.
	var panel_wrap := CenterContainer.new()
	panel_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel_wrap)

	var outer_panel := PanelContainer.new()
	outer_panel.theme_type_variation = "CardLg"
	outer_panel.custom_minimum_size = Vector2(1200, 720)
	outer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_wrap.add_child(outer_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	outer_panel.add_child(vbox)

	_build_header(vbox)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# URL bar only for web medium.
	if _medium == "web":
		vbox.add_child(_build_url_bar())

	# Two columns: publication content stream + medium-specific side rail.
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_4)
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(hbox)

	_build_content_column(hbox)
	_build_side_rail_column(hbox)


# Header with kicker, title and subtitle — all medium-aware. Mirrors
# MEDIUM_HEAD in PressRoom.jsx.
func _build_header(parent: VBoxContainer) -> void:
	var head_hbox := HBoxContainer.new()
	parent.add_child(head_hbox)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	head_hbox.add_child(title_vbox)

	_kicker_label = Label.new()
	_kicker_label.theme_type_variation = "xs"
	_kicker_label.text = _medium_kicker()
	_kicker_label.add_theme_color_override("font_color", Colors.INK_FAINT)
	title_vbox.add_child(_kicker_label)

	_title_label = Label.new()
	_title_label.theme_type_variation = "h1"
	_title_label.text = _medium_title()
	title_vbox.add_child(_title_label)

	_sub_label = Label.new()
	_sub_label.theme_type_variation = "body"
	_sub_label.text = _medium_subtitle()
	_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sub_label.add_theme_color_override("font_color", Colors.INK_SOFT)
	head_hbox.add_child(_sub_label)

	var close_btn := Button.new()
	close_btn.text = "✕ Закрыть"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_dismiss)
	head_hbox.add_child(close_btn)


func _medium_kicker() -> String:
	match _medium:
		"web":
			return "АГРЕГАТОР ОБЗОРОВ"
		"stream":
			return "СТРИМЫ И КРЕАТОРЫ"
		_:
			return "ПЕЧАТНАЯ ПРЕССА"


func _medium_title() -> String:
	match _medium:
		"web":
			return "Метаскор"
		"stream":
			return "Обзоры"
		_:
			return "Пресса"


func _medium_subtitle() -> String:
	var count: int = _publications.size()
	match _medium:
		"web":
			return "%d изданий онлайн · средний балл по сети · клики решают." % count
		"stream":
			return "%d каналов в эфире · подписчики и просмотры · хайп живёт в чате." % count
		_:
			return "%d изданий активны · критики и их обзоры твоих игр." % count


# ----------------------------------------------------------------------------
# URL bar (web only)
# ----------------------------------------------------------------------------

func _build_url_bar() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_3)
	panel.add_child(hbox)

	# Traffic-light dots: red, mustard, lime.
	var dots := HBoxContainer.new()
	dots.add_theme_constant_override("separation", Spacing.SPACE_1)
	for c in [Colors.MAGENTA_2, Colors.MUSTARD, Colors.LIME_2]:
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(10, 10)
		dot.color = c
		dots.add_child(dot)
	hbox.add_child(dots)

	var url_lbl := Label.new()
	url_lbl.theme_type_variation = "mono"
	url_lbl.text = "http://обзоры.сеть/студия — рейтинг по %d изданиям" % _publications.size()
	url_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	url_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	hbox.add_child(url_lbl)

	return panel


# ----------------------------------------------------------------------------
# Content column — publications stream
# ----------------------------------------------------------------------------

func _build_content_column(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)

	_content_root = VBoxContainer.new()
	_content_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_root.add_theme_constant_override("separation", Spacing.SPACE_3)
	scroll.add_child(_content_root)

	# Build a card per publication using the medium-specific builder.
	for pub in _publications:
		if not pub is Dictionary:
			continue
		var card: Control
		match _medium:
			"web":
				card = _build_pub_card_web(pub)
			"stream":
				card = _build_pub_card_stream(pub)
			_:
				card = _build_pub_card_print(pub)
		_content_root.add_child(card)


# ----------------------------------------------------------------------------
# Publication card — PRINT (magazine masthead)
# ----------------------------------------------------------------------------

func _build_pub_card_print(pub: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardLg"

	# Two-column inner layout. Left: 8px color bar. Right: masthead + body.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	card.add_child(row)

	# Color bar (publication accent color).
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(8, 0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.color = _parse_pub_color(pub)
	row.add_child(bar)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", Spacing.SPACE_2)
	row.add_child(body)

	# Masthead row: name + critic roster on right.
	var masthead := HBoxContainer.new()
	body.add_child(masthead)

	var head_left := VBoxContainer.new()
	head_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_left.add_theme_constant_override("separation", Spacing.SPACE_1)
	masthead.add_child(head_left)

	# Big serif-feel masthead via h1 variation. Caps for newspaper register.
	# EXPAND_FILL keeps the masthead reaching the right edge of head_left so
	# the critic roster stays pinned and long names don't leave a dead gap.
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h2"
	name_lbl.text = String(pub.get("name", "?")).to_upper()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head_left.add_child(name_lbl)

	var tagline_lbl := Label.new()
	tagline_lbl.theme_type_variation = "small"
	tagline_lbl.text = String(pub.get("tagline", ""))
	tagline_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	head_left.add_child(tagline_lbl)

	# Origin / circulation / influence — masthead meta strip, mono.
	var meta_strip := HBoxContainer.new()
	meta_strip.add_theme_constant_override("separation", Spacing.SPACE_4)
	head_left.add_child(meta_strip)

	var origin_lbl := Label.new()
	origin_lbl.theme_type_variation = "mono"
	origin_lbl.text = String(pub.get("origin", ""))
	origin_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(origin_lbl)

	var circ_lbl := Label.new()
	circ_lbl.theme_type_variation = "mono"
	circ_lbl.text = "тираж %s" % _format_circulation(int(pub.get("circulation", 0)))
	circ_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(circ_lbl)

	var influence_lbl := Label.new()
	influence_lbl.theme_type_variation = "mono"
	influence_lbl.text = "влияние ×%.2f" % float(pub.get("influence_multiplier", 1.0))
	influence_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(influence_lbl)

	# Right column: critic portrait.
	masthead.add_child(_make_critic_roster(pub, "print"))

	# Editorial policy.
	var policy_lbl := Label.new()
	policy_lbl.theme_type_variation = "body"
	policy_lbl.text = String(pub.get("editorial_policy", ""))
	policy_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	policy_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	body.add_child(policy_lbl)

	# Genre chips.
	body.add_child(_make_genre_chips(pub))

	return card


# ----------------------------------------------------------------------------
# Publication card — WEB (aggregator portal row)
# ----------------------------------------------------------------------------

func _build_pub_card_web(pub: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_4)
	card.add_child(row)

	# Meta-score color square.
	var derived: Dictionary = PUB_DERIVED.get(String(pub.get("id", "")), {})
	var score: int = int(derived.get("web_score", 70))
	row.add_child(_make_score_square(score, 64))

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", Spacing.SPACE_1)
	row.add_child(body)

	# Name + domain.
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	body.add_child(name_row)

	# EXPAND_FILL pushes the domain pill to the right edge of name_row even
	# when the publication name is short. Closes the P34 pill-width debt.
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = String(pub.get("name", "?"))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_lbl)

	var domain_lbl := Label.new()
	domain_lbl.theme_type_variation = "mono"
	domain_lbl.text = String(derived.get("domain", "—"))
	domain_lbl.add_theme_color_override("font_color", Colors.BLUE_2)
	domain_lbl.size_flags_horizontal = Control.SIZE_SHRINK_END
	name_row.add_child(domain_lbl)

	# Visits / tagline strip.
	var meta_strip := HBoxContainer.new()
	meta_strip.add_theme_constant_override("separation", Spacing.SPACE_4)
	body.add_child(meta_strip)

	var visits_lbl := Label.new()
	visits_lbl.theme_type_variation = "mono"
	visits_lbl.text = "посещаемость %s" % String(derived.get("visits", "—"))
	visits_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(visits_lbl)

	var tagline_lbl := Label.new()
	tagline_lbl.theme_type_variation = "small"
	tagline_lbl.text = String(pub.get("tagline", ""))
	tagline_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(tagline_lbl)

	# Editorial policy + chips.
	var policy_lbl := Label.new()
	policy_lbl.theme_type_variation = "body"
	policy_lbl.text = String(pub.get("editorial_policy", ""))
	policy_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	policy_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	body.add_child(policy_lbl)

	body.add_child(_make_genre_chips(pub))

	# Right roster (critic name + arch + handle hint).
	row.add_child(_make_critic_roster(pub, "web"))

	return card


# ----------------------------------------------------------------------------
# Publication card — STREAM (creator channel)
# ----------------------------------------------------------------------------

func _build_pub_card_stream(pub: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_4)
	card.add_child(row)

	# Video thumbnail (color-filled aspect ratio container).
	var derived: Dictionary = PUB_DERIVED.get(String(pub.get("id", "")), {})
	row.add_child(_make_video_thumb(pub, derived))

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", Spacing.SPACE_1)
	row.add_child(body)

	# Channel name + handle.
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	body.add_child(name_row)

	# EXPAND_FILL pushes the @handle pill to the right edge of name_row even
	# when the publication name is short. Closes the P34 pill-width debt.
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = String(pub.get("name", "?"))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_lbl)

	var handle_lbl := Label.new()
	handle_lbl.theme_type_variation = "mono"
	handle_lbl.text = String(derived.get("handle", "@—"))
	handle_lbl.add_theme_color_override("font_color", Colors.MAGENTA_2)
	handle_lbl.size_flags_horizontal = Control.SIZE_SHRINK_END
	name_row.add_child(handle_lbl)

	# Subs / views strip.
	var meta_strip := HBoxContainer.new()
	meta_strip.add_theme_constant_override("separation", Spacing.SPACE_4)
	body.add_child(meta_strip)

	var subs_lbl := Label.new()
	subs_lbl.theme_type_variation = "mono"
	subs_lbl.text = "%s подписчиков" % String(derived.get("subs", "—"))
	subs_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(subs_lbl)

	var views_lbl := Label.new()
	views_lbl.theme_type_variation = "mono"
	var live: bool = bool(derived.get("live", false))
	var views_str: String = String(derived.get("views", "—"))
	views_lbl.text = ("%s смотрят" % views_str) if live else ("%s просмотров" % views_str)
	views_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	meta_strip.add_child(views_lbl)

	# Policy + genre chips.
	var policy_lbl := Label.new()
	policy_lbl.theme_type_variation = "body"
	policy_lbl.text = String(pub.get("editorial_policy", ""))
	policy_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	policy_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	body.add_child(policy_lbl)

	body.add_child(_make_genre_chips(pub))

	row.add_child(_make_critic_roster(pub, "stream"))

	return card


# ----------------------------------------------------------------------------
# Shared cell helpers
# ----------------------------------------------------------------------------

# Parses publication color from "#RRGGBB" string, falls back to MUSTARD.
func _parse_pub_color(pub: Dictionary) -> Color:
	var raw: String = String(pub.get("color", ""))
	if raw.is_empty():
		return Colors.MUSTARD
	return Color(raw)


# Metascore-style color square. Color picked by score band — mirrors scoreBg()
# in PressRoom.jsx (>=80 lime, >=70 mustard, >=55 orange, else magenta).
func _make_score_square(score: int, size_px: int) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(size_px, size_px)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = _score_color(score)
	panel.add_child(bg)

	var lbl := Label.new()
	lbl.theme_type_variation = "h2"
	lbl.text = str(score)
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", Color.WHITE)
	panel.add_child(lbl)

	return panel


func _score_color(score: int) -> Color:
	if score >= 80:
		return Colors.LIME_2
	if score >= 70:
		return Colors.MUSTARD_2
	if score >= 55:
		return Colors.ORANGE
	return Colors.MAGENTA_2


# Genre chips: positive (preferred_genres) + negative (disliked_patterns).
func _make_genre_chips(pub: Dictionary) -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_1)

	var pos: Array = Array(pub.get("preferred_genres", []))
	var neg: Array = Array(pub.get("disliked_patterns", []))

	for g in pos:
		hbox.add_child(_make_chip("+ %s" % String(g), Colors.LIME_TINT, Colors.INK))
	for g in neg:
		hbox.add_child(_make_chip("− %s" % String(g), Colors.MAGENTA_TINT, Colors.MAGENTA_2))

	# If both lists empty, drop a quiet placeholder so the row keeps height.
	if pos.is_empty() and neg.is_empty():
		var quiet := Label.new()
		quiet.theme_type_variation = "small"
		quiet.text = "без выраженных предпочтений"
		quiet.add_theme_color_override("font_color", Colors.INK_FAINT)
		hbox.add_child(quiet)

	return hbox


func _make_chip(text: String, bg_color: Color, fg_color: Color) -> Control:
	var panel := PanelContainer.new()

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = bg_color
	panel.add_child(bg)

	var lbl := Label.new()
	lbl.theme_type_variation = "mono"
	lbl.text = text
	lbl.add_theme_color_override("font_color", fg_color)
	panel.add_child(lbl)

	return panel


# Critic roster cell — name + archetype + initial avatar. Style varies by
# medium: print uses ink border, web uses domain accent, stream uses glow.
func _make_critic_roster(pub: Dictionary, style: String) -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", Spacing.SPACE_2)

	var pub_id: String = String(pub.get("id", ""))
	var derived: Dictionary = PUB_DERIVED.get(pub_id, {})

	# Try to find a live critic from CriticsManager whose publication_id matches.
	# Fall back to PUB_DERIVED if none — happens early in game / before critics
	# are generated.
	var critic_name: String = ""
	var critic_arch: String = ""
	var found_critic: Dictionary = {}
	# CriticsManager is a static class_name service — always available, no guard.
	CriticsManager.ensure_generated()
	for c in GameState.critics:
		if not c is Dictionary:
			continue
		var cid: String = String(c.get("id", ""))
		if CriticsManager.get_publication_id(cid) == pub_id:
			found_critic = c
			critic_name = String(c.get("name", ""))
			critic_arch = String(c.get("archetype", ""))
			break

	if critic_name.is_empty():
		critic_name = String(derived.get("critic_lead", ""))
		critic_arch = String(derived.get("critic_arch", ""))

	var vacant: bool = critic_name.is_empty()

	# Text block (name + archetype, right-aligned).
	var text_vbox := VBoxContainer.new()
	text_vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	hbox.add_child(text_vbox)

	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "h3"
	name_lbl.text = "вакансия" if vacant else critic_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if vacant:
		name_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	text_vbox.add_child(name_lbl)

	var arch_lbl := Label.new()
	arch_lbl.theme_type_variation = "small"
	arch_lbl.text = critic_arch
	arch_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	arch_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	text_vbox.add_child(arch_lbl)

	# Stream-only: @handle under archetype.
	if style == "stream":
		var handle_lbl := Label.new()
		handle_lbl.theme_type_variation = "mono"
		handle_lbl.text = String(derived.get("handle", ""))
		handle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		handle_lbl.add_theme_color_override("font_color", Colors.MAGENTA_2)
		text_vbox.add_child(handle_lbl)

	# Avatar — real portrait with era treatment (closes P34 stream-critic debt).
	# Stream wraps it in a circular mask with a magenta glow ring; print/web
	# keep the square frame from the source spec.
	hbox.add_child(_make_critic_portrait(critic_name, _parse_pub_color(pub), style, vacant, found_critic))

	return hbox


# Critic portrait — real face with per-era treatment instead of the P34
# letter-on-square placeholder. critic_dict is the live critic record (may be
# empty for vacant slots / before CriticsManager generates anyone).
#
# Portrait source: critic_dict.portrait_path / avatar_path when present,
# otherwise a deterministic pick from the staff avatar pool keyed by critic id
# (the legacy room's avatar hashing scheme, kept here verbatim). Era treatment goes through
# EraAvatarTreat when its module is on disk (Stream A); without it we still
# render the portrait, just without the shader.
func _make_critic_portrait(critic_name: String, accent: Color, style: String, vacant: bool, critic_dict: Dictionary) -> Control:
	var size_px: int = 48
	if style == "stream":
		size_px = 56

	# Outer holder. For stream we want the magenta glow to sit underneath the
	# rounded portrait, so the holder stays a plain Control and stylebox layers
	# are added below.
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(size_px, size_px)

	# Vacant slot — keep the paper square with "?" mark. No portrait, no
	# era treatment (there's nobody to age).
	if vacant:
		var vacant_bg := ColorRect.new()
		vacant_bg.color = Colors.PAPER_3
		vacant_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.add_child(vacant_bg)
		var vacant_lbl := Label.new()
		vacant_lbl.theme_type_variation = "h2"
		vacant_lbl.text = "?"
		vacant_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
		vacant_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		vacant_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vacant_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		holder.add_child(vacant_lbl)
		return holder

	# Stream: magenta glow ring beneath the avatar. The ring sits 2 px outside
	# the rounded portrait — same look the P34 placeholder shimmered for.
	if style == "stream":
		var glow := ColorRect.new()
		glow.color = Colors.MAGENTA
		glow.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.add_child(glow)

	# Resolve portrait texture — explicit field on the critic if data carries
	# one, otherwise deterministic pick from the staff pool.
	var portrait_path: String = ""
	if not critic_dict.is_empty():
		portrait_path = String(critic_dict.get("portrait_path", critic_dict.get("avatar_path", "")))
	if portrait_path.is_empty():
		portrait_path = _critic_pool_portrait(critic_dict.get("id", critic_name))
	var tex: Texture2D = null
	if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
		tex = load(portrait_path)

	# Portrait frame. For stream we mask to a circle via clip_contents + a
	# rounded StyleBox on a Panel; for print/web we keep a flat TextureRect.
	if style == "stream":
		var frame := Panel.new()
		frame.anchor_left = 0
		frame.anchor_top = 0
		frame.anchor_right = 1
		frame.anchor_bottom = 1
		frame.offset_left = 3
		frame.offset_top = 3
		frame.offset_right = -3
		frame.offset_bottom = -3
		var round_box := StyleBoxFlat.new()
		round_box.bg_color = accent
		var radius: int = int((size_px - 6) / 2.0)
		round_box.corner_radius_top_left = radius
		round_box.corner_radius_top_right = radius
		round_box.corner_radius_bottom_left = radius
		round_box.corner_radius_bottom_right = radius
		frame.add_theme_stylebox_override("panel", round_box)
		frame.clip_contents = true
		holder.add_child(frame)
		if tex != null:
			var portrait := TextureRect.new()
			portrait.texture = tex
			portrait.set_anchors_preset(Control.PRESET_FULL_RECT)
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			frame.add_child(portrait)
			_apply_era_treatment(portrait)
		else:
			# Texture missing — fall back to the initial letter on the accent
			# fill so the row never looks empty.
			_add_letter_label(frame, critic_name)
	else:
		var bg := ColorRect.new()
		bg.color = accent
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.add_child(bg)
		if tex != null:
			var portrait_square := TextureRect.new()
			portrait_square.texture = tex
			portrait_square.set_anchors_preset(Control.PRESET_FULL_RECT)
			portrait_square.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait_square.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			holder.add_child(portrait_square)
			_apply_era_treatment(portrait_square)
		else:
			_add_letter_label(holder, critic_name)

	# Age overlay — critics live outside the Employee model and don't carry a
	# hired_era_id today. Without that we skip aging by design (kickoff: better
	# no overlay than wrong one). When critic data starts tracking first-seen
	# era, EraAvatarTreat.attach_age_overlay will pick it up automatically.
	return holder


# Centred initial letter on the parent frame — fallback when no portrait
# texture is available. White INK for visibility on the publication accent.
func _add_letter_label(parent: Control, critic_name: String) -> void:
	var lbl := Label.new()
	lbl.theme_type_variation = "h2"
	lbl.text = critic_name.left(1).to_upper()
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(lbl)


# Applies the current-era shader to the portrait via EraAvatarTreat.apply_to.
# Guarded against Stream A landing late — if the module isn't on disk yet the
# portrait renders untreated rather than crashing the press room.
func _apply_era_treatment(target: CanvasItem) -> void:
	if not ResourceLoader.exists("res://scripts/ui/era_avatar_treat.gd"):
		return
	var era_id: String = String(EraManager.current_era().get("id", ""))
	if era_id.is_empty():
		return
	EraAvatarTreat.apply_to(target, era_id)


# Deterministic portrait pick from the staff pool, keyed by critic id (or name
# when id is missing). Mirrors the legacy room's avatar hashing scheme
# so the same critic always lands on the same face across reloads.
func _critic_pool_portrait(seed_value) -> String:
	const CRITIC_POOL: Array[String] = [
		"res://assets/generated/characters/avatar_staff_writer_f_01.png",
		"res://assets/generated/characters/avatar_staff_designer_f_02.png",
		"res://assets/generated/characters/avatar_staff_coder_m_02.png",
		"res://assets/generated/characters/avatar_staff_artist_f_02.png",
		"res://assets/generated/characters/avatar_staff_junior_m_02.png",
		"res://assets/generated/characters/avatar_staff_sound_m_02.png",
	]
	var seed_str: String = String(seed_value)
	var h: int = 0
	for c in seed_str:
		h = (h * 31 + c.unicode_at(0)) % 0x7FFFFFFF
	for i in CRITIC_POOL.size():
		var p: String = CRITIC_POOL[(h + i) % CRITIC_POOL.size()]
		if ResourceLoader.exists(p):
			return p
	return ""


# Stream video thumbnail — 120×72 colored panel with LIVE/VOD badge.
func _make_video_thumb(pub: Dictionary, derived: Dictionary) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(120, 72)

	var fill := ColorRect.new()
	fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	fill.color = _parse_pub_color(pub)
	holder.add_child(fill)

	# Play triangle — three-vertex polygon centred on the thumb. Drawing via
	# Control._draw would couple it to redraw; static Polygon2D is enough.
	var tri := Polygon2D.new()
	tri.polygon = PackedVector2Array([Vector2(50, 26), Vector2(50, 46), Vector2(72, 36)])
	tri.color = Colors.PAPER_2
	holder.add_child(tri)

	# LIVE / VOD badge in top-left.
	var live: bool = bool(derived.get("live", false))
	var badge_panel := PanelContainer.new()
	badge_panel.position = Vector2(6, 6)

	var badge_bg := ColorRect.new()
	badge_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	badge_bg.color = Colors.MAGENTA if live else Colors.INK
	badge_panel.add_child(badge_bg)

	var badge_lbl := Label.new()
	badge_lbl.theme_type_variation = "mono"
	badge_lbl.text = "● LIVE" if live else "VOD"
	badge_lbl.add_theme_color_override("font_color", Color.WHITE)
	badge_panel.add_child(badge_lbl)

	holder.add_child(badge_panel)

	return holder


# ----------------------------------------------------------------------------
# Side rail
# ----------------------------------------------------------------------------

func _build_side_rail_column(parent: HBoxContainer) -> void:
	_side_panel = PanelContainer.new()
	_side_panel.theme_type_variation = "CardLg"
	_side_panel.custom_minimum_size = Vector2(340, 0)
	_side_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_side_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_side_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_panel.add_child(scroll)

	var rail := VBoxContainer.new()
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail.add_theme_constant_override("separation", Spacing.SPACE_3)
	scroll.add_child(rail)

	match _medium:
		"web":
			_build_rail_web(rail)
		"stream":
			_build_rail_stream(rail)
		_:
			_build_rail_print(rail)


# Print rail: journalist transfers + latest reviews.
func _build_rail_print(rail: VBoxContainer) -> void:
	var trans_head := Label.new()
	trans_head.theme_type_variation = "xs"
	trans_head.text = "ПЕРЕХОДЫ"
	rail.add_child(trans_head)

	var trans_panel := PanelContainer.new()
	trans_panel.theme_type_variation = "Card"
	rail.add_child(trans_panel)

	var trans_box := VBoxContainer.new()
	trans_box.add_theme_constant_override("separation", Spacing.SPACE_2)
	trans_panel.add_child(trans_box)

	var trans_sub := Label.new()
	trans_sub.theme_type_variation = "mono"
	trans_sub.text = "Журналисты меняют издания"
	trans_sub.add_theme_color_override("font_color", Colors.INK_FAINT)
	trans_box.add_child(trans_sub)

	for t in LORE_TRANSITIONS:
		var line_row := HBoxContainer.new()
		line_row.add_theme_constant_override("separation", Spacing.SPACE_2)

		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(10, 10)
		dot.color = Colors.MUSTARD
		line_row.add_child(dot)

		var text_lbl := Label.new()
		text_lbl.theme_type_variation = "small"
		text_lbl.text = "%s → %s · %d" % [
			String(t.get("who", "")),
			String(t.get("what", "")),
			int(t.get("year", 0)),
		]
		text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line_row.add_child(text_lbl)

		trans_box.add_child(line_row)

	# Latest reviews — pulls from CriticsManager.get_last_reviews per critic.
	var rev_head := Label.new()
	rev_head.theme_type_variation = "xs"
	rev_head.text = "СВЕЖИЕ ОБЗОРЫ"
	rail.add_child(rev_head)

	var reviews: Array = _collect_recent_reviews()
	if reviews.is_empty():
		var quiet := Label.new()
		quiet.theme_type_variation = "small"
		quiet.text = "Рецензий пока нет. Выпусти первую игру."
		quiet.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		quiet.add_theme_color_override("font_color", Colors.INK_FAINT)
		rail.add_child(quiet)
	else:
		for rev in reviews:
			rail.add_child(_build_review_card(rev))


# Web rail: aggregate score + leaderboard.
func _build_rail_web(rail: VBoxContainer) -> void:
	var head := Label.new()
	head.theme_type_variation = "xs"
	head.text = "МЕТАСКОР"
	rail.add_child(head)

	# Aggregate average.
	var agg_panel := PanelContainer.new()
	agg_panel.theme_type_variation = "Card"
	rail.add_child(agg_panel)

	var agg_row := HBoxContainer.new()
	agg_row.add_theme_constant_override("separation", Spacing.SPACE_3)
	agg_panel.add_child(agg_row)

	var avg_score: int = _avg_web_score()
	var avg_lbl := Label.new()
	avg_lbl.theme_type_variation = "h1"
	avg_lbl.text = str(avg_score)
	avg_lbl.add_theme_color_override("font_color", _score_color(avg_score))
	agg_row.add_child(avg_lbl)

	var agg_meta := VBoxContainer.new()
	agg_meta.add_theme_constant_override("separation", Spacing.SPACE_1)
	agg_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	agg_row.add_child(agg_meta)

	var meta_top := Label.new()
	meta_top.theme_type_variation = "body"
	meta_top.text = "средний балл сети"
	agg_meta.add_child(meta_top)

	var meta_bot := Label.new()
	meta_bot.theme_type_variation = "mono"
	meta_bot.text = "по %d изданиям" % _publications.size()
	meta_bot.add_theme_color_override("font_color", Colors.INK_FAINT)
	agg_meta.add_child(meta_bot)

	# Leaderboard.
	var board_head := Label.new()
	board_head.theme_type_variation = "xs"
	board_head.text = "ЛИДЕРБОРД"
	rail.add_child(board_head)

	var ranked: Array = _publications.duplicate()
	ranked.sort_custom(func(a, b):
		var sa: int = int(PUB_DERIVED.get(String(a.get("id", "")), {}).get("web_score", 0))
		var sb: int = int(PUB_DERIVED.get(String(b.get("id", "")), {}).get("web_score", 0))
		return sa > sb
	)

	for i in ranked.size():
		var pub: Dictionary = ranked[i]
		rail.add_child(_make_leaderboard_row(i + 1, pub))


# Stream rail: trending clips + live chat box.
func _build_rail_stream(rail: VBoxContainer) -> void:
	var head := Label.new()
	head.theme_type_variation = "xs"
	head.text = "СЕЙЧАС В ТРЕНДЕ"
	rail.add_child(head)

	var clips: Array = _pick_trend_clips()
	for clip in clips:
		rail.add_child(_make_trend_clip(clip))

	# Live chat.
	var chat_head := Label.new()
	chat_head.theme_type_variation = "xs"
	chat_head.text = "ЧАТ ХАЙПИТ"
	rail.add_child(chat_head)

	var chat_panel := PanelContainer.new()
	chat_panel.theme_type_variation = "Card"
	rail.add_child(chat_panel)

	var chat_box := VBoxContainer.new()
	chat_box.add_theme_constant_override("separation", Spacing.SPACE_1)
	chat_panel.add_child(chat_box)

	for line in _resolve_stream_chat():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", Spacing.SPACE_1)

		var handle_lbl := Label.new()
		handle_lbl.theme_type_variation = "mono"
		handle_lbl.text = "%s:" % String(line.get("handle", ""))
		handle_lbl.add_theme_color_override("font_color", _chat_color(String(line.get("color_key", ""))))
		row.add_child(handle_lbl)

		var text_lbl := Label.new()
		text_lbl.theme_type_variation = "small"
		text_lbl.text = String(line.get("text", ""))
		text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text_lbl)

		chat_box.add_child(row)


# Pulls a deterministic chat strip from AntigravityContent.team_replies under
# category=world. Falls back to STREAM_CHAT_FALLBACK when the content pack has
# no world chatter loaded — keeps the panel from going empty in early loads.
# Determinism: drawn through GameState.events_rng so a sweep replay produces
# the same chat strip on every visit.
func _resolve_stream_chat() -> Array:
	var pool: Array = []
	if AntigravityContent != null:
		var by_cat: Dictionary = AntigravityContent.team_replies_by_category
		if by_cat.has("world"):
			pool = Array(by_cat["world"])
	if pool.is_empty():
		return STREAM_CHAT_FALLBACK

	# How many lines to show — 4 to 8, deterministic via events_rng.
	var rng: RandomNumberGenerator = GameState.events_rng
	var count: int = clamp(rng.randi_range(4, 8), 1, pool.size())

	# Sample `count` unique entries with a deterministic Fisher-Yates pass on
	# index list — preserves rng state across other consumers.
	var indices: Array = []
	for i in pool.size():
		indices.append(i)
	for i in range(indices.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = indices[i]
		indices[i] = indices[j]
		indices[j] = tmp

	var lines: Array = []
	for k in count:
		var item: Dictionary = pool[indices[k]]
		var text: String = String(item.get("text", "")).strip_edges()
		if text.is_empty():
			continue
		# Anonymise the speaker — world chatter is a viewer-side voice, not the
		# studio team. Hash from the entry id so the same reply always lands on
		# the same handle across reloads.
		var id_seed: String = String(item.get("id", text))
		var handle: String = "@viewer_%s" % _handle_hash(id_seed)
		var color_key: String = STREAM_CHAT_COLORS[k % STREAM_CHAT_COLORS.size()]
		lines.append({"handle": handle, "color_key": color_key, "text": text})

	if lines.is_empty():
		return STREAM_CHAT_FALLBACK
	return lines


# Stable 4-char lowercase hex from any seed string — used to anonymise team
# reply ids into @viewer_xxxx handles for the live chat rail.
func _handle_hash(seed_value: String) -> String:
	var h: int = 0
	for c in seed_value:
		h = (h * 31 + c.unicode_at(0)) & 0xFFFFFFFF
	return "%04x" % (h & 0xFFFF)


func _chat_color(key: String) -> Color:
	match key:
		"blue":
			return Colors.BLUE_2
		"magenta":
			return Colors.MAGENTA_2
		"lime":
			return Colors.LIME_2
		_:
			return Colors.INK_SOFT


# Leaderboard row for web rail: rank, publication name, score chip.
func _make_leaderboard_row(rank: int, pub: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_3)
	panel.add_child(row)

	var rank_lbl := Label.new()
	rank_lbl.theme_type_variation = "mono"
	rank_lbl.text = str(rank)
	rank_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	row.add_child(rank_lbl)

	var name_lbl := Label.new()
	name_lbl.theme_type_variation = "body"
	name_lbl.text = String(pub.get("name", "?"))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lbl)

	var derived: Dictionary = PUB_DERIVED.get(String(pub.get("id", "")), {})
	var score: int = int(derived.get("web_score", 70))
	row.add_child(_make_score_square(score, 36))

	return panel


# Trend clip card: small thumb + title + meta.
func _make_trend_clip(clip: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Spacing.SPACE_2)
	panel.add_child(row)

	# Thumb — small (76×46).
	var thumb := Control.new()
	thumb.custom_minimum_size = Vector2(76, 46)

	var fill := ColorRect.new()
	fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	fill.color = Colors.MAGENTA
	thumb.add_child(fill)

	var tri := Polygon2D.new()
	tri.polygon = PackedVector2Array([Vector2(32, 17), Vector2(32, 29), Vector2(46, 23)])
	tri.color = Colors.PAPER_2
	thumb.add_child(tri)

	if bool(clip.get("live", false)):
		var live_lbl := Label.new()
		live_lbl.theme_type_variation = "mono"
		live_lbl.text = "● LIVE"
		live_lbl.position = Vector2(4, 28)
		live_lbl.add_theme_color_override("font_color", Color.WHITE)
		thumb.add_child(live_lbl)

	row.add_child(thumb)

	# Title + meta column.
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", Spacing.SPACE_1)
	row.add_child(col)

	var title_lbl := Label.new()
	title_lbl.theme_type_variation = "body"
	title_lbl.text = String(clip.get("title", ""))
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title_lbl)

	var meta_lbl := Label.new()
	meta_lbl.theme_type_variation = "mono"
	meta_lbl.text = "%s · %s %s" % [
		String(clip.get("channel", "")),
		String(clip.get("views", "")),
		"смотрят" if bool(clip.get("live", false)) else "просм.",
	]
	meta_lbl.add_theme_color_override("font_color", Colors.INK_FAINT)
	col.add_child(meta_lbl)

	return panel


# Picks 3 trending clips. Tries AntigravityContent.trends for the current year
# first (title field for headline), falls back to era-agnostic placeholder set
# so the rail never goes empty.
func _pick_trend_clips() -> Array:
	var year: int = TimeManager.get_year() if TimeManager.has_method("get_year") else 1995
	var raw: Array = AntigravityContent.trends if AntigravityContent != null else []
	var sample: Array = []
	for tr in raw:
		if not tr is Dictionary:
			continue
		if int(tr.get("year", -1)) == year:
			sample.append(tr)
		if sample.size() >= 3:
			break

	# Map Antigravity trend records to clip shape.
	var clips: Array = []
	for tr in sample:
		clips.append({
			"title": String(tr.get("text", tr.get("title", "тренд недели"))),
			"channel": "@trend",
			"views": "120K",
			"live": bool((int(tr.get("weight", 0)) % 2) == 0),
		})

	if clips.size() < 3:
		var fallback: Array = [
			{"title": "Спидран по последнему релизу", "channel": "@8bithero", "views": "210K", "live": true},
			{"title": "Реакция на финал (без спойлеров)", "channel": "@megapress", "views": "540K", "live": true},
			{"title": "Честный обзор: стоит ли?", "channel": "@cgazette", "views": "95K", "live": false},
		]
		for fc in fallback:
			if clips.size() >= 3:
				break
			clips.append(fc)
	return clips


# Average web score across publications — used as aggregate metascore.
func _avg_web_score() -> int:
	if _publications.is_empty():
		return 0
	var total: int = 0
	var count: int = 0
	for pub in _publications:
		if not pub is Dictionary:
			continue
		var derived: Dictionary = PUB_DERIVED.get(String(pub.get("id", "")), {})
		total += int(derived.get("web_score", 70))
		count += 1
	if count == 0:
		return 0
	return roundi(float(total) / float(count))


# Pulls recent reviews from CriticsManager — same logic as the old layout, kept
# for print rail.
func _collect_recent_reviews() -> Array:
	var all_reviews: Array = []
	CriticsManager.ensure_generated()
	for critic in GameState.critics:
		if not critic is Dictionary:
			continue
		var cid: String = String(critic.get("id", ""))
		var reviews: Array = CriticsManager.get_last_reviews(cid)
		for rev in reviews:
			if rev is Dictionary:
				var r: Dictionary = rev.duplicate()
				r["critic_name"] = String(critic.get("name", "?"))
				r["critic_pub"] = CriticsManager.get_publication_id(cid)
				r["game_title"] = String(r.get("project_title", r.get("game_title", "—")))
				all_reviews.append(r)
	all_reviews.sort_custom(func(a, b): return int(a.get("week", 0)) > int(b.get("week", 0)))
	return all_reviews.slice(0, 5)


func _build_review_card(rev: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", Spacing.SPACE_1)
	card.add_child(vbox)

	var top_row := HBoxContainer.new()
	vbox.add_child(top_row)

	var game_lbl := Label.new()
	game_lbl.theme_type_variation = "h3"
	game_lbl.text = String(rev.get("game_title", "—"))
	game_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(game_lbl)

	var score: int = int(rev.get("score", 0))
	var score_lbl := Label.new()
	score_lbl.theme_type_variation = "h2"
	score_lbl.text = str(score)
	score_lbl.add_theme_color_override("font_color", _score_color(score))
	top_row.add_child(score_lbl)

	var by_lbl := Label.new()
	by_lbl.theme_type_variation = "small"
	var pub_name: String = _pub_name_for_id(String(rev.get("critic_pub", "")))
	by_lbl.text = "%s · %s" % [String(rev.get("critic_name", "—")), pub_name]
	by_lbl.add_theme_color_override("font_color", Colors.INK_SOFT)
	vbox.add_child(by_lbl)

	var quote: String = String(rev.get("quote", ""))
	if not quote.is_empty():
		var quote_lbl := Label.new()
		quote_lbl.theme_type_variation = "body"
		quote_lbl.text = "«%s»" % quote
		quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(quote_lbl)

	return card


func _pub_name_for_id(pub_id: String) -> String:
	if pub_id.is_empty():
		return ""
	for pub in _publications:
		if String(pub.get("id", "")) == pub_id:
			return String(pub.get("name", pub_id))
	return pub_id


func _format_circulation(n: int) -> String:
	if n >= 1000000:
		return "%.1f M" % (float(n) / 1000000.0)
	if n >= 1000:
		return "%d k" % (n / 1000)
	return str(n)


# ----------------------------------------------------------------------------
# Input / lifecycle
# ----------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_dismiss()
			get_viewport().set_input_as_handled()


func _dismiss() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_callback(func():
		dismissed.emit()
		queue_free())


# Pop-in appear.
func appear() -> void:
	modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, Spacing.MOTION_BASE)
