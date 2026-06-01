extends Node

# Pass 28 / Wave 2 — Smoke test: era_modern + era_future unlock.
# Run: Godot --headless --path . -- --p28w2-test
# Registered in scripts/main.gd alongside other --pN-test flags.
#
# Coverage:
#   * eras.json carries 7 eras: dawn→8bit→16bit→cd→online→modern→future.
#   * era_modern and era_future are present with correct year ranges and tech_baselines.
#   * EraManager.era_at_year() resolves correctly at all 7 epoch boundary years.
#   * All 7 new consoles (5 modern + 2 future) are present in ContentLoader.
#   * New consoles have correct era_id assignments.
#   * karman_platform has form_factor "mobile".
#   * oblakopotok has a short lifespan (2019–2024) — the doomed cloud platform.
#   * Licensed platforms for era_modern and era_future are present.
#   * karman_platform_lic has form_factor "mobile".
#   * Mobile form factor available in era_modern and era_future.
#   * Mobile form factor still unavailable in era_dawn, era_8bit, era_16bit, era_cd.
#   * Finale trigger year (FINALE_TRIGGER_YEAR=2010) still resolves to era_online — no conflict.
#   * TIER5_ERA_ORDER covers era_modern and era_future (no -1 index).

var _passed: int = 0
var _failed: int = 0
var _fail_log: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	print("[p28w2-test] START")

	_test_era_count()
	_test_new_era_ids_present()
	_test_era_modern_fields()
	_test_era_future_fields()
	_test_era_at_year_all_epochs()
	_test_modern_consoles_present()
	_test_future_consoles_present()
	_test_console_era_ids_modern()
	_test_console_era_ids_future()
	_test_karman_form_factor()
	_test_oblakopotok_lifespan()
	_test_console_availability_windows()
	_test_licensed_platforms_modern()
	_test_licensed_platforms_future()
	_test_karman_lic_mobile()
	_test_mobile_available_era_modern()
	_test_mobile_available_era_future()
	_test_mobile_unavailable_before_era_online()
	_test_finale_year_still_in_era_online()
	_test_tier5_era_order_covers_modern_future()

	if _failed == 0:
		print("[p28w2-test] PASSED %d / %d" % [_passed, _passed])
		get_tree().quit(0)
	else:
		print("[p28w2-test] PASSED %d / FAILED %d" % [_passed, _failed])
		for line in _fail_log:
			print("  FAIL: ", line)
		get_tree().quit(1)


# ---- helpers ----

func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_fail_log.append(label)


# ---- era tests ----

func _test_era_count() -> void:
	var ids: Array = ContentLoader.era_ids()
	_assert(ids.size() == 7, "era count == 7 (got %d)" % ids.size())


func _test_new_era_ids_present() -> void:
	var ids: Array = ContentLoader.era_ids()
	_assert("era_modern" in ids, "era_modern present")
	_assert("era_future" in ids, "era_future present")


func _test_era_modern_fields() -> void:
	var era: Dictionary = ContentLoader.get_era("era_modern")
	_assert(not era.is_empty(), "era_modern resolves")
	_assert(int(era.get("start_year", 0)) == 2014, "era_modern start_year == 2014")
	_assert(int(era.get("end_year", 0)) == 2026, "era_modern end_year == 2026")
	_assert(float(era.get("tech_baseline", 0.0)) == 5.0, "era_modern tech_baseline == 5.0")


func _test_era_future_fields() -> void:
	var era: Dictionary = ContentLoader.get_era("era_future")
	_assert(not era.is_empty(), "era_future resolves")
	_assert(int(era.get("start_year", 0)) == 2027, "era_future start_year == 2027")
	# end_year sentinel — 2099 or some large value.
	_assert(int(era.get("end_year", 0)) >= 2027, "era_future end_year >= 2027")
	_assert(float(era.get("tech_baseline", 0.0)) == 6.0, "era_future tech_baseline == 6.0")


func _test_era_at_year_all_epochs() -> void:
	# Verify EraManager resolves the right era at all 7 epoch boundary years.
	var expected: Dictionary = {
		1972: "era_dawn",
		1985: "era_8bit",
		1990: "era_16bit",
		1996: "era_cd",
		2005: "era_online",
		2017: "era_modern",
		2028: "era_future",
	}
	for year in expected.keys():
		var era: Dictionary = EraManager.era_at_year(year)
		var got: String = String(era.get("id", ""))
		_assert(got == expected[year],
			"era_at_year(%d) == %s (got '%s')" % [year, expected[year], got])


