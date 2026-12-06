class_name Sim
extends RefCounted
## Deterministic 60fps simulation: momentum physics on pixel-mask terrain.
## A direct port of src/engine/sim.js. The player is a ball that follows surfaces through
## 360 degrees using per-tile angles, which is what makes quarter pipes and loops work.

const TILE := 32
const S := 2.0                      # scale relative to the 16px design grid
const SH := 5                       # log2(TILE)
const MK := 31                      # TILE - 1
const ACC := 0.07 * S
const DEC := 0.5 * S
const FRC := 0.06 * S
const TOP := 6.0 * S
const MAX_SPEED := 14.0 * S
const JUMP := 5.6 * S
const JUMP_CUT := 2.5 * S
const GRAV := 0.21875 * S
const AIR := 0.09375 * S
const SLOPE := 0.125 * S
const SLOPE_FLOOR := 0.0875 * S     # gentler pull on floor-ish angles so 45 degree ramps are walkable
const SLIP := 2.5 * S               # below this speed you fall off walls and ceilings
const BOOST := 10.0 * S
const SPRING := 9.0 * S
const DASH := 8.0 * S               # spin dash: launch at DASH + rev / 2; each jump tap adds REV_STEP
const REV_MAX := 8.0 * S
const REV_STEP := 2.0 * S
const R := 14.0 * S                 # body radius
const SENS := 10.0 * S              # sensor spread
const VENT_CYCLE := 140
const VENT_ON := 50
const DIRS := [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)] # floor, right wall, ceiling, left wall

var tiles: Array = []               # tile metadata by id (index 0 is null)
var names: Dictionary = {}
var level: Dictionary = {}
var w := 0
var h := 0
var terrain := PackedInt32Array()
var loops: Array = []
var objs: Array = []
var goal_x := 0.0
var p: Dictionary = {}
var frame := 0
var frozen := false
# The tiles' collision data as flat tables, by tile id, so the per-pixel tests need no dictionaries.
var t_hit := PackedByteArray()     # 0 nothing to hit, 1 solid, 2 a one-way plank
var t_path := PackedByteArray()    # 0 solid on any path, else PATH_A / PATH_B / PATH_OTHER
var t_mask := PackedInt64Array()   # id * TILE + row -> that row's bits
const PATH_A := 1
const PATH_B := 2
const PATH_OTHER := 4
var terrain_rev := 0               # goes up whenever the terrain changes (a block is hit)
# A fork only carries the objects near its player (nothing further off than OBJ_NEAR is ever
# touched by a step), and takes in more from the real game's list if a rollout runs that far.
const OBJ_NEAR := 400.0 * S
const OBJ_WINDOW := 1400.0 * S
var src = null                     # fork only: the real game's objects, as they were at the fork
var src_at := PackedInt32Array()   # fork only: for each of objs, its place in src
var win_lo := 0.0
var win_hi := 0.0
# fork only: the few objects a step can actually meet where the player is now. Walkers are the
# only ones that carry anything from frame to frame, so they keep the full OBJ_NEAR; the rest
# are only looked at within arm's reach. Rebuilt when the player has moved NEAR_SLACK.
const NEAR_SLACK := 96.0 * S
const NEAR_REACH := 2.0 * TILE + R + 6.0 * S + TILE / 2.0 + 4.0
var near = null
var near_at := 0.0
var events: Array = []
var kill_y := PackedFloat32Array()
var check = null                    # last checkpoint position, or null
var _belt := 0.0
var _down := false
var frc := FRC                      # a level can change how the ground grips (ice): level.physics = {frc, dec} multipliers
var dec := DEC


static func mode_of(ang: float) -> int:
	return int(floor(fposmod(ang + 45.0, 360.0) / 90.0))


## 0..1 extension of a press over its cycle: wait, slam, hold, retract
static func crusher_ext(f: int) -> float:
	var t := posmod(f, 160)
	if t < 70:
		return 0.0
	if t < 78:
		return (t - 70) / 8.0
	if t < 104:
		return 1.0
	return 1.0 - (t - 104) / 56.0


