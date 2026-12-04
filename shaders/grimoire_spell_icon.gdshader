shader_type canvas_item;

uniform vec4 accent_color : source_color = vec4(1.0);

void fragment() {
	vec4 sampled_pixel = texture(TEXTURE, UV);
	float visible_mask = max(
			sampled_pixel.r, max(sampled_pixel.g, sampled_pixel.b));
	COLOR = vec4(
			accent_color.rgb, sampled_pixel.a * visible_mask * accent_color.a);
}
