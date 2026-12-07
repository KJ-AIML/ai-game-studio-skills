// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock painted hard court (shared by grass_ground and court_surface).
// Court centred on `court_center` (world xz), long axis = Z, net at court_center.y.
// Needs `paint_noise` (from toon_light.gdshaderinc) declared before inclusion.

group_uniforms court;
uniform vec2 court_center = vec2(0.0);
uniform vec2 court_size = vec2(8.5, 18.0);      // doubles width (x), length (z)
uniform vec2 surround_size = vec2(0.0);         // painted surround; 0 = court only / off
uniform float singles_inset = 1.05;
uniform float service_dist = 4.9;               // service line distance from the net
uniform vec4 court_color : source_color = vec4(0.30, 0.48, 0.74, 1.0);
uniform vec4 surround_color : source_color = vec4(0.79, 0.45, 0.42, 1.0);
// Optional far->near surround gradient (far = -Z end). Off when surround_gradient = false.
uniform bool surround_gradient = false;
uniform vec4 surround_far : source_color = vec4(0.94, 0.56, 0.50, 1.0);
uniform vec4 surround_near : source_color = vec4(0.85, 0.44, 0.42, 1.0);
// Low-frequency brush value noise on the surround (std ~ 0.3 * amount).
uniform float surround_brush = 0.1;
uniform vec4 line_color : source_color = vec4(0.96, 0.95, 0.90, 1.0);
uniform float line_width = 0.05;                // ITF 5 cm (TB.LINE_WIDTH)
uniform float line_wobble = 0.01;               // hand-drawn waviness in metres (keep small: line calls)
uniform float wear = 0.08;                      // paint value breakup
group_uniforms;

float court_line_dist(float x, float c) { return abs(x - c); }

// Returns painted colour; `coverage` = 1 inside the surround (or court), 0 outside.
vec3 court_paint(vec2 world_xz, vec3 base, out float coverage) {
	vec2 p = world_xz - court_center;
	float nlow = texture(paint_noise, world_xz * 0.09).r;
	float nhi = texture(paint_noise, world_xz * 0.9 + 0.5).r;
	vec2 q = p + (vec2(texture(paint_noise, vec2(p.y * 0.25, 0.13)).r,
		texture(paint_noise, vec2(0.71, p.x * 0.25)).r) - 0.5) * 2.0 * line_wobble;
	vec2 h = court_size * 0.5;
	vec2 hs = max(surround_size, court_size) * 0.5;
	bool in_court = abs(q.x) < h.x && abs(q.y) < h.y;
	bool in_sur = abs(p.x) < hs.x && abs(p.y) < hs.y;
	coverage = in_sur ? 1.0 : 0.0;
	if (!in_sur) {
		return base;
	}
	vec3 sur = surround_color.rgb;
	if (surround_gradient) {
		sur = mix(surround_far.rgb, surround_near.rgb, smoothstep(-hs.y, hs.y, p.y));
	}
	vec3 c;
	if (in_court) {
		c = court_color.rgb * (1.0 + (nlow - 0.5) * 2.0 * wear + (nhi - 0.5) * wear * 0.6);
	} else {
		float nb = texture(paint_noise, world_xz * 0.05 + 0.21).r;
		c = sur * (1.0 + (nb - 0.5) * 2.0 * surround_brush);
	}
	// ITF: every line lies INSIDE the area it bounds (its outer edge is the boundary), so a line
	// of width w is centred w/2 inside. The centre service line and centre mark are centred.
	float hw = line_width * 0.5;
	float d = 1e3;
	if (abs(q.y) <= h.y) {
		d = min(d, court_line_dist(abs(q.x), h.x - hw));                       // doubles sidelines
		d = min(d, court_line_dist(abs(q.x), h.x - singles_inset - hw));       // singles sidelines
	}
	if (abs(q.x) <= h.x) {
		d = min(d, court_line_dist(abs(q.y), h.y - hw));                       // baselines
	}
	if (abs(q.x) <= h.x - singles_inset) {
		d = min(d, court_line_dist(abs(q.y), service_dist - hw));              // service lines
	}
	if (abs(q.y) <= service_dist) {
		d = min(d, court_line_dist(q.x, 0.0));                                 // centre service line
	}
	if (abs(q.y) > h.y - 0.1 && abs(q.y) < h.y) {
		d = min(d, court_line_dist(q.x, 0.0));                                 // centre marks (0.1 m)
	}
	float lw = line_width * (0.95 + 0.1 * nhi);
	float aa = max(fwidth(d), 0.002);
	float l = 1.0 - smoothstep(lw * 0.5 - aa, lw * 0.5 + aa, d);
	// brush texture: coverage breaks up slightly along the stroke
	float brush = texture(paint_noise, q * vec2(2.7, 2.7) + 0.9).r;
	return mix(c, line_color.rgb * (0.94 + 0.06 * nhi), l * (0.78 + 0.22 * smoothstep(0.3, 0.7, brush)));
}
