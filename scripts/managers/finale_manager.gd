class_name FinaleManager
extends RefCounted

# Preload — даёт доступ к enum FinaleState / Ending без зависимости от
# глобальной регистрации class_name (которая иногда не подхватывается при
# горячей перезагрузке скриптов).
const FinaleStateConst = preload("res://scripts/finale/finale_state.gd")

# Мета-финал (рубеж 7 Фазы 1 + Проход 21 Stanley Parable финал).
#
# ИСТОРИЯ МОДЕЛИ:
#   До P21: «лабиринт из 4 уровней + 3 default-ветки + negative». Был встроен
#   в test_loop / sweep / headless_run / phase_0_ui (level 0 stats screen,
#   level 3 outro). См. _level_data(0..3) и _level_3_data() ниже.
#
#   С P21 (АДДЕНДУМ 2026-05-29, решение PO #0,1,2): канон — слоёвая модель
#   Stanley Parable (FinaleState enum: NORMAL → LAYER_0..LAYER_3 → ENDING_*).
#   Концовок 6 (Ending enum: ARCHITECT/GREEDY/SLEEPY/BURNED/BREAKER/TRANQUILITY).
#   Триггер БЕЗ era_9_distributed (нет такой эпохи в Phase 1).
#
# КАК СВЕДЕНО:
#   Legacy API (maybe_trigger_finale / apply_choice / choose / current_level /
#   FINALE_LEVELS / _level_data / _level_3_data) сохранён КАК ЕСТЬ, но теперь
#   работает на каноническом int-поле `GameState.finale_layer`. «In progress»
#   у legacy = LAYER_0_BLEEDING..LAYER_3_META; «completed» = ENDING_DONE.
#   Этот legacy слой по-прежнему кормит test_loop, sweep, sim/headless,
#   phase_0_ui level-0/3 рендеры — теперь без shadow String.
#
#   Новая слоёвая модель работает на новом int-поле `GameState.finale_layer`
#   (FinaleStateConst.FinaleState). API ниже под комментарием «=== P21 ===».
#   Тексты legacy _level_data(0..2) и _level_3_data() доступны новым слоям
#   через get_legacy_layer_narrative(layer_int) и get_legacy_level_3_for_branch
#   (для A2/A3/A4/A6).
#
# Развилка legacy obычная / негативная — по MoralityTracker.is_negative_branch().
# Тон — пост-ирония из tribute-manifesto.
#
# Триггер legacy (решение F, P-7):
#  - все 5 эндгейм-целей выполнены, ИЛИ
#  - год игры ≥ FINALE_TRIGGER_YEAR (2010), ИЛИ
#  - явная кнопка «Закончить партию» (request_finale()).
# Решение PO 1 (АДДЕНДУМ): УСЛОВИЕ ЭПОХИ НЕ ВВОДИМ — `era_9_distributed`
# в data/eras.json не существует (это Phase 2). Опционально к legacy:
# rep >= FINALE_REP_TRIGGER + has_cult_release (см. _trigger_condition_met).

# Pass 29 — finale anchors to summer 2026 (end of era_modern). The earlier
# achievement-based triggers (Tier 5 endgame goals, rep + cult release) used
# to fire well inside the playthrough, clipping the modern / future arc and
# the sweep. They are removed from _trigger_condition_met below; Tier 5 stays
# as a gameplay peak but no longer ends the run. Bankruptcy still leads to a
# Greedy/failure ending through CrisisManager — that path is intentional.
const FINALE_TRIGGER_YEAR: int = 2026
const FINALE_LEVELS: int = 4  # legacy 4-уровневый лабиринт (не трогаем)
const PROLOGUE_GREED_LIMIT: int = 50

# === P21 — пороги новой слоёвой модели ===

# Триггер «культовый путь» (решение 1 PO, без era_9): rep >= порог + has_cult_release.
const FINALE_REP_TRIGGER: float = 95.0

