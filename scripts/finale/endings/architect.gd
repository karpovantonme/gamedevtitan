extends Control

# Preload for FinaleStateConst — accesses the enum without a class_name runtime lookup.
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Ending: "Architect".
# Condition: rep >= 90 + 3+ cult releases + 1+ franchise with 5+ games rated >= 80
# (FinaleManager.choose_ending → ARCHITECT).
#
# Visual:
#   - Warm gold-brown ColorRect background (replaced by art/finale/architect.png when ready)
#   - HBoxContainer gallery of GameCover renders — the player's real released games
#   - 4 Narrator beats (end_architect_1..4); all copy comes from Narrator.text_of()
#   - Legacy "legend" text (from _level_3_data) fading in under the lines
#   - "Start over" button revealed once the sequence completes

const ENDING_DURATION_SEC: float = 60.0
const COVER_SIZE: Vector2 = Vector2(120, 160)
const BG_COLOR: Color = Color(0.45, 0.35, 0.2, 1.0)  # warm gold-brown fallback
const BG_PATH: String = "res://art/finale/architect.png"
# Breathing room appended to a clip before the next beat may start.
const VOICE_TAIL_SEC: float = 1.5

@onready var _bg: ColorRect = $BG
@onready var _gallery_container: HBoxContainer = $VBox/ScrollContainer/Gallery
@onready var _narrator_label: Label = $VBox/NarratorLabel
@onready var _legacy_label: Label = $VBox/LegacyLabel
@onready var _restart_btn: Button = $VBox/RestartBtn

var _sequence_timer: float = 0.0
var _sequence_phase: int = 0  # 0=line1, 1=line2, 2=pause, 3=line4, 4=button
# Beat keys per phase; "" is the wordless pause. The copy itself lives in
# Narrator.REACTION_MAP only — the scene renders text_of(key), no local duplicates.
var _phase_keys: Array[String] = ["end_architect_1", "end_architect_2", "", "end_architect_4"]
# Minimum pauses (seconds): phase0→1, 1→2, 2→3, 3→4 (button reveal).
# Effective pause = max(base, clip length + VOICE_TAIL_SEC) — see _delay_for_phase.
var _phase_delays: Array[float] = [10.0, 8.0, 18.0, 12.0]


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_build_gallery()
	_load_legacy_text()
	_start_ending_sequence()


func _process(delta: float) -> void:
	_sequence_timer += delta
	_advance_sequence()


# ---------- UI builder ----------

func _build_ui() -> void:
	# Background: real PNG when available, ColorRect fallback otherwise.
	if ResourceLoader.exists(BG_PATH):
		var tex := TextureRect.new()
		tex.texture = load(BG_PATH)
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tex.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
		move_child(tex, 0)
		_bg.color = Color(0.0, 0.0, 0.0, 0.0)  # transparent — PNG takes over
	else:
		_bg.color = BG_COLOR

	# "Start over" button — hidden until the sequence completes.
	_restart_btn.text = "Начать заново"
	_restart_btn.visible = false
	_restart_btn.pressed.connect(_on_restart_pressed)

	_narrator_label.text = ""
	_narrator_label.add_theme_font_size_override("font_size", 20)
	_narrator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_narrator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_legacy_label.text = ""
	_legacy_label.add_theme_font_size_override("font_size", 14)
	_legacy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legacy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legacy_label.modulate = Color(1, 1, 1, 0.7)
	_legacy_label.visible = false


# ---------- Cover gallery ----------

func _build_gallery() -> void:
	# Honest shelf: the player's real games rendered by GameCover, however
	# many there are. An empty studio shows an empty shelf — no fake "Игра N".
	var games: Array = []
	if GameState != null:
		games = GameState.released_games
	for game in games:
		var cover := GameCover.new()
		cover.custom_minimum_size = COVER_SIZE
		cover.size = COVER_SIZE
		if game is Dictionary:
			cover.populate(
				String(game.get("title", "")),
				String(game.get("genre_id", "")),
				String(game.get("theme_id", "")),
				String(game.get("console_id", "")),
			)
		else:
			cover.populate(game.title, game.genre_id, game.theme_id, game.console_id)
		_gallery_container.add_child(cover)


