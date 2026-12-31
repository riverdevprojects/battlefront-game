extends CharacterBody3D
## Battle droid. Sees in a cone, hears noises, shares sightings, takes cover and flanks.
##
## The body is a small procedural rig (no skeleton resource): two-bone IK legs driven by a
## walk cycle, IK arms that keep both hands on the blaster while it blends between a low
## carry and a shouldered aim, springs for hit reactions, and a staged collapse on death.
## Every part mesh is built once by MeshKit and shared by all droids.

signal destroyed(droid)

const MK := preload("res://scripts/meshkit.gd")

enum S { PATROL, INVESTIGATE, ENGAGE, COVER, FLANK, SEARCH }
enum Role { STANDARD, SNIPER, HEAVY, LIGHT, BOMBER }

const ROLE_MARK := {
	Role.SNIPER: Color(0.48, 0.81, 1.0),
	Role.HEAVY: Color(0.86, 0.58, 0.31),
	Role.LIGHT: Color(0.44, 0.76, 0.45),
	Role.BOMBER: Color(0.89, 0.69, 0.28),
}

const ROLE_DAMAGE := {Role.SNIPER: 18.0, Role.HEAVY: 8.0, Role.LIGHT: 5.0, Role.BOMBER: 4.0}

const HIP_Y := 0.95
const HIP_X := 0.12
const THIGH := 0.44
const SHIN := 0.44
const ANKLE := 0.09
const UPPER := 0.29
const FORE := 0.28
const SIDE := [-1.0, 1.0]  # index 0 is the droid's right (it faces +Z), 1 its left
const WRIST := Vector3(0, 0, -0.075)
const LOW_POS := Vector3(-0.04, 0.0, 0.24)
const LOW_ROT := Vector3(0.5, 0.5, 0.15)
const AIM_POS := Vector3(-0.1, 0.14, 0.26)
const EYE_IDLE := Color(0.3, 0.7, 1.0)

var nav
var squad
var player
var state := S.PATROL
var role := Role.STANDARD
var pair_id := -1
var post := Vector3.ZERO
var contact_at := -100.0
var contact_pos := Vector3.ZERO
var _watch := Vector3.FORWARD
var _route_at := 0.0
var patrol: Array = []
var health := 100.0
var facing := Vector3(0, 0, 1)
var target := Vector3.ZERO
var path := PackedVector3Array()
var path_i := 0
var sees := false
var awareness := 0.0
var think := 0.0
var shoot_wait := 0.5
var burst_left := 0
var state_time := 0.0
var _patrol_i := 0
var _walk := 0.0
var _search_left := 0
var _body: Node3D
var _legs: Array[Node3D] = []
var _eye: MeshInstance3D
var _gun_tip: Node3D
var _flinch := 0.0
var _retreated := false
var _frame := 0
var _near_shadows := true
var _meshes: Array = []
var _cheap := false
var _full: Array = []  # each part's detailed mesh, for switching back
static var _far_meshes := {}
static var _far_mat: StandardMaterial3D

# Rig.
var _hips: Node3D
var _spine: Node3D
var _chest: Node3D
var _neck: Node3D
var _head: Node3D
var _gun: Node3D
var _shins: Array[Node3D] = []
var _feet: Array[Node3D] = []
var _upper: Array[Node3D] = []
var _fore: Array[Node3D] = []
var _hands: Array[Node3D] = []
var _grips: Array[Transform3D] = []

# Animation state. Everything eases toward a goal so state changes never snap.
var _idle := 0.0
var _speed := 0.0
var _move := 0.0
var _turn_rate := 0.0
var _aim := 0.0
var _aim_dir := Vector2.ZERO
var _look := Vector2.ZERO
var _recoil := 0.0
var _hit := Vector3.ZERO
var _hit_v := Vector3.ZERO
var _nod := Vector2.ZERO
var _nod_v := Vector2.ZERO
var _push := Vector3.ZERO
var _push_v := Vector3.ZERO

# Death.
var _dead := -1.0
var _fall := Vector3(0, 0, -1)
var _twist := 0.0
var _landed := false
var _settled := false
var _death_hips := Vector3.ZERO
var _death_feet: Array[Vector3] = []
var _death_hands: Array[Transform3D] = []

func _ready() -> void:
	add_to_group("droids")
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = cap
	col.position.y = 0.9
	add_child(col)
	_watch = facing
	if role == Role.SNIPER:
		shoot_wait = 0.95
	_model()
	Fx.noise.connect(_on_noise)
	_idle = randf() * 10.0
	_frame = randi() % 8
	think = randf() * 0.1
	floor_snap_length = 0.3
	_meshes = _body.find_children("*", "MeshInstance3D", true, false)
	for m in _meshes:
		m.visibility_range_end = 75.0
		_full.append(m.mesh)
	_animate(0.0)

# --- model -------------------------------------------------------------------------------

func _model() -> void:
	_body = Node3D.new()
	add_child(_body)
	_hips = _bone(_body, "pelvis", Vector3(0, HIP_Y, 0))
	_spine = _bone(_hips, "spine", Vector3(0, 0.07, 0))
	_chest = _bone(_spine, "chest", Vector3(0, 0.18, 0))
	_neck = _bone(_chest, "neck", Vector3(0, 0.33, -0.01))
	_head = _bone(_neck, "head", Vector3(0, 0.06, 0))
	_eye = MeshInstance3D.new()
	_eye.mesh = _mesh("eye")
	_set_eye(ROLE_MARK.get(role, EYE_IDLE))
	_eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head.add_child(_eye)
	for i in 2:
		_legs.append(_bone(_body, "thigh", Vector3.ZERO))
		_shins.append(_bone(_body, "shin", Vector3.ZERO))
		_feet.append(_bone(_body, "foot", Vector3.ZERO))
		_upper.append(_bone(_chest, "upper", Vector3.ZERO))
		_fore.append(_bone(_chest, "fore", Vector3.ZERO))
		_hands.append(_bone(_chest, "hand_r" if i == 0 else "hand_l", Vector3.ZERO))
	_gun = _bone(_chest, "blaster", LOW_POS)
	_gun_tip = Node3D.new()
	_gun_tip.position = Vector3(0, 0.095, 0.67 if role == Role.SNIPER else (0.49 if role == Role.HEAVY else 0.45))
	_gun.add_child(_gun_tip)
	# Trigger hand on the raked pistol grip, support hand under the fore-end.
	_grips = [
		Transform3D(Basis.from_euler(Vector3(0.25, 0, 0)), Vector3.ZERO),
		Transform3D(Basis.from_euler(Vector3(-PI * 0.5, 0, 0)), Vector3(0, 0.05, 0.19)),
	]

func _bone(parent: Node3D, part: String, pos: Vector3) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh(part)
	mi.position = pos
	parent.add_child(mi)
	return mi

## Specialists get their own body, not paint on the stock one; only the hands are shared.
const ROLE_PARTS := ["pelvis", "spine", "chest", "neck", "head", "eye", "thigh", "shin", "foot", "upper", "fore", "blaster"]

## Cache key of one part mesh for a role. Every copy of a role (host, joining player, respawn)
## builds from the role alone, so they all share these meshes.
static func body_key(part: String, r: int) -> String:
	return "droid/" + part + ("/%d" % r if r != Role.STANDARD and part in ROLE_PARTS else "")

func _mesh(part: String) -> ArrayMesh:
	var key := body_key(part, role)
	var m := MK.cached(key)
	if m == null:
		m = MK.store(key, _make(part))
	return m

static func _mat(kind: String) -> StandardMaterial3D:
	match kind:
		"shell": return MK.mat(Color(0.5, 0.53, 0.5), 0.42, 0.45, 0.0, 0.22)
		"shell2": return MK.mat(Color(0.27, 0.3, 0.31), 0.45, 0.5, 0.0, 0.2)
		"accent": return MK.mat(Color(0.86, 0.43, 0.1), 0.5, 0.25, 0.0, 0.15)
		"frame": return MK.mat(Color(0.075, 0.08, 0.085), 0.55, 0.65)
		"steel": return MK.mat(Color(0.72, 0.74, 0.76), 0.28, 0.8)
		"rubber": return MK.mat(Color(0.035, 0.035, 0.035), 0.9)
		"cell": return MK.mat(Color(1.0, 0.45, 0.12), 0.4, 0.0, 3.0)
		"gun": return MK.mat(Color(0.15, 0.16, 0.17), 0.4, 0.55, 0.0, 0.15)
		"poly": return MK.mat(Color(0.06, 0.06, 0.065), 0.75, 0.0)
		"copper": return MK.mat(Color(0.75, 0.42, 0.2), 0.35, 0.85)
		"red": return MK.mat(Color(1.0, 0.18, 0.08), 0.4, 0.0, 4.0)
		"white": return MK.mat(Color(1, 1, 1), 0.3)
	return MK.mat(Color.MAGENTA)