# ---- console tests ----

func _test_modern_consoles_present() -> void:
	var ids: Array = ContentLoader.console_ids()
	var modern_ids: Array[String] = [
		"karman_platform", "slitok", "igrostation_5",
		"iksyaschik_serii_iks", "oblakopotok"
	]
	for cid in modern_ids:
		_assert(cid in ids, "console '%s' present" % cid)


func _test_future_consoles_present() -> void:
	var ids: Array = ContentLoader.console_ids()
	var future_ids: Array[String] = ["holosphere", "neyrodek"]
	for cid in future_ids:
		_assert(cid in ids, "console '%s' present" % cid)


func _test_console_era_ids_modern() -> void:
	var modern_consoles: Array[String] = [
		"karman_platform", "slitok", "igrostation_5",
		"iksyaschik_serii_iks", "oblakopotok"
	]
	for cid in modern_consoles:
		var c: Dictionary = ContentLoader.get_console(cid)
		_assert(String(c.get("era_id", "")) == "era_modern",
			"console '%s' era_id == 'era_modern'" % cid)


func _test_console_era_ids_future() -> void:
	var future_consoles: Array[String] = ["holosphere", "neyrodek"]
	for cid in future_consoles:
		var c: Dictionary = ContentLoader.get_console(cid)
		_assert(String(c.get("era_id", "")) == "era_future",
			"console '%s' era_id == 'era_future'" % cid)


func _test_karman_form_factor() -> void:
	# Karman Platform is a mobile-first console — must carry form_factor "mobile".
	var c: Dictionary = ContentLoader.get_console("karman_platform")
	_assert(String(c.get("form_factor", "")) == "mobile",
		"karman_platform form_factor == 'mobile'")


func _test_oblakopotok_lifespan() -> void:
	# Cloud platform with a short, doomed lifespan (2019–2024).
	var c: Dictionary = ContentLoader.get_console("oblakopotok")
	_assert(int(c.get("release_year", 0)) == 2019, "oblakopotok release_year == 2019")
	_assert(int(c.get("obsolete_year", 0)) == 2024, "oblakopotok obsolete_year == 2024")
	# Must be unavailable in 2025 (after cloud shutdown).
	_assert(not EraManager.is_console_available("oblakopotok", 2025),
		"oblakopotok unavailable in 2025 (post-shutdown)")
	# Must be available during peak years.
	_assert(EraManager.is_console_available("oblakopotok", 2021),
		"oblakopotok available in 2021")


func _test_console_availability_windows() -> void:
	# Slitok: 2017–2027.
	_assert(EraManager.is_console_available("slitok", 2020),
		"slitok available in 2020")
	_assert(not EraManager.is_console_available("slitok", 2028),
		"slitok obsolete after 2027")

	# IgroStation 5: 2020–2030.
	_assert(EraManager.is_console_available("igrostation_5", 2023),
		"igrostation_5 available in 2023")
	_assert(not EraManager.is_console_available("igrostation_5", 2031),
		"igrostation_5 obsolete after 2030")

	# HoloSphere: 2027–2037.
	_assert(EraManager.is_console_available("holosphere", 2030),
		"holosphere available in 2030")
	_assert(not EraManager.is_console_available("holosphere", 2038),
		"holosphere obsolete after 2037")

	# NeiroDek: 2030–2040.
	_assert(EraManager.is_console_available("neyrodek", 2035),
		"neyrodek available in 2035")
	_assert(not EraManager.is_console_available("neyrodek", 2041),
		"neyrodek obsolete after 2040")


# ---- platform / licensed tests ----

