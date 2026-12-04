extends Node2D
## End-of-run screens, drawn over the game: the result, the three-letter initials entry and the
## leaderboard. The leaderboard also takes turns with the logo on the title screen.

var main: Node

const INK := Color(0.08, 0.04, 0.18)
const GREEN := Color("39ff5a")
const PINK := Color("ff2fb4")
const BLUE := Color("12b8ff")
const YELLOW := Color("ffd21e")


func _process(_delta: float) -> void:
	visible = main != null and (main.phase in ["over", "enter", "board"] or main.showing_board())
	if visible:
		queue_redraw()


func _text(text: String, x: float, y: float, size: int, color: Color, align: int = 1) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(x - w * 0.5 * align, y)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 4), INK)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func clock_text(frames: int) -> String:
	var s := frames / 60
	return "%d:%02d" % [s / 60, s % 60]


func _draw() -> void:
	var view: Vector2 = main.view
	var t: int = main.phase_t
	var cx := view.x / 2.0
	var tall := view.y > view.x
	draw_rect(Rect2(Vector2.ZERO, view), Color(0.03, 0.02, 0.1, 0.72))
	match main.phase:
		"over":
			var y0 := view.y * (0.3 if tall else 0.26)
			var art: String = "time_over" if main.over_reason == "OUT OF TIME" else "game_over"
			if main.sega.has(art): # the pack's lettering, three times its size
				var r: Array = main.sega[art]
				draw_texture_rect_region(main.sega_tex, Rect2(roundf(cx - r[2] * 1.5), y0 - 46.0, r[2] * 3.0, r[3] * 3.0), Rect2(r[0], r[1], r[2], r[3]))
			else:
				_text("ROUND OVER", cx, y0, 54 if view.x > 640 else 46, PINK)
			if not (art == "time_over" and main.sega.has(art)): # the lettering already says it
				_text(main.over_reason, cx, y0 + 52, 28, Color.WHITE)
			_text("TOTAL FUNDING", cx, y0 + 130, 26, GREEN)
			_text(main.money(main.final_funding), cx, y0 + 182, 52, Color.WHITE)
			_text("TIME  " + clock_text(main.final_frames), cx, y0 + 230, 26, YELLOW)
			if main.new_rank >= 0 and (t / 20) % 2 == 0:
				_text("NEW HIGH SCORE!  NO. %d" % (main.new_rank + 1), cx, y0 + 290, 30, BLUE)
			elif main.new_rank < 0 and not main.run_clean:
				_text("PRACTICE RUN: NOT RANKED", cx, y0 + 290, 22, Color(1, 1, 1, 0.8))
		"enter":
			var y0 := view.y * (0.26 if tall else 0.2)
			_text("NEW HIGH SCORE", cx, y0, 44 if view.x > 640 else 38, BLUE)
			_text("ENTER YOUR INITIALS", cx, y0 + 46, 26, Color.WHITE)
			var gap := 96.0
			for i in 3:
				var x := cx + (i - 1) * gap
				var here: bool = i == main.entry_pos
				if here:
					draw_rect(Rect2(x - 38, y0 + 78, 76, 104), Color(PINK, 0.35 + 0.25 * sin(main.clock / 6.0)))
				_text(char(65 + int(main.entry[i])), x, y0 + 160, 84, YELLOW if here else Color.WHITE)
				draw_rect(Rect2(x - 34, y0 + 176, 68, 6), YELLOW if here else Color(1, 1, 1, 0.5))
			_text("FUNDING %s   TIME %s" % [main.money(main.final_funding), clock_text(main.final_frames)], cx, y0 + 232, 24, GREEN)
			var hint := "LEFT / RIGHT  LETTER      JUMP  OK      DOWN  BACK"
			_text(hint, cx, y0 + 276, 18 if view.x > 640 else 15, Color(1, 1, 1, 0.85))
		_:
			_board(view, cx, tall)


func _board(view: Vector2, cx: float, tall: bool) -> void:
	var rows: Array = main.scores.entries
	var top := view.y * (0.16 if tall else 0.0) + 56.0
	_text("TOP FUNDRAISERS", cx, top, 40 if view.x > 640 else 34, PINK)
	var half := minf(300.0, view.x / 2.0 - 28.0)
	var step := clampf((view.y - top - 110.0) / 10.0, 28.0, 54.0)
	var size := int(clampf(step * 0.8, 22.0, 32.0))
	var y := top + 44.0
	_text("FUNDING", cx + half * 0.38, y, 16, BLUE, 2)
	_text("TIME", cx + half, y, 16, BLUE, 2)
	for i in rows.size():
		var e: Dictionary = rows[i]
		y = top + 44.0 + (i + 1) * step
		var mine: bool = main.phase == "board" and i == main.new_rank
		if mine and (main.clock / 12) % 2 == 0:
			continue # the new entry blinks
		var c := YELLOW if mine else (GREEN if i == 0 else Color.WHITE)
		_text("%d." % (i + 1), cx - half + 44.0, y, size, c, 2)
		_text(String(e.name), cx - half + 64.0, y, size, c, 0)
		_text(main.money(int(e.funding)), cx + half * 0.38, y, size, c, 2)
		_text(clock_text(int(e.frames)), cx + half, y, size, c, 2)
	if main.phase == "title" and (main.clock / 30) % 2 == 0:
		_text("TAP TO START" if main.touch.mode == "touch" else "PRESS ANY BUTTON", cx, view.y - 24.0, 24, Color.WHITE)
