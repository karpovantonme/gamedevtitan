class_name Project
extends RefCounted

# Модель проекта (атом 1 карты механик).
# RefCounted — не Node: модели не плодят узлы (дисциплина узлов из CLAUDE.md).
#
# Фокус-модель (рубеж 1 Фазы 1): все 4 стадии развиваются параллельно,
# игрок задаёт focus_weights — куда направить усилия команды. Веса нормируются
# так, чтобы их сумма была 1. Стадия с нулевым фокусом всё равно продвигается
# по MIN_FOCUS_FRACTION (см. DevelopmentSim) — без «мёртвых» стадий.
#
# Проход 10 / Этап 1 (вовлечённость разработки, 2026-05-25):
# focus_weights теперь редактируется ПО ХОДУ разработки через set_focus().
# DevelopmentSim читает focus_weights каждый тик — изменение применяется мгновенно
# к следующему тику симуляции. Сигнал focus_changed уведомляет UI о новой
# раскладке (live-обновление слайдеров + блока «Что влияет на результат»).

signal focus_changed  # focus_weights изменился; параметры не нужны — UI читает project.focus_weights напрямую

const STAGES: Array[String] = ["design", "code", "art", "sound"]

var title: String
var genre_id: String
var theme_id: String
var console_id: String
var parent_franchise_id: String = ""  # рубеж 4: пусто = новый IP, иначе сиквел

var focus_weights: Dictionary = {}  # stage -> 0.0..1.0, сумма = 1.0
var progress: Dictionary = {}       # stage -> 0.0..1.0
var quality: Dictionary = {}        # stage -> накопленное качество стадии

var is_released: bool = false
var week_started: int = 0
var week_released: int = 0

# P17-C: выбранные издания при релизе. Default ["standard"].
# Заполняется EditionsModal перед вызовом ReleaseManager.release().
# DEPRECATED in P20-A1: используется как backward-compat fallback в release_manager,
# когда selected_editions пуст (старый save / EditionsModal flow без UI упаковки).
var editions: Array = ["standard"]

# P20-A1: новая расширенная Editions System.
# selected_editions: Array of edition_id (String) — какие издания выпускаются.
# edition_components: Dictionary edition_id (String) → Array of component_id (String) —
#   состав упаковки для каждого активного издания.
# Заполняются edition_packaging.tscn перед ReleaseManager.release(). Если пусты —
# release/SalesManager падают на старый путь через editions (P17-C логика).
var selected_editions: Array = []
var edition_components: Dictionary = {}

# Pass 22 / A3 — Platform selection and port flow.
# selected_platforms: list of platform ids chosen at project start (min 1).
# is_exclusive: true when exactly one platform selected. SalesManager and
#   HypeManager apply exclusive bonuses based on this flag.
# pending_ports: ports queued via ship-now-port-later. Each entry:
#   {target_platform, release_week, cost, game_title}
#   Written here at release time; consumed by a future weekly tick handler.
var selected_platforms: Array = []
var is_exclusive: bool = false
var pending_ports: Array = []

# Marketing campaign chosen on MarketingPickerModal, just before release.
# "none" is the baseline: zero cost, zero hype contribution — matches the
# pre-marketing economy exactly (sweep gate). Levels: none/small/medium/blockbuster.
var marketing_level: String = "none"

# Snapshot of EconomyForecast.predict_total_cost at project start. Marketing
# cost is computed as cost_mult × dev_cost_estimate, so the player sees a
# stable price on the picker regardless of weekly burn. 0.0 for legacy paths
# (sweep, headless, test fixtures) — combined with marketing_level=="none"
# they contribute zero spend.
var dev_cost_estimate: float = 0.0


func _init(p_title: String, p_genre: String, p_theme: String, p_console: String, p_week_started: int = 0, p_focus: Dictionary = {}, p_parent_franchise: String = "") -> void:
	title = p_title
	genre_id = p_genre
	theme_id = p_theme
	console_id = p_console
	week_started = p_week_started
	parent_franchise_id = p_parent_franchise
	focus_weights = _normalize_focus(p_focus)
	for stage in STAGES:
		progress[stage] = 0.0
		quality[stage] = 0.0


