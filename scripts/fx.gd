extends Node
## Autoload: procedural sound, particles, tracers, materials and the noise bus.

signal noise(pos: Vector3, loudness: float, kind: String)

var clock := 0.0
var mask_until := 0.0
var mask_pos := Vector3.ZERO
var _sounds := {}
var _mats := {}
var world: Node3D

func _ready() -> void:
	_sounds["rifle"] = _synth(0.18, func(t, n): return n * exp(-t * 28.0) + sin(TAU * 110.0 * t) * exp(-t * 20.0))
	_sounds["heavy"] = _synth(0.28, func(t, n): return n * exp(-t * 18.0) + sin(TAU * 70.0 * t) * exp(-t * 12.0))
	_sounds["sniper"] = _synth(0.7, func(t, n): return n * exp(-t * 9.0) + sin(TAU * 55.0 * t) * exp(-t * 6.0))
	_sounds["pistol"] = _synth(0.14, func(t, n): return n * exp(-t * 40.0) + sin(TAU * 180.0 * t) * exp(-t * 30.0))
	_sounds["blaster"] = _synth(0.22, func(t, _n): return sin(TAU * (900.0 - 2600.0 * t) * t) * exp(-t * 14.0))
	_sounds["boom"] = _synth(1.4, func(t, n): return n * exp(-t * 3.5) * 0.7 + sin(TAU * (60.0 - 20.0 * t) * t) * exp(-t * 2.5))
	_sounds["step"] = _synth(0.09, func(t, n): return n * exp(-t * 60.0) * 0.5 + sin(TAU * 90.0 * t) * exp(-t * 45.0) * 0.5)
	_sounds["click"] = _synth(0.05, func(t, n): return n * exp(-t * 120.0))
	_sounds["thunk"] = _synth(0.12, func(t, n): return sin(TAU * 140.0 * t) * exp(-t * 35.0) + n * exp(-t * 80.0) * 0.4)
	_sounds["chirp"] = _synth(0.25, func(t, _n): return sin(TAU * (500.0 + 500.0 * sin(t * 50.0)) * t) * exp(-t * 8.0) * 0.6)
	_sounds["confirm"] = _synth(0.16, func(t, _n): return sin(TAU * (1250.0 if t < 0.07 else 1850.0) * t) * exp(-fmod(t, 0.07) * 45.0) * 0.6)
	_sounds["pickup"] = _synth(0.3, func(t, _n): return sin(TAU * (600.0 + 900.0 * t) * t) * exp(-t * 7.0))

