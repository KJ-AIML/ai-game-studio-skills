## From PolyDock (app/cartridges/tennis_brothers/env). Project-agnostic; preload() or add a class_name.
## Bakes ground shadows of static casters into a texture (toon_light `static_shadow`), so
## static props need no real-time shadow pass on mobile. Casters are projected along the sun:
## spheres become ellipses, boxes become the convex hull of their 8 projected corners.
## No class_name: preload() it.
extends RefCounted

## casters: Array of {"sphere": Vector3 centre, "r": float} or {"box": Transform3D, "size": Vector3}.
## rect: world (x, z, width, depth). Returns an L8 ImageTexture (1 = shadow).
static func bake(sun_dir: Vector3, casters: Array, rect: Vector4, res: int = 256, soften := 2) -> ImageTexture:
	var d := sun_dir.normalized()
	var img := Image.create(res, res, false, Image.FORMAT_L8)
	var to_px := func(w: Vector2) -> Vector2:
		return Vector2((w.x - rect.x) / rect.z * res, (w.y - rect.y) / rect.w * res)
	var proj := func(p: Vector3) -> Vector2:
		var t := -p.y / d.y
		return Vector2(p.x + d.x * t, p.z + d.z * t)
	var horiz := Vector2(d.x, d.z)
	var hl := maxf(horiz.length(), 0.0001)
	var along := horiz / hl
	var stretch := 1.0 / maxf(-d.y, 0.05) # ellipse major axis factor = 1/sin(elevation)
	for c in casters:
		if c.has("sphere"):
			var ctr: Vector2 = proj.call(c["sphere"])
			var r: float = c["r"]
			var a := r * stretch
			var bb := a + 0.5
			var p0: Vector2 = to_px.call(ctr - Vector2(bb, bb))
			var p1: Vector2 = to_px.call(ctr + Vector2(bb, bb))
			for py in range(maxi(int(p0.y), 0), mini(int(p1.y) + 1, res)):
				for px in range(maxi(int(p0.x), 0), mini(int(p1.x) + 1, res)):
					var w := Vector2(rect.x + (px + 0.5) / res * rect.z, rect.y + (py + 0.5) / res * rect.w) - ctr
					var u := w.dot(along) / a
					var v := w.dot(Vector2(-along.y, along.x)) / r
					if u * u + v * v < 1.0:
						img.set_pixel(px, py, Color.WHITE)
		else:
			var xf: Transform3D = c["box"]
			var hs: Vector3 = c["size"] * 0.5
			var pts := PackedVector2Array()
			for i in 8:
				var corner := Vector3(hs.x * (1 if i & 1 else -1), hs.y * (1 if i & 2 else -1), hs.z * (1 if i & 4 else -1))
				var wp := xf * corner
				pts.append(to_px.call(proj.call(wp) if wp.y > 0.0 else Vector2(wp.x, wp.z)))
			var hull := Geometry2D.convex_hull(pts)
			var mn := Vector2(INF, INF)
			var mx := Vector2(-INF, -INF)
			for p in hull:
				mn = mn.min(p)
				mx = mx.max(p)
			for py in range(maxi(int(mn.y), 0), mini(int(mx.y) + 1, res)):
				for px in range(maxi(int(mn.x), 0), mini(int(mx.x) + 1, res)):
					if Geometry2D.is_point_in_polygon(Vector2(px + 0.5, py + 0.5), hull):
						img.set_pixel(px, py, Color.WHITE)
	for i in soften:
		img.resize(res / 2, res / 2, Image.INTERPOLATE_BILINEAR)
		img.resize(res, res, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)