# ---------- Legacy text ----------

func _load_legacy_text() -> void:
	# FinaleManager is a static class_name service — call it directly; the old
	# Engine.has_singleton guard was always false, so the real legacy text
	# never reached the player.
	_legacy_label.text = FinaleManager.get_legacy_level_3_for_branch("default_legend")


# ---------- Narrator sequence ----------

func _start_ending_sequence() -> void:
	_sequence_phase = 0
	_sequence_timer = 0.0
	_show_narrator_key("end_architect_1")
	_narrator_react("end_architect_1")


func _advance_sequence() -> void:
	if _sequence_phase >= _phase_delays.size():
		return
	if _sequence_timer >= _delay_for_phase(_sequence_phase):
		_sequence_timer = 0.0
		_sequence_phase += 1
		match _sequence_phase:
			1:
				_show_narrator_key("end_architect_2")
				_narrator_react("end_architect_2")
			2:
				# Pause — clear text, let the music breathe.
				_narrator_label.text = ""
			3:
				_show_narrator_key("end_architect_4")
				_narrator_react("end_architect_4")
				_legacy_label.visible = true
				var tw: Tween = create_tween()
				tw.tween_property(_legacy_label, "modulate:a", 1.0, 3.0)
			4:
				_on_finish()


# A beat holds the floor at least until its clip ends plus a breath — the
# next react() stops the running stream (single shared voice player), so a
# fixed pause shorter than the clip would cut the line mid-word.
func _delay_for_phase(i: int) -> float:
	var base: float = _phase_delays[i]
	if i >= _phase_keys.size() or _phase_keys[i].is_empty():
		return base
	if Narrator == null or not Narrator.has_method("voice_length_of_key"):
		return base
	var clip_len: float = Narrator.voice_length_of_key(_phase_keys[i])
	if clip_len <= 0.0:
		return base
	return max(base, clip_len + VOICE_TAIL_SEC)


func _show_narrator_key(key: String) -> void:
	# Single source of narrator copy — Narrator.REACTION_MAP via text_of().
	if Narrator == null or not Narrator.has_method("text_of"):
		return
	var text: String = Narrator.text_of(key)
	if not text.is_empty():
		_narrator_label.text = text


func _narrator_react(key: String) -> void:
	# Narrator may not be registered in headless tests — silently skip if absent.
	# force=true: ending beats must cut through both the layer guard and the
	# cooldown (narrator.gd contract — "Ending sequences use force=true").
	if Narrator != null and Narrator.has_method("react"):
		Narrator.react(key, true)


# ---------- Finish ----------

func _on_finish() -> void:
	_restart_btn.visible = true
	_show_future_epilog_offer()
	# complete_ending() is the canonical way to set ENDING_DONE — never write finale_layer directly.
	FinaleManager.complete_ending(FinaleStateConst.Ending.ARCHITECT)


# Pass 29 / Stream B — offer the era_future epilog after a non-terminal
# ending. Architect is one of the three "studio stays alive" endings, so the
# coda is allowed. Terminal endings (Greedy / Burned / Breaker) do not call
# this helper at all.
func _show_future_epilog_offer() -> void:
	var btn := Button.new()
	btn.text = "Заглянуть в будущее"
	btn.size_flags_horizontal = SIZE_SHRINK_CENTER
	btn.anchor_left = 0.5
	btn.anchor_right = 0.5
	btn.anchor_top = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_left = -120.0
	btn.offset_right = 120.0
	btn.offset_top = -88.0
	btn.offset_bottom = -56.0
	btn.pressed.connect(func ():
		btn.queue_free()
		var epilog := preload("res://scripts/finale/future_epilog.gd").new()
		add_child(epilog)
	)
	add_child(btn)


func _on_restart_pressed() -> void:
	get_tree().reload_current_scene()