func _test_licensed_platforms_modern() -> void:
	var lp: Variant = ContentLoader.platforms_raw.get("licensed_platforms", [])
	var arr: Array = lp as Array
	var ids: Array[String] = []
	for p in arr:
		ids.append(String((p as Dictionary).get("id", "")))
	_assert("karman_platform_lic" in ids, "karman_platform_lic in licensed_platforms")
	_assert("slitok_lic" in ids, "slitok_lic in licensed_platforms")
	_assert("igrostation_5_lic" in ids, "igrostation_5_lic in licensed_platforms")
	_assert("iksyaschik_serii_iks_lic" in ids, "iksyaschik_serii_iks_lic in licensed_platforms")
	_assert("oblakopotok_lic" in ids, "oblakopotok_lic in licensed_platforms")
	# Verify era tagging.
	for p in arr:
		var d: Dictionary = p as Dictionary
		if String(d.get("id", "")) == "igrostation_5_lic":
			_assert(String(d.get("era", "")) == "era_modern",
				"igrostation_5_lic era == era_modern")
		if String(d.get("id", "")) == "oblakopotok_lic":
			_assert(int(d.get("royalty_pct", 0)) == 15,
				"oblakopotok_lic royalty_pct == 15 (low to attract devs)")


func _test_licensed_platforms_future() -> void:
	var lp: Variant = ContentLoader.platforms_raw.get("licensed_platforms", [])
	var arr: Array = lp as Array
	var ids: Array[String] = []
	for p in arr:
		ids.append(String((p as Dictionary).get("id", "")))
	_assert("holosphere_lic" in ids, "holosphere_lic in licensed_platforms")
	_assert("neyrodek_lic" in ids, "neyrodek_lic in licensed_platforms")
	for p in arr:
		var d: Dictionary = p as Dictionary
		if String(d.get("id", "")) == "holosphere_lic":
			_assert(String(d.get("era", "")) == "era_future",
				"holosphere_lic era == era_future")
		if String(d.get("id", "")) == "neyrodek_lic":
			_assert(String(d.get("era", "")) == "era_future",
				"neyrodek_lic era == era_future")


func _test_karman_lic_mobile() -> void:
	# karman_platform_lic must be mobile — the app-store flow is primary.
	var lp: Variant = ContentLoader.platforms_raw.get("licensed_platforms", [])
	var arr: Array = lp as Array
	for p in arr:
		var d: Dictionary = p as Dictionary
		if String(d.get("id", "")) == "karman_platform_lic":
			_assert(String(d.get("form_factor", "")) == "mobile",
				"karman_platform_lic form_factor == 'mobile'")
			return
	_assert(false, "karman_platform_lic entry not found")


# ---- mobile form factor gate tests ----

func _test_mobile_available_era_modern() -> void:
	_assert(PlatformsManager.form_factor_available_in_era("mobile", "era_modern"),
		"mobile available in era_modern")


func _test_mobile_available_era_future() -> void:
	_assert(PlatformsManager.form_factor_available_in_era("mobile", "era_future"),
		"mobile available in era_future")


func _test_mobile_unavailable_before_era_online() -> void:
	# mobile.min_era = "era_online" (start_year 2002); earlier eras blocked.
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_dawn"),
		"mobile unavailable in era_dawn")
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_8bit"),
		"mobile unavailable in era_8bit")
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_16bit"),
		"mobile unavailable in era_16bit")
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_cd"),
		"mobile unavailable in era_cd")


# ---- finale / endgame sanity ----

func _test_finale_year_still_in_era_online() -> void:
	# FINALE_TRIGGER_YEAR=2010 must still resolve to era_online (2002–2013).
	# Adding era_modern (2014+) must not break this.
	var finale_year: int = 2010
	var era: Dictionary = EraManager.era_at_year(finale_year)
	_assert(String(era.get("id", "")) == "era_online",
		"FINALE_TRIGGER_YEAR 2010 still resolves to era_online (not era_modern)")


func _test_tier5_era_order_covers_modern_future() -> void:
	# era_modern and era_future must be in TIER5_ERA_ORDER so hardware lab
	# gating and tier5 unlock checks don't silently break in late eras.
	var order: Array = GameState.TIER5_ERA_ORDER
	_assert("era_modern" in order,
		"TIER5_ERA_ORDER contains era_modern")
	_assert("era_future" in order,
		"TIER5_ERA_ORDER contains era_future")
	# era_modern must come after era_online chronologically in the order array.
	var idx_online: int = order.find("era_online")
	var idx_modern: int = order.find("era_modern")
	var idx_future: int = order.find("era_future")
	_assert(idx_modern > idx_online,
		"era_modern index (%d) > era_online index (%d) in TIER5_ERA_ORDER" % [idx_modern, idx_online])
	_assert(idx_future > idx_modern,
		"era_future index (%d) > era_modern index (%d) in TIER5_ERA_ORDER" % [idx_future, idx_modern])
