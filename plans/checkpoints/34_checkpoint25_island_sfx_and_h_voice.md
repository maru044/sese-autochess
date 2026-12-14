# 检查点 25：四叶岛全域音效系统（环境音、多材质脚步、商店 UI、战斗 SFX 与基础 3 类 H 音声）

> **状态**：✅ 已完成并独立验收通过（Checkpoint 25 181/181 PASS + 全套回归 0 失败、0 孤立节点，附碧蓝海玻璃独立试听室与局内调试台命令）
> **前置基线**：`89f938f`（Checkpoint 24A–24B 四叶草令牌商店与半人马安柏室外骑乘）
> **素材来源**：`docs/音效资料/`（NOX / Kenney / OtoLogic / Maou / Lentikula / CC0）+ `D:\Prism Route\prism-route\assets\audio\`（`world_1030/` 与 `h_voice/`）；本轮**不引入旧项目 BGM**，仅预留 `Music` 总线。

---

## 一、 核心设计原则

1. **音频总线与设置直连**
   - 创建标准 `res://default_bus_layout.tres`（`Master` → `Music` + `SFX`，不手写 `uid=`）并在 `project.godot` 绑定，让 [game_settings_store.gd](../../scripts/ui/game_settings_store.gd) 里已有的主音量、音乐、音效滑条立刻生效。
   - 全部音效与环境音统一走 `SFX` 总线（主菜单与局内无缝复用）。
2. **正式资源目录收口（脱离 `docs/音效资料/` 候选目录）**
   - 将精选后的正式音频整理至 `res://assets/audio/` 下 5 个干净子目录，不直接引用 `docs/音效资料/`：
     - `assets/audio/ambient/`：海浪循环、海风树叶循环、海鸥 4 条、花园林鸟 2 条（来自 `Prism Route/world_1030/`）。
     - `assets/audio/footsteps/`：涉水 6 条（`Prism Route/world_1030/`）、沙滩/草地/木板/硬瓷砖各 4 条（`NOX/`，若 24-bit WAV 在 Godot 导入需兼容则统一转为 16-bit WAV）、棋盘轻玻璃叠层 4 条（`glass_layer/`）、马蹄慢步与疾驰 2 条（`horse/`）。
     - `assets/audio/ui_shop/`：海玻璃点击、商店刷新、金币招募/出售、买经验/升级、砂糖购买/送礼、三合一升星与四叶草令牌铃音（`Kenney/` + `OtoLogic/`）。
     - `assets/audio/battle/`：近战挥击与命中、远程发射与命中、护盾、治疗、大招、倒地、胜利、失败（优先 `Maou/` 日系 RPG 味 + `CC0/06_heal_preview.ogg` 或 `Lentikula` 治疗精选）。
     - `assets/audio/h_voice/`：仅收录最基础的 **3 种纯生理拟声**（来自 `Prism Route/h_voice/`），绝不复杂化：
       1. `soft`（轻抚/把玩/自慰微喘）：`hime0072.ogg`、`hime0779.ogg`
       2. `oral`（口交/湿润含吮水声）：`hime2561.ogg`
       3. `intercourse`（本番/律动喘息）：`hime0706.ogg`、`hime0482.ogg`
3. **防吵闹与空间自然感**
   - 环境音随玩家位置在 **室外海滩 / 别墅室内 / B1 地下** 之间平滑过渡音量（室外海浪清晰、室内柔和减弱、海鸥仅在室外与露台触发）。
   - 脚步声、战斗音与 H 音声均加入防重叠冷却、轻微随机音高（`0.94 ~ 1.06`）与并发上限，保证热闹但不炸耳。

---

## 二、 实施模块拆解

