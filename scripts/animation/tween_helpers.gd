class_name TweenHelpers
extends RefCounted

# P20-A2 / Слой 1 — Tween переходы между экранами + universal helpers.
#
# Все функции — static. Зовутся как TweenHelpers.animate_modal_open(modal).
# Используют существующие константы Spacing.MOTION_FAST / MOTION_BASE — единая
# motion-сетка с modal_base.gd._dismiss().
#
# Контракт:
#   - animate_modal_open / animate_modal_close — для любого Control. Modal должен
#     быть уже добавлен в дерево (pivot_offset зависит от .size).
#   - pulse_button — короткий squash для feedback'а на нажатие.
#   - slide_in_from_right — для notification-карточек (S2 «релиз конкурента»).
#   - bounce_landing — для S2 «найм сотрудника». Аватар прилетает справа,
#     приземляется с easing EASE_OUT_BOUNCE.
#
# Все Tween'ы возвращаются — caller может .finished.connect или цеплять колбэки.


# ─────────────────────────────────────────────────────────────────────
# Modal open / close — Слой 1
# ─────────────────────────────────────────────────────────────────────

# scale 0.8 → 1.0 + alpha 0 → 1, easing EASE_OUT_BACK (лёгкий bounce).
# Длительность Spacing.MOTION_BASE (0.22s). modal должен быть в дереве.
static func animate_modal_open(modal: Control) -> Tween:
	if modal == null or not modal.is_inside_tree():
		return null
	modal.modulate.a = 0.0
	modal.scale = Vector2(0.8, 0.8)
	# pivot — центр карточки. size мог быть 0 если PRESET_FULL_RECT ещё не
	# рассчитался — это нормально для root-модала (FULL_RECT покрывает viewport),
	# но дочерние Controls (карточка модала) уже имеют корректный size.
	modal.pivot_offset = modal.size * 0.5
	var tw: Tween = modal.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(modal, "modulate:a", 1.0, Spacing.MOTION_BASE)
	tw.tween_property(modal, "scale", Vector2.ONE, Spacing.MOTION_BASE)
	return tw


# alpha 1 → 0 + scale 1.0 → 0.95. easing EASE_IN_QUAD, длительность MOTION_FAST.
# Если on_complete передан — зовётся через tween_callback (например queue_free).
static func animate_modal_close(modal: Control, on_complete: Callable = Callable()) -> Tween:
	if modal == null or not modal.is_inside_tree():
		if on_complete.is_valid():
			on_complete.call()
		return null
	modal.pivot_offset = modal.size * 0.5
	var tw: Tween = modal.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(modal, "modulate:a", 0.0, Spacing.MOTION_FAST)
	tw.tween_property(modal, "scale", Vector2(0.95, 0.95), Spacing.MOTION_FAST)
	if on_complete.is_valid():
		tw.chain().tween_callback(on_complete)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Button feedback — Слой 4
# ─────────────────────────────────────────────────────────────────────

# Squash на нажатие: 1.0 → 0.92 → 1.0. ~120ms total. Не блокирует — параллельно
# обычной логике pressed.
static func pulse_button(btn: Control) -> Tween:
	if btn == null or not btn.is_inside_tree():
		return null
	btn.pivot_offset = btn.size * 0.5
	var tw: Tween = btn.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "scale", Vector2(0.92, 0.92), 0.06)
	tw.tween_property(btn, "scale", Vector2.ONE, 0.10)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Slide-in справа — для notification-карточек (S2 «конкурент»)
# ─────────────────────────────────────────────────────────────────────