func setup(tileset: Dictionary, lvl: Dictionary) -> void:
	tiles = tileset["tiles"]
	names = tileset["names"]
	level = lvl
	t_hit.resize(tiles.size())
	t_path.resize(tiles.size())
	t_mask.resize(tiles.size() * TILE)
	for id in tiles.size():
		var t = tiles[id]
		var mask = t.get("mask") if t != null else null
		t_hit[id] = 0 if mask == null else (2 if t["kind"] == "oneway" else 1)
		var tp = t.get("path") if t != null else null
		t_path[id] = 0 if tp == null else _path_code(tp)
		for row in TILE:
			t_mask[id * TILE + row] = int(mask[row]) if mask != null else 0
	w = int(lvl["width"])
	var phys = lvl.get("physics")
	if phys != null:
		frc = FRC * float(phys.get("frc", 1.0))
		dec = DEC * float(phys.get("dec", 1.0))
	h = int(lvl["height"])
	# Falling is fatal once you are below everything that could catch you: per column, a few tiles
	# under the lowest solid tile in that column or the six either side.
	var low := PackedInt32Array()
	low.resize(w)
	var src: PackedInt32Array = lvl["terrain"]
	for x in w:
		low[x] = -1
		for y in range(h - 1, -1, -1):
			var id := src[y * w + x]
			if id != 0 and tiles[id].get("mask") != null:
				low[x] = y
				break
	kill_y.resize(w)
	for x in w:
		var m := -1
		for k in range(-6, 7):
			m = maxi(m, low[clampi(x + k, 0, w - 1)])
		kill_y[x] = (h if m < 0 else mini(h, m + 5)) * TILE + 24.0 * S
	reset(false)


func reset(from_checkpoint: bool) -> void:
	var keep = check if from_checkpoint else null
	var lit: Array = []
	if from_checkpoint:
		for o in objs:
			if o.get("on", false) and o["type"] == "checkpoint":
				lit.append(o["x"])
	terrain = (level["terrain"] as PackedInt32Array).duplicate()
	loops = []
	objs = []
	goal_x = (w - 2) * TILE
	for o in level["objects"]:
		if o["type"] == "loop":
			loops.append(o)
			continue
		var c: Dictionary = o.duplicate()
		c["alive"] = true
		c["vx"] = -0.4 * S
		c["y0"] = float(o["y"])
		c["x"] = float(o["x"])
		c["y"] = float(o["y"])
		c["on"] = lit.has(o["x"])
		c["ext"] = 0.0
		objs.append(c)
		if o["type"] == "goal":
			goal_x = float(o["x"])
	check = keep
	var start: Dictionary = keep if keep != null else level["spawn"]
	p = {
		"x": float(start["x"]), "y": float(start["y"]), "xsp": 0.0, "ysp": 0.0, "gsp": 0.0, "ang": 0.0,
		"grounded": false, "path": "A", "lock": 0, "jumping": false, "jump_held": false, "dead": false,
		"won": false, "gems": 0, "spin": 0.0, "face": 1, "hit_wall": false, "why": "",
		"crouch": false, "rev": 0.0, "skid": false, "rolling": false,
	}
	frame = 0
	frozen = false
	events = []


