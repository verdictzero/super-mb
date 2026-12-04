extends Node2D
## Bonus stage, entered through an act's giant ring: the "Funding Round". Seen from behind, the
## player runs without stopping over a little globe (a grid that wraps round on itself), turning left or right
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
var view_ang := 0.0       # the way the view faces; swings round after each turn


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
	view_ang = 0.0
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
	view_ang = lerp_angle(view_ang, dir * PI / 2.0, 0.16)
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


## The stage is drawn as a small globe seen from behind and above the player: the grid is wrapped
## over a sphere (flat distance from the player becomes angle from the top of the globe), so the
## squares roll up over the horizon as the player runs and the whole globe swings round on a turn.
const GLOBE := 11.0         # the globe's radius, in squares
const REACH := 14          # squares drawn each way from the player
const CAM := Vector3(0.0, 1.5, -0.42) # the camera, in globe radii (the player stands at 0, 1, 0)
var _fwd := Vector3.ZERO
var _up := Vector3.ZERO
var _mid := Vector2.ZERO
var _focal := 1.0


## a point f squares ahead and l squares to the right of the player, lifted `rise` globe radii
## off the surface -> x, y on screen and depth (depth <= 0: not visible)
func _project(f: float, l: float, rise: float = 0.0) -> Vector3:
	var d := sqrt(f * f + l * l)
	var ang := d / GLOBE
	var pt := Vector3(0, 1, 0)
	if d > 0.0001:
		pt = Vector3(sin(ang) * l / d, cos(ang), sin(ang) * f / d)
	if ang > PI * 0.75 or pt.dot(CAM) < 1.0 - rise * 4.0: # round the back of the globe
		return Vector3.ZERO
	var rel := pt * (1.0 + rise) - CAM
	var z := rel.dot(_fwd)
	if z < 0.05:
		return Vector3.ZERO
	return Vector3(_mid.x + rel.x / z * _focal, _mid.y - rel.dot(_up) / z * _focal, z)