# Прогрессия слоёв (P21 кикоф, секция A1):
const LAYER_0_TO_1_WEEKS: int = 5
const LAYER_1_TO_2_REACTIONS: int = 8
const LAYER_2_TO_3_MANIPULATIONS: int = 15
const TRANQUILITY_IDLE_SECONDS: float = 30.0 * 60.0  # 30 минут idle → скрытая
const BREAKER_BROKE_UI_THRESHOLD: int = 5
const BURNED_HIGH_BURNOUT_COUNT: int = 3
const ARCHITECT_FRANCHISE_GAMES: int = 5
const ARCHITECT_AVG_RATING: int = 80


# Сигнал: смена слоя финала. Слушают A2-A5 (layer-systems) + phase_0_ui (UI swap).
# Передаётся номер нового слоя (FinaleStateConst.FinaleState).
# RefCounted-классы не могут иметь signals — используем GameState как proxy.
# См. GameState.finale_layer_changed / finale_ending_chosen (P21).


# === LEGACY API — НЕ ТРОГАТЬ ===

# Зовётся раз в неделю в эндгейме (через GameState._on_week_tick).
static func maybe_trigger_finale() -> void:
	if not GameState.endgame_active:
		return
	if GameState.finale_offered:
		return
	if not _trigger_condition_met():
		return
	_spawn_finale_event("автоматический триггер")


# Явный запрос игрока через UI-кнопку «Закончить партию».
static func request_finale() -> bool:
	if not GameState.endgame_active or GameState.finale_offered:
		return false
	_spawn_finale_event("игрок выбрал завершить партию")
	return true


# LEGACY: получить «уровень лабиринта» как Dictionary (level 0..3).
# Используется phase_0_ui level-0/3 рендерами, test_loop, headless_run, sweep.
# "In progress" is read from enum finale_layer (NORMAL and ENDING_DONE are
# treated as "not in the maze").
static func current_level() -> Dictionary:
	if not _legacy_maze_active():
		return {}
	if GameState.finale_level < 0 or GameState.finale_level >= FINALE_LEVELS:
		return {}
	return _level_data(GameState.finale_level)


# LEGACY: применить выбор на текущем уровне.
static func choose(option_key: String) -> bool:
	if not _legacy_maze_active():
		return false
	var level: Dictionary = current_level()
	if level.is_empty():
		return false
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_choice",
		"level": GameState.finale_level,
		"choice": option_key,
	})
	GameState.finale_level += 1
	if GameState.finale_level >= FINALE_LEVELS:
		_complete_finale()
	return true


# Точка входа в финал из EventsManager. Переключает finale_layer на
# LAYER_0_BLEEDING и эмитит layer_changed (через setter game_state.gd).
static func apply_choice(_ev: Dictionary, _choice_key: String) -> void:
	GameState.finale_level = 0
	GameState.finale_branch = "negative" if MoralityTracker.is_negative_branch() else "default"
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_triggered",
		"branch": GameState.finale_branch,
		"greed_score": GameState.greed_score,
	})
	GameState.finale_triggered.emit(GameState.finale_branch)
	# P21: войти в слоёвую модель — Слой 0 «Просачивание».
	_set_layer(FinaleStateConst.FinaleState.LAYER_0_BLEEDING)


# === P21 — НОВЫЙ API ===

# Проверка: финал активен (хоть один из «боевых» слоёв).
# Используется SaveManager.WM_CLOSE guard (решение PO #3) и менеджерами Слоёв.
static func is_finale_active() -> bool:
	var s: int = GameState.finale_layer
	return s >= FinaleStateConst.FinaleState.LAYER_0_BLEEDING and s <= FinaleStateConst.FinaleState.ENDING_PLAYING


# Проверка конкретного слоя.
static func is_in_layer(layer: int) -> bool:
	return GameState.finale_layer == layer


# Проверка: игрок в Слое 3 (мета). Используется WM_CLOSE guard в SaveManager:
# в Слое 3 финал перехватывает закрытие окна, не автосейв (решение PO #3).
static func is_in_layer_3() -> bool:
	return GameState.finale_layer == FinaleStateConst.FinaleState.LAYER_3_META


# Текущий слой (FinaleStateConst.FinaleState).
static func current_layer() -> int:
	return GameState.finale_layer


