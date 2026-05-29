// Проход 21 / A5 — Шейдер мета-искажения (Слой 3).
//
// Лёгкое искажение для overlay'я в Слое 3 финала: хроматическая аберрация
// (R/B каналы смещаются от G) + scanlines + лёгкий vignette по интенсивности.
//
// Применение: ColorRect-overlay на главной сцене (см. MetaLayer.apply_distortion_shader).
// Можно применить и через CanvasModulate / отдельный CanvasLayer.
//
// Uniforms:
//   intensity        — общий множитель эффекта (0 = нет, 1 = максимум). 0.5 — норма для Слоя 3.
//   time_scale       — скорость лёгкого «дыхания» искажения (1.0 — норма).
//   scanline_strength — сила полос (0.0..1.0; 0.2 — норма, тонкие).
//   chroma_offset    — базовое смещение R/B каналов (0..0.05; 0.005 — норма).
//
// Этика (см. шейпинг финала, раздел 9): шейдер только визуальный, не трогает
// файлы/сеть/системные API.

shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.5;
uniform float time_scale : hint_range(0.1, 5.0) = 1.0;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.2;
uniform float chroma_offset : hint_range(0.0, 0.05) = 0.005;

void fragment() {
	vec2 uv = UV;

	// Лёгкое «дыхание» — медленная синусоида на основе TIME.
	float breath = 1.0 + 0.02 * intensity * sin(TIME * time_scale);

	// Хроматическая аберрация: R сдвигается вправо, B — влево.
	float offset = chroma_offset * intensity * breath;
	float r = texture(TEXTURE, uv + vec2(offset, 0.0)).r;
	float g = texture(TEXTURE, uv).g;
	float b = texture(TEXTURE, uv - vec2(offset, 0.0)).b;
	float a = texture(TEXTURE, uv).a;
	vec4 col = vec4(r, g, b, a);

	// Scanlines: тонкие горизонтальные полосы, амплитуда от intensity.
	// 800.0 — частота (подбиралось под 1080p; меняется естественно при ресайзе).
	float scan = 1.0 - scanline_strength * intensity * abs(sin(uv.y * 800.0));
	col.rgb *= scan;

	// Лёгкий vignette по углам, нарастающий с intensity.
	vec2 centered = uv - vec2(0.5);
	float vignette = 1.0 - intensity * 0.25 * dot(centered, centered) * 4.0;
	col.rgb *= clamp(vignette, 0.0, 1.0);

	COLOR = col;
}
