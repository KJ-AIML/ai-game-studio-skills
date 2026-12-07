// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock leaf cards: alpha-scissor leaf atlas on quads whose normals point away from a
// sphere centre (baked per lobe by leaf_bush_builder.gd, or overridden here per instance),
// so a cloud of cards lights like one soft volume. Wind sway in vertex().
// Vertex COLOR channels (written by the builder): r = depth in volume (0 inner .. 1 outer),
// g = per-card random, b = wind weight (0 at base .. 1 at top).
// CUSTOM0.xyz = true card (face) normal, used to fade cards seen edge-on.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;

#define TOON_TRANSLUCENCY

group_uniforms leaves;
uniform sampler2D leaf_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.45;
uniform vec4 leaf_color : source_color = vec4(0.45, 0.68, 0.25, 1.0);
uniform vec4 leaf_inner_color : source_color = vec4(0.28, 0.46, 0.24, 1.0);
uniform vec4 leaf_tip_color : source_color = vec4(0.78, 0.85, 0.35, 1.0);
uniform float hue_jitter : hint_range(0.0, 0.5) = 0.05;
uniform float inner_darkening : hint_range(0.0, 1.0) = 0.25;
// Cards closer to edge-on than this get cut (avoids thin sliver noise).
uniform vec2 edge_fade = vec2(0.15, 0.35);
uniform vec4 translucency_color : source_color = vec4(0.9, 1.0, 0.45, 1.0);
uniform float translucency : hint_range(0.0, 2.0) = 0.35;
group_uniforms normals;
// 0 = use baked (per-lobe) normals. 1 = recompute from `instance_center` (object space).
instance uniform float spherize_override = 0.0;
instance uniform vec3 instance_center = vec3(0.0);
group_uniforms wind;
uniform float wind_strength = 0.05;
uniform float wind_speed = 1.3;
uniform float flutter_strength = 0.025;
group_uniforms;

varying vec3 v_world;
varying vec3 v_card_n; // view space

#include "res://render/shaders/toon_light.gdshaderinc"

void vertex() {
	if (spherize_override > 0.0) {
		NORMAL = normalize(mix(NORMAL, normalize(VERTEX - instance_center), spherize_override));
	}
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = COLOR.b;
	float t = TIME * wind_speed;
	float sway = sin(t + wp.x * 0.45 + wp.z * 0.3) + 0.35 * sin(t * 2.3 + wp.z * 0.9);
	float flutter = sin(t * 4.1 + COLOR.g * 40.0 + wp.y * 3.0);
	VERTEX.x += (sway * wind_strength + flutter * flutter_strength) * w;
	VERTEX.z += (cos(t * 0.8 + wp.x * 0.5) * wind_strength * 0.6 + flutter * flutter_strength * 0.5) * w;
	VERTEX.y += flutter * flutter_strength * 0.5 * w;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_card_n = normalize((MODELVIEW_MATRIX * vec4(CUSTOM0.xyz, 0.0)).xyz);
}

void fragment() {
	vec4 tex = texture(leaf_atlas, UV);
	// Godot flips NORMAL on back faces with cull_disabled; the volume normal must not flip.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float depth = COLOR.r;
	vec3 c = mix(leaf_inner_color.rgb, leaf_color.rgb, smoothstep(0.0, 1.0, mix(1.0, depth, inner_darkening)));
	// Per-card jitter toward the tip color (yellow-green) or a deeper green.
	float j = (COLOR.g - 0.5) * 2.0;
	c = mix(c, j > 0.0 ? leaf_tip_color.rgb : leaf_inner_color.rgb, abs(j) * hue_jitter);
	// Atlas RGB carries painted leaf value (vein, edge highlight).
	// Atlas is 3x2; bottom-middle/right cells (4, 5) are painted flowers: keep their colour.
	bool flower = UV.x > 0.334 && UV.y > 0.5;
	c = flower ? tex.rgb * mix(0.85, 1.0, depth) : c * tex.rgb;
	ALBEDO = c;
	ALPHA = tex.a * smoothstep(edge_fade.x, edge_fade.y, abs(dot(normalize(v_card_n), VIEW)));
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	// Alpha-to-coverage (needs MSAA): soft, non-shimmering card edges.
	ALPHA_ANTIALIASING_EDGE = alpha_cut;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(leaf_atlas, 0));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
