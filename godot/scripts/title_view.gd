extends Node2D
## Title screen: the logo over the first zone's backdrop, with a blinking prompt. Shown once when
## the game starts; any key, button or tap begins Act 1. Drawn with linear filtering so the large
## logo scales down smoothly.

var main: Node
var logo: Texture2D


func _process(_delta: float) -> void:
	visible = main != null and main.phase == "title" and not main.showing_board()
	if visible:
		queue_redraw()


func _draw() -> void:
	var view: Vector2 = main.view
	var t: int = main.clock
	draw_rect(Rect2(Vector2.ZERO, view), Color(0.03, 0.02, 0.1, 0.35)) # dim the scenery a little
	if logo != null:
		var aspect := float(logo.get_width()) / logo.get_height()
		var w := minf(view.x * (0.84 if view.x < view.y else 0.7), view.y * 0.66 * aspect) # leave room for the prompt
		var h := w / aspect
		var bob := sin(t / 40.0) * 4.0
		draw_texture_rect(logo, Rect2((view.x - w) / 2.0, view.y * 0.44 - h / 2.0 + bob, w, h), false)
	if (t / 30) % 2 == 0: # blinking prompt
		var font := ThemeDB.fallback_font
		var text := "TAP TO START" if main.touch.mode == "touch" else "PRESS ANY BUTTON"
		var size := 26
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var pos := Vector2((view.x - tw) / 2.0, view.y * 0.9)
		draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 8, Color(0.08, 0.04, 0.18))
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.WHITE)
