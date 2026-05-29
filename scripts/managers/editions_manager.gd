class_name EditionsManager
extends RefCounted

# P20-A1: расширенная Editions System.
# Атом «упаковка» карты механик: 4 типа изданий × 10 компонентов = модульная
# калькуляция себестоимости/тиража/выручки. Заменяет упрощённую P17-C-логику
# (множители + EditionsModal) на data-driven систему через data/editions.json.
#
# Архитектура:
#   • Static-методы (паттерн EraManager) — нет state, нет узлов.
#   • Источник истины — ContentLoader.editions() + ContentLoader.edition_components().
#   • Fallback (когда data/editions.json не загружен) — пустые массивы, расчёт
#     возвращает 0. P17-C-логика остаётся в release_manager как backward-compat
#     ветка для проектов без selected_editions.
#
# Контракт revenue:
#   compute_total_revenue(project, base_audience, rating) → {total_revenue, per_edition: [...]}.
#   Per_edition элемент: {edition_id, copies, gross_revenue, cost, profit}.
#
# Кэширование: edition+components часто запрашиваются за тик (UI обновления).
# Используется простой dict-cache; инвалидируется через _invalidate_cache() при
# подмене данных (актуально для тестов).

# In-code fallback на случай, когда data/editions.json отсутствует или сломан.
# Цифры совпадают со спекой P20-A1 — это safety net, не источник истины.
#
# P20.2 / S1 (audit 1.2) — консолидация двух систем множителей:
#   • EDITION_AUDIENCE_BONUS (ниже) — ЕДИНСТВЕННЫЙ источник истины для расчёта
#     аудитории/выручки (через compute_total_audience_multiplier → SalesManager).
#   • copies_multiplier — UI-роль: per-edition тираж-прогноз в edition_packaging.gd
#     (карточка «сколько копий ИМЕННО этого издания»). НЕ участвует в денежном расчёте.
#     Если в будущем UI упаковки уберётся / переедет на EDITION_AUDIENCE_BONUS —
#     поле можно удалить из fallback и data/editions.json.
const _FALLBACK_EDITIONS: Array = [
	{"id": "digital",    "name": "Цифровое",      "base_price": 19.99, "base_cost": 0.50, "copies_multiplier": 3.0,  "default_active": true,  "min_era": "era_online"},  # copies_multiplier — UI per-edition прогноз тиража, см. edition_packaging.gd
	{"id": "standard",   "name": "Стандартное",   "base_price": 39.99, "base_cost": 5.00, "copies_multiplier": 1.0,  "default_active": true,  "min_era": null},
	{"id": "deluxe",     "name": "Делюкс",        "base_price": 59.99, "base_cost": 12.00,"copies_multiplier": 0.4,  "default_active": false, "min_era": null},
	{"id": "collectors", "name": "Коллекционное", "base_price": 99.99, "base_cost": 25.00,"copies_multiplier": 0.15, "default_active": false, "min_era": null},
]
const _FALLBACK_COMPONENTS: Array = [
	{"id": "manual_bw",        "name": "Руководство ч/б",        "price": 0.50, "category": "print"},
	{"id": "manual_color",     "name": "Руководство цветное",    "price": 1.00, "category": "print"},
	{"id": "poster",           "name": "Плакат",                  "price": 0.25, "category": "print"},
	{"id": "sticker",          "name": "Наклейка",                "price": 0.30, "category": "print"},
	{"id": "map",              "name": "Карта мира игры",         "price": 0.50, "category": "print"},
	{"id": "playing_cards",    "name": "Игральные карты",         "price": 0.80, "category": "physical"},
	{"id": "button_badge",     "name": "Значок",                  "price": 1.00, "category": "physical"},
	{"id": "key_ring",         "name": "Брелок",                  "price": 1.20, "category": "physical"},
	{"id": "soundtrack",       "name": "Саундтрек на CD",         "price": 2.00, "category": "media"},
	{"id": "collector_figure", "name": "Коллекционная фигурка",   "price": 2.50, "category": "physical"},
]

# Динамический connector к SalesManager: чтобы избежать циклической зависимости
# в compute_edition_revenue, рейтинг трансформируется в rating_factor локально.
# Формула совпадает с SalesManager.RATING_EXPONENT — поправь синхронно при изменении.
const RATING_EXPONENT_FOR_EDITIONS: float = 1.4

