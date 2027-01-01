extends CharacterBody3D
## First-person soldier: movement, lean, weapons, grenades, breach charges.

signal died

const ViewModel := preload("res://scripts/viewmodel.gd")

const WEAPONS := [
	{"name": "VK-4 Carbine", "sound": "rifle", "dmg": 24.0, "rate": 0.08, "mag": 30, "reserve": 150, "auto": true, "spread": 0.012, "recoil": 0.011, "reload": 1.9, "long": true, "zoom": 52.0, "pierce": 1},
	{"name": "M9 Hammer", "sound": "heavy", "dmg": 40.0, "rate": 0.14, "mag": 24, "reserve": 96, "auto": true, "spread": 0.01, "recoil": 0.024, "reload": 2.4, "long": true, "zoom": 48.0, "pierce": 2},
	{"name": "Longshot Sniper", "sound": "sniper", "dmg": 150.0, "rate": 1.15, "mag": 5, "reserve": 25, "auto": false, "spread": 0.03, "recoil": 0.07, "reload": 2.8, "long": true, "zoom": 18.0, "pierce": 3},
	{"name": "Sidearm", "sound": "pistol", "dmg": 34.0, "rate": 0.17, "mag": 15, "reserve": 75, "auto": false, "spread": 0.014, "recoil": 0.018, "reload": 1.2, "long": false, "zoom": 60.0, "pierce": 1},
]

var camera: Camera3D
var view: Node3D
var health := 100.0
var armor := 0.0
var notice := ""   # short message on screen, e.g. what a med kit gave
var notice_time := 0.0
var weapon := 0
var ammo: Array[int] = []
var reserve: Array[int] = []
var grenades := 3
var charges := 3
var planted: Array = []
var cooldown := 0.0
var reloading := 0.0
var lean := 0.0
var ads := 0.0
var crouch := 0.0
var blocked := false
var alive := true
var hurt := 0.0
var hit_marker := 0.0
var kill_marker := 0.0
const THREAT_TIME := 1.4
var threats: Array = []  # [world position, seconds left] of whatever hit us lately
var wait_for_release := false
var slide := 0.0
var _slide_queued := false
var _slide_dir := Vector3.ZERO
var _was_crouch := false
var _crouched := false   # Ctrl toggles this; a slide does not
var _was_sprinting := false
var _rmb := false
var _ctrl_fire := false
var menu_open := false   # main.gd: the Esc / Start menu is up (online it does not pause the game)
var _sprint_latch := false   # L3 sprint stays on while the stick is pushed forward
var _long_gun := 0   # what the pad's sidearm button goes back to

const SLIDE_TIME := 0.8
const SIDEARM := 3

## macOS reports Control + left click as a right click, which would break crouch-shooting.
func _input(event: InputEvent) -> void:
	if OS.get_name() == "macOS" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		mac_click(event.pressed, event.ctrl_pressed)

func mac_click(pressed: bool, ctrl: bool) -> void:
	if pressed and ctrl:
		_ctrl_fire = true
		if not _rmb:
			Input.action_release("aim")
		Input.action_press("fire")
	elif not pressed and _ctrl_fire:
		_ctrl_fire = false
		Input.action_release("fire")
		if _rmb:
			Input.action_press("aim")
	else:
		_rmb = pressed

func start_slide() -> void:
	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() < 2.0:
		return
	slide = SLIDE_TIME
	_slide_dir = flat.normalized()
	Fx.play("step", global_position, 2.0)
	Fx.make_noise(global_position, 16.0, "step")
var pitch := 0.0
var _step := 0.0
var _collider: CollisionShape3D
var _capsule: CapsuleShape3D

func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1 | 4 | 8   # 8: the fence round the map, which only players feel
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.3
	_capsule.height = 1.75
	_collider = CollisionShape3D.new()
	_collider.shape = _capsule
	_collider.position.y = 0.875
	add_child(_collider)
	camera = Camera3D.new()
	camera.position.y = 1.6
	camera.fov = 75.0
	camera.near = 0.03
	add_child(camera)
	camera.make_current()
	view = ViewModel.new()
	camera.add_child(view)
	for w in WEAPONS:
		ammo.append(w.mag)
		reserve.append(w.reserve)
	view.show_weapon(weapon)

func eye() -> Vector3:
	return camera.global_position