func is_sequel() -> bool:
	return parent_franchise_id != ""


# Стадия с максимальным прогрессом — для UI «что сейчас сильнее идёт».
func dominant_stage() -> String:
	var best: String = STAGES[0]
	var best_value: float = -1.0
	for stage in STAGES:
		var v: float = float(progress.get(stage, 0.0))
		if v > best_value:
			best_value = v
			best = stage
	return best


func is_finished() -> bool:
	for stage in STAGES:
		if float(progress.get(stage, 0.0)) < 1.0:
			return false
	return true


# Средневзвешенное качество по стадиям. Вес стадии = focus_weight игрока:
# куда игрок «вёз», то и определяет восприятие игры. Прессе важнее то,
# на что упирался разработчик — это и есть прозрачный «авторский фокус».
func overall_quality() -> float:
	var total: float = 0.0
	for stage in STAGES:
		total += float(quality.get(stage, 0.0)) * float(focus_weights.get(stage, 0.25))
	return total


# Время разработки в неделях. Если проект не релизнут — от week_started до сейчас.
func weeks_in_dev(current_week: int) -> int:
	var end_week: int = week_released if is_released else current_week
	return max(0, end_week - week_started)


# P8-S1: сериализация проекта для save.json.
# focus_weights/progress/quality — Dictionary[String, float] (JSON-friendly).
func to_dict() -> Dictionary:
	return {
		"title": title,
		"genre_id": genre_id,
		"theme_id": theme_id,
		"console_id": console_id,
		"parent_franchise_id": parent_franchise_id,
		"focus_weights": focus_weights.duplicate(),
		"progress": progress.duplicate(),
		"quality": quality.duplicate(),
		"is_released": is_released,
		"week_started": week_started,
		"week_released": week_released,
		"editions": editions.duplicate(),
		# P20-A1: расширенная Editions System.
		"selected_editions": selected_editions.duplicate(),
		"edition_components": edition_components.duplicate(true),
		# Pass 22 / A3 — platform fields.
		"selected_platforms": selected_platforms.duplicate(),
		"is_exclusive": is_exclusive,
		"pending_ports": pending_ports.duplicate(true),
		"marketing_level": marketing_level,
		"dev_cost_estimate": dev_cost_estimate,
	}


# P8-S1: восстановление проекта из dict.
static func from_dict(d: Dictionary) -> Project:
	var p := Project.new(
		String(d.get("title", "")),
		String(d.get("genre_id", "")),
		String(d.get("theme_id", "")),
		String(d.get("console_id", "")),
		int(d.get("week_started", 0)),
		Dictionary(d.get("focus_weights", {})).duplicate(),
		String(d.get("parent_franchise_id", ""))
	)
	# progress/quality перетираем восстановленными значениями (поверх нулей из _init).
	p.progress = Dictionary(d.get("progress", {})).duplicate()
	p.quality = Dictionary(d.get("quality", {})).duplicate()
	# Гарантия: все 4 стадии в обоих словарях.
	for stage in STAGES:
		if not p.progress.has(stage):
			p.progress[stage] = 0.0
		if not p.quality.has(stage):
			p.quality[stage] = 0.0
	p.is_released = bool(d.get("is_released", false))
	p.week_released = int(d.get("week_released", 0))
	# P17-C: editions (default ["standard"] если поле отсутствует в старых save).
	var saved_editions: Variant = d.get("editions", null)
	if typeof(saved_editions) == TYPE_ARRAY and not (saved_editions as Array).is_empty():
		p.editions = (saved_editions as Array).duplicate()
	else:
		p.editions = ["standard"]
	# P20-A1: selected_editions + edition_components (default [] / {} — старые save без поля).
	var saved_selected: Variant = d.get("selected_editions", null)
	if typeof(saved_selected) == TYPE_ARRAY:
		p.selected_editions = (saved_selected as Array).duplicate()
	else:
		p.selected_editions = []
	var saved_components: Variant = d.get("edition_components", null)
	if typeof(saved_components) == TYPE_DICTIONARY:
		p.edition_components = (saved_components as Dictionary).duplicate(true)
	else:
		p.edition_components = {}
	# Pass 22 / A3 — platform fields (default empty → legacy project).
	var saved_platforms: Variant = d.get("selected_platforms", null)
	if typeof(saved_platforms) == TYPE_ARRAY:
		p.selected_platforms = (saved_platforms as Array).duplicate()
	else:
		p.selected_platforms = []
	p.is_exclusive = bool(d.get("is_exclusive", false))
	var saved_ports: Variant = d.get("pending_ports", null)
	if typeof(saved_ports) == TYPE_ARRAY:
		p.pending_ports = (saved_ports as Array).duplicate(true)
	else:
		p.pending_ports = []
	# Marketing fields default to none/0.0 for legacy saves — matches baseline.
	p.marketing_level = String(d.get("marketing_level", "none"))
	p.dev_cost_estimate = float(d.get("dev_cost_estimate", 0.0))
	return p


