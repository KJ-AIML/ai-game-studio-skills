// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock ground: soft grass color patches + painted dirt mask (path / clay) +
// optional painted court + surround (court_paint.gdshaderinc), all in world space, lit with the soft-toon ramp.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

group_uniforms grass;
uniform vec4 grass_dark : source_color = vec4(0.42, 0.48, 0.26, 1.0);
uniform vec4 grass_light : source_color = vec4(0.62, 0.64, 0.34, 1.0);
uniform vec4 grass_warm : source_color = vec4(0.80, 0.74, 0.46, 1.0);
uniform float patch_scale = 0.06;
uniform float warm_amount : hint_range(0.0, 1.0) = 0.4;
group_uniforms dirt;
// R = dirt amount, G = 1 path / 0 clay. Mapped over `mask_rect` (world x, z, width, depth).
uniform sampler2D dirt_mask : filter_linear, repeat_disable, hint_default_black;
uniform vec4 mask_rect = vec4(-20.0, -20.0, 40.0, 40.0);
uniform vec4 dirt_color : source_color = vec4(0.66, 0.50, 0.36, 1.0);
uniform vec4 dirt_light : source_color = vec4(0.84, 0.72, 0.56, 1.0);
uniform vec4 path_color : source_color = vec4(0.70, 0.64, 0.56, 1.0);
uniform vec4 path_light : source_color = vec4(0.78, 0.74, 0.66, 1.0);
uniform float edge_noise = 0.5;
group_uniforms detail;
// Tiling painted detail (ground_detail.gd): R = clover/blade stamps (signed around 0.5),
// G = pebbles (used inside dirt), B = flower specks (used on grass).
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float detail_tile = 3.0;
uniform vec4 pebble_color : source_color = vec4(0.56, 0.50, 0.44, 1.0);
uniform vec4 flower_color : source_color = vec4(0.98, 0.96, 0.90, 1.0);
uniform bool court_enabled = false;

varying vec3 v_world;

#include "res://render/shaders/toon_light.gdshaderinc"
#include "res://render/shaders/court_paint.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world.xz;
	float n1 = texture(paint_noise, p * patch_scale).r;
	float n2 = texture(paint_noise, p * patch_scale * 3.1 + 0.37).r;
	vec3 g = mix(grass_dark.rgb, grass_light.rgb, smoothstep(0.35, 0.65, n1));
	g = mix(g, grass_warm.rgb, smoothstep(0.6, 0.85, n2) * warm_amount);

	vec2 muv = (p - mask_rect.xy) / mask_rect.zw;
	vec2 mk = texture(dirt_mask, muv).rg;
	float m = mk.r;
	float n3 = texture(paint_noise, p * 1.7 + 0.11).r;
	m += (n2 - 0.5) * edge_noise + (n3 - 0.5) * edge_noise * 0.5;
	float dirt = smoothstep(0.42, 0.52, m);
	float dl = smoothstep(0.3, 0.8, n1) * 0.5 + smoothstep(0.6, 1.0, m) * 0.35;
	vec3 d = mix(mix(dirt_color.rgb, dirt_light.rgb, dl), mix(path_color.rgb, path_light.rgb, dl), mk.g);
	vec4 dt = texture(detail_tex, p / detail_tile);
	// stamps: >0.5 lighter blade/clover tops, <0.5 darker gaps
	g *= 1.0 + (dt.r - 0.5) * 0.5;
	g = mix(g, flower_color.rgb, dt.b * (1.0 - smoothstep(0.3, 0.5, m)));
	d = mix(d, pebble_color.rgb * (0.85 + 0.3 * dt.r), dt.g * 0.85);
	vec3 c = mix(g, d, dirt);

	// Painted court + surround (court_paint.gdshaderinc) on the same plane: one draw call.
	float cov;
	if (court_enabled) {
		c = court_paint(p, c, cov);
	}
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