## Part meshes, in bone space. Limb bones run down their local -Y from the joint, +Z faces
## the way the joint bends out (knee cap / elbow point), local X is the hinge axis.
func _make(part: String) -> ArrayMesh:
	if role != Role.STANDARD and part in ROLE_PARTS and part != "blaster":
		return _make_role(part)
	var b := MK.new()
	var shell := _mat("shell")
	var shell2 := _mat("shell2")
	var accent := _mat("accent")
	var frame := _mat("frame")
	var steel := _mat("steel")
	var rubber := _mat("rubber")
	match part:
		"pelvis":
			b.block(frame, Vector3(0, 0, 0), Vector3(0.24, 0.1, 0.15), Vector3.ZERO, 0.02)
			b.block(frame, Vector3(0, 0.048, 0), Vector3(0.26, 0.03, 0.17), Vector3.ZERO, 0.008)
			for s in [-1.0, 1.0]:
				b.block(shell, Vector3(s * 0.19, -0.03, 0), Vector3(0.04, 0.12, 0.14), Vector3(0, 0, -s * 0.12), 0.012)
				b.cyl(frame, Vector3(s * 0.13, -0.03, 0), 0.045, 0.1, Vector3.ZERO, 0, 12)
				b.cyl(accent, Vector3(s * 0.214, -0.03, 0), 0.028, 0.012, Vector3(0, 0, -s * 0.12), 0, 12)
			# Front and back tassets flare out over the hips.
			b.block(shell, Vector3(0, -0.04, 0.09), Vector3(0.16, 0.13, 0.025), Vector3(-0.2, 0, 0), 0.01, 1, Vector2(0.8, 1), Vector2.ONE)
			b.block(accent, Vector3(0, -0.085, 0.1), Vector3(0.1, 0.022, 0.032), Vector3(-0.2, 0, 0), 0.004)
			b.block(shell2, Vector3(0, -0.03, -0.09), Vector3(0.18, 0.11, 0.025), Vector3(0.2, 0, 0), 0.01, 1, Vector2(0.85, 1), Vector2.ONE)
		"spine":
			for i in 3:
				b.cyl(frame, Vector3(0, 0.02 + i * 0.055, 0), 0.055, 0.025, Vector3.ZERO, 1, 12)
				b.cyl(steel, Vector3(0, 0.047 + i * 0.055, 0), 0.034, 0.03, Vector3.ZERO, 1, 10)
			b.block(shell2, Vector3(0, 0.1, 0.06), Vector3(0.13, 0.1, 0.025), Vector3(0.08, 0, 0), 0.008)
			b.block(frame, Vector3(0, 0.045, 0.062), Vector3(0.14, 0.012, 0.03))
			for s in [-1.0, 1.0]:
				b.cable(rubber, PackedVector3Array([Vector3(s * 0.075, -0.02, 0.025), Vector3(s * 0.098, 0.08, 0.04), Vector3(s * 0.085, 0.2, 0.035)]), 0.011)
		"chest":
			b.block(frame, Vector3(0, 0.15, -0.01), Vector3(0.28, 0.28, 0.19), Vector3.ZERO, 0.02)
			b.block(shell, Vector3(0, 0.2, 0.005), Vector3(0.36, 0.25, 0.23), Vector3.ZERO, 0.03, 1, Vector2(0.68, 0.8), Vector2.ONE)
			b.block(shell, Vector3(0, 0.2, 0.125), Vector3(0.24, 0.17, 0.05), Vector3(-0.22, 0, 0), 0.015, 1, Vector2(0.75, 1), Vector2.ONE)
			for s in [-1.0, 1.0]:
				b.block(accent, Vector3(s * 0.042, 0.15, 0.158), Vector3(0.085, 0.022, 0.016), Vector3(-0.22, 0, s * 0.45), 0.004)
				# Side vents follow the tapered flank.
				for k in 3:
					var y := 0.16 + k * 0.035
					var half := 0.18 * lerpf(0.68, 1.0, (y - 0.075) / 0.25)
					b.block(frame, Vector3(s * (half - 0.002), y, 0.02), Vector3(0.02, 0.014, 0.1))
				b.sphere(frame, Vector3(s * 0.2, 0.25, -0.01), Vector3.ONE * 0.055)
				# Shoulder plates.
				b.base = Transform3D(Basis.from_euler(Vector3(0, 0, -s * 0.38)), Vector3(s * 0.235, 0.33, -0.005))
				b.block(shell, Vector3.ZERO, Vector3(0.14, 0.05, 0.18), Vector3.ZERO, 0.016, 1, Vector2.ONE, Vector2(0.8, 0.85))
				b.block(accent, Vector3(0, -0.02, 0), Vector3(0.146, 0.014, 0.186), Vector3.ZERO, 0.004)
				b.block(shell2, Vector3(s * 0.02, 0.03, 0), Vector3(0.05, 0.016, 0.12), Vector3.ZERO, 0.006)
				b.base = Transform3D.IDENTITY
				# Hoses from the power pack round to the spine.
				b.cable(rubber, PackedVector3Array([Vector3(s * 0.11, 0.09, -0.15), Vector3(s * 0.15, 0.03, -0.09), Vector3(s * 0.08, -0.03, -0.02)]), 0.01)
				b.cyl(steel, Vector3(s * 0.1, 0.19, -0.205), 0.024, 0.2)
				b.cyl(frame, Vector3(s * 0.1, 0.085, -0.205), 0.03, 0.02)
				b.cyl(frame, Vector3(s * 0.1, 0.295, -0.205), 0.03, 0.02)
			b.cyl(frame, Vector3(0, 0.33, -0.01), 0.07, 0.04, Vector3.ZERO, 1, 14)
			b.tube(steel, Vector3(0, 0.35, -0.01), 0.06, 0.045, 0.012)
			b.block(shell2, Vector3(0, 0.33, -0.085), Vector3(0.2, 0.06, 0.06), Vector3(0.3, 0, 0), 0.012)
			# Power pack on the back with glowing cell slots and an antenna.
			b.block(shell2, Vector3(0, 0.19, -0.145), Vector3(0.25, 0.25, 0.1), Vector3.ZERO, 0.02)
			for k in 3:
				b.block(_mat("cell"), Vector3(0, 0.14 + k * 0.035, -0.196), Vector3(0.12, 0.012, 0.01))
			b.cyl(steel, Vector3(0.09, 0.44, -0.16), 0.005, 0.25)
			b.sphere(accent, Vector3(0.09, 0.57, -0.16), Vector3.ONE * 0.012)
			b.cyl(frame, Vector3(0.09, 0.325, -0.16), 0.014, 0.025)
		"neck":
			b.cyl(frame, Vector3(0, 0.03, 0), 0.035, 0.07, Vector3.ZERO, 1, 12)
			b.cyl(steel, Vector3(0, 0.03, 0), 0.042, 0.015, Vector3.ZERO, 1, 12)
			for s in [-1.0, 1.0]:
				b.rod(steel, Vector3(s * 0.045, -0.01, 0.02), Vector3(s * 0.03, 0.075, 0.035), 0.006)
		"head":
			b.block(shell, Vector3(0, 0.095, -0.005), Vector3(0.2, 0.14, 0.21), Vector3.ZERO, 0.035, 1, Vector2.ONE, Vector2(0.78, 0.8))
			b.block(frame, Vector3(0, 0.09, 0.085), Vector3(0.18, 0.06, 0.05), Vector3.ZERO, 0.01)
			b.block(shell, Vector3(0, 0.138, 0.085), Vector3(0.2, 0.035, 0.08), Vector3(0.3, 0, 0), 0.012)
			b.block(shell, Vector3(0, 0.045, 0.07), Vector3(0.15, 0.045, 0.1), Vector3(-0.15, 0, 0), 0.012, 2, Vector2.ONE, Vector2(0.75, 0.8))
			for x in [-0.03, 0.0, 0.03]:
				b.block(frame, Vector3(x, 0.04, 0.117), Vector3(0.012, 0.026, 0.012))
			b.tube(frame, Vector3(-0.045, 0.092, 0.112), 0.028, 0.019, 0.012, Vector3.ZERO, 2, 16)
			b.block(shell2, Vector3(0, 0.172, -0.02), Vector3(0.03, 0.02, 0.15), Vector3.ZERO, 0.006)
			b.block(frame, Vector3(0, 0.07, -0.1), Vector3(0.12, 0.08, 0.05), Vector3.ZERO, 0.01)
			for s in [-1.0, 1.0]:
				b.cyl(frame, Vector3(s * 0.104, 0.09, -0.01), 0.036, 0.03, Vector3.ZERO, 0, 14)
				b.cyl(accent, Vector3(s * 0.121, 0.09, -0.01), 0.022, 0.008, Vector3.ZERO, 0, 12)
			b.rod(steel, Vector3(0.07, 0.15, -0.06), Vector3(0.085, 0.235, -0.1), 0.004)
			b.sphere(frame, Vector3(0.085, 0.235, -0.1), Vector3.ONE * 0.008)
		"eye":
			# Wide visor slit plus one round sensor lens; recoloured through material_override.
			var e := _mat("white")
			b.block(e, Vector3(0, 0.092, 0.112), Vector3(0.15, 0.018, 0.008), Vector3.ZERO, 0.003)
			b.cyl(e, Vector3(-0.045, 0.092, 0.113), 0.019, 0.012, Vector3.ZERO, 2, 16)
		"thigh":
			b.cyl(frame, Vector3.ZERO, 0.048, 0.09, Vector3.ZERO, 0, 12)
			b.block(frame, Vector3(0, -0.22, 0), Vector3(0.06, 0.4, 0.06), Vector3.ZERO, 0.01)
			b.block(shell, Vector3(0, -0.17, 0.012), Vector3(0.115, 0.27, 0.11), Vector3.ZERO, 0.018, 1, Vector2(0.78, 0.82), Vector2.ONE)
			b.block(shell2, Vector3(0, -0.045, 0.012), Vector3(0.125, 0.04, 0.12), Vector3.ZERO, 0.01)
			b.block(accent, Vector3(0, -0.2, 0.065), Vector3(0.05, 0.1, 0.012), Vector3.ZERO, 0.004)
			b.cyl(frame, Vector3(0, -0.13, -0.065), 0.02, 0.14)
			b.cyl(steel, Vector3(0, -0.29, -0.06), 0.011, 0.2)
			b.cyl(frame, Vector3(0, -0.05, -0.062), 0.012, 0.05, Vector3.ZERO, 0, 8)
			b.cyl(frame, Vector3(0, -0.44, 0), 0.045, 0.11, Vector3.ZERO, 0, 12)
			b.cyl(steel, Vector3(0, -0.44, 0), 0.02, 0.126, Vector3.ZERO, 0, 8)
		"shin":
			b.block(shell, Vector3(0, 0.0, 0.055), Vector3(0.1, 0.09, 0.04), Vector3(-0.2, 0, 0), 0.012)
			b.block(accent, Vector3(0, 0.005, 0.077), Vector3(0.04, 0.04, 0.012), Vector3(-0.2, 0, 0), 0.004)
			b.block(frame, Vector3(0, -0.22, 0), Vector3(0.055, 0.4, 0.055), Vector3.ZERO, 0.01)
			b.block(shell, Vector3(0, -0.2, 0.022), Vector3(0.1, 0.28, 0.075), Vector3.ZERO, 0.016, 1, Vector2(0.7, 0.75), Vector2.ONE)
			b.block(shell2, Vector3(0, -0.2, -0.035), Vector3(0.07, 0.22, 0.04), Vector3.ZERO, 0.01)
			b.cyl(frame, Vector3(0, -0.12, -0.055), 0.024, 0.12)
			b.cyl(steel, Vector3(0, -0.25, -0.055), 0.01, 0.16)
			b.cyl(frame, Vector3(0, -0.44, 0), 0.036, 0.1, Vector3.ZERO, 0, 10)
			b.cable(rubber, PackedVector3Array([Vector3(0.05, -0.06, 0.0), Vector3(0.062, -0.15, -0.03), Vector3(0.04, -0.26, -0.05)]), 0.007)
		"foot":
			b.block(frame, Vector3(0, -0.035, 0), Vector3(0.07, 0.06, 0.07), Vector3.ZERO, 0.01)
			b.block(shell, Vector3(0, -0.06, 0.05), Vector3(0.12, 0.05, 0.2), Vector3.ZERO, 0.014, 2, Vector2.ONE, Vector2(0.85, 0.6), Vector2(0, -0.01))
			b.block(shell2, Vector3(0, -0.07, 0.165), Vector3(0.115, 0.03, 0.07), Vector3.ZERO, 0.01)
			b.block(frame, Vector3(0, -0.066, -0.075), Vector3(0.09, 0.04, 0.06), Vector3.ZERO, 0.01)
			b.block(rubber, Vector3(0, -0.083, 0.045), Vector3(0.13, 0.016, 0.3), Vector3.ZERO, 0.005)
			b.block(accent, Vector3(0, -0.04, 0.09), Vector3(0.04, 0.012, 0.06), Vector3(-0.12, 0, 0), 0.003)
		"upper":
			b.sphere(frame, Vector3.ZERO, Vector3.ONE * 0.05)
			b.block(frame, Vector3(0, -0.15, 0), Vector3(0.05, 0.26, 0.05), Vector3.ZERO, 0.008)
			b.block(shell, Vector3(0, -0.12, 0), Vector3(0.085, 0.17, 0.085), Vector3.ZERO, 0.014, 1, Vector2(0.82, 0.82), Vector2.ONE)
			b.block(accent, Vector3(0, -0.06, 0), Vector3(0.092, 0.022, 0.092), Vector3.ZERO, 0.006)
			b.cyl(frame, Vector3(0, -0.29, 0), 0.036, 0.085, Vector3.ZERO, 0, 12)
			b.cyl(frame, Vector3(0, -0.1, -0.05), 0.016, 0.08)
			b.rod(steel, Vector3(0, -0.06, -0.05), Vector3(0, -0.26, -0.035), 0.008)
		"fore":
			b.block(frame, Vector3(0, -0.14, 0), Vector3(0.045, 0.25, 0.045), Vector3.ZERO, 0.008)
			b.block(shell, Vector3(0, -0.12, 0.004), Vector3(0.082, 0.17, 0.08), Vector3.ZERO, 0.014, 1, Vector2(0.78, 0.8), Vector2.ONE)
			b.block(shell2, Vector3(0, -0.02, 0.035), Vector3(0.055, 0.05, 0.04), Vector3.ZERO, 0.01)
			b.block(accent, Vector3(0, -0.17, 0.004), Vector3(0.078, 0.018, 0.078), Vector3.ZERO, 0.005)
			b.cyl(frame, Vector3(0, -0.272, 0), 0.026, 0.04)
			b.cable(rubber, PackedVector3Array([Vector3(0.035, -0.03, -0.02), Vector3(0.045, -0.14, -0.03), Vector3(0.03, -0.25, -0.02)]), 0.006)
		"hand_r", "hand_l":
			# Clamp hand round a grip running along local Y through the origin.
			if part == "hand_l":
				b.base = Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3.ZERO)
			b.block(frame, Vector3(0, 0, -0.035), Vector3(0.05, 0.075, 0.028), Vector3.ZERO, 0.008)
			b.block(shell2, Vector3(0, 0, -0.053), Vector3(0.046, 0.065, 0.012), Vector3.ZERO, 0.004)
			b.cyl(frame, Vector3(0, 0, -0.062), 0.02, 0.03, Vector3.ZERO, 2)
			for k in 3:
				var y := 0.024 - k * 0.024
				b.block(frame, Vector3(0.03, y, -0.01), Vector3(0.016, 0.018, 0.045), Vector3.ZERO, 0.004)
				b.block(frame, Vector3(0.012, y, 0.026), Vector3(0.04, 0.017, 0.016), Vector3.ZERO, 0.004)
				b.sphere(steel, Vector3(0.03, y, 0.015), Vector3.ONE * 0.009, Vector3.ZERO, 8, 4)
			b.block(frame, Vector3(-0.03, 0.02, 0.0), Vector3(0.016, 0.02, 0.05), Vector3(0, 0.2, 0), 0.004)
			b.block(shell2, Vector3(-0.032, 0.02, -0.01), Vector3(0.02, 0.024, 0.02), Vector3(0, 0.2, 0), 0.004)
		"blaster":
			_make_blaster(b)
	return b.build()

## The droid's rifle: boxy receiver with a vented shroud, a copper-wound capacitor round the
## barrel, a ring emitter, a slanted power cell, skeleton stock and a small red optic.
## Origin is the centre of the pistol grip, muzzle toward +Z.
func _make_blaster(b) -> void:
	var gun := _mat("gun")
	var poly := _mat("poly")
	var steel := _mat("steel")
	var copper := _mat("copper")
	var red := _mat("red")
	b.block(poly, Vector3(0, -0.005, 0), Vector3(0.032, 0.095, 0.042), Vector3(0.25, 0, 0), 0.008)
	b.block(gun, Vector3(0, 0.083, 0.07), Vector3(0.05, 0.075, 0.26), Vector3.ZERO, 0.008)
	b.block(gun, Vector3(0, 0.135, 0.13), Vector3(0.056, 0.035, 0.24), Vector3.ZERO, 0.01, 2, Vector2.ONE, Vector2(0.85, 0.75))
	for z in [0.07, 0.1, 0.13, 0.16]:
		b.block(poly, Vector3(0, 0.135, z), Vector3(0.06, 0.008, 0.018))
	b.cyl(steel, Vector3(0, 0.095, 0.31), 0.012, 0.2, Vector3.ZERO, 2, 10)
	b.cyl(gun, Vector3(0, 0.095, 0.26), 0.018, 0.12, Vector3.ZERO, 2, 12)
	for z in [0.215, 0.24, 0.265, 0.29]:
		b.cyl(copper, Vector3(0, 0.095, z), 0.021, 0.008, Vector3.ZERO, 2, 12)
	b.cyl(red, Vector3(0, 0.095, 0.386), 0.02, 0.008, Vector3.ZERO, 2, 14)
	b.tube(gun, Vector3(0, 0.095, 0.41), 0.023, 0.01, 0.04, Vector3.ZERO, 2, 14)
	b.cyl(red, Vector3(0, 0.095, 0.4), 0.0095, 0.003, Vector3.ZERO, 2, 10)
	b.block(gun, Vector3(0, 0.05, 0.24), Vector3(0.045, 0.06, 0.14), Vector3.ZERO, 0.008)
	for z in [0.2, 0.23, 0.26, 0.29]:
		b.block(poly, Vector3(0, 0.02, z), Vector3(0.04, 0.008, 0.016))
	b.block(poly, Vector3(0, 0.0, 0.11), Vector3(0.03, 0.09, 0.045), Vector3(0.15, 0, 0), 0.006)
	b.block(_mat("cell"), Vector3(0, -0.004, 0.134), Vector3(0.022, 0.05, 0.006), Vector3(0.15, 0, 0))
	b.block(poly, Vector3(0, 0.022, 0.055), Vector3(0.01, 0.006, 0.07))
	b.block(poly, Vector3(0, 0.034, 0.088), Vector3(0.01, 0.026, 0.006))
	b.block(steel, Vector3(0, 0.035, 0.05), Vector3(0.006, 0.022, 0.008), Vector3(0.3, 0, 0))
	b.block(gun, Vector3(0, 0.1, -0.1), Vector3(0.016, 0.016, 0.12), Vector3.ZERO, 0.004)
	b.rod(poly, Vector3(0, 0.03, -0.035), Vector3(0, 0.06, -0.15), 0.008)
	b.block(poly, Vector3(0, 0.075, -0.162), Vector3(0.04, 0.095, 0.025), Vector3.ZERO, 0.008)
	b.block(gun, Vector3(0, 0.172, 0.06), Vector3(0.03, 0.032, 0.07), Vector3.ZERO, 0.006)
	b.cyl(red, Vector3(0, 0.174, 0.096), 0.011, 0.004, Vector3.ZERO, 2, 12)
	b.block(_mat("accent"), Vector3(0.026, 0.083, 0.0), Vector3(0.002, 0.02, 0.05))

	if role == Role.SNIPER:
		b.cyl(steel, Vector3(0, 0.095, 0.53), 0.014, 0.22, Vector3.ZERO, 2, 12)
		b.tube(gun, Vector3(0, 0.095, 0.64), 0.023, 0.012, 0.047, Vector3.ZERO, 2, 12)
		b.cyl(gun, Vector3(0, 0.20, 0.075), 0.029, 0.145, Vector3.ZERO, 2, 14)
		b.cyl(MK.mat(ROLE_MARK[role], 0.35, 0.0, 2.0), Vector3(0, 0.2, 0.149), 0.018, 0.006, Vector3.ZERO, 2, 12)
	elif role == Role.HEAVY:
		b.tube(gun, Vector3(0, 0.095, 0.355), 0.040, 0.025, 0.25, Vector3.ZERO, 2, 14)
		b.block(poly, Vector3(0, -0.018, 0.14), Vector3(0.11, 0.09, 0.13), Vector3.ZERO, 0.012)