# P20-B4: множители аудитории по изданиям (ВАРИАНТ Б — переинтерпретация изданий).
# Вместо раздельных потоков выручки издания теперь расширяют аудиторию (additive):
#   digital    +0.5 (массовые импульсивные покупатели)
#   standard   +1.0 (базовая аудитория — всегда ядро)
#   deluxe     +0.3 (фанаты серии / жанра)
#   collectors +0.1 (хардкорные коллекционеры)
# Все 4 активны → multiplier = 1.9 → выручка растёт на ~90% vs только standard.
const EDITION_AUDIENCE_BONUS: Dictionary = {
	"digital":    0.5,
	"standard":   1.0,
	"deluxe":     0.3,
	"collectors": 0.1,
}


# P20-B4: суммарный множитель аудитории для набора активных изданий.
# Если active_editions пуст — fallback 1.0 (только base без изданий).
#
# P20.2 / S1 (audit 1.5): пол max(1.0, sum) — defense-in-depth.
# Если игрок (или save с битым составом, или будущий UI без editions_modal'а)
# отправит набор без "standard" (например ["deluxe", "collectors"] = 0.3+0.1=0.4),
# множитель аудитории НЕ должен падать ниже базы 1.0 — иначе игрок «наказывается»
# за выбор более премиальных изданий. UI editions_modal'а уже гарантирует standard
# always checked (disabled checkbox), но цепочка длинная — гарант ставим здесь.
static func compute_total_audience_multiplier(active_editions: Array) -> float:
	if active_editions.is_empty():
		return 1.0
	var sum: float = 0.0
	for ed_id in active_editions:
		sum += float(EDITION_AUDIENCE_BONUS.get(String(ed_id), 0.0))
	return maxf(1.0, sum)


# Все 4 издания (Array of Dictionary). Берём из ContentLoader, если пусто — fallback.
static func get_editions() -> Array:
	var arr: Array = []
	if ContentLoader != null and ContentLoader.is_loaded():
		arr = ContentLoader.editions()
	if arr.is_empty():
		return _FALLBACK_EDITIONS
	return arr


# Все 10 компонентов упаковки.
static func get_components() -> Array:
	var arr: Array = []
	if ContentLoader != null and ContentLoader.is_loaded():
		arr = ContentLoader.edition_components()
	if arr.is_empty():
		return _FALLBACK_COMPONENTS
	return arr


# Компоненты определённой категории ("print", "physical", "media").
static func get_components_by_category(category: String) -> Array:
	var out: Array = []
	for comp in get_components():
		if String(comp.get("category", "")) == category:
			out.append(comp)
	return out


# Получить определение издания по id.
static func get_edition(edition_id: String) -> Dictionary:
	for ed in get_editions():
		if String(ed.get("id", "")) == edition_id:
			return ed
	return {}


# Получить определение компонента по id.
static func get_component(component_id: String) -> Dictionary:
	for comp in get_components():
		if String(comp.get("id", "")) == component_id:
			return comp
	return {}


# Себестоимость одной копии издания = base_cost + сумма цен выбранных компонентов.
# components — Array of String (component_id), или пустой массив.
static func compute_edition_cost(edition_id: String, components: Array) -> float:
	var ed: Dictionary = get_edition(edition_id)
	if ed.is_empty():
		return 0.0
	var total: float = float(ed.get("base_cost", 0.0))
	for comp_id in components:
		var comp: Dictionary = get_component(String(comp_id))
		if not comp.is_empty():
			total += float(comp.get("price", 0.0))
	return total


# Проверка доступности издания по эпохе. min_era=null → всегда доступно.
# min_era ссылается на era_id из data/eras.json (например era_online). Если эпоха
# не существует — недоступно (защита от будущих эпох в Phase 1).
static func is_edition_available_for_era(edition_id: String, current_era: String) -> bool:
	var ed: Dictionary = get_edition(edition_id)
	if ed.is_empty():
		return false
	var min_era_v: Variant = ed.get("min_era", null)
	if min_era_v == null:
		return true
	var min_era_id: String = String(min_era_v)
	if min_era_id == "":
		return true
	# Проверяем что эпоха существует и что текущая >= min по start_year.
	if ContentLoader == null or not ContentLoader.is_loaded():
		return false
	var min_era_dict: Dictionary = ContentLoader.get_era(min_era_id)
	if min_era_dict.is_empty():
		return false  # min_era_id не существует (например era_online в Phase 1)
	var current_era_dict: Dictionary = ContentLoader.get_era(current_era)
	if current_era_dict.is_empty():
		return false
	return int(current_era_dict.get("start_year", 0)) >= int(min_era_dict.get("start_year", 0))


