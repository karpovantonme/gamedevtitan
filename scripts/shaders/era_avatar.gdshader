// Era avatar treatment — single canvas_item shader used by EraAvatarTreat.
//
// One material instance per era is cached (see EraAvatarTreat._material_cache):
// all studio_room seats, employee_modal headers and hiring rows pointing at the
// same era share the same ShaderMaterial. Per-era uniforms are constant for the
// lifetime of that era — no per-frame recomputation.
//
// Pipeline (each fragment):
//   1. Optional UV snap to a fixed grid (pixel_count > 0 → 8-bit / 16-bit eras).
//      Snapping the UV before the texture sample is equivalent to downsampling
//      the texture to pixel_count x pixel_count and upscaling with NEAREST.
//   2. Sample the source texture.
//   3. Sepia mix (era_dawn).
//   4. Saturation around luminance.
//   5. Contrast around mid-grey 0.5.
//   6. Brightness multiply.
//   7. Optional additive glow halo (era_future) sampled from 4 UV neighbours,
//      tinted by glow_color and added on top of the treated colour.
//
// Operation order matches the ERA_TREAT reference (AgeOverlay.jsx) so the
// neutral values (sepia=0, saturate_amt=1, contrast_amt=1, brightness_amt=1)
// produce an identity pass.

shader_type canvas_item;

uniform float pixel_count = 0.0;        // 0 → no pixelate; otherwise grid resolution
uniform float sepia = 0.0;              // 0..1 mix toward sepia
uniform float saturate_amt = 1.0;       // 1.0 = neutral
uniform float contrast_amt = 1.0;       // 1.0 = neutral
uniform float brightness_amt = 1.0;     // 1.0 = neutral
uniform vec4 glow_color : source_color = vec4(0.0, 0.0, 0.0, 0.0);
uniform float glow_strength = 0.0;      // 0 → no glow; ~0.6 for era_future

// Approximate Rec.601 luminance — matches CSS saturate() reference.
const vec3 LUMA_COEFF = vec3(0.299, 0.587, 0.114);

// Sepia matrix per W3C filter spec (sepia(1.0) maps to this triplet of
// row dot-products). Used at sepia=1.0; lerp toward the original when sepia<1.
const vec3 SEPIA_R = vec3(0.393, 0.769, 0.189);
const vec3 SEPIA_G = vec3(0.349, 0.686, 0.168);
const vec3 SEPIA_B = vec3(0.272, 0.534, 0.131);

void fragment() {
	// 1. Pixelate by snapping UV to a coarse grid. We add a half-pixel offset
	// so each cell samples its centre — this avoids the seam on cell borders
	// where a tiny rounding error otherwise flips between neighbouring samples.
	vec2 uv = UV;
	if (pixel_count > 0.5) {
		vec2 grid = vec2(pixel_count);
		uv = (floor(uv * grid) + 0.5) / grid;
	}

	// 2. Sample base.
	vec4 src = texture(TEXTURE, uv);
	vec3 col = src.rgb;

	// 3. Sepia mix.
	if (sepia > 0.0) {
		vec3 sep = vec3(
			dot(col, SEPIA_R),
			dot(col, SEPIA_G),
			dot(col, SEPIA_B)
		);
		col = mix(col, sep, clamp(sepia, 0.0, 1.0));
	}

	// 4. Saturation around luminance.
	float luma = dot(col, LUMA_COEFF);
	col = mix(vec3(luma), col, saturate_amt);

	// 5. Contrast around 0.5.
	col = (col - 0.5) * contrast_amt + 0.5;

	// 6. Brightness.
	col *= brightness_amt;

	// 7. Additive glow halo for the future era. Four-tap neighbour blur of the
	// source alpha tints the outline area; inside the silhouette the halo adds
	// a faint shine. Sampling the source (not the post-treated colour) keeps
	// the glow visually stable as the avatar moves between eras.
	if (glow_strength > 0.0) {
		vec2 off = vec2(2.0) / vec2(textureSize(TEXTURE, 0));
		float halo = 0.0;
		halo += texture(TEXTURE, uv + vec2(off.x, 0.0)).a;
		halo += texture(TEXTURE, uv - vec2(off.x, 0.0)).a;
		halo += texture(TEXTURE, uv + vec2(0.0, off.y)).a;
		halo += texture(TEXTURE, uv - vec2(0.0, off.y)).a;
		halo = clamp(halo * 0.25, 0.0, 1.0);
		col += glow_color.rgb * halo * glow_strength;
	}

	COLOR = vec4(col, src.a);
}