# --- specialist bodies -------------------------------------------------------------------
#
# Same bones, joint positions, grips and collision capsule as the stock droid, so poses, aim,
# hit boxes and what goes over the network are untouched. Only the shapes hung on those bones
# change, so each role reads by its outline before colour or rifle:
#   sniper  tall and narrow: slim limbs, small sloped shoulders, a long bare neck, a tall helm
#   heavy   wide and plated: stacked pauldrons, a gorget the head sinks into, gauntlets, greaves
#   light   lean and compact: bare struts with small plates, thin joints, a low wedge head
#   bomber  squat and front-heavy: barrel chest pitched forward, low head, stout legs, canisters

func _kit() -> Dictionary:
	return {"shell": _mat("shell"), "shell2": _mat("shell2"), "accent": _mat("accent"), "frame": _mat("frame"),
		"steel": _mat("steel"), "rubber": _mat("rubber"), "cell": _mat("cell"), "mark": MK.mat(ROLE_MARK[role], 0.55, 0.25)}

## Where a role's head shape sits on the head bone (the bone itself never moves).
func _head_offset() -> Vector3:
	match role:
		Role.LIGHT: return Vector3(0, -0.012, 0.01)
		Role.BOMBER: return Vector3(0, -0.035, 0.025)
	return Vector3.ZERO

func _make_role(part: String) -> ArrayMesh:
	var b := MK.new()
	var k = _kit()   # untyped: parts read it as k.shell, k.frame, ...
	match part:
		"pelvis": _role_pelvis(b, k)
		"spine": _role_spine(b, k)
		"chest": _role_chest(b, k)
		"neck": _role_neck(b, k)
		"head", "eye":
			b.base = Transform3D(Basis.IDENTITY, _head_offset())
			if part == "head":
				_role_head(b, k)
			else:
				_role_eye(b)
		"upper": _role_upper(b, k)
		"fore": _role_fore(b, k)
		"thigh": _role_thigh(b, k)
		"shin": _role_shin(b, k)
		"foot": _role_foot(b, k)
	return b.build()

func _role_pelvis(b, k) -> void:
	match role:
		Role.SNIPER:
			b.block(k.frame, Vector3.ZERO, Vector3(0.2, 0.09, 0.13), Vector3.ZERO, 0.018)
			b.block(k.frame, Vector3(0, 0.045, 0), Vector3(0.21, 0.025, 0.14), Vector3.ZERO, 0.006)
			for s in [-1.0, 1.0]:
				b.cyl(k.frame, Vector3(s * 0.12, -0.03, 0), 0.04, 0.08, Vector3.ZERO, 0, 12)
				b.block(k.shell, Vector3(s * 0.158, -0.02, 0), Vector3(0.026, 0.1, 0.1), Vector3(0, 0, -s * 0.08), 0.008)
			# Long narrow flaps front and back draw the figure out.
			b.block(k.shell, Vector3(0, -0.075, 0.08), Vector3(0.1, 0.2, 0.02), Vector3(-0.12, 0, 0), 0.008, 1, Vector2(0.55, 1), Vector2.ONE)
			b.block(k.mark, Vector3(0, -0.05, 0.092), Vector3(0.026, 0.11, 0.01), Vector3(-0.12, 0, 0), 0.003)
			b.block(k.shell2, Vector3(0, -0.065, -0.08), Vector3(0.11, 0.18, 0.02), Vector3(0.12, 0, 0), 0.008, 1, Vector2(0.55, 1), Vector2.ONE)
		Role.HEAVY:
			b.block(k.frame, Vector3.ZERO, Vector3(0.28, 0.11, 0.17), Vector3.ZERO, 0.02)
			b.block(k.shell2, Vector3(0, 0.05, 0), Vector3(0.31, 0.04, 0.2), Vector3.ZERO, 0.01)
			for s in [-1.0, 1.0]:
				b.cyl(k.frame, Vector3(s * 0.13, -0.03, 0), 0.056, 0.11, Vector3.ZERO, 0, 12)
				# Hanging hip plates outside the thighs.
				b.block(k.shell, Vector3(s * 0.248, -0.06, 0), Vector3(0.045, 0.2, 0.19), Vector3(0, 0, -s * 0.2), 0.014, 1, Vector2(1, 0.9), Vector2.ONE)
				b.block(k.mark, Vector3(s * 0.274, -0.11, 0), Vector3(0.012, 0.04, 0.15), Vector3(0, 0, -s * 0.2), 0.004)
				b.cyl(k.steel, Vector3(s * 0.272, 0.0, 0), 0.02, 0.012, Vector3(0, 0, -s * 0.2), 0, 10)
			b.block(k.shell, Vector3(0, -0.05, 0.105), Vector3(0.2, 0.16, 0.035), Vector3(-0.28, 0, 0), 0.01, 1, Vector2(0.85, 1), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.04, -0.105), Vector3(0.22, 0.14, 0.035), Vector3(0.25, 0, 0), 0.01, 1, Vector2(0.9, 1), Vector2.ONE)
		Role.LIGHT:
			b.block(k.frame, Vector3.ZERO, Vector3(0.2, 0.08, 0.12), Vector3.ZERO, 0.016)
			b.block(k.frame, Vector3(0, 0.042, 0), Vector3(0.21, 0.02, 0.13), Vector3.ZERO, 0.005)
			for s in [-1.0, 1.0]:
				b.cyl(k.frame, Vector3(s * 0.12, -0.03, 0), 0.034, 0.07, Vector3.ZERO, 0, 10)
				b.cyl(k.accent, Vector3(s * 0.157, -0.03, 0), 0.02, 0.01, Vector3.ZERO, 0, 10)
			b.block(k.shell, Vector3(0, -0.03, 0.07), Vector3(0.11, 0.08, 0.018), Vector3(-0.25, 0, 0), 0.006, 1, Vector2(0.6, 1), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.02, -0.07), Vector3(0.12, 0.07, 0.018), Vector3(0.25, 0, 0), 0.006)
		Role.BOMBER:
			b.block(k.frame, Vector3.ZERO, Vector3(0.28, 0.11, 0.17), Vector3.ZERO, 0.02)
			b.block(k.shell2, Vector3(0, 0.05, 0.005), Vector3(0.33, 0.045, 0.21), Vector3.ZERO, 0.012)
			for s in [-1.0, 1.0]:
				b.cyl(k.frame, Vector3(s * 0.13, -0.03, 0), 0.055, 0.1, Vector3.ZERO, 0, 12)
				# A fat canister slung from the belt at each hip, clear of the thighs.
				var at := Vector3(s * 0.262, -0.035, 0.03)
				b.cyl(k.mark, at, 0.056, 0.15, Vector3.ZERO, 1, 14)
				b.sphere(k.mark, at + Vector3(0, -0.075, 0), Vector3(0.056, 0.032, 0.056))
				b.cyl(k.frame, at + Vector3(0, 0.035, 0), 0.059, 0.014, Vector3.ZERO, 1, 14)
				b.cyl(k.frame, at + Vector3(0, -0.035, 0), 0.059, 0.014, Vector3.ZERO, 1, 14)
				b.cyl(k.steel, at + Vector3(0, 0.085, 0), 0.03, 0.022, Vector3.ZERO, 1, 10)
				b.block(k.frame, Vector3(s * 0.2, 0.03, 0.03), Vector3(0.08, 0.025, 0.03))
			b.block(k.shell, Vector3(0, -0.045, 0.11), Vector3(0.22, 0.13, 0.03), Vector3(-0.3, 0, 0), 0.01, 1, Vector2(0.85, 1), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.03, -0.105), Vector3(0.24, 0.11, 0.03), Vector3(0.22, 0, 0), 0.01)

func _role_spine(b, k) -> void:
	match role:
		Role.SNIPER:
			# A long bare column of thin discs.
			for i in 4:
				b.cyl(k.frame, Vector3(0, 0.015 + i * 0.045, 0), 0.042, 0.02, Vector3.ZERO, 1, 12)
				b.cyl(k.steel, Vector3(0, 0.037 + i * 0.045, 0), 0.026, 0.025, Vector3.ZERO, 1, 10)
			b.block(k.shell2, Vector3(0, 0.1, 0.045), Vector3(0.08, 0.12, 0.02), Vector3(0.06, 0, 0), 0.006)
			for s in [-1.0, 1.0]:
				b.cable(k.rubber, PackedVector3Array([Vector3(s * 0.055, -0.02, 0.02), Vector3(s * 0.07, 0.09, 0.03), Vector3(s * 0.06, 0.2, 0.025)]), 0.009)
		Role.HEAVY:
			for i in 3:
				b.cyl(k.frame, Vector3(0, 0.02 + i * 0.055, 0), 0.07, 0.03, Vector3.ZERO, 1, 14)
				b.cyl(k.steel, Vector3(0, 0.047 + i * 0.055, 0), 0.045, 0.03, Vector3.ZERO, 1, 12)
			b.block(k.shell, Vector3(0, 0.1, 0.075), Vector3(0.2, 0.15, 0.035), Vector3(0.06, 0, 0), 0.01, 1, Vector2(0.85, 1), Vector2.ONE)
			b.block(k.frame, Vector3(0, 0.06, 0.093), Vector3(0.21, 0.014, 0.03))
			for s in [-1.0, 1.0]:
				b.block(k.shell2, Vector3(s * 0.095, 0.1, 0.0), Vector3(0.03, 0.14, 0.13), Vector3(0, 0, s * 0.08), 0.008)
		Role.LIGHT:
			# Bare: a thin column, one strap, cables.
			for i in 3:
				b.cyl(k.frame, Vector3(0, 0.02 + i * 0.055, 0), 0.038, 0.022, Vector3.ZERO, 1, 10)
				b.cyl(k.steel, Vector3(0, 0.047 + i * 0.055, 0), 0.024, 0.03, Vector3.ZERO, 1, 8)
			b.block(k.shell2, Vector3(0, 0.1, 0.04), Vector3(0.05, 0.1, 0.012), Vector3(0.06, 0, 0), 0.004)
			for s in [-1.0, 1.0]:
				b.cable(k.rubber, PackedVector3Array([Vector3(s * 0.05, -0.02, 0.02), Vector3(s * 0.065, 0.09, 0.03), Vector3(s * 0.055, 0.2, 0.025)]), 0.008)
		Role.BOMBER:
			# Armoured gut that carries the weight forward.
			b.cyl(k.frame, Vector3(0, 0.1, 0.0), 0.1, 0.18, Vector3.ZERO, 1, 16)
			b.block(k.shell, Vector3(0, 0.095, 0.085), Vector3(0.21, 0.17, 0.06), Vector3(-0.08, 0, 0), 0.016, 1, Vector2(0.8, 0.9), Vector2.ONE)
			b.block(k.mark, Vector3(0, 0.06, 0.118), Vector3(0.12, 0.022, 0.012), Vector3(-0.08, 0, 0), 0.004)
			b.cyl(k.steel, Vector3(0, 0.005, 0.0), 0.075, 0.02, Vector3.ZERO, 1, 14)

