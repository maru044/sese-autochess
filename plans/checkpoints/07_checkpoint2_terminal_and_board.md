# 07 阶段一 · 检查点 02 实施计划：Tab 占位战术终端与中央 3D 棋盘实时联动

> **目标**：基于检查点 01 已完成的 `AutochessCatalog` 与 `AutochessShopSystem`，补齐 **棋盘部署/换位/撤回/出售 + 跨区自动合星留场** 纯逻辑、新增 **按 `Tab` 开关的简洁占位 2D 战术终端**，并与中央 `10×10` 下沉磨砂海玻璃 3D 棋盘实现 **真 3D VRM 棋子实时落位 + `tile_state_tex` 亮灯联动**。  
> **范围边界（本检查点不做）**：`Tab` 面板为简洁占位 UI（保证交互逻辑 100% 正确、清晰可用即可，不做华丽美术动效）；暂不做 14:00 自动战斗与敌方波次（留给检查点 03）。

---

## 一、 交付清单与精确文件路径

### 1. 纯逻辑层扩展：`scripts/autochess/autochess_shop_system.gd`
在现有 `AutochessShopSystem` 基础上扩展 `10×10` 棋盘部署状态与原子事务（保持检查点 01 全部 56 项单测 100% 向下兼容）：
- **棋盘数据结构**：`board: Array[Dictionary]`（每条含 `instance_id: int`、`char_id: StringName`、`star: int`、`x: int`、`y: int`，并给备战席棋子同样赋予唯一 `instance_id`）；我方合法部署半场为 `x in [0..9], y in [0..4]`，敌方半场 `y in [5..9]` 不可部署。
- **核心事务接口**（均发出 `state_changed` 或 `board_changed` 信号并返回 `{ok: bool, reason: String}`）：
  1. `deploy_from_bench(bench_index: int, x: int, y: int) -> Dictionary`：校验合法我方半场坐标；若 `(x, y)` 为空，检查 `board.size() < level` 后将棋子移上棋盘；若 `(x, y)` 已有我方棋子，则与 `bench[bench_index]` 直接互换（不超人口上限！）。
  2. `move_board_unit(from_x: int, from_y: int, to_x: int, to_y: int) -> Dictionary`：我方半场内移动至空格，或与另一名我方棋子互换坐标。
  3. `recall_to_bench(x: int, y: int) -> Dictionary`：将棋盘棋子撤回 8 格备战席（备战席满 8 格时拒绝并返回原因）。
  4. `sell_board_unit(x: int, y: int) -> Dictionary`：直接出售棋盘上的棋子，按检查点 01 回收规则退款并将对应基础张数（`1 / 3 / 9`）退回公共卡池。
  5. **跨区自动 3 合 1 升星（关键！）**：商店 `buy_offer()` 触发合星时，同时扫描 **`board + bench`** 的所有同名同星棋子；若参与合星的 3 张卡里至少有 1 张在 `board` 上，**合星后的高星棋子必须留在棋盘上原有的第一张格位（`x, y`）**，其余两张消耗掉，绝不把已上场主力吸回备战席！同时确保「满 8 格备战席直接合星」对 `board + bench` 跨区凑 3 张同样生效！
  6. `get_board_synergies() -> Dictionary`：基于当前 `board` 调用 `compute_active_synergies(board)` 返回实时职业/阵营计数与激活档位（按不去重规则直接累加）。

### 2. 中央 3D 海玻璃棋盘接口扩展：`scripts/l1_central_courtyard.gd`
- 保持原有海玻璃材质、脚印沙地、氛围灯光完全不变；
- 检查 `Courtyard_Board_Tiles` 实际网格局部/世界包围盒（自动从 `Courtyard_Board_Tiles` 的 AABB 推导精确格心与格距，避免硬编码偏移！），对外提供：
  - `grid_to_world(x: int, y: int) -> Vector3`：返回第 `(x, y)` 格正中心的 3D 世界坐标（`y` 高度严格贴齐海玻璃棋盘顶面）；
  - `set_board_highlights(occupied_cells: Array[Vector2i], selected_cell: Vector2i, range_cells: Array[Vector2i], deploy_mode: bool)`：写入 `10×10` `_tile_state_image` 并更新 `_tile_state_tex` 与 `board_fx_strength`（部署/有棋子时开启适度亮灯：我方半场可用格淡微光、已落位格柔和青蓝、选中格高亮暖金、射程范围格淡粉提示，无棋子且未开面板时自然柔和）。

