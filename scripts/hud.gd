extends Control

const UI := preload("res://scripts/ui.gd")
const MISSIONS := {"temple": ["FLOODED TEMPLE", "Clear out the droids."], "ramen": ["NIGHT SHIFT", "Clear the ramen bar."],
	"tehran": ["TEHRAN ROOFTOPS", "Clear the droids."]}
const CONTROLS := [
	[["W A S D", "Move"], ["Shift", "Sprint (loud)"], ["Ctrl", "Crouch on / off (quiet)"], ["Ctrl while sprinting", "Slide"], ["Space", "Jump"], ["Q / E", "Lean"]],
	[["Left click", "Fire"], ["Right click", "Aim"], ["R", "Reload"], ["1  2  3  4", "Carbine, heavy, sniper, sidearm"], ["G", "Grenade"], ["F, then F", "Stick a charge, blow it"]]]
## The same card for a controller: Pad button keys, named for the pad in hand when drawn.
const PAD_CONTROLS := [
	[[["ls"], "Move"], [["rs"], "Look"], [["l3"], "Sprint (loud)"], [["b"], "Crouch (slide if sprinting)"], [["a"], "Jump"], [["dpad_lr"], "Lean"]],
	[[["rt"], "Fire"], [["lt"], "Aim"], [["x"], "Reload"], [["y"], "Next weapon"], [["dpad_up"], "Sidearm / back"], [["rb", "lb"], "Grenade / charge (twice: blow)"]]]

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
	if player.kill_marker > 0.0:
		var fade := minf(1.0, player.kill_marker * 3.0)
		var out := 20.0 + maxf(0.0, player.kill_marker - 0.45) * 50.0  # lands with a small snap
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 9.0, c + d * out, Color(1.0, 0.63, 0.15, fade), 4.0)
	if player.hurt > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.05, 0.02, player.hurt * 0.5))
	# A red wedge on the side the fire is coming from.
	if player.alive:
		for t in player.threats:
			var at: float = player.bearing(t[0]) - PI * 0.5
			draw_arc(c, 120.0, at - 0.3, at + 0.3, 24, Color(1.0, 0.22, 0.16, minf(1.0, t[1]) * 0.9), 9.0)
	_status()
	if Settings.get_value("show_fps"):
		_text("%d FPS" % Engine.get_frames_per_second(), Vector2(20, 34), 20)
	_minimap()
	if player.notice_time > 0.0:
		_text(player.notice, Vector2(c.x, c.y + 110), 22, Color(0.55, 1.0, 0.65), true)
	if game.online:
		if Net.banner_time > 0.0:
			_text(Net.banner, Vector2(c.x, 110), 24, Color.WHITE, true)
		if not player.alive:
			_text("You are down. " + {"tdm": "Back in a moment.", "elim": "Back next round.", "coop": "Back shortly if a teammate survives.", "bots": "Back in a moment.", "duel": "Back next round."}[Net.mode], Vector2(c.x, c.y + 60), 24, Color.WHITE, true)
	if player.alive and not game.show_help:
		var wall: String = player.wall_in_reach()
		if not player.planted.is_empty():
			_text("%s: blow the charge (stand back)" % Pad.key("F", "lb"), Vector2(c.x, c.y + 140), 20, Color(1.0, 0.75, 0.25), true)
		elif wall != "" and player.charges > 0:
			_text("%s: breach this wall" % Pad.key("F", "lb") + ("   (bullets chip it too)" if wall == "drywall" else ""), Vector2(c.x, c.y + 140), 20, Color(1, 1, 1, 0.85), true)
	if Fx.masked():
		_text("NOISE COVER: move now", Vector2(c.x, 80), 26, Color(1.0, 0.75, 0.25), true)
	if player.blocked and player.alive:
		_text("Too tight for this gun. Press %s for the sidearm." % Pad.key("4", "dpad_up"), Vector2(c.x, c.y + 70), 20, Color.WHITE, true)
	if game.show_help:
		_briefing()
	if game.result != "" and game.pause_menu == null:
		draw_rect(Rect2(0, c.y - 80, size.x, 150), Color(0, 0, 0, 0.75))
		_text(game.result, Vector2(c.x, c.y - 10), 48, Color.WHITE, true)
		# On a pad the end screen that follows has the buttons; Enter still works on keys.
		_text("Time %d s." % int(game.elapsed) + ("" if Pad.prefer_pad() else "  Press Enter to run it again."), Vector2(c.x, c.y + 40), 22, Color.WHITE, true)

