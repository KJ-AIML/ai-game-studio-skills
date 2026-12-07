extends RefCounted
## Trimmed material factory from PolyDock app/cartridges/tennis_brothers/env/toon_materials.gd.
## One shared ramp + one shared paint-noise texture for every material (fewer uniform-set
## changes, one place to retune). Paths assume scripts/shaders copied to res://render/shaders/.

const SOFT_TOON := preload("res://render/shaders/soft_toon.gdshader")
const LEAF_CARDS := preload("res://render/shaders/leaf_cards.gdshader")
const OUTLINE := preload("res://render/shaders/outline.gdshader")
const LeafAtlas := preload("leaf_atlas.gd")

static var _ramp: GradientTexture1D
static var _char_ramp: GradientTexture1D
static var _leaf_ramp: GradientTexture1D
static var _noise: NoiseTexture2D
static var _outline: ShaderMaterial
static var _atlas: ImageTexture

## points: (offset, lit) pairs read from the RED channel by toon_light. Short linear ramps
## between plateaus = soft painted bands, not a hard cel step.
static func make_ramp(points: PackedFloat32Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in range(0, points.size(), 2):
		offs.append(points[i])
		cols.append(Color(points[i + 1], points[i + 1], points[i + 1]))
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	t.width = 128
	return t

## Environment: 3 soft bands (shadow 0 -> mid 0.5..0.56 -> lit 1).
static func ramp() -> GradientTexture1D:
	if _ramp == null:
		_ramp = make_ramp(PackedFloat32Array([0.0, 0.0, 0.42, 0.0, 0.47, 0.5, 0.58, 0.56, 0.63, 1.0, 1.0, 1.0]))
	return _ramp

## Characters: shadow floor 0.38 so backlit faces stay readable and warm.
static func character_ramp() -> GradientTexture1D:
	if _char_ramp == null:
		_char_ramp = make_ramp(PackedFloat32Array([0.0, 0.38, 0.40, 0.38, 0.48, 0.72, 0.58, 0.78, 0.64, 1.0, 1.0, 1.0]))
	return _char_ramp

## Cut-paper leaves: hard 2-band.
static func leaf_ramp() -> GradientTexture1D:
	if _leaf_ramp == null:
		_leaf_ramp = make_ramp(PackedFloat32Array([0.0, 0.0, 0.48, 0.0, 0.52, 1.0, 1.0, 1.0]))
	return _leaf_ramp

static func noise() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.02
		n.fractal_octaves = 3
		_noise = NoiseTexture2D.new()
		_noise.noise = n
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
	return _noise

static func _common(m: ShaderMaterial) -> void:
	m.set_shader_parameter("light_ramp", ramp())
	m.set_shader_parameter("paint_noise", noise())

static func soft_toon(color: Color, extra: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SOFT_TOON
	_common(m)
	m.set_shader_parameter("albedo", color)
	for k in extra:
		m.set_shader_parameter(k, extra[k])
	return m

static func character(color: Color, extra: Dictionary = {}) -> ShaderMaterial:
	var d := {"light_ramp": character_ramp(), "albedo_variation": 0.0, "rim_strength": 0.9,
		"rim_width": 0.3, "shadow_tint": Color(0.95, 0.62, 0.60), "shadow_tint_strength": 0.35,
		"paint_noise_strength": 0.05}
	d.merge(extra, true)
	return soft_toon(color, d)

static func leaves(color: Color, inner: Color, tip: Color, extra: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = LEAF_CARDS
	_common(m)
	if _atlas == null:
		_atlas = LeafAtlas.build()
	m.set_shader_parameter("leaf_atlas", _atlas)
	m.set_shader_parameter("light_ramp", leaf_ramp())
	m.set_shader_parameter("paint_noise_strength", 0.03)
	m.set_shader_parameter("shadow_tint_strength", 0.35)
	m.set_shader_parameter("leaf_color", color)
	m.set_shader_parameter("leaf_inner_color", inner)
	m.set_shader_parameter("leaf_tip_color", tip)
	for k in extra:
		m.set_shader_parameter(k, extra[k])
	return m

## Inverted hull as next_pass: hero props and NEAR characters only (one extra pass each).
static func with_outline(m: ShaderMaterial) -> ShaderMaterial:
	if _outline == null:
		_outline = ShaderMaterial.new()
		_outline.shader = OUTLINE
	m.next_pass = _outline
	return m
