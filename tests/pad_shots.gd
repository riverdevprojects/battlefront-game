extends SceneTree
## Controller screenshots for review. Needs a display (not --headless):
##     godot --path . -s tests/pad_shots.gd -- /tmp/pad
## Saves, into that folder:
##   menu_focus.png    main menu, highlight moved to Multiplayer with the d-pad
##   settings.png      Settings, the field of view slider highlighted
##   sensitivity.png   Sensitivity, the controller Look speed slider highlighted
##   briefing_pad.png  the briefing card with the controller layout
##   pause_pad.png     the pause menu opened with Start, Resume highlighted
## Drives synthetic pad events through Input like tests/gamepad.gd. Touches no settings.

var out := "/tmp/pad"
var manual := false

func frames(n: int) -> void:
	for i in n:
		await process_frame

func send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	if manual:
		root.push_input(e)

func tap(index: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = index
		e.pressed = down
		send(e)
		await frames(3)

func shot(name: String) -> void:
	await frames(4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved %s/%s.png" % [out, name])

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	await process_frame
	var pad: Node = root.get_node("Pad")
	pad.using_pad = false
	await tap(JOY_BUTTON_TOUCHPAD)
	manual = not pad.using_pad
	var menu: Control = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	await frames(8)
	await tap(JOY_BUTTON_DPAD_DOWN)
	await shot("menu_focus")
	menu.show_page("settings")
	await frames(2)
	menu._box.find_children("*", "HSlider", true, false)[0].grab_focus()
	await shot("settings")
	menu.show_page("sensitivity")
	await frames(2)
	menu._box.find_children("*", "HSlider", true, false)[2].grab_focus()
	await shot("sensitivity")
	menu.queue_free()
	await frames(2)
	load("res://scripts/main.gd").map = "ramen"
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(10)
	for d in game.droids:
		d.set_physics_process(false)
	pad.using_pad = true   # the card draws the controller layout
	await shot("briefing_pad")
	await tap(JOY_BUTTON_A)      # away with the card
	await frames(3)
	await tap(JOY_BUTTON_START)  # and the menu
	await frames(3)
	await shot("pause_pad")
	quit()
