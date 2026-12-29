extends Node3D
## Hands and guns, animated in code: bob, sway, recoil, draw, reload, aim.

var models: Array[Node3D] = []
var mags: Array[Node3D] = []
var rig: Node3D
var current := 0
var ads := 0.0
var speed := 0.0
var sprinting := false
var blocked := false
var scoped := false
var sway := Vector2.ZERO
var _sway := Vector2.ZERO
var _kick := 0.0
var _draw := 0.0
var _reload := 0.0
var _reload_len := 1.0
var _throw := 0.0
var _time := 0.0
var _lower := 0.0

const SIGHT := [0.118, 0.13, 0.15, 0.085]
const LENGTH := [0.62, 0.74, 0.98, 0.26]

func _ready() -> void:
	rig = Node3D.new()
	add_child(rig)
	for i in 4:
		var m := _build(i)
		rig.add_child(m)
		models.append(m)

func _build(i: int) -> Node3D:
	var g := Node3D.new()
	var dark := Fx.mat(Color(0.09, 0.1, 0.11), 0.4, 0.75)
	var body := Fx.mat([Color(0.2, 0.23, 0.2), Color(0.34, 0.26, 0.16), Color(0.16, 0.2, 0.27), Color(0.13, 0.13, 0.14)][i], 0.45, 0.6, 0.0, 0.2)
	var glove := Fx.mat(Color(0.12, 0.11, 0.1), 0.85, 0.0, 0.0, 0.3)
	var sleeve := Fx.mat(Color(0.19, 0.22, 0.17), 0.95, 0.0, 0.0, 0.45)
	var glow := Fx.mat(Color(0.2, 0.9, 1.0), 0.4, 0.0, 2.5)
	var length: float = LENGTH[i]
	var rear := -0.02
	var mid := rear - length * 0.3
	Fx.box(g, Vector3(0.055, 0.085, length * 0.62), Vector3(0, 0, mid), body)
	Fx.box(g, Vector3(0.024, 0.024, length * 0.45), Vector3(0, 0.018, rear - length * 0.8), dark)
	Fx.box(g, Vector3(0.038, 0.038, 0.05), Vector3(0, 0.018, rear - length), dark)
	Fx.box(g, Vector3(0.05, 0.11, 0.055), Vector3(0, -0.085, rear - 0.01), dark).rotation.x = -0.3
	var mag := Node3D.new()
	g.add_child(mag)
	mags.append(mag)
	Fx.box(mag, Vector3(0.042, 0.15 if i < 2 else 0.09, 0.075), Vector3(0, -0.11 if i < 3 else -0.1, mid - (0.06 if i < 3 else -0.1)), dark).rotation.x = 0.2
	# Sights: two posts that line up with the screen centre when aiming.
	var sy: float = SIGHT[i]
	if i == 2:
		var tube := CylinderMesh.new()
		tube.top_radius = 0.033
		tube.bottom_radius = 0.033
		tube.height = 0.3
		var t := MeshInstance3D.new()
		t.mesh = tube
		t.material_override = dark
		t.rotation.x = PI / 2
		t.position = Vector3(0, sy - 0.04, mid)
		g.add_child(t)
	else:
		for dx in [-0.019, 0.019]:
			Fx.box(g, Vector3(0.008, 0.034, 0.012), Vector3(dx, sy - 0.022, rear - 0.05), dark)
		Fx.box(g, Vector3(0.007, sy - 0.038, 0.012), Vector3(0, (sy + 0.038) * 0.5 - 0.02, mid - length * 0.3), dark)
		Fx.box(g, Vector3(0.006, 0.006, 0.006), Vector3(0, sy - 0.004, mid - length * 0.3), glow)
	Fx.box(g, Vector3(0.058, 0.008, length * 0.3), Vector3(0, -0.01, mid), glow if i == 2 else dark)
	if i < 3:
		Fx.box(g, Vector3(0.048, 0.075, 0.2), Vector3(0, -0.012, rear + 0.1), body)
	# Arms: right on the grip, left on the fore end (or cupping the pistol).
	Fx.box(g, Vector3(0.075, 0.07, 0.085), Vector3(0.012, -0.085, rear + 0.01), glove)
	var ra := Fx.box(g, Vector3(0.095, 0.095, 0.34), Vector3(0.07, -0.15, rear + 0.19), sleeve)
	ra.rotation = Vector3(0.35, 0.35, 0)
	var front := mid - length * 0.18 if i < 3 else rear - 0.01
	Fx.box(g, Vector3(0.08, 0.06, 0.09), Vector3(-0.014, -0.07 if i < 3 else -0.11, front), glove)
	var la := Fx.box(g, Vector3(0.09, 0.09, 0.42), Vector3(-0.14, -0.15, front + 0.18), sleeve)
	la.rotation = Vector3(0.35, -0.6, 0)
	g.visible = false
	return g

