# Checkpoint 27：渐进式按需游戏教学（左侧 Tips 面板）计划

## 1. 设计目标
- 采用**渐进式、按需披露**的教学方式：不弹出整页教程遮挡画面，仅在玩家**当前存档第一次遇到某个情境**时，于屏幕左侧弹出一条精炼的 Sea-Glass Tips 卡片。
- **单存档独立 Flag**：每条教学触发后立即将对应 `flag` 写入当前存档的 `tutorial_flags`（随 `AutochessRunCheckpoint` 存读档持久化，新开局自动清空，旧存档无该字段时无缝兼容为 `{}`）。
- **零打扰交互**：面板不拦截鼠标/键盘输入，默认显示约 `9 秒` 后平滑淡出；若玩家在显示期间提前执行了对应按键操作，则立即提前淡出；多条同时触发时自动进入轻量队列顺序播放，绝不堆叠遮挡。

---

## 2. 11 条教学条目与精确触发条件

| # | Flag ID | 标题 | 触发条件（当前存档首次） | 提示文案 | 提前完成消退动作 |
| :---: | :--- | :--- | :--- | :--- | :--- |
| 1 | `welcome_roam` | 探索四叶岛 | 新局进岛后累计移动满 `1.0 秒` | `WASD` 移动、`Shift` 奔跑、`右键拖动` 转镜头；按 `Esc` 可随时查看完整键位与存读档。 | 按 `Esc` |
| 2 | `board_deploy` | 棋盘布阵 | 拥有至少 `1` 名角色后，首次买到角色或踏上海玻璃棋盘 | 按 `Tab` 打开布阵面板，或站在棋格上按 `Q` 速选与搬运棋子（`X` 撤回备战席、`右键` 取消）。 | 按 `Tab` 或棋盘 `Q` |
| 3 | `day_phase_advance` | 推进时段 | 首日 `10:00` 且棋盘上已部署至少 `1` 名角色 | 准备好后按 `T`（或点右上角按钮）推进时段，依次经过热身、午餐、备战，在 `14:00` 自动开战。 | 按 `T` 或时段变化 |
| 4 | `daily_furniture_q` | 家具互动 | 首次走近任意可 `Q` 互动家具（沙发/椅子/吧台/温泉等，检测到 `Q` 提示可用） | 靠近设施按 `Q` 坐下或使用，坐着时再按 `Q` 可切换姿势，`Esc` 起身。 | 按 `Q` 使用设施 |
| 5 | `npc_interact_f` | 角色互动与爱抚 | 已有角色后，首次走近任一别墅 NPC（距 `<= 3.2 m`） | 靠近角色按 `F` 打开互动面板（对话、赠礼、道具）；对准胸部或胯下位置长按左键可直接爱抚。 | 按 `F` 或开始爱抚 |
| 6 | `h_spot_assign` | 互动指派 | **前置：已拥有至少 `1` 名角色**，且首次走近任意 H 互动点位（距 `<= 3.5 m`） | 按 `H` 进入互动指派，左键点选家具安排角色演出；若主角参演，就位后按 `C` 切第一/第三人称。 | 按 `H` |
| 7 | `signal_magazine` | 信号菜单 | 首次进入 `11:00` 热身阶段 | 按 `鼠标中键` 打开信号菜单，用 `1–5` 快速呼唤角色集合或调整状态。 | 按鼠标中键 |
| 8 | `battle_controls` | 自动战斗 | 首次进入 `14:00` 战斗阶段 | 战斗默认自动进行，`Space` 暂停或继续，`V` 展开或收起统计栏；结算后按 `Enter` 进入休息。 | 按 `Space` 或 `V` |
| 9 | `post_battle_drag` | 战后搬运 | 首次进入 `15:00+` 休息阶段，且靠近可拖动的倒地角色 | 对准倒地角色按 `E` 拖动或放下，可送往 B1 温泉池恢复。 | 按 `E` 拖动 |
| 10 | `token_shop` | 四叶草令牌 | 首次获胜获得第 `1` 枚令牌，或首次走近山坡砂糖柜台 | 获胜可得四叶草令牌，去出生点后方山坡找砂糖按 `E` 解锁礼盒、当番项圈、跳蛋与半人马安柏。 | 打开令牌商店 |
| 11 | `assistant_m` | 游戏助手 | 首次进入 `13:00` 备战阶段（或首次战败） | 按 `M`（或暂停菜单点「游戏助手」）可咨询阵容建议，或直接让助手安排别墅互动。 | 按 `M` 打开助手 |

---

## 3. 模块与文件改动设计

