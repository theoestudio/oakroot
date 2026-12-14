extends Node
## Sound effects, music and the audio settings (autoload "Sfx").
##
## Effects are one-shot WAVs from audio/*.wav (each under 6 s, packed), played on their own
## "Effects" bus so the effects level and mute apply to all of them.
##
## Music is Suno tracks served by the site (web/music, listed in data/music.json by
## tools/encode-music.py), never packed: each is fetched when it is about to play, and the
## pool's next track while it plays, so a player downloads only what they hear. Two pools:
## "burrow" on the Burrow and in the shop, "match" during a level. Each pool alternates an
## active track and a peaceful one, and each mood plays its tracks in turn from a random
## start. Changing pool fades the old track out over MUSIC_FADE_OUT while the other pool's
## next track fades in.
##
## On the web each track streams through an <audio> element (WebMusic), so none sits whole
## in memory. Where that can't play Ogg (iOS before 18.4) and off the web, the track is
## fetched whole and played by Godot with stream playback, which keeps it compressed.
##
## Settings (user://settings.json): effects and music each have an on switch and a level
## from 0 to 1, defaulting to SOUND_VOLUME and MUSIC_VOLUME.

signal changed

const SETTINGS := "user://settings.json"
const POOL_SIZE := 6
const SOUND_VOLUME := 0.75
const MUSIC_VOLUME := 0.5
const MUSIC_FADE_IN := 2.0
const MUSIC_FADE_OUT := 3.0
## Where the tracks live off the web build (the editor, desktop runs).
const SITE := "https://oakroot.twinspear.com"
const MUSIC_INDEX := "res://data/music.json"
const MOODS := ["active", "peaceful"]
const SILENT_DB := -60.0

var sound_on := true
var music_on := true
var sound_volume := SOUND_VOLUME
var music_volume := MUSIC_VOLUME
## Off for the screenshot harness: no music and no network.
var enabled := true:
	set(v):
		enabled = v
		_sync_music()

var _pool: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _next_idx := 0

var _base := ""  # the site the tracks come from, or "" for no music (headless runs)
var _pools := {}  # pool -> {mood -> Array of file names, in play order}
var _music_pool := ""  # the pool that should be playing
var _mood := {}  # pool -> index into MOODS of the mood its next track takes
var _turn := {}  # "pool/mood" -> index of that mood's next track
var _want := ""  # the track that should be playing (or downloading)
var _gen := 0  # bumped on every change of pool or switch, so stale callbacks do nothing
var _deck := 0  # the deck in use (0 or 1), so a pool change can crossfade
var _live := [false, false]  # a deck has a track playing (or waiting for the first tap)
var _decks: Array[AudioStreamPlayer] = []  # Godot's players, when _web is null
var _fades: Array = [null, null]  # each Godot deck's volume tween
var _tracks := {}  # file name -> AudioStreamOggVorbis, kept once fetched
var _fetching := {}  # file name -> true while its request is out
var _web: WebMusic  # the browser's player, or null off the web and where it can't play Ogg
var _retired: WebMusic  # kept after a failure so its callbacks outlive events still coming


func _ready() -> void:
	var raw := FileAccess.get_file_as_string(SETTINGS) if FileAccess.file_exists(SETTINGS) else ""
	var d: Variant = JSON.parse_string(raw) if raw != "" else null
	if d is Dictionary:
		sound_on = bool(d.get("sound_on", true))
		music_on = bool(d.get("music_on", true))
		sound_volume = clampf(float(d.get("sound_volume", SOUND_VOLUME)), 0.0, 1.0)
		music_volume = clampf(float(d.get("music_volume", MUSIC_VOLUME)), 0.0, 1.0)

	var bus := AudioServer.bus_count
	AudioServer.add_bus(bus)
	AudioServer.set_bus_name(bus, "Effects")
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "SfxPlayer_%d" % i
		p.bus = &"Effects"
		add_child(p)
		_pool.append(p)
	_apply_sound()

	for i in 2:
		var deck := AudioStreamPlayer.new()
		deck.name = "MusicDeck_%d" % i
		deck.volume_db = SILENT_DB
		deck.finished.connect(_ended.bind(i))
		add_child(deck)
		_decks.append(deck)
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(MUSIC_INDEX))
	if index is Dictionary:
		_pools = index
	# Headless runs are the tests; they never need the network.
	if DisplayServer.get_name() == "headless":
		return
	_base = str(JavaScriptBridge.eval("location.origin", true)) if OS.has_feature("web") else SITE
	if OS.has_feature("web"):
		for deck in _decks:
			deck.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	_web = WebMusic.open()
	if _web:
		_web.ended.connect(_ended)
		_web.failed.connect(_web_failed)


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			sound_on = sound_on, music_on = music_on,
			sound_volume = sound_volume, music_volume = music_volume,
		}))
	changed.emit()


func set_sound(on: bool) -> void:
	if sound_on == on:
		return
	sound_on = on
	_apply_sound()
	save_settings()


func set_music(on: bool) -> void:
	if music_on == on:
		return
	music_on = on
	_sync_music()
	save_settings()


func set_sound_volume(v: float) -> void:
	sound_volume = clampf(v, 0.0, 1.0)
	_apply_sound()
	save_settings()


## Moves the playing track to the new level; from or to silence it starts or stops instead.
func set_music_volume(v: float) -> void:
	var was := music_volume
	music_volume = clampf(v, 0.0, 1.0)
	if (was <= 0.0) != (music_volume <= 0.0):
		_sync_music()
	elif not _decks.is_empty() and _live[_deck]:
		if _web:
			_web.set_volume(_deck, _music_db(), 0.1)
		else:
			_tween(_deck, _music_db(), 0.1)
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