# Текущая концовка (FinaleStateConst.Ending) или -1 если ещё не определена.
static func current_ending() -> int:
	return GameState.finale_ending


# Переключение слоя с проверкой условий (вызывается из A2-A5 layer-systems).
# Если условие не выполнено — возвращает false; иначе переключает + эмитит сигнал.
static func progress_to_layer(next_layer: int) -> bool:
	if not _can_progress(GameState.finale_layer, next_layer):
		return false
	_set_layer(next_layer)
	return true


# Определить концовку по профилю игрока.
# Приоритеты (первое подошедшее условие, см. P21 кикоф):
#   1. idle_seconds_in_finale >= 30 мин → TRANQUILITY (скрытая)
#   2. broke_ui_count >= 5 → BREAKER
#   3. team_high_burnout_count >= 3 → BURNED
#   4. has_franchise_5_plus AND avg_rating >= 80 → ARCHITECT
#   5. money < 0 OR has_bankruptcy_history → GREEDY
#   6. default → SLEEPY
# Возвращает FinaleStateConst.Ending значение. Не пишет в state (это делает
# play_ending). Чистая функция от GameState.
static func choose_ending() -> int:
	if GameState.finale_idle_seconds >= TRANQUILITY_IDLE_SECONDS:
		return FinaleStateConst.Ending.TRANQUILITY
	if GameState.broke_ui_count >= BREAKER_BROKE_UI_THRESHOLD:
		return FinaleStateConst.Ending.BREAKER
	if GameState.team_high_burnout_count >= BURNED_HIGH_BURNOUT_COUNT:
		return FinaleStateConst.Ending.BURNED
	if _has_franchise_5_plus_with_avg_rating(ARCHITECT_AVG_RATING):
		return FinaleStateConst.Ending.ARCHITECT
	if GameState.money < 0.0 or _has_bankruptcy_history():
		return FinaleStateConst.Ending.GREEDY
	return FinaleStateConst.Ending.SLEEPY


# Зарегистрировать выбранную концовку: переключить слой на ENDING_PLAYING +
# эмитить сигнал ending_chosen (phase_0_ui подхватит и swap'нет на сцену).
static func play_ending(ending_id: int) -> void:
	if ending_id < 0 or ending_id >= FinaleStateConst.ENDING_NAMES.size():
		push_warning("[FinaleManager] play_ending invalid id=%d" % ending_id)
		return
	GameState.finale_ending = ending_id
	_set_layer(FinaleStateConst.FinaleState.ENDING_PLAYING)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_ending_chosen",
		"ending": FinaleStateConst.ENDING_NAMES[ending_id],
	})
	if GameState.has_signal("finale_ending_chosen"):
		GameState.finale_ending_chosen.emit(ending_id)


# Сбросить финал в NORMAL (debug overlay «Сброс финала»).
static func reset_finale() -> void:
	GameState.finale_level = 0
	GameState.finale_branch = ""
	GameState.finale_offered = false
	GameState.finale_layer = FinaleStateConst.FinaleState.NORMAL  # setter эмитит
	GameState.finale_ending = -1
	GameState.finale_idle_seconds = 0.0
	GameState.broke_ui_count = 0
	GameState.narrator_reactions_count = 0
	GameState.ui_manipulations_count = 0


# === P21 / B1 — E5: complete_ending() ===

# Тонкий wrapper: концовка сыграна, фиксируем финальный state.
# Вызывается из скриптов endings/*.gd вместо прямого GameState.finale_layer = 6.
# Ставит ending + ENDING_DONE через setter (автосинк legacy + emit).
static func complete_ending(ending: int) -> void:
	GameState.finale_ending = ending
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE  # setter делает sync + emit
	# finale_ending_chosen — phase_0_ui слушает для swap на сцену концовки.
	# В play_ending() сигнал уже эмитится; здесь эмитим только если ending_chosen
	# ещё не был (концовка завершается без play_ending → complete_ending напрямую).
	if GameState.has_signal("finale_ending_chosen"):
		GameState.finale_ending_chosen.emit(ending)


# === Legacy → P21 ассеты (передача текстов A2/A3/A4/A6) ===