func _role_chest(b, k) -> void:
	match role:
		Role.SNIPER:
			b.block(k.frame, Vector3(0, 0.15, -0.01), Vector3(0.22, 0.26, 0.16), Vector3.ZERO, 0.018)
			# Narrow V torso that stops short of the neck.
			b.block(k.shell, Vector3(0, 0.19, 0.005), Vector3(0.29, 0.22, 0.2), Vector3.ZERO, 0.026, 1, Vector2(0.58, 0.8), Vector2.ONE)
			b.block(k.shell, Vector3(0, 0.2, 0.105), Vector3(0.17, 0.16, 0.04), Vector3(-0.18, 0, 0), 0.012, 1, Vector2(0.6, 1), Vector2.ONE)
			b.block(k.mark, Vector3(0, 0.21, 0.127), Vector3(0.026, 0.11, 0.012), Vector3(-0.18, 0, 0), 0.004)
			for s in [-1.0, 1.0]:
				b.sphere(k.frame, Vector3(s * 0.2, 0.25, -0.01), Vector3.ONE * 0.045)
				# Small sloped shoulder caps leave the arm joints and neck in the clear.
				b.base = Transform3D(Basis.from_euler(Vector3(0, 0, -s * 0.5)), Vector3(s * 0.2, 0.285, -0.005))
				b.block(k.shell, Vector3.ZERO, Vector3(0.1, 0.032, 0.13), Vector3.ZERO, 0.01, 1, Vector2.ONE, Vector2(0.8, 0.85))
				b.block(k.accent, Vector3(0, -0.014, 0), Vector3(0.104, 0.01, 0.134), Vector3.ZERO, 0.003)
				b.base = Transform3D.IDENTITY
				for j in 3:
					b.block(k.frame, Vector3(s * 0.112, 0.15 + j * 0.035, 0.02), Vector3(0.018, 0.012, 0.09))
				b.cable(k.rubber, PackedVector3Array([Vector3(s * 0.05, 0.1, -0.15), Vector3(s * 0.09, 0.04, -0.09), Vector3(s * 0.06, -0.03, -0.02)]), 0.008)
			b.cyl(k.frame, Vector3(0, 0.305, -0.01), 0.042, 0.025, Vector3.ZERO, 1, 12)
			b.cyl(k.steel, Vector3(0, 0.322, -0.01), 0.034, 0.012, Vector3.ZERO, 1, 12)
			# Tall slim power spine and a long mast.
			b.block(k.shell2, Vector3(0, 0.2, -0.125), Vector3(0.12, 0.28, 0.07), Vector3.ZERO, 0.016, 1, Vector2(0.85, 1), Vector2.ONE)
			for j in 4:
				b.block(k.cell, Vector3(0, 0.12 + j * 0.04, -0.161), Vector3(0.07, 0.01, 0.01))
			b.cyl(k.steel, Vector3(0.05, 0.44, -0.14), 0.005, 0.3)
			b.sphere(k.accent, Vector3(0.05, 0.59, -0.14), Vector3.ONE * 0.011)
		Role.HEAVY:
			b.block(k.frame, Vector3(0, 0.15, -0.01), Vector3(0.32, 0.28, 0.21), Vector3.ZERO, 0.02)
			b.block(k.shell, Vector3(0, 0.2, 0.0), Vector3(0.42, 0.27, 0.26), Vector3.ZERO, 0.032, 1, Vector2(0.72, 0.82), Vector2.ONE)
			# Layered breastplate.
			b.block(k.shell, Vector3(0, 0.2, 0.135), Vector3(0.3, 0.2, 0.05), Vector3(-0.2, 0, 0), 0.015, 1, Vector2(0.78, 1), Vector2.ONE)
			b.block(k.shell2, Vector3(0, 0.12, 0.15), Vector3(0.24, 0.06, 0.04), Vector3(-0.2, 0, 0), 0.01)
			b.block(k.mark, Vector3(0, 0.25, 0.163), Vector3(0.16, 0.05, 0.02), Vector3(-0.2, 0, 0), 0.006)
			# Gorget: the head sits down in a high collar.
			b.block(k.shell2, Vector3(0, 0.37, -0.075), Vector3(0.28, 0.1, 0.07), Vector3(0.3, 0, 0), 0.016)
			b.cyl(k.frame, Vector3(0, 0.33, -0.01), 0.075, 0.04, Vector3.ZERO, 1, 14)
			for s in [-1.0, 1.0]:
				b.block(k.shell2, Vector3(s * 0.1, 0.36, 0.03), Vector3(0.07, 0.07, 0.16), Vector3(0, s * 0.5, 0), 0.012)
				b.sphere(k.frame, Vector3(s * 0.2, 0.25, -0.01), Vector3.ONE * 0.062)
				# Stacked pauldrons.
				b.base = Transform3D(Basis.from_euler(Vector3(0, 0, -s * 0.32)), Vector3(s * 0.255, 0.35, 0.0))
				b.block(k.shell, Vector3.ZERO, Vector3(0.19, 0.07, 0.27), Vector3.ZERO, 0.022, 1, Vector2.ONE, Vector2(0.85, 0.88))
				b.block(k.accent, Vector3(0, 0.037, 0), Vector3(0.08, 0.012, 0.2), Vector3.ZERO, 0.004)
				b.block(k.shell2, Vector3(s * 0.025, -0.06, 0), Vector3(0.15, 0.045, 0.25), Vector3(0, 0, -s * 0.15), 0.014)
				b.block(k.mark, Vector3(s * 0.085, -0.07, 0), Vector3(0.025, 0.03, 0.2), Vector3(0, 0, -s * 0.15), 0.006)
				b.base = Transform3D.IDENTITY
				b.cable(k.rubber, PackedVector3Array([Vector3(s * 0.12, 0.09, -0.2), Vector3(s * 0.17, 0.03, -0.12), Vector3(s * 0.1, -0.03, -0.03)]), 0.012)
			# Boxy pack.
			b.block(k.shell2, Vector3(0, 0.19, -0.17), Vector3(0.3, 0.27, 0.12), Vector3.ZERO, 0.02)
			for j in 3:
				b.block(k.cell, Vector3(0, 0.13 + j * 0.04, -0.231), Vector3(0.16, 0.014, 0.01))
			b.cyl(k.steel, Vector3(0.11, 0.42, -0.18), 0.006, 0.16)
			b.sphere(k.accent, Vector3(0.11, 0.5, -0.18), Vector3.ONE * 0.012)
		Role.LIGHT:
			b.block(k.frame, Vector3(0, 0.16, -0.01), Vector3(0.22, 0.22, 0.15), Vector3.ZERO, 0.016)
			# Short shell riding high, so the bare waist shows.
			b.block(k.shell, Vector3(0, 0.23, 0.01), Vector3(0.29, 0.17, 0.19), Vector3.ZERO, 0.022, 1, Vector2(0.72, 0.8), Vector2.ONE)
			b.block(k.shell, Vector3(0, 0.235, 0.105), Vector3(0.19, 0.11, 0.035), Vector3(-0.35, 0, 0), 0.01, 1, Vector2(0.55, 1), Vector2.ONE)
			b.block(k.mark, Vector3(0, 0.25, 0.124), Vector3(0.1, 0.03, 0.012), Vector3(-0.35, 0, 0), 0.004)
			for s in [-1.0, 1.0]:
				# Bare ball joints under a light cap instead of shoulder plates.
				b.sphere(k.frame, Vector3(s * 0.2, 0.25, -0.01), Vector3.ONE * 0.04)
				b.sphere(k.shell, Vector3(s * 0.205, 0.278, -0.01), Vector3(0.05, 0.034, 0.055))
				# Swept fins over the back.
				b.block(k.shell2, Vector3(s * 0.065, 0.31, -0.13), Vector3(0.012, 0.15, 0.07), Vector3(-0.75, 0, s * 0.12), 0.004, 1, Vector2.ONE, Vector2(1, 0.4))
				for j in 2:
					b.block(k.frame, Vector3(s * 0.07, 0.09 + j * 0.03, 0.05), Vector3(0.05, 0.012, 0.05))
				b.cable(k.rubber, PackedVector3Array([Vector3(s * 0.06, 0.13, -0.13), Vector3(s * 0.09, 0.06, -0.08), Vector3(s * 0.05, -0.03, -0.02)]), 0.007)
			b.cyl(k.frame, Vector3(0, 0.32, -0.01), 0.045, 0.03, Vector3.ZERO, 1, 12)
			b.block(k.shell2, Vector3(0, 0.2, -0.11), Vector3(0.18, 0.15, 0.05), Vector3.ZERO, 0.012)
			for j in 2:
				b.block(k.cell, Vector3(0, 0.18 + j * 0.035, -0.136), Vector3(0.09, 0.01, 0.008))
			b.cyl(k.steel, Vector3(0.06, 0.36, -0.12), 0.004, 0.14)
		Role.BOMBER:
			b.block(k.frame, Vector3(0, 0.15, 0.0), Vector3(0.32, 0.26, 0.22), Vector3.ZERO, 0.02)
			# Broad barrel chest pitched forward over the gut.
			b.block(k.shell, Vector3(0, 0.19, 0.02), Vector3(0.46, 0.27, 0.29), Vector3.ZERO, 0.04, 1, Vector2(0.7, 0.78), Vector2.ONE, Vector2(0, 0.045))
			b.block(k.shell2, Vector3(0, 0.13, 0.157), Vector3(0.26, 0.07, 0.03), Vector3(0.28, 0, 0), 0.01)
			b.block(k.mark, Vector3(0, 0.2, 0.18), Vector3(0.2, 0.045, 0.014), Vector3(0.28, 0, 0), 0.005)
			for s in [-1.0, 1.0]:
				b.sphere(k.frame, Vector3(s * 0.2, 0.25, -0.01), Vector3.ONE * 0.06)
				# Big rounded shoulder domes.
				b.sphere(k.shell, Vector3(s * 0.215, 0.305, 0.02), Vector3(0.1, 0.075, 0.115), Vector3.ZERO, 14, 7)
				b.cyl(k.accent, Vector3(s * 0.215, 0.275, 0.02), 0.098, 0.014, Vector3.ZERO, 1, 16)
				# Feed hoses from the rack over the shoulders.
				b.cable(k.rubber, PackedVector3Array([Vector3(s * 0.12, 0.36, -0.24), Vector3(s * 0.15, 0.4, -0.12), Vector3(s * 0.13, 0.36, 0.0)]), 0.013)
			# Spare charges across the upper chest, clear of the rifle shoulder.
			b.block(k.frame, Vector3(0.09, 0.255, 0.2), Vector3(0.2, 0.02, 0.025), Vector3(0.28, 0, 0))
			for x in [0.03, 0.09, 0.15]:
				b.cyl(k.mark, Vector3(x, 0.27, 0.213), 0.024, 0.075, Vector3(0.28, 0, 0), 1, 10)
				b.cyl(k.steel, Vector3(x, 0.312, 0.225), 0.012, 0.015, Vector3(0.28, 0, 0), 1, 8)
			# High rear collar; the head sits low in front of it.
			b.block(k.shell2, Vector3(0, 0.36, -0.07), Vector3(0.28, 0.09, 0.08), Vector3(0.35, 0, 0), 0.016)
			b.cyl(k.frame, Vector3(0, 0.33, -0.01), 0.065, 0.04, Vector3.ZERO, 1, 14)
			# Canister rack: two big tanks in a frame.
			b.block(k.shell2, Vector3(0, 0.2, -0.15), Vector3(0.26, 0.26, 0.05), Vector3.ZERO, 0.012)
			for y in [0.07, 0.34]:
				b.block(k.frame, Vector3(0, y, -0.2), Vector3(0.36, 0.04, 0.09), Vector3.ZERO, 0.008)
			for s in [-1.0, 1.0]:
				var c := Vector3(s * 0.095, 0.205, -0.245)
				b.cyl(k.mark, c, 0.078, 0.3, Vector3.ZERO, 1, 16)
				b.sphere(k.mark, c + Vector3(0, 0.15, 0), Vector3(0.078, 0.045, 0.078), Vector3.ZERO, 14, 5)
				b.sphere(k.mark, c - Vector3(0, 0.15, 0), Vector3(0.078, 0.045, 0.078), Vector3.ZERO, 14, 5)
				b.cyl(k.frame, c + Vector3(0, 0.09, 0), 0.081, 0.02, Vector3.ZERO, 1, 16)
				b.cyl(k.frame, c - Vector3(0, 0.09, 0), 0.081, 0.02, Vector3.ZERO, 1, 16)
				b.cyl(k.accent, c, 0.0805, 0.04, Vector3.ZERO, 1, 16)
				b.cyl(k.steel, c + Vector3(0, 0.205, 0), 0.022, 0.04, Vector3.ZERO, 1, 10)
				b.cyl(k.frame, c + Vector3(0, 0.228, 0), 0.032, 0.012, Vector3.ZERO, 1, 12)

func _role_neck(b, k) -> void:
	match role:
		Role.SNIPER:
			# Long and thin, standing clear of the low shoulders.
			b.cyl(k.frame, Vector3(0, 0.015, 0), 0.024, 0.11, Vector3.ZERO, 1, 10)
			b.cyl(k.steel, Vector3(0, 0.0, 0), 0.031, 0.012, Vector3.ZERO, 1, 10)
			b.cyl(k.steel, Vector3(0, 0.05, 0), 0.029, 0.01, Vector3.ZERO, 1, 10)
			for s in [-1.0, 1.0]:
				b.rod(k.steel, Vector3(s * 0.034, -0.035, 0.015), Vector3(s * 0.026, 0.07, 0.03), 0.005)
			b.cable(k.rubber, PackedVector3Array([Vector3(0, -0.03, -0.035), Vector3(0, 0.02, -0.04), Vector3(0, 0.075, -0.03)]), 0.008)
		Role.HEAVY:
			b.cyl(k.frame, Vector3(0, 0.03, 0), 0.05, 0.07, Vector3.ZERO, 1, 12)
			b.cyl(k.steel, Vector3(0, 0.025, 0), 0.058, 0.02, Vector3.ZERO, 1, 12)
		Role.LIGHT:
			b.cyl(k.frame, Vector3(0, 0.03, 0), 0.028, 0.07, Vector3.ZERO, 1, 10)
			b.cyl(k.steel, Vector3(0, 0.03, 0), 0.034, 0.012, Vector3.ZERO, 1, 10)
			for s in [-1.0, 1.0]:
				b.rod(k.steel, Vector3(s * 0.034, -0.01, 0.018), Vector3(s * 0.024, 0.07, 0.03), 0.004)
		Role.BOMBER:
			b.cyl(k.frame, Vector3(0, 0.025, 0), 0.048, 0.06, Vector3.ZERO, 1, 12)
			b.cyl(k.steel, Vector3(0, 0.02, 0), 0.055, 0.018, Vector3.ZERO, 1, 12)

