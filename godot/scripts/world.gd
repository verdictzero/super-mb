extends Node2D
## Draws the level: banded sky, parallax strips, set pieces, tiles, objects and particles.
## Everything is custom-drawn each frame from the simulation state (no TileMap), so animated
## tiles, presses and parallax all come from one place.

const TILE := 32
const COLUMNS := 32

var main: Node               # the Main node: holds sim, level, textures and tables
var view := Vector2(800, 450)
var cam := Vector2.ZERO
var look = null # debugging: a fixed camera position


func _process(_delta: float) -> void:
	queue_redraw()


func _tile(tex: Texture2D, id: int, pos: Vector2) -> void:
	if id == 0:
		return
	if main.in_room and main.cave_tex != null and (id == main.room_ids[0] or id == main.room_ids[1]): # cave rock
		draw_texture_rect_region(main.cave_tex, Rect2(pos, Vector2(TILE, TILE)), Rect2(0.0 if id == main.room_ids[0] else 32.0, 0, 32, 32))
		return
	if id == int(main.names.get("spikes", -1)) and _sega("spikes", pos.x + TILE / 2.0, pos.y + TILE, false, 1.0):
		return
	var art = main.tile_art.get(id)
	if art != null: # a 16 px cell of a pack sprite, at twice its size
		var r: Array = main.sega[art[0]]
		draw_texture_rect_region(r[4], Rect2(pos, Vector2(TILE, TILE)), Rect2(float(r[0]) + art[1], float(r[1]) + art[2], 16, 16))
		return
	var frames = main.tiles[id].get("frames")
	if frames != null:
		id += main.anim_tick % int(frames)
	draw_texture_rect_region(tex, Rect2(pos, Vector2(TILE, TILE)), Rect2(((id - 1) % COLUMNS) * TILE, ((id - 1) / COLUMNS) * TILE, TILE, TILE))


## A sprite from the optional pack, drawn at twice its size (its pixels then match the tile
## art's), centred on x with its bottom edge on y. Returns false when the pack is not there.
func _sega(sprite: String, x: float, bottom: float, flip: bool = false, zoom: float = 2.0, lift: float = 0.0) -> bool:
	var r = main.sega.get(sprite)
	if r == null:
		return false
	var w := float(r[2]) * zoom
	var h := float(r[3]) * zoom
	var dest := Rect2(roundf(x - w / 2.0), roundf(bottom - h - lift), w, h)
	if flip: # a negative width mirrors the sprite where it stands (the rectangle does not move)
		dest.size.x = -w
	var src := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	if r.size() > 5: # an enemy: its ink outline first
		for off in [Vector2(zoom, 0), Vector2(-zoom, 0), Vector2(0, zoom), Vector2(0, -zoom)]:
			draw_texture_rect_region(r[5], Rect2(dest.position + off, dest.size), src)
	draw_texture_rect_region(r[4], dest, src)
	return true


## a robot from the bots pack: [sprite, frames, game frames per frame, zoom]; they face left as drawn
func _bot(bot: Array, x: float, bottom: float, flip: bool, still: bool = false) -> bool:
	return _sega("bot_%s_%d" % [bot[0], 0 if still else (int(main.sim.frame) / int(bot[2])) % int(bot[1])], x, bottom, flip, float(bot[3]))


func _named(tex: Texture2D, tile_name: String, pos: Vector2) -> void:
	_tile(tex, int(main.names.get(tile_name, 0)), pos)


