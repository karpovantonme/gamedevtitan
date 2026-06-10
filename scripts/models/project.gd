class_name Project
extends RefCounted

# Project model — the atom of the mechanics map.
# Extends RefCounted, not Node: models never create scene-tree nodes.
#
# Focus model: all 4 stages develop in parallel. The player sets focus_weights
# to direct team effort. Weights are normalized so they sum to 1.0.
# A stage with zero focus still advances at MIN_FOCUS_FRACTION (see DevelopmentSim)
# — there are no "dead" stages.
#
# focus_weights can be edited mid-development via set_focus().
# DevelopmentSim reads them every tick, so changes apply to the next tick immediately.
# Signal focus_changed notifies the UI of the new layout (live slider + "what matters" block).

signal focus_changed  # emitted when focus_weights changes; UI reads project.focus_weights directly

const STAGES: Array[String] = ["design", "code", "art", "sound"]

var title: String
var genre_id: String
var theme_id: String
var console_id: String
var parent_franchise_id: String = ""  # empty = new IP, non-empty = sequel

var focus_weights: Dictionary = {}  # stage -> 0.0..1.0, sum = 1.0
var progress: Dictionary = {}       # stage -> 0.0..1.0
var quality: Dictionary = {}        # stage -> accumulated stage quality

var is_released: bool = false
var week_started: int = 0
var week_released: int = 0

# Edition selected at release time. Default ["standard"].
# Populated by EditionsModal before calling ReleaseManager.release().
# Kept as backward-compat fallback when selected_editions is empty (legacy saves
# or flows that bypass the editions UI).
var editions: Array = ["standard"]

# Extended Editions System.
# selected_editions: Array of edition_id (String) — which editions are being released.
# edition_components: Dictionary edition_id (String) → Array of component_id (String) —
#   packaging contents for each active edition.
# Populated by edition_packaging.tscn before ReleaseManager.release().
# If empty, release falls back to the editions (legacy) path.
var selected_editions: Array = []
var edition_components: Dictionary = {}

# Platform selection and port flow.
# selected_platforms: list of platform ids chosen at project start (min 1).
# is_exclusive: true when exactly one platform selected. SalesManager and
#   HypeManager apply exclusive bonuses based on this flag.
# pending_ports: ports queued via ship-now-port-later. Each entry:
#   {target_platform, release_week, cost, game_title}
#   Written at release time; consumed by a future weekly tick handler.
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


# Stage with the highest progress — used by UI to show which stage is leading.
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


# Weighted average quality across stages. Weight = player's focus_weight for that stage:
# what the developer emphasized is what the press perceives — transparent "authorial focus".
func overall_quality() -> float:
	var total: float = 0.0
	for stage in STAGES:
		total += float(quality.get(stage, 0.0)) * float(focus_weights.get(stage, 0.25))
	return total


# Development time in weeks. If not released — measured from week_started to current_week.
func weeks_in_dev(current_week: int) -> int:
	var end_week: int = week_released if is_released else current_week
	return max(0, end_week - week_started)


# Serialize project for save.json.
# focus_weights/progress/quality are Dictionary[String, float] (JSON-friendly).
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
		"selected_editions": selected_editions.duplicate(),
		"edition_components": edition_components.duplicate(true),
		"selected_platforms": selected_platforms.duplicate(),
		"is_exclusive": is_exclusive,
		"pending_ports": pending_ports.duplicate(true),
		"marketing_level": marketing_level,
		"dev_cost_estimate": dev_cost_estimate,
	}


# Restore project from dict.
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
	# Overwrite the zeroed progress/quality from _init with saved values.
	p.progress = Dictionary(d.get("progress", {})).duplicate()
	p.quality = Dictionary(d.get("quality", {})).duplicate()
	# Ensure all 4 stages exist in both dictionaries.
	for stage in STAGES:
		if not p.progress.has(stage):
			p.progress[stage] = 0.0
		if not p.quality.has(stage):
			p.quality[stage] = 0.0
	p.is_released = bool(d.get("is_released", false))
	p.week_released = int(d.get("week_released", 0))
	# editions defaults to ["standard"] when absent (legacy saves).
	var saved_editions: Variant = d.get("editions", null)
	if typeof(saved_editions) == TYPE_ARRAY and not (saved_editions as Array).is_empty():
		p.editions = (saved_editions as Array).duplicate()
	else:
		p.editions = ["standard"]
	# selected_editions + edition_components default to [] / {} for legacy saves.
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
	# Platform fields default to empty for legacy projects.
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


# Live focus adjustment — called when the player drags a stage slider in project_modal.
# Sets new_value for `stage` and pro-rata re-distributes the remainder across the other
# three stages in proportion to their current weights.
#
# Pro-rata rule: if the player raises design 0.25 → 0.50, the remaining 0.50 is split
# among code/art/sound in their existing ratio (equal thirds if all equal).
# If all others are zero — distribute remainder equally (fallback).
#
# Edge cases:
# - new_value <= 0.0 → stage = 0.0, others share 1.0 pro-rata.
# - new_value >= 1.0 → stage = 1.0, others = 0.0 (DevelopmentSim still applies
#   MIN_FOCUS_FRACTION = 0.2 per stage, so no stage is ever truly dead).
# - unknown stage → no-op (typo guard).
# - after release → no-op (focus_weights no longer affects anything).
func set_focus(stage: String, new_value: float) -> void:
	if is_released:
		return
	if not (stage in STAGES):
		return
	new_value = clampf(new_value, 0.0, 1.0)
	var remainder: float = 1.0 - new_value
	# Sum of current weights for the other stages — basis for pro-rata.
	var others_sum: float = 0.0
	for s in STAGES:
		if s == stage:
			continue
		others_sum += max(0.0, float(focus_weights.get(s, 0.0)))
	var out: Dictionary = {}
	out[stage] = new_value
	if others_sum > 0.0001:
		for s in STAGES:
			if s == stage:
				continue
			var prev: float = max(0.0, float(focus_weights.get(s, 0.0)))
			out[s] = remainder * (prev / others_sum)
	else:
		# Fallback — all others are 0 (or stage = 1.0). Distribute remainder equally.
		var equal_share: float = remainder / float(STAGES.size() - 1)
		for s in STAGES:
			if s == stage:
				continue
			out[s] = equal_share
	# Final normalization guards against floating-point sum drift.
	focus_weights = _normalize_focus(out)
	focus_changed.emit()


# --- internals ---

static func _normalize_focus(raw: Dictionary) -> Dictionary:
	# If empty or all-zero — return equal shares.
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