func look(relative: Vector2) -> void:
	var s: float = 0.0022 * Settings.get_value("sensitivity") * (1.0 - ads * (1.0 - WEAPONS[weapon].zoom / 75.0))
	s *= lerpf(1.0, Settings.get_value("ads_sensitivity"), ads)
	rotation.y -= relative.x * s
	pitch = clampf(pitch - relative.y * s * (-1.0 if Settings.get_value("invert_y") else 1.0), -1.5, 1.5)
	view.sway += relative

## The right stick: a turn rate, so the same tilt turns as far at 30 or 144 frames a second.
## Slower while aiming in the same way as the mouse. No aim assist.
func pad_look(stick: Vector2, delta: float) -> void:
	var v: Vector2 = Pad.shape(stick)
	if v == Vector2.ZERO:
		return
	var s: float = Pad.LOOK_TURN * Settings.get_value("pad_sensitivity") * (1.0 - ads * (1.0 - WEAPONS[weapon].zoom / 75.0))
	s *= lerpf(1.0, Settings.get_value("pad_ads_sensitivity"), ads)
	var turn := Vector2(v.x, v.y * Pad.LOOK_PITCH) * s * delta
	rotation.y -= turn.x
	pitch = clampf(pitch - turn.y * (-1.0 if Settings.get_value("pad_invert_y") else 1.0), -1.5, 1.5)
	camera.rotation.x = pitch
	view.sway += turn / 0.0022   # the gun swings as it would for the same mouse turn

## A pad player's soldier stands still while the online menu is open (the menu uses the same
## stick and buttons). Keyboard and mouse behave as they always have.
func frozen() -> bool:
	return menu_open and Pad.using_pad

func _process(delta: float) -> void:
	if not alive or frozen() or not InputMap.has_action("look_left"):   # bindings come with main.gd
		return
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down", 0.0)
	if stick != Vector2.ZERO:
		pad_look(stick, delta)

## After a menu closes: a button still held from it (B to go back) must not toggle crouch.
func mute_edges() -> void:
	_was_crouch = Input.is_action_pressed("crouch")

func _unhandled_input(event: InputEvent) -> void:
	if not alive or frozen():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(event.relative)
	for i in 4:
		if event.is_action_pressed("weapon%d" % (i + 1)):
			switch_to(i)
	if event.is_action_pressed("next_weapon"):
		switch_to((weapon + 1) % WEAPONS.size())
	# Pad: D-pad up draws the sidearm, and again goes back to the long gun.
	if event.is_action_pressed("sidearm_pad"):
		switch_to(_long_gun if weapon == SIDEARM else SIDEARM)
	if event.is_action_pressed("reload"):
		start_reload()
	if event.is_action_pressed("grenade"):
		throw_grenade()
	if event.is_action_pressed("charge"):
		use_charge()

func switch_to(i: int) -> void:
	if i == weapon:
		return
	if weapon != SIDEARM:
		_long_gun = weapon
	weapon = i
	reloading = 0.0
	cooldown = 0.35
	view.show_weapon(i)

func start_reload() -> void:
	var w: Dictionary = WEAPONS[weapon]
	if reloading > 0.0 or ammo[weapon] >= w.mag or reserve[weapon] <= 0:
		return
	reloading = w.reload
	view.reload(w.reload)
	Fx.play("click")

