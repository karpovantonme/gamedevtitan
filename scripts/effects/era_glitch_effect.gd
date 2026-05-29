class_name EraGlitchEffect
extends CanvasLayer

# P16-D: Эпохальные glitch-эффекты. Накладывается поверх всего UI когда
# игрок выпускает игру с bug_count > 30. Мета-механика — плохие игры физически
# ломают мир симулятора.
#
# API:
#   trigger(era_id, severity)        — severity 0..1, где 1 = bug_count=100
#   trigger_for_release(rg)          — вычисляет era + severity из ReleasedGame
#   is_active() -> bool
#
# Длительность: 5-10 секунд real-time (зависит от severity).
# Dismiss: auto-fade или кнопка «✕» в правом верхнем углу.
#
# Эффекты по эпохам:
#   era_8bit    — NES palette shift: ColorRect modulate flicker + scanline overlay
#   era_16bit   — shake (position jitter) + dot-scanline overlay
#   era_cd*     — RGB split (3 ColorRect overlay со смещением)
#   era_online  — OS «не отвечает» окно, dismiss через кнопку «Нет»
#   era_modern  — glassmorphism crack: nested ColorRect параллелограммы
#   era_future* — alpha noise overlay + «SIGNAL LOST» label

# Сигнал для внешней подписки (phase_0_ui и тесты).
signal glitch_started(era_id: String, severity: float)
signal glitch_ended(era_id: String)

# Bug count threshold'ы из бриф.
const BUG_THRESHOLD_TRIGGER: int = 30   # ниже — глитч не стартует
const BUG_THRESHOLD_HARD: int = 50      # severity > 0.5: жёстче
const BUG_THRESHOLD_CRASH: int = 80     # severity > 0.8: crash-mode

# Длительность: 5с при мягком severity, 10с при severity=1.
const DURATION_MIN: float = 5.0
const DURATION_MAX: float = 10.0

# Framerate glitch-кадров AnimationPlayer (мерцание).
const ANIM_FPS_NORMAL: float = 8.0
const ANIM_FPS_HARD: float = 20.0

var _active: bool = false
var _era_id: String = ""
var _severity: float = 0.0
var _overlay_root: Control       # корневой Control-слой поверх UI
var _dismiss_timer: Timer        # дочерняя Timer-нода — освобождается с родителем
var _anim_player: AnimationPlayer
var _glitch_timer: float = 0.0   # накопитель для frame-глитчей в _process
var _glitch_interval: float = 0.1


func _ready() -> void:
	layer = 100  # CanvasLayer.layer — поверх основного UI (который на 0)
	# Создаём корневой Control через который все эффекты будут child'ами.
	_overlay_root = Control.new()
	_overlay_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.visible = false
	add_child(_overlay_root)
	# Дочерняя Timer-нода: автоматически освобождается вместе с родителем,
	# в отличие от SceneTreeTimer — безопасно при queue_free во время отсчёта.
	_dismiss_timer = Timer.new()
	_dismiss_timer.one_shot = true
	_dismiss_timer.autostart = false
	_dismiss_timer.timeout.connect(_on_auto_dismiss)
	add_child(_dismiss_timer)
	set_process(false)


func _process(delta: float) -> void:
	if not _active:
		return
	_glitch_timer += delta
	if _glitch_timer >= _glitch_interval:
		_glitch_timer = 0.0
		_on_glitch_frame()


# --- Public API ---

func is_active() -> bool:
	return _active


# Вычислить bug_count из ReleasedGame. Т.к. Project не хранит bug_count явно,
# деривируем из rating: rating=100 → bug_count≈0, rating=0 → bug_count≈100.
# Формула: bug_count ≈ (100 - rating), clamp 0..100.
static func bug_count_from_rating(rating: int) -> int:
	return clampi(100 - rating, 0, 100)


