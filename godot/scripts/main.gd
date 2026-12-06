extends Node2D
## Super MB in Godot 4: loads the baked tileset, backdrops, set pieces and levels from
## res://assets, runs the ported simulation at 60 ticks a second, and shows the result either
## directly or through the four-pass CRT shader.
##
## Keys: arrows / A D to run, Space / Up / Z to jump, R restart, N / P next / previous level,
## B bot auto-play, C CRT on/off, G degauss, M phosphor mask type.
## Controller: d-pad or left stick to run, A / B to jump, Start retry, L1 / R1 previous / next level,
## X bot, Y CRT, Select mask type. Touch screens get on-screen controls (touch_ui.gd).

var view := Vector2(800, 450)      # logical view in art pixels: 450 tall, width follows the screen's shape
const K := 2                      # the game viewport renders at K times that, so the photo stays sharp
const TILE := 32.0

var tiles: Array = []
var names: Dictionary = {}
var themes: Dictionary = {}
var backgrounds: Dictionary = {}
var props: Dictionary = {}
var level_index: Array = []
var level_no := 0
var level: Dictionary = {}
var theme: Dictionary = {}
var bg: Dictionary = {}
var tiles_tex: Texture2D
var bg_tex: Texture2D
var props_tex: Texture2D

var sim: Sim
var bot: BotRunner = null    # the bot thinks on its own thread, ahead of the game
var _old_bots: Array = []    # runners told to stop, waiting for their threads to end
var use_bot := false
var clock := 0
var anim_tick := 0
var wait := 0
# act flow: title card -> play -> score tally
const INTRO_IN := 26
const INTRO_HOLD := 112
const INTRO_OUT := 142
var phase := "intro"
var phase_t := 0
var score := 0
var funding := 0 # coins banked from the acts already finished; this act's are in sim.p.gems
var fund_hud: Control
# optional sprite pack (godot/assets/sega): when it is there, its enemies, springs, spikes,
# explosion, sparkle and lettering replace the game's own art for those things
# music (godot/assets/music): two tracks per zone for acts 1 and 2, a boss track for each act 3
const MUSIC := {
	"meadow": ["meadow_1", "meadow_2"], "cavern": ["chem_plant_2", "speedway_2"], "dusk": ["speedway_1", "speedway_2"],
	"factory": ["chem_plant_1", "chem_plant_2"], "frost": ["meadow_3", "meadow_4"], "sky": ["meadow_4", "speedway_1"],
	"ruins": ["meadow_3", "chem_plant_1"],
}
const BOSS_MUSIC := ["boss_1", "boss_2", "boss_3"]
const TITLE_MUSIC := "title"
var music: AudioStreamPlayer
var music_track := ""
# Every pack sprite outside KEEP is redrawn in the zone's own 18 colours with the game's ink
# outline (_match_sprite), and drawn at two screen pixels to the pixel: that is what makes art
# from different games sit together.
# Optional sprite packs (godot/assets/sega and godot/assets/smw): when one is there, its sprites
# replace the game's own art for those things. sega maps a sprite name to [x, y, w, h, texture].
const PACKS := ["sega", "smw", "mgz", "blast", "debris", "bots"]
# The robots of the bots pack, as further looks for the two kinds of enemy (looks 0-2 of a walker
# and 0-1 of a flyer are the older ones): [sprite, frames, frames of game time per frame, zoom].
# They come in over the zones, in this order: two more walkers and one more flyer each zone.
const WALK_BOTS := [["helmet", 4, 7, 2.0], ["turtle", 6, 6, 2.0], ["gunner", 4, 8, 2.0], ["shell", 4, 14, 2.0], ["tank", 2, 6, 2.0],
	["drilltank", 2, 4, 2.0], ["mech", 4, 12, 2.0]]
const FLY_BOTS := [["dragonfly", 4, 2, 2.0], ["saucer", 4, 4, 2.0]] # the bat-bot and the claw-bot are crawlers, below
const SCRAPS := 64 # broken machine parts in the debris pack: scrap_0 .. scrap_63
const BLAST_FRAMES := {"blast_m": 24, "blast_b": 24, "blast_h": 23, "blast_g": 21, "blast_G": 24, "blast_f": 24, "blast_fire": 12}
const BLAST_GROUND := ["blast_h", "blast_g", "blast_G", "blast_fire"] # these stand on the ground; the rest are centred # explosion animations in the blast pack
var sega := {}
var tile_art := {} # tile id -> [sprite name, x, y]: tiles drawn from a 16 px cell of a pack sprite
var pack_images := {} # pack name -> [Image, frames]: the art as supplied, before colour matching
var pack_cache := {}  # theme name -> the sega table recoloured for that theme
# Colour matching: every pack sprite is redrawn in the current zone's palette. Tiles follow a
# light-to-dark ramp of palette slots (so pipes take the zone's pipe colours, and so on); other
# sprites take the nearest of the palette's sprite colours; lettering is left as it is.
const RAMPS := {
	"pipe_": ["ink", "pipeD", "pipe", "pipeL", "white"],
	"q_block": ["ink", "goldD", "gold", "goldL", "white"], "turn_block": ["ink", "goldD", "gold", "goldL", "white"],
	"used_block": ["ink", "brickD", "brick", "brickL"], "log": ["ink", "woodD", "wood", "woodL"],
	"spikes": ["steelD", "steel", "steelL", "white"],
}
const KEEP := ["game_over", "time_over", "pts_", "blast_"]
const SPRITE_SLOTS := ["ink", "white", "goldD", "gold", "goldL", "redD", "red", "steelD", "steel", "steelL", "foeD", "foe", "foeL", "yellow", "orange", "heroD", "hero", "heroL"]
# a run: every act has a clock and a funding goal, and the whole run is capped (RUN_CAP frames)
const RUN_CAP := 600 * 60
var run_time := 0          # frames played this run, across acts
var run_clean := true      # false once the bot, a level skip or a debug key was used: not ranked
var scores := Scores.new()
var board_view: Node2D
var over_reason := ""
var final_funding := 0
var final_frames := 0
var new_rank := -1
var entry := [0, 0, 0]     # initials being entered, as letter numbers
var entry_pos := 0
var _held := [false, false, false, false]
var _repeat := 0
var play_time := 0
var tally := {}
var skip := false          # set by any key, button or tap during the tally
var parts: Array = []
var morph := {"v": 0.0, "vel": 0.0, "axis": 0.0, "lean": 0.0, "lag": 0.0, "was_jumping": false, "was_grounded": true}

var world: Node2D
var player_view: Node2D
var game_vp: SubViewport
var plain_view: TextureRect
var crt_view: ColorRect
var crt_on := true
var crt_frame := 0.0
var degauss := 0.0
var mask_type := 0
var mat_signal: ShaderMaterial
var mat_phosphor: ShaderMaterial
var mat_tube: ShaderMaterial
var touch: Node2D
var title_view: Node2D
var sfx: Node
var _was_dead := false
# Getting hurt: an enemy or spikes knock all the act's funding out of the player instead of
# killing, as long as there is some to lose. The coins scatter and can be picked up again for a
# few seconds; the player flickers and cannot be hurt meanwhile. With nothing to lose, it's a life.
const DROP_MAX := 24
var invuln := 0
var drops: Array = [] # scattered coins: {x, y, vx, vy, life, floor}
const LIVES := 3
var lives := LIVES # for the whole run; the last one lost ends it
# the giant ring: one per act, floating where a coin is on a high route past the middle of the
# level; touching it starts the bonus stage (bonus.gd). null when the act has none.
var console: Node2D
# The boss of every act 3: a mechanical ball tucked up inside a big red hat.
# It rolls up and down the last stretch before the flag, and the flag does not count until it
# is beaten: roll or spin dash into it, land on it from above, or hit it at speed.
const BOSS_R := 2.6 * Sim.R # the ball; with the hat over it the boss stands about four players tall and wide
const BOSS_HP := 6
const BOSS_BLOW := 96  # frames of explosions, whitening, before it blows apart
const BOSS_END := 210 # frames from the last hit to the act being won
const ARENA := 30   # tiles of flat ground the boss is fought on
var boss = null # {x, y, vx, vy, hp, flash, ang, x0, x1, home, goal, awake, dead_t, grounded}, or null
var hat_tex: Texture2D
# the enemy gallery (console: /level gallery): an endless flat run with every kind of enemy in
# turn, where nothing can hurt the player. GALLERY lists them: object type, and which look.
const GALLERY := [["walker", 0], ["walker", 1], ["slab", 0], ["flyer", 0], ["flyer", 1], ["walker", 3], ["walker", 4], ["flyer", 2],
	["walker", 5], ["walker", 6], ["flyer", 3], ["walker", 7], ["walker", 8], ["walker", 9]]
const GALLERY_GAP := 8 # tiles between one enemy and the next
var gallery := false
# the mech (walker look 9) stands where it is, faces the player, and shoots
const MECH_LOOK := 9
const MECH_CYCLE := 130 # frames from one shot to the next
const MECH_AIM := 26 # of those, the frames it has its arm out: it fires halfway through
const MECH_SEES := 15 # tiles
const SHOT_SPEED := 5.0
var shots: Array = [] # its shots: {x, y, vx, life}
# every walker that shoots, by look: [stands still, frames from shot to shot, frames stopped to
# fire, muzzle: pixels ahead of its middle, pixels above its feet]. The gunner and the tank walk,
# and stop to fire at a player in front of them.
const SHOOTERS := {9: [true, 130, 26, 66.0, 36.0], 5: [false, 150, 26, 46.0, 62.0], 7: [false, 170, 26, 38.0, 26.0]}
# walkers by look, in the order the zones bring them in (look 2, the spiker, is gone)
const INKED := ["walker_", "flyer_", "mantis_", "bubbles_", "bot_"] # enemy sprites: drawn with an ink outline
const WALK_ORDER := [0, 1, 3, 4, 5, 6, 7, 8, 9]
# crawlers: claw-bots that cling to vertical faces and go up and down them, and bat-bots that
# walk along ceilings, hanging by their cups. They are not the sim's: main moves them and tests the touch.
# {kind: "wall"|"ceil", x, y: where its feet are, a, b: the ends of its beat, dir, side, alive}
const CRAWL_SPEED := 0.8
var crawlers: Array = []
# the mantis (walker look 1) does not walk: it sits still, springs to a new spot, and sits again
const MANTIS_WAIT := 80 # frames it sits
const MANTIS_HOP := 30 # frames in the air
const MANTIS_REACH := 3 # tiles it covers
const MANTIS_RISE := 2.3 # tiles high
var god := false # debug console: nothing hurts or kills, short of falling off the level
var rings: Array = [] # where this act's unused giant rings float (Vector2)
# Pipe rooms: every other pipe in an act leads down (stand on it and press down) to a separate
# underground room full of coins, with a pipe at the far end that leads back up.
var warps: Array = [] # {tx, ty, used}: the tile of each such pipe's top-left corner
var in_room := false
var outer := {}       # the act's own sim, level, water line and camera while in a room
var room_exit := Vector2.ZERO # top centre of the room's way out, in pixels
var room_top := 0     # first open row under the room's ceiling
var room_floor := 0   # the row of the room's floor
var room_ids: Array = [-1, -1] # the tiles drawn as cave rock and cave floor
var cave_tex: Texture2D
const RAM := 4.5 * Sim.S # hit an enemy at least this fast and it is the enemy that goes
var bonus: Node2D
var bonus_ring = null # where the ring that led to the special stage was: the player comes back there
var check_at := {} # checkpoint x -> clock when it was lit, for its spin
var water_y := 0.0 # world y of the water's surface: a little below the level's lowest floor
var _last_y := 0.0
const CONFETTI := ["ff2fb4", "39ff5a", "12b8ff", "ffd21e", "ffffff", "ff8a1a", "b050f0"]
var _was_won := false
# which sound each simulation event plays (see assets/sfx/SOURCE.txt for what each file is)
const EVENT_SOUNDS := {
	"jump": "jump", "gem": "ring", "spring": "spring", "boost": "speed_chute", "dash": "speed_chute",
	"bop": "badnik_destroyed", "bonus": "gem_block", "brick": "collapse", "check": "checkpoint",
	"brake": "brake", "vent": "flamethrower", "slam": "slam",
}


