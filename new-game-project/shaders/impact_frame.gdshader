shader_type canvas_item;
render_mode unshaded;

// Full-screen "impact frame": for a few frames the picture turns into a
// two-tone, inverted image with radial speed lines bursting from the jump
// point. Also does a cheap chromatic split along the jump direction.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;

uniform float strength = 0.0;      // 0 = normal picture, 1 = full impact frame
uniform float aberration = 0.0;    // RGB split, in screen UV units
uniform vec2 center = vec2(0.5);   // jump point, screen UV
uniform vec2 dir = vec2(1.0, 0.0); // jump direction (screen space)
uniform float aspect = 1.777;
uniform float seed = 0.0;
uniform float threshold = 0.42;

uniform vec4 light_color : source_color = vec4(1.0, 0.97, 0.9, 1.0);
uniform vec4 dark_color : source_color = vec4(0.06, 0.03, 0.1, 1.0);

float hash(float n) {
	return fract(sin(n * 12.9898 + seed * 78.233) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 ab = dir * aberration;
	vec3 col;
	col.r = texture(screen_tex, uv + ab).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - ab).b;

	// Inverted two-tone: bright things go dark, dark things go light.
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 two_tone = lum > threshold ? dark_color.rgb : light_color.rgb;

	// Radial speed lines around the jump point.
	vec2 p = (uv - center) * vec2(aspect, 1.0);
	float r = length(p);
	float ang = atan(p.y, p.x) / 6.28318 + 0.5;
	float cell = floor(ang * 110.0);
	float h = hash(cell);
	float inner = 0.1 + h * 0.25;
	float ray = step(0.68, h) * smoothstep(inner, inner + 0.08, r);
	// Lines are denser behind the jump (where the player came from).
	float behind = dot(normalize(p + 1e-5), -normalize(dir + 1e-5)) * 0.5 + 0.5;
	ray *= mix(0.35, 1.0, behind);
	two_tone = mix(two_tone, dark_color.rgb, ray);

	COLOR = vec4(mix(col, two_tone, strength), 1.0);
}
