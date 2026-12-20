# 五行夜战

Godot 4 五行相生融合的吸血鬼幸存者式游戏。撑过夜晚、打败夜魇王。

## 玩法

- 五行技能：木、火、土、金、水五种技能，升级时三选一。
- 相生融合：木+火=燎原火海，火+土=熔岩喷发，土+金=金钟罩，金+水=寒锋剑雨，水+木=回春活水。
- 夜相变化、精英怪、随机奇遇、局外修炼成长。
- 15 分钟刷出 BOSS 夜魇王，击杀通关，可继续无尽模式。
- 支持本地双人同屏。

## 操作

- 1P：WASD 移动，空格冲刺。
- 2P：方向键移动，右 Shift 冲刺。
- M：静音开关。
- 升级时鼠标点选奖励。

## 运行

用 Godot 4.7.2 打开 `project.godot`，按 F5 运行。主场景是 `menu.tscn`。

## 关于 BGM（重要）

本仓库不包含 6 首 BGM（版权原因未开源）。缺文件游戏不会崩，`sound_manager.gd` 加载前做了存在检查，没有就静默跳过，只是没背景音乐，音效正常。

想有 BGM，自己找 ogg 文件放进 `audio/` 并改成这些名字即可：

- `audio/bgm.ogg` 普通
- `audio/boss_bgm.ogg` 精英
- `audio/final_boss_bgm.ogg` 夜魇王
- `audio/final_boss_phase2_bgm.ogg` 夜魇王二阶段
- `audio/victory_bgm.ogg` 通关结算
- `audio/defeat_bgm.ogg` 死亡结算

## 素材来源

- 音效：Kenney 免费音效包（CC0）、OpenGameArt rubberduck《80 CC0 RPG SFX》（CC0），许可证见 `audio/license-*.txt` 和 `audio/licenses/`。
- 图片：AI 生成。

## 许可证

MIT，见 LICENSE。作者：蔡永瑞（Cai Yongrui）。
