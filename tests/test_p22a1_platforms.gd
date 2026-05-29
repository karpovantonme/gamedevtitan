extends Node

# Preload — give the test access to PlatformsManager even when the class_name
# registry has not picked it up (e.g. when this script is loaded ahead of the
# manager during dynamic --pN-test injection in main.gd).
const PlatformsManagerConst = preload("res://scripts/managers/platforms_manager.gd")

# Pass 22 / A1 — Smoke test for PlatformsManager + data/platforms.json.
# Run: Godot --headless --path . -- --p22a1-test
# Registered in scripts/main.gd alongside other --pN-test flags.
#
# Coverage:
#   * form_factor_profile returns the home profile with sensible fields.
#   * form_factor_available_in_era handles min_era / max_era gating
#     (handheld in dawn vs 8bit, arcade in dawn vs 16bit, mobile gated in
#     Phase 1 because era_online is absent from eras.json).
#   * available_platforms_for_era returns the right shape per era and only
#     platforms whose form factor is currently active.
#   * royalty_pct for a licensed platform and for own_console.
#   * compute_port_weeks clamps to [min..max] and uses round(dev * 0.3).
#   * compute_port_money multiplies weeks by weekly burn.
#   * exclusive_effect carries the hype bonus and (per-platform) advance_pct.

var _passed: int = 0
var _failed: int = 0
var _fail_log: Array[String] = []


func _ready() -> void:
	# Let autoloads finish their _ready calls (ContentLoader populates here).
	await get_tree().process_frame
	await get_tree().process_frame

	print("[p22a1-test] START")

	_test_form_factor_profile_home()
	_test_form_factor_gating_handheld()
	_test_form_factor_gating_mobile_phase1()
	_test_form_factor_gating_arcade_max_era()
	_test_available_platforms_dawn()
	_test_available_platforms_16bit()
	_test_royalty_licensed()
	_test_royalty_own_console()
	_test_is_own_console_and_is_licensed()
	_test_port_weeks_typical()
	_test_port_weeks_min_floor()
	_test_port_weeks_max_ceiling()
	_test_port_money()
	_test_exclusive_effect_hype_bonus()
	_test_exclusive_effect_per_platform_advance()

	if _failed == 0:
		print("[p22a1-test] PASSED %d / %d" % [_passed, _passed])
		get_tree().quit(0)
	else:
		print("[p22a1-test] PASSED %d / FAILED %d" % [_passed, _failed])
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


# ---- tests ----

func _test_form_factor_profile_home() -> void:
	var p: Dictionary = PlatformsManagerConst.form_factor_profile("home")
	_assert(not p.is_empty(), "home profile resolves")
	_assert(String(p.get("id", "")) == "home", "home profile id == 'home'")
	_assert(float(p.get("audience_mult", 0.0)) == 1.0, "home audience_mult == 1.0")
	_assert(int(p.get("prestige", 0)) == 1, "home prestige == 1")


func _test_form_factor_gating_handheld() -> void:
	# Handheld appears starting era_8bit.
	_assert(not PlatformsManagerConst.form_factor_available_in_era("handheld", "era_dawn"),
		"handheld unavailable in era_dawn")
	_assert(PlatformsManagerConst.form_factor_available_in_era("handheld", "era_8bit"),
		"handheld available in era_8bit")
	_assert(PlatformsManagerConst.form_factor_available_in_era("handheld", "era_16bit"),
		"handheld available in era_16bit")


func _test_form_factor_gating_mobile_phase1() -> void:
	# Mobile is gated to era_online which does not exist in Phase 1 eras.json.
	# That gate is defensive: unknown min_era → unavailable.
	_assert(not PlatformsManagerConst.form_factor_available_in_era("mobile", "era_dawn"),
		"mobile unavailable in era_dawn (Phase 1 gate)")
	_assert(not PlatformsManagerConst.form_factor_available_in_era("mobile", "era_8bit"),
		"mobile unavailable in era_8bit (Phase 1 gate)")
	_assert(not PlatformsManagerConst.form_factor_available_in_era("mobile", "era_16bit"),
		"mobile unavailable in era_16bit (Phase 1 gate)")


func _test_form_factor_gating_arcade_max_era() -> void:
	# Arcade is available from era_dawn through era_8bit (max_era inclusive),
	# then disappears in era_16bit.
	_assert(PlatformsManagerConst.form_factor_available_in_era("arcade", "era_dawn"),
		"arcade available in era_dawn")
	_assert(PlatformsManagerConst.form_factor_available_in_era("arcade", "era_8bit"),
		"arcade available in era_8bit (inclusive max)")
	_assert(not PlatformsManagerConst.form_factor_available_in_era("arcade", "era_16bit"),
		"arcade unavailable in era_16bit (past max_era)")


