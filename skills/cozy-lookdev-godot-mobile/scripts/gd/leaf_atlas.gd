## From PolyDock (app/cartridges/tennis_brothers/env). Project-agnostic; preload() or add a class_name.
## Procedural leaf atlas (3x2 cells) for leaf_cards.gdshader. No class_name: preload() it.
## "Cut-paper" style: flat value (RGB = 1), at most a hard midrib line; A = coverage.
## Cells (row-major, 3 columns): 0 rounded-rect leaf fan, 1 clover, 2 grass blades (tufts/reeds),
## 3 notched ovals, 4 pink + lilac 5-petal flowers, 5 orange flower. Flower cells carry their own
## colour in RGB (the shader does not tint them).
extends RefCounted

const CELL := 128

static func _sd_round_rect(p: Vector2, half: Vector2, r: float) -> float:
	var q := Vector2(absf(p.x), absf(p.y)) - half + Vector2(r, r)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r

static func _rot(p: Vector2, a: float) -> Vector2:
	return Vector2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a))

const COLS := 3
const ROWS := 2

## 5-petal flower: returns colour (alpha = coverage).
static func _flower(q: Vector2, c: Vector2, r: float, petal: Color) -> Color:
	var d := q - c
	if d.length() < r * 0.32:
		return Color(1.0, 0.86, 0.35, 1.0)
	for k in 5:
		var a := -PI / 2 + k * TAU / 5.0
		if d.distance_to(Vector2(cos(a), sin(a)) * r * 0.55) < r * 0.42:
			return petal
	return Color(0, 0, 0, 0)

static func _cell_color(ci: int, q: Vector2) -> Color:
	if ci == 4:
		var f := _flower(q, Vector2(0.32, 0.36), 0.3, Color(1.0, 0.62, 0.72))
		if f.a > 0.0:
			return f
		return _flower(q, Vector2(0.68, 0.66), 0.28, Color(0.76, 0.64, 0.95))
	if ci == 5:
		return _flower(q, Vector2(0.5, 0.5), 0.44, Color(1.0, 0.62, 0.25))
	var r := _cell(ci, q)
	return Color(r.y, r.y, r.y, r.x) if r.x > 0.0 else Color(1, 1, 1, 0)

## Returns Vector2(coverage, value) for leaf cell ci at uv q (0..1, y down).
static func _cell(ci: int, q: Vector2) -> Vector2:
	match ci:
		0:
			# three rounded-rect leaves fanning from the bottom centre
			for a in [-0.55, 0.0, 0.55]:
				var p := _rot(q - Vector2(0.5, 0.95), -a) + Vector2(0, 0.42)
				if _sd_round_rect(p, Vector2(0.15, 0.40), 0.14) < 0.0:
					return Vector2(1, 1)
			return Vector2.ZERO
		1:
			# clover: three discs + small stem notch
			for k in 3:
				var ang := -PI / 2 + k * TAU / 3.0
				var c := Vector2(0.5, 0.52) + Vector2(cos(ang), sin(ang)) * 0.2
				if q.distance_to(c) < 0.23:
					return Vector2(1, 1)
			return Vector2.ZERO
		2:
			# blades: tapered strips
			for b in [[0.38, -0.22, 0.95], [0.5, 0.02, 1.0], [0.62, 0.25, 0.9], [0.45, -0.08, 0.6]]:
				var p := _rot(q - Vector2(b[0], 1.0), -b[1])
				var t: float = -p.y / float(b[2])
				if t > 0.0 and t < 1.0 and absf(p.x) < 0.055 * (1.0 - t):
					return Vector2(1, 1)
			return Vector2.ZERO
		_:
			# two notched ovals with a hard midrib
			for o in [[Vector2(0.36, 0.55), -0.35], [Vector2(0.64, 0.45), 0.35]]:
				var p := _rot(q - o[0], -o[1])
				var e := (p.x / 0.17) ** 2 + (p.y / 0.36) ** 2
				var notch := p.y < -0.26 and absf(p.x) < (p.y + 0.36) * 0.5
				if e < 1.0 and not notch:
					return Vector2(1, 0.86 if absf(p.x) < 0.012 else 1.0)
			return Vector2.ZERO

static func build(size_cells: int = CELL) -> ImageTexture:
	var img := Image.create(size_cells * COLS, size_cells * ROWS, false, Image.FORMAT_RGBA8)
	for ci in COLS * ROWS:
		var ox := (ci % COLS) * size_cells
		var oy := (ci / COLS) * size_cells
		for y in size_cells:
			for x in size_cells:
				var c := _cell_color(ci, Vector2((x + 0.5) / size_cells, (y + 0.5) / size_cells))
				if c.a == 0.0:
					c = Color(1, 1, 1, 0)
				img.set_pixel(ox + x, oy + y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
