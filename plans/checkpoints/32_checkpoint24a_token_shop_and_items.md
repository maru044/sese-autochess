# 检查点 24A：四叶草令牌系统、砂糖海玻璃商店与首批 4 项商品（含 24B 半人马安柏预留槽位）

> **状态**：✅ 已完成并独立验收通过（Checkpoint 24A 90/90 PASS + 全套回归 0 失败、0 孤立节点）
> **前置基线**：`4faf8e3`（Checkpoint 23 流式游戏助手、共享别墅时间线与全 48 位干员角色卡）
> **关联实景**：[hillside_token_shop.gd](../../scripts/island/hillside_token_shop.gd)、[token_shop_keeper.gd](../../scripts/island/token_shop_keeper.gd)

---

## 一、 核心设计原则（已与 Master 敲定）

1. **无限模式与零战力污染**
   - 本作保持无限天数自由游玩，不设强制通关或淘汰截断。
   - 令牌商店全部商品均为后宫亲密互动、礼物与海岛乐趣拓展，**严禁影响局内自走棋战斗数值、经济或胜负**。
2. **极简获取与单存档独立**
   - 全难度统一：**每次 14:00 战斗获胜固定获得 1 枚四叶草令牌**（同一天防重复发放）。
   - 四叶草令牌余额、礼盒库存、角色本番配合度加成、已解锁项与香薰开关全部**随当前存档保存，不跨存档共享**；开新档自动重置。
3. **分步落地节奏**
   - **Checkpoint 24A（本次计划）**：落地四叶草令牌数据层、存档持久化、砂糖碧蓝海玻璃 5 格商店小菜单，以及商品 1~4 的完整实机联动（第 5 格「半人马安柏」预留货架数据与展示位，留待 24B 接入正式室外骑乘控制器）。
   - **Checkpoint 24B（紧接后续）**：接入 [riding_actions.gd](../../scripts/characters/centaur_riding/riding_actions.gd) 实现海岛室外半人马安柏召唤与骑乘，点亮第 5 格商品。

---

## 二、 砂糖令牌商店 5 格商品清单

| 槽位 | 商品 ID | 名称 | 类型 | 价格 | 实机效果 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `gift_box` | 精致礼盒 | 消耗品（可重复买） | 1 令牌 | 存入本局背包，按 `F` 送给任意角色：永久增加本局该角色 **+15 本番配合度**（上限 +60，直接计入本番 H 检定），触发开心表情与感谢气泡，并写入 LLM 自由对话记忆 |
| 2 | `bitch_duty_collar` | 【母狗当番】项圈 | 一次性解锁 | 2 令牌 | **初始隐藏当番入口**；购买后在 `F` 交互菜单与游戏助手工具 `set_bitch_duty` 中正式解锁【母狗当番】功能 |
| 3 | `remote_egg` | 随身遥控跳蛋 | 一次性解锁 | 3 令牌 | 购买后在 `F` 交互菜单新增「开启跳蛋 / 关闭跳蛋」按钮（当前时段生效）；佩戴跳蛋的角色在客厅/餐厅走动或坐着时，每隔 8~12 秒自动触发一次公开微羞忍耐停步、性欲小幅上升与忍耐气泡 |
| 4 | `aphrodisiac_aroma` | 海岛催情香薰 | 一次性解锁（可开关） | 3 令牌 | 购买后可在砂糖商店或 `ESC` 菜单一键开启/关闭；开启时全岛角色实时性欲增长加速至 `1.8×`、忍耐与自发 H 触发间隔缩短，更容易刷出客厅/餐厅/温泉自发淑女自慰与双人百合 H |
| 5 | `centaur_amber` | 半人马安柏 | 一次性解锁（24B 开放） | 4 令牌 | 本次 24A 在商店 5 格小菜单中保留货架槽位与预告说明（暂不可购买，待 24B 接入正式室外骑乘控制器后开放购买与召唤） |

---

## 三、 实施模块拆解

