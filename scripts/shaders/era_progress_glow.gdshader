// Era progress-bar glow — canvas_item shader for ProgressBar fill in
// era_modern and era_future. Replaces the declarative `shadow_*` fields
// on the StyleBoxFlat fill with a real soft glow rendered into the
// fragment, so the bar reads as energy rather than as a flat sticker.
//
// Pipeline:
//   1. Sample `base_color` (the underlying fill tint).
//   2. Compute a vertical halo: brightness peaks near the top and bottom
//      edges of the fill via a 1.0 - |UV.y - 0.5| * 2.0 ramp, so the
//      glow hugs both rails the way a CRT phosphor does.
//   3. Modulate the halo with a slow TIME pulse — barely perceptible on
//      idle, audible during fast progression. Single sin() call, no
//      neighbour samples — this is glow, not bloom.
//   4. Mix glow_color into base with strength = halo * glow_strength.
//
// Era wiring (Stream A): future = teal glow_color (#6FE5C8),
// streaming/modern = magenta (#E53D7E). glow_strength stays under 0.6
// so the bar still reads as a value, not as a fog.

shader_type canvas_item;

uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float glow_strength : hint_range(0.0, 1.5) = 0.5;
uniform float pulse_speed : hint_range(0.0, 4.0) = 1.6;
uniform float pulse_amount : hint_range(0.0, 1.0) = 0.18;

void fragment() {
	// Halo strongest at the top and bottom edges of the fill, fades to 0
	// at the centre line. Using abs(UV.y - 0.5) keeps the curve symmetric
	// so the bar glows along both rails — no perceived light source.
	float edge_proximity = 1.0 - clamp(abs(UV.y - 0.5) * 2.0, 0.0, 1.0);
	float halo = edge_proximity * edge_proximity; // soft falloff

	// Pulse — sin() centred around 1.0, so the value never dips below
	// (1.0 - pulse_amount). Avoids the bar appearing to flicker off.
	float pulse = 1.0 + pulse_amount * sin(TIME * pulse_speed);
	halo *= pulse;

	vec3 col = mix(base_color.rgb, glow_color.rgb, clamp(halo * glow_strength, 0.0, 1.0));
	COLOR = vec4(col, base_color.a);
}