static func read_json(path: String):
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _ready() -> void:
	var tileset: Dictionary = read_json("res://assets/tileset.json")
	tiles = tileset["tiles"]
	names = tileset["names"]
	themes = read_json("res://assets/themes.json")
	backgrounds = read_json("res://assets/backgrounds.json")
	props = read_json("res://assets/props.json")
	level_index = read_json("res://assets/levels/index.json")
	_read_display_settings()
	_build_nodes()
	_apply_layout()
	get_viewport().size_changed.connect(_apply_layout)
	scores.load_file()
	music = AudioStreamPlayer.new()
	music.volume_db = -7.0
	add_child(music)
	for pack in PACKS:
		var base := "res://assets/%s/sprites" % pack
		if ResourceLoader.exists(base + ".png") and FileAccess.file_exists(base + ".json"):
			var img: Image = (load(base + ".png") as Texture2D).get_image()
			img.convert(Image.FORMAT_RGBA8)
			pack_images[pack] = [img, read_json(base + ".json")]
	load_level(0)
	phase = "title" # the title screen; it comes back after every run
	play_music(TITLE_MUSIC)


func _build_nodes() -> void:
	# the game itself, rendered off-screen
	game_vp = SubViewport.new()
	game_vp.size = Vector2i(view * K)
	game_vp.disable_3d = true
	game_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(game_vp)
	var root := Node2D.new()
	root.scale = Vector2(K, K)
	game_vp.add_child(root)
	world = Node2D.new()
	world.set_script(load("res://scripts/world.gd"))
	world.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	world.main = self
	world.view = view
	root.add_child(world)
	player_view = Node2D.new()
	player_view.set_script(load("res://scripts/player_view.gd"))
	player_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	player_view.main = self
	player_view.head = load("res://assets/hero-head.png")
	root.add_child(player_view)
	title_view = Node2D.new()
	title_view.set_script(load("res://scripts/title_view.gd"))
	title_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	title_view.main = self
	title_view.logo = load("res://assets/logo.png")
	root.add_child(title_view)
	fund_hud = Control.new() # funding counters and the act clock; inside the game picture, so the CRT filter covers them
	fund_hud.position = Vector2(18, 14)
	fund_hud.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	fund_hud.draw.connect(_draw_funding)
	root.add_child(fund_hud)
	console = Node2D.new()
	console.set_script(load("res://scripts/console.gd"))
	console.main = self
	console.z_index = 100
	console.visible = false
	root.add_child(console)
	bonus = Node2D.new()
	bonus.set_script(load("res://scripts/bonus.gd"))
	bonus.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bonus.main = self
	root.add_child(bonus)
	board_view = Node2D.new()
	board_view.set_script(load("res://scripts/board_view.gd"))
	board_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	board_view.main = self
	root.add_child(board_view)

	# CRT passes: signal -> phosphor (feeds back on itself) -> blur H -> blur V -> tube on screen
	# (sizes are set by _apply_layout, which runs again whenever the screen changes shape)
	var sig := _pass(1.0, "res://shaders/crt_signal.gdshader", false)
	mat_signal = sig[1]
	mat_signal.set_shader_parameter("u_src", game_vp.get_texture())
	var pho := _pass(1.0, "res://shaders/crt_phosphor.gdshader", true)
	mat_phosphor = pho[1]
	mat_phosphor.set_shader_parameter("u_cur", sig[0].get_texture())
	var bh := _pass(0.5, "res://shaders/crt_blur.gdshader", false)
	bh[1].set_shader_parameter("u_tex", pho[0].get_texture())
	var bv := _pass(0.5, "res://shaders/crt_blur.gdshader", false)
	bv[1].set_shader_parameter("u_tex", bh[0].get_texture())
	mat_blur_h = bh[1]
	mat_blur_v = bv[1]

	layer = CanvasLayer.new()
	add_child(layer)
	plain_view = TextureRect.new()
	plain_view.texture = game_vp.get_texture()
	plain_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plain_view.stretch_mode = TextureRect.STRETCH_SCALE
	plain_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	layer.add_child(plain_view)
	crt_view = ColorRect.new()
	mat_tube = ShaderMaterial.new()
	mat_tube.shader = load("res://shaders/crt_tube.gdshader")
	mat_tube.set_shader_parameter("u_tex", pho[0].get_texture())
	mat_tube.set_shader_parameter("u_bloom", bv[0].get_texture())
	crt_view.material = mat_tube
	layer.add_child(crt_view)
	sfx = Node.new()
	sfx.set_script(load("res://scripts/sfx.gd"))
	add_child(sfx)
	touch = Node2D.new()
	touch.set_script(load("res://scripts/touch_ui.gd"))
	touch.main = self
	layer.add_child(touch)
	Input.joy_connection_changed.connect(func(device: int, connected: bool) -> void:
		if not connected: # forget whatever an unplugged pad was holding
			pad_stick.erase(device)
			pad_stick_y.erase(device)
			for key in pad_buttons.keys():
				if key.begins_with("%d:" % device):
					pad_buttons.erase(key))
	_set_crt(true)


## one off-screen shader pass: a viewport holding a full-size rect with the shader on it,
## `scale` times the size of the view
func _pass(scale: float, shader_path: String, feedback: bool) -> Array:
	var vp := SubViewport.new()
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if feedback: # keep last frame's picture so the shader can read it back as the screen texture
		vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	add_child(vp)
	var rect := ColorRect.new()
	var mat := ShaderMaterial.new()
	mat.shader = load(shader_path)
	rect.material = mat
	vp.add_child(rect)
	passes.append({"vp": vp, "rect": rect, "scale": scale})
	return [vp, mat]


# ---- screen shape: landscape, portrait, or a monitor mounted on its side -------------------
# The view is always as wide as the screen's shape needs, so nothing is ever stretched:
# landscape screens get a view 450 art pixels tall, portrait screens one 576 wide and as tall as
# the screen allows (so you see much more of the level above and below). `rot` turns the whole
# picture 90 or 270 degrees for a cabinet whose monitor is mounted on its side but driven as a
# landscape display: `--rotate=90` / `--rotate=270` on the command line, or F9 to cycle (saved).

const SETTINGS := "user://display.cfg"
var rot := 0
var cabinet := false
var layer: CanvasLayer
var passes: Array = []
var mat_blur_h: ShaderMaterial
var mat_blur_v: ShaderMaterial


## the screen as the game sees it, after any rotation
func screen_size() -> Vector2:
	var s := get_viewport().get_visible_rect().size
	return Vector2(s.y, s.x) if rot != 0 else s


static func view_for(sz: Vector2) -> Vector2:
	var aspect := sz.x / sz.y
	if aspect >= 1.0:
		return Vector2(roundf(450.0 * clampf(aspect, 4.0 / 3.0, 2.4) / 2.0) * 2.0, 450.0)
	return Vector2(576.0, roundf(576.0 / maxf(aspect, 0.42) / 2.0) * 2.0)


func _read_display_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		rot = int(cfg.get_value("display", "rotate", 0))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rotate="):
			rot = int(a.trim_prefix("--rotate="))
		elif a == "--cabinet": # arcade cabinet: fullscreen, no mouse pointer, no key hints
			cabinet = true
	rot = rot if rot in [0, 90, 270] else 0
	if cabinet:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN


func _cycle_rotation() -> void:
	rot = {0: 90, 90: 270, 270: 0}[rot]
	var cfg := ConfigFile.new()
	cfg.set_value("display", "rotate", rot)
	cfg.save(SETTINGS)
	_apply_layout()


func _apply_layout() -> void:
	if layer == null:
		return
	var s := get_viewport().get_visible_rect().size
	var sz := screen_size()
	layer.rotation = deg_to_rad(float(rot))
	layer.offset = {0: Vector2.ZERO, 90: Vector2(s.x, 0), 270: Vector2(0, s.y)}[rot]
	for c in [plain_view, crt_view]:
		c.position = Vector2.ZERO
		c.size = sz
	mat_tube.set_shader_parameter("u_out", sz)
	var v := view_for(sz)
	if v == view and passes[0].vp.size == Vector2i(v): # nothing to resize
		return
	view = v
	world.view = v
	game_vp.size = Vector2i(v * K)
	for p in passes:
		p.vp.size = Vector2i(v * float(p.scale))
		p.rect.size = Vector2(p.vp.size)
	mat_signal.set_shader_parameter("u_res", v)
	mat_signal.set_shader_parameter("u_lines", roundf(v.y * 240.0 / 450.0))
	mat_tube.set_shader_parameter("u_lines", roundf(v.y / 2.0))
	mat_blur_h.set_shader_parameter("u_step", Vector2(2.2 / (v.x / 2.0), 0.0))
	mat_blur_v.set_shader_parameter("u_step", Vector2(0.0, 2.2 / (v.y / 2.0)))
	if sim != null:
		world.cam = Vector2(sim.p.x - v.x * 0.42, sim.p.y - v.y * 0.58)


func _set_crt(on: bool) -> void:
	crt_on = on
	crt_view.visible = on
	plain_view.visible = not on


