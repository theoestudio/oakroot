extends Node
## Sound effects and audio preferences (autoload "Sfx").
## Pooled one-shot WAV playback from audio/*.wav (all strictly under 6 s).

signal changed

const SETTINGS := "user://settings.json"
const POOL_SIZE := 6

var sound_on := true
var music_on := true

var _pool: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _next_idx := 0


func _ready() -> void:
	var raw := FileAccess.get_file_as_string(SETTINGS) if FileAccess.file_exists(SETTINGS) else ""
	var d: Variant = JSON.parse_string(raw) if raw != "" else null
	if d is Dictionary:
		sound_on = bool(d.get("sound_on", true))
		music_on = bool(d.get("music_on", true))

	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "SfxPlayer_%d" % i
		add_child(p)
		_pool.append(p)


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


func play(id: String, pitch := 1.0, vol_db := 0.0) -> void:
	if not sound_on or _pool.is_empty():
		return
	var stream := _load_stream(id)
	if stream == null:
		return
	var player := _pick_player()
	player.stream = stream
	player.pitch_scale = pitch
	player.volume_db = vol_db
	player.play()


func _load_stream(id: String) -> AudioStream:
	if _streams.has(id):
		return _streams[id]
	var path := "res://audio/%s.wav" % id
	if ResourceLoader.exists(path):
		var s: AudioStream = load(path)
		_streams[id] = s
		return s
	_streams[id] = null
	return null


func _pick_player() -> AudioStreamPlayer:
	for p in _pool:
		if not p.playing:
			return p
	var picked := _pool[_next_idx % _pool.size()]
	_next_idx = (_next_idx + 1) % _pool.size()
	return picked