# Сдвигает node из положения вне правого края экрана в текущую позицию.
# Использовать когда node УЖЕ позиционирован финально — функция временно
# сдвигает его за край, анимирует возврат. duration по умолчанию MOTION_SLOW.
static func slide_in_from_right(node: Control, duration: float = -1.0) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	if duration <= 0.0:
		duration = Spacing.MOTION_SLOW
	var target_pos: Vector2 = node.position
	var viewport_w: float = node.get_viewport_rect().size.x
	# Стартуем за правым краем (node.position.x + ширина node, чтобы он был полностью невидим).
	node.position = Vector2(viewport_w + node.size.x, target_pos.y)
	node.modulate.a = 0.0
	var tw: Tween = node.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "position", target_pos, duration)
	tw.tween_property(node, "modulate:a", 1.0, duration * 0.6)
	return tw


# Slide-out — node уезжает обратно вправо. Удобно цеплять через .finished.
static func slide_out_to_right(node: Control, duration: float = -1.0) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	if duration <= 0.0:
		duration = Spacing.MOTION_BASE
	var viewport_w: float = node.get_viewport_rect().size.x
	var target_x: float = viewport_w + node.size.x
	var tw: Tween = node.create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "position:x", target_x, duration)
	tw.tween_property(node, "modulate:a", 0.0, duration * 0.7)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Bounce landing — для S2 «найм сотрудника»
# ─────────────────────────────────────────────────────────────────────

# Прилёт node'ы в target_pos из положения «выше + правее» с EASE_OUT_BOUNCE.
# Используется для аватаров новых сотрудников (расширение _animate_new_avatar).
# Длительность ~0.6s — достаточно ощутимо.
static func bounce_landing(node: Control, target_pos: Vector2) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	# Стартуем выше и правее на ~120px (читается как «прилетел сверху-справа»).
	node.position = target_pos + Vector2(120.0, -100.0)
	node.modulate.a = 0.0
	node.pivot_offset = node.size * 0.5
	node.scale = Vector2(0.7, 0.7)
	var tw: Tween = node.create_tween().set_parallel(true)
	# Position — bounce.
	var tw_pos := tw.tween_property(node, "position", target_pos, 0.55)
	tw_pos.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	# Modulate / scale — quart out.
	var tw_a := tw.tween_property(node, "modulate:a", 1.0, 0.30)
	tw_a.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	var tw_sc := tw.tween_property(node, "scale", Vector2.ONE, 0.40)
	tw_sc.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tw


# ─────────────────────────────────────────────────────────────────────
# Generic helpers (используются внутри context_animations.gd и пр.)
# ─────────────────────────────────────────────────────────────────────

# Pulse 1.0 → mid_scale → 1.0. Для chip'ов, бэйджей. Без feedback на pressed —
# для этого pulse_button.
static func pulse_scale(node: Control, mid_scale: float = 1.15, duration: float = -1.0) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	if duration <= 0.0:
		duration = Spacing.MOTION_BASE
	node.pivot_offset = node.size * 0.5
	var tw: Tween = node.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", Vector2(mid_scale, mid_scale), duration * 0.5)
	tw.tween_property(node, "scale", Vector2.ONE, duration * 0.5)
	return tw


# Shake — кратковременный shake position ±offset на duration. Для desaturate/
# burnout эффекта в Слое 2. Возвращает node в стартовую position через finished.
static func shake_position(node: Control, offset: float = 2.0, duration: float = 0.5) -> Tween:
	if node == null or not node.is_inside_tree():
		return null
	var origin: Vector2 = node.position
	var tw: Tween = node.create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 6 микросдвигов по 1/6 длительности.
	var step: float = duration / 6.0
	tw.tween_property(node, "position", origin + Vector2(offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(-offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(-offset, 0), step)
	tw.tween_property(node, "position", origin + Vector2(offset * 0.5, 0), step)
	tw.tween_property(node, "position", origin, step)
	return tw


# Looping red flash для money_chip при кризисе. Возвращает tween — caller
# держит ссылку и зовёт .kill() когда кризис закончится.
static func crisis_pulse_loop(node: CanvasItem) -> Tween:
	if node == null:
		return null
	var tw: Tween = node.create_tween().set_loops()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(node, "modulate:r", 1.0, 0.6)
	tw.tween_property(node, "modulate:r", 0.3, 0.6)
	return tw
