// P13 深蓝夜空地面：程序化暗色渐变 + 微光斑点 + 星点 + 暗角。
// 全部程序生成，无外部素材。网格线已移除，与夜空/暗角协调。
// 星点 / 斑点 / 噪点统一改用「整数格点哈希」：世界坐标再大也不会因为
// sin(巨大参数) 丢精度而整片消失；背景多边形跟随相机，走到哪都铺满。
shader_type canvas_item;

uniform vec4 base_color : source_color = vec4(0.06, 0.09, 0.20, 1.0);
uniform vec4 speckle_color : source_color = vec4(0.06, 0.10, 0.24, 1.0);
uniform float time_scale : hint_range(0.0, 2.0) = 0.1;

varying vec2 world_pos;

// 32 位整数散列（位运算实现），对任意格点坐标都稳定。
uint hash_u32(uint x) {
	x ^= x >> 16u;
	x *= 2246822519u;
	x ^= x >> 13u;
	x *= 3266489917u;
	x ^= x >> 16u;
	return x;
}

// 二维格点坐标 → [0, 1) 的伪随机数。先 floor 再转整数，
// 所以传入多大的世界坐标都不会退化（只取决于格点编号）。
float hash12(vec2 p) {
	uint cx = uint(int(floor(p.x)));
	uint cy = uint(int(floor(p.y)));
	uint h = hash_u32(cx + hash_u32(cy + 2654435769u));
	return float(h & 0x00ffffffu) * (1.0 / 16777216.0);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec3 col = base_color.rgb;

	// 极轻微噪点纹理，打破纯色单调，几乎不可见
	float grain = hash12(floor(world_pos * 0.37)) * 0.015;
	col += grain;

	// 低频微光斑点，给地面一点深度感（弱化到约 12%）
	float speckle = noise(world_pos * 0.012);
	speckle = smoothstep(0.48, 0.54, speckle);
	col = mix(col, speckle_color.rgb, speckle * 0.12);

	// 远星点（高频散落白点，微微闪烁）
	float star_hash = hash12(floor(world_pos * 0.35));
	float star_time = TIME * time_scale;
	float star_twinkle = sin(star_hash * 42.0 + star_time) * 0.5 + 0.5;
	float star = step(0.992, star_hash) * (0.55 + 0.45 * star_twinkle);
	col += star * 0.55;

	// 屏幕空间暗角（四角渐暗，与夜空融合）
	vec2 uv = FRAGCOORD.xy / (1.0 / SCREEN_PIXEL_SIZE).xy;
	vec2 vig = abs(uv * 2.0 - 1.0);
	float vignette = 1.0 - smoothstep(0.35, 1.15, max(vig.x, vig.y)) * 0.55;
	col *= vignette;

	COLOR = vec4(col, 1.0);
}