# Проход 10 / Этап 1: live-корректировка фокуса.
# Игрок крутит слайдер стадии в project_modal — этот метод устанавливает
# новый вес для `stage` и pro-rata пересчитывает остальные три так,
# чтобы сумма снова была 1.0.
#
# Принцип pro-rata: «забираем разницу у остальных пропорционально их текущим
# долям». Если игрок поднимает design 0.25 → 0.50, оставшиеся 0.50 делятся
# между code/art/sound в той же пропорции, в какой были (равной — по 0.166).
# Если у остальных все нули — раздаём поровну (fallback на равные доли).
#
# Edge cases:
# - new_value <= 0.0 → ставим 0.0 для stage, остальные делят 1.0 pro-rata.
# - new_value >= 1.0 → ставим 1.0 для stage, остальные = 0.0 (DevelopmentSim
#   всё равно подтянет MIN_FOCUS_FRACTION = 0.2 для каждой стадии).
# - неизвестный stage → no-op (защита от опечаток).
# - после релиза проекта — no-op (focus_weights уже не влияет).
func set_focus(stage: String, new_value: float) -> void:
	if is_released:
		return
	if not (stage in STAGES):
		return
	new_value = clampf(new_value, 0.0, 1.0)
	var remainder: float = 1.0 - new_value
	# Сумма текущих долей у «остальных» стадий — основа pro-rata.
	var others_sum: float = 0.0
	for s in STAGES:
		if s == stage:
			continue
		others_sum += max(0.0, float(focus_weights.get(s, 0.0)))
	var out: Dictionary = {}
	out[stage] = new_value
	if others_sum > 0.0001:
		# Pro-rata: каждая «другая» стадия получает свой share от remainder.
		for s in STAGES:
			if s == stage:
				continue
			var prev: float = max(0.0, float(focus_weights.get(s, 0.0)))
			out[s] = remainder * (prev / others_sum)
	else:
		# Fallback — все «другие» = 0 (или одна стадия = 1.0). Делим remainder поровну.
		var equal_share: float = remainder / float(STAGES.size() - 1)
		for s in STAGES:
			if s == stage:
				continue
			out[s] = equal_share
	# Финальная нормализация — страхует от плавающих ошибок суммы.
	focus_weights = _normalize_focus(out)
	focus_changed.emit()


# --- internals ---

static func _normalize_focus(raw: Dictionary) -> Dictionary:
	# Если пусто или все нули — равные доли.
	var sum: float = 0.0
	var out: Dictionary = {}
	for stage in STAGES:
		var v: float = max(0.0, float(raw.get(stage, 0.0)))
		out[stage] = v
		sum += v
	if sum <= 0.0:
		for stage in STAGES:
			out[stage] = 1.0 / float(STAGES.size())
		return out
	for stage in STAGES:
		out[stage] = float(out[stage]) / sum
	return out
