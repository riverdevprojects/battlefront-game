extends SceneTree
## Review screenshots. godot --path . -s tests/shots.gd -- outdir [1,2,...]
## Needs a display. SHOTS_LIGHT=1 turns off the heavy effects for software rendering.

var out := "/tmp/shots"

func frames(n: int) -> void:
	for i in n:
		await process_frame

func _init() -> void:
	_run()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	var want: Array = Array(args[1].split(",")) if args.size() > 1 else ["1", "2", "3", "4", "5"]
	DirAccess.make_dir_recursive_absolute(out)
	await process_frame
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	root.disable_3d = true
	game.show_help = false
	if OS.has_environment("SHOTS_LIGHT"):
		game.set_low_graphics(true)
		root.scaling_3d_scale = 1.0
	await frames(6)
	var p = game.player
	for d in game.droids:
		d.set_physics_process(false)
	p.set_physics_process(false)
	# name: [position, yaw, pitch]
	var views := {
		"1": [Vector3(15.7, 0.0, 29.0), 0.04, 0.09],
		"2": [Vector3(15.0, 0.0, 19.0), -0.12, 0.14],
		"3": [Vector3(21.0, 0.0, 24.0), 0.75, 0.1],
		"4": [Vector3(27.0, 0.0, 19.0), 0.25, 0.0],
		"5": [Vector3(5.0, 0.0, 6.0), -1.9, 0.05],
	}
	for i in want:
		p.position = views[i][0]
		p.rotation.y = views[i][1]
		p.camera.rotation = Vector3(views[i][2], 0, 0)
		p.camera.position.y = 1.6
		if i == "1" or i == "2":
			for k in 3:
				var d = game.droids[k]
				d.global_position = p.position + Vector3([-1.5, 1.2, 3.4][k], 0, [-6.0, -9.5, -8.0][k])
				d.facing = Vector3(0, 0, 1)
				d._body.rotation.y = 0.0
		root.disable_3d = false
		# A patrolling droid parked on the camera hides the view.
		for d in game.droids:
			d.visible = d.global_position.distance_to(p.global_position) > 3.0
		await frames(3)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [out, i])
		root.disable_3d = true
		print("saved ", i, " ", Time.get_ticks_msec())
	quit()