## Head shapes. The visor sits where the eye mesh below puts its glow.
func _role_head(b, k) -> void:
	match role:
		Role.SNIPER:
			# Tall, narrow helm with a long jaw, a rangefinder lens and a low crest.
			b.block(k.shell, Vector3(0, 0.11, -0.01), Vector3(0.15, 0.17, 0.2), Vector3.ZERO, 0.03, 1, Vector2(0.9, 0.95), Vector2(0.72, 0.78))
			b.block(k.frame, Vector3(0, 0.1, 0.075), Vector3(0.13, 0.075, 0.05), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, 0.155, 0.078), Vector3(0.15, 0.03, 0.075), Vector3(0.3, 0, 0), 0.01)
			b.block(k.shell, Vector3(0, 0.035, 0.055), Vector3(0.1, 0.06, 0.09), Vector3(-0.2, 0, 0), 0.012, 1, Vector2(0.6, 0.8), Vector2.ONE)
			for x in [-0.02, 0.0, 0.02]:
				b.block(k.frame, Vector3(x, 0.03, 0.098), Vector3(0.01, 0.03, 0.01))
			b.tube(k.frame, Vector3(-0.035, 0.1, 0.112), 0.03, 0.02, 0.03, Vector3.ZERO, 2, 16)
			b.block(k.shell2, Vector3(0, 0.19, -0.03), Vector3(0.024, 0.026, 0.16), Vector3.ZERO, 0.006)
			b.block(k.frame, Vector3(0, 0.07, -0.095), Vector3(0.09, 0.09, 0.04), Vector3.ZERO, 0.01)
			for s in [-1.0, 1.0]:
				b.cyl(k.frame, Vector3(s * 0.078, 0.11, -0.01), 0.026, 0.025, Vector3.ZERO, 0, 12)
				b.cyl(k.accent, Vector3(s * 0.091, 0.11, -0.01), 0.016, 0.006, Vector3.ZERO, 0, 10)
		Role.HEAVY:
			# Low, wide bucket helm with a heavy brow and jaw guard.
			b.block(k.shell, Vector3(0, 0.085, -0.005), Vector3(0.22, 0.125, 0.21), Vector3.ZERO, 0.03, 1, Vector2.ONE, Vector2(0.86, 0.8))
			b.block(k.frame, Vector3(0, 0.085, 0.085), Vector3(0.19, 0.05, 0.05), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, 0.124, 0.085), Vector3(0.23, 0.035, 0.09), Vector3(0.15, 0, 0), 0.012)
			b.block(k.shell, Vector3(0, 0.04, 0.075), Vector3(0.2, 0.05, 0.1), Vector3(-0.1, 0, 0), 0.012, 1, Vector2(0.85, 0.8), Vector2.ONE)
			for s in [-1.0, 1.0]:
				b.block(k.shell2, Vector3(s * 0.112, 0.07, 0.03), Vector3(0.025, 0.09, 0.12), Vector3(0, s * 0.15, 0), 0.008)
			b.block(k.mark, Vector3(0, 0.148, 0.0), Vector3(0.05, 0.012, 0.16), Vector3.ZERO, 0.004)
			b.block(k.frame, Vector3(0, 0.06, -0.1), Vector3(0.14, 0.07, 0.05), Vector3.ZERO, 0.01)
		Role.LIGHT:
			# Small, low head with a visor that juts forward like a wedge, and swept fins.
			b.block(k.shell, Vector3(0, 0.08, -0.01), Vector3(0.16, 0.1, 0.18), Vector3.ZERO, 0.028, 1, Vector2.ONE, Vector2(0.8, 0.72))
			b.block(k.frame, Vector3(0, 0.075, 0.08), Vector3(0.14, 0.045, 0.07), Vector3.ZERO, 0.01, 2, Vector2.ONE, Vector2(0.85, 0.7))
			b.block(k.shell, Vector3(0, 0.11, 0.075), Vector3(0.16, 0.022, 0.09), Vector3(0.35, 0, 0), 0.008)
			b.block(k.shell, Vector3(0, 0.042, 0.06), Vector3(0.11, 0.035, 0.08), Vector3(-0.2, 0, 0), 0.01)
			for s in [-1.0, 1.0]:
				b.block(k.shell2, Vector3(s * 0.085, 0.1, -0.06), Vector3(0.012, 0.035, 0.11), Vector3(0.35, 0, 0), 0.004, 2, Vector2.ONE, Vector2(0.9, 0.4))
				b.cyl(k.frame, Vector3(s * 0.082, 0.08, -0.01), 0.024, 0.02, Vector3.ZERO, 0, 12)
			b.block(k.mark, Vector3(0, 0.13, -0.02), Vector3(0.022, 0.01, 0.12), Vector3.ZERO, 0.003)
		Role.BOMBER:
			# Wide flat dome over goggles and a respirator snout with filter cans.
			b.block(k.shell, Vector3(0, 0.08, 0.0), Vector3(0.22, 0.13, 0.22), Vector3.ZERO, 0.04, 1, Vector2.ONE, Vector2(0.72, 0.68))
			b.block(k.frame, Vector3(0, 0.083, 0.085), Vector3(0.17, 0.06, 0.05), Vector3.ZERO, 0.012)
			for s in [-1.0, 1.0]:
				b.tube(k.frame, Vector3(s * 0.045, 0.085, 0.112), 0.027, 0.018, 0.02, Vector3.ZERO, 2, 14)
				b.cyl(k.mark, Vector3(s * 0.1, 0.03, 0.06), 0.022, 0.045, Vector3.ZERO, 0, 10)
			b.cyl(k.frame, Vector3(0, 0.03, 0.1), 0.042, 0.06, Vector3.ZERO, 2, 14, 0.032)
			b.cyl(k.steel, Vector3(0, 0.03, 0.132), 0.03, 0.01, Vector3.ZERO, 2, 12)
			b.block(k.frame, Vector3(0, 0.06, -0.1), Vector3(0.14, 0.07, 0.05), Vector3.ZERO, 0.01)

## The glowing visor of each head, recoloured through material_override like the stock one.
func _role_eye(b) -> void:
	var e := _mat("white")
	match role:
		Role.SNIPER:
			b.block(e, Vector3(0.012, 0.1, 0.102), Vector3(0.085, 0.014, 0.008), Vector3.ZERO, 0.003)
			b.cyl(e, Vector3(-0.035, 0.1, 0.123), 0.019, 0.01, Vector3.ZERO, 2, 16)
		Role.HEAVY:
			b.block(e, Vector3(0, 0.085, 0.112), Vector3(0.16, 0.016, 0.008), Vector3.ZERO, 0.003)
			b.cyl(e, Vector3(-0.05, 0.085, 0.113), 0.014, 0.01, Vector3.ZERO, 2, 12)
		Role.LIGHT:
			b.block(e, Vector3(0, 0.075, 0.117), Vector3(0.11, 0.014, 0.006), Vector3.ZERO, 0.002)
			b.cyl(e, Vector3(-0.038, 0.075, 0.118), 0.013, 0.008, Vector3.ZERO, 2, 12)
		Role.BOMBER:
			for s in [-1.0, 1.0]:
				b.cyl(e, Vector3(s * 0.045, 0.085, 0.117), 0.017, 0.008, Vector3.ZERO, 2, 14)

## Limbs keep the stock bone lengths and joints; the shells around them change.
func _role_upper(b, k) -> void:
	var ball: float = {Role.SNIPER: 0.042, Role.HEAVY: 0.062, Role.LIGHT: 0.036, Role.BOMBER: 0.055}[role]
	var wide: float = {Role.SNIPER: 0.065, Role.HEAVY: 0.115, Role.LIGHT: 0.06, Role.BOMBER: 0.1}[role]
	var elbow: float = {Role.SNIPER: 0.026, Role.HEAVY: 0.046, Role.LIGHT: 0.026, Role.BOMBER: 0.04}[role]
	b.sphere(k.frame, Vector3.ZERO, Vector3.ONE * ball)
	b.block(k.frame, Vector3(0, -0.15, 0), Vector3(0.042, 0.26, 0.042), Vector3.ZERO, 0.008)
	if role == Role.LIGHT:
		b.block(k.shell, Vector3(0, -0.09, 0), Vector3(wide, 0.09, wide), Vector3.ZERO, 0.01, 1, Vector2(0.8, 0.8), Vector2.ONE)
	else:
		b.block(k.shell, Vector3(0, -0.12, 0), Vector3(wide, 0.17, wide), Vector3.ZERO, 0.014, 1, Vector2(0.82, 0.82), Vector2.ONE)
		b.block(k.accent, Vector3(0, -0.06, 0), Vector3(wide + 0.007, 0.02, wide + 0.007), Vector3.ZERO, 0.005)
	b.cyl(k.frame, Vector3(0, -0.29, 0), elbow, elbow * 2.3, Vector3.ZERO, 0, 12)
	b.rod(k.steel, Vector3(0, -0.06, -wide * 0.5 - 0.008), Vector3(0, -0.26, -wide * 0.5), 0.007)
	if role == Role.HEAVY:
		b.block(k.shell2, Vector3(0, -0.27, 0.05), Vector3(0.1, 0.08, 0.03), Vector3(-0.3, 0, 0), 0.008)

func _role_fore(b, k) -> void:
	b.block(k.frame, Vector3(0, -0.14, 0), Vector3(0.042, 0.25, 0.042), Vector3.ZERO, 0.008)
	match role:
		Role.SNIPER:
			b.block(k.shell, Vector3(0, -0.12, 0.004), Vector3(0.062, 0.18, 0.06), Vector3.ZERO, 0.012, 1, Vector2(0.75, 0.8), Vector2.ONE)
			b.block(k.accent, Vector3(0, -0.17, 0.004), Vector3(0.058, 0.014, 0.058), Vector3.ZERO, 0.004)
			b.cyl(k.frame, Vector3(0, -0.272, 0), 0.022, 0.035)
		Role.HEAVY:
			# Gauntlet flaring toward the wrist.
			b.block(k.shell, Vector3(0, -0.15, 0.004), Vector3(0.135, 0.2, 0.13), Vector3.ZERO, 0.02, 1, Vector2.ONE, Vector2(0.72, 0.74))
			b.block(k.shell2, Vector3(0, -0.02, 0.04), Vector3(0.07, 0.06, 0.05), Vector3.ZERO, 0.01)
			b.block(k.shell2, Vector3(0, -0.14, 0.068), Vector3(0.06, 0.15, 0.03), Vector3.ZERO, 0.008)
			b.block(k.mark, Vector3(0, -0.215, 0.004), Vector3(0.142, 0.02, 0.137), Vector3.ZERO, 0.006)
			b.cyl(k.frame, Vector3(0, -0.262, 0), 0.05, 0.03)
		Role.LIGHT:
			b.block(k.shell, Vector3(0, -0.1, 0.004), Vector3(0.056, 0.12, 0.054), Vector3.ZERO, 0.01, 1, Vector2(0.8, 0.8), Vector2.ONE)
			b.cyl(k.frame, Vector3(0, -0.272, 0), 0.02, 0.035)
		Role.BOMBER:
			b.block(k.shell, Vector3(0, -0.125, 0.004), Vector3(0.095, 0.18, 0.09), Vector3.ZERO, 0.014, 1, Vector2(0.9, 0.9), Vector2(0.8, 0.8))
			b.block(k.accent, Vector3(0, -0.18, 0.004), Vector3(0.092, 0.018, 0.088), Vector3.ZERO, 0.005)
			b.cyl(k.frame, Vector3(0, -0.268, 0), 0.034, 0.04)
	b.cable(k.rubber, PackedVector3Array([Vector3(0.03, -0.03, -0.02), Vector3(0.04, -0.14, -0.03), Vector3(0.026, -0.25, -0.02)]), 0.006)

func _role_thigh(b, k) -> void:
	match role:
		Role.SNIPER:
			b.cyl(k.frame, Vector3.ZERO, 0.04, 0.08, Vector3.ZERO, 0, 12)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.05, 0.4, 0.05), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, -0.2, 0.01), Vector3(0.09, 0.32, 0.085), Vector3.ZERO, 0.015, 1, Vector2(0.72, 0.8), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.05, 0.01), Vector3(0.098, 0.03, 0.092), Vector3.ZERO, 0.008)
			b.block(k.mark, Vector3(0, -0.22, 0.052), Vector3(0.026, 0.15, 0.01), Vector3.ZERO, 0.003)
			b.cyl(k.steel, Vector3(0, -0.25, -0.05), 0.009, 0.26)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.038, 0.09, Vector3.ZERO, 0, 12)
			b.cyl(k.steel, Vector3(0, -0.44, 0), 0.017, 0.104, Vector3.ZERO, 0, 8)
		Role.HEAVY:
			b.cyl(k.frame, Vector3.ZERO, 0.056, 0.11, Vector3.ZERO, 0, 12)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.065, 0.4, 0.065), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, -0.18, 0.014), Vector3(0.16, 0.3, 0.15), Vector3.ZERO, 0.022, 1, Vector2(0.8, 0.82), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.045, 0.014), Vector3(0.17, 0.05, 0.16), Vector3.ZERO, 0.012)
			b.block(k.shell2, Vector3(0, -0.2, 0.09), Vector3(0.11, 0.16, 0.03), Vector3(-0.05, 0, 0), 0.008)
			b.block(k.mark, Vector3(0, -0.2, 0.107), Vector3(0.05, 0.1, 0.012), Vector3(-0.05, 0, 0), 0.004)
			b.cyl(k.frame, Vector3(0, -0.14, -0.08), 0.024, 0.15)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.054, 0.13, Vector3.ZERO, 0, 12)
			b.cyl(k.steel, Vector3(0, -0.44, 0), 0.024, 0.145, Vector3.ZERO, 0, 8)
		Role.LIGHT:
			# A bare strut with a plate on the front only.
			b.cyl(k.frame, Vector3.ZERO, 0.032, 0.07, Vector3.ZERO, 0, 10)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.044, 0.4, 0.044), Vector3.ZERO, 0.008)
			b.block(k.shell, Vector3(0, -0.17, 0.035), Vector3(0.075, 0.22, 0.035), Vector3.ZERO, 0.01, 1, Vector2(0.7, 1), Vector2.ONE)
			b.block(k.mark, Vector3(0, -0.15, 0.054), Vector3(0.022, 0.08, 0.008), Vector3.ZERO, 0.003)
			b.cyl(k.steel, Vector3(0, -0.25, -0.035), 0.008, 0.26)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.03, 0.075, Vector3.ZERO, 0, 10)
		Role.BOMBER:
			# Bulk high on the leg.
			b.cyl(k.frame, Vector3.ZERO, 0.055, 0.1, Vector3.ZERO, 0, 12)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.065, 0.4, 0.065), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, -0.15, 0.015), Vector3(0.15, 0.25, 0.15), Vector3.ZERO, 0.024, 1, Vector2(0.78, 0.8), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.04, 0.015), Vector3(0.158, 0.04, 0.158), Vector3.ZERO, 0.01)
			b.block(k.mark, Vector3(0, -0.17, 0.088), Vector3(0.06, 0.06, 0.012), Vector3.ZERO, 0.004)
			b.cyl(k.steel, Vector3(0, -0.3, -0.06), 0.012, 0.2)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.05, 0.12, Vector3.ZERO, 0, 12)

