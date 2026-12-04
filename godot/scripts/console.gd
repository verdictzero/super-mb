extends Node2D
## Debug console. ~ (the key under Esc) opens and closes it; while it is open the game is paused
## and dimmed. Type a command and press Enter; /help lists them all. The slash is optional.
## Up and Down recall earlier commands, PgUp and PgDn scroll the output. Using it marks the run
## as not ranked.

const COMMANDS := [
	["help", "", "list every command"],
	["state", "", "phase, level, lives, funding, clocks"],
	["levels", "", "list the levels with their numbers"],
	["level", "<n|name>", "load a level by number or name; /level gallery: endless flat run of every enemy, invincible"],
	["gallery", "", "the enemy gallery (same as /level gallery)"],
	["next", "", "next level"],
	["prev", "", "previous level"],
	["restart", "", "restart the act (clock keeps running)"],
	["start", "", "start a new run from the first level"],
	["title", "", "back to the title screen"],
	["win", "", "finish the act now"],
	["over", "[reason]", "end the run (game over screens)"],
	["board", "", "show the leaderboard"],
	["scores", "[reset]", "print the leaderboard, or reset it"],
	["lives", "<n>", "set lives"],
	["coins", "<n>", "set this act's funding ($M)"],
	["funding", "<n>", "set the banked total funding ($M)"],
	["time", "<seconds>", "set the act clock's time left"],
	["runtime", "<seconds>", "set the run clock's time left"],
	["god", "[on|off]", "nothing hurts or kills (falls still do)"],
	["kill", "", "kill the player"],
	["hurt", "", "take a hit from an enemy"],
	["pos", "", "player position, speed and state"],
	["goto", "<x> [y]", "move the player (in tiles)"],
	["goal", "", "move the player to just before the flag (or the boss arena)"],
	["check", "", "move to the next checkpoint"],
	["speed", "<n>", "set ground speed (pixels a frame)"],
	["rings", "", "list the giant rings left"],
	["ring", "[n]", "move to giant ring n, or with no n start a bonus stage"],
	["pipes", "", "list the pipes that lead down"],
	["pipe", "[n]", "go down pipe n (default: the first unused)"],
	["leave", "", "leave the pipe room"],
	["enemies", "[kill]", "count the enemies, or remove them all"],
	["boss", "[hp]", "go to the act 3 boss, or set its health"],
	["bot", "[on|off]", "let the bot play"],
	["crt", "[on|off]", "CRT filter"],
	["mute", "", "sound on or off"],
	["music", "<track>", "play a music track by name"],
	["fps", "", "frames per second"],
	["clear", "", "clear this output"],
	["close", "", "close the console"],
]

var main: Node
var open := false
var line := ""
var log: Array = []
var history: Array = []
var hist_at := 0
var scroll := 0
var _t := 0


func toggle() -> void:
	open = not open
	if open and log.is_empty():
		say("SUPER MB DEBUG CONSOLE.  /help lists the commands.  ~ closes.")
	queue_redraw()


func say(text: String) -> void:
	log.append(text)
	if log.size() > 300:
		log.pop_front()
	scroll = 0


func key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			var typed := line.strip_edges()
			line = ""
			if typed != "":
				history.append(typed)
				hist_at = history.size()
				say("> " + typed)
				run(typed)
		KEY_BACKSPACE:
			line = line.substr(0, maxi(0, line.length() - 1))
		KEY_ESCAPE:
			open = false
		KEY_UP:
			if not history.is_empty():
				hist_at = maxi(0, hist_at - 1)
				line = history[hist_at]
		KEY_DOWN:
			hist_at = mini(history.size(), hist_at + 1)
			line = history[hist_at] if hist_at < history.size() else ""
		KEY_PAGEUP:
			scroll = mini(maxi(0, log.size() - 3), scroll + 8)
		KEY_PAGEDOWN:
			scroll = maxi(0, scroll - 8)
		_:
			if event.unicode >= 32 and event.unicode != 96 and event.unicode != 126 and line.length() < 60:
				line += char(event.unicode)
	queue_redraw()


func _flag(args: Array, now: bool) -> bool:
	if args.is_empty():
		return not now
	return args[0] in ["on", "1", "true", "yes"]


## put the player on the ground at a column (or at an exact tile when y is given)
func _place(tx: float, ty = null) -> void:
	var sim = main.sim
	var p: Dictionary = sim.p
	var x := clampf(tx, 1.0, sim.w - 2.0) * 32.0
	var y := 0.0
	if ty != null:
		y = float(ty) * 32.0
	else:
		y = 64.0
		for row in sim.h:
			if sim.solid(int(x), row * 32 + 16, "A", true):
				y = row * 32.0 - 40.0
				break
	p.x = x
	p.y = y
	p.xsp = 0.0
	p.ysp = 0.0
	p.gsp = 0.0
	p.grounded = false
	p.rolling = false
	p.path = "A"
	main.player_view.trail.clear()


