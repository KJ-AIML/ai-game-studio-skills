// Soft-toon, alpha-tested: character face decal (expression sprite sheet, UV offset per cell)
// and racket strings. Same light model as soft_toon.gdshader.
// Includes toon_light.gdshaderinc from the cozy-lookdev-godot-mobile skill (scripts/shaders/,
// installed at res://render/shaders/); that skill owns soft_toon, toon_light and outline.
shader_type spatial;
// Double-sided: racket strings must show from behind. No mipmaps on the alpha: the face sheet's
// eyes would fade below the cut at distance.
render_mode diffuse_lambert, specular_disabled, cull_disabled;

group_uniforms surface;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear, repeat_disable, hint_default_white;
// Sprite-sheet cell offset in UV (face expressions: (col, row) * 0.25).
uniform vec2 uv_offset = vec2(0.0);
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.5;
uniform float exposure = 1.0;   // same character lift as soft_toon.gdshader
uniform float fill = 0.0;
group_uniforms;

varying vec3 v_world;

#include "res://render/shaders/toon_light.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec4 t = texture(albedo_texture, UV + uv_offset);
	ALBEDO = albedo.rgb * t.rgb * exposure;
	EMISSION = ALBEDO * fill;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}
