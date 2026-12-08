# 检查点 10：14:00 战斗战术统计面板与技能大收益分析（占位 UI）

> **目标**：在 `14:00` 战斗阶段于屏幕右侧提供实时、可折叠的「战斗战术统计面板」（占位 UI），兼顾观战可读性与数值平衡调参；底层沉淀为纯逻辑聚合器 `AutochessBattleStats`，供 3D 战斗 HUD 与后续自动化批量平衡测试复用同一套统计口径。
> **前置依赖**：检查点 04~09 全部通过。

---

## 一、核心设计目标

1. **战中实时 + 战后复盘**：
   - `14:00` 开战时在屏幕右侧自动展开（宽约 `340px`，半透明海玻璃占位卡片风格），不遮挡中央 `10×10` 棋盘与底部 `N/M/K/F4` 操作栏。
   - 刷新时机与 3D 动作演出同步：每个 Tick 等到命中结算时刻（`_impacted`）后再提交并刷新数值条；按 `K` 直接结算时一次性聚合完剩余全部 Tick。
   - 进入结算卡片（`State.REPORT`）时保持可见，方便对着输出 / 承伤 / 续航 / 辅助与高光列表复盘胜负与平衡性；进入 `15:00+` 后自动隐藏。
   - 支持标题栏一键折叠 / 展开与快捷键 **`V`** 切换；战斗中不抢占镜头与键位。
2. **双阵营切换**：
   - 面板顶部提供 `我方` / `敌方` 阵营页签，随时查看哪名我方或敌方单位表现超标或偏弱。
3. **四大统计维度（横向进度条排行榜）**：
   - **输出**：按有效总伤害（扣血 + 护盾吸收，不含溢出）降序排列；分段色条拆分 **普攻** / **技能直伤** / **DOT 与引爆** / **衍生收益（追击、附魔追伤、反击、召唤炮台、斩杀、亡语溅射）**；行尾标注击杀数与技能次数；悬停拆解附带溢出伤害（`overkill`）。
   - **承伤**：按总承伤（血量扣除 + 护盾吸收）与减免收益降序排列；分段色条拆分 **血量扣除** / **护盾吸收** / **减伤抵消（`mitigated`）** / **闪避与替身规避估损（`avoided`）**；直接验证重装减伤、闪避流与伤害分摊的实际收益。
   - **续航**：按有效治疗 + 有效护盾总量降序排列；分段色条拆分 **有效治疗** / **有效护盾**；悬停拆解附带过量治疗（`overheal`）与触顶截断护盾（`overshield`）。
   - **辅助**：按机制功能综合分降序排列，汇总非纯伤害收益：**减 CD / CD 重置次数**、**分摊扛伤量（`damage_share`）**、**净化（`cleanse`）与击退（`knockback`）次数**、**替身/闪避挡刀次数**、**增减益施加人次**、**召唤炮台开火次数与累计输出**。
4. **底部「技能大收益 / 高光时刻」播报区**：
   - 自动筛选本场决定战局的技能大收益事件并按 Tick 展示（默认显示最近 4 条，支持切换查看全部）：
     - 高额爆发或群伤：单次技能总有效伤害 ≥ 目标阵营初始平均血量 `30%`，或单次命中 ≥ 3 名敌人。
     - 斩杀 / 击杀连动：`execute` 斩杀、`cd_reset` 击杀刷新 CD、单 Tick 多杀（≥ 2 杀）。
     - 关键保命与续航：单次技能有效治疗 + 有效护盾 ≥ 己方初始平均血量 `22%`，或单次 `damage_share` 分摊扛伤达到高门槛。
     - 关键功能节奏：群体减 CD（影响 ≥ 2 人）、净化生效、击退打断近战或炮台累计输出达标。
   - 战后底栏同步展示本场 **MVP（最高输出 / 最高综合贡献）**、**我方 vs 敌方总量对比**（总输出 / 总承伤 / 总续航）与 **经济收益**（赏金 + 阵营金币 + 次日免费刷新）。
5. **悬停单人明细卡**：
   - 鼠标悬停在任意统计行上，在统计面板左侧弹出该棋子的完整本场拆解卡片（含基础输出分类、溢出伤害、承伤与减伤/闪避规避、有效与溢出治护、辅助功能次数及个人高光汇总）。

---

## 二、引擎与架构改动清单

