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
var bot := Bot.new()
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
# Optional sprite packs (godot/assets/sega and godot/assets/smw): when one is there, its sprites
# replace the game's own art for those things. sega maps a sprite name to [x, y, w, h, texture].
const PACKS := ["sega", "smw"]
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
const KEEP := ["game_over", "time_over", "pts_"]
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
var ring_pos = null
var ring_used := false
var bonus: Node2D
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


func load_level(n: int) -> void:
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
	ring_pos = null
	ring_used = false
	drops.clear()
	invuln = 0
	check_at.clear()
	var best_y := 1e9
	for o in level["objects"]: # the highest coin between 45% and 70% of the way along
		if o["type"] == "gem" and float(o["x"]) > lw * TILE * 0.45 and float(o["x"]) < lw * TILE * 0.7 and float(o["y"]) < best_y:
			best_y = float(o["y"])
			ring_pos = Vector2(float(o["x"]) + TILE / 2.0, float(o["y"]) - TILE * 0.5)
	sim = Sim.new()
	sim.setup({"tiles": tiles, "names": names}, level)
	bot = Bot.new()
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
			bot = Bot.new()
			_restart_act()
		KEY_N:
			_skip_level(1)
		KEY_P:
			_skip_level(-1)
		KEY_B:
			use_bot = not use_bot
			run_clean = false
			bot = Bot.new()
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
			bot = Bot.new()
		"crt":
			_set_crt(not crt_on)
		"restart":
			sim.reset(false)
			bot = Bot.new()
			_restart_act()


func _physics_process(_delta: float) -> void:
	if sim == null:
		return
	clock += 1
	anim_tick = clock / 5
	var p: Dictionary = sim.p
	if phase == "title": # waiting on the title screen; the scenery keeps moving
		phase_t += 1
		return
	if phase == "intro": # the title card holds the player still
		phase_t += 1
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
		return
	if ring_pos != null and not ring_used and not use_bot and not p.dead and not p.won and Vector2(p.x, p.y).distance_to(ring_pos) < 58.0:
		start_bonus()
		return
	if p.won and phase != "tally" and int(p.gems) < goal():
		_game_over("FUNDING GOAL MISSED: %s OF %s" % [money(int(p.gems)), money(goal())])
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
			drops.clear()
			invuln = 0
			sim.reset(true)
			bot = Bot.new()
			wait = 0
			player_view.trail.clear()
	elif use_bot:
		play_time += 1
		run_time += 1
		var keys := bot.input(sim)
		sim.step(keys[0], keys[1], keys[2], keys[3])
	else:
		play_time += 1
		run_time += 1
		var k := _keys()
		sim.step(k[0], k[1], k[2], k[3])
		_hurt_check()
	_effects()


func _process(_delta: float) -> void:
	if sim == null:
		return
	_debug_shot()
	var p: Dictionary = sim.p
	fund_hud.visible = phase in ["play", "tally"]
	var fs := 1.0 if view.y > view.x else 0.8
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
		for sprite in frames:
			table[sprite] = [frames[sprite][0], frames[sprite][1], frames[sprite][2], frames[sprite][3], tex]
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
func _sprite_part(kind: String, x: float, y: float, life: float, vy: float) -> void:
	parts.append({"x": x, "y": y, "vx": 0.0, "vy": vy, "g": 0.0, "life": life, "max_life": life, "sprite": kind, "size": 0.0, "color": Color.WHITE})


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
	if act >= 3:
		return BOSS_MUSIC[(level_no / 3) % BOSS_MUSIC.size()]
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
	if invuln > 0:
		invuln -= 1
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


## into the bonus stage through the giant ring; each act's ring works once
func start_bonus() -> void:
	ring_used = true
	phase = "bonus"
	bonus.start(level_no * 7919 + 17)
	sfx.play("special_ring")
	play_music(BOSS_MUSIC[2])
	player_view.trail.clear()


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
					_sprite_part("boom", e.x, e.y, 20.0, 0.0)
					_sprite_part("pts", e.x, e.y - 20.0, 44.0, -1.6)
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
	if _shot_args.has("die") and clock >= int(_shot_args["die"]): # --die=<frame>: kill the player then
		_shot_args.erase("die")
		sim._die("test")
	if _shot_args.has("shot") and clock >= int(_shot_args.get("frames", "240")):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot_args["shot"])
		get_tree().quit()