func _draw() -> void:
	if main == null or main.sim == null:
		return
	var sim: Sim = main.sim
	var level: Dictionary = main.level
	var theme: Dictionary = main.theme
	var p: Dictionary = sim.p
	var lw := int(level["width"])
	var lh := int(level["height"])
	var cam_left := 0.0 # in a boss fight the view stays in the arena too
	if main.boss != null and main.boss.awake and not main.in_room:
		cam_left = minf(float(main.boss.x0) - main.BOSS_R - 40.0, maxf(0.0, lw * TILE - view.x))
	cam.x += (clampf(p.x - view.x * 0.42, cam_left, maxf(cam_left, lw * TILE - view.x)) - cam.x) * 0.2
	cam.y += (clampf(p.y - view.y * 0.58, 0.0, maxf(0.0, lh * TILE - view.y)) - cam.y) * 0.22
	if look != null:
		cam = look
	var cx := roundf(cam.x)
	var cy := roundf(cam.y)
	var t: int = main.clock

	# sky: discrete colour bands
	var bands: Array = theme["sky"]
	var bh := ceilf(view.y / bands.size())
	for i in bands.size():
		draw_rect(Rect2(0, i * bh, view.x, bh), Color8(int(bands[i][0]), int(bands[i][1]), int(bands[i][2])))

	# parallax: the backdrop is pinned to the screen; over the whole level the horizon slides a fifth of the view
	var horizon := view.y * (0.62 - 0.2 * (cy / maxf(1.0, lh * TILE - view.y)))
	var bg: Dictionary = main.bg
	var bg_tex: Texture2D = main.bg_tex
	for l in bg["layers"]:
		var top := roundf(0.0 if l.get("pinTop", false) else horizon + float(l["y"]))
		var lw_px := float(l["w"])
		var lh_px := float(l["h"])
		var drift := float(l.get("drift", 0.0))
		if l.get("lineScroll", false): # each row scrolls a little faster than the one above
			var f0 := float(l["factor"])
			var f1 := float(l["factor2"])
			var r := 0.0
			while r < lh_px:
				_strip(bg_tex, l, r, 2.0, top + r, floorf(cx * (f0 + (f1 - f0) * r / lh_px)), lw_px)
				r += 2.0
		else:
			_strip(bg_tex, l, 0.0, lh_px, top, floorf(cx * float(l["factor"]) + t * drift), lw_px)
		if l.get("fillBelow") != null: # below the last strip: sink into darkness in bands
			var y0 := top + lh_px
			draw_rect(Rect2(0, y0, view.x, maxf(0.0, view.y - y0)), Color.html(theme["colors"]["bgNearD"]))
			for k in range(1, 6):
				draw_rect(Rect2(0, y0 + k * 26, view.x, 27), Color(0.04, 0.016, 0.12, 0.16 * k))
			draw_rect(Rect2(0, y0 + 156, view.x, maxf(0.0, view.y - y0 - 156)), Color.html(theme["colors"]["ink"]))

	# big set pieces, behind the terrain
	var props: Dictionary = main.props["props"]
	for q in level["props"]:
		var pr: Dictionary = props[q["name"]]
		var qx := float(q["x"])
		var pw := float(pr["w"])
		if qx + pw < cx or qx > cx + view.x:
			continue
		var frames := int(pr.get("frames", 1))
		var f := (int(t / 5.0 + qx) % frames) if frames > 1 else 0
		var bob := roundf(sin(t / 45.0 + qx) * TILE * 0.2) if pr.get("sky", false) else 0.0
		draw_texture_rect_region(main.props_tex, Rect2(qx - cx, float(q["y"]) - cy + bob, pw, float(pr["h"])), Rect2(float(pr["x"]) + f * float(pr.get("frameStep", 0)), float(pr["y"]), pw, float(pr["h"])))

	if main.in_room: # underground: a dark wall of stone behind everything, sliding at half speed
		draw_rect(Rect2(Vector2.ZERO, view), Color8(24, 14, 44))
		if main.cave_tex != null:
			var by := -fposmod(cy * 0.5, 128.0)
			while by < view.y:
				var bx := -fposmod(cx * 0.5, 128.0)
				while bx < view.x:
					draw_texture_rect_region(main.cave_tex, Rect2(bx, by, 128, 128), Rect2(64, 0, 64, 64))
					bx += 128.0
				by += 128.0
			for tx in range(int(cx / TILE) - 1, int((cx + view.x) / TILE) + 2): # stalactites and crystals
				if tx < 4 or tx > lw - 5:
					continue
				if posmod(tx * 37, 5) == 0 and tx > 8:
					draw_texture_rect_region(main.cave_tex, Rect2(tx * TILE - cx, main.room_top * TILE - cy, 32, 64), Rect2(128, 0, 32, 64))
				if posmod(tx * 53, 9) == 2 and sim.terrain[(main.room_floor - 1) * lw + tx] == 0:
					draw_texture_rect_region(main.cave_tex, Rect2(tx * TILE - cx, (main.room_floor - 1) * TILE - cy, 32, 32), Rect2(160, 0, 32, 32))

	# tiles
	var tex: Texture2D = main.tiles_tex
	var decor: PackedInt32Array = level["decor"]
	var x0 := int(floor(cx / TILE))
	var y0t := int(floor(cy / TILE))
	for ty in range(maxi(0, y0t), mini(lh, y0t + int(view.y / TILE) + 2)):
		for tx in range(maxi(0, x0), mini(lw, x0 + int(view.x / TILE) + 2)):
			var i := ty * lw + tx
			var pos := Vector2(tx * TILE - cx, ty * TILE - cy)
			_tile(tex, decor[i], pos)
			_tile(tex, sim.terrain[i], pos)

	# objects
	for o in sim.objs:
		if not o.alive:
			continue
		var pos := Vector2(roundf(o.x) - cx, roundf(o.y) - cy)
		if pos.x < -4 * TILE or pos.x > view.x + 4 * TILE:
			continue
		match ("hover" if o.get("air", false) else o.type): # a walker the level left in mid-air is drawn as a flyer
			"gem":
				_named(tex, "coin_%d" % main.coin_frame(o.x / TILE), pos) # spinning, each a little behind its neighbour
			"spring":
				var hi := float(o.get("power", 0)) > 10.0
				if _sega("spring_coil", pos.x + TILE / 2.0, pos.y + TILE):
					_sega("spring_cap_hi" if hi else "spring_cap", pos.x + TILE / 2.0, pos.y + TILE, false, 2.0, 16.0)
				else:
					_named(tex, "spring_hi" if hi else "spring", pos)
			"booster":
				_named(tex, "booster_l" if float(o.get("dir", 1)) < 0 else "booster_r", pos)
			"walker":
				var kind := int(o.get("look", int(o.y0 / TILE) % 3)) # which enemy this walker looks like, by the row it lives on
				var left := float(o.get("vx", 0.0)) < 0.0
				if kind == main.MECH_LOOK and o.has("ft") and _sega("bot_mech_%d" % ((2 + ((sim.frame >> 2) & 1)) if o.get("aim", false) else ((sim.frame >> 5) & 1)), pos.x + TILE / 2.0, pos.y + TILE, not left):
					pass # standing guard: arm down, or out to fire
				elif kind >= 3 and kind - 3 < main.WALK_BOTS.size() and _bot(main.WALK_BOTS[kind - 3], pos.x + TILE / 2.0, pos.y + TILE, not left, o.get("aim", false)): # stopped to fire: its legs are still
					pass
				elif kind == 1 and _sega("mantis_%d" % ((2 + ((sim.frame >> 2) & 1)) if o.get("hop", false) else (1 if int(o.get("mt", 0)) > main.MANTIS_WAIT - 10 else 0)), pos.x + TILE / 2.0, pos.y + TILE, not left):
					pass
				elif not _sega("walker_%d" % ((sim.frame >> 3) & 3), pos.x + TILE / 2.0, pos.y + TILE, left):
					_named(tex, "walker_%d" % ((sim.frame >> 3) & 1), pos)
			"flyer", "hover":
				var fly := int(o.get("look", int(o.y0 / TILE) % 2))
				if fly >= 2 and fly - 2 < main.FLY_BOTS.size() and _bot(main.FLY_BOTS[fly - 2], pos.x + TILE / 2.0, pos.y + TILE + 8.0, p.x > o.x + TILE / 2.0):
					pass
				elif fly == 0 and _sega("bubbles_4", pos.x + TILE / 2.0, pos.y + TILE + 14.0, p.x > o.x + TILE / 2.0): # the puffer, always bristling
					pass
				elif not _sega("flyer_%d" % ((sim.frame >> 2) & 3), pos.x + TILE / 2.0, pos.y + TILE + 8.0, p.x > o.x + TILE / 2.0):
					_named(tex, "flyer_%d" % ((sim.frame >> 2) & 1), pos)
			"checkpoint":
				_starpost(pos, o)
			"vent":
				_named(tex, "vent", pos)
				if o.on:
					for k in range(1, 4):
						_named(tex, "steam_%d" % ((k + (sim.frame >> 2)) % 3), pos + Vector2(0, -k * TILE + ((sim.frame * 3) % TILE) - TILE / 2.0))
			"crusher": # rod down from the ceiling, head at the end
				var ext := roundf(o.ext)
				var y := -float(TILE)
				while y < ext:
					_named(tex, "crusher_rod", pos + Vector2(TILE / 2.0, minf(y, ext - TILE)))
					y += TILE
				_named(tex, "crusher_head_0_0", pos + Vector2(0, ext - TILE))
				_named(tex, "crusher_head_1_0", pos + Vector2(TILE, ext - TILE))

	# particles
	for q in main.parts:
		var a := minf(1.0, (q.life / q.max_life) * 1.6)
		if q.has("sprite"):
			var done: float = 1.0 - q.life / q.max_life
			match q.sprite:
				"boom":
					var bf := mini(4, int(done * 5.0))
					_sega("boom_%d" % bf, q.x - cx, q.y - cy + float(main.sega["boom_%d" % bf][3]))
				"spark":
					_sega("spark_%d" % mini(3, int(done * 4.0)), q.x - cx, q.y - cy + 16.0)
				"pts":
					_sega("pts_100", q.x - cx, q.y - cy)
				"blast_m", "blast_b", "blast_h", "blast_g", "blast_G", "blast_f", "blast_fire": # an explosion: centred, or standing on the ground
					var n: int = main.BLAST_FRAMES[q.sprite]
					var at_frame := mini(n - 1, int(done * n))
					if q.sprite == "blast_fire": # flames loop until they go out
						at_frame = int((q.max_life - q.life) / 3.0) % n
					var frame := "%s_%d" % [q.sprite, at_frame]
					if main.sega.has(frame):
						var tall: float = float(main.sega[frame][3]) * q.size # every frame of one explosion is the same size
						_sega(frame, q.x - cx, q.y - cy + (0.0 if q.sprite in main.BLAST_GROUND else tall / 2.0), false, q.size)
		elif q.get("hat", false): # the boss's hat, sent spinning
			if main.hat_tex != null:
				var tw := float(main.hat_tex.get_width()) * 2.0
				var th := float(main.hat_tex.get_height()) * 2.0
				draw_set_transform(Vector2(q.x - cx, q.y - cy), q.rot, Vector2.ONE)
				draw_texture_rect(main.hat_tex, Rect2(-tw / 2.0, -th / 2.0, tw, th), false, Color(1, 1, 1, minf(1.0, a * 3.0)))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif q.has("scrap"): # a broken machine part, tumbling
			var sr = main.sega.get("scrap_%d" % q.scrap)
			if sr != null:
				var sw: float = float(sr[2]) * q.size
				var sh: float = float(sr[3]) * q.size
				draw_set_transform(Vector2(roundf(q.x - cx), roundf(q.y - cy)), snappedf(q.rot, PI / 8.0), Vector2.ONE)
				draw_texture_rect_region(sr[4], Rect2(-sw / 2.0, -sh / 2.0, sw, sh), Rect2(float(sr[0]), float(sr[1]), float(sr[2]), float(sr[3])),
					Color(1, 1, 1, 1.0 if q.life > 16.0 or int(q.life) % 4 < 2 else 0.0)) # it blinks out, as sprites do
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif q.get("debris", false): # a broken plate: dark edge, flat face, turning as it flies
			draw_set_transform(Vector2(q.x - cx, q.y - cy), q.rot, Vector2.ONE)
			draw_rect(Rect2(-q.size / 2.0 - 2.0, -q.size * 0.35 - 2.0, q.size + 4.0, q.size * 0.7 + 4.0), Color(0.08, 0.04, 0.18, minf(1.0, a * 3.0)))
			draw_rect(Rect2(-q.size / 2.0, -q.size * 0.35, q.size, q.size * 0.7), Color(q.color, minf(1.0, a * 3.0)))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif q.has("spin"): # confetti: a paper rectangle that turns and flips as it falls
			var cc: Color = q.color
			cc.a = a
			draw_set_transform(Vector2(q.x - cx, q.y - cy), q.turn, Vector2(1.0, cos(q.turn * 2.3)))
			draw_rect(Rect2(-q.size / 2.0, -q.size * 0.3, q.size, q.size * 0.6), cc)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif q.get("gem", false):
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			_named(tex, "coin_%d" % main.coin_frame(0.0, 2.0), Vector2(roundf(q.x) - cx - TILE / 2.0, roundf(q.y) - cy - TILE / 2.0))
		else:
			var c: Color = q.color
			c.a = a
			draw_rect(Rect2(roundf(q.x - q.size / 2.0) - cx, roundf(q.y - q.size / 2.0) - cy, q.size, q.size), c)


	if not main.in_room:
		for c in main.crawlers: # claw-bots on walls, bat-bots under ceilings; both are drawn that way up already
			if c.alive and absf(c.x - cx - view.x / 2.0) < view.x:
				var wall: bool = c.kind == "wall"
				var cr = main.sega.get("bot_clawbot_%d" % ((sim.frame / 6) % 4) if wall else "bot_batbot_%d" % ((sim.frame / 5) % 6))
				if cr != null:
					var cw: float = float(cr[2]) * 2.0
					var ch: float = float(cr[3]) * 2.0
					var at := Vector2(roundf(c.x - cx), roundf(c.y - cy))
					var dest := Rect2(at.x - cw / 2.0, at.y, cw, ch) # a bat-bot: its cups on the ceiling
					if wall: # a claw-bot: its back is on the wall and it points out into the air (it points left as drawn)
						dest = Rect2(at.x - cw, at.y - ch / 2.0, cw, ch) if c.side < 0.0 else Rect2(at.x, at.y - ch / 2.0, -cw, ch)
					elif c.dir > 0.0:
						dest = Rect2(at.x - cw / 2.0, at.y, -cw, ch)
					var csrc := Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3]))
					for off in [Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
						draw_texture_rect_region(cr[5], Rect2(dest.position + off, dest.size), csrc)
					draw_texture_rect_region(cr[4], dest, csrc)
	for q in main.shots: # a mech's plasma: a bright ball with a flickering halo
		var at := Vector2(roundf(q.x - cx), roundf(q.y - cy))
		draw_circle(at, 11.0, Color(0.08, 0.04, 0.18))
		draw_circle(at, 9.0, Color.html("#2a8cff") if (int(q.life) / 3) % 2 == 0 else Color.html("#ff4fd8"))
		draw_circle(at, 5.5, Color.html("#9ff4ff"))
		draw_circle(at + Vector2(-1.5, -1.5), 2.5, Color.WHITE)
	for q in main.drops: # coins knocked out of the player; they blink before they go
		if q.life > 70 or (int(q.life) / 3) % 2 == 0:
			var did := int(main.names.get("coin_%d" % main.coin_frame(q.life * 0.1, 3.0), 0))
			draw_texture_rect_region(main.tiles_tex, Rect2(q.x - cx - 16.0, q.y - cy - 16.0, 32, 32), Rect2(((did - 1) % 32) * 32, ((did - 1) / 32) * 32, 32, 32))
	if main.boss != null and not main.in_room:
		if main.boss.awake and int(main.boss.hp) > 0: # the gate that shuts the arena: a pillar of hazard-striped bars
			var gx: float = roundf(float(main.boss.x0) - main.BOSS_R - cx)
			var floor_y: float = roundf(float(main.boss.home.y) + main.BOSS_R - cy)
			var rise: float = minf(1.0, float(int(main.clock) - int(main.boss.get("shut", main.clock))) / 14.0)
			var gh: float = 9.0 * TILE * rise
			draw_rect(Rect2(gx - 16.0, floor_y - gh, 20.0, gh), Color(0.08, 0.04, 0.18))
			for k in int(gh / 16.0):
				draw_rect(Rect2(gx - 13.0, floor_y - (k + 1) * 16.0 + 2.0, 14.0, 12.0), Color.html("#ffd21e") if (k + int(main.clock) / 8) % 2 == 0 else Color.html("#3a3550"))
			draw_rect(Rect2(gx - 20.0, floor_y - gh - 8.0, 28.0, 10.0), Color(0.08, 0.04, 0.18))
			draw_rect(Rect2(gx - 17.0, floor_y - gh - 6.0, 22.0, 6.0), Color.html("#ff2a6a") if (int(main.clock) / 10) % 2 == 0 else Color.html("#ffd21e"))
		_boss(main.boss, cx, cy)
	if not main.in_room:
		for at in main.rings:
			_big_ring(at - Vector2(cx, cy))
	var ways: Array = [main.room_exit] if main.in_room else [] # pipes that lead somewhere: a bobbing arrow over each
	if not main.in_room:
		for w in main.warps:
			if not w.used:
				ways.append(Vector2((w.tx + 1) * TILE, w.ty * TILE))
	for at in ways:
		var a: Vector2 = at - Vector2(cx, cy) + Vector2(0, -22.0 + sin(t / 9.0) * 5.0)
		if a.x > -40.0 and a.x < view.x + 40.0:
			draw_colored_polygon(PackedVector2Array([a + Vector2(-14, -16), a + Vector2(14, -16), a + Vector2(0, 4)]), Color(0.08, 0.04, 0.18))
			draw_colored_polygon(PackedVector2Array([a + Vector2(-9, -13), a + Vector2(9, -13), a + Vector2(0, 0)]), Color.html("#ffd21e"))
	_water(cx, cy, theme["colors"])
	if p.dead:
		draw_rect(Rect2(0, view.y / 2.0 - TILE, view.x, 2 * TILE), Color(0.1, 0.09, 0.19, 0.55))
		_label("TRY AGAIN", view.x / 2.0, view.y / 2.0 + 12, 34, Color.WHITE, 1)
	if main.phase == "intro":
		_title_card(main.phase_t, level)
	elif main.phase == "tally":
		_tally(main.phase_t, level)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


## heavy slanted caps with a hard drop shadow; align 0 left, 1 centre, 2 right
func _label(text: String, x: float, y: float, size: int, color: Color, align: int = 0) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var off := Vector2(-w * 0.5 * align, 0)
	for pass_no in 2:
		var d := size * 0.07 if pass_no == 0 else 0.0
		draw_set_transform_matrix(Transform2D(Vector2(1, 0), Vector2(-0.22, 1), Vector2(x + d, y + d)))
		draw_string(font, off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.08, 0.04, 0.18) if pass_no == 0 else color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## band edge cut into teeth pointing along n
func _saw(a: Vector2, b: Vector2, tooth: float, n: Vector2, color: Color) -> void:
	var count := int(round(a.distance_to(b) / tooth))
	for i in count:
		var p0 := a.lerp(b, float(i) / count)
		var p1 := a.lerp(b, float(i + 1) / count)
		draw_colored_polygon(PackedVector2Array([p0, (p0 + p1) / 2.0 + n * tooth * 0.6, p1]), color)


## Title card: a neon cerulean field drops in, a neon pink band slides down the left, a neon green band slides in
## along the bottom, and the zone name, "ZONE" and the act number fly in; then it all leaves.
func _title_card(t: int, lvl: Dictionary) -> void:
	var a := _ease(t / float(main.INTRO_IN))
	var o := _ease((t - main.INTRO_HOLD) / float(main.INTRO_OUT - main.INTRO_HOLD))
	var k := a * (1.0 - o)
	var pink := Color.html("#ff2fb4") # neon pink
	var green := Color.html("#39ff5a") # neon green
	var field := Rect2(0, -view.y * o, view.x, view.y * (a if t < main.INTRO_HOLD else 1.0))
	draw_rect(field, Color.html("#12b8ff")) # neon cerulean
	# laid out from the edges of the view, so it fits landscape and portrait screens alike
	var band := clampf(view.x * 0.25, 90.0, 200.0)
	var bx := -(band + 30.0) * (1.0 - k)
	draw_rect(Rect2(bx, 0, band, view.y), pink)
	_saw(Vector2(bx + band, 0), Vector2(bx + band, view.y), 30, Vector2(1, 0), pink)
	var yx := view.x * (1.0 - k)
	draw_rect(Rect2(yx, view.y - 120, view.x, 120), green) # solid bar along the bottom
	var zone := String(lvl.get("name", "")).to_upper()
	var room := view.x - band - 70.0 # the zone name shrinks to fit narrow screens
	var zsize := mini(60, int(60.0 * room / maxf(1.0, ThemeDB.fallback_font.get_string_size(zone, HORIZONTAL_ALIGNMENT_LEFT, -1, 60).x)))
	var zy := (view.y - 120.0) * 0.6
	_label(zone, view.x - 30 + 700.0 * (1.0 - _ease((t - 6) / float(main.INTRO_IN)) * (1.0 - o)), zy, zsize, Color.WHITE, 2)
	_label("ZONE", view.x - 30 + 700.0 * (1.0 - _ease((t - 14) / float(main.INTRO_IN)) * (1.0 - o)), zy + zsize * 0.6 + 26.0, 46, Color.WHITE, 2)
	var brief := "RAISE %s IN %d:%02d" % [main.money(main.goal()), main.time_limit() / 3600, (main.time_limit() / 60) % 60]
	_label(brief, view.x - 30 + 700.0 * (1.0 - _ease((t - 22) / float(main.INTRO_IN)) * (1.0 - o)), zy + zsize * 0.6 + 66.0, 26, Color.html("#ffd21e"), 2)
	var ay := view.y - 60.0 + 200.0 * (1.0 - _ease((t - 20) / float(main.INTRO_IN)) * (1.0 - o))
	var ax := view.x - 90.0 # act badge, bottom right
	draw_circle(Vector2(ax + 4, ay + 4), 50, Color(0.08, 0.04, 0.18))
	draw_circle(Vector2(ax, ay), 50, pink)
	_label("ACT", ax, ay - 14, 20, green, 1)
	_label(str(int(lvl.get("act", 1))), ax, ay + 34, 50, Color.WHITE, 1)


## Checkpoint: a striped post with a lamp on top. The lamp is blue until the player passes; then
## it swings round the top of the post a few times and settles, flashing red and gold.
func _starpost(pos: Vector2, o: Dictionary) -> void:
	var ink := Color(0.08, 0.04, 0.18)
	var base := pos + Vector2(TILE / 2.0, TILE)
	var top := base - Vector2(0, 62.0)
	draw_rect(Rect2(base.x - 12, base.y - 8, 24, 8), ink)
	draw_rect(Rect2(base.x - 10, base.y - 7, 20, 5), Color.html("#9ab0f0"))
	draw_rect(Rect2(base.x - 5, top.y, 10, 56), ink)
	for k in 7: # barber-pole stripes
		draw_rect(Rect2(base.x - 3, top.y + k * 8.0, 6, 8), Color.html("#ffd21e") if k % 2 == 0 else Color.html("#f0f6ff"))
	var lamp := top - Vector2(0, 10.0)
	var lit: bool = o.on
	var since := int(main.clock) - int(main.check_at.get(int(o.x) + TILE / 2, -9999))
	if lit and since < 54: # just lit: the lamp whirls round the top of the post
		lamp = top + Vector2(0, -10.0).rotated(since / 54.0 * TAU * 3.0) * (1.0 + 0.6 * sin(since / 54.0 * PI))
	var c := Color.html("#12b8ff")
	if lit:
		c = Color.html("#ff2a6a") if (int(main.clock) / 8) % 2 == 0 else Color.html("#ffd21e")
	draw_circle(lamp, 13.0, ink)
	draw_circle(lamp, 10.5, c)
	draw_circle(lamp + Vector2(-3.5, -3.5), 3.5, Color(1, 1, 1, 0.85))
	var star := PackedVector2Array()
	for k in 10:
		star.append(lamp + Vector2(0, -(6.0 if k % 2 == 0 else 2.6)).rotated(k * TAU / 10.0))
	draw_colored_polygon(star, Color.WHITE if lit else Color(1, 1, 1, 0.75))


## The boss: a riveted steel ball with a hazard-striped rim that turns as it rolls, half hidden
## up inside the red hat.
func _boss(b: Dictionary, cx: float, cy: float) -> void:
	var r: float = main.BOSS_R
	var at := Vector2(b.x - cx, b.y - cy)
	if at.x < -r * 2.5 or at.x > view.x + r * 2.5:
		return
	var ink := Color(0.08, 0.04, 0.18)
	var t: float = main.clock
	var white := 0.0 # dying: it shakes harder and burns white, then is gone (the debris is particles)
	if int(b.hp) <= 0:
		if int(b.dead_t) >= main.BOSS_BLOW:
			return
		white = float(b.dead_t) / main.BOSS_BLOW
		at += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * (3.0 + white * 7.0)
	draw_set_transform(at + Vector2(0, r - 4.0), 0.0, Vector2(1.0, 0.16))
	draw_circle(Vector2.ZERO, r * 0.95, Color(0, 0, 0, 0.3) if b.grounded else Color(0, 0, 0, 0.0))
	draw_set_transform(at, float(b.ang), Vector2.ONE)
	draw_circle(Vector2.ZERO, r, ink)
	draw_circle(Vector2.ZERO, r - 4.0, Color.html("#5d668f"))
	for k in 16: # hazard stripes round the rim
		draw_arc(Vector2.ZERO, r - 11.0, k * TAU / 16.0, (k + 1) * TAU / 16.0, 6, Color.html("#ffd21e") if k % 2 == 0 else ink, 12.0)
	draw_circle(Vector2.ZERO, r - 19.0, ink)
	draw_circle(Vector2.ZERO, r - 22.0, Color.html("#8a94b8"))
	for k in 2: # plate seams
		var d := Vector2(r - 22.0, 0).rotated(k * PI / 2.0)
		draw_line(-d, d, ink, 4.0)
	draw_arc(Vector2.ZERO, r * 0.45, 0.0, TAU, 40, ink, 4.0)
	for k in 8: # rivets
		var rv := Vector2(r * 0.63, 0).rotated(k * TAU / 8.0 + 0.39)
		draw_circle(rv, 6.0, ink)
		draw_circle(rv + Vector2(-1, -1), 3.5, Color.html("#c8d0f0"))
	draw_circle(Vector2.ZERO, r * 0.16, ink)
	draw_circle(Vector2.ZERO, r * 0.1, Color.html("#c8d0f0"))
	draw_set_transform(at, 0.0, Vector2.ONE)
	draw_arc(Vector2.ZERO, r - 30.0, -2.6, -1.7, 16, Color(1, 1, 1, 0.55), 6.0) # glint: does not turn
	if int(b.hp) <= 2 and main.sega.has("blast_fire_0"): # badly hurt: it is on fire
		for k in 3:
			var lick := Vector2(r * 0.75, 0).rotated(k * 2.1 - 2.6)
			_sega("blast_fire_%d" % ((int(t) / 3 + k * 4) % 12), lick.x, lick.y, false, 3.0)
	if int(b.flash) > 0 and (int(b.flash) / 3) % 2 == 0 and white == 0.0: # hit: it flashes white
		draw_circle(Vector2.ZERO, r, Color(1, 1, 1, 0.7))
	if white > 0.0:
		draw_circle(Vector2.ZERO, r, Color(1, 1, 1, minf(1.0, white * 1.15) if (int(b.dead_t) / 2) % 2 == 0 else white * 0.7))
	# the hat, drawn over the ball and pulled well down, so the ball sits up inside it
	if main.hat_tex != null:
		var hw := float(main.hat_tex.get_width()) * 2.0
		var hh := float(main.hat_tex.get_height()) * 2.0
		draw_set_transform(at + Vector2(0, -r * 0.2), sin(t / 11.0) * 0.06 + float(b.vx) * 0.012, Vector2(-1.0 if float(b.vx) < 0.0 else 1.0, 1.0)) # the brim leads
		draw_texture_rect(main.hat_tex, Rect2(-hw / 2.0, -hh, hw, hh), false, Color(1.0 + white * 9.0, 1.0 + white * 9.0, 1.0 + white * 9.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if b.awake and int(b.hp) > 0: # its health, along the bottom of the screen
		var font := ThemeDB.fallback_font
		var by := view.y - (64.0 if view.y > view.x else 34.0)
		var left: float = view.x / 2.0 - main.BOSS_HP * 17.0
		draw_string_outline(font, Vector2(left, by - 8.0), "THE RED HAT", HORIZONTAL_ALIGNMENT_LEFT, -1, 14 if view.y > view.x else 18, 6, ink)
		draw_string(font, Vector2(left, by - 8.0), "THE RED HAT", HORIZONTAL_ALIGNMENT_LEFT, -1, 14 if view.y > view.x else 18, Color.html("#ff2a6a"))
		for k in main.BOSS_HP:
			draw_rect(Rect2(left + k * 34.0, by, 30, 14), ink)
			draw_rect(Rect2(left + k * 34.0 + 3.0, by + 3.0, 24, 8), Color.html("#ff2a6a") if k < int(b.hp) else Color(1, 1, 1, 0.15))


## The giant ring: a thick gold hoop turning on its upright axis, with a slow bob and glints.
func _big_ring(at: Vector2) -> void:
	if at.x < -120.0 or at.x > view.x + 120.0 or at.y < -120.0 or at.y > view.y + 120.0:
		return
	var t: float = main.clock
	var c := at + Vector2(0, sin(t / 26.0) * 5.0)
	var turn := cos(t / 21.0)
	var w := maxf(0.16, absf(turn))
	draw_set_transform(c, 0.0, Vector2(w, 1.0))
	draw_arc(Vector2.ZERO, 46.0, 0.0, TAU, 48, Color(0.08, 0.04, 0.18), 22.0)
	draw_arc(Vector2.ZERO, 46.0, 0.0, TAU, 48, Color.html("#d85a00"), 16.0)
	draw_arc(Vector2.ZERO, 47.0, 0.0, TAU, 48, Color.html("#ffb400"), 10.0)
	draw_arc(Vector2.ZERO, 49.0, PI * 0.95, PI * 1.75, 20, Color.html("#fff27a"), 5.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for k in 4: # glints circling it
		var a := t / 17.0 + k * TAU / 4.0
		var g := c + Vector2(cos(a) * 62.0 * w, sin(a) * 62.0)
		var s := 3.0 + 2.5 * sin(t / 6.0 + k)
		draw_rect(Rect2(g.x - s, g.y - 1, s * 2, 2), Color.WHITE)
		draw_rect(Rect2(g.x - 1, g.y - s, 2, s * 2), Color.WHITE)


## Water along the bottom of the level: a see-through body with a rolling surface, drawn over
## the scenery so whatever is down there looks submerged.
func _water(cx: float, cy: float, colors: Dictionary) -> void:
	var top: float = main.water_y - cy
	if top > view.y + 12.0:
		return
	var t: float = main.clock
	var body := Color.html(colors["bgWater"])
	var deep := Color.html(colors["bgWaterD"])
	var light := Color.html(colors["bgWaterL"])
	var crest := PackedVector2Array()
	var x := -8.0
	while x <= view.x + 8.0:
		var wx := x + cx
		crest.append(Vector2(x, top + sin(wx / 46.0 + t / 22.0) * 5.0 + sin(wx / 19.0 - t / 13.0) * 2.5))
		x += 8.0
	var shape := crest.duplicate()
	shape.append(Vector2(view.x + 8.0, view.y + 4.0))
	shape.append(Vector2(-8.0, view.y + 4.0))
	draw_colored_polygon(shape, Color(body, 0.58))
	draw_rect(Rect2(0, top + 44.0, view.x, maxf(0.0, view.y - top - 44.0)), Color(deep, 0.38)) # darker further down
	for band in 3: # light rippling under the surface
		var by := top + 14.0 + band * 13.0
		var bx := -fposmod(cx * (0.9 - band * 0.2) + t * (0.6 + band * 0.3), 96.0)
		while bx < view.x:
			draw_rect(Rect2(bx + band * 31.0, by + sin((bx + cx) / 40.0 + t / 18.0) * 2.0, 34.0 - band * 8.0, 2.0), Color(light, 0.35 - band * 0.08))
			bx += 96.0
	draw_polyline(crest, Color(light, 0.95), 3.0)
	var foam := PackedVector2Array()
	for pt in crest:
		foam.append(pt + Vector2(0, -2.0))
	draw_polyline(foam, Color(1, 1, 1, 0.7), 1.5)


## Score tally: heading and rows slide in, then the bonuses drain into the total.
func _tally(t: int, lvl: Dictionary) -> void:
	var y: Dictionary = main.tally
	var yellow := Color.html("#ffd21e")
	var hx := (1.0 - _ease(t / 24.0)) * view.x
	var oy := (view.y - 450.0) / 2.0 # centred on tall portrait screens
	draw_rect(Rect2(0, 70 + oy, view.x, 350), Color(0.08, 0.04, 0.18, 0.5 * _ease(t / 24.0)))
	_label("YOU", view.x / 2.0 - 150 - hx, 118 + oy, 40, yellow, 1)
	_label("GOT THROUGH", view.x / 2.0 + 60 + hx, 118 + oy, 40, Color.WHITE, 1)
	_label("%s ZONE  ACT %d" % [String(lvl.get("name", "")).to_upper(), int(lvl.get("act", 1))], view.x / 2.0 - hx, 164 + oy, 30 if view.x > 640 else 24, Color.WHITE, 1)
	var rows := [["TIME BONUS", y.time], ["FUNDING BONUS", y.gems], ["SCORE", y.total], ["TOTAL FUNDING", main.funding + int(main.sim.p.gems)]]
	for i in rows.size():
		var yy := 226.0 + oy + i * 46 + (12 if i >= 2 else 0)
		var dx := (1.0 - _ease((t - 30 - i * 10) / 22.0)) * view.x
		var half := minf(200.0, view.x / 2.0 - 30.0)
		_label(rows[i][0], view.x / 2.0 - half - dx, yy, 30 if view.x > 640 else 26, Color.html("#39ff5a") if i == 3 else yellow)
		_label(main.money(int(rows[i][1])) if i == 3 else str(int(rows[i][1])), view.x / 2.0 + half + dx, yy, 30, Color.WHITE, 2)


## one horizontal strip of a parallax layer, tiled across the view
func _strip(tex: Texture2D, l: Dictionary, src_y: float, rows: float, dest_y: float, off: float, lw_px: float) -> void:
	if dest_y >= view.y or dest_y + rows <= 0.0:
		return
	var src := Rect2(0, float(l["srcY"]) + src_y, lw_px, rows)
	if l.get("once", false):
		draw_texture_rect_region(tex, Rect2(-off, dest_y, lw_px, rows), src)
		return
	var x := -fposmod(off, lw_px)
	while x < view.x:
		draw_texture_rect_region(tex, Rect2(x, dest_y, lw_px, rows), src)
		x += lw_px
