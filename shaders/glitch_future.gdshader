shader_type canvas_item;
// P16-D: era_future holographic flicker glitch.
// Alpha-noise + scan lines + «SIGNAL LOST» text effect через UV distortion.

uniform float severity : hint_range(0.0, 1.0) = 0.5;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Noise функция для holographic мерцания.
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(a, b, u.x) + (c - a) * u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	float t = TIME;

	// Holographic horizontal scan.
	float scan_y = UV.y * 40.0 - t * 3.0;
	float scan = sin(scan_y) * 0.5 + 0.5;
	float scan_alpha = scan * 0.06 * severity;

	// Alpha noise flicker.
	float n = noise(UV * 8.0 + vec2(t * 2.0, 0.0));
	float noise_alpha = n * 0.15 * severity;

	// Holographic color — cyan/teal.
	vec3 holo_color = vec3(0.0, 0.9, 1.0);

	// Periodic blackout flash — «SIGNAL LOST» moment.
	float blackout_period = 3.0 + (1.0 - severity) * 4.0;
	float blackout_t = fract(t / blackout_period);
	float blackout = step(0.92 - severity * 0.1, blackout_t);

	// UV distortion при blackout.
	vec2 distorted_uv = UV;
	if (blackout > 0.5) {
		float dist_x = (hash(vec2(floor(UV.y * 20.0), floor(t * 30.0))) - 0.5) * 0.02 * severity;
		distorted_uv.x += dist_x;
	}
	vec4 distorted = texture(TEXTURE, distorted_uv);

	// Итог: scan + noise overlay поверх base (или distorted при blackout).
	vec3 out_color = mix(base.rgb, distorted.rgb, blackout * 0.8);
	out_color = mix(out_color, holo_color, scan_alpha + noise_alpha);
	// При blackout — добавляем sinc-гребёнку «SIGNAL LOST».
	float signal_lost_stripe = step(0.5, sin(UV.y * 200.0)) * blackout * 0.15;
	out_color = mix(out_color, vec3(0.0, 1.0, 0.9), signal_lost_stripe);

	float alpha = 0.08 + severity * 0.15 + blackout * 0.25;
	COLOR = vec4(out_color, alpha);
}
