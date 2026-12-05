# 06 阶段一 · 检查点 01 实施计划：数据底座与真实 48 人召唤商店闭环

> **目标**：把 [05_autochess_gameplay_and_balance_design.md](05_autochess_gameplay_and_balance_design.md)（v1.4）中的 **48 位首发棋子配置、6 职业 + 8 阵营羁绊配置、经济/人口/公共卡池与自动合星逻辑** 正式落地到 Godot，并将 L1 五格召唤商店从 10 人占位原型升级为 **真实 48 人卡池 + 扣钱/免费刷新 + 站台按 `E` 购买入 8 格备战席 + 实景经济 HUD**。  
> **范围边界（本检查点不做）**：暂不做 `Tab` 2D 战术终端布阵界面、暂不做中央 3D 棋盘部署与战斗（留给检查点 02/03），确保本检查点职责单一、零回归、可独立单测与实机验收。

---

## 一、 交付清单与精确文件路径

### 1. 纯数据配置层（`res://data/autochess/`）
1. **`data/autochess/units_48.json`**：
   - 完整导出 `05`（v1.4）中锁定的 **48 位首发棋子**（严格 `8 阵营 × 6 职业 = 48`，费用分布 `10 / 10 / 10 / 10 / 8`，每阵营精确 1 位 5 费橙卡）；
   - 每条包含：`char_id`（必须严格匹配 `assets/characters/vrm_roster/roster_manifest.json`）、`display_name`、`faction_id`、`faction_name`、`class_id`、`class_name`、`cost`、`vrm_path`、`sole_offset`（已有实测值的沿用原值，其余默认 `0.012`）、`skill_id`、`skill_name`、`skill_archetype`、`skill_summary`、`init_cd`、`loop_cd`、`base_hp`、`base_shield`、`base_atk`、`base_ap`、`range`、`move`、`dodge`、`dmg_reduction`。
   - 统一 8 个 `faction_id`：`mondstadt`、`liyue`、`inazuma`、`sumeru_fontaine`、`xianzhou`、`express_belobog`、`stellaron_penacony`、`zzz`。
   - 统一 6 个 `class_id`：`defender`、`warrior`、`striker`、`sniper`、`caster`、`support`。
2. **`data/autochess/synergies.json`**：
   - 写入 `05`（v1.4）全部 **6 大职业羁绊（`3 / 6`）** 与 **8 大阵营羁绊（`3 / 5`，含战力 + 经济收益参数）**。
3. **`data/autochess/economy_rules.json`**：
   - 写入 `05`（v1.4）全部经济与卡池参数：初始 `Lv.3`、`10G`、`EXP_TO_NEXT = [4, 6, 8, 12, 16, 20]`、`4G = +4 EXP`、每日自动 `+2 EXP`、刷新 `2G` + 每日免费 `1` 次、备战席 `8` 格、`Lv.3~Lv.9` 概率表、622 张卡池张数（`18/15/12/10/9`）、出售回收规则、无强制 Game Over 与满备战席直接合星开关。

### 2. 纯逻辑核心层（`res://scripts/autochess/`，不依赖 3D 场景，可无头单测）
1. **`scripts/autochess/autochess_catalog.gd`**（`class_name AutochessCatalog`）：
   - 加载并校验 `units_48.json`、`synergies.json`、`economy_rules.json`，提供按 `char_id` / `cost` / `faction_id` / `class_id` 查询接口。
