// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock painted backdrop on an open cylinder around the play area, or on a flat card behind
// the far fence (flat_card = true): sky gradient, puffy
// clouds and two layers of rolling hills. Unlit and fog-exempt, so it keeps concept hues.
// All heights are world metres (ground = 0); place the cylinder anywhere.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, specular_disabled;

uniform vec4 sky_top : source_color = vec4(0.42, 0.72, 0.90, 1.0);
uniform vec4 sky_horizon : source_color = vec4(0.78, 0.91, 0.95, 1.0);
uniform vec4 cloud_color : source_color = vec4(0.99, 0.99, 0.97, 1.0);
uniform vec4 cloud_shade : source_color = vec4(0.80, 0.88, 0.94, 1.0);
uniform vec4 hill_far : source_color = vec4(0.62, 0.78, 0.55, 1.0);
uniform vec4 hill_near : source_color = vec4(0.47, 0.67, 0.38, 1.0);
uniform vec4 hill_near_shade : source_color = vec4(0.38, 0.56, 0.36, 1.0);
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float horizon_y = 3.0;
uniform float sky_height = 30.0;
uniform float far_height = 3.0;
uniform float near_height = 1.6;
uniform float cloud_low = 4.5;
uniform float cloud_high = 14.0;
// Flat card mode: horizontal coordinate = local x / card_width instead of the cylinder angle.
uniform bool flat_card = false;
uniform float card_width = 80.0;

varying vec3 v_local;

void vertex() {
	// world height, xz relative to the cylinder axis
	v_local = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_local.xz -= MODEL_MATRIX[3].xz;
}

void fragment() {
	float az = flat_card ? v_local.x / card_width + 0.5 : atan(v_local.x, v_local.z) / TAU + 0.5;
	float y = v_local.y;
	float e = clamp((y - horizon_y) / sky_height, 0.0, 1.0);
	vec3 c = mix(sky_horizon.rgb, sky_top.rgb, smoothstep(0.0, 0.6, e));
	// clouds: thresholded noise, flattened, brighter tops
	vec2 cp = vec2(az * 9.0, (y - cloud_low) / (cloud_high - cloud_low) * 1.4);
	float cn = texture(noise, cp).r * 0.7 + texture(noise, cp * 2.3 + 0.4).r * 0.3;
	float band = smoothstep(cloud_low, cloud_low + 1.5, y) * (1.0 - smoothstep(cloud_high - 3.0, cloud_high, y));
	float cloud = smoothstep(0.55, 0.62, cn) * band;
	vec3 cc = mix(cloud_shade.rgb, cloud_color.rgb, smoothstep(0.55, 0.75, cn));
	c = mix(c, cc, cloud);
	// hills
	float hf = horizon_y + far_height * (0.55 + 0.30 * sin(az * TAU * 3.0 + 1.3) + 0.15 * sin(az * TAU * 8.0));
	float hn = horizon_y - 0.5 + near_height * (0.6 + 0.4 * sin(az * TAU * 5.0 + 0.4) * sin(az * TAU * 2.0 + 2.0));
	if (y < hf) {
		c = hill_far.rgb;
	}
	if (y < hn) {
		float sh = smoothstep(0.0, 1.0, (hn - y) / max(near_height, 0.1));
		c = mix(hill_near.rgb, hill_near_shade.rgb, sh * 0.6);
	}
	ALBEDO = c;
}
