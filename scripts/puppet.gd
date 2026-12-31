extends "res://scripts/droid.gd"
## A battle droid in a co-op game, on a joining player's machine: the host runs its mind,
## this copy shows where it is and passes our hits back.

var index := 0
var _goal := Vector3.ZERO
var _goal_yaw := 0.0
var _hit_by_us := -10.0  # when we last landed a hit on it

func _ready() -> void:
	squad = preload("res://scripts/avatar.gd").NoSquad.new()
	super()
	Fx.noise.disconnect(_on_noise)
	_goal = global_position
	_goal_yaw = atan2(facing.x, facing.z)

func sync_to(pos: Vector3, yaw: float, new_state: int, seeing: bool) -> void:
	_goal = pos
	_goal_yaw = yaw
	if new_state != state:
		set_state(new_state as S)
	sees = seeing
	awareness = 1.0 if seeing else 0.0

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		_animate_death(delta)
		return
	var from := global_position
	global_position = from.lerp(_goal, 1.0 - exp(-delta * 14.0))
	velocity = (global_position - from) / delta
	var turn := clampf(angle_difference(atan2(facing.x, facing.z), _goal_yaw), -delta * 10.0, delta * 10.0)
	facing = facing.rotated(Vector3.UP, turn)
	_turn_rate = turn / delta
	_body.rotation.y = atan2(facing.x, facing.z)
	_animate(delta)

func take_hit(damage: float, point: Vector3, dir: Vector3) -> void:
	if health <= 0.0:
		return
	_react(damage, point, dir, point.y - global_position.y > 1.55)
	Fx.burst(point, Color(1.0, 0.75, 0.25), 14, 3.5, 0.025, 0.35)
	Net.droid_hit(index, damage, point, dir)
	_hit_by_us = Fx.clock

func fall(dir: Vector3) -> void:
	if health > 0.0:
		health = 0.0
		_die(dir)
		# The host decides when it falls; if we had just hit it, that was our kill.
		if Fx.clock - _hit_by_us < 0.8 and player.has_method("confirm_kill"):
			player.confirm_kill()
