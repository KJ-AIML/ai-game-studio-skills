// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock soft-toon light model (shared). Include AFTER declaring `varying vec3 v_world;`
// and writing it in vertex(). Works on Mobile + Forward+ (custom light() is per-pixel, one
// DirectionalLight3D expected; omni/spot fall back to the same ramp with distance attenuation).
//
// Ramp: a GradientTexture1D whose RED channel maps half-lambert (0..1) -> lit amount (0..1).
// Two or three plateaus with short linear ramps between them = soft painterly bands.

group_uniforms toon_light;
uniform sampler2D light_ramp : filter_linear, repeat_disable;
uniform vec4 shadow_tint : source_color = vec4(0.62, 0.62, 0.72, 1.0);
uniform float shadow_tint_strength : hint_range(0.0, 1.0) = 0.6;
// How strongly cast shadows (ATTENUATION) darken. <1 keeps shadowed areas airy.
uniform float cast_shadow_strength : hint_range(0.0, 1.0) = 0.9;
// Remaps the soft PCF edge into a narrower, painted edge.
uniform vec2 cast_shadow_edge = vec2(0.05, 0.95);
// Fake canopy dapple: a painted tiling leaf-shadow texture (dapple_texture.gd), 1 fetch.
uniform sampler2D dapple_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float dapple_strength : hint_range(0.0, 1.0) = 0.0;
uniform float dapple_scale = 0.2; // texture tiles per metre
// Where the (off-screen) canopy is: world xz centre, radius, soft edge. radius 0 = everywhere.
uniform vec4 dapple_zone = vec4(0.0, 0.0, 0.0, 1.0);
// Baked static shadows (static_shadow_baker.gd): R = shadow, over world rect (x, z, w, d).
uniform sampler2D static_shadow : filter_linear, repeat_disable, hint_default_black;
uniform vec4 static_shadow_rect = vec4(-1.0, -1.0, 2.0, 2.0);
uniform float static_shadow_strength : hint_range(0.0, 1.0) = 0.0;
group_uniforms toon_rim;
uniform vec4 rim_color : source_color = vec4(1.0, 0.92, 0.78, 1.0);
uniform float rim_strength : hint_range(0.0, 2.0) = 0.35;
uniform float rim_width : hint_range(0.01, 1.0) = 0.35;
group_uniforms toon_clay;
// Clay pass (references/clay-pass.md): coloured hemisphere fill (cool sky on
// up-facing, warm ground bounce on down-facing shade), warm scatter on the terminator, a broad
// low clay sheen, and a very light screen vignette applied by the surface shaders.
uniform vec4 bounce_tint : source_color = vec4(0.98, 0.78, 0.62, 1.0);
uniform float hemi_fill : hint_range(0.0, 1.0) = 0.0;     // 0 = flat shadow_tint fill (old)
uniform vec4 scatter_color : source_color = vec4(1.0, 0.52, 0.36, 1.0);
uniform float scatter_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 sheen_color : source_color = vec4(1.0, 0.95, 0.86, 1.0);
uniform float sheen_strength : hint_range(0.0, 0.5) = 0.0;
uniform float sheen_power = 6.0;
uniform float vignette : hint_range(0.0, 0.5) = 0.0;
group_uniforms toon_paint;
uniform sampler2D paint_noise : filter_linear_mipmap, repeat_enable;
uniform float paint_noise_scale = 0.35;
// Shifts the band edges by world-space noise so terminators look brushed, not CG-smooth.
uniform float paint_noise_strength : hint_range(0.0, 0.5) = 0.12;
group_uniforms;

// Very light vignette, applied to ALBEDO by the surface shaders (no extra full-screen pass).
vec3 clay_vignette(vec3 c, vec2 suv) {
	vec2 d = (suv - 0.5) * vec2(1.25, 1.0);
	return c * (1.0 - vignette * smoothstep(0.18, 0.62, dot(d, d)));
}

float toon_paint_value() {
	vec2 p = v_world.xz * paint_noise_scale + vec2(v_world.y * 0.61, v_world.y * 0.37);
	return texture(paint_noise, p).r;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float half_l = ndl * 0.5 + 0.5;
	half_l += (toon_paint_value() - 0.5) * paint_noise_strength;

	float att = ATTENUATION;
	float cast_sh = smoothstep(cast_shadow_edge.x, cast_shadow_edge.y, att);
	cast_sh = mix(1.0, cast_sh, cast_shadow_strength);
	if (dapple_strength > 0.0) {
		float dn = texture(dapple_tex, v_world.xz * dapple_scale).r;
		float zone = dapple_zone.z > 0.0 ? 1.0 - smoothstep(dapple_zone.z - dapple_zone.w, dapple_zone.z, distance(v_world.xz, dapple_zone.xy)) : 1.0;
		cast_sh *= 1.0 - dapple_strength * zone * dn;
	}
	if (static_shadow_strength > 0.0) {
		vec2 suv = (v_world.xz - static_shadow_rect.xy) / static_shadow_rect.zw;
		// min, not multiply: where a baked shadow overlaps a live one it must not get darker.
		cast_sh = min(cast_sh, 1.0 - static_shadow_strength * texture(static_shadow, suv).r);
	}

	float ramp_lit = texture(light_ramp, vec2(clamp(half_l, 0.01, 0.99), 0.5)).r;
	float lit = ramp_lit * cast_sh;
	vec3 lc = LIGHT_COLOR / PI;
	float lum = dot(lc, vec3(0.2126, 0.7152, 0.0722));

	DIFFUSE_LIGHT += lc * lit;
	// Sky-tinted fill only where the sun does not reach; with hemi_fill the shade facing the
	// ground picks up a warm bounce instead (coloured ambient, not grey).
	vec3 fill_col = shadow_tint.rgb;
	if (hemi_fill > 0.0) {
		float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y * 0.5 + 0.5;
		fill_col = mix(fill_col, mix(bounce_tint.rgb, shadow_tint.rgb, smoothstep(0.2, 0.85, up)), hemi_fill);
	}
	DIFFUSE_LIGHT += fill_col * lum * shadow_tint_strength * (1.0 - lit);
	// Warm light scattering through the soft terminator (clay / fur), peaks where lit ~ 0.5.
	if (scatter_strength > 0.0) {
		float tb = ramp_lit * (1.0 - ramp_lit) * 4.0;
		DIFFUSE_LIGHT += lc * scatter_color.rgb * scatter_strength * tb * mix(0.4, 1.0, cast_sh);
	}
	// Broad, low clay sheen (not a CG hotspot).
	if (sheen_strength > 0.0) {
		float nh = clamp(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0, 1.0);
		SPECULAR_LIGHT += lc * sheen_color.rgb * sheen_strength * pow(nh, sheen_power) * cast_sh;
	}

#ifdef TOON_TRANSLUCENCY
	// Sun shining through leaves when seen against the light.
	float through = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 4.0);
	DIFFUSE_LIGHT += lc * translucency_color.rgb * translucency * through * cast_sh;
#endif

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = smoothstep(1.0 - rim_width, 1.0, 1.0 - ndv);
	float back = clamp(dot(-VIEW, LIGHT) * 0.5 + 0.5, 0.0, 1.0);
	float rim_mask = smoothstep(-0.15, 0.35, ndl) * cast_sh;
	SPECULAR_LIGHT += rim_color.rgb * lc * rim * rim_strength * mix(0.35, 1.0, back) * rim_mask;
}
