# 乐园前线：色情自走棋（Clover Island 3D Pavilion）

本项目基于 **Godot Engine 4.7.2** 开发，结合了海岛沙盒交互（沙滩浪涌、实时 3D 脚印、踩草交互、人物 MToon 着色）与四叶草海上别墅自走棋核心玩法。

> **仓库说明**：为适配网页版 Gemini 的 GitHub 代码导入限制（≤ 100 MB、≤ 5,000 个文件），本仓库**仅包含代码、着色器、场景定义（`.tscn`）与设计文档**；所有重型 `.glb` 模型、`.vrm` 角色、`.png` 贴图、`.f32` 地形高度场以及 `addons/vrm/` 插件源码均已通过 `.gitignore` 排除在本地工程中。

---

## 目录结构

- `scripts/`：GDScript 核心逻辑
  - `clover_island.gd`：主场景入口，负责岛屿地形高度场、海浪模拟 `BeachSim`、建筑碰撞体挂载、中庭 3D 脚印判断及复习/预览机位。
  - `cove.gd` / `island_vegetation.gd`：海岸基础框架、草地/植被与交互系统。
  - `l1_central_courtyard.gd`：一楼中央 `10×10` 海玻璃战斗中庭控制脚本，包含 `1024×1024` 局部脚印高度图与未来战斗高亮接口 `set_tile_state(col, row, color)`。
  - `l1_public_lounge.gd`：一楼公共家具与 `AreaLight3D` 天光/暖光渲染绑定脚本。
- `shaders/`：GLSL / GDShader 着色器与 `BeachSim` 计算着色器（`compute/beach.compute`、`render/terrain.gdshader`、`render/water.gdshader`、`render/courtyard_board.gdshader`、`render/courtyard_sand.gdshader`、`render/courtyard_seaglass.gdshader` 等）。
- `scenes/`：Godot 场景文件（`clover_island.tscn` 主场景及 `scenes/island/` 下各功能区子场景）。
- `docs/`：游戏设定与室内风格文档
  - `docs/游戏规则.txt`：自走棋核心玩法规则、7 阶段流程与羁绊世界书。
  - `docs/风格一说明.md`：「现代热带海岛别墅」视觉规范与材质/布光基准。

---

## 本地未上传资产与关键节点索引（供 AI 辅助编写代码参考）

主场景 `scenes/clover_island.tscn` 中的建筑与室内节点均放置在偏移 `Vector3(51.2, 0, 51.2)` 下（对应 Blender 世界坐标 `pav_c = (15.0, -15.0, 0.0)` 映射到 Godot 世界中心 `Vector3(66.2, y, 66.2)`）：

1. **`IslandGeometry`（`assets/clover_island/clover_island.glb` + `clover_island_bed.f32`）**
   - `IslandTerrain`：岛屿地形网格。
   - `Reef_01`–`Reef_16`：建筑底部石灰岩地基礁石与海岸点缀礁石。
2. **`Pavilion`（`assets/clover_island/clover_pavilion.glb`）**
   - 可见建筑：`01_WhiteShell`、`02_TeakDeck`、`03_Glass_Curtain`、`03_Glass_Railing`、`03_Glass_Pods`、`04_InteriorStairs`、`05_Bridges`、`06_PoolWater`、`07_RoofLawn`、`08_Courtyard`、`09_Guardrails`、`10_B1PoolSteps`、`11_Partitions`。
   - 专用行走碰撞体：
     - `21_B1StairWalk-colonly`（西南下 B1 弧梯）
     - `22_SpiralWalk-colonly`（东南上 L2 螺旋楼梯）
     - `23_CourtyardWalk-colonly`（中央下沉中庭台阶与地面）
     - `24_PoolStairWalk-colonly`（B1 复活池全宽踏步）
3. **`CentralCourtyard`（`scenes/island/l1_central_courtyard.tscn` -> `l1_central_courtyard.glb`）**
   - 旋转 45° 摆放的 `10×10` 棋盘（`Courtyard_Board_Tiles`），预留 `tile_state_tex`（`10×10` `RGBA8`）与方法：
     - `set_tile_state(col: int, row: int, color: Color)`
     - `clear_tile_states()`
   - 四块弓形干景白沙池（`Courtyard_Crescent_Sand`，标高 `Y = 3.40m`），支持实时 3D 脚印 `stamp_courtyard_footprint(point, yaw, left, depth)`。
4. **`SummoningShop`（`scenes/island/l1_summoning_shop.tscn` -> `l1_summoning_shop.glb`）**
   - 5 个召唤基座与交互锚点：`SummonSlot_01`–`05`、`PurchasePoint_01`–`05`、`ChessPieceAnchor_01`–`05`，以及南端 `Shop_Refresh_Terminal`。
5. **其他一楼功能区与角色**
   - `PublicLounge`（`l1_public_lounge.tscn`）、`OpenConnector`（`l1_open_connector.glb`）、`PanoramicDining`（`l1_panoramic_dining.tscn`）、`WestEntryGarden`（`l1_west_garden.tscn`）、`L1CeilingWash`、`L1WallWash`。
   - 主控角色：`world_lumine.tscn`（`lumine.vrm`）。
