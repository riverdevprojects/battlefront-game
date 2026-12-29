extends SceneTree
## Renders review screenshots. Needs a display: godot --path . -s tests/shots.gd -- outdir

var out := "/tmp/shots"

func frames(n: int) -> void:
	for i in n:
		await process_frame

## Optional second argument: comma-separated shot numbers. 3D is only drawn for the frames that get saved.
func snap(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 1 and not name.split("_")[0] in args[1].split(","):
		return
	root.disable_3d = false
	await frames(3)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
	root.disable_3d = true
	print("saved ", name, " ", Time.get_ticks_msec())

func _init() -> void:
	_run()

func _run() -> void:
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	await process_frame
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	root.disable_3d = true
	await frames(10)
	await snap("0_briefing")
	game.show_help = false
	if OS.has_environment("SHOTS_LIGHT"):
		game.set_low_graphics(true)
		root.scaling_3d_scale = 1.0
	var p = game.player
	print("t ready ", Time.get_ticks_msec())
	p.position = Vector3(8.2, 0.05, 17.4)
	p.rotation.y = 0.15
	await frames(4)
	await snap("1_street")
	for d in game.droids:
		d.set_physics_process(false)
	p.position = Vector3(10.0, 0.05, 13.3)
	p.rotation.y = 0.65
	game.droids[0].global_position = Vector3(6.0, 0, 10.4)
	game.droids[0].facing = Vector3(0.7, 0, 0.7).normalized()
	game.droids[0]._body.rotation.y = 0.8
	await frames(4)
	await snap("2_dining")
	p.position = Vector3(7.6, 0.05, 6.4)
	p.rotation.y = PI
	for hole in [Vector3(7.5, 1.55, 8), Vector3(7.7, 1.45, 8), Vector3(7.6, 1.7, 8), Vector3(8.2, 1.2, 8), Vector3(6.9, 1.6, 8)]:
		game.level.walls[4].damage(hole, 0.17)
	await frames(4)
	await snap("3_holes")
	p.switch_to(1)
	p.position = Vector3(3.0, 0.05, 6.6)
	game.level.walls[4].breach(Vector3(3.0, 1, 8))
	p.rotation.y = PI
	await frames(6)
	await snap("4_breach")
	Input.action_press("aim")
	p.switch_to(0)
	await frames(8)
	await snap("5_aim")
	Input.action_release("aim")
	p.position = Vector3(19.0, 0.05, 6.2)
	p.rotation.y = 0.5
	p.switch_to(3)
	await frames(8)
	await snap("6_office")
	p.switch_to(0)
	p.position = Vector3(8.4, 0.05, 6.8)
	p.rotation.y = 0.85
	p.pitch = -0.12
	await frames(8)
	await snap("7_kitchen")
	p.position = Vector3(20.0, 0.05, 17.2)
	p.rotation.y = 1.25
	p.pitch = 0.0
	await frames(8)
	await snap("8_car")
	quit()
