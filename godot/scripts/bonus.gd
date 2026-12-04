extends Node2D
## Bonus stage, entered through an act's giant ring: the "Funding Round". Seen from above, the
## player runs without stopping over a grid that wraps round on itself, turning left or right
## at each square and hopping over things. Coins are funding; red tape ends the round. Clear
## every coin for a bonus. The act's clocks are stopped while it lasts.

const N := 20              # the grid is N x N and wraps
const CELL := 56.0         # pixels per square
const TIME := 40 * 60      # frames before the round closes by itself
const PERFECT := 25        # extra funding for clearing every coin
const HOP := 1.8           # squares covered by one hop
const DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
enum { EMPTY, COIN, TAPE }

var main: Node
var cells := PackedByteArray()
var cell := Vector2i.ZERO  # the square being left
var frac := 0.0            # progress toward the next square, 0..1
var dir := 0
var turn := 0              # queued turn: -1 left, 1 right
var air := 0.0             # squares of hop left
var speed := 0.07          # squares per frame; creeps up as the round goes on
var t := 0
var left := 0              # coins still on the grid
var got := 0
var result := ""           # "", "perfect", "tape", "time"
var end_t := 0
var finished := false
var _held := [true, true, true]


func at(c: Vector2i) -> int:
	return cells[posmod(c.y, N) * N + posmod(c.x, N)]


func put(c: Vector2i, v: int) -> void:
	cells[posmod(c.y, N) * N + posmod(c.x, N)] = v


