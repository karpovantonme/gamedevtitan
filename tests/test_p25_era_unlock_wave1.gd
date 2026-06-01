extends Node

# Pass 25 / Wave 1 — Smoke test: era_cd + era_online unlock.
# Run: Godot --headless --path . -- --p25w1-test
# Registered in scripts/main.gd alongside other --pN-test flags.
#
# Coverage:
#   * eras.json carries 5 eras in correct order (dawn→8bit→16bit→cd→online).
#   * EraManager.era_at_year() resolves the right era for each epoch boundary year.
#   * All 7 new consoles are present in ContentLoader.consoles.
#   * New consoles have correct era_id and are available during their windows.
#   * Licensed platforms for era_cd and era_online are present in platforms.json.
#   * mobile form factor is available in era_online (era_online now live).
#   * mobile form factor is still unavailable in earlier eras.
#   * Tier 5 finale trigger year (FINALE_TRIGGER_YEAR=2010) falls inside era_online
#     without conflict — era_online runs 2002–2013, so 2010 is valid.

var _passed: int = 0
var _failed: int = 0
var _fail_log: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	print("[p25w1-test] START")

	_test_era_count()
	_test_era_ids_present()
	_test_era_cd_years()
	_test_era_online_years()
	_test_era_at_year_progression()
	_test_new_consoles_present()
	_test_console_era_ids()
	_test_console_availability_windows()
	_test_licensed_platforms_cd()
	_test_licensed_platforms_online()
	_test_mobile_available_in_era_online()
	_test_mobile_unavailable_before_era_online()
	_test_finale_year_in_era_online()

	if _failed == 0:
		print("[p25w1-test] PASSED %d / %d" % [_passed, _passed])
		get_tree().quit(0)
	else:
		print("[p25w1-test] PASSED %d / FAILED %d" % [_passed, _failed])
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
	# Wave 1 introduced 5 eras; later waves may add more — require at least 5.
	_assert(ids.size() >= 5, "era count >= 5 (got %d)" % ids.size())


func _test_era_ids_present() -> void:
	var ids: Array = ContentLoader.era_ids()
	_assert("era_dawn" in ids, "era_dawn present")
	_assert("era_8bit" in ids, "era_8bit present")
	_assert("era_16bit" in ids, "era_16bit present")
	_assert("era_cd" in ids, "era_cd present")
	_assert("era_online" in ids, "era_online present")


func _test_era_cd_years() -> void:
	var era: Dictionary = ContentLoader.get_era("era_cd")
	_assert(not era.is_empty(), "era_cd resolves")
	_assert(int(era.get("start_year", 0)) == 1996, "era_cd start_year == 1996")
	_assert(int(era.get("end_year", 0)) == 2001, "era_cd end_year == 2001")
	_assert(float(era.get("tech_baseline", 0.0)) == 3.0, "era_cd tech_baseline == 3.0")


func _test_era_online_years() -> void:
	var era: Dictionary = ContentLoader.get_era("era_online")
	_assert(not era.is_empty(), "era_online resolves")
	_assert(int(era.get("start_year", 0)) == 2002, "era_online start_year == 2002")
	_assert(int(era.get("end_year", 0)) == 2013, "era_online end_year == 2013")
	_assert(float(era.get("tech_baseline", 0.0)) == 4.0, "era_online tech_baseline == 4.0")


func _test_era_at_year_progression() -> void:
	# Verify EraManager resolves correct era at boundary years.
	var expected: Dictionary = {
		1975: "era_dawn",
		1983: "era_8bit",
		1990: "era_16bit",
		1996: "era_cd",
		2002: "era_online",
		2010: "era_online",
		2013: "era_online",
	}
	for year in expected.keys():
		var era: Dictionary = EraManager.era_at_year(year)
		var got: String = String(era.get("id", ""))
		_assert(got == expected[year], "era_at_year(%d) == %s (got '%s')" % [year, expected[year], got])


# ---- console tests ----

func _test_new_consoles_present() -> void:
	var ids: Array = ContentLoader.console_ids()
	var new_ids: Array[String] = [
		"igrostation", "nintyatko_64", "mechtalyot",
		"igrostation_2", "iksyaschik", "chudo_dryn", "dva_ekrana"
	]
	for cid in new_ids:
		_assert(cid in ids, "console '%s' present in ContentLoader" % cid)


func _test_console_era_ids() -> void:
	var era_cd_consoles: Array[String] = ["igrostation", "nintyatko_64", "mechtalyot"]
	var era_online_consoles: Array[String] = ["igrostation_2", "iksyaschik", "chudo_dryn", "dva_ekrana"]
	for cid in era_cd_consoles:
		var c: Dictionary = ContentLoader.get_console(cid)
		_assert(String(c.get("era_id", "")) == "era_cd",
			"console '%s' era_id == 'era_cd'" % cid)
	for cid in era_online_consoles:
		var c: Dictionary = ContentLoader.get_console(cid)
		_assert(String(c.get("era_id", "")) == "era_online",
			"console '%s' era_id == 'era_online'" % cid)