# trigger_for_release — точка входа из release flow.
func trigger_for_release(rg: ReleasedGame) -> void:
	if rg == null:
		return
	var bc: int = bug_count_from_rating(rg.rating)
	if bc <= BUG_THRESHOLD_TRIGGER:
		return
	# Определяем era на момент релиза.
	var rel_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_dict: Dictionary = EraManager.era_at_year(rel_year)
	var era_id: String = String(era_dict.get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", "era_8bit"))
	# severity 0..1 от BUG_THRESHOLD_TRIGGER до 100.
	var severity: float = clampf(float(bc - BUG_THRESHOLD_TRIGGER) / float(100 - BUG_THRESHOLD_TRIGGER), 0.0, 1.0)
	trigger(era_id, severity)


# Главный вход — прямой вызов с era_id и severity.
func trigger(era_id: String, severity: float) -> void:
	if _active:
		_dismiss_immediately()
	_era_id = era_id
	_severity = clampf(severity, 0.0, 1.0)
	_glitch_interval = ANIM_FPS_NORMAL / 60.0 if _severity < 0.8 else ANIM_FPS_HARD / 60.0
	_build_overlay(era_id, _severity)
	_overlay_root.visible = true
	_active = true
	set_process(true)
	# Таймер auto-dismiss — запускаем дочернюю Timer-ноду (безопасна при queue_free).
	var duration: float = lerpf(DURATION_MIN, DURATION_MAX, _severity)
	_dismiss_timer.start(duration)
	glitch_started.emit(era_id, _severity)


# --- Построение оверлеев ---

func _build_overlay(era_id: String, severity: float) -> void:
	# Очистить старые child'ы overlay_root.
	for c in _overlay_root.get_children():
		c.queue_free()
	# Отдельный метод per-era.
	match era_id:
		"era_8bit":
			_build_8bit(severity)
		"era_16bit":
			_build_16bit(severity)
		"era_cd_calm", "era_cd_crunch", "era_cd":
			_build_cd(severity)
		"era_online":
			_build_online(severity)
		"era_modern":
			_build_modern(severity)
		"era_future", "era_future1", "era_future2_distributed", "era_hd":
			_build_future(severity)
		_:
			# Fallback для неизвестных эпох — базовый RGB split.
			_build_cd(severity)
	# «✕» кнопка в правом верхнем углу (кроме era_online — там своя кнопка «Нет»).
	if era_id != "era_online":
		_add_dismiss_button()


# --- era_8bit: NES palette flicker ---

func _build_8bit(severity: float) -> void:
	# Базовый tint overlay.
	var base := ColorRect.new()
	base.name = "GlitchBase8bit"
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.color = Color(0.0, 0.0, 0.0, 0.15 + severity * 0.15)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(base)
	# Scanline overlay — горизонтальные полосы (рисуем ColorRect'ами с шагом).
	var scanlines := Control.new()
	scanlines.name = "Scanlines8bit"
	scanlines.set_anchors_preset(Control.PRESET_FULL_RECT)
	scanlines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(scanlines)
	# Palette glitch rect — меняет модуляцию в _on_glitch_frame.
	var glitch_rect := ColorRect.new()
	glitch_rect.name = "PaletteGlitch"
	glitch_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	glitch_rect.color = Color(1.0, 0.0, 0.0, 0.0)  # начинается прозрачным
	glitch_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(glitch_rect)


# --- era_16bit: shake + dot-matrix overlay ---

func _build_16bit(severity: float) -> void:
	# Shake wrapper — его position двигаем в _on_glitch_frame.
	var shake_wrap := Control.new()
	shake_wrap.name = "ShakeWrap16bit"
	shake_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	shake_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(shake_wrap)
	# Dot-matrix overlay (имитация полос через ColorRect'ы с alpha).
	var dot_overlay := ColorRect.new()
	dot_overlay.name = "DotOverlay16bit"
	dot_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	dot_overlay.color = Color(0.0, 0.0, 0.2, 0.08 + severity * 0.1)
	dot_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(dot_overlay)
	# Shake rect поверх — мерцающий белый блик.
	var flicker := ColorRect.new()
	flicker.name = "FlickerRect16bit"
	flicker.set_anchors_preset(Control.PRESET_FULL_RECT)
	flicker.color = Color(1.0, 1.0, 1.0, 0.0)
	flicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(flicker)


# --- era_cd: RGB split (3 ColorRect'а с цветовыми смещениями) ---

func _build_cd(severity: float) -> void:
	# Три слоя: R смещён влево, G по центру, B вправо.
	# Mode=Blend RGB split — имитация раннего OpenGL z-fighting.
	var offset: float = 4.0 + severity * 8.0
	# Red channel layer.
	var r_rect := ColorRect.new()
	r_rect.name = "CDRed"
	r_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	r_rect.color = Color(1.0, 0.0, 0.0, 0.12 + severity * 0.08)
	r_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(r_rect)
	# Blue channel layer (смещён вправо).
	var b_rect := ColorRect.new()
	b_rect.name = "CDBlue"
	b_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	b_rect.color = Color(0.0, 0.0, 1.0, 0.10 + severity * 0.08)
	b_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(b_rect)
	# Green tint overlay — «текстуры налезают».
	var g_rect := ColorRect.new()
	g_rect.name = "CDGreen"
	g_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	g_rect.color = Color(0.0, 1.0, 0.2, 0.06 + severity * 0.06)
	g_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(g_rect)
	# UV jitter rect (мерцает позицией в _on_glitch_frame).
	var jitter := ColorRect.new()
	jitter.name = "CDJitter"
	# Не full_rect — полоса шириной 50% экрана, перемещается.
	jitter.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	jitter.color = Color(0.8, 0.6, 0.0, 0.0)
	jitter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(jitter)


# --- era_online: OS «не отвечает» окно ---

func _build_online(_severity: float) -> void:
	# Затемнение фона.
	var dim := ColorRect.new()
	dim.name = "OnlineDim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay_root.add_child(dim)
	# OS Error Window — imitating Win98/early OS.
	var win := PanelContainer.new()
	win.name = "OSErrorWindow"
	# Позиционируем по центру экрана.
	win.set_anchors_preset(Control.PRESET_CENTER)
	win.custom_minimum_size = Vector2(420, 200)
	win.pivot_offset = Vector2(210, 100)
	win.mouse_filter = Control.MOUSE_FILTER_STOP
	# StyleBox Win98-подобный — серый flat.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.753, 0.753, 0.753, 1.0)   # Win98 silver
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.6, 0.6, 0.6, 1.0)
	sb.corner_radius_top_left = 0
	sb.corner_radius_top_right = 0
	win.add_theme_stylebox_override("panel", sb)
	_overlay_root.add_child(win)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	win.add_child(vbox)
	# Title bar.
	var title_bar := PanelContainer.new()
	var title_sb := StyleBoxFlat.new()
	title_sb.bg_color = Color(0.0, 0.0, 0.502, 1.0)  # Win98 blue title bar
	title_sb.corner_radius_top_left = 0
	title_sb.corner_radius_top_right = 0
	title_bar.add_theme_stylebox_override("panel", title_sb)
	vbox.add_child(title_bar)
	var title_lbl := Label.new()
	title_lbl.text = "  Симулятор.exe"
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_bar.add_child(title_lbl)
	# Content area.
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	var content_margin := MarginContainer.new()
	content_margin.add_theme_constant_override("margin_left", 20)
	content_margin.add_theme_constant_override("margin_right", 20)
	content_margin.add_theme_constant_override("margin_top", 20)
	content_margin.add_theme_constant_override("margin_bottom", 16)
	content_margin.add_child(content)
	vbox.add_child(content_margin)
	# Icon + message row.
	var msg_row := HBoxContainer.new()
	msg_row.add_theme_constant_override("separation", 12)
	content.add_child(msg_row)
	# Error icon (имитация).
	var icon_rect := ColorRect.new()
	icon_rect.custom_minimum_size = Vector2(40, 40)
	icon_rect.color = Color(1.0, 0.0, 0.0, 1.0)
	msg_row.add_child(icon_rect)
	var icon_x := Label.new()
	icon_x.text = "✕"
	icon_x.add_theme_color_override("font_color", Color.WHITE)
	icon_x.add_theme_font_size_override("font_size", 24)
	icon_x.set_anchors_preset(Control.PRESET_CENTER)
	icon_x.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon_x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon_x.custom_minimum_size = Vector2(40, 40)
	# Накладываем поверх icon_rect через Control-обёртку.
	var icon_wrap := Control.new()
	icon_wrap.custom_minimum_size = Vector2(40, 40)
	icon_wrap.add_child(icon_rect)
	icon_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_wrap.add_child(icon_x)
	icon_x.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_x.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon_x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	msg_row.add_child(icon_wrap)
	var msg_lbl := Label.new()
	msg_lbl.text = "Симулятор не отвечает.\n\nЗавершить процесс?"
	msg_lbl.add_theme_font_size_override("font_size", 13)
	msg_lbl.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1, 1.0))
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_row.add_child(msg_lbl)
	# Button row.
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(btn_row)
	var btn_yes := Button.new()
	btn_yes.text = "Да"
	btn_yes.custom_minimum_size = Vector2(80, 28)
	btn_yes.add_theme_font_size_override("font_size", 13)
	btn_row.add_child(btn_yes)
	var btn_no := Button.new()
	btn_no.text = "Нет"
	btn_no.custom_minimum_size = Vector2(80, 28)
	btn_no.add_theme_font_size_override("font_size", 13)
	btn_row.add_child(btn_no)
	# «Да» = dismiss (условная потеря данных — игровая шутка).
	btn_yes.pressed.connect(_dismiss_with_fade)
	# «Нет» = dismiss через кнопку — намеренная игровая шутка.
	btn_no.pressed.connect(_dismiss_with_fade)


