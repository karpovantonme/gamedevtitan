class_name ProjectManager
extends RefCounted

# Атом 1 карты механик: «Проект».
# Вход: решение игрока (жанр + тема + консоль + фокус), команда, технологии.
# Выход: готовая игра → Релиз.
# Не Node — статический помощник.

# Preload required so that static _resolve_platforms can reference PlatformsManager
# before the class_name registry is fully populated (headless / test mode load order).
const _PlatformsManagerRef = preload("res://scripts/managers/platforms_manager.gd")

# P4: символическая цена старта проекта — «дизайн-концепт, прототип, пейпер-работы».
# Не зависит от слайдеров/жанра — единый регулятор стоимости остаётся через
# payroll × weeks (см. EconomyForecast.predict_total_cost). Артдир P4, Задача 4:
# «$ 1000 — это символическая сумма (≈0.5-1 неделя payroll маленькой команды)».
const PROJECT_START_COST: float = 1000.0


static func can_start(genre_id: String, theme_id: String, console_id: String) -> bool:
	if not ContentLoader.is_loaded():
		return false
	# Пролог (рубеж 7) должен быть завершён, иначе студия ещё не основана.
	if GameState.prologue_state == "in_progress":
		return false
	# Финал не разрешает новые проекты — игра идёт по своему руслу.
	# Reads canonical finale_layer via FinaleManager (legacy String mirror is gone).
	if FinaleManager.is_finale_active():
		return false
	if not (ContentLoader.genres.has(genre_id) and ContentLoader.themes.has(theme_id) and ContentLoader.consoles.has(console_id)):
		return false
	# Платформа должна быть доступна в текущем году (release_year ≤ now ≤ obsolete_year).
	if not EraManager.is_console_available(console_id, TimeManager.get_year()):
		return false
	# P4: денег должно хватить на стартовый взнос.
	if GameState.money < PROJECT_START_COST:
		return false
	return true


# focus_weights — словарь stage -> вес. Сырые (не нормированные) значения,
# нормировку делает Project._init. Пустой словарь → равные доли.
# parent_franchise_id — если задан, проект стартует как сиквел: жанр и имя
# берутся из франшизы, тема и консоль остаются на выбор игрока.
# selected_platforms — list of platform ids chosen for this project (Pass 22).
#   Must include at least one id from PlatformsManager.available_platforms_for_era
#   or OWN_CONSOLE_ID (when GameState.has_own_console). If empty on call, a
#   sensible single-platform default is resolved from the current era.
static func start_project(title: String, genre_id: String, theme_id: String, console_id: String, focus_weights: Dictionary = {}, parent_franchise_id: String = "", selected_platforms: Array = []) -> Project:
	var effective_genre: String = genre_id
	var effective_title: String = title
	if parent_franchise_id != "":
		if not GameState.franchises.has(parent_franchise_id):
			push_error("ProjectManager.start_project: франшиза '%s' не найдена" % parent_franchise_id)
			return null
		# Сиквел наследует жанр серии и автоматически именуется следующей частью.
		effective_genre = FranchiseManager.genre_for_franchise(parent_franchise_id)
		effective_title = FranchiseManager.next_sequel_title(parent_franchise_id)
	if not can_start(effective_genre, theme_id, console_id):
		push_error("ProjectManager.start_project: invalid selection (genre=%s theme=%s console=%s)" % [effective_genre, theme_id, console_id])
		return null
	# Resolve final platform list; guarantee at least one entry.
	var final_platforms: Array = _resolve_platforms(selected_platforms, console_id)
	# P4: списываем стартовый взнос ДО создания проекта. spend_money может уйти
	# в минус, но can_start уже проверил GameState.money >= PROJECT_START_COST,
	# поэтому реально баланс упадёт максимум до 0.
	GameState.spend_money(PROJECT_START_COST)
	var week: int = TimeManager.current_week
	var project := Project.new(effective_title, effective_genre, theme_id, console_id, week, focus_weights, parent_franchise_id)
	project.selected_platforms = final_platforms
	project.is_exclusive = (final_platforms.size() == 1)
	GameState.set_current_project(project)
	# When the player commits to a single platform at project start, that platform's
	# rights-holder may pay an upfront advance against expected royalties.
	# The flag lives in data/platforms.json under exclusive.exclusive_advance_enabled
	# so it can be toggled without code changes.
	if project.is_exclusive and final_platforms.size() == 1:
		var dev_cost: float = float(EconomyForecast.predict_total_cost(GameState.team, project.focus_weights, project.genre_id))
		var advance: float = _compute_exclusive_advance(final_platforms[0], dev_cost)
		if advance > 0.0:
			GameState.money += advance
			GameState.event_log.append({
				"week": TimeManager.current_week,
				"type": "exclusive_advance",
				"platform": final_platforms[0],
				"amount": advance,
			})
	# Сиквел получает стартовый хайп от веса франшизы (рубеж 4, решение D).
	if parent_franchise_id != "":
		var weight: float = FranchiseManager.compute_weight(parent_franchise_id)
		var bonus: float = clampf((weight - 50.0) * 0.5, 0.0, 100.0)
		if bonus > 0.0:
			HypeManager.apply_franchise_bonus(bonus, parent_franchise_id, weight)
	return project


