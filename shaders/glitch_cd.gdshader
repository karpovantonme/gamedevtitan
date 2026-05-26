shader_type canvas_item;
// P16-D: era_cd раннее OpenGL z-fighting glitch.
// RGB split + UV jitter имитирует сломанные текстуры раннего 3D.

uniform float severity : hint_range(0.0, 1.0) = 0.5;
uniform float split_offset : hint_range(0.0, 0.02) = 0.005;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float t = TIME;

	// UV jitter — «текстуры налезают».
	float jitter_row = floor(UV.y * 20.0);
	float jitter_active = step(1.0 - severity * 0.5, hash(vec2(jitter_row, floor(t * 8.0))));
	float jitter_x = (hash(vec2(jitter_row + 0.1, t)) - 0.5) * 0.04 * severity * jitter_active;
	vec2 jittered_uv = UV + vec2(jitter_x, 0.0);

	// RGB split — три смещённых семпла.
	vec2 r_uv = jittered_uv + vec2(-split_offset * severity, 0.0);
	vec2 b_uv = jittered_uv + vec2(split_offset * severity, 0.0);

	vec4 base = texture(TEXTURE, jittered_uv);
	vec4 r_sample = texture(TEXTURE, r_uv);
	vec4 b_sample = texture(TEXTURE, b_uv);

	// Blend: R-канал из смещения влево, B-канал из смещения вправо.
	float split_strength = 0.3 + severity * 0.4;
	vec3 out_color = base.rgb;
	out_color.r = mix(out_color.r, r_sample.r, split_strength);
	out_color.b = mix(out_color.b, b_sample.b, split_strength);

	// Occasional z-fighting flash — случайный яркий overlay.
	float flash = hash(vec2(floor(UV.y * 30.0), floor(t * 15.0)));
	float flash_active = step(1.0 - severity * 0.2, flash);
	out_color = mix(out_color, vec3(0.0, 1.0, 0.0), flash_active * 0.3);

	COLOR = vec4(out_color, base.a * (0.15 + severity * 0.2));
}