## cheap copy for look-ahead rollouts; never mutates the terrain
func fork() -> Sim:
	var s := Sim.new()
	s.tiles = tiles
	s.t_hit = t_hit
	s.t_path = t_path
	s.t_mask = t_mask
	s.names = names
	s.level = level
	s.w = w
	s.h = h
	s.terrain = terrain
	s.loops = loops
	s.goal_x = goal_x
	s.kill_y = kill_y
	s.frame = frame
	s.check = check
	s.frc = frc
	s.dec = dec
	s.p = p.duplicate()
	s.objs = []
	if src == null: # from the real game: only what is near
		s.src = objs
		s.win_lo = p.x - OBJ_WINDOW
		s.win_hi = p.x + OBJ_WINDOW
		for i in objs.size():
			var o: Dictionary = objs[i]
			if o.x >= s.win_lo and o.x <= s.win_hi:
				s.objs.append(o.duplicate())
				s.src_at.append(i)
	else: # from a fork: what it carries
		s.src = src
		s.src_at = src_at.duplicate()
		s.win_lo = win_lo
		s.win_hi = win_hi
		for o in objs:
			s.objs.append(o.duplicate())
	s.frozen = true
	return s


## a full, independent copy of the game as it stands (the bot's thread plays one)
func clone() -> Sim:
	var s := Sim.new()
	s.tiles = tiles
	s.t_hit = t_hit
	s.t_path = t_path
	s.t_mask = t_mask
	s.names = names
	s.level = level
	s.w = w
	s.h = h
	s.terrain = terrain.duplicate()
	s.loops = loops
	s.goal_x = goal_x
	s.kill_y = kill_y
	s.frame = frame
	s.check = check
	s.frc = frc
	s.dec = dec
	s.p = p.duplicate()
	s.objs = []
	for o in objs:
		s.objs.append(o.duplicate())
	s.frozen = frozen
	s.terrain_rev = terrain_rev
	return s


## fork only: the rollout has run to the edge of what it carries, so take in more, in the real
## game's order (untouched objects are still as they were at the fork)
func _widen() -> void:
	var have := {}
	for i in objs.size():
		have[src_at[i]] = objs[i]
	win_lo = minf(win_lo, p.x - OBJ_WINDOW)
	win_hi = maxf(win_hi, p.x + OBJ_WINDOW)
	var all: Array = src
	objs = []
	src_at = PackedInt32Array()
	for i in all.size():
		if have.has(i):
			objs.append(have[i])
			src_at.append(i)
		elif all[i].x >= win_lo and all[i].x <= win_hi:
			objs.append(all[i].duplicate())
			src_at.append(i)
	near = null


func _near_build() -> void:
	near_at = p.x
	near = []
	for o in objs:
		if not o.alive:
			continue
		var d := absf(o.x - p.x)
		if d <= NEAR_REACH + NEAR_SLACK or (d <= OBJ_NEAR + NEAR_SLACK + TILE and o.type == "walker"):
			near.append(o)


func tile_at(px: int, py: int):
	var tx := px >> SH
	var ty := py >> SH
	if px < 0 or py < 0 or tx >= w or ty >= h:
		return null
	var id := terrain[ty * w + tx]
	return tiles[id] if id != 0 else null


static func _path_code(path) -> int:
	return PATH_A if path == "A" else (PATH_B if path == "B" else PATH_OTHER)


func solid(px: int, py: int, path: String, oneway: bool = false) -> bool:
	return _solid(px, py, _path_code(path), oneway)


func _solid(px: int, py: int, pc: int, oneway: bool) -> bool:
	if px < 0 or px >= w * TILE:
		return true # level side walls
	if py < 0:
		return false
	var ty := py >> SH
	if ty >= h:
		return false
	var id := terrain[ty * w + (px >> SH)]
	if id == 0:
		return false
	var k := t_hit[id]
	if k == 0 or (k == 2 and not oneway):
		return false
	var tp := t_path[id]
	if tp != 0 and tp != pc:
		return false
	return ((t_mask[id * TILE + (py & MK)] >> (px & MK)) & 1) == 1


