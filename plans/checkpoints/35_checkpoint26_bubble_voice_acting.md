# Checkpoint 26：48 角色气泡 3D 语音接入计划

## 1. 目标
将已生成的 **48 位角色、7,062 条精修核心短句 `.ogg` 语音**（175.7 MB）无缝接入四叶岛气泡系统：
- 角色头顶弹出气泡时，从角色头部位置发出对应的 3D 空间人声，气泡正文仍完整显示（含动态人名、房名与补充细节），语音只念精修后的核心短句。
- 保证启动零卡顿（按需懒加载 + LRU 缓存）、同角色不叠音、全岛防吵闹、双人接话 A/B 自然轮流发声，以及进战斗/暂停界面时自动淡出清理。

---

## 2. 资产落地与响度校准
1. **目录迁移**：
   - 将 `E:\GPT-SoVITS\输出\clover_island_tts_48\ogg\<char_id>\<line_id>.ogg` 复制到 `res://assets/audio/voice/<char_id>/<line_id>.ogg`。
   - 跑一次 Godot `--headless --import` 生成 `.ogg.import`，确保后续打包导出 `.pck` 原生识别全部 7,062 条语音。
2. **响度抽测与基准增益**：
   - 使用 `ffmpeg ebur128` 抽测 `v4`（刻晴/优菈）、`v2ProPlus`（停云/流萤）、`v2`（胡桃/艾莲）三类权重的平均响度，设定统一的 3D 语音基准增益（目标略高于 `-22 LUFS` 空间音响、与 `-19.6 LUFS` H 轻喘协调，清晰不刺耳）。
3. **总线归属（待 Master 拍板二选一）**：
   - 选项 A（轻量）：直接走现有 `SFX` 总线，不改系统设置 UI；
   - 选项 B（完整）：在 `default_bus_layout.tres` 新增 `Voice` 总线，并在主菜单与暂停菜单的系统设置里多加一条「语音音量」滑块。

---

## 3. 代码接入设计

### 3.1 `scripts/autochess/autochess_bubble_director.gd`
- 在 `_show()` 以及 `step()` 弹出 `pending_replies` 时，给 `bubble` 字典补齐 `"char_id": String(speaker.get("char_id", ""))`（`raw_text` 字段本身已存在，无需改动原有模板与变量展开逻辑）。

### 3.2 `scripts/island/island_speech_bubble_controller.gd`
- 新增信号：`signal bubble_spoken(char_id: String, actor_id: String, raw_text: String, avatar: Node3D)`。
- 在 `_attach()` 挂载新气泡，以及 `_process()` 首次为 `pending_replies`（双人对话 B 句）绑定 `avatar` 时统一触发 `bubble_spoken.emit(...)`，确保独立气泡、旁观、爱抚、备战、搬运、Bug 吐槽和双人接话全部覆盖。

### 3.3 `scripts/audio/island_audio_manager.gd`
- **映射索引**：加载 `res://data/autochess/villa_bubble_tts.json`（40 KB），建立 `raw_text -> line_id` 哈希表（396 条）。
- **LRU 懒加载缓存**：新增 `_voice_cache`（上限 `96` 条），播放时按 `res://assets/audio/voice/%s/%s.ogg` 按需 `load()`，绝不在开局一次性加载 7,062 个文件。
- **3D 播音与防叠音 (`play_bubble_voice`)**：
  - 仅在 `not in_battle`、角色有效且距主控 `<= 18.0 m` 时播放；
  - 3D 声源挂在 `avatar.global_position + Vector3(0, 1.45, 0)`（每帧追踪移动），`max_distance = 18.0`，`unit_size = 6.5`；
  - **同角色互斥**：若同一 `actor_id` 正在说话，先淡出/停止旧语音再播新语音；
  - **全岛并发上限 `2`**（与 `MAX_ACTIVE_BUBBLES = 2` 对齐），超限时跳过低优先级气泡，防止嘈杂；
  - **同角色 H 语音协调**：若该角色正在发 H 轻喘/律动，气泡语音自动暂停该角色旧语音或让步，避免自己和自己双声道重叠；
  - **无文件静默降级**：硬编码短气泡（如 `"好，我这就来。"`）查不到 `line_id` 时直接返回 `false`，零报错；
  - **生命周期清理**：`stop_all()` 与 `set_phase(BATTLE)` 时统一停止并释放活跃语音播放器。

### 3.4 `scripts/clover_island.gd` & 调试试听
- `clover_island.gd` 中把 `speech.bubble_spoken` 连接到 `audio.play_bubble_voice`。
- `island_debug_console.gd` 新增 `sfx voice <char_id> [line_id]` 指令，方便游戏内随手试听任意角色配音与音量平衡。

---

## 4. 测试与回归验收
1. **修复 CP25 扫描边界**：`scripts/tools/test_autochess_checkpoint25.gd` 扫描 `assets/audio/` 子目录时排除 `voice`（7,062 条由 CP26 专项校验），保持 CP25 **216/216 全绿**。
2. **新增 `scripts/tools/test_autochess_checkpoint26.gd`**：
   - 校验 `villa_bubble_tts.json` 396 条映射完整性及 48 角色全部 7,062 个 `.ogg` 资产路径存在且可加载；
   - 校验 `play_bubble_voice()` 3D 播音、LRU 缓存上限、同角色互斥、双人接话 A→B 连续发声、18m 距离裁剪、进战斗自动清场、无匹配文本静默降级；
   - `orphans=0`。
3. **主控实机试听**：在别墅大厅、温泉、备战棋盘走动验收音量与空间衰减。
