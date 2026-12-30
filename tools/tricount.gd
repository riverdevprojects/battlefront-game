extends SceneTree
## Counts the triangles the temple puts in the scene (full detail, every instance).
## godot --headless --path . -s tools/tricount.gd

func _tris(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var t := 0
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var idx = a[Mesh.ARRAY_INDEX]
		t += (idx.size() if idx != null and idx.size() > 0 else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return t

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	load("res://scripts/main.gd").map = "temple"
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 3:
		await process_frame
	var total := 0
	var by := {}
	var cache := {}
	for n in game.level.find_children("*", "GeometryInstance3D", true, false):
		var t := 0
		var key := ""
		if n is MeshInstance3D:
			var m: Mesh = n.mesh
			if m and not cache.has(m):
				cache[m] = _tris(m)
			t = cache.get(m, 0)
			key = m.resource_path.get_file() if m and m.resource_path != "" else String(n.get_parent().name if n.get_parent() != game.level else n.name)
		elif n is MultiMeshInstance3D:
			var mm: MultiMesh = n.multimesh
			t = _tris(mm.mesh) * mm.instance_count
			key = "multimesh"
		elif n is CPUParticles3D:
			t = _tris(n.mesh) * n.amount
			key = "particles"
		total += t
		by[key] = by.get(key, 0) + t
	var keys := by.keys()
	keys.sort_custom(func(a, b): return by[a] > by[b])
	for k in keys.slice(0, 25):
		print("%9d  %s" % [by[k], k])
	print("TOTAL %d triangles" % total)
	quit()
