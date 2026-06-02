// 16-bit emboss — canvas_item shader for era_16bit Button fill when a
// true inner highlight is wanted instead of the asymmetric border trick
// in `theme_builder._16bit_button_sb()`. The current StyleBoxTexture path
// already paints the vertical gradient; this shader is an alternative
// route that bakes the top-edge highlight into the fragment so the bevel
// stays sharp at every zoom level.
//
// Pipeline:
//   1. Vertical mix from `top_color` to `bot_color` over the full UV.y
//      range — matches the GradientTexture2D vertical gradient.
//   2. Single highlight band near UV.y ~= 0.05, width ~= 0.04, blended
//      in additively at the `highlight.a` strength. This is the SNES
//      "soft plastic catches light" effect.
//
// Per ERA_SKIN_SPEC: top_color = ERA_16BIT_HI (#FFF8EC), bot_color =
// ERA_16BIT_LO (#E6D3B6), highlight ~ rgba(255,255,255,0.7).

shader_type canvas_item;

uniform vec4 top_color : source_color = vec4(1.0, 0.97, 0.93, 1.0);
uniform vec4 bot_color : source_color = vec4(0.90, 0.83, 0.71, 1.0);
uniform vec4 highlight : source_color = vec4(1.0, 1.0, 1.0, 0.7);
uniform float highlight_pos : hint_range(0.0, 1.0) = 0.05;
uniform float highlight_width : hint_range(0.001, 0.4) = 0.04;

void fragment() {
	// Base vertical gradient.
	vec3 base = mix(top_color.rgb, bot_color.rgb, UV.y);

	// Highlight band — Gaussian-ish curve centred at highlight_pos.
	// Using a squared distance keeps the band soft without a second
	// uniform for falloff.
	float d = (UV.y - highlight_pos) / max(highlight_width, 0.001);
	float band = exp(-d * d);

	vec3 col = mix(base, highlight.rgb, band * highlight.a);
	COLOR = vec4(col, 1.0);
}
