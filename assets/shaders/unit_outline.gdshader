shader_type canvas_item;

// One texture draw per unit. Borders use the current atlas frame's alpha only.
uniform float source_pixels_per_world = 13.333333;
uniform vec4 frame_uv_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 inner_color : source_color = vec4(0.96, 0.95, 0.88, 1.0);
uniform vec4 outer_color : source_color = vec4(0.10, 0.12, 0.11, 1.0);
varying vec4 vertex_color;

void vertex() {
	vertex_color = COLOR;
}

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	vec2 step_size = TEXTURE_PIXEL_SIZE * source_pixels_per_world;
	float inner_alpha = 0.0;
	float outer_alpha = 0.0;
	for (int index = 0; index < 8; index++) {
		float angle = float(index) * 0.785398163;
		vec2 direction = vec2(cos(angle), sin(angle));
		vec2 inner_uv = UV + direction * step_size * 0.65;
		vec2 outer_uv = UV + direction * step_size * 1.15;
		if (all(greaterThanEqual(inner_uv, frame_uv_bounds.xy)) && all(lessThanEqual(inner_uv, frame_uv_bounds.zw))) {
			inner_alpha = max(inner_alpha, texture(TEXTURE, inner_uv).a);
		}
		if (all(greaterThanEqual(outer_uv, frame_uv_bounds.xy)) && all(lessThanEqual(outer_uv, frame_uv_bounds.zw))) {
			outer_alpha = max(outer_alpha, texture(TEXTURE, outer_uv).a);
		}
	}
	vec4 border = mix(outer_color, inner_color, inner_alpha);
	float border_alpha = max(inner_alpha, outer_alpha);
	vec3 result = mix(border.rgb, source.rgb, source.a);
	COLOR = vec4(result * vertex_color.rgb, max(source.a, border_alpha) * vertex_color.a);
}
