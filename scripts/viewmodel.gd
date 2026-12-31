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
const Kit := preload("res://scripts/player_kit.gd")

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
var _reach := 0.0   # left hand back at the charging handle: drop its elbow
var _throw := 0.0
var _time := 0.0
var _lower := 0.0

const SIGHT := [0.118, 0.13, 0.108, 0.085]
const LENGTH := [0.62, 0.74, 0.98, 0.26]

## Recoil impulse per gun: (push back m/s, muzzle climb rad/s, random roll rad/s).
const RECOIL := [Vector3(0.6, 1.1, 0.25), Vector3(1.0, 1.9, 0.4), Vector3(1.6, 3.4, 0.5), Vector3(0.75, 3.0, 0.35)]
## How far the bolt carrier / slide flies back per shot, and how far a hand racks it.
const BLOWBACK := [0.028, 0.03, 0.0, 0.032]
const RACK := [0.065, 0.085, 0.075, 0.036]
## Where each forearm heads (from the wrist) toward an elbow that stays off screen.
const ELBOW_R := [Vector3(0.1, -0.13, 0.3), Vector3(0.1, -0.13, 0.3), Vector3(0.1, -0.13, 0.3), Vector3(0.12, -0.15, 0.28)]
const SHOULDER := [Vector3(0.11, -0.24, 0.42), Vector3(-0.38, -0.24, 0.42)]   # rig space
const ELBOW_REACH := Vector3(-0.1, -0.4, -0.03)
const ELBOW_L := [Vector3(-0.2, -0.17, 0.24), Vector3(-0.2, -0.19, 0.22), Vector3(-0.2, -0.19, 0.24), Vector3(-0.17, -0.16, 0.26)]
const CURL_MAX := [1.45, 1.6, 1.2]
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
var _skeletons: Array = []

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
	_mag_xf = _mag_rest[current]

# --- public API --------------------------------------------------------------------------
	_light_hands()
	# Pose arms and gun once: the game holds still until the first click, and unposed they
	# fill the screen as loose parts.
	_process.call_deferred(0.0)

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
	var hip := Vector3(0.155, -0.152, -0.33) if long else Vector3(0.13, -0.135, -0.47)   # pistol held out at arm's length
	if i == 0:
		hip = Vector3(0.132, -0.128, -0.3)   # up and in, so both arms frame the carbine
	if i == 2:
		hip += Vector3(0.015, -0.02, -0.08)   # long eyepiece: keep it out of the face
	var aim := Vector3(0, -SIGHT[i], -0.22 if long else -0.4)
	var pos := hip.lerp(aim, ads)
	var steady := 1.0 - ads * 0.85
	var bob := clampf(speed / 3.6, 0.12, 1.5) * steady
	var bt := _time * 1.5
	pos += Vector3(sin(bt) * 0.008, (cos(bt * 2.0) - 1.0) * 0.0045, 0) * bob
	pos += Vector3(-_sway.x * 0.00022, _sway.y * 0.00022, 0) * steady
	var rot := Vector3(0, _sway.x * 0.0009 * steady, _sway.x * 0.0012 * steady + sin(bt) * 0.012 * bob)
	# Carried slightly across the body, so the gun's flank shows until you aim.
	rot += Vector3(0.015, 0.11, 0.05) * (1.0 - ads)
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
	_reach = 0.0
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
	if i == 0:
		pos += Vector3(0.0, -0.05, -0.11) * _reach   # its handle sits close to the eye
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
	_reach = _ph(t, 0.62, 0.68) * (1.0 - _ph(t, 0.86, 0.96))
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
	var sk: Kit.Hand = _skeletons[h]
	for f in 4:
		var c := index if f == 0 else minf(curl * (1.0 + 0.04 * f), 1.05)
		for k in 3:
			var cm: float = CURL_MAX[k]
			sk.bend_finger(f, k, c * cm, c)
	for k in 3:
		var tm: float = THUMB_MAX[k]
		sk.bend_thumb(k, thumb * tm)
	# Forearm: from the wrist toward an off-screen elbow, rolled with the back of the hand.
	var off: Vector3 = ELBOW_R[current] if h == 0 else ELBOW_L[current]
	var reach := _reach if h == 1 else 0.0
	off = off.normalized().slerp(ELBOW_REACH.normalized(), reach) * off.length()
	var side := 1.0 if h == 0 else -1.0
	var mirror := Vector3(side, 1.0, 1.0)   # the left hand is the right one mirrored
	var inv := xf.basis.orthonormalized().inverse()
	var shoulder: Vector3 = inv * (SHOULDER[h] - xf.origin) * mirror
	var back := inv * Vector3(0.6 * side, 1.0, 0.1) * mirror
	_skeletons[h].aim_arm(inv * off * mirror, back, shoulder, lerpf(0.6, 1.2, reach))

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

