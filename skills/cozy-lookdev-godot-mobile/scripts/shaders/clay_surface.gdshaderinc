// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy.
// Clay / plasticine surface breakup (references/clay-pass.md): one extra
// paint_noise fetch gives a fine "thumb-pressed" value + warm/cool variation and a tiny
// screen-derivative bump, so flats are never one uniform colour. Include AFTER
// toon_light.gdshaderinc (needs paint_noise). Costs ~1 fetch + a few ALU; 0 = off.

group_uniforms clay_surface;
uniform float clay_detail : hint_range(0.0, 0.4) = 0.0;   // albedo value variation
uniform float clay_tint_var : hint_range(0.0, 0.2) = 0.0; // warm/cool hue drift
uniform float clay_bump : hint_range(0.0, 0.05) = 0.0;    // bump height in metres (normal wobble)
uniform float clay_scale = 3.0;                           // features per metre (or per UV unit)
uniform bool clay_use_uv = false;                         // skinned characters: UV space (no swimming)
group_uniforms;

float clay_height(vec3 wpos, vec2 uv) {
	vec2 p = clay_use_uv ? uv * clay_scale
		: vec2(dot(wpos, vec3(1.0, 0.0, 0.7)), dot(wpos, vec3(0.3, 1.0, -0.6))) * clay_scale * 0.25;
	return texture(paint_noise, p).r;
}

vec3 clay_albedo(vec3 base, float h, float low) {
	base *= 1.0 + (h - 0.5) * 2.0 * clay_detail;
	vec3 drift = mix(vec3(1.0 + clay_tint_var, 1.0, 1.0 - clay_tint_var),
		vec3(1.0 - clay_tint_var * 0.6, 1.0, 1.0 + clay_tint_var * 0.6), low);
	return base * drift;
}

// Surface-gradient bump from a screen-space height (Mikkelsen 2010), view space.
vec3 clay_normal(vec3 n, vec3 vpos, float h) {
	vec3 dpdx = dFdx(vpos);
	vec3 dpdy = dFdy(vpos);
	vec3 r1 = cross(dpdy, n);
	vec3 r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	return normalize(abs(det) * n - clay_bump * grad);
}