## Cast from (ox, oy) along (dx, dy), one of the four axis directions. Returns {i, t, x, y}: i is
## the index of the first solid pixel (0 = origin; negative when the origin is already inside
## solid), or null.
func cast(ox: float, oy: float, dx: int, dy: int, path: String, oneway: bool = false, limit: int = 48):
	var x := int(floor(ox))
	var y := int(floor(oy))
	var pc := _path_code(path)
	if oneway and _solid(x, y, pc, true) and not _solid(x, y, pc, false):
		oneway = false # inside a plank: ignore it
	if not _solid(x, y, pc, oneway):
		var wpx := w * TILE
		var i := 1
		while i <= limit:
			var qx := x + dx * i
			var qy := y + dy * i
			if qx < 0 or qx >= wpx:
				return {"i": i, "t": tile_at(qx, qy), "x": qx, "y": qy}
			var ty := qy >> SH
			var id := 0
			if qy >= 0 and ty < h:
				id = terrain[ty * w + (qx >> SH)]
			var k := t_hit[id] if id != 0 else 0
			if k == 0 or (k == 2 and not oneway) or (t_path[id] != 0 and t_path[id] != pc):
				# nothing in this tile can be hit: on to the next one
				if dx > 0:
					i += TILE - (qx & MK)
				elif dx < 0:
					i += (qx & MK) + 1
				elif dy > 0:
					i += TILE - (qy & MK)
				else:
					i += (qy & MK) + 1
				continue
			if ((t_mask[id * TILE + (qy & MK)] >> (qx & MK)) & 1) == 1:
				return {"i": i, "t": tiles[id], "x": qx, "y": qy}
			i += 1
		return null
	for j in range(1, TILE + 1):
		if not _solid(x - dx * j, y - dy * j, pc, oneway):
			return {"i": 1 - j, "t": tile_at(x - dx * (j - 1), y - dy * (j - 1)), "x": x - dx * (j - 1), "y": y - dy * (j - 1)}
	return {"i": -TILE, "t": tile_at(x, y), "x": x, "y": y}


## nearest surface under the two "foot" sensors for the given mode
func _feet(mode: int, oneway: bool):
	var d: Vector2i = DIRS[mode]
	var best = null
	for s in [-SENS, SENS]:
		var c = cast(p.x + d.y * s, p.y - d.x * s, d.x, d.y, p.path, oneway, int(R + 14.0 * S))
		if c != null and c.i - R >= -14.0 * S and (best == null or c.i < best.i):
			best = c
	return best


func _angle_from(hit: Dictionary, mode: int) -> float:
	var t = hit.t
	if t != null:
		var ang = t.get("ang")
		if ang != null and ang[mode] != null:
			return float(ang[mode])
	return mode * 90.0


func step(left: bool, right: bool, jump: bool, down: bool = false) -> void:
	if p.dead or p.won:
		return
	frame += 1
	if events.size() > 64:
		events.clear()
	p.hit_wall = false
	if p.lock > 0:
		p.lock -= 1
	var dir := 0
	if p.lock == 0:
		dir = (1 if right else 0) - (1 if left else 0)
	if dir != 0:
		p.face = dir
	var pressed: bool = jump and not p.jump_held
	p.jump_held = jump
	_down = down
	if p.grounded:
		_ground(dir, pressed)
	else:
		_air(dir, jump)
	if p.dead:
		return
	p.spin += (p.gsp if p.grounded else p.xsp) / R
	_paths()
	_objects(jump)
	if p.y > kill_y[clampi(int(p.x) >> SH, 0, w - 1)]:
		_die("fell")
	if p.x >= goal_x and not p.dead:
		p.won = true


