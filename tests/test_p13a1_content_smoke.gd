extends Node

# Проход 13 / A1 — smoke-тест AntigravityContent singleton.
# Запуск: Godot --headless --path . -- --p13a1-content-smoke
#
# Проверяет:
#   1. Singleton загрузился (is_loaded() == true).
#   2. Все 6 массивов данных непустые и соответствуют ожидаемому минимуму.
#   3. score_bucket в critic_reviews только числовые.
#   4. team_replies индекс по всем 10 триггерам.
#   5. API: get_critic_review, get_team_reply, get_event, get_competitor_releases_for_era,
#           get_media_event_for_year, get_active_trend.

const EXPECTED_EVENTS_MIN: int = 500
const EXPECTED_COMPETITOR_MIN: int = 250
const EXPECTED_CRITIC_MIN: int = 350
const EXPECTED_MEDIA_MIN: int = 200
const EXPECTED_TRENDS_MIN: int = 100
const EXPECTED_TEAM_TRIGGERS_MIN: int = 8

const NUMERIC_BUCKETS: Array = ["1-30", "31-50", "51-70", "71-85", "86-100"]

var _failures: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("[p13a1-smoke] START")

	_check_loaded()
	_check_counts()
	_check_critic_buckets()
	_check_team_reply_index()
	_check_api_get_event()
	_check_api_get_critic_review()
	_check_api_get_team_reply()
	_check_api_get_competitor_releases()
	_check_api_get_media_event()
	_check_api_get_active_trend()

	_print_stats()
	_finish()


func _check_loaded() -> void:
	if not AntigravityContent.is_loaded():
		_fail("AntigravityContent.is_loaded() == false")


func _check_counts() -> void:
	_assert_min("events.size()", AntigravityContent.events.size(), EXPECTED_EVENTS_MIN)
	_assert_min("competitor_releases.size()", AntigravityContent.competitor_releases.size(), EXPECTED_COMPETITOR_MIN)
	_assert_min("critic_reviews.size()", AntigravityContent.critic_reviews.size(), EXPECTED_CRITIC_MIN)
	_assert_min("media_events.size()", AntigravityContent.media_events.size(), EXPECTED_MEDIA_MIN)
	_assert_min("trends.size()", AntigravityContent.trends.size(), EXPECTED_TRENDS_MIN)
	_assert_min("team_replies triggers", AntigravityContent.team_replies.size(), EXPECTED_TEAM_TRIGGERS_MIN)


func _check_critic_buckets() -> void:
	var bad: int = 0
	for rev in AntigravityContent.critic_reviews:
		if not rev is Dictionary:
			continue
		var b: String = rev.get("score_bucket", "")
		if b not in NUMERIC_BUCKETS:
			bad += 1
	if bad > 0:
		_fail("critic_reviews: %d записей с не-числовым score_bucket (должно быть 0 после нормализации)" % bad)
	else:
		print("[p13a1-smoke] critic_reviews score_bucket: все числовые OK")


func _check_team_reply_index() -> void:
	var expected_triggers: Array = [
		"crunch_start", "crunch_end", "salary_paid", "new_hire",
		"staff_left", "release_success", "release_flop",
		"equipment_upgraded", "equipment_broke", "technology_outdated",
	]
	for t in expected_triggers:
		if not AntigravityContent.team_replies.has(t):
			_fail("team_replies: триггер '%s' отсутствует в индексе" % t)
		else:
			var pool_size: int = AntigravityContent.team_replies[t].size()
			if pool_size == 0:
				_fail("team_replies: триггер '%s' — пустой пул" % t)


func _check_api_get_event() -> void:
	# Без фильтра — должен вернуть что-то
	var ev: Dictionary = AntigravityContent.get_event()
	if ev.is_empty():
		_fail("get_event() без фильтра вернул пустой словарь")
	else:
		print("[p13a1-smoke] get_event() OK — id=%s era=%s" % [ev.get("id", "?"), ev.get("era", "?")])

	# С era-фильтром
	var ev_dawn: Dictionary = AntigravityContent.get_event({"era": "era_dawn"})
	if ev_dawn.is_empty():
		_fail("get_event({era='era_dawn'}) вернул пустой словарь")
	else:
		print("[p13a1-smoke] get_event(era_dawn) OK — id=%s" % ev_dawn.get("id", "?"))


func _check_api_get_critic_review() -> void:
	# rpg / era_dawn / high (92 записи в 86-100 после нормализации — включают any+жанровые)
	var text: String = AntigravityContent.get_critic_review("rpg", "era_dawn", "86-100")
	if text == "":
		_fail("get_critic_review('rpg','era_dawn','86-100') вернул пустую строку")
	else:
		print("[p13a1-smoke] get_critic_review(rpg/era_dawn/86-100) OK — '%s...'" % text.substr(0, 60))

	# action / era_modern / 1-30
	var text2: String = AntigravityContent.get_critic_review("action", "era_modern", "1-30")
	if text2 == "":
		_fail("get_critic_review('action','era_modern','1-30') вернул пустую строку")
	else:
		print("[p13a1-smoke] get_critic_review(action/era_modern/1-30) OK — '%s...'" % text2.substr(0, 60))


