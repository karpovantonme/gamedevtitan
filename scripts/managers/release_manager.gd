class_name ReleaseManager
extends RefCounted

# Атом 4 карты механик: «Релиз».
# Вход: готовая игра, выбор платформы (уже сделан в Project), тайминг (Фаза 1+).
# Выход: запись ReleasedGame с рейтингом и доходом; событие GameState.project_released.
#
# В фокус-модели Фазы 1 рубеж 1: payroll уже списан еженедельно в GameState,
# поэтому доход релиза = gross revenue от SalesManager (без вычетов).
# Рубеж 2: успех/провал релиза бьёт по морали и отношениям команды
# (карта механик: «Мораль. Входы: ... успех/провал»).
# P15-A #5: культовый резонанс — дополнительная проверка сочетания при релизе.

const SUCCESS_RATING_THRESHOLD: int = 70
const FAILURE_RATING_THRESHOLD: int = 40
const SUCCESS_MORALE_BOOST: float = 5.0
const FAILURE_MORALE_PENALTY: float = 5.0
const SUCCESS_RELATIONSHIP_BOOST: float = 5.0
const FAILURE_RELATIONSHIP_PENALTY: float = 5.0

# P20.2 / S1 (audit 1.2): EDITION_PRICE_MULTIPLIER и EDITION_SALES_FRACTION удалены —
# использовались только в legacy _compute_editions_revenue (удалён, см. audit 1.3).
# Единый источник истины для денег — EditionsManager.EDITION_AUDIENCE_BONUS.
# EDITION_RATING_BONUS остаётся: применяется к рейтингу прессы до релиза
# (deluxe → +5, collectors → +10), это live-эффект, не дубль.
const EDITION_RATING_BONUS: Dictionary = {
	"standard":   0,
	"deluxe":     5,
	"collectors": 10,
	"digital":    0,
}

# P15-A #5: кэш cult_combinations.json. Загружается один раз.
static var _cult_combinations: Array = []
static var _cult_loaded: bool = false

# Pass 26 / Section 4 — deferred revenue payout.
# Release as a moment: money does not appear before the on-screen first-sales beat.
# When release() is called with defer_revenue=true (UI path), the revenue is parked
# here keyed by the ReleasedGame instance. The UI calls commit_revenue(rg) once
# Beat 2 "first sales" starts on screen. Headless paths keep the default (immediate
# payout) so test_loop.gd and sweep are not perturbed.
static var _deferred_revenue: Dictionary = {}  # ReleasedGame → float


static func can_release(project: Project) -> bool:
	if project == null:
		return false
	if project.is_released:
		return false
	return project.is_finished()