### 模块 A：四叶草令牌状态与存档持久化
1. **新建纯逻辑数据层**：`scripts/autochess/autochess_token_store.gd`
   - 维护单存档内的全部令牌数据：
     - `tokens: int`（四叶草令牌余额，初始 0）
     - `awarded_days: Array[int]`（已发胜场令牌的天数集合，防同日重复发放）
     - `gift_count: int`（精致礼盒库存）
     - `honban_affinity: Dictionary`（`char_id -> int`，记录每个角色通过送礼累计的本番配合度加值，单次 +15，上限 +60）
     - `recent_gift_chars: Dictionary`（`char_id -> int`，记录当日送礼标记，供 LLM 上下文注入）
     - `unlocked: Dictionary`（已解锁商品 ID 集合，如 `bitch_duty_collar`、`remote_egg`、`aphrodisiac_aroma`）
     - `aroma_enabled: bool`（催情香薰当前开关态）
   - 提供标准接口：`award_battle_victory(day)`、`can_buy(item_id)`、`buy(item_id)`、`consume_gift(char_id, day)`、`get_honban_bonus(char_id)`、`is_unlocked(item_id)`、`set_aroma_enabled(enabled)`、`capture_snapshot()`、`restore_snapshot(data)`，以及信号 `changed`、`token_awarded(day, total)`。
2. **胜场自动发放与存档接入**
   - 在 [scripts/clover_island.gd](../../scripts/clover_island.gd) 中挂载 `AutochessTokenStore`，监听 14:00 战斗结算结果：玩家获胜时调用 `award_battle_victory(shop.day)`，弹出简短海玻璃提示「战斗胜利 · 获得 1 枚四叶草令牌」。
   - 在 [scripts/autochess/autochess_run_checkpoint.gd](../../scripts/autochess/autochess_run_checkpoint.gd) 中随当前存档保存与恢复 `token_store` 快照（新开局自然归零，兼容老存档无该字段时默认空状态）。

### 模块 B：砂糖海玻璃 5 格令牌商店菜单
1. **升级砂糖店长交互**（[scripts/island/token_shop_keeper.gd](../../scripts/island/token_shop_keeper.gd)）
   - 保持现有「顾客侧按 `[E] 与砂糖交谈`」的精准视线与距离判定。
   - 按 `E` 后不再只切换一行占位文本，而是弹出小巧精致的 **碧蓝海玻璃 5 格令牌商店面板**（沿用 `SeaGlassTheme` / `SeaGlassHud` 风格，无廉价高光），同时锁定主控输入并释放鼠标，按 `Esc` 或点击关闭退出：
     - 顶部：砂糖欢迎语 + 当前「四叶草令牌：N 枚」与「精致礼盒库存：M」。
     - 主体：5 行紧凑商品卡片（名称、简短效果说明、价格、右侧操作按钮：「购买」/「已解锁」/「开启·关闭」/「24B 开放」）。
   - 与 [scripts/island/island_escape_menu.gd](../../scripts/island/island_escape_menu.gd) 和 `clover_island.gd` 互斥锁联动，避免和 `Tab`、`F`、`H`、对话框同时打开。

### 模块 C：4 项商品的实机联动
1. **精致礼盒 → F 菜单送礼 + 本番配合度 + LLM 记忆**
   - [scripts/autochess/autochess_f_interaction_logic.gd](../../scripts/autochess/autochess_f_interaction_logic.gd)：`evaluate_honban_check()` 接入 `gift_bonus`（按 `char_id` 读取 `token_store.get_honban_bonus(char_id)`，最高 `+60`），大幅提升该角色本番检定成功率。
   - [scripts/island/island_f_interaction_controller.gd](../../scripts/island/island_f_interaction_controller.gd)：
     - F 菜单在 `token_store.gift_count > 0` 时显示「赠送精致礼盒（余 N）」按钮（非战斗中、对己方或客座角色可用）；
     - 送出后扣除 1 份礼盒、提升该角色本番配合度 +15、触发开心表情与感谢气泡，并在反馈条提示当前本番配合度加值；
     - `build_llm_context()` 注入 `gift_memory`（如「今天刚收到 Master 赠送的精致礼盒，对 Master 的亲密提议格外配合」），同步更新 [assets/ai/worldbook/角色与场景.md](../../assets/ai/worldbook/角色与场景.md) 末尾新增 `赠礼记忆：{{gift_memory}}`（未送礼时自动省略整行）。
2. **【母狗当番】项圈门禁**
   - [scripts/island/island_f_interaction_controller.gd](../../scripts/island/island_f_interaction_controller.gd)：未解锁 `bitch_duty_collar` 时，F 菜单不显示【母狗当番】按钮，直接调用也被拦截。
   - [scripts/ai/island_assistant_tools.gd](../../scripts/ai/island_assistant_tools.gd)：`set_bitch_duty` 工具同步检查 `token_store.is_unlocked("bitch_duty_collar")`，未解锁时返回清晰错误提示「尚未在令牌商店解锁当番项圈」。