func _check_api_get_team_reply() -> void:
	var reply: String = AntigravityContent.get_team_reply("crunch_start")
	if reply == "":
		_fail("get_team_reply('crunch_start') вернул пустую строку")
	else:
		print("[p13a1-smoke] get_team_reply(crunch_start) OK — '%s...'" % reply.substr(0, 60))

	# era-фильтр (безопасен если era в записях отсутствует — должен упасть на общий пул)
	var reply2: String = AntigravityContent.get_team_reply("salary_paid", "era_dawn")
	if reply2 == "":
		_fail("get_team_reply('salary_paid','era_dawn') вернул пустую строку")
	else:
		print("[p13a1-smoke] get_team_reply(salary_paid/era_dawn) OK")


func _check_api_get_competitor_releases() -> void:
	var releases: Array = AntigravityContent.get_competitor_releases_for_era("era_dawn")
	if releases.is_empty():
		_fail("get_competitor_releases_for_era('era_dawn') вернул пустой массив")
	else:
		print("[p13a1-smoke] get_competitor_releases_for_era(era_dawn) OK — %d записей" % releases.size())

	# С годом
	var releases_y: Array = AntigravityContent.get_competitor_releases_for_era("era_dawn", 1972)
	print("[p13a1-smoke] get_competitor_releases_for_era(era_dawn, 1972) — %d записей" % releases_y.size())

	# etalon пустой — не должен падать
	for rel in releases:
		if not rel is Dictionary:
			continue
		var etalon: String = rel.get("etalon", "")
		# etalon="" валидно — просто игнорируем. Убеждаемся что поле существует.
		if not rel.has("etalon"):
			_fail("competitor_release '%s' не имеет поля etalon" % rel.get("id", "?"))
			break


func _check_api_get_media_event() -> void:
	var me: Dictionary = AntigravityContent.get_media_event_for_year(1972)
	if me.is_empty():
		_fail("get_media_event_for_year(1972) вернул пустой словарь")
	else:
		print("[p13a1-smoke] get_media_event_for_year(1972) OK — id=%s" % me.get("id", "?"))
		# Проверим что multipliers — Dictionary (не пустой)
		var mults: Variant = me.get("multipliers", null)
		if typeof(mults) != TYPE_DICTIONARY or (mults as Dictionary).is_empty():
			_fail("media_event '%s': multipliers пустой или не Dictionary" % me.get("id", "?"))


func _check_api_get_active_trend() -> void:
	var tr: Dictionary = AntigravityContent.get_active_trend(1972)
	if tr.is_empty():
		_fail("get_active_trend(1972) вернул пустой словарь")
	else:
		print("[p13a1-smoke] get_active_trend(1972) OK — id=%s trend_type=%s" % [tr.get("id", "?"), tr.get("trend_type", "?")])


func _print_stats() -> void:
	print("")
	print("[p13a1-smoke] === СТАТИСТИКА ЗАГРУЖЕННЫХ ДАННЫХ ===")
	print("  events              : %d" % AntigravityContent.events.size())
	print("  competitor_releases : %d" % AntigravityContent.competitor_releases.size())
	print("  critic_reviews      : %d" % AntigravityContent.critic_reviews.size())
	print("  team_reply triggers : %d" % AntigravityContent.team_replies.size())
	print("  media_events        : %d" % AntigravityContent.media_events.size())
	print("  trends              : %d" % AntigravityContent.trends.size())
	# Bucket distribution в critic_reviews
	var buckets: Dictionary = {}
	for rev in AntigravityContent.critic_reviews:
		if not rev is Dictionary:
			continue
		var b: String = rev.get("score_bucket", "?")
		buckets[b] = buckets.get(b, 0) + 1
	print("  critic_reviews score_bucket dist: %s" % str(buckets))
	print("")


func _finish() -> void:
	if _failures.is_empty():
		print("[p13a1-smoke] OK — все проверки прошли")
		get_tree().quit(0)
	else:
		print("[p13a1-smoke] FAIL — %d ошибок:" % _failures.size())
		for f in _failures:
			print("  FAIL: %s" % f)
		get_tree().quit(1)


func _fail(msg: String) -> void:
	push_error("[p13a1-smoke] FAIL: %s" % msg)
	_failures.append(msg)


func _assert_min(label: String, value: int, min_val: int) -> void:
	if value < min_val:
		_fail("%s = %d < expected min %d" % [label, value, min_val])
	else:
		print("[p13a1-smoke] %s = %d OK" % [label, value])
