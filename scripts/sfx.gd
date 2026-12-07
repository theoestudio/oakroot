extends Node
## Sound effects and audio preferences (autoload "Sfx").
## One-shot SFX will live in audio/ (under 6 s per Nate's packed-audio rule);
## any long music or room ambience beds will be streamed off the site instead.

signal changed

const SETTINGS := "user://settings.json"

var sound_on := true
var music_on := true


func _ready() -> void:
	var raw := FileAccess.get_file_as_string(SETTINGS) if FileAccess.file_exists(SETTINGS) else ""
	var d: Variant = JSON.parse_string(raw) if raw != "" else null
	if d is Dictionary:
		sound_on = bool(d.get("sound_on", true))
		music_on = bool(d.get("music_on", true))


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({sound_on = sound_on, music_on = music_on}))
	changed.emit()


func set_sound(enabled: bool) -> void:
	if sound_on == enabled:
		return
	sound_on = enabled
	save_settings()


func set_music(enabled: bool) -> void:
	if music_on == enabled:
		return
	music_on = enabled
	save_settings()


func play(_id: String) -> void:
	if not sound_on:
		return
	# One-shot players are wired in M6 once tools/make-sounds.py lands.
