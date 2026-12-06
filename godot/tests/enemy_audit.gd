extends SceneTree
## Audit of every enemy in every level: does it stand on ground, does its sprite fit under what is
## above it, is a flyer clear of the terrain, is every crawler on a true flat face with room.
##   godot --headless --path godot -s res://tests/enemy_audit.gd
const T := 32

func _init() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var bad := 0
	var totals := {}
	for n in main.level_index.size():
		main.load_level(n)
		var sim = main.sim
		var issues := {}
		for o in sim.objs:
			if not (o.type in ["walker", "flyer"]):
				continue
			var kind: String = "flyer" if o.get("air", false) else o.type
			var key := "%s%d" % [kind, int(o.look)]
			totals[key] = int(totals.get(key, 0)) + 1
			var box: Rect2 = main.body_box(o)
			if kind == "walker":
				if not (sim.solid(int(o.x) + 16, int(o.y) + T + 6, "A", true) or sim.solid(int(o.x) + 2, int(o.y) + T + 6, "A", true) or sim.solid(int(o.x) + 30, int(o.y) + T + 6, "A", true)):
					issues["%s no ground" % key] = int(issues.get("%s no ground" % key, 0)) + 1
			var stuck := false
			for fx in [0.1, 0.5, 0.9]:
				for fy in [0.08, 0.5]:
					if sim.solid(int(box.position.x + box.size.x * fx), int(box.position.y + box.size.y * fy), "A"):
						stuck = true
			if stuck:
				issues["%s in terrain" % key] = int(issues.get("%s in terrain" % key, 0)) + 1
		for c in main.crawlers:
			totals[c.kind] = int(totals.get(c.kind, 0)) + 1
			if not main.crawler_fits(c):
				issues["%s crawler misfit" % c.kind] = int(issues.get("%s crawler misfit" % c.kind, 0)) + 1
		for k in issues:
			bad += int(issues[k])
		print("%2d %-14s enemies %3d crawlers %2d  %s" % [n, main.level_index[n]["id"], sim.objs.filter(func(o): return o.type in ["walker", "flyer"]).size(), main.crawlers.size(), issues])
	print("totals ", totals)
	print("AUDIT ", "clean" if bad == 0 else "%d problems" % bad)
	quit()
