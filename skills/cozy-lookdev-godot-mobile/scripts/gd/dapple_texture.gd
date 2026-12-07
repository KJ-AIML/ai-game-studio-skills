## From PolyDock (app/cartridges/tennis_brothers/env). Project-agnostic; preload() or add a class_name.
## Painted, tiling leaf-shadow texture for toon_light `dapple_tex` (R = shadow amount).
## Clusters of leaf-shaped blobs with soft gaps. No class_name: preload() it.
extends RefCounted

static func build(size: int = 256, rng_seed: int = 11, clusters: int = 26) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var buf := PackedFloat32Array()
	buf.resize(size * size)
	for c in clusters:
		var cx := rng.randf() * size
		var cy := rng.randf() * size
		for l in rng.randi_range(5, 10):
			var lx := cx + rng.randf_range(-22, 22)
			var ly := cy + rng.randf_range(-22, 22)
			var ang := rng.randf() * TAU
			var ln := rng.randf_range(9.0, 17.0)
			var wd := ln * rng.randf_range(0.38, 0.55)
			var ca := cos(ang)
			var sa := sin(ang)
			var rad := int(ln) + 1
			for dy in range(-rad, rad + 1):
				for dx in range(-rad, rad + 1):
					var u := (dx * ca + dy * sa) / ln
					var v := (-dx * sa + dy * ca) / wd
					# pointed leaf: ellipse narrowing toward +u
					if u * u + v * v * (1.0 + maxf(u, 0.0) * 1.5) < 1.0:
						var x := (int(lx) + dx + size * 4) % size
						var y := (int(ly) + dy + size * 4) % size
						buf[y * size + x] = 1.0
	var img := Image.create(size, size, false, Image.FORMAT_L8)
	for y in size:
		for x in size:
			var v := buf[y * size + x]
			img.set_pixel(x, y, Color(v, v, v))
	# Soften edges a touch (half-res round trip), then mipmaps.
	img.resize(size / 2, size / 2, Image.INTERPOLATE_BILINEAR)
	img.resize(size, size, Image.INTERPOLATE_BILINEAR)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
