# 09 阶段一 · 检查点 04 实施计划：14:00 手动步进 Tick 战斗原型、固定敌方波次与 8~10s 两拍 3D 演出

> **目标**：打通完整自走棋每日闭环的最后一环——**`13:00 就位 -> 14:00 敌方占位波次刷出 -> 8~10s 两拍手动步进 Tick 战斗演出 -> 血条/飘字/倒地 -> 胜负与赏金结算 -> 15:00+ 战后退场回园 -> 次日 10:00`**。  
> **已敲定范围**：
> - 敌方阵容先采用 **固定占位 PVE 波次**（独立生成，不占用玩家公共卡池）；
> - 动画采用 **最小通用占位集（4 类现成动作）**，暂不逐一绑定 48 人专属武器动作与粒子特效；
> - 技能与羁绊本检查点先实装 **6 职业标准技能模板 + 6 职业羁绊（`3/6`）**（48 人差异化技能与 8 阵营羁绊留给检查点 05）；
> - 单 Tick 3D 演出按总设计执行 **8~10 秒两拍节奏（走位拍 `2.5s` + 交锋拍 `6.5s` = `9.0s`/Tick）**，每 Tick 播完自动停住等待手动推进，同时提供可选 `[自动连播]` 与 `[直接结算]` 便捷测试控件。

---

## 一、 交付清单与精确文件路径

### 1. 固定占位敌方波次配置：`data/autochess/pve_placeholder_waves.json`
- 预设 `Day 1 ~ Day 5` 固定 PVE 占位阵容（复用工程中已导入且在 `units_48.json` 内的 VRM 角色，确保 100% 可加载且有完整面板数据）：
  - **Day 1**：3 名 1★ 敌军（如重装 + 近卫 + 狙击，摆放在敌方半场 `y = 5..9`）；
  - **Day 2**：4 名 1★ 敌军（前排 + 突击 + 后排）；
  - **Day 3**：5 名敌军（含 1 名 2★ 核心）；
  - **Day 4**：6 名敌军（含 2 名 2★）；
  - **Day 5**：7 名敌军（含 3 名 2★）；
  - `Day > 5` 时自动循环 Day 5 模板并按天数温和上调星级/人数（最多 9 名），保证长期测试不断档。
- 敌方单位独立生成实例 ID（例如负数或 `>= 100000`），**绝不扣减玩家公共卡池**。

### 2. 纯逻辑 Tick 战斗引擎：`scripts/autochess/autochess_battle_engine.gd`
完全解耦于 3D 场景树（可纯无头运行与单元测试），严格落地 `plans/05_autochess_gameplay_and_balance_design.md` v1.4 第二、三章规则：
- **基础属性计算**：从 `AutochessCatalog` 读取 6 职业基准面板（HP / 开局护盾 / ATK / AP / 射程 / 移速 / 闪避 / 减伤 / 首发 CD / 循环 CD），按费用倍率（`1.00 / 1.15 / 1.32 / 1.52 / 1.78`）与星级倍率（HP&盾 `1.00 / 1.68 / 2.75`，ATK `1.00 / 1.75 / 2.95`）精确计算，并应用 **6 职业羁绊（`3/6` 档位，按不去重规则直接累加）**。
- **10×10 八向切比雪夫寻路与占位**：
  - 倒地单位留在原格但不占据寻路格；
  - 同 Tick「移动 + 行动」合并：够不到目标则按移速移动，移动后在射程内即顺势出手；
  - 移动占位按「突击 > 近卫 > 重装 > 远程」与网格坐标稳定排序，逐步预占防重叠；
  - **突击手相位影步穿行**：移动路径无视沿途敌我阻挡，但终点落脚格必须为空；
  - 索敌优先级：常规打最近（同距优先残血）、突击优先切 4 格内后排脆皮、狙击技能处决 `射程+1` 内血量最低敌军、辅助技能治疗血量百分比最低友军。
- **6 职业标准主动技能模板（必中，每单位每 Tick 最多 1 次主动施法）**：
  - 重装：获 `16% 最大HP×AP` 护盾（单单位护盾封顶 `35% 最大HP`）+ `1.45× ATK` 重击；
  - 近卫：主目标 `1.72× ATK` + 周围 1 格 `70%` 顺劈；
  - 突击：`2.05× ATK` 必中斩击；
  - 狙击：`射程+1` 内血量最低敌军 `2.15× ATK` 处决；
  - 术师：目标及周围 `3×3` 造成 `2.15× ATK×AP` 轰炸；
  - 辅助：血量百分比最低友军回 `15% 最大HP×AP` + `1.15× ATK×AP` 支援弹。
- **7 步同步伤害管线 + 狂热加时 + 15 Tick 硬收官**：
  - 闪避（仅普攻，上限 `55%`） -> 减伤与狂热倍率（Tick 10 起每 Tick 伤害 `+22%`、治疗与新盾 `-22%` 最低 `20%`） -> 护盾吸收 -> 实扣 HP -> 治疗 -> Tick 末统一判亡；
  - 若 Tick 15 结束双方仍存活，按「存活人数多 -> 剩余总血量百分比高 -> 玩家判胜」直接判出胜负；
  - 战利品赏金计算：每击倒 `2` 名敌方单位 `+1G`（单局基础上限 `+4G`）。
- **同步输出 `TickScript` 事件剧本**：
  - `step_tick() -> Dictionary` 返回完整结构化事件列表（`tick`、`overdrive`、`moves`、`actions`、`damages`、`heals`、`shields`、`deaths`、`finished`、`winner`、`enemies_defeated`、`bounty_gold`），供 3D 演出器逐拍回放。

