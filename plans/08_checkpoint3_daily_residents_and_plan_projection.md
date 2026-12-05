# 08 阶段一 · 检查点 03 实施计划：日常家园棋子行动、海玻璃计划投影与 13:00 自动就位

> **目标**：打通「**买棋子入住家园 -> Tab 排布计划生成海玻璃棋子投影（方案 D） -> 13:00 战前准备时棋子自主从家园走到棋盘就位**」的日常与布阵核心闭环。  
> **已敲定视觉方案**：经 `scenes/tools/vrm_hologram_test.tscn` 四方案实机对比，Master 已选定 **方案 D（CrystalOpaque 不透明海玻璃/琉璃棋子）** 作为棋盘计划投影表现：单 pass 不透明、0 内部穿帮、高辨识度、极低 GPU 开销。  
> **范围边界（本检查点不做）**：家园行动先采用**占位逻辑**（预设 L1 安全点位待机与巡游，不做复杂家具坐姿/对话 AI）；14:00 实际 Tick 战斗与敌方波次留给检查点 04。

---

## 一、 交付清单与精确文件路径

### 1. 每日阶段状态机：`scripts/autochess/autochess_day_phase.gd`
纯逻辑节点（或 `RefCounted` + 信号封装，便于无头单测），严格按总体策划的**非实时手动阶段制**管理每日 5 个时段：
- **阶段枚举 `Phase`**：
  1. `MORNING_SHOP`（`10:00｜上午·商店购买与热身`）
  2. `NOON_ACTIVITY`（`12:00｜中午·中午活动`）
  3. `BATTLE_PREP`（`13:00｜午后·战前准备`）
  4. `BATTLE`（`14:00｜下午·自走棋战斗`，本检查点先作占位时段）
  5. `POST_BATTLE_REST`（`15:00+｜战后·结算、复活与休息`）
- **核心接口与信号**：
  - `signal phase_changed(old_phase: int, new_phase: int, day_index: int)`
  - `get_phase() -> int`、`get_phase_label() -> String`、`get_clock_text() -> String`
  - `is_plan_projection_phase() -> bool`（`MORNING_SHOP` / `NOON_ACTIVITY` / `POST_BATTLE_REST` 返回 `true`）
  - `is_board_live_phase() -> bool`（`BATTLE_PREP` / `BATTLE` 返回 `true`）
  - `advance_phase(shop: AutochessShopSystem = null) -> int`：按顺序推进到下一时段；从 `POST_BATTLE_REST` 推进到次日 `MORNING_SHOP` 时，自动触发 `shop.advance_to_next_day()` 完成次日金币/经验与商店刷新结算。

### 2. 海玻璃计划投影正式着色器：`shaders/render/autochess_plan_crystal.gdshader`
由实测选定的方案 D（`hologram_test_crystal_opaque.gdshader`）升级为正式棋盘投影着色器：
- `render_mode cull_back, depth_draw_opaque;`（100% 单 pass 不透明，彻底杜绝 VRM 眼球/口腔/多层衣物穿帮）；
- 保留原 VRM 贴图 alpha cutout 裁剪（`tex.a < 0.35 discard`，确保睫毛/眉毛/发片边缘利落）与去饱和明度细节，并自动剥离 MToon `next_pass` 描边；
- 配色贴合四叶草海岛磨砂海玻璃美学：冰透海玻璃青蓝主体 + 柔和樱粉菲涅尔高光边 + 缓慢上行细微扫描光带 + 脚底青蓝计划底座环。

### 3. 3D 棋盘计划投影器升级：`scripts/autochess/autochess_board_3d_view.gd`
升级现有 `AutochessBoard3DView`，使其专注负责 **棋盘计划投影（CrystalOpaque）+ 格面亮灯 + 星级标注**：
- 绑定 `AutochessDayPhase` 与 `AutochessShopSystem`；
- 棋盘上的计划预览模型统一应用 `autochess_plan_crystal.gdshader` + 脚底计划光环；
- **按棋子实机就位状态显隐投影**：
  - 提供 `set_unit_arrived_on_board(instance_id: int, arrived: bool)`；
  - 在 `10:00` / `12:00` / `15:00+` 日常阶段，所有已排入 `shop.board` 的棋子在中央棋盘显示**海玻璃计划投影**；
  - 在 `13:00`（`BATTLE_PREP`）期间，某位真人棋子尚未走到目标格时，对应格子继续保留海玻璃计划投影作为落点提示；**当真人棋子抵达该格后，立刻隐藏该格计划投影**，无缝切换为真人实机站位！
  - 若在 `13:00` 期间通过 `Tab` 拖动换位、撤回或出售，实时同步投影与亮灯状态。