static func release(project: Project, defer_revenue: bool = false) -> ReleasedGame:
	if not can_release(project):
		push_error("ReleaseManager.release: project не готов к релизу")
		return null
	# Ensure platform list is populated (legacy projects created before Pass 22
	# have no selected_platforms; default them to the project's primary console so
	# the rest of the pipeline always has at least one entry to work with).
	_ensure_platforms(project)
	# P17-C: rating bonus от изданий (deluxe/collectors) применяется ДО PressRating.score
	# через project.editions. Бонус накапливается и передаётся отдельным аргументом.
	# P20-A1: если используется новая система selected_editions — rating bonus тоже
	# через неё (deluxe/collectors → старый bonus сохранён для backward compat).
	var edition_rating_bonus: int = _compute_edition_rating_bonus(project)
	var rating: int = PressRating.score(project) + edition_rating_bonus
	var was_bubble: bool = HypeManager.evaluate_bubble(rating)
	# P20.2 / S1 (audit 1.3): единый путь выручки через selected_editions.
	# Legacy _compute_editions_revenue имел двойной счёт (если в project.editions
	# нет "standard" — добавлялся полный base_revenue поверх per-edition выручки).
	# Теперь если selected_editions пуст, но legacy project.editions заполнен —
	# мигрируем содержимое и идём по новому пути (SalesManager → audience_mult).
	# Это устраняет два параллельных денежных пути и расхождение с compute_revenue.
	if project.selected_editions.is_empty() and not project.editions.is_empty():
		project.selected_editions = project.editions.duplicate()
	var revenue: float = SalesManager.compute_revenue(project, rating)
	# Collectors side-effect (+10 репутации) — сохраняем для backward compat,
	# работает для новой системы тоже если collectors в selected_editions.
	_apply_p20_editions_side_effects(project)
	var week: int = TimeManager.current_week
	project.is_released = true
	project.week_released = week
	var released := ReleasedGame.new(
		project.title,
		project.genre_id,
		project.theme_id,
		project.console_id,
		rating,
		revenue,
		week,
	)
	# P10-E1: единый источник истины для «проданных копий». Формула совпадает с
	# той, что показывает release_modal на экране ПРОДАНО (audience * rating_factor * hype_mult).
	# Tooltip миниатюры и release modal теперь читают одно и то же число.
	# P20.2 / S1 (audit 1.1): добавлен audience_mult от изданий — без него
	# sales_units расходился с выручкой (compute_revenue включал множитель изданий,
	# а sales_units — нет). Теперь оба пути идут через единую формулу
	# audience × rating_factor × hype_mult × audience_mult.
	var sales_dict: Dictionary = SalesManager.breakdown(project, rating)
	var audience: float = float(sales_dict.get("audience", 0.0))
	var rating_factor: float = float(sales_dict.get("rating_factor", 0.0))
	var hype_mult: float = float(sales_dict.get("hype_mult", 1.0))
	var audience_mult: float = 1.0
	if not project.selected_editions.is_empty():
		audience_mult = EditionsManager.compute_total_audience_multiplier(project.selected_editions)
	released.sales_units = max(0, int(roundf(audience * rating_factor * hype_mult * audience_mult)))
	GameState.record_release(released)
	# Section 4 (Pass 26) — defer revenue if the UI scene drives the moment.
	# Money lands when the on-screen "first sales" beat fires (Beat 2 in release_modal).
	# Headless and sweep keep the immediate payout to preserve existing assertions.
	if defer_revenue:
		_deferred_revenue[released] = revenue
	else:
		GameState.add_money(revenue)
	# Привязываем релиз к франшизе (рубеж 4): новый IP → создаём, сиквел → добавляем.
	var released_index: int = GameState.released_games.size() - 1
	if project.is_sequel():
		FranchiseManager.add_release(project.parent_franchise_id, released_index)
	else:
		FranchiseManager.create_for_release(released_index)
	_apply_human_layer_effects(rating)
	_apply_reception_effects(project, rating, was_bubble)
	# P15-A #5: культовый резонанс — после основных эффектов.
	_check_cult_resonance(project)
	# P15-A #7: очищаем промо-данные (релиз завершён).
	CriticsManager.clear_promo_for(project)
	# Эндгейм (рубеж 6): prestige за качественные релизы, проверка целей.
	EndgameManager.on_release(released_index)
	# Проход 17 / A #17 — завершить publisher contracts при релизе.
	GameState.complete_publisher_contract_for_release(rating)
	# Текущий проект «закрывается» — игрок может начать новый.
	GameState.current_project = null
	# P16-D: эпохальный glitch — если bug_count > 30 (bug_count ≈ 100 - rating).
	_maybe_emit_glitch(released)
	# P20-A6: триггер экрана выбора дистрибуции. Не блокирующий — UI-слой
	# инстанцирует overlay асинхронно через этот сигнал.
	GameState.post_release_choice_required.emit(released)
	return released


