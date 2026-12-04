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
	check("sound effects loaded", main.sfx.sounds.size() >= 30 and main.sfx.sounds.has("spin"))
	# score tally: one press counts it all in, a second goes straight to the next act
	var lv2: int = main.level_no
	var bank: int = main.funding
	main.sim.p.gems = 7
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
	check("the act's funding carries into the total", main.funding == bank + 7 and int(main.sim.p.gems) == 0)
	main.load_level(main.level_no)
	check("restarting an unfinished act banks nothing", main.funding == bank + 7)
	check("levels come as three acts of one zone", int(main.level.get("act", 0)) == 3 or int(main.level.get("act", 0)) == 1 + (lv2 + 1) % 3)

	Input.joy_connection_changed.emit(0, true)
	await frames(2)
	check("plugging in a controller hides the overlay", not touch.shown)
	check("held touch buttons are released when the overlay hides", not touch.is_held("jump"))
	quit(fails)