func _synth(length: float, f: Callable) -> AudioStreamWAV:
	var rate := 22050
	var n := int(length * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var low := 0.0
	for i in n:
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.6)
		var v: float = clampf(f.call(float(i) / rate, low), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 26000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w

func rain_loop() -> AudioStreamWAV:
	var w := _synth(2.0, func(_t, n): return n * 0.35)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = int(2.0 * 22050)
	return w

func play(name: String, pos: Variant = null, db := 0.0) -> void:
	if not is_instance_valid(world):
		return
	var p: Node
	if pos == null:
		p = AudioStreamPlayer.new()
	else:
		p = AudioStreamPlayer3D.new()
		p.unit_size = 8.0
	p.stream = _sounds[name]
	p.volume_db = db
	p.pitch_scale = randf_range(0.94, 1.06)
	world.add_child(p)
	if pos != null:
		p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()

## Every sound droids can react to goes through here. Explosions mask quieter sounds.
func make_noise(pos: Vector3, loudness: float, kind: String) -> bool:
	if kind == "boom":
		mask_until = clock + 2.2
		mask_pos = pos
	elif clock < mask_until and loudness < 30.0:
		return false
	Net.heard(pos, loudness, kind)
	noise.emit(pos, loudness, kind)
	return true

func masked() -> bool:
	return clock < mask_until

func _process(delta: float) -> void:
	clock += delta

func mat(color: Color, rough := 0.8, metal := 0.0, emit := 0.0, grain := 0.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s" % [color.to_html(), rough, metal, emit, grain]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if grain > 0.0:
		var noise_src := FastNoiseLite.new()
		noise_src.frequency = 0.04
		var tex := NoiseTexture2D.new()
		tex.noise = noise_src
		tex.seamless = true
		var g := Gradient.new()
		g.set_color(0, Color(1.0 - grain, 1.0 - grain, 1.0 - grain))
		g.set_color(1, Color.WHITE)
		tex.color_ramp = g
		m.albedo_texture = tex
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3(0.5, 0.5, 0.5)
	_mats[key] = m
	return m

## Photo-scanned surface, mapped in world space so it stays seamless across wall cells.
func pbr(name: String, tint := Color.WHITE, scale := 0.5, rough := 1.0, metal := 0.0) -> StandardMaterial3D:
	var key := "pbr|%s|%s|%s|%s|%s" % [name, tint.to_html(), scale, rough, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/textures/%s_color.jpg" % name)
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load("res://assets/textures/%s_normal.jpg" % name)
	m.normal_scale = 1.3
	m.roughness_texture = load("res://assets/textures/%s_rough.jpg" % name)
	m.roughness = rough
	m.metallic = metal
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m

func box(parent: Node, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi

## A bolt from a to b. Defaults are every gun's: a 2.5 m streak at 140 m/s, gone within 0.2 s.
func tracer(a: Vector3, b: Vector3, color: Color, length := 2.5, width := 0.015, speed := 140.0) -> void:
	if not is_instance_valid(world) or a.distance_to(b) < 0.6:
		return
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = Vector3(width, width, minf(a.distance_to(b), length))
	mi.mesh = m
	mi.material_override = mat(color, 0.5, 0.0, 4.0)
	world.add_child(mi)
	var dir := (b - a).normalized()
	var half: float = m.size.z * 0.5
	mi.global_position = a + dir * half
	mi.look_at(mi.global_position + dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	var tw := mi.create_tween()
	tw.tween_property(mi, "global_position", b - dir * half, clampf(a.distance_to(b) / speed, 0.02, 28.0 / speed))
	tw.tween_callback(mi.queue_free)

const DROID_BOLT := Color(1.0, 0.2, 0.12)  # same material as the warm-up's, so no first-shot hitch
const SNIPER_TRACER := {"length": 7.0, "width": 0.04, "speed": 70.0}

## One droid shot as everyone sees and hears it: the host (Droid._shoot) and every joining
## player (Net._droid_fired) both draw it here. A sniper's is a loud crack and a long, thick,
## slower streak; every other droid fires the stock blaster bolt.
func droid_shot(from: Vector3, to: Vector3, sniper: bool) -> void:
	if sniper:
		tracer(from, to, DROID_BOLT, SNIPER_TRACER.length, SNIPER_TRACER.width, SNIPER_TRACER.speed)
		play("sniper", from, 0.0)
		flash(from, Color(1.0, 0.2, 0.1), 3.0, 5.0, 0.12)
	else:
		tracer(from, to, DROID_BOLT)
		play("blaster", from, -3.0)
		flash(from, Color(1.0, 0.2, 0.1), 1.5, 3.0, 0.08)

func burst(pos: Vector3, color: Color, count: int, speed: float, size := 0.05, life := 0.5) -> void:
	if not is_instance_valid(world):
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = count
	p.lifetime = life
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.3
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -7, 0)
	var m := BoxMesh.new()
	m.size = Vector3.ONE * size
	m.material = mat(color, 0.9)
	p.mesh = m
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.3
	world.add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)

func flash(pos: Vector3, color: Color, energy: float, reach: float, life: float) -> void:
	if not is_instance_valid(world):
		return
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	world.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, life)
	tw.tween_callback(l.queue_free)
