shader_type canvas_item;

uniform vec4 accent_color : source_color = vec4(1.0);

void fragment() {
	vec4 sampled_pixel = texture(TEXTURE, UV);
	COLOR = vec4(accent_color.rgb, sampled_pixel.a * accent_color.a);
}
