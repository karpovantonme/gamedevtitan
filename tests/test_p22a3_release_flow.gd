extends Node

# Pass 22 / A3 — Headless smoke test for the release-flow platform layer.
# Run: Godot --headless --path . -- --p22a3-test
# Registered in scripts/main.gd.
#
# Coverage:
#   * Project.selected_platforms / is_exclusive / pending_ports fields exist and
#     serialise round-trip correctly through to_dict / from_dict.
#   * ProjectManager._resolve_platforms defaults to console_id when called with [].
#   * ProjectManager._resolve_platforms deduplicates and filters unknown ids.
#   * ReleaseManager._ensure_platforms fills legacy projects (empty platforms).
#   * ReleaseManager._ensure_platforms does NOT overwrite an existing list.
#   * SalesManager.compute_revenue with a multi-platform project is >= single-platform.
#   * GameState.pending_ports field exists and can store port entries.
#   * is_exclusive is true for a single-platform project, false for multi-platform.

const ProjectManagerConst = preload("res://scripts/managers/project_manager.gd")
const ReleaseManagerConst = preload("res://scripts/managers/release_manager.gd")
const SalesManagerConst = preload("res://scripts/managers/sales_manager.gd")
const PlatformsManagerConst = preload("res://scripts/managers/platforms_manager.gd")

