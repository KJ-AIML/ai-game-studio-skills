// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// Crowd: one merged spectator mesh drawn by a MultiMesh. Vertex COLOR is a part mask
// (r = fur, g = shirt, b = dark features). INSTANCE_CUSTOM.rgb = fur colour (linear),
// INSTANCE_CUSTOM.a = shirt index / 8. Idle bob from INSTANCE_ID. No outlines, no shadows.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform float bob_height = 0.05;
uniform float bob_speed = 2.6;
uniform float albedo_scale = 0.85;
// < 1 mutes the shirt palette toward grey (avoids a candy-blob crowd).
uniform float shirt_saturation = 0.55;
// Rim darkening = cheap outline for the crowd (no inverted hull).
uniform vec4 rim_ink : source_color = vec4(0.353, 0.227, 0.173, 1.0);
uniform vec2 rim_ink_range = vec2(0.55, 0.8);
// Saturated shirt palette (linear).
const vec3 SHIRTS[8] = vec3[8](vec3(0.86, 0.12, 0.10), vec3(0.95, 0.55, 0.05), vec3(0.20, 0.55, 0.12),
	vec3(0.55, 0.20, 0.70), vec3(0.95, 0.80, 0.10), vec3(0.08, 0.45, 0.45), vec3(0.90, 0.30, 0.45),
	vec3(0.95, 0.95, 0.90));
const vec3 DARK = vec3(0.05, 0.035, 0.03);

varying vec3 v_world;
varying vec3 v_fur;
varying vec3 v_shirt;

#include "res://render/shaders/toon_light.gdshaderinc"

void vertex() {
	float ph = float(INSTANCE_ID) * 1.618;
	VERTEX.y += abs(sin(TIME * bob_speed + ph)) * bob_height * step(0.5, fract(ph * 0.37) + 0.3);
	v_fur = INSTANCE_CUSTOM.rgb;
	vec3 sh = SHIRTS[int(clamp(INSTANCE_CUSTOM.a * 8.0, 0.0, 7.0))];
	v_shirt = mix(vec3(dot(sh, vec3(0.2126, 0.7152, 0.0722))), sh, shirt_saturation);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 m = COLOR.rgb;
	vec3 a = (v_fur * m.r + v_shirt * m.g + DARK * m.b) / max(m.r + m.g + m.b, 0.001) * albedo_scale;
	float rimv = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = mix(a, rim_ink.rgb, smoothstep(rim_ink_range.x, rim_ink_range.y, rimv) * 0.9);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