func load_level(n: int, as_gallery: bool = false) -> void:
	if sim != null and sim.p.won: # this act's funding joins the running total
		funding += int(sim.p.gems)
	level_no = posmod(n, level_index.size())
	var info: Dictionary = level_index[level_no]
	var raw: Dictionary = read_json("res://assets/levels/%s.json" % info["id"])
	for key in ["terrain", "decor"]: # JSON numbers arrive as floats
		var src: Array = raw[key]
		var packed := PackedInt32Array()
		packed.resize(src.size())
		for i in src.size():
			packed[i] = int(src[i])
		raw[key] = packed
	level = raw
	if gallery != as_gallery:
		god = as_gallery
	gallery = as_gallery
	if gallery:
		_build_gallery()
	elif int(level.get("act", 0)) == 3:
		_build_arena()
	_ground_props()
	var theme_name: String = raw["theme"]
	theme = themes[theme_name]
	bg = backgrounds[theme_name]
	tiles_tex = load("res://assets/tileset-%s.png" % theme_name)
	bg_tex = load("res://assets/bg-%s.png" % theme_name)
	props_tex = load("res://assets/props-%s.png" % theme_name)
	tile_art.clear() # pipes in the zone's colour, blocks and log platforms, when the pack has them
	sega = _matched_pack(theme_name)
	var pipe_art := "pipe_green" # recoloured to the zone's pipe colours
	var cells := {"bonus": ["q_block", 0, 0], "used": ["used_block", 0, 0], "brick": ["turn_block", 0, 0],
		"plank_l": ["log", 0, 0], "plank_m": ["log", 16, 0], "plank_r": ["log", 32, 0],
		"pipe_0_0": [pipe_art, 0, 0], "pipe_1_0": [pipe_art, 16, 0], "pipe_0_1": [pipe_art, 0, 16], "pipe_1_1": [pipe_art, 16, 16]}
	for tile_name in cells:
		if sega.has(cells[tile_name][0]) and names.has(tile_name):
			tile_art[int(names[tile_name])] = cells[tile_name]
	# water: find the lowest floor (the top of the bottom-most ground in any column) and sit the
	# surface two and a half tiles under it, so the lowest pits are full of water
	var lw := int(level["width"])
	var lh := int(level["height"])
	var terrain: PackedInt32Array = level["terrain"]
	var lowest := 0
	for x in lw:
		var y := lh - 1
		while y >= 0 and terrain[y * lw + x] == 0:
			y -= 1
		while y > 0 and terrain[(y - 1) * lw + x] != 0:
			y -= 1
		lowest = maxi(lowest, y)
	water_y = minf(lowest + 2.5, lh - 1.5) * TILE
	rings.clear()
	warps.clear()
	in_room = false
	outer = {}
	drops.clear()
	shots.clear()
	invuln = 0
	check_at.clear()
	# giant rings: one by the highest coin in each of three stretches of a full act (one in a short level)
	for band in ([[0.12, 0.36], [0.4, 0.62], [0.66, 0.9]] if lw >= 400 else [[0.4, 0.7]]):
		var best_y := 1e9
		var best = null
		for o in level["objects"]:
			if o["type"] == "gem" and float(o["x"]) > lw * TILE * band[0] and float(o["x"]) < lw * TILE * band[1] and float(o["y"]) < best_y:
				best_y = float(o["y"])
				best = Vector2(float(o["x"]) + TILE / 2.0, float(o["y"]) - TILE * 0.5)
		if best != null:
			rings.append(best)
	var pipe_top := int(names.get("pipe_0_0", -1))
	var pipes := 0
	for x in lw: # every other pipe, counting along the level, leads down to a room
		for y in range(1, lh):
			if terrain[y * lw + x] == pipe_top and terrain[(y - 1) * lw + x] == 0:
				if pipes % 2 == 0:
					warps.append({"tx": x, "ty": y, "used": false})
				pipes += 1
	room_ids = [int(names.get("hard", -1)), int(names.get("used", -1))]
	if cave_tex == null and ResourceLoader.exists("res://assets/underground/cave.png"):
		cave_tex = load("res://assets/underground/cave.png")
	sim = Sim.new()
	sim.setup({"tiles": tiles, "names": names}, level)
	# Which enemy each walker and flyer looks like: picked by where it stands, from those this zone
	# has met so far, and it must fit there: a tall robot under a low roof becomes the next one
	# down that has room. (The sim never reads the look.)
	var zone := level_no / 3
	var walk_pool := mini(WALK_ORDER.size(), 2 + zone * 2) if sega.has("bot_helmet_0") else 2
	var fly_pool := mini(2 + FLY_BOTS.size(), 2 + zone) if sega.has("bot_dragonfly_0") else 2
	for o in level["objects"]:
		if not o.has("look") and o["type"] in ["walker", "flyer"]:
			var tx := int(float(o["x"]) / TILE)
			var ty := int(float(o["y"]) / TILE)
			if o["type"] == "walker" and not sim.solid(int(o["x"]) + 16, int(o["y"]) + TILE + 6, "A", true) \
					and not sim.solid(int(o["x"]) + 2, int(o["y"]) + TILE + 6, "A", true) and not sim.solid(int(o["x"]) + 30, int(o["y"]) + TILE + 6, "A", true):
				o["air"] = true # nothing under it (the sim leaves such a walker where it is): it hovers, as a flyer
				o["look"] = (tx * 5 + ty * 11) % fly_pool
			elif o["type"] == "walker":
				var pick := (tx * 7 + ty * 13) % (walk_pool + 2) # the zone's newest walker turns up three times as often
				pick = pick if pick < walk_pool else walk_pool - 1
				while pick > 0 and not _fits("walker", WALK_ORDER[pick], float(o["x"]), float(o["y"])):
					pick -= 1
				o["look"] = WALK_ORDER[pick]
			else:
				var fly := (tx * 5 + ty * 11) % fly_pool
				for step in fly_pool:
					if not _fits("flyer", fly, float(o["x"]), float(o["y"])):
						fly = (fly + 1) % fly_pool
				o["look"] = fly
	sim.reset(false)
	_spawn_crawlers()
	boss = null
	if int(level.get("act", 0)) == 3:
		if hat_tex == null and ResourceLoader.exists("res://assets/boss/hat.png"):
			hat_tex = load("res://assets/boss/hat.png")
		var ar: Dictionary = level.get("arena", {"x0": sim.goal_x - 30.0 * TILE, "x1": sim.goal_x - 3.0 * TILE, "floor": lh * TILE / 2.0})
		var home := Vector2(float(ar["x1"]) - 4.0 * TILE, float(ar["floor"]) - BOSS_R)
		boss = {"x": home.x, "y": home.y, "vx": -1.0, "vy": 0.0, "hp": BOSS_HP, "flash": 0, "ang": 0.0, "x0": float(ar["x0"]) + BOSS_R,
			"x1": float(ar["x1"]) - BOSS_R, "home": home, "awake": false, "dead_t": 0, "grounded": false}
	_bot_reset()
	parts.clear()
	player_view.trail.clear()
	wait = 0
	_was_dead = false
	_was_won = false
	_start_act()
	world.cam = Vector2(sim.p.x - view.x * 0.42, sim.p.y - view.y * 0.58)


const STICK_DEADZONE := 0.4

# Controller state is kept from the events themselves rather than polled per device, so it works
# for any pad the system reports, including built-in ones that never show up as "connected".
var pad_buttons := {}   # "device:button" -> true while held
var pad_stick := {}     # device -> left stick x
var pad_stick_y := {}   # device -> left stick y


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.is_echo() and (event.physical_keycode == KEY_QUOTELEFT or event.keycode == KEY_QUOTELEFT or event.keycode == KEY_ASCIITILDE):
		console.toggle() # ~ : the debug console
		get_viewport().set_input_as_handled()
		return
	if console.open: # it takes the keyboard, and the game is paused under it
		if event is InputEventKey and event.pressed:
			console.key(event)
		get_viewport().set_input_as_handled()
		return
	if phase == "title" and event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventScreenTouch or event is InputEventMouseButton):
		_start_run() # any key, button or tap starts the game
		sfx.play("special_ring")
		get_viewport().set_input_as_handled()
		return
	if phase in ["tally", "over", "board"] and event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventScreenTouch or event is InputEventMouseButton):
		skip = true
	if event is InputEventJoypadButton:
		var key := "%d:%d" % [event.device, event.button_index]
		if event.pressed:
			pad_buttons[key] = true
		else:
			pad_buttons.erase(key)
	elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_X:
		pad_stick[event.device] = event.axis_value
	elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_Y:
		pad_stick_y[event.device] = event.axis_value


func _pad_button(button: int) -> bool:
	for key in pad_buttons:
		if key.ends_with(":%d" % button):
			return true
	return false


## is any controller holding this direction (d-pad or left stick) or a jump button?
func _pad(what: String) -> bool:
	match what:
		"left":
			if _pad_button(JOY_BUTTON_DPAD_LEFT):
				return true
			for d in pad_stick:
				if pad_stick[d] < -STICK_DEADZONE:
					return true
		"right":
			if _pad_button(JOY_BUTTON_DPAD_RIGHT):
				return true
			for d in pad_stick:
				if pad_stick[d] > STICK_DEADZONE:
					return true
		"down":
			if _pad_button(JOY_BUTTON_DPAD_DOWN):
				return true
			for d in pad_stick_y:
				if pad_stick_y[d] > 0.6: # stricter than left/right so running never crouches by accident
					return true
		"jump":
			return _pad_button(JOY_BUTTON_A) or _pad_button(JOY_BUTTON_B)
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_START:
				touch_tap("restart")
			JOY_BUTTON_RIGHT_SHOULDER:
				_skip_level(1)
			JOY_BUTTON_LEFT_SHOULDER:
				_skip_level(-1)
			JOY_BUTTON_X:
				touch_tap("bot")
			JOY_BUTTON_Y:
				touch_tap("crt")
			JOY_BUTTON_BACK:
				mask_type = (mask_type + 1) % 3
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_R:
			sim.reset(false)
			_bot_reset()
			_restart_act()
		KEY_N:
			_skip_level(1)
		KEY_P:
			_skip_level(-1)
		KEY_B:
			use_bot = not use_bot
			run_clean = false
			_bot_reset()
		KEY_C:
			_set_crt(not crt_on)
		KEY_G:
			degauss = 1.6
		KEY_F9:
			_cycle_rotation()
		KEY_V:
			sfx.muted = not sfx.muted
			music.stream_paused = sfx.muted
		KEY_M:
			mask_type = (mask_type + 1) % 3


## small on-screen buttons
func touch_tap(button: String) -> void:
	match button:
		"next":
			_skip_level(1)
		"bot":
			use_bot = not use_bot
			run_clean = false
			_bot_reset()
		"crt":
			_set_crt(not crt_on)
		"restart":
			sim.reset(false)
			_bot_reset()
			_restart_act()


func _physics_process(_delta: float) -> void:
	if sim == null or console.open:
		return
	clock += 1
	anim_tick = clock / 5
	var p: Dictionary = sim.p
	if phase == "title": # waiting on the title screen; the scenery keeps moving
		phase_t += 1
		return
	if phase == "intro": # the title card holds the player still
		phase_t += 1
		if use_bot and bot == null: # the bot gets its thinking started behind the card
			bot = BotRunner.new(sim)
		if phase_t >= INTRO_OUT:
			phase = "play"
		return
	if phase in ["over", "enter", "board"]:
		_run_end_tick()
		return
	if phase == "bonus": # the act's clocks stand still during the bonus stage
		bonus.tick(_keys())
		if bonus.finished:
			phase = "play"
			play_music(level_music())
			_back_from_bonus()
		return
	if not in_room and not use_bot and not p.dead and not p.won:
		for i in rings.size():
			if Vector2(p.x, p.y).distance_to(rings[i]) < 58.0:
				var at: Vector2 = rings[i]
				rings.remove_at(i)
				bonus_ring = at
				start_bonus(int(at.x))
				return
	if not p.won and play_time >= time_limit():
		_game_over("OUT OF TIME")
		return
	if not p.won and run_time >= RUN_CAP:
		_game_over("CLOSING BELL: 10 MINUTES UP")
		return
	if p.won: # tally: wait, drain the bonuses into the total, hold, then go to the next level
		if phase != "tally":
			phase = "tally"
			phase_t = 0
			tally = {"time": _time_bonus(play_time), "gems": int(p.gems) * 100, "total": score, "done": 0}
		if skip: # count everything in at once; a second press moves on
			skip = false
			if tally.done == 0:
				tally.total += tally.time + tally.gems
				tally.time = 0
				tally.gems = 0
				score = tally.total
				phase_t = maxi(phase_t, 111)
				tally.done = phase_t
				sfx.play("tally")
			else:
				load_level(level_no + 1)
				return
		phase_t += 1
		if phase_t > 110:
			var moved := _take("time")
			if moved == 0:
				moved = _take("gems")
			if moved > 0 and phase_t % 4 == 0:
				sfx.play("point_add")
			if moved == 0 and tally.done == 0:
				tally.done = phase_t
				sfx.play("tally")
			if tally.done > 0 and phase_t > tally.done + 170:
				load_level(level_no + 1)
				return
	elif p.dead:
		wait += 1
		if wait > 60 and lives <= 0:
			_game_over("OUT OF LIVES")
			return
		if wait > 60:
			if boss != null and boss.hp > 0: # the boss goes back to wait; the damage done to it stays
				boss.x = boss.home.x
				boss.y = boss.home.y
				boss.vy = 0.0
				boss.awake = false
				play_music(level_music())
			drops.clear()
			invuln = 0
			sim.reset(true)
			_bot_reset()
			wait = 0
			player_view.trail.clear()
	elif use_bot:
		play_time += 1
		run_time += 1
		if bot == null:
			bot = BotRunner.new(sim)
		var keys = bot.take()
		if keys != null:
			sim.step(keys[0], keys[1], keys[2], keys[3])
			if sim.p.x != keys[4] or sim.p.y != keys[5]: # out of step with the bot's copy: start it again from here
				_bot_reset()
		elif bot.finished() and not (p.dead or p.won): # (else the bot is still thinking: the game waits a frame)
			_bot_reset()
	else:
		if not gallery:
			play_time += 1
			run_time += 1
		var k := _keys()
		if k[3] and _pipe_check():
			return
		sim.step(k[0], k[1], k[2], k[3])
		_mantis_tick()
		_bubbles_tick()
		_mech_tick()
		_body_hits(k[2])
		_crawler_tick()
		if gallery:
			_gallery_tick()
		_boss_tick()
		_hurt_check()
	_effects()


func _process(_delta: float) -> void:
	if sim == null:
		return
	_debug_shot()
	var p: Dictionary = sim.p
	fund_hud.visible = phase in ["play", "tally"]
	var fs := 0.68 if view.y > view.x else 0.8 # smaller on an upright screen, which is narrow
	fund_hud.scale = Vector2.ONE * fs
	fund_hud.queue_redraw()
	if crt_on:
		crt_frame += 1.0
		degauss *= 0.965
		mat_signal.set_shader_parameter("u_frame", crt_frame)
		mat_tube.set_shader_parameter("u_frame", crt_frame)
		mat_tube.set_shader_parameter("u_degauss", minf(1.0, degauss))
		mat_tube.set_shader_parameter("u_mask_type", float(mask_type))


## which of the 8 coin frames to show; phase staggers neighbours
func coin_frame(shift: float = 0.0, speed: float = 5.0) -> int:
	return posmod(int(floor(clock / speed + shift)), 8) # the clock, so they keep turning behind the title and tally


