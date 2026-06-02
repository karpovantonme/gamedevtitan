// Era backdrop blur — canvas_item shader for era_future glass panels.
// Reads the SCREEN_TEXTURE (populated by a BackBufferCopy node placed
// just before the panel in the scene tree), runs a tiny 4-tap neighbour
// blur, and mixes the blurred sample with a teal tint to produce the
// frosted-glass look from ERA_SKIN_SPEC §future.
//
// Usage from Stream A:
//   1. Add a `BackBufferCopy` node above the glass Panel — its `rect`
//      should cover the panel bounds (or use `copy_mode = COPY_VIEWPORT`).
//   2. Apply a ShaderMaterial(this shader) to the Panel's material.
//   3. Set `tint` to a translucent teal (Colors.ERA_FUTURE_TEAL with low
//      alpha, e.g. 0.18) and `blur_amount` to 0.4..0.8.
//
// The blur is intentionally lightweight — four diagonal taps at one
// offset. The era_future panel is a UI surface, not a hero shot; this
// keeps the cost flat at ~5 samples per fragment and avoids a multi-pass
// gaussian.

shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float blur_amount : hint_range(0.0, 1.0) = 0.5;
uniform vec4 tint : source_color = vec4(0.44, 0.90, 0.78, 0.18);

void fragment() {
	// Neighbour offset in screen-UV space. 0.012 at blur_amount=1.0 is
	// roughly a 12-pixel reach at 1080p — plenty for the spec's "blur(8px)"
	// reference without showing the tap pattern.
	vec2 off = vec2(0.012, 0.012) * blur_amount;

	vec3 c = vec3(0.0);
	c += texture(screen_texture, SCREEN_UV + vec2( off.x,  off.y)).rgb;
	c += texture(screen_texture, SCREEN_UV + vec2(-off.x,  off.y)).rgb;
	c += texture(screen_texture, SCREEN_UV + vec2( off.x, -off.y)).rgb;
	c += texture(screen_texture, SCREEN_UV + vec2(-off.x, -off.y)).rgb;
	c *= 0.25;

	// Mix the blurred backdrop with the teal frost. Alpha of the tint
	// controls how opaque the glass reads — surrounding ink/text on top
	// of the panel still has to pass contrast.
	vec3 frosted = mix(c, tint.rgb, tint.a);
	COLOR = vec4(frosted, 1.0);
}