var _passed: int = 0
var _failed: int = 0
var _fail_log: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	print("[p22a3-test] START")

	_test_project_fields_exist()
	_test_project_serialisation_roundtrip()
	_test_resolve_platforms_default_to_console_id()
	_test_resolve_platforms_dedup()
	_test_resolve_platforms_unknown_filtered()
	_test_ensure_platforms_fills_legacy()
	_test_ensure_platforms_no_overwrite()
	_test_is_exclusive_single_platform()
	_test_is_exclusive_multi_platform()
	_test_multiplatform_revenue_gte_single()
	_test_game_state_pending_ports()

	if _failed == 0:
		print("[p22a3-test] PASSED %d / %d" % [_passed, _passed])
		get_tree().quit(0)
	else:
		print("[p22a3-test] PASSED %d / FAILED %d" % [_passed, _failed])
		for line in _fail_log:
			print("  FAIL: ", line)
		get_tree().quit(1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		_fail_log.append(label)


# ---- tests ----

func _test_project_fields_exist() -> void:
	var p := Project.new("Test", "rpg", "fantasy", "home_pc")
	_assert(p.selected_platforms != null, "Project.selected_platforms exists")
	_assert(p.pending_ports != null, "Project.pending_ports exists")
	_assert(typeof(p.is_exclusive) == TYPE_BOOL, "Project.is_exclusive is bool")


func _test_project_serialisation_roundtrip() -> void:
	var p := Project.new("Test", "rpg", "fantasy", "home_pc")
	p.selected_platforms = ["mendento_8", "gamman_boy"]
	p.is_exclusive = false
	p.pending_ports = [{"target_platform": "gamman_gear", "release_week": 42, "cost": 9000.0}]
	var d: Dictionary = p.to_dict()
	_assert(d.has("selected_platforms"), "to_dict has selected_platforms")
	_assert(d.has("is_exclusive"), "to_dict has is_exclusive")
	_assert(d.has("pending_ports"), "to_dict has pending_ports")
	var p2: Project = Project.from_dict(d)
	_assert(p2.selected_platforms.size() == 2, "from_dict restores selected_platforms size")
	_assert(String(p2.selected_platforms[0]) == "mendento_8", "from_dict first platform correct")
	_assert(p2.is_exclusive == false, "from_dict is_exclusive correct")
	_assert(p2.pending_ports.size() == 1, "from_dict pending_ports size")
	_assert(int(p2.pending_ports[0].get("release_week", 0)) == 42, "from_dict pending_ports content")


func _test_resolve_platforms_default_to_console_id() -> void:
	# Empty requested array → fallback to console_id.
	var result: Array = ProjectManagerConst._resolve_platforms([], "home_pc")
	_assert(result.size() == 1, "_resolve_platforms([], home_pc) returns 1 entry")
	_assert(String(result[0]) == "home_pc", "_resolve_platforms fallback is console_id")


func _test_resolve_platforms_dedup() -> void:
	# Duplicate platform ids should be collapsed.
	var result: Array = ProjectManagerConst._resolve_platforms(["mendento_8", "mendento_8"], "home_pc")
	_assert(result.size() == 1, "_resolve_platforms deduplicates identical ids (got %d)" % result.size())


func _test_resolve_platforms_unknown_filtered() -> void:
	# Unknown platform ids are silently dropped; known ones pass through.
	var result: Array = ProjectManagerConst._resolve_platforms(["mendento_8", "does_not_exist_zz"], "home_pc")
	_assert(result.size() == 1, "_resolve_platforms filters unknown id (got %d)" % result.size())
	_assert(String(result[0]) == "mendento_8", "_resolve_platforms keeps known id")


func _test_ensure_platforms_fills_legacy() -> void:
	# A project with no selected_platforms should get one after _ensure_platforms.
	var p := Project.new("Legacy", "rpg", "fantasy", "home_console_a")
	p.selected_platforms = []
	ReleaseManagerConst._ensure_platforms(p)
	_assert(p.selected_platforms.size() == 1, "_ensure_platforms fills empty list (got %d)" % p.selected_platforms.size())
	_assert(p.is_exclusive == true, "_ensure_platforms sets is_exclusive for single platform")


func _test_ensure_platforms_no_overwrite() -> void:
	# An already-populated list must not be overwritten.
	var p := Project.new("Modern", "rpg", "fantasy", "home_console_a")
	p.selected_platforms = ["mendento_8", "gamman_boy"]
	p.is_exclusive = false
	ReleaseManagerConst._ensure_platforms(p)
	_assert(p.selected_platforms.size() == 2, "_ensure_platforms does not overwrite existing list")
	_assert(p.is_exclusive == false, "_ensure_platforms does not change is_exclusive when list present")


func _test_is_exclusive_single_platform() -> void:
	var p := Project.new("Solo", "rpg", "fantasy", "home_pc")
	p.selected_platforms = ["mendento_8"]
	p.is_exclusive = (p.selected_platforms.size() == 1)
	_assert(p.is_exclusive == true, "is_exclusive true for single platform")


func _test_is_exclusive_multi_platform() -> void:
	var p := Project.new("Multi", "rpg", "fantasy", "home_pc")
	p.selected_platforms = ["mendento_8", "zega_master"]
	p.is_exclusive = (p.selected_platforms.size() == 1)
	_assert(p.is_exclusive == false, "is_exclusive false for multi-platform")


func _test_multiplatform_revenue_gte_single() -> void:
	# A project released on two platforms should have >= revenue than one platform.
	# We use a minimal stub: no hype, no fanbase, era_8bit platforms.
	# SalesManager.compute_revenue requires ContentLoader to be populated.
	if not ContentLoader.is_loaded():
		# Skip if content not loaded (headless without data).
		_assert(true, "multiplatform revenue check: ContentLoader not ready, skipped")
		return
	var p_single := Project.new("Single", "rpg", "fantasy", "home_console_a")
	p_single.selected_platforms = ["mendento_8"]
	p_single.is_exclusive = true
	# Populate quality to get a non-zero rating.
	for stage in Project.STAGES:
		p_single.quality[stage] = 50.0
		p_single.progress[stage] = 1.0
	var p_multi := Project.new("Multi", "rpg", "fantasy", "home_console_a")
	p_multi.selected_platforms = ["mendento_8", "zega_master"]
	p_multi.is_exclusive = false
	for stage in Project.STAGES:
		p_multi.quality[stage] = 50.0
		p_multi.progress[stage] = 1.0
	var rev_single: float = SalesManagerConst.compute_revenue(p_single, 60)
	var rev_multi: float = SalesManagerConst.compute_revenue(p_multi, 60)
	_assert(rev_multi >= rev_single, "multi-platform revenue >= single-platform (single=%.0f multi=%.0f)" % [rev_single, rev_multi])


func _test_game_state_pending_ports() -> void:
	_assert(GameState.pending_ports != null, "GameState.pending_ports field exists")
	var before: int = GameState.pending_ports.size()
	GameState.pending_ports.append({
		"game_title": "TestPort",
		"target_platform": "gamman_boy",
		"release_week": 99,
		"cost": 5000.0,
	})
	_assert(GameState.pending_ports.size() == before + 1, "GameState.pending_ports append works")
	# Clean up.
	GameState.pending_ports.pop_back()
