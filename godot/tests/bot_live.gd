extends SceneTree
## The game itself with the bot on, at 60 frames a second: how long the frames take, and how
## often the game had to wait for the bot.   godot --headless --path godot -s res://tests/bot_live.gd
func _init() -> void:
	Engine.max_fps = 60
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var bad := false
	for n in [0, 4, 13, 20]:
		main.load_level(n)
		main.phase = "play"
		main.use_bot = true
		var slow := 0
		var worst := 0.0
		var waits := 0
		var last := Time.get_ticks_usec()
		var far := 0.0
		for i in 1200:
			var c0: int = main.clock
			var f0: int = main.sim.frame
			var alive: bool = main.phase == "play" and not (main.sim.p.dead or main.sim.p.won)
			await process_frame
			var now := Time.get_ticks_usec()
			var dt := (now - last) / 1000.0
			last = now
			if i > 5:
				worst = maxf(worst, dt)
				if dt > 25.0:
					slow += 1
				if alive and main.phase == "play" and not (main.sim.p.dead or main.sim.p.won) and main.sim.frame >= f0:
					waits += maxi(0, (main.clock - c0) - (main.sim.frame - f0))
			far = maxf(far, main.sim.p.x)
			if main.phase != "play":
				break
		print("level %2d: worst frame %.1f ms, frames over 25 ms: %d, frames the game waited for the bot: %d, got to x %d" % [n, worst, slow, waits, int(far)])
		if slow > 3 or far < 3000.0:
			bad = true
	main.use_bot = false
	print("LIVE %s" % ("smooth" if not bad else "NOT smooth"))
	main.queue_free()
	await process_frame
	quit()