## The card before a fight: where you are, the controls, two things worth knowing.
func _briefing() -> void:
	var box := Rect2(size * 0.5 - Vector2(480, 280), Vector2(960, 560))
	draw_style_box(UI.box(Color(UI.GROUND, 0.94), UI.LINE, 1), box)
	var left := box.position.x + 56.0
	var y := box.position.y
	var put := func(words: String, x: float, down: float, s: int, color: Color, face: Font):
		draw_string(face, Vector2(x, y + down), words, HORIZONTAL_ALIGNMENT_LEFT, -1, s, color)
	put.call(MISSIONS[game.map][0], left, 80.0, 56, UI.TEXT, UI.DISPLAY)
	put.call(MISSIONS[game.map][1], left, 114.0, 22, UI.MUTED, UI.BODY)
	var pad: bool = Pad.prefer_pad()
	for col in 2:
		var x := left + col * 440.0
		for i in CONTROLS[col].size():
			var down: float = 172.0 + i * 36.0
			var row: Array = PAD_CONTROLS[col][i] if pad else CONTROLS[col][i]
			var what: String = " / ".join(PackedStringArray(row[0].map(func(k): return Pad.label(k)))) if pad else row[0]
			put.call(what, x, down, 22, UI.ACCENT, UI.LABEL)
			put.call(row[1], x + 172.0, down, 20, UI.TEXT, UI.BODY)
	draw_line(Vector2(left, y + 392.0), Vector2(box.end.x - 56.0, y + 392.0), UI.LINE, 1.0)
	put.call("Shoot thin walls to open peek holes, or to make noise where you are not.", left, 428.0, 20, UI.MUTED, UI.BODY)
	put.call("Explosions cover your footsteps for a couple of seconds.", left, 456.0, 20, UI.MUTED, UI.BODY)
	put.call("Press %s to start" % Pad.label("a") if pad else "Click to start", left, 518.0, 34, UI.ACCENT, UI.DISPLAY)
	var keys := "H  this card      Esc  menu      M  next map      V  lighter graphics"
	if pad:
		keys = "%s  this card      %s  menu, next map, graphics" % [Pad.label("back"), Pad.label("start")]
	var w: float = UI.BODY.get_string_size(keys, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	put.call(keys, box.end.x - 56.0 - w, 516.0, 18, UI.MUTED, UI.BODY)

func _panel(r: Rect2, a := 0.55) -> void:
	draw_rect(r, Color(0.02, 0.03, 0.04, a))

## Laid out after the concept art: health bottom left, weapon bottom right, objective on top.
func _status() -> void:
	var w: Dictionary = player.WEAPONS[player.weapon]
	var base := Vector2(36, size.y - 36)
	# Soldier mark.
	draw_circle(base + Vector2(14, -52), 7, Color.WHITE)
	draw_polyline([base + Vector2(14, -44), base + Vector2(10, -24), base + Vector2(2, -2)], Color.WHITE, 6.0)
	draw_polyline([base + Vector2(10, -24), base + Vector2(22, -14), base + Vector2(24, -2)], Color.WHITE, 6.0)
	draw_polyline([base + Vector2(4, -34), base + Vector2(20, -38), base + Vector2(32, -36)], Color.WHITE, 4.0)
	var low: bool = player.health < 35
	_text("%d" % int(ceil(player.health)), base + Vector2(48, -24), 36, Color(1.0, 0.4, 0.3) if low else Color.WHITE)
	for i in 6:
		var full: bool = player.health > i * 100.0 / 6.0
		draw_rect(Rect2(base + Vector2(48 + i * 27, -14), Vector2(23, 10)), Color(0.92, 0.94, 0.96) if full else Color(1, 1, 1, 0.16))
	if player.armor > 0.0:
		draw_rect(Rect2(base + Vector2(48, -1), Vector2(158.0 * player.armor / 75.0, 4)), Color(0.45, 0.75, 1.0))
	var right := Vector2(size.x - 36, size.y - 40)
	_text(w.name.to_upper(), right + Vector2(-330, -48), 16, Color(0.8, 0.84, 0.88))
	var left: int = player.ammo[player.weapon]
	var dry: bool = player.reloading <= 0.0 and left <= maxi(1, int(player.WEAPONS[player.weapon].mag) / 5)
	_text("RELOADING" if player.reloading > 0.0 else "%d" % left, right + Vector2(-330, 0), 24 if player.reloading > 0.0 else 44, Color(1.0, 0.45, 0.25) if dry else Color.WHITE)
	# Say what to do before the gun clicks empty.
	if dry and player.alive and not game.show_help:
		var spare: int = player.reserve[player.weapon]
		if spare > 0:
			_text("%s: reload" % Pad.key("R", "x"), Vector2(size.x * 0.5, size.y * 0.5 + 42), 20, Color(1.0, 0.75, 0.25), true)
		elif left == 0:
			_text("Out of ammo: %s switches weapon" % Pad.key("1 to 4", "y"), Vector2(size.x * 0.5, size.y * 0.5 + 42), 20, Color(1.0, 0.45, 0.25), true)
	if player.reloading <= 0.0:
		_text("| %d" % player.reserve[player.weapon], right + Vector2(-268, 0), 22, Color(0.75, 0.78, 0.82))
	# Grenades and charges.
	draw_circle(right + Vector2(-146, -12), 10, Color.WHITE)
	draw_rect(Rect2(right + Vector2(-150, -28), Vector2(8, 7)), Color.WHITE)
	_text("%d" % player.grenades, right + Vector2(-128, -3), 24)
	draw_rect(Rect2(right + Vector2(-78, -27), Vector2(15, 26)), Color.WHITE)
	draw_rect(Rect2(right + Vector2(-74, -22), Vector2(7, 5)), Color(1.0, 0.25, 0.2))
	_text("%d" % player.charges, right + Vector2(-52, -3), 24)
	if player.planted.size() > 0:
		_text(Pad.key("F", "lb").to_upper() + " TO BLOW", right + Vector2(-80, -40), 16, Color(1.0, 0.5, 0.35))
	# Objective.
	var mid := size.x * 0.5
	_panel(Rect2(mid - 190, 14, 380, 58))
	var d := Vector2(mid - 158, 43)
	draw_polyline([d + Vector2(0, -15), d + Vector2(15, 0), d + Vector2(0, 15), d + Vector2(-15, 0), d + Vector2(0, -15)], Color(1.0, 0.7, 0.2), 3.0)
	draw_circle(d, 3.5, Color(1.0, 0.7, 0.2))
	_text("OBJECTIVE", Vector2(mid - 126, 36), 14, Color(0.75, 0.78, 0.82))
	_text("BLUE %d  :  %d ORANGE" % [Net.score[0], Net.score[1]] if game.online and not Net.vs_droids() else ("YOUR TEAM %d  :  %d DROIDS" % [Net.score[0], Net.score[1]] if game.online and Net.mode == "bots" else game.level.objective), Vector2(mid - 126, 60), 21)

func _minimap() -> void:
	var c := Vector2(size.x - 112, 112)
	var r := 86.0
	draw_circle(c, r, Color(0.02, 0.04, 0.05, 0.62))
	draw_arc(c, r, 0, TAU, 64, Color(1, 1, 1, 0.45), 2.0)
	var me := Vector2(player.global_position.x, player.global_position.z)
	var turn: float = player.rotation.y
	var put := func(p: Vector2) -> Vector2: return (p - me).rotated(turn) * 5.0
	for wall in game.level.walls:
		var a: Vector2 = put.call(wall.a)
		var b: Vector2 = put.call(wall.b)
		var hit := Geometry2D.segment_intersects_circle(a, b, Vector2.ZERO, r - 4)
		if a.length() > r - 4 and hit >= 0.0:
			a = a.lerp(b, hit)
		var back := Geometry2D.segment_intersects_circle(b, a, Vector2.ZERO, r - 4)
		if b.length() > r - 4 and back >= 0.0:
			b = b.lerp(a, back)
		if a.length() <= r and b.length() <= r:
			draw_line(c + a, c + b, Color(0.7, 0.76, 0.8, 0.7), 2.0)
	# Droids only show once they are alert or close.
	for droid in game.droids:
		if droid.health > 0.0 and (droid.state != droid.S.PATROL or droid.global_position.distance_to(player.global_position) < 9.0):
			var p: Vector2 = put.call(Vector2(droid.global_position.x, droid.global_position.z))
			if p.length() < r - 6:
				draw_circle(c + p, 4.0, Color(1.0, 0.25, 0.2))
	draw_colored_polygon([c + Vector2(0, -8), c + Vector2(6, 7), c + Vector2(-6, 7)], Color(1.0, 0.75, 0.25))
	if game.online:
		var team: int = Net.team_of(Net.my_id())
		for a in game.avatars.values():
			if a.team == team:
				var mate: Vector2 = put.call(Vector2(a.global_position.x, a.global_position.z))
				if mate.length() < r - 6:
					draw_circle(c + mate, 4.0, Net.COLOURS[team])
		if not Net.vs_droids():
			_text("YOU ARE " + Net.TEAMS[team], c + Vector2(0, r + 20), 16, Net.COLOURS[team], true)
			return
	_text("%d LEFT" % game.droids_left(), c + Vector2(0, r + 20), 16, Color.WHITE, true)
	var alert: String = game.alert_level()
	_text(alert, c + Vector2(0, r + 42), 16, {"UNDETECTED": Color(0.5, 0.9, 1.0), "SUSPICIOUS": Color(1.0, 0.8, 0.2), "SPOTTED": Color(1.0, 0.3, 0.2)}[alert], true)
