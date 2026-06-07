shader_type canvas_item;

// True pill silhouette for the CD-era Button — polar distance from the
// nearest end-cap centre defines whether a pixel is inside the pill.
// Smoothstep edges give 1px AA without an alpha-cutoff plateau.
//
// Intended call-site: ColorRect with this material set as the Button's
// background. Today the Godot 4 Theme system does not allow attaching a
// ShaderMaterial to a StyleBox or auto-spawning a ColorRect under every
// Button. As of P38-C the equivalent silhouette is produced via the CPU-
// baked _bake_cd_pill_texture() helper in theme_builder.gd, and this
// shader is kept as a drop-in for a future runtime hook-up pass that
// replaces StyleBoxTexture with a child ColorRect under every CD Button.
//
// Uniforms map 1:1 to the CPU baker so visual parity is trivial:
//   fill_color    — paper-2 gloss body fill
//   border_color  — ink ring around the pill silhouette
//   border_width  — ring thickness in pixels (1..2 typical)

uniform vec4 fill_color : source_color = vec4(0.95, 0.96, 0.92, 1.0);
uniform vec4 border_color : source_color = vec4(0.11, 0.08, 0.06, 1.0);
uniform float border_width : hint_range(0.0, 4.0) = 1.5;

void fragment() {
	// TEXTURE_PIXEL_SIZE is 1.0 / texture_size — invert to recover the
	// actual pixel rect this fragment samples within.
	vec2 size = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 px = UV * size;
	float r = size.y * 0.5;

	float left_x = r;
	float right_x = size.x - r;

	float dx;
	if (px.x < left_x) {
		dx = distance(px, vec2(left_x, r));
	} else if (px.x > right_x) {
		dx = distance(px, vec2(right_x, r));
	} else {
		dx = abs(px.y - r);
	}

	float fill_a = smoothstep(r, r - 1.0, dx);
	float border_inner = r - border_width;
	float border_a = smoothstep(border_inner, border_inner - 1.0, dx) * (1.0 - fill_a);

	vec4 col = mix(border_color * vec4(1.0, 1.0, 1.0, border_a), fill_color, fill_a);
	col.a = fill_a + border_a * border_color.a;

	COLOR = col;
}
