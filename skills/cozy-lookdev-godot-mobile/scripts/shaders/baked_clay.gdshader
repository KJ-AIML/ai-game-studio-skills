// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy.
// Light-baked scenery (e.g. a room baked in Blender: vertex colour = albedo x baked Cycles light) drawn
// unshaded, with the clay pass breakup on top (references/clay-pass.md):
// fine world-space "thumb-pressed" value + warm/cool drift, a soft lift of the darkest baked
// tones, and the kit's light vignette. One noise fetch; no lights.
shader_type spatial;
render_mode unshaded, specular_disabled, fog_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D paint_noise : filter_linear_mipmap, repeat_enable;
uniform float clay_detail : hint_range(0.0, 0.4) = 0.06;
uniform float clay_tint_var : hint_range(0.0, 0.2) = 0.03;
uniform float clay_scale = 2.5;            // features per metre
uniform vec4 lift_color : source_color = vec4(0.36, 0.24, 0.18, 1.0);
uniform float lift : hint_range(0.0, 1.0) = 0.0;
uniform float vignette : hint_range(0.0, 0.5) = 0.0;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = COLOR.rgb * texture(albedo_texture, UV).rgb;
	vec2 p = vec2(dot(v_world, vec3(1.0, 0.0, 0.7)), dot(v_world, vec3(0.3, 1.0, -0.6))) * clay_scale * 0.25;
	float h = texture(paint_noise, p).r;
	float low = texture(paint_noise, p * 0.17 + 0.31).r;
	c *= 1.0 + (h - 0.5) * 2.0 * clay_detail;
	c *= mix(vec3(1.0 + clay_tint_var, 1.0, 1.0 - clay_tint_var), vec3(1.0 - clay_tint_var * 0.6, 1.0, 1.0 + clay_tint_var * 0.6), low);
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c, max(c, lift_color.rgb), lift * (1.0 - smoothstep(0.0, 0.06, l)));
	vec2 d = (SCREEN_UV - 0.5) * vec2(1.25, 1.0);
	ALBEDO = c * (1.0 - vignette * smoothstep(0.18, 0.62, dot(d, d)));
}
