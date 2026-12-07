## From PolyDock (app/cartridges/tennis_brothers/env). Project-agnostic; preload() or add a class_name.
## Builds leaf-card foliage meshes for leaf_cards.gdshader (no class_name: preload() it).
## One ArrayMesh per bush/canopy = one draw call (+1 shadow). Use MultiMesh for scatter.
## Vertex NORMAL = direction from the owning lobe centre (soft volume lighting).
## Vertex COLOR: r = depth in lobe (0 inner..1 outer), g = random, b = wind weight.
## CUSTOM0 (RGBA float) xyz = true card face normal, for edge-on fade in the shader.
extends RefCounted

## lobes: Array of { "center": Vector3, "radius": float }.
## cards_per_m2: card density on each lobe surface; card_size: quad edge in metres.
## atlas_cells: which atlas cells to pick from (3x2 atlas, 0..5; 4/5 = flowers).
static func build(lobes: Array, cards_per_m2: float = 9.0, card_size: float = 0.45,
		rng_seed: int = 1, atlas_cells: PackedInt32Array = PackedInt32Array([0, 1, 3]),
		flatten_bottom: float = 0.35, flower_scale: float = 0.5) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var cust := PackedFloat32Array()
	var min_y := INF
	var max_y := -INF
	for lobe in lobes:
		var c: Vector3 = lobe["center"]
		var r: float = lobe["radius"]
		min_y = minf(min_y, c.y - r)
		max_y = maxf(max_y, c.y + r)
	var height := maxf(max_y - min_y, 0.01)

	for lobe in lobes:
		var c: Vector3 = lobe["center"]
		var r: float = lobe["radius"]
		var count := int(ceil(4.0 * PI * r * r * cards_per_m2))
		for i in count:
			# uniform direction, squash the underside (nobody sees it; fewer cards wasted)
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			while d.length_squared() > 1.0 or d.length_squared() < 0.01:
				d = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			d = d.normalized()
			if d.y < 0.0:
				d.y *= (1.0 - flatten_bottom)
				d = d.normalized()
			# Most cards near the shell so the silhouette is full; some inside for depth.
			var depth := pow(rng.randf(), 0.45)
			var rr := r * lerpf(0.45, 1.0, depth)
			var p := c + d * rr
			# Card faces outward, tilted randomly, random roll.
			var n := (d + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.2, 0.6), rng.randf_range(-0.5, 0.5))).normalized()
			var up_ref := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
			var t := up_ref.cross(n).normalized()
			var b := n.cross(t).normalized()
			var roll := rng.randf_range(-PI, PI)
			var t2 := t * cos(roll) + b * sin(roll)
			var b2 := n.cross(t2).normalized()
			var s := card_size * rng.randf_range(0.75, 1.25) * 0.5
			var cell: int = atlas_cells[rng.randi() % atlas_cells.size()]
			if cell >= 4:
				s *= flower_scale # flower cards (atlas 4/5) are smaller than leaves
			var uv0 := Vector2((cell % 3) / 3.0, (cell / 3) * 0.5)
			var rand_g := rng.randf()
			var base := verts.size()
			var corners := [p - t2 * s + b2 * s, p + t2 * s + b2 * s, p + t2 * s - b2 * s, p - t2 * s - b2 * s]
			var cuv := [Vector2(0, 0), Vector2(1.0 / 3.0, 0), Vector2(1.0 / 3.0, 0.5), Vector2(0, 0.5)]
			for k in 4:
				var v: Vector3 = corners[k]
				verts.append(v)
				norms.append((v - c).normalized())
				uvs.append(uv0 + cuv[k])
				var wind := clampf((v.y - min_y) / height, 0.0, 1.0)
				cols.append(Color(clampf((v - c).length() / r, 0.0, 1.0), rand_g, wind * wind, 1.0))
				cust.append_array([n.x, n.y, n.z, 0.0])
			idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	arr[Mesh.ARRAY_CUSTOM0] = cust
	return _commit(arr)


static func _commit(arr: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh

## Lobe layout of a round bush of `radius` sitting on the ground at origin.
static func round_bush_lobes(radius: float) -> Array:
	return [
		{"center": Vector3(0, radius * 0.8, 0), "radius": radius},
		{"center": Vector3(radius * 0.55, radius * 0.6, radius * 0.2), "radius": radius * 0.7},
		{"center": Vector3(-radius * 0.5, radius * 0.55, -radius * 0.25), "radius": radius * 0.72},
	]

static func round_bush(radius: float, rng_seed: int, density: float = 10.0, card: float = 0.4) -> ArrayMesh:
	return build(round_bush_lobes(radius), density, card, rng_seed)


## Reed / wheat clump: tall blade cards radiating from the base, leaning out. Normals come
## from a point low in the clump so it lights like a soft sheaf; meant to be backlit.
static func reed_clump(height: float, count: int, rng_seed: int, width: float = 0.35) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var cust := PackedFloat32Array()
	var idx := PackedInt32Array()
	var c := Vector3(0, height * 0.35, 0)
	for i in count:
		var yaw := rng.randf() * TAU
		var lean := rng.randf_range(0.05, 0.35)
		var h := height * rng.randf_range(0.7, 1.1)
		var out := Vector3(cos(yaw), 0, sin(yaw))
		var side := Vector3(-out.z, 0, out.x)
		var base := out * rng.randf_range(0.0, 0.12)
		var top := base + out * h * lean + Vector3.UP * h
		var w := width * rng.randf_range(0.7, 1.2) * 0.5
		var n := side.cross(top - base).normalized()
		var b0 := verts.size()
		var corners := [base - side * w, base + side * w, top + side * w, top - side * w]
		var cuv := [Vector2(0, 0.5), Vector2(1.0 / 3.0, 0.5), Vector2(1.0 / 3.0, 0.0), Vector2(0, 0.0)]
		var g := rng.randf()
		for k in 4:
			var v: Vector3 = corners[k]
			verts.append(v)
			norms.append((v - c).normalized())
			uvs.append(Vector2(2.0 / 3.0, 0.0) + cuv[k])  # cell 2 (blades)
			var wind := clampf(v.y / height, 0.0, 1.0)
			cols.append(Color(lerpf(0.3, 1.0, wind), g, wind * wind, 1.0))
			cust.append_array([n.x, n.y, n.z, 0.0])
		idx.append_array([b0, b0 + 1, b0 + 2, b0, b0 + 2, b0 + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	arr[Mesh.ARRAY_CUSTOM0] = cust
	return _commit(arr)