# Тексты legacy _level_data(0..2) для слоёвой модели A2/A3/A4 (transitions).
# Возвращает Dictionary с полями {title, prompt} или {} если уровень вне диапазона.
static func get_legacy_layer_narrative(layer: int) -> Dictionary:
	# Маппинг слоёв на legacy уровни:
	#   LAYER_0_BLEEDING (1) ↔ level 0 "Конец"
	#   LAYER_1_VOICE (2)    ↔ level 1 "Странное чувство"
	#   LAYER_2_BROKEN (3)   ↔ level 2 "Игра знает, что это лабиринт"
	# Слой 3 (мета) не имеет legacy-аналога — там A5 строит свою сцену.
	var legacy_idx: int = -1
	match layer:
		FinaleStateConst.FinaleState.LAYER_0_BLEEDING: legacy_idx = 0
		FinaleStateConst.FinaleState.LAYER_1_VOICE:    legacy_idx = 1
		FinaleStateConst.FinaleState.LAYER_2_BROKEN:   legacy_idx = 2
		_: return {}
	var lvl: Dictionary = _level_data(legacy_idx)
	if lvl.is_empty():
		return {}
	return {
		"title": lvl.get("title", ""),
		"prompt": lvl.get("prompt", ""),
	}


# Тексты legacy _level_3_data для A6 (концовки). Передаёт текст по ветке.
# branch_name: "default_legend" (5 целей) / "default_decent" (3-4) /
# "default_modest" (0-2) / "negative".
# Используется A6 как narrative payload для концовок ARCHITECT/SLEEPY/GREEDY.
static func get_legacy_level_3_for_branch(branch_name: String) -> String:
	var saved_branch: String = GameState.finale_branch
	var saved_goals: Dictionary = GameState.endgame_goals.duplicate(true)
	# Подменяем GameState чтобы _level_3_data вернул нужный вариант, потом восстанавливаем.
	match branch_name:
		"negative":
			GameState.finale_branch = "negative"
		"default_legend":
			GameState.finale_branch = "default"
			GameState.endgame_goals = {}
			for gid in EndgameManager.GOAL_IDS:
				GameState.endgame_goals[gid] = true
		"default_decent":
			GameState.finale_branch = "default"
			GameState.endgame_goals = {}
			for i in range(3):
				if i < EndgameManager.GOAL_IDS.size():
					GameState.endgame_goals[EndgameManager.GOAL_IDS[i]] = true
		"default_modest", _:
			GameState.finale_branch = "default"
			GameState.endgame_goals = {}
	var lvl: Dictionary = _level_3_data()
	GameState.finale_branch = saved_branch
	GameState.endgame_goals = saved_goals
	return String(lvl.get("prompt", ""))


# === internals ===

# P21: проверка валидности перехода между слоями. Прогрессия строго вперёд;
# назад только через reset_finale().
static func _can_progress(current: int, next: int) -> bool:
	# Разрешены только переходы +1 в пределах enum.
	if next <= current:
		return false
	if next > FinaleStateConst.FinaleState.ENDING_DONE:
		return false
	# Между LAYER_3_META и ENDING_PLAYING — только через play_ending (не через progress).
	# Но debug-overlay может прыгать в любой слой — поэтому progress_to_layer
	# не блокирует. Жёсткие гарды у P21 layer-systems (A2-A5) сами решают.
	return true


# P21: установка слоя + emit сигнала.
# P21 / B1 — E1: explicit finale_layer_changed.emit убран — setter game_state.gd
# эмитит автоматически при присваивании finale_layer = new_layer.
static func _set_layer(new_layer: int) -> void:
	if GameState.finale_layer == new_layer:
		return
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_layer_changed",
		"new_layer": new_layer,
	})
	GameState.finale_layer = new_layer  # setter эмитит finale_layer_changed


# === Helpers для choose_ending ===