func run(typed: String) -> void:
	var words := typed.trim_prefix("/").split(" ", false)
	if words.is_empty():
		return
	var cmd := String(words[0]).to_lower()
	var args: Array = []
	for i in range(1, words.size()):
		args.append(String(words[i]))
	var num := float(args[0]) if not args.is_empty() and String(args[0]).is_valid_float() else NAN
	var sim = main.sim
	var p: Dictionary = sim.p
	if cmd not in ["help", "state", "levels", "pos", "rings", "pipes", "fps", "clear", "close", "scores"]:
		main.run_clean = false
	match cmd:
		"help", "?":
			for c in COMMANDS:
				say("/%-9s %-10s %s" % [c[0], c[1], c[2]])
			say("PgUp / PgDn scroll.  Up / Down recall.  Using the console unranks the run.")
		"state":
			say("phase %s   level %d %s%s" % [main.phase, main.level_no, main.level_index[main.level_no]["id"], "  (in a pipe room)" if main.in_room else ""])
			say("lives %d   act funding %s of %s   banked %s" % [main.lives, main.money(int(p.gems)), main.money(main.goal()), main.money(main.funding)])
			say("act clock %ds left   run clock %ds left   ranked %s" % [(main.time_limit() - main.play_time) / 60, (main.RUN_CAP - main.run_time) / 60, main.run_clean])
			say("god %s   bot %s   crt %s   rings %d   pipes %d" % [main.god, main.use_bot, main.crt_on, main.rings.size(), main.warps.size()])
		"levels":
			var row := ""
			for i in main.level_index.size():
				row += "%d %s   " % [i, main.level_index[i]["id"]]
				if i % 3 == 2:
					say(row)
					row = ""
			if row != "":
				say(row)
		"gallery":
			run("level gallery")
		"level":
			var n := -1
			if not args.is_empty() and String(args[0]).to_lower() in ["gallery", "enemy", "enemies"]:
				main.load_level(main.level_no, true)
				main.phase = "play"
				main.use_bot = false
				say("enemy gallery: every enemy in turn, for ever. you cannot be hurt. /level <n> leaves.")
				return
			if not is_nan(num):
				n = int(num)
			elif not args.is_empty():
				for i in main.level_index.size():
					if String(main.level_index[i]["id"]).begins_with(args[0]):
						n = i
						break
			if n < 0 or n >= main.level_index.size():
				say("no such level; /levels lists them")
			else:
				main.load_level(n)
				say("loaded %d %s" % [n, main.level_index[n]["id"]])
		"next":
			main._skip_level(1)
		"prev":
			main._skip_level(-1)
		"restart":
			main._restart_act()
		"start":
			main._start_run()
			main.run_clean = false
		"title":
			main._to_title()
		"win":
			if main.in_room:
				main._leave_room()
			main.phase = "play"
			main.sim.p.won = true
		"over":
			main._game_over(" ".join(args).to_upper() if not args.is_empty() else "DEBUG")
		"board":
			main.phase = "board"
			main.phase_t = 0
		"scores":
			if not args.is_empty() and args[0] == "reset":
				main.scores.reset()
				say("leaderboard reset")
			for i in main.scores.entries.size():
				var e: Dictionary = main.scores.entries[i]
				say("%2d  %s  %s  %d:%02d" % [i + 1, e["name"], main.money(int(e["funding"])), int(e["frames"]) / 3600, (int(e["frames"]) / 60) % 60])
		"lives":
			if is_nan(num):
				say("lives %d" % main.lives)
			else:
				main.lives = maxi(0, int(num))
		"coins":
			if is_nan(num):
				say("act funding %s" % main.money(int(p.gems)))
			else:
				p.gems = maxi(0, int(num))
		"funding":
			if is_nan(num):
				say("banked %s" % main.money(main.funding))
			else:
				main.funding = maxi(0, int(num))
		"time":
			if is_nan(num):
				say("%d seconds left in the act" % ((main.time_limit() - main.play_time) / 60))
			else:
				main.play_time = main.time_limit() - int(num) * 60
		"runtime":
			if is_nan(num):
				say("%d seconds left in the run" % ((main.RUN_CAP - main.run_time) / 60))
			else:
				main.run_time = main.RUN_CAP - int(num) * 60
		"god":
			main.god = _flag(args, main.god)
			say("god %s" % ("on" if main.god else "off"))
		"kill":
			sim._die("debug")
		"hurt":
			sim._die("enemy")
			main._hurt_check()
		"pos":
			say("tile %.1f, %.1f   pixel %d, %d   level %d x %d tiles" % [p.x / 32.0, p.y / 32.0, int(p.x), int(p.y), sim.w, sim.h])
			say("ground speed %.1f   air %.1f, %.1f   %s%s%s" % [p.gsp, p.xsp, p.ysp, "grounded" if p.grounded else "in the air", "  rolling" if p.rolling else "", "  dead" if p.dead else ""])
		"goto":
			if is_nan(num):
				say("goto <x> [y], in tiles")
			else:
				_place(num, float(args[1]) if args.size() > 1 and String(args[1]).is_valid_float() else null)
		"goal":
			_place((main.boss.x0 if main.boss != null else sim.goal_x) / 32.0 - 8.0)
		"check":
			var found := false
			for o in sim.objs:
				if o.type == "checkpoint" and o.x > p.x + 48.0:
					_place(o.x / 32.0 - 1.0, o.y / 32.0)
					found = true
					break
			if not found:
				say("no checkpoint further on")
		"speed":
			if not is_nan(num):
				p.gsp = num * float(p.face)
				p.xsp = p.gsp
		"rings":
			for i in main.rings.size():
				say("%d  at tile %.0f, %.0f" % [i, main.rings[i].x / 32.0, main.rings[i].y / 32.0])
			if main.rings.is_empty():
				say("no giant rings left in this act")
		"ring":
			if is_nan(num):
				main.phase = "play"
				main.start_bonus(randi() % 1000)
			elif int(num) >= 0 and int(num) < main.rings.size():
				_place(main.rings[int(num)].x / 32.0 - 3.0, main.rings[int(num)].y / 32.0)
			else:
				say("no such ring; /rings lists them")
		"pipes":
			for i in main.warps.size():
				say("%d  at tile %d, %d%s" % [i, main.warps[i].tx, main.warps[i].ty, "  (used)" if main.warps[i].used else ""])
			if main.warps.is_empty():
				say("no pipes lead down in this act")
		"pipe":
			if main.in_room:
				say("already in a room; /leave first")
			else:
				var pick = null
				for i in main.warps.size():
					if (is_nan(num) and not main.warps[i].used) or (not is_nan(num) and i == int(num)):
						pick = main.warps[i]
						break
				if pick == null:
					say("no such pipe; /pipes lists them")
				else:
					_place(pick.tx + 1.0, pick.ty - 1.0)
					main.phase = "play"
					main._enter_room(pick)
		"leave":
			if main.in_room:
				main._leave_room()
			else:
				say("not in a pipe room")
		"boss":
			if main.boss == null:
				say("no boss here: bosses are in act 3 of each zone")
			elif is_nan(num):
				_place(main.boss.x0 / 32.0 + 1.5)
				say("boss health %d of %d" % [main.boss.hp, main.BOSS_HP])
			else:
				main.boss.hp = clampi(int(num), 1, main.BOSS_HP)
		"enemies":
			var n := 0
			for o in sim.objs:
				if o.alive and o.type in ["walker", "flyer"]:
					n += 1
					if not args.is_empty() and args[0] == "kill":
						o.alive = false
			say("%d enemies%s" % [n, " removed" if not args.is_empty() and args[0] == "kill" else ""])
		"bot":
			main.use_bot = _flag(args, main.use_bot)
			main.bot = Bot.new()
			say("bot %s" % ("on" if main.use_bot else "off"))
		"crt":
			main._set_crt(_flag(args, main.crt_on))
		"mute":
			main.sfx.muted = not main.sfx.muted
			main.music.stream_paused = main.sfx.muted
			say("sound %s" % ("off" if main.sfx.muted else "on"))
		"music":
			if args.is_empty():
				say("playing %s" % main.music_track)
			else:
				main.play_music(args[0])
		"fps":
			say("%d fps" % Engine.get_frames_per_second())
		"clear":
			log.clear()
		"close", "quit":
			open = false
		_:
			say("unknown command: %s   (/help lists them)" % cmd)