func _draw() -> void:
	if cells.is_empty():
		return
	var view: Vector2 = main.view
	var col: Dictionary = main.theme["colors"]
	var dark := Color.html(col["bgWaterD"])
	var light := Color.html(col["bgWaterL"])
	_fwd = (Vector3(0, 1.0, 0.3) - CAM).normalized()
	_up = _fwd.cross(Vector3(1, 0, 0)).normalized()
	if _up.y < 0.0:
		_up = -_up
	_mid = Vector2(view.x / 2.0, view.y * 0.52)
	_focal = minf(view.x, view.y * 0.8) * 1.05
	# space behind the globe: a dark sky and stars that slide as the globe turns
	draw_rect(Rect2(Vector2.ZERO, view), Color(0.03, 0.02, 0.1))
	for k in 70:
		var sx := fposmod(k * 137.5 - view_ang * 260.0 * (0.5 + (k % 3) * 0.25), view.x)
		var sy := fposmod(k * 71.3, view.y * 0.6)
		var tw := 1.0 + float((k + t / 20) % 3 == 0)
		draw_rect(Rect2(sx, sy, tw, tw), Color(1, 1, 1, 0.35 + 0.2 * (k % 3)))
	var here := Vector2(cell) + Vector2(DIRS[dir]) * frac # where the player is, in squares
	var ahead := Vector2(cos(view_ang), sin(view_ang))
	var right := Vector2(-ahead.y, ahead.x)
	var base := Vector2i(roundi(here.x), roundi(here.y))
	# every corner of the squares around the player, projected once
	var span := REACH * 2 + 2
	var pts: Array = []
	pts.resize(span * span)
	for j in span:
		for i in span:
			var rel := Vector2(base.x - REACH + i - 0.5, base.y - REACH + j - 0.5) - here
			pts[j * span + i] = _project(rel.dot(ahead), rel.dot(right))
	var things: Array = [] # coins and red tape, drawn after the floor from far to near
	for j in span - 1:
		for i in span - 1:
			var q0: Vector3 = pts[j * span + i]
			var q1: Vector3 = pts[j * span + i + 1]
			var q2: Vector3 = pts[(j + 1) * span + i + 1]
			var q3: Vector3 = pts[(j + 1) * span + i]
			if q0.z <= 0.0 or q1.z <= 0.0 or q2.z <= 0.0 or q3.z <= 0.0:
				continue
			var c := Vector2i(base.x - REACH + i, base.y - REACH + j)
			var shade := clampf((q0.z - 0.6) / 1.6, 0.0, 1.0) # squares darken toward the horizon
			var tint := (light if posmod(c.x + c.y, 2) == 0 else dark).lerp(Color(0.03, 0.02, 0.1), shade * 0.55)
			var quad := PackedVector2Array([Vector2(q0.x, q0.y), Vector2(q1.x, q1.y), Vector2(q2.x, q2.y), Vector2(q3.x, q3.y)])
			if absf((quad[1] - quad[0]).cross(quad[3] - quad[0])) > 0.5 and absf((quad[1] - quad[2]).cross(quad[3] - quad[2])) > 0.5:
				draw_colored_polygon(quad, tint)
			var what := at(c)
			if what != EMPTY:
				var rel := Vector2(c) - here
				var pr := _project(rel.dot(ahead), rel.dot(right), 0.045)
				if pr.z > 0.0:
					things.append([pr.z, pr, what, c])
	things.sort_custom(func(a, b): return a[0] > b[0])
	var unit := _focal * 0.034 # a square's worth of size at depth 1
	for th in things:
		var pr: Vector3 = th[1]
		var size: float = unit / pr.z
		var fade := clampf(2.6 - pr.z, 0.0, 1.0)
		if th[2] == COIN:
			var id := int(main.names.get("coin_%d" % main.coin_frame((th[3].x + th[3].y) * 0.7), 0))
			draw_texture_rect_region(main.tiles_tex, Rect2(pr.x - size, pr.y - size, size * 2.0, size * 2.0), Rect2(((id - 1) % 32) * 32, ((id - 1) / 32) * 32, 32, 32), Color(1, 1, 1, fade))
		else:
			draw_set_transform(Vector2(pr.x, pr.y), 0.0, Vector2(size, size) / 20.0)
			_tape(Vector2.ZERO, fade)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# the player, at the top of the globe: a shadow on the floor, the head in its sphere lifted by the hop
	var hop := sin(clampf(air / HOP, 0.0, 1.0) * PI)
	var foot := _project(0.0, 0.0)
	var body := _project(0.0, 0.0, 0.07 + hop * 0.2)
	var r := unit / body.z * 1.15
	draw_set_transform(Vector2(foot.x, foot.y), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, r * (1.0 - hop * 0.3), Color(0, 0, 0, 0.4))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var up := Vector2(body.x, body.y)
	draw_circle(up, r, Color(0.75, 0.92, 1.0, 0.35))
	var head: Texture2D = main.player_view.head
	if head != null:
		draw_texture_rect(head, Rect2(up - Vector2(r, r) * 0.82, Vector2(r, r) * 1.64), false)
	draw_arc(up, r, 0.0, TAU, 40, Color(1, 1, 1, 0.9), 2.0)
	if turn != 0: # the turn that will be taken at the next square
		_text("<" if turn < 0 else ">", up.x + turn * (r + 30.0), up.y + 12.0, 34, Color.html("#ffd21e"))
	# heading
	draw_set_transform(Vector2(0, 18.0 if view.y > view.x else 0.0)) # clear of the tube's curved top edge when upright
	draw_rect(Rect2(0, 0, view.x, 74), Color(0.03, 0.02, 0.1, 0.6))
	_text("FUNDING ROUND", view.x / 2.0, 30, 30, Color.html("#ff2fb4"))
	_text("COINS LEFT %d" % left, 16, 60, 20, Color.html("#ffd21e"), 0)
	_text(main.money(got), view.x / 2.0, 62, 22, Color.WHITE)
	_text("%d" % ((TIME - t + 59) / 60), view.x - 16, 60, 20, Color.html("#12b8ff"), 2)
	draw_set_transform(Vector2.ZERO)
	if t < 150 and result == "":
		_text("LEFT / RIGHT TURN    JUMP HOPS", view.x / 2.0, view.y - 44, 20 if view.x > 640 else 16, Color.WHITE)
		_text("COLLECT THE COINS.  AVOID THE RED TAPE.", view.x / 2.0, view.y - 18, 18 if view.x > 640 else 14, Color(1, 1, 1, 0.85))
	if result != "":
		draw_rect(Rect2(0, view.y * 0.36, view.x, 110), Color(0.03, 0.02, 0.1, 0.75))
		var line: String = {"perfect": "FULLY FUNDED!", "tape": "RED TAPE!", "time": "ROUND CLOSED"}[result]
		_text(line, view.x / 2.0, view.y * 0.36 + 50, 44, Color.html("#39ff5a") if result == "perfect" else Color.html("#ff2fb4"))
		var sum: String = main.money(got) + ("  +  " + main.money(PERFECT) + " BONUS" if result == "perfect" else " RAISED")
		_text(sum, view.x / 2.0, view.y * 0.36 + 92, 26, Color.WHITE)


## red tape: a red ball wound round with white tape
func _tape(p: Vector2, alpha: float = 1.0) -> void:
	draw_circle(p, 20.0, Color(0.08, 0.04, 0.18, alpha))
	draw_circle(p, 17.0, Color(Color.html("#ff2a6a"), alpha))
	draw_circle(p + Vector2(-4, -5), 7.0, Color(Color.html("#ff8ab0"), alpha))
	for k in [-1.0, 1.0]:
		draw_line(p + Vector2(-13, 13 * k), p + Vector2(13, -13 * k), Color(1, 1, 1, alpha), 5.0)
