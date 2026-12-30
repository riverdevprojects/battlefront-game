extends SceneTree
## Renders the first-person model alone over a backdrop, for checking it without the level.
## godot --path . -s tests/vmshot.gd -- <out-prefix> [shot,shot]

const ViewModel := preload("res://scripts/viewmodel.gd")
var view: Node3D
var frame := 0
var out := "/tmp/vm"
var shots := [["hip", 0, 0.0, 0.0], ["ads", 0, 1.0, 0.0], ["reload", 0, 0.0, 0.55], ["side", 0, 0.0, 0.0], ["near", 0, 0.0, 0.0], ["lhand", 0, 0.0, 0.0], ["rhand", 0, 0.0, 0.0], ["g1", 1, 0.0, 0.0], ["g2", 2, 0.0, 0.0], ["g3", 3, 0.0, 0.0]]
var n := 0
var cam: Camera3D

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	if args.size() > 1:   # only the named shots, comma separated
		shots = shots.filter(func(s): return args[1].split(",").has(s[0]))
	root.size = Vector2i(1280, 720)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.16, 0.2, 0.25)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.45, 0.55, 0.7)
	env.environment.ambient_light_energy = 0.7
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	sun.light_energy = 0.8
	root.add_child(sun)
	cam = Camera3D.new()
	cam.fov = 75.0
	cam.near = 0.02
	root.add_child(cam)
	cam.make_current()
	view = ViewModel.new()
	root.add_child(view)

func _process(_d: float) -> bool:
	if n >= shots.size():
		return true
	var s: Array = shots[n]
	if frame == 0:
		view.show_weapon(s[1])
		view.ads = s[2]
		if s[3] > 0.0:
			view.reload(2.0)
		cam.fov = 55.0 if s[2] > 0.0 else 75.0
		if s[0] == "side":
			cam.position = Vector3(-0.55, -0.02, -0.25)
			cam.rotation = Vector3(0, -PI * 0.5, 0)
			cam.fov = 60.0
		if s[0] == "near":
			cam.position = Vector3(-0.22, 0.02, -0.3)
			cam.look_at(Vector3(0.17, -0.18, -0.42))
			cam.fov = 55.0
		if s[0] == "lhand":
			cam.position = Vector3(-0.1, -0.06, -0.55)
			cam.look_at(Vector3(0.17, -0.15, -0.62))
			cam.fov = 50.0
		if s[0] == "rhand":
			cam.position = Vector3(0.46, -0.14, -0.25)
			cam.look_at(Vector3(0.17, -0.22, -0.27))
			cam.fov = 50.0
	frame += 1
	if s[3] > 0.0:
		view._reload = view._reload_len * (1.0 - s[3])
		view._draw = 0.0
	if frame > 40:
		root.get_texture().get_image().save_png("%s-%s.png" % [out, s[0]])
		frame = 0
		n += 1
		view._reload = 0.0
	return false