func _test_available_platforms_dawn() -> void:
	var arr: Array = PlatformsManagerConst.available_platforms_for_era("era_dawn")
	# Era_dawn carries 3 platforms in the JSON (2 home + 1 arcade). Handheld
	# does not exist yet, so no handheld entries should appear.
	_assert(arr.size() >= 2, "era_dawn has at least 2 platforms (got %d)" % arr.size())
	var has_handheld: bool = false
	for p in arr:
		if String(p.get("form_factor", "")) == "handheld":
			has_handheld = true
	_assert(not has_handheld, "no handheld platforms in era_dawn")


func _test_available_platforms_16bit() -> void:
	var dawn: Array = PlatformsManagerConst.available_platforms_for_era("era_dawn")
	var sixteen: Array = PlatformsManagerConst.available_platforms_for_era("era_16bit")
	_assert(sixteen.size() >= 2, "era_16bit has at least 2 platforms")
	# Era_16bit should include at least one handheld (Gamman-Gear) since the
	# handheld form factor is unlocked from era_8bit onward.
	var has_handheld_16: bool = false
	for p in sixteen:
		if String(p.get("form_factor", "")) == "handheld":
			has_handheld_16 = true
	_assert(has_handheld_16, "era_16bit includes a handheld platform")
	# Sanity: dawn and 16bit are different per-era sets.
	_assert(dawn.size() != 0 and sixteen.size() != 0, "both era lists non-empty")


func _test_royalty_licensed() -> void:
	# Mendento-8 — flagship 8bit licensee, royalty 25%.
	_assert(PlatformsManagerConst.royalty_pct("mendento_8") == 25,
		"royalty_pct('mendento_8') == 25")
	# Ata-2700 — 20%.
	_assert(PlatformsManagerConst.royalty_pct("atapi_2700") == 20,
		"royalty_pct('atapi_2700') == 20")


func _test_royalty_own_console() -> void:
	_assert(PlatformsManagerConst.royalty_pct("own_console") == 0,
		"royalty_pct('own_console') == 0")


func _test_is_own_console_and_is_licensed() -> void:
	_assert(PlatformsManagerConst.is_own_console("own_console"),
		"is_own_console('own_console') == true")
	_assert(not PlatformsManagerConst.is_own_console("mendento_8"),
		"is_own_console('mendento_8') == false")
	_assert(PlatformsManagerConst.is_licensed("mendento_8"),
		"is_licensed('mendento_8') == true")
	_assert(not PlatformsManagerConst.is_licensed("own_console"),
		"is_licensed('own_console') == false")
	_assert(not PlatformsManagerConst.is_licensed("does_not_exist"),
		"is_licensed('does_not_exist') == false")


func _test_port_weeks_typical() -> void:
	# round(10 * 0.3) = 3.
	_assert(PlatformsManagerConst.compute_port_weeks(10) == 3,
		"compute_port_weeks(10) == 3")


func _test_port_weeks_min_floor() -> void:
	# round(1 * 0.3) = 0 → clamped to min 2.
	_assert(PlatformsManagerConst.compute_port_weeks(1) == 2,
		"compute_port_weeks(1) == 2 (min floor)")
	_assert(PlatformsManagerConst.compute_port_weeks(0) == 2,
		"compute_port_weeks(0) == 2 (min floor)")


func _test_port_weeks_max_ceiling() -> void:
	# round(100 * 0.3) = 30 → clamped to max 26.
	_assert(PlatformsManagerConst.compute_port_weeks(100) == 26,
		"compute_port_weeks(100) == 26 (max ceiling)")


func _test_port_money() -> void:
	# 6 weeks * 1500/week burn = 9000.
	var money: float = PlatformsManagerConst.compute_port_money(6, 1500.0)
	_assert(abs(money - 9000.0) < 0.001,
		"compute_port_money(6, 1500.0) == 9000.0")


func _test_exclusive_effect_hype_bonus() -> void:
	var eff: Dictionary = PlatformsManagerConst.exclusive_effect("mendento_8")
	_assert(int(eff.get("hype_bonus_pct", 0)) == 25,
		"exclusive hype_bonus_pct == 25")
	_assert(bool(eff.get("marketing_push", false)),
		"exclusive marketing_push == true")


func _test_exclusive_effect_per_platform_advance() -> void:
	# Mendento-8 in JSON has exclusive_advance_pct=12 (override).
	var eff_overridden: Dictionary = PlatformsManagerConst.exclusive_effect("mendento_8")
	_assert(int(eff_overridden.get("advance_pct", -1)) == 12,
		"per-platform advance override applies for mendento_8 (got %d)"
			% int(eff_overridden.get("advance_pct", -1)))
	# A platform with the default advance of 10 (Zega-Master).
	var eff_default: Dictionary = PlatformsManagerConst.exclusive_effect("zega_master")
	_assert(int(eff_default.get("advance_pct", -1)) == 10,
		"default advance applies for zega_master (got %d)"
			% int(eff_default.get("advance_pct", -1)))