# has_franchise_5_plus AND avg_rating >= N: ищем франшизу с release_count >= 5
# и средним рейтингом по её играм >= порога. Источник:
# FranchiseManager.create_for_release пишет в GameState.franchises записи с
# release_count + release_indices. Проверка делает то же что Tier 5 unlock
# (см. game_state.gd:_check_tier5_unlock).
static func _has_franchise_5_plus_with_avg_rating(rating_threshold: int) -> bool:
	for fid in GameState.franchises.keys():
		var rec: Dictionary = GameState.franchises[fid]
		if int(rec.get("release_count", 0)) < ARCHITECT_FRANCHISE_GAMES:
			continue
		var indices: Array = rec.get("release_indices", [])
		if indices.is_empty():
			continue
		var sum_rating: int = 0
		var cnt: int = 0
		for idx in indices:
			var idx_i: int = int(idx)
			if idx_i >= 0 and idx_i < GameState.released_games.size():
				sum_rating += int(GameState.released_games[idx_i].rating)
				cnt += 1
		if cnt > 0 and (sum_rating / cnt) >= rating_threshold:
			return true
	return false


# has_bankruptcy_history: ищем в event_log записи типа "crisis_*" или
# "publisher_contract_overdue_penalty" или "unpaid_wages". Если нет — false.
# Альтернативно: GameState.last_crisis_week > -999 (был ли когда-то кризис).
# TODO P22: формальный флаг bankruptcy_history в GameState (сейчас derived).
static func _has_bankruptcy_history() -> bool:
	if GameState.last_crisis_week > -999:
		return true
	for entry in GameState.event_log:
		var t: String = String(entry.get("type", ""))
		if t.begins_with("crisis"):
			return true
		if t == "unpaid_wages" or t == "employee_left":
			if String(entry.get("reason", "")) == "unpaid_wages":
				return true
	return false


# Finale trigger (Pass 29 — single anchor on year 2026):
# Only the year condition remains. Tier 5 goals and rep + cult release were
# early triggers that fired mid-arc and cut the modern / future spectrum
# short; they're removed so the finale crowns the full path. Tier 5 stays as
# a gameplay peak inside endgame, not a trigger. The crisis / bankruptcy
# path (Greedy ending) is handled outside this function and still fires
# early when the studio actually fails.
static func _trigger_condition_met() -> bool:
	return TimeManager.get_year() >= FINALE_TRIGGER_YEAR


# Есть ли среди релизов «культовый» (cult_resonance triggered хотя бы раз).
# Источник: GameState.cult_followers > 0 — следователи накапливаются ТОЛЬКО
# при срабатывании cult_combination (P15-A #5). Это достаточный прокси.
static func _has_cult_release() -> bool:
	return GameState.cult_followers > 0


static func _spawn_finale_event(reason: String) -> void:
	GameState._events_counter += 1
	var ev: Dictionary = {
		"id": GameState._events_counter,
		"type": "meta_finale_started",
		"created_week": TimeManager.current_week,
		"deadline_week": TimeManager.current_week + 12,
		"summary": "Студия дошла до своего финала. Что-то стучит изнутри игры — это или ваша первая игра, или ваша последняя.",
		"options": [
			{"key": "enter", "label": "Открыть дверь", "summary": "Студия принимает свой финал."},
		],
		"default": "enter",
	}
	GameState.pending_events.append(ev)
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "event_pending",
		"event_id": ev.id,
		"event_type": "meta_finale_started",
		"reason": reason,
	})
	GameState.life_event_pending.emit(ev)
	GameState.finale_offered = true


# "Legacy maze in progress" predicate, used by current_level/choose. True when
# finale_layer is in the in-progress band (LAYER_0_BLEEDING..LAYER_3_META) and
# false on NORMAL / ENDING_PLAYING / ENDING_DONE.
static func _legacy_maze_active() -> bool:
	var s: int = GameState.finale_layer
	return s >= FinaleStateConst.FinaleState.LAYER_0_BLEEDING and s <= FinaleStateConst.FinaleState.LAYER_3_META


