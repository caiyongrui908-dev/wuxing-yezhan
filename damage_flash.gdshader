shader_type canvas_item;
render_mode unshaded;

// 玩家受击时由 HUD 脚本把 intensity 从 1 快速淡到 0。
// 只在屏幕四边形成红色渐隐带，中心区域保持透明，不遮挡战斗画面。
uniform vec4 flash_color : source_color = vec4(0.95, 0.08, 0.12, 0.55);
uniform float intensity : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 edge_distance = min(UV, vec2(1.0) - UV);
	float edge = 1.0 - smoothstep(0.0, 0.23, min(edge_distance.x, edge_distance.y));
	COLOR = vec4(flash_color.rgb, flash_color.a * intensity * edge);
}
