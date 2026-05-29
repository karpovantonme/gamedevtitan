class_name ContextAnimations
extends RefCounted

# P20-A2 / Слой 2 — Контекстные анимации событий.
#
# Все функции — static. Зовутся как ContextAnimations.play_release_celebration(parent, palette).
#
# Зависимости:
#   - TweenHelpers (этот же пакет) — для общих tween-операций.
#   - assets/animation/confetti_particles.tscn — placeholder CPUParticles2D scene
#     (см. confetti_particles.tscn — generated в _make_confetti_instance fallback,
#     если scene не найдена).
#
# Anti-AI: эффекты сделаны через **CPU**Particles2D, не GPUParticles2D. Причина —
# project.godot использует gl_compatibility renderer, который GPU-particles **не
# поддерживает**. Поэтому используем CPUParticles2D — даёт ту же визуальность,
# работает везде. Зафиксировано в studio/p20-a2-animations-report.md.


const CONFETTI_SCENE_PATH := "res://assets/animation/confetti_particles.tscn"


# ─────────────────────────────────────────────────────────────────────
# Релиз игры — confetti + pulse
# ─────────────────────────────────────────────────────────────────────

# Спавнит конфетти в центре parent'а (CanvasLayer / Control). palette — accent
# color (например жанра игры) — добавляется к gold для разнообразия.
# Не блокирует — после lifetime particle'ы сами queue_free.
static func play_release_celebration(parent: CanvasItem, palette: Color = Color.GOLD) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var instance := _make_confetti_instance(palette)
	if instance == null:
		push_warning("[ContextAnimations] confetti instance is null — skipped")
		return
	# Position — центр parent'а.
	if parent is Control:
		var ctrl: Control = parent
		instance.position = ctrl.size * 0.5
	else:
		var viewport: Viewport = parent.get_viewport()
		if viewport != null:
			instance.position = viewport.get_visible_rect().size * 0.5
	parent.add_child(instance)
	# Particles запустить с emitting=true (set после add — в CPUParticles2D emitting
	# = false по умолчанию из tscn, мы переключаем для one-shot ре-запуска).
	if instance is CPUParticles2D:
		var p: CPUParticles2D = instance
		p.emitting = false
		p.restart()
		p.emitting = true
	# Авто-уборка через 1.6с (чуть больше lifetime=1.5).
	var tree: SceneTree = parent.get_tree()
	if tree != null:
		var tmr: SceneTreeTimer = tree.create_timer(1.8)
		tmr.timeout.connect(func() -> void:
			if is_instance_valid(instance):
				instance.queue_free())


# Создаёт CPUParticles2D one-shot prefab. Если scene file есть — instance из неё,
# иначе fallback — собираем в коде (для надёжности headless-режима).
static func _make_confetti_instance(palette: Color) -> Node2D:
	var scene: PackedScene = null
	if ResourceLoader.exists(CONFETTI_SCENE_PATH):
		scene = load(CONFETTI_SCENE_PATH)
	if scene != null:
		var inst := scene.instantiate()
		if inst is CPUParticles2D:
			# Apply palette tint к color_ramp gradient'у через color (CPU particles).
			(inst as CPUParticles2D).color = _blend_with_gold(palette)
		return inst
	# Fallback inline.
	var p := CPUParticles2D.new()
	_configure_confetti_particles(p, palette)
	return p


# Конфигурация CPU-particle'ов (используется и из tscn-генератора, и из fallback).
static func _configure_confetti_particles(p: CPUParticles2D, palette: Color) -> void:
	p.amount = 80
	p.lifetime = 1.5
	p.one_shot = true
	p.explosiveness = 0.6
	p.randomness = 0.5
	p.direction = Vector2(0.0, -1.0)
	p.spread = 60.0
	p.gravity = Vector2(0.0, 600.0)
	p.initial_velocity_min = 300.0
	p.initial_velocity_max = 500.0
	p.angular_velocity_min = -180.0
	p.angular_velocity_max = 180.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.0
	p.color = _blend_with_gold(palette)
	# Fade-out через color_ramp.
	var grad := Gradient.new()
	grad.add_point(0.0, Color(p.color.r, p.color.g, p.color.b, 1.0))
	grad.add_point(0.7, Color(p.color.r, p.color.g, p.color.b, 0.8))
	grad.add_point(1.0, Color(p.color.r, p.color.g, p.color.b, 0.0))
	p.color_ramp = grad


# Смешиваем accent цвет с золотом 50/50 для палитры конфетти.
static func _blend_with_gold(accent: Color) -> Color:
	var gold := Color("#E5A93B")  # MUSTARD из Colors
	return gold.lerp(accent, 0.5)


# ─────────────────────────────────────────────────────────────────────
# Найм сотрудника — bounce landing
# ─────────────────────────────────────────────────────────────────────

