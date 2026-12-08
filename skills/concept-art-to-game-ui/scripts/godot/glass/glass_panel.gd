extends Control
## Liquid Glass element (dark graphite tuning) for any Control tree. From PolyDock
## core/ui_kit/glass. No class_name: `const GlassPanel := preload("glass_panel.gd")`.
## Draws its own rect (+ shadow margin) with core_glass.gdshader; children sit
## on top. Variants: REGULAR (bars with text), CLEAR (small controls over art,
## adaptive dim + lens), SHEET (big inset panels, tinted by the art).
##
## Budget (references/liquid-glass-godot.md): ≤ 6 visible per
## screen, never glass over glass, no glass over the running 3D match (use
## a plain fill panel there). The first visible glass costs one back-buffer copy +
## mip chain per frame; more pieces are nearly free.
##
## The light (rim + sheen) follows the pointer on desktop and gravity (tilt)
## on devices; every live panel shares it (light_angle()).

enum Variant { REGULAR, CLEAR, SHEET }

const SHADER := preload("glass.gdshader")
const SHADOW_MARGIN := 48.0

@export var variant: Variant = Variant.REGULAR:
	set(v):
		variant = v
		_push()
## < 0 = capsule / circle.
@export var corner_radius := -1.0:
	set(v):
		corner_radius = v
		_push()
## Art colour bleeding into a SHEET (34 %), e.g. the manifest tint of the art behind it.
@export var tint := Color("#2A2B2F"):
	set(v):
		tint = v
		_push()
## Lens refraction at the rim in px (0 = none). Keep ≤ 3 lens items per screen.
@export var refraction := 0.0:
	set(v):
		refraction = v
		_push()

var mat := ShaderMaterial.new()
var _press := 0.0

static var _light := Vector2(-0.35, -0.6)   ## CSS --sx/--sy, -1..1
static var _light_frame := -1
static var _live := 0


func _init() -> void:
	mat.shader = SHADER
	material = mat
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	resized.connect(_push)
	_push()


func _enter_tree() -> void:
	_live += 1


func _exit_tree() -> void:
	_live -= 1


## How many glass panels are in the tree (budget checks / tests).
static func live_count() -> int:
	return _live


## Shared light vector (-1..1): pointer on desktop, gravity on phones/tablets.
static func light() -> Vector2:
	return _light


static func set_light(v: Vector2) -> void:
	_light = v.clamp(Vector2(-1, -1), Vector2(1, 1))


func _process(_delta: float) -> void:
	var f := Engine.get_process_frames()
	if f != _light_frame:
		_light_frame = f
		_update_light()
	mat.set_shader_parameter("light_angle", atan2(_light.x, -_light.y))
	mat.set_shader_parameter("sheen_pos", _light)


func _update_light() -> void:
	var g := Input.get_gravity()
	if g.length() > 0.5:
		set_light(Vector2(g.x / 9.8 * 1.8, -0.6 + g.z / 9.8))
		return
	var vp := get_viewport()
	if vp == null:
		return
	var r := vp.get_visible_rect()
	var m := vp.get_mouse_position()
	if r.has_point(m):
		var target := Vector2((m.x / r.size.x - 0.5) * 2.0, (m.y / r.size.y - 0.5) * 2.0 - 0.3)
		set_light(_light.lerp(target, 0.08))


## Interactive glass: 0..1 press highlight (scale 0.96 + set_press(1) on down, spring back on up).
func set_press(v: float) -> void:
	_press = v
	mat.set_shader_parameter("press", v)


func _push() -> void:
	if mat == null:
		return
	var r := Rect2(Vector2.ZERO, size)
	mat.set_shader_parameter("a_center", r.get_center())
	mat.set_shader_parameter("a_half", r.size * 0.5)
	mat.set_shader_parameter("a_radius", minf(size.x, size.y) * 0.5 if corner_radius < 0.0 else corner_radius)
	mat.set_shader_parameter("variant", int(variant))
	mat.set_shader_parameter("refraction", refraction)
	match variant:
		Variant.CLEAR:
			mat.set_shader_parameter("blur_px", 10.0)
			mat.set_shader_parameter("saturation", 1.6)
			mat.set_shader_parameter("brightness", 0.86)
			mat.set_shader_parameter("fill", Color8(38, 38, 43, 117))
			mat.set_shader_parameter("fill_bright", Color8(38, 38, 43, 163))
			mat.set_shader_parameter("rim", 1.0)
			mat.set_shader_parameter("shadow_alpha", 0.5)
			mat.set_shader_parameter("shadow_px", 28.0)
			mat.set_shader_parameter("shadow_dy", 10.0)
		Variant.REGULAR:
			mat.set_shader_parameter("blur_px", 22.0)
			mat.set_shader_parameter("saturation", 1.6)
			mat.set_shader_parameter("brightness", 0.86)
			mat.set_shader_parameter("fill", Color8(40, 40, 45, 168))
			mat.set_shader_parameter("rim", 1.0)
			mat.set_shader_parameter("shadow_alpha", 0.5)
			mat.set_shader_parameter("shadow_px", 28.0)
			mat.set_shader_parameter("shadow_dy", 10.0)
		Variant.SHEET:
			mat.set_shader_parameter("blur_px", 34.0)
			mat.set_shader_parameter("saturation", 1.5)
			mat.set_shader_parameter("brightness", 0.8)
			mat.set_shader_parameter("sheet_tint", tint)
			mat.set_shader_parameter("tint_mix", 0.34)
			mat.set_shader_parameter("rim", 0.6)
			mat.set_shader_parameter("shadow_alpha", 0.5)
			mat.set_shader_parameter("shadow_px", 50.0)
			mat.set_shader_parameter("shadow_dy", 18.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size).grow(SHADOW_MARGIN), Color.WHITE)
