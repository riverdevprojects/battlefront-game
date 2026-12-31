extends SceneTree
## Art review: the four Tehran specialists side by side, numbered, at one scale, standing at rest
## on plain ground under fixed studio light. Real Godot renders; needs a display (not --headless).
##
##   godot --path . -s tests/role_lineup.gd -- /tmp/lineup.png [front,side,back,silhouette,bare]
##
## The first argument is where the front view goes. Other views are saved next to it as
## <name>-<view>.png. Default: all five.
##   front       lit, facing the camera
##   side        lit, all four facing right (screen +x)
##   back        lit, backs to the camera
##   silhouette  black on white, front, rifles in hand; grey line = 1.8 m hit capsule top
##   bare        the silhouette with the rifles hidden: body outline alone
## Orthographic camera, so heights and widths compare directly. Fixed seed and a zero idle clock,
## so the same build gives the same frames. SHOTS_LIGHT=1 turns off MSAA for software renderers.

var Droid: GDScript   # loaded once autoloads exist; droid.gd needs them to compile
var LINEUP: Array
const VIEWS := ["front", "side", "back", "silhouette", "bare"]
const SPACING := 1.25
const SIZE := Vector2i(1600, 900)

var droids: Array = []
var labels: Array[Label3D] = []
var ground: MeshInstance3D
var marker: Node3D
var env: Environment
var cam: Camera3D
var black: StandardMaterial3D
var lit := {}   # mesh -> [material_override, cast_shadow] while the outline views are up

func _initialize() -> void:
	_run()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].ends_with(".png"):
		printerr("usage: godot --path . -s tests/role_lineup.gd -- <out.png> [%s]" % ",".join(VIEWS))
		quit(2)
		return
	var out: String = args[0]
	var want: Array = Array(args[1].split(",")) if args.size() > 1 else VIEWS
	for v in want:
		if v not in VIEWS:
			printerr("unknown view %s (have %s)" % [v, ",".join(VIEWS)])
			quit(2)
			return
	if DisplayServer.get_name() == "headless":
		printerr("role_lineup needs a display to render (run without --headless, or under xvfb-run)")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	await process_frame
	Droid = load("res://scripts/droid.gd")
	LINEUP = [[Droid.Role.SNIPER, "1  SNIPER"], [Droid.Role.HEAVY, "2  HEAVY"], [Droid.Role.LIGHT, "3  LIGHT"], [Droid.Role.BOMBER, "4  BOMBER"]]
	seed(1238)
	root.size = SIZE
	_stage()
	await process_frame
	for i in LINEUP.size():
		var d = Droid.new()
		d.role = LINEUP[i][0]
		d.process_mode = Node.PROCESS_MODE_DISABLED   # no mind, no walking: a rest pose
		d.position = Vector3((i - 1.5) * SPACING, 0, 0)
		root.add_child(d)
		droids.append(d)
		var tag := Label3D.new()
		tag.text = LINEUP[i][1]
		tag.font_size = 40
		tag.pixel_size = 0.0045
		tag.outline_size = 10
		tag.position = Vector3((i - 1.5) * SPACING, 2.02, 0)
		root.add_child(tag)
		labels.append(tag)
	for i in droids.size():
		var box: AABB = droids[i].silhouette_bounds()
		var gun: AABB = droids[i].silhouette_bounds(true)
		print("%s  body w %.2f d %.2f h %.2f   with rifle w %.2f d %.2f" % [LINEUP[i][1], box.size.x, box.size.z, box.end.y, gun.size.x, gun.size.z])
	for v in want:
		_set_view(v)
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		var path := out if v == "front" else "%s-%s.png" % [out.get_basename(), v]
		var err := root.get_texture().get_image().save_png(path)
		print("saved %s (%s)" % [path, error_string(err)])
	quit()

func _stage() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.72)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	# Key from front left, soft fill from the right, rim from behind.
	for l in [[Vector3(-0.75, -0.6, 0), 1.7, true], [Vector3(-0.35, 0.9, 0), 0.45, false], [Vector3(-0.5, PI, 0), 0.7, false]]:
		var sun := DirectionalLight3D.new()
		sun.rotation = l[0]
		sun.light_energy = l[1]
		sun.shadow_enabled = l[2]
		sun.directional_shadow_max_distance = 25.0
		root.add_child(sun)
	# A floor patch under the line-up only: with an orthographic camera a big plane would fill the
	# whole frame behind the droids. Light floor, darker backdrop, both plain.
	ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(SPACING * 4.0 + 3.0, 4.0)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.62, 0.62, 0.6)
	gm.roughness = 0.95
	ground.material_override = gm
	root.add_child(ground)
	# The top of the (unchanged) hit capsule, for the silhouette views.
	marker = Node3D.new()
	var line := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(SPACING * 4.0, 0.008, 0.008)
	line.mesh = bar
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(0.6, 0.6, 0.6)
	line.material_override = lm
	marker.add_child(line)
	marker.position = Vector3(0, 1.8, -0.6)
	root.add_child(marker)
	black = StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.8
	cam.near = 0.1
	cam.far = 60.0
	root.add_child(cam)
	cam.make_current()

## Same camera and lights for every view; the droids turn, so each side gets the same light.
func _set_view(v: String) -> void:
	var flat := v in ["silhouette", "bare"]
	var yaw: float = {"side": PI * 0.5, "back": PI}.get(v, 0.0)
	# A slight look down shows the ground as a floor; the outline views stay dead level.
	cam.position = Vector3(0, 0.95, 12.0) if flat else Vector3(0, 2.4, 12.0)
	cam.rotation = Vector3(0, 0, 0) if flat else Vector3(-0.12, 0, 0)
	var light := OS.has_environment("SHOTS_LIGHT")
	root.msaa_3d = Viewport.MSAA_DISABLED if flat or light else Viewport.MSAA_4X
	env.background_color = Color.WHITE if flat else Color(0.3, 0.34, 0.4)
	ground.visible = not flat
	marker.visible = flat
	for tag in labels:
		tag.modulate = Color(0.4, 0.4, 0.4) if flat else Color(0.96, 0.96, 0.94)
		tag.outline_modulate = Color(1, 1, 1) if flat else Color(0.05, 0.05, 0.06)
	for d in droids:
		d.facing = Vector3(sin(yaw), 0, cos(yaw))
		d._body.rotation.y = yaw
		d._idle = 0.0
		d._animate(0.0)   # rest pose, head and rifle settled toward the new facing
		d._gun.visible = v != "bare"
		for mi: MeshInstance3D in d._body.find_children("*", "MeshInstance3D", true, false):
			if flat:
				if not lit.has(mi):
					lit[mi] = [mi.material_override, mi.cast_shadow]
				mi.material_override = black
			elif lit.has(mi):
				mi.material_override = lit[mi][0]
				mi.cast_shadow = lit[mi][1]
				lit.erase(mi)
