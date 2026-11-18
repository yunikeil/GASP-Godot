shader_type spatial;

uniform vec3 tint : source_color;
uniform bool floor_grid;
uniform bool landscape = false;
varying vec3 world;
varying vec3 face;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = abs(NORMAL);
}

float lattice(vec2 uv, float width) {
	vec2 span = max(fwidth(uv), vec2(0.0001));
	vec2 d = abs(fract(uv + 0.5) - 0.5) / span;
	return (1.0 - smoothstep(0.0, width, min(d.x, d.y))) * (1.0 - smoothstep(0.25, 0.7, max(span.x, span.y)));
}

void fragment() {
	vec2 plane = (landscape || face.y > 0.5) ? world.xz : (face.z > 0.5 ? world.xy : world.zy);
	float fine = lattice(plane * 4.0, 0.7);
	float grid = lattice(plane, 1.0);
	float major = lattice(plane * 0.25, 1.2);
	vec3 base = tint;
	if (landscape) {
		// Project in world metres so the neighbouring floor grid lines up.
		float rise = smoothstep(0.0, 6.1, world.y);
		base = mix(tint * vec3(0.72, 0.84, 0.9), tint * vec3(1.32, 1.06, 0.92), rise);
		base *= mix(0.72, 1.0, face.y);
	} else if (floor_grid) {
		float lane = abs(mod(world.x+4.0,8.0)-4.0);
		float track = (1.0-smoothstep(1.95,2.0,lane))*step(abs(world.x),26.0)*step(22.0,-world.z)*step(-world.z,84.0);
		base *= 1.0 + 0.12 * track;
	}
	ALBEDO = base * (1.0 - 0.11*fine - 0.24*grid - 0.19*major);
	ROUGHNESS = 0.96;
}
