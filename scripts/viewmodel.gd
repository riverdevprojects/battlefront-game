extends Node3D
## First-person hands and guns, built and animated in code.
##
## Each gun is one shared multi-material mesh plus a few moving parts: magazine, charging
## handle / bolt / slide, the bolt carrier seen through the ejection port, trigger and muzzle
## flash. The hands are articulated (three jointed segments per finger, a jointed thumb), so
## they wrap the grips, squeeze the trigger, carry magazines and rack handles. Reloads, the
## sniper's bolt cycle and grenade throws are short keyed tracks; recoil is a damped spring.
##
## Model space: the barrel points down -Z, the bore is at y = 0.018 and the sights sit on
## x = 0, y = SIGHT[i], so aiming (rig at (0, -SIGHT, z)) centres them on screen.

const MK := preload("res://scripts/meshkit.gd")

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

## Recoil impulse per gun: (push back m/s, muzzle climb rad/s, random roll rad/s).
const RECOIL := [Vector3(0.6, 1.1, 0.25), Vector3(1.0, 1.9, 0.4), Vector3(1.6, 3.4, 0.5), Vector3(0.75, 3.0, 0.35)]
## How far the bolt carrier / slide flies back per shot, and how far a hand racks it.
const BLOWBACK := [0.028, 0.03, 0.0, 0.032]
const RACK := [0.065, 0.085, 0.075, 0.036]
## Where each forearm heads (from the wrist) toward an elbow that stays off screen.
const ELBOW_R := [Vector3(0.08, -0.09, 0.3), Vector3(0.08, -0.09, 0.3), Vector3(0.08, -0.09, 0.3), Vector3(0.1, -0.12, 0.28)]
const ELBOW_L := [Vector3(-0.15, -0.14, 0.28), Vector3(-0.15, -0.14, 0.28), Vector3(-0.15, -0.14, 0.3), Vector3(-0.17, -0.14, 0.25)]
## Fingers (right hand, index first): knuckle x, knuckle z, segment lengths, width, splay.
const FINGERS := [
	[-0.027, -0.09, [0.042, 0.025, 0.02], 0.0175, 0.06],
	[-0.009, -0.093, [0.046, 0.028, 0.021], 0.018, 0.0],
	[0.009, -0.091, [0.043, 0.027, 0.02], 0.017, -0.045],
	[0.026, -0.084, [0.034, 0.021, 0.018], 0.015, -0.1],
]
const CURL_MAX := [1.45, 1.6, 1.2]
const THUMB := [[0.042, 0.023], [0.032, 0.021], [0.026, 0.019]]
const THUMB_MAX := [0.35, 0.65, 0.75]
const L_CURL := [0.62, 0.55, 0.5, 0.8]

# Per-gun moving parts and rest poses.
var _handles: Array[Node3D] = []
var _handle_rest: Array[Transform3D] = []
var _blowers: Array[Node3D] = []
var _blower_rest: Array[Vector3] = []
var _triggers: Array[Node3D] = []
var _flashes: Array[Node3D] = []
var _flashes2: Array[Node3D] = []
var _mag_rest: Array[Transform3D] = []
var _r_rest: Array[Transform3D] = []
var _l_rest: Array[Transform3D] = []
var _l_mag: Array[Transform3D] = []
var _l_handle: Array[Transform3D] = []
var _r_bolt := Transform3D.IDENTITY

# Hands: index 0 right, 1 left.
var _hands: Array[Node3D] = []
var _fingers: Array = []
var _thumbs: Array = []
var _arms: Array[Node3D] = []

# Animation state.
var _rec := Vector3.ZERO
var _rec_v := Vector3.ZERO
var _blow := 1.0
var _trig := 0.0
var _flash_t := 0.0
var _bolt_t := -1.0
var _sprint := 0.0
var _bump := 0.0
var _rack := 0.0
var _bolt_lift := 0.0
var _mag_xf := Transform3D.IDENTITY
var _rx := Transform3D.IDENTITY
var _lx := Transform3D.IDENTITY
var _r_curl := 0.9
var _r_index := 0.42
var _r_thumb := 0.45
var _l_curl := 0.6
var _l_thumb := 0.35

func _ready() -> void:
	rig = Node3D.new()
	add_child(rig)
	for i in 4:
		var m := _build(i)
		rig.add_child(m)
		models.append(m)
	for side in 2:
		_make_hand(side == 1)
		_arms.append(_mi(rig, _arm_mesh(side == 1)))
	_mag_xf = _mag_rest[current]

# --- public API --------------------------------------------------------------------------
	_light_hands()

func show_weapon(i: int) -> void:
	current = i
	_draw = 1.0
	_reload = 0.0
	_bolt_t = -1.0
	_rack = 0.0
	_bolt_lift = 0.0
	for k in models.size():
		models[k].visible = k == i
		mags[k].transform = _mag_rest[k]

func kick(amount: float) -> void:
	var r: Vector3 = RECOIL[current]
	var s := 1.0 + clampf(amount * 4.0, 0.0, 0.3)
	_rec_v += Vector3(r.x, r.y * randf_range(0.85, 1.15), r.z * randf_range(-1.0, 1.0)) * s
	_blow = 0.0
	_trig = 1.0
	_flash_t = 0.05
	var f: Node3D = _flashes[current]
	f.rotation.z = randf() * TAU
	f.scale = Vector3.ONE * randf_range(0.75, 1.2)
	if current == 2:
		_bolt_t = 0.0

func reload(length: float) -> void:
	_reload = length
	_reload_len = length
	_bolt_t = -1.0

func throw() -> void:
	_throw = 1.0

func muzzle() -> Vector3:
	return models[current].to_global(Vector3(0, 0.018, -LENGTH[current] - 0.06))

# --- animation ---------------------------------------------------------------------------

