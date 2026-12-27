shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform vec3 paper_color : source_color = vec3(0.9, 0.86, 0.74);
uniform vec3 line_color : source_color = vec3(0.74, 0.68, 0.56);
uniform float line_strength = 0.28;
// Lines (sheet edges) per metre of stack height.
uniform float lines_per_meter = 1800.0;
// Width of a line as a fraction of the gap between lines.
uniform float line_width = 0.12;

varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	// The lines are only a few pixels apart at reading distance. Drawn hard,
	// they alias and crawl as the head moves (it reads as z-fighting), so
	// each line is anti-aliased over a pixel and, as they close up toward a
	// pixel apart, they fade into their average tone.
	float coord = local_position.y * lines_per_meter;
	float per_pixel = max(fwidth(coord), 1e-5);
	float dist = abs(fract(coord + 0.5) - 0.5);
	float half_width = line_width * 0.5;
	float line = 1.0 - smoothstep(half_width - per_pixel * 0.5, half_width + per_pixel * 0.5, dist);
	float resolved = 1.0 - smoothstep(0.15, 0.4, per_pixel);
	float amount = mix(line_width, line, resolved);
	ALBEDO = mix(paper_color, line_color, amount * line_strength);
	ROUGHNESS = 0.94;
	SPECULAR = 0.1;
}