## Lay out a round: blocks of coins, red tape at some of their corners and scattered between.
func start(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	cells.resize(N * N)
	cells.fill(EMPTY)
	for i in 8:
		var w := rng.randi_range(2, 4)
		var h := rng.randi_range(2, 4)
		var o := Vector2i(rng.randi_range(0, N - 1), rng.randi_range(2, N - 2))
		for y in h:
			for x in w:
				put(o + Vector2i(x, y), COIN)
		if rng.randf() < 0.6:
			put(o + Vector2i(-1, -1), TAPE)
			put(o + Vector2i(w, h), TAPE)
	for i in 16:
		var c := Vector2i(rng.randi_range(0, N - 1), rng.randi_range(0, N - 1))
		if at(c) == EMPTY:
			put(c, TAPE)
	for x in range(-2, 7): # a clear run-up along the starting row
		put(Vector2i(x, 0), EMPTY)
	left = 0
	for v in cells:
		if v == COIN:
			left += 1
	cell = Vector2i.ZERO
	frac = 0.0
	dir = 0
	turn = 0
	air = 0.0
	speed = 0.07
	t = 0
	got = 0
	result = ""
	end_t = 0
	finished = false
	_held = [true, true, true]


## one frame; keys are left, right, jump, down as the main game reads them
func tick(keys: Array) -> void:
	t += 1
	if result != "":
		end_t += 1
		finished = end_t > 110
		return
	var hit := [keys[0] and not _held[0], keys[1] and not _held[1], keys[2] and not _held[2]]
	_held = [keys[0], keys[1], keys[2]]
	if hit[0]:
		turn = -1
	elif hit[1]:
		turn = 1
	if hit[2] and air <= 0.0:
		air = HOP
		main.sfx.play("jump")
	speed = minf(0.125, 0.07 + t * 0.000025)
	frac += speed
	air = maxf(0.0, air - speed)
	if frac >= 1.0: # reached the next square
		frac -= 1.0
		cell = Vector2i(posmod(cell.x + DIRS[dir].x, N), posmod(cell.y + DIRS[dir].y, N))
		if air <= 0.25: # on the ground (or all but landed)
			match at(cell):
				COIN:
					put(cell, EMPTY)
					got += 1
					left -= 1
					main.sim.p.gems += 1
					main.sfx.play("ring")
					if left == 0:
						main.sim.p.gems += PERFECT
						_end("perfect", "tally")
				TAPE:
					_end("tape", "bumper")
			if turn != 0 and result == "":
				dir = posmod(dir + turn, 4)
				turn = 0
	if result == "" and t >= TIME:
		_end("time", "checkpoint")


func _end(how: String, sound: String) -> void:
	result = how
	end_t = 0
	main.sfx.play(sound)


func _process(_delta: float) -> void:
	visible = main != null and main.phase == "bonus"
	if visible:
		queue_redraw()


func _text(text: String, x: float, y: float, size: int, color: Color, align: int = 1) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(x - w * 0.5 * align, y)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 4), Color(0.08, 0.04, 0.18))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _draw() -> void:
	if cells.is_empty():
		return
	var view: Vector2 = main.view
	var col: Dictionary = main.theme["colors"]
	var a := Color.html(col["bgWaterD"])
	var b := Color.html(col["bgWater"])
	var here := Vector2(cell) + Vector2(DIRS[dir]) * frac # where the player is, in squares
	var mid := Vector2(view.x / 2.0, view.y * 0.56)
	var x0 := int(floor(here.x - mid.x / CELL)) - 1
	var y0 := int(floor(here.y - mid.y / CELL)) - 1
	var cols := int(view.x / CELL) + 4
	var rows := int(view.y / CELL) + 4
	draw_rect(Rect2(Vector2.ZERO, view), a)
	for j in rows:
		for i in cols:
			var c := Vector2i(x0 + i, y0 + j)
			var p := mid + (Vector2(c) - here) * CELL # centre of the square on screen
			if posmod(c.x + c.y, 2) == 0:
				draw_rect(Rect2(p - Vector2(CELL, CELL) / 2.0, Vector2(CELL, CELL)), b)
			match at(c):
				COIN:
					var id := int(main.names.get("coin_%d" % main.coin_frame((c.x + c.y) * 0.7), 0))
					draw_texture_rect_region(main.tiles_tex, Rect2(p - Vector2(22, 22), Vector2(44, 44)), Rect2(((id - 1) % 32) * 32, ((id - 1) / 32) * 32, 32, 32))
				TAPE:
					_tape(p)
	# the player: a shadow on the floor, the head in its sphere lifted by the hop
	var hop := sin(clampf(air / HOP, 0.0, 1.0) * PI)
	var r := 24.0 * (1.0 + hop * 0.45)
	draw_set_transform(mid + Vector2(0, 6), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 22.0 * (1.0 - hop * 0.3), Color(0, 0, 0, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var up := mid - Vector2(0, hop * 34.0 + 8.0)
	var ahead := Vector2(DIRS[dir])
	draw_colored_polygon(PackedVector2Array([up + ahead * (r + 16.0), up + ahead * (r + 4.0) + ahead.orthogonal() * 9.0, up + ahead * (r + 4.0) - ahead.orthogonal() * 9.0]), Color.html("#39ff5a"))
	draw_circle(up, r, Color(0.75, 0.92, 1.0, 0.35))
	var head: Texture2D = main.player_view.head
	if head != null:
		draw_texture_rect(head, Rect2(up - Vector2(r, r) * 0.82, Vector2(r, r) * 1.64), false)
	draw_arc(up, r, 0.0, TAU, 40, Color(1, 1, 1, 0.9), 2.0)
	if turn != 0: # the turn that will be taken at the next square
		_text("<" if turn < 0 else ">", up.x + turn * (r + 26.0), up.y + 10.0, 30, Color.html("#ffd21e"))
	# heading
	draw_set_transform(Vector2(0, 18.0 if view.y > view.x else 0.0)) # clear of the tube's curved top edge when upright
	draw_rect(Rect2(0, 0, view.x, 74), Color(0.03, 0.02, 0.1, 0.6))
	_text("FUNDING ROUND", view.x / 2.0, 30, 30, Color.html("#ff2fb4"))
	_text("COINS LEFT %d" % left, 16, 60, 20, Color.html("#ffd21e"), 0)
	_text(main.money(got), view.x / 2.0, 62, 22, Color.WHITE)
	_text("%d" % ((TIME - t + 59) / 60), view.x - 16, 60, 20, Color.html("#12b8ff"), 2)
	if t < 150 and result == "":
		_text("LEFT / RIGHT TURN    JUMP HOPS", view.x / 2.0, view.y - 44, 20 if view.x > 640 else 16, Color.WHITE)
		_text("COLLECT THE COINS.  AVOID THE RED TAPE.", view.x / 2.0, view.y - 18, 18 if view.x > 640 else 14, Color(1, 1, 1, 0.85))
	if result != "":
		draw_rect(Rect2(0, view.y * 0.36, view.x, 110), Color(0.03, 0.02, 0.1, 0.75))
		var line: String = {"perfect": "FULLY FUNDED!", "tape": "RED TAPE!", "time": "ROUND CLOSED"}[result]
		_text(line, view.x / 2.0, view.y * 0.36 + 50, 44, Color.html("#39ff5a") if result == "perfect" else Color.html("#ff2fb4"))
		var sum: String = main.money(got) + ("  +  " + main.money(PERFECT) + " BONUS" if result == "perfect" else " RAISED")
		_text(sum, view.x / 2.0, view.y * 0.36 + 92, 26, Color.WHITE)


## red tape: a red disc wound round with white tape
func _tape(p: Vector2) -> void:
	draw_circle(p, 20.0, Color(0.08, 0.04, 0.18))
	draw_circle(p, 17.0, Color.html("#ff2a6a"))
	draw_circle(p + Vector2(-4, -5), 7.0, Color.html("#ff8ab0"))
	for k in [-1.0, 1.0]:
		draw_line(p + Vector2(-13, 13 * k), p + Vector2(13, -13 * k), Color.WHITE, 5.0)
