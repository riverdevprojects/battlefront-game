extends SceneTree
## Makes light copies of the heaviest scans (far scenery and one root cluster).
## godot --headless --path . -s tools/lighten.gd
const WANT := {"mountainside": 18000, "namaqualand_cliff_01": 14000, "root_cluster_01": 16000}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("res://assets/models/light")
	for asset in WANT:
		var scene: Node3D = load("res://assets/models/%s/%s.gltf" % [asset, asset]).instantiate()
		var found := scene.find_children("*", "MeshInstance3D", true, false)
		assert(found.size() == 1)
		var node: MeshInstance3D = found[0]
		var src: Mesh = node.mesh
		var xf := node.transform
		var p: Node = node.get_parent()
		while p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var out := ArrayMesh.new()
		var total := 0
		for s in src.get_surface_count():
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(s))
			im.generate_lods(60.0, 25.0, [])
			var arrays := src.surface_get_arrays(s)
			var best: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var goal: int = WANT[asset] * 3 / src.get_surface_count()
			for l in im.get_surface_lod_count(0):
				var idx := im.get_surface_lod_indices(0, l)
				if absi(idx.size() - goal) < absi(best.size() - goal):
					best = idx
			arrays[Mesh.ARRAY_INDEX] = best
			var st := SurfaceTool.new()
			st.create_from_arrays(arrays)
			st.deindex()
			st.index()
			var packed := st.commit_to_arrays()
			# Bake the model's own placement in, so the copy drops into the same spot.
			var pos: PackedVector3Array = packed[Mesh.ARRAY_VERTEX]
			var nor: PackedVector3Array = packed[Mesh.ARRAY_NORMAL]
			for i in pos.size():
				pos[i] = xf * pos[i]
				nor[i] = (xf.basis * nor[i]).normalized()
			packed[Mesh.ARRAY_VERTEX] = pos
			packed[Mesh.ARRAY_NORMAL] = nor
			packed[Mesh.ARRAY_TANGENT] = null
			var st2 := SurfaceTool.new()
			st2.create_from_arrays(packed)
			st2.generate_tangents()
			st2.commit(out)
			var mat: Material = src.surface_get_material(s).duplicate()
			out.surface_set_material(s, mat)
			total += best.size() / 3
		ResourceSaver.save(out, "res://assets/models/light/%s.res" % asset, ResourceSaver.FLAG_COMPRESS)
		print(asset, " -> ", total, " triangles")
		scene.free()
	quit()