func _role_shin(b, k) -> void:
	match role:
		Role.SNIPER:
			b.block(k.shell, Vector3(0, -0.01, 0.048), Vector3(0.07, 0.1, 0.035), Vector3(-0.2, 0, 0), 0.01)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.045, 0.4, 0.045), Vector3.ZERO, 0.008)
			b.block(k.shell, Vector3(0, -0.21, 0.022), Vector3(0.072, 0.32, 0.06), Vector3.ZERO, 0.012, 1, Vector2(0.7, 0.75), Vector2.ONE)
			# Calf fin: a stalker's long back line.
			b.block(k.shell2, Vector3(0, -0.15, -0.055), Vector3(0.024, 0.22, 0.07), Vector3.ZERO, 0.006, 1, Vector2(1, 0.4), Vector2.ONE)
			b.cyl(k.steel, Vector3(0, -0.25, -0.03), 0.008, 0.16)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.03, 0.085, Vector3.ZERO, 0, 10)
		Role.HEAVY:
			b.block(k.shell, Vector3(0, 0.0, 0.065), Vector3(0.14, 0.13, 0.06), Vector3(-0.2, 0, 0), 0.016)
			b.block(k.accent, Vector3(0, 0.005, 0.098), Vector3(0.06, 0.05, 0.012), Vector3(-0.2, 0, 0), 0.004)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.06, 0.4, 0.06), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, -0.21, 0.022), Vector3(0.15, 0.3, 0.12), Vector3.ZERO, 0.02, 1, Vector2(0.82, 0.8), Vector2.ONE)
			b.block(k.shell2, Vector3(0, -0.2, -0.045), Vector3(0.11, 0.24, 0.06), Vector3.ZERO, 0.012)
			b.block(k.shell2, Vector3(0, -0.39, 0.01), Vector3(0.15, 0.05, 0.13), Vector3.ZERO, 0.01)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.046, 0.12, Vector3.ZERO, 0, 12)
		Role.LIGHT:
			b.block(k.shell, Vector3(0, 0.0, 0.042), Vector3(0.055, 0.055, 0.03), Vector3(-0.2, 0, 0), 0.008)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.04, 0.4, 0.04), Vector3.ZERO, 0.008)
			b.block(k.shell, Vector3(0, -0.2, 0.03), Vector3(0.055, 0.26, 0.03), Vector3.ZERO, 0.008, 1, Vector2(0.55, 0.8), Vector2.ONE)
			b.cyl(k.steel, Vector3(0, -0.25, -0.03), 0.007, 0.16)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.026, 0.07, Vector3.ZERO, 0, 10)
		Role.BOMBER:
			b.block(k.shell, Vector3(0, -0.005, 0.065), Vector3(0.13, 0.12, 0.07), Vector3(-0.2, 0, 0), 0.016)
			b.block(k.frame, Vector3(0, -0.22, 0), Vector3(0.06, 0.4, 0.06), Vector3.ZERO, 0.01)
			# Stout greave, widest at the ankle.
			b.block(k.shell, Vector3(0, -0.28, 0.018), Vector3(0.13, 0.24, 0.11), Vector3.ZERO, 0.02, 1, Vector2.ONE, Vector2(0.78, 0.8))
			b.block(k.shell2, Vector3(0, -0.22, -0.045), Vector3(0.1, 0.2, 0.055), Vector3.ZERO, 0.01)
			b.cyl(k.frame, Vector3(0, -0.44, 0), 0.045, 0.11, Vector3.ZERO, 0, 12)

## Every foot keeps its sole 0.091 below the ankle, so all four stand on the ground the same way.
func _role_foot(b, k) -> void:
	match role:
		Role.SNIPER:
			b.block(k.frame, Vector3(0, -0.035, 0), Vector3(0.06, 0.055, 0.06), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, -0.062, 0.055), Vector3(0.09, 0.045, 0.21), Vector3.ZERO, 0.012, 2, Vector2.ONE, Vector2(0.8, 0.6), Vector2(0, -0.01))
			b.block(k.shell2, Vector3(0, -0.072, 0.17), Vector3(0.085, 0.028, 0.07), Vector3.ZERO, 0.008)
			b.block(k.frame, Vector3(0, -0.066, -0.075), Vector3(0.075, 0.04, 0.06), Vector3.ZERO, 0.01)
			b.block(k.rubber, Vector3(0, -0.083, 0.045), Vector3(0.1, 0.016, 0.3), Vector3.ZERO, 0.005)
		Role.HEAVY:
			b.block(k.frame, Vector3(0, -0.035, 0), Vector3(0.09, 0.07, 0.09), Vector3.ZERO, 0.012)
			b.block(k.shell, Vector3(0, -0.056, 0.05), Vector3(0.17, 0.06, 0.24), Vector3.ZERO, 0.016, 2, Vector2.ONE, Vector2(0.9, 0.65))
			b.block(k.shell2, Vector3(0, -0.07, 0.17), Vector3(0.16, 0.04, 0.08), Vector3.ZERO, 0.01)
			b.block(k.frame, Vector3(0, -0.064, -0.085), Vector3(0.13, 0.05, 0.07), Vector3.ZERO, 0.01)
			b.block(k.shell, Vector3(0, -0.01, 0.06), Vector3(0.13, 0.06, 0.03), Vector3(-0.4, 0, 0), 0.008)
			b.block(k.rubber, Vector3(0, -0.082, 0.045), Vector3(0.18, 0.018, 0.34), Vector3.ZERO, 0.006)
		Role.LIGHT:
			b.block(k.frame, Vector3(0, -0.035, 0), Vector3(0.05, 0.05, 0.05), Vector3.ZERO, 0.008)
			b.block(k.shell, Vector3(0, -0.064, 0.05), Vector3(0.085, 0.04, 0.17), Vector3.ZERO, 0.01, 2, Vector2.ONE, Vector2(0.6, 0.5))
			b.block(k.frame, Vector3(0, -0.07, -0.06), Vector3(0.06, 0.03, 0.05), Vector3.ZERO, 0.008)
			b.block(k.rubber, Vector3(0, -0.084, 0.04), Vector3(0.09, 0.014, 0.25), Vector3.ZERO, 0.004)
		Role.BOMBER:
			b.block(k.frame, Vector3(0, -0.035, 0), Vector3(0.09, 0.065, 0.09), Vector3.ZERO, 0.012)
			b.block(k.shell, Vector3(0, -0.058, 0.04), Vector3(0.16, 0.06, 0.2), Vector3.ZERO, 0.016, 2, Vector2.ONE, Vector2(0.95, 0.7))
			b.block(k.shell2, Vector3(0, -0.07, 0.135), Vector3(0.155, 0.042, 0.06), Vector3.ZERO, 0.01)
			b.block(k.frame, Vector3(0, -0.064, -0.08), Vector3(0.13, 0.05, 0.07), Vector3.ZERO, 0.01)
			b.block(k.rubber, Vector3(0, -0.082, 0.035), Vector3(0.17, 0.018, 0.28), Vector3.ZERO, 0.006)

## Bounds of the drawn body in the droid's own space (facing +Z), for tests and the lineup capture.
func silhouette_bounds(with_gun := false) -> AABB:
	var to_body := _body.global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or (not with_gun and (mi == _gun or _gun.is_ancestor_of(mi))):
			continue
		var box: AABB = (to_body * mi.global_transform) * mi.mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out

# --- behaviour ---------------------------------------------------------------

func head() -> Vector3:
	return global_position + Vector3.UP * 1.68

func _set_eye(color: Color) -> void:
	_eye.material_override = Fx.mat(color, 0.3, 0.0, 4.0)

func go(p: Vector3, route := PackedVector3Array()) -> void:
	target = p
	path = route if not route.is_empty() else nav.path(global_position, p)
	path_i = 0

func set_state(s: S) -> void:
	state = s
	state_time = 0.0
	match s:
		S.PATROL: _set_eye(ROLE_MARK.get(role, EYE_IDLE))
		S.INVESTIGATE, S.SEARCH: _set_eye(Color(1.0, 0.75, 0.15))
		_: _set_eye(Color(1.0, 0.12, 0.08))

func _on_noise(pos: Vector3, loudness: float, kind: String) -> void:
	if health <= 0.0 or state in [S.ENGAGE, S.COVER, S.FLANK]:
		return
	if squad.crowd():
		loudness *= 0.7   # big maps: noise carries less far
	var d := global_position.distance_to(pos)
	if d > loudness or not squad.may_hear(self, pos):
		return
	# Walls muffle.
	var from := pos + Vector3.UP * (0.3 if pos.y < 0.3 else 0.0)
	if not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, head(), 1)).is_empty():
		loudness *= 0.6
	if d > loudness:
		return
	if role == Role.SNIPER:
		var bearing := pos - global_position
		bearing.y = 0.0
		if bearing.length_squared() > 0.01:
			_watch = bearing.normalized()
		return
	var guess: Vector3 = nav.ground(pos)
	if role in [Role.HEAVY, Role.BOMBER] and guess.distance_to(post) > 6.0:
		return
	if kind == "shot" or kind == "boom":
		guess += Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * d * 0.08
	if state != S.INVESTIGATE:
		Fx.play("chirp", head(), -10.0)
	set_state(S.INVESTIGATE)
	go(guess)

## Co-op: go after the closest player in sight, or the closest one if none are.
func _pick_target() -> void:
	var up: Array = squad.targets.filter(func(t): return is_instance_valid(t) and t.alive)
	if up.is_empty():
		return
	up.sort_custom(func(a, b): return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	for t in up:
		player = t
		if can_see():
			return
	player = up[0]

func can_see() -> bool:
	if not player.alive:
		return false
	var to: Vector3 = player.eye() - head()
	var d := to.length()
	if d > (46.0 if role == Role.SNIPER else (30.0 if role == Role.HEAVY else 24.0)):
		return false
	var alert := state != S.PATROL
	var flat := Vector3(to.x, 0, to.z).normalized()
	if d > 2.0 and flat.dot(facing) < (0.1 if alert else 0.42):
		return false
	var space := get_world_3d().direct_space_state
	for point in [player.eye(), player.eye() - Vector3.UP * 0.55]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(head(), point, 1)).is_empty():
			return true
	return false

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		_animate_death(delta)
		return
	state_time += delta
	think -= delta
	_flinch = maxf(0.0, _flinch - delta * 4.0)
	var range_to := global_position.distance_to(player.global_position)
	if think <= 0.0:
		# Droids far from the fight think less often.
		think = 0.35 if range_to > 30.0 and state == S.PATROL else 0.1
		_think()
	var moving := Vector3.ZERO
	if path_i < path.size():
		var to := path[path_i] - global_position
		to.y = 0
		if to.length() < 0.2:
			path_i += 1
		else:
			var spd := 1.4 if state == S.PATROL else (2.4 if state == S.INVESTIGATE else 3.1)
			if role == Role.LIGHT and state != S.PATROL:
				spd *= 1.45
			elif role == Role.HEAVY:
				spd *= 0.8
			moving = to.normalized() * spd
	velocity.x = moving.x
	velocity.z = moving.z
	velocity.y = velocity.y - 14.0 * delta if not is_on_floor() else 0.0
	move_and_slide()
	var look_dir := facing
	if role != Role.STANDARD and not sees and state in [S.ENGAGE, S.COVER] and Fx.clock - contact_at < 8.0:
		look_dir = contact_pos - global_position
	elif sees or (role == Role.STANDARD and state in [S.ENGAGE, S.COVER] and squad.has_contact()):
		look_dir = (player.global_position if sees else squad.last_known) - global_position
	elif moving.length() > 0.1:
		look_dir = moving
	elif state == S.INVESTIGATE or state == S.SEARCH:
		look_dir = facing.rotated(Vector3.UP, delta * 1.8)
	elif role == Role.SNIPER and state == S.PATROL:
		look_dir = _watch.rotated(Vector3.UP, sin(_idle * 0.55) * 1.55)
	look_dir.y = 0
	var turned := 0.0
	if look_dir.length() > 0.01:
		var turn := facing.signed_angle_to(look_dir.normalized(), Vector3.UP)
		turned = clampf(turn, -delta * 6.0, delta * 6.0)
		facing = facing.rotated(Vector3.UP, turned)
	_turn_rate = lerpf(_turn_rate, turned / maxf(delta, 0.0001), 1.0 - exp(-delta * 10.0))
	_body.rotation.y = atan2(facing.x, facing.z)
	_frame += 1
	# In a crowd, droids further off are drawn from one surface per part instead of several.
	var lite: bool = Settings.get_value("lighter")
	var cheap: bool = squad.crowd() and range_to > (9.0 if lite else 12.0)
	if cheap != _cheap:
		_cheap = cheap
		for i in _meshes.size():
			if _meshes[i] != _eye:
				_meshes[i].mesh = _far(_full[i]) if cheap else _full[i]
	if range_to < 30.0:
		_animate(delta)
	elif range_to < 55.0 and _frame % 3 == 0:
		_animate(delta * 3.0)
	var shadows: bool = range_to < (12.0 if lite else 22.0) or not squad.crowd()
	if shadows != _near_shadows:
		_near_shadows = shadows
		for m in _meshes:
			if m != _eye:
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if sees and awareness >= 1.0:
		if squad.may_fire(self):
			_shoot(delta)
	elif state == S.COVER and role == Role.HEAVY and Fx.clock - contact_at < 2.0 and squad.may_fire(self):
		_shoot(delta)
	elif state == S.COVER and role == Role.STANDARD and squad.has_contact() and Fx.clock - squad.last_seen_at < 3.0 and squad.may_fire(self):
		# Suppressing fire at where you were last seen.
		_shoot(delta)