1. **战斗引擎轻量化补字段**（`scripts/autochess/autochess_battle_engine.gd`，100% 向后兼容）：
   - `script.damages` 补写：
     - `mitigated`：减伤公式实际抵消的伤害量（`maxf(0.0, scaled - incoming)`，不含负减伤增伤）。
     - `avoided`：因闪避（`dodged`）或替身（`decoy`）规避掉的预估伤害（按同套 `_scaled_hit` + `_mitigated_hit` 计算，且保留 `decoy: bool` 标记）。
   - `script.heals` 补写：`overheal`（被满血截断的溢出治疗量）。
   - `script.shields` 补写：`overshield`（被 `SHIELD_CAP` 35% 上限截断的溢出护盾量）。
   - `script.deaths` 补写：`killer_id`（来自 `killers.get(unit.id, 0)`，便于精确统计击杀与多杀高光）。
2. **纯逻辑统计聚合器**（新增 `scripts/autochess/autochess_battle_stats.gd`）：
   - 继承 `RefCounted`，不依赖场景树，可同时被 `AutochessBattle3DDirector` 与纯 headless 平衡测试脚本调用。
   - 核心接口：
     - `reset(initial_units: Array, catalog: AutochessCatalog)`
     - `ingest_tick(script: Dictionary)`（幂等去重同一 `tick`，确保 3D 播完或 `resolve_remaining` 不会重复累加）
     - `get_ranked(side: StringName, metric: StringName) -> Array[Dictionary]`（`&"damage"`, `&"taken"`, `&"sustain"`, `&"utility"`）
     - `get_unit_summary(unit_id: int) -> Dictionary`
     - `get_side_totals(side: StringName) -> Dictionary`
     - `get_highlights() -> Array[Dictionary]`
     - `get_mvp(side: StringName) -> Dictionary`
3. **右侧战术统计面板 UI**（新增 `scripts/autochess/autochess_battle_stats_panel.gd`）：
   - 占位 UI 组件，挂载于 `AutochessBattle3DDirector` 的战斗 `CanvasLayer` 内。
   - 包含标题栏（折叠按钮 `[V]`）、阵营切换（`我方` / `敌方`）、4 维指标页签（`输出` / `承伤` / `续航` / `辅助`）、多段彩色进度条行、悬停明细卡、技能大收益播报区与战后总量对比底栏。
4. **导演接入**（`scripts/autochess/autochess_battle_3d_director.gd`）：
   - `_start_battle()` 初始化 `AutochessBattleStats` 与面板；在每个 Tick 命中结算（`_apply_results`）时推进 `ingest_tick`；`resolve_remaining()` 对尚未提交的每个 Tick 逐步 `ingest_tick` 后全量刷新；`_show_report()` 保留面板显示并开启结算汇总栏；`_cleanup()` 重置并隐藏面板；`_unhandled_input` 新增 `KEY_V` 折叠/展开统计面板。

---

## 三、验收标准

1. **纯逻辑与回归测试**（新增 `scripts/tools/test_autochess_checkpoint10.gd`）：
   - 验证 `mitigated`、`avoided`、`overheal`、`overshield`、`killer_id` 字段数值精确守恒，且不影响原有战斗结果。
   - 验证输出 4 类拆分（普攻 / 技能直伤 / DOT 与引爆 / 衍生收益）之和严格等于总有效输出，溢出伤害单独统计且不掺入有效输出。
   - 验证承伤拆分、减伤抵消、闪避/替身规避、分摊扛伤、有效与溢出治护、辅助功能事件（减 CD / CD 重置 / 净化 / 击退 / 炮台）全部准确累加。
   - 验证高光事件（群伤爆发、斩杀、CD 重置、大额治护、分摊/减 CD）正确生成且不重复。
   - 验证 `AutochessBattle3DDirector` 在手动步进、`resolve_remaining()`、`State.REPORT` 保留、`KEY_V` 折叠、`15:00+` 隐藏与多次开战/清理后零孤儿节点。
2. **既有测试零回归**：
   - `test_autochess_checkpoint4.gd`、`test_autochess_checkpoint5a.gd`、`test_autochess_checkpoint5b.gd`、`test_autochess_checkpoint6a.gd`、`test_autochess_same_tick_balance.gd`、`test_autochess_checkpoint9.gd`、`test_autochess_multiday_leak.gd` 全部 PASS。
3. **代码卫生**：
   - 严禁出现字面省略号，`git diff --check` 零告警。