func _physics_process(delta: float) -> void:
	hurt = maxf(0.0, hurt - delta)
	notice_time = maxf(0.0, notice_time - delta)
	hit_marker = maxf(0.0, hit_marker - delta)
	kill_marker = maxf(0.0, kill_marker - delta)
	for t in threats:
		t[1] -= delta
	threats = threats.filter(func(t): return t[1] > 0.0)
	cooldown = maxf(0.0, cooldown - delta)
	if not alive:
		camera.position.y = move_toward(camera.position.y, 0.35, delta * 2.0)
		camera.rotation.z = move_toward(camera.rotation.z, 0.7, delta * 1.5)
		return
	var w: Dictionary = WEAPONS[weapon]
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			var take := mini(w.mag - ammo[weapon], reserve[weapon])
			ammo[weapon] += take
			reserve[weapon] -= take
			Fx.play("click")
	var still := frozen()
	# Keys give full strength in every direction; the left stick anything in between, past its
	# round deadzone. Diagonals on keys come out at length 1 as before.
	var input := Vector2.ZERO if still else Input.get_vector("left", "right", "forward", "back", Pad.deadzone())
	var held := Input.is_action_pressed("crouch")
	var crouch_pressed := held and not _was_crouch and not still
	_was_crouch = held
	# Slide: crouch while sprinting, or crouch in the air to slide as you land.
	if crouch_pressed:
		if not is_on_floor():
			_slide_queued = true
			_crouched = false
		elif _was_sprinting:
			start_slide()
			_crouched = slide <= 0.0   # too slow to slide: just crouch
		else:
			_crouched = not _crouched
	if _slide_queued and is_on_floor():
		_slide_queued = false
		start_slide()
		_crouched = slide <= 0.0
	# Sprinting or jumping stands you up.
	var stood := false
	var tap_pad_sprint := not still and Input.is_action_just_pressed("sprint_pad")
	var tap_jump := not still and Input.is_action_just_pressed("jump")
	if _crouched and (Input.is_action_just_pressed("sprint") or tap_pad_sprint or tap_jump) and not still:
		_crouched = false
		stood = tap_jump
	if tap_pad_sprint:
		_sprint_latch = true
	var crouching := _crouched
	slide = maxf(0.0, slide - delta)
	var low := crouching or slide > 0.0
	crouch = move_toward(crouch, 1.0 if low else 0.0, delta * (9.0 if slide > 0.0 else 5.0))
	_capsule.height = lerpf(1.75, 1.15, crouch)
	_collider.position.y = _capsule.height * 0.5
	var aiming := Input.is_action_pressed("aim") and reloading <= 0.0 and not blocked and not still
	ads = move_toward(ads, 1.0 if aiming else 0.0, delta * 6.0)
	# The pad's sprint ends when the stick stops pushing forward, or on aiming or crouching.
	if input.y > -0.3 or low or aiming:
		_sprint_latch = false
	var sprinting := (Input.is_action_pressed("sprint") or _sprint_latch) and input.y < 0 and not low and not aiming and not still
	_was_sprinting = sprinting or (_was_sprinting and crouch_pressed)
	var speed := 5.6 if sprinting else 3.6
	if crouching:
		speed = 1.8
	if aiming:
		speed *= 0.6
	# Half a stick walks at half speed. Keys always give length 1 (get_vector caps diagonals).
	var wish := (global_transform.basis * Vector3(input.x, 0, input.y)).limit_length(1.0) * speed
	# A queued slide keeps the jump's momentum until landing.
	if not _slide_queued:
		velocity.x = move_toward(velocity.x, wish.x, delta * 30.0)
		velocity.z = move_toward(velocity.z, wish.z, delta * 30.0)
	if slide > 0.0:
		var push := lerpf(3.0, 8.8, slide / SLIDE_TIME)
		velocity.x = _slide_dir.x * push
		velocity.z = _slide_dir.z * push
	velocity.y = velocity.y - 14.0 * delta if not is_on_floor() else 0.0
	if tap_jump and not stood and is_on_floor() and (not crouching or slide > 0.0):
		slide = 0.0
		velocity.y = 4.6
	move_and_slide()
	var flat := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and flat > 0.5 and slide <= 0.0:
		_step += flat * delta
		if _step > 1.5:
			_step = 0.0
			# Crouch-walking is nearly silent, sprinting carries.
			var loud := 2.5 if crouching else (16.0 if sprinting else 8.0)
			Fx.play("step", global_position, -18.0 if crouching else (-2.0 if sprinting else -9.0))
			Fx.make_noise(global_position, loud, "step")
	# Lean, stopped short of walls (checked every frame, so turning into one pulls you back).
	lean = move_toward(lean, 0.0 if still else Input.get_axis("lean_left", "lean_right"), delta * 5.0)
	if absf(lean) > 0.001:
		var from := global_position + Vector3.UP * lerpf(1.6, 1.05, crouch)
		var side := signf(lean)
		var q := PhysicsRayQueryParameters3D.create(from, from + global_transform.basis.x * side * 0.75, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit:
			lean = side * minf(absf(lean), maxf(0.0, (from.distance_to(hit.position) - 0.2) / 0.55))
	camera.position = Vector3(lean * 0.55, lerpf(1.6, 1.05, crouch), 0)
	camera.rotation = Vector3(pitch, 0, -lean * 0.2 + 0.06 * minf(1.0, slide * 4.0))
	var fov: float = Settings.get_value("fov")
	camera.fov = lerpf(fov + 7.0 if sprinting else fov, w.zoom, ads)
	# Long guns cannot be raised against a wall. The sidearm can, which is what it is for.
	var reach := 0.85 if w.long else 0.3
	var mq := PhysicsRayQueryParameters3D.create(eye(), eye() - camera.global_transform.basis.z * reach, 1)
	blocked = not get_world_3d().direct_space_state.intersect_ray(mq).is_empty()
	view.ads = ads
	view.blocked = blocked
	view.speed = flat
	view.sprinting = sprinting
	view.scoped = weapon == 2 and ads > 0.85
	if wait_for_release:
		wait_for_release = Input.is_action_pressed("fire")
		return
	var trigger := Input.is_action_pressed("fire") if w.auto else Input.is_action_just_pressed("fire")
	# The mouse fires only once captured (the click that captures it must not shoot); a pad
	# fires whenever the game has it, which is also how a headless test drives it.
	if trigger and not still and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Pad.using_pad):
		fire()

