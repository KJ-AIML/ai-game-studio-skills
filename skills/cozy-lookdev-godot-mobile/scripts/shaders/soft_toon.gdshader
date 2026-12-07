// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock soft-toon surface: ramp light model + sky-tinted shadows + soft rim +
// world-space painted albedo breakup + optional painted detail texture (faces, decals).
// Optional CHARACTER block (off by default): per-slot garment tint that keeps the painted value,
// plus exposure/fill lift so characters read bright on the court. Single owner of this shader:
// the cozy-lookdev-godot-mobile skill (shared-character-rig-pipeline links here).
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

group_uniforms surface;
uniform vec4 albedo : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
// Vertex colors multiply albedo (author flat color regions in Blender as vertex color).
// Vertex alpha = detail_texture mask when use_vertex_color is on.
uniform bool use_vertex_color = false;
// RGBA overlay painted on UV (eyes, blush, logos). Alpha = coverage. Not tinted by albedo.
uniform sampler2D detail_texture : source_color, filter_linear_mipmap, repeat_disable, hint_default_transparent;
uniform float albedo_variation : hint_range(0.0, 0.5) = 0.08;
uniform float albedo_variation_scale = 0.6;
// Unlit glow for LED boards, signs (pairs with Environment glow).
uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 1.0;
// Emission = vertex colour * energy (merged LED/sign meshes).
uniform bool vertex_color_emission = false;
// Character option. Slot tint: vertex colour R = garment region, albedo alpha 0 = garment texel.
// The painted value (folds, AO) is kept: tint * luma(paint) / tint_ref_luma.
uniform bool use_tint_mask = false;
uniform vec4 tint_color : source_color = vec4(1.0);
uniform float tint_ref_luma = 0.19;
// Character option. Exposure multiplies the albedo; fill adds it back unlit so the shadow side
// stays readable (PolyDock players: exposure 1.2, fill 0.75). Defaults = no change.
uniform float exposure = 1.0;
uniform float fill = 0.0;
// Ink rim: silhouette darkening in the same pass. Cheap stand-in for the inverted-hull outline
// on FAR characters (PolyDock tablet tiers: hull outline near side only, ink rim far side).
uniform float ink_rim = 0.0;
uniform vec4 ink_color : source_color = vec4(0.353, 0.227, 0.173, 1.0);
uniform vec2 ink_rim_range = vec2(0.62, 0.86);
group_uniforms;

varying vec3 v_world;

#include "res://render/shaders/toon_light.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	vec3 base = albedo.rgb * tex.rgb;
	if (use_tint_mask) {
		// region (vertex colour R) x garment texels (albedo alpha 0 = garment, 1 = keep the paint)
		float m = clamp(COLOR.r, 0.0, 1.0) * (1.0 - tex.a);
		float luma = dot(base, vec3(0.2126, 0.7152, 0.0722));
		base = mix(base, tint_color.rgb * clamp(luma / tint_ref_luma, 0.35, 1.6), m);
	}
	if (use_vertex_color) {
		base *= COLOR.rgb;
	}
	// Large soft value patches, like a broad brush pass.
	float n = texture(paint_noise, v_world.xz * paint_noise_scale * albedo_variation_scale + v_world.yy * 0.3).r;
	base *= 1.0 + (n - 0.5) * 2.0 * albedo_variation;
	vec4 det = texture(detail_texture, UV);
	// In merged meshes, vertex alpha marks which part may receive the detail (e.g. the head).
	if (use_vertex_color) {
		det.a *= COLOR.a;
	}
	base = mix(base, det.rgb, det.a);
	base *= exposure;
	if (ink_rim > 0.0) {
		float rv = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		base = mix(base, ink_color.rgb, smoothstep(ink_rim_range.x, ink_rim_range.y, rv) * ink_rim);
	}
	ALBEDO = base;
	EMISSION = (vertex_color_emission ? COLOR.rgb : emission.rgb) * emission_energy + base * fill;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}