func _process(_delta: float) -> void:
	visible = open
	if open:
		_t += 1
		queue_redraw()


func _draw() -> void:
	var view: Vector2 = main.view
	var font := ThemeDB.fallback_font
	var size := 13
	var step := 16.0
	draw_rect(Rect2(Vector2.ZERO, view), Color(0.02, 0.01, 0.06, 0.78)) # dim the game
	var top := 30.0 if view.y > view.x else 10.0 # clear of the tube's curved corners
	var bottom := view.y - (44.0 if view.y > view.x else 24.0)
	var rows := int((bottom - top - step) / step)
	var last := log.size() - scroll
	var first := maxi(0, last - rows)
	var y := bottom - step - (last - first) * step + step
	for i in range(first, last):
		var text: String = log[i]
		draw_string(font, Vector2(14, y), text, HORIZONTAL_ALIGNMENT_LEFT, view.x - 28, size, Color.html("#ffd21e") if text.begins_with(">") else Color(0.85, 1.0, 0.9))
		y += step
	draw_rect(Rect2(8, bottom - 14.0, view.x - 16, 22), Color(0.08, 0.04, 0.18, 0.9))
	draw_string(font, Vector2(14, bottom + 2.0), "> " + line + ("_" if (_t / 20) % 2 == 0 else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, size + 2, Color.html("#39ff5a"))
	if scroll > 0:
		draw_string(font, Vector2(view.x - 120, top + 12.0), "PgDn: newer", HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1, 1, 1, 0.6))
