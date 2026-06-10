class_name FinaleStateConst
extends RefCounted

# Canonical layered model of the finale (7 states). Replaces the earlier
# "4-level labyrinth model" (legacy), which now lives as a thin compat-shim
# in FinaleManager for test_loop/sweep compatibility.
#
# Progression (see FinaleManager.progress_to_layer):
#   NORMAL → LAYER_0_BLEEDING    (5 weeks of seeping, or a mysterious press)
#   LAYER_0_BLEEDING → LAYER_1_VOICE    (8 Narrator reactions, or close/save attempt)
#   LAYER_1_VOICE → LAYER_2_BROKEN     (15 UI manipulations, or Reality slider)
#   LAYER_2_BROKEN → LAYER_3_META      (manipulations >= 15 + Reality < 50)
#   LAYER_3_META → ENDING_PLAYING      (choose_ending() determined the ending)
#   ENDING_PLAYING → ENDING_DONE
#
# Ending — canonical six endings (see FinaleManager.choose_ending).
# Ending content lives in scenes/finale/endings/<name>.tscn.
#
# This file exists only to export the enums via class_name for public access.
# Both FinaleState and Ending also live as nested enums inside FinaleManager.
# Reserved for future extensions: new states, persisted RNG seed, etc.

enum FinaleState {
	NORMAL = 0,
	LAYER_0_BLEEDING = 1,
	LAYER_1_VOICE = 2,
	LAYER_2_BROKEN = 3,
	LAYER_3_META = 4,
	ENDING_PLAYING = 5,
	ENDING_DONE = 6,
}

enum Ending {
	ARCHITECT = 0,
	GREEDY = 1,
	SLEEPY = 2,
	BURNED = 3,
	BREAKER = 4,
	TRANQUILITY = 5,
}

# Ending names for swap_scene in phase_0_ui — match the tscn files in
# scenes/finale/endings/<name>.tscn.
const ENDING_NAMES: Array[String] = [
	"architect", "greedy", "sleepy", "burned", "breaker", "tranquility"
]

# Canonical reaction keys from the voice playbook (for stability of the
# Narrator ↔ Anton's voice-acting link). Reference only; actual usage is
# in scripts/finale/narrator.gd.
const REACTION_KEYS: Array[String] = [
	"try_close", "try_save", "try_pause", "try_settings",
	"idle_short", "idle_long",
	"hire_in_finale", "new_game_in_finale", "change_speed",
	"open_hardware_in_finale", "read_meta_text",
]
