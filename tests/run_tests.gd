extends SceneTree
## Headless test suite and static guards for Oakroot.
## Run with: make test (godot --headless --script tests/run_tests.gd)

const PACKED_MAX_SECONDS := 6.0
const PACKED_ONE_SHOTS: Array[String] = []

var _passed := 0
var _failed := 0


func _init() -> void:
	_drawing()
	_packed_audio()
	_more_games()
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: %s" % label)


func _drawing() -> void:
	var banned := RegEx.create_from_string("\\bdraw_(circle|arc|polyline|polyline_colors|polygon|colored_polygon|multiline|multiline_colors)\\(")
	var hits: Array[String] = []
	var dirs := ["res://scripts"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd") or f == "shapes.gd":
				continue
			var lines := FileAccess.get_file_as_string(dir.path_join(f)).split("\n")
			for i in lines.size():
				if not lines[i].strip_edges().begins_with("#") and banned.search(lines[i]):
					hits.append("%s:%d" % [dir.path_join(f), i + 1])
	check(hits.is_empty(), "scripts draw circles, arcs, lines and polygons through Shapes (%s)" % ", ".join(hits))


func _packed_audio() -> void:
	var skip := ["res://.godot", "res://web", "res://tests", "res://tools", "res://docs", "res://art/source"]
	var presets := ConfigFile.new()
	if presets.load("res://export_presets.cfg") == OK:
		for section in presets.get_sections():
			if presets.get_value(section, "platform", "") != "Web":
				continue
			for f in str(presets.get_value(section, "exclude_filter", "")).split(",", false):
				f = f.strip_edges()
				if f.ends_with("/*"):
					var p := "res://" + f.trim_suffix("/*")
					if not p in skip:
						skip.append(p)
	var wav := "user://packed_audio_check.wav"
	_write_wav(wav, 22050, 2.5)
	check(absf(_audio_seconds(wav) - 2.5) < 0.001, "reads a WAV's length")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(wav))

	var files: Array[String] = []
	_audio_files("res://", skip, files)
	check(true, "packed audio check scanned %d files" % files.size())
	for path in files:
		var secs := _audio_seconds(path)
		check(secs >= 0.0, "can read the length of %s (WAV or Ogg Vorbis only)" % path)
		if secs > PACKED_MAX_SECONDS:
			check(path in PACKED_ONE_SHOTS, "%s is %.1f s and packed into the .pck (> %.1f s)" % [path, secs, PACKED_MAX_SECONDS])


func _more_games() -> void:
	var bundled := MoreGames.bundled()
	check(bundled.size() >= 5, "MoreGames bundled feed loads")
	var ranked := MoreGames.ranked(bundled)
	check(ranked.size() >= 5, "MoreGames ranks bundled games")
	check(not ranked.any(func(g: Dictionary) -> bool: return g.id == "oakroot"), "MoreGames excludes self")


func _audio_files(dir: String, skip: Array, out: Array[String]) -> void:
	if dir.trim_suffix("/") in skip or FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() in ["wav", "ogg", "mp3", "oga", "opus", "flac"]:
			out.append(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		_audio_files(dir.path_join(sub), skip, out)


func _write_wav(path: String, rate: int, seconds: float) -> void:
	var data_size := int(rate * seconds) * 2
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(4 + 24 + 12 + 8 + data_size)
	f.store_buffer("WAVEfmt ".to_ascii_buffer())
	f.store_32(16)
	f.store_16(1)
	f.store_16(1)
	f.store_32(rate)
	f.store_32(rate * 2)
	f.store_16(2)
	f.store_16(16)
	f.store_buffer("LIST".to_ascii_buffer())
	f.store_32(4)
	f.store_buffer("INFO".to_ascii_buffer())
	f.store_buffer("data".to_ascii_buffer())
	f.store_32(data_size)
	var zeros := PackedByteArray()
	zeros.resize(data_size)
	f.store_buffer(zeros)
	f.close()


func _audio_seconds(path: String) -> float:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 64:
		return -1.0
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic == "RIFF":
		f.seek(12)
		var byte_rate := 0
		while f.get_position() + 8 <= f.get_length():
			var id := f.get_buffer(4).get_string_from_ascii()
			var size := f.get_32()
			var at := f.get_position()
			if id == "fmt ":
				f.seek(at + 8)
				byte_rate = f.get_32()
			elif id == "data":
				return float(size) / byte_rate if byte_rate > 0 else -1.0
			f.seek(at + size + (size & 1))
		return -1.0
	if magic == "OggS":
		f.seek(26)
		var head := f.get_buffer(f.get_8() + 12)
		if head.slice(head.size() - 11, head.size() - 5).get_string_from_ascii() != "vorbis":
			return -1.0
		var rate := f.get_32()
		var tail_len := mini(f.get_length(), 65536)
		f.seek(f.get_length() - tail_len)
		var tail := f.get_buffer(tail_len)
		for i in range(tail_len - 14, -1, -1):
			if tail[i] == 0x4f and tail[i + 1] == 0x67 and tail[i + 2] == 0x67 and tail[i + 3] == 0x53:
				return float(tail.decode_s64(i + 6)) / rate if rate > 0 else -1.0
		return -1.0
	return -1.0
