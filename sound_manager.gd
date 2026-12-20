extends Node
## SoundManager — 音频管理 autoload。
##
## 内部维护一个 AudioStreamPlayer 池（8 个），多个声音可同时播放不互相截断。
## play("name") 接口按需加载并缓存 res://audio/name.ogg。
## M 键切换静音；静音状态持久化到 user://save.cfg。
## BGM 四路切换：普通 bgm.ogg / 精英 boss_bgm.ogg / 夜魇王 final_boss_bgm.ogg /
## 夜魇王二阶段 final_boss_phase2_bgm.ogg（HP≤40% 时触发一次），约 1 秒淡入淡出，不叠播。
## 结算音乐：通关 victory_bgm.ogg / 死亡 defeat_bgm.ogg（循环，M 键静音管）。

const AUDIO_DIR := "res://audio/"
const POOL_SIZE := 8

## 宝石拾取音效最短触发间隔（秒），防止同帧多颗宝石叠加爆音。
const GEM_PICKUP_MIN_INTERVAL := 0.04

## 技能音效最短触发间隔（秒），防止同一技能快速连放爆音。
const SKILL_MIN_INTERVAL := 0.15

## 技能音效音量补偿（-6dB ≈ 0.5 线性）。
const SKILL_VOLUME_DB := -6.0

## BGM 音量（-12dB ≈ 0.25 线性），压低不盖过技能音效。
const BGM_VOLUME_DB := -12.0
## BGM 淡出到此音量（dB）即视为静音并停止播放器，避免叠播。
const BGM_SILENT_DB := -60.0
## BGM 淡入淡出速率（dB/秒）：48dB 跨度约 1 秒完成。
const BGM_FADE_RATE := 48.0
## 场上音乐状态轮询间隔（秒）。
const MUSIC_POLL_INTERVAL := 0.2

var _pool: Array[AudioStreamPlayer] = []
var _next_index := 0
var _muted := false

## 音乐模式：普通 / 精英魇将 / 夜魇王 / 夜魇王二阶段 / 通关结算 / 死亡结算。
enum MusicMode { NORMAL, ELITE, BOSS, BOSS_PHASE2, VICTORY, DEFEAT }

## 普通 BGM 播放器（bgm.ogg）。
var _bgm_player: AudioStreamPlayer = null
## 精英魇将 BGM 播放器（boss_bgm.ogg）。
var _elite_player: AudioStreamPlayer = null
## 夜魇王 BGM 播放器（final_boss_bgm.ogg）。
var _boss_player: AudioStreamPlayer = null
## 夜魇王二阶段 BGM 播放器（final_boss_phase2_bgm.ogg，HP≤40% 时触发一次）。
var _boss_phase2_player: AudioStreamPlayer = null
## 通关结算 BGM 播放器（victory_bgm.ogg）。
var _victory_player: AudioStreamPlayer = null
## 死亡结算 BGM 播放器（defeat_bgm.ogg）。
var _defeat_player: AudioStreamPlayer = null

## 四路播放器目标音量（dB），由场上状态决定，_process 里逐帧逼近实现淡入淡出。
var _bgm_target_db: float = BGM_VOLUME_DB
var _elite_target_db: float = BGM_SILENT_DB
var _boss_target_db: float = BGM_SILENT_DB
var _boss_phase2_target_db: float = BGM_SILENT_DB
var _victory_target_db: float = BGM_SILENT_DB
var _defeat_target_db: float = BGM_SILENT_DB
## 二阶段 BGM 是否已触发（只切一次，不反复切）。
var _boss_phase2_triggered: bool = false
## 轮询计时器（秒）。
var _poll_left: float = 0.0

## 已加载的 AudioStream 缓存。
var _cache := {}

## 上次播放 gem_pickup 的时间（秒，Time.get_ticks_msec() / 1000.0）。
var _last_gem_pickup_time := -9999.0

## 各技能音效上次播放时间（sound_name → float），用于 SKILL_MIN_INTERVAL 节流。
var _last_skill_times: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_pool()
	_build_music_players()
	_load_mute_state()
	_refresh_music_targets()
	if not _muted:
		_snap_music_volumes()
	print("[SoundManager] 已就绪，池大小 %d，静音=%s" % [POOL_SIZE, "是" if _muted else "否"])


func _process(delta: float) -> void:
	if _muted:
		return
	# 低频轮询场上状态，避免每帧遍历敌人列表。
	_poll_left -= delta
	if _poll_left <= 0.0:
		_poll_left = MUSIC_POLL_INTERVAL
		_refresh_music_targets()
	_tick_crossfade(delta)


