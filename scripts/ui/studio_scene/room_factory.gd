class_name StudioRoomFactory
extends RefCounted

# The ONE switch between the legacy room (studio_room.gd) and the green-field
# registry scene (studio_scene.gd). Both phase_0_ui and the StudioRoomV3
# embedded view create their room through here, so the rollback is a single
# constant — no call-site edits in either direction.
#
# The legacy room stays in the repo behind this switch until the rebuild is
# formally accepted; deleting it is a separate commit after acceptance.

# False since the rebuilt zarya passed the etalon-diff gate with the full
# duty set (effects, poster, cascade) green — dev builds ship the registry
# scene. Legacy stays one constant away until the rebuild is formally
# accepted; deleting it is a separate commit after acceptance.
const USE_LEGACY_DEFAULT: bool = false

# Project-setting override for dev runs and the diff gate:
#   godot --path . -- (with gamedevtitan/use_legacy_room set in project.godot)
const SETTING_PATH: String = "gamedevtitan/use_legacy_room"


static func use_legacy() -> bool:
	if ProjectSettings.has_setting(SETTING_PATH):
		return bool(ProjectSettings.get_setting(SETTING_PATH))
	return USE_LEGACY_DEFAULT


static func make_room() -> Control:
	if use_legacy():
		return StudioRoom.new()
	return StudioScene.new()
