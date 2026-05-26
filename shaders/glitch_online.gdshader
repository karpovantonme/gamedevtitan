shader_type canvas_item;
// P16-D: era_online glitch — фоновое затемнение под OS-окном.
// Основной эффект — Control overlay с OS-error окном (без shader).
// Shader — дополнительный dimming фон если используется как material.

uniform float severity : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	// Простой dimming overlay с лёгким синим оттенком (Win98/early OS palette).
	float alpha = 0.4 + severity * 0.2;
	COLOR = vec4(0.0, 0.0, 0.2, alpha);
}