### 4. 家园日常棋子占位行动与 13:00 自动就位：`scripts/autochess/autochess_home_residents.gd`
新建 3D 家园居民管理器，挂接至 `clover_island.gd`，负责所有已购棋子（`shop.bench + shop.board`）的**真实 MToon 3D 角色实体**：
- **数据同步**：监听 `shop.state_changed` / `shop.board_changed` 与 `day_phase.phase_changed`：
  - 玩家在商店买下任意棋子后，该棋子立即以**真 3D VRM 实体**出现在海岛 L1 公共家园区域（按需异步加载 + LRU 复用，保持流畅帧率）；
  - 出售棋子或 3 合 1 升星消耗旧实例时，立即清理被消耗实例并保留/更新合星后的主实例。
- **家园占位漫游（`HOME_IDLE` / `HOME_WALK`）**：
  - 在 L1 公共区域（休息大厅 `PublicLounge`、海景餐厅 `PanoramicDining`、商店前走廊、庭院外圈回廊）布置一组经场景高度与障碍校验的**安全休闲航点**（避免穿墙、掉海或踩进棋盘中央）；
  - 处于日常阶段（`10:00` / `12:00` / `15:00+`）的棋子，以及 `13:00` 时留在备战席未上场的棋子，在空闲航点之间执行轻量化占位循环：`待机(shared_world_A01) 4~10s -> 挑一个空闲点位 -> 行走(A05) 平滑转向移动过去 -> 抵达后继续待机`。
- **13:00 自动前往棋盘就位（`MARCH_TO_BOARD` -> `ON_BOARD_READY`）**：
  - 时段切入 `13:00`（`BATTLE_PREP`）时，所有在 `shop.board` 中有计划格位的棋子自动切换为 `MARCH_TO_BOARD`，经由 L1 走廊入口安全中转点平滑步行至各自 `courtyard.grid_to_world(x, y)` 目标格；
  - 抵达目标格后：精准对齐格心与贴地高度、面向敌方半场（`y = 9`）、切回待机动作、显示实机星级标签，并调用 `board_view.set_unit_arrived_on_board(instance_id, true)` 隐藏对应海玻璃投影；
  - 若在 `13:00` 期间通过 `Tab` 更改了棋子目标格位，该棋子自动从当前位置走到新格位；若被撤回备战席，则切换回 `HOME_WALK` 走回家园休闲点；
  - 阶段直接推进到 `14:00`（`BATTLE`）时，若仍有棋子尚未走完，直接瞬移补齐就位并隐藏投影，保证绝不卡住开战；阶段切回 `15:00+` 或次日 `10:00` 时，场上棋子全部切回 `HOME_WALK` 散回海岛家园，同时恢复棋盘海玻璃计划投影。

### 5. `Tab` 战术终端阶段联动：`scripts/autochess/autochess_tactical_terminal.gd`
在现有占位 2D 终端顶部栏做最小必要扩展：
- 顶部状态条展示当前时段（如 `Day 1 | 10:00 上午·商店购买与热身 | Lv.3 | 上阵 3/3 | 金币 8G`）；
- 新增占位按钮 `[下一时段 ->]`，点击即可推进每日时段（`10:00 -> 12:00 -> 13:00 -> 14:00 -> 15:00+ -> 次日 10:00`），同时支持在棋盘格提示当前是「计划投影中」还是「棋子已就位 / 正在前往」。

### 6. 自动化无头单测 + 实机预览钩子
- **`scripts/tools/test_autochess_checkpoint3.gd`**：
  - 验证 `AutochessDayPhase` 5 阶段流转与跨日自动触发 `shop.advance_to_next_day()`；
  - 验证日常阶段（`10:00` / `12:00`）已购棋子全部处于家园漫游态，且棋盘计划投影全显示；
  - 验证切入 `13:00` 后，上场棋子进入 `MARCH_TO_BOARD`、备战席棋子继续留在家园；模拟时间推进后棋子抵达目标格并切换 `ON_BOARD_READY`，对应海玻璃投影自动隐藏；
  - 验证 `13:00` 期间换位、撤回、出售、合星以及提前推进至 `14:00` 时的强制补齐就位逻辑。
- **`scripts/clover_island.gd` 新增预览参数**（不破坏原有 `--shop-preview` / `--board-preview`）：
  - `--daily-preview`：`10:00` 日常态，自动买 4 位干员并布阵 3 位，中央棋盘显示 3 尊方案 D 海玻璃计划投影，4 位真人干员在 L1 公共家园自由活动；
  - `--prep-preview`：`13:00` 战前准备态，展示棋子步行前往中央棋盘及就位替换投影的实机效果。

---

## 二、 验收标准（Antigravity 独立复核）
1. `test_autochess_checkpoint1.gd`、`test_autochess_checkpoint2.gd` 与 `test_autochess_checkpoint3.gd` 在 Godot 4.7.2 无头模式下 **100% PASS（exit code 0）**；
2. 全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`；
3. `--daily-preview` 与 `--prep-preview` 2560×1440 实机截图 0 报错：
   - `--daily-preview` 中央海玻璃棋盘清晰可见方案 D 琉璃计划投影（0 内部穿帮），且 L1 公共家园可见真人 VRM 棋子；
   - `--prep-preview` 可见棋子步入棋盘/就位并替换对应投影，GPU 帧时保持流畅（`< 12 ms`）。
