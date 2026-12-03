shader_type canvas_item;

uniform vec4 bg_color : source_color = vec4(0.0, 0.12, 0.12, 1.0);   // цвет заливки
uniform vec4 fg_color : source_color = vec4(0.0, 0.05, 0.05, 1.0);   // цвет градиента

uniform vec2 grid_size = vec2(54.0, 96.0);   // число "пикселей" по X и Y (ставится из скрипта)
            // true: градиент сверху и снизу, как на референсе 1
uniform bool mirrored = true;
uniform float start : hint_range(0.0, 1.0) = 0.45;
uniform float breathe_amount : hint_range(0.0, 0.5) = 0.12;
uniform float breathe_speed = 0.4;
uniform float noise_amount : hint_range(0.0, 1.0) = 0.15;
uniform float fps = 8.0;
                                // шаги анимации (0 = плавно)

// --- матрица Байера без массивов ---
float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x / 2.0 + a.y * a.y * 0.75);
}
float bayer4(vec2 a) { return bayer2(0.5 * a) * 0.25 + bayer2(a); }
float bayer8(vec2 a) { return bayer4(0.5 * a) * 0.25 + bayer2(a); }

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 cell = floor(UV * grid_size);   // координата клетки

	float t = TIME;
	if (fps > 0.0) t = floor(TIME * fps) / fps;   // ступенчатая анимация под пиксель-арт

	// 0 в центре -> 1 по краям (или 0 сверху -> 1 снизу)
	float edge = mirrored ? abs(UV.y * 2.0 - 1.0) : UV.y;

	// граница плавно ездит туда-сюда
	float s = start + sin(t * breathe_speed) * breathe_amount;
	float level = clamp((edge - s) / max(1.0 - s, 0.001), 0.0, 1.0);

	// порог: Байер + немного случайности
	float threshold = bayer8(cell);
	threshold += (hash(cell + floor(t)) - 0.5) * noise_amount;

	COLOR = (level > threshold) ? fg_color : bg_color;
}