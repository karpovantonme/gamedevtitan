shader_type canvas_item;
// P16-D: era_8bit NES palette glitch.
// Сдвигает RGB-каналы случайно по времени — имитация palette corruption.
// Используется как ShaderMaterial на ColorRect overlay.

uniform float severity : hint_range(0.0, 1.0) = 0.5;
uniform float time_offset : hint_range(0.0, 100.0) = 0.0;

// Простой hash без texture — детерминированный по UV + time.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	// Базовый цвет из скрин-текстуры (если есть — иначе прозрачный overlay).
	vec4 base = texture(TEXTURE, UV);

	// NES palette — 6 основных цветов для shift.
	vec3 nes_palette[6];
	nes_palette[0] = vec3(0.98, 0.0, 0.0);   // red
	nes_palette[1] = vec3(0.0, 0.78, 0.0);   // green
	nes_palette[2] = vec3(0.0, 0.0, 0.98);   // blue
	nes_palette[3] = vec3(0.98, 0.98, 0.0);  // yellow
	nes_palette[4] = vec3(0.98, 0.5, 0.0);   // orange
	nes_palette[5] = vec3(0.5, 0.0, 0.98);   // purple

	// Глитч-блок — случайные прямоугольники которые меняют цвет.
	float t = TIME + time_offset;
	float block_y = floor(UV.y * 16.0) / 16.0;
	float glitch_chance = hash(vec2(block_y, floor(t * 8.0))) * severity;
	float glitch_active = step(1.0 - severity * 0.6, glitch_chance);

	vec3 out_color = base.rgb;
	if (glitch_active > 0.5) {
		int pal_idx = int(hash(vec2(UV.y, t)) * 6.0) % 6;
		out_color = mix(base.rgb, nes_palette[pal_idx], 0.4 + severity * 0.3);
	}

	// Scanline overlay.
	float scanline = sin(UV.y * 120.0) * 0.04;
	out_color -= scanline * severity;

	COLOR = vec4(out_color, base.a * (0.15 + severity * 0.2));
}
