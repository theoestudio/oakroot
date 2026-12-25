extends Node
## One coarse row per finished level, and one per tap on a More from Twinspear link, to the
## site's own Worker (web/), shown on the studio dashboard. Rows carry no identifier, timestamp
## or seed: two rows can never be tied to the same person. Only the production web build on
## oakroot.twinspear.com sends anything.
##
## It also drives the studio funnel (Funnel, scripts/core/funnel.gd): the arrival at boot, then
## "play" when a level starts or is picked back up, "goal" when a level is first cleared, and
## "tap" on a More from Twinspear link, each at most once per page load.

const HOST := "oakroot.twinspear.com"
const LEVEL_ENDPOINT := "https://oakroot.twinspear.com/api/level"
const PROMO_ENDPOINT := "https://oakroot.twinspear.com/api/promo"

var _enabled := false


func _ready() -> void:
	if OS.has_feature("web") and not OS.is_debug_build():
		_enabled = str(JavaScriptBridge.eval("location.hostname", true)) == HOST
	Funnel.start(HOST)


## The row for a finished level. Must match web/src/level_row.ts.
static func level_row(sim: LevelSim, attempt: int) -> Dictionary:
	var moves := clampi(sim.moves_total, 1, 99)
	return {
		level = clampi(sim.level_num, 1, 9999),
		won = sim.won,
		moves = moves,
		left = clampi(sim.moves_left, 0, moves),
		attempt = clampi(attempt, 0, 999),
		perks = sim.extra_moves > 0 or not sim.starting_specials.is_empty(),
	}


## The More from Twinspear click row. Must match web/src/promo.ts.
static func promo_row(to: String, where: String) -> Dictionary:
	return {to = to, where = where}


## A level started or picked back up: the funnel's "play".
func level_started() -> void:
	Funnel.step("play")


## A level ended, cleared or out of moves; a clear is the funnel's "goal".
func level_finished(sim: LevelSim, attempt: int) -> void:
	if sim.won:
		Funnel.step("goal")
	_post(LEVEL_ENDPOINT, level_row(sim, attempt))


func promo(to: String, where: String) -> void:
	Funnel.step("tap")
	_post(PROMO_ENDPOINT, promo_row(to, where))


func _post(url: String, row: Dictionary) -> void:
	if not _enabled:
		return
	var req := HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(_r: int, _c: int, _h: PackedStringArray, _b: PackedByteArray) -> void: req.queue_free())
	if req.request(url, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(row)) != OK:
		req.queue_free()