# employee_node — Control аватара. Прилетает справа-сверху, приземляется bounce.
# Caller должен вызвать ДО placement аватара (сохранит target_pos и применит
# через bounce_landing helper).
static func play_hire_landing(employee_node: Control) -> Tween:
	if employee_node == null or not employee_node.is_inside_tree():
		return null
	var target_pos: Vector2 = employee_node.position
	return TweenHelpers.bounce_landing(employee_node, target_pos)


# ─────────────────────────────────────────────────────────────────────
# Выгорание — desaturate + shake
# ─────────────────────────────────────────────────────────────────────

# Сотрудник теряет насыщенность за 2 секунды + слегка дрожит 0.5с.
# Использует modulate (saturation эмулируем сдвигом в grey).
# Возвращает tween — caller может .finished.connect.
static func play_burnout_desaturate(employee_node: Control) -> Tween:
	if employee_node == null or not employee_node.is_inside_tree():
		return null
	# Сначала shake (0.5s в начале).
	TweenHelpers.shake_position(employee_node, 2.0, 0.5)
	# Desaturate через modulate — равные RGB компоненты дают серый тон,
	# мы делаем lerp в (0.5, 0.5, 0.5, 1.0).
	var tw: Tween = employee_node.create_tween()
	tw.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(employee_node, "modulate", Color(0.6, 0.6, 0.65, 1.0), 2.0)
	return tw


# Восстановление цвета — например при employee_returned.
static func play_burnout_recover(employee_node: Control) -> Tween:
	if employee_node == null or not employee_node.is_inside_tree():
		return null
	var tw: Tween = employee_node.create_tween()
	tw.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(employee_node, "modulate", Color.WHITE, 1.0)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Релиз конкурента — slide-in notification
# ─────────────────────────────────────────────────────────────────────

# notification_data — Dictionary с {title, rating, console_id} (или похожим).
# Спавнит карточку в правом-верхнем углу parent'а (CanvasLayer), slide-in,
# висит 5 секунд, потом slide-out + queue_free.
static func play_competitor_slide(parent: CanvasItem, notification_data: Dictionary) -> Control:
	if parent == null or not parent.is_inside_tree():
		return null
	var card := _make_competitor_card(notification_data)
	parent.add_child(card)
	# Позиционирование — правый верхний угол с отступом 24px.
	var viewport_rect: Rect2 = parent.get_viewport().get_visible_rect()
	card.position = Vector2(viewport_rect.size.x - card.size.x - 24.0, 80.0)
	TweenHelpers.slide_in_from_right(card, 0.6)
	# Через 5 секунд slide-out.
	var tree: SceneTree = parent.get_tree()
	if tree != null:
		var tmr: SceneTreeTimer = tree.create_timer(5.0)
		tmr.timeout.connect(func() -> void:
			if is_instance_valid(card):
				var tw: Tween = TweenHelpers.slide_out_to_right(card, 0.4)
				if tw != null:
					tw.finished.connect(func() -> void:
						if is_instance_valid(card):
							card.queue_free()))
	return card


# Маленькая placeholder-карточка конкурента (используется до того как Артдир
# заменит концептом). Paper bg + ink text, чтобы вписаться в дизайн-систему.
static func _make_competitor_card(data: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.size = Vector2(280, 96)
	card.custom_minimum_size = card.size
	# Простой StyleBox — paper + ink border.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFF5E1")  # PAPER_2
	sb.border_color = Color("#1B1410")  # INK
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	card.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	card.add_child(vb)
	var title := Label.new()
	title.text = "Релиз: %s" % str(data.get("title", "?"))
	title.add_theme_color_override("font_color", Color("#1B1410"))
	vb.add_child(title)
	var rating := Label.new()
	rating.text = "Оценка: %d/100" % int(data.get("rating", 0))
	rating.add_theme_color_override("font_color", Color("#4A3F33"))  # INK_SOFT
	vb.add_child(rating)
	return card


# ─────────────────────────────────────────────────────────────────────
# Кризис — looping red pulse
# ─────────────────────────────────────────────────────────────────────

# targets — Array of CanvasItem (chip'ы / labels). На каждом стартует
# crisis_pulse_loop. Возвращает Array of Tween — caller хранит чтобы потом kill.
static func play_crisis_pulse(targets: Array) -> Array:
	var tweens: Array = []
	for t in targets:
		if t is CanvasItem:
			var tw: Tween = TweenHelpers.crisis_pulse_loop(t)
			if tw != null:
				tweens.append(tw)
	return tweens


# Останавливает все pulse'ы — caller передаёт ему массив, возвращённый
# play_crisis_pulse, после исчезновения кризиса.
static func stop_crisis_pulse(tweens: Array) -> void:
	for tw in tweens:
		if tw is Tween and tw.is_valid():
			tw.kill()
