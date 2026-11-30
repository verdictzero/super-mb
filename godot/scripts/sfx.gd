extends Node
## Sound effects. Loads every .wav in res://assets/sfx by file name and plays them on a small
## pool of players, so several can overlap. Which game event plays which sound is decided in
## main.gd (EVENT_SOUNDS); swapping a sound is just replacing its file.

const POOL := 10
var sounds := {}
var players: Array[AudioStreamPlayer] = []
var next := 0
var muted := false
var _last := {}   # name -> msec last played, to stop very frequent sounds piling up


func _ready() -> void:
	var dir := DirAccess.open("res://assets/sfx")
	if dir != null:
		for f in dir.get_files():
			f = f.trim_suffix(".import") # exported builds list the import stubs
			if f.ends_with(".wav") and not sounds.has(f.get_basename()):
				var stream = load("res://assets/sfx/" + f)
				if stream != null:
					sounds[f.get_basename()] = stream
	for i in POOL:
		var a := AudioStreamPlayer.new()
		add_child(a)
		players.append(a)


## pitch: playback speed multiplier; gap_ms: skip if the same sound played less than this ago
func play(sound: String, pitch: float = 1.0, volume_db: float = 0.0, gap_ms: int = 0) -> void:
	if muted or not sounds.has(sound):
		return
	var now := Time.get_ticks_msec()
	if gap_ms > 0 and now - int(_last.get(sound, -100000)) < gap_ms:
		return
	_last[sound] = now
	var a := players[next]
	next = (next + 1) % POOL
	a.stream = sounds[sound]
	a.pitch_scale = pitch
	a.volume_db = volume_db
	a.play()