3. **随身遥控跳蛋**
   - [scripts/island/island_f_interaction_controller.gd](../../scripts/island/island_f_interaction_controller.gd) + [scripts/autochess/autochess_f_interaction_logic.gd](../../scripts/autochess/autochess_f_interaction_logic.gd)：
     - 解锁 `remote_egg` 后，F 菜单显示「开启跳蛋 / 关闭跳蛋」切换按钮（切换时段或进入战斗时自动清空，与当番同生命周期）；
     - 已挂跳蛋的角色每 8~12 秒自动在自由漫游/落座时触发一次轻微公开忍耐脉冲：性欲 `+6 ~ +10`、调用 `AutochessDesireSystem` 轻度忍耐停步（夹腿轻颤）并冒出克制忍耐气泡（不打断正在进行的 H 演出或搬运）。
4. **海岛催情香薰**
   - [scripts/autochess/autochess_desire_system.gd](../../scripts/autochess/autochess_desire_system.gd)：新增 `aroma_active: bool = false`，开启时性欲自然增长速率乘以 `1.8`，自发检定冷却缩短至原来的 `0.6`，在砂糖商店面板内可直接一键开关。

---

## 四、 文件改动清单

- **新增**：
  - `scripts/autochess/autochess_token_store.gd`（单存档四叶草令牌经济、礼盒配合度与解锁状态）
  - `scripts/tools/test_autochess_checkpoint24a.gd`（令牌发放、单存档读写、商店购买、4 项实机联动与门禁测试）
- **修改**：
  - `scripts/island/token_shop_keeper.gd`（碧蓝海玻璃 5 格令牌商店面板与购买/开关交互）
  - `scripts/autochess/autochess_run_checkpoint.gd`（单存档保存与恢复 `token_store`）
  - `scripts/autochess/autochess_f_interaction_logic.gd`（本番配合度加值、当番解锁门禁、跳蛋挂件状态）
  - `scripts/island/island_f_interaction_controller.gd`（送礼按钮、当番门禁、跳蛋按钮与间歇脉冲、LLM `gift_memory` 注入）
  - `scripts/autochess/autochess_desire_system.gd`（`aroma_active` 催情香薰倍率与跳蛋脉冲辅助）
  - `scripts/ai/island_assistant_tools.gd`（`set_bitch_duty` 当番解锁门禁校验）
  - `scripts/clover_island.gd` / `scripts/island/island_escape_menu.gd`（令牌模块挂载、胜场发令牌提示、输入互斥）
  - `assets/ai/worldbook/角色与场景.md`（追加 `赠礼记忆：{{gift_memory}}`）

---

## 五、 验收标准（Headless 全量自动化）

1. **令牌与存档测试**：
   - 14:00 战斗胜利固定 `+1` 令牌，同日重复调用不重复发，战败不发；
   - 存档保存与读档完整还原令牌余额、礼盒库存、角色本番配合度、已解锁项与香薰开关；新开局归零，绝不跨存档泄漏。
2. **4 项商品联动测试**：
   - 初始状态下 F 菜单不显示【母狗当番】，助手工具 `set_bitch_duty` 返回未解锁错误；购买 `bitch_duty_collar` 后两边均正常放行。
   - 购买 `gift_box` 并赠送后，礼盒库存 `-1`、目标角色本番配合度 `+15`（封顶 `+60`）、本番 COC 检定目标值同步提高、`build_llm_context()` 包含 `gift_memory`。
   - 购买 `remote_egg` 并给角色开启后，周期性触发性欲上涨与忍耐脉冲，切换时段自动清除。
   - 购买并开启 `aphrodisiac_aroma` 后，`AutochessDesireSystem` 性欲增长速率显著高于关闭态。
3. **回归零退步**：
   - 通过 `test_autochess_checkpoint24a.gd`、`test_autochess_checkpoint17b.gd`、`test_autochess_checkpoint21.gd`、`test_autochess_checkpoint22.gd`、`test_autochess_checkpoint23.gd`、`test_llm_port.gd`，全部 **0 失败、0 孤立节点**。