func _draw_funding() -> void:
	var font := ThemeDB.fallback_font
	var id := int(names.get("coin_%d" % coin_frame(), 0))
	if id > 0:
		fund_hud.draw_texture_rect_region(tiles_tex, Rect2(0, 6, 56, 56), Rect2(((id - 1) % 32) * 32, ((id - 1) / 32) * 32, 32, 32))
	var got := int(sim.p.gems)
	var left := maxi(0, time_limit() - play_time)
	var hurry := left < 600 and (clock / 15) % 2 == 0 # the clock flashes in the last ten seconds
	var rows := [
		["TOTAL FUNDING", money(funding + got), Color.html("#39ff5a"), Color.WHITE],
		["FUNDING", "%s / %s" % [money(got), money(goal())], Color.html("#ffd21e"), Color.html("#39ff5a") if got >= goal() else Color.WHITE],
		["TIME", "%d:%02d" % [(left + 59) / 3600, ((left + 59) / 60) % 60], Color.html("#12b8ff"), Color.html("#ff2fb4") if hurry else Color.WHITE],
		["RUN", "%d:%02d" % [(maxi(0, RUN_CAP - run_time) + 59) / 3600, ((maxi(0, RUN_CAP - run_time) + 59) / 60) % 60], Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.75)], # time left before the closing bell
	]
	rows.append(["LIVES", "", Color.html("#ff2fb4"), Color.WHITE])
	var ink := Color(0.08, 0.04, 0.18)
	for n in lives: # one head per life, from the right
		var at := Vector2(426.0 - 30.0 * (n + 1), 134.0)
		fund_hud.draw_circle(at + Vector2(14, 14), 15.0, ink)
		fund_hud.draw_circle(at + Vector2(14, 14), 13.0, Color(0.6, 0.82, 1.0))
		if player_view.head != null:
			fund_hud.draw_texture_rect(player_view.head, Rect2(at + Vector2(2, 2), Vector2(24, 24)), false)
	for i in rows.size():
		var y := 28.0 + i * 32.0
		fund_hud.draw_string_outline(font, Vector2(66, y), rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 8, ink)
		fund_hud.draw_string_outline(font, Vector2(66, y), rows[i][1], HORIZONTAL_ALIGNMENT_RIGHT, 360, 26, 8, ink)
		fund_hud.draw_string(font, Vector2(66, y), rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 26, rows[i][2])
		fund_hud.draw_string(font, Vector2(66, y), rows[i][1], HORIZONTAL_ALIGNMENT_RIGHT, 360, 26, rows[i][3])


## every coin is a million dollars
static func money(coins: int) -> String:
	return "$%dM" % coins


## this act's funding goal (coins) and clock (frames)
func goal() -> int:
	return int(level.get("goal", 0))


func time_limit() -> int:
	return int(level.get("timeLimit", 120)) * 60


## left, right, jump, down from every input: keyboard, controller and the touch overlay
func _keys() -> Array:
	var left: bool = Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A) or touch.is_held("left") or _pad("left")
	var right: bool = Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D) or touch.is_held("right") or _pad("right")
	var jump: bool = touch.is_held("jump") or _pad("jump") or Input.is_physical_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_ALT) or Input.is_physical_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_Z) or Input.is_physical_key_pressed(KEY_W)
	var down: bool = Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S) or touch.is_held("down") or _pad("down")
	return [left, right, jump, down]


## the title screen takes turns with the leaderboard
func showing_board() -> bool:
	return phase == "title" and phase_t % 1080 >= 600


## The pack sprites redrawn in a theme's palette (built once per theme).
func _matched_pack(theme_name: String) -> Dictionary:
	if pack_cache.has(theme_name):
		return pack_cache[theme_name]
	var colors: Dictionary = themes[theme_name]["colors"]
	var table := {}
	for pack in pack_images:
		var img: Image = (pack_images[pack][0] as Image).duplicate()
		var frames: Dictionary = pack_images[pack][1]
		for sprite in frames:
			var r := Rect2i(int(frames[sprite][0]), int(frames[sprite][1]), int(frames[sprite][2]), int(frames[sprite][3]))
			_match_sprite(img, r, String(sprite), colors)
		var tex := ImageTexture.create_from_image(img)
		# the same sheet as flat ink shapes: an enemy is drawn over four of these, each a pixel off,
		# which gives every enemy the one ink outline whatever game it came from
		var ink := Color.html(colors["ink"])
		for y in img.get_height():
			for x in img.get_width():
				if img.get_pixel(x, y).a > 0.5:
					img.set_pixel(x, y, ink)
		var shape := ImageTexture.create_from_image(img)
		for sprite in frames:
			table[sprite] = [frames[sprite][0], frames[sprite][1], frames[sprite][2], frames[sprite][3], tex]
			for k in INKED:
				if String(sprite).begins_with(k):
					table[sprite].append(shape)
	pack_cache[theme_name] = table
	return table


func _match_sprite(img: Image, r: Rect2i, sprite: String, colors: Dictionary) -> void:
	for k in KEEP:
		if sprite.begins_with(k):
			return
	var ramp: Array = []
	var inked := false # does the ramp start with the outline colour?
	for k in RAMPS:
		if sprite.begins_with(k):
			inked = RAMPS[k][0] == "ink"
			for slot in RAMPS[k]:
				ramp.append(Color.html(colors[slot]))
	var pal: Array = []
	for slot in SPRITE_SLOTS:
		pal.append(Color.html(colors[slot]))
	# for a ramp: the sprite's own range of brightness, outline aside
	var lo := 1.0
	var hi := 0.0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.get_luminance() > 0.08:
				lo = minf(lo, c.get_luminance())
				hi = maxf(hi, c.get_luminance())
	var done := {}
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			var key := c.to_rgba32()
			if not done.has(key):
				var to: Color
				if not ramp.is_empty():
					if inked and c.get_luminance() <= 0.08: # the outline
						to = ramp[0]
					else:
						var first := 1 if inked else 0
						var t := clampf((c.get_luminance() - lo) / maxf(0.001, hi - lo), 0.0, 1.0)
						to = ramp[first + int(round(t * (ramp.size() - 1 - first)))]
				else:
					var best := 1e9
					for q in pal:
						var d: float = 2.0 * (c.r - q.r) ** 2 + 4.0 * (c.g - q.g) ** 2 + 3.0 * (c.b - q.b) ** 2
						if d < best:
							best = d
							to = q
				done[key] = to
			img.set_pixel(x, y, done[key])


## a particle drawn from the sprite pack: "boom" and "spark" play their frames once, "pts" drifts up
func _sprite_part(kind: String, x: float, y: float, life: float, vy: float, zoom: float = 2.0) -> void:
	parts.append({"x": x, "y": y, "vx": 0.0, "vy": vy, "g": 0.0, "life": life, "max_life": life, "sprite": kind, "size": zoom, "color": Color.WHITE})


## Loop a track by name; asking for the one already playing leaves it running.
func play_music(track: String) -> void:
	if track == music_track:
		return
	music_track = track
	var path := "res://assets/music/%s.mp3" % track
	if not ResourceLoader.exists(path):
		music.stop()
		return
	var stream: AudioStreamMP3 = load(path)
	stream.loop = true
	music.stream = stream
	music.play()
	music.stream_paused = sfx.muted


## the track for the level that is loaded
func level_music() -> String:
	var tracks: Array = MUSIC.get(String(level.get("theme", "")), MUSIC["meadow"])
	var act := int(level.get("act", 1))
	if boss != null and boss.awake and int(boss.hp) > 0 and not in_room: # the boss track is for the fight itself, no more
		return BOSS_MUSIC[(level_no / 3) % BOSS_MUSIC.size()]
	if act >= 3: # act 3 runs to the zone's act 1 music
		return tracks[0]
	return tracks[(act - 1) % tracks.size()]


func _knock(p: Dictionary) -> void:
	p.xsp = -float(p.face) * 2.0 * Sim.S
	p.ysp = -4.0 * Sim.S
	p.gsp = 0.0
	p.grounded = false
	p.jumping = false
	p.rolling = false
	p.ang = 0.0
	p.y -= 2.0 * Sim.S


## after a step by the player: turn a hit into lost funding where the rules above say so, and
## move the scattered coins
func _hurt_check() -> void:
	var p: Dictionary = sim.p
	if p.dead and p.why == "enemy" and absf(p.gsp if p.grounded else p.xsp) >= RAM: # going fast: the enemy loses
		var best = null
		var near := 96.0
		for o in sim.objs:
			if o.alive and o.type in ["walker", "flyer"]:
				var d := Vector2(o.x + TILE / 2.0, o.y + TILE / 2.0).distance_to(Vector2(p.x, p.y))
				if d < near:
					near = d
					best = o
		if best != null:
			best.alive = false
			sim.events.append({"type": "bop", "x": best.x + TILE / 2.0, "y": best.y + TILE / 2.0})
			p.dead = false
	if invuln > 0:
		invuln -= 1
	if god and p.dead and p.why != "fell":
		p.dead = false
		if p.why != "enemy":
			_knock(p)
	if p.dead and p.why in ["enemy", "spikes"]:
		if invuln > 0: # still flickering from the last hit
			p.dead = false
			if p.why == "spikes":
				_knock(p)
		elif int(p.gems) > 0:
			var n := mini(int(p.gems), DROP_MAX)
			for i in n:
				var a := PI + (i + 0.5) / n * PI
				var v := 4.0 + (i % 3) * 2.0
				drops.append({"x": p.x, "y": p.y, "vx": cos(a) * v, "vy": sin(a) * v - 3.0, "life": 260})
			p.gems = 0
			p.dead = false
			invuln = 120
			_knock(p)
			sfx.play("ring_loss")
	for i in range(drops.size() - 1, -1, -1):
		var q: Dictionary = drops[i]
		q.vy += 0.3
		# bounce off the level itself: walls turn the coin back, floors (and platforms) throw it up
		var path: String = p.path
		if sim.solid(int(q.x + q.vx + signf(q.vx) * 12.0), int(q.y), path):
			q.vx *= -0.5
		else:
			q.x += q.vx
		if q.vy > 0.0 and sim.solid(int(q.x), int(q.y + q.vy + 14.0), path, true):
			q.vy *= -0.62
			q.vx *= 0.88
		elif q.vy < 0.0 and sim.solid(int(q.x), int(q.y + q.vy - 14.0), path):
			q.vy = 0.0
		else:
			q.y += q.vy
		q.life -= 1
		if q.life < 215 and not p.dead and Vector2(q.x, q.y).distance_to(Vector2(p.x, p.y)) < Sim.R + 20.0:
			p.gems += 1
			sfx.play("ring")
			drops.remove_at(i)
		elif q.life <= 0:
			drops.remove_at(i)


## Scenery that stands on the ground is only kept where the ground runs under the whole of its
## base (the middle third for trees, which stand on a trunk): no wheel or tower with a corner
## over a drop. Things that float (balloons, blimps) are left alone.
const TRUNKED := ["bigtree", "palm", "pine"]
func _ground_props() -> void:
	var w := int(level["width"])
	var h := int(level["height"])
	var land: PackedInt32Array = level["terrain"]
	var kept: Array = []
	for q in level["props"]:
		var pr: Dictionary = props["props"][q["name"]]
		if pr.get("sky", false):
			kept.append(q)
			continue
		var x0 := float(q["x"])
		var x1 := x0 + float(pr["w"])
		if q["name"] in TRUNKED:
			var third := (x1 - x0) / 3.0
			x0 += third
			x1 -= third
		var row := int((float(q["y"]) + float(pr["h"]) - float(pr.get("sink", 0)) + 2.0) / TILE)
		var held := true
		for tx in range(int(x0 / TILE), int((x1 - 1.0) / TILE) + 1):
			var under := false
			for ty in [row - 1, row, row + 1]:
				if tx >= 0 and tx < w and ty >= 0 and ty < h and land[ty * w + tx] != 0 and tiles[land[ty * w + tx]].get("mask") != null:
					under = true
			held = held and under
		if held:
			kept.append(q)
	level["props"] = kept