2. **`scripts/autochess/autochess_shop_system.gd`**（`class_name AutochessShopSystem`）：
   - 持有玩家运行态（`day`、`level`、`exp`、`gold`、`free_refreshes`、`pool_counts`、`offers[5]`、`bench` 最多 8 格，预留 `board` 数组供检查点 02 接入）；
   - 实现核心事务（全部带清晰返回值与信号）：
     - `start_new_run(seed := -1)`：初始化 `Day 1`、`Lv.3`、`10G`、`622` 张公共池、`1` 次每日免费刷新，并免费生成首轮 5 个站台报价；
     - `refresh_shop(free := false)`：未售出的旧报价退回公共池，优先消耗 `free_refreshes`，否则扣 `2G`，按当前 `level` 概率表从剩余库存抽 5 张（支持库存为 0 的优雅降级）；
     - `buy_offer(slot_index: int)`：检查金币与备战席容量；**实现「满 8 格备战席直接合星」**（若购买该卡即可触发 3 合 1 升星，则允许满席直接买并自动合星！）；扣款、标记站台已售出、执行连锁 3 合 1 升星（1★->2★->3★）；
     - `buy_exp()`：扣 `4G` 得 `+4 EXP` 并自动连升人口（最高 `Lv.9`）；
     - `sell_bench_unit(bench_index: int)`：按 `05` 回收规则退款（1★ 原价；2★ 1费退 3G、2~5费退 `总价-1G`；3★ 1费退 9G、2~5费退 `总价-2G`），并将对应张数（`1 / 3 / 9`）退回公共池；
     - `compute_active_synergies(unit_list)`：按不去重规则统计职业与阵营激活档位。

### 3. L1 五格召唤商店实景接入与轻量 HUD
1. **升级 `scripts/island/l1_summoning_shop_controller.gd`**：
   - 弃用原先硬编码的 10 人 `POOL`，改为挂载 `AutochessCatalog` + `AutochessShopSystem`；
   - **必须改为按需 LRU 缓存 VRM 角色节点（上限 12~15 个，禁止一次性预加载 48 个 VRM 撑爆显存！）**，保留全部樱粉爱心溶解、五阶稀有度光柱、云雾与脉冲动画，同时保持 `--shop-preview` 兼容性与流畅帧率；
   - **刷新台交互**：走到右侧刷新台附近时提示显示当前金币与刷新消耗（如 `[E] 刷新召唤商店 (免费 1 次)` 或 `[E] 刷新召唤商店 (2G)`；同时支持按 `[F]` 在刷新台花 `4G` 升人口测试高费卡池！）；
   - **站台按 `E` 购买**：玩家靠近任意有未售出角色的站台时，底部提示切换为 `[E] 购买 角色名 · XG · 阵营/职业`；按 `E` 真正扣款买入备战席，站台触发柔和消散清空（已售出槽位不再显示模型与光柱）；若金币不足或备战席已满（且无法直接合星），弹出简短友好提示；
   - **轻量右上角经济与备战席 HUD**（不挡视野，简洁半透明深色卡片）：实时显示 `Day 1 | Lv.3 (0/4 EXP) | 金币 10G | 免费刷新 1 | 备战席 X/8` 以及备战席已购棋子紧凑标签（含星级 `★`）。

### 4. 自动化无头单测脚本
- **`scripts/tools/test_autochess_checkpoint1.gd`**（`SceneTree` 无头脚本，可通过 `Godot --headless --path ... --script res://scripts/tools/test_autochess_checkpoint1.gd` 直接运行并返回 `0` 或非 `0`）：
  1. 校验 `units_48.json` 严格 48 人、`8 阵营 × 6 职业` 全覆盖、费用 `10/10/10/10/8`、全员 `vrm_path` 存在且与 `roster_manifest.json` 匹配；
  2. 校验 `Lv.3~Lv.9` 概率和 100%、初始池精确 622 张；
  3. 校验买卡扣钱、公共池库存守恒、售出退回库存与正确退款；
  4. 校验自动 3 合 1（1★->2★->3★）以及 **满 8 格备战席直接合星** 边界用例；
  5. 校验 `buy_exp()` 升满至 `Lv.9`（总计 `66 EXP`）及高人口可刷出 4/5 费卡；
  6. 校验刷新消耗免费次数与 `2G`，金币不足时拒绝操作不扣款。

---

## 二、 验收标准（Antigravity 独立复核）
1. `test_autochess_checkpoint1.gd` 在 Godot 4.7.2 无头模式下 **100% PASS（exit code 0）**；
2. `clover_island.tscn` 运行 `--shop-preview` 截图 0 报错，5 个站台正常展示真实 48 人卡池里的 `Lv.3` 角色与光柱特效，右上角轻量经济 HUD 清晰不遮挡，2560×1440 下 GPU 帧时保持流畅（`< 10 ms`）；
3. 不破坏任何现有建筑、光影或测试场景（`battle_motion_sandbox.tscn`、`character_mmd_vrm_validation.tscn`）。
