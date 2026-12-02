extends Node2D
## On-screen controls for touch screens: left / right on the left thumb, jump on the right
## thumb, and small buttons along the top for restart, CRT, bot and next level. Handles several
## fingers at once, and a finger may slide between left and right without lifting.
##
## The controls follow whichever input was used last. They hide as soon as a physical controller
## is connected or any of its buttons or sticks is used, and come back when the screen is touched
## or the last controller is unplugged. Handhelds with built-in pads (which also have a touch
## screen) therefore start with the overlay hidden.

var main: Node
var held := {}            # finger index -> name of the hold button under it
var shown := false
var mode := "keys"      # "touch", "pad" or "keys": what the player is using right now


func _ready() -> void:
	get_viewport().size_changed.connect(queue_redraw)
	Input.joy_connection_changed.connect(_on_joy_connection)
	if OS.get_cmdline_user_args().has("--touch"):
		set_mode("touch")
	elif not Input.get_connected_joypads().is_empty():
		set_mode("pad") # a controller is already there at start (built-in pads always are)
	elif DisplayServer.is_touchscreen_available():
		set_mode("touch")


func set_mode(m: String) -> void:
	if m == mode:
		return
	mode = m
	shown = m == "touch"
	if not shown:
		held.clear()
	queue_redraw()


func _on_joy_connection(_device: int, connected: bool) -> void:
	if connected:
		set_mode("pad")
	elif Input.get_connected_joypads().is_empty() and DisplayServer.is_touchscreen_available():
		set_mode("touch")


## name -> [centre, radius, label, is_hold]
func buttons() -> Dictionary:
	var s: Vector2 = main.screen_size()
	var u := minf(s.x, s.y) / 720.0 # sized by the short side, so portrait screens get the same thumbs
	return {
		"left": [Vector2(120 * u, s.y - 175 * u), 82.0 * u, "<", true],
		"right": [Vector2(370 * u, s.y - 175 * u), 82.0 * u, ">", true],
		"down": [Vector2(245 * u, s.y - 72 * u), 62.0 * u, "v", true],
		"jump": [Vector2(s.x - 170 * u, s.y - 160 * u), 120.0 * u, "JUMP", true],
		"next": [Vector2(s.x - 70 * u, 64 * u), 46.0 * u, "NEXT", false],
		"bot": [Vector2(s.x - 180 * u, 64 * u), 46.0 * u, "BOT", false],
		"crt": [Vector2(s.x - 290 * u, 64 * u), 46.0 * u, "CRT", false],
		"restart": [Vector2(s.x - 400 * u, 64 * u), 46.0 * u, "RETRY", false],
	}


func is_held(button: String) -> bool:
	return held.values().has(button)


func _button_at(pos: Vector2) -> String:
	var all := buttons()
	for key in all:
		if pos.distance_to(all[key][0]) <= all[key][1] * 1.15: # a little forgiving
			return key
	return ""


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		if event.pressed:
			set_mode("pad")
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) > 0.5: # ignore stick drift and resting triggers
			set_mode("pad")
	elif event is InputEventScreenTouch:
		if event.pressed and not shown: # touching the screen brings the controls back; that first touch only reveals them
			set_mode("touch")
			return
		if event.pressed:
			var key := _button_at(main.layer.transform.affine_inverse() * event.position)
			if key == "":
				return
			if buttons()[key][3]:
				held[event.index] = key
			else:
				main.touch_tap(key)
		else:
			held.erase(event.index)
		queue_redraw()
	elif event is InputEventScreenDrag and held.has(event.index):
		var key := _button_at(main.layer.transform.affine_inverse() * event.position)
		if key in ["left", "right", "down"] and held[event.index] != "jump" and held[event.index] != key:
			held[event.index] = key
			queue_redraw()


func _draw() -> void:
	if not shown:
		return
	var font := ThemeDB.fallback_font
	var all := buttons()
	for key in all:
		var c: Vector2 = all[key][0]
		var r: float = all[key][1]
		var down := is_held(key)
		draw_circle(c, r, Color(1, 1, 1, 0.34 if down else 0.14))
		draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.75 if down else 0.45), maxf(2.0, r * 0.05), true)
		if key == "left" or key == "right": # arrow
			var d := -1.0 if key == "left" else 1.0
			draw_colored_polygon(PackedVector2Array([c + Vector2(d * r * 0.42, 0), c + Vector2(-d * r * 0.26, -r * 0.4), c + Vector2(-d * r * 0.26, r * 0.4)]), Color(1, 1, 1, 0.85))
		elif key == "down": # down arrow: crouch, and with jump taps, spin dash
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, r * 0.42), c + Vector2(-r * 0.4, -r * 0.26), c + Vector2(r * 0.4, -r * 0.26)]), Color(1, 1, 1, 0.85))
		else:
			var size := int(r * (0.36 if all[key][3] else 0.42))
			var w := font.get_string_size(all[key][2], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			draw_string(font, c + Vector2(-w / 2.0, size * 0.36), all[key][2], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1, 1, 1, 0.9))
