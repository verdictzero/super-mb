extends SceneTree
## How long the bot's thinking takes per frame, and a hash of where it went (to show a speed-up
## did not change its play).   godot --headless --path godot -s res://tests/bot_bench.gd
func _init() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_process(false)
	main.set_physics_process(false)
	var worst_all := 0.0
	for n in [0, 4, 8, 13, 20]:
		main.load_level(n)
		var sim = main.sim
		var bot := Bot.new()
		var total := 0
		var worst := 0
		var over := 0
		var h := 0
		var frames := 0
		for i in 1500:
			var t := Time.get_ticks_usec()
			var k := bot.input(sim)
			var dt := Time.get_ticks_usec() - t
			sim.step(k[0], k[1], k[2], k[3])
			total += dt
			worst = maxi(worst, dt)
			if dt > 8000:
				over += 1
			frames += 1
			h = hash([h, int(sim.p.x * 16.0), int(sim.p.y * 16.0), sim.p.gems])
			if sim.p.dead or sim.p.won:
				break
		worst_all = maxf(worst_all, worst / 1000.0)
		print("level %2d: %4d frames, objs %4d, mean %.2f ms, worst %.1f ms, frames over 8 ms: %d, end x %d %s, hash %d" % [n, frames, sim.objs.size(), total / 1000.0 / frames, worst / 1000.0, over, int(sim.p.x), "won" if sim.p.won else ("dead" if sim.p.dead else ""), h])
	print("BENCH worst %.1f ms" % worst_all)
	quit()