# Выручка от одного издания с учётом выбранных компонентов.
# Параметры:
#   project — для контекста (genre/console).
#   edition_id — какое издание считаем.
#   base_audience — аудитория консоли (передаёт вызывающий, обычно SalesManager._audience).
#   base_rating — рейтинг прессы (0..100).
#   components — Array of String component_id для этого издания.
# Возвращает {copies, gross_revenue, cost, profit}.
#
# P20.2 / S1 (audit 1.2): источник тиража — EDITION_AUDIENCE_BONUS (тот же, что
# использует SalesManager). Раньше тут жил copies_multiplier — это второй
# параллельный путь выручки, расходился со sweep и live (см. audit 1.4).
# Теперь per-edition copies = base_audience × rating_factor × EDITION_AUDIENCE_BONUS[id].
# copies_multiplier остался только для UI-прогноза в edition_packaging.gd.
static func compute_edition_revenue(
	project: Project,
	edition_id: String,
	base_audience: float,
	base_rating: int,
	components: Array = [],
) -> Dictionary:
	var ed: Dictionary = get_edition(edition_id)
	if ed.is_empty():
		return {"copies": 0, "gross_revenue": 0.0, "cost": 0.0, "profit": 0.0}
	# rating_factor — нелинейный множитель «как сильно рейтинг влияет на тираж».
	# Совпадает с формулой SalesManager.compute_revenue.
	var rating_factor: float = pow(clampf(float(base_rating) / 100.0, 0.0, 1.0), RATING_EXPONENT_FOR_EDITIONS)
	# Единый источник истины: множитель аудитории по EDITION_AUDIENCE_BONUS.
	var audience_bonus: float = float(EDITION_AUDIENCE_BONUS.get(edition_id, 0.0))
	# Базовый тираж этого издания. base_audience уже учитывает market_share/downturn
	# от SalesManager — мы только распределяем по изданиям через audience_bonus.
	var copies: float = base_audience * rating_factor * audience_bonus
	var price: float = float(ed.get("base_price", 0.0))
	var per_unit_cost: float = compute_edition_cost(edition_id, components)
	var gross_revenue: float = copies * price
	var total_cost: float = copies * per_unit_cost
	var profit: float = gross_revenue - total_cost
	return {
		"copies": int(roundf(copies)),
		"gross_revenue": gross_revenue,
		"cost": total_cost,
		"profit": profit,
		"per_unit_price": price,
		"per_unit_cost": per_unit_cost,
	}


# Суммарная выручка по всем активным изданиям проекта.
# project.selected_editions — Array of edition_id; project.edition_components —
# Dictionary edition_id → Array of component_id.
# Возвращает {total_revenue, total_profit, per_edition: Array of dict}.
static func compute_total_revenue(
	project: Project,
	base_audience: float,
	rating: int,
) -> Dictionary:
	var per_edition: Array = []
	var total_revenue: float = 0.0
	var total_profit: float = 0.0
	if project == null:
		return {"total_revenue": 0.0, "total_profit": 0.0, "per_edition": per_edition}
	var selected: Array = project.selected_editions if not project.selected_editions.is_empty() else []
	if selected.is_empty():
		return {"total_revenue": 0.0, "total_profit": 0.0, "per_edition": per_edition}
	var components_map: Dictionary = project.edition_components if project.edition_components is Dictionary else {}
	for ed_id_v in selected:
		var ed_id: String = String(ed_id_v)
		var components_for_ed: Array = []
		var raw_comps: Variant = components_map.get(ed_id, [])
		if typeof(raw_comps) == TYPE_ARRAY:
			components_for_ed = raw_comps as Array
		var per: Dictionary = compute_edition_revenue(project, ed_id, base_audience, rating, components_for_ed)
		per["edition_id"] = ed_id
		per_edition.append(per)
		total_revenue += float(per.get("gross_revenue", 0.0))
		total_profit += float(per.get("profit", 0.0))
	return {
		"total_revenue": total_revenue,
		"total_profit": total_profit,
		"per_edition": per_edition,
	}


# Утилита: список изданий, доступных в текущей эпохе. Используется UI упаковки
# чтобы серым подсветить недоступные. current_era — era_id из EraManager.
static func available_editions_for_era(current_era: String) -> Array:
	var out: Array = []
	for ed in get_editions():
		var ed_id: String = String(ed.get("id", ""))
		if is_edition_available_for_era(ed_id, current_era):
			out.append(ed)
	return out
