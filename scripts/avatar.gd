extends "res://scripts/droid.gd"
## Another player in an online match: the droid body in team colours, moved by the network.

class NoSquad:
	func has_contact() -> bool:
		return false

	func fallen(_who, _dir) -> void:
		pass

	func crowd() -> bool:
		return false

var peer := 0
var team := 0
var friend := false
# What the droids need to know about a player they are fighting (co-op, host only).
var crouch := 0.0
var lean := 0.0
var reloading := 0.0
var alive: bool:
	get: return health > 0.0
var _goal := Vector3.ZERO
var _goal_yaw := 0.0
var _placed := false

func _ready() -> void:
	squad = NoSquad.new()
	super()
	Fx.noise.disconnect(_on_noise)
	var colour: Color = Net.COLOURS[team]
	_set_eye(colour)
	# A glowing band on chest and back says which side this is.
	for z in [0.17, -0.17]:
		Fx.box(_chest, Vector3(0.22, 0.06, 0.02), Vector3(0, 0.17, z), Fx.mat(colour, 0.4, 0.0, 2.0))
	if friend:
		var tag := Label3D.new()
		tag.text = Net.players[peer].name
		tag.position.y = 2.1
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.pixel_size = 0.004
		tag.modulate = colour
		tag.no_depth_test = true
		add_child(tag)

func eye() -> Vector3:
	return global_position + Vector3.UP * lerpf(1.6, 1.05, crouch)

## A droid's shot or grenade hit them: their own machine takes the health off.
func take_damage(amount: float) -> void:
	Net.droid_hurt(peer, amount)

func move_to(pos: Vector3, yaw: float, crouching: float) -> void:
	crouch = crouching
	_goal = pos
	_goal_yaw = yaw
	_body.scale.y = lerpf(1.0, 0.7, crouching)
	if not _placed:
		_placed = true
		global_position = pos

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		_animate_death(delta)
		return
	var from := global_position
	if _placed:
		global_position = from.lerp(_goal, 1.0 - exp(-delta * 18.0))
	velocity = (global_position - from) / delta
	var want := Vector3(-sin(_goal_yaw), 0, -cos(_goal_yaw))
	var turn := facing.signed_angle_to(want, Vector3.UP)
	turn = clampf(turn, -delta * 14.0, delta * 14.0)
	facing = facing.rotated(Vector3.UP, turn)
	_turn_rate = turn / delta
	_body.rotation.y = atan2(facing.x, facing.z)
	state = S.ENGAGE  # weapon up
	_animate(delta)

func take_hit(damage: float, point: Vector3, dir: Vector3) -> void:
	if health <= 0.0:
		return
	var headshot: bool = point.y - global_position.y > 1.55 * _body.scale.y
	_react(damage, point, dir, headshot)
	Fx.burst(point, Color(1.0, 0.75, 0.25), 10, 3.0, 0.025, 0.3)
	Net.hit(peer, damage * (2.0 if headshot else 1.0))

func fall() -> void:
	health = 0.0
	_body.scale.y = 1.0
	_die(global_transform.basis * -facing)