### 3. 3D 棋盘棋子呈现器：`scripts/autochess/autochess_board_3d_view.gd`
- 挂载到 `CentralCourtyard`（或在 `clover_island.gd` 中绑定 `shop_controller.shop_system` 与 `central_courtyard`）；
- 监听 `AutochessShopSystem` 的棋盘变化信号，维护棋盘上真 3D VRM 棋子实例（复用 `shared_humanoid_motion.gd` + `shared_world_A01.tres` 待机 + `mtoon_materials.gd` + `sole_offset` 精准贴地，按 `instance_id` 复用节点，**按需加载 + 最多保留 16 个缓存节点，绝不预加载 48 个 VRM**）；
- 我方棋子统一面向敌方半场（`+Z` 或朝向 `y = 9` 方向，保证方向与棋盘坐标一致）；合星时在 3D 棋子脚底/头顶显示清晰轻量的 `★ / ★★ / ★★★` 星级指示（Label3D 即可）；
- 同步调用 `central_courtyard.set_board_highlights(...)` 更新 3D 棋盘格亮灯。

### 4. 占位版 `Tab` 随身 2D 战术终端：`scripts/autochess/autochess_tactical_terminal.gd`
- 在 `clover_island.gd` 中挂载并绑定 `shop_system`、`board_3d_view` 与 `player`；
- **开关与输入控制**：在岛上任意位置按 **`Tab`** 开关半透明深色 2D 终端；打开时自动将鼠标切为 `MOUSE_MODE_VISIBLE` 并暂停玩家移动/镜头旋转输入（可通过给 `player` 设开关或拦截输入实现，不破坏原有操控）；再按 **`Tab`** 或 **`Esc`** 立刻关闭并恢复 `MOUSE_MODE_CAPTURED` 与第三人称漫游；
- **简洁占位布局（逻辑完备、点选式防误触）**：
  - **顶部栏**：`Day N | Lv.X (exp/need) | 上阵 B/Lv | 金币 XG | 免费刷新 F` + `[升本 4G]` 按钮 + `[关闭 Tab]` 按钮；
  - **中央 `10×10` 网格按钮**：上方 5 行（`y = 5..9` 敌方半场，灰显只读）、下方 5 行（`y = 0..4` 我方半场，点击选中已有棋子或把当前选中棋子部署/移动/互换至该格；格内文字显示 `角色名\n★ 职业`）；
  - **底部 8 格备战席按钮**：显示已购棋子（`角色名 ★ 费用`），点击选中后可直接点我方半场任意格部署/互换；旁边放 `[撤回备战席]` 与 `[出售 +XG]` 操作按钮；
  - **右侧实时羁绊栏**：动态列出当前棋盘上阵的 **职业（`X/3` / `X/6`）** 与 **阵营（`X/3` / `X/5`）** 实时计数，高亮已激活档位；
  - 选中棋盘上某棋子时，同步高亮 2D 网格与 3D 海玻璃棋盘上该棋子的切比雪夫射程格！

### 5. 自动化无头单测 + 实机预览钩子
- **`scripts/tools/test_autochess_checkpoint2.gd`**：覆盖棋盘部署、人口上限拦截、备战席与棋盘互换、棋盘内移动/互换、撤回备战席（含满席拦截）、出售棋盘棋子退款退池、**跨棋盘+备战席 3 合 1 自动升星且保留棋盘原格位**、满 8 格备战席跨区直接合星、实时羁绊统计；
- 在 `clover_island.gd` 的 `--courtyard-preview` 预览模式中（或新增 `--board-preview` 参数，不破坏原 `--courtyard-preview`！）：自动放置 3~4 位我方 3D 棋子到中央棋盘并点亮 `tile_state_tex`，方便无头截图验收 3D 棋子落位与亮灯效果！

---

## 二、 验收标准（Antigravity 独立复核）
1. `test_autochess_checkpoint1.gd` 与 `test_autochess_checkpoint2.gd` 在 Godot 4.7.2 无头模式下 **均 100% PASS（exit code 0）**；
2. 全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`；
3. `--board-preview` 实机 2560×1440 截图 0 报错、中央海玻璃 3D 棋盘上清晰站立真 3D VRM 棋子 + 格面微光亮灯 + 星级标识，GPU 帧时保持流畅（`< 12 ms`）。
