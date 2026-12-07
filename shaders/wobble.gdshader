// Organic jelly squash, stretch, lean, and wiggle for cutout alien bodies.
// Works on a Sprite2D whose texture has ~16% transparent padding around the art.
shader_type canvas_item;

uniform float squash : hint_range(-0.45, 0.45) = 0.0;
uniform float lean : hint_range(-0.35, 0.35) = 0.0;
uniform float wobble_amp : hint_range(0.0, 0.12) = 0.025;
uniform float wobble_speed = 3.2;
uniform float phase = 0.0;
uniform float jiggle : hint_range(0.0, 1.0) = 0.0;
uniform float anchor_y : hint_range(0.0, 1.0) = 0.88;
uniform float anim_time = 0.0;
uniform float vibrancy : hint_range(0.0, 0.4) = 0.0;

varying vec4 v_mod;
varying vec2 v_uv;

void vertex() {
	v_mod = COLOR;
	const float pad = 1.4;
	vec2 tex_size = 1.0 / TEXTURE_PIXEL_SIZE;
	VERTEX += (UV - vec2(0.5)) * tex_size * (pad - 1.0);
	v_uv = (UV - vec2(0.5)) * pad + vec2(0.5);
}

void fragment() {
	// Pivot near bottom center (feet/base), with height h above anchor_y.
	vec2 p = v_uv - vec2(0.5, anchor_y);
	float h = clamp(-p.y / max(anchor_y, 0.01), 0.0, 1.4);

	// Area-preserving squash/stretch: positive squash widens X and compresses Y.
	float sy = max(0.55, 1.0 - squash);
	float sx = 1.0 / sy;

	// Continuous organic jelly wave plus high-frequency nervous tremor when netted.
	float wave = sin(h * 5.2 + anim_time * wobble_speed + phase) * wobble_amp * h;
	float tremor = sin(anim_time * 26.0 + h * 9.0 + phase) * 0.022 * jiggle * h;

	vec2 src;
	src.x = (p.x - (lean + wave + tremor) * h) / sx + 0.5;
	src.y = p.y / sy + anchor_y;

	if (src.x < 0.0 || src.x > 1.0 || src.y < 0.0 || src.y > 1.0) {
		COLOR = vec4(0.0);
	} else {
		vec4 c = texture(TEXTURE, src) * v_mod;
		float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
		float lit = smoothstep(0.18, 0.35, lum);
		vec3 boosted = clamp(mix(vec3(lum), c.rgb, 1.0 + vibrancy * 1.4) + vibrancy * 0.12 * lit, 0.0, 1.0);
		COLOR = vec4(mix(c.rgb, boosted, lit * step(0.001, vibrancy)), c.a);
	}
}