## Act 3 ends in a boss arena, not a flag: everything from a little before the flag on is replaced by a flat run
## of the ground the flag stood on, ARENA tiles long, with nothing on it or over it.
## The enemy gallery: this zone's ground laid out dead flat, with one of every enemy in turn along
## it, over and over. No flag, no coins, no pipes, no clock.
func _build_gallery() -> void:
	var w := int(level["width"])
	var h := int(level["height"])
	var col := 3
	var floor_row := h - 3
	for o in level["objects"]: # the flat ground just before the flag is the pattern, as in a boss arena
		if o["type"] == "goal":
			col = int(float(o["x"]) / TILE) - 2
			floor_row = maxi(0, int(float(o["y"]) / TILE) - 3)
	var land: PackedInt32Array = level["terrain"]
	while floor_row < h - 1 and (land[floor_row * w + col] == 0 or tiles[land[floor_row * w + col]].get("mask") == null):
		floor_row += 1
	var span := GALLERY.size() * GALLERY_GAP
	var nw := 30 + span * 8 + 40
	for key in ["terrain", "decor"]:
		var src: PackedInt32Array = level[key]
		var out := PackedInt32Array()
		out.resize(nw * h)
		for y in range(floor_row, h):
			for x in nw:
				out[y * nw + x] = src[y * w + col]
		level[key] = out
	var objects: Array = []
	var land_out: PackedInt32Array = level["terrain"]
	var fill := land_out[mini(h - 1, floor_row + 1) * nw]
	for k in span * 8 / GALLERY_GAP:
		var kind: Array = GALLERY[k % GALLERY.size()]
		if kind[0] == "slab": # a block in the air: faces for the wall crawlers, an underside for the ceiling ones
			for y in range(maxi(1, floor_row - 9), maxi(4, floor_row - 5)):
				for x in range(30 + k * GALLERY_GAP - 2, 30 + k * GALLERY_GAP + 4):
					land_out[y * nw + x] = fill
			continue
		objects.append({"type": kind[0], "look": kind[1], "x": float((30 + k * GALLERY_GAP) * TILE),
			"y": float((floor_row - (1 if kind[0] == "walker" else 4)) * TILE)})
	level["terrain"] = land_out
	level["objects"] = objects
	level["props"] = []
	level["width"] = nw
	level["act"] = 1
	level["spawn"] = {"x": 8.0 * TILE, "y": float(floor_row * TILE) - 40.0}


## the gallery never ends: far enough along, the player is carried back a whole number of rounds
## of enemies (so nothing seems to move) and every enemy is back
func _gallery_tick() -> void:
	sim.goal_x = 1e12
	var span := float(GALLERY.size() * GALLERY_GAP * TILE)
	if sim.p.x < 30.0 * TILE + span * 6.0:
		return
	var back := span * 4.0
	sim.p.x -= back
	world.cam.x -= back
	for q in parts:
		q.x -= back
	for d in drops:
		d.x -= back
	for shot in shots:
		shot.x -= back
	for t in player_view.trail:
		if t is Dictionary and t.has("x"):
			t.x -= back
		elif t is Vector2:
			t.x -= back
	for o in sim.objs:
		if not o.alive:
			o.alive = true
	for c in crawlers:
		c.alive = true


## Mechs stand their ground, turn to face the player, and when the player is in sight put the arm
## out and fire a slow ball of plasma along the ground. A shot hits like an enemy; it dies on
## walls. Like the mantis, this is for a person's runs only.
func _mech_tick() -> void:
	var p: Dictionary = sim.p
	var half := TILE / 2.0
	for o in sim.objs:
		if not o.alive or o.type != "walker" or o.get("air", false) or not SHOOTERS.has(int(o.get("look", -1))) or absf(o.x - p.x) > 1200.0:
			continue
		var how: Array = SHOOTERS[int(o.look)]
		var cycle: int = how[1]
		var aim_from: int = cycle - int(how[2])
		if not o.has("ft"):
			o["hx"] = o.x
			o["ft"] = (int(o.x / TILE) * 29) % aim_from
			o["face"] = -1.0
		if how[0]: # stands its ground, and turns to the player (but not with its arm out)
			o.x = o.hx
			if int(o.ft) < aim_from:
				o.face = -1.0 if p.x < o.x + half else 1.0
			o.vx = float(o.face) * absf(o.vx)
		elif int(o.ft) < aim_from: # walks, as the sim has it
			o.hx = o.x
			o.face = -1.0 if o.vx < 0.0 else 1.0
		else: # stops to fire
			o.x = o.hx
			o.vx = float(o.face) * absf(o.vx)
		var sees: bool = absf(p.x - o.x) < MECH_SEES * TILE and absf(p.y - o.y) < 5.0 * TILE and not p.dead and not p.won
		if not how[0] and (p.x - o.x - half) * float(o.face) < 0.0: # a walker only fires at what is in front of it
			sees = false
		if sees or int(o.ft) >= aim_from:
			o.ft += 1
		o["aim"] = int(o.ft) >= aim_from
		if int(o.ft) == cycle - int(how[2]) / 2:
			var muzzle := Vector2(o.x + half + float(o.face) * float(how[3]), o.y + TILE - float(how[4]))
			shots.append({"x": muzzle.x, "y": muzzle.y, "vx": float(o.face) * SHOT_SPEED, "life": 150})
			_burst(muzzle.x, muzzle.y, 6, Color.html("#9ff4ff"), 4.0, 10, 3.0)
			sfx.play("fireball", 1.2)
		if int(o.ft) >= cycle:
			o.ft = 0
	for i in range(shots.size() - 1, -1, -1):
		var q: Dictionary = shots[i]
		q.x += q.vx
		q.life -= 1
		var gone: bool = q.life <= 0
		if sim.solid(int(q.x), int(q.y), "A"):
			gone = true
			_burst(q.x, q.y, 6, Color.html("#9ff4ff"), 4.0, 12, 3.0)
		elif Vector2(q.x, q.y).distance_to(Vector2(p.x, p.y)) < Sim.R + 8.0 and not p.dead and not p.won:
			gone = true
			_burst(q.x, q.y, 8, Color.WHITE, 5.0, 12, 4.0)
			if invuln == 0:
				sim._die("enemy")
		if gone:
			shots.remove_at(i)


func _full(tx: int, ty: int) -> bool:
	return sim.solid(tx * TILE + TILE / 2, ty * TILE + TILE / 2, "A")


## a whole square block of ground: solid at its middle and just inside every corner (so not a slope)
func _block(tx: int, ty: int) -> bool:
	for at in [Vector2i(16, 16), Vector2i(2, 2), Vector2i(29, 2), Vector2i(2, 29), Vector2i(29, 29)]:
		if not sim.solid(tx * TILE + at.x, ty * TILE + at.y, "A"):
			return false
	return true


## a tile with nothing in it at all, not even a plank
func _clear(tx: int, ty: int) -> bool:
	for at in [Vector2i(16, 16), Vector2i(2, 2), Vector2i(29, 2), Vector2i(2, 29), Vector2i(29, 29)]:
		if sim.solid(tx * TILE + at.x, ty * TILE + at.y, "A", true):
			return false
	return true


## the first frame of the sprite an enemy of this type and look is drawn with ("" if there is none)
func look_sprite(type: String, look: int) -> String:
	if type == "walker":
		if look >= 3 and look - 3 < WALK_BOTS.size():
			return "bot_%s_0" % WALK_BOTS[look - 3][0]
		return "mantis_0" if look == 1 else "walker_0"
	if look >= 2 and look - 2 < FLY_BOTS.size():
		return "bot_%s_0" % FLY_BOTS[look - 2][0]
	return "bubbles_4" if look == 0 else "flyer_0"


## The body of an enemy standing with its tile at (x, y), in the level: what is drawn, a little
## inside the sprite's edges. This is what touches the player, and what has to fit where it stands.
func _body(type: String, look: int, x: float, y: float) -> Rect2:
	var r = sega.get(look_sprite(type, look))
	var w := 32.0
	var h := 32.0
	if r != null:
		w = float(r[2]) * 2.0
		h = float(r[3]) * 2.0
	var bottom := y + TILE + (8.0 if type == "flyer" else 0.0)
	return Rect2(x + TILE / 2.0 - w * 0.4, bottom - h * 0.9, w * 0.8, h * 0.9)


func body_box(o: Dictionary) -> Rect2:
	return _body("flyer" if o.get("air", false) else o.type, int(o.get("look", 0)), o.x, o.y)


## is there room for this enemy here? Nothing solid in its body, bar the ground under its feet.
## A flyer is tried at the top and bottom of its bob as well.
func _fits(type: String, look: int, x: float, y: float) -> bool:
	for bob in ([0.0] if type == "walker" else [-0.9 * TILE, 0.0, 0.9 * TILE]):
		var box := _body(type, look, x, y + bob)
		for fx in [0.0, 0.5, 1.0]:
			for fy in ([0.0, 0.4, 0.8] if type == "walker" else [0.0, 0.5, 1.0]):
				if sim.solid(int(box.position.x + box.size.x * fx), int(box.position.y + box.size.y * fy), "A"):
					return false
	return true


## Find the level's true vertical faces (four whole blocks or more of wall with two clear tiles
## beside them) and ceilings (five whole blocks or more with three clear tiles beneath and a
## floor within nine), and put crawlers on some: claw-bots on the walls from the second zone on,
## bat-bots on the ceilings from the third. Eighty tiles apart, none near the start or the end,
## none under water.
func _spawn_crawlers() -> void:
	crawlers.clear()
	if not sega.has("bot_batbot_0") or in_room:
		return
	var lw := int(level["width"])
	var lh := int(level["height"])
	var zone := level_no / 3
	var gap := 1 if gallery else 80
	var last_wall := -999
	var last_ceil := -999
	for tx in range(24, lw - (4 if gallery else 36)):
		if (gallery or zone >= 1) and tx - last_wall >= gap:
			for side in [-1, 1]: # the air is on this side of column tx
				var ty := 1
				while ty < lh - 1 and tx - last_wall >= gap:
					var top := ty
					while ty < lh - 1 and ty * TILE < water_y - TILE and _block(tx, ty) and _clear(tx + side, ty) and _clear(tx + side * 2, ty):
						ty += 1
					if ty - top >= 4:
						last_wall = tx
						crawlers.append({"kind": "wall", "x": float((tx + (1 if side > 0 else 0)) * TILE), "y": top * TILE + 46.0, "a": top * TILE + 46.0,
							"b": ty * TILE - 46.0, "dir": 1.0, "side": float(side), "alive": true})
					ty += 1
		if (gallery or zone >= 2) and tx - last_ceil >= gap:
			for ty in range(1, lh - 4):
				if tx - last_ceil < gap or (ty + 3) * TILE > water_y:
					break
				var wide := 0
				while tx + wide < lw - 2 and _block(tx + wide, ty) and _clear(tx + wide, ty + 1) and _clear(tx + wide, ty + 2) and _clear(tx + wide, ty + 3):
					wide += 1
				var floored := false # a ceiling has a floor not far under it: this is not the underside of the world
				for below in range(4, 10):
					floored = floored or (ty + below < lh and _full(tx + 1, ty + below))
				if wide >= 5 and floored:
					last_ceil = tx + wide
					crawlers.append({"kind": "ceil", "x": tx * TILE + 50.0, "y": float((ty + 1) * TILE), "a": tx * TILE + 50.0,
						"b": (tx + wide) * TILE - 50.0, "dir": 1.0, "side": 0.0, "alive": true})


## drop the bot's plan; a new one starts from wherever the game is on its next frame
func _bot_reset() -> void:
	if bot != null:
		bot.stop()
		_old_bots.append(bot)
		bot = null
	for b in _old_bots.duplicate():
		if b.finished():
			b.join()
			_old_bots.erase(b)


func _exit_tree() -> void:
	_bot_reset()
	for b in _old_bots:
		b.join()
	_old_bots.clear()


## a crawler's body in the level: the claw-bot out from its wall, the bat-bot down from its ceiling
func crawler_box(c: Dictionary) -> Rect2:
	var r = sega.get("bot_clawbot_0" if c.kind == "wall" else "bot_batbot_0")
	var w: float = float(r[2]) * 2.0 if r != null else 48.0
	var h: float = float(r[3]) * 2.0 if r != null else 48.0
	if c.kind == "wall":
		return Rect2(c.x - (w if c.side < 0.0 else 0.0), c.y - h * 0.45, w, h * 0.9)
	return Rect2(c.x - w * 0.45, c.y, w * 0.9, h)