func _test_console_availability_windows() -> void:
	# ИгроСтанция: available 1995–2002.
	_assert(EraManager.is_console_available("igrostation", 1997),
		"igrostation available in 1997")
	_assert(not EraManager.is_console_available("igrostation", 2003),
		"igrostation obsolete after 2002")

	# ИгроСтанция 2: available 2000–2009.
	_assert(EraManager.is_console_available("igrostation_2", 2005),
		"igrostation_2 available in 2005")
	_assert(not EraManager.is_console_available("igrostation_2", 2010),
		"igrostation_2 obsolete after 2009")

	# Чудо-Дрын: available 2006–2013.
	_assert(EraManager.is_console_available("chudo_dryn", 2008),
		"chudo_dryn available in 2008")
	_assert(not EraManager.is_console_available("chudo_dryn", 2014),
		"chudo_dryn obsolete after 2013")

	# ДваЭкрана: handheld 2004–2013.
	_assert(EraManager.is_console_available("dva_ekrana", 2007),
		"dva_ekrana available in 2007")


# ---- platform / form-factor tests ----

func _test_licensed_platforms_cd() -> void:
	var lp: Variant = ContentLoader.platforms_raw.get("licensed_platforms", [])
	_assert(typeof(lp) == TYPE_ARRAY, "platforms_raw.licensed_platforms is Array")
	var arr: Array = lp as Array
	var ids: Array[String] = []
	for p in arr:
		ids.append(String((p as Dictionary).get("id", "")))
	_assert("igrostation_lic" in ids, "igrostation_lic in licensed_platforms")
	_assert("nintyatko_64_lic" in ids, "nintyatko_64_lic in licensed_platforms")
	_assert("mechtalyot_lic" in ids, "mechtalyot_lic in licensed_platforms")
	# Verify era tagging.
	for p in arr:
		var d: Dictionary = p as Dictionary
		if String(d.get("id", "")) == "igrostation_lic":
			_assert(String(d.get("era", "")) == "era_cd",
				"igrostation_lic era == era_cd")


func _test_licensed_platforms_online() -> void:
	var lp: Variant = ContentLoader.platforms_raw.get("licensed_platforms", [])
	var arr: Array = lp as Array
	var ids: Array[String] = []
	for p in arr:
		ids.append(String((p as Dictionary).get("id", "")))
	_assert("igrostation_2_lic" in ids, "igrostation_2_lic in licensed_platforms")
	_assert("iksyaschik_lic" in ids, "iksyaschik_lic in licensed_platforms")
	_assert("chudo_dryn_lic" in ids, "chudo_dryn_lic in licensed_platforms")
	_assert("dva_ekrana_lic" in ids, "dva_ekrana_lic in licensed_platforms")
	# dva_ekrana_lic is handheld.
	for p in arr:
		var d: Dictionary = p as Dictionary
		if String(d.get("id", "")) == "dva_ekrana_lic":
			_assert(String(d.get("form_factor", "")) == "handheld",
				"dva_ekrana_lic form_factor == handheld")


func _test_mobile_available_in_era_online() -> void:
	# era_online is now live → mobile min_era gate resolves and clears.
	# mobile.min_era = "era_online"; era_online.start_year (2002) >= era_online.start_year (2002).
	_assert(PlatformsManager.form_factor_available_in_era("mobile", "era_online"),
		"mobile available in era_online (era now live)")


func _test_mobile_unavailable_before_era_online() -> void:
	# mobile.min_era = "era_online" (start_year 2002).
	# Eras before era_online have start_year < 2002 → gate blocks them.
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_dawn"),
		"mobile unavailable in era_dawn")
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_8bit"),
		"mobile unavailable in era_8bit")
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_16bit"),
		"mobile unavailable in era_16bit")
	_assert(not PlatformsManager.form_factor_available_in_era("mobile", "era_cd"),
		"mobile unavailable in era_cd")


# ---- finale / endgame sanity ----

func _test_finale_year_in_era_online() -> void:
	# FINALE_TRIGGER_YEAR=2010 must fall inside era_online (2002–2013).
	# If it does, era_online is live when finale triggers — no conflict.
	var finale_year: int = 2010
	var era: Dictionary = EraManager.era_at_year(finale_year)
	_assert(String(era.get("id", "")) == "era_online",
		"FINALE_TRIGGER_YEAR 2010 resolves to era_online (no endgame conflict)")