### 模块 A：音频总线与全域音频管家
1. **总线配置**：新建 `default_bus_layout.tres`（`Master` / `Music` / `SFX`）并写入 `project.godot` 的 `[audio] buses/default_bus_layout`。
2. **新建统一音效管家**：`scripts/audio/island_audio_manager.gd`
   - 提供轻量、无副作用的播放接口（Headless 下安全静默不报错）：
     - `play_ui(key)`：UI 与商店 2D 音效池（并发限制 + 轻微音高抖动）。
     - `play_battle(key, world_pos = Vector3.INF)`：战斗 3D/2D 音效池（含每类最小触发间隔防同 Tick 齐射爆音）。
     - `play_footstep(surface: String, world_pos: Vector3, running := false)`：支持 `sand` / `grass` / `wood` / `board_glass` / `water` 五类材质，棋盘玻璃面自动叠加极轻的 `glass_layer`。
     - `play_h_voice(kind: String, world_pos: Vector3, actor_key := "")`：3D 空间衰减播放 `soft` / `oral` / `intercourse` 三类基础 H 音声，带角色级冷却与全局同时最多 2 路限制，避免别墅多组 H 同时发声变杂音。
   - **环境音循环控制器**：
     - `sea_waves.ogg` 与 `wind_leaves.ogg` 持续循环，每帧按玩家所在区域（室外沙滩/山坡、L2 露台、别墅室内、B1 温泉）平滑插值目标响度。
     - 定时随机在空中偏移位置触发 3D 海鸥（室外/露台）与林鸟（西花园/L2 雨林花园）。

### 模块 B：多材质脚步声与半人马马蹄声
1. **主控步行与跳跃落地**（[scripts/world_character_controller.gd](../../scripts/world_character_controller.gd) + [scripts/clover_island.gd](../../scripts/clover_island.gd)）
   - 基于水平移动累积步距（慢走约 `0.78 m` 一步、快跑约 `1.05 m` 一步）触发脚步，无需硬绑动画关键帧即可精准贴合步频；跳跃落地时触发一次稍沉的落地脚步。
   - 材质判定顺序：
     1. 位于 B1 复活 SPA 池或 L2 露天圆池浅水区 → `water`
     2. 位于中央 10×10 磨砂海玻璃棋盘范围 → `board_glass`
     3. 位于别墅木地板/套房/连廊/砂糖商店室内 → `wood`
     4. 室外靠近海滩低海拔区域 → `sand`
     5. 室外山坡/西花园/草坪/L2 雨林花园 → `grass`
2. **半人马安柏骑乘马蹄声**（[scripts/island/island_centaur_mount_controller.gd](../../scripts/island/island_centaur_mount_controller.gd)）
   - 骑乘慢步循环柔和播放 `horse_walk_preview.ogg`，疾驰平滑切换至 `horse_gallop_preview.ogg`，停步或腾空瞬间平滑淡出，落地触发一次清脆蹄落音。

### 模块 C：商店、令牌与海玻璃 UI 音效
1. **L1 五格召唤商店 & Tab 终端**（[scripts/island/l1_summoning_shop_controller.gd](../../scripts/island/l1_summoning_shop_controller.gd)、[scripts/autochess/autochess_shop_system.gd](../../scripts/autochess/autochess_shop_system.gd)、[scripts/autochess/autochess_tactical_terminal.gd](../../scripts/autochess/autochess_tactical_terminal.gd)）
   - 刷新商店 → `shop_refresh`（`cardFan1`）
   - 招募干员 / 出售棋子 → `coin`（`handleCoins` / `handleCoins2`）
   - 三合一升星 → `star_up`（`Bell_Accent14-1`）
   - 买经验 / 升级 → `exp_up` / `level_up`（`drop_001` / `confirmation_002`）
   - 主菜单与局内海玻璃关键按钮点击 → `ui_click`（`glass_002`）
2. **四叶草令牌与砂糖商店**（[scripts/island/token_shop_keeper.gd](../../scripts/island/token_shop_keeper.gd)、[scripts/clover_island.gd](../../scripts/clover_island.gd)、[scripts/island/island_f_interaction_controller.gd](../../scripts/island/island_f_interaction_controller.gd)）
   - 14:00 获胜领四叶草令牌 → `token_award`（`Bell_Accent16-2`）
   - 砂糖商店购买解锁 → `token_buy`（`metalClick` / `cardOpenPackage1`）
   - 按 `F` 赠送精致礼盒 → `gift_give`（`Onoma-Sparkle12-3`）

### 模块 D：14:00 战斗 5 类通用音效
- 接入 [scripts/autochess/autochess_battle_3d_director.gd](../../scripts/autochess/autochess_battle_3d_director.gd)：
  - 近战普攻挥击与命中 → `melee_swing` / `melee_hit`
  - 远程/术师发射与命中 → `ranged_launch` / `ranged_hit`
  - 护盾与治疗事件 → `shield` / `heal`
  - 技能释放（大招）→ `ultimate`
  - 棋子战败倒地 → `fall`
  - 战斗胜利 / 战败结算 → `battle_win` / `battle_loss`