## for the audit: at both ends of its beat a crawler is clear of the terrain and still on its face
func crawler_fits(c: Dictionary) -> bool:
	for at in [c.a, c.b]:
		var d: Dictionary = c.duplicate()
		d["y" if c.kind == "wall" else "x"] = at
		var box := crawler_box(d).grow(-3.0)
		for fx in [0.0, 0.5, 1.0]:
			for fy in [0.0, 0.5, 1.0]:
				if sim.solid(int(box.position.x + box.size.x * fx), int(box.position.y + box.size.y * fy), "A", true):
					return false
		if c.kind == "wall" and not (sim.solid(int(c.x - c.side * 6.0), int(box.position.y), "A") and sim.solid(int(c.x - c.side * 6.0), int(box.end.y), "A")):
			return false
		if c.kind == "ceil" and not (sim.solid(int(box.position.x), int(c.y - 6.0), "A") and sim.solid(int(box.end.x), int(c.y - 6.0), "A")):
			return false
	return true


func _touches(box: Rect2) -> bool:
	var p: Dictionary = sim.p
	var near := Vector2(clampf(p.x, box.position.x, box.end.x), clampf(p.y, box.position.y, box.end.y))
	return near.distance_to(Vector2(p.x, p.y)) < Sim.R - 4.0


## The sim touches an enemy as a small square round the middle of its tile, which is right for the
## little ones and far too small for a mech. This adds the rest of the body: the same rules as the
## sim's (a roll destroys it, so does landing on it, anything else hurts), tested against what is
## drawn. For a person's runs; the bot keeps the sim's own.
func _body_hits(jump: bool) -> void:
	var p: Dictionary = sim.p
	for o in sim.objs:
		if p.dead or p.won:
			return
		if not o.alive or not (o.type in ["walker", "flyer"]) or absf(o.x - p.x) > 200.0:
			continue
		var box := body_box(o)
		if not _touches(box):
			continue
		var from_above: bool = not p.grounded and p.ysp > 0.0 and p.y < box.position.y + 10.0
		if p.rolling or from_above:
			o.alive = false
			sim.events.append({"type": "bop", "x": box.get_center().x, "y": box.get_center().y})
			if not p.grounded and p.ysp > 0.0:
				p.ysp = -Sim.JUMP if jump else -3.5 * Sim.S
		elif invuln == 0:
			sim._die("enemy")


## Crawlers go to and fro along their wall or ceiling. Touching one is touching an enemy: rolling,
## jumping or going fast destroys it, otherwise it hurts. (Not for the bot, which never meets them.)
func _crawler_tick() -> void:
	if in_room:
		return
	var p: Dictionary = sim.p
	for c in crawlers:
		if not c.alive or absf(c.x - p.x) > 1200.0:
			continue
		var along := "y" if c.kind == "wall" else "x"
		c[along] += c.dir * CRAWL_SPEED
		if c[along] <= c.a or c[along] >= c.b:
			c[along] = clampf(c[along], c.a, c.b)
			c.dir = -c.dir
		var box := crawler_box(c)
		if use_bot or p.dead or p.won or not _touches(box):
			continue
		if p.rolling or p.jumping or (p.crouch and p.rev > 0.0) or absf(p.gsp if p.grounded else p.xsp) >= RAM:
			c.alive = false
			sim.events.append({"type": "bop", "x": box.get_center().x, "y": box.get_center().y})
			if not p.grounded and p.ysp > 0.0:
				p.ysp = -p.ysp
		elif invuln == 0:
			sim._die("enemy")


## Bubbles (flyer look 0) float about: on top of the sim's rise and fall they drift slowly from
## side to side, where there is room to. For a person's runs, like the rest.
func _bubbles_tick() -> void:
	for o in sim.objs:
		if not o.alive or int(o.get("look", -1)) != 0 or not (o.type == "flyer" or o.get("air", false)) or absf(o.x - sim.p.x) > 1200.0:
			continue
		if not o.has("bx"):
			o["bx"] = o.x
			o["drift"] = 44.0 if _fits("flyer", 0, o.x - 44.0, o.y0) and _fits("flyer", 0, o.x + 44.0, o.y0) else 0.0
		o.x = o.bx + sin((sim.frame + o.bx * 0.7) / 41.0) * o.drift


## Mantises sit, spring MANTIS_REACH tiles to where there is ground to land on (turning round when
## there is none ahead), and sit again. Done here, over the sim's own walking, when a person plays;
## the bot's runs keep the sim's plain walkers.
func _mantis_tick() -> void:
	var half := TILE / 2.0
	for o in sim.objs:
		if not o.alive or o.type != "walker" or o.get("air", false) or int(o.get("look", int(o.y0 / TILE) % 3)) != 1 or absf(o.x - sim.p.x) > 1000.0:
			continue
		if not o.has("mt"):
			o["mt"] = (int(o.x / TILE) * 13) % MANTIS_WAIT # they do not all spring together
			o["ma"] = o.x
			o["mb"] = o.x
			o["md"] = -1.0
		o.mt += 1
		if o.mt == MANTIS_WAIT: # where to? ahead if it can land there, else back, else nowhere
			var found := false
			for d in [o.md, -o.md]:
				var to: float = o.mb + d * MANTIS_REACH * TILE
				if not found and to > TILE and sim.solid(int(to + half), int(o.y0) + TILE + 1, "A", true) and not sim.solid(int(to + half), int(o.y0 + half), "A") \
						and not sim.solid(int((to + o.mb) / 2.0 + half), int(o.y0 - half), "A") \
						and not sim.solid(int((to + o.mb) / 2.0 + half), int(o.y0 - MANTIS_RISE * TILE - 40.0), "A") \
						and not sim.solid(int(to + half), int(o.y0 - 40.0), "A"): # room at the top of the leap and where it lands
					found = true
					o.ma = o.mb
					o.mb = to
					o.md = d
			if not found:
				o.mt = 0
		if o.mt <= MANTIS_WAIT:
			o.x = o.mb if o.mt < MANTIS_WAIT else o.ma
			o.y = o.y0
		else:
			var t := float(o.mt - MANTIS_WAIT) / MANTIS_HOP
			o.x = lerpf(o.ma, o.mb, t)
			o.y = o.y0 - sin(t * PI) * MANTIS_RISE * TILE
			if o.mt >= MANTIS_WAIT + MANTIS_HOP:
				o.mt = 0
				o.x = o.mb
				o.y = o.y0
				_burst(o.x + half, o.y + TILE, 5, Color(1, 1, 1, 0.7), 3.0, 14, 2.0)
		o["hop"] = o.mt > MANTIS_WAIT
		o.vx = o.md * absf(o.vx)


func _build_arena() -> void:
	var w := int(level["width"])
	var h := int(level["height"])
	var flag = null
	for o in level["objects"]:
		if o["type"] == "goal":
			flag = o
	if flag == null:
		return
	var fx := int(float(flag["x"]) / TILE)
	var col := fx - 2 # the flat ground just before the flag is the pattern for the whole arena
	var land: PackedInt32Array = level["terrain"]
	var floor_row := maxi(0, int(float(flag["y"]) / TILE) - 3)
	while floor_row < h - 1 and (land[floor_row * w + col] == 0 or tiles[land[floor_row * w + col]].get("mask") == null):
		floor_row += 1
	var nw := fx - 9 + ARENA
	for key in ["terrain", "decor"]:
		var src: PackedInt32Array = level[key]
		var out := PackedInt32Array()
		out.resize(nw * h)
		for y in h:
			for x in nw:
				if x < fx - 9 and x < w:
					out[y * nw + x] = src[y * w + x]
				elif y >= floor_row:
					out[y * nw + x] = src[y * w + col]
		level[key] = out
	var edge := (fx - 9) * TILE
	level["objects"] = level["objects"].filter(func(o): return float(o["x"]) < edge)
	level["props"] = level["props"].filter(func(q): return float(q["x"]) < edge - 8 * TILE)
	level["width"] = nw
	level["arena"] = {"x0": float(edge), "x1": float((nw - 1) * TILE), "floor": float(floor_row * TILE)}


func _boss_tick() -> void:
	if boss == null or in_room:
		return
	var p: Dictionary = sim.p
	if boss.hp <= 0: # going up in a string of explosions
		if boss.dead_t < BOSS_END:
			boss.dead_t += 1
			if boss.dead_t < BOSS_BLOW and boss.dead_t % maxi(3, 9 - int(boss.dead_t) / 14) == 0: # explosions, quickening
				var at := Vector2(boss.x + randf_range(-1.2, 1.2) * BOSS_R, boss.y + randf_range(-1.6, 1.0) * BOSS_R)
				if sega.has("blast_b_0"):
					if int(boss.dead_t) % 4 < 2 and sega.has("blast_G_0"): # every so often a column of fire from the floor
						_sprite_part("blast_G", at.x + randf_range(-1.0, 1.0) * BOSS_R, boss.y + BOSS_R, 72.0, 0.0, 2.0 + randf())
					else:
						_sprite_part("blast_b", at.x, at.y, 60.0, -0.4, 2.0 + randf() * 1.5)
					sfx.play("badnik_destroyed", 0.8 + randf() * 0.4)
				else:
					sim.events.append({"type": "bop", "x": at.x, "y": at.y})
			if boss.dead_t == BOSS_BLOW: # it blows apart: plates, rim and rivets, and the hat sent spinning
				sfx.play("slam")
				sfx.play("collapse")
				if sega.has("blast_h_0"): # one huge explosion from the ground up, and big ones round it
					_sprite_part("blast_h", boss.x, boss.y + BOSS_R, 100.0, 0.0, 5.0)
					for k in 5:
						_sprite_part("blast_b", boss.x + randf_range(-2.2, 2.2) * BOSS_R, boss.y + randf_range(-2.0, 0.6) * BOSS_R, 60.0 + k * 6.0, -0.5, 3.0)
					for k in [-1.0, 1.0]: # columns of fire to either side
						_sprite_part("blast_G", boss.x + k * BOSS_R * 2.4, boss.y + BOSS_R, 84.0, 0.0, 3.5)
					for k in 9: # and the wreck burns on
						_sprite_part("blast_fire", boss.x + randf_range(-2.6, 2.6) * BOSS_R, boss.y + BOSS_R, 70.0 + randf() * 40.0, 0.0, 2.0 + randf() * 2.0)
				_burst(boss.x, boss.y, 40, Color.WHITE, 16.0, 30, 9.0)
				_burst(boss.x, boss.y, 24, Color.html("#ffd21e"), 11.0, 36, 7.0)
				_scrap(boss.x, boss.y, 40, 17.0, 4.0, BOSS_R * 0.5)
				for i in 18:
					var a := randf() * TAU
					var v := 4.0 + randf() * 13.0
					var life := 70.0 + randf() * 50.0
					parts.append({"x": boss.x + cos(a) * BOSS_R * 0.5, "y": boss.y + sin(a) * BOSS_R * 0.5, "vx": cos(a) * v, "vy": sin(a) * v - 6.0, "g": 0.45,
						"life": life, "max_life": life, "size": 8.0 + randf() * 20.0, "color": Color.html(["8a94b8", "5d668f", "c8d0f0", "ffd21e", "14092e"][i % 5]),
						"rot": randf() * TAU, "rotv": randf_range(-0.35, 0.35), "debris": true})
				parts.append({"x": boss.x, "y": boss.y - BOSS_R, "vx": randf_range(-2.0, 2.0), "vy": -15.0, "g": 0.32, "life": 150.0, "max_life": 150.0,
					"size": 1.0, "color": Color.WHITE, "rot": 0.0, "rotv": 0.17, "hat": true})
			if boss.dead_t == BOSS_END and not p.dead: # beaten: the act is won, as at a flag
				p.won = true
		return
	sim.goal_x = 1e12 # no flag until the boss is beaten
	if not boss.awake:
		if p.x < boss.x0 + TILE:
			return
		boss.awake = true
		boss["shut"] = clock
		sfx.play("slam")
		play_music(level_music())
	# the arena is shut once the fight is on: a gate at its near end, the level's edge at the far one
	var gate: float = boss.x0 - BOSS_R
	if p.x < gate + Sim.R + 8.0:
		p.x = gate + Sim.R + 8.0
		p.xsp = maxf(0.0, p.xsp)
		p.gsp = maxf(0.0, p.gsp)
	if boss.flash > 0:
		boss.flash -= 1
	# roll: faster with every hit taken, turning at walls, drops and the ends of its stretch
	var pace: float = 2.6 + (BOSS_HP - int(boss.hp)) * 0.7
	var way := signf(boss.vx) if boss.vx != 0.0 else -1.0
	if (way < 0.0 and boss.x < boss.x0) or (way > 0.0 and boss.x > boss.x1) or sim.solid(int(boss.x + way * BOSS_R), int(boss.y), "A"):
		way = -way
	boss.vx = way * pace
	boss.x += boss.vx
	boss.ang += boss.vx / BOSS_R
	var floor_y := -1.0
	var yy: float = boss.y + BOSS_R - 48.0
	while yy < boss.y + BOSS_R + 48.0:
		if sim.solid(int(boss.x), int(yy), "A", true):
			floor_y = yy
			break
		yy += 4.0
	if floor_y >= 0.0 and boss.vy >= 0.0 and boss.y + BOSS_R + boss.vy >= floor_y - 4.0:
		boss.y = floor_y - BOSS_R
		boss.vy = 0.0
		boss.grounded = true
		if boss.hp <= 3 and clock % 140 == 0: # hurt, it starts to hop
			boss.vy = -11.0
			boss.grounded = false
	else:
		boss.grounded = false
		boss.vy = minf(boss.vy + 0.5, 14.0)
		boss.y += boss.vy
		if boss.y > float(level["height"]) * TILE: # rolled off the level: back to where it started
			boss.x = boss.home.x
			boss.y = boss.home.y
			boss.vy = 0.0
	# meeting the player
	var gap := Vector2(p.x - boss.x, p.y - boss.y)
	if p.dead or gap.length() > BOSS_R + Sim.R - 6.0:
		return
	var push := gap.normalized() if gap.length() > 0.1 else Vector2.UP
	var fast: float = absf(p.gsp if p.grounded else p.xsp)
	var attack: bool = p.rolling or (p.crouch and p.rev > 0.0) or fast >= RAM or (not p.grounded and p.ysp > 0.0 and gap.y < -BOSS_R * 0.4)
	if boss.flash > 0 or attack:
		if boss.flash == 0:
			boss.hp -= 1
			boss.flash = 50
			score += 500
			sfx.play("badnik_destroyed")
			_burst(p.x - push.x * Sim.R, p.y - push.y * Sim.R, 14, Color.WHITE, 8.0, 20, 6.0)
			if sega.has("blast_f_0"): # a burst of fire where the blow lands
				_sprite_part("blast_f", p.x - push.x * Sim.R * 1.5, p.y - push.y * Sim.R * 1.5, 60.0, -0.5, 3.0)
			if boss.hp <= 0:
				sfx.play("slam")
				play_music(level_music())
				_confetti(boss.x, boss.y)
				for i in 20: # it bursts open: funding for the taking
					var a := PI + (i + 0.5) / 20.0 * PI
					drops.append({"x": boss.x, "y": boss.y - BOSS_R * 0.5, "vx": cos(a) * (3.0 + (i % 4) * 2.0), "vy": sin(a) * 9.0 - 3.0, "life": 420})
		p.x = boss.x + push.x * (BOSS_R + Sim.R) # thrown clear
		p.y = boss.y + push.y * (BOSS_R + Sim.R)
		p.xsp = push.x * 8.0 + boss.vx
		p.ysp = minf(-6.0, push.y * 10.0)
		p.gsp = 0.0
		p.grounded = false
		p.rolling = false
		p.crouch = false
		p.rev = 0.0
		p.ang = 0.0
	elif invuln == 0:
		sim._die("enemy")
	if god and p.dead:
		p.dead = false