func show_weapon(i: int) -> void:
	current = i
	_draw = 1.0
	_reload = 0.0
	for k in models.size():
		models[k].visible = k == i
		mags[k].position = Vector3.ZERO

func kick(amount: float) -> void:
	_kick = minf(1.6, _kick + 0.45 + amount * 12.0)

func reload(length: float) -> void:
	_reload = length
	_reload_len = length

func throw() -> void:
	_throw = 1.0

func muzzle() -> Vector3:
	return models[current].to_global(Vector3(0, 0.018, -LENGTH[current] - 0.06))

func _process(delta: float) -> void:
	_time += delta * (speed * 2.3 if speed > 0.3 else 1.4)
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-delta * 13.0))
	_draw = move_toward(_draw, 0.0, delta * 3.2)
	_throw = move_toward(_throw, 0.0, delta * 2.4)
	_reload = maxf(0.0, _reload - delta)
	_sway = _sway.lerp(sway.limit_length(60.0), 1.0 - exp(-delta * 10.0))
	sway = sway.lerp(Vector2.ZERO, 1.0 - exp(-delta * 18.0))
	_lower = move_toward(_lower, 1.0 if blocked else 0.0, delta * 6.0)
	var hip := Vector3(0.17, -0.17, -0.3) if current < 3 else Vector3(0.14, -0.15, -0.38)
	var aim := Vector3(0, -SIGHT[current], -0.22 if current < 3 else -0.4)
	var pos := hip.lerp(aim, ads)
	var steady := 1.0 - ads * 0.85
	var bob := clampf(speed / 3.6, 0.12, 1.5) * steady
	pos += Vector3(sin(_time * 1.5) * 0.008, -absf(cos(_time * 1.5)) * 0.009, 0) * bob
	pos += Vector3(-_sway.x * 0.00022, _sway.y * 0.00022, 0) * steady
	pos.z += _kick * 0.045
	var rot := Vector3(_kick * 0.07 * (1.0 - ads * 0.6), _sway.x * 0.0009 * steady, _sway.x * 0.0012 * steady)
	if sprinting:
		pos += Vector3(-0.07, -0.02, 0.02)
		rot += Vector3(-0.15, 0.65, 0.2)
	rot.x -= _lower * 0.75
	pos.y -= _lower * 0.07
	pos.y -= _draw * _draw * 0.28
	rot.x -= _draw * 0.6
	pos.y -= sin(_throw * PI) * 0.16
	rot.z += sin(_throw * PI) * 0.5
	if _reload > 0.0:
		# Tilt, drop the magazine, seat a new one, rack.
		var t := 1.0 - _reload / _reload_len
		var tilt := smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.82, 1.0, t))
		rot += Vector3(0.12, 0.15, 0.6) * tilt
		pos += Vector3(-0.03, -0.035, 0.02) * tilt
		mags[current].position.y = -0.3 * (smoothstep(0.18, 0.36, t) - smoothstep(0.48, 0.68, t))
		if t > 0.72 and t < 0.86:
			pos.z += sin((t - 0.72) / 0.14 * PI) * 0.035
	else:
		mags[current].position.y = 0.0
	rig.position = pos
	rig.rotation = rot
	rig.visible = not scoped
