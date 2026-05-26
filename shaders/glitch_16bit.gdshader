shader_type canvas_item;
// P16-D: era_16bit dot-matrix dither glitch.
// Дрожание + dot-pattern overlay имитирующий Bullfrog-era панели.

uniform float severity : hint_range(0.0, 1.0) = 0.5;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);

	// Dot-matrix: бинарный checkerboard с дрожанием.
	float t = TIME;
	float shake_x = (hash(vec2(floor(t * 12.0), 0.1)) - 0.5) * 0.004 * severity;
	float shake_y = (hash(vec2(0.2, floor(t * 12.0))) - 0.5) * 0.002 * severity;
	vec2 shaken_uv = UV + vec2(shake_x, shake_y);

	// Dot pattern — сетка 4×4 пикселя.
	vec2 dot_coord = fract(shaken_uv * 64.0);
	float dot = step(0.5, dot_coord.x) * step(0.5, dot_coord.y);

	// Scanline overlay.
	float scanline_h = step(0.5, fract(UV.y * 80.0));

	// Синий dot overlay (dot-matrix принтер).
	vec3 dot_color = vec3(0.0, 0.0, 0.6);
	float dot_alpha = dot * scanline_h * 0.08 * severity;

	vec3 out_color = mix(base.rgb, dot_color, dot_alpha);

	// Flicker на горизонтальных полосах.
	float row = floor(UV.y * 24.0);
	float flicker = hash(vec2(row, floor(t * 6.0)));
	float flicker_active = step(1.0 - severity * 0.3, flicker);
	out_color = mix(out_color, vec3(1.0), flicker_active * 0.12);

	COLOR = vec4(out_color, base.a * (0.12 + severity * 0.15));
}
