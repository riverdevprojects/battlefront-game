extends RefCounted
## The loading screen. Building a map takes a few seconds, so say so instead of freezing on
## the last picture.

const UI := preload("res://scripts/ui.gd")

static var _cover: CanvasLayer
static var _ticket := 0

static func go(tree: SceneTree, path: String, title: String, note := "Building the map...") -> void:
	_ticket += 1
	var mine := _ticket
	if not is_instance_valid(_cover):
		_cover = CanvasLayer.new()
		_cover.layer = 100
		var back := ColorRect.new()
		back.color = UI.GROUND
		back.theme = UI.theme()
		back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_cover.add_child(back)
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		for style in [[72, UI.TEXT, UI.DISPLAY], [22, UI.MUTED, UI.BODY]]:
			var l := UI.text("", style[0], style[1], style[2])
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(l)
		var bar := ColorRect.new()
		bar.color = UI.ACCENT
		bar.custom_minimum_size = Vector2(260, 4)
		bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(bar)
		back.add_child(box)
		tree.root.add_child.call_deferred(_cover)
	var labels := _cover.get_child(0).get_child(0)
	labels.get_child(0).text = title
	labels.get_child(1).text = note
	# Let the screen reach the glass before the slow part starts.
	for i in 3:
		await tree.process_frame
	if mine != _ticket:
		return
	tree.paused = false
	tree.change_scene_to_file(path)
	for i in 4:
		await tree.process_frame
	if mine == _ticket and is_instance_valid(_cover):
		_cover.queue_free()
		_cover = null
