class_name Scores
extends RefCounted
## The leaderboard: ten entries, most funding first, the quicker run first on a tie. Kept in
## user://scores.json; until someone plays, it holds placeholder scores under the initials ELS.

const SIZE := 10
const PATH := "user://scores.json"
const PLACEHOLDER := "ELS"
const DEFAULTS := [[400, 570], [350, 540], [300, 500], [250, 450], [200, 400], [160, 330], [120, 260], [90, 200], [60, 140], [30, 75]] # funding, seconds

var entries: Array = []
var persist := true


func _init() -> void:
	reset()


func reset() -> void:
	entries.clear()
	for d in DEFAULTS:
		entries.append({"name": PLACEHOLDER, "funding": int(d[0]), "frames": int(d[1]) * 60})


func load_file() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not (data is Array) or data.is_empty():
		return
	entries.clear()
	for e in data:
		if e is Dictionary and e.has("name") and e.has("funding") and e.has("frames"):
			entries.append({"name": String(e.name).substr(0, 3), "funding": int(e.funding), "frames": int(e.frames)})
	entries = entries.slice(0, SIZE)
	if entries.is_empty():
		reset()


func save_file() -> void:
	if not persist:
		return
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(entries))


## is a beaten by b?
static func _beats(funding: int, frames: int, e: Dictionary) -> bool:
	return funding > int(e.funding) or (funding == int(e.funding) and frames < int(e.frames))


## where a run would land (0 is first place), or -1 if it does not make the board
func rank(funding: int, frames: int) -> int:
	if funding <= 0:
		return -1
	for i in entries.size():
		if _beats(funding, frames, entries[i]):
			return i
	return entries.size() if entries.size() < SIZE else -1


func add(initials: String, funding: int, frames: int) -> int:
	var at := rank(funding, frames)
	if at < 0:
		return -1
	entries.insert(at, {"name": initials, "funding": funding, "frames": frames})
	entries = entries.slice(0, SIZE)
	save_file()
	return at