- 同类事件设置 `0.08s ~ 0.16s` 节流窗口与最大并发池，防止 10 枚棋子同时出手叠爆音。

### 模块 E：最基础 3 类 H 音声（3D 空间衰减）
- 仅映射 3 个槽位，严格保持简洁：
  - `soft`（轻抚微喘）：
    - [scripts/island/island_tactile_fondling_controller.gd](../../scripts/island/island_tactile_fondling_controller.gd)：揉胸/揉胯下把玩节拍与轻颤高潮触发。
    - [scripts/island/island_autonomous_h_controller.gd](../../scripts/island/island_autonomous_h_controller.gd)：原地淑女自慰与跳蛋忍耐脉冲周期触发。
    - [scripts/island/island_h_interaction_controller.gd](../../scripts/island/island_h_interaction_controller.gd)：`solo` / `foreplay` / `intimate_daily` / `yuri` 类 H 演出循环间歇触发。
  - `oral`（口交湿润水声）：
    - `island_h_interaction_controller.gd`：`oral`（口交/乳交）类 H 演出循环间歇触发。
  - `intercourse`（本番律动喘息）：
    - `island_h_interaction_controller.gd`：`intercourse`（本番体位）类 H 演出循环间歇触发。
- 距离玩家超过 `10 m` 自然衰减静音，关闭/停止 H 演出或切入 `14:00` 战斗时立刻淡出停止，绝不残留声音。

---

## 三、 文件改动清单

- **新增**：
  - `default_bus_layout.tres`（`Master` / `Music` / `SFX` 三总线）
  - `assets/audio/{ambient,footsteps,ui_shop,battle,h_voice}/*`（精选落盘正式音频）
  - `scripts/audio/island_audio_manager.gd`（全域音效、环境音、脚步与 3 类 H 音声管家）
  - `scripts/tools/test_autochess_checkpoint25.gd`（总线、音频加载、材质判定、节流防爆、H 音声 3 类映射、停止清理与零孤立节点测试）
- **修改**：
  - `project.godot`（绑定 `default_bus_layout.tres`）
  - `scripts/clover_island.gd`（挂载 `IslandAudioManager` 并接入环境、商店、令牌、战斗、H 互动与骑乘）
  - `scripts/world_character_controller.gd`（步距脚步与跳跃落地回调）
  - `scripts/island/island_centaur_mount_controller.gd`（马蹄慢步/疾驰/落地音效）
  - `scripts/island/l1_summoning_shop_controller.gd`、`scripts/autochess/autochess_tactical_terminal.gd`、`scripts/island/token_shop_keeper.gd`、`scripts/ui/main_menu_controller.gd`（UI、刷卡、买卡、升星、令牌与送礼音效）
  - `scripts/autochess/autochess_battle_3d_director.gd`（战斗 5 类通用音效事件接入）
  - `scripts/island/island_h_interaction_controller.gd`、`scripts/island/island_tactile_fondling_controller.gd`、`scripts/island/island_autonomous_h_controller.gd`、`scripts/island/island_f_interaction_controller.gd`（3 类 H 音声与送礼/跳蛋音效）

---

## 四、 验收标准（Headless 全量自动化）

1. **音频总线与资产完整**：`Master` / `Music` / `SFX` 三总线存在且响应 `GameSettingsStore.apply()`；`assets/audio/` 下全部精选音轨均可被 Godot 4.7.2 无报错加载（零损坏 WAV/OGG/MP3）。
2. **多材质脚步与环境音**：5 类地面材质（沙滩、草地、木地板、棋盘玻璃、涉水）坐标判定准确；室外/室内环境音量平滑衰减；半人马安柏慢步/疾驰/停步切换无残留循环音。
3. **商店/战斗节流与 3 类 H 音声**：刷新、买卡、三合一升星、令牌发放、送礼均触发对应音效；战斗同 Tick 爆发受节流保护不爆音；`soft` / `oral` / `intercourse` 三类 H 音声准确映射且停止演出/进入 14:00 战斗时立即停播。
4. **全套回归**：通过 `test_autochess_checkpoint25.gd`、`test_autochess_checkpoint24a.gd`、`test_autochess_checkpoint24b.gd`、`test_autochess_checkpoint21.gd`、`test_autochess_checkpoint22.gd`、`test_autochess_checkpoint6b.gd`，全部 **0 失败、0 孤立节点**。