func _apply_sound() -> void:
	var bus := AudioServer.get_bus_index(&"Effects")
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, not sound_on or sound_volume <= 0.0)
	AudioServer.set_bus_volume_db(bus, _db(sound_volume))


func _db(level: float) -> float:
	return maxf(linear_to_db(level), SILENT_DB) if level > 0.0 else SILENT_DB


func _music_db() -> float:
	return _db(music_volume)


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


# ---------------------------------------------------------------- music

## Play the pool for this screen ("burrow" or "match"): the track playing fades out while the
## pool's next one fades in. Nothing happens when that pool is already playing.
func music_for(pool: String) -> void:
	if pool == _music_pool:
		return
	_music_pool = pool
	_restart()


## Whether any track is listed: Settings shows its music row only then.
func has_music() -> bool:
	for moods: Variant in _pools.values():
		if moods is Dictionary:
			for files: Variant in moods.values():
				if files is Array and not files.is_empty():
					return true
	return false


func _sync_music() -> void:
	if _decks.is_empty():
		return  # before _ready
	_restart()


func _music_on() -> bool:
	return enabled and music_on and music_volume > 0.0 and _base != "" and _music_pool != ""


func _restart() -> void:
	_gen += 1
	_want = ""
	_fade_out(_deck, MUSIC_FADE_OUT if _music_on() else 0.3)
	_next_track()


## A deck's track ended on its own: play the pool's next one.
func _ended(deck: int) -> void:
	if not _live[deck]:
		return
	_live[deck] = false
	if deck != _deck:
		return
	_want = ""
	_next_track()


## The pool's next file, alternating moods (a mood with no tracks is skipped), or "".
func _pick(pool: String) -> String:
	var moods: Dictionary = _pools.get(pool, {})
	if not _mood.has(pool):
		# A random start, chosen once, so _peek can see what comes next.
		_mood[pool] = randi() % MOODS.size()
		for mood: String in MOODS:
			var n: int = moods.get(mood, []).size()
			_turn["%s/%s" % [pool, mood]] = randi() % n if n > 0 else 0
	for step in MOODS.size():
		var mood: String = MOODS[(int(_mood[pool]) + step) % MOODS.size()]
		var files: Array = moods.get(mood, [])
		if files.is_empty():
			continue
		_mood[pool] = (MOODS.find(mood) + 1) % MOODS.size()
		var key := "%s/%s" % [pool, mood]
		var i: int = int(_turn.get(key, 0)) % files.size()
		_turn[key] = (i + 1) % files.size()
		return files[i]
	return ""


## The file _pick would answer next, without moving on.
func _peek(pool: String) -> String:
	var mood_at: Dictionary = _mood.duplicate()
	var turn_at: Dictionary = _turn.duplicate()
	var file := _pick(pool)
	_mood = mood_at
	_turn = turn_at
	return file


func _next_track() -> void:
	if not _music_on():
		return
	_want = _pick(_music_pool)
	if _want != "":
		_fetch(_want)


func _fetch(file: String) -> void:
	if _web or _tracks.has(file):
		_arrived(file)
		return
	if _fetching.has(file):
		return
	_fetching[file] = true
	var req := HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		_fetching.erase(file)
		var stream: AudioStreamOggVorbis = null
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			stream = AudioStreamOggVorbis.load_from_buffer(body)
		if stream == null:
			push_warning("music: could not load %s (result %d, HTTP %d)" % [file, result, code])
			if file == _want:
				_want = ""
			return
		_tracks[file] = stream
		_arrived(file))
	if req.request("%s/music/%s" % [_base, file]) != OK:
		push_warning("music: request for %s failed to start" % file)
		req.queue_free()
		_fetching.erase(file)
		if file == _want:
			_want = ""


## A track is ready: if it is the one wanted, start it on the other deck (the old one is
## fading out), then fetch the pool's next track in the background so the change between
## tracks has no wait.
func _arrived(file: String) -> void:
	if file != _want or not _music_on() or _live[_deck]:
		return
	_deck = 1 - _deck
	_live[_deck] = true
	if _web:
		_web.play(_deck, "%s/music/%s" % [_base, file], _music_db(), MUSIC_FADE_IN)
		return
	var deck := _decks[_deck]
	deck.stream = _tracks[file]
	deck.volume_db = SILENT_DB
	deck.play()
	_tween(_deck, _music_db(), MUSIC_FADE_IN)
	var upcoming := _peek(_music_pool)
	if upcoming != "" and not _tracks.has(upcoming):
		_fetch(upcoming)


func _fade_out(deck: int, seconds: float) -> void:
	if not _live[deck]:
		return
	_live[deck] = false
	if _web:
		_web.fade_out(deck, seconds)
		return
	var player := _decks[deck]
	_tween(deck, SILENT_DB, seconds).finished.connect(func() -> void:
		if not _live[deck]:
			player.stop())


func _tween(deck: int, db: float, seconds: float) -> Tween:
	if _fades[deck]:
		_fades[deck].kill()
	var tw := create_tween()
	tw.tween_property(_decks[deck], "volume_db", db, seconds)
	_fades[deck] = tw
	return tw


## The browser's player couldn't play a track: download and play music through Godot from
## now on, starting with the track that should be playing.
func _web_failed(deck: int) -> void:
	if not _web:
		return
	push_warning("music: the browser could not stream it; downloading instead")
	_web.fade_out(1 - deck, 0.3)
	_retired = _web
	_web = null
	_live = [false, false]
	if _want != "":
		_fetch(_want)
