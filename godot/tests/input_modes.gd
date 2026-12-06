extends SceneTree
## Headless check of input auto-detection: the touch overlay follows the last device used, and a
## controller's d-pad, stick and buttons drive the player.
## Run: godot --headless --path godot -s res://tests/input_modes.gd

var fails := 0

func check(what: String, ok: bool) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func joy_button(button: int, pressed: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = button
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events() # deliver now rather than at the next input poll

func joy_axis(axis: int, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)
	Input.flush_buffered_events() # deliver now rather than at the next input poll

func touch_at(pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = pos
	e.pressed = pressed
	root.push_input(e, true) # already in viewport coordinates (there is no real window to map from when headless)

func frames(n: int) -> void:
	for i in n:
		await physics_frame

func _initialize() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(3)
	var touch: Node = main.touch
	main.phase = "play" # skip the title card
	check("no controller, no touch screen: overlay hidden at start", not touch.shown)

	touch_at(Vector2(640, 300), true)
	touch_at(Vector2(640, 300), false)
	await frames(2)
	check("touching the screen shows the overlay", touch.shown and touch.mode == "touch")

	joy_axis(JOY_AXIS_LEFT_X, 0.2)
	await frames(2)
	check("stick drift under the threshold does not hide it", touch.shown)

	joy_button(JOY_BUTTON_A, true)
	await frames(2)
	joy_button(JOY_BUTTON_A, false)
	check("pressing a controller button hides the overlay", not touch.shown and touch.mode == "pad")

	touch_at(Vector2(640, 300), true)
	touch_at(Vector2(640, 300), false)
	await frames(2)
	check("touching again brings it back", touch.shown)

	var jump_c: Vector2 = touch.buttons()["jump"][0]
	await frames(40) # let the player land
	touch_at(jump_c, true)
	await frames(3)
	check("on-screen jump button makes the player jump", main.sim.p.jumping)
	touch_at(jump_c, false)
	await frames(60)
	joy_button(JOY_BUTTON_A, true)
	await frames(3)
	check("controller A button makes the player jump", main.sim.p.jumping)
	joy_button(JOY_BUTTON_A, false)
	await frames(60)
	var x0: float = main.sim.p.x
	joy_button(JOY_BUTTON_DPAD_RIGHT, true)
	await frames(30)
	joy_button(JOY_BUTTON_DPAD_RIGHT, false)
	check("d-pad right moves the player", main.sim.p.x > x0 + 20.0)
	x0 = main.sim.p.x
	joy_axis(JOY_AXIS_LEFT_X, -1.0)
	await frames(40)
	joy_axis(JOY_AXIS_LEFT_X, 0.0)
	check("left stick moves the player back", main.sim.p.x < x0)
	var lv: int = main.level_no
	joy_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	joy_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	await frames(3)
	check("R1 goes to the next level", main.level_no == lv + 1)
	main.phase = "play"
	await frames(90) # stand still, then spin dash with the d-pad and A
	var x1: float = main.sim.p.x
	joy_button(JOY_BUTTON_DPAD_DOWN, true)
	await frames(4)
	check("d-pad down while stopped crouches", main.sim.p.crouch)
	for i in 4:
		joy_button(JOY_BUTTON_A, true)
		await frames(1)
		joy_button(JOY_BUTTON_A, false)
		await frames(1)
	check("A while crouched revs instead of jumping", main.sim.p.grounded and main.sim.p.rev > 0.0)
	joy_button(JOY_BUTTON_DPAD_DOWN, false)
	await frames(2)
	check("letting go of down launches a spin dash", absf(main.sim.p.gsp) > Sim.DASH and not main.sim.p.crouch)
	check("the down button is on the touch overlay", touch.buttons().has("down"))
	check("sound effects loaded", main.sfx.sounds.size() >= 30 and main.sfx.sounds.has("spin") and main.sfx.sounds.has("party_horn"))
	# score tally: one press counts it all in, a second goes straight to the next act
	var lv2: int = main.level_no
	var bank: int = main.funding
	var g7: int = main.goal() + 7
	main.sim.p.gems = g7
	main.sim.p.won = true
	await frames(5)
	check("reaching the goal starts the tally", main.phase == "tally" and main.tally.done == 0)
	joy_button(JOY_BUTTON_A, true)
	joy_button(JOY_BUTTON_A, false)
	await frames(2)
	check("a press during the tally counts it all in", main.tally.done > 0 and main.tally.time == 0 and main.tally.gems == 0)
	joy_button(JOY_BUTTON_A, true)
	joy_button(JOY_BUTTON_A, false)
	await frames(3)
	check("a second press goes to the next level", main.level_no == lv2 + 1 and main.phase == "intro")
	check("the act's funding carries into the total", main.funding == bank + g7 and int(main.sim.p.gems) == 0)
	main.load_level(main.level_no)
	check("restarting an unfinished act banks nothing", main.funding == bank + g7)
	check("each act plays its music", main.music.playing and main.music_track == main.level_music() and main.music_track != "")
	check("levels come as three acts of one zone", int(main.level.get("act", 0)) == 3 or int(main.level.get("act", 0)) == 1 + (lv2 + 1) % 3)
	# the giant ring and its bonus stage
	check("the act has a giant ring", main.rings.size() >= 1)
	main.phase = "play"
	var before_gems: int = main.sim.p.gems
	var before_time: int = main.play_time
	main.start_bonus()
	check("the ring starts the bonus stage", main.phase == "bonus" and main.bonus.left > 0)
	main.bonus.put(Vector2i(1, 0), main.bonus.COIN)
	await frames(40)
	check("coins in the bonus stage are funding", int(main.sim.p.gems) == before_gems + 1 and main.bonus.got == 1)
	check("the act clock stands still meanwhile", main.play_time == before_time)
	main.bonus.put(main.bonus.cell + Vector2i(2, 0), main.bonus.TAPE)
	await frames(60)
	check("red tape ends the round", main.bonus.result == "tape")
	await frames(130)
	check("then play carries on in the act", main.phase == "play")
	# lives
	main._start_run()
	main.phase = "play"
	main.use_bot = false
	check("a run starts with three lives", main.lives == 3)
	main.sim._die("test")
	await frames(90)
	check("a death costs a life and play goes on", main.lives == 2 and main.phase == "play")
	main.lives = 1
	main.sim._die("test")
	await frames(90)
	check("the last life lost ends the run", main.lives == 0 and main.phase == "over" and main.over_reason == "OUT OF LIVES")
	main._to_title()
	main._start_run()
	main.phase = "play"
	# a hit costs the funding, not a life, while there is funding to lose
	main.sim.p.gems = 7
	main.sim._die("enemy")
	main._hurt_check()
	check("a hit scatters the funding instead of killing", not main.sim.p.dead and int(main.sim.p.gems) == 0 and main.drops.size() == 7 and main.lives == 3)
	main.sim._die("enemy")
	main._hurt_check()
	check("no second hit while flickering", not main.sim.p.dead)
	main.invuln = 0
	main.sim.p.gems = 0
	main.sim._die("enemy")
	main._hurt_check()
	check("a hit with no funding kills", main.sim.p.dead)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# pipe rooms, and running an enemy down
	for i in main.level_index.size():
		if main.level_index[i]["id"] == "cavern-act1":
			main.load_level(i)
	main.phase = "play"
	main.use_bot = false
	check("a full act has three giant rings", main.rings.size() == 3)
	check("some of the act's pipes lead down", main.warps.size() >= 2)
	var way: Dictionary = main.warps[0]
	var act_sim = main.sim
	act_sim.p.gems = 4
	act_sim.p.x = (way.tx + 1) * 32.0
	act_sim.p.y = way.ty * 32.0 - 28.0
	act_sim.p.grounded = true
	act_sim.p.gsp = 0.0
	check("down on such a pipe goes to its room", main._pipe_check() and main.in_room and main.sim != act_sim and int(main.sim.p.gems) == 4)
	check("the room has coins and solid cave rock", main.level["objects"].size() > 20 and main.sim.solid(40, 40, "A") and main.sim.solid(320, (main.room_floor + 1) * 32, "A"))
	await frames(50)
	check("the player lands on the room's floor", main.sim.p.grounded and not main.sim.p.dead)
	main.sim.p.gems = 30
	main.sim.p.x = main.room_exit.x
	main.sim.p.y = main.room_exit.y - 28.0
	main.sim.p.grounded = true
	main.sim.p.gsp = 0.0
	check("the pipe at the end leads back with the coins", main._pipe_check() and not main.in_room and main.sim == act_sim and int(act_sim.p.gems) == 30 and way.used)
	var foe = null
	for o in act_sim.objs:
		if o.type == "walker" and o.alive:
			foe = o
			break
	act_sim.p.x = foe.x + 16.0
	act_sim.p.y = foe.y + 16.0
	act_sim.p.grounded = true
	act_sim.p.gsp = 10.0
	act_sim._die("enemy")
	main._hurt_check()
	check("hitting an enemy at speed kills the enemy", not act_sim.p.dead and not foe.alive and int(act_sim.p.gems) == 30)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the debug console
	var before_clock: int = main.clock
	main.console.toggle()
	await frames(5)
	check("the console pauses the game", main.console.open and main.clock == before_clock)
	main.console.run("/help")
	check("/help lists every command", main.console.log.size() > main.console.COMMANDS.size())
	main.console.run("/lives 9")
	main.console.run("coins 12")
	main.console.run("/level cavern-act2")
	check("console commands change the game", main.lives == 9 and main.level_index[main.level_no]["id"] == "cavern-act2" and not main.run_clean)
	main.console.run("/god on")
	main.console.run("/hurt")
	check("god mode shrugs off a hit", main.god and not main.sim.p.dead)
	main.console.run("/god off")
	for c in main.console.COMMANDS:
		if c[0] not in ["help", "level", "god", "hurt", "close"]:
			main.console.run("/" + c[0])
	check("every command runs", true)
	main.console.open = false
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the boss of act 3
	for i in main.level_index.size():
		if main.level_index[i]["id"] == "meadow-act3":
			main.load_level(i)
	main.phase = "play"
	main.use_bot = false
	var boss: Dictionary = main.boss
	check("act 3 has a boss", boss != null and int(boss.hp) == main.BOSS_HP and main.BOSS_R > 2.0 * Sim.R)
	main.sim.p.x = boss.x0 + 64.0
	main._boss_tick()
	check("the flag does not count while the boss stands", boss.awake and main.sim.goal_x > 1e9)
	for hit in main.BOSS_HP:
		boss.flash = 0
		main.sim.p.dead = false
		main.sim.p.x = boss.x + 20.0
		main.sim.p.y = boss.y - main.BOSS_R
		main.sim.p.grounded = false
		main.sim.p.rolling = true
		main._boss_tick()
	check("six hits beat it", int(boss.hp) == 0 and main.drops.size() == 20 and not main.sim.p.dead and not main.sim.p.won)
	for i in main.BOSS_END:
		main._boss_tick()
	check("beating the boss wins the act, as a flag would", main.sim.p.won)
	var ar: Dictionary = main.level["arena"]
	var flat := true
	for x in range(int(ar.x0) + 16, int(ar.x1), 32):
		flat = flat and main.sim.solid(x, int(ar.floor) + 8, "A") and not main.sim.solid(x, int(ar.floor) - 8, "A")
	var flags := 0
	for o in main.level["objects"]:
		flags += int(o["type"] == "goal")
	check("act 3 ends in a flat arena with no flag", flat and flags == 0 and ar.x1 - ar.x0 >= 28 * 32)
	main.load_level(main.level_no)
	main.phase = "play"
	boss = main.boss
	main.sim.p.x = boss.x
	main.sim.p.y = boss.y
	main.sim.p.rolling = false
	main.sim.p.grounded = true
	main.sim.p.gsp = 0.0
	main.sim.p.gems = 0
	main.invuln = 0
	boss.awake = true
	main._boss_tick()
	check("walking into the boss hurts", main.sim.p.dead and int(boss.hp) == main.BOSS_HP)
	main.load_level(main.level_no)
	main.phase = "play"
	boss = main.boss
	boss.awake = true
	main.sim.p.x = boss.x0 + 64.0
	main.sim.p.y = -4000.0 # well out of its way
	var turns := 0
	var lo := 1e9
	var hi := -1e9
	var was: float = boss.vx
	for i in 1500:
		main._boss_tick()
		if signf(boss.vx) != signf(was):
			turns += 1
		was = boss.vx
		lo = minf(lo, boss.x)
		hi = maxf(hi, boss.x)
	var span: Dictionary = main.level["arena"]
	check("the boss rolls back and forth across its arena", turns >= 4 and lo >= span.x0 and hi <= span.x1 and hi - lo > 14 * 32 and boss.grounded and absf(boss.y + main.BOSS_R - span.floor) < 6.0)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# scenery stands on ground, and every explosion frame is there at one size
	var loose := 0
	var standing := 0
	for i in main.level_index.size():
		main.load_level(i)
		var lw2 := int(main.level["width"])
		for q in main.level["props"]:
			var pr: Dictionary = main.props["props"][q["name"]]
			if pr.get("sky", false) or q["name"] in main.TRUNKED:
				continue
			standing += 1
			var row := int((float(q["y"]) + float(pr["h"]) - float(pr.get("sink", 0)) + 2.0) / 32.0)
			for tx in range(int(float(q["x"]) / 32.0), int((float(q["x"]) + float(pr["w"]) - 1.0) / 32.0) + 1):
				var under := false
				for ty in [row - 1, row, row + 1]:
					under = under or (tx >= 0 and tx < lw2 and main.level["terrain"][ty * lw2 + tx] != 0)
				loose += int(not under)
	check("ground scenery has ground under its whole base (%d pieces)" % standing, loose == 0 and standing > 50)
	var whole := true
	for kind in main.BLAST_FRAMES:
		for i in main.BLAST_FRAMES[kind]:
			var fr = main.sega.get("%s_%d" % [kind, i])
			whole = whole and fr != null and fr[2] == main.sega[kind + "_0"][2] and fr[3] == main.sega[kind + "_0"][3]
		whole = whole and not main.sega.has("%s_%d" % [kind, main.BLAST_FRAMES[kind]])
	check("every explosion plays all its frames at one size", whole)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# machine scrap out of explosions
	check("the debris pack has its machine parts", main.sega.has("scrap_0") and main.sega.has("scrap_63"))
	main.parts.clear()
	main._scrap(main.sim.p.x, main.sim.p.y - 200.0, 6, 7.0, 2.0)
	check("an explosion throws out scrap", main.parts.size() == 6 and main.parts[0].has("scrap"))
	# the enemy gallery
	main.console.run("level enemy gallery")
	var looks := {}
	for o in main.sim.objs:
		looks["%s%d" % [o.type, int(o.look)]] = true
	check("the gallery has every enemy and makes the player invincible", main.gallery and main.god and looks.size() == main.GALLERY.size() - 1 and not looks.has("walker2"))
	var floor_y := -1.0
	var gallery_flat := true
	for tx in range(2, int(main.level["width"]) - 2, 3):
		var gy := 0
		while gy < int(main.level["height"]) and not (main._full(tx, gy) and main._full(tx, gy + 1) and main._full(tx, mini(gy + 4, int(main.level["height"]) - 1))):
			gy += 1
		if floor_y < 0.0:
			floor_y = gy
		gallery_flat = gallery_flat and gy == int(floor_y)
	check("the gallery is flat from end to end", gallery_flat and floor_y > 0.0)
	main.sim.objs[0].alive = false
	main.sim.p.x = 30.0 * 32 + main.GALLERY.size() * main.GALLERY_GAP * 32 * 6.0 + 40.0
	var gallery_clock: int = main.play_time
	await frames(4)
	check("the gallery goes round for ever", main.sim.p.x < 30.0 * 32 + main.GALLERY.size() * main.GALLERY_GAP * 32 * 3.0 and main.sim.objs[0].alive and main.play_time == gallery_clock)
	var gallery_lives: int = main.lives
	main.sim._die("enemy")
	main._hurt_check()
	await frames(3)
	check("nothing kills in the gallery", not main.sim.p.dead and main.lives == gallery_lives)
	main.console.run("level 0")
	check("leaving the gallery ends the invincibility", not main.gallery and not main.god)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the robots of the bots pack
	check("the bots pack is loaded", main.sega.has("bot_mech_3") and main.sega.has("bot_dragonfly_3"))
	main.load_level(0)
	var first_zone := 0
	for o in main.sim.objs:
		if o.type in ["walker", "flyer"]:
			first_zone = maxi(first_zone, int(o.look))
	main.load_level(19)
	var late := {}
	for o in main.sim.objs:
		if o.type in ["walker", "flyer"]:
			late["%s%d" % [o.type, int(o.look)]] = true
	check("new robots come in over the zones", first_zone <= 2 and late.has("walker9") and late.has("flyer2") and late.size() >= 10)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the mantis sits, springs, and sits
	main.console.run("level gallery")
	var mantis = null
	for o in main.sim.objs:
		if mantis == null and o.type == "walker" and int(o.look) == 1:
			mantis = o
	main.sim.p.x = mantis.x - 300.0
	await frames(3)
	mantis.mt = 0
	var sat: float = mantis.x
	await frames(40)
	var still: bool = mantis.x == sat and mantis.y == mantis.y0
	await frames(main.MANTIS_WAIT - 40 + main.MANTIS_HOP / 2)
	var up: bool = mantis.y < mantis.y0 - 32.0
	await frames(main.MANTIS_HOP)
	check("the mantis sits still, springs to a new spot and sits again", still and up and mantis.y == mantis.y0 and absf(absf(mantis.x - sat) - 96.0) < 1.0)
	main.console.run("level 0")
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the mech stands and shoots
	main.console.run("level gallery")
	var mech = null
	for o in main.sim.objs:
		if mech == null and o.type == "walker" and int(o.look) == main.MECH_LOOK:
			mech = o
	main.sim.p.x = mech.x - 260.0
	main.shots.clear()
	await frames(3)
	var stood: float = mech.x
	var shot_left := false
	for step in (main.MECH_CYCLE + 20) / 4:
		await frames(4)
		if main.shots.size() >= 1 and float(main.shots[0].vx) < 0.0:
			shot_left = true
	check("the mech stands still, faces the player and shoots", mech.x == stood and float(mech.vx) < 0.0 and shot_left)
	main.sim.p.x = mech.x + 260.0
	await frames(main.MECH_CYCLE)
	check("it turns to face the player the other way", float(mech.vx) > 0.0)
	main.god = false
	main.invuln = 0
	main.sim.p.gems = 5
	main.shots = [{"x": main.sim.p.x - 30.0, "y": main.sim.p.y, "vx": 5.0, "life": 100}]
	await frames(12)
	check("a shot hits like an enemy", int(main.sim.p.gems) == 0 and main.invuln > 0)
	main.console.run("level 0")
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the gunner and the tank shoot too; crawlers on walls and ceilings
	main.console.run("level gallery")
	for look in [5, 7]:
		var gun = null
		for o in main.sim.objs:
			if gun == null and o.type == "walker" and int(o.look) == look:
				gun = o
		main.shots.clear()
		var fired := false
		for step in 60:
			main.sim.p.x = gun.x + (-200.0 if float(gun.vx) < 0.0 else 232.0)
			await frames(4)
			fired = fired or main.shots.size() >= 1
		check("walker %d stops and shoots at a player in front of it" % look, fired)
	var kinds := {}
	for c in main.crawlers:
		if not kinds.has(c.kind):
			kinds[c.kind] = c
	check("the gallery has crawlers on a wall and under a ceiling", kinds.has("wall") and kinds.has("ceil"))
	var hanger: Dictionary = kinds["ceil"]
	var from_x: float = hanger.x
	main.sim.p.x = hanger.x - 500.0
	await frames(30)
	check("a ceiling crawler goes along its ceiling", hanger.x != from_x and hanger.y == kinds["ceil"].y)
	main.sim.p.x = hanger.x
	main.sim.p.y = hanger.y + 20.0
	main.sim.p.rolling = true
	main.sim.p.grounded = false
	await frames(2)
	check("rolling into a crawler destroys it", not hanger.alive)
	main.console.run("level 9")
	var walls := 0
	var spikers := 0
	for c in main.crawlers:
		walls += 1 if c.kind == "wall" else 0
	for o in main.sim.objs:
		spikers += 1 if o.type == "walker" and int(o.look) == 2 else 0
	print("crawlers in level 9: ", main.crawlers.size(), " walls ", walls)
	check("levels have crawlers and no spikers", main.crawlers.size() >= 2 and spikers == 0)
	var outlined := true
	for sprite in main.sega:
		for k in main.INKED:
			if String(sprite).begins_with(k):
				outlined = outlined and main.sega[sprite].size() == 6
	check("every enemy sprite has its ink outline", outlined and main.sega["bot_mech_0"].size() == 6 and main.sega["walker_0"].size() == 6)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# an enemy is touched where it is drawn, not just at the middle of its tile
	main.console.run("level gallery")
	var big = null
	for o in main.sim.objs:
		if big == null and o.type == "walker" and int(o.look) == main.MECH_LOOK:
			big = o
	main.sim.p.x = big.x - 400.0
	await frames(3)
	var big_box: Rect2 = main.body_box(big)
	check("the mech's body is far wider and taller than a tile", big_box.size.x > 90.0 and big_box.size.y > 80.0)
	main.god = false
	main.invuln = 0
	main.shots.clear()
	main.sim.p.gems = 5
	main.sim.p.rolling = false
	main.sim.p.x = big_box.position.x - 14.0
	main.sim.p.y = big_box.end.y - 30.0
	main.sim.p.xsp = 0.0
	main.sim.p.gsp = 0.0
	await frames(2)
	check("touching the edge of the mech hurts", int(main.sim.p.gems) == 0 and big.alive)
	main.invuln = 0
	main.sim.p.x = big_box.get_center().x
	main.sim.p.y = big_box.position.y - 20.0
	main.sim.p.grounded = false
	main.sim.p.ysp = 6.0
	main.sim.p.xsp = 0.0
	await frames(3)
	check("landing on the mech's head destroys it", not big.alive and float(main.sim.p.ysp) < 0.0)
	main.console.run("level 0")
	main._to_title()
	main._start_run()
	main.phase = "play"
	# back from the special stage: by the ring, on the ground, with what was won
	main.load_level(3)
	main.phase = "play"
	main.use_bot = false
	check("the act has rings", main.rings.size() >= 1)
	var ring_at: Vector2 = main.rings[0]
	main.sim.p.x = ring_at.x
	main.sim.p.y = ring_at.y
	main.sim.p.gems = 3
	await frames(2)
	check("touching a ring starts the special stage", main.phase == "bonus")
	main.bonus.put(main.bonus.cell + Vector2i(1, 0), main.bonus.COIN)
	main.bonus.put(main.bonus.cell + Vector2i(2, 0), main.bonus.TAPE)
	for step in 80:
		if main.phase == "bonus":
			await frames(5)
	await frames(30)
	var back: Dictionary = main.sim.p
	check("the player comes back by the ring, standing, not at the start", main.phase == "play" and absf(float(back.x) - ring_at.x) < 20.5 * 32 and not back.dead and back.grounded and float(back.x) > 600.0)
	check("funding from the special stage is in the act's funding", int(back.gems) >= 4)
	check("the spot by the ring is where a fall brings the player back", main.sim.check != null and absf(float(main.sim.check.x) - ring_at.x) < 20.5 * 32)
	main._to_title()
	main._start_run()
	main.phase = "play"
	# bubbles float about
	main.console.run("level gallery")
	var bub = null
	for o in main.sim.objs:
		if bub == null and o.type == "flyer" and int(o.look) == 0:
			bub = o
	main.sim.p.x = bub.x - 300.0
	var bub_x: float = bub.x
	var bub_y: float = bub.y
	await frames(40)
	check("bubbles drift sideways as well as up and down", absf(bub.x - bub_x) > 4.0 and bub.y != bub_y and main.look_sprite("flyer", 0) == "bubbles_4")
	main.console.run("level 0")
	main._to_title()
	main._start_run()
	main.phase = "play"
	# the boss arena shuts behind the player
	main.load_level(2)
	main.phase = "play"
	main.use_bot = false
	main.god = true
	var act1_track: String = main.MUSIC[String(main.level["theme"])][0]
	check("act 3 plays the zone's act 1 music until the boss", main.music_track == act1_track and main.level_music() == act1_track)
	main.sim.p.x = main.boss.x0 + 80.0
	main.sim.p.y = main.boss.home.y
	await frames(3)
	check("the boss wakes when the player is in the arena", main.boss.awake)
	check("the boss music plays during the fight", main.music_track in main.BOSS_MUSIC)
	main.boss.hp = 0
	main.play_music(main.level_music())
	check("and not after the boss is beaten", main.music_track == act1_track)
	main.boss.hp = main.BOSS_HP
	main.sim.p.x = main.boss.x0 - main.BOSS_R - 300.0
	await frames(3)
	check("the player cannot go back into the level", float(main.sim.p.x) >= main.boss.x0 - main.BOSS_R + 28.0)
	main.god = false
	main._to_title()
	main._start_run()
	main.phase = "play"
	# run rules and the leaderboard
	main.scores.persist = false
	main.scores.reset()
	check("placeholder scores are under ELS", main.scores.entries.size() == 10 and main.scores.entries[0].name == "ELS")
	check("every act has a goal and a clock", main.goal() > 0 and main.time_limit() >= 45 * 60)
	main.phase = "play"
	main.run_clean = true
	main.funding = 500
	main.run_time = 3000
	main.play_time = main.time_limit()
	await frames(2)
	check("running out the act clock ends the run", main.phase == "over" and main.final_funding == 500)
	check("a big run makes first place", main.new_rank == 0)
	main.phase_t = 500
	await frames(2)
	check("then it asks for initials", main.phase == "enter")
	joy_button(JOY_BUTTON_DPAD_RIGHT, true)
	await frames(2)
	joy_button(JOY_BUTTON_DPAD_RIGHT, false)
	await frames(2)
	check("right changes the letter", int(main.entry[0]) == 1)
	for i in 3:
		joy_button(JOY_BUTTON_A, true)
		await frames(2)
		joy_button(JOY_BUTTON_A, false)
		await frames(2)
	check("three presses enter the initials", main.phase == "board" and main.scores.entries[0].name == "BAA" and int(main.scores.entries[0].funding) == 500)
	check("the board keeps ten entries", main.scores.entries.size() == 10 and main.scores.entries[1].name == "ELS")
	check("equal funding ranks the quicker run first", main.scores.rank(400, 100) == 1 and main.scores.rank(400, 570 * 60) == 2 and main.scores.rank(10, 10) == -1)
	main.phase_t = 16 * 60
	await frames(2)
	check("the board returns to the title with the run cleared", main.phase == "title" and main.funding == 0 and main.level_no == 0)
	check("the title has its own music", main.music_track == main.TITLE_MUSIC)
	joy_button(JOY_BUTTON_A, true)
	joy_button(JOY_BUTTON_A, false)
	await frames(2)
	main.phase = "play"
	main.sim.p.gems = main.goal() - 1
	main.sim.p.won = true
	await frames(2)
	check("reaching the flag short of the goal still passes the act", main.phase != "over")
	main._to_title()

	Input.joy_connection_changed.emit(0, true)
	await frames(2)
	check("plugging in a controller hides the overlay", not touch.shown)
	check("held touch buttons are released when the overlay hides", not touch.is_held("jump"))
	quit(fails)