## Turns a resting hand round the bar it holds until the wrist is close to straight with the
## forearm that reaches it, so the arm never looks broken. What the bar cannot give, a small
## tilt does.
func _settle(xf: Transform3D, elbow: Vector3, span := 14) -> Transform3D:
	var centre := xf * Vector3(0, -0.037, -0.074)
	var axis := xf.basis.x.normalized()
	var fore := xf.basis * Vector3(0, 0.07, 0.997)
	var best := 0.0
	var cost := 100.0
	for step in range(-span, span + 1):
		var a := step * 0.08
		var c := (Basis(axis, a) * fore).angle_to(elbow) + 0.2 * absf(a)
		if c < cost:
			cost = c
			best = a
	var turn := Basis(axis, best)
	var left_over := (turn * fore).angle_to(elbow)
	if left_over > 0.45:
		turn = Basis((turn * fore).cross(elbow).normalized(), minf(left_over - 0.45, 0.5)) * turn
	return Transform3D(turn * xf.basis, centre + turn * (xf.origin - centre))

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
			_l_rest.append(_grip(true, Vector3(0, -1, 0.05), Vector3(-1, 0, 0.25), Vector3(0, -0.05, -0.275), 0.037, 0.072))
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
	_r_rest[i] = _settle(_r_rest[i], ELBOW_R[i])
	_l_rest[i] = _settle(_l_rest[i], ELBOW_L[i])
	# The same for the reload grips, which can turn right round: an elbow must never end up
	# above the hand that it feeds.
	_l_mag[i] = _settle(_l_mag[i], ELBOW_L[i], 36)
	_l_handle[i] = _settle(_l_handle[i], ELBOW_L[i] + ELBOW_REACH, 36)
	if i == 2:
		_r_bolt = _settle(_r_bolt, ELBOW_R[i], 36)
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
	_skeletons.append(Kit.make_hand(holder))
	_hands.append(root)

# --- meshes ------------------------------------------------------------------------------

func _gun_mesh(i: int, part: String) -> Mesh:
	if part != "flash" and part != "flash2":
		return Kit.gun_part(i, part)
	var key := "vm/gun%d/%s" % [i, part]
	var m := MK.cached(key)
	if m == null:
		var b := MK.new()
		match [i, part]:
			[0, "flash"]:
				b.flash_star(_flash_mat(), 0.09, 0.022, 3, 3, 0.045)
			[1, "flash"]:
				b.flash_star(_flash_mat(), 0.07, 0.022, 3, 6, 0.04)
				_side_jets(b, 0.033, 0.07, 0.018)
			[2, "flash"]:
				b.flash_star(_flash_mat(), 0.16, 0.03, 3, 6, 0.06)
				_side_jets(b, 0.03, 0.11, 0.026)
			[3, "flash"]:
				b.flash_star(_flash_mat(), 0.06, 0.016, 3, 5, 0.03)
			_:
				b.flash_star(_flash_mat(), 0.04, 0.012, 2, 0)
		m = MK.store(key, b.build())
	return m

func _flash_mat() -> StandardMaterial3D:
	return MK.glow_mat(Color(1.0, 0.72, 0.36, 0.85))

## Shared side vents for muzzle brakes: two flash blades thrown out sideways.
func _side_jets(b, back: float, length: float, width: float) -> void:
	for s in [-1.0, 1.0]:
		b.base = Transform3D(Basis.from_euler(Vector3(0, -s * PI * 0.5, 0)), Vector3(0, 0, back))
		b.flash_star(_flash_mat(), length, width, 2, 0)
	b.base = Transform3D.IDENTITY

## Hands and guns get their own soft key light so they stay readable in dark rooms. It lights nothing else.
func _light_hands() -> void:
	for mesh in find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).layers = 2
	for spec in [[Vector3(-0.5, 0.35, 0.15), Color(1.0, 0.9, 0.8), 1.7], [Vector3(0.7, 0.4, -0.8), Color(0.55, 0.7, 1.0), 0.7]]:
		var light := OmniLight3D.new()
		light.position = spec[0]
		light.light_color = spec[1]
		light.light_energy = spec[2]
		light.omni_range = 2.0
		light.light_cull_mask = 2
		add_child(light)