## down is held: go down the pipe the player is standing on, if it is one that leads somewhere
func _pipe_check() -> bool:
	var p: Dictionary = sim.p
	if not p.grounded or absf(p.gsp) > 1.5 or p.dead or p.won:
		return false
	var feet: float = p.y + Sim.R
	if in_room:
		if absf(p.x - room_exit.x) < 30.0 and absf(feet - room_exit.y) < 10.0:
			_leave_room()
			return true
		return false
	for w in warps:
		if not w.used and absf(p.x - (w.tx + 1) * TILE) < 30.0 and absf(feet - w.ty * TILE) < 10.0:
			_enter_room(w)
			return true
	return false


## Build the room under a pipe and put the player in it. The room is a level of its own, played
## by a simulation of its own; the act waits as it was. The clocks keep running.
func _enter_room(w: Dictionary) -> void:
	w.used = true
	outer = {"sim": sim, "level": level, "water_y": water_y, "cam": world.cam}
	var rw := maxi(46, int(ceil(view.x / TILE)) + 2)
	var rh := maxi(15, int(ceil(view.y / TILE)))
	room_top = maxi(2, (rh - 13) / 2)
	room_floor = room_top + 10
	var rng := RandomNumberGenerator.new()
	rng.seed = level_no * 131 + int(w.tx)
	var cells := PackedInt32Array()
	cells.resize(rw * rh)
	var things: Array = []
	for y in rh:
		for x in rw:
			if y < room_top or x < 3 or x >= rw - 3 or y > room_floor:
				cells[y * rw + x] = room_ids[0]
			elif y == room_floor:
				cells[y * rw + x] = room_ids[1]
	for k in [0, 1]: # the pipe out, on the floor at the far end
		cells[(room_floor - 2) * rw + rw - 8 + k] = int(names["pipe_%d_0" % k])
		cells[(room_floor - 1) * rw + rw - 8 + k] = int(names["pipe_%d_1" % k])
	room_exit = Vector2((rw - 7) * TILE, (room_floor - 2) * TILE)
	var x := 9
	while x < rw - 14: # ledges with coins on them, coins in rows and arcs on the floor between
		var n := rng.randi_range(4, 6)
		if rng.randf() < 0.55:
			for i in n:
				cells[(room_floor - 3) * rw + x + i] = room_ids[1]
				things.append({"type": "gem", "x": (x + i) * TILE, "y": (room_floor - 4) * TILE})
				if rng.randf() < 0.5:
					things.append({"type": "gem", "x": (x + i) * TILE, "y": (room_floor - 5) * TILE})
		else:
			for i in n:
				things.append({"type": "gem", "x": (x + i) * TILE, "y": (room_floor - 2 - int(round(sin((i + 0.5) / n * PI) * 2.0))) * TILE})
		for i in n:
			things.append({"type": "gem", "x": (x + i) * TILE, "y": (room_floor - 1) * TILE})
		x += n + rng.randi_range(1, 3)
	var decor := PackedInt32Array()
	decor.resize(rw * rh)
	level = {"name": "room", "act": level.get("act", 1), "goal": goal(), "timeLimit": level.get("timeLimit", 120), "theme": level["theme"],
		"width": rw, "height": rh, "terrain": cells, "decor": decor, "objects": things, "props": [],
		"spawn": {"x": 6.0 * TILE, "y": (room_top + 2.0) * TILE}}
	sim = Sim.new()
	sim.setup({"tiles": tiles, "names": names}, level)
	sim.p.gems = outer.sim.p.gems
	water_y = 1e9
	in_room = true
	_room_swap()
	world.cam = Vector2.ZERO
	play_music("underground")


## back up the pipe: the act carries on where it was left, with whatever was collected below
func _leave_room() -> void:
	var got := int(sim.p.gems)
	sim = outer.sim
	level = outer.level
	water_y = outer.water_y
	world.cam = outer.cam
	outer = {}
	in_room = false
	var p: Dictionary = sim.p
	p.gems = got
	p.grounded = false
	p.ysp = -7.0 * Sim.S
	p.y -= 4.0
	_room_swap()
	play_music(level_music())


func _room_swap() -> void:
	drops.clear()
	parts.clear()
	invuln = 0
	player_view.trail.clear()
	_last_y = sim.p.y
	_was_dead = false
	_was_won = false
	sfx.play("speed_chute")


## Back from the special stage: the player is stood on the nearest solid ground to the ring it
## went in by (rings hang in the air, often over a drop), at rest, safe for a moment, and that spot
## becomes the place to come back to after a fall. What was collected is already in the act's funding.
func _back_from_bonus() -> void:
	if bonus_ring == null:
		return
	var ring: Vector2 = bonus_ring
	bonus_ring = null
	var p: Dictionary = sim.p
	var spot = null
	for step in 40: # this column, then one either side, further and further out
		var x: float = ring.x + (((step + 1) / 2) * TILE * (1 if step % 2 == 1 else -1) if step > 0 else 0.0)
		if spot != null or x < TILE or x > (sim.w - 2) * TILE:
			continue
		var y := int(ring.y) - 2 * TILE # from a little above the ring down to the first ground with room over it
		while y < int(ring.y) + 14 * TILE and y < water_y - TILE and (sim.solid(int(x), y, "A", true) or not sim.solid(int(x), y + 4, "A", true)):
			y += 4
		if y < int(ring.y) + 14 * TILE and y < water_y - TILE and not sim.solid(int(x), y - int(Sim.R) * 2, "A"):
			spot = Vector2(x, float(y) - Sim.R - 1.0)
	if spot == null:
		return
	p.x = spot.x
	p.y = spot.y
	p.xsp = 0.0
	p.ysp = 0.0
	p.gsp = 0.0
	p.ang = 0.0
	p.rolling = false
	p.jumping = false
	p.grounded = false
	invuln = 120
	sim.check = {"x": spot.x, "y": spot.y}
	world.cam = Vector2(p.x - view.x * 0.42, p.y - view.y * 0.58)
	player_view.trail.clear()


## into the bonus stage through the giant ring; each act's ring works once
func start_bonus(which: int = 0) -> void:
	phase = "bonus"
	bonus.start(level_no * 7919 + 17 + which)
	sfx.play("special_ring")
	play_music("special")
	player_view.trail.clear()


## Machine parts thrown out of something that blew up: `count` pieces of scrap from the debris
## pack, flying out at up to `speed`, tumbling, falling, and bouncing off the ground once or twice.
func _scrap(x: float, y: float, count: int, speed: float, zoom: float, spread: float = 6.0) -> void:
	if not sega.has("scrap_0"):
		return
	for i in count:
		var a := randf() * TAU
		var v := speed * (0.35 + randf() * 0.65)
		var life := 60.0 + randf() * 50.0
		parts.append({"x": x + cos(a) * spread, "y": y + sin(a) * spread, "vx": cos(a) * v, "vy": sin(a) * v * 0.8 - speed * 0.45, "g": 0.42,
			"life": life, "max_life": life, "size": zoom if zoom <= 2.0 or i % 2 == 0 else 2.0, "color": Color.WHITE, # whole pixels only, like every sprite
			"rot": randf() * TAU, "rotv": randf_range(-0.4, 0.4), "scrap": randi() % SCRAPS, "hops": 3})


func _start_run() -> void:
	if level_no != 0 or sim.frame > 0:
		load_level(0)
	funding = 0
	run_time = 0
	lives = LIVES
	run_clean = not use_bot
	_start_act()


func _skip_level(by: int) -> void:
	run_clean = false
	load_level(level_no + by)


## start the act again without winding its clock back
func _restart_act() -> void:
	if in_room:
		_leave_room()
	var t := play_time
	_start_act()
	play_time = t


## The run is over. Only funding from finished acts counts; it is ranked if the run was played
## straight (no bot, no level skipping).
func _game_over(reason: String) -> void:
	phase = "over"
	phase_t = 0
	skip = false
	over_reason = reason
	final_funding = funding
	final_frames = run_time
	new_rank = scores.rank(final_funding, final_frames) if run_clean else -1
	sfx.play("ring_loss")


func _to_title() -> void:
	load_level(0)
	funding = 0
	run_time = 0
	lives = LIVES
	new_rank = -1
	phase = "title"
	phase_t = 0
	play_music(TITLE_MUSIC)


