extends Control

var player
var game
var font: Font

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font

func _process(_d: float) -> void:
	queue_redraw()

func _text(t: String, pos: Vector2, s := 22, color := Color.WHITE, centred := false) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x
	var p := pos - Vector2(w * 0.5 if centred else 0.0, 0)
	draw_string(font, p + Vector2(2, 2), t, HORIZONTAL_ALIGNMENT_LEFT, -1, s, Color(0, 0, 0, 0.8))
	draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, s, color)

func _draw() -> void:
	var c := size * 0.5
	if player.view.scoped:
		var r := size.y * 0.44
		draw_arc(c, r + size.x * 0.5, 0, TAU, 128, Color.BLACK, size.x)
		draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0, 0, 0, 0.8), 1.0)
		draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(0, 0, 0, 0.8), 1.0)
	elif player.ads < 0.5 and player.alive and not player.blocked:
		for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			draw_line(c + d * 7.0, c + d * 14.0, Color(1, 1, 1, 0.8), 2.0)
	if player.hit_marker > 0.0:
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 6.0, c + d * 13.0, Color(1.0, 0.35, 0.25), 3.0)
	if player.hurt > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.05, 0.02, player.hurt * 0.5))
	var w: Dictionary = player.WEAPONS[player.weapon]
	_text("HEALTH %d" % int(ceil(player.health)), Vector2(30, size.y - 62), 30, Color(1.0, 0.45, 0.35) if player.health < 35 else Color.WHITE)
	_text("ARMOR %d" % int(player.armor), Vector2(30, size.y - 30), 20, Color(0.55, 0.8, 1.0))
	_text(w.name, Vector2(size.x - 300, size.y - 92), 20, Color(0.85, 0.85, 0.85))
	_text("RELOADING" if player.reloading > 0.0 else "%d / %d" % [player.ammo[player.weapon], player.reserve[player.weapon]], Vector2(size.x - 300, size.y - 56), 34)
	_text("Grenades %d   Charges %d%s" % [player.grenades, player.charges, "  (F to blow)" if player.planted.size() else ""], Vector2(size.x - 300, size.y - 26), 18)
	_text("Droids left: %d" % game.droids_left(), Vector2(30, 40), 24)
	var alert: String = game.alert_level()
	_text(alert, Vector2(30, 70), 20, {"UNDETECTED": Color(0.5, 0.9, 1.0), "SUSPICIOUS": Color(1.0, 0.8, 0.2), "SPOTTED": Color(1.0, 0.3, 0.2)}[alert])
	if Fx.masked():
		_text("NOISE COVER: move now", Vector2(c.x, 80), 26, Color(1.0, 0.75, 0.25), true)
	if player.blocked and player.alive:
		_text("Too tight for this gun. Press 4 for the sidearm.", Vector2(c.x, c.y + 70), 20, Color.WHITE, true)
	if game.show_help:
		var lines := ["NIGHT SHIFT: clear the ramen bar", "",
			"WASD move    Shift sprint (loud)    Ctrl crouch (quiet)    Space jump", "Slide: Ctrl while sprinting, or Ctrl in the air after a jump",
			"Q / E lean    Right click aim    Left click fire    R reload",
			"1 carbine    2 heavy rifle    3 sniper    4 sidearm", "G grenade    F stick breach charge, F again blows it", "",
			"Shoot thin walls to make peek holes, or to make noise somewhere you are not.", "Explosions cover your footsteps for a couple of seconds.", "",
			"Click to start.    H help    Esc frees the mouse    V lighter graphics if it stutters"]
		draw_rect(Rect2(c - Vector2(430, 225), Vector2(860, 460)), Color(0.02, 0.03, 0.05, 0.88))
		for i in lines.size():
			_text(lines[i], Vector2(c.x, c.y - 165 + i * 34), 28 if i == 0 else 20, Color.WHITE, true)
	if game.result != "":
		draw_rect(Rect2(0, c.y - 80, size.x, 150), Color(0, 0, 0, 0.75))
		_text(game.result, Vector2(c.x, c.y - 10), 48, Color.WHITE, true)
		_text("Time %d s.  Press Enter to run it again." % int(game.elapsed), Vector2(c.x, c.y + 40), 22, Color.WHITE, true)