func _think() -> void:
	if not squad.targets.is_empty():
		_pick_target()
	sees = can_see()
	if sees:
		var d := global_position.distance_to(player.global_position)
		awareness = minf(1.0, awareness + clampf(1.6 / maxf(d, 1.0), 0.14, 0.5))
		if awareness >= 1.0:
			squad.report(player.global_position, self)
			if state in [S.PATROL, S.INVESTIGATE, S.SEARCH]:
				Fx.play("chirp", head(), -4.0)
				set_state(S.ENGAGE)
				path = PackedVector3Array()
	else:
		awareness = maxf(0.0, awareness - 0.04)
	if role == Role.SNIPER and not sees:
		shoot_wait = maxf(shoot_wait, 0.85)
	if role != Role.STANDARD and _think_role():
		return
	var arrived := path_i >= path.size()
	match state:
		S.PATROL:
			if arrived and state_time > 1.5 and not patrol.is_empty():
				_patrol_i = (_patrol_i + 1) % patrol.size()
				var haunt: Vector3 = squad.old_haunt(global_position) if role in [Role.STANDARD, Role.LIGHT] else Vector3.INF
				go(haunt if haunt != Vector3.INF else patrol[_patrol_i])
				state_time = 0.0
		S.INVESTIGATE:
			if arrived and state_time > 1.0:
				_search_left = 3
				set_state(S.SEARCH)
		S.ENGAGE:
			if sees and player.reloading > 0.0 and health > 60.0 and global_position.distance_to(player.global_position) < 14.0 and squad.may_rush():
				# You are reloading: push.
				go(nav.ground(player.global_position))
				state_time = 0.0
			elif health < 40.0 and not _retreated:
				_retreated = true
				var back := find_cover()
				if back != Vector3.INF:
					set_state(S.COVER)
					go(back)
			elif not sees and state_time > 1.2:
				set_state(S.SEARCH)
				_search_left = 4
				go(squad.last_known)
			elif sees and (health < 55.0 and state_time > 0.8 or state_time > 3.5):
				var spot := find_cover()
				if spot != Vector3.INF:
					set_state(S.COVER)
					go(spot)
		S.COVER:
			if arrived and state_time > 1.6:
				# Come back out somewhere with a line on the last sighting.
				set_state(S.ENGAGE)
				go(squad.last_known if not sees else global_position)
		S.FLANK:
			if sees and global_position.distance_to(player.global_position) < 8.0 and awareness >= 1.0:
				set_state(S.ENGAGE)
				path = PackedVector3Array()
			elif arrived or state_time > 12.0:
				set_state(S.SEARCH)
				_search_left = 2
		S.SEARCH:
			if arrived and state_time > 1.8:
				if _search_left <= 0:
					set_state(S.PATROL)
				else:
					_search_left -= 1
					# Only spots on a floor at this height: never out over a roof edge.
					for i in 8:
						var look: Vector3 = global_position + Vector3(randf_range(-3.5, 3.5), 0, randf_range(-3.5, 3.5))
						if nav.walkable(look):
							go(look)
							break
					state_time = 0.0

## Shared by a designated pair; never follows a player after losing sight of them.
func note_contact(p: Vector3) -> void:
	contact_at = Fx.clock
	contact_pos = p
	if state not in [S.ENGAGE, S.COVER]:
		set_state(S.ENGAGE)
		path.clear()

func _think_role() -> bool:
	if state not in [S.ENGAGE, S.COVER]:
		if role == Role.SNIPER:
			return true
		return false
	var age := Fx.clock - contact_at
	if age >= 8.0:
		set_state(S.PATROL)
		path.clear()
		if role != Role.SNIPER:
			go(post)
		return true
	var flat := contact_pos - global_position
	var elevation := absf(flat.y)
	flat.y = 0.0
	var reach := flat.length()
	if role == Role.SNIPER:
		if sees:
			path.clear()
		elif Fx.clock >= _route_at and path_i >= path.size():
			_route_at = Fx.clock + 2.0
			# Look for a better angle on this roof, never a route down to the sighting.
			for p: Vector3 in patrol:
				if p.distance_to(global_position) < 1.0 or not nav.walkable(p):
					continue
				var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.6, contact_pos + Vector3.UP * 1.2, 1)
				if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
					continue
				var route: PackedVector3Array = nav.path(global_position, p)
				if not route.is_empty() and route[route.size() - 1].distance_to(p) < 0.6 and Array(route).all(func(q): return absf(q.y - post.y) < 0.35):
					go(p, route)
					break
		return true
	if role == Role.BOMBER and not sees and age > 1.1:
		# Stay at the throwing post. Only if the arc from here is blocked (not merely waiting out
		# the grenade cooldown) step to the nearest spot near the post that has a clear one.
		if squad.flush(self):
			path.clear()
			return true
		if Fx.clock >= _route_at and path_i >= path.size():
			_route_at = Fx.clock + 2.5
			if not squad.can_lob(self):
				var spot: Vector3 = squad.throw_spot(self)
				if spot != Vector3.INF:
					go(spot)
		return true
	if role == Role.HEAVY and state != S.COVER:
		set_state(S.COVER)
	if role == Role.LIGHT:
		if sees and reach < 3.5 and elevation < 1.5:
			path.clear()
		elif Fx.clock >= _route_at:
			_route_at = Fx.clock + 0.65
			go(contact_pos)
	elif Fx.clock >= _route_at:
		_route_at = Fx.clock + 1.2
		# Support makes a small step back if cornered, rather than joining the rush.
		if sees and reach > 0.1 and reach < 8.0 and elevation < 1.7:
			var back := global_position - flat.normalized() * 2.5
			if nav.walkable(back) and back.distance_to(post) < 8.0:
				go(back)
	return true

## Somewhere nearby that the threat cannot see. Holding cover prefers a spot with a way to peek.
func find_cover(peek := false) -> Vector3:
	var space := get_world_3d().direct_space_state
	var threat: Vector3 = squad.last_known + Vector3.UP * 1.5
	var best := Vector3.INF
	var best_cost := INF
	for i in 24:
		var p := global_position + Vector3(randf_range(1.0, 4.5), 0, 0).rotated(Vector3.UP, randf() * TAU)
		if not nav.walkable(p):
			continue
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(threat, p + Vector3.UP * 1.0, 1)).is_empty():
			continue
		var route: PackedVector3Array = nav.path(global_position, p)
		if route.is_empty() or Vector2(route[route.size() - 1].x - p.x, route[route.size() - 1].z - p.z).length() > 0.4:
			continue
		var cost := float(route.size())
		# Head still clears it: can shoot over the top.
		if peek and space.intersect_ray(PhysicsRayQueryParameters3D.create(threat, p + Vector3.UP * 1.65, 1)).is_empty():
			cost -= 8.0
		if cost < best_cost:
			best_cost = cost
			best = p
	return best

func _shoot(delta: float) -> void:
	shoot_wait -= delta
	if shoot_wait > 0.0:
		return
	if burst_left <= 0:
		burst_left = randi_range(2, 4)
		match role:
			Role.SNIPER, Role.BOMBER: burst_left = 1
			Role.HEAVY: burst_left = 5
			Role.LIGHT: burst_left = 3
	burst_left -= 1
	shoot_wait = 0.16 if burst_left > 0 else randf_range(0.6, 1.1)
	match role:
		Role.SNIPER: shoot_wait = 2.35
		Role.HEAVY: shoot_wait = 0.19 if burst_left > 0 else 1.55
		Role.LIGHT: shoot_wait = 0.13 if burst_left > 0 else 0.95
		Role.BOMBER: shoot_wait = 1.5
	_recoil = 1.0
	var from := _gun_tip.global_position
	var aim: Vector3 = player.eye() - Vector3.UP * 0.35 if sees else (contact_pos if role != Role.STANDARD else squad.last_known) + Vector3(randf_range(-0.5, 0.5), 1.1, randf_range(-0.5, 0.5))
	var d := from.distance_to(aim)
	var moving := Vector2(player.velocity.x, player.velocity.z).length()
	var chance := clampf(0.85 - d * 0.03 - moving * 0.07 - player.crouch * 0.1 - absf(player.lean) * 0.15, 0.12, 0.8)
	if role == Role.SNIPER:
		chance = clampf(0.83 - d * 0.008 - moving * 0.10, 0.12, 0.75)
	var space := get_world_3d().direct_space_state
	# No shooting through a muzzle that has poked into cover.
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(head(), from, 1)).is_empty():
		return
	if randf() >= chance:
		aim += Vector3(randf_range(-0.8, 0.8), randf_range(-0.3, 0.6), randf_range(-0.8, 0.8))
	var q := PhysicsRayQueryParameters3D.create(from, from + (aim - from) * 1.3, 1 | 2 | 4, [get_rid()])
	var hit := space.intersect_ray(q)
	# Suppressing fire is noise and tracers: only a droid that can see you does damage.
	if sees and hit.get("collider") == player:
		if player.has_method("hit_from"):
			player.hit_from(from)
		player.take_damage(ROLE_DAMAGE.get(role, 7.0))
	Fx.tracer(from, hit.position if hit else aim, Color(1.0, 0.2, 0.12))
	Net.droid_fired(from, hit.position if hit else aim)
	Fx.play("blaster", from, -3.0)
	Fx.flash(from, Color(1.0, 0.2, 0.1), 1.5, 3.0, 0.08)

func take_hit(damage: float, point: Vector3, dir: Vector3) -> void:
	if health <= 0.0:
		return
	var headshot := point.y - global_position.y > 1.55
	health -= damage * (3.0 if headshot else 1.0)
	_flinch = 1.0
	_react(damage, point, dir, headshot)
	Fx.burst(point, Color(1.0, 0.75, 0.25), 14, 3.5, 0.025, 0.35)
	if health <= 0.0:
		_die(dir)
		return
	# Turn toward the hit, but only call it in if the shooter is really visible.
	facing = Vector3(-dir.x, 0, -dir.z).normalized() if Vector2(dir.x, dir.z).length() > 0.1 else facing
	awareness = 1.0
	if can_see():
		squad.report(player.global_position, self)

## The same part with its colours baked into the vertices: one surface, plus any glowing ones.
static func _far(full: ArrayMesh) -> ArrayMesh:
	if _far_meshes.has(full):
		return _far_meshes[full]
	if _far_mat == null:
		_far_mat = StandardMaterial3D.new()
		_far_mat.vertex_color_use_as_albedo = true
		_far_mat.vertex_color_is_srgb = true
		_far_mat.roughness = 0.45
		_far_mat.metallic = 0.45
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow: Array = []
	var count := 0
	for s in full.get_surface_count():
		var mat := full.surface_get_material(s) as StandardMaterial3D
		if mat == null or mat.emission_enabled:
			glow.append(s)
			continue
		var arrays := full.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var index = arrays[Mesh.ARRAY_INDEX]
		for i in (index.size() if index != null and index.size() > 0 else verts.size()):
			var v: int = index[i] if index != null and index.size() > 0 else i
			st.set_color(mat.albedo_color)
			st.set_normal(normals[v])
			st.add_vertex(verts[v])
			count += 1
	var out := ArrayMesh.new()
	if count > 0:
		st.set_material(_far_mat)
		st.commit(out)
	for s in glow:
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, full.surface_get_arrays(s))
		out.surface_set_material(out.get_surface_count() - 1, full.surface_get_material(s))
	_far_meshes[full] = out
	return out

## Kick the torso, head and pelvis springs away from the shot. An off-centre hit also twists.
func _react(damage: float, point: Vector3, dir: Vector3, headshot: bool) -> void:
	var inv := _body.global_transform.basis.inverse()
	var ld := inv * dir
	var lp := _body.to_local(point)
	var k := clampf(damage / 35.0, 0.4, 1.6)
	var twist := clampf(lp.z * ld.x - lp.x * ld.z, -0.3, 0.3)
	_hit_v += Vector3(ld.z * 6.0, twist * 30.0, -ld.x * 6.0) * k
	_push_v += Vector3(ld.x, 0, ld.z) * 0.9 * k
	if headshot:
		_nod_v += Vector2(ld.z * 14.0, -ld.x * 14.0) * k
	else:
		_nod_v += Vector2(ld.z * 4.0, -ld.x * 4.0) * k