### 3.1 单存档持久化（2 个文件）
- **`scripts/autochess/autochess_shop_system.gd`**：
  - 新增 `var tutorial_flags: Dictionary = {}`，在 `start_new_run()` 中清空。
  - 新增 `mark_tutorial_seen(id: String) -> bool` 与 `has_tutorial_seen(id: String) -> bool`。
- **`scripts/autochess/autochess_run_checkpoint.gd`**：
  - `capture()` 中保存 `"tutorial_flags": shop.tutorial_flags.duplicate(true)`。
  - `restore_startup()` 中读取并校验 `payload.get("tutorial_flags", {})`（仅保留有效 `String -> bool` 项，兼容旧存档）。

### 3.2 左侧 Tips 控制器与面板（1 个新脚本）
- **新增 `scripts/island/island_tutorial_tips_controller.gd`**（挂载在 `CloverIsland` 下，独立 `CanvasLayer` layer 6）：
  - **UI 样式**：固定在左侧中上区（`anchor_left = 0`, `offset_left = 24`, `offset_top = 128`, 宽 `360 px`），复用 `SeaGlassTheme` 磨砂玻璃卡片 + 粉色/海蓝指示竖条 + 标题 + 正文（富文本或清晰键位高亮），全程 `MOUSE_FILTER_IGNORE` 不挡操作，带滑入/淡出动画。
  - **状态队列**：`_queue: Array[String]` + `_current_id: String` + `_remaining: float`；同一条 `id` 一旦入队即标记 `shop.mark_tutorial_seen(id)`，绝不重复入队。
  - **界面避让**：当暂停菜单、商店终端、LLM 对话、令牌商店、布阵面板等全屏/模态界面打开时自动隐藏暂停倒计时，关闭后平滑恢复显示（战斗阶段则允许显示 `battle_controls`）。
  - **信号 + 轻量轮询（每 `0.25 s`）检测触发**：
    - `phase.phase_changed` → 触发 `signal_magazine` (`11:00`)、`assistant_m` (`13:00`)、`battle_controls` (`14:00`)；
    - `shop.transaction_finished` → 首次买到棋子或上阵后检测 `board_deploy` / `day_phase_advance`；首次战败检测 `assistant_m`；
    - `shop.token_store.token_awarded` → 触发 `token_shop`；
    - 轻量距离扫描（每 `0.25 s`）：
      - 玩家累计移动 `>= 1.0 s` → `welcome_roam`；
      - `daily_interaction` 存在可用 `Q` 家具目标 → `daily_furniture_q`；
      - `shop` 已有至少 1 名角色 + 玩家靠近任意 NPC (`<= 3.2 m`) → `npc_interact_f`；
      - `shop` 已有至少 1 名角色 + 玩家靠近任意 H 锚点 (`<= 3.5 m`) → `h_spot_assign`；
      - `15:00+` 且 `spa_recovery` 存在可拖动目标 → `post_battle_drag`；
      - 玩家靠近砂糖柜台 (`<= 4.5 m`) → `token_shop`；
      - 玩家踩在棋盘格且拥有棋子 → `board_deploy`。
  - **提前消退**：监听对应按键或控制器事件（如按下 `Q`/`F`/`H`/`Tab`/`T`/`M`/`Space`/`V`/`E`/中键），若与当前展示的 Tip 匹配则将 `_remaining` 缩短至 `0.35 s` 立刻淡出。

### 3.3 主场景接线（1 个文件）
- **`scripts/clover_island.gd`**：在 `_attach_autochess()` 中实例化 `IslandTutorialTipsController` 并 `bind(...)` 注入 `player`、`shop`、`day_phase`、`residents`、`board_view`、`daily_interaction`、`h_interaction`、`spa_recovery`、`token_shop_keeper` 与 `ui_blocked` 回调。

---

## 4. 自动化测试与回归验收
- **新增 `scripts/tools/test_autochess_checkpoint27.gd`**：
  1. 校验 11 条教学条目定义完整（无空标题/空文案、无字面省略号）；
  2. 校验 `tutorial_flags` 仅触发一次、不会重复入队，以及 `start_new_run()` 自动清空；
  3. 校验 `AutochessRunCheckpoint.capture()` / `restore_startup()` 完整保存与恢复 `tutorial_flags`，旧存档缺字段时向后兼容为 `{}`；
  4. 校验前置条件：未招募角色时靠近 H 点位 **不触发** `h_spot_assign`，招募角色后靠近才触发；首次进入 `11:00` 触发 `signal_magazine`；`npc_interact_f` 文案包含「胸部」与「胯下」；
  5. 校验动作完成提前消退与多条排队顺序播放；
  6. 校验 `orphans == 0`。
- **回归测试**：顺带跑一遍 `test_autochess_checkpoint24a.gd`（存档兼容）与 `test_autochess_checkpoint26.gd`，确保零回归。