func _build_pool() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.bus = &"Master"
		add_child(player)
		_pool.append(player)


## 构建四路 BGM 播放器 + 两路结算 BGM 播放器，都设循环。
func _build_music_players() -> void:
	_bgm_player = _make_music_player("bgm")
	_elite_player = _make_music_player("boss_bgm")
	_boss_player = _make_music_player("final_boss_bgm")
	_boss_phase2_player = _make_music_player("final_boss_phase2_bgm")
	_victory_player = _make_music_player("victory_bgm")
	_defeat_player = _make_music_player("defeat_bgm")


## 创建并配置一个 BGM 播放器（加载失败时返回 null）。
func _make_music_player(name: String) -> AudioStreamPlayer:
	var stream := _load_sound(name)
	if stream == null:
		return null
	# OGG 无缝循环：播完接回开头（loop_offset 保持 0）。
	if stream is AudioStreamOggVorbis:
		stream.loop = true

	var player := AudioStreamPlayer.new()
	player.bus = &"Master"
	player.stream = stream
	player.volume_db = BGM_SILENT_DB
	add_child(player)
	return player


## 把四路 + 两路结算播放器音量一次性跳到目标值（初始启动 / 取消静音时用，不淡入）。
func _snap_music_volumes() -> void:
	_snap_player(_bgm_player, _bgm_target_db)
	_snap_player(_elite_player, _elite_target_db)
	_snap_player(_boss_player, _boss_target_db)
	_snap_player(_boss_phase2_player, _boss_phase2_target_db)
	_snap_player(_victory_player, _victory_target_db)
	_snap_player(_defeat_player, _defeat_target_db)


func _snap_player(player: AudioStreamPlayer, target_db: float) -> void:
	if player == null:
		return
	player.volume_db = target_db
	if target_db > BGM_SILENT_DB:
		if not player.playing:
			player.play()
	else:
		player.stop()


## 根据场上状态（精英 / 夜魇王 / 夜魇王二阶段 / 结算）决定目标音量。
func _refresh_music_targets() -> void:
	_bgm_target_db = BGM_SILENT_DB
	_elite_target_db = BGM_SILENT_DB
	_boss_target_db = BGM_SILENT_DB
	_boss_phase2_target_db = BGM_SILENT_DB
	_victory_target_db = BGM_SILENT_DB
	_defeat_target_db = BGM_SILENT_DB
	match _desired_music_mode():
		MusicMode.NORMAL:
			_bgm_target_db = BGM_VOLUME_DB
		MusicMode.ELITE:
			_elite_target_db = BGM_VOLUME_DB
		MusicMode.BOSS:
			_boss_target_db = BGM_VOLUME_DB
		MusicMode.BOSS_PHASE2:
			_boss_phase2_target_db = BGM_VOLUME_DB
		MusicMode.VICTORY:
			_victory_target_db = BGM_VOLUME_DB
		MusicMode.DEFEAT:
			_defeat_target_db = BGM_VOLUME_DB


## 当前应使用的音乐模式：
## 结算（通关/死亡）> 夜魇王二阶段 > 夜魇王 > 精英 > 普通。
## 夜魇王 HP≤40% 时触发一次 BOSS_PHASE2，之后不再切回 BOSS；
## 死亡/通关切到对应结算曲，重新开始/回主菜单后切回 bgm.ogg。
func _desired_music_mode() -> int:
	if Game.is_game_over():
		_boss_phase2_triggered = false
		return MusicMode.VICTORY if Game.is_victory_screen() else MusicMode.DEFEAT
	var spawner := get_tree().get_first_node_in_group(&"spawner")
	if spawner == null:
		_boss_phase2_triggered = false
		return MusicMode.NORMAL

	# 夜魇王不在场上时重置二阶段标记。
	if not spawner.is_boss_active():
		_boss_phase2_triggered = false
	elif not _boss_phase2_triggered:
		# 检测 BOSS HP 是否 ≤40%，仅触发一次。
		var boss: Node2D = spawner.get_boss()
		if boss != null and boss.has_method(&"get_hp_ratio"):
			if boss.get_hp_ratio() <= 0.4:
				_boss_phase2_triggered = true

	if _boss_phase2_triggered:
		return MusicMode.BOSS_PHASE2
	if spawner.is_boss_active():
		return MusicMode.BOSS
	if spawner.has_method(&"count_active_elites") and int(spawner.count_active_elites()) > 0:
		return MusicMode.ELITE
	return MusicMode.NORMAL


