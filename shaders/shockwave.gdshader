shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 center = vec2(0.5, 0.5);
uniform float aspect = 1.7777778;
uniform float radius = 0.0;
uniform float thickness = 0.075;
uniform float force = 0.028;
uniform float alpha = 0.0;
uniform vec4 ring_color : source_color = vec4(1.0, 0.9, 0.62, 1.0);

void fragment() {
	if (alpha <= 0.001) {
		discard;
	}
	vec2 diff = UV - center;
	vec2 scaled = vec2(diff.x * aspect, diff.y);
	float dist = length(scaled);
	float inner = max(radius - thickness, 0.0);
	float outer = radius + thickness;
	float band = smoothstep(inner, radius, dist) * (1.0 - smoothstep(radius, outer, dist));
	if (band <= 0.001) {
		discard;
	}
	vec2 dir = dist > 0.0001 ? scaled / dist : vec2(0.0);
	vec2 disp = vec2(dir.x / max(aspect, 0.001), dir.y) * (band * force * alpha);
	vec2 sample_uv = clamp(SCREEN_UV - disp, vec2(0.001), vec2(0.999));
	vec4 bg = texture(screen_texture, sample_uv);
	vec3 tint = mix(bg.rgb, ring_color.rgb, band * 0.28 * alpha);
	COLOR = vec4(tint, clamp(band * 8.0, 0.0, 1.0));
}
