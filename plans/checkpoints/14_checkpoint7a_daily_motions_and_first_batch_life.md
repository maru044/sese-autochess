# 14 阶段三 · 检查点 07A 实施计划：第一批日常动作导入、多槽位共享家具、NPC 自动生活与主控 Q 键智能日常

> **目标**：将本地免费日常动作库（`A21 ~ A24`、`A28`、`A32`）清洗重定向为统一的 `shared_humanoid_schema = 1` 动画资产，率先开放四叶草别墅 **4 大高频共享区（共 33+ 个实测不穿模多人槽位）**，把 NPC 从单纯游荡升级为按 5 时段自主入座、12:00 餐厅聚餐、13:00/14:00 备战席观战的日常生活状态机，并为玩家主角落地 **平时 0 弹窗、短按 `Q` 智能选座/换姿、按 `WASD` 丝滑起身** 的无干扰日常互动系统。

---

## 一、 第一批日常动作资产导入与校准（`assets/animations/daily_life/`）

从已核实的本地免费日常 CC0 目录（`D:/重要资产/02 动作/01 免费日常 CC0/Godot 日常动作/`）转换并验收以下首批动作，全部输出为 `shared_humanoid_schema = 1` 的 `.tres` 资源并登记至 `data/autochess/daily_motions.json`：
1. **`daily_sit_enter.tres`**（源自 `A21`，坐下过渡）
2. **`daily_sit_idle.tres`**（源自 `A22`，坐姿放松待机循环）
3. **`daily_sit_talk.tres`**（源自 `A23`，坐姿交谈循环）
4. **`daily_sit_exit.tres`**（源自 `A24`，起身过渡）
5. **`daily_sit_dine.tres`**（以 `A22` 坐姿下半身 + `A28` 饮食上半身轨道合成，专供 `12:00` 餐厅聚餐循环）
6. **`daily_lie_sleep.tres`**（源自 `A32`，卧姿睡眠循环，提前完成骨骼校准供下一批套房大床直接复用）

**几何校准要求**：
- 对全部坐姿循环实测骨盆/坐骨与鞋底高度，在 `daily_motions.json` 中记录三档坐高偏移参数（低沙发 `~0.39 m`、常规餐椅/藤椅 `~0.50 m`、大厅/花园较高沙发 `~0.53 ~ 0.56 m`），确保所有 VRM 角色臀部自然贴合坐垫、双脚稳落地面不穿地板不悬空。

---

## 二、 第一批共享日常家具多槽位配置表与互斥协调器

1. **配置文件：`res://data/autochess/daily_furniture_slots.json`**（基于 `plans/14_daily_life_motions_and_smart_interaction_report.md` 实测坐标，先开 4 大高频区）：
   - **L1 公共休息大厅**：大厅长沙发 `Sofa_Atrium`（**6 座**）、东西休闲椅（**4 座**）、吧台前站聊/饮茶（**4 站位**）；
   - **L1 全海景餐厅**：**12 把实体餐椅**（中庭排 6 + 海景排 6，精确面向弧形石桌，支持 `12:00` 全员同桌就餐）；
   - **L1 西花园 & 开放海景窗廊**：弧形花园长沙发（**3 座**）、藤编休闲椅（**1 座**）、开放窗廊小沙发（**2 座**）、窗廊海景玻璃栏杆（**3 望海站位**）；
   - **L2 东侧观战看台**：东侧观战长沙发（**3 座**，面朝中央棋盘，供 `13:00` 与 `14:00` 备战席干员及主控落座观战）。
   - 每个槽位记录：`slot_id`、`furniture_id`、`zone_id`、`floor_id`、`activity_type`（`sit` / `dine` / `stand_bar` / `stand_railing`）、`seat_pos`、`facing_yaw`、`approach_pos`、`exit_pos`、`seat_height_tier`、`allowed_phases` 以及关联的 H 锚点互斥 ID `mutex_h_anchor_ids`。
2. **共享槽位协调器：`res://scripts/autochess/autochess_daily_slot_coordinator.gd`**
   - 统一维护 `Free / Reserved / Occupied / Exiting` 状态机与预约令牌（防多角色抢同一座位、预约超时回收）；
   - **与 H 互动系统双向互斥**：若某家具被 `IslandHInteractionController` 启动 H 演出，立即通知协调器释放该家具上的日常占位/预约；日常 NPC 与主控均跳过正在进行 H 演出的家具；
   - 跨日、新开局、出售、合并与退场时 100% 回收锁，0 泄漏。

---