# P16-D: вычислить bug_count и эмитить release_glitch_triggered если порог превышен.
# Bug_count = 100 - rating (inverse rating), порог = 30.
# Severity = (bug_count - 30) / 70, clamp 0..1.
static func _maybe_emit_glitch(rg: ReleasedGame) -> void:
	if rg == null:
		return
	var bug_count: int = clampi(100 - rg.rating, 0, 100)
	if bug_count <= 30:
		return
	# Определяем era_id на момент релиза (тот же паттерн что в _check_cult_resonance).
	var rel_year: int = TimeManager.START_YEAR + int(rg.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_dict: Dictionary = EraManager.era_at_year(rel_year)
	var era_id: String = String(era_dict.get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", "era_8bit"))
	var severity: float = clampf(float(bug_count - 30) / 70.0, 0.0, 1.0)
	GameState.release_glitch_triggered.emit(era_id, severity)


# Эффекты релиза на слой репутации и приёма (рубеж 3):
#  - репутация — по дельтам для рейтинга, плюс штраф за пузырь;
#  - фанбаза — рост при успехе, потеря при провале и пузыре;
#  - критики — эхо в mood (для жанра-фаворита критика);
#  - хайп — сбрасывается в 0 после релиза.
static func _apply_reception_effects(project: Project, rating: int, was_bubble: bool) -> void:
	ReputationManager.apply_release_effect(rating, was_bubble)
	FanbaseManager.apply_release_effect(project, rating, was_bubble)
	CriticsManager.apply_release_echo(project, rating)
	if was_bubble:
		GameState.event_log.append({
			"week": TimeManager.current_week,
			"type": "hype_bubble",
			"project_title": project.title,
			"hype_at_release": GameState.hype,
			"actual_rating": rating,
			"reason": "хайп %.0f обогнал рейтинг %d более чем на %d" % [GameState.hype, rating, HypeManager.BUBBLE_DELTA],
		})
		MoralityTracker.record(MoralityTracker.WEIGHT_HYPE_BUBBLE, "хайп-пузырь: %s" % project.title)
	HypeManager.reset_after_release()


# Эффект релиза на слой людей (рубеж 2):
# успех (rating >= 70) — мораль и отношения растут; провал (≤ 40) — падают.
# В диапазоне 41-69 ничего не делаем — нейтральный итог.
static func _apply_human_layer_effects(rating: int) -> void:
	if rating >= SUCCESS_RATING_THRESHOLD:
		_apply_team_delta(SUCCESS_MORALE_BOOST, SUCCESS_RELATIONSHIP_BOOST, "успешный релиз")
	elif rating <= FAILURE_RATING_THRESHOLD:
		_apply_team_delta(-FAILURE_MORALE_PENALTY, -FAILURE_RELATIONSHIP_PENALTY, "провал релиза")


static func _apply_team_delta(morale_delta: float, relationship_delta: float, reason: String) -> void:
	for emp in GameState.team:
		MoraleManager.apply_change(emp, morale_delta, reason)
	for i in GameState.team.size():
		for j in range(i + 1, GameState.team.size()):
			RelationshipsManager.apply_change(GameState.team[i].id, GameState.team[j].id, relationship_delta, reason)


# --- P15-A #5: культовый резонанс ---

# Загрузить cult_combinations.json (кэш, один раз за сессию).
static func _ensure_cult_loaded() -> void:
	if _cult_loaded:
		return
	_cult_loaded = true
	var path: String = "res://data/cult_combinations.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var arr: Variant = parsed.get("combinations", [])
	if typeof(arr) == TYPE_ARRAY:
		_cult_combinations = arr


# Проверить культовый резонанс для выпущенного проекта.
# Если жанр+тема+эпоха совпали — применить бонусы и эмитить сигнал.
static func _check_cult_resonance(project: Project) -> void:
	if project == null:
		return
	_ensure_cult_loaded()
	if _cult_combinations.is_empty():
		return
	# Определить era_id на момент релиза.
	var rel_year: int = TimeManager.START_YEAR + int(project.week_released / TimeManager.WEEKS_PER_YEAR)
	var era_id: String = String(EraManager.era_at_year(rel_year).get("id", ""))
	if era_id == "":
		era_id = String(EraManager.current_era().get("id", ""))
	# Ищем совпадение в cult_combinations.
	for combo in _cult_combinations:
		if typeof(combo) != TYPE_DICTIONARY:
			continue
		var cg: String = String(combo.get("genre_id", ""))
		var ct: String = String(combo.get("theme_id", ""))
		var ce: String = String(combo.get("era_id", ""))
		if cg != project.genre_id or ct != project.theme_id or ce != era_id:
			continue
		# Совпадение!
		var bonus_rep: int = int(combo.get("bonus_reputation", 0))
		var bonus_cult: int = int(combo.get("bonus_cult_followers", 0))
		# Применить бонусы.
		if bonus_rep > 0:
			ReputationManager.apply_change(float(bonus_rep), "культовый резонанс: %s" % String(combo.get("resonance_name", "")))
		if bonus_cult > 0:
			var old_val: int = GameState.cult_followers
			GameState.cult_followers += bonus_cult
			GameState.cult_followers_changed.emit(GameState.cult_followers, bonus_cult, "культовый резонанс: %s" % String(combo.get("resonance_name", "")))
			GameState.event_log.append({
				"week": TimeManager.current_week,
				"type": "cult_resonance",
				"project_title": project.title,
				"combination_id": String(combo.get("id", "")),
				"resonance_name": String(combo.get("resonance_name", "")),
				"bonus_reputation": bonus_rep,
				"bonus_cult_followers": bonus_cult,
				"cult_followers_before": old_val,
				"cult_followers_after": GameState.cult_followers,
			})
		# Сигнал для UI (release_modal покажет золотую печать).
		GameState.cult_resonance_triggered.emit(combo.duplicate(true))
		# Только одно совпадение за релиз — первое найденное.
		return


# --- P17-C / P20-A1: Editions ---

# Суммировать rating_bonus от всех выбранных изданий.
# P20-A1: предпочитает selected_editions если он непуст; иначе fallback на editions.
static func _compute_edition_rating_bonus(project: Project) -> int:
	if project == null:
		return 0
	var source: Array = project.selected_editions if not project.selected_editions.is_empty() else project.editions
	var total: int = 0
	for ed_id in source:
		total += int(EDITION_RATING_BONUS.get(String(ed_id), 0))
	return total


# P20-A1: side-effects для новой системы изданий.
# Сейчас единственный side-effect — collectors → +10 репутации (как в P17-C).
# Если в будущем deluxe тоже получит side-effect — добавляем здесь.
static func _apply_p20_editions_side_effects(project: Project) -> void:
	if project == null:
		return
	for ed_id in project.selected_editions:
		if String(ed_id) == "collectors":
			ReputationManager.apply_change(10.0, "коллекционное издание: %s" % project.title)


# P20.2 / S1 (audit 1.3): _compute_editions_revenue удалён — был legacy путь
# с двойным счётом выручки (если в project.editions нет "standard" — добавлялся
# полный base_revenue поверх per-edition). Единый источник истины для выручки
# теперь SalesManager.compute_revenue → EditionsManager.compute_total_audience_multiplier.
# Legacy project.editions мигрируется в selected_editions в release() перед расчётом.


# --- Pass 22.1 / B: Pending ports consumer ---

# Advance the port queue by one week. Entries whose release_week has arrived are
# shipped immediately; the rest are kept for future ticks.
# Called from GameState._on_week_tick every week.
static func tick_pending_ports(week: int) -> void:
	var still_pending: Array = []
	for entry in GameState.pending_ports:
		if not (entry is Dictionary):
			continue
		var rel_week: int = int(entry.get("release_week", -1))
		if rel_week > week:
			still_pending.append(entry)
			continue
		_ship_port(entry)
	GameState.pending_ports = still_pending


# Execute a single port delivery: compute revenue, credit the player, log the event.
static func _ship_port(entry: Dictionary) -> void:
	var target_platform: String = String(entry.get("target_platform", ""))
	if target_platform == "":
		return
	# game_title is the key written by release_modal; fall back to source_game_title
	# for entries that may carry an alternate field name.
	var source_game_title: String = String(entry.get("game_title", entry.get("source_game_title", "")))
	# Retrieve the original release rating so port revenue scales with game quality.
	# Fall back to a neutral 60 if the released_games list doesn't have a match yet
	# (e.g. entry was created in the same week as the release in a headless test).
	var rating: float = 60.0
	for rg in GameState.released_games:
		if rg is ReleasedGame and String(rg.title) == source_game_title:
			rating = float(rg.rating)
			break
	var revenue: float = SalesManager.compute_port_revenue(target_platform, rating)
	GameState.money += revenue
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "port_shipped",
		"platform": target_platform,
		"revenue": revenue,
		"source_game": source_game_title,
	})
	if GameState.has_signal("port_shipped"):
		GameState.port_shipped.emit(target_platform, revenue, source_game_title)