func _ground(dir: int, jump_pressed: bool) -> void:
	var mode := mode_of(p.ang)
	# Spin dash: hold down while (nearly) stopped on level-ish ground to crouch, tap jump to rev
	# up, let go of down to launch the way you face.
	if p.crouch:
		if not _down or mode != 0:
			p.gsp = p.face * (DASH + minf(p.rev, REV_MAX) / 2.0)
			p.crouch = false
			p.rev = 0.0
			p.rolling = true
			events.append({"type": "dash", "x": p.x, "y": p.y + R})
		else:
			if jump_pressed:
				p.rev = minf(REV_MAX, p.rev + REV_STEP)
				events.append({"type": "rev", "x": p.x, "y": p.y + R})
			p.rev -= p.rev / 32.0
			p.spin += 0.3 + p.rev / (40.0 * S)
			dir = 0
			jump_pressed = false
	elif _down and mode == 0 and absf(p.gsp) < 1.0 * S:
		p.crouch = true
		p.rev = 0.0
		dir = 0
		jump_pressed = false
	var s := sin(deg_to_rad(p.ang))
	if mode != 0 or absf(p.gsp) > 0.05 * S or absf(s) > 0.3 or dir != 0:
		p.gsp -= (SLOPE_FLOOR if mode == 0 else SLOPE) * s
	if dir != 0 and p.gsp * dir < 0 and absf(p.gsp) > 4.0 * S and mode == 0: # for the skid sound
		if not p.skid:
			events.append({"type": "brake", "x": p.x, "y": p.y + R})
		p.skid = true
	else:
		p.skid = false
	if dir != 0:
		if p.gsp * dir < 0:
			p.gsp += dec * dir
			if p.gsp * dir > 0:
				p.gsp = 0.5 * S * dir
		elif mode == 0 and absf(p.gsp) < TOP: # no pushing on walls: loops need real speed
			p.gsp = dir * minf(TOP, absf(p.gsp) + ACC)
	elif p.lock == 0:
		p.gsp -= signf(p.gsp) * minf(absf(p.gsp), frc)
	p.gsp = clampf(p.gsp, -MAX_SPEED, MAX_SPEED)

	if jump_pressed: # jump along the surface normal
		var a := deg_to_rad(p.ang)
		p.xsp = p.gsp * cos(a) - JUMP * sin(a)
		p.ysp = -p.gsp * sin(a) - JUMP * cos(a)
		p.grounded = false
		p.jumping = true
		p.ang = 0.0
		events.append({"type": "jump", "x": p.x, "y": p.y})
		return
	var n := maxi(1, int(ceil(absf(p.gsp) / (3.0 * S))))
	_belt = 0.0
	for k in n:
		var a := deg_to_rad(p.ang)
		p.x += (p.gsp * cos(a)) / n
		p.y -= (p.gsp * sin(a)) / n
		mode = mode_of(p.ang)
		if mode == 0 and p.gsp != 0.0: # walls only matter while upright
			var sx := int(signf(p.gsp))
			var c = cast(p.x, p.y, sx, 0, p.path, false, int(R) + 1)
			if c != null and c.i < R:
				if c.t != null and c.t["kind"] == "hazard":
					_die("spikes")
					return
				p.x += sx * (c.i - R)
				p.gsp = 0.0
				p.hit_wall = true
		var hit = _feet(mode, mode == 0)
		if hit == null or hit.i - R > 14.0 * S:
			_leave()
			return
		var d: Vector2i = DIRS[mode]
		var adj: float = hit.i - R
		p.x += d.x * adj
		p.y += d.y * adj
		p.ang = _angle_from(hit, mode)
		if hit.t != null and hit.t["kind"] == "hazard":
			_die("spikes")
			return
		_belt = float(hit.t.get("belt", 0)) if hit.t != null and hit.t.get("belt") != null else 0.0
	if _belt != 0.0:
		p.x += _belt * 1.5 * S # conveyor carries you along
	if p.rolling and absf(p.gsp) < 1.5 * S: # a roll lasts until you slow right down
		p.rolling = false
	if mode_of(p.ang) != 0 and absf(p.gsp) < SLIP:
		_leave()
		p.lock = 30


func _leave() -> void:
	p.crouch = false
	p.rev = 0.0
	var a := deg_to_rad(p.ang)
	p.xsp = p.gsp * cos(a)
	p.ysp = -p.gsp * sin(a)
	p.grounded = false
	p.jumping = false
	p.ang = 0.0


