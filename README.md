# 乐园前线：色情自走棋（Clover Island 3D Pavilion）

本项目基于 **Godot Engine 4.7.2** 开发，结合了海岛沙盒交互（沙滩浪涌、实时 3D 脚印、踩草交互、人物 MToon 着色）与四叶草海上别墅 3D 自由漫游自走棋核心玩法。当前 **检查点 01 至 12** 已全部实现并通过自动化验证。

> **仓库说明**：为适配网页版 Gemini 的 GitHub 代码导入限制（≤ 100 MB、≤ 5,000 个文件），本仓库**仅包含代码、数据配置、着色器、场景定义（`.tscn`）与设计文档**；所有重型 `.glb` 模型、`.vrm` 角色、`.png` 贴图、`.f32` 地形高度场以及 `addons/vrm/` 插件源码均已通过 `.gitignore` 排除在本地工程中。

---

## 当前已完成核心玩法与里程碑（Checkpoints 01 – 12）

1. **每日六时段手动推进循环（一天 = 一回合）**
   - **`10:00` 商店购买与敌情侦察**：L1 五格实体召唤商店刷卡与站台按 `E` 购入；棋盘敌方半场与 `Tab` 战术终端同步展示今日敌方绯红海玻璃计划投影。
   - **`11:00` 敌方降临与赛前热身**：敌方波次实体化为真人 VRM 降临别墅，与我方干员共同开展上午日常并支持客座 H 互动。
   - **`12:00` 战术午餐**：敌我真人干员前往 L1 全海景餐厅 12 把餐椅入座用餐与日常互动。
   - **`13:00` 战前准备**：整理备战席与布阵，敌我参战干员同步走上中央 `10×10` 棋盘并装备对应阵营情趣武器。
   - **`14:00` 手动步进 Tick 战斗**：全员真 3D VRM 棋子按长演出 Tick 制展开战斗，配备 8 大阵营羁绊、48 位干员专属技能、6 类核心 Shader 特效与右侧战术统计面板（`V` 键折叠，含输出/承伤/续航/辅助四维分项与 MVP 战报）。
   - **`15:00+` 战后拖尸复活与自由休息**：战败敌我躯壳转化为物理布娃娃，由存活干员、俘虏或 Master 拖入 B1 海面复活 SPA 池泡水复苏，定时自动离池回归大厅日常。
2. **48 位首发干员矩阵、8 大阵营与 12 类情趣玩具武装**
   - 数据驱动的 48 位首发 VRM（+10 位轮换 + 主控荧，共 59 位）与 8 大阵营羁绊。
   - 12 类高精度 `.glb` 情趣玩具武装与敌我主题换色系统：我方固定**深紫堕落风（`abyss_violet`）**，敌方固定**冰瓷蓝白风（`frost_blue`）**，并随 1★~3★ 星级呈现自发光强度分级与脉冲效果，仅在 `13:00` 上阵与 `14:00` 战斗期间显示。
3. **别墅实景日常、平滑动作过渡与 H 互动系统**
   - 75 个共享家具日常槽位、Q 键主控智能日常交互、分拍入座/卧床/涉水与 `0.18 s` 骨骼四元数平滑混帧。
   - H 键实景指派模式覆盖全别墅 26 处锚点与 60 套 H 动作（40 套恋活 RX22 + 20 套公开 MMD），Master 默认担任攻方。
4. **全员 VRM 1.0 表情系统与 MMD 原片 Morph 驱动**
   - 从真实 MMD VMD 提取 32 套 H 表情轨迹（`data/autochess/mmd_vmd_expressions.json`），全面驱动 59 位 VRM 1.0 模型的眨眼、日常微表情、战斗专注、倒地/布娃娃闭眼，以及 MMD 与恋活 H 动作的真实原片表情播放。

---

## 常用操作与预览场景

- **主场景**：`scenes/clover_island.tscn`
  - `WASD` / 鼠标移动与自由漫游，`E` 与商店刷新台/召唤站台/拖尸交互，`Q` 触发附近家具智能日常，`Tab` 呼出随身 2D 战术终端，`H` 进入别墅实景 H 指派模式，`V` 切换战斗战术统计面板展开/折叠。
- **独立工具与预览场景**：
  - `scenes/tools/character_mmd_vrm_validation.tscn`：60 套 H 动作与 VRM 1.0 表情近景验收场景。
  - `scenes/tools/battle_motion_sandbox.tscn`：59 位 VRM 与 88 条恋活战斗动作及武器握持调试沙盒。

---

## 目录结构

- `data/autochess/`：纯数据配置层
  - 干员/羁绊/技能/商店概率表、`weapon_arsenal.json`（14 组武器挂点与敌我主题色）、`mmd_vmd_expressions.json`（32 套 MMD 原片表情轨迹）等。