# --- Pass 22 / A3: Platform helpers ---

# Default platform for projects created before Pass 22 (or before the UI gives
# the player an explicit pick — sim, headless, test_loop). PO 22.1 rule: shipping
# on own console must hit baseline economy (0/10 sweep collapse came from defaulting
# to a licensed platform with royalty). Own console = 0% royalty, primary contribution
# 1.0, restores pre-P22 baseline. The actual Hardware Lab unlock flag is irrelevant
# here — this is the "self-publish" lane for code paths that never went through
# project setup UI.
static func _ensure_platforms(project: Project) -> void:
	if project == null:
		return
	if not project.selected_platforms.is_empty():
		return
	project.selected_platforms = [PlatformsManager.OWN_CONSOLE_ID]
	project.is_exclusive = true


# --- Pass 26 / Section 4: deferred revenue commit -------------------------

# Credit the previously deferred revenue for a release. Called by the on-screen
# release modal when Beat 2 (first sales) starts so the player feels the cash
# arrive together with the event, not before it. Returns the credited amount;
# zero if nothing was pending for this release (already credited or headless path).
static func commit_revenue(rg: ReleasedGame) -> float:
	if rg == null:
		return 0.0
	if not _deferred_revenue.has(rg):
		return 0.0
	var amount: float = float(_deferred_revenue[rg])
	_deferred_revenue.erase(rg)
	if amount > 0.0:
		GameState.add_money(amount)
	return amount


# Inspect a pending payout without committing it. Used by debug/inspector code.
static func pending_revenue_for(rg: ReleasedGame) -> float:
	if rg == null or not _deferred_revenue.has(rg):
		return 0.0
	return float(_deferred_revenue[rg])