### 3. 3D 手动步进战斗演出器：`scripts/autochess/autochess_battle_3d_director.gd`
挂载至 `clover_island.gd` 并联动 `AutochessDayPhase`、`AutochessShopSystem`、`AutochessHomeResidents`、`AutochessBoard3DView` 与 `CentralCourtyard`：
- **最小通用 4 类动画集（全部复用现成已清洗 `.tres`）**：
  - 待机：`res://assets/animations/koikatsu_battle/locomotion/shared_world_A01.tres`
  - 移动：`res://assets/characters/motion_review/A05.tres`（或现用步行/奔跑动作）
  - 出手（按职业分组）：
    - 重装 / 近卫 / 突击：`res://assets/animations/koikatsu_battle/kk_battle_dual_blades_1_00_attack_00.tres`
    - 狙击：`res://assets/animations/koikatsu_battle/kk_battle_bow_00_attack_00.tres`
    - 术师 / 辅助：`res://assets/animations/koikatsu_battle/kk_battle_aura_00_attack_00.tres`
  - 战败倒地：`res://assets/animations/koikatsu_battle/kk_battle_aura_05_down_00.tres`（播放完毕停留在终帧原地不挡路）。
- **开战（进入 `14:00 BATTLE`）**：
  - 立即确保我方已布阵棋子全部站位完毕（隐藏海玻璃投影），同时在敌方半场生成本关固定占位敌方 VRM 棋子（面向我方半场）；
  - 为双方每个 3D 棋子挂接清晰轻量的 **头顶 3D 状态板**（血条 + 护盾条 + 敌我色标：我方青蓝 / 敌方绯红 + 当前 CD 倒计时）。
- **8~10s 两拍同步演出 + 手动步进**：
  - **走位拍（`MOVE_BEAT = 2.5s`）**：需要移动的棋子同步平滑移动并转向目标格，突击手相位穿行时附带轻微半透明加速残影；
  - **交锋拍（`ACTION_BEAT = 6.5s`）**：出手单位转向目标并同步播放对应占位攻击动画（超过 `6.5s` 的动作自动按 `duration / 6.5` 微加速贴合窗口），同时触发极简 **光球飞弹 / 近战命中闪光 + 3D 飘字（伤害 / 闪避 / 治疗 / 技能名）**，刷新血条护盾并在收招时刻让阵亡者播放倒地动画；
  - **定格空余**：每 Tick 播完自动停在 `AWAITING_NEXT_TICK`，不自动连播，留出自由漫游观赏空余；
  - **简洁战斗 HUD 控制条（仅 `14:00` 可见）**：显示 `Day N · Tick X/15 · 我方存活/敌方存活`、`[下一 Tick]`、`[自动连播: 关/开]`、`[直接结算]`（瞬间算完剩余 Tick 并进入战报）。
- **战后结算与日切幂等闭环**：
  - 战斗结束弹出简洁战报（胜/负、击倒敌人数、战利品赏金 `+XG`、连胜/连败计数），通过 `AutochessShopSystem` 新增的 `record_battle_outcome(day: int, won: bool, enemies_defeated: int, bounty_gold: int)` 按天次幂等记录（输赢都正常进入后续流程，绝不重打刷钱！）；
  - 点击战报 `[进入战后休息 15:00+]`（或推进时段）后：清理敌方 3D 棋子与战斗头顶 UI，推进至 `POST_BATTLE_REST`，我方棋子满血散回 L1 家园休息、棋盘恢复方案 D 海玻璃计划投影；再推进即进入次日 `10:00` 结算利息/连胜连败/经验并刷新商店！

### 4. 自动化无头单测 + 实机预览钩子
- **`scripts/tools/test_autochess_checkpoint4.gd`**：
  - 覆盖 6 职业基准与星级/费用成长计算、6 职业 `3/6` 羁绊生效、切比雪夫寻路与突击相位影步穿行（含终点被占防落脚）、7 步伤害管线（闪避仅普攻/技能必中/护盾 35% 封顶/统一判亡）、每 Tick 最多 1 次施法、Tick 10 狂热加时、Tick 15 硬收官、固定敌方波次不耗公共池、以及 `record_battle_outcome` 同日幂等防刷钱与输赢皆推进次日。
- **`scripts/clover_island.gd` 新增 `--battle-preview` 预览参数**（不破坏原有 `--shop-preview` / `--board-preview` / `--daily-preview` / `--prep-preview`）：
  - 自动布阵 4 名我方干员进入 `14:00 BATTLE` 并刷出 Day 1/Day 2 占位敌方，步进 1~2 个 Tick 展示双方 3D 对峙、头顶血条护盾、攻击动作/飞弹与战斗控制条，方便 2560×1440 实机视觉验收。

---

## 二、 验收标准（Antigravity 独立复核）
1. `test_autochess_checkpoint1.gd`、`test_autochess_checkpoint2.gd`、`test_autochess_checkpoint3.gd` 与 `test_autochess_checkpoint4.gd` 全部 **100% PASS（exit code 0）**；
2. 全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`；
3. `--battle-preview` 实机 2560×1440 截图 0 报错：中央棋盘清晰展示我方与固定占位敌方 VRM 对峙、头顶敌我血条护盾、战斗演出与简洁控制条，GPU 帧时保持流畅（`< 12 ms`）。
