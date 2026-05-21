class_name HypeManager
extends RefCounted

# Атом «Хайп и фанбаза» (хайп-сторона) из слоя репутации и культуры.
# Шкала 0..100. Сбрасывается в 0 после релиза.
#
# По решению PO (E, F):
#   - Пассивный рост во время разработки: weekly += reputation/50 (макс 100).
#   - Опциональный маркетинг: +MARKETING_HYPE_BOOST за MARKETING_COST.
#   - Влияние на продажи: revenue *= (1 + hype/100 × HYPE_SALES_FACTOR).
#
# Хайп-пузырь (G) — критическая механика, и она должна быть **прозрачной**
# (уточнение PO к рубежу 3): игрок видит риск пузыря заранее.
#   - `predicted_rating(project)` — линейная проекция нынешнего quality на 100%
#     прогресса; даёт «если бы релиз случился при текущем темпе, рейтинг был бы Y».
#   - `risk_level(project)` возвращает "safe" / "warning" / "bubble" по дельте
#     hype − predicted_rating.
#   - На релизе: если actual hype > actual rating + BUBBLE_DELTA → пузырь
#     (−10 репутации, фанбаза × 0.7).
#
# Все изменения пишутся в event_log.

const HYPE_MIN: float = 0.0
const HYPE_MAX: float = 100.0
const HYPE_SALES_FACTOR: float = 0.3            # F: revenue *= 1 + hype/100 × 0.3

const MARKETING_COST: float = 5000.0            # E: 5000$ за +20 хайпа
const MARKETING_HYPE_BOOST: float = 20.0

const BUBBLE_DELTA: int = 30                    # G: пузырь если hype > rating + 30
const BUBBLE_REPUTATION_PENALTY: float = 10.0   # (учитывается в ReputationManager)
const BUBBLE_FANBASE_MULT: float = 0.7          # фанбаза × 0.7 при пузыре

const RISK_WARNING_GAP: int = 15                # маркер «⚠» когда hype − predicted > 15
const RISK_BUBBLE_GAP: int = 30                 # порог реального пузыря


# Пассивный рост хайпа во время активного проекта.
# Вызывается из GameState._on_week_tick при наличии current_project.
static func weekly_accumulate() -> void:
	var factor: float = ReputationManager.hype_accumulation_factor()
	if factor <= 0.0:
		return
	_set_hype(GameState.hype + factor, "пассивный рост (репутация %.0f)" % GameState.reputation)


# Игрок покупает маркетинговую кампанию.
static func can_buy_marketing() -> bool:
	if not GameState.has_active_project():
		return false
	if GameState.hype >= HYPE_MAX:
		return false
	return GameState.money >= MARKETING_COST


static func buy_marketing() -> bool:
	if not can_buy_marketing():
		return false
	GameState.spend_money(MARKETING_COST)
	_set_hype(GameState.hype + MARKETING_HYPE_BOOST, "маркетинговая кампания")
	return true


# Прогнозируемый рейтинг от текущего quality (для прозрачности риска пузыря).
# Линейная проекция: если стадия с progress=P и quality=Q, итог = Q/P (при P > 0).
# При P=0 берём текущее Q как нулевую базу.
static func predicted_rating(project: Project) -> int:
	if project == null:
		return 0
	var hypothetical := Project.new(project.title, project.genre_id, project.theme_id, project.console_id, project.week_started, project.focus_weights)
	for stage in Project.STAGES:
		var p: float = float(project.progress.get(stage, 0.0))
		var q: float = float(project.quality.get(stage, 0.0))
		hypothetical.progress[stage] = 1.0  # для расчёта overall_quality важны только weights/quality
		if p > 0.0:
			hypothetical.quality[stage] = q / p
		else:
			hypothetical.quality[stage] = 0.0
	# Используем baseline (без мнения критиков с их mood), плюс средний critic-mood = 50
	# уже встроен через 0.85+50/200=1.1 — но проще: считаем baseline и применяем
	# средний multiplier ≈ среднее severity ≈ 1.0. Берём baseline как прогноз.
	var baseline: float = PressRating.baseline_score(hypothetical)
	return clampi(int(roundf(baseline)), 0, 100)


# Категория риска пузыря для UI. Игрок видит до релиза.
static func risk_level(project: Project) -> String:
	var predicted: int = predicted_rating(project)
	var gap: float = GameState.hype - float(predicted)
	if gap >= float(RISK_BUBBLE_GAP):
		return "bubble"
	if gap >= float(RISK_WARNING_GAP):
		return "warning"
	return "safe"


# На момент релиза: считаем пузырь по реальному hype и actual rating.
# Возвращает true, если пузырь сработал.
static func evaluate_bubble(actual_rating: int) -> bool:
	return GameState.hype > float(actual_rating) + float(BUBBLE_DELTA)


# Сбрасывает хайп после релиза.
static func reset_after_release() -> void:
	_set_hype(0.0, "сброс после релиза")


# Стартовый бонус хайпа от веса франшизы (рубеж 4): сильная серия начинает
# с хайпом, выдохшаяся — без. Только при старте сиквела.
static func apply_franchise_bonus(bonus: float, franchise_id: String, weight: float) -> void:
	if bonus <= 0.0:
		return
	_set_hype(GameState.hype + bonus, "вес франшизы %s = %.0f" % [franchise_id, weight])


# --- internals ---

static func _set_hype(value: float, reason: String) -> void:
	var clamped: float = clampf(value, HYPE_MIN, HYPE_MAX)
	if is_equal_approx(GameState.hype, clamped):
		return
	var before: float = GameState.hype
	GameState.hype = clamped
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "hype_change",
		"delta": clamped - before,
		"value_before": before,
		"value_after": clamped,
		"reason": reason,
	})
	GameState.hype_changed.emit(GameState.hype, clamped - before, reason)
