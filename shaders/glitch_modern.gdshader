shader_type canvas_item;
// P16-D: era_modern glassmorphism crack glitch.
// SDF-подобный crack pattern через hash-based линии + blur имитация.

uniform float severity : hint_range(0.0, 1.0) = 0.5;
uniform float crack_seed : hint_range(0.0, 10.0) = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Расстояние до «линии трещины» через UV-пространство.
float crack_line(vec2 uv, vec2 start, vec2 dir) {
	vec2 to_uv = uv - start;
	float t_val = clamp(dot(to_uv, dir) / dot(dir, dir), 0.0, 1.0);
	float dist = length(to_uv - dir * t_val);
	return dist;
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	float t = TIME;

	// Blur overlay — имитация glassmorphism blur через average sampling.
	vec2 blur_offset = vec2(0.003, 0.003) * severity;
	vec4 blurred = (
		texture(TEXTURE, UV + blur_offset) +
		texture(TEXTURE, UV - blur_offset) +
		texture(TEXTURE, UV + vec2(blur_offset.x, -blur_offset.y)) +
		texture(TEXTURE, UV + vec2(-blur_offset.x, blur_offset.y))
	) * 0.25;
	vec3 glass_color = mix(base.rgb, blurred.rgb + vec3(0.1), 0.3 * severity);

	// Crack pattern — несколько линий через hash.
	float crack_total = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i) + crack_seed;
		vec2 start = vec2(hash(vec2(fi, 0.1)), hash(vec2(fi, 0.2)));
		vec2 dir = vec2(hash(vec2(fi, 0.3)) - 0.5, hash(vec2(fi, 0.4)) - 0.5) * 0.6;
		float dist = crack_line(UV, start, dir);
		float crack_width = 0.002 + severity * 0.003;
		float crack = 1.0 - smoothstep(0.0, crack_width, dist);
		crack_total += crack;
	}
	crack_total = clamp(crack_total, 0.0, 1.0);

	// Crack цвет — белый с синеватым отливом (glass crack).
	vec3 crack_color = vec3(0.8, 0.9, 1.0);
	float crack_alpha = crack_total * (0.4 + severity * 0.4);

	// Flicker crack alpha по времени.
	float flicker = sin(t * 20.0 + UV.x * 5.0) * 0.5 + 0.5;
	crack_alpha *= mix(1.0, flicker, severity * 0.5);

	vec3 out_color = mix(glass_color, crack_color, crack_alpha);
	// Белый overlay — «blur ломается».
	out_color = mix(out_color, vec3(1.0), severity * 0.08);

	COLOR = vec4(out_color, base.a * (0.12 + severity * 0.18));
}