func _land(hit: Dictionary, mode: int) -> void:
	p.ang = _angle_from(hit, mode)
	var a := deg_to_rad(p.ang)
	if absf(sin(a)) < 0.4 and mode == 0:
		p.gsp = p.xsp
	else:
		p.gsp = p.xsp * cos(a) - p.ysp * sin(a)
	if p.ysp > 3.0 * S:
		events.append({"type": "land", "x": p.x, "y": p.y + R})
	p.grounded = true
	p.jumping = false
	p.rolling = false


func _air(dir: int, jump_held: bool) -> void:
	p.ysp = minf(16.0 * S, p.ysp + GRAV)
	if p.jumping and not jump_held and p.ysp < -JUMP_CUT:
		p.ysp = -JUMP_CUT
	if dir != 0 and p.xsp * dir < TOP:
		p.xsp += AIR * dir
	var n := maxi(1, int(ceil(maxf(absf(p.xsp), absf(p.ysp)) / (3.0 * S))))
	for k in n:
		p.x += p.xsp / n
		p.y += p.ysp / n
		for sx in [-1, 1]:
			var c = cast(p.x, p.y, sx, 0, p.path, false, int(R) + 1)
			if c != null and c.i < R and c.i > -R:
				p.x += sx * (c.i - R)
				if p.xsp * sx > 0:
					p.xsp = 0.0
					p.hit_wall = true
		if p.ysp >= 0:
			var hit = _feet(0, true)
			if hit != null and hit.i - R <= 0:
				var plank: bool = hit.t != null and hit.t["kind"] == "oneway"
				if plank and hit.i - R < -(p.ysp / n) - 2.0 * S:
					continue # came from below/inside: fall through
				if hit.t != null and hit.t["kind"] == "hazard":
					_die("spikes")
					return
				p.y += hit.i - R
				_land(hit, 0)
				return
		else:
			var hit = _feet(2, false)
			if hit != null and hit.i - R < 0:
				p.y -= hit.i - R
				var a := _angle_from(hit, 2)
				if hit.t != null and hit.t.get("block") != null:
					_bump(hit)
					p.ysp = 0.0
				elif (a > 90 and a <= 135) or (a >= 225 and a < 270):
					_land(hit, 2) # re-attach to curved ceiling
					return
				else:
					p.ysp = 0.0


func _bump(hit: Dictionary) -> void:
	if frozen:
		return
	terrain_rev += 1
	var i: int = (int(hit.y) >> SH) * w + (int(hit.x) >> SH)
	var b = hit.t["block"]
	if b == "bonus":
		terrain[i] = int(names["used"])
		p.gems += 1
		events.append({"type": "bonus", "x": hit.x, "y": hit.y})
	elif b == "brick":
		terrain[i] = 0
		events.append({"type": "brick", "x": hit.x, "y": hit.y})


## Loop path switching. Each loop's lower-left quarter is only solid on path B and its
## lower-right quarter only on path A. Left of a loop you are on A (so you can run in through
## the ring and up the right side); crossing the top flips you to B so the left side catches
## you and the right side lets you out. Mirrored when coming from the right.
func _paths() -> void:
	for L in loops:
		if p.x < L.x - 24.0 * S or p.x > L.x + L.w + 24.0 * S or p.y < L.y - 8.0 * S or p.y > L.y + L.h + TILE:
			continue
		if p.x < L.x + 8.0 * S:
			p.path = "A"
		elif p.x > L.x + L.w - 8.0 * S:
			p.path = "B"
		elif p.y < L.cy:
			p.path = "B" if p.x < L.cx else "A"