static func _complete_finale() -> void:
	# Legacy path: choose() passed all 4 maze levels. The terminal "completed"
	# state is now represented by ENDING_DONE on the canonical enum; the setter
	# on finale_layer emits finale_layer_changed automatically.
	GameState.finale_layer = FinaleStateConst.FinaleState.ENDING_DONE
	GameState.event_log.append({
		"week": TimeManager.current_week,
		"type": "finale_completed",
		"branch": GameState.finale_branch,
		"greed_score": GameState.greed_score,
	})
	GameState.finale_completed.emit(GameState.finale_branch)


# LEGACY narrative — НЕ ТРОГАТЬ.
# P7-нарратив. Лабиринт = «выход» на одном уровне ведёт на следующий уровень
# с мета-наблюдением. На level 3 — развязка: negative-ветка (greed_score ≥ 50)
# или одна из трёх default-вариаций по количеству выполненных эндгейм-целей.
static func _level_data(level: int) -> Dictionary:
	match level:
		0:
			return {
				"level": 0,
				"title": "Конец",
				"prompt": "По экрану ползут титры. Имена сотрудников, которых вы когда-то наняли. Имена тех, кто ушёл. Год выпуска первой игры. Год выпуска последней. Курсор моргает над кнопкой «Выйти».",
				"options": [
					{"key": "exit", "label": "Выйти"},
					{"key": "stay", "label": "Остаться ещё на минуту"},
				],
			}
		1:
			return {
				"level": 1,
				"title": "Странное чувство",
				"prompt": "Кнопка «Выйти» сработала, но игра не закрылась. Студия снова перед вами. Кошка спит на стопке релизов. Кто-то заварил кофе. Команда смотрит так, как будто ждала вас.",
				"options": [
					{"key": "really_exit", "label": "Попробовать выйти ещё раз"},
					{"key": "look_around", "label": "Оглядеться"},
				],
			}
		2:
			return {
				"level": 2,
				"title": "Игра знает, что это лабиринт",
				"prompt": "Можно закрыть окно. Можно нажать «Выйти» — оно не сработает. Можно просто сидеть. Игра уже всё показала. Лабиринт — это не злая шутка. Это признание в любви: с играми трудно расставаться, и игра это знает.",
				"options": [
					{"key": "accept", "label": "Принять, что финал такой"},
					{"key": "search", "label": "Искать настоящий финал"},
				],
			}
		3:
			return _level_3_data()
	return {}


# LEGACY level 3 — развязка по ветке. НЕ ТРОГАТЬ.
static func _level_3_data() -> Dictionary:
	if GameState.finale_branch == "negative":
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Студия достигла всех высот. К 2030 году индустрия регрессировала — игры опять считают на счётах, фанаты ушли в книги. Где-то это ваша заслуга: каждый раз, когда был выбор, вы выбирали деньги. И вы их получили. Они в вас сейчас, как тёплый чай в холодный вечер. И вы сидите один.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	var completed: int = _count_completed_goals()
	if completed >= 5:
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Игра, которую вы сделали тридцать лет назад, до сих пор перевыпускается. Имя студии произносят шёпотом — не потому что её боятся, а потому что она стала именем. У кого-то на стене висит постер вашей первой игры, и этот кто-то — ребёнок, который теперь сам делает игры.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	if completed >= 3:
		return {
			"level": 3,
			"title": "Студия дошла",
			"prompt": "Не каждый релиз был великим, но каждый был сделан. Тридцать лет — это много для студии и достаточно для пары имён, которые будут помнить. Вы выходите из офиса, закрываете дверь, и эта дверь больше не открывается.",
			"options": [
				{"key": "close", "label": "Закрыть игру"},
			],
		}
	return {
		"level": 3,
		"title": "Студия дошла",
		"prompt": "Студия дошла. Не громко, но дошла. Где-то на ретро-форуме раз в год вспоминают одну из ваших игр — там было что-то особенное в музыке. Этого достаточно. Это даже много.",
		"options": [
			{"key": "close", "label": "Закрыть игру"},
		],
	}


# LEGACY. Подсчёт выполненных эндгейм-целей для развилки level 3.
static func _count_completed_goals() -> int:
	var n: int = 0
	for goal_id in EndgameManager.GOAL_IDS:
		if bool(GameState.endgame_goals.get(goal_id, false)):
			n += 1
	return n
