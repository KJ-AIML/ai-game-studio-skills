// Liquid Glass (iOS 26 style, dark graphite tuning) for Godot 4.x canvas items, Mobile renderer.
// From PolyDock core/ui_kit/glass (see ../../../references/liquid-glass-godot.md).
// Reads the screen behind the item (hint_screen_texture → one back-buffer copy + mip chain per
// frame for ALL glass), blurs it via mip LOD, bends it at the rim (lens), then applies a recipe
// measured from macOS Control Center / Letterboxd iOS 26 screenshots:
//   clear   rgba(38,38,43,.46–.64 adaptive) · blur 10 · saturate 1.6 · brightness .86
//   regular rgba(40,40,45,.66)              · blur 22
//   sheet   tint 34 % → rgba(26,26,30,.68) → rgba(22,22,26,.78) · blur 34 · sat 1.5 · bright .8
// plus a 1 px conic rim (≤ 42 % white toward the light), inset top/bottom lines, a faint sheen
// and a soft drop shadow. Lengths are the Control's local px; dFdx/dFdy convert to screen UV
// (canvas stretch, HiDPI, scale tweens). Budget: ≤ 6 per screen, ≤ 3 with refraction, no glass
// on glass, no glass over a running 3D scene.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;

uniform vec2 a_center = vec2(100.0, 30.0);
uniform vec2 a_half = vec2(100.0, 30.0);
uniform float a_radius = 30.0;
uniform int variant = 0;            // 0 regular, 1 clear, 2 sheet
uniform float blur_px = 22.0;       // CSS blur radius in local px
uniform float saturation = 1.6;
uniform float brightness = 0.86;
uniform vec4 fill : source_color = vec4(0.157, 0.157, 0.176, 0.66);
uniform vec4 fill_bright : source_color = vec4(0.149, 0.149, 0.169, 0.64); // clear: fill over bright art
uniform vec3 sheet_tint : source_color = vec3(0.165, 0.169, 0.184);
uniform float tint_mix = 0.34;
uniform float refraction = 0.0;     // lens offset at the rim (px); ≤ 3 lens items per screen
uniform float bezel = 18.0;
uniform float rim = 1.0;            // rim strength multiplier (sheet .6)
uniform float light_angle = -0.785; // radians, clockwise from up (CSS --la)
uniform vec2 sheen_pos = vec2(-0.35, -0.6); // CSS --sx/--sy
uniform float shadow_alpha = 0.5;
uniform float shadow_px = 28.0;
uniform float shadow_dy = 10.0;
uniform float press = 0.0;          // 0..1 interactive: brighter glass + rim

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float sd_round_box(vec2 p, vec2 c, vec2 h, float r) {
	r = min(r, min(h.x, h.y));
	vec2 q = abs(p - c) - h + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec3 saturate_rgb(vec3 c, float s) {
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	return clamp(mix(vec3(l), c, s), 0.0, 1.0);
}

// CSS conic rim stops (v2): white alpha by angle from the light, degrees.
float rim_alpha(float deg) {
	deg = mod(deg, 360.0);
	if (deg < 40.0) return mix(0.42, 0.16, deg / 40.0);
	if (deg < 100.0) return mix(0.16, 0.04, (deg - 40.0) / 60.0);
	if (deg < 140.0) return mix(0.04, 0.02, (deg - 100.0) / 40.0);
	if (deg < 180.0) return mix(0.02, 0.18, (deg - 140.0) / 40.0);
	if (deg < 225.0) return mix(0.18, 0.04, (deg - 180.0) / 45.0);
	if (deg < 280.0) return mix(0.04, 0.02, (deg - 225.0) / 55.0);
	if (deg < 330.0) return mix(0.02, 0.14, (deg - 280.0) / 50.0);
	return mix(0.14, 0.42, (deg - 330.0) / 30.0);
}

void fragment() {
	vec2 p = local_pos;
	float d = sd_round_box(p, a_center, a_half, a_radius);
	float lpp = max(length(vec2(dFdx(p.x), dFdy(p.x))), 1e-4); // local px per screen px
	float aa = clamp(0.5 - d / lpp, 0.0, 1.0);
	float sh = shadow_alpha * (1.0 - smoothstep(-8.0, shadow_px, sd_round_box(p - vec2(0.0, shadow_dy), a_center, a_half, a_radius)));
	sh *= 1.0 - aa;
	if (aa <= 0.0) {
		COLOR = vec4(0.0, 0.0, 0.0, sh);
	} else {
		float dpx = dFdx(p.x);
		float dpy = dFdy(p.y);
		vec2 uv_per_px = vec2(dFdx(SCREEN_UV.x) / (abs(dpx) > 1e-5 ? dpx : 1e-5),
			dFdy(SCREEN_UV.y) / (abs(dpy) > 1e-5 ? dpy : 1e-5));
		vec2 e = vec2(1.0, 0.0);
		vec2 n = vec2(sd_round_box(p + e.xy, a_center, a_half, a_radius) - sd_round_box(p - e.xy, a_center, a_half, a_radius),
			sd_round_box(p + e.yx, a_center, a_half, a_radius) - sd_round_box(p - e.yx, a_center, a_half, a_radius));
		n = n / max(length(n), 1e-4);
		// lens (clear controls over art): squeezed backdrop at the rim
		float t = clamp(-d / max(bezel, 0.001), 0.0, 1.0);
		float cap = sqrt(max(1.0 - (1.0 - t) * (1.0 - t), 0.0));
		vec2 uv = SCREEN_UV - n * (1.0 - cap) * refraction * uv_per_px;
		// blur: CSS radius (local px) → screen px → mip LOD; 4 jittered taps hide mip blocks
		float bpx = blur_px / lpp;
		float lod = log2(max(bpx * 0.9, 1.0));
		vec3 col;
		if (variant == 2) {
			// big sheets: one tap half a level higher (the dark fill hides mip blocks)
			col = textureLod(screen_tex, uv, lod + 0.5).rgb;
		} else {
			vec2 j = uv_per_px * blur_px * 0.35;
			col = (textureLod(screen_tex, uv + vec2(j.x, j.y), lod).rgb + textureLod(screen_tex, uv + vec2(-j.x, j.y), lod).rgb
				+ textureLod(screen_tex, uv + vec2(j.x, -j.y), lod).rgb + textureLod(screen_tex, uv - j, lod).rgb) * 0.25;
		}
		col = saturate_rgb(col, saturation) * brightness;
		float rel_y = clamp((p.y - (a_center.y - a_half.y)) / max(a_half.y * 2.0, 1.0), 0.0, 1.0);
		if (variant == 2) {
			vec3 top = mix(vec3(0.133, 0.133, 0.149), sheet_tint, tint_mix);
			float top_a = mix(0.62, 1.0, tint_mix);
			vec4 g = rel_y < 0.48 ? mix(vec4(top, top_a), vec4(0.102, 0.102, 0.118, 0.68), rel_y / 0.48)
				: mix(vec4(0.102, 0.102, 0.118, 0.68), vec4(0.086, 0.086, 0.102, 0.78), (rel_y - 0.48) / 0.52);
			col = mix(col, g.rgb, g.a);
			float top_px = p.y - (a_center.y - a_half.y);
			col += vec3(0.035) * (1.0 - smoothstep(0.0, 80.0, top_px));
		} else {
			vec4 f = fill;
			if (variant == 1) {
				float bl = dot(textureLod(screen_tex, SCREEN_UV, 6.0).rgb, vec3(0.2126, 0.7152, 0.0722));
				f = mix(fill, fill_bright, smoothstep(0.35, 0.8, bl));
			}
			col = mix(col, f.rgb, f.a);
			// top-lit gradient: .05 → 0 at 42 % → .015
			col += vec3(rel_y < 0.42 ? mix(0.05, 0.0, rel_y / 0.42) : mix(0.0, 0.015, (rel_y - 0.42) / 0.58));
			// inner glow 18 px .03
			col += vec3(0.03) * (1.0 - smoothstep(0.0, 18.0, -d));
		}
		// sheen: soft hot spot toward the light
		vec2 rel = (p - a_center) / max(a_half, vec2(1.0));
		vec2 sc = vec2(sheen_pos.x * 0.76, sheen_pos.y * 1.04);
		float sheen = 1.0 - smoothstep(0.0, 1.2, length((rel - sc) / vec2(0.9, 0.7)));
		col += vec3(0.14 * 0.35 * sheen) * (variant == 2 ? 0.0 : 1.0);
		// inset lines: top 1 px (.16 / sheet .14), bottom 1 px (.06), .5 px ring (.07)
		float edge1 = 1.0 - smoothstep(0.0, lpp * 1.2 + 0.2, -d);
		float topness = smoothstep(0.2, 0.9, -n.y);
		float botness = smoothstep(0.2, 0.9, n.y);
		col += vec3(edge1 * (topness * (variant == 2 ? 0.14 : 0.16) + botness * 0.06 + 0.035));
		// conic rim toward the light
		vec2 dir = p - a_center;
		float ang = degrees(atan(dir.x, -dir.y) - light_angle);
		col += vec3(edge1 * rim_alpha(ang) * rim * (1.0 + press * 0.6));
		col *= 1.0 + press * 0.12;
		COLOR = vec4(col * aa / max(aa + sh, 1e-4), aa + sh);
	}
}