func _objects(jump: bool) -> void:
	var H := TILE / 2.0
	if src != null and (p.x - OBJ_NEAR < win_lo or p.x + OBJ_NEAR > win_hi):
		_widen()
	var list: Array = objs
	if frozen:
		if near == null or absf(p.x - near_at) > NEAR_SLACK:
			_near_build()
		list = near
	for o in list:
		if not o.alive or absf(o.x - p.x) > 400.0 * S:
			continue
		var type: String = o.type
		if type == "flyer":
			o.y = o.y0 + roundf(sin((frame + o.x) / 22.0) * 0.9 * TILE)
		elif type == "vent": # steam vent: a spring that only fires part of the time
			var was: bool = o.on
			o.on = posmod(frame + int(o.get("phase", 0)), VENT_CYCLE) < VENT_ON
			if o.on and not was:
				events.append({"type": "vent", "x": o.x + H, "y": o.y})
			if o.on and absf(p.x - (o.x + H)) < R + 6.0 * S and p.y > o.y - 3 * TILE and p.y < o.y + TILE:
				p.ysp = -9.5 * S
				p.xsp = (p.gsp if p.grounded else p.xsp) * 0.2
				p.grounded = false
				p.jumping = false
				p.ang = 0.0
			continue
		elif type == "crusher": # press: stops short of the floor, so it only gets you if you jump
			var e0: float = o.ext
			o.ext = crusher_ext(frame + int(o.get("phase", 0))) * float(o.reach)
			if o.ext >= float(o.reach) and e0 < float(o.reach):
				events.append({"type": "slam", "x": o.x + TILE, "y": o.y + o.ext})
			if p.x + R > o.x and p.x - R < o.x + 2 * TILE and p.y - R < o.y + o.ext and p.y + R > o.y:
				_die("crushed")
			continue
		elif type == "checkpoint":
			if not o.on and absf(p.x - (o.x + H)) < R + 6.0 * S and absf(p.y - o.y) < 2 * TILE:
				o.on = true
				check = {"x": o.x + H, "y": o.y + TILE - R - 1}
				events.append({"type": "check", "x": o.x + H, "y": o.y})
			continue
		elif type == "walker":
			var f := -1 if o.vx < 0 else 1
			if solid(int(floor(o.x + H + f * 9.0 * S)), int(o.y + H), "A") or not solid(int(floor(o.x + H + f * H)), int(o.y) + TILE + 1, "A", true):
				o.vx = -o.vx
			else:
				o.x += o.vx
		var dx: float = p.x - (o.x + H)
		var dy: float = p.y - (o.y + H)
		if type == "goal" or absf(dx) > R + 6.0 * S or absf(dy) > R + 6.0 * S:
			continue
		if type == "gem":
			o.alive = false
			p.gems += 1
			events.append({"type": "gem", "x": o.x + H, "y": o.y + H})
		elif type == "spring" and dy < 2.0 * S: # springs send you up, not along
			var power = o.get("power")
			p.ysp = -(float(power) * S if power != null else SPRING)
			p.xsp = (p.gsp if p.grounded else p.xsp) * 0.2
			events.append({"type": "spring", "x": p.x, "y": p.y})
			p.grounded = false
			p.jumping = false
			p.ang = 0.0
			p.y -= 2.0 * S
		elif type == "booster" and p.grounded:
			var bd := float(o.get("dir", 1))
			if p.gsp * bd < BOOST:
				p.gsp = bd * BOOST
				events.append({"type": "boost", "x": p.x, "y": p.y})
		elif type == "walker" or type == "flyer":
			if p.rolling and absf(dx) < R + 4.0 * S and absf(dy) < R + 4.0 * S: # a roll destroys enemies from any side
				o.alive = false
				events.append({"type": "bop", "x": o.x + H, "y": o.y + H})
				if not p.grounded and p.ysp > 0:
					p.ysp = -JUMP if jump else -3.5 * S
			elif not p.grounded and p.ysp > 0 and dy < -R * 0.5:
				o.alive = false
				events.append({"type": "bop", "x": o.x + H, "y": o.y + H})
				p.ysp = -JUMP if jump else -3.5 * S
			elif absf(dx) < R + 4.0 * S and absf(dy) < R + 4.0 * S:
				_die("enemy")


func _die(why: String) -> void:
	p.dead = true
	p.why = why