## 逐帧把播放器音量向目标值靠拢，实现约 1 秒淡入淡出。
func _tick_crossfade(delta: float) -> void:
	if _bgm_player != null:
		_fade_player(_bgm_player, _bgm_target_db, delta)
	if _elite_player != null:
		_fade_player(_elite_player, _elite_target_db, delta)
	if _boss_player != null:
		_fade_player(_boss_player, _boss_target_db, delta)
	if _boss_phase2_player != null:
		_fade_player(_boss_phase2_player, _boss_phase2_target_db, delta)
	if _victory_player != null:
		_fade_player(_victory_player, _victory_target_db, delta)
	if _defeat_player != null:
		_fade_player(_defeat_player, _defeat_target_db, delta)


func _fade_player(player: AudioStreamPlayer, target_db: float, delta: float) -> void:
	var step := BGM_FADE_RATE * delta
	var current := player.volume_db
	if current < target_db:
		# 淡入：先确保开始播放（从静音音量起步），再逐步升到目标。
		if not player.playing:
			player.volume_db = BGM_SILENT_DB
			player.play()
			current = BGM_SILENT_DB
		player.volume_db = minf(current + step, target_db)
	elif current > target_db:
		player.volume_db = maxf(current - step, target_db)
		# 淡出到静音阈值就停掉，避免叠播。
		if player.volume_db <= BGM_SILENT_DB and player.playing:
			player.stop()


## 播放指定名称的音频文件（不含路径和扩展名）。
func play(sound_name: String) -> void:
	if _muted:
		return

	# 宝石拾取节流
	if sound_name == "gem_pickup":
		var now: float = float(Time.get_ticks_msec()) / 1000.0
		if now - _last_gem_pickup_time < GEM_PICKUP_MIN_INTERVAL:
			return
		_last_gem_pickup_time = now

	# 技能音效节流（0.15 秒内不重复播）
	if _is_skill_sound(sound_name):
		var now: float = float(Time.get_ticks_msec()) / 1000.0
		var last: float = float(_last_skill_times.get(sound_name, -9999.0))
		if now - last < SKILL_MIN_INTERVAL:
			return
		_last_skill_times[sound_name] = now

	var stream: AudioStream = _load_sound(sound_name)
	if stream == null:
		return

	var player: AudioStreamPlayer = _pool[_next_index]
	_next_index = (_next_index + 1) % POOL_SIZE
	player.stream = stream

	# 技能音效压到 -6dB，其余保持 0dB
	if _is_skill_sound(sound_name):
		player.volume_db = SKILL_VOLUME_DB
	else:
		player.volume_db = 0.0

	player.play()


## 是否为技能音效（需要节流 + 降音量）。
func _is_skill_sound(name: String) -> bool:
	return name.begins_with("skill_") or name == "dash" or name == "ult"


## 当前是否处于静音状态。
func is_muted() -> bool:
	return _muted


## 切换静音；同时管四路 BGM、两路结算 BGM 和音效，并把状态存盘。
func toggle_mute() -> void:
	_muted = not _muted
	if _muted:
		for p in _pool:
			p.stop()
		if _bgm_player != null:
			_bgm_player.stop()
		if _elite_player != null:
			_elite_player.stop()
		if _boss_player != null:
			_boss_player.stop()
		if _boss_phase2_player != null:
			_boss_phase2_player.stop()
		if _victory_player != null:
			_victory_player.stop()
		if _defeat_player != null:
			_defeat_player.stop()
	else:
		_refresh_music_targets()
		_snap_music_volumes()
	_save_mute_state()
	print("[SoundManager] 静音=%s" % ("是" if _muted else "否"))


# ------------------------------------------------------------------ 内部

func _load_sound(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]

	var path := AUDIO_DIR + name + ".ogg"
	if not ResourceLoader.exists(path):
		return null

	var stream := load(path) as AudioStream
	_cache[name] = stream
	return stream


func _load_mute_state() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://save.cfg") == OK:
		_muted = bool(cfg.get_value("audio", "muted", false))
	else:
		_muted = false


func _save_mute_state() -> void:
	var cfg := ConfigFile.new()
	# 先读已有内容，再追加 audio 段，避免覆盖纪录
	cfg.load("user://save.cfg")
	cfg.set_value("audio", "muted", _muted)
	cfg.save("user://save.cfg")


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			toggle_mute()
			get_viewport().set_input_as_handled()