# --- era_modern: glassmorphism crack ---

func _build_modern(severity: float) -> void:
	# Blur overlay — белый полупрозрачный слой (имитация blur).
	var blur := ColorRect.new()
	blur.name = "ModernBlurOverlay"
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	blur.color = Color(1.0, 1.0, 1.0, 0.08 + severity * 0.1)
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(blur)
	# «Трещины» через несколько тонких ColorRect'ов (диагональные).
	var crack_count: int = 3 + int(severity * 5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42  # детерминированный паттерн трещин
	for i in crack_count:
		var crack := ColorRect.new()
		crack.name = "Crack%d" % i
		# Случайная позиция и размер трещины.
		var cx: float = rng.randf_range(0.05, 0.9)
		var cy: float = rng.randf_range(0.05, 0.9)
		var cw: float = rng.randf_range(0.01, 0.02)
		var ch: float = rng.randf_range(0.1, 0.4)
		crack.anchor_left = cx
		crack.anchor_top = cy
		crack.anchor_right = cx + cw
		crack.anchor_bottom = cy + ch
		crack.color = Color(1.0, 1.0, 1.0, 0.3 + severity * 0.2)
		crack.rotation = rng.randf_range(-0.8, 0.8)
		crack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay_root.add_child(crack)
	# Typography «дребезжание» — смещение текста имитируем через Label overlay.
	var glitch_label := Label.new()
	glitch_label.name = "ModernGlitchLabel"
	glitch_label.text = "SYSTEM ERROR"
	glitch_label.add_theme_font_size_override("font_size", int(18 + severity * 12))
	glitch_label.add_theme_color_override("font_color", Color(0.2, 0.6, 1.0, 0.3 + severity * 0.3))
	glitch_label.set_anchors_preset(Control.PRESET_CENTER)
	glitch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glitch_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(glitch_label)


# --- era_future / era_hd: holographic flicker ---

func _build_future(severity: float) -> void:
	# Alpha noise overlay — синий/зелёный holographic tint.
	var holo_base := ColorRect.new()
	holo_base.name = "FutureHoloBase"
	holo_base.set_anchors_preset(Control.PRESET_FULL_RECT)
	holo_base.color = Color(0.0, 0.8, 1.0, 0.06 + severity * 0.12)
	holo_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(holo_base)
	# Scanline strip (горизонтальные полосы через ColorRect'ы).
	for i in range(0, 20):
		var strip := ColorRect.new()
		strip.name = "FutureStrip%d" % i
		var y_frac: float = float(i) / 20.0
		strip.anchor_left = 0.0
		strip.anchor_right = 1.0
		strip.anchor_top = y_frac
		strip.anchor_bottom = y_frac + 0.025
		strip.color = Color(0.0, 1.0, 0.9, 0.04 + severity * 0.04)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay_root.add_child(strip)
	# «SIGNAL LOST» текст.
	var signal_label := Label.new()
	signal_label.name = "SignalLostLabel"
	signal_label.text = "SIGNAL LOST"
	signal_label.add_theme_font_size_override("font_size", int(28 + severity * 20))
	signal_label.add_theme_color_override("font_color", Color(0.0, 1.0, 0.9, 0.7 + severity * 0.25))
	signal_label.set_anchors_preset(Control.PRESET_CENTER)
	signal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	signal_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(signal_label)
	# Noise flicker rect (alpha меняется в _on_glitch_frame).
	var noise_rect := ColorRect.new()
	noise_rect.name = "FutureNoiseRect"
	noise_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	noise_rect.color = Color(0.0, 0.8, 1.0, 0.0)
	noise_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(noise_rect)


# --- Кнопка «✕» dismiss ---

func _add_dismiss_button() -> void:
	var btn := Button.new()
	btn.text = "✕"
	btn.tooltip_text = "Закрыть глитч"
	btn.custom_minimum_size = Vector2(32, 32)
	btn.add_theme_font_size_override("font_size", 16)
	# Anchors в правый верхний угол.
	btn.anchor_left = 1.0
	btn.anchor_top = 0.0
	btn.anchor_right = 1.0
	btn.anchor_bottom = 0.0
	btn.offset_left = -40.0
	btn.offset_top = 8.0
	btn.offset_right = -8.0
	btn.offset_bottom = 40.0
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb_normal := StyleBoxFlat.new()
	sb_normal.bg_color = Color(0.1, 0.1, 0.1, 0.6)
	sb_normal.corner_radius_top_left = 4
	sb_normal.corner_radius_top_right = 4
	sb_normal.corner_radius_bottom_left = 4
	sb_normal.corner_radius_bottom_right = 4
	btn.add_theme_stylebox_override("normal", sb_normal)
	btn.add_theme_color_override("font_color", Color.WHITE)
	_overlay_root.add_child(btn)
	btn.pressed.connect(_dismiss_with_fade)


# --- Glitch frame callback (вызывается из _process) ---

func _on_glitch_frame() -> void:
	if not _active:
		return
	match _era_id:
		"era_8bit":
			_glitch_frame_8bit()
		"era_16bit":
			_glitch_frame_16bit()
		"era_cd_calm", "era_cd_crunch", "era_cd":
			_glitch_frame_cd()
		"era_modern":
			_glitch_frame_modern()
		"era_future", "era_future1", "era_future2_distributed", "era_hd":
			_glitch_frame_future()


func _glitch_frame_8bit() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var glitch_rect: ColorRect = _overlay_root.get_node_or_null("PaletteGlitch")
	if glitch_rect == null:
		return
	# NES palette: random hue shift от одного из 4 каналов.
	var r: float = rng.randf_range(0.0, 1.0) if rng.randf() > 0.5 else 0.0
	var g: float = rng.randf_range(0.0, 1.0) if rng.randf() > 0.5 else 0.0
	var b: float = rng.randf_range(0.0, 1.0) if rng.randf() > 0.5 else 0.0
	var alpha: float = 0.0 if rng.randf() > (_severity * 0.7 + 0.1) else rng.randf_range(0.05, 0.25)
	glitch_rect.color = Color(r, g, b, alpha)


func _glitch_frame_16bit() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Shake: случайное смещение overlay_root position.
	var shake_amp: float = 2.0 + _severity * 6.0
	_overlay_root.position = Vector2(
		rng.randf_range(-shake_amp, shake_amp),
		rng.randf_range(-shake_amp * 0.5, shake_amp * 0.5)
	)
	# Flicker rect alpha.
	var flicker: ColorRect = _overlay_root.get_node_or_null("FlickerRect16bit")
	if flicker != null:
		flicker.color.a = 0.0 if rng.randf() > 0.3 else rng.randf_range(0.0, 0.15)


func _glitch_frame_cd() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Jitter: перемещаем CDJitter ColorRect случайно.
	var jitter: ColorRect = _overlay_root.get_node_or_null("CDJitter")
	if jitter != null:
		var jitter_x: float = rng.randf_range(0.0, 0.6)
		var jitter_h: float = rng.randf_range(0.02, 0.12)
		jitter.anchor_left = jitter_x
		jitter.anchor_right = jitter_x + 0.4
		jitter.anchor_top = rng.randf_range(0.0, 0.9)
		jitter.anchor_bottom = jitter.anchor_top + jitter_h
		jitter.color = Color(rng.randf(), rng.randf(), rng.randf(), rng.randf_range(0.0, 0.18 * _severity))
	# Смещаем красный/синий слои для RGB split ощущения.
	var r_rect: ColorRect = _overlay_root.get_node_or_null("CDRed")
	var b_rect: ColorRect = _overlay_root.get_node_or_null("CDBlue")
	if r_rect != null:
		var offset: float = rng.randf_range(-6.0, -1.0) * _severity
		r_rect.position.x = offset
	if b_rect != null:
		var offset: float = rng.randf_range(1.0, 6.0) * _severity
		b_rect.position.x = offset


func _glitch_frame_modern() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Дребезжание glitch label.
	var lbl: Label = _overlay_root.get_node_or_null("ModernGlitchLabel")
	if lbl != null:
		lbl.position.x = rng.randf_range(-3.0, 3.0) * _severity
		lbl.position.y = rng.randf_range(-2.0, 2.0) * _severity
		lbl.modulate.a = rng.randf_range(0.3, 1.0) if rng.randf() > 0.4 else 0.1


func _glitch_frame_future() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Alpha noise flicker.
	var noise_rect: ColorRect = _overlay_root.get_node_or_null("FutureNoiseRect")
	if noise_rect != null:
		noise_rect.color.a = rng.randf_range(0.0, 0.3 * _severity)
	# SIGNAL LOST мерцание.
	var lbl: Label = _overlay_root.get_node_or_null("SignalLostLabel")
	if lbl != null:
		lbl.visible = rng.randf() > 0.3
		if lbl.visible:
			lbl.modulate.a = rng.randf_range(0.5, 1.0)


# --- Dismiss ---

func _on_auto_dismiss() -> void:
	_dismiss_with_fade()


func _dismiss_with_fade() -> void:
	if not _active:
		return
	_active = false
	set_process(false)
	# Остановить таймер auto-dismiss чтобы не получить повторный callback.
	if _dismiss_timer != null and not _dismiss_timer.is_stopped():
		_dismiss_timer.stop()
	# Сбросить shake offset если остался.
	_overlay_root.position = Vector2.ZERO
	# Fade-out tween.
	var tw := create_tween()
	tw.tween_property(_overlay_root, "modulate:a", 0.0, 0.4)
	tw.tween_callback(_dismiss_cleanup)


func _dismiss_cleanup() -> void:
	var era := _era_id
	_overlay_root.visible = false
	_overlay_root.modulate.a = 1.0
	for c in _overlay_root.get_children():
		c.queue_free()
	_era_id = ""
	_severity = 0.0
	glitch_ended.emit(era)


func _dismiss_immediately() -> void:
	_active = false
	set_process(false)
	if _dismiss_timer != null and not _dismiss_timer.is_stopped():
		_dismiss_timer.stop()
	_overlay_root.visible = false
	_overlay_root.modulate.a = 1.0
	_overlay_root.position = Vector2.ZERO
	for c in _overlay_root.get_children():
		c.queue_free()
	_era_id = ""
	_severity = 0.0