func _die(dir: Vector3) -> void:
	remove_from_group("droids")
	destroyed.emit(self)
	Fx.play("thunk", head(), 4.0)
	squad.fallen(self, dir)
	Fx.burst(_neck.global_position, Color(1.0, 0.6, 0.2), 16, 3.0, 0.02, 0.5)
	Fx.burst(global_position + Vector3.UP * 1.3, Color(0.5, 0.53, 0.5), 14, 3.5, 0.06, 0.9)
	collision_layer = 0
	collision_mask = 0
	# Fall away from the shot, with a little randomness so a squad doesn't drop in step.
	var ld := _body.global_transform.basis.inverse() * dir
	_fall = Vector3(ld.x, 0, ld.z)
	if _fall.length() < 0.1:
		_fall = Vector3(0, 0, -1)
	_fall = _fall.normalized().rotated(Vector3.UP, randf_range(-0.35, 0.35))
	_twist = randf_range(-0.5, 0.5)
	_dead = 0.0
	_death_hips = _hips.position
	_death_feet = [_feet[0].position, _feet[1].position]
	_death_hands = [_hands[0].transform, _hands[1].transform]
	# Drop the blaster: it leaves the hands and clatters to the floor.
	_gun.reparent(_body)
	var rest := _gun.position + _fall * 0.35 + Vector3(randf_range(-0.15, 0.15), 0, randf_range(-0.15, 0.15))
	rest.y = 0.035
	var lie := Basis.from_euler(Vector3(0, randf() * TAU, PI * 0.5 * (1.0 if randf() < 0.5 else -1.0)))
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_gun, "position", rest, 0.7).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_property(_gun, "quaternion", lie.get_rotation_quaternion(), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

# --- animation ---------------------------------------------------------------------------

func _springs(delta: float) -> void:
	_hit_v += (-_hit * 150.0 - _hit_v * 12.0) * delta
	_hit += _hit_v * delta
	_hit = _hit.clamp(Vector3.ONE * -0.7, Vector3.ONE * 0.7)
	_nod_v += (-_nod * 120.0 - _nod_v * 9.0) * delta
	_nod += _nod_v * delta
	_nod = _nod.clamp(Vector2.ONE * -0.8, Vector2.ONE * 0.8)
	_push_v += (-_push * 90.0 - _push_v * 13.0) * delta
	_push += _push_v * delta
	_push = _push.clamp(Vector3.ONE * -0.15, Vector3.ONE * 0.15)

func _aim_point() -> Vector3:
	if sees and player != null:
		return player.eye() - Vector3.UP * 0.35
	if role != Role.STANDARD and state in [S.ENGAGE, S.COVER] and Fx.clock - contact_at < 8.0:
		return contact_pos + Vector3.UP * 1.2
	if role == Role.STANDARD and squad != null and state in [S.ENGAGE, S.COVER] and squad.has_contact():
		return squad.last_known + Vector3.UP * 1.2
	return global_position + facing * 6.0 + Vector3.UP * 1.1

func _animate(delta: float) -> void:
	_idle += delta
	_springs(delta)
	_recoil = maxf(0.0, _recoil - delta * 7.0)
	var flat := Vector2(velocity.x, velocity.z).length()
	_speed = lerpf(_speed, flat, 1.0 - exp(-delta * 6.0))
	# Turning on the spot still steps the feet.
	var stepping := maxf(_speed, absf(_turn_rate) * 0.35)
	_move = move_toward(_move, 1.0 if stepping > 0.25 else 0.0, delta * 3.0)
	var freq := clampf(1.25 + (_speed - 1.4) * 0.56, 1.1, 2.4)
	if _move > 0.0:
		_walk = fmod(_walk + freq * delta, 1.0)
	var stride := clampf(_speed * 0.5 / freq, 0.0, 0.72)
	var engaged := state == S.ENGAGE or (sees and awareness >= 1.0)
	var aim_goal := 1.0 if engaged else (0.0 if state == S.PATROL else 0.4)
	_aim = lerpf(_aim, aim_goal, 1.0 - exp(-delta * 5.0))
	var raise := _aim * _aim * (3.0 - 2.0 * _aim)
	var w := _move
	var ph := _walk * TAU
	var fast := clampf(_speed / 3.0, 0.0, 1.0)
	var kick := _recoil * _recoil

	# Pelvis: bob (low on heel strike), weight shift over the stance foot, roll and yaw.
	var bob := -(0.5 + 0.5 * cos(2.0 * ph - 0.6)) * (0.02 + 0.012 * _speed) * w
	var hp := Vector3(-sin(ph) * 0.022 * w, HIP_Y + bob - 0.035 * fast * w - 0.025 * raise, 0)
	hp.x += sin(_idle * 0.7) * 0.012 * (1.0 - w)
	hp += _push
	_hips.position = hp
	_hips.rotation = Vector3(0.06 * fast * w + _hit.x * 0.3, cos(ph) * 0.1 * w + _hit.y * 0.3, -sin(ph) * 0.05 * w + _hit.z * 0.3)
	# Spine and chest counter-rotate, lean into speed and turns, and breathe when idle.
	var breathe := sin(_idle * 1.6) * 0.012
	_spine.rotation = Vector3(_hit.x * 0.3 + 0.03 * fast * w, -_hips.rotation.y * 0.6 + _hit.y * 0.3, -_hips.rotation.z * 0.6)
	_chest.rotation = Vector3(breathe + 0.05 * fast * w + _hit.x * 0.5 - kick * 0.05, -_hips.rotation.y * 0.4 + clampf(_turn_rate * 0.05, -0.2, 0.2) + _hit.y * 0.5, -_hips.rotation.z * 0.5 + _hit.z * 0.6)

	# Blaster: slerp between low carry and shouldered aim at the target, plus recoil.
	var target_w := _aim_point()
	var lt := _chest.to_local(target_w) - AIM_POS
	var yaw := clampf(atan2(lt.x, lt.z), -0.7, 0.7)
	var pitch := clampf(atan2(-lt.y, Vector2(lt.x, lt.z).length()), -0.9, 0.9)
	_aim_dir = _aim_dir.lerp(Vector2(yaw, pitch), 1.0 - exp(-delta * 9.0))
	var q_low := Quaternion.from_euler(LOW_ROT + Vector3(sin(ph * 2.0) * 0.04 * w, 0, 0))
	var q_aim := Quaternion.from_euler(Vector3(_aim_dir.y, _aim_dir.x, 0))
	var q := q_low.slerp(q_aim, raise) * Quaternion(Vector3.RIGHT, -kick * 0.2)
	var gp := LOW_POS.lerp(AIM_POS, raise) + q * Vector3(0, 0, -kick * 0.05)
	gp.y += sin(ph * 2.0) * 0.012 * w * (1.0 - raise)
	_gun.position = gp
	_gun.quaternion = q
	for i in 2:
		_arm(i, _gun.transform * _grips[i], 0.0)

	# Head tracks the target, or scans while patrolling and searching.
	var lh := _chest.to_local(target_w) - Vector3(0, 0.48, 0)
	var head_goal := Vector2(atan2(lh.x, lh.z), atan2(-lh.y, Vector2(lh.x, lh.z).length()))
	if not engaged:
		var scan := 0.7 if state in [S.INVESTIGATE, S.SEARCH] else 0.35
		head_goal.x += sin(_idle * (1.1 if scan > 0.5 else 0.45)) * scan
		head_goal.y += sin(_idle * 0.37) * 0.08
	head_goal = Vector2(clampf(head_goal.x, -0.9, 0.9), clampf(head_goal.y, -0.5, 0.55))
	_look = _look.lerp(head_goal, 1.0 - exp(-delta * 7.0))
	_neck.rotation = Vector3(_look.y * 0.3, _look.x * 0.35, 0)
	_head.rotation = Vector3(_look.y * 0.7 + _nod.x, _look.x * 0.65, _nod.y)

	# Legs: feet follow a stance/swing cycle in body space, IK puts the knees where they go.
	for i in 2:
		var s: float = SIDE[i]
		var phase := fmod(_walk + 0.5 * i, 1.0)
		var z := 0.0
		var lift := 0.0
		var tilt := 0.0
		if phase < 0.5:
			var t := phase / 0.5
			z = lerpf(stride * 0.5, -stride * 0.5, t)
			tilt = -0.22 * (1.0 - smoothstep(0.0, 0.25, t)) + 0.4 * smoothstep(0.7, 1.0, t)
		else:
			var t := (phase - 0.5) / 0.5
			z = lerpf(-stride * 0.5, stride * 0.5, t * t * (3.0 - 2.0 * t))
			lift = sin(t * PI) * (0.06 + 0.03 * _speed)
			tilt = lerpf(0.4, -0.22, smoothstep(0.0, 0.8, t))
		tilt *= w
		var foot := Vector3(s * 0.135, ANKLE + lift * w, 0.02 + z * w)
		foot.y += sin(tilt) * 0.18 if tilt > 0.0 else sin(-tilt) * 0.1
		_leg(i, foot, Basis.from_euler(Vector3(tilt, s * 0.06, 0)))

func _leg(i: int, foot: Vector3, foot_basis: Basis) -> void:
	var s: float = SIDE[i]
	var hip := _hips.transform * Vector3(s * HIP_X, -0.03, 0)
	var pole := _hips.transform.basis * Vector3(s * 0.12, 0, 1)
	var end := _two_bone(_legs[i], _shins[i], hip, foot, pole, THIGH, SHIN)
	_feet[i].transform = Transform3D(foot_basis, end)

## Place one arm so its hand sits at `grip` (chest space). With limp > 0 the hand lets go and
## hangs toward `hang` instead (death).
func _arm(i: int, grip: Transform3D, limp: float, hang := Vector3.ZERO) -> void:
	var s: float = SIDE[i]
	var shoulder := Vector3(s * 0.2, 0.25, -0.01)
	var wrist := (grip * WRIST).lerp(hang, limp)
	var end := _two_bone(_upper[i], _fore[i], shoulder, wrist, Vector3(s * 0.6, -1.0, -0.45), UPPER, FORE)
	if limp <= 0.0:
		_hands[i].transform = grip
		return
	var loose := _fore[i].basis * Basis.from_euler(Vector3(PI * 0.5, 0, 0))
	var hb := grip.basis.slerp(loose, limp)
	_hands[i].transform = Transform3D(hb, end - hb * WRIST)

## Analytic two-bone IK. Places bone a at root and bone b at the middle joint so b's end lands
## on goal (clamped to reach), bending toward pole.
func _two_bone(a: Node3D, b: Node3D, root: Vector3, goal: Vector3, pole: Vector3, l1: float, l2: float) -> Vector3:
	var to := goal - root
	var dist := to.length()
	var u := to / dist if dist > 0.0001 else Vector3.DOWN
	var d := clampf(dist, absf(l1 - l2) + 0.002, l1 + l2 - 0.0005)
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var sin_a := sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
	var v := pole - u * pole.dot(u)
	if v.length_squared() < 1e-6:
		v = u.cross(Vector3.RIGHT)
		if v.length_squared() < 1e-6:
			v = u.cross(Vector3.FORWARD)
	v = v.normalized()
	var h := u.cross(v).normalized()
	var joint := root + (u * cos_a + v * sin_a) * l1
	var end := root + u * d
	a.transform = Transform3D(_bone_basis(joint - root, h), root)
	b.transform = Transform3D(_bone_basis(end - joint, h), joint)
	return end

## Bone frame: -Y along the bone, X on the hinge axis, +Z toward the outside of the bend.
func _bone_basis(dir: Vector3, h: Vector3) -> Basis:
	var dn := dir.normalized()
	return Basis(-h, -dn, h.cross(dn).normalized())

## Collapse: the knees give way, the body folds toward the fall direction, tips over,
## lands with a small bounce and settles. Feet stay planted at first, then slide out.
func _animate_death(delta: float) -> void:
	if _settled or _dead < 0.0:
		return
	_dead += delta
	var t := _dead
	_springs(delta)
	var give := smoothstep(0.04, 0.5, t)
	give *= give
	var tip := clampf((t - 0.3) / 0.55, 0.0, 1.0)
	tip *= tip
	var land := 0.0
	if t > 0.85:
		land = sin((t - 0.85) * 18.0) * exp(-(t - 0.85) * 7.0)
		if not _landed:
			_landed = true
			Fx.burst(global_position + _body.global_transform.basis * (_fall * 0.5) + Vector3.UP * 0.1, Color(0.42, 0.42, 0.44), 16, 1.6, 0.05, 0.6)
			Fx.play("thunk", global_position + Vector3.UP * 0.3, -2.0)
	var axis := Vector3.UP.cross(_fall).normalized()
	var hp := _death_hips + _fall * (0.06 * give + 0.4 * tip)
	hp.y = lerpf(lerpf(_death_hips.y, 0.58, give), 0.21, tip) + absf(land) * 0.025
	_hips.position = hp
	_hips.basis = Basis(axis, 0.22 * give + 1.15 * tip - land * 0.05) * Basis.from_euler(_hit * 0.3)
	_spine.basis = Basis(axis, 0.15 * give - 0.05 * tip) * Basis(Vector3.UP, _twist * give)
	_chest.basis = Basis(axis, 0.32 * give * (1.0 - tip) + 0.1 * tip + land * 0.06) * Basis.from_euler(_hit * 0.5)
	_neck.rotation = _neck.rotation.lerp(Vector3.ZERO, 1.0 - exp(-delta * 6.0))
	_head.basis = Basis(axis, 0.45 * give - 0.2 * tip + land * 0.15) * Basis(Vector3.UP, _twist * 1.6 * tip) * Basis.from_euler(Vector3(_nod.x, 0, _nod.y))
	# Eye sputters out.
	if t < 0.5:
		_eye.material_override = Fx.mat(Color(1.0, 0.12, 0.08) if int(t * 24.0) % 3 != 0 else Color(0.05, 0.05, 0.05), 0.3, 0.0, 4.0 if int(t * 24.0) % 3 != 0 else 0.0)
	else:
		_eye.material_override = Fx.mat(Color(0.05, 0.05, 0.05))
	for i in 2:
		var s: float = SIDE[i]
		var hip := _hips.transform * Vector3(s * HIP_X, -0.03, 0)
		var out := Vector3(hip.x, ANKLE * 0.8, hip.z) - _fall * 0.8
		var planted: Vector3 = _death_feet[i] - _fall * 0.12 * give + Vector3(s * 0.05 * give, 0, 0)
		_leg(i, planted.lerp(out, tip), Basis(axis, 0.5 * tip))
	var limp := smoothstep(0.0, 0.3, t)
	for i in 2:
		var s: float = SIDE[i]
		var sw := _chest.to_global(Vector3(s * 0.2, 0.25, -0.01))
		var hang := sw + Vector3.DOWN * 0.5 + _body.global_transform.basis * Vector3(s * 0.15, 0, 0.05)
		hang.y = maxf(hang.y, global_position.y + 0.05)
		_arm(i, _death_hands[i], limp, _chest.to_local(hang))
	if t > 2.2:
		_settled = true
