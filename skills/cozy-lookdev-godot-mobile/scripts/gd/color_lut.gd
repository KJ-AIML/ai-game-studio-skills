## From PolyDock (app/cartridges/tennis_brothers/env). Project-agnostic; preload() or add a class_name.
## Builds a 3D color-correction LUT in code (Environment.adjustment_color_correction).
## Pushes shadows toward olive-grey, highlights toward cream, and rolls off the top so
## pale surfaces (paths, lines) stop clipping at 255. No class_name: preload() it.
extends RefCounted

static func build(size: int = 32,
		shadow_tint := Color(0.98, 1.0, 0.86), shadow_amount := 0.35,
		highlight_tint := Color(1.0, 0.97, 0.88), highlight_amount := 0.3,
		top := 0.95) -> ImageTexture3D:
	var images: Array[Image] = []
	for z in size:
		var img := Image.create(size, size, false, Image.FORMAT_RGB8)
		for y in size:
			for x in size:
				var c := Vector3(float(x), float(y), float(z)) / (size - 1)
				var lum := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var grey := Vector3(lum, lum, lum)
				var sh := 1.0 - smoothstep(0.05, 0.55, lum)
				var hi := smoothstep(0.55, 1.0, lum)
				# shadows: half-desaturate then tint olive
				var o := c.lerp(grey * Vector3(shadow_tint.r, shadow_tint.g, shadow_tint.b), sh * shadow_amount)
				# highlights: toward cream at same luminance
				var cream := Vector3(highlight_tint.r, highlight_tint.g, highlight_tint.b) * lum
				o = o.lerp(cream, hi * highlight_amount)
				# soft shoulder: compress the top end into [0, top]
				o = o * (1.0 - hi * (1.0 - top))
				img.set_pixel(x, y, Color(clampf(o.x, 0, 1), clampf(o.y, 0, 1), clampf(o.z, 0, 1)))
		images.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, size, size, size, false, images)
	return tex
