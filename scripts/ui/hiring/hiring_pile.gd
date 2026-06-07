class_name HiringPile
extends Control

const DraggableCandidateCardScript := preload("res://scripts/ui/hiring/draggable_candidate_card.gd")

# Showcase card for the candidate currently selected in the hiring list.
# Before D2 this was an actual stack — only the top (Поля) was reachable; Глеб
# at the bottom couldn't be hired. Now the list (a sibling VBox in
# phase_0_ui._hire_list) is the primary path: clicking a row picks a
# candidate and HiringPile renders that single candidate as a tactile
# preview card (drag-and-drop into the studio still works).
#
# Usage:
#   var pile := HiringPile.new()
#   pile.candidate_hired.connect(_on_candidate_hired)
#   pile.refresh()                       # picks a default candidate to show
#   pile.set_selected_candidate("hire_coder_a")  # called from list-row clicks

signal candidate_hired(candidate_id: String)

# Card dimensions used for layout.
const CARD_HEIGHT: float = 130.0
const CARD_WIDTH:  float = 240.0

# Currently shown candidate id. Empty until refresh() picks the first one.
var _selected_id: String = ""


func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT + 20.0)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	refresh()


# Called from phase_0_ui when a candidate row is clicked. Re-renders the
# showcase if the id changed.
func set_selected_candidate(candidate_id: String) -> void:
	if candidate_id == _selected_id:
		return
	_selected_id = candidate_id
	refresh()


# Returns the candidate currently displayed, or {} if none.
func selected_candidate() -> Dictionary:
	for c in HiringManager.candidates():
		if String(c.get("id", "")) == _selected_id:
			return c
	return {}


# Rebuild the showcase. If the previously selected candidate is no longer
# available (just hired or out of pool), fall back to the first available.
func refresh() -> void:
	for child in get_children():
		child.queue_free()
	var available: Array = []
	for c in HiringManager.candidates():
		var id_value: String = String(c.get("id", ""))
		if not HiringManager.is_already_hired(id_value):
			available.append(c)
	if available.is_empty():
		_selected_id = ""
		_show_empty_state()
		return
	# Resolve current selection or fall back to the first available.
	var picked: Dictionary = {}
	if _selected_id != "":
		for c in available:
			if String(c.get("id", "")) == _selected_id:
				picked = c
				break
	if picked.is_empty():
		picked = available[0]
		_selected_id = String(picked.get("id", ""))
	_build_showcase(picked)


func _build_showcase(candidate: Dictionary) -> void:
	var card: Node = DraggableCandidateCardScript.new()
	# candidate_data and setup() come from DraggableCandidateCard (duck-typed).
	card.set("candidate_data", candidate)
	card.call("setup", candidate)
	(card as Control).custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	(card as Control).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	(card as Control).position = Vector2.ZERO
	card.connect("hire_requested", _on_card_hire_requested)
	add_child(card)


func _show_empty_state() -> void:
	var lbl := Label.new()
	lbl.text = "Нет доступных кандидатов"
	lbl.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(lbl)


func _on_card_hire_requested(candidate_id: String) -> void:
	var emp: Employee = HiringManager.hire(candidate_id)
	if emp != null:
		emit_signal("candidate_hired", candidate_id)
		_animate_showcase_exit(candidate_id)


func _animate_showcase_exit(hired_id: String) -> void:
	# Slide the showcase right with fade — same exit as before, but on a
	# single card instead of the top of a stack.
	for child in get_children():
		if child.get_script() == DraggableCandidateCardScript:
			var card: Control = child as Control
			var card_data: Dictionary = card.get("candidate_data") as Dictionary
			var card_id: String = String(card_data.get("id", "")) if card_data != null else ""
			if card_id == hired_id:
				var tw := card.create_tween()
				tw.tween_property(card, "position:x", card.position.x + 120.0, 0.25)
				tw.parallel().tween_property(card, "modulate:a", 0.0, 0.20)
				tw.tween_callback(func():
					_selected_id = ""  # let refresh pick the next available
					refresh())
				return
	# Card already gone (DnD path removed it) — just refresh.
	_selected_id = ""
	refresh()
