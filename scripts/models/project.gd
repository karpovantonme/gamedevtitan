class_name Project
extends RefCounted

# Модель проекта (атом 1 карты механик).
# RefCounted — не Node: модели не плодят узлы (дисциплина узлов из CLAUDE.md).
#
# Фокус-модель (рубеж 1 Фазы 1): все 4 стадии развиваются параллельно,
# игрок задаёт focus_weights — куда направить усилия команды. Веса нормируются
# так, чтобы их сумма была 1. Стадия с нулевым фокусом всё равно продвигается
# по MIN_FOCUS_FRACTION (см. DevelopmentSim) — без «мёртвых» стадий.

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
	return p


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