static func _ph(t: float, a: float, b: float) -> float:
	var x := clampf((t - a) / (b - a), 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

## Ease through keyed transforms (times ascending, one transform per time).
static func _keys(t: float, times: Array, xfs: Array) -> Transform3D:
	var first: float = times[0]
	if t <= first:
		return xfs[0]
	for k in range(1, times.size()):
		var tb: float = times[k]
		if t <= tb:
			var ta: float = times[k - 1]
			var xa: Transform3D = xfs[k - 1]
			var xb: Transform3D = xfs[k]
			return xa.interpolate_with(xb, _ph(t, ta, tb))
	return xfs[xfs.size() - 1]

static func _fkeys(t: float, times: Array, values: Array) -> float:
	var first: float = times[0]
	if t <= first:
		return values[0]
	for k in range(1, times.size()):
		var tb: float = times[k]
		if t <= tb:
			var ta: float = times[k - 1]
			var va: float = values[k - 1]
			var vb: float = values[k]
			return lerpf(va, vb, _ph(t, ta, tb))
	return values[values.size() - 1]

static func _blow_curve(x: float) -> float:
	if x < 0.022:
		return x / 0.022
	return maxf(0.0, 1.0 - (x - 0.022) / 0.05)

func _l_off(i: int) -> Transform3D:
	var r: Transform3D = _l_rest[i]
	return Transform3D(r.basis * Basis.from_euler(Vector3(0.5, 0.2, 0.5)), r.origin + Vector3(-0.1, -0.3, 0.15))

func _process(delta: float) -> void:
	var dt := minf(delta, 0.033)
	_time += delta * (speed * 2.3 if speed > 0.3 else 1.4)
	_draw = move_toward(_draw, 0.0, delta * 2.6)
	_throw = move_toward(_throw, 0.0, delta * 2.4)
	_reload = maxf(0.0, _reload - delta)
	_flash_t -= delta
	_blow += delta
	_trig = maxf(0.0, _trig - delta * 9.0)
	if _bolt_t >= 0.0:
		_bolt_t += delta
		if _bolt_t > 0.85:
			_bolt_t = -1.0
	_sway = _sway.lerp(sway.limit_length(60.0), 1.0 - exp(-delta * 10.0))
	sway = sway.lerp(Vector2.ZERO, 1.0 - exp(-delta * 18.0))
	_lower = move_toward(_lower, 1.0 if blocked else 0.0, delta * 6.0)
	_sprint = move_toward(_sprint, 1.0 if sprinting else 0.0, delta * 5.0)
	# Recoil: a slightly underdamped spring, so the gun kicks and settles with a little bounce.
	_rec_v += (-_rec * 220.0 - _rec_v * 18.0) * dt
	_rec += _rec_v * dt
	_rec = _rec.clamp(Vector3(-0.02, -0.1, -0.15), Vector3(0.09, 0.35, 0.15))
	_kick = _rec.x

	var i := current
	var long := i < 3
	var hip := Vector3(0.17, -0.17, -0.3) if long else Vector3(0.14, -0.15, -0.38)
	var aim := Vector3(0, -SIGHT[i], -0.22 if long else -0.4)
	var pos := hip.lerp(aim, ads)
	var steady := 1.0 - ads * 0.85
	var bob := clampf(speed / 3.6, 0.12, 1.5) * steady
	var bt := _time * 1.5
	pos += Vector3(sin(bt) * 0.008, (cos(bt * 2.0) - 1.0) * 0.0045, 0) * bob
	pos += Vector3(-_sway.x * 0.00022, _sway.y * 0.00022, 0) * steady
	var rot := Vector3(0, _sway.x * 0.0009 * steady, _sway.x * 0.0012 * steady + sin(bt) * 0.012 * bob)
	pos.z += _rec.x * (1.0 - ads * 0.4)
	pos.y += _rec.y * 0.1 * (1.0 - ads * 0.5)
	rot.x += _rec.y * (1.0 - ads * 0.6)
	rot.z += _rec.z
	var sp := _sprint * _sprint * (3.0 - 2.0 * _sprint)
	pos += Vector3(-0.07, -0.02, 0.02) * sp
	rot += Vector3(-0.15, 0.65, 0.2) * sp
	rot.x -= _lower * 0.75
	pos.y -= _lower * 0.07
	# Draw: swing up from below with a slight overshoot.
	var e := 1.0 - _draw
	var drop := -(2.70158 * pow(e - 1.0, 3.0) + 1.70158 * pow(e - 1.0, 2.0))
	pos.y -= drop * 0.26
	pos.x += drop * 0.04
	rot.x -= drop * 0.7
	rot.z += drop * 0.35
	pos.y -= sin(_throw * PI) * 0.06
	rot.z += sin(_throw * PI) * 0.2

	# Default hold: right hand on the grip with a finger on the trigger, left on the support.
	_rx = _r_rest[i]
	_lx = _l_rest[i]
	_r_curl = 0.9
	_r_index = 0.42 + _trig * 0.2
	_r_thumb = 0.45
	_l_curl = L_CURL[i]
	_l_thumb = 0.35
	_mag_xf = _mag_rest[i]
	_rack = 0.0
	_bolt_lift = 0.0
	_bump = 0.0
	if _draw > 0.0:
		_lx = _l_off(i).interpolate_with(_l_rest[i], _ph(e, 0.3, 0.9))
	if _reload > 0.0:
		var t := 1.0 - _reload / _reload_len
		var tilt := _ph(t, 0.0, 0.12) * (1.0 - _ph(t, 0.86, 1.0))
		if long:
			rot += Vector3(0.1, 0.12, 0.5) * tilt
			pos += Vector3(-0.035, 0.03, 0.03) * tilt
			_reload_rifle(t)
		else:
			rot += Vector3(0.3, 0.12, 0.3) * tilt
			pos += Vector3(-0.02, 0.04, 0.03) * tilt
			_reload_pistol(t)
		_r_index = lerpf(_r_index, 0.1, tilt)
	elif _throw > 0.0:
		_throw_pose(1.0 - _throw)
	if i == 2 and _bolt_t >= 0.18 and _reload <= 0.0:
		_bolt_pose(clampf((_bolt_t - 0.18) / 0.62, 0.0, 1.0))
	pos.y += _bump * 0.012
	rot.x += _bump * 0.035

	rig.position = pos
	rig.rotation = rot
	rig.visible = not scoped
	_apply_parts()
	_place_hand(0, _rx, _r_curl, _r_index, _r_thumb)
	_place_hand(1, _lx, _l_curl, _l_curl, _l_thumb)

## Magazine change for the long guns: the left hand strips the old magazine, takes it off
## screen, brings the fresh one up, rocks it in, then racks the handle (sniper: works the bolt).
func _reload_rifle(t: float) -> void:
	var i := current
	var rest: Transform3D = _mag_rest[i]
	var up := rest.basis.y
	var out := Transform3D(rest.basis * Basis.from_euler(Vector3(0.25, 0.0, 0.3)), rest.origin - up * 0.13 + Vector3(-0.02, 0, 0.02))
	var off := Transform3D(rest.basis * Basis.from_euler(Vector3(0.7, 0.3, 0.9)), rest.origin + Vector3(-0.1, -0.38, 0.14))
	var align := Transform3D(rest.basis * Basis.from_euler(Vector3(-0.12, 0, 0.1)), rest.origin - up * 0.075 + Vector3(-0.005, 0, -0.008))
	_mag_xf = _keys(t, [0.0, 0.2, 0.3, 0.42, 0.46, 0.56, 0.62], [rest, rest, out, off, off, align, rest])
	var grip: Transform3D = _l_mag[i]
	var on_mag := rest * grip
	var lrest: Transform3D = _l_rest[i]
	var seat := clampf((t - 0.6) / 0.08, 0.0, 1.0)
	_bump = sin(seat * PI) * (1.0 - seat)
	if t >= 0.16 and t <= 0.62:
		_lx = _mag_xf * grip
	if i == 2:
		if t < 0.16 or t > 0.62:
			_lx = _keys(t, [0.0, 0.16, 0.62, 0.74], [lrest, on_mag, on_mag, lrest])
		_l_curl = _fkeys(t, [0.0, 0.1, 0.16, 0.2, 0.6, 0.66, 0.74], [L_CURL[i], 0.2, 0.2, 0.55, 0.55, 0.25, L_CURL[i]])
		if t > 0.66:
			_bolt_pose(clampf((t - 0.66) / 0.28, 0.0, 1.0))
		return
	var travel: float = RACK[i]
	var pull := _ph(t, 0.74, 0.8) * (1.0 - _ph(t, 0.805, 0.83))
	_rack = pull * travel
	var hr: Transform3D = _handle_rest[i]
	var on_handle := hr * _l_handle[i]
	var reach := Transform3D(on_handle.basis, on_handle.origin + Vector3(-0.02, 0.03, -0.03))
	var pulled := Transform3D(on_handle.basis, on_handle.origin + Vector3(0, 0, travel))
	var away := Transform3D(pulled.basis, pulled.origin + Vector3(-0.03, 0.04, 0.03))
	if t > 0.74 and t < 0.805:
		_lx = Transform3D(on_handle.basis, on_handle.origin + Vector3(0, 0, _rack))
	elif t < 0.16 or t > 0.62:
		_lx = _keys(t, [0.0, 0.16, 0.62, 0.68, 0.74, 0.805, 0.86, 1.0], [lrest, on_mag, on_mag, reach, on_handle, pulled, away, lrest])
	_l_curl = _fkeys(t, [0.0, 0.1, 0.16, 0.2, 0.6, 0.66, 0.72, 0.74, 0.8, 0.84, 0.95], [L_CURL[i], 0.2, 0.2, 0.55, 0.55, 0.25, 0.3, 0.95, 0.95, 0.3, L_CURL[i]])
	_l_thumb = _fkeys(t, [0.0, 0.16, 0.2, 0.6, 0.7, 0.95], [0.35, 0.2, 0.6, 0.6, 0.2, 0.35])
	var release := clampf((t - 0.805) / 0.08, 0.0, 1.0)
	_bump += sin(release * PI) * (1.0 - release) * 0.8

## Sidearm: the empty magazine drops free, the left hand brings a new one up into the grip,
## slaps it home, then racks the slide overhand.
func _reload_pistol(t: float) -> void:
	var rest: Transform3D = _mag_rest[3]
	var up := rest.basis.y
	var drop1 := Transform3D(rest.basis, rest.origin - up * 0.1)
	var drop2 := Transform3D(rest.basis * Basis.from_euler(Vector3(0.8, 0.4, 0.6)), rest.origin + Vector3(0.03, -0.42, 0.06))
	var off := Transform3D(rest.basis * Basis.from_euler(Vector3(-0.6, 0.2, -0.5)), rest.origin + Vector3(-0.12, -0.36, 0.1))
	var align := Transform3D(rest.basis * Basis.from_euler(Vector3(0.1, 0, 0)), rest.origin - up * 0.06 + Vector3(-0.004, 0, 0.004))
	_mag_xf = _keys(t, [0.12, 0.19, 0.29, 0.3, 0.48, 0.58], [rest, drop1, drop2, off, align, rest])
	var grip: Transform3D = _l_mag[3]
	var lrest: Transform3D = _l_rest[3]
	var hr: Transform3D = _handle_rest[3]
	var on_slide := hr * _l_handle[3]
	var travel: float = RACK[3]
	_rack = _ph(t, 0.72, 0.79) * (1.0 - _ph(t, 0.795, 0.815)) * travel
	var reach := Transform3D(on_slide.basis, on_slide.origin + Vector3(-0.02, 0.04, -0.02))
	var pulled := Transform3D(on_slide.basis, on_slide.origin + Vector3(0, 0, travel))
	var away := Transform3D(pulled.basis, pulled.origin + Vector3(-0.04, 0.03, 0.03))
	var carry := off * grip
	if t >= 0.3 and t <= 0.6:
		_lx = _mag_xf * grip
	elif t > 0.72 and t < 0.795:
		_lx = Transform3D(on_slide.basis, on_slide.origin + Vector3(0, 0, _rack))
	else:
		_lx = _keys(t, [0.0, 0.18, 0.28, 0.3, 0.6, 0.66, 0.72, 0.795, 0.86, 1.0], [lrest, _l_off(3), carry, carry, rest * grip, reach, on_slide, pulled, away, lrest])
	_l_curl = _fkeys(t, [0.0, 0.18, 0.28, 0.6, 0.66, 0.7, 0.72, 0.8, 0.86, 0.96], [L_CURL[3], 0.4, 0.6, 0.6, 0.2, 0.2, 0.8, 0.8, 0.3, L_CURL[3]])
	var seat := clampf((t - 0.57) / 0.08, 0.0, 1.0)
	var release := clampf((t - 0.795) / 0.08, 0.0, 1.0)
	_bump = sin(seat * PI) * (1.0 - seat) + sin(release * PI) * (1.0 - release) * 0.8

## Sniper bolt: hand to the knob, lift, pull back, push forward, lock down, back to the grip.
func _bolt_pose(s: float) -> void:
	var lift := _ph(s, 0.15, 0.3) * (1.0 - _ph(s, 0.68, 0.8))
	var back := _ph(s, 0.3, 0.5) * (1.0 - _ph(s, 0.5, 0.68))
	_bolt_lift = lift * 1.05
	_rack = back * float(RACK[2])
	var hr: Transform3D = _handle_rest[2]
	var bolt := Transform3D(Basis(Vector3.BACK, _bolt_lift), hr.origin + Vector3(0, 0, _rack))
	var w := _ph(s, 0.0, 0.15) * (1.0 - _ph(s, 0.8, 1.0))
	_rx = _r_rest[2].interpolate_with(bolt * _r_bolt, w)
	_r_curl = lerpf(0.9, 0.7, w)
	_r_index = lerpf(_r_index, 0.6, w)
	_r_thumb = lerpf(0.45, 0.75, w)
	var snap := clampf((s - 0.68) / 0.1, 0.0, 1.0)
	_bump += sin(snap * PI) * (1.0 - snap) * 0.5

## Grenade / charge: the left hand winds up, throws, and comes back to the gun.
func _throw_pose(s: float) -> void:
	var i := current
	var lrest: Transform3D = _l_rest[i]
	var wind := Transform3D(lrest.basis * Basis.from_euler(Vector3(-0.6, 0.3, 0.4)), lrest.origin + Vector3(-0.08, 0.1, 0.16))
	var out := Transform3D(lrest.basis * Basis.from_euler(Vector3(0.5, -0.2, -0.3)), lrest.origin + Vector3(0.0, 0.16, -0.3))
	_lx = _keys(s, [0.0, 0.3, 0.52, 0.75, 1.0], [lrest, wind, out, _l_off(i), lrest])
	_l_curl = _fkeys(s, [0.0, 0.3, 0.45, 0.55, 0.8, 1.0], [L_CURL[i], 0.85, 0.85, 0.1, 0.3, L_CURL[i]])

func _apply_parts() -> void:
	var i := current
	mags[i].transform = _mag_xf
	var blow := _blow_curve(_blow) * float(BLOWBACK[i])
	var h: Node3D = _handles[i]
	var hr: Transform3D = _handle_rest[i]
	if i == 2:
		h.transform = Transform3D(Basis(Vector3.BACK, _bolt_lift), hr.origin + Vector3(0, 0, _rack))
	elif i == 3:
		h.position = hr.origin + Vector3(0, 0, _rack + blow)
	else:
		h.position = hr.origin + Vector3(0, 0, _rack)
		var bl: Node3D = _blowers[i]
		bl.position = _blower_rest[i] + Vector3(0, 0, minf(maxf(blow, _rack * 0.4), 0.028))
	var tr: Node3D = _triggers[i]
	tr.rotation.x = -0.35 * _trig
	var f: Node3D = _flashes[i]
	f.visible = _flash_t > 0.0
	var f2: Node3D = _flashes2[i]
	if f2 != null:
		f2.visible = _flash_t > 0.0

## Pose one hand: transform in rig space, finger curl (0 open .. 1 fist), index and thumb.
func _place_hand(h: int, xf: Transform3D, curl: float, index: float, thumb: float) -> void:
	_hands[h].transform = xf
	var fingers: Array = _fingers[h]
	for f in 4:
		var c := index if f == 0 else minf(curl * (1.0 + 0.04 * f), 1.05)
		var splay: float = FINGERS[f][4]
		var segs: Array = fingers[f]
		for k in 3:
			var n: Node3D = segs[k]
			var cm: float = CURL_MAX[k]
			n.rotation = Vector3(-c * cm, splay * (1.0 - c * 0.6) if k == 0 else 0.0, 0)
	var th: Array = _thumbs[h]
	for k in 3:
		var n: Node3D = th[k]
		var tm: float = THUMB_MAX[k]
		n.rotation = Vector3(-thumb * tm, 0, 0)
	# Forearm: from the wrist toward an off-screen elbow, rolled with the back of the hand.
	var off: Vector3 = ELBOW_R[current] if h == 0 else ELBOW_L[current]
	var z := off.normalized()
	var up := xf.basis.y
	var y := up - z * up.dot(z)
	if y.length_squared() < 0.0001:
		y = Vector3.UP - z * z.y
	y = y.normalized()
	_arms[h].transform = Transform3D(Basis(y.cross(z), y, z), xf.origin)

# --- construction ------------------------------------------------------------------------

func _mi(parent: Node, mesh: Mesh, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Hand transform that wraps a bar. across runs index -> pinky, back is where the back of the
## hand faces, centre is the bar centre under the middle of the hand. The hand's own origin is
## the wrist; the gripped bar sits `lift` under the palm and `depth` toward the fingers.
func _grip(left: bool, across: Vector3, back: Vector3, centre: Vector3, lift := 0.031, depth := 0.075) -> Transform3D:
	var x := across.normalized() * (-1.0 if left else 1.0)
	var y := (back - x * back.dot(x)).normalized()
	var z := x.cross(y)
	var b := Basis(x, y, z)
	return Transform3D(b, centre - b * Vector3(0, -lift, -depth))

func _build(i: int) -> Node3D:
	var g := Node3D.new()
	g.visible = false
	_mi(g, _gun_mesh(i, "body"))
	var mag := _mi(g, _gun_mesh(i, "mag"))
	mags.append(mag)
	var handle := _mi(g, _gun_mesh(i, "handle"))
	_handles.append(handle)
	var trig := _mi(g, _gun_mesh(i, "trigger"))
	_triggers.append(trig)
	var flash := _mi(g, _gun_mesh(i, "flash"))
	flash.visible = false
	_flashes.append(flash)
	var blower: Node3D = null
	var flash2: Node3D = null
	var mag_rest := Transform3D.IDENTITY
	var d := Vector3.DOWN
	match i:
		0:
			mag_rest = Transform3D(Basis.IDENTITY, Vector3(0, -0.035, -0.095))
			handle.position = Vector3(0, 0.054, 0.055)
			blower = _mi(g, _gun_mesh(i, "blower"), Vector3(0.0222, 0.033, -0.04))
			trig.position = Vector3(0, -0.02, -0.006)
			flash.position = Vector3(0, 0.018, -0.656)
			d = Vector3(0, -cos(0.3), sin(0.3))
			var top := Vector3(0, -0.07, 0.045) - d * 0.05
			_r_rest.append(_grip(false, d, Vector3.RIGHT, top + d * 0.036))
			_l_rest.append(_grip(true, Vector3(0.7, 0, 1), Vector3(-0.35, -1, 0), Vector3(0, 0.032, -0.33), 0.042))
			_l_mag.append(_grip(true, Vector3.DOWN, Vector3(-1, 0, 0.3), Vector3(0, -0.07, -0.005), 0.03, 0.07))
			_l_handle.append(_grip(true, Vector3.LEFT, Vector3(0, 0.45, -0.89), Vector3(-0.012, 0.0, 0.02), 0.02, 0.08))
		1:
			mag_rest = Transform3D(Basis.IDENTITY, Vector3(0, -0.05, -0.1))
			handle.position = Vector3(-0.028, 0.04, -0.17)
			blower = _mi(g, _gun_mesh(i, "blower"), Vector3(0.0267, 0.038, -0.04))
			trig.position = Vector3(0, -0.028, -0.004)
			flash.position = Vector3(0, 0.018, -0.761)
			d = Vector3(0, -cos(0.28), sin(0.28))
			var top := Vector3(0, -0.08, 0.05) - d * 0.0525
			_r_rest.append(_grip(false, d, Vector3.RIGHT, top + d * 0.037))
			_l_rest.append(_grip(true, Vector3(0.7, 0, 1), Vector3(-0.35, -1, 0), Vector3(0, 0.03, -0.27), 0.044))
			_l_mag.append(_grip(true, Vector3.DOWN, Vector3(-1, 0, 0.3), Vector3(0, -0.07, 0.0), 0.033, 0.075))
			_l_handle.append(_grip(true, Vector3(0, 0, 1), Vector3(-1, 0.4, 0), Vector3(-0.014, 0, 0), 0.025, 0.07))
		2:
			mag_rest = Transform3D(Basis.IDENTITY, Vector3(0, -0.03, -0.09))
			handle.position = Vector3(0, 0.02, 0.04)
			trig.position = Vector3(0, -0.032, 0.03)
			flash.position = Vector3(0, 0.018, -1.001)
			d = Vector3(0, -cos(0.2), sin(0.2))
			var top := Vector3(0, -0.075, 0.07) - d * 0.05
			_r_rest.append(_grip(false, d, Vector3.RIGHT, top + d * 0.036))
			_l_rest.append(_grip(true, Vector3(0.6, 0, 1), Vector3(-0.2, -1, 0), Vector3(0, -0.005, -0.4), 0.034))
			_l_mag.append(_grip(true, Vector3.DOWN, Vector3(-1, 0, 0.3), Vector3(0, -0.025, 0.0), 0.03, 0.075))
			_l_handle.append(_l_rest[2])
			_r_bolt = _grip(false, Vector3(0, 0, -1), Vector3(0.5, 0.86, 0), Vector3(0.045, -0.019, 0.021), 0.022, 0.07)
		_:
			mag_rest = Transform3D(Basis.from_euler(Vector3(-0.25, 0, 0)), Vector3(0, -0.009, 0.007))
			handle.position = Vector3.ZERO
			blower = handle
			trig.position = Vector3(0, -0.012, -0.02)
			flash.position = Vector3(0, 0.018, -0.25)
			flash2 = _mi(g, _gun_mesh(i, "flash2"), Vector3(0, 0.058, -0.205))
			flash2.rotation.x = PI * 0.5
			flash2.visible = false
			d = Vector3(0, -cos(0.25), sin(0.25))
			var top := Vector3(0, -0.06, 0.02) - d * 0.0525
			_r_rest.append(_grip(false, d, Vector3.RIGHT, top + d * 0.038))
			_l_rest.append(_grip(true, d, Vector3(-1, -0.15, -0.35), top + d * 0.05 + Vector3(-0.012, 0, -0.02), 0.046, 0.075))
			_l_mag.append(_grip(true, Vector3.DOWN, Vector3(-1, 0, 0.2), Vector3(0, -0.08, 0), 0.027, 0.06))
			_l_handle.append(_grip(true, Vector3(0, 0, -1), Vector3(-0.25, 1, 0), Vector3(0, 0.03, -0.01), 0.043, 0.07))
	mag.transform = mag_rest
	_mag_rest.append(mag_rest)
	_handle_rest.append(handle.transform)
	_blowers.append(blower)
	_blower_rest.append(blower.position if blower != null else Vector3.ZERO)
	_flashes2.append(flash2)
	return g

func _make_hand(left: bool) -> void:
	var root := Node3D.new()
	rig.add_child(root)
	var holder := Node3D.new()
	if left:
		holder.scale = Vector3(-1, 1, 1)
	root.add_child(holder)
	_mi(holder, _palm_mesh())
	var fingers: Array = []
	for f in 4:
		var spec: Array = FINGERS[f]
		var lens: Array = spec[2]
		var w: float = spec[3]
		var parent: Node3D = holder
		var at := Vector3(spec[0], -0.002, spec[1])
		var segs: Array = []
		for k in 3:
			var l: float = lens[k]
			var seg := _mi(parent, _seg_mesh(l, w * (1.0 - 0.07 * k), k == 0, k == 2), at)
			segs.append(seg)
			parent = seg
			at = Vector3(0, 0, -l)
		fingers.append(segs)
	_fingers.append(fingers)
	# Thumb: a base frame whose -Z runs along the thumb and whose -Y is the way it flexes.
	var base := Node3D.new()
	base.position = Vector3(-0.03, -0.012, -0.028)
	var dir := Vector3(-0.45, -0.3, -0.84).normalized()
	var flex := Vector3(0.8, -0.55, -0.1)
	flex = (flex - dir * flex.dot(dir)).normalized()
	var bz := -dir
	var by := -flex
	base.basis = Basis(by.cross(bz), by, bz)
	holder.add_child(base)
	var thumb: Array = []
	var tparent: Node3D = base
	var tat := Vector3.ZERO
	for k in 3:
		var spec: Array = THUMB[k]
		var l: float = spec[0]
		var w: float = spec[1]
		var seg := _mi(tparent, _seg_mesh(l, w, k == 0, k == 2), tat)
		thumb.append(seg)
		tparent = seg
		tat = Vector3(0, 0, -l)
	_thumbs.append(thumb)
	_hands.append(root)

# --- meshes ------------------------------------------------------------------------------

static func _m(kind: String, i := 0) -> StandardMaterial3D:
	match kind:
		"dark": return MK.mat(Color(0.075, 0.08, 0.085), 0.42, 0.6, 0.0, 0.12, 14.0)
		"body":
			var c: Color = [Color(0.2, 0.23, 0.2), Color(0.34, 0.26, 0.16), Color(0.16, 0.2, 0.27), Color(0.12, 0.12, 0.13)][i]
			return MK.mat(c, 0.6, 0.15, 0.0, 0.2, 14.0)
		"steel": return MK.mat(Color(0.42, 0.43, 0.45), 0.3, 0.85, 0.0, 0.1, 20.0)
		"rubber": return MK.mat(Color(0.03, 0.03, 0.03), 0.95)
		"brass": return MK.mat(Color(0.78, 0.6, 0.28), 0.3, 0.9)
		"glass": return MK.mat(Color(0.08, 0.16, 0.22), 0.05, 0.9)
		"tritium": return MK.mat(Color(0.35, 1.0, 0.45), 0.4, 0.0, 2.5)
		"white": return MK.mat(Color(0.85, 0.85, 0.82), 0.5)
		"glove": return MK.mat(Color(0.13, 0.12, 0.105), 0.85, 0.0, 0.0, 0.3, 30.0)
		"pad": return MK.mat(Color(0.055, 0.055, 0.06), 0.6, 0.1, 0.0, 0.15, 30.0)
		"sleeve": return MK.mat(Color(0.19, 0.22, 0.17), 0.95, 0.0, 0.0, 0.45, 14.0)
		"screen": return MK.mat(Color(0.2, 0.85, 1.0), 0.3, 0.0, 0.8)
	return MK.mat(Color.MAGENTA)

func _gun_mesh(i: int, part: String) -> ArrayMesh:
	var key := "vm/gun%d/%s" % [i, part]
	var m := MK.cached(key)
	if m == null:
		var b := MK.new()
		match i:
			0: _carbine(b, part)
			1: _heavy(b, part)
			2: _sniper(b, part)
			_: _pistol(b, part)
		m = MK.store(key, b.build())
	return m

func _seg_mesh(length: float, w: float, pad: bool, tip: bool) -> ArrayMesh:
	var key := "vm/seg/%.4f/%.4f/%s/%s" % [length, w, pad, tip]
	var m := MK.cached(key)
	if m != null:
		return m
	var b := MK.new()
	var glove := _m("glove")
	var h := w * 0.9
	if tip:
		b.block(glove, Vector3(0, 0, -length * 0.5), Vector3(w, h, length + w * 0.3), Vector3.ZERO, w * 0.4, 2, Vector2(0.78, 0.75), Vector2.ONE)
	else:
		b.block(glove, Vector3(0, 0, -length * 0.5), Vector3(w, h, length + w * 0.3), Vector3.ZERO, w * 0.35)
	b.sphere(glove, Vector3.ZERO, Vector3(w * 0.5, h * 0.5, w * 0.5), Vector3.ZERO, 10, 6)
	if pad:
		b.block(_m("pad"), Vector3(0, h * 0.5, -length * 0.45), Vector3(w * 0.85, 0.004, length * 0.5), Vector3.ZERO, 0.0015)
	return MK.store(key, b.build())

func _palm_mesh() -> ArrayMesh:
	var m := MK.cached("vm/palm")
	if m != null:
		return m
	var b := MK.new()
	var glove := _m("glove")
	var pad := _m("pad")
	b.block(glove, Vector3(0, 0, -0.048), Vector3(0.08, 0.026, 0.09), Vector3.ZERO, 0.01, 2, Vector2.ONE, Vector2(0.8, 0.92))
	b.sphere(glove, Vector3(-0.024, -0.009, -0.032), Vector3(0.019, 0.012, 0.03))
	b.sphere(glove, Vector3(0.026, -0.008, -0.045), Vector3(0.013, 0.01, 0.032))
	b.block(pad, Vector3(0, 0.0145, -0.082), Vector3(0.074, 0.008, 0.024), Vector3.ZERO, 0.003)
	b.block(pad, Vector3(0, 0.0135, -0.048), Vector3(0.056, 0.005, 0.036), Vector3.ZERO, 0.002)
	b.block(glove, Vector3(0, 0.0, -0.004), Vector3(0.07, 0.03, 0.02), Vector3.ZERO, 0.008)
	b.block(pad, Vector3(0, 0.0, 0.004), Vector3(0.074, 0.034, 0.012), Vector3.ZERO, 0.004)
	return MK.store("vm/palm", b.build())

## Gloved wrist and sleeve running from the wrist (origin) toward the elbow (+Z), +Y on the
## back-of-hand side. The left one carries a small wrist computer.
func _arm_mesh(left: bool) -> ArrayMesh:
	var key := "vm/arm/%s" % left
	var m := MK.cached(key)
	if m != null:
		return m
	var b := MK.new()
	var glove := _m("glove")
	var pad := _m("pad")
	var sleeve := _m("sleeve")
	var oval := Transform3D(Basis.from_scale(Vector3(1.0, 0.8, 1.0)), Vector3.ZERO)
	b.base = oval
	b.cyl(glove, Vector3(0, 0, 0.025), 0.033, 0.06, Vector3.ZERO, 2, 14, 0.036)
	b.tube(pad, Vector3(0, 0, 0.035), 0.037, 0.03, 0.014, Vector3.ZERO, 2, 14)
	b.cyl(sleeve, Vector3(0, 0, 0.29), 0.04, 0.48, Vector3.ZERO, 2, 16, 0.056)
	b.tube(sleeve, Vector3(0, 0, 0.055), 0.044, 0.036, 0.02, Vector3.ZERO, 2, 16)
	# A few loose folds in the fabric.
	for k in 3:
		var z := 0.14 + k * 0.095
		var r := 0.04 + 0.016 * (z - 0.05) / 0.48 + 0.0035
		b.cyl(sleeve, Vector3(0.002 * (k - 1), 0.0, z), r, 0.014, Vector3(0.12 * (k % 2) - 0.06, 0.05 * (k - 1), 0), 2, 16, r * 0.97)
	if left:
		b.tube(pad, Vector3(0, 0, 0.078), 0.0435, 0.039, 0.01, Vector3.ZERO, 2, 14)
		b.tube(pad, Vector3(0, 0, 0.112), 0.0445, 0.04, 0.01, Vector3.ZERO, 2, 14)
		b.base = Transform3D.IDENTITY
		# Worn on the inside of the wrist, so it faces up while the hand cradles the handguard.
		b.block(_m("dark"), Vector3(0, -0.038, 0.095), Vector3(0.044, 0.012, 0.052), Vector3.ZERO, 0.004)
		b.block(_m("screen"), Vector3(0, -0.0445, 0.095), Vector3(0.034, 0.002, 0.038))
		b.block(pad, Vector3(0.024, -0.036, 0.095), Vector3(0.006, 0.006, 0.01), Vector3.ZERO, 0.001)
	else:
		b.base = Transform3D.IDENTITY
		b.block(pad, Vector3(0, 0.0375, 0.24), Vector3(0.032, 0.004, 0.042), Vector3.ZERO, 0.0012)
	return MK.store(key, b.build())

func _flash_mat() -> StandardMaterial3D:
	return MK.glow_mat(Color(1.0, 0.72, 0.36, 0.85))

## Shared side vents for muzzle brakes: two flash blades thrown out sideways.
func _side_jets(b, back: float, length: float, width: float) -> void:
	for s in [-1.0, 1.0]:
		b.base = Transform3D(Basis.from_euler(Vector3(0, -s * PI * 0.5, 0)), Vector3(0, 0, back))
		b.flash_star(_flash_mat(), length, width, 2, 0)
	b.base = Transform3D.IDENTITY

func _rail(b, m: Material, y: float, z0: float, z1: float, width: float) -> void:
	b.block(m, Vector3(0, y, (z0 + z1) * 0.5), Vector3(width, 0.01, absf(z1 - z0)), Vector3.ZERO, 0.002)
	var z := maxf(z0, z1) - 0.005
	while z > minf(z0, z1) + 0.003:
		b.block(m, Vector3(0, y + 0.007, z), Vector3(width + 0.006, 0.005, 0.0055))
		z -= 0.0105

## VK-4 Carbine: two-tone receiver, octagonal vented handguard, full top rail, aperture rear
## sight and hooded front post, three-prong flash hider, telescoping stock, weapon light.
func _carbine(b, part: String) -> void:
	var dark := _m("dark")
	var body := _m("body", 0)
	var steel := _m("steel")
	var rubber := _m("rubber")
	match part:
		"body":
			b.block(dark, Vector3(0, 0.035, -0.055), Vector3(0.042, 0.05, 0.23), Vector3.ZERO, 0.004)
			b.block(body, Vector3(0, -0.005, -0.04), Vector3(0.04, 0.032, 0.2), Vector3.ZERO, 0.004)
			b.block(body, Vector3(0, -0.032, -0.095), Vector3(0.042, 0.04, 0.078), Vector3.ZERO, 0.005, 1, Vector2(1.08, 1.05), Vector2.ONE)
			b.block(rubber, Vector3(0.0212, 0.033, -0.04), Vector3(0.0015, 0.018, 0.052))
			b.block(dark, Vector3(0.024, 0.036, 0.0), Vector3(0.01, 0.018, 0.014), Vector3.ZERO, 0.003)
			b.cyl(dark, Vector3(0.025, 0.043, 0.03), 0.006, 0.025, Vector3.ZERO, 2, 10)
			b.cyl(dark, Vector3(-0.022, -0.004, 0.035), 0.006, 0.004, Vector3.ZERO, 0, 10)
			b.block(dark, Vector3(-0.0245, -0.004, 0.028), Vector3(0.003, 0.004, 0.016))
			b.cyl(dark, Vector3(0.022, -0.01, -0.05), 0.005, 0.004, Vector3.ZERO, 0, 10)
			b.block(dark, Vector3(-0.0215, -0.012, -0.045), Vector3(0.003, 0.016, 0.01))
			b.block(_m("white"), Vector3(-0.0205, 0.004, 0.035), Vector3(0.001, 0.003, 0.003))
			# Grip and trigger guard.
			b.block(body, Vector3(0, -0.07, 0.045), Vector3(0.03, 0.1, 0.042), Vector3(-0.3, 0, 0), 0.009, 1, Vector2(0.95, 0.95), Vector2.ONE)
			b.block(rubber, Vector3(0, -0.075, 0.047), Vector3(0.031, 0.06, 0.03), Vector3(-0.3, 0, 0), 0.006)
			b.block(body, Vector3(0, -0.122, 0.06), Vector3(0.034, 0.008, 0.05), Vector3(-0.3, 0, 0), 0.003)
			b.block(dark, Vector3(0, -0.046, -0.003), Vector3(0.012, 0.005, 0.068), Vector3.ZERO, 0.002)
			b.block(dark, Vector3(0, -0.033, -0.035), Vector3(0.012, 0.026, 0.005))
			# Handguard with vent slots, end cap, rail.
			b.block(body, Vector3(0, 0.032, -0.31), Vector3(0.05, 0.054, 0.28), Vector3.ZERO, 0.014)
			for z in [-0.215, -0.255, -0.295, -0.335, -0.375, -0.415]:
				b.block(rubber, Vector3(0, 0.03, z), Vector3(0.052, 0.01, 0.026), Vector3.ZERO, 0.002)
				b.block(rubber, Vector3(0, 0.004, z), Vector3(0.022, 0.003, 0.026))
			b.block(dark, Vector3(0, 0.032, -0.172), Vector3(0.054, 0.058, 0.01), Vector3.ZERO, 0.004)
			_rail(b, dark, 0.063, 0.035, -0.435, 0.026)
			# Aperture rear sight: the ring centre is the sight line.
			b.block(dark, Vector3(0, 0.08, 0.002), Vector3(0.03, 0.02, 0.026), Vector3.ZERO, 0.003)
			for s in [-1.0, 1.0]:
				b.block(dark, Vector3(s * 0.016, 0.1, 0.002), Vector3(0.005, 0.034, 0.016), Vector3.ZERO, 0.0015)
			b.block(dark, Vector3(0, 0.099, 0.002), Vector3(0.008, 0.02, 0.005))
			b.tube(dark, Vector3(0, SIGHT[0], 0.002), 0.0105, 0.004, 0.005, Vector3.ZERO, 2, 16)
			# Hooded front post, its tip on the sight line.
			b.block(dark, Vector3(0, 0.083, -0.39), Vector3(0.022, 0.03, 0.02), Vector3.ZERO, 0.003)
			for s in [-1.0, 1.0]:
				b.block(dark, Vector3(s * 0.011, 0.111, -0.39), Vector3(0.004, 0.03, 0.014), Vector3.ZERO, 0.001)
			b.block(dark, Vector3(0, 0.107, -0.39), Vector3(0.0035, 0.022, 0.004))
			b.block(_m("tritium"), Vector3(0, 0.1155, -0.3874), Vector3(0.0042, 0.004, 0.0012))
			# Barrel, gas block, three-prong flash hider.
			b.cyl(steel, Vector3(0, 0.018, -0.525), 0.0085, 0.17, Vector3.ZERO, 2, 12)
			b.block(dark, Vector3(0, 0.022, -0.46), Vector3(0.024, 0.026, 0.02), Vector3.ZERO, 0.003)
			b.tube(dark, Vector3(0, 0.018, -0.615), 0.0125, 0.0055, 0.02, Vector3.ZERO, 2, 14)
			for k in 3:
				var a := PI * 0.5 + TAU * k / 3.0
				b.block(dark, Vector3(cos(a) * 0.0092, 0.018 + sin(a) * 0.0092, -0.64), Vector3(0.0065, 0.0065, 0.032), Vector3(0, 0, a), 0.001)
			# Stock.
			b.cyl(dark, Vector3(0, 0.03, 0.165), 0.014, 0.21, Vector3.ZERO, 2, 12)
			b.tube(steel, Vector3(0, 0.03, 0.068), 0.018, 0.0135, 0.008, Vector3.ZERO, 2, 12)
			b.block(body, Vector3(0, 0.012, 0.21), Vector3(0.04, 0.062, 0.15), Vector3.ZERO, 0.012, 2, Vector2.ONE, Vector2(1.0, 1.3), Vector2(0, -0.01))
			b.block(rubber, Vector3(0, 0.0, 0.292), Vector3(0.042, 0.09, 0.018), Vector3.ZERO, 0.006)
			b.block(dark, Vector3(0, -0.022, 0.17), Vector3(0.012, 0.012, 0.05))
			# Weapon light on the left of the handguard.
			b.block(dark, Vector3(-0.029, 0.03, -0.4), Vector3(0.01, 0.016, 0.03), Vector3.ZERO, 0.002)
			b.cyl(dark, Vector3(-0.041, 0.03, -0.405), 0.012, 0.065, Vector3.ZERO, 2, 14)
			b.cyl(_m("glass"), Vector3(-0.041, 0.03, -0.438), 0.0095, 0.002, Vector3.ZERO, 2, 14)
			b.tube(dark, Vector3(-0.041, 0.03, -0.437), 0.0135, 0.0095, 0.006, Vector3.ZERO, 2, 14)
			b.cyl(rubber, Vector3(-0.041, 0.03, -0.371), 0.0105, 0.006, Vector3.ZERO, 2, 12)
			b.cyl(steel, Vector3(-0.022, 0.0, 0.07), 0.006, 0.006, Vector3.ZERO, 0, 10)
		"mag":
			# Curved 30-round box: three slightly rotated sections.
			b.block(dark, Vector3(0, -0.01, 0), Vector3(0.024, 0.06, 0.062), Vector3.ZERO, 0.004)
			b.block(dark, Vector3(0, -0.064, -0.006), Vector3(0.024, 0.056, 0.061), Vector3(0.12, 0, 0), 0.004)
			b.block(dark, Vector3(0, -0.113, -0.017), Vector3(0.024, 0.05, 0.06), Vector3(0.24, 0, 0), 0.004)
			b.block(rubber, Vector3(0, -0.142, -0.026), Vector3(0.03, 0.012, 0.07), Vector3(0.3, 0, 0), 0.004)
			for y in [-0.045, -0.08]:
				b.block(dark, Vector3(0, y, -0.006), Vector3(0.027, 0.004, 0.05), Vector3(0.08, 0, 0))
			b.cyl(_m("brass"), Vector3(0, 0.024, -0.002), 0.0045, 0.05, Vector3.ZERO, 2, 10)
			for s in [-1.0, 1.0]:
				b.block(dark, Vector3(s * 0.0105, 0.024, 0.0), Vector3(0.003, 0.006, 0.05))
		"handle":
			b.block(dark, Vector3(0, 0, -0.01), Vector3(0.012, 0.008, 0.04))
			b.block(dark, Vector3(0, 0, 0.012), Vector3(0.05, 0.009, 0.012), Vector3.ZERO, 0.002)
			b.block(dark, Vector3(-0.022, 0.002, 0.012), Vector3(0.01, 0.012, 0.014), Vector3.ZERO, 0.002)
		"blower":
			b.block(steel, Vector3(0, 0, -0.012), Vector3(0.001, 0.013, 0.02))
		"trigger":
			b.block(steel, Vector3(0, -0.008, 0), Vector3(0.005, 0.016, 0.005), Vector3(0.15, 0, 0))
			b.block(steel, Vector3(0, -0.019, -0.002), Vector3(0.005, 0.01, 0.005), Vector3(-0.35, 0, 0))
		"flash":
			b.flash_star(_flash_mat(), 0.09, 0.022, 3, 3, 0.045)

## M9 Hammer: heavy, boxy receiver with a carry handle and notch rear sight, round ported
## handguard over a folded bipod, fluted barrel, slotted muzzle brake, side charging knob.
func _heavy(b, part: String) -> void:
	var dark := _m("dark")
	var body := _m("body", 1)
	var steel := _m("steel")
	var rubber := _m("rubber")
	match part:
		"body":
			b.block(dark, Vector3(0, 0.035, -0.06), Vector3(0.05, 0.06, 0.27), Vector3.ZERO, 0.005)
			b.block(body, Vector3(0, -0.012, -0.05), Vector3(0.046, 0.035, 0.22), Vector3.ZERO, 0.005)
			b.block(body, Vector3(0, -0.04, -0.1), Vector3(0.048, 0.04, 0.088), Vector3.ZERO, 0.006, 1, Vector2(1.06, 1.04), Vector2.ONE)
			b.block(rubber, Vector3(0.0255, 0.038, -0.045), Vector3(0.0015, 0.022, 0.058))
			b.block(rubber, Vector3(-0.0255, 0.04, -0.13), Vector3(0.0015, 0.009, 0.1))
			b.cyl(dark, Vector3(-0.0255, -0.01, 0.03), 0.007, 0.004, Vector3.ZERO, 0, 10)
			b.block(dark, Vector3(0.027, 0.04, 0.01), Vector3(0.006, 0.02, 0.016), Vector3.ZERO, 0.002)
			# Grip and guard.
			b.block(body, Vector3(0, -0.08, 0.05), Vector3(0.033, 0.105, 0.046), Vector3(-0.28, 0, 0), 0.01, 1, Vector2(0.95, 0.95), Vector2.ONE)
			b.block(rubber, Vector3(0, -0.085, 0.052), Vector3(0.034, 0.065, 0.032), Vector3(-0.28, 0, 0), 0.006)
			b.block(dark, Vector3(0, -0.056, -0.004), Vector3(0.012, 0.006, 0.075), Vector3.ZERO, 0.002)
			b.block(dark, Vector3(0, -0.042, -0.04), Vector3(0.012, 0.03, 0.006))
			# Round handguard with staggered cooling ports.
			b.cyl(body, Vector3(0, 0.03, -0.35), 0.028, 0.3, Vector3.ZERO, 2, 18)
			for k in 5:
				for n in 6:
					var a := TAU * (float(n) + 0.5 * (k % 2)) / 6.0
					var c := Vector3(0, 0.03, -0.23 - k * 0.055)
					var dir := Vector3(cos(a), sin(a), 0)
					b.rod(rubber, c + dir * 0.027, c + dir * 0.0285, 0.0055, 8)
			b.tube(dark, Vector3(0, 0.03, -0.203), 0.031, 0.012, 0.01, Vector3.ZERO, 2, 18)
			b.tube(dark, Vector3(0, 0.03, -0.497), 0.03, 0.012, 0.01, Vector3.ZERO, 2, 18)
			# Folded bipod under the front half.
			b.block(dark, Vector3(0, -0.004, -0.48), Vector3(0.03, 0.014, 0.02), Vector3.ZERO, 0.003)
			for s in [-1.0, 1.0]:
				b.rod(steel, Vector3(s * 0.011, -0.006, -0.475), Vector3(s * 0.011, -0.006, -0.33), 0.0045, 8)
				b.block(rubber, Vector3(s * 0.011, -0.006, -0.322), Vector3(0.012, 0.01, 0.018), Vector3.ZERO, 0.003)
			# Carry handle with the notch rear sight on its back end.
			b.block(dark, Vector3(0, 0.08, 0.015), Vector3(0.018, 0.04, 0.022), Vector3(-0.2, 0, 0), 0.004)
			b.block(dark, Vector3(0, 0.08, -0.17), Vector3(0.018, 0.04, 0.022), Vector3(0.25, 0, 0), 0.004)
			b.block(body, Vector3(0, 0.106, -0.075), Vector3(0.022, 0.016, 0.23), Vector3.ZERO, 0.005)
			b.block(dark, Vector3(0, 0.118, 0.02), Vector3(0.03, 0.008, 0.018), Vector3.ZERO, 0.002)
			for s in [-1.0, 1.0]:
				b.block(dark, Vector3(s * 0.0095, 0.126, 0.02), Vector3(0.01, 0.008, 0.012), Vector3.ZERO, 0.001)
			# Front sight tower, post tip on the sight line.
			b.block(dark, Vector3(0, 0.072, -0.49), Vector3(0.018, 0.062, 0.022), Vector3.ZERO, 0.003, 1, Vector2(1.4, 1.2), Vector2.ONE)
			for s in [-1.0, 1.0]:
				b.block(dark, Vector3(s * 0.011, 0.114, -0.49), Vector3(0.004, 0.03, 0.016), Vector3.ZERO, 0.001)
			b.block(dark, Vector3(0, 0.117, -0.49), Vector3(0.004, 0.026, 0.005))
			b.block(_m("tritium"), Vector3(0, 0.1265, -0.4872), Vector3(0.0045, 0.0045, 0.0012))
			# Fluted barrel and brake.
			b.cyl(steel, Vector3(0, 0.018, -0.6), 0.012, 0.2, Vector3.ZERO, 2, 16)
			for k in 6:
				var a := TAU * k / 6.0
				b.block(dark, Vector3(cos(a) * 0.0115, 0.018 + sin(a) * 0.0115, -0.6), Vector3(0.003, 0.003, 0.17), Vector3(0, 0, a))
			b.block(dark, Vector3(0, 0.018, -0.73), Vector3(0.036, 0.03, 0.06), Vector3.ZERO, 0.006)
			for z in [-0.712, -0.727, -0.742]:
				b.block(rubber, Vector3(0, 0.018, z), Vector3(0.0375, 0.02, 0.008))
			b.cyl(rubber, Vector3(0, 0.018, -0.7605), 0.008, 0.002, Vector3.ZERO, 2, 12)
			# Fixed stock with cheek rest.
			b.block(body, Vector3(0, 0.0, 0.19), Vector3(0.045, 0.08, 0.23), Vector3.ZERO, 0.012, 2, Vector2.ONE, Vector2(1.0, 1.35), Vector2(0, -0.02))
			b.block(body, Vector3(0, 0.05, 0.2), Vector3(0.036, 0.02, 0.12), Vector3.ZERO, 0.006)
			b.block(rubber, Vector3(0, -0.02, 0.31), Vector3(0.047, 0.11, 0.02), Vector3.ZERO, 0.006)
		"mag":
			b.block(dark, Vector3(0, -0.055, 0), Vector3(0.03, 0.15, 0.074), Vector3(0.06, 0, 0), 0.005)
			b.block(rubber, Vector3(0, -0.133, -0.005), Vector3(0.036, 0.014, 0.082), Vector3(0.06, 0, 0), 0.004)
			for k in 3:
				b.cyl(rubber, Vector3(0.0152, -0.03 - k * 0.03, 0.02 + k * 0.002), 0.003, 0.002, Vector3.ZERO, 0, 10)
			b.block(dark, Vector3(0, -0.06, -0.02), Vector3(0.033, 0.1, 0.008), Vector3(0.06, 0, 0), 0.002)
			b.cyl(_m("brass"), Vector3(-0.004, 0.017, 0.0), 0.0058, 0.065, Vector3.ZERO, 2, 10)
			b.cyl(_m("brass"), Vector3(0.006, 0.011, 0.0), 0.0058, 0.065, Vector3.ZERO, 2, 10)
		"handle":
			b.cyl(dark, Vector3(-0.004, 0, 0), 0.004, 0.012, Vector3.ZERO, 0, 8)
			b.cyl(rubber, Vector3(-0.014, 0, 0), 0.008, 0.012, Vector3.ZERO, 0, 12)
		"blower":
			b.block(steel, Vector3(0, 0, -0.014), Vector3(0.001, 0.016, 0.024))
		"trigger":
			b.block(steel, Vector3(0, -0.008, 0), Vector3(0.005, 0.016, 0.005), Vector3(0.15, 0, 0))
			b.block(steel, Vector3(0, -0.019, -0.002), Vector3(0.005, 0.01, 0.005), Vector3(-0.35, 0, 0))
		"flash":
			b.flash_star(_flash_mat(), 0.07, 0.022, 3, 6, 0.04)
			_side_jets(b, 0.033, 0.07, 0.018)

## Longshot: bolt-action on a blue chassis, long tapered fluted barrel with an octagonal
## brake, high rings and a full scope (bell, turrets, power ring, eyecup) on the sight line.
func _sniper(b, part: String) -> void:
	var dark := _m("dark")
	var body := _m("body", 2)
	var steel := _m("steel")
	var rubber := _m("rubber")
	var glass := _m("glass")
	var sy: float = SIGHT[2]
	match part:
		"body":
			b.cyl(dark, Vector3(0, 0.02, -0.05), 0.022, 0.22, Vector3.ZERO, 2, 18)
			b.block(rubber, Vector3(0.0195, 0.028, -0.03), Vector3(0.006, 0.014, 0.05))
			b.block(rubber, Vector3(0.0205, 0.02, 0.05), Vector3(0.004, 0.008, 0.02))
			b.block(body, Vector3(0, -0.01, -0.06), Vector3(0.05, 0.05, 0.36), Vector3.ZERO, 0.008)
			b.block(body, Vector3(0, -0.005, -0.38), Vector3(0.05, 0.045, 0.28), Vector3.ZERO, 0.01, 2, Vector2(0.9, 0.9), Vector2.ONE)
			for z in [-0.28, -0.32, -0.36, -0.4, -0.44, -0.48]:
				b.block(rubber, Vector3(0, -0.004, z), Vector3(0.0515, 0.014, 0.022), Vector3.ZERO, 0.002)
			b.block(dark, Vector3(0, 0.047, -0.07), Vector3(0.024, 0.01, 0.26), Vector3.ZERO, 0.002)
			# Rings.
			for z in [0.0, -0.15]:
				b.block(dark, Vector3(0, 0.058, z), Vector3(0.03, 0.014, 0.02), Vector3.ZERO, 0.003)
				b.block(dark, Vector3(0, 0.09, z), Vector3(0.016, 0.08, 0.016), Vector3.ZERO, 0.003)
				b.tube(dark, Vector3(0, sy, z), 0.021, 0.0168, 0.016, Vector3.ZERO, 2, 18)
				b.cyl(steel, Vector3(0.017, 0.06, z), 0.003, 0.004, Vector3.ZERO, 0, 8)
			# Scope: main tube, objective bell and lens, eyepiece, eyecup, turrets.
			b.cyl(dark, Vector3(0, sy, -0.06), 0.017, 0.28, Vector3.ZERO, 2, 18)
			b.cyl(dark, Vector3(0, sy, -0.22), 0.026, 0.04, Vector3.ZERO, 2, 18, 0.017)
			b.cyl(dark, Vector3(0, sy, -0.27), 0.026, 0.06, Vector3.ZERO, 2, 18)
			b.tube(dark, Vector3(0, sy, -0.305), 0.027, 0.023, 0.012, Vector3.ZERO, 2, 18)
			b.cyl(glass, Vector3(0, sy, -0.3005), 0.023, 0.002, Vector3.ZERO, 2, 18)
			b.cyl(dark, Vector3(0, sy, 0.095), 0.017, 0.03, Vector3.ZERO, 2, 18, 0.022)
			b.cyl(dark, Vector3(0, sy, 0.135), 0.022, 0.05, Vector3.ZERO, 2, 18)
			b.cyl(dark, Vector3(0, sy, 0.122), 0.0235, 0.014, Vector3.ZERO, 2, 20, -1.0, true)
			b.tube(rubber, Vector3(0, sy, 0.168), 0.023, 0.017, 0.016, Vector3.ZERO, 2, 18)
			b.cyl(glass, Vector3(0, sy, 0.1605), 0.018, 0.002, Vector3.ZERO, 2, 18)
			b.cyl(dark, Vector3(0, sy + 0.024, -0.06), 0.012, 0.016, Vector3.ZERO, 1, 18)
			b.cyl(dark, Vector3(0, sy + 0.036, -0.06), 0.0125, 0.01, Vector3.ZERO, 1, 20, -1.0, true)
			b.block(_m("white"), Vector3(0, sy + 0.0412, -0.049), Vector3(0.0015, 0.001, 0.005))
			b.cyl(dark, Vector3(0.024, sy, -0.06), 0.011, 0.016, Vector3.ZERO, 0, 18)
			b.cyl(dark, Vector3(0.034, sy, -0.06), 0.0115, 0.008, Vector3.ZERO, 0, 20, -1.0, true)
			b.cyl(dark, Vector3(-0.026, sy, -0.06), 0.014, 0.02, Vector3.ZERO, 0, 20, -1.0, true)
			# Tapered, fluted barrel and octagonal brake with cross ports.
			b.cyl(steel, Vector3(0, 0.018, -0.73), 0.009, 0.42, Vector3.ZERO, 2, 16, 0.0115)
			for k in 6:
				var a := TAU * k / 6.0
				b.block(dark, Vector3(cos(a) * 0.0098, 0.018 + sin(a) * 0.0098, -0.72), Vector3(0.0025, 0.0025, 0.3), Vector3(0, 0, a))
			b.cyl(dark, Vector3(0, 0.018, -0.97), 0.015, 0.06, Vector3.ZERO, 2, 8, -1.0, true)
			for z in [-0.952, -0.968, -0.984]:
				b.block(rubber, Vector3(0, 0.018, z), Vector3(0.031, 0.011, 0.008))
			b.cyl(rubber, Vector3(0, 0.018, -1.0005), 0.007, 0.002, Vector3.ZERO, 2, 12)
			# Grip, guard and skeleton stock.
			b.block(body, Vector3(0, -0.075, 0.07), Vector3(0.032, 0.1, 0.045), Vector3(-0.2, 0, 0), 0.01)
			b.block(rubber, Vector3(0, -0.08, 0.072), Vector3(0.033, 0.06, 0.03), Vector3(-0.2, 0, 0), 0.006)
			b.block(dark, Vector3(0, -0.044, 0.02), Vector3(0.012, 0.005, 0.07), Vector3.ZERO, 0.002)
			b.block(dark, Vector3(0, -0.04, -0.013), Vector3(0.012, 0.012, 0.005))
			b.block(body, Vector3(0, 0.005, 0.24), Vector3(0.03, 0.03, 0.22), Vector3.ZERO, 0.006)
			b.block(body, Vector3(0, 0.04, 0.23), Vector3(0.036, 0.026, 0.12), Vector3.ZERO, 0.008)
			b.block(body, Vector3(0, -0.07, 0.27), Vector3(0.024, 0.018, 0.16), Vector3(0.15, 0, 0), 0.005)
			b.block(body, Vector3(0, -0.025, 0.34), Vector3(0.034, 0.125, 0.014), Vector3.ZERO, 0.004)
			b.block(rubber, Vector3(0, -0.025, 0.355), Vector3(0.042, 0.13, 0.022), Vector3.ZERO, 0.008)
		"mag":
			b.block(dark, Vector3(0, -0.018, 0), Vector3(0.03, 0.06, 0.082), Vector3.ZERO, 0.004)
			b.block(rubber, Vector3(0, -0.05, 0), Vector3(0.034, 0.008, 0.088), Vector3.ZERO, 0.003)
			b.cyl(_m("brass"), Vector3(0, 0.014, 0.0), 0.0058, 0.07, Vector3.ZERO, 2, 10)
		"handle":
			# Bolt: body (seen when pulled back), shroud, handle and knob. Pivots on the bore.
			b.cyl(steel, Vector3(0, 0, -0.04), 0.0135, 0.08, Vector3.ZERO, 2, 14)
			b.cyl(dark, Vector3(0, 0, 0.035), 0.017, 0.03, Vector3.ZERO, 2, 14)
			b.cyl(dark, Vector3(0, 0, 0.052), 0.008, 0.006, Vector3.ZERO, 2, 10)
			b.rod(steel, Vector3(0.012, 0, 0.012), Vector3(0.042, -0.016, 0.02), 0.0045, 8)
			b.sphere(dark, Vector3(0.045, -0.019, 0.021), Vector3.ONE * 0.011, Vector3.ZERO, 12, 8)
		"trigger":
			b.block(steel, Vector3(0, -0.008, 0), Vector3(0.005, 0.016, 0.005), Vector3(0.1, 0, 0))
			b.block(steel, Vector3(0, -0.018, -0.002), Vector3(0.005, 0.008, 0.005), Vector3(-0.3, 0, 0))
		"flash":
			b.flash_star(_flash_mat(), 0.16, 0.03, 3, 6, 0.06)
			_side_jets(b, 0.03, 0.11, 0.026)

## Sidearm: polymer frame with a stippled grip, squared trigger guard, slide with a vented
## sight rib, serrations, ported compensator slot and three-dot sights.
func _pistol(b, part: String) -> void:
	var dark := _m("dark")
	var body := _m("body", 3)
	var steel := _m("steel")
	var rubber := _m("rubber")
	var trit := _m("tritium")
	match part:
		"body":
			b.block(body, Vector3(0, -0.011, -0.105), Vector3(0.028, 0.024, 0.21), Vector3.ZERO, 0.005)
			for k in 4:
				b.block(body, Vector3(0, -0.025, -0.14 - k * 0.016), Vector3(0.024, 0.005, 0.007))
			b.block(body, Vector3(0, -0.06, 0.02), Vector3(0.03, 0.105, 0.048), Vector3(-0.25, 0, 0), 0.01, 1, Vector2(0.97, 0.97), Vector2.ONE)
			b.block(rubber, Vector3(0, -0.062, 0.021), Vector3(0.031, 0.065, 0.034), Vector3(-0.25, 0, 0), 0.006)
			b.block(body, Vector3(0, -0.003, 0.036), Vector3(0.026, 0.012, 0.026), Vector3(-0.35, 0, 0), 0.004)
			b.block(body, Vector3(0, -0.045, -0.032), Vector3(0.01, 0.006, 0.062), Vector3.ZERO, 0.002)
			b.block(body, Vector3(0, -0.033, -0.062), Vector3(0.01, 0.028, 0.007), Vector3.ZERO, 0.002)
			b.block(dark, Vector3(-0.0155, 0.004, -0.05), Vector3(0.003, 0.006, 0.026), Vector3.ZERO, 0.001)
			b.cyl(dark, Vector3(-0.0152, -0.012, 0.003), 0.0045, 0.003, Vector3.ZERO, 0, 10)
			b.cyl(steel, Vector3(0.0145, 0.004, -0.085), 0.003, 0.002, Vector3.ZERO, 0, 8)
			b.tube(steel, Vector3(0, 0.018, -0.244), 0.008, 0.0045, 0.012, Vector3.ZERO, 2, 14)
		"handle":
			# The slide (racked by hand, blown back by each shot).
			b.block(dark, Vector3(0, 0.029, -0.115), Vector3(0.03, 0.058, 0.25), Vector3.ZERO, 0.006, 2, Vector2(0.94, 0.9), Vector2.ONE)
			b.block(dark, Vector3(0, 0.063, -0.105), Vector3(0.012, 0.01, 0.17), Vector3.ZERO, 0.002)
			for k in 5:
				b.block(rubber, Vector3(0, 0.0683, -0.04 - k * 0.032), Vector3(0.0125, 0.0015, 0.012))
			for k in 6:
				b.block(rubber, Vector3(0, 0.032, -0.002 - k * 0.006), Vector3(0.0312, 0.034, 0.0022), Vector3(0.25, 0, 0))
			for k in 4:
				b.block(rubber, Vector3(0, 0.032, -0.19 - k * 0.007), Vector3(0.0296, 0.03, 0.0022), Vector3(-0.25, 0, 0))
			b.block(steel, Vector3(0.0151, 0.04, -0.045), Vector3(0.0012, 0.018, 0.036))
			b.block(rubber, Vector3(0, 0.0565, -0.205), Vector3(0.012, 0.003, 0.018))
			b.block(dark, Vector3(0, 0.066, 0.0), Vector3(0.028, 0.016, 0.012), Vector3.ZERO, 0.002)
			for s in [-1.0, 1.0]:
				b.block(dark, Vector3(s * 0.009, 0.0765, 0.0), Vector3(0.009, 0.017, 0.012), Vector3.ZERO, 0.001)
				b.block(trit, Vector3(s * 0.009, 0.0795, 0.0063), Vector3(0.003, 0.003, 0.001))
			b.block(dark, Vector3(0, 0.0715, -0.225), Vector3(0.0045, 0.027, 0.008), Vector3.ZERO, 0.001)
			b.block(trit, Vector3(0, 0.081, -0.2205), Vector3(0.0035, 0.0035, 0.001))
		"mag":
			b.block(dark, Vector3(0, -0.05, 0), Vector3(0.022, 0.1, 0.034), Vector3.ZERO, 0.003)
			b.block(rubber, Vector3(0, -0.106, 0.002), Vector3(0.032, 0.012, 0.052), Vector3.ZERO, 0.004)
			b.cyl(_m("brass"), Vector3(0, 0.002, -0.002), 0.0045, 0.028, Vector3.ZERO, 2, 10)
		"trigger":
			b.block(steel, Vector3(0, -0.011, 0), Vector3(0.006, 0.022, 0.007), Vector3(0.1, 0, 0), 0.001)
		"flash":
			b.flash_star(_flash_mat(), 0.06, 0.016, 3, 5, 0.03)
		"flash2":
			b.flash_star(_flash_mat(), 0.04, 0.012, 2, 0)


## Hands and guns get their own soft key light so they stay readable in dark rooms. It lights nothing else.
func _light_hands() -> void:
	for mesh in find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).layers = 2
	for spec in [[Vector3(-0.5, 0.35, 0.15), Color(1.0, 0.9, 0.8), 1.7], [Vector3(0.6, 0.1, -0.5), Color(0.55, 0.7, 1.0), 1.0]]:
		var light := OmniLight3D.new()
		light.position = spec[0]
		light.light_color = spec[1]
		light.light_energy = spec[2]
		light.omni_range = 2.0
		light.light_cull_mask = 2
		add_child(light)