func _run_end_tick() -> void:
	phase_t += 1
	match phase:
		"over": # hold the result, then initials if it made the board
			if (skip and phase_t > 90) or phase_t > 420:
				phase = "enter" if new_rank >= 0 else "board"
				phase_t = 0
				entry = [0, 0, 0]
				entry_pos = 0
				_held = [true, true, true, true] # buttons held from play do not count as presses
		"enter":
			var k := _keys()
			var hit := [false, false, false, false]
			var any := false
			for i in 4:
				hit[i] = k[i] and not _held[i]
				any = any or k[i]
			_repeat = _repeat + 1 if any else 0
			if _repeat > 24 and _repeat % 6 == 0: # holding left or right runs through the letters
				hit[0] = hit[0] or k[0]
				hit[1] = hit[1] or k[1]
			_held = k
			if hit[0] or hit[1]:
				entry[entry_pos] = posmod(int(entry[entry_pos]) + (1 if hit[1] else -1), 26)
				sfx.play("point_add")
			elif hit[3] and entry_pos > 0:
				entry_pos -= 1
			elif hit[2]:
				entry_pos += 1
				sfx.play("checkpoint")
			if entry_pos >= 3 or phase_t > 45 * 60: # done, or left alone for 45 seconds
				entry_pos = mini(entry_pos, 2)
				new_rank = scores.add("%c%c%c" % [65 + int(entry[0]), 65 + int(entry[1]), 65 + int(entry[2])], final_funding, final_frames)
				phase = "board"
				phase_t = 0
				sfx.play("tally")
		"board":
			if (skip and phase_t > 45) or phase_t > 15 * 60:
				_to_title()
	skip = false


func _start_act() -> void:
	phase = "intro"
	play_music(level_music())
	skip = false
	phase_t = 0
	score = 0
	play_time = 0
	tally = {}


## bonus for finishing quickly, by seconds taken
func _time_bonus(frames: int) -> int:
	var s := frames / 60.0
	for row in [[30, 50000], [45, 10000], [60, 5000], [90, 4000], [120, 3000], [180, 2000], [240, 1000], [300, 500]]:
		if s < row[0]:
			return row[1]
	return 0


func _take(key: String) -> int:
	var n: int = mini(int(tally[key]), 100)
	tally[key] -= n
	tally.total += n
	score = tally.total
	return n


# ---- visual effects driven by sim events: particles and squash-and-stretch -------------------

func _burst(x: float, y: float, n: int, color: Color, speed: float, life: int = 24, size: float = 4.0, up: bool = false, grav: float = 0.0) -> void:
	for i in n:
		var a := -PI * (0.15 + 0.7 * randf()) if up else randf() * TAU
		var v := speed * (0.4 + randf() * 0.6)
		parts.append({"x": x, "y": y, "vx": cos(a) * v, "vy": sin(a) * v, "g": grav, "life": float(life), "max_life": float(life), "size": size, "color": color})


## the player bursts into paper confetti
func _confetti(x: float, y: float) -> void:
	for i in 150:
		var a := randf() * TAU
		var v := 3.0 + randf() * 11.0
		var life := 50.0 + randf() * 40.0
		parts.append({"x": x, "y": y, "vx": cos(a) * v, "vy": sin(a) * v - 4.0, "g": 0.3, "life": life, "max_life": life,
			"size": 9.0 + randf() * 10.0, "color": Color.html(CONFETTI[randi() % CONFETTI.size()]), "spin": randf_range(-0.4, 0.4), "turn": randf() * TAU})


func _effects() -> void:
	var p: Dictionary = sim.p
	var col: Dictionary = theme["colors"]
	# squash and stretch: one springy value; positive stretches along an axis, negative squashes
	if p.dead and not _was_dead:
		if not use_bot:
			lives -= 1
		sfx.play("party_horn") # the owner's party horn, to go with the confetti
		_confetti(p.x, p.y)
	if _last_y < water_y and p.y >= water_y and not p.won: # into the water
		sfx.play("water")
		_burst(p.x, water_y, 16, Color.html(col["bgWaterL"]), 9.0, 30, 6.0, true, 0.45)
		_burst(p.x, water_y, 8, Color.WHITE, 6.0, 24, 4.0, true, 0.45)
	_last_y = p.y
	if p.won and not _was_won:
		sfx.play("special_ring")
	_was_dead = p.dead
	_was_won = p.won
	for e in sim.events:
		if e.type == "check":
			check_at[int(e.x)] = clock
		if e.type == "rev": # the rev climbs in pitch as it charges
			sfx.play("spin", 1.0 + p.rev / Sim.REV_MAX * 0.6)
		elif EVENT_SOUNDS.has(e.type):
			var near: bool = absf(e.x - p.x) < view.x # machines are only heard on screen
			if near or not (e.type in ["vent", "slam"]):
				sfx.play(EVENT_SOUNDS[e.type], 1.0, 0.0, 60 if e.type == "gem" else 0)
		score += int({"gem": 10, "bop": 100, "bonus": 50, "brick": 10}.get(e.type, 0))
		match e.type:
			"land":
				morph.vel -= 0.16
				_burst(e.x, e.y, 5, Color.html(col["white"]), 3.2, 14, 5.0, true)
			"boost", "spring":
				morph.vel += 0.12
				_burst(e.x, e.y, 10, Color.html(col["yellow"]), 8.0, 16)
			"bop":
				morph.vel -= 0.1
				if not sega.has("boom_0"):
					_burst(e.x, e.y, 10, Color.html(col["foeL"]), 6.0, 22, 5.0)
				else: # explosion, with the points floating up out of it
					var under := -1.0 # an enemy on the ground goes up in a column of fire from the ground
					for dy in range(8, 56, 8):
						if under < 0.0 and sim.solid(int(e.x), int(e.y) + dy, "A", true):
							under = e.y + dy
					if under >= 0.0 and sega.has("blast_g_0"):
						_sprite_part("blast_g", e.x, under, 58.0, 0.0, 2.0)
					elif sega.has("blast_m_0"):
						_sprite_part("blast_m", e.x, e.y, 56.0, -0.3, 2.5)
					else:
						_sprite_part("boom", e.x, e.y, 20.0, 0.0)
					_sprite_part("pts", e.x, e.y - 20.0, 44.0, -1.6)
				_scrap(e.x, e.y, 6, 7.0, 2.0)
			"gem":
				if not sega.has("spark_0"):
					_burst(e.x, e.y, 6, Color.html(col["gemL"]), 4.4, 18)
				else:
					_sprite_part("spark", e.x, e.y, 16.0, 0.0)
			"brick":
				_burst(e.x, e.y, 8, Color.html(col["brick"]), 8.0, 40, 6.0, true, 0.7)
			"bonus":
				parts.append({"x": e.x, "y": e.y - TILE, "vx": 0.0, "vy": -6.0, "g": 0.4, "life": 26.0, "max_life": 26.0, "gem": true, "size": 0.0, "color": Color.WHITE})
			"dash":
				morph.vel += 0.2
				_burst(e.x, e.y, 14, Color.html(col["white"]), 10.0, 20, 5.0, true)
			"rev":
				_burst(e.x - float(p.face) * TILE * 0.3, e.y, 4, Color.html(col["white"]), 4.8, 12, 4.0, true)
			"check":
				_burst(e.x, e.y, 14, Color.html(col["yellow"]), 6.0, 34, 4.0, true, 0.2)
	sim.events.clear()
	if p.jumping and not morph.was_jumping:
		morph.vel += 0.11
	if not p.grounded and morph.was_grounded and not p.jumping:
		morph.vel += 0.04
	morph.was_jumping = p.jumping
	morph.was_grounded = p.grounded
	var sp := Vector2(p.xsp, p.ysp).length() / TILE
	var target := minf(0.07, absf(p.gsp) / TILE * 0.12) if p.grounded else minf(0.2, sp * 0.3)
	if p.crouch: # crouching squashes, more as the spin dash charges
		target = -0.14 - p.rev / TILE * 0.08
	morph.vel += (target - morph.v) * 0.22
	morph.vel *= 0.7
	morph.v = clampf(morph.v + morph.vel, -0.32, 0.3)
	var rad := deg_to_rad(p.ang)
	var want := atan2(p.ysp, p.xsp)
	if p.grounded:
		want = (-rad - PI / 2.0) if morph.v < 0.0 else -rad
	var d: float = want - morph.axis
	d = atan2(sin(2.0 * d), cos(2.0 * d)) / 2.0 # an axis has no direction: turn the short way
	morph.axis += d * (0.5 if p.grounded else 0.3)
	var speed: float = (p.gsp if p.grounded else p.xsp) / TILE
	morph.lean += (clampf(speed * 0.55, -0.2, 0.2) * signf(p.face) * signf(p.face) - morph.lean) * 0.2
	var lag := 0.0 if p.grounded else clampf(-p.ysp / TILE * 0.5, -0.18, 0.18)
	morph.lag += (lag - morph.lag) * 0.25

	for i in range(parts.size() - 1, -1, -1):
		var q: Dictionary = parts[i]
		q.x += q.vx
		q.y += q.vy
		q.vy += q.g
		if q.has("hops") and q.hops > 0 and q.vy > 0.0 and sim.solid(int(q.x), int(q.y) + 6, "A", true): # scrap bounces
			q.hops -= 1
			q.vy *= -0.5
			q.vx *= 0.7
			q.rotv *= 0.6
		if q.has("rotv"): # debris tumbles
			q.rot += q.rotv
		if q.has("spin"): # confetti: air drag, a slow fall, and a tumble
			q.vx *= 0.96
			q.vy = minf(q.vy * 0.97, 3.2)
			q.turn += q.spin
		q.life -= 1.0
		if q.life <= 0.0:
			parts.remove_at(i)
	var trail: Array = player_view.trail
	trail.append({"x": p.x, "y": p.y, "ang": p.ang, "grounded": p.grounded, "face": p.face, "rolling": p.rolling and not p.dead, "fast": not p.dead and absf(p.gsp if p.grounded else p.xsp) > 0.5 * TILE})
	if trail.size() > 12:
		trail.pop_front()


# ---- debugging: `godot --path godot -- --shot=out.png [--frames=240] [--level=3] [--bot] [--nocrt]`
# plays for a while, saves what is on screen and quits. Used to check rendering from the command line.
var _shot_args := {}
var _shot_ready := false

func _debug_shot() -> void:
	if not _shot_ready:
		_shot_ready = true
		for a in OS.get_cmdline_user_args():
			var kv: PackedStringArray = a.trim_prefix("--").split("=")
			_shot_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
		if _shot_args.has("level"):
			load_level(int(_shot_args["level"]))
		if _shot_args.has("bot"):
			use_bot = true
		if _shot_args.has("nocrt"):
			_set_crt(false)
		if _shot_args.has("look"): # --look=x,y: hold the camera on a spot (pixels)
			world.look = Vector2(float(_shot_args["look"].split(",")[0]), float(_shot_args["look"].split(",")[1]))
		if _shot_args.has("end"): # --end=<funding>: jump to the end-of-run screens
			funding = int(_shot_args["end"])
			run_time = 7 * 3600 + 1234
			run_clean = true
			scores.persist = false
			_game_over("OUT OF TIME")
	if _shot_args.has("bonus") and clock >= int(_shot_args["bonus"]): # --bonus=<frame>: into the bonus stage then
		_shot_args.erase("bonus")
		start_bonus()
	if _shot_args.has("cmd") and clock >= 10: # --cmd="a;b": console commands, run early on
		for c in String(_shot_args["cmd"]).split(";"):
			console.run(c)
		_shot_args.erase("cmd")
	if _shot_args.has("console") and clock >= 150: # --console: open it with /help up, then shoot (the clock stops under it)
		if not console.open:
			console.toggle()
			console.run("/help")
			_shot_args["console"] = str(Engine.get_process_frames() + 12)
		elif Engine.get_process_frames() >= int(_shot_args["console"]):
			_shot_args["frames"] = "0"
	if _shot_args.has("bosskill") and clock >= int(_shot_args["bosskill"]) and boss != null: # --bosskill=<frame>: the boss dies then
		_shot_args.erase("bosskill")
		boss.awake = true
		boss.hp = 0
	if _shot_args.has("die") and clock >= int(_shot_args["die"]): # --die=<frame>: kill the player then
		_shot_args.erase("die")
		sim._die("test")
	if _shot_args.has("shot") and clock >= int(_shot_args.get("frames", "240")):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot_args["shot"])
		get_tree().quit()