func fire() -> bool:
	var w: Dictionary = WEAPONS[weapon]
	if not alive or cooldown > 0.0 or reloading > 0.0 or blocked:
		return false
	if ammo[weapon] <= 0:
		start_reload()
		return false
	ammo[weapon] -= 1
	cooldown = w.rate
	var spread: float = w.spread * lerpf(1.0, 0.08, ads) * (1.0 + Vector2(velocity.x, velocity.z).length() * 0.25)
	var basis := camera.global_transform.basis
	var dir := (-basis.z + basis.x * randf_range(-spread, spread) + basis.y * randf_range(-spread, spread)).normalized()
	_trace(eye(), dir, w.dmg, w.pierce)
	Fx.play(w.sound, null, -6.0)
	Fx.make_noise(global_position, 34.0, "shot")
	view.kick(w.recoil)
	Fx.flash(view.muzzle(), Color(1.0, 0.7, 0.35), 2.5, 5.0, 0.07)
	pitch = clampf(pitch + w.recoil * (1.0 - ads * 0.35), -1.5, 1.5)
	rotation.y += randf_range(-w.recoil, w.recoil) * 0.35
	return true

func _trace(from: Vector3, dir: Vector3, damage: float, pierce: int) -> void:
	var space := get_world_3d().direct_space_state
	var start := from
	var exclude: Array[RID] = [get_rid()]
	var end := from + dir * 60.0
	for n in pierce + 1:
		var q := PhysicsRayQueryParameters3D.create(start, from + dir * 60.0, 1 | 4, exclude)
		var hit := space.intersect_ray(q)
		if not hit:
			break
		end = hit.position
		var c: Object = hit.collider
		if c.is_in_group("droids"):
			c.take_hit(damage, hit.position, dir)
			hit_marker = 0.15
			if "health" in c and c.health <= 0.0:
				confirm_kill()
			break
		if c.is_in_group("walls") and c.kind == "drywall":
			c.damage(hit.position + dir * 0.08, 0.13)
			Fx.burst(hit.position, Color(0.8, 0.76, 0.68), 10, 2.2, 0.035)
			Fx.play("thunk", hit.position, -4.0)
			# The impact makes its own noise, so shooting a far wall can pull droids away.
			Fx.make_noise(hit.position, 14.0, "impact")
			damage *= 0.7
			start = hit.position + dir * 0.25
			continue
		Fx.burst(hit.position, Color(1.0, 0.75, 0.3), 6, 3.0, 0.02, 0.25)
		Fx.make_noise(hit.position, 14.0, "impact")
		break
	Fx.tracer(view.muzzle(), end, Color(1.0, 0.85, 0.5))
	Net.fired(WEAPONS[weapon].sound, from + dir * 0.6 - Vector3.UP * 0.15, end)

func throw_grenade() -> void:
	if grenades <= 0 or not alive:
		return
	grenades -= 1
	var g := preload("res://scripts/grenade.gd").new()
	g.process_mode = Node.PROCESS_MODE_PAUSABLE
	get_parent().add_child(g)
	g.global_position = eye() - camera.global_transform.basis.z * 0.35
	g.linear_velocity = -camera.global_transform.basis.z * 11.0 + Vector3.UP * 2.0
	Net.grenade(g.global_position, g.linear_velocity)
	view.throw()