## 三、 NPC 自动日常生活状态机升级（`autochess_home_residents.gd`）

在保留现有 `AStar3D` 行走（`1.65 m/s`）、演员缓存上限与 H 借调机制的前提下，扩展居民日常行为循环：
- `HOME_IDLE` / `HOME_WALK` -> 依据当前时段权重自动向 `AutochessDailySlotCoordinator` 预约空槽 -> 步行至 `approach_pos` -> 平滑对齐并播放 `daily_sit_enter` -> 进入 `DAILY_OCCUPY` 循环播放 `daily_sit_idle` / `daily_sit_talk` / `daily_sit_dine`（餐椅 12:00 优先饮食/交谈）-> 停留一段时间或时段切换时播放 `daily_sit_exit` 退回 `exit_pos` 并释放槽位。
- **按时段驱动**：
  - `10:00` 上午：自主在大厅沙发、休闲椅、吧台、西花园与窗廊活动（保护召唤台与刷新台过道）；
  - `12:00` 中午：分批（每批 2~3 人错峰）高权重前往 **L1 全海景餐厅 12 把餐椅**入座吃午饭，给主控留 1 个 8 秒软优先席；
  - `13:00` 战前准备 & `14:00` 战斗：上阵干员立即释放日常槽位走上棋盘，**备战席干员**继续留在/前往 **L2 观战沙发**或大厅休息位；
  - `15:00+` 战后休息：全员回归大厅、西花园、窗廊与观战沙发自由歇息。

---

## 四、 主控 `Q` 键「零刷屏智能日常互动」（`scripts/island/island_daily_interaction_controller.gd`）

1. **键位与零干扰原则**：
   - 使用别墅当前完全空闲的 **`Q`** 键（绝不占用 `E` 商店、`F` 买经验、`H` H 指派），平时自由漫游 **0 弹窗、0 常亮提示、0 常亮光圈**；
2. **按键意图感知与自动就位**：
   - 短按 `Q` 时在玩家 `2.6 m` 同楼层、镜头水平 `±35°` 范围内按综合分（镜头对齐 40% + 距离 30% + 身体朝向 15% + 语义 15%）自动选定目标家具与最近空槽（若所看座位已被占，自动改选同件家具相邻空位）；
   - 锁定成功时仅在目标位闪 `0.25 ~ 0.4 s` 的极淡海玻璃微光确认（满位则极淡琥珀光后静默）；
   - 主角自动短距离走到 `approach_pos`、转身对齐并播坐下/望海动画，入座期间保留鼠标右键环绕镜头与滚轮缩放（坐 L2 观战沙发看 14:00 战斗时正常响应战斗快捷键）；
3. **换姿与丝滑退出**：
   - 已入座状态下再轻点 `Q`：循环切换该槽位可用日常姿势（放松坐 / 坐聊 / 吃饭）；
   - **任意 `WASD` 方向键或 `Space`**：立即平滑起身退回 `exit_pos` 并无损交回自由漫游；
   - **`Esc` 优先级**：严格接入 `island_escape_menu.gd` 优先级链（在 `Tab` / `H` 之后、退出游戏确认弹窗之前，先退出主控日常坐姿，绝不误弹退出游戏！）。

---

## 五、 验收标准（无头单测 + `2560×1440` 实机图）

1. **无头单测**：新建 `res://scripts/tools/test_autochess_checkpoint7a.gd`，验证：
   - 全部 6 条首批日常 `.tres` 存在、合法且 `shared_humanoid_schema = 1`；
   - 33+ 个日常槽位坐面高度与可站立 `approach_pos` / `exit_pos` 合法；
   - `12:00` 餐厅多人入座无重叠、主控 `Q` 键意图选座/邻座替补/换姿/`WASD` 与 `Esc` 起身正常；
   - `13:00` 上阵干员离席上板、备战席保留日常、H 互动双向互斥、以及 `test_autochess_multiday_leak.gd` 8 天 0 孤儿节点回归 PASS；
2. **实机视觉验收**：在 `clover_island.gd` 增加 `--daily-life-preview` 产出 2 张 `2560×1440` 截图至 `D:\角色卡\自走棋\效果图\godot_preview\daily_life\`：
   - `01-noon-dining-party.png`（`12:00` 全海景餐厅多位干员 + 主控同桌坐姿用餐）
   - `02-lounge-and-spectator.png`（大厅长沙发 / L2 观战沙发多位干员与主控自然落座，臀部贴坐垫、双脚不穿地板）
3. **代码底线**：全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`。
