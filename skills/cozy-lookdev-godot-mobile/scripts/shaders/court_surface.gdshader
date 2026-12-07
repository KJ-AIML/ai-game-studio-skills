// From PolyDock: app/cartridges/tennis_brothers/env/shaders. Generic copy: fix the #include path.
// PolyDock painted hard court on its own plane (court + surround). For a single ground plane
// use grass_ground.gdshader with `surround_size` set instead.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

varying vec3 v_world;

#include "res://render/shaders/toon_light.gdshaderinc"
#include "res://render/shaders/court_paint.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float cov;
	ALBEDO = court_paint(v_world.xz, vec3(0.0), cov);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