## F sticks a charge on the wall; F again blows it.
func use_charge() -> void:
	if planted.is_empty():
		plant_charge()
	else:
		detonate()

## What a charge would stick to right now: "" for nothing in reach, else the wall's kind.
func wall_in_reach() -> String:
	var q := PhysicsRayQueryParameters3D.create(eye(), eye() - camera.global_transform.basis.z * 2.2, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.collider.kind if hit and hit.collider.is_in_group("walls") else ""

func plant_charge() -> bool:
	if charges <= 0 or not alive:
		return false
	var q := PhysicsRayQueryParameters3D.create(eye(), eye() - camera.global_transform.basis.z * 2.2, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit or not hit.collider.is_in_group("walls"):
		return false
	charges -= 1
	var node := Node3D.new()
	get_parent().add_child(node)
	node.global_position = hit.position + hit.normal * 0.03
	node.look_at(node.global_position + hit.normal, Vector3.UP)
	Fx.box(node, Vector3(0.34, 0.46, 0.06), Vector3.ZERO, Fx.mat(Color(0.18, 0.2, 0.16), 0.5, 0.4))
	Fx.box(node, Vector3(0.06, 0.06, 0.03), Vector3(0, 0.15, -0.04), Fx.mat(Color(1, 0.1, 0.05), 0.4, 0.0, 4.0))
	planted.append({"node": node, "wall": hit.collider, "pos": hit.position})
	Fx.play("click")
	Fx.make_noise(hit.position, 5.0, "plant")
	view.throw()
	return true

func detonate() -> void:
	for c in planted:
		c.wall.breach(c.pos)
		preload("res://scripts/grenade.gd").explode(get_parent(), c.node.global_position, 2.4, 90.0, false)
		Net.charge_blew(c.node.global_position)
		c.node.queue_free()
	planted.clear()

## Back on your feet with full kit, for online rounds.
func respawn(at: Vector3, yaw: float) -> void:
	threats.clear()
	health = 100.0
	armor = 0.0
	alive = true
	view.visible = true
	position = at
	velocity = Vector3.ZERO
	rotation.y = yaw
	pitch = 0.0
	camera.rotation = Vector3.ZERO
	reloading = 0.0
	cooldown = 0.3
	slide = 0.0
	_crouched = false
	_slide_queued = false
	hurt = 0.0
	grenades = 3
	charges = 3
	for i in WEAPONS.size():
		ammo[i] = WEAPONS[i].mag
		reserve[i] = WEAPONS[i].reserve
	view.show_weapon(weapon)

## Something we shot or blew up is down: say so without making the player look for it.
func confirm_kill() -> void:
	kill_marker = 0.6
	Fx.play("confirm", null, -6.0)

## Remember where a hit came from, so the screen can point that way.
func hit_from(pos: Vector3) -> void:
	for t in threats:
		if t[0].distance_to(pos) < 2.0:
			t[0] = pos
			t[1] = THREAT_TIME
			return
	threats.append([pos, THREAT_TIME])
	if threats.size() > 4:
		threats.pop_front()

## Bearing of a threat from where we face: 0 ahead, positive to the right.
func bearing(pos: Vector3) -> float:
	var local := (pos - global_position).rotated(Vector3.UP, -rotation.y)
	return atan2(local.x, -local.z)

func take_damage(amount: float) -> void:
	if not alive:
		return
	var soaked := minf(armor, amount * 0.6)
	armor -= soaked
	health -= amount - soaked
	hurt = 0.4
	if health <= 0.0:
		health = 0.0
		alive = false
		view.visible = false
		died.emit()

func collect(kind: String) -> bool:
	if not alive:
		return false   # a body lying on a kit leaves it for the living
	match kind:
		"stim":
			if health >= 100.0:
				return false
			health = minf(100.0, health + 45.0)
		"heal":
			if health >= 100.0:
				return false
			var gained := minf(100.0 - health, randi_range(20, 100))
			health += gained
			notice = "MED KIT  +%d HEALTH" % int(round(gained))
			notice_time = 2.0
		"armor":
			if armor >= 75.0:
				return false
			armor = 75.0
		"ammo":
			for i in WEAPONS.size():
				reserve[i] = WEAPONS[i].reserve
			grenades = 3
			charges = 3
	Fx.play("pickup")
	return true