# Returns the upfront advance amount the platform pays when the project is exclusive.
# Reads exclusive_advance_enabled from the exclusive config block via exclusive_effect;
# if the flag is absent or false the function returns 0.0 (no money changes hands).
# PlatformsManager.exclusive_effect deliberately omits the flag from its return dict
# (it is an internal gate, not a gameplay effect), so we defensive-get with default false.
static func _compute_exclusive_advance(platform_id: String, dev_cost: float) -> float:
	var ex: Dictionary = PlatformsManager.exclusive_effect(platform_id)
	if not bool(ex.get("exclusive_advance_enabled", false)):
		return 0.0
	var pct: float = float(ex.get("advance_pct", 0))
	return dev_cost * (pct / 100.0)


# Derive a validated platform list from the caller-provided array.
# If the caller passes nothing (or an empty array), defaults to the console_id
# that was already selected for this project — backward-compatible with all
# existing call sites that predate Pass 22.
# Own console is allowed only when GameState.has_own_console is true.
static func _resolve_platforms(requested: Array, fallback_console_id: String) -> Array:
	var out: Array = []
	for pid in requested:
		var p_str: String = String(pid)
		if p_str == "":
			continue
		if PlatformsManager.is_own_console(p_str):
			# Allow own console only when the Hardware Lab has built it.
			if GameState.get("has_own_console"):
				out.append(p_str)
			# Silently skip if not unlocked yet.
			continue
		if not PlatformsManager.get_platform(p_str).is_empty():
			out.append(p_str)
	# Deduplicate while preserving order.
	var seen: Dictionary = {}
	var deduped: Array = []
	for pid in out:
		if not seen.has(pid):
			seen[pid] = true
			deduped.append(pid)
	if deduped.is_empty():
		# Fall back to the primary console_id so legacy paths always work.
		deduped.append(fallback_console_id)
	return deduped


# Утилита для UI и headless: дать списки выборов для меню.
# Консоли отфильтрованы по текущему году — нельзя выбрать ещё не вышедшую или устаревшую.
static func available_choices() -> Dictionary:
	return {
		"genres": ContentLoader.genre_ids(),
		"themes": ContentLoader.theme_ids(),
		"consoles": EraManager.available_console_ids(TimeManager.get_year()),
	}


# Pass 27 / Agent-2 — focus profile helpers.
# Section 3 ("Development as experience"): the player's focus slider must
# visibly shape the released game. These helpers expose the focus_weights
# profile for the room visuals (hot-focus glow, reactive prose line, task
# bubbles) and for CriticsManager.review_or_fallback (focus-bias preface).
#
# focus_weights is a Dictionary[String stage_id → float 0..1] kept normalized
# (sum == 1.0) by Project._init / set_focus. The helpers below assume that
# normalization and do not re-normalize; pass a fresh project, not a draft.
# All three are no-cost lookups — safe to call from per-tick UI code.

# Stage id with the largest focus weight. Ties are broken by Project.STAGES
# order so the result is deterministic across reloads. Returns "" only when
# the project is null (defensive — callers should already gate by has_active_project).
static func dominant_focus(project: Project) -> String:
	if project == null:
		return ""
	var best_stage: String = Project.STAGES[0]
	var best_weight: float = -1.0
	for stage in Project.STAGES:
		var w: float = float(project.focus_weights.get(stage, 0.0))
		if w > best_weight:
			best_weight = w
			best_stage = stage
	return best_stage


# Stage id with the smallest *positive* focus weight. A stage with weight 0.0
# is treated as "not in the mix" rather than "weakest" — the player explicitly
# zeroed it. Only when every stage is zero do we fall back to STAGES[0].
static func weak_focus(project: Project) -> String:
	if project == null:
		return ""
	var weak_stage: String = ""
	var weak_weight: float = 1.0e9
	for stage in Project.STAGES:
		var w: float = float(project.focus_weights.get(stage, 0.0))
		if w <= 0.0:
			continue
		if w < weak_weight:
			weak_weight = w
			weak_stage = stage
	if weak_stage == "":
		return Project.STAGES[0]
	return weak_stage


# Compact summary for UI labels and critic prefaces. Percentages are 0..1
# floats (multiply by 100 in the view layer). Both ids fall back to ""
# rather than guessed strings so the caller can detect "no project" cleanly.
static func focus_profile_summary(project: Project) -> Dictionary:
	if project == null:
		return {"dominant": "", "weak": "", "dominant_pct": 0.0, "weak_pct": 0.0}
	var dom: String = dominant_focus(project)
	var weak: String = weak_focus(project)
	return {
		"dominant": dom,
		"weak": weak,
		"dominant_pct": float(project.focus_weights.get(dom, 0.0)),
		"weak_pct": float(project.focus_weights.get(weak, 0.0)),
	}
