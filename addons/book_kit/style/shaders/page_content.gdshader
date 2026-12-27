shader_type spatial;
render_mode cull_disabled, unshaded;

uniform sampler2D page_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 paper_color : source_color = vec3(0.96, 0.94, 0.88);
uniform float atlas_split = 0.5;

void fragment() {
	float inset = 0.0015;
	vec2 uv = clamp(UV, vec2(inset), vec2(1.0 - inset));
	if (!FRONT_FACING) {
		uv.x = 1.0 - uv.x;
	}
	vec2 atlas_uv = FRONT_FACING
		? vec2(uv.x * atlas_split, uv.y)
		: vec2(atlas_split + uv.x * atlas_split, uv.y);
	atlas_uv.x = clamp(atlas_uv.x, inset, 1.0 - inset);
	vec4 content = texture(page_atlas, atlas_uv);
	float edge_mask = smoothstep(0.0, 0.004, UV.x)
		* smoothstep(0.0, 0.004, 1.0 - UV.x)
		* smoothstep(0.0, 0.004, UV.y)
		* smoothstep(0.0, 0.004, 1.0 - UV.y);
	ALBEDO = mix(paper_color, content.rgb, content.a * edge_mask);
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
}