- `scripts/`：GDScript 核心逻辑
  - `clover_island.gd`：主场景入口，负责岛屿地形、海浪模拟 `BeachSim`、建筑碰撞体挂载、中庭 3D 脚印及各系统装配。
  - `scripts/autochess/`：自走棋引擎、商店、战术终端、3D 战斗导演、战术统计面板、家园居民调度、每日家具分拍过渡（`autochess_daily_transition.gd`）、情趣武器挂载（`autochess_weapon_attachment.gd`）等。
  - `scripts/island/`：L1 召唤商店、别墅实景 H 互动、日常家具交互与战后 B1 SPA 拖尸复活控制器。
  - `scripts/characters/`：通用人形动作驱动（`shared_humanoid_motion.gd`）、VRM 1.0 表情驱动（`vrm_expression_driver.gd`）与物理布娃娃控制器（`corpse_ragdoll_controller.gd`）。
  - `scripts/tools/`：独立预览场景脚本、MMD VMD 表情提取器（`extract_mmd_vmd_expressions.py`）与检查点 01–12 自动化测试套件。
- `shaders/`：GLSL / GDShader 着色器与 `BeachSim` 计算着色器（海浪、地形、海玻璃棋盘、中庭白沙、6 类战斗技能与刷新溶解特效等）。
- `scenes/`：Godot 场景文件（`clover_island.tscn`、`scenes/island/` 各功能区及 `scenes/tools/` 预览场景）。
- `plans/`：总体策划与检查点归档（`00_3d_autochess_master_plan.md` 与 `plans/checkpoints/` 下全部 12 个检查点计划）。
- `docs/`：游戏设定与室内风格文档（`docs/游戏规则.txt`、`docs/风格一说明.md`）。

---

## 本地未上传资产与关键节点索引（供 AI 辅助编写代码参考）

主场景 `scenes/clover_island.tscn` 中的建筑与室内节点均放置在偏移 `Vector3(51.2, 0, 51.2)` 下（对应 Blender 世界坐标 `pav_c = (15.0, -15.0, 0.0)` 映射到 Godot 世界中心 `Vector3(66.2, y, 66.2)`）：

1. **`IslandGeometry`（`assets/clover_island/clover_island.glb` + `clover_island_bed.f32`）**
   - `IslandTerrain`：岛屿地形网格。
   - `Reef_01`–`Reef_16`：建筑底部石灰岩地基礁石与海岸点缀礁石。
2. **`Pavilion`（`assets/clover_island/clover_pavilion.glb`）**
   - 可见建筑：`01_WhiteShell`、`02_TeakDeck`、`03_Glass_Curtain`、`03_Glass_Railing`、`03_Glass_Pods`、`04_InteriorStairs`、`05_Bridges`、`06_PoolWater`、`07_RoofLawn`、`08_Courtyard`、`09_Guardrails`、`10_B1PoolSteps`、`11_Partitions`。
   - 专用行走碰撞体：`21_B1StairWalk-colonly`（下 B1 弧梯）、`22_SpiralWalk-colonly`（上 L2 螺旋楼梯）、`23_CourtyardWalk-colonly`（中央下沉中庭）、`24_PoolStairWalk-colonly`（B1 复活池踏步）。
3. **`CentralCourtyard`（`scenes/island/l1_central_courtyard.tscn` -> `l1_central_courtyard.glb`）**
   - 旋转 45° 摆放的 `10×10` 棋盘（`Courtyard_Board_Tiles`），预留 `tile_state_tex`（`10×10` `RGBA8`）与 `set_tile_state(col, row, color)` / `clear_tile_states()`。
   - 四块弓形干景白沙池（`Courtyard_Crescent_Sand`，标高 `Y = 3.40m`），支持实时 3D 脚印 `stamp_courtyard_footprint(point, yaw, left, depth)`。
4. **`SummoningShop`（`scenes/island/l1_summoning_shop.tscn` -> `l1_summoning_shop.glb`）**
   - 5 个召唤基座与交互锚点：`SummonSlot_01`–`05`、`PurchasePoint_01`–`05`、`ChessPieceAnchor_01`–`05`，以及南端 `Shop_Refresh_Terminal`。
5. **其他功能区与本地资产目录**
   - 一楼/二楼/B1：`PublicLounge`、`OpenConnector`、`PanoramicDining`、`WestEntryGarden`、`B1Spa`、`L2GuestSuites`。
   - 角色与武器资产（本地未入库）：`assets/characters/`（59 位 VRM 与动作库）、`assets/weapons/toy_arsenal/`（12 类 `.glb` 情趣武器模型）。
